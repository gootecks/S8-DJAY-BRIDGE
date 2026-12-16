import AppKit
import os

/// One protected direct-file drag followed by an independent deck artwork receipt.
@MainActor
enum ProofBrowse {
    static func load(
        _ request: RigProtectedLoad.Request, readout: @escaping RigProtectedLoad.Readout,
        context: @escaping RigProtectedLoad.Context
    ) async -> RigProtectedLoad.Refusal? {
        let attempt = Attempt(request: request, readout: readout, context: context)
        return await attempt.load()
    }

    nonisolated static func refusalAfterFailure(
        _ reported: RigProtectedLoad.Refusal?, issued: Bool, contextCurrent: Bool,
        identityCurrent: Bool, expired: Bool
    ) -> RigProtectedLoad.Refusal {
        if issued || reported == .unconfirmed {
            return .unconfirmed
        }
        if !contextCurrent {
            return .changed
        }
        if !identityCurrent {
            return .identityUnverified
        }
        if expired {
            return .timedOut
        }
        return reported ?? .targetUnverified
    }

    private static let logger = Logger(subsystem: "com.gootecks.dj-rig", category: "ProtectedLoad")

    @MainActor
    private final class Attempt {
        private let request: RigProtectedLoad.Request
        private let readout: RigProtectedLoad.Readout
        private let context: RigProtectedLoad.Context
        private var issued: UInt64?

        private var now: UInt64 {
            DispatchTime.now().uptimeNanoseconds
        }

        init(
            request: RigProtectedLoad.Request, readout: @escaping RigProtectedLoad.Readout,
            context: @escaping RigProtectedLoad.Context
        ) {
            self.request = request
            self.readout = readout
            self.context = context
        }

        func load() async -> RigProtectedLoad.Refusal? {
            let limit = now + 6_000_000_000
            do {
                guard context() else { return .changed }
                let peers = try ProofPeers(deck: request.selection.deck, readout: readout)
                let djay = try await ProofDjay.prepare(peers: peers)
                let file = try await recording()
                try await dispatch(file, djay: djay, peers: peers, before: limit)
                guard let issued else { return .targetUnverified }
                try await verify(file, djay: djay, peers: peers, before: issued + 5_000_000_000)
                return nil
            } catch {
                let reported = (error as? RigProtectedLoad.Refusal) ?? (error as? ProofFailure)?.refusal
                let current = issued == nil && reported != .unconfirmed && context()
                let refusal = ProofBrowse.refusalAfterFailure(
                    reported, issued: issued != nil, contextCurrent: current,
                    identityCurrent: current && ProofFileStamp(request.url) == request.fileStamp, expired: now >= limit
                )
                let reason = String(describing: error)
                ProofBrowse.logger.error(
                    "Load refused: \(refusal.rawValue, privacy: .public) after \(reason, privacy: .public)"
                )
                return refusal
            }
        }

        private func recording() async throws -> ProofFile {
            let url = request.url
            let stamp = request.fileStamp
            return try await Task.detached(priority: .userInitiated) {
                guard ProofFileStamp(url) == stamp, let file = try? ProofFile.read(url),
                      ProofFileStamp(url) == stamp else { throw RigProtectedLoad.Refusal.identityUnverified }
                return file
            }.value
        }

        private func dispatch(
            _ file: ProofFile, djay: ProofDjay, peers: ProofPeers, before deadline: UInt64
        ) async throws {
            guard context() else { throw RigProtectedLoad.Refusal.changed }
            guard djay.focused() else { throw RigProtectedLoad.Refusal.focusChanged }
            guard djay.emptyTarget() else { throw peers.refusal() ?? RigProtectedLoad.Refusal.targetUnverified }
            guard now < deadline else { throw RigProtectedLoad.Refusal.timedOut }
            let drop = ProofDrop(djay: djay, file: file) {
                self.dropIsCurrent(djay, before: deadline)
            } willRelease: {
                guard self.dropIsCurrent(djay, before: deadline) else { return false }
                self.issued = self.now
                return true
            }
            do {
                try await drop.perform()
            } catch let failure as ProofFailure where issued == nil && failure.refusal == .targetUnverified {
                guard djay.focused() else { throw RigProtectedLoad.Refusal.focusChanged }
                if let refusal = peers.refusal() {
                    throw refusal
                }
                throw failure
            }
        }

        private func dropIsCurrent(_ djay: ProofDjay, before deadline: UInt64) -> Bool {
            context() && now < deadline && issued == nil &&
                ProofFileStamp(request.url) == request.fileStamp && djay.emptyTarget()
        }

        private func verify(
            _ file: ProofFile, djay: ProofDjay, peers: ProofPeers, before deadline: UInt64
        ) async throws {
            while !djay.pausedTarget() {
                guard now < deadline, context(), djay.focused(), let state = peers.current(),
                      state.observedPlaying != true else { throw RigProtectedLoad.Refusal.unconfirmed }
                try await Task.sleep(nanoseconds: 30_000_000)
            }
            let receipt = try await ProofArtwork(djay: djay).read(before: deadline)
            guard receipt.confirms(file, on: request.selection.deck),
                  now < deadline, context(), djay.pausedTarget()
            else {
                throw RigProtectedLoad.Refusal.unconfirmed
            }
        }
    }
}
