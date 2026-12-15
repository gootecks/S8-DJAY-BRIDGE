import Foundation

/// A MIDI channel-voice message reduced to what DJ Rig binds: notes and controllers.
struct RigMIDIMessage: Equatable {
    enum Kind: Equatable {
        case note, controller
    }

    let kind: Kind
    /// 1...16
    let channel: Int
    let number: Int
    /// 0 is release for notes and a literal zero for controllers.
    let value: Int

    /// Binding address, e.g. `midi.1.note.64`.
    var address: String {
        RigMIDIAddress.format(kind: kind, channel: channel, number: number)
    }

    /// Parses one complete 3-byte note or controller message. Other messages are ignored.
    static func parse(_ bytes: [UInt8]) -> RigMIDIMessage? {
        guard bytes.count == 3, bytes[1] < 0x80, bytes[2] < 0x80 else { return nil }
        let channel = Int(bytes[0] & 0x0F) + 1
        let number = Int(bytes[1])
        let data = Int(bytes[2])
        switch bytes[0] & 0xF0 {
        case 0x90:
            return RigMIDIMessage(kind: .note, channel: channel, number: number, value: data)
        case 0x80:
            return RigMIDIMessage(kind: .note, channel: channel, number: number, value: 0)
        case 0xB0:
            return RigMIDIMessage(kind: .controller, channel: channel, number: number, value: data)
        default:
            return nil
        }
    }

    /// Parses Universal MIDI Packet words, as delivered for the MIDI 1.0 protocol.
    /// Only MIDI 1.0 channel-voice words are decoded; longer packets are skipped by their size.
    static func parse(words: [UInt32]) -> [RigMIDIMessage] {
        var result: [RigMIDIMessage] = []
        var index = 0
        while index < words.count {
            let word = words[index]
            let type = Int(word >> 28)
            if type == 2, let message = parse([
                UInt8((word >> 16) & 0xFF), UInt8((word >> 8) & 0xFF), UInt8(word & 0xFF)
            ]) {
                result.append(message)
            }
            index += wordCount(messageType: type)
        }
        return result
    }

    private static func wordCount(messageType: Int) -> Int {
        switch messageType {
        case 0 ... 2, 6, 7: 1
        case 3, 4, 8 ... 0xA: 2
        case 0xB, 0xC: 3
        default: 4
        }
    }
}

/// Parsing and formatting for `midi.CHANNEL.note.NUMBER` and `midi.CHANNEL.cc.NUMBER`.
enum RigMIDIAddress {
    static func format(kind: RigMIDIMessage.Kind, channel: Int, number: Int) -> String {
        "midi.\(channel).\(kind == .note ? "note" : "cc").\(number)"
    }

    struct Parsed: Equatable {
        let kind: RigMIDIMessage.Kind
        let channel: Int
        let number: Int
    }

    static func parse(_ address: String) -> Parsed? {
        let parts = address.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4, parts[0] == "midi",
              let channel = Int(parts[1]), (1 ... 16).contains(channel),
              let number = Int(parts[3]), (0 ... 127).contains(number)
        else { return nil }
        switch parts[2] {
        case "note": return Parsed(kind: .note, channel: channel, number: number)
        case "cc": return Parsed(kind: .controller, channel: channel, number: number)
        default: return nil
        }
    }

    /// Raw bytes for an outgoing address and value (0...127); nil for any other address or value.
    static func bytes(for address: String, value: Int) -> [UInt8]? {
        guard let parsed = parse(address), (0 ... 127).contains(value) else { return nil }
        let channel = UInt8(parsed.channel - 1)
        switch parsed.kind {
        case .note:
            // Value 0 is a release, sent as note-off so receivers see a real release.
            return [(value == 0 ? 0x80 : 0x90) | channel, UInt8(parsed.number), UInt8(value)]
        case .controller:
            return [0xB0 | channel, UInt8(parsed.number), UInt8(value)]
        }
    }
}

struct RigMIDISource: Equatable, Identifiable {
    let id: Int32
    let name: String
    let isOnline: Bool
    /// Process-local endpoint reference; a re-plug can reuse the persistent `id` with a new reference.
    var connectionID: UInt32?

    /// Endpoints DJ Rig must never open: the S8, Native Instruments software, the bridge's own
    /// ports and DJ Rig's output. Opening another client's source is read-only in CoreMIDI, but these
    /// carry the primary performance path and are excluded by policy.
    var protectionReason: String? {
        let lowered = name.lowercased()
        return RigMIDIPolicy.reservedMarkers.contains { lowered.contains($0) }
            ? "Reserved for the primary controller path." : nil
    }
}

enum RigMIDIPolicy {
    static let outputName = "DJ Rig Controls"
    static let reservedMarkers = [
        "kontrol", "traktor", "native instruments", "nihardware", "s8 bridge", outputName.lowercased()
    ]
}

/// Live or fake MIDI access. All members are called on the main actor; handlers are invoked there too.
@MainActor
protocol RigMIDIBackend: AnyObject {
    /// Called when CoreMIDI's endpoint setup changes (devices added, removed or going offline).
    var onSetupChange: (@MainActor () -> Void)? { get set }
    /// Opens the client, the input port and DJ Rig's own virtual output.
    func start() throws
    /// Disconnects every source, removes the virtual output and disposes the client.
    func stop()
    func sources() -> [RigMIDISource]
    /// Input-only connection. Returns false if the source cannot be connected.
    func connect(_ source: Int32, handler: @escaping @MainActor (RigMIDIMessage) -> Void) -> Bool
    func disconnect(_ source: Int32)
    /// Sends only through DJ Rig's own virtual source.
    func send(_ bytes: [UInt8]) -> Bool
}
