---
summary: "Frozen copies of Djay mappings that were checked on the S8, with install steps."
type: reference
issues: [147]
---

# Working Kontrol S8 mappings

DJ Rig ships Default r9 and Evan r5. The V1 app and kit use the same two
mappings. Tests check that both exports match these files byte for byte.
[Evan r5](../mapping-evan.md#capture) adds Set Downbeat on deck A.
Keep r4 as a rollback outside djay's mapping folder. **Do not install r4
and r5 side by side:** they share a mapping ID.

| File                                                   | Source                                                                                                                                                                                                     | Checked                                                                                                                                                     |
| ------------------------------------------------------ | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `Kontrol S8 Bridge r6 2026-11-10.djayMidiMapping`      | Byte-identical to the `--device s8 --generate-mapping` output at commit `56b4a0c`. 517 controls, endpoint `Kontrol S8 MIDI Full`. Installed during the checks as `Kontrol S8 Bridge r6`.                   | Attended checks of 2026-11-10 ([translator-validation.md](../translator-validation.md)). Open: the touchstrip's fine motion, CAPTURE and the booth output.  |
| `Kontrol S8 Bridge r8 2026-11-11.djayMidiMapping`      | Byte-identical to the `--device s8 --generate-mapping` output at commit `d49a291`. Adds `userInfo` pad colours and `control` type on `songProgress`. Installed for LED run 2 as `Kontrol S8 Bridge r8`.    | LED run 2 of 2026-11-11 ([led-feedback-validation.md](../led-feedback-validation.md#second-run)). Open: L9, L10, L15, LEDs dim after the stop (#125).       |
| `Kontrol S8 Bridge r9 2026-11-20.djayMidiMapping`      | Byte-identical to the `--device s8 --generate-mapping` output at commit `92a035a`. Adds `mixer.monitorActive1-4` outputs on channel 5, notes 0-3. Installed for the CUE LED run as `Kontrol S8 Bridge r9`. | CUE LED bridge run of 2026-11-20 ([cue-led-check.md](../cue-led-check.md#bridge-run-2026-11-20)).                                                           |
| `Kontrol S8 Bridge Evan r4 2026-11-20.djayMidiMapping` | Rollback. Matches the Evan export at commit `0be85e1`.                                                                                                                                                     | [Evan attended runs of 2026-11-20](../evan-layout-validation.md#third-attended-run-2026-11-20).                                                             |
| `Kontrol S8 Bridge Evan r5 2026-12-15.djayMidiMapping` | Matches `--device s8 --s8-layout evan --generate-mapping`.                                                                                                                                                 | Checked on the S8 on 2026-12-15 with DJ Rig 0.6.0 (140): [#147, 4/4 passed](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/147#issuecomment-7756934366). |

Default r6 and r8 are historical test copies, not alternatives for the current
bridge. A later bridge can send MIDI addresses an older copy does not assign.
See [current Default addresses](../mapping.md) and [Evan addresses](../mapping-evan.md).

## Install

1. Follow the [operator guide](../user-guide.md) for DJ Rig setup or the V1
   rollback procedure. Use the app's mapping installer for normal operation.
2. Match djay's mapping to the bridge preset: select `Kontrol S8 MIDI Full`,
   then `Kontrol S8 Bridge r9` (Default) or `Kontrol S8 Bridge Evan r5`.
   Use Default r9 for [protected Browse loads](../exact-load-validation.md).
3. The frozen files above are for reproduction or rollback. To import one
   manually, quit djay first and use the copy appropriate to that bridge build.
   Keep displaced versions as backups outside `~/Music/djay/MIDI Mappings/`;
   never overwrite the working file.

## Adding a revision

- Copy the file that was installed in Djay for the check; do not edit an
  existing copy.
- Name it `Kontrol S8 Bridge rN YYYY-MM-DD.djayMidiMapping`, with the
  revision number used during the check and the date of the check.
- Add a row to the table with the source commit and the validation record.
