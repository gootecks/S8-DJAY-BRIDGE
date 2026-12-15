#if DEBUG
    import AppKit
    import ImageIO

    @MainActor
    final class ProofDropPixels {
        private let reference: Data
        private let crop: CGRect
        private let windowSize: CGSize
        private let windowID: CGWindowID
        private let directory: URL
        private let screenshot: URL
        private let executable: URL
        private var process: Process?

        init(reference: URL, windowID: CGWindowID, window: CGRect, wave: CGRect, scale: CGFloat) throws {
            let crop = CGRect(
                x: (wave.minX - window.minX) * scale,
                y: (wave.minY - window.minY) * scale,
                width: wave.width * scale,
                height: wave.height * scale
            )
            let size = CGSize(width: window.width * scale, height: window.height * scale)
            guard CGPreflightScreenCaptureAccess(), let executable = Self.systemCapture(),
                  crop == crop.integral, !crop.isEmpty, CGRect(origin: .zero, size: size).contains(crop),
                  let image = Self.load(reference), CGSize(width: image.width, height: image.height) == crop.size,
                  let pixels = Self.pixels(image)
            else {
                throw ProofFailure("Require screen capture permission and a native-size waveform hover reference")
            }
            self.reference = pixels
            self.crop = crop
            windowSize = size
            self.windowID = windowID
            self.executable = executable
            let temp = FileManager.default.temporaryDirectory
            directory = temp.appendingPathComponent(UUID().uuidString, isDirectory: true)
            screenshot = directory.appendingPathComponent("window.png")
            try FileManager.default.createDirectory(
                at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700]
            )
        }

        func start() throws {
            if FileManager.default.fileExists(atPath: screenshot.path) {
                try FileManager.default.removeItem(at: screenshot)
            }
            let command = Process()
            command.executableURL = executable
            command.arguments = ["-x", "-o", "-t", "png", "-l", String(windowID), screenshot.path]
            try command.run()
            process = command
        }

        /// Process termination handlers and executor jobs are not needed by the drag's modal run loop.
        func matchWhenReady() throws -> Bool? {
            guard let process, !process.isRunning else { return nil }
            self.process = nil
            guard process.terminationStatus == 0, let image = Self.load(screenshot),
                  CGSize(width: image.width, height: image.height) == windowSize,
                  let waveform = image.cropping(to: crop), let pixels = Self.pixels(waveform)
            else {
                throw ProofFailure("Could not capture the exact native waveform pixels")
            }
            return pixels == reference
        }

        func close() {
            if let process, process.isRunning {
                process.terminate()
            }
            try? FileManager.default.removeItem(at: directory)
        }

        private static func load(_ url: URL) -> CGImage? {
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
            return CGImageSourceCreateImageAtIndex(source, 0, nil)
        }

        private static func pixels(_ image: CGImage) -> Data? {
            // Decode PNG layouts (including palettes) to the same packed RGB channels at 1:1.
            // No scaling, sampling, tolerance, or compressed PNG-byte comparison.
            let row = image.width * 4
            let space = CGColorSpaceCreateDeviceRGB()
            let format = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
            var bytes = Data(count: row * image.height)
            let rendered = bytes.withUnsafeMutableBytes { buffer -> Bool in
                guard let context = CGContext(
                    data: buffer.baseAddress, width: image.width, height: image.height,
                    bitsPerComponent: 8, bytesPerRow: row, space: space, bitmapInfo: format
                )
                else { return false }
                context.interpolationQuality = .none
                context.setBlendMode(.copy)
                context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
                return true
            }
            return rendered ? bytes : nil
        }

        private static func systemCapture() -> URL? {
            // Resolve only within the system's standard utility path, never an inherited PATH.
            let size = confstr(_CS_PATH, nil, 0)
            guard size > 0 else { return nil }
            var path = [CChar](repeating: 0, count: size)
            guard confstr(_CS_PATH, &path, size) == size else { return nil }
            let bytes = path.dropLast().map { UInt8(bitPattern: $0) }
            guard let systemPath = String(bytes: bytes, encoding: .utf8) else { return nil }
            for directory in systemPath.split(separator: ":") {
                let location = URL(fileURLWithPath: String(directory), isDirectory: true)
                let tool = location.appendingPathComponent("screencapture")
                if FileManager.default.isExecutableFile(atPath: tool.path) {
                    return tool
                }
            }
            return nil
        }
    }
#endif
