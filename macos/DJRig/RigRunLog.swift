import Darwin
import Foundation

/// A fixed-schema, best-effort log. Only the app entry point enables the shared instance.
final class RigRunLog: @unchecked Sendable {
    enum SceneVisual: String, Sendable {
        case visual, metal, syphon
    }

    enum SceneClock: String, Sendable {
        case countdown, celebration
    }

    struct Scene: Equatable, Sendable {
        var visual: SceneVisual?
        var clock: SceneClock?
        var nowPlaying = false

        static let blackout = Scene()

        fileprivate var fields: String {
            switch (visual, clock, nowPlaying) {
            case (nil, nil, false): "scene=blackout"
            case let (visual?, nil, false): "scene=\(visual.rawValue)"
            case let (nil, clock?, false): "scene=\(clock.rawValue)"
            case (nil, nil, true): "scene=nowPlaying"
            default:
                "scene=composition visual=\(visual?.rawValue ?? "off") "
                    + "clock=\(clock?.rawValue ?? "off") now_playing=\(nowPlaying)"
            }
        }
    }

    enum CloseReason: String, Sendable {
        case operatorStop, topology, quit, closed, sleep
    }

    enum Event: Sendable {
        case opened(preview: Bool, width: Int, height: Int, hertz: Int)
        case scene(Scene)
        case closed(CloseReason)
        case visual(AudienceVisualMetrics.Summary)
        case armGate(locked: Bool, armed: Bool, selected: UInt32?, eligible: [UInt32], reason: String)
        case deckFeed(RigFeedDiagnostics.Event)

        private static let armGateReasons: Set<String> = [
            "ready", "already_armed", "performance_locked", "choose_display", "stale_selection",
            "no_extended_display", "mirrored", "asleep", "ambiguous", "primary", "open_failed", "display_lost"
        ]

        fileprivate var line: String {
            switch self {
            case let .opened(preview, width, height, hertz):
                "audience-opened preview=\(preview) width=\(width) height=\(height) hertz=\(hertz)"
            case let .scene(scene):
                "audience-scene \(scene.fields)"
            case let .closed(reason):
                "audience-closed reason=\(reason.rawValue)"
            case let .visual(summary):
                "visual \(summary.line)"
            case let .armGate(locked, armed, selected, eligible, reason):
                Self.armGateLine(locked: locked, armed: armed, selected: selected, eligible: eligible, reason: reason)
            case let .deckFeed(event):
                event.line
            }
        }

        private static func armGateLine(
            locked: Bool, armed: Bool, selected: UInt32?, eligible: [UInt32], reason: String
        ) -> String {
            let selection = selected.map { eligible.contains($0) ? "eligible" : "ineligible" } ?? "none"
            let code = armGateReasons.contains(reason) ? reason : "unknown"
            return "audience-arm-gate locked=\(locked) armed=\(armed) selected=\(selection)"
                + " eligible_count=\(eligible.count) reason=\(code)"
        }
    }

    struct Build: Sendable {
        fileprivate let line: String

        init(version: String?, build: String?, commit: String?) {
            let safeCommit = Self.commitField(commit)
            line = "version=\(Self.versionField(version)) build=\(Self.versionField(build)) commit=\(safeCommit)"
        }

        fileprivate init(bundle: Bundle) {
            self.init(
                version: bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
                build: bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String,
                commit: bundle.object(forInfoDictionaryKey: "DJRigCommit") as? String
            )
        }

        private static func versionField(_ value: String?) -> String {
            guard let value, value.utf8.count <= 32,
                  value.utf8.first.map({ (48 ... 57).contains($0) }) == true,
                  value.utf8.allSatisfy({ (48 ... 57).contains($0) || $0 == 46 }) else { return "unknown" }
            return value
        }

        private static func commitField(_ value: String?) -> String {
            if value == "dev" {
                return "dev"
            }
            guard let value, (7 ... 64).contains(value.utf8.count), value.utf8.allSatisfy({
                (48 ... 57).contains($0) || (65 ... 70).contains($0) || (97 ... 102).contains($0)
            }) else { return "unknown" }
            return value
        }
    }

