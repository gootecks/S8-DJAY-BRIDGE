import S8Views
import SwiftUI

/// Compact search field and options popover for one browser. Browse only: nothing here loads a track.
struct RigBrowserControls: View {
    @ObservedObject var browser: RigBrowser
    @State private var showOptions = false

    init(browser: RigBrowser) {
        self.browser = browser
    }

    private var status: String {
        switch browser.focusPage {
        case .browser: browser.status
        case .nextUp: browser.list(for: .nextUp).message ?? "Recommendations unavailable"
        default: "Local list, not sent to djay"
        }
    }

    var body: some View {
        let status = status
        HStack(spacing: 6) {
            if browser.focusPage == .browser, browser.canSearchSource {
                searchField
            }
            if browser.focusPage == .browser, browser.isSearching {
                Button("Apply") { browser.commitSearch() }
                    .help("Keep the previewed browser options")
                Button("Cancel") { browser.cancelSearch() }
                    .help("Restore the source, options, selection and scroll position")
            }
            if !browser.isSearching || browser.focusPage != .browser {
                Text(status)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(status)
            }
            if browser.focusPage != .nextUp {
                Button {
                    showOptions.toggle()
                } label: {
                    Image(systemName: "slider.horizontal.3")
                }
                .controlSize(.small)
                .help("\(status)\nSource, sort, filter, list movement and queues")
                .accessibilityLabel("Browser options")
                .popover(isPresented: $showOptions, arrowEdge: .bottom) {
                    RigBrowserOptions(browser: browser)
                }
            }
        }
        .onAppear { browser.open() }
    }

    private var searchField: some View {
        TextField("Search", text: browser.draft(\.query))
            .textFieldStyle(.roundedBorder)
            .controlSize(.small)
            .frame(minWidth: 80)
            .accessibilityLabel("Search \(browser.name(of: browser.source))")
            .accessibilityHint("Previews results. Press Return to apply or Escape to cancel. Never loads a track.")
            .onSubmit { browser.commitSearch() }
            .onExitCommand { browser.cancelSearch() }
    }
}

private struct RigBrowserOptions: View {
    @ObservedObject var browser: RigBrowser

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if browser.focusPage == .browser {
                sourceSection
                if browser.canSearchSource {
                    sortSection
                    filterSection
                }
                if browser.isSearching {
                    HStack {
                        Button("Apply") { browser.commitSearch() }
                        Button("Cancel") { browser.cancelSearch() }
                    }
                }
            }
            movementSection
            queueSection
            Text("Browse only. Rows are never loaded into a deck from here.")
                .font(.caption)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(width: 280)
        .controlSize(.small)
    }

    private var sourceSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Picker("Source", selection: Binding(get: { browser.source }, set: { browser.select($0) })) {
                ForEach(browser.sources, id: \.self) { source in
                    Text(source == .linked ? "Linked · djay" : browser.name(of: source)).tag(source)
                }
            }
            if let notice = browser.sourceNotice {
                Text(notice).font(.caption).fixedSize(horizontal: false, vertical: true)
            }
            if browser.source == .linked {
                Picker("Follow", selection: Binding(get: { browser.linkedTarget }, set: { browser.follow($0) })) {
                    ForEach(LinkedTarget.choices, id: \.self) { target in
                        Text(target.name).tag(target)
                    }
                }
                .accessibilityHint("Follows a supported djay list. Unverified sources are never cached locally.")
            }
            if browser.source == browser.announcementCrate || browser.canChooseAnnouncementCrate {
                let selected = browser.source == browser.announcementCrate
                Button(selected ? "Clear announcement crate" : "Use as announcement crate") {
                    browser.toggleAnnouncementCrate()
                }
                .help("For this panel and session. Only the assigned Browse knob can stage a local row on C or D.")
            }
            HStack {
                Button("Reload library") { browser.reload() }
                    .accessibilityHint("Reads the djay library again and keeps each source's place")
                if case let .failed(reason) = browser.loadState {
                    Text(reason).font(.caption).foregroundColor(.red).lineLimit(2)
                }
            }
        }
    }

    private var sortSection: some View {
        HStack {
            Picker("Sort", selection: browser.draft(\.sort)) {
                ForEach(BrowserSort.allCases, id: \.self) { Text($0.label).tag($0) }
            }
            Toggle("Descending", isOn: browser.draft(\.descending))
                .toggleStyle(.checkbox)
        }
    }

    private var filterSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                TextField("BPM from", text: browser.bpmDraft(.minimum))
                    .accessibilityLabel("Minimum BPM")
                TextField("to", text: browser.bpmDraft(.maximum))
                    .accessibilityLabel("Maximum BPM")
            }
            filterPicker("Key", selection: browser.draft(\.filter.key), choices: browser.catalog.keys)
            filterPicker("Genre", selection: browser.draft(\.filter.genre), choices: browser.catalog.genres)
            Button("Clear filters") { browser.clearPreviewFilters() }
                .disabled(!browser.filter.isActive)
        }
    }

    private func filterPicker(_ label: String, selection: Binding<String?>, choices: [String]) -> some View {
        Picker(label, selection: selection) {
            Text("Any").tag(String?.none)
            ForEach(choices, id: \.self) { Text($0).tag(String?.some($0)) }
            // A reload can remove the last track with this value. Do not show an active filter as Any.
            if let active = selection.wrappedValue, !choices.contains(active) {
                Text(active).tag(String?.some(active))
            }
        }
    }

    private var movementSection: some View {
        let page = browser.focusPage
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Button("Previous row") { browser.move(-1, on: page) }
                Button("Next row") { browser.move(1, on: page) }
            }
            HStack {
                Button("Previous page") { browser.movePage(-1, on: page) }
                Button("Next page") { browser.movePage(1, on: page) }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Move highlight")
    }

    private var queueSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Menu("Add selected row to…") {
                ForEach(RigQueues.pages, id: \.self) { page in
                    Button(page.title) { browser.addSelected(to: page) }
                }
            }
            .disabled(!browser.canAddSelection)
            .accessibilityHint("Copies the selected browser row into a local list")
            if RigQueues.pages.contains(browser.focusPage) {
                let page = browser.focusPage
                HStack {
                    Group {
                        Button("Up") { browser.reorderSelected(-1, on: page) }
                        Button("Down") { browser.reorderSelected(1, on: page) }
                        Button("Remove") { browser.removeSelected(on: page) }
                    }
                    .disabled(!browser.hasQueueSelection(on: page))
                    Button("Clear") { browser.clear(page) }
                        .disabled(browser.queues.items(page).isEmpty)
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel("\(page.title) list actions")
            }
        }
    }
}

private extension RigBrowser {
    func draft<Value: Equatable>(_ keyPath: WritableKeyPath<BrowserParams, Value>) -> Binding<Value> {
        draftBinding(get: { self.params[keyPath: keyPath] }, set: { self.preview($0, at: keyPath) })
    }

    func bpmDraft(_ limit: BrowserBPMLimit) -> Binding<String> {
        draftBinding(get: { self.bpmText(for: limit) }, set: { self.previewBPM($0, for: limit) })
    }

    private func draftBinding<Value>(
        get: @escaping () -> Value, set: @escaping (Value) -> Void
    ) -> Binding<Value> {
        let editingSource = source
        return Binding(get: { get() }, set: {
            guard self.source == editingSource, self.focusPage == .browser else { return }
            set($0)
        })
    }
}
