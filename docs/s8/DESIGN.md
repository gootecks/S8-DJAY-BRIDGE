---
summary: "Design system of the DJ Rig panel pages: 480x272 grid, tokens, shared components, the rig-layout/1 sharing format and its validation."
type: reference
issues: [101, 162, 177, 184, 185, 186]
---

# DJ Rig panel design

This reference describes DJ Rig's panel design in 0.9.2 and the evidence each view uses.
See [operating modes and checks](user-guide.md#trying-dj-rig). Matching Mac renders and
panel bytes are not proof of physical readability or timing.

<?toc
max-level: 2
?>

- [Model](#model)
- [Grid and safe area](#grid-and-safe-area)
- [Tokens](#tokens)
- [Shared components](#shared-components)
- [Waveform and progress](#waveform-and-progress)
- [Layout document](#layout-document)
- [Validation](#validation)
- [Layout Studio](#layout-studio)
- [Limits](#limits)

<?/toc?>

## Model

The workspace gives each surface (left or right panel) its own display state. It resolves
the deck, page and layout for that surface, then supplies the data to draw. The same
`RigPageRenderer` renders a `RigPageInput` for panel output, the app and Layout Studio.
Display choices do not retarget transport or load a track.

- Left follows the physical A/C selector and right follows B/D unless that side's deck is
  pinned. A page pin is separate: it fixes the page, not the deck. Each surface remembers
  explicit page choices per deck when unpinned.
- The active page is the temporary overlay, pinned page, remembered deck page, matching
  transport rule, or Deck, in that order. **Automatic** in the page menu clears a remembered
  page when a rule is configured and the page is not pinned. Rules apply only to fresh,
  positively loaded decks with observed play or pause. A stale, unknown, unloaded or
  estimated reading does not select a rule.
- Linking mirrors explicit page choices, not decks, transport rules or automatic overlays.
  Browse opens only on the initiating side by default; a pinned page refuses automatic
  overlays. Explicit expansion shows the list on both sides. Dismissing it restores each
  side's prior overlay without replacing its underlying page choice or browser state.
- Local browsing has a separate source, sort, filter, selection and scroll context per
  side. Search previews edits; cancelling restores the prior source, options and cursor.
  The cursor follows row identity rather than title or rank, and a missing selection is
  labelled. Optional linked browsing reads the supported focused djay list while Browse
  is active and keeps its state separate from the local browser.

## Grid and safe area

All coordinates are pixels with a top-left origin on a 480x272 panel.

| Item           | Value                                      |
| -------------- | ------------------------------------------ |
| Page strip     | Top 34 px, owned by the renderer           |
| Safe area      | x 4 to 476, y 34 to 268                    |
| Minimum main   | 200x96                                     |
| Minimum footer | 160x28                                     |
| Overlap        | Main and a visible footer must not overlap |

Both regions must use whole pixels and fit the safe area, even when the footer is hidden.
Hiding the footer permits overlap but does not automatically resize the main region.

## Tokens

The only token a layout sets is the accent colour. Text, dim, faint and warning colours
belong to the renderer, so a shared layout cannot make text unreadable.

- `accent`: six hex digits, for example `00A8FF`. The contrast against black must be at
  least 3 (WCAG ratio); darker colours are rejected.
- Themes are named accents: Blue `00A8FF`, Amber `FFB832`, Green `3DDC84`, Magenta
  `FF4FB0`, Teal `20D0C0`.
- Presets are named region frames: Standard (main 472x182, footer 472x46), Focus with a
  slim footer, Partner with a tall footer, and Side footer (main 308x232, footer 160x232).
  Choosing a preset changes frames only; it keeps the current accent and widget choices.

## Shared components

| Component  | Role                                                   |
| ---------- | ------------------------------------------------------ |
| Page strip | Fixed tabs with the active page highlighted.           |
| Main       | Deck information, Coach comparison or the active list. |
| Footer     | Partner deck, current deck status, or none.            |

Main and footer content are clipped to their frames. Where space allows, deck status uses
text as well as colour: PLAYING or PAUSED, `(EST.)` for estimated transport, ENDING or
ENDED near the end, and "Time unknown" when timing is absent.

Deck and Browse use the selected surface deck. Their partner is the other deck on that
side when track metadata is available. Coach instead shows an explicit left/right mix pair,
A/B by default, independent of selector and pin. Faders and audibility do not gate phrase
timing. The comparison header gives priority to a fresh prediction for the focused deck's
next section against the reference deck: **PHRASE LOCKED** or a signed offset in beats.

Without a prediction, the dim chip names one missing input or action. Check the mix
pair, deck data, playback and loops first. Then compare reported Coach tempos against
a threshold of 0.5% of the lower BPM. This comparison doesn't verify live tempo.
Both decks need beat and bar data, but only the focus needs current and next sections.
When there's no specific reason to show, use **PHRASE · No fresh prediction**.

Browse names its source and target deck. Most sources are **Browse only**.
When a side's knob is routed to DJ Rig, turning in independent Local Library can
align the djay main-table selection; a press can request a
[protected load](exact-load-validation.md#protected-local-loading). The panel
and Mac mirror retain the selection on refusal and show the reason and recovery
when available. Recovery feedback is not load authorization. Linked Browse is
navigation only, and an unrouted knob still follows djay's MIDI mapping.

Up Next, Requests and Parking are separate local lists. Next Up displays the
order from a `next-up/1` export for a fresh, identified playing reference deck.
It does not rank candidates itself, fetch an online catalog or load a track.
Those pages and availability messages are drawn in the main region, not the footer.

## Waveform and progress

A layout can select `waveform` instead of `standard` for Deck. In the workspace this mode
is for C/D. A/B and a C/D deck without a matching fresh, loaded panel reading use the
standard deck view. The waveform view fits within the main frame at its original aspect
ratio and does not change the footer or page strip.

Live timing and waveform samples are separate. Peaks require independent proof matching
the feed session, deck, load generation, recording identity, digest and duration. A
replacement load, stale feed or mismatched proof cannot reuse the prior peaks. If the
recording is ambiguous or proof is missing, the view uses known elapsed time and only
draws track progress when both position and positive duration are known. Unknown position
or duration is shown as unknown. No peaks, beat markers or cues are invented.

The standard and waveform views mark saved cues independently of peaks. Each flag needs
a fresh load with a single resolved library ID and a matching track duration. A solid
flag uses the stored RGB colour. A hollow flag means no usable colour was saved. It
does not assume a numbered palette or a section colour. The feed itself has no cues.

Verified tiles provide a track overview and, where the window is covered, scrolling detail
around a fixed centre playhead. If the window is not covered, the view reports that instead
of filling in detail.

Zoom changes only the detail span on a verified C/D waveform.
Each deck keeps its own setting across page changes, not across loads. The span defaults
to 8 seconds and ranges from 0.25 to 120 seconds. A half turn of an assigned encoder
halves or doubles the span. List navigation does not change the zoom.

## Layout document

A shared layout is data-only JSON, at most 64 KiB. `rig-layout/1` is the only accepted
schema. It also accepts older version 1 documents that omit the optional widget choices
and page rules: the footer defaults to `partner`, Deck to `standard`, and no rules run.
Omitted `surfaces` and `requires` are empty. An explicit `null` is not omission.

```json
{
  "schema": "rig-layout/1",
  "name": "Focus amber",
  "layout": {
    "accent": "FFB832",
    "main": { "x": 4, "y": 36, "width": 472, "height": 200 },
    "footer": { "x": 4, "y": 240, "width": 472, "height": 28 }
  },
  "surfaces": {
    "right": {
      "accent": "FFB832",
      "main": { "x": 4, "y": 36, "width": 308, "height": 232 },
      "footer": { "x": 316, "y": 36, "width": 160, "height": 232 },
      "footerModule": "status",
      "deckMode": "waveform"
    }
  },
  "pageRules": {
    "right": { "idle": "coach", "playing": "deck" }
  },
  "requires": { "widgets": ["main", "footer"], "providers": ["deck-state"] }
}
```

- `layout` is the base; `surfaces.left` and `surfaces.right` each replace the whole layout
  on their side. A variant includes its own accent and frames, not just the changed fields.
- `footerModule` accepts `partner`, `status` or `hidden`. `deckMode` accepts `standard` or
  `waveform`. Other pages keep their own bodies.
- `pageRules` is separate from `surfaces`. A rule can apply on a side that still uses the
  base layout. The only valid page choices for both `idle` (observed paused) and `playing`
  (observed playing) are `deck` and `coach`.
- `requires` declares dependencies using the capability names below. It checks what this
  rig supports, not present hardware, permissions, service health or data for a track.
  Missing data still falls back on the affected page without blocking the other panel.

- `pages`: `coach`, `deck`, `browser`, `upNext`, `requests`, `parkingLot`, `nextUp`
- `widgets`: `main`, `footer`, `page-strip`, `partner-footer`, `status-footer`, `waveform`
- `providers`: `deck-state`, `local-library`, `linked-library`, `waveform-analysis`
- `actions`: `page`, `browse`, `select-deck`, `page-rule`, `zoom-waveform`
- `hardware`: `s8`
- `integrations`: `djay`, `djaykit`

## Validation

Import checks the size, JSON shape and known keys before validating the decoded document.
Problems are reported without partially importing a document. These checks reject:

- Unsupported schema, a blank name, a name longer than 40 characters, or control characters.
- Unknown fields or invalid types or choices. Only `left` and `right` are valid surface
  and rule keys.
- Invalid geometry or accent in the base or either variant, even if that side is not being
  previewed.
- Unknown capability names in `requires`, reported as "Not available in this rig".

Export checks the document and the encoded size. A file edited by a person or an agent
goes through the same checks and has no way to apply itself.

## Layout Studio

Studio edits a draft of the whole layout document. Import and shelf reuse replace that
draft only after validation. **Apply** changes the workspace's layout; **Cancel** leaves
the performing layout alone. Apply is disabled for an invalid draft or while Performance
Lock is on. Export writes a draft file without applying it.

- **Base**, **Left** and **Right** select the edit target. Editing a side's layout creates
  a full override from the effective layout. **Remove override** returns the layout to
  Base without removing that side's separate page rule. **Reset** sets the target to
  Standard; it does not clear the document's name, requirements or rules.
- Drag a region or a corner handle, or edit X, Y, W and H. Edits round to pixels and
  clamp to the minimum size and safe area, and moves that overlap a visible region
  are refused. Use the Page inspector to choose the footer, Deck view and side rules.
- Preview uses the selected draft layout and either the current workspace page or a
  manually chosen page. It does not apply draft rules. Use observed DJ Rig data or the
  labelled partner simulations (empty, playing or near end). Simulation replaces the
  input and supplies no waveform proof. The draft preview sends nothing to the S8.
- The local shelf saves named layouts and accent themes; saving replaces the same name.
  Saving to the shelf or exporting a file is separate from Apply and is not undone by
  Cancel. Reusing a theme changes the selected target's accent only.
- Apply saves the previous performing document before replacing it. If that save fails,
  nothing changes. **Restore previous layout** stages that single prior document;
  **Apply** confirms the rollback. A rollback in turn saves the document it replaces.

## Limits

Layouts choose among built-in pages and widget slots. They do not package new widget code,
provider implementations, general themes or executable extensions. A layout file is not
a full show or a driver SDK.

Protected Browse requires a verified local recording
and a visible, confirmed empty target; a stale or unknown reading cannot prove empty.
Preview and replay cannot authorize loads. [Physical recovery on 0.9.2](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/328)
is still pending. App renders do not establish actual screen behaviour or player synchronisation.
