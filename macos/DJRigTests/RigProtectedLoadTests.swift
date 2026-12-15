@testable import DJRig
import S8Views
import XCTest

@MainActor
final class RigProtectedLoadTests: XCTestCase {
    func testSameLabelDifferentOccurrenceCannotInheritSubmittedRevision() throws {
        var load = RigProtectedLoad()
        let edit23 = try selection(row: "edit-23")
        let edit37 = try selection(row: "edit-37")
        load.submit(edit23)
        XCTAssertNil(load.selectionRefusal(for: edit23))
        XCTAssertEqual(load.selectionRefusal(for: edit37), .changed)
        XCTAssertEqual(try load.selectionRefusal(for: selection(row: "edit-23", deck: 4)), .changed)
        XCTAssertEqual(try load.selectionRefusal(for: selection(row: "edit-23", source: .playlist("crate"))), .changed)
    }

    func testRestoringIdenticalSelectionCannotRestoreOldSubmission() throws {
        var load = RigProtectedLoad()
        let selected = try selection(row: "one")
        load.submit(selected)
        load.invalidate()
        XCTAssertEqual(load.selectionRefusal(for: selected), .changed)
        load.submit(selected)
        XCTAssertNil(load.selectionRefusal(for: selected))
        load.forgetSubmission()
        XCTAssertEqual(load.selectionRefusal(for: selected), .noSelection)
    }

    func testSameOccurrenceCannotInheritADifferentLocalRecording() throws {
        var load = RigProtectedLoad()
        let selected = try selection(row: "same-row")
        let first = BrowserTrack(id: "recording-1", title: "Song",
                                 localRecording: URL(fileURLWithPath: "/tmp/one.wav"))
        let moved = BrowserTrack(id: "recording-1", title: "Song",
                                 localRecording: URL(fileURLWithPath: "/tmp/two.wav"))
        let reused = BrowserTrack(id: "recording-2", title: "Song", localRecording: first.localRecording)
        load.submit(selected, track: first)
        XCTAssertEqual(load.selectionRefusal(for: selected, track: moved), .changed)
        XCTAssertEqual(load.selectionRefusal(for: selected, track: reused), .changed)
        XCTAssertEqual(load.selectionRefusal(for: selected), .changed)
    }

    private func selection(
        row: String, deck: Int = 2, source: BrowserSource = .library
    ) throws -> RigProtectedLoad.Selection {
        let list = RigList(source: "Local", rows: [RigListRow(id: row, title: "Same song", subtitle: "Artist")],
                           selection: 0, message: nil)
        return try XCTUnwrap(RigProtectedLoad.Selection(page: .browser, source: source, list: list, deck: deck))
    }
}
