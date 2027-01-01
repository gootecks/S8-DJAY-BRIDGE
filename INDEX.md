# Index

Where the documents are. `mdsmith fix` writes every list below from the files
themselves; do not edit a list by hand. The fork's notes show the `summary` and
the `issues` of their front matter. Upstream's documents have neither, so they
are listed by file name.

For the code, see [Architecture](AGENTS.md#architecture) and
[S8 code and commands](AGENTS.md#s8-code-and-commands) in `AGENTS.md`.

## Start here

- [`README.md`](README.md): what the app does, installing and using it.
- [`AGENTS.md`](AGENTS.md): rules, commands and code layout for work on this fork.
- [`CHANGELOG.md`](CHANGELOG.md): what changed in the fork.
- [`docs/s8/README.md`](docs/s8/README.md): status of the Kontrol S8 work.
- [`docs/user-guide.md`](docs/user-guide.md): upstream's guide to the S4 MK3 controls.

## Kontrol S8 notes

### Reference

<?catalog
glob:
  - "docs/s8/**/*.md"
where: 'type: "reference"'
sort: path
header: "\n"
row-expr: |
  "- [`\(filename)`](\(filename)): \(summary)" + strings.Join(
    [for i in issues {" [#\(i)](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/\(i))"}],
    ""
  )
footer: "\n"
?>

- [`docs/s8/audience.md`](docs/s8/audience.md): Set up DJ Rig audience output, use the S8 controls and recover safely. [#177](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/177) [#178](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/178) [#179](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/179) [#187](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/187) [#223](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/223) [#249](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/249) [#271](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/271) [#288](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/288) [#298](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/298) [#333](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/333) [#334](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/334) [#335](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/335) [#340](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/340) [#348](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/348) [#352](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/352) [#354](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/354) [#355](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/355) [#356](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/356) [#357](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/357) [#358](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/358) [#362](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/362) [#366](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/366)
- [`docs/s8/deck-pages.md`](docs/s8/deck-pages.md): Deck page data from Accessibility and the analysis cache, snapshot fields, limits, preview commands and live validation. [#45](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/45) [#141](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/141)
- [`docs/s8/DESIGN.md`](docs/s8/DESIGN.md): Design system of the DJ Rig panel pages: 480x272 grid, tokens, shared components, the rig-layout/1 sharing format and its validation. [#101](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/101) [#162](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/162) [#177](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/177) [#184](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/184) [#185](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/185) [#186](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/186)
- [`docs/s8/display-buttons.md`](docs/s8/display-buttons.md): Display buttons and screen encoders switching djay's sidebar tabs and moving the selection (S8Host). [#51](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/51)
- [`docs/s8/djay-sidebar-access.md`](docs/s8/djay-sidebar-access.md): Reading and switching djay Pro's sidebar tabs through Accessibility, with a probe and fixtures. [#48](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/48) [#143](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/143)
- [`docs/s8/driverkit-evaluation.md`](docs/s8/driverkit-evaluation.md): DriverKit, USB, HID, audio and MIDI driver extensions for a more native S8 setup: verdicts, entitlement cost and driverless polish. [#55](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/55)
- [`docs/s8/hardware-notes.md`](docs/s8/hardware-notes.md): S8 USB identity, interfaces, input and output evidence, and open questions.
- [`docs/s8/hidden-cd-capability.md`](docs/s8/hidden-cd-capability.md): What a warm receiver, Accessibility and the analysis cache can prove about hidden C/D decks. [#159](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/159)
- [`docs/s8/led-output-mixer.md`](docs/s8/led-output-mixer.md): S8 mixer LED output: report 0x82, VU meters, deck selectors, feature reports and Encdr corrections. [#24](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/24) [#123](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/123) [#149](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/149)
- [`docs/s8/led-output-questions.md`](docs/s8/led-output-questions.md): S8 deck LED questions Q1–18 and Q34–39: probe results, djay checks and the single strip row. [#21](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/21) [#22](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/22) [#23](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/23) [#167](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/167)
- [`docs/s8/led-output.md`](docs/s8/led-output.md): S8 LED output for decks: report framing, write API, the 0x80 and 0x81 byte map, values and state. [#21](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/21) [#22](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/22) [#23](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/23)
- [`docs/s8/mapping-evan.md`](docs/s8/mapping-evan.md): Evan's Kontrol S8 layout on the bridge: select it, find each address and see what differs. [#65](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/65) [#144](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/144) [#147](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/147)
- [`docs/s8/mapping.md`](docs/s8/mapping.md): The default Djay layout generated from the S8 catalog: addresses, pad modes, local and unassigned controls. [#14](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/14) [#149](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/149)
- [`docs/s8/mappings/README.md`](docs/s8/mappings/README.md): Frozen copies of Djay mappings that were checked on the S8, with install steps. [#147](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/147)
- [`docs/s8/panel-views.md`](docs/s8/panel-views.md): The library and deck views on the panels (S8Host --screens): run, expected pictures, state at stop, limits and check plan. [#27](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/27)
- [`docs/s8/research-sources.md`](docs/s8/research-sources.md): Survey of kontrol-s8-protocol, Encdr and Mixxx, with licensing notes.
- [`docs/s8/s4-coupling-audit.md`](docs/s8/s4-coupling-audit.md): S4 MK3 assumptions in the bridge with file anchors, and the device-profile seam. [#5](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/5)
- [`docs/s8/screen-transport.md`](docs/s8/screen-transport.md): The app-to-bridge channel for screen frames and status: record layout, status lines and worker policy. [#44](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/44)
- [`docs/s8/screens.md`](docs/s8/screens.md): Display protocol summary, source conflicts, macOS ownership and the phased first-frame test plan. [#26](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/26)

<?/catalog?>

### Procedures

<?catalog
glob:
  - "docs/s8/**/*.md"
where: 'type: "procedure"'
sort: path
header: "\n"
row-expr: |
  "- [`\(filename)`](\(filename)): \(summary)" + strings.Join(
    [for i in issues {" [#\(i)](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/\(i))"}],
    ""
  )
footer: "\n"
?>

- [`docs/s8/app.md`](docs/s8/app.md): Build, install, and verify DJ Rig and the separate Kontrol S8 Bridge rollback app. [#16](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/16) [#17](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/17) [#18](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/18) [#19](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/19) [#101](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/101) [#162](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/162) [#176](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/176) [#177](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/177) [#179](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/179) [#180](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/180) [#182](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/182) [#184](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/184) [#185](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/185) [#186](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/186) [#222](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/222) [#223](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/223) [#340](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/340) [#352](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/352) [#354](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/354) [#355](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/355) [#356](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/356) [#358](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/358) [#362](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/362)
- [`docs/s8/audience-rehearsal.md`](docs/s8/audience-rehearsal.md): Rehearse one wireless venue feed and check recovery off air. [#178](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/178) [#181](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/181) [#187](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/187) [#298](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/298) [#337](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/337) [#340](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/340) [#348](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/348) [#354](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/354) [#355](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/355) [#356](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/356) [#357](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/357) [#358](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/358)
- [`docs/s8/capture-checklist.md`](docs/s8/capture-checklist.md): Recorder usage and the ordered control-by-control checklist for the agent-stopped input capture. [#10](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/10)
- [`docs/s8/capture-recorder.md`](docs/s8/capture-recorder.md): Usage and verification status of the read-only S8 input recorder used for the agent-stopped capture. [#10](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/10)
- [`docs/s8/cue-led-check.md`](docs/s8/cue-led-check.md): Attended probe of the S8 mixer CUE LEDs through feature report 0xF4 0x26: plan C0-C5, recovery and the 2026-11-20 run. [#134](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/134) [#123](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/123)
- [`docs/s8/deck-pages-attended-check.md`](docs/s8/deck-pages-attended-check.md): Preview and stream commands for deck pages, and the plan for the attended check on the S8. [#85](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/85)
- [`docs/s8/kit.md`](docs/s8/kit.md): Build and run the legacy V1 Terminal kit with S8Host and the frozen S8 mappings. [#131](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/131) [#16](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/16) [#65](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/65)
- [`docs/s8/releasing.md`](docs/s8/releasing.md): Publish DJ Rig versions, release notes and the signed macOS zip. [#214](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/214) [#326](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/326) [#327](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/327) [#328](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/328)
- [`docs/s8/rig-replay.md`](docs/s8/rig-replay.md): Use private practice cards and replay MIC 2, Next Up and Coach without live OSC. [#220](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/220) [#149](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/149) [#164](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/164) [#146](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/146) [#168](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/168)
- [`docs/s8/upstream-workflow.md`](docs/s8/upstream-workflow.md): Remotes, branches, commit separation and the upstream pull-request procedure.
- [`docs/s8/user-guide.md`](docs/s8/user-guide.md): Operating the Kontrol S8 with djay Pro: V1 setup and controls, plus DJ Rig setup, protected Browse, recovery and limits. [#19](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/19) [#16](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/16) [#101](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/101) [#141](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/141) [#146](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/146) [#147](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/147) [#149](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/149) [#160](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/160) [#162](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/162) [#168](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/168) [#176](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/176) [#177](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/177) [#178](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/178) [#179](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/179) [#186](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/186) [#223](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/223) [#300](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/300) [#340](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/340) [#348](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/348) [#352](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/352) [#354](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/354) [#355](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/355) [#356](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/356) [#357](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/357) [#358](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/358) [#362](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/362)

<?/catalog?>

### Validation records

<?catalog
glob:
  - "docs/s8/**/*.md"
where: 'type: "validation"'
sort: path
header: "\n"
row-expr: |
  "- [`\(filename)`](\(filename)): \(summary)" + strings.Join(
    [for i in issues {" [#\(i)](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/\(i))"}],
    ""
  )
footer: "\n"
?>

- [`docs/s8/agent-stop-validation.md`](docs/s8/agent-stop-validation.md): Phase 0: what changes when NIHardwareAgent stops, and the attended check (agent-stop-check.sh). [#32](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/32)
- [`docs/s8/audience-207-validation.md`](docs/s8/audience-207-validation.md): Private S8 and Apple TV checks on DJ Rig build 207, with missing artwork and untested release gates. [#187](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/187) [#331](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/331) [#332](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/332) [#334](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/334) [#335](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/335) [#347](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/347) [#348](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/348) [#349](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/349) [#354](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/354) [#355](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/355) [#356](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/356) [#357](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/357) [#358](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/358) [#362](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/362) [#363](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/363)
- [`docs/s8/deck-data-validation.md`](docs/s8/deck-data-validation.md): The attended check of live djay deck data on the panels: plan, expected pictures and the run on the S8. [#45](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/45)
- [`docs/s8/deck-pages-time-validation.md`](docs/s8/deck-pages-time-validation.md): The deck page time handling: the paused-deck fix and Four Decks, and the cut-off time label. [#80](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/80) [#83](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/83)
- [`docs/s8/display-buttons-validation.md`](docs/s8/display-buttons-validation.md): The stand-in test and the attended run of the display buttons on the S8. [#51](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/51)
- [`docs/s8/dj-rig-0.7.0-validation.md`](docs/s8/dj-rig-0.7.0-validation.md): Attended S8 results on 0.6.0 builds and the paused live djay check on DJ Rig 0.7.0. [#146](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/146) [#147](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/147) [#149](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/149) [#164](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/164) [#165](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/165) [#215](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/215) [#216](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/216) [#218](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/218) [#220](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/220) [#248](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/248) [#251](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/251) [#252](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/252) [#253](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/253) [#254](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/254)
- [`docs/s8/djay-action-keys-6.0.2.md`](docs/s8/djay-action-keys-6.0.2.md): djay Pro 6.0.2 preset inventory, S8 key comparison, and TrackSense MIDI Learn evidence. [#144](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/144) [#166](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/166)
- [`docs/s8/evan-layout-validation.md`](docs/s8/evan-layout-validation.md): Checks of the Evan S8 layout: scripted djay check and the attended S8 run of 2026-11-20, with the changes they asked for. [#65](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/65)
- [`docs/s8/exact-load-validation.md`](docs/s8/exact-load-validation.md): Protected local Browse setup, refusal and recovery, plus historical experiments binding djay rows to exact recordings. [#160](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/160) [#300](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/300)
- [`docs/s8/input-capture-rows.md`](docs/s8/input-capture-rows.md): Per-control results of the agent-stopped S8 input capture: field, observed range and status for all 191 checklist rows. [#10](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/10)
- [`docs/s8/input-capture.md`](docs/s8/input-capture.md): Passive HID and MIDI capture in Controller Editor MIDI mode: controls without MIDI and undocumented bytes. [#10](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/10)
- [`docs/s8/led-feedback-causes.md`](docs/s8/led-feedback-causes.md): Causes of the rows that differed in the attended LED feedback runs of 2026-11-11, with the evidence for each, and the check of the fixes against djay without the S8. [#22](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/22) [#23](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/23)
- [`docs/s8/led-feedback-validation.md`](docs/s8/led-feedback-validation.md): Plan and record of the attended run of 2026-11-11 for the S8 deck LEDs driven by --s8-leds from djay feedback (led-feedback-check.sh). [#22](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/22) [#23](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/23)
- [`docs/s8/led-output-validation.md`](docs/s8/led-output-validation.md): Attended LED output check on the S8: the deck and mixer step plans and, once run, the answers (led-check.sh). [#21](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/21) [#24](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/24)
- [`docs/s8/led-probe-plan-2026-12.md`](docs/s8/led-probe-plan-2026-12.md): S8 mixer, MIC 2 and strip LED probes: approved steps, 2026-12-16 results and recovery. [#123](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/123) [#149](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/149) [#167](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/167) [#220](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/220)
- [`docs/s8/panel-views-validation.md`](docs/s8/panel-views-validation.md): The attended runs of the panel views on the S8, on djay 5 and on djay 6. [#27](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/27) [#89](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/89) [#90](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/90) [#143](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/143) [#154](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/154) [#155](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/155) [#156](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/156)
- [`docs/s8/rig-overnight-validation.md`](docs/s8/rig-overnight-validation.md): Offline DJ Rig previews and morning checks for independent panels, controls and shows. [#90](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/90) [#101](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/101) [#158](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/158) [#160](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/160) [#162](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/162) [#163](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/163) [#164](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/164) [#176](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/176) [#177](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/177) [#179](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/179) [#180](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/180) [#182](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/182) [#184](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/184) [#185](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/185) [#186](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/186)
- [`docs/s8/screen-claim-validation.md`](docs/s8/screen-claim-validation.md): Phase 1: claiming interface 6 without transfers (screen-claim-check.sh). [#33](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/33)
- [`docs/s8/screen-frame-validation.md`](docs/s8/screen-frame-validation.md): Phases 2 to 4: first frames, colour order and a full uncompressed frame (screen-frame-check.sh). [#34](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/34) [#35](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/35)
- [`docs/s8/screen-stream-expected.md`](docs/s8/screen-stream-expected.md): Pictures of what each phase 5 step should show, decoded from the frames the tool sends (mise run s8:phase5-images). [#43](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/43)
- [`docs/s8/screen-stream-validation.md`](docs/s8/screen-stream-validation.md): Phase 5: repeated frames with a held claim, the transfer ceiling, partial updates and the exit state (screen-stream-check.sh, shared helpers in screen-lib.sh). [#43](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/43)
- [`docs/s8/screen-transport-validation.md`](docs/s8/screen-transport-validation.md): The attended check of the screen transport on the S8. [#44](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/44)
- [`docs/s8/translator-validation.md`](docs/s8/translator-validation.md): What the input-to-MIDI translator tests cover, their limits, and the attended checks of 2026-11-10. [#15](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/15) [#346](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/346)

<?/catalog?>

### Captures

<?catalog
glob:
  - "docs/s8/**/*.md"
where: 'type: "capture"'
sort: path
header: "\n"
row-expr: |
  "- [`\(filename)`](\(filename)): \(summary)" + strings.Join(
    [for i in issues {" [#\(i)](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/\(i))"}],
    ""
  )
footer: "\n"
?>

- [`docs/s8/captures/2026-11-09-input-capture/README.md`](docs/s8/captures/2026-11-09-input-capture/README.md): Recovered logs of the agent-stopped input capture of 2026-11-09. [#10](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/10)
- [`docs/s8/captures/batch-270/cards/README.md`](docs/s8/captures/batch-270/cards/README.md): Morning swipe cards and offline panel examples for the attended DJ Rig release check. [#270](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/270)
- [`docs/s8/captures/batch-270/README-220.md`](docs/s8/captures/batch-270/README-220.md): NEXT UP leader on live A and the missing player evidence for C/D waveform joins. [#270](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/270) [#220](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/220)
- [`docs/s8/captures/batch-270/README-g1.md`](docs/s8/captures/batch-270/README-g1.md): Attended S8 start, handoff and title recovery results for DJ Rig builds 157 and 161. [#270](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/270) [#254](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/254) [#251](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/251) [#271](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/271)
- [`docs/s8/captures/batch-270/README-g2.md`](docs/s8/captures/batch-270/README-g2.md): DJ Rig show promotions and restore with paused Tranki and Duro on the Mac. [#270](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/270) [#222](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/222)
- [`docs/s8/captures/batch-270/README-g3.md`](docs/s8/captures/batch-270/README-g3.md): Four-deck mirror comparisons and Tranki reset pictures before attended Browse loads. [#270](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/270) [#222](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/222) [#254](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/254) [#279](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/279)
- [`docs/s8/captures/batch-270/README-g4.md`](docs/s8/captures/batch-270/README-g4.md): Protected Browse load setups, paused recordings and guard pictures for the S8. [#270](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/270) [#252](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/252) [#217](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/217)
- [`docs/s8/captures/batch-270/README-g5.md`](docs/s8/captures/batch-270/README-g5.md): Coach key, signed tempo differences and stems on both Mac mirrors, then live titles. [#270](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/270) [#253](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/253)
- [`docs/s8/captures/batch-270/README-g6.md`](docs/s8/captures/batch-270/README-g6.md): Browse source returns, search cancellation and file recovery in the Mac mirror. [#270](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/270) [#217](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/217)
- [`docs/s8/captures/batch-270/README-library.md`](docs/s8/captures/batch-270/README-library.md): Local djay tracks, missing files and the four-deck reset for batch 270. [#270](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/270) [#217](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/217) [#252](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/252) [#254](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/254)
- [`docs/s8/captures/batch-270/README-tier3.md`](docs/s8/captures/batch-270/README-tier3.md): Attended S8 results for DJ Rig 0.8.0, including retries, open cards and final restore. [#270](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/270)
- [`docs/s8/captures/djay-check-20261111T003350Z/README.md`](docs/s8/captures/djay-check-20261111T003350Z/README.md): Deck page against djay on 2026-11-10: cue points, analysis and the One Deck view. [#92](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/92) [#93](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/93) [#94](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/94) [#95](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/95)
- [`docs/s8/captures/hid-descriptor-20261111/README.md`](docs/s8/captures/hid-descriptor-20261111/README.md): The S8 interface 5 HID report descriptor read from the IORegistry, with its parser and report table. [#21](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/21)
- [`docs/s8/captures/led-feedback-20261111T101037Z/README.md`](docs/s8/captures/led-feedback-20261111T101037Z/README.md): Attended run of the S8 deck LEDs driven by --s8-leds on 2026-11-11: notes, events, snapshots and bridge log. [#22](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/22) [#23](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/23)
- [`docs/s8/captures/led-feedback-20261111T111755Z/README.md`](docs/s8/captures/led-feedback-20261111T111755Z/README.md): Second attended run of the S8 deck LEDs driven by --s8-leds on 2026-11-11, rows L3 L7 L9 L11 L15-L20 and L22-L24: notes, events, snapshots and bridge log. [#22](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/22) [#23](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/23)
- [`docs/s8/captures/led-feedback-debug-20261111T120000Z/README.md`](docs/s8/captures/led-feedback-debug-20261111T120000Z/README.md): Feedback capture of djay on the virtual port only, mapping r7, 2026-11-11 about 10:54Z: no S8 opened. [#22](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/22) [#23](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/23)
- [`docs/s8/captures/led-feedback-djay-20261111T110300Z/README.md`](docs/s8/captures/led-feedback-djay-20261111T110300Z/README.md): Feedback capture of djay on the virtual port only, mapping r8, 2026-11-11: cue tokens and progress steps. [#22](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/22) [#23](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/23)
- [`docs/s8/captures/led-feedback-djay-20261111T114000Z/README.md`](docs/s8/captures/led-feedback-djay-20261111T114000Z/README.md): Djay's feedback on the virtual port with mapping r8 at 11:39Z on 2026-11-11, three minutes after LED feedback run 2, with a picture of djay's window. [#22](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/22) [#23](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/23)
- [`docs/s8/captures/one-deck-view-20261111T000921Z/README.md`](docs/s8/captures/one-deck-view-20261111T000921Z/README.md): Read-only Accessibility dumps of djay's One Deck view, taken on 2026-11-10. [#93](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/93)
- [`docs/s8/captures/practice-168/README.md`](docs/s8/captures/practice-168/README.md): Private cards, local audience preview and replay against four paused decks in djay. [#168](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/168)

<?/catalog?>

## READMEs next to the code

<?catalog
glob:
  - "**/*.md"
  - "!docs/s8/**"
where: 'type: "readme"'
sort: path
header: "\n"
row-expr: |
  "- [`\(filename)`](\(filename)): \(summary)" + strings.Join(
    [for i in issues {" [#\(i)](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/\(i))"}],
    ""
  )
footer: "\n"
?>

- [`macos/DjayDecks/README.md`](macos/DjayDecks/README.md): Reads djay Pro's decks for the V1 S8 deck page using Accessibility and djay's metadata cache. [#45](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/45)
- [`macos/DjayLibrary/README.md`](macos/DjayLibrary/README.md): Read-only model of djay Pro's media library for S8 screen tools and DJ Rig. [#49](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/49)
- [`macos/S8Host/README.md`](macos/S8Host/README.md): V1 developer host for the Rust bridge, djay sidebar controls, and optional Kontrol S8 screen and LED output. [#27](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/27) [#51](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/51)
- [`macos/S8Views/README.md`](macos/S8Views/README.md): Renders V1 sidebar and deck views and DJ Rig pages as Kontrol S8 screen frames. [#50](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/50) [#162](https://github.com/gootecks/S4MK3-HID-MIDI-BRIDGE/issues/162)

<?/catalog?>

Upstream's own, without summaries:

<?catalog
glob:
  - "macos/*.md"
  - "src/**/*.md"
sort: path
header: "\n"
row: "- [`{filename}`]({filename})"
footer: "\n"
?>

- [`macos/DESIGN.md`](macos/DESIGN.md)
- [`macos/README.md`](macos/README.md)
- [`src/screens/DESIGN.md`](src/screens/DESIGN.md)
- [`src/screens/text/README.md`](src/screens/text/README.md)

<?/catalog?>

## Upstream documents

<?catalog
glob:
  - "docs/*.md"
  - "docs/*/*.md"
  - "!docs/s8/**"
sort: path
header: "\n"
row: "- [`{filename}`]({filename})"
footer: "\n"
?>

- [`docs/app-screen-integration-validation.md`](docs/app-screen-integration-validation.md)
- [`docs/backspin-assist-validation.md`](docs/backspin-assist-validation.md)
- [`docs/backspin-detection-validation.md`](docs/backspin-detection-validation.md)
- [`docs/beta-release-validation.md`](docs/beta-release-validation.md)
- [`docs/bridge-function-reference.md`](docs/bridge-function-reference.md)
- [`docs/configurable-controls.md`](docs/configurable-controls.md)
- [`docs/connectivity-test.md`](docs/connectivity-test.md)
- [`docs/controls-state-sync-validation.md`](docs/controls-state-sync-validation.md)
- [`docs/controls-state-sync.md`](docs/controls-state-sync.md)
- [`docs/design.md`](docs/design.md)
- [`docs/dj-laptop-set-validation.md`](docs/dj-laptop-set-validation.md)
- [`docs/djay-action-reference.md`](docs/djay-action-reference.md)
- [`docs/encoder-capture.md`](docs/encoder-capture.md)
- [`docs/encoder-layout-validation.md`](docs/encoder-layout-validation.md)
- [`docs/full-midi-test.md`](docs/full-midi-test.md)
- [`docs/fx-knob-browsing-validation.md`](docs/fx-knob-browsing-validation.md)
- [`docs/hardware-bridge-research.md`](docs/hardware-bridge-research.md)
- [`docs/images/README.md`](docs/images/README.md)
- [`docs/issues.md`](docs/issues.md)
- [`docs/jog-fader-braking-protocol.md`](docs/jog-fader-braking-protocol.md)
- [`docs/jog-settings-validation.md`](docs/jog-settings-validation.md)
- [`docs/jog-tension-diagnostic.md`](docs/jog-tension-diagnostic.md)
- [`docs/jog-tension-integration.md`](docs/jog-tension-integration.md)
- [`docs/jog-wheel-investigation.md`](docs/jog-wheel-investigation.md)
- [`docs/key-feedback-order-validation.md`](docs/key-feedback-order-validation.md)
- [`docs/led-feedback.md`](docs/led-feedback.md)
- [`docs/led-fx-state-fixes-validation.md`](docs/led-fx-state-fixes-validation.md)
- [`docs/led-mapping-plan.md`](docs/led-mapping-plan.md)
- [`docs/macos-app-qa.md`](docs/macos-app-qa.md)
- [`docs/mapping-audit.md`](docs/mapping-audit.md)
- [`docs/midi-test.md`](docs/midi-test.md)
- [`docs/neural-mix-eq-check.md`](docs/neural-mix-eq-check.md)
- [`docs/release-0.1.1-beta.2.md`](docs/release-0.1.1-beta.2.md)
- [`docs/release-0.1.1-beta.3.md`](docs/release-0.1.1-beta.3.md)
- [`docs/release-0.2.0-beta.1-validation.md`](docs/release-0.2.0-beta.1-validation.md)
- [`docs/release-0.2.0-beta.1.md`](docs/release-0.2.0-beta.1.md)
- [`docs/release-0.2.0-beta.2-validation.md`](docs/release-0.2.0-beta.2-validation.md)
- [`docs/release-0.2.0-beta.2.md`](docs/release-0.2.0-beta.2.md)
- [`docs/release-0.2.1-beta.1-validation.md`](docs/release-0.2.1-beta.1-validation.md)
- [`docs/release-0.2.1-beta.1.md`](docs/release-0.2.1-beta.1.md)
- [`docs/screen-driver-handover-validation.md`](docs/screen-driver-handover-validation.md)
- [`docs/screen-driver-handover.md`](docs/screen-driver-handover.md)
- [`docs/screen-feedback-investigation.md`](docs/screen-feedback-investigation.md)
- [`docs/screen-prototype-validation.md`](docs/screen-prototype-validation.md)
- [`docs/screens.md`](docs/screens.md)
- [`docs/shift-sync-validation.md`](docs/shift-sync-validation.md)
- [`docs/tension-timeout-recovery.md`](docs/tension-timeout-recovery.md)
- [`docs/traktor-djay-comparison.md`](docs/traktor-djay-comparison.md)
- [`docs/traktor-ring-capture.md`](docs/traktor-ring-capture.md)
- [`docs/user-guide.md`](docs/user-guide.md)

<?/catalog?>
