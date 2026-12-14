import S8Views
import SwiftUI

/// Draft editing controls shared by the Page and Regions tabs.
@MainActor
struct LayoutStudioInspector: View {
    @Binding var target: LayoutStudio.Target
    @Binding var draft: RigLayoutDocument
    @Binding var current: RigPageLayout
    @Binding var basePreviewSide: PanelSide
    @Binding var page: RigPage?
    @Binding var simulation: LayoutPreviewSimulation
    @Binding var feedback: String?
    let showsRegions: Bool
    let isLocked: Bool
    let propose: (RigPageLayout.Region, CGRect) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("Editing", selection: $target) {
                ForEach(LayoutStudio.Target.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            targetNote
            if showsRegions {
                Text("Drag inside a region to move it, or drag a corner handle to resize it.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                ForEach(RigPageLayout.Region.allCases, id: \.self) { numbers(for: $0) }
                    .disabled(isLocked)
            } else {
                pageControls
                draftControls.disabled(isLocked)
            }
        }
    }

    @ViewBuilder private var targetNote: some View {
        if let key = target.key {
            if draft.surfaces[key] != nil {
                HStack {
                    Text("\(target.rawValue) has its own layout.").font(.caption).foregroundColor(.secondary)
                    Button("Remove override") {
                        draft.surfaces[key] = nil
                        feedback = nil
                    }
                    .disabled(isLocked)
                }
            } else {
                Text("\(target.rawValue) follows Base. Editing creates an override.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        } else {
            Text("Base applies to every side without an override.").font(.caption).foregroundColor(.secondary)
        }
    }

    private var pageControls: some View {
        VStack(alignment: .leading, spacing: 10) {
            if target == .base {
                Picker("Preview side", selection: $basePreviewSide) {
                    Text("Left").tag(PanelSide.left)
                    Text("Right").tag(PanelSide.right)
                }
            }
            Picker("Preview page", selection: $page) {
                Text(simulation.isSimulated ? "Default (Deck)" : "Current panel page").tag(nil as RigPage?)
                ForEach(RigPage.allCases, id: \.self) { Text($0.title).tag(Optional($0)) }
            }
            Picker("Preview data", selection: $simulation) {
                ForEach(LayoutPreviewSimulation.allCases) { Text($0.rawValue).tag($0) }
            }
        }
    }

    private var draftControls: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Menu("Preset") {
                    ForEach(RigPageLayout.presets, id: \.id) { preset in
                        Button(preset.title) { choosePreset(preset.layout) }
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
            composition
            if let key = target.key {
                Divider()
                pageRule(for: key)
            }
        }
    }

    private var accentField: some View {
        HStack {
            Text("Accent")
            TextField("RRGGBB", text: Binding(get: { current.accent }, set: { current.accent = $0.uppercased() }))
                .frame(width: 80)
                .font(.system(.body, design: .monospaced))
                .accessibilityLabel("Accent colour, six hex digits")
            if let color = LayoutStudioMetrics.color(current.accent) {
                color.frame(width: 18, height: 18).cornerRadius(3)
            }
        }
    }

    private var composition: some View {
        VStack(alignment: .leading, spacing: 6) {
            Picker("Footer widget", selection: Binding(get: { current.footerModule }, set: {
                current.footerModule = $0
                feedback = nil
            })) {
                Text("Partner (list status on list pages)").tag(RigFooterModule.partner)
                Text("Status").tag(RigFooterModule.status)
                Text("Hidden").tag(RigFooterModule.hidden)
            }
            Picker("Deck view", selection: $current.deckMode) {
                Text("Standard").tag(RigDeckMode.standard)
                Text("Waveform when available").tag(RigDeckMode.waveform)
            }
        }
    }

    private func pageRule(for key: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle("Automatic Deck / Coach on \(target.rawValue)", isOn: Binding(
                get: { draft.pageRules[key] != nil },
                set: { draft.pageRules[key] = $0 ? RigPageRule(idle: .coach, playing: .deck) : nil }
            ))
            if let rule = Binding<RigPageRule>($draft.pageRules[key]) {
                rulePicker("When idle", page: rule.idle)
                rulePicker("When playing", page: rule.playing)
            }
        }
    }

    private func rulePicker(_ title: String, page: Binding<RigPage>) -> some View {
        Picker(title, selection: page) {
            Text("Deck").tag(RigPage.deck)
            Text("Coach").tag(RigPage.coach)
        }
    }

    private func choosePreset(_ layout: RigPageLayout) {
        var next = current
        next.main = layout.main
        next.footer = layout.footer
        current = next
        feedback = nil
    }

    private func numbers(for region: RigPageLayout.Region) -> some View {
        let frame = current.frame(region)
        return VStack(alignment: .leading, spacing: 2) {
            Text(region.title).font(.headline)
            HStack {
                stepper("X", "\(region.title) horizontal position", Int(frame.minX)) {
                    propose(region, rect(frame, left: $0))
                }
                stepper("Y", "\(region.title) vertical position", Int(frame.minY)) {
                    propose(region, rect(frame, top: $0))
                }
            }
            HStack {
                stepper("W", "\(region.title) width", Int(frame.width)) { propose(region, rect(frame, width: $0)) }
                stepper("H", "\(region.title) height", Int(frame.height)) { propose(region, rect(frame, height: $0)) }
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

    private func stepper(
        _ label: String, _ description: String, _ value: Int, set: @escaping (CGFloat) -> Void
    ) -> some View {
        let coordinate = Binding(get: { value }, set: { set(CGFloat($0)) })
        return Stepper(value: coordinate, in: 0 ... 480) {
            HStack(spacing: 4) {
                Text(label).accessibilityHidden(true)
                TextField(label, value: coordinate, format: .number.grouping(.never))
                    .textFieldStyle(.roundedBorder)
                    .accessibilityLabel(description)
            }
        }
        .accessibilityLabel(description)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
