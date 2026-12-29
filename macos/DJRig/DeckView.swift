import S8Views
import SwiftUI

@MainActor
struct DeckView: View {
    @ObservedObject var model: RigModel
    @ObservedObject var hardware: RigHardware
    @ObservedObject var preflight: RigPreflightMonitor
    @State private var practice: PracticeDocument?
    @State private var confirmsStart = false
    @State private var preflightFailure: String?
    @State private var destination = RigDestination.monitor
    @State private var showsSidebar = false
    @State private var compact = false
    @State private var sheet: OperatorSheet?
    @State private var setupTab = PerformanceTab.devices

    private enum OperatorSheet: String, Identifiable {
        case setup, layoutStudio, audience

        var id: Self {
            self
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            ArmedAudienceBar(manager: model.audience) { navigate(.audience) }
            if let replay = model.replay, !compact {
                PracticeReplayView(replay: replay, back: model.endReplay)
            } else {
                live
            }
        }
        .rigWindowMode(compact: compact)
        .onChange(of: hardware.phase) { _ in preflightFailure = nil }
        .onChange(of: hardware.needsRecovery) { _ in preflightFailure = nil }
        .disabled(model.phase == .quitting)
        .sheet(item: $sheet, content: operatorSheet)
        .alert("Start Kontrol S8?", isPresented: $confirmsStart) {
            Button("Cancel", role: .cancel) {}
            Button("Start S8", role: .destructive) { model.startConfirmed() }
        } message: {
            Text("Start only after confirming the normal S8 labels in Controller Editor with NIHardwareAgent running, "
                + "saving your changes, and quitting Controller Editor normally. DJ Rig will stop NIHardwareAgent "
                + "and take control of the S8. Keep Controller Editor closed until DJ Rig has stopped and restored "
                + "NIHardwareAgent. If the S8 is dark or unresponsive, stop DJ Rig; do not change modes.\n\n"
                + "\(model.workspace.browseRoute.summary). Pressing a knob routed to djay can load a track.")
        }
    }