    static let shared = RigRunLog()

    private let directory: URL?
    private let build: Build?
    private let maxBytes: Int
    private let queue: DispatchQueue
    // Only the serial queue accesses these properties, including during shutdown.
    private var started = false
    private var storage: RunLogStorage?

    init(
        directory: URL? = nil,
        build: Build? = nil,
        maxBytes: Int = 1_048_576,
        queue: DispatchQueue = DispatchQueue(label: "DJRig.run-log", qos: .utility)
    ) {
        self.directory = directory
        self.build = build
        self.maxBytes = min(maxBytes, 1_048_576)
        self.queue = queue
    }

    func start() {
        let date = Date.now
        queue.async { [weak self] in
            guard let self, !self.started else { return }
            started = true
            let directory = directory ?? FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Logs/DJ Rig", isDirectory: true)
            let build = build ?? Build(bundle: .main)
            storage = try? RunLogStorage(directory: directory, build: build, maxBytes: maxBytes)
            storage?.start(at: date)
        }
    }

    func record(_ event: Event) {
        let date = Date.now
        queue.async { [weak self] in
            guard let storage = self?.storage else { return }
            storage.append(event.line, at: date)
        }
    }

    /// Drains writes already enqueued, then closes the unbuffered file descriptor.
    func finish() {
        queue.async {
            self.storage?.append(RunLogStorage.normalTermination, at: .now)
            self.storage = nil
        }
        queue.sync {}
    }
}

private final class RunLogStorage {
    static let normalTermination = "normal-termination"

    private let files: RunLogFiles
    private let formatter = ISO8601DateFormatter()
    private let build: RigRunLog.Build
    private let maxBytes: Int
    private let pid = getpid()
    private var segment: RunLogSegment?
    private var failed = false

    init(directory: URL, build: RigRunLog.Build, maxBytes: Int) throws {
        files = try RunLogFiles(directory: directory)
        self.build = build
        self.maxBytes = maxBytes
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
    }

    func start(at date: Date) {
        let stamp = formatter.string(from: date)
        do {
            let opening = try files.create(stamp: stamp, pid: pid, checkPrior: true)
            segment = opening.segment
            append("launch \(build.line)", at: date)
            if opening.priorIncomplete {
                append("prior-run-no-normal-termination", at: date)
            }
        } catch {
            failed = true
        }
    }

    func append(_ event: String, at date: Date) {
        guard !failed, var target = segment else { return }
        let stamp = formatter.string(from: date)
        let prefix = "\(stamp) pid=\(pid) "
        let data = Data("\(prefix)\(event)\n".utf8)
        // Keep space for a normal exit even if the other log slots belong to live instances.
        let reserve = event == Self.normalTermination ? 0 : prefix.utf8.count + Self.normalTermination.utf8.count + 1
        let limit = maxBytes - reserve
        guard data.count <= limit else { return }
        do {
            if target.bytes > limit - data.count {
                let header = Data("\(prefix)continuation \(build.line)\n".utf8)
                guard header.count <= limit - data.count else { return }
                // A busy directory or full set of live leases must not prevent finishing this segment.
                guard let opening = try? files.create(stamp: stamp, pid: pid) else { return }
                target = opening.segment
                segment = target
                try target.write(header)
            }
            try target.write(data)
        } catch {
            // Keep the lease until exit even on failure, so a live instance is not blamed.
            failed = true
        }
    }
}

private final class RunLogSegment {
    private let handle: FileHandle
    private(set) var bytes = 0

    init(handle: FileHandle) {
        self.handle = handle
    }

    func write(_ data: Data) throws {
        try handle.write(contentsOf: data)
        bytes += data.count
    }
}

private struct RunLogFiles {
    private enum Failure: Error {
        case unavailable
    }

    private let directory: URL
    private let manager = FileManager.default
    private let maxFiles = 5

