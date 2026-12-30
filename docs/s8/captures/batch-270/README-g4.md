---
summary: Protected Browse load setups, paused recordings and guard pictures for the S8.
type: capture
issues: [270, 252, 217]
---

# Group 4: Protected Browse loads

**All 51 cards were open for physical testing at this capture.** Tier 2 ran no routed
gesture. There are 40 prepared cards including EDIT, 10 conditional cards without a
trigger and one missing fixture. Times are UTC on 2026-12-16. The Mac used djay Pro
6.0.2 PID 91905 and `~/Applications/DJ Rig.app` build 161 (`d91a97c`). No Start S8,
route change, hardware output or MIDI load.

The setup and pictures below are for #270. For current Browse setup use the
[operator guide](../../user-guide.md#browse-knobs). See the later
[0.9.1 attended results](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/323) and
[0.9.2 physical follow-up](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/328).

## Reading the pictures

Each evidence key links a pair: djay on the left, the live Mac mirror on the right.
`g4-state.log.gz` holds the corresponding v2 snapshots and saved cue positions. These
are not panel readbacks. In the tables **Ready** means tier 2 NOT RUN, baseline built.
**Skip** means tier 2 NOT RUN, trigger absent. Rows without an issue prefix belong to #252.

Baseline codes give the layout (2 or 4), then **A B C D** in order, even when C/D are
hidden. All loaded decks are paused at 0:00 except PLAY. A dash means unloaded.

| Code | Title      | Duration |
| ---- | ---------- | -------- |
| T    | Tranki     | 3:18.20  |
| U    | Duro       | 3:04.00  |
| H    | Thistle    | 3:55.03  |
| L    | La Noche 2 | 2:24.57  |
| S    | Soma       | 3:24.86  |
| E    | 270 Edit   | 0:24.00  |

For the attended pass, check Pause on load, Protect active deck, Info visible, fresh A–D,
verified r9 and a MIDI monitor. Stop fully before changing routes. Route only the left large
knob for A/C, then only the right for B/D. Verify attachment again after each Start.

In Rig, sort Local → Library by **BPM ascending**. Diwali at 135 comes just before Soma
at 140. In djay use My Collection → All Music, no search, table focused. In this view
Diwali and Soma are rows 6 and 17. Do not use a djay arrow key as a detent substitute.

## Mac comparisons

**Tier 2 PASS for setup only.** On each side, Previous row from Soma showed Diwali;
Next row returned to Soma. I selected the corresponding djay rows separately. Desktop
previews do not submit a protected load context (`macos/DJRig/RigProtectedLoad.swift`,
`submitLoadContext`). They cannot prove a detent synchronized the two applications.

I dragged the selected file in djay to each empty deck and chose DECK manually. All four
Soma references resolved to `13bce5297cd61df2a4cebfd2f779ceba`, paused at zero, with
peer titles and times intact. These are expected pictures, not a MIDI test, a measured
receipt time or an automatic page return. DT and DN were recaptured after the D reference
to show the unobstructed list. The times below are capture times, not a continuous run.

| Target | Baseline | UTC      | Tier 2 | Comparison         | Evidence  |
| ------ | -------- | -------- | ------ | ------------------ | --------- |
| A      | 2 SUHL   | 10:11:07 | PASS   | Soma on left       | [A1][]    |
| C      | 4 TUSL   | 10:12:31 | PASS   | Soma on left       | [C1][]    |
| B      | 2 TSHL   | 10:14:51 | PASS   | Soma on right      | [B1][]    |
| D      | 4 TUHS   | 10:15:32 | PASS   | Soma on right      | [D1][]    |
| D      | 4 TUHE   | 10:16:57 | PASS   | 24 s edit on right | [short][] |

## Turn, load and refuse

Start each T on Diwali. N, 1, P and D share **one press** on Soma with an empty target.
Expect one note pair and the DECK picture above, not a change on both panels. Keep Soma
loaded. Return to Browse on Diwali for the 2/0 press, and for 3/H/X switch to Two Decks
and keep targeting the hidden deck. A named refusal must leave Diwali selected, and with a
known occupied hidden target the occupied guard can fire before the visibility check.

### A on the left

| Row    | Baseline | UTC      | Tier 2 | Card line                          | Evidence |
| ------ | -------- | -------- | ------ | ---------------------------------- | -------- |
| AT     | 2 -UHL   | 10:10:48 | Ready  | Turn left one step — djay on Soma? | [AT][]   |
| AN     | 2 -UHL   | 10:10:52 | Ready  | Press for A — one r9 load pair?    | [AN][]   |
| A1     | 2 -UHL   | 10:10:52 | Ready  | Same — A paused on Soma in 5 s?    | [AN][]   |
| AP     | 2 -UHL   | 10:10:52 | Ready  | Same — all peers unchanged?        | [AN][]   |
| AD     | 2 -UHL   | 10:10:52 | Ready  | Same — only left back on DECK?     | [AN][]   |
| A2     | 2 SUHL   | 10:11:12 | Ready  | Press again — A occupied on row?   | [A2][]   |
| A0     | 2 SUHL   | 10:11:12 | Ready  | Same — no load note?               | [A2][]   |
| 217-MR | 2 SUHL   | 10:11:21 | Ready  | Press My Files — load refused?     | [MR][]   |
| 217-MD | 2 SUHL   | 10:11:21 | Ready  | Same — all four unchanged?         | [MR][]   |

For #217, choose My Files → the Skrillex album, first row Soma on the left. Leave djay
on Diwali. Expect a browse-only refusal, not a native load.

### C on the left

| Row | Baseline | UTC      | Tier 2 | Card line                           | Evidence |
| --- | -------- | -------- | ------ | ----------------------------------- | -------- |
| CT  | 4 TU-L   | 10:12:08 | Ready  | Turn left one step — djay on Soma?  | [CT][]   |
| CN  | 4 TU-L   | 10:12:12 | Ready  | Press for C — one r9 load pair?     | [CN][]   |
| C1  | 4 TU-L   | 10:12:12 | Ready  | Same — C paused on Soma in 5 s?     | [CN][]   |
| CP  | 4 TU-L   | 10:12:12 | Ready  | Same — all peers unchanged?         | [CN][]   |
| CD  | 4 TU-L   | 10:12:12 | Ready  | Same — only left back on DECK?      | [CN][]   |
| C2  | 4 TUSL   | 10:12:35 | Ready  | Press again — C occupied on row?    | [C2][]   |
| C0  | 4 TUSL   | 10:12:35 | Ready  | Same — no load note?                | [C2][]   |
| C3  | 2 TUSL   | 10:12:38 | Ready  | Press hidden C — row kept, C named? | [C3][]   |
| CH  | 2 TUSL   | 10:12:38 | Ready  | Same — no load note?                | [C3][]   |
| CX  | 2 TUSL   | 10:12:38 | Ready  | Same — A/B unchanged?               | [C3][]   |

### B on the right

| Row | Baseline | UTC      | Tier 2 | Card line                           | Evidence |
| --- | -------- | -------- | ------ | ----------------------------------- | -------- |
| BT  | 2 T-HL   | 10:14:26 | Ready  | Turn right one step — djay on Soma? | [BT][]   |
| BN  | 2 T-HL   | 10:14:29 | Ready  | Press for B — one r9 load pair?     | [BN][]   |
| B1  | 2 T-HL   | 10:14:29 | Ready  | Same — B paused on Soma in 5 s?     | [BN][]   |
| BP  | 2 T-HL   | 10:14:29 | Ready  | Same — all peers unchanged?         | [BN][]   |
| BD  | 2 T-HL   | 10:14:29 | Ready  | Same — only right back on DECK?     | [BN][]   |
| B2  | 2 TSHL   | 10:14:55 | Ready  | Press again — B occupied on row?    | [B2][]   |
| B0  | 2 TSHL   | 10:14:55 | Ready  | Same — no load note?                | [B2][]   |

### D on the right

These rows follow card order, not time. I rebuilt DT and DN with D empty at 10:18,
after D2/D0 and D3/DH/DX with D occupied at 10:15. STALE reuses that fresh DN picture
as setup only. No second press or stale event is implied.

| Row | Baseline | UTC      | Tier 2 | Card line                           | Evidence |
| --- | -------- | -------- | ------ | ----------------------------------- | -------- |
| DT  | 4 TUH-   | 10:18:13 | Ready  | Turn right one step — djay on Soma? | [DT][]   |
| DN  | 4 TUH-   | 10:18:17 | Ready  | Press for D — one r9 load pair?     | [DN][]   |
| D1  | 4 TUH-   | 10:18:17 | Ready  | Same — D paused on Soma in 5 s?     | [DN][]   |
| DP  | 4 TUH-   | 10:18:17 | Ready  | Same — all peers unchanged?         | [DN][]   |
| DD  | 4 TUH-   | 10:18:17 | Ready  | Same — only right back on DECK?     | [DN][]   |
| D2  | 4 TUHS   | 10:15:36 | Ready  | Press again — D occupied on row?    | [D2][]   |
| D0  | 4 TUHS   | 10:15:36 | Ready  | Same — no load note?                | [D2][]   |
| D3  | 2 TUHS   | 10:15:39 | Ready  | Press hidden D — row kept, D named? | [D3][]   |
| DH  | 2 TUHS   | 10:15:39 | Ready  | Same — no load note?                | [D3][]   |
| DX  | 2 TUHS   | 10:15:39 | Ready  | Same — A/B unchanged?               | [D3][]   |

## Guard and identity cards

PLAY shows Soma on C at 2.064 s with line volume 0% and system output muted. I paused at
2.656 s and returned the fader to the top. For MOVE, start from BN, then move djay alone
to Diwali. For FOCUS start again from BN and focus Search in Playlist without typing.
Both right mirrors retain Soma. Rebuild the actual selection proof before each gesture.

| Row   | Baseline | UTC      | Tier 2 | Card line                      | Evidence  |
| ----- | -------- | -------- | ------ | ------------------------------ | --------- |
| PLAY  | 4 TUSL   | 10:13:20 | Ready  | Press playing C — no note?     | [PLAY][]  |
| MOVE  | 2 T-HL   | 10:14:41 | Ready  | Press B after move — no note?  | [MOVE][]  |
| FOCUS | 2 T-HL   | 10:14:44 | Ready  | Press B in search — no note?   | [FOCUS][] |
| COPY  | 4 TUH-   | 10:16:39 | Skip   | One identity, no ambiguity     | [COPY][]  |
| EDIT  | 4 TUH-   | 10:16:42 | Ready  | Press edit — D paused on 24 s? | [EDIT][]  |

Use [270 Identity](README-library.md#252-edit-and-252-copy) in djay. In Rig, search the
local Library for `270` in source order. For EDIT select row 3, not the 48 s row 1.
The short mouse load resolved to `07143393324b21ecf593e633344f5e25` on D. **Skip COPY.**
Playlist rows 2 and 4 are identical 32 s files. Rig shows just one 270 Copy because both
paths share one database identity, so a load could be legitimate. Leave the refusal test open
until two distinct recording IDs look identical in the selection proof.

## Conditional events only

[COLD before][preCold] and [after][COLD] show four occupied decks across a normal Rig
restart. All four titles had already returned at the first feed sample, and no unknown or
stale state was observed. DN shows the still-fresh state for STALE. Wait for actual loss
of previously known evidence. Do not eject an unknown deck. The expected refusal should
name the actual unknown letters and explain off-air recovery, not assume all four.

Use AN as an example of a verified empty target for either receipt branch. Only score a
branch if it happens during a real load. Stay on Soma with “load unconfirmed”, stop and
inspect djay before retrying. The expected refusal captions in card art are illustrations,
not captured errors. Count notes and automatic Play from the event, never from a still.

| Row      | Baseline | UTC      | Tier 2 | Card line                      | Evidence |
| -------- | -------- | -------- | ------ | ------------------------------ | -------- |
| COLD     | 4 TUHS   | 10:16:06 | Skip   | Press D — unknown decks named? | [COLD][] |
| HELP     | 4 TUHS   | 10:16:06 | Skip   | Same — off-air guidance?       | [COLD][] |
| ZERO     | 4 TUHS   | 10:16:06 | Skip   | Same — no load note?           | [COLD][] |
| STALE    | 4 TUH-   | 10:18:17 | Skip   | Press D — silent until fresh?  | [DN][]   |
| missingU | 2 -UHL   | 10:10:52 | Skip   | Check row — unconfirmed?       | [AN][]   |
| missingN | 2 -UHL   | 10:10:52 | Skip   | Same — no second pair?         | [AN][]   |
| missingP | 2 -UHL   | 10:10:52 | Skip   | Same — no auto Play?           | [AN][]   |
| wrongU   | 2 -UHL   | 10:10:52 | Skip   | Check row — unconfirmed?       | [AN][]   |
| wrongN   | 2 -UHL   | 10:10:52 | Skip   | Same — no second pair?         | [AN][]   |
| wrongP   | 2 -UHL   | 10:10:52 | Skip   | Same — no auto Play?           | [AN][]   |

DJ Rig quit normally. After removing the two new selector pins, preferences and Shows
matched the backup. I left Four Decks at `4 TUHL`, muted, with Diwali focused.

[AT]: g4-AT-pair.png
[AN]: g4-AN-pair.png
[A1]: g4-A1-pair.png
[A2]: g4-A2-pair.png
[MR]: g4-MR-pair.png
[CT]: g4-CT-pair.png
[CN]: g4-CN-pair.png
[C1]: g4-C1-pair.png
[C2]: g4-C2-pair.png
[C3]: g4-C3-pair.png
[BT]: g4-BT-pair.png
[BN]: g4-BN-pair.png
[B1]: g4-B1-pair.png
[B2]: g4-B2-pair.png
[DT]: g4-DT-pair.png
[DN]: g4-DN-pair.png
[D1]: g4-D1-pair.png
[D2]: g4-D2-pair.png
[D3]: g4-D3-pair.png
[MOVE]: g4-MOVE-pair.png
[FOCUS]: g4-FOCUS-pair.png
[PLAY]: g4-PLAY-pair.png
[COLD]: g4-COLD-pair.png
[EDIT]: g4-EDIT-pair.png
[COPY]: g4-COPY-pair.png
[short]: g4-short-pair.png
[preCold]: g4-preCold-pair.png
