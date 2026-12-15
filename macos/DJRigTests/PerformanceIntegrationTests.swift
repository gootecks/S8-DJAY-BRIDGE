@testable import DJRig
import S8Views
import XCTest

private func readout(
    health: String = "Live", state: HubFrame.SourceState = .receiving, age: Double = 100,
    playing: Bool? = true, loaded: Bool = true
) -> RigReadout {
    RigReadout(
        health: health, decks: [:],
        source: RigSourceReading(sessionId: "s", state: state, observationAgeMilliseconds: 10),
        deckReadings: [1: RigDeckReading(
            loadGeneration: 1, observationAgeMilliseconds: age, hasLoadedTrack: loaded, observedPlaying: playing
        )]
    )
}

final class PerformanceEvidenceTests: XCTestCase {
    func testFreshObservedPlaybackIsConfirmed() {
        XCTAssertEqual(PerformanceEvidence.playing(deck: 1, readout: readout(), sampledAt: 10, now: 10.1), true)
        XCTAssertEqual(
            PerformanceEvidence.playing(deck: 1, readout: readout(playing: false), sampledAt: 10, now: 10), false
        )
    }

    func testStaleInferredOrUnknownEvidenceIsNil() {
        for sample in [
            readout(playing: nil), readout(health: "Offline"), readout(state: .stale),
            readout(loaded: false), readout(age: RigFeedState.maxObservationAge)
        ] {
            XCTAssertNil(PerformanceEvidence.playing(deck: 1, readout: sample, sampledAt: 10, now: 10))
        }
        XCTAssertNil(PerformanceEvidence.playing(deck: 1, readout: readout(age: 900), sampledAt: 10, now: 10.2))
        XCTAssertNil(PerformanceEvidence.playing(deck: 1, readout: readout(), sampledAt: nil, now: 10))
        XCTAssertNil(PerformanceEvidence.playing(deck: 1, readout: readout(), sampledAt: 10, now: 9))
        XCTAssertNil(PerformanceEvidence.playing(deck: 2, readout: readout(), sampledAt: 10, now: 10))
    }
}

