---
summary: "Read-only model of djay Pro's media library for S8 screen tools and DJ Rig."
type: readme
issues: [49]
---

# DjayLibrary

Read-only model of djay Pro's media library for S8 screen tools and DJ Rig. DJ Rig uses
it for its local Browse catalog and saved cues. A library record does not prove which
recording is loaded on a deck.

- `DjayLibrarySnapshot.load(databaseURL:)` copies `MediaLibrary.db` and any `-wal` and `-shm`
  files into a temporary directory. SQLite opens only the copy, in read-only mode.
  The copy is removed afterwards.
- `DjayLibrarySnapshot.defaultDatabaseURL` points at
  `~/Music/djay/djay Media Library.djayMediaLibrary/MediaLibrary.db`.
- Values: `tracks` (`DjayTrack`: id, title, artist, album, genre, BPM, Camelot key,
  duration, path), `playlists` (ordered `trackIDs`, folder `childIDs`), `queue`, and
  `historySessions`. History sessions hold plays ordered by start time. Plays resolve to
  library tracks by title ID, ISRC, then normalized title and artist.
- `coPlayNeighbours(of:limit:)` returns the tracks played immediately before and after a
  track within the same history session, ranked by play count then recency.
- Blobs are decoded by a port of djaykit's TSAF decoder (`TSAFDecoder.swift`) and a small
  `NSKeyedArchiver` reader (`KeyedArchive.swift`).

The real-library fixture has no playlist membership or queue entries. Synthetic fixtures
cover those fields, including one based on the field layout observed in djay Pro 6.0.2
with synthetic values. Decoding of the reference library is checked against djaykit output.
See [`DjayLibraryTests/Fixtures`](../DjayLibraryTests/Fixtures).
