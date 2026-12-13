---
summary: "What binds a djay row to a recording, which deck loads remain unproven, and where to block Browse before MIDI."
type: validation
issues: [160]
---

# Exact recording load: validation

**Keep independent browsing read-only.** On djay Pro 6.0.2 for Mac, one
pre-existing My Collection row resolved to one exact local file. No load
command ran. This does not prove that a particular recording will load on
a particular deck or that a Browse press can safely request it.

## Sources and destinations

A–D correspond to djay Decks 1–4. A named menu item identifies a
destination, not the recording. Every cell without proven dispatch is
browse-only; a hidden or unknown deck is always blocked.

| Library surface                 | Identity needed before load                                                     | A visible | B visible                                    | C visible | D visible | Any hidden deck |
| ------------------------------- | ------------------------------------------------------------------------------- | --------- | -------------------------------------------- | --------- | --------- | --------------- |
| My Collection                   | Collection item and revision bound to its exact file or provider item           | Unproven  | Local row-to-file proved once; load unproven | Unproven  | Unproven  | Block           |
| Crates or playlists             | Exact collection item plus playlist occurrence and revision                     | Unproven  | Unproven                                     | Unproven  | Unproven  | Block           |
| My Files, including short clips | Canonical file URL and content revision; shared titles are not unique           | Unproven  | Fixture picker did not commit                | Unproven  | Unproven  | Block           |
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
- **Duplicate-title experiment stopped before load:** A fixture set
  contained two silent same-title edits of different durations, a
  three-second clip and a decoy. The My Files folder picker showed the
  exact fixture directory in its input and breadcrumb. Neither the
  suggestion's accessibility Open action nor the validated Return
  advanced the picker. No folder was added and no fixture row was exposed.
- **Target and settings:** B had blank title/artist, zero duration and no
  reliable accessibility transport value. This did not prove B safe to
  load. The baseline Song Loading settings were **Pause** and **Protect
  active deck** off. No load was attempted or retried.
- **Restoration:** The selected row and collection selection, A and B
  accessibility fingerprints, Two Decks layout, settings and main-table
  focus matched the original state. The Finder reveal window was closed;
  the original Finder windows, order and selection matched. The original
  foreground app and focused window were restored. No playback, controller
  traffic, mapping, audio or OSC changes were made.

A reveal does not lock a row in place: Finder changes focus, and search or
selection can still change while away. No duplicate-title selection,
provider identity, short-clip load, named deck load, or exact loaded-file
acknowledgment was observed. The local source result does not extend to
other rows, playlists or library providers.

## Offline proof check

The [evidence classifier][proof] reads one JSON request from standard
input. `current` and `confirmed` are the immediate and confirm-time
snapshots, respectively. They bind the local recording (canonical URL and
file-content digests), scope, result revision, selected occurrence, app
process, window, focus epoch, layout and numbered deck. Missing or changed
witnesses fail closed. Playing, occupied and unknown targets are not empty.
The tool cannot vouch for a witness or send a load.

An optional `outcome` records what happened after an attempt: the actual
deck, independent recording evidence, pause and an unchanged A.
Its elapsed time must precede the deadline, even for an exact match.
A timeout, a failure or an unclear result cannot authorize a retry.
The tool never falls back to another deck.

The actual preflight had a bound file but no confirmed action. It had no
result revision or continuous focus witness. The tool refused: B was not
proven empty, and Protect was off. [Focused checks][tests] cover changes
to the row, results, focus, deck and file. They also cover failed, late
or mismatched load results.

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
3. A future native mode must reserve Browse turns and both press edges,
   including shifted layers, **before** `translator.handle` in
   [the S8 bridge][bridge]. Filtering the app event after translation is
   too late: the report's MIDI is already queued. Keep one owner for the
   whole press and do not replay a native event through the legacy path on
   refusal, timeout or lost host. Regression tests must show no legacy
   Browse MIDI in native mode and unchanged conventional messages.

The [default catalog][catalog] maps Browse to library/section selection,
per-deck load and a shifted library toggle. The [Evan catalog][evan] binds
one unshifted Browse press to **both** load and library toggle, with a
shifted library-back action for A/B. Consuming only the load binding would
still let the same physical press alter the library context. This probe
adds no new mode and leaves the conventional mappings unchanged.

[sidebar]: djay-sidebar-access.md#row-selection
[proof]: ../../examples/s8-exact-load-proof.swift
[tests]: ../../tests/s8_exact_load_proof.py
[bridge]: ../../src/s8/bridge.rs
[catalog]: ../../src/s8/catalog.rs
[evan]: ../../src/s8/catalog/evan.rs
