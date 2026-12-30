---
summary: "Reads djay Pro's decks for the V1 S8 deck page using Accessibility and djay's metadata cache."
type: readme
issues: [45]
---

# DjayDecks

Reads djay Pro's decks for the V1 S8 deck page (#45) and its preview:
Accessibility state per deck plus per-track analysis from djay's metadata cache.
It never sends anything to djay or the S8. DJ Rig V2 uses the djaykit feed for
live deck state; it does not fall back to deck polling through Accessibility.
See [deck pages and the V2 migration](../../docs/s8/deck-pages.md).

## Origin and files

Ported from the MIT-licensed `djay-phrase-tool` prototype (`Sources/DjayBridge`),
which builds on [kyleawayan/djay-pro-bridge](https://github.com/kyleawayan/djay-pro-bridge).
The copyright and permission notice is in [`NOTICE`](NOTICE).

| File                                     | Status                                                                                                                                       |
| ---------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------- |
| `DeckReading.swift`                      | Ported (`DeckParser`, label parsing incl. French labels); `DeckReading` fields renamed                                                       |
| `DeckAccessibility.swift`                | Ported (AX tree walk) behind the `DeckAccessibility` protocol, changed to one walk for all decks; `DeckReader` and `DeckAccessError` are new |
| `TimeInterpolator.swift`                 | Rewritten (#83): keeps the time inside the second of djay's label; only the label and pitch parsing are ported                               |
| `PlayStateDebouncer.swift`               | Ported; clock is injectable; `activeSince`, the sample gap limit and confirmation by a moving time label added                               |
| `TrackCatalog.swift`                     | Adapted from `DjayLibraryLookup` (title and artist lookup); `AnalysisStore` and `LibraryCatalog` are new and use `DjayLibrary`               |
| `TrackAnalysis.swift`, `Inflate.swift`   | New (decoding of the `.djayMetadata` plist)                                                                                                  |
| `DeckTracker.swift`, `DeckMonitor.swift` | New (per-deck state, polling)                                                                                                                |

Not ported: phrase counting, downbeat stores, the prototype UI.

## Dependencies

`DjayLibrary` looks up tracks and cues in a read-only copy of the database.
`DjayDecks` reads each deck through Accessibility. `DjaySidebar` reads the
library and sidebar. `S8Views` draws each `DeckSnapshot` without asking djay.
