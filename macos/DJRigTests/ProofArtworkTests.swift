#if DEBUG
    import AppKit
    @testable import DJRig
    import XCTest

    final class ProofArtworkTests: XCTestCase {
        private let file = URL(fileURLWithPath: "/tmp/recording.m4a")

        func testOnlyTheEnteredDragGenerationCanBeReturned() {
            var evidence = ProofArtworkEvidence()
            evidence.arm(at: 8)
            XCTAssertNil(evidence.entry(at: 9)) // A changed board without a receiver entry proves nothing.

            XCTAssertTrue(evidence.beginEntry(allowed: true))
            XCTAssertFalse(evidence.canDecode(board: .drag, generation: 8))
            XCTAssertFalse(evidence.canDecode(board: .general, generation: 9))
            XCTAssertTrue(evidence.canDecode(board: .drag, generation: 9))
            evidence.completeEntry(sequence: 22, generation: 9, finalGeneration: 9, fileURL: file.absoluteString)

            XCTAssertEqual(
                evidence.entry(at: 9),
                ProofArtworkEvidence.Entry(fileURL: file, sequence: 22, generation: 9)
            )
            XCTAssertNil(evidence.entry(at: 10))
        }

        func testRejectsStaleOrMutatingEvidenceDuringDecode() {
            for (generation, finalGeneration) in [(8, 8), (9, 10)] {
                var evidence = ProofArtworkEvidence()
                evidence.arm(at: 8)
                XCTAssertTrue(evidence.beginEntry(allowed: true))
                evidence.completeEntry(
                    sequence: 22, generation: generation, finalGeneration: finalGeneration, fileURL: file.absoluteString
                )
                XCTAssertNil(evidence.entry(at: finalGeneration))
            }
        }

        func testSecondEntryDuringLazyDecodeCannotBeOverwrittenByFirstEntry() {
            var evidence = ProofArtworkEvidence()
            evidence.arm(at: 8)
            XCTAssertTrue(evidence.beginEntry(allowed: true))
            XCTAssertFalse(evidence.beginEntry(allowed: true))
            evidence.completeEntry(sequence: 22, generation: 9, finalGeneration: 9, fileURL: file.absoluteString)
            XCTAssertNil(evidence.entry(at: 9))
        }

        func testRejectsPrematureOrLateEntryEvenWithFreshGeneration() {
            var early = ProofArtworkEvidence()
            XCTAssertFalse(early.beginEntry(allowed: false))
            early.arm(at: 8)
            XCTAssertFalse(early.beginEntry(allowed: true))
            XCTAssertNil(early.entry(at: 9))

            var late = ProofArtworkEvidence()
            late.arm(at: 8)
            XCTAssertTrue(late.beginEntry(allowed: true))
            late.completeEntry(sequence: 22, generation: 9, finalGeneration: 9, fileURL: file.absoluteString)
            XCTAssertFalse(late.beginEntry(allowed: false))
            XCTAssertNil(late.entry(at: 9))
        }

        func testRejectsMissingOrNonlocalFileURL() {
            let wrongURLs: [String?] = [nil, "/tmp/recording.m4a", "https://example.test/recording.m4a",
                                        "file://remote.test/tmp/recording.m4a", "file:relative.m4a"]
            for url in wrongURLs {
                var evidence = ProofArtworkEvidence()
                evidence.arm(at: 8)
                XCTAssertTrue(evidence.beginEntry(allowed: true))
                evidence.completeEntry(sequence: 22, generation: 9, finalGeneration: 9, fileURL: url)
                XCTAssertNil(evidence.entry(at: 9), "unexpected URL: \(url ?? "nil")")
            }
        }

        @MainActor
        func testRejectsMultipleItemsAndGenericURLRepresentations() {
            let explicit = NSPasteboardItem()
            explicit.setString(file.absoluteString, forType: .fileURL)
            let generic = NSPasteboardItem()
            generic.setString(file.absoluteString, forType: .URL)

            XCTAssertNil(ProofArtworkEvidence.singleFileURL(in: nil))
            XCTAssertNil(ProofArtworkEvidence.singleFileURL(in: [generic]))
            XCTAssertNil(ProofArtworkEvidence.singleFileURL(in: [explicit, explicit]))
            XCTAssertNil(ProofArtworkEvidence.singleFileURL(in: [explicit, generic]))
            XCTAssertEqual(ProofArtworkEvidence.singleFileURL(in: [explicit]), file.absoluteString)
        }
    }
#endif
