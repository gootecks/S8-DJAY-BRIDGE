@testable import DJRig
import Foundation
import S8Views
import XCTest

/// Runs queued jobs only when a test says so, so ordering races are deterministic.
final class LinkedLibraryTestScheduler: LinkedScheduler, @unchecked Sendable {
    var queuedBackground: [@Sendable () -> Void] = []
    var queuedMains: [@MainActor @Sendable () -> Void] = []

    func background(_ job: @escaping @Sendable () -> Void) {
        queuedBackground.append(job)
    }

    func main(_ job: @escaping @MainActor @Sendable () -> Void) {
        queuedMains.append(job)
    }

    func runBackground() {
        queuedBackground.removeFirst()()
    }

    @MainActor func runMain() {
        queuedMains.removeFirst()()
    }

    @MainActor func step() {
        runBackground()
        runMain()
    }
}

final class LinkedLibraryTestSource: LinkedSource, @unchecked Sendable {
    var readings: [LinkedReading]
    var current: LinkedReading
    var moves: [Int] = []
    var targets: [LinkedTarget] = []
    var applyMoves = true
    var observation: LinkedSelectionObservation?
    var checkedIndex: Int?

    init(_ reading: LinkedReading) {
        current = reading
        readings = []
    }

    func observeSelection(_ observation: LinkedSelectionObservation?) {
        self.observation = observation
    }

    func readSelection(_: LinkedTarget) -> Int? {
        checkedIndex
    }

    func read(_ target: LinkedTarget) -> LinkedReading {
        targets.append(target)
        return readings.isEmpty ? current : readings.removeFirst()
    }

    func move(_: LinkedTarget, by delta: Int) -> Bool {
        moves.append(delta)
        guard applyMoves, case let .snapshot(snapshot) = current else { return false }
        let base = snapshot.selected ?? (delta > 0 ? -1 : snapshot.rows.count)
        let next = min(max(base + delta, 0), snapshot.rows.count - 1)
        current = .snapshot(LinkedSnapshot(
            source: snapshot.source, rows: snapshot.rows, selected: next, context: snapshot.context
        ))
        return true
    }
}

@MainActor
final class LinkedLibraryTests: XCTestCase {
    func snapshot(_ count: Int, selected: Int?, prefix: String = "T") -> LinkedReading {
        let rows = (0 ..< count).map { LinkedRow(title: "\(prefix)\($0)", subtitle: "") }
        return .snapshot(LinkedSnapshot(source: "Library", rows: rows, selected: selected))
    }

    struct Harness {
        let library: LinkedLibrary
        let source: LinkedLibraryTestSource
        let scheduler: LinkedLibraryTestScheduler
    }

    func make(_ reading: LinkedReading) -> Harness {
        let source = LinkedLibraryTestSource(reading)
        let scheduler = LinkedLibraryTestScheduler()
        let library = LinkedLibrary(source: source, scheduler: scheduler, visibleRows: 5, pollInterval: nil)
        return Harness(library: library, source: source, scheduler: scheduler)
    }

    private func titles(_ library: LinkedLibrary) -> [String] {
        library.list.rows.map(\.title)
    }

    func highlighted(_ library: LinkedLibrary) -> String? {
        library.list.selection.map { library.list.rows[$0].title }
    }

    func testClosedByDefaultAndNeverTouchesSource() {
        let harness = make(snapshot(3, selected: 0))
        let (library, source, scheduler) = (harness.library, harness.source, harness.scheduler)
        XCTAssertTrue(library.list.rows.isEmpty)
        library.move(1)
        XCTAssertTrue(scheduler.queuedBackground.isEmpty)
        XCTAssertTrue(source.moves.isEmpty)
    }

    func testReopenShowsCachedHighlightBeforeVerification() {
        let harness = make(snapshot(20, selected: 7))
        let (library, scheduler) = (harness.library, harness.scheduler)
        library.open()
        scheduler.step()
        XCTAssertEqual(highlighted(library), "T7")
        library.close()
        XCTAssertTrue(library.list.rows.isEmpty)
        scheduler.step()
        library.open()
        XCTAssertEqual(highlighted(library), "T7", "cache shown before djay answers")
        XCTAssertTrue(library.list.message?.contains("stale cache, checking djay") == true)
        XCTAssertFalse(library.list.rows.contains { $0.subtitle.hasPrefix("DJAY") })
        XCTAssertFalse(library.canCopySelection)
        scheduler.step()
        XCTAssertTrue(library.list.message?.contains("matches djay") == true)
        XCTAssertTrue(library.canCopySelection)
    }

    func testHighlightMovesImmediatelyAndTurnsCoalesce() {
        let harness = make(snapshot(20, selected: 5))
        let (library, source, scheduler) = (harness.library, harness.source, harness.scheduler)
        library.open()
        scheduler.step()
        library.move(1)
        XCTAssertEqual(highlighted(library), "T6", "no djay round trip for the first detent to show")
        XCTAssertEqual(library.list.rows.first { $0.subtitle.hasPrefix("DJAY") }?.title, "T5")
        XCTAssertFalse(library.canCopySelection)
        library.move(1)
        library.move(1)
        XCTAssertEqual(highlighted(library), "T8")
        XCTAssertEqual(scheduler.queuedBackground.count, 1, "one batch in flight")
        scheduler.step()
        XCTAssertEqual(highlighted(library), "T8", "highlight stays ahead while the rest is queued")
        scheduler.step()
        XCTAssertEqual(source.moves, [1, 2])
        XCTAssertEqual(highlighted(library), "T8")
        XCTAssertTrue(library.canCopySelection)
        XCTAssertTrue(scheduler.queuedBackground.isEmpty)
    }

