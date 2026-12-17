---
summary: Morning swipe cards and offline panel examples for the attended DJ Rig release check.
type: capture
issues: [270]
---

# Morning S8 cards · DJ Rig 0.8.0

Physical answers remain open; see [batch scope][batch] and [card data](cards.tsv). Treat each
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

133 cards, including a reusable Stop pair. Up to 27 may be skipped: 14 in 3b, ten in 4f and
three in 4g. Repeat [group 7](#7-every-stop-and-final-restore-4-min) at every Stop. Refusals
are examples. For blank pictures check the named screen, setting or log directly.

<?toc?>

- [Controls on build 163](#controls-on-build-163)
- [1: Release recheck, Four Decks, 6 min](#1-release-recheck-four-decks-6-min)
- [2: Two Decks, staged show, 7 min](#2-two-decks-staged-show-7-min)
- [3a: Four Decks, selectors and controls, 7 min](#3a-four-decks-selectors-and-controls-7-min)
- [3b: Four Decks, Tranki pair, 8 min](#3b-four-decks-tranki-pair-8-min)
- [4a: Left Browse to A, 12 min](#4a-left-browse-to-a-12-min)
- [4b: Left Browse to C, 12 min](#4b-left-browse-to-c-12-min)
- [4c: Right Browse to B, 12 min](#4c-right-browse-to-b-12-min)
- [4d: Right Browse to D, 12 min](#4d-right-browse-to-d-12-min)
- [4e: Four Decks, identity on D, 6 min](#4e-four-decks-identity-on-d-6-min)
- [4f: Conditional guards and receipts, 9 min](#4f-conditional-guards-and-receipts-9-min)
- [4g: Live recommendations and joins, 12 min](#4g-live-recommendations-and-joins-12-min)
- [5: Isolated A+B Coach replay, 8 min](#5-isolated-ab-coach-replay-8-min)
- [6a: My Files and Favorites, 12 min](#6a-my-files-and-favorites-12-min)
- [6b: Search and unsupported sources, 5 min](#6b-search-and-unsupported-sources-5-min)
- [6c: Partial and Portable folders, 9 min](#6c-partial-and-portable-folders-9-min)
- [7: Every Stop and final restore, 4 min](#7-every-stop-and-final-restore-4-min)
- [Mac-side rows still open](#mac-side-rows-still-open)
- [Building the expected pictures](#building-the-expected-pictures)
- [Excluded](#excluded)

<?/toc?>

## Controls on build 163

Under each DJ Rig preview: deck pin (`Follow A`), page menu (`DECK ▾`), expand icon. Choose
Browse first: only list pages show the sliders icon (Browser options) at far right. For Coach
use display button 5 from Deck or page menu → Coach. The first smooth encoder under that
screen moves the panel highlight one row per click, not the Browse knob.

Stop fully before changing DJ Rig → Setup… → Assignments → Browse knobs. Left only reads
`Panel buttons → DJ Rig: Left Browse → DJ Rig · Right Browse → djay`. Check attachment on Start.

**Every protected Browse press** (#282): click the row in djay’s list with djay frontmost.
Turn the panel list encoder one click down and one up to redraw. Check the highlight, then
press Browse once without touching the Mac. Only MOVE and FOCUS break focus or selection.

In Two Decks an inferred loaded hidden deck can block all loads: “no fresh deck evidence”
(#281). Always eject C and D in Four Decks first.

## 1: Release recheck, Four Decks, 6 min

Release build only; build 161 passed, but the batch requests a release recheck. Start with
routes off and wait 30 s for startup refresh. Pause A Tranki, B Duro, C Diwali and D La Noche
2 at zero; select C/B on DECK. With separate consent only, interrupt the verified bundled
child once. Keep DJ Rig or djay frontmost and allow 30 s without manual refresh. Pictures show
the target titles, not a captured recovery.

- #254-R7S · Watch the replacement reconnect — Does DECK show C’s exact current title?
  ![222-C reference](222-C.png)
- #254-R8S · Check the same reconnect — Does DECK show B’s exact current title?
  ![222-B reference](222-B.png)
- #254-AS · Select A on the left — Does DECK show A’s exact current title?
  ![222-A reference](222-A.png)
- #254-DS · Select D on the right — Does DECK show D’s exact current title?
  ![222-D reference](222-D.png)

## 2: Two Decks, staged show, 7 min

Eject C/D in Four Decks, then switch to Two Decks. Pause A Tranki and B Duro at zero.
Save both panel pictures, show name and routes. Partner is the other deck’s bottom strip;
compare style, not unloaded vs unknown. **Click Confirm once and wait**: it may not apply
(#280). Have the Mac operator check the revision before another click.

1. Shows → Import… → [Evening.djrig](https://github.com/gootecks/S8-DJAY-BRIDGE/pull/267)
   → Confirm. In Workspace modules check `warm` and `detail`: Left on, Right off.
2. L/BG/FT/R: Shows → Staged preview → Promote… → Confirm. Note the original in Revisions.
3. SW: Shows → Workspace modules → `warm` and `detail`: Left off, Right on for both.
   Staged preview → Promote… → Confirm.
4. OLDL/OLDR: Shows → Revisions → original from step 2 → Preview → Restore… → Confirm.
   Verify the live name. Disabling both modules in Evening does not restore the original.
5. ROUTE: Setup… → Assignments → Browse knobs. Compare with the saved routes.

![Left baseline](222-left-plain.png)

- #222-L · Promote Evening on the left — Is the left selection amber?
- #222-BG · Check the same promotion — Is the left background purple?
- #222-FT · Check the same promotion — Does Status replace Partner on the left?
  ![222-left reference](222-left.png)
- #222-R · Check the same promotion — Is the right panel unchanged?
  ![222-right-plain reference](222-right-plain.png)
- #222-SW · Promote the right placement — Is the example now confined to the right?
  ![222-right reference](222-right.png)
- #222-OLDL · Restore the saved show — Does the left appearance match its baseline?
  ![222-restore-left reference](222-restore-left.png)
- #222-OLDR · Check the same restore — Does the right appearance match its baseline?
  ![222-restore-right reference](222-restore-right.png)
- #222-ROUTE · Read Setup after that restore — Are the original routes intact?

## 3a: Four Decks, selectors and controls, 7 min

Reload paused group 1 titles on the restored show, no C/D analysis. Compare title, artist,
time and cues (build 161 shows BPM and key dashes). Use default buttons. Under each preview
choose page menu → Browse → sliders icon → Source → Library. Sort by BPM ascending and
select Diwali. Turn the first smooth encoder under that screen, not the Browse knob.

- #222-C · Select C — Does C show its own ordinary deck data?
  ![222-C reference](222-C.png)
- #222-A · Select A — Does A show its own ordinary deck data?
  ![222-A reference](222-A.png)
- #222-D · Select D — Does D show its own ordinary deck data?
  ![222-D reference](222-D.png)
- #222-B · Select B — Does B show its own ordinary deck data?
  ![222-B reference](222-B.png)
- #222-BR0 · Turn the first smooth encoder under the left screen one click down — Does only
  the left highlight move to Soma?
  ![222-BR0 reference](222-BR0.png)
- #222-PG0 · Press left display button 5 — Does only the left side return to DECK?
  ![222-A reference](222-A.png)
- #222-BR1 · Turn the first smooth encoder under the right screen one click down — Does only
  the right highlight move to Soma?
  ![222-BR1 reference](222-BR1.png)
- #222-PG1 · Press right display button 5 — Does only the right side return to DECK?
  ![222-B reference](222-B.png)

## 3b: Four Decks, Tranki pair, 8 min

Conditional: skip without independent confirmation and approval of the original two-knob path;
never substitute two DJ Rig routes. Start each pair with A–D freshly verified empty, stopped,
Pause and Protect on, Tranki selected. TR0: left then right within about 3 s before swiping;
TR1: reset, then space the presses apart. Recheck both decks after each pair. The pictures
show separate loads. PAUSE and LIVE require actual title loss; count refreshes from OSC/v2
logs, never provoke a loss.

- #254-TR0A0 · Press left Browse once — Does djay show Tranki on A?
- #254-TR0A1 · Check that same press — Does DJ Rig show Tranki on A?
- #254-TR0A2 · Check that same press — Does physical DECK show Tranki on A?
  ![254-TR0A reference](254-TR0A.png)
- #254-TR0B0 · Press right Browse once — Does djay show Tranki on B?
- #254-TR0B1 · Check that same press — Does DJ Rig show Tranki on B?
- #254-TR0B2 · Check that same press — Does physical DECK show Tranki on B?
  ![254-TR0B reference](254-TR0B.png)
- #254-TR1A0 · Press left Browse once — Does djay show Tranki on A?
- #254-TR1A1 · Check that same press — Does DJ Rig show Tranki on A?
- #254-TR1A2 · Check that same press — Does physical DECK show Tranki on A?
  ![254-TR1A reference](254-TR1A.png)
- #254-TR1B0 · Press right Browse once — Does djay show Tranki on B?
- #254-TR1B1 · Check that same press — Does DJ Rig show Tranki on B?
- #254-TR1B2 · Check that same press — Does physical DECK show Tranki on B?
  ![254-TR1B reference](254-TR1B.png)
- #254-PAUSE · Conditional: inspect untitled pair, all paused — Was there at most one guarded
  refresh?
  ![254-PAUSE reference](254-PAUSE.png)
- #254-LIVE · Conditional: inspect loss during existing play — Are there zero sender refreshes?
  ![254-LIVE reference](254-LIVE.png)

## 4a: Left Browse to A, 12 min

For protected loads use Pause, Protect active deck, visible target Info and fresh A–D
evidence. Log titles, positions and r9 notes. [Click and redraw](#controls-on-build-163)
before each press. Jump to 4f for a bad receipt.

4a–4d: under the target preview choose page menu → Browse → sliders icon → Source → Library.
Sort by BPM ascending. In djay All Music without search turn Browse from Diwali toward Soma.
N/1/P/D share one Soma press. Reopen Browse on Diwali for occupied 2/0 with Soma loaded.

Stop fully and route only left Browse to DJ Rig. Eject C/D in Four Decks, then switch to Two
Decks: A empty, B Duro paused at zero. For MR click Diwali in djay and redraw on panel Soma.
Look for “source is browse only”, not the previous occupied message.

- #252-AT · Turn left Browse one detent — Does djay highlight Soma?
  ![252-AT reference](252-AT.png)
- #252-AN · Press Browse for empty A — Is there exactly one r9 load note pair?
- #252-A1 · Check that same press — Does A receive the selected Soma recording?
- #252-A1-P · Check that same press — Is A paused on receipt?
- #252-A1-T · Check that same press — Did the receipt arrive within 5 seconds?
- #252-AP · Check that same press — Are all peer decks unchanged?
- #252-AD · Check that same press — Does only the loading panel return to DECK?
  ![252-A-loaded reference](252-A-loaded.png)
- #252-A2 · Press Browse for occupied A — Does the row show a named A occupied refusal?
- #252-A0 · Check that same press — Is the MIDI load log silent?
  ![252-A-occupied reference](252-A-occupied.png)
- #217-MR · Under the left preview: page menu → Browse → sliders icon → Source →
  `My Files · Skrillex-SOMA-24BIT-WEBFLAC-2026-GARLICKNOTS`. Press Browse on Soma —
  Does My Files refuse the load?
- #217-MD · Check that same press — Are all decks unchanged?
  ![217-refusal reference](217-refusal.png)

## 4b: Left Browse to C, 12 min

Keep only the left route. In Four Decks start A–D paused or empty: Tranki / Duro / empty / La
Noche 2. Use the 4a Library setup. After the occupied refusal verify paused Soma on C.
Eject C and D in Four Decks, then switch to Two Decks. Keep C selected on Diwali and verify
both empty before C3.

For PLAY return to Four Decks and restore paused Soma on C. Use approved muted C playback at
zero channel volume. Pause and restore volume afterward.

- #252-CT · Turn left Browse one detent — Does djay highlight Soma?
  ![252-CT reference](252-CT.png)
- #252-CN · Press Browse for empty C — Is there exactly one r9 load note pair?
- #252-C1 · Check that same press — Does C receive the selected Soma recording?
- #252-C1-P · Check that same press — Is C paused on receipt?
- #252-C1-T · Check that same press — Did the receipt arrive within 5 seconds?
- #252-CP · Check that same press — Are all peer decks unchanged?
- #252-CD · Check that same press — Does only the loading panel return to DECK?
  ![252-C-loaded reference](252-C-loaded.png)
- #252-C2 · Press Browse for occupied C — Does the row show a named C occupied refusal?
- #252-C0 · Check that same press — Is the MIDI load log silent?
  ![252-C-occupied reference](252-C-occupied.png)
- #252-C3 · Press Browse for hidden C — Does the hidden refusal name C?
- #252-C3-R · Check that same press — Does Diwali stay highlighted?
- #252-CH · Check that same press — Is the load log silent?
- #252-CX · Check that same press — Are A/B unchanged?
  C3 picture: synthetic snapshot, not a recorded refusal.
  ![252-C-hidden reference](252-C-hidden.png)
- #252-PLAY · Press Browse for playing C — Is the load log silent?
  ![252-PLAY reference](252-PLAY.png)

## 4c: Right Browse to B, 12 min

Stop fully and route only right Browse to DJ Rig. Eject C and D in Four Decks, then switch
to Two Decks: A Tranki paused at zero, B empty. Use the 4a Library setup on the right.

After B2/B0 eject B. Before MOVE and FOCUS verify empty B, click Soma and redraw. For MOVE
change only djay to Diwali, then press. For FOCUS click Search in Playlist without typing,
then press.

- #252-BT · Turn right Browse one detent — Does djay highlight Soma?
  ![252-BT reference](252-BT.png)
- #252-BN · Press Browse for empty B — Is there exactly one r9 load note pair?
- #252-B1 · Check that same press — Does B receive the selected Soma recording?
- #252-B1-P · Check that same press — Is B paused on receipt?
- #252-B1-T · Check that same press — Did the receipt arrive within 5 seconds?
- #252-BP · Check that same press — Are all peer decks unchanged?
- #252-BD · Check that same press — Does only the loading panel return to DECK?
  ![252-B-loaded reference](252-B-loaded.png)
- #252-B2 · Press Browse for occupied B — Does the row show a named B occupied refusal?
- #252-B0 · Check that same press — Is the MIDI load log silent?
  ![252-B-occupied reference](252-B-occupied.png)
- #252-MOVE · Press Browse after selection moved — Is the load log silent?
  ![252-MOVE reference](252-MOVE.png)
- #252-FOCUS · Press Browse without table focus — Is the load log silent?
  ![252-FOCUS reference](252-FOCUS.png)

## 4d: Right Browse to D, 12 min

Keep only the right route. In Four Decks start A–D paused or empty: Tranki / Duro / Thistle /
empty. Start on Diwali. After the occupied refusal verify paused Soma on D. Eject C and D
in Four Decks. Verify both empty, then switch to Two Decks. Keep D selected on Diwali and
recheck the empty evidence before D3.

- #252-DT · Turn right Browse one detent — Does djay highlight Soma?
  ![252-DT reference](252-DT.png)
- #252-DN · Press Browse for empty D — Is there exactly one r9 load note pair?
- #252-D1 · Check that same press — Does D receive the selected Soma recording?
- #252-D1-P · Check that same press — Is D paused on receipt?
- #252-D1-T · Check that same press — Did the receipt arrive within 5 seconds?
- #252-DP · Check that same press — Are all peer decks unchanged?
- #252-DD · Check that same press — Does only the loading panel return to DECK?
  ![252-D-loaded reference](252-D-loaded.png)
- #252-D2 · Press Browse for occupied D — Does the row show a named D occupied refusal?
- #252-D0 · Check that same press — Is the MIDI load log silent?
  ![252-D-occupied reference](252-D-occupied.png)
- #252-D3 · Press Browse for hidden D — Does the hidden refusal name D?
- #252-D3-R · Check that same press — Does Diwali stay highlighted?
- #252-DH · Check that same press — Is the load log silent?
- #252-DX · Check that same press — Are A/B unchanged?
  D3 picture: synthetic snapshot, not a recorded refusal.
  ![252-D-hidden reference](252-D-hidden.png)

## 4e: Four Decks, identity on D, 6 min

Four Decks, right route only: Tranki, Duro, Thistle and verified empty D. Open `270 Identity`
in djay. Under the right preview choose page menu → Browse → sliders icon → Source → Library.
**Do not search Rig Library**: any query makes it browse-only on 0.8.0. Scroll in source
order and match title and duration after redraw. COPY (djay row 2) shares one ID across
paths, so cannot test independent IDs; stop on any send. EDIT is djay row 3, not the 0:48.

- #252-COPY · Scroll without search to 270 Copy (0:32) and press Browse — Is 270 Copy refused?
- #252-COPY-N · Check that same press — Is the load log silent?
  ![252-COPY reference](252-COPY.png)
- #252-EDIT · Press Browse on 270 Edit (0:24) without search — Does D receive the 24 s edit?
- #252-EDIT-P · Check that same press — Is D paused on receipt?
  ![252-EDIT reference](252-EDIT.png)

## 4f: Conditional guards and receipts, 9 min

Skip all ten unless the trigger occurs. For COLD restart occupied with D on Soma; press only
if letters are unknown. STALE requires actual loss of previously fresh evidence; unknown is
not empty. Restore evidence off-air in djay. For a missing or wrong receipt on a verified
empty target, stop and inspect that original event, with no new press or deliberate fault.
Captions illustrate expected refusals, not observed errors.

The picture assumes only D is unknown. Score the actual unknown letters.

- #252-COLD · Conditional: press Browse with unknown decks — Does it name only the unknown
  decks?
- #252-HELP · Conditional: check that same press — Does it give off-air recovery guidance?
- #252-ZERO · Conditional: check that same press — Is the load log silent?
  COLD picture: synthetic snapshot, not a recorded refusal.
  ![252-COLD reference](252-COLD.png)
- #252-STALE · Conditional: press Browse with stale data — Is the load log silent until fresh
  evidence?
  ![252-STALE reference](252-STALE.png)
- #252-missingU · Conditional: inspect missing receipt event — Does the row stay marked load
  unconfirmed?
- #252-missingN · Conditional: check that same press — Is there no second load note pair?
- #252-missingP · Conditional: check that same press — Is there no automatic Play?
  ![252-missing reference](252-missing.png)
- #252-wrongU · Conditional: inspect wrong receipt event — Does the row stay marked load
  unconfirmed?
- #252-wrongN · Conditional: check that same press — Is there no second load note pair?
- #252-wrongP · Conditional: check that same press — Is there no automatic Play?
  ![252-wrong reference](252-wrong.png)

## 4g: Live recommendations and joins, 12 min

For N1 start right PARKING. Play only Tranki on A at zero line volume with output muted. Pause
B Duro, C Thistle and D La Noche 2. Require the fresh matching export with Febreze (feat. 2
Chainz) first and a software check. Press right 8 into NEXT UP, not UP NEXT.

W1 and W2: picture pending live proof. These separate offline examples are not live joins. Use
Four Decks and Waveform when available, C Thistle and D Duro. Skip until independent audio
landmarks, current session/load proofs and software joins are verified. Finish with a full
Stop.

- #220-N1 · Press right 8 into NEXT UP — Is Febreze (feat. 2 Chainz) first?
  ![220-N1 reference](220-N1.png)
- #220-W1 · Play C across its join — Does the left waveform scroll without a blank gap?
  ![220-W1 reference](220-W1.png)
- #220-W2 · Play D across its join — Does the right waveform scroll without a blank gap?
  ![220-W2 reference](220-W2.png)

## 5: Isolated A+B Coach replay, 8 min

Follow [replay setup and restore](../../../rig-replay.md); keep djay paused. Isolate the
publisher from the bundle and confirm Coach. Enter `missing`, then `coach`; never load from
replay. Compare one frame per focus; tempo is a rounded difference. Stop forwarding and
restore the live feed and titles before Browse.

- #253-146-R5BK · Press right 5 into Coach — Does Right B show 9A → 8A (−1)?
- #253-146-R5BT · Read that same frame — Is the rounded difference A +0.0 BPM vs B?
- #253-146-R5BS · Read that same frame — Are all B stems up?
  ![253-B reference](253-B.png)
- #253-146-R5AK · Press left display button 5 into Coach on A — Does Left A show 8A → 9A (+1)?
- #253-146-R5AT · Read that same frame — Is the rounded difference B −0.0 BPM vs A?
- #253-146-R5AS · Read that same frame — Is A VOX empty?
  ![253-A reference](253-A.png)

## 6a: My Files and Favorites, 12 min

Four Decks: Tranki, Duro, Thistle and La Noche 2 paused at zero. Stop fully and route only
left Browse for FR/FD. For FR click Duro in djay and redraw. Stop fully after FD and restore
local Browse. Keep the opposite side on Coach B then Coach A (page menu → Coach).

Under the active preview choose page menu → Browse → sliders icon → Source →
`Favorites · playlists`: Duro left or La Noche 2 right, first scroll position. Under that
preview choose page menu → Browse → sliders icon → Source →
`My Files · Skrillex-SOMA-24BIT-WEBFLAC-2026-GARLICKNOTS` in source order: Cheeni left or
É o Bonde right. After each turn, under that preview choose page menu → Browse → sliders
icon → Source → `Favorites · playlists` before AH or BH. Pictures show only the moving side.

- #217-AF · Photograph right Coach, turn left list one click down — Is Pente Rala selected?
  ![217-A-turn reference](217-A-turn.png)
- #217-AC · Compare to your pre-turn Coach photo — Does the right panel still show Coach B?
- #217-AH · Under the left preview: page menu → Browse → sliders icon → Source →
  `My Files · Skrillex-SOMA-24BIT-WEBFLAC-2026-GARLICKNOTS` — Is Pente Rala selected again?
- #217-AS · Check that same return — Is Noche Without You still first?
  ![217-A-return reference](217-A-return.png)
- #217-FAV-A · Under the left preview: page menu → Browse → sliders icon → Source →
  `Favorites · playlists` — Is Duro selected?
- #217-FAV-A-S · Check that same return — Is Diwali first?
- #217-FR · Press left Browse on Duro — Does Favorites refuse the load?
- #217-FD · Check that same press — Are all four deck states unchanged?
  ![217-FAV-A reference](217-FAV-A.png)
- #217-BF · Photograph left Coach, turn right list one click down — Is La Noche 2 selected?
  ![217-B-turn reference](217-B-turn.png)
- #217-BC · Compare to your pre-turn Coach photo — Does the left panel still show Coach A?
- #217-BH · Under the right preview: page menu → Browse → sliders icon → Source →
  `My Files · Skrillex-SOMA-24BIT-WEBFLAC-2026-GARLICKNOTS` — Is La Noche 2 selected again?
- #217-BS · Check that same return — Is Cheeni still first?
  ![217-B-return reference](217-B-return.png)
- #217-FAV-B · Under the right preview: page menu → Browse → sliders icon → Source →
  `Favorites · playlists` — Is La Noche 2 selected?
- #217-FAV-B-S · Check that same return — Is Diwali first?
  ![217-FAV-B reference](217-FAV-B.png)

## 6b: Search and unsupported sources, 5 min

Under the left preview choose page menu → Browse → sliders icon → Source →
`My Files · Skrillex-SOMA-24BIT-WEBFLAC-2026-GARLICKNOTS`. Sort by Title ascending with no
BPM limits, any key and genre. Select Thistle below Soma and Apply. Type Duro without Return.
Under the left preview choose page menu → Browse → sliders icon → Source →
`Favorites · playlists` in source order and cancel once. Read the unsupported notices without
attempting native search or loading.

- #217-CS · Cancel the search — Is the original source restored?
- #217-CO · Check that same cancel — Are the original options restored?
- #217-CH · Check that same cancel — Is Thistle highlighted again?
  ![217-cancel reference](217-cancel.png)
- #217-U0 · Under the left preview: page menu → Browse → sliders icon → Source → Apple Music —
  Does it direct you to djay instead of DJ Rig?
  ![217-U0 reference](217-U0.png)
- #217-U1 · Under the left preview: page menu → Browse → sliders icon → Source → SoundCloud —
  Does it direct you to djay instead of DJ Rig?
  ![217-U1 reference](217-U1.png)
- #217-U2 · Under the left preview: page menu → Browse → sliders icon → Source → Live search —
  Does it direct you to djay instead of DJ Rig?
  ![217-U2 reference](217-U2.png)

## 6c: Partial and Portable folders, 9 min

Leave Missing parked; for Portable, first mount the test image and add 270 Portable to a
temporary djay playlist so All Music includes it. Under the left preview choose page menu →
Browse → sliders icon → Reload library, then Source → `My Files · Portable`, not the playlist.
Detach only the test image with no track loaded. Reload and wait for unavailable
in the menu before OFF; reattach before RE. Remove the temporary playlist and added collection
entry only, not the file. Restore the detached state.

- #217-MISS · Under the left preview: page menu → Browse → sliders icon → Source →
  `My Files · Partial` — Is 270 Anchor listed?
- #217-MISS-N · Read that same list — Is one file unreadable?
  ![217-MISS reference](217-MISS.png)
- #217-OFF · Under the left preview: page menu → Browse → sliders icon → Source →
  `My Files · Portable` after detach — Is Portable marked unavailable?
- #217-OFF-N · Read that same list — Are there zero rows?
  ![217-OFF reference](217-OFF.png)
- #217-RE · Reload Portable after reattaching — Does 270 Portable return at 0:35?
  ![217-RE reference](217-RE.png)

## 7: Every Stop and final restore, 4 min

Repeat this pair after every Stop, including partial runs. Log a new line for each event: Stop
number, preceding group, UTC, END yes/no, NI yes/no and evidence link. Stop on failed handoff.
At the final Stop restore the saved show, settings, routes, receiver and NI ownership.

- #251-END · Stop S8 once — Do both bridge endpoints disappear?
- #251-NI · Check that same Stop — Does NIHardwareAgent return?

## Mac-side rows still open

- 254 R7M/R8M/AM/DM: record DJ Rig titles at the same events as R7S/R8S/AS/DS. Build 161
  passed, not the release. Check CLR-C/CLR-B and B fader F during the same outage if approved.
- 254 S0/T0: build 157 only. Physical timing was unreliable and the playback guard changed.
  Leave these open for a separate approved hidden-playback exit, not the paused recheck.
- 251 launches 1I/D/M/H/F and 2I/D/M/H/F, plus 254 CLR/F, passed on 157 only. Log IDs,
  attachment, r9, first input and B fader response at release Starts. Keep djay alive for
  the relaunch comparison. WARN/RETRY were not applicable then. On absence record the warning,
  block loads and retry only after a safe full Stop and approval.

## Building the expected pictures

From the repo root with `pngquant`, build S8Preview once. The script uses the same S8Views
without starting the bridge or reading djay. `--rig-page-fixture` alone emits no record.

```sh
swift build --package-path macos --product S8Preview
cards=docs/s8/captures/batch-270/cards
bash "$cards/render.sh" "$TMPDIR/cards" "$cards"/snapshots/*.json
```

Set `S8_BIN` to a scratch build’s `debug` folder if needed. Each input yields a same-stem
`.s8fr` and `.png`. As in [panel views](../../../panel-views.md), the script decodes the
record’s RGB565 [literal frame](../../../screen-transport.md) before lossy PNG compression.
Keep exact records outside Git. Neither file is an S8 readback.

[57 snapshots](snapshots/): 53 setups plus BR0/BR1 and PAUSE/LIVE. Hidden C/D start empty;
COLD assumes only D unknown. Copy [records.sha256](records.sha256) to the output folder
and run `shasum -a 256 -c records.sha256` there on the same Mac. The [220 references][proofs]
lack S8FR: N1 compares live export; W1/W2 are offline frames, not proof of smooth joins.

[proofs]: https://github.com/gootecks/S8-DJAY-BRIDGE/commit/39e5f0b

## Excluded

- 254 G0/G1 and S1/T1, 108 EXT, 219, 221, 187 and 71 remain outside this pass.
- 217 Q/M require a separate grant. 223 has no S8 rows. No venue or extra controller work.
