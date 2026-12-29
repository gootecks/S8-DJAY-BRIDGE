import SwiftUI

/// Device readiness, MIDI role selection and input recovery.
@MainActor
struct PreflightView: View {
    @ObservedObject var preflight: RigPreflightMonitor

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            RigSection("Device readiness", systemImage: "checkmark.circle") {
                RigStatus(preflight.level.summary, color: readinessColor)
                if let service = preflight.items.first(where: { $0.id == "service" }) {
                    itemRow(service)
                }
            }
            RigSection("MIDI input roles", systemImage: "pianokeys") {
                if let notice = preflight.notice {
                    Label(notice, systemImage: "exclamationmark.triangle.fill")
                        .font(.callout)
                        .foregroundStyle(.orange)
                }
                ForEach(RigEndpointRole.allCases) { role in
                    if let item = preflight.items.first(where: { $0.id == role.rawValue }) {
                        itemRow(item, role: role)
                    }
                }
                Divider()
                recovery
            }
        }
    }

    private var readinessColor: Color {
        switch preflight.level {
        case .ready: .green
        case .checking: .secondary
        case .partial, .down: .orange
        }
    }

    private var recovery: some View {
        DisclosureGroup("MIDI recovery") {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Button("Restore last working inputs") { preflight.restoreLastWorking() }
                    Button("Restart MIDI") { preflight.restart() }
                }
                .disabled(preflight.locked)
                Text(
                    "Preflight listens only to the selected inputs. It doesn’t open the S8, stop Native "
                        + "Instruments software or send to your hardware."
                )
                .font(.callout)
                .foregroundStyle(.secondary)
            }
            .padding(.top, 6)
        }
    }

    private func itemRow(_ item: RigPreflightItem, role: RigEndpointRole? = nil) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: symbol(item.status))
                .foregroundStyle(color(item.status))
                .frame(width: 16)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.title).font(.callout.bold())
                        Text(item.detail).font(.callout).foregroundStyle(.secondary)
                    }
                    if let role {
                        Spacer(minLength: 0)
                        picker(role)
                    }
                }
                if let guidance = item.guidance {
                    Text(guidance).font(.callout)
                }
            }
        }
    }

    private func picker(_ role: RigEndpointRole) -> some View {
        let selected = preflight.selections[role]
        let choices = preflight.candidates(for: role)
        return Picker(role.title, selection: binding(role)) {
            Text("None").tag(Int32?.none)
            if let selected, !choices.contains(where: { $0.id == preflight.selectedID(for: role) }) {
                Text("\(selected.name) (unavailable)").tag(Int32?.some(selected.id))
            }
            ForEach(choices) { source in
                Text(source.isOnline ? source.name : "\(source.name) (offline)").tag(Int32?.some(source.id))
            }
        }
        .pickerStyle(.menu)
        .labelsHidden()
        .frame(width: 224, alignment: .trailing)
        .disabled(preflight.locked)
    }

    private func binding(_ role: RigEndpointRole) -> Binding<Int32?> {
        Binding(
            get: { preflight.selectedID(for: role) },
            set: { id in
                let source = id.flatMap { id in preflight.sources.first { $0.id == id } }
                preflight.select(role, source: source)
            }
        )
    }

    private func symbol(_ status: RigPreflightStatus) -> String {
        switch status {
        case .ready: "checkmark.circle.fill"
        case .pending: "hourglass"
        case .warning: "exclamationmark.triangle.fill"
        case .skipped: "minus.circle"
        }
    }

    private func color(_ status: RigPreflightStatus) -> Color {
        switch status {
        case .ready: .green
        case .pending: .secondary
        case .warning: .orange
        case .skipped: .secondary
        }
    }
}
