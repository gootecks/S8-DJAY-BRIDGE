import Foundation

extension KeyedDecodingContainer {
    /// An omitted field can use its legacy default; an explicit null is not that default.
    func decodeWhenPresent<Value: Decodable>(_ type: Value.Type, forKey key: Key) throws -> Value? {
        contains(key) ? try decode(type, forKey: key) : nil
    }
}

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
        pages = try container.decodeWhenPresent([String].self, forKey: .pages) ?? []
        widgets = try container.decodeWhenPresent([String].self, forKey: .widgets) ?? []
        providers = try container.decodeWhenPresent([String].self, forKey: .providers) ?? []
        actions = try container.decodeWhenPresent([String].self, forKey: .actions) ?? []
        hardware = try container.decodeWhenPresent([String].self, forKey: .hardware) ?? []
        integrations = try container.decodeWhenPresent([String].self, forKey: .integrations) ?? []
    }

    package static let keys: Set<String> = ["pages", "widgets", "providers", "actions", "hardware", "integrations"]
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
        widgets: ["main", "footer", "page-strip", "partner-footer", "status-footer", "waveform"],
        providers: ["deck-state", "local-library", "linked-library", "waveform-analysis"],
        actions: ["page", "browse", "select-deck", "page-rule", "zoom-waveform"],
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

/// Automatic pages may follow transport without taking over list navigation.
public struct RigPageRule: Equatable, Codable {
    public var idle: RigPage
    public var playing: RigPage

    public init(idle: RigPage, playing: RigPage) {
        self.idle = idle
        self.playing = playing
    }

    fileprivate static func permits(_ page: RigPage) -> Bool {
        page == .deck || page == .coach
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
    public var pageRules: [String: RigPageRule]
    /// Resolved show overrides. Never part of a standalone layout or the saved local defaults.
    package var showSurfaces: [String: RigPageLayout] = [:]

    private enum CodingKeys: String, CodingKey { case schema, name, layout, surfaces, requires, pageRules }

    public init(
        name: String, layout: RigPageLayout, surfaces: [String: RigPageLayout] = [:],
        requires: RigLayoutRequirements = RigLayoutRequirements(widgets: ["main", "footer"]),
        pageRules: [String: RigPageRule] = [:]
    ) {
        schema = Self.schema
        self.name = name
        self.layout = layout
        self.surfaces = surfaces
        self.requires = requires
        self.pageRules = pageRules
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schema = try container.decode(String.self, forKey: .schema)
        name = try container.decode(String.self, forKey: .name)
        layout = try container.decode(RigPageLayout.self, forKey: .layout)
        surfaces = try container.decodeWhenPresent([String: RigPageLayout].self, forKey: .surfaces) ?? [:]
        requires = try container.decodeWhenPresent(RigLayoutRequirements.self, forKey: .requires)
            ?? RigLayoutRequirements()
        pageRules = try container.decodeWhenPresent([String: RigPageRule].self, forKey: .pageRules) ?? [:]
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(schema, forKey: .schema)
        try container.encode(name, forKey: .name)
        try container.encode(layout, forKey: .layout)
        try container.encode(surfaces, forKey: .surfaces)
        try container.encode(requires, forKey: .requires)
        if !pageRules.isEmpty {
            try container.encode(pageRules, forKey: .pageRules)
        }
    }

    public func resolved(for side: PanelSide) -> RigPageLayout {
        let key = side == .left ? "left" : "right"
        return showSurfaces[key] ?? surfaces[key] ?? layout
    }

    public func exported() throws -> Data {
        let found = problems()
        guard found.isEmpty else { throw RigLayoutImportError(found) }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(self)
        try Self.checkSize(data)
        return data
    }

    private static func checkSize(_ data: Data) throws {
        guard data.count <= maximumBytes else {
            throw RigLayoutImportError(["Layout file is larger than \(maximumBytes / 1024) KiB."])
        }
    }

    /// Decodes and validates untrusted JSON. Throws every problem found, never a partial document.
    public static func imported(
        _ data: Data, capabilities: RigLayoutCapabilities = .current
    ) throws -> RigLayoutDocument {
        try checkSize(data)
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
        for (key, rule) in pageRules.sorted(by: { $0.key < $1.key }) {
            guard key == "left" || key == "right" else {
                found.append("Unknown page-rule surface '\(key)'; use left or right.")
                continue
            }
            for (condition, page) in [("idle", rule.idle), ("playing", rule.playing)] where !RigPageRule.permits(page) {
                found.append("Page rule for \(key) (\(condition)) must use deck or coach, not '\(page.rawValue)'.")
            }
        }
        found.append(contentsOf: capabilities.missing(requires).map { "Not available in this rig: \($0)." })
        return found
    }

    package static func unknownKeys(in root: [String: Any], path: String = "") -> [String] {
        func extra(_ dictionary: Any?, allowed: Set<String>, path: String) -> [String] {
            guard let dictionary = dictionary as? [String: Any] else { return [] }
            return dictionary.keys.filter { !allowed.contains($0) }.sorted().map { "Unknown key '\(path)\($0)'." }
        }
        func layoutKeys(_ value: Any?, path: String) -> [String] {
            var found = extra(value, allowed: ["accent", "main", "footer", "footerModule", "deckMode"], path: path)
            let box: Set = ["x", "y", "width", "height"]
            let inner = value as? [String: Any]
            found += extra(inner?["main"], allowed: box, path: path + "main.")
            found += extra(inner?["footer"], allowed: box, path: path + "footer.")
            return found
        }
        let keys: Set = ["schema", "name", "layout", "surfaces", "requires", "pageRules"]
        var found = extra(root, allowed: keys, path: path)
        found += layoutKeys(root["layout"], path: path + "layout.")
        found += extra(root["requires"], allowed: RigLayoutRequirements.keys, path: path + "requires.")
        if let surfaces = root["surfaces"] as? [String: Any] {
            for key in surfaces.keys.sorted() {
                found += layoutKeys(surfaces[key], path: path + "surfaces.\(key).")
            }
        }
        if let rules = root["pageRules"] as? [String: Any] {
            for key in rules.keys.sorted() {
                found += extra(rules[key], allowed: ["idle", "playing"], path: path + "pageRules.\(key).")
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
