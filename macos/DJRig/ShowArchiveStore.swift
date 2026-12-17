import Foundation

struct ShowRevision: Codable, Equatable, Identifiable {
    let id: String
    let date: Date
    let note: String
    /// The document format version the revision was written with.
    let version: Int
    let name: String
}

private struct ShowRevisionHeader: Decodable {
    let revision: ShowRevision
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

    func saveLive(_ document: ShowDocument) throws {
        try write(ShowArchive.encode(document), to: live)
    }

    private struct StagedRecord: Codable {
        let package: Data
        let unresolved: [String]
        let baseRevision: String?
    }

    private var legacyUnresolved: URL {
        directory.appendingPathComponent("staged-unresolved.json")
    }

    struct StagedShow {
        let document: ShowDocument
        let unresolved: [String]
        let baseRevision: String?
    }

    func loadStaged() throws -> StagedShow? {
        guard FileManager.default.fileExists(atPath: staged.path) else { return nil }
        // Allow the base64 envelope and its slot list, but keep the package's own byte bound.
        let data = try ShowArchive.read(staged, limit: ShowLimits.packageBytes * 2, label: "The staged show")
        let decoder = JSONDecoder()
        if let record = try? decoder.decode(StagedRecord.self, from: data) {
            return try StagedShow(
                document: ShowArchive.decode(record.package), unresolved: record.unresolved,
                baseRevision: record.baseRevision
            )
        }
        let legacy = try? ShowArchive.read(legacyUnresolved)
        let slots = legacy.flatMap { try? decoder.decode([String].self, from: $0) } ?? []
        return try StagedShow(document: ShowArchive.decode(data), unresolved: slots, baseRevision: nil)
    }

    /// Keep unresolved metadata and its document together across crashes and failed writes.
    func saveStaged(_ document: ShowDocument, unresolved: [String], baseRevision: String?) throws {
        let record = try StagedRecord(
            package: ShowArchive.encode(document), unresolved: unresolved, baseRevision: baseRevision
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.withoutEscapingSlashes]
        try write(encoder.encode(record), to: staged)
    }

    func removeStaged() throws {
        do {
            if FileManager.default.fileExists(atPath: staged.path) {
                try FileManager.default.removeItem(at: staged)
            }
        } catch {
            throw ShowError.ioFailure("Could not discard the staged show: \(error.localizedDescription)")
        }
        try? FileManager.default.removeItem(at: legacyUnresolved)
    }

    // MARK: Revisions

    private static func fileID(_ id: String) -> Bool {
        id.count == 6 && id.allSatisfy(\.isNumber) && id.allSatisfy(\.isASCII)
    }

    private func url(for id: String) -> URL {
        revisionsDirectory.appendingPathComponent("\(id).json")
    }

    /// Legacy envelopes indented the entire package again. Bound the envelope separately
    /// so a package near its byte limit remains recoverable once wrapped with revision metadata.
    private static let revisionBytes = 2 * ShowLimits.packageBytes

    private func revisionIDs() throws -> [String] {
        let names = try FileManager.default.contentsOfDirectory(atPath: revisionsDirectory.path)
        return names.lazy.filter { $0.hasSuffix(".json") }.map { String($0.dropLast(5)) }
            .filter(Self.fileID).sorted(by: >)
    }

    var latestRevisionID: String? {
        try? revisionIDs().first
    }

    /// Readable headers, newest first. A readable header does not establish that restore is safe.
    func revisions() -> [ShowRevision] {
        (try? revisionIDs())?.compactMap { id in
            try? header(in: revisionData(for: id), id: id)
        } ?? []
    }

    private func revisionData(for id: String) throws -> Data {
        guard Self.fileID(id), FileManager.default.fileExists(atPath: url(for: id).path) else {
            throw ShowError.missingRevision
        }
        return try ShowArchive.read(url(for: id), limit: Self.revisionBytes, label: "The revision")
    }

    private func header(in data: Data, id: String) throws -> ShowRevision {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let header = try? decoder.decode(ShowRevisionHeader.self, from: data), header.revision.id == id else {
            throw ShowError.invalid(["Revision \(id) has damaged or mismatched metadata."])
        }
        return header.revision
    }

    func document(revision id: String) throws -> (ShowRevision, ShowDocument) {
        let data = try revisionData(for: id)
        let revision = try header(in: data, id: id)
        guard revision.version <= ShowDocument.formatVersion else {
            throw ShowError.unsupported("revision \(id) was written by a newer DJ Rig.")
        }
        guard let envelope = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              Set(envelope.keys) == ["revision", "document"],
              let metadata = envelope["revision"] as? [String: Any],
              Set(metadata.keys) == ["id", "date", "note", "version", "name"],
              let payload = envelope["document"] as? [String: Any]
        else {
            throw ShowError.invalid(["Revision \(id) has a damaged or incompatible envelope."])
        }
        let document = try ShowArchive.decode(JSONSerialization.data(withJSONObject: payload))
        guard revision.version == document.version, revision.name == document.name else {
            throw ShowError.invalid(["Revision \(id) metadata does not match its show."])
        }
        return (revision, document)
    }

    /// Saves the rollback point without touching older history until the live write succeeds.
    @discardableResult
    func saveRevision(_ document: ShowDocument, note: String, date: Date) throws -> ShowRevision {
        try prepare()
        let last = try (revisionIDs().first).flatMap(Int.init) ?? 0
        guard last < 999_999 else {
            throw ShowError.ioFailure("Show revision numbers are exhausted; existing revisions were kept.")
        }
        let revision = ShowRevision(
            id: String(format: "%06d", last + 1), date: date, note: String(note.prefix(120)),
            version: document.version, name: document.name
        )

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let package = try ShowArchive.encode(document)
        // Both envelope values are encoded by Foundation, never interpolated as JSON text.
        var record = Data(#"{"revision":"#.utf8)
        try record.append(encoder.encode(revision))
        record.append(contentsOf: #","document":"#.utf8)
        record.append(package)
        record.append(contentsOf: "}".utf8)
        guard record.count <= Self.revisionBytes else { throw ShowError.tooLarge("The revision") }
        try write(record, to: url(for: revision.id))
        return revision
    }

    /// Call only after committing the live show. Unknown or damaged files never count toward the cap.
    func pruneRevisions() {
        guard let ids = try? revisionIDs(), ids.count > ShowLimits.revisions else { return }
        var retained = 0
        for id in ids where (try? document(revision: id)) != nil {
            if retained < ShowLimits.revisions {
                retained += 1
            } else {
                try? FileManager.default.removeItem(at: url(for: id))
            }
        }
    }

    func deleteRevision(_ id: String) {
        guard (try? document(revision: id)) != nil else { return }
        try? FileManager.default.removeItem(at: url(for: id))
    }
}
