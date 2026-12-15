@testable import DJRig
import XCTest

/// Manual timers: nothing fires until `advance`.
final class FakeTimers: @unchecked Sendable {
    private struct Item {
        let due: Double
        let work: @MainActor @Sendable () -> Void
        let token: RigCancellable
    }

    private var items: [Item] = []
    private(set) var now = 0.0

    var schedule: RigSchedule {
        { [self] delay, work in
            let token = RigCancellable()
            items.append(Item(due: now + delay, work: work, token: token))
            return token
        }
    }

    @MainActor
    func advance(_ seconds: Double, firingCancelled: Bool = false) {
        let target = now + seconds
        while let index = items.indices.filter({ items[$0].due <= target }).min(by: { items[$0].due < items[$1].due }) {
            let item = items.remove(at: index)
            now = max(now, item.due)
            if firingCancelled || !item.token.isCancelled {
                item.work()
            }
        }
        now = target
    }
}

@MainActor
final class RigMacroRunnerTests: XCTestCase {
    private let note = "midi.1.note.64"
    private let other = "midi.1.note.65"
    private var timers = FakeTimers()
    private var runner = RigMacroRunner()
    private var sent: [String] = []
    private var natives: [String] = []
    private var finished: [String] = []
    private var playing: [Int: Bool] = [:]

    override func setUp() {
        timers = FakeTimers()
        runner = RigMacroRunner(schedule: timers.schedule)
        sent = []
        natives = []
        finished = []
        playing = [:]
        runner.send = { [unowned self] address, value in sent.append("\(address)=\(value)") }
        runner.native = { [unowned self] name, _ in natives.append(name) }
        runner.onFinish = { [unowned self] in finished.append($0) }
        runner.confirmedPlaying = { [unowned self] in playing[$0] }
        runner.context = { _ in RigContext(page: "coach", workspace: "main", profile: "p") }
    }

    private func macro(_ steps: [RigMacroStep], timeout: Double? = nil) -> RigMacro {
        RigMacro(id: "m", steps: steps, timeout: timeout)
    }

    func testTapSendsOffAfterHoldLengthAndClampsIt() {
        runner.start(macro([.send(note, tap: 99)]), owner: "c")
        XCTAssertEqual(sent, ["\(note)=127"])
        timers.advance(RigMacroLimits.maxHold - 0.01)
        XCTAssertEqual(sent.count, 1)
        timers.advance(0.02)
        XCTAssertEqual(sent, ["\(note)=127", "\(note)=0"])
    }

    func testDelayIsClampedAndNegativeDoesNotWait() {
        runner.start(macro([.delay(-5), .send(other, value: 5)], timeout: 60), owner: "c")
        XCTAssertEqual(sent, [])
        timers.advance(0)
        XCTAssertEqual(sent, ["\(other)=5"])
        sent = []
        runner.start(macro([.delay(10000), .native("coach")], timeout: 60), owner: "c")
        timers.advance(RigMacroLimits.maxDelay - 0.1)
        XCTAssertEqual(natives, [])
        timers.advance(0.2)
        XCTAssertEqual(natives, ["coach"])
        XCTAssertEqual(runner.outcomes["m"], .completed)
    }

    func testTimeoutAbortsAndNeverSendsLaterSteps() {
        runner.start(macro([.send(note), .delay(5), .send(other)], timeout: 1), owner: "c")
        timers.advance(1.1)
        XCTAssertEqual(runner.outcomes["m"], .timedOut)
        XCTAssertEqual(runner.running, [])
        timers.advance(10)
        XCTAssertFalse(sent.contains("\(other)=127"))
        XCTAssertEqual(finished, ["m"])
    }
}

// MARK: - Conditions and waits

extension RigMacroRunnerTests {
    func testBranchUsesConfirmedStateOnly() {
        let condition = RigCondition(fact: .playing, value: "1")
        let steps = [RigMacroStep.branch(condition, then: [.native("close")], otherwise: [.native("coach")])]
        runner.start(macro(steps), owner: "c")
        XCTAssertEqual(natives, ["coach"], "unknown is not playing")
        playing[1] = false
        runner.start(macro(steps), owner: "c")
        XCTAssertEqual(natives, ["coach", "coach"])
        playing[1] = true
        runner.start(macro(steps), owner: "c")
        XCTAssertEqual(natives, ["coach", "coach", "close"])
    }

