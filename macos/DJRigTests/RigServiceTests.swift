import Combine
@testable import DJRig
import Foundation
import XCTest

final class RigServiceTests: XCTestCase {
    @MainActor
    func testColdStartClaimsChecksAndStartsOnlyOneOwnedChild() async throws {
        let runtime = ServiceRuntime()
        let service = RigService(runtime: runtime)
        let (started, subscription) = observe("waiting for a compatible feed", on: service)
        defer { subscription.cancel() }

        service.start()
        service.start()
        await fulfillment(of: [started], timeout: 1)
        XCTAssertFalse(service.status.contains("Using bundled"))
        try service.observe(idleReadout())
        XCTAssertEqual(service.status, "Using bundled djaykit.")
        service.start()
        await service.stop()

        XCTAssertEqual(runtime.calls, [.claim, .probe, .launch, .delay(500)])
        XCTAssertEqual(runtime.children.map(\.stopCount), [1])
    }

    @MainActor
    func testExternalBaselineWithoutTelemetryPreventsLaunchAndSurvivesStop() async throws {
        let runtime = ServiceRuntime()
        let service = RigService(runtime: runtime)
        let waiting = expectation(description: "external service monitored")
        runtime.onPause = { waiting.fulfill() }
        let replayed = try idleReadout()
        XCTAssertEqual(replayed.health, "No telemetry")
        XCTAssertNil(replayed.source)
        XCTAssertTrue(replayed.deckReadings.isEmpty)
        XCTAssertTrue(replayed.isServiceConnected)
        XCTAssertFalse(replayed.hasLiveDeckData)

        service.observe(replayed)
        service.start()
        await fulfillment(of: [waiting], timeout: 1)
        XCTAssertEqual(service.status, "Using an existing djaykit service.")
        await service.stop()

        XCTAssertEqual(runtime.calls, [.delay(1000)])
        XCTAssertTrue(runtime.children.isEmpty)
    }

    @MainActor
    func testExternalDisappearanceRechecksPortsBeforeStartingBundledChild() async throws {
        let runtime = ServiceRuntime()
        let service = RigService(runtime: runtime)
        let waiting = expectation(description: "external service monitored")
        runtime.onPause = { waiting.fulfill() }
        let (started, subscription) = observe("Bundled djaykit started", on: service)
        defer { subscription.cancel() }

        try service.observe(idleReadout())
        service.start()
        await fulfillment(of: [waiting], timeout: 1)
        service.observe(RigFeedState(phase: .offline).snapshot(at: 6000))
        runtime.onPause = nil
        runtime.resumeMonitor()
        await fulfillment(of: [started], timeout: 1)
        await service.stop()

        XCTAssertEqual(runtime.calls, [.delay(1000), .claim, .probe, .launch, .delay(500)])
        XCTAssertEqual(runtime.children.map(\.stopCount), [1])
    }

    @MainActor
    func testOccupiedOrUnverifiedPortsPreventLaunchWithoutCompatibleBaseline() async {
        let cases: [(RigServicePorts, String)] = [
            (.telemetryOccupied, "Deck feed port 10002 is in use"),
            (.oscOccupied, "OSC port 10000 is in use"),
            (.unverified, "Could not verify")
        ]
        for (ports, message) in cases {
            let runtime = ServiceRuntime()
            let service = RigService(runtime: runtime)
            runtime.availability = [ports]
            let (blocked, subscription) = observe(message, on: service)
            defer { subscription.cancel() }
            let unvalidated = RigFeedState(phase: .open, openedAt: 1000).snapshot(at: 2000)
            XCTAssertFalse(unvalidated.isServiceConnected)
            service.observe(unvalidated)

            service.start()
            await fulfillment(of: [blocked], timeout: 1)
            await service.stop()

            XCTAssertEqual(runtime.calls, [.claim, .probe, .delay(1000)])
            XCTAssertTrue(runtime.children.isEmpty)
        }
    }

    @MainActor
    func testAnotherRigClaimPreventsEvenAProbe() async {
        let runtime = ServiceRuntime()
        let service = RigService(runtime: runtime)
        runtime.claimAvailable = false
        let (blocked, subscription) = observe("Another DJ Rig", on: service)
        defer { subscription.cancel() }

        service.start()
        await fulfillment(of: [blocked], timeout: 1)
        await service.stop()

        XCTAssertEqual(runtime.calls, [.claim, .delay(1000)])
    }

    @MainActor
    func testMissingBundleRemainsOfflineAndCanUseALaterExternalService() async throws {
        let runtime = ServiceRuntime()
        let service = RigService(runtime: runtime)
        runtime.bundleAvailable = false
        let (missing, subscription) = observe("missing or not executable", on: service)
        defer { subscription.cancel() }

        service.start()
        await fulfillment(of: [missing], timeout: 1)
        try service.observe(idleReadout())
        XCTAssertEqual(service.status, "Using an existing djaykit service.")
        await service.stop()

        XCTAssertEqual(runtime.calls, [.claim, .probe, .launch])
        XCTAssertTrue(runtime.children.isEmpty)
    }

