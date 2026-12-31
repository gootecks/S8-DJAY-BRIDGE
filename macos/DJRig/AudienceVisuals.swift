import CoreGraphics
import Foundation
import Metal

enum AudienceVisualSource: Hashable {
    case local, metal, syphon(String)
}

enum AudienceVisualSample {
    case frame(CGImage), waiting, lost
    case rejected(width: Int, height: Int)
    case readbackFailed(width: Int, height: Int)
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
    let frames = AudienceFrameMailbox(metrics: AudienceVisualMetrics())

    convenience init(source: AudienceVisualSource) {
        let syphon = switch source {
        case .syphon: true
        case .local, .metal: false
        }
        self.init(syphon: syphon) {
            guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { return nil }
            switch source {
            case .local: return nil
            case .metal: return AudienceAurora(queue: queue)
            case let .syphon(id): return AudienceSyphon(id: id, queue: queue)
            }
        }
    }

    convenience init(make: @escaping () -> AudienceVisualProducer?) {
        self.init(syphon: false, make: make)
    }

    private init(syphon: Bool, make: @escaping () -> AudienceVisualProducer?) {
        let sampler = AudienceVisualSampler(frames: frames, make: make)
        timer.setEventHandler { autoreleasepool { sampler.tick() } }
        timer.setCancelHandler { sampler.stop() }
        timer.schedule(
            deadline: .now(),
            repeating: syphon ? .nanoseconds(16_666_667) : .milliseconds(84),
            leeway: .milliseconds(syphon ? 1 : 5)
        )
        timer.resume()
    }

    func stop() {
        timer.cancel()
        frames.retire()
        frames.metrics?.finish()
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
        let metrics = frames.metrics
        if !started {
            started = true
            let start = now()
            producer = make()
            if producer == nil {
                metrics?.sampled(.unavailable, elapsed: now() - start)
            }
        }
        guard let producer else { return }
        let start = now()
        let sample = producer.sample(at: start)
        let elapsed = now() - start
        switch sample {
        case .waiting:
            // Let the canvas expire the last fresh frame.
            metrics?.sampled(.waiting, elapsed: elapsed)
        case .lost:
            stop()
            metrics?.sampled(.lost, elapsed: elapsed)
        case let .readbackFailed(width, height):
            stop()
            metrics?.sampled(.lost, elapsed: elapsed, width: width, height: height)
        case let .rejected(width, height):
            stop()
            metrics?.sampled(.rejected, elapsed: elapsed, width: width, height: height)
        case let .frame(image):
            let outcome: AudienceVisualMetrics.Outcome = if elapsed > 0.25 {
                .slow
            } else {
                frames.offer(image) ? .accepted : .rejected
            }
            if outcome != .accepted {
                frames.clear()
            }
            metrics?.sampled(outcome, elapsed: elapsed, width: image.width, height: image.height)
        }
    }
}

/// Take an immutable snapshot. The live Syphon texture may be reused by its
/// owner immediately; no reference to it may escape to the public renderer.
enum AudienceMetalSnapshot {
    private static let space = CGColorSpace(name: CGColorSpace.sRGB)
    private static let bitmapInfo = CGBitmapInfo.byteOrder32Little
        .union(CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue))

    static func copy(_ texture: MTLTexture, command: MTLCommandBuffer) -> AudienceVisualSample {
        let width = texture.width
        let height = texture.height
        let valid = AudienceArtRequest.minDimension ... AudienceFrameMailbox.maxDimension
        guard valid.contains(width), valid.contains(height), texture.pixelFormat == .bgra8Unorm
        else { return .rejected(width: width, height: height) }
        let stride = (width * 4 + 255) & ~255
        let count = stride * height
        let failure = AudienceVisualSample.readbackFailed(width: width, height: height)
        guard let space, let buffer = texture.device.makeBuffer(length: count, options: .storageModeShared),
              let blit = command.makeBlitCommandEncoder() else { return failure }
        blit.copy(
            from: texture, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(),
            sourceSize: MTLSize(width: width, height: height, depth: 1),
            to: buffer, destinationOffset: 0, destinationBytesPerRow: stride, destinationBytesPerImage: count
        )
        blit.endEncoding()
        command.commit()
        // The serial sampler can't queue another readback until this one completes.
        command.waitUntilCompleted()
        guard command.status == .completed, let provider = provider(for: buffer, size: count), let image = CGImage(
            width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
            bytesPerRow: stride, space: space, bitmapInfo: bitmapInfo, provider: provider,
            decode: nil, shouldInterpolate: true, intent: .defaultIntent
        ) else { return failure }
        return .frame(image)
    }

    private static func provider(for buffer: MTLBuffer, size: Int) -> CGDataProvider? {
        // Pass the shared Metal bytes directly; the image keeps the backing alive through its provider.
        let owner = Unmanaged<AnyObject>.passRetained(buffer)
        guard let provider = CGDataProvider(
            dataInfo: owner.toOpaque(), data: buffer.contents(), size: size,
            releaseData: { info, _, _ in
                if let info {
                    Unmanaged<AnyObject>.fromOpaque(info).release()
                }
            }
        ) else {
            owner.release()
            return nil
        }
        return provider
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
        else { return .readbackFailed(width: texture.width, height: texture.height) }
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
