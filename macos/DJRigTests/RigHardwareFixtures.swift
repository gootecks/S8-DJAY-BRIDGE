@testable import DJRig
import Foundation
import S8Agent
import S8Views

@MainActor
final class HardwareFixture {
    let probe = HardwareProbe()
    let agent = HardwareAgent()
    let driver = HardwareDriver()
    let left = RigPageInput(page: .deck, deck: DeckSnapshot(deck: 1, title: "Left"))
    let right = RigPageInput(page: .deck, deck: DeckSnapshot(deck: 2, title: "Right"))
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private let mappings: RigMappings

    init(installed: Bool = true) throws {
        let bundle = directory.appendingPathComponent("bundle", isDirectory: true)
        let djay = directory.appendingPathComponent("djay", isDirectory: true)
        mappings = RigMappings(source: bundle, destination: djay)
        for folder in [bundle, djay] {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        let data = Data("frozen mapping".utf8)
        for name in ["Kontrol S8 Bridge r9", "Kontrol S8 Bridge Evan r5"] {
            try data.write(to: bundle.appendingPathComponent("\(name).djayMidiMapping"))
            if installed {
                try data.write(to: destination(name))
            }
        }
    }

    func makeHardware() -> RigHardware {
        RigHardware(probe: probe, agent: agent, driver: driver, mappings: mappings) { [directory] in
            try RigFileLease(directory: directory)
        }
    }

    func destination(_ name: String) -> URL {
        mappings.destination.appendingPathComponent("\(name).djayMidiMapping")
    }
}

@MainActor
final class HardwareProbe: RigProbing {
    var competitors: [String] = []
    var djay = ["original"]
    var editorRunning = false

    func competingOwners() -> [String] {
        competitors
    }

    func connectedS8Count() -> Int {
        1
    }

    func blockingApplications() -> [String] {
        []
    }

    func runningDjayInstances() -> [String] {
        djay
    }

    func isControllerEditorRunning() -> Bool {
        editorRunning
    }
}

@MainActor
final class HardwareAgent: AgentControlling {
    enum Event {
        case stop, restore
    }

    let isInstalled = true
    var running = true
    var runningAfterFailedRestore: Bool?
    var onStop: (() -> Void)?
    private(set) var events: [Event] = []
    private var stopWaiter: CheckedContinuation<Void, Never>?

    func isRunning() -> Bool {
        running
    }

    func stop() async throws {
        events.append(.stop)
        if let onStop {
            await withCheckedContinuation {
                stopWaiter = $0
                onStop()
            }
        }
        try Task.checkCancellation()
        running = false
    }

    func releaseStop() {
        onStop = nil
        stopWaiter?.resume()
        stopWaiter = nil
    }

    func restore() async throws {
        events.append(.restore)
        if let runningAfterFailedRestore {
            running = runningAfterFailedRestore
            throw RigHardwareError("fake restore failure")
        }
        running = true
    }
}

@MainActor
final class HardwareDriver: RigDriving {
    private(set) var layouts: [String] = []
    private(set) var frames: [[RigPageInput]] = []
    private(set) var browseRoutes: [RigBrowseRoute] = []
    private(set) var line: (@MainActor (String) -> Void)?
    private(set) var exit: (@MainActor (Int32) -> Void)?
    var failLaunch = false

    func launch(
        layout: String,
        browseRoute: RigBrowseRoute,
        onLine: @escaping @MainActor (String) -> Void,
        onExit: @escaping @MainActor (Int32) -> Void
    ) throws {
        if failLaunch {
            throw RigHardwareError("fake launch failure")
        }
        layouts.append(layout)
        browseRoutes.append(browseRoute)
        line = onLine
        exit = onExit
    }

    private(set) var loads: [Int] = []

    func sendLoad(_ deck: Int) -> Bool {
        loads.append(deck)
        return true
    }

    func present(left: RigPageInput, right: RigPageInput) {
        frames.append([left, right])
    }

    func stop() async {
        exit?(0)
        line = nil
        exit = nil
    }
}
