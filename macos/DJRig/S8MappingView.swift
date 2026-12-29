import AppKit
import SwiftUI
import UniformTypeIdentifiers

@MainActor
struct S8MappingView: View {
    @ObservedObject private var model: RigModel
    @ObservedObject private var hardware: RigHardware
    @State private var installed: [S8InstalledMapping] = []
    @State private var actions = S8MappingActions(documents: [])
    @State private var selectedFile: String?
    @State private var savedByDjay: String?
    @State private var chosenPreference: URL?
    @State private var recommendation: String?
    @State private var selectedRow: Int?
    @State private var inputSearch = ""
    @State private var actionSearch = ""
    @State private var replacement: String?
    @State private var confirmation: Change?
    @State private var reviewing = false
    @State private var djayRunning = false
    @State private var failure: String?
    @State private var savedBackup: URL?

    private let store = S8MappingStore.installed

    init(model: RigModel) {
        self.model = model
        hardware = model.hardware
    }

    private struct Change {
        let file: S8InstalledMapping
        let row: S8MappingInput
        let action: String
    }

    private var unavailability: String? {
        let state = saveState(djayRunning: djayRunning)
        do {
            try state.requireSafe()
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    var body: some View {
        let workspace = NSWorkspace.shared.notificationCenter
        let reason = unavailability
        VStack(alignment: .leading, spacing: 12) {
            files
            if let failure {
                Label(failure, systemImage: "exclamationmark.circle")
                    .font(.callout)
                    .foregroundStyle(.red)
            }
            if let savedBackup {
                RigSection {
                    Label("Mapping saved", systemImage: "checkmark.circle").font(.headline)
                    Text("Reopen djay, confirm the mapping, and test the control and its LEDs.")
                    Text("Backup: \(savedBackup.path)").font(.caption).textSelection(.enabled)
                }
            }
            if let reason {
                Label(reason, systemImage: "lock.fill")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            if let file = installed.first(where: { $0.id == selectedFile }) {
                editor(for: file, canEdit: reason == nil)
            }
            mappingDetails
        }
        .preference(key: RigDraftKey.self, value: replacement == nil ? "" : "djay mapping change")
        .onAppear { reload() }
        .onChange(of: model.layout) { _ in updateRecommendation() }
        .onReceive(workspace.publisher(for: NSWorkspace.didLaunchApplicationNotification)) { _ in
            updateDjayStatus()
        }
        .onReceive(workspace.publisher(for: NSWorkspace.didTerminateApplicationNotification)) { _ in
            updateDjayStatus()
        }
        .alert("Save djay mapping?", isPresented: $reviewing, presenting: confirmation) { change in
            Button("Cancel", role: .cancel) { confirmation = nil }
            Button("Save Mapping", role: .destructive) { save(change) }
        } message: { change in
            Text(
                "\(change.file.id)\nRow \(change.row.id + 1): \(change.row.address)\n"
                    + "From: \(change.row.action ?? "No action")\nTo: \(change.action)\n\n"
                    + "Only this row’s action changes. DJ Rig backs up the original outside djay’s mapping folder. "
                    + "Keep djay quit and don’t edit the file elsewhere until the save finishes."
            )
        }
    }
}

extension S8MappingView {
    private var files: some View {
        RigSection("Installed Mapping", systemImage: "pianokeys") {
            HStack {
                if installed.isEmpty {
                    Text("No readable mappings for \(S8MappingDocument.endpoint).")
                        .foregroundStyle(.secondary)
                } else {
                    Picker("Installed Mapping File", selection: Binding(
                        get: { selectedFile }, set: { name in selectFile(name) }
                    )) {
                        ForEach(installed) { file in
                            Text(file.id).tag(Optional(file.id))
                        }
                    }
                    .labelsHidden()
                }
                Spacer(minLength: 8)
                Button("Refresh Installed Files") {
                    savedBackup = nil
                    reload()
                }
                .fixedSize()
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("Endpoint: \(S8MappingDocument.endpoint)")
                Text("Recommended for \(model.layout.name): \(recommendation ?? "Unavailable")")
                Text("Last saved by djay: \(savedByDjay ?? "Unknown")")
                if savedByDjay == nil, !installed.isEmpty {
                    Button("Choose djay Preferences…") { readPreference() }
                        .help("Read djay’s saved selection without modifying its preferences.")
                }
            }
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            Text(
                """
                Check the active file in djay under MIDI → Configure \(S8MappingDocument.endpoint). \
                Then quit djay and stop the S8 to edit. DJ Rig cannot verify which file djay is using.
                """
            )
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func editor(for file: S8InstalledMapping, canEdit: Bool) -> some View {
        let terms = inputSearch.split(whereSeparator: \.isWhitespace)
        let inputs = terms.isEmpty ? file.document.inputs : file.document.inputs.filter { $0.matches(terms) }
        return RigSection {
            HStack(alignment: .top, spacing: 16) {
                inputList(inputs)
                    .frame(minWidth: 210, maxWidth: .infinity, alignment: .leading)
                Divider()
                VStack(alignment: .leading, spacing: 8) {
                    Text("Action").font(.headline).accessibilityAddTraits(.isHeader)
                    if let row = inputs.first(where: { $0.id == selectedRow }) {
                        inspector(file: file, row: row, canEdit: canEdit)
                    } else {
                        Text("Select a MIDI input to review or replace its action.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(minWidth: 235, maxWidth: .infinity, alignment: .leading)
            }
        }
        .onChange(of: selectedRow) { _ in resetAction() }
    }

    private func inputList(_ inputs: [S8MappingInput]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("MIDI Inputs").font(.headline).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 4)
                Text(inputs.count, format: .number)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("\(inputs.count) inputs")
            }
            TextField("Search MIDI inputs or actions", text: $inputSearch)
            if inputs.isEmpty {
                Text("No matching inputs.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                List(inputs, selection: $selectedRow) { row in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(row.address)
                        Text("Row \(row.id + 1) · \(row.action ?? "No action")")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .help(row.action ?? "No action")
                    }
                    .tag(row.id)
                }
                .listStyle(.inset)
                .accessibilityLabel("MIDI inputs")
                .frame(height: 210)
            }
        }
    }

    private func inspector(file: S8InstalledMapping, row: S8MappingInput, canEdit: Bool) -> some View {
        let compatible = actions.alternatives(for: row)
        let filtered = actionSearch.isEmpty ? compatible : compatible.filter {
            $0.localizedCaseInsensitiveContains(actionSearch)
        }
        return VStack(alignment: .leading, spacing: 6) {
            Text("Row \(row.id + 1) · \(row.address)")
                .font(.callout)
                .foregroundStyle(.secondary)
            Text(row.action ?? "No action")
                .fontWeight(.medium)
                .textSelection(.enabled)
                .accessibilityLabel("Current action: \(row.action ?? "No action")")
            if compatible.isEmpty {
                Text("No compatible replacement action was found in the installed mappings.")
                    .foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    Divider()
                    Text("Replacement Action")
                        .font(.callout.weight(.medium))
                        .accessibilityHidden(true)
                    TextField("Filter action keys", text: $actionSearch)
                    Picker("Replacement Action", selection: $replacement) {
                        Text("Choose an action").tag(nil as String?)
                        ForEach(filtered, id: \.self) { action in
                            Text(action).tag(Optional(action))
                        }
                    }
                    .labelsHidden()
                    if filtered.isEmpty {
                        Text("No action keys match the filter.").foregroundStyle(.secondary)
                    }
                    Button("Review and Save…") {
                        guard let replacement, filtered.contains(replacement) else { return }
                        confirmation = Change(file: file, row: row, action: replacement)
                        reviewing = true
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(replacement.map { !filtered.contains($0) } ?? true)
                }
                .disabled(!canEdit)
            }
        }
        .onChange(of: actionSearch) { _ in replacement = nil }
    }

    private func reload() {
        failure = nil
        updateRecommendation()
        updateDjayStatus()
        do {
            installed = try store.installedMappings()
        } catch {
            installed = []
            failure = error.localizedDescription
        }
        actions = S8MappingActions(documents: installed.map(\.document))
        if let chosenPreference {
            savedByDjay = readChosenSelection(chosenPreference)
        } else {
            savedByDjay = S8SavedMapping.selection(
                in: installed.map(\.url), preferences: S8SavedMapping.preferenceFiles
            )?.lastPathComponent
        }
        let choices = [selectedFile, savedByDjay, recommendation]
        let preferred = choices.compactMap { $0 }.first { name in installed.contains { $0.id == name } }
        selectFile(preferred ?? installed.first?.id)
    }
}

private extension S8MappingView {
    var mappingDetails: some View {
        DisclosureGroup("Mapping Details") {
            VStack(alignment: .leading, spacing: 6) {
                Text("Location: \(store.mappingDirectory.path)")
                    .textSelection(.enabled)
                Text("Rows at the same address are edited separately. Replacement actions come from compatible "
                    + "inputs in the installed mappings.")
            }
            .font(.callout)
            .foregroundStyle(.secondary)
            .padding(.top, 4)
        }
    }

    func readPreference() {
        let files = S8SavedMapping.preferenceFiles
        let panel = NSOpenPanel()
        panel.message = "Choose djay’s preferences to read its last saved S8 mapping. DJ Rig won’t change this file."
        panel.prompt = "Read Selection"
        panel.allowedContentTypes = [.propertyList]
        let running = NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier)
        let preferred = files.first { running.contains($0.deletingPathExtension().lastPathComponent) } ?? files.first
        panel.directoryURL = preferred?.deletingLastPathComponent()
        panel.nameFieldStringValue = preferred?.lastPathComponent ?? ""
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard files.contains(where: { $0.standardizedFileURL.path == url.standardizedFileURL.path }),
              let match = readChosenSelection(url)
        else {
            failure = "Couldn’t match an installed S8 mapping. Check the selection in djay’s MIDI menu."
            return
        }
        failure = nil
        chosenPreference = url
        savedByDjay = match
        selectFile(match)
    }

    /// Keep only the operator-chosen URL for this inspector session; re-read it on refresh.
    func readChosenSelection(_ url: URL) -> String? {
        let scoped = url.startAccessingSecurityScopedResource()
        defer {
            if scoped {
                url.stopAccessingSecurityScopedResource()
            }
        }
        return S8SavedMapping.selection(in: installed.map(\.url), preferences: [url])?.lastPathComponent
    }

    func selectFile(_ name: String?) {
        selectedFile = name
        selectedRow = nil
        resetAction()
    }

    func resetAction() {
        actionSearch = ""
        replacement = nil
    }

    func saveState(djayRunning: Bool) -> S8MappingSaveState {
        let idle = model.phase == .ready && hardware.isIdle
        return S8MappingSaveState(locked: model.isLocked, idle: idle, djayRunning: djayRunning)
    }

    func updateRecommendation() {
        recommendation = (try? RigMappings.bundled.prepare(model.layout))?.selected.lastPathComponent
    }

    func updateDjayStatus() {
        djayRunning = Self.isDjayOpen()
    }

    static func isDjayOpen() -> Bool {
        !RigLiveProbe().runningDjayInstances().isEmpty
    }

    private func save(_ change: Change) {
        confirmation = nil
        savedBackup = nil
        failure = nil
        do {
            savedBackup = try store.save(change.file, input: change.row.id, action: change.action, catalog: actions) {
                saveState(djayRunning: Self.isDjayOpen())
            }
            reload()
        } catch {
            failure = error.localizedDescription
            updateDjayStatus()
        }
    }
}
