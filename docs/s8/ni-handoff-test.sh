#!/bin/bash
# Offline helper tests from the repository root: bash docs/s8/ni-handoff-test.sh
set -euo pipefail

sandbox=$(mktemp -d)
trap 'rm -rf "$sandbox"' EXIT
# Never read the real preference or backup paths.
export HOME="$sandbox/home"
mkdir "$HOME"

fail() {
    printf 'FAIL (%s): %s\n' "$scenario" "$1" >&2
    exit 1
}
expect_failure() { if "$@"; then fail 'expected refusal'; fi; }

# All process operations below are fakes, including Bash's kill builtin.
pgrep() {
    case "$1" in
        -f)
            editor_checks=$((editor_checks + 1))
            [ "$editor_scan_fails" = no ] || return 2
            if [ "$editor_checks" -eq "$editor_starts_on_check" ]; then
                editor_command='/tmp/Native Instruments/Controller Editor.app/Contents/MacOS/Controller Editor'
            fi
            [[ $editor_command =~ $2 ]] && printf '567\n'
            ;;
        -x)
            [ "$2" = NIHardwareAgent ] || fail 'unexpected process lookup'
            [ -n "$agent_pids" ] && printf '%s\n' "$agent_pids"
            ;;
        *) fail 'unexpected process lookup' ;;
    esac
}
ps() {
    [ "$*" = "-ww -o command= -p $agent_pids" ] || fail 'unexpected process inspection'
    printf '%s\n' "$agent_command"
}
kill() {
    [ "$*" = '-TERM 123' ] || fail "unexpected signal: $*"
    kills=$((kills + 1))
    if [ -e "$ni_config" ]; then
        if [ ! -s "$ni_backup" ] || ! cmp -s "$ni_config" "$ni_backup"; then
            fail 'signal before verified backup'
        fi
    fi
    case "$stop_result" in
        delayed) ;;
        denied) return 1 ;;
        stuck) ;;
        exit) agent_pids='' ;;
        lose)
            agent_pids=''
            rm "$ni_config"
            ;;
        restart) agent_pids=456 ;;
    esac
}
open() {
    [ "$*" = "-g $ni_bundle" ] || fail 'unexpected application launch'
    opens=$((opens + 1))
    printf 'open\n' >> "$sandbox/launches"
    case "$restore_result" in
        success) agent_pids=456 ;;
        lose)
            agent_pids=456
            printf 'one custom page\n' > "$ni_config"
            ;;
        unconfirmed) ;;
    esac
}
sleep() {
    sleeps=$((sleeps + 1))
    if [ "$stop_result" = delayed ] && [ "$sleeps" -eq 3 ]; then
        agent_pids=''
    fi
}

setup() {
    scenario="$1"
    # shellcheck source=docs/s8/ni-handoff.sh
    source docs/s8/ni-handoff.sh
    ni_bundle="$sandbox/$scenario/NIHardwareAgent.app"
    ni_executable="$ni_bundle/Contents/MacOS/NIHardwareAgent"
    mkdir -p "${ni_executable%/*}"
    touch "$ni_executable"
    chmod 700 "$ni_executable"
    ni_backup_root="$ni_backup_root/$scenario"
    mkdir -p "${ni_config%/*}"
    printf 'two custom pages\n' > "$ni_config"
    agent_pids=123
    agent_command="$ni_executable"
    editor_command=''
    editor_checks=0
    editor_starts_on_check=0
    editor_scan_fails=no
    kills=0 opens=0 sleeps=0
    stop_result='exit'
    restore_result=success
    if [ "$scenario" != confirmation-declined ]; then
        ni_confirm_handoff() { return 0; }
    fi
}

setup confirmation-declined
expect_failure ni_stop <<< 'go'
ni_restore
[ "$kills/$opens" = 0/0 ] || fail 'touched NI without affirmative operator confirmation'

setup editor-open
editor_starts_on_check=1
expect_failure ni_preflight
expect_failure ni_stop
ni_restore
[ "$kills/$opens" = 0/0 ] || fail 'touched NI with Controller Editor open'

