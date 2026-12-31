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

    func testLegacyNextUpStillHighlightsItsSlotWithoutJoiningTheCycle() {
        let coach = render(.coach, playing)
        let audience = render(.audience, playing)
        let nextUp = render(.nextUp, playing)
        let column = Metrics.width - 12
        XCTAssertEqual(nextUp.pixel(column: column, row: 6), audience.pixel(column: column, row: 6))
        XCTAssertNotEqual(nextUp.pixel(column: column, row: 6), coach.pixel(column: column, row: 6))
        XCTAssertTrue(pixelsDiffer(nextUp, audience, in: CGRect(x: column - 50, y: 10, width: 50, height: 14)))
        XCTAssertEqual(RigPage.cycle, [.coach, .deck, .browser, .upNext, .requests, .parkingLot, .audience])
    }

    func testAudiencePageIgnoresDeckPartnerAndListData() {
        let list = RigList(source: "Private library", rows: [], selection: nil, message: "No suggestions")
        var page = input(.audience, playing, partner: partner, list: list)
        page.audience = audienceStatus()
        XCTAssertEqual(RigPageRenderer.render(page), RigPageRenderer.render(audienceInput()))
        XCTAssertNotEqual(RigPageRenderer.render(page), render(.audience, playing))
    }

    func testNarrowAudiencePageShowsStateAndSecondLineOfGuidance() {
        let layout = narrowAudienceLayout
        let notice = "Reconnect the extended display, then open Displays."
        let status = audienceStatus(guidance: notice + " Choose it.")
        let initial = RigPageRenderer.render(audienceInput(status, layout: layout))
        let variants = [
            audienceStatus(destination: "Mac Preview", guidance: status.guidance),
            audienceStatus(armed: false, guidance: status.guidance),
            audienceStatus(cut: false, guidance: status.guidance),
            audienceStatus(locked: false, guidance: status.guidance)
        ]
        for variant in variants {
            XCTAssertNotEqual(initial, RigPageRenderer.render(audienceInput(variant, layout: layout)))
        }
        let changedGuidance = audienceStatus(guidance: notice + " Select it.")
        let updated = RigPageRenderer.render(audienceInput(changedGuidance, layout: layout))
        XCTAssertTrue(pixelsDiffer(initial, updated, in: CGRect(x: 4, y: 74, width: 200, height: 10)))
        let background = initial.pixel(column: 204, row: 130)
        XCTAssertEqual(initial.pixel(column: 202, row: 132), background)
        let card = initial.pixel(column: 12, row: 121)
        XCTAssertTrue((114 ..< 121).contains { row in
            (92 ..< 116).contains { column in initial.pixel(column: column, row: row) != card }
        }, "The NI legend has its own position between the arm and cut buttons")
        XCTAssertTrue((123 ..< 131).contains { row in
            (147 ..< 180).contains { column in initial.pixel(column: column, row: row) != card }
        }, "The last transport legend fits on the bottom line")
    }

    func testNarrowAudienceShowsIndependentLayerStateAndPerEncoderCustomLegends() {
        let layout = narrowAudienceLayout
        func frame(_ status: RigAudienceStatus) -> Bitmap {
            RigPageRenderer.render(audienceInput(status, layout: layout))
        }
        let initial = frame(audienceStatus())
        let variants = [
            frame(audienceStatus(visual: .visible, overrides: [.visual])),
            frame(audienceStatus(countdown: .hidden, overrides: [.countdown])),
            frame(audienceStatus(nowPlaying: .off, overrides: [.nowPlaying]))
        ]
        for (index, variant) in variants.enumerated() {
            for (layer, row) in [84, 93, 103].enumerated() {
                let legend = CGRect(x: 12, y: row, width: 113, height: 9)
                let state = CGRect(x: 128, y: row, width: 68, height: 9)
                XCTAssertEqual(pixelsDiffer(initial, variant, in: legend), layer == index)
                XCTAssertEqual(pixelsDiffer(initial, variant, in: state), layer == index)
            }
        }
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
            ("deck-empty", input(.deck, DeckSnapshot(deck: 3))),
            ("audience-cut", audienceInput()),
            ("audience-blocked-narrow", audienceInput(
                audienceStatus(
                    armed: false, cut: false, visual: .off, nowPlaying: .off, guidance: "Unlock Performance Lock to arm"
                ),
                layout: narrowAudienceLayout
            )),
            ("audience-preview", audienceInput(audienceStatus(destination: "Mac Preview", cut: false, locked: false)))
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

    private var narrowAudienceLayout: RigPageLayout {
        RigPageLayout.standard.setting(.main, to: CGRect(x: 4, y: 36, width: 200, height: 96))
    }

    private func audienceStatus(
        destination: String = "Studio TV", armed: Bool = true, cut: Bool = true, locked: Bool = true,
        visual: RigAudienceStatus.LayerState = .hidden, countdown: RigAudienceStatus.LayerState = .off,
        nowPlaying: RigAudienceStatus.LayerState = .hidden, guidance: String = "Blackout active · press 3 to resume",
        overrides: RigAudienceStatus.Overrides = []
    ) -> RigAudienceStatus {
        RigAudienceStatus(
            destination: destination, armed: armed, cut: cut, locked: locked,
            visual: visual, countdown: countdown, nowPlaying: nowPlaying, guidance: guidance, overrides: overrides
        )
    }

    private func audienceInput(
        _ status: RigAudienceStatus? = nil, layout: RigPageLayout = .standard
    ) -> RigPageInput {
        var result = RigPageInput(page: .audience, deck: DeckSnapshot(deck: 3), layout: layout)
        result.audience = status ?? audienceStatus()
        return result
    }

    private func pixelsDiffer(_ lhs: Bitmap, _ rhs: Bitmap, in rect: CGRect) -> Bool {
        (Int(rect.minY) ..< Int(rect.maxY)).contains { row in
            (Int(rect.minX) ..< Int(rect.maxX)).contains { column in
                lhs.pixel(column: column, row: row) != rhs.pixel(column: column, row: row)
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