    @MainActor
    func testSpawnFailureIsReportedWithoutCleaningUpAnUnownedProcess() async {
        let runtime = ServiceRuntime()
        let service = RigService(runtime: runtime)
        runtime.failLaunch = true
        let (failed, subscription) = observe("Could not start bundled djaykit", on: service)
        defer { subscription.cancel() }

        service.start()
        await fulfillment(of: [failed], timeout: 1)
        await service.stop()

        XCTAssertEqual(runtime.calls, [.claim, .probe, .launch])
        XCTAssertTrue(runtime.children.isEmpty)
    }

    @MainActor
    func testCrashRechecksPortsWithBoundedBackoff() async {
        let runtime = ServiceRuntime()
        let service = RigService(runtime: runtime)
        runtime.crashOnMonitor = true
        let (exhausted, subscription) = observe("stopped repeatedly", on: service)
        defer { subscription.cancel() }

        service.start()
        await fulfillment(of: [exhausted], timeout: 1)
        await service.stop()

        XCTAssertEqual(runtime.calls, [
            .claim, .probe, .launch, .delay(500), .delay(250),
            .claim, .probe, .launch, .delay(500), .delay(500),
            .claim, .probe, .launch, .delay(500), .delay(1000),
            .claim, .probe, .launch, .delay(500)
        ])
        XCTAssertEqual(runtime.children.map(\.stopCount), [0, 0, 0, 0])
    }

    @MainActor
    func testCrashDoesNotReplaceAnExternalServiceThatTakesOverTheEndpoint() async throws {
        let runtime = ServiceRuntime()
        let service = RigService(runtime: runtime)
        runtime.crashOnMonitor = true
        runtime.availability = [.available, .telemetryOccupied]
        let (blocked, subscription) = observe("Deck feed port 10002 is in use", on: service)
        defer { subscription.cancel() }

        service.start()
        await fulfillment(of: [blocked], timeout: 1)
        try service.observe(idleReadout())
        XCTAssertEqual(service.status, "Using an existing djaykit service.")
        await service.stop()

        XCTAssertEqual(runtime.calls, [
            .claim, .probe, .launch, .delay(500), .delay(250), .claim, .probe, .delay(1000)
        ])
        XCTAssertEqual(runtime.children.map(\.stopCount), [0])
    }

    @MainActor
    func testQuitWhileLaunchIsPendingStopsOnlyTheOwnedChild() async {
        let runtime = ServiceRuntime()
        let service = RigService(runtime: runtime)
        let launching = expectation(description: "launch suspended")
        let cancelled = expectation(description: "shutdown cancelled the pending launch")
        runtime.onDeferredLaunch = { launching.fulfill() }
        runtime.onLaunchCancelled = { cancelled.fulfill() }

        service.start()
        await fulfillment(of: [launching], timeout: 1)
        async let stopped: Void = service.stop()
        await fulfillment(of: [cancelled], timeout: 1)
        runtime.finishLaunch()
        await stopped

        XCTAssertEqual(runtime.calls.filter { $0 == .launch }, [.launch])
        XCTAssertEqual(runtime.children.map(\.stopCount), [1])
    }

    @MainActor
    func testStopTimeoutPreventsReplacementWhileOwnedProcessLives() async {
        let runtime = ServiceRuntime()
        let service = RigService(runtime: runtime)
        runtime.refuseStop = true
        let (started, startedSubscription) = observe("Bundled djaykit started", on: service)
        defer { startedSubscription.cancel() }
        service.start()
        await fulfillment(of: [started], timeout: 1)
        await service.stop()
        XCTAssertTrue(service.status.contains("did not stop"))

        let (waiting, waitingSubscription) = observe("still stopping", on: service)
        defer { waitingSubscription.cancel() }
        service.start()
        await fulfillment(of: [waiting], timeout: 1)
        runtime.children.last?.refusesStop = false
        await service.stop()

        XCTAssertEqual(runtime.calls.filter { $0 == .launch }, [.launch])
        XCTAssertEqual(runtime.children.map(\.stopCount), [2])
    }

