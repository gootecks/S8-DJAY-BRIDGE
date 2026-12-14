import Foundation

/// A saved preference, not evidence of what a running djay has in memory. Only ever
/// return a file already accepted by the installed-mapping reader, never a preference URL.
enum S8SavedMapping {
    @MainActor
    static func selection(in installed: [URL]) -> URL? {
        let containers = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Containers")
        let preferences = RigLiveProbe.djayIDs.map { identifier in
            containers.appendingPathComponent("\(identifier)/Data/Library/Preferences/\(identifier).plist")
        }
        return selection(in: installed, preferences: preferences)
    }

    static func selection(in installed: [URL], preferences: [URL]) -> URL? {
        guard !installed.isEmpty else { return nil }
        var selected: URL?
        for file in preferences {
            guard let data = try? Data(contentsOf: file),
                  let settings = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
                  let path = settings["Kontrol S8 MIDI Full.midiConfiguration"] as? String else { continue }
            // The container's Music directory links to the user's Music directory.
            let saved = URL(fileURLWithPath: path).resolvingSymlinksInPath()
            guard path.hasPrefix("/"), let match = installed.first(where: {
                $0.lastPathComponent == saved.lastPathComponent && $0.resolvingSymlinksInPath() == saved
            }), selected == nil || selected == match else { return nil }
            selected = match
        }
        return selected
    }
}
