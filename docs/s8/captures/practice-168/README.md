---
summary: Private cards, local audience preview and replay against four paused decks in djay.
type: capture
issues: [168]
---

# Private practice with four paused decks

Tier 2 passed on 2026-12-16 with DJ Rig 0.7.0 build 164 (`d4d6dcd`) and djay Pro 6.0.2.
These are Mac windows, not panel readback. **Physical: open.** No S8 forwarding or playback.

In Four Decks, A held Tranki (3:18.20), B Duro (3:04.00), C Thistle (3:55.03) and D
La Noche 2 (2:24.57). All stayed paused at zero with system output muted. DJ Rig opened
unlocked on DECK on both sides. I chose **Open practice…** and loaded
`macos/DJRigTests/Fixtures/practice.json`.

Each pair lists DJ Rig and djay. Identical djay captures share one file. The green play
button outlines blinked, but the titles, playheads and remaining times stayed the same.

| Step        | UTC      | Result | Evidence                              |
| ----------- | -------- | ------ | ------------------------------------- |
| Open        | 10:52:53 | PASS   | `mac-loaded.png`, `mac-djay-a.png`    |
| L drill     | 10:53:05 | PASS   | `mac-drill.png`, `mac-djay-a.png`     |
| R challenge | 10:53:13 | PASS   | `mac-challenge.png`, `mac-djay-b.png` |
| L post-mix  | 10:53:15 | PASS   | `mac-post.png`, `mac-djay-a.png`      |
| R set plan  | 10:53:16 | PASS   | `mac-plan.png`, `mac-djay-b.png`      |
| Preview     | 10:54:07 | PASS   | `mac-audience.png`, `mac-preview.png` |
| Dismiss     | 10:54:19 | PASS   | `mac-dismiss.png`, `mac-djay-b.png`   |
| Replay 1×   | 10:54:42 | PASS   | `mac-mid.png`, `mac-djay-a.png`       |
| Replay 4×   | 10:54:43 | PASS   | `mac-four.png`, `mac-djay-b.png`      |
| Seek        | 10:54:49 | PASS   | `mac-seek.png`, `mac-djay-a.png`      |
| Live        | 10:54:51 | PASS   | `mac-live.png`, `mac-djay-a.png`      |
| Lock        | 10:55:00 | PASS   | `mac-locked.png`, `mac-djay-a.png`    |

Each PRIVATE card appeared only on the chosen side. The footer showed the real deck,
pause and time left. The set plan showed Night Ferry at 4 of 12. The local Now Playing
preview showed artwork only, with titles off. No external display was armed.

**Dismiss card** restored the partner footers. After dismissal and again after **Back to
live**, the mirror area matched the open-file baseline pixel for pixel before compression
(2220 × 620 at 50, 920). Tranki and Duro matched djay, with Thistle and La Noche 2 below.

Both previews said REPLAY. The 2.70 s frame showed Glass Horizon at 3:52 and Paper Comet
at 2:59 at both speeds. **Seek transition** → **Groove → Chorus** returned to 0.00 s at
4×. Lock disabled Open practice, both card menus and Replay on Mac in Accessibility.

I unlocked and quit normally. Both Application Support folders and the exported settings
matched the backup after restore. This check did not test automatic post-mix expiry.
