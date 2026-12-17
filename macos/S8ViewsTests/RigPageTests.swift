@testable import S8Views
import XCTest

final class RigPageTests: XCTestCase {
    private let playing = DeckSnapshot(
        deck: 1, title: "Midnight Drive", artist: "The Night Shift", bpm: "124.0", key: "8A", elapsed: 90,
        remaining: 150, duration: 240, playing: true
    )
    private let partner = DeckSnapshot(
        deck: 2, title: "Afterglow", artist: "Low Tide", bpm: "126", key: "9A", elapsed: 10, duration: 200
    )

    func testEvidenceUsesOnlyFactsPresentOnBothDecks() {
        let missing = ["Pair evidence needs track data on both decks"]
        XCTAssertEqual(RigPageContent.evidence(playing, nil), missing)
        XCTAssertEqual(RigPageContent.evidence(playing, DeckSnapshot(deck: 2)), missing)
        XCTAssertEqual(RigPageContent.evidence(playing, partner), ["BPM gap 2.0", "Key 8A → 9A: +1"])
        let onlyTempo = DeckSnapshot(deck: 2, bpm: "124 BPM", key: "A minor")
        XCTAssertEqual(RigPageContent.evidence(playing, onlyTempo), ["BPM gap 0.0"])
        let onlyKey = DeckSnapshot(deck: 2, bpm: "126?", key: "8A")
        XCTAssertEqual(RigPageContent.evidence(playing, onlyKey), ["Key 8A → 8A: SAME"])
    }

    func testCamelotEvidenceWrapsInBothDirectionsAndDoesNotImplyAnAudibleClash() {
        let upper = DeckSnapshot(deck: 1, key: "12A")
        let lower = DeckSnapshot(deck: 2, key: "1A")
        let relative = DeckSnapshot(deck: 2, key: "12B")
        let outsideSteps = DeckSnapshot(deck: 2, key: "11B")
        XCTAssertEqual(RigPageContent.evidence(upper, lower), ["Key 12A → 1A: +1"])
        XCTAssertEqual(RigPageContent.evidence(lower, upper), ["Key 1A → 12A: −1"])
        XCTAssertEqual(RigPageContent.evidence(upper, relative), ["Key 12A → 12B: RELATIVE"])
        XCTAssertEqual(RigPageContent.evidence(upper, outsideSteps), ["Key 12A → 11B: NO SIMPLE STEP"])
        let malformed = DeckSnapshot(deck: 2, bpm: "0", key: "01A")
        XCTAssertEqual(
            RigPageContent.evidence(upper, malformed),
            ["Pair evidence needs BPM or Camelot keys on both decks"]
        )
    }

    func testDeckWithoutMetadataStaysLoadedWhenOtherFactsExist() {
        XCTAssertFalse(RigPageContent.isLoaded(DeckSnapshot(deck: 3)))
        XCTAssertTrue(RigPageContent.isLoaded(DeckSnapshot(deck: 3, bpm: "120")))
        XCTAssertTrue(RigPageContent.isLoaded(DeckSnapshot(deck: 3, duration: 200)))
        let loaded = render(.deck, DeckSnapshot(deck: 3, elapsed: 5, duration: 100))
        let empty = render(.deck, DeckSnapshot(deck: 3))
        XCTAssertNotEqual(loaded, empty)
    }

    func testProgressReflectsRealPositionOnly() {
        let early = render(.deck, DeckSnapshot(deck: 1, title: "T", elapsed: 10, duration: 100))
        let late = render(.deck, DeckSnapshot(deck: 1, title: "T", elapsed: 90, duration: 100))
        let unknown = render(.deck, DeckSnapshot(deck: 1, title: "T"))
        XCTAssertNotEqual(early, late)
        XCTAssertNotEqual(early, unknown)
        XCTAssertNotEqual(late, unknown)
    }

    func testPageStripHighlightsCurrentPageAndFooterShowsPartner() {
        XCTAssertEqual(Set(RigPage.allCases.map(\.title)).count, RigPage.allCases.count)
        XCTAssertNotEqual(render(.deck, playing), render(.coach, playing))
        XCTAssertNotEqual(render(.deck, playing), render(.deck, playing, partner: partner))
    }