    func testPausedAndContextConditions() {
        playing[2] = false
        let steps: [RigMacroStep] = [
            .branch(RigCondition(fact: .paused, value: "2"), then: [.native("queue")]),
            .branch(RigCondition(fact: .page, value: "coach"), then: [.native("move")]),
            .branch(RigCondition(fact: .workspace, value: "other"), then: [.native("close")])
        ]
        runner.start(macro(steps), owner: "c")
        XCTAssertEqual(natives, ["queue", "move"])
    }

    func testWaitContinuesWhenConfirmedAndTimesOutOtherwise() {
        let condition = RigCondition(fact: .playing, value: "3")
        runner.start(macro([.wait(condition, timeout: 0.5), .send(other)], timeout: 60), owner: "c")
        timers.advance(0.2)
        XCTAssertEqual(sent, [])
        playing[3] = true
        timers.advance(0.2)
        XCTAssertEqual(sent, ["\(other)=127", "\(other)=0"])
        XCTAssertEqual(runner.outcomes["m"], .completed)

        sent = []
        playing[3] = nil
        runner.start(macro([.wait(condition, timeout: 0.5), .send(other)], timeout: 60), owner: "c")
        timers.advance(1)
        XCTAssertEqual(runner.outcomes["m"], .timedOut)
        XCTAssertEqual(sent, [])
    }

    func testCancelledWaitAndDelayCannotResumeReplacementRun() {
        let condition = RigCondition(fact: .playing, value: "1")
        let steps: [RigMacroStep] = [.send(note, tap: 1), .wait(condition, timeout: 2), .delay(0.3), .send(other)]
        let entry = macro(steps)
        let pulse = ["\(note)=127", "\(note)=0"]

        runner.start(entry, owner: "pad")
        runner.cancel(owner: "pad")
        runner.start(entry, owner: "pad")
        playing[1] = true
        timers.advance(0.1, firingCancelled: true)
        runner.cancel(owner: "pad")
        XCTAssertEqual(sent, pulse + pulse)
        XCTAssertEqual(finished, ["m", "m"])
        XCTAssertEqual(runner.outcomes["m"], .cancelled)

        playing[1] = nil
        runner.start(entry, owner: "pad")
        timers.advance(0.5, firingCancelled: true)
        XCTAssertEqual(sent, pulse + pulse + ["\(note)=127"])
        XCTAssertEqual(runner.running, ["m"])

        playing[1] = true
        timers.advance(2.1, firingCancelled: true)
        XCTAssertEqual(sent, pulse + pulse + ["\(note)=127", "\(other)=127", "\(other)=0", "\(note)=0"])
        XCTAssertEqual(finished, ["m", "m", "m"])
        XCTAssertEqual(runner.outcomes["m"], .completed)
    }

    func testWaitTimeoutInsideBranchPreservesOtherOwnersOfHeldCC() {
        let controller = "midi.1.cc.8"
        let page = RigCondition(fact: .page, value: "coach")
        let playing = RigCondition(fact: .playing, value: "1")
        let entry = macro([
            .branch(
                page, then: [.hold(controller), .wait(playing, timeout: 0.2), .send(other)],
                otherwise: [.native("close")]
            ),
            .native("queue")
        ])
        runner.start(entry, owner: "pad")
        runner.start(RigMacro(id: "steady", steps: [.hold(controller)]), owner: "daw")
        runner.sendDirect(controller, value: 127)
        timers.advance(0.5)

        XCTAssertEqual(runner.outcomes["m"], .timedOut)
        XCTAssertEqual(natives, [], "timeout aborts the branch and its enclosing sequence")
        XCTAssertEqual(sent, ["\(controller)=127"], "timeout must not reset another owner's CC")
        runner.release(owner: "daw")
        XCTAssertEqual(sent, ["\(controller)=127"], "the direct momentary binding still owns the CC")
        runner.sendDirect(controller, value: 0)
        XCTAssertEqual(sent, ["\(controller)=127", "\(controller)=0"])
    }

