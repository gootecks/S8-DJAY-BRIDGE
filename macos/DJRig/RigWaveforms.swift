import Foundation
import S8Views

@MainActor
final class RigWaveforms {
    // The S8 reports 1,000 raw counts per revolution. A half turn halves the time window.
    private static let countsPerOctave = 500.0
    static let countsPerButtonStep = Int(countsPerOctave) / 4
    private static let defaultZoom = 8.0
    private static let minPosition = Int(floor(
        countsPerOctave * log2(defaultZoom / WaveformSnapshot.zoomRange.upperBound)
    ))
    private static let maxPosition = Int(ceil(
        countsPerOctave * log2(defaultZoom / WaveformSnapshot.zoomRange.lowerBound)
    ))

    // Store counts, not repeatedly rounded seconds: split turns and reversals land at the same width.
    private var positions: [Int: Int] = [:]
    private let cache: LiveWaveformProofCache?
    private var readout: RigReadout?

    convenience init() {
        let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("DJRig", isDirectory: true)
            .appendingPathComponent("waveforms.json")
        self.init(cache: url.map { LiveWaveformProofCache(url: $0) })
    }

    init(cache: LiveWaveformProofCache?) {
        self.cache = cache
    }

    func observe(_ readout: RigReadout) {
        for deck in 3 ... 4 where positions[deck] != nil {
            if self.readout?.resolvedLoad(for: deck) != readout.resolvedLoad(for: deck) {
                positions.removeValue(forKey: deck)
            }
        }
        self.readout = readout
    }

    func input(for deck: Int) -> RigWaveformPresentation? {
        guard let snapshot = readout?.decks[deck] else { return nil }
        let load = readout?.resolvedLoad(for: deck)
        let seconds = Self.defaultZoom * exp2(-Double(positions[deck] ?? 0) / Self.countsPerOctave)
        return RigWaveformPresentation(
            deck: snapshot, sessionID: load?.session, generation: load?.generation, trackID: load?.track,
            cache: cache, zoom: seconds
        )
    }

    /// Applies raw, signed counts only to a deck with currently verified detail analysis.
    func adjustZoom(_ delta: Int, deck: Int) -> Bool {
        guard (3 ... 4).contains(deck), delta != 0,
              input(for: deck)?.verifiedDetailRevision != nil else { return false }
        let current = positions[deck] ?? 0
        let change = min(max(delta, Self.minPosition - current), Self.maxPosition - current)
        guard change != 0 else { return false }
        positions[deck] = current + change
        return true
    }
}
