@testable import DJRig
import Foundation
import S8Views
import XCTest

extension LinkedLibraryTests {
    func testLostPermissionDropsOptimisticHighlightAndNeverWrites() {
        let harness = make(snapshot(5, selected: 0))
        let (library, source, scheduler) = (harness.library, harness.source, harness.scheduler)
        library.open()
        scheduler.step()
        XCTAssertTrue(library.canCopySelection)
        library.move(1)
        library.move(1)
        source.current = .unavailable(.noPermission)
        scheduler.step()
        XCTAssertTrue(source.moves.isEmpty)
        XCTAssertTrue(scheduler.queuedBackground.isEmpty)
        XCTAssertNil(highlighted(library))
        XCTAssertFalse(library.canCopySelection)
        XCTAssertEqual(library.list.message, LinkedAvailability.noPermission.message(for: .sidebar))
    }

    func testMouseSelectionChangeRejectsOldTurnEvenAtPredictedIndex() {
        let harness = make(snapshot(5, selected: 0))
        let (library, source, scheduler) = (harness.library, harness.source, harness.scheduler)
        library.open()
        scheduler.step()
        library.move(1)
        library.move(1)
        source.current = snapshot(5, selected: 1)
        scheduler.step()
        XCTAssertTrue(source.moves.isEmpty)
        XCTAssertTrue(scheduler.queuedBackground.isEmpty, "the second detent belonged to the old selection")
        XCTAssertEqual(highlighted(library), "T1")
    }

    func testSameTextDoesNotAuthorizeMovementOnAReplacementMainList() {
        let rows = (0 ..< 5).map { LinkedRow(title: "T\($0)", subtitle: "") }
        let observed = LinkedSnapshot(source: "Library", rows: rows, selected: 0, mainListRevision: UUID())
        let harness = make(.snapshot(observed))
        let (library, source, scheduler) = (harness.library, harness.source, harness.scheduler)
        library.follow(.mainList)
        library.open()
        scheduler.step()
        library.move(1)
        library.move(1)
        XCTAssertEqual(highlighted(library), "T2")

        var replacement = observed
        replacement.mainListRevision = UUID()
        source.current = .snapshot(replacement)
        scheduler.step()

        XCTAssertTrue(source.moves.isEmpty)
        XCTAssertTrue(scheduler.queuedBackground.isEmpty, "both turns belonged to the old table")
        XCTAssertEqual(highlighted(library), "T0")
        library.move(1)
        scheduler.step()
        XCTAssertEqual(source.moves, [1])
        XCTAssertEqual(highlighted(library), "T1")
    }

    func testSelectionNotificationKeepsMainListRevisionForTheNextTurn() throws {
        let rows = (0 ..< 4).map { LinkedRow(title: "T\($0)", subtitle: "") }
        let revision = UUID()
        let initial = LinkedSnapshot(source: "Library", rows: rows, selected: 0, mainListRevision: revision)
        let harness = make(.snapshot(initial))
        let (library, source, scheduler) = (harness.library, harness.source, harness.scheduler)
        library.follow(.mainList)
        library.open()
        scheduler.step()

        let updated = LinkedSnapshot(source: "Library", rows: rows, selected: 1, mainListRevision: revision)
        source.current = .snapshot(updated)
        source.checkedIndex = 1
        let observation = try XCTUnwrap(source.observation)
        observation.selectionChanged()
        scheduler.step()
        XCTAssertEqual(highlighted(library), "T1")

        library.move(1)
        scheduler.step()
        XCTAssertEqual(source.moves, [1])
        XCTAssertEqual(highlighted(library), "T2")
    }

    func testSameTitleAndRowsDoNotHideTabSwitch() {
        let rows = [LinkedRow(title: "Same", subtitle: ""), LinkedRow(title: "Same", subtitle: "")]
        let initial = LinkedSnapshot(source: "Queue", rows: rows, selected: 0, context: ["library"])
        let harness = make(.snapshot(initial))
        let (library, source, scheduler) = (harness.library, harness.source, harness.scheduler)
        library.open()
        scheduler.step()
        library.move(1)
        var replacement = initial
        replacement.context = ["queue"]
        source.current = .snapshot(replacement)
        scheduler.step()
        XCTAssertEqual(library.list.selection, 0)
        XCTAssertTrue(source.moves.isEmpty)
    }

