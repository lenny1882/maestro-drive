#!/bin/bash
# Promote a draft journey (BACKLOG item 191). Run by the user, in their own
# terminal or as a `!` command in Claude Code, from the project directory:
#
#   promote.sh <name>             drafts/<name>.journey -> <name>.journey
#   promote.sh <name> --replace   the same, over a promoted journey of that name
#
# It runs the draft itself, on the device, and promotes it only when:
#   - the build installed on the device is the one you confirmed with
#     confirm-build.sh (item 182), and
#   - every line of the draft passes.
# Then it moves the draft out of drafts/ and records the promotion, with the
# file's hash, under ~/.local/state/maestro-drive/journeys/. From then on a
# failure of this journey locks the session that ran it (item 181), and
# `journey.sh status` shows it as promoted until its content changes.
#
# Claude cannot run this: the skill's hook refuses any call naming it, and the
# sandbox and install.sh's permission rule keep Claude out of the state folder.
# It reads no record of an earlier pass, so a pass a session reported cannot
# promote anything.
#
# Its output also goes to ${TMPDIR:-/tmp}/promote.log, for Claude to read.

_installed_info() {
  _mac platform "${PLATFORM:-ios}" installed-info "$DEV" "$APP_ID" </dev/null 2>/dev/null
}

_run_draft() {  # _run_draft <file>: no session id, so driver.sh records the result itself
  env -u CLAUDE_CODE_SESSION_ID "$HERE/driver.sh" script "$1"
}

_promote() {  # _promote <name> [--replace]
  local n=${1%.journey} replace=0 draft target info err rc
  [ "${2:-}" = --replace ] && replace=1
  HERE=${HERE:-$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)}
  [ -n "$n" ] || { echo "usage: promote.sh <name> [--replace]" >&2; return 2; }
  draft="$JOURNEY_DIR/drafts/$n.journey"; target="$JOURNEY_DIR/$n.journey"
  [ -r "$draft" ] || { echo "promote: no draft $draft" >&2; return 1; }
  if [ -e "$target" ] && [ "$replace" = 0 ]; then
    echo "promote: $n.journey is already promoted. To replace it with the draft: promote.sh $n --replace" >&2
    return 1
  fi

  info=$(_installed_info)
  [ -n "$info" ] || { echo "promote: cannot read the build installed on $DEV; is the app installed?" >&2; return 1; }
  if ! err=$(printf '%s\n' "$info" | python3 "$HERE/buildgate.py" check "$APP_ID" "$DEV" 2>&1); then
    printf '%s\n' "$err" | sed '/^The user chooses/,$d' | sed 's/^Blocked: /promote: /' >&2
    echo "  Confirm the build you want this journey to pass on, then promote again:" >&2
    echo "    DEV=$DEV $HERE/confirm-build.sh <branch or note>" >&2
    return 1
  fi

  echo "running drafts/$n.journey on $DEV ..."
  _run_draft "$draft"; rc=$?
  if [ "$rc" -ne 0 ]; then
    echo "promote: drafts/$n.journey failed (exit $rc), so it stays a draft." >&2
    return 1
  fi

  mv -f "$draft" "$target" || return 1
  if ! python3 "$HERE/journeyrec.py" promote "$JOURNEY_DIR" "$target" "$APP_ID" "$DEV" "$info"; then
    mv -f "$target" "$draft"
    echo "promote: could not write the promotion record, so nothing was promoted." >&2
    return 1
  fi
  python3 "$HERE/journeyrec.py" record "$JOURNEY_DIR" "$target" "$APP_ID" "$DEV" pass "$info" || true
  echo "promoted: $target"
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  set -uo pipefail
  LOG="${TMPDIR:-/tmp}/promote.log"
  exec > >(tee "$LOG") 2>&1
  HERE=$(cd "$(dirname "$0")" && pwd)
  # shellcheck disable=SC1091
  . "$HERE/lib.sh"
  DEV=$(_dev) || exit 1
  _helpers_ensure || exit 1
  _promote "$@"
fi
