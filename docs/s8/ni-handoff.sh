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

# The normalizer never sees a DTD, including one pointing at a local file.
# Check the bytes of the same private copy that xsltproc will parse. Accept
# UTF-8 only so an encoding declaration cannot conceal a DOCTYPE from this check.
ni_mapping_projection() {
    /usr/bin/perl -MEncode -0777 -e '
        my $xml = <STDIN>;
        exit 1 if !defined($xml) || $xml =~ /\0|<!DOCTYPE/;
        Encode::decode("UTF-8", $xml, Encode::FB_CROAK | Encode::LEAVE_SRC);
        my $space = qr/[\x09\x0a\x0d\x20]/;
        if ($xml =~ /\A(?:\xef\xbb\xbf)?<\?xml$space/) {
            exit 1 unless $xml =~ /\A(?:\xef\xbb\xbf)?<\?xml${space}+version${space}*=${space}*(["\x27])1\.0\1(?:${space}+encoding${space}*=${space}*(["\x27])(?i:UTF-8)\2)?(?:${space}+standalone${space}*=${space}*(["\x27])(?:yes|no)\3)?${space}*\?>/;
        }
    ' < "$1" 2> /dev/null || return 1

    # Treat parser diagnostics as a refusal even if libxml returned a tree.
    # Keep them private: they can quote lines from the user's configuration.
    local diagnostics
    {
        diagnostics=$(
            /usr/bin/xsltproc --nonet --novalid - "$1" 2>&1 >&3 << 'XSLT'
<xsl:stylesheet version="1.0" xmlns:xsl="http://www.w3.org/1999/XSL/Transform">
  <xsl:output method="xml" encoding="UTF-8" indent="no"/>
  <xsl:template match="/">
    <xsl:variable name="templates" select="/ni-controller-midi-map/midi-map[@type='TraktorKontrolS8']"/>
    <xsl:if test="not($templates) or $templates[not(pageSet1Section1) or not(pageSet1Section3)]
        or $templates/*[(self::pageSet1Section1 or self::pageSet1Section3) and not(pageSet1/*)]">
      <xsl:message terminate="yes">Missing S8 deck pages in Controller Editor configuration.</xsl:message>
    </xsl:if>
    <xsl:apply-templates/>
  </xsl:template>
  <xsl:template match="@*|node()" priority="-1">
    <xsl:copy><xsl:apply-templates select="@*|node()"/></xsl:copy>
  </xsl:template>
  <xsl:template match="
    /ni-controller-midi-map/midi-map[@type='TraktorKontrolS8']/controls
      /*[self::button or self::led or self::wheel or self::knob]/*[self::last or self::lastExt] |
    /ni-controller-midi-map/midi-map[@type='TraktorKontrolS8']
      /*[self::pageSet1Section1 or self::pageSet1Section3]/pageSet1
      /*[self::button or self::led or self::wheel or self::knob]/*[self::last or self::lastExt]">
    <xsl:call-template name="transient"><xsl:with-param name="limit" select="128"/></xsl:call-template>
  </xsl:template>
  <xsl:template match="/ni-controller-midi-map/midi-map[@type='TraktorKontrolS8']
      /*[self::pageSet1Section1 or self::pageSet1Section3]/current_index">
    <xsl:call-template name="transient"><xsl:with-param name="limit" select="count(../pageSet1)"/></xsl:call-template>
  </xsl:template>
  <xsl:template name="transient">
    <xsl:param name="limit"/>
    <xsl:if test="count(node()) != 1 or not(text()) or translate(., '0123456789', '') != '' or not(number(.) &lt; $limit)">
      <xsl:message terminate="yes">Invalid transient value in Controller Editor configuration.</xsl:message>
    </xsl:if>
    <xsl:copy><xsl:apply-templates select="@*"/><xsl:text>0</xsl:text></xsl:copy>
  </xsl:template>
</xsl:stylesheet>
XSLT
        ) || return 1
    } 3>&1
    [ -z "$diagnostics" ]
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
    if ! ni_mapping_projection "$snapshot" > /dev/null; then
        rm -f "$snapshot"
        rmdir "$directory"
        ni_error "Cannot verify saved S8 deck pages in $ni_config. Check and save your setup in Controller Editor; nothing was stopped."
        return 1
    fi
    ni_backup="$snapshot"
}

ni_compare_mappings() (
    umask 077
    local directory
    directory=$(mktemp -d "${ni_backup%/*}/compare.XXXXXX") || return 1
    trap 'rm -rf "$directory"' EXIT
    cat "$ni_config" > "$directory/live.ncs" &&
        ni_mapping_projection "$ni_backup" > "$directory/saved.xml" &&
        ni_mapping_projection "$directory/live.ncs" > "$directory/live.xml" &&
        cmp -s "$directory/saved.xml" "$directory/live.xml" &&
        [ -f "$ni_config" ] && [ ! -L "$ni_config" ] && cmp -s "$ni_config" "$directory/live.ncs"
)

ni_verify_config() {
    [ -z "$ni_config_changed" ] || return 1
    if [ -n "$ni_backup" ] && {
        [ ! -f "$ni_config" ] || [ -L "$ni_config" ] || [ ! -r "$ni_config" ] || [ ! -s "$ni_config" ] ||
            { ! cmp -s "$ni_config" "$ni_backup" && ! ni_compare_mappings; }
    }; then
        printf 'Controller Editor configuration changed or disappeared. No configuration was rewritten. Compare the private backup at %s before using Controller Editor again.\n' "$ni_backup" >&2
        ni_config_changed=yes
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
    ni_require_editor_closed || return 1
    if [ ! -f "$ni_config" ] || [ -L "$ni_config" ] || ! cmp -s "$ni_config" "$ni_backup"; then
        ni_error "Controller Editor configuration changed before takeover. Nothing was stopped. Compare the private backup at $ni_backup."
        return 1
    fi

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
    current=$(ni_agent_pids) || return 1
    # A trap may have interrupted ni_stop while the original process was exiting.
    for ((attempt = 0; attempt < 50; attempt++)); do
        [ -n "$ni_stopping_pid" ] && [ "$current" = "$ni_stopping_pid" ] || break
        sleep 0.1
        current=$(ni_agent_pids) || return 1
    done
    ni_stopping_pid=""
    ni_verify_config || true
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
    ni_verify_config || return 1
    ni_restore_needed=""
    printf '%s\n' 'NIHardwareAgent is running. You may now reopen Controller Editor if needed.'
}
