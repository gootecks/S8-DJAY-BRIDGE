import Foundation
import S8Views

/// The table exposes text, not file IDs. Never choose between indistinguishable local copies.
struct ProofIdentity: Equatable, Sendable {
    let title: String
    let artist: String
    let seconds: Int

    init?(_ track: BrowserTrack) {
        guard !track.id.isEmpty, !track.artist.isEmpty, track.title != "Untitled",
              let duration = track.duration, let seconds = Int(exactly: duration.rounded()) else { return nil }
        title = track.title
        artist = track.artist
        self.seconds = seconds
    }

    static func unique(_ track: BrowserTrack, in entries: [BrowserEntry]) -> Bool {
        guard let identity = ProofIdentity(track) else { return false }
        var found = false
        for entry in entries where entry.track.title == track.title && ProofIdentity(entry.track) == identity {
            guard !found, entry.track == track else { return false }
            found = true
        }
        return found
    }

    func matches(_ row: SidebarSnapshot.Row) -> Bool {
        guard row.kind == .track, row.title == title, row.artist == artist, let time = row.time else { return false }
        let clock = BrowserTrack.clock(Double(seconds))
        return time == clock || (clock.count == 4 && time == "0" + clock)
    }

    func index(in rows: [SidebarSnapshot.Row]) -> Int? {
        var match: Int?
        for index in rows.indices where matches(rows[index]) {
            guard match == nil else { return nil }
            match = index
        }
        return match
    }
}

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
