import S8Views
import SwiftUI

/// Saved layouts, accents and files stay separate from the performing layout.
@MainActor
struct LayoutStudioLibrary: View {
    @Binding var name: String
    @Binding var themeName: String
    let library: LayoutLibrary
    let showThemes: [ShowTheme]
    let target: LayoutStudio.Target
    let isValid: Bool
    let stage: (RigLayoutDocument, String) -> Void
    let saveLayout: () -> Void
    let saveTheme: () -> Void
    let useAccent: (String) -> Void
    let importLayout: () -> Void
    let exportLayout: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            layouts
            themes
            files
            DisclosureGroup("About the library") {
                Text("Saving over a name replaces it. Loaded layouts and accents stay in the draft until Apply.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(.top, 4)
                if !showThemes.isEmpty {
                    Text("Apply full themes in Shows → Workspace modules. Live modules override draft colors.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var layouts: some View {
        RigSection("Saved Layouts", systemImage: "rectangle.on.rectangle") {
            TextField("Layout name", text: $name)
                .accessibilityLabel("Layout name")
            HStack(spacing: 8) {
                Button("Save Layout", action: saveLayout).disabled(!isValid)
                Menu("Load Layout") {
                    ForEach(library.layouts, id: \.name) { layout in
                        Button(layout.name) { stage(layout, "Loaded “\(layout.name)” into the draft.") }
                    }
                }
                .disabled(library.layouts.isEmpty)
            }
            Divider()
            Button("Restore Previous Layout") {
                if let previous = library.previous {
                    stage(previous, "Restored “\(previous.name)” into the draft. Apply to roll back.")
                }
            }
            .operatorTarget("studio.restore")
            .disabled(library.previous == nil)
            .help(library.previous.map { "Restore “\($0.name)” into the draft" } ?? "No previous layout to restore")
        }
    }

    private var themes: some View {
        RigSection("Theme Accents", systemImage: "paintpalette") {
            Text("Using the \(target.rawValue) layout accent")
                .font(.callout)
                .foregroundStyle(.secondary)
            TextField("Theme name", text: $themeName)
                .accessibilityLabel("Theme name")
            HStack(spacing: 8) {
                Button("Save Theme", action: saveTheme)
                Menu("Load Theme") {
                    ForEach(library.themes, id: \.name) { theme in
                        Button(theme.name) { useAccent(theme.accent) }
                    }
                }
                .disabled(library.themes.isEmpty)
            }
            if !showThemes.isEmpty {
                Menu("Copy Show Accent") {
                    ForEach(showThemes, id: \.name) { theme in
                        Button(theme.name) { useAccent(theme.panelAccent) }
                    }
                }
            }
        }
    }

    private var files: some View {
        RigSection("Layout Files", systemImage: "doc") {
            HStack(spacing: 8) {
                Button("Import…", action: importLayout)
                Button("Export…", action: exportLayout).disabled(!isValid)
            }
        }
    }
}
