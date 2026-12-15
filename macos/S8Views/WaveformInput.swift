import Foundation

package struct WaveformSnapshot: Decodable, Equatable {
    enum State: String, Decodable {
        case unknown, unloaded, paused, playing, stale
    }

    enum Identity: String, Decodable {
        case missing, unmatched, ambiguous, resolved
    }

    private struct Recording: Decodable, Equatable {
        let recordingId: String
        let digest: String
    }

    private let schema: String
    private let type: String
    private let deck: Int
    private let sessionId: String
    private let sequence: UInt64
    private let loadGeneration: UInt64
    private let time: Double?
    private let duration: Double?
    private let identity: Identity
    private let trackId: String?
    private var recording: Recording?
    private let zoomSeconds: Double?
    let state: State

    init(
        liveDeck deck: Int, state: State, time: Double? = nil, duration: Double? = nil,
        identity: Identity = .missing
    ) {
        schema = "deck-state/2"
        type = "deck"
        self.deck = deck
        sessionId = ""
        sequence = 0
        loadGeneration = 0
        self.time = time
        self.duration = duration
        self.identity = identity
        trackId = nil
        recording = nil
        zoomSeconds = nil
        self.state = state
    }

    package static func decode(_ data: Data) throws -> (snapshots: [Self], replay: Bool) {
        let input = try waveformDecoder().decode(Replay.self, from: data)
        guard !input.snapshots.isEmpty, input.snapshots.allSatisfy(\.valid) else {
            throw WaveformInputError.invalidSnapshots
        }
        return (withoutConflictingRecordings(input.snapshots), input.isArray)
    }

    private struct Load: Hashable {
        let session: String
        let deck: Int
        let generation: UInt64
    }

    private var load: Load {
        Load(session: sessionId, deck: deck, generation: loadGeneration)
    }

    private static func withoutConflictingRecordings(_ snapshots: [Self]) -> [Self] {
        var tracks: [Load: String] = [:]
        var digests: [Load: String] = [:]
        var conflicts: Set<Load> = []
        for snapshot in snapshots where snapshot.identity == .resolved {
            guard let id = snapshot.trackId, !id.isEmpty else { continue }
            let load = snapshot.load
            if let previous = tracks.updateValue(id, forKey: load), previous != id {
                conflicts.insert(load)
            }
            guard let recording = snapshot.recording, recording.recordingId == id else { continue }
            let digest = recording.digest
            if let previous = digests.updateValue(digest, forKey: load), previous != digest {
                conflicts.insert(load)
            }
        }
        guard !conflicts.isEmpty else { return snapshots }
        var cleaned = snapshots
        for index in cleaned.indices where conflicts.contains(cleaned[index].load) {
            cleaned[index].recording = nil
        }
        return cleaned
    }

    private var valid: Bool {
        schema == "deck-state/2" && type == "deck" && (1 ... 4).contains(deck) && !sessionId.isEmpty
            && zoomSeconds.map { Self.zoomRange.contains($0) } != false
    }

    package static let zoomRange = 0.25 ... 120.0

    package var side: PanelSide {
        deck.isMultiple(of: 2) ? .right : .left
    }

    var letter: String {
        ["A", "B", "C", "D"][deck - 1]
    }

    private var hasCurrentLoad: Bool {
        state == .paused || state == .playing || (state == .unknown && sessionId.isEmpty)
    }

    var total: Double? {
        guard hasCurrentLoad, let duration, duration > 0, duration < Double(Int.max) else { return nil }
        return duration
    }

    var elapsed: Double? {
        guard hasCurrentLoad, let time, time >= 0, time < Double(Int.max),
              total.map({ time <= $0 }) != false else { return nil }
        return time
    }

    var progress: Double? {
        guard let total, let elapsed else { return nil }
        return elapsed / total
    }

    func viewport(seconds: Double) -> Range<Double>? {
        guard let elapsed else { return nil }
        let half = (zoomSeconds ?? seconds) / 2
        guard elapsed - half < elapsed + half else { return nil }
        return elapsed - half ..< elapsed + half
    }

    func matches(_ tile: WaveformTile) -> Bool {
        guard progress != nil, let total, identity == .resolved,
              let recording, recording.recordingId == trackId,
              tile.matches(session: sessionId, generation: loadGeneration,
                           recordingId: recording.recordingId, digest: recording.digest),
              let decodedDuration = tile.duration
        else { return false }
        return matchingWaveformDuration(decodedDuration, total)
    }

    var fallback: String {
        switch state {
        case .unknown: return elapsed == nil ? "Waiting for deck state" : "No verified waveform"
        case .unloaded: return "No track loaded"
        case .stale: return "Timing feed stale"
        case .paused, .playing:
            if elapsed == nil {
                return "Position unknown"
            }
            if identity == .ambiguous {
                return "Ambiguous recording"
            }
            return "No verified waveform"
        }
    }

    private struct Replay: Decodable {
        let snapshots: [WaveformSnapshot]
        let isArray: Bool

        init(from decoder: Decoder) throws {
            if var array = try? decoder.unkeyedContainer() {
                isArray = true
                var snapshots: [WaveformSnapshot] = []
                while !array.isAtEnd {
                    try snapshots.append(array.decode(WaveformSnapshot.self))
                }
                self.snapshots = snapshots
            } else {
                isArray = false
                snapshots = try [WaveformSnapshot(from: decoder)]
            }
        }
    }
}

