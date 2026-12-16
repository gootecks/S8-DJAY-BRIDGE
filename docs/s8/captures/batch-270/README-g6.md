---
summary: Browse source returns, search cancellation and file recovery in the Mac mirror.
type: capture
issues: [270, 217]
---

# Group 6: Browse on the Mac

**Issue 217, physical: open on every row.** Times are UTC on 2026-12-16. I used the
[installed DJ Rig](g6-A-rig.png), `~/Applications/DJ Rig.app` build 161 (`d91a97c`),
without Start S8. No hardware output, routed presses, deck loads or playback. The pictures
show the Mac mirror, not panel readback. Read each strip from top to bottom.

[djay Pro 6.0.2](g6-end-djay.png), PID 91905, stayed muted in Four Decks. A Tranki,
B Duro, C Thistle and D La Noche 2 were paused at 0:00. `g6-state.log.gz` includes the
v2 samples, options, file checks and pixel comparisons. PASS and NOT RUN below are tier 2
results. A desktop Next row tests selection, not the encoder that should drive it.

## My Files and Favorites

Choose the Skrillex album under My Files, in source order. Leave the opposite side on
Coach. Each strip shows the start, one Next row, Favorites, the album and Favorites again.
The [left strip](g6-A-mirror.png) starts on Cheeni. The [right strip](g6-B-mirror.png)
starts on É o Bonde. Rig shows 12 album tracks, not djay’s pairs of file formats.

| Row | UTC      | Tier 2  | Card and expected picture                    | Strip |
| --- | -------- | ------- | -------------------------------------------- | ----- |
| AF  | 10:30:55 | NOT RUN | Turn left once — Pente Rala selected?        | A 1–2 |
| AC  | 10:30:55 | NOT RUN | Same turn — Coach still focused on B?        | A 1–2 |
| AH  | 10:31:11 | PASS    | Return left — Pente Rala selected?           | A 4   |
| AS  | 10:31:11 | PASS    | Same return — Noche Without You first?       | A 4   |
| BF  | 10:36:17 | NOT RUN | Turn right once — La Noche 2 selected?       | B 1–2 |
| BC  | 10:36:17 | NOT RUN | Same turn — Coach still focused on A?        | B 1–2 |
| BH  | 10:36:21 | PASS    | Return right — La Noche 2 selected?          | B 4   |
| BS  | 10:36:21 | PASS    | Same return — Cheeni first?                  | B 4   |
| FAV | 10:31:13 | PASS    | First page left — Duro selected?             | A 5   |
| FAV | 10:36:23 | PASS    | First page right — La Noche 2 selected?      | B 5   |
| FAV | Both     | NOT RUN | Scrolled anchors — more than one page needed | A/B 5 |
| FR  | 10:31:09 | NOT RUN | Press routed Browse on Duro — load refused?  | A 3   |
| FD  | 10:31:09 | NOT RUN | Same press — all four decks still paused?    | A 3   |

**Tier 2 PASS for desktop movement on both sides.** Next row moved the highlight once.
Each opposite Coach crop had zero changed pixels.

Both mirrors together matched before and
after each source round trip, including Favorites. I compared 2264 × 630 pixels before
compression. All four favorites fit on one page, so the scroll test stays open. Add enough
favorites to scroll, set a different first visible row on each side and repeat the returns.
FR and FD use one attended press, not a repeat. Compare titles and times as well as pause.

MR and MD belong to [group 4](README-g4.md#a-on-the-left). Both are tier 2 NOT RUN
at 10:11:21. Press once on Soma in My Files — refusal and no deck change? Use
[g4-MR-pair.png](g4-MR-pair.png), not this group’s four-deck state.

## Search and unsupported sources

On the left, sort the album by Title ascending, highlight Thistle and **Apply**. If you
leave the sort in preview, Cancel can undo the sort and movement too. Type Duro without
Return. Check one result, switch to Favorites in source order, then click Cancel once.

The [search strip](g6-C-mirror.png) shows the four states. The first and last mirrors
matched pixel for pixel. The options also matched: Title, descending off, no BPM limits,
Any key and Any genre. The search field cleared.

| Row | UTC      | Tier 2 | Card and expected picture                      | Frame |
| --- | -------- | ------ | ---------------------------------------------- | ----- |
| CS  | 10:35:53 | PASS   | Cancel — back in the My Files album?           | C 4   |
| CO  | 10:35:53 | PASS   | Same cancel — Title and original filters back? | C 4   |
| CH  | 10:35:53 | PASS   | Same cancel — Thistle below Soma selected?     | C 4   |
| U0  | 10:31:14 | PASS   | Select Apple Music — search and load in djay?  | U 1   |
| U1  | 10:31:16 | PASS   | Select SoundCloud — search and load in djay?   | U 2   |
| U2  | 10:31:18 | PASS   | Select Live search — search and load in djay?  | U 3   |

All three [unsupported sources](g6-U-mirror.png) said “Not in the library copy. Search
and load in djay, not DJ Rig.” I attempted neither native search nor loading.

## Missing and disconnected files

| Row  | UTC      | Tier 2 | Card and expected picture                      | Frame  |
| ---- | -------- | ------ | ---------------------------------------------- | ------ |
| MISS | 10:31:32 | PASS   | Open Partial — 270 Anchor and one unreadable?  | MISS 1 |
| OFF  | 10:40:03 | PASS   | Open detached Portable — unavailable, no rows? | OFF 2  |
| RE   | 10:40:05 | PASS   | Reattach and reload — 270 Portable at 0:35?    | OFF 3  |

[Partial](g6-MISS-mirror.png) showed one unreadable file. Restoring the parked copy
brought both rows back at 10:31:38. Removing only the matching copy restored the warning
at 10:31:53. I also parked Anchor briefly to check the no-files case, then restored it.
Its SHA-256 matched. Missing remains in Parked.

**Portable needs a collection entry.** The [image](README-library.md#217-off-and-217-re)
started detached. The bookmark was absent in this session. I mounted the image and added
[Portable in djay](g6-RE-djay.png) again. Use folder names, not indices: Portable was
now fifth, after the album.

The bookmark alone did not put it in Rig. In djay I added
270 Portable to a new playlist, `270 Portable Temp`. After it appeared in All Music,
Reload library in Rig exposed My Files → Portable. Use that folder, not the playlist.

The [Portable strip](g6-OFF-mirror.png) shows the connected baseline, detached folder and
recovery. After detach, reload and check for **unavailable** in the source menu.

**OFF passed only after manual reload.** An [early selection](g6-OFF-early.png) at
10:39:30 still showed the cached row. The cause is unknown. This does not establish
automatic disconnect detection.

With the path absent and the menu updated, opening Portable said “No
readable files. Check the drive and permissions, then reload.” Reattaching and reloading
restored both mirrors exactly. No load was needed.

I deleted the temporary playlist, then chose **Delete Item**, not Delete Item and File,
for the added All Music row. The connected file hash still matched. I reset the image to
its original detached state and left All Music at 17 items with Diwali selected. Both
pages returned to DECK. After normal quit, the exported preferences and Shows tree
matched the backup.
