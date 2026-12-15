#if DEBUG
    import AppKit
    import CryptoKit

    struct ProofFailure: Error, CustomStringConvertible {
        let description: String
        init(_ message: String) {
            description = message
        }
    }

    struct ProofFile: Equatable, Sendable {
        let url: URL
        let device: UInt64
        let inode: UInt64
        let digest: String
        let locator: String

        static func hash(_ bytes: Data) -> String {
            SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
        }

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
                             digest: hash.finalize().map { String(format: "%02x", $0) }.joined(),
                             locator: hashURL(canonical))
        }

        private static func hashURL(_ url: URL) -> String {
            hash(Data(url.absoluteString.utf8))
        }
    }

    struct ProofSelection: Equatable, Sendable {
        let scope: String
        let revision: String
        let occurrence: String
        let file: ProofFile
        let title: String
        let artist: String
    }

    struct ArtworkReceipt: Equatable {
        let file: ProofFile
        let sequence: Int
        let before: Int
        let after: Int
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
#endif
