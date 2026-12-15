#!/bin/bash
# Builds Kontrol S8 Bridge.app (#16) by default or DJ Rig.app (#175) with
# the "rig" argument. Both bundle the release bridge and frozen mappings.
# Only the menu-bar app bundles S8Host. Neither build sends anything to the S8.
# Each writes a commit-named directory under dist/ and a zip next to it, and
# refuses to overwrite either. V1 procedure: docs/s8/app.md.
#
# Signing: S8_APP_SIGN_IDENTITY names the codesign identity. Unset, it takes
# the first "Developer ID Application" identity, then "Apple Development",
# then signs ad hoc ("-"). S8_APP_NOTARY_PROFILE names a notarytool keychain
# profile; with a Developer ID identity the zip is notarized and the app
# stapled.
set -euo pipefail
cd "$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"

fail() {
    echo "app-build: $1" >&2
    exit 1
}

[ "$#" -le 1 ] || fail "usage: app-build.sh [rig]"
case "${1:-s8}" in
    s8)
        name="Kontrol S8 Bridge"
        product="S8App"
        commit_key="S8BridgeCommit"
        helpers=(S8Host s4mk3-hid-midi-bridge)
        ;;
    rig)
        name="DJ Rig"
        product="DJRig"
        commit_key="DJRigCommit"
        helpers=(s4mk3-hid-midi-bridge djaykit)
        ;;
    *) fail "usage: app-build.sh [rig]" ;;
esac

[ "$(uname -sm)" = "Darwin arm64" ] || fail "the app is built on an Apple Silicon Mac"
plist="macos/$product/Info.plist"
commit="$(git rev-parse --short HEAD)"
[ -z "$(git status --porcelain --untracked-files=no)" ] || commit="$commit-dirty"
build="$(git rev-list --count HEAD)"
label="$name"
if [ "$product" = DJRig ]; then
    label="$name $(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$plist")"
fi
out="dist/$label $commit"
zip="$out.zip"
refuse_existing() {
    [ ! -e "$1" ] && [ ! -L "$1" ] || fail "$1 exists; move it away first"
}
refuse_existing "$out"
refuse_existing "$zip"

identity="${S8_APP_SIGN_IDENTITY:-}"
if [ -z "$identity" ]; then
    identities="$(security find-identity -v -p codesigning)"
    for kind in "Developer ID Application" "Apple Development"; do
        identity="$(printf '%s\n' "$identities" | sed -nE "s/^ *[0-9]+\) [0-9A-F]+ \"($kind: [^\"]+)\"$/\1/p" | head -1)"
        [ -z "$identity" ] || break
    done
    identity="${identity:--}"
fi

set --
case "$identity" in
    "Developer ID Application:"*) set -- --options runtime --timestamp ;;
esac
notary_profile="${S8_APP_NOTARY_PROFILE:-}"
if [ -n "$notary_profile" ] && [ "$#" -eq 0 ]; then
    fail "notarization needs a Developer ID Application identity, not $identity"
fi

cargo build --locked --release --bin s4mk3-hid-midi-bridge
if [ "$product" = S8App ]; then
    swift build --package-path macos -c release --product S8Host
fi
swift build --package-path macos -c release --product "$product"
bin="$(swift build --package-path macos -c release --show-bin-path)"

mkdir -p dist
stage="$(mktemp -d dist/.s8-app.XXXXXXXX)"
trap 'rm -rf "$stage"' EXIT
app="$stage/$name.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources/Mappings"
cp "$bin/$product" target/release/s4mk3-hid-midi-bridge "$app/Contents/MacOS/"
if [ "$product" = S8App ]; then
    cp "$bin/S8Host" "$app/Contents/MacOS/"
else
    cp docs/s8/fixtures/panel-views/decks/10-deck.json "$app/Contents/Resources/Example.json"
fi
cp "$plist" "$app/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :$commit_key $commit" \
    -c "Set :CFBundleVersion $build" "$app/Contents/Info.plist"
if [ "$product" = DJRig ]; then
    /usr/libexec/PlistBuddy -c "Set :CFBundleName $label ($build)" \
        -c "Set :CFBundleDisplayName $label ($build)" "$app/Contents/Info.plist"
    bash docs/s8/rig-djaykit.sh "$PWD/$app" "$identity"
fi

