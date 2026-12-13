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

original="$sandbox/original.ncs"
cat > "$original" << 'XML'
<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<ni-controller-midi-map>
  <current_index>1</current_index>
  <midi-map type="TraktorKontrolS8" name="Custom">
    <controls>
      <button id="BtnPlayButtonLeft"><note>34</note><last>1</last></button>
      <led id="LedPlayButtonLeft"><lastExt>7</lastExt></led>
      <wheel id="WheelLeft"><last>5</last></wheel>
      <knob id="KnobLeft"><lastExt>9</lastExt></knob>
      <fader id="FaderLeft"><last>4</last></fader>
    </controls>
    <pageSet1Section1>
      <current_index>2</current_index>
      <pageSet1 name="Hotcues"><button id="Pad1"><note>40</note><lastExt>0</lastExt></button></pageSet1>
      <pageSet1 name="Loops"><button id="Pad1"><note>41</note><lastExt>0</lastExt></button></pageSet1>
      <pageSet1 name="Custom page"><button id="Pad1"><note>42</note><lastExt>64</lastExt></button></pageSet1>
    </pageSet1Section1>
    <pageSet1Section3>
      <current_index>0</current_index>
      <pageSet1 name="Hotcues"><button id="Pad1"><note>43</note><lastExt>0</lastExt></button></pageSet1>
      <pageSet1 name="Loops"><button id="Pad1"><note>44</note><lastExt>0</lastExt></button></pageSet1>
    </pageSet1Section3>
    <pageSet1Section2>
      <pageSet1 name="FX"><button id="Fx1"><last>6</last></button></pageSet1>
    </pageSet1Section2>
  </midi-map>
  <midi-map type="AnotherDevice"><controls><button id="Play"><last>3</last></button></controls></midi-map>
</ni-controller-midi-map>
XML
edit_config() {
    sed "$1" "$ni_config" > "$sandbox/edited.ncs" || fail 'could not edit test config'
    mv "$sandbox/edited.ncs" "$ni_config" || fail 'could not replace test config'
}
expect_unchanged_backup() {
    cmp -s "$ni_backup" "$original" || fail 'backup no longer matches the original bytes'
}

# All process operations below are fakes, including Bash's kill builtin.
pgrep() {
    case "$1" in
        -f)
            editor_checks=$((editor_checks + 1))
            [ "$editor_scan_fails" = no ] || return 2
            if [ "$editor_checks" -eq "$editor_starts_on_check" ]; then
                editor_command='/tmp/Native Instruments/Controller Editor.app/Contents/MacOS/Controller Editor'
            fi
            if [ "$editor_checks" -eq 2 ] && [ -n "$before_term_edit" ]; then
                edit_config "$before_term_edit"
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
    if [ ! -s "$ni_backup" ] || ! cmp -s "$ni_config" "$ni_backup"; then
        fail 'signal before verified backup'
    fi
    if [ -n "$stop_edit" ]; then
        edit_config "$stop_edit"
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
    if [ -n "$restore_edit" ]; then
        edit_config "$restore_edit"
    fi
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
    cp "$original" "$ni_config"
    agent_pids=123
    agent_command="$ni_executable"
    editor_command=''
    editor_checks=0
    editor_starts_on_check=0
    editor_scan_fails=no
    kills=0 opens=0 sleeps=0
    stop_result='exit'
    restore_result=success
    before_term_edit='' stop_edit='' restore_edit=''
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

setup transient-change-before-term
before_term_edit='s|<lastExt>0</lastExt>|<lastExt>127</lastExt>|g'
expect_failure ni_stop
ni_restore
[ "$kills/$opens" = 0/0 ] || fail 'allowed a byte change before TERM'
expect_unchanged_backup
sed "$before_term_edit" "$original" > "$sandbox/expected.ncs"
cmp -s "$sandbox/expected.ncs" "$ni_config" || fail 'rewrote config after pre-signal refusal'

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

setup transient-changes-at-stop-and-recovery
stop_edit='s|<current_index>2</current_index>|<current_index>0</current_index>|; s|<lastExt>0</lastExt>|<lastExt>127</lastExt>|g'
restore_edit='s|<last>1</last>|<last>100</last>|; s|<lastExt>7</lastExt>|<lastExt>0</lastExt>|; s|<last>5</last>|<last>6</last>|; s|<lastExt>9</lastExt>|<lastExt>10</lastExt>|; s|<lastExt>64</lastExt>|<lastExt>0</lastExt>|'
ni_stop
expect_unchanged_backup
ni_restore
ni_restore
[ "$kills/$opens/$agent_pids" = 1/1/456 ] && [ -z "$ni_restore_needed" ] || fail 'did not complete recovery after transient updates'
sed -e "$stop_edit" -e "$restore_edit" "$original" > "$sandbox/expected.ncs"
cmp -s "$sandbox/expected.ncs" "$ni_config" || fail 'rewrote NI transient state'
expect_unchanged_backup

