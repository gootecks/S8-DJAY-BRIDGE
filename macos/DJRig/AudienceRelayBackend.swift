import Foundation
import RigAudioRelay

struct AudienceRelayBackend: Sendable {
    var audit: @Sendable (AudienceRelayRequest, Bool) -> String?
    var start: @Sendable (AudienceRelayRequest) -> String?
    var poll: @Sendable () -> AudienceRelaySample
    var stop: @Sendable () -> Void

    static func live() -> Self {
        let audit = AudienceRelayAudit()
        return Self(
            audit: { request, starting in audit.check(request, starting) },
            start: { request in
                request.receiver.withCString { receiver in
                    request.sourceUID.withCString { source in
                        rigRelayStart(receiver, source).map { String(cString: $0) }
                    }
                }
            },
            poll: {
                // Native polling leaves stats untouched while it waits for the first tap buffer.
                var stats = RigRelayStats(underrunFrames: 0, overrunFrames: 0, latencyMS: .nan)
                if let error = rigRelayPoll(&stats) {
                    return .fault(String(cString: error))
                }
                return .health(AudienceRelayHealth(
                    underruns: stats.underrunFrames, overruns: stats.overrunFrames, latencyMS: stats.latencyMS
                ))
            },
            stop: { rigRelayStop() }
        )
    }
}

/// Only the relay's serial queue accesses the file fingerprint and audited route.
private final class AudienceRelayAudit: @unchecked Sendable {
    private struct Stamp: Equatable {
        let modification: Date
        let bytes: UInt64
        let inode: UInt64

        init?() {
            guard let attrs = try? FileManager.default.attributesOfItem(atPath: AudienceDjayAudio.preferences.path),
                  let modification = attrs[.modificationDate] as? Date,
                  let size = attrs[.size] as? NSNumber,
                  let inode = attrs[.systemFileNumber] as? NSNumber
            else { return nil }
            self.modification = modification
            bytes = size.uint64Value
            self.inode = inode.uint64Value
        }
    }

    private var stamp: Stamp?
    private var uid: String?
    private var outputs: AudienceRelayMacOutputs?

    func check(_ request: AudienceRelayRequest, _ starting: Bool) -> String? {
        let currentOutputs = AudienceRelayMacOutputs.read()
        if let denial = currentOutputs.denial {
            return denial
        }
        guard currentOutputs.media == request.macOutput,
              starting || outputs == currentOutputs else { return "The Mac’s audio output changed." }
        outputs = currentOutputs

        guard let currentStamp = Stamp() else { return "djay’s saved audio route is unavailable." }
        if starting || currentStamp != stamp {
            uid = AudienceDjayAudio.read().relaySourceUID
            guard Stamp() == currentStamp else { return "djay’s saved audio route changed while reading it." }
            stamp = currentStamp
        }
        guard uid == request.sourceUID else { return "djay’s saved S8 Main/Cue route changed or is unavailable." }
        return nil
    }
}
