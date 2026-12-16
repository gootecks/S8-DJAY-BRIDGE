import Darwin
import Foundation
import S8Views

@MainActor
final class RigDriver: RigDriving {
    private let executable: URL?
    private let testArguments: [String]?
    private let stopGrace: TimeInterval
    private var child: RigChild?
    private var stopWaiters: [CheckedContinuation<Void, Never>] = []

    convenience init() {
        self.init(executable: Bundle.main.url(forAuxiliaryExecutable: "s4mk3-hid-midi-bridge"))
    }

    init(executable: URL?, arguments: [String]? = nil, stopGrace: TimeInterval = 5) {
        self.executable = executable
        testArguments = arguments
        self.stopGrace = stopGrace
    }

    /// Display and selector events are always enabled. Browse ownership is independent.
    static func arguments(layout: String, browseRoute: RigBrowseRoute) -> [String] {
        [
            "--device", "s8", "--midi", "full", "--until-stopped", "--s8-layout", layout,
            "--s8-leds", "--s8-screens-stdin", "--app-events", "--s8-rig-controls",
            "--s8-rig-browse", browseRoute.rawValue
        ]
    }

    func launch(
        layout: String,
        browseRoute: RigBrowseRoute,
        onLine: @escaping @MainActor (String) -> Void,
        onExit: @escaping @MainActor (Int32) -> Void
    ) throws {
        guard child == nil else { throw LaunchError.alreadyRunning }
        guard layout == "default" || layout == "evan" else { throw LaunchError.invalidLayout(layout) }
        guard let executable else { throw LaunchError.missingExecutable }
        let input = Pipe()
        let output = Pipe()
        let errors = Pipe()
        let process = Process()
        process.executableURL = executable
        process.arguments = testArguments ?? Self.arguments(layout: layout, browseRoute: browseRoute)
        process.standardInput = input
        process.standardOutput = output
        process.standardError = errors
        let panels = try PanelOutput(input: input.fileHandleForWriting) { [weak self, weak process] message in
            DispatchQueue.main.async { [weak self, weak process] in
                guard let process else { return }
                self?.inputFailed(message, process: process)
            }
        }
        let run = RigChild(process: process, panels: panels, onLine: onLine, onExit: onExit, stopGrace: stopGrace)
        process.terminationHandler = { [weak self] process in
            let status = process.terminationStatus
            DispatchQueue.main.async { self?.processExited(process, status: status) }
        }
        try process.run()
        child = run
        run.output.read(output.fileHandleForReading)
        run.output.read(errors.fileHandleForReading)
    }

    func sendLoad(_ deck: Int) -> Bool {
        child?.panels.sendLoad(deck) == true
    }

    func present(left: RigPageInput, right: RigPageInput) {
        child?.panels.present(left: left, right: right)
    }

    func stop() async {
        guard let child else { return }
        child.stop()
        await withCheckedContinuation { continuation in
            stopWaiters.append(continuation)
        }
    }

    private func inputFailed(_ message: String, process: Process) {
        guard let child, child.process === process, child.stop() else { return }
        child.output.enqueue("S8_SCREEN_STATUS failed panel input: \(message)")
    }

    private func processExited(_ process: Process, status: Int32) {
        guard let child, child.process === process else { return }
        child.stop()
        child.output.readers.notify(queue: .main) { [weak self] in
            DispatchQueue.main.async { self?.finish(process, status: status) }
        }
    }

    private func finish(_ process: Process, status: Int32) {
        guard let child, child.process === process else { return }
        child.output.deliver()
        let waiters = stopWaiters
        stopWaiters.removeAll()
        self.child = nil
        child.onExit(status)
        for waiter in waiters {
            waiter.resume()
        }
    }

    private enum LaunchError: LocalizedError {
        case alreadyRunning
        case invalidLayout(String)
        case missingExecutable

        var errorDescription: String? {
            switch self {
            case .alreadyRunning: "The S8 bridge is still running."
            case let .invalidLayout(layout): "Unsupported S8 layout: \(layout)."
            case .missingExecutable: "The bundled s4mk3-hid-midi-bridge executable is missing."
            }
        }
    }
}

private final class RigChild {
    let process: Process
    let panels: PanelOutput
    let output: RigChildOutput
    let onExit: @MainActor (Int32) -> Void
    private let stopGrace: TimeInterval

