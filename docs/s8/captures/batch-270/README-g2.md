---
summary: DJ Rig show promotions and restore with paused Tranki and Duro on the Mac.
type: capture
issues: [270, 222]
---

# Group 2: Evening on the left, then the right

**The live panel mirror works without Start S8.** Both panels rendered in
`~/Applications/DJ Rig.app` build 161 (`d91a97c`) with the bundled djaykit receiver.
These are Mac window captures, not panel readback. No S8 output or playback.
All times are UTC on 2026-12-16. All eight rows: **physical: open**.

## Issue 222: Two Decks

In djay Pro 6.0.2 (PID 55601), A held Tranki at 0:00 of 3:18.20 and B held Duro at
0:00 of 3:04.00. Both were paused. C and D were empty and the feed called them unknown.
The 09:41:56 baseline is `g2-base-rig.png` and `g2-base-djay.png`. Both DECK pages were
unpinned and unlocked. Panel buttons went to DJ Rig and both Browse knobs to djay.

In Setup → Shows, I imported only the [PR 267 example][example], Evening. Staging left
`Show` unchanged on disk. I promoted once for L, BG, FT and R, then moved both `warm`
and `detail` to the right in Workspace modules (`g2-switch-stage.png`) and promoted again.

| Rows | UTC         | Result      | Evidence                                |
| ---- | ----------- | ----------- | --------------------------------------- |
| L    | 09:43:07    | tier 2 PASS | `g2-left-rig.png`, `g2-left-djay.png`   |
| BG   | 09:43:07    | tier 2 PASS | Same pair as L                          |
| FT   | 09:43:07    | tier 2 PASS | Same pair as L                          |
| R    | 09:43:07    | tier 2 PASS | Same pair as L and baseline             |
| SW   | 09:44:08–09 | tier 2 PASS | `g2-right-rig.png`, `g2-right-djay.png` |

The left DECK selection turned amber on purple. Deck A status and time left replaced
S8 Partner C. The right mirror matched baseline. After the switch, only B had the new
colors and status. Each unchanged mirror visually matched its baseline. No waveform proof
was present.

## Issue 222: Four Decks and restore

I disabled both modules (`g2-disabled-stage.png`) and promoted at 09:45:16. While the
restore dialog was open, djay exited at 09:46:15.326. RunningBoard logged termination
`(2, 9, 9)` in `g2-exit.log.gz` (local time, UTC−08:00). The [sender log][sender]
records SIGKILL from `19.7.0[18223]`. Its trigger is unknown. I did not quit
djay or replace its library or settings. The 09:46:28 restore of revision 000018 wrote
`Show`, but the feed went stale. That attempt does not count for the panel comparison.

I reopened djay muted (PID 85712), reloaded the same paused A and B at zero and kept C
and D empty. The feed now reported both partners unloaded and both pauses directly.
I took a fresh baseline at 09:47:41 (`g2-rebase-rig.png`, `g2-rebase-djay.png`), restored
Evening with all switches off, then previewed the original `Show` (`g2-restore-stage.png`).
One Restore → Confirm on revision 000018 supplied all three observations.

| Rows  | UTC      | Result      | Evidence                                    |
| ----- | -------- | ----------- | ------------------------------------------- |
| OLDL  | 09:48:41 | tier 2 PASS | `g2-restore-rig.png`, `g2-restore-djay.png` |
| OLDR  | 09:48:41 | tier 2 PASS | Same pair as OLDL                           |
| ROUTE | 09:48:41 | tier 2 PASS | Same pair and `g2-state.log.gz`             |

Both mirrors visually matched the fresh baseline. Both Partner footers
returned to the original style. The panel and Browse routes matched, with no custom
bindings and `DJRig.browseRoute` still `none`. This checks configuration, not input.

**The UI restore was not byte-identical.** It added empty `modules` and `placements`
arrays. They defined no modules or placements, and the mirrors and routes matched.
After quitting DJ Rig, I manually put back the original bytes, revision history and
preferences. A recursive diff of Shows and a diff of the exported defaults were clean.
The state log includes the deck readings, route, revisions and before/after hashes.

[example]: https://github.com/gootecks/S8-DJAY-BRIDGE/pull/267
[sender]: README-g3.md#sender-of-the-two-exit-signals
