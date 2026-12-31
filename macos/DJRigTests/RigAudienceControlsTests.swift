@testable import DJRig
import S8Views
import XCTest

@MainActor
final class RigAudienceControlsTests: XCTestCase {
    func testAudienceDefaultsAreLocalToEitherPanelAndOnlyRunOnNewPress() {
        for side in [PanelSide.left, .right] {
            let rig = makeRig()
            defer { rig.manager.shutdown() }
            let other = side.workspaceOpposite
            rig.manager.display = Fixture.displayID
            rig.button(2, on: side, down: true) // A Coach press already owns slot 2.
            rig.workspace.show(.audience, on: side)
            rig.button(2, on: side, down: true)
            rig.button(2, on: side, down: false)
            rig.turn(1, on: other, delta: 50)
            XCTAssertTrue(rig.recorder.opens.isEmpty)
            XCTAssertTrue(rig.manager.layers.isEmpty)
            XCTAssertEqual(rig.workspace.page(other), .deck)

            rig.button(2, on: side, down: true)
            rig.button(2, on: side, down: true)
            rig.button(2, on: side, down: false)
            XCTAssertEqual(rig.recorder.opens, [Fixture.displayID])
            XCTAssertEqual(rig.recorder.scenes, [.blackout])
            XCTAssertEqual(rig.recorder.closes, 0)
            XCTAssertEqual(rig.status(on: side)?.destination, "Extended TV")
            XCTAssertEqual(rig.status(on: side)?.armed, true)
            XCTAssertNil(rig.status(on: other))

            rig.turn(1, on: side, delta: 50)
            rig.turn(2, on: side, delta: 75)
            rig.turn(1, on: side, delta: -50)
            XCTAssertEqual(rig.status(on: side)?.countdown, .hidden)
            XCTAssertEqual(rig.status(on: side)?.visual, .off)
            rig.turn(2, on: side, delta: -50)
            XCTAssertEqual(rig.status(on: side)?.countdown, .off)
            rig.turn(3, on: side, delta: 50)
            rig.turn(4, on: side, delta: 80)
            XCTAssertEqual(rig.status(on: side)?.nowPlaying, .hidden)
            XCTAssertNil(rig.manager.scene.publicTrack)
            XCTAssertFalse(rig.manager.shareTrack)
            XCTAssertTrue(rig.midi.isEmpty)
        }
    }

    func testOnlyDeliberateTurnsChangeOutputOnEitherPanel() {
        let rig = makeRig()
        defer { rig.manager.shutdown() }
        rig.workspace.setLinked(true)
        rig.workspace.show(.audience, on: .left)
        rig.manager.display = Fixture.displayID
        rig.tap(2, on: .left)

        for side in [PanelSide.left, .right] {
            for slot in 1 ... 3 {
                for delta in [1, -1, 1, -1] {
                    rig.turn(slot, on: side, delta: delta)
                }
            }
        }
        XCTAssertEqual(rig.recorder.scenes, [.blackout])

        rig.turn(1, on: .left, delta: 25)
        rig.turn(1, on: .right, delta: 25)
        rig.turn(2, on: .left, delta: 25)
        XCTAssertEqual(rig.recorder.scenes, [.blackout])
        rig.turn(1, on: .left, delta: 24)
        XCTAssertEqual(rig.recorder.scenes, [.blackout])
        rig.turn(1, on: .left, delta: 1)
        XCTAssertEqual(rig.recorder.scenes, [.blackout, .visual])

        rig.turn(2, on: .left, delta: 25)
        XCTAssertEqual(rig.manager.layers, [.visual, .countdown])
        let scenes = rig.recorder.scenes
        rig.turn(1, on: .right, delta: 25)
        XCTAssertEqual(rig.manager.layers, [.visual, .countdown])
        XCTAssertEqual(rig.recorder.scenes, scenes)

        rig.turn(1, on: .right, delta: -49)
        rig.turn(1, on: .right, delta: 1)
        rig.turn(1, on: .right, delta: -1)
        XCTAssertEqual(rig.recorder.scenes, scenes)
        rig.turn(1, on: .right, delta: -49)
        XCTAssertEqual(rig.manager.layers, [.countdown])
        XCTAssertEqual(rig.recorder.scenes.last, .blackout)
    }

