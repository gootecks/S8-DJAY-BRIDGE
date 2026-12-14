import S8Views
import SwiftUI

/// Sheet for editing a rig layout document: the base layout and the optional left and right overrides.
/// Edits a draft; only Apply writes the binding. Requirements and name stay in the draft, so nothing is dropped.
@MainActor
struct LayoutStudio: View {
    @Binding var document: RigLayoutDocument
    let sample: RigPageInput
    @Environment(\.dismiss) private var dismiss
    @State private var draft: RigLayoutDocument
    @State private var target = Target.base
    @State private var page: RigPage
    @State private var simulation = Simulation.none
    @State private var feedback: String?
    @State private var status: String?
    @State private var failures: [String] = []

    /// Which layout the controls edit. Left and Right edit the effective frames and create an override on change.
    enum Target: String, CaseIterable, Identifiable {
        case base = "Base"
        case left = "Left"
        case right = "Right"

        var id: String {
            rawValue
        }

        var key: String? {
            switch self {
            case .base: nil
            case .left: "left"
            case .right: "right"
            }
        }
    }

    enum Simulation: String, CaseIterable, Identifiable {
        case none = "Sample as supplied"
        case empty = "Simulation: partner empty"
        case playing = "Simulation: partner playing"
        case nearEnd = "Simulation: partner near end"

        var id: String {
            rawValue
        }

        var isSimulated: Bool {
            self != .none
        }
    }

    init(document: Binding<RigLayoutDocument>, sample: RigPageInput) {
        _document = document
        self.sample = sample
        _draft = State(initialValue: document.wrappedValue)
        _page = State(initialValue: sample.page)
    }

    /// The effective layout of the selected target; writing a side target stores it as that side's override.
    private var current: RigPageLayout {
        get { target.key.flatMap { draft.surfaces[$0] } ?? draft.layout }
        nonmutating set {
            if let key = target.key {
                draft.surfaces[key] = newValue
            } else {
                draft.layout = newValue
            }
        }
    }

    private var hasOverride: Bool {
        target.key.map { draft.surfaces[$0] != nil } ?? false
    }

    private var allProblems: [String] {
        draft.problems(capabilities: .current)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Page layout").font(.title2.bold())
            HStack(alignment: .top, spacing: 16) {
                preview
                controls
            }
            if !allProblems.isEmpty {
                ForEach(allProblems, id: \.self) {
                    Label($0, systemImage: "exclamationmark.triangle").foregroundColor(.red)
                }
            }
            if let feedback {
                Text(feedback).foregroundColor(.orange)
            }
            if !failures.isEmpty {
                importFailures
            }
            if let status {
                Text(status).font(.caption).foregroundColor(.secondary)
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Apply") { apply() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!allProblems.isEmpty)
            }
        }
        .padding(20)
        .frame(minWidth: 1080)
    }

    // MARK: Preview

    private var preview: some View {
        VStack(alignment: .leading, spacing: 6) {
            if simulation.isSimulated {
                Text("SIMULATION: invented partner data, not a live deck")
                    .font(.caption.bold())
                    .padding(.horizontal, 6)
                    .background(Color.orange)
                    .foregroundColor(.black)
            } else {
                Text("Drawn by the panel renderer from the app's sample data. Nothing is sent to the S8.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            ZStack(alignment: .topLeading) {
                previewImage
                ForEach(RigPageLayout.Region.allCases, id: \.self) { region in
                    LayoutRegionOverlay(
                        region: region, frame: current.frame(region), tint: region == .main ? .green : .pink
                    ) { propose(region, $0) }
                }
            }
            .frame(width: 480 * LayoutStudioMetrics.scale, height: 272 * LayoutStudioMetrics.scale)
            .clipped()
            .border(Color.gray)
        }
    }

    @ViewBuilder private var previewImage: some View {
        if let image = RigPageRenderer.render(input).cgImage {
            Image(decorative: image, scale: 1)
                .interpolation(.none)
                .resizable()
                .frame(width: 480 * LayoutStudioMetrics.scale, height: 272 * LayoutStudioMetrics.scale)
                .accessibilityLabel("Panel preview")
        } else {
            Color.black.overlay(Text("Preview unavailable").foregroundColor(.white))
        }
    }

    private var input: RigPageInput {
        RigPageInput(
            page: page, deck: sample.deck, partner: partner, list: sample.list, layout: current
        )
    }

    private var partner: DeckSnapshot? {
        let number = sample.deck.deck % 4 + 1
        switch simulation {
        case .none: return sample.partner
        case .empty: return nil
        case .playing: return Self.simulatedPartner(number, elapsed: 90)
        case .nearEnd: return Self.simulatedPartner(number, elapsed: 232)
        }
    }

    static func simulatedPartner(_ deck: Int, elapsed: Double) -> DeckSnapshot {
        DeckSnapshot(
            deck: deck, title: "Simulated track", artist: "Simulation", elapsed: elapsed,
            remaining: 240 - elapsed, duration: 240, playing: true, playbackInferred: true
        )
    }
}

