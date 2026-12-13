---
summary: "Renders djay Pro's right-hand sidebar onto the two Kontrol S8 panels and encodes the result as S8 screen frames."
type: readme
issues: [50, 162]
---

# S8Views

Renders djay Pro's right-hand sidebar onto the two Kontrol S8 panels
(480×272 each) and encodes the result as S8 screen frames. Refs #50.
Nothing here talks to the S8 or to djay: it consumes sidebar snapshot JSON
(schema 1) and produces bitmaps and frame buffers.

<?toc?>

- [Pieces](#pieces)
- [Panel content](#panel-content)
- [Selection model](#selection-model)
- [Display-button mapping](#display-button-mapping)
- [Frame format](#frame-format)
- [S8Preview](#s8preview)
  - [Live deck waveform](#live-deck-waveform)
  - [Offline deck waveform](#offline-deck-waveform)
- [Fixtures](#fixtures)
- [Tests](#tests)

<?/toc?>

## Pieces

| File                     | Role                                                                                                                                                                  |
| ------------------------ | --------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `SidebarSnapshot.swift`  | Decodes snapshot JSON (schema 1). Unknown row kinds become `.unknown`; `bpm` may be a string or a number.                                                             |
| `Layout.swift`           | Panel metrics, display-button slot map, `ViewState` (selection and scroll).                                                                                           |
| `SidebarNavigator.swift` | `FixtureLibrary` (file or directory of snapshots) and `SidebarNavigator` (button presses and encoder moves swap snapshots and selection).                             |
| `PanelRenderer.swift`    | Draws a panel with CoreGraphics and CoreText (no AppKit, no `ImageRenderer`; macOS 12).                                                                               |
| `Bitmap.swift`           | RGBA bitmap, PNG writer, `S8Frame` (RGB565 big-endian frame builder) and the drawing canvas.                                                                          |
| `LivePanels.swift`       | `LivePanels` (a live snapshot to a `ViewState`, keeping the scroll position per list) and `PanelFeed` (renders both panels and returns records for the changed ones). |
| `S8Record.swift`         | The `S8FR` stdin record of the bridge's `--s8-screens-stdin` channel.                                                                                                 |

## Panel content

- **Left panel: navigation.** Tab strip, heading, scrolling row list with
  the selected row highlighted. Header rows are amber labels on a raised bar,
  action rows (for example "Show More") are outlined buttons, track rows show
  title and artist with BPM, key and time columns. A thin scrollbar appears
  when rows overflow.
- **Right panel: detail.** The djay main-library selection at a glance:
  title (two lines), artist and large BPM, key and time tiles, plus "n of m".
  Its strip shows the active tab's sub-tabs (for Info, "Related").
- **Deck page** (`DeckSnapshot.swift`, `DeckPanel.swift`): one deck on a
  panel; see [`docs/s8/deck-pages.md`](../../docs/s8/deck-pages.md).

## Selection model

djay's load and queue act on the selected row, and a row clicked in the
sidebar counts just like a row in the main library table. Info and Related
follow the main selection. #48 found that setting `AXSelected` on a sidebar
row through AX does not retarget queueing, while `AXSelectedRows` on the main
table does, so a real click and the AX attribute differ. For now the screen
encoder means "move djay's main library selection":
`SidebarNavigator.move(by:)` steps the main selection (the fixtures' library
tracks stand in for the main table), the right panel always shows it, and the
Library tab's highlight follows it. Other tabs keep their rows unselected.
Selecting sidebar rows (Queue, History, Related) through AX is open for #51.

Live (`LivePanels`, used by `S8Host --screens`) does not step a selection of its own.
The highlight and the right panel are the row djay reports as selected in the sidebar
table, on every tab. Nothing is shown once djay drops it
([`docs/s8/panel-views.md`](../../docs/s8/panel-views.md#selection)).

## Display-button mapping

Each panel's strip has eight slots, one per display button above the panel.
Slots 1 and 4 belong to NI (colour settings, Controller Editor template
switch) and are drawn as dim "NI". Tabs fill slots 2, 3, 5, 6, 7, 8 in the
order djay exposes them; tabs beyond six are not shown. Left buttons switch
the sidebar tab; right buttons switch the sub-tab (pressing the active
sub-tab returns to the plain tab). The selected tab or sub-tab is filled
blue. The slot number is printed above each label.

## Frame format

`S8Frame.make(screen:bitmap:)` returns 261,148 bytes, as validated in
[`docs/s8/screen-frame-validation.md`](../../docs/s8/screen-frame-validation.md):

1. 16-byte header `84 00 SS 60 00 00 00 00 00 00 00 00 01 E0 01 10`
2. LITERAL command `00 00 FF 00`
3. 480×272 pixels, row-major from the top-left, RGB565 big-endian (261,120 bytes)
4. 8-byte footer `03 00 00 00 40 00 SS 00`

`SS` is `00` for the left panel and `01` for the right. Colours are truncated
to 5/6/5 bits (`r & F8`, `g & FC`, `b >> 3`).

## S8Preview

```sh
swift run --package-path macos S8Preview macos/S8ViewsTests/Fixtures
swift run --package-path macos S8Preview snapshot.json --zoom 2
swift run --package-path macos S8Preview DIR --no-window --png out/png --frames out/frames
```

An AppKit window shows both panels side by side at 1x (`--zoom 2` or `z` for
2x). The argument is one snapshot file or a directory of `*.json` files (the
first file sorted by name is shown first). Keys:

| Key               | Stands in for                                                                                         |
| ----------------- | ----------------------------------------------------------------------------------------------------- |
| `1`–`8`           | Left display buttons 1–8 (switch tab; loads the fixture whose selected tab matches)                   |
| `q w e r t y u i` | Right display buttons 1–8 (switch sub-tab)                                                            |
| Up / Down         | Screen encoder (move selection, skipping header rows)                                                 |
| `z`               | Toggle 1x / 2x                                                                                        |
| `f`               | Write the current state to the `--frames` / `--png` directories as `current-left` and `current-right` |

`--frames DIR` writes `NN-left.s8frame` and `NN-right.s8frame` and `--png DIR`
writes matching PNGs, for every snapshot in the library at startup.
`--no-window` exits after writing.

### Live deck waveform

Run the OSC producer with WebSocket output enabled on the same Mac. Then run:

```sh
swift run --package-path macos S8Preview --live-waveform --window \
  --port 10002 --left-deck 3 --right-deck 4
```

The preview only reads the producer's `ws://127.0.0.1:10002/v2` feed. It opens
neither djay nor the S8 and controls nothing. `--window` shows the scrolling
panels side by side. Use `--output-dir preview` to save or replace `left.png`
and `right.png` as they change, with or without the window.

Decks C and D are the defaults. `--zoom-seconds` sets the detail span (default 8); `--seconds`
stops the preview after a set time. Otherwise, close the window or press Ctrl-C.

Timing works without a recording. The centered viewport follows reported
positions through pauses, seeks and loop wraps. The preview does not guess
playback speed or interpolate. If a deck stops reporting positions, its time
becomes stale within one second, even if another deck is still reporting.
It discards delayed messages and reconnects automatically if the socket closes.

To opt into peaks, pass `--proof proof.json`. This separate, trusted manifest
must bind the feed's resolved `track_id` to the exact local recording and
file revision. Verify the file's SHA-256 and independently check that the
recording's decoded frame zero equals deck time zero and the durations agree.
Do not copy a tile's self-reported digest as proof or rely on a title match.

```json
{
  "version": 1,
  "bindings": [
    {
      "session_id": "00000000000000000000000000000001",
      "deck": 3,
      "load_generation": 7,
      "track_id": "library-track-id",
      "recording_id": "library-track-id",
      "digest": "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef",
      "deck_duration_seconds": 16,
      "origin_seconds": 0,
      "tiles": ["peaks/part-1.json", "peaks/part-2.json"]
    }
  ]
}
```

The `recording_id` must equal the feed's resolved `track_id`.
Export each tile for the same session, generation and recording ID. Tile
paths are relative to the manifest. Each tile covers `480 × stride_frames`
frames; to continue where one ends, add that number to the next tile's origin.
Tiles of the same sample grid can cover one viewport together. If the zoom
range has a gap, the overview stays visible but the detail does not fill it.

After a new track load or feed restart, export tiles under new file names and
replace the manifest atomically. The preview picks up a replacement within
about half a second and loads the exports in the background. It does not
reuse proof for another deck, load, session or track. Missing, mismatched or
unverified data leaves timing only. Keep proof files, exports and private
recordings outside the repository.

### Offline deck waveform

```sh
swift run --package-path macos S8Preview --waveform --time deck.json \
  --tile peaks.json --output /tmp/deck --zoom-seconds 8
```

This mode reads only local files. It opens no window, connects to no feed, and
does not touch djay, the controller or Browse controls. The output directory must
exist. One snapshot writes `deck.s8frame` and `deck.png`; an array replays in file
order and adds `-0000`, `-0001` and so on to the prefix. Each 480×272 PNG is
decoded from its corresponding literal RGB565 frame.

`--time` accepts a `deck-state/2` deck message or an array of those messages.
For example, a time-only snapshot of deck C:

```json
{
  "schema": "deck-state/2",
  "type": "deck",
  "deck": 3,
  "session_id": "example-session",
  "sequence": 42,
  "load_generation": 7,
  "state": "paused",
  "identity": "unmatched",
  "track_id": null,
  "time": 12.5,
  "duration": null
}
```

For a verified local recording, add a `recording` object with `recording_id`
and `digest` (the file's lowercase hexadecimal SHA-256). Supply this object
only if the loaded recording and file revision were checked independently and
both clocks share a time origin. A library title or artist match does not prove
either. Use the same recording ID in `track_id` and in the separate tile.

The preview also requires `identity: "resolved"`, a current paused or playing
state, and matching session, load generation and digest. If resolved IDs or
verified digests disagree within one deck's session and generation, none gets peaks.
The decoded duration must agree within 50 ms and within 1% of deck duration.
Duration agreement alone does not prove alignment.

Repeat `--tile` to supply detail tiles at multiple offsets or resolutions.
Tile JSON version 1 carries `session_id`, `recording_id`, `generation` and
`status`. An `available` tile also has `digest`, `sample_rate`, `frame_count`,
`overview` and `zoom`.

The overview has 480 proportional bins covering the whole recording. The zoom
has `origin_frame`, `stride_frames` and `extrema`, 480 consecutive bins of that
stride on the decoded sample clock. The origin can be negative and must align
to the stride. Each bin is a signed PCM16 `[min, max]` pair, or `null` if it
contains no frames.

The detail view chooses the finest set of neighboring tiles that covers the
in-track part of the requested span. The playhead stays centered; space outside
the recording stays blank. The default span is 8 seconds. Set `--zoom-seconds` or add a numeric
`zoom_seconds` to a replay snapshot (0.25–120 seconds).

With no covering detail tile, the overview remains. With no verified waveform,
only known timing is shown. Stale positions are hidden, and snapshots are never
extrapolated. Minute ticks come from duration; this tile format has no beats,
bars or cues.

Keep local audio, exported peaks and images derived from private recordings
out of the repository.

## Fixtures

`macos/S8ViewsTests/Fixtures/` is a copy of the real snapshots #48 captured
from djay (`docs/s8/fixtures/sidebar/`): `library`, `queue`, `match`,
`session` (labelled History), `info` and `info-related`, using the 13-track
SOMA library. Tab ids are `library`, `queue`, `match`, `session`, `info`;
Info's sub-tabs are `info` and `related`. The navigator picks a tab's
snapshot by its selected tab and sub-tab ids and lands on the Info sub-tab
that is first in the strip. Info shows its fields as header rows
(`TITLE: …`); an empty queue, match or Related shows a `Drop …` hint row.

## Tests

```sh
swift test --package-path macos --filter S8ViewsTests
```
