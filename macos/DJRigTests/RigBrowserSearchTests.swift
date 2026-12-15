import Combine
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

        browser.preview("Twin", at: \.query)
        browser.preview(.title, at: \.sort)
        browser.preview(false, at: \.descending)
        browser.previewBPM("114", for: .maximum)
        XCTAssertEqual(selectedID(browser.list(for: .browser)), "p:3")
        XCTAssertTrue(browser.addSelected(to: .requests))
        browser.focusPage = .requests
        XCTAssertEqual(titles(browser.list(for: .requests)), ["Twin"])
        browser.focusPage = .browser
        browser.select(.library)
        browser.preview("Track", at: \.query)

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
        browser.preview("Twin", at: \.query)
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

        browser.preview("nonsense", at: \.query)
        XCTAssertNil(browser.list(for: .browser).selection)
        browser.cancelSearch()
        XCTAssertEqual(browser.query, "Twin")
        XCTAssertEqual(browser.list(for: .browser), applied)
    }

    func testCancelAfterAppliedTitleAndMinimumBPMRestoresWindowDespiteSynchronousRead() async {
        let browser = await loaded(catalog([
            track("a", "Amanecer", bpm: 70), track("n2", "La Noche 2", bpm: 100),
            track("low", "Bolero", bpm: 69), track("c", "Cheeni", bpm: 120),
            track("f", "Fiesta", bpm: 110), track("b", "Brisa", bpm: 113),
            track("can", "Canto", bpm: 125), track("n1", "La Noche 1", bpm: 105)
        ]))

        browser.preview(.title, at: \.sort)
        browser.previewBPM("70", for: .minimum)
        XCTAssertTrue(browser.isSearching)
        browser.commitSearch()
        XCTAssertFalse(browser.isSearching)
        XCTAssertEqual(browser.sort, .title)
        XCTAssertEqual(browser.filter.bpmMin, 70)
        browser.movePage(1, on: .browser)
        let saved = browser.list(for: .browser)
        XCTAssertEqual(saved.rows.map(\.id), ["b", "can", "c"])
        XCTAssertEqual(selectedID(saved), "c")

        browser.preview("noche", at: \.query)
        XCTAssertEqual(selectedID(browser.list(for: .browser)), "n2")
        XCTAssertTrue(browser.addSelected(to: .requests))
        // Workspace notifications are synchronous: a projection may read before Cancel returns.
        let observer = browser.objectWillChange.sink { _ in
            _ = browser.list(for: .browser)
        }
        withExtendedLifetime(observer) { browser.cancelSearch() }

        XCTAssertFalse(browser.isSearching)
        XCTAssertEqual(browser.source, .library)
        XCTAssertEqual(browser.sort, .title)
        XCTAssertEqual(browser.bpmText(for: .minimum), "70")
        XCTAssertEqual(browser.query, "")
        XCTAssertEqual(browser.list(for: .browser), saved)
        XCTAssertEqual(browser.queues.items(.requests).map(\.trackID), ["n2"])
    }

    func testBPMEditorReopensOnTheSameDraftAndCancelRestoresAppliedValues() async {
        let browser = await loaded(catalog([track("a", "Alpha", bpm: 75), track("z", "Zulu", bpm: 92)]))
        browser.preview(.title, at: \.sort)
        browser.previewBPM("070", for: .minimum)
        browser.commitSearch()
        XCTAssertEqual(browser.bpmText(for: .minimum), "70")

        browser.previewBPM("080", for: .minimum)
        browser.previewBPM("100", for: .maximum)
        // The popover reads the current editor contents when it is created again.
        XCTAssertEqual(browser.bpmText(for: .minimum), "080")
        XCTAssertEqual(browser.bpmText(for: .maximum), "100")
        XCTAssertEqual(titles(browser.list(for: .browser)), ["Zulu"])
        browser.clearPreviewFilters()
        XCTAssertEqual(browser.bpmText(for: .minimum), "")
        XCTAssertEqual(browser.bpmText(for: .maximum), "")

        browser.cancelSearch()
        XCTAssertEqual(browser.bpmText(for: .minimum), "70")
        XCTAssertEqual(browser.bpmText(for: .maximum), "")
        XCTAssertEqual(browser.sort, .title)
        XCTAssertEqual(titles(browser.list(for: .browser)), ["Alpha", "Zulu"])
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
        browser.preview("Match", at: \.query)
        browser.commitSearch()
        await browser.reload().value
        release.signal()
        await old.value

        XCTAssertEqual(browser.query, "Match")
        XCTAssertEqual(browser.list(for: .browser).rows.map(\.id), ["new"])
        XCTAssertEqual(browser.loadState, .ready)
    }

    func testQueryReversalKeepsSourceAnchorWhenReloadRemovesTheSelection() async {
        let tracks = (1 ... 10).map { track("\($0)", [1, 7].contains($0) ? "Match" : "Other") }
        let crate = PlaylistSpec(id: "crate", name: "Crate", tracks: tracks, missing: 0)
        let box = RigBrowserTestBox(catalog(tracks, playlists: [crate]))
        let browser = browser(box)
        await browser.reload().value
        browser.select(.playlist("crate"))
        browser.movePage(1, on: .browser)
        browser.movePage(1, on: .browser)
        XCTAssertEqual(selectedID(browser.list(for: .browser)), "p:7")

        browser.query = "Match"
        XCTAssertEqual(selectedID(browser.list(for: .browser)), "p:7")
        browser.select(.library)
        browser.movePage(1, on: .browser)
        let library = browser.list(for: .browser)

        let remaining = tracks.filter { !["5", "7"].contains($0.id) }
        box.value = catalog(tracks, playlists: [
            PlaylistSpec(id: "crate", name: "Crate", tracks: remaining, missing: 0)
        ])
        await browser.reload().value
        browser.select(.playlist("crate"))
        XCTAssertFalse(browser.addSelected(to: .requests), "A missing result must not copy an adjacent recording")
        browser.query = ""
        let restored = browser.list(for: .browser)
        XCTAssertEqual(restored.rows.map(\.id), ["p:6", "p:8", "p:9"])
        XCTAssertNil(restored.selection)
        XCTAssertFalse(browser.addSelected(to: .requests))

        browser.move(-1, on: .browser)
        XCTAssertEqual(selectedID(browser.list(for: .browser)), "p:8")
        XCTAssertTrue(browser.addSelected(to: .requests))
        XCTAssertEqual(browser.queues.items(.requests).map(\.trackID), ["8"])
        browser.select(.library)
        XCTAssertEqual(browser.list(for: .browser), library)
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