    func testBranchAfterDelayUsesCurrentContextAndFreshConfirmation() {
        let transport = RigCondition(fact: .playing, value: "1")
        let requests = RigCondition(fact: .page, value: "requests")
        let snapshot = RigReadout(
            health: "Live", decks: [:],
            source: .init(sessionId: "session", state: .receiving, observationAgeMilliseconds: 10),
            deckReadings: [1: .init(
                loadGeneration: 1, observationAgeMilliseconds: 900, hasLoadedTrack: true, observedPlaying: true
            )]
        )
        var sampledAt: Double?
        var page = "coach"
        runner.context = { _ in RigContext(page: page) }
        runner.confirmedPlaying = { [unowned self] deck in
            PerformanceEvidence.playing(deck: deck, readout: snapshot, sampledAt: sampledAt, now: timers.now)
        }

        runner.start(macro([
            .wait(transport, timeout: 0.5), .delay(0.2),
            .branch(transport, then: [.native("coach")], otherwise: [
                .branch(requests, then: [.native("requests")], otherwise: [.native("close")])
            ])
        ]), owner: "pad")
        sampledAt = timers.now
        timers.advance(0.1)
        XCTAssertEqual(natives, [])
        page = "requests"
        timers.advance(0.2)
        XCTAssertEqual(natives, ["requests"], "neither the opening page nor earlier confirmation still applies")
    }
}

// MARK: - Execution and output ownership

extension RigMacroRunnerTests {
    func testStartWhileRunningIsIgnored() {
        let steps = [RigMacroStep.send(note), .delay(1), .send(other)]
        runner.start(macro(steps, timeout: 30), owner: "c")
        runner.start(macro(steps, timeout: 30), owner: "c")
        timers.advance(2)
        XCTAssertEqual(sent.filter { $0 == "\(note)=127" }.count, 1)
        XCTAssertEqual(sent.filter { $0 == "\(other)=127" }.count, 1)
    }

    func testCancelStopsRemainingStepsAndTurnsOffPendingTap() {
        runner.start(macro([.send(note, tap: 1), .delay(2), .send(other)], timeout: 30), owner: "c")
        runner.cancel(owner: "c")
        XCTAssertEqual(sent, ["\(note)=127", "\(note)=0"])
        timers.advance(5)
        XCTAssertEqual(sent.count, 2, "cancelled tap timer must not send a second off")
        XCTAssertEqual(runner.outcomes["m"], .cancelled)
    }

    func testHoldReleasesOnceOnOwnerRelease() {
        runner.start(macro([.hold(note)]), owner: "c")
        XCTAssertEqual(sent, ["\(note)=127"])
        runner.release(owner: "c")
        runner.release(owner: "c")
        XCTAssertEqual(sent, ["\(note)=127", "\(note)=0"])
    }

    func testCancelAllReleasesHeldOutputs() {
        runner.start(macro([.hold(note), .delay(5), .send(other)], timeout: 30), owner: "c")
        runner.cancelAll()
        XCTAssertEqual(sent, ["\(note)=127", "\(note)=0"])
        timers.advance(10)
        XCTAssertEqual(sent.count, 2)
    }

    func testReleaseBeforeHoldStepDegradesToTap() {
        runner.start(macro([.delay(1), .hold(note)], timeout: 30), owner: "c")
        runner.release(owner: "c")
        timers.advance(1)
        XCTAssertEqual(sent, ["\(note)=127"])
        timers.advance(0.1)
        XCTAssertEqual(sent, ["\(note)=127", "\(note)=0"])
    }

    func testCallRunsInlineAndDepthIsBounded() {
        runner.macros = [RigMacro(id: "inner", steps: [.native("queue")])]
        runner.start(macro([.call("inner"), .native("close")]), owner: "c")
        XCTAssertEqual(natives, ["queue", "close"])

        runner.macros = [RigMacro(id: "m", steps: [.call("m")])]
        runner.start(RigMacro(id: "loop", steps: [.call("m")]), owner: "c")
        XCTAssertEqual(runner.outcomes["loop"], .failed("call depth"))
    }

