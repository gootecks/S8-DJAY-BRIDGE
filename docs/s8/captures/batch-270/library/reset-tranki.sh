#!/usr/bin/env bash
# Off air only. Run under the djay lock as shown in README-library.md.
set -euo pipefail

read -r level muted < <(
    osascript << 'APPLESCRIPT'
set previousSettings to get volume settings
set oldLevel to output volume of previousSettings
if oldLevel is missing value then set oldLevel to "fixed"
return (oldLevel as text) & " " & ((output muted of previousSettings) as text)
APPLESCRIPT
)
restore_output() {
    osascript - "$level" "$muted" << 'APPLESCRIPT'
on run {oldLevel, wasMuted}
    if oldLevel is not "fixed" then set volume output volume (oldLevel as integer)
    set volume output muted (wasMuted is "true")
end run
APPLESCRIPT
}
trap restore_output EXIT

osascript << 'APPLESCRIPT'
set volume output muted true
tell application "djay" to activate
tell application "System Events" to tell process "djay Pro"
    if name of window 1 is not "djay Pro" or (exists sheet 1 of window 1) then ¬
        error "Close dialogs and open My Collection > All Music first."
    set bar to menu bar 1
    set views to menu 1 of menu bar item "View" of bar
    click menu item "Four Decks" of views
    delay 0.6
    if value of attribute "AXMenuItemMarkChar" of menu item "Four Decks" of views ¬
        is not "✓" then error "Four Decks not selected."
    set libraryPane to splitter group 1 of splitter group 1 of splitter group 1 of ¬
        splitter group 1 of window 1
    if not (exists static text "All Music" of libraryPane) then ¬
        error "Select My Collection > All Music."

    click menu item "Settings…" of menu 1 of menu bar item "djay Pro" of bar
    delay 0.5
    set prefs to group 1 of window 1
    set categories to outline 1 of scroll area 1 of prefs
    repeat with category in rows of categories
        if exists static text "Decks" of UI element 1 of category then
            set selected of category to true
            exit repeat
        end if
    end repeat
    delay 0.3
    set loading to group 1 of scroll area 2 of prefs
    if not (exists static text "Protect active deck" of loading) then ¬
        error "Open Settings > Decks and check the Song Loading controls."
    if value of pop up button 1 of loading is not "Pause" or ¬
        value of checkbox 3 of loading is not 1 then ¬
        error "Set Playback to Pause and Protect active deck on, close Settings and retry."
    keystroke "w" using command down
    delay 0.3

    repeat with n from 1 to 4
        set deckMenu to menu 1 of menu bar item ("Deck " & n) of bar
        if not (exists menu item "Play" of deckMenu) then error "Stop all decks first."
    end repeat
    repeat with n from 1 to 4
        set ejectItem to menu item "Eject" of menu 1 of menu bar item ("Deck " & n) of bar
        if enabled of ejectItem then click ejectItem
        repeat 30 times
            if not (enabled of ejectItem) then exit repeat
            delay 0.1
        end repeat
        if enabled of ejectItem then error "Check deck " & n & " before retrying."
    end repeat

    click menu item "Search" of menu 1 of menu bar item "Library" of bar
    delay 0.2
    if description of value of attribute "AXFocusedUIElement" is not "Search in Playlist" ¬
        then error "Playlist search did not take focus."
    keystroke "a" using command down
    keystroke "Tranki"
    set tracks to table "Playlist" of scroll area 2 of libraryPane
    repeat 30 times
        delay 0.1
        if (count of rows of tracks) is 1 then
            if exists static text "Tranki" of UI element 5 of row 1 of tracks then
                set focused of tracks to true
                set selected of row 1 of tracks to true
                if focused of tracks and selected of row 1 of tracks then ¬
                    return "All Music: Tranki selected. Confirm four empty decks on screen."
            end if
        end if
    end repeat
    error "Expected one Tranki result in the captured column layout."
end tell
APPLESCRIPT
