---
summary: NEXT UP leader on live A and the missing player evidence for C/D waveform joins.
type: capture
issues: [270, 220]
---

# NEXT UP and C/D joins — tier 2

<?toc?>

- [Live observations](#live-observations)
- [N1: export and software comparison](#n1-export-and-software-comparison)
- [W1 and W2: what the files establish](#w1-and-w2-what-the-files-establish)
- [Repeating the live check](#repeating-the-live-check)
  - [N1 live](#n1-live)
  - [W1 and W2 live](#w1-and-w2-live)

<?/toc?>

2026-12-16 UTC, djay Pro 6.0.2 PID 91905 in Four Decks, installed DJ Rig 161
(`d91a97c`) with bundled djaykit. Offline: bridge `a3f3989`, djaykit `77d517c`.
No Start S8 or hardware output. **Physical: open** for all three cards.
See the [source comment][220] and [run order][270].

| Row | UTC      | Tier 2  | Evidence                                            |
| --- | -------- | ------- | --------------------------------------------------- |
| N1  | 10:46:51 | PASS    | [djay](n1-djay.png) and [live NEXT UP](n1-rig.png)  |
| W1  | 10:48:09 | NOT RUN | [C seek](w-seek.png), no independent audio landmark |
| W2  | 10:48:09 | NOT RUN | [D seek](w-seek.png), no independent audio landmark |

## Live observations

[Selected feed fields](220-live.log.gz) cover one receiving session. The raw messages
and file paths stay private. The Mac mirror shows the render, not panel readback.

**N1.** The live export matched the private file byte for byte. With right PARKING
selected, A played Tranki muted at 0% line volume. The Mac menu opened NEXT UP.

Sequences 7345–7348 showed generation 1 on all four decks, each under 1 ms old.
Only A was playing (observed, 1.419 s). B Duro, C Thistle and D La Noche 2 were
paused at zero.

The right mirror said **NEXT UP · FROM DECK A** and selected
**Febreze (feat. 2 Chainz)** above the Original Mix. It also said “Offline djaykit ·
Browse only” while the feed was receiving. Sequence 7397 showed A paused at 2.054 s.
A then returned to zero.

**W1 and W2.** With B ejected, C held Thistle and D loaded Duro. The open MP3 paths
in djay matched the two files below. Both SHA-256 values matched `w-pcm.log.gz`.
At 10:47:49, sequences 12010 and 12011 showed resolved C generation 1 and D generation 2
at zero, durations 235.03448 and 184 s. After separate overview seeks, sequences
13513 and 13514 still had those load keys. C reported 229.3539 s and D 52.994938 s.
Those are cursor positions, **not** times of identified audio events.

Neither waveform exposed samples or a value through Accessibility. The muted player
gave no independent sample-accurate position for either transient. Its displayed
waveform and the receiver clock cannot prove alignment.

No manifest was published;
no live crossing was attempted. The [C/D mirror](w-rig.png) shows timing only.
Skip both physical joins until new loads have independent alignment evidence.
The [C](220-W1.png) and [D](220-W2.png) card pictures are center frames from
offline replay, not live captures.

The test export was removed after comparison. Rig quit; its data and exported settings
matched the backup. A’s fader returned to 100%. All four original tracks were paused
at zero with system mute on (sequences 16023–16026).

## N1: export and software comparison

Run in Bash. Use the pinned checkout and a private destination, not the live app folder.

```sh
export TMPDIR=/Volumes/Cold/s8-tmp
unset CARGO_TARGET_DIR
cd "$HOME/Working/djaykit-220"
private="$TMPDIR/220-private"
root="$HOME/Library/Application Support/DJRig"
prod=/Volumes/Cold/s8-build/wt-main/out/Products/Debug
mkdir -p -m 700 "$private"
ref=25965c2ceba0c5e1838c71da2058caf8
uv run --offline --no-sync python -B -m djaykit.candidates --input data/djay.json \
  --reference "$ref" --output "$private/next-up.json"
jq '.revision,.references[0].rows[0]' "$private/next-up.json"
```

`djaykit/candidates.py:152–215` ranks a page per exact media ID and replaces the file
atomically. The Dec 11 analytics snapshot contains 1,679 tracks. None of its original paths
resolved here. This affects availability, not reference matching. The earlier local capture
`Identity254/recovery.jsonl` showed Tranki on A at sequence 1005 (see `historical.log.gz`).
Sequence numbers can recur across sessions. No old frame is current evidence.

- Reference: **Tranki**, Skrillex, Tracey, TAICHU, Anita B Queen, A, 198.2 s.
- Revision: `91af9a8f2b00e0379f271dcf34639ab83fe7a7a063e0ef6596e3b24ef43b45ba`.
- Leader: **Febreze (feat. 2 Chainz)**, Jack Ü, `4ba9ba173b7440d7747e22a6e01c4ea4`.
  SoundCloud, Played, Availability unknown, Key same. Not the Original Mix in second place.

The preview has no live sidecar reader for NEXT UP (`macos/S8Preview/main.swift:36–44`).
The harness used the DJ Rig objects instead.

It followed the test pattern in `macos/DJRigTests/RigNextUpTests.swift:19–46,171–191`.

It supplied synthetic fresh A–D and observed A alone playing. Then it ran
`RigWorkspace` → `RigPageRenderer` → local frame decode.

Zero and two playing references were rejected. All 15 IDs and titles matched in order;
the six-row list started at index zero. See `n1.log.gz` and the [right panel](n1-right.png).
The partner footer is fixture data. Reproduce from the capture directory in a new shell:

```sh
export TMPDIR=/Volumes/Cold/s8-tmp
unset CARGO_TARGET_DIR
base=/Volumes/Cold/s8-build/wt-main
prod="$base/out/Products/Debug"
mod="$base/out/Intermediates.noindex/GeneratedModuleMaps/Syphon.modulemap"
s="$base/proofs220"
mkdir -p "$s"
gzip -dc n1-source.log.gz > "$s/Rank220.swift"
flock "$TMPDIR/build.lock" xcrun swiftc -parse-as-library -module-cache-path "$s/cache" \
  -I "$prod" -I "$HOME/Working/kontrol-s8/wt-main/macos/Vendor/Syphon/include" \
  -Xcc "-fmodule-map-file=$mod" "$s/Rank220.swift" "$prod"/ExecutableModules/DJRig-*.o \
  "$prod"/*.o -o "$s/Rank220" -lsqlite3 -lz
"$s/Rank220" "$TMPDIR/220-private/next-up.json" "$s/right.png"
```

## W1 and W2: what the files establish

Proposed files in the Skrillex SOMA album folder under `~/Music/`:

- C: `02-skrillex_x_randomer_x_blawan_x_mc_dricka-thistle-8b4da6.mp3`, Thistle,
  ID `f42294576ef12b8c8fa512eec293332e`. Decoded 10,365,021 frames, 235.034490 s.
  Seek candidate: transient after a quieter passage at PCM frame 10,109,631 (229.243333 s).
- D: `12-skrillex_x_young_miko-duro-53caba.mp3`, Duro,
  ID `1b157daf11c42b691022acd8fe6aaf37`. Decoded 8,114,400 frames, 184 s.
  Seek candidate: transient after near silence at PCM frame 2,341,776 (53.101497 s).

`w-pcm.log.gz` records SHA-256 and durations. Earlier C/D observations at sequences 189 and
1823 agree within 0.01 ms. Other MP3 and FLAC copies exist. Neither duration nor title nor
these digests alone establish what djay loads. No independent player landmarks were found.
**Never copy the PCM times above into the player evidence.**

`djaykit/waveform.py:245–295` read sequential native-rate PCM16 peaks. At 44,100 Hz and
256 frames per column, each tile spans 480 × 256 = 122,880 frames. `w-seams.log.gz` shows
84 C and 66 D contiguous joins with populated edges. C tiles 3→4 meet at frame 491,520;
D tiles 4→5 meet at 614,400. These are zero-based indices, not elapsed-time guesses.

For file replay only, each candidate used its byte digest, a non-receiver session name,
an offline ID and three synthetic paused positions (join ±0.5 s and center).
No manifest was used.

Each tile used `peaks.tile(index * 122880, 256)` plus the offline metadata. The snapshot's
`recording` held that offline ID and digest.

`macos/S8Preview/WaveformReplay.swift:34–48` rendered four neighboring tiles per strip.
The command shape is below (`i=4` C, `i=5` D):

```sh
"$prod/S8Preview" --waveform --time times.json --output replay --zoom-seconds 8 \
  --tile "$((i-2)).json" --tile "$((i-1)).json" --tile "$i.json" --tile "$((i+1)).json"
flock "$TMPDIR/build.lock" xcrun xctest -XCTest S8ViewsTests.LiveWaveformProofTests \
  "$prod/S8ViewsTests.xctest"
```

[Left C](w1-offline.png) and [right D](w2-offline.png): all six detail lanes had teal
in 454 of 456 columns; the center cursor occupies two (`w-replay.log.gz`). Three Swift
controls passed, including gap rejection, wrong load and revocation (`w-fixtures.log.gz`;
`macos/S8ViewsTests/LiveWaveformProofTests.swift:8–62`). These are not live joins.

## Repeating the live check

These commands reproduce the pinned #270 setup above. Track the remaining
[live waveform joins](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/298)
on the current app separately.

From the export shell run `export private root prod ref`, then hold
`flock /Volumes/Cold/s8-tmp/djay.lock bash` for the whole live sequence, including app
actions. Set `osascript -e 'set volume output muted true'`
before playback and lower deck volumes. Keep forwarding off. Use the verified bundled
receiver only, Four Decks, and save the show. Do not replace existing sidecars. If either
exists, isolate and preserve it with the owner's agreement before proceeding.

Capture unmodified `/v2` messages while observing the Mac. Run this inside the locked shell
in a new private directory per take. Node 25 has WebSocket built in. A 30 s capture stops
itself; use separate takes for rank, evidence, and each crossing. Keep raw data private.

```sh
take=$(mktemp -d "$private/take.XXXXXX")
TAKE="$take" node -e '
const fs = require("node:fs");
const ws = new WebSocket("ws://127.0.0.1:10002/v2");
ws.onmessage = e => {
  console.log(e.data);
  const x = JSON.parse(e.data);
  if (x.type !== "deck") return;
  const path = `${process.env.TAKE}/latest-${x.deck}.json`;
  fs.writeFileSync(path + ".new", e.data);
  fs.renameSync(path + ".new", path);
};
ws.onerror = () => process.exit(1);
setTimeout(() => ws.close(), 30000);
' > "$take/feed.jsonl" &
```

### N1 live

1. With no competing sidecar, `mkdir -p -m 700 "$root"`, then rerun the generation command
   with `--output "$root/next-up.json"`. Require a match:
   `cmp "$private/next-up.json" "$root/next-up.json"`. Open right **PARKING**, one
   forward step from NEXT UP.
2. Play only A Tranki, others paused, no staged announcement. Check receiving source and
   fresh A–D in the same session. A must be resolved with the exact ID above, positive
   generation, `playing:true`, `playing_source:observed`, age under 1,000 ms. No second
   playing deck. See `macos/DJRig/RigNextUp.swift:9–18,127–160,205–208` and
   `macos/DJRig/RigReadout.swift:99–104`. Inferred motion does not count.
3. Select right **NEXT UP** in software. Capture djay and DJ Rig together after refresh.
   Require **NEXT UP · FROM DECK A** and the first row above, not local **UP NEXT**.
   Pause A and remove only the test export after checking it still matches. For the
   attended run, repeat setup and leave right PARKING for one right display button 8.

### W1 and W2 live

1. Load the exact proposed C/D files. Independently check loaded paths and revisions, then
   run `shasum -a 256 -- "$C" "$D"` with those absolute paths. Compare with the logged
   digests. Observe duration, true origin zero
   and a distinct interior event after seeking in each player's source timeline. Measure
   separately with sample-accurate player evidence, not rounded UI time, cues or a clock.
   If muted observation cannot establish this, defer. No offset fitting. Duration tolerance
   is min(50 ms, 1%); seek tolerance min(10 ms, 1%). See djaykit `docs/waveform.md:61–143`
   for the exact private `evidence.json` format and `djaykit/waveform_proof.py:253–272`.
2. While still capturing, save the latest raw frames and verify they are still current:

```sh
for n in 3 4; do
  cp "$take/latest-$n.json" "$take/deck-$n.json" || break
done
```

Require resolved, loaded, paused or playing, valid time, duration, age under 1,000 ms,
same current session and distinct sequences. Match deck, session, generation and ID to
that load's evidence. Recheck against the ongoing feed before and after publication.
Stale, ambiguous, reloaded or restarted means stop. Never reuse the saved frame later.

```sh
uv run --offline --no-sync python -B -m djaykit.waveform_proof publish \
  --snapshot "$take/deck-3.json" --snapshot "$take/deck-4.json" \
  --evidence "$take/evidence.json" --cache-dir "$private/cache" \
  --output "$root/waveforms.json"
"$prod/S8Preview" --live-waveform --window --port 10002 --left-deck 3 --right-deck 4 \
  --proof "$root/waveforms.json" --zoom-seconds 8
```

1. In Layout Studio choose **Waveform when available**, Apply, DECK C left and D right.
   Check actual adjacent tile origins and stride against the targets. Play C from 9 s
   through 12 s, then D from 12 s through 15 s. Capture each crossing with corresponding
   fresh `/v2` times and unchanged load keys. Require scrolling DETAIL and overview with
   no blank at the cursor; timing-only fallback fails. See
   `macos/DJRig/RigWaveforms.swift:22–50`
   and `macos/S8Views/LiveWaveformProofs.swift:61–80`. Pause, close preview, restore show.
2. Revoke the test proof. Publication replaces the entire bundle; failure can clear it.
   Keep evidence and tiles private. Each new load needs new proof.

```sh
uv run --offline --no-sync python -B -m djaykit.waveform_proof revoke \
  --output "$root/waveforms.json"
```

[220]: https://github.com/gootecks/S8-DJAY-BRIDGE/issues/220#issuecomment-7762223784
[270]: https://github.com/gootecks/S8-DJAY-BRIDGE/issues/270
