import CoreGraphics
import Foundation
import ImageIO
import zlib

/// A metadata-free subset of PNG and JPEG. Inspect the container before invoking the system decoder, which can
/// otherwise accept trailers, partial images, and extra application data. The original image bytes are retained.
enum ShowAssetValidation {
    private static let maxDimension = 4096
    private static let maxPixels = 4_194_304

    static func isPortable(_ data: Data, mime: String) -> Bool {
        let expectedType: String
        let validContainer: Bool
        switch mime {
        case "image/png":
            expectedType = "public.png"
            validContainer = data.withUnsafeBytes(ShowPNG.valid)
        case "image/jpeg":
            expectedType = "public.jpeg"
            validContainer = data.withUnsafeBytes(ShowJPEG.valid)
        default: return false
        }
        guard validContainer, let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetType(source) as String? == expectedType, CGImageSourceGetCount(source) == 1,
              CGImageSourceGetStatus(source) == .statusComplete
        else { return false }
        let options = [kCGImageSourceShouldCacheImmediately: true] as CFDictionary
        guard let image = CGImageSourceCreateImageAtIndex(source, 0, options) else { return false }
        return validSize(image.width, image.height) && CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete
    }

    fileprivate static func validSize(_ width: Int, _ height: Int) -> Bool {
        (1 ... maxDimension).contains(width) && (1 ... maxDimension).contains(height) && width * height <= maxPixels
    }

    fileprivate static func bigEndian(_ bytes: UnsafeRawBufferPointer, at offset: Int, count: Int) -> Int {
        bytes[offset ..< (offset + count)].reduce(0) { ($0 << 8) | Int($1) }
    }
}

