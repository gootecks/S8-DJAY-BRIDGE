---
summary: "Status of the S8 work, the existing Djay setup, upstream projects, hardware boundaries and an index of these notes."
type: overview
---

# Kontrol S8 support (gootecks fork)

This fork extends the S4 MK3 bridge to the Native Instruments Traktor Kontrol
S8. These notes are fork-only: they track the S8 work and are not part of any
upstream pull request.

<?toc
max-level: 2
?>

- [Status](#status)
- [Existing S8 setup with Djay](#existing-s8-setup-with-djay)
- [Upstream projects](#upstream-projects)
- [Hardware boundaries](#hardware-boundaries)
- [Documents](#documents)
- [Prior research outside this repo](#prior-research-outside-this-repo)

<?/toc?>

## Status

| Area               | State                                                                                                                                             | Details                                                               |
| ------------------ | ------------------------------------------------------------------------------------------------------------------------------------------------- | --------------------------------------------------------------------- |
| S4 MK3             | Unchanged from upstream `v0.2.1-beta.1`; device-profile seam added (#5).                                                                          | [s4-coupling-audit.md](s4-coupling-audit.md)                          |
| S8 detection       | `--device s8 --raw` reads interface 5 and never writes (#12).                                                                                     | [hardware-notes.md](hardware-notes.md)                                |
| S8 input           | All 191 controls captured and decoded (#10, #12).                                                                                                 | [S8 input](#s8-input)                                                 |
| S8 Djay mapping    | Generated, translated and checked in Djay (#14, #15).                                                                                             | [S8 Djay mapping](#s8-djay-mapping)                                   |
| S8 LEDs            | Deck LEDs checked on the S8 (#22, #23); remaining parity rows are in #220. Framing and byte map checked (#21); VU, `0xF3` and `0xF4` open (#123). | [mapping.md](mapping.md#led-feedback), [led-output.md](led-output.md) |
| S8 screens         | Library views and deck pages checked on the S8; see the open checks below.                                                                        | [S8 screens](#s8-screens)                                             |
| Motor, jog tension | Not applicable: the S8 has touchstrips, not platters.                                                                                             |                                                                       |
| Clippy gate        | Upstream `main` fails `-D warnings` on Rust 1.99.1 (pinned); tests pass (#28).                                                                    |                                                                       |

### S8 input

On macOS the S8 sends HID input alongside MIDI mode. CUE and the display
buttons send HID but no MIDI. All 191 controls were captured with the agent
stopped, with corrections to both sources (#10,
[input-capture.md](input-capture.md)). The bridge applies those corrections
and decodes every verified control in `--raw`. A fixture test replays the
capture through the decoder (#12). `mise run s8:raw` runs the read-only log.

### S8 Djay mapping

The bridge holds a catalog and generates a default mapping from it
(`--generate-mapping <path> --device s8`, [mapping.md](mapping.md), #14).
`--device s8 --midi full` translates S8 input to that mapping's MIDI on
`Kontrol S8 MIDI Full` and writes nothing to the S8 unless `--s8-leds` is
given ([LED feedback](mapping.md#led-feedback), #15, #22). `mise run s8:midi`
runs it without that flag.

Five attended checks in Djay on 2026-11-10 covered the mapping
([translator-validation.md](translator-validation.md)). The touchstrip keeps
its absolute 7-bit encoding (#13). The booth output is still open. Evan r5 is the
gig mapping, with r4 for rollback. Its CAPTURE buttons move the downbeat on A
or B only, not C or D ([#147](dj-rig-0.7.0-validation.md#evan-r5)).
The checked mapping is kept in [mappings/](mappings/README.md).

Follow the [safe S8 handoff](user-guide.md#safe-s8-handoff) before `mise run s8:midi`.
Check both panels with Controller Editor and NIHardwareAgent running, then save
and quit Controller Editor normally before starting the bridge. A Mac without
the repository runs the S8 from `Kontrol S8 Bridge.app`, which
`mise run s8:app` builds ([app.md](app.md), #16). The [V1 kit](kit.md)
(#131) is historical packaging evidence, not the V2 distribution target.
A working Controller Editor setup exists
([below](#existing-s8-setup-with-djay)).

### S8 screens

The S8 MIDI needs NIHardwareAgent. So direct screens mean the bridge runs the
whole S8 (#26, [agent-stop-validation.md](agent-stop-validation.md)). With the
agent stopped, interface 6 claims cleanly
([screen-claim-validation.md](screen-claim-validation.md)). Both panels show
the frames our tools send: run-length frames and full frames of raw RGB565
([screen-frame-validation.md](screen-frame-validation.md)).

Repeated frames work with a held claim, and so do partial updates (#43,
[screen-stream-validation.md](screen-stream-validation.md)). The ceiling is
about 60 full frames per second in total, so 30 per panel with both in use.
The bridge shows frames from stdin on both panels and stops cleanly on Ctrl-C
(#44, [screen-transport-validation.md](screen-transport-validation.md)).

The app renders the library views from djay's sidebar (#48–#50). The display
buttons and screen encoders drive that sidebar on the S8 (#51,
[display-buttons-validation.md](display-buttons-validation.md)).
`S8Host --screens` draws the library views and one deck page from live djay
data and sends them to the bridge (#27, [panel-views.md](panel-views.md)).
One run on the S8 checked it
([panel-views-validation.md](panel-views-validation.md)). Two runs compared the
deck pages with djay's deck data
([deck-data-validation.md](deck-data-validation.md)).

- The S8 acceptance batch (#220) tracks fast encoder turns, playback progress
  during sidebar changes and the remaining mapping and LED checks. Legacy
  and section cue colours also need separate work (#101).
- The One Deck return check (#93) and the original clock and latency baseline
  carry forward to the clean-Mac comparison (#219).
- Short attended runs and scripted djay checks remain in #108.
  `mise run s8:screen-batch plan deck:101:11 panel:90:13` prints a plan
  and uses no hardware. `mise run s8:djay-compare` with no arguments is a
  software-only comparison. Neither is a hardware result.
- Keep Browse loading disabled until protected loading verifies the exact
  displayed recording on [A/B](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/215).
  [C/D loading](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/216) is separate.
- Build 123 on a second Mac passed a normal Stop, both PLAY LEDs and both
  panels, and a Force Quit. It was not a clean, toolchain-free run, and is not
  blanket parity. The clean second-Mac run and the combined MIDI, deck LED and
  both-screen check for the V2 bundle are still open (#175).
- Four-deck performance evidence belongs in
  [#158](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/158).
  A Browse refusal does not prove the exact displayed recording or the named
  target deck.

### DJ Rig V2

[DJ Rig 0.8.1](https://github.com/gootecks/S8-DJAY-BRIDGE/releases/tag/dj-rig-v0.8.1)
is not ready for sets. Its [S8 acceptance batch][batch] remains open.
The [0.8.0 results](captures/batch-270/README-tier3.md) record the remaining gaps
in #270, including deck A telemetry (#288) and a second Start click (#289).

`mise run rig:app` builds DJ Rig from source. The regular window shows live decks
or an opt-in, laptop-only offline example. Starting the S8 requires
confirmation.

In 0.8.1, one confirmation saves one show revision
on **Promote** or **Restore**. An older preview cannot replace the restored
show (#280). With all decks paused, protected Browse checks an unchanged row
without waiting for a panel redraw (#282). If another deck blocks a load,
the refusal names that deck and explains why (#281).

On the S8, #294 still needs to verify Promote and Restore, a Browse press
without an extra encoder turn, the refusal text and a manual retry after
recovery. A mismatched selection or missing deck evidence must send no MIDI.

[batch]: https://github.com/gootecks/S8-DJAY-BRIDGE/issues/294

A second development Mac passed the scoped bundle check (#175),
not a clean, toolchain-free run. See #219 for clean-Mac start and rollback
and #220 for the remaining attended checks.

Keep preparing with V1 independently of V2. The first performance milestone
is playing an ordinary set without touching the laptop once set up, not
laptop-free startup or recovery.

The Bridge owns the native app, controls, rendering, device I/O and the
performance experience. djaykit owns music intelligence, recording identity,
analysis, discovery and the sole local OSC receiver. V2 uses one `deck-state/2`
subscription, tracks source age per deck and shows no stale track data. It
doesn't fall back to Accessibility or depend on the feed for manual MIDI and
LED feedback.

**Session details** lists source age, generation and transport evidence for all
four decks. Gaps are sampling gaps, not display latency. DJ Rig
[starts its bundled service](app.md#connect-live-deck-data) unless one is already
running. DJ Rig can replace its own receiver without restoring old deck data.

**Automatically refresh missing titles at startup** is off by default. It allows
one attempt with the bundled receiver, fresh evidence that A–D are stopped,
the rig unlocked and the S8 stopped. A connection alone does not restore titles.
[Recovery checks (#218)](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/218)
showed titles at startup but not after receiver loss with the S8 running.

DJ Rig has independent panel pages, pins, local and linked browsing and a layout
composer ([app.md](app.md#dj-rig-panels-177), [DESIGN.md](DESIGN.md)). Panel buttons
work independently of the [Browse knobs](user-guide.md#browse-knobs). Keep both in
djay or route one to its panel. The left and right Browse returns and left
temporary list passed scoped [attended checks](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/202)
with paused tracks and no load.

[Browse](user-guide.md#browse-knobs) remembers separate positions
and explains why a native load was refused. DJ Rig now reports when macOS
blocks the drag ([#248](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/248)).
A grant for djay alone does not allow it. A controller can reconnect after a
failed attempt. Sending zero from an assigned MIDI knob leaves held buttons down.

[Coach](user-guide.md#coach-and-waveforms) keeps the A/B mix pair separate from
the S8 partner. In source, the phrase chip explains why timing is unavailable,
separately from audibility. Matching reported BPM doesn't guarantee a prediction.
The reason chip is not yet checked on the S8.

**NEXT UP** shows ranked suggestions from the offline `next-up.json`
file. Verified C/D waveforms can scroll across adjacent sections of analysis.
**Close / Stop**, display loss and Mac sleep disarm audience output.
The [validation record](dj-rig-0.7.0-validation.md) separates attended checks on
0.6.0 builds from the live djay check on 0.7.0.

The [morning checklist](rig-overnight-validation.md) separates offline previews from
the packaged and attended checks for the new layouts, browser, shows and lock. See
[Setup](app.md#dj-rig-controls-shows-and-lock-176) before changing a working rig.

The dashboard stays an analytics surface; V2 does not recreate it in Swift.

- [0.6.0 S8 acceptance batch (#220)](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/220)
  includes the outstanding 0.5.0 rows.
- [Laptop-free set rehearsal (#221)](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/221)
- [Separate venue output rehearsal (#187)](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/187)

Track the work on the [DJ Rig board](https://github.com/users/gootecks/projects/6)
and the [Kontrol S8 Bridge board](https://github.com/users/gootecks/projects/4).

## Existing S8 setup with Djay

The S8 already works in Djay without the bridge. NIHardwareAgent runs a
Controller Editor MIDI template, based on Evan's Traktor Kontrol S8 layout. It
publishes the control MIDI on its virtual `Traktor Kontrol S8 Input` port. A
hand-tuned Djay mapping receives it: `Evan's Traktor Kontrol S8 1.1`, with the
endpoint name `Traktor Kontrol S8`. This setup is in regular use for sets.

- The bridge must not disturb that setup. Its S8 endpoint
  (`Kontrol S8 MIDI Full`) and mapping file name
  (`Kontrol S8 Bridge.djayMidiMapping`) differ from it; a unit test enforces
  this.
- The bridge's Evan layout follows that mapping, with its own addresses
  ([mapping-evan.md](mapping-evan.md),
  [#65](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/65)). The generated
  default layout follows the stock S8 functions instead ([mapping.md](mapping.md)).

## Upstream projects

```mermaid
flowchart LR
  EU[RufusIbiza/Encdr] -->|fork| EF[gootecks/Encdr<br/>../Encdr, v0.8.4]
  EF -->|git dependency, branch pin/5d7a689-deviceid-default<br/>5d7a689 + 675c70c| BF
  EU -->|git dependency, rev 5d7a689| BU[jtoronto/S4MK3-HID-MIDI-BRIDGE]
  BU -->|fork| BF[gootecks/S8-DJAY-BRIDGE<br/>this repo]
  EF -.->|research, descriptor fixes| BF
```

- Upstream's bridge depends on upstream Encdr by git revision. This fork
  pins a gootecks/Encdr branch that is `5d7a689` plus one upstream commit
  (`675c70c`, `Default` for `DeviceId`), needed by the S8 descriptor
  corrections (#12). Other Encdr changes needed for the S8 should become PRs
  to RufusIbiza/Encdr before the bridge pins them.
- `../Encdr` holds S8 research: `encdr/descriptors/ni_kontrol_s8.json`,
  `docs/hardware/ni_kontrol_s8.md`, `docs/hardware/attempts/`,
  `s8_discovery/`, and the `examples/kontrol_s8/` probes.

How to keep contributions acceptable upstream: [upstream-workflow.md](upstream-workflow.md).

## Hardware boundaries

- Reading HID input in shared mode is passive. Everything else is output:
  LED/interrupt-OUT reports, feature reports, EP0 control transfers, bulk
  screen traffic and motor commands.
- No S8 output without a written, bounded test plan and explicit approval.
  Issues that need output carry the `hardware-write` label.
- Never touch interface 4 (DFU), firmware updaters, or USB/MIDI mode switches.
- Do not stop or replace NIHardwareAgent, Controller Editor templates or Djay
  mappings without explicit scope. Preserve user-edited mappings.
- Unit tests, generated mappings and successful HID writes do not prove
  physical behaviour; label untested behaviour plainly (see `AGENTS.md`).

## Documents

The notes are listed in [`INDEX.md`](../../INDEX.md) at the root of the repository, by type,
with their summaries and issues. It also lists the READMEs next to the code and upstream's
documents.

## Prior research outside this repo

An earlier passive-capture investigation of S8 screens with Djay included an
NI frame-format audit. Its G1–G10 write gates and display envelope findings
fed #26. A prototype for reading Djay deck data and drawing 480×272 pages
was the starting point for #45.
