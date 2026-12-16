---
summary: Four-deck mirror comparisons and Tranki reset pictures before attended Browse loads.
type: capture
issues: [270, 222, 254, 279]
---

# Group 3: Four Decks and paired-load setup

**Morning prerequisite: NI services were not restored overnight.** Before the S8 batch,
start them, for example by rebooting or opening Native Access or Controller Editor.
Verify normal operation and quit Controller Editor before Start S8.

UTC on 2026-12-16. `~/Applications/DJ Rig.app` build 161 (`d91a97c`) used its bundled
receiver with djay Pro 6.0.2, PID 85712. System output was muted. I used the Mac selectors
on the restored show, not the S8. No Start S8 or hardware output. **All rows: physical: open.**

## Issue 222: Ordinary deck data

| Rows | UTC         | Result      | Evidence                        |
| ---- | ----------- | ----------- | ------------------------------- |
| C    | 09:53:38–39 | tier 2 PASS | `g3-C-djay.png`, `g3-C-rig.png` |
| A    | 09:53:40–41 | tier 2 PASS | `g3-A-djay.png`, `g3-A-rig.png` |
| D    | 09:53:42–43 | tier 2 PASS | `g3-D-djay.png`, `g3-D-rig.png` |
| B    | 09:53:44–45 | tier 2 PASS | `g3-B-djay.png`, `g3-B-rig.png` |

Each DECK mirror showed its own title, artist, paused state, 0:00 elapsed and cue pattern.
The other side stayed on B during C → A and on A during D → B. The Partner footer showed
A, C, B and D respectively. No analysis waveform appeared on C or D.

| Position      | Title      | djay BPM / key | djay left | Mirror left | Saved cues |
| ------------- | ---------- | -------------- | --------- | ----------- | ---------- |
| 3 lower left  | Diwali     | 135.0 / 2A     | 3:06.67   | 3:06        | 8          |
| 1 upper left  | Tranki     | 75.0 / 7A      | 3:18.20   | 3:18        | 8          |
| 4 lower right | La Noche 2 | 127.0 / 5B     | 2:24.57   | 2:24        | 8          |
| 2 upper right | Duro       | 150.0 / 5B     | 3:04.00   | 3:04        | 5          |

Cue positions broadly matched the overviews. Duro's first two cues (0.20 and 2.20 s)
overlap at this scale. Only four distinct flags were clear on B. See `g3-state.log.gz`
for v2 readings and saved cue times by track ID.

### Why BPM and key were dashes even on A and B

The pass covers deck selection and the ordinary data this live feed supplies, **not full
field parity**. All four mirrors lacked BPM and key while djay showed both. The service
was connected. In `g3-feed.log.gz` the source was receiving, all four track IDs resolved
and none of the four complete deck frames contained BPM or key.

Build 161 expects dashes on this path for **every** deck. [Issue 279][gap] tracks this
known gap in the otherwise passing comparisons. This is not a C/D analysis
fallback or a failed title lookup. In `d91a97c`, under `macos/`:

- `DJRig/HubFrame.swift:9–22,48–72` decodes the live deck and builds its snapshot without
  BPM or key. `S8Views/DeckSnapshot.swift:81–82` defaults both to nil.
- `DJRig/RigSession.swift:108–123` adds saved cues, not tempo or key from the library.
- `S8Views/RigPageRenderer.swift:240–253` reads those two snapshot fields directly and
  draws a dash for each missing value. It does not read the waveform or Coach for them.

## Issue 254: Baselines only

I ran the [Tranki reset](README-library.md#254-tr0-and-254-tr1) before each pair. It checked
Four Decks, Playback = Pause and Protect active deck on. All Music had one focused result,
Tranki, row 1, 03:18. The feed reported A–D unloaded. Both mirrors and both Partner footers
said “No track loaded” even though the service banner said “Waiting for deck state”.

| Rows             | UTC         | Result         | Evidence                                |
| ---------------- | ----------- | -------------- | --------------------------------------- |
| TR0A0–2, TR0B0–2 | 09:54:50    | tier 2 NOT RUN | `g3-TR0-djay.png`, `g3-TR0-rig.png`     |
| TR1A0–2, TR1B0–2 | 09:55:09–10 | tier 2 NOT RUN | `g3-TR1-djay.png`, `g3-TR1-rig.png`     |
| PAUSE            | 09:56:23–24 | tier 2 NOT RUN | `g3-PAUSE-djay.png`, `g3-PAUSE-rig.png` |
| LIVE             | 09:57:20–21 | tier 2 NOT RUN | `g3-LIVE-djay.png`, `g3-LIVE-rig.png`   |

Both Browse knobs pointed to djay. That does not prove or authorize the original left and
right load path. Skip both pairs until independently confirmed and approved. Do not substitute
two DJ Rig routes. No physical press or untitled load occurred. The times mark setup only.

- TR0: Press left then right within about 3 s — does Tranki appear on A then B in djay,
  DJ Rig and physical DECK, and stay on both after the pair?
- TR1: Reset and space the same presses apart — do all three views retain both titles?
- PAUSE: Observe a naturally untitled pair with all decks stopped — at most one guarded
  sender refresh?
- LIVE: Observe a naturally untitled pair during existing play — zero sender refreshes?

For each pair expect paused Tranki on A and B at 0:00, 3:18 left, C/D empty. The card
pictures use A's loaded snapshot and a separate mouse load on B between resets, with empty
partners. They are references, not paired-load results. Record each press once for djay (0),
mirror (1) and hardware (2). Keep per-deck OSC and v2 order if a title goes missing.

For the conditional pictures A, B and D were empty. The left Partner showed C Diwali paused
at zero, then playing at 2.11 s with C volume 0%. I paused C at 3.22 s and restored 100%.
Use the sender log to count refreshes, not a still picture. Do not provoke title loss.

## Handoff

I reset to empty decks and quit DJ Rig. I removed the two selector pins it saved. Exported
preferences and Shows matched the backup. I reopened djay muted as PID 91905 after the
second exit and repeated the empty Tranki reset. I did not replace djay library or
settings files.

### Sender of the two exit signals

`g3-exits.log.gz` records local time (UTC−08:00). At 09:46:15.313 UTC during group 2 and
09:58:02.126 during group 3, launchd reported the same sender for djay PIDs 55601 and
85712: `SIGKILL | sent by 19.7.0[18223]`. The recorded command was `19.7.0`, parent 17849.
A later process listing (`g3-sender.log.gz`) showed the same PID and parent,
with an `omp` command path. **Inference:** the orchestrator suspects agent job cleanup.
The logs do not establish the trigger.

DJ Rig PID 86618 finished quitting normally at 09:57:59.161, almost three seconds before
the second kill. The same sender killed NIHardwareService PID 76951 at 09:58:02.087 UTC.
NIHardwareAgent was not running at session start. The orchestrator later found no
`NIHardware*` process or corresponding launchd job. This was not a verified NI recovery.

[gap]: https://github.com/gootecks/S8-DJAY-BRIDGE/issues/279
