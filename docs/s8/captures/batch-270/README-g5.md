---
summary: Coach key, signed tempo differences and stems on both Mac mirrors, then live titles.
type: capture
issues: [270, 253]
---

# Group 5: Coach after missing data

UTC on 2026-12-16. `~/Applications/DJ Rig.app` build 161 (`d91a97c`), A left and B right.
I used the Mac page menus, not the S8. No Start S8, hardware output or real playback.
All six rows: **physical: open**.

## Issue 253: One frame per focus

With DJ Rig closed and TCP 10002 free, I started the [replay publisher](../../rig-replay.md)
with djaykit `77d517c`. At 10:25:01 DJ Rig showed an existing service, A Glass Horizon and
B Paper Comet, both paused (`g5-146-R5-tags.png`). The publisher reported Coach enabled.

At 10:25:11 `missing` had no next sections. A was at 235.18658 s and B paused at 181.8649 s.
At 10:25:17 `coach` reported both playing, A at 229.60802 s and B at 176.53426 s. I chose
COACH on the right, then on the left. The B frame shows A still on DECK. The A frame
shows both mirrors on COACH, with Groove 15/20 on A and Chorus 1/16 on B.

| Rows     | UTC      | Result      | Observation         | Evidence          |
| -------- | -------- | ----------- | ------------------- | ----------------- |
| 146-R5BK | 10:25:27 | tier 2 PASS | 9A → 8A: −1         | `g5-146-R5-B.png` |
| 146-R5BT | 10:25:27 | tier 2 PASS | A +0.0 BPM vs B     | Same B frame      |
| 146-R5BS | 10:25:27 | tier 2 PASS | All four B stems up | Same B frame      |
| 146-R5AK | 10:25:32 | tier 2 PASS | 8A → 9A: +1         | `g5-146-R5-A.png` |
| 146-R5AT | 10:25:32 | tier 2 PASS | B −0.0 BPM vs A     | Same A frame      |
| 146-R5AS | 10:25:32 | tier 2 PASS | A VOX empty         | Same A frame      |

A was 88.79996 BPM and B was 88.79995 BPM. Reference minus focus gives +0.00001 on
B and −0.00001 on A. Both lines kept the sign when rounding to one decimal. Neither
showed absolute BPM. B reported 0.992126 on every stem. A vocals were zero.

- Press right 5 into Coach — does B match the B frame for key, tempo and stems?
- Select A focus in Coach — does A match the A frame for key, tempo and VOX?

## Return to live titles

I quit DJ Rig, sent `quit` to replay and reopened DJ Rig with TCP 10002 free. At 10:26:13
it showed **Using bundled djaykit** and **Connected** (`g5-146-R5-live.png`). Bundled
receiver PID 96803 held the listener and connected to DJ Rig PID 96798. The socket log
and deck observations are in `g5-146-R5-feed.log.gz`.

All four live titles matched djay Pro 6.0.2 PID 91905 in Four Decks at 10:26:14
(`g5-146-R5-djay.png`): A Tranki, B Duro, C Thistle and D La Noche 2. All were paused
at zero with system output muted. Both menus returned to DECK. After normal quit,
preferences and shows matched the backup. No publisher or listener remained.
