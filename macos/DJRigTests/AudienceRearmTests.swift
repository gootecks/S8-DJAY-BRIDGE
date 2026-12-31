import AppKit
import Combine
@testable import DJRig
import XCTest

@MainActor
final class AudienceRearmTests: XCTestCase {
    func testStopClearsStaleSelectionWithoutSelectingReplacement() {
        let fixture = Fixture()
        let manager = fixture.manager
        defer { manager.shutdown() }
        manager.display = Fixture.originalID
        manager.armDisplay()
        manager.setLayer(.visual, enabled: true)
        XCTAssertEqual(fixture.recorder.scenes.last, .visual)
        manager.setShareTrack(true)
        manager.locked = true

        // Close / Stop must read the latest topology, even with no pane to keep the picker fresh.
        fixture.setSecondary(Fixture.replacementID)
        manager.disarm()
        XCTAssertFalse(manager.armed, "Stop must work while locked")
        XCTAssertEqual(fixture.recorder.closes, 1)
        XCTAssertFalse(manager.shareTrack)
        XCTAssertNil(manager.display, "Stop must drop an ineligible ID, not select the new one")
        XCTAssertEqual(fixture.output.destinations.map(\.id), [Fixture.replacementID])
        XCTAssertEqual(fixture.recorder.opens, [Fixture.originalID])

        manager.locked = false
        XCTAssertTrue(manager.canArm)
        manager.display = Fixture.replacementID
        manager.setLayer(.nowPlaying, enabled: true)
        XCTAssertEqual(fixture.recorder.opens, [Fixture.originalID], "Selection and scene edits must not arm")
        assertBlackRearm(fixture)
        manager.setLayer(.nowPlaying, enabled: true)
        XCTAssertEqual(fixture.recorder.scenes.last, .nowPlaying(nil))
    }

    func testLossAndNewIDRequireExplicitReselectionAndBlackRearm() {
        let fixture = Fixture()
        let manager = fixture.manager
        defer { manager.shutdown() }
        manager.display = Fixture.originalID
        manager.armDisplay()
        manager.setLayer(.nowPlaying, enabled: true)
        let track = PublicTrack(title: "Private title", artist: "Private artist")
        manager.update(.text(track))
        manager.setShareTrack(true)
        XCTAssertEqual(fixture.recorder.scenes.last, .nowPlaying(track))

        fixture.refresh(secondary: nil)
        // AudienceOutput blanks and closes before it sends the loss callback.
        fixture.output.onLoss?()
        XCTAssertFalse(manager.armed)
        XCTAssertNil(manager.display)
        XCTAssertFalse(manager.shareTrack)
        XCTAssertEqual(manager.scene, .blackout)

        fixture.refresh(secondary: Fixture.replacementID)
        XCTAssertEqual(fixture.output.destinations.map(\.id), [Fixture.replacementID])
        manager.resume()
        manager.armDisplay()
        XCTAssertTrue(manager.canArm)
        XCTAssertNil(manager.display)
        XCTAssertEqual(fixture.recorder.opens, [Fixture.originalID], "A replacement must not be chosen implicitly")

        manager.display = Fixture.replacementID
        manager.setLayer(.visual, enabled: true)
        XCTAssertEqual(fixture.recorder.opens, [Fixture.originalID])
        assertBlackRearm(fixture)
        manager.setLayer(.visual, enabled: true)
        XCTAssertEqual(fixture.recorder.scenes.last, .visual)
        manager.setLayer(.nowPlaying, enabled: true)
        manager.update(.text(track))
        XCTAssertEqual(fixture.recorder.scenes.last, .visual, "Rearm must not restore revoked sharing")
        XCTAssertEqual(manager.visibleLayers, .visual)
    }

