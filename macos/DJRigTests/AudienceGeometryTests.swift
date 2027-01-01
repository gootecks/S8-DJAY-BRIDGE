import CoreGraphics
@testable import DJRig
import XCTest

final class AudienceGeometryTests: XCTestCase {
    private let preview = AudienceGeometry(size: CGSize(width: 640, height: 360))

    func testFixedKeepsCenteredABBelowCDWithStableSoloSlots() throws {
        let layers = allDecks()
        let frames = placements(.fixed, layers)
        XCTAssertEqual(frames.count, 4)
        let deckA = try XCTUnwrap(frames.first { $0.id == 1 }?.frame)
        let deckB = try XCTUnwrap(frames.first { $0.id == 2 }?.frame)
        let deckC = try XCTUnwrap(frames.first { $0.id == 3 }?.frame)
        let deckD = try XCTUnwrap(frames.first { $0.id == 4 }?.frame)
        let safe = preview.titleSafeFrame
        XCTAssertLessThan(deckA.maxX, deckB.minX)
        XCTAssertLessThan(deckC.maxX, deckD.minX)
        XCTAssertEqual(deckA.union(deckB).midX, safe.midX, accuracy: 0.001)
        XCTAssertEqual(deckA.midY, deckB.midY, accuracy: 0.001)
        XCTAssertEqual(deckA.size, deckB.size)
        XCTAssertEqual(deckA.width / safe.width, 0.37, accuracy: 0.01)
        XCTAssertEqual(deckA.height / safe.height, 0.17, accuracy: 0.01)
        XCTAssertEqual(deckA.maxY / safe.height, safe.maxY / safe.height, accuracy: 0.01)
        XCTAssertLessThan(max(deckC.maxY, deckD.maxY), deckA.minY)
        for placement in frames {
            let solo = try XCTUnwrap(placements(.fixed, layers.filter { $0.deck == placement.id }).first)
            XCTAssertEqual(solo.frame, placement.frame)
        }
    }

    func testSplitCreatesWiderStableColumnsWithCDAboveAB() throws {
        let layers = allDecks()
        let split = placements(.split, layers)
        XCTAssertEqual(split.count, 4)
        let deckA = try XCTUnwrap(split.first { $0.id == 1 }?.frame)
        let deckB = try XCTUnwrap(split.first { $0.id == 2 }?.frame)
        let deckC = try XCTUnwrap(split.first { $0.id == 3 }?.frame)
        let deckD = try XCTUnwrap(split.first { $0.id == 4 }?.frame)
        XCTAssertEqual(deckA.width, deckB.width)
        XCTAssertEqual(deckA.midY, deckB.midY)
        XCTAssertEqual(deckC.midY, deckD.midY)
        XCTAssertEqual(deckA.midX, deckC.midX, accuracy: 0.001)
        XCTAssertEqual(deckB.midX, deckD.midX, accuracy: 0.001)
        XCTAssertEqual(deckA.union(deckB).midX, preview.titleSafeFrame.midX, accuracy: 0.001)
        XCTAssertLessThan(deckA.maxX, deckB.minX)
        XCTAssertLessThan(max(deckC.maxY, deckD.maxY), deckA.minY)

        let fixedLeft = try XCTUnwrap(placements(.fixed, layers).first { $0.id == 1 }?.frame)
        XCTAssertLessThan(deckA.midX, fixedLeft.midX)
        XCTAssertGreaterThan(deckA.width, fixedLeft.width)
        let reversed = Array(allDecks(weights: [1: 0.1, 2: 0.9, 3: 0.7, 4: 0.4]).reversed())
        let reordered = placements(.split, reversed)
        for solo in reversed {
            let original = try XCTUnwrap(split.first { $0.track.deck == solo.deck })
            let only = try XCTUnwrap(placements(.split, [solo]).first)
            let blend = try XCTUnwrap(reordered.first { $0.track.deck == solo.deck })
            XCTAssertEqual(only.frame, original.frame)
            XCTAssertEqual(blend.frame, original.frame)
        }
    }

