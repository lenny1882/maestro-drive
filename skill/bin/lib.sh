#!/bin/bash
# Shared SSH plumbing. Source this, do not run it.

# The version of what this file offers to a script that sources it from outside
# this package — flutter-hot-reload-mac 2.0 does (item 93) — on the same rule as
# rrc's RRC_LIB_VERSION. Adding a function leaves it. Changing what one takes,
# prints or does, or removing or renaming one, increments it. The dependent
# refuses any value but the one it was written against, so a change that is not
# counted here breaks it at the call, not at the check (item 171).
#
# test/run-tests.sh holds the function list for each version and fails when one
# is missing and this has not moved.
MAESTRO_DRIVE_LIB_VERSION=1
# shellcheck disable=SC1090
# config.sh returns non-zero when the project is not configured. Without the
# guard the caller carries on with an empty MAC_HOST and fails obscurely inside
# ssh instead of on the message that says what to do.
. "$(dirname "${BASH_SOURCE[0]}")/config.sh" || exit 1

mkdir -p "$LDIR"

# The sandbox's egress proxy, and whether a curl from here goes through it
# (item 94, 4.2).
#
# Across ssh it must: the sandbox has no direct route off this machine, so every
# read of the Mac's published relay is `curl -x "$grpc_proxy"`. Locally it must
# not — the target is this machine's own loopback, and a loopback address handed
# to the proxy comes back refused, which reads as the service being down.
#
# Emptied here rather than branched at each call site, because the call sites
# are not all in this package: bin/publish.sh and bin/net.sh curl directly, and
# the framework module chooses by `[ -n "$grpc_proxy" ]` in a process this one
# spawns. One exported empty value answers all three, and `curl -x ""` is curl's
# own spelling of "no proxy".
#
# Defaulted in BOTH transports because every caller runs under `set -u`, where a
# bare "$grpc_proxy" outside the sandbox is an unbound-variable crash rather
# than a direct request.
: "${grpc_proxy:=}"
# Emptied only where a port on the device host is reachable from here without
# it. Under the bridge the device is on this machine and the proxy is still the
# only route to its ports, so it stays exactly as the ssh transport needs it.
if _ports_here; then grpc_proxy=; fi
export grpc_proxy

# Where the runner modules are, on each side (BACKLOG item 87). Plain paths
# rather than a call to bin/runner.sh: runner.sh sources THIS file, and every
# _dev would otherwise pay for a subprocess to learn something config.sh already
# knows. runner.sh validates them and lists the alternatives; these do not.
PLATFORM_SH="$RMODS/${PLATFORM:-ios}/platform.sh"
FRAMEWORK_SH="$RMODS/${RUNNER:-flutter}/framework.sh"
PLATFORM_SH_LOCAL="$(cd "$(dirname "${BASH_SOURCE[0]}")/../runners" && pwd)/${PLATFORM:-ios}/platform.sh"
FRAMEWORK_SH_LOCAL="$(cd "$(dirname "${BASH_SOURCE[0]}")/../runners" && pwd)/${RUNNER:-flutter}/framework.sh"

# No ControlMaster: it fails inside the sandbox with "muxclient socket():
# Operation not permitted", and each Bash call is its own namespace so the
# socket could not outlive the call anyway (reference/connection.md). SSH connect measures
# 0.30-0.44s, which is not where the time goes.
#
# ~/.ssh/known_hosts persists in the sandbox, so no UserKnownHostsFile
# override is needed.
SSH_OPTS=(
  -o StrictHostKeyChecking=accept-new
  -o BatchMode=yes
  -o ConnectTimeout=15
  -o ServerAliveInterval=30
)

# Where the JDK is, and how that is known.
#
# Never an installer's layout. This package ran for weeks with
# $HOME/.sdkman/candidates/java/current written into it, which is true of one
# Mac and makes SDKMAN a requirement of a package that has no business having
# one. Every version manager — sdkman, jenv, mise, asdf, jabba — works by a line
# in the login shell's init, so remote/javahome.sh asks the machine's own shell
# once, at setup, and bin/init.sh records the answer as $RJAVA in the conf.
#
# $RJAVA is the R family: the machine with the device, the same one $RDIR,
# $RHELP and $RMODS are on. Override a recorded value with RJAVA=<path> in the
# environment, not with JAVA_HOME — across ssh, JAVA_HOME here is this machine's
# and means nothing on the Mac.
#
# With no $RJAVA — a conf written before this, or one never detected — the
# fallback below runs on the far side, per command. It asks macOS's registry and
# then the shell's own java, and it must NOT do what javahome.sh's first rung
# does: an interactive shell with no tty can hang, and $TMO would make that a
# three-minute stall on the function every call site goes through.
_JAVA_ENV_FALLBACK='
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
if [ -n "${JAVA_HOME:-}" ] && [ -x "$JAVA_HOME/bin/java" ]; then
  export JAVA_HOME
  PATH=$JAVA_HOME/bin:$PATH
  export PATH
else
  echo "maestro-drive: no JDK on this machine, and the conf does not say where one is." >&2
  echo "  Record it once:  bin/init.sh --detect   (writes RJAVA to .maestro-drive.conf)" >&2
fi
'

# The JAVA_HOME lines for a script that will run on the machine with the device.
#
# A recorded $RJAVA is checked on that machine before it is used. A JDK that has
# been upgraded, removed or swapped for a version manager leaves the conf naming
# a directory that is no longer there, and an unguarded export would then be
# WORSE than having recorded nothing: Maestro's CLI is a Gradle start script, so
# a JAVA_HOME that is set and wrong aborts it, while a JAVA_HOME that is absent
# lets the fallback find whatever is there now.
_java_env() {
  if [ -n "${RJAVA:-}" ]; then
    printf "if [ -x '%s/bin/java' ]; then\n" "$RJAVA"
    printf "  export JAVA_HOME='%s'\n  PATH=\$JAVA_HOME/bin:\$PATH\n  export PATH\nelse\n" "$RJAVA"
    printf "  echo 'maestro-drive: the conf records RJAVA=%s and there is no JDK there.' >&2\n" "$RJAVA"
    printf "  echo '  Looking for another one. Re-record it:  bin/init.sh --detect' >&2\n"
    printf '%s\nfi\n' "$_JAVA_ENV_FALLBACK"
  else
    printf '%s\n' "$_JAVA_ENV_FALLBACK"
  fi
}

# Maestro's own directory, when the conf records one. Appended rather than
# replacing $HOME/.maestro/bin, so a machine with the default install and a
# conf written before this setting existed both keep working.
_MAESTRO_PATH=${RMAESTRO:+:$RMAESTRO}

# Environment every remote command needs. A non-interactive SSH shell has
# neither Java nor Maestro on PATH, and Maestro will not start without both.
REMOTE_ENV='
export PATH=/usr/bin:/bin:/usr/sbin:/sbin:$HOME/.maestro/bin'"$_MAESTRO_PATH"'
'"$(_java_env)"

