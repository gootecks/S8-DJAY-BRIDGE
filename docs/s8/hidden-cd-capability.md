---
summary: What a warm receiver, Accessibility and the analysis cache can prove about hidden C/D decks.
type: reference
issues: [159]
---

# Following C/D in Two Decks

**Follow fresh telemetry; do not load a hidden destination.** A warm receiver kept both paused
titles while Two Decks hid C/D. Restarting the receiver lost all four titles even though every
position was fresh. Restarting OSC restored the titles, but neither spoken clip acquired a
recording ID. A matching name is not proof that the right file is loaded.

For current DJ Rig 0.9.2 operating steps, see [protected loading](exact-load-validation.md#protected-local-loading).
The receiver studies below are historical; they do not qualify hidden loading.

<?toc?>

- [Paused study: method and ground truth](#paused-study-method-and-ground-truth)
- [Event and recovery matrix](#event-and-recovery-matrix)
  - [Paused, visible in Four Decks](#paused-visible-in-four-decks)
  - [Hidden in Two Decks](#hidden-in-two-decks)
  - [Sources for the live rows](#sources-for-the-live-rows)
  - [Earlier playback and signal-loss replays](#earlier-playback-and-signal-loss-replays)
- [Cold djay launch with the receiver left running](#cold-djay-launch-with-the-receiver-left-running)
- [Live playback with C/D visible and hidden](#live-playback-with-cd-visible-and-hidden)
- [Deterministic replay](#deterministic-replay)
- [Refusal rules for protected loading](#refusal-rules-for-protected-loading)

<?/toc?>

## Paused study: method and ground truth

On 2026-12-15 a script drove djay's View and Deck menus with DJ Rig 0.6.0. It dragged two tagged
local speech files to visible C/D. It kept a read-only WebSocket open on `ws://127.0.0.1:10002/v2`
and opened a new client at each checkpoint. It read the Accessibility (AX) deck tree and checked
the library for analysis matches. There was no second UDP listener or controller output.

Both audio outputs went to the S8, so there was **no playback, audio change or djay restart**.
Only DJ Rig quit and relaunched. The session ended in Two Decks with the same music on A/B and
C/D ejected.

All four decks were paused at zero in Four Decks. These are the warm Two Decks snapshots for a
late subscriber. Age is the age of the observation at publication. After the receiver restart,
all four load states were unknown, with no ID.

| Deck  | Title              | Length    | Identity             | Age      |
| ----- | ------------------ | --------- | -------------------- | -------- |
| A / 1 | Duro               | 184.000 s | Resolved, ID present | 0.494 ms |
| B / 2 | Diwali             | 186.667 s | Resolved, ID present | 0.568 ms |
| C / 3 | Voice North, Study | 6.304 s   | Unmatched, no ID     | 0.616 ms |
| D / 4 | Voice South, Study | 7.304 s   | Unmatched, no ID     | 0.657 ms |

The four-deck [window](captures/hidden-cd/visible.png) and AX previews for
[C](captures/hidden-cd/visible-3.png) and [D](captures/hidden-cd/visible-4.png) agree on titles.
The two-deck [window](captures/hidden-cd/hidden.png) and previews for
[C](captures/hidden-cd/hidden-3.png) and [D](captures/hidden-cd/hidden-4.png) show why AX cannot
supply hidden identity. These are S8Preview file renders, not DJ Rig panels or physical screens.

## Event and recovery matrix

AX means the deck readout, v2 the djaykit WebSocket and cache the library analysis match for
the two speech files. A dash means not sampled. A snapshot proves state, not the intervening
action. Times from menu invocation or drag start to publication include UI work.

### Paused, visible in Four Decks

| Action      | AX                    | v2                   | Cache    |
| ----------- | --------------------- | -------------------- | -------- |
| Load        | Both titles, no times | Paused, generation 1 | No match |
| Eject       | Named title gone      | Unloaded, no ID      | No match |
| Set cue 1   | No cue value          | Motion only          | No match |
| Delete cues | No cue value          | Motion only          | No match |
| Spoken end  | —                     | Not measured live    | —        |

- Load took 2.043 s on C and 1.722 s on D. Eject took 70 ms on C and 75 ms on D. The partner
  stayed unchanged. Eject did not increment the generation.
- The script invoked both cue commands on the study files only. In 2.82 s after set, C sent 56
  motion frames and D sent 57. In 2.77–2.78 s after clear, C sent 56 and D sent 55. Neither
  command yielded a cue event or a library match at +3.2 s. That does not prove persistence.

### Hidden in Two Decks

| Case                     | AX            | v2                        | Cache    |
| ------------------------ | ------------- | ------------------------- | -------- |
| Late attach: loaded      | A/B only      | Both paused, generation 2 | No match |
| Late attach: eject       | A/B only      | C out, then both out      | —        |
| Late attach: cue set     | A/B only      | Not exposed by v2         | No match |
| Late attach: delete      | —             | Not exposed by v2         | —        |
| Hidden load/eject        | No target     | No action attempted       | —        |
| Hidden cue set/delete    | No menu       | No action attempted       | —        |
| Restart: loaded          | A/B only      | Unknown, generation 0     | No match |
| OSC Stop/Start           | A/B only      | Paused, generation 1      | No match |
| Restart: eject           | Visible again | Both ejects seen          | No match |
| Restart: cue edits       | —             | No history of edits       | —        |
| Late/restart: spoken end | —             | Not measured live         | —        |

- At +0.923 s after switching layouts the late client saw both titles, lengths and zero
  positions. Generation 2 followed a sender refresh. After the first visible eject, D was still
  paused. The eject events were aged 13.339 ms on C and 6.630 ms on D. The later hidden
  snapshot showed both unloaded, aged 0.539 ms and 0.579 ms respectively.
- A new receiver session inferred stationary decks at +139 ms. At +2.82 s it still lacked
  titles, lengths and IDs. Stopping OSC left stale data aged 1.011 s. Starting OSC returned all
  four titles and fresh paused C/D at +83 ms. Both ejects followed that refresh. Changes during
  downtime cannot be reconstructed.

### Sources for the live rows

The compressed JSON Lines files preserve every line, with session and recording IDs replaced.
Read with `gzip -dc`. E4 and E5 cite line numbers in the
[fourth events](captures/hidden-cd/fourth-events.log.gz) and
[fifth events](captures/hidden-cd/fifth-events.log.gz) logs. W4 and W5 cite `sequence` in the
[fourth wire](captures/hidden-cd/fourth-wire.log.gz) and
[fifth wire](captures/hidden-cd/fifth-wire.log.gz) logs. Each wire log is a continuous client,
not the new clients in the events logs.

Use `ax` for the visible deck fields, `feed` for late snapshots and `records: []` for a library
miss. Subtract the action's `at` from `published_monotonic_ms` for wire delays, or from the next
checkpoint's `at` for sample windows. Both clocks use milliseconds.

- Load: E4 9–11 and 12–14 cover each drag, readout and cache check. W4 7205 and 7521 give the
  load times and generation. E4 15–16 show both paused.
- Warm identity table and late load: E5 5–10 show the sender refresh and paused state. E5 11–13
  give the layout switch, +0.923 s sample, all four ages, lengths, IDs and cache result.
- Set cue: E5 15–17 and 25–27. Count only C in W5 10792–11012 and D in W5 11508–11732.
  E5 18–20 and 28–30 cover the hidden readouts and cache. No separate late delete sample.
- Clear cues: E5 22–24 and 32–34. Count only C in W5 11238–11458 and D in W5 11958–12174.
  For both commands the first two event lines bound the motion count. The third gives the
  cache result at about +3.2 s.
- Restart: E5 35–40 show the layout, restart and library check. Measure from W5 1 in the new
  session to W5 16–17 for +139 ms and to E5 39 for +2.82 s. E5 41–45 cover OSC Stop/Start.
  W5 410–414 give the stale ages. From E5 43 to W5 425–428 is +83 ms.
- Eject: E5 46–50 and 53–56 cover both actions, AX and cache. W5 708 and 952 give the delays
  and event ages. E5 52 and 58 show the hidden states. The later ages are in E5 58, snapshot
  sequences 1117–1118, not the eject frames.
- E5 12 shows no hidden AX target. The missing C/D menu was observed by the live script, raw
  log not committed. No hidden edit or change during downtime is claimed.

### Earlier playback and signal-loss replays

These rows use earlier captures, not a live djay launch or playback test. Neither AX nor the
cache was sampled. Cold receiver startup is a proxy for missing data, **not** a djay restart.

| Case                        | AX  | v2 replay                         | Cache |
| --------------------------- | --- | --------------------------------- | ----- |
| Hidden playing              | —   | C/D advanced independently        | —     |
| Cold receiver: load         | —   | C moving, D at zero, both unknown | —     |
| Cold: eject, cue set/delete | —   | No prior state or cue history     | —     |
| Stale D: load/eject         | —   | D lost its title, C kept moving   | —     |
| Stale D: cue set/delete     | —   | Cannot infer edits                | —     |
| Cold/stale: spoken end      | —   | Not measured live                 | —     |
| Music end proxy             | —   | D back at zero, still loaded      | —     |

- The [issue comment](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/159#issuecomment-7662627842)
  reports six hidden seconds (C 3.414→9.392 s, D 3.350→9.328 s) and 15 loop wraps in 608
  positions. Those figures are cited, not replayed here.
- In `cold`, C advanced 27.408→27.611 s in 194 ms while D stayed at zero.
- With D withheld, D was fresh at +509 ms and stale at +1.204 s. C kept moving. Clear only the
  stale deck's title and details. Show it as unavailable, not stopped or empty.
- In `end`, a music capture of unknown layout, D reached 244.77135 s, then zero while
  still playing. The receiver inferred a stop 211 ms later. B advanced. A return to zero does
  not prove an end, pause or eject.

No saved cue or waveform can be joined to these unmatched clips. A saved point would not prove
a live jump.

## Cold djay launch with the receiver left running

In a separate run on 2026-12-15, djay Pro 6.0.2 (72438) quit with four resolved music tracks
paused in Two Decks. A read-only v2 subscriber stayed connected. The receiver did not restart.
The [launch replay](../../macos/DJRigTests/Fixtures/hidden-cd/djay-launch.json) retains the
first deck frames after the gap. The sequence numbers are the original ones.

| Deck | Before quit | Stale eject: sequence / age (ms) | First fresh: sequence | State    |
| ---- | ----------- | -------------------------------- | --------------------- | -------- |
| A    | 0 s         | 211234 / 3387.964                | 211238                | Unloaded |
| B    | 0 s         | 211235 / 3391.331                | 211239                | Unloaded |
| C    | 2.822 s     | 211236 / 3392.564                | 211240                | Unloaded |
| D    | 0 s         | 211237 / 3393.806                | 211241                | Unloaded |

The source went stale at 211228. It resumed at 211233 **before** a fresh deck observation.
All four stale ejects had unknown load state. The four `recovered` frames had `loaded: false`,
no title, ID or position and no playing source. That is not an observed pause.

AX had empty
title and time fields on A/B; switching back to Four Decks showed empty C/D as well. All four
music titles still matched analyzed library rows. Those rows cannot restore live identity.

## Live playback with C/D visible and hidden

The second study used djay's My Files browser to load two local spoken clips, Study North
on C and Study South on D. It kept the existing receiver and a read-only `/v2` client.
The temporary virtual MIDI port had no S8 route. Channels 1–4 addressed A–D directly.

The [sanitized trace](captures/hidden-cd/playback.log.gz) contains JSON lines:
`[relative seconds, kind, payload]`. Use `gzip -dc` to read it. `ws` is a v2 frame;
`feedback` is a MIDI byte array. `mark` records the script's requests and checkpoints.
Each checkpoint includes the AX fields and the last v2 values by deck.

The script used `scrubbing` (CC 1, value 15) and `cuePositionCuePoint1` (note 2) to set up
each clip. In both layouts it sent CC 1 at 61, then note 3 for
`jumpToCueConsideringPlayStateCuePoint1`. It toggled `playPause` (note 0) around a one-beat
loop (`autoLoop1BeatInterval`, note 4 twice). The table gives v2 sequences, not MIDI times.

| Layout | Deck | Seek   | Cue return | Play   | Loop on/off   | Wraps | Pause  |
| ------ | ---- | ------ | ---------- | ------ | ------------- | ----- | ------ |
| Four   | C    | 292632 | 292691     | 292736 | 292794/292932 | 2     | 292984 |
| Four   | D    | 293041 | 293096     | 293145 | 293200/293338 | 1     | 293390 |
| Two    | C    | 293491 | 293547     | 293595 | 293652/293791 | 2     | 293844 |
| Two    | D    | 293897 | 293957     | 294002 | 294058/294196 | 1     | 294249 |

- Both layouts showed the same seek and cue positions: C 4.770→1.429 s, D 4.776→1.114 s.
  Each cue press briefly played; release paused and returned to the cue. The feed called the
  jumps `seek`, not cue edits. The loop bounds survived loop exit. Use `loop_active` rather
  than the presence of bounds. Hidden C wrapped at 293701 and 293754, D at 294159.
- Four Decks AX showed both titles, blank sections and whole seconds remaining. C showed
  −00:05 after seek and −00:08 after jumping. The loop control value was null. Two Decks AX
  showed only A/B. At the layout switch C/D stayed paused at 3.185/3.222 s. Neither speech
  title matched a library item in the `cache` samples in either layout. Those samples list
  title matches and whether each has `mediaItemAnalyzedData`, not live transport.
- With A playing music, both hidden clips played from about 6.49 s. C reported an observed
  pause at 9.984 s and a seek to zero (294831–294832). D did the same at 9.997 s
  (294885–294886). A advanced from 1.862 to 6.923 s between `overlap` and `end`.
  Both clips remained loaded without recording IDs. Back in Four Decks, AX showed both
  titles and −00:09. Only the later visible ejects cleared them (295218 and 295317).
  The script requested deletion of cue 1 on each clip before eject. No end event was needed
  to observe the pause, but neither a pause nor a seek proves why playback stopped.

The `hidden-actions` and `spoken-end` fixtures sample these two intervals. They test that
cue and loop motion preserve identity and that an observed stop is not an eject. The run
ended in Two Decks with the original A/B tracks paused at zero and C/D empty.

## Deterministic replay

Run `swift test --package-path macos --filter HiddenDeckReplayTests`. No live receiver, AX
permission, sleeps or hardware are required.

The [fixtures](../../macos/DJRigTests/Fixtures/hidden-cd/) retain selected v2 fields and gaps.
Session IDs, library IDs and music labels are pseudonyms. Each trace starts a fresh consumer
at 10,000 ms on a relative publication clock. Sequence gaps are intentional. Observation age is
preserved.

- `loads`, `visible`, `hidden`, `restart`, `refresh` and `eject` come from the live script.
  The first drag run and the layout/recovery run are separate. The paired images show AX, not
  the WebSocket test.
- `moving` and `cold` use djaykit's `hidden-decks-159/raw.jsonl` and `restart-raw.jsonl` through
  its v2 motion reducer (`ee3d261`). `moving` keeps the first C/D pair and only later C samples
  to model D loss. The dropout is deliberate. `cold` starts without load flags.
- `end` uses `test-20261209-015957.jsonl` through the same reducer around 1796811262.5 s. It
  tests inferred transport, not a verified automatic completion or a spoken clip.

## Refusal rules for [protected loading](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/216)

1. Require a visible, focused and stable target. Refuse hidden C/D, a changed deck, focus loss
   or a changed selection. Never redirect to A/B or switch layouts behind the user.
2. Require fresh evidence for A–D, including hidden peers. A deck can expire independently
   after one second. Restore a stale feed off-air; resumed timing can leave load state unknown
   until fresh load or eject evidence arrives. Check named decks in Four Decks, using a test
   load and eject only on a confirmed empty deck. Never reload a playing deck. Neither stale,
   unknown nor inferred stationary means empty. Eject need not increment the generation.
3. Refuse occupied or playing decks. Require independent exact local identity and confirmed
   pause after loading. Neither a matching title nor motion proves either. Leave unmatched,
   ambiguous and unsupported providers browse-only. A loaded peer needs a resolved recording,
   known position and stable transport. Inferred transport is allowed for that peer, including
   hidden C/D; it cannot prove the target paused after loading.
4. On timeout or conflicting evidence stop without autoplay, retry or another load. If the
   note may have been sent, check djay before pressing again. The
   [0.9.1 (184) attended check](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/323)
   passed visible C/D and a Two Decks load to B with a known, inferred-paused hidden C.
   It did not load hidden C; hidden destinations remain blocked.
