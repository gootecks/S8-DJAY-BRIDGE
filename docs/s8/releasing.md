---
summary: Publish DJ Rig versions, release notes and the signed macOS zip.
type: procedure
issues: [214]
---

# Release DJ Rig

DJ Rig (V2) uses tags such as `dj-rig-v0.5.0`. Kontrol S8 Bridge (V1) and the
upstream S4 MK3 Bridge do not use this release process.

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
3. Review the version and the curated entries before merging. The packaged
   evidence gate exempts the single bundle-version line, not other plist edits
   or app changes. The scheduled evidence workflow covers the bot PR even if
   the Actions token did not trigger a pull request run.
4. Merging creates the tag and GitHub release. Communiqué replaces the generated
   release body with editorial notes using the `LLM_GATEWAY` Actions secret. If
   that job fails, use the existing tag to [regenerate the notes](#regenerate-notes).

The first automated release is 0.5.0. Once `dj-rig-v0.5.0` exists, remove
`release-as` from `release-please-config.json`. The next release then uses
the commit history to pick a version.

When no earlier DJ Rig tag exists, notes start after
`14e3167e9a2cd800765ad22778d4cb6013bb1c98`. That is the first fork commit on
`origin`. The upstream merge base is not used.

## Upload the macOS zip

On an Apple Silicon Mac with Xcode and the usual [signing setup](app.md#build),
use a clean checkout and authenticate GitHub CLI as `gootecks`:

```sh
git fetch origin --tags
git switch --detach dj-rig-v0.5.0
docs/s8/rig-release-upload.sh dj-rig-v0.5.0
```

The script checks the tag against the GitHub release, builds DJ Rig through the
normal app build, then uploads the zip to that release. Set `S8_APP_SIGN_IDENTITY`
and `S8_APP_NOTARY_PROFILE` for Developer ID signing and notarization. The build
refuses to replace any previous output. Before rebuilding, move both the matching
`dist/` directory and zip away. If only the upload failed, retry `gh release upload`
with the existing zip.

## Regenerate notes

To regenerate notes, open **Actions → DJ Rig release → Run workflow** on `main`
and enter an existing tag such as `dj-rig-v0.5.0`. The workflow only replaces the
release notes; it does not retag, build, or upload anything.

For the historical 0.1.0–0.4.0 releases, create GitHub releases at the reviewed
historical commits on `main`, in increasing version order. Use the
`dj-rig-vX.Y.Z` naming scheme and verify each tag before running the workflow for
it. Leave the assets empty: the historical bundle version was still 0.1.0, so a
backfilled tag does not prove the existence of a build at that version. Backfill
after 0.5.0 has been tagged so those releases do not affect bootstrapping.
