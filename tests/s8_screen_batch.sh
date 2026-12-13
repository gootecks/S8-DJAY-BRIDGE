#!/bin/bash
# Read-only tests of docs/s8/screen-batch.sh (#108): plan output, input
# validation, runner plans and answer tagging. Touches no hardware, builds
# nothing and writes only to a temporary directory.
#   bash tests/s8_screen_batch.sh
set -euo pipefail
cd "$(git -C "$(dirname "${BASH_SOURCE[0]}")" rev-parse --show-toplevel)"

batch="docs/s8/screen-batch.sh"
failures=0
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

fail() {
	echo "FAIL: $*" >&2
	failures=$((failures + 1))
}

# refuses PATTERN ARG...: the batch exits non-zero and says PATTERN on stderr.
refuses() {
	local pattern="$1" out
	shift
	if out="$(bash "$batch" "$@" 2>&1 </dev/null)"; then
		fail "accepted: $*"
	elif ! grep -Eq -- "$pattern" <<<"$out"; then
		fail "refused '$*' without /$pattern/: $out"
	fi
}

state() {
	printf '%s\n' docs/s8/captures/*
	[ -e "/tmp/s8-screen-owner-$(id -u).lock" ] && echo lock || echo nolock
}
before="$(state)"

# Dry plan: exact output, exit 0.
expected="Batch plan (nothing is run): 2 segment(s), one NIHardwareAgent stop and one recovery.
Segment 1: deck-data, issue(s) #101
  rows: 11(#101)
A (decks-1-2): rows 11; stop row 15
Segment 2: panel-views, issue(s) #90
  rows: 13(#90) 14(#90)
Library: rows 13 14; stop row 17
Recovery (once, after the last segment): rows R1 R2 R3"
actual="$(bash "$batch" plan deck:101:11 panel:90:13 panel:90:14 2>&1)" || fail "plan exited non-zero"
[ "$actual" = "$expected" ] || fail "plan output differs:
$actual"

# Segments follow the first appearance of a runner; rows keep the runner's order.
actual="$(bash "$batch" plan panel:90:21 deck:7:22 panel:5:2 deck:7:1 2>&1)" || fail "second plan exited non-zero"
grep -q '^Segment 1: panel-views, issue(s) #90,#5$' <<<"$actual" || fail "panel not first: $actual"
grep -q '^Segment 2: deck-data, issue(s) #7$' <<<"$actual" || fail "deck not second: $actual"
grep -q '^Deck: rows 21; stop row 22$' <<<"$actual" || fail "panel deck part missing: $actual"
grep -q '^Library: rows 2; stop row 17$' <<<"$actual" || fail "panel library part missing: $actual"
grep -q '^A (decks-1-2): rows 1; stop row 15$' <<<"$actual" || fail "deck part A missing: $actual"
grep -q '^C (host-deck-2): rows 22; stop row 23$' <<<"$actual" || fail "deck part C missing: $actual"

# Invalid verbs and tokens.
refuses 'Usage'
refuses 'Usage' plan
refuses 'Usage' frobnicate deck:1:1
refuses 'Usage' only deck:1:1
refuses 'bad token' plan deck
refuses 'bad token' plan deck:101
refuses 'bad token' plan deck:101:1:2
refuses 'bad token' plan 'deck:101:1 2'
refuses 'unknown runner' plan nope:101:1
refuses 'unknown runner' plan :101:1
refuses 'bad issue' plan deck::1
refuses 'bad issue' plan deck:0:1
refuses 'bad issue' plan deck:012:1
refuses 'bad issue' plan deck:abc:1
refuses 'bad issue' plan deck:-1:1
refuses 'bad issue' plan deck:1234567890:1
refuses 'bad row' plan deck:101:
refuses 'bad row' plan deck:101:1.2
refuses 'unknown row' plan deck:101:15
refuses 'unknown row' plan deck:101:24
refuses 'unknown row' plan deck:101:99
refuses 'unknown row' plan panel:90:17
refuses 'unknown row' plan panel:90:23
refuses 'unknown row' plan panel:90:only
refuses 'given twice' plan deck:101:11 deck:102:11
refuses 'given twice' plan panel:90:1 panel:90:1
# One bad token anywhere refuses the whole batch, before the others count.
refuses 'unknown row' plan deck:101:11 panel:90:13 panel:90:99

# Nothing in the environment relaxes validation or changes the plan.
for assignment in S8_BATCH_FORCE=1 SCREEN_BATCH_SKIP_VALIDATE=1 TMPDIR="$tmp" NO_COLOR=1; do
	if env "$assignment" bash "$batch" plan deck:0:11 >/dev/null 2>&1; then
		fail "$assignment bypassed validation"
	fi
	out="$(env "$assignment" bash "$batch" plan deck:101:11 panel:90:13 panel:90:14 2>&1)" || fail "$assignment broke the plan"
	[ "$out" = "$expected" ] || fail "$assignment changed the plan"
done

# `run` validates first and refuses without a terminal before any side effect.
refuses 'unknown row' run deck:101:15
refuses 'bad issue' run deck:0:11
refuses 'interactive terminal' run deck:101:11 panel:90:13

# The normal runners keep their plans, subsets and row checks.
actual="$(bash docs/s8/deck-data-check.sh plan only 11 16 2>&1)" || fail "deck-data plan failed"
[ "$actual" = "A (decks-1-2): rows 11; stop row 15
B (decks-3-4): rows 16; stop row 20
Recovery: rows 24 25 26" ] || fail "deck-data plan differs: $actual"
actual="$(bash docs/s8/panel-views-check.sh plan only 13 21 2>&1)" || fail "panel-views plan failed"
[ "$actual" = "Library: rows 13; stop row 17
Deck: rows 21; stop row 22
Recovery: rows 23 24 25" ] || fail "panel-views plan differs: $actual"
if bash docs/s8/deck-data-check.sh plan only 15 >/dev/null 2>&1; then
	fail "deck-data accepted its stop row as a selection"
fi

# Answers are tagged with their issue; untagged without one.
(
	# shellcheck source=docs/s8/screen-lib.sh
	source docs/s8/screen-lib.sh
	run="$tmp/run"
	mkdir -p "$run"
	ask "Plain question?" <<<"plain"
	screen_issue="101,#90"
	screen_row_issues="3=90 4=101"
	row "3. Tagged row?" <<<"yes"
	ask "Segment question?" <<<"segment"
	row "9. Row without a mapping?" <<<"other"
) || fail "tagging fixture failed"
notes="$tmp/run/notes.txt"
grep -qxF 'Plain question?: plain' "$notes" || fail "untagged answer changed: $(cat "$notes")"
grep -qxF '[#90] 3. Tagged row?: yes' "$notes" || fail "row issue missing: $(cat "$notes")"
grep -qxF '[#101,#90] Segment question?: segment' "$notes" || fail "segment issue missing: $(cat "$notes")"
grep -qxF '[#101,#90] 9. Row without a mapping?: other' "$notes" || fail "fallback issue missing: $(cat "$notes")"

# No plan or refusal left a capture directory or a lock behind.
[ "$(state)" = "$before" ] || fail "state changed: $(state)"

if [ "$failures" -gt 0 ]; then
	echo "$failures failure(s)" >&2
	exit 1
fi
echo "screen-batch tests passed"
