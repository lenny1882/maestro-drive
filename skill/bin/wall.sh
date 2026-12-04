#!/bin/bash
# Every booted simulator, live, on one page — one URL that never changes.
#
#   ./bin/wall.sh            # start (or restart), print the URL
#   ./bin/wall.sh stop
#   ./bin/wall.sh status
#   ./bin/wall.sh log        # the last of the wall's own log, on the Mac
#
#   ./bin/wall.sh label [<udid>] <name> [--group <g>]   # name a tile
#   ./bin/wall.sh unlabel [<udid>]                      # clear it
#   ./bin/wall.sh wait <udid> [seconds]                 # wait for a peer's device, 300 s at most
#
# A name says what is being driven — "Checkout flow, PR 101" — where the tile
# otherwise says only which handset. The session driving the simulator sets it,
# over the same SSH it drives through; the wall only reads. Each label records
# which session wrote it, so a wrong name on a shared Mac is traceable. Devices sharing a
# --group are shown together under a heading, so several projects on one Mac
# stay apart. bin/drivers.sh up sets a default, and down clears it.
#
# This replaces bin/viewer.sh for watching. Maestro's own viewer cannot be
# published: `maestro mcp` puts it on "a free local port" so no URL is stable,
# it only attaches a device when exactly one simulator is booted, one viewer
# holds one device, and the stream URL it hands the browser is an absolute
# 127.0.0.1 address on a random port that no relay can carry. remote/wall.py
# spawns Maestro's capture binary per device and re-serves every stream from
# this one port instead. Backlog 64 and 65.
#
# It needs SimulatorKit where the capture binary looks for it. Xcode 27 moved it
# and Maestro older than 2.12.1 does not look there, so `status` says so rather
# than leaving a blank page to explain itself.
set -uo pipefail
# shellcheck disable=SC1091
. "$(dirname "$0")/lib.sh"
HERE=$(cd "$(dirname "$0")" && pwd)
# An ended session's label and idle driver are cleared before anything else
# (item 197), so nothing below meets a device held by a session that has gone.
_labels_reclaim

# $WALLPORT is ours and never moves, which is the whole point of the wall, so
# the only thing that differs between the transports is which host to name —
# and WALL_URL still overrides both (item 94, 4.3).
_url() {
  [ -n "$WALL_URL" ] && { printf '%s' "$WALL_URL"; return; }
  printf 'http://%s:%s/' "$(_urlhost)" "$WALLPORT"
}

# Which interface the wall serves on. Across a network the browser is on another
# machine, so it must be every interface. Locally the browser is on this one,
# and a wall bound to 0.0.0.0 here would put every app screen on whatever
# network this machine is sitting on. WALL_URL means the wall is reached some
# other way — a tunnel, a reverse proxy — so it takes the open bind with it.
_bind() {
  if _ports_here && [ -z "$WALL_URL" ]; then printf '127.0.0.1'
  else printf '0.0.0.0'
  fi
}

# The capture binary loads Apple's private SimulatorKit relative to the Xcode
# root. Xcode 27 moved it, and only Maestro 2.12.1's binary of those measured
# looks in both places (item 126). Nothing else in the wall can work until this
# is right, so it is checked first and reported in full.
_check_simulatorkit() {
  local out
  # Apple's private framework, loaded by Apple's capture binary. It is not a
  # question about the wall, it is a question about iOS — and it was the first
  # thing `start` and `status` did, so on any other platform the wall refused to
  # start over a framework that has nothing to do with it. Found running 4.3
  # against this Linux machine, where PLATFORM is android.
  [ "${PLATFORM:-ios}" = ios ] || return 0
  out=$(_ssh '~/.maestro/deps/simulator-server verify 2>&1 | grep -E "^\[[a-z]+\] ios:"')
  case "$out" in
    \[ok\]*) return 0 ;;
    "")      echo "could not run simulator-server verify on $(_where)" >&2; return 1 ;;
    *)
      cat >&2 <<MSG
