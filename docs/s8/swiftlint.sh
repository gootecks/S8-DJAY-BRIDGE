#!/usr/bin/env bash
# Run SwiftLint with a full Xcode. SwiftLint needs SourceKit, which the Command Line
# Tools lack; hooks started outside a terminal otherwise fail to load it.
set -euo pipefail

if [[ -z ${DEVELOPER_DIR:-} && $(xcode-select -p 2> /dev/null) == */CommandLineTools ]]; then
    for app in /Applications/Xcode*.app /Volumes/*/Xcode*.app; do
        if [[ -d $app/Contents/Developer ]]; then
            export DEVELOPER_DIR=$app/Contents/Developer
            break
        fi
    done
fi

exec swiftlint "$@"
