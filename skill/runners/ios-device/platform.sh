#!/bin/sh
# Physical iPhone platform runner.
#
# A separate module from runners/ios and not a branch inside it, because almost
# nothing carries over: devicectl instead of simctl, a driver that binds the
# PHONE's loopback and needs a usbmux forwarder to be reachable at all, a tunnel
# that idles out in seconds, a build that cannot be signed over SSH, and a lock
# screen that stops XCUITest dead while reporting a connection error.
#
# physical-device.md is the 516 lines behind each of those. Read it before
# changing anything here.
#
# Runs ON THE MAC, except `claim`.
set -u

VERB=${1:-}; [ $# -gt 0 ] && shift
HERE=$(cd "$(dirname "$0")" && pwd)

case "$VERB" in

claim)
  # A simulator UDID is a canonical UUID, 8-4-4-4-12. A phone's is not — the
  # XS Max is 00008020-000A11B22C33D44E. So the two modules' claims are exact
  # complements and a device can only ever belong to one of them.
  case "${1:?claim <device-id>}" in
    ????????-????-????-????-????????????) exit 1 ;;
  esac
  exit 0
  ;;

devices)
  # devicectl lists SIMULATORS TOO, and puts them first, so the physical rows
  # are below however many simulators the Mac has — a `head` over this output
  # will show none of them. Filter on the Reality column rather than trusting
  # the order.
  #
  # --booted has no meaning for a phone: it is connected or it is not. The flag
  # is accepted and maps to "connected", so a caller written for simulators asks
  # the question it means.
  [ "${1:-}" = --booted ] && _only=connected || _only=
  xcrun devicectl list devices 2>/dev/null |
    awk -v only="$_only" '
      /physical/ {
        # "<name...> <udid> (UDID) <state...> <model...> physical"
        for (i = 1; i <= NF; i++) if ($i == "(UDID)") { u = $(i-1); ui = i; break }
        if (u == "") next
        name = ""; for (i = 1; i < ui - 1; i++) name = name (name ? " " : "") $i
        st = $(ui + 1)
        if (only != "" && st !~ only) next
        printf "%s\t%s\t%s\n", u, st, name
      }'
  ;;

boot|shutdown)
  # A phone is not booted by anything on the Mac. Exit 2 is the answer, not a
  # failure — the caller must not treat "cannot boot it" as "it is unavailable".
  echo "runners/ios-device $VERB: a phone is connected or it is not; nothing here boots one" >&2
  exit 2
  ;;

install)
  # devicectl, not simctl. And the id it PUT ON THE PHONE is compared, not
  # merely searched for: a grep of the installed list passes even when this
  # install placed a different bundle and a previous one left the wanted id
  # behind. That is the check that catches a stale .app being installed over a
  # fresh build.
  _id=${1:?install <id> <artifact> [app-id]}; _art=${2:?artifact}; _appid=${3:-}
  _out=$(xcrun devicectl device install app --device "$_id" "$_art" 2>&1) || {
    printf '%s\n' "$_out" >&2; echo "install failed: $_id" >&2; exit 1; }
  if [ -n "$_appid" ]; then
    _got=$(printf '%s\n' "$_out" | sed -n 's/.*bundleID: *\([A-Za-z0-9._-][A-Za-z0-9._-]*\).*/\1/p' | tail -1)
    if [ "$_got" != "$_appid" ]; then
      echo "install put '${_got:-nothing}' on $_id, not $_appid — the wrong build was installed" >&2
      exit 1
    fi
  fi
  echo "installed  $_id${_appid:+ ($_appid)}"
  ;;

