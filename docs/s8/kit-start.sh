#!/bin/bash
# Launcher of the S8 kit (#131). `mise run s8:kit` copies it into the kit as
# "Start S8.command"; it runs from the kit folder on a Mac without the
# repository. Procedure: docs/s8/kit.md.
# SENDS SCREEN FRAMES AND, WHEN ASKED, DECK LED REPORTS TO THE S8. Stops
# NIHardwareAgent with TERM and restores it on every exit path.
set -euo pipefail
cd "$(dirname "$0")"

# shellcheck source=docs/s8/ni-handoff.sh
source ./ni-handoff.sh
mappings="$HOME/Music/djay/MIDI Mappings"
host="./S8Host"
bridge="./s4mk3-hid-midi-bridge"

fail() {
    echo "$1"
    exit 1
}
djay_running() { pgrep -f 'djay.app/Contents/MacOS/' > /dev/null; }

[ -t 0 ] || fail "Run this from a Terminal window."
[ "$(uname -m)" = arm64 ] || fail "This kit is built for Apple Silicon Macs."
[ -x "$host" ] && [ -x "$bridge" ] || fail "S8Host or the bridge is missing from $(pwd)."
[ -d "$ni_bundle" ] || fail "NIHardwareAgent is not installed: without it the usual S8 setup cannot be restored."
[ "$(ioreg -r -c IOUSBHostDevice -n 'Traktor Kontrol S8' | grep -c '^+-o Traktor Kontrol S8@')" -eq 1 ] ||
    fail "Connect exactly one Kontrol S8."
if pgrep -i -f 'Traktor.app|Maschine|Komplete Kontrol' > /dev/null; then
    fail "Quit Traktor, Maschine and Komplete Kontrol first."
fi

ni_preflight

read -r -p "Controller layout: Return for Default, e for Evan: " answer
case "$answer" in
    "")
        layout=default
        defaults=(./"Kontrol S8 Bridge r"*.djayMidiMapping)
        [ "${#defaults[@]}" -eq 1 ] || fail "Expected exactly one frozen default mapping."
        mapping="${defaults[0]}"
        ;;
    e | evan)
        layout=evan
        mapping="./Kontrol S8 Bridge Evan r5.djayMidiMapping"
        ;;
    *) fail "Choose Default (Return) or Evan (e)." ;;
esac
[ -f "$mapping" ] || fail "Mapping is missing: $mapping"
name="$(basename "$mapping" .djayMidiMapping)"
[ -d "$mappings" ] || fail "djay's mapping folder is missing: $mappings. Start djay Pro once, then start again."
if [ ! -e "$mappings/$name.djayMidiMapping" ]; then
    if [ "$layout" = evan ]; then
        backup="$HOME/Music/djay/Kontrol S8 Bridge old"
        for old in "$mappings/Kontrol S8 Bridge Evan r4.djayMidiMapping" "$mappings/Kontrol S8 Bridge Evan.djayMidiMapping"; do
            [ -e "$old" ] || continue
            read -r -p "Move $old to $backup for rollback and install Evan r5? [y/N] " answer
            [ "$answer" = y ] || fail "Evan r5 was not installed."
            mkdir -p "$backup"
            mv -n "$old" "$backup/"
            [ ! -e "$old" ] || fail "Backup already exists in $backup. Nothing was overwritten."
        done
    fi
    cp -n "$mapping" "$mappings/"
    echo "Installed the mapping \"$name\" in $mappings."
    if djay_running; then
        fail "Quit djay Pro and open it again so that it sees the mapping, then start again."
    fi
fi

"$host" --check || fail "Nothing was stopped and nothing was sent to the S8."

arguments=(--bridge "$bridge" --screens --layout "$layout")
read -r -p "Deck LEDs from djay? Return for yes, n for no: " answer
[ "$answer" = n ] || arguments+=(--leds)
read -r -p "Deck page on the right panel: 1-4, or Return for the selected track: " answer
case "$answer" in
    [1-4]) arguments+=(--deck "$answer") ;;
    "") ;;
    *) fail "Not a deck: $answer" ;;
esac

mkdir -p logs
log="logs/s8-$(date -u +%Y%m%dT%H%M%SZ).log"

trap ni_restore EXIT
trap 'exit 1' TERM HUP
trap : INT

ni_stop

cat << EOF

In djay Pro: Settings > MIDI, device "Kontrol S8 MIDI Full", mapping "$name".
Move one control on each deck side and one mixer control first: the first
report of each kind only synchronises positions.
Ctrl-C in this window stops the bridge and brings the usual S8 setup back.

EOF
status=0
"$host" "${arguments[@]}" 2>&1 | tee -i "$log" || status=$?

ni_restore
trap - EXIT INT TERM HUP
sleep 5
echo
echo "Log: $(pwd)/$log"
echo "Check that the panels show the Controller Editor labels and that PLAY works with the usual setup."
[ "$status" -ne 130 ] || status=0
exit "$status"
