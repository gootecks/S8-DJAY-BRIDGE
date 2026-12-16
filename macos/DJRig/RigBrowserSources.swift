import Foundation

/// A service is not a snapshot, even when some of its tracks occur in the collection.
enum OnlineCatalog: String, CaseIterable, Sendable {
    case appleMusic = "Apple Music"
    case soundCloud = "SoundCloud"
    case liveSearch = "Live search"
}

/// Built by the background snapshot loader. Never scan a directory, resolve a bookmark
/// or touch the filesystem during a turn, search or render.
struct BrowserFiles: Equatable, Sendable {
    private struct Group: Equatable, Sendable {
        var indices: [Int] = []
        var missing = 0
    }

    let folders: [URL]
    private let groups: [URL?: Group]
    private let duplicateNames: Set<String>

    init(_ tracks: [BrowserEntry]) {
        var groups: [URL?: Group] = [:]
        var names: Set<String> = []
        var duplicates: Set<String> = []
        for (index, entry) in tracks.enumerated() {
            guard let url = entry.track.localRecording else { continue }
            let folder = url.deletingLastPathComponent()
            if groups[folder] == nil, !names.insert(folder.lastPathComponent).inserted {
                duplicates.insert(folder.lastPathComponent)
            }
            let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isReadableKey])
            if values?.isRegularFile == true, values?.isReadable == true {
                groups[folder, default: Group()].indices.append(index)
                groups[nil, default: Group()].indices.append(index)
            } else {
                groups[folder, default: Group()].missing += 1
                groups[nil, default: Group()].missing += 1
            }
        }
        self.groups = groups
        duplicateNames = duplicates
        folders = groups.keys.compactMap { $0 }.sorted {
            $0.path.localizedStandardCompare($1.path) == .orderedAscending
        }
    }

    func label(_ folder: URL?) -> String {
        guard let folder else { return "My Files" }
        let name = folder.lastPathComponent
        return "My Files · \(duplicateNames.contains(name) ? folder.path : name)"
    }

    func contains(_ folder: URL) -> Bool {
        groups[folder] != nil
    }

    func rows(in folder: URL?, tracks: [BrowserEntry]) -> [BrowserEntry] {
        groups[folder]?.indices.map { tracks[$0] } ?? []
    }

    func missing(in folder: URL?) -> Int {
        groups[folder]?.missing ?? 0
    }

    func unavailableReason(_ folder: URL?) -> String? {
        guard let group = groups[folder] else {
            return folder == nil ? "No unique local file paths in the library." : "Folder no longer in the library."
        }
        return group.indices.isEmpty ? "No readable files. Check the drive and permissions, then reload." : nil
    }
}

extension RigCatalog {
    func unavailableReason(_ source: BrowserSource) -> String? {
        switch source {
        case .unsupported:
            "Not in the library copy. Search and load in djay, not DJ Rig."
        case let .myFiles(folder):
            files.unavailableReason(folder)
        case .favorites where favoriteIDs.isEmpty:
            "No Favorites or Favourites playlist in the library. Service favorites stay in djay."
        default:
            nil
        }
    }
}

extension RigBrowser {
    var canSearchSource: Bool {
        source != .linked && catalog.contains(source) && catalog.unavailableReason(source) == nil
    }

    var sourceNotice: String? {
        if case .unsupported = source {
            return catalog.unavailableReason(source)
        }
        guard hasLoadedCatalog else { return nil }
        if let reason = catalog.unavailableReason(source) {
            return reason
        }
        switch source {
        case .myFiles:
            return "Readable library files at last reload. Browse only; protected loading is not verified."
        case .favorites:
            return "Favorites and Favourites playlists, not service favorites. Browse only; loading is not verified."
        default:
            return nil
        }
    }
}
