---
summary: "Playing a set with the Kontrol S8 and djay Pro through Kontrol S8 Bridge.app: setup, controls, screens, LEDs and limits, without MIDI knowledge."
type: procedure
issues: [19, 16]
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

The full list, with every MIDI address, is [the S8 mapping](mapping.md). The Evan layout
is described in [mapping-evan.md](mapping-evan.md).

## Screens and screen buttons

With Panels on, the left screen shows the list in djay's sidebar. The right screen shows
the selected track, or one deck if Right Panel names it: title, artist, BPM, key, time,
waveform and cue points.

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
- CAPTURE has no visible result in djay; SNAP and MIC 2 are not assigned.
- The booth output was not checked.
- The app was checked on the development Mac only, not yet on a second Mac. See
  [app.md](app.md#verification) for what was checked.

## Trying DJ Rig 0.1.0

DJ Rig opens in a regular window alongside the separate V1 menu-bar app. It is a
source-build preview with no published download. It has not been checked on the S8.
Keep V1 for sets.

Open `~/Applications/DJ Rig.app`. Check the version and build in the app menu
or window title before a test. Do not launch an older copy from a build folder.

- **Without hardware:** choose **Show example** for the labeled offline sample.
  It stays on the laptop. Opening the app or preview does not install mappings,
  stop Native Instruments' agent, or send anything to the S8.
- **Live deck views:** choose A or C for the left side and B or D for the right.
  DJ Rig shows each deck's source and data age. A deck with missing or stale data
  shows no old track on the laptop or S8. **(EST.)** means djaykit estimated play or
  pause from the track's movement. The title and time still update. You can still use
  the S8 controls and get djay's MIDI-driven LED feedback during a run.
- **Live deck service:** DJ Rig starts djaykit automatically or uses a compatible
  service already running. In djay Pro, enable **Settings → Advanced → Enable OSC**
  and send to `127.0.0.1` on port `10000`. If the service connects but shows no
  tracks, restart OSC in djay. Reloading the same track can also leave its title
  missing until you restart OSC. See [Connect live deck data](app.md#connect-live-deck-data).
- **With hardware:** **Panels off** means DJ Rig is only displaying decks on the Mac.
  Only start for an approved check. Open djay Pro, quit V1 and any other S8 owner,
  and follow the [safe S8 handoff](#safe-s8-handoff). Choose **Start S8** to check the setup.
  Confirm only when the setup check passes and you're ready to take control.
  The takeover stops Native Instruments' agent and runs MIDI, LEDs and both panels.
  Only missing bundled mappings are installed. In djay, select `Kontrol S8 MIDI Full`
  and the mapping for your layout.
- **Finish:** stop the run or quit DJ Rig. If interrupted, reopen DJ Rig and use its
  recovery action first. Once NI is restored, reopen Controller Editor and
  [verify both sides](#safe-s8-handoff) before returning to V1 or the NI setup.

See [DJ Rig setup and recovery](app.md#dj-rig-010-v2) for building, transferring
the app to another Mac and troubleshooting.

### Attended DJ Rig check

This plan is unrun. Get explicit approval to stop NIHardwareAgent and send LED and
panel output before confirming **Start S8**. Do not test at a gig. After the offline
check on the clean second Mac, record the build, signing identity, current mapping
and the normal labels and deck selection on both sides. Complete the
[safe handoff](#safe-s8-handoff) before confirming **Start S8**.

Load distinct test tracks on A and B and
[connect one compatible local service](app.md#connect-live-deck-data). Choose
**Back to live** if the offline example is open. Before the run, attach expected
images from the panel frame bytes to #175 and embed them in the PR.

1. Allow one run of up to five minutes. Confirm Start with the planned layout and
   mapping. Press PLAY on each side, then pause. Verify djay responds on the
   intended deck and each PLAY LED follows djay. In the same run, check both
   physical panels against djay and the live window for the correct distinct
   tracks and progress. A laptop preview is not a panel result.
2. Stop or quit at the end, verify that the bridge exits and NI is restored, then
   reopen Controller Editor and verify labels and deck selection on both sides.
   Abort early for startup failure, wrong deck, dark or stale panel, unexpected LED
   behavior, disconnect, or lost control. Recover before any retry.
3. If interrupted, follow the [recovery steps](app.md#start-stop-and-recover-dj-rig)
   instead of restarting. Test a forced interruption only with separate approval
   after a clean rollback. Do not change templates, USB mode, or firmware.

Record the duration, actual MIDI, LED and panel results by side, and whether NI
recovery worked. Mark unobserved rows untested; do not infer a pass from logs.
