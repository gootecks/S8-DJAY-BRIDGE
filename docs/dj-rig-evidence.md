---
summary: "Issue proof for packaged DJ Rig changes and required status setup."
type: procedure
issues: [192]
---

# DJ Rig packaged evidence

Before opening a DJ Rig PR, build and launch the actual packaged `DJ Rig.app` from the
exact clean head commit. Load two distinct tracks in live djay. Take a screenshot of the
running DJ Rig window that clearly shows a loaded track title on each deck. Do not use
preview, replay, fixtures, an older build, an empty deck, or a screenshot of djay alone.
An evidence PR or commit is not a substitute for the issue comment.

On the branch introducing DJ Rig, run the packaged-app smoke check with the actual
visible track titles:

```sh
mise run rig:smoke "Left title" "Right title"
```

If you opened a draft before recording evidence, do not mark it ready until the issue
comment and its PR link are in place. After a push or revocation, return the PR to draft,
post a fresh signoff for the current head, update the link, then mark ready again. A
comment posted in the same second as opening or marking ready does not count as earlier.

## Sign the linked issue

A human with current write or higher access to `gootecks/S8-DJAY-BRIDGE` must check that
this is the screenshot for the issue and commit. Check the packaged app's
`CFBundleShortVersionString`, numeric `CFBundleVersion` and `DJRigCommit` in
`Contents/Info.plist` against the version, build and exact head. If the bundle shows an
abbreviated commit, verify it came from that clean full SHA. The status cannot read the
pixels, tell live djay from replay, verify what was launched, or judge issue relevance;
that is what the human signs. Do not post on a different issue or on the PR thread.

Post the following as Markdown, with the values replaced, not inside a code fence. Do
not edit the comment after posting it. To correct it, post a new one and relink the PR.

```markdown
DJ Rig packaged evidence
Issue: #192
Head: aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
Version: 0.1.0
Build: 876
Left track: First visible track title
Right track: Different visible track title
I verified the actual packaged DJ Rig window for this issue and head, with distinct tracks loaded in live djay, not replay or fixtures.
![DJ Rig packaged window](PNG_URL)
```

Replace `PNG_URL` with one of the following (PNG, at most 10 MiB, anonymously readable):

- A GitHub upload URL of the form `https://github.com/user-attachments/assets/<uuid>`.
  If GitHub inserts an HTML image, use its URL in the Markdown embed shown above.
- A raw URL in `gootecks/S8-DJAY-BRIDGE`, pinned to a full 40-character **media commit**
  under `docs/s8/captures/`. Keep the media commit reachable on a separate evidence
  branch if needed. The media SHA can differ from the tested app SHA so uploading the
  PNG does not change the head under test. Do not use a branch, tag, or external URL.

In the PR description, link exactly that comment and the same issue number on their own
lines. Use `Closes` in place of `Refs` when appropriate. For example:

```markdown
Refs #192
DJ Rig evidence: https://github.com/gootecks/S8-DJAY-BRIDGE/issues/192#issuecomment-123
```

## Scope

Evidence applies to `main` PRs in `gootecks/S8-DJAY-BRIDGE` that change any of:

- `macos/DJRig/`, the shared `macos/S8Views/`, `macos/S8App/AgentControl.swift`,
  `macos/Package.swift` or `macos/Assets/AppIcon.png`.
- The Rust executable shipped in the app: `src/`, `Cargo.toml`, `Cargo.lock`, `build.rs`,
  `.cargo/`, `rust-toolchain` or `rust-toolchain.toml`.
- The build entry point `mise.toml`, `docs/s8/app-build.sh`, its packaged deck resource
  `docs/s8/fixtures/panel-views/decks/10-deck.json`, the frozen revisions in
  `docs/s8/mappings/`, or the `docs/s8/rig-djaykit*`, `docs/s8/rig-install*` and
  `docs/s8/rig-smoke*` scripts and support files.
- Package, packaging or release workflows named with a `dj-rig-`, `rig-`, or `s8-`
  prefix, followed by `package`, `packaging`, or `release` and an optional suffix.

Markdown carried under a scoped directory is excluded. Deletions and both sides of
renames count. Doc-only, evidence media, other app-only and standalone test-only
changes pass as not applicable. Update the scope on trusted `main` before introducing a
packaging entry point outside it. If GitHub truncates the changed-file list, the status
fails rather than treating the PR as unrelated.

## Enable the required status

A repository administrator must enable GitHub Actions on the fork. Allow the pinned
`actions/checkout` action and the workflow's declared permissions. Do not grant forks a
write token for regular pull request workflows or add any PAT or secret for this gate.

1. Review and merge this workflow and script into the fork's default branch, `main`,
   **before** requiring the status. PR content cannot install or change the policy for
   itself. Base branches without adoption are not covered.
2. With an open `main` PR, run **Reconcile DJ Rig packaged evidence** from `main` in
   Actions if no status has appeared yet. Confirm `DJ Rig packaged evidence` is present
   on its current head. Confirm both a fork PR and an unrelated PR report correctly.
3. In the active ruleset or branch protection for `main`, require the exact status
   **DJ Rig packaged evidence**. Select **GitHub Actions** as the expected source when
   available. Do not require the separate workflow job named `reconcile`. Require pull
   requests to update `main`, remove routine bypasses, and protect changes to the gate
   with trusted review. The workflow does not support merge queue checks.

The gate uses trusted base code and GitHub API data; it never checks out or executes
anything from a PR head. Issue comment changes and deletions, issue events, PR edits and
pushes trigger fresh reconciliation. Scheduled reconciliation checks for missed events,
image outages and changes in reviewer access. A new head needs its own result. The same
head shared by more than one open `main` PR passes only if every associated PR passes.

GitHub does not let this status prevent opening a PR or clicking **Ready for review**.
The repository rule applies before those actions. The check enforces signoff timing at
merge. Revocation is asynchronous: GitHub may briefly display the previous result while
Actions queues a run, or during a GitHub outage. Do not merge on a stale result; after a
change or failed run, wait for a fresh reconciliation before merging. Do not enable
unattended merge paths if they could merge during that interval.

## Offline verification

From the repository root, without credentials or network access:

```sh
python3 -B -m unittest discover -s .github/scripts -p 'test_dj_rig_evidence.py'
```

The fixtures cover the status on a fork head, a correctly skipped PR, post-ready
signoff, edits, deletion, new heads, and untrusted or invalid evidence. They do not
replace the live GitHub activation checks or the packaged-app observation.
