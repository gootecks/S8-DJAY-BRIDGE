@testable import DJRig
import S8Views
import XCTest

extension PerformanceFaultTests {
    func testLearnCannotArmAcrossReplay() async throws {
        let rig = try makeRig()
        let model = rig.model
        await ready(rig) { model.launch() }
        XCTAssertTrue(try model.beginReplay(PracticeFixture.load()))
        model.controls.beginLearn { _ in XCTFail("Learn captured a control across replay") }
        XCTAssertFalse(model.controls.learning)
        model.endReplay()
        model.controls.handleMIDI("midi.1.note.64", value: 127, role: .daw)
        model.controls.handleMIDI("midi.1.note.64", value: 0, role: .daw)
    }

    func testReplayIsolatesWritesAndReturnsToLatestLiveSnapshot() async throws {
        let rig = try makeRig()
        let model = rig.model
        let document = try PracticeFixture.load()
        rig.feed.readout = PracticeFixture.live(83)
        await ready(rig) { model.launch() }
        let binding = RigBinding(control: "midi.1.note.64", scope: .device, match: "*", midi: "midi.2.note.60")
        model.controls.active = { RigControlsConfig(bindings: [binding]) }
        var tags = 0
        model.controls.requestMixTag = { tags += 1 }
        model.controls.handleMIDI("midi.1.note.64", value: 127, role: .daw)
        XCTAssertFalse(model.beginReplay(document), "Never swallow a held note's release")
        model.controls.handleMIDI("midi.1.note.64", value: 0, role: .daw)
        let sent = rig.midi.backend.sent
        XCTAssertEqual(sent, [[0x91, 60, 127], [0x81, 60, 0]])

        let before = model.panels.livePair
        XCTAssertEqual(before.left.title, "Live track")
        XCTAssertTrue(model.beginReplay(document))
        let replay = try XCTUnwrap(model.replay)
        replay.changeSpeed(.fast)
        replay.seek(to: 1)
        XCTAssertEqual(replay.preview(on: .left).deck.title, "Glass Horizon")
        XCTAssertEqual(model.panels.livePair, before)
        model.controls.handleMIDI("midi.1.note.64", value: 127, role: .daw)
        model.hardware.onControl?("S8_RIG mix_tag")
        model.hardware.onControl?("S8_CONTROL display_button left 6 down")
        model.startConfirmed()
        rig.feed.readout = provider(state: .receiving, age: nil)
        model.poll()
        model.refreshTitlesConfirmed()
        XCTAssertNil(model.titleRefresh)
        XCTAssertFalse(model.canStart)
        XCTAssertEqual(model.workspace.page(.left), .deck)
        XCTAssertTrue(rig.hardware.driver.layouts.isEmpty)
        XCTAssertTrue(rig.hardware.driver.frames.isEmpty)
        XCTAssertTrue(rig.hardware.driver.loads.isEmpty)
        XCTAssertEqual(rig.midi.backend.sent, sent)
        XCTAssertEqual(tags, 0)

        rig.feed.readout = PracticeFixture.live(84)
        model.poll()
        model.endReplay()
        XCTAssertNil(model.replay)
        XCTAssertEqual(model.panels.livePair.left, rig.feed.readout.decks[1])
        model.controls.handleMIDI("midi.1.note.64", value: 127, role: .daw)
        model.controls.handleMIDI("midi.1.note.64", value: 0, role: .daw)
        XCTAssertEqual(rig.midi.backend.sent, sent + sent)
        model.hardware.onControl?("S8_RIG mix_tag")
        XCTAssertEqual(tags, 1)
        await ready(rig) { model.startConfirmed() }
        XCTAssertFalse(model.beginReplay(document), "A running bridge must stay live")
    }
}
