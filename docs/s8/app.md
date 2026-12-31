---
summary: Build, install, and verify DJ Rig and the separate Kontrol S8 Bridge rollback app.
type: procedure
issues: [16, 17, 18, 19, 101, 162, 176, 177, 179, 180, 182, 184, 185, 186, 222, 223, 340, 352]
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
The S4 MK3 app stays as upstream builds it, with no shared settings or profile switch
([#17](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/17)).

The fork owns `macos/S8App/`, `macos/S8AppTests/` and `docs/s8/app-build.sh`. The app
reuses `S8Host` and the Rust bridge. Its bundle ID is `com.gootecks.kontrol-s8-bridge`,
its executable is `S8App`, and `macos/S8App/Info.plist` sets the version (`0.1.0`).
The build number is the commit count; `S8BridgeCommit` names the commit.

## Contents

| Path in `Contents/`           | Source                                   |
| ----------------------------- | ---------------------------------------- |
| `MacOS/S8App`                 | `macos/S8App`, the menu-bar app.         |
| `MacOS/S8Host`                | Release build of `macos/S8Host`.         |
| `MacOS/s4mk3-hid-midi-bridge` | Release build of the Rust bridge.        |
| `Resources/Mappings/`         | Checked Default r9 and Evan r5 mappings. |
| `Resources/AppIcon.icns`      | `macos/Assets/AppIcon.png`.              |

## Build

On an Apple Silicon Mac with Xcode and the mise tools, `mise run s8:app` builds V1
without sending anything. It writes `dist/Kontrol S8 Bridge <commit>/Kontrol S8 Bridge.app`
and `dist/Kontrol S8 Bridge <commit>.zip`. Both app builds add `-dirty` for tracked edits
and refuse to replace either output. They require the generated Default mapping to
match its newest frozen revision in [mappings](mappings/README.md).

Both apps bundle [Evan r5](mapping-evan.md#capture). In djay, select
`Kontrol S8 Bridge Evan r5` to set the downbeat with CAPTURE on A as well as B.
If r5 is missing, the app prompts before moving earlier copies out of `MIDI Mappings`.
Get approval before moving them; cancel to keep your setup.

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

The other Mac needs Apple Silicon and macOS 12 or later. It also needs djay Pro with PRO
access and the Native Instruments software for the S8: Controller Editor and
NIHardwareAgent.

1. Send the zip (AirDrop, a drive), unzip it and move the app to `/Applications`.
2. Without notarization: remove the quarantine mark once,
   `xattr -dr com.apple.quarantine "/Applications/Kontrol S8 Bridge.app"`. Opening the app
   and then choosing Open Anyway in System Settings > Privacy & Security works as well.
3. Open djay Pro and connect the S8. Follow the
   [safe S8 handoff](user-guide.md#safe-s8-handoff) before opening the app.
   Its icon is in the menu bar; it has no Dock icon.
4. Choose Start. The first start asks for Accessibility access: allow Kontrol S8 Bridge in
   System Settings > Privacy & Security > Accessibility and choose Start again.
5. If the app installed a mapping while djay Pro was running, it asks to restart djay Pro
   first. In djay's MIDI settings choose `Kontrol S8 MIDI Full` and the mapping the menu
   names.

A rebuild signed with the same certificate keeps the Accessibility grant. An ad hoc build
loses it at every rebuild.

## What Start does

1. Checks: no other bridge, exactly one S8, NIHardwareAgent installed, Controller Editor
   closed, no Traktor, Maschine or Komplete Kontrol running, djay Pro running, and
   Accessibility access.
2. Copies missing mappings into `~/Music/djay/MIDI Mappings/` without overwriting files.
   Default skips an Evan upgrade. If djay is open after a copy, the app asks you to restart.
3. Stops NIHardwareAgent only after checking again that Controller Editor is closed. The
   app requests a normal stop; it does not force-quit the agent.
4. Runs `S8Host` with the bridge and the menu settings. The menu shows Running once the
   bridge reports `MIDI_FULL_READY`.

Stop, Quit, logging out and `SIGTERM` stop `S8Host`, wait for it and start NIHardwareAgent
again. When the app itself is killed, `S8Host` and the bridge see their stdin close and
stop; the next app launch starts the agent again. Keep Controller Editor closed until
the agent is back, then [verify both sides](user-guide.md#safe-s8-handoff).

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

On the Apple Silicon build Mac, use Xcode, the mise tools and uv. Set `DJAYKIT_SOURCE`
to the private source snapshot pinned in `docs/s8/rig-djaykit.sh` at the revision being
built; do not publish that source or its archive. `mise run rig:app` sends nothing.
It writes `dist/DJ Rig <version> <commit>/DJ Rig.app` and the adjacent zip using the
[shared signing policy](#signing). The app bundles the bridge, frozen mappings and
standalone djaykit receiver, not V1's `S8Host`. See [releasing](releasing.md) for tagged uploads.

Quit DJ Rig and run `mise run rig:install` to install the current commit's clean-build
zip. The installer verifies the archive, retains the previous app and prints its backup
path. Open `~/Applications/DJ Rig.app`, not the copy in `dist`. Check the version and
build shown in the app and use `DJRigCommit` to identify the exact source.

1. On Apple Silicon with macOS 12 or later, unzip, move `DJ Rig.app` to Applications
   and open it. The receiving Mac needs no repository or developer tools.
2. For a trusted build macOS blocks for lack of notarization, try **Open Anyway**
   in Privacy & Security if available. For damage or policy errors, ask for a fresh
   signed archive. Do not weaken system security.
3. With the S8 stopped, open **Show example** for a Mac-only offline check.
   It needs no S8, djay, Controller Editor or live deck service.

**Session Details** shows deck evidence; gaps measure sampling, not display latency.

**Decks** shows source and age; record sleeves are decorative. **S8 Panels** mirrors the
controller pages. A stale title may remain marked unverified; it cannot authorize a
load. **Back to live** and **Start S8** don't refresh deck evidence.

**Setup**, **Assignments**, **Shows**, **djay Mapping**, **Layout Studio** and
**Audience** replace the monitor in the right pane. Use the sidebar or **More** in
the full window. Compact mode has its own Audience button. Cancel a discard prompt
to keep editing.

### Connect live deck data

DJ Rig uses one subscription to one local djaykit producer: `deck-state/2` at
`ws://127.0.0.1:10002/v2`. It starts its bundled service when both ports are free.
If a compatible service already runs, DJ Rig uses it and leaves it running on quit.
A different app using the ports can block startup. Quit that app only if you own it.

The bundled service matches tracks against a read-only copy of djay's library at startup.
If you run your own service, point its `--db` option at the same `MediaLibrary.db`.
Without a match, timing still works but saved cues and waveform detail stay hidden.

In djay Pro, open **Settings → Advanced → Enable OSC** and send to `127.0.0.1:10000`.
Load different tracks: **Connected** refers to the service, not the decks. If **No telemetry**
persists, restart OSC and wait for fresh titles. Never reload a playing deck.
djay may send timing alone. Unloading or losing the receiver clears old readings;
DJ Rig never copies titles between decks.

Automatic refresh needs an unlocked live rig, its own receiver and fresh, stable readings
showing A–D stopped or empty. Playback cancels it. Each check can restart OSC only once.

- **Startup:** With the S8 off, enable **Automatically refresh missing titles at startup**.
  DJ Rig checks for 30 seconds at launch. If ready, it waits for Controller Editor to quit
  and djay or DJ Rig to come forward. It never retries after touching djay's settings.
- **Receiver loss:** DJ Rig checks for 30 seconds even with the S8 on. If ready, it waits
  for djay or DJ Rig to come forward.
- **Either wait** can outlast the initial check. A new load, receiver change, recovered
  titles or loss of eligibility cancels it. On return DJ Rig has another 30 seconds to
  verify one stable second on all decks.
- **New load:** While forwarding, DJ Rig checks a new untitled load if all decks were known.
- **Manual:** Stop all four decks and the S8 off-air, unlock and confirm **Refresh titles…**
  in **Track Titles**. An open Controller Editor or another app in front blocks this. It restarts
  OSC for all decks without changing the destination, loading tracks or using another receiver.

[Allow DJ Rig to control djay](exact-load-validation.md#protected-local-loading). On macOS
27.3+, choose **At Any Time** instead of **Ask First**. Close djay dialogs. If DJ Rig can't
verify the English settings, check the address and restart OSC in **Settings → Advanced**.
Compare **Recover track titles** with djay. Missing data doesn't mean empty or paused.

djaykit receives OSC and records playback under `~/Library/Application Support/DJ Rig/`.
DJ Rig enables neither submission nor relay. It never polls decks via Accessibility.
V1 has separate [deck poll diagnostics](../../macos/S8Host/README.md#deck-poll-log).

### Before opening a DJ Rig pull request

For the live app tier, keep the S8 stopped, quit external receivers you own and install
the review commit. Grant Accessibility and Screen Recording. Check both version labels
in `~/Applications/DJ Rig.app`. Show djay and the full **Decks** monitor with the sidebar
closed and distinct short titles on A/B.

Use `mise run rig:smoke "Left title" "Right title"` to check
the build, bundled service and visible titles. Inspect `docs/s8/captures/rig-live-<commit>/`
and embed the DJ Rig image with commit, version, build and titles in the PR.

For transitions, pause both decks. Replace A, play, pause and replace it again.
Repeat on B and check the other deck stays put. At each step, supply both titles,
a unique step name and the expected A/B states:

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

Open djay Pro with PRO access and connect one S8. Quit V1 and any other app or test
tool that might claim the S8. Follow the [safe S8 handoff](user-guide.md#safe-s8-handoff),
including saving and quitting Controller Editor normally, before choosing **Start S8**.
Pick Default or Evan. DJ Rig checks the setup before asking to take control.

DJ Rig recognizes the App Store edition of djay. The setup check does not install
mappings, stop NIHardwareAgent or send anything to the S8.

With your confirmation, DJ Rig installs only missing copies of its bundled
[existing mappings](mappings/README.md), without overwriting any file. If it asks
for a restart after installing mappings, restart djay before trying again. Select
`Kontrol S8 MIDI Full` and the matching bridge mapping in djay. DJ Rig stops
NIHardwareAgent to run MIDI, deck LED feedback and both panels together. It rechecks
that Controller Editor is closed just before requesting a normal stop, with no force-quit
fallback. Manual controls and LEDs driven by djay's MIDI feedback work without live deck data.

DJ Rig and V1 back up `TraktorKontrolS8.ncs` before stopping NIHardwareAgent.
They check the copy byte for byte in `~/Library/Application Support/DJ Rig/NI Backups/`.
They never overwrite the live file or restore it on their own.

While the agent is stopped and during recovery, only saved control values and the
active page in a deck's page bank may change. A new template or mapping, or a missing
or invalid field, blocks startup or leaves recovery pending. Check the warning before
trying again. The original backup stays intact.

Stop or quit DJ Rig to release the S8 and restore NIHardwareAgent if DJ Rig stopped it.
After an interruption, reopen DJ Rig: it checks for pending recovery automatically.
If recovery remains pending, **Start S8** stays disabled and **Retry recovery** appears.

On every Stop, wait for the bridge and both MIDI endpoints to go away and for
NIHardwareAgent to return. Then reopen Controller Editor and check both sides' lights
and usual template. This assisted recovery was accepted in #323; a process check alone
does not prove it.

If recovery still fails, quit DJ Rig and restart the Mac with the
editor closed until the agent returns. Stop on any anomaly. Restore the original djay
mapping selection without deleting mappings or templates. Use the
[approval-only check plan](user-guide.md#attended-dj-rig-check) for the first run.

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
- **Default panel controls.** Buttons 2, 3, 6 and 7 choose Coach, Deck, Browse and Up Next;
  5 and 8 step backward and forward through those pages plus Requests, Parking and Next Up.
  Buttons 1 and 4 stay with NI. Coach compares the selected pair (A/B by default),
  explains missing phrase predictions and does not rank tracks. Deck shows time or
  progress instead of inventing a waveform when verified peaks are unavailable.
- **Saved cues.** The feed carries a library ID, not cue colours. DJ Rig looks up
  that ID in a read-only copy of the local library. It checks for saved changes
  every two seconds. A missing or conflicting ID hides the flags. With a matching ID,
  durations can differ by up to 100 ms or 1% of the deck length, whichever is less.
  Waveform checks stay stricter. A colourless cue gets an outline, not a guess from
  its number.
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
- **Browser.** Each side keeps its own source, sort, filter, row ID and scroll position.
  **Cancel** restores them. Both sides share **Up Next**, **Requests** and **Parking**
  locally. **My Files** groups readable library files by folder. **Favorites · playlists**
  combines Favorites or Favourites playlists, not service favorites. Both are browse only.
  Use djay for live search and streaming. **Linked · djay** follows a focused main list
  or sidebar (Queue or Match) via Accessibility. Selection refreshes on change and
  periodically. Linked movement works only in Browse. Missing access does not stop
  local browsing or playback. Small encoders scroll 20 rows per turn without changing
  large knob routing or waveform zoom.
- **Layout Studio** edits a draft over a 480 × 272 preview using observed or explicitly
  simulated data. Choose **Base**, **Left** or **Right**; **Remove override** reuses Base.
  Drag or resize regions and pick supported widgets. The shelf saves, reuses and restores
  drafts and imports or exports `rig-layout/1` JSON. Import and **Apply** validate the
  whole layout. Only **Apply** changes the layout; preview does not send to the S8.

No live streaming catalog or executable extensions. Live Next Up and waveform joins
still need their own [S8 check](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/298).

### Editing an S8 mapping in djay Mapping

**Bridge preset** selects how the bridge turns physical controls into MIDI. It does
not rewrite a file or select anything inside djay. For example, a Browse knob routed
to DJ Rig sends no Browse MIDI, so changing the djay action cannot redirect that knob.
Use **Assignments** for panel buttons and for routing the knobs.

1. Open **djay Mapping**. Compare the preset recommendation with **Last saved by
   djay**. This is a saved preference, not a reading of unsaved changes. If it says
   **Unknown**, macOS may have blocked access. Use **Choose djay Preferences…** to
   select djay’s own preferences file, or check **MIDI → Configure Kontrol S8 MIDI Full**
   in djay. DJ Rig reads the chosen file again when you refresh or save a mapping
   in this workspace. It never writes to that preferences file.
2. Choose the **Installed Mapping File** under `~/Music/djay/MIDI Mappings/`. The
   editor reads files for `Kontrol S8 MIDI Full`, not the Controller Editor template.
   If you saved changes in djay, quit it and choose **Refresh Installed Files**.
3. Search for an input or action. Check the channel, message type and number. A single
   input can trigger several actions. Select the row and a replacement action. This
   changes what djay does with that input, not which messages the S8 bridge sends.
4. Stop the S8, unlock DJ Rig and quit djay before saving. Check the file and the old
   and new actions under **Review and Save…**. Get approval before **Save Mapping**
   replaces the file. The bundled copy does not change. The original goes in
   `~/Library/Application Support/DJRig/Mapping Backups/`.
5. Reopen djay and check the mapping selection. To undo, quit djay, keep a copy of
   the edited file elsewhere and restore the backup under the original filename.

### DJ Rig controls, shows and lock (#176)

These are DJ Rig controls, not V1 controls. See the
[operator guide](user-guide.md#dj-rig-controls-shows-and-performance-lock).
Published packages do not qualify every input, assignment or show on hardware.

- **Setup** is for devices, readiness and recovery. Shows store assignments and layouts,
  not the bridge preset, Browse-knob routing or djay's MIDI mapping. Only the bridge
  reads S8 input. Launchpad and DAW inputs need distinct external MIDI sources; DJ Rig
  refuses reserved bridge, NI and loopback sources. Assignment MIDI goes only to the
  `DJ Rig Controls` virtual source, for which DJ Rig installs no mapping.
- **Devices and recovery (#179).** A source needs fresh MIDI to count as live. After 10
  seconds without input, preflight reports **is present but sent nothing**. Absent,
  offline or reserved inputs are disconnected; skipped roles don't count.
  **Restore last working inputs** reselects known sources without guessing.
  **Restart MIDI** reconnects the MIDI client, not the bridge. Settings are in
  `~/Library/Application Support/DJ Rig/preflight.json`.
- **Assignments (#182).** Learn captures one press or turn from the S8, Launchpad or DAW;
  a captured press's release is consumed too. New MIDI assignments default to the
  source device, not every input with that address. Choose MIDI, a native action or both
  explicitly. Resolution checks modifier, page, workspace, profile and device in that
  order; exact matches beat `*`, then first declaration wins. Device scope sees the
  event's origin: native S8, Launchpad or DAW. Unassigned S8 events keep their normal
  behavior; unassigned external MIDI is ignored. Buttons 1 and 4 cannot be reassigned.
  The deck selector needs `protectedOverride` and still reports its deck.
- **Holds and macros (#182).** A press keeps its original binding and source through
  page changes, overlays and reassignment. A shared MIDI note goes off only after
  its last owner releases. A macro keeps the trigger's side and device, checking
  current context and fresh transport evidence at each condition. Releasing the
  trigger ends its holds, not pending steps.
  Source removal or bridge stop cancels only its runs. Timeout, failure, cancel or quit
  also releases the macro's output. Macros support delay, wait, branching and calls.
- **Current page parameter (#182).** Choose or learn an under-screen encoder (1–4) on
  the intended side, then select **Current page parameter** in **Assignments**
  (`pageParameter` in the file). It zooms a verified C/D waveform or moves local list
  selection. It does nothing without a supported parameter, including in linked
  djay lists. Browse knob ownership is unchanged.
- **Compose (#180).** In **Shows**, pick a kind and name, then **Save Layer** from the
  staged or live show. Use 1–29 ASCII letters, digits, spaces, `.`, `_` or `-`. Start
  with a letter or digit, omit trailing spaces and use a fresh name for that kind.
  Rig → Venue → Profile → Workspace sets priority. Later IDs and layouts win. Profile
  and Workspace set the contexts. Set **Show name**, then **Preview Composition** to
  check sources, overrides, conflicts and slots before **Stage Composition… → Stage**.
- **Workspace modules (#222).** In **Shows → Workspace modules**, enter a unique ID.
  Choose a deck mode, footer or imported theme (accent and optional background).
  **Stage New Module** adds to `modules`. Switch it on for either panel (`placements`).
  Check **Panel modules** with simulated tracks. Save a layer to reuse it elsewhere.
  Turn it off and promote to reveal the original settings. A missing waveform shows Deck.
- **Go live.** Staging is a preview. Use **Promote… → Confirm** or **Revisions → Preview
  → Restore… → Confirm**. Both save the live show first. A failed write leaves it and
  its history intact. DJ Rig keeps up to 50 good revisions and refuses damaged or
  incompatible ones without deleting them.
- **Import and export.** `.djrig` is one bounded `djrig-show/1` UTF-8 JSON file. Import
  rejects unknown fields, invalid data, private paths, endpoints, secrets and machine IDs.
  Use small single PNG or JPEG images without metadata or trailing data. Never include
  music or private data. Import stages a preview. Map slots to S8, Launchpad or DAW and
  pick sources in **Devices** before promotion. Export saves the live show. Visuals
  travel but do not run. Shows stay in `~/Library/Application Support/DJRig/Shows/`.
  There is no sync or visual macro editor.
- **Performance Lock (#179).** **Lock performance** cancels armed Learn and prevents
  setup edits, Stop, manual recovery and djaykit retries, and MIDI restart. Controls,
  **Back to live**, show preview, export, audience blackout and confirmed Quit still
  work. **Start S8** can restart after a bridge fault with a valid installed mapping;
  while locked it cannot install or update one. Use **Unlock…** in **Setup** and
  confirm to change the setup. Relaunch starts unlocked. The separate `hardware.lock`
  lease prevents a second DJ Rig from claiming the S8; `hardware-state.json` tracks
  pending NI recovery.

### Audience output (#178)

[Audience setup](user-guide.md#audience-output) is for DJ Rig, not V1. A preview
does not qualify a receiver or [venue run](audience-rehearsal.md) (#187).

- **AirPlay (#333, source builds).** **Open Displays** in either toolbar opens macOS
  settings without connecting or arming. Compare the Mac’s default audio output
  with djay’s saved master and cue settings. A warning does not mean djay moved.
  Check both outputs in djay. DJ Rig leaves both routes alone.
  The [private master send](audience-rehearsal.md#private-master-audio) starts off.
- **Surfaces.** Switching views keeps output live. Controls and diagnostics stay private.
- **Visual (#352, source builds).** Metal · Aurora draws a 1280 × 720 sky at about 12 Hz.
  Only Visual accepts a trusted local feed (#223). DJ Rig samples Syphon up to 60 times
  a second, outside the built-in animation clock. Frames must be 16 to 4096 pixels per
  side. Reads over 250 ms, frames older than a second and renderer loss fall back to
  Built-in. Resume starts a fresh feed. Closing or losing output restores Built-in.
- **Run logs (#352, source builds).** `~/Library/Logs/DJ Rig/` holds up to five 1 MiB
  `rig-*.log` files with UTC times, source type and loss, not names, images or tracks.
  Five-second counts separate accepted samples from images published, not TV frames.
  A missing `normal-termination` does not prove a crash. DJ Rig cannot log a SIGKILL.
- **Credits.** DJ Rig includes the [Syphon client](../../macos/Vendor/Syphon/LICENSE)
  and directory, not the server. See `Contents/Resources/Syphon-LICENSE.txt` in the app.
- **Clock.** `AudienceClock` uses system time, not beats, OSC or the network.
  `AudienceSchedule` cues midnight on 1 January 2027 in the venue zone, minus the
  display delay (0–10000 ms). Each target celebrates once for 30 seconds, even
  across rearming, schedule edits and clock rollback. Invalid zones, targets over
  seven days away and first entry more than two seconds late give black.
- **Display.** `AudienceOutput.open(display:)` takes a safe secondary display ID or
  `nil` for a private **Preview on Mac** (**Preview window** in 0.9.2). It rejects
  mirrored, primary and unclear targets. On loss it blanks and closes the window
  before it can move to the primary display, calls `onLoss` and never reconnects.
- **Arming.** Nothing opens at launch. Performance Lock blocks arming and schedule
  changes but not Blackout, Resume or Stop. `shutdown()` closes the window.
- **Rehearse 35 min.** Arm Countdown and unlock. Rehearsal shifts only the cue.
  It ends black after one celebration, display loss or cancel. Restart after delay edits.
- **Now Playing (#340, source builds).** Coach must confirm one playing deck with
  its channel up and crossfader centered. You need not move a stem after loading.
  If djay reports stem levels, at least one must be open. Motion alone is not enough.
  Stale or ambiguous data gives generated artwork without text.
- **Artwork and text.** DJ Rig reads embedded covers from resolved local recordings.
  The renderer gets pixels, not paths. No network lookup. Sharing adds text even
  without a cover. If djay omits a repeated artist, the library must confirm it.
  Revoking sharing hides text, not lettering in art. Stop and display loss revoke it.
- **Limits.** No AirPlay discovery, screen capture or system audio changes.
  The feed is independent of panels, controls and show files. A TV is optional.
