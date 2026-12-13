#!/bin/bash
# Read only: no launching hardware, changing djay, or posting evidence.
set -euo pipefail
cd "$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"
[ "$#" -eq 2 ] || {
    echo 'Usage: mise run rig:smoke "Left title" "Right title"' >&2
    exit 1
}
app="$HOME/Applications/DJ Rig.app"
revision=$(git rev-parse HEAD)
[ "$(plutil -extract DJRigCommit raw "$app/Contents/Info.plist")" = "$(git rev-parse --short HEAD)" ] || {
    echo 'Install this commit with mise run rig:install first.' >&2
    exit 1
}
codesign --verify --deep --strict "$app"
# Both ports must belong to the same bundled live receiver, never a replay or another service.
owner=$(lsof -nP -t -iUDP:10000 || true)
[[ $owner =~ ^[0-9]+$ ]] &&
    [ "$owner" = "$(lsof -nP -t -iTCP:10002 -sTCP:LISTEN)" ] &&
    [[ $(ps -p "$owner" -o command=) == "$app/Contents/MacOS/djaykit osc "* ]] || {
    echo 'Quit external receivers and open the installed DJ Rig with its own live service.' >&2
    exit 1
}
output="docs/s8/captures/rig-live-$revision"
mkdir -p docs/s8/captures
stage=$(mktemp -d docs/s8/captures/.rig-smoke.XXXXXXXX)
trap 'rm -rf "$stage"' EXIT
swift docs/s8/rig-smoke.swift "$app" "$stage" "$1" "$2"
[ ! -e "$output" ] || {
    echo "Review the existing capture at $output before replacing it." >&2
    exit 1
}
mv "$stage" "$output"
echo "Inspect both pictures at $output. Embed the DJ Rig window on the issue before opening a PR."