# The same job locally, and it is NOT the same script (item 94, 2.1).
#
# REMOTE_ENV REPLACES PATH, which is right for a machine reached by ssh: the
# non-interactive shell's PATH is whatever sshd hands it and the Mac's layout is
# known. Run that here and it would drop every directory the caller's PATH
# carries — on this machine the Android SDK lives under /mnt/sda, so adb would
# vanish and every android verb would fail as "command not found" while looking
# like a broken module.
#
# So: add, never replace. The JDK comes from the same place it does across ssh —
# $RJAVA if the conf records one, and the fallback if not, which locally keeps an
# existing JAVA_HOME when it points at a real JDK.
LOCAL_ENV='
export PATH=$PATH:$HOME/.maestro/bin'"$_MAESTRO_PATH"'
'"$(_java_env)"

# Which alias to talk to, when MAC_HOST names more than one.
#
# The Mac moves between networks and each network has its own alias. On a
# network whose alias is not the one configured, every command fails with
# "Connection timed out during banner exchange" — which reads as the machine
# being asleep, not as the wrong route.
#
# Selection has to be a real SSH attempt. A TCP probe would be cheaper, but from
# inside the sandbox /dev/tcp fails against BOTH addresses, including the live
# one, so it cannot tell them apart. A stale alias costs ConnectTimeout, which
# is why the answer is cached: $LDIR/mac-host, same idea as drivers.map.
#
# The cache goes stale the moment the Mac moves, and a stale cache looks like a
# dead machine — the lesson drivers.map already taught. So a failure re-picks
# once rather than giving up.
# The Mac's one-minute load average, or empty if it cannot be read.
#
# Worth knowing before anything expensive, because a booting simulator makes the
# machine look broken for about a minute. Measured: with seven
# simulators already booted and the wall up, load sat at 6 and the machine was
# fine; booting ONE more took it to 122 within 36 seconds, and it began falling
# again as soon as that boot settled. The process count barely moved with it —
# ~170 of about 1,640 — so load here is a boot storm, not a crowded machine.
_mac_load() {
  _ssh "sysctl -n vm.loadavg" 2>/dev/null | tr -d '{}' | awk '{print $1}'
}

HOST_CACHE="$LDIR/mac-host"

# Captured here, at source time. Doing it lazily inside the function does not
# work: every caller reads it through $( ), which is a subshell, so the capture
# is thrown away and the list re-reads the already-narrowed MAC_HOST.
_MAC_HOST_LIST="$MAC_HOST"

_host_candidates() { printf '%s\n' $_MAC_HOST_LIST; }

# ConnectTimeout goes BEFORE SSH_OPTS: ssh takes the FIRST value it sees for a
# keyword, so appending it after SSH_OPTS' ConnectTimeout=15 silently does
# nothing — measured, the probe still cost 15s. `timeout` bounds the rest,
# because the failure here is a banner-exchange stall, which ConnectTimeout
# does not cover.
# PROBE_FAST / PROBE_SLOW exist so the tests can run the two passes in seconds
# rather than half a minute. Nothing else should set them.
: "${PROBE_FAST:=8}" ; : "${PROBE_SLOW:=15}"

_probe_host() {  # _probe_host <alias> [connect-seconds]
  local t=${2:-$PROBE_FAST}
  timeout $((t + 2)) ssh -o ConnectTimeout="$t" "${SSH_OPTS[@]}" "$1" 'exit 0' >/dev/null 2>&1
}

_pick_host() {  # sets MAC_HOST to a single alias
  local n cached c
  # Local transport has no host to pick. The candidate count would answer 0 and
  # fall out below anyway; this says so at the top rather than leaving a reader
  # to work out that an empty MAC_HOST reaches the same place by accident.
  _fs_shared && return 0
  n=$(_host_candidates | grep -c .)
  [ "$n" -le 1 ] && return 0          # nothing to choose; behave as before

  if [ -z "${_HOST_PICKED:-}" ] && [ -r "$HOST_CACHE" ]; then
    cached=$(cat "$HOST_CACHE" 2>/dev/null)
    if _host_candidates | grep -qx -- "$cached"; then
      MAC_HOST=$cached; _HOST_PICKED=1; return 0
    fi
  fi
  [ -n "${_HOST_PICKED:-}" ] && return 0

  for c in $(_host_candidates); do
    if _probe_host "$c"; then
      MAC_HOST=$c; _HOST_PICKED=1
      printf '%s' "$c" > "$HOST_CACHE" 2>/dev/null
      return 0
    fi
  done

  # Nothing answered in 8s. A host that is up answers in well under a second on
  # a LAN, but "your Mac is unreachable" when it is merely slow is the same
  # class of wrong answer this whole thing exists to stop, so try once more
  # with the full timeout before saying it.
  echo "no alias answered within ${PROBE_FAST}s — retrying with the full timeout" >&2
  for c in $(_host_candidates); do
    if _probe_host "$c" "$PROBE_SLOW"; then
      MAC_HOST=$c; _HOST_PICKED=1
      printf '%s' "$c" > "$HOST_CACHE" 2>/dev/null
      return 0
    fi
  done

  echo "none of these answered: $(_host_candidates | tr '\n' ' ')" >&2
  echo "other aliases in ~/.ssh/config: $(_ssh_aliases)" >&2
  return 1
}

_ssh_aliases() {
  awk 'tolower($1)=="host" && $2 !~ /[*?]/ {for(i=2;i<=NF;i++) printf "%s ", $i}' \
    ~/.ssh/config 2>/dev/null
}

# _ssh <remote shell script>   — stdin is passed through to the remote command.
#
# Output streams, it is not captured: shot.sh pipes a base64 image through here
# and journeys read line by line, so buffering would change how every caller
# behaves.
# What every transport sends, assembled once (item 96, 1.2).
#
# Three parts, always: the environment the far side needs, a cd into the
# checkout, and the caller's script verbatim. Only the environment differs, and
# only because REMOTE_ENV replaces PATH where LOCAL_ENV adds to it. Written out
# once so a third transport cannot drift from the first two — the test asserts
# all three produce byte-identical text.
_payload() {  # _payload <script>
  local env
  if [ "${TRANSPORT:-ssh}" = ssh ]; then env=$REMOTE_ENV; else env=$LOCAL_ENV; fi
  printf '%s\ncd %s 2>/dev/null || true\n%s' "$env" "'$REPO'" "$1"
}

# A request id, unique per call so concurrent requests cannot collide.
_bridge_id() { printf '%s-%s-%s' "$$" "${RANDOM:-0}" "$(date +%s%N 2>/dev/null || date +%s)"; }

