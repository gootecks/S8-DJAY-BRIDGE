import S8Views
import SwiftUI

/// Draft editing controls shared by the Page and Regions tabs.
@MainActor
struct LayoutStudioInspector: View {
    let target: LayoutStudio.Target
    @Binding var draft: RigLayoutDocument
    @Binding var current: RigPageLayout
    @Binding var feedback: String?
    let showsRegions: Bool
    let isLocked: Bool
    let propose: (RigPageLayout.Region, CGRect) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            targetNote
                .font(.callout)
                .foregroundStyle(.secondary)
            if showsRegions {
                regionControls
            } else {
                pageControls
                    .disabled(isLocked)
            }
        }
    }

    @ViewBuilder private var targetNote: some View {
        if let key = target.key {
            if draft.surfaces[key] != nil {
                HStack(spacing: 8) {
                    Text("\(target.rawValue) override")
                    Spacer()
                    Button("Remove Override") {
                        draft.surfaces[key] = nil
                        feedback = nil
                    }
                    .disabled(isLocked)
                }
            } else {
                Text("Follows Base until edited.")
            }
        } else {
            Text("Base applies to panels without an override.")
        }
    }

    private var pageControls: some View {
        VStack(alignment: .leading, spacing: 10) {
            RigSection("Composition", systemImage: "rectangle.split.1x2") {
                composition
                HStack(spacing: 8) {
                    Menu("Preset") {
                        ForEach(RigPageLayout.presets, id: \.id) { preset in
                            Button(preset.title) { choosePreset(preset.layout) }
                        }
                    }
                    Spacer()
                    Button("Reset") { current = .standard; feedback = nil }
                        .help("Reset this layout to its defaults")
                }
            }
            RigSection("Appearance", systemImage: "paintpalette") {
                accentField
            }
            if let key = target.key {
                pageRule(for: key)
            }
        }
    }

    private var regionControls: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(RigPageLayout.Region.allCases, id: \.self) { region in
                RigSection(region.title) { numbers(for: region) }
            }
            .disabled(isLocked)
            DisclosureGroup("Moving and resizing") {
                Text("Drag inside a region to move it, or drag a corner handle to resize it.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(.top, 4)
            }
        }
    }

    private var accentField: some View {
        HStack(spacing: 8) {
            Text("Accent")
                .accessibilityHidden(true)
            TextField("RRGGBB", text: Binding(get: { current.accent }, set: { current.accent = $0.uppercased() }))
                .frame(width: 68)
                .font(.system(.body, design: .monospaced))
                .accessibilityLabel("Accent colour, six hex digits")
            if let color = LayoutStudioMetrics.color(current.accent) {
                RoundedRectangle(cornerRadius: 3)
                    .fill(color)
                    .frame(width: 16, height: 16)
                    .accessibilityHidden(true)
            }
            Spacer(minLength: 0)
            Menu("Theme") {
                ForEach(RigPageLayout.themes, id: \.title) { theme in
                    Button(theme.title) { current = current.withAccent(theme.accent) }
                }
            }
        }
    }

    private var composition: some View {
        VStack(alignment: .leading, spacing: 6) {
            pickerRow("Deck view") {
                Picker("Deck view", selection: $current.deckMode) {
                    Text("Standard").tag(RigDeckMode.standard)
                    Text("Waveform (if available)").tag(RigDeckMode.waveform)
                }
                .labelsHidden()
            }
            pickerRow("Footer widget") {
                Picker("Footer widget", selection: Binding(get: { current.footerModule }, set: {
                    current.footerModule = $0
                    feedback = nil
                })) {
                    Text("Partner / list status").tag(RigFooterModule.partner)
                    Text("Status").tag(RigFooterModule.status)
                    Text("Hidden").tag(RigFooterModule.hidden)
                }
                .labelsHidden()
                .help("Partner shows list status on list pages")
            }
        }
    }

    private func pickerRow(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .frame(width: 80, alignment: .leading)
                .accessibilityHidden(true)
            content().frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func pageRule(for key: String) -> some View {
        DisclosureGroup(draft.pageRules[key] == nil ? "Automatic Page" : "Automatic Page (On)") {
            VStack(alignment: .leading, spacing: 6) {
                Toggle("Switch between Deck and Coach", isOn: Binding(
                    get: { draft.pageRules[key] != nil },
                    set: { draft.pageRules[key] = $0 ? RigPageRule(idle: .coach, playing: .deck) : nil }
                ))
                if let rule = Binding<RigPageRule>($draft.pageRules[key]) {
                    rulePicker("When idle", page: rule.idle)
                    rulePicker("When playing", page: rule.playing)
                }
            }
            .padding(.top, 4)
        }
    }

    private func rulePicker(_ title: String, page: Binding<RigPage>) -> some View {
        pickerRow(title) {
            Picker(title, selection: page) {
                Text("Deck").tag(RigPage.deck)
                Text("Coach").tag(RigPage.coach)
            }
            .labelsHidden()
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
        return VStack(alignment: .leading, spacing: 6) {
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
