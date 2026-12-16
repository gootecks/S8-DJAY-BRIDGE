import Foundation
import S8Views

enum ShowError: LocalizedError, Equatable {
    case locked
    case invalid([String])
    case tooLarge(String)
    case unsupported(String)
    case unresolvedEquipment([String])
    case noStaged
    case missingRevision
    case ioFailure(String)

    var errorDescription: String? {
        switch self {
        case .locked: "Performance Lock is on. Unlock before changing the show configuration."
        case let .invalid(problems): "Invalid show file:\n" + problems.prefix(12).joined(separator: "\n")
        case let .tooLarge(what): "\(what) is too large."
        case let .unsupported(what): "Unsupported: \(what)"
        case let .unresolvedEquipment(ids):
            "Choose local equipment for: " + ids.joined(separator: ", ") + "."
        case .noStaged: "Nothing is staged."
        case .missingRevision: "That revision no longer exists."
        case let .ioFailure(message): message
        }
    }
}

/// A piece of equipment a show expects, by logical slot id. Never a machine or device identifier.
struct ShowEquipment: Codable, Equatable {
    var id: String
    var kind: String
    var label: String
}

struct ShowTheme: Codable, Equatable {
    var name: String
    var accent: String
    var background: String?
}

struct ShowAsset: Codable, Equatable {
    var name: String
    var mime: String
    /// Base64 of a small PNG or JPEG. Music and arbitrary files are not accepted.
    var data: String
}

struct ShowVisual: Codable, Equatable {
    var name: String
    var theme: String?
    var asset: String?
}

/// The versioned, declarative show record: JSON only, no code, no paths.
struct ShowDocument: Codable, Equatable {
    static let schema = "djrig-show/1"
    static let formatVersion = 1
    static let maxDepth = 3

    var schema: String = ShowDocument.schema
    var version: Int = ShowDocument.formatVersion
    var name: String
    var profile: String
    var workspace: String
    var bindings: [RigBinding]
    var macros: [RigMacro]
    var layout: RigLayoutDocument? {
        didSet { layout?.showSurfaces = [:] }
    }

    var modules: [ShowModule]
    var placements: [ShowPlacement]
    var equipment: [ShowEquipment]
    var themes: [ShowTheme]
    var visuals: [ShowVisual]
    var assets: [ShowAsset]
    /// Inherited records (rig, venue, profile, workspace), applied in order before this one.
    var base: [ShowDocument]

    init(
        name: String = "Show", profile: String = "default", workspace: String = "default",
        bindings: [RigBinding] = [], macros: [RigMacro] = [], layout: RigLayoutDocument? = nil,
        equipment: [ShowEquipment] = [], themes: [ShowTheme] = [], visuals: [ShowVisual] = [],
        assets: [ShowAsset] = [], base: [ShowDocument] = [],
        modules: [ShowModule] = [], placements: [ShowPlacement] = []
    ) {
        self.name = name
        self.profile = profile
        self.workspace = workspace
        self.bindings = bindings
        self.macros = macros
        self.layout = layout
        self.layout?.showSurfaces = [:]
        self.modules = modules
        self.placements = placements
        self.equipment = equipment
        self.themes = themes
        self.visuals = visuals
        self.assets = assets
        self.base = base
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        schema = try values.decode(String.self, forKey: .schema)
        version = try values.decode(Int.self, forKey: .version)
        name = try values.decode(String.self, forKey: .name)
        profile = try values.decodeIfPresent(String.self, forKey: .profile) ?? "default"
        workspace = try values.decodeIfPresent(String.self, forKey: .workspace) ?? "default"
        bindings = try values.decodeIfPresent([RigBinding].self, forKey: .bindings) ?? []
        macros = try values.decodeIfPresent([RigMacro].self, forKey: .macros) ?? []
        layout = try values.decodeIfPresent(RigLayoutDocument.self, forKey: .layout)
        modules = values.contains(.modules) ? try values.decode([ShowModule].self, forKey: .modules) : []
        placements = values.contains(.placements) ? try values.decode([ShowPlacement].self, forKey: .placements) : []
        equipment = try values.decodeIfPresent([ShowEquipment].self, forKey: .equipment) ?? []
        themes = try values.decodeIfPresent([ShowTheme].self, forKey: .themes) ?? []
        visuals = try values.decodeIfPresent([ShowVisual].self, forKey: .visuals) ?? []
        assets = try values.decodeIfPresent([ShowAsset].self, forKey: .assets) ?? []
        base = try values.decodeIfPresent([ShowDocument].self, forKey: .base) ?? []
    }

    /// Inheritance resolved: bases first, later records override earlier by id.
    /// Layout and name come from the last record that sets one.
    var effective: ShowDocument {
        var result = ShowDocument(name: name, profile: profile, workspace: workspace)
        for layer in base.map(\.effective) + [self] {
            result.layout = layer.layout ?? result.layout
            result.modules = Self.merge(result.modules, layer.modules) { $0.id }
            result.placements = Self.merge(result.placements, layer.placements) { $0.id }
            result.bindings = Self.merge(result.bindings, layer.bindings) { $0.id }
            result.macros = Self.merge(result.macros, layer.macros) { $0.id }
            result.equipment = Self.merge(result.equipment, layer.equipment) { $0.id }
            result.themes = Self.merge(result.themes, layer.themes) { $0.name }
            result.visuals = Self.merge(result.visuals, layer.visuals) { $0.name }
            result.assets = Self.merge(result.assets, layer.assets) { $0.name }
        }
        return result
    }

    private static func merge<T>(_ lower: [T], _ upper: [T], key: (T) -> String) -> [T] {
        var out = lower
        for item in upper {
            if let index = out.firstIndex(where: { key($0) == key(item) }) {
                out[index] = item
            } else {
                out.append(item)
            }
        }
        return out
    }
}
