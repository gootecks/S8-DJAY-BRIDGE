import Foundation

/// Operator-supplied bindings, separate from the producer's frames and the extrema exports.
struct LiveWaveformProofs {
    private struct Manifest: Decodable {
        let version: Int
        let bindings: [Binding]
    }

    private struct Binding: Decodable {
        let sessionId: String
        let deck: Int
        let loadGeneration: UInt64
        let trackId: String
        let recordingId: String
        let digest: String
        let deckDurationSeconds: Double
        let originSeconds: Double
        let tiles: [String]

        var load: WaveformLoadKey {
            WaveformLoadKey(sessionId: sessionId, deck: deck, loadGeneration: loadGeneration)
        }

        var valid: Bool {
            isLowercaseHex(sessionId, length: 32) && (1 ... 4).contains(deck) && !trackId.isEmpty
                && recordingId == trackId && isLowercaseHex(digest, length: 64) && originSeconds == 0
                && deckDurationSeconds.isFinite && deckDurationSeconds > 0
                && (1 ... 256).contains(tiles.count) && Set(tiles).count == tiles.count
        }

        func tile(_ path: String, directory: URL) throws -> WaveformTile {
            let components = path.split(separator: "/", omittingEmptySubsequences: false)
            guard !components.contains(where: { $0.isEmpty || $0 == "." || $0 == ".." }) else {
                throw ProofError.invalid
            }
            let location = directory.appendingPathComponent(path).resolvingSymlinksInPath()
            guard location.pathComponents.starts(with: directory.pathComponents) else { throw ProofError.invalid }
            let tile = try WaveformTile.decode(readProofFile(location))
            guard tile.matches(
                      session: sessionId, generation: loadGeneration, recordingId: recordingId, digest: digest
                  ),
                  let duration = tile.duration, matchingWaveformDuration(duration, deckDurationSeconds)
            else {
                throw ProofError.invalid
            }
            return tile
        }
    }

    private struct Entry {
        let track: String
        let duration: Double
        let tiles: [WaveformTile]
    }

    private var entries: [WaveformLoadKey: Entry] = [:]

    init() {}

    init(url: URL) throws {
        let manifest = try waveformDecoder().decode(Manifest.self, from: readProofFile(url))
        guard manifest.version == 1, manifest.bindings.count <= 32,
              manifest.bindings.reduce(0, { $0 + $1.tiles.count }) <= 1024 else { throw ProofError.invalid }
        let directory = url.deletingLastPathComponent().resolvingSymlinksInPath()
        for binding in manifest.bindings {
            guard binding.valid, entries[binding.load] == nil else { throw ProofError.invalid }
            let decoded = try binding.tiles.map { try binding.tile($0, directory: directory) }
            guard let tiles = WaveformTile.orderedBundle(decoded) else { throw ProofError.invalid }
            entries[binding.load] = Entry(track: binding.trackId, duration: binding.deckDurationSeconds, tiles: tiles)
        }
    }

    func tiles(for reading: LiveWaveformReading) -> [WaveformTile] {
        guard let key = reading.proofKey, let entry = entries[key.load], entry.track == key.trackId,
              let total = reading.snapshot.total, matchingWaveformDuration(total, entry.duration),
              let duration = entry.tiles.first?.duration, matchingWaveformDuration(duration, total)
        else { return [] }
        return entry.tiles
    }
}

private enum ProofError: Error { case invalid }

private func readProofFile(_ url: URL) throws -> Data {
    let limit = 128 * 1024
    let values = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
    guard values.isRegularFile == true, let size = values.fileSize, size <= limit else { throw ProofError.invalid }
    let file = try FileHandle(forReadingFrom: url)
    defer { try? file.close() }
    guard let data = try file.read(upToCount: limit + 1), data.count <= limit else { throw ProofError.invalid }
    return data
}

package struct FileRevision: Equatable, Sendable {
    let inode: UInt64?
    let size: Int?
    let modified: Date?

    package init?(url: URL) {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path) else { return nil }
        inode = (attributes[.systemFileNumber] as? NSNumber)?.uint64Value
        size = attributes[.size] as? Int
        modified = attributes[.modificationDate] as? Date
    }
}

/// A manifest replacement is the commit point for previously exported, immutable tile files.
/// The timer, reads and validation happen off both the WebSocket and render queues.
package final class LiveWaveformProofCache: @unchecked Sendable {
    private let timer: DispatchSourceTimer
    private let lock = NSLock()
    private var observed: FileRevision?
    private var proofs = LiveWaveformProofs()
    private var revision: UInt64 = 0

    package init(url: URL) {
        timer = DispatchSource.makeTimerSource(queue: DispatchQueue(label: "s8-preview.waveform.proofs", qos: .utility))
        timer.schedule(deadline: .now(), repeating: .milliseconds(500), leeway: .milliseconds(50))
        timer.setEventHandler { [weak self] in self?.refresh(url: url) }
        timer.resume()
    }

    deinit { timer.cancel() }

    private func refresh(url: URL) {
        let stamp = FileRevision(url: url)
        guard observed != stamp else { return }
        observed = stamp
        guard let stamp else {
            publish(LiveWaveformProofs())
            return
        }
        let loaded = try? LiveWaveformProofs(url: url)
        if loaded == nil {
            FileHandle.standardError.write(Data("Waveform proof unavailable; displaying timing only.\n".utf8))
        }
        // Publish once per commit, never a transient timing-only frame between two valid proofs.
        publish(stamp == FileRevision(url: url) ? loaded ?? LiveWaveformProofs() : LiveWaveformProofs())
    }

    private func publish(_ loaded: LiveWaveformProofs) {
        lock.lock()
        proofs = loaded
        revision &+= 1
        lock.unlock()
    }

    package func latest(for reading: LiveWaveformReading) -> (revision: UInt64, tiles: [WaveformTile]) {
        lock.lock()
        defer { lock.unlock() }
        return (revision, proofs.tiles(for: reading))
    }
}
