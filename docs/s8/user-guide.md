---
summary: "Playing a set with the Kontrol S8 and djay Pro through Kontrol S8 Bridge.app: setup, controls, screens, LEDs and limits, without MIDI knowledge."
type: procedure
issues: [19, 16, 101, 141, 146, 147, 149, 160, 162, 168, 176, 177, 178, 179, 186, 223]
---

# Kontrol S8 user guide

This guide is for playing with the Traktor Kontrol S8 in djay Pro through the
`Kontrol S8 Bridge` menu-bar app. It needs no MIDI knowledge. The S4 MK3 has its
own [user guide](../user-guide.md).

The app is built from source in this fork; there is no published download yet. How to
build, sign and copy it to another Mac is in [the S8 app](app.md).

These set instructions are for V1. The separate [DJ Rig preview](#trying-dj-rig-010)
is not a replacement for your gig setup.

<?toc
max-level: 2
?>

- [What you need](#what-you-need)
- [One-time setup](#one-time-setup)
- [Start and finish a set](#start-and-finish-a-set)
- [Safe S8 handoff](#safe-s8-handoff)
- [Controls (Default layout)](#controls-default-layout)
- [Screens and screen buttons](#screens-and-screen-buttons)
- [LEDs](#leds)
- [Troubleshooting](#troubleshooting)
- [Limits](#limits)
- [Trying DJ Rig 0.1.0](#trying-dj-rig-010)
- [DJ Rig panels, pages and browsing](#dj-rig-panels-pages-and-browsing)
- [DJ Rig controls, shows and Performance Lock](#dj-rig-controls-shows-and-performance-lock)
- [Audience output](#audience-output)

<?/toc?>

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
   Allow Accessibility access for the screens and sidebar, then choose Start again.
4. Allow the app to move old Evan files to a backup if asked. Restart djay after install.
5. In djay's MIDI settings, choose `Kontrol S8 MIDI Full` and the mapping the menu names:
   `Kontrol S8 Bridge r9` or `Kontrol S8 Bridge Evan r5`.
   To roll back, [select Evan r4](mapping-evan.md#capture). Keep only one Evan version
   in djay's mapping folder: both use the same ID.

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

See [all MIDI addresses](mapping.md). In [Evan r5](mapping-evan.md#capture),
press CAPTURE to set the downbeat on deck A or B. Only the selected deck changes.
On C and D, CAPTURE does nothing.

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
- **Live:** missing or stale data clears the affected track from the panels.
  **(EST.)** means play or pause was inferred from movement. An unavailable deck
  feed does not disable MIDI controls or LED feedback.
- DJ Rig starts djaykit or uses a compatible service. In djay Pro, enable OSC under
  **Settings → Advanced** and send to `127.0.0.1:10000`.
- In **djaykit service**, **Automatically refresh missing titles at startup** is a
  saved preference, off by default. Turn it on only for stopped setup. On launch, DJ
  Rig can restart the enabled local OSC sender once, within the first 30 seconds.
  It needs fresh, stable evidence that A–D are stopped, its own bundled receiver,
  live mode, an unlocked rig and the S8 stopped. The restart interrupts all four
  decks' data briefly. It never restarts another receiver.
- If titles stay missing, follow **Recover track titles**. Outside a set, check all
  four decks in djay, including hidden ones. With the decks and S8 stopped, unlock,
  choose **Refresh titles…** and confirm **All stopped — refresh** if offered.
  If the feed is silent or DJ Rig can't reach djay's settings, use the
  [manual OSC steps](app.md#connect-live-deck-data). Check each deck for a fresh
  displayed title; a restart alone doesn't prove recovery. Never reload a playing deck.
- **Session details** shows age, generation and transport evidence for all four decks.
  A gap measures sampling, not display latency.
- **Panels off** means Mac only. For an approved run, open djay, quit V1 and other
  S8 owners, then follow the [safe handoff](#safe-s8-handoff). **Start S8** checks
  setup before confirmation. Confirming stops NI and starts MIDI, LEDs and both panels.
  DJ Rig installs only missing mappings. **Bridge preset** chooses the MIDI messages
  the bridge sends. It does not change what djay has selected. In djay, choose
  `Kontrol S8 MIDI Full` and the matching mapping: Default r9 or Evan r5.
- Unlock if needed, then choose **Stop** to finish. After an interruption, reopen
  DJ Rig and recover first. Wait for NI, then [verify both sides](#safe-s8-handoff)
  before using V1 or NI.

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

These steps are for the DJ Rig V2 source preview ([#177]), not the V1 screens above.
Try them on the Mac without **Start S8**. The changes have not been checked on the
S8; keep V1 for sets.

[#177]: https://github.com/gootecks/S8-DJAY-BRIDGE/issues/177

### Pages

Use the menu under each preview to pick its page. Start with **DECK** for title,
time and progress or **COACH** to compare tracks. To browse without covering Coach,
put **BROWSE** on just the other panel. **UP NEXT**, **REQUESTS** and **PARKING** are
your local lists. **NEXT UP** is a separate, browse-only view of djaykit's offline
candidates, not your queue and not a live catalog.

For an approved **Start S8** run, the default display buttons are the same on both
panels. Count 1–4 down the left edge and 5–8 down the right.

| Button | Effect                                             |
| ------ | -------------------------------------------------- |
| 2, 3   | Open COACH or DECK                                 |
| 6, 7   | Open BROWSE or UP NEXT                             |
| 5, 8   | Step to the previous or next page, with wraparound |
| 1, 4   | Reserved for Native Instruments                    |

### Follow or pin

The left panel follows A/C and the right follows B/D when the physical selectors
are reporting. Select a deck letter above a preview to pin that panel to the deck
without changing playback. Click the pin under the preview to follow the selector
again. A deck pin survives a restart.

A page choice is remembered for that deck. Use **Pin page** in the page menu to
keep the same page across deck changes and prevent automatic Browse overlays.
**Link both panels** mirrors page choices, not deck choices or browser positions.

Use the expand icon under a preview to show its list page on both panels (or
**BROWSE** if it wasn't on a list). **Restore** brings back both panels' prior
views, including their list sources, highlights and scroll positions. This does not
undo requests you saved or pause playback. The **×** closes a temporary view; in
an expansion it restores both.

To switch pages with playback, open **Layout Studio… → Page**, choose **Left** or
**Right**, and enable **Automatic Deck / Coach** for that side. Choose a page for
**When idle** and **When playing**, then **Apply**. In the panel's page menu, turn
off **Pin page** and choose **Automatic** to clear a manual choice for the current
deck. The rule needs a fresh, loaded deck with known play or pause; otherwise the
automatic page is **DECK**. A temporary view still takes priority until you close it.

### Browsing

1. In **BROWSE → Browser options** (sliders) **→ Source**, pick **Library**, **History**,
   a playlist or a view below. **Reload library** after edits or reconnecting a drive.
2. **Search** previews title, artist, album or genre. In **Browser options**, use
   **Sort**, BPM range, **Key**, **Genre** or **Clear filters**. Return or **Apply**
   keeps changes. Esc in Search or **Cancel** restores the source, options, highlight
   and scroll position. New requests stay in **REQUESTS**.
3. Use **Previous** or **Next** by row or page. By default the first smooth encoder
   under that screen moves about 20 rows per turn. The large knob follows **Browse knobs**
   routing. Each side remembers its place per source, even with identical titles.
   If a row disappears on reload, move the highlight to select a replacement.

Browse only: **My Files** groups tracks with one readable file by folder. No disk scan.
It counts unreadable files and skips conflicting paths. **Favorites · playlists** combines
playlists named Favorites or Favourites, not shortcuts or service favorites. Unavailable
sources explain why. Use djay for Apple Music, SoundCloud and live search.

In **Privacy & Security → System & App Protection Override → DJ Rig → Choose Apps**,
add **djay** and select **At Any Time** to avoid an **Ask First** alert. Before macOS 27.3,
use **Accessibility**. Protected loads need only control of djay.

Choose **Linked · djay → Follow → djay sidebar** or **djay main list**, then click a
track in djay. For Queue or Match, open it in djay and follow the sidebar. DJ Rig checks on
selection changes and periodically. No copying during **stale cache, checking djay**.
Moving selects without playing. Match restores its read-only highlight if results agree.

See [Browse load setup](exact-load-validation.md#protected-local-loading) or [stage a spoken clip](exact-load-validation.md#stage-an-announcement).
A verified paused load shows **DECK**. If unconfirmed, check the named deck in djay.
For refusals, check **Four Decks**. If **play state not observed** names a deck after a
djaykit restart or with C/D hidden, play then pause it off-air or reload its stopped track.
For **stale** or **unknown**, follow the recovery steps in Browse load setup.

### Queue tracks locally

In **BROWSE**, highlight a row and choose **Browser options → Add selected row to…**.
Use **UP NEXT** for tracks to play soon, **REQUESTS** for requests and **PARKING** for
tracks to revisit. Both panels share the lists, but djay does not receive them.

Open the list's page and move to a row. In **Browser options**, use **Up** or **Down**
to reorder it, **Remove** to delete it, or **Clear** to empty that list.

For **NEXT UP**, start with a djaykit export. Run this command in djaykit:

```sh
uv run python -m djaykit.candidates --input /path/to/djay.json \
  --output "$HOME/Library/Application Support/DJRig/next-up.json"
```

**NEXT UP** needs one fresh, identified playing deck with a match in the file.
Both panels use its export rank, regardless of which deck they show. The source
helps tell apart copies with the same title. Rows mark loaded, played, unknown
and unavailable. Reasons appear only when known: **After ×N**, sound similarity,
key step and intro bars.

Each panel keeps its own highlight by recording when ranks change. Switching the
reference clears past suggestions. Without a match, you get a status instead of
rows. Candidates cannot be added to local lists, sent to djay or loaded here.

### Browse knobs

With the S8 stopped and unlocked, open **Assignments… → Browse knobs**. Keep both
knobs in djay (the default) or route just the left or right knob to DJ Rig for the next
**Start S8**. Turning and pressing stay together, including with Shift.

Use default **r9**, **Pause** on load and **Protect active deck**. Close Settings,
show the empty deck (Four Decks for C/D) and click a djay library track.

Turn **BROWSE → Library** and check djay follows. Press once for a unique local
title, artist and duration match. Only a confirmed paused load returns to **DECK**.
Otherwise check djay before pressing again. DJ Rig never retries or sends Play.

**Unknown since restart**: off-air, check each named deck in Four Decks. Load and
eject a test track only on empty decks. For stale data, check the feed instead.

On a linked panel or linked djay list, the default press only navigates: close a
temporary view, undo an expansion or leave unpinned **BROWSE** for **DECK**.
An explicit assignment can change the DJ Rig action. Changing pages does not change
the knob routing. A press on a knob still routed to djay **can load a track**.

### Coach and waveforms

**COACH** shows **MIX PAIR A + B** in the main area, even when the panels follow C
and D. **FOCUS** and **REFERENCE** belong to that pair. The **S8 PARTNER** footer
shows the other deck on that physical side (A/C or B/D), not the mix reference.
Changing a deck pin or selector does not change the mix pair.

A compatible djaykit feed must agree to send Coach data. With no live Coach data,
the pair uses **Track tags only** when available. Live tempo and key comparisons
need current evidence of audible playback on both mix decks. **BASS OVERLAP** needs
sustained, confirmed bass from both; no warning does not mean there is no overlap.

Coach shows the section bar, known section length, next section and countdown, and
a repeating 16-bar strip. **No deck-state** means current deck data is missing.
Section bars do not establish alignment between decks. Use your ears.

**DECK** shows saved cue points when djaykit can identify the track in your library.
The bundled service recognises accented titles and artists. Small differences in track
length are fine, but a different cut can hide the cues.

A filled flag uses the saved colour. An outline means the colour is unknown,
even if djay shows a colour for that cue number or song section. Changes can take
a few seconds to appear after djay saves them. These flags do not control pad lights.

For a waveform, open **Layout Studio… → Page** and set **Deck view** to
**Waveform when available**. Choose **Apply**, then show **DECK** for C or D.
Use the magnifiers or assign **Current page parameter** to a knob below the screen.
Half a turn clockwise halves the time shown. Each deck keeps its zoom when you visit
another page. A new track starts at eight seconds.

Peaks must match the current resolved load on that deck. Without
[verified analysis](app.md#dj-rig-panels-177) the magnifiers are disabled.
You still get the available time, progress and saved cues. Stale data clears the view.

While unlocked, **Open practice…** shows private drill, post-mix and set-plan cards on
**DECK**, never on the audience feed. See [private practice](rig-replay.md#private-practice).

For a source-only check of paired C/D peaks, run the focused replay from the repo root:

```sh
swift test --package-path macos --filter WorkspaceCaptureWaveformTests
```

It uses synthetic load and peak records and checks the decoded panel output bytes.
It does not run **Show example**, use live djay, or send anything to the S8. It cannot
verify a packaged build, alignment with live audio or the physical screens.

### Layouts: edit, preview and share

1. Open **Layout Studio…** while unlocked. In **Page**, choose **Base** for both
   panels, or edit **Left** or **Right** separately. A side follows Base until you edit
   it; **Remove override** returns its layout to Base.
2. Try a **Preset**, **Theme**, **Footer widget** or **Deck view**. Set the preview
   page and use **Preview data** to try a simulated partner. Simulation is not live
   deck evidence. In **Regions**, drag a region to move it or drag a corner to
   resize it. Keep the regions in bounds and clear of each other.
3. In **Shelf**, name and **Save layout**, or **Save theme** to keep the current
   accent colour. Saving under the same name replaces that entry. **Reuse layout**,
   **Reuse theme**, **Restore previous layout** and **Import…** change only the draft.
   **Export…** shares the draft layout as a file.
4. Fix validation messages before **Apply**. Until then, edits in the Studio
   don't change the panels. **Cancel** leaves the current layout alone.

## DJ Rig controls, shows and Performance Lock

Set up before locking. In **Setup… → Devices**, check that each optional input
you plan to use responds when you press a pad or turn a knob. In **Assignments…**,
set up the controls you need and stage the changes.

For a Launchpad, select its input under **Launchpad (optional)**. In **Assignments…**,
choose **Learn**, then press a spare note pad or move a control sending a nonzero MIDI
CC value. A CC is a control value, not a note hold; zero does not trigger Learn.
The new assignment belongs to the selected device role, even when another input sends
the same note or CC. Finish the draft, choose **Stage**, then check conflicts before
promotion. A held note releases its original action once, even if you switch decks,
pin a page or open a temporary list.

Unplugging one optional input releases only that input's holds and cancels its pending
actions. Its assignments are kept and other inputs stay live. Back in **Devices**,
press a spare pad or move a control to confirm the returned input is sending; a
connected name alone is not proof. If two sources can't be distinguished, unlock
and choose the intended input in **Devices**.

In **Setup… → Shows**, import a `.djrig` package, compose a show from saved layers or review
your staged edits. Check effective assignments and conflicts, map missing equipment roles,
then choose **Promote…** and confirm. Live counts include inherited controls and macros,
counting overrides once. To go back, choose **Preview** beside a saved revision, review it,
then **Restore…** and confirm once. Stage older previews again before promoting.
**Export…** saves the live show, even while locked.

Once the rig works, choose **Lock performance**. Controls keep working, while Stop,
setup changes and recovery retries are paused. To make changes or stop, choose
**Unlock…**, then **Unlock…** on **Devices**, and confirm. Check the lock again
after reopening DJ Rig; it starts unlocked. Press **MIC 2** to [tag the current mix](mapping.md#mixer-notes)
for review. See the [controls, shows and lock reference](app.md#dj-rig-controls-shows-and-lock-176).

## Audience output

Private audience control (#178), built from source and not yet on the S8. No display,
receiver or midnight result is recorded. Keep V1 for sets and never depend on video. See
the unrun [rehearsal plan](audience-rehearsal.md) and [notes](app.md#audience-output-178).

Choose **Audience…**. **Done** closes only the controls, not the output. DJ Rig
opens a separate, borderless scene window; it does not send the laptop screen.

- **Display.** Choose an extended TV by name, not a mirror or primary display.
  **Preview window** shows the scene on this Mac only. **Arm display** starts output.
  Performance Lock blocks arming and schedule changes but never a cut, resume or stop.
- **Blackout.** Cuts to black while the clock runs. **Resume scene** brings back the
  current scene. Check the actual picture, not just the laptop message.
- **Visual.** Before arming, choose **Built-in** or **Metal · Aurora**. To show
  another app's video, click **Find Syphon** and pick a named feed you trust.
  Check it in **Preview window** first. Anything in that feed can go public.
  If two feeds have the same name, rename one in the source app. If the feed stalls
  or Metal fails, built-in graphics take over. **Close / Stop** and display loss
  reset the choice, so select the feed again before arming the venue display.
- **Countdown.** Follows venue wall time to local midnight on 1 January 2027, minus the
  measured display delay in ms. It gives one celebration, then black; a bad zone is black.
  **Rehearse 35 min** time-shifts it once from armed, without changing the Mac clock.
- **Now Playing.** Off until you enable **Show title and artist to the audience**;
  then only a fresh, confirmed playing track shows.
- **Close / Stop**, sleep and display loss disarm output, revoke title sharing and
  end rehearsal. After waking or reconnecting, check the destination and arm again.
  Opt back in to share titles. **Resume scene** cannot reopen a disarmed output.