package struct WaveformTile: Decodable {
    struct Peak: Decodable, Equatable {
        let minimum: Int16
        let maximum: Int16

        init(from decoder: Decoder) throws {
            var pair = try decoder.unkeyedContainer()
            minimum = try pair.decode(Int16.self)
            maximum = try pair.decode(Int16.self)
            guard pair.isAtEnd, minimum <= maximum else { throw WaveformInputError.invalidTile }
        }
    }

    struct Zoom: Decodable {
        let originFrame: Int
        let strideFrames: Int
        let extrema: [Peak?]

        func endFrame() -> Int? {
            guard strideFrames >= 256, strideFrames.nonzeroBitCount == 1,
                  originFrame.isMultiple(of: strideFrames), extrema.count == Metrics.width
            else { return nil }
            let (span, spanOverflow) = strideFrames.multipliedReportingOverflow(by: extrema.count)
            let (end, endOverflow) = originFrame.addingReportingOverflow(span)
            return spanOverflow || endOverflow ? nil : end
        }
    }

    private enum Status: String, Decodable { case available, unavailable }

    private let version: Int
    private let recordingId: String
    private let sessionId: String
    private let generation: UInt64
    private let status: Status
    private let digest: String?
    let sampleRate: Int?
    let frameCount: Int?
    let overview: [Peak?]?
    let zoom: Zoom?

    package static func decode(_ data: Data) throws -> Self {
        let tile = try waveformDecoder().decode(Self.self, from: data)
        guard tile.valid else { throw WaveformInputError.invalidTile }
        return tile
    }

    private var valid: Bool {
        guard version == 1, !recordingId.isEmpty, !sessionId.isEmpty else { return false }
        if status == .unavailable {
            return true
        }
        guard let digest, digest.utf8.count == 64,
              digest.utf8.allSatisfy({ (48 ... 57).contains($0) || (97 ... 102).contains($0) }),
              let sampleRate, sampleRate > 0, let frameCount, frameCount > 0,
              let overview, overview.count == Metrics.width, let zoom, zoom.endFrame() != nil
        else { return false }
        for column in overview.indices {
            let beginning = overviewBoundary(column, frames: frameCount)
            let populated = beginning < overviewBoundary(column + 1, frames: frameCount)
            if (overview[column] != nil) != populated {
                return false
            }
            let start = zoom.originFrame + column * zoom.strideFrames
            let intersects = start < frameCount && start + zoom.strideFrames > 0
            if (zoom.extrema[column] != nil) != intersects {
                return false
            }
        }
        return true
    }

    /// Validate one PCM grid before using any tile as the overview or merging detail.
    /// Fine grids come first; equal-stride tiles are ordered along the recording.
    static func orderedBundle(_ tiles: [Self]) -> [Self]? {
        guard let first = tiles.first, let overview = first.overview, tiles.allSatisfy({
            $0.sampleRate == first.sampleRate && $0.frameCount == first.frameCount
                && $0.overview == overview && $0.zoom != nil
        }) else { return nil }
        let ordered = tiles.sorted {
            guard let lhs = $0.zoom, let rhs = $1.zoom else { return false }
            return (lhs.strideFrames, lhs.originFrame) < (rhs.strideFrames, rhs.originFrame)
        }
        for index in ordered.indices.dropFirst() {
            guard let prior = ordered[index - 1].zoom, let next = ordered[index].zoom,
                  prior.strideFrames == next.strideFrames, let end = prior.endFrame(),
                  next.originFrame < end else { continue }
            // Equal-width, aligned tiles have identical bins wherever they overlap.
            let count = (end - next.originFrame) / prior.strideFrames
            guard prior.extrema.suffix(count).elementsEqual(next.extrema.prefix(count)) else { return nil }
        }
        return ordered
    }

    var duration: Double? {
        guard let sampleRate, let frameCount else { return nil }
        return Double(frameCount) / Double(sampleRate)
    }

    func matches(session: String, generation: UInt64, recordingId: String, digest: String) -> Bool {
        status == .available && sessionId == session && self.generation == generation
            && self.recordingId == recordingId && self.digest == digest
    }
}

package func matchingWaveformDuration(_ decoded: Double, _ deck: Double) -> Bool {
    abs(decoded - deck) <= min(0.05, deck * 0.01)
}

/// Calculate floor(column * frames / width) without overflowing for large frame counts.
func overviewBoundary(_ column: Int, frames: Int) -> Int {
    frames / Metrics.width * column + (frames % Metrics.width) * column / Metrics.width
}

func waveformDecoder() -> JSONDecoder {
    let decoder = JSONDecoder()
    decoder.keyDecodingStrategy = .convertFromSnakeCase
    return decoder
}

private enum WaveformInputError: LocalizedError {
    case invalidSnapshots, invalidTile

    var errorDescription: String? {
        switch self {
        case .invalidSnapshots: "Expected one or more valid deck-state/2 deck snapshots."
        case .invalidTile: "Invalid waveform tile version, identity or sample ranges."
        }
    }
}
