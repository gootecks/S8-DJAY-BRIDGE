#if DEBUG
    import AVFoundation
    import CryptoKit
    import Foundation
    import UniformTypeIdentifiers

    struct ProofBrowseCatalog: Sendable {
        private struct Node: Hashable, Sendable {
            let device: UInt64
            let inode: UInt64
        }

        private struct Snapshot: Equatable, Sendable {
            let directory: Node
            let files: [ProofFile]

            func revision(scope: String) -> String {
                var hash = SHA256()
                hash.update(data: Data("\(scope)\n\(directory.device):\(directory.inode)\n".utf8))
                for file in files {
                    let node = "\(file.device):\(file.inode)"
                    let record = "\(file.url.absoluteString) \(node) \(file.locator) \(file.digest)\n"
                    hash.update(data: Data(record.utf8))
                }
                return hash.finalize().map { String(format: "%02x", $0) }.joined()
            }
        }

        private static let maxFiles = 16
        private static let maxBytes = 64 * 1024 * 1024

        let scope: String
        let revision: String
        let source: BrowserSource
        let catalog: RigCatalog
        let files: [String: ProofFile]
        private let folder: URL
        private let snapshot: Snapshot

        private init(folder: URL, snapshot: Snapshot, tracks: [BrowserTrack]) {
            self.folder = folder
            self.snapshot = snapshot
            scope = folder.absoluteString
            revision = snapshot.revision(scope: scope)
            source = .playlist(scope)
            let entries = tracks.map { BrowserEntry(id: $0.id, track: $0) }
            catalog = RigCatalog(
                tracks: entries,
                playlists: [BrowserPlaylist(id: scope, name: folder.lastPathComponent, entries: entries, missing: 0)],
                history: [], historyMissing: 0
            )
            files = Dictionary(uniqueKeysWithValues: zip(tracks.map(\.id), snapshot.files))
        }

        static func canonicalFolder(_ folder: URL) throws -> URL {
            guard folder.isFileURL, (folder.host ?? "").isEmpty, folder.query == nil, folder.fragment == nil else {
                throw ProofFailure("Browse requires a local folder URL.")
            }
            _ = try directoryInfo(folder)
            let canonical = folder.resolvingSymlinksInPath().standardizedFileURL
            _ = try directoryInfo(canonical)
            return canonical
        }

        static func load(folder: URL) async throws -> Self {
            let before = try scan(folder)
            var tracks: [BrowserTrack] = []
            for file in before.files {
                try Task.checkCancellation()
                try await tracks.append(track(file))
            }
            let loaded = Self(folder: folder, snapshot: before, tracks: tracks)
            try loaded.validate()
            return loaded
        }

        func validate() throws {
            guard try Self.scan(folder) == snapshot else {
                throw ProofFailure("Browse folder catalog changed; the displayed selection is stale.")
            }
        }

        private static func scan(_ folder: URL) throws -> Snapshot {
            let before = try directoryInfo(folder)
            let urls = try FileManager.default.contentsOfDirectory(
                at: folder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]
            ).filter { UTType(filenameExtension: $0.pathExtension)?.conforms(to: .audio) == true }
                .sorted { $0.lastPathComponent.utf8.lexicographicallyPrecedes($1.lastPathComponent.utf8) }
            guard (1 ... maxFiles).contains(urls.count) else {
                throw ProofFailure("Browse requires 1–\(maxFiles) visible audio files in one folder.")
            }
            var remaining = maxBytes
            for url in urls {
                guard url.lastPathComponent.rangeOfCharacter(from: .controlCharacters) == nil else {
                    throw ProofFailure("Browse rejects filenames with control or formatting characters.")
                }
                let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
                guard attributes[.type] as? FileAttributeType == .typeRegular,
                      let size = (attributes[.size] as? NSNumber)?.intValue, size > 0, size <= remaining
                else { throw ProofFailure("Browse requires regular, nonempty audio files totaling at most 64 MiB.") }
                remaining -= size
            }
            var seen = Set<Node>()
            var locators = Set<String>()
            let files = try urls.map { url in
                let file = try ProofFile.read(url)
                let node = Node(device: file.device, inode: file.inode)
                guard seen.insert(node).inserted, locators.insert(file.locator).inserted else {
                    throw ProofFailure("Browse folder contains duplicate file identities.")
                }
                return file
            }
            let after = try directoryInfo(folder)
            guard before == after else { throw ProofFailure("Browse folder changed during the catalog read.") }
            return Snapshot(directory: after.0, files: files)
        }

        private static func directoryInfo(_ folder: URL) throws -> (Node, Date) {
            let attributes = try FileManager.default.attributesOfItem(atPath: folder.path)
            guard attributes[.type] as? FileAttributeType == .typeDirectory,
                  let device = (attributes[.systemNumber] as? NSNumber)?.uint64Value,
                  let inode = (attributes[.systemFileNumber] as? NSNumber)?.uint64Value,
                  let modified = attributes[.modificationDate] as? Date
            else { throw ProofFailure("Browse folder must be a real directory, not an alias or symlink.") }
            return (Node(device: device, inode: inode), modified)
        }

        private static func track(_ file: ProofFile) async throws -> BrowserTrack {
            let asset = AVURLAsset(url: file.url)
            let duration = try await asset.load(.duration).seconds
            let audio = try await asset.loadTracks(withMediaType: .audio)
            guard duration.isFinite, duration > 0, duration < Double(Int.max), !audio.isEmpty
            else { throw ProofFailure("Unreadable audio media: \(file.url.lastPathComponent)") }
            let metadata = try await asset.load(.commonMetadata)
            let title = try await text(.commonIdentifierTitle, in: metadata)
            let artist = try await text(.commonIdentifierArtist, in: metadata)
            return BrowserTrack(id: file.locator, title: title, artist: artist, duration: duration)
        }

        private static func text(
            _ identifier: AVMetadataIdentifier, in metadata: [AVMetadataItem]
        ) async throws -> String? {
            for item in AVMetadataItem.metadataItems(from: metadata, filteredByIdentifier: identifier) {
                guard let value = try await item.load(.stringValue) else { continue }
                if !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    return value
                }
            }
            return nil
        }
    }
#endif
