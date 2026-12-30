import Foundation

extension AudienceManager {
    var relayReceiver: String? {
        guard let display, let destination = output.relayDisplay(display) else { return nil }
        return AudienceRelayRequest.receiverName(destination.name)
    }

    var relayDenial: String? {
        if #unavailable(macOS 14.2) {
            return "Master audio relay requires macOS 14.2 or newer."
        }
        if systemAudioDevice?.isAirPlay == true {
            return "Mac audio also goes to AirPlay. Finder previews can leak. Choose this Mac’s built-in audio."
        }
        if locked {
            return "Unlock Performance Lock in Devices before starting audio."
        }
        guard armed, relayReceiver != nil else { return "Arm a unique extended AirPlay display first." }
        guard !cutActive, mode != .blackout else { return "Select and show a scene other than Black first." }
        guard savedDjayAudio?.relaySourceUID != nil else {
            return "Refresh after saving wired S8 Main 1–2 and Cue 3–4 in djay."
        }
        guard systemAudioDevice?.isBuiltIn == true else { return "Set the Mac’s default output to built-in audio." }
        return nil
    }

    var relayRequest: AudienceRelayRequest? {
        guard relayDenial == nil, let display, let receiver = relayReceiver,
              let uid = savedDjayAudio?.relaySourceUID, let macOutput = systemAudioDevice
        else { return nil }
        return AudienceRelayRequest(displayID: display, receiver: receiver, sourceUID: uid, macOutput: macOutput)
    }

    func checkRelayDisplay() {
        if let request = relay.request, relayRequest != request {
            relay.stop(fault: "The AirPlay display changed. Select and confirm it again.")
        }
    }

    func startRelay(confirmed: AudienceRelayRequest) {
        relay.start(confirmed: confirmed) { [weak self] in self?.relayRequest }
    }
}
