import AppKit
import UniformTypeIdentifiers

/// Open/save panels for `.djrig` packages. Panels only choose a location; the caller re-checks the
/// lock and confirmation state before anything is read into staging or written out.
@MainActor
enum ShowFiles {
    static var packageType: UTType {
        UTType(filenameExtension: "djrig") ?? .json
    }

    /// Returns the chosen package to import, or nil when cancelled.
    static func chooseImport() -> URL? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [packageType, .json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.message = "Choose a .djrig package. It is only staged for preview; "
            + "nothing goes live until you promote it."
        return panel.runModal() == .OK ? panel.url : nil
    }

    /// Returns the destination for an export, or nil when cancelled.
    static func chooseExport(suggestedName: String) -> URL? {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [packageType]
        panel.nameFieldStringValue = "\(safeName(suggestedName)).djrig"
        panel.message = "Exports layouts, controls and assets. Secrets, music and machine IDs are not included."
        return panel.runModal() == .OK ? panel.url : nil
    }

    static func safeName(_ name: String) -> String {
        let allowed = name.unicodeScalars.map { scalar -> Character in
            CharacterSet.alphanumerics.contains(scalar) || scalar == "-" ? Character(scalar) : "-"
        }
        let result = String(allowed).trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        return result.isEmpty ? "show" : String(result.prefix(60))
    }
}
