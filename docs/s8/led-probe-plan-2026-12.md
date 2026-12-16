---
summary: "S8 mixer, MIC 2 and strip LED probes: approved steps, 2026-12-16 results and recovery."
type: validation
issues: [123, 149, 167, 220]
---

# S8 LED probes, December 2026

[Run 2026-12-16](#run-2026-12-16), except V3 and V4. **No approval to repeat.**

Pick a short batch, including its cleanup, with the
operator. Agree on each ID and the rollback before stopping NIHardwareAgent. Get separate
approval for each feature batch. No live set, display buttons or panel output.

Correction to #220: **Q30 is CUE**, answered yes in [C1 and C2](cue-led-check.md).
Q32 retention was observed there too. Never resend `F4 26` here. **THRU is separate**.
See the [mixer evidence](led-output-mixer.md) and [strip evidence](led-output-questions.md).

## Before every batch

1. Build offline: `mise exec -- cargo build --locked --example s8-led-probe`.
   Run `target/debug/examples/s8-led-probe --dry-run Z1` for example. Replace `Z1` with
   each selected ID, including cleanup. Check every byte below. Dry runs never open HID.
2. Use one S8. Record firmware, build, UTC and photos of both sides, mixer, routing,
   switch positions and NI template. Start with normal labels, A/B selected, FILTER,
   THRU and MIC 2 all off. Verify routing independently of LEDs. Skip if unsure or if
   the original state cannot be restored. Never assume a blank report restores it.
3. Disconnect microphones, live inputs, headphones, booth and PA. Mute outputs and lower
   levels. Stop playback except for the isolated meter check. No DJ Rig forwarding,
   bridge, S8Host, Traktor, competing MIDI client or other HID writer. Follow the
   [safe handoff](user-guide.md#safe-s8-handoff). Save and quit Controller Editor normally.
   With separate approval stop only NIHardwareAgent by SIGTERM. Verify it stays stopped.
   Abort if it returns, fails to stop or any owner is uncertain. Never force quit.
4. Only after approval use `target/debug/examples/s8-led-probe --attended ID` once per
   row. Append `--allow-mixer` for `82`. Append `--allow-mixer --allow-feature` for
   `F3` or `F4`. Never use `--step`, `--clear` or a JSON file for this plan. No loops.
   One process, at most one report, no exit write. `None` means no HID open or send.

Only shared HID interface 5, `17cc:1370`, usage `ff01:0000`. Output uses `write`.
Features use `send_feature_report`. No GET, raw control, screen, bulk or MIDI traffic.
Never touch interface 4 (DFU), firmware or USB mode. Never write `F0 D0 D1 D8 D9 F2 F8 F9`.

Bytes are hex. Output offsets are decimal, inclusive, **after** the ID. Every unlisted
payload byte is `00`. `82` has 73 payload bytes. `80` and `81` have 118 each, so other
lights on that deck can go dark. `F4 cmd mask` means offsets 0 and 1, then 30 zeros.
`F3 01 00` is the whole three-byte feature, not an interrupt write.

Record each ID, timestamp, side, wire dump, result and exact words. Note none, wrong
channel, colour, brightness or unexpected persistence instead of guessing. A successful
send proves no effect. Stop on request, error, short write, lost ownership, unexpected
routing, sound, reset, dark panels or mode prompt. Skip dependent steps. Go to recovery.

## 1. Autonomous meters and mixer baseline

For V3 and V4 only, use an approved low-level test signal on one verified channel at a
time with downstream outputs disconnected. Stop it between rows. No signal proof means
inconclusive. Channels 1 and 2 already moved without host VU writes. Keep silence for Z.

| ID  | Send or action               | Look at the S8                                           |
| --- | ---------------------------- | -------------------------------------------------------- |
| V3  | None. Play a short ch3 pulse | Does vertical meter 3 follow it?                         |
| V4  | None. Play a short ch4 pulse | Does vertical meter 4 follow it?                         |
| Z1  | `82` seed below              | Is the reference pattern visible?                        |
| Z2  | `82` zero                    | Do all ten known lights go out from Z1?                  |
| Z3  | `82` same seed               | Does the entire Z1 pattern return, including dim lights? |
| Z4  | `82` zero                    | Is the mixer back at Z2?                                 |
| Z5  | `82` 72=`7F`                 | Which light changes from Z4, if any?                     |
| Z6  | `82` zero                    | Does that change reverse?                                |

Seed: `7F` at 11–12, 44, 48–49, 53, 72. `14` at 45–47, 50–52. Bright FX C1, D2,
SNAP and QUANT. Dim FX C2, A1, A2, B1, B2 and D1. Record exceptions by name.

Q19 needs a lit baseline. Z3 checks Q40 after a clear, not the full November sequence.
For Q23 and Q33 watch FX A1 and mixer A–D, not the outer DECK keys. If nothing changes,
leave the address unknown.

## 2. MIC 2 without a tag client

Start dim with the mic input disconnected. A December replay tap went bright green.
That was not proof of a stored tag. M15b tested a range, not offset 63 alone.

| ID  | Send or action                    | Look at MIC 2                             |
| --- | --------------------------------- | ----------------------------------------- |
| I1  | None. Tap MIC 2 once              | Does it go bright green without a client? |
| I2  | None. Tap once only if latched on | Does it return to dim?                    |
| I3  | `82` 63=`7F` from dim             | Does MIC 2 brighten without a press?      |
| I4  | `82` zero                         | Does it return to baseline?               |

Record momentary versus latched. If I1 leaves it dim, skip I2. Stop if not restored.
No input note is an LED address. Do not ship a flash unless a later test isolates an
indicator from mic routing and ties it to a matching stored-tag reply, never a press,
timeout, disconnect or CAPTURE. Otherwise keep the software confirmation only.

## 3. Strip independence

Run left and right separately. Static fixtures simulate a touch, not live input. Count
from the left. Compare each candidate with the first eight blue cells. Record the physical
row of each colour and any purple, lost or displaced blue. The prior result was top only.

| ID  | Send                          | Look at the named strip                      |
| --- | ----------------------------- | -------------------------------------------- |
| L1  | `80` 68–75=`7F`               | Left: first eight blue?                      |
| L2  | `80` 68–75=`7F`, 109–117=`14` | Left: nine dim orange on a separate row?     |
| L3  | `80` 68–75,114–117=`7F`       | Left: four bright orange on a separate row?  |
| L4  | `80` 68–71,73–75,97=`7F`      | Left: only cell five orange in the bar?      |
| L5  | `80` 68–75=`7F`               | Left: original blue bar only?                |
| L6  | `80` zero                     | Left: strip dark?                            |
| R1  | `81` 68–75=`7F`               | Right: first eight blue?                     |
| R2  | `81` 68–75=`7F`, 109–117=`14` | Right: nine dim orange on a separate row?    |
| R3  | `81` 68–75,114–117=`7F`       | Right: four bright orange on a separate row? |
| R4  | `81` 68–71,73–75,97=`7F`      | Right: only cell five orange in the bar?     |
| R5  | `81` 68–75=`7F`               | Right: original blue bar only?               |
| R6  | `81` zero                     | Right: strip dark?                           |

Priority: manual touch cancels the entire candidate. Its dot replaces one blue cell.
Progress always beats phrase output. Warning replaces fill, never progress. Rows 5 model
release or expiry. Rows 6 clear on switch or exit.

These snapshots cannot prove live arbitration. Unless a separate row is proven, keep
phrase cues on screen. Even then,
require fresh audible playback, matching deck and known phrase length. Cap the warning
at the remaining bars for phrases under four bars. Cancel on touch, stale data, loss of
identity, switch or exit. Do not add bass or key hints here.

## 4. FILTER latch

Only from verified all-off with controls centred. No audio. Assume latch and routing can
change. If F1 misses, skip F2 and recover. Check after each process exits.

| ID  | Send       | Look at FILTER |
| --- | ---------- | -------------- |
| F1  | `F4 25 01` | Only A on?     |
| F2  | `F4 25 0F` | All four on?   |
| F0  | `F4 25 00` | All back off?  |

## 5. THRU and mixer assignment

**Physical bypass risk.** No sources or destinations connected. Require verified direct
THRU off on all channels and a known manual route back. Each mask replaces all channels.
Use one H row followed immediately by H0 before another. Stop on a mismatch.

Record mixer A–D and the actual routing indicators separately. Lights alone cannot prove audio
bypass. Do not patch audio to find out.

| ID  | Send       | Look at mixer assignment, not outer DECK |
| --- | ---------- | ---------------------------------------- |
| H1  | `F4 24 01` | Only A changes?                          |
| H2  | `F4 24 02` | Only B changes?                          |
| H3  | `F4 24 04` | Only C changes?                          |
| H4  | `F4 24 08` | Only D changes?                          |
| H0  | `F4 24 00` | All back at baseline?                    |

## 6. Volatile group and meter gate

Last and separately approved, including a physical power cycle. Start from a documented
cold baseline with audio disconnected. No known inverse for `F3`. Skip unless the operator
can restore and verify that baseline. No guessed `F3 00 00`. Do not infer a mode from a
write result. If G2 leaves the bank lit, skip G3–G4 as unreadable and recover.

| ID  | Send            | Look at mixer                    |
| --- | --------------- | -------------------------------- |
| G0  | `82` zero       | Known FX lights dark?            |
| G1  | `F3 01 00`      | Does the mixer light as a group? |
| G2  | `82` zero       | Does the group persist, if seen? |
| G3  | `82` 0–10=`7F`  | Any ch3 segments lit in silence? |
| G4  | `82` 33–43=`7F` | Any ch4 segments lit in silence? |
| G5  | `82` zero       | Back to G0?                      |

Compare G3 and G4 with November M12 and M14. Record which segments and any mixer
assignment changes. Leave Q29 open if no group appeared. A negative Q41 here rules out
neither another mode nor device-local meters.

## Recovery after every batch or abort

1. Stop the source. Keep everything muted and disconnected. If HID is healthy and still
   solely ours, use only the approved cleanup for the affected batch: Z6, I4, L6, R6,
   F0, H0 or G5 once. Skip if already done. Do not retry errors or issue a global clear.
2. After G1, even on failure, have the operator power cycle the isolated S8. For a failed
   clear or uncertain latch, use the agreed manual recovery with the operator. Never
   change USB mode. Compare routing and all switches against the photos. Keep audio
   disconnected if anything differs. No more probes.
3. Even if cleanup failed, close the probe and restore NIHardwareAgent:
   `open -g "/Library/Application Support/Native Instruments/Hardware/NIHardwareAgent.app"`.
   Verify the process before reopening Controller Editor. Check normal labels, then left
   A to C, C to A, right B to D and D to B separately. Confirm original LEDs and routing
   before restoring levels or cables. Record each failed check. Stop and investigate any
   mismatch without changing templates or mappings.

## Run 2026-12-16

The user approved batches 1–6 and watched S8 `530D134A` (`bcdDevice 0x50`) while the
operator sent the reports. Session: 07:15–07:40 UTC. NIHardwareAgent received SIGTERM
at 07:16:32. The [raw record](captures/led-2026-12-16/rows.jsonl) keeps each send and
the answers, including corrections. V3 and V4 were skipped: no test tone.

1. **Mixer.** Z1 showed the reference pattern. Z2 cleared all ten lamps. Z3 brought
   back the full pattern, including the six dim lamps. Z4 matched Z2. The user was
   unsure at Z5, so the operator repeated Z4 then Z5.

   At zero, MIC 1/2, CUE A–D and FILTER A–D were dim and everything else was off.
   Setting offset 72 alone made no visible change. Z6 was unchanged.

2. **MIC 2.** Without a client, I1 latched bright green and I2 returned to dim.
   I3 (offset 63 alone) did not brighten MIC 2. I4 showed baseline. The local light
   cannot serve as evidence that a tag was stored.

3. **Both strips.** L1 and R1 showed eight blue cells on the left. Steps 2 and 3
   added nine dim then four bright orange cells on the right of the **same row**.
   The user clarified at L3 that the L2 yes meant separate cells, not separate rows.
   No cell showed both colours in these patterns. The user's estimate of about 32
   cells was not a count.

   L4 and R4 showed only cell five in orange (offset 97) within the blue bar.
   Steps 5 restored the bar and steps 6 cleared it. Neither side showed a spare row.
   Keep phrase cues on screen rather than mask the bar or touch dot.

4. **FILTER.** F1 lit only A, F2 all four and F0 turned all four off.
5. **THRU.** H1, H2, H3 and H4 each lit only the corresponding THRU button, A through
   D respectively. Each H0 restored baseline. No audio was connected, so this says
   nothing about bypass. It did not identify separate deck-assign lamps.
6. **Group and meters.** G0 left the known FX lights dark. G1 did not light a group.
   Instead the dim MIC, CUE and FILTER lights went fully off. G2 left everything off.

   G3 lit no channel 3 segments. G4 lit neither channel 4 nor anything else. G5 left
   the same state.

The power cycle restored the dim lamps. NIHardwareAgent returned at 07:39:44 UTC.
The user confirmed normal labels, A → C → A and B → D → B. LEDs, switches and routing
matched the original photos.
