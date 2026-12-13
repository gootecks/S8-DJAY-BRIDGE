import Combine
@testable import DJRig
import Foundation
import XCTest

final class RigServiceTests: XCTestCase {
    @MainActor
    func testColdStartDoesNotProbeWithoutAnExplicitOptIn() async throws {
        let fixture = try ServiceFixture()
        defer { fixture.clear() }
        fixture.service.start()
        await fixture.service.stop()

        XCTAssertFalse(fixture.service.configured)
        XCTAssertNil(fixture.defaults.string(forKey: RigService.preferenceKey))
        XCTAssertEqual(fixture.runtime.calls, [])
    }

    @MainActor
    func testPersistedOptInClaimsBeforeCheckingPortsAndLaunchesOnce() async throws {
        let fixture = try ServiceFixture()
        defer { fixture.clear() }
        fixture.service.configure(fixture.executable)
        XCTAssertEqual(fixture.runtime.calls, [])
        let restored = RigService(defaults: fixture.defaults, runtime: fixture.runtime)
        XCTAssertTrue(restored.configured)
        let (started, subscription) = observe("service started", on: restored)
        defer { subscription.cancel() }

        restored.start()
        restored.start()
        await fulfillment(of: [started], timeout: 1)
        restored.start()
        await restored.stop()

        XCTAssertEqual(fixture.runtime.calls.prefix(3), [.claim, .probe, .launch(fixture.executable)])
        XCTAssertEqual(fixture.runtime.launches, [fixture.executable])
        XCTAssertEqual(fixture.runtime.children.map(\.stopCount), [1])
        XCTAssertTrue(restored.configured)
        XCTAssertEqual(fixture.defaults.string(forKey: RigService.preferenceKey), fixture.executable.path)
    }

    @MainActor
    func testExternalProducerAndUnverifiedPortsPreventLaunchAndSurviveStop() async throws {
        let cases: [(RigServicePorts, String)] = [
            (.telemetryOccupied, "Telemetry port is already in use"),
            (.oscOccupied, "OSC port is already in use"),
            (.unverified, "Could not verify")
        ]
        for (ports, message) in cases {
            let fixture = try ServiceFixture()
            defer { fixture.clear() }
            fixture.runtime.availability = [ports]
            let (blocked, subscription) = observe(message, on: fixture.service)
            defer { subscription.cancel() }

            fixture.service.start()
            fixture.service.configure(fixture.executable)
            await fulfillment(of: [blocked], timeout: 1)
            await fixture.service.stop()

            XCTAssertEqual(fixture.runtime.calls, [.claim, .probe])
            XCTAssertTrue(fixture.runtime.children.isEmpty)
        }
    }

    @MainActor
    func testAnotherRigClaimPreventsEvenAProbe() async throws {
        let fixture = try ServiceFixture()
        defer { fixture.clear() }
        fixture.runtime.claimAvailable = false
        let (blocked, subscription) = observe("Another DJ Rig", on: fixture.service)
        defer { subscription.cancel() }

        fixture.service.configure(fixture.executable)
        fixture.service.start()
        await fulfillment(of: [blocked], timeout: 1)
        await fixture.service.stop()

        XCTAssertEqual(fixture.runtime.calls, [.claim])
    }

    @MainActor
    func testSpawnFailureIsReportedWithoutRestartOrCleanupOfAnUnownedProcess() async throws {
        let fixture = try ServiceFixture()
        defer { fixture.clear() }
        fixture.runtime.failLaunch = true
        let (failed, subscription) = observe("Could not start", on: fixture.service)
        defer { subscription.cancel() }

        fixture.service.configure(fixture.executable)
        fixture.service.start()
        await fulfillment(of: [failed], timeout: 1)
        await fixture.service.stop()

        XCTAssertEqual(fixture.runtime.calls, [.claim, .probe, .launch(fixture.executable)])
        XCTAssertTrue(fixture.runtime.children.isEmpty)
    }

    @MainActor
    func testCrashRechecksPortsWithBoundedBackoff() async throws {
        let fixture = try ServiceFixture()
        defer { fixture.clear() }
        fixture.runtime.crashOnMonitor = true
        let (exhausted, subscription) = observe("stopped repeatedly", on: fixture.service)
        defer { subscription.cancel() }

        fixture.service.configure(fixture.executable)
        fixture.service.start()
        await fulfillment(of: [exhausted], timeout: 1)
        await fixture.service.stop()

        let launch = ServiceRuntime.Call.launch(fixture.executable)
        XCTAssertEqual(fixture.runtime.calls, [
            .claim, .probe, launch, .delay(500), .delay(250),
            .probe, launch, .delay(500), .delay(500),
            .probe, launch, .delay(500), .delay(1000),
            .probe, launch, .delay(500)
        ])
        XCTAssertEqual(fixture.runtime.children.map(\.stopCount), [0, 0, 0, 0])
    }

