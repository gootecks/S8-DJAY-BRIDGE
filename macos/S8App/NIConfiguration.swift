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
        try verify()
    }

    func verify() throws {
        let saved = try Data(contentsOf: pending)
        guard !saved.isEmpty, (try? readSource()) == saved else {
            throw Problem("S8 configuration changed or missing. Compare the backup at \(pending.path).")
        }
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

    private func validate(_ data: Data) throws {
        let document = try XMLDocument(data: data, options: .nodeLoadExternalEntitiesNever)
        let maps = document.rootElement()?.elements(forName: "midi-map") ?? []
        let templates = maps.filter { $0.attribute(forName: "type")?.stringValue == "TraktorKontrolS8" }
        // Global FX assignments survive the loss of deck pages, so check the page banks themselves.
        for bank in ["pageSet1Section1", "pageSet1Section3"] {
            guard templates.contains(where: { template in
                template.elements(forName: bank).contains { section in
                    section.elements(forName: "pageSet1").contains { $0.childCount > 0 }
                }
            }) else {
                throw Problem("S8 deck pages are missing. Check both sides in Controller Editor first.")
            }
        }
    }

    private struct Problem: LocalizedError {
        let errorDescription: String?

        init(_ message: String) {
            errorDescription = message
        }
    }
}
