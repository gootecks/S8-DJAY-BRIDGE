---
summary: "Set up DJ Rig audience output, use the S8 controls and recover safely."
type: reference
issues:
  [177, 178, 179, 187, 223, 249, 271, 288, 298, 333, 334, 335, 340, 348, 352, 354, 355, 356, 357]
---

# DJ Rig audience output

These instructions are for DJ Rig, not Kontrol S8 Bridge V1. The **AUDIENCE** operator
page, recovery changes and Now Playing layouts are in source builds, not the 0.9.2
download. Check the new layouts in Mac Preview only. The
[private TV rehearsal](audience-rehearsal.md) is pending for these changes.
Mac Preview does not verify a TV or physical S8. Get approval before sending output to the S8.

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
   Source builds arm in black, regardless of the previous scene. In 0.9.2, choose
   **Safe / Fallback** before arming. Verify black on the actual display before
   unblanking the feed or choosing a scene.
4. For a local check, use **Preview on Mac** (**Preview window** in 0.9.2) instead.
   It does not arm a TV. Use **Close / Stop** before selecting and arming an external
   display. Nothing opens at launch, and switching views leaves output running.

Keep controls and diagnostics on the Mac or S8, not the TV. Audience output is
independent of the panels, control assignments and show files. You can play without a TV.

### Scene and audio controls

- **Blackout** overrides every scene while the clock runs. **Resume scene** returns to
  the selected scene using current permissions and deck data. **Safe / Fallback** selects
  **Black** instead. These controls and **Close / Stop** work under Performance Lock.
  Unlock to arm or edit the schedule. Blank at the switcher before closing.
- **Visual.** Pick **Built-in**, **Metal · Aurora** or **Find Syphon** before arming.
  Preview only trusted feeds privately; anything in the feed can go public. Rename
  duplicate sources. Stalls or Metal failures fall back to built-in art.
- **Countdown.** Use **Schedule settings** for the venue time zone and display delay.
  At local midnight on 1 January 2027 it celebrates once, then goes black. An invalid
  time zone gives black. Select Countdown for **Rehearse 35 min** on an armed, unlocked
  display without blackout. The Mac clock is unchanged. The rehearsal ends black
  after one celebration, display loss or cancellation. Start a new rehearsal after delay edits.
- **Now Playing (source builds).** See [layouts and privacy](#now-playing-layouts).
  These settings do not change djay’s mix or audio routing.
- **Audio (source builds).** A Mac output warning does not mean djay's routing moved.
  Refresh the saved routing and listen to both master and cue. DJ Rig does not
  change either route when arming or switching scenes. Keep monitoring on the wired S8.
  The optional [AirPlay master send](audience-rehearsal.md#private-master-audio) is off
  by default and needs a separate private check.

### Now Playing layouts

On the Mac, unlock and open **Audience → Now Playing layout**. Choose a **Layout**:

- **Fixed** keeps four slots: A and B above C and D, with empty slots left alone.
- **Dominant** centers one large card for the strongest eligible deck.
- **Split** keeps left and right columns: A and B near center, C and D below.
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
**Fixed**. The backdrop and field switches last only until you quit DJ Rig.
They are not saved in show files, and neither is permission to share text.

#### Track privacy and backdrop

Under **Fields to show**, switch **Artwork**, **Title** and **Artist** independently.
All three start on, but do not grant permission. **Show title and artist to the
audience** is separate and starts off. Unlock to start sharing or change the
layout, backdrop or fields. You can turn sharing off even under Performance Lock.

DJ Rig uses embedded covers from confirmed local recordings, with no network lookup.
Covers can contain lettering even with sharing off. Turn **Artwork** off to hide
them. Shared text can appear without a cover. If djay omits a repeated artist, the
library must confirm it. Deck letters, musical keys, file details and private
status stay off the public picture.

**Visual backdrop** starts off. Turn it on to keep the chosen visual running behind
Now Playing even when no track can be shown. With the backdrop off and no eligible
track, DJ Rig shows neutral artwork if **Artwork** is on, or black if it is off.
If the field switches hide everything on an eligible track, the picture is also black
without a backdrop. **Visual** shows the visual alone. **Countdown** and its
celebration are separate from both scenes.

Revoked text, stale or unverified deck data, muted tracks and replaced recordings
do not linger or fade out. **Close / Stop**, sleep or display loss revokes sharing.
Reopening or arming does not restore permission. Recheck the field switches and
backdrop before selecting Now Playing again.

#### Compare layouts off-air

1. Keep the venue feed blanked. With output closed, unlock and pick a trusted
   visual source. Open **Preview on Mac**, then select **Now Playing**.
2. Use test-safe covers and text. Compare layouts with the same mix. Sweep each
   channel and the crossfader separately. Try one deck, off-center blends, ties,
   all four decks and quick cuts. Check card legibility and cover proportions.
3. In Preview, opt in to sharing and try a track without a cover. Switch each field
   and sharing off in turn. Try both backdrop settings, then mute or stop a deck.
   Check its card disappears without taking the backdrop with it.
4. Check **Blackout**, then **Resume scene**. End with **Close / Stop**. Reopen
   Preview privately to check that text sharing is off. Close Preview when finished.

## Panel controls

The private **AUDIENCE** page is available on either panel. It shows the destination,
armed or cut state, Performance Lock, the selected scene and what to do next.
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
| E1      | Visual                          | No Audience action |
| E2      | Countdown                       | No Audience action |
| E3      | Now Playing                     | No Audience action |
| E4      | No Audience action              | No Audience action |

Turn E1, E2 or E3 at least 50 encoder counts in one direction. Clockwise selects
the scene; counterclockwise turns it off if it is selected. Turning an encoder while
cut does not resume the feed or grant sharing. Press **3** to resume. Button **2**
arms only the eligible external display already selected on the Mac; it never opens
Mac Preview.

Explicit assignments take priority over these defaults. Only the panel showing
**AUDIENCE** gets Audience defaults. Check the live show before relying on the map;
use the Mac controls if an assignment takes over a button. Lock blocks arming and
setup changes, not scene selection, Blackout, Resume or Close / Stop.

### Legacy Next Up

**AUDIENCE** replaces **NEXT UP** in the cycle only. Saved **NEXT UP** page pins and
choices, explicit Queue page bindings (`queue`) and replay references to `nextUp`
still open offline suggestions. They are not the djay sidebar Queue or the local
**UP NEXT** list (`upNext`). Button **7** still opens the local list. From legacy
**NEXT UP**, **5** takes you to **PARKING** and **8** to **COACH**.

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
black as needed, then select another scene or use **Close / Stop**. A track ending
around the stall does not establish an AirPlay fault. Keep the feed blanked if the
status or picture does not match what you expect.

If the display drops, blank it at the switcher. DJ Rig blanks and closes the window,
revokes sharing and clears the lost selection rather than moving output to the Mac.
Reconnect or wake the receiver in Displays, confirm it is extended and select it
again in DJ Rig. Reconnect never picks a replacement or arms it. Verify black again
before choosing a scene; **Resume scene** cannot re-arm.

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
