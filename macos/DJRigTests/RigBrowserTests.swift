@testable import DjayLibrary
@testable import DJRig
import Foundation
import S8Views
import XCTest

private final class Box<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: Value
    private var reads = 0

    init(_ value: Value) {
        stored = value
    }

    var value: Value {
        get { lock.withLock { stored } }
        set { lock.withLock { stored = newValue } }
    }

    func read() -> Value {
        lock.withLock {
            reads += 1
            return stored
        }
    }

    var readCount: Int {
        lock.withLock { reads }
    }
}

private struct Unreadable: LocalizedError {
    var errorDescription: String? {
        "library copy failed"
    }
}

private func track(
    _ id: String, _ title: String, artist: String = "", bpm: Double? = nil, key: String? = nil, genre: String = ""
) -> BrowserTrack {
    BrowserTrack(id: id, title: title, artist: artist, genre: genre, bpm: bpm, key: key)
}

private struct PlaylistSpec {
    let id: String
    let name: String
    let tracks: [BrowserTrack]
    let missing: Int
}

private func catalog(_ tracks: [BrowserTrack], playlists: [PlaylistSpec] = []) -> RigCatalog {
    RigCatalog(
        tracks: RigCatalog.entries(tracks),
        playlists: playlists.map {
            BrowserPlaylist(
                id: $0.id, name: $0.name, entries: RigCatalog.entries($0.tracks, prefix: "p:"), missing: $0.missing
            )
        },
        history: [], historyMissing: 0
    )
}

@MainActor
final class RigBrowserTests: XCTestCase {
    private func browser(
        _ box: Box<RigCatalog>, window: Int = 3, queues: RigQueues? = nil
    ) -> RigBrowser {
        RigBrowser(queues: queues ?? RigQueues(), linked: nil, loader: { box.read() }, window: window)
    }

    private func loaded(_ catalog: RigCatalog, window: Int = 3, queues: RigQueues? = nil) async -> RigBrowser {
        let result = browser(Box(catalog), window: window, queues: queues)
        result.open()
        await result.settle()
        return result
    }

    private func titles(_ list: RigList) -> [String] {
        list.rows.map(\.title)
    }

    func testSearchFoldsCaseAndAccentsAndRequiresEveryWord() async {
        let library = catalog([
            track("a", "Café del Mar", artist: "Energy 52"), track("b", "Cafe Racer", artist: "Other"),
            track("c", "Mar Azul", artist: "Energy 52")
        ])
        let browser = await loaded(library, window: 6)
        browser.query = "CAFE mar"
        XCTAssertEqual(titles(browser.list(for: .browser)), ["Café del Mar"])
        browser.query = "energy"
        XCTAssertEqual(titles(browser.list(for: .browser)), ["Café del Mar", "Mar Azul"])
        browser.query = "zzz"
        let none = browser.list(for: .browser)
        XCTAssertEqual(none.rows, [])
        XCTAssertNil(none.selection)
        XCTAssertEqual(none.message, "No tracks match")
    }

    func testSortKeepsMissingValuesLastInBothDirectionsAndOrdersCamelotKeys() async {
        let library = catalog([
            track("a", "A", bpm: 128, key: "10A"), track("b", "B", bpm: nil, key: nil),
            track("c", "C", bpm: 90, key: "2B"), track("d", "D", bpm: 128, key: "2A")
        ])
        let browser = await loaded(library, window: 6)
        browser.sort = .bpm
        XCTAssertEqual(titles(browser.list(for: .browser)), ["C", "A", "D", "B"])
        browser.descending = true
        XCTAssertEqual(titles(browser.list(for: .browser)), ["A", "D", "C", "B"])
        browser.sort = .key
        browser.descending = false
        XCTAssertEqual(titles(browser.list(for: .browser)), ["D", "C", "A", "B"])
    }

    func testFilterNeedsKnownBPMAndKeepsRangeInclusive() async {
        let library = catalog([
            track("a", "Low", bpm: 100, genre: "House"), track("b", "Edge", bpm: 124, genre: "house"),
            track("c", "Unknown", genre: "House"), track("d", "Fast", bpm: 170, genre: "DnB")
        ])
        let browser = await loaded(library, window: 6)
        browser.filter = BrowserFilter(bpmMin: 100, bpmMax: 124, key: nil, genre: "House")
        XCTAssertEqual(titles(browser.list(for: .browser)), ["Low", "Edge"])
        XCTAssertEqual(browser.list(for: .browser).source, "Library · 2 of 4")
    }