    func testListWindowKeepsSelectionVisible() {
        XCTAssertEqual(RigPageContent.firstVisible(count: 10, visible: 4, selected: nil), 0)
        XCTAssertEqual(RigPageContent.firstVisible(count: 10, visible: 4, selected: 2), 0)
        XCTAssertEqual(RigPageContent.firstVisible(count: 10, visible: 4, selected: 6), 3)
        XCTAssertEqual(RigPageContent.firstVisible(count: 5, visible: 4, selected: 4), 1)
    }

    func testListRendersRowsMessageAndSelection() {
        let rows = [
            RigListRow(id: "a", title: "Alpha", subtitle: "One"), RigListRow(id: "b", title: "Beta", subtitle: "")
        ]
        func list(_ rows: [RigListRow], _ selection: Int?, _ message: String?) -> RigList {
            RigList(source: "Local", rows: rows, selection: selection, message: message)
        }
        let frames = [
            render(.browser, playing, list: list(rows, 0, nil)),
            render(.browser, playing, list: list(rows, 1, nil)),
            render(.browser, playing, list: list(rows, 1, "Browse only")),
            render(.browser, playing, list: list([], nil, "Offline")),
            render(.browser, playing, list: nil)
        ]
        XCTAssertEqual(Set(frames.map(\.rgba)).count, frames.count)
    }

    func testLongListNoticeRendersRecoveryBeyondFirstLine() {
        let rows = [RigListRow(id: "a", title: "Alpha", subtitle: "One")]
        let warning = "Deck D: djay's library is expanded and hides the decks. " +
            "Press Enter (or the collapse button) in djay"
        let retry = RigList(source: "Local", rows: rows, selection: 0, message: warning + ", then load again.")
        let wait = RigList(source: "Local", rows: rows, selection: 0, message: warning + " and wait.")
        XCTAssertNotEqual(render(.browser, playing, list: retry), render(.browser, playing, list: wait))
    }

    /// Production literal frames; set `RIG_PAGE_PNG_DIR` to also write the decoded frames as PNGs.
    func testLiteralFrameDecodeEvidence() throws {
        let rows = (1 ... 6).map { RigListRow(id: "\($0)", title: "Track \($0)", subtitle: "Artist \($0)") }
        let list = RigList(source: "Local library", rows: rows, selection: 2, message: "Browse only")
        let variants: [(String, RigPageInput)] = [
            ("deck", input(.deck, playing)),
            ("deck-partner", input(.deck, playing, partner: partner)),
            ("coach", input(.coach, playing, partner: partner)),
            ("browser", input(.browser, playing, partner: partner, list: list)),
            ("deck-empty", input(.deck, DeckSnapshot(deck: 3)))
        ]
        let directory = ProcessInfo.processInfo.environment["RIG_PAGE_PNG_DIR"].map { URL(fileURLWithPath: $0) }
        if let directory {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        for (name, variant) in variants {
            let bitmap = RigPageRenderer.render(variant)
            let frame = try XCTUnwrap(S8Frame.make(screen: .left, bitmap: bitmap), name)
            let decoded = try XCTUnwrap(S8Frame.decodeLiteral(frame), name)
            XCTAssertEqual(decoded.width, Metrics.width)
            XCTAssertEqual(decoded.height, Metrics.height)
            XCTAssertEqual(decoded.rgba.count, bitmap.rgba.count, name)
            let worst = zip(decoded.rgba, bitmap.rgba).map { abs(Int($0) - Int($1)) }.max() ?? 255
            XCTAssertLessThanOrEqual(worst, 8, name)
            if let directory {
                XCTAssertTrue(decoded.writePNG(to: directory.appendingPathComponent("rig-page-\(name).png")), name)
            }
        }
    }

    private func input(
        _ page: RigPage, _ deck: DeckSnapshot, partner: DeckSnapshot? = nil, list: RigList? = nil
    ) -> RigPageInput {
        RigPageInput(page: page, deck: deck, partner: partner, list: list)
    }

    private func render(
        _ page: RigPage, _ deck: DeckSnapshot, partner: DeckSnapshot? = nil, list: RigList? = nil
    ) -> Bitmap {
        RigPageRenderer.render(input(page, deck, partner: partner, list: list))
    }
}
