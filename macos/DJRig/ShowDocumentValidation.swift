import Foundation
import S8Views

/// Bounds for anything that comes from a file.
enum ShowLimits {
    static let packageBytes = 1_572_864
    static let assetBytes = 262_144
    static let totalAssetBytes = 1_048_576
    static let assets = 16
    static let bindings = 512
    static let macros = 128
    static let equipment = 32
    static let layers = 16
    static let revisions = 50
}

extension ShowDocument {
    /// Logical equipment roles every rig has; device bindings may name them without a declaration.
    static let builtInRoles: Set<String> = ["s8", "launchpad", "daw"]

    private static let slug = try? NSRegularExpression(pattern: "^[A-Za-z0-9][A-Za-z0-9._-]{0,47}$")
    private static let hex = try? NSRegularExpression(pattern: "^#[0-9A-Fa-f]{6}$")

    static func isSlug(_ text: String) -> Bool {
        matches(slug, text)
    }

    private static func matches(_ expression: NSRegularExpression?, _ text: String) -> Bool {
        let range = NSRange(text.startIndex..., in: text)
        return expression?.firstMatch(in: text, range: range) != nil
    }

    static func isLabel(_ text: String, limit: Int = 40) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let control = text.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
        return !trimmed.isEmpty && text.count <= limit && !control
    }

    private static func magic(_ mime: String, _ bytes: Data) -> Bool {
        switch mime {
        case "image/png": bytes.starts(with: [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        case "image/jpeg": bytes.starts(with: [0xFF, 0xD8, 0xFF])
        default: false
        }
    }

    /// Every problem in this document and its bases, plus cross-references on the resolved result.
    func problems() -> [String] {
        var found: [String] = []
        var count = 0
        collect(depth: 0, count: &count, into: &found, prefix: "")
        if !found.isEmpty {
            return found
        }
        let merged = effective
        found += merged.referenceProblems()
        found += actionProblems(merged)
        return found
    }

    private func collect(depth: Int, count: inout Int, into found: inout [String], prefix: String) {
        count += 1
        if depth > Self.maxDepth || count > ShowLimits.layers {
            found.append("\(prefix)Too many inherited records.")
            return
        }
        found += structuralProblems().map { prefix + $0 }
        for (index, layer) in base.enumerated() {
            layer.collect(depth: depth + 1, count: &count, into: &found, prefix: "\(prefix)base[\(index)]: ")
        }
    }

    private func structuralProblems() -> [String] {
        var found: [String] = []
        if schema != Self.schema {
            found.append("Unsupported schema '\(schema)'; expected \(Self.schema).")
        }
        if version < 1 || version > Self.formatVersion {
            found.append("Unsupported version \(version).")
        }
        let labels = [("Name", name), ("Profile", profile), ("Workspace", workspace)]
        for (label, text) in labels where !Self.isLabel(text) {
            found.append("\(label) must be 1–40 printable characters.")
        }
        if bindings.count > ShowLimits.bindings {
            found.append("Too many bindings (limit \(ShowLimits.bindings)).")
        }
        if macros.count > ShowLimits.macros {
            found.append("Too many macros (limit \(ShowLimits.macros)).")
        }
        found += duplicates(bindings.map(\.id), "binding")
        found += duplicates(macros.map(\.id), "macro")
        for binding in bindings.prefix(ShowLimits.bindings) {
            do { try binding.validate() } catch { found.append("Binding '\(binding.id)': \(Self.text(error))") }
        }
        for macro in macros.prefix(ShowLimits.macros) {
            do { try macro.validate() } catch { found.append("Macro '\(macro.id)': \(Self.text(error))") }
        }
        if let layout {
            found += layout.problems().map { "Layout: \($0)" }
        }
        found += equipmentProblems() + themeProblems() + assetProblems()
        return found
    }

    private static func text(_ error: Error) -> String {
        (error as? LocalizedError)?.errorDescription ?? String(describing: error)
    }

    private func duplicates(_ ids: [String], _ kind: String) -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        for id in ids where !seen.insert(id).inserted {
            out.append("Duplicate \(kind) id '\(id)'.")
        }
        return out
    }

    private func equipmentProblems() -> [String] {
        var found = duplicates(equipment.map(\.id), "equipment")
        if equipment.count > ShowLimits.equipment {
            found.append("Too many equipment slots.")
        }
        for item in equipment where !Self.isValidEquipment(item) {
            found.append("Equipment '\(item.id)' has an invalid id, kind or label.")
        }
        return found
    }

    private static func isValidEquipment(_ item: ShowEquipment) -> Bool {
        RigBinding.isValidName(item.id, max: 64) && isLabel(item.kind) && isLabel(item.label)
    }

    private func themeProblems() -> [String] {
        var found = duplicates(themes.map(\.name), "theme")
        for theme in themes {
            let colors = [theme.accent] + (theme.background.map { [$0] } ?? [])
            if !Self.isSlug(theme.name) || colors.contains(where: { !Self.matches(Self.hex, $0) }) {
                found.append("Theme '\(theme.name)' needs a plain name and #RRGGBB colors.")
            }
        }
        return found
    }

    private func assetProblems() -> [String] {
        var found = duplicates(assets.map(\.name), "asset")
        if assets.count > ShowLimits.assets {
            found.append("Too many assets (limit \(ShowLimits.assets)).")
        }
        var total = 0
        for asset in assets.prefix(ShowLimits.assets) {
            guard Self.isSlug(asset.name) else {
                found.append("Asset name '\(asset.name)' is not a plain file name.")
                continue
            }
            guard asset.data.utf8.count <= ShowLimits.assetBytes * 2,
                  let bytes = Data(base64Encoded: asset.data), bytes.count <= ShowLimits.assetBytes
            else {
                found.append("Asset '\(asset.name)' is not valid base64 within \(ShowLimits.assetBytes / 1024) KiB.")
                continue
            }
            total += bytes.count
            if !Self.magic(asset.mime, bytes) {
                found.append("Asset '\(asset.name)' is not a PNG or JPEG image.")
            }
        }
        if total > ShowLimits.totalAssetBytes {
            found.append("Assets exceed the total size limit.")
        }
        return found
    }

    /// Cross-references that only make sense once inheritance is resolved.
    private func referenceProblems() -> [String] {
        var found: [String] = []
        let slots = Set(equipment.map(\.id))
        for binding in bindings where !Self.isDeclaredEquipment(binding, slots: slots) {
            found.append("Binding '\(binding.id)' names equipment '\(binding.match)' that the show does not declare.")
        }
        let themeNames = Set(themes.map(\.name))
        let assetNames = Set(assets.map(\.name))
        for visual in visuals {
            if let theme = visual.theme, !themeNames.contains(theme) {
                found.append("Visual '\(visual.name)' uses unknown theme '\(theme)'.")
            }
            if let asset = visual.asset, !assetNames.contains(asset) {
                found.append("Visual '\(visual.name)' uses unknown asset '\(asset)'.")
            }
            if !Self.isLabel(visual.name) {
                found.append("Visual name is invalid.")
            }
        }
        return found
    }

    private static func isDeclaredEquipment(_ binding: RigBinding, slots: Set<String>) -> Bool {
        guard binding.scope == .device, binding.match != "*" else { return true }
        return builtInRoles.contains(binding.match) || slots.contains(binding.match)
    }

    private func actionProblems(_ merged: ShowDocument) -> [String] {
        do {
            try validateActions(bindings: merged.bindings, macros: merged.macros)
            return []
        } catch {
            return [Self.text(error)]
        }
    }

    // MARK: Preview

    /// Things a user should resolve before promoting: duplicate control claims and dangling macros.
    func conflictLines() -> [String] {
        let merged = effective
        var owners: [String: [String]] = [:]
        for binding in merged.bindings {
            owners["\(binding.scope.rawValue) \(binding.match) \(binding.control)", default: []].append(binding.id)
        }
        var found = owners.filter { $0.value.count > 1 }.sorted { $0.key < $1.key }
            .map { "\($0.key) is claimed by \($0.value.joined(separator: ", "))." }
        let names = Set(merged.macros.map(\.id))
        for binding in merged.bindings {
            if let macro = binding.macroID, !names.contains(macro) {
                found.append("Binding '\(binding.id)' runs missing macro '\(macro)'.")
            }
        }
        return found
    }

    /// One line per effective assignment, most specific scope first by declaration order.
    func previewLines() -> [String] {
        effective.bindings.map { binding in
            let target = [binding.native, binding.midi].compactMap { $0 }.joined(separator: " + ")
            let flag = binding.protectedOverride ? " [protected override]" : ""
            let line = "\(binding.scope.rawValue) \(binding.match): \(binding.control)"
            return "\(line) → \(target.isEmpty ? "(none)" : target)\(flag)"
        }
    }
}
