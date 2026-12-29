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

/// The setup sheet: devices and unlock, control assignments, and shows. It owns the title and dismissal;
/// the hosted views only edit. Sized to fit inside the 940x560 minimum window content.
@MainActor
struct PerformanceSetup: View {
    @ObservedObject var model: RigModel
    @ObservedObject var preflight: RigPreflightMonitor
    @Binding var tab: PerformanceTab
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Performance setup").font(.title2.weight(.semibold))
                Spacer()
                Label(
                    preflight.locked ? "Locked" : "Unlocked",
                    systemImage: preflight.locked ? "lock.fill" : "lock.open"
                )
                .foregroundStyle(preflight.locked ? Color.orange : Color.secondary)
                Button("Done", action: close)
                    .keyboardShortcut(.cancelAction)
            }
            Picker("Section", selection: $tab) {
                ForEach(PerformanceTab.allCases) { tab in
                    Text(tab.rawValue).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            if preflight.locked, tab != .devices {
                Label("Locked: edits, imports and promotions are paused. Unlock on the Devices tab.",
                      systemImage: "lock.fill")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            ScrollView {
                content
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .padding(.trailing, 4)
            }
        }
        .padding(20)
        .frame(minWidth: 640, idealWidth: 860, maxWidth: 900, minHeight: 440, idealHeight: 520, maxHeight: 540)
    }

    @ViewBuilder
    private var content: some View {
        switch tab {
        case .devices:
            PreflightView(preflight: preflight)
        case .assignments:
            VStack(alignment: .leading, spacing: 0) {
                BrowseRoutingPicker(model: model, workspace: model.workspace)
                    .padding(.horizontal)
                AssignmentView(
                    controls: model.controls, shows: model.shows, preflight: preflight, workspace: model.workspace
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
        VStack(alignment: .leading, spacing: 6) {
            Picker("Browse knobs", selection: Binding(
                get: { workspace.browseRoute }, set: { model.setBrowseRoute($0) }
            )) {
                ForEach(RigBrowseRoute.allCases, id: \.self) { route in
                    Text(route.summary).tag(route)
                }
            }
            .fixedSize()
            .disabled(!model.canChangeLayout)
            Text("Applies at Start S8. Turn and press stay together. In DJ Rig, press to close an overlay "
                + "or return from unpinned Browse to Deck. In djay, pressing can load a track. "
                + "Panel buttons work either way.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if !model.hardware.isIdle {
                Text("Stop the S8 to change Browse routing.").font(.caption)
            }
        }
    }
}
