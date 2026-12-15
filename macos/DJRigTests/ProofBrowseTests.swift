#if DEBUG
    import AVFoundation
    @testable import DJRig
    import S8Views
    import XCTest

    @MainActor
    final class ProofBrowseTests: XCTestCase {
        func testDetentsAndOnePressUseThePhysicalOccurrenceNotTheDuplicateTitle() async throws {
            let fixture = try AudioFolder()
            defer { fixture.remove() }
            let session = try await ProofBrowseSession.prepare(folder: fixture.folder)
            defer { session.close() }

            let first = try session.current()
            XCTAssertEqual(first.file.url, fixture.first)
            let list = try XCTUnwrap(session.display.input.list)
            XCTAssertEqual(list.rows.map(\.subtitle), ["0:01", "0:01"], "Duration comes from the audio media")
            XCTAssertEqual(session.display.input.deck.deck, 2)

            XCTAssertNil(try session.handle("S8_RIG browse right 99"))
            let second = try session.current()
            XCTAssertEqual(second.file.url, fixture.second)
            XCTAssertEqual(second.title, first.title)
            XCTAssertEqual(second.file.digest, first.file.digest)
            XCTAssertNotEqual(second.file.inode, first.file.inode)
            XCTAssertNotEqual(second.occurrence, first.occurrence)
            XCTAssertEqual(second.revision, first.revision)

            XCTAssertNil(try session.handle("S8_RIG browse right -1"))
            XCTAssertEqual(try session.current(), first)
            XCTAssertNil(try session.handle("S8_RIG browse right 1"))
            XCTAssertEqual(try session.handle("S8_RIG press right down"), second)
            XCTAssertEqual(try session.current(), second)
            XCTAssertThrowsError(try session.handle("S8_RIG press right down"))
            XCTAssertThrowsError(try session.current())
        }

        func testReleaseDoesNotArmAndInvalidatesAPriorIntent() async throws {
            let fixture = try AudioFolder()
            defer { fixture.remove() }
            let unarmed = try await ProofBrowseSession.prepare(folder: fixture.folder)
            defer { unarmed.close() }
            XCTAssertThrowsError(try unarmed.handle("S8_RIG press right up"))
            XCTAssertThrowsError(try unarmed.handle("S8_RIG press right down"))

            let armed = try await ProofBrowseSession.prepare(folder: fixture.folder)
            defer { armed.close() }
            _ = try XCTUnwrap(armed.handle("S8_RIG press right down"))
            XCTAssertThrowsError(try armed.handle("S8_RIG press right up"))
            XCTAssertThrowsError(try armed.current())
        }

        func testDeckDriftAndUndisplayedSelectionCannotCommit() async throws {
            let fixture = try AudioFolder()
            defer { fixture.remove() }
            let deck = try await ProofBrowseSession.prepare(folder: fixture.folder)
            defer { deck.close() }
            deck.workspace.handle("S8_RIG deck right 4")
            XCTAssertThrowsError(try deck.handle("S8_RIG press right down"))

            let selection = try await ProofBrowseSession.prepare(folder: fixture.folder)
            defer { selection.close() }
            selection.workspace.handle("S8_RIG browse right 1")
            XCTAssertThrowsError(try selection.handle("S8_RIG press right down"))
        }

        func testChangeToUnselectedFileInvalidatesTheWholeCatalog() async throws {
            let fixture = try AudioFolder()
            defer { fixture.remove() }
            let session = try await ProofBrowseSession.prepare(folder: fixture.folder)
            defer { session.close() }
            XCTAssertEqual(try session.current().file.url, fixture.first)

            let file = try FileHandle(forUpdating: fixture.second)
            defer { try? file.close() }
            let last = try file.seekToEnd() - 1
            try file.seek(toOffset: last)
            let previous = try XCTUnwrap(file.read(upToCount: 1)?.first)
            try file.seek(toOffset: last)
            try file.write(contentsOf: Data([previous ^ 0xFF]))
            XCTAssertThrowsError(try session.handle("S8_RIG press right down"))
        }

        func testHardLinksCannotMasqueradeAsTwoOccurrences() async throws {
            let fixture = try AudioFolder()
            defer { fixture.remove() }
            let manager = FileManager.default
            try manager.removeItem(at: fixture.second)
            try manager.linkItem(at: fixture.first, to: fixture.second)
            do {
                let session = try await ProofBrowseSession.prepare(folder: fixture.folder)
                session.close()
                XCTFail("One physical file cannot supply two proof occurrences")
            } catch let failure as ProofFailure {
                XCTAssertEqual(failure.description, "Browse folder contains duplicate file identities.")
            }
        }

        private struct AudioFolder {
            let folder: URL
            let first: URL
            let second: URL

            init() throws {
                let manager = FileManager.default
                folder = manager.temporaryDirectory.resolvingSymlinksInPath()
                    .appendingPathComponent("ProofBrowse-\(UUID().uuidString)", isDirectory: true)
                first = folder.appendingPathComponent("A original.wav")
                second = folder.appendingPathComponent("B edit.wav")
                try manager.createDirectory(at: folder, withIntermediateDirectories: false)
                do {
                    try Self.writeAudio(first)
                    try manager.copyItem(at: first, to: second)
                } catch {
                    remove()
                    throw error
                }
            }

            func remove() {
                try? FileManager.default.removeItem(at: folder)
            }

            private static func writeAudio(_ url: URL) throws {
                let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 1))
                let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 48000))
                buffer.frameLength = buffer.frameCapacity
                let samples = try XCTUnwrap(buffer.floatChannelData?[0])
                for index in 0 ..< Int(buffer.frameLength) {
                    samples[index] = 0
                }
                let file = try AVAudioFile(forWriting: url, settings: format.settings)
                try file.write(from: buffer)
            }
        }
    }
#endif
