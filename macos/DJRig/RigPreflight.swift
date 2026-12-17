import AppKit
import Darwin
import Foundation
import IOKit
import S8Agent

struct RigHardwareError: LocalizedError {
    let message: String

    init(_ message: String) {
        self.message = message
    }

    var errorDescription: String? {
        message
    }
}

@MainActor
protocol RigProbing {
    func competingOwners() -> [String]
    func connectedS8Count() -> Int
    func blockingApplications() -> [String]
    func runningDjayInstances() -> [String]
    func isControllerEditorRunning() -> Bool
}

@MainActor
struct RigPreflight {
    let probe: RigProbing
    let agent: AgentControlling

    func requireNoCompetitor() throws {
        let competitors = probe.competingOwners()
        guard competitors.isEmpty else {
            throw RigHardwareError("Quit \(competitors.joined(separator: ", ")) before using DJ Rig hardware.")
        }
    }

    func check() throws -> [String] {
        try requireNoCompetitor()
        let count = probe.connectedS8Count()
        guard count == 1 else {
            throw RigHardwareError(count == 0 ? "Connect the Kontrol S8." : "Connect exactly one Kontrol S8.")
        }
        guard agent.isInstalled else {
            throw RigHardwareError("NIHardwareAgent is missing. Install the Native Instruments software for the S8.")
        }
        let blockers = probe.blockingApplications()
        guard blockers.isEmpty else { throw RigHardwareError("Quit \(blockers.joined(separator: ", ")) first.") }
        let djay = probe.runningDjayInstances()
        guard !djay.isEmpty else { throw RigHardwareError("Open djay Pro first.") }
        guard !probe.isControllerEditorRunning() else {
            throw RigHardwareError(
                "Controller Editor is open. Confirm the normal S8 labels in it, save your changes, "
                    + "and quit Controller Editor normally before starting."
            )
        }
        return djay
    }

    func requireAgentRunning() throws {
        guard agent.isRunning() else {
            throw RigHardwareError(
                "NIHardwareAgent is not running. Restore it first, then confirm the normal S8 labels in "
                    + "Controller Editor, save your changes, and quit Controller Editor normally before starting."
            )
        }
    }
}

@MainActor
struct RigLiveProbe: RigProbing {
    /// The App Store build keeps its "free" identifier with PRO unlocked.
    static let djayIDs: Set<String> = [
        "com.algoriddim.djay-iphone-free", "com.algoriddim.djay-iphone-pro"
    ]
    private static let v1ID = "com.gootecks.kontrol-s8-bridge"
    private static let bridgeNames: Set<String> = ["s4mk3-hid-midi-bridge", "S8Host"]
    private static let blockingPrefixes = [
        "com.native-instruments.traktor",
        "com.native-instruments.maschine",
        "com.native-instruments.kompletekontrol"
    ]

    func competingOwners() -> [String] {
        var names = Set<String>()
        if !NSRunningApplication.runningApplications(withBundleIdentifier: Self.v1ID).isEmpty {
            names.insert("Kontrol S8 Bridge (V1)")
        }
        for entry in ProcessTable.entries() where entry.pid != getpid() {
            let name = (entry.path as NSString).lastPathComponent
            if name == "S8App" {
                names.insert("Kontrol S8 Bridge (V1)")
            } else if Self.bridgeNames.contains(name) {
                names.insert(name)
            }
        }
        return names.sorted()
    }

    func connectedS8Count() -> Int {
        guard let matching = IOServiceMatching("IOUSBHostDevice") as NSMutableDictionary? else { return 0 }
        matching["idVendor"] = 0x17CC
        matching["idProduct"] = 0x1370
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else {
            return 0
        }
        defer { IOObjectRelease(iterator) }
        var count = 0
        while case let service = IOIteratorNext(iterator), service != 0 {
            count += 1
            IOObjectRelease(service)
        }
        return count
    }

    func blockingApplications() -> [String] {
        let names = NSWorkspace.shared.runningApplications.compactMap { app -> String? in
            guard let identifier = app.bundleIdentifier?.lowercased(),
                  Self.blockingPrefixes.contains(where: identifier.hasPrefix) else { return nil }
            return app.localizedName ?? identifier
        }
        return Set(names).sorted()
    }

    static func isDjay(_ bundleID: String?) -> Bool {
        guard let bundleID else { return false }
        return djayIDs.contains(bundleID)
    }

    func runningDjayInstances() -> [String] {
        NSWorkspace.shared.runningApplications.compactMap { app in
            guard Self.isDjay(app.bundleIdentifier) else { return nil }
            return "\(app.processIdentifier):\(app.launchDate?.timeIntervalSinceReferenceDate ?? 0)"
        }
    }

    func isControllerEditorRunning() -> Bool {
        NIAgent.isControllerEditorRunning()
    }
}

struct RigSavedState: Codable {
    var restoreAgent = false
    var restartDjay: [String] = []
}

protocol RigLease: AnyObject {
    func load() throws -> RigSavedState
    func save(_ state: RigSavedState) throws
}

/// Held from preflight through process exit and NI restore; across apps and copies of this bundle.
final class RigFileLease: RigLease {
    private let descriptor: Int32
    private let stateURL: URL

    static func claim() throws -> RigLease {
        let support = try FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
        )
        let directory = support.appendingPathComponent("DJ Rig", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return try RigFileLease(directory: directory)
    }

    init(directory: URL) throws {
        let lock = directory.appendingPathComponent("hardware.lock")
        let descriptor = open(lock.path, O_CREAT | O_RDWR | O_CLOEXEC | O_NOFOLLOW, mode_t(S_IRUSR | S_IWUSR))
        guard descriptor >= 0 else {
            let reason = String(cString: strerror(errno))
            throw RigHardwareError("Could not open the DJ Rig hardware lock: \(reason).")
        }
        guard flock(descriptor, LOCK_EX | LOCK_NB) == 0 else {
            let code = errno
            close(descriptor)
            if code == EWOULDBLOCK {
                throw RigHardwareError("Another DJ Rig instance owns the hardware. Stop it first.")
            }
            let reason = String(cString: strerror(code))
            throw RigHardwareError("Could not claim DJ Rig hardware: \(reason).")
        }
        self.descriptor = descriptor
        stateURL = directory.appendingPathComponent("hardware-state.json")
    }

    deinit {
        close(descriptor)
    }

    func load() throws -> RigSavedState {
        do {
            return try JSONDecoder().decode(RigSavedState.self, from: Data(contentsOf: stateURL))
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return RigSavedState()
        }
    }

    func save(_ state: RigSavedState) throws {
        try JSONEncoder().encode(state).write(to: stateURL, options: .atomic)
    }
}