    func testOnlyTheAdjustedFollowCardMovesAndResizesContinuouslyWhileAllFourAreVisible() throws {
        let initial = placements(.follow, allDecks(levels: [4: 0.2]))
        let smallStep = placements(.follow, allDecks(levels: [4: 0.21]))
        let open = placements(.follow, allDecks(levels: [4: 0.8]))
        XCTAssertEqual(initial.count, 4)
        let upperRight = try XCTUnwrap(initial.first { $0.id == 4 })
        let stepped = try XCTUnwrap(smallStep.first { $0.id == 4 })
        let opened = try XCTUnwrap(open.first { $0.id == 4 })
        XCTAssertGreaterThan(stepped.frame.width, upperRight.frame.width)
        XCTAssertGreaterThan(opened.frame.width, stepped.frame.width)
        XCTAssertGreaterThan(opened.frame.height, stepped.frame.height)
        XCTAssertGreaterThan(stepped.frame.midY, upperRight.frame.midY)
        XCTAssertLessThan(opened.frame.midX, stepped.frame.midX)
        let step = stepped.frame.width - upperRight.frame.width
        XCTAssertEqual((opened.frame.width - upperRight.frame.width) / 60, step, accuracy: 0.001)
        XCTAssertEqual(initial.dropLast().map(\.frame), open.dropLast().map(\.frame))

        let mixed = placements(.follow, allDecks(levels: [4: 0.8], weights: [4: 0.05]))
        XCTAssertEqual(mixed.map(\.frame), open.map(\.frame))
        XCTAssertEqual(mixed.last?.track.opacity, 0.05)
        let solo = placements(.follow, allDecks(levels: [4: 0.8]).filter { $0.deck == 4 })
        XCTAssertEqual(solo.map(\.frame), [opened.frame])
    }

    func testDominantShowsOnlyTheSelectedLayerAndNeverPromotesACompanion() throws {
        let selected = PublicTrack(title: "", artist: "Public artist", weight: 0.24, deck: 3)
        let stronger = PublicTrack(title: "Other authorized track", artist: "", weight: 1, deck: 1)
        let dominant = placements(.dominant, [selected, stronger])
        XCTAssertEqual(dominant.count, 1)
        let winner = try XCTUnwrap(dominant.first)
        XCTAssertEqual(winner.track.artist, selected.artist)
        XCTAssertEqual(winner.track.opacity, selected.opacity)
        let safe = preview.titleSafeFrame
        XCTAssertEqual(winner.frame.midX, safe.midX, accuracy: 0.001)
        XCTAssertGreaterThan(winner.frame.midY, safe.midY)
        XCTAssertEqual(winner.frame.width / safe.width, 0.52, accuracy: 0.02)
        let withdrawn = PublicTrack(title: selected.title, artist: selected.artist, weight: 0, deck: selected.deck)
        XCTAssertTrue(placements(.dominant, [withdrawn, stronger]).isEmpty)
    }

    func test4KPreservesTheSameRelativeFramesAsThePreview() {
        let large = AudienceGeometry(size: CGSize(width: 3840, height: 2160))
        let mix = allDecks(levels: [1: 0.23, 2: 0.54, 3: 0.71, 4: 0.95])
        for layout in AudienceLayout.allCases {
            let smallFrames = placements(layout, mix).map(\.frame)
            let largeFrames = placements(layout, mix, geometry: large).map(\.frame)
            XCTAssertEqual(smallFrames.count, largeFrames.count)
            for (small, full) in zip(smallFrames, largeFrames) {
                XCTAssertEqual(small.minX, full.minX / 6, accuracy: 0.001)
                XCTAssertEqual(small.minY, full.minY / 6, accuracy: 0.001)
                XCTAssertEqual(small.width, full.width / 6, accuracy: 0.001)
                XCTAssertEqual(small.height, full.height / 6, accuracy: 0.001)
            }
        }
    }

    func testEmptyAndWithdrawnLayersHaveNoFootprint() {
        let empty = PublicTrack(title: "", artist: "", weight: 1, deck: 1)
        let muted = PublicTrack(title: "Not on air", artist: "", weight: 0, deck: 2)
        let artistOnly = PublicTrack(title: "", artist: "Public artist", weight: 1, deck: 4)
        for layout in AudienceLayout.allCases {
            XCTAssertTrue(placements(layout, []).isEmpty)
            XCTAssertTrue(placements(layout, [empty, muted]).isEmpty)
            XCTAssertTrue(placements(layout, [artistOnly], geometry: AudienceGeometry(size: .zero)).isEmpty)
            XCTAssertEqual(placements(layout, [artistOnly]).map(\.track.artist), [artistOnly.artist])
        }
        XCTAssertEqual(placements(.split, [empty, muted, artistOnly]).map(\.id), [4])
    }

    func testFollowKeepsCardsInTheirOwnSlotsAtBothFaderExtremes() throws {
        for level in [0.0, 1.0] {
            let levels = [1: level, 2: level, 3: level, 4: level]
            let frames = placements(.follow, allDecks(levels: levels))
            XCTAssertEqual(frames.count, 4)
            for placement in frames {
                if placement.id.isMultiple(of: 2) {
                    XCTAssertGreaterThan(placement.frame.minX, preview.titleSafeFrame.midX)
                } else {
                    XCTAssertLessThan(placement.frame.maxX, preview.titleSafeFrame.midX)
                }
            }
            let bottomOfCD = try XCTUnwrap(frames.filter { $0.id > 2 }.map(\.frame.maxY).max())
            let topOfAB = try XCTUnwrap(frames.filter { $0.id <= 2 }.map(\.frame.minY).min())
            XCTAssertLessThan(bottomOfCD, topOfAB)
        }
    }

