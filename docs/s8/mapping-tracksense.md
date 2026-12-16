---
summary: "TrackSense draft for the S8: Magic Cues, section jumps and attended MIDI Learn checks."
type: reference
issues: [257]
---

# TrackSense draft for the Kontrol S8

**Unverified.** Keep using [Default r9](mapping.md) or [Evan r5](mapping-evan.md).
The `tracksense` layout adds only these inputs to r9 on `Kontrol S8 MIDI Full`.
For decks A–D use channels 9–12 respectively and prefix each action with `turntable1.`
through `turntable4.`. These are notes, not CCs.

| Hold Shift and press | Note | Action                      | Why here                       |
| -------------------- | ---- | --------------------------- | ------------------------------ |
| EDIT                 | 13   | `toggleMagicCuePoints`      | Change cues without using pads |
| FREEZE bank pad 1    | 72   | `jumpToPreviousSongSegment` | Left pad moves back in time    |
| FREEZE bank pad 2    | 73   | `jumpToNextSongSegment`     | Adjacent pad moves forward     |

Press FREEZE **before** holding Shift to select the Slicer bank. Shift + FREEZE still
toggles slicer loop mode. The three combinations replace r9's fallback to preview and
slices 1 and 2 only in this draft. Plain presses keep those actions. No address moves.

The [6.0.2 audit](djay-action-keys-6.0.2.md#tracksense-in-midi-learn) found these actions
in MIDI Learn. It found no dedicated Smarter Match or Fluid Key action. The jumps need a
track with detected sections. The draft adds no feedback: `magicCuePointsActive` is a
declared state, not proof of MIDI output.

## Export and attended check

Export to an empty scratch directory, not djay's mapping folder:

```sh
scratch=$(mktemp -d)
cargo run --locked -- --device s8 --s8-layout tracksense --generate-mapping "$scratch"
```

The file is `Kontrol S8 Bridge r10-tracksense.djayMidiMapping`. Neither DJ Rig nor S8Host
can select this layout. For an attended check only, start the bridge from the command line:

```sh
cargo run --locked -- --device s8 --midi full --s8-layout tracksense
```

Isolate each candidate in djay MIDI Learn with a real S8.
Check one press and release at a time on each deck. Confirm only the named action runs,
record any feedback and recheck plain presses. Do not freeze or install this draft as a
replacement for r9 or Evan r5.
