@testable import DJRig
import S8Views
import XCTest

@MainActor
final class RigControlsTests: XCTestCase {
    private struct Sent: Equatable {
        let address: String
        let value: Int
    }

    private var sent: [Sent] = []

    private func makeControls(
        _ bindings: [RigBinding] = [], macros: [RigMacro] = [], browseRoute: RigBrowseRoute = .none
    ) -> (RigControls, RigWorkspace) {
        let name = "RigControlsTests.\(UUID().uuidString)"
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: name) }
        guard let defaults = UserDefaults(suiteName: name) else { preconditionFailure("No test domain") }
        let workspace = RigWorkspace(defaults: defaults)
        workspace.browseRoute = browseRoute
        let controls = RigControls()
        sent = []
        controls.output = { [unowned self] address, value in sent.append(Sent(address: address, value: value)) }
        controls.active = { RigControlsConfig(bindings: bindings, macros: macros, workspace: "w", profile: "p") }
        controls.attach(workspace: workspace)
        return (controls, workspace)
    }

    private func bind(
        _ control: String, native: String? = nil, midi: String? = nil, scope: RigScope = .device, match: String = "*"
    ) -> RigBinding {
        RigBinding(control: control, scope: scope, match: match, native: native, midi: midi)
    }

    private let buttonDown = "S8_CONTROL display_button left 6 down"
    private let buttonUp = "S8_CONTROL display_button left 6 up"

    func testUnboundNativeEventsReachTheWorkspaceOnce() {
        let (controls, workspace) = makeControls()
        controls.handle(buttonDown)
        XCTAssertEqual(workspace.page(.left), .browser)
        XCTAssertTrue(sent.isEmpty)
    }

    func testBoundButtonSendsOnceAndNeverReachesTheWorkspace() {
        let (controls, workspace) = makeControls([bind("left.button.6", midi: "midi.1.note.64")])
        controls.handle(buttonDown)
        controls.handle(buttonDown)
        XCTAssertEqual(sent, [Sent(address: "midi.1.note.64", value: 127)])
        XCTAssertEqual(workspace.page(.left), RigWorkspace.defaultPage)
        controls.handle(buttonUp)
        XCTAssertEqual(sent.last, Sent(address: "midi.1.note.64", value: 0))
        XCTAssertEqual(sent.count, 2)
    }

    func testReleaseUsesOwnershipRecordedAtPress() {
        let (controls, _) = makeControls([bind("left.button.6", midi: "midi.1.note.64")])
        controls.handle(buttonDown)
        controls.active = { RigControlsConfig() }
        controls.handle(buttonUp)
        XCTAssertEqual(sent, [Sent(address: "midi.1.note.64", value: 127), Sent(address: "midi.1.note.64", value: 0)])
    }

    func testNativeBindingNavigatesOnItsOwnSide() {
        let (controls, workspace) = makeControls([bind("left.button.6", native: "nextPage")])
        controls.handle(buttonDown)
        controls.handle(buttonUp)
        XCTAssertEqual(workspace.page(.left), .browser)
        XCTAssertEqual(workspace.page(.right), RigWorkspace.defaultPage)
    }

    func testExternalMIDIDrivesBothPanelsAndUnboundMIDIIsIgnored() {
        let (controls, workspace) = makeControls([bind("midi.1.note.64", native: "browser")])
        controls.handleMIDI("midi.1.note.65", value: 127, role: .daw)
        XCTAssertEqual(workspace.page(.left), RigWorkspace.defaultPage)
        controls.handleMIDI("midi.1.note.64", value: 127, role: .daw)
        XCTAssertEqual(workspace.page(.left), .browser)
        XCTAssertEqual(workspace.page(.right), .browser)
        controls.handleMIDI("not an address", value: 127, role: .daw)
        XCTAssertTrue(sent.isEmpty)
    }

    func testKnobBindingFollowsThePageOfItsPanel() {
        let knob = bind("left.encoder.1", midi: "midi.1.cc.20", scope: .page, match: RigPage.browser.rawValue)
        let (controls, workspace) = makeControls([knob])
        controls.handle("S8_CONTROL screen_encoder left 1 3")
        XCTAssertTrue(sent.isEmpty)
        workspace.show(.browser, on: .left)
        controls.handle("S8_CONTROL screen_encoder left 1 3")
        XCTAssertEqual(sent, [Sent(address: "midi.1.cc.20", value: 67)])
    }

    func testLearnCapturesOneControlAndConsumesIt() {
        let (controls, workspace) = makeControls()
        var captured: [String] = []
        controls.beginLearn { captured.append($0.control) }
        XCTAssertTrue(controls.learning)
        controls.handle(buttonDown)
        controls.handle(buttonUp)
        XCTAssertEqual(captured, ["left.button.6"])
        XCTAssertFalse(controls.learning)
        XCTAssertEqual(workspace.page(.left), RigWorkspace.defaultPage)
        controls.handle(buttonDown)
        XCTAssertEqual(workspace.page(.left), .browser)
        controls.beginLearn { captured.append($0.control) }
        controls.handleMIDI("midi.3.cc.7", value: 90, role: .daw)
        XCTAssertEqual(captured.last, "midi.3.cc.7")
    }

    func testMic2UsesProtectedActionWithoutTakingLearnOrSendingMIDI() {
        let (controls, workspace) = makeControls([
            bind("mixer.mic2", midi: "midi.1.note.64")
        ])
        var tagRequests = 0
        var captured: [String] = []
        controls.requestMixTag = { tagRequests += 1 }
        controls.beginLearn { captured.append($0.control) }
        controls.handle("S8_RIG mix_tag")
        XCTAssertEqual(tagRequests, 1)
        XCTAssertTrue(sent.isEmpty)
        XCTAssertTrue(controls.learning)
        XCTAssertEqual(workspace.page(.left), RigWorkspace.defaultPage)
        controls.handle(buttonDown)
        XCTAssertEqual(captured, ["left.button.6"])
    }

    func testDjayOwnedBrowseCannotReachLearnOrBindings() {
        let (controls, workspace) = makeControls([
            bind("left.browse", midi: "midi.1.cc.20"), bind("left.press", midi: "midi.1.note.64"),
            bind("right.browse", midi: "midi.1.cc.21"), bind("right.press", midi: "midi.1.note.65")
        ], browseRoute: .right)
        func turnAndPressLeft() {
            controls.handle("S8_RIG browse left 1")
            controls.handle("S8_RIG press left down")
            controls.handle("S8_RIG press left up")
        }

        turnAndPressLeft()
        XCTAssertTrue(sent.isEmpty)
        var captured: [String] = []
        controls.beginLearn { captured.append($0.control) }
        turnAndPressLeft()
        controls.handle("S8_RIG deck left 3")
        XCTAssertEqual(workspace.deck(.left), 3)
        XCTAssertTrue(controls.learning)
        controls.handle("S8_RIG browse right 1")
        XCTAssertEqual(captured, ["right.browse"])

        controls.handle("S8_RIG browse right 1")
        controls.handle("S8_RIG press right down")
        controls.handle("S8_RIG press right up")
        controls.handle(buttonDown)
        XCTAssertEqual(workspace.page(.left), .browser)
        XCTAssertEqual(sent, [
            Sent(address: "midi.1.cc.21", value: 65),
            Sent(address: "midi.1.note.65", value: 127),
            Sent(address: "midi.1.note.65", value: 0)
        ])
    }

    func testBridgeStopFreesNativeHoldsAndCapturedEdgesButKeepsExternalMIDI() {
        let (controls, workspace) = makeControls([
            bind("left.press", midi: "midi.1.note.64"), bind("midi.1.note.5", midi: "midi.1.note.65")
        ], browseRoute: .left)
        controls.handle("S8_RIG deck left 3")
        controls.handle("S8_RIG press left down")
        controls.handleMIDI("midi.1.note.5", value: 127, role: .daw)
        controls.beginLearn { _ in }
        controls.handle(buttonDown)

        controls.bridgeDidStop()
        XCTAssertFalse(workspace.isFollowing(.left))
        XCTAssertEqual(sent, [
            Sent(address: "midi.1.note.64", value: 127),
            Sent(address: "midi.1.note.65", value: 127),
            Sent(address: "midi.1.note.64", value: 0)
        ])
        controls.handle(buttonDown)
        XCTAssertEqual(workspace.page(.left), .browser, "Learn did not swallow the new bridge's first press")
        controls.handleMIDI("midi.1.note.5", value: 0, role: .daw)
        XCTAssertEqual(sent.last, Sent(address: "midi.1.note.65", value: 0))
    }

    func testCancelLearnIsIdempotent() {
        let (controls, _) = makeControls()
        var captured = 0
        controls.beginLearn { _ in captured += 1 }
        controls.cancelLearn()
        controls.cancelLearn()
        controls.handleMIDI("midi.1.note.1", value: 127, role: .daw)
        XCTAssertEqual(captured, 0)
    }

    func testCancelReleasesHeldOutputsAndStopsInputUntilResumed() {
        let (controls, _) = makeControls([bind("midi.1.note.64", midi: "midi.1.note.70")])
        controls.handleMIDI("midi.1.note.64", value: 127, role: .daw)
        controls.cancel()
        XCTAssertEqual(sent, [Sent(address: "midi.1.note.70", value: 127), Sent(address: "midi.1.note.70", value: 0)])
        controls.cancel()
        controls.handleMIDI("midi.1.note.64", value: 127, role: .daw)
        XCTAssertEqual(sent.count, 2)
        controls.resume()
        controls.handleMIDI("midi.1.note.64", value: 127, role: .daw)
        XCTAssertEqual(sent.count, 3)
    }
}

