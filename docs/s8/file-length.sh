#!/usr/bin/env bash
# Fail when a file is longer than the limit (default 500 lines).
# Usage: file-length.sh [--max N] FILE...
set -euo pipefail

max=500
if [[ ${1:-} == --max ]]; then
    max=$2
    shift 2
fi

status=0
for file in "$@"; do
    lines=$(wc -l < "$file")
    if ((lines > max)); then
        echo "$file: $lines lines, more than $max" >&2
        status=1
    fi
done
exit "$status"
