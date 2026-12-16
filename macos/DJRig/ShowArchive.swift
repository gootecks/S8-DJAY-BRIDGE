import Darwin
import Foundation
import S8Views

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
        "equipment", "themes", "visuals", "assets", "base", "modules", "placements"
    ]
    private static let nested: [(String, Set<String>)] = [
        ("bindings", ["id", "control", "scope", "match", "native", "midi", "protectedOverride"]),
        ("equipment", ["id", "kind", "label"]), ("themes", ["name", "accent", "background"]),
        ("visuals", ["name", "theme", "asset"]), ("assets", ["name", "mime", "data"]),
        ("modules", ["id", "deckMode", "footer", "theme", "requires"]),
        ("placements", ["module", "side", "enabled"])
    ]
    private static let macroKeys: Set<String> = ["id", "steps", "timeout"]
    private static let stepKeys: Set<String> = ["kind", "target", "value", "seconds", "condition", "then", "otherwise"]
    /// Inherited records and macro branches each add an array and an object.
    private static let jsonDepth = 2 * (ShowDocument.maxDepth + RigMacroLimits.maxNesting) + 5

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
        try checkContainerDepth(data)
        guard let object = try? JSONSerialization.jsonObject(with: data), let root = object as? [String: Any] else {
            throw ShowError.invalid(["Not a JSON object. Show files use the JSON subset of YAML."])
        }
        if let version = root["version"] as? Int, version > ShowDocument.formatVersion {
            throw ShowError.unsupported("this show needs a newer DJ Rig (format \(version)).")
        }
        var count = 0
        let unknown = documentProblems(root, path: "", depth: 0, count: &count)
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
    static func read(_ url: URL, limit: Int = ShowLimits.packageBytes, label: String = "The package") throws -> Data {
        guard url.isFileURL else { throw ShowError.ioFailure("That is not a local file.") }
        let descriptor = url.withUnsafeFileSystemRepresentation { path in
            path.map { open($0, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC) } ?? -1
        }
        guard descriptor >= 0 else { throw ShowError.ioFailure("Could not open a regular file.") }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        defer { try? handle.close() }
        var info = stat()
        guard fstat(descriptor, &info) == 0, info.st_mode & mode_t(S_IFMT) == mode_t(S_IFREG) else {
            throw ShowError.ioFailure("That is not a regular file.")
        }
        do {
            let data = try handle.read(upToCount: limit + 1) ?? Data()
            guard data.count <= limit else { throw ShowError.tooLarge(label) }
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

    /// Bound all containers before either parser constructs a tree. Duplicate keys could hide unchecked data.
    private static func checkContainerDepth(_ data: Data) throws {
        var containers: [Set<String>?] = []
        var offset = data.startIndex
        while offset < data.endIndex {
            let byte = data[offset]
            switch byte {
            case 0:
                throw ShowError.invalid(["Show files must use UTF-8 JSON."])
            case 0x22:
                let (end, escaped) = try closingQuote(data, after: offset)
                if let index = containers.indices.last, containers[index] != nil, followedByColon(data, after: end) {
                    let key = try jsonKey(data, quotes: offset ... end, escaped: escaped)
                    guard containers[index]?.insert(key).inserted == true else {
                        throw ShowError.invalid(["A JSON object contains duplicate keys."])
                    }
                }
                offset = end
            case 0x5B, 0x7B:
                guard containers.count < jsonDepth else { throw ShowError.invalid(["JSON is nested too deeply."]) }
                containers.append(byte == 0x7B ? [] : nil)
            case 0x5D, 0x7D:
                guard let scope = containers.last, (scope != nil) == (byte == 0x7D) else {
                    throw ShowError.invalid(["Unexpected closing JSON container."])
                }
                containers.removeLast()
            default: break
            }
            offset += 1
        }
    }

    private static func closingQuote(_ data: Data, after start: Int) throws -> (offset: Int, escaped: Bool) {
        var escaped = false
        var offset = start + 1
        while offset < data.endIndex {
            switch data[offset] {
            case 0x22: return (offset, escaped)
            case 0x5C:
                escaped = true
                offset += 1
            default: break
            }
            offset += 1
        }
        throw ShowError.invalid(["Unterminated JSON string."])
    }

    private static func jsonKey(_ data: Data, quotes: ClosedRange<Int>, escaped: Bool) throws -> String {
        if !escaped {
            let bytes = data[(quotes.lowerBound + 1) ..< quotes.upperBound]
            guard let key = String(bytes: bytes, encoding: .utf8) else {
                throw ShowError.invalid(["Show files must use UTF-8 JSON."])
            }
            return key
        }
        guard let key = try? JSONDecoder().decode(String.self, from: data[quotes]) else {
            throw ShowError.invalid(["Invalid escape in a JSON key."])
        }
        return key
    }

    private static func followedByColon(_ data: Data, after offset: Int) -> Bool {
        for index in (offset + 1) ..< data.endIndex {
            switch data[index] {
            case 0x09, 0x0A, 0x0D, 0x20: continue
            default: return data[index] == 0x3A
            }
        }
        return false
    }

    private static func documentProblems(
        _ node: [String: Any], path: String, depth: Int, count: inout Int
    ) -> [String] {
        count += 1
        guard depth <= ShowDocument.maxDepth, count <= ShowLimits.layers else {
            return ["\(path)Too many inherited records."]
        }
        var found = extraKeys(node, allowed: documentKeys, path: path)
        for (key, allowed) in nested {
            for (index, item) in (node[key] as? [Any] ?? []).enumerated() {
                guard let item = item as? [String: Any] else { continue }
                found += extraKeys(item, allowed: allowed, path: "\(path)\(key)[\(index)].")
            }
        }
        for (index, module) in (node["modules"] as? [[String: Any]] ?? []).enumerated() {
            let prefix = "\(path)modules[\(index)]."
            for key in ["deckMode", "footer", "theme", "requires"] where module[key] is NSNull {
                found.append("\(prefix)\(key) must not be null.")
            }
            if let needs = module["requires"] as? [String: Any] {
                found += extraKeys(needs, allowed: RigLayoutRequirements.keys, path: prefix + "requires.")
            }
        }
        found += macroProblems(node["macros"], path: path + "macros")
        if let layout = node["layout"] as? [String: Any] {
            found += RigLayoutDocument.unknownKeys(in: layout, path: path + "layout.")
        }
        for (index, item) in (node["base"] as? [Any] ?? []).enumerated() {
            guard let item = item as? [String: Any] else { continue }
            found += documentProblems(item, path: "\(path)base[\(index)].", depth: depth + 1, count: &count)
        }
        return found
    }

    private static func macroProblems(_ value: Any?, path: String) -> [String] {
        var found: [String] = []
        for (index, item) in (value as? [Any] ?? []).enumerated() {
            guard let item = item as? [String: Any] else { continue }
            let prefix = "\(path)[\(index)]."
            found += extraKeys(item, allowed: macroKeys, path: prefix)
            found += stepProblems(item["steps"], path: prefix + "steps", depth: 1)
        }
        return found
    }

    private static func stepProblems(_ value: Any?, path: String, depth: Int) -> [String] {
        guard let steps = value as? [Any], !steps.isEmpty else { return [] }
        guard depth <= RigMacroLimits.maxNesting else { return ["\(path) is nested too deeply."] }
        var found: [String] = []
        for (index, item) in steps.enumerated() {
            guard let item = item as? [String: Any] else { continue }
            let prefix = "\(path)[\(index)]."
            found += extraKeys(item, allowed: stepKeys, path: prefix)
            if let condition = item["condition"] as? [String: Any] {
                found += extraKeys(condition, allowed: ["fact", "value"], path: prefix + "condition.")
            }
            for branch in ["then", "otherwise"] {
                found += stepProblems(item[branch], path: prefix + branch, depth: depth + 1)
            }
        }
        return found
    }

    private static func extraKeys(_ node: [String: Any], allowed: Set<String>, path: String) -> [String] {
        node.keys.filter { !allowed.contains($0) }.sorted().map { "Unknown key '\(path)\($0)'." }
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