extension RigControlsTests {
    func testSameAddressFromTwoRolesIsOwnedSeparatelyAndDepartureReleasesOnlyItsRole() {
        let (controls, _) = makeControls([bind("midi.1.note.64", midi: "midi.1.note.70")])
        controls.handleMIDI("midi.1.note.64", value: 127, role: .daw)
        controls.handleMIDI("midi.1.note.64", value: 127, role: .launchpad)
        XCTAssertEqual(sent, [Sent(address: "midi.1.note.70", value: 127)])
        controls.depart(.daw)
        XCTAssertEqual(sent.count, 1, "the launchpad still holds the shared output")
        controls.handleMIDI("midi.1.note.64", value: 0, role: .daw)
        XCTAssertEqual(sent.count, 1)
        controls.handleMIDI("midi.1.note.64", value: 0, role: .launchpad)
        XCTAssertEqual(sent.last, Sent(address: "midi.1.note.70", value: 0))
        XCTAssertEqual(sent.count, 2)
    }

    func testDepartureLeavesNativeHoldsAndOtherRolesAlone() {
        let (controls, _) = makeControls([
            bind("left.button.6", midi: "midi.1.note.64"), bind("midi.1.note.5", midi: "midi.1.note.6")
        ])
        controls.handle(buttonDown)
        controls.handleMIDI("midi.1.note.5", value: 127, role: .daw)
        controls.depart(.daw)
        XCTAssertEqual(sent.last, Sent(address: "midi.1.note.6", value: 0))
        controls.handle(buttonUp)
        XCTAssertEqual(sent.last, Sent(address: "midi.1.note.64", value: 0))
        XCTAssertEqual(sent.count, 4)
    }