    private var live: some View {
        VStack(spacing: 0) {
            toolbar
            Divider()
            if compact {
                CompanionDecks(model: model)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HStack(spacing: 0) {
                    if showsSidebar {
                        RigSidebar(destination: destination, select: navigate, locked: model.isLocked)
                        Divider()
                    }
                    VStack(spacing: 0) {
                        if let error = model.exampleError {
                            Label(error, systemImage: "exclamationmark.triangle")
                                .foregroundStyle(.red)
                                .padding(12)
                        }
                        if model.showingExample {
                            HStack {
                                Label("Offline example · This Mac only", systemImage: "info.circle")
                                    .font(.callout.bold())
                                Button("Back to live", action: model.showLive)
                            }
                            .padding(8)
                            .frame(maxWidth: .infinity)
                            .background(Color.accentColor.opacity(0.12))
                        }
                        destinationContent
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            }
            PerformanceControls(
                model: model, hardware: hardware, preflight: preflight,
                failure: hardware.failure ?? preflightFailure,
                requestStart: requestStart, openSetup: openSetup, compact: compact
            )
        }
    }
}

extension DeckView {
    private var toolbar: some View {
        HStack(spacing: 12) {
            if compact {
                Button {
                    compact = false
                } label: {
                    Label("Expand DJ Rig", systemImage: "arrow.up.left.and.arrow.down.right")
                        .labelStyle(.iconOnly)
                }
                .help("Return to the full DJ Rig window")
                Text("DJ Rig").font(.headline)
                Spacer()
            } else {
                Button {
                    showsSidebar.toggle()
                } label: {
                    Label(showsSidebar ? "Hide sidebar" : "Show sidebar", systemImage: "sidebar.left")
                        .labelStyle(.iconOnly)
                }
                .help(showsSidebar ? "Hide sidebar" : "Show sidebar")
                Text("DJ Rig").font(.title2.bold())
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Picker("View", selection: stageSelection) {
                    if !destination.isStage {
                        Text(destination.rawValue).tag(destination)
                    }
                    Text("Decks").tag(RigDestination.monitor)
                    Text("S8 Panels").tag(RigDestination.panels)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                Spacer()
            }
            RigLockButton(model: model, preflight: preflight, compact: compact, openSetup: openSetup)
            if !compact {
                Button {
                    openSetup(.devices)
                } label: {
                    Label("Setup", systemImage: "gearshape")
                        .labelStyle(.iconOnly)
                }
                .help("Check devices, assign controls and manage shows")
                moreMenu
            }
        }
        .padding(.horizontal, compact ? 12 : 20)
        .frame(height: compact ? 38 : 52)
        .background(.bar)
    }

    private var stageSelection: Binding<RigDestination> {
        Binding(get: { destination }, set: navigate)
    }

    private var moreMenu: some View {
        Menu {
            if model.showingExample {
                Button("Back to live", action: model.showLive)
            } else {
                Button("Show example") { showExample() }
                    .disabled(model.isLocked)
            }
            Button("Compact companion") { compact = true }
                .disabled(model.showingExample)
                .help("Return to live to use the compact companion")
            Divider()
            ForEach(RigDestination.sessionTools + RigDestination.setupTools) { item in
                Button(item.rawValue) { navigate(item) }
                    .disabled(item == .layoutStudio && model.isLocked)
            }
        } label: {
            Label("More", systemImage: "ellipsis")
                .labelStyle(.iconOnly)
        }
        .fixedSize()
        .help("Examples, compact companion and configuration")
    }

    @ViewBuilder
    private var destinationContent: some View {
        switch destination {
        case .monitor:
            if model.panels.readout.hasLiveDeckData || model.showingExample {
                PerformanceMonitor(model: model)
            } else {
                RigMonitorUnavailable(
                    model: model, service: model.service, workspace: model.workspace, showExample: showExample
                ) {
                    navigate(.trackTitles)
                }
            }
        case .panels:
            scrollPage {
                HStack(alignment: .top, spacing: 16) {
                    WorkspaceDeck(model: model, workspace: model.workspace, side: .left, title: "Left deck")
                    WorkspaceDeck(model: model, workspace: model.workspace, side: .right, title: "Right deck")
                }
            }
        case .practice:
            utilityPage {
                if model.showingExample {
                    Text("Return to live before opening a practice file.")
                } else {
                    PracticeBar(model: model, workspace: model.workspace, document: $practice)
                }
            }
        case .trackTitles:
            utilityPage {
                ServiceView(service: model.service, model: model)
            }
        case .configuration:
            utilityPage {
                RigConfiguration(model: model, openSetup: openSetup)
            }
        case .sessionDetails:
            utilityPage {
                SessionDetails(store: model.sessionDetails)
            }
        case .audience, .setup, .assignments, .mapping, .shows, .layoutStudio:
            EmptyView()
        }
    }

    private func utilityPage(@ViewBuilder content: () -> some View) -> some View {
        scrollPage {
            VStack(alignment: .leading, spacing: 16) {
                RigHeading(destination.rawValue, systemImage: destination.symbol)
                content()
            }
        }
    }

    private func scrollPage(@ViewBuilder content: () -> some View) -> some View {
        ScrollView {
            content()
                .frame(maxWidth: 1180, alignment: .topLeading)
                .padding(20)
                .frame(maxWidth: .infinity)
        }
    }

    private func showExample() {
        model.showExample()
        if model.showingExample {
            destination = .monitor
        }
    }

    private func navigate(_ item: RigDestination) {
        switch item {
        case .setup: openSetup(.devices)
        case .mapping: openSetup(.mapping)
        case .assignments: openSetup(.assignments)
        case .shows: openSetup(.shows)
        case .layoutStudio:
            if !model.isLocked {
                sheet = .layoutStudio
            }
        case .audience:
            compact = false
            sheet = .audience
        case .monitor, .panels, .practice, .trackTitles, .configuration, .sessionDetails:
            destination = item
        }
    }

    @ViewBuilder
    private func operatorSheet(_ item: OperatorSheet) -> some View {
        switch item {
        case .setup:
            PerformanceSetup(model: model, preflight: preflight, tab: $setupTab) { sheet = nil }
        case .layoutStudio:
            LayoutStudio(model: model, workspace: model.workspace)
        case .audience:
            VStack(spacing: 0) {
                HStack {
                    RigHeading("Audience", systemImage: RigDestination.audience.symbol)
                    Spacer()
                    Button("Done") { sheet = nil }
                        .keyboardShortcut(.cancelAction)
                }
                .padding(18)
                Divider()
                AudienceView(manager: model.audience)
            }
            .frame(width: 700, height: 496)
        }
    }

    private func openSetup(_ tab: PerformanceTab) {
        compact = false
        setupTab = tab
        sheet = .setup
    }

    private func requestStart() {
        guard model.canStart else { return }
        compact = false
        do {
            try hardware.checkBeforeStart()
            preflightFailure = nil
            confirmsStart = true
        } catch {
            preflightFailure = "Start S8 did not start the bridge. \(error.localizedDescription)"
        }
    }
}

/// One side: header, reading, the panel preview the bridge would draw, and its workspace controls.
@MainActor
private struct WorkspaceDeck: View {
    @ObservedObject var model: RigModel
    @ObservedObject var workspace: RigWorkspace
    let side: RigSelection.Side
    let title: String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            if model.showingExample {
                // The bundled example is a Mac-only snapshot, never routed through the workspace pages.
                DeckPicture(snapshot: model.panels.laptopDeck(on: side))
                    .equatable()
            } else {
                PagePicture(input: workspace.input(side.panel, decks: model.panels.readout.decks))
                    .equatable()
                ScrollView(.horizontal) {
                    WorkspaceBar(workspace: workspace, side: side.panel)
                        .padding(.vertical, 4)
                }
                reading(workspace.deck(side.panel))
            }
        }
        .frame(minWidth: 0, maxWidth: .infinity)
    }

    private var header: some View {
        HStack {
            Text(title).font(.title3.bold())
            Spacer()
            if model.showingExample {
                if let snapshot = model.panels.laptopDeck(on: side) {
                    Text("Deck \(deckLetter(snapshot.deck)) · Example")
                        .foregroundStyle(.secondary)
                }
            } else {
                picker
            }
        }
    }

    private var picker: some View {
        let selection = Binding(
            get: { workspace.deck(side.panel) },
            set: { model.select($0, on: side) }
        )
        return Picker(title, selection: selection) {
            ForEach(side.decks, id: \.self) { deck in
                Text(deckLetter(deck)).tag(deck)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .frame(width: 94)
        .accessibilityLabel(title)
    }

    private func reading(_ deck: Int) -> some View {
        let readout = model.panels.readout
        let reading = readout.deckReadings[deck]
        let source = readout.source != nil && reading != nil ? "djaykit" : "Unavailable"
        let age = reading?.observationAgeMilliseconds.map {
            "\(($0 / 1000).formatted(.number.precision(.fractionLength(1)))) s"
        } ?? "Unavailable"
        return VStack(alignment: .leading, spacing: 2) {
            Text(source == "Unavailable" ? "Source unavailable" : "\(source) · \(age)")
                .monospacedDigit()
            if let notice = readout.decks[deck]?.notice {
                Text(notice)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let title = readout.lastKnownTitles[deck] {
                Text("Last known title (unverified): \(title)")
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let guidance = readout.metadataGuidance(for: deck) {
                Text(guidance)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }
}
