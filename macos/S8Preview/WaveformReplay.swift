import Foundation
import S8Views

struct WaveformReplay {
    private let timeFile: String
    private let tileFiles: [String]
    private let outputPrefix: String
    private let zoomSeconds: Double

    init?(arguments: some Sequence<String>) {
        var arguments = arguments.makeIterator()
        var time: String?
        var tiles: [String] = []
        var output: String?
        var zoom: Double?
        while let option = arguments.next() {
            guard let value = arguments.next(), !value.isEmpty, !value.hasPrefix("--") else { return nil }
            switch option {
            case "--time" where time == nil: time = value
            case "--tile": tiles.append(value)
            case "--output" where output == nil: output = value
            case "--zoom-seconds" where zoom == nil:
                guard let seconds = Double(value), WaveformSnapshot.zoomRange.contains(seconds) else { return nil }
                zoom = seconds
            default: return nil
            }
        }
        guard let time, let output else { return nil }
        timeFile = time
        tileFiles = tiles
        outputPrefix = output
        zoomSeconds = zoom ?? 8
    }

    func writeFrames() throws {
        let input = try read(timeFile, decode: WaveformSnapshot.decode)
        let tiles = try tileFiles.map { try read($0, decode: WaveformTile.decode) }
        for (index, snapshot) in input.snapshots.enumerated() {
            let prefix = input.replay ? outputPrefix + String(format: "-%04d", index) : outputPrefix
            let panel = WaveformPanel.render(snapshot, tiles: tiles, zoomSeconds: zoomSeconds)
            guard let bytes = S8Frame.make(screen: snapshot.side, bitmap: panel),
                  let decoded = S8Frame.decodeLiteral(bytes) else { throw ReplayError.frame }
            try Data(bytes).write(to: URL(fileURLWithPath: prefix + ".s8frame"), options: .atomic)
            let png = URL(fileURLWithPath: prefix + ".png")
            guard decoded.writePNG(to: png) else { throw ReplayError.png(png.path) }
        }
    }

    private func read<T>(_ path: String, decode: (Data) throws -> T) throws -> T {
        do {
            return try decode(Data(contentsOf: URL(fileURLWithPath: path)))
        } catch {
            throw ReplayError.input(path, error)
        }
    }

    private enum ReplayError: LocalizedError {
        case frame, png(String), input(String, Error)

        var errorDescription: String? {
            switch self {
            case .frame: "Cannot encode a literal S8 panel frame."
            case let .png(path): "Cannot write \(path)."
            case let .input(path, error): "Cannot load \(path): \(error)."
            }
        }
    }
}
