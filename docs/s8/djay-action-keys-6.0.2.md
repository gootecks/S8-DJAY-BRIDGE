---
summary: djay Pro 6.0.2 preset inventory, S8 key comparison, and TrackSense MIDI Learn evidence.
type: validation
issues: [144]
---

# djay Pro 6.0.2 MIDI action keys

The installed `/Applications/djay.app` reports version **6.0.2**, build **72438**.
Its `Contents/Resources/MIDI Mappings` contains 214 built-in preset plists and an
index. The [inventory](captures/144-djay-602/inventory.json) lists every distinct
input, embedded feedback and standalone output key. The
[scanner](captures/144-djay-602/inventory.py) reads the bundle and compares each
mapping passed to it by exact key, without touching any installed mapping.

## Presets versus the S8 catalog

Compare the generated mappings, which expand the deck templates from
`src/s8/catalog/` and exercise the writer in `src/s8/mapping.rs`, with the frozen
r9 and r4 files. Counts are distinct exact keys, not MIDI addresses.

| S8 mapping                    | Input matches | Embedded feedback matches | Standalone output matches |
| ----------------------------- | ------------- | ------------------------- | ------------------------- |
| Default r9 and current export | 364 / 405     | 104 / 104                 | 8 / 12                    |
| Evan r4                       | 346 / 368     | 58 / 58                   | 8 / 12                    |
| Current Evan export           | 347 / 369     | 58 / 58                   | 8 / 12                    |
| djay preset keys, total       | 2,711         | 2,060                     | 191                       |

The embedded column follows each output's explicit `keyPath` if present, otherwise
it uses the parent input key. Counting only the parent keys gives 2,047.

- **Added in the S8 export:** Evan's `turntable1.downBeat` (A, channel 1, note 22)
  is the only new key compared with r4. The NI Traktor Kontrol S3 preset uses it and
  `turntable2.downBeat`. No feedback keys were added.
- **Removed or replaced in the S8 exports:** none. The Default export matches r9
  byte for byte. Evan's A assignment does not change B or any feedback address.
- **Missing preset evidence, not removed:** Default's 41 input exceptions are
  stem levels (16), sampler pause (16), jog seek (4), reverse hold (4), and looper
  visibility (1). Evan's 22 exceptions are stem levels (16), jog seek (4), and
  `musicLibrary.deckMove2To3` / `musicLibrary.deckMove2To4`. Both layouts have no
  exact standalone preset match for `turntable1.playing` through `turntable4.playing`.
  Do not replace them with an embedded Play / Pause LED: that is a different role.

The [5.6.9 reference](../djay-action-reference.md) lists 169 standalone preset
outputs. All persist in 6.0.2; 22 are new (12 beat-match LEDs, eight pitch-fader
arrows, two filter resets). Of 578 older _preset-only_ input keys, 107 do not occur
in current presets. The old reference omits the complete input and embedded
feedback sets, so it cannot establish a complete release-to-release diff.

The metadata diff found three removed quantize actions; the S8 uses none of them.
`application.quantizeToggle` now reads cue quantize state. `turntable.skipRotary`
now has a skip gate, while `looper.toggleLooperShown` and `sampler.toggleSamplerShown`
have visibility gates. Those are metadata changes, not key renames or proof of a
changed MIDI binding.

## TrackSense in MIDI Learn

The [Deck 1 note-action chooser](captures/144-djay-602/learn-deck-1.png) was opened
on an existing mapping. The [Accessibility list](captures/144-djay-602/learn-deck-1.txt)
records the labels. The chooser was dismissed without selecting an action or
changing a mapping. **Verified** here identifies preset or chooser evidence, not
end-to-end MIDI behavior.

| Feature        | Status                                       | Evidence and limits                                                                                                                                                                                                                          |
| -------------- | -------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Magic Cues     | Verified                                     | The Deck 1 chooser lists **Toggle Magic Cue Points**. Metadata declares `turntable.toggleMagicCuePoints`; CDJ presets use `turntableSelected.toggleMagicCuePoints`. `turntable.magicCuePointsActive` is declared state, not verified output. |
| Song Structure | Verified in MIDI Learn for some note actions | **Jump to Previous Section** and **Jump to Next Section** match `turntable.jumpToPreviousSongSegment` and `turntable.jumpToNextSongSegment`. The chooser also lists three **Jump to First Section** variants.                                |
| Smarter Match  | Not found                                    | No dedicated key in presets, metadata or labels, nor in the inspected Deck 1 note-action chooser. This does not rule out other targets or control types.                                                                                     |
| Fluid Key      | Not found as a dedicated action              | **Match Key** is listed. Its existing `turntable.matchKey` changed from `button-toggle` to `button-action` in metadata; it is not proof of a separate Fluid Key command.                                                                     |

The next and previous section actions require detected sections. No preset or live
MIDI exercise verified those keys. Rotary, numbered and scheduled variants remain
metadata only.

No studied feature is proven impossible to map. No TrackSense address has been
approved for the S8, and no installed import or runtime feedback check was run.
Keep the catalog and generator unchanged and keep using Default r9. Add a binding
only after its address is chosen and the action is exercised in an isolated test
mapping. [Evan CAPTURE](mapping-evan.md#capture-candidate) is a separate change.