@MainActor
final class PerformanceLockTests: XCTestCase {
    private func model(controls: RigControls? = nil) throws -> RigModel {
        let name = "PerformanceLockTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        addTeardownBlock {
            UserDefaults.standard.removePersistentDomain(forName: name)
            try? FileManager.default.removeItem(at: directory)
        }
        let shows = RigShows(store: ShowArchiveStore(directory: directory))
        let preflight = RigPreflightMonitor(backend: InertMIDIBackend(), store: nil)
        return RigModel(defaults: defaults, shows: shows, preflight: preflight, controls: controls)
    }

    func testLearnVisualDraftAndFileUseTheSameRegistryAction() throws {
        let model = try model()
        let editor = AssignmentModel(
            controls: model.controls, shows: model.shows, preflight: model.preflight, workspace: model.workspace
        )
        let down = "S8_CONTROL display_button left 6 down"
        let release = "S8_CONTROL display_button left 6 up"
        var messages: [String] = []
        model.controls.output = { address, value in messages.append("\(address)=\(value)") }
        editor.add()
        editor.learn()
        model.controls.handle(down)
        model.controls.handle(down)
        model.controls.handle(release)
        XCTAssertEqual(editor.draft?.control, "left.button.6")
        XCTAssertEqual(model.workspace.page(.left), .deck, "Learn must consume the default Browser action")
        editor.draft?.native = "coach"
        editor.draft?.midi = "midi.2.note.60"
        editor.saveDraft()
        editor.stage()
        XCTAssertTrue(editor.staged, editor.message ?? "")
        model.controls.handle(down)
        model.controls.handle(release)
        XCTAssertTrue(messages.isEmpty)
        XCTAssertEqual(model.workspace.page(.left), .browser, "staging must not change the performing registry")

        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("Learned assignment.djrig")
        let composed = try XCTUnwrap(model.shows.staged)
        try model.shows.promote()
        try model.shows.exportPackage(to: file)
        try assertPromotedButton(model, down: down, release: release)

        let imported = try self.model()
        imported.controls.output = model.controls.output
        let report = try imported.shows.importPackage(from: file)
        XCTAssertEqual(report.document, composed)
        XCTAssertTrue(imported.shows.active.bindings.isEmpty)
        XCTAssertTrue(report.unresolvedEquipment.isEmpty)
        try imported.shows.promote()
        try assertPromotedButton(imported, down: down, release: release)
        let cycle = ["midi.2.note.60=127", "midi.2.note.60=0"]
        XCTAssertEqual(messages, cycle + cycle)
    }

    private func assertPromotedButton(_ model: RigModel, down: String, release: String) throws {
        model.workspace.show(.deck, on: .left)
        model.controls.handle(down)
        model.controls.handle(down)
        XCTAssertEqual(model.workspace.page(.left), .coach)
        XCTAssertEqual(model.workspace.page(.right), .deck)
        model.preflight.lock()
        XCTAssertThrowsError(try model.shows.promote()) { XCTAssertEqual($0 as? ShowError, .locked) }
        model.workspace.show(.requests, on: .left)
        model.controls.handle(release)
        model.controls.handle(release)
        XCTAssertEqual(model.workspace.page(.left), .requests, "release must not resolve a new page action")
    }

    func testPromotedScreenEncoderBindingRunsOnlyOnItsBoundPage() throws {
        let model = try model()
        let workspace = model.workspace
        var layout = workspace.pageLayout
        layout.deckMode = .waveform
        let turn = "S8_CONTROL screen_encoder left 2 4"
        let binding = RigBinding(
            control: "left.encoder.2", scope: .page, match: "deck", native: "pageParameter", midi: "midi.1.cc.20"
        )
        var values: [Int] = []
        model.controls.output = { _, value in values.append(value) }
        try model.shows.stage(
            bindings: [binding], macros: [], layout: RigLayoutDocument(name: "Waveform", layout: layout)
        )
        workspace.pageLayout = layout
        model.controls.handle("S8_RIG deck left 3")
        model.controls.handle(turn)
        XCTAssertTrue(values.isEmpty, "a staged binding cannot run")
        try model.shows.promote()
        model.preflight.lock()
        model.controls.handle(turn)
        XCTAssertEqual(values, [68], "the promoted assignment keeps its raw encoder input")
        XCTAssertNil(workspace.verifiedWaveformRevision(on: .left), "no service proof is present")
        workspace.show(.requests, on: .left)
        model.controls.handle(turn)
        XCTAssertEqual(values, [68], "the assignment is scoped to the Deck page")
    }

    private func showWithConditionalMacro() -> ShowDocument {
        let paused = RigCondition(fact: .paused, value: "1")
        let playing = RigCondition(fact: .playing, value: "1")
        let reusable = RigMacro(id: "reveal", steps: [
            .branch(RigCondition(fact: .workspace, value: "main"), then: [
                .branch(RigCondition(fact: .profile, value: "club"), then: [
                    .branch(RigCondition(fact: .page, value: "deck"), then: [.native("coach")])
                ])
            ])
        ])
        let trigger = RigMacro(id: "trigger", steps: [
            .branch(paused, then: [.native("parkingLot")], otherwise: [
                .wait(playing, timeout: 0.2), .delay(0.25), .call("reveal")
            ])
        ])
        let binding = RigBinding(control: "left.button.7", scope: .profile, match: "club", native: "macro:trigger")
        return ShowDocument(profile: "club", workspace: "main", bindings: [binding], macros: [trigger, reusable])
    }

    func testImportedMacroNeedsConfirmedStateAndRunsInTheTriggeringPanelContext() throws {
        let timers = FakeTimers()
        let controls = RigControls(schedule: timers.schedule)
        let model = try model(controls: controls)
        defer { controls.cancel() }
        let workspace = model.workspace
        _ = try model.shows.importPackage(data: ShowArchive.encode(showWithConditionalMacro()))
        try model.shows.promote()
        model.preflight.lock()
        var sample = readout(state: .stale, playing: false)
        controls.confirmedPlaying = { deck in
            PerformanceEvidence.playing(deck: deck, readout: sample, sampledAt: 10, now: 10.1)
        }
        let down = "S8_CONTROL display_button left 7 down"
        let release = "S8_CONTROL display_button left 7 up"

        controls.handle(down)
        controls.handle(release)
        timers.advance(0.5)
        XCTAssertEqual(controls.runner.outcomes["trigger"], .timedOut)
        XCTAssertEqual(workspace.page(.left), .deck, "unknown does not count as paused or playing")

        controls.handle(down)
        controls.handle(release)
        sample = readout(playing: true)
        timers.advance(0.1)
        XCTAssertEqual(workspace.page(.left), .deck, "confirmation resumed the wait, not the delayed action")
        controls.handle("S8_CONTROL display_button right 6 down")
        XCTAssertEqual(workspace.page(.right), .browser)
        timers.advance(0.3)
        XCTAssertEqual(controls.runner.outcomes["trigger"], .completed)
        XCTAssertEqual(workspace.page(.left), .coach)
        XCTAssertEqual(workspace.page(.right), .browser, "unrelated input cannot move the macro to the other panel")

        sample = readout(playing: false)
        controls.handle(down)
        controls.handle(release)
        XCTAssertEqual(workspace.page(.left), .parkingLot, "an observed pause takes the other branch")
    }

    func testMacroAndDirectBindingShareOneNoteUntilReleasedOrCancelledUnderLock() throws {
        let timers = FakeTimers()
        let controls = RigControls(schedule: timers.schedule)
        let model = try model(controls: controls)
        let note = "midi.3.note.61"
        let direct = RigBinding(control: "left.button.2", scope: .device, match: "s8", midi: note)
        let trigger = RigBinding(control: "left.button.7", scope: .device, match: "s8", native: "macro:hold")
        let macro = RigMacro(id: "hold", steps: [.hold(note), .delay(1), .native("coach")])
        try model.shows.stage(bindings: [direct, trigger], macros: [macro], layout: nil)
        try model.shows.promote()
        var messages: [String] = []
        controls.output = { address, value in messages.append("\(address)=\(value)") }
        func button(_ slot: Int, _ edge: String) {
            controls.handle("S8_CONTROL display_button left \(slot) \(edge)")
        }

        button(2, "down")
        model.preflight.lock()
        button(7, "down")
        button(7, "down")
        button(2, "up")
        XCTAssertEqual(messages, ["\(note)=127"], "the macro still owns the same note")
        button(7, "up")
        XCTAssertEqual(messages, ["\(note)=127", "\(note)=0"])
        timers.advance(1.1)
        XCTAssertEqual(model.workspace.page(.left), .coach, "locking must not suspend a configured macro")

        model.workspace.show(.deck, on: .left)
        button(7, "down")
        button(2, "down")
        controls.cancel()
        button(2, "up")
        button(7, "up")
        timers.advance(2)
        XCTAssertEqual(messages, ["\(note)=127", "\(note)=0", "\(note)=127", "\(note)=0"])
        XCTAssertEqual(controls.runner.outcomes["hold"], .cancelled)
        XCTAssertEqual(model.workspace.page(.left), .deck, "cancelled steps must not change the performing page")
    }

    func testLockBlocksConfigurationButNotDeckControls() throws {
        let model = try model()
        model.preflight.lock()
        XCTAssertTrue(model.isLocked)
        XCTAssertTrue(model.shows.isLocked())

        model.setBrowseRoute(.left)
        XCTAssertEqual(model.workspace.browseRoute, .none)
        let document = RigLayoutDocument(name: "Locked out", layout: .standard)
        model.setLayoutDocument(document)
        XCTAssertNotEqual(model.workspace.layoutDocument.name, "Locked out")
        XCTAssertFalse(model.canChangeLayout)
        XCTAssertFalse(model.canStop)
        XCTAssertFalse(model.canRetryService)

        // Performance controls keep working.
        model.select(3, on: .left)
        XCTAssertEqual(model.workspace.pinnedDeck(.left), 3)
    }

    func testLockReadsLiveStateAfterUnlock() throws {
        let model = try model()
        model.preflight.lock()
        model.preflight.unlock()
        XCTAssertFalse(model.isLocked)
        model.setLayoutDocument(RigLayoutDocument(name: "Open", layout: .standard))
        XCTAssertEqual(model.workspace.layoutDocument.name, "Open")
    }
}
