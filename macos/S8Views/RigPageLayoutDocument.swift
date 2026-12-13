import Foundation

/// What a shared layout needs from the rig. Every entry must name something the rig actually has.
public struct RigLayoutRequirements: Equatable, Codable {
    public var pages: [String]
    public var widgets: [String]
    public var providers: [String]
    public var actions: [String]
    public var hardware: [String]
    public var integrations: [String]

    public init(
        pages: [String] = [], widgets: [String] = [], providers: [String] = [], actions: [String] = [],
        hardware: [String] = [], integrations: [String] = []
    ) {
        self.pages = pages
        self.widgets = widgets
        self.providers = providers
        self.actions = actions
        self.hardware = hardware
        self.integrations = integrations
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        pages = try container.decodeIfPresent([String].self, forKey: .pages) ?? []
        widgets = try container.decodeIfPresent([String].self, forKey: .widgets) ?? []
        providers = try container.decodeIfPresent([String].self, forKey: .providers) ?? []
        actions = try container.decodeIfPresent([String].self, forKey: .actions) ?? []
        hardware = try container.decodeIfPresent([String].self, forKey: .hardware) ?? []
        integrations = try container.decodeIfPresent([String].self, forKey: .integrations) ?? []
    }

    static let keys: Set<String> = ["pages", "widgets", "providers", "actions", "hardware", "integrations"]
}

public struct RigLayoutCapabilities: Equatable {
    public var pages: Set<String>
    public var widgets: Set<String>
    public var providers: Set<String>
    public var actions: Set<String>
    public var hardware: Set<String>
    public var integrations: Set<String>

    public init(
        pages: Set<String>, widgets: Set<String>, providers: Set<String>, actions: Set<String>,
        hardware: Set<String>, integrations: Set<String>
    ) {
        self.pages = pages
        self.widgets = widgets
        self.providers = providers
        self.actions = actions
        self.hardware = hardware
        self.integrations = integrations
    }

    public static let current = RigLayoutCapabilities(
        pages: Set(RigPage.allCases.map(\.rawValue)),
        widgets: ["main", "footer", "page-strip"],
        providers: ["deck-state", "local-library", "linked-library"],
        actions: ["page", "browse", "select-deck"],
        hardware: ["s8"],
        integrations: ["djay", "djaykit"]
    )

    /// Names the document asks for that are not available, as "kind 'name'".
    public func missing(_ needs: RigLayoutRequirements) -> [String] {
        func gaps(_ kind: String, _ wanted: [String], _ have: Set<String>) -> [String] {
            wanted.filter { !have.contains($0) }.map { "\(kind) '\($0)'" }
        }
        return gaps("page", needs.pages, pages) + gaps("widget", needs.widgets, widgets)
            + gaps("provider", needs.providers, providers) + gaps("action", needs.actions, actions)
            + gaps("hardware", needs.hardware, hardware) + gaps("integration", needs.integrations, integrations)
    }
}

public struct RigLayoutImportError: Error, Equatable, CustomStringConvertible {
    public let problems: [String]

    public init(_ problems: [String]) {
        self.problems = problems
    }

    public var description: String {
        problems.joined(separator: "\n")
    }
}

/// A declarative, shareable layout: data only, no code. Surface entries override the base per panel side.
public struct RigLayoutDocument: Equatable, Codable {
    public static let schema = "rig-layout/1"
    public static let maximumBytes = 65536

    public var schema: String
    public var name: String
    public var layout: RigPageLayout
    public var surfaces: [String: RigPageLayout]
    public var requires: RigLayoutRequirements

    public init(
        name: String, layout: RigPageLayout, surfaces: [String: RigPageLayout] = [:],
        requires: RigLayoutRequirements = RigLayoutRequirements(widgets: ["main", "footer"])
    ) {
        schema = Self.schema
        self.name = name
        self.layout = layout
        self.surfaces = surfaces
        self.requires = requires
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schema = try container.decode(String.self, forKey: .schema)
        name = try container.decode(String.self, forKey: .name)
        layout = try container.decode(RigPageLayout.self, forKey: .layout)
        surfaces = try container.decodeIfPresent([String: RigPageLayout].self, forKey: .surfaces) ?? [:]
        requires = try container.decodeIfPresent(RigLayoutRequirements.self, forKey: .requires)
            ?? RigLayoutRequirements()
    }

    public func resolved(for side: PanelSide) -> RigPageLayout {
        surfaces[side == .left ? "left" : "right"] ?? layout
    }

    public func exported() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }

    /// Decodes and validates untrusted JSON. Throws every problem found, never a partial document.
    public static func imported(
        _ data: Data, capabilities: RigLayoutCapabilities = .current
    ) throws -> RigLayoutDocument {
        guard data.count <= maximumBytes else {
            throw RigLayoutImportError(["Layout file is larger than \(maximumBytes / 1024) KiB."])
        }
        guard let object = try? JSONSerialization.jsonObject(with: data), let root = object as? [String: Any] else {
            throw RigLayoutImportError(["Layout file is not a JSON object."])
        }
        var found = unknownKeys(in: root)
        let document: RigLayoutDocument
        do {
            document = try JSONDecoder().decode(RigLayoutDocument.self, from: data)
        } catch {
            throw RigLayoutImportError(found + ["Layout structure is invalid: \(describe(error))"])
        }
        found.append(contentsOf: document.problems(capabilities: capabilities))
        if !found.isEmpty {
            throw RigLayoutImportError(found)
        }
        return document
    }

    public func problems(capabilities: RigLayoutCapabilities = .current) -> [String] {
        var found: [String] = []
        if schema != Self.schema {
            found.append("Unsupported schema '\(schema)'; expected \(Self.schema).")
        }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasControl = name.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
        if trimmed.isEmpty || name.count > 40 || hasControl {
            found.append("Name must be 1–40 printable characters.")
        }
        found.append(contentsOf: layout.problems)
        for (key, value) in surfaces.sorted(by: { $0.key < $1.key }) {
            guard key == "left" || key == "right" else {
                found.append("Unknown surface '\(key)'; use left or right.")
                continue
            }
            found.append(contentsOf: value.problems.map { "Surface \(key): \($0)" })
        }
        found.append(contentsOf: capabilities.missing(requires).map { "Not available in this rig: \($0)." })
        return found
    }

    private static func unknownKeys(in root: [String: Any]) -> [String] {
        func extra(_ dictionary: Any?, allowed: Set<String>, path: String) -> [String] {
            guard let dictionary = dictionary as? [String: Any] else { return [] }
            return dictionary.keys.filter { !allowed.contains($0) }.sorted().map { "Unknown key '\(path)\($0)'." }
        }
        func layoutKeys(_ value: Any?, path: String) -> [String] {
            var found = extra(value, allowed: ["accent", "main", "footer"], path: path)
            let box: Set = ["x", "y", "width", "height"]
            let inner = value as? [String: Any]
            found += extra(inner?["main"], allowed: box, path: path + "main.")
            found += extra(inner?["footer"], allowed: box, path: path + "footer.")
            return found
        }
        var found = extra(root, allowed: ["schema", "name", "layout", "surfaces", "requires"], path: "")
        found += layoutKeys(root["layout"], path: "layout.")
        found += extra(root["requires"], allowed: RigLayoutRequirements.keys, path: "requires.")
        if let surfaces = root["surfaces"] as? [String: Any] {
            for key in surfaces.keys.sorted() {
                found += layoutKeys(surfaces[key], path: "surfaces.\(key).")
            }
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
