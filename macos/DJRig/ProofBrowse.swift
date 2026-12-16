import Foundation
import os
import S8Views

@MainActor
final class ProofBrowse {
    typealias Refusal = RigProtectedLoad.Refusal
    private let table = ProofTable()
    private var sync: Task<Void, Never>?
    private var syncSide: PanelSide?
    private let send: (Int) -> Bool
    private let logger = Logger(subsystem: "com.gootecks.dj-rig", category: "ProtectedLoad")

    init(send: @escaping (Int) -> Bool) {
        self.send = send
    }

    func select(_ track: BrowserTrack?, on side: PanelSide) {
        guard track != nil || syncSide == side else { return }
        sync?.cancel()
        syncSide = side
        guard let track, let identity = ProofIdentity(track) else { return }
        sync = Task { [table] in await table.synchronize(identity) }
    }

    func load(
        _ request: RigProtectedLoad.Request, readout: @escaping RigProtectedLoad.Readout,
        context: @escaping RigProtectedLoad.Context
    ) async -> Refusal? {
        sync?.cancel()
        let deck = request.selection.deck
        let deadline = DispatchTime.now() + .seconds(6)
        do {
            guard context() else { throw Refusal.changed }
            let peers = try ProofPeers(deck: deck, readout: readout)
            guard let identity = ProofIdentity(request.track) else { throw Refusal.identityUnverified }
            let djay = try ProofDjay.prepare(deck: deck)
            guard djay.emptyTarget() else { throw Refusal.targetUnverified }
            guard await table.selected(identity) else { throw Refusal.selectionMismatch }
            guard djay.emptyTarget() else { throw Refusal.targetUnverified }
            guard await table.stillSelected(), djay.focused() else { throw Refusal.focusChanged }
            guard DispatchTime.now() < deadline else { throw Refusal.timedOut }
            try await dispatch(request, peers: peers, context: context)
            return nil
        } catch {
            let reason = error as? Refusal ?? .unconfirmed
            logger.error("Deck \(deck) load refused: \(reason.rawValue, privacy: .public)")
            return reason
        }
    }

    func dispatch(
        _ request: RigProtectedLoad.Request, peers: ProofPeers, context: RigProtectedLoad.Context,
        now: () -> DispatchTime = { .now() },
        nextPoll: () async throws -> Void = { try await Task.sleep(nanoseconds: 30_000_000) }
    ) async throws {
        guard context(), !Task.isCancelled, request.selection.deck == peers.deck else { throw Refusal.changed }
        guard ProofFileStamp(request.url) == request.fileStamp else { throw Refusal.identityUnverified }
        if let refusal = peers.refusal() {
            throw refusal
        }
        let deadline = now() + .seconds(5)
        guard send(peers.deck) else { throw Refusal.bridgeUnavailable }
        while now() < deadline, context(), !Task.isCancelled {
            switch peers.receipt(for: request.track) {
            case .conflict: throw Refusal.unconfirmed
            case .pending: try await nextPoll()
            case .confirmed:
                guard now() < deadline, ProofFileStamp(request.url) == request.fileStamp else {
                    throw Refusal.unconfirmed
                }
                return
            }
        }
        throw Refusal.unconfirmed
    }
}
