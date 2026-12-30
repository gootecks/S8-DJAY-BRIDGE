---
summary: "Protected local Browse setup, refusal and recovery, plus historical experiments binding djay rows to exact recordings."
type: validation
issues: [160, 300]
---

# Exact recording load: validation

For the current MIDI path see [Protected local loading](#protected-local-loading).
The following drag evidence is historical. In a debug build on Mac, one scripted
right Browse press loaded a local file on empty, visible Deck B. On djay Pro
6.0.2 the deck returned the exact file through its Info artwork. This proves
one attended route, not physical Browse or loading from djay library rows.

<?toc?>

- [Sources and destinations](#sources-and-destinations)
- [Local row evidence without a load](#local-row-evidence-without-a-load)
- [One local file drop on visible B](#one-local-file-drop-on-visible-b)
- [Timed Browse on the Mac](#timed-browse-on-the-mac)
- [Protected local loading](#protected-local-loading)
  - [Browse load refusals](#browse-load-refusals)
  - [Stage an announcement](#stage-an-announcement)
- [Offline proof check](#offline-proof-check)
- [Existing native Browse routing](#existing-native-browse-routing)
- [Attended hardware verification](#attended-hardware-verification)

<?/toc?>

## Sources and destinations

A–D correspond to djay Decks 1–4. A named menu item identifies a
destination, not the recording. The table is the original offline
preflight matrix, not the DJ Rig dispatch policy. See
[Protected local loading](#protected-local-loading) for current behavior.

| Library surface                 | Identity needed before load                                                     | A visible | B visible                                    | C visible | D visible | Any hidden deck |
| ------------------------------- | ------------------------------------------------------------------------------- | --------- | -------------------------------------------- | --------- | --------- | --------------- |
| My Collection                   | Collection item and revision bound to its exact file or provider item           | Unproven  | Local row-to-file proved once; load unproven | Unproven  | Unproven  | Block           |
| Crates or playlists             | Exact collection item plus playlist occurrence and revision                     | Unproven  | Unproven                                     | Unproven  | Unproven  | Block           |
| My Files, including short clips | Canonical file URL and content revision; shared titles are not unique           | Unproven  | Two same-title edits resolved; load unproven | Unproven  | Unproven  | Block           |
| Direct local file (test only)   | One file URL from the drag and the digest of its bytes                          | Unproven  | One timed Browse and artwork match           | Unproven  | Unproven  | Block           |
| Local Music                     | Persistent Music item ID and exact readable on-disk asset                       | Unproven  | Unproven                                     | Unproven  | Unproven  | Block           |
| Apple Music                     | Exact provider item and namespace; catalog and personal library IDs differ      | Unproven  | Unproven                                     | Unproven  | Unproven  | Block           |
| SoundCloud                      | Exact provider track ID and access to that recording                            | Unproven  | Unproven                                     | Unproven  | Unproven  | Block           |
| Queue                           | Queue occurrence and revision plus the underlying source identity               | Unproven  | Unproven                                     | Unproven  | Unproven  | Block           |
| Match                           | Reference recording, scope and revision plus the underlying result identity     | Unproven  | Unproven                                     | Unproven  | Unproven  | Block           |
| Live search                     | Query, source, scope, settled result revision and underlying recording identity | Unproven  | Unproven                                     | Unproven  | Unproven  | Block           |

In the first probe, a selected My Collection row offered **Load on Deck
1/2** in Two Decks and **Load on Deck 1/2/3/4** in Four Decks. None of those
items exposed a recording ID. The [sidebar selection experiments][sidebar]
show why a highlighted sidebar row cannot stand in for main-table context.

## Local row evidence without a load

- **Row to file:** The main table had exactly one selected, visible row. A
  hit test led back to that row. Its context menu had exactly one enabled
  **Show in Finder** item. The row and its selection were rechecked before
  the reveal. Finder selected one readable regular file by file URL.
- **Independent source check:** One item in a read-only test library
  snapshot resolved through its own file URI to that same canonical path.
  File device, inode, size and modification time matched; the file was
  read for its content digest. The normalized row title and artist also
  matched. It was a unique title in this test. Title and artist were
  corroboration, not the file locator.
- **Same title, different files:** The native folder dialog exposed a
  disposable folder in My Files without importing it into My Collection.
  Its expanded result list showed two silent edits with the same title and
  artist, one 23 seconds and the other 37 seconds, plus a three-second
  clip and a decoy. A fingerprint covered the complete ordered result
  list. Each selected edit's **Show in Finder** returned a single readable
  file. Each URL matched the independently known canonical fixture URL,
  and each file's stat and content digest matched its own fixture revision.
  The two locators and digests differed. Duration helped select the row; it
  was not the file witness.
- **Refusal checks:** The read-only row check refused a stale result
  fingerprint, a different selected occurrence and the focus change to
  Finder. The stale fingerprint was supplied to the checker; the result
  list itself was not edited. The offline tests cover a changed target;
  no target-switch or load action was sent to djay.
- **Target and settings:** With Two Decks visible, Deck 2's **Eject** was
  disabled and loaded Deck 1's was enabled. B also showed a blank deck
  with its visible Play/Pause control disabled. This supports an empty B
  in that snapshot, independently of the missing transport value.
  Song Loading was **Pause** with **Protect active deck** off. There was
  no explicit, uninterrupted confirmation. No load was attempted.
- **Restoration:** The temporary browser shortcut was removed and the
  folder dialog's original location restored. The selected row and
  collection selection, A/B fingerprints, Two Decks layout, settings pane
  and main-table focus matched. The reveal windows were closed; the
  original Finder windows, order and selection matched. The original
  foreground app and focused window were restored. No playback, controller
  traffic, mapping, audio or OSC changes were made.

A reveal does not lock a row in place: Finder changes focus, and search or
selection can still change while away. The result fingerprints identify
these snapshots; they do not prove uninterrupted focus or detect every
change followed by a return to the same result. No provider identity,
short-clip load, named deck load or exact loaded-file acknowledgment was
observed. The local results do not extend to other rows, playlists or
library providers.

## One local file drop on visible B

Opening the My Files row menu moved focus away from the table. The
[menu check][menu-check] stopped before pressing Load. A separate Mac
trial bypassed the menu and the selected library row altogether.

1. **Source:** A temporary panel that did not take focus offered only
   `AX160_edit_a.m4a`, the silent 23-second edit, not the 37-second edit.
   The drag pasteboard held one file URL. Its path, device, inode and
   SHA-256 matched the fixture through the final check before release:

   `180ae065f8e0624be84de593f92f3122cdbca553080244767564feae87cd62c1`

2. **Receiver:** Empty B had a blank title, zero duration and disabled
   Play and Eject. Pause and Protect were on. Hovering over the visible
   Deck 2 waveform drew a blue border and **Deck 2** label. The first
   drag returned to the source. Its completion callback timed out, but
   the button was up, the label gone, B empty and neither edit open.
3. **Release:** The second drag matched the entire labeled waveform
   from the cancelled hover. A fresh hit test found the same Deck 2
   waveform. The window and table kept focus. No focus, selection or
   menu change was reported. One release returned the copy operation.
4. **Result:** At 1.625 seconds, within the five-second limit, B showed
   `AX160_DUP`, duration `00:23`, remaining `-00:23`, with Play available
   and Eject enabled. The app held the intended file and not the other
   edit. Two early handles for the same inode had settled to one.
   A, C and D kept their titles, times and paused states. The three
   original open MP3 file identities matched before and after.
5. **Restoration:** B stayed paused. Two Decks, Pause, Protect off, the
   Advanced settings pane, pointer and prior foreground app were restored.
   No retry, playback command, S8 traffic, mapping change or MIDI dispatch.

![Deck 2 label and blue border before release](exact-load/receiver.png)

![Paused test edit on B with 23 seconds remaining](exact-load/loaded.png)

**Why this is not an exact acknowledgment:** The open file belongs to
the process. None of the 165 Deck 2 controls checked exposed a file,
path, URL, document or identifier attribute. The title and duration
distinguish these two edits but cannot identify arbitrary files.
The classifier rejects process-only evidence.

## Timed Browse on the Mac

The [historical debug rehearsal](https://github.com/gootecks/S8-DJAY-BRIDGE/pull/213)
used DJ Rig's Browse page and native event handler in a separate Mac window.
A file name and target below the page distinguished the two same-title edits.
At that revision the ordinary page still said “Browse only”. No S8 or MIDI
connection was involved.

![The second duplicate selected for Deck B](exact-load/browse-b.png)

The first run sent the 23-second edit once. It timed out waiting for pause.
The on-screen Play button reported disabled even with a loaded, paused deck.
The diagnostic reported uncertainty and did not retry. A separate drag of
the Deck 2 artwork identified edit A before eject. All decks returned to
baseline.

The pause check now requires the deck menu to offer Play and Eject,
plus an observed pause on the next load generation in the live feed.

A fresh trial selected the 37-second edit, `AX160_edit_b.m4a`. The library
selection in djay stayed on Duro. No load occurred with Protect off or with
a turn alone. With Pause and Protect on, one right press produced one copy.

| Observation                 | Time     |
| --------------------------- | -------- |
| Press to release            | 1,861 ms |
| Release to observed pause   | 1,001 ms |
| Release to verified artwork | 2,168 ms |
| Press to verified artwork   | 4,029 ms |

The five-second deadline starts at release. The independent feed showed
B paused at zero but could not identify the file.

Info was set to Deck 2, not Selected or Active Deck.
A fresh drag from its artwork delivered one
file URL to a window that rejected the drop without taking focus. The URL,
device, inode and SHA-256 matched the displayed file and the drop payload.
The classifier returned `verified`. Neither title nor duration was proof.

![Info on Deck 2 after the load](exact-load/receipt-b.png)

The loaded track was ejected only after verification. B ended empty. A/C/D
kept their load identities, positions and paused states. Finder, the selected
row, sidebar, window position, foreground app and preferences were restored.
This single success does not establish a latency bound or cover all artwork,
display scales, equal-duration edits, other destinations or online sources.

The debug command is retired. These pictures and timings are from #213, not
a new measurement on the S8.

## Protected local loading

In live DJ Rig, use **Kontrol S8 Bridge r9** (Default), not Evan r5. While the S8 is
stopped and unlocked, choose one side in **Assignments → Browse knobs** for the next
**Start S8**. By default both knobs route to djay; the unassigned knob still loads
djay's selection directly, without DJ Rig's checks. To switch sides, Stop, complete
the [safe S8 handoff](user-guide.md#safe-s8-handoff), then change the route and restart.

1. Allow DJ Rig to control djay. On macOS 27.3 or later, open **Privacy & Security →
   System & App Protection Override → DJ Rig → Choose Apps**. Add **djay** and
   choose **At Any Time**. On older versions, use **Accessibility**.
   Loading needs neither screen capture nor permission to post mouse events.
2. In off-air setup, set **Song Loading** to **Pause** and enable **Protect active
   deck** in djay. DJ Rig does not read or change those preferences. Close Settings.
   Use an empty A/B in Two or Four Decks, or C/D in Four Decks. Pin the target
   on the routed side, or verify that its physical selector is reporting the right deck.
   No Info pane is needed.
3. Keep djay frontmost with the normal, unexpanded main library table focused and
   its title, artist and duration columns visible. Click a track there. On the
   corresponding S8 side, display button 6 opens **BROWSE** by default. Use
   independent **BROWSE → Library** with those same local tracks, not a linked or
   expanded DJ Rig list. Turn to the recording and check that both highlights match.
   Fast turns can leave djay behind; align the row in djay before pressing.
   Search, History, ordinary playlists and online sources are browse-only.
4. Press the routed Browse knob once. The row must be uniquely matched by title,
   artist and duration in both lists and independently tied to a verified local
   file revision. Focus, selection and target must still match. DJ Rig requires
   fresh load evidence for all four decks. A hidden C/D never redirects to A/B.
5. Only the named deck may receive a new load. DJ Rig checks its matching title,
   exact recording ID and observed pause within five seconds. Other decks must keep
   their loads and playback states. Only a confirmed load returns that panel to **DECK**.

The [0.9.1 (184) attended check](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/323)
covered protected loads on A–D and all 19 rows in that batch. The 0.9.2 refusal frames
were checked on Mac; [physical readability and recovery](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/328)
are still pending. Neither check qualifies the rig for a set.

A refusal keeps the highlight and sends no load note. **Load unconfirmed** is different:
the note may already have loaded a track. Check djay before pressing again. DJ Rig
never retries or sends Play.

Use the [Browse recovery diagram](browse-recovery-dark.html) and follow the on-screen
reason and recovery line **off-air**:

- **Live data missing:** restore the [djay feed](app.md#connect-live-deck-data).
  One deck can go stale while the others stay fresh. Wait for fresh evidence on A–D.
  When timing resumes, the deck can still be **state unknown**.
- **Unknown since restart** or **state unknown:** fresh timing or inferred stationary
  transport does not prove any deck empty. Show Four Decks and check the named decks.
  Load and eject a test track only on each confirmed empty deck. For occupied decks,
  preserve the tracks and use the [off-air title recovery](app.md#connect-live-deck-data)
  first, with all decks stopped. Never replace or reload a playing track.
- **Play state unknown:** a loaded peer has no observed or inferred transport. Off-air,
  show Four Decks, verify the deck is stopped and then eject and reload it. Stable
  inferred play or pause is allowed for a peer; changes during the load block confirmation.

For stale or unknown refusals, the panel and Mac mirror can update as deck evidence
changes. **Previous load refused. No load was sent.** records the last press, not
permission to load. Confirm the target is still empty and both highlights still
match before a new press. Every press checks again.

See [the hidden C/D study](hidden-cd-capability.md).

### Browse load refusals

DJ Rig names the target deck. If another deck blocks the load, it names that deck too.

| Refusal                      | Fix                                          |
| ---------------------------- | -------------------------------------------- |
| List or deck changed         | Turn Browse to reselect the track.           |
| No track selected            | Turn Browse to choose a track.               |
| Browse-only list             | Switch to **BROWSE → Library**.              |
| Library out of date          | Choose **Reload library**.                   |
| Can't verify this file       | Choose a different local track.              |
| Library expanded in djay     | Press Enter or click **Collapse Library**.   |
| Expanded DJ Rig Browse panel | Close the expanded DJ Rig panel.             |
| Deck isn't visible           | Show **Four Decks** in djay.                 |
| Deck isn't set for the panel | Pin a confirmed empty deck on that side.     |
| Deck isn't confirmed empty   | Check the deck in djay before retrying.      |
| Deck is playing              | Pin a confirmed empty deck.                  |
| Deck already has a track     | Eject only if stopped and off-air, or repin. |
| Wrong djay row selected      | Click the track named in the message.        |
| Multiple djay rows match     | Choose a different local track.              |
| Main library lost focus      | Click the track in djay's main list.         |
| Allow DJ Rig to control djay | Grant control in **Privacy & Security**.     |
| Browse load unavailable      | Start S8 with r9 and DJ Rig Browse.          |
| Live data missing            | Restore the feed and wait for evidence.      |
| Decks unknown since restart  | Check named decks in Four Decks, off-air.    |
| Other deck blocked the load  | Follow the named deck's off-air recovery.    |
| Another load is in progress  | Wait for it to finish.                       |
| Check timed out before send  | Recheck the target and both highlights.      |
| Load unconfirmed             | Check the named deck before pressing again.  |

### Stage an announcement

1. Make a playlist in djay's collection with the local announcement files.
   In DJ Rig's independent **BROWSE → Browser options**, select that playlist
   as the **Source**, then choose **Use as announcement crate**. The choice is
   per panel and resets when DJ Rig quits.
2. Choose empty C on the left or D on the right, with that knob routed to DJ Rig.
   Follow the Four Decks, **Pause** and **Protect active deck** setup above.
   Match the clip in djay's focused main table and press the knob once. The clip
   must be a verified local recording.
3. Cue or play manually. Return to A/B to watch the secondary deck in the
   **Partner** footer on **DECK** or **BROWSE**. If duration is known, the
   footer can show remaining time without a beat grid.

When only the staged clip plays, Next Up keeps its A/B reference as long as
the same song is still loaded and its deck data is fresh. It does not use
the announcement for recommendations.

A clip returning to zero after playback is not an empty deck. Verify the deck
state in djay; eject the clip before staging another on the same deck.

## Offline proof check

This historical check covers the drag experiment, not the current MIDI path.
The [evidence classifier][proof] reads one JSON request from standard input.
`current` is the immediate preflight snapshot.
`confirmed` is the snapshot taken at confirmation.
Each snapshot requires:

- A `selection.source` of `myCollection`, `myFiles` or `localFile`
- Positive `sourceAvailable` and `readableFile` witnesses
- Canonical URL and file-content digests for the local recording
- Scope, result revision, and selected occurrence
- App process, window, and focus epoch
- Two Decks, empty visible B, Pause and Protect
- Unchanged `deckAState`, `deckCState` and `deckDState` fingerprints

`handoff` must match the selection and uninterrupted focus at release.
Read `payload` from the actual drag, not the intended source. Check the
visible B receiver beyond a point hit. Arm an observer with a unique ID
and a positive deadline before dispatch.

A readable cached file alone does not prove the source is still available.
The check refuses missing or changed evidence. It does not treat playing,
occupied or unknown decks as empty. It cannot verify a witness or send a load.

An optional `outcome` records what happened after an attempt: the actual
deck, pause and unchanged A/C/D. Its `artwork` receipt must name that
deck, match both digests and show a fresh drag sequence and pasteboard
generation, one item, rejected drop and uninterrupted focus.
The same observer must report one dispatch and an elapsed time
strictly below its original deadline. Missing confirmation after an
attempt is uncertainty, not a refusal before dispatch.
A timeout (`timedOut`), observation-service loss (`serviceLost`), reported
failure (`failed`) or unclear result cannot authorize a retry. The tool
never falls back to another deck.

The first preflight bound a file but lacked a result revision, a continuous
focus witness and evidence that B was empty. The follow-up bound the
fixture file and result snapshot and observed an empty B. The classifier
still refused: there was no confirmation or continuous focus witness, and
Protect was off.

Run the [focused checks][tests] from the repo root. The tests build the
Swift classifier and feed it test data. You do not need djay or a controller.

```sh
uv run --no-project python tests/s8_exact_load_proof.py
```

The tests try each source on decks A–D in both layouts, including hidden
C/D in Two Decks. The check rejects unsupported sources even if they
claim valid local file digests. It tests rows with the same label but
different file paths or bytes. It also tests changes to the selected
occurrence, revision or focus, including a switch away and back.

Deck cases include a change of target, a deck that becomes hidden, and
playing, occupied or unknown targets. The tests also cover files that
cannot be read and sources that drop out.

Outcome cases cover a wrong track or deck, changes on A/C/D, a deck
that did not pause and a file known only to the process. They also
cover repeated dispatch, a changed deadline, a timeout and losing the
observer. These tests use no live app, network or hardware.

## Existing native Browse routing

[The bridge][bridge] selects the route when it constructs the
translator. `--app-events` alone leaves conventional MIDI unchanged.
`--s8-rig-controls` opts in; Browse then goes to the app on both sides
unless `--s8-rig-browse left`, `right` or `none` specifies otherwise.
The bridge keeps that route for the whole run.

Each event enters `translator.handle`. The [translator][translator]
checks app ownership before handling an encoder turn or looking up a
button press or release. For app-owned Browse, turns, presses and
releases never queue conventional MIDI, regardless of Shift or layout.
[Native routing][routing] drops resting or zero turns, a resting held
press and its release, and repeated edges. If a write to stdout fails,
the bridge stops rather than rerouting or replaying the Browse event.

The [default catalog][catalog] maps Browse to library/section selection,
per-deck load and a shifted library toggle. The [Evan catalog][evan]
binds one unshifted Browse MIDI note to **both** load and library toggle,
with shifted library Back on A/B. Intercepting the physical press, rather
than filtering a load action or a later stdout event, prevents **both**
unshifted actions.

A submitted picture is not proof that the S8 showed it. Refused protected
loads keep the independent list open and show the reason. Linked browsing
retains its navigation action and cannot dispatch a load.

```sh
cargo test --bin s4mk3-hid-midi-bridge s8::translator::rig_tests::
cargo test --bin s4mk3-hid-midi-bridge rig_browse_
```

The [translator tests][routing-tests] compare both layouts across all
four routes and the two Shift states: an owned turn and complete press
emit only `S8_RIG` events, while an unowned side emits the same CC and
note-on/off bytes as conventional mode. They also cover default-off
behavior, Shift changes while held, duplicate/resting edges, unrelated
MIDI and A/B → C/D deck events. `rig_browse_` selects the two CLI
opt-in/argument tests. These tests do not exercise physical hardware
or a broken stdout pipe.

## Attended hardware verification

Use these checks for an approved, off-air batch. Stop on unexpected MIDI, a wrong
load, playback or lost control. After every Stop verify the bridge and both MIDI
endpoints are gone, wait for NIHardwareAgent, then reopen Controller Editor to
restore lights and confirm the template on both sides. Both Stops in #323 needed
Editor; that was accepted as normal assisted recovery, not automatic restoration.

1. Check the standard r9 mapping. After a verified press, DJ Rig writes one
   `S8LD` record between screen frames. The next byte is the target deck (1–4).
   The last seven bytes are the authorization time in Unix milliseconds,
   little-endian. The bridge rejects a future time or a delay over 150 ms.
2. Check that only a press owned by DJ Rig permits the matching side's command.
   It uses the catalog's unshifted Browse note (12) on that deck's channel.
   Verify one note-on and release, not another press or a shifted action.
3. On each visible empty target, check the landed file and pause in djay.
   Repeat with a changed selection, an occupied target and hidden C/D. Withhold
   confirmation and check that the panel warns without sending another note.

[menu-check]: https://github.com/gootecks/S8-DJAY-BRIDGE/issues/160#issuecomment-7727008953
[sidebar]: djay-sidebar-access.md#row-selection
[proof]: ../../examples/s8-exact-load-proof.swift
[tests]: ../../tests/s8_exact_load_proof.py
[bridge]: ../../src/s8/bridge.rs
[translator]: ../../src/s8/translator/mod.rs
[routing]: ../../src/s8/translator/rig.rs
[routing-tests]: ../../src/s8/translator/rig_tests.rs
[catalog]: ../../src/s8/catalog.rs
[evan]: ../../src/s8/catalog/evan.rs
