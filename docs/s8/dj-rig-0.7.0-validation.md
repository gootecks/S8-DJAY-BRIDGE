---
summary: "Attended S8 results on 0.6.0 builds and the paused live djay check on DJ Rig 0.7.0."
type: validation
issues: [146, 147, 149, 164, 165, 215, 216, 218, 220, 248, 251, 252, 253, 254]
---

# DJ Rig 0.7.0 validation

The [15 December 2026 batch](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/220)
used DJ Rig **0.6.0 (148), `5defcf9`** on the S8 unless noted below. Only the Mac
smoke check used **0.7.0 (145), `1d77ae4`**. The release has not passed the full S8 batch.

## Live djay on the Mac

**Tier 2: pass.** In Two Decks with Song Loading set to Pause, djay's Deck 2 menu
loaded Thistle in place of the second copy of Tranki. After nine seconds both apps
showed A **Tranki** and B **Thistle**. DJ Rig showed live data from its bundled djaykit,
A **PAUSED** and B **PAUSED (EST.)**. The latter is an estimate, not a transport receipt.

```sh
mise run rig:smoke "Tranki" "Thistle"
```

This covers the pending #149 smoke and the post-rebase package checks for PRs #239 and
#242 on main. There was no playback, S8 output or protected Browse load in this check.

