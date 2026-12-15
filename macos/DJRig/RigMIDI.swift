import CoreMIDI
import Foundation

/// One connected source's delivery target. CoreMIDI threads call `deliver`; the handler runs on the
/// main actor and is dropped once the connection is closed, even if a callback was already queued.
private final class RigMIDISink: @unchecked Sendable {
    private let lock = NSLock()
    private var alive = true
    private let handler: @MainActor (RigMIDIMessage) -> Void

    init(handler: @escaping @MainActor (RigMIDIMessage) -> Void) {
        self.handler = handler
    }

    private var isAlive: Bool {
        lock.lock()
        defer { lock.unlock() }
        return alive
    }

    func close() {
        lock.lock()
        alive = false
        lock.unlock()
    }

    func deliver(_ messages: [RigMIDIMessage]) {
        guard !messages.isEmpty, isAlive else { return }
        Task { @MainActor [self] in
            guard isAlive else { return }
            for message in messages {
                handler(message)
            }
        }
    }
}

private final class RigMIDIRouter: @unchecked Sendable {
    private let lock = NSLock()
    private var sinks: [Int: RigMIDISink] = [:]

    func add(_ sink: RigMIDISink, token: Int) {
        lock.lock()
        sinks[token] = sink
        lock.unlock()
    }

    func remove(token: Int) {
        lock.lock()
        let sink = sinks.removeValue(forKey: token)
        lock.unlock()
        sink?.close()
    }

    func deliver(token: Int, words: [UInt32]) {
        lock.lock()
        let sink = sinks[token]
        lock.unlock()
        sink?.deliver(RigMIDIMessage.parse(words: words))
    }
}

/// First-party CoreMIDI. Inputs are connected read-only to user-selected sources; the only output is
/// DJ Rig's own virtual source, so nothing is ever sent to hardware or looped back into a selected input.
@MainActor
final class RigCoreMIDI: RigMIDIBackend {
    var onSetupChange: (@MainActor () -> Void)?
    private var client = MIDIClientRef()
    private var inputPort = MIDIPortRef()
    private var virtualSource = MIDIEndpointRef()
    private let router = RigMIDIRouter()
    private var connections: [Int32: (token: Int, endpoint: MIDIEndpointRef)] = [:]
    private var nextToken = 1

    func start() throws {
        guard client == 0 else { return }
        var status = MIDIClientCreateWithBlock("DJ Rig" as CFString, &client) { [weak self] _ in
            Task { @MainActor in self?.onSetupChange?() }
        }
        try check(status, "open the MIDI client")
        let router = router
        let name = "DJ Rig Input" as CFString
        status = MIDIInputPortCreateWithProtocol(client, name, ._1_0, &inputPort) { list, refCon in
            var words: [UInt32] = []
            for packet in list.unsafeSequence() {
                let count = min(Int(packet.pointee.wordCount), 64)
                withUnsafePointer(to: packet.pointee.words) { tuple in
                    tuple.withMemoryRebound(to: UInt32.self, capacity: 64) { base in
                        words.append(contentsOf: UnsafeBufferPointer(start: base, count: count))
                    }
                }
            }
            router.deliver(token: Int(bitPattern: refCon), words: words)
        }
        guard status == noErr else {
            stop()
            try check(status, "open the MIDI input")
            return
        }
        status = MIDISourceCreateWithProtocol(client, RigMIDIPolicy.outputName as CFString, ._1_0, &virtualSource)
        guard status == noErr else {
            stop()
            try check(status, "create the DJ Rig MIDI output")
            return
        }
    }

    func stop() {
        for source in Array(connections.keys) {
            disconnect(source)
        }
        if virtualSource != 0 {
            MIDIEndpointDispose(virtualSource)
        }
        if inputPort != 0 {
            MIDIPortDispose(inputPort)
        }
        if client != 0 {
            MIDIClientDispose(client)
        }
        virtualSource = 0
        inputPort = 0
        client = 0
    }

    func sources() -> [RigMIDISource] {
        guard client != 0 else { return [] }
        return (0 ..< MIDIGetNumberOfSources()).compactMap { index in
            let endpoint = MIDIGetSource(index)
            guard endpoint != 0, endpoint != virtualSource, let id = integer(endpoint, kMIDIPropertyUniqueID),
                  let name = string(endpoint, kMIDIPropertyDisplayName) ?? string(endpoint, kMIDIPropertyName)
            else { return nil }
            return RigMIDISource(
                id: Int32(truncatingIfNeeded: id), name: name,
                isOnline: integer(endpoint, kMIDIPropertyOffline) != 1, connectionID: endpoint
            )
        }
    }

    func connect(_ source: Int32, handler: @escaping @MainActor (RigMIDIMessage) -> Void) -> Bool {
        guard client != 0, connections[source] == nil else { return false }
        var object = MIDIObjectRef()
        var type = MIDIObjectType.other
        let found = MIDIObjectFindByUniqueID(source, &object, &type)
        guard found == noErr, type == .source, object != virtualSource else { return false }
        let token = nextToken
        nextToken += 1
        router.add(RigMIDISink(handler: handler), token: token)
        guard MIDIPortConnectSource(inputPort, object, UnsafeMutableRawPointer(bitPattern: token)) == noErr else {
            router.remove(token: token)
            return false
        }
        connections[source] = (token, object)
        return true
    }

    func disconnect(_ source: Int32) {
        guard let connection = connections.removeValue(forKey: source) else { return }
        router.remove(token: connection.token)
        MIDIPortDisconnectSource(inputPort, connection.endpoint)
    }

    func send(_ bytes: [UInt8]) -> Bool {
        guard virtualSource != 0, bytes.count == 3 else { return false }
        var word = UInt32(0x2000_0000) | UInt32(bytes[0]) << 16 | UInt32(bytes[1]) << 8 | UInt32(bytes[2])
        var storage = MIDIEventList()
        return withUnsafeMutablePointer(to: &storage) { list in
            let packet = MIDIEventListInit(list, ._1_0)
            _ = MIDIEventListAdd(list, MemoryLayout<MIDIEventList>.size, packet, 0, 1, &word)
            return MIDIReceivedEventList(virtualSource, list) == noErr
        }
    }

    private func check(_ status: OSStatus, _ action: String) throws {
        guard status != noErr else { return }
        throw RigHardwareError("Could not \(action) (CoreMIDI error \(status)).")
    }

    private func integer(_ object: MIDIObjectRef, _ property: CFString) -> Int? {
        var value: Int32 = 0
        return MIDIObjectGetIntegerProperty(object, property, &value) == noErr ? Int(value) : nil
    }

    private func string(_ object: MIDIObjectRef, _ property: CFString) -> String? {
        var value: Unmanaged<CFString>?
        guard MIDIObjectGetStringProperty(object, property, &value) == noErr else { return nil }
        return value?.takeRetainedValue() as String?
    }
}
