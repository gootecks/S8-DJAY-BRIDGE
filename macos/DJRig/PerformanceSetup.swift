import SwiftUI

enum PerformanceTab: String, CaseIterable, Identifiable {
    case devices = "Devices"
    case assignments = "Assignments"
    case mapping = "djay Mapping"
    case shows = "Shows"

    var id: String {
        rawValue
    }
}

/// Keeps navigation, performance lock and dismissal outside the scrollable setup content.
@MainActor
struct PerformanceSetup: View {
    @ObservedObject var model: RigModel
    @ObservedObject var preflight: RigPreflightMonitor
    @Binding var tab: PerformanceTab
    let close: () -> Void

    @State private var confirmingUnlock = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            Picker("Setup section", selection: $tab) {
                ForEach(PerformanceTab.allCases) { tab in
                    Text(tab.rawValue).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            Divider()
            ScrollViewReader { scroll in
                ScrollView {
                    content(scroll: scroll)
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                        .padding(.trailing, 4)
                }
            }
        }
        .padding(20)
        .frame(minWidth: 640, idealWidth: 860, maxWidth: 900, minHeight: 440, idealHeight: 520, maxHeight: 540)
    }

    private var header: some View {
        HStack(spacing: 12) {
            RigHeading("Performance setup", systemImage: "gearshape")
            Spacer()
            if preflight.locked {
                Label("Performance locked", systemImage: "lock.fill")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .help("Edits, imports, promotions and recovery are paused.")
                Button("Unlock…") { confirmingUnlock = true }
                    .confirmationDialog(
                        "Unlock the performance configuration?", isPresented: $confirmingUnlock,
                        titleVisibility: .visible
                    ) {
                        Button("Unlock", role: .destructive) { preflight.unlock() }
                        Button("Stay locked", role: .cancel) {}
                    } message: {
                        Text(
                            "Updates, profile changes, mapping edits and recovery become possible. "
                                + "Working controls keep running."
                        )
                    }
            } else if tab == .devices {
                Button {
                    preflight.lock()
                } label: {
                    Label("Lock for performance", systemImage: "lock")
                }
            }
            Button("Done", action: close)
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.cancelAction)
        }
    }

    @ViewBuilder
    private func content(scroll: ScrollViewProxy) -> some View {
        switch tab {
        case .devices:
            PreflightView(preflight: preflight)
        case .assignments:
            VStack(alignment: .leading, spacing: 12) {
                BrowseRoutingPicker(model: model, workspace: model.workspace)
                AssignmentView(
                    controls: model.controls, shows: model.shows, preflight: preflight, workspace: model.workspace,
                    scroll: scroll
                )
            }
        case .mapping:
            S8MappingView(model: model)
        case .shows:
            ShowView(shows: model.shows, preflight: preflight, workspace: model.workspace)
        }
    }
}

struct BrowseRoutingPicker: View {
    @ObservedObject var model: RigModel
    @ObservedObject var workspace: RigWorkspace

    var body: some View {
        RigSection {
            HStack(spacing: 12) {
                Picker("Browse routing", selection: Binding(
                    get: { workspace.browseRoute }, set: { model.setBrowseRoute($0) }
                )) {
                    ForEach(RigBrowseRoute.allCases, id: \.self) { route in
                        Text(route.summary).tag(route)
                    }
                }
                .fixedSize()
                .disabled(!model.canChangeLayout)
                Spacer(minLength: 0)
                Text("Applies at Start S8")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            if !model.hardware.isIdle {
                Label("Stop the S8 to change Browse routing.", systemImage: "info.circle")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Text("Pressing a Browse knob routed to djay can load a track.")
                .font(.callout)
                .foregroundStyle(.secondary)
            DisclosureGroup("Browse knob behavior") {
                Text(
                    "Turn and press stay together. In DJ Rig, press to close an overlay "
                        + "or return from unpinned Browse to Deck. Panel buttons work either way."
                )
                .font(.callout)
                .foregroundStyle(.secondary)
                .padding(.top, 4)
            }
        }
    }
}
