#!/bin/sh
# Launch a debug Flutter build on an iOS 17+ phone under Xcode's lldb, and keep
# lldb attached for as long as the app runs (BACKLOG item 196).
#
#   debuglaunch.sh <udid> <bundle-id> [rdir]     launch; exit 0 once it is running
#   debuglaunch.sh --stop <udid> [bundle-id] [rdir]
#                                               end the session: the app, then lldb.
#                                               Exit 2 when there is none (for that app)
#
# Why: on iOS 26 a debug build started without a debugger refuses to run ("Cannot
# create a FlutterEngine instance in debug mode without Flutter tooling or
# Xcode"). A devicectl launch and the XCUITest driver's /launchApp both meet
# that. Xcode's debugger satisfies it, driven the way flutter_tools' lldb.dart
# drives it (physical-device.md section 7):
#
#   1. devicectl launch --start-stopped; the pid is in its JSON
#   2. lldb, its stdin a fifo held open, so it stays attached: the JIT needs it
#   3. the NOTIFY_DEBUGGER_ABOUT_RX_PAGES breakpoint and its script, which writes
#      into each page the engine reports
#   4. attach, and wait for "Process <pid> stopped": a `process continue` sent
#      before that fails with "error: Process must be launched."
#   5. continue, and wait for "location added to breakpoint": the engine has
#      loaded and the app is running
#
# Any `error:` line from lldb, or the process exiting, before the app runs
# ends the launch: lldb and the app are stopped and the line is printed.
#
# State is in <rdir>/dbg-<udid>/: in (the fifo), lldb.log, launch.json, and
# lldb.pid, holder.pid, app.pid, app.id while a session is up.
set -u

_secs=${DBG_TMO:-60}
# Polls are a quarter second apart.
_ticks=$((_secs * 4))

_pid_alive() { [ -r "$1" ] && kill -0 "$(cat "$1")" 2>/dev/null; }

_stop() {  # _stop <dir> [bundle-id]: exit status 2 when nothing of ours is up
  _d=$1; _want=${2:-}
  _pid_alive "$_d/lldb.pid" || { rm -f "$_d/lldb.pid" "$_d/holder.pid" "$_d/app.pid" "$_d/app.id"; return 2; }
  [ -n "$_want" ] && [ "$(cat "$_d/app.id" 2>/dev/null)" != "$_want" ] && return 2
  # SIGKILL through devicectl. Not through lldb: under SetAsync(False) lldb sits
  # in `process continue` for the app's whole life and reads nothing more, and
  # a SIGTERM is the debugger's to catch. Once the app is gone lldb logs
  # "Process <pid> exited"; then lldb and the fifo's holder go (seen live, 3 Dec
  # 2026, iPhone 11 on iOS 26.5.2).
  if [ -r "$_d/app.pid" ] && [ -n "${_udid:-}" ]; then
    xcrun devicectl device process terminate --device "$_udid" --pid "$(cat "$_d/app.pid")" --kill >/dev/null 2>&1
    # lldb writes its log in blocks, so its "exited" line may not be there yet:
    # the wait is short and its end is not a failure.
    _i=0
    while [ $_i -lt 8 ] && ! grep -qE 'Process [0-9]+ exited' "$_d/lldb.log" 2>/dev/null; do
      sleep 0.25; _i=$((_i + 1))
    done
  fi
  _lp=$(cat "$_d/lldb.pid")
  kill "$_lp" "$(cat "$_d/holder.pid" 2>/dev/null)" 2>/dev/null
  # lldb takes a moment over a SIGTERM; one still there after 2 s gets SIGKILL,
  # so the next launch never meets it.
  _i=0
  while [ $_i -lt 8 ] && kill -0 "$_lp" 2>/dev/null; do sleep 0.25; _i=$((_i + 1)); done
  kill -9 "$_lp" 2>/dev/null
  rm -f "$_d/lldb.pid" "$_d/holder.pid" "$_d/app.pid" "$_d/app.id"
  return 0
}

if [ "${1:-}" = --stop ]; then
  _udid=${2:?--stop <udid> [bundle-id] [rdir]}
  _stop "${4:-${RDIR:-/tmp/maestro-mac}}/dbg-$_udid" "${3:-}"
  exit $?
fi