    func testSwitchCancelsQueuedWriteAndLeavesOppositeCoachIntact() throws {
        let harness = make(snapshot(5, selected: 0))
        let (library, source, scheduler) = (harness.library, harness.source, harness.scheduler)
        let suite = "LinkedLibraryTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let left = RigBrowser(queues: RigQueues(), linked: library, loader: { .empty })
        let right = RigBrowser(queues: RigQueues(), linked: nil, loader: { .empty })
        let workspace = RigWorkspace(defaults: defaults, left: left, right: right)
        workspace.show(.coach, on: .right)
        workspace.show(.browser, on: .left)
        left.select(.linked)
        scheduler.step()
        let decks = [2: DeckSnapshot(deck: 2, title: "Playing partner", elapsed: 7, duration: 90, playing: true)]
        left.move(1, on: .browser)
        left.follow(.mainList)
        scheduler.step()
        XCTAssertTrue(source.moves.isEmpty, "the old sidebar turn must not run")
        XCTAssertEqual(source.targets, [.sidebar], "the cancelled operation must not read the old screen")
        scheduler.step()
        XCTAssertEqual(source.targets, [.sidebar, .mainList])
        XCTAssertEqual(workspace.input(.right, decks: decks).page, .coach)
        XCTAssertEqual(workspace.input(.right, decks: decks).deck, decks[2])
    }

    func testVolatileSourceNeverShowsPreviousRowsOnSlowSwitch() {
        let harness = make(snapshot(5, selected: 0))
        let (library, source, scheduler) = (harness.library, harness.source, harness.scheduler)
        library.open()
        scheduler.step()
        library.refresh()
        scheduler.runBackground()
        library.follow(.liveSearch)
        XCTAssertTrue(library.list.rows.isEmpty)
        XCTAssertFalse(library.canCopySelection)
        source.current = .unavailable(.unverifiedSource)
        scheduler.runMain()
        XCTAssertTrue(library.list.rows.isEmpty, "the completed old-list result must not flash")
        scheduler.step()
        XCTAssertEqual(library.list.source, "Live Search")
        XCTAssertTrue(library.list.message?.contains("unavailable") == true)
    }

    func testMatchHighlightIsLocalAndRefreshDropsAnOldOccurrence() {
        let rows = [LinkedRow(title: "First", subtitle: ""), LinkedRow(title: "Second", subtitle: "")]
        let match = LinkedSnapshot(source: "Match", rows: rows, selected: 0, context: ["match"])
        let harness = make(.snapshot(match))
        let (library, source, scheduler) = (harness.library, harness.source, harness.scheduler)
        library.open()
        scheduler.step()
        library.move(1)
        XCTAssertEqual(highlighted(library), "Second")
        XCTAssertFalse(library.canCopySelection)
        XCTAssertTrue(scheduler.queuedBackground.isEmpty)
        source.current = .snapshot(LinkedSnapshot(
            source: "Match", rows: Array(rows.reversed()), selected: 0, context: ["match"]
        ))
        library.refresh()
        scheduler.step()
        XCTAssertEqual(library.list.selection, 0, "the highlight must not attach to the old index in new results")
        XCTAssertTrue(source.moves.isEmpty)
    }

    func testQueueAndMatchAreIdentifiedBySidebarContext() {
        for (tab, target) in [("queue", LinkedTarget.queue), ("match", .match)] {
            let snapshot = SidebarSnapshot(
                tabs: [.init(id: tab, label: target.name, selected: true)], heading: "Collection",
                rows: [.init(kind: .track, title: "Track")]
            )
            XCTAssertEqual(LinkedSnapshot(sidebar: snapshot).source, target.name)
        }
    }
}
