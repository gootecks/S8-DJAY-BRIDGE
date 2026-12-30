---
summary: "Evan's Kontrol S8 layout on the bridge: select it, find each address and see what differs."
type: reference
issues: [65, 144, 147]
---

# Evan layout for the Kontrol S8

The Evan layout follows Evan's Hotcues and Slicer Controller Editor templates and his
`1.1 DynColor` Djay mapping. The bridge uses its own MIDI addresses and the virtual device
`Kontrol S8 MIDI Full`, not Controller Editor's `Traktor Kontrol S8` port.
DJ Rig ships Evan r5. The V1 app and kit also use it.

## Choose the layout

- In DJ Rig, choose **Evan** as the **Bridge preset** while stopped. In djay's MIDI
  settings, select `Kontrol S8 Bridge Evan r5` on `Kontrol S8 MIDI Full`. A change
  in DJ Rig does not select the new mapping in djay.
- For V1, choose Evan in the menu-bar app or press `e` in the [S8 kit](kit.md).
  For approved standalone diagnostics, add `--s8-layout evan` to the bridge's
  `--device s8 --midi full` flags (or `--layout evan` to `S8Host`).
- Use [Default r9](mapping.md), not Evan, for DJ Rig's protected Browse loads.

## Deck controls and pads

Channel numbers are one-based. Decks A–D use channels 1–4; the alternate layer uses
channels 9–12. Numbers are bridge note or CC numbers, not the template's MIDI addresses.

| Physical control               | Evan action                                                                  | Bridge address                         |
| ------------------------------ | ---------------------------------------------------------------------------- | -------------------------------------- |
| PLAY / CUE / SYNC              | Play/pause, deck cue, BPM sync                                               | Notes 0 / 1 / 2                        |
| Loop encoder                   | Turn: loop length; Shift turn: beat skip; press: auto loop on/off            | CC 1 (base or Shift); note 6           |
| BACK                           | Switch library table on A/B; switch back on C/D                              | Note 9                                 |
| Browse encoder                 | Scroll (flipped); press to load and toggle library expanded                  | CC 3; note 12                          |
| Shift + browse press           | Switch back on A/B; same as base on C/D                                      | Shift note 12 on A/B                   |
| FX SELECT                      | Toggle library expanded                                                      | Note 14                                |
| CAPTURE                        | Set Downbeat on A or B; no action on C or D                                  | Note 22 (A: ch. 1; B: ch. 2)           |
| HOTCUE / LOOP / FREEZE / REMIX | Hold bounce loop: 1 / ½ / ¼ / ⅛ beat                                         | Notes 25–28                            |
| Shift + HOTCUE / FREEZE        | Select Hotcues / toggle between Hotcues and Slicer                           | Shift note 25 (Hotcues) or 27 (Slicer) |
| Hotcues pads 1–8               | Set/jump to cue and select it for Pitch Play; Shift clears cue               | Notes 40–47 (base or Shift)            |
| Slicer pads 1–8                | Trigger slices 1–8                                                           | Notes 72–79                            |
| FLUX or EDIT + pad             | Pitch Play actions 1–8                                                       | Alternate notes 64–71                  |
| Stem faders 1–4                | Set stem volumes with pickup                                                 | CCs 48–51                              |
| Stem ON 1 / 2                  | Key + / Key − on the active deck                                             | Notes 56 / 57                          |
| Stem ON 3 / 4                  | Reset pitch / tempo on A, C, D; move B to deck 3 / 4 on B                    | Notes 58 / 59                          |
| FLUX or EDIT + stem ON 1–4     | A/B: bounce loop ½ to ¹⁄₁₆ beat; C: auto loop in those lengths; D: unchanged | Alternate notes 56–59 on A–C           |
| Touchstrip                     | Scratch; Shift: seek                                                         | CC 5 and touch note 7 (base or Shift)  |
| DECK                           | Switch A/C or B/D (bridge behavior)                                          | Channel 6 notes 0–3                    |

Hold FLUX or EDIT on either side to activate the modifier. Holding physical Shift takes
precedence over it for pads (in Hotcues, Shift clears a cue). Physical Shift alone does
not change stem ON actions. A held note releases on its original channel even if you
change decks, layers or pad modes before letting go.

