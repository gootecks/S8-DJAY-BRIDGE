---
summary: "What binds a djay row to a recording, which deck loads remain unproven, and where to block Browse before MIDI."
type: validation
issues: [160]
---

# Exact recording load: validation

**Keep independent browsing read-only.** On djay Pro 6.0.2 for Mac, one
pre-existing My Collection row and two same-title My Files rows resolved
to their exact local files. No load command ran. This does not prove that
a particular recording will load on a particular deck or that a Browse
press can safely request it.

## Sources and destinations

A–D correspond to djay Decks 1–4. A named menu item identifies a
destination, not the recording. **All cells remain browse-only in DJ
Rig.** Only local My Collection and My Files rows with complete evidence
can qualify for the offline preflight, and only for visible B in Two
Decks. That result is not a dispatch approval.

| Library surface                 | Identity needed before load                                                     | A visible | B visible                                    | C visible | D visible | Any hidden deck |
| ------------------------------- | ------------------------------------------------------------------------------- | --------- | -------------------------------------------- | --------- | --------- | --------------- |
| My Collection                   | Collection item and revision bound to its exact file or provider item           | Unproven  | Local row-to-file proved once; load unproven | Unproven  | Unproven  | Block           |
| Crates or playlists             | Exact collection item plus playlist occurrence and revision                     | Unproven  | Unproven                                     | Unproven  | Unproven  | Block           |
| My Files, including short clips | Canonical file URL and content revision; shared titles are not unique           | Unproven  | Two same-title edits resolved; load unproven | Unproven  | Unproven  | Block           |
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

## Local evidence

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

## Offline proof check

The [evidence classifier][proof] reads one JSON request from standard input.
`current` is the immediate preflight snapshot.
`confirmed` is the snapshot taken at confirmation.
Each snapshot requires:

- A `selection.source` of `myCollection` or `myFiles`
- Positive `sourceAvailable` and `readableFile` witnesses
- Canonical URL and file-content digests for the local recording
- Scope, result revision, and selected occurrence
- App process, window, and focus epoch
- Layout and numbered deck

A readable cached file alone does not prove the source is still available.
The check refuses missing or changed evidence. It does not treat playing,
occupied or unknown decks as empty. It cannot verify a witness or send a load.

An optional `outcome` records what happened after an attempt: the actual
deck, independent recording evidence, pause and an unchanged A.
Its elapsed time must precede the deadline, even for an exact match.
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

Outcome cases cover the wrong track or deck, a change on A, and a deck
that did not pause. They also cover reaching the deadline, a timeout
and losing the observer. None of these tests observes a real load,
network failure or hardware event.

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
unshifted actions. In DJ Rig a native Browse press can dismiss a browser
layer or return to Deck; it does not dispatch a load.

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

## Before enabling hardware dispatch

1. A confirmation must bind an immutable displayed revision, exact source
   recording and occurrence, and an explicit target. Re-resolve them
   immediately before any action. Verify the app/window, uninterrupted
   context, positively empty visible B, Pause, and Protect. Do not use an
   absent transport value as evidence of an empty or stopped deck.
2. Only a verified, deck-addressed UI route may send one load. Arm a
   bounded observation first. Independently check actual loaded identity,
   paused state and an unchanged A; do not reuse the selected row as the
   acknowledgment. Surface a refusal, a failure or an uncertain outcome
   on the display. Never retry or auto-play.
3. Preserve the existing interception before conventional translation.
   Keep one owner for the whole press; do not replay a native event
   through the legacy path on refusal, timeout or host loss. Leave
   conventional MIDI unchanged.

[sidebar]: djay-sidebar-access.md#row-selection
[proof]: ../../examples/s8-exact-load-proof.swift
[tests]: ../../tests/s8_exact_load_proof.py
[bridge]: ../../src/s8/bridge.rs
[translator]: ../../src/s8/translator/mod.rs
[routing]: ../../src/s8/translator/rig.rs
[routing-tests]: ../../src/s8/translator/rig_tests.rs
[catalog]: ../../src/s8/catalog.rs
[evan]: ../../src/s8/catalog/evan.rs
