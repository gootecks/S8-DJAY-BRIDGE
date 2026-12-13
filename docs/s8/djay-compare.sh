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
  fixture   Offline. Uncoloured vs colour-resolved cue N on a fixture deck, rendered by the
            current binary and, with --old-preview, by an older one. No djay, no AX.
              --cue-number N         cue number 1-8 (default 7)
              --base FILE            deck snapshot (default panel-views/decks/10-deck.json)
  menus     Print a top-level menu tree (default "View") with checkmarks. Read-only.
              --menu NAME
Options: --help
There is no track or cue setup: load tracks and set cues yourself, attended, then capture.
Needs Accessibility (decks, menus) and Screen Recording (djay window) for the terminal.
The tool never activates djay, switches Spaces, plays, presses Space or selects rows.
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
case "$command" in capture | fixture | menus) ;; *)
    echo "djay-compare: unknown command $command" >&2
    usage >&2
    exit 1
    ;;
esac

preview=${S8_PREVIEW:-}
if [ -z "$preview" ] && [[ $command =~ ^(capture|fixture)$ ]]; then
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
