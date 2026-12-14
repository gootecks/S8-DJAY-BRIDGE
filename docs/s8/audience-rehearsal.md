---
summary: "Rehearsal and safety plan for one wireless feed from a Mac to a venue TV splitter, with an untested measurements table."
type: procedure
issues: [178, 181, 187]
---

# Audience feed rehearsal (#187)

This plan checks one wireless feed from the Mac to the venue splitter before a show. It
covers the audience window of [DJ Rig](app.md#audience-output-178), not the S8. Nothing
here has been run: every measurement below is untested, and no result may be filled in
from memory or from a log. Do not depend on video to perform.

## Scope and assumptions

- One receiver, one feed. Test a compatible AirPlay receiver first and an Apple TV as the
  alternative. Do not assume two AirPlay endpoints work at once.
- HDMI from the Mac is a fallback only if the venue can feasibly take it.
- The separate projector is deferred until the countdown has passed. Only the TV feed is
  in scope.
- The physical switcher or splitter blanks the feed. It is the first and last safeguard,
  because a closed Mac window can expose the desktop.
- DJ Rig does not discover or choose an AirPlay receiver. You set it up in macOS
  Displays. The operator makes the receiver a separate extended display, never a
  mirror of the laptop.
- DJ Rig never changes the audio route. Audio goes to the venue by the route you already
  use, and the rehearsal records it without changing it.

## Safety rules

1. Rehearse with the real receiver, the real splitter input and the show Mac, at the
   venue if possible, before doors open. A rehearsal at the gig is not a substitute.
2. The Mac's primary display stays the laptop panel. Never move the menu bar, Dock or DJ
   Rig onto the receiver.
3. Choose the audience display from the **Audience** sheet only when macOS lists it as a
   separate display. If it is mirrored or ambiguous, DJ Rig refuses it. Fix it in
   macOS Displays; do not work around the refusal.
4. Blank the feed at the physical switcher before enabling the Mac display, before
   closing or stopping output, and on any loss. A closed window can expose the desktop.
   Unblank only after the display is armed in Blackout and the picture is checked.
   Keep **Blackout** one click away for the whole show.
5. Show only public scenes. Now Playing shows nothing until you turn on the private
   opt-in to share titles and artists, and then only a fresh, confirmed, playing track.
   Disarming or losing the display revokes the opt-in.
6. If the receiver drops, blank at the switcher at once. DJ Rig blanks and closes the
   audience window and does not reconnect on its own. Reconnect in macOS, then arm the
   display again on purpose, with the switcher still blank.
7. If anything looks wrong, cut to Blackout, then Stop. The Performance Lock blocks
   arming and schedule changes but not Blackout, Resume or Stop. Music continues; none of
   this touches the decks.

## Before the rehearsal

1. Use the build under test and note its version and build number.
2. Set the schedule time zone to the venue's and the latency to 0 ms. Keep the mode on
   Blackout until the measurements below are taken. Schedule changes need the lock off.
3. In macOS Displays, confirm the receiver is a separate display and not mirroring.
   Record the receiver model, firmware, output resolution and refresh rate.
4. Note the audio route currently in use. Do not change it.
5. Use a second person or a camera that can see both the laptop and the TV, with a
   stopwatch or a visible clock for the delay measurements.

## Procedure

Run each step in order. Write the result on paper or in the table below as it happens.

1. **Windowed preview first.** Choose **Preview window** with no display. Confirm the
   sheet says it is a preview window on this Mac and not the audience output, then stop
   it. Nothing here reaches the TV.
2. **Compatibility.** With the switcher blank, connect the receiver in macOS Displays as
   an extended display. Open the Audience sheet and confirm it appears as a destination.
   Arm the display on it in Blackout, then unblank the switcher. Record whether the
   window filled the screen with no title, chrome, desktop, menu bar or Dock visible.
3. **Scenes.** On the receiver, step through Blackout, Countdown, Now Playing and Visual.
   Record any scene that is clipped, unreadable from the room or shows anything private.
4. **Visible delay.** The real target is local midnight on 1 January 2027 and the real
   countdown number shows only in the last 7 days. Earlier, use the private
   **Rehearse 35 min** button: from the armed state in countdown mode it time-shifts the
   countdown without changing the Mac clock. It ends black after one celebration, on
   display loss or on cancel, and is refused while the Performance Lock is on. Film the
   laptop and the TV together and compare the countdown number and the celebration
   at several moments. Blackout and Resume timing can be compared the same way.
5. **Latency setting.** Enter the measured average, 0 to 10000 ms, as the latency in the
   schedule and apply it. A positive delay advances the cue by that amount. After
   adjusting it, **Start over** explicitly with **Rehearse 35 min** and re-measure.
6. **Drift.** Run one full **Rehearse 35 min** pass and compare the delay near the start
   with the delay near the celebration. Record whether it changes over time.
7. **Audio routing.** Record which output carries music to the venue, whether the
   receiver also carries audio, and whether audio and picture drift apart. Record only
   what you observe.
8. **Manual cut.** Choose Blackout during a scene and time how long the TV takes to go
   black, then Resume. Repeat during a **Rehearse 35 min** pass.
9. **Disconnect.** Blank at the switcher, then cut the receiver's power or Wi-Fi once and
   restore it. Record whether DJ Rig blanked and closed, whether the laptop stayed intact
   and whether anything moved to the primary display, and whether Now Playing sharing was
   revoked.
   Arm the display again on purpose and record how long it took.
10. **Other Mac events.** Put the Mac to sleep and wake it, then change display
    arrangement. Record the result of each. Do not repeat a failing step during a show.
11. **Rollover.** The real target is local midnight on 1 January 2027. Use a
    **Rehearse 35 min** pass to see one celebration and the return to black without
    changing the Mac clock. Never change that clock. The real midnight stays untested
    until it has happened.

Stop the rehearsal at the first unsafe result: private data on the TV, a window on the
primary display or a loss of control. Do not retry until the cause is understood.

## Measurements (untested)

Replace `untested` only with a dated observation, including the measured values.

| Item                                   | Dated observation |
| -------------------------------------- | ----------------- |
| Receiver model and firmware            | untested          |
| Separate display (not mirrored)        | untested          |
| Full-screen, no chrome or desktop      | untested          |
| Windowed preview labelled              | untested          |
| Scenes readable and public only        | untested          |
| Visible delay, mean and range (ms)     | untested          |
| Drift over 30 minutes                  | untested          |
| Audio route and picture offset         | untested          |
| Manual Blackout cut time               | untested          |
| Disconnect: blank, close, no migration | untested          |
| Reopen after disconnect (seconds)      | untested          |
| Sleep and wake                         | untested          |
| Rollover: one celebration              | untested          |
| Apple TV alternative tried             | untested          |
| HDMI fallback feasible                 | untested          |
| Projector                              | deferred          |

## After the rehearsal

Attach the filled table to [#187](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/187).
An item stays untested until someone observed it. If the TV feed fails any safety rule
above, plan the show without it: the countdown can run from the laptop and the rest of
DJ Rig does not need video.
