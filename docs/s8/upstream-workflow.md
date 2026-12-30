---
summary: "Remotes, branches, commit separation and the upstream pull-request procedure."
type: procedure
issues: []
---

# Upstream workflow

Two upstream projects matter: the bridge
([jtoronto/S4MK3-HID-MIDI-BRIDGE](https://github.com/jtoronto/S4MK3-HID-MIDI-BRIDGE))
and its protocol layer ([RufusIbiza/Encdr](https://github.com/RufusIbiza/Encdr)).
The aim is to keep S8 work small and separable so useful pieces can be
offered back.

## Remotes

| Remote     | URL                                                     | Use                        |
| ---------- | ------------------------------------------------------- | -------------------------- |
| `origin`   | `https://github.com/gootecks/S8-DJAY-BRIDGE.git`        | Fork; PRs land here.       |
| `upstream` | `https://github.com/jtoronto/S4MK3-HID-MIDI-BRIDGE.git` | Read-only source of truth. |

Set up once per clone:

```sh
git remote add upstream https://github.com/jtoronto/S4MK3-HID-MIDI-BRIDGE.git
git fetch upstream --tags
```

In `../Encdr`, `origin` is `gootecks/Encdr`; add
`https://github.com/RufusIbiza/Encdr.git` as `upstream` the same way before
preparing an Encdr PR.

## Branches

- Never commit directly to `main`. Every change starts from a GitHub issue and
  a branch from `main`: `feat/N-description`, `fix/N-…`, `chore/N-…`,
  `docs/N-…`. PRs into the fork use `Closes #N`.
- Use conventional commits (`feat:`, `fix:`, `chore:`, `docs:`, `test:`,
  `refactor:`). The hk `commit-msg` hook enforces the format. See
  [fork workflow](../../AGENTS.md#fork-workflow) for account and board updates;
  [approval](../../AGENTS.md#approvals) is required to merge any PR.
- Sync upstream through a branch, not by rewriting `main`:

  ```sh
  git fetch upstream --tags
  git checkout -b chore/N-sync-upstream main
  git merge upstream/main
  ```

  Regenerate the upstream-owned file list and related config with
  `mise run upstream:files`, not by hand. Run `mdsmith fix .` if generated
  sections are stale. `mise run check` is read-only; `mise run ci` also runs
  the Rust build and Rust and Swift tests.

## Keeping commits upstreamable

Classify each change before writing it. Issue labels record the class.

| Class            | Label             | Examples                                                                                                                                                                                                                                            |
| ---------------- | ----------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Fork-only        | `fork-only`       | `docs/s8/`, `CHANGELOG.md`, `mise.toml`, `hk.pkl`, `communique.toml`, `fnox.toml`, `.mdsmith.yml`, `.gitattributes`, `.swiftlint.yml`, `.swiftlint-baseline.json`, `.swiftformat`, removal of `rust-toolchain.toml`, fork sections of README/AGENTS |
| Bridge candidate | `upstream:bridge` | Device-profile seam, bug fixes, S4-neutral refactors                                                                                                                                                                                                |
| Encdr candidate  | `upstream:encdr`  | S8 descriptor corrections, LED/screen protocol fixes                                                                                                                                                                                                |
| S8 feature       | `device:s8`       | S8 catalog, mapping, app integration                                                                                                                                                                                                                |

Rules:

1. Never mix classes in one commit. A feature commit must not touch fork-only
   files; record its changelog entry in a separate commit.
2. Upstream candidates keep upstream conventions: existing module layout,
   `AGENTS.md` gates, comment style, user-guide/README audience rules, and no
   reformatting of untouched code or docs.
3. Keep S4 MK3 behaviour byte-identical unless the change is an explicit S4 fix.
   Prove it with the existing test suite and, for mapping changes, an unchanged
   generated S4 mapping.
4. Prefer additive seams (a profile, a second catalog) over renames. Leave
   S4-named identifiers (`S4BridgeApp`, crate name, bundle name) alone unless
   upstream agrees to rename them.
5. Large refactors of files over 500 lines (`src/full/mod.rs`,
   `src/full/mapping.rs`, `macos/S4BridgeApp.swift`, …) are out of scope unless
   a feature needs them; discuss with upstream first.
6. The fork pins Rust in `mise.toml` and has no `rust-toolchain.toml`.
   Upstream branches start from `upstream/main`, which keeps that file; never
   carry the deletion or other tooling commits into them. Fix Swift lint only
   on lines the change touches.

## Offering a change upstream

Follow the upstream gates in [AGENTS.md](../../AGENTS.md#commands).
Get the user's go-ahead before opening an issue or PR on an upstream repository.
Prepare only upstream-candidate commits and check them from the upstream base:

```sh
git fetch upstream
git checkout -b upstream/<topic> upstream/main
git cherry-pick <feature commits>   # never fork-only commits
cargo fmt --all -- --check && cargo clippy --locked --all-targets --all-features -- -D warnings
cargo test --locked && swift test --package-path macos
```

Push the candidate branch to the fork. With approval, open the PR against
`jtoronto/S4MK3-HID-MIDI-BRIDGE:main` from `gootecks:upstream/<topic>`.
For a design-level change (e.g. the device-profile seam, #5), first open an
upstream issue with approval or start a discussion.

## Encdr changes

1. Make the change on a branch in `../Encdr` from `upstream/main` with tests
   for the descriptor or protocol path.
2. Get approval before opening the PR against RufusIbiza/Encdr.
3. Point the bridge at the merged upstream revision. Pinning the gootecks fork
   is a temporary measure only, recorded in the issue and `CHANGELOG.md`.
