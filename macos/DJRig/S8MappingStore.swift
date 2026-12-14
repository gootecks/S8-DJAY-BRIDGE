import Darwin
import Foundation

struct S8MappingSaveState {
    let locked: Bool
    let idle: Bool
    let djayRunning: Bool

    func requireSafe() throws {
        if locked {
            throw S8MappingError.locked
        }
        if !idle {
            throw S8MappingError.busy
        }
        if djayRunning {
            throw S8MappingError.djayRunning
        }
    }
}

enum S8MappingError: LocalizedError, Equatable {
    case locked, busy, djayRunning, stale, wrongEndpoint, invalidMapping, incompatibleAction, unsafePath
    case ioFailure(String)

    var errorDescription: String? {
        switch self {
        case .locked: "Unlock performance on the Devices tab before saving."
        case .busy: "Stop the S8 and wait for DJ Rig to be idle before saving."
        case .djayRunning: "Quit djay Pro (not just its window) before saving."
        case .stale: "The mapping or its folder changed on disk. Refresh Installed Files and review your change again."
        case .wrongEndpoint: "This file does not use the Kontrol S8 MIDI Full endpoint."
        case .invalidMapping: "This is not a supported djay mapping plist."
        case .incompatibleAction: "Choose a different action observed on a compatible input."
        case .unsafePath: "DJ Rig only edits regular files inside djay’s MIDI Mappings folder (no links)."
        case let .ioFailure(message): message
        }
    }

    fileprivate static func system(_ operation: String) -> Self {
        let code = errno
        if code == ELOOP || code == ENOTDIR {
            return .unsafePath
        }
        return .ioFailure("\(operation): \(String(cString: strerror(code)))")
    }
}

struct S8InstalledMapping: Identifiable {
    var id: String {
        url.lastPathComponent
    }

    let url: URL
    let document: S8MappingDocument
    fileprivate let directoryID: S8MappingFileID
    fileprivate let snapshot: S8MappingSnapshot
}

struct S8MappingStore {
    let mappingDirectory: URL
    let backupDirectory: URL

    static var installed: Self {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return Self(
            mappingDirectory: RigMappings.bundled.destination,
            backupDirectory: home.appendingPathComponent(
                "Library/Application Support/DJRig/Mapping Backups", isDirectory: true
            )
        )
    }

    func installedMappings() throws -> [S8InstalledMapping] {
        let directory = try S8MappingDirectory(url: mappingDirectory)
        return try FileManager.default.contentsOfDirectory(atPath: mappingDirectory.path)
            .filter(Self.mappingName)
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            .compactMap { name in
                guard let snapshot = try? directory.read(name),
                      let document = try? S8MappingDocument(data: snapshot.data) else { return nil }
                return S8InstalledMapping(
                    url: mappingDirectory.appendingPathComponent(name), document: document,
                    directoryID: directory.id, snapshot: snapshot
                )
            }
    }

    /// The caller must present the target row, action and file for explicit confirmation first.
    func save(
        _ selected: S8InstalledMapping, input index: Int, action: String, catalog: S8MappingActions,
        state: () -> S8MappingSaveState
    ) throws -> URL {
        try state().requireSafe()
        let name = selected.id
        guard Self.mappingName(name), selected.url.deletingLastPathComponent().path == mappingDirectory.path,
              !backupDirectory.pathComponents.starts(with: mappingDirectory.pathComponents)
        else { throw S8MappingError.unsafePath }
        let directory = try S8MappingDirectory(url: mappingDirectory)
        try checkCurrent(selected, in: directory)
        let updated = try selected.document.replacingAction(at: index, with: action, catalog: catalog)

        let backup = try S8MappingDirectory(url: backupDirectory, creating: true)
        let token = UUID().uuidString
        let backupName = name.utf8.count <= 200 ? "\(token)-\(name)" : "\(token).\(S8MappingDocument.fileExtension)"
        let temporaryName = ".djrig-\(token).tmp"
        try backup.writeNew(selected.snapshot.data, name: backupName, mode: 0o600)
        var committed = false
        defer {
            if !committed {
                _ = unlinkat(backup.descriptor, backupName, 0)
            }
        }
        try directory.writeNew(updated, name: temporaryName, mode: selected.snapshot.mode)
        defer { _ = unlinkat(directory.descriptor, temporaryName, 0) }

        // Recheck after staging. An anchored directory descriptor prevents redirecting the replacement
        // through a symlink or renamed ancestor. The operator must keep other editors closed.
        try state().requireSafe()
        try checkCurrent(selected, in: S8MappingDirectory(url: mappingDirectory))
        guard renameat(directory.descriptor, temporaryName, directory.descriptor, name) == 0 else {
            throw S8MappingError.system("Could not replace the mapping")
        }
        committed = true
        return backupDirectory.appendingPathComponent(backupName)
    }

