#!/bin/bash
# PreToolUse and PostToolUse hook — a failed journey locks the session's
# driving until the user clears it (BACKLOG item 181). The rules are in
# journey-lock.py beside this file:
#
#   journey-lock.sh post   PostToolUse, matcher Bash
#   journey-lock.sh pre    PreToolUse, matcher Bash, the file tools, and the
#                          maestro-mac and maestro-bridge MCP tools
#
# Fails closed for `pre`: with no python3 it cannot tell whether a lock is
# held, so if any lock exists it refuses the call. `post` with no python3
# writes nothing, and says so.
mode=${1:-pre}
input=$(cat)
PY=$(command -v python3)
if [ -z "$PY" ]; then
  dir=${MD_LOCK_DIR:-$HOME/.local/state/maestro-drive/locks}
  if [ "$mode" = pre ] && [ -n "$(ls -A "$dir" 2>/dev/null)" ]; then
    echo "Blocked: python3 is missing and a journey lock exists in $dir." >&2
    exit 2
  fi
  [ "$mode" = post ] && echo "maestro-drive: python3 is missing; a failed journey was not locked." >&2
  exit 0
fi
printf '%s' "$input" | "$PY" "$(dirname "$0")/journey-lock.py" "$mode"