uninstall)
  # NOT MEASURED — there is no phone on this machine. It was
  # missing outright until the contract-coverage test went in (item 94, 5.3),
  # and `bin/driver.sh clearstate` calls it: against a phone that call was
  # answering "unknown verb" rather than removing anything.
  #
  # devicectl's uninstall, and the contract's rule that an app which is not
  # there is not a failure — same as simctl's, so the exit status is discarded
  # exactly as runners/ios does it.
  xcrun devicectl device uninstall app --device "${1:?uninstall <id> <app-id>}" \
    "${2:?app-id}" >/dev/null 2>&1
  exit 0
  ;;

locked)
  # THE FIRST THING TO ASK when a driver will not attach. XCUITest cannot attach
  # to a locked springboard and it surfaces as a relay or connection failure
  # rather than as a lock — measured: unlocked, the driver starts
  # 3/3; on the PIN screen it fails every time.
  case "$(xcrun devicectl device info lockState --device "${1:?locked <id>}" 2>/dev/null |
          grep -i passcodeRequired)" in
    *[Tt]rue*)  exit 0 ;;
    *[Ff]alse*) exit 1 ;;
  esac
  exit 2
  ;;

driver-up)
  # deviceup.sh beside this file: the driver built from source and signed, or
  # failing that the PREBUILT driver-iphoneos products, re-signed by hand. Plus
  # the two device-only extras — a usbmux forwarder, because the
  # driver's HTTP server binds the phone's loopback and not the Mac's, and a
  # devicectl tunnel wake immediately before, because the tunnel idles out in
  # seconds.
  sh "$HERE/deviceup.sh" "${1:?driver-up <id> <port>}" "${2:?port}" "${3:-${RDIR:-/tmp/maestro-mac}}"
  ;;

driver-down)
  _id=${1:?driver-down <id>}
  pkill -f "xcodebuild test-without-building.*$_id" 2>/dev/null
  pkill -f "iproxy.py $_id" 2>/dev/null
  exit 0
  ;;

driver-scan)
  # The FORWARDER is the scan, and that is the whole difference from the
  # simulator. A simulator's runner listens on the Mac, so lsof finds its port;
  # a phone's listens on the phone, and the only Mac-side process that knows the
  # pairing is iproxy.py, whose command line carries both halves:
  #
  #   python3 .../iproxy.py 00008020-000A11B22C33D44E 22090
  #
  # Reading that is a live scan in the same sense as the simulator's. It
  # replaces the local registry bin/device.sh used to keep, which was a file we
  # wrote rather than a fact about the machine — and which therefore listed
  # devices whose forwarder had died.
  for _p in $(pgrep -f "iproxy\.py " 2>/dev/null); do
    set -- $(ps -o command= -p "$_p" 2>/dev/null | sed -n 's|.*iproxy\.py  *\([^ ]*\)  *\([0-9][0-9]*\).*|\1 \2|p')
    [ -n "${1:-}" ] && [ -n "${2:-}" ] && echo "$1 $2 $_p"
  done
  exit 0
  ;;

