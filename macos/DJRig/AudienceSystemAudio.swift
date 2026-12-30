import CoreAudio
import Foundation

struct AudienceAudioDevice: Equatable, Sendable {
    let uid: String
    let name: String
    let isAirPlay: Bool
    var isBuiltIn = false
}

struct AudienceRelayMacOutputs: Equatable, Sendable {
    let media: AudienceAudioDevice?
    let alerts: AudienceAudioDevice?

    static func read() -> Self {
        Self(
            media: currentAudioDevice(),
            alerts: currentAudioDevice(audioPropertyAddress(kAudioHardwarePropertyDefaultSystemOutputDevice))
        )
    }

    var denial: String? {
        guard let media, let alerts else { return "Could not verify the Mac’s media and alert outputs." }
        if media.isAirPlay || alerts.isAirPlay {
            return "Mac audio is also routed to AirPlay. Finder previews and alerts can leak. "
                + "Choose this Mac’s built-in speakers for media and alerts."
        }
        guard media.isBuiltIn, alerts.isBuiltIn else {
            return "For a private relay, set the Mac’s media and alert outputs to built-in audio."
        }
        return nil
    }
}

@MainActor
final class AudienceSystemAudio {
    private var listener: DefaultOutputListener?

    func refresh(_ update: @escaping @MainActor (AudienceAudioDevice?) -> Void) {
        if listener == nil {
            listener = DefaultOutputListener(update)
        }
        guard let listener else {
            update(nil)
            return
        }
        listener.refresh()
    }

    func stop() {
        listener = nil
    }
}

private let audioSystemObject = AudioObjectID(kAudioObjectSystemObject)
private let defaultOutputAddress = audioPropertyAddress(kAudioHardwarePropertyDefaultOutputDevice)
private let audioReadQueue = DispatchQueue(label: "DJRig.AudienceSystemAudio", qos: .utility)

private final class DefaultOutputListener {
    // CoreAudio removal requires the same Objective-C block used to register.
    private typealias Block = @convention(block) (UInt32, UnsafePointer<AudioObjectPropertyAddress>) -> Void
    private var block: Block?
    private let update: @MainActor (AudienceAudioDevice?) -> Void
    private lazy var sample = makeSampler()

    init?(_ update: @escaping @MainActor (AudienceAudioDevice?) -> Void) {
        self.update = update
        let sample = sample
        let block: Block = { _, _ in sample() }
        var address = defaultOutputAddress
        guard AudioObjectAddPropertyListenerBlock(audioSystemObject, &address, audioReadQueue, block) == noErr else {
            return nil
        }
        self.block = block
    }

    func refresh() {
        audioReadQueue.async(execute: sample)
    }

    private func makeSampler() -> @Sendable () -> Void {
        let deliver: @MainActor @Sendable (AudienceAudioDevice?) -> Void = { [weak self] in self?.update($0) }
        return {
            let device = currentAudioDevice()
            // Drop notifications already queued when the listener was removed.
            DispatchQueue.main.async { deliver(device) }
        }
    }

    deinit {
        guard let block else { return }
        var address = defaultOutputAddress
        AudioObjectRemovePropertyListenerBlock(audioSystemObject, &address, audioReadQueue, block)
    }
}

private func currentAudioDevice(
    _ outputAddress: AudioObjectPropertyAddress = defaultOutputAddress
) -> AudienceAudioDevice? {
    var deviceID = AudioObjectID(kAudioObjectUnknown)
    var transport = UInt32(kAudioDeviceTransportTypeUnknown)
    guard readAudioProperty(audioSystemObject, outputAddress, into: &deviceID),
          deviceID != kAudioObjectUnknown,
          readAudioProperty(deviceID, audioPropertyAddress(kAudioDevicePropertyTransportType), into: &transport),
          transport != kAudioDeviceTransportTypeUnknown,
          let uid = readAudioString(deviceID, kAudioDevicePropertyDeviceUID), !uid.isEmpty,
          let name = readAudioString(deviceID, kAudioObjectPropertyName), !name.isEmpty
    else { return nil }
    return AudienceAudioDevice(
        uid: uid, name: name, isAirPlay: transport == kAudioDeviceTransportTypeAirPlay,
        isBuiltIn: transport == kAudioDeviceTransportTypeBuiltIn
    )
}

private func audioPropertyAddress(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
    AudioObjectPropertyAddress(
        mSelector: selector,
        mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain
    )
}

private func readAudioProperty<Value>(
    _ object: AudioObjectID, _ address: AudioObjectPropertyAddress, into value: inout Value
) -> Bool {
    var address = address
    let expectedSize = UInt32(MemoryLayout<Value>.size)
    var size = expectedSize
    let status = withUnsafeMutablePointer(to: &value) {
        AudioObjectGetPropertyData(object, &address, 0, nil, &size, $0)
    }
    return status == noErr && size == expectedSize
}

private func readAudioString(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
    var value: Unmanaged<CFString>?
    guard readAudioProperty(object, audioPropertyAddress(selector), into: &value), let value else { return nil }
    return value.takeRetainedValue() as String
}
