#!/bin/bash
# Put maestro-drive's Mac-side code on the Mac (BACKLOG item 183).
#
#   bin/install.sh            say which version's code the Mac has for this copy
#   bin/install.sh --setup    once, by the user: the session key and the dispatcher
#   bin/install.sh --dev      by the user, for testing: this checkout's code
#
# Claude sessions reach the Mac with a key of their own, ~/.ssh/maestro_session,
# whose authorized_keys line on the Mac runs only remote/dispatch.sh: the
# toolkit's verbs, and nothing else. The code those verbs run comes from a
# published release, which the dispatcher downloads from GitHub the first time
# a session asks for that version; no session can put code on the Mac.
#
# --setup and --dev use the user's own key (the ssh config's identity for the
# Mac), which the sandbox does not let a session read, so they are run with `!`
# in Claude Code or in the user's terminal. --setup is once per Mac: it makes
# the session key if there is none, installs the dispatcher as
# ~/.maestro-drive/dispatch.sh, and adds the key's line to authorized_keys.
# --dev is for testing changes from this checkout only: it copies remote/ and
# runners/ into ~/.maestro-drive/code/dev, which requests from a checkout use,
# and refreshes the dispatcher. Nothing in real use needs either.
#
# Each logs to /tmp/maestro-drive-install.log as well as the terminal.
set -uo pipefail
. "$(dirname "$0")/lib.sh"
SKILL=$(cd "$(dirname "$0")/.." && pwd)
LOG=${INSTALL_LOG:-/tmp/maestro-drive-install.log}

if _fs_shared; then
  mkdir -p "$RDIR" "$RDIR/flows" || exit 1
  echo "local transport: the code is already in place, so nothing was copied."
  echo "  modules:  $RMODS"
  echo "  helpers:  $RHELP"
  echo "  scratch:  $RDIR"
  exit 0
fi

# With the user's key: the ssh config's identity, never the session key.
_user_ssh() { timeout "${TMO:-120}" ssh "${SSH_OPTS[@]}" "$MAC_HOST" "$@"; }

case "${1:-}" in
  --setup)
    exec > >(tee -a "$LOG") 2>&1
    echo "== $(date '+%F %T') install.sh --setup"
    _pick_host || exit 1
    if [ ! -r "$MD_SESSION_KEY" ]; then
      ssh-keygen -q -t ed25519 -N '' -C 'maestro-drive session' -f "$MD_SESSION_KEY" ||
        { echo "could not make $MD_SESSION_KEY" >&2; exit 1; }
      echo "made the session key $MD_SESSION_KEY"
    fi
    pub=$(cat "$MD_SESSION_KEY.pub") || exit 1
    line="command=\"bash ~/.maestro-drive/dispatch.sh\",restrict $pub"
    _user_ssh "mkdir -p ~/.maestro-drive && cat > ~/.maestro-drive/dispatch.sh" < "$SKILL/remote/dispatch.sh" ||
      { echo "could not install the dispatcher on $MAC_HOST" >&2; exit 1; }
    printf '%s\n' "$line" | _user_ssh 'mkdir -p ~/.ssh && chmod 700 ~/.ssh && touch ~/.ssh/authorized_keys &&
      read -r l && k=${l##*restrict } && { grep -qF "$k" ~/.ssh/authorized_keys && echo "the session key is already in authorized_keys" ||
      { printf "%s\n" "$l" >> ~/.ssh/authorized_keys && chmod 600 ~/.ssh/authorized_keys && echo "added the session key to authorized_keys"; }; }' ||
      { echo "could not add the session key on $MAC_HOST" >&2; exit 1; }
    echo "dispatcher installed on $MAC_HOST as ~/.maestro-drive/dispatch.sh"
    echo "check: the session key runs a verb and is refused a raw command:"
    _mac ping </dev/null
    # The session key alone, as sessions send it: refused, exit 64.
    _md_ssh "$MAC_HOST" && timeout 30 ssh "${MD_SSH[@]}" "${SSH_OPTS[@]}" "$MD_SSH_HOST" id 2>&1 | head -2
    rc=${PIPESTATUS[0]}; [ "$rc" = 64 ] && echo "raw command refused (exit 64): set up" ||
      { echo "the session key ran a raw command, or did not connect (exit $rc): NOT set up" >&2; exit 1; }
    ;;
  --dev)
    exec > >(tee -a "$LOG") 2>&1
    echo "== $(date '+%F %T') install.sh --dev from $SKILL"
    [ -e "$SKILL/../.git" ] || { echo "--dev copies a checkout's code, and $SKILL is not in one" >&2; exit 2; }
    _pick_host || exit 1
    _user_ssh "mkdir -p ~/.maestro-drive && cat > ~/.maestro-drive/dispatch.sh" < "$SKILL/remote/dispatch.sh" || exit 1
    tar -C "$SKILL" --exclude=__pycache__ -czf - remote runners |
      _user_ssh 'set -e; c=~/.maestro-drive/code; rm -rf "$c/dev.new"; mkdir -p "$c/dev.new"
        tar -xzf - -C "$c/dev.new"; rm -rf "$c/dev"; mv "$c/dev.new" "$c/dev"; ls "$c/dev/remote" | wc -l' ||
      { echo "could not copy the code to $MAC_HOST" >&2; exit 1; }
    echo "this checkout's code ($(git -C "$SKILL" rev-parse --short HEAD 2>/dev/null)$(git -C "$SKILL" diff --quiet 2>/dev/null || echo ', with uncommitted changes')) is the Mac's dev code now"
    _mac ping </dev/null
    ;;
  "")
    _mac ping </dev/null && echo "the Mac has this copy's code ($(_md_version))"
    ;;
  *) echo "usage: $0 [--setup|--dev]" >&2; exit 2 ;;
esac