driver-idle)
  # Seconds since the forwarder on <port> last carried a connection: the time
  # on the stamp deviceup.sh asks iproxy.py to set (MD_IPROXY_STAMP). The label
  # guard reads it (BACKLOG item 112): a forwarder outlives the session that
  # started it, so a driver that is up is not proof that anyone is using it.
  #
  # A forwarder started before the stamp existed has no record of use, so it
  # counts from its own start (ps etime). Not from its log: the log gains a line
  # whenever the phone reconnects, and on 4 Dec 2026 that made cyan's forwarder,
  # unused for 20 hours, read 78 s idle (item 197). Exit 1 when there is no
  # stamp and no such forwarder running.
  _id=${1:?driver-idle <id> <port>}; _port=${2:?driver-idle <id> <port>}; _rd=${RDIR:-/tmp/maestro-mac}
  if [ -e "$_rd/iproxy-$_port.used" ]; then
    _m=$(stat -f %m "$_rd/iproxy-$_port.used" 2>/dev/null) || _m=$(stat -c %Y "$_rd/iproxy-$_port.used")
    echo $(( $(date +%s) - _m )); exit 0
  fi
  _p=$(pgrep -f "iproxy\.py $_id $_port" 2>/dev/null | head -1)
  [ -n "$_p" ] || exit 1
  _e=$(ps -o etime= -p "$_p" 2>/dev/null | tr -d ' ')
  [ -n "$_e" ] || exit 1
  # [[dd-]hh:]mm:ss
  _d=0; case "$_e" in *-*) _d=${_e%%-*}; _e=${_e#*-} ;; esac
  echo "$_e" | awk -F: -v d="$_d" '{ s=0; for (i=1;i<=NF;i++) s=s*60+$i; print d*86400+s }'
  exit 0
  ;;

installed-info)
  # A phone gives version and build and NOTHING ELSE — devicectl's app record
  # carries bundleIdentifier, version, bundleVersion and a containerAccessible
  # flag, and no timestamp of any kind. Measured.
  #
  # So `epoch` and `container` are simply absent here, and appcheck falls back
  # to comparing the installed version+build against what the checkout would
  # produce. That is a different claim from the timestamp one and a weaker one,
  # and appcheck says which it made.
  _id=${1:?installed-info <id> <app-id>}; _appid=${2:?app-id}
  xcrun devicectl device info apps --device "$_id" --json-output /dev/stdout 2>/dev/null |
    APPID="$_appid" python3 -c '
import json, os, sys
want = os.environ["APPID"]
try:
    apps = json.load(sys.stdin)["result"]["apps"]
except Exception:
    sys.exit(1)
for a in apps:
    if a.get("bundleIdentifier") == want:
        if a.get("version"):       print("version=%s" % a["version"])
        if a.get("bundleVersion"): print("build=%s" % a["bundleVersion"])
        sys.exit(0)
sys.exit(1)
'
  ;;

container|data-container|prefs-read|prefs-flush|orientations|last-used)
  # UNANSWERED, and the same hole runners/android has. All of these assume a
  # readable app container, and a phone does not give you one: the app's bundle
  # and its data live inside the sandbox, and nothing short of a development
  # container download reaches them.
  #
  # The consequence is worth stating plainly rather than leaving as a missing
  # verb: remote/appcheck.sh cannot run on a device, so "is the app on this
  # phone the code under test" — the check that caught a build from another
  # branch twice — has no device form. That question wants one answer covering
  # every platform with no readable container, not one per platform.
  echo "runners/ios-device $VERB: a phone has no readable app container, so this" >&2
  echo "  has no answer yet. appcheck therefore cannot run against a device." >&2
  exit 2
  ;;

screenshot)
  # Two differences from simctl, both measured and both of which
  # exit 64 and write nothing — which reads as the device refusing rather than
  # as the command being wrong:
  #   the subcommand is `capture screenshot`, not `screenshot`
  #   the path is --destination, not a positional, and must end .png
  xcrun devicectl device capture screenshot \
    --device "${1:?screenshot <id> <path>}" --destination "${2:?path}" >/dev/null 2>&1
  ;;

