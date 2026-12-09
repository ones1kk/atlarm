#!/usr/bin/env bash
# Prints the app version derived from git (plan P1-15).
#
#   scripts/version.sh short   -> CFBundleShortVersionString
#   scripts/version.sh build   -> CFBundleVersion
#
# short: `git describe --tags --match 'v*'` without the leading "v", e.g. "0.1.0" on a
#        tagged commit or "0.1.0-3-gabc1234" after it. "0.0.0-dev" when there is no tag.
# build: number of commits on HEAD ("0" outside a git checkout).

set -euo pipefail

REPO_ROOT=$(cd "$(dirname "$0")/.." && pwd)

case "${1:-short}" in
    short)
        if described=$(git -C "$REPO_ROOT" describe --tags --match 'v[0-9]*' 2>/dev/null); then
            printf '%s\n' "${described#v}"
        else
            printf '0.0.0-dev\n'
        fi
        ;;
    build)
        git -C "$REPO_ROOT" rev-list --count HEAD 2>/dev/null || printf '0\n'
        ;;
    *)
        printf 'usage: %s [short|build]\n' "$0" >&2
        exit 2
        ;;
esac