private enum ShowPNG {
    private static let signature: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]

    private struct PNGHeader {
        let width: Int
        let height: Int
        let depth: Int
        let color: UInt8
        let samples: Int
        let interlaced: Bool

        init?(_ bytes: UnsafeRawBufferPointer, start: Int) {
            width = ShowAssetValidation.bigEndian(bytes, at: start, count: 4)
            height = ShowAssetValidation.bigEndian(bytes, at: start + 4, count: 4)
            depth = Int(bytes[start + 8])
            color = bytes[start + 9]
            let legalDepths: [UInt8: [Int]] = [
                0: [1, 2, 4, 8, 16], 2: [8, 16], 3: [1, 2, 4, 8], 4: [8, 16], 6: [8, 16]
            ]
            let channels: [UInt8: Int] = [0: 1, 2: 3, 3: 1, 4: 2, 6: 4]
            guard ShowAssetValidation.validSize(width, height), legalDepths[color]?.contains(depth) == true,
                  let samples = channels[color], bytes[start + 10] == 0, bytes[start + 11] == 0,
                  bytes[start + 12] <= 1
            else { return nil }
            self.samples = samples
            interlaced = bytes[start + 12] == 1
        }

        var expectedBytes: Int {
            if !interlaced {
                return height * rowBytes(width)
            }
            // Adam7: origin and stride for each of the seven passes.
            let passes = [
                (0, 0, 8, 8), (4, 0, 8, 8), (0, 4, 4, 8), (2, 0, 4, 4), (0, 2, 2, 4), (1, 0, 2, 2), (0, 1, 1, 2)
            ]
            return passes.reduce(0) { total, pass in
                let (column, row, columnStep, rowStep) = pass
                guard width > column, height > row else { return total }
                let rows = (height - row + rowStep - 1) / rowStep
                let columns = (width - column + columnStep - 1) / columnStep
                return total + rows * rowBytes(columns)
            }
        }

        private func rowBytes(_ pixels: Int) -> Int {
            1 + (pixels * depth * samples + 7) / 8
        }

        func accepts(_ chunk: PNGChunk, paletteSize: Int) -> Bool {
            switch chunk.name {
            case "PLTE":
                color != 0 && color != 4 && chunk.length.isMultiple(of: 3)
                    && (1 ... (color == 3 ? 1 << depth : 256)).contains(chunk.length / 3)
            case "tRNS":
                switch color {
                case 0: chunk.length == 2
                case 2: chunk.length == 6
                case 3: chunk.length > 0 && chunk.length <= paletteSize
                default: false
                }
            case "bKGD":
                color == 3 ? paletteSize > 0 && chunk.length == 1
                    : chunk.length == (color == 0 || color == 4 ? 2 : 6)
            case "sBIT":
                paletteSize == 0 && chunk.length == (color == 3 ? 3 : samples)
            default:
                ShowPNG.ancillaryLengths[chunk.name] == chunk.length
            }
        }
    }

    private struct PNGChunk {
        let name: String
        let start: Int
        let end: Int
        var length: Int {
            end - start
        }

        init?(_ bytes: UnsafeRawBufferPointer, offset: Int) {
            guard bytes.count - offset >= 12 else { return nil }
            let length = ShowAssetValidation.bigEndian(bytes, at: offset, count: 4)
            guard length <= bytes.count - offset - 12 else { return nil }
            start = offset + 8
            end = start + length
            let type = (offset + 4) ..< start
            guard let chunkName = String(bytes: bytes[type], encoding: .ascii) else { return nil }
            name = chunkName
            let payload = bytes.bindMemory(to: UInt8.self).baseAddress?.advanced(by: type.lowerBound)
            let checksum = crc32(0, payload, UInt32(length + 4))
            guard Int(checksum) == ShowAssetValidation.bigEndian(bytes, at: end, count: 4) else { return nil }
        }
    }

    private static let ancillaryLengths = ["gAMA": 4, "cHRM": 32, "sRGB": 1, "pHYs": 9]

    static func valid(_ bytes: UnsafeRawBufferPointer) -> Bool {
        guard bytes.starts(with: signature), let first = PNGChunk(bytes, offset: signature.count),
              first.name == "IHDR", first.length == 13, let header = PNGHeader(bytes, start: first.start)
        else { return false }
        var offset = first.end + 4
        var compressed = Data()
        var firstData: Range<Int>?
        var seen = Set<String>()
        var paletteSize = 0
        while let chunk = PNGChunk(bytes, offset: offset) {
            offset = chunk.end + 4
            if chunk.name == "IEND" {
                guard chunk.length == 0, offset == bytes.count, let firstData else { return false }
                return validImageData(bytes, first: firstData, combined: compressed, expected: header.expectedBytes)
            }
            if chunk.name == "IDAT" {
                guard header.color != 3 || paletteSize > 0 else { return false }
                let range = chunk.start ..< chunk.end
                if let firstData {
                    if compressed.isEmpty {
                        compressed.append(contentsOf: bytes[firstData])
                    }
                    compressed.append(contentsOf: bytes[range])
                } else {
                    firstData = range
                }
            } else {
                guard firstData == nil, header.accepts(chunk, paletteSize: paletteSize),
                      seen.insert(chunk.name).inserted
                else { return false }
                if chunk.name == "PLTE" {
                    paletteSize = chunk.length / 3
                }
            }
        }
        return false
    }

    private static func validImageData(
        _ bytes: UnsafeRawBufferPointer, first: Range<Int>, combined: Data, expected: Int
    ) -> Bool {
        if combined.isEmpty {
            return validDeflate(UnsafeRawBufferPointer(rebasing: bytes[first]), expected: expected)
        }
        return combined.withUnsafeBytes { validDeflate($0, expected: expected) }
    }

    /// Check the zlib stream consumes every IDAT byte and expands to exactly the bounded image scanlines.
    private static func validDeflate(_ bytes: UnsafeRawBufferPointer, expected: Int) -> Bool {
        guard !bytes.isEmpty, let input = bytes.bindMemory(to: UInt8.self).baseAddress else { return false }
        var stream = z_stream()
        guard inflateInit_(&stream, zlibVersion(), Int32(MemoryLayout<z_stream>.size)) == Z_OK else { return false }
        defer { inflateEnd(&stream) }
        stream.next_in = UnsafeMutablePointer(mutating: input)
        stream.avail_in = UInt32(bytes.count)
        return withUnsafeTemporaryAllocation(of: UInt8.self, capacity: 16384) { buffer in
            var status: Int32
            repeat {
                stream.next_out = buffer.baseAddress
                stream.avail_out = UInt32(buffer.count)
                status = inflate(&stream, Z_NO_FLUSH)
                if Int(stream.total_out) > expected {
                    return false
                }
            } while status == Z_OK
            return status == Z_STREAM_END && Int(stream.total_out) == expected && stream.avail_in == 0
        }
    }
}