    @MainActor
    func testCrashDoesNotReplaceAnExternalServiceThatTakesOverTheEndpoint() async throws {
        let fixture = try ServiceFixture()
        defer { fixture.clear() }
        fixture.runtime.crashOnMonitor = true
        fixture.runtime.availability = [.available, .telemetryOccupied]
        let (external, subscription) = observe("Telemetry port is already in use", on: fixture.service)
        defer { subscription.cancel() }

        fixture.service.configure(fixture.executable)
        fixture.service.start()
        await fulfillment(of: [external], timeout: 1)
        await fixture.service.stop()

        XCTAssertEqual(fixture.runtime.launches, [fixture.executable])
        XCTAssertEqual(fixture.runtime.children.map(\.stopCount), [0])
        XCTAssertEqual(fixture.runtime.calls.last, .probe)
    }

    @MainActor
    func testOptOutWhileLaunchIsPendingStopsOnlyTheOwnedChild() async throws {
        let fixture = try ServiceFixture()
        defer { fixture.clear() }
        let launching = expectation(description: "launch suspended")
        fixture.runtime.onDeferredLaunch = { launching.fulfill() }
        let (cleared, subscription) = observe("not configured", on: fixture.service, skippingInitial: true)
        defer { subscription.cancel() }

        fixture.service.start()
        fixture.service.configure(fixture.executable)
        await fulfillment(of: [launching], timeout: 1)
        fixture.service.configure(nil)
        fixture.service.start()
        fixture.runtime.finishLaunch()
        await fulfillment(of: [cleared], timeout: 1)
        await fixture.service.stop()

        XCTAssertEqual(fixture.runtime.launches, [fixture.executable])
        XCTAssertEqual(fixture.runtime.children.map(\.stopCount), [1])
        XCTAssertFalse(fixture.service.configured)
        XCTAssertNil(fixture.defaults.string(forKey: RigService.preferenceKey))
    }

    @MainActor
    func testStopTimeoutPreventsReplacementWhileOwnedProcessLives() async throws {
        let fixture = try ServiceFixture()
        defer { fixture.clear() }
        fixture.runtime.refuseStop = true
        let (started, startedSubscription) = observe("service started", on: fixture.service)
        defer { startedSubscription.cancel() }
        fixture.service.configure(fixture.executable)
        fixture.service.start()
        await fulfillment(of: [started], timeout: 1)
        await fixture.service.stop()
        XCTAssertTrue(fixture.service.status.contains("did not stop"))

        let (waiting, waitingSubscription) = observe("still stopping", on: fixture.service)
        defer { waitingSubscription.cancel() }
        fixture.service.start()
        await fulfillment(of: [waiting], timeout: 1)
        fixture.runtime.children.last?.refusesStop = false
        await fixture.service.stop()

        XCTAssertEqual(fixture.runtime.launches, [fixture.executable])
        XCTAssertEqual(fixture.runtime.children.map(\.stopCount), [2])
    }

    func testSocketListingIncludesWildcardIPv6AndNonLoopbackOccupants() {
        let tcp = "f8\ntIPv4\nPTCP\nn192.0.2.5:10002\nTST=LISTEN\n"
        let udp4 = "f4\ntIPv4\nPUDP\nn*:10000\n"
        let udp6 = "f5\ntIPv6\nPUDP\nn[fe80::1%en0]:10000\n"
        let process = "p512\n"
        XCTAssertEqual(RigServiceSocketCheck.inspect(process + tcp), .telemetryOccupied)
        XCTAssertEqual(RigServiceSocketCheck.inspect(process + udp4), .oscOccupied)
        XCTAssertEqual(RigServiceSocketCheck.inspect(process + udp6), .oscOccupied)
        XCTAssertEqual(RigServiceSocketCheck.inspect(process + udp4 + "p513\n" + tcp), .telemetryOccupied)
    }

    func testSocketListingAcceptsUnboundDatagramsWithoutHidingASharedPort() {
        let unbound = "p512\nf4\ntIPv4\nPUDP\nn*:*\nf5\ntIPv6\nPUDP\nn*:*\n"
        let occupied = "f6\ntIPv4\nPUDP\nn*:10000\n"
        XCTAssertEqual(RigServiceSocketCheck.inspect(unbound), .available)
        XCTAssertEqual(RigServiceSocketCheck.inspect(unbound + occupied), .oscOccupied)
    }