setup config-absent
rm "$ni_config"
expect_failure ni_stop
ni_restore
[ "$kills/$opens" = 0/0 ] && [ ! -e "$ni_config" ] || fail 'touched NI or created an absent config'

setup config-empty
: > "$ni_config"
expect_failure ni_stop
[ "$kills" -eq 0 ] || fail 'signalled without a recoverable config'

refuse_before_stop() {
    setup "$1"
    edit_config "$2"
    expect_failure ni_stop
    ni_restore
    [ "$kills/$opens" = 0/0 ] || fail 'touched NI without valid saved deck pages'
}
refuse_before_stop malformed-xml "\$d"
refuse_before_stop undeclared-namespace 's|<controls>|<controls invalid:label="broken">|'
refuse_before_stop empty-deck-bank '/<pageSet1Section3>/,/<\/pageSet1Section3>/{ /<pageSet1 name=/d; }'
refuse_before_stop missing-deck-bank '/<pageSet1Section3>/,/<\/pageSet1Section3>/d'
refuse_before_stop wrong-device 's|type="TraktorKontrolS8"|type="AnotherDevice"|'
refuse_before_stop external-doctype '1a\
<!DOCTYPE ni-controller-midi-map SYSTEM "file:///cannot-load-this.dtd">
'
refuse_before_stop unsupported-encoding 's|encoding="UTF-8"|encoding="UTF-7"|'

refuse_stop_edit() {
    setup "$1"
    stop_edit="$2"
    sed "$stop_edit" "$original" > "$sandbox/expected.ncs"
    expect_failure ni_stop
    expect_failure ni_restore
    [ "$kills/$opens" = 1/1 ] && [ -n "$ni_restore_needed" ] || fail 'cleared pending recovery or failed to relaunch NI'
    cmp -s "$sandbox/expected.ncs" "$ni_config" || fail 'rewrote changed configuration'
    expect_unchanged_backup
}
refuse_stop_edit midi-note-changed 's|<note>40</note>|<note>99</note>|'
refuse_stop_edit page-removed '/name="Custom page"/d'
refuse_stop_edit page-name-changed 's|name="Custom page"|name="Lost name"|'
refuse_stop_edit transient-attribute-changed 's|<last>1</last>|<last mode="new">1</last>|'
refuse_stop_edit transient-field-removed 's|<last>1</last>||'
refuse_stop_edit transient-field-added 's|<last>1</last>|<last>1</last><lastExt>1</lastExt>|'
refuse_stop_edit transient-markup-added 's|<last>1</last>|<last>1<!-- comment --></last>|'
refuse_stop_edit transient-out-of-range 's|<last>1</last>|<last>128</last>|'
refuse_stop_edit nondecimal-transient 's|<last>1</last>|<last>1.0</last>|'
refuse_stop_edit empty-transient 's|<last>1</last>|<last/>|'
refuse_stop_edit deck-index-out-of-range 's|<current_index>2</current_index>|<current_index>3</current_index>|'
refuse_stop_edit template-selection-changed 's|<current_index>1</current_index>|<current_index>0</current_index>|'
refuse_stop_edit out-of-scope-device 's|<last>3</last>|<last>100</last>|'
refuse_stop_edit out-of-scope-section 's|<last>6</last>|<last>100</last>|'
refuse_stop_edit out-of-scope-control 's|<last>4</last>|<last>100</last>|'
refuse_stop_edit malformed-after-stop "\$d"

setup config-loss-at-stop
stop_result=lose
expect_failure ni_stop
expect_failure ni_restore
[ "$opens" -eq 1 ] && [ ! -e "$ni_config" ] || fail 'failed to relaunch NI, or rewrote the live config'
[ -n "$ni_restore_needed" ] || fail 'cleared recovery after config loss'
expect_unchanged_backup

setup config-loss-at-recovery
restore_result=lose
ni_stop
expect_failure ni_restore
[ "$opens" -eq 1 ] && [ "$(< "$ni_config")" = 'one custom page' ] || fail 'failed to relaunch NI, or rewrote the live config'
[ -n "$ni_restore_needed" ] || fail 'cleared recovery after config loss'
expect_unchanged_backup

setup mapping-changed-at-recovery
restore_edit='s|<note>40</note>|<note>99</note>|'
ni_stop
expect_failure ni_restore
expect_failure ni_restore
[ "$opens" -eq 1 ] && [ -n "$ni_restore_needed" ] || fail 'cleared pending recovery or relaunched a running agent'
sed "$restore_edit" "$original" > "$sandbox/expected.ncs"
cmp -s "$sandbox/expected.ncs" "$ni_config" || fail 'rewrote mapping after a recovery-time change'
expect_unchanged_backup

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
