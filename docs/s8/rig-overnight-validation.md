---
summary: "Offline DJ Rig previews and morning checks for independent panels, controls and shows."
type: validation
issues: [90, 101, 158, 160, 162, 163, 164, 176, 177, 179, 180, 182, 184, 185, 186]
---

# DJ Rig morning checklist

**Source build only. Keep the working setup available.** The pictures below come from
isolated tests. No installed app, live djay session, controller or venue display passed
these checks. Record each attended result separately, with the build and commit.

## First: Mac only

- [ ] Build and launch the packaged app from the clean branch head. Check the running
      path, version, build and `DJRigCommit`. Do not replace the known-good copy.
- [ ] Load two different tracks in live djay. Run `mise run rig:smoke "Left" "Right"`
      with the actual titles. Check both titles in the packaged window and keep the
      screenshot. Follow [packaged evidence](../dj-rig-evidence.md) before a PR.
- [ ] Use a spare show. In Layout Studio, preview both sides, move and resize a region,
      change a footer and cancel. The performing panels should not change. Apply a
      saved variant, reopen it and return to the previous layout.
- [ ] Leave Coach on one side. Search on the other, pick the second of two similar
      titles, add it to Requests and cancel. Check the old source, sort, filter, row
      and scroll position. Requests should keep the addition. Check both directions.
- [ ] Expand a list to both panels and dismiss it. Check the previous page and pin on
      each side. Compare a linked list with djay and capture both windows. The local
      highlight must not imply that djay selected or loaded a recording.
- [ ] In Setup, review the effective assignments of a test rig, venue, profile and
      workspace. Try a conflicting pair. Fix the conflict, stage and promote, then
      restore the previous revision. Reopen the app and check the active assignments.
- [ ] Export and import a test show. Resolve equipment before promotion. Reject a
      damaged copy without changing the live show. Check that Lock prevents edits,
      promotion and disruptive recovery. Cancel unlocking, then confirm it explicitly.

## Next: attended only

Get approval for the exact run before stopping NIHardwareAgent or sending anything
to the S8. Check for a competing bridge and preserve existing mappings first. Attach
expected pictures to the issue before the run. Stop on unexpected output, a lost
control, a missing release or a playback interruption. Record the first failed row.

- [ ] On each side, check the physical pair, a deck pin and a temporary page. Hold a
      control through a page change. Release must reach the original action once.
- [ ] Turn the right Browse knob through a long list, reverse quickly and return to
      djay. Check the left temporary list separately. Watch the opposite panel for
      stalls while switching the sidebar. Record highlight and playback gaps apart.
- [ ] Compare the old uncoloured cue, a new section cue and an override with djay 6
      and the panel. Do not infer colour fidelity from a laptop preview.
- [ ] With C or D playing, check pause, seek, loop wrap, zoom and return from Browse.
      Replace the track and interrupt the feed. Old peaks and titles must disappear.
- [ ] With only an opted-in spare Launchpad row, test Learn and a delayed action.
      Remove the secondary input while holding a note. The S8 must still respond and
      keep its own holds. Check partial connectivity, reconnection and no double send.
- [ ] While locked, interrupt the provider. Check manual control, stale indicators and
      explicit unlock for recovery. Check Stop and return to the original NI setup.
      Confirm the active djay mapping, not just a saved path.

Venue output has a separate [receiver rehearsal](audience-rehearsal.md). This batch
neither authorizes LED experiments nor replaces the clean second-Mac check.

## Offline evidence

These 480 × 272 pictures come from paired panel records, not a second drawing pass.
The tests use synthetic decks, lists and provider failures. Left comes first.

On a 4,096-row list, the test made large turns and reversed direction. The times
include rendering, sending and decoding the frame pair. They exclude the physical
knob, USB and panel. These are observations from one run, not hardware targets.

| Measurement                        | Median  | 95th percentile | Worst    |
| ---------------------------------- | ------- | --------------- | -------- |
| Turn to visible highlight          | 25.8 ms | 152.4 ms        | 152.4 ms |
| Playback gap during linked failure | 25.3 ms | 25.7 ms         | 25.7 ms  |

The longest gap between successive highlights was 102.7 ms. That measures the
spacing of updates, not the time from the turn that requested each one.

### Local search beside Coach

![Left panel during a local search](captures/rig-177-offline/coach-and-local-search-left.png)
![Right panel during a local search](captures/rig-177-offline/coach-and-local-search-right.png)

### Linked source denied while playback advances

![Left panel reports denied access](captures/rig-177-offline/unavailable-ax-and-playing-deck-left.png)
![Right panel still shows playback](captures/rig-177-offline/unavailable-ax-and-playing-deck-right.png)

### Verified analysis beside an independent list

The synthetic recording on C matches the proof file. Zoom changes only C. A new load,
ambiguous identity or stale feed must remove the old peaks, even with the same title.

![Verified analysis on C](captures/rig-177-offline/waveform-c-browser-d-verified-left.png)
![Browsing on D](captures/rig-177-offline/waveform-c-browser-d-verified-right.png)

### Timing without analysis

![C has a position but no peaks](captures/rig-177-offline/waveform-c-timing-d-unknown-left.png)
![D has no verified position](captures/rig-177-offline/waveform-c-timing-d-unknown-right.png)

### Mac controls

These are the app's SwiftUI views in test windows, not the packaged app. Review the
inherited assignments first, then the conflict and the locked state.

![Layout Studio simulation](captures/rig-176-offline/layout-studio-preview.png)
![Inherited show](captures/rig-176-offline/show-layer-inherited-preview.png)
![Conflicting assignments](captures/rig-176-offline/show-layer-conflict-preview.png)
![Performance Lock](captures/rig-176-offline/show-layer-locked-preview.png)

The compact search bar keeps Apply and Cancel visible.

![Compact search](captures/rig-176-offline/browser-controls-compact-search.png)

## Limits

- The [load checks](exact-load-validation.md) exercise two mappings, nine sources and
  four destinations. No native load runs. A refusal must not return the panel to Coach.
- The snapshot is not live search. Dedicated streaming sources stay unavailable when
  djay cannot identify a supported list. Next Up needs a versioned candidate feed from
  [djaykit](https://github.com/prime-optimal/djaykit/issues/132). No local ranking runs.
- The package uses versioned JSON, not a general YAML or TOML reader. A portable show
  does not transfer the actual music or grant access to local devices.
