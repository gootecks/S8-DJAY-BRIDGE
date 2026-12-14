@testable import DJRig
import S8Views
import XCTest

final class PerformanceEvidenceTests: XCTestCase {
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
    private func model() throws -> RigModel {
        let name = "PerformanceLockTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        addTeardownBlock {
            UserDefaults.standard.removePersistentDomain(forName: name)
            try? FileManager.default.removeItem(at: directory)
        }
        let shows = RigShows(store: ShowArchiveStore(directory: directory))
        return RigModel(defaults: defaults, shows: shows)
    }

    func testLearnEditPromoteAndReimportKeepOneOutputAndOneRelease() throws {
        let model = try model()
        let editor = AssignmentModel(
            controls: model.controls, shows: model.shows, preflight: model.preflight, workspace: model.workspace
        )
        let down = "S8_CONTROL display_button left 6 down"
        let release = "S8_CONTROL display_button left 6 up"
        var messages: [String] = []
        model.controls.output = { address, value in messages.append("\(address):\(value > 0 ? "on" : "off")") }
        editor.learn()
        model.controls.handle(down)
        model.controls.handle(release)
        XCTAssertEqual(editor.draft?.control, "left.button.6")
        editor.setScope(.device)
        editor.draft?.match = "s8"
        editor.draft?.midi = "midi.2.note.60"
        editor.saveDraft()
        editor.stage()
        XCTAssertTrue(editor.staged, editor.message ?? "")
        model.controls.handle(down)
        model.controls.handle(release)
        XCTAssertTrue(messages.isEmpty)
        try model.shows.promote()
        let package = try model.shows.packageData(of: model.shows.active)
        model.controls.handle(down)
        _ = try model.shows.importPackage(data: package)
        try model.shows.promote()
        model.controls.handle(release)
        model.controls.handle(down)
        model.controls.handle(release)
        let cycle = ["midi.2.note.60:on", "midi.2.note.60:off"]
        XCTAssertEqual(messages, cycle + cycle)
    }

    func testLockBlocksConfigurationButNotDeckControls() throws {
        let model = try model()
        model.poll()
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
