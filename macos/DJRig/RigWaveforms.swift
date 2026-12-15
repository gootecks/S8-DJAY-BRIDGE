import Combine
import Foundation
import S8Views

@MainActor
final class RigWaveforms: ObservableObject {
    private static let defaultZoom = 8.0

    @Published private(set) var zoomByDeck: [Int: Double] = [:]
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
        self.readout = readout
    }

    func input(for deck: Int) -> RigWaveformPresentation? {
        guard let readout, let snapshot = readout.decks[deck] else { return nil }
        let reading = readout.freshReading(deck)
        let trackID = reading?.hasLoadedTrack == true && reading?.loadUnknown == false ? reading?.trackID : nil
        return RigWaveformPresentation(
            deck: snapshot, sessionID: trackID == nil ? nil : readout.source?.sessionId,
            generation: trackID == nil ? nil : reading?.loadGeneration, trackID: trackID,
            cache: cache, zoom: zoom(for: deck)
        )
    }

    func adjustZoom(_ delta: Int, deck: Int) {
        guard (1 ... 4).contains(deck), delta != 0 else { return }
        let range = WaveformSnapshot.zoomRange
        let current = zoom(for: deck)
        let seconds = current * pow(2, -Double(delta) / 4)
        let next = min(range.upperBound, max(range.lowerBound, seconds))
        guard next != current else { return }
        zoomByDeck[deck] = next
    }

    private func zoom(for deck: Int) -> Double {
        zoomByDeck[deck] ?? Self.defaultZoom
    }
}
