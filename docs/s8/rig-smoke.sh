#!/bin/bash
# Read only: no launching hardware, changing djay, or posting evidence.
# Use the full Decks view with both track titles visible; expand the compact companion first.
set -euo pipefail
cd "$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"
[ "$#" -eq 2 ] || [ "$#" -eq 5 ] || {
    echo 'Usage: rig-smoke.sh "Left title" "Right title" [step PLAYING|PAUSED PLAYING|PAUSED]' >&2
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
if [ "$#" -eq 5 ]; then
    [[ $3 =~ ^[a-z][a-z0-9-]*$ ]] && [[ $4 =~ ^(PLAYING|PAUSED)$ ]] && [[ $5 =~ ^(PLAYING|PAUSED)$ ]] || {
        echo 'Use a lowercase step name and the expected transport on each side.' >&2
        exit 1
    }
    output="docs/s8/captures/rig-transitions-$revision/$3"
fi
mkdir -p "$(dirname "$output")"
stage=$(mktemp -d docs/s8/captures/.rig-smoke.XXXXXXXX)
trap 'rm -rf "$stage"' EXIT
swift docs/s8/rig-smoke.swift "$app" "$stage" "$@"
[ ! -e "$output" ] || {
    echo "Review the existing capture at $output before replacing it." >&2
    exit 1
}
mv "$stage" "$output"
echo "Inspect both pictures at $output. Embed the DJ Rig window on the issue before opening a PR."
