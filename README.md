# Kontrol S8 and S4 MK3 HID-MIDI Bridge for djay Pro

Use the Native Instruments **Traktor Kontrol S8** with djay Pro on macOS. The bridge
maps S8 controls to djay and drives deck LEDs and both screens. This is the
[gootecks fork](https://github.com/gootecks/S8-DJAY-BRIDGE) of
[jtoronto/S4MK3-HID-MIDI-BRIDGE](https://github.com/jtoronto/S4MK3-HID-MIDI-BRIDGE), which
does the same for the Traktor Kontrol S4 MK3. The S4 MK3 support from upstream is kept
unchanged and described [further down](#kontrol-s4-mk3).

- **[S8 user guide](docs/s8/user-guide.md):** setup, controls, screens and LEDs.
- **[S8 app guide](docs/s8/app.md):** installation, source builds, signing and recovery.
- **[S8 notes](docs/s8/README.md)**, the [changelog](CHANGELOG.md) and the
  [index of every document](INDEX.md).

## Kontrol S8 with djay

### DJ Rig V2 (preview download)

Download `DJ.Rig.0.9.2.d606576.zip` from
**[DJ Rig 0.9.2 (build 186)](https://github.com/gootecks/S8-DJAY-BRIDGE/releases/tag/dj-rig-v0.9.2)**.
It is an Apple Silicon app signed with Apple Development, not Developer ID, and is not
notarized. If macOS blocks the first launch, follow the
[installation guide](docs/s8/app.md#build-transfer-and-open-dj-rig) for a trusted download.

DJ Rig combines a live deck monitor, independent S8 panel layouts, Coach, protected Browse
loading and separate audience output. Try the offline example on the Mac without starting
the S8. For controller use, follow the [DJ Rig setup](docs/s8/user-guide.md#trying-dj-rig).
Save and quit Controller Editor before starting the bridge. After Stop, wait for
NIHardwareAgent to return, then reopen Controller Editor to restore and verify the S8
template and lights. Never run V1 and DJ Rig on the S8 at the same time.

**Keep V1 and your working mapping for sets and rollback.** The 0.9.2 Browse recovery
display has been checked on the Mac, not on the physical S8. See the
[S8 status](docs/s8/README.md#status) for what has been verified and what is still open.

### Kontrol S8 Bridge V1 (build from source)

V1 is the `Kontrol S8 Bridge.app` menu-bar app. There is no separate V1 download.

- **Controls:** the bridge reads the S8 over USB and translates its buttons, pads,
  encoders, faders, knobs and touchstrips to MIDI on the virtual port
  `Kontrol S8 MIDI Full`. A generated djay mapping assigns them: transport, loops, hot
  cues, Slicer, sampler, FX units, browsing and the mixer.
  [The S8 mapping](docs/s8/mapping.md) lists every control.
- **Two layouts:** the default layout, and an opt-in layout that follows Evan's
  Controller Editor mapping ([Evan's layout](docs/s8/mapping-evan.md)). The app installs
  both and the menu chooses one.
- **Screen buttons and encoders:** the buttons and encoders beside the two screens switch
  djay's sidebar tabs and move its selection
  ([display buttons](docs/s8/display-buttons.md)).
- **Screens:** the left screen shows the list of djay's open sidebar tab. The right
  screen shows the selected track or one deck: title, artist, BPM, key, time, waveform
  and cue points in their djay colours ([panel views](docs/s8/panel-views.md),
  [deck pages](docs/s8/deck-pages.md)).
- **LEDs:** the deck buttons, pads, touchstrips and the mixer CUE buttons follow djay.
  VU meters and the other mixer LEDs do not yet
  ([LED feedback](docs/s8/mapping.md#led-feedback)).
- **Known limits:** touchstrips register broad scrubbing only and booth output is not
  checked ([validation record](docs/s8/translator-validation.md)). Default CAPTURE had
  no visible result in that check; [Evan r5](docs/s8/mapping-evan.md#capture) sets the
  downbeat on A or B on an editable grid.

#### What you need for V1

- An Apple Silicon Mac with macOS 12 or later.
- The S8 connected by USB, Native Instruments Controller Editor installed.
- djay Pro with PRO access, which custom MIDI mappings need.
- To build: this repository, Xcode and [mise](https://mise.jdx.dev) for the pinned Rust
  toolchain.

#### Build and run V1

1. Run `mise run s8:app`. It writes `Kontrol S8 Bridge.app` and a zip under `dist/`,
   signed with the best certificate found (Developer ID, then Apple Development, then ad
   hoc). Copy the zip to the Mac you play on if that is another one.
2. Without a Developer ID signature, clear the quarantine once on that Mac:
   `xattr -dr com.apple.quarantine "/Applications/Kontrol S8 Bridge.app"`, or use Open
   Anyway in Privacy & Security.
3. Open djay Pro and follow the [safe S8 handoff](docs/s8/user-guide.md#safe-s8-handoff).
   Check both S8 panels with Controller Editor and NIHardwareAgent running, then save and
   quit Controller Editor normally. Open the bridge app and choose Start in its menu.
   The first start asks for Accessibility access. The app installs its mappings without
   overwriting and restores NIHardwareAgent on Stop, Quit or the next launch after a
   crash. Keep Controller Editor closed until the agent is back, then reopen it and
   check the template, lights and deck selectors before going back to the NI setup.
4. In djay's MIDI settings, choose `Kontrol S8 MIDI Full` and the mapping the app's menu
   names.

The first control you move after start only synchronises positions. Master, booth and
headphone audio stay on the S8's own hardware. Developers can run the bridge from
Terminal with `mise run s8:midi`.

### How it works

![Architecture of the bridge and the S8 tools](docs/s8/images/architecture.png)

Both controllers share one Rust bridge binary, with a device profile for each. The S8
profile and the Swift S8 tools are this fork's work. The diagram shows **V1** and its
`S8Host` path; DJ Rig reuses the S8 driver but
[gets live deck data from djaykit](docs/s8/app.md#connect-live-deck-data). The picture is
exported from [architecture.html](docs/s8/images/architecture.html).

The V1 Swift tools reach djay through three modules, "djay access" in the picture:

- `DjayDecks` reads the decks through Accessibility: title, artist, BPM, key, time and
  play state, with each track's waveform, beats and cue points. It builds on
  djay-pro-bridge.
- `DjaySidebar` reads djay's sidebar through Accessibility, switches its tabs and moves
  the selection. It was written for this fork.
- `DjayLibrary` reads a copy of djay's library database and never writes the live one.
  Its decoder is a port of djaykit's.

### What this fork adds

Built on top of upstream. The linked notes describe what was checked and what remains
open:

- **Device profiles:** a seam in the bridge so one binary serves the S4 MK3 and the S8,
  with S4 MK3 behaviour unchanged.
- **S8 input:** read-only HID decoding of every S8 control, with corrections to the Encdr
  descriptor taken from captured reports ([hardware notes](docs/s8/hardware-notes.md),
  [input capture](docs/s8/input-capture.md)).
- **Control catalog and mapping:** one catalog of every S8 MIDI address, read by both the
  translator and the generated djay mapping, including touchstrip ownership and pad modes.
- **Screens:** the S8's two screens driven over USB without Native Instruments software,
  from the first frame to live library and deck pages with waveforms, beats and cue
  colours ([screens](docs/s8/screens.md),
  [screen transport](docs/s8/screen-transport.md)).
- **djay integration:** Accessibility readers for the decks and sidebar, a read-only copy
  of djay's library, deck time kept inside djay's displayed second, and decks hidden by
  djay's layout or in another Space handled.
- **LEDs:** deck, pad and touchstrip LEDs and the mixer CUE LEDs from djay's MIDI
  feedback, with the LED byte maps worked out by probes ([LED output](docs/s8/led-output.md),
  [mixer LEDs](docs/s8/led-output-mixer.md)).
- **Evan's layout:** a second generated mapping that follows Evan's Controller Editor
  layout.
- **Running it:** the `Kontrol S8 Bridge.app` menu-bar fallback and the separate
  DJ Rig preview, with setup checks, mapping install and safe NI handoff.
- **Tooling:** attended-check runners that record every answer, capture logs kept in the
  repository, and lint and format gates for the fork's own files.

### Credits

- [jtoronto/S4MK3-HID-MIDI-BRIDGE](https://github.com/jtoronto/S4MK3-HID-MIDI-BRIDGE):
  the S4 MK3 bridge and menu-bar app this fork extends.
- [RufusIbiza/Encdr](https://github.com/RufusIbiza/Encdr): NI controller descriptors and
  HID decoding. The fork pins a commit on
  [gootecks/Encdr](https://github.com/gootecks/Encdr).
- [gusgustavodj/kontrol-s8-protocol](https://github.com/gusgustavodj/kontrol-s8-protocol):
  S8 protocol documentation, used as an attributed reference; no code is copied
  ([research sources](docs/s8/research-sources.md)).
- [kyleawayan/djay-pro-bridge](https://github.com/kyleawayan/djay-pro-bridge): reading
  djay's decks through Accessibility.
- djaykit: decoding djay's library database.
- Evan, for the S8 djay layout the second mapping follows.

## Kontrol S4 MK3

The rest of this README is upstream's documentation for the S4 MK3 and matches upstream.

Use the Native Instruments Traktor Kontrol S4 MK3 with Djay Pro on macOS
through a menu-bar app. The bridge translates controls and drives LED feedback;
Djay sends audio directly to the S4. No development tools are needed.

**S4 MK3 Bridge** is a beta with a custom Djay mapping, not a recreation
of every Traktor feature. Read the control differences and known limitations
below before using it for a set.

**[User guide](docs/user-guide.md)** is the maintained starting point for the
current full-controller build. It covers setup, everyday workflows and mapping
choices. It explains browsing/preview, loops and jumps, FX pickup, pads, jog
feel and screens without requiring MIDI or development knowledge.

### Requirements

- An Apple Silicon Mac running macOS 12 or later, plus a macOS version supported
  by your installed Djay Pro. (Windows Support is planned!!)
- Djay Pro with **PRO access**, which is required for custom MIDI mappings.
- A Traktor Kontrol S4 MK3, its power adapter, and a USB connection to the Mac.

### Download and install

1. Open [GitHub Releases](../../releases) and choose the latest published release.
2. Download its **`S4 MK3 Bridge-<version>-arm64.dmg`**.
3. Open the disk image, drag **S4 MK3 Bridge** to **Applications**, then eject
   the disk image.
4. Open **S4 MK3 Bridge** from Applications.

**0.2.1-beta.1 (build 7)** adds backspin continuation and motor assistance,
Shift + FX knob effect browsing, and clearer LED/FX feedback. See
[what changed and how to use it](docs/release-0.2.1-beta.1.md).
Version 0.2.0 adds screens, updated Preview/CUE/library controls, startup channel
synchronization, FX pickup and jump-size restoration. Use the app and mapping
supplied together; beta.3's older mapping does not provide these additions.

The app is ad-hoc signed, not Developer ID signed or notarized. macOS may block
the first launch because it can't verify the developer. After attempting to
open it, go to **System Settings > Privacy & Security** and choose **Open Anyway**,
then confirm **Open**. On macOS 12, use **System Preferences > Security & Privacy >
General** instead. Approve it only if you trust the download; there's no need
to disable Gatekeeper.

### First start, mapping, and audio

1. Connect and power on the S4. Run only one bridge instance.
2. Open the app's Settings from its menu-bar icon. Settings opens automatically
   on first launch; **Check controller** can help confirm the connection.
3. Select the **full-controller profile**, choose continuous operation, and
   click **Start bridge**.
4. Choose **Install Djay mapping…**, save the mapping, and accept Djay's import.
   If necessary, open the saved `.djayMidiMapping` file in Djay.
5. In Djay, enable **S4 MK3 MIDI Full** and select **S4 MK3 Bridge** as its
   mapping. Repeated imports may add a number to the name. Use the four-deck
   layout to access decks A, B, C, and D.
6. In Djay's audio settings, select the **S4's native audio device** and configure
   Main and Pre-cue outputs for the speakers and headphones. Audio goes directly
   between Djay and the S4, not through the bridge. Master, booth, headphone
   level, and headphone mix controls remain hardware-local.

**Expected THRU warning:** when a crossfader assignment switch is set to
**THRU**, Djay may show a warning triangle. Clicking it opens **"Crossfader
assignment changed"** and asks whether to restore the default assignment for
all decks. This is expected: THRU intentionally lets that channel bypass the
crossfader. This specific warning does not mean the bridge or mapping is
broken. Choose **Keep** to retain your switch assignments; **Restore** resets
them to Djay's defaults.

![Djay's warning triangle after changing crossfader assignments to THRU](docs/images/djay-crossfader-thru-indicator.png)

![Crossfader assignment changed dialog with Keep and Restore buttons](docs/images/djay-crossfader-thru-warning.png)

If Djay shows only a blank S4 configuration, restart Djay with the bridge
already running. After reconnecting Djay or reselecting its mapping, use
**Stop bridge**, then **Start bridge** to refresh crossfader assignment and curve
initialization.

When updating, install and select the mapping from the new app. Save it under
a new filename and keep any custom mappings under their existing names.
Restarting the bridge alone doesn't update Djay's mapping.

Closing Settings leaves the app running in the menu bar. Use **Stop bridge**
to stop control translation, or **Quit S4 MK3 Bridge** to quit.

![Bridge settings with profile, Start/Stop, and mapping installation controls](docs/images/bridge-settings.png)

Bridge controls and mapping installation.

### Controls and differences from Traktor

This section and the [user guide](docs/user-guide.md) describe the current
0.2.1-beta.1 build. Backspin continuation, Shift + FX knob browsing and the latest
lamp/FX-warning corrections are not included in 0.2.0-beta.1.

The mapping covers four-deck transport, touch scratching and pitch bending,
mixing, EQ, headphone cue, loops, browsing, hotcues, samples, Neural Mix, and
effects. A/C and B/D select the deck controlled by each side. Software feedback
drives button and pad LEDs, channel meters, and jog-ring decoration.

These are intentional custom mappings. Djay's loop, Neural Mix, and effect
models differ from Traktor's, so the same labels don't always mean the same
thing.

| Control                     | Behavior in this bridge                                                                                                                                                                          |
| --------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| **LOOP turn / press**       | Select loop size / toggle the loop. Loop size is independent of MOVE's jump length, unlike Traktor's shared length.                                                                              |
| **MOVE turn**               | Jump by the selected jump length, or move the active loop by that length. Each deck keeps its own loop and jump sizes.                                                                           |
| **MOVE press**              | Toggle jump-size selection: turn MOVE to change size, press again to exit. The deck's selector pulses meanwhile. The mode survives deck switches, has no timeout, and clears on bridge restart.  |
| **Shift+MOVE turn**         | Jump one beat per step in either direction, even during size selection. Current source builds restore the last confirmed jump length afterward; install the matching mapping.                    |
| **Shift+LOOP turn / press** | Move the loop region / reloop the stored loop range. Manual loop in/out isn't mapped. These replace Traktor's shifted key/quantize functions.                                                    |
| **REV**                     | Reverse only while held. Release ends reverse. It doesn't automatically enable Slip as Traktor enables Flux; use FLUX to control Slip independently.                                             |
| **Sync / Shift+Sync**       | Sync is deck-specific. Shift+Sync on either side cycles Djay's tempo-fader range **globally for all decks**, rather than locking one deck's fader as in Traktor. Djay sets the ranges and order. |
| **Channel FX1 / FX2**       | Choose the deck controlled by the left / right FX strip. These are per-deck control targets, not Traktor's shared FX buses or audio-routing assignments.                                         |
| **FX strips**               | Control three manual effects on the target deck. See the bank-enable limitation below.                                                                                                           |
| **Shift + FX strips**       | Current-source app + mapping: Shift + parameter knob browses previous/next effects; release Shift for parameter pickup. Shift + effect button retains next-effect selection.                     |
| **Channel ON and mixer FX** | ON selects the Instant FX target: white for normal EQ, cyan for Neural Mix EQ, brighter on the target deck. An active Instant FX shows its effect-button color instead.                          |
| **Filter, then channel ON** | Filter flashes cyan; the next ON toggles only that deck's Neural Mix EQ, keeping the Instant FX target. Filter again cancels. Idle Filter is dim cyan and resets no filter.                      |
| **STEMS / MUTE**            | Both select the same Neural Mix layer: four mute pads and four solo pads; Shift with pads 1-4 provides exclusive solo. MUTE isn't a held Traktor-style modifier.                                 |
| **REC**                     | Assigned to Djay's Record Sample action, but its behavior remains unresolved. Don't rely on it as Traktor's Pattern Recorder.                                                                    |
| **Shift+CUE**               | Jump to the beginning of the song, not the saved start cue. Normal CUE is unchanged.                                                                                                             |
| **Playlist / Star buttons** | Playlist marks/unmarks selected songs. In current source builds, Star switches the library table (Note 11 / B-1); published beta.3 focuses the Queue.                                            |
| **Preview**                 | Hold to preview; turn BROWSER to scrub; release to stop. Without Preview or Shift, BROWSER browses tracks. If preview and hold get out of sync, close it with the mouse.                         |
| **Shift+BROWSER turn**      | In current source builds, select the next/previous library source. Holding Preview still scrubs instead, including with Shift held.                                                              |

HOTCUE pads trigger eight hotcues; Shift clears them. SAMPLES pads play
samples; Shift stops them. A/C share sampler bank 1, and B/D share bank 2.
Neural Mix availability depends on the track and Djay support.

**Source builds include S4 screen support.** Enable it in the **Screens** tab
or with **Enable S4 screens** in the menu bar. HOTCUE and SAMPLES show JUMP,
active LOOP size, KEY and tempo RANGE; STEMS/MUTE shows the reactive mute/solo
legend. Install the mapping from the same app under a new filename, preserving
custom mappings; older mappings lack numeric screen feedback.

The [screen-driver controls](docs/screen-driver-handover.md) can stop
NIHardwareAgent for a while, after you confirm, and restore it afterward.
You can still recover manually with screen support off.

Powered playback rotation and haptic cues aren't supported.
JOG/TT select a software wheel behavior, not powered platter rotation.
The full-controller profile does add motor-assisted wheel tension, described
below. The jog-ring animation is decorative. It does not track the song
position or the physical platter.

#### Startup positions and FX pickup

Current source builds apply all four channel-volume faders and high/mid/low EQ
positions once Djay's mapping is ready. Gain, filter, crossfader position and
tempo are not applied by this startup synchronization.

Shared FX knobs keep Djay's values until you move through their pickup positions.
A mismatched knob blinks its FX button; dry/wet uses the strip's main ON button.

With screens enabled, `FX SYNC` identifies the affected deck, left/right strip,
knobs 1-3 and `W` for dry/wet. A `?` means feedback is unavailable.

These changes are not in the published beta.3 download. See
[setup and operation](docs/controls-state-sync.md).

### App settings

#### LEDs and palette

Settings includes deck, stem, and hotcue colors; lamp brightness; loop and
tempo-center indicators; decorative jog-ring animation; and channel-meter
appearance. LED settings can be imported or exported.
Choose **Save and restart** to apply LED changes. A mapping export isn't needed.
Saved LED preferences are preserved across app updates.

The eight selectable Djay hotcue colors are supported: red, orange, blue, yellow,
green, azalea, cyan, and purple. White isn't offered in Djay's hotcue picker;
its separate fallback hasn't been verified.

#### Jog wheels

The **Jog > Hardware** section has a shared **Jog Wheel Tension** slider:

- **Assist (-100 to -1):** assists each wheel's own movement while its metal
  top is touched.
- **Neutral (0):** the first-install default.
- **Brake (1 to 100):** resists each wheel's movement, including after release.

Both wheels share the saved setting but respond independently. Channel 1's
fader remains a normal mixer control. This setting applies only to the
full-controller profile: use **Save preferences** before starting, or
**Save and restart** while running. It does **not** require a new Djay mapping.
Stop and Quit clear force; reopening restores the saved value without starting
the bridge. After a USB disconnect, reconnect and explicitly start the bridge.

Brief controller-input gaps no longer close the bridge. Tension clears while
readings are missing and returns automatically after fresh readings and new
wheel movement; Stop/Start is not required. The 50 ms cutoff and touch rules
remain in place. Physical timeout-recovery testing is still pending; see
[timeout recovery](docs/tension-timeout-recovery.md).

##### Djay scratch and pitch-bend response

The separate scratch and pitch-bend sections set Speed and Reaction for all
four decks. The calibrated defaults are:

| Action                   | Speed | Reaction |
| ------------------------ | ----- | -------- |
| Scratch while touching   | 2.7%  | 150%     |
| Pitch bend without touch | 2.7%  | 17%      |

Save your preferences, then use **Install Djay mapping…** to export a new
mapping and select it in Djay. Export uses the current editor values and can
run while the bridge is running. **Saving or restarting alone doesn't apply
jog mapping changes.** Keep existing custom mappings under their original names.

Speed and Reaction adjust Djay's response, independently of hardware tension.

##### Backspins

A sharp backward flick in Turntable mode can continue scratching after you
release the platter, following its remaining real movement. Catching or stopping
the wheel ends the backspin.

In **Jog > Backspin**, adjust the detection threshold, **Scratch speed increase**
and **Motor assist strength**. The defaults are **5.6%** extra scratch speed and
motor assistance **on at 100%**. Software speed and motor help are independent
of your normal scratch response and Jog Wheel Tension. Motor help fades out
within one second after release; this is not playback-driven platter rotation.

Use **Save and restart** to apply changes. No mapping export is needed for
backspin options, and upgrading preserves explicit saved choices. See the
[Backspin guide](docs/user-guide.md#backspin-detection) for tuning and details.

![Jog settings with Backspin, scratch speed and motor assist controls](docs/images/jog-settings.png)

Jog settings with the Backspin controls. The speed increase is 5.6%.
Motor assistance is enabled at 100%.
Tension is neutral, and the scratch and pitch-bend defaults are calibrated.

The menu-bar icon turns green while the bridge is running. In source builds,
it turns red if requested screens are blocked or fail while the bridge keeps
running. **Diagnostics** shows the app release and build number alongside the
bridge log.

### Known issues and limitations

See the [current issue checklist](docs/issues.md) for detailed limitations
and remaining checks.

Open bugs and unresolved behavior:

- **Sensor-time safety exit:** reversed wheel-sensor time stops the bridge.
  Keep the exact Diagnostics error if this occurs; it is separate from the
  automatically recovering 50 ms input-gap path.
- **FX bank enable:** the leftmost FX button duplicates slot 1. Whole-bank
  bypass that preserves individual slot states remains unresolved.
- **REC:** recording source, destination/sample slot, and press/hold behavior
  aren't established.
- **MUTE/STEMS:** the current alias works as described above, but a possible
  held modifier and final pad behavior are undecided.
- **EXT, microphone, and line inputs:** S4 input channels, hardware source
  switching, and supported Djay routing remain unresolved.
- **Mapping reconnect/reselection:** automatic detection isn't implemented.
  Stop and start the bridge after either event.
- **Jog-ring position:** the decorative chase continues while a platter is held
  and returns to 12 o'clock when playback stops. Touch/physical-rotation tracking
  and holding the last position are deferred.

Independent loop/jump sizes, global Shift+Sync, per-deck FX targeting, and REV
without automatic Slip are design choices, not outstanding fixes.

### Roadmap

- Broaden backspin validation and refine jog feel, and resolve the open FX, recording,
  pad, and external-input questions.
- Consider jog-ring touch/rotation polish separately. Playback-driven motor
  rotation, other haptics, additional screen pages and pad legends, and an
  on-controller settings gesture remain deferred.
- Explore a standalone hardware bridge longer term, along with other DJ
  applications and simpler guest setup. These aren't features of this beta.

### Beta feedback

Report problems through the repository's Issues tab. Include the app version,
macOS and Djay versions, selected mapping name, deck and modifier/pad mode,
steps to reproduce, and expected versus actual behavior. For jog or LED
problems, a short video helps. Include relevant app **Diagnostics** output,
checking it for private information before sharing.

### Thanks

Thanks to RufusIbiza, maintainer of [Encdr](https://github.com/RufusIbiza/Encdr),
for the S4 MK3 protocol documentation and controller support this bridge builds on.

## Developer and reference documentation

- [Kontrol S8 user guide](docs/s8/user-guide.md)
- [Kontrol S8 app: build, signing and transfer](docs/s8/app.md)
- [Kontrol S8 support (fork notes)](docs/s8/README.md)
- [S4 MK3 user guide and everyday workflows](docs/user-guide.md)
- [macOS app, packaging, and developer checks](macos/README.md)
- [Full mapping layout and test records](docs/full-midi-test.md)
- [Settings and control tuning](docs/configurable-controls.md)
- [Current issue checklist](docs/issues.md)
- [Traktor comparison and historical evidence](docs/traktor-djay-comparison.md)
- [Djay action reference](docs/djay-action-reference.md)
- [Bridge function reference](docs/bridge-function-reference.md)
- [LED feedback](docs/led-feedback.md)
- [Standalone hardware research and board shortlist](docs/hardware-bridge-research.md)
- [Design history](docs/design.md)
- [Index of every document](INDEX.md)
