@testable import S8App
import XCTest

@MainActor
final class S8RunnerTests: XCTestCase {
    private lazy var probe = FakeProbe()
    private lazy var agent = FakeAgent()
    private lazy var host = FakeHost()
    private lazy var folder = TestFolder()
    private var defaults: UserDefaults?
    private var prompts: [[String]] = []
    private var answer = true

    override func setUp() async throws {
        defaults = try XCTUnwrap(UserDefaults(suiteName: "S8RunnerTests-\(UUID().uuidString)"))
        prompts = []
        answer = true
        let source = folder.folder("bundle")
        for name in ["Kontrol S8 Bridge r9", "Kontrol S8 Bridge Evan r5"] {
            FileManager.default.createFile(
                atPath: source.appendingPathComponent("\(name).djayMidiMapping").path, contents: Data("x".utf8)
            )
        }
        _ = folder.folder("djay")
    }

    override func tearDown() async throws {
        folder.remove()
    }

    private func makeRunner() -> S8Runner {
        guard let defaults else { preconditionFailure("Missing test user defaults") }
        let logs = folder.folder("logs")
        return S8Runner(
            probe: probe,
            agent: agent,
            host: host,
            mappings: MappingInstaller(source: folder.folder("bundle"), destination: folder.folder("djay")),
            defaults: defaults,
            makeLog: { RunLog(folder: logs) }
        )
    }

    private func start(_ runner: S8Runner, _ preferences: S8Preferences = S8Preferences()) async {
        await runner.start(preferences) { prompt in
            self.prompts.append(prompt)
            return self.answer
        }
    }

    private func settle(until condition: () -> Bool) async {
        for _ in 0 ..< 1000 where !condition() {
            await Task.yield()
        }
    }

    func testPreflightProblemLeavesAgentRunning() async {
        probe.s8Count = 0
        let runner = makeRunner()
        await start(runner)
        XCTAssertEqual(runner.state, .failed(PreflightIssue.noController.localizedDescription))
        XCTAssertEqual(agent.events, [])
        XCTAssertNil(host.arguments)
    }

    func testRunStopsAgentAndStopRestoresIt() async throws {
        let rollback = folder.folder("djay").appendingPathComponent("Kontrol S8 Bridge Evan r4.djayMidiMapping")
        try Data("edited".utf8).write(to: rollback)
        let current = folder.folder("djay").appendingPathComponent("Kontrol S8 Bridge Evan r5.djayMidiMapping")
        try Data("current".utf8).write(to: current)
        let runner = makeRunner()
        await start(runner, S8Preferences(layout: .evan, leds: true, panels: true, rightPanelDeck: 2))
        XCTAssertEqual(agent.events, ["stop"])
        XCTAssertTrue(runner.agentStoppedByApp)
        XCTAssertEqual(host.arguments, [
            "--bridge", host.bridge.path, "--layout", "evan", "--screens", "--deck", "2", "--leds"
        ])
        XCTAssertEqual(runner.state, .starting)

        host.onLine?("2026-11-20 INFO MIDI_FULL_READY")
        await settle { runner.state == .running }
        XCTAssertEqual(runner.state, .running)
        XCTAssertEqual(runner.mappingName, "Kontrol S8 Bridge Evan r5")
        XCTAssertTrue(runner.detail.contains("r4 stays as rollback"))
        XCTAssertEqual(try Data(contentsOf: rollback), Data("edited".utf8))

        host.running.onStop = { [host] in host.onExit?(0) }
        await runner.stop()
        XCTAssertTrue(host.running.stopped)
        XCTAssertEqual(agent.events, ["stop", "restore"])
        XCTAssertEqual(runner.state, .stopped)
        XCTAssertFalse(runner.agentStoppedByApp)
    }

    func testUnexpectedExitRestoresAgentAndReportsFailure() async {
        let runner = makeRunner()
        await start(runner)
        host.onExit?(1)
        await settle { runner.state.isIdle }
        XCTAssertEqual(agent.events, ["stop", "restore"])
        XCTAssertEqual(runner.state, .failed("S8Host stopped with status 1."))
    }

    func testLaunchFailureRestoresAgent() async {
        host.launchError = CocoaError(.fileNoSuchFile)
        let runner = makeRunner()
        await start(runner)
        XCTAssertEqual(agent.events, ["stop", "restore"])
        XCTAssertFalse(runner.agentStoppedByApp)
        guard case let .failed(message) = runner.state else { return XCTFail("not failed") }
        XCTAssertTrue(message.hasPrefix("Cannot start S8Host"))
    }

