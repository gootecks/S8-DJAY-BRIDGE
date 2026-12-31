import Combine
@testable import DJRig
import XCTest

@MainActor
final class AudienceRelayLifecycleTests: XCTestCase {
    func testEverySafetyActionRevokesAudioWithoutResuming() async throws {
        let actions: [(String, (AudienceManager) -> Void)] = [
            ("Lock", { $0.locked = true }),
            ("Blackout", { $0.cutToBlack() }),
            ("Safe", { $0.safe() }),
            ("All layers off", { $0.setLayer(.visual, enabled: false) }),
            ("Stop", { $0.disarm() }),
            ("Output loss or sleep", { $0.outputLost(message: "Mac sleeping; audience output closed.") }),
            ("Shutdown", { $0.shutdown() })
        ]
        for (name, action) in actions {
            let started = expectation(description: "\(name) native start")
            let manager = makeRelayManager(backend: relayTestBackend(started: started))
            defer { manager.shutdown() }
            let request = try XCTUnwrap(manager.relayRequest)
            manager.startRelay(confirmed: request)
            await fulfillment(of: [started], timeout: 1)
            await manager.relay.sample { manager.relayRequest }
            XCTAssertEqual(manager.relay.state, .running(relayTestHealth), name)
            let off = expectation(description: "\(name) native teardown")
            let observer = manager.relay.$state.first(where: { $0 == .off }).sink { _ in off.fulfill() }
            action(manager)
            XCTAssertNil(manager.relay.request, name)
            await fulfillment(of: [off], timeout: 1)
            observer.cancel()
            manager.locked = false
            manager.resume()
            manager.setLayer(.visual, enabled: true)
            await manager.relay.sample { manager.relayRequest }
            XCTAssertEqual(manager.relay.state, .off, name)
        }
    }

    func testRelaySurvivesAVisibleLayerSwapButStopsWhenOnlyMissingTrackRemains() async throws {
        let started = expectation(description: "native start")
        let manager = makeRelayManager(backend: relayTestBackend(started: started))
        defer { manager.shutdown() }
        let request = try XCTUnwrap(manager.relayRequest)
        manager.startRelay(confirmed: request)
        await fulfillment(of: [started], timeout: 1)
        await manager.relay.sample { manager.relayRequest }
        XCTAssertEqual(manager.relay.state, .running(relayTestHealth))

        manager.setShareTrack(true)
        manager.update(.text(PublicTrack(title: "Approved title", artist: "Approved artist")))
        manager.setLayer(.nowPlaying, enabled: true)
        manager.setLayer(.visual, enabled: false)
        XCTAssertEqual(manager.visibleLayers, .nowPlaying)
        XCTAssertEqual(manager.relay.request, request, "Removing Visual must not restart an eligible relay")
        manager.setLayer(.visual, enabled: true)
        XCTAssertEqual(manager.relay.state, .running(relayTestHealth), "Adding Visual must not restart an active relay")
        manager.setLayer(.visual, enabled: false)
        await manager.relay.sample { manager.relayRequest }
        XCTAssertEqual(manager.relay.state, .running(relayTestHealth))

        let off = expectation(description: "teardown after last visible layer disappears")
        let observer = manager.relay.$state.first(where: { $0 == .off }).sink { _ in off.fulfill() }
        defer { observer.cancel() }
        manager.update(nil)
        XCTAssertEqual(manager.layers, .nowPlaying)
        XCTAssertTrue(manager.visibleLayers.isEmpty)
        XCTAssertNil(manager.relay.request)
        await fulfillment(of: [off], timeout: 1)
        manager.setLayer(.visual, enabled: true)
        XCTAssertEqual(manager.relayRequest, request, "Visual makes the route eligible for explicit confirmation")
        XCTAssertEqual(manager.relay.state, .off, "Adding Visual must not restart the stopped relay")
    }