$out

Xcode 27 moved SimulatorKit to Contents/SharedFrameworks. Maestro 2.12.1's capture
binary looks there as well; older ones do not. On the Mac, with no session driving,
because the install replaces the driver jar:

  curl -fsSL https://get.maestro.mobile.dev | MAESTRO_VERSION=2.12.1 bash

The install leaves the old binary in ~/.maestro/deps until something unpacks it:

  unzip -p ~/.maestro/lib/maestro-cli-2.12.1.jar deps/simulator-server/darwin/simulator-server > ~/.maestro/deps/simulator-server

If Maestro has to stay where it is, a symlink needing sudo also works, until the
next Xcode update removes it:

  sudo mkdir -p /Applications/Xcode.app/Contents/Developer/Library/PrivateFrameworks
  sudo ln -s /Applications/Xcode.app/Contents/SharedFrameworks/SimulatorKit.framework \\
             /Applications/Xcode.app/Contents/Developer/Library/PrivateFrameworks/
MSG
      return 1 ;;
  esac
}

case "${1:-start}" in
  label)
    shift
    udid=""; name=""; group=""; misplaced=""
    # The udid is optional and positional, so it is recognised by shape rather
    # than by a flag — anything that is not 36 characters of hex is the name.
    if [ $# -gt 0 ] && printf '%s' "$1" | grep -qE '^[0-9A-Fa-f-]{36}$'; then
      udid=$1; shift
    fi
    # Everything that is not a udid and not --group used to fall through to the
    # catch-all and BECOME the label, so `wall.sh label --help` set the label to
    # "--help" instead of printing this usage line, and a mistyped --groupp
    # wrote itself into the name. Neither said anything: both exit 0 and print
    # the label they just wrote as though it were what was asked for.
    #
    # The cost is not the wrong text, it is whose device it lands on. With no
    # udid the label goes to whatever _dev resolves to, which on a Mac two
    # sessions are sharing is whichever device has a driver up — so running
    # `label --help` to check the syntax overwrote a peer's label. Item 67 exists
    # because a label is evidence of who is driving what; this erased it by
    # accident, from a command whose intent was to read the usage.
    _label_usage() { echo "usage: $0 label [<udid>] <name> [--group <g>]"; }
    endflags=0
    while [ $# -gt 0 ]; do
      if [ "$endflags" = 1 ]; then
        name="${name:+$name }$1"; shift; continue
      fi
      case "$1" in
        # A label that genuinely starts with a dash goes after --, which is the
        # convention every other tool uses and the reason an unknown flag can be
        # refused rather than absorbed.
        --) endflags=1; shift ;;
        -h|--help) _label_usage; exit 0 ;;
        --group) [ $# -ge 2 ] || { echo "label: --group needs a value" >&2; exit 2; }
                 group=$2; shift 2 ;;
        --group=*) group=${1#--group=}; shift ;;
        -*) echo "label: unknown option $1" >&2
            _label_usage >&2
            echo "  a label starting with a dash goes after --:  $0 label -- $1" >&2
            exit 2 ;;
        *) # A device id after the name used to become part of the name, and the
           # label went to _dev's device instead (item 109): three sessions
           # labelled a peer's simulator that way and were told it worked.
           if printf '%s' "$1" | grep -qE '^[0-9A-Fa-f-]{36}$'; then
             misplaced=$1; shift; continue
           fi
           name="${name:+$name }$1"; shift ;;
      esac
    done
    if [ -n "${misplaced:-}" ]; then
      echo "label: $misplaced is a device id; it goes before the name" >&2
      echo "  $0 label $misplaced '${name:-<name>}'${group:+ --group $group}" >&2
      exit 2
    fi
    [ -n "$name" ] || { _label_usage >&2; exit 2; }
    [ -n "$udid" ] || udid=$(_dev) || exit 1
    # Relabelling a device another session named today hides who holds it
    # (item 112).
    _label_guard "$udid" || exit 1
    printf 'name=%s\ngroup=%s\nby=%s\n' "$name" "$group" "$(_label_by)" |
      _ssh "mkdir -p '$RDIR/labels' && cat > '$RDIR/labels/$udid'" || exit 1
    echo "$udid: $name${group:+  (group: $group)}"
    ;;

  wait)
    # Wait, with a bound, for a device another live session holds (item 197).
    udid=${2:-}
    [ -n "$udid" ] || { echo "usage: $0 wait <udid> [seconds, default 300]" >&2; exit 2; }
    _label_wait "$udid" "${3:-300}"; exit $?
    ;;

  unlabel)
    shift
    udid=${1:-}
    [ -n "$udid" ] || udid=$(_dev) || exit 1
    _label_guard "$udid" || exit 1
    _ssh "rm -f '$RDIR/labels/$udid'" && echo "$udid: label cleared"
    ;;

  stop)
    _ssh "pkill -f 'wall.py $WALLPORT' && echo stopped || echo 'not running'"
    ;;

  status)
    _check_simulatorkit
    _ssh "if pgrep -f 'wall.py $WALLPORT' >/dev/null; then echo 'wall: running'
