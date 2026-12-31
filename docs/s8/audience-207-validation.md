---
summary: Private S8 and Apple TV checks on DJ Rig build 207, with missing artwork and untested release gates.
type: validation
issues: [187, 331, 332, 334, 335, 347, 348, 349, 354, 355, 356, 357, 358, 362, 363]
---

# Audience on the Mac mini and private Apple TV

On 31 December 2026 we tested local DJ Rig 0.9.2 build 207 (`1d00247`), signed with
Apple Development. This was not the published 0.9.2 package or the show MacBook.
We verified the installed signature and archive and kept the prior app (`a569803`).
We did not run the rollback. One bundled receiver served djay Pro.

The operator watched the physical screens and listened to wired audio. Mac captures
checked the source picture, not what reached the TV or how late it arrived.

## Mac Preview and controller

- Both paused titles matched djay through Accessibility. The smoke script misread
  one title in djay, so the automated comparison did not pass.
- Preview opened black. Built-in motion appeared when the operator enabled Visual.
- After checking the normal template and quitting Controller Editor, the operator
  confirmed readable S8 screens and lights. Button 8 on the left and 5 on the right
  reached Audience. Both sides agreed on the three layer switches.
- E1 on either side changed Visual without cutting the countdown. Left E2 changed
  Countdown. Right E3 enabled Now Playing. Left button 3 cut to black. Turning off
  Now Playing while cut stayed black. Right button 3 restored just the other layers.
- After Stop the bridge exited and the NI agent returned. The operator reopened
  Controller Editor and verified normal labels and A/C and B/D selection.

## Private TV

Living Room was an extended 1920 × 1080 AirPlay display, not a mirror. The LG display
stayed primary. The operator confirmed black without desktop or controls on arm.
These checks used Built-in, not Metal or Syphon.

| Check                     | Observed on the TV                                                                                                 |
| ------------------------- | ------------------------------------------------------------------------------------------------------------------ |
| Visual and Countdown      | Motion continued behind the timer. Blackout cut both and Resume restored both.                                     |
| Fixed                     | Four titles held their slots. Closing C removed only its card. Reopening C restored it.                            |
| Dominant                  | The strongest side took over. Returning to center kept the current card.                                           |
| Split                     | The left card stayed in its column when the right card disappeared and returned.                                   |
| Follow Faders             | A and D changed size and position with their channel faders. Crossfading changed opacity without moving the cards. |
| Resume with all layers on | Both playing titles returned with the timer and motion.                                                            |
| Mix changed while cut     | With A down, only B returned. Raising A brought its card back without another Resume.                              |

## AirPlay loss and wired sound

The S8 bridge was off for the disconnect checks. DJ Rig's master send stayed off.
Saved djay routes were S8 Main 1–2 and Cue 3–4. The operator heard uninterrupted
Main and separate headphone Cue through disconnect and reconnect during playback.
A and B kept reporting playback. Telemetry alone cannot prove audio continuity.

The Mac default output moved from Living Room to Mac mini Speakers and back.
Check this separately from djay: other Mac sounds can reach the TV.

The visual did not move to the Mac. DJ Rig closed output and cleared the selection.
Reconnecting did not restart the picture. Selecting Living Room and arming again
produced black. Enabling Visual restored motion without track information.
Text sharing was already off, so this did not test loss with active sharing.

## Countdown rehearsal and missing covers

During the 35-minute rehearsal the operator started the S8 again. With Artwork and
Now Playing enabled but text sharing off, the playing track had no visible card.
Enabling only **Show title and artist to the audience** restored the title and artist
without restarting the rehearsal. It did not restore artwork.

The operator corrected the earlier cover report: the Skrillex tracks lacked art.
Four Wuki MP3s imported after startup had embedded 700 × 700 JPEGs. The receiver
reported three unmatched decks and one missing identity, with no track IDs.
The cause remains open in [issue 362](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/362).
Do not count artwork as passed.

The source showed two cards during the final countdown. The operator confirmed the
2027 fireworks without cards on the TV and the automatic return to black. Source frames
at about 4 and 25 seconds after the target showed the celebration. At 34 seconds the
picture was black. DJ Rig reported all layers off. We then revoked text sharing.

## Remaining checks

This run did not cover the show MacBook and Launchpad together, startup recovery,
all stale or ambiguous track cases, sender failure, the venue time zone, splitter,
physical cut, delay or drift. It does not certify a release or a venue setup.
Use the [rehearsal sheet](audience-rehearsal.md) for the venue checks.
