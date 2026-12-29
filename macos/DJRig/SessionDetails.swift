import Combine
import Foundation
import SwiftUI

/// Owns the bounded monitor. Only `SessionDetails` observes it, so polling does not redraw the deck panels.
@MainActor
final class SessionDetailsStore: ObservableObject {
    @Published private(set) var monitor = SessionMonitor()

    func observe(_ readout: RigReadout, at time: Double) {
        monitor.observe(readout, at: time)
    }

    func reset() {
        monitor.reset()
    }
}

/// Plain-language rendering of the monitor, kept free of SwiftUI so it can be tested.
enum SessionDetailsText {
    static func seconds(_ value: Double) -> String {
        "\(value.formatted(.number.precision(.fractionLength(1)))) s"
    }

    static func milliseconds(_ value: Double?) -> String {
        value.map { seconds($0 / 1000) } ?? "unavailable"
    }

    static func source(_ monitor: SessionMonitor) -> String {
        guard let identifier = monitor.sourceIdentifier else { return "Source: none · no djaykit session" }
        let state = switch monitor.sourceState {
        case .receiving: "receiving"
        case .stale: "stale"
        case .unknown: "not yet confirmed"
        }
        let age = milliseconds(monitor.sourceAgeMilliseconds)
        return "Source: djaykit \(identifier) · \(state) · observation age \(age)"
    }

    static func sampling(_ monitor: SessionMonitor) -> String {
        let sampling = monitor.sampling
        let last = sampling.lastInterval.map(seconds) ?? "none yet"
        return "This app’s polling: \(sampling.samples) samples · last interval \(last) · "
            + "longest \(seconds(sampling.longestInterval)) · gaps over "
            + "\(seconds(SessionMonitor.samplingGapThreshold)): \(sampling.gaps)."
    }

    static func observation(_ stats: SessionMonitor.DeckStats) -> String {
        var text = "generation \(stats.generation.map(String.init) ?? "unknown")"
            + " · observation age \(milliseconds(stats.ageMilliseconds))"
        if let longest = stats.longestAgeMilliseconds {
            text += " · oldest \(milliseconds(longest))"
        }
        text += " · \(evidence(stats.evidence))"
        if let position = stats.position {
            text += " · position \(seconds(position)) \(motion(stats.motion))"
        }
        return text
    }

    static func counters(_ stats: SessionMonitor.DeckStats) -> String {
        "seeks \(stats.seeks) · loads \(stats.loadChanges) · sources \(stats.sourceChanges) · pauses \(stats.pauses)"
    }

    static func availability(_ value: SessionMonitor.Availability) -> String {
        switch value {
        case .missing: "no reading"
        case .stale: "stale"
        case .unknown: "load state unknown"
        case .noTrack: "no track loaded"
        case .fresh: "fresh"
        }
    }

    static func evidence(_ value: SessionMonitor.Evidence) -> String {
        switch value {
        case .confirmedPlaying: "playing (confirmed)"
        case .confirmedPaused: "paused (confirmed)"
        case .inferredPlaying: "playing (inferred)"
        case .inferredPaused: "paused (inferred)"
        case .unknown: "play state unknown"
        }
    }

    static func motion(_ value: SessionMonitor.Motion) -> String {
        switch value {
        case .unknown: "(motion not yet measured)"
        case .still: "(not moving)"
        case .moving: "(moving)"
        }
    }

    static func event(_ event: SessionMonitor.Event, latest: Double?) -> String {
        let ago = latest.map { seconds(max(0, $0 - event.time)) + " ago" } ?? ""
        let subject = event.deck.map { "Deck \(deckLetter($0))" } ?? "Polling"
        return "\(ago) · \(subject): \(kind(event.kind))"
    }

    static func kind(_ kind: SessionMonitor.Kind) -> String {
        switch kind {
        case let .samplingGap(gap): "no poll for \(seconds(gap))"
        case .sourceChanged: "djaykit session changed; position history restarted"
        case .loadChanged: "new load generation; position history restarted"
        case let .seek(delta): "position jumped \(delta.formatted(.number.precision(.fractionLength(1)))) s (seek)"
        case .paused: "paused"
        case .resumed: "resumed"
        case .stalledPlayback: "confirmed playing but position not advancing"
        case .stale: "observation went stale"
        case .recovered: "fresh observation returned"
        case .unavailable: "no loaded track"
        }
    }
}

struct SessionDetails: View {
    @ObservedObject var store: SessionDetailsStore
    var compact = false
    @State private var expanded = false
    @State private var historyExpanded = true

    var body: some View {
        Group {
            if compact {
                DisclosureGroup("Session measurements", isExpanded: $expanded) {
                    if expanded {
                        measurements(store.monitor)
                            .padding(.top, 8)
                    }
                }
            } else {
                measurements(store.monitor)
            }
        }
        .accessibilityIdentifier("session-details")
    }

    private func measurements(_ monitor: SessionMonitor) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            RigSection("Deck readings") {
                Text(SessionDetailsText.source(monitor))
                    .foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(SessionMonitor.decks, id: \.self) { deck in
                        if deck != SessionMonitor.decks.first {
                            Divider()
                        }
                        deckReading(deck, stats: monitor.stats[deck] ?? SessionMonitor.DeckStats())
                    }
                }
                Text("Polling gaps and source age are separate; neither measures hardware latency.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                DisclosureGroup("Polling measurements") {
                    Text(SessionDetailsText.sampling(monitor))
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 6)
                }
            }
            RigSection("Recent events") {
                events(monitor)
                Divider()
                Button("Reset measurements", action: store.reset)
                    .accessibilityHint("Clears the event list and counters. Deck state is not changed.")
            }
        }
        .font(.callout)
        .monospacedDigit()
        .textSelection(.enabled)
    }

    private func deckReading(_ deck: Int, stats: SessionMonitor.DeckStats) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text("Deck \(deckLetter(deck))")
                .fontWeight(.semibold)
                .fixedSize()
            VStack(alignment: .leading, spacing: 3) {
                if stats.availability == .missing {
                    Text("No reading from djaykit").foregroundStyle(.secondary)
                } else {
                    Text(SessionDetailsText.availability(stats.availability).capitalized)
                        .fontWeight(.medium)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(SessionDetailsText.observation(stats))
                        Text(SessionDetailsText.counters(stats))
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func events(_ monitor: SessionMonitor) -> some View {
        Text("\(monitor.events.count) recorded · keeps the latest \(SessionMonitor.eventCapacity)")
            .foregroundStyle(.secondary)
        if let latest = monitor.events.last {
            Text(SessionDetailsText.event(latest, latest: monitor.lastSampleTime))
                .fixedSize(horizontal: false, vertical: true)
            if monitor.events.count > 1 {
                DisclosureGroup("Earlier events (\(monitor.events.count - 1))", isExpanded: $historyExpanded) {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(monitor.events.dropLast().reversed(), id: \.sequence) { event in
                            Text(SessionDetailsText.event(event, latest: monitor.lastSampleTime))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(.top, 6)
                }
            }
        } else {
            Text("None since the last reset.").foregroundStyle(.secondary)
        }
    }
}
