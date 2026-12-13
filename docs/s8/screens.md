---
summary: "Display protocol summary, source conflicts, macOS ownership and the phased first-frame test plan."
type: reference
issues: [26]
---

# S8 screens

Research and first-frame test plan for #26, with results. Phases 2 and 4
sent frames to the S8 from this bridge's tools
([screen-frame-validation.md](screen-frame-validation.md)). Phase 5
(repeated frames, held claim, partial updates) ran on 2026-11-10
([screen-stream-validation.md](screen-stream-validation.md)).

Sidebar mirroring: [djay-sidebar-access.md](djay-sidebar-access.md) (#48).

<?toc?>

- [What we know](#what-we-know)
  - [Reconciling Encdr and the protocol repo](#reconciling-encdr-and-the-protocol-repo)
  - [Differences from the S4 MK3 path](#differences-from-the-s4-mk3-path)
  - [macOS ownership](#macos-ownership)
- [Page content and rendering](#page-content-and-rendering)
  - [Library views first](#library-views-first)
  - [Deck and waveform pages later](#deck-and-waveform-pages-later)
- [First-frame test plan](#first-frame-test-plan)
  - [Common rules](#common-rules)
  - [Recovery](#recovery)
  - [Phase 0: agent stop (no S8 output)](#phase-0-agent-stop-no-s8-output)
  - [Phase 1: claim only](#phase-1-claim-only)
  - [Phase 2: first frames](#phase-2-first-frames)
  - [Phase 3: only if phase 2 shows nothing](#phase-3-only-if-phase-2-shows-nothing)
  - [Phase 4: full frame](#phase-4-full-frame)
  - [Phase 5: repeated frames, held claim and partial updates](#phase-5-repeated-frames-held-claim-and-partial-updates)
  - [What to record](#what-to-record)
- [Frame rate limit and ways past it](#frame-rate-limit-and-ways-past-it)
- [Still open after this plan](#still-open-after-this-plan)

<?/toc?>

## What we know

Sources:

- [kontrol-s8-protocol](https://github.com/gusgustavodj/kontrol-s8-protocol)
  (`docs/overview.md` §10, `data/display-payloads.json`,
  `data/DISPLAY_INITIALIZATION.csv`; CC BY 4.0)
- Encdr's S8 descriptor and hardware docs
- the S4 MK3 screen code in `src/screens.rs`

Evidence for S8 displays is Windows (NI driver) and Android (experimental)
only. No source shows a working macOS path.

| Item                                   | Value                                                                                                                     | Confidence                                          |
| -------------------------------------- | ------------------------------------------------------------------------------------------------------------------------- | --------------------------------------------------- |
| Transport                              | Interface 6 (`FF/BD/00`), bulk OUT `0x04`, max packet 512                                                                 | Both sources agree; works on macOS (phases 2, 4)    |
| Geometry                               | Two 480×272 panels; screen 0 left, screen 1 right                                                                         | Confirmed on macOS                                  |
| Header                                 | `84 00 SS 60 00 00 00 00 00 00 00 00 01 E0 01 10` (16 bytes, `SS` = screen)                                               | Observed payloads; works on macOS                   |
| Body                                   | Commands `OP 00 CNT_HI CNT_LO`, counts in pixel pairs, total `0xFF00`                                                     | Observed payloads; LITERAL and REPEAT work on macOS |
| Opcodes                                | `00` LITERAL (+4×CNT bytes), `01` REPEAT (+4 bytes), `02` SKIP                                                            | Observed payloads; SKIP untested                    |
| Footer                                 | `03 00 00 00 40 00 SS 00`                                                                                                 | Both agree; works on macOS                          |
| Pixels                                 | 16-bit big-endian RGB565                                                                                                  | Confirmed on macOS (phases 2, 4)                    |
| Init                                   | Optional feature SET_REPORT `0xF8` on interface 5, `E0 01 10 01 05 60 00 64 32 00`; byte 8 seen as `0x14`, `0x50`, `0x64` | Windows only; not needed on macOS                   |
| Shutdown, max frame size, refresh rate | Unknown; a full 261,148-byte frame works                                                                                  | Not demonstrated                                    |

### Reconciling Encdr and the protocol repo

Encdr describes a "raw" 20-byte header ending `00 00 FF 00`, while the
protocol repo describes run-length commands after a 16-byte header. They
agree: `00 00 FF 00` is a single LITERAL command covering all `0xFF00` pairs.
A full uncompressed frame is therefore 16 + 4 + 261,120 + 8 = 261,148 bytes.
Phase 4 confirmed that the S8 displays it.

Encdr is wrong or stale in three places:

- Its screen reference doc puts the panels on interfaces 1 and 2, which are
  audio.
- Its `0x66`/`0x67` screen IDs at byte 3 are an old hypothesis; byte 2 holds
  the screen and byte 3 is `0x60`.
- It states BGR565; phases 2 and 4 showed RGB565.

### Differences from the S4 MK3 path

`src/screens.rs` sends 320×240 raw pixels on interface 4, endpoint `0x03`,
header byte 3 `0x21`, a 4-byte footer, and no commands. The S8 needs its own
packet builder (#44). Its pages are rendered by the app, not by the S4
raster and text code (see [Page content and rendering](#page-content-and-rendering)).

### macOS ownership

With the S8 in MIDI mode, `NIHardwareAgent` holds a user client on interface 6
(see [input-capture.md](input-capture.md)). It draws Controller Editor labels
on the panels. A direct claim of interface 6 needs that client gone. The S4
app does this by force-quitting the agent (SIGKILL, because a clean NI shutdown
blanks S4 panels) and relaunching it afterwards.

Phase 0 settled whether the S8 keeps sending Evan's MIDI when the agent is
gone ([agent-stop-validation.md](agent-stop-validation.md)): it does not. The
agent turns HID input into MIDI on its virtual `Traktor Kontrol S8 Input`
port; the controller's own MIDI port stays silent. With the agent stopped,
HID input keeps flowing, interface 6 is free and the panels keep the last
labels, but Djay gets no MIDI. `open -g` restores everything.

So the hybrid setup is out. Two routes remain:

- **Full bridge control:** stop the agent, claim interface 6 and translate
  every S8 control from HID with the bridge's own Djay mapping (#13, #14), as
  the S4 app does.
- **NI-service screens:** keep the agent and Evan's mapping, and send frames
  through NI's own service. Encdr v0.8.4 has such a route (CFMessagePort to
  `NIHostIntegrationAgent`), used when interface 6 cannot be claimed. There
  is no macOS evidence yet that it works for the S8.

**Decision (#26): full bridge control.** The bridge stops the agent, claims
interface 6 and translates every S8 control from HID with its own Djay
mapping, as the S4 app does. Evan's layout and ideas carry over into the S8
catalog (#13, #14); his Controller Editor template and mapping file do not.
This removes the dependency on Controller Editor and NI's agent, which no
longer receive S8 support. The NI-service route is not pursued.

## Page content and rendering

The S4 pages show only what Djay sends as MIDI feedback. The S8 panels can
show more, read from Djay's own data. Library views come first: the laptop
already shows waveforms, while some library views are hard to reach in Djay
or do not exist there.

**Decision: the app renders, the bridge transports.** The menu-bar app builds
each 480×272 panel offscreen at 1x, converts it to RGB565 big-endian and hands
frames to the Rust child. The bridge owns interface 6 and paces transfers
(#44). `S8Host --screens` puts the views on the panels
([panel-views.md](panel-views.md), #27).

### Library views first

Views: playlists, tracks related to the one on a deck, tracks played before
or after it, and Djay's queue. The display buttons and screen encoders
navigate them (#51); a 960×272 window prototype comes first (#50).

| Source                                                                    | Data                                                                                                | Limits                                                                                       |
| ------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------- |
| `MediaLibrary.db` snapshot (db, `-wal`, `-shm` together), read-only (#49) | Tracks, playlists and items, queue, history sessions and plays                                      | YapDatabase with TSAF objects; the decoder exists in djaykit (Python) and needs a Swift port |
| djaykit related index, exported between sets (prime-optimal/djaykit#81)   | Related tracks per track: co-play transitions, harmonic, BPM and artist scores; before/after counts | Built from play history; the views must work without it                                      |

Acting on a chosen track is the open problem (#48). Djay's MIDI load and
Add to Queue act only on Djay's selected row, and its MIDI feedback carries no
library state, so the app needs Accessibility to find and select the track.
Writing Djay's own Related links from the same index is djaykit work
(prime-optimal/djaykit#80, #82), with Djay quit.

### Deck and waveform pages later

An earlier prototype, `djay-phrase-tool` (MIT, built on
[kyleawayan/djay-pro-bridge](https://github.com/kyleawayan/djay-pro-bridge)),
reads Djay's decks and lays out two 480×272 surfaces in a window (#45). It
cannot show decks 3 and 4 while Djay shows its two-deck layout: Djay exposes
only the decks of its current view
([deck-pages.md](deck-pages.md#limits), #93).

| Source                                              | Data                                                                | Limits                                                                                                 |
| --------------------------------------------------- | ------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------ |
| Accessibility, Djay's window (about 8 polls/s)      | Title, artist, BPM, key, elapsed/remaining, playing                 | View-dependent: time can vanish with the library expanded; BPM has one decimal                         |
| `MediaLibrary.db` and the analysis cache, read-only | Overview waveform envelope, 3-band samples, beats, bars, cue points | About 2–11 waveform samples/s: an overview, not a zoomed scrolling waveform; key in the blob undecoded |

Its layout is the starting point: a header with title, artist, BPM, key and
time; an overview waveform; a phrase, next-cue and section row.

Built in #45 as `DjayDecks` and the deck page in `S8Views`; see
[deck-pages.md](deck-pages.md) for fields, limits and the live preview check.

## First-frame test plan

Each phase needs separate approval. Stop at the first unexpected result and
record it here before going further.

### Common rules

- Interfaces touched: 5 (read; optional `0xF8` in phase 3 only) and 6. Never
  interface 4 (DFU), never a configuration change, reset or firmware request.
- One frame per approved step, each a single bulk transfer with a 500 ms
  timeout. No retries, no loops, no partial frames, no SKIP commands.
- The passive recorder runs throughout so HID and MIDI side effects are
  logged.
- Djay stays open but no track is playing. Complete the
  [safe S8 handoff](user-guide.md#safe-s8-handoff) before stopping the agent.
- Stop conditions: any transfer error, timeout or short write; the S8
  disconnecting or its controls freezing; unexpected LED or audio changes.
  On a stop, release the interface and go to recovery.

### Recovery

1. Release interface 6 and quit the test tool.
2. Relaunch `NIHardwareAgent` (`open` on its app bundle under
   `/Library/Application Support/Native Instruments/Hardware/`), as the S4
   app does.
3. After the agent is back, reopen Controller Editor and check its labels and deck
   selection on both sides. Check that left PLAY sends ch 1 CC 10.
4. Stop if anything is wrong.

### Phase 0: agent stop (no S8 output)

1. Confirm Controller Editor is closed and stop `NIHardwareAgent` with `SIGTERM` only.
   If it does not stop, abort without force-quitting it.
2. Observe: panel contents, whether interface 6 has no client in `ioreg`,
   and whether left PLAY, a CUE button and a pad still send MIDI.
3. With Controller Editor still closed, wait 30 seconds to check whether the agent
   relaunches.
4. Run recovery.

Result: MIDI does not survive. Full bridge control or the NI-service route,
chosen in #26, decides whether phase 1 runs.

### Phase 1: claim only

Claim interface 6 with `nusb` (the same way `UsbScreens::open` claims the S4
interface), hold for 5 seconds, release. No transfers. Observe that HID
still flows; MIDI is already gone while the agent is stopped.

`examples/s8-screen-claim.rs` does this and nothing else. It refuses to run
while NIHardwareAgent is running. It opens the one connected S8, claims
interface 6, holds it for 5 seconds and releases it. `mise run
s8:screen-claim` runs it during an attended agent stop with the passive
recorder.

Result: the claim succeeds and disturbs nothing. HID keeps flowing, and the
agent takes interface 6 back on relaunch
([screen-claim-validation.md](screen-claim-validation.md)).

### Phase 2: first frames

Left panel only, one frame each:

1. The observed `BLACK_0` payload, byte for byte (32 bytes):
   `84 00 00 60 00 00 00 00 00 00 00 00 01 E0 01 10`
   `01 00 FF 00 00 00 00 00 03 00 00 00 40 00 00 00`.
   Expected: the left panel goes black.
2. A solid colour built from the same frame, REPEAT pair `F8 00 F8 00`
   (32 bytes). The panel turns red if pixels are RGB565, blue if BGR565.
   This settles the colour order.
3. The same two frames on the right panel (screen byte and footer byte
   `01`).

`examples/s8-screen-frame/` builds and sends one frame per run. The modes are
`black`, `f800` and `pattern`, with `--screen left|right`. It refuses to run
while NIHardwareAgent is running. `mise run s8:screen-frame first` runs the
four steps during an attended agent stop with the passive recorder.

Result: all four frames display as expected, and `F8 00` shows red, so the
pixels are RGB565 ([screen-frame-validation.md](screen-frame-validation.md)).

### Phase 3: only if phase 2 shows nothing

Send the `0xF8` feature report once, then repeat phase 2 step 1. This is
the only interface 5 output in the plan.

Result: not run; phase 2 frames displayed without it.

### Phase 4: full frame

One full LITERAL frame (261,148 bytes) with a test pattern: corner markers
and labelled colour bars, like `screens::test_pattern` for the S4. This tests
whether the S8 accepts uncompressed frames, which would let the bridge reuse
the S4 rendering with a simpler encoder.

`mise run s8:screen-frame pattern rgb` sends it to the left panel, then the
right.

Result: the S8 accepts uncompressed frames. The pattern displays exactly as
intended on both panels, each transfer taking about 16 ms. The last frame
stays after the interface is released, and the relaunched agent redraws its
labels ([screen-frame-validation.md](screen-frame-validation.md)).

### Phase 5: repeated frames, held claim and partial updates

Run on 2026-11-10; the result follows the plan. Each step needs the earlier
ones to pass. Every frame is a
full LITERAL frame unless stated, drawn by the shared encoder with a frame
counter and a bar that moves every frame, so tearing, flicker and dropped
frames show. Streaming steps claim interface 6 once and hold it for the whole
step.

1. **Held claim, one panel at a time.** Left panel at 10, 20, 30 and 60 frames
   per second, 5 s each, then the right panel the same way. Stop at the first
   transfer error or timeout. Pass: no error, and the observer names the
   highest rate with a steady bar and counter.
2. **Alternating panels.** Left, right, left, ... at the same four rates (rate
   counted per panel, so 60 means 120 transfers per second), 5 s each. Same
   stop condition and pass rule.
3. **Unpaced burst.** 120 full frames to the left panel back to back, to measure
   the transfer ceiling. Stop at the first error or timeout. Pass: no error.
4. **Soak.** 60 s alternating both panels at 30 frames per second per panel, or
   at the highest rate that passed steps 1 and 2 on both panels if that is
   lower. Pass: no error and steady for the whole minute.
5. **Partial updates**, last because the format is unverified. Over a known
   solid F800 background, one frame with a full-panel header that uses SKIP for
   the top half and LITERAL for the bottom half; then, over a fresh F800
   background, one frame whose header names a sub-rectangle (x 160, y 96,
   160 x 80) filled with LITERAL. One frame each, photo after each. Whatever
   the panel shows is the result; a rejected transfer ends the step.
6. **Exit state.** Stream 5 s alternating at 30 frames per second and stop
   without a final frame; photograph both panels. Start a 30 s stream, `kill -9`
   the tool after 4 s (the runner does this), photograph the panels, then start
   the tool again and send one clean full pattern frame to each panel. This
   shows whether a cut-off frame leaves the panel usable.

Bounds, enforced by the tool: 500 ms timeout per transfer, no retries, the tool
stops at the first error or timeout, at most 3,600 frames and 60 s (stage gaps
included) per invocation, 1 to 60 frames per second. Only interface 6 is
claimed (the passive recorder reads interface 5). The runner stops the whole
run at the first failed step, or when the observer answers `stop`, and goes to
the recovery above (`open -g` on the agent bundle, PLAY check). Stages inside
one invocation are 2 s apart. The tool refuses to send while NIHardwareAgent
runs or unless exactly one S8 is connected; `--dump` writes every mode's frames
or their hashes without a device.

`examples/s8-screen-frame/` has `stream`, `burst` and `partial skip|rect`
besides the single frames. `mise run s8:screen-stream` runs the six steps
during an attended agent stop. It writes raw logs to
`docs/s8/captures/screen-stream-<UTC>/`. What each step should show,
decoded from the frames the tool sends, is in
[screen-stream-expected.md](screen-stream-expected.md). The runner lists the
pictures before each prompt.

Result: no transfer failed. A full frame takes about 16.6 ms, so the S8
accepts about 60 full frames per second in total: 60 per second on one panel,
or 30 per second on each of two, which held for the 60 s soak. The SKIP
command and the sub-rectangle header both work as guessed. A stream that
ends leaves the last frame on the panels. After a `kill -9` mid-stream both
panels showed the S8's startup screens, and the next clean frame displayed
correctly ([screen-stream-validation.md](screen-stream-validation.md)).

### What to record

For each step:

- the exact bytes or a hash for full frames;
- transfer status;
- panel photo;
- whether MIDI and HID still flowed;
- what happened on recovery.

For phase 5, per step and panel:

- frames sent, achieved rate, and transfer time (minimum, median, 95th
  percentile and maximum);
- errors;
- what the observer saw (tearing, flicker, stale areas);
- MIDI and HID flow from the passive recorder;
- the panel state after exit and after recovery.

Record in a validation file under `docs/s8/`, not in this plan.

## Frame rate limit and ways past it

Phase 5 found a byte rate, not a frame rate: about 15.7 MB per second on
bulk OUT `0x04`, whatever the frame size
([screen-stream-validation.md](screen-stream-validation.md)). A full
uncompressed panel is 261,148 bytes and takes 16.6 ms, which gives 60 full
frames per second in total, or 30 on each of two panels.

What does and does not set the limit:

- **Not the picture.** Full frames are uncompressed, so every one has the
  same size and takes the same time whatever it shows.
- **Not a panel refresh.** Smaller frames took proportionally less time
  (160×80 in 1.7 ms, half a panel in 8.2 ms).
- **Not the bus speed as such.** The S8 was linked at High Speed
  (480 Mbit/s); 15.7 MB per second is about a quarter of that.
- **Open: the S8 or the hubs.** In the run the S8 sat behind two hubs of a
  dock on an M4 Mac mini, sharing the second hub with a keyboard.
  [INFERENCE] The S8's own controller sets the rate; hubs do not normally
  cost that much. Untested.
- **Qt and QML are not a faster route.** [INFERENCE] From general knowledge
  of these screens, not from our captures: the S8 runs no Qt. Traktor draws
  its QML on the computer and sends pixels over this same endpoint, so a
  QML mod changes what is drawn, not how fast it travels.

To revisit later:

1. **Direct-port test.** Plug the S8 into a port of the Mac itself and send
   one burst (`s8-screen-frame burst`, 120 frames, 2 s). A median well under
   16.6 ms means the dock was the limit. This sends to the S8 and needs
   approval.
2. **Send fewer bytes.** The format has run-length (REPEAT), SKIP and
   sub-rectangle frames, all confirmed on the S8. Library views are mostly
   static text, so sending only changed rows would cost a millisecond or two
   per update. The bridge sends full frames only; it does not do this yet.

Until then the bridge keeps its cap of 30 frames per second per panel.

## Still open after this plan

- Input-to-panel latency, rates above 60 frames per second, partial updates
  inside a stream, and why a killed stream brings up the startup screens:
  not covered by phase 5
  ([screen-stream-validation.md](screen-stream-validation.md#not-covered)).
- The bridge-side frame channel (stdin records, status lines, pacing,
  exit frames) is specified in [screen-transport.md](screen-transport.md)
  and unexercised on hardware (#44).
- The views on the panels through `S8Host --screens` are unchecked on the
  S8. A clean stop leaves both panels black until the agent is relaunched
  ([panel-views.md](panel-views.md#stop-and-panel-state), #27).
