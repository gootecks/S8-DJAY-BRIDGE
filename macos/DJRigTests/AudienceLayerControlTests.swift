@testable import DJRig
import SwiftUI
import XCTest

@MainActor
final class AudienceLayerControlTests: XCTestCase {
    private static let cue = Date(timeIntervalSince1970: 1_798_761_600)
    private static let track = PublicTrack(title: "Fixture title", artist: "Fixture artist", deck: 1)

    func testMacSwitchesExerciseAllEightPreviewCombinations() throws {
        let recorder = AudienceRecorder()
        let (manager, host) = workspace(recorder)
        defer { host.close(); manager.shutdown() }
        try click("preview", on: host)
        XCTAssertTrue(manager.isPreview)
        XCTAssertEqual(recorder.opens, [nil])
        XCTAssertEqual(recorder.scenes.last, .blackout)
        XCTAssertEqual(manager.layers, [])
        XCTAssertEqual(manager.visibleLayers, [])
        try click("shareTrack", on: host)
        manager.update(.text(Self.track))

        // Changing one switch per step visits every combination without direct writes to the layer model.
        let steps: [(String, AudienceLayers)] = [
            ("visual", .visual),
            ("countdown", [.visual, .countdown]),
            ("visual", .countdown),
            ("nowPlaying", [.countdown, .nowPlaying]),
            ("visual", [.visual, .countdown, .nowPlaying]),
            ("countdown", [.visual, .nowPlaying]),
            ("visual", .nowPlaying),
            ("nowPlaying", [])
        ]
        let captures = OperatorOutput()
        for (control, enabled) in steps {
            try host.clickAudienceLayer(control)
            XCTAssertEqual(manager.layers, enabled, control)
            XCTAssertEqual(manager.visibleLayers, enabled, control)
            let presented = try XCTUnwrap(recorder.scenes.last)
            XCTAssertEqual(presented.hasVisual, enabled.contains(.visual), control)
            XCTAssertEqual(countdown(in: presented), enabled.contains(.countdown) ? 60 : nil, control)
            XCTAssertEqual(presented.publicTrack, enabled.contains(.nowPlaying) ? Self.track : nil, control)
            if enabled == [.visual, .countdown, .nowPlaying] {
                try captures.save(host.render(), named: "audience-layers-mac-all-visible")
            }
        }
        XCTAssertEqual(recorder.scenes.last, .blackout)
        XCTAssertTrue(manager.isPreview)
        XCTAssertFalse(manager.cutActive, "all off is black without engaging Blackout")
        try captures.finish()
    }

    func testMacSwitchesReflectExternalChangesAndStayUsableUnderLockAndBlackout() throws {
        var uptime = 1.0
        let recorder = AudienceRecorder()
        let (manager, host) = workspace(recorder, uptime: { uptime })
        defer { host.close(); manager.shutdown() }
        try click("preview", on: host)
        let proof = AudienceFeed.Layer(track: Self.track, recording: nil, expiresAt: 2)
        manager.update(AudienceFeed.Selection(layers: [proof], checkedAt: uptime))

        manager.setLayer(.visual, enabled: true)
        try host.clickAudienceLayer("visual")
        XCTAssertEqual(recorder.scenes.last, .blackout, "the Mac switch must turn off Visual enabled elsewhere")
        try host.clickAudienceLayer("visual")
        try host.clickAudienceLayer("countdown")
        try host.clickAudienceLayer("nowPlaying")
        let all: AudienceLayers = [.visual, .countdown, .nowPlaying]
        XCTAssertEqual(manager.layers, all)
        XCTAssertEqual(manager.visibleLayers, [.visual, .countdown])
        XCTAssertFalse(manager.shareTrack, "the Now Playing switch never grants sharing")
        XCTAssertNil(recorder.scenes.last?.publicTrack)
        try click("shareTrack", on: host)
        XCTAssertEqual(recorder.scenes.last?.publicTrack, Self.track)

        manager.locked = true
        try host.clickAudience("blackout")
        try host.clickAudienceLayer("visual")
        XCTAssertEqual(manager.layers, [.countdown, .nowPlaying])
        try host.clickAudienceLayer("visual")
        XCTAssertEqual(manager.layers, all)
        XCTAssertTrue(manager.cutActive)
        XCTAssertEqual(manager.visibleLayers, [])
        XCTAssertEqual(recorder.scenes.last, .blackout)

        uptime = 2
        manager.tick()
        try host.clickAudience("resume")
        XCTAssertEqual(manager.visibleLayers, [.visual, .countdown])
        XCTAssertNil(recorder.scenes.last?.publicTrack, "Resume must not restore expired track proof")
        XCTAssertEqual(manager.layers, all, "missing track proof must not disable Now Playing")
        try host.clickAudience("stop")
        XCTAssertFalse(manager.armed)
        manager.locked = false
        try click("preview", on: host)
        XCTAssertEqual(manager.layers, [])
        XCTAssertFalse(manager.shareTrack)
        XCTAssertEqual(recorder.scenes.last, .blackout)
    }