launch)
  # A debug Flutter build on iOS 17 or later runs only under a debugger: started
  # by devicectl or by the driver's /launchApp it shows "debug mode Flutter apps
  # can only be launched from Flutter tooling" (BACKLOG item 196). Such a build
  # is launched by debuglaunch.sh beside this file, under Xcode's lldb, kept
  # attached. Exit 2 means any other build: the caller launches it through the
  # driver as before.
  #
  # Which builds are debug: the first launch of an install asks the phone. A
  # devicectl launch with --console prints the engine's refusal within 2 s on a
  # debug build (measured 3 Dec 2026, iPhone 11, iOS 26.5.2) and nothing on any
  # other. The answer is kept per install, keyed on the bundle's path on the
  # phone with its version and build, so later launches ask nothing.
  _id=${1:?launch <id> <app-id> [wait]}; _appid=${2:?app-id}
  # [wait]: seconds debuglaunch.sh waits for the engine to load after continuing
  # (BACKLOG item 199). Its own default stands when none is given.
  _wait=${3:-}
  if [ -n "$_wait" ]; then
    case "$_wait" in *[!0-9]*) _bad_wait=1 ;; *) [ "$_wait" -ge 1 ] && [ "$_wait" -le 900 ] || _bad_wait=1 ;; esac
    [ -z "${_bad_wait:-}" ] || { echo "runners/ios-device launch: the launch wait must be 1 to 900 seconds, not '$_wait'" >&2; exit 1; }
  fi
  _rd=${RDIR:-/tmp/maestro-mac}; _d=$_rd/dbg-$_id; mkdir -p "$_d" || exit 1
  _key=$(xcrun devicectl device info apps --device "$_id" --json-output /dev/stdout 2>/dev/null |
    APPID="$_appid" python3 -c '
import json, os, sys
try:
    apps = json.load(sys.stdin)["result"]["apps"]
except Exception:
    sys.exit(1)
for a in apps:
    if a.get("bundleIdentifier") == os.environ["APPID"]:
        print("%s %s %s" % (a.get("url", ""), a.get("version", ""), a.get("bundleVersion", "")))
        sys.exit(0)
sys.exit(1)
') || { echo "runners/ios-device launch: $_appid is not installed on $_id" >&2; exit 1; }
  _mode=$(awk -v k="$_key" 'substr($0, 1, length(k) + 1) == k " " { print $NF }' "$_d/mode.$_appid" 2>/dev/null)
  if [ -z "$_mode" ]; then
    # devicectl waits on the app's console until the app ends; a debug build
    # ends at once, any other runs on, so the wait is cut at DBG_PROBE_TMO.
    _out=$(perl -e 'alarm shift; exec @ARGV' "${DBG_PROBE_TMO:-8}" \
      xcrun devicectl device process launch --device "$_id" --terminate-existing --console "$_appid" 2>&1)
    case "$_out" in
      *"FlutterEngine instance in debug mode without Flutter tooling"*) _mode=debug ;;
      *) _mode=plain ;;
    esac
    echo "$_key $_mode" > "$_d/mode.$_appid"
  fi
  [ "$_mode" = debug ] || exit 2
  [ -n "$_wait" ] && export DBG_TMO="$_wait"
  exec sh "$HERE/debuglaunch.sh" "$_id" "$_appid" "$_rd"
  ;;

kill)
  # Ends a debuglaunch.sh session: the app through lldb, then lldb. Exit 2 when
  # this app has none, and the caller stops it through the driver.
  exec sh "$HERE/debuglaunch.sh" --stop "${1:?kill <id> <app-id>}" "${2:?app-id}" "${RDIR:-/tmp/maestro-mac}"
  ;;

capture-cmd)
  # UNANSWERED. Maestro's capture binary takes a platform word — `ios` for a
  # simulator — and whether it drives a physical device at all is not something
  # this package has established. A wrong command here is a wall tile that never
  # shows a frame, so it says nothing rather than guessing.
  echo "runners/ios-device capture-cmd: not established for a physical device" >&2
  exit 2
  ;;

# --- raw-tools ---------------------------------------------------------------
# The commands this module's own work runs underneath the toolkit, one per line:
# its build tool, device tools and package managers. Runs anywhere and reads
# nothing. hooks/journey-lock.py refuses a Bash call naming any of them while a
# failed journey has the session locked, so a session cannot build or launch
# round the lock with this module's tools (BACKLOG item 189).
raw-tools)
  printf '%s\n' xcrun devicectl xcodebuild lldb idevicesyslog ideviceinstaller idevice_id iproxy ios-deploy pod
  exit 0
  ;;

*)
  echo "runners/ios-device: unknown verb '${VERB:-(none)}'" >&2
  exit 2
  ;;
esac
