---
summary: "Rehearsal and safety plan for one wireless feed from a Mac to a venue TV splitter, with an untested measurements table."
type: procedure
issues: [178, 181, 187, 337, 340]
---

# Audience feed rehearsal (#187)

This plan checks one wireless feed from the Mac to the venue splitter before a show.
It covers [DJ Rig's audience output](app.md#audience-output-178), independent of the
S8. The 0.9.2 release does not qualify the venue feed. Every measurement below is
untested; record only what you observe on the venue setup. Do not depend on video to perform.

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
- Keep the venue on the existing wired audio route. The optional master send in
  source builds is for a separate private check, not this venue rehearsal.
  Keep it off here. Do not rely on a wireless receiver for monitoring.

## Private master audio

In source builds on macOS 14.2 or later, test **Send master audio via AirPlay**
on a private display before considering it for a show. The send starts off.

1. Keep Mac output and sound effects on the built-in speakers. Check again after
   reconnecting: macOS can switch back to the TV and expose Finder previews.
2. In djay use the S8 at 48 kHz with internal mixing, Main on 1–2 and Cue on 3–4.
   Check both live outputs by ear. If the saved routes show **Unknown**, allow
   DJ Rig to read djay’s data when macOS asks, then choose **Refresh audio**.
3. Arm the extended AirPlay display. Choose **Visual**, unlock and start the send.
   Confirm the routes and allow system audio capture if asked. The S8 exposes
   four channels together. DJ Rig sends only the first pair and saves no audio.
   Stop before changing assignments: saved settings cannot prove the live mix.
4. Keep monitoring on the wired S8. Check a private cue stays off the TV, then
   mix between two tracks. The sender estimate does not measure TV delay.
5. Blackout or stopping the display stops the send. Buffered sound may still play.
   Reconnecting never restarts audio. Check both routes before starting again.

## Safety rules

1. Rehearse with the real receiver, the real splitter input and the show Mac, at the
   venue if possible, before doors open. A rehearsal at the gig is not a substitute.
2. The Mac's primary display stays the laptop panel. Never move the menu bar, Dock or DJ
   Rig onto the receiver.
3. Choose the display in **Audience** only when macOS lists it as a
   separate display. If it is mirrored or ambiguous, DJ Rig refuses it. Fix it in
   macOS Displays; do not work around the refusal.
4. Blank the feed at the physical switcher before enabling the Mac display, before
   closing or stopping output, and on any loss. A closed window can expose the desktop.
   Unblank only after arming in **Black** and checking the picture.
   Keep **Blackout** one click away for the whole show.
5. Show only public scenes. In source builds, **Now Playing** can show embedded
   cover art from a resolved local recording even when **Show title and artist to the
   audience** is off. That switch controls separate text only, not lettering printed
   on the cover. Preview the cover privately before opening the feed. If the cover
   isn't suitable, choose another scene or use **Blackout**. **Close / Stop** or
   display loss revokes the opt-in.
6. If the receiver drops, blank at the switcher at once. DJ Rig blanks and closes the
   audience window and does not reconnect on its own. Reconnect in macOS, then arm the
   display again on purpose, with the switcher still blank.
7. If anything looks wrong, blank at the switcher, choose **Blackout**, then **Close / Stop**.
   Performance Lock blocks arming and schedule changes but not Blackout, **Resume scene**
   or **Close / Stop**. These audience controls do not touch the decks.

## Before the rehearsal

1. Note the build under test: version, build number and release or commit.
2. Unlock to set the schedule time zone to the venue's and the latency to 0 ms.
   Use **Safe / Fallback** to select black before arming. A manual **Blackout** cut is
   different: it overrides the scene while armed and is cleared by arming.
3. In macOS Displays, confirm the receiver is a separate display and not mirroring.
   Record the receiver model, firmware, output resolution and refresh rate.
4. Note the audio route currently in use. Do not change it.
5. Use a second person or a camera that can see both the laptop and the TV, with a
   stopwatch or a visible clock for the delay measurements.

## Procedure

Run each step in order. Write the result on paper or in the table below as it happens.

1. **Windowed preview first.** With the switcher blank, choose **Preview on Mac**
   (**Preview window** in 0.9.2).
   Confirm the label says it is a Mac preview, not audience output. For source builds,
   run the [private Now Playing checks](#private-now-playing-checks). If testing a
   Visual source, check it in preview before going public. Choose **Close / Stop**.
2. **Compatibility.** With the switcher blank, connect the receiver in macOS Displays
   as an extended display. In **Audience**, select it, choose **Safe / Fallback** and
   **Arm display**. Check black on the armed destination before unblanking. Record
   whether the window fills the screen without desktop, chrome, menu bar or Dock.
3. **Scenes.** On the receiver, step through Black, Countdown, Now Playing and Visual.
   Verify title sharing is off unless opted in for this check. Record any clipped,
   unreadable or private content. Do not score an unseen source or scene.
4. **Visible delay.** The real target is local midnight on 1 January 2027 and the real
   countdown number shows only in the last 7 days. Earlier, use the private
   **Rehearse 35 min** button: with output armed, unlocked and no manual cut active,
   it switches to a rehearsal countdown without changing the Mac clock. It ends black
   after one celebration, display loss or **End rehearsal**. Film the
   laptop and the TV together and compare the countdown number and the celebration
   at several moments. Blackout and Resume timing can be compared the same way.
5. **Latency setting.** Enter the measured average, 0 to 10000 ms, as the latency in the
   schedule and apply it. A positive delay advances the cue by that amount. End
   the current rehearsal before editing, then start a new **Rehearse 35 min** and re-measure.
6. **Drift.** Run one full **Rehearse 35 min** pass and compare the delay near the start
   with the delay near the celebration. Record whether it changes over time.
7. **Audio routing.** Record which output carries music to the venue, whether the
   receiver also carries audio, and whether audio and picture drift apart. Record only
   what you observe.
8. **Manual cut.** Choose **Blackout** during a scene and time how long the TV takes
   to go black, then choose **Resume scene**. Repeat during a **Rehearse 35 min** pass.
9. **Disconnect.** Blank at the switcher and turn on Now Playing title sharing.
   Cut the receiver's power or Wi-Fi once and restore it. Record whether DJ Rig
   blanked and closed, whether the laptop stayed intact, whether anything moved to the
   primary display and whether title sharing was revoked.
   With the switcher still blank, reselect the safe destination and arm it again on
   purpose. Record how long it took. **Resume scene** does not rearm.
10. **Other Mac events.** Put the Mac to sleep and wake it, then change display
    arrangement, with the switcher blank for each change. Record the results; do not
    repeat a failing step during a show.
11. **Rollover.** The real target is local midnight on 1 January 2027. Use a
    **Rehearse 35 min** pass to see one celebration and the return to black without
    changing the Mac clock. Never change that clock. The real midnight stays untested
    until it has happened.

Stop the rehearsal at the first unsafe result: private data on the TV, a window on the
primary display or a loss of control. Do not retry until the cause is understood.

## Private Now Playing checks

Use **Preview on Mac** and select **Now Playing**, with the physical feed blanked.
Pick two distinct local recordings with test-safe embedded covers and one without.

1. With sharing off, play one covered track with its channel fader up and the
   crossfader centered. Confirm djaykit Coach reports that deck audible and its data
   is fresh. Expect its cover, but no separate title or artist. Play the second
   track in headphones with its channel fader down; it must not replace the first.
2. Turn sharing on, then off. The separate title and artist should appear, then
   disappear immediately, with the cover unchanged. Note any lettering on the cover.
3. Turn sharing on again. Raise the second channel fader until both decks are
   audible. Expect neutral generated artwork and no text. Lower the first channel
   fader; when only the second deck is fresh and audible, expect only its cover and text.
4. With only the second track routed to master and the physical feed still blanked,
   stop djay's OSC sender long enough for the deck data to go stale. Expect neutral
   generated artwork without the previous cover or text. Restart the OSC sender.
   Deck motion alone must not restore them. Wait for fresh deck and Coach data.
5. Leave the mixer and stems alone. Load the track without a cover on the same
   deck and play it. With sharing on, expect generated artwork with its current
   title and artist. Try two tracks by the same artist, then a different artist.
   If djay skips the repeated name, expect it only with a clear library match.
   Check that no old cover or wrong artist remains.
6. Choose **Close / Stop**. Reopen the preview and confirm sharing is off. For the
   armed display, also confirm revocation after loss in the disconnect step.

## Measurements (untested)

Replace `untested` only with a dated observation, including the measured values.

| Item                                   | Dated observation |
| -------------------------------------- | ----------------- |
| Receiver model and firmware            | untested          |
| Separate display (not mirrored)        | untested          |
| Full-screen, no chrome or desktop      | untested          |
| Windowed preview labelled              | untested          |
| Scenes readable and public only        | untested          |
| Now Playing cover, text and revocation | untested          |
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

Blank the switcher first, then choose **Close / Stop**. Confirm the public output
is disarmed and title sharing is off. Attach the filled table to
[#187](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/187). An item stays untested
until observed. If the TV feed fails a safety rule, plan the show without it:
the countdown can run on the laptop and DJ Rig does not need video.