    func testExponentialCallTreeFailsAtStepBudgetAndReleases() {
        runner.macros = [
            RigMacro(id: "l1", steps: Array(repeating: .call("l2"), count: 4)),
            RigMacro(id: "l2", steps: Array(repeating: .call("l3"), count: 4)),
            RigMacro(id: "l3", steps: Array(repeating: .native("tick"), count: 4))
        ]
        runner.start(macro([.hold(note)] + Array(repeating: .call("l1"), count: 4)), owner: "c")
        XCTAssertEqual(runner.outcomes["m"], .failed("step budget"))
        XCTAssertLessThan(natives.count, 256)
        XCTAssertFalse(natives.isEmpty)
        XCTAssertEqual(sent, ["\(note)=127", "\(note)=0"])
        XCTAssertEqual(runner.running, [])
    }

    func testConcurrentCallsUseTheirOwnDeviceAndCallDefinitions() {
        let condition = RigCondition(fact: .profile, value: "a")
        runner.context = { RigContext(profile: $0.device) }
        let entry = macro([.delay(0.1), .call("inner")])
        runner.macros = [RigMacro(id: "inner", steps: [.branch(condition, then: [.native("coach")])])]
        runner.start(entry, owner: "first", origin: .init(device: "a"))
        timers.advance(0.05)
        runner.macros = [RigMacro(id: "inner", steps: [.native("browser")])]
        runner.start(entry, owner: "second", origin: .init(device: "b"))
        timers.advance(0.2)
        XCTAssertEqual(natives, ["coach", "browser"])
    }

    func testTimedOutRunDoesNotReleaseOtherSameOwnerHold() {
        runner.start(RigMacro(id: "steady", steps: [.hold(note)]), owner: "c")
        runner.start(macro([.hold(other), .hold(note), .delay(2)], timeout: 0.5), owner: "c")
        timers.advance(1)
        XCTAssertEqual(sent, ["\(note)=127", "\(other)=127", "\(other)=0"])
        runner.release(owner: "c")
        XCTAssertEqual(sent.last, "\(note)=0")
        XCTAssertEqual(sent.count, 4)
    }

    func testCancelledTapCannotReleaseNewOwnerOrEmitALateOff() {
        runner.start(macro([.send(note, tap: 0.5)]), owner: "first", origin: .init(source: "daw"))
        runner.start(macro([.send(note, value: 90, tap: 1)]), owner: "second", origin: .init(source: "pad"))
        runner.start(macro([.send(note, value: 0)]), owner: "third")
        runner.cancel(source: "daw")
        timers.advance(0.75, firingCancelled: true)
        XCTAssertEqual(sent, ["\(note)=127"])
        timers.advance(0.5)
        XCTAssertEqual(sent, ["\(note)=127", "\(note)=0"])
    }

    func testCCSendAndHoldStillEmitValuesIndependentlyOfNoteGate() {
        let ccAddress = "midi.1.cc.8"
        runner.start(macro([.hold(ccAddress, value: 42), .send(ccAddress, value: 6, tap: 1)]), owner: "c")
        runner.sendDirect(ccAddress, value: 53, momentary: false)
        timers.advance(2)
        XCTAssertEqual(sent, ["\(ccAddress)=42", "\(ccAddress)=6", "\(ccAddress)=53"])
        runner.release(owner: "c")
        XCTAssertEqual(sent, ["\(ccAddress)=42", "\(ccAddress)=6", "\(ccAddress)=53", "\(ccAddress)=0"])
    }

    func testValidationRejectsBadMacros() {
        XCTAssertThrowsError(try RigMacro(id: "a", steps: []).validate())
        XCTAssertThrowsError(try macro([.send("midi.17.note.1")]).validate())
        XCTAssertThrowsError(try macro([.native("macro:x")]).validate())
        XCTAssertThrowsError(try macro([.delay(.infinity)]).validate())
        XCTAssertThrowsError(try macro([.wait(RigCondition(fact: .playing, value: "9"))]).validate())
        let first = RigMacro(id: "a", steps: [.call("b")])
        let second = RigMacro(id: "b", steps: [.call("a")])
        XCTAssertThrowsError(try validateActions(bindings: [], macros: [first, second])) {
            XCTAssertTrue(($0 as? RigBindingError).map {
                if case .macroCycle = $0 {
                    true
                } else {
                    false
                }
            } ?? false)
        }
        XCTAssertThrowsError(try validateActions(bindings: [], macros: [first]))
        XCTAssertNoThrow(try macro([.send(note), .delay(1)]).validate())
    }
}
