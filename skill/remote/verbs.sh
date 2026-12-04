#!/bin/bash
# The toolkit's verbs: everything maestro-drive runs on the machine with the
# device (BACKLOG item 183).
#
#   verbs.sh <verb> [<arg>...]
#
# Across ssh, remote/dispatch.sh runs this from the version's code folder on the
# Mac, after decoding the request; it is the only route a session's key has. On
# this machine (local and bridge transports) bin/lib.sh's _mac runs it directly.
# Either way the caller sets RDIR, RHELP, RMODS and, from the project's conf,
# REPO, RJAVA and RMAESTRO.
#
# Each verb holds the shell one place in bin/ used to send as a script, and
# checks each argument by its shape before using it, so no argument is ever run
# as shell. A path argument must lie under the scratch folder ($RDIR), the
# project's checkout ($REPO) or the simulators' data folder; nothing else.
set -u
verb=${1:-}; shift 2>/dev/null

# --- the environment the old payload set ------------------------------------
# Across ssh PATH is replaced, as REMOTE_ENV did: a non-interactive ssh shell
# has neither Java nor Maestro on it. Locally it is added to, as LOCAL_ENV did.
if [ "${MD_VIA:-local}" = ssh ]; then
  PATH=/usr/bin:/bin:/usr/sbin:/sbin:$HOME/.maestro/bin${RMAESTRO:+:$RMAESTRO}
else
  PATH=$PATH:$HOME/.maestro/bin${RMAESTRO:+:$RMAESTRO}
fi
export PATH
# The JDK: the conf's $RJAVA when it is there, else the fallback bin/lib.sh's
# _JAVA_ENV_FALLBACK ran per command (macOS's registry, then the shell's java).
if [ -n "${RJAVA:-}" ] && [ -x "$RJAVA/bin/java" ]; then
  JAVA_HOME=$RJAVA
