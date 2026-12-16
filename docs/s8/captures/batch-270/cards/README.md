---
summary: Morning swipe cards and offline panel examples for the attended DJ Rig release check.
type: capture
issues: [270]
---

# Morning S8 cards · DJ Rig 0.8.0 draft

All physical answers are open; see [batch scope][batch] and [card data](cards.tsv). Treat each
bullet as one swipe. **One gesture per event.** Capture it once, then answer its other cards
from that recording. The Mac operator checks logs and peers while the player watches the S8.
Skip missing prerequisites; a Mac preview never passes a physical card.

[batch]: https://github.com/gootecks/S8-DJAY-BRIDGE/issues/270

Before starting, agree on this subset, muted files, playback, bounded output, NI handoff and
rollback. Record installed path, build, SHA, kit pin, djay version and PID, mapping, routes,
show, panel settings and pre-handoff pictures; close Controller Editor. Start unlocked and
unpinned on default r9 with no custom press, no routes and only the bundled OSC receiver at
127.0.0.1:10000. Verify Accessibility and MIDI attachment; block loads if either fails.
Every Start may stop NIHardwareAgent. No mapping or template edits; no extra hardware writes.

Record ID, side, yes/no or skip, UTC, elapsed stream time, layout, visible Space, values,
latency, errors and proof link. Estimates assume ready fixtures. Stop even if interrupted.

<?toc?>

