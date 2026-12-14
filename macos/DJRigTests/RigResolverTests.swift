@testable import DJRig
import XCTest

final class RigResolverTests: XCTestCase {
    private let context = RigContext(page: "coach", workspace: "main", profile: "club", device: "s8")

    private func bind(
        _ control: String, _ scope: RigScope, _ match: String = "*", native: String? = nil, midi: String? = nil,
        override: Bool = false
    ) -> RigBinding {
        RigBinding(
            control: control, scope: scope,
            match: match, native: native, midi: midi, protectedOverride: override
        )
    }

    // MARK: Resolution order

    func testScopesResolveModifierPageWorkspaceProfileDevice() {
        let control = "left.button.2"
        let bindings = [
            bind(control, .device, native: "close"),
            bind(control, .profile, "club", native: "queue"),
            bind(control, .workspace, "main", native: "move"),
            bind(control, .page, "coach", native: "browser"),
            bind(control, .modifier, "shift", native: "coach")
        ]
        func resolved(_ ctx: RigContext) -> String? {
            RigResolver.resolve(control: control, context: ctx, bindings: bindings)?.native
        }
        var shifted = context
        shifted.modifiers = ["shift"]
        XCTAssertEqual(resolved(shifted), "coach")
        XCTAssertEqual(resolved(context), "browser")
        var other = context
        other.page = "queue"
        XCTAssertEqual(resolved(other), "move")
        other.workspace = "x"
        XCTAssertEqual(resolved(other), "queue")
        other.profile = "x"
        XCTAssertEqual(resolved(other), "close")
        XCTAssertNil(RigResolver.resolve(control: "left.button.3", context: context, bindings: bindings))
    }

    func testExactMatchBeatsWildcardWithinScope() {
        let bindings = [
            bind("left.button.2", .page, "*", native: "close"),
            bind("left.button.2", .page, "coach", native: "queue")
        ]
        let winner = RigResolver.resolve(control: "left.button.2", context: context, bindings: bindings)
        XCTAssertEqual(winner?.native, "queue")
    }

    func testProtectedControlsNeedDeliberateOverride() {
        let plain = bind("left.button.1", .device, native: "close")
        let forced = bind("left.button.1", .device, native: "close", override: true)
        XCTAssertNil(RigResolver.resolve(control: "left.button.1", context: context, bindings: [plain]))
        XCTAssertNotNil(RigResolver.resolve(control: "left.button.1", context: context, bindings: [forced]))
        XCTAssertThrowsError(try plain.validate())
        XCTAssertNoThrow(try forced.validate())
        XCTAssertTrue(RigBinding.isProtected(control: "right.deck"))
        XCTAssertFalse(RigBinding.isProtected(control: "midi.1.note.1"))
    }

    // MARK: Ownership

    func testReleaseUsesTheOwnerRecordedAtPressAcrossContextAndBindingChanges() {
        var dispatcher = RigDispatcher()
        let first = [bind("left.button.2", .page, "coach", midi: "midi.1.note.64")]
        XCTAssertEqual(
            dispatcher.handle(control: "left.button.2", value: 1, context: context, bindings: first),
            [.midi("midi.1.note.64", 127)]
        )
        var moved = context
        moved.page = "queue"
        let second = [bind("left.button.2", .page, "queue", midi: "midi.1.note.70")]
        XCTAssertEqual(
            dispatcher.handle(control: "left.button.2", value: 0, context: moved, bindings: second),
            [.midi("midi.1.note.64", 0)]
        )
        XCTAssertEqual(dispatcher.handle(control: "left.button.2", value: 0, context: moved, bindings: second), [])
    }

    func testDuplicateDownIgnoredAndSharedAddressIsRefCounted() {
        var dispatcher = RigDispatcher()
        let note = "midi.2.note.9"
        let bindings = [
            bind("left.button.2", .device, midi: note),
            bind("right.button.2", .device, midi: note)
        ]
        let first = dispatcher.handle(control: "left.button.2", value: 1, context: context, bindings: bindings)
        XCTAssertEqual(first.count, 1)
        XCTAssertEqual(dispatcher.handle(control: "left.button.2", value: 1, context: context, bindings: bindings), [])
        XCTAssertEqual(dispatcher.handle(control: "right.button.2", value: 1, context: context, bindings: bindings), [])
        XCTAssertEqual(dispatcher.handle(control: "left.button.2", value: 0, context: context, bindings: bindings), [])
        XCTAssertEqual(
            dispatcher.handle(control: "right.button.2", value: 0, context: context, bindings: bindings),
            [.midi(note, 0)]
        )
    }

    func testBothNativeAndMIDIOnPressMacroReleaseAndReleaseAll() {
        var dispatcher = RigDispatcher()
        let bindings = [
            bind("left.button.2", .device, native: "queue", midi: "midi.1.cc.7"),
            bind("left.button.3", .device, native: "macro:go"),
            bind("midi.1.note.5", .device, midi: "midi.1.note.6")
        ]
        XCTAssertEqual(
            dispatcher.handle(control: "left.button.2", value: 1, context: context, bindings: bindings),
            [.native("queue"), .midi("midi.1.cc.7", 127)]
        )
        XCTAssertEqual(
            dispatcher.handle(control: "left.button.3", value: 1, context: context, bindings: bindings),
            [.startMacro(id: "go", owner: "left.button.3")]
        )
        _ = dispatcher.handle(control: "midi.1.note.5", value: 100, context: context, bindings: bindings)
        XCTAssertEqual(
            dispatcher.releaseAll(),
            [.midi("midi.1.cc.7", 0), .releaseMacro(owner: "left.button.3"), .midi("midi.1.note.6", 0)]
        )
        XCTAssertEqual(dispatcher.heldControls, [])
    }

