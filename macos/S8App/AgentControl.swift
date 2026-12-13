import AppKit
import Darwin
import Foundation

@MainActor
package protocol AgentControlling {
    var isInstalled: Bool { get }
    func isRunning() -> Bool
    func stop() async throws
    func restore() async throws
}

package enum AgentError: LocalizedError, Equatable {
    case notInstalled
    case editorRunning
    case stopFailed
    case restoreFailed(String)

    package var errorDescription: String? {
        switch self {
        case .notInstalled: "NIHardwareAgent is not installed."
        case .editorRunning: "Save your changes and quit Controller Editor normally before starting."
        case .stopFailed: "Could not safely stop NIHardwareAgent. Check the NI setup before retrying."
        case let .restoreFailed(reason): "NIHardwareAgent did not start again: \(reason)"
        }
    }
}

/// Never disconnect an open Controller Editor from its agent: it can save an incomplete template.
@MainActor
package final class NIAgent: AgentControlling {
    static let bundleURL = URL(
        fileURLWithPath: "/Library/Application Support/Native Instruments/Hardware/NIHardwareAgent.app",
        isDirectory: true
    )

    private let configuration = NIConfiguration()

    package init() {}

    package static func isControllerEditorRunning() -> Bool {
        let identifier = "com.native-instruments.ControllerEditor"
        return !NSRunningApplication.runningApplications(withBundleIdentifier: identifier).isEmpty
            || ProcessTable.entries().contains { $0.path.hasSuffix("/Contents/MacOS/Controller Editor") }
    }

    private var executable: String? {
        Bundle(url: Self.bundleURL)?.executableURL?.resolvingSymlinksInPath().path
    }

    package var isInstalled: Bool {
        executable.map { FileManager.default.isExecutableFile(atPath: $0) } ?? false
    }

    package func isRunning() -> Bool {
        !processes().isEmpty
    }

    package func stop() async throws {
        guard isInstalled else { throw AgentError.notInstalled }
        guard !Self.isControllerEditorRunning() else { throw AgentError.editorRunning }
        let agents = processes()
        guard agents.count == 1, let pid = agents.first else { throw AgentError.stopFailed }
        try configuration.begin()
        try Task.checkCancellation()
        guard processes() == agents else { throw AgentError.stopFailed }
        guard !Self.isControllerEditorRunning() else { throw AgentError.editorRunning }
        guard kill(pid, SIGTERM) == 0, await wait(until: { !self.isRunning() }) else {
            throw AgentError.stopFailed
        }
        try configuration.verify()
    }

    /// LaunchServices reports the start of a background agent only after a 30 s timeout,
    /// so this waits for the process instead of the completion.
    package func restore() async throws {
        guard isInstalled else { throw AgentError.notInstalled }
        if !isRunning() {
            let options = NSWorkspace.OpenConfiguration()
            options.activates = false
            options.addsToRecentItems = false
            NSWorkspace.shared.openApplication(at: Self.bundleURL, configuration: options, completionHandler: nil)
            guard await wait(until: { self.isRunning() }) else {
                throw AgentError.restoreFailed("it is not running after 10 s.")
            }
        }
        try configuration.finish()
    }

    private func processes() -> [pid_t] {
        guard let executable else { return [] }
        return ProcessTable.entries().filter { $0.path == executable }.map(\.pid)
    }

    private func wait(until condition: @escaping () -> Bool) async -> Bool {
        for _ in 0 ..< 100 {
            if condition() {
                return true
            }
            // Once TERM has been sent, cancellation must not skip the wait and race the relaunch.
            await withCheckedContinuation { resume in
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { resume.resume() }
            }
        }
        return condition()
    }
}

package enum ProcessTable {
    package struct Entry {
        package let pid: pid_t
        package let path: String
    }

    package static func entries() -> [Entry] {
        let count = proc_listallpids(nil, 0)
        var identifiers = [pid_t](repeating: 0, count: max(0, Int(count)) * 2)
        let found = identifiers.withUnsafeMutableBytes {
            proc_listallpids($0.baseAddress, Int32($0.count))
        }
        return identifiers.prefix(max(0, Int(found))).compactMap { pid in
            guard pid > 0 else { return nil }
            var buffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
            guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return nil }
            let path = URL(fileURLWithPath: String(cString: buffer)).resolvingSymlinksInPath().path
            return Entry(pid: pid, path: path)
        }
    }
}
