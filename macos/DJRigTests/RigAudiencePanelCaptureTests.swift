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
        fixture.model.controls.handle("S8_CONTROL screen_encoder right 1 50")
        XCTAssertEqual(fixture.recorder.scenes.last, .visual)
        XCTAssertEqual(fixture.status?.destination, Fixture.target.name)
        XCTAssertEqual(fixture.status?.scene, "Visual")
        let normal = try fixture.frame(named: "normal")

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
        let loss = try fixture.frame(named: "loss")
        fixture.press(2)
        XCTAssertEqual(fixture.recorder.opens, [Fixture.target.id], "Loss must not cause a fallback to Preview")
        XCTAssertEqual(Set([normal, locked, loss]).count, 3, "The physical panel frames must distinguish these states")
    }

    func testDisarmedPanelIgnoresCutAndMacRearmClearsPartialTurns() {
        let fixture = Fixture(test: self)
        let audience = fixture.model.audience
        defer { audience.shutdown() }
        audience.display = Fixture.target.id

        let status = audience.status
        for side in [PanelSide.left, .right] {
            fixture.press(3, on: side)
            XCTAssertFalse(audience.cutActive)
            XCTAssertEqual(audience.status, status)
            XCTAssertEqual(fixture.model.workspace.page(side), .audience)
            fixture.turn(1, on: side, delta: 50)
            XCTAssertEqual(audience.mode, .blackout)
            fixture.turn(1, on: side, delta: 49)
        }

        audience.armDisplay()
        fixture.turn(1, on: .left, delta: 1)
        fixture.turn(1, on: .right, delta: 1)
        XCTAssertEqual(fixture.recorder.scenes, [.blackout])
        XCTAssertEqual(audience.mode, .blackout)

        fixture.turn(2, on: .left, delta: 49)
        fixture.turn(3, on: .right, delta: 49)
        audience.disarm()
        audience.armDisplay()
        fixture.turn(2, on: .left, delta: 1)
        fixture.turn(3, on: .right, delta: 1)
        XCTAssertEqual(fixture.recorder.scenes, [.blackout, .blackout])
        XCTAssertEqual(audience.mode, .blackout)

        fixture.turn(3, on: .right, delta: 49)
        XCTAssertEqual(fixture.recorder.scenes.last, .nowPlaying(nil))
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
        let preview = try fixture.frame(named: "preview")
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
        XCTAssertNotEqual(try fixture.frame(named: "custom"), beforeLeft)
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

        init(test: XCTestCase) {
            let primary = AudienceDisplay(
                id: 1, name: "Main display", isMain: true, isMirrored: false, isAsleep: false
            )
            var displays = [primary, Self.target]
            output = AudienceOutput(displaySnapshot: { displays })
            removeDisplay = { displays = [primary] }
            let manager = AudienceManager(
                now: { Date(timeIntervalSince1970: 1_700_000_000) }, presenter: recorder.presenter, output: output
            )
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

        func turn(_ slot: Int, on side: PanelSide, delta: Int) {
            model.controls.handle("S8_CONTROL screen_encoder \(side.workspaceName) \(slot) \(delta)")
        }

        func loseDisplay() {
            removeDisplay()
            output.refreshDestinations()
            // The real output closes before it delivers this callback; no window is opened by the fixture.
            output.onLoss?()
        }

        func frame(on side: PanelSide = .left, named name: String? = nil) throws -> String {
            let records = try captureWorkspace(model.workspace, decks: [:])
            let record = try XCTUnwrap(records[side])
            XCTAssertEqual(record.bitmap.width, 480)
            XCTAssertEqual(record.bitmap.height, 272)
            if let name, let path = ProcessInfo.processInfo.environment["RIG_AUDIENCE_CAPTURE"], !path.isEmpty {
                let folder = URL(fileURLWithPath: path, isDirectory: true)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                XCTAssertTrue(record.bitmap.writePNG(to: folder.appendingPathComponent("audience-\(name).png")))
            }
            return record.digest
        }
    }
}