iconset="$stage/AppIcon.iconset"
mkdir "$iconset"
for size in 16 32 128 256 512; do
    sips -z "$size" "$size" macos/Assets/AppIcon.png --out "$iconset/icon_${size}x${size}.png" > /dev/null
    sips -z $((size * 2)) $((size * 2)) macos/Assets/AppIcon.png \
        --out "$iconset/icon_${size}x${size}@2x.png" > /dev/null
done
iconutil -c icns "$iconset" -o "$app/Contents/Resources/AppIcon.icns"

for binary in "$app"/Contents/MacOS/*; do
    [ "$(lipo -archs "$binary")" = arm64 ] || fail "$binary is not an arm64 executable"
    otool -L "$binary" | awk 'NR > 1 && $1 !~ /^\/System\/Library\// && $1 !~ /^\/usr\/lib\// { print; found = 1 }
        END { exit found }' || fail "$binary links a library that another Mac does not have"
done

# Bundle mappings checked on the S8 in the normal installer directory.
mappings="$app/Contents/Resources/Mappings"
frozen="$(find docs/s8/mappings -name 'Kontrol S8 Bridge r*.djayMidiMapping' | sort -V | tail -1)"
[ -n "$frozen" ] || fail "no frozen Default mapping"
revision="$(basename "$frozen" | sed -E 's/ [0-9]{4}-[0-9]{2}-[0-9]{2}\.djayMidiMapping$//')"
"$app/Contents/MacOS/s4mk3-hid-midi-bridge" --device s8 --generate-mapping "$stage"
cmp -s "$stage/Kontrol S8 Bridge.djayMidiMapping" "$frozen" ||
    fail "the generated Default mapping differs from $frozen; check it on the S8 and freeze a new revision first"
mv "$stage/Kontrol S8 Bridge.djayMidiMapping" "$mappings/$revision.djayMidiMapping"

cp 'docs/s8/mappings/Kontrol S8 Bridge Evan r4 2026-11-20.djayMidiMapping' \
    "$mappings/Kontrol S8 Bridge Evan r4.djayMidiMapping"

if [ "$product" = DJRig ]; then
    # Keep r5 out of Mappings so the installer still selects r4 (#147).
    candidates="$app/Contents/Resources/Mapping Candidates"
    mkdir "$candidates"
    cp 'docs/s8/mappings/Kontrol S8 Bridge Evan r5 2026-12-15.djayMidiMapping' \
        "$candidates/Kontrol S8 Bridge Evan r5.djayMidiMapping"
fi

for binary in "${helpers[@]}"; do
    codesign --force --sign "$identity" "$@" "$app/Contents/MacOS/$binary"
done
codesign --force --sign "$identity" "$@" "$app"
codesign --verify --deep --strict "$app"

archive="$stage/app.zip"
ditto -c -k --norsrc --noextattr --keepParent "$app" "$archive"
if [ -n "$notary_profile" ]; then
    xcrun notarytool submit "$archive" --keychain-profile "$notary_profile" --wait
    xcrun stapler staple "$app"
    rm "$archive"
    ditto -c -k --norsrc --noextattr --keepParent "$app" "$archive"
    codesign --verify --deep --strict "$app"
fi
unzip -tq "$archive"
ditto -x -k "$archive" "$stage/unpacked"
codesign --verify --deep --strict "$stage/unpacked/$name.app"
if [ "$product" = DJRig ]; then
    unpacked="$stage/unpacked/$name.app/Contents"
    [ "$(plutil -extract CFBundleDisplayName raw "$unpacked/Info.plist")" = "$label ($build)" ] ||
        fail "the unpacked app has the wrong display name"
    [ "$(plutil -extract DJRigCommit raw "$unpacked/Info.plist")" = "$commit" ] ||
        fail "the unpacked app has the wrong source revision"
    env -i HOME="$PWD/$stage" PATH=/usr/bin:/bin "$unpacked/MacOS/djaykit" osc --help > "$stage/osc-help"
    grep -q -- '--ws' "$stage/osc-help" || fail "the packaged producer lacks WebSocket support"
fi

refuse_existing "$zip"
mkdir "$out" || fail "could not reserve $out; move any previous build away first"
mv -n "$archive" "$zip"
[ ! -e "$archive" ] || fail "$zip exists; move it away first"
mv "$app" "$out/"

echo "Signed with: $identity"
echo "Created $out/$name.app"
echo "Created $zip"