## FX and mixer

| Control              | Action                    | Bridge address                        |
| -------------------- | ------------------------- | ------------------------------------- |
| FX buttons 1–3       | Toggle slots 1–3          | Ch. 1 notes 32–34; ch. 2 notes 36–38  |
| FX button 4          | All off / all on          | Sends the slot notes above as needed  |
| FX dials 1–3         | Slot parameters 1–3       | Ch. 1 CCs 32–34; ch. 2 CCs 40–42      |
| FX dial 4            | Dry/wet for all slots     | Ch. 1 CC 35; ch. 2 CC 43              |
| Mixer FX 1 / 2       | Tempo minus / plus        | Ch. 5 notes 92–99, A through D        |
| Other mixer controls | Levels, EQ, filters, etc. | [Default](mapping.md#mixer-channel-5) |

FX 4 turns off the enabled slots if any are on; otherwise it turns on all three. Its LED
is bright when at least one slot is on and dim otherwise. The bridge uses the latest Djay
feedback, treating slots with no feedback as off. Give Djay time to report the new state
before pressing FX 4 again.

## Differences from the Controller Editor setup

- Shift + FREEZE switches between Hotcues and Slicer on that side. Shift + HOTCUE
  always selects Hotcues. Display buttons 1 and 4 stay reserved for Native
  Instruments' color settings and template switching; the bridge sends no MIDI
  for them. Evan's layout has no separate Sampler or stem-mute pad bank.
- The modifier is bridge-local: no Controller Editor or Djay modifier state is required.
  Alternate pitch-play and slicer bindings from the original stem/screen controls and
  mode buttons are not duplicated there; use the pads instead. Deck switch and Shift
  retain their bridge roles.
- Touch and position use separate MIDI messages. The bridge normalizes the seek target
  to the active deck and uses its seek tuning for C/D where the source did not supply a
  usable per-deck assignment. Scratch tuning follows the source by deck.
- FX controls apply to A/C on the left and B/D on the right, regardless of deck selection.
  The LEDs and FX 4 follow A or B only. If you change a slot on just one deck in Djay,
  the two decks can differ: toggling that slot flips it on both decks.
  Mixer FX buttons change tempo rather than reassigning either FX unit.
- S8Host reserves the display encoders for the panel views. The original two monitor-level
  controls, continuous pitch and tempo on display knobs 3 and 4, and duplicate pitch-play
  and slicer triggers on the display encoders are not mapped there. Mixer headphone mix
  remains available; it is not the display-encoder monitor-level control.
- Source rows with only a bare application, mixer or deck target (e.g. on FX 1, A's
  CAPTURE, shifted B PLAY, modified A FX+, quantize/snap and the touchstrips) do not name
  actions and were not copied.
  [CAPTURE](#capture) now has an explicit action on A. Mic 2 and Snap remain unassigned.
- The bridge retains mixer PFL, crossfader assign, mic, quantize, headphone mix and booth/
  master mappings; these are not extra Controller Editor assignments.

LEDs use the bridge's [feedback catalog](mapping.md#led-feedback), including deck
transport, hotcue colors and strip progress. As with Default, deck CUE is fully lit
when pressed or when Djay's CUE feedback is on; it cannot get brighter if already lit.
Slicer has local bank lighting, and Pitch Play and Key + / Key − have no LED feedback.

## CAPTURE

On an editable grid, CAPTURE sets the downbeat at the playhead on the selected deck:
A on the left (`turntable1.downBeat`) or B on the right (`turntable2.downBeat`).
It leaves every grid alone on C and D. The LED and the Default layout are unchanged.

All four [S8 checks for #147](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/147#issuecomment-7756934366)
passed on 2026-12-15 with DJ Rig 0.6.0 (140) and djay Pro 6.0.2.

Do not install r4 and r5 side by side: they share a mapping ID. Before installing r5,
the apps and kit ask to move the old Evan mapping to `~/Music/djay/Kontrol S8 Bridge old/`.
If r5 is already installed, they leave both files alone.

To use r4 for rollback, keep a matching older app or kit that shipped it. Quit djay,
move r5 out of `~/Music/djay/MIDI Mappings/` without deleting it, and put your backup
or the [frozen r4 file](mappings/README.md) there instead. Reopen djay and select
`Kontrol S8 Bridge Evan r4`. In r4 only B sets the downbeat.

## djay Pro 6.0.2 action audit

The [action audit](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/144)
read resources from installed djay Pro 6.0.2 (build 72438). The 214 built-in
MIDI presets have 2,711 distinct input keys, 2,047 input keys
with embedded feedback, and 191 standalone output keys. The separate
metadata and label files have 1,292 declarations and 1,516 labels.
A metadata declaration or label is not evidence of a successful MIDI
Learn assignment.

The table counts **distinct exact key paths**, not MIDI addresses. It
compares the checked S8 mappings against the corresponding preset sets.

| S8 mapping | Input matches | Embedded feedback matches | Standalone output matches |
| ---------- | ------------- | ------------------------- | ------------------------- |
| Default r9 | 364 / 405     | 104 / 104                 | 8 / 12                    |
| Evan r4    | 346 / 368     | 58 / 58                   | 8 / 12                    |
| Evan r5    | 347 / 369     | 58 / 58                   | 8 / 12                    |

- All 41 Default input exceptions have metadata declarations when deck and
  sampler bank prefixes are normalized: stem volumes (16), sampler pause
  (16), jog seek mode (4), reverse hold (4), and looper visibility (1).
  Evan's 22 exceptions are stem volumes (16), jog seek mode (4), and the
  label-only `musicLibrary.deckMove2To3` and `musicLibrary.deckMove2To4`.
- Both layouts' four unobserved standalone outputs are `turntable1.playing`
  through `turntable4.playing`. No equivalent was established by this scan;
  absence from the built-in inventories is not evidence of removal.
- Evan r5 adds just `turntable1.downBeat`. Both downbeat keys occur in shipped presets such
  as NI Traktor Kontrol S3. `turntable.downBeat` is labeled **Set Downbeat**
  and gated by `turntable.song.canEditGrid` in metadata.

Compared with the [5.6.9 reference](../djay-action-reference.md), standalone
preset feedback retained all 169 keys and added 22: 12 beat-match LEDs,
8 pitch-fader arrows and 2 filter-reset states. The old list has 578 inputs
found only in presets. Of those, 107 are absent from v6 presets. The old list
lacks the full sets of inputs and embedded feedback, so we cannot compare
every key.

The metadata files added 351 keys and changed 221. The S8 does not use any
of the three keys that djay dropped.

| Key                                 | Change in v6                                                         |
| ----------------------------------- | -------------------------------------------------------------------- |
| `turntable.toggleQuantizeCueJump`   | Removed                                                              |
| `turntable.toggleQuantizeLoopJump`  | Removed                                                              |
| `turntable.toggleQuantizeSliceJump` | Removed                                                              |
| `application.quantizeToggle`        | Reads `turntable1.cueQuantize` in place of `turntable1.deckQuantize` |
| `turntable.skipRotary`              | New `turntable.canSkip` gate                                         |
| `looper.toggleLooperShown`          | New visibility gate (Default)                                        |
| `sampler.toggleSamplerShown`        | New visibility gate (Default)                                        |

- **Magic Cues:** `turntable.toggleMagicCuePoints` is declared and refers
  to `turntable.magicCuePointsActive` for state. Shipped CDJ presets use
  `turntableSelected.toggleMagicCuePoints`.
- **Song Structure:** Metadata declares `turntable.jumpToNextSongSegment`,
  `turntable.jumpToPreviousSongSegment`, and numbered, scheduled and rotary
  section jumps. The two deck jump keys are gated by
  `turntable.song.hasSongSegments`.
- **Smarter Match:** No action identified in the inspected resources.
- **Fluid Key:** No dedicated action identified. `turntable.matchKey` is
  the existing **Match Key** action, now `button-action` instead of
  `button-toggle`. This does not establish a dedicated Fluid Key binding.

No MIDI Learn UI or live import was checked. Do not treat an action not
identified in the bundle as unmappable. No TrackSense bindings or S8
feedback addresses change with Evan r5.
