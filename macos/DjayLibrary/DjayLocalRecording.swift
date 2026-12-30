import Foundation

extension DjayLibrarySnapshot {
    /// The exact media item key from a resolved deck, not a title ID, ISRC, or display name.
    package static func localRecording(databaseURL: URL, trackID: String) throws -> URL? {
        guard !trackID.isEmpty, !trackID.utf8.contains(0) else { return nil }
        try Task.checkCancellation()
        let database = try DatabaseSnapshot(copying: databaseURL)
        try Task.checkCancellation()
        let keys = CollectionOfOne(trackID)
        guard let item = try database.values(in: "mediaItems", matchingKeys: keys)[trackID] else { return nil }
        let user = try database.values(in: "mediaItemUserData", matchingKeys: keys)[trackID]
        let analyzed = try database.values(in: "mediaItemAnalyzedData", matchingKeys: keys)[trackID]
        let titles = identityTitles(item: item, user: user, analyzed: analyzed)
        let aliases = Set(titles.compactMap { $0["uuid"]?.stringValue })

        var uris: [String] = []
        var aliasMatches: [(ids: [String], uris: [String])] = []
        for collection in locationCollections {
            // A location can name the media item inside its blob instead of using its row key.
            try database.forEachRow(in: collection) { row in
                try Task.checkCancellation()
                let ids = locationIDs(key: row.key, titleIDs: titleIDs(of: row.value))
                if ids.contains(where: { $0.utf8.elementsEqual(trackID.utf8) }) {
                    uris.append(contentsOf: uriList(row.value["sourceURIs"]))
                } else if !aliases.isDisjoint(with: ids) {
                    let candidates = uriList(row.value["sourceURIs"])
                    if !candidates.isEmpty {
                        aliasMatches.append((ids, candidates))
                    }
                }
            }
        }
        if !aliasMatches.isEmpty {
            // Only alias-only matches need the wider index to prove they belong to this track.
            let index = try recordingIndex(in: database)
            for match in aliasMatches where match.ids.contains(where: {
                index.trackForLocation($0)?.utf8.elementsEqual(trackID.utf8) == true
            }) {
                uris.append(contentsOf: match.uris)
            }
        }
        try Task.checkCancellation()
        return unambiguousLocalRecording(uris)
    }

    private static func recordingIndex(in database: DatabaseSnapshot) throws -> TrackIndex {
        func keyed(_ collection: String) throws -> [String: DjayValue] {
            var values: [String: DjayValue] = [:]
            try database.forEachRow(in: collection) { row in
                try Task.checkCancellation()
                if values[row.key] == nil {
                    values[row.key] = row.value
                }
            }
            return values
        }
        var items: [CollectionRow] = []
        try database.forEachRow(in: "mediaItems") { row in
            try Task.checkCancellation()
            items.append(row)
        }
        return try makeTrackIndex(
            items: items, userData: keyed("mediaItemUserData"), analyzed: keyed("mediaItemAnalyzedData")
        )
    }
}
