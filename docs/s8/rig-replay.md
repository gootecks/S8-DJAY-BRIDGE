---
summary: Use private practice cards and replay MIC 2, Next Up and Coach without live OSC.
type: procedure
issues: [220, 149, 164, 146, 168]
---

# Replay the DJ Rig acceptance cards

[Practice replay](#private-practice) is Mac-only. The separate
[loopback publisher](#switch-sources) makes DJ Rig consume fixtures in its live view,
not in **Replay on Mac**. Neither source describes the real decks. Never load a
track from either. Use [the #220 card text](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/220#issuecomment-7748870934)
for historical acceptance gestures, not as permission to drive the S8.

## Private practice

Unlock DJ Rig, open **Practice** and choose **Open practice…**. On a panel showing
**DECK**, use **Left card** or **Right card**. A drill or challenge shows the track pair,
section and move. A set plan shows the next track, its place and any deviation.

Card labels come from the file. DJ Rig does not match them against loaded tracks.
The S8Preview practice pictures use the first frame’s left deck for every card’s
track detail and transport, even when a card names another track.

A card never loads a track and stays off the audience feed. A post-mix measurement
clears after eight bars on the displayed deck. If bars stop or are unknown, it clears
after eight seconds without a new bar. The transport stays in the footer.

To hide a card, choose **Dismiss card** or **DECK** again (normally display button 3).
Browse and its load warnings take priority over a card.

For **Replay on Mac**, unlock, stop S8 forwarding, complete the
[safe S8 handoff](user-guide.md#safe-s8-handoff), release held controls and let actions
finish. Close **Show example** with **Back to live** first. Start **Replay on Mac** and
choose **1×**, **4×** or **Seek transition**. Both pictures say **REPLAY**.
These are snapshots, not audio. **Back to live** returns to the current feed without
restarting OSC or proving that the data is fresh.

Replay does not send controls, tag mixes, restart OSC or change public output.

For a practice check, **do not start the publisher**.
Open [the practice fixture](../../macos/DJRigTests/Fixtures/practice.json) in DJ Rig.
It uses the same aliases, times and paired Coach steps as the publisher below. The
drill, challenge, transition labels and plan are examples, not live recommendations.

The local JSON file takes `schema: "practice/1"` and a `cards` array (up to 64).
Each card has a `kind`. Supply these fields as nonblank labels up to 100 characters,
except the two whole numbers:

- `drill` or `challenge`: `from`, `to`, `section`, `move`.
- `postMix`: `from`, `to`, `measurement`. Supply the measured result, not a score rule.
- `setPlan`: `next`, `position`, `total`, `deviation`. Position starts at one and must
  not exceed the total.

Optional `frames` are paired `deck` and `partner` snapshots in the rig page fixture
format. Use A and B (1 and 2) or C and D (3 and 4), left then right. These are the
two previews, not the same-side PARTNER footer. Use deck schema 1 without analysis.
Include at least two frames for replay.

Start `at` zero and increase the offset in seconds for each frame. Name seek points
with `transition`. The last frame stays marked **REPLAY** until you restart, seek or
return to live. Live readings continue separately.

For replay alone use `cards: []`. The file limit is 2 MiB. Unsupported versions and
invalid files show an error instead of keeping old cards.

To render all four cards and both replay speeds from the same snapshots without a
device, run from the checkout:

```sh
swift run --package-path macos S8Preview --practice \
  macos/DJRigTests/Fixtures/practice.json /tmp/practice
```

The PNG names end in `-1-drill`, `-2-challenge`, `-3-postMix`, `-4-setPlan`,
`-replay-1x` and `-replay-4x`. The procedure below is a separate live-input test.

## Switch sources

1. Arrange an off-air break. Stop forwarding, complete NI recovery, then quit DJ Rig
   normally. Leave djay paused. Do not kill any receiver. If another service owns
   TCP 10002, stop here.
2. For Next Up, check `~/Library/Application Support/DJRig/next-up.json` is absent.
   If present, leave it alone and skip that group. Keep other exporters off.
3. From the bridge checkout, run the publisher first. Set `kit` below to your copy of
   [the pinned djaykit source](app.md#build-transfer-and-open-dj-rig).

   ```sh
   kit="$HOME/Working/djaykit-set-hub"
   git -C "$kit" rev-parse --short HEAD
   uv run --project "$kit" --frozen --extra bridge python -u docs/s8/rig-replay.py --rig
   ```

4. Wait for `Listening: 10002 State: tags`. Open `~/Applications/DJ Rig.app` normally.
   In the live view, expect **Using an existing djaykit service.** and
   `Connected; Coach: True` in Terminal. Check A **Glass Horizon**, B **Paper Comet**,
   both paused. Stop if either differs.
5. Keep the publisher open. Type each command below into its terminal, then press Return.
   Start one page away in the specified direction. Use A left and B right.
   No playback or Browse load is needed. For a separately approved hardware card,
   recheck the [safe handoff](user-guide.md#safe-s8-handoff) before **Start S8**.

There is no app setting to change. `RigFeed.swift` subscribes to `ws://127.0.0.1:10002/v2`.
`RigService.swift` leaves an occupied port alone. The publisher never binds OSC or sends MIDI.
Without `--rig`, it uses a random loopback port and a private directory for the sidecar.

The pinned `osc --replay` runs a capture to completion. It cannot hold these steps, supply
section counts or export candidates. This driver uses djaykit's frame clock, resolver, tag
parser and SQLite tag writer with a small replay library. It is not a test of live ranking,
OSC recognition or the entire receiver. Its transport states are fixtures, not audio.

## MIC 2 and CAPTURE

In another terminal, start the log before the first tap:

```sh
/usr/bin/log stream --level info --predicate 'category == "MixTag"'
```

The publisher prints all stored rows on each request. Count distinct IDs, not lines.
`rows` reads `osc_tags` in the private `tags.db` under the printed replay directory.
The timestamp is when the hub handles the request, not an S8 hardware timestamp.

- **149-T:** `tags`, then `rows` after the tap. One new UTC row names `anchor` and `club`.
- **149-K:** Same tap, no command. One `djaykit stored mix tag` notice with that ID.
- **149-H:** `rows` after the hold and release. Exactly one more ID and notice.
- **149-M:** `disconnect`. Wait for DJ Rig to lose telemetry before tapping. No MIC 2 MIDI
  in djay. The listener stays bound but rejects reconnects so the bundle cannot take over.
- **149-N:** Same tap, no command. No MixTag notice.
- **149-Q:** `tags`. Wait for reconnection and fresh titles, then `rows`. No new ID.
- **149-L:** `rows` after left CAPTURE. No new tag or notice. Check normal mapping too.
- **149-R:** `rows` after right CAPTURE. Same checks. No MIC 2 LED claim.

## NEXT UP, not UP NEXT

The publisher writes the `next-up/1` sidecar described above. DJ Rig reads that file
independently of the receiver. Allow a little over two seconds for each file refresh.

Check both panels. Fixture A alone reports playing; B stays paused. Record real deck,
queue and request state first. This is not live recommendation or ranking evidence.

- **164-L5:** `rank`. Look for **From Deck A** and Paper Comet (local), Paper Comet
  (soundcloud), Night Ferry (local), in that order.
- **164-R8:** Keep `rank`. Same complete order on the right.
- **164-L8:** No command. Check the two source labels on the left.
- **164-R5:** No command. Check Loaded, After ×2, Sound 85%, Key same and Intro 16 bars.
- **164-S (corrected):** No command. Turn left one row toward soundcloud. Only the left
  highlight moves. The right stays on local.
- **164-T:** Same turn. Check the Mac baseline is unchanged.
- **164-F:** `reorder`. Expect soundcloud, Night Ferry, local. Check by source, not row.
- **164-P:** No command. Press right. Check the Mac baseline is unchanged.
- **164-X:** `replace`. A becomes Replacement. No candidates for this track.
- **164-Y:** `rank`, wait for both lists, then `pause`. A pauses. Both lists clear.
- **164-Z:** `rank`, wait for both lists, then `eject`. A unloads. Both lists clear.
- **164-E (replacement):** `rank`, wait for both lists, then `stale`. A stops reporting.
  After one second both lists clear while B stays fresh. This is not export expiry.
- **164-V:** `rank`. Expect fresh A and both original lists. Use `withdraw` to remove
  the export when done.

`RigNextUp.swift` shares rows, not selections. Its file version detects changes, not age.
These two corrections supersede the original S and E expectations for this procedure.
Export expiry would need a validity interval and a consumer that retires unchanged files.

## Coach

These paired keyframes come from `practice-20261211-180658.jsonl.zst` at Unix times
1797041888.7, 1797041891.4 and 1797041894.1. Names and IDs are aliases. Counts use the
recorded section boundaries: A Groove starts at deck bar 69 and Breakdown at 89. B Chorus
starts at 67 and Trim at 83. Each step repeats the observed first beat with fresh timestamps.
`coach`, `advance` and `wrap` simulate both decks playing with open channel faders.
`missing` pauses B and omits the boundaries and audibility evidence. Do not score phrase lock.

- **146-L5:** `coach`. A Groove 15/20, B Chorus 1/16. Deck bars 83 and 67.
- **146-R8:** No command. Breakdown in 6 bars and Trim in 16.
- **146-B:** `advance`. A 16/20, B 2/16. Both strips advance one block.
- **146-W:** `wrap`. A 17/20 wraps to block one on the right panel. B is 3/16.
- **146-L8:** `missing`. Keep bars 17 and 3 without totals or countdowns.
- **146-R5:** Enter `coach` again after `missing`. With B in focus on the right, expect
  **Live key 9A → 8A: −1** and **Live tempo: A +0.0 BPM vs B**. With A in focus on the
  left, expect **Live key 8A → 9A: +1** and **Live tempo: B -0.0 BPM vs A**. The tempo
  line shows the rounded difference, not two absolute BPMs. A vocals off, B stems up.
- **146-D:** `stop`. Only replay deck frames stop. Leave the socket and DJ Rig running.
  Wait over one second for stale bars and sections to disappear.
- **146-N:** No command. Return to Coach. Expect **No deck-state**.

## Restore live data

If forwarding was started, unlock and choose **Stop**. Verify bridge and MIDI endpoints
are gone and NIHardwareAgent has returned; reopen Controller Editor to verify template
and lights. Quit DJ Rig normally before entering `quit` in the publisher. It removes
only its unchanged fixture export. Keep the private database for evidence. Stop the
log with Control-C.

Reopen DJ Rig without the publisher. Check **Using bundled djaykit.** and compare
fresh evidence for all four real decks with djay, not just the connection label.
If anything is stale or unknown, keep forwarding off and
[restore live data](app.md#connect-live-deck-data) before resuming checks.
