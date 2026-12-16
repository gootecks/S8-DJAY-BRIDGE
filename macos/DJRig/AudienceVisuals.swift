import CoreGraphics
import Foundation
import Metal

enum AudienceVisualSource: Hashable {
    case local, metal, syphon(String)
}

enum AudienceVisualSample {
    case frame(CGImage), waiting, lost
}

/// Created, sampled and released on the visual queue, never the clock or canvas queue.
protocol AudienceVisualProducer: AnyObject {
    func sample(at time: TimeInterval) -> AudienceVisualSample
}

/// Dispatch coalesces timer events while a sample runs. A retired session can only
/// write to its own detached mailbox, even if a driver call never returns.
final class AudienceVisuals {
    private static let queue = DispatchQueue(label: "djrig.audience.visual", qos: .utility)
    private let timer = DispatchSource.makeTimerSource(queue: queue)
    let frames = AudienceFrameMailbox()

    convenience init(source: AudienceVisualSource) {
        self.init {
            guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { return nil }
            switch source {
            case .local: return nil
            case .metal: return AudienceAurora(queue: queue)
            case let .syphon(id): return AudienceSyphon(id: id, queue: queue)
            }
        }
    }

    init(make: @escaping () -> AudienceVisualProducer?) {
        let sampler = AudienceVisualSampler(frames: frames, make: make)
        timer.setEventHandler { autoreleasepool { sampler.tick() } }
        timer.setCancelHandler { sampler.stop() }
        timer.schedule(deadline: .now(), repeating: .milliseconds(84), leeway: .milliseconds(5))
        timer.resume()
    }

    func stop() {
        timer.cancel()
        frames.clear()
    }

    deinit { stop() }
}

/// Only the worker touches the producer. No callback can pile up frames or
/// re-stamp an old texture when a server goes quiet.
final class AudienceVisualSampler {
    private let frames: AudienceFrameMailbox
    private let make: () -> AudienceVisualProducer?
    private let now: () -> TimeInterval
    private var producer: AudienceVisualProducer?
    private var started = false

    init(
        frames: AudienceFrameMailbox, make: @escaping () -> AudienceVisualProducer?,
        now: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    ) {
        self.frames = frames
        self.make = make
        self.now = now
    }

    func stop() {
        producer = nil
        frames.clear()
    }

    func tick() {
        if !started {
            started = true
            producer = make()
        }
        guard let producer else { return }
        let start = now()
        switch producer.sample(at: start) {
        case .waiting:
            break // Let the canvas expire the last fresh frame.
        case .lost:
            stop()
        case let .frame(image):
            if now() - start > 0.25 || !frames.offer(image) {
                frames.clear()
            }
        }
    }
}

/// Take an immutable snapshot. The live Syphon texture may be reused by its
/// owner immediately; no reference to it may escape to the public renderer.
enum AudienceMetalSnapshot {
    static func copy(_ texture: MTLTexture, command: MTLCommandBuffer) -> AudienceVisualSample {
        let valid = AudienceArtRequest.minDimension ... AudienceFrameMailbox.maxDimension
        guard valid.contains(texture.width), valid.contains(texture.height), texture.pixelFormat == .bgra8Unorm,
              let space = CGColorSpace(name: CGColorSpace.sRGB) else { return .lost }
        let stride = (texture.width * 4 + 255) & ~255
        let count = stride * texture.height
        guard let buffer = texture.device.makeBuffer(length: count, options: .storageModeShared),
              let blit = command.makeBlitCommandEncoder() else { return .lost }
        blit.copy(
            from: texture, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(),
            sourceSize: MTLSize(width: texture.width, height: texture.height, depth: 1),
            to: buffer, destinationOffset: 0, destinationBytesPerRow: stride, destinationBytesPerImage: count
        )
        blit.endEncoding()
        command.commit()
        command.waitUntilCompleted()
        guard command.status == .completed else { return .lost }
        let data = Data(bytesNoCopy: buffer.contents(), count: count, deallocator: .custom { _, _ in
            withExtendedLifetime(buffer) {}
        })
        let info = CGBitmapInfo.byteOrder32Little.union(CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue))
        guard let provider = CGDataProvider(data: data as CFData), let image = CGImage(
            width: texture.width, height: texture.height, bitsPerComponent: 8, bitsPerPixel: 32,
            bytesPerRow: stride, space: space, bitmapInfo: info, provider: provider,
            decode: nil, shouldInterpolate: true, intent: .defaultIntent
        ) else { return .lost }
        return .frame(image)
    }
}

/// One procedural sky, driven by elapsed time alone. No access to decks or the private UI.
final class AudienceAurora: AudienceVisualProducer {
    private let queue: MTLCommandQueue
    private let pipeline: MTLComputePipelineState
    private let texture: MTLTexture

    init?(queue: MTLCommandQueue) {
        let device = queue.device
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: 1280, height: 720, mipmapped: false
        )
        descriptor.usage = .shaderWrite
        descriptor.storageMode = .private
        guard let library = try? device.makeLibrary(source: Self.shader, options: nil),
              let function = library.makeFunction(name: "aurora"),
              let pipeline = try? device.makeComputePipelineState(function: function),
              let texture = device.makeTexture(descriptor: descriptor) else { return nil }
        self.queue = queue
        self.pipeline = pipeline
        self.texture = texture
    }

    func sample(at time: TimeInterval) -> AudienceVisualSample {
        guard let command = queue.makeCommandBuffer(), let encoder = command.makeComputeCommandEncoder()
        else { return .lost }
        var phase = Float(time.truncatingRemainder(dividingBy: 20 * .pi))
        encoder.setComputePipelineState(pipeline)
        encoder.setTexture(texture, index: 0)
        encoder.setBytes(&phase, length: MemoryLayout<Float>.size, index: 0)
        encoder.dispatchThreadgroups(
            MTLSize(width: texture.width / 8, height: texture.height / 8, depth: 1),
            threadsPerThreadgroup: MTLSize(width: 8, height: 8, depth: 1)
        )
        encoder.endEncoding()
        return AudienceMetalSnapshot.copy(texture, command: command)
    }

    private static let shader = """
    #include <metal_stdlib>
    using namespace metal;
    kernel void aurora(texture2d<float, access::write> sky [[texture(0)]],
                       constant float &t [[buffer(0)]], uint2 p [[thread_position_in_grid]]) {
        float2 uv = float2(p) / float2(sky.get_width(), sky.get_height());
        float3 rgb = mix(float3(0.02, 0.03, 0.13), float3(0.10, 0.02, 0.18), uv.y);
        for (int i = 0; i < 5; ++i) {
            float x = 6.0 * uv.x + 0.45 * i;
            float y = 0.33 + 0.08 * i + 0.17 * sin(x + 0.4 * t) + 0.07 * cos(2.1 * x - 0.3 * t);
            float d = uv.y - y;
            float glow = exp(-abs(d) * (d > 0.0 ? 48.0 : 9.0)) + 0.55 * exp(-abs(d) * 320.0);
            rgb += glow * mix(float3(0.03, 0.58, 0.48), float3(0.44, 0.09, 0.63), 0.25 * i);
        }
        sky.write(float4(rgb, 1.0), p);
    }
    """
}