_udid=${1:?usage: debuglaunch.sh <udid> <bundle-id> [rdir]}
_bid=${2:?bundle-id}
D=${3:-${RDIR:-/tmp/maestro-mac}}/dbg-$_udid
L=$D/lldb.log
mkdir -p "$D" || exit 1

# One session per phone: a previous one is ended first, whichever app it held.
_stop "$D" >/dev/null 2>&1

_fail() {  # _fail <message>: stop what was started, name the failure, exit 1
  echo "debuglaunch: $1" >&2
  [ -s "$L" ] && { echo "  lldb's last lines ($L):" >&2; tail -5 "$L" | sed 's/^/    /' >&2; }
  _stop "$D" >/dev/null 2>&1
  exit 1
}

xcrun devicectl device process launch --device "$_udid" --terminate-existing --start-stopped \
  --json-output "$D/launch.json" "$_bid" > "$D/launch.out" 2>&1 ||
  { cat "$D/launch.out" >&2; echo "debuglaunch: devicectl could not start $_bid stopped on $_udid" >&2; exit 1; }
P=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["result"]["process"]["processIdentifier"])' \
    "$D/launch.json" 2>/dev/null) ||
  { echo "debuglaunch: devicectl's launch output has no process id ($D/launch.json)" >&2; exit 1; }

rm -f "$D/in"; mkfifo "$D/in" || exit 1
: > "$L"
# The holder keeps the fifo open for writing, so lldb never reads end-of-file
# between our commands and never quits on its own.
nohup sh -c "exec sleep 86400 > '$D/in'" >/dev/null 2>&1 &
echo $! > "$D/holder.pid"
nohup xcrun lldb < "$D/in" > "$L" 2>&1 &
echo $! > "$D/lldb.pid"
echo "$P" > "$D/app.pid"; echo "$_bid" > "$D/app.id"

_send() { printf '%s\n' "$1" > "$D/in"; }
_mark() { wc -l < "$L" | tr -d ' '; }
_wait() {  # _wait <mark> <ere> <what>: lines after <mark> only
  _i=0
  while [ $_i -lt $_ticks ]; do
    _new=$(tail -n +"$(($1 + 1))" "$L" 2>/dev/null)
    printf '%s\n' "$_new" | grep -qE "$2" && return 0
    _err=$(printf '%s\n' "$_new" | grep -E '^error:|Process '"$P"' exited' | head -1)
    [ -n "$_err" ] && _fail "lldb reported, waiting for $3: $_err"
    _pid_alive "$D/lldb.pid" || _fail "lldb ended while waiting for $3"
    sleep 0.25; _i=$((_i + 1))
  done
  _fail "no $3 from lldb in ${_secs} s"
}

m=$(_mark)
_send "device select $_udid"
_send "breakpoint set --func-regex '^NOTIFY_DEBUGGER_ABOUT_RX_PAGES\$'"
_wait "$m" 'Breakpoint [0-9]+:' 'the breakpoint'
BP=$(tail -n +"$((m + 1))" "$L" | grep -oE 'Breakpoint [0-9]+:' | head -1 | grep -oE '[0-9]+')

# lldb.dart's script, as it sends it: the engine calls this function with the
# pages it has just made executable, and the debugger touching them is what
# lets the JIT's code run. Returning False lets the app carry on.
cat > "$D/in" <<PY
breakpoint command add --script-type python $BP
"""Intercept NOTIFY_DEBUGGER_ABOUT_RX_PAGES and touch the pages."""
base = frame.register["x0"].GetValueAsAddress()
page_len = frame.register["x1"].GetValueAsUnsigned()
data = bytearray(page_len)
data[0:8] = b'IHELPED!'
error = lldb.SBError()
frame.GetThread().GetProcess().WriteMemory(base, data, error)
if not error.Success():
    print(f'Failed to write into {base}[+{page_len}]', error)
    return
return False
DONE
script lldb.debugger.SetAsync(False)
PY

m=$(_mark)
_send "device process attach --pid $P"
_wait "$m" "Process $P stopped" "the stop after attaching to $P"

m=$(_mark)
_send "process continue"
# What lldb prints once the app runs is the breakpoint finding its location in
# the engine. "Process <pid> resuming" comes later or not at all: with
# SetAsync(False) lldb holds it back (seen live, 3 Dec 2026).
_wait "$m" 'location added to breakpoint|Process '"$P"' resuming' "the breakpoint's location after continuing"

echo "launched   $_bid under lldb on $_udid (pid $P); log $L"
exit 0