    func testHoldsAreOwnedPerSourceAndReleaseAllBySourceKeepsTheRest() {
        var dispatcher = RigDispatcher()
        let bindings = [bind("midi.1.note.5", .device, midi: "midi.1.note.6")]
        func down(_ source: String) -> [RigAction] {
            dispatcher.handle(
                control: "midi.1.note.5", value: 127, context: context, bindings: bindings, source: source
            )
        }
        XCTAssertEqual(down("daw"), [.midi("midi.1.note.6", 127)])
        XCTAssertEqual(down("launchpad"), [])
        XCTAssertEqual(down("daw"), [])
        XCTAssertEqual(dispatcher.releaseAll(source: "daw"), [])
        XCTAssertTrue(dispatcher.isHeld("midi.1.note.5", source: "launchpad"))
        XCTAssertFalse(dispatcher.isHeld("midi.1.note.5", source: "daw"))
        XCTAssertEqual(dispatcher.releaseAll(source: "launchpad"), [.midi("midi.1.note.6", 0)])
    }

    func testModifierIsHeldOnlyWhileItsControlIsDown() {
        var dispatcher = RigDispatcher()
        let bindings = [
            bind("left.button.5", .device, native: "modifier:shift"),
            bind("right.button.2", .modifier, "shift", native: "queue"),
            bind("right.button.2", .device, native: "close")
        ]
        func tap() -> [RigAction] {
            dispatcher.handle(control: "right.button.2", value: 1, context: context, bindings: bindings)
        }
        XCTAssertEqual(tap(), [.native("close")])
        _ = dispatcher.handle(control: "right.button.2", value: 0, context: context, bindings: bindings)
        XCTAssertEqual(dispatcher.handle(control: "left.button.5", value: 1, context: context, bindings: bindings), [])
        XCTAssertEqual(dispatcher.modifiers, ["shift"])
        XCTAssertEqual(tap(), [.native("queue")])
        _ = dispatcher.handle(control: "right.button.2", value: 0, context: context, bindings: bindings)
        _ = dispatcher.handle(control: "left.button.5", value: 0, context: context, bindings: bindings)
        XCTAssertEqual(dispatcher.modifiers, [])
        XCTAssertEqual(tap(), [.native("close")])
    }

    func testRelativeControlsMapToCenteredCCAndNotesPulse() {
        var dispatcher = RigDispatcher()
        let bindings = [
            bind("left.encoder.1", .page, "coach", midi: "midi.1.cc.20"),
            bind("left.browse", .device, midi: "midi.1.note.3")
        ]
        XCTAssertEqual(
            dispatcher.handle(control: "left.encoder.1", value: -2, context: context, bindings: bindings),
            [.midi("midi.1.cc.20", 62)]
        )
        XCTAssertEqual(
            dispatcher.handle(control: "left.encoder.1", value: 500, context: context, bindings: bindings),
            [.midi("midi.1.cc.20", 127)]
        )
        XCTAssertEqual(dispatcher.handle(control: "left.encoder.1", value: 0, context: context, bindings: bindings), [])
        XCTAssertEqual(
            dispatcher.handle(control: "left.browse", value: 1, context: context, bindings: bindings),
            [.midi("midi.1.note.3", 127), .midi("midi.1.note.3", 0)]
        )
        var elsewhere = context
        elsewhere.page = "queue"
        let unbound = dispatcher.handle(control: "left.encoder.1", value: 1, context: elsewhere, bindings: bindings)
        XCTAssertEqual(unbound, [])
    }

    // MARK: Validation

    func testBindingValidationRejectsMalformedValues() {
        func fails(_ binding: RigBinding) {
            XCTAssertThrowsError(try binding.validate(), "\(binding)")
        }
        fails(bind("left.button.9", .device, native: "close"))
        fails(bind("midi.0.note.1", .device, native: "close"))
        fails(bind("midi.1.cc.128", .device, native: "close"))
        fails(bind("left.button.2", .device))
        fails(bind("left.button.2", .device, native: "reboot"))
        fails(bind("left.button.2", .device, midi: "midi.1.note.01"))
        fails(bind("left.button.2", .modifier, "*", native: "close"))
        fails(bind("left.button.2", .device, native: "macro:bad name"))
        XCTAssertNoThrow(try bind("midi.16.cc.127", .device, native: "macro:go", midi: "midi.1.note.0").validate())
    }

    func testValidateActionsChecksReferencesAndDuplicates() {
        let macro = RigMacro(id: "go", steps: [.native("close")])
        let binding = bind("left.button.2", .device, native: "macro:go")
        XCTAssertNoThrow(try validateActions(bindings: [binding], macros: [macro]))
        XCTAssertThrowsError(try validateActions(bindings: [binding], macros: []))
        XCTAssertThrowsError(try validateActions(bindings: [binding, binding], macros: [macro]))
        var twin = binding
        twin.id = "other"
        XCTAssertThrowsError(try validateActions(bindings: [binding, twin], macros: [macro]))
        XCTAssertThrowsError(try validateActions(bindings: [], macros: [macro, macro]))
    }

    func testBindingRoundTripsThroughJSON() throws {
        let binding = bind("left.button.2", .page, "coach", native: "queue", midi: "midi.1.note.64")
        let data = try JSONEncoder().encode(binding)
        XCTAssertEqual(try JSONDecoder().decode(RigBinding.self, from: data), binding)
        let macro = RigMacro(id: "m", steps: [.branch(RigCondition(fact: .playing, value: "1"), then: [.delay(1)])])
        XCTAssertEqual(try JSONDecoder().decode(RigMacro.self, from: JSONEncoder().encode(macro)), macro)
    }
}
