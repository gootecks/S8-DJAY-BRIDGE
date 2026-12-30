---
summary: Attended S8 results for DJ Rig 0.8.0, including retries, open cards and final restore.
type: capture
issues: [270]
---

# DJ Rig 0.8.0 on the S8 · attended results

The player finished groups 1–7 on build 163 (`eaa4435`). The batch was still open
after this run. See [#323](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/323)
for later acceptance and [#328](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/328)
for the 0.9.2 follow-up. The [log](batch-tier3.log.gz) separates player answers from
Mac readings. Numbers refer to lines after decompression. Times marked Z are UTC.

Each answer applies to all [card IDs](cards/README.md) in its row. The issue number
prefix applies across the row. Yes means the player said yes on the stated attempt.
A Mac reading alone does not pass a card. Earlier software checks are separate.

## Groups 1–3 · titles, shows and controls

| Group | IDs                            | Player       | Mac evidence                     |
| ----- | ------------------------------ | ------------ | -------------------------------- |
| 1     | 254 R7S R8S AS DS              | Yes          | New receiver at 23:27:21Z (3–4)  |
| 2     | 222 L BG FT R SW               | Yes on retry | 7 revisions for 4 writes (5–6)   |
| 2     | 222 OLDL OLDR ROUTE            | Yes          | Route none; Evening live (6–7)   |
| 3a    | 222 C A D B                    | Yes          | Restored revision 22 (8–10)      |
| 3a    | 222 BR0 BR1 PG0 PG1            | Yes          | No separate panel reading (8–11) |
| 3b    | 254 TR0A0–2 TR0B0–2            | Skip         | No approved two-knob path (11)   |
| 3b    | 254 TR1A0–2 TR1B0–2 PAUSE LIVE | Skip         | Same gate (11)                   |

After the Accessibility grant and restart, the player saw Diwali on C, Duro on B,
Tranki on A and La Noche 2 on D. The earlier Stop has no readings (2–4).

The first show attempt wrote nothing. On retry the panels matched baseline, but the
player needed several Confirm clicks. Three more revisions left both modules on the
left. The visual answers do not prove a lasting restore ([#280][show]).

Revision 28
restored the original apart from empty arrays. The player repeated C and A and used
the first encoder under each screen for BR. The final BR0 retry was yes (5–11).

## Group 4 · protected loads

For each deck, `1`, `1-P` and `1-T` cover the recording, pause and timing from one press.
The Mac saw one channel-specific note 12 pair per successful Soma load. Restarting the
monitor cut off the earlier raw log. Only the recorded times remain for A and C (29).

| Group | IDs                            | Player        | Mac evidence                      |
| ----- | ------------------------------ | ------------- | --------------------------------- |
| 4a    | 252 AT                         | Yes; see note | No Soma highlight proof (13)      |
| 4a    | 252 AN A1 A1-P A1-T            | Yes on retry  | Ch 1 00:17:31.510Z (19–20)        |
| 4a    | 252 AP AD A2 A0                | Yes           | Peers unchanged; silence (19–20)  |
| 4b    | 252 CT C1 C1-P C1-T CP CD      | Yes           | C paused, generation 5 (24–25)    |
| 4b    | 252 CN                         | No answer     | Ch 3 00:32:24.468Z (24)           |
| 4b    | 252 C2 C0 C3 C3-R CX PLAY      | Yes           | No load during play (25–27)       |
| 4b    | 252 CH                         | No answer     | No hidden load note (26)          |
| 4b    | 217 MR MD                      | Yes on retry  | No load or deck change (21–25)    |
| 4c    | 252 BT B1 B1-P B1-T BP BD      | Yes           | B paused, generation 3 (30–31)    |
| 4c    | 252 BN                         | No answer     | Ch 2 00:48:45.956Z (31)           |
| 4c    | 252 B2 B0 MOVE                 | Yes           | No new load note (31–32)          |
| 4c    | 252 FOCUS                      | Skip          | Search focused; no load note (32) |
| 4d    | 252 DT D1 D1-P D1-T DP DD      | Yes           | Ch 4 00:57:19.899Z (33–35)        |
| 4d    | 252 D2 D0 D3 D3-R DX           | Yes           | No occupied or hidden load (35)   |
| 4d    | 252 DN DH                      | No answer     | One pair then silence (35)        |
| 4e    | 252 COPY                       | Yes           | No ID collision proven (36)       |
| 4e    | 252 COPY-N                     | No answer     | No silence result (36–37)         |
| 4e    | 252 EDIT EDIT-P                | Yes on retry  | D paused, 24 s at 01:06:39Z (37)  |
| 4f    | 252 COLD HELP ZERO STALE       | Skip          | No qualifying trigger in 4f (38)  |
| 4f    | 252 missingU missingN missingP | Skip          | No missing receipt (38)           |
| 4f    | 252 wrongU wrongN wrongP       | Skip          | No wrong receipt (38)             |
| 4g    | 220 N1                         | Not run       | No next-up.json at 01:08Z (39)    |
| 4g    | 220 W1 W2                      | Skip          | Live joins not verified (39)      |

AT stays open: one detent highlighted Thistle, not Soma. The player later scrolled to
Soma in djay. A paused about 0.2 s after the note.

D went stale, then unknown. After D recovered, inferred playback on B
and C still blocked A. The operator reloaded B and C and left D empty. For B, the
retry worked with both hidden decks empty ([#281][peers], 13–20, 30–31).

The A timing answer first referred to a later occupied press. The player confirmed
timing separately. My Files first showed occupied, then a changed list or target.
MR passed only after a redraw in 4b. The player also nudged the encoder before each D
press ([#282][redraw]). For D3 the player said yes but quoted “target hidden or
unverified”; the quote does not confirm a deck name (19–25, 33–35).

COPY showed “local file identity unverified”. The first EDIT press still pointed to
Copy at 0:32. The retry selected the 0:24 edit (36–37).

## Groups 5–6 · Coach and Browse

| Group    | IDs                            | Player | Mac evidence                         |
| -------- | ------------------------------ | ------ | ------------------------------------ |
| 5        | 253 146-R5BK 146-R5BT 146-R5BS | Yes    | Replay: missing then coach (41–42)   |
| 5        | 253 146-R5AK 146-R5AT 146-R5AS | Yes    | Bundled feed back at 01:16:49Z (43)  |
| 6a left  | 217 AF AC AH AS FAV-A FAV-A-S  | Yes    | All four paused at zero (44–45)      |
| 6a left  | 217 FR FD                      | Yes    | No generation changes (45)           |
| 6a right | 217 BF BC BH BS FAV-B FAV-B-S  | Yes    | B–D paused; A unknown (49–50)        |
| 6b       | 217 CS CO CH U0 U1 U2          | Yes    | Generations unchanged (56)           |
| 6c       | 217 MISS MISS-N                | Yes    | Only Anchor remained in Partial (57) |
| 6c       | 217 OFF OFF-N RE               | Yes    | Remounted at 04:34:28Z (57–58)       |

Coach used an isolated replay, not live analysis. Favorites refused as “source is
browse only” on the left. There were no right Browse presses in 6a. After 6c the
player removed the temporary playlist and track. The Mac detached the image again.
Missing stayed parked and the deck generations stayed unchanged (41–45, 49, 58).

## Incidents after the pause

- [Start 6 needed two clicks][start] (46–48). The player saw pages after the first
  click. At 04:05:02Z the Mac found neither bridge nor MIDI pair. After the retry it
  found bridge 15719, both endpoints and no NIHardwareAgent at 04:06:11Z.
- [Deck A lost telemetry][deck] (46, 50–56). On 17 December the last change before
  the unknown reading was around 04:04Z, before Start 6. At 04:12:55Z A was stale.
  The player still saw Tranki paused in djay. Relaunch did not help. Reloading Tranki
  and using Refresh titles brought the title back. After off-air play, pause and cue,
  A still read paused **inferred** at 0.049 s. B–D read paused **observed**.

## Group 7 · every Stop and final restore

END and NI are #251 cards. END concerns the bridge MIDI pair. The Mac column reports
NIHardwareAgent separately from what the player saw on the S8.

| Stop | Player END | Player NI | Mac evidence                                                |
| ---- | ---------- | --------- | ----------------------------------------------------------- |
| 1    | Not seen   | Yes       | NI launch check only; immediate restart (12)                |
| 2    | Yes        | Yes       | Pair gone; agent 73563 at 00:41:51Z (28)                    |
| 3    | Yes        | Yes       | Pair gone; agent 75603 at 01:08:47Z (40)                    |
| 4    | Yes        | Yes       | Pair gone; agent 76187 at 01:16:17Z (43)                    |
| 5    | Yes        | Yes       | Pair gone on resume; agent absent then, later 15457 (46–47) |
| 6    | Yes        | No        | Pair gone; agent 16642 at 04:18:25Z (53)                    |
| 7    | Yes        | No        | Pair gone; agent 18276 at 04:39:29Z (59)                    |

The Mac did not see what stopped the bridge at Stop 5. Controller Editor was closed
at Stops 6 and 7. The agent returned, but the panel answers were **no**. NI is not
a clean pass. END lacks the first observation.

At 04:39:51Z DJ Rig quit. The Mac restored `Shows/live.json` from backup (matching
hash), kept revisions 18–28 and reset the Browse route from left to none. Only the
open-panel folder preference differed. After relaunch at 04:40:10Z the show and route
held, the bridge and MIDI pair were absent and the agent was running. The player opened
Controller Editor and confirmed NI template LEDs and displays and both Browse knobs
routed to djay (60–61).

[show]: https://github.com/gootecks/S8-DJAY-BRIDGE/issues/280
[peers]: https://github.com/gootecks/S8-DJAY-BRIDGE/issues/281
[redraw]: https://github.com/gootecks/S8-DJAY-BRIDGE/issues/282
[deck]: https://github.com/gootecks/S8-DJAY-BRIDGE/issues/288
[start]: https://github.com/gootecks/S8-DJAY-BRIDGE/issues/289