    func testFreshSourceAloneIsNotFreshDeckTelemetry() throws {
        var state = RigFeedState(phase: .open, requestedAt: 5000, openedAt: 5001)
        let decoder = HubFrame.makeDecoder()
        let source = try JSONSerialization.data(withJSONObject: rigSource(1, at: 5005))
        try state.receive(decoder.decode(HubFrame.self, from: source), at: 5005)

        let sourceOnly = state.snapshot(at: 5005)
        XCTAssertTrue(sourceOnly.isServiceConnected)
        XCTAssertFalse(sourceOnly.hasLiveDeckData)

        let unknown = try JSONSerialization.data(withJSONObject: rigDeck(2, at: 5007, with: [
            "state": "unknown", "load_generation": 0, "loaded": NSNull(), "playing": NSNull(),
            "playing_source": NSNull(), "title": NSNull(), "artist": NSNull()
        ]))
        try state.receive(decoder.decode(HubFrame.self, from: unknown), at: 5007)
        let waiting = state.snapshot(at: 5007)
        XCTAssertTrue(waiting.isServiceConnected)
        XCTAssertFalse(waiting.hasLiveDeckData)

        let deck = try JSONSerialization.data(withJSONObject: rigDeck(3, at: 5010, with: [
            "state": "paused", "playing": false, "playing_source": "inferred", "load_generation": 1
        ]))
        try state.receive(decoder.decode(HubFrame.self, from: deck), at: 5010)
        let loaded = state.snapshot(at: 5010)
        XCTAssertTrue(loaded.hasLiveDeckData)
        XCTAssertNil(loaded.deckReadings[3]?.observedPlaying)
        let stale = state.snapshot(at: 6010)
        XCTAssertTrue(stale.isServiceConnected)
        XCTAssertFalse(stale.hasLiveDeckData)
    }

    private func idleReadout() throws -> RigReadout {
        var state = RigFeedState(phase: .open, requestedAt: 5010, openedAt: 5020)
        let bytes = try JSONSerialization.data(withJSONObject: rigSource(1, at: 5000, state: "unknown"))
        try state.receive(HubFrame.makeDecoder().decode(HubFrame.self, from: bytes), at: 5020)
        return state.snapshot(at: 5020)
    }

    @MainActor
    private func observe(_ text: String, on service: RigService) -> (XCTestExpectation, AnyCancellable) {
        let reached = expectation(description: text)
        let subscription = service.$status.first { $0.contains(text) }.sink { _ in reached.fulfill() }
        return (reached, subscription)
    }
}

@MainActor
private final class ServiceRuntime: RigServiceRuntime {
    enum Call: Equatable {
        case claim
        case probe
        case launch
        case delay(UInt64)
    }

    private(set) var calls: [Call] = []
    private(set) var children: [ServiceChild] = []
    var availability: [RigServicePorts] = []
    var claimAvailable = true
    var bundleAvailable = true
    var failLaunch = false
    var crashOnMonitor = false
    var refuseStop = false
    var onDeferredLaunch: (() -> Void)?
    var onLaunchCancelled: (@Sendable () -> Void)?
    var onPause: (() -> Void)?
    private var pendingLaunch: CheckedContinuation<Void, Never>?
    private var monitor: Task<Void, any Error>?
    private var crashBackoffPending = false

    func acquire() async throws -> (any RigServiceLease)? {
        calls.append(.claim)
        return claimAvailable ? ServiceLease() : nil
    }

    func ports() async -> RigServicePorts {
        calls.append(.probe)
        return availability.isEmpty ? .available : availability.removeFirst()
    }

    func launchBundled(holding _: any RigServiceLease) async throws -> (any RigServiceChild)? {
        calls.append(.launch)
        if failLaunch {
            throw CocoaError(.fileReadNoPermission)
        }
        guard bundleAvailable else { return nil }
        if let onDeferredLaunch, let onLaunchCancelled {
            await withTaskCancellationHandler {
                await withCheckedContinuation { continuation in
                    pendingLaunch = continuation
                    onDeferredLaunch()
                }
            } onCancel: {
                onLaunchCancelled()
            }
        }
        let child = ServiceChild(refusesStop: refuseStop)
        children.append(child)
        return child
    }

    func finishLaunch() {
        pendingLaunch?.resume()
        pendingLaunch = nil
    }

    func resumeMonitor() {
        monitor?.cancel()
    }

    func pause(milliseconds: UInt64) async throws {
        calls.append(.delay(milliseconds))
        if let child = children.last, child.isRunning, crashOnMonitor {
            crashBackoffPending = true
            child.isRunning = false
            return
        }
        if crashBackoffPending {
            crashBackoffPending = false
            return
        }
        // Tests control rechecks; cancellation still wakes a paused supervisor on quit.
        let monitor = Task { try await Task.sleep(nanoseconds: 60_000_000_000) }
        self.monitor = monitor
        onPause?()
        await withTaskCancellationHandler {
            _ = await monitor.result
        } onCancel: {
            monitor.cancel()
        }
        self.monitor = nil
        try Task.checkCancellation()
    }
}

private final class ServiceLease: RigServiceLease {}

/// The test runtime and all test inspection run on the main actor.
private final class ServiceChild: RigServiceChild, @unchecked Sendable {
    private(set) var stopCount = 0
    var isRunning = true
    var refusesStop: Bool

    init(refusesStop: Bool) {
        self.refusesStop = refusesStop
    }

    func stop() async -> Bool {
        stopCount += 1
        if refusesStop {
            return false
        }
        isRunning = false
        return true
    }
}
