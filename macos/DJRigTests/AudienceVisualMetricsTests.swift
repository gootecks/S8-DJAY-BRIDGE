@testable import DJRig
import Foundation
import XCTest

final class AudienceVisualMetricsTests: XCTestCase {
    func testTerminalLossImmediatelyReportsOutcomesAndApplicationPublications() throws {
        let probe = Probe()
        let metrics = probe.metrics()
        metrics.sampled(.accepted, elapsed: 0.004, width: 1280, height: 720)
        metrics.sampled(.waiting, elapsed: 0.002)
        metrics.sampled(.slow, elapsed: 0.375, width: 1280, height: 720)
        metrics.sampled(.rejected, elapsed: 0.025, width: 1920, height: 1080)
        metrics.published()
        metrics.fallback()
        XCTAssertTrue(probe.summaries.isEmpty)

        probe.time += 2
        metrics.sampled(.lost, elapsed: 0.001)

        let report = try XCTUnwrap(probe.summaries.first)
        XCTAssertEqual(probe.summaries.count, 1)
        XCTAssertEqual(
            report.line,
            "elapsed_ms=2000.00 accepted=1 waiting=1 slow=1 rejected=1 lost=1 unavailable=0"
                + " input_px=1920x1080 max_sample_ms=375.00 app_published=1 fallbacks=1"
        )
    }

    func testUnavailableAtStartupIsReportedWithoutWaitingForTimer() throws {
        let probe = Probe()
        let metrics = probe.metrics()
        probe.time += 0.125
        metrics.sampled(.unavailable, elapsed: 0.125)

        let report = try XCTUnwrap(probe.summaries.first)
        XCTAssertEqual(report.unavailable, 1)
        XCTAssertEqual(report.elapsed, 0.125)
        XCTAssertEqual(report.maxSample, 0.125)
        XCTAssertEqual(report.published, 0)
    }

    func testPeriodicReportsContinueThroughProducerStallWithFreshIntervals() {
        let probe = Probe()
        let metrics = probe.metrics()
        metrics.sampled(.accepted, elapsed: 0.025, width: 1280, height: 720)
        metrics.published()
        metrics.fallback()
        probe.advanceTimer(by: 5)
        // The producer has stopped returning; only the independent reporter ticks now.
        probe.advanceTimer(by: 5)

        XCTAssertEqual(probe.summaries.map(\.elapsed), [5, 5])
        XCTAssertEqual(probe.summaries.map(\.accepted), [1, 0])
        XCTAssertEqual(probe.summaries.map(\.width), [1280, 0])
        XCTAssertEqual(probe.summaries.map(\.height), [720, 0])
        XCTAssertEqual(probe.summaries.map(\.maxSample), [0.025, 0])
        XCTAssertEqual(probe.summaries.map(\.published), [1, 0])
        XCTAssertEqual(probe.summaries.map(\.fallbacks), [1, 0])
    }

    func testFinishFlushesPartialIntervalAndIgnoresLateWork() {
        let probe = Probe()
        let metrics = probe.metrics()
        probe.advanceTimer(by: 5)
        probe.time += 2
        metrics.sampled(.waiting, elapsed: 0.125)
        metrics.fallback()
        metrics.finish()

        metrics.sampled(.lost, elapsed: 0.75)
        metrics.published()
        metrics.fallback()
        probe.advanceTimer(by: 5) // A timer callback already dequeued before cancellation.
        metrics.finish()

        XCTAssertEqual(probe.cancellations, 1)
        XCTAssertEqual(probe.summaries.map(\.elapsed), [5, 2])
        XCTAssertEqual(probe.summaries.map(\.waiting), [0, 1])
        XCTAssertEqual(probe.summaries.map(\.lost), [0, 0])
        XCTAssertEqual(probe.summaries.map(\.published), [0, 0])
        XCTAssertEqual(probe.summaries.map(\.fallbacks), [0, 1])
    }

    private final class Probe {
        var time: TimeInterval = 100
        var summaries: [AudienceVisualMetrics.Summary] = []
        var cancellations = 0
        private var report: (() -> Void)?

        func metrics() -> AudienceVisualMetrics {
            AudienceVisualMetrics(now: { self.time }, schedule: schedule, sink: { self.summaries.append($0) })
        }

        func advanceTimer(by elapsed: TimeInterval) {
            time += elapsed
            report?()
        }

        private func schedule(_ callback: @escaping () -> Void) -> () -> Void {
            report = callback
            return { self.cancellations += 1 }
        }
    }
}