private enum ShowJPEG {
    private struct Frame {
        private var hasHeader = false
        private var applicationMarkers = Set<UInt8>()
        private(set) var inScan = false

        mutating func accepts(_ marker: UInt8, payload: Slice<UnsafeRawBufferPointer>) -> Bool {
            inScan = marker == 0xDA
            switch marker {
            case 0xC0, 0xC1, 0xC2:
                guard !hasHeader, validJPEGFrame(payload) else { return false }
                hasHeader = true
                return true
            case 0xDA:
                guard hasHeader, let components = payload.first, components > 0 else { return false }
                return payload.count == 4 + 2 * Int(components)
            case 0xDD:
                return payload.count == 2
            case 0xC4, 0xDB:
                return validJPEGTable(payload, huffman: marker == 0xC4)
            case 0xE0, 0xEE:
                return !hasHeader && applicationMarkers.insert(marker).inserted && validJPEGApplication(payload, marker)
            default: return false
            }
        }
    }

    static func valid(_ bytes: UnsafeRawBufferPointer) -> Bool {
        guard bytes.starts(with: [0xFF, 0xD8]) else { return false }
        var offset = 2
        var frame = Frame()
        while let marker = jpegMarker(bytes, offset: &offset, inScan: frame.inScan) {
            if marker == 0xD9 {
                return frame.inScan && offset == bytes.count
            }
            guard bytes.count - offset >= 2 else { return false }
            let length = ShowAssetValidation.bigEndian(bytes, at: offset, count: 2)
            guard length >= 2, length <= bytes.count - offset,
                  frame.accepts(marker, payload: bytes[(offset + 2) ..< (offset + length)])
            else { return false }
            offset += length
        }
        return false
    }

    private static func jpegMarker(_ bytes: UnsafeRawBufferPointer, offset: inout Int, inScan: Bool) -> UInt8? {
        while offset < bytes.count {
            if bytes[offset] != 0xFF {
                guard inScan else { return nil }
                offset += 1
                continue
            }
            repeat {
                offset += 1
            } while offset < bytes.count && bytes[offset] == 0xFF
            guard offset < bytes.count else {
                return nil
            }
            let marker = bytes[offset]
            offset += 1
            // Stuffed FF byte or restart marker; these belong to entropy-coded scan data.
            if inScan, marker == 0 || (0xD0 ... 0xD7).contains(marker) {
                continue
            }
            return marker
        }
        return nil
    }

    private static func validJPEGFrame(_ payload: Slice<UnsafeRawBufferPointer>) -> Bool {
        let start = payload.startIndex
        guard payload.count >= 6, payload[start] == 8 else { return false }
        let height = Int(payload[start + 1]) * 256 + Int(payload[start + 2])
        let width = Int(payload[start + 3]) * 256 + Int(payload[start + 4])
        let components = Int(payload[start + 5])
        return ShowAssetValidation.validSize(width, height) && (1 ... 4).contains(components)
            && payload.count == 6 + components * 3
    }

    private static func validJPEGTable(_ payload: Slice<UnsafeRawBufferPointer>, huffman: Bool) -> Bool {
        guard !payload.isEmpty else { return false }
        var offset = payload.startIndex
        while offset < payload.endIndex {
            let header = payload[offset]
            guard header >> 4 <= 1, header & 0x0F <= 3 else { return false }
            if huffman {
                guard payload.endIndex - offset >= 17 else { return false }
                offset += 1
                let symbols = payload[offset ..< (offset + 16)].reduce(0) { $0 + Int($1) }
                guard (1 ... 256).contains(symbols) else { return false }
                offset += 16 + symbols
            } else {
                offset += header >> 4 == 0 ? 65 : 129
            }
        }
        return offset == payload.endIndex
    }

    private static func validJPEGApplication(_ payload: Slice<UnsafeRawBufferPointer>, _ marker: UInt8) -> Bool {
        if marker == 0xEE {
            return payload.count == 12 && payload.starts(with: "Adobe".utf8)
        }
        // Plain JFIF header with no thumbnail; no EXIF, XMP, ICC, or other metadata markers.
        let start = payload.startIndex
        return payload.count == 14 && payload.starts(with: "JFIF\0".utf8)
            && payload[start + 12] == 0 && payload[start + 13] == 0
    }
}
