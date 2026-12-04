#!/bin/bash
# Physical-device drivers — the counterpart to bin/drivers.sh (simulators).
#
#   bin/device.sh up <udid> [port]   # forwarder + persistent driver, then register
#   bin/device.sh down <udid>        # tear both down, unregister
#   bin/device.sh list               # what is registered
#   bin/device.sh driver-build [<udid>]   # build and sign the driver from source (item 163)
#
# A phone's XCUITest driver binds its HTTP server ON THE PHONE, so it needs a
# usbmux forwarder the simulator path never does, and the device tunnel idles
# out in seconds. device.sh brings both up on the Mac (remote/deviceup.sh) and
# registers the device so bin/driver.sh drives it EXACTLY like a simulator:
#
#   bin/device.sh up 00008020-0011...          # once
#   DEV=00008020-0011... bin/driver.sh nodes   # then drive it as usual
#
# The device driver must have been built and signed first: driver/build.sh and
# driver/sign.sh, or the prebuilt re-signed by hand (physical-device.md §3). After
# a Maestro upgrade, do that again for the new version. Everything physical-device
# is in physical-device.md; this is BACKLOG.md item 45's device path, and the
# ensure-driver recovery is item 46.
set -uo pipefail
. "$(dirname "$0")/lib.sh"
HERE=$(cd "$(dirname "$0")" && pwd)
# An ended session's label and idle driver are cleared before anything else
# (item 197), so nothing below meets a device held by a session that has gone.
_labels_reclaim "$RMODS/ios-device/platform.sh"

# Devices sit above the simulator port range so a phone and a booted simulator
# can never land on the same port.
: "${DEVICE_PORT_BASE:=22187}"

# The port this phone should have. Sticky, like bin/drivers.sh's _port_for, and
# walked the same way — but against the phones, not the simulators: the other
# phones' registered ports in DEVICE_MAP and their live forwarders on the Mac,
# whose command lines carry `<udid> <port>` (platform.sh driver-scan).
#
#   1. a port asked for on the command line, refused if another phone has it
#   2. this phone's live forwarder, else its registered port, if no other phone
#      is on it
#   3. otherwise the lowest from DEVICE_PORT_BASE that no other phone is on
#
# Case 3 is BACKLOG item 99. Before it, every phone got DEVICE_PORT_BASE, so a
# second phone brought up without a port found the first phone's driver
# answering 200 on it, and bin/driver.sh then drove the first phone for it.
_device_port() {  # _device_port <udid> <asked-port> <live-scan>
  local udid=$1 asked=$2 live=$3 taken p
  taken=$({ awk -v d="$udid" 'NF>=2 && $1!=d{print $2}' "$DEVICE_MAP" 2>/dev/null
            printf '%s\n' "$live" | awk -v d="$udid" 'NF>=2 && $1!=d{print $2}'; } | sort -u)
  if [ -n "$asked" ]; then
    if printf '%s\n' "$taken" | grep -qx "$asked"; then
      echo "device: port $asked belongs to another phone —" >&2
      printf '%s\n' "$live" | awk -v p="$asked" '$2==p{print "  live forwarder: "$1}' >&2
      awk -v p="$asked" '$2==p{print "  registered:     "$1}' "$DEVICE_MAP" 2>/dev/null >&2
      echo "  leave the port off and one is chosen." >&2
      return 2
    fi
    echo "$asked"; return 0
  fi
  p=$(printf '%s\n' "$live" | awk -v d="$udid" '$1==d{print $2; exit}')
  [ -n "$p" ] || p=$(awk -v d="$udid" '$1==d{print $2; exit}' "$DEVICE_MAP" 2>/dev/null)
  if [ -n "$p" ] && ! printf '%s\n' "$taken" | grep -qx "$p"; then echo "$p"; return 0; fi
  p=$DEVICE_PORT_BASE
  while printf '%s\n' "$taken" | grep -qx "$p"; do p=$((p + 1)); done
  echo "$p"
}

_register() {  # _register <udid> <port>
  { grep -v "^$1 " "$DEVICE_MAP" 2>/dev/null; echo "$1 $2 device"; } > "$DEVICE_MAP.tmp" &&
    mv -f "$DEVICE_MAP.tmp" "$DEVICE_MAP"
}
_unregister() {  # _unregister <udid>
  grep -v "^$1 " "$DEVICE_MAP" 2>/dev/null > "$DEVICE_MAP.tmp"
  mv -f "$DEVICE_MAP.tmp" "$DEVICE_MAP" 2>/dev/null || rm -f "$DEVICE_MAP.tmp"
}

