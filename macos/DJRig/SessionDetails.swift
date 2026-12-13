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
            + "\(seconds(SessionMonitor.samplingGapThreshold)): \(sampling.gaps). "
            + "Polling gaps and source age are separate; neither is hardware latency."
    }

    static func deck(_ deck: Int, _ stats: SessionMonitor.DeckStats) -> String {
        let name = "Deck \(deckLetter(deck))"
        guard stats.availability != .missing else { return "\(name): no reading from djaykit" }
        var parts = [name, availability(stats.availability)]
        parts.append("generation \(stats.generation.map(String.init) ?? "unknown")")
        parts.append("observation age \(milliseconds(stats.ageMilliseconds))")
        if let longest = stats.longestAgeMilliseconds {
            parts.append("oldest \(milliseconds(longest))")
        }
        parts.append(evidence(stats.evidence))
        if let position = stats.position {
            parts.append("position \(seconds(position)) \(motion(stats.motion))")
        }
        parts.append("seeks \(stats.seeks)")
        parts.append("loads \(stats.loadChanges)")
        parts.append("sources \(stats.sourceChanges)")
        parts.append("pauses \(stats.pauses)")
        return parts.joined(separator: " · ")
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
    @State private var expanded = false

    var body: some View {
        let monitor = store.monitor
        DisclosureGroup("Session details", isExpanded: $expanded) {
            VStack(alignment: .leading, spacing: 10) {
                Text(SessionDetailsText.source(monitor))
                Text(SessionDetailsText.sampling(monitor))
                    .foregroundStyle(.secondary)
                ForEach(SessionMonitor.decks, id: \.self) { deck in
                    Text(SessionDetailsText.deck(deck, monitor.stats[deck] ?? SessionMonitor.DeckStats()))
                        .accessibilityElement(children: .combine)
                }
                events(monitor)
                HStack {
                    Spacer()
                    Button("Reset measurements", action: store.reset)
                        .accessibilityHint("Clears the event list and counters. Deck state is not changed.")
                }
            }
            .font(.caption)
            .monospacedDigit()
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 8)
        }
        .accessibilityIdentifier("session-details")
    }

    private func events(_ monitor: SessionMonitor) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Recent events (latest \(SessionMonitor.eventCapacity))")
                .font(.caption.weight(.semibold))
            if monitor.events.isEmpty {
                Text("None since the last reset.").foregroundStyle(.secondary)
            }
            ForEach(monitor.events.reversed(), id: \.sequence) { event in
                Text(SessionDetailsText.event(event, latest: monitor.lastSampleTime))
            }
        }
        .accessibilityElement(children: .contain)
    }
}