    private func checkCurrent(_ selected: S8InstalledMapping, in directory: S8MappingDirectory) throws {
        guard directory.id == selected.directoryID,
              let actual = try? directory.read(selected.id), actual == selected.snapshot
        else {
            throw S8MappingError.stale
        }
    }

    private static func mappingName(_ name: String) -> Bool {
        !name.hasPrefix(".") && !name.contains("/") && !name.utf8.contains(0)
            && (name as NSString).pathExtension == S8MappingDocument.fileExtension
    }
}

private struct S8MappingFileID: Equatable {
    let device: dev_t
    let inode: ino_t

    init(_ status: stat) {
        device = status.st_dev
        inode = status.st_ino
    }
}

private struct S8MappingFileVersion: Equatable {
    let id: S8MappingFileID
    let modified: timespec
    let changed: timespec

    init(_ status: stat) {
        id = S8MappingFileID(status)
        modified = status.st_mtimespec
        changed = status.st_ctimespec
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.id == rhs.id && lhs.modified.tv_sec == rhs.modified.tv_sec && lhs.modified.tv_nsec == rhs.modified.tv_nsec
            && lhs.changed.tv_sec == rhs.changed.tv_sec && lhs.changed.tv_nsec == rhs.changed.tv_nsec
    }
}

private struct S8MappingSnapshot: Equatable {
    let data: Data
    let version: S8MappingFileVersion
    let mode: mode_t
}

private final class S8MappingDirectory {
    let descriptor: Int32
    let id: S8MappingFileID

    init(url: URL, creating: Bool = false) throws {
        let components = url.pathComponents
        guard url.isFileURL, components.first == "/", components.count > 1,
              !components.dropFirst().contains(where: { $0 == "." || $0 == ".." || $0.utf8.contains(0) })
        else { throw S8MappingError.unsafePath }
        let flags = O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC
        var current = open("/", flags)
        guard current >= 0 else { throw S8MappingError.system("Could not open the filesystem") }
        do {
            for component in components.dropFirst() {
                let next = try Self.openDirectory(component, parent: current, flags: flags, creating: creating)
                close(current)
                current = next
            }
            id = try S8MappingFileID(Self.status(current))
            descriptor = current
        } catch {
            close(current)
            throw error
        }
    }

    deinit { close(descriptor) }

    func read(_ name: String) throws -> S8MappingSnapshot {
        let file = openat(descriptor, name, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)
        guard file >= 0 else { throw S8MappingError.system("Could not open the mapping") }
        let handle = FileHandle(fileDescriptor: file, closeOnDealloc: true)
        let initial = try Self.status(file)
        let maxBytes = 8 * 1024 * 1024
        guard initial.st_mode & mode_t(S_IFMT) == mode_t(S_IFREG), initial.st_nlink == 1 else {
            throw S8MappingError.unsafePath
        }
        guard initial.st_size <= maxBytes else { throw S8MappingError.invalidMapping }
        let version = S8MappingFileVersion(initial)
        let data = try handle.read(upToCount: Int(initial.st_size) + 1) ?? Data()
        guard data.count == initial.st_size, try S8MappingFileVersion(Self.status(file)) == version else {
            throw S8MappingError.stale
        }
        return S8MappingSnapshot(data: data, version: version, mode: initial.st_mode & 0o777)
    }

    func writeNew(_ data: Data, name: String, mode: mode_t) throws {
        let file = openat(descriptor, name, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard file >= 0 else { throw S8MappingError.system("Could not create the backup or staged mapping") }
        let handle = FileHandle(fileDescriptor: file, closeOnDealloc: true)
        do {
            try handle.write(contentsOf: data)
            guard fchmod(file, mode) == 0 else { throw S8MappingError.system("Could not preserve file permissions") }
            try handle.synchronize()
            try handle.close()
        } catch {
            _ = unlinkat(descriptor, name, 0)
            throw error
        }
    }

    private static func status(_ descriptor: Int32) throws -> stat {
        var status = stat()
        guard fstat(descriptor, &status) == 0 else { throw S8MappingError.system("Could not inspect the mapping path") }
        return status
    }

    private static func openDirectory(_ name: String, parent: Int32, flags: Int32, creating: Bool) throws -> Int32 {
        let existing = openat(parent, name, flags)
        if existing >= 0 {
            return existing
        }
        guard creating, errno == ENOENT else { throw S8MappingError.system("Could not open the mapping folder") }
        guard mkdirat(parent, name, 0o700) == 0 || errno == EEXIST else {
            throw S8MappingError.system("Could not create the backup folder")
        }
        let created = openat(parent, name, flags)
        guard created >= 0 else { throw S8MappingError.system("Could not open the backup folder") }
        return created
    }
}
