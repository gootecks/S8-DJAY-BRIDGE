@testable import DJRig
import XCTest

extension RigBrowserTests {
    func testLinkedTurnReversesImmediatelyAfterQueueHitsListEdge() {
        let rows = (0 ..< 8).map { LinkedRow(title: "T\($0)", subtitle: "") }
        let source = LinkedLibraryTestSource(.snapshot(LinkedSnapshot(source: "Library", rows: rows, selected: 4)))
        let scheduler = LinkedLibraryTestScheduler()
        let linked = LinkedLibrary(source: source, scheduler: scheduler, visibleRows: 3, pollInterval: nil)
        let browser = RigBrowser(queues: RigQueues(), linked: linked, loader: { .empty }, window: 3)
        browser.follow(.mainList)
        browser.select(.linked)
        scheduler.step()

        browser.move(1, on: .browser) // One turn in flight.
        browser.movePage(1, on: .browser) // Overshoots the bottom of the list.
        XCTAssertEqual(selectedID(browser.list(for: .browser)), "linked-7")
        browser.move(-1, on: .browser)
        XCTAssertEqual(selectedID(browser.list(for: .browser)), "linked-6")
        XCTAssertFalse(browser.addSelected(to: .requests))

        scheduler.step()
        scheduler.step()
        XCTAssertEqual(source.moves, [1, 1], "Do not send movement discarded at the edge")
        XCTAssertEqual(selectedID(browser.list(for: .browser)), "linked-6")
    }

    func testLinkedMatchRestoresLocalHighlightOnlyForUnchangedResults() {
        let rows = (0 ..< 7).map { LinkedRow(title: "Match \($0)", subtitle: "") }
        let match = LinkedSnapshot(source: "Match", rows: rows, selected: 0, context: ["match"])
        let source = LinkedLibraryTestSource(.snapshot(match))
        let scheduler = LinkedLibraryTestScheduler()
        let linked = LinkedLibrary(source: source, scheduler: scheduler, visibleRows: 3, pollInterval: nil)
        let browser = RigBrowser(queues: RigQueues(), linked: linked, loader: { .empty }, window: 3)
        browser.select(.linked)
        scheduler.step()
        browser.movePage(1, on: .browser)
        let before = browser.list(for: .browser)

        browser.select(.library)
        scheduler.step()
        browser.select(.linked)
        scheduler.step()
        XCTAssertEqual(browser.list(for: .browser), before)
        XCTAssertFalse(browser.addSelected(to: .requests), "A local Match highlight is not djay's selection")

        browser.select(.library)
        scheduler.step()
        let replacement = LinkedSnapshot(source: "Match", rows: Array(rows.reversed()), selected: 0, context: ["match"])
        source.current = .snapshot(replacement)
        browser.select(.linked)
        scheduler.step()
        let updated = browser.list(for: .browser)
        XCTAssertEqual(titles(updated).first, "Match 6")
        XCTAssertEqual(updated.selection, 0, "Do not carry the old local index into different results")
        XCTAssertTrue(source.moves.isEmpty)
    }

    func testUnchangedLinkedIndexDoesNotVerifyOldResultsAfterSelectionNotification() throws {
        let shared = LinkedRow(title: "Shared result", subtitle: "")
        let old = LinkedSnapshot(
            source: "Main library", rows: [shared, LinkedRow(title: "Old query result", subtitle: "")], selected: 0
        )
        let source = LinkedLibraryTestSource(.snapshot(old))
        let scheduler = LinkedLibraryTestScheduler()
        let linked = LinkedLibrary(source: source, scheduler: scheduler, pollInterval: nil)
        let browser = RigBrowser(queues: RigQueues(), linked: linked, loader: { .empty })
        browser.follow(.mainList)
        browser.select(.linked)
        scheduler.step()
        XCTAssertTrue(browser.canAddSelection)

        let new = LinkedSnapshot(
            source: "Main library", rows: [shared, LinkedRow(title: "New query result", subtitle: "")], selected: 0
        )
        source.current = .snapshot(new)
        source.checkedIndex = 0
        try XCTUnwrap(source.observation).selectionChanged()
        scheduler.step()
        XCTAssertFalse(browser.addSelected(to: .requests))
        let stale = browser.list(for: .browser)
        XCTAssertTrue(stale.message?.contains("stale cache") == true)
        XCTAssertFalse(stale.rows.contains { $0.subtitle.hasPrefix("DJAY") })

        linked.refresh()
        scheduler.step()
        XCTAssertEqual(titles(browser.list(for: .browser)), ["Shared result", "New query result"])
        XCTAssertTrue(browser.canAddSelection)
    }
}