    func testPerformanceLockFromPreflightStopsRunningRelay() async throws {
        let started = expectation(description: "native start")
        let manager = makeRelayManager(backend: relayTestBackend(started: started))
        defer { manager.shutdown() }
        let preflight = RigPreflightMonitor(backend: InertMIDIBackend(), store: nil)
        preflight.lock()
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = RigModel(
            defaults: makeWorkspaceDefaults(for: self),
            shows: RigShows(store: ShowArchiveStore(directory: directory)),
            preflight: preflight, audience: manager
        )
        XCTAssertTrue(model.audience.locked, "An already locked preflight must propagate during initialization")
        model.preflight.unlock()
        try manager.startRelay(confirmed: XCTUnwrap(manager.relayRequest))
        await fulfillment(of: [started], timeout: 1)
        await manager.relay.sample { manager.relayRequest }
        XCTAssertEqual(manager.relay.state, .running(relayTestHealth))

        let off = expectation(description: "native teardown after Performance Lock")
        let observer = manager.relay.$state.first(where: { $0 == .off }).sink { _ in off.fulfill() }
        defer { observer.cancel() }
        model.preflight.lock()
        XCTAssertNil(manager.relay.request, "Performance Lock must revoke the active relay immediately")
        await fulfillment(of: [off], timeout: 1)
        model.preflight.unlock()
        XCTAssertEqual(manager.relay.state, .off, "Unlocking must not resume the relay")
    }

    func testStaleConfirmationCannotStartAndAirPlayDefaultIsDenied() throws {
        let backend = relayTestBackend(start: { XCTFail("A stale confirmation started native audio"); return nil })
        let manager = makeRelayManager(backend: backend)
        defer { manager.shutdown() }
        let confirmation = try XCTUnwrap(manager.relayRequest)
        manager.recordSystemAudio(AudienceAudioDevice(uid: "m1", name: "m1", isAirPlay: true))
        XCTAssertNil(manager.relayRequest)
        XCTAssertTrue(manager.relayDenial?.contains("Finder") == true)
        manager.startRelay(confirmed: confirmation)
        guard case .fault = manager.relay.state else { return XCTFail("Expected stale-confirmation fault") }
        XCTAssertNil(manager.relay.request)
        XCTAssertNotNil(AudienceRelayMacOutputs(media: relayTestMac, alerts: nil).denial)
        XCTAssertNotNil(AudienceRelayMacOutputs(media: relayTestMac, alerts: manager.systemAudioDevice).denial)
    }

    func testRevocationDuringNativeStartNeverPollsTheLateStart() async throws {
        let entered = expectation(description: "native start entered")
        let unblock = DispatchSemaphore(value: 0)
        let backend = relayTestBackend(start: {
            entered.fulfill()
            _ = unblock.wait(timeout: .now() + 2)
            return nil
        }, poll: {
            XCTFail("Late start armed the native source")
            return .health(relayTestHealth)
        })
        let manager = makeRelayManager(backend: backend, interval: 1)
        defer { manager.shutdown() }
        try manager.startRelay(confirmed: XCTUnwrap(manager.relayRequest))
        await fulfillment(of: [entered], timeout: 1)
        let off = expectation(description: "native stop after delayed start")
        let observer = manager.relay.$state.first(where: { $0 == .off }).sink { _ in off.fulfill() }
        manager.cutToBlack()
        XCTAssertEqual(manager.relay.state, .stopping)
        unblock.signal()
        await fulfillment(of: [off], timeout: 1)
        observer.cancel()
        XCTAssertNil(manager.relay.request)
    }

