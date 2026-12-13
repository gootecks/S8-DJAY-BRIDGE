#!/bin/bash
# Shared by the attended S8 runners and the portable kit. Source only.
ni_bundle='/Library/Application Support/Native Instruments/Hardware/NIHardwareAgent.app'
ni_executable="$ni_bundle/Contents/MacOS/NIHardwareAgent"
ni_config="$HOME/Library/Application Support/Native Instruments/Controller Editor/TraktorKontrolS8.ncs"
ni_backup_root="$HOME/Library/Application Support/DJ Rig/NI Backups"
ni_backup=""
ni_restore_needed=""
ni_stopping_pid=""
ni_config_changed=""

ni_error() {
    printf '%s\n' "$1" >&2
    return 1
}

# Empty output means no process, not an error from pgrep.
ni_agent_pids() {
    local status=0
    pgrep -x NIHardwareAgent || status=$?
    [ "$status" -le 1 ] || ni_error 'Could not inspect NIHardwareAgent processes.'
}

ni_verified_pid() {
    local pid
    pid=$(ni_agent_pids) || return 1
    case "$pid" in
        '' | *[!0-9]*)
            ni_error 'Expected exactly one running NIHardwareAgent. Restore the usual S8 setup first.'
            return 1
            ;;
    esac
    [ "$(ps -ww -o command= -p "$pid")" = "$ni_executable" ] || {
        ni_error 'NIHardwareAgent executable did not match the installed NI agent.'
        return 1
    }
    printf '%s\n' "$pid"
}

ni_require_editor_closed() {
    local status=0
    pgrep -f '(^|/)Controller Editor( |$)' > /dev/null || status=$?
    case "$status" in
        1) return 0 ;;
        0) ni_error 'With NIHardwareAgent running, verify the normal S8 labels in Controller Editor, save your changes, then quit Controller Editor normally (⌘Q). Keep it closed until NIHardwareAgent is restored.' ;;
        *) ni_error 'Could not verify that Controller Editor is closed. Nothing will be stopped.' ;;
    esac
}

ni_check_prerequisites() {
    [ -x "$ni_executable" ] || {
        ni_error "Cannot restore NIHardwareAgent: its installed executable is missing at $ni_executable"
        return 1
    }
    ni_require_editor_closed
}

ni_preflight() {
    ni_check_prerequisites && ni_verified_pid > /dev/null
}

ni_confirm_handoff() {
    local answer
    printf '%s\n' 'Before takeover: verify the normal S8 labels in Controller Editor with NIHardwareAgent running. Save any changes and quit Controller Editor normally (⌘Q).' >&2
    read -r -p 'Normal labels verified, changes saved, and Controller Editor quit? Type yes to continue: ' answer && [ "$answer" = yes ] ||
        ni_error 'S8 takeover cancelled; nothing was stopped.'
}

ni_snapshot_config() {
    [ -f "$ni_config" ] && [ ! -L "$ni_config" ] && [ -r "$ni_config" ] && [ -s "$ni_config" ] || {
        ni_error "Cannot back up the Controller Editor configuration at $ni_config. It must be a readable, nonempty file. Verify and save your S8 setup with NIHardwareAgent running, then quit Controller Editor normally."
        return 1
    }
    local directory
    directory=$(
        umask 077
        mkdir -p "$ni_backup_root" && [ ! -L "$ni_backup_root" ] && [ -O "$ni_backup_root" ] &&
            mktemp -d "$ni_backup_root/handoff.XXXXXX"
    ) || {
        ni_error 'Could not create a private Controller Editor backup directory.'
        return 1
    }
    local snapshot="$directory/${ni_config##*/}"
    # Copy bytes only: do not inherit the live file's permissions or ACL.
    if ! (
        umask 077
        cat "$ni_config" > "$snapshot"
    ) || [ ! -s "$snapshot" ] || ! cmp -s "$ni_config" "$snapshot"; then
        rm -f "$snapshot"
        rmdir "$directory"
        ni_error "Could not verify a backup of $ni_config; nothing was stopped."
        return 1
    fi
    ni_backup="$snapshot"
}