# The client half of the bridge. remote/bridge.sh is the other half, and its
# header has the protocol (item 96).
#
# The helper not running is like a host not answering, so it says so and returns
# without running anything. It does NOT retry: a timeout here is the command's
# own, the same reasoning that keeps the local branch retry-free — half of what
# goes through this function taps a screen.
_bridge_send() {  # _bridge_send <assembled script>
  local d=${BRIDGE_DIR:-} id rcv i
  [ -n "$d" ] || {
    echo "maestro-drive: TRANSPORT=bridge needs BRIDGE_DIR in the conf." >&2
    echo "  It is the directory the helper serves — start one and set it." >&2
    return 1; }
  [ -p "$d/control" ] || {
    echo "maestro-drive: no bridge helper is serving $d." >&2
    echo "  Nothing was run. Start it, then retry." >&2
    return 1; }

  id=$(_bridge_id)
  printf '%s' "$1" > "$d/$id.cmd" || return 1
  printf '%s\n' "$TMO" > "$d/$id.tmo"
  rm -f "$d/$id.in" "$d/$id.out" "$d/$id.err" "$d/$id.rc"
  mkfifo "$d/$id.in" "$d/$id.out" "$d/$id.err" || return 1

  # stdin is forwarded as ssh forwards it: a channel, not a file read up front.
  # It IS drained when the call is made, though, which ssh is laxer about — so a
  # caller that reads its own stdin must do so before it makes an unrelated call
  # (bin/flow.sh, which resolved the device first and lost its flow).
  # Draining it first would stall every call whose caller leaves stdin open and
  # sends nothing — which is most of them, and which hung the suite when this
  # was a `cat` into a file.
  # fd 9 is this call's stdin, named explicitly because a background command in
  # a non-interactive shell gets /dev/null for stdin unless it is told otherwise
  # — which silently delivered an empty stdin to the far side.
  local inpid
  exec 9<&0
  if [ -t 0 ]; then : > "$d/$id.in" & else cat <&9 > "$d/$id.in" & fi
  inpid=$!
  exec 9<&-

  # Both channels need a reader before the far side can open them for writing,
  # and stderr must stay separate from stdout — half the callers parse stdout.
  cat "$d/$id.err" >&2 &
  local errpid=$!
  printf '%s\n' "$id" > "$d/control"
  cat "$d/$id.out"
  wait "$errpid" 2>/dev/null

  # The status file is written last, just after the channels close.
  for i in $(seq 1 250); do
    [ -f "$d/$id.rc" ] && break
    sleep 0.02
  done
  rcv=$(cat "$d/$id.rc" 2>/dev/null)
  kill "$inpid" 2>/dev/null; wait "$inpid" 2>/dev/null
  rm -f "$d/$id.cmd" "$d/$id.in" "$d/$id.tmo" "$d/$id.out" "$d/$id.err" "$d/$id.rc"
  case "$rcv" in
    ''|*[!0-9]*)
      echo "maestro-drive: the bridge helper returned no exit status." >&2
      return 1 ;;
  esac
  return "$rcv"
}

_ssh() {
  # Local transport runs the very same script, through sh -c, on this machine.
  # The 84 call sites do not change: they already hand over a shell script and
  # read its output, and whether that script crosses a network is this
  # function's business and none of theirs (item 94, 2.1).
  #
  # Still bounded by $TMO — a local command can hang as readily as a remote one,
  # and a caller that set a timeout meant it. No retry, though: the 255/124
  # re-pick below exists because ssh failed to reach a host, and locally there
  # is no host to re-pick. A local 124 is the command itself running long, and
  # half of what goes through here taps a screen.
  if [ "${TRANSPORT:-ssh}" = local ]; then
    timeout "$TMO" sh -c "$(_payload "$1")"
    return $?
  fi

  # The bridge is local for the script's destination and remote for everything
  # about reaching it: the device is on this machine, on the other side of the
  # sandbox (item 96).
  if [ "${TRANSPORT:-ssh}" = bridge ]; then
    _bridge_send "$(_payload "$1")"
    return $?
  fi

  _pick_host || return 1
  local rc
  timeout "$TMO" ssh "${SSH_OPTS[@]}" "$MAC_HOST" "$(_payload "$1")"
  rc=$?
  # 255 is ssh's own "could not connect", 124 is the timeout — in both the
  # remote command never ran, so re-running is safe. Any other non-zero is the
  # remote command's own status and must NOT be retried: half of what goes
  # through here taps a screen, and doing that twice is worse than failing.
  if { [ "$rc" = 255 ] || [ "$rc" = 124 ]; } \
     && [ -n "${_HOST_PICKED:-}" ] && [ "$(_host_candidates | grep -c .)" -gt 1 ]; then
    rm -f "$HOST_CACHE"; unset _HOST_PICKED
    echo "maestro-drive: $MAC_HOST stopped answering — re-picking" >&2
    _pick_host || return 1
    timeout "$TMO" ssh "${SSH_OPTS[@]}" "$MAC_HOST" "$(_payload "$1")"
    rc=$?
  fi
  return "$rc"
}

# Where the device is, for a message to name (item 94, 3.5).
#
# Thirteen messages across nine files said "on $MAC_HOST". In local transport
# there is no alias, so every one of them read "on " followed by nothing —
# `no booted device on  (platform: android)`, which names the platform
# correctly and then trails off where the answer should be.
#
# A function rather than a variable set once, because _pick_host narrows
# MAC_HOST from a list to the alias that answered, and a message printed after
# that should name the one alias rather than all of them.
_where() {
  if _fs_shared; then printf 'this machine'
  else printf '%s' "$MAC_HOST"
  fi
}

# The host a URL built HERE must name to reach a service on the machine with the
# device (item 94, 4.1).
#
# Across ssh that is the Mac, by the name the sandbox can resolve. Locally the
# service is on this machine's loopback, and MAC_FQDN is neither set nor read —
# a local conf does not have one, so every URL built from it came out as
# http://:9101, which curl reports as "URL rejected" rather than as a missing
# setting.
_urlhost() {
  if _ports_here; then printf '127.0.0.1'
  elif [ "${TRANSPORT:-ssh}" = bridge ]; then printf '%s' "$BRIDGE_HOST"
  else printf '%s' "$MAC_FQDN"
  fi
}

# The base URL of the driver API for the device being driven.
#
# Across ssh the driver binds the Mac's own loopback and remote/relay.py
# republishes it on $DPORT, so this names the relay. Locally that loopback IS
# this machine's: there is no relay, $DPORT names nothing that will ever listen,
# and the port to read is the driver's own. Call this rather than building the
# URL, because the port differs between the two and the host is only half of it.
_driver_base() {
  if _ports_here; then printf 'http://127.0.0.1:%s' "$DRIVER_PORT"
  else printf 'http://%s:%s' "$(_urlhost)" "$DPORT"
  fi
}