    init(directory: URL) throws {
        self.directory = directory
        try manager.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [
            .posixPermissions: 0o700
        ])
        let folder = try Self.openFile(directory, flags: O_RDONLY | O_DIRECTORY)
        guard fchmod(folder.fileDescriptor, 0o700) == 0 else { throw Failure.unavailable }
    }

    func create(stamp: String, pid: pid_t, checkPrior: Bool = false) throws -> (
        segment: RunLogSegment, priorIncomplete: Bool
    ) {
        // Coordinate retention across processes; do not wait on an instance suspended mid-rotation.
        let lockPath = directory.appendingPathComponent(".lock")
        let lock = try Self.openFile(lockPath, flags: O_RDWR | O_CREAT)
        guard flock(lock.fileDescriptor, LOCK_EX | LOCK_NB) == 0 else { throw Failure.unavailable }
        defer { try? lock.close() }
        let logs = try manager.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles]
        ).filter { url in
            guard Self.sequence(of: url) != nil else { return false }
            return (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
        }.sorted { $0.lastPathComponent < $1.lastPathComponent }
        let priorIncomplete = checkPrior && logs.last.map(Self.isIncomplete) == true
        let lastSequence = logs.last.flatMap(Self.sequence) ?? 0
        guard lastSequence < UInt64.max else { throw Failure.unavailable }
        try prune(logs)

        // The sequence is allocated under the lock, so ordering survives equal or skewed UTC clocks.
        let digits = String(lastSequence + 1)
        let sequence = String(repeating: "0", count: 20 - digits.count) + digits
        let stamp = stamp.replacingOccurrences(of: ":", with: "")
        let url = directory.appendingPathComponent("rig-\(sequence)-\(stamp)-\(pid).log")
        let handle = try Self.openFile(url, flags: O_RDWR | O_CREAT | O_EXCL)
        guard flock(handle.fileDescriptor, LOCK_EX | LOCK_NB) == 0 else { throw Failure.unavailable }
        return (RunLogSegment(handle: handle), priorIncomplete)
    }

    private func prune(_ logs: [URL]) throws {
        var excess = logs.count - (maxFiles - 1)
        for url in logs where excess > 0 {
            guard let handle = try? Self.inactiveFile(url) else { continue }
            let removed = withExtendedLifetime(handle) { (try? manager.removeItem(at: url)) != nil }
            if removed {
                excess -= 1
            }
        }
        guard excess <= 0 else { throw Failure.unavailable }
    }

    private static func sequence(of url: URL) -> UInt64? {
        let name = url.lastPathComponent
        guard name.hasPrefix("rig-"), name.hasSuffix(".log") else { return nil }
        let digits = name.dropFirst(4).prefix { $0 != "-" }
        guard digits.count == 20 else { return nil }
        return UInt64(digits)
    }

    private static func isIncomplete(_ url: URL) -> Bool {
        // A held lease means the prior writer is still alive. A missing marker only describes the log.
        guard let handle = try? inactiveFile(url) else { return false }
        let suffix = " \(RunLogStorage.normalTermination)\n".utf8
        do {
            let size = try handle.seekToEnd()
            guard size > 0 else { return false }
            let count = min(size, UInt64(suffix.count))
            try handle.seek(toOffset: size - count)
            guard let tail = try handle.read(upToCount: Int(count)) else { return false }
            return !tail.elementsEqual(suffix)
        } catch {
            return false
        }
    }

    private static func inactiveFile(_ url: URL) throws -> FileHandle {
        let handle = try openFile(url, flags: O_RDONLY | O_NONBLOCK)
        guard flock(handle.fileDescriptor, LOCK_EX | LOCK_NB) == 0 else { throw Failure.unavailable }
        return handle
    }

    private static func openFile(_ url: URL, flags: Int32) throws -> FileHandle {
        let descriptor = open(url.path, flags | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard descriptor >= 0 else { throw Failure.unavailable }
        return FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
    }
}
