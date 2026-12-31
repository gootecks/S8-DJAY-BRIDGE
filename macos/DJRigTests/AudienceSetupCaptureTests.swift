@testable import DJRig
import SwiftUI
import XCTest

/// Exercises the private setup panel with synthetic displays and an inert presenter.
/// These renders never open System Settings or put a window on an audience display.
@MainActor
final class AudienceSetupCaptureTests: XCTestCase {
    func testUnsafeDisplaySnapshotsKeepArmingUnavailable() throws {
        let recorder = AudienceRecorder()
        let television = Self.television()
        let extended = [Self.primary(), television]
        var displays = extended
        let output = AudienceOutput(displaySnapshot: { displays })
        let (manager, host) = workspace(recorder, output: output)
        defer { host.close(); manager.shutdown() }
        let captures = OperatorOutput()
        let otherMain = AudienceDisplay(id: 3, name: "Second primary", isMain: true, isMirrored: false, isAsleep: false)
        let cases = [
            ("missing", [Self.primary()]),
            ("mirrored", [Self.primary(), Self.television(mirrored: true)]),
            ("mirrored-primary-only", [Self.primary(mirrored: true)]),
            ("ambiguous", [Self.primary(), television, otherMain]),
            ("sleeping", [Self.primary(), Self.television(asleep: true)])
        ]
        for (name, snapshot) in cases {
            displays = extended
            output.refreshDestinations()
            manager.display = television.id
            try host.revealAudience("armDisplay")

            displays = snapshot
            output.refreshDestinations()
            try assertSetupVisible(in: host)
            try captures.save(host.render(), named: "audience-setup-\(name)")
            try host.revealAudience("armDisplay")
            try host.clickAudience("armDisplay")
            XCTAssertFalse(manager.armed, name)
            XCTAssertTrue(recorder.opens.isEmpty, "\(name) must never open the stale destination or a preview")
        }
        try captures.finish()
    }

    func testPerformanceLockBlocksArmingAndMacPreviewDoesNotUseTheSelectedDisplay() throws {
        let recorder = AudienceRecorder()
        let television = Self.television()
        let output = AudienceOutput(displaySnapshot: { [Self.primary(), television] })
        let (manager, host) = workspace(recorder, output: output)
        defer { host.close(); manager.shutdown() }
        let captures = OperatorOutput()

        manager.display = television.id
        manager.locked = true
        try assertSetupVisible(in: host)
        try captures.save(host.render(), named: "audience-setup-locked")
        try host.revealAudience("armDisplay")
        try host.clickAudience("armDisplay")
        try host.revealAudience("preview")
        try host.clickAudience("preview")
        XCTAssertFalse(manager.armed)
        XCTAssertTrue(recorder.opens.isEmpty)
        XCTAssertEqual(manager.display, television.id, "a disabled preview must not change the selected display")

        manager.locked = false
        try host.revealAudience("preview")
        try host.clickAudience("preview")
        XCTAssertTrue(manager.isPreview)
        XCTAssertEqual(recorder.opens, [nil])
        XCTAssertFalse(manager.outputLabel.contains(television.name))
        XCTAssertNil(host.targetView("audience.setup"))
        XCTAssertNil(host.targetView("audience.nextStep"))
        try captures.save(host.render(), named: "audience-setup-preview-on-mac")
        try captures.finish()
    }

    func testNamedDisplayLossBlanksAndReconnectRequiresASelectionAndAnotherArm() throws {
        let recorder = AudienceRecorder()
        let television = Self.television()
        let extended = [Self.primary(), television]
        var displays = extended
        let output = AudienceOutput(displaySnapshot: { displays })
        let (manager, host) = workspace(recorder, output: output)
        defer { host.close(); manager.shutdown() }
        let captures = OperatorOutput()

        manager.display = television.id
        try assertSetupVisible(in: host)
        try captures.save(host.render(), named: "audience-setup-selected")
        try host.clickAudience("safe")
        try host.revealAudience("armDisplay")
        try host.clickAudience("armDisplay")
        XCTAssertTrue(manager.armed)
        XCTAssertFalse(manager.isPreview)
        XCTAssertEqual(recorder.opens, [television.id])
        XCTAssertEqual(recorder.scenes.last, .blackout)
        XCTAssertTrue(manager.outputLabel.contains(television.name), "the live label identifies the chosen output")
        XCTAssertNil(host.targetView("audience.setup"))
        try captures.save(host.render(), named: "audience-setup-live")

        manager.setLayer(.visual, enabled: true)
        XCTAssertEqual(recorder.scenes.last, .visual)
        displays = [Self.primary()]
        output.refreshDestinations()
        // The real output blanks and closes before it sends this notification.
        output.onLoss?()
        manager.tick()
        try assertSetupVisible(in: host)
        XCTAssertFalse(manager.armed)
        XCTAssertNil(manager.display)
        XCTAssertEqual(manager.scene, .blackout)
        try captures.save(host.render(), named: "audience-setup-lost")

        displays = extended
        output.refreshDestinations()
        try assertSetupVisible(in: host)
        try captures.save(host.render(), named: "audience-setup-reconnected")
        try host.revealAudience("armDisplay")
        try host.clickAudience("armDisplay")
        XCTAssertFalse(manager.armed)
        XCTAssertNil(manager.display)
        XCTAssertEqual(recorder.opens, [television.id], "reconnecting alone must not select or open the display")

        manager.display = television.id
        XCTAssertEqual(recorder.opens, [television.id], "selecting alone must not open the display")
        try host.clickAudience("safe")
        try host.revealAudience("armDisplay")
        try host.clickAudience("armDisplay")
        XCTAssertTrue(manager.armed)
        XCTAssertEqual(recorder.opens, [television.id, television.id])
        XCTAssertEqual(recorder.scenes.last, .blackout)
        try captures.finish()
    }

