---
summary: "Playing a set with the Kontrol S8 and djay Pro through Kontrol S8 Bridge.app: setup, controls, screens, LEDs and limits, without MIDI knowledge."
type: procedure
issues: [19, 16, 141, 146, 147, 176, 178]
---

# Kontrol S8 user guide

This guide is for playing with the Traktor Kontrol S8 in djay Pro through the
`Kontrol S8 Bridge` menu-bar app. It needs no MIDI knowledge. The S4 MK3 has its
own [user guide](../user-guide.md).

The app is built from source in this fork; there is no published download yet. How to
build, sign and copy it to another Mac is in [the S8 app](app.md).

These set instructions are for V1. The separate [DJ Rig preview](#trying-dj-rig-010)
is not a replacement for your gig setup.

## What you need

- An Apple Silicon Mac with macOS 12 or later.
- djay Pro with PRO access; custom MIDI mappings need it.
- The S8, powered and connected by USB.
- Native Instruments' software for the S8: Controller Editor and NIHardwareAgent.
- `Kontrol S8 Bridge.app`, ideally in `/Applications`.

## One-time setup

1. Open the app. Its icon sits in the menu bar; there is no Dock icon.
2. If macOS says the app cannot be opened, open System Settings > Privacy & Security and
   choose Open Anyway, or see [transfer and first start](app.md#transfer-and-first-start).
3. With djay Pro open, follow the [safe S8 handoff](#safe-s8-handoff) and choose Start.
   macOS asks for Accessibility access: allow Kontrol S8 Bridge, then choose Start
   again. The app uses this access to read djay's decks and library for the screens,
   and to switch djay's sidebar.
4. The app copies its two mappings into djay's MIDI mappings folder. It asks you to
   restart djay Pro once so that djay sees them.
5. In djay's MIDI settings, choose the device `Kontrol S8 MIDI Full` and the mapping the
   app's menu names, for example `Kontrol S8 Bridge r9`.

## Start and finish a set

Before playing:

1. Connect the S8, open djay Pro and follow the [safe S8 handoff](#safe-s8-handoff).
2. Choose Start in the app's menu. The menu shows Running and names the mapping to use.
3. Move each fader and knob once. The first movement after start only tells the bridge
   where the control is.

When finished, choose Stop or Quit and [verify the NI setup returned](#safe-s8-handoff).

Settings in the menu change only while stopped:

- **Layout:** Default, or Evan for Evan's Hotcues and Slicer layout. Each layout has its
  own mapping in djay; pick the one the menu names.
- **Deck LEDs:** the S8's lights follow djay. On by default.
- **Panels:** the two screens show djay's library and track data. On by default.
- **Right Panel:** what the right screen shows: the selected track (Library) or one deck.
- **Start When the App Opens:** attempts Start at launch. Follow the same handoff first.

## Safe S8 handoff

Use this with DJ Rig, Kontrol S8 Bridge, the kit, and attended checks that stop
`NIHardwareAgent`. Controller Editor lost S8 pages after a run stopped the NI agent
while the editor was open. That handoff is the suspected cause, not a confirmed diagnosis
([#198](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/198)).

1. With `NIHardwareAgent` running, open Controller Editor and check that both S8 panels
   show the normal labels for your template. If anything looks wrong, stop before starting.
2. Save any changes in Controller Editor and quit it normally, before choosing Start
   or running the launcher or check. Do not force-quit it. Keep it closed throughout
   the run and until `NIHardwareAgent` has been restored.
3. If the S8 goes dark unexpectedly or prompts for a mode change, stop the run and restore
   `NIHardwareAgent` before reopening Controller Editor. Do not change the controller's mode.
4. Once the bridge is stopped, `NIHardwareAgent` is running again, and the app or
   launcher has confirmed recovery (if it reports recovery status), reopen Controller
   Editor. Confirm the normal labels, then check DECK selection on **both sides**:
   A ↔ C on the left and B ↔ D on the right. Stop if a label, page, or deck selection
   is wrong. Do not retry the bridge or change the template to work around it.

DJ Rig, Kontrol S8 Bridge and the kit distinguish saved control values and deck page
positions from template and mapping changes. If they report a configuration change
or pending recovery, keep Controller Editor closed and investigate the warning before
retrying. They do not replace your configuration with the backup.

## Controls (Default layout)

Each side controls one deck at a time. DECK switches the left side between A and C and
the right side between B and D. Hold SHIFT for the second function.

| Control        | Function                                | With SHIFT                     |
| -------------- | --------------------------------------- | ------------------------------ |
| PLAY           | Play / pause                            |                                |
| CUE            | Cue                                     | Jump to the start              |
| SYNC           | Sync                                    |                                |
| FLUX           | Slip mode                               | Reverse while held             |
| Loop encoder   | Turn: loop length; press: loop on / off | Turn: beat jump; press: reloop |
| Browse encoder | Turn: scroll the library; press: load   | Turn: move between sections    |
| BACK           | Switch library table                    | Switch back                    |
| EDIT           | Preview the selected track              |                                |
| FX SELECT      | Expand or shrink the library            |                                |
| Touchstrip     | Scratch                                 | Seek through the track         |
| Stem ON 1-4    | Mute a stem                             | Solo a stem                    |
| Stem faders    | Stem volumes                            |                                |

Pads: HOTCUE gives hot cues (SHIFT + pad clears one), SHIFT + HOTCUE gives held bounce
loops from 1/32 to 4 beats, FREEZE gives the Slicer, and REMIX the sampler. LOOP opens
djay's Looper view.

FX units: the FX buttons on each mixer channel choose which deck the left or right unit
works on. Buttons and dials 1-3 switch and adjust djay's three effect slots; button 4
switches the deck's effects on or off and dial 4 sets dry/wet.

Mixer: gain, EQ, filter, channel faders, crossfader and the mixer CUE buttons work in
djay. The tempo encoder changes the selected deck's tempo; pressing it resets it.
QUANTIZE toggles quantize. MAIN, BOOTH and the headphone controls set the S8's own audio
outputs.

See [all MIDI addresses](mapping.md). In [Evan r4](mapping-evan.md), CAPTURE sets
the downbeat on B only. The [test export](mapping-evan.md#capture-candidate) adds A.
Keep r4 selected for a set.

## Screens and screen buttons

With Panels on, the left screen shows the list in djay's sidebar. The right screen shows
the selected track, or one deck if Right Panel names it: title, artist, BPM, key, time
and, when the bridge has enough data, a waveform with cue markers.

**Legacy analysis** means the waveform and beat grid come from the older cache.
If it says **may be stale**, use djay's grid instead. With missing or unsupported
[djay Pro 6 analysis](deck-pages.md#analysis-file), the title and available times
still show without a waveform.

The buttons beside the screens switch djay's sidebar:

| Left screen button | Sidebar tab |
| ------------------ | ----------- |
| 2                  | Library     |
| 3                  | Queue       |
| 5                  | Match       |
| 6                  | History     |
| 7                  | Info        |

On the right screen, buttons 2 and 3 switch between Info and Related while the Info tab
is open. Turning any screen encoder moves the selection in the list; clockwise moves
down. Buttons 1 and 4 belong to Native Instruments and do nothing while the app runs.

## LEDs

With Deck LEDs on, PLAY, CUE, SYNC, FLUX, the loop ring, the FX and stem buttons, the
mixer CUE buttons and the pads follow djay. Hot cue pads take the cue point's colour. The
touchstrip shows track progress as a blue bar and your finger as an orange dot. VU meters
and the other mixer lights do not follow djay.

## Troubleshooting

| Problem                                       | What to do                                                                  |
| --------------------------------------------- | --------------------------------------------------------------------------- |
| The menu says Connect the Kontrol S8          | Check USB and power; exactly one S8 may be connected.                       |
| The menu asks to quit Traktor or Maschine     | Quit it; it would take the S8 from the app.                                 |
| The menu asks for Accessibility               | Allow Kontrol S8 Bridge in Privacy & Security > Accessibility, then Start.  |
| The S8 stays dark after Start                 | Stop and restore NI before reopening Controller Editor. Do not change mode. |
| djay does not react                           | Check djay's MIDI settings: `Kontrol S8 MIDI Full` and the named mapping.   |
| Controller Editor does not work after the set | Stop and follow [the safe handoff recovery steps](#safe-s8-handoff).        |

Open Run Log in the menu shows what happened in the current run.

## Limits

- The touchstrip registers broad scrubbing only.
- In the Default layout, CAPTURE has no visible result in djay. SNAP and MIC 2 are not assigned.
- The booth output was not checked.
- The app was checked on the development Mac only, not yet on a second Mac. See
  [app.md](app.md#verification) for what was checked.

## Trying DJ Rig 0.1.0

DJ Rig is a source preview with no published download. Keep V1 for sets and rollback.
Build 123 on a second Mac passed Stop, both PLAY LEDs and panels, and a Force Quit,
but not in a clean, toolchain-free setup. See [setup and transfer](app.md#dj-rig-010-v2).
Open `~/Applications/DJ Rig.app` and verify the build in the title bar.

- **Show example** runs on the Mac only. Opening DJ Rig or the example does not
  install mappings, stop NI or send anything to the S8.
- **Live:** pick A/C on the left and B/D on the right. Missing or stale data clears
  the track on both displays. **(EST.)** means djaykit inferred play or pause from
  movement. Title, time, MIDI controls and LED feedback still work.
- DJ Rig starts djaykit or uses a compatible service. In djay Pro, enable OSC under
  **Settings → Advanced** and send to `127.0.0.1:10000`. If titles are missing,
  even after loading the same track, restart OSC and wait for
  [fresh data](app.md#connect-live-deck-data). Never reload a playing deck.
- **Session details** shows age, generation and transport evidence for all four decks.
  A gap measures sampling, not display latency.
- **Panels off** means Mac only. For an approved run, open djay, quit V1 and other
  S8 owners, then follow the [safe handoff](#safe-s8-handoff). **Start S8** checks
  setup before confirmation. Confirming stops NI and starts MIDI, LEDs and both panels.
  DJ Rig installs only missing mappings. Select `Kontrol S8 MIDI Full` and your layout
  in djay.
- **Stop** or quit to finish. After an interruption, reopen DJ Rig and recover first.
  Wait for NI, then [verify both sides](#safe-s8-handoff) before using V1 or NI.

### Attended DJ Rig check

This clean second-Mac check is unrun, so never test at a gig. After the offline check,
record build, signature, mapping, labels and deck selection. Load distinct tracks on
A/B, choose **Back to live** and verify the feed. Attach expected images from panel
bytes to #175 and the PR. Get explicit approval to stop NI and send LEDs and panels,
and follow the [safe handoff](#safe-s8-handoff).

1. Run once for up to five minutes with the planned layout and mapping. Play and pause
   each side. Compare deck response, PLAY LEDs, titles and progress on both physical
   panels with djay and the live window.
2. Stop immediately on startup failure, wrong deck, dark or stale panel, unexpected
   LED, disconnect or lost control. Verify bridge exit and NI recovery, then reopen
   Controller Editor and check labels and selectors on both sides.
3. [Recover](app.md#start-stop-and-recover-dj-rig) before retrying. A forced interruption
   needs separate approval after clean rollback. Leave templates, USB mode and firmware
   alone. Record duration, recovery and MIDI, LED and panel results per side. Mark
   anything not observed as untested.

## DJ Rig panels, pages and browsing

This describes the independent panel pages in DJ Rig (V2, [#177]). The V1 screens above
are unchanged. Use the controls under each preview to change pages on the Mac without
starting the S8. These pages have not yet been checked on the S8. Keep V1 for sets.

[#177]: https://github.com/gootecks/S8-DJAY-BRIDGE/issues/177

### Pages

Each panel shows one page. The page strip at the top names them. There are seven:

| Page     | Shows                                                            |
| -------- | ---------------------------------------------------------------- |
| COACH    | Two decks side by side, with pair evidence (see below).          |
| DECK     | The deck the panel follows: title, artist and honest progress.   |
| BROWSE   | A local copy of djay's library, history and playlists.           |
| UP NEXT  | Your own list of tracks to play next.                            |
| REQUESTS | Your own list of requested tracks.                               |
| PARKING  | Your own list of tracks set aside.                               |
| NEXT UP  | Recommendations. Empty: no djaykit candidates are connected yet. |

DECK is the page every deck shows until you choose another. The page you pick is
remembered per deck, so A and C can show different pages on the left panel.

The display buttons page the panels. They do so only when the bridge reports its
controls to DJ Rig, which the standard launch does not; that is native mode (below).

| Button | Effect                                             |
| ------ | -------------------------------------------------- |
| 2, 3   | Direct pages: COACH, DECK                          |
| 6, 7   | Direct pages: BROWSE, UP NEXT                      |
| 5, 8   | Previous and next page, wrapping around all seven  |
| 1, 4   | Native Instruments' colour and template; no change |

Pages can always be chosen with the page menu in the window.

Only four pages have a direct button. REQUESTS, PARKING and NEXT UP are reached with
the arrows or the page menu in the window. Choosing a page ends a temporary overlay.

### Follow or pin

By default each panel follows the physical selector: A or C on the left, B or D on the
right. Switching the selector never moves, starts, stops or reloads a track. The
selector report comes from the bridge only in native mode; otherwise the left panel
shows deck A and the right deck B until you pin a deck in the window.

The workspace bar under each panel in the window has these controls:

- **Follow / Deck** pins the panel to its current deck, or goes back to following the
  selector. The deck pin is remembered after a restart.
- **Page menu** shows the current page and picks another. **Pin page** keeps the page
  while the deck changes; a pinned page also refuses automatic overlays.
- **Link both panels** is off by default. When on, choosing a page on one panel also
  chooses it on the other. Decks stay independent.
- **Expand** shows the browser on both panels. **Restore** brings back each panel's
  previous page, and **close** (x) ends one overlay.
- With a list page shown, a compact search field and an options popover.

### Coach

COACH compares A (left) and B (right), regardless of which decks the panels follow.
With tags on both tracks it shows the BPM gap or the Camelot key relationship from
this panel to its partner. The live V2 feed lacks those tags. Coach leaves comparisons
unavailable and never guesses audibility or phrase alignment. DECK keeps a partner footer.

### Browsing

Each panel has its own browser, so searching on the left does not move the right. The
three lists (Up Next, Requests, Parking) are shared by both panels and kept on this Mac.
They are your notes; nothing in them is sent to djay.

- **Local** (default): a read-only copy of djay's library, history and playlists, read in
  the background. Search, sort and filter are kept per source. The panel shows the source
  name, the row count, **Browse only**, and how many playlist items are missing from the
  library copy.
- **Linked**: optional. It follows djay's sidebar or, when it has focus, djay's main
  list. It needs Accessibility access for DJ Rig and a visible, open list in djay;
  without them the panel says why and local browsing keeps working. It reads djay only
  while the BROWSE page is shown. Turning the screen encoder or Browse encoder moves
  the highlight at once and djay catches up in batches. There is no stable row identity
  in djay, so a linked highlight is a position, not a recording.
- Duplicate titles keep separate rows. After a search, a reload or a missing row, the
  highlight returns to the same row, or the nearest one.

**Nothing here loads a track.** Browsing is browse-only until the load of the exact
displayed recording on a named deck is proven ([#160]). Queue rows are added from the
options popover.

[#160]: https://github.com/gootecks/S8-DJAY-BRIDGE/issues/160

### Native mode

Native mode is off by default and is a saved preference. When on, DJ Rig starts the
bridge with `--app-events --s8-rig-controls`; the standard launch is unchanged.
Change this option before starting the S8 and confirm the change when prompted.

- Off: the S8 works as before. The Browse encoders and their presses go to djay as MIDI,
  and Browse can load a track in djay as it does today.
- On: the Browse encoders and their presses, shifted or not, go to DJ Rig instead and
  send no MIDI. **Browse suppresses load**: turning Browse moves the panel highlight, and
  a press only closes an overlay and returns to the page below it. Nothing loads. Other
  controls and the mapping are unchanged.
- In native mode, turning Browse on a panel that is not showing a list opens BROWSE as a
  temporary overlay, unless that panel's page is pinned.

Native mode needs the S8 run through DJ Rig. Changing it applies at the next **Start S8**.

Screen controls, native mode only: display buttons page as above, the first screen
encoder moves the list highlight a row per detent, and so does the Browse encoder. A
Browse press closes the overlay and never loads. Other screen encoders do nothing here.

### Layouts: edit, preview and share

The page layout sheet moves the main and footer regions, sets the accent colour and shows
the page the way the panel draws it, with optional simulated partner data. It checks the
layout as you edit: a region may not overlap, leave the safe area or shrink below its
minimum. **Apply** is disabled while a problem remains. Nothing reaches the S8 from the
sheet. Choose Base, Left or Right to edit: Left and Right start as the base, the first
change gives that side its own layout, and **Remove override** returns it to Base. Layouts
export and import as JSON, including per-side layouts, requirements and the name; the
format and checks are in [DESIGN.md](DESIGN.md). An import is applied whole or not at all,
and says what is wrong.

### Panel limits

- No loading from Browse, Up Next, Requests, Parking or Next Up.
- No Apple Music, SoundCloud or other streaming catalog. Linked browsing shows whatever
  djay shows in its open list, as read through Accessibility, and a live service result
  is never cached as a library.
- Next Up has no candidates until djaykit supplies them.
- A layout file moves two regions and sets one colour for both panels or for each side.
  It cannot add widgets, run code or change controls.

## DJ Rig controls, shows and Performance Lock

This describes the control layer in DJ Rig (V2, [#176]), with the panel pages from [#177]
already integrated. It is not yet on the S8: no S8 button, encoder, LED, MIDI or hardware
result has been recorded for it. V1 is unchanged. Keep V1 for sets.

[#176]: https://github.com/gootecks/S8-DJAY-BRIDGE/issues/176

Choose **Setup…** in the DJ Rig window. Its tabs are **Devices** (preflight, inputs, Lock),
**Assignments** (Learn, edit, stage) and **Shows** (import, export, promote, restore).

### Which controls DJ Rig reads

S8 controls count only when the S8 runs through DJ Rig in [native mode](#native-mode);
otherwise S8 assignments do nothing. External MIDI comes from the inputs you choose on the
Devices tab, notes and controller changes only. DJ Rig never reads an input named
`kontrol`, `traktor`, `native instruments`, `nihardware`, `s8 bridge` or `dj rig controls`.
Learn and the files name controls `left.button.N` (display buttons 1-8), `left.encoder.N`,
`left.browse`, `left.press`, `left.deck` and, for MIDI, `midi.CH.note.N` or `midi.CH.cc.N`
(`CH` 1-16, `N` 0-127). Use `right` for the right side.

### Preflight on the Devices tab

Choose an input for **Launchpad (optional)** and for **DAW / MIDI input**; one input cannot
serve both. DJ Rig opens only those inputs, never the S8 or Native Instruments software.
Each role reports Not selected, Not available, Connected waiting, Present but sent nothing
(silent for 10 seconds) or Sending input. Only Sending input is evidence.

A silent device or a djaykit problem is a warning; controls keep working. The summary
reads Ready, Checking inputs, Partly working or Nothing responding.

**Restore last working inputs** selects the saved inputs again; **Restart MIDI** reopens
the client.

DJ Rig also opens one virtual MIDI source, `DJ Rig Controls`. Assigned MIDI output goes
there only, never to the S8 or back into a chosen input. DJ Rig installs no djay mapping
for it, and none has been tried with djay.

### Assignments: Learn, form and rules

On the Assignments tab, **Learn** waits for the next press or encoder turn on the S8 or the
chosen MIDI input and fills in the open assignment, or opens a new one. The deck selector
is not learned. Learn ends on Cancel Learn, Save, Stage or leaving the tab.

Each assignment has a scope plus a native action, a MIDI output or both:

- **Scope.** The first match wins, in this order: modifier, page, workspace, profile,
  device. Inside one scope an exact match beats `*`. A modifier scope is active while a
  control assigned `modifier:NAME` is held.
- **Native action.** `nextPage`, `previousPage`, `close`, `coach`, `deck`, `browser`,
  `upNext`, `requests`, `parkingLot`, `queue`, `move`, `macro:ID` or `modifier:NAME`. Page
  actions only move a panel and never load a track.
- **MIDI out.** `midi.CH.note.N` or `midi.CH.cc.N`.

Give a native action, MIDI out or both. An unassigned S8 control behaves as before. The
deck selector always reaches the panels.

Display buttons 1 and 4 and the deck selector are protected and need **Override protected
function**. Two assignments with the same control, scope and match are refused.

**Stage** puts your edits in a preview without touching the live show. Quitting or
stopping DJ Rig's controls releases everything held.

### Macros

A macro is a short list of steps started by `macro:ID`. It comes from a show file; the
window has no macro editor.

Use `send` for one MIDI event, `hold` until release or `native` for an app action.
A `delay` lasts up to 10 seconds. A `wait` ends on a condition or timeout.
Use `branch` to choose `then` or `otherwise`. A `call` runs another macro, up to 4 deep.

A condition is `playing` or `paused` for deck 1-4, or `page`, `workspace` or `profile`
equal to a name. Play state counts only while djaykit data is fresh; otherwise both are
false. A macro runs once at a time, within 15 seconds by default, and releases what it
holds on timeout, failure or cancel.

### Show files

A show is one local record of assignments, macros, layout, equipment, themes, visuals and
assets, exported as a `.djrig` JSON file (schema `djrig-show/1`, version 1). YAML and TOML
are not read. Unknown keys and newer versions are refused, with nothing half applied.

- **Keys.** `schema`, `version`, `name` and each binding's `id`, `control`, `scope`,
  `match` and `protectedOverride` are required, plus `native`, `midi` or both. `layout`
  takes a `rig-layout/1` document ([DESIGN.md](DESIGN.md)).
- **Inheritance.** `base` holds earlier records, at most 3 deep and 16; later ones win.
- **Limits.** 1.5 MiB per file, 512 assignments, 128 macros, 32 equipment slots and 16
  PNG or JPEG assets of at most 256 KiB each.
- **Contents.** Equipment slots are logical names. A show holds no device IDs, secrets,
  file paths or music. Themes, visuals and assets are stored but not yet applied.

On the Shows tab:

1. **Import…** checks a file and stages it as a preview; the live show does not change.
   Read the effective assignments and conflicts before you promote.
2. Map unfamiliar equipment slots to `s8`, `launchpad` or `daw` with **Apply Mapping…**.
   These are roles; pick the actual MIDI inputs on the Devices tab.
3. **Promote…** makes the staged show live after you confirm, saving the old one as a
   revision. **Discard…** drops the preview.
4. **Restore…** makes a saved revision live, saving the current show first. A revision
   from a newer DJ Rig is refused.
5. **Export…** writes the live show, even while locked.

Files are in `~/Library/Application Support/DJRig/Shows/`; the newest 50 revisions are
kept. If the live file cannot be read, an empty show runs until you restore a revision.

### Performance Lock

Lock the rig once it works; it unlocks on each launch. Choose **Lock performance** in the
main window, or **Lock for performance** on the Devices tab.

While locked, controls and **Start S8** keep working, because that is how a crashed bridge
comes back. Stop, S8 layout, Browse mode, Layout Studio, input choice, Learn, assignment
edits, show import, promotion and restore, and retry actions are paused. Export stays
available. Unlocking asks you to confirm, and so does quitting while locked.

### Recovery

- **An input is silent or missing.** Check the cable, hub and device mode, then press a
  pad. Unlock first to pick another input. A show that did not load: restore a revision.
- **Hardware recovery.** The [recovery steps](app.md#start-stop-and-recover-dj-rig) are
  unchanged. Retrying needs an unlock.

Limits: see [DJ Rig controls, shows and lock](app.md#dj-rig-controls-shows-and-lock-176).

## Audience output

Private audience control (#178), built from source and not yet on the S8. No display,
receiver or midnight result is recorded. Keep V1 for sets and never depend on video. See
the unrun [rehearsal plan](audience-rehearsal.md) and [notes](app.md#audience-output-178).

Choose **Audience…**; **Done** closes the sheet. The audience sees only a separate black
window with no title or chrome, never the laptop screen.

- **Display.** Make the TV a separate extended display in macOS Displays, not a mirror,
  and choose it by name. Mirrored, unclear or primary targets are refused. With none
  chosen, **Preview window** shows a Mac window marked as a preview, not actual output.
- **Arm display.** Arms the chosen display in any mode, on your click only. Performance
  Lock blocks arming and schedule changes, never Blackout, Resume or Stop.
- **Blackout.** Cuts the picture to black without stopping the countdown. Choose
  **Resume scene** to show the current scene again. Check the picture in the preview
  or on the display, not just the message on the laptop.
- **Countdown.** Follows venue wall time to local midnight on 1 January 2027, minus the
  measured display delay in ms. It gives one celebration, then black; a bad zone is black.
  **Rehearse 35 min** time-shifts it once from armed, without changing the Mac clock.
- **Now Playing.** Off until you share titles and artists; then only a fresh, confirmed,
  playing track shows. Disarming or losing the display revokes sharing and closes output.
