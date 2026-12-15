import AppKit
import CryptoKit

struct ProofFailure: Error, CustomStringConvertible {
    let description: String
    let refusal: RigProtectedLoad.Refusal

    init(_ message: String, refusal: RigProtectedLoad.Refusal = .targetUnverified) {
        description = message
        self.refusal = refusal
    }
}

/// Cheap file revision captured when the row is submitted. Hashing is only needed on a press.
struct ProofFileStamp: Equatable, Sendable {
    private let device: UInt64
    private let inode: UInt64
    private let size: Int64
    private let modified: Int
    private let modifiedNanoseconds: Int
    private let changed: Int
    private let changedNanoseconds: Int

    init?(_ url: URL) {
        var entry = stat()
        guard url.isFileURL, (url.host ?? "").isEmpty, url.query == nil, url.fragment == nil,
              lstat(url.path, &entry) == 0, entry.st_mode & S_IFMT == S_IFREG, entry.st_size > 0
        else { return nil }
        device = UInt64(UInt32(bitPattern: entry.st_dev))
        inode = entry.st_ino
        size = entry.st_size
        modified = entry.st_mtimespec.tv_sec
        modifiedNanoseconds = entry.st_mtimespec.tv_nsec
        changed = entry.st_ctimespec.tv_sec
        changedNanoseconds = entry.st_ctimespec.tv_nsec
    }
}

struct ProofFile: Equatable, Sendable {
    let url: URL
    let device: UInt64
    let inode: UInt64
    let digest: SHA256.Digest

    static func read(_ url: URL) throws -> ProofFile {
        var entry = stat()
        guard url.isFileURL, (url.host ?? "").isEmpty, url.query == nil, url.fragment == nil,
              lstat(url.path, &entry) == 0, entry.st_mode & S_IFMT == S_IFREG
        else { throw ProofFailure("Not a direct local recording") }
        // Directory enumeration can return /private/var even when the folder URL used /var.
        let canonical = url.resolvingSymlinksInPath().standardizedFileURL
        let source = try FileHandle(forReadingFrom: canonical)
        defer { try? source.close() }
        var initial = stat(), final = stat()
        guard fstat(source.fileDescriptor, &initial) == 0, initial.st_mode & S_IFMT == S_IFREG,
              entry.st_dev == initial.st_dev, entry.st_ino == initial.st_ino, initial.st_size > 0
        else { throw ProofFailure("Not a readable recording") }
        var hash = SHA256()
        while let chunk = try source.read(upToCount: 256 * 1024), !chunk.isEmpty {
            hash.update(data: chunk)
        }
        guard lstat(canonical.path, &final) == 0, initial.st_dev == final.st_dev, initial.st_ino == final.st_ino,
              initial.st_size == final.st_size, initial.st_mtimespec.tv_sec == final.st_mtimespec.tv_sec,
              initial.st_mtimespec.tv_nsec == final.st_mtimespec.tv_nsec,
              initial.st_ctimespec.tv_sec == final.st_ctimespec.tv_sec,
              initial.st_ctimespec.tv_nsec == final.st_ctimespec.tv_nsec
        else {
            throw ProofFailure("Recording changed while reading")
        }
        return ProofFile(url: canonical, device: UInt64(UInt32(bitPattern: initial.st_dev)), inode: initial.st_ino,
                         digest: hash.finalize())
    }
}

struct ArtworkReceipt: Equatable {
    let file: ProofFile
    let deck: Int
    let sequence: Int
    let before: Int
    let after: Int

    func confirms(_ expected: ProofFile, on target: Int) -> Bool {
        deck == target && file == expected && sequence > 0 && before >= 0 && after > before
    }
}

@MainActor
enum ProofPointer {
    static func move(_ type: CGEventType, _ point: CGPoint) {
        let event = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left)
        event?.flags = []
        event?.post(tap: .cghidEventTap)
    }

    static func flip(_ point: CGPoint) -> CGPoint {
        CGPoint(x: point.x, y: CGDisplayBounds(CGMainDisplayID()).height - point.y)
    }

    static func escape() {
        for down in [true, false] {
            CGEvent(keyboardEventSource: nil, virtualKey: 53, keyDown: down)?.post(tap: .cghidEventTap)
        }
    }

    static func later(_ seconds: Double, _ action: @escaping @MainActor () -> Void) {
        let timer = Timer(timeInterval: seconds, repeats: false) { _ in
            MainActor.assumeIsolated { action() }
        }
        RunLoop.main.add(timer, forMode: .common)
    }
}