    func testAllEightCombinationsFromEitherPanelMacAndMixedCommands() {
        let paths: [[PanelSide?]] = [[.left], [.right], [nil], [.left, .right, nil]]
        let steps: [(LayerEncoder, AudienceLayers)] = [
            (.visual, [.visual]),
            (.countdown, [.visual, .countdown]),
            (.visual, [.countdown]),
            (.nowPlaying, [.countdown, .nowPlaying]),
            (.visual, [.visual, .countdown, .nowPlaying]),
            (.countdown, [.visual, .nowPlaying]),
            (.visual, [.nowPlaying]),
            (.nowPlaying, [])
        ]
        for path in paths {
            let rig = makeRig()
            defer { rig.manager.shutdown() }
            rig.workspace.show(.audience, on: .left)
            rig.workspace.show(.audience, on: .right)
            rig.manager.armPreview()
            for (index, (encoder, expected)) in steps.enumerated() {
                let side = path[index % path.count]
                rig.set(encoder, expected: expected, on: side)
                let presented = rig.recorder.scenes
                rig.set(encoder, expected: expected, on: side)
                XCTAssertEqual(rig.recorder.scenes, presented, "Repeated turns must not republish")
                XCTAssertEqual(rig.manager.layers, expected, "Wrong enabled layers at step \(index)")
                XCTAssertEqual(rig.status(on: .left), rig.status(on: .right))
                XCTAssertEqual(rig.status(on: .left)?.visual, expected.contains(.visual) ? .visible : .off)
                XCTAssertEqual(rig.status(on: .left)?.countdown, expected.contains(.countdown) ? .hidden : .off)
                XCTAssertEqual(rig.status(on: .left)?.nowPlaying, expected.contains(.nowPlaying) ? .hidden : .off)
                XCTAssertFalse(rig.manager.shareTrack)
                XCTAssertFalse(rig.manager.cutActive)
            }
            XCTAssertTrue(rig.manager.armed)
            XCTAssertEqual(rig.manager.scene, .blackout)
            XCTAssertEqual(rig.workspace.page(.left), .audience)
            XCTAssertEqual(rig.workspace.page(.right), .audience)
            XCTAssertTrue(rig.midi.isEmpty)
        }
    }

    func testPartialTurnsExpireAcrossGapRouteChangesAndPageExit() {
        var now: TimeInterval = 1
        let rig = makeRig(uptime: { now })
        defer { rig.manager.shutdown() }
        rig.workspace.show(.audience, on: .left)
        rig.manager.display = Fixture.displayID
        rig.tap(2, on: .left)

        rig.turn(1, on: .left, delta: 49)
        now += 0.25
        rig.turn(1, on: .left, delta: 1)
        XCTAssertEqual(rig.recorder.scenes, [.blackout])
        rig.turn(1, on: .left, delta: 48)
        rig.controls.active = { RigControlsConfig(workspace: "show-b") }
        rig.turn(1, on: .left, delta: 1)
        XCTAssertEqual(rig.recorder.scenes, [.blackout])

        rig.turn(1, on: .left, delta: 48)
        rig.workspace.show(.coach, on: .left)
        rig.workspace.show(.audience, on: .left)
        rig.turn(1, on: .left, delta: 1)
        XCTAssertEqual(rig.recorder.scenes, [.blackout])

        rig.workspace.setPagePinned(true, on: .left)
        rig.turn(1, on: .left, delta: 49)
        rig.workspace.physical(3, on: .left)
        XCTAssertEqual(rig.workspace.page(.left), .audience)
        rig.turn(1, on: .left, delta: 1)
        XCTAssertEqual(rig.recorder.scenes, [.blackout])
        rig.turn(1, on: .left, delta: 49)
        XCTAssertEqual(rig.recorder.scenes, [.blackout, .visual])
    }