extension LayoutStudio {
    private var controls: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("Editing", selection: $target) {
                ForEach(Target.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            targetNote
            Picker("Page", selection: $page) {
                ForEach(RigPage.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            Picker("Preview data", selection: $simulation) {
                ForEach(Simulation.allCases) { Text($0.rawValue).tag($0) }
            }
            HStack {
                Menu("Preset") {
                    ForEach(RigPageLayout.presets, id: \.id) { preset in
                        Button(preset.title) { current = preset.layout.withAccent(current.accent); feedback = nil }
                    }
                }
                Menu("Theme") {
                    ForEach(RigPageLayout.themes, id: \.title) { theme in
                        Button(theme.title) { current = current.withAccent(theme.accent) }
                    }
                }
                Button("Reset") { current = .standard; feedback = nil }
            }
            accentField
            ForEach(RigPageLayout.Region.allCases, id: \.self) { numbers(for: $0) }
            Divider()
            TextField("Layout name", text: $draft.name)
            HStack {
                Button("Import…") { runImport() }
                Button("Export…") { runExport() }.disabled(!allProblems.isEmpty)
            }
        }
        .frame(width: 330, alignment: .leading)
    }

    @ViewBuilder private var targetNote: some View {
        if target == .base {
            Text("Base applies to every side without an override.").font(.caption).foregroundColor(.secondary)
        } else if hasOverride {
            HStack {
                Text("\(target.rawValue) has its own layout.").font(.caption).foregroundColor(.secondary)
                Button("Remove override") {
                    if let key = target.key {
                        draft.surfaces[key] = nil
                    }
                    feedback = nil
                }
            }
        } else {
            Text("\(target.rawValue) follows Base. Editing creates an override.")
                .font(.caption).foregroundColor(.secondary)
        }
    }

    private var accentField: some View {
        HStack {
            Text("Accent")
            TextField("RRGGBB", text: Binding(get: { current.accent }, set: { current.accent = $0.uppercased() }))
                .frame(width: 80)
                .font(.system(.body, design: .monospaced))
                .accessibilityLabel("Accent colour, six hex digits")
            if RigPageLayout.isHexColour(current.accent), let color = Color(hex: current.accent) {
                color.frame(width: 18, height: 18).cornerRadius(3)
            }
        }
    }

    private func numbers(for region: RigPageLayout.Region) -> some View {
        let frame = current.frame(region)
        return VStack(alignment: .leading, spacing: 2) {
            Text(region.title).font(.headline)
            HStack {
                stepper("X", Int(frame.minX)) { propose(region, rect(frame, left: $0)) }
                stepper("Y", Int(frame.minY)) { propose(region, rect(frame, top: $0)) }
            }
            HStack {
                stepper("W", Int(frame.width)) { propose(region, rect(frame, width: $0)) }
                stepper("H", Int(frame.height)) { propose(region, rect(frame, height: $0)) }
            }
        }
    }

    private func rect(
        _ frame: CGRect, left: CGFloat? = nil, top: CGFloat? = nil, width: CGFloat? = nil, height: CGFloat? = nil
    ) -> CGRect {
        CGRect(
            x: left ?? frame.minX, y: top ?? frame.minY, width: width ?? frame.width, height: height ?? frame.height
        )
    }

    private func stepper(_ label: String, _ value: Int, set: @escaping (CGFloat) -> Void) -> some View {
        Stepper("\(label) \(value)", value: Binding(get: { value }, set: { set(CGFloat($0)) }), in: 0 ... 480)
            .frame(width: 150, alignment: .leading)
    }

    private var importFailures: some View {
        VStack(alignment: .leading) {
            Text("Import rejected; nothing was changed:").bold()
            ForEach(failures, id: \.self) { Text("• \($0)") }
        }
        .foregroundColor(.red)
    }
}

extension LayoutStudio {
    private func propose(_ region: RigPageLayout.Region, _ frame: CGRect) {
        if let next = current.replacing(region, with: frame) {
            current = next
            feedback = nil
        } else {
            feedback = "\(region.title) cannot overlap the \(region == .main ? "footer" : "main") region."
        }
    }

    private func apply() {
        guard allProblems.isEmpty else { return }
        document = draft
        dismiss()
    }

    private func runImport() {
        failures = []
        switch LayoutStudioFiles.importLayout(apply: { imported in
            draft = imported
            target = .base
            feedback = nil
            return "Imported “\(imported.name)”."
        }) {
        case .cancelled: break
        case let .done(message): status = message
        case let .failed(problems): failures = problems
        }
    }

    private func runExport() {
        failures = []
        guard allProblems.isEmpty else { failures = allProblems; return }
        switch LayoutStudioFiles.exportLayout(draft) {
        case .cancelled: break
        case let .done(message): status = message
        case let .failed(problems): failures = problems
        }
    }
}

private extension Color {
    init?(hex: String) {
        guard let value = UInt32(hex, radix: 16), hex.count == 6 else { return nil }
        self.init(
            red: Double((value >> 16) & 0xFF) / 255, green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255
        )
    }
}