    func testGeneratedArtIsNotReportedAsVisibleTrack() throws {
        let recorder = AudienceRecorder()
        let (manager, host) = workspace(recorder)
        defer { host.close(); manager.shutdown() }
        try host.clickAudienceLayer("nowPlaying")
        XCTAssertEqual(manager.layers, [], "switches cannot preselect layers while output is off")
        try click("preview", on: host)
        try host.clickAudienceLayer("nowPlaying")

        XCTAssertEqual(recorder.scenes.last, .nowPlaying(nil))
        XCTAssertEqual(manager.visibleLayers, [])
        XCTAssertEqual(AudienceSceneStatus.layerLabel(.nowPlaying, for: manager), "On · Generated art")
        XCTAssertEqual(AudienceSceneStatus.label(for: manager), "Generated art · No track visible")
        try host.clickAudience("blackout")
        XCTAssertEqual(AudienceSceneStatus.layerLabel(.nowPlaying, for: manager), "On · Not visible")
    }

    func testRehearsalEndingClearsEveryLayer() throws {
        let recorder = AudienceRecorder()
        var now = Self.cue.addingTimeInterval(-60)
        let (manager, host) = workspace(recorder, now: { now })
        defer { host.close(); manager.shutdown() }
        try click("preview", on: host)
        try click("rehearsal", on: host)
        let rehearsal = try XCTUnwrap(manager.rehearsalTarget)
        try host.clickAudienceLayer("visual")
        try host.clickAudienceLayer("nowPlaying")
        XCTAssertEqual(manager.layers, [.visual, .countdown, .nowPlaying])
        XCTAssertEqual(manager.rehearsalTarget, rehearsal)

        now = rehearsal.addingTimeInterval(30)
        manager.tick()
        XCTAssertEqual(manager.layers, [])
        XCTAssertEqual(recorder.scenes.last, .blackout)
        XCTAssertTrue(manager.isPreview)
        XCTAssertFalse(manager.cutActive, "rehearsal ending leaves black output, not an emergency cut")
    }

    func testArmedBarKeepsBlackoutInPlaceAndOffersSeparateResume() throws {
        let recorder = AudienceRecorder()
        let (manager, host) = workspace(recorder)
        defer { host.close(); manager.shutdown() }
        try click("preview", on: host)
        try host.clickAudienceLayer("visual")

        let bar = ArmedAudienceBar(manager: manager, open: {}).environment(\.operatorTargetMarkers, true)
        let barHost = OperatorHost(bar, size: CGSize(width: RigWindowSizing.compactSize.width, height: 80))
        defer { barHost.close() }
        XCTAssertNil(barHost.targetView("audience.bar.resume"))
        let blackout = try XCTUnwrap(barHost.targetPoint("audience.bar.blackout"))
        try barHost.clickAudience("bar.blackout")
        XCTAssertEqual(recorder.scenes.last, .blackout)
        XCTAssertEqual(try XCTUnwrap(barHost.targetPoint("audience.bar.blackout")).x, blackout.x, accuracy: 1)
        try barHost.click(blackout.x, barHost.view.bounds.height - blackout.y)
        XCTAssertTrue(manager.cutActive, "repeating a Blackout click must not accidentally resume output")
        try barHost.clickAudience("bar.resume")
        XCTAssertEqual(recorder.scenes.last, .visual)
        XCTAssertFalse(manager.cutActive)
    }

    private func workspace(
        _ recorder: AudienceRecorder,
        now: (() -> Date)? = nil,
        uptime: @escaping () -> TimeInterval = { 1 }
    ) -> (AudienceManager, OperatorHost) {
        let output = AudienceOutput(displaySnapshot: {
            [AudienceDisplay(id: 1, name: "Mac", isMain: true, isMirrored: false, isAsleep: false)]
        })
        let manager = AudienceManager(
            now: now ?? { Self.cue.addingTimeInterval(-60) },
            presenter: recorder.presenter, output: output, uptime: uptime
        )
        manager.timeZoneText = "UTC"
        manager.applySchedule()
        let content = AudienceView(manager: manager).environment(\.operatorTargetMarkers, true)
        return (manager, OperatorHost(content, size: RigWindowSizing.compactSize))
    }

    private func click(_ control: String, on host: OperatorHost) throws {
        try host.revealAudience(control)
        try host.clickAudience(control)
    }

    private func countdown(in scene: PublicScene) -> Int? {
        switch scene {
        case let .countdown(seconds): seconds
        case let .composition(composition): composition.countdown
        default: nil
        }
    }
}

@MainActor
extension OperatorHost {
    func clickAudienceLayer(_ name: String) throws {
        let control = "layer.\(name)"
        try revealAudience(control)
        try clickAudience(control)
    }
}