    func testDuplicateTracksKeepDistinctRowsAndMissingPlaylistRowsAreReported() async {
        let song = track("t", "Twice")
        let library = catalog([song], playlists: [
            PlaylistSpec(id: "p", name: "Warmup", tracks: [song, song, track("u", "Other")], missing: 2)
        ])
        let browser = await loaded(library, window: 6)
        browser.select(.playlist("p"))
        let list = browser.list(for: .browser)
        XCTAssertEqual(list.rows.map(\.id), ["p:t", "p:t#2", "p:u"])
        XCTAssertEqual(list.message, "Browse only · 2 missing from library")
        browser.move(1, on: .browser)
        XCTAssertEqual(browser.list(for: .browser).selection, 1)
        XCTAssertEqual(browser.list(for: .browser).rows[1].id, "p:t#2")
    }

    func testEachSourceKeepsItsOwnSearchSortAndSelection() async {
        let one = track("1", "One"), two = track("2", "Two"), three = track("3", "Three")
        let mix = PlaylistSpec(id: "p", name: "Mix", tracks: [three, two], missing: 0)
        let library = catalog([one, two, three], playlists: [mix])
        let browser = await loaded(library, window: 6)
        browser.query = "t"
        browser.move(1, on: .browser)
        XCTAssertEqual(browser.list(for: .browser).rows[browser.list(for: .browser).selection ?? 0].title, "Three")

        browser.select(.playlist("p"))
        XCTAssertEqual(browser.query, "")
        XCTAssertEqual(browser.sort, .source)
        browser.sort = .title
        browser.move(1, on: .browser)

        browser.select(.library)
        XCTAssertEqual(browser.query, "t")
        XCTAssertEqual(browser.sort, .source)
        let list = browser.list(for: .browser)
        XCTAssertEqual(list.rows[list.selection ?? 0].title, "Three")
        browser.select(.playlist("p"))
        XCTAssertEqual(browser.sort, .title)
        XCTAssertEqual(browser.list(for: .browser).rows[browser.list(for: .browser).selection ?? 0].title, "Two")
    }

    func testWindowFollowsSelectionAndClampsAtBothEnds() async {
        let library = catalog((1 ... 10).map { track("\($0)", "T\($0)") })
        let browser = await loaded(library, window: 3)
        browser.move(-5, on: .browser)
        XCTAssertEqual(titles(browser.list(for: .browser)), ["T1", "T2", "T3"])
        XCTAssertEqual(browser.list(for: .browser).selection, 0)
        browser.move(4, on: .browser)
        XCTAssertEqual(titles(browser.list(for: .browser)), ["T3", "T4", "T5"])
        XCTAssertEqual(browser.list(for: .browser).selection, 2)
        browser.move(.max, on: .browser)
        XCTAssertEqual(titles(browser.list(for: .browser)), ["T8", "T9", "T10"])
        XCTAssertEqual(browser.list(for: .browser).selection, 2)
        browser.move(.min, on: .browser)
        XCTAssertEqual(browser.list(for: .browser).selection, 0)
    }

    func testReloadRestoresSelectionByRowIDOrFallsBackToNearestIndex() async {
        let tracks = (1 ... 6).map { track("\($0)", "T\($0)") }
        let box = Box(catalog(tracks))
        let browser = browser(box, window: 6)
        browser.open()
        await browser.settle()
        browser.move(3, on: .browser)

        box.value = catalog(Array(tracks.reversed()))
        browser.reload()
        await browser.settle()
        let moved = browser.list(for: .browser)
        XCTAssertEqual(moved.rows[moved.selection ?? 0].title, "T4")

        box.value = catalog(tracks.filter { $0.id != "4" })
        browser.reload()
        await browser.settle()
        let gone = browser.list(for: .browser)
        XCTAssertEqual(gone.selection, 2)
        XCTAssertEqual(gone.rows.count, 5)
    }

    func testOpenIsIdempotentAndFailureShowsReasonUntilReloadSucceeds() async {
        let box = Box(catalog([track("a", "Alpha")]))
        let failing = Box(true)
        let browser = RigBrowser(queues: RigQueues(), linked: nil, loader: {
            if failing.value {
                throw Unreadable()
            }
            return box.read()
        })
        browser.open()
        browser.open()
        await browser.settle()
        XCTAssertEqual(browser.loadState, .failed("library copy failed"))
        XCTAssertEqual(browser.list(for: .browser).message, "djay library unavailable: library copy failed")
        browser.open()
        XCTAssertEqual(browser.loadState, .failed("library copy failed"))

        failing.value = false
        browser.reload()
        XCTAssertEqual(browser.loadState, .loading)
        await browser.settle()
        XCTAssertEqual(browser.loadState, .ready)
        XCTAssertEqual(titles(browser.list(for: .browser)), ["Alpha"])
        XCTAssertEqual(box.readCount, 1)
    }

