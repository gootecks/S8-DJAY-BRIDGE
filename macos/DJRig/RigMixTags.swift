import Foundation
import OSLog

/// Pending requests belong to one socket. Never queue or repeat a press across connections.
struct RigMixTags {
    private static let acknowledgementWindow = 5000.0
    private static let logger = Logger(subsystem: "com.gootecks.dj-rig", category: "MixTag")
    private var pending: [String: Pending] = [:]

    private struct Pending {
        let sessionID: String
        let requestedAt: Double
        let didStore: @Sendable (UInt64) -> Void
    }

    static func logConfirmation(_ tagID: UInt64) {
        logger.notice("djaykit stored mix tag \(tagID, privacy: .public)")
    }

    mutating func request(
        sessionID: String, at now: Double, didStore: @escaping @Sendable (UInt64) -> Void
    ) -> (id: String, message: String) {
        pending = pending.filter { now - $0.value.requestedAt < Self.acknowledgementWindow }
        let id = UUID().uuidString
        pending[id] = Pending(sessionID: sessionID, requestedAt: now, didStore: didStore)
        return (id, #"{"schema":"deck-state/2","type":"tag","request_id":"\#(id)"}"#)
    }

    mutating func confirm(_ frame: HubFrame, sessionID: String?, at now: Double) {
        guard case let .tagAck(id, tagID, timing) = frame.payload, let request = pending[id],
              timing.sessionId == sessionID, timing.sessionId == request.sessionID,
              timing.published >= request.requestedAt, now - request.requestedAt < Self.acknowledgementWindow
        else { return }
        discard(id)
        request.didStore(tagID)
    }

    mutating func discard(_ id: String) {
        pending.removeValue(forKey: id)
    }
}