    func testSocketListingExaminesLocalPortAndDoesNotMistakeConnectionsForListeners() {
        let established = "p512\nf8\ntIPv4\nPTCP\nn127.0.0.1:54321->192.0.2.5:10002\nTST=ESTABLISHED\n"
        let connected = "f9\ntIPv6\nPUDP\nn[::1]:54321->[::1]:10000\n"
        let connectedOSC = "f10\ntIPv6\nPUDP\nn[::1]:10000->[::1]:54321\n"
        XCTAssertEqual(RigServiceSocketCheck.inspect(established + connected), .available)
        XCTAssertEqual(RigServiceSocketCheck.inspect(established + connectedOSC), .oscOccupied)
    }

    func testSocketListingFailsClosedOnMissingOrUnrelatedData() {
        let pfkeyOnly = "Active PF_KEY sockets\nProto Recv-Q Send-Q Local Address Foreign Address (state)\n"
        let usable = "p512\nf4\ntIPv4\nPUDP\nn*:5353\n"
        let incomplete = [
            "", pfkeyOnly, "p512\n", "f4\ntIPv4\nPUDP\nn*:10000\n", "p512\nf4\ntIPv4\nn*:10000\n",
            "p512\nf4\ntIPv4\nPTCP\nn*:10002\n", "p512\nf4\ntunix\nPUDP\nn*:10000\n",
            "p512\nf4\ntIPv6\nPUDP\nn*:djay\n", usable + "f5\ntIPv6\nPUDP\n", String(usable.dropLast()),
            "p512\nf4\ntIPv4\nPTCP\nn*:*\nTST=CLOSED\n", "p512\nf4\ntIPv4\nPUDP\nn*:*->192.0.2.5:10000\n"
        ]
        for table in incomplete {
            XCTAssertEqual(RigServiceSocketCheck.inspect(table), .unverified, table)
        }
    }

    @MainActor
    private func observe(
        _ text: String,
        on service: RigService,
        skippingInitial: Bool = false
    ) -> (XCTestExpectation, AnyCancellable) {
        let reached = expectation(description: text)
        let subscription = service.$status.dropFirst(skippingInitial ? 1 : 0).first { $0.contains(text) }
            .sink { _ in reached.fulfill() }
        return (reached, subscription)
    }
}

@MainActor
private struct ServiceFixture {
    let suite = "DJRigTests.RigService.\(UUID())"
    let defaults: UserDefaults
    let runtime = ServiceRuntime()
    let service: RigService
    let executable = URL(fileURLWithPath: "/opt/Chosen Companion/djay-telemetry")

    init() throws {
        defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        service = RigService(defaults: defaults, runtime: runtime)
    }

    func clear() {
        defaults.removePersistentDomain(forName: suite)
    }
}

@MainActor
private final class ServiceRuntime: RigServiceRuntime {
    enum Call: Equatable {
        case claim
        case probe
        case launch(URL)
        case delay(UInt64)
    }

    private(set) var calls: [Call] = []
    private(set) var children: [ServiceChild] = []
    var availability: [RigServicePorts] = []
    var claimAvailable = true
    var failLaunch = false
    var crashOnMonitor = false
    var refuseStop = false
    var onDeferredLaunch: (() -> Void)?
    private var pendingLaunch: CheckedContinuation<Void, Never>?

    var launches: [URL] {
        calls.compactMap { call in
            guard case let .launch(url) = call else { return nil }
            return url
        }
    }

    func acquire() async throws -> (any RigServiceLease)? {
        calls.append(.claim)
        return claimAvailable ? ServiceLease() : nil
    }

    func ports() async -> RigServicePorts {
        calls.append(.probe)
        return availability.isEmpty ? .available : availability.removeFirst()
    }

    func launch(_ executable: URL, holding _: any RigServiceLease) async throws -> any RigServiceChild {
        calls.append(.launch(executable))
        if failLaunch {
            throw CocoaError(.fileNoSuchFile)
        }
        if let onDeferredLaunch {
            await withCheckedContinuation { continuation in
                pendingLaunch = continuation
                onDeferredLaunch()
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

    func pause(milliseconds: UInt64) async throws {
        calls.append(.delay(milliseconds))
        if let child = children.last, child.isRunning {
            if crashOnMonitor {
                child.isRunning = false
            } else {
                // The test controls this live process; cancellation wakes the monitor for shutdown.
                try await Task.sleep(nanoseconds: 60_000_000_000)
            }
        }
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
