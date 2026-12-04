#!/bin/bash
# Confirm the build installed on a device as the one to test (BACKLOG item 182).
# Run from the project directory: by the user, in their own terminal or as a
# `!` command, or by a Claude session with the user's words (item 194):
#
#   [DEV=<udid>] confirm-build.sh [note...]   e.g. confirm-build.sh release/3.49 prod
#   confirm-build.sh --said '<the user's words>' [note]   from a session
#   confirm-build.sh --source <ref> --said '<the user's words>'   the branch or commit to build (item 187)
#   confirm-build.sh --show                   list what is confirmed
#
# It reads what the platform reports about the installed app (on a simulator:
# its path, executable time, version and build; on a phone: version and build),
# prints it, and records it under ~/.local/state/maestro-drive/builds/. In a
# Claude session, driver.sh refuses to run any journey until the build on the
# device matches that record, so a rebuild or reinstall needs confirming again.
# The note is free text for you: the branch, commit or flavour you chose.
#
# The record is the project's ($MD_BUILDS_DIR), so any session driving the device
# reads it. install.sh's permission rule keeps Claude's file tools out of that
# folder; when the sandbox blocks this script's own write (a session started in
# another repo), it goes through the bridge helper (item 197).
#
# Its output also goes to ${TMPDIR:-/tmp}/confirm-build.log, for Claude to read.
set -uo pipefail
LOG="${TMPDIR:-/tmp}/confirm-build.log"
exec > >(tee "$LOG") 2>&1
HERE=$(cd "$(dirname "$0")" && pwd)
if [ "${1:-}" = --show ]; then python3 "$HERE/buildgate.py" show; exit $?; fi
# From a Claude session (item 194): only the build the user's own message names,
# with their words, verbatim, as --said. They become the note, and the record
# names the session.
SAID=""; SOURCE=""
while :; do
  case "${1:-}" in
    --said)   SAID=${2:-}; shift 2 2>/dev/null || shift ;;
    --source) SOURCE=${2:-}; [ -n "$SOURCE" ] || { echo "confirm-build: --source needs a branch or commit" >&2; exit 2; }
              shift 2 ;;
    *) break ;;
  esac
done
if [ -n "${CLAUDE_CODE_SESSION_ID:-}" ]; then
  [ -n "$SAID" ] || { echo "confirm-build: from a session, confirm only the build the user named, with their words: confirm-build.sh --said '<the user's words>' [note]" >&2; exit 2; }
  export MD_CONFIRM_BY="session $CLAUDE_CODE_SESSION_ID"
fi
NOTE="$*"
[ -n "$SAID" ] && NOTE="user said: $SAID${NOTE:+ — $NOTE}"
. "$HERE/lib.sh"
q() { printf "'%s'" "$(printf '%s' "$1" | sed "s/'/'\\\\''/g")"; }

# The record is written where the user speaks (item 197): the session they are
# talking to records what they name, and a session driving the device or
# building reads it from the project and does not ask again. That session's
# sandbox may not cover the project's folder (it was started in another repo),
# so when the folder cannot be written from here the write goes through the
# bridge helper, which runs outside the sandbox (item 96), with the same record.
_record() {  # _record <buildgate args...>, the input on stdin
  local a cmd
  if { mkdir -p "$MD_BUILDS_DIR" && [ -w "$MD_BUILDS_DIR" ]; } 2>/dev/null; then
    python3 "$HERE/buildgate.py" "$@"; return $?
  fi
  if [ -z "${BRIDGE_DIR:-}" ] || ! [ -p "$BRIDGE_DIR/control" ]; then
    echo "confirm-build: the sandbox blocks writing $MD_BUILDS_DIR, and no bridge helper is serving." >&2
    echo "  Nothing was recorded. Start the helper (the maestro-bridge MCP tool, start) and run this again" >&2
    echo "  with BRIDGE_DIR set to the directory it prints." >&2
    return 3
  fi
  echo "confirm-build: the sandbox blocks writing $MD_BUILDS_DIR; recording through the bridge helper."
  cmd="MD_BUILDS_DIR=$(q "$MD_BUILDS_DIR") MD_CONFIRM_BY=$(q "${MD_CONFIRM_BY:-}") python3 $(q "$HERE/buildgate.py")"
  for a in "$@"; do cmd="$cmd $(q "$a")"; done
  TMO=60 _bridge_send "$cmd"
}

# The branch or commit to build (item 187): resolved in the Mac's checkout, so
# the record names a commit, not a ref that moves.
if [ -n "$SOURCE" ]; then
  [ -n "${REPO:-}" ] || { echo "confirm-build: REPO is not set, so there is no checkout to resolve $SOURCE in" >&2; exit 2; }
  commit=$(_ssh "cd $(q "$REPO") && git rev-parse --verify --quiet $(q "$SOURCE^{commit}")" </dev/null 2>/dev/null)
  [ -n "$commit" ] || { echo "confirm-build: $SOURCE is not a branch or commit in $REPO on $(_where)" >&2; exit 1; }
  echo "$SOURCE in $REPO is $commit"
  _record source-confirm "$APP_ID" "$SOURCE" "$commit" "$NOTE" </dev/null
  exit $?
fi

d=$(_dev) || exit 1
_helpers_ensure || exit 1
info=$(_ssh "sh '$PLATFORM_SH' installed-info '$d' '$APP_ID'" 2>/dev/null)
echo "installed on $d ($APP_ID):"
if [ -n "$info" ]; then printf '%s\n' "$info" | sed 's/^/  /'
else echo "  nothing: not installed, or the platform cannot see it"; exit 1; fi
printf '%s\n' "$info" | _record confirm "$APP_ID" "$d" "$NOTE"
