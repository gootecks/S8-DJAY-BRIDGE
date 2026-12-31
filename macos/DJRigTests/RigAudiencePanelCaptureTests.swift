@testable import DJRig
import S8Views
import XCTest

@MainActor
final class RigAudiencePanelCaptureTests: XCTestCase {
    func testExternalPanelShowsNormalLockAndLoss() throws {
        let fixture = Fixture(test: self)
        let audience = fixture.model.audience
        defer { audience.shutdown() }
        audience.display = Fixture.target.id

        fixture.model.preflight.lock()
        fixture.press(2)
        XCTAssertFalse(audience.armed)
        XCTAssertTrue(fixture.recorder.opens.isEmpty)
        XCTAssertEqual(fixture.status?.locked, true)
        let locked = try fixture.frame(named: "lock")

        fixture.model.preflight.unlock()
        fixture.press(2)
        XCTAssertEqual(fixture.recorder.opens, [Fixture.target.id])
        XCTAssertEqual(fixture.recorder.scenes.last, .blackout, "The external display must first open black")
        fixture.turn(1, on: .right)
        XCTAssertEqual(fixture.recorder.scenes.last, .visual)
        XCTAssertEqual(fixture.status?.destination, Fixture.target.name)
        XCTAssertEqual(fixture.status?.visual, .visible)
        let normal = try fixture.frame()

        fixture.model.preflight.lock()
        fixture.press(3)
        XCTAssertTrue(audience.cutActive, "Performance Lock must not prevent an emergency blackout")
        XCTAssertEqual(fixture.recorder.scenes.last, .blackout)
        fixture.model.preflight.unlock()

        fixture.loseDisplay()
        XCTAssertFalse(audience.armed)
        XCTAssertNil(audience.display)
        XCTAssertEqual(audience.scene, .blackout)
        XCTAssertFalse(fixture.status?.destination.contains(Fixture.target.name) ?? true)
        let loss = try fixture.frame()
        fixture.press(2)
        XCTAssertEqual(fixture.recorder.opens, [Fixture.target.id], "Loss must not cause a fallback to Preview")
        XCTAssertEqual(Set([normal, locked, loss]).count, 3, "The physical panel frames must distinguish these states")
    }

    func testAllEnabledPartialVisibilityAndCutProduceDistinctPrivateBytes() throws {
        let target = try XCTUnwrap(AudienceSchedule(timeZoneID: "UTC", latencyMilliseconds: 0).target)
        var uptime: TimeInterval = 10
        let fixture = Fixture(test: self, now: { target.addingTimeInterval(-60) }, uptime: { uptime })
        let audience = fixture.model.audience
        defer { audience.shutdown() }
        audience.timeZoneText = "UTC"
        audience.latencyText = "0"
        audience.applySchedule()
        audience.armPreview()
        audience.setShareTrack(true)
        let track = PublicTrack(title: "Sample track", artist: "Sample artist", deck: 1)
        audience.update(AudienceFeed.Selection(
            layers: [AudienceFeed.Layer(track: track, recording: nil, expiresAt: 12)], checkedAt: uptime
        ))

        fixture.turn(1, on: .left)
        fixture.turn(2, on: .right)
        audience.setLayer(.nowPlaying, enabled: true)
        XCTAssertEqual(fixture.status?.visual, .visible)
        XCTAssertEqual(fixture.status?.countdown, .visible)
        XCTAssertEqual(fixture.status?.nowPlaying, .visible)
        let normal = try fixture.frame(named: "normal")

        uptime = 12
        audience.tick()
        XCTAssertEqual(fixture.status?.visual, .visible)
        XCTAssertEqual(fixture.status?.countdown, .visible)
        XCTAssertEqual(fixture.status?.nowPlaying, .hidden)
        XCTAssertEqual(fixture.status?.guidance, "No eligible deck data")
        let partial = try fixture.frame(named: "partial")
        let narrow = RigPageLayout.standard.setting(.main, to: CGRect(x: 4, y: 36, width: 200, height: 96))
        XCTAssertNotEqual(try fixture.frame(named: "narrow", layout: narrow), partial)

        fixture.press(3, on: .right)
        XCTAssertEqual(audience.scene, .blackout)
        XCTAssertEqual(fixture.status?.visual, .hidden)
        XCTAssertEqual(fixture.status?.countdown, .hidden)
        XCTAssertEqual(fixture.status?.nowPlaying, .hidden)
        let cut = try fixture.frame(named: "cut")
        XCTAssertEqual(Set([normal, partial, cut]).count, 3)
        fixture.press(3)
        XCTAssertEqual(try fixture.frame(), partial, "Resume must not bring the expired deck back")
    }

