#!/bin/bash
# Build the phone driver from source and sign it, in one step (BACKLOG item
# 163). Runs ON THE MAC, over ssh, from `bin/device.sh driver-build`.
#
#   make.sh [<udid>] [maestro-version]
#
# The two hand steps it replaces are build.sh and sign.sh. Building works over
# ssh; signing does not (codesign over ssh fails with errSecInternalComponent:
# the login keychain is locked there). So sign.sh runs in a Terminal window in
# the Mac's GUI session, opened with `osascript … do script`, as
# runners/flutter/build.sh does for app builds, and this waits on its log.
#
# The identity and profile are found here, not typed: signing.py picks a valid
# identity whose certificate is in a wildcard development profile that covers
# the phone and has not expired, from both profile folders, and refuses by name
# when there is none. It never reaches the Apple account.
#
# The first codesign in a GUI session may bring up macOS's "codesign wants to
# access key" dialog on the Mac's screen: it waits there until someone at the
# Mac answers it (Always Allow), and this says so while it waits.
set -uo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
UDID=${1:--}; VER=${2:-}
WORK=${DRIVER_WORK:-$HOME/maestro-drive-driver}
mkdir -p "$WORK" || exit 1
T=$(mktemp -d "${TMPDIR:-/tmp}/mddrv.XXXXXX") || exit 1
trap 'rm -rf "$T"' EXIT

# --- the identity and the profile -------------------------------------------
security find-identity -v -p codesigning > "$T/ids" 2>/dev/null
pairs=(); n=0
for d in "$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles" \
         "$HOME/Library/MobileDevice/Provisioning Profiles"; do
  for f in "$d"/*.mobileprovision; do
    [ -r "$f" ] || continue
    n=$((n + 1))
    security cms -D -i "$f" -o "$T/p$n.plist" 2>/dev/null && pairs+=("$f=$T/p$n.plist")
  done
done
pick=$(python3 "$HERE/signing.py" pick "$UDID" "$T/ids" "${pairs[@]}") || exit 1
IFS=$'\t' read -r HASH IDNAME PROF <<< "$pick"
echo "identity: $IDNAME ($HASH)"
echo "profile:  $PROF"

# --- build, unsigned, over ssh ----------------------------------------------
out=$(sh "$HERE/build.sh" "$VER" "$WORK" 2>&1); rc=$?
printf '%s\n' "$out" | grep -v '^next, from Terminal'
[ "$rc" = 0 ] || exit 1
XCTR=$(printf '%s\n' "$out" | sed -n 's/^built, unsigned: //p' | tail -1)
OUT=${XCTR%/Build/Products/*}
[ -n "$XCTR" ] && [ -d "$OUT" ] || { echo "driver-build: build.sh named no build directory" >&2; exit 1; }

# --- sign, in the GUI session -----------------------------------------------
bs="$WORK/sign-run.sh"; log="$WORK/sign-run.log"
{
  echo "#!/bin/sh"
  printf "bash '%s' '%s' '%s' '%s'\n" "$HERE/sign.sh" "$HASH" "$PROF" "$OUT"
  echo 'echo "MMDONE rc=$?"'
} > "$bs"
: > "$log"
osascript -e "tell application \"Terminal\" to do script \"sh '$bs' > '$log' 2>&1\"" >/dev/null 2>&1 || {
  echo "driver-build: could not open a Terminal window in the Mac's GUI session (osascript failed)." >&2
  echo "  Is anyone logged in at the Mac? Signing needs that session's unlocked keychain." >&2
  exit 1; }
echo "signing in a Terminal window on the Mac; log $log"
said=0; waited=0; limit=${SIGN_TMO:-300}
while [ "$waited" -lt "$limit" ]; do
  grep -q '^MMDONE' "$log" 2>/dev/null && break
  if [ "$said" = 0 ] && [ "$waited" -ge 15 ]; then
    echo "  still signing after 15 s: if a 'codesign wants to access key' dialog is on the Mac's screen," >&2
    echo "  it is waiting for someone at the Mac to answer it (Always Allow)." >&2
    said=1
  fi
  sleep 2; waited=$((waited + 2))
done
grep -v '^MMDONE' "$log"
grep -q '^MMDONE rc=0$' "$log" || {
  grep -q '^MMDONE' "$log" || echo "driver-build: signing did not finish within ${limit}s; the window's log is $log" >&2
  exit 1; }
echo "driver ready: $XCTR"
echo "deviceup.sh uses it from the next device.sh up."