    func testLockedArmRequestsNeitherOpenNorDiscardReplacement() {
        let fixture = Fixture()
        let manager = fixture.manager
        defer { manager.shutdown() }
        fixture.refresh(secondary: Fixture.replacementID)
        manager.display = Fixture.replacementID
        manager.locked = true

        XCTAssertFalse(manager.canArm)
        manager.armDisplay()
        manager.armPreview()
        XCTAssertFalse(manager.armed)
        XCTAssertTrue(fixture.recorder.opens.isEmpty)
        XCTAssertEqual(manager.display, Fixture.replacementID, "A denied preview must not discard the live target")

        manager.locked = false
        XCTAssertTrue(fixture.recorder.opens.isEmpty, "Unlocking must not arm")
        manager.armDisplay()
        XCTAssertEqual(fixture.recorder.opens, [Fixture.replacementID])
        XCTAssertFalse(manager.isPreview)
    }

    func testArmRefreshRefusesAnIDThatBecameStale() {
        let fixture = Fixture()
        let manager = fixture.manager
        defer { manager.shutdown() }
        manager.display = Fixture.originalID
        XCTAssertNil(manager.armBlocker)
        fixture.setSecondary(Fixture.replacementID)

        manager.armDisplay()
        XCTAssertFalse(manager.armed)
        XCTAssertTrue(fixture.recorder.opens.isEmpty)
        XCTAssertNil(manager.display)
        XCTAssertTrue(manager.status.contains("unavailable"))
        XCTAssertEqual(manager.armBlocker, "Choose an extended display.")
        XCTAssertEqual(fixture.output.destinations.map(\.id), [Fixture.replacementID])
    }

    func testMirroredLayoutReportsHowToUnblockArm() {
        let recorder = AudienceRecorder()
        let displays = [
            AudienceDisplay(id: 1, name: "Mac", isMain: true, isMirrored: true, isAsleep: false),
            AudienceDisplay(id: 17, name: "TV", isMain: false, isMirrored: true, isAsleep: false)
        ]
        let output = AudienceOutput(displaySnapshot: { displays })
        let manager = AudienceManager(presenter: recorder.presenter, output: output)
        defer { manager.shutdown() }

        manager.armDisplay()
        XCTAssertEqual(manager.armBlocker, "Mirroring is on. Extend in Displays.")
        XCTAssertEqual(manager.status, manager.armBlocker)
        XCTAssertFalse(manager.armed)
        XCTAssertTrue(recorder.opens.isEmpty)
    }

