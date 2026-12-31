---
summary: "DJ Rig release and S8 validation status, V1 and Controller Editor fallback, upstream projects, and hardware boundaries."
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

- **[DJ Rig V2](#dj-rig-v2):** 0.9.2 is available as an Apple Silicon preview download.
  Keep V1 for sets and rollback.
- **Audience from source:** Visual, Countdown and Now Playing are independent
  switches shared by the Mac and both private S8 panels. All off stays armed in black;
  the private controls distinguish enabled from visible
  ([#358](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/358)).
  Now Playing has Fixed, Dominant, Split and Follow Faders layouts; older shows keep Fixed
  ([#357](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/357)).
  Artwork, title and artist are separate from the permission to share text
  ([#348](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/348)).
  These features and recovery diagnostics are not in the 0.9.2 download. See the
  [operator guide](user-guide.md#audience-output) and
  [private validation record](audience-207-validation.md).
- **S8 crossfader assignments from source:** Start leaves djay's assignments
  unchanged with either preset. This fix is not in the 0.9.2 download. See
  [crossfader setup](user-guide.md#controls-default-layout)
  ([#346](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/346)).
- **Kontrol S8 Bridge V1:** build the menu-bar app from source; see the
  [user guide](user-guide.md) and [app guide](app.md).
- **S8 hardware:** [input](#s8-input), [mapping](#s8-djay-mapping) and
  [screens](#s8-screens) have scoped checks. Deck and touchstrip LEDs and mixer CUE
  feedback are supported. Mixer VU and other mixer LEDs are not implemented; see
  [mixer research](led-output-mixer.md) for what was and was not settled.
- **S4 MK3:** behaviour unchanged from upstream `v0.2.1-beta.1`; see the
  [device-profile audit](s4-coupling-audit.md).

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

The [translator checks](translator-validation.md) cover the original MIDI mapping.
The touchstrip keeps its absolute 7-bit encoding (#13); booth output was not checked.
The checked presets are Default r9 and Evan r5, with Evan r4 available for rollback.
Evan r5 CAPTURE sets the downbeat on A or B only, not C or D
([Evan's mapping](mapping-evan.md#capture)). See [mappings/](mappings/README.md).

Follow the [safe S8 handoff](user-guide.md#safe-s8-handoff) before `mise run s8:midi`.
Check both panels with Controller Editor and NIHardwareAgent running, then save
and quit Controller Editor normally before starting the bridge. After Stop, wait
for NIHardwareAgent to return before reopening Controller Editor to restore and
verify the template and lights. To build and transfer V1, see the [app guide](app.md).
The [V1 kit](kit.md) is historical packaging evidence, not the DJ Rig download.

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

These are the V1 screen and transport checks, not validation of every DJ Rig page.
`mise run s8:screen-batch plan deck:101:11 panel:90:13` prints a plan without using
hardware; `mise run s8:djay-compare` without arguments compares software only.

### DJ Rig V2

[DJ Rig 0.9.2 (build 186)](https://github.com/gootecks/S8-DJAY-BRIDGE/releases/tag/dj-rig-v0.9.2)
is a preview for Apple Silicon Macs, signed with Apple Development and not notarized.
The verified zip includes Default r9 and Evan r5. See the
[app guide](app.md#build-transfer-and-open-dj-rig) to install or build from source.
The [user guide](user-guide.md#trying-dj-rig) explains the live display and the
Mac-only offline example. Starting the S8 requires confirmation.

**Protected Browse:** choose Default r9 and route one Browse knob to DJ Rig.
Only that knob gets protected loading; a knob routed to djay can load directly.
The [0.9.1 attended checks (#323)](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/323)
verified exact paused loads onto A–D, refusals without load MIDI and assisted Stop
recovery. After Stop, wait for NIHardwareAgent, then reopen Controller Editor to
restore and verify the lights and template. The returning agent alone does not
prove the S8 is back in its normal NI setup. See
[Browse setup and refusals](exact-load-validation.md#protected-local-loading).

**New in 0.9.2:** a refusal separates the blocker from the off-air recovery step.
A deck can have fresh data but still be unknown. When the blocker clears, the
display shows the previous refusal without retrying the load. Mac reference
frames are not physical evidence. Playing-distance readability and the isolated
stale-deck recovery display still need
[S8 checks (#328)](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/328).

The Bridge owns the native app, controls, rendering, device I/O and the
performance experience. djaykit owns music intelligence, recording identity,
analysis, discovery and the sole local OSC receiver. V2 uses one `deck-state/2`
subscription and tracks source age per deck. A last-known title is unverified,
not live, and cannot authorize a load. V2 does not use Accessibility as a deck
data fallback; manual MIDI and LED feedback do not depend on the deck feed.

**Session Details** lists source age, generation and transport evidence for all
four decks. Gaps are sampling gaps, not display latency. DJ Rig
[starts its bundled service](app.md#connect-live-deck-data) unless one is already
running. DJ Rig can replace its own receiver without restoring old deck data.

**Automatically refresh missing titles at startup** is off by default. It allows
one attempt with the bundled receiver, fresh evidence that A–D are stopped,
the rig unlocked and the S8 stopped. A connection alone does not restore titles.
Refresh and verify titles [off-air](app.md#connect-live-deck-data).

DJ Rig has independent panel pages, pins, local and linked browsing and a layout
composer ([app.md](app.md#dj-rig-panels-177), [DESIGN.md](DESIGN.md)). Panel buttons
work independently of the [Browse knobs](user-guide.md#browse-knobs). Keep both in
djay or route one to DJ Rig. [Browse](user-guide.md#browse-knobs) remembers
separate positions and names refused loads. macOS permission for djay alone does
not let DJ Rig control it; see the [protected load setup](exact-load-validation.md#protected-local-loading).

[Coach](user-guide.md#coach-and-waveforms) keeps the A/B mix pair separate from
the S8 partner. The phrase chip explains why timing is unavailable, separately
from audibility. Matching reported BPM doesn't guarantee a prediction.

**NEXT UP** shows ranked suggestions from the offline `next-up.json` file.
In source builds, the private **Audience** page replaces it in the default panel
cycle ([#356](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/356)). Saved choices,
pins, replay and explicit `queue` bindings can still open the suggestions. The local
**Up Next** queue and its button 7 shortcut are unchanged. See
[default controls and compatibility](app.md#dj-rig-panels-177).

**Close / Stop**, display loss and Mac sleep disarm audience output. Source builds
explain when external arming is blocked
([#354](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/354)) and log private
deck evidence after reconnect
([#355](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/355)).
[Display recovery](app.md#audience-output-178) and
[deck recovery](app.md#connect-live-deck-data) are separate checks. Private validation
covered both S8 Audience pages and a Built-in Visual rehearsal on Apple TV; it did
not qualify the MacBook or venue setup. MacBook relaunch recovery, Syphon on Apple TV
and all eight combinations from each physical panel still need their own checks.

Verified C/D waveforms can scroll across adjacent sections of analysis. The
[prior attended batch (#317)](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/317)
covered the deck monitor, Coach, lock and private-display checks across multiple
builds. A private display check is not venue sign-off.

Batch #323 picked up the open checks from
[0.8.0](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/270),
[0.8.1](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/294) and
[0.8.2](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/308).
Those records still show the original results.

Separate checks still outstanding:

- [Two-knob paired loads (#297)](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/297)
  and [live NEXT UP and waveform joins (#298)](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/298)
- [Verified BPM and key on live DECK (#279)](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/279)
- [Clean-Mac start and rollback (#219)](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/219)
  and [Developer ID signing and notarization (#232)](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/232)
- [Whole-set rehearsal without touching the laptop after setup (#221)](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/221)
  and [venue output rehearsal (#187)](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/187)

Keep V1 and the working gig mapping available. Neither scoped hardware checks
nor a verified download make DJ Rig ready for a set.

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
