#!/bin/bash
# Install only the archive produced for the current source revision.
set -euo pipefail
cd "$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"

fail() {
    echo "rig:install: $*" >&2
    exit 1
}

version=$(plutil -extract CFBundleShortVersionString raw macos/DJRig/Info.plist)
revision=$(git rev-parse --short HEAD)
archive="dist/DJ Rig $version $revision.zip"
[ -f "$archive" ] || fail "Run mise run rig:app on a clean checkout first. Missing $archive"
if pgrep -x DJRig > /dev/null; then
    fail "Quit DJ Rig before installing this build."
fi
apps="$HOME/Applications"
destination="$apps/DJ Rig.app"
mkdir -p "$apps"
stage=$(mktemp -d "$apps/.rig-install.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
unpacked="$stage/DJ Rig.app"
ditto -x -k "$archive" "$stage"
codesign --verify --deep --strict "$unpacked"
plist="$unpacked/Contents/Info.plist"
[ "$(plutil -extract CFBundleIdentifier raw "$plist")" = com.gootecks.dj-rig ] || fail "Unexpected application"
[ "$(plutil -extract DJRigCommit raw "$plist")" = "$revision" ] || fail "Archive revision mismatch"
[ "$(plutil -extract CFBundleVersion raw "$plist")" = "$(git rev-list --count HEAD)" ] || fail "Archive build mismatch"
[ -x "$unpacked/Contents/MacOS/djaykit" ] || fail "Missing bundled djaykit"
[ ! -L "$destination" ] || fail "Refusing to replace a symlink: $destination"
if [ -e "$destination" ]; then
    old="$destination/Contents/Info.plist"
    [ "$(plutil -extract CFBundleIdentifier raw "$old")" = com.gootecks.dj-rig ] || fail "Unrelated app at $destination"
    previous=$(mktemp -d "$apps/.rig-previous.XXXXXXXX")
    mv "$destination" "$previous/DJ Rig.previous"
    echo "Previous build preserved at $previous/DJ Rig.previous"
fi
if ! mv -n "$unpacked" "$destination" || [ -e "$unpacked" ]; then
    if [ -n "${previous:-}" ] && [ ! -e "$destination" ]; then
        mv "$previous/DJ Rig.previous" "$destination"
    fi
    fail "Could not install DJ Rig"
fi
echo "Installed $(plutil -extract CFBundleDisplayName raw "$destination/Contents/Info.plist") from $revision"
echo "Open $destination"
