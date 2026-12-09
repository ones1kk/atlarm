#!/usr/bin/env bash
# Quits a running Atlarm, rebuilds the debug bundle and opens it.

set -euo pipefail

readonly APP_NAME="Atlarm"
REPO_ROOT=$(cd "$(dirname "$0")/.." && pwd)

if pgrep -x "$APP_NAME" >/dev/null; then
    osascript -e "quit app \"$APP_NAME\"" >/dev/null 2>&1 || pkill -x "$APP_NAME" || true
    # Wait up to 5 s for the old process to exit.
    for _ in 1 2 3 4 5 6 7 8 9 10; do
        pgrep -x "$APP_NAME" >/dev/null || break
        sleep 0.5
    done
fi

"$REPO_ROOT/scripts/bundle.sh" debug
open "$REPO_ROOT/dist/$APP_NAME.app"
