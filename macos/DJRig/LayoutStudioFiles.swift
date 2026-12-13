import AppKit
import S8Views
import UniformTypeIdentifiers

/// Open/save panels around the shared, validated layout document.
@MainActor
enum LayoutStudioFiles {
    enum Outcome {
        case cancelled
        case done(String)
        case failed([String])
    }

    /// Reads and validates a layout file. `apply` runs only for a fully valid document.
    static func importLayout(apply: (RigLayoutDocument) -> String) -> Outcome {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.message = "Choose a rig layout JSON file. Nothing is applied until it passes every check."
        guard panel.runModal() == .OK, let url = panel.url else { return .cancelled }
        do {
            let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard size <= RigLayoutDocument.maximumBytes else {
                return .failed(["Layout file is larger than \(RigLayoutDocument.maximumBytes / 1024) KiB."])
            }
            let document = try RigLayoutDocument.imported(Data(contentsOf: url))
            return .done(apply(document))
        } catch let error as RigLayoutImportError {
            return .failed(error.problems)
        } catch {
            return .failed([error.localizedDescription])
        }
    }

    static func exportLayout(_ document: RigLayoutDocument) -> Outcome {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "rig-layout.json"
        guard panel.runModal() == .OK, let url = panel.url else { return .cancelled }
        do {
            try document.exported().write(to: url, options: .atomic)
            return .done("Exported to \(url.lastPathComponent).")
        } catch {
            return .failed([error.localizedDescription])
        }
    }
}
