import Foundation

struct ShowImportReport: Equatable {
    let document: ShowDocument
    let unresolvedEquipment: [String]
    let warnings: [String]
}

/// `.djrig` packages: a single JSON document (a strict subset of YAML 1.2) with assets embedded as base64.
/// Decoding validates everything before returning; nothing here touches live state or arbitrary paths.
enum ShowArchive {
    private static let documentKeys: Set<String> = [
        "schema", "version", "name", "profile", "workspace", "bindings", "macros", "layout",
        "equipment", "themes", "visuals", "assets", "base"
    ]
    private static let nested: [String: Set<String>] = [
        "equipment": ["id", "kind", "label"], "themes": ["name", "accent", "background"],
        "visuals": ["name", "theme", "asset"], "assets": ["name", "mime", "data"]
    ]

    static func encode(_ document: ShowDocument) throws -> Data {
        let found = document.problems()
        guard found.isEmpty else { throw ShowError.invalid(found) }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(document)
        guard data.count <= ShowLimits.packageBytes else { throw ShowError.tooLarge("The package") }
        return data
    }

    /// Parses untrusted bytes. Throws every problem found; never returns a partial document.
    static func decode(_ data: Data) throws -> ShowDocument {
        guard data.count <= ShowLimits.packageBytes else { throw ShowError.tooLarge("The package") }
        guard let object = try? JSONSerialization.jsonObject(with: data), let root = object as? [String: Any] else {
            throw ShowError.invalid(["Not a JSON object. Show files use the JSON subset of YAML."])
        }
        if let version = root["version"] as? Int, version > ShowDocument.formatVersion {
            throw ShowError.unsupported("this show needs a newer DJ Rig (format \(version)).")
        }
        let unknown = unknownKeys(root, path: "")
        guard unknown.isEmpty else { throw ShowError.invalid(unknown) }
        let document: ShowDocument
        do {
            document = try JSONDecoder().decode(ShowDocument.self, from: data)
        } catch {
            throw ShowError.invalid(["Structure is invalid: \(describe(error))"])
        }
        let found = document.problems()
        guard found.isEmpty else { throw ShowError.invalid(found) }
        return document
    }

    /// Reads a user-chosen regular file with a hard byte bound, without trusting its reported size.
    static func read(_ url: URL) throws -> Data {
        let values = try? url.resourceValues(forKeys: [.isRegularFileKey])
        guard values?.isRegularFile == true else { throw ShowError.ioFailure("That is not a regular file.") }
        do {
            let handle = try FileHandle(forReadingFrom: url)
            defer { try? handle.close() }
            let data = try handle.read(upToCount: ShowLimits.packageBytes + 1) ?? Data()
            guard data.count <= ShowLimits.packageBytes else { throw ShowError.tooLarge("The package") }
            return data
        } catch let error as ShowError {
            throw error
        } catch {
            throw ShowError.ioFailure("Could not read the file: \(error.localizedDescription)")
        }
    }

    /// Replaces package equipment slots with local names, in the slots and in device bindings.
    /// Slots left unmapped and not already known locally are reported unresolved.
    static func resolve(
        _ document: ShowDocument, equipment map: [String: String], known: Set<String>
    ) throws -> (document: ShowDocument, unresolved: [String]) {
        let bad = map.filter { !known.contains($0.value) }.keys.sorted()
        guard bad.isEmpty else {
            let roles = known.sorted().joined(separator: ", ")
            throw ShowError.invalid(bad.map { "Equipment '\($0)' can only map to: \(roles)." })
        }
        var seen = Set<String>()
        let rewritten = rewrite(document, map: map, seen: &seen)
        let unresolved = seen.filter { map[$0] == nil && !known.contains($0) }.sorted()
        let found = rewritten.problems()
        guard found.isEmpty else { throw ShowError.invalid(found) }
        return (rewritten, unresolved)
    }

    /// Equipment slots a document (and its bases) still names that are not local equipment.
    static func openSlots(_ document: ShowDocument, known: Set<String>) -> [String] {
        var seen = Set<String>()
        _ = rewrite(document, map: [:], seen: &seen)
        return seen.filter { !known.contains($0) }.sorted()
    }

    private static func rewrite(_ doc: ShowDocument, map: [String: String], seen: inout Set<String>) -> ShowDocument {
        var out = doc
        for index in out.equipment.indices {
            let id = out.equipment[index].id
            seen.insert(id)
            if let target = map[id] {
                out.equipment[index].id = target
            }
        }
        for index in out.bindings.indices {
            let match = out.bindings[index].match
            guard out.bindings[index].scope == .device, match != "*" else { continue }
            seen.insert(match)
            if let target = map[match] {
                out.bindings[index].match = target
            }
        }
        out.base = out.base.map { rewrite($0, map: map, seen: &seen) }
        return out
    }

    private static func unknownKeys(_ node: [String: Any], path: String) -> [String] {
        var found = node.keys.filter { !documentKeys.contains($0) }.sorted().map { "Unknown key '\(path)\($0)'." }
        for (key, allowed) in nested {
            for (index, item) in (node[key] as? [Any] ?? []).enumerated() {
                guard let dictionary = item as? [String: Any] else { continue }
                found += dictionary.keys.filter { !allowed.contains($0) }.sorted()
                    .map { "Unknown key '\(path)\(key)[\(index)].\($0)'." }
            }
        }
        for (index, item) in (node["base"] as? [Any] ?? []).enumerated() {
            guard let dictionary = item as? [String: Any] else { continue }
            found += unknownKeys(dictionary, path: "\(path)base[\(index)].")
        }
        return found
    }

    private static func describe(_ error: Error) -> String {
        guard let decoding = error as? DecodingError else { return error.localizedDescription }
        switch decoding {
        case let .keyNotFound(key, _): return "missing '\(key.stringValue)'."
        case let .typeMismatch(_, context), let .valueNotFound(_, context), let .dataCorrupted(context):
            let path = context.codingPath.map(\.stringValue).joined(separator: ".")
            return path.isEmpty ? "wrong value type." : "wrong value at '\(path)'."
        @unknown default: return "unreadable."
        }
    }
}