    func testDisarmedPanelIgnoresCutAndMacRearmClearsPartialTurns() {
        let fixture = Fixture(test: self)
        let audience = fixture.model.audience
        defer { audience.shutdown() }

        let status = fixture.status
        let message = audience.status
        for side in [PanelSide.left, .right] {
            fixture.press(3, on: side)
            XCTAssertFalse(audience.cutActive)
            XCTAssertEqual(audience.status, message)
            XCTAssertEqual(fixture.status, status)
            XCTAssertEqual(fixture.model.workspace.page(side), .audience)
        }

        fixture.turn(1, on: .left)
        fixture.turn(3, on: .right)
        XCTAssertEqual(fixture.status?.visual, .off)
        XCTAssertEqual(fixture.status?.nowPlaying, .off)
        fixture.turn(1, on: .left, delta: 49)
        fixture.turn(3, on: .right, delta: 49)
        audience.armPreview()
        fixture.turn(1, on: .left, delta: 1)
        fixture.turn(3, on: .right, delta: 1)
        XCTAssertEqual(audience.scene, .blackout)
        XCTAssertTrue(audience.layers.isEmpty)

        fixture.turn(2, on: .left, delta: 49)
        fixture.turn(3, on: .right, delta: 48)
        audience.disarm()
        audience.armPreview()
        fixture.turn(2, on: .left, delta: 1)
        fixture.turn(3, on: .right, delta: 1)
        XCTAssertTrue(audience.layers.isEmpty)
        fixture.turn(2, on: .left, delta: 49)
        fixture.turn(3, on: .right, delta: 49)
        XCTAssertEqual(audience.layers, [.countdown, .nowPlaying])
    }

    func testPanelExplainsCountdownAndKnownDeckDisclosureWithoutGuessingFeedState() throws {
        let target = try XCTUnwrap(AudienceSchedule(timeZoneID: "UTC", latencyMilliseconds: 0).target)
        var now = target.addingTimeInterval(-AudienceClock.maximumCountdownSeconds - 1)
        let fixture = Fixture(test: self, now: { now })
        let audience = fixture.model.audience
        defer { audience.shutdown() }
        audience.timeZoneText = "UTC"
        audience.latencyText = "0"
        audience.applySchedule()
        audience.armPreview()
        fixture.turn(2, on: .right)
        XCTAssertEqual(fixture.status?.countdown, .hidden)
        XCTAssertEqual(fixture.status?.guidance, "Countdown not due")

        now = target.addingTimeInterval(-1)
        audience.tick()
        XCTAssertEqual(fixture.status?.countdown, .visible)
        now = target.addingTimeInterval(AudienceClock.celebrationSeconds)
        audience.tick()
        XCTAssertEqual(fixture.status?.countdown, .hidden)
        XCTAssertEqual(fixture.status?.guidance, "Countdown ended")

        fixture.turn(2, on: .left, delta: -50)
        fixture.turn(3, on: .right)
        XCTAssertEqual(fixture.status?.nowPlaying, .hidden)
        XCTAssertEqual(fixture.status?.guidance, "Generated artwork · Text sharing off")
        audience.setArtwork(false)
        XCTAssertEqual(fixture.status?.guidance, "Artwork off · Text sharing off")
        audience.setShareTrack(true)
        XCTAssertEqual(fixture.status?.guidance, "No eligible deck data")
        audience.setTitle(false)
        audience.setArtist(false)
        XCTAssertEqual(fixture.status?.guidance, "Deck fields disabled")
    }

    func testMacPreviewGetsItsOwnFrameAndCanStopFromEitherPanel() throws {
        let fixture = Fixture(test: self)
        let audience = fixture.model.audience
        defer { audience.shutdown() }
        let idle = try fixture.frame()
        audience.armPreview()
        XCTAssertTrue(audience.isPreview)
        XCTAssertEqual(fixture.recorder.opens, [nil])
        XCTAssertEqual(fixture.status?.destination, "Mac Preview")
        let preview = try fixture.frame()
        XCTAssertNotEqual(idle, preview, "The physical panel must say Preview is open")
        fixture.press(2, on: .right)
        XCTAssertFalse(audience.armed)
        XCTAssertEqual(fixture.recorder.closes, 1)
        XCTAssertEqual(fixture.recorder.opens, [nil], "Stopping Preview must not open the venue display")
    }

