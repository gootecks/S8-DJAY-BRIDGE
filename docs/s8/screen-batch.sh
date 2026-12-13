#!/bin/bash
# Cross-runner batch of attended S8 screen rows (#108): rows from several
# runners in one session, with ONE NIHardwareAgent stop and ONE recovery.
#   bash docs/s8/screen-batch.sh plan RUNNER:ISSUE:ROW...   read-only dry plan
#   bash docs/s8/screen-batch.sh run  RUNNER:ISSUE:ROW...   attended run
# RUNNER is deck (deck-data-check.sh, #45 rows) or panel (panel-views-check.sh,
# #27 rows); ROW is one of that runner's selectable rows (not its stop or
# recovery rows); ISSUE is the issue the answer belongs to, e.g.
#   bash docs/s8/screen-batch.sh plan deck:101:11 panel:90:13 panel:90:14
# Every token is validated before anything is built, locked, stopped or sent,
# by `plan` and `run` alike; nothing in the environment relaxes it. `run`
# SENDS SCREEN FRAMES TO THE S8 and SIGKILLs NIHardwareAgent: run it only with
# the approval the runners' own plans ask for. Runners run in the order they
# first appear, each with only its chosen rows (the runner's `only` rules,
# including its mandatory stop row per started part). Each djay setup question
# is asked when its runner's segment starts. Answering "stop" skips the rest
# and goes to the one recovery. Every answer in notes.txt carries [#ISSUE].
set -euo pipefail
cd "$(git -C "$(dirname "${BASH_SOURCE[0]}")" rev-parse --show-toplevel)"
# Both runners source screen-lib.sh and only define their segment functions
# when sourced; do this before this script sets any state.
# shellcheck source=docs/s8/deck-data-check.sh
source docs/s8/deck-data-check.sh
# shellcheck source=docs/s8/panel-views-check.sh
source docs/s8/panel-views-check.sh

batch_usage() {
    echo "Usage: bash docs/s8/screen-batch.sh plan|run RUNNER:ISSUE:ROW..." >&2
    echo "  RUNNER deck or panel; ISSUE a positive issue number; ROW a selectable row of that runner." >&2
    exit 2
}

batch_die() {
    echo "screen-batch: $*" >&2
    exit 1
}

batch_runners=""
batch_rows_deck="" batch_rows_panel=""
batch_pairs_deck="" batch_pairs_panel=""

batch_live_rows() {
    case "$1" in
        deck) echo "$deck_data_live_rows" ;;
        panel) echo "$panel_live_rows" ;;
    esac
}

batch_name() {
    case "$1" in
        deck) echo deck-data ;;
        panel) echo panel-views ;;
    esac
}

batch_rows_of() {
    case "$1" in
        deck) echo "$batch_rows_deck" ;;
        panel) echo "$batch_rows_panel" ;;
    esac
}

batch_pairs_of() {
    case "$1" in
        deck) echo "$batch_pairs_deck" ;;
        panel) echo "$batch_pairs_panel" ;;
    esac
}

# batch_add TOKEN: validate RUNNER:ISSUE:ROW and record it.
batch_add() {
    local token="$1" runner issue row_id rest
    case "$token" in
        *:*:*:* | *[[:space:]]*) batch_die "bad token '$token': expected RUNNER:ISSUE:ROW" ;;
        *:*:*) ;;
        *) batch_die "bad token '$token': expected RUNNER:ISSUE:ROW" ;;
    esac
    runner="${token%%:*}"
    rest="${token#*:}"
    issue="${rest%%:*}"
    row_id="${rest#*:}"
    case "$runner" in
        deck | panel) ;;
        *) batch_die "unknown runner '$runner' in '$token' (deck or panel)" ;;
    esac
    case "$issue" in
        '' | 0* | *[!0-9]*) batch_die "bad issue '$issue' in '$token': a positive number without leading zero" ;;
    esac
    [ "${#issue}" -le 9 ] || batch_die "bad issue '$issue' in '$token': too long"
    case "$row_id" in
        '' | *[!A-Za-z0-9]*) batch_die "bad row '$row_id' in '$token'" ;;
    esac
    has_row "$(batch_live_rows "$runner")" "$row_id" ||
        batch_die "unknown row '$row_id' for $runner in '$token'. Selectable rows: $(batch_live_rows "$runner")"
    has_row "$(batch_rows_of "$runner")" "$row_id" &&
        batch_die "row $runner:$row_id given twice"
    has_row "$batch_runners" "$runner" || batch_runners="${batch_runners:+$batch_runners }$runner"
    case "$runner" in
        deck)
            batch_rows_deck="${batch_rows_deck:+$batch_rows_deck }$row_id"
            batch_pairs_deck="${batch_pairs_deck:+$batch_pairs_deck }$row_id=$issue"
            ;;
        panel)
            batch_rows_panel="${batch_rows_panel:+$batch_rows_panel }$row_id"
            batch_pairs_panel="${batch_pairs_panel:+$batch_pairs_panel }$row_id=$issue"
            ;;
    esac
}

# batch_issue_list PAIRS: the distinct issues, first seen first, as 101,#90.
batch_issue_list() {
    local pair issue out="" seen=""
    for pair in $1; do
        issue="${pair#*=}"
        has_row "$seen" "$issue" && continue
        seen="${seen:+$seen }$issue"
        out="${out:+$out,#}$issue"
    done
    echo "$out"
}

