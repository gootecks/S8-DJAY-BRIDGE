import Foundation

enum ShowLayerKind: String, CaseIterable {
    case rig, venue, profile, workspace

    fileprivate var sourceLabel: String {
        rawValue.capitalized
    }
}

/// Named, independently validated snapshots. Only their contents travel with a composed show.
struct ShowLayerStore {
    let directory: URL

    private var layers: URL {
        directory.appendingPathComponent("layers", isDirectory: true)
    }

    func names(_ kind: ShowLayerKind) throws -> [String] {
        guard let folder = try folder(for: kind) else { return [] }
        let entries = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        return try entries.compactMap { entry -> String? in
            guard entry.pathExtension == "djrig" else { return nil }
            let name = entry.deletingPathExtension().lastPathComponent
            guard Self.isSafe(name), try fileType(at: entry) == .typeRegular else { return nil }
            return name
        }.sorted()
    }

    func save(_ kind: ShowLayerKind, name: String, document: ShowDocument) throws {
        try Self.validate(name)
        var snapshot = document
        snapshot.name = name
        let data = try ShowArchive.encode(snapshot)
        guard let folder = try folder(for: kind, create: true) else {
            throw ShowError.ioFailure("Could not create the \(kind.rawValue) layer folder.")
        }
        let file = Self.file(in: folder, named: name)
        let temporary = folder.appendingPathComponent(".\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: temporary) }
        do {
            try data.write(to: temporary, options: .atomic)
            // Publish the fully written file without replacing an existing record, even across processes.
            try FileManager.default.linkItem(at: temporary, to: file)
        } catch {
            if (try? fileType(at: file)) != nil {
                throw ShowError.ioFailure("A \(kind.rawValue) layer named '\(name)' already exists.")
            }
            throw ShowError.ioFailure("Could not save the \(kind.rawValue) layer: \(error.localizedDescription)")
        }
    }

    func compose(_ choices: [ShowLayerKind: String], name: String) throws -> ShowDocument {
        guard ShowDocument.isLabel(name) else {
            throw ShowError.invalid(["Show name must be 1–40 printable characters."])
        }
        var draft = ShowDocument(name: name)
        for kind in ShowLayerKind.allCases {
            guard let selection = choices[kind] else { continue }
            var record = try load(kind, name: selection)
            if kind == .profile {
                draft.profile = record.profile
            }
            if kind == .workspace {
                draft.workspace = record.workspace
            }
            record.name = "\(kind.sourceLabel): \(record.name)"
            draft.base.append(record)
        }
        // Check the inherited structure without rejecting a draft merely for conflicting assignments.
        var count = 0
        guard Self.fits(draft, depth: 0, count: &count) else {
            throw ShowError.invalid(["Too many inherited records."])
        }
        return draft
    }

    private func load(_ kind: ShowLayerKind, name: String) throws -> ShowDocument {
        try Self.validate(name)
        guard let folder = try folder(for: kind) else { throw Self.missing(kind, name) }
        let file = Self.file(in: folder, named: name)
        guard try fileType(at: file) == .typeRegular else { throw Self.missing(kind, name) }
        let document = try ShowArchive.decode(ShowArchive.read(file))
        guard document.name == name else {
            throw ShowError.invalid(["The \(kind.rawValue) layer name does not match its filename."])
        }
        return document
    }

    private func folder(for kind: ShowLayerKind, create: Bool = false) throws -> URL? {
        let kindFolder = layers.appendingPathComponent(kind.rawValue, isDirectory: true)
        if create {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        for path in [layers, kindFolder] {
            if let type = try fileType(at: path) {
                guard type == .typeDirectory else {
                    throw ShowError.ioFailure("The show layer location must be a local directory, not a link or file.")
                }
            } else if create {
                try FileManager.default.createDirectory(at: path, withIntermediateDirectories: false)
            } else {
                return nil
            }
        }
        return kindFolder
    }

    private func fileType(at url: URL) throws -> FileAttributeType? {
        do {
            return try FileManager.default.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType
        } catch let error as CocoaError where error.code == .fileNoSuchFile || error.code == .fileReadNoSuchFile {
            return nil
        }
    }

    private static func missing(_ kind: ShowLayerKind, _ name: String) -> ShowError {
        .ioFailure("No regular \(kind.rawValue) layer named '\(name)' was found.")
    }

    private static func file(in folder: URL, named name: String) -> URL {
        folder.appendingPathComponent("\(name).djrig", isDirectory: false)
    }

    private static func validate(_ name: String) throws {
        guard isSafe(name) else {
            throw ShowError.invalid([
                "Layer names must be 1–29 characters, start with a letter or number, and not end in a space.",
                "Use ASCII letters, numbers, spaces, periods, underscores or hyphens."
            ])
        }
    }

    private static func isSafe(_ name: String) -> Bool {
        let bytes = name.utf8
        guard bytes.count <= 29, let first = bytes.first, isAlphanumeric(first), bytes.last != 32 else { return false }
        return bytes.allSatisfy { isAlphanumeric($0) || [32, 45, 46, 95].contains($0) }
    }

    private static func isAlphanumeric(_ byte: UInt8) -> Bool {
        (48 ... 57).contains(byte) || (65 ... 90).contains(byte) || (97 ... 122).contains(byte)
    }

    private static func fits(_ document: ShowDocument, depth: Int, count: inout Int) -> Bool {
        count += 1
        guard depth <= ShowDocument.maxDepth, count <= ShowLimits.layers else { return false }
        return document.base.allSatisfy { fits($0, depth: depth + 1, count: &count) }
    }
}
