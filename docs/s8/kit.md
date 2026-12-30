---
summary: Build and run the legacy V1 Terminal kit with S8Host and the frozen S8 mappings.
type: procedure
issues: [131, 16, 65]
---

# S8 kit

The V1 kit is a legacy Terminal launcher for an Apple Silicon Mac without a repository
or toolchain. The [V1 menu-bar app](app.md) is its counterpart. Neither is the current
[DJ Rig release](app.md#dj-rig-v2), and neither includes protected Browse loading.

The launcher stops NIHardwareAgent and sends screen frames to the S8. With deck LEDs on it
also sends LED reports. Both actions need the user's go-ahead on this Mac (see
[Approvals](../../AGENTS.md#approvals)). On the other Mac the user starts it.

## Contents

| File                                        | Source                                                 |
| ------------------------------------------- | ------------------------------------------------------ |
| `s4mk3-hid-midi-bridge`                     | Release build of the Rust bridge.                      |
| `S8Host`                                    | Release build of `macos/S8Host`.                       |
| `Start S8.command`                          | `docs/s8/kit-start.sh`.                                |
| `ni-handoff.sh`                             | Shared NIHardwareAgent handoff and recovery helper.    |
| `Kontrol S8 Bridge r9.djayMidiMapping`      | Checked Default r9 mapping.                            |
| `Kontrol S8 Bridge Evan r5.djayMidiMapping` | Checked Evan r5 mapping.                               |
| `README.txt`                                | `docs/s8/kit-readme.txt` with commit and names filled. |

Both programs are signed ad hoc, not with a Developer ID, and are not notarized.

## Build

On an Apple Silicon Mac with Xcode and the mise tools:

```sh
mise run s8:kit
```

It sends nothing. Output: `dist/Kontrol S8 Kit <commit>/` and the same folder as a zip.
`<commit>` ends in `-dirty` when tracked files have uncommitted changes.

The build stops when:

- the output directory or zip exists. Move the matching outputs away first.
- a program links a library outside `/System/Library` and `/usr/lib`.
- the generated default mapping differs from the newest frozen default revision in
  [mappings](mappings/README.md). Check the new default on the S8 and freeze it first.

The kit copies [Evan r5](mapping-evan.md#capture). CAPTURE sets the downbeat
on deck A as well as B. Before installing r5, the launcher asks to move r4
or the old kit mapping to `~/Music/djay/Kontrol S8 Bridge old/` for rollback.
Do not install both versions: they share a mapping ID. Get approval before moving
anything from `~/Music/djay/MIDI Mappings/`; decline migration to leave it as is.

## Transfer and first start

`README.txt` in the kit has the steps for the other Mac. In short:

1. Send the zip (AirDrop, a drive). Unzip it and move the folder out of Downloads.
2. For this trusted ad hoc-signed kit, remove its quarantine mark if macOS blocks it:
   `xattr -dr com.apple.quarantine <folder>`.
3. Open djay Pro, connect the S8 and quit other S8 owners, including DJ Rig. Follow the
   [safe S8 handoff](user-guide.md#safe-s8-handoff) before running `Start S8.command`
   from Terminal.

The other Mac needs Apple Silicon, macOS 12 or later, djay Pro and the Native Instruments
software for the S8.

## What the launcher does

Nothing is stopped or sent before the handoff in step 5.

1. Checks: a terminal, Apple Silicon, both programs, exactly one S8, and no Traktor,
   Maschine or Komplete Kontrol running. Preflight checks that the installed
   NIHardwareAgent is running and Controller Editor is closed.
2. Asks for Default (Return) or Evan (`e`). It copies only the chosen mapping into
   `~/Music/djay/MIDI Mappings/` and never overwrites an existing file. If it copies a
   mapping while djay Pro is running, it asks you to restart djay Pro and the launcher.
3. `S8Host --check`: Accessibility access for Terminal, with the macOS prompt, and a running
   djay Pro.
4. Asks about deck LEDs and which deck the right panel shows.
5. Asks for confirmation that you checked the normal labels, saved and quit Controller
   Editor. Rechecks the editor and agent, then verifies a private copy of the required
   `TraktorKontrolS8.ncs` file byte for byte before stopping NIHardwareAgent normally.
   The check after the stop allows only valid changes to saved control values and deck
   page positions. Other changes block the run.
6. Runs `S8Host` with `--screens` and `--layout`, plus `--leds` or `--deck N` if selected.
   It prints which matching mapping to pick in djay's MIDI settings on
   `Kontrol S8 MIDI Full`. The output also goes to `logs/s8-<UTC>.log`.
7. On Ctrl-C or normal exit, it restores NIHardwareAgent. The recovery check allows the
   same saved-value changes but flags any other change. The kit never replaces your
   configuration or edits the backup. Wait for the bridge to exit and the agent to
   return, then reopen Controller Editor and check the lights, template and deck
   selection on both sides. Stop on any anomaly.

## Limits

- The legacy kit's separate [deck LED](led-feedback-validation.md) and
  [panel](panel-views.md) checks do not establish a combined kit run.
- [Default](mapping.md) and [Evan](mapping-evan.md) are bridge layouts, not Controller
  Editor templates. Use the mapping that matches the launcher choice.
- No VU meters and no mixer LEDs
  ([#123](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/123)).
- Display buttons 1 and 4 belong to Native Instruments' agent and do nothing while it is
  stopped.
- No second-Mac run is recorded for this kit. Results for either app do not qualify it.
