import AVFoundation
import CoreGraphics
import DjayLibrary
import Foundation
import ImageIO

enum AudienceCover {
    static func load(trackID: String) async -> CGImage? {
        guard !Task.isCancelled, let url = try? DjayLibrarySnapshot.localRecording(
            databaseURL: DjayLibrarySnapshot.defaultDatabaseURL,
            trackID: trackID
        ) else { return nil }
        return await embedded(in: url)
    }

    static func embedded(in url: URL) async -> CGImage? {
        guard !Task.isCancelled, url.isFileURL, (url.host ?? "").isEmpty,
              url.query == nil, url.fragment == nil, url.path.hasPrefix("/") else { return nil }
        let file = url.resolvingSymlinksInPath()
        guard let values = try? file.resourceValues(forKeys: [.isRegularFileKey, .volumeIsLocalKey]),
              values.isRegularFile == true, values.volumeIsLocal == true else { return nil }

        let asset = AVURLAsset(url: file, options: [
            AVURLAssetReferenceRestrictionsKey: AVAssetReferenceRestrictions.forbidAll.rawValue
        ])
        return await withTaskCancellationHandler {
            guard !Task.isCancelled, let metadata = try? await asset.load(.commonMetadata) else { return nil }
            for item in metadata where item.commonKey == .commonKeyArtwork {
                guard !Task.isCancelled else { return nil }
                guard let data = try? await item.load(.dataValue), !Task.isCancelled,
                      let image = thumbnail(data) else { continue }
                return Task.isCancelled ? nil : image
            }
            return nil
        } onCancel: {
            asset.cancelLoading()
        }
    }

    private static func thumbnail(_ data: Data) -> CGImage? {
        guard !data.isEmpty, data.count <= 16 * 1024 * 1024 else { return nil }
        let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: 768
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}
