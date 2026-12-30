import CoreGraphics
@testable import S8Views
import XCTest

final class RigPhraseChipTests: XCTestCase {
    func testProducerLockAndSignedOffsetTakePrecedence() {
        var input = RigPageInput(page: .coach, deck: deck(1), partner: deck(2, coach: coach(bpm: 130)))
        input.phraseLock = .locked
        let locked = RigPageContent.phraseChip(input)
        XCTAssertEqual(locked.text, "PHRASE LOCKED")
        XCTAssertEqual(locked.color.cgColor, Palette.key.cgColor)

        input.phraseLock = .offset(0.5)
        let ahead = RigPageContent.phraseChip(input)
        XCTAssertEqual(ahead.text, "PHRASE +0.5")
        XCTAssertEqual(ahead.color.cgColor, Palette.amber.cgColor)

        input.phraseLock = .offset(-0.5)
        XCTAssertEqual(RigPageContent.phraseChip(input).text, "PHRASE -0.5")
    }

    func testOnlyReportedCoachBPMCountsAndThresholdUsesLowerBPM() {
        assertReason("BPM gap > 0.5%", deck(1), deck(2, coach: coach(bpm: 130)))
        assertReason("No BPM for B", deck(1), deck(2, coach: coach(bpm: nil)))

        let low = deck(2, coach: coach(bpm: 100))
        assertReason("No fresh prediction", deck(1, coach: coach(bpm: 100.5)), low)
        assertReason("BPM gap > 0.5%", deck(1, coach: coach(bpm: 100.502)), low)
    }

    func testMissingReferenceDoesNotUseThePhysicalPartner() {
        var input = RigPageInput(page: .coach, deck: deck(1))
        input.physicalPartner = deck(2)
        let chip = RigPageContent.phraseChip(input)
        XCTAssertEqual(chip.text, "PHRASE · No reference")
        XCTAssertEqual(chip.color.cgColor, Palette.dim.cgColor)
    }

    func testDeckAvailabilityAndCoachEvidencePrecedePlayback() {
        let paused = deck(1, playing: false)
        assertReason("No data for B", paused, DeckSnapshot(deck: 2, notice: "Deck telemetry stale"))
        assertReason("Load B", paused, DeckSnapshot(deck: 2, notice: "No track loaded"))
        assertReason("No Coach data for B", paused, deck(2, coach: nil, playing: false))
        assertReason("Play both decks", paused, deck(2, playing: false))
        assertReason("Play B", deck(1), deck(2, playing: false, loopActive: true))
    }

    func testLoopEvidencePrecedesTempoAndBeatEvidenceRequiresBothFields() {
        let focus = deck(1)
        assertReason("Exit loop on B", focus, deck(2, coach: coach(bpm: nil), loopActive: true))
        assertReason("Loop state unknown on B", focus, deck(2, coach: coach(bpm: nil), loopActive: nil))
        assertReason("No beat data for B", focus, deck(2, coach: coach(beat: nil)))
        assertReason("No beat data for A", deck(1, coach: coach(bar: nil)), deck(2))
    }

    func testOnlyFocusNeedsSectionAndNextSection() {
        let reference = deck(2, coach: coach(section: nil, next: nil))
        assertReason("No fresh prediction", deck(1), reference)
        assertReason("No section for A", deck(1, coach: coach(section: nil, next: nil)), reference)
        assertReason("No next section for A", deck(1, coach: coach(next: nil)), reference)
    }

    func testClosedFadersAndInaudibilityDoNotPreventPhraseTiming() {
        let silent = DeckCoach(
            bpm: 140, bar: 16, beat: 4, section: "Intro", next: "Outro", lineFader: 0, audible: false
        )
        assertReason("No fresh prediction", deck(1, coach: silent), deck(2, coach: silent))
    }

    private func assertReason(
        _ reason: String, _ focus: DeckSnapshot, _ reference: DeckSnapshot,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        let input = RigPageInput(page: .coach, deck: focus, partner: reference)
        XCTAssertEqual(RigPageContent.phraseChip(input).text, "PHRASE · \(reason)", file: file, line: line)
    }

    private func deck(
        _ number: Int, coach: DeckCoach? = DeckCoach(bpm: 140, bar: 16, beat: 4, section: "Intro", next: "Outro"),
        playing: Bool = true, loopActive: Bool? = false
    ) -> DeckSnapshot {
        DeckSnapshot(
            deck: number, title: "Track \(number)", bpm: "140", playing: playing, loopActive: loopActive, coach: coach
        )
    }

    private func coach(
        bpm: Double? = 140, bar: Int? = 16, beat: Int? = 4, section: String? = "Intro", next: String? = "Outro"
    ) -> DeckCoach {
        DeckCoach(bpm: bpm, bar: bar, beat: beat, section: section, next: next)
    }
}
