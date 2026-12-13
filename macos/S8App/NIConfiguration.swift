import Foundation

/// A pending backup belongs to one app and survives a crash between stop and restore.
/// Only NI writes the live file. Never replace it, even if it no longer matches.
struct NIConfiguration {
    let source: URL
    let directory: URL
    let pending: URL

    init(
        support: URL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support"),
        owner: String = ProcessInfo.processInfo.processName
    ) {
        source = support.appendingPathComponent("Native Instruments/Controller Editor/TraktorKontrolS8.ncs")
        directory = support.appendingPathComponent("DJ Rig/NI Backups", isDirectory: true)
        pending = directory.appendingPathComponent("Pending-\(owner).ncs")
    }

    func begin() throws {
        let manager = FileManager.default
        let data = try readSource()
        try validate(data)
        try manager.createDirectory(
            at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
        )
        let attributes = try manager.attributesOfItem(atPath: directory.path)
        guard attributes[.type] as? FileAttributeType == .typeDirectory,
              attributes[.ownerAccountID] as? UInt32 == getuid(),
              let mode = attributes[.posixPermissions] as? Int, mode & 0o077 == 0
        else {
            throw Problem("The NI backup folder must be private: \(directory.path)")
        }
        let archive = directory.appendingPathComponent("\(UUID().uuidString).ncs")
        try data.write(to: archive, options: .withoutOverwriting)
        try manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: archive.path)
        guard try Data(contentsOf: archive) == data else {
            throw Problem("Could not verify the Controller Editor backup at \(archive.path).")
        }
        // A hard link publishes only a complete snapshot and cannot clobber a prior handoff.
        try manager.linkItem(at: archive, to: pending)
        guard try readSource() == data else {
            throw Problem("S8 configuration changed before takeover. Compare the backup at \(pending.path).")
        }
    }

    func verify() throws {
        let saved = try Data(contentsOf: pending)
        guard !saved.isEmpty, let live = try? readSource(), Self.sameMappings(saved, live) else {
            throw Problem("S8 configuration changed or missing. Compare the backup at \(pending.path).")
        }
    }

    private static func sameMappings(_ saved: Data, _ live: Data) -> Bool {
        if saved == live {
            return true
        }
        guard let original = try? mappingData(saved) else { return false }
        return (try? mappingData(live)) == original
    }

    /// NI writes page selection and control feedback on exit. Compare in memory only;
    /// both the live file and the private archive must retain their original bytes.
    private static func mappingData(_ data: Data) throws -> Data {
        let document = try parse(data)
        let templates = "/ni-controller-midi-map/midi-map[@type='TraktorKontrolS8']"
        let banks = "\(templates)/*[self::pageSet1Section1 or self::pageSet1Section3]"
        for case let bank as XMLElement in try document.nodes(forXPath: banks) {
            let count = bank.elements(forName: "pageSet1").count
            for index in bank.elements(forName: "current_index") {
                normalize(index, limit: count)
            }
        }
        let groups = "(\(templates)/controls | \(banks)/pageSet1)"
        let controls = "\(groups)/*[self::button or self::led or self::wheel or self::knob]"
        let fields = try document.nodes(forXPath: "\(controls)/*[self::last or self::lastExt]")
        for case let field as XMLElement in fields {
            normalize(field, limit: 128)
        }
        return document.xmlData
    }

    private static func normalize(_ field: XMLElement, limit: Int) {
        guard field.attributes?.isEmpty != false, field.childCount == 1,
              let text = field.child(at: 0), text.kind == .text,
              let digits = text.stringValue, digits.utf8.allSatisfy({ (48 ... 57).contains($0) }),
              let value = Int(digits), value < limit
        else { return }
        text.stringValue = "0"
    }

    func finish() throws {
        // A previous version or a pre-signal refusal may have set the recovery flag without a backup.
        do {
            try verify()
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return
        }
        try FileManager.default.removeItem(at: pending)
    }

    private func readSource() throws -> Data {
        let attributes = try FileManager.default.attributesOfItem(atPath: source.path)
        guard attributes[.type] as? FileAttributeType == .typeRegular else {
            throw Problem("Expected a regular Controller Editor configuration at \(source.path).")
        }
        return try Data(contentsOf: source)
    }

    private static func parse(_ data: Data) throws -> XMLDocument {
        let options: XMLNode.Options = [.nodeLoadExternalEntitiesNever, .nodePreserveWhitespace]
        let document = try XMLDocument(data: data, options: options)
        guard document.dtd == nil, document.rootElement()?.name == "ni-controller-midi-map" else {
            throw Problem("Unexpected S8 configuration format.")
        }
        return document
    }

    private func validate(_ data: Data) throws {
        let document = try Self.parse(data)
        // Global FX assignments survive the loss of deck pages. Require both banks in the same template.
        let templates = "/ni-controller-midi-map/midi-map[@type='TraktorKontrolS8']"
        let banks = "[pageSet1Section1/pageSet1/* and pageSet1Section3/pageSet1/*]"
        guard try !document.nodes(forXPath: templates + banks).isEmpty else {
            throw Problem("S8 deck pages are missing. Check both sides in Controller Editor first.")
        }
    }

    private struct Problem: LocalizedError {
        let errorDescription: String?

        init(_ message: String) {
            errorDescription = message
        }
    }
}
