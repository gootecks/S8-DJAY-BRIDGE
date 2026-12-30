Kontrol S8 kit (V1 rollback), built from commit @COMMIT@
https://github.com/gootecks/S8-DJAY-BRIDGE

This Terminal launcher is not DJ Rig. For DJ Rig setup, see the user guide
in the repository. Never run both kits or apps as S8 owners at once.

The kit runs the Kontrol S8 with djay Pro through the bridge: MIDI, LEDs and
both panels. It needs an Apple Silicon Mac with djay Pro and the Native
Instruments software for the S8, but no build tools.

While it runs, NIHardwareAgent is stopped. The usual S8 setup (Controller
Editor template and its djay mapping) is off until you stop the kit with
Ctrl-C. Wait for NIHardwareAgent to return before reopening Controller Editor
and verifying the normal template and lights.

FIRST TIME

1. Unzip, then open Terminal and run these two lines. The first moves the
   kit out of Downloads; the second removes the quarantine mark that AirDrop
   and downloads add. These kit programs are signed ad hoc, not notarized.

       mv ~/Downloads/"@KIT@" ~/
       xattr -dr com.apple.quarantine ~/"@KIT@"

2. Open djay Pro. With NIHardwareAgent running, open Controller Editor,
   connect the S8, and confirm the normal labels on both panels. Save any
   changes and quit Controller Editor normally (Command-Q) before starting
   the kit. Keep it closed until the kit confirms NIHardwareAgent is back.

3. Start the kit from Terminal:

       ~/"@KIT@"/"Start S8.command"

   - Choose Default (Return) or Evan (e). The first start with that layout
     copies its mapping into djay's mapping folder and asks you to restart
     djay Pro. It never overwrites a mapping.
   - macOS asks for Accessibility access for Terminal. Allow it in System
     Settings > Privacy & Security > Accessibility, then start again.
   - If macOS asks whether Terminal may access data from other apps, allow
     it: the deck page reads djay's track analysis.

4. Answer the questions about deck LEDs and the deck page. When the bridge
   runs, choose Settings > MIDI in djay Pro, then device "Kontrol S8 MIDI
   Full" and the matching mapping: "@MAPPING@" for Default or
   "Kontrol S8 Bridge Evan r5" for Evan. Match the launcher choice every time.

   In Evan r5, CAPTURE sets the downbeat on A as well as B. It does nothing
   on C or D. The kit asks before moving your old Evan file to
   ~/Music/djay/Kontrol S8 Bridge old/. To roll back, quit djay, swap r5 for
   your backup, reopen djay and select Evan r4 with the previous kit.
   Keep only one version in djay's mapping folder: both share a mapping ID.

EVERY TIME

Open djay Pro and repeat the safe Controller Editor handoff in step 2,
then start "Start S8.command". Stop with Ctrl-C. Once the launcher confirms
NIHardwareAgent is back, reopen Controller Editor and check the labels,
lights and deck selection on both sides before relying on the usual setup.

IF SOMETHING IS WRONG

- Press Ctrl-C and wait for the launcher to confirm NIHardwareAgent recovery.
- If the S8 is unexpectedly dark or asks for MIDI mode, stop the kit. Do
  not change modes. Reopen Controller Editor only after NIHardwareAgent is
  back, then verify the normal labels and controls before retrying.
- The launcher verifies its private backup byte for byte before stopping
  NIHardwareAgent. After stopping it and during recovery, only valid changes
  to saved control values or active deck page positions are allowed. If the
  launcher reports another change to your Controller Editor configuration,
  keep Controller Editor closed and compare the private backup it names
  before retrying. The kit does not replace your configuration or edit the
  backup.
- Stop with Ctrl-C, not by closing the Terminal window.
- Each run writes a log into the kit's "logs" folder.

KNOWN LIMITS

- Both layouts use the bridge, not Controller Editor's MIDI addresses.
- With Deck LEDs on, the mapping provides mixer CUE LED feedback. The
  bridge does not drive the VU meters or the other mixer lights.
- Display buttons 1 and 4 do nothing while the kit runs.
- Deck LEDs and panels in one run were not yet checked on the S8 when this
  kit was built; each was checked alone.
