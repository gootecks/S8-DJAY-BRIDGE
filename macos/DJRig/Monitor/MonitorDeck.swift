import S8Views
import SwiftUI

struct MonitorDeck {
    let side: RigSelection.Side
    let number: Int
    let snapshot: DeckSnapshot?
    let readout: RigReadout?
    private let notice: String?

    @MainActor
    init(model: RigModel, workspace: RigWorkspace, side: RigSelection.Side) {
        self.side = side
        if model.showingExample {
            let example = model.panels.laptopDeck(on: side)
            snapshot = example
            number = example?.deck ?? side.decks[0]
            readout = nil
            notice = example?.notice
        } else {
            let deck = workspace.deck(side.panel)
            let live = model.panels.readout
            number = deck
            readout = live
            let observed = live.decks[deck]
            snapshot = live.freshLoadedReading(for: deck) == nil ? nil : observed
            notice = observed?.notice
        }
    }

    var letter: String {
        deckLetter(number)
    }

    var tint: Color {
        side == .left ? Color(red: 0.22, green: 0.72, blue: 1) : Color(red: 1, green: 0.48, blue: 0.3)
    }

    var loaded: Bool {
        readout?.freshLoadedReading(for: number) != nil || (readout == nil && snapshot?.hasTrack == true)
    }

    var playing: Bool? {
        if let readout {
            return readout.freshLoadedReading(for: number)?.transportPlaying
        }
        return loaded ? snapshot?.playing : nil
    }

    var status: String {
        if let playing {
            let state = playing ? "Playing" : "Paused"
            return snapshot?.playbackInferred == true ? "\(state) (estimated)" : state
        }
        if loaded {
            return "Playback unknown"
        }
        if readout == nil {
            return "Example"
        }
        if notice == "Deck telemetry stale" {
            return "Stale"
        }
        if notice == "No track loaded" {
            return "Empty"
        }
        return "Unavailable"
    }

    var statusIcon: String {
        if let playing {
            return playing ? "play.fill" : "pause.fill"
        }
        switch status {
        case "Stale", "Unavailable": return "exclamationmark.triangle"
        case "Empty": return "circle.dashed"
        case "Example": return "film"
        default: return "questionmark.circle"
        }
    }

    var title: String {
        snapshot?.title ?? notice ?? (readout == nil ? "No example on this deck" : "No live deck data")
    }

    var artist: String? {
        snapshot?.artist
    }

    var warning: String? {
        if let title = readout?.lastKnownTitles[number], snapshot?.title == nil {
            return "Last known title (unverified): \(title)"
        }
        return recoveryHint
    }

    var warningHelp: String {
        if let warning, let recoveryHint, warning != recoveryHint {
            return "\(warning)\n\(recoveryHint)"
        }
        return warning ?? ""
    }

    private var recoveryHint: String? {
        guard readout?.metadataGuidance(for: number) != nil else { return nil }
        return "Open Track Titles to recover missing metadata."
    }

    var source: String {
        guard let readout else { return snapshot == nil ? "Offline" : "Recorded example" }
        guard let age = readout.freshReading(number)?.observationAgeMilliseconds else {
            return "No fresh observation"
        }
        return "djaykit · \((age / 1000).formatted(.number.precision(.fractionLength(1)))) s"
    }

    var bpm: String? {
        if let bpm = snapshot?.coach?.bpm {
            return bpm.formatted(.number.precision(.fractionLength(0 ... 1)))
        }
        return snapshot?.bpm
    }

    var key: String? {
        snapshot?.coach?.key ?? snapshot?.key
    }

    private var duration: Double? {
        Self.seconds(snapshot?.totalDuration).flatMap { $0 > 0 ? $0 : nil }
    }

    private var position: Double? {
        Self.seconds(snapshot?.position)
    }

    var progress: Double? {
        guard let position, let duration else { return nil }
        return min(1, position / duration)
    }

    var elapsed: String {
        position.map(Self.clock) ?? "—"
    }

    var remaining: String {
        let remaining = Self.seconds(snapshot?.remaining) ?? duration.flatMap { total in
            position.map { max(0, total - $0) }
        }
        return remaining.map { "−\(Self.clock($0))" } ?? "—"
    }

    private static func seconds(_ value: Double?) -> Double? {
        value.flatMap { $0 >= 0 && $0 < Double(Int32.max) ? $0 : nil }
    }

    private static func clock(_ seconds: Double) -> String {
        BrowserTrack.clock(seconds)
    }
}
