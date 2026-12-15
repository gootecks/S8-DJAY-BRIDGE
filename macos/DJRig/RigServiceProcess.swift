import Darwin
import DjayLibrary
import Foundation

@MainActor
struct RigServiceProcess: RigServiceRuntime {
    func acquire() async throws -> (any RigServiceLease)? {
        try await Task.detached(priority: .utility) { try RigServiceFileLease.acquire() }.value
    }

    func ports() async -> RigServicePorts {
        await Task.detached(priority: .utility) { RigServiceSocketCheck.ports() }.value
    }

    func launchBundled(holding lease: any RigServiceLease) async throws -> (any RigServiceChild)? {
        try await Task.detached(priority: .utility) { () -> RigServiceProcessChild? in
            let files = FileManager.default
            let executable = Bundle.main.bundleURL.resolvingSymlinksInPath()
                .appendingPathComponent("Contents/MacOS/djaykit", isDirectory: false)
            guard executable.resolvingSymlinksInPath().path == executable.path,
                  files.isExecutableFile(atPath: executable.path),
                  try executable.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true
            else { return nil }

            let support = try files.url(
                for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
            )
            let directory = support.appendingPathComponent("DJ Rig", isDirectory: true)
            try files.createDirectory(
                at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
            )
            let process = Process()
            process.executableURL = executable
            process.arguments = [
                "osc", "--host", RigServiceEndpoint.host, "--port", String(RigServiceEndpoint.osc),
                "--ws", String(RigServiceEndpoint.telemetry),
                "--db", DjayLibrarySnapshot.defaultDatabaseURL.path
            ]
            // Do not inherit djaykit settings, paths, or credentials from the launching shell.
            process.environment = ["DJAYKIT_DB": directory.appendingPathComponent("djaykit.db").path]
            process.currentDirectoryURL = directory
            process.standardInput = FileHandle.nullDevice
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            let pin = RigServiceLeasePin(lease)
            process.terminationHandler = { _ in pin.release() }
            try process.run()
            return RigServiceProcessChild(process: process)
        }.value
    }

    func pause(milliseconds: UInt64) async throws {
        try await Task.sleep(nanoseconds: milliseconds * 1_000_000)
    }
}

private final class RigServiceFileLease: RigServiceLease {
    private let descriptor: Int32

    private init(descriptor: Int32) {
        self.descriptor = descriptor
    }

    deinit { close(descriptor) }

    static func acquire() throws -> RigServiceFileLease? {
        // Keep the inode in place: unlinking would allow another rig to lock a replacement inode.
        let path = "/tmp/com.gootecks.djrig.companion.lock"
        let descriptor = open(path, O_RDONLY | O_CREAT | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK, 0o644)
        guard descriptor >= 0 else { throw posixError() }
        var transferred = false
        defer {
            if !transferred {
                close(descriptor)
            }
        }
        var metadata = stat()
        guard fstat(descriptor, &metadata) == 0 else { throw posixError() }
        guard metadata.st_mode & mode_t(S_IFMT) == mode_t(S_IFREG), metadata.st_nlink == 1 else {
            throw POSIXError(.EINVAL)
        }
        guard flock(descriptor, LOCK_EX | LOCK_NB) == 0 else {
            if errno == EWOULDBLOCK {
                return nil
            }
            throw posixError()
        }
        transferred = true
        return RigServiceFileLease(descriptor: descriptor)
    }

    private static func posixError() -> POSIXError {
        POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
    }
}

/// The termination handler keeps the claim even if the app stops waiting for this child.
private final class RigServiceLeasePin: @unchecked Sendable {
    private var lease: (any RigServiceLease)?

    init(_ lease: any RigServiceLease) {
        self.lease = lease
    }

    func release() {
        lease = nil
    }
}

private final class RigServiceProcessChild: RigServiceChild, @unchecked Sendable {
    private let process: Process

    init(process: Process) {
        self.process = process
    }

    var isRunning: Bool {
        process.isRunning
    }

    func ownsReceiverPorts() async -> Bool {
        let pid = process.processIdentifier
        return await Task.detached(priority: .utility) {
            guard let owner = RigServiceSocketCheck.receiverPID() else { return false }
            if owner == pid {
                return true
            }
            // PyInstaller's one-file bootloader starts the receiver in its direct child.
            var info = proc_bsdinfo()
            let size = Int32(MemoryLayout<proc_bsdinfo>.size)
            return proc_pidinfo(owner, PROC_PIDTBSDINFO, 0, &info, size) == size
                && info.pbi_ppid == UInt32(pid)
        }.value
    }

    func stop() async -> Bool {
        await Task.detached(priority: .utility) { [process] in
            // Let the process close its sockets. Never signal a numeric PID, which can be reused.
            guard process.isRunning else { return true }
            process.interrupt()
            if await Self.exited(process) {
                return true
            }
            process.terminate()
            return await Self.exited(process)
        }.value
    }

    private static func exited(_ process: Process) async -> Bool {
        for _ in 0 ..< 10 {
            guard process.isRunning else { return true }
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        return !process.isRunning
    }
}
