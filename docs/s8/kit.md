---
summary: "The prebuilt S8 bridge, S8Host, launcher and two mappings: build, transfer, run and limits."
type: procedure
issues: [131, 16, 65]
---

# S8 kit

The kit runs the S8 with djay Pro on a Mac that has neither the repository nor a
toolchain. It is a folder with a Terminal launcher. The [menu-bar app](app.md) does the
same from the menu bar.

The launcher stops NIHardwareAgent and sends screen frames to the S8. With deck LEDs on it
also sends LED reports. Both need the user's go-ahead on this Mac (see _Approvals_ in
`AGENTS.md`). On the other Mac the user starts it himself.

## Contents

| File                                        | Source                                                 |
| ------------------------------------------- | ------------------------------------------------------ |
| `s4mk3-hid-midi-bridge`                     | Release build of the Rust bridge.                      |
| `S8Host`                                    | Release build of `macos/S8Host`.                       |
| `Start S8.command`                          | `docs/s8/kit-start.sh`.                                |
| `Kontrol S8 Bridge r9.djayMidiMapping`      | Checked Default r9 mapping.                            |
| `Kontrol S8 Bridge Evan r5.djayMidiMapping` | Checked Evan r5 mapping.                               |
| `README.txt`                                | `docs/s8/kit-readme.txt` with commit and names filled. |

Both programs are signed ad hoc, not with a Developer ID, and are not notarized.

## Build

```sh
mise run s8:kit
```

It sends nothing. Output: `dist/Kontrol S8 Kit <commit>/` and the same folder as a zip.
`<commit>` ends in `-dirty` when tracked files have uncommitted changes.

The build stops when:

- a kit of that name exists. Move it away first.
- a program links a library outside `/System/Library` and `/usr/lib`.
- the generated default mapping differs from the newest frozen default revision in
  [mappings](mappings/README.md). Check the new default on the S8 and freeze it first.

The kit copies [Evan r5](mapping-evan.md#capture). CAPTURE sets the downbeat
on deck A as well as B. Before installing r5, the launcher asks to move r4
or the old kit mapping to `~/Music/djay/Kontrol S8 Bridge old/` for rollback.
Do not install both versions: they share a mapping ID.

## Transfer and first start

`README.txt` in the kit has the steps for the other Mac. In short:

1. Send the zip (AirDrop, a drive). Unzip it and move the folder out of Downloads.
2. Remove the quarantine mark, which would block the unsigned programs:
   `xattr -dr com.apple.quarantine <folder>`.
3. Open djay Pro and connect the S8. Follow the
   [safe S8 handoff](user-guide.md#safe-s8-handoff) before running `Start S8.command`
   from Terminal.

The other Mac needs Apple Silicon, macOS 12 or later, djay Pro and the Native Instruments
software for the S8.

## What the launcher does

In this order. Up to step 5 nothing is stopped and nothing is sent.

1. Checks: a terminal, Apple Silicon, both programs, NIHardwareAgent installed, exactly one
   S8, and no Traktor, Maschine or Komplete Kontrol running.
2. Asks for Default (Return) or Evan (`e`). It copies only the chosen mapping into
   `~/Music/djay/MIDI Mappings/` and never overwrites an existing file. If it copies a
   mapping while djay Pro is running, it asks you to restart djay Pro and the launcher.
3. `S8Host --check`: Accessibility access for Terminal, with the macOS prompt, and a running
   djay Pro.
4. Refuses to start while Controller Editor is open. Save and quit it normally first.
5. Asks about deck LEDs and which deck the right panel shows.
6. Rechecks that Controller Editor is closed and verifies a private copy of its
   `TraktorKontrolS8.ncs` file byte for byte if present. It asks NIHardwareAgent to stop
   without force-quitting it. The check after the stop allows only valid changes to saved
   control values and active deck page positions. Other changes block the run.
7. Runs `S8Host` with `--screens` and `--layout`, plus `--leds` or `--deck N` if selected.
   It prints which matching mapping to pick in djay's MIDI settings on
   `Kontrol S8 MIDI Full`. The output also goes to `logs/s8-<UTC>.log`.
8. On Ctrl-C or normal exit, it restores NIHardwareAgent. The recovery check allows the
   same saved-value changes, but leaves recovery pending on any other change. The kit
   never replaces your configuration or edits the backup. Keep Controller Editor closed
   until recovery is confirmed, then check labels and deck selection on both sides.
   Stop on any anomaly.

## Limits

- Deck LEDs and panels in one run are not yet checked on the S8. Each was checked alone
  ([led-feedback-validation.md](led-feedback-validation.md),
  [panel-views.md](panel-views.md)).
- [Default](mapping.md) and [Evan](mapping-evan.md) are bridge layouts, not Controller
  Editor templates. Use the mapping that matches the launcher choice.
- No VU meters and no mixer LEDs
  ([#123](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/123)).
- Display buttons 1 and 4 belong to Native Instruments' agent and do nothing while it is
  stopped.
- The kit was not yet run on a second Mac.
