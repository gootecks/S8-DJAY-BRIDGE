---
summary: "Kontrol S8 Bridge.app, the S8 menu-bar app: packaging decision, build, signing, transfer, first start and limits."
type: procedure
issues: [16, 17, 18, 19, 101, 162, 176, 177, 179, 180, 182, 184, 185, 186]
---

# Kontrol S8 Bridge app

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
- [DJ Rig 0.1.0 (V2)](#dj-rig-010-v2)

<?/toc?>

`Kontrol S8 Bridge.app` runs the [kit](kit.md) from the menu bar, without Terminal.
Starting stops NIHardwareAgent and can send screen and LED reports to the S8.
Both need the user's go-ahead on this Mac (see _Approvals_ in `AGENTS.md`).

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

`mise run s8:app` sends nothing. Output:
`dist/Kontrol S8 Bridge <commit>/Kontrol S8 Bridge.app` and
`dist/Kontrol S8 Bridge <commit>.zip`. `<commit>` ends in `-dirty` when tracked files have
uncommitted changes. The build stops when that output exists, or when the generated
Default mapping differs from its newest frozen revision in [mappings](mappings/README.md).

Both apps bundle [Evan r5](mapping-evan.md#capture). In djay, select
`Kontrol S8 Bridge Evan r5` to set the downbeat with CAPTURE on A as well as B.
If r5 is missing, choosing Evan prompts you to move r4 or the old kit mapping to
`~/Music/djay/Kontrol S8 Bridge old/` before installing r5. Cancel to keep your setup.

### Signing

`S8_APP_SIGN_IDENTITY` names the codesign identity. Unset, the script takes the first
`Developer ID Application` identity in the keychain, then `Apple Development`, then signs
ad hoc. It prints the identity it used.

- **Apple Development** (what this Mac has today): signed by the team, but Gatekeeper
  rejects it on another Mac. The other Mac needs the quarantine step below once.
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

The app has the limits of the [kit](kit.md#limits). Also:

- Not notarized until a Developer ID certificate exists.
- Display buttons 1 and 4 belong to Native Instruments' agent and do nothing during a run.

## DJ Rig 0.1.0 (V2)

[DJ Rig](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/175) is a separate Apple Silicon
app, not an update to the menu-bar app (V1). It is a source-build preview, not a
performance build. There is no published download. Keep V1 and your gig mapping for
sets and rollback.

On a second Mac, build 123 passed normal Stop, both PLAY LEDs, both panels and Force Quit.
That does not cover the source changes below, a clean transfer or the combined S8 check.

### Build, transfer and open DJ Rig

On the build Mac, set `DJAYKIT_SOURCE` to a local copy of
[the pinned djaykit source](https://github.com/prime-optimal/djaykit/tree/b5cce83d84f27b885e9ac20f28566fb2863f6cea).
It needs access to that private project and uv. Do not publish the private source
or archive. Run `mise run rig:app`. It writes
`dist/DJ Rig 0.1.0 <commit>/DJ Rig.app` and the adjacent `dist/DJ Rig 0.1.0 <commit>.zip`.
Signing uses the [same policy and variables as `s8:app`](#signing).

Quit DJ Rig, then run `mise run rig:install` to install the current commit.
Open **DJ Rig** from your home folder's **Applications** folder, not from `dist`.
The app menu and window show the version and build. The installer keeps the
previous build and prints its backup path.

1. Copy the zip to a clean Apple Silicon Mac on macOS 12 or later. In Finder, unzip
   it, move `DJ Rig.app` to Applications, and double-click it. The receiving Mac
   does not need the repository, mise, Xcode, Swift, Rust, Cargo, or Python to open DJ Rig.
2. If macOS blocks a trusted build because it is not notarized, try opening it once,
   then use **Open Anyway** in Privacy & Security if available. If macOS reports
   damage or policy blocks the app, stop and ask the builder for a fresh signed
   archive. Do not weaken system security.
3. Check that a regular window opens with the S8 stopped. Choose **Show example**
   for an explicitly offline sample on the laptop only. This check needs no S8,
   djay, Controller Editor, or live deck service.

**Session details** shows all four decks: source age, generation and transport
evidence. A gap there is a sampling gap between observations, not display latency.

The live window shows A or C on the left and B or D on the right, with separate source
and age. When data goes missing or stale, that deck goes neutral in the window and on
the S8. **Back to live** and **Start S8** don't make old data fresh.

### Connect live deck data

DJ Rig uses one subscription to one local djaykit producer: `deck-state/2` at
`ws://127.0.0.1:10002/v2`. It starts its bundled service when both ports are free.
If a compatible service already runs, DJ Rig uses it and leaves it running on quit.
A different app using the ports can block startup. Quit that app only if you own it.

The bundled service matches tracks against a read-only copy of djay's library at startup.
If you run your own service, point its `--db` option at the same `MediaLibrary.db`.
Without a match, timing still works but saved cues and waveform detail stay hidden.

In djay Pro, open **Settings → Advanced → Enable OSC**. Send to `127.0.0.1` on
port `10000`. Load a different track on each side. **Connected** describes the
service, not the decks. If **No telemetry** persists, stop and start OSC in djay
so it resends the loaded tracks. After OSC is restored, wait for fresh metadata.
Never reload a playing deck to force it.

Reloading the same track can leave a deck with timing but no title. djay can send
the unload, duration and load without repeating the title or artist. DJ Rig clears
old track details on unload rather than showing a previous track.

A new receiver may miss titles for tracks already loaded in djay. Outside a set,
check that all four decks are stopped, including hidden decks. With DJ Rig unlocked
and the S8 stopped, choose **Refresh titles…** under **djaykit service**. Confirm
only after checking djay. This briefly turns **Enable OSC** off and back on in djay,
interrupting data for every deck. It never changes the destination or loads a track.

After its receiver exits, DJ Rig clears old titles and can try one refresh for 30 seconds.
On fresh launch this is off unless **Automatically refresh missing titles at startup**
is enabled. Both require fresh, stable readings that show A–D stopped or empty,
with the S8 off and DJ Rig unlocked. DJ Rig leaves external receivers alone.

[Allow DJ Rig to control djay](exact-load-validation.md#protected-local-loading).
On macOS 27.3+, choose **At Any Time** instead of **Ask First**. Close djay dialogs.
If DJ Rig can't verify the English settings, check the address and restart OSC in
**Settings → Advanced**. Compare **Recover track titles** with djay. Waiting for
data does not mean a deck is empty or paused.

The bundled service records playback locally under `~/Library/Application Support/DJ Rig/`.
DJ Rig does not enable submission or relay. djaykit receives
OSC; DJ Rig doesn't listen for it or fall back to reading djay's decks through
Accessibility. V1's [deck poll diagnostics](../../macos/S8Host/README.md#deck-poll-log)
remain available separately.

### Before opening a DJ Rig pull request

Build and install the commit under review. Quit external receivers, then open
`~/Applications/DJ Rig.app` with the S8 stopped. Check the menu and window version.
In djay's two-deck layout, load two different tracks with short, readable titles.
Display A and B in DJ Rig and keep both windows on screen.

Run `mise run rig:smoke "Left title" "Right title"` with the actual titles.
The check compares the visible text on each side of both windows and verifies
the installed build and bundled service. It needs Accessibility and Screen Recording.
If a title is cut off or hard to read, pick another track and retry.

For a deck change, check the transitions too. With both tracks paused, load a
replacement on A, play it, pause it and replace it again. Repeat on B. Check the
opposite deck stays put. At each step, use the actual titles and a new step name:

```sh
bash docs/s8/rig-smoke.sh "Left title" "Right title" left-play PLAYING PAUSED
```

The last two arguments are the expected states on A and B. The check reads both
titles in djay and DJ Rig and both transport labels in DJ Rig. Compare time and
playback against djay in `docs/s8/captures/rig-transitions-<commit>/<step>/`.
An estimated label is not direct confirmation from djay. Check the physical panels
separately with the [attended plan](user-guide.md#attended-dj-rig-check).

Inspect both images in `docs/s8/captures/rig-live-<commit>/`. Embed the DJ Rig window
in the PR with the commit, version, build and both track titles. A replay, a panel
preview or a picture from another commit does not show the commit under review.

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

Before stopping NIHardwareAgent, DJ Rig and V1 make a private copy of
`TraktorKontrolS8.ncs` if it exists and verify it byte for byte. Backups go in
`~/Library/Application Support/DJ Rig/NI Backups/`.
After stopping the agent and during recovery, they allow only valid changes to saved
control values and the active page within a deck's page bank. Changes such as a different
template selection, mapping assignment, or a missing or invalid field stop the start or
leave recovery pending. The apps leave the live file and the original backup intact;
they never overwrite or automatically restore your configuration. If a backup or
recovery warning appears, stop and investigate before retrying.

Stop or quit DJ Rig to release the S8 and restore NIHardwareAgent if DJ Rig stopped it.
After an interruption, reopen DJ Rig: it checks for pending recovery automatically.
If recovery remains pending, **Start S8** stays disabled and **Retry recovery** appears.

If recovery still fails, quit DJ Rig and restart the Mac. Keep Controller Editor closed
until the bridge is gone and `NIHardwareAgent` is running again. Then reopen the editor
and [check both sides](user-guide.md#safe-s8-handoff) before switching back to V1 or the
original NI setup. Stop on any anomaly. Restore your original djay mapping selection
without deleting mappings or templates.
Use the [approval-only check plan](user-guide.md#attended-dj-rig-check) for the first run.

### DJ Rig panels (#177)

These changes are in source only and not yet on the S8. See
[DJ Rig panels](user-guide.md#dj-rig-panels-pages-and-browsing) and [DESIGN.md](DESIGN.md).

- **Decks and pages.** Left follows A/C; right follows B/D. A deck pin survives relaunch.
  Each side shows its temporary overlay, then its pinned page, then its deck's remembered
  page, then an **Automatic** playing/idle rule if fresh evidence supports it, or Deck.
  **Link both panels** mirrors page choices, not decks. Expand a list to both sides
  explicitly; **Restore** returns each side to its own prior context.
- **Default panel controls.** Buttons 2, 3, 6 and 7 choose Coach, Deck, Browse and Up Next;
  5 and 8 step backward and forward through those pages plus Requests, Parking and Next Up.
  Buttons 1 and 4 stay with NI. Coach describes the A/B pair using available BPM and key
  evidence; it does not rank tracks. Deck shows time or progress when verified waveform
  evidence is missing; it does not invent peaks.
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
- **Browse knobs.** **Setup… → Assignments → Browse knobs** leaves both knobs on djay
  MIDI by default. Giving DJ Rig one knob routes that knob's turn and press to the app
  instead, even with Shift held; the other stays on MIDI. Press the DJ Rig knob to
  restore an expanded list, close an overlay, or return from unpinned Browse to Deck.
  It never loads. The bridge gets `--app-events --s8-rig-controls --s8-rig-browse`
  with `none`, `left` or `right` as the Browse option value.
- **Browser.** Each side browses a read-only library snapshot with its own source, sort,
  filter, selected row and scroll anchor. Selection uses row IDs, not titles. Search
  previews changes; **Cancel** restores the prior context. **Up Next**, **Requests** and
  **Parking** are separate local lists shared by both sides and never sent to djay.
  **Linked · djay** follows a supported focused main list or sidebar via Accessibility.
  It can move selection by row position, only while Browse is open. A selection change
  in djay triggers a refresh without waiting for the next periodic check. Missing
  permission or an unavailable source does not stop local browsing or playback.
  The small encoders below the screens scroll lists at 20 rows per full turn.
  This does not change the large Browse knobs or waveform zoom.
- **Layout Studio…** edits a draft over a 480 × 272 preview using observed or explicitly
  simulated data. Choose **Base**, **Left** or **Right**; **Remove override** reuses Base.
  Drag or resize regions and pick supported widgets. The shelf saves, reuses and restores
  drafts and imports or exports `rig-layout/1` JSON. Import and **Apply** validate the
  whole layout. Only **Apply** changes the layout; preview does not send to the S8.

No live streaming catalog, native track load, or executable extensions. **Next Up**
reports recommendations unavailable because there is no djaykit candidate contract.

### Editing an S8 mapping in djay Mapping

**Bridge preset** selects how the bridge turns physical controls into MIDI. It does
not rewrite a file or select anything inside djay. For example, a Browse knob routed
to DJ Rig sends no Browse MIDI, so changing the djay action cannot redirect that knob.
Use **Assignments** for panel buttons and for routing the knobs.

1. Open **djay Mapping…**. Compare the preset recommendation with **Last saved by
   djay**. This is a saved preference, not a reading of unsaved changes. If it says
   **Unknown**, macOS may have blocked access. Use **Choose djay Preferences…** to
   select djay’s own preferences file, or check **MIDI → Configure Kontrol S8 MIDI Full**
   in djay. DJ Rig reads the chosen file again when you refresh or save a mapping
   in this inspector session. It never writes to that preferences file.
2. Choose the **Installed Mapping File** under `~/Music/djay/MIDI Mappings/`. The
   editor reads files for `Kontrol S8 MIDI Full`, not the Controller Editor template.
   If you saved changes in djay, quit it and choose **Refresh Installed Files**.
3. Search for an input or action. Check the channel, message type and number. A single
   input can trigger several actions. Select the row and a replacement action. This
   changes what djay does with that input, not which messages the S8 bridge sends.
4. Stop the S8, unlock DJ Rig and quit djay before saving. Check the file and the old
   and new actions under **Review and Save…**. **Save Mapping** updates that file in
   place. The original goes to `~/Library/Application Support/DJRig/Mapping Backups/`.
   It does not change the copy inside the app.
5. Reopen djay and check the mapping selection. To undo, quit djay, keep a copy of
   the edited file elsewhere and restore the backup under the original filename.

### DJ Rig controls, shows and lock (#176)

These source changes include #177 and leave V1 unchanged. No packaged live or attended
S8, djay MIDI or Launchpad result is recorded for them. See the
[operator guide](user-guide.md#dj-rig-controls-shows-and-performance-lock).

- **Setup…** opens **Devices**, **Assignments**, **djay Mapping** and **Shows**.
  Shows store assignments and layouts, not the bridge preset, Browse-knob routing
  or djay's MIDI mapping. Only the bridge reads S8 input; optional Launchpad and DAW
  inputs must use distinct, selected external MIDI sources. DJ Rig refuses reserved
  bridge, NI and loopback sources. Assignment MIDI goes only to the `DJ Rig Controls`
  virtual source. DJ Rig installs no mapping for that source.
- **Devices and recovery (#179).** A selected source is not live until it sends a note
  or controller message. If a newly connected source sends nothing for 10 seconds,
  preflight reports that it **is present but sent nothing**. Absent, offline or reserved
  inputs are disconnected. Skipped roles do not count. **Deck data stopped updating**
  means the connected feed has gone stale. **Restore last working inputs** reselects
  sources that sent input before. DJ Rig does not guess between ambiguous matches.
  Each reconnected source must send fresh input. **Restart MIDI** reconnects the MIDI client,
  not the S8 bridge. Input settings are in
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
- **Compose a show (#180).** In **Shows**, save a reusable layer from the live or staged
  show. Pick **Layer kind** and **Layer name**, then **Save Layer**. Names use up to 29
  ASCII letters, digits, spaces, `.`, `_` or `-`, start with a letter or digit and
  cannot end with a space. Saving cannot overwrite a layer of the same kind and name.
  Compose in Rig → Venue → Profile → Workspace order. Later definitions replace earlier
  ones by ID; the last layout wins. The selected Profile and Workspace set those contexts.
- **Draft, promotion and restore (#180).** Set **Show name** and use
  **Preview Composition** to check assignment sources, overrides, conflicts and open
  equipment slots. Resolve blockers before **Stage Composition… → Stage**. Under
  **Staged preview**, use **Promote… → Confirm** to go live; staging alone does not. Under
  **Revisions**, use **Preview**, then **Restore… → Confirm**. This changes the show, not
  the app. Promotion and restore save the current live show first; a failed write leaves
  it and its history intact. The store keeps up to 50 known-good revisions and refuses
  damaged or incompatible ones without removing them.
- **Import and export (#180).** `.djrig` is one bounded `djrig-show/1` UTF-8 JSON
  file, not YAML or TOML. Import rejects unknown fields, invalid data and private paths,
  endpoints, secrets or machine IDs. Images must be small single PNG or JPEG assets
  without text metadata, EXIF/GPS, app metadata or trailing data. Do not include music
  or private data. Import stages a preview. Before promotion, map its slots to local S8,
  Launchpad or DAW roles and choose sources in **Devices**. Export saves the live show.
  Themes and visuals travel with the file but are not applied. Shows are stored in
  `~/Library/Application Support/DJRig/Shows/`. There is no sync or visual macro editor.
- **Performance Lock (#179).** **Lock performance** cancels armed Learn and prevents
  setup edits, Stop, manual recovery and djaykit retries, and MIDI restart. Controls,
  **Back to live**, show preview, export, audience blackout and confirmed Quit still
  work. **Start S8** can restart after a bridge fault with a valid installed mapping;
  while locked it cannot install or update one. Use **Unlock…** in **Devices** and
  confirm to change the setup. Relaunch starts unlocked. The separate `hardware.lock`
  lease prevents a second DJ Rig from claiming the S8; `hardware-state.json` tracks
  pending NI recovery.

### Audience output (#178)

Source in this fork, not yet on the S8 and not in a download. No display, receiver,
AirPlay or midnight result has been recorded. V1 is unchanged. The operator view is
[Audience output](user-guide.md#audience-output) and the unrun
[rehearsal plan](audience-rehearsal.md) (#187) covers one wireless feed.

- **Surfaces.** The private Audience sheet opens from DJ Rig and closes with Done.
  The separate, borderless public window shows only the public scene, never private
  controls or diagnostics.
- **Scenes.** Blackout, Now Playing, Countdown and Visual. Artwork and graphics are
  generated locally; there is no Syphon or ProjectMilkSyphon input.
- **Clock.** `AudienceClock` reads wall time against `AudienceSchedule`: a time zone ID
  and a measured latency in milliseconds. The target is local midnight on 1 January 2027
  in that zone. The cue is the target minus the latency, which is limited to 0-10000 ms,
  so a positive latency moves it earlier. Time comes from the system clock, not beats,
  the network or OSC. A per-target latch gives one celebration (30 seconds), whatever
  the mode, rearming, clock rollback or schedule change. A first look more than 2
  seconds after the cue, an expired target, an invalid zone or a target over 7 days
  away shows black. The countdown number therefore appears only in the last 7 days.
- **Display.** `AudienceOutput` lists `AudienceDestination`s (display ID and name).
  `open(display:)` with `nil` opens a windowed preview on the Mac. A display ID is
  accepted only for a safe secondary display; mirrored or ambiguous targets are rejected
  and the primary is never replaced. Nothing opens at launch, and the sheet labels a
  preview differently from real output. On display loss `onLoss` fires and the window
  blanks and closes before the surface can move to the primary display, with no
  automatic reconnect.
- **Arming.** **Arm display** arms the chosen display in any mode, and **Preview window**
  arms the Mac preview; nothing arms at launch. `locked` is injected by the integration
  from the Performance Lock. While it is on, arming and schedule changes are refused.
  Blackout, Resume and Stop stay available, and `shutdown()` closes the window.
- **Rehearse 35 min.** A private button, available from the armed state in countdown
  mode, time-shifts the countdown for rehearsal. It does not change the Mac clock. It
  ends black after one celebration, on display loss or on cancel, and is refused while
  the Performance Lock is on. After a latency change it must be started over explicitly.
- **Track.** The manager may be given the current track at any time; only publishing is
  gated. A title and artist reach the public scene only after the operator turns on a
  private opt-in to share them, and only for a track the integration reports as fresh,
  confirmed and playing. Disarming or a display loss revokes the opt-in. The scene reads
  no Accessibility or other source, and no machine or library path reaches the public
  side. The manager keeps its own time source, separate from the session.
- **Not touched.** The audio route, system settings, files, network and screen capture.
  The audience stays independent of the DJ Rig panels, controls and show files.

Open: no hardware, display or receiver result; no AirPlay discovery; a TV feed is never
required to perform.