[ -e '$RDIR/wall.log' ] || echo \"wall: its log was deleted while it ran, so nothing can read what it says. Restart it: wall.sh start\"
else echo 'wall: not running'; fi"
    url=$(_url)
    code=$(curl -s -o /dev/null -w '%{http_code}' --max-time 8 "$url")
    echo "$url -> HTTP $code"
    [ "$code" = "200" ] && _ssh "curl -s --max-time 8 http://127.0.0.1:$WALLPORT/api/devices"
    echo
    ;;

  log)
    # A wall outlives its log when $RDIR is rebuilt under it: the process keeps
    # writing to a file with no name (item 127). "no log yet" would be wrong.
    _ssh "if [ -e '$RDIR/wall.log' ]; then tail -n 40 '$RDIR/wall.log'
elif pgrep -f 'wall.py $WALLPORT' >/dev/null; then echo \"the running wall's log was deleted while it ran, so nothing can read it. Restart the wall for a new one: wall.sh start\"
else echo 'no log yet'; fi"
    ;;

  start)
    _check_simulatorkit || exit 1
    _ssh "mkdir -p '$RDIR' '$RHELP' '$RMODS/${PLATFORM:-ios}'"
    _push "$HERE/../remote/wall.py" "$RHELP/wall.py" || exit 1
    # wall.py asks the platform which devices exist and what streams one, and it
    # looks for the module beside itself. Sent here as well as by bin/install.sh
    # so that starting the wall never depends on install.sh having been run.
    _push "$HERE/../runners/${PLATFORM:-ios}/platform.sh" \
          "$RMODS/${PLATFORM:-ios}/platform.sh" || exit 1

    # Start it, then show what it said. viewer.sh sent the remote script's
    # stderr to /dev/null, so the one line explaining a failure — "no service on
    # port N to republish" — was never seen by anyone. Do not repeat that.
    _ssh "pkill -f 'wall.py $WALLPORT' 2>/dev/null; sleep 1
cd '$RDIR' && nohup python3 '$RHELP/wall.py' $WALLPORT $(_bind) > wall.log 2>&1 &
sleep 6
tail -n 20 '$RDIR/wall.log'"

    url=$(_url)
    for _ in 1 2 3 4 5; do
      code=$(curl -s -o /dev/null -w '%{http_code}' --max-time 8 "$url")
      [ "$code" = "200" ] && { echo; echo "$url"; exit 0; }
      sleep 2
    done
    echo "the wall did not answer on $url (HTTP $code)" >&2
    echo "  its own log:  $0 log" >&2
    exit 1
    ;;

  *) echo "usage: $0 [start|stop|status|log|label|unlabel|wait]" >&2; exit 2 ;;
esac
