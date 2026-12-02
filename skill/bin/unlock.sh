#!/bin/bash
# Clear a journey lock (BACKLOG item 181). Run by the user, in their own
# terminal or as a `!` command in Claude Code: both run outside the Bash
# sandbox. A sandboxed Bash call cannot write the lock directory, and the
# skill's hooks refuse any Claude call that names it or this script.
#
#   unlock.sh              list the locks, with what failed and when
#   unlock.sh <session>    clear that session's lock
#   unlock.sh --all        clear every lock
#
# The lock is written by hooks/journey-lock.sh when a driver.sh call prints
# `journey: FAILED`. While it is held, that session can read the screen and
# the docs and nothing else that drives, builds or reaches the Mac.
set -u
DIR=${MD_LOCK_DIR:-$HOME/.local/state/maestro-drive/locks}

show() {  # show <file>
  python3 - "$1" <<'PY' 2>/dev/null || cat "$1"
import json, sys
r = json.load(open(sys.argv[1]))
print("%s  %s line %s%s  at %s  in %s" % (
    r.get("session", "?"), r.get("journey", "?"), r.get("line", "?"),
    (" (" + r["step"] + ")") if r.get("step") else "", r.get("at", "?"), r.get("cwd", "?")))
PY
}

case "${1:-}" in
  "")
    if [ -z "$(ls -A "$DIR" 2>/dev/null)" ]; then echo "no journey locks"; exit 0; fi
    for f in "$DIR"/*; do show "$f"; done ;;
  --all)
    n=$(ls -A "$DIR" 2>/dev/null | wc -l)
    rm -f "$DIR"/* 2>/dev/null
    echo "cleared $n lock(s)" ;;
  -h|--help)
    sed -n '2,13p' "$0" | sed 's/^# \{0,1\}//' ;;
  *)
    f="$DIR/$(printf '%s' "$1" | tr -c 'A-Za-z0-9_.-' '_')"
    [ -e "$f" ] || { echo "no lock for session $1" >&2; exit 1; }
    show "$f"
    rm -f "$f" && echo "cleared" ;;
esac
