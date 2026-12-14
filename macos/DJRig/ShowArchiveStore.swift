import Foundation

struct ShowRevision: Codable, Equatable, Identifiable {
    let id: String
    let date: Date
    let note: String
    /// The document format version the revision was written with.
    let version: Int
    let name: String
}

private struct ShowRevisionRecord: Codable {
    let revision: ShowRevision
    let document: ShowDocument
}

/// Local files only: live.json (what performs), staged.json (a preview), revisions/NNNNNN.json.
/// Every write is atomic and goes through the same validation as an import.
struct ShowArchiveStore {
    let directory: URL

    static var standard: ShowArchiveStore {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return ShowArchiveStore(directory: base.appendingPathComponent("DJRig/Shows", isDirectory: true))
    }

    private var live: URL {
        directory.appendingPathComponent("live.json")
    }

    private var staged: URL {
        directory.appendingPathComponent("staged.json")
    }

    private var revisionsDirectory: URL {
        directory.appendingPathComponent("revisions", isDirectory: true)
    }

    private func prepare() throws {
        do {
            try FileManager.default.createDirectory(at: revisionsDirectory, withIntermediateDirectories: true)
        } catch {
            throw ShowError.ioFailure("Could not create the show folder: \(error.localizedDescription)")
        }
    }

    private func write(_ data: Data, to url: URL) throws {
        do {
            try prepare()
            try data.write(to: url, options: .atomic)
        } catch let error as ShowError {
            throw error
        } catch {
            throw ShowError.ioFailure("Could not save: \(error.localizedDescription)")
        }
    }

    private func load(_ url: URL) throws -> ShowDocument? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try ShowArchive.decode(ShowArchive.read(url))
    }

    func loadLive() throws -> ShowDocument? {
        try load(live)
    }

    func loadStaged() throws -> ShowDocument? {
        try load(staged)
    }

    func saveLive(_ document: ShowDocument) throws {
        try write(ShowArchive.encode(document), to: live)
    }

    private var unresolvedFile: URL {
        directory.appendingPathComponent("staged-unresolved.json")
    }

    /// Writes the sidecar first: a crash between the two files leaves the stricter (blocked) state.
    func saveStaged(_ document: ShowDocument, unresolved: [String]) throws {
        let encoded = try ShowArchive.encode(document)
        try write(JSONEncoder().encode(unresolved), to: unresolvedFile)
        try write(encoded, to: staged)
    }

    func loadUnresolved() -> [String] {
        guard let data = try? Data(contentsOf: unresolvedFile) else { return [] }
        return (try? JSONDecoder().decode([String].self, from: data)) ?? []
    }

    func removeStaged() throws {
        do {
            for url in [staged, unresolvedFile] where FileManager.default.fileExists(atPath: url.path) {
                try FileManager.default.removeItem(at: url)
            }
        } catch {
            throw ShowError.ioFailure("Could not discard the staged show: \(error.localizedDescription)")
        }
    }

    // MARK: Revisions

    private static func fileID(_ id: String) -> Bool {
        id.count == 6 && id.allSatisfy(\.isNumber) && id.allSatisfy(\.isASCII)
    }

    private func url(for id: String) -> URL {
        revisionsDirectory.appendingPathComponent("\(id).json")
    }

    private func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }

    /// Readable revisions, newest first. Unreadable files are skipped, never fatal.
    func revisions() -> [ShowRevision] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: revisionsDirectory.path)) ?? []
        return names.filter { $0.hasSuffix(".json") }.map { String($0.dropLast(5)) }
            .filter(Self.fileID).sorted(by: >).compactMap { record(for: $0)?.revision }
    }

    private func record(for id: String) -> ShowRevisionRecord? {
        guard Self.fileID(id), let data = try? ShowArchive.read(url(for: id)) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(ShowRevisionRecord.self, from: data)
    }

    func document(revision id: String) throws -> (ShowRevision, ShowDocument) {
        guard let record = record(for: id) else { throw ShowError.missingRevision }
        guard record.revision.version <= ShowDocument.formatVersion else {
            throw ShowError.unsupported("revision \(id) was written by a newer DJ Rig.")
        }
        let found = record.document.problems()
        guard found.isEmpty else { throw ShowError.invalid(found) }
        return (record.revision, record.document)
    }

    /// Saves a revision and prunes beyond the limit.
    @discardableResult
    func saveRevision(_ document: ShowDocument, note: String, date: Date) throws -> ShowRevision {
        let existing = revisions()
        let next = (existing.compactMap { Int($0.id) }.max() ?? 0) + 1
        let revision = ShowRevision(
            id: String(format: "%06d", next), date: date, note: String(note.prefix(120)),
            version: document.version, name: document.name
        )
        let record = ShowRevisionRecord(revision: revision, document: document)
        try write(encoder().encode(record), to: url(for: revision.id))
        for old in existing.dropFirst(ShowLimits.revisions - 1) {
            try? FileManager.default.removeItem(at: url(for: old.id))
        }
        return revision
    }

    func deleteRevision(_ id: String) {
        guard Self.fileID(id) else { return }
        try? FileManager.default.removeItem(at: url(for: id))
    }
}
