---
summary: "Kontrol S8 Bridge.app, the S8 menu-bar app: packaging decision, build, signing, transfer, first start and limits."
type: procedure
issues: [16, 17, 18, 19, 176, 177, 184]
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

`Kontrol S8 Bridge.app` runs the S8 with djay Pro from the menu bar. It does what the
[kit](kit.md) launcher does, without Terminal: checks, mappings, NIHardwareAgent stop,
`S8Host` with the bridge, and the agent's restore on every way out.

Starting a run stops NIHardwareAgent and sends screen frames and, with deck LEDs on, LED
reports to the S8. On this Mac both need the user's go-ahead (see _Approvals_ in
`AGENTS.md`).

## Packaging decision

The S8 gets its own bundle; the S4 MK3 app stays as upstream builds it
([#18](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/18)).

- One app for both would put S8 code into upstream's `macos/S4BridgeApp.swift`,
  `BridgeController` and `build-app.sh`, and make every merge from upstream harder. The S8
  side shares no settings with the S4 side: no jog, motor or S4 screens.
- The S8 app is fork-owned: `macos/S8App/`, `macos/S8AppTests/` and
  `docs/s8/app-build.sh`. It reuses `S8Host` and the same Rust bridge binary.
- Names: bundle `Kontrol S8 Bridge.app`, bundle ID `com.gootecks.kontrol-s8-bridge`,
  executable `S8App`. The app has its own version, `0.1.0` in `macos/S8App/Info.plist`.
  The build number is the commit count and `S8BridgeCommit` names the commit.

So the S4 parts of [#17](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/17)
(profile switch and hidden S4 settings in the S4 app) are not needed: each app runs one
profile.

## Contents

| Path in `Contents/`           | Source                                   |
| ----------------------------- | ---------------------------------------- |
| `MacOS/S8App`                 | `macos/S8App`, the menu-bar app.         |
| `MacOS/S8Host`                | Release build of `macos/S8Host`.         |
| `MacOS/s4mk3-hid-midi-bridge` | Release build of the Rust bridge.        |
| `Resources/Mappings/`         | Checked Default r9 and Evan r4 mappings. |
| `Resources/AppIcon.icns`      | `macos/Assets/AppIcon.png`.              |

## Build

```sh
mise run s8:app
```

It sends nothing. Output: `dist/Kontrol S8 Bridge <commit>/Kontrol S8 Bridge.app` and
`dist/Kontrol S8 Bridge <commit>.zip`. `<commit>` ends in `-dirty` when tracked files have
uncommitted changes. The build stops when that output exists, or when the generated
Default mapping differs from its newest frozen revision in [mappings](mappings/README.md).
Both app builds copy checked Evan r4, not the
[CAPTURE candidate](mapping-evan.md#capture-candidate).

### Signing

`S8_APP_SIGN_IDENTITY` names the codesign identity. Unset, the script takes the first
`Developer ID Application` identity in the keychain, then `Apple Development`, then signs
ad hoc. It prints the identity it used.

- **Apple Development** (what this Mac has today): signed by the team, but Gatekeeper
  rejects it on another Mac. The other Mac needs the quarantine step below once.
- **Developer ID Application**: the script adds the hardened runtime and a timestamp. With
  `S8_APP_NOTARY_PROFILE` set to a `notarytool` keychain profile it notarizes the zip and
  staples the app. The app then opens on any Mac without extra steps.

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
2. Copies both mappings into `~/Music/djay/MIDI Mappings/` when they are missing. It never
   overwrites a file. After a copy with djay Pro open it asks before going on.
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

On a second Mac, build 123 passed a normal Stop, both PLAY LEDs, both panels and
Force Quit. A clean transfer without developer tools and the combined hardware
check are still open.

### Build, transfer and open DJ Rig

On the build Mac, set `DJAYKIT_SOURCE` to a local copy of
[the pinned djaykit source](https://github.com/prime-optimal/djaykit/tree/6395b4298cfc578a5d15ed345f0e5b70ffbd147c).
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

The live window shows one deck per side: A or C on the left and B or D on the right.
It shows the source and observation age for each deck separately. The window and
both running S8 panels show a neutral deck when that deck's data is missing or stale.
**Back to live** and **Start S8** don't make old data fresh again.

### Connect live deck data

DJ Rig uses one subscription to one local djaykit producer: `deck-state/2` at
`ws://127.0.0.1:10002/v2`. It starts its bundled service when both ports are free.
If a compatible service already runs, DJ Rig uses it and leaves it running on quit.
A different app using the ports can block startup. Quit that app only if you own it.

In djay Pro, open **Settings → Advanced → Enable OSC**. Send to `127.0.0.1` on
port `10000`. Load a different track on each side. **Connected** describes the
service, not the decks. If **No telemetry** persists, stop and start OSC in djay
so it resends the loaded tracks. After OSC is restored, wait for fresh metadata.
Never reload a playing deck to force it.

Reloading the same track can leave a deck with timing but no title. djay can send
the unload, duration and load without repeating the title or artist. DJ Rig clears
old track details on unload rather than showing a previous track.

Expand **Recover track titles** under **djaykit service**. Leave it open to watch
all four decks, including those not on the panels. A missing title is different
from a deck waiting for data. Check playback in djay, not just in DJ Rig.

Outside a set, with playback stopped, turn **Enable OSC** off and back on in djay.
This interrupts data for all decks. DJ Rig does not change the setting for you.
Compare each fresh title with djay. A title on another deck is not a match.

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
on the linked issue with the commit, version, build and both track titles. Link that
comment in the PR. Do not open or mark the PR ready without that evidence. A replay,
a panel preview or a picture from another commit does not count.

### Start, stop and recover DJ Rig

Open djay Pro with PRO access and connect one S8. Quit V1 and any other app or test
tool that might claim the S8. Follow the [safe S8 handoff](user-guide.md#safe-s8-handoff),
including saving and quitting Controller Editor normally, before choosing **Start S8**.
Pick Default or Evan. DJ Rig checks the setup before asking to take control.

DJ Rig recognizes the App Store edition of djay.
The setup check does not install mappings, stop NIHardwareAgent
or send anything to the S8.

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

Source on the #177 branch, not yet on the S8 and not in a build you can download. The
operator view is [DJ Rig panels](user-guide.md#dj-rig-panels-pages-and-browsing); the
layout format is [DESIGN.md](DESIGN.md).

- **Workspace.** `RigWorkspace` keeps a left (A/C) and a right (B/D) surface. Each has a
  followed or pinned deck, a pinned page, a page remembered per deck and a temporary
  overlay. The shown page is the overlay, else the pinned page, else the deck's page, else
  DECK. The deck pin is stored in preferences. Selecting a deck or page never loads a
  track and sends no hardware command.
- **Pages.** Coach, Deck, Browse, Up Next, Requests, Parking and Next Up. Display buttons
  2, 3, 6 and 7 pick the first four directly; 5 and 8 step through all seven and wrap.
  Buttons 1 and 4 stay with Native Instruments. Coach draws the fixed pair A and B, and
  only the BPM gap and key match when both decks report them.
- **Panel controls.** DJ Rig always passes `--app-events --s8-rig-controls` for
  `S8_CONTROL` display events and `S8_RIG deck` reports. It also passes `--s8-rig-browse`
  with `none` (default), `left` or `right`. Only the chosen knob sends `S8_RIG browse`
  and `press` events instead of MIDI, including with Shift held. The other knob keeps
  its preset's MIDI. Older CLI callers that pass `--s8-rig-controls` alone still take
  both knobs. DJ Rig never requests that combination.
  Press the DJ Rig knob to undo an expansion, close an overlay or return from an
  unpinned Browse page to Deck. It never loads a track.
- **Browsing.** Each panel owns a `RigBrowser`: a read-only snapshot of djay's library
  database, loaded off the main thread, with search, sort and filter kept per source and a
  cursor that returns to the same row id. Up Next, Requests and Parking are one shared,
  local list set; djay never sees them. The optional linked source reads djay's sidebar or
  focused main list through Accessibility without prompting, selects rows only, and polls
  only while Browse is shown. It never presses or loads a row, and it has no row identity
  beyond position. Without Accessibility access it reports so and local browsing remains.
- **Layout composer.** A sheet edits a draft layout over a rendered preview and imports or
  exports `rig-layout/1` JSON, validated whole before anything is applied. A Base, Left
  and Right selector edits the base and the per-side overrides; Remove override returns a
  side to Base. Requirements, the name and untouched surfaces are kept on Apply and Export.

The lists cannot load tracks. Next Up has no source and Coach shows pair evidence only.
There are no streaming catalogs, agent-written layout edits or executable extensions.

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

Source on the #176 branch, with #177 integrated. Not yet on the S8 and not in a build you
can download. No S8, djay MIDI or Launchpad result has been recorded. V1 is unchanged. The
operator view is
[DJ Rig controls, shows and Performance Lock](user-guide.md#dj-rig-controls-shows-and-performance-lock).

- **Setup sheet.** **Setup…** opens `PerformanceSetup` with Devices (`PreflightView`),
  Assignments (`AssignmentView`), djay Mapping (`S8MappingView`) and Shows (`ShowView`).
  The bridge preset (`DJRig.layout`) and Browse routing are app preferences. A show
  stores button assignments and page layouts, not djay's mapping or the bridge preset.
- **Preflight monitor.** `RigPreflightMonitor` is named for its first job. It also holds
  the Performance Lock and owns the CoreMIDI client, so it is the one place that connects
  inputs and sends output. `RigCoreMIDI` opens a client, one input port and one virtual
  source, `DJ Rig Controls`. Inputs connect read-only to sources the user picked. A source
  whose name contains `kontrol`, `traktor`, `native instruments`, `nihardware`,
  `s8 bridge` or `dj rig controls` is refused. The virtual source is the only output. The
  app installs no djay mapping for it.
- **Evidence, not enumeration.** Each role, `launchpad` (optional) and `daw`, is `live`
  only after a note or controller message arrives from its selected source. Connected with
  no message for 10 seconds is `silent`, a warning. Selected but absent, offline or
  reserved is `disconnected`. Deck data from djaykit is `stale` after 8 seconds without an
  update. The level is Ready, Checking inputs, Partly working or Nothing responding.
  Skipped items do not count. Choices and last-working inputs are saved in
  `~/Library/Application Support/DJ Rig/preflight.json`.
- **Control routing.** `RigControls` takes bridge control lines and the monitor's MIDI
  input. Both become one canonical name: `left.button.N`, `left.encoder.N`, `left.browse`,
  `left.press`, `left.deck`, or `midi.CH.note.N` and `midi.CH.cc.N`. Only a knob routed
  to DJ Rig is available to Learn or assignments. Unbound S8 events reach `RigWorkspace`.
  Unbound external MIDI is ignored.
- **Resolution.** `RigResolver` picks the first match in the order modifier, page,
  workspace, profile, device, then exact match before `*`, then declaration order.
  Buttons 1 and 4 stay with NI. The deck selector needs `protectedOverride`. `RigDispatcher`
  records what each held control started, so a release undoes only that. It ignores a
  repeated down and counts holds per MIDI address. Learn takes the next press once,
  swallows its release, and is refused while locked.
- **Macros.** `RigMacroRunner` runs one instance per macro id. Steps are `send`, `hold`,
  `native`, `delay`, `wait`, `branch` and `call`, with the limits in `RigMacroLimits`.
  Conditions use `PerformanceEvidence`: playing or paused counts only for a live, fresh,
  observed deck, and anything else is false. A timeout, failure, cancel or quit releases
  what the macro still holds.
- **Show file.** `ShowDocument` is `djrig-show/1`, format version 1, in one JSON `.djrig`
  file, read through `ShowArchive` with unknown keys rejected and the limits in
  `ShowLimits`. The format has no YAML or TOML reader. Themes, visuals and assets are
  stored and exported but not applied. `ShowDocument.effective` merges `base` records
  first. Device bindings use `s8`, `launchpad`, `daw` or a declared slot.
- **Staging and promotion.** `RigShows` keeps `active` (live) and `staged`. Import and
  Stage only write a preview. `promote()` and `restore(revision:)` save the current live
  show as a revision first, write `live.json`, and only then change memory and call
  `onPromote`. A failed write rolls the new revision back. Files are in
  `~/Library/Application Support/DJRig/Shows/`: `live.json`, `staged.json`,
  `staged-unresolved.json` and `revisions/NNNNNN.json`, newest 50. A revision from a newer
  format is refused. Map imported slots to local roles on the Shows tab. Roles refer to
  inputs, not serial numbers. Choose the actual MIDI sources on the Devices tab.
- **Lock.** `locked` is memory only and starts off. `RigShows`, `AssignmentModel`,
  `RigControls.beginLearn`, `RigPreflightMonitor` and `RigModel` read it live. It blocks
  Stop, bridge preset, Browse routing, mapping edits, Layout Studio, the example,
  input choice, MIDI restart, Learn, assignment and show edits, recovery retry and
  djaykit retry. It does not block
  controls, **Start S8**, export or locking. Unlock asks for confirmation on the Devices
  tab. Quit asks first while locked. `RigModel.shutdown` still calls `controls.cancel()`,
  stops the monitor and recovers NIHardwareAgent.
- **Hardware lease.** Separate from the Performance Lock. `RigFileLease` takes `flock` on
  `~/Library/Application Support/DJ Rig/hardware.lock`, so a second DJ Rig, or a copy of
  the bundle, cannot start the S8. Pending recovery is kept in `hardware-state.json`.

Not built: a macro editor, YAML or TOML files, themes or visuals on the panels,
scheduled automations, optional sync and any S8 hardware check.

Limits of the controls layer: nothing ran against the S8, djay's MIDI input or a real
Launchpad. There is no macro editor, no YAML or TOML and
no theme or visual playback. V1 has none of this.

### Audience output (#178)

Source in this fork, not yet on the S8 and not in a download. No display, receiver,
AirPlay or midnight result has been recorded. V1 is unchanged. The operator view is
[Audience output](user-guide.md#audience-output) and the unrun
[rehearsal plan](audience-rehearsal.md) (#187) covers one wireless feed.

- **Surfaces.** The private operator sheet, `AudienceView`, opens from the DJ Rig window
  and closes with Done. The audience gets a separate black `NSWindow` with no title or
  chrome whose content is `PublicCanvas`. `PublicCanvas` takes only a `PublicScene`, so
  it has no diagnostics, no private model and no simulation controls.
- **Scenes.** `AudienceMode` is Blackout, Now Playing, Countdown or Visual. The
  `PublicScene` it yields is blackout, now playing (with an optional `PublicTrack` of
  title and artist), a countdown number, the celebration or the visual scene. Artwork is
  generated; nothing is fetched and no image path is carried. Visual draws native Swift
  graphics off the main thread. There is no Syphon or ProjectMilkSyphon input, and none
  is implied.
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
