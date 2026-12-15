import Foundation

package struct DjaySavedCues: Equatable, Sendable {
    package let duration: Double
    package let points: [DjayCuePoint]

    package init(duration: Double, points: [DjayCuePoint]) {
        self.duration = duration
        self.points = points
    }

    package static func load(databaseURL: URL, trackIDs: Set<String>) throws -> [String: DjaySavedCues] {
        let keys = trackIDs.lazy.filter { !$0.isEmpty && !$0.utf8.contains(0) }
        guard !keys.isEmpty else { return [:] }

        let database = try DatabaseSnapshot(copying: databaseURL)
        let durations = try database.values(in: "mediaItems", matchingKeys: keys).compactMapValues { item -> Double? in
            guard let duration = DjayLibrarySnapshot.mediaItemDuration(item), duration.isFinite, duration > 0
            else { return nil }
            return duration
        }
        guard !durations.isEmpty else { return [:] }

        let users = try database.values(in: "mediaItemUserData", matchingKeys: durations.keys)
        var result = [String: DjaySavedCues](minimumCapacity: durations.count)
        for (key, duration) in durations {
            result[key] = DjaySavedCues(duration: duration, points: DjayLibrarySnapshot.makeCuePoints(users[key]))
        }
        return result
    }
}