batch_all_pairs() {
    local runner all=""
    for runner in $batch_runners; do
        all="${all:+$all }$(batch_pairs_of "$runner")"
    done
    echo "$all"
}

# batch_segment RUNNER: make this runner's rows, row issues and tag current.
batch_segment() {
    screen_only="$(batch_rows_of "$1")"
    screen_row_issues="$(batch_pairs_of "$1")"
    screen_issue="$(batch_issue_list "$screen_row_issues")"
}

# batch_call RUNNER FUNCTION [ARG...]: the runner's deck_data_* / panel_* hook.
batch_call() {
    local runner="$1" hook="$2"
    shift 2
    case "$runner" in
        deck) "deck_data_$hook" "$@" ;;
        panel) "panel_$hook" "$@" ;;
    esac
}

batch_cleanup_all() {
    local runner
    for runner in $batch_runners; do
        batch_call "$runner" cleanup
    done
}

batch_plan() {
    local runner count=0 total pair
    total="$(echo "$batch_runners" | wc -w | tr -d ' ')"
    screen_mode=plan
    echo "Batch plan (nothing is run): $total segment(s), one NIHardwareAgent stop and one recovery."
    for runner in $batch_runners; do
        count=$((count + 1))
        batch_segment "$runner"
        printf 'Segment %d: %s, issue(s) #%s\n' "$count" "$(batch_name "$runner")" "$screen_issue"
        printf '  rows:'
        for pair in $screen_row_issues; do
            printf ' %s(#%s)' "${pair%%=*}" "${pair#*=}"
        done
        printf '\n'
        batch_call "$runner" plan
    done
    echo "Recovery (once, after the last segment): rows R1 R2 R3"
}

batch_restore() {
    batch_cleanup_all
    if [ -z "$(agent_pid)" ]; then
        note "Restoring NIHardwareAgent."
        open -g "$bundle"
    fi
    screen_release_lock
}

batch_run() {
    local runner count=0 total stopped="" all_issues
    total="$(echo "$batch_runners" | wc -w | tr -d ' ')"
    all_issues="$(batch_issue_list "$(batch_all_pairs)")"

    [ -t 0 ] || batch_die "run it from an interactive terminal."
    screen_claim_lock
    trap screen_release_lock EXIT
    screen_no_rival_owners
    screen_preflight
    pgrep -f 'djay.app/Contents/MacOS/' > /dev/null || {
        echo "Open djay Pro (library sidebar showing for panel rows, Two Decks for deck rows)."
        exit 1
    }
    pgrep -f 'Controller Editor.app/Contents/MacOS/Controller Editor' > /dev/null ||
        echo "Warning: Controller Editor is not running. Started like this, the S8 was once dark and unusable; see docs/s8/translator-validation.md."

    screen_build_context
    for runner in $batch_runners; do
        batch_segment "$runner"
        batch_call "$runner" build
    done

    screen_init screen-batch
    # Refuse before anything is stopped or sent when djay cannot be read.
    for runner in $batch_runners; do
        batch_segment "$runner"
        if ! batch_call "$runner" precheck "$run/precheck-$runner.txt"; then
            echo "Open djay and give this terminal Accessibility permission, then run again."
            exit 1
        fi
    done

    trap batch_restore EXIT
    trap 'exit 1' TERM HUP
    trap : INT
    snap pre
    screen_issue="$all_issues"
    screen_row_issues=""
    note "Batch (#$all_issues): $total segment(s): $batch_runners. Bridge: $bridge."
    for runner in $batch_runners; do
        note "  $runner: rows $(batch_rows_of "$runner") (issue:row $(batch_pairs_of "$runner"))"
    done
    ask "Before the stop: what do the two S8 panels show?"
    [ "$answer" != stop ] || exit 0

    mark stop
    kill -9 "$pid"
    sleep 1
    snap "stopped+1s"

    for runner in $batch_runners; do
        count=$((count + 1))
        if [ -n "$stopped" ]; then
            screen_issue="$all_issues"
            screen_row_issues=""
            note "Segment $count/$total ($runner) skipped: stop was requested."
            continue
        fi
        batch_segment "$runner"
        answer=""
        note "Segment $count/$total: $(batch_name "$runner"), rows $screen_only."
        mark "segment-$count-$runner"
        batch_call "$runner" banner
        if batch_call "$runner" djay_setup; then
            batch_call "$runner" session
        fi
        [ "$answer" != stop ] || stopped=1
        batch_call "$runner" cleanup
    done

    screen_issue="$all_issues"
    screen_row_issues=""
    mark recover
    [ -n "$(agent_pid)" ] || open -g "$bundle"
    sleep 5
    snap "recovered+5s"
    ask "R1. After recovery: what do the panels show (Controller Editor labels again)?"
    ask "R2. Press left PLAY once. Did djay react? y/n"
    ask "R3. Press display button 1 or 4. Does the NI action work again? y/n"
    mark end
    trap - EXIT INT
    screen_release_lock
    note "Recorded in $run"
}

[ "$#" -ge 1 ] || batch_usage
verb="$1"
shift
case "$verb" in
    plan | run) ;;
    *) batch_usage ;;
esac
[ "$#" -ge 1 ] || batch_usage
for token in "$@"; do
    batch_add "$token"
done

if [ "$verb" = plan ]; then
    batch_plan
else
    batch_run
fi
