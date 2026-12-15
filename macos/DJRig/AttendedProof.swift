#if DEBUG
    import AppKit

    /// An isolated Mac rehearsal. No production model, hardware, MIDI or fallback route.
    @MainActor
    final class AttendedProof {
        private let browse: ProofBrowse
        private let reference: URL
        private let evidence: URL
        private let feed = RigFeed()
        private var issued: UInt64?
        private var pressed: UInt64 = 0
        private var deadline: UInt64 {
            (issued ?? 0) + 5_000_000_000
        }

        private var now: UInt64 {
            DispatchTime.now().uptimeNanoseconds
        }

        static func start(_ app: NSApplication) {
            app.setActivationPolicy(.accessory)
            Task { @MainActor in
                do {
                    let trial = try AttendedProof()
                    await trial.run()
                } catch {
                    print("blocked: \(error)")
                    exit(2)
                }
            }
            app.run()
        }

        private init() throws {
            let args = CommandLine.arguments
            guard args.count == 5 else { throw ProofFailure("Expected media folder, hover PNG and new output folder") }
            browse = try ProofBrowse(folder: URL(fileURLWithPath: args[2]))
            reference = URL(fileURLWithPath: args[3])
            evidence = URL(fileURLWithPath: args[4])
            try FileManager.default.createDirectory(at: evidence, withIntermediateDirectories: false)
        }

        private func report(_ message: String) {
            print(message)
            fflush(stdout)
        }

        private func run() async {
            feed.start()
            let status: String
            let code: Int32
            do {
                try await perform()
                status = "Verified exact file · Deck B paused"
                code = 0
            } catch {
                status = issued == nil ? "Blocked · no load" : "Uncertain · do not retry"
                code = issued == nil ? 2 : 3
                report("\(error)")
            }
            feed.stop()
            report(status)
            browse.status(status)
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            browse.close()
            exit(code)
        }

        private func perform() async throws {
            let limit = now + 4_000_000_000
            while now < limit, (try? ProofPeers(feed)) == nil {
                try await Task.sleep(nanoseconds: 40_000_000)
            }
            let peers = try ProofPeers(feed)
            let djay = try await ProofDjay.prepare(peers: peers)
            try await browse.show()
            guard djay.emptyB() else { throw ProofFailure("Initial Deck B or focus check failed") }
            let selection = try await confirm(djay)
            let record = ProofRecord(selection: selection, djay: djay, peers: peers, directory: evidence)
            guard valid(selection, djay) else { throw ProofFailure("Confirmation no longer safe") }
            try record.confirm()
            let drop = ProofDrop(djay: djay, selection: selection, reference: reference) {
                self.valid(selection, djay)
            } willRelease: { payload in
                guard self.issued == nil, payload == selection.file, self.valid(selection, djay) else { return false }
                do {
                    try record.arm(payload)
                } catch {
                    self.report("Cannot record handoff: \(error)")
                    return false
                }
                guard djay.focused(), peers.safeToLoad() else { return false }
                self.issued = self.now
                return true
            }
            try await drop.perform()
            guard let issued else { throw ProofFailure("No witnessed dispatch") }
            report("Released once · press to release \((issued - pressed) / 1_000_000) ms")
            try await observe(djay, peers, selection, record, issued)
        }

        private func observe(
            _ djay: ProofDjay, _ peers: ProofPeers, _ selection: ProofSelection,
            _ record: ProofRecord, _ issued: UInt64
        ) async throws {
            while !djay.pausedB() {
                guard now < deadline else { throw ProofFailure("Deck B pause deadline expired") }
                guard djay.focused() else { throw ProofFailure("Lost djay focus after dispatch") }
                guard let state = peers.current() else { throw ProofFailure("Peer change or observer loss") }
                guard state.observedPlaying != true else { throw ProofFailure("Deck B playing") }
                try await Task.sleep(nanoseconds: 30_000_000)
            }
            guard now < deadline else { throw ProofFailure("Late pause observation") }
            report("Observed paused B · \((now - issued) / 1_000_000) ms after release")
            let receipt = try await ProofArtwork(djay: djay).read(before: deadline)
            guard receipt.file == selection.file, receipt.sequence > 0,
                  receipt.before >= 0, receipt.after > receipt.before,
                  try browse.current() == selection, djay.pausedB(), peers.loadedAndPaused()
            else {
                throw ProofFailure("Deck artwork, source or final state mismatch")
            }
            let end = now
            guard end < deadline else { throw ProofFailure("Late artwork receipt") }
            try record.complete(receipt, elapsed: (end - issued) / 1_000_000)
            report("Receipt · release \((end - issued) / 1_000_000) ms · press \((end - pressed) / 1_000_000) ms")
        }

        private func valid(_ selection: ProofSelection, _ djay: ProofDjay) -> Bool {
            issued == nil && (try? browse.current()) == selection && djay.emptyB()
        }

        /// Require EOF after one press, before preparing a drag. No queued edge can trigger a second action.
        private func confirm(_ djay: ProofDjay) async throws -> ProofSelection {
            guard fcntl(STDIN_FILENO, F_SETFL, O_NONBLOCK) == 0 else { throw ProofFailure("No input stream") }
            var input = [UInt8](), byte: UInt8 = 0
            var selection: ProofSelection?
            let limit = now + 30_000_000_000
            report("Ready · right Browse")
            repeat {
                let count = Darwin.read(STDIN_FILENO, &byte, 1)
                if count == 0 {
                    guard input.isEmpty, let selection else { throw ProofFailure("Incomplete confirmation") }
                    return selection
                }
                if count < 0 {
                    guard errno == EAGAIN, djay.focused() else { throw ProofFailure("Input or focus lost") }
                    try await Task.sleep(nanoseconds: 20_000_000)
                } else if selection != nil || input.count >= 128 {
                    throw ProofFailure("Unexpected input")
                } else if byte == 10 {
                    guard let line = String(bytes: input, encoding: .utf8) else { throw ProofFailure("Invalid event") }
                    input.removeAll(keepingCapacity: true)
                    pressed = now
                    selection = try browse.handle(line)
                    if selection == nil {
                        try await Task.sleep(nanoseconds: 100_000_000)
                        try report("Displayed · \(browse.current().file.url.lastPathComponent)")
                    }
                } else {
                    input.append(byte)
                }
            } while now < limit
            throw ProofFailure("Confirmation expired")
        }
    }
#endif
