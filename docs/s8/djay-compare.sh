#!/bin/bash
# Software-only comparison of a live djay window with the production S8Preview panels (#108).
# No hardware, no S8 output, no OSC. The default command only reads: it captures the djay
# window, reads the decks over Accessibility, renders them with S8Preview into files and
# writes paired pictures below docs/s8/captures/djay-compare-<command>-<UTC>-<commit>/.
usage() {
    cat << 'EOF'
Usage: bash docs/s8/djay-compare.sh [command] [options]

Commands (default: capture)
  capture   Read-only. Window picture of djay, S8Preview panel per deck, one pair per deck.
              --decks 1,2            decks to read (default 1,2)
              --old-preview PATH     second, older S8Preview binary, read from the same live
                                     decks (for example one built before #103)
              --layout NAME (repeatable)
                                     press View > NAME, then capture. NAME is One Deck, Two Decks
                                     or Four Decks, nothing else. Changes djay's layout; it is
                                     restored and checked at the end, or the run fails loudly
              --restore-layout NAME  layout restored at the end (default: the checked one now)
  steps     MUTATES the test library. Start in Two Decks, paused, Song Loading set to Pause.
              --title TITLE --artist ARTIST
            Show the eight cue pads on deck 2 (bank A). Load Next Track on that deck,
            require the named track with space for a cue, press the first empty pad,
            capture One Deck and return to Two Decks. The track and new cue stay in place.
  fixture   Offline. Uncoloured vs colour-resolved cue N on a fixture deck, rendered by the
            current binary and, with --old-preview, by an older one. No djay, no AX.
              --cue-number N         cue number 1-8 (default 7)
              --base FILE            deck snapshot (default panel-views/decks/10-deck.json)
  menus     Print a top-level menu tree (default "View") with checkmarks. Read-only.
              --menu NAME
Options: --help
Only steps loads a track or sets a cue. Use capture for an existing legacy cue.
Needs Accessibility (decks, menus) and Screen Recording (djay window) for the terminal.
Keep djay visible. View changes deck layouts, not Spaces. Mission Control shortcuts
depend on desktop order and bindings; this tool never sends global keystrokes.
After steps, check deck 2 before retrying, even on failure. Inspect report.txt and
pair-*.png for the new flag, the hidden deck and both decks after returning.

Legacy #101: keep the original cue 7 (51.428 s, no stored colour) on Noche Without You.
Pause it on deck 2 in Two Decks. Compare the parent of #103 with the current checkout:
  git worktree add --detach ../preview-before-103 aa63cf4
  swift build --package-path ../preview-before-103/macos --product S8Preview
  old=$(swift build --package-path ../preview-before-103/macos --show-bin-path)
  bash docs/s8/djay-compare.sh capture --decks 2 --old-preview "$old/S8Preview"
The old parser passes no colour (renderer: amber). At 624150c the legacy parser
supplies teal (#00CCCC). Check both JSON snapshots at that time and compare
pair-current-deck2.png with djay. Offline snapshots bypass both library parsers;
neither the fixture nor a new section cue can reproduce the original live record.
This needs that recording, its saved cue and Screen Recording permission.

Attended plans (no hardware until you remove plan or replace it with run):
  mise run s8:deck-data plan 11 13
  mise run s8:screen-batch plan deck:101:11 deck:93:13 panel:90:13
Get approval for the NIHardwareAgent handoff and screen output first. Omit plan
for deck rows 11/13, stop 15 and recovery 24-26. Replace plan with run for the
batch: also check encoder lag, stop 17, then one recovery R1-R3 instead of 24-26.
Answer stop to skip remaining live rows. See notes.txt for UTC, stream seconds
(n/a outside a stream), layout, visible Space and batch issue tags. Record which
deck was visible in row 13: the probe samples at answer time, not during the switch.
EOF
}

set -euo pipefail
case "${1:-}" in -h | --help)
    usage
    exit 0
    ;;
esac
cd "$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"

command=capture
if [ "$#" -gt 0 ] && [[ $1 != -* ]]; then
    command=$1
    shift
fi
case "$command" in capture | fixture | menus | steps) ;; *)
    echo "djay-compare: unknown command $command" >&2
    usage >&2
    exit 1
    ;;
esac

preview=${S8_PREVIEW:-}
if [ -z "$preview" ] && [[ $command =~ ^(capture|fixture|steps)$ ]]; then
    swift build --package-path macos --product S8Preview > /dev/null
    preview="$(swift build --package-path macos --show-bin-path)/S8Preview"
fi
[ -z "$preview" ] || [ -x "$preview" ] || {
    echo "djay-compare: $preview is not an executable S8Preview" >&2
    exit 1
}

revision=$(git rev-parse --short HEAD)
[ -z "$(git status --porcelain -- macos)" ] || revision="$revision-dirty"
output="docs/s8/captures/djay-compare-$command-$(date -u +%Y%m%dT%H%M%SZ)-$revision"
mkdir -p docs/s8/captures
stage=$(mktemp -d docs/s8/captures/.djay-compare.XXXXXXXX)
trap 'rm -rf "$stage"' EXIT
swift docs/s8/djay-compare.swift "$preview" "$stage" "$command" "$@"
[ -z "$(ls -A "$stage")" ] && exit 0
[ ! -e "$output" ] || {
    echo "Review the existing capture at $output before replacing it." >&2
    exit 1
}
mv "$stage" "$output"
echo "Inspect the pictures at $output before using them as evidence."