    func testLinkedPanelsShareStatusButDoNotDoubleActOrChangeOutputWhenLeaving() {
        let rig = makeRig()
        defer { rig.manager.shutdown() }
        rig.workspace.setLinked(true)
        rig.workspace.show(.audience, on: .left)
        rig.manager.display = Fixture.displayID
        rig.tap(2, on: .right)
        rig.turn(1, on: .left, delta: 50)

        rig.button(3, on: .right, down: true)
        rig.button(3, on: .right, down: true)
        rig.button(3, on: .right, down: false)
        XCTAssertEqual(rig.status(on: .left), rig.status(on: .right))
        XCTAssertEqual(rig.status(on: .left)?.cut, true)
        XCTAssertEqual(rig.status(on: .left)?.visual, .hidden)
        rig.turn(3, on: .left, delta: 50)
        XCTAssertEqual(rig.status(on: .right)?.nowPlaying, .hidden)
        XCTAssertEqual(rig.manager.layers, [.visual, .nowPlaying])
        XCTAssertEqual(rig.recorder.scenes.last, .blackout)
        rig.tap(3, on: .left)
        XCTAssertEqual(rig.status(on: .right)?.visual, .visible)
        XCTAssertEqual(rig.status(on: .right)?.nowPlaying, .hidden)
        XCTAssertNil(rig.manager.scene.publicTrack)

        let scenes = rig.recorder.scenes
        rig.tap(8, on: .right)
        XCTAssertEqual(rig.workspace.page(.left), .coach)
        XCTAssertEqual(rig.workspace.page(.right), .coach)
        rig.turn(1, on: .right, delta: 50)
        XCTAssertNil(rig.status(on: .left))
        XCTAssertNil(rig.status(on: .right))
        XCTAssertTrue(rig.manager.armed)
        XCTAssertEqual(rig.recorder.scenes, scenes)
        XCTAssertEqual(rig.recorder.closes, 0)
    }

    func testAudienceLeavesUnrelatedDisplayButtonsAvailable() {
        let rig = makeRig()
        rig.workspace.show(.audience, on: .left)
        rig.tap(1, on: .left)
        rig.tap(4, on: .left)
        XCTAssertEqual(rig.workspace.page(.left), .audience)

        rig.tap(5, on: .left)
        XCTAssertEqual(rig.workspace.page(.left), .parkingLot)
        rig.tap(8, on: .left)
        XCTAssertEqual(rig.workspace.page(.left), .audience)
        rig.tap(6, on: .left)
        XCTAssertEqual(rig.workspace.page(.left), .browser)
        rig.workspace.show(.audience, on: .left)
        rig.tap(7, on: .left)
        XCTAssertEqual(rig.workspace.page(.left), .upNext)
        XCTAssertTrue(rig.recorder.opens.isEmpty)
        XCTAssertTrue(rig.recorder.scenes.isEmpty)
    }

    func testLockBlocksArmButPermitsLayerChangesBlackoutAndStop() {
        let rig = makeRig()
        defer { rig.manager.shutdown() }
        rig.workspace.show(.audience, on: .right)
        rig.manager.display = Fixture.displayID
        rig.manager.locked = true
        rig.tap(2, on: .right)
        XCTAssertTrue(rig.recorder.opens.isEmpty)
        XCTAssertEqual(rig.status(on: .right)?.locked, true)
        XCTAssertTrue(rig.status(on: .right)?.guidance.hasPrefix("On Mac: ") == true)

        rig.manager.locked = false
        rig.tap(2, on: .right)
        rig.manager.setShareTrack(true) // Only the Mac grants this consent.
        rig.manager.locked = true
        rig.turn(1, on: .right, delta: 50)
        rig.turn(2, on: .right, delta: 50)
        XCTAssertEqual(rig.manager.layers, [.visual, .countdown])
        XCTAssertEqual(rig.recorder.scenes.last, .visual)
        rig.tap(3, on: .right)
        rig.turn(3, on: .right, delta: 50)
        rig.turn(2, on: .right, delta: -50)
        XCTAssertEqual(rig.recorder.scenes.last, .blackout)
        XCTAssertEqual(rig.manager.layers, [.visual, .nowPlaying])
        rig.tap(2, on: .right)
        XCTAssertEqual(rig.recorder.closes, 1)
        XCTAssertEqual(rig.status(on: .right)?.armed, false)
        XCTAssertEqual(rig.status(on: .right)?.cut, false)
        XCTAssertFalse(rig.manager.shareTrack)
    }

