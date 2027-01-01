# Changelog

This fork follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).
DJ Rig uses its own `dj-rig-vX.Y.Z` tags. Its releases do not replace Kontrol S8
Bridge V1 or the upstream S4 MK3 app.

Releases up to `0.2.1-beta.1` were published by
[jtoronto/S4MK3-HID-MIDI-BRIDGE](https://github.com/jtoronto/S4MK3-HID-MIDI-BRIDGE);
their detailed notes stay in `docs/release-*.md`.

## [Unreleased]

## [0.10.0] - 2027-01-01

### Added

- DJ Rig Audience offers Fixed, Dominant, Split and Follow Faders layouts for
  Now Playing. Older shows keep Fixed. Follow Faders changes placement and size as the
  channel fader moves. The crossfader still affects mix weight, not placement in that layout.
  [#357](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/357).
- Artwork, title and artist have separate Now Playing settings. The title and
  artist still require sharing to be enabled.
  [#348](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/348).
- Either S8 panel can open a private **Audience** page with output status, arming,
  Blackout and layer controls. It replaces **NEXT UP** in the default page cycle.
  An explicit queue assignment still opens **NEXT UP**; local **UP NEXT** is unchanged.
  [#356](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/356).
  Both Audience pages were checked on the S8 in
  [local build 207](docs/s8/audience-207-validation.md).
- DJ Rig Audience can combine Visual, Countdown and Now Playing. The Mac and both
  S8 panels share independent switches and show which layers are actually visible.
  Countdown has its own space; the celebration takes priority over deck cards
  without stopping Visual. All off stays armed in black. Blackout cuts all layers,
  and enabling a layer never grants text sharing or changes audio routing.
  [#358](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/358).
  [Local build 207](docs/s8/audience-207-validation.md) covered S8 layer changes,
  Blackout and Resume, plus a private Apple TV rehearsal with Built-in Visual.
  MacBook and venue checks are still pending.
- DJ Rig Audience Now Playing shows embedded cover art from the resolved local
  recording on each confirmed on-air deck. With djay’s Default curve, covers
  and shared text fade with the channel faders and crossfader assignments.
  Moving a fader no longer blanks the whole preview between frames.
  Checked A/B fades and cuts on the S8 with the Mac preview.
  [#347](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/347).
  Changing tracks no longer needs a stem adjustment.
  Shared text can show without a cover. When djay omits a repeated artist,
  DJ Rig checks the new track against the library. Stale or ambiguous deck data
  cannot keep a track's cover or text on screen.
  [#340](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/340).
  Both tracks showed metadata on a private M1 receiver after restoring djay’s
  crossfader. [#346](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/346).
  Venue checks are pending.
- DJ Rig Audience can send djay’s S8 master pair to an AirPlay display during
  private rehearsals. The send starts off and leaves wired monitoring in place.
  Checked with an S8 and a MacBook receiver, not an Apple TV or venue system.
  [#337](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/337).
- DJ Rig Audience shows how to connect an Apple TV or AirPlay display, with an
  **Open Displays** shortcut. **Preview on Mac** stays private; connection and
  arming stay manual. Audience warns when the Mac’s default audio output changes
  and shows djay’s saved routes without moving audio.
  [#333](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/333).
  Not yet on the S8; venue receiver checks are pending.

### Changed

- DJ Rig Audience keeps Now Playing cards in the lower third, with the same room
  whether the smaller countdown box is visible or not. Both use matching translucent
  backings. [#366](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/366). Not yet on the S8.
- DJ Rig Audience targets up to 60 Syphon samples per second without the generated-art
  clock. Bounded local run logs track samples, image updates and normal shutdowns.
  [#352](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/352).
  Apple TV checks are pending. Not yet on the S8.

### Fixed

- Now Playing can show embedded covers for local tracks imported after DJ Rig
  starts. No restart, deck reload or text sharing is required.
  [#362](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/362). Not yet on the S8.
- DJ Rig Audience explains why **Arm display** is blocked and refreshes the display
  choices after stop or display loss. Reconnect in macOS, select an eligible extended
  display and arm it explicitly in black. A quiet Visual feed is not a display loss.
  [#354](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/354). Not yet on the S8.
- After DJ Rig relaunches with djay still open, fresh deck reports restore the private
  readouts without reloading tracks. Missing or stale reports stay unverified;
  Browse navigation does not change protected-load checks.
  [#355](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/355). Not yet on the S8.
- A ready startup title refresh waits for Controller Editor to close and for djay
  or DJ Rig to come to the front, then checks that playback is still stopped.
  [#344](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/344). Not yet on the S8.
- Starting the S8 with Default or Evan leaves djay's crossfader assignments,
  including custom routes, unchanged. After the first buttons report, moving
  an assign switch updates only its own channel.
  [#346](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/346). Not yet on the S8.

## [0.9.2] - 2026-12-30

### Fixed

- DJ Rig puts off-air Browse recovery steps in larger, contrasting text below the
  reason a load was blocked. When deck data returns, the panel and Mac mirror
  distinguish an unknown deck from a past refusal. DJ Rig never retries the load.
  [#324](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/324) and
  [#325](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/325). Not yet on the S8
  ([remaining checks](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/328)).

## [0.9.1] - 2026-12-30

The [0.9.1 S8 checks](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/323)
covered protected loads on A–D, refusal safety, title refresh and shutdown.
After Stop, reopen Controller Editor to restore the template and lights.
These checks do not cover a full set or the new 0.9.2 display.

### Changed

- DJ Rig Coach explains why no phrase prediction is available, for example
  **Play both decks**, **BPM gap > 0.5%**, or **No fresh prediction**.
  Matching reported Coach BPM doesn't guarantee a prediction. Audibility is separate.
  Checked on the S8 ([#317](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/317)).

### Fixed

- Audience output no longer flashes black between countdown seconds
  ([#318](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/318)).

## [0.9.0] - 2026-12-29

The [S8 checks](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/317) for these
changes span builds 181, 183 and 184. The 0.9.0 download is build 181.

### Added

- DJ Rig opens on a two-deck monitor with decorative record sleeves. Switch to the
  S8 panel mirrors or use a compact window beside djay. Setup, Assignments, Shows,
  djay Mapping, Layout Studio and Audience open in the right pane from the sidebar
  or compact **More** menu. Compact mode also has a direct **Audience** button.
  DJ Rig asks before discarding unsaved edits when switching views
  ([#315](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/315)).

- DJ Rig's Coach shows whether the focused deck's next section is predicted to
  land on a downbeat of the reference deck. The chip says **PHRASE LOCKED** or
  shows a signed offset in beats ([#146](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/146)).
  The bundled djaykit keeps deck tempo across a djay OSC restart, which phrase lock needs.

### Fixed

- DJ Rig shows the last known title from djaykit when a deck goes stale, even if
  DJ Rig didn't see the track load. The title stays unverified and can't authorize a
  Browse load ([#309](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/309)).

## [0.8.2] - 2026-12-17

Hardware notes from here back describe the original releases. For the later
checks of inferred playback, title refresh and Browse refusals, see
[0.9.1](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/323).

### Changed

- The [DJ Rig 0.8.0 S8 batch](docs/s8/captures/batch-270/README-tier3.md) ran on build 163.
  Acceptance remains open: some cards lack answers or prerequisites, and NI control
  returned on the panels only after opening Controller Editor. Deck A lost telemetry
  ([#288](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/288)) and one Start needed
  two clicks ([#289](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/289)).

### Fixed

- Browse loads no longer refuse a deck that has played with "play state not observed".
  djay reports play only on load, so DJ Rig now trusts djaykit's inferred play state and
  still refuses if that deck changes during the load
  ([#301](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/301)). Not yet on the S8.
- The S8 panels draw as soon as the bridge is up after Start. In 0.8.1 they stayed black
  until the first button press
  ([#299](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/299)). Not yet on the S8.
- Refresh titles works again on a cold start with paused decks. It now presses Stop and
  Start for djay's OSC sender instead of the Enable OSC switch, so djay sends every title
  again without a reload. When something blocks it, such as Controller Editor being open,
  DJ Rig names the cause instead of "the rig or deck state changed". A paused deck that
  loses its data shows its last known title, marked unverified
  ([#288](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/288)). Not yet on the S8.
- When Start S8 is refused, for example because Controller Editor is still open, DJ Rig
  now says "Start S8 did not start the bridge" with the reason, and the bridge status reads
  "Not started" ([#289](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/289)). Not yet
  on the S8.
- A refused Browse load now names the deck and the one thing to fix, for example "Deck C
  already has a track. Eject it in djay or pin another deck." With djay's library
  expanded, it says so instead of "target hidden". Every refusal is logged
  ([#300](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/300)). Not yet on the S8.

## [0.8.1] - 2026-12-17

### Fixed

- In DJ Rig, confirm **Promote** or **Restore** once to save one revision. An older
  staged preview cannot replace a restored show. If you have saved revisions, you
  must restage pre-upgrade edits by importing or composing the show again
  ([#280](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/280)). Not yet on the S8.
- With all decks paused, DJ Rig no longer refuses an unchanged Browse row as
  “list or target changed”. A changed list or target still blocks the load
  ([#282](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/282)). Not yet on the S8.
- DJ Rig [Browse](docs/s8/user-guide.md#browsing) now names the other deck blocking
  a load and explains when djay has not reported play or pause. Not yet on the S8.

## [0.8.0] - 2026-12-16

### Added

- DJ Rig [Browse](docs/s8/user-guide.md#browsing) shows readable library files by
  folder and combines Favorites playlists. Both are browse only. Unavailable sources
  and unsupported live catalogs explain why
  ([#217](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/217)). Not yet on the S8.
- `mise run s8:djay-steps` loads a test track on deck 2, saves a cue and pairs
  djay window captures with S8Preview pictures across layout changes. Not yet on the S8
- DJ Rig's [Audience output](docs/s8/user-guide.md#audience-output) can show a Metal
  sky or a chosen Syphon feed. Both are optional. Built-in graphics take over if the
  feed stalls or the renderer fails
  ([#223](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/223)). Not yet on the S8.
- [DJ Rig shows](docs/s8/app.md#dj-rig-v2) can share deck, footer and theme
  modules across workspaces. Preview and switch them on for either panel
  ([#222](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/222)). Not yet on the S8.
- DJ Rig opens versioned [private practice](docs/s8/rig-replay.md#private-practice)
  files: drill, challenge, post-mix and set-plan cards on a DECK panel, never on the
  audience feed. With S8 forwarding stopped, **Replay on Mac** previews 1× or 4× and
  returns to live without sending anything
  ([#168](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/168)). Not yet on the S8.
- The [attended LED probe](docs/s8/led-probe-plan-2026-12.md) previews exact mixer,
  MIC 2 and touchstrip reports offline. No DJ Rig output changes. Not yet on the S8.

### Changed

- DJ Rig builders can use [one djaykit checkout](docs/s8/app.md#build-transfer-and-open-dj-rig)
  for the bundled OSC receiver and the separate offline Next Up and waveform exports
  ([#220](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/220)). Not yet on the S8.
- DJ Rig checks the selected djay row and sends one Browse load with the default
  r9 mapping instead of dragging a file. If deck state is unknown after a restart,
  the panel names the decks and explains how to recover. Not yet on the S8

### Fixed

- After receiver loss, DJ Rig waits for djay or DJ Rig to come to the front
  and checks all four decks again before refreshing titles
  ([#271](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/271)). Not yet on the S8.
- DJ Rig keeps the same MIDI IDs across starts on macOS. It waits for
  [S8 input](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/71)
  before reporting the bridge running. It shows HID read errors and explains how to
  [check and recover the djay mapping](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/251)
  after a relaunch. Not yet on the S8.
- With its own S8 bridge running, unlocked DJ Rig can request fresh titles after
  receiver loss or a new load with a missing title. All four decks must be stopped
  or empty ([#218](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/218),
  [#254](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/254)). Not yet on the S8.
- [Coach replay](docs/s8/rig-replay.md) now shows live keys and the tempo difference
  for both deck directions ([#253](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/253)).
  Not yet on the S8

## [0.7.0] - 2026-12-16

### Added

- The [djay Pro 6.0.2 MIDI action audit](docs/s8/djay-action-keys-6.0.2.md) shows
  which TrackSense actions appear in MIDI Learn and leaves the gig mapping unchanged
  ([#144](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/144)). Not yet on the S8.
- Kontrol S8 Bridge, DJ Rig and the kit now install [Evan r5](docs/s8/mapping-evan.md#capture).
  CAPTURE sets the downbeat on A as well as B and leaves C and D alone.
  [All four S8 checks passed](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/147#issuecomment-7756934366).
  Before installing r5, you can move r4 to a backup folder for rollback.
- [Coach](docs/s8/user-guide.md#coach-and-waveforms) shows the known section length
  and a 16-bar strip. Missing or stale deck data shows **No deck-state** instead of
  old phrase information ([#146](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/146)).
  Not yet on the S8.
- A panel's [Browse knob](docs/s8/user-guide.md#browsing) can load the
  highlighted local recording onto an empty, visible deck. Use Four Decks for C
  and D. DJ Rig checks which file landed and that the deck stayed paused. A
  refusal names the deck and keeps the highlight. Not yet on the S8.
- Mark a djay playlist as an [announcement crate](docs/s8/exact-load-validation.md#stage-an-announcement)
  to stage a local clip on empty C or D. Cue and play stay manual. Not yet on the S8.
- In DJ Rig, MIC 2 asks djaykit to tag the current mix without sending MIDI to
  djay or changing CAPTURE. DJ Rig logs the receiver's confirmation; the MIC 2
  light is not driven. Not yet on the S8.

### Fixed

- Protected Browse loads accept the [per-app grant](docs/s8/user-guide.md#browsing)
  for djay on macOS 27.3. Screen recording is still required
  ([#248](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/248)); not yet on the S8.
- Next Up keeps the same fresh A/B song when only a staged announcement plays
  on C or D ([#165](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/165)). Not yet on the S8.
- DJ Rig clears old titles when its bundled receiver exits and can recover loaded
  titles once it verifies all four decks are stopped. It leaves playback and
  other receivers alone. Not yet on the S8.

### Changed

- [Next Up](docs/s8/user-guide.md) brings the source forward to distinguish
  matching titles, and keeps known reasons compact beside loaded and played
  badges. It still cannot load tracks. Not yet on the S8.

## [0.6.0] - 2026-12-15

### Added

- DJ Rig can try to recover missing titles at startup with permission. It leaves
  the sender alone during playback or when a safe refresh cannot be established.
  The bundled receiver can restart after a drop without restoring old deck data.
  See [live deck data](docs/s8/app.md#connect-live-deck-data). Not yet on the S8.
- [Coach](docs/s8/user-guide.md#coach-and-waveforms) separates the deck sharing a
  panel from the chosen mix pair. Next Up can show ranked suggestions from djaykit.
  Verified C/D waveforms can scroll across adjacent pieces of analysis. Not yet on
  the S8.
- DJ Rig keeps separate browsing positions and shows why an independent Browse
  press cannot load. Reconnecting a controller no longer needs another device
  change after a failed connection. An assigned MIDI knob can send zero without
  releasing a held button. Not yet on the S8.

## [0.5.0] - 2026-12-15

### Added

- DJ Rig releases get their own version tags and release notes. Maintainers can
  [upload the macOS zip](docs/s8/releasing.md#upload-the-macos-zip) from a
  checked-out release tag ([#214](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/214)).

- DJ Rig shows [saved cue flags](docs/s8/user-guide.md#coach-and-waveforms) on Deck
  and waveform views. The bundled service matches accented titles and artists.
  Small differences in track length no longer hide cues. An outline means no known
  colour. Zoom needs verified analysis and follows the turn of an assigned screen knob
  ([#101](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/101),
  [#162](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/162)). Not yet on the S8.
- DJ Rig keeps held buttons with their original actions across page and deck changes.
  Learn distinguishes Launchpad and DAW inputs. Reconnecting one needs fresh input
  and leaves the other controller's holds alone
  ([#186](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/186),
  [#179](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/179)). Not yet on the S8.
- DJ Rig [Layout Studio](docs/s8/user-guide.md#layouts-edit-preview-and-share) now
  saves layouts and themes for reuse. Try a different footer or Deck view on each
  side, preview a draft, or let playback switch a panel between Deck and Coach.
  C and D can show a waveform when the recording matches the analysis, or progress
  when only timing is known. Cancel a search to return to the same list and row
  without losing a request. Browse still cannot load tracks
  ([#177](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/177),
  [#162](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/162),
  [#163](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/163)). Not yet on the S8.
- DJ Rig [Setup](docs/s8/app.md#dj-rig-controls-shows-and-lock-176) can combine
  saved rig, venue, profile and workspace settings. Review assignments and conflicts
  before promotion. Bind a screen knob to the current page, keep delayed actions
  on their original side and cancel a lost device's actions without cutting off
  another controller's held note. Performance Lock protects setup during recovery
  ([#176](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/176)). Not yet on the S8.
- DJ Rig **Recover track titles** shows when each deck gets fresh data after you
  restart OSC in djay. It warns about playback on either hidden deck too
  ([#205](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/205)). Mac window only.
- DJ Rig audience output
  ([#178](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/178),
  [#181](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/181)): a private sheet and a
  separate black audience window with Blackout, Now Playing, Countdown and Visual
  scenes. The countdown follows venue wall time and a measured display delay to local
  midnight on 1 January 2027, with one celebration and a safe fallback. Output needs an
  explicit separate display, never a mirror or the primary, blanks on display loss and
  does not reconnect. Now Playing shows only an opted-in, fresh, confirmed track. A
  one-receiver [rehearsal plan](docs/s8/audience-rehearsal.md)
  ([#187](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/187)) is unrun. Source build
  only, not yet on the S8, no AirPlay discovery or Syphon input; V1 is unchanged.
- DJ Rig controls, show files and Performance Lock
  ([#176](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/176)): a Setup sheet with
  preflight evidence for the chosen MIDI inputs, Learn and assignments with scoped
  resolution, macros, a virtual MIDI source `DJ Rig Controls`, `djrig-show/1` JSON show
  files with staged preview, promotion and 50 revisions, and a Performance Lock that
  pauses setup changes. Not yet on the S8; no hardware result is recorded. V1 is unchanged.
- DJ Rig panels have seven pages (Coach, Deck, Browse, Up Next, Requests, Parking, Next
  Up), per-panel deck and page pins, temporary overlays, an independent local browser
  with an optional linked djay source, and a layout composer that imports and exports
  validated `rig-layout/1` files. Not yet on the S8; V1 is unchanged
  ([guide](docs/s8/user-guide.md#dj-rig-panels-pages-and-browsing),
  [DESIGN.md](docs/s8/DESIGN.md),
  [#177](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/177),
  [#184](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/184),
  [#185](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/185),
  [#186](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/186)).
- DJ Rig Coach compares Camelot key tags directionally when both decks supply them.
  The live V2 feed still lacks the data for key, BPM, audibility and phrase comparisons.
  Not yet on the S8 ([Coach](docs/s8/user-guide.md#coach), #146).
- `DJ Rig.app` 0.1.0, a separate Apple Silicon preview alongside `Kontrol S8 Bridge`
  (V1). `mise run rig:app` builds a transferable app and zip. The window shows live
  deck pairs or an opt-in, laptop-only offline example. Starting MIDI, LEDs and both
  S8 panels requires confirmation. **Start S8** recognizes the App Store version of
  djay and reports missing setup before asking to take control.
  No published download; not a performance build and
  not yet on the S8 ([DJ Rig guide](docs/s8/app.md#dj-rig-v2),
  [#175](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/175)).

- DJ Rig **Session details** shows source age, generation and transport evidence for
  all four decks; gaps are sampling gaps, not display latency. After OSC is
  restored, wait for fresh metadata and never reload a playing deck. V1 rollback is
  unchanged. Build 123 on a second Mac passed a normal Stop, both PLAY LEDs and
  panels, and a Force Quit; it was not clean and toolchain-free, and is not blanket
  parity ([#174](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/174),
  [#175](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/175),
  [#183](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/183)).
- `mise run s8:screen-batch` and `mise run s8:djay-compare` run `docs/s8/screen-batch.sh`
  and `docs/s8/djay-compare.sh` with their arguments. `plan deck:101:11 panel:90:13`
  prints a plan without hardware; `s8:djay-compare` with no arguments is software-only
  ([#108](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/108)).
- DJ Rig keeps the new track's title and time on both deck views when djaykit
  estimates play or pause. The transport label says **(EST.)** in that case.
  Accented titles such as **É o Bonde** display correctly when djay sends a
  single escaped Latin-1 byte. The window explains how to turn the panels on
  ([#183](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/183), not yet on the S8).
- DJ Rig uses one local djaykit feed for the window and panels, without an
  Accessibility deck fallback. Each deck shows only current data; manual MIDI and
  djay's feedback LEDs still work without the feed. DJ Rig starts bundled djaykit or
  uses a compatible service already running. `mise run rig:install` installs the
  current build in `~/Applications`. The app menu and window show its version and build
  ([live deck setup](docs/s8/app.md#connect-live-deck-data),
  [#183](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/183)).

- `S8Preview --live-waveform` shows live C/D timing from a local `/v2` feed
  and scrolls verified waveform exports. Open the laptop preview window or
  save the latest two panel images without connecting to the S8
  ([preview guide](macos/S8Views/README.md#live-deck-waveform), #162).

- The Evan mapping export added **Set Downbeat** on deck A's CAPTURE button for testing.
  This release shipped Evan r4 and Default r9
  ([CAPTURE](docs/s8/mapping-evan.md#capture), #147).

- `S8Preview --waveform` replays recorded deck timing and previews verified local
  waveforms at panel size. It saves frame files and matching images without
  connecting to djay or the S8. Missing analysis falls back to known timing
  ([preview guide](macos/S8Views/README.md#offline-deck-waveform), #162).

- `--log-deck-polls` separates Accessibility and library lookup time, shows when a lookup
  ran, and reports the deck's play state
  ([#96](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/96)).

- `Kontrol S8 Bridge.app`, a menu-bar app for the S8 that `mise run s8:app` builds and
  signs. It checks the setup, installs both mappings without overwriting, stops
  NIHardwareAgent, runs `S8Host` with the bridge, deck LEDs and panels, and restarts the
  agent on Stop, Quit or the next launch after a crash. A separate bundle from the S4 MK3
  app ([app.md](docs/s8/app.md), [user guide](docs/s8/user-guide.md),
  [#16](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/16)). Used for a set on
  the DJ MacBook, transferred as the zip; the user reported that it worked.

- The S8 deck-data and panel-views checks accept row subsets and offer a
  hardware-free `plan` mode. Answers record UTC time, stream elapsed time,
  djay's layout, and whether its window is on the visible Space. Two-row
  recovery check: not yet on the S8
  ([#108](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/108)).

- An opt-in Kontrol S8 layout follows Evan's controls. Select `--s8-layout evan` when
  generating the mapping or running the bridge, or choose Evan in the kit. The default
  mapping is unchanged. After the S8 runs, Shift + FREEZE toggles Hotcues and Slicer, FX
  buttons and dials 1-3 work on single slots, the FX 4 button turns the lit FX slots off or
  all three on, the FX 4 dial sets dry/wet, and stem ON 1 / 2 change key. Checked on the S8
  on 2026-11-20
  ([mapping-evan.md](docs/s8/mapping-evan.md),
  [evan-layout-validation.md](docs/s8/evan-layout-validation.md),
  [#65](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/65)).

- S8 mixer CUE LEDs follow djay's headphone cue state with `--s8-leds` and
  mapping r9: the bridge sets the S8's CUE latch through feature report
  `0xF4 0x26` ([cue-led-check.md](docs/s8/cue-led-check.md), #134). Checked on
  the S8 on 2026-11-20.

- `mise run s8:kit` builds the S8 kit: the release bridge, `S8Host`, a
  launcher, the checked mapping and a README in one folder and zip, for an
  Apple Silicon Mac without the repository
  ([kit.md](docs/s8/kit.md), #131). The launcher stops NIHardwareAgent, runs
  MIDI, deck LEDs and both panels, and restores the agent on Ctrl-C.
  `S8Host` gains `--leds` and `--check`. Deck LEDs and panels in one run, and
  the kit on a second Mac: not yet on the S8.
- `--s8-leds` (Kontrol S8 only, with `--midi full`) lets the S8 deck buttons,
  pads and touchstrips show Djay state: PLAY, CUE, SYNC, FLUX, the loop ring,
  the FX and stem buttons, hot cue pads in the cue point's colour, sampler
  pad colours, track progress as a blue bar on the touchstrip and the finger
  as an orange dot under it. The generated mapping now carries the feedback
  addresses, the pad colours and the progress type, so install mapping
  revision r8 or later
  ([mapping.md](docs/s8/mapping.md#led-feedback), #22, #23). Checked on the
  S8 in two runs; open: which mode button is full in some pad modes, and LEDs
  that stay dim after the stop (#125).
- Architecture overview in the README: the two controllers, the one Rust
  bridge binary with its two device profiles, the Swift S8 tools and djay Pro
  in one diagram, with links to the repositories the bridge builds on (#122).
  Its source is `docs/s8/images/architecture.html`.
- `S8Host --screens` shows djay Pro's sidebar on both Kontrol S8 panels and
  keeps it current: the list of the open tab on the left, the selected
  track on the right, or one deck with `--deck N`
  ([panel-views.md](docs/s8/panel-views.md), #27). Stopping it leaves the
  panels black. Sidebar readings, deck readings and writes to the bridge
  run on separate queues, so a slow one does not delay the deck page, and
  `--log-deck-polls` logs the time between deck readings (#89). Checked
  once on the S8
  ([panel-views-validation.md](docs/s8/panel-views-validation.md)).
  During a fast encoder turn the left panel now shows intermediate rows
  and settles on djay's final selection. Not yet on the S8
  ([#90](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/90)).
- `mise run s8:panel-views-images` makes the expected pictures of those
  views from recorded snapshots, and `mise run s8:panel-views` runs the
  attended check on the S8 (#27); the check sends screen frames to the S8.
- `mise run s8:deck-data` runs the attended check of the live djay deck
  data on the S8 panels: content against djay, jumps, tempo, track and
  layout changes ([deck-data-validation.md](docs/s8/deck-data-validation.md),
  #45); the check sends screen frames to the S8. Run once on the S8: the
  pages matched djay; a cue point set after the track was loaded got no
  flag, and in djay's One Deck view the page of deck 1 said "No track".
- `--app-events` (Kontrol S8 only) prints the display buttons 2, 3 and 5-8
  and the screen encoders as `S8_CONTROL` lines on stdout. The `S8Host`
  macOS tool runs the bridge and uses them to switch djay Pro's sidebar tabs
  and Info > Related and to move the selection through Accessibility
  ([display-buttons.md](docs/s8/display-buttons.md), #51). Checked once on
  the S8
  ([record](docs/s8/display-buttons-validation.md)).
- `mise run s8:display-buttons` runs the attended check of the display
  buttons and screen encoders on the S8 (#51); it sends nothing to the S8.
- `S8Preview --stream left=N,right=M` writes the live djay deck pages as
  screen records for the bridge's `--s8-screens-stdin`, and
  `mise run s8:deck-page` runs the attended check of those pages on the S8
  panels ([plan and record](docs/s8/deck-pages.md), #85). Run on the S8 for
  decks 1 and 2 and, in Four Decks, for decks 3 and 4.
- Kontrol S8 project notes in `docs/s8/`: status, hardware evidence, S4 MK3
  coupling audit and the upstream contribution workflow.
- Pinned mise tooling with named tasks for the existing Rust, Swift and
  packaging checks. Rust is pinned in `mise.toml` instead of
  `rust-toolchain.toml`.
- hk hooks running formatting, Clippy, plist and shell checks, plus
  conventional-commit messages. Commits apply and stage the formatters'
  fixes; mdsmith findings no fixer can repair go to the `repo-mdsmith-fixer`
  omp agent. A commit that touches a Markdown file lints every Markdown file
  the fork owns, and so does a push. Fork-owned means not in `upstream/main`:
  the hooks skip the files listed in `docs/s8/upstream-files.txt`
  (`mise run upstream:files` rewrites it), so new files are covered wherever
  they are created. Swift and shell files do not use the list yet.
- SwiftLint with a baseline for existing upstream code, and SwiftFormat for
  Swift files added by the fork.
- Communiqué release-note and changelog tasks for this fork, with the LLM
  Gateway token supplied through fnox and 1Password.
- Deck page for the Kontrol S8 screens: `DjayDecks` reads deck state from
  djay through Accessibility and the analysis cache, and `S8Preview --deck N`
  renders it. Nothing is sent to the S8 yet.
- `--device s4mk3|s8` chooses the controller; without it the bridge uses the
  one kind of supported controller that is connected. `--list` also reports a
  connected Kontrol S8.
- `--device s8 --raw` reads the Kontrol S8 read-only and logs every verified
  control: buttons, pads, touch caps, step encoders, faders, knobs,
  touchstrips, crossfader assign switches and the eight screen encoders
  (#12). The S8 descriptor corrections from the #10 capture live in
  `src/device/s8.rs`; the bridge never writes to the S8, and `--midi` is
  refused for it until a mapping catalog exists. `tests/s8_input.rs` replays
  the captured reports through the decoder. `mise run s8:raw [seconds]` runs
  the decode.
- `--generate-mapping <path> --device s8` writes the default Djay mapping for
  the Kontrol S8 (`Kontrol S8 Bridge.djayMidiMapping`, endpoint
  `Kontrol S8 MIDI Full`) from the new S8 catalog in `src/s8/catalog.rs`
  (#14). Pads: HOTCUE sets and jumps to hot cues, Shift + HOTCUE plays bounce
  loops, FREEZE opens the Slicer and REMIX plays the sampler; each of these
  also switches Djay's pad view. LOOP shows or hides Djay's Looper. FX
  buttons and dials 1-3 are Djay's three effect slots, button 4 toggles FX
  and dial 4 is dry/wet for all slots. BACK switches the library table, FX
  SELECT expands the library and QUANTIZE toggles quantize. SNAP and MIC 2
  send notes with no Djay action, so they can be assigned in Djay.
  `docs/s8/mapping.md` lists every address.
- `--device s8 --midi full` publishes the virtual MIDI source
  `Kontrol S8 MIDI Full` and translates Kontrol S8 input to the default
  mapping (#15): deck and Shift layers, DECK switching, pad modes, FX unit
  targets, FILTER ON, crossfader assign and the touchstrips. It writes
  nothing to the S8 and has no LED or screen feedback. Five attended checks
  on 2026-11-10 covered the layout; CAPTURE and the booth output remain
  open. `docs/s8/translator-validation.md` holds the
  checks and their results, and `mise run s8:midi` runs one: it stops
  NIHardwareAgent, runs the bridge until Ctrl-C and restores the agent. The
  first control moved after start only synchronises positions.
- The touchstrip encoding is settled (#13): an absolute 7-bit position that
  Djay turns into scratch motion, or seek with Shift, and a note while
  touched. A capture of NIHardwareAgent's MIDI next to the raw strip
  position shows the agent sends the same value for the Controller Editor
  template. The user reports that a small back-and-forth motion scratches as
  it does with that setup. The capture is in
  `docs/s8/captures/2026-11-10-agent-strip-midi/`.
- The S8 CUE VOL, CUE MIX, BOOTH and MAIN knobs are decoded and mapped to
  Djay's monitor volume, cue/mix, booth volume and main volume (mixer channel
  CCs 25, 27, 28 and 29). Their report fields come from raw captures kept in
  `docs/s8/captures/2026-11-10-centre-knobs/` and
  `docs/s8/captures/2026-11-10-main-knob/`. CUE VOL, CUE MIX and MAIN are
  reported working in Djay; the booth output is not checked.
- `mise run s8:midi` writes its bridge log to
  `docs/s8/captures/translator-<UTC time>/` instead of `target/`.
- `docs/s8/mappings/Kontrol S8 Bridge r6 2026-11-10.djayMidiMapping` is a
  frozen copy of the S8 mapping that was checked in Djay on 2026-11-10, with
  install steps beside it. The README now says what works with the S8 from
  source and what is missing.
- The Encdr dependency now points at `gootecks/Encdr` branch
  `pin/5d7a689-deviceid-default`: the previous pin `5d7a689` plus upstream
  `675c70c` (`Default` for `DeviceId`), which the S8 corrections need.
- Device profiles (`src/device.rs`) hold each controller's USB identity, input
  report sizes, descriptor corrections, MIDI endpoint and mapping file name.
- `examples/s8-passive-recorder.rs` records S8 HID input and every S8 MIDI
  endpoint to JSONL, following endpoints that appear or vanish, and sends
  nothing to the S8.
- `examples/s8-input-diff` diffs S8 HID input reports per field with names from
  kontrol-s8-protocol and Encdr, step markers and a JSONL log, read-only on
  interface 5; `docs/s8/capture-checklist.md` lists every control for the
  agent-stopped capture (#10). `mise run s8:input-capture` walks that
  checklist at the S8: it stops NIHardwareAgent, stamps each row's label into
  the log and restores the agent.
- 2026-11-09: attended S8 input capture completed (#10). All 191 checklist
  rows were recorded with NIHardwareAgent stopped; the raw logs in
  `target/s8-captures/` were later lost with the build cache, a recovered
  copy of the reports is committed in `docs/s8/captures/`, and the
  per-control results are in
  `docs/s8/input-capture.md`. Touch caps sit in report 1 as
  kontrol-s8-protocol lists them, not where Encdr places them; the
  touchstrips report position only, with no touch bit; channel faders and EQ
  LOW on C and D are 12-bit; the screen encoders wrap at 1000 and have no
  detents; crossfader assign is a three-position switch on two bits, and
  Encdr has channels B and D swapped. A re-check the same day measured the
  screen encoders at 1000 counts per turn and confirmed the crossfader
  assign positions against the panel. Still unverified: the right deck
  fader 1 touch bit.
- `docs/s8/driverkit-evaluation.md` evaluates DriverKit, USBDriverKit,
  HIDDriverKit, AudioDriverKit and MIDIDriverKit for native S8 support, with
  entitlement costs and polish steps that need no driver extension (#55).
- S8 screen phase 0 (#32): `mise run s8:agent-stop` stops NIHardwareAgent,
  asks for presses at the S8 and restores the agent. Result in
  `docs/s8/agent-stop-validation.md`: S8 MIDI needs the agent, so driving
  the screens directly means the bridge must handle every S8 control.
- S8 screen phase 1 (#33): `examples/s8-screen-claim.rs` claims S8 interface
  6 for 5 seconds with no transfers; `mise run s8:screen-claim` runs it
  during an attended agent stop. Result in
  `docs/s8/screen-claim-validation.md`: the claim succeeds and disturbs
  nothing.
- S8 screen phases 2–4 (#34, #35): `examples/s8-screen-frame.rs` sends one
  frame to one S8 panel (`black`, `f800` or a full-panel `pattern`);
  `mise run s8:screen-frame first|pattern rgb` runs it during an attended
  agent stop. Result in `docs/s8/screen-frame-validation.md`: both panels
  display frames from the bridge's process, pixels are RGB565 and full
  uncompressed frames work, so no init report is needed.
- S8 screen phase 5 plan (#43): `examples/s8-screen-frame/` gains `stream`,
  `burst` and `partial` modes on the shared frame encoder, and
  `mise run s8:screen-stream` runs the attended steps. The plan is in
  `docs/s8/screens.md`. The frame runner now writes its logs to
  `docs/s8/captures/`.
- S8 screen phase 5 pictures (#43): `examples/s8-screen-frame/` gains `--png`,
  a dry run that decodes the frames it would send into PNGs;
  `mise run s8:phase5-images` regenerates or checks the expected pictures in
  `docs/s8/images/phase5/`.
- S8 screen phase 5 result (#43), in `docs/s8/screen-stream-validation.md`:
  the S8 takes about 60 full frames per second in total, so 60 on one panel
  or 30 on each of two; 30 per panel on both held for 60 s without a transfer
  error. Partial updates work with the SKIP command and with a sub-rectangle
  header. A tool killed mid-stream left the S8's startup screens on the
  panels, and the next frame displayed correctly.
- `--s8-screens-stdin` (Kontrol S8 only, needs `--midi`): the bridge reads
  RGB565 frame records for each panel from stdin, sends them to the S8
  screens with a latest-wins slot per panel and a 30 frames per
  second cap, and prints `S8_SCREEN_STATUS` lines. The channel is specified
  in `docs/s8/screen-transport.md`. Checked on the S8 in an attended run
  ([record](docs/s8/screen-transport-validation.md)), including a stop with
  Ctrl-C while it streams after the fix below (#44).
- `examples/s8-screen-feed.rs` writes `S8FR` records of the phase 5 test
  pattern to stdout (`--dry-run` touches nothing), and `mise run
  s8:screen-transport [first-step]` runs the attended check of the screen
  channel against the S8. The plan with expected pictures is in
  `docs/s8/screen-transport.md`.

### Changed

- In DJ Rig, the small encoders below the screens now scroll lists at 20 rows per turn.
  Linked Browse follows selection changes in djay without waiting for the next periodic
  check, including when djay owns the large Browse knob
  ([#155](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/155),
  [#90](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/90)). Not yet on the S8.

- Pressing the DJ Rig Browse knob now returns that panel from unpinned Browse to Deck.
  An expansion or overlay closes first. The left return passed on the S8
  ([#202](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/202)).

- DJ Rig always listens for the six usable buttons on each panel. Configure them in
  **Assignments** and keep both Browse knobs in djay, or route just one to DJ Rig.
  On upgrade, both knobs start in djay, where a press can load a track. **Bridge preset**
  replaces **S8 layout**. **djay Mapping** shows installed S8 files and lets you change
  actions with djay closed and the bridge stopped. Both split routes passed on the S8
  ([#202](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/202),
  [#203](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/203)).

- README and `AGENTS.md` describe the fork, its project board and S8 hardware
  boundaries.
- Clippy passes on Rust 1.99.1. Four findings are fixed in code; the new
  `assert_is_empty` style lint is allowed crate-wide, because its suggested
  rewrite (`assert_eq!(value, [] as [T; 0])`) is less readable than
  `assert!(value.is_empty())`.
- The macOS app starts the bridge with `--device s4mk3`, so a connected S8
  does not stop it from finding the S4 MK3.

### Fixed

- DJ Rig can [refresh missing titles](docs/s8/app.md#connect-live-deck-data) after
  opening with tracks already loaded. Confirm that all four decks are stopped first.
  Linked Browse recognises djay's main track list, cancelling a local search restores
  the sort and scroll position, and the live show counts controls and macros after
  combining layers. Mac window checks only, not yet on the S8
  ([#142](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/142),
  [#155](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/155),
  [#185](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/185),
  [#180](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/180)).
- DJ Rig keeps reading the djay preferences file you chose when you refresh or save
  in **djay Mapping**. This shows the saved choice, not the active MIDI mapping
  ([#203](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/203)).
- Kontrol S8 Bridge deck pages distinguish unsupported djay Pro 6 analysis from missing
  analysis. Readable legacy waveforms and beat grids still appear, with a warning if
  there's a matching file in the newer cache. The warning updates while the track
  stays loaded ([deck pages](docs/s8/deck-pages.md#analysis-file), #141).
  Not yet on the S8.
- Opening a djay library no longer crashes the Swift reader when an archived record
  has negative numbers or dates before 2001 (#145).

- DJ Rig's **Blackout** now clears the audience picture instead of leaving the countdown
  visible. **Resume scene** returns to the current countdown
  ([#178](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/178)). Not yet tested on
  a venue display.
- S8 starts now require Controller Editor to be closed before stopping NIHardwareAgent,
  and no longer force-quit the agent. DJ Rig and Kontrol S8 Bridge keep a verified copy
  of the NI configuration when present, without overwriting or automatically restoring
  it. DJ Rig, Kontrol S8 Bridge and the kit still verify the snapshot byte for byte
  before stopping NIHardwareAgent. After the stop and during recovery, they accept only
  valid changes to saved control values and deck page positions; mapping changes still
  block the handoff or leave recovery pending. See the
  [safe S8 handoff](docs/s8/user-guide.md#safe-s8-handoff)
  ([#198](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/198)).

- The S8 panels and screen encoders work with djay 6's sidebar again. djay 6.0.2 had left
  the panels on "Open the djay sidebar"; its tabs, Info sub-tabs, rows and selection are now
  read ([#143](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/143)). Checked
  against djay on this Mac; not yet on the S8.

- The deck page of a deck that djay's current view does not show says "Deck
  n is not shown in djay" instead of "No track on deck n", keeps its track
  and returns when djay shows the deck again. djay's One Deck view does not
  always show deck 1, and Two Decks hides decks 3 and 4. `S8Preview
  --stream` no longer refuses to start for a hidden deck. Covered by tests
  on labels captured from djay and seen once against djay. On the S8 the
  text was seen for decks 2, 3 and 4, and decks 3 and 4 returned in Four
  Decks; in the one try with One Deck view the deck 2 page did not return,
  cause not settled (#93).
- The deck pages read djay's decks while djay's window is in another Space.
  They said "Deck n is not shown in djay" for every deck before. Seen
  against djay in another Space; not yet on the S8 (#100).
- The deck page no longer crashes the app on a negative bar index from djay's
  analysis, and bar ticks keep their phase over gaps in the beat list (#94).
- A cue flag on the deck page takes the colour of its cue number when djay
  stores no colour for the cue: a cue set as cue 7 was drawn yellow instead
  of teal. Covered by tests on entries shaped like djay's; not yet seen
  against djay or on the S8 (#101).
- When djay does not answer an Accessibility read, the deck page shows
  "djay is not answering" instead of "Accessibility permission needed", keeps
  its track and analysis, and carries on with the next answer; one unanswered
  read waits at most 3 s (#94).
- The deck page no longer takes another track's length, cue points and
  waveform when two library entries share a title: the track length read from
  djay's time labels picks the entry, and a title-only match that cannot be
  told apart gives no entry (the deck keeps its djay labels without analysis).
  Covered by tests; not yet seen in djay (#94).
- The bridge no longer aborts when the reader of its stdout is gone, as
  happened on Ctrl-C in a pipeline during the screen transport check (exit
  status 134, no `S8_SCREEN_STATUS inactive`). Log lines to a closed stdout
  are dropped, on the S4 MK3 as well. With `--s8-screens-stdin` or
  `--app-events` the S8 bridge stops cleanly when a status or `S8_CONTROL`
  line cannot be written: exit frames, release, exit status 0. Covered by
  tests; Ctrl-C while streaming then passed on the S8 (#44).
- The deck page no longer runs the time of a paused deck ahead. djay blinks
  the play button of a paused deck, and the page took the lit half of a
  blink for playback. All decks are now read in one pass of djay's window,
  which keeps the page correct in the Four Decks layout. Checked against
  djay with two and four decks (#80).
- The deck page time no longer runs up to 1 s ahead of djay and no longer
  steps back on pause. A deck at the start of its track shows 0:00. djay
  shows whole seconds, and the page now keeps its time inside the second
  djay shows. Checked by replaying a recorded djay session and in one run
  on the S8. The time still stands until playback is confirmed and then moves
  forward once by less than 1 s (#83, #87).
- The deck page picks up cue points added, moved or deleted in djay, and an
  analysis finished after the track was loaded, without reloading the track.
  The deck is looked at again every 5 s and the library is copied only when
  its files changed, off the deck poll; a change shows within about 10 s
  of djay writing it to disk. Covered by tests, seen once against djay
  (about 5 s) and once on the S8: a new flag after about 5 s, a waveform 3
  to 4 s after djay's analysis (#92, #95).

## [0.2.1-beta.1] - 2026-10-26

Renames the 0.2.0-beta.2 build to 0.2.1-beta.1 and refreshes the Jog guide;
its notes cover everything since 0.2.0-beta.1. See
[docs/release-0.2.1-beta.1.md](docs/release-0.2.1-beta.1.md).

## [0.2.0-beta.2] - 2026-10-26

Configurable backspin continuation with motor assist, Shift + FX knob effect
browsing, lamp intensity and FX pickup warning fixes, and tuned backspin
defaults. See [docs/release-0.2.0-beta.2.md](docs/release-0.2.0-beta.2.md).

## [0.2.0-beta.1] - 2026-10-24

S4 screens, Preview/CUE/library control updates, startup channel
synchronization, FX pickup and jump-size restoration. See
[docs/release-0.2.0-beta.1.md](docs/release-0.2.0-beta.1.md).

## [0.1.1-beta.3] - 2026-10-21

See [docs/release-0.1.1-beta.3.md](docs/release-0.1.1-beta.3.md).

## [0.1.1-beta.2] - 2026-10-19

See [docs/release-0.1.1-beta.2.md](docs/release-0.1.1-beta.2.md).

## [0.1.0-beta.1] - 2026-10-06

First published beta of the S4 MK3 Bridge app.

[Unreleased]: https://github.com/gootecks/S8-DJAY-BRIDGE/compare/dj-rig-v0.10.0...main
[0.10.0]: https://github.com/gootecks/S8-DJAY-BRIDGE/releases/tag/dj-rig-v0.10.0
[0.9.2]: https://github.com/gootecks/S8-DJAY-BRIDGE/releases/tag/dj-rig-v0.9.2
[0.9.1]: https://github.com/gootecks/S8-DJAY-BRIDGE/releases/tag/dj-rig-v0.9.1
[0.9.0]: https://github.com/gootecks/S8-DJAY-BRIDGE/releases/tag/dj-rig-v0.9.0
[0.8.2]: https://github.com/gootecks/S8-DJAY-BRIDGE/releases/tag/dj-rig-v0.8.2
[0.8.1]: https://github.com/gootecks/S8-DJAY-BRIDGE/releases/tag/dj-rig-v0.8.1
[0.8.0]: https://github.com/gootecks/S8-DJAY-BRIDGE/releases/tag/dj-rig-v0.8.0
[0.7.0]: https://github.com/gootecks/S8-DJAY-BRIDGE/releases/tag/dj-rig-v0.7.0
[0.6.0]: https://github.com/gootecks/S8-DJAY-BRIDGE/releases/tag/dj-rig-v0.6.0
[0.5.0]: https://github.com/gootecks/S8-DJAY-BRIDGE/releases/tag/dj-rig-v0.5.0
[0.2.1-beta.1]: https://github.com/jtoronto/S4MK3-HID-MIDI-BRIDGE/releases/tag/v0.2.1-beta.1
[0.2.0-beta.2]: https://github.com/jtoronto/S4MK3-HID-MIDI-BRIDGE/compare/v0.2.0-beta.1...v0.2.0-beta.2
[0.2.0-beta.1]: https://github.com/jtoronto/S4MK3-HID-MIDI-BRIDGE/releases/tag/v0.2.0-beta.1
[0.1.1-beta.3]: https://github.com/jtoronto/S4MK3-HID-MIDI-BRIDGE/releases/tag/v0.1.1-beta.3
[0.1.1-beta.2]: https://github.com/jtoronto/S4MK3-HID-MIDI-BRIDGE/releases/tag/v0.1.1-beta.2
[0.1.0-beta.1]: https://github.com/jtoronto/S4MK3-HID-MIDI-BRIDGE/releases/tag/v0.1.0-beta.1
