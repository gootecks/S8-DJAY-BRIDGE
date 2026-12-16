import AppKit

/// Evan r4 and r5 have the same djay mapping ID. Keep the backup outside MIDI Mappings.
package struct EvanUpgrade {
    private let previous: [URL]
    private let backup: URL

    package init?(target: URL) {
        guard target.lastPathComponent == "Kontrol S8 Bridge Evan r5.djayMidiMapping" else { return nil }
        let folder = target.deletingLastPathComponent()
        let names = ["Kontrol S8 Bridge Evan r4.djayMidiMapping", "Kontrol S8 Bridge Evan.djayMidiMapping"]
        previous = names.map { folder.appendingPathComponent($0) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
        guard !previous.isEmpty else { return nil }
        backup = folder.deletingLastPathComponent().appendingPathComponent("Kontrol S8 Bridge old", isDirectory: true)
    }

    @MainActor
    package func confirm() -> Bool {
        let alert = NSAlert()
        alert.messageText = "Move the old Evan mapping and install r5?"
        let names = previous.map(\.lastPathComponent).joined(separator: ", ")
        alert.informativeText = "These mappings share an ID. Move \(names) to \(backup.path) for rollback."
        alert.addButton(withTitle: "Move and Install")
        alert.addButton(withTitle: "Cancel")
        return alert.runModal() == .alertFirstButtonReturn
    }

    package func archive() throws {
        let files = FileManager.default
        try files.createDirectory(at: backup, withIntermediateDirectories: true)
        for file in previous {
            try files.moveItem(at: file, to: backup.appendingPathComponent(file.lastPathComponent))
        }
    }
}
