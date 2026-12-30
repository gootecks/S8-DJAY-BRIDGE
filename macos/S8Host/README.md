---
summary: "V1 developer host for the Rust bridge, djay sidebar controls, and optional Kontrol S8 screen and LED output."
type: readme
issues: [27, 51]
---

# S8Host

Runs the V1 Rust bridge as a child process. It drives djay's sidebar from the Kontrol S8
display buttons and screen encoders. With `--screens` it shows the sidebar on the S8 panels.
This is not DJ Rig V2; use the [DJ Rig guide](../../docs/s8/user-guide.md#trying-dj-rig)
for that app. Do not run S8Host alongside another bridge or DJ Rig. Use the
[V1 kit](../../docs/s8/kit.md) for its launcher and driver handover.

```sh
swift run --package-path macos S8Host --bridge target/release/s4mk3-hid-midi-bridge
swift run --package-path macos S8Host --bridge target/release/s4mk3-hid-midi-bridge \
  --screens --layout default
swift run --package-path macos S8Host --check
swift run --package-path macos S8Host --replay docs/s8/fixtures/panel-views --records /tmp/records
```

- Starts the bridge with `--device s8 --midi full --until-stopped --app-events`, plus
  `--s8-screens-stdin` with `--screens` and `--s8-leds` with `--leds`. The optional
  `--layout default` or `--layout evan` passes the layout to the bridge. Match it to
  the V1 template and mapping in use.
- Applies the bridge's `S8_CONTROL` stdout lines through `DjaySidebar` (Accessibility).
  Every other bridge line is passed through to stdout. Bridge stderr is inherited.
- `--screens` sends screen frames to the S8. S8Host reads the sidebar after waiting controls
  are applied, during a fast encoder turn, and every `--poll` seconds (default 1). It renders
  both panels with `S8Views` and writes changed panels to the bridge's stdin as `S8FR` records.
  `--deck N` puts deck N (1–4) on the right panel, read every 0.25 s through `DjayDecks`.
  `--log-deck-polls` writes one stderr line per deck read. See [Deck poll log](#deck-poll-log).

- `--leds` sends deck LED reports to the S8: the bridge shows djay's state on the deck
  buttons, pads and touchstrips (`docs/s8/mapping.md`).
- `--replay DIR --records OUT` needs neither djay nor the S8. It runs the snapshot files of
  `DIR` in name order through the same panel code. It writes the records of each as
  `OUT/<name>.s8fr`. `DIR/decks/<name>.json` is the deck snapshot for that state.
- Needs Accessibility access for the terminal or app that runs it and a running djay Pro.
  It checks both at start and exits with a message if either is missing. `--check` does
  only that: it shows the macOS prompt for Accessibility access when it is missing, starts
  no bridge and sends nothing. `docs/s8/kit.md` uses it before it stops `NIHardwareAgent`.
- Stops the child on SIGINT, SIGTERM and when its own stdin closes. The session stops
  first: its timers are cancelled and no further record is written, without waiting for a
  read or write that is in progress. With `--screens` it then closes the bridge's stdin, so
  the bridge sends its black exit frames and exits by itself. SIGINT follows after 5 s and
  SIGTERM after 10 s if it has not. Without `--screens` it sends SIGTERM immediately.
  S8Host itself never stops or starts `NIHardwareAgent`; use the V1 kit for handover.
- Exit status: the bridge's; 2 for wrong arguments, 3 without Accessibility access or djay,
  4 when the bridge cannot be started, 1 when a replay fails.

| File                | Role                                                                      |
| ------------------- | ------------------------------------------------------------------------- |
| `main.swift`        | Argument check, start-up checks, signals, bridge output loop.             |
| `HostOptions.swift` | Command-line flags.                                                       |
| `Bridge.swift`      | The child process: arguments, stdin records, stop order.                  |
| `LiveWiring.swift`  | Connects `DjaySidebar`, `DeckMonitor` and the bridge to a `PanelSession`. |
| `Replay.swift`      | Snapshot files to record files.                                           |

## Deck poll log

```text
S8Host: deck poll gap=- read=0.090 ax=0.060 library=0.025 lookup=yes state=paused deck=2
```

- `gap`: seconds since the previous poll started, or `-` for the first poll.
- `read`: total read time, including the Accessibility pass, any lookup and deck
  bookkeeping. In a multi-deck preview, it excludes work specific to other decks.
- `ax`: time to read and parse the deck labels through Accessibility. When previewing two
  decks, they share this pass.
- `library`: time spent in the library lookup, or `-` when skipped. `lookup=yes` means the
  lookup ran, even if it found no match; `lookup=no` means it did not run.
- `state`: `playing` or `paused` as reported by Accessibility, `empty` if no track is
  loaded, or `unavailable` if the deck could not be read.
- `deck`: djay's deck number. Times are elapsed seconds to three decimal places.

To log without the S8, redirect the preview stream to a file. It opens no device and
writes the same fields to stderr with the `S8Preview:` prefix.

```sh
swift run --package-path macos S8Preview --stream right=2 --seconds 3 --log-deck-polls \
  > /tmp/deck.s8fr
```

## Queues

`PanelSession` (target `S8Session`) runs a session on three serial queues, so that a slow
part does not hold up the others:

| Queue   | Work                                                                                               | Blocks on                            |
| ------- | -------------------------------------------------------------------------------------------------- | ------------------------------------ |
| Sidebar | Applies controls, reads the sidebar during turns, after the last event and every `--poll` seconds. | Accessibility calls for the sidebar. |
| Deck    | `DeckMonitor.poll()` every 0.25 s.                                                                 | Accessibility calls for the decks.   |
| Output  | Renders both panels and writes the changed records to the bridge.                                  | The bridge's stdin pipe.             |

- The sidebar queue hands over one sidebar snapshot; a newer one replaces an unsent one.
  The deck queue only asks for a redraw. The output queue takes the deck state from
  `DeckMonitor.snapshot`, which reads no Accessibility.
- At most one redraw runs and one waits. While a write is blocked, any number of updates
  become one redraw of the newest state.
- All three serve one djay process, so Accessibility calls of the sidebar and deck queues
  can still slow each other inside djay. `--log-deck-polls` measures it.

Targets:

- `S8Control`: line parser, button-to-action mapping, encoder accumulator, no Accessibility.
- `DjaySidebar`: Accessibility reading and actions.
- `DjayDecks`: deck state.
- `S8Views`: rendering and records.
- `S8Session`: queues, no Accessibility and no child process.
- `S8Host`: this executable.

Controls: `docs/s8/display-buttons.md`. Panels: `docs/s8/panel-views.md`.