else
  [ -n "${RJAVA:-}" ] && {
    echo "maestro-drive: the conf records RJAVA=$RJAVA and there is no JDK there." >&2
    echo '  Looking for another one. Re-record it:  bin/init.sh --detect' >&2; }
  if [ -z "${JAVA_HOME:-}" ] || [ ! -x "${JAVA_HOME:-}/bin/java" ]; then
    JAVA_HOME=
    [ -x /usr/libexec/java_home ] && JAVA_HOME=$(/usr/libexec/java_home 2>/dev/null)
    if [ -z "$JAVA_HOME" ]; then
      _j=$(command -v java 2>/dev/null)
      while [ -L "$_j" ]; do
        _l=$(readlink "$_j")
        case "$_l" in /*) _j=$_l ;; *) _j=$(dirname "$_j")/$_l ;; esac
      done
      case "$_j" in ""|/usr/bin/java) _j= ;; esac
      [ -n "$_j" ] && JAVA_HOME=${_j%/bin/java}
    fi
  fi
fi
if [ -n "${JAVA_HOME:-}" ] && [ -x "$JAVA_HOME/bin/java" ]; then
  PATH=$JAVA_HOME/bin:$PATH; export JAVA_HOME PATH
fi
: "${RDIR:=/tmp/maestro-mac}"; : "${RHELP:=$(cd "$(dirname "$0")" && pwd)}"
: "${RMODS:=$(cd "$(dirname "$0")/../runners" && pwd)}"; : "${REPO:=}"
export RDIR RHELP RMODS REPO
mkdir -p "$RDIR" 2>/dev/null
cd "${REPO:-$RDIR}" 2>/dev/null || cd "$RDIR" || true

# --- argument checks ----------------------------------------------------------
_bad() { echo "maestro-drive verb $verb: refused: $1" >&2; exit 64; }
_id()   { case "$1" in ""|-*|*[!A-Za-z0-9._:-]*) _bad "not a device id: $1" ;; esac; }
_port() { case "$1" in ""|*[!0-9]*) _bad "not a port: $1" ;; esac; [ "${#1}" -le 5 ] || _bad "not a port: $1"; }
_num()  { case "$1" in ""|*[!0-9]*) _bad "not a number: $1" ;; esac; }
_secs() { case "$1" in ""|.*|*.|*[!0-9.]*|*.*.*) _bad "not a number of seconds: $1" ;; esac; }
_word() { case "$1" in ""|-*|*[!A-Za-z0-9._-]*) _bad "not a name: $1" ;; esac; }
_text() { case "$1" in *"
"*) _bad "a value with a line break" ;; esac; }
_mod()  { case "$1" in ""|*[!a-z-]*) _bad "not a module: $1" ;; esac; }
_path() {
  case "$1" in /*) ;; *) _bad "not an absolute path: $1" ;; esac
  case "/$1/" in */../*) _bad "a path with .. in it: $1" ;; esac
  _text "$1"
  case "$1" in
    "$RDIR"|"$RDIR"/*) return 0 ;;
    "$HOME"/Library/Developer/*) return 0 ;;
  esac
  [ -n "$REPO" ] && case "$1" in "$REPO"|"$REPO"/*) return 0 ;; esac
  _bad "a path outside the scratch folder, the checkout and the simulators' data: $1"
}
# The arguments to a module verb: options and words pass, paths are checked.
_margs() { local a; for a; do case "$a" in /*) _path "$a" ;; *) _text "$a" ;; esac; done; }
_by_file() { printf '%s' "$1" | tr -c 'A-Za-z0-9._-' '_'; }
_platform() { local m=$1; shift; _mod "$m"; [ -r "$RMODS/$m/platform.sh" ] || _bad "no platform module $m"; RDIR=$RDIR RHELP=$RHELP sh "$RMODS/$m/platform.sh" "$@"; }
_framework() { local m=$1; shift; _mod "$m"; [ -r "$RMODS/$m/framework.sh" ] || _bad "no framework module $m"; RDIR=$RDIR RHELP=$RHELP sh "$RMODS/$m/framework.sh" "$@"; }

L="$RDIR/labels"
PORTS_MAP="$RDIR/ports.map"

# --- device ownership (items 112, 183) ----------------------------------------
# A verb that acts on a device refuses, exit 65, when another session holds it:
# its label names another BY than the request's, was written today by this
# Mac's clock, and is under LABEL_STALE_AFTER old or has a driver in use. The
# same rules as _label_guard in lib.sh, less "its session runs on the machine
# the request came from", which only that machine can see; the client's guard
# adds it before asking. BY comes in the request's context. A request with no
# BY is no one's, so every labelled device refuses it.
STALE=${LABEL_STALE_AFTER:-3600}
_mtime() { stat -c %Y "$1" 2>/dev/null || stat -f %m "$1" 2>/dev/null; }
_day()   { date -d "@$1" +%F 2>/dev/null || date -r "$1" +%F; }
_held_why() {  # _held_why <udid>: prints why another session holds it; 1 when none does
  local F="$L/$1" by M age row port mod idle
  [ -s "$F" ] || return 1
  by=$(sed -n 's/^by=//p' "$F" | head -1)
  [ -n "$by" ] && [ "$by" != "${BY:-}" ] || return 1
  M=$(_mtime "$F") || return 1
  [ "$(_day "$M")" = "$(date +%F)" ] || return 1
  age=$(( $(date +%s) - M ))
  if [ "$age" -lt "$STALE" ]; then echo "$by; it was written $(( age / 60 )) min ago"; return 0; fi
  for mod in "$RMODS"/*/platform.sh; do
    row=$(sh "$mod" driver-scan 2>/dev/null | awk -v d="$1" '$1==d{print $2; exit}')
    [ -n "$row" ] || continue
    port=$row
    idle=$(sh "$mod" driver-idle "$1" "$port" 2>/dev/null) || idle=
    case "$idle" in ""|*[!0-9]*) idle= ;; esac
    if [ -z "$idle" ] || [ "$idle" -lt "$STALE" ]; then echo "$by; the device has a driver in use, on port $port"; return 0; fi
  done
  return 1
}
_held() {  # _held <udid>...: refuses, exit 65, if another session holds any
  local u why
  for u; do
    why=$(_held_why "$u") || continue
    echo "maestro-drive verb $verb: refused: $u is held by another session: $why." >&2
    echo "  Use another device, or wait for this one, up to 5 min:  wall.sh wait $u 300" >&2
    exit 65
  done
}
_held_none() {  # refuses, exit 65, while another session holds any device
  local f; for f in "$L"/*; do [ -f "$f" ] && _held "${f##*/}"; done; return 0
}