case "${1:-list}" in
  up)
    udid=${2:?usage: device.sh up <udid> [port]}
    # A phone is runners/ios-device's whatever PLATFORM says, because that is
    # what this script is for. The module carries deviceup.sh, iproxy.py and
    # debuglaunch.sh, and bin/install.sh pushes them together (BACKLOG item 87, 5.4).
    PL="$RMODS/ios-device/platform.sh"
    "$HERE/runner.sh" platform claim "$udid" 2>/dev/null ||
      PLATFORM=ios-device "$HERE/runner.sh" platform claim "$udid" >/dev/null 2>&1 || {
        echo "device: $udid is not a physical device udid — a simulator is bin/drivers.sh up" >&2
        exit 2; }
    _ssh "mkdir -p '$RMODS/ios-device/driver'" >/dev/null
    _push "$HERE/../runners/ios-device/platform.sh" "$HERE/../runners/ios-device/debuglaunch.sh" \
          "$HERE/../runners/ios-device/deviceup.sh" "$HERE/../runners/ios-device/iproxy.py" \
          "$RMODS/ios-device/" &&
      _push "$HERE/../runners/ios-device/driver/build.sh" "$HERE/../runners/ios-device/driver/sign.sh" \
            "$HERE/../runners/ios-device/driver/bind-address.patch" "$RMODS/ios-device/driver/" ||
      { echo "device: could not copy the ios-device module" >&2; exit 1; }
    # A phone carries a wall label like a simulator (item 174): refuse one another
    # session labelled today, before its driver is replaced.
    _label_guard "$udid" || exit 1
    live=$(_ssh "sh '$PL' driver-scan" 2>/dev/null)
    port=$(_device_port "$udid" "${3:-}" "$live") || exit 2
    echo "device: $udid on port $port"
    # The driver cold-starts in tens of seconds; the default timeout is too short.
    # Streamed, not captured: the bring-up says "look at the phone" while it is
    # still waiting, and a captured note only arrived after the failure (item 165).
    TMO=${TMO:-180} _ssh "RDIR='$RDIR' sh '$PL' driver-up '$udid' '$port'"; rc=$?
    [ "$rc" -eq 0 ] || { echo "device: bring-up failed — not registered." >&2; exit "$rc"; }
    _register "$udid" "$port"
    _claim_forwarder "$udid"   # stopped by the SessionEnd hook's release (item 197)
    _label_default "$udid" "$live"
    echo "registered $udid on port $port"
    echo "drive it:  DEV=$udid $HERE/driver.sh nodes"
    ;;
  down)
    udid=${2:?usage: device.sh down <udid>}
    _ssh "sh '$RMODS/ios-device/platform.sh' driver-down '$udid'
          echo 'stopped driver and forwarder for $udid'"
    _unregister "$udid"
    echo "unregistered $udid"
    ;;
  driver-build)
    # Build the driver from source for the installed Maestro and sign it in the
    # Mac's GUI session, finding the identity and profile itself (item 163).
    # Run only when asked, like bin/build.sh: it takes about a minute and the
    # Mac's CPU with it.
    _ssh "mkdir -p '$RMODS/ios-device/driver'" >/dev/null
    _push "$HERE/../runners/ios-device/driver/build.sh" "$HERE/../runners/ios-device/driver/sign.sh" \
          "$HERE/../runners/ios-device/driver/make.sh" "$HERE/../runners/ios-device/driver/signing.py" \
          "$HERE/../runners/ios-device/driver/bind-address.patch" "$RMODS/ios-device/driver/" ||
      { echo "device: could not copy the driver scripts" >&2; exit 1; }
    TMO=${DRIVER_BUILD_TMO:-900} _ssh "bash '$RMODS/ios-device/driver/make.sh' '${2:--}'"
    exit $?
    ;;
  list|"")
    if [ -s "$DEVICE_MAP" ]; then
      printf '%-40s %-7s %s\n' UDID PORT STATE
      # Read the whole map BEFORE the loop. `done < "$DEVICE_MAP"` puts the file
      # on the loop's stdin, and _ssh passes stdin to the remote command, so the
      # first probe ate the rest of the file and only one device was ever
      # listed. Found by bin/lint-stdin.py, which exists because this trap
      # recurs.
      rows=(); mapfile -t rows < "$DEVICE_MAP"
      for row in "${rows[@]}"; do
        set -- $row; u=${1:-}; p=${2:-}
        [ -n "$u" ] && [ -n "$p" ] || continue
        st=$(TMO=15 _ssh "curl -s -m 4 -o /dev/null -w '%{http_code}' http://127.0.0.1:$p/status 2>/dev/null")
        printf '%-40s %-7s %s\n' "$u" "$p" "$([ "$st" = 200 ] && echo up || echo "GONE (status=$st)")"
      done
    else
      echo "no physical devices registered — bin/device.sh up <udid>"
    fi
    ;;
  *) echo "usage: device.sh up <udid> [port] | down <udid> | list | driver-build [<udid>]" >&2; exit 2 ;;
esac
