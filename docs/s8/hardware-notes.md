---
summary: "S8 USB identity, interfaces, input and output evidence, and open questions."
type: reference
issues: []
---

# Kontrol S8 hardware notes

Evidence levels used below:

- **Observed** — seen on this Mac without opening the device (`ioreg`).
- **Hardware-tested (Encdr)** — Encdr documents a successful hardware test.
- **Descriptor** — present in Encdr's loaded descriptor, without a documented
  hardware test.
- **Unconfirmed** — research notes or decompile claims; may conflict.

Input fields were checked control by control in the agent-stopped capture
(#10, [input-capture.md](input-capture.md)); where that record and the
descriptor summary below differ, the record wins. LED framing is #21.

## USB identity (observed)

| Field       | Value              |
| ----------- | ------------------ |
| Product     | Traktor Kontrol S8 |
| VID:PID     | `0x17CC:0x1370`    |
| Speed       | USB 2.0 High Speed |
| `bcdDevice` | `0x0050`           |

| Interface | Class           | Owner / use                                                                  |
| --------- | --------------- | ---------------------------------------------------------------------------- |
| 0         | Audio control   | Core Audio                                                                   |
| 1, 2      | Audio streaming | Core Audio (Djay audio goes here, not through the bridge)                    |
| 3         | MIDI streaming  | `MIDIServer`; silent in MIDI mode: the agent's virtual port carries the MIDI |
| 4         | DFU (`0xFE`)    | **Never touch**                                                              |
| 5         | HID             | Controls in, LEDs out (Encdr: IN `0x84`, OUT `0x03` interrupt)               |
| 6         | Vendor (`0xFF`) | Screens (Encdr: bulk OUT `0x04`); NIHardwareAgent holds it                   |

Interface ownership in the last column comes from Encdr docs and earlier
research, not from this bridge.

## Input (interface 5)

Source: `../Encdr/encdr/descriptors/ni_kontrol_s8.json` (loaded by
`encdr/src/device/loader.rs`; the `_full` and `_standalone` variants are not
loaded and look abandoned). Level: **descriptor**.

| Packet    | Size | Contents                                         |
| --------- | ---- | ------------------------------------------------ |
| `buttons` | 41   | Buttons, pads, tempo encoder, touchstrips, touch |
| `sliders` | 109  | Screen encoders, faders, FX dials, mixer knobs   |

Byte layout from the descriptor:

- `buttons`: deck and mixer buttons (bit masks, bytes 4–25), pads (digital,
  not velocity), tempo encoder (byte 3, wrap16), touchstrip positions (bytes
  28–29 left, 34–35 right, 10-bit) and touch bits.
- `sliders`: screen encoders (bytes 1–16, wrap16_wide), channel faders
  (17–42, 12-bit, max 4078), FX dials (43–58) and mixer gain/EQ/filter
  (69–108).

The macOS capture ([input-capture.md](input-capture.md)) resolved three
points. Report IDs 1 (41 bytes) and 2 (109 bytes) arrive in MIDI mode. The
kontrol-s8-protocol offsets match for every button tested. Shared-mode reads
coexist with NIHardwareAgent and Controller Editor.

With the agent running, CoreMIDI shows two S8 sources. `Traktor Kontrol S8`
is the S8's own USB MIDI port and carries no control data.
`Traktor Kontrol S8 Input` is the agent's virtual source with the MIDI of
the Controller Editor template.

The agent-stopped capture ([input-capture.md](input-capture.md)) corrects
this descriptor in several places:

- Touch caps are in report 1 (bytes 10/11 left, 18/19 right), not report 2.
- Touchstrips have no touch bit; position is 0 when released and 1–1024
  while touched. A report follows only after the position has moved about
  3 units, roughly every 13 ms during motion
  ([translator-validation.md](translator-validation.md#touchstrip)).
- Screen encoders wrap at 1000, not 65536, and one full turn is 1000 counts.
- EQ LOW on channels C and D is 12-bit at bytes 95–96 and 105–106.
- Crossfader assign is one three-position switch per channel (left sets the
  end bit, middle the middle bit, right neither), and channels B and D are
  swapped in the descriptor.
- Fader and knob full scale runs 4074–4095 depending on the control.

The bridge applies these corrections in `src/device/s8.rs`. It decodes the S8
read-only with `--device s8 --raw` (#12). `tests/s8_input.rs` replays the
captured reports through that decoder.

Still open: the right deck fader 1 touch bit, which never reported on this
unit.

## LED output (interface 5, OUT `0x03`)

The observed report descriptor
([report table](captures/hid-descriptor-20261111/README.md#reports)) declares
three output reports, each value 0..127: `0x80` and `0x81` with 118 payload
bytes and `0x82` with 73. On the wire they are 119, 119 and 74 bytes,
report ID first. Byte maps, values, feature reports and open questions are in
[led-output.md](led-output.md).

| Group                        | Location                    | Level                              |
| ---------------------------- | --------------------------- | ---------------------------------- |
| Pads, RGB                    | `0x80`/`0x81` 0–23          | Pad 1 checked on this S8 (R, G, B) |
| Deck single buttons          | `0x80`/`0x81` 24–67         | Checked on this S8, by group       |
| Touchstrip blue, orange      | `0x80`/`0x81` 68–92, 93–117 | Checked on this S8: ends, middle   |
| Mixer FX assign, SNAP, QUANT | `0x82` 44–53                | Checked on this S8                 |
| Mixer CUE/FILTER/THRU        | `0xF4` feature, 32 bytes    | Lamps checked, not audio bypass    |
| Mixer bank                   | `F3 01 00` feature          | Dim MIC/CUE/FILTER went dark       |
| VU meters                    | `0x82` 0–43 (candidate)     | Not reproduced on this S8          |
| Deck selectors               | `0x80`/`0x81` 53, 54        | Descriptor                         |

Framing is settled by the descriptor: 118/118/73 bytes per report ID. The
309- or 310-byte buffer in several Encdr docs is the three payloads added
together, not one report. The touchstrip test worked with 119-byte
`[prefix] + [118]` reports.

`0xF4` is sent with EP0 SET_REPORT and its 33 bytes are the ID plus 32 payload
bytes. The descriptor declares `0xF3` as a feature report of 2 payload bytes,
while Encdr documents `[0xF3, 0x01]` as an interrupt-OUT write.

Offsets 118–121 are not report offsets. The deck buttons are at offsets 53 and
54, and no source gives a byte for the mixer deck-assign LEDs.
`mixer_led_results.json` and `probe_0x82.json` in `../Encdr` are empty.

See the [November deck and mixer checks](led-output-validation.md) and
[CUE latch check](cue-led-check.md). The [December run](led-probe-plan-2026-12.md#run-2026-12-16)
identified THRU button lights, not separate deck-assign LEDs. Both strip colours
shared one row. The `F3` feature lit no group. After it, the candidate channel 3
and 4 writes still lit no meter segments. No test tone was available.

## Screens (interface 6)

- Two 480×272 displays, `bgr565_be` with full-blit headers per side in the
  Encdr descriptor (right footer byte 6 = `0x01`). Level: descriptor. The
  bridge's tests on macOS showed RGB565 big-endian, not BGR565, and full
  uncompressed frames display
  ([screen-frame-validation.md](screen-frame-validation.md)).
- Encdr v0.8.4 (`3698b09`, after this bridge's pin) adds an S8 route through
  the NI hardware service (CFMessagePort via `NIHostIntegrationAgent`), used
  when interface 6 cannot be claimed; `ENCDR_FORCE_SERVICE` forces it.
- Earlier passive capture research (see [README.md](README.md#prior-research-outside-this-repo))
  found the envelope `84 00 <selector> 60 00 00 00 00 <x> <y> <w> <h>` + encoded
  payload + `40 00 <selector> 00`, with big-endian RGB565 pixel data and two
  selectors at 480×272 each. Phase 4 showed that one LITERAL command can cover
  the panel without run or delta compression. Selector 0 is left; 1 is right.

See [screen protocol notes](screens.md) for the first-frame test plan. For normal
operation, use the [safe S8 handoff](user-guide.md#safe-s8-handoff). After DJ Rig
Stop, wait for NIHardwareAgent, then reopen Controller Editor to verify the
template, panels and lights. The agent process alone does not confirm recovery.

## Not applicable

The S8 has no motorised platters: motor tension, backspin assist and jog-ring
LEDs from the S4 path do not apply. The touchstrips replace the jog wheels
(#13).

## Encdr pin

The bridge pins `gootecks/Encdr` branch `pin/5d7a689-deviceid-default`
(`8986302`).

- Base: RufusIbiza/Encdr `5d7a689` (2026-10-04).
- Addition: a cherry-pick of upstream `675c70c`, which derives `Default` for
  `DeviceId`.
- The S8 descriptor corrections need that derive (#12).
- Nothing else differs from `5d7a689`, which already contains
  `ni_kontrol_s8.json`.

Decision (#11): keep this pin. Upstream v0.9.0 (`a541465`, 52 commits after
`5d7a689`) was evaluated on 2026-11-10 and adds nothing the S8 path uses:

- Parser: pad-stream filtering for Maschine, NI-service ownership gating and
  a fallback for zero-padded reports. The bridge frames reports itself and
  runs with `NIHardwareAgent` stopped; the live `--raw` checks decode
  correctly on the current pin.
- Hotplug: an added controller filter API. The bridge only calls
  `scan_devices`.
- `ni_kontrol_s8.json`: LED protocol tags, an RLE screen protocol and an
  NI-service quirk. The bridge's S8 descriptor drops LEDs, screens and quirks,
  and screens use the bridge's own transport.

A trial build against v0.9.0 compiled without source changes and the S8
replay test passed. One S4 MK3 descriptor test failed: upstream added two
jog-position sliders to the S4 MK3 descriptor. Upstream also renamed the
`wheel_leds` group that the S4 path selects by name. Moving the pin therefore
needs S4 MK3 fixes and an attended S4 MK3 revalidation, and no S4 MK3 is
available. The full suite passed on the pinned revision in that evaluation.

Issue #61 tracks the move to an upstream release. It stays deferred until an
S4 MK3 is available or an upstream submission needs an upstream-reachable pin.