    func testTopologyAndActivationRefreshWithoutTheAudiencePane() async {
        let fixture = Fixture()
        let manager = fixture.manager
        defer { manager.shutdown() }
        manager.display = Fixture.originalID
        manager.armDisplay()
        manager.setLayer(.visual, enabled: true)
        manager.setShareTrack(true)

        let lost = expectation(description: "Topology loss cleared the live target")
        let observation = manager.$display.dropFirst().first(where: { $0 == nil }).sink { _ in lost.fulfill() }
        defer { observation.cancel() }
        fixture.setSecondary(nil)
        fixture.notifications.post(name: NSApplication.didChangeScreenParametersNotification, object: nil)
        await fulfillment(of: [lost], timeout: 1)
        XCTAssertFalse(manager.armed)
        XCTAssertFalse(manager.shareTrack)
        XCTAssertEqual(manager.scene, .blackout)
        XCTAssertEqual(fixture.recorder.closes, 1)
        XCTAssertEqual(manager.armBlocker, "No extended display. Open Displays.")

        fixture.setSecondary(Fixture.replacementID)
        fixture.notifications.post(name: NSApplication.didBecomeActiveNotification, object: nil)
        // The model delivers display notifications on the main queue.
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async { continuation.resume() }
        }
        XCTAssertEqual(fixture.output.destinations.map(\.id), [Fixture.replacementID])
        XCTAssertNil(manager.display)
        XCTAssertEqual(manager.armBlocker, "Choose an extended display.")
        XCTAssertEqual(fixture.recorder.opens, [Fixture.originalID])
    }

    func testOperatorStopAndActivationLossCloseWithDifferentReasons() async {
        var topologyCloses = 0
        let fixture = Fixture(closeForLoss: { topologyCloses += 1 })
        let manager = fixture.manager
        defer { manager.shutdown() }

        manager.display = Fixture.originalID
        manager.armDisplay()
        manager.disarm()
        XCTAssertEqual(fixture.recorder.closes, 1)
        XCTAssertEqual(topologyCloses, 0)

        manager.armDisplay()
        XCTAssertTrue(manager.armed)
        let lost = expectation(description: "Activation found and cleared the stale destination")
        let observation = manager.$display.dropFirst().first(where: { $0 == nil }).sink { _ in lost.fulfill() }
        defer { observation.cancel() }
        fixture.setSecondary(Fixture.replacementID)
        fixture.notifications.post(name: NSApplication.didBecomeActiveNotification, object: nil)
        await fulfillment(of: [lost], timeout: 1)
        XCTAssertFalse(manager.armed)
        XCTAssertEqual(fixture.recorder.closes, 1, "Display loss is not an operator stop")
        XCTAssertEqual(topologyCloses, 1)
    }

    func testPreviewWithoutAScreenReportsWhyItDidNotOpen() {
        let output = AudienceOutput(displaySnapshot: { [] }, previewScreen: { nil })
        let manager = AudienceManager(output: output)
        defer { manager.shutdown() }

        manager.armPreview()

        XCTAssertFalse(manager.armed)
        XCTAssertEqual(manager.status, "Output did not open: No screen is available for Preview on Mac.")
    }

    private func assertBlackRearm(_ fixture: Fixture, file: StaticString = #filePath, line: UInt = #line) {
        let presented = fixture.recorder.scenes.count
        fixture.manager.armDisplay()
        XCTAssertEqual(fixture.recorder.opens, [Fixture.originalID, Fixture.replacementID], file: file, line: line)
        XCTAssertTrue(fixture.manager.armed, file: file, line: line)
        XCTAssertFalse(fixture.manager.isPreview, file: file, line: line)
        XCTAssertFalse(fixture.manager.shareTrack, file: file, line: line)
        XCTAssertTrue(fixture.manager.layers.isEmpty, file: file, line: line)
        fixture.manager.tick()
        let newScenes = fixture.recorder.scenes.dropFirst(presented)
        XCTAssertEqual(newScenes.first, .blackout, file: file, line: line)
        XCTAssertTrue(newScenes.allSatisfy { $0 == .blackout }, file: file, line: line)
    }

    @MainActor
    private final class Fixture {
        static let originalID: UInt32 = 17
        static let replacementID: UInt32 = 29

        let recorder = AudienceRecorder()
        let notifications = NotificationCenter()
        let output: AudienceOutput
        let manager: AudienceManager
        private let changeSecondary: (UInt32?) -> Void

        init(closeForLoss: (() -> Void)? = nil) {
            var secondary: UInt32? = Self.originalID
            changeSecondary = { secondary = $0 }
            output = AudienceOutput(displaySnapshot: { Self.displays(secondary: secondary) })
            var presenter = recorder.presenter
            presenter.closeForLoss = closeForLoss
            manager = AudienceManager(
                now: { Date(timeIntervalSince1970: 1_700_000_000) }, presenter: presenter, output: output,
                displayNotifications: notifications
            )
        }

        func setSecondary(_ secondary: UInt32?) {
            changeSecondary(secondary)
        }

        func refresh(secondary: UInt32?) {
            setSecondary(secondary)
            output.refreshDestinations()
        }

        private static func displays(secondary: UInt32?) -> [AudienceDisplay] {
            let primary = AudienceDisplay(id: 1, name: "Mac", isMain: true, isMirrored: false, isAsleep: false)
            guard let secondary else { return [primary] }
            let receiver = AudienceDisplay(id: secondary, name: "Apple TV", isMain: false,
                                           isMirrored: false, isAsleep: false)
            return [primary, receiver]
        }
    }
}