    func testRemovedPlaylistFallsBackToLibraryAfterReload() async {
        let song = track("a", "Alpha")
        let box = Box(catalog([song], playlists: [PlaylistSpec(id: "p", name: "Mix", tracks: [song], missing: 0)]))
        let browser = browser(box)
        browser.open()
        await browser.settle()
        browser.select(.playlist("p"))
        box.value = catalog([song])
        browser.reload()
        await browser.settle()
        XCTAssertEqual(browser.source, .library)
    }

    func testQueuesAreSharedBetweenSidesButSelectionsAreIndependent() async {
        let queues = RigQueues()
        let library = catalog([track("a", "Alpha"), track("b", "Beta")])
        let left = await loaded(library, queues: queues)
        let right = await loaded(library, queues: queues)
        XCTAssertTrue(left.addSelected(to: .upNext))
        left.move(1, on: .browser)
        XCTAssertTrue(left.addSelected(to: .upNext))
        XCTAssertEqual(titles(right.list(for: .upNext)), ["Alpha", "Beta"])
        XCTAssertEqual(right.list(for: .upNext).message, "Local list, not sent to djay")

        right.move(1, on: .upNext)
        XCTAssertEqual(left.list(for: .upNext).selection, 0)
        XCTAssertEqual(right.list(for: .upNext).selection, 1)
        right.reorderSelected(-1, on: .upNext)
        XCTAssertEqual(titles(left.list(for: .upNext)), ["Beta", "Alpha"])
        XCTAssertEqual(right.list(for: .upNext).selection, 0)
        right.removeSelected(on: .upNext)
        XCTAssertEqual(titles(left.list(for: .upNext)), ["Alpha"])
        XCTAssertEqual(left.list(for: .requests).rows, [])
        XCTAssertFalse(left.addSelected(to: .browser))
    }

    func testQueueKeepsRepeatedTracksAndPersistsThroughDefaults() throws {
        let suite = "RigBrowserTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let queues = RigQueues(defaults: defaults)
        queues.add(trackID: "t", title: "Same", subtitle: "", to: .parkingLot)
        queues.add(trackID: "t", title: "Same", subtitle: "", to: .parkingLot)
        let restored = RigQueues(defaults: defaults)
        XCTAssertEqual(restored.items(.parkingLot).count, 2)
        XCTAssertEqual(Set(restored.items(.parkingLot).map(\.id)).count, 2)
        XCTAssertNil(restored.add(trackID: nil, title: "x", subtitle: "", to: .browser))
    }

    func testSnapshotConversionKeepsUntitledTracksAndDropsMissingValues() {
        let rows = [
            CollectionRow(rowid: 1, key: "a", value: .object(className: nil, fields: ["title": .string(" Name ")])),
            CollectionRow(rowid: 2, key: "b", value: .object(className: nil, fields: [:]))
        ]
        let built = RigCatalog(snapshot: DjayLibrarySnapshot(collections: ["mediaItems": rows]))
        XCTAssertEqual(built.tracks.map(\.track.title), ["Name", "Untitled"])
        XCTAssertEqual(built.tracks.map(\.track.subtitle), ["", ""])
    }

    func testNextUpIsNeverAQueue() async {
        let queues = RigQueues()
        let browser = await loaded(catalog([track("a", "Alpha")]), queues: queues)
        XCTAssertFalse(RigQueues.pages.contains(.nextUp))
        XCTAssertNil(queues.add(trackID: "a", title: "Alpha", subtitle: "", to: .nextUp))
        XCTAssertFalse(browser.addSelected(to: .nextUp))
        browser.move(1, on: .nextUp)
        let list = browser.list(for: .nextUp)
        XCTAssertEqual(list.rows, [])
        XCTAssertNil(list.selection)
        XCTAssertEqual(list.message, "Recommendations unavailable · no djaykit candidates")
    }

    func testFollowChoiceReachesTheLinkedLibraryWithoutOpeningIt() async {
        let linked = LinkedLibrary(pollInterval: nil)
        let browser = RigBrowser(queues: RigQueues(), linked: linked, loader: { catalog([]) })
        browser.open()
        await browser.settle()
        XCTAssertEqual(browser.sources.last, .linked)
        browser.follow(.mainList)
        XCTAssertEqual(linked.target, .mainList)
        XCTAssertEqual(browser.linkedTarget, .mainList)
        browser.focusPage = .upNext
        XCTAssertEqual(browser.source, .library)
        XCTAssertEqual(linked.list.message, "Linked browse is off.")
    }

    func testEmptyLibraryAndNonListPagesGiveHonestEmptyLists() async {
        let browser = await loaded(catalog([]))
        let list = browser.list(for: .browser)
        XCTAssertEqual(list.rows, [])
        XCTAssertEqual(list.message, "No tracks in the djay library")
        XCTAssertEqual(browser.list(for: .deck).rows, [])
        browser.move(1, on: .browser)
        browser.move(1, on: .deck)
        XCTAssertNil(browser.list(for: .browser).selection)
    }
}
