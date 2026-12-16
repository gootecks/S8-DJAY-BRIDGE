---
summary: Local djay tracks, missing files and the four-deck reset for batch 270.
type: capture
issues: [270, 217, 252, 254]
---

# Batch 270 test library

Tier 2 only, djay Pro 6.0.2 on the test Mac. No physical card passed here. Positions start at
1 in the pictured order. Use the local collection for protected loads, not My Files.

Do not start the S8 for setup. Keep output muted. Run commands in the session shell with `flock`.

[Before setup](library-before.png), Four Decks had A–D empty. All Music showed 12 songs,
no selection or search. My Files had only `ai-voices`. The favorites bar was empty. The
[Decks settings](library-settings.png) already had Playback set to Pause and Protect active
deck on. Neither changed.

To restore the view, clear search, deselect the row and move the
1920 × 1050 window from (50, 50) to (742, 210). Settings last showed Advanced before setup.
Leave the test library in place for the batch. The database inspection used read-only SQLite.

## Local tracks and Favorites

The album root is the Skrillex SOMA folder under `~/Music/`. Append the file
name below to that path. The new [Favorites playlist](library-favorites.png) is also
bookmark 1. For 217-FAV these four rows test only first-page highlights. Add more than one
page of favorites and set distinct scroll positions to test both anchors. For 217-FR and
217-FD, use the same routed press on row 2 to check refusal and unchanged decks.

1. **Diwali** — Skrillex, Naisha, BEAM. `13-skrillex_x_naisha_x_beam-diwali-7dfb96.mp3`
2. **Duro** — Skrillex, Young Miko. `12-skrillex_x_young_miko-duro-53caba.mp3`
3. **La Noche 2** — Skrillex, Chris Lake, Anita B Queen.
   `10-skrillex_x_chris_lake_x_anita_b_queen-la_noche_2-b8ca0e.mp3`
4. **É o Bonde** — Skrillex, Chris Lake, RHR.
   `09-skrillex_x_chris_lake_x_rhr-e_o_bonde-ed039e.mp3`

To rebuild, create Favorites in My Collection, drag those four songs in order, then drag the
playlist to the first bookmark. For group 6, My Files folder 5 points at the same album.
It shows FLAC and MP3 pairs. [Soma and Thistle](library-album.png) occupy rows 1–2 and 3–4.
[Duro](library-duro.png) is at 23–24. The corresponding MP3 files are:

- **Soma** — Skrillex, Nitepunk. `01-skrillex_x_nitepunk-soma-c4fa2e.mp3`
- **Thistle** — Skrillex, Randomer, Blawan, MC Dricka.
  `02-skrillex_x_randomer_x_blawan_x_mc_dricka-thistle-8b4da6.mp3`

## 252-EDIT and 252-COPY

All new tracks have artist **S8 Batch**. The local root is `~/Music/S8-batch-270/`.
My Files folder 4 is [Identity](library-identity.png). Select all four files and use Add to
Playlist → New Playlist to recreate [270 Identity](library-playlist.png) in My Collection.
Use that playlist for both rows. Do not use All Music to count the copies.

| Row | Title    | Time  | File under the local root |
| --- | -------- | ----- | ------------------------- |
| 1   | 270 Edit | 00:48 | `Identity/Long.m4a`       |
| 2   | 270 Copy | 00:32 | `Identity/One.m4a`        |
| 3   | 270 Edit | 00:24 | `Identity/Short.m4a`      |
| 4   | 270 Copy | 00:32 | `Identity/Two.m4a`        |

For EDIT select row 3 and distinguish it from row 1 by duration. **Skip COPY.**
Those positions reflect file order at import, not two independent collection IDs. Both files
share SHA-256 `c6b6bc2c592dcb3e54f5e7d09707afcd819fdb4d7e65ad09f74ad3ab45130842`.
djay kept both paths in one location record and both rows in the playlist. A test that needs
two distinct database IDs must stay open, because a load on row 2 or 4 could be legitimate.

## 217-MISS

My Files folder 2 is `Partial/`. [Before removal](library-partial.png), row 1 was
**270 Anchor** (`Partial/Anchor.m4a`, 00:30) and row 2 was **270 Missing**
(`Partial/Missing.m4a`, 00:31). Both also appear in My Collection → 270 Partial.

[My Files now lists only the anchor](library-reduced.png). The playlist retains row 2 and
[djay reports no such file](library-missing.png). Do not mistake the live directory count
for a missing-item warning. Check whether Browse reports the missing entry independently.

The saved copy is `Parked/Missing.m4a`. To reset, restore it, reopen Partial and check for
two rows. Then remove only that restored copy. Do not move the original bookmark by rename.

```bash
cd ~/Music/S8-batch-270
lock=/Volumes/Cold/s8-tmp/djay.lock
flock "$lock" cp -n Parked/Missing.m4a Partial/Missing.m4a
# After observing both rows:
flock "$lock" bash -c 'cmp Parked/Missing.m4a Partial/Missing.m4a && rm Partial/Missing.m4a'
```

## 217-OFF and 217-RE

My Files folder 3 is [Portable](library-portable.png). Its only row is **270 Portable**,
00:35, at `/Volumes/S8Offline270/Portable/Portable.m4a`. The image is detached for OFF.
djay can cache the row even after Refresh Library. [The file was unavailable](library-offline.png)
after removal.

For RE, attach the image and reopen Portable.
The [reconnected track](library-reconnected.png) loaded on A. It was ejected before detaching
again. No deck load is needed for the Browse row.

```bash
lock=/Volumes/Cold/s8-tmp/djay.lock
image=/Volumes/Cold/s8-tmp/fixtures/S8Offline270.dmg
flock "$lock" hdiutil attach -nobrowse "$image"
# After checking RE, eject any loaded image track and reset to OFF:
flock "$lock" hdiutil detach /Volumes/S8Offline270
```

## 254-TR0 and 254-TR1

[All Music → Tranki](library-tranki.png) has one result, row 1, 03:18. Artist: Skrillex,
Tracey, TAICHU, Anita B Queen. The file under the album root is
`03-skrillex_x_tracey_x_taichu_x_anita_b_queen-tranki-2094f1.mp3`.

Off air only, stop playback and select My Collection → All Music. Close dialogs. From the
repo root, run the [reset script](library/reset-tranki.sh) before each pair. It checks the
loading settings, ejects occupied decks and selects the result. Confirm all four decks are
empty and the table has focus. The capture shows the individual UI steps, not a script run.

```bash
flock /Volumes/Cold/s8-tmp/djay.lock bash docs/s8/captures/batch-270/library/reset-tranki.sh
```

The script restores the prior output volume and mute setting on exit. Start muted if the
rest of the batch must stay muted. The original Browse load path still needs independent
confirmation and approval. Do not substitute two DJ Rig routes. Only then try the pair within
about three seconds for TR0, reset and space the presses apart for TR1.