# _push <file>... <destination>   — move files TO the machine holding the device.
#
# The destination is a path on that machine, with no host prefix: _push adds the
# host across ssh and does not need one locally. A destination ending in / or
# naming an existing directory takes the file's own basename, as scp does.
#
# Locally every caller in this package is pushing a file onto itself, because
# after item 94's 2.2 the destinations ARE the checkout: $RHELP is remote/ and
# $RMODS is runners/, and every source is $HERE/../remote/x or
# $HERE/../runners/y. So the local branch tests for that first — and it must,
# because `cp a a` exits 1 with "are the same file" and every call site here
# ends in `|| exit 1` or `|| return 1`. A bare cp would fail every local run.
#
# The two that are real copies rather than self-copies are mac.sh --send and
# img.sh, which put a file the user named into the scratch directory.
_push() {
  local n=$# dest src target
  [ "$n" -ge 2 ] || { echo "_push needs at least one file and a destination" >&2; return 2; }
  dest=${!n}
  local srcs=("${@:1:n-1}")

  if _fs_shared; then
    for src in "${srcs[@]}"; do
      target=$dest
      case "$dest" in */) target="$dest$(basename "$src")" ;; esac
      [ -d "$dest" ] && target="${dest%/}/$(basename "$src")"
      [ "$src" -ef "$target" ] && continue
      mkdir -p "$(dirname "$target")" || return 1
      cp "$src" "$target" || return 1
    done
    return 0
  fi

  scp "${SSH_OPTS[@]}" "${srcs[@]}" "$MAC_HOST:$dest" >/dev/null || return 1
}

# _pull <source> <destination>   — bring one file back FROM the device machine.
#
# The source is a path on that machine with no host prefix; the destination is
# here. Across ssh that is one scp. Locally it is a cp, and a real one: $RDIR
# and $LDIR do NOT collapse into one directory (see below), so the two paths
# genuinely differ.
#
# Callers that already have an _ssh open for another reason fold the fetch into
# it with base64 instead, to save a round trip. That is why this is not the only
# way a file comes back — see bin/shot.sh, which does both.
_pull() {
  local src=${1:?_pull <source> <destination>} dst=${2:?_pull <source> <destination>}
  if _fs_shared; then
    [ "$src" -ef "$dst" ] && return 0
    mkdir -p "$(dirname "$dst")" || return 1
    cp "$src" "$dst" || return 1
    return 0
  fi
  scp "${SSH_OPTS[@]}" "$MAC_HOST:$src" "$dst" >/dev/null || return 1
}

# Who is driving, for a wall label. The session colour first, because it is what
# the terminal is already showing and is the only one of these a person reads at
# a glance; seven characters of the session id break a tie between two sessions
# that share a colour or have none. Outside a Claude session, whoever is at the
# keyboard.
_label_by() {
  local c=${CLAUDE_SESSION_COLOUR:-} s=${CLAUDE_CODE_SESSION_ID:-}
  if [ -n "$c" ] && [ -n "$s" ]; then printf '%s \xc2\xb7 %s' "$c" "$(printf '%s' "$s" | cut -c1-7)"
  elif [ -n "$c" ]; then printf '%s' "$c"
  elif [ -n "$s" ]; then printf '%s' "$(printf '%s' "$s" | cut -c1-7)"
  else printf '%s@%s' "${USER:-unknown}" "$(hostname -s 2>/dev/null || echo host)"
  fi
}

# Refuse a launch onto a device another live session has labelled today (item
# 112). A second session running `flutter run` onto a device this one was
# driving terminates the app under it and installs another branch's build, and
# the first symptom is the tree turning into the home screen mid-journey.
#
# The label is the wall's: $RDIR/labels/<udid>, whose by= line is _label_by of
# the session that named it. A label from a previous day belongs to work that
# has ended (the wall's rule for a name, and rig reap's for a boot, item 67).
# A label from today holds the device while its session is live, which is any
# one of:
#
#   * a session on this machine whose id starts with the label's is running:
#     Claude Code keeps a file per running session in ~/.claude/sessions
#     (MD_SESSIONS_DIR), naming its id, and removes it when the session ends;
#   * the device has a driver in use: up (the platform's driver-scan) and, where
#     the platform can say (driver-idle), used within $LABEL_STALE_AFTER;
#   * the label was written less than $LABEL_STALE_AFTER ago (1 h), the wall's
#     own threshold. This covers a session on another machine, which the first
#     test cannot see, for as long as the wall would show its tile as live.
#
# A label from today that meets none of them was left by a session that has
# gone. The guard says so and lets the launch through, and the launch relabels
# the device; _labels_reclaim below clears such a label before most callers get
# here. Until 3 Dec 2026 any label
# from today refused, so a stale one stopped every session until the user
# cleared it by hand.
#
# Prints the refusal on stderr and returns 1; returns 0 on no label, an
# unreadable one, our own, one from a previous day, or a stale one.
# LABEL_GUARD=off skips it; the refusal does not advertise that, because the
# session reading it is the one it exists to stop (item 185). Callable by a
# dependent that sources this file: flutter-hot-reload-mac 2.0's start.sh calls
# it before launching.
: "${LABEL_STALE_AFTER:=3600}"

