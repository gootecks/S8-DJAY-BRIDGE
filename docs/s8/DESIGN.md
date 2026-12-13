---
summary: "Design system of the DJ Rig panel pages: 480x272 grid, tokens, shared components, the rig-layout/1 sharing format and its validation."
type: reference
issues: [184, 186, 177]
---

# DJ Rig panel design

This note defines what a DJ Rig page is made of and what a shared layout may change. It
describes the source on the #177 branch. Nothing here has been checked on a physical S8
panel.

<?toc
max-level: 2
?>

- [Model](#model)
- [Grid and safe area](#grid-and-safe-area)
- [Tokens](#tokens)
- [Shared components](#shared-components)
- [Layout document](#layout-document)
- [Validation](#validation)
- [Composer](#composer)
- [Not built](#not-built)

<?/toc?>

## Model

Every panel resolves the same chain: workspace, surface, page, widget. A surface is one
panel side. A page is a `RigPage`: Coach, Deck, Browse, Up Next, Requests, Parking and
Next Up. A page draws a main widget and a footer widget inside one layout.

- One definition, one renderer. `RigPageRenderer` draws the same `RigPageInput` for the
  S8 panel and for the preview in the app and the composer.
- A surface follows the physical A/C (left) or B/D (right) selector unless the user pins
  a deck or a page. A pin belongs to the surface, not to the selector.
- Pages draw only data they were given. A missing value is drawn as unknown, never as a
  guess.

## Grid and safe area

All coordinates are pixels with a top-left origin on a 480x272 panel.

| Item           | Value                            |
| -------------- | -------------------------------- |
| Page strip     | Top 34 px, owned by the renderer |
| Safe area      | x 4 to 476, y 34 to 268          |
| Minimum main   | 200x96                           |
| Minimum footer | 160x28                           |
| Overlap        | Main and footer never overlap    |

Frames use whole pixels. A frame outside the safe area, smaller than its minimum or
overlapping the other region is invalid.

## Tokens

The only token a layout sets is the accent colour. Text, dim, faint and warning colours
belong to the renderer, so a shared layout cannot make text unreadable.

- `accent`: six hex digits, for example `00A8FF`. The contrast against black must be at
  least 3 (WCAG ratio); darker colours are rejected.
- Themes are named accents: Blue `00A8FF`, Amber `FFB832`, Green `3DDC84`, Magenta
  `FF4FB0`, Teal `20D0C0`.
- Presets are named region frames: Standard (main 472x182, footer 472x46), Focus with a
  slim footer, Partner with a tall footer, and Side footer (main 308x232, footer 160x232).
  Choosing a preset keeps the current accent.

## Shared components

| Component  | Role                                                                     |
| ---------- | ------------------------------------------------------------------------ |
| Page strip | The top 34 px, drawn by the renderer; a layout cannot move it.           |
| Main       | The page body: deck view, Coach columns, or a list with its source name. |
| Footer     | Compact partner deck, or the list status line.                           |

Status is stated in text as well as colour: PLAYING or PAUSED, `(EST.)` for an estimated
transport, ENDING with the time left, and "Time unknown" when no time exists. Lists show
the source name, the row count and "Browse only".

## Layout document

A shared layout is a JSON file, `schema` `rig-layout/1`, with data only and no code. The
file is at most 64 KiB.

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
      "footer": { "x": 316, "y": 36, "width": 160, "height": 232 }
    }
  },
  "requires": { "widgets": ["main", "footer"], "providers": ["deck-state"] }
}
```

- `layout` applies to both panels. A `surfaces` entry for `left` or `right` overrides it
  for that side, so one definition renders per surface.
- `requires` lists what the layout needs from the rig: `pages`, `widgets`, `providers`,
  `actions`, `hardware` and `integrations`.
- This rig offers these capabilities:

| Kind         | Names                                                   |
| ------------ | ------------------------------------------------------- |
| pages        | the seven `RigPage` names, such as `coach` and `upNext` |
| widgets      | `main`, `footer`, `page-strip`                          |
| providers    | `deck-state`, `local-library`, `linked-library`         |
| actions      | `page`, `browse`, `select-deck`                         |
| hardware     | `s8`                                                    |
| integrations | `djay`, `djaykit`                                       |

## Validation

Import decodes and checks the whole file before anything changes. It reports every
problem and applies nothing when one exists.

- Not a JSON object, too large, or wrong structure.
- Unknown keys at any level.
- Unsupported schema, or a name that is not 1 to 40 printable characters.
- A layout or surface frame that is fractional, outside the safe area, too small or
  overlapping; an accent that is not six hex digits or is too dark.
- A surface key other than `left` or `right`.
- A `requires` entry the rig does not have, reported as "Not available in this rig".

Export checks the same rules first and refuses an invalid layout.

## Composer

The layout composer is a sheet in DJ Rig. It edits a draft; **Apply** writes it and
**Cancel** discards it. **Apply** is disabled while any part of the draft is invalid.

- The preview is drawn by the panel renderer from the app's sample data. Nothing is sent
  to the S8.
- Choose **Base**, **Left** or **Right** to edit. Left and Right show the effective frames,
  which are the base until you change them; the first change creates an override for that
  side. **Remove override** returns the side to Base.
- Drag a region to move it or resize it, or type X, Y, W and H. A move that would overlap
  the other region is refused with a message.
- Pick the page, a preset, a theme or an accent. **Reset** returns to Standard.
- Preview data can be the sample as supplied or a simulated partner (empty, playing, near
  end). A simulated preview is labelled SIMULATION and uses invented data.
- **Import** and **Export** read and write `rig-layout/1` files.
- Import loads the whole document: base, per-side `surfaces` overrides, requirements and
  name. Apply and Export validate all of it and keep requirements, the name and any side
  you did not touch.

## Not built

- Agent-written edits with recoverable revisions, and rollback of a layout.
- Sharing of modules, workspaces and themes beyond one accent. Only layouts share today.
- Per-widget composition: pages are fixed, only the main and footer frames move.
- Extensions or a driver SDK. A layout document can never carry executable code; any
  executable extension would need its own permission model first.
- Checks on the S8 panels. The preview is a laptop render.