    init(
        process: Process,
        panels: PanelOutput,
        onLine: @escaping @MainActor (String) -> Void,
        onExit: @escaping @MainActor (Int32) -> Void,
        stopGrace: TimeInterval
    ) {
        self.process = process
        self.panels = panels
        output = RigChildOutput(onLine: onLine)
        self.onExit = onExit
        self.stopGrace = stopGrace
    }

    deinit { stop() }

    @discardableResult
    func stop() -> Bool {
        guard panels.close() else { return false }
        guard process.isRunning else { return true }
        // EOF first, then allow the Rust bridge to release both panels on SIGINT.
        // Each escalation is tied to this Process instance, never a subsequent launch.
        let queue = DispatchQueue.global(qos: .utility)
        queue.asyncAfter(deadline: .now() + stopGrace) { [process] in
            if process.isRunning {
                process.interrupt()
            }
        }
        queue.asyncAfter(deadline: .now() + stopGrace * 2) { [process] in
            if process.isRunning {
                process.terminate()
            }
        }
        queue.asyncAfter(deadline: .now() + stopGrace * 3) { [process] in
            let pid = process.processIdentifier
            if pid > 0, process.isRunning {
                kill(pid, SIGKILL)
            }
        }
        return true
    }
}

private final class RigChildOutput: @unchecked Sendable {
    private static let pendingLimit = 512
    private static let controlPrefixes = ["S8_CONTROL ", "S8_RIG ", "S8_BRIDGE_STATUS "]
    let readers = DispatchGroup()
    private let onLine: @MainActor (String) -> Void
    private let lock = NSLock()
    private var pending: [String] = []
    private var scheduled = false

    init(onLine: @escaping @MainActor (String) -> Void) {
        self.onLine = onLine
    }

    func read(_ pipe: FileHandle) {
        readers.enter()
        DispatchQueue.global(qos: .utility).async {
            defer {
                try? pipe.close()
                self.readers.leave()
            }
            var line = OutputLine()
            var buffer = [UInt8](repeating: 0, count: 4096)
            while true {
                let count = buffer.withUnsafeMutableBytes { bytes in
                    Darwin.read(pipe.fileDescriptor, bytes.baseAddress, bytes.count)
                }
                if count == -1, errno == EINTR {
                    continue
                }
                guard count > 0 else { break }
                for byte in buffer.prefix(count) {
                    if let text = line.receive(byte) {
                        self.enqueue(text)
                    }
                }
            }
            if let text = line.finish() {
                self.enqueue(text)
            }
        }
    }

    func enqueue(_ line: String) {
        lock.lock()
        defer { lock.unlock() }
        if pending.count == Self.pendingLimit {
            // Shed the oldest diagnostic first so a burst of diagnostics cannot drop control events.
            let shed = pending.firstIndex { line in
                !Self.controlPrefixes.contains { line.hasPrefix($0) }
            } ?? pending.firstIndex { !$0.hasPrefix("S8_BRIDGE_STATUS ") }
            guard let shed else { return }
            pending.remove(at: shed)
        }
        pending.append(line)
        guard !scheduled else { return }
        scheduled = true
        DispatchQueue.main.async { self.deliver() }
    }

    @MainActor
    func deliver() {
        for line in takePending() {
            onLine(line)
        }
    }

    private func takePending() -> [String] {
        lock.lock()
        defer { lock.unlock() }
        let lines = pending
        pending = []
        scheduled = false
        return lines
    }
}

private struct OutputLine {
    private static let limit = 4096
    private var bytes: [UInt8] = []
    private var truncated = false

    mutating func receive(_ byte: UInt8) -> String? {
        if byte == 0x0A {
            return finish()
        }
        if bytes.count < Self.limit {
            bytes.append(byte)
        } else {
            truncated = true
        }
        return nil
    }

    mutating func finish() -> String? {
        if bytes.last == 0x0D, !truncated {
            bytes.removeLast()
        }
        defer {
            bytes.removeAll(keepingCapacity: true)
            truncated = false
        }
        guard !bytes.isEmpty, let text = String(bytes: bytes, encoding: .utf8) else { return nil }
        return truncated ? text + "…" : text
    }
}
