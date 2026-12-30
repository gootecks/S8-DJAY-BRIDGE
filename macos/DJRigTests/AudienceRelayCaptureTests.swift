import Combine
@testable import DJRig
import SwiftUI
import XCTest

@MainActor
final class AudienceRelayCaptureTests: XCTestCase {
    func testHostedRelayControls() async throws {
        let started = expectation(description: "isolated stand-in start")
        let manager = makeRelayManager(backend: relayTestBackend(started: started))
        let relay = manager.relay
        let view = VStack {
            AudienceRelayStatus(relay: relay)
            AudienceRelaySetup(manager: manager, relay: relay)
        }
        .padding(16)
        .environment(\.operatorTargetMarkers, true)
        let host = OperatorHost(view, size: CGSize(width: 730, height: 320))
        defer { host.close(); manager.shutdown() }
        let captures = OperatorOutput()

        host.settle { host.targetView("audience.relayReceiver") != nil }
        XCTAssertEqual(relay.state, .off)
        XCTAssertNotNil(host.targetView("audience.relayStart"))
        try captures.save(host.render(), named: "audience-relay-off")

        manager.locked = true
        host.settle { host.targetView("audience.relayDenial") != nil }
        XCTAssertNil(manager.relayRequest)
        try captures.save(host.render(), named: "audience-relay-locked")

        manager.locked = false
        manager.recordSystemAudio(AudienceAudioDevice(uid: "airplay", name: "m1", isAirPlay: true))
        host.settle { host.targetView("audience.relayDenial") != nil }
        try captures.save(host.render(), named: "audience-relay-system-default-warning")
        manager.recordSystemAudio(relayTestMac)

        // Simulate the human confirmation without opening a macOS alert in the capture harness.
        try manager.startRelay(confirmed: XCTUnwrap(manager.relayRequest))
        await fulfillment(of: [started], timeout: 1)
        await relay.sample { manager.relayRequest }
        host.settle { host.targetView("audience.relayDropouts") != nil }
        XCTAssertNotNil(host.targetView("audience.relayLatency"))
        XCTAssertNotNil(host.targetView("audience.relayStop"))
        try captures.save(host.render(), named: "audience-relay-live-dropouts")

        let off = expectation(description: "operator stopped master only")
        let stopObserver = relay.$state.filter { $0 == .off }.first().sink { _ in off.fulfill() }
        try host.clickAudience("relayStop")
        await fulfillment(of: [off], timeout: 1)
        stopObserver.cancel()
        XCTAssertTrue(manager.armed, "stopping master audio does not disarm the picture")
        try captures.finish()
    }
}
