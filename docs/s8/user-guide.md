---
summary: "Operating the Kontrol S8 with djay Pro: V1 setup and controls, plus DJ Rig setup, protected Browse, recovery and limits."
type: procedure
issues: [19, 16, 101, 141, 146, 147, 149, 160, 162, 168, 176, 177, 178, 179, 186, 223, 300]
---

# Kontrol S8 user guide

The first sections cover the V1 `Kontrol S8 Bridge` menu-bar app, which you
[build from source](app.md). For the published app, jump to [Trying DJ Rig](#trying-dj-rig).
Keep V1 and your gig mapping for rollback. The S4 MK3 has its own [guide](../user-guide.md).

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
- [Trying DJ Rig](#trying-dj-rig)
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
4. After every Stop, wait for the bridge and its MIDI endpoints to disappear and
   `NIHardwareAgent` to return. Once recovery is confirmed, reopen Controller Editor
   to restore the lights and template; the agent running alone is not proof.
   Check the labels and DECK selection on **both sides**: left A ↔ C, right B ↔ D.
   If anything looks wrong, stop. Do not restart the bridge or change the template.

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

## Trying DJ Rig

[DJ Rig 0.9.2 (186)](https://github.com/gootecks/S8-DJAY-BRIDGE/releases/tag/dj-rig-v0.9.2)
is signed for Apple Silicon with Apple Development, not notarized. Follow
[installation and first open](app.md#build-transfer-and-open-dj-rig) and verify the build.
This is not clearance for a set. Use **S8 Panels** for controller pages.

**Setup**, **Assignments**, **Shows**, **djay Mapping**, **Layout Studio** and
**Audience** replace the monitor in the right pane. Use the sidebar or **More** in
the full window. Compact mode has its own Audience button. Resizing never unlocks the rig.

DJ Rig asks before discarding a draft when you switch views. Cancel to keep editing.
Discarding does not undo saved, staged or applied changes.

- With the S8 stopped, **Show example** is offline and Mac-only. **Back to live**
  returns to real data; it does not refresh OSC. For recorded practice snapshots,
  use [Replay on Mac](rig-replay.md#private-practice) with forwarding stopped.
- **Live:** stale data clears the affected panel. An **unknown** load stays unknown
  even with fresh motion after a restart. Neither means empty. **(EST.)** means play
  or pause was inferred. Missing telemetry does not stop MIDI or LED feedback.
- DJ Rig starts djaykit or uses a compatible service. In djay Pro, enable OSC under
  **Settings → Advanced** and send to `127.0.0.1:10000`.
- In **Track Titles**, **Automatically refresh missing titles at startup** is a
  saved preference, off by default. Turn it on only for stopped setup. On launch, DJ
  Rig can restart the enabled local OSC sender once, within the first 30 seconds.
  It needs fresh, stable evidence that A–D are stopped, its own bundled receiver,
  live mode, an unlocked rig and the S8 stopped. The restart briefly interrupts all
  decks' data; it never restarts another receiver. See the [separate automatic checks
  after receiver loss or an untitled load](app.md#connect-live-deck-data).
- If titles stay missing, follow **Recover track titles**. Outside a set, check all
  four decks in djay, including hidden ones. With the decks and S8 stopped, unlock,
  choose **Refresh titles…** and confirm **All stopped — refresh** if offered.
  If the feed is silent or DJ Rig can't reach djay's settings, use the
  [manual OSC steps](app.md#connect-live-deck-data). Check each deck for a fresh
  displayed title; a restart alone doesn't prove recovery. Never reload a playing deck.
- Open **Session Details** in the sidebar for all four decks or use the bottom
  button for a quick check. A gap measures sampling, not display latency.
- **Kontrol S8 off** means Mac only. For an approved run, open djay, quit V1 and other
  S8 owners, then follow the [safe handoff](#safe-s8-handoff). **Start S8** checks
  setup before confirmation. Confirming stops NI and starts MIDI, LEDs and both panels.
  DJ Rig installs only missing mappings. In **Configuration**, **Bridge preset** chooses what
  the bridge sends. It does not change what djay has selected. In djay, choose
  `Kontrol S8 MIDI Full` and the matching mapping: Default r9 or Evan r5.
- Unlock if needed, then choose **Stop**. After an interruption, reopen DJ Rig and
  [recover](app.md#start-stop-and-recover-dj-rig) first. Follow the
  [safe handoff](#safe-s8-handoff) before switching to V1 or NI.

### Attended DJ Rig check

[#323] checked protected loads on A–D and Editor-assisted Stop on 0.9.1 (184).
The [physical refusal and recovery recheck on 0.9.2][#328], [clean-Mac check][#219]
and [whole-set rehearsal][#221] are separate and pending.

Check off-air with approval. Record build, signature, mapping and original setup. In **Live**,
compare deck response, PLAY LEDs, titles and progress against djay on both sides.
Stop for wrong output or lost control; verify NI recovery and leave firmware, USB
mode and templates unchanged. Only mark what you observed.

[#323]: https://github.com/gootecks/S8-DJAY-BRIDGE/issues/323
[#328]: https://github.com/gootecks/S8-DJAY-BRIDGE/issues/328
[#219]: https://github.com/gootecks/S8-DJAY-BRIDGE/issues/219
[#221]: https://github.com/gootecks/S8-DJAY-BRIDGE/issues/221

## DJ Rig panels, pages and browsing

These are DJ Rig pages, not the V1 screens above. Try them on the Mac without
**Start S8** first. A Mac preview does not prove what appears on the S8.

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

To switch pages with playback, open **Layout Studio → Page**, choose **Left** or
**Right**, and enable **Automatic Deck / Coach** for that side. Choose a page for
**When idle** and **When playing**, then **Apply**. In the panel's page menu, turn
off **Pin page** and choose **Automatic** to clear a manual choice for the current
deck. The rule needs a fresh, loaded deck with observed play or pause; otherwise the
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

Choose **Linked · djay → Follow → djay sidebar** or **djay main list**, then click a
track in djay. For Queue or Match, open it in djay and follow the sidebar. DJ Rig checks on
selection changes and periodically. No copying during **stale cache, checking djay**.
Moving selects without playing. Match restores its read-only highlight if results agree.

### Queue tracks locally

In **BROWSE**, highlight a row and choose **Browser options → Add selected row to…**.
Use **UP NEXT** for tracks to play soon, **REQUESTS** for requests and **PARKING** for
tracks to revisit. Both panels share the lists, but djay does not receive them.

Open the list's page and move to a row. In **Browser options**, use **Up** or **Down**
to reorder it, **Remove** to delete it, or **Clear** to empty that list.

For **NEXT UP**, use djaykit's candidate exporter offline.
The bundled receiver does not make this file:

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

With the S8 stopped and unlocked, open **Assignments → Browse knobs**. Keep both
knobs in djay (the default) or route just the left or right knob to DJ Rig for the next
**Start S8**. Turning and pressing stay together, including with Shift.

Protected loads require Default r9, live data for A–D and a visible, confirmed empty
target. See [Browse load setup](exact-load-validation.md#protected-local-loading) and
[staging a spoken clip](exact-load-validation.md#stage-an-announcement). Turn the
routed knob in independent **BROWSE → Library**, check both highlights, then press once.
Only a confirmed exact, paused load returns that panel to **DECK**. Follow any recovery
steps off-air. **Previous load refused** describes the last press, not permission to load.

| Refusal                  | Fix                                        |
| ------------------------ | ------------------------------------------ |
| Library expanded in djay | Press Enter or click **Collapse Library**. |
| Deck already has a track | Eject it in djay or pin another deck.      |
| Wrong djay row selected  | Click the track named in the message.      |
| Search or other focus    | Click the track in djay's main list.       |

See [other Browse load refusals and fixes](exact-load-validation.md#browse-load-refusals).

On a linked panel or linked djay list, the default press only navigates: close a
temporary view, undo an expansion or leave unpinned **BROWSE** for **DECK**.
An explicit assignment can change the DJ Rig action. Changing pages does not change
the knob routing. A press on a knob still routed to djay **can load a track**.

### Coach and waveforms

**COACH** defaults to **MIX PAIR A + B**, even when the panels follow C and D.
**FOCUS** and **REFERENCE** belong to that pair. The **S8 PARTNER** footer shows
the other deck on that physical side (A/C or B/D). Pins and selectors don't change the pair.

Without live Coach data, the pair uses **Track tags only** when available. Live tempo and
key need both decks currently audible. **BASS OVERLAP** needs sustained bass from both;
no warning does not rule it out.

Coach shows section bars in a repeating 16-bar strip, with the next section and
countdown when known. **No deck-state** means current data is missing.

The chip compares the focus deck's next section with a downbeat on the reference deck.
**PHRASE LOCKED** means it lines up within ⅛ beat. **PHRASE +0.5** means half a beat late;
a minus sign means early. Phrase timing is independent of faders and audibility.

Without a prediction, look for a prompt like **Play B** or **Exit loop on A**.
**BPM gap > 0.5%** compares reported tempos against the lower BPM. These may be song
tempos, not live speeds. Even at matching tempos, **No fresh prediction** means Coach
can't confirm the timing yet. Check by ear. The chip never authorizes a load.

**DECK** shows saved cue points for a resolved track. Small length differences are
fine, but a different cut can hide the cues. Dashes for BPM or key mean no verified
live value; do not substitute library tags for it ([#279](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/279)).

A filled flag uses the saved colour. An outline means the colour is unknown,
even if djay shows a colour for that cue number or song section. Changes can take
a few seconds to appear after djay saves them. These flags do not control pad lights.

For a waveform, open **Layout Studio → Page** and set **Deck view** to
**Waveform when available**. Choose **Apply**, then show **DECK** for C or D.
Use the magnifiers or assign **Current page parameter** to a knob below the screen.
Half a turn clockwise halves the time shown. Each deck keeps its zoom when you visit
another page. A new track starts at eight seconds.

Peaks must match the current resolved load on that deck. Without
[verified analysis](app.md#dj-rig-panels-177) the magnifiers are disabled.
You still get the available time, progress and saved cues. Stale data clears the deck page.

If djaykit reports a previous title, the DJ Rig window marks it **Last known title
(unverified)**. This doesn't tell you whether the track is still loaded or playing.
A new load or an eject clears the old title.

While unlocked, open **Practice** for drill, post-mix and set-plan cards on
**DECK**, never on the audience feed. See [private practice](rig-replay.md#private-practice).

To check C/D panel bytes, run
`swift test --package-path macos --filter WorkspaceCaptureWaveformTests`.
It uses test data. It does not check live timing, the built app or the S8.

### Layouts: edit, preview and share

1. Open **Layout Studio** while unlocked. In **Page**, choose **Base** for both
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

Before locking, check each optional input in **Setup** by pressing a pad or turning a knob.

Select **Launchpad (optional)**. In **Assignments → Learn**, press a spare pad or send
a nonzero CC. CCs aren't note holds. Assignments stay scoped to the selected device
role, even with the same MIDI message on another input. **Stage** the draft and check
conflicts before promotion. Held notes still release their original action after a view change.

If the live or staged show changes while you edit controls, macros or a new module,
you can't stage the old draft over the changed show. Choose **Keep Draft** to refer
to your edits, or **Discard Draft and Reload** to start from the current show.

Unplugging an optional input releases only its holds and pending actions, not its
assignments. Other inputs stay live. Check reconnects in **Setup** with a pad or knob;
a connected name isn't proof. If sources look identical, unlock and choose the source.

In **Shows**, import a `.djrig` package, compose saved layers or review staged edits.
Check assignments and conflicts, map missing roles, then **Promote…** and confirm.
Live counts include inherited controls and macros and count overrides once.
Use **Preview → Restore…** to restore a revision, or stage it again before promoting.
**Export…** saves the live show even while locked.

Once the rig works, choose **Lock performance**. Controls keep working, while Stop,
setup changes and recovery retries are paused. To make changes or stop, choose
**Unlock…**, then **Unlock…** in **Setup**, and confirm. Check the lock again
after reopening DJ Rig; it starts unlocked. Press **MIC 2** to [tag the current mix](mapping.md#mixer-notes)
for review. See the [controls, shows and lock reference](app.md#dj-rig-controls-shows-and-lock-176).

## Audience output

Mac video runs independently of the S8 and stays on when you switch views.
[Venue and midnight checks](audience-rehearsal.md) are pending.

1. Blank the physical feed. Note the DJ audio output. Click **Audience · AirPlay**
   in either toolbar (TV icon in 0.9.2). The compact companion expands.
2. Under **Connect Apple TV / AirPlay**, click **Open Displays** (source builds).
   In 0.9.2 or if the shortcut fails, open **System Settings → Displays** yourself.
3. In macOS, add Apple TV as an extended display, not a mirror. Keep the Mac primary.
   Check that DJ audio did not move. **Preview on Mac** tests only the Mac, not the TV.
4. Under **Display**, choose the TV. Click **Safe / Fallback**, then **Arm display**.
   Verify black on the private TV before opening the feed.

- **Audio (source builds).** Audience warns when the Mac’s default output changes.
  That output can be the TV while djay still plays through the S8. Refresh the saved
  djay settings. Listen to both live outputs before opening the feed.
  The [AirPlay master send](audience-rehearsal.md#private-master-audio) starts off.
  Test it privately and keep monitoring on the wired S8.
- **Blackout** cuts to black while the clock runs. **Resume scene** restores the scene.
  Both and **Close / Stop** work under Performance Lock. Unlock to arm or edit the schedule.
- **Visual.** Before arming, choose **Built-in** or **Metal · Aurora**. To show
  another app's video, click **Find Syphon** and pick a named feed you trust.
  Check it in the Mac preview first. Anything in that feed can go public.
  If two feeds have the same name, rename one in the source app. If the feed stalls
  or Metal fails, built-in graphics take over. **Close / Stop** and display loss
  reset the choice, so select the feed again before arming the venue display.
- **Countdown.** Use **Schedule settings** for the venue time zone and display delay.
  At local midnight on 1 January 2027 it celebrates once, then goes black. A bad zone is black.
  **Rehearse 35 min** runs from armed, unlocked and not manually cut, without changing the Mac clock.
- **Now Playing.** Off until you enable **Show title and artist to the audience**;
  then only a fresh, confirmed playing track shows.
- Blank the switcher before **Close / Stop** or on loss. Stop, sleep and display loss
  disarm, revoke sharing and end rehearsal. Repeat steps 1–4 to reconnect and rearm.
