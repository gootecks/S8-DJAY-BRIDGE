import Darwin
import Foundation

enum RigServiceEndpoint {
    static let host = "127.0.0.1"
    static let telemetry: UInt16 = 10002
    static let osc: UInt16 = 10000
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
        listing(table)?.ports ?? .unverified
    }

    static func receiverPID(_ table: String? = nil) -> Int32? {
        guard let table = table ?? socketTable() else { return nil }
        return listing(table)?.receiverPID
    }

    private static func listing(_ table: String) -> RigServiceSocketListing? {
        guard table.last == "\n" else { return nil }
        var listing = RigServiceSocketListing()
        for field in table.dropLast().split(separator: "\n", omittingEmptySubsequences: false) {
            guard listing.read(field) else { return nil }
        }
        return listing.finish() ? listing : nil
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
    private var pid: Int32?
    private var processHasFiles = false
    private var socket: RigServiceInternetSocket?
    private var telemetry = Set<Int32>()
    private var osc = Set<Int32>()
    private var telemetryConnections = Set<Int32>()

    var ports: RigServicePorts {
        if !telemetry.isEmpty {
            return .telemetryOccupied
        }
        return osc.isEmpty ? .available : .oscOccupied
    }

    var receiverPID: Int32? {
        guard telemetry.count == 1, telemetry == osc, telemetryConnections.isSubset(of: telemetry) else { return nil }
        return telemetry.first
    }

    mutating func read(_ field: Substring) -> Bool {
        let value = field.dropFirst()
        switch field.first {
        case "p":
            guard let nextPID = Int32(value), nextPID > 0, isSocketDecimal(value),
                  pid == nil || processHasFiles, finishSocket() else { return false }
            pid = nextPID
            processHasFiles = false
        case "f":
            guard isSocketDecimal(value), pid != nil, finishSocket() else { return false }
            processHasFiles = true
            socket = RigServiceInternetSocket()
        default:
            return socket?.read(field) == true
        }
        return true
    }

    mutating func finish() -> Bool {
        processHasFiles && finishSocket()
    }

    private mutating func finishSocket() -> Bool {
        guard let socket else { return true }
        guard let pid, let occupancy = socket.occupancy else { return false }
        self.socket = nil
        if socket.isTelemetryConnection {
            telemetryConnections.insert(pid)
        }
        switch occupancy {
        case .telemetryOccupied: telemetry.insert(pid)
        case .oscOccupied: osc.insert(pid)
        case .available, .unverified: break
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

    var isTelemetryConnection: Bool {
        guard transport == "TCP", state == "ESTABLISHED", let name else { return false }
        return Self.localPort(name) == RigServiceEndpoint.telemetry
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