case "$verb" in
  ping) echo "maestro-drive ${MD_VERSION:-local}" ;;

  # --- the modules --------------------------------------------------------------
  platform)   [ $# -ge 2 ] || _bad "platform <module> <verb> [args]"
              _mod "$2"
              case "$2" in boot|shutdown|install|uninstall|driver-up|driver-down|launch|kill|prefs-flush)
                [ $# -ge 3 ] && _held "$3" ;; esac
              _margs "${@:3}"; _platform "$@" ;;
  framework)  [ $# -ge 2 ] || _bad "framework <module> <verb> [args]"
              _mod "$2"; _margs "${@:3}"; _framework "$@" ;;
  driver-build)  # the phone driver from source (item 163)
              [ "${1:--}" = - ] || _id "$1"
              bash "$RMODS/ios-device/driver/make.sh" "${1:--}" ;;

  # --- the Mac itself -----------------------------------------------------------
  load)       sysctl -n vm.loadavg ;;
  mac-ip)     ipconfig getifaddr en0 2>/dev/null || ipconfig getifaddr en1 2>/dev/null ;;
  maestro-version) maestro --version 2>/dev/null | tail -1 ;;
  simkit-verify) ~/.maestro/deps/simulator-server verify 2>&1 | grep -E "^\[[a-z]+\] ios:" ;;
  versions)
    p=$(command -v maestro 2>/dev/null)
    [ -n "$p" ] && ls "$(dirname "$p")/../lib" 2>/dev/null | sed -n "s/^maestro-cli-\(.*\)\.jar$/installed \1/p" | head -1
    for r in mobile-dev-inc/maestro lenny1882/maestro-drive; do
      u=$(curl -sS -m 3 -o /dev/null -w "%{redirect_url}" "https://github.com/$r/releases/latest" 2>/dev/null)
      echo "latest $r ${u##*/}"
    done ;;
  http-status) _port "$1"; curl -s -m 4 -o /dev/null -w '%{http_code}' "http://127.0.0.1:$1/status" 2>/dev/null ;;
  devdrv-log)  # the on-device driver's log, when it is recent (items 46, 165)
    _id "$1"; f=$HOME/devdrv-$1.log; [ -f "$f" ] || exit 0
    now=$(date +%s); m=$(stat -c %Y "$f" 2>/dev/null || stat -f %m "$f" 2>/dev/null || echo 0)
    [ $((now - m)) -lt 600 ] || exit 0
    tail -6 "$f"; echo @@match
    grep -E "ScreenSizeHelper|Not implemented yet|Certificate is not trusted|explicitly trusted by the user" "$f" | head -3 ;;

  # --- the checkout -------------------------------------------------------------
  repo-head)
    [ -n "$REPO" ] || _bad "no REPO in the context"
    cd "$REPO" && git rev-parse HEAD && { git symbolic-ref -q --short HEAD || echo; } &&
      git status --porcelain -uno | wc -l ;;
  repo-resolve)
    [ -n "$REPO" ] || _bad "no REPO in the context"
    case "$1" in ""|-*|*[!A-Za-z0-9._/^{}~@-]*) _bad "not a git ref: $1" ;; esac
    cd "$REPO" && git rev-parse --verify --quiet "$1^{commit}" ;;

  # --- labels, claims and the rig (items 67, 112, 197) ---------------------------
  label-rows)  # udid|label day|today|by|name|age in seconds, for one label or all
    [ $# -eq 0 ] || _id "$1"
    cd "$L" 2>/dev/null || exit 0; T=$(date +%Y-%m-%d); N=$(date +%s)
    if [ $# -gt 0 ]; then set -- "$1"; else set -- *; fi
    for F; do [ -s "$F" ] || continue
      M=$(stat -c %Y "$F" 2>/dev/null || stat -f %m "$F" 2>/dev/null || echo "$N")
      printf '%s|%s|%s|%s|%s|%s\n' "$F" "$(date -r "$F" +%Y-%m-%d 2>/dev/null)" "$T" \
        "$(sed -n 's/^by=//p' "$F" | head -1)" "$(sed -n 's/^name=//p' "$F" | head -1)" "$(( N - M ))"
    done ;;
  label-set)   # <udid> <name> <group> <by>
    _id "$1"; _text "$2"; _text "$3"; _text "$4"; _held "$1"
    mkdir -p "$L" && printf 'name=%s\ngroup=%s\nby=%s\n' "$2" "$3" "$4" > "$L/$1" ;;
  label-default)  # <udid> <name> <group> <by> <driver-live 0|1> <stale-after>
    # Fills a blank, keeps this session's, keeps one with a live driver, and
    # reclaims one older than <stale-after> seconds.
    _id "$1"; _text "$2"; _text "$3"; _text "$4"; _num "$5"; _num "$6"
    mkdir -p "$L"; F="$L/$1"; body=$(printf 'name=%s\ngroup=%s\nby=%s\n' "$2" "$3" "$4")
    if [ ! -s "$F" ]; then printf '%s\n' "$body" > "$F"; exit 0; fi
    grep -qxF "by=$4" "$F" 2>/dev/null && exit 0
    [ "$5" = 1 ] && exit 0
    AGE=$(( $(date +%s) - $(stat -c %Y "$F" 2>/dev/null || stat -f %m "$F" 2>/dev/null || date +%s) ))
    [ "$AGE" -gt "$6" ] && printf '%s\n' "$body" > "$F"; exit 0 ;;
  label-clear) _id "$1"; _held "$1"; rm -f "$L/$1" ;;
  label-drop-if)  # <udid> <by>: only if the label still names that session
    _id "$1"; _text "$2"; grep -qxF "by=$2" "$L/$1" 2>/dev/null && rm -f "$L/$1" ;;
  labels-by)   cd "$L" 2>/dev/null && grep -H '^by=' * 2>/dev/null | sed 's/:by=/ /' ;;
  labels-not-by) _text "$1"; grep -l . "$L"/* 2>/dev/null | xargs grep -L "$1" 2>/dev/null ;;
  labels-clear-all) _held_none; rm -rf "$L" ;;
  claim-add)   # <by> <udid>: a phone forwarder this session started
    _text "$1"; _id "$2"; C="$RDIR/claims/$(_by_file "$1")"
    mkdir -p "$RDIR/claims"; grep -qx "$2" "$C" 2>/dev/null || echo "$2" >> "$C" ;;
  claims-release)  # <by>: this session's labels and forwarders, at its end
    _text "$1"; mine=$1
    if cd "$L" 2>/dev/null; then for F in *; do
      [ -f "$F" ] && grep -qxF "by=$mine" "$F" && rm -f "$F" && echo "released $F: label cleared"
    done; fi
    C="$RDIR/claims/$(_by_file "$mine")"; [ -f "$C" ] || exit 0
    for U in $(cat "$C"); do
      case "$U" in *[!A-Za-z0-9._:-]*) continue ;; esac
      if [ -s "$L/$U" ] && ! grep -qxF "by=$mine" "$L/$U"; then
        echo "released $U: forwarder left up, the device is another session's now"; continue
      fi
      sh "$RMODS/ios-device/platform.sh" driver-down "$U" >/dev/null 2>&1
      echo "released $U: forwarder stopped"
    done
    rm -f "$C" ;;
  rig-add)   _text "$1"; _id "$2"; R="$RDIR/rig/$(_by_file "$1")"
             mkdir -p "$RDIR/rig"; grep -qx "$2" "$R" 2>/dev/null || echo "$2" >> "$R" ;;
  rig-list)  _text "$1"; cat "$RDIR/rig/$(_by_file "$1")" 2>/dev/null ;;
  rig-clear) _text "$1"; rm -f "$RDIR/rig/$(_by_file "$1")" ;;
  rig-all)   cat "$RDIR"/rig/* 2>/dev/null ;;
  rig-down-one)  # <module> <udid>: driver, label and simulator
    _mod "$1"; _id "$2"; _held "$2"
    _platform "$1" driver-down "$2" 2>/dev/null
    rm -f "$L/$2"
    _platform "$1" shutdown "$2" 2>/dev/null; true ;;
  label-clear-shutdown) _mod "$1"; _id "$2"; _held "$2"; rm -f "$L/$2"; _platform "$1" shutdown "$2" 2>/dev/null; true ;;
  driver-scan-all)  # <module>: its drivers and the phones' forwarders, with the module that saw each
    _mod "$1"
    for M in "$RMODS/$1/platform.sh" "$RMODS/ios-device/platform.sh"; do
      [ -r "$M" ] || continue
      sh "$M" driver-scan 2>/dev/null | awk -v m="${M%/platform.sh}" 'NF>=2{n=split(m,a,"/"); print $1, $2, a[n]}'
    done | awk '!seen[$1" "$2]++' ;;
  driver-stop)  # <pid> <udid>: only a driver process
    _num "$1"; _id "$2"; _held "$2"
    case "$(ps -o command= -p "$1" 2>/dev/null)" in
      *xcodebuild*|*maestro*|*iproxy.py*|*XCTRunner*|*Runner*) kill "$1" 2>/dev/null ;;
      "") ;;
      *) _bad "process $1 is not a driver" ;;
    esac
    pkill -f "test-without-building.*$2" 2>/dev/null; true ;;
  drivers-stop-all)
    _held_none
    pkill -f 'maestro-driver-iosUITests-Runner' 2>/dev/null
    pkill -f 'test-without-building' 2>/dev/null; true ;;

  # --- remembered ports (item 132) -------------------------------------------------
  ports-read)  cat "$PORTS_MAP" 2>/dev/null ;;
  ports-set)   _id "$1"; _port "$2"
               grep -v "^$1 " "$PORTS_MAP" 2>/dev/null > "$PORTS_MAP.tmp"
               echo "$1 $2" >> "$PORTS_MAP.tmp"; mv -f "$PORTS_MAP.tmp" "$PORTS_MAP" ;;
  ports-drop)  _id "$1"; grep -v "^$1 " "$PORTS_MAP" 2>/dev/null > "$PORTS_MAP.tmp"
               mv -f "$PORTS_MAP.tmp" "$PORTS_MAP" ;;
  ports-clear) rm -f "$PORTS_MAP" ;;

  # --- relays, the wall and the viewer ------------------------------------------------
  relay-start)  # <listen> <target> [logname]: republish a loopback port (relay.py)
    # Exit 4, starting nothing, when nothing listens on <target>. pkill matches
    # any relay on <listen>, whatever its target: a stale one pointing at the
    # wrong port holds the socket and beats the right one to it.
    _port "$1"; _port "$2"; [ $# -lt 3 ] || _word "$3"
    lsof -nP -iTCP:"$2" -sTCP:LISTEN >/dev/null 2>&1 || { echo "nothing listening on $2" >&2; exit 4; }
    pkill -f "relay.py $1 " 2>/dev/null
    lg=/dev/null; [ $# -ge 3 ] && lg="$RDIR/$3"
    # The whole group is redirected, not just python: the forked subshell would
    # otherwise hold the ssh channel open and the verb would never return.
    ( cd "$RDIR" && exec nohup python3 "$RHELP/relay.py" "$1" "$2" ) < /dev/null > "$lg" 2>&1 &
    sleep 1
    lsof -nP -iTCP:"$1" -sTCP:LISTEN >/dev/null 2>&1 && echo 'relay up' || echo 'relay FAILED'
    [ $# -ge 3 ] && cat "$RDIR/$3"; true ;;
  relay-stop)  _port "$1"; pkill -f "relay.py $1 " && echo stopped || echo 'not running' ;;
  mcp-viewers)
    for p in $(pgrep -f "maestro.cli.AppKt mcp" 2>/dev/null); do
      for port in $(lsof -nP -a -p "$p" -iTCP -sTCP:LISTEN 2>/dev/null |
                    sed -nE "s|.*TCP 127\.0\.0\.1:([0-9]+) \(LISTEN\).*|\1|p"); do
        n=$(curl -s --max-time 4 "http://127.0.0.1:$port/api/device/targets" | grep -o "deviceId" | grep -c .)
        [ "${n:-0}" -gt 0 ] && echo "$port $n"
      done
    done ;;
  wall-start)  # <port> <bind address> <platform>
    _port "$1"; case "$2" in 127.0.0.1|0.0.0.0) ;; *) _bad "not a bind address: $2" ;; esac
    _mod "$3"
    pkill -f "wall.py $1" 2>/dev/null; sleep 1
    ( cd "$RDIR" && PLATFORM=$3 exec nohup python3 "$RHELP/wall.py" "$1" "$2" ) < /dev/null > "$RDIR/wall.log" 2>&1 &
    sleep 6
    tail -n 20 "$RDIR/wall.log" ;;
  wall-stop)   _port "$1"; pkill -f "wall.py $1" && echo stopped || echo 'not running' ;;
  wall-status)
    _port "$1"
    if pgrep -f "wall.py $1" >/dev/null; then echo 'wall: running'
      [ -e "$RDIR/wall.log" ] || echo "wall: its log was deleted while it ran, so nothing can read what it says. Restart it: wall.sh start"
    else echo 'wall: not running'; fi ;;
  wall-log)
    _port "$1"
    if [ -e "$RDIR/wall.log" ]; then tail -n 40 "$RDIR/wall.log"
    elif pgrep -f "wall.py $1" >/dev/null; then echo "the running wall's log was deleted while it ran, so nothing can read it. Restart the wall for a new one: wall.sh start"
    else echo 'no log yet'; fi ;;
  wall-devices) _port "$1"; curl -s --max-time 8 "http://127.0.0.1:$1/api/devices" ;;

  # --- driving ------------------------------------------------------------------------
  hierarchy)  # <device>
    _id "$1"
    maestro --device "$1" hierarchy > "$RDIR/hier.json" 2>/dev/null
    python3 "$RHELP/hier.py" "$RDIR/hier.json" ;;
  flow-run)  # <module> <device> <settle> <quiet 0|1> <shot name|-> [-e KEY=VALUE]...  flow on stdin
    _mod "$1"; _id "$2"; _secs "$3"; _num "$4"; [ "$5" = - ] || _word "$5"; _held "$2"
    m=$1 d=$2 settle=$3 quiet=$4 shot=$5; shift 5
    envs=(); while [ $# -gt 0 ]; do
      [ "$1" = -e ] && [ $# -ge 2 ] || _bad "flow-run takes -e KEY=VALUE pairs only"
      case "$2" in [A-Za-z_]*=*) _text "$2" ;; *) _bad "not KEY=VALUE: $2" ;; esac
      envs+=(-e "$2"); shift 2
    done
    mkdir -p "$RDIR/flows"; cat > "$RDIR/flows/_adhoc.yaml"
    maestro --device "$d" test ${envs[@]+"${envs[@]}"} "$RDIR/flows/_adhoc.yaml" > "$RDIR/flow.out" 2>&1
    _rc=$?
    grep -vE '^\s*$|Maestro Cloud|maestro cloud|Debug tests faster|^[│╭╰]' "$RDIR/flow.out" | tail -15
    if [ "$quiet" = 0 ]; then
      sleep "$settle"; echo '--- hierarchy ---'
      maestro --device "$d" hierarchy > "$RDIR/hier.json" 2>/dev/null
      python3 "$RHELP/hier.py" "$RDIR/hier.json"
    fi
    if [ "$shot" != - ]; then
      echo '--- screenshot ---'
      _platform "$m" screenshot "$d" "$RDIR/$shot.png" && echo "$RDIR/$shot.png"
    fi
    exit $_rc ;;
  screenshot)  # <module> <device> <name> <sleep> <base64 0|1>
    _mod "$1"; _id "$2"; _word "$3"; _secs "$4"; _num "$5"
    sleep "$4"; _platform "$1" screenshot "$2" "$RDIR/$3.png" || exit 1
    [ "$5" = 1 ] && base64 < "$RDIR/$3.png"; true ;;
  img-sips)  # <rotate> <crop h,w,y,x|-> <scale %|->: an image on stdin, base64 out
    _num "$1"; [ "$2" = - ] || case "$2" in *[!0-9,]*) _bad "not a crop: $2" ;; esac
    [ "$3" = - ] || _num "$3"
    i="$RDIR/img-in-$$.png"; o="$RDIR/img-out-$$.png"
    cat > "$i" && cp -f "$i" "$o" || exit 1
    [ "$1" = 0 ] || sips -r "$1" "$o" --out "$o" >/dev/null || exit 1
    if [ "$2" != - ]; then
      IFS=, read -r CH CW CY CX <<< "$2"
      sips -c "$CH" "$CW" --cropOffset "$CY" "$CX" "$o" --out "$o" >/dev/null || exit 1
    fi
    if [ "$3" != - ]; then
      w=$(sips -g pixelWidth "$o" | awk '/pixelWidth/{print $2}')
      sips --resampleWidth $(( w * $3 / 100 )) "$o" --out "$o" >/dev/null || exit 1
    fi
    base64 < "$o"; rm -f "$i" "$o" ;;
  prefs)  # <module> <device> <app id> <raw 0|1>
    _mod "$1"; _id "$2"; _word "$3"; _num "$4"
    _platform "$1" prefs-flush "$2" "$3" >/dev/null 2>&1
    if [ "$4" = 1 ]; then _platform "$1" prefs-read --raw "$2" "$3"; else _platform "$1" prefs-read "$2" "$3"; fi ;;
  traffic)  # <framework> <device> [request id]
    _mod "$1"; _id "$2"; [ $# -lt 3 ] || _word "$3"
    set -e
    V=$(_framework "$1" inspect "$2" "$RDIR/vmservice-$2"); V=$(printf '%s\n' "$V" | tail -1)
    B=${V%% *}; I=${V##* }
    if [ $# -lt 3 ]; then _framework "$1" traffic-list "$B" "$I"
    else _framework "$1" traffic-one "$B" "$I" "$3"; fi ;;
  install-all)  # <module> <artefact> <app id> <device>...: ONE round trip, the OR of the installs
    _mod "$1"; _path "$2"; [ -z "$3" ] || _word "$3"; m=$1 a=$2 id=$3; shift 3
    for u; do _id "$u"; done; _held "$@"
    rc=0; for u; do _id "$u"; _platform "$m" install "$u" "$a" "$id" || rc=1; done; exit $rc ;;
  preflight)  # <platform> <framework> <device> <app id> <build marker>
    _mod "$1"; _mod "$2"; _id "$3"; [ -z "$4" ] || _word "$4"; _text "$5"
    P=$1 F=$2 d=$3 id=$4
    if [ "$P" != android ]; then
      echo '== maestro upgrade =='; sh "$RHELP/upgradecheck.sh"; echo
    fi
    if _RG=$(_framework "$F" residue 2>/dev/null); then RESIDUE_GLOBS=$_RG; export RESIDUE_GLOBS; fi
    echo '== branch / working tree =='
    sh "$RHELP/gitstate.sh" --run "$REPO"
    echo; echo "== app installed on $d? =="
    _platform "$P" installed-info "$d" "$id" > "$RDIR/appinfo" 2>/dev/null
    C=$(sed -n 's/^container=//p' "$RDIR/appinfo" | tail -1)
    if [ -s "$RDIR/appinfo" ]; then sed 's/^/  /' "$RDIR/appinfo"
    else echo '  not installed, or the platform cannot see it'; fi
    echo; echo '== is that the code under test? =='
    BV=$(_framework "$F" version "$REPO" 2>/dev/null) || BV=
    sh "$RHELP/appcheck.sh" --run "$RDIR/appinfo" "$REPO" "$5" "$BV"
    echo; echo '== supported orientations =='
    if [ -n "$C" ]; then _platform "$P" orientations "$C" 2>&1; else echo 'app not installed — cannot read'; fi
    echo; echo '== dev session =='
    _framework "$F" devsession 2>&1 || true
    echo; echo '== debug endpoint =='
    _framework "$F" inspect "$d" "$RDIR/vmservice" 2>&1 | tail -1 ;;
  bench)  # <device>
    _id "$1"; E=$(mktemp)
    echo '-- JVM only (maestro --version) x2 --'
    for i in 1 2; do /usr/bin/time -p maestro --version >/dev/null 2>>"$E"; grep real "$E" | tail -1; : > "$E"; done
    echo '-- hierarchy x4: run 1 cold, 2-4 warm --'
    failed=0
    for i in 1 2 3 4; do
      if /usr/bin/time -p maestro --device "$1" hierarchy >/dev/null 2>>"$E"; then
        printf '  run %s: ' "$i"; grep real "$E" | tail -1
      else
        printf '  run %s: FAILED: ' "$i"; grep -vE '^(real|user|sys) |^Command exited' "$E" | grep . | tail -1 | cut -c1-120
        failed=1
      fi
      : > "$E"
    done
    rm -f "$E"; exit $failed ;;
  docs-mirror)  # <page limit, 0 for all>: Maestro's docs, for docs-refresh.sh
    _num "$1"; set -e
    rm -rf "$RDIR/mdocs"; mkdir -p "$RDIR/mdocs/pages"; cd "$RDIR/mdocs"
    curl -sSL https://docs.maestro.dev/llms.txt -o llms.txt
    grep -oE 'https://docs\.maestro\.dev/[^)]+\.md' llms.txt | sort -u > urls.txt
    [ "$1" -gt 0 ] && head -"$1" urls.txt > u2 && mv u2 urls.txt
    while read -r u; do
      n=${u#https://docs.maestro.dev/}; n=${n//\//__}
      printf '%s\n%s\n' "$u" "$n"
    done < urls.txt | xargs -P 8 -n 2 sh -c 'curl -sSL "$0" -o "pages/$1"'
    v=$(maestro --version 2>/dev/null | tail -1)
    printf 'MAESTRO_VERSION=%s\nMIRRORED=%s\nPAGES=%s\n' "$v" "$(date +%F)" "$(ls pages | wc -l | tr -d ' ')" > VERSION
    tar czf docs.tgz pages urls.txt VERSION
    ls -1 pages | wc -l ;;
  # --- setup (bin/init.sh --detect) and the MCP server -------------------------------
  whoami)      echo "$(scutil --get LocalHostName 2>/dev/null).local  ($(sw_vers -productVersion))" ;;
  sims-booted) xcrun simctl list devices booted | sed -n "s/^ */  /p" ;;
  apps-booted) xcrun simctl listapps booted 2>/dev/null |
                 grep -o "CFBundleIdentifier = \"[^\"]*\"" | sed "s/.*= \"/  /;s/\"//" |
                 grep -v "^  com\.apple\." | sort -u ;;
  whereis)     _word "$1"; sh "$RHELP/whereis.sh" "$1" ;;
  javahome)    sh "$RHELP/javahome.sh" ;;
  java-version) _text "$1"; case "$1" in /*) ;; *) _bad "not an absolute path: $1" ;; esac
               [ -x "$1/bin/java" ] || _bad "no java in $1"; "$1/bin/java" -version 2>&1 | head -1 ;;
  findrepo)    _num "$1"; sh "$RHELP/findrepo.sh" "$1" ;;
  mcp)         exec maestro mcp ;;

  # --- reading, for a session working out what happened (mac.sh <verb>) -------
  sim-log)  # <device> <seconds> <process>: the simulator's log for that process
    _id "$1"; _num "$2"; _word "$3"
    xcrun simctl spawn "$1" log show --last "${2}s" --style compact \
      --predicate "processImagePath CONTAINS \"$3\"" 2>&1 | tail -200 ;;
  test-artefacts)  # the files of Maestro's last test run
    d=$(ls -td "$HOME"/.maestro/tests/*/ 2>/dev/null | head -1)
    [ -n "$d" ] || { echo "no Maestro test run on the Mac"; exit 1; }
    echo "$d"; (cd "$d" && find . -type f | sed 's|^\./||' | sort) ;;
  test-artefact)  # <file>: one file of the last run, as base64
    _text "$1"; case "/$1/" in */../*) _bad "a path with .. in it: $1" ;; esac
    d=$(ls -td "$HOME"/.maestro/tests/*/ 2>/dev/null | head -1)
    [ -n "$d" ] && [ -f "$d/$1" ] || _bad "no $1 in the last test run"
    base64 < "$d/$1" ;;
  docs-ask)  # <page path> <question> [<goal>]: ask the Maestro docs' agent block
    case "$1" in ""|*[!A-Za-z0-9/._-]*|*..*) _bad "not a docs page: $1" ;; esac
    _text "$2"; _text "${3:-}"
    curl -sSL -m 60 -G "https://docs.maestro.dev/${1#/}" --data-urlencode "ask=$2" \
      ${3:+--data-urlencode "goal=$3"} ;;
  jar)  # list | cat <entry> | javap <class>: read Maestro's own jars
    J=$(ls "$HOME"/.maestro/lib/maestro-*.jar 2>/dev/null)
    [ -n "$J" ] || _bad "no Maestro jars under ~/.maestro/lib"
    case "$1" in
      list) for j in $J; do unzip -Z1 "$j" | sed "s|^|$(basename "$j"): |"; done ;;
      cat)  _text "$2"; case "$2" in ""|-*|*..*) _bad "not a jar entry: $2" ;; esac
            for j in $J; do unzip -p "$j" "$2" 2>/dev/null && exit 0; done; _bad "no $2 in Maestro's jars" ;;
      javap) case "$2" in ""|*[!A-Za-z0-9.\$_]*) _bad "not a class name: $2" ;; esac
            javap -p -c -constants -cp "$(echo $J | tr ' ' ':')" "$2" ;;
      *) _bad "jar list | cat <entry> | javap <class>" ;;
    esac ;;

  get)  # <name>: a file from the scratch folder, by base name, as base64
    _word "$1"; [ -f "$RDIR/$1" ] || _bad "no $1 in the scratch folder"; base64 < "$RDIR/$1" ;;
  get-docs) base64 < "$RDIR/mdocs/docs.tgz" ;;

  "") echo "usage: verbs.sh <verb> [args]" >&2; exit 64 ;;
  *)  echo "maestro-drive dispatcher: refused: no verb named $verb" >&2
      echo "  This key runs only the toolkit's verbs. Nothing was run." >&2
      exit 64 ;;
esac
