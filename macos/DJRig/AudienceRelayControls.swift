import SwiftUI

struct AudienceRelaySetup: View {
    @ObservedObject var manager: AudienceManager
    @ObservedObject var relay: AudienceRelayController
    @State private var confirmation: AudienceRelayRequest?
    @State private var showsConfirmation = false

    var body: some View {
        RigSection("Master audio via AirPlay", systemImage: "airplayaudio") {
            Text("Receiver: \(manager.relayReceiver ?? "No AirPlay display")")
                .operatorTarget("audience.relayReceiver")
            Text("AirPlay is delayed and may drift from the picture. Monitor on wired S8 outputs only.")
                .foregroundStyle(.secondary)
            if let denial = manager.relayDenial {
                Text(denial)
                    .foregroundStyle(.orange)
                    .operatorTarget("audience.relayDenial")
            }
            Button("Send master audio via AirPlay") {
                guard let request = manager.relayRequest else { return }
                confirmation = request
                showsConfirmation = true
            }
            .disabled(manager.relayDenial != nil || relay.busy)
            .operatorTarget("audience.relayStart")
            .alert(
                "Send S8 master to \(confirmation?.receiver ?? "AirPlay")?",
                isPresented: $showsConfirmation,
                presenting: confirmation
            ) { request in
                Button("Confirm live routes and send") { manager.startRelay(confirmed: request) }
                Button("Cancel", role: .cancel) {}
            } message: { _ in
                Text("Check in djay and listen to the wired outputs: Main is S8 1–2 and Cue is S8 3–4. "
                    + "Saved settings cannot verify live audio. Keep the Mac’s media and alerts on this Mac, "
                    + "not AirPlay. Verify master-only on a private receiver before audience use.")
            }
        }
        .font(.callout)
        .onChange(of: manager.relayRequest) { _ in
            showsConfirmation = false
            confirmation = nil
        }
    }
}

struct AudienceRelayStatus: View {
    @ObservedObject var relay: AudienceRelayController

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(label)
                    .font(.callout.weight(.semibold))
                    .operatorTarget("audience.relayStatus")
                Spacer(minLength: 4)
                Button("Stop master audio") { relay.stop() }
                    .disabled(relay.request == nil)
                    .operatorTarget("audience.relayStop")
            }
            switch relay.state {
            case let .running(health):
                let delay = health.latencyMS.formatted(.number.precision(.fractionLength(0)))
                Text("Sender delay estimate: \(delay) ms. TV delay unmeasured.")
                    .operatorTarget("audience.relayLatency")
                if health.underruns > 0 || health.overruns > 0 {
                    Label("Dropouts: \(health.underruns) starved / \(health.overruns) dropped frames",
                          systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                        .operatorTarget("audience.relayDropouts")
                }
            case let .fault(message):
                Label("\(message) Audio will not restart automatically.", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
                    .operatorTarget("audience.relayFault")
            case .off, .starting, .stopping:
                EmptyView()
            }
        }
        .font(.callout)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var label: String {
        switch relay.state {
        case .off: "Master audio · OFF"
        case .starting: "Master audio · STARTING"
        case .stopping: "Master audio · STOPPING"
        case .running: "Master audio · ON → \(relay.request?.receiver ?? "AirPlay")"
        case .fault: "Master audio · FAULT / OFF"
        }
    }
}
