---
summary: Attended S8 start, handoff and title recovery results for DJ Rig builds 157 and 161.
type: capture
issues: [270, 254, 251, 271]
---

# Group 1: Start, handoff and title recovery

Times are UTC on 2026-12-16. They mark observations or the start of a shared test, not
individual button times. The operator reported physical screens and fader movements.
DJ Rig images show the Mac rendering, not a readback of pixels delivered to the S8.

`~/Applications/DJ Rig.app` ran build 157 (`49d680c`, bundled djaykit `77d517c`), then
build 161 (PR #272, `d91a97c`). djay Pro 6.0.2 stayed open as PID 38018. Both runs used
unlocked DECK pages, unpinned selectors, both Browse knobs routed to djay, default r9,
automatic startup refresh and the bundled receiver on `127.0.0.1:10000` (v2 on 10002).

## Issue 251: Start and relaunch, build 157

| Rows        | UTC           | Result         | Evidence                         |
| ----------- | ------------- | -------------- | -------------------------------- |
| 1I          | 08:26:50      | PASS           | CoreMIDI readings below          |
| 1D          | 08:27:04      | PASS           | `g1-launch1-midi.png`            |
| 1M          | 08:27:44      | PASS           | `g1-launch1-mapping.png`         |
| 1H, 1F      | By 08:26:50   | PASS           | Operator and bridge status below |
| 2I          | 08:29:21      | PASS           | CoreMIDI readings below          |
| 2D          | 08:29:30      | PASS           | `g1-launch2-midi.png`            |
| 2M          | 08:29:41      | PASS           | `g1-launch2-mapping.png`         |
| 2H, 2F      | By 08:29:21   | PASS           | Operator and bridge status below |
| END, NI     | 08:28:24      | PASS           | `g1-stop-events.log.gz`          |
| END, NI     | 08:40:40      | PASS           | `g1-stop-events.log.gz`          |
| END, NI     | 08:54:00      | PASS           | `g1-stop-events.log.gz`          |
| WARN, RETRY | Both launches | Not applicable | Device present on both launches  |

On both launches, Kontrol S8 MIDI Full had source UID `1396200568` and destination UID
`1396200056`. DJ Rig reported “S8 input received. djay MIDI unverified.” The operator saw
B’s channel fader follow in djay. The mapping remained Kontrol S8 Bridge r9 without edits.
The preflight images are `g1-pre-djay.png` and `g1-pre-rig.png`.

The Stop log uses local time (UTC−08:00). Bridge PIDs 38698, 39058 and 41328 exited,
MIDIServer invalidated their connections, and NIHardwareAgent returned as PIDs 38992,
41193 and 52113. The first END relies on exit and server logs, not a live endpoint
listing. Both virtual endpoints were absent in live checks after Stops 2 and 3.

At 08:42:22, after another Start, both screens were black. DJ Rig reported “MIDI endpoint
ready. No S8 input yet.” The screens lit after a B fader move. Panel output waits for
first input. Earlier selector presses were not confirmed.

## Issue 254: Receiver exits, build 157

| Rows           | UTC               | Result       | Evidence                                       |
| -------------- | ----------------- | ------------ | ---------------------------------------------- |
| CLR-C, CLR-B   | 08:33:49          | PASS         | Operator and `g1-recovery-rig.png`             |
| F              | 08:33:49          | PASS         | Operator saw B follow; see AX limitation below |
| R7M, R8M       | 08:33:49–08:34:30 | FAIL         | `g1-recovery-panels.log.gz`                    |
| R7S, R8S       | 08:33:49–08:34:30 | FAIL         | Operator correction; issue #271                |
| AM, AS, DM, DS | After 08:34:30    | Blocked      | No recovered titles; issue #271                |
| G0             | 08:46:07          | INCONCLUSIVE | `g1-hidden-rig.log.gz`                         |
| S0             | 08:46:07–08:46:52 | PASS         | Mac only: `g1-hidden-after-rig.png`            |
| T0             | 08:46:07–08:46:35 | PASS         | `g1-hidden-v2.log.gz`                          |
| G1, S1, T1     | —                 | Not run      | No sustained natural transport uncertainty     |

### Paused C and B

Only verified receiver PID 39042 was terminated. PID 39622 replaced it and reconnected
at 08:33:51. DJ Rig reported “Refresh cancelled because the rig or deck state changed”
at 08:33:52, with Tern frontmost, and neither title returned. The operator corrected the
initial report of recovery to “Deck state unknown.”

The AX line-volume readings stayed at 100% in `g1-recovery.log.gz`. They do not support
the operator’s fader observation. `g1-recovery-djay.png` shows the loaded decks.

Bringing djay and then DJ Rig forward for 45 seconds each did not trigger a retry
(`g1-focus-retry.log.gz`, 08:37:09–08:38:40). After Stop, manual refresh restored all
four paused titles by 08:41:15 (`g1-refreshed-rig.png`).

### Hidden playback

C was muted at 0% and playing behind Two Decks (`g1-hidden-muted.png`,
`g1-hidden-two.png`). Receiver 39622 exited at 08:46:07.004. Replacement 46462 first
reported C at 83.616 s, up from 82.011 s. A, B and D stayed paused at zero. No load
burst appeared, but Tern was frontmost at interruption, so playback was not the only
possible guard.

All v2 titles stayed null. The Mac showed unknown deck states; physical timing was
unreliable. C was deliberately paused at 110.496 s at 08:46:35.625. Four Decks and C
volume 100% were restored. See `g1-hidden-after-djay.png` and `g1-hidden-current-rig.png`.

## Issue 254: Focus retry, build 161

| Rows     | UTC               | Result | Evidence                                    |
| -------- | ----------------- | ------ | ------------------------------------------- |
| R7M, R8M | 08:56:41.860      | PASS   | `g1-161-after.png`                          |
| R7S, R8S | 08:56:41 recovery | PASS   | Operator; `g1-161-after.png` for comparison |
| AM, DM   | 08:59:16          | PASS   | `g1-161-AD.png`                             |
| AS, DS   | By 08:59:16       | PASS   | Operator; `g1-161-AD.png` for comparison    |

Startup restored all titles (`g1-161-pre-rig.png`). With C and B selected
(`g1-161-before.png`), receiver 52228 was terminated at 08:56:20.002. Replacement 52494
first published unknown titles at 08:56:21.332. DJ Rig displayed “Waiting for djay or
DJ Rig to be frontmost to refresh titles” at 08:56:23.332 (`g1-161-waiting.png`).

WindowServer recorded DJ Rig frontmost at 08:56:40.165. Use `g1-161-focus.log.gz` for
focus: the long-running sampler in `g1-161-rig.log.gz` retained a stale Tern label.
The latter records the panel titles. At 08:56:41.595, `g1-161-v2.log.gz` showed one
load per deck and fresh metadata for A Diwali, B La Noche 2, C É o Bonde and D Duro.
No second burst appeared through 08:57:04. All decks stayed paused. Both C/B and then
A/D matched the operator’s physical observations.