    func testReversalCancelsQueuedMovement() {
        let harness = make(snapshot(20, selected: 5))
        let (library, source, scheduler) = (harness.library, harness.source, harness.scheduler)
        library.open()
        scheduler.step()
        library.move(1)
        library.move(3)
        library.move(-3)
        XCTAssertEqual(highlighted(library), "T6")
        scheduler.step()
        XCTAssertEqual(source.moves, [1])
        XCTAssertTrue(scheduler.queuedBackground.isEmpty)
    }

    func testQueuedMovementIsBounded() {
        let harness = make(snapshot(1000, selected: 0))
        let (library, source, scheduler) = (harness.library, harness.source, harness.scheduler)
        library.open()
        scheduler.step()
        library.move(1)
        library.move(100_000)
        scheduler.step()
        scheduler.step()
        XCTAssertEqual(source.moves, [1, LinkedLibrary.maxPending])
    }

    func testReadingCorrectsHighlightWhenDjayRefusedTheMove() {
        let harness = make(snapshot(10, selected: 2))
        let (library, source, scheduler) = (harness.library, harness.source, harness.scheduler)
        library.open()
        scheduler.step()
        source.applyMoves = false
        library.move(2)
        XCTAssertEqual(highlighted(library), "T4")
        scheduler.step()
        XCTAssertEqual(highlighted(library), "T2")
    }

    func testReadingFromBeforeCloseIsDropped() {
        let harness = make(snapshot(5, selected: 0))
        let (library, source, scheduler) = (harness.library, harness.source, harness.scheduler)
        source.readings = [snapshot(5, selected: 0, prefix: "Old"), snapshot(5, selected: 3, prefix: "New")]
        library.open()
        scheduler.runBackground()
        library.close()
        library.open()
        XCTAssertTrue(scheduler.queuedBackground.isEmpty, "the new session waits for the old result to retire")
        scheduler.runMain()
        XCTAssertTrue(library.list.rows.isEmpty, "late reading from the closed session must not apply")
        scheduler.step()
        XCTAssertEqual(highlighted(library), "New3")
    }

    func testMissingPermissionDegradesWithoutMoving() {
        let harness = make(.unavailable(.noPermission))
        let (library, source, scheduler) = (harness.library, harness.source, harness.scheduler)
        library.open()
        scheduler.step()
        XCTAssertTrue(library.list.rows.isEmpty)
        XCTAssertNil(library.list.selection)
        XCTAssertTrue(library.list.message?.contains("djay Pro") == true)
        XCTAssertTrue(library.list.message?.contains("Local browse still works") == true)
        library.move(1)
        scheduler.step()
        XCTAssertTrue(source.moves.isEmpty)
    }

    func testRecoversWhenTargetReturns() {
        let harness = make(.unavailable(.targetClosed))
        let (library, source, scheduler) = (harness.library, harness.source, harness.scheduler)
        library.open()
        scheduler.step()
        XCTAssertTrue(library.list.message?.contains("closed") == true)
        source.current = snapshot(3, selected: 1)
        library.move(1)
        scheduler.step()
        XCTAssertEqual(highlighted(library), "T1")
    }

    func testMainListDegradesExplicitly() {
        let harness = make(.unavailable(.unsupportedTarget))
        harness.library.follow(.mainList)
        harness.library.open()
        harness.scheduler.step()
        XCTAssertTrue(harness.library.list.message?.contains("not supported") == true)
        XCTAssertEqual(harness.library.target, .mainList)
        XCTAssertTrue(harness.source.moves.isEmpty)
    }

    func testWindowFollowsSelectionAtEdges() {
        let harness = make(snapshot(20, selected: 19))
        let library = harness.library
        library.open()
        harness.scheduler.step()
        XCTAssertEqual(titles(library), ["T15", "T16", "T17", "T18", "T19"])
        XCTAssertEqual(library.list.selection, 4)
        library.move(-100)
        XCTAssertEqual(highlighted(library), "T0")
        XCTAssertEqual(titles(library).first, "T0")
    }

    func testDuplicateTitlesStayDistinct() {
        let rows = [LinkedRow(title: "Same", subtitle: ""), LinkedRow(title: "Same", subtitle: "")]
        let harness = make(.snapshot(LinkedSnapshot(source: "Library", rows: rows, selected: 1)))
        let library = harness.library
        library.open()
        harness.scheduler.step()
        XCTAssertEqual(Set(library.list.rows.map(\.id)).count, 2)
        XCTAssertEqual(library.list.selection, 1)
    }

    func testSidebarMappingKeepsSelectableRowsAndSelectionIndex() {
        let sidebar = SidebarSnapshot(
            tabs: [.init(id: "library", label: "Library", selected: true)], heading: nil,
            rows: [
                .init(kind: .header, text: "Section"),
                .init(kind: .track, title: "A", artist: "X", bpm: "120", key: "5B", time: "03:00"),
                .init(kind: .track, title: "A", artist: "Y", selected: true),
                .init(kind: .action, text: "Show More")
            ]
        )
        let mapped = LinkedSnapshot(sidebar: sidebar)
        XCTAssertEqual(mapped.rows.map(\.title), ["A", "A", "Show More"])
        XCTAssertEqual(mapped.rows[0].subtitle, "X · 120 · 5B · 03:00")
        XCTAssertEqual(mapped.selected, 1)
        XCTAssertEqual(mapped.source, "Library")
    }
}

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
