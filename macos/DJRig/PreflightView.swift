import SwiftUI

/// Setup, diagnostics and the Performance Lock. A parent owns any sheet or dismiss control.
@MainActor
struct PreflightView: View {
    @ObservedObject var preflight: RigPreflightMonitor
    @State private var confirmingUnlock = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            ForEach(preflight.items) { item in
                itemRow(item)
            }
            Divider()
            ForEach(RigEndpointRole.allCases) { role in
                picker(role)
            }
            HStack {
                Button("Restore last working inputs") { preflight.restoreLastWorking() }
                Button("Restart MIDI") { preflight.restart() }
            }
            .disabled(preflight.locked)
            if let notice = preflight.notice {
                Text(notice).font(.callout).foregroundStyle(.orange)
            }
            Text(
                "This check only listens to the inputs chosen here. It never opens the S8, stops Native "
                    + "Instruments software or sends to your hardware."
            )
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .confirmationDialog(
            "Unlock the performance configuration?", isPresented: $confirmingUnlock, titleVisibility: .visible
        ) {
            Button("Unlock", role: .destructive) { preflight.unlock() }
            Button("Stay locked", role: .cancel) {}
        } message: {
            Text(
                "Updates, profile changes, mapping edits and recovery become possible. "
                    + "Working controls keep running."
            )
        }
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Preflight").font(.headline)
                Text(preflight.level.summary).font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            if preflight.locked {
                Label("Locked", systemImage: "lock.fill").foregroundStyle(.green)
                Button("Unlock…") { confirmingUnlock = true }
            } else {
                Button("Lock for performance") { preflight.lock() }
            }
        }
    }

    private func itemRow(_ item: RigPreflightItem) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: symbol(item.status)).foregroundStyle(color(item.status))
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title).font(.callout.weight(.semibold))
                Text(item.detail).font(.callout)
                if let guidance = item.guidance {
                    Text(guidance).font(.callout).foregroundStyle(.secondary)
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
