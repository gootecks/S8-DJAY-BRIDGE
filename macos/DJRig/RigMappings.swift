import Foundation

enum RigLayout: String, CaseIterable {
    case standard = "default"
    case evan

    var name: String {
        switch self {
        case .standard: "Default"
        case .evan: "Evan"
        }
    }

    var mappingPrefix: String {
        switch self {
        case .standard: "Kontrol S8 Bridge r"
        case .evan: "Kontrol S8 Bridge Evan r"
        }
    }
}

struct RigMappings {
    let source: URL
    let destination: URL

    static var bundled: RigMappings {
        let resources = Bundle.main.resourceURL ?? Bundle.main.bundleURL
        return RigMappings(
            source: resources.appendingPathComponent("Mappings", isDirectory: true),
            destination: FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Music/djay/MIDI Mappings", isDirectory: true)
        )
    }

    func prepare(_ layout: RigLayout) throws -> RigMappingPlan {
        let files = try FileManager.default.contentsOfDirectory(at: source, includingPropertiesForKeys: nil)
        let selected = try newestMapping(for: layout, in: files)
        let alternate = try newestMapping(for: layout == .standard ? .evan : .standard, in: files)
        return RigMappingPlan(selected: selected, mappings: [selected, alternate], destination: destination)
    }

    private func newestMapping(for layout: RigLayout, in files: [URL]) throws -> URL {
        let matches = files.lazy.compactMap { file -> (url: URL, revision: Int)? in
            let name = file.deletingPathExtension().lastPathComponent
            guard file.pathExtension == "djayMidiMapping", name.hasPrefix(layout.mappingPrefix),
                  let revision = Int(name.dropFirst(layout.mappingPrefix.count)) else { return nil }
            return (file, revision)
        }
        guard let newest = matches.max(by: { $0.revision < $1.revision }) else {
            throw RigHardwareError("DJ Rig is missing its bundled \(layout.rawValue) mapping.")
        }
        return newest.url
    }
}

struct RigMappingPlan {
    let selected: URL
    let mappings: [URL]
    let destination: URL

    var selectionInstruction: String {
        let name = selected.deletingPathExtension().lastPathComponent
        return "In djay, select \(name) for Kontrol S8 MIDI Full."
    }

    /// Records the required restart before copying, including if only one copy succeeds.
    func installMissing(beforeCopying: () throws -> Void) throws -> Bool {
        let files = FileManager.default
        var isFolder: ObjCBool = false
        guard files.fileExists(atPath: destination.path, isDirectory: &isFolder), isFolder.boolValue else {
            throw RigHardwareError("djay's MIDI Mappings folder is missing. Open djay Pro once, then try again.")
        }
        var copied = false
        for mapping in mappings {
            let target = destination.appendingPathComponent(mapping.lastPathComponent)
            guard !files.fileExists(atPath: target.path) else { continue }
            if !copied {
                try beforeCopying()
            }
            try files.copyItem(at: mapping, to: target)
            copied = true
        }
        return copied
    }
}