    func testFailedRestoreIsRetriedOnNextLaunch() async {
        agent.failRestore = true
        let runner = makeRunner()
        await start(runner)
        host.onExit?(0)
        await settle { runner.state.isIdle }
        guard case let .failed(message) = runner.state else { return XCTFail("not failed") }
        XCTAssertTrue(message.contains("Could not restore NIHardwareAgent"))
        XCTAssertTrue(message.contains("retry recovery"))
        XCTAssertTrue(runner.agentStoppedByApp)

        agent.failRestore = false
        let next = makeRunner()
        await start(next)
        XCTAssertTrue(next.agentStoppedByApp)
        XCTAssertEqual(agent.events, ["stop", "restore"])
        await next.recoverAgent()
        XCTAssertEqual(agent.events, ["stop", "restore", "restore"])
        XCTAssertTrue(agent.running)
        XCTAssertFalse(next.agentStoppedByApp)
    }

    func testConfigurationMismatchLeavesRunningAgentAndRecoveryPending() async {
        let mismatch = CocoaError(.fileReadCorruptFile)
        agent.stopError = mismatch
        agent.configurationError = mismatch
        let runner = makeRunner()
        await start(runner)

        guard case let .failed(message) = runner.state else { return XCTFail("not failed") }
        XCTAssertTrue(message.contains("NIHardwareAgent is running"))
        XCTAssertTrue(message.contains("Keep Controller Editor closed and retry recovery"))
        XCTAssertEqual(message.components(separatedBy: mismatch.localizedDescription).count, 2)
        XCTAssertNil(host.arguments)
        XCTAssertEqual(agent.events, ["stop", "restore"])
        XCTAssertTrue(agent.running)
        XCTAssertTrue(runner.agentStoppedByApp)
    }

    func testOpenControllerEditorBlocksStartWithoutPromptingOrStoppingNI() async {
        probe.controllerEditor = true
        let runner = makeRunner()
        await start(runner)
        XCTAssertEqual(runner.state, .failed(PreflightIssue.editorOpen.localizedDescription))
        XCTAssertEqual(prompts, [])
        XCTAssertEqual(agent.events, [])
        XCTAssertNil(host.arguments)
        XCTAssertFalse(runner.agentStoppedByApp)
    }

    func testAlreadyStoppedAgentBlocksStartEvenWithEditorClosed() async {
        agent.running = false
        let runner = makeRunner()
        await start(runner)
        XCTAssertEqual(runner.state, .failed(PreflightIssue.agentNotRunning.localizedDescription))
        XCTAssertEqual(agent.events, [])
        XCTAssertNil(host.arguments)
        XCTAssertFalse(runner.agentStoppedByApp)
    }

    func testReopeningEditorDuringMappingPromptBlocksAgentStop() async {
        let runner = makeRunner()
        await runner.start(S8Preferences()) { _ in
            self.probe.controllerEditor = true
            return true
        }
        XCTAssertEqual(runner.state, .failed(PreflightIssue.editorOpen.localizedDescription))
        XCTAssertEqual(agent.events, [])
        XCTAssertNil(host.arguments)
    }

    func testEditorReopeningWhileAgentStopsPreventsHostLaunch() async {
        let runner = makeRunner()
        let agentStopping = expectation(description: "agent stop is in flight")
        agent.onStop = { agentStopping.fulfill() }
        let starting = Task { await start(runner) }
        await fulfillment(of: [agentStopping], timeout: 1)

        probe.controllerEditor = true
        agent.releaseStop()
        await starting.value
        XCTAssertEqual(runner.state, .failed(PreflightIssue.editorOpen.localizedDescription))
        XCTAssertEqual(agent.events, ["stop", "restore"])
        XCTAssertNil(host.arguments)
        XCTAssertTrue(agent.running)
    }

    func testStoppingWhileAgentStopsWaitsForRecoveryWithoutLaunchingHost() async {
        let runner = makeRunner()
        let agentStopping = expectation(description: "agent stop is in flight")
        agent.onStop = { agentStopping.fulfill() }
        let starting = Task { await start(runner) }
        await fulfillment(of: [agentStopping], timeout: 1)
        let stopRequested = expectation(description: "stop accepted during startup")
        runner.onChange = {
            if runner.state == .stopping {
                stopRequested.fulfill()
            }
        }
        let stopping = Task { await runner.stop() }
        await fulfillment(of: [stopRequested], timeout: 1)
        agent.releaseStop()
        await stopping.value
        await starting.value
        runner.onChange = nil
        XCTAssertEqual(runner.state, .stopped)
        XCTAssertEqual(agent.events, ["stop", "restore"])
        XCTAssertNil(host.arguments)
        XCTAssertFalse(runner.agentStoppedByApp)
    }

    func testNewMappingAsksForDjayRestart() async {
        answer = false
        let runner = makeRunner()
        await start(runner)
        XCTAssertEqual(prompts, [["Kontrol S8 Bridge Evan r5", "Kontrol S8 Bridge r9"]])
        XCTAssertEqual(agent.events, [])

        await start(runner)
        XCTAssertEqual(prompts.count, 1)
        XCTAssertEqual(agent.events, ["stop"])
    }
}
