import Darwin
import DjayLibrary
import Foundation

private enum RigServiceEndpoint {
    static let host = "127.0.0.1"
    static let telemetry: UInt16 = 10002
    static let osc: UInt16 = 10000
}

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

enum RigServiceSocketCheck {
    static func ports() -> RigServicePorts {
        let loopback = loopbackTelemetry()
        guard loopback == .available else { return loopback }
        // A read-only socket table covers wildcard, IPv6 and other interface binds without
        // connecting to other addresses or binding a second UDP receiver.
        guard let table = socketTable() else { return .unverified }
        return inspect(table)
    }

    static func inspect(_ table: String) -> RigServicePorts {
        guard table.last == "\n" else { return .unverified }
        var listing = RigServiceSocketListing()
        for field in table.dropLast().split(separator: "\n", omittingEmptySubsequences: false) {
            guard listing.read(field) else { return .unverified }
        }
        return listing.result()
    }

    private static func loopbackTelemetry() -> RigServicePorts {
        let descriptor = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP)
        guard descriptor >= 0 else { return .unverified }
        defer { close(descriptor) }
        guard fcntl(descriptor, F_SETFL, O_NONBLOCK) == 0 else { return .unverified }
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = RigServiceEndpoint.telemetry.bigEndian
        guard inet_pton(AF_INET, RigServiceEndpoint.host, &address.sin_addr) == 1 else { return .unverified }
        let result = withUnsafePointer(to: &address) { address in
            address.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                connect(descriptor, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        if result == 0 {
            return .telemetryOccupied
        }
        if errno == ECONNREFUSED {
            return .available
        }
        guard errno == EINPROGRESS else { return .unverified }
        return finishLoopbackConnect(descriptor)
    }

    private static func finishLoopbackConnect(_ descriptor: Int32) -> RigServicePorts {
        var readiness = pollfd(fd: descriptor, events: Int16(POLLOUT), revents: 0)
        guard poll(&readiness, 1, 250) == 1 else { return .unverified }
        var error: Int32 = 0
        var length = socklen_t(MemoryLayout.size(ofValue: error))
        guard getsockopt(descriptor, SOL_SOCKET, SO_ERROR, &error, &length) == 0 else { return .unverified }
        switch error {
        case 0: return .telemetryOccupied
        case ECONNREFUSED: return .available
        default: return .unverified
        }
    }

    private static func socketTable() -> String? {
        let output = Pipe()
        let reader = Process()
        reader.executableURL = URL(fileURLWithPath: "/usr/sbin/lsof")
        reader.arguments = ["-nP", "-iUDP", "-iTCP", "-Ts", "-FfpnPTt"]
        reader.environment = ["LC_ALL": "C"]
        reader.standardInput = FileHandle.nullDevice
        reader.standardOutput = output
        // Diagnostics mixed into the field stream invalidate the snapshot.
        reader.standardError = output
        do {
            try reader.run()
        } catch {
            return nil
        }
        defer {
            if reader.isRunning {
                reader.terminate()
            }
        }
        let deadline = DispatchTime.now().uptimeNanoseconds + 1_000_000_000
        guard let data = readSocketTable(output.fileHandleForReading, deadline: deadline) else { return nil }
        while reader.isRunning, DispatchTime.now().uptimeNanoseconds < deadline {
            usleep(5000)
        }
        guard !reader.isRunning, reader.terminationStatus == 0 else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func readSocketTable(_ handle: FileHandle, deadline: UInt64) -> Data? {
        var readiness = pollfd(fd: handle.fileDescriptor, events: Int16(POLLIN), revents: 0)
        var table = Data()
        while DispatchTime.now().uptimeNanoseconds < deadline {
            guard poll(&readiness, 1, 50) >= 0 else { return nil }
            guard readiness.revents != 0 else { continue }
            do {
                guard let bytes = try handle.read(upToCount: 8192), !bytes.isEmpty else { return table }
                guard table.count + bytes.count <= 1_048_576 else { return nil }
                table.append(bytes)
            } catch {
                return nil
            }
        }
        return nil
    }
}

/// lsof emits a p (process) marker followed by one or more f (file) records.
private struct RigServiceSocketListing {
    private var processHasFiles: Bool?
    private var socket: RigServiceInternetSocket?
    private var ports: RigServicePorts = .available

    mutating func read(_ field: Substring) -> Bool {
        let value = field.dropFirst()
        switch field.first {
        case "p":
            guard isSocketDecimal(value), processHasFiles != false, finishSocket() else { return false }
            processHasFiles = false
        case "f":
            guard isSocketDecimal(value), processHasFiles != nil, finishSocket() else { return false }
            processHasFiles = true
            socket = RigServiceInternetSocket()
        default:
            return socket?.read(field) == true
        }
        return true
    }

    mutating func result() -> RigServicePorts {
        guard processHasFiles == true, finishSocket() else { return .unverified }
        return ports
    }

    private mutating func finishSocket() -> Bool {
        guard let socket else { return true }
        guard let occupancy = socket.occupancy else { return false }
        self.socket = nil
        if occupancy != .available, ports != .telemetryOccupied {
            ports = occupancy
        }
        return true
    }
}

private struct RigServiceInternetSocket {
    private var family: Substring?
    private var transport: Substring?
    private var name: Substring?
    private var state: Substring?

    mutating func read(_ field: Substring) -> Bool {
        let value = field.dropFirst()
        switch field.first {
        case "t": return Self.assign(value, to: &family)
        case "P": return Self.assign(value, to: &transport)
        case "n": return Self.assign(value, to: &name)
        case "T": return readTCPInfo(value)
        default: return false
        }
    }

    var occupancy: RigServicePorts? {
        guard family == "IPv4" || family == "IPv6", let name else { return nil }
        // lsof reports an unbound datagram socket as the exact endpoint "*:*".
        if transport == "UDP", name == "*:*" {
            return .available
        }
        guard let port = Self.localPort(name) else { return nil }
        switch transport {
        case "UDP": return port == RigServiceEndpoint.osc ? .oscOccupied : .available
        case "TCP":
            guard let state else { return nil }
            return Self.tcpOccupancy(port: port, state: state)
        default: return nil
        }
    }

    private mutating func readTCPInfo(_ info: Substring) -> Bool {
        guard let equals = info.firstIndex(of: "="), equals != info.startIndex else { return false }
        let value = info[info.index(after: equals)...]
        guard !value.isEmpty else { return false }
        return info[..<equals] == "ST" ? Self.assign(value, to: &state) : true
    }

    private static func assign(_ value: Substring, to field: inout Substring?) -> Bool {
        guard field == nil, !value.isEmpty else { return false }
        field = value
        return true
    }

    private static func localPort(_ name: Substring) -> UInt16? {
        let local = name.range(of: "->").map { name[..<$0.lowerBound] } ?? name
        guard let colon = local.lastIndex(of: ":"), colon != local.startIndex else { return nil }
        let port = local[local.index(after: colon)...]
        guard isSocketDecimal(port) else { return nil }
        return UInt16(port)
    }

    private static func tcpOccupancy(port: UInt16, state: Substring) -> RigServicePorts? {
        switch state {
        case "LISTEN": port == RigServiceEndpoint.telemetry ? .telemetryOccupied : .available
        case "CLOSED", "SYN_SENT", "SYN_RCVD", "ESTABLISHED", "CLOSE_WAIT", "FIN_WAIT_1", "CLOSING",
             "LAST_ACK", "FIN_WAIT_2", "TIME_WAIT":
            .available
        default: nil
        }
    }
}

private func isSocketDecimal(_ value: Substring) -> Bool {
    !value.isEmpty && value.utf8.allSatisfy { (48 ... 57).contains($0) }
}