    func testPromotedBindingsReplaceAudienceLegendsOnlyOnTheirPanel() throws {
        let fixture = Fixture(test: self)
        let model = fixture.model
        let audience = model.audience
        defer { audience.shutdown() }
        audience.armPreview()
        let beforeLeft = try fixture.frame()
        let beforeRight = try fixture.frame(on: .right)

        let profile = model.shows.resolved.profile
        let bindings = [
            RigBinding(control: "left.button.2", scope: .device, match: "s8", native: "coach"),
            RigBinding(control: "left.button.3", scope: .page, match: "audience", native: "coach"),
            RigBinding(control: "left.encoder.1", scope: .profile, match: profile, native: "coach"),
            RigBinding(control: "left.encoder.2", scope: .workspace, match: "*", native: "coach"),
            RigBinding(control: "left.encoder.3", scope: .page, match: "audience", native: "coach"),
            RigBinding(control: "right.button.3", scope: .page, match: "deck", native: "coach")
        ]
        try model.shows.stage(bindings: bindings, macros: [], layout: nil)
        XCTAssertEqual(fixture.status?.overrides, [], "Staged bindings must not replace live controls")

        try model.shows.promote()
        XCTAssertEqual(fixture.status?.overrides, [.arm, .cut, .visual, .countdown, .nowPlaying])
        XCTAssertEqual(model.workspace.input(.right, decks: [:]).audience?.overrides, [])
        XCTAssertNotEqual(try fixture.frame(), beforeLeft)
        XCTAssertEqual(try fixture.frame(on: .right), beforeRight, "Other pages' bindings must not alter this legend")
        XCTAssertEqual(fixture.status?.guidance.contains("Mac"), true)
        XCTAssertFalse(fixture.status?.guidance.localizedCaseInsensitiveContains("press 2") ?? true)

        model.workspace.show(.deck, on: .right)
        let preview = model.workspace.input(.right, decks: [:], page: .audience)
        XCTAssertEqual(preview.audience?.overrides, [], "Resolve assignments against the page being drawn")
        model.workspace.show(.audience, on: .right)
        fixture.press(2)
        XCTAssertTrue(audience.isPreview, "The custom button must not close Preview")
        model.workspace.show(.audience, on: .left)
        fixture.press(3, on: .right)
        XCTAssertTrue(audience.cutActive)
        XCTAssertEqual(fixture.status?.guidance.contains("Mac"), true)
        XCTAssertFalse(fixture.status?.guidance.localizedCaseInsensitiveContains("press 3") ?? true)
        fixture.press(3)
        XCTAssertTrue(audience.cutActive, "The custom button must not resume the scene")
        fixture.press(2, on: .right)
        XCTAssertFalse(audience.armed, "The other panel must still be able to close Preview")
    }

    @MainActor
    private final class Fixture {
        static let target = AudienceDisplay(
            id: 9, name: "Venue display", isMain: false, isMirrored: false, isAsleep: false
        )
        let model: RigModel
        let recorder = AudienceRecorder()
        private let output: AudienceOutput
        private let removeDisplay: () -> Void

        var status: RigAudienceStatus? {
            model.workspace.input(.left, decks: [:]).audience
        }

        init(
            test: XCTestCase, now: @escaping () -> Date = { Date(timeIntervalSince1970: 1_700_000_000) },
            uptime: @escaping () -> TimeInterval = { 1 }
        ) {
            let primary = AudienceDisplay(
                id: 1, name: "Main display", isMain: true, isMirrored: false, isAsleep: false
            )
            var displays = [primary, Self.target]
            output = AudienceOutput(displaySnapshot: { displays })
            removeDisplay = { displays = [primary] }
            let manager = AudienceManager(now: now, presenter: recorder.presenter, output: output, uptime: uptime)
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            test.addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
            model = RigModel(
                defaults: makeWorkspaceDefaults(for: test),
                shows: RigShows(store: ShowArchiveStore(directory: directory)),
                preflight: RigPreflightMonitor(backend: InertMIDIBackend(), store: nil),
                controls: RigControls(uptime: { 1 }), audience: manager
            )
            model.workspace.show(.audience, on: .left)
            model.workspace.show(.audience, on: .right)
            model.controls.output = { _, _ in XCTFail("Audience controls must not send MIDI") }
        }

        func press(_ slot: Int, on side: PanelSide = .left) {
            let line = "S8_CONTROL display_button \(side.workspaceName) \(slot)"
            model.controls.handle("\(line) down")
            model.controls.handle("\(line) up")
        }

        func turn(_ encoder: Int, on side: PanelSide, delta: Int = 50) {
            model.controls.handle("S8_CONTROL screen_encoder \(side.workspaceName) \(encoder) \(delta)")
        }

        func loseDisplay() {
            removeDisplay()
            output.refreshDestinations()
            // The real output closes before it delivers this callback; no window is opened by the fixture.
            output.onLoss?()
        }

        func frame(
            on side: PanelSide = .left, named name: String? = nil, layout: RigPageLayout? = nil
        ) throws -> String {
            let workspace = model.workspace
            let records = try capture((
                left: workspace.input(.left, decks: [:], layout: layout),
                right: workspace.input(.right, decks: [:], layout: layout)
            ))
            let record = try XCTUnwrap(records[side])
            XCTAssertEqual(record.bitmap.width, 480)
            XCTAssertEqual(record.bitmap.height, 272)
            if let name, let path = ProcessInfo.processInfo.environment["RIG_AUDIENCE_CAPTURE"], !path.isEmpty {
                let folder = URL(fileURLWithPath: path, isDirectory: true)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                XCTAssertTrue(record.bitmap.writePNG(to: folder.appendingPathComponent("audience-\(name).png")))
                try record.bytes.write(to: folder.appendingPathComponent("audience-\(name).s8record"))
            }
            return record.digest
        }
    }
}
