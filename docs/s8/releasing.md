---
summary: Publish DJ Rig versions, release notes and the signed macOS zip.
type: procedure
issues: [214, 326, 327, 328]
---

# Release DJ Rig

DJ Rig (V2) uses `dj-rig-vX.Y.Z` tags. The V1 menu-bar app and kit and the
upstream S4 MK3 Bridge are not DJ Rig release assets.

## Review and merge the release pull request

1. Add user-facing changes to `CHANGELOG.md` under `## [Unreleased]` as you work.
   Use conventional commits, including the pull request title when squash merging.
   A `fix:` bumps the patch. A `feat:` bumps the minor; below 1.0, a breaking
   change also bumps the minor rather than moving to 1.0.
2. A push to `main` runs the **DJ Rig release** workflow. Release Please updates
   the release pull request with the new `CFBundleShortVersionString` and manifest.
   A second job moves the curated changelog entries under the dated version
   heading and leaves a fresh `## [Unreleased]` for the next release. It reapplies
   the promotion after Release Please rewrites the branch.
3. Wait for the **DJ Rig release** run on `main`. The bot's PR shows no checks
   because updates made with the Actions token trigger no workflows on that PR.
   Review the included changes, version in `macos/DJRig/Info.plist` and
   `.release-please-manifest.json`, and the promoted `CHANGELOG.md`.
4. [Get approval to merge](../../AGENTS.md#approvals). After merge, the next workflow
   run creates the tag and release, but no macOS zip. Communiqué replaces the
   generated body using the `LLM_GATEWAY` Actions secret. If its job fails, use
   the existing tag to [regenerate the notes](#regenerate-notes).

The first automated release was 0.5.0, forced with `release-as`, which was
removed once `dj-rig-v0.5.0` existed. Later releases use the commit history
to pick a version.

When no earlier DJ Rig tag exists, notes start after
`14e3167e9a2cd800765ad22778d4cb6013bb1c98`. That is the first fork commit on
`origin`. The upstream merge base is not used.

## Upload the macOS zip

Use an Apple Silicon Mac with Xcode, mise, uv, space for the build and GitHub CLI
signed in as `gootecks`. Fetch the tag and use a dedicated detached checkout.
Read `docs/s8/rig-djaykit.sh` **at that tag** for the private djaykit pin and set
`DJAYKIT_SOURCE` to the matching local snapshot. For example, for 0.9.2:

```sh
git fetch origin --tags
git worktree add --detach ../rig-v0.9.2-upload dj-rig-v0.9.2
cd ../rig-v0.9.2-upload
mise trust
DJAYKIT_SOURCE=/path/to/pinned/djaykit mise run rig:release-upload dj-rig-v0.9.2
```

The script requires a clean tree, including untracked files. It checks the local
tag, bundle version and remote release commit before running the normal app build.
It selects the `gootecks` CLI account itself and uploads the zip to the existing
release, replacing an asset of the same name if present. Use the
[app signing variables](app.md#signing). Do not describe Apple Development or
ad hoc signing as Developer ID signing or notarization.

The build refuses to replace an existing output directory or zip. Move both
matching outputs away before rebuilding. If only upload failed, use the verified
existing zip with `gh release upload` instead of rebuilding. Use the `gootecks`
account and `-R gootecks/S8-DJAY-BRIDGE`; confirm an existing asset before replacing it.

### Verify the uploaded asset

Download the published zip to a fresh directory. Match its `shasum -a 256`
against the asset digest reported by `gh release view <tag> --json assets`.
Extract with `ditto -x -k` and run `codesign --verify --deep --strict` on the
app. Verify the signing authority and arm64 architecture.

Read the app's `Info.plist` with `plutil`. Match `CFBundleShortVersionString`
to the tag version. Check `CFBundleVersion` against the commit count and
`DJRigCommit` against the short hash. Use the hash to identify the build.
An older branch build can have a higher count. Check both mappings in
`Contents/Resources/Mappings/`.

The [0.9.2 release](https://github.com/gootecks/S8-DJAY-BRIDGE/releases/tag/dj-rig-v0.9.2)
zip is build 186 at `d606576`, signed with Apple Development for arm64, not
notarized, with Default r9 and Evan r5. This is package verification, not
clean-Mac qualification or a performance-ready decision. The 0.9.1 S8 batch
([#323](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/323)) does not cover
the 0.9.2 changes awaiting
[physical readability and stale-recovery checks](https://github.com/gootecks/S8-DJAY-BRIDGE/issues/328).

## Regenerate notes

To regenerate notes, open **Actions → DJ Rig release → Run workflow** on `main`
and enter an existing tag such as `dj-rig-v0.9.2`. The workflow replaces the
release body; it does not retag, build, or upload anything. Review the result and
restore any verified signing, first-open and hardware caveats that it removed.

For the historical 0.1.0–0.4.0 releases, create GitHub releases at the reviewed
historical commits on `main`, in increasing version order. Use the
`dj-rig-vX.Y.Z` naming scheme and verify each tag before running the workflow for
it. Leave the assets empty: the historical bundle version was still 0.1.0, so a
backfilled tag does not prove the existence of a build at that version. Backfill
after 0.5.0 has been tagged so those releases do not affect bootstrapping.
