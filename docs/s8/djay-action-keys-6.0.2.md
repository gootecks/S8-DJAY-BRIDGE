---
summary: djay Pro 6.0.2 preset inventory, S8 key comparison, and TrackSense MIDI Learn evidence.
type: validation
issues: [144, 166]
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
Keep using Default r9. The [TrackSense draft](mapping-tracksense.md) isolates three
candidates for attended checks. Test each action and its feedback separately before
adopting it. [Evan CAPTURE](mapping-evan.md#capture) is a separate change.

## Four-channel Neural Mix pre-trigger

The [Deck 1 MIDI Learn list](captures/144-djay-602/learn-deck-1.txt) at lines 610–621 offers
all twelve actions. In `turntableN.unmixerFourTrackChannelK` use deck N = 1–4 and channel
K = 1 drums, 2 bass, 3 harmonic or 4 vocals. Append one suffix from this table.

| Suffix                  | MIDI metadata | Current state | Blinking state    |
| ----------------------- | ------------- | ------------- | ----------------- |
| `ScheduleActive`        | button-toggle | `Active`      | `ActiveScheduled` |
| `ScheduleSolo`          | button-action | `Solo`        | `SoloScheduled`   |
| `ScheduleSoloExclusive` | button-action | `Solo`        | `SoloScheduled`   |

The state prefixes in `MidiModelMetadata.plist` are `turntable.unmixer.fourTrackChannelK`.
Solo and Solo Exclusive share both state keys. There is no separate next-section or loop-end
selector in these twelve keys. `turntable.cancelLoopIn` cancels loop entry, not a stem change.
A declared blinking state alone does not establish that djay sends it to a MIDI destination.

### Isolated MIDI probe

A throwaway CoreMIDI source and destination shared a unique name. The temporary mapping used
that name and a new UUID. It addressed decks on channels 1–4. Each input was a Note On at 127
followed by Note Off about 80 ms later. Each group below runs from drums through vocals.

| Notes | Role                                      |
| ----- | ----------------------------------------- |
| 20–23 | Schedule Active, embedded blinking output |
| 24–27 | Schedule Solo, embedded blinking output   |
| 28–31 | Schedule Solo Exclusive, same output type |
| 40–43 | Standalone output for `ActiveScheduled`   |
| 44–47 | Standalone output for `SoloScheduled`     |
| 60–63 | Standalone output for current `Active`    |
| 64–67 | Standalone output for current `Solo`      |

Standalone outputs used the deck number in place of the generic `turntable` prefix, for
example `turntable1.unmixer.fourTrackChannel1ActiveScheduled`. The mapped range was 0–127.
Do not treat a zero sent while djay quits as cancellation.

### Live result on 6.0.2

**Use the standalone pending bits. Do not promise a specific next section.** The
[playback trace](captures/hidden-cd/playback.log.gz) and
[boundary trace](captures/stem-scheduling/boundary.log.gz) use the same
[JSON lines format](hidden-cd-capability.md#live-playback-with-cd-visible-and-hidden).

Times below are seconds from the start of each trace. `send` gives deck, note and velocity.
`feedback` gives the raw status, note and value. Status 144 is deck A, 145 deck B.

- Playback 99.52–99.55: the mapping editor showed all twelve Deck 1 labels. From 60.49 to
  76.59 each first press set the matching scheduled note to 127. A second press cleared it
  to zero without changing the current stem. This is a **toggle**, not a safe standalone
  cancel. Solo requests also produced brief changes on other pending bits. For example, at
  67.405 the bass Solo request changed 40, 43 and 42 before they settled back to zero.
  Embedded notes blinked even when not armed. They cannot identify a pending action.
- Boundary 15.143: A armed drums inside a one-beat loop. At 15.451 note 60 went to zero,
  note 40 cleared and v2 reported a wrap (302790). The loop remained active. In contrast,
  playback 77.772–83.199 armed drums inside an eight-beat loop and exited before a wrap.
  The pending bit cleared on loop exit without a current-state change.
- Boundary 20.497: A armed vocals. B then played, armed bass and cancelled it on channel 2.
  A stayed armed. At 32.634 A's current vocals and pending vocals both went to zero.
  Adjacent v2 positions were 12.752 and 12.795 s. AX still showed Intro on either side.
  The first sampled Verse was at 25.856 s of music. The action ran, but this does **not**
  prove a trigger on the next named section. There was no MIDI boundary label.
- Boundary 60.890–62.244: A armed bass, paused and still had a pending bit. Eject cleared
  that bit and reset the current stem states. A deck change must not redirect a pending
  cancellation. A new track must not inherit the old pending state.
- Empty C (boundary 13.169) and paused speech C with no AX section label (playback
  45.870–46.507) produced no positive scheduled drums output. A blank label does not
  establish why. No stem-unavailable reason or capability bit was verified. Treat missing
  sections or unavailable stems as unsupported, not a cue to estimate a time.

### Opt-in mapping only

Reserve a separate virtual port with the note groups above, fixed deck channels and no
automatic assignment to S8 controls. Leave CAPTURE, MIC 2 and all mapping revisions alone.
Show the deck, stem and **Pending** only from the standalone scheduled state. Offer **Cancel**
only while that same deck and load still have a confirmed pending action. A second press
can rearm after a boundary, so do not send unattended cancels or retry a toggle.

Wait for
the pending bit to clear and check the current bit to distinguish execution from cancellation.
On disconnect or load change, clear the display and disable the shortcut until resynchronized.
Keep manual controls available. Do not run Solo and Solo Exclusive together because their
pending bits are indistinguishable. No S8 binding or output was tested or added.
