import Foundation
import S8Views

/// The local shelf is separate from the performing document. Restoring its previous document only stages a draft.
struct LayoutLibrary: Codable, Equatable {
    struct Theme: Codable, Equatable {
        let name: String
        let accent: String

        func validate() throws {
            try LayoutLibrary.validate(RigLayoutDocument(name: name, layout: .standard.withAccent(accent)))
        }
    }

    fileprivate(set) var layouts: [RigLayoutDocument] = []
    fileprivate(set) var themes: [Theme] = []
    fileprivate(set) var previous: RigLayoutDocument?

    fileprivate static func validate(_ document: RigLayoutDocument) throws {
        // Use the sharing validator, including the import size limit, for entries that may later be exported.
        _ = try RigLayoutDocument.imported(document.exported())
    }

    fileprivate func validate() throws {
        for layout in layouts {
            try Self.validate(layout)
        }
        for theme in themes {
            try theme.validate()
        }
        if let previous {
            try Self.validate(previous)
        }
    }
}

/// Reads and atomically updates a separate Application Support file, with a URL injectable for offline tests.
struct LayoutLibraryStore {
    let url: URL

    static func local() throws -> Self {
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            throw CocoaError(.fileNoSuchFile)
        }
        return Self(url: base.appendingPathComponent("DJ Rig/Layout Shelf.json"))
    }

    func load() throws -> LayoutLibrary {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return LayoutLibrary()
        }
        let library = try JSONDecoder().decode(LayoutLibrary.self, from: data)
        try library.validate()
        return library
    }

    func saveLayout(_ document: RigLayoutDocument) throws -> LayoutLibrary {
        try LayoutLibrary.validate(document)
        return try update { library in
            library.layouts.removeAll { $0.name == document.name }
            library.layouts.append(document)
            library.layouts.sort { $0.name < $1.name }
        }
    }

    func saveTheme(name: String, accent: String) throws -> LayoutLibrary {
        let theme = LayoutLibrary.Theme(name: name, accent: accent.uppercased())
        try theme.validate()
        return try update { library in
            library.themes.removeAll { $0.name == theme.name }
            library.themes.append(theme)
            library.themes.sort { $0.name < $1.name }
        }
    }

    /// Remember the current performing document before committing a change, including when applying a rollback.
    func remember(_ document: RigLayoutDocument) throws -> LayoutLibrary {
        try LayoutLibrary.validate(document)
        return try update { $0.previous = document }
    }

    private func update(_ change: (inout LayoutLibrary) -> Void) throws -> LayoutLibrary {
        var library = try load()
        change(&library)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(library)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
        return library
    }
}
