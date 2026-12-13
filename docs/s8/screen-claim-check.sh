#!/bin/bash
# Attended screen phase 1 (#33): claim S8 interface 6 for 5 s, no transfers.
# Stops NIHardwareAgent with TERM, runs examples/s8-screen-claim.rs and
# restores the agent. Raw logs go to target/s8-captures/ and stay out of git.
set -euo pipefail
cd "$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"

# shellcheck source=docs/s8/ni-handoff.sh
source docs/s8/ni-handoff.sh
run="target/s8-captures/screen-claim-$(date -u +%Y%m%dT%H%M%SZ)"
mkdir -p "$run"

now_ms() { echo $(($(date +%s) * 1000)); }
mark() { echo "$1 $(now_ms)" >> "$run/events.txt"; }
note() { printf '%s\n' "$1" | tee -a "$run/notes.txt"; }
ask() {
    local answer
    read -r -p "$1 " answer
    printf '%s: %s\n' "$1" "$answer" >> "$run/notes.txt"
}
snap() {
    {
        echo "### $1 $(date -u +%H:%M:%SZ)"
        echo "agent: $(ni_agent_pids | tr '\n' ' ')"
        ioreg -w0 -r -c IOUSBHostDevice -n 'Traktor Kontrol S8' -l |
            grep -E '^[ |]*\+-o|"bInterfaceNumber"|"IOUserClientCreator"' || true
    } >> "$run/snapshots.txt"
}

[ -t 0 ] || {
    echo "Run this from an interactive terminal."
    exit 1
}
[ "$(ioreg -r -c IOUSBHostDevice -n 'Traktor Kontrol S8' | grep -c '^+-o Traktor Kontrol S8@')" -eq 1 ] ||
    {
        echo "Connect exactly one Kontrol S8."
        exit 1
    }
if pgrep -i -f 'Traktor.app|Maschine|Komplete Kontrol' > /dev/null; then
    echo "Quit Traktor, Maschine and Komplete Kontrol first."
    exit 1
fi
ni_preflight

cargo build --locked --quiet --example s8-passive-recorder --example s8-screen-claim
target/debug/examples/s8-passive-recorder --out "$run/recorder.jsonl" --seconds 900 &
recorder=$!
claim=""
restore() {
    [ -z "$claim" ] || kill -INT "$claim" 2> /dev/null || true
    kill -INT "$recorder" 2> /dev/null || true
    ni_restore
}
trap restore EXIT
trap 'exit 1' TERM HUP
sleep 2
snap pre

note "Djay open, no track playing."
mark baseline
ask "Agent running: press left PLAY, CUE A and pad 1 once each, then Enter."

ni_stop
mark stop
sleep 1
snap "stopped+1s"
ask "Agent stopped: press left PLAY, CUE A and pad 1 once each, then Enter."

note "Next: the tool claims interface 6 for 5 s and sends nothing."
ask "During the hold, press left PLAY, CUE A and pad 1 once each. Enter to start."
mark claim
target/debug/examples/s8-screen-claim > "$run/claim.txt" 2>&1 &
claim=$!
sleep 2
snap "claim+2s"
status=0
wait "$claim" || status=$?
claim=""
mark released
note "Claim tool exit status $status:"
tee -a "$run/notes.txt" < "$run/claim.txt"
sleep 1
snap "released+1s"
ask "During or after the hold, did panels, LEDs or audio change? Describe, or 'no'."
ask "Released: press left PLAY, CUE A and pad 1 once each, then Enter."

mark recover
ni_restore
sleep 5
snap "recovered+5s"
ask "After recovery: do the panels show Controller Editor labels again? y/n"
ask "Press left PLAY once, then Enter."
ask "Did Djay react to left PLAY? y/n"
mark end
sleep 1
kill -INT "$recorder"
wait "$recorder" || true
trap - EXIT

edges=$(awk '{ printf "%s{\"name\":\"%s\",\"ms\":%s}", (NR > 1 ? "," : "["), $1, $2 } END { print "]" }' "$run/events.txt")
jq -r --argjson edges "$edges" '
    def window: (.unix_ms) as $ms
        | ([$edges[] | select(.ms <= $ms)] | last | .name) // "before";
    select(.src == "midi" or .src == "hid")
    | "\(window)\t\(.src)\t\(.port // ("report " + (.id | tostring)))\t\(if .src == "midi" then .hex else "" end)"
' "$run/recorder.jsonl" | sort | uniq -c | tee "$run/summary.txt"
note "Recorded in $run"