setup editor-opened-after-backup
editor_starts_on_check=2
expect_failure ni_stop
[ -f "$ni_backup" ] || fail 'did not reach the final editor check'
ni_restore
[ "$kills/$opens" = 0/0 ] || fail 'touched NI after final editor check failed'

setup editor-status-unknown
editor_scan_fails=yes
expect_failure ni_stop
[ "$kills" -eq 0 ] || fail 'signalled despite failed process inspection'

setup wrong-agent
agent_command='/tmp/NIHardwareAgent'
expect_failure ni_stop
[ "$kills" -eq 0 ] || fail 'signalled the wrong process'

setup duplicate-agents
agent_pids=$'123\n234'
expect_failure ni_stop
[ "$kills" -eq 0 ] || fail 'signalled with ambiguous ownership'

setup agent-not-running
agent_pids=''
expect_failure ni_stop
ni_restore
[ "$kills/$opens" = 0/0 ] || fail 'touched NI when it was not running before takeover'

setup agent-not-relaunchable
rm "$ni_executable"
expect_failure ni_stop
[ "$kills" -eq 0 ] || fail 'signalled without an installed agent to restore'

setup backup-failure
mkdir -p "${ni_backup_root%/*}"
touch "$ni_backup_root"
expect_failure ni_stop
[ "$kills" -eq 0 ] || fail 'signalled despite backup failure'

setup graceful-handoff
stop_result=delayed
ni_stop
[ "$kills/$sleeps" = 1/3 ] || fail 'did not wait for real process exit'
[ "$(stat -f '%Lp' "$ni_backup")" = 600 ] || fail 'backup file is not private'
[ "$(stat -f '%Lp' "${ni_backup%/*}")" = 700 ] || fail 'backup directory is not private'
ni_restore
ni_restore
[ "$opens/$agent_pids" = 1/456 ] || fail 'did not confirm idempotent recovery'

setup config-absent
rm "$ni_config"
expect_failure ni_stop
ni_restore
[ "$kills/$opens" = 0/0 ] && [ ! -e "$ni_config" ] || fail 'touched NI or created an absent config'

setup config-empty
: > "$ni_config"
expect_failure ni_stop
[ "$kills" -eq 0 ] || fail 'signalled without a recoverable config'

setup config-loss-at-stop
stop_result=lose
expect_failure ni_stop
expect_failure ni_restore
[ "$opens" -eq 1 ] && [ ! -e "$ni_config" ] || fail 'failed to relaunch NI, or rewrote the live config'
[ "$(< "$ni_backup")" = 'two custom pages' ] || fail 'lost the backup after config loss'

setup config-loss-at-recovery
restore_result=lose
ni_stop
expect_failure ni_restore
[ "$opens" -eq 1 ] && [ "$(< "$ni_config")" = 'one custom page' ] || fail 'failed to relaunch NI, or rewrote the live config'
[ "$(< "$ni_backup")" = 'two custom pages' ] || fail 'lost the backup after config loss'

setup denied-term
stop_result=denied
expect_failure ni_stop
[ "$kills" -eq 1 ] || fail 'did not stop after failed TERM'

setup stuck-agent
stop_result=stuck
expect_failure ni_stop
ni_restore
[ "$kills/$sleeps/$opens" = 1/50/0 ] || fail 'stop was not bounded and TERM-only'

setup auto-relaunch
stop_result=restart
expect_failure ni_stop
ni_restore
[ "$opens" -eq 0 ] || fail 'launched over an existing agent'

setup launch-not-observed
restore_result=unconfirmed
ni_stop
expect_failure ni_restore
[ "$opens/$sleeps" = 1/50 ] || fail 'did not bound the recovery process check'

setup downstream-failure
: > "$sandbox/launches"
# No real process is launched; the EXIT trap must call the mocked open.
status=0
(
    trap ni_restore EXIT
    ni_stop
    exit 23
) || status=$?
[ "$status" -eq 23 ] && [ "$(< "$sandbox/launches")" = open ] ||
    fail 'downstream failure did not preserve status and recover NI'

printf 'Offline S8 handoff guards passed.\n'