    func testLossRequiresExternalReselectionAndPreviewIsNeverArmedByPanel() {
        let rig = makeRig()
        defer { rig.manager.shutdown() }
        rig.workspace.show(.audience, on: .left)
        rig.tap(2, on: .left)
        XCTAssertTrue(rig.recorder.opens.isEmpty)
        XCTAssertTrue(rig.status(on: .left)?.guidance.hasPrefix("On Mac: ") == true)
        rig.manager.armPreview()
        XCTAssertEqual(rig.status(on: .left)?.destination, "Mac Preview")
        rig.tap(2, on: .left)
        XCTAssertFalse(rig.manager.armed)

        rig.manager.display = Fixture.displayID
        rig.tap(2, on: .left)
        rig.turn(3, on: .left, delta: 50)
        rig.manager.setShareTrack(true)
        rig.setDisplay(nil)
        rig.output.onLoss?()
        XCTAssertTrue(rig.manager.layers.isEmpty)
        XCTAssertEqual(rig.status(on: .left)?.armed, false)
        XCTAssertTrue(rig.status(on: .left)?.guidance.hasPrefix("On Mac: ") == true)
        XCTAssertFalse(rig.manager.shareTrack)

        rig.setDisplay(99)
        rig.manager.refreshDisplays()
        rig.tap(2, on: .left)
        XCTAssertEqual(rig.recorder.opens, [nil, Fixture.displayID])
        rig.manager.display = 99
        rig.tap(2, on: .left)
        XCTAssertEqual(rig.recorder.opens, [nil, Fixture.displayID, 99])
        XCTAssertEqual(rig.recorder.scenes.last, .blackout)
        XCTAssertEqual(rig.status(on: .left)?.nowPlaying, .off)
        XCTAssertTrue(rig.manager.layers.isEmpty)
        XCTAssertFalse(rig.manager.shareTrack)
    }
}

extension RigAudienceControlsTests {
    func testExplicitBindingsAndLearnKeepOwnershipInsteadOfAudienceDefaults() {
        let rig = makeRig()
        defer { rig.manager.shutdown() }
        rig.workspace.show(.audience, on: .left)
        rig.manager.display = Fixture.displayID
        rig.controls.active = {
            RigControlsConfig(bindings: [
                RigBinding(control: "left.button.2", scope: .page, match: "audience", midi: "midi.1.note.60"),
                RigBinding(control: "left.encoder.1", scope: .page, match: "audience", native: "deck")
            ])
        }
        XCTAssertEqual(rig.status(on: .left)?.overrides, [.arm, .visual])
        XCTAssertEqual(rig.status(on: .left)?.guidance, "Arm in black on Mac")
        rig.button(2, on: .left, down: true)
        rig.turn(1, on: .left, delta: 1) // Bound navigation keeps raw input, including a single count.
        XCTAssertEqual(rig.workspace.page(.left), .deck)
        rig.workspace.show(.audience, on: .left)
        rig.button(2, on: .left, down: false)
        XCTAssertEqual(rig.midi, [127, 0])

        rig.controls.active = { RigControlsConfig() }
        var captured: String?
        rig.controls.beginLearn { captured = $0.control }
        rig.tap(2, on: .left)
        XCTAssertEqual(captured, "left.button.2")
        XCTAssertTrue(rig.recorder.opens.isEmpty)
        XCTAssertTrue(rig.manager.layers.isEmpty)
        XCTAssertEqual(rig.workspace.page(.left), .audience)
    }

