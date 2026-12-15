@testable import DJRig
import ImageIO
import S8Views
import XCTest

@MainActor
final class ProofBrowseTests: XCTestCase {
    func testEachSideLoadsTheDisplayedEditOnceAndLeavesOtherPageUntouched() async throws {
        for side in [PanelSide.left, .right] {
            let workspace = try await readyWorkspace(side)
            var requests: [RigProtectedLoad.Request] = []
            workspace.browseLoader = { request, _, current in
                guard current() else { return .changed }
                requests.append(request)
                return nil
            }
            let other = side.workspaceOpposite
            let otherPanel = workspace.input(other, decks: [:])
            workspace.handle("S8_RIG browse \(side.workspaceName) 1")
            let list = try XCTUnwrap(workspace.input(side, decks: [:]).list)
            XCTAssertEqual(list.rows[list.selection ?? 0].id, "edit-37")
            workspace.submitLoadContext(workspace.input(side, decks: [:]), on: side)
            workspace.handle("S8_RIG press \(side.workspaceName) down")
            workspace.handle("S8_RIG press \(side.workspaceName) down")
            workspace.handle("S8_RIG press \(side.workspaceName) up")
            await workspace.browseLoad?.value
            XCTAssertEqual(requests.map(\.selection.deck), [side.workspaceDecks[0]])
            XCTAssertEqual(requests.map(\.recordingID), ["edit-37"])
            XCTAssertEqual(requests.map(\.url.lastPathComponent), ["edit-37.wav"])
            XCTAssertEqual(workspace.page(side), .deck)
            XCTAssertEqual(workspace.input(other, decks: [:]), otherPanel)
        }
    }

    func testRefusalAndUnconfirmedOutcomeKeepTheSelectedRowAndNeverRetry() async throws {
        let side = PanelSide.right
        let refusals: [RigProtectedLoad.Refusal] = [
            .focusChanged, .permissionMissing, .protectionUnverified, .identityUnverified,
            .timedOut, .targetUnverified, .unconfirmed
        ]
        for refusal in refusals {
            let workspace = try await readyWorkspace(side)
            var attempts = 0
            workspace.browseLoader = { _, _, _ in
                attempts += 1
                return refusal
            }
            let shown = workspace.input(side, decks: [:])
            let original = try XCTUnwrap(shown.list)
            let other = workspace.input(.left, decks: [:])
            workspace.submitLoadContext(shown, on: side)
            workspace.handle("S8_RIG press right down")
            workspace.handle("S8_RIG press right down")
            workspace.handle("S8_RIG press right up")
            await workspace.browseLoad?.value
            workspace.submitLoadContext(workspace.input(side, decks: [:]), on: side)
            XCTAssertNil(workspace.browseLoad)
            XCTAssertEqual(attempts, 1)
            XCTAssertEqual(workspace.page(side), .browser)
            let after = try XCTUnwrap(workspace.input(side, decks: [:]).list)
            XCTAssertEqual(after.selection, original.selection)
            XCTAssertEqual(after.rows, original.rows)
            XCTAssertTrue(after.message?.contains(refusal.rawValue) == true)
            XCTAssertEqual(workspace.input(.left, decks: [:]), other)
        }
    }

    func testTurningAwayAndBackWhileArmedRevokesTheAttempt() async throws {
        let workspace = try await readyWorkspace(.right)
        workspace.browseLoader = { _, _, current in
            workspace.handle("S8_RIG browse right 1")
            workspace.handle("S8_RIG browse right -1")
            workspace.submitLoadContext(workspace.input(.right, decks: [:]), on: .right)
            return current() ? nil : .changed
        }
        workspace.submitLoadContext(workspace.input(.right, decks: [:]), on: .right)
        workspace.handle("S8_RIG press right down")
        await workspace.browseLoad?.value
        XCTAssertEqual(workspace.page(.right), .browser)
        XCTAssertEqual(workspace.protectedLoads[.right]?.refusal, .changed)
    }

    func testMeasuredHoverOnlyNamesItsOwnDeckAndRequiresBothBlueEdges() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let reference = root.appendingPathComponent("docs/s8/exact-load/receiver.png")
        let source = try XCTUnwrap(CGImageSourceCreateWithURL(reference as CFURL, nil))
        let hover = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        let interior = CGRect(x: 0, y: 8, width: hover.width, height: hover.height - 16)
        let noEdges = try XCTUnwrap(hover.cropping(to: interior))
        XCTAssertTrue(try ProofDropPixels.namesReceiver(hover, deck: 2))
        XCTAssertFalse(try ProofDropPixels.namesReceiver(hover, deck: 1))
        XCTAssertFalse(try ProofDropPixels.namesReceiver(noEdges, deck: 2))
    }

    func testFileWitnessDoesNotAcceptDifferentFileOrReplacedBytes() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let first = directory.appendingPathComponent("original.wav")
        let second = directory.appendingPathComponent("different edit.wav")
        try Data([1, 2, 3]).write(to: first)
        try FileManager.default.copyItem(at: first, to: second)
        let bound = try ProofFile.read(first)
        XCTAssertNotEqual(try ProofFile.read(second), bound)
        try Data([3, 2, 1]).write(to: first)
        XCTAssertNotEqual(try ProofFile.read(first), bound)
    }

    private func readyWorkspace(_ side: PanelSide) async throws -> RigWorkspace {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        addTeardownBlock { try FileManager.default.removeItem(at: directory) }
        let tracks = try ["edit-23", "edit-37"].map { name in
            let url = directory.appendingPathComponent("\(name).wav")
            try Data(name.utf8).write(to: url)
            return BrowserTrack(id: name, title: "Same song", localRecording: url)
        }
        let catalog = RigCatalog(tracks: RigCatalog.entries(tracks), playlists: [], history: [], historyMissing: 0)
        let browser = RigBrowser(queues: RigQueues(), linked: nil, loader: { catalog })
        let workspace = RigWorkspace(defaults: makeWorkspaceDefaults(for: self),
                                     left: side == .left ? browser : nil, right: side == .right ? browser : nil)
        workspace.browseRoute = side == .left ? .left : .right
        workspace.handle("S8_RIG deck \(side.workspaceName) \(side.workspaceDecks[0])")
        workspace.show(.browser, on: side)
        workspace.show(.coach, on: side.workspaceOpposite)
        await browser.settle()
        let source = RigSourceReading(sessionId: rigSession, state: .receiving, observationAgeMilliseconds: 0)
        let empty = RigDeckReading(loadGeneration: 1, observationAgeMilliseconds: 0, hasLoadedTrack: false,
                                   observedPlaying: nil)
        workspace.browseReadout = {
            RigReadout(health: "Live", decks: [:], source: source, deckReadings: [side.workspaceDecks[0]: empty])
        }
        return workspace
    }
}
