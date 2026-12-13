import S8Views
import SwiftUI

/// Compact search field and options popover for one browser. Browse only: nothing here loads a track.
struct RigBrowserControls: View {
    @ObservedObject var browser: RigBrowser
    @State private var showOptions = false

    init(browser: RigBrowser) {
        self.browser = browser
    }

    private var searchable: Bool {
        browser.source != .linked
    }

    var body: some View {
        HStack(spacing: 6) {
            TextField("Search", text: Binding(get: { browser.query }, set: { browser.query = $0 }))
                .textFieldStyle(.roundedBorder)
                .controlSize(.small)
                .frame(minWidth: 80)
                .disabled(!searchable)
                .accessibilityLabel("Search \(browser.name(of: browser.source))")
                .accessibilityHint("Narrows the browser list on the panel. Browse only; never loads a track.")
            Text(browser.status)
                .font(.caption)
                .foregroundColor(.secondary)
                .lineLimit(1)
                .truncationMode(.tail)
                .accessibilityLabel(browser.status)
            Button {
                showOptions.toggle()
            } label: {
                Image(systemName: "slider.horizontal.3")
            }
            .controlSize(.small)
            .help("Source, sort, filter and queues")
            .accessibilityLabel("Browser options")
            .accessibilityHint("Opens source, sort, filter and queue choices")
            .popover(isPresented: $showOptions, arrowEdge: .bottom) {
                RigBrowserOptions(browser: browser)
            }
        }
        .onAppear { browser.open() }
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
            sourceSection
            if searchable {
                sortSection
                filterSection
            }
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
    }

    private var sourceSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Picker("Source", selection: Binding(get: { browser.source }, set: { browser.select($0) })) {
                ForEach(browser.sources, id: \.self) { source in
                    Text(browser.name(of: source)).tag(source)
                }
            }
            if browser.source == .linked {
                Picker("Follow", selection: Binding(get: { browser.linkedTarget }, set: { browser.follow($0) })) {
                    Text("Sidebar").tag(LinkedTarget.sidebar)
                    Text("Main list").tag(LinkedTarget.mainList)
                }
                .pickerStyle(.segmented)
                .accessibilityHint("Chooses whether the panel browses djay's sidebar or the focused main list")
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
            Picker("Sort", selection: Binding(get: { browser.sort }, set: { browser.sort = $0 })) {
                ForEach(BrowserSort.allCases, id: \.self) { Text($0.label).tag($0) }
            }
            Toggle("Descending", isOn: Binding(get: { browser.descending }, set: { browser.descending = $0 }))
                .toggleStyle(.checkbox)
        }
    }

    private var filterSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                TextField("BPM from", text: $bpmMin)
                    .accessibilityLabel("Minimum BPM")
                    .onChange(of: bpmMin) { browser.filter.bpmMin = Self.number($0) }
                TextField("to", text: $bpmMax)
                    .accessibilityLabel("Maximum BPM")
                    .onChange(of: bpmMax) { browser.filter.bpmMax = Self.number($0) }
            }
            Picker("Key", selection: Binding(get: { browser.filter.key }, set: { browser.filter.key = $0 })) {
                Text("Any").tag(String?.none)
                ForEach(browser.catalog.keys, id: \.self) { Text($0).tag(String?.some($0)) }
            }
            Picker("Genre", selection: Binding(get: { browser.filter.genre }, set: { browser.filter.genre = $0 })) {
                Text("Any").tag(String?.none)
                ForEach(browser.catalog.genres, id: \.self) { Text($0).tag(String?.some($0)) }
            }
            Button("Clear filters") {
                browser.filter = BrowserFilter()
                syncFields()
            }
            .disabled(!browser.filter.isActive)
        }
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

    private func syncFields() {
        let filter = browser.filter
        bpmMin = filter.bpmMin.map { Self.text($0) } ?? ""
        bpmMax = filter.bpmMax.map { Self.text($0) } ?? ""
    }

    private static func number(_ text: String) -> Double? {
        Double(text.trimmingCharacters(in: .whitespaces)).flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
    }

    private static func text(_ value: Double) -> String {
        value == value.rounded() ? String(Int(value)) : String(value)
    }
}
