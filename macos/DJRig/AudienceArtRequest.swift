import CoreGraphics
import Foundation

/// Everything the audience renderer may look at. Only public scene data and an optional,
/// already-validated frame; no private model or file path can reach the drawing code.
struct AudienceArtRequest: @unchecked Sendable {
    var scene: PublicScene
    var width: Int
    var height: Int
    /// Seconds since the canvas appeared; drives deterministic animation.
    var phase: Double
    /// Used only by `.visual`, and only when a fresh frame was offered.
    var frame: CGImage?

    static let minDimension = 16
    static let maxLongSide = 3840

    /// Pixel size for a view of `points` at `scale`; nil when the view has no drawable area.
    static func pixelSize(points: CGSize, scale: CGFloat) -> (width: Int, height: Int)? {
        guard points.width.isFinite, points.height.isFinite, scale.isFinite, scale > 0 else { return nil }
        var width = points.width * scale
        var height = points.height * scale
        guard width >= CGFloat(minDimension), height >= CGFloat(minDimension) else { return nil }
        let longSide = max(width, height)
        if longSide > CGFloat(maxLongSide) {
            let shrink = CGFloat(maxLongSide) / longSide
            width *= shrink
            height *= shrink
        }
        return (max(minDimension, Int(width.rounded())), max(minDimension, Int(height.rounded())))
    }
}

/// Bounded single-slot input for an optional external frame producer. Latest frame wins; a frame
/// older than `maxAge` or with unusable dimensions is never shown. Nothing here knows who produces
/// frames, and no producer is bundled or implied.
final class AudienceFrameMailbox: @unchecked Sendable {
    static let maxDimension = 4096

    let metrics: AudienceVisualMetrics?
    private let lock = NSLock()
    private let now: () -> Date
    private var frame: CGImage?
    private var offered = Date.distantPast
    private var retired = false
    private var observer: (id: ObjectIdentifier, wake: @MainActor () -> Void)?
    private var wakePending = false
    private var wakeQueued = false

    init(metrics: AudienceVisualMetrics? = nil, now: @escaping () -> Date = Date.init) {
        self.metrics = metrics
        self.now = now
    }

    @MainActor
    func observe(_ id: ObjectIdentifier, wake: @escaping @MainActor () -> Void) {
        lock.lock()
        observer = (id, wake)
        wakePending = false
        lock.unlock()
    }

    @MainActor
    func removeObserver(_ id: ObjectIdentifier) {
        lock.lock()
        if observer?.id == id {
            observer = nil
            wakePending = false
        }
        lock.unlock()
    }

    /// Called with the slot locked. The task carries no frame or subscriber: a
    /// burst wakes the canvas once, and a detached subscriber is never called.
    private func queueWake() {
        guard observer != nil else { return }
        wakePending = true
        guard !wakeQueued else { return }
        wakeQueued = true
        Task { @MainActor [weak self] in self?.deliverWake() }
    }

    @MainActor
    private func deliverWake() {
        lock.lock()
        let wake = wakePending ? observer?.wake : nil
        wakePending = false
        wakeQueued = false
        lock.unlock()
        wake?()
    }

    /// Replaces the held frame. Returns false and keeps nothing new when the size is unusable.
    @discardableResult
    func offer(_ image: CGImage) -> Bool {
        guard (AudienceArtRequest.minDimension ... Self.maxDimension).contains(image.width),
              (AudienceArtRequest.minDimension ... Self.maxDimension).contains(image.height) else { return false }
        let stamp = now()
        lock.lock()
        defer { lock.unlock() }
        guard !retired else { return false }
        frame = image
        offered = stamp
        queueWake()
        return true
    }

    func clear() {
        lock.lock()
        clearFrame()
        lock.unlock()
    }

    /// A producer that returns after its session stopped may no longer fill this slot.
    func retire() {
        lock.lock()
        retired = true
        clearFrame()
        lock.unlock()
    }

    private func clearFrame() {
        guard frame != nil else { return }
        frame = nil
        queueWake()
    }

    /// The held frame if it was offered within `maxAge` seconds; a clock that moved backwards counts as stale.
    func latest(maxAge: TimeInterval) -> CGImage? {
        let current = now()
        lock.lock()
        defer { lock.unlock() }
        guard let frame else { return nil }
        let age = current.timeIntervalSince(offered)
        return age >= 0 && age <= maxAge ? frame : nil
    }
}

/// Renders on its own serial queue. At most one request waits; a newer one replaces it, so a slow
/// renderer can delay pictures but never the caller, and never builds a backlog.
final class AudienceArtEngine: @unchecked Sendable {
    typealias Renderer = @Sendable (AudienceArtRequest) -> CGImage?
    typealias Delivery = @Sendable (UInt64, CGImage?) -> Void

    private let lock = NSLock()
    private let queue = DispatchQueue(label: "djrig.audience.art", qos: .userInitiated)
    private let renderer: Renderer
    private let deliver: Delivery
    private var pending: (sequence: UInt64, request: AudienceArtRequest)?
    private var running = false
    private var counter: UInt64 = 0

    init(renderer: @escaping Renderer = { AudienceArtRenderer.render($0) }, deliver: @escaping Delivery) {
        self.renderer = renderer
        self.deliver = deliver
    }

    /// Highest sequence number handed out so far.
    var latestSequence: UInt64 {
        lock.lock()
        defer { lock.unlock() }
        return counter
    }

    @discardableResult
    func submit(_ request: AudienceArtRequest) -> UInt64 {
        lock.lock()
        counter += 1
        let sequence = counter
        pending = (sequence, request)
        let launch = !running
        running = true
        lock.unlock()
        if launch {
            queue.async { self.drain() }
        }
        return sequence
    }

    private func drain() {
        while true {
            lock.lock()
            guard let job = pending else {
                running = false
                lock.unlock()
                return
            }
            pending = nil
            lock.unlock()
            deliver(job.sequence, renderer(job.request))
        }
    }
}
