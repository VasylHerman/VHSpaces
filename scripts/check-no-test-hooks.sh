#!/usr/bin/env bash
# Fails if a built binary contains a test hook. VHSpaces.app has none: the test Mac is driven
# from outside with macOS's own tools (scripts/test-mac.sh). This guards against one coming back.
# Usage: scripts/check-no-test-hooks.sh <binary>...
set -euo pipefail
pattern='--screenshot|--move-window|--close-window|--minimize-window|--press-panic-hotkey|--no-prompt|_dev-menu|screencapture|CGEventPost'
status=0
for binary in "$@"; do
    found="$(strings -a "$binary" | grep -oE -- "$pattern" | sort -u | tr '\n' ' ' || true)"
    if [[ -n "$found" ]]; then
        echo "error: $binary contains test hooks: $found" >&2
        status=1
    fi
done
exit $status
