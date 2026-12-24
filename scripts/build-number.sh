#!/bin/bash
# The number shown at the top of Today. It goes up by one with every install on
# the iPhone and is kept in Config/Local.xcconfig, which git ignores.
#   scripts/build-number.sh next       prints the next number
#   scripts/build-number.sh save <N>   remembers it, once that build is installed
set -euo pipefail
FILE="$(dirname "$0")/../ios/Config/Local.xcconfig"
case "${1:-}" in
  next)
    N=$(sed -n 's/^CURRENT_PROJECT_VERSION = \([0-9][0-9]*\)$/\1/p' "$FILE" | tail -1)
    echo $(( ${N:-0} + 1 ))
    ;;
  save)
    if ! [[ "${2:-}" =~ ^[0-9]+$ ]]; then echo "Not a number: ${2:-}"; exit 1; fi
    { sed '/^CURRENT_PROJECT_VERSION = /d' "$FILE"; echo "CURRENT_PROJECT_VERSION = $2"; } > "$FILE.new"
    mv "$FILE.new" "$FILE"
    ;;
  *) echo "Use: build-number.sh next | save <N>"; exit 1 ;;
esac