_label_session_live() {  # _label_session_live <by>: 0 when its session runs here
  local id=${1##* } d=${MD_SESSIONS_DIR:-$HOME/.claude/sessions}
  # Only a session id can be looked up; a colour alone or user@host cannot.
  case "$id" in ""|*[!0-9a-f]*) return 1 ;; esac
  grep -qs "\"sessionId\":\"$id" "$d"/*.json
}

# Every label on the Mac, or one, as udid|day|today|by|name|age: the label's
# date and age, the Mac's date, and the two lines, in one round trip. The Mac's
# clock, not this machine's, because the label's mtime is the Mac's. GNU stat
# first: its -f is the file system's status, which succeeds with several lines
# and no %m, while BSD stat refuses -c and falls through.
_label_rows() {  # _label_rows [<udid>]
  local list='*'
  [ -n "${1:-}" ] && list="'$1'"
  _ssh "cd '$RDIR/labels' 2>/dev/null || exit 0; T=\$(date +%Y-%m-%d); N=\$(date +%s)
for L in $list; do [ -s \"\$L\" ] || continue
M=\$(stat -c %Y \"\$L\" 2>/dev/null || stat -f %m \"\$L\" 2>/dev/null || echo \$N)
printf '%s|%s|%s|%s|%s|%s\n' \"\$L\" \"\$(date -r \"\$L\" +%Y-%m-%d 2>/dev/null)\" \"\$T\" \\
  \"\$(sed -n 's/^by=//p' \"\$L\" | head -1)\" \"\$(sed -n 's/^name=//p' \"\$L\" | head -1)\" \\
  \"\$(( N - M ))\"
done" 2>/dev/null
}

# Whether a peer's label from today is live, by the three rules above. Returns
# 0 and sets _LABEL_WHY when it is. Either way sets _LABEL_DRV to the device's
# driver port, if one is up, and _LABEL_IDLE to the seconds since it was used,
# where the platform can say (`driver-idle`): a forwarder outlives the session
# that started it, and cyan's ran unused for six hours. The driver scan is one
# round trip, asked for only when the session is not running here, and kept in
# _LABEL_SCAN for the next label; a caller unsets it to read afresh.
#
# The scan asks the given platform module AND the ios-device one: a phone's
# forwarder is visible only to ios-device's scan, and on 4 Dec 2026 drivers.sh,
# on the simulator module, cleared cyan's label on the iPhone 11 and left its
# forwarder up. Each line carries the module that saw it, in _LABEL_MOD, which
# is the one asked how long the driver has been idle and the one that stops it.
_label_scan() {  # _label_scan <platform.sh>: fills _LABEL_SCAN once, "udid port module" per driver
  [ -n "${_LABEL_SCAN+x}" ] || _LABEL_SCAN=$(_ssh "for M in '$1' '$RMODS/ios-device/platform.sh'; do
  [ -r \"\$M\" ] || continue; sh \"\$M\" driver-scan 2>/dev/null | awk -v m=\"\$M\" 'NF>=2{print \$1, \$2, m}'
done" </dev/null 2>/dev/null)
}

_label_live() {  # _label_live <udid> <by> <age> [<platform.sh>]
  local udid=$1 by=$2 age=$3 psh=${4:-$PLATFORM_SH} row
  _LABEL_WHY= _LABEL_DRV= _LABEL_IDLE= _LABEL_MOD=$psh
  if _label_session_live "$by"; then _LABEL_WHY="its session is running on this machine"; return 0; fi
  _label_scan "$psh"
  row=$(printf '%s\n' "$_LABEL_SCAN" | awk -v d="$udid" '$1==d{print $2, $NF; exit}')
  _LABEL_DRV=${row%% *}; [ -n "$row" ] && _LABEL_MOD=${row#* }
  if [ -n "$_LABEL_DRV" ]; then
    _LABEL_IDLE=$(_ssh "RDIR='$RDIR' sh '$_LABEL_MOD' driver-idle '$udid' '$_LABEL_DRV'" 2>/dev/null) || _LABEL_IDLE=
    case "$_LABEL_IDLE" in ""|*[!0-9]*) _LABEL_IDLE= ;; esac
    if [ -z "$_LABEL_IDLE" ] || [ "$_LABEL_IDLE" -lt "$LABEL_STALE_AFTER" ]; then
      _LABEL_WHY="the device has a driver in use, on port $_LABEL_DRV"; return 0
    fi
  fi
  if [ "${age:-0}" -lt "$LABEL_STALE_AFTER" ] 2>/dev/null; then
    _LABEL_WHY="it was written $(( ${age:-0} / 60 )) min ago"; return 0
  fi
  return 1
}

_label_guard() {  # _label_guard <udid>
  local udid=${1:?_label_guard <udid>} mine row u day today by name age
  [ "${LABEL_GUARD:-on}" = off ] && return 0
  mine=$(_label_by)
  row=$(_label_rows "$udid") || return 0
  [ -n "$row" ] || return 0
  IFS='|' read -r u day today by name age <<< "$row"
  [ -n "$by" ] && [ "$by" != "$mine" ] || return 0
  [ -n "$day" ] && [ "$day" = "$today" ] || return 0
  unset _LABEL_SCAN
  if ! _label_live "$udid" "$by" "$age"; then
    echo "$udid carries a label from $by${name:+ (named $name)}, $(( age / 3600 )) h old, whose session is not running here and which has no driver in use: taking the device." >&2
    return 0
  fi
  echo "$udid is labelled by another session today: $by${name:+ (named $name)}; $_LABEL_WHY." >&2
  echo "  Launching onto it, relabelling it or clearing its label takes it from that session." >&2
  echo "  Use another device, or wait for this one, up to 5 min:  $(dirname "${BASH_SOURCE[0]}")/wall.sh wait $udid 300" >&2
  return 1
}

# Wait for a device another live session holds, for at most <seconds> (item
# 197). The refusal above offers this or another device, and never the user:
# a device that session lets go, or whose session ends, is free without anyone
# stepping in. Says once what it waits for and who holds it, then checks every
# LABEL_WAIT_POLL seconds (30) with _label_guard. Returns 0 when the device is
# free, 1 at the bound, naming the holder still on it.
_label_wait() {  # _label_wait <udid> <seconds>
  local udid=${1:?_label_wait <udid> <seconds>} bound=${2:-300} poll=${LABEL_WAIT_POLL:-30} end err
  case "$bound" in ""|*[!0-9]*) echo "wait: <seconds> is a whole number" >&2; return 2 ;; esac
  end=$(( $(date +%s) + bound ))
  err=$(_label_guard "$udid" 2>&1 </dev/null) && { echo "$udid is free."; return 0; }
  echo "waiting up to $bound s for $udid, held by ${err#*today: }" | head -1
  while [ "$(date +%s)" -lt "$end" ]; do
    sleep "$poll"
    err=$(_label_guard "$udid" 2>&1 </dev/null) && { echo "$udid is free."; return 0; }
  done
  echo "$udid is still held by ${err#*today: }" | head -1
  echo "  Use another device."
  return 1
}

# Reclaim the claims of sessions that have ended (item 197). A label outlives
# the session that wrote it, and so does the driver forwarder that session
# started: cyan · 776bb15 labelled hz's iPhone 11 at 16:57 on 3 Dec 2026 and
# ended, and its label and its forwarder on port 22187 still held the phone at
# 23:40. Taking that device then read, to the auto-mode classifier, as one
# session taking a device another session holds.
#
# bin/device.sh, bin/drivers.sh and bin/wall.sh call this first. Every label
# that is not this session's and that _label_live calls not live, on any day,
# is cleared, so the call that follows meets a free device and takes nothing.
# Its driver is stopped too when `driver-idle` says it has gone unused for
# LABEL_STALE_AFTER; one the platform cannot say about is never stopped, and
# never got this far, since an up driver of unknown use keeps the label live.
# The label is removed only if it still names the same session, so a session
# relabelling the device between the read and the removal keeps its label.
# Says what it cleared on stderr. Never fails its caller.
_labels_reclaim() {  # _labels_reclaim [<platform.sh>]
  local psh=${1:-$PLATFORM_SH} mine rows u day today by name age msg
  mine=$(_label_by)
  rows=$(_label_rows) || rows=
  unset _LABEL_SCAN
  while IFS='|' read -r u day today by name age; do
    [ -n "$u" ] && [ -n "$by" ] && [ "$by" != "$mine" ] || continue
    _label_live "$u" "$by" "$age" "$psh" </dev/null && continue
    _ssh "L='$RDIR/labels/$u'; grep -qxF 'by=$by' \"\$L\" && rm -f \"\$L\"" </dev/null >/dev/null 2>&1 || continue
    msg="reclaimed $u: its label from $by${name:+ (named $name)}, $(( ${age:-0} / 60 )) min old, has no session running here and no driver in use"
    if [ -n "$_LABEL_DRV" ] && [ -n "$_LABEL_IDLE" ]; then
      _ssh "RDIR='$RDIR' sh '$_LABEL_MOD' driver-down '$u'" </dev/null >/dev/null 2>&1
      msg="$msg; stopped its driver on port $_LABEL_DRV, idle $(( _LABEL_IDLE / 60 )) min"
    fi
    echo "$msg." >&2
  done <<< "$rows"
  # A driver no label claims (its label already cleared, as cyan's was on 4 Dec
  # 2026 before the scan read the ios-device module) belongs to nobody once it
  # has gone unused for LABEL_STALE_AFTER, and is stopped. One the platform
  # cannot say about is left up.
  local scan port mod idle
  _label_scan "$psh"
  scan=$_LABEL_SCAN
  while read -r u port mod; do
    [ -n "$u" ] && [ -n "$port" ] || continue
    printf '%s\n' "$rows" | grep -q "^$u|" && continue
    idle=$(_ssh "RDIR='$RDIR' sh '$mod' driver-idle '$u' '$port'" </dev/null 2>/dev/null) || continue
    case "$idle" in ""|*[!0-9]*) continue ;; esac
    [ "$idle" -ge "$LABEL_STALE_AFTER" ] || continue
    _ssh "RDIR='$RDIR' sh '$mod' driver-down '$u'" </dev/null >/dev/null 2>&1
    echo "reclaimed: stopped the driver on $u, port $port, which no label claims and nothing has used for $(( idle / 60 )) min." >&2
  done <<< "$scan"
  return 0
}

# A session's claims end with the session (item 197). device.sh up records each
# phone forwarder it starts in $RDIR/claims/<session>, keyed like the rig's
# ledger, and the SessionEnd hook runs `drivers.sh release`, which calls
# _claims_release: every label whose by= is this session's is removed, and every
# recorded forwarder is stopped with the ios-device module's driver-down, unless
# its device now carries another session's label (that session brought up its
# own). One round trip. Never fails its caller.
_claims_file() { echo "$RDIR/claims/$(_label_by | tr -c 'A-Za-z0-9._-' '_')"; }

_claim_forwarder() {  # _claim_forwarder <udid>
  _ssh "mkdir -p '$RDIR/claims'; grep -qx '$1' '$(_claims_file)' 2>/dev/null || echo '$1' >> '$(_claims_file)'" \
    </dev/null >/dev/null 2>&1 || true
}

_claims_release() {
  local mine; mine=$(_label_by)
  _ssh "cd '$RDIR/labels' 2>/dev/null && for L in *; do
  [ -f \"\$L\" ] && grep -qxF 'by=$mine' \"\$L\" && rm -f \"\$L\" && echo \"released \$L: label cleared\"
done
C='$(_claims_file)'; [ -f \"\$C\" ] || exit 0
for U in \$(cat \"\$C\"); do
  L='$RDIR/labels/'\$U
  if [ -s \"\$L\" ] && ! grep -qxF 'by=$mine' \"\$L\"; then
    echo \"released \$U: forwarder left up, the device is another session's now\"; continue
  fi
  sh '$RMODS/ios-device/platform.sh' driver-down \"\$U\" >/dev/null 2>&1
  echo \"released \$U: forwarder stopped\"
done
rm -f \"\$C\"" </dev/null 2>/dev/null
  return 0
}

# Name the device's tile on the wall. Two rules, and the second is item 67.
#
# 1. A name set by hand is never overwritten. `bin/wall.sh label` is explicit
#    and this is only a default, so it fills a blank and otherwise leaves well
#    alone.
#
# 2. A name left behind by a session that is GONE is overwritten. Until
#    _labels_reclaim (item 197) clears it, a stale label reads as hand-set: the wall has shown four simulators named 13 hours earlier, none
#    of them working, and a tile still saying `named 15h ago` under a live
#    session that was not the one named on it.
#
# Telling the two apart needs more than a session-id mismatch, because two live
# sessions share this Mac routinely (item 80) and the second must not rename the
# first's device out from under it. The test is BOTH of:
#
#   * the label names a different session, and
#   * that device has no live driver, and
#   * the label has not been touched for $LABEL_STALE_AFTER (default 3600s,
#     the same threshold wall.py already greys a tile at).
#
# A driver is the liveness signal because a session that is driving has one up
# by definition. The age is there because Maestro tears a driver down on every
# CLI or MCP run, so "no driver right now" on its own would rename a peer's
# device mid-session.
: "${LABEL_STALE_AFTER:=3600}"

_label_default() {  # _label_default <udid> [<live-map>]
  local udid=$1 map=${2:-} name group mine
  name=${PROFILE:-${APP_ID:-}}
  group=$(basename "$PROJECT_DIR")
  [ -n "$name" ] || name=$group
  mine=$(_label_by)
  # `-s` fills a blank; the second clause reclaims a dead session's label. Both
  # are evaluated on the Mac in one round trip, so this costs nothing extra.
  #
  # The live-driver test below is the exception: its $( ) sits in a
  # double-quoted string, so THIS shell expands it before anything is sent, and
  # the awk runs here against the $map read here. Its \$ escapes were written as
  # though it ran on the Mac, so awk received a literal backslash, died with
  # "backslash not last character on line", and the substitution came back
  # empty — making the test always false. A live driver therefore stopped
  # protecting a peer's label, leaving the age check as the only one of the
  # three guards still working. Found by the first live rig up after Stage 3,
  # and invisible to the tests because a recent label is kept by the age check
  # whether or not this one fires.
  printf 'name=%s\ngroup=%s\nby=%s\n' "$name" "$group" "$mine" |
    _ssh "mkdir -p '$RDIR/labels'
L='$RDIR/labels/$udid'
if [ ! -s \"\$L\" ]; then cat > \"\$L\"; exit 0; fi
if grep -qF 'by=$mine' \"\$L\" 2>/dev/null; then cat >/dev/null; exit 0; fi
if [ -n '$(printf '%s\n' "$map" | awk -v d="$udid" '$1==d{print $2; exit}')' ]; then cat >/dev/null; exit 0; fi
AGE=\$(( \$(date +%s) - \$(stat -f %m \"\$L\" 2>/dev/null || stat -c %Y \"\$L\" 2>/dev/null || date +%s) ))
if [ \"\$AGE\" -gt $LABEL_STALE_AFTER ]; then cat > \"\$L\"; else cat >/dev/null; fi" \
    >/dev/null 2>&1 || true
}

# The Mac's helpers live under $RDIR, in /tmp, and macOS empties /tmp when it
# boots: on 12 Nov 2026 a reboot at 17:04 took every pushed helper, and the next
# framework.sh call failed with "not found" (item 144). One round trip to ask
# whether they are there; bin/install.sh pushes them back when they are not.
_helpers_ensure() {
  _ports_here && return 0
  _ssh "[ -r '$RHELP/hier.py' ] && [ -r '$RMODS/${RUNNER:-flutter}/framework.sh' ]" >/dev/null 2>&1 && return 0
  echo "note: the Mac's helpers are gone from $RDIR (a reboot empties /tmp) — pushing them again" >&2
  bash "${HELPERS_INSTALL:-$(dirname "${BASH_SOURCE[0]}")/install.sh}" >/dev/null 2>&1 ||
    { echo "  bin/install.sh failed; run it by hand" >&2; return 1; }
}

# The Mac's current LAN address. It moves between networks — its name resolves
# to an address on each of them and DNS returns them all, whichever one is
# actually live, so nothing may hardcode it. Ask the Mac which address it is
# using. One SSH round trip, cached for the shell.
_macip() {
  # There is no Mac in local transport, and the question has no local twin: the
  # address every URL built here uses is the loopback, which _urlhost answers
  # without asking anything. Asking anyway would run `ipconfig getifaddr en0` on
  # this machine — a command Linux does not have, on an interface name macOS
  # uses — and report "could not determine the Mac's LAN address", which is a
  # true sentence about a machine that is not in this configuration (item 94,
  # 4.4). Refused rather than converted, as img.sh's mac backend was in 3.2.
  if [ "${TRANSPORT:-ssh}" = bridge ]; then
    # There is a Mac-shaped question here — which address this process should
    # use for the device host — and the conf answers it without asking anything.
    [ -n "${BRIDGE_HOST:-}" ] || { echo "no BRIDGE_HOST in the conf" >&2; return 1; }
    printf '%s' "$BRIDGE_HOST"; return 0
  fi
  if _ports_here; then
    echo "there is no Mac to ask in local transport — the device is on this machine." >&2
    echo "  Every URL built here is 127.0.0.1; nothing needs a LAN address." >&2
    return 1
  fi
  if [ -z "${MACIP:-}" ]; then
    MACIP=$(_ssh 'ipconfig getifaddr en0 2>/dev/null || ipconfig getifaddr en1 2>/dev/null' | tr -d '[:space:]')
  fi
  [ -n "$MACIP" ] || { echo "could not determine the Mac's LAN address" >&2; return 1; }
  printf '%s' "$MACIP"
}

# Resolve the device id once per shell and cache it for the session.
# Maestro 2.12.1's CLI lists no physical iPhones, so it answers "not connected"
# about a phone that is connected (physical-device.md section 3). A phone's id is
# 8 and 16 hex digits, or 40 on an older one; a simulator's has five groups, and an
# Android serial is left alone.
_no_phone() {  # _no_phone <device-id>
  [ "${PLATFORM:-ios}" = android ] && return 0
  case "$1" in
    ????????-????????????????|????????????????????????????????????????)
      printf '%s' "$1" | grep -qiE '^([0-9a-f]{8}-[0-9a-f]{16}|[0-9a-f]{40})$' || return 0
      echo "$1 is a phone, and Maestro's CLI does not see phones: it would say \"not connected\"." >&2
      echo "  Drive it with bin/device.sh up $1, then DEV=$1 bin/driver.sh. See physical-device.md section 3." >&2
      return 1 ;;
  esac
  return 0
}

_dev() {
  if [ -z "$DEV" ]; then
    # Say so when the choice was arbitrary. The driver is per-device, so driving
    # the wrong one looks like the app misbehaving.
    local booted n
    booted=$(_ssh "sh '$PLATFORM_SH' devices --booted")
    DEV=$(printf '%s\n' "$booted" | head -1 | cut -f1)
    n=$(printf '%s\n' "$booted" | grep -c .)
    if [ "$n" -gt 1 ]; then
      echo "note: $n devices are booted and DEV is not set — using:" >&2
      printf '%s\n' "$booted" | awk -F'\t' '{printf "  %s  %s\n", $1, $3}' >&2
      echo "  pin one with DEV=<udid> in .maestro-drive.conf" >&2
    fi
  fi
  [ -n "$DEV" ] || { echo "no booted device on $(_where) (platform: ${PLATFORM:-ios})" >&2; return 1; }
  printf '%s' "$DEV"
}

# --- which driver belongs to which simulator --------------------------------
# One simulator holds one driver: launching the XCUITest runner again replaces
# the instance that was there, whatever port it was on. So the mapping is
# device -> driver, and it is discoverable rather than something to keep in
# step by hand. The runner process runs out of the simulator's own data
# container, so its command line carries the UDID, and lsof gives the port it
# bound. That is the whole map, read from the live processes:
#
#   7C0331AA-...-0331AA 22088 66556
#   A0000010-...-30DC5E 22087 66744
#
# Cached in $LDIR/drivers.map so the common case costs nothing. The cache is
# only ever wrong in one direction — a driver that has died — and that shows up
# as the relay failing, which refreshes it.
DRIVER_MAP="$LDIR/drivers.map"

# What bin/drivers.sh deliberately started, as opposed to what happens to be
# running: "<udid> <driver port> <epoch>". The two are not the same, and the
# difference is the whole point of this file — a device that is in here and not
# in the scan had its driver taken away by something, which is worth saying.
DRIVER_OWNED="$LDIR/drivers.owned"

# Physical devices, registered by bin/device.sh as "<udid> <port> device". A
# device's driver binds its HTTP server ON THE PHONE and is reached through a
# usbmux forwarder, so the process scan below (which reads a simulator runner's
# own listening port) cannot see it — the registry is how _driver_bind finds it.
DEVICE_MAP="$LDIR/devices.map"

_driver_own() {  # _driver_own <udid> <port>
  local tmp="$DRIVER_OWNED.tmp"
  { grep -v "^$1 " "$DRIVER_OWNED" 2>/dev/null; echo "$1 $2 $(date +%s)"; } > "$tmp"
  mv -f "$tmp" "$DRIVER_OWNED"
}

_driver_disown() {  # _driver_disown [udid]  -- no udid clears the lot
  if [ -z "${1:-}" ]; then rm -f "$DRIVER_OWNED"; return 0; fi
  local tmp="$DRIVER_OWNED.tmp"
  grep -v "^$1 " "$DRIVER_OWNED" 2>/dev/null > "$tmp"
  mv -f "$tmp" "$DRIVER_OWNED"
}

_driver_owned() {  # _driver_owned <udid> -- prints "<port> <epoch>", or nothing
  awk -v d="$1" '$1==d{print $2, $3; exit}' "$DRIVER_OWNED" 2>/dev/null
}

_driver_scan() {
  # The platform's map, read from the live processes on the Mac. What that means
  # differs entirely: an XCUITest runner's command line carries the simulator
  # UDID and lsof gives the port it bound, whereas an Android driver is an
  # instrumented APK and the mapping is adb's. Same three columns either way —
  # "<device> <port> <pid>", one per line.
  _ssh "sh '$PLATFORM_SH' driver-scan" > "$DRIVER_MAP.tmp" 2>/dev/null
  mv -f "$DRIVER_MAP.tmp" "$DRIVER_MAP" 2>/dev/null
  cat "$DRIVER_MAP" 2>/dev/null
}

_driver_map() {  # cached; pass --fresh to re-read from the Mac
  if [ "${1:-}" = --fresh ] || [ ! -s "$DRIVER_MAP" ]; then _driver_scan; else cat "$DRIVER_MAP"; fi
  # Physical devices are registered locally by bin/device.sh, not discovered by
  # the scan, so add them here. Same "<udid> <port> ..." shape, so _driver_bind
  # treats a phone exactly like a simulator.
  cat "$DEVICE_MAP" 2>/dev/null
}

# --- ports that stay with the device ----------------------------------------
# A device keeps the same driver port for as long as this file says so, and the
# file lives ON THE MAC because the sessions that must not collide are not on
# this side.
#
# Why this is not "whatever is free". Ports used to be handed out lowest-first
# among the drivers currently alive, so a device that lost its driver — which
# Maestro does routinely, every CLI or MCP run tears one down — got whatever
# number was free next time, including one another device had just released.
# Two sightings: after a load spike killed every driver, the iPad's came back
# on 22087, which had been the iPhone 16 Pro Max's port; and a caller holding
# relay 9105 sent 22 swipes to ANOTHER session's iPhone after a restart
# moved its iPad to 9106. Driving the wrong device is the failure this toolkit
# exists to prevent, and a moving port is how it happens silently.
#
# $RDIR is under /tmp on the Mac, so this does not survive a Mac reboot — and
# that is correct, because a reboot takes every driver with it (item 79).
PORTS_MAP="$RDIR/ports.map"

_ports_read() {  # the whole "<udid> <port>" map, one SSH call
  _ssh "cat '$PORTS_MAP' 2>/dev/null" 2>/dev/null
}

_ports_remember() {  # _ports_remember <udid> <port>
  _ssh "mkdir -p '$RDIR'
grep -v '^$1 ' '$PORTS_MAP' 2>/dev/null > '$PORTS_MAP.tmp'
echo '$1 $2' >> '$PORTS_MAP.tmp'
mv -f '$PORTS_MAP.tmp' '$PORTS_MAP'" >/dev/null 2>&1 || true
}

_ports_forget() {  # _ports_forget [udid] -- no udid clears the lot
  if [ -z "${1:-}" ]; then _ssh "rm -f '$PORTS_MAP'" >/dev/null 2>&1 || true; return 0; fi
  _ssh "grep -v '^$1 ' '$PORTS_MAP' 2>/dev/null > '$PORTS_MAP.tmp'
mv -f '$PORTS_MAP.tmp' '$PORTS_MAP'" >/dev/null 2>&1 || true
}

# The relay port is derived from the driver port rather than tracked, so the
# two can never drift: 22087 -> 9101, 22088 -> 9102, and so on.
_dport_for() { echo $(( DPORT_BASE + ${1:?driver port} - DRIVER_PORT_BASE )); }

# Measured on three simulators at once. Running Maestro against a
# device — the MCP server, bin/hier.sh, bin/flow.sh, bin/shot.sh — destroys
# THAT DEVICE'S driver and leaves every other one alone. It happens on the way
# out, when Maestro terminates the runner it was talking to, and it happens
# whether the command succeeded or failed.
#
# This corrects what those three scripts say about themselves and what
# BACKLOG.md item 15 assumed: it is not that port 22087 gets taken from
# whichever device held it. Through both runs the iPad kept 22087 and the
# iPhone 16 kept 22089; the iPhone 16 Pro, which was the one named, lost its
# driver both times.
#
# The failure then lands one call later, on whatever tries to use that device
# next, and "no driver for <udid>" reads like the driver was never there.
_driver_gone_note() {  # _driver_gone_note <udid> <live map>
  local owned port when others
  owned=$(_driver_owned "$1") || return 0
  [ -n "$owned" ] || return 0
  port=${owned%% *}; when=${owned##* }
  echo "  bin/drivers.sh up started one on port $port at $(date -d "@$when" '+%H:%M' 2>/dev/null ||
        date -r "$when" '+%H:%M' 2>/dev/null || echo "$when"), and it is gone." >&2
  echo "  Running Maestro against a device destroys that device's driver when it" >&2
  echo "  finishes — the MCP server, bin/hier.sh, bin/flow.sh, bin/shot.sh." >&2
  others=$(printf '%s\n' "$2" | grep -c . 2>/dev/null) || others=0
  case "$others" in
    0) echo "  No other device is affected by that, but none has a driver either." >&2 ;;
    1) echo "  No other device is affected: the remaining one still has its driver." >&2 ;;
    *) echo "  No other device is affected: the other $others still have theirs." >&2 ;;
  esac
}

# Fill in DRIVER_PORT and DPORT for the device being driven. Anything already
# pinned in the conf or the environment is left alone.
_driver_bind() {
  [ -n "${_DRIVER_PORT_PINNED:-}" ] || {
    local map line
    map=$(_driver_map "${1:-}")
    if [ -n "$DEV" ]; then
      line=$(printf '%s\n' "$map" | awk -v d="$DEV" '$1==d{print; exit}')
      [ -n "$line" ] || {
        # A stale cache looks exactly like no driver, so pay for one refresh
        # before saying so.
        [ "${1:-}" = --fresh ] || { _driver_bind --fresh; return $?; }
        echo "no driver for $DEV." >&2
        _driver_gone_note "$DEV" "$map"
        echo "  bring one up:  bin/drivers.sh up $DEV" >&2
        return 1; }
    else
      local n; n=$(printf '%s\n' "$map" | grep -c .)
      if [ "$n" -eq 0 ]; then
        [ "${1:-}" = --fresh ] || { _driver_bind --fresh; return $?; }
        echo "no driver is running on $(_where). Bring one up:  bin/drivers.sh up" >&2
        return 1
      elif [ "$n" -gt 1 ]; then
        # Driving the wrong simulator looks exactly like the app misbehaving,
        # so this refuses rather than picking.
        echo "$n drivers are running and DEV is not set:" >&2
        printf '%s\n' "$map" | awk '{printf "  %s  port %s\n", $1, $2}' >&2
        echo "  set DEV=<udid>, or pin it in .maestro-drive.conf" >&2
        return 1
      fi
      line=$map
    fi
    DRIVER_PORT=$(printf '%s' "$line" | awk '{print $2}')
    DEV=${DEV:-$(printf '%s' "$line" | awk '{print $1}')}
  }
  [ -n "${_DPORT_PINNED:-}" ] || DPORT=$(_dport_for "$DRIVER_PORT")
}
