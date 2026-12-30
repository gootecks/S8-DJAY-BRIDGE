import AudioToolbox
import CoreAudio
import Foundation

struct AudienceDjayAudio: Equatable, Sendable {
    let main: String?
    let cue: String?
    var relaySourceUID: String?

    private static let unknown = Self(main: nil, cue: nil)

    /// A fresh read of djay's last saved setup, not its in-memory or live signal route.
    /// CoreAudio is used only to resolve and validate those saved output ports.
    static var preferences: URL {
        let domain = "com.algoriddim.djay-iphone-free"
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(
            "Library/Containers/\(domain)/Data/Library/Preferences/\(domain).plist"
        )
    }

    static func read() -> Self {
        guard let data = try? Data(contentsOf: preferences) else { return unknown }
        return decodeSaved(data, resolve: resolveOutput)
    }

    static func decodeSaved(
        _ data: Data, resolve: (String) -> (name: String, channels: Int)?
    ) -> Self {
        // djay inserts explicitly saved configurations at index zero. Older records are
        // alternatives for other device combinations, not evidence of the latest setup.
        guard let root = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let configs = root["DJAudioConfigurations"] as? [Any],
              let latest = configs.first as? [String: Any],
              integer(latest["mixerMode"]) == 0,
              integer(latest["channelConfiguration"]) == 0,
              !usesSplitOutput(latest["splitOutput"])
        else { return unknown }

        let main = port(latest["masterDevicePort"], resolve: resolve)
        let cue = port(latest["monitorDevicePort"], resolve: resolve)
        return Self(main: main?.label, cue: cue?.label, relaySourceUID: relayUID(main: main, cue: cue))
    }

    private static func relayUID(main: Port?, cue: Port?) -> String? {
        guard let main, let cue, main.uid == cue.uid,
              main.channels == 4, cue.channels == 4,
              main.name == "Traktor Kontrol S8", cue.name == main.name,
              main.offset == 0, cue.offset == 2
        else { return nil }
        return main.uid
    }

    private struct Port {
        let uid: String
        let name: String
        let channels: Int
        let offset: Int

        var label: String {
            channels == 2 ? name : "\(name) ch \(offset + 1)–\(offset + 2)"
        }
    }

    private static func port(
        _ value: Any?, resolve: (String) -> (name: String, channels: Int)?
    ) -> Port? {
        guard let port = value as? [String: Any],
              let uid = port["device"] as? String, !uid.isEmpty,
              let offset = port["channelOffset"] == nil ? 0 : integer(port["channelOffset"]),
              offset >= 0,
              let (name, channels) = resolve(uid), !name.isEmpty,
              channels >= 2, offset <= channels - 2
        else { return nil }

        return Port(uid: uid, name: name, channels: channels, offset: offset)
    }

    private static func integer(_ value: Any?) -> Int? {
        guard let number = value as? NSNumber, CFGetTypeID(number) == CFNumberGetTypeID() else { return nil }
        switch String(cString: number.objCType) {
        case "f", "d": return nil
        default: return Int(number.stringValue)
        }
    }

    private static func usesSplitOutput(_ value: Any?) -> Bool {
        guard let value else { return false }
        guard let number = value as? NSNumber, CFGetTypeID(number) == CFBooleanGetTypeID() else { return true }
        return number.boolValue
    }

    private static func resolveOutput(_ uid: String) -> (name: String, channels: Int)? {
        var uid = uid as CFString
        var address = property(kAudioHardwarePropertyTranslateUIDToDevice)
        var device = AudioDeviceID(kAudioObjectUnknown)
        let expectedSize = UInt32(MemoryLayout<AudioDeviceID>.size)
        var size = expectedSize
        let status = withUnsafePointer(to: &uid) {
            AudioObjectGetPropertyData(
                AudioObjectID(kAudioObjectSystemObject), &address, UInt32(MemoryLayout<CFString>.size),
                $0, &size, &device
            )
        }
        guard status == noErr, size == expectedSize, device != kAudioObjectUnknown,
              let channels = outputChannels(device),
              let name = deviceName(device)
        else { return nil }
        return (name, channels)
    }

    private static func deviceName(_ device: AudioDeviceID) -> String? {
        var address = property(kAudioObjectPropertyName)
        var name: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout.size(ofValue: name))
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &name) == noErr,
              let name
        else { return nil }
        return name.takeRetainedValue() as String
    }

    private static func outputChannels(_ device: AudioDeviceID) -> Int? {
        var address = property(kAudioDevicePropertyStreamConfiguration, scope: kAudioObjectPropertyScopeOutput)
        let minimumSize = UInt32(MemoryLayout<AudioBufferList>.size)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(device, &address, 0, nil, &size) == noErr, size >= minimumSize
        else { return nil }

        let capacity = Int(size)
        let storage = UnsafeMutableRawPointer.allocate(
            byteCount: capacity, alignment: MemoryLayout<AudioBufferList>.alignment
        )
        defer { storage.deallocate() }
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, storage) == noErr,
              size >= minimumSize, Int(size) <= capacity
        else { return nil }

        let list = storage.bindMemory(to: AudioBufferList.self, capacity: 1)
        let maxBuffers = 1 + Int(size - minimumSize) / MemoryLayout<AudioBuffer>.stride
        guard Int(list.pointee.mNumberBuffers) <= maxBuffers else { return nil }
        return UnsafeMutableAudioBufferListPointer(list).reduce(0) { $0 + Int($1.mNumberChannels) }
    }

    private static func property(
        _ selector: AudioObjectPropertySelector, scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal
    ) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }
}
