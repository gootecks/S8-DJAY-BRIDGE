---
summary: "Set up DJ Rig audience output, use the S8 controls and recover safely."
type: reference
issues:
  [
    177,
    178,
    179,
    187,
    223,
    249,
    271,
    288,
    298,
    333,
    334,
    335,
    340,
    348,
    352,
    354,
    355,
    356,
    357,
    358,
    362,
    366,
  ]
---

# DJ Rig audience output

These instructions are for DJ Rig, not Kontrol S8 Bridge V1. The **AUDIENCE** page,
independent layers, recovery changes and Now Playing layouts are in source builds,
not the 0.9.2 download. Start in Mac Preview; it does not verify a TV or physical S8.
See the [private build 207 checks](audience-207-validation.md) for what ran on the S8
and Apple TV. The [venue rehearsal](audience-rehearsal.md) is still pending.
Get approval before any S8 output.

<?toc
max-level: 2
?>

- [Output](#output)
- [Panel controls](#panel-controls)
- [Recovery](#recovery)

<?/toc?>

## Output

1. Blank the venue feed at the switcher. Note the DJ audio routing. For a show, open
   DJ Rig in Finder, not through automation. Open **Audience · AirPlay** (**TV** in 0.9.2).
2. In source builds, **Open Displays** in either toolbar opens macOS settings; it
   does not connect or arm. In **System Settings → Displays**, connect or wake the
   receiver and make it an extended display, never a mirror. Keep the Mac as the
   single main display. DJ Rig does not discover AirPlay receivers or connect them for you.
3. While unlocked, select the awake extended display in DJ Rig and choose **Arm display**.
   Source builds arm in black with every layer off. In 0.9.2, choose **Safe / Fallback**
   before arming. Verify black on the actual display before unblanking or adding layers.
4. For a local check, use **Preview on Mac** (**Preview window** in 0.9.2) instead.
   It opens locally in black with all layers off. Use **Close / Stop** before
   selecting and arming an external display. Nothing opens at launch, and
   switching views leaves output running.

Keep controls and diagnostics on the Mac or S8, not the TV. Audience output is
independent of the panels, control assignments and show files. You can play without a TV.

### Layer and audio controls

With output open, use the Mac's **Audience layers** switches or the
[S8 encoders](#panel-controls). Layer controls have no effect while disarmed.
**Visual**, **Countdown** and **Now Playing** are independent. A change on the Mac
or either S8 panel updates the same controls without changing the other layers.

The Mac shows **Off**, **On · Visible** or **On · Not visible**. Now Playing can
also show **On · Generated art** when only its placeholder is on screen.
The S8 shows **OFF**, **ON · VISIBLE** or **ON · HIDDEN**.

| Enabled                 | Picture when Countdown is due and track fields are eligible |
| ----------------------- | ----------------------------------------------------------- |
| None                    | Black; output stays armed                                   |
| Visual                  | Visual alone                                                |
| Countdown               | Countdown on black                                          |
| Now Playing             | Deck cards on black                                         |
| Visual + Countdown      | Countdown over Visual                                       |
| Visual + Now Playing    | Deck cards over Visual                                      |
| Countdown + Now Playing | Countdown and deck cards in separate areas                  |
| All three               | Countdown and deck cards in separate areas over Visual      |

This table shows the regular countdown, not the celebration. The smaller countdown
box and deck cards use matching translucent black backings. The clock does not
reduce the space for deck cards. During the 30-second celebration the cards are
hidden, not switched off. Visual continues underneath if enabled.
When the real countdown or celebration is over, the other layers follow their usual
visibility rules, including the [Now Playing fallback](#track-privacy).

- **Visual.** Pick **Built-in**, **Metal · Aurora** or **Find Syphon** while unlocked.
  Preview only trusted feeds; anything in them can go public. Rename duplicate sources.
  A missing or stalled sender or a Metal failure falls back to Built-in without disarming.
  Changing Countdown, Now Playing or track data does not restart a running Visual feed.
- **Countdown.** In **Schedule settings**, choose the venue zone and measured display
  delay (0–10,000 ms). The cue is local midnight on 1 January 2027, advanced by that delay.
  The countdown shows in the last seven days. An invalid zone, a first entry at least
  two seconds late, or a finished cue leaves this layer hidden. A finished or interrupted
  celebration does not replay. No change to the Mac clock is needed.
- **Rehearse 35 min.** Enable Countdown, arm output and unlock with no cut active.
  Changing Visual or Now Playing does not reset or end the rehearsal. The rehearsal
  ends in black with all layers off after one celebration, **End rehearsal** or display
  loss. End the pass before editing delay, then start a new one.
- **Now Playing.** Only confirmed audible decks with current, permitted fields can
  show cards. See [layouts and privacy](#now-playing-layouts).
- **Audio.** A Mac output warning does not mean djay's routing moved. Refresh the
  saved routing and listen to both master and cue. Arming and layer changes do not
  change these routes. Keep monitoring on the wired S8. The optional
  [AirPlay master send](audience-rehearsal.md#private-master-audio) starts off and needs
  a separate private check. All layers off, Blackout, disarm or display loss stop it.

**Blackout** cuts every layer immediately without changing the switches or stopping
the clock. Changing switches while cut never resumes the picture. **Resume output**
shows only current, eligible content; it cannot re-arm or restore revoked sharing.
Turning all layers off is black, not a cut or a disarm.

With **Performance Lock** on, you can change layers, cut, resume, close output or
revoke text sharing. Unlock to arm, start a rehearsal, grant sharing or change
schedule, layout or other setup. Blank the physical switcher before closing output.

### Now Playing layouts

On the Mac, unlock and open **Audience → Now Playing layout**. Cards stay within
the bottom third of the 16:9 picture, inside the title-safe margins, whether or
not the countdown is visible. Choose a **Layout**:

- **Fixed** keeps A and B as a centered bottom pair, with C and D in the row above.
  Empty slots stay empty.
- **Dominant** centers one large card horizontally in the lower third for the
  strongest eligible deck.
- **Split** sets the left and right columns farther apart, with A and B below C and D.
- **Follow Faders** grows and moves each card inward in its own slot as its channel opens.

Split and Follow Faders keep their slots through solos and changes in rank.
With no current card, Dominant breaks ties in deck order, A through D. It keeps
the current card until a challenger leads by more than five percentage points
of mix weight or the current deck is no longer eligible.

Use djay’s **Default** crossfade curve. Track opacity follows the channel fader
and the assigned crossfader side. **Through** follows the channel alone. The
crossfader can change opacity, eligibility and the dominant deck, but it does not
move or resize a Follow Faders card. Headphone cue or deck motion alone does not count.

DJ Rig remembers the layout on this Mac for the live show revision. Promoting or
restoring a revision loads its own choice. A show without a saved choice opens in
**Fixed**. Field switches last only until you quit DJ Rig. Show files do not store
field switches or permission to share text.

#### Track privacy

Under **Fields to show**, switch **Artwork**, **Title** and **Artist** independently.
All three start on, but do not grant permission. **Show title and artist to the
audience** is separate and starts off. Enabling Now Playing does not grant sharing.
Unlock to start sharing or change the layout or fields. You can turn sharing off
even under Performance Lock.

DJ Rig uses embedded covers from confirmed local recordings, with no network lookup.
A file can have an embedded cover without DJ Rig having a confirmed match for the
live deck. Covers can contain lettering even with sharing off. Turn **Artwork** off
to hide them. If djay omits a repeated artist, the library must confirm it. Deck
letters, musical keys, file details and private status stay off the public picture.

**ON · HIDDEN** on the S8 (or **On · Not visible** on the Mac) means Now Playing
is enabled but no track card is visible. Check whether **Blackout** is active or
the celebration has taken over. Off-air, check that the deck is audible on Main,
has fresh live data, and has at least one eligible field enabled. Cue alone is not
enough.

If text sharing is off and there is no verified cover, there may be no card.
Opting in can show eligible title and artist text, not restore missing covers.
Source builds check [new imports](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/362)
in the background. A cover can appear during playback without a restart or reload.
If two recordings are too similar to tell apart, neither cover appears.

Enable **Visual** to keep it running behind Now Playing. If **Now Playing** and **Artwork**
are on but there's no eligible track content, neutral artwork appears only when neither
Visual nor an active countdown or celebration is visible. That includes a Countdown
that's on but not yet due. The placeholder neither counts as visible Now Playing nor
makes the master send available. With no visible content or placeholder, output is black.

Revoked text, stale or unverified deck data, muted tracks and replaced recordings
do not linger or fade out. **Close / Stop**, sleep or display loss revokes sharing.
Reopening or arming does not restore permission.

#### Compare layouts off-air

1. Keep the venue feed blanked. With output closed, unlock and pick a trusted
   visual source. Open **Preview on Mac**, then enable **Now Playing**.
2. Use test-safe covers and text. Compare layouts with the same mix. Sweep each
   channel and the crossfader separately. Try one deck, off-center blends, ties,
   all four decks and quick cuts. Check card legibility and cover proportions.
3. In Preview, opt in to sharing and try a track without a cover. Switch each field
   and sharing off in turn. Try with Visual both on and off, then mute or stop a deck.
   Check its card disappears without interrupting Visual.
4. Check **Blackout**, then **Resume output**. End with **Close / Stop**. Reopen
   Preview privately to check that text sharing is off. Close Preview when finished.

## Panel controls

The private **AUDIENCE** page is available on either panel. It shows the destination,
armed or cut state, Performance Lock, each layer's enabled and visible state and next steps.
**Mac Preview** is local, not a connected audience display. Entering or leaving the
page does not change the feed. [Linking panels](user-guide.md#follow-or-pin) mirrors
page choices, not deck choices.

Pick **AUDIENCE** in the Mac page menu or use buttons **5** and **8** to cycle:
**COACH**, **DECK**, **BROWSE**, **UP NEXT**, **REQUESTS**, **PARKING**, **AUDIENCE**,
then back to **COACH**. For an approved S8 run, count buttons 1–4 down the left
edge, 5–8 down the right edge, and E1–E4 left to right below each screen.

| Control | On AUDIENCE                     | On other pages     |
| ------- | ------------------------------- | ------------------ |
| 1, 4    | Reserved for Native Instruments | Reserved for NI    |
| 2       | Arm in black / Close / Stop     | COACH              |
| 3       | Blackout / Resume               | DECK               |
| 5       | Previous page                   | Previous page      |
| 6       | BROWSE                          | BROWSE             |
| 7       | UP NEXT (local list)            | UP NEXT            |
| 8       | Next page                       | Next page          |
| E1      | Visual on / off                 | No Audience action |
| E2      | Countdown on / off              | No Audience action |
| E3      | Now Playing on / off            | No Audience action |
| E4      | No Audience action              | No Audience action |

Turn E1, E2 or E3 at least 50 encoder counts in one direction. Clockwise enables
that layer; counterclockwise disables it. Other switches, pages and decks stay put.
Turning an encoder while cut does not resume the feed or grant sharing. Press **3**
to resume. Button **2** arms only the eligible external display already selected
on the Mac; it never opens Mac Preview.

Explicit assignments take priority over these defaults. Only the panel showing
**AUDIENCE** gets Audience defaults. Check the live show before relying on the map;
use the Mac controls if an assignment takes over a control. Lock blocks arming and
setup changes, not layer changes, Blackout, Resume or Close / Stop.

### Legacy Next Up

**AUDIENCE** replaces **NEXT UP** in the cycle only. Saved **NEXT UP** page pins and
choices, explicit Queue page bindings (`queue`) and replay references to `nextUp`
still open offline suggestions. They are not the djay sidebar Queue or the local
**UP NEXT** list (`upNext`). Button **7** still opens the local list. From legacy
**NEXT UP**, **5** takes you to **PARKING** and **8** to **COACH**. For the pending
[#298](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/298) check, use an explicit
`queue` assignment on the right panel rather than cycling forward from Parking.

Generate suggestions offline with djaykit's candidate exporter; the bundled receiver
does not write the file:

```sh
uv run python -m djaykit.candidates --input /path/to/djay.json \
  --output "$HOME/Library/Application Support/DJRig/next-up.json"
```

**NEXT UP** needs one fresh, identified playing deck with a match in the export.
Both panels use that recording's export rank regardless of the deck they show.
The source helps distinguish copies with the same title. Rows mark loaded, played,
unknown and unavailable. Reasons appear only when known: **After ×N**, sound
similarity, key step and intro bars.

Each panel keeps its own highlight by recording when ranks change. Switching the
reference clears past suggestions. Without a match, the page shows a status instead
of rows. Candidates cannot be added to local lists, sent to djay or loaded here.

## Recovery

### Visual stalls or Arm display is unavailable

A stalled sender can fall back to Built-in while the display is still armed. Cut to
black as needed, then adjust layers or use **Close / Stop**. A track ending
around the stall does not establish an AirPlay fault. Keep the feed blanked if the
status or picture does not match what you expect.

If the display drops, blank it at the switcher. DJ Rig blanks and closes the window,
revokes sharing, turns off the layers and clears the lost selection rather than
moving output to the Mac. Reconnect or wake the receiver in Displays, confirm it
is extended and select it again in DJ Rig. Reconnect never picks a replacement or
arms it. Verify black after explicit re-arm before enabling any layer.

If **Arm display** stays disabled, follow the reason in the private Mac pane or
on **AUDIENCE**. Close any open output or preview, then unlock if prompted. If the
selection is unavailable, select an eligible target again. Turn off mirroring, wake
the display, or set the Mac as the single main display when the layout is unclear.
If the window did not open, check Displays on the Mac before trying again.
Do not restart the S8 or change audio routes to clear this gate.

### Deck state unknown after reopening DJ Rig

With djay still open, use **Live** and compare A–D with djay. Browse may still work;
it does not prove fresh OSC telemetry, a known load or a successful protected load.
In the private **Deck titles** section, check each deck for a missing or stale frame,
unknown load or missing title. Verified live data can repopulate each side without
a reload, eject or restart of djay. Missing state does not mean empty or stopped.
Check the OSC settings after the set rather than interrupting playback.

**Recover track titles** gives the reason when a refresh would be unsafe or unavailable.
Do not restart OSC while any deck is playing or you cannot confirm all four deck
states. Off-air, check that A–D are stopped or empty in djay, including hidden decks.
Stop the S8, unlock, then use **Refresh titles… → All stopped — refresh** only if
it is offered.

A connected receiver with no deck frames can offer manual refresh. If only some
decks have sent frames, or the data is stale, wait for fresh data on all four decks.
The refresh briefly interrupts data for all decks. Verify fresh titles and see
[live deck data setup](app.md#connect-live-deck-data) if recovery is blocked.

**Track Titles → Automatically refresh missing titles at startup** is off by default.
Off-air, it requires Live, DJ Rig's receiver, the S8 stopped and Performance Lock off.
It checks A–D for 30 seconds and may wait for Controller Editor to quit and djay or
DJ Rig to come to the front. Playback cancels it. The decks are rechecked before OSC
is restarted.

Open **Session Details** in the sidebar or with the bottom button. It covers all
four decks. The gap shows time between samples, not audience display delay.

### Private diagnostic evidence

Keep the test off-air. Record the installed DJ Rig build and UTC times for Close / Stop,
loss, reconnect, reselection and re-arm. Note the lock, lifecycle, display mode and arm
reason. Compare a silent or exited Visual sender with a display disconnect separately.
The [run log reference](app.md#audience-output-178) explains the arm gate and Visual
records. Do not infer a receiver failure from a stalled sender or a crash from a missing
termination marker.

For a relaunch, distinguish missing or stale per-deck data from a display recovery
problem. Record which deck letters recovered, the observed states in djay and whether
refresh was refused, before and after re-arming or starting the S8. Share only redacted
status evidence privately; omit track, artist, library, display and source details.
For an unexpected exit, compare the private DJ Rig run log time to launchd in UTC:

```sh
/usr/bin/log show --last 1h --info --timezone UTC --predicate 'process == "launchd" AND
  subsystem CONTAINS "com.gootecks.dj-rig" AND eventMessage CONTAINS "exited due"'
```