    func testAllLayoutsStayInTheVideoLowerThirdWithoutOverlapsOrCountdownDisplacement() throws {
        let mix = try XCTUnwrap(mixedTrack(allDecks(levels: [1: 1, 2: 1, 3: 1, 4: 1])))
        let displays: [(CGSize, CGRect)] = [
            (CGSize(width: 640, height: 360), CGRect(x: 0, y: 0, width: 640, height: 360)),
            (CGSize(width: 640, height: 1000), CGRect(x: 0, y: 320, width: 640, height: 360)),
            (CGSize(width: 2560, height: 1080), CGRect(x: 320, y: 0, width: 1920, height: 1080))
        ]
        for (size, video) in displays {
            let geometry = AudienceGeometry(size: size)
            let lowerThirdTop = video.minY + video.height * 2 / 3
            for layout in AudienceLayout.allCases {
                let withoutClock = AudienceComposition(visual: true, track: mix, layout: layout)
                let overBlack = AudienceComposition(visual: false, track: mix, layout: layout, countdown: 60)
                let overVisual = AudienceComposition(visual: true, track: mix, layout: layout, countdown: 59)
                let cards = geometry.placements(for: withoutClock)
                let clock = try XCTUnwrap(geometry.clockFrame(for: overBlack, alongsideDecks: !cards.isEmpty))
                XCTAssertEqual(cards.count, layout == .dominant ? 1 : 4)
                XCTAssertEqual(geometry.placements(for: overBlack).map(\.frame), cards.map(\.frame))
                XCTAssertEqual(geometry.placements(for: overVisual).map(\.frame), cards.map(\.frame))
                XCTAssertEqual(geometry.clockFrame(for: overVisual, alongsideDecks: true), clock)
                XCTAssertTrue(geometry.titleSafeFrame.contains(clock))
                for (index, card) in cards.enumerated() {
                    XCTAssertGreaterThan(card.frame.minY, clock.maxY)
                    XCTAssertGreaterThanOrEqual(card.frame.minY, lowerThirdTop - 0.001)
                    XCTAssertTrue(geometry.titleSafeFrame.contains(card.frame))
                    XCTAssertFalse(cards.dropFirst(index + 1).contains { $0.frame.intersects(card.frame) })
                }
            }
        }
    }

    func testClockExpandsToCenterWhenTheOnlyDeckIsWithdrawn() throws {
        let track = PublicTrack(title: "Public track", artist: "", deck: 1)
        let blend = AudienceComposition(visual: true, track: track, layout: .fixed, countdown: 7)
        let band = try XCTUnwrap(preview.clockFrame(for: blend, alongsideDecks: true))
        let withdrawn = AudienceComposition(visual: true, track: nil, layout: .fixed, countdown: 6)
        let cards = preview.placements(for: withdrawn)
        let centered = try XCTUnwrap(preview.clockFrame(for: withdrawn, alongsideDecks: !cards.isEmpty))
        XCTAssertTrue(cards.isEmpty)
        XCTAssertGreaterThan(centered.height, band.height)
        XCTAssertEqual(centered.midX, preview.titleSafeFrame.midX, accuracy: 0.001)
        XCTAssertEqual(centered.midY, preview.titleSafeFrame.midY, accuracy: 0.001)
    }

    func testCelebrationOwnsTheClockAreaAndDecksReturnToNormalAfterward() throws {
        let mix = try XCTUnwrap(mixedTrack(allDecks()))
        for layout in AudienceLayout.allCases {
            let celebration = AudienceComposition(visual: true, track: mix, layout: layout, celebrating: true)
            XCTAssertTrue(preview.placements(for: celebration).isEmpty)
            XCTAssertEqual(preview.clockFrame(for: celebration, alongsideDecks: false), preview.titleSafeFrame)
            let finished = AudienceComposition(visual: true, track: mix, layout: layout)
            XCTAssertNil(preview.clockFrame(for: finished, alongsideDecks: true))
            XCTAssertEqual(preview.placements(for: finished).count, layout == .dominant ? 1 : 4)
        }
    }

    private func allDecks(levels: [Int: Double] = [:], weights: [Int: Double] = [:]) -> [PublicTrack] {
        (1 ... 4).map { deck in
            PublicTrack(
                title: "Fixture \(deck)", artist: "Public artist",
                weight: weights[deck] ?? 0.8, deck: deck, lineFader: levels[deck] ?? 0.5
            )
        }
    }

    private func placements(
        _ layout: AudienceLayout, _ layers: [PublicTrack], geometry: AudienceGeometry? = nil
    ) -> [AudienceGeometry.Placement] {
        let composition = AudienceComposition(visual: true, track: mixedTrack(layers), layout: layout)
        return (geometry ?? preview).placements(for: composition)
    }

    private func mixedTrack(_ layers: [PublicTrack]) -> PublicTrack? {
        var first = layers.first
        first?.companions = Array(layers.dropFirst())
        return first
    }
}
