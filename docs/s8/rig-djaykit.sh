#!/bin/bash
# Install the DJ Rig OSC producer into an unsigned, staged app. The caller signs the app.
set -euo pipefail

fail() {
    echo "rig-djaykit: $*" >&2
    exit 1
}
[ "$#" -eq 2 ] || fail 'usage: rig-djaykit.sh "/absolute/path/to/DJ Rig.app" signing-identity'
app="$1"
identity="$2"
case "$app" in
    /*.app) ;;
    *) fail 'the staged app path must be absolute and end in .app' ;;
esac
[ -d "$app/Contents/MacOS" ] || fail "missing staged Contents/MacOS in $app"
[ -n "$identity" ] || fail 'pass a signing identity, or - for ad-hoc signing'
[ "$(uname -sm)" = 'Darwin arm64' ] || fail 'build on an Apple Silicon Mac'
command -v uv > /dev/null || fail 'install uv to build the bundled Python executable'
source="${DJAYKIT_SOURCE:-}"
[ -n "$source" ] || fail 'set DJAYKIT_SOURCE to the pinned local djaykit snapshot (907cb1c902c04cf27a527381bc3465723917442a)'
script_dir="$(cd "$(dirname "$0")" && pwd -P)"
producer="$app/Contents/MacOS/djaykit"
notices="$app/Contents/Resources/DjayKitNotices"
[ ! -e "$producer" ] && [ ! -L "$producer" ] || fail "$producer already exists"
[ ! -e "$notices" ] && [ ! -L "$notices" ] || fail "$notices already exists"

temp_root="${TMPDIR:-/tmp}"
work="$(mktemp -d "${temp_root%/}/rig-djaykit.XXXXXXXX")"
trap 'rm -rf "$work"' EXIT
/usr/bin/python3 -I "$script_dir/rig-djaykit-build.py" stage "$source" "$work/source"
cd "$work"

signing=()
if [ "$identity" != - ]; then
    # Meet codesign's own identity matching rules and fail before downloading anything.
    cp /usr/bin/true signing-probe
    codesign --force --sign "$identity" --timestamp=none signing-probe
    signing=(--codesign-identity "$identity")
fi

fetch() {
    local url="$1" hash="$2" destination="$3"
    curl -qfsSL --retry 2 "$url" -o "$destination"
    printf '%s  %s\n' "$hash" "$destination" | shasum -a 256 --check --status ||
        fail "checksum mismatch: $destination"
}
# The full public runtime archive supplies the interpreter and its bundled dependency notices.
fetch 'https://releases.astral.sh/github/python-build-standalone/releases/download/20261013/cpython-3.14.8%2B20261013-aarch64-apple-darwin-pgo%2Blto-full.tar.zst' \
    5806ddb9d95d73796c87e1aeb45bf7ec984d08ae9eb94f9020436052b32ce498 runtime.tar.zst
tar -xf runtime.tar.zst python/install python/licenses
# This runtime's metadata lists the Zstandard notice, but the release omitted the file.
fetch 'https://raw.githubusercontent.com/facebook/zstd/v1.5.7/LICENSE' \
    7055266497633c9025b777c78eb7235af13922117480ed5c674677adc381c9d8 python/licenses/LICENSE.zstd.txt

unset PYTHONHOME PYTHONPATH UV_INDEX UV_DEFAULT_INDEX UV_INDEX_URL UV_EXTRA_INDEX_URL UV_FIND_LINKS
uv --no-config venv --python "$work/python/install/bin/python3.14" "$work/venv"
python="$work/venv/bin/python"
uv --no-config pip sync --python "$python" --default-index https://pypi.org/simple \
    --keyring-provider disabled --only-binary :all: \
    --require-hashes "$script_dir/rig-djaykit-requirements.txt"
"$python" -I "$script_dir/rig-djaykit-build.py" notices python/licenses

cat > entry.py << 'PY'
import argparse

from djaykit.osc import receiver

parser = argparse.ArgumentParser(prog="djaykit")
receiver.register(parser.add_subparsers(dest="command", required=True))
args = parser.parse_args()
raise SystemExit(args.fn(args))
PY

# PyInstaller must sign the Mach-O images *inside* the archive with the same identity.
# The caller signs the installed helper and seals the outer app after this returns.
PYINSTALLER_CONFIG_DIR="$work/cache" "$python" -I -m PyInstaller \
    --noconfirm --onefile --target-arch arm64 --name djaykit \
    --paths source --add-data 'source/djaykit/live:djaykit/live' \
    --collect-submodules websockets --exclude-module tkinter \
    ${signing[@]+"${signing[@]}"} entry.py
[ "$(lipo -archs dist/djaykit)" = arm64 ] || fail 'expected an arm64 executable'
codesign --verify --strict dist/djaykit
mkdir -p "$app/Contents/Resources"
cp -R python/licenses "$notices"
install -m 755 dist/djaykit "$producer"
