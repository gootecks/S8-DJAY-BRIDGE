@testable import DJRig
import Foundation
import XCTest

extension RigBrowserTests {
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
        XCTAssertEqual(browser.list(for: .browser).source, "Local · Library · 2 of 4")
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

    func testCancelRestoresSourceOptionsAndAnchorWithoutUndoingRequest() async {
        let tracks = (1 ... 8).map { index in
            let title = [3, 5].contains(index) ? "Twin" : "Track \(index)"
            return track("\(index)", title, artist: "Set", bpm: Double(110 + index))
        }
        let mix = PlaylistSpec(id: "p", name: "Mix", tracks: tracks, missing: 0)
        let browser = await loaded(catalog(tracks, playlists: [mix]))
        browser.select(.playlist("p"))
        browser.query = "Set"
        browser.sort = .bpm
        browser.descending = true
        browser.filter.bpmMin = 111
        browser.move(4, on: .browser)
        let before = browser.list(for: .browser)
        let options = browser.params
        XCTAssertEqual(before.rows.first?.id, "p:6")
        XCTAssertEqual(selectedID(before), "p:4")

        browser.beginSearch()
        browser.query = "Twin"
        browser.sort = .title
        browser.descending = false
        browser.filter.bpmMax = 114
        XCTAssertEqual(selectedID(browser.list(for: .browser)), "p:3")
        XCTAssertTrue(browser.addSelected(to: .requests))
        browser.focusPage = .requests
        XCTAssertEqual(titles(browser.list(for: .requests)), ["Twin"])
        browser.focusPage = .browser
        browser.select(.library)
        browser.query = "Track"

        browser.cancelSearch()
        XCTAssertEqual(browser.source, .playlist("p"))
        XCTAssertEqual(browser.params, options)
        XCTAssertEqual(browser.list(for: .browser), before)
        XCTAssertEqual(browser.queues.items(.requests).map(\.trackID), ["3"])
        XCTAssertEqual(browser.queues.items(.upNext), [])
        XCTAssertEqual(browser.queues.items(.parkingLot), [])
        browser.select(.library)
        XCTAssertEqual(browser.query, "")
    }

    func testCommitKeepsPreviewAcrossQueueAndSourceSwitchesAndRebasesCancel() async {
        let browser = await loaded(catalog((1 ... 9).map { track("\($0)", $0.isMultiple(of: 2) ? "Twin" : "Other") }))
        browser.beginSearch()
        browser.query = "Twin"
        browser.movePage(1, on: .browser)
        XCTAssertEqual(selectedID(browser.list(for: .browser)), "8")
        browser.move(-1, on: .browser)
        let applied = browser.list(for: .browser)
        XCTAssertEqual(selectedID(applied), "6")
        browser.commitSearch()

        XCTAssertTrue(browser.addSelected(to: .parkingLot))
        browser.focusPage = .parkingLot
        XCTAssertEqual(titles(browser.list(for: .parkingLot)), ["Twin"])
        browser.focusPage = .browser
        browser.select(.history)
        browser.select(.library)
        XCTAssertEqual(browser.list(for: .browser), applied)

        browser.beginSearch()
        browser.query = "nonsense"
        XCTAssertNil(browser.list(for: .browser).selection)
        browser.cancelSearch()
        XCTAssertEqual(browser.query, "Twin")
        XCTAssertEqual(browser.list(for: .browser), applied)
    }

    func testPassiveFilterEditsAndReloadRetainAnchorAndDuplicateRecording() async {
        let tracks = (1 ... 9).map { track("\($0)", [2, 5].contains($0) ? "Twin" : "Other") }
        let box = RigBrowserTestBox(catalog(tracks))
        let browser = browser(box)
        await browser.reload().value
        browser.move(5, on: .browser)
        browser.move(-1, on: .browser)
        let before = browser.list(for: .browser)
        XCTAssertEqual(before.rows.map(\.id), ["4", "5", "6"])
        XCTAssertEqual(selectedID(before), "5")

        browser.query = "Other"
        XCTAssertNotEqual(selectedID(browser.list(for: .browser)), "5")
        browser.query = ""
        XCTAssertEqual(browser.list(for: .browser), before)

        box.value = catalog([track("new", "Original")] + tracks)
        await browser.reload().value
        let reloaded = browser.list(for: .browser)
        XCTAssertEqual(reloaded.rows, before.rows)
        XCTAssertEqual(selectedID(reloaded), "5")
    }

    func testOldReadCannotReplaceNewRowsOrAppliedQuery() async {
        let pending = RigBrowserTestBox(true)
        let (started, signal) = AsyncStream<Void>.makeStream()
        let release = DispatchSemaphore(value: 0)
        let browser = RigBrowser(queues: RigQueues(), linked: nil, loader: {
            if pending.value {
                signal.yield(())
                release.wait()
                return catalog([track("old", "Match")])
            }
            return catalog([track("new", "Match"), track("hidden", "Other")])
        })

        let old = browser.reload()
        var reads = started.makeAsyncIterator()
        _ = await reads.next()
        pending.value = false
        browser.beginSearch()
        browser.query = "Match"
        browser.commitSearch()
        await browser.reload().value
        release.signal()
        await old.value

        XCTAssertEqual(browser.query, "Match")
        XCTAssertEqual(browser.list(for: .browser).rows.map(\.id), ["new"])
        XCTAssertEqual(browser.loadState, .ready)
    }

    func testFolderSearchCountsOnlyItsDescendantsAndReportsMissingRows() async {
        let warmup = track("one", "Warmup", genre: "House")
        let closer = track("two", "Closer", genre: "DnB")
        let unrelated = track("three", "Unrelated", genre: "House")
        let folder = BrowserPlaylist(id: "folder", name: "Weekend", entries: [], missing: 0, children: ["set"])
        let set = BrowserPlaylist(id: "set", name: "Opening", entries: RigCatalog.entries([warmup, closer]), missing: 1)
        let library = RigCatalog(
            tracks: RigCatalog.entries([warmup, closer, unrelated]), playlists: [folder, set],
            history: [], historyMissing: 0
        )
        let browser = await loaded(library)
        browser.select(.playlist("folder"))
        browser.filter.genre = "House"
        let filtered = browser.list(for: .browser)
        XCTAssertEqual(titles(filtered), ["Warmup"])
        XCTAssertEqual(filtered.source, "Local · Weekend · 1 of 2")
        XCTAssertEqual(filtered.message, "Browse only · 1 missing from library")
        XCTAssertEqual(browser.status, "Local · Weekend · 1 of 2 tracks")

        browser.select(.library)
        XCTAssertEqual(titles(browser.list(for: .browser)), ["Warmup", "Closer", "Unrelated"])
        browser.select(.playlist("folder"))
        XCTAssertEqual(browser.list(for: .browser), filtered)
    }
}