    func testDeviceScopeMatchesSourceRoleAndNativeIsS8() {
        let (controls, _) = makeControls([
            bind("midi.1.note.1", midi: "midi.1.note.2", scope: .device, match: "launchpad"),
            bind("left.button.6", midi: "midi.1.note.3", scope: .device, match: "s8")
        ])
        controls.handleMIDI("midi.1.note.1", value: 127, role: .daw)
        XCTAssertTrue(sent.isEmpty)
        controls.handleMIDI("midi.1.note.1", value: 127, role: .launchpad)
        XCTAssertEqual(sent, [Sent(address: "midi.1.note.2", value: 127)])
        controls.handle(buttonDown)
        XCTAssertEqual(sent.last, Sent(address: "midi.1.note.3", value: 127))
    }

    func testLearnNeverSwallowsReleaseOfAnAlreadyHeldControl() {
        let (controls, _) = makeControls([bind("midi.1.note.64", midi: "midi.1.note.70")])
        controls.handleMIDI("midi.1.note.64", value: 127, role: .daw)
        var captured: [String] = []
        controls.beginLearn { captured.append($0.control) }
        controls.handleMIDI("midi.1.note.64", value: 127, role: .daw)
        XCTAssertTrue(captured.isEmpty)
        XCTAssertTrue(controls.learning)
        controls.handleMIDI("midi.1.note.64", value: 0, role: .daw)
        XCTAssertEqual(sent.last, Sent(address: "midi.1.note.70", value: 0))
    }

    func testCapturedPressIgnoresDuplicateDownUntilItsRelease() {
        let (controls, _) = makeControls([bind("midi.1.note.64", midi: "midi.1.note.70")])
        var captured: [String] = []
        controls.beginLearn { captured.append($0.control) }
        controls.handleMIDI("midi.1.note.64", value: 127, role: .daw)
        controls.handleMIDI("midi.1.note.64", value: 127, role: .daw)
        XCTAssertEqual(captured, ["midi.1.note.64"])
        XCTAssertTrue(sent.isEmpty)
        controls.handleMIDI("midi.1.note.64", value: 0, role: .daw)
        controls.handleMIDI("midi.1.note.64", value: 127, role: .daw)
        XCTAssertEqual(sent, [Sent(address: "midi.1.note.70", value: 127)])
    }

    func testModifierHeldOnOneControlSelectsBindingOnAnother() {
        let (controls, workspace) = makeControls([
            bind("left.button.5", native: "modifier:shift"),
            bind("left.button.6", native: "browser", scope: .modifier, match: "shift")
        ])
        controls.handle("S8_CONTROL display_button left 6 down")
        controls.handle("S8_CONTROL display_button left 6 up")
        XCTAssertEqual(workspace.page(.left), .browser, "unbound without the modifier: workspace default")
        workspace.show(.coach, on: .left)
        controls.handle("S8_CONTROL display_button left 5 down")
        XCTAssertEqual(controls.modifiers, ["shift"])
        controls.handle(buttonDown)
        XCTAssertEqual(workspace.page(.left), .browser)
        controls.handle(buttonUp)
        controls.handle("S8_CONTROL display_button left 5 up")
        XCTAssertTrue(controls.modifiers.isEmpty)
    }

    func testMacroStartsOncePerHoldAndCancelEndsIt() {
        let macro = RigMacro(id: "m1", steps: [.hold("midi.1.note.60")])
        let (controls, _) = makeControls([bind("left.button.6", native: "macro:m1")], macros: [macro])
        controls.handle(buttonDown)
        controls.handle(buttonDown)
        XCTAssertEqual(sent.filter { $0.address == "midi.1.note.60" && $0.value == 127 }.count, 1)
        controls.cancel()
        XCTAssertEqual(controls.runner.running, [])
        XCTAssertEqual(sent.last, Sent(address: "midi.1.note.60", value: 0))
    }
}