ni_verify_config() {
    if [ -n "$ni_backup" ] && { [ ! -f "$ni_config" ] || [ -L "$ni_config" ] || ! cmp -s "$ni_config" "$ni_backup"; }; then
        if [ -z "$ni_config_changed" ]; then
            printf 'Controller Editor configuration changed or disappeared. No configuration was rewritten. Compare the private backup at %s before using Controller Editor again.\n' "$ni_backup" >&2
            ni_config_changed=yes
        fi
    fi
    [ -z "$ni_config_changed" ]
}

ni_stop() {
    local pid current attempt
    ni_confirm_handoff || return 1
    ni_check_prerequisites || return 1
    pid=$(ni_verified_pid) || return 1
    ni_snapshot_config || return 1
    current=$(ni_verified_pid) || return 1
    [ "$current" = "$pid" ] || {
        ni_error 'NIHardwareAgent changed during preflight; nothing was stopped.'
        return 1
    }
    ni_verify_config && ni_require_editor_closed || return 1

    # Set recovery state before signalling so the caller's EXIT trap covers an interruption.
    ni_restore_needed=yes
    ni_stopping_pid="$pid"
    kill -TERM "$pid" || {
        ni_stopping_pid=""
        ni_error 'Could not send TERM to NIHardwareAgent.'
        return 1
    }
    for ((attempt = 0; attempt <= 50; attempt++)); do
        current=$(ni_agent_pids) || return 1
        if [ -z "$current" ]; then
            ni_stopping_pid=""
            ni_verify_config || return 1
            current=$(ni_agent_pids) || return 1
            [ -z "$current" ] || {
                ni_error 'NIHardwareAgent relaunched before handoff. Aborting.'
                return 1
            }
            printf '%s\n' 'Keep Controller Editor closed. If the S8 is unexpectedly dark or asks for MIDI mode, stop this run and let NIHardwareAgent recover before reopening Controller Editor. Do not change mode.'
            return 0
        fi
        [ "$current" = "$pid" ] || {
            ni_error 'NIHardwareAgent relaunched before handoff. Aborting.'
            return 1
        }
        [ "$attempt" -eq 50 ] || sleep 0.1
    done
    ni_stopping_pid=""
    ni_error 'NIHardwareAgent did not exit within 5 seconds of TERM. Aborting without forcing it to quit.'
}

ni_restore() {
    [ -n "$ni_restore_needed" ] || return 0
    local current attempt
    ni_verify_config || true
    current=$(ni_agent_pids) || return 1
    # A trap may have interrupted ni_stop while the original process was exiting.
    for ((attempt = 0; attempt < 50; attempt++)); do
        [ -n "$ni_stopping_pid" ] && [ "$current" = "$ni_stopping_pid" ] || break
        sleep 0.1
        current=$(ni_agent_pids) || return 1
    done
    ni_stopping_pid=""
    if [ -z "$current" ]; then
        printf '%s\n' 'Restoring NIHardwareAgent. Keep Controller Editor closed.'
        open -g "$ni_bundle" || {
            ni_error "Could not start NIHardwareAgent: $ni_bundle"
            return 1
        }
        for ((attempt = 0; attempt < 50; attempt++)); do
            current=$(ni_agent_pids) || return 1
            [ -z "$current" ] || break
            sleep 0.1
        done
    fi
    ni_verified_pid > /dev/null || {
        ni_error "NIHardwareAgent recovery was not confirmed. Keep Controller Editor closed. Agent: $ni_bundle"
        return 1
    }
    ni_restore_needed=""
    ni_verify_config || return 1
    printf '%s\n' 'NIHardwareAgent is running. You may now reopen Controller Editor if needed.'
}
