---
summary: Build, install, and verify DJ Rig and the separate Kontrol S8 Bridge rollback app.
type: procedure
issues:
  [
    16,
    17,
    18,
    19,
    101,
    162,
    176,
    177,
    179,
    180,
    182,
    184,
    185,
    186,
    222,
    223,
    340,
    352,
    354,
    355,
    356,
    358,
    362,
  ]
---

# S8 apps: DJ Rig and Kontrol S8 Bridge

<?toc
max-level: 2
?>

- [Packaging decision](#packaging-decision)
- [Contents](#contents)
- [Build](#build)
- [Transfer and first start](#transfer-and-first-start)
- [What Start does](#what-start-does)
- [Menu](#menu)
- [Verification](#verification)
- [Limits](#limits)
- [DJ Rig (V2)](#dj-rig-v2)

<?/toc?>

[DJ Rig (V2)](#dj-rig-v2) is the current release app. The sections before it cover
`Kontrol S8 Bridge.app` (V1), the menu-bar counterpart to the [V1 kit](kit.md).
Starting either can stop NIHardwareAgent and send screen and LED reports. Both actions
need the user's go-ahead on this Mac (see [Approvals](../../AGENTS.md#approvals)).

## Packaging decision

The S8 gets its own bundle ([#18](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/18)).
The S4 MK3 app stays upstream without shared settings or a profile switch
([#17](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/17)).

V1 uses `S8Host` and the Rust bridge. The fork owns `macos/S8App/`, `macos/S8AppTests/`
and `docs/s8/app-build.sh`.

- Bundle ID: `com.gootecks.kontrol-s8-bridge`.
- App binary: `S8App`.
- Version: `0.1.0`, set in `macos/S8App/Info.plist`.

The build number counts commits. `S8BridgeCommit` gives the exact commit.

## Contents

| Path in `Contents/`           | Source                                   |
| ----------------------------- | ---------------------------------------- |
| `MacOS/S8App`                 | `macos/S8App`, the menu-bar app.         |
| `MacOS/S8Host`                | Release build of `macos/S8Host`.         |
| `MacOS/s4mk3-hid-midi-bridge` | Release build of the Rust bridge.        |
| `Resources/Mappings/`         | Checked Default r9 and Evan r5 mappings. |
| `Resources/AppIcon.icns`      | `macos/Assets/AppIcon.png`.              |

## Build

Use Apple Silicon with Xcode and the mise tools. Run `mise run s8:app` to build without
sending anything to the S8. The build writes two files:

- `dist/Kontrol S8 Bridge <commit>/Kontrol S8 Bridge.app`
- `dist/Kontrol S8 Bridge <commit>.zip`

Both builds add `-dirty` when tracked files have edits. They won't replace old files.
The Default [mapping](mappings/README.md) must match the latest frozen copy.

Select bundled [Evan r5](mapping-evan.md#capture) (`Kontrol S8 Bridge Evan r5`) in djay
for CAPTURE downbeat on A and B. If r5 is missing, approve the prompt before moving
earlier copies out of `MIDI Mappings`, or cancel to keep your setup.

### Signing

`S8_APP_SIGN_IDENTITY` names the codesign identity. Unset, the script takes the first
`Developer ID Application` identity in the keychain, then `Apple Development`, then signs
ad hoc. It prints the identity it used.

- **Apple Development**: team signing, not Developer ID or notarization. A receiving
  Mac may block first launch; see the instructions for the appropriate app below.
- **Developer ID Application**: the script adds the hardened runtime and a timestamp.
  Set `S8_APP_NOTARY_PROFILE` to a `notarytool` keychain profile to notarize the zip and
  staple the app.

A Developer ID certificate needs the account holder of the Apple Developer team. In Xcode,
open Settings > Accounts > Manage Certificates and add a Developer ID Application
certificate. Store a notary profile once:

```sh
xcrun notarytool store-credentials kontrol-s8 --apple-id <id> --team-id PHZSDK92NB
S8_APP_NOTARY_PROFILE=kontrol-s8 mise run s8:app
```

## Transfer and first start

The receiving Mac needs Apple Silicon, macOS 12+, djay Pro with PRO access,
Controller Editor and NIHardwareAgent.

1. Transfer the zip (AirDrop or drive), unzip and move the app to `/Applications`.
2. For a trusted unnotarized build, use Open Anyway in Privacy & Security or remove
   quarantine once: `xattr -dr com.apple.quarantine "/Applications/Kontrol S8 Bridge.app"`.
3. Open djay, connect the S8 and follow the [safe S8 handoff](user-guide.md#safe-s8-handoff)
   before opening V1. It appears in the menu bar, not the Dock.
4. Choose Start, grant Accessibility in System Settings, then choose Start again.
5. Restart djay if prompted after mapping install. Choose `Kontrol S8 MIDI Full` and the
   mapping named in the menu.

Rebuilding with the same signing certificate keeps the Accessibility grant; ad hoc does not.

## What Start does

1. Requires one S8, NIHardwareAgent, djay and Accessibility. Refuses another bridge or
   open Controller Editor, Traktor, Maschine or Komplete Kontrol.
2. Copies missing files into `~/Music/djay/MIDI Mappings/` without overwrites. Default
   skips Evan upgrades. If djay is open, the app asks you to restart after a copy.
3. Rechecks Controller Editor and requests a normal NIHardwareAgent stop, not force-quit.
4. Starts `S8Host` with the bridge and menu settings; Running means `MIDI_FULL_READY`.

Stop, Quit, logout and `SIGTERM` stop and wait for `S8Host`, then restore NIHardwareAgent.
If killed, `S8Host` and the bridge exit on stdin closure; V1 restores the agent on next
launch. Keep Controller Editor closed until then and
[verify both sides](user-guide.md#safe-s8-handoff).

## Menu

| Item                           | Effect                                                      |
| ------------------------------ | ----------------------------------------------------------- |
| Start / Stop                   | Runs or stops the S8.                                       |
| Layout                         | Default or Evan; picks `--layout` and the mapping it names. |
| Deck LEDs                      | `--leds`; on by default.                                    |
| Panels                         | `--screens`; on by default.                                 |
| Right Panel                    | Library, or Deck 1-4 (`--deck N`).                          |
| Start When the App Opens       | Starts a run at launch; off by default.                     |
| Install Mappings in djay       | Copies missing mappings without a run.                      |
| Open Run Log / Show Log Folder | The run's output.                                           |

Settings change only while stopped. Each run writes
`~/Library/Logs/Kontrol S8 Bridge/s8-<UTC>.log`; the app keeps the newest 30.

## Verification

- `swift test --package-path macos --filter S8AppTests`: runner sequence, agent restore,
  mapping install and preferences, against fakes.
- On this Mac on 2026-11-20, launched from Terminal with djay Pro, Controller Editor and the
  S8: a run reached `MIDI_FULL_READY` with panels and deck LEDs on. `SIGTERM` stopped
  `S8Host` and the bridge and restarted NIHardwareAgent within 0.3 s. After `kill -9` of the
  app both children exited within a second, and the next launch restarted the agent.
- Used for a set on the DJ MacBook (2026-11-21), copied there as the zip. The user's
  report: "it worked!". Individual controls and fault paths were not checked one by one.

## Limits

V1 shares the [kit's mapping and hardware limits](kit.md#limits), not its validation history.
A V1 build is notarized only with Developer ID and a notary profile.

## DJ Rig (V2)

[DJ Rig 0.9.2 (186)](https://github.com/gootecks/S8-DJAY-BRIDGE/releases/tag/dj-rig-v0.9.2)
is the current Apple Silicon download, not a performance-ready build. Keep V1 and your gig
mapping for rollback. A second-Mac check of build 123 covered Stop, PLAY LEDs, both panels
and Force Quit, not the clean-Mac qualification (#219) or a full set (#221).

### Build, transfer and open DJ Rig

On Apple Silicon with Xcode, the mise tools and uv, set `DJAYKIT_SOURCE` to the private
snapshot pinned by `docs/s8/rig-djaykit.sh` at the build revision. Never publish the source
or archive. `mise run rig:app` writes `dist/DJ Rig <version> <commit>/DJ Rig.app` and a zip
without sending to the S8. It follows the [shared signing policy](#signing) and bundles
the bridge, frozen mappings and djaykit receiver, not `S8Host`. See [releasing](releasing.md).

Quit DJ Rig before `mise run rig:install`. It verifies the current commit's clean-build
zip, keeps the previous app and prints its backup path. Open `~/Applications/DJ Rig.app`
(not `dist`); check version and build, and identify the exact source by `DJRigCommit`.

1. On Apple Silicon with macOS 12 or later, unzip, move `DJ Rig.app` to Applications
   and open it. The receiving Mac needs no repository or developer tools.
2. For a trusted build macOS blocks for lack of notarization, try **Open Anyway**
   in Privacy & Security if available. For damage or policy errors, ask for a fresh
   signed archive. Do not weaken system security.
3. With the S8 stopped, open **Show example** for a Mac-only offline check.
   It needs no S8, djay, Controller Editor or live deck service.

**Session Details** gaps measure sampling, not display latency. **Decks** shows source
and age with decorative record sleeves; **S8 Panels** mirrors the controller. Stale titles
can remain marked unverified and cannot authorize a load. **Back to live** and **Start S8**
do not refresh evidence.

**Setup**, **Assignments**, **Shows**, **djay Mapping**, **Layout Studio** and **Audience**
replace the right-pane monitor. Use the sidebar or **More** in the full window, or
the compact window's Audience button. Cancel a discard prompt to keep editing.

### Connect live deck data

DJ Rig uses one subscription to one local djaykit producer: `deck-state/2` at
`ws://127.0.0.1:10002/v2`. It starts its bundled service when both ports are free.
If a compatible service already runs, DJ Rig uses it and leaves it running on quit.
A different app using the ports can block startup. Quit that app only if you own it.

In source builds, the bundled service checks a read-only copy of djay's library
in the background when a track loads. It can pick up imports made after startup.
If you run your own service, point its `--db` option at the same `MediaLibrary.db`.
Without a match, timing still works but saved cues and waveform detail stay hidden.

In djay Pro, open **Settings → Advanced → Enable OSC** and send to `127.0.0.1:10000`.
Load different tracks: **Connected** refers to the service, not the decks.
**No telemetry** means no live deck data. Fresh frames can still leave the load
state unknown. In the main **Decks** view, an unknown state does not mean empty or
stopped, and it cannot verify a load. Check djay after the set if titles stay missing.
Never reload a playing deck.

djay may send timing alone. Unloading or losing the receiver clears old readings;
DJ Rig never copies titles between decks.

Automatic refresh needs an unlocked live rig, its own receiver and fresh, stable readings
showing A–D stopped or empty. Playback cancels it. Each check can restart OSC only once.

- **Startup:** Enable **Automatically refresh missing titles at startup** with the S8 off.
  DJ Rig checks for 30 seconds, then waits for Controller Editor to quit and djay or DJ Rig
  to come forward if ready. It never retries after touching djay's settings.
- **Receiver loss:** Same 30-second check with the S8 on; then wait for djay or DJ Rig if ready.
- **Either wait** can outlast the check. A new load, receiver change, recovered titles or
  ineligibility cancels it. On return, verify one stable second on all decks within 30 seconds.
- **New load:** While forwarding, an untitled load starts a check if all decks were known.
- **Manual:** Off-air, verify in djay that A–D are stopped or empty. Stop the S8 and
  unlock. If offered, use **Track Titles → Refresh titles… → All stopped — refresh**.
  Controller Editor or another app in front blocks refresh. A connected receiver
  with no deck frames can offer this manual path, but an incomplete or stale set of
  frames blocks it. Refresh restarts OSC for all decks without changing the destination,
  loading tracks or using another receiver.

[Allow DJ Rig to control djay](exact-load-validation.md#protected-local-loading). On macOS
27.3+, choose **At Any Time** instead of **Ask First**. Close djay dialogs.

If DJ Rig can't verify the English settings, check the address in **Settings → Advanced**.
Restart OSC there only off-air, after checking that all four decks are stopped or empty.
Compare **Recover track titles** with djay. Missing data doesn't mean empty or paused.

**Deck recovery after relaunch ([#355](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/355)).**
Follow [deck recovery](audience.md#deck-state-unknown-after-reopening-dj-rig). In source builds,
**Session Details** distinguishes a pending `deck-state/2` baseline from absent telemetry
and stale or unknown data per deck.

Use UTC times to line up the [run log](#audience-output-178) before and after relaunch.
Compare these events with `deck-feed-readout`:

- `deck-feed-connection`
- `deck-feed-first-source`
- `deck-feed-first-deck`

Note if the link opened. Then compare the local session number, sequence, age bands
and state for each deck. An open socket alone does not show that data came in or
that a deck state is known.

Keep logs private. These events omit track and library details.

The MacBook report does not establish a cause or a link to Audience output.

djaykit receives OSC and records playback under `~/Library/Application Support/DJ Rig/`.
DJ Rig enables neither submission nor relay. It never polls decks via Accessibility.
V1 has separate [deck poll diagnostics](../../macos/S8Host/README.md#deck-poll-log).

### Before opening a DJ Rig pull request

For the live app tier, stop the S8, quit external receivers you own and install the review
commit. Grant Accessibility and Screen Recording and check both version labels in
`~/Applications/DJ Rig.app`. Show djay and full **Decks** with the sidebar closed and
distinct short A/B titles. Run `mise run rig:smoke "Left title" "Right title"` to check the
build, bundled service and titles. Inspect `docs/s8/captures/rig-live-<commit>/`; embed the
DJ Rig image with commit, version, build and titles in the PR.

Pause both decks, replace A, play, pause and replace it again. Repeat on B and check
the other deck stays put. Supply both titles, a unique step name and expected A/B states:

```sh
bash docs/s8/rig-smoke.sh "Left title" "Right title" left-play PLAYING PAUSED
```

Compare time and playback in `docs/s8/captures/rig-transitions-<commit>/<step>/`.
Estimates are not proof. Check the [S8 separately](user-guide.md#attended-dj-rig-check).

Test library only: pause both decks in Two Decks and set Song Loading to Pause.
`mise run s8:djay-steps "Next title" "Artist"` loads the next track on deck 2,
saves a cue and switches to One Deck and back. Show bank A with an empty cue pad.
Inspect `docs/s8/captures/djay-compare-steps-*/pair-*.png`. For the legacy cue 7
comparison and short attended plans, run `bash docs/s8/djay-compare.sh --help`.
S8Preview pictures do not prove packaged DJ Rig or hardware behaviour.

### Start, stop and recover DJ Rig

Open djay Pro with PRO access (including the App Store edition), connect one S8 and quit
V1 and competing apps or tools. Follow the [safe handoff](user-guide.md#safe-s8-handoff)
and save and quit Controller Editor normally. Pick Default or Evan and **Start S8**;
the setup check does not install mappings, stop the agent or send anything to the S8.

On confirmation, DJ Rig installs only missing [mappings](mappings/README.md).
Restart djay if prompted; select `Kontrol S8 MIDI Full` and the matching mapping.
DJ Rig rechecks Controller Editor before requesting a normal NIHardwareAgent stop,
without force-quit. MIDI, deck LEDs and both panels run together; manual controls and
MIDI-driven LEDs do not need live deck data.

Both apps verify a byte-for-byte backup of `TraktorKontrolS8.ncs` under
`~/Library/Application Support/DJ Rig/NI Backups/` before stopping NIHardwareAgent.
They never overwrite or automatically restore the live file. While the agent is stopped
and during recovery, only saved control values and the active page in a deck's page bank
can change. A new template or mapping or a missing or invalid field blocks startup or
leaves recovery pending; check the warning. The original backup stays intact.

Stop or quit to release the S8 and restore NIHardwareAgent if DJ Rig stopped it. Reopen
DJ Rig after interruption to check recovery. While pending, **Start S8** stays disabled and
**Retry recovery** appears.

After every Stop, wait until the bridge and both MIDI endpoints go away and the agent
returns, then check both sides' lights and the usual template in Controller Editor.
This assisted recovery was accepted in #323; a process check alone does not prove it.
If recovery fails, quit DJ Rig and restart the Mac with the editor closed until the agent
returns. Stop on anomalies; restore the old djay mapping selection without deleting
mappings or templates. Follow the
[approval-only first-run check](user-guide.md#attended-dj-rig-check).

### DJ Rig panels (#177)

See [DJ Rig panels](user-guide.md#dj-rig-panels-pages-and-browsing) and [DESIGN.md](DESIGN.md).
The [0.9.1 attended batch](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/323) covered
protected loading on A–D. The 0.9.2 refusal frames were checked on the Mac only; S8
readability and stale recovery remain in [#328](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/328).

- **Decks and pages.** Left follows A/C; right follows B/D. A deck pin survives relaunch.
  Each side shows its temporary overlay, then its pinned page, then its deck's remembered
  page, then an **Automatic** playing/idle rule if fresh evidence supports it, or Deck.
  **Link both panels** mirrors page choices, not decks. Expand a list to both sides
  explicitly; **Restore** returns each side to its own prior context.
- **Default panel controls.** Buttons 2 and 3 choose Coach and Deck except on Audience
  in source builds. On either panel, 5 steps back, 6 opens Browse, 7 opens the local
  Up Next queue and 8 steps forward. Buttons 1 and 4 stay with NI. Coach compares
  the selected pair (A/B by default) and explains missing phrase predictions. Deck
  shows time or progress instead of guessing at a missing waveform.
- **Audience page ([#356](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/356)).**
  The [panel map](audience.md#panel-controls) covers arm/stop, cut/resume and E1–E3
  layer switches shared with the Mac. 0.9.2 still cycles through Next Up. In source builds
  use an explicit `queue` binding to open [legacy Next Up](audience.md#legacy-next-up) for #298.
- **Saved cues.** The feed carries a library ID, not cue colours. DJ Rig resolves the ID
  in a read-only library copy and checks saved changes every two seconds. Missing or
  conflicting IDs hide flags; with a match, durations must differ by at most 100 ms or 1%
  of deck length, whichever is less. Waveforms are stricter. Colourless cues get outlines.
- **Verified analysis.** Put the private [proof manifest](../../macos/S8Views/README.md)
  in `~/Library/Application Support/DJRig/waveforms.json`. Match the recording, time
  origin and current load before exporting tiles. Replace the manifest after a new
  load or feed restart. A saved cue or matching title does not verify a waveform.
- **Browse knobs.** **Assignments → Browse knobs** leaves both knobs on djay
  MIDI by default. Giving DJ Rig one knob routes that knob's turn and press to the app
  instead, even with Shift held; the other stays on djay MIDI and is not protected.
  With Default r9, an independent local library row can use
  [protected loading](exact-load-validation.md#protected-local-loading) on the DJ Rig
  side. Overlay and navigation presses do not load. The bridge gets `--app-events`,
  `--s8-rig-controls` and `--s8-rig-browse` with `none`, `left` or `right`.
- **Browser.** **Cancel** restores each side's source, sort, filter, row ID and scroll.
  **Up Next**, **Requests** and **Parking** are shared locally. **My Files** groups
  readable library files by folder; **Favorites · playlists** combines Favorites or
  Favourites playlists, not service favorites. Both are browse only; use djay for live
  search and streaming. **Linked · djay** follows a focused main list or Queue or Match
  sidebar via Accessibility, refreshing on changes and periodically; movement works only
  in Browse. Missing access leaves local browsing and playback intact. Small encoders
  move 20 rows per turn without changing large knob routing or waveform zoom.
- **Layout Studio** edits a draft over a 480 × 272 preview using observed or explicitly
  simulated data. Choose **Base**, **Left** or **Right**; **Remove override** reuses Base.
  Drag or resize regions and pick supported widgets. The shelf saves, reuses and restores
  drafts and imports or exports `rig-layout/1` JSON. Import and **Apply** validate the
  whole layout. Only **Apply** changes the layout; preview does not send to the S8.

No live streaming catalog or executable extensions. Live Next Up and waveform joins
still need their own [S8 check](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/298).

### Editing an S8 mapping in djay Mapping

**Bridge preset** changes physical-to-MIDI translation, not files or selection in djay.
A DJ Rig-owned Browse knob sends no Browse MIDI. Use **Assignments** for knobs and panels.

1. In **djay Mapping**, compare the preset with **Last saved by djay**, not unsaved edits.
   **Unknown** may mean macOS blocked access; use **Choose djay Preferences…** or check
   **MIDI → Configure Kontrol S8 MIDI Full** in djay. DJ Rig only reads those preferences
   and rereads them on mapping refresh or save.
2. Pick the **Installed Mapping File** from `~/Music/djay/MIDI Mappings/` for
   `Kontrol S8 MIDI Full`, not the Controller Editor template. After saving in djay,
   quit it and choose **Refresh Installed Files**.
3. Search by input or action; check channel, message type and number. One input can
   trigger several actions. Replacing a row changes djay's action, not bridge output.
4. Stop the S8, unlock DJ Rig and quit djay. Check the file and both actions under
   **Review and Save…** and get approval before **Save Mapping** replaces the file.
   The bundled copy is unchanged; the backup is in
   `~/Library/Application Support/DJRig/Mapping Backups/`.
5. Reopen djay and check the selection. To undo, quit djay, copy the edit elsewhere
   and restore the backup under the original filename.

### DJ Rig controls, shows and lock (#176)

See the [DJ Rig operator guide](user-guide.md#dj-rig-controls-shows-and-performance-lock).
V1 lacks these controls. Published builds do not qualify all inputs, assignments or shows.

- **Setup.** Handles devices, readiness and recovery. Shows omit bridge preset, Browse routing
  and djay mapping. Only the bridge reads S8 input. Launchpad and DAW need distinct external
  sources, not reserved bridge, NI or loopback MIDI. Assignment MIDI goes to the unmapped
  `DJ Rig Controls` virtual source.
- **Devices and recovery (#179).** After 10 seconds without fresh MIDI, preflight reports
  **is present but sent nothing**. Absent, offline or reserved inputs are disconnected;
  skipped roles don't count. **Restore last working inputs** reselects known sources.
  **Restart MIDI** reconnects the client, not the bridge; settings are in
  `~/Library/Application Support/DJ Rig/preflight.json`.
- **Assignments (#182).** Learn consumes one S8, Launchpad or DAW press (and release)
  or turn. New assignments default to the source device; choose MIDI, native or both.
  Resolution checks modifier, page, workspace, profile and device origin, in that order.
  Exact beats `*`, then first declaration wins. Unassigned S8 input keeps its normal
  behavior; external MIDI is ignored. Buttons 1 and 4 are fixed; deck selection needs
  `protectedOverride` and still reports its deck.
- **Holds and macros (#182).** A hold keeps its binding and source through context and
  assignment changes. Shared notes go off after the last owner releases. Macros keep
  trigger side and device, test current context and fresh transport, and support delay,
  wait, branching and calls. Release ends holds, not pending steps. Source removal or
  bridge stop cancels only its runs; timeout, failure, cancel or quit releases output.
- **Current page parameter (#182).** Assign `pageParameter` to an under-screen encoder
  (1–4) on the intended side to zoom a verified C/D waveform or move local list selection.
  Unsupported pages, including linked djay lists, do nothing; Browse routing is unchanged.
- **Compose (#180).** **Save Layer** saves the staged or live show. Use a fresh name for
  its kind: 1–29 ASCII letters, digits, spaces, `.`, `_` or `-`, starting with a letter or
  digit and no trailing space. Rig → Venue → Profile → Workspace sets priority; later IDs
  and layouts win; Profile and Workspace set contexts. Set **Show name** and check sources,
  overrides, conflicts and slots in **Preview Composition** before **Stage Composition…**.
- **Workspace modules (#222).** **Stage New Module** adds a uniquely named deck mode, footer
  or imported theme (accent, optional background) to `modules`; enable it per panel in
  `placements`. Verify with simulated tracks in **Panel modules** and save a layer for reuse.
  Disable and promote to reveal original settings. A missing waveform shows Deck.
- **Go live.** Use **Promote… → Confirm** or **Revisions → Preview → Restore… → Confirm**.
  Both save the live show first; a failed write preserves it and history. DJ Rig keeps up to
  50 good revisions and refuses damaged or incompatible ones without deleting them.
- **Import and export.** One bounded UTF-8 `djrig-show/1` JSON per `.djrig` file; no unknown
  fields, invalid data, private paths, endpoints, secrets or machine IDs. Use small PNG or JPEG
  images without metadata or trailing data; never include music or private data. Import stages;
  map slots to S8, Launchpad or DAW and choose **Devices** sources before promotion. Export saves
  the live show. Visuals travel but do not run. Files stay in
  `~/Library/Application Support/DJRig/Shows/`; no sync or visual macro editor.
- **Performance Lock (#179).** Lock cancels Learn and blocks setup edits, Stop, manual recovery,
  djaykit retries and MIDI restart. Controls, **Back to live**, show preview, export, audience
  blackout and confirmed Quit remain available. A fault restart needs a valid installed
  mapping and cannot edit it. Confirm **Unlock…** in **Setup**; relaunch starts unlocked.
  The separate `hardware.lock` lease excludes another DJ Rig; `hardware-state.json` tracks
  pending NI recovery.

### Audience output (#178)

DJ Rig only, not V1. See [setup and recovery](audience.md). The optional
[private master send](audience-rehearsal.md#private-master-audio) starts off.

- **Layers (#358, source builds).** Visual, Countdown and Now Playing are independent.
  Output arms in black, and all off stays armed in black. See
  [layer controls and lock rules](audience.md#layer-and-audio-controls).
- **Visual (#352, source builds).** Metal · Aurora draws at 1280 × 720, about 12 Hz.
  Visual can use a trusted local feed (#223); Syphon sampling runs up to 60 Hz,
  outside the built-in clock. Frames need 16–4096 pixels per side. Reads over 250 ms,
  frames older than a second and renderer loss fall back to Built-in without disarming.
  Overlays don't restart Visual. Resume starts a fresh feed; close or loss restores Built-in.
- **Credits.** DJ Rig includes the [Syphon client](../../macos/Vendor/Syphon/LICENSE)
  and directory, not the server. The bundle carries `Contents/Resources/Syphon-LICENSE.txt`.
- **Countdown.** It uses system time, not beats, OSC or the network. The regular countdown
  takes its own area; celebration hides cards, not Visual. See the
  [timing and safe end states](audience.md#layer-and-audio-controls).
- **Artwork (#340, source builds).** Only cover pixels, not paths, reach the renderer.
- **Run logs (#352, source builds).** `~/Library/Logs/DJ Rig/` holds up to five 1 MiB
  `rig-*.log` files with UTC times, source type and loss, not names, images or tracks.
  Five-second counts measure accepted samples and images published, not TV frames.
  A missing `normal-termination` does not prove a crash; DJ Rig cannot log a SIGKILL.
- **Private evidence ([#354](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/354)).**
  Compare UTC `audience-arm-gate`, `audience-opened`, `audience-closed` and Visual events.
  The gate records lock and arm state, selection eligibility, eligible display count and
  reason code, not display names or IDs. Compare the Mac pane at Close / Stop, loss,
  reconnect and re-arm. The reported track end and Visual stall do not establish a cause.

These source changes aren't in 0.9.2. Preview does not verify MacBook relaunch recovery,
Apple TV continuity or reconnect, or physical S8 controls. See the
[pending rehearsal](audience-rehearsal.md); get approval before any S8 output.
