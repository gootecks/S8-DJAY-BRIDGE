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
            if browser.focusPage == .browser, browser.source != .linked {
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
        TextField("Search", text: Binding(get: { browser.query }, set: { value in
            guard value != browser.query else { return }
            browser.beginSearch()
            browser.query = value
        }))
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
    @State private var bpmMin = ""
    @State private var bpmMax = ""

    private var searchable: Bool {
        browser.source != .linked
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if browser.focusPage == .browser {
                sourceSection
                if searchable {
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
        .onAppear(perform: syncFields)
        .onChange(of: browser.source) { _ in syncFields() }
        .onChange(of: browser.isSearching) { active in
            if !active {
                syncFields()
            }
        }
    }

    private var sourceSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Picker("Source", selection: Binding(get: { browser.source }, set: { browser.select($0) })) {
                ForEach(browser.sources, id: \.self) { source in
                    Text(source == .linked ? "Linked · djay" : browser.name(of: source)).tag(source)
                }
            }
            if browser.source == .linked {
                Picker("Follow", selection: Binding(get: { browser.linkedTarget }, set: { browser.follow($0) })) {
                    ForEach(LinkedTarget.choices, id: \.self) { target in
                        Text(target.name).tag(target)
                    }
                }
                .accessibilityHint("Follows a supported djay list. Unverified sources are never cached locally.")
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
            Picker("Sort", selection: draft(\.sort)) {
                ForEach(BrowserSort.allCases, id: \.self) { Text($0.label).tag($0) }
            }
            Toggle("Descending", isOn: draft(\.descending))
                .toggleStyle(.checkbox)
        }
    }

    private var filterSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                TextField("BPM from", text: bpm($bpmMin, \.filter.bpmMin))
                    .accessibilityLabel("Minimum BPM")
                TextField("to", text: bpm($bpmMax, \.filter.bpmMax))
                    .accessibilityLabel("Maximum BPM")
            }
            filterPicker("Key", selection: draft(\.filter.key), choices: browser.catalog.keys)
            filterPicker("Genre", selection: draft(\.filter.genre), choices: browser.catalog.genres)
            Button("Clear filters") {
                draft(\.filter).wrappedValue = BrowserFilter()
                syncFields()
            }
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

    private func draft<Value: Equatable>(_ keyPath: ReferenceWritableKeyPath<RigBrowser, Value>) -> Binding<Value> {
        Binding(get: { browser[keyPath: keyPath] }, set: { value in
            guard value != browser[keyPath: keyPath] else { return }
            browser.beginSearch()
            browser[keyPath: keyPath] = value
        })
    }

    private func bpm(
        _ text: Binding<String>, _ keyPath: ReferenceWritableKeyPath<RigBrowser, Double?>
    ) -> Binding<String> {
        Binding(get: { text.wrappedValue }, set: { value in
            text.wrappedValue = value
            draft(keyPath).wrappedValue = Self.number(value)
        })
    }

    private func syncFields() {
        let filter = browser.filter
        bpmMin = filter.bpmMin.map { Self.text($0) } ?? ""
        bpmMax = filter.bpmMax.map { Self.text($0) } ?? ""
    }

    private static func number(_ text: String) -> Double? {
        Double(text.trimmingCharacters(in: .whitespaces)).flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
    }

    private static func text(_ value: Double) -> String {
        Int(exactly: value).map(String.init) ?? String(value)
    }
}