![djay Pro with Tranki and Thistle](https://raw.githubusercontent.com/gootecks/S8-DJAY-BRIDGE/f102fee3cbbda490cff1828bcb16fba36135b823/docs/s8/captures/rig-live-1d77ae4ea5e9bfa84fa857dc83e8aeb79c2a1123/djay.png)

![DJ Rig 0.7.0 showing the same titles](https://raw.githubusercontent.com/gootecks/S8-DJAY-BRIDGE/f102fee3cbbda490cff1828bcb16fba36135b823/docs/s8/captures/rig-live-1d77ae4ea5e9bfa84fa857dc83e8aeb79c2a1123/dj-rig.png)

## Evan r5

[All four CAPTURE rows passed](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/147#issuecomment-7756934366)
on **0.6.0 (140)** with Evan r5 in djay Pro 6.0.2. Duro and Diwali were paused away
from their downbeats. Left A moved only A's downbeat. Right B moved only B's.
Left C and right D each left all grids unchanged.

PR #255 made r5 the gig mapping
with r4 for rollback. No #147 rows remain.

## Protected Browse

[215-A1 failed](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/215#issuecomment-7757808761)
on both builds. Neither a grant nor a refusal proved a successful load.

- **0.6.0 (146), `6428430`:** macOS 27.3 let DJ Rig read djay with a djay-only grant
  but denied posted events. Full Override System Protections allowed the drag.
  One attempt failed the Pause and Protect check with Settings behind another window.
  Another stalled over the deck.
- **0.6.0 (148):** C/D were unknown after relaunch (`deckStale`, #249). With A–D
  primed, the visible waveform did not identify the target. [PR #250](https://github.com/gootecks/S8-DJAY-BRIDGE/pull/250#issuecomment-7757809141)
  closed [#248](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/248) with a permission
  refusal and logging, not a working drag.

On build 146, djay also lost the MIDI device and r9 mapping after DJ Rig relaunched.
Stop then Start S8 brought both back. [#251](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/251)
tracks that loss.

The later [A/B](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/215#issuecomment-7759207931)
and [C/D](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/216#issuecomment-7759208187)
refusals used one routed knob at a time. The route change only stuck after Stop finished.

| Rows       | Result | Observation                                                                          |
| ---------- | ------ | ------------------------------------------------------------------------------------ |
| 215-A2, B2 | Pass   | Each panel named its occupied target. A and B stayed unchanged.                      |
| 216-C2, D2 | Pass   | Four Decks: occupied refusal for each target. C and D stayed unchanged.              |
| 216-C3, D3 | Pass   | Two Decks: each stayed on Browse with a named refusal. It said occupied, not hidden. |

With neither knob routed, djay loaded its own highlight (Tranki) onto A and B, not
DJ Rig's Soma. B showed Tranki but A still showed Unknown title minutes later.
[#254](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/254) tracks this mid-set loss.

**Unchecked:** 215-B1 and 216-C1/D1. Repeat A1 and qualify the other empty targets
with the [MIDI replacement](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/252).
The [#165 tests](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/165#issuecomment-7756255714)
covered the music reference and loaded or unknown clips, not the S8 rows. No attended
result was recorded for staging, cue/play, replacement, countdown, consecutive clips,
Next Up during speech or unchanged mixer and Launchpad controls. These depend on #216.

## Titles, Coach and independent Browse

At [startup](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/218#issuecomment-7758048219),
with automatic refresh enabled, all four paused titles appeared on the Mac after eight
seconds. The left panel was pinned to C. R1 and R1b also cover 218-A/B.

| Row     | Result         | Observation                                                                       |
| ------- | -------------- | --------------------------------------------------------------------------------- |
| R1      | Fail then pass | Left showed C. After unpinning and restarting the S8, A showed Diwali.            |
| R1b     | Pass           | Right B showed Duro.                                                              |
| R2      | Fail then pass | Selector had no effect while pinned. Unpinned, C showed La Noche 2.               |
| R3, R3b | Pass           | Right D showed É o Bonde, then returned to B.                                     |
| R4      | Pass           | C cleared its stale title. The receiver restarted within two seconds.             |
| R5      | Pass           | The B fader still moved in djay without data.                                     |
| R6      | Pass           | B did not reuse Duro after replacement.                                           |
| R7      | Fail           | C stayed unknown for over two minutes. Play/pause advanced time but not identity. |
| R8      | Fail           | B stayed unknown.                                                                 |

At this run, [#218](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/218) was open.
The run did not establish automatic recovery of all four titles after a receiver
restart with forwarding off.

After Stop S8 and manual title refresh, [C1–C2 and B1–B4 passed](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/220#issuecomment-7758134071).
C1 kept MIX PAIR A + B with C selected. C2 named B as partner with D selected.
B1 and B2 each left the other highlight alone. B3 named B and the refusal reason.
B4 left Duro on B.

N1 needs a live export. W1/W2 need verified loads (#252).
Optional M1–M3 were out of scope.

## Attended S8 replay

These rows used the [replay publisher](rig-replay.md), not live deck data.

### MIC 2

[All eight #149 rows passed](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/149#issuecomment-7758937497).
T/K stored tag 2 for `anchor` and `club` with one notice. H stored only tag 3 during
a three-second hold. M/N gave no djay input or notice while disconnected. Q showed
no delayed tag. L/R each produced no tag and played only while CAPTURE was held.

An initial tap just after restart gave no tag or notice and did not recur. The run
made no LED claim.

### Next Up

[All 13 #164 rows passed](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/164#issuecomment-7758937828).
L5/R8 showed both Paper Comet copies followed by Night Ferry. L8 distinguished sources.
R5 badges were legible. S moved only the left highlight with the screen encoder.
T and P showed no MIDI or djay change on a repeat turn and a right Browse press.

F kept the SoundCloud copy selected after reorder. X/Y/Z cleared both lists on
replacement, pause and eject. E cleared both when A went stale while B stayed fresh,
not on export expiry. V restored both lists.

The first turn used djay's left Browse
knob and moved its library selection. Earlier gain movements did not recur.

### Coach

[Seven #146 rows passed](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/146#issuecomment-7758938341).
L5 showed Groove 15/20 and Chorus 1/16 at bars 83 and 67. R8 showed Breakdown in 6
and Trim in 16. B advanced both strips one block. W wrapped A to block one at 17/20.
L8 showed bars without totals or countdowns. D cleared bars and sections within about
a second. N showed No deck-state.

**R5 partial:** A VOX was empty and all B stems were up. No live key or BPM appeared.
B was paused and the fixture lacked audible and fader data. Rerun after
[#253](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/253). This does not test phrase lock.

### Default layout

[All four #144 r9 rows passed](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/144#issuecomment-7756800288)
on DJ Rig 0.6.0 (140). Left and right PLAY started A and B respectively. Hotcue pad 1
jumped to the cue on each deck. No new TrackSense bindings were tested.

The [remaining batch](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/220#issuecomment-7748870934)
has no recorded pass for Stop and NI recovery. Do not infer a pass for other unrecorded rows.
