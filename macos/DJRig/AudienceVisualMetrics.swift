import Foundation

/// One external visual session. Producers and the main-thread canvas update scalar counters;
/// the reporting timer runs separately so it can report even if the producer never returns.
final class AudienceVisualMetrics: @unchecked Sendable {
    enum Outcome: Equatable {
        case accepted, waiting, slow, rejected, lost, unavailable
    }

    struct Summary: Sendable {
        var elapsed: TimeInterval = 0
        var accepted = 0
        var waiting = 0
        var slow = 0
        var rejected = 0
        var lost = 0
        var unavailable = 0
        var width = 0
        var height = 0
        var maxSample: TimeInterval = 0
        var published = 0
        var fallbacks = 0

        /// `app_published` counts new images delivered to SwiftUI, not TV presentation.
        var line: String {
            let elapsedMS = String(format: "%.2f", elapsed * 1000)
            let maxSampleMS = String(format: "%.2f", maxSample * 1000)
            return "elapsed_ms=\(elapsedMS) accepted=\(accepted) waiting=\(waiting) slow=\(slow) rejected=\(rejected)"
                + " lost=\(lost) unavailable=\(unavailable) input_px=\(width)x\(height) max_sample_ms=\(maxSampleMS)"
                + " app_published=\(published) fallbacks=\(fallbacks)"
        }

        mutating func count(_ outcome: Outcome, elapsed: TimeInterval, width: Int, height: Int) {
            switch outcome {
            case .accepted: accepted += 1
            case .waiting: waiting += 1
            case .slow: slow += 1
            case .rejected: rejected += 1
            case .lost: lost += 1
            case .unavailable: unavailable += 1
            }
            maxSample = max(maxSample, elapsed)
            if width > 0, height > 0 {
                self.width = width
                self.height = height
            }
        }
    }

    typealias Schedule = (@escaping () -> Void) -> () -> Void

    private static let reportQueue = DispatchQueue(label: "djrig.audience.metrics", qos: .utility)
    private let lock = NSLock()
    private let now: () -> TimeInterval
    // Called in report order under the lock. The run log only enqueues a bounded summary here.
    private let sink: (Summary) -> Void
    private var intervalStart: TimeInterval
    private var summary = Summary()
    private var reportedTerminalFailure = false
    private var finished = false
    private var cancelReports: (() -> Void)?

    init(
        now: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
        schedule: Schedule = AudienceVisualMetrics.scheduleReports,
        sink: @escaping (Summary) -> Void = { RigRunLog.shared.record(.visual($0)) }
    ) {
        self.now = now
        self.sink = sink
        intervalStart = now()
        cancelReports = schedule { [weak self] in self?.report() }
    }

    func sampled(_ outcome: Outcome, elapsed: TimeInterval, width: Int = 0, height: Int = 0) {
        lock.withLock {
            guard !finished else { return }
            summary.count(outcome, elapsed: elapsed, width: width, height: height)
            if !reportedTerminalFailure, outcome == .lost || outcome == .unavailable {
                reportedTerminalFailure = true
                emit()
            }
        }
    }

    func published() {
        lock.withLock {
            guard !finished else { return }
            summary.published += 1
        }
    }

    func fallback() {
        lock.withLock {
            guard !finished else { return }
            summary.fallbacks += 1
        }
    }

    func finish() {
        lock.withLock {
            guard !finished else { return }
            finished = true
            cancelReports?()
            cancelReports = nil
            emit()
        }
    }

    deinit { cancelReports?() }

    private func report() {
        lock.withLock {
            guard !finished else { return }
            emit()
        }
    }

    private func emit() {
        let timestamp = now()
        summary.elapsed = timestamp - intervalStart
        sink(summary)
        summary = Summary()
        intervalStart = timestamp
    }

    private static func scheduleReports(_ report: @escaping () -> Void) -> () -> Void {
        let timer = DispatchSource.makeTimerSource(queue: reportQueue)
        timer.setEventHandler(handler: report)
        timer.schedule(deadline: .now() + .seconds(5), repeating: .seconds(5), leeway: .milliseconds(100))
        timer.resume()
        return { timer.cancel() }
    }
}