    func testPartialTurnsDoNotCrossBindingOrLearnOwnership() {
        let rig = makeRig()
        defer { rig.manager.shutdown() }
        rig.workspace.show(.audience, on: .right)
        rig.manager.display = Fixture.displayID
        rig.tap(2, on: .right)

        rig.turn(1, on: .right, delta: 49)
        rig.controls.active = {
            RigControlsConfig(bindings: [
                RigBinding(control: "right.encoder.1", scope: .page, match: "audience", midi: "midi.1.cc.60")
            ])
        }
        rig.turn(1, on: .right, delta: 51)
        XCTAssertEqual(rig.midi, [115])
        rig.controls.active = { RigControlsConfig() }
        rig.turn(1, on: .right, delta: 1)
        XCTAssertEqual(rig.recorder.scenes, [.blackout])

        rig.turn(1, on: .right, delta: 48)
        var captured: RigControlInput?
        rig.controls.beginLearn { captured = $0 }
        rig.turn(1, on: .right, delta: 50)
        XCTAssertEqual(captured?.value, 50)
        rig.turn(1, on: .right, delta: 1)
        XCTAssertEqual(rig.recorder.scenes, [.blackout])
        rig.turn(1, on: .right, delta: 49)
        XCTAssertEqual(rig.recorder.scenes, [.blackout, .visual])
    }
}

private extension RigAudienceControlsTests {
    enum LayerEncoder: Int {
        case visual = 1
        case countdown
        case nowPlaying

        var layer: AudienceLayers {
            switch self {
            case .visual: .visual
            case .countdown: .countdown
            case .nowPlaying: .nowPlaying
            }
        }
    }

    func makeRig(uptime: @escaping () -> TimeInterval = { 1 }) -> Fixture {
        let name = "RigAudienceControlsTests.\(UUID().uuidString)"
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: name) }
        guard let defaults = UserDefaults(suiteName: name) else { preconditionFailure("No test domain") }
        return Fixture(defaults: defaults, uptime: uptime)
    }

    @MainActor
    final class Fixture {
        static let displayID: UInt32 = 17
        let recorder = AudienceRecorder()
        let controls: RigControls
        let output: AudienceOutput
        let manager: AudienceManager
        let workspace: RigWorkspace
        let setDisplay: (UInt32?) -> Void
        var midi: [Int] = []

        init(defaults: UserDefaults, uptime: @escaping () -> TimeInterval) {
            controls = RigControls(uptime: uptime)
            var secondary: UInt32? = Self.displayID
            setDisplay = { secondary = $0 }
            output = AudienceOutput(displaySnapshot: {
                let primary = AudienceDisplay(id: 1, name: "Mac", isMain: true, isMirrored: false, isAsleep: false)
                guard let secondary else { return [primary] }
                return [primary, AudienceDisplay(
                    id: secondary, name: "Extended TV", isMain: false, isMirrored: false, isAsleep: false
                )]
            })
            manager = AudienceManager(
                now: { Date(timeIntervalSince1970: 1_700_000_000) }, presenter: recorder.presenter, output: output
            )
            workspace = RigWorkspace(defaults: defaults)
            workspace.audience = manager
            controls.attach(workspace: workspace)
            controls.output = { [weak self] _, value in self?.midi.append(value) }
        }

        func status(on side: PanelSide) -> RigAudienceStatus? {
            workspace.input(side, decks: [:]).audience
        }

        func button(_ slot: Int, on side: PanelSide, down: Bool) {
            controls.handle("S8_CONTROL display_button \(side.workspaceName) \(slot) \(down ? "down" : "up")")
        }

        func tap(_ slot: Int, on side: PanelSide) {
            button(slot, on: side, down: true)
            button(slot, on: side, down: false)
        }

        func set(_ encoder: LayerEncoder, expected: AudienceLayers, on side: PanelSide?) {
            let enabled = expected.contains(encoder.layer)
            if let side {
                turn(encoder.rawValue, on: side, delta: enabled ? 50 : -50)
            } else {
                manager.setLayer(encoder.layer, enabled: enabled)
            }
        }

        func turn(_ slot: Int, on side: PanelSide, delta: Int) {
            controls.handle("S8_CONTROL screen_encoder \(side.workspaceName) \(slot) \(delta)")
        }
    }
}
