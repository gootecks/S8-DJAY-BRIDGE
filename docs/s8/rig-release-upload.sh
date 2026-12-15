#!/bin/bash
# Build DJ Rig at a published release tag and attach its zip to GitHub.
# To rebuild, move both the existing output directory and zip out of dist first.
set -euo pipefail

fail() {
    echo "rig-release-upload: $1" >&2
    exit 1
}

usage='usage: rig-release-upload.sh dj-rig-vX.Y.Z'
[ "$#" -eq 1 ] || fail "$usage"
tag="$1"
[[ "$tag" =~ ^dj-rig-v[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "$usage"
version="${tag#dj-rig-v}"
repo='gootecks/S8-DJAY-BRIDGE'

cd "$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"
commit="$(git rev-parse --verify --quiet "refs/tags/$tag^{commit}")" || fail "no local tag $tag"
if git symbolic-ref --quiet HEAD > /dev/null || [ "$(git rev-parse HEAD)" != "$commit" ]; then
    fail "check out the release with git switch --detach $tag"
fi
status="$(git status --porcelain --untracked-files=all)"
[ -z "$status" ] || fail 'the working tree must be clean, including untracked files'
plist_version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' macos/DJRig/Info.plist)"
[ "$plist_version" = "$version" ] || fail "$tag does not match the DJ Rig bundle version $plist_version"

unset GH_TOKEN GITHUB_TOKEN
GH_TOKEN="$(gh auth token --hostname github.com --user gootecks)" || fail 'sign in to gh as gootecks'
export GH_TOKEN GH_HOST=github.com
release_tag="$(gh release view "$tag" -R "$repo" --json tagName --jq .tagName)" ||
    fail "could not find release $tag in $repo"
[ "$release_tag" = "$tag" ] || fail "the GitHub release does not use tag $tag"
remote_commit="$(gh api --hostname github.com "repos/$repo/commits/tags/$tag" --jq .sha)" ||
    fail "could not resolve GitHub tag $tag in $repo"
[ "$remote_commit" = "$commit" ] || fail "local and GitHub tags $tag point to different commits"

short_commit="$(git rev-parse --short HEAD)"
zip="dist/DJ Rig $version $short_commit.zip"
docs/s8/app-build.sh rig
[ -f "$zip" ] || fail "the build did not produce $zip"
gh release upload "$tag" "$zip" --clobber -R "$repo"