    func testOpenDisplaysFailureShowsManualFallbackWithoutArming() throws {
        let recorder = AudienceRecorder()
        let output = AudienceOutput(displaySnapshot: { [Self.primary()] })
        var requests = 0
        let (manager, host) = workspace(recorder, output: output, openURL: OpenURLAction { _ in
            requests += 1
            return .discarded
        })
        defer { host.close(); manager.shutdown() }
        let captures = OperatorOutput()

        try assertSetupVisible(in: host)
        XCTAssertNil(host.targetView("audience.displaysFailed"))
        try host.clickAudience("displays")
        try host.revealAudience("displaysFailed")
        XCTAssertEqual(requests, 1)
        XCTAssertFalse(manager.armed)
        XCTAssertTrue(recorder.opens.isEmpty)
        try captures.save(host.render(), named: "audience-setup-displays-failed")
        try captures.finish()
    }

    func testCompactLayoutControlsCanFilterAndRevokeTrackTextOverVisual() throws {
        let recorder = AudienceRecorder()
        let output = AudienceOutput(displaySnapshot: { [Self.primary()] })
        let (manager, host) = workspace(recorder, output: output, size: RigWindowSizing.compactSize)
        defer { host.close(); manager.shutdown() }
        let track = PublicTrack(title: "Fixture title", artist: "Fixture artist", deck: 1)

        manager.armPreview()
        manager.setLayer(.nowPlaying, enabled: true)
        manager.selectLayout(.split)
        manager.update(.text(track))

        try host.clickAudienceLayer("visual")
        XCTAssertEqual(recorder.scenes.last, .visual, "enabling Visual must not grant text sharing")
        XCTAssertNotNil(host.targetPoint("audience.layer.countdown"))
        XCTAssertNotNil(host.targetPoint("audience.layer.nowPlaying"))
        let captures = OperatorOutput()
        try captures.save(host.render(), named: "audience-setup-compact-layers")

        try host.revealAudience("title")
        try host.clickAudience("title")
        try host.revealAudience("shareTrack")
        try host.clickAudience("shareTrack")
        let artistOnly = PublicTrack(title: "", artist: track.artist, deck: 1)
        let composed = PublicScene.composition(AudienceComposition(visual: true, track: artistOnly, layout: .split))
        XCTAssertEqual(recorder.scenes.last, composed, "the Title switch must not hide independently enabled Artist")

        try host.revealAudience("layout")
        try captures.save(host.render(), named: "audience-setup-compact-composition")

        manager.locked = true
        try host.revealAudience("title")
        try host.clickAudience("title")
        XCTAssertEqual(recorder.scenes.last, composed, "Performance Lock must prevent layout field edits")
        try host.revealAudience("shareTrack")
        try host.clickAudience("shareTrack")
        XCTAssertEqual(recorder.scenes.last, .visual, "an enabled grant must remain revocable while locked")
        try host.revealAudience("shareTrack")
        try host.clickAudience("shareTrack")
        XCTAssertEqual(recorder.scenes.last, .visual, "new consent must not be granted while locked")
        try host.clickAudience("blackout")
        XCTAssertEqual(recorder.scenes.last, .blackout)
        try captures.finish()
    }

    private func workspace(
        _ recorder: AudienceRecorder,
        output: AudienceOutput,
        size: CGSize = CGSize(width: 730, height: 400),
        openURL: OpenURLAction? = nil
    ) -> (AudienceManager, OperatorHost) {
        output.refreshDestinations()
        let manager = AudienceManager(now: { Date(timeIntervalSince1970: 1_700_000_000) },
                                      presenter: recorder.presenter, output: output)
        let content = AudienceView(manager: manager)
            .environment(\.operatorTargetMarkers, true)
            .environment(\.openURL, openURL ?? OpenURLAction { _ in .discarded })
        return (manager, OperatorHost(content, size: size))
    }

    private func assertSetupVisible(in host: OperatorHost) throws {
        for marker in ["setup", "displays", "nextStep"] {
            XCTAssertFalse(try host.revealAudience(marker), "audience.\(marker) should be visible at the top")
        }
    }

    private static func primary(mirrored: Bool = false) -> AudienceDisplay {
        AudienceDisplay(id: 1, name: "Mac display", isMain: true, isMirrored: mirrored, isAsleep: false)
    }

    private static func television(mirrored: Bool = false, asleep: Bool = false) -> AudienceDisplay {
        AudienceDisplay(id: 77, name: "Venue Apple TV", isMain: false, isMirrored: mirrored, isAsleep: asleep)
    }
}