    func testReceiverLossAndSavedRouteChangeFaultAndNeverReconnect() async throws {
        for loss in ["receiver", "saved route", "Mac output", "source"] {
            let started = expectation(description: "native start before \(loss) loss")
            let fault = expectation(description: "\(loss) fault")
            let backend = relayTestBackend(started: started, poll: {
                loss == "source" ? .fault("S8 source stalled") : .health(relayTestHealth)
            })
            let manager = makeRelayManager(backend: backend)
            defer { manager.shutdown() }
            try manager.startRelay(confirmed: XCTUnwrap(manager.relayRequest))
            await fulfillment(of: [started], timeout: 1)
            let observer = manager.relay.$state.first {
                if case .fault = $0 {
                    true
                } else {
                    false
                }
            }
            .sink { _ in fault.fulfill() }
            switch loss {
            case "receiver": await manager.relay.sample { nil }
            case "saved route": manager.recordSavedAudio(AudienceDjayAudio(main: "Other speakers", cue: nil))
            case "Mac output": manager.recordSystemAudio(nil)
            default: await manager.relay.sample { manager.relayRequest }
            }
            await fulfillment(of: [fault], timeout: 1)
            observer.cancel()
            manager.recordSavedAudio(relayTestRoutes)
            manager.recordSystemAudio(relayTestMac)
            await manager.relay.sample { manager.relayRequest }
            XCTAssertNil(manager.relay.request)
            guard case .fault = manager.relay.state else { return XCTFail("\(loss) did not remain off") }
        }
    }

    func testExactUIDAndSplitAreRequiredEvenIfDeviceNamesMatch() throws {
        func routes(main: String = "usb-a", cue: String = "usb-a", offset: Int = 2) throws -> AudienceDjayAudio {
            let config: [String: Any] = [
                "mixerMode": 0, "channelConfiguration": 0,
                "masterDevicePort": ["device": main],
                "monitorDevicePort": ["device": cue, "channelOffset": offset]
            ]
            let data = try PropertyListSerialization.data(
                fromPropertyList: ["DJAudioConfigurations": [config]], format: .binary, options: 0
            )
            return AudienceDjayAudio.decodeSaved(data) { _ in ("Traktor Kontrol S8", 4) }
        }
        XCTAssertEqual(try routes().relaySourceUID, "usb-a")
        XCTAssertNil(try routes(cue: "usb-b").relaySourceUID)
        XCTAssertNil(try routes(offset: 0).relaySourceUID)
        XCTAssertNil(AudienceRelayRequest.receiverName("Cable TV"))
        XCTAssertEqual(AudienceRelayRequest.receiverName("m1 (AirPlay)"), "m1")
    }
}

let relayTestMac = AudienceAudioDevice(uid: "internal", name: "Mac speakers", isAirPlay: false, isBuiltIn: true)
let relayTestRoutes = AudienceDjayAudio(main: "S8 ch 1–2", cue: "S8 ch 3–4", relaySourceUID: "s8-usb")
let relayTestHealth = AudienceRelayHealth(underruns: 64, overruns: 0, latencyMS: 410)

func relayTestBackend(
    started: XCTestExpectation? = nil,
    start: (@Sendable () -> String?)? = nil,
    poll: @escaping @Sendable () -> AudienceRelaySample = { .health(relayTestHealth) }
) -> AudienceRelayBackend {
    AudienceRelayBackend(audit: { _, _ in nil }, start: { _ in
        started?.fulfill()
        return start?()
    }, poll: poll, stop: {})
}

@MainActor
func makeRelayManager(backend: AudienceRelayBackend, interval: UInt64? = nil) -> AudienceManager {
    let displays = [
        AudienceDisplay(id: 1, name: "Mac", isMain: true, isMirrored: false, isAsleep: false),
        AudienceDisplay(id: 77, name: "m1 (AirPlay)", isMain: false, isMirrored: false, isAsleep: false)
    ]
    let output = AudienceOutput(displaySnapshot: { displays })
    let presenter = AudiencePresenter(open: { _ in true }, present: { _ in }, close: {}, failure: { "" })
    let manager = AudienceManager(
        presenter: presenter, output: output, relay: AudienceRelayController(backend: backend, interval: interval)
    )
    manager.recordSystemAudio(relayTestMac)
    manager.recordSavedAudio(relayTestRoutes)
    manager.display = 77
    manager.armDisplay()
    manager.setLayer(.visual, enabled: true)
    return manager
}