- [1: Release recheck, Four Decks, 6 min](#1-release-recheck-four-decks-6-min)
- [2: Two Decks, staged show, 5 min](#2-two-decks-staged-show-5-min)
- [3a: Four Decks, fallback and restore, 7 min](#3a-four-decks-fallback-and-restore-7-min)
- [3b: Four Decks, Tranki pair, 8 min](#3b-four-decks-tranki-pair-8-min)
- [4a: Left Browse to A, 10 min](#4a-left-browse-to-a-10-min)
- [4b: Left Browse to C, 10 min](#4b-left-browse-to-c-10-min)
- [4c: Right Browse to B, 10 min](#4c-right-browse-to-b-10-min)
- [4d: Right Browse to D, 10 min](#4d-right-browse-to-d-10-min)
- [4e: Guarded refusals, 10 min](#4e-guarded-refusals-10-min)
- [4f: Receipt exceptions only, 3 min](#4f-receipt-exceptions-only-3-min)
- [4g: Live recommendations and joins, 12 min](#4g-live-recommendations-and-joins-12-min)
- [5: Isolated A+B Coach replay, 8 min](#5-isolated-ab-coach-replay-8-min)
- [6a: My Files, mirrored folders, 7 min](#6a-my-files-mirrored-folders-7-min)
- [6b: Search and unsupported sources, 5 min](#6b-search-and-unsupported-sources-5-min)
- [7: Stop and restore, 4 min](#7-stop-and-restore-4-min)
- [Building the expected pictures](#building-the-expected-pictures)
- [Pending baseline pictures](#pending-baseline-pictures)
- [Excluded](#excluded)

<?/toc?>

## 1: Release recheck, Four Decks, 6 min

Release build only; the [group 1 record](../README-g1.md) shows a pass on build 161, but the
issue asks for another check on release. With routes off, let startup refresh finish (30 s).
Verify four distinct paused, stationary titles; select C/B on DECK. Only with separate
consent, interrupt the verified bundled child once. Keep DJ Rig or djay in front; allow 30 s
without manual refresh, and compare exact titles, not just deck letters.

- #254-R7S · Watch the replacement reconnect — Does DECK show C’s exact current title?
- #254-R8S · Check the same reconnect — Does DECK show B’s exact current title?
- #254-AS · Select A on the left — Does DECK show A’s exact current title?
- #254-DS · Select D on the right — Does DECK show D’s exact current title?

## 2: Two Decks, staged show, 5 min

Pause A/B. Save both panels, show and routes. Use local Browse and default page buttons. Stage
only the [Evening example](https://github.com/gootecks/S8-DJAY-BRIDGE/pull/267). Compare
style, not simulated titles. Before SW, move both modules to the right in preview.

- #222-L · Promote Evening on the left — Is the left selection amber?
- #222-BG · Check the same promotion — Is the left background purple?
- #222-FT · Check the same promotion — Does Status replace Partner on the left?
- #222-R · Check the same promotion — Is the right panel unchanged?
- #222-SW · Promote the right placement — Is the example now confined to the right?

![Left before](222-left-plain.png)

![Left after promotion](222-left.png)

![Right unchanged](222-right-plain.png)

![Right after moving both modules](222-right.png)

## 3a: Four Decks, fallback and restore, 7 min

Show A–D. Use A/B with normal data and C/D without analysis. Leave both modules on the right.
Open Browse locally before each turn. Before OLDL disable both modules and stage the saved
show. Restore before changing routes.

- #222-C · Select C — Does C show its own ordinary deck data?
- #222-A · Select A — Does A show its own ordinary deck data?
- #222-D · Select D — Does D show its own ordinary deck data?
- #222-B · Select B — Does B show its own ordinary deck data?
- #222-BR0 · Turn the left Browse control — Does only the left selection move?
- #222-PG0 · Press left display button 5 — Does only the left page advance?
- #222-BR1 · Turn the right Browse control — Does only the right selection move?
- #222-PG1 · Press right display button 5 — Does only the right page advance?
- #222-OLDL · Restore the saved show — Does the left appearance match its baseline?
- #222-OLDR · Check the same restore — Does the right appearance match its baseline?
- #222-ROUTE · Check the same restore — Are the original routes intact?

## 3b: Four Decks, Tranki pair, 8 min

Skip unless the original left/right path is independently verified and approved; never enable
two DJ Rig routes. Start each pair with fresh evidence, A/B empty and stopped, Pause and
Protect on, Tranki selected. TR0: press left then right within about 3 s, before swiping; TR1:
reset and space the presses apart. Recheck both titles after each pair; keep per-deck OSC/v2
order on title loss. PAUSE/LIVE apply only on actual loss; never start playback to force it.

- #254-TR0A0 · Press left Browse once — Does djay show Tranki on A?
- #254-TR0A1 · Check that same press — Does DJ Rig show Tranki on A?
- #254-TR0A2 · Check that same press — Does physical DECK show Tranki on A?
- #254-TR0B0 · Press right Browse once — Does djay show Tranki on B?
- #254-TR0B1 · Check that same press — Does DJ Rig show Tranki on B?
- #254-TR0B2 · Check that same press — Does physical DECK show Tranki on B?
- #254-TR1A0 · Press left Browse once — Does djay show Tranki on A?
- #254-TR1A1 · Check that same press — Does DJ Rig show Tranki on A?
- #254-TR1A2 · Check that same press — Does physical DECK show Tranki on A?
- #254-TR1B0 · Press right Browse once — Does djay show Tranki on B?
- #254-TR1B1 · Check that same press — Does DJ Rig show Tranki on B?
- #254-TR1B2 · Check that same press — Does physical DECK show Tranki on B?
- #254-PAUSE · Inspect untitled pair, all paused — Was there at most one guarded refresh?
- #254-LIVE · Inspect loss during existing play — Are there zero sender refreshes?

## 4a: Left Browse to A, 10 min

For all protected loads, set Song Loading to Pause and enable Protect active deck. Keep target
Info visible and focus the local Library table. Verify fresh A–D states and record titles and
positions before each event. Monitor r9 load notes, use distinct files and press once per event.
On a bad receipt jump to 4f; stop fully before any route change.

Stop fully before routing only the left large knob to DJ Rig. Restart and verify attachment.
Two Decks, A visible, empty and stopped. Start on Diwali. After loading, keep A occupied and
highlight a different row before A2. Then select My Files while still routed for MR.

- #252-AT · Turn left Browse one detent — Does djay highlight Soma?
- #252-AN · Press Browse for empty A — Is there exactly one r9 load note pair?
- #252-A1 · Check that same press — Does A receive the exact selection paused within 5 s?
- #252-AP · Check that same press — Are all peer decks unchanged?
- #252-AD · Check that same press — Does only the loading panel return to DECK?
- #252-A2 · Press Browse for occupied A — Does the row show a named A occupied refusal?
- #252-A0 · Check that same press — Is the MIDI load log silent?
- #217-MR · Press Browse on My Files — Does My Files refuse the load?
- #217-MD · Check that same press — Are all decks unchanged?

## 4b: Left Browse to C, 10 min

Keep the left route. Four Decks, C visible, empty and stopped. Start on Diwali. After loading,
keep C occupied and highlight a different row before C2. For C3 hide C in Two Decks, still
targeting C. Never redirect to A/B.

- #252-CT · Turn left Browse one detent — Does djay highlight Soma?
- #252-CN · Press Browse for empty C — Is there exactly one r9 load note pair?
- #252-C1 · Check that same press — Does C receive the exact selection paused within 5 s?
- #252-CP · Check that same press — Are all peer decks unchanged?
- #252-CD · Check that same press — Does only the loading panel return to DECK?
- #252-C2 · Press Browse for occupied C — Does the row show a named C occupied refusal?
- #252-C0 · Check that same press — Is the MIDI load log silent?
- #252-C3 · Press Browse for hidden C — Does Browse retain the row with a named C refusal?
- #252-CH · Check that same press — Is the load log silent?
- #252-CX · Check that same press — Are A/B unchanged?

## 4c: Right Browse to B, 10 min

Stop fully before routing only the right large knob to DJ Rig. Restart and verify attachment.
Two Decks, B visible, empty and stopped. Start on Diwali. After loading, keep B occupied and
highlight a different row before B2.

- #252-BT · Turn right Browse one detent — Does djay highlight Soma?
- #252-BN · Press Browse for empty B — Is there exactly one r9 load note pair?
- #252-B1 · Check that same press — Does B receive the exact selection paused within 5 s?
- #252-BP · Check that same press — Are all peer decks unchanged?
- #252-BD · Check that same press — Does only the loading panel return to DECK?
- #252-B2 · Press Browse for occupied B — Does the row show a named B occupied refusal?
- #252-B0 · Check that same press — Is the MIDI load log silent?

## 4d: Right Browse to D, 10 min

Keep the right route. Four Decks, D visible, empty and stopped. Start on Diwali. After
loading, keep D occupied and highlight a different row before D2. For D3 hide D in Two Decks,
still targeting D. Never redirect to A/B.

- #252-DT · Turn right Browse one detent — Does djay highlight Soma?
- #252-DN · Press Browse for empty D — Is there exactly one r9 load note pair?
- #252-D1 · Check that same press — Does D receive the exact selection paused within 5 s?
- #252-DP · Check that same press — Are all peer decks unchanged?
- #252-DD · Check that same press — Does only the loading panel return to DECK?
- #252-D2 · Press Browse for occupied D — Does the row show a named D occupied refusal?
- #252-D0 · Check that same press — Is the MIDI load log silent?
- #252-D3 · Press Browse for hidden D — Does Browse retain the row with a named D refusal?
- #252-DH · Check that same press — Is the load log silent?
- #252-DX · Check that same press — Are A/B unchanged?

## 4e: Guarded refusals, 10 min

Keep one verified route. Set up each guard separately off-air. For MOVE change the djay
selection after proof; for FOCUS move focus off the table; for COLD restart occupied and
proceed only if letters are unknown. Check STALE separately with a previously known feed.
Restore evidence off-air in djay; unknown never means empty.

- #252-PLAY · Press Browse on playing target — Is the load log silent?
- #252-MOVE · Press Browse after selection moved — Is the load log silent?
- #252-FOCUS · Press Browse without table focus — Is the load log silent?
- #252-COLD · Press Browse with unknown decks — Does the refusal name the unknown decks?
- #252-HELP · Check that same press — Does it give off-air recovery guidance?
- #252-ZERO · Check that same press — Is the load log silent?
- #252-STALE · Press Browse with stale data — Is the load log silent until fresh evidence?

## 4f: Receipt exceptions only, 3 min

Only if a verified empty-target press above actually lacked a receipt or returned the wrong
one. Stop there. Use its recording, never inject a fault or press again. Inspect djay before
considering any retry.

- #252-missingU · Inspect missing receipt event — Does the row stay marked load unconfirmed?
- #252-missingN · Check that same press — Is there no second load note pair?
- #252-missingP · Check that same press — Is there no automatic Play?
- #252-wrongU · Inspect wrong receipt event — Does the row stay marked load unconfirmed?
- #252-wrongN · Check that same press — Is there no second load note pair?
- #252-wrongP · Check that same press — Is there no automatic Play?

## 4g: Live recommendations and joins, 12 min

N1: use the live offline next-up.json leader, exactly one fresh matching playing reference and
a matching software preview. Start one right button 8 step away; NEXT UP is not UP NEXT. For
W1/W2 use Four Decks, Waveform when available, independently matched recordings and landmarks,
current session/load proofs and software-verified joins. Skip without proof; time alone does
not qualify. Finish with a full Stop.

- #220-N1 · Press right 8 into NEXT UP — Does the first suggestion match the export leader?
- #220-W1 · Play C across its join — Does the left waveform scroll without a blank gap?
- #220-W2 · Play D across its join — Does the right waveform scroll without a blank gap?

## 5: Isolated A+B Coach replay, 8 min

Follow [replay setup and restore](../../../rig-replay.md). Keep djay paused, isolate the
publisher from the bundled receiver and confirm Coach. Enter `missing`, then `coach`; never
load from replay. Compare one frame per focus; tempo is a rounded difference. Stop forwarding
and restore the live feed and titles before Browse.

- #253-146-R5BK · Press right 5 into Coach — Does Right B show 9A → 8A (−1)?
- #253-146-R5BT · Read that same frame — Is the rounded difference A +0.0 BPM vs B?
- #253-146-R5BS · Read that same frame — Are all B stems up?
- #253-146-R5AK · Select A focus in Coach — Does Left A show 8A → 9A (+1)?
- #253-146-R5AT · Read that same frame — Is the rounded difference B −0.0 BPM vs A?
- #253-146-R5AS · Read that same frame — Is A VOX empty?

![Right B focus](253-B.png)

![Left A focus](253-A.png)

## 6a: My Files, mirrored folders, 7 min

Use local browsing with distinct anchors in a folder containing Thistle and Duro. Keep the
other panel on Coach. Scroll far enough to move the window. Visit Favorites before each
return. Mirror the setup for B.

- #217-AF · Turn the left list encoder — Does the folder highlight move?
- #217-AC · Check that same turn — Does right Coach stay put?
- #217-AH · Return left to My Files — Does the left highlight return?
- #217-AS · Check that same return — Does the left scroll position return?
- #217-BF · Turn the right list encoder — Does the folder highlight move?
- #217-BC · Check that same turn — Does left Coach stay put?
- #217-BH · Return right to My Files — Does the right highlight return?
- #217-BS · Check that same return — Does the right scroll position return?

## 6b: Search and unsupported sources, 5 min

On the left note the current options and highlight Thistle. Preview Duro, then switch source
before Cancel. For U0–U2 read the explanation only. Do not attempt a native search or load.
The example footer is not scored.

- #217-CS · Cancel the search — Is the original source restored?
- #217-CO · Check that same cancel — Are the original options restored?
- #217-CH · Check that same cancel — Is Thistle highlighted again?
- #217-U0 · Select Apple Music — Does it rule out native search and loading?
- #217-U1 · Select SoundCloud — Does it rule out native search and loading?
- #217-U2 · Select Live search — Does it rule out native search and loading?

![Apple Music](217-U0.png)

![SoundCloud](217-U1.png)

![Live search](217-U2.png)

## 7: Stop and restore, 4 min

Apply these safety checks at every Stop, including route changes and partial runs. They passed
in group 1 and are not new acceptance claims. Restore the saved show, settings, routes,
receiver and original NI ownership. Do not continue on a failed handoff.

- #251-END · Stop S8 once — Do both bridge endpoints disappear?
- #251-NI · Check that same Stop — Does NIHardwareAgent return?

## Building the expected pictures

Build S8Preview once from the repo root. On this Mac the executable sources are in
`macos/S8Preview`. Its `--rig-page-fixture` emits only a picture, not a record. The script
uses the same S8Views build and needs `pngquant`. It never starts the bridge or reads djay.

```sh
swift build --package-path macos --product S8Preview
cards=docs/s8/captures/batch-270/cards
bash "$cards/render.sh" "$TMPDIR/cards" "$cards"/snapshots/*.json
```

For a separate scratch build, set `S8_BIN` to its `debug` directory. Each input yields one
`.s8fr` and one `.png` with the input stem. As in [panel views](../../../panel-views.md),
the picture comes from the record, not a second drawing. The script wraps the record’s RGB565
payload in the [literal frame](../../../screen-transport.md) and decodes it before palette
compression. The PNG is lossy; keep the record outside Git for exact bytes. Neither is an S8
readback.

The [snapshots](snapshots/) use the PR 267 simulation, its mirrored right placement and the
unsupported source notices with no live footer data. The Coach pair uses the first `coach`
step from [the recorded pair](../../../rig-replay-coach.json), with the replay publisher’s
aliases and times. Compare only the named evidence, not sample partner data.

## Pending baseline pictures

`pending/` paths in the TSV reserve one PNG per named state. They are not links to evidence.
An empty path means no picture is needed. Save the matching JSON under the same stem. Use a
bare `DeckSnapshot` for default DECK or a panel object with `side` (left/right), `page`,
`deck`, `partner`, and, for Coach, `physicalPartner`. Include resolved `layout` (accent, main
and footer x/y/width/height, footerModule and deckMode) and six-digit `background` if styled.

- Deck: `schema: 1`, `deck` (1–4), `playing`, `playbackInferred`, `title`, `artist`, `bpm`
  and `key` as strings, `elapsed`, `remaining`, `duration` in seconds, `loopActive`, `notice`,
  `cues` (time, name, color). Omit unknown optional fields. Never substitute a known title.
- Lists: `page: browser` or `nextUp`, `list.source`, visible `list.rows` (id, title, subtitle),
  zero-based `list.selection` in the slice and exact `list.message`. Keep the scroll anchor,
  source, search and sort options alongside the capture. Capture both sides for isolation.
- 254 release A–D and TR0/TR1 A/B: post-event DECK with same-side partner. Use release data for
  recovery and Tranki after each pair. Mac observations share the physical gesture.
- 222 C/A/D/B, BR0/1, PG0/1 and restore-left/right: resolved page, deck, partner and style per
  side. Use list data for Browse. Confirm absent analysis for C/D. Save the pre-show baseline.
- 252 AT/CT/BT/DT: selected Soma slice. Loaded: paused target and peers. Occupied, hidden,
  PLAY, MOVE, FOCUS, COLD and STALE: retained slice and actual notice. Save missing/wrong only
  on occurrence. Log target, visibility, note pair, receipt identity and time separately.
- 217 A/B turn and return, cancel and refusal: My Files slice with folder name, Thistle/Duro,
  highlighted row, options and refusal where applicable. Keep the other Coach frame fixed.
- 220 N1: exported leader, source, reference ID and `nextUp` slice. W1/W2 need a live proof,
  not just this static renderer. Capture session ID, generation, track ID, proof tiles, zoom,
  join time and timed records across each join. A single still cannot prove smooth motion.

## Excluded

- 254 G0/G1 and the hidden or uncertain exit branches (S0/T0, S1/T1). No fault injection.
  Mac-only R7M/R8M/AM/DM are not panel swipes. CLR-C, CLR-B and F passed in group 1.
- 251 launches passed. WARN/RETRY did not apply. 108 EXT is out, including runner recovery.
- 219, 221, 187 and 71 are out of scope. 223 has no S8 rows. No venue or extra controller work.
- The batch defers 252 EDIT/COPY and 217 FAV/FR/FD/MISS/OFF/RE/Q/M pending distinct fixtures or
  grants. Leave them open until the operator adds them. Earlier backlog remains at source.
