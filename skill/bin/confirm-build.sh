#!/bin/bash
# Confirm the build installed on a device as the one to test (BACKLOG item 182).
# Run by the user, in their own terminal or as a `!` command in Claude Code,
# from the project directory:
#
#   [DEV=<udid>] confirm-build.sh [note...]   e.g. confirm-build.sh release/3.49 prod
#   confirm-build.sh --show                   list what is confirmed
#
# It reads what the platform reports about the installed app (on a simulator:
# its path, executable time, version and build; on a phone: version and build),
# prints it, and records it under ~/.local/state/maestro-drive/builds/. In a
# Claude session, driver.sh refuses to run any journey until the build on the
# device matches that record, so a rebuild or reinstall needs confirming again.
# The note is free text for you: the branch, commit or flavour you chose.
#
# Claude cannot write the record: sandboxed Bash cannot write under home, and
# install.sh's permission rule keeps Claude's file tools out of that folder.
#
# Its output also goes to ${TMPDIR:-/tmp}/confirm-build.log, for Claude to read.
set -uo pipefail
LOG="${TMPDIR:-/tmp}/confirm-build.log"
exec > >(tee "$LOG") 2>&1
HERE=$(cd "$(dirname "$0")" && pwd)
if [ "${1:-}" = --show ]; then python3 "$HERE/buildgate.py" show; exit $?; fi
. "$HERE/lib.sh"
d=$(_dev) || exit 1
_helpers_ensure || exit 1
info=$(_ssh "sh '$PLATFORM_SH' installed-info '$d' '$APP_ID'" 2>/dev/null)
echo "installed on $d ($APP_ID):"
if [ -n "$info" ]; then printf '%s\n' "$info" | sed 's/^/  /'
else echo "  nothing: not installed, or the platform cannot see it"; exit 1; fi
printf '%s\n' "$info" | python3 "$HERE/buildgate.py" confirm "$APP_ID" "$d" "$*"
