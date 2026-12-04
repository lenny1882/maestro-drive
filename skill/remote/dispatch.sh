#!/bin/bash
# The only program a Claude session's key can run on the Mac (BACKLOG item 183).
#
# Installed once, as ~/.maestro-drive/dispatch.sh, by `install.sh --setup` with
# the user's own key, and named in the session key's authorized_keys line:
#
#   command="bash ~/.maestro-drive/dispatch.sh",restrict ssh-ed25519 AAAA... maestro-drive session
#
# so whatever a session asks ssh to run arrives here as SSH_ORIGINAL_COMMAND and
# runs only if it is a request in this form:
#
#   md1 <version> <context> <verb> <arg>...
#
# <version> is a release (2.4.0) or `dev`. <context> and each <arg> are "a"
# followed by the value in base64, so no value is ever read as shell, here or
# anywhere after. Anything else is refused, and nothing runs.
#
# The verbs themselves are in that version's code folder,
# ~/.maestro-drive/code/<version>/remote/verbs.sh. A code folder is written by
# two things only: `install-release`, below, which unpacks a published release
# from GitHub, and `install.sh --dev`, which only the user's key can run. So no
# session can put code on the Mac that a verb will then run.
#
# Exit 3 means the version's code is not on the Mac; the client installs a
# release then and asks again. Exit 64 is a refusal.
set -u
MD_HOME=${MD_HOME:-$HOME/.maestro-drive}
REPO_SLUG=lenny1882/maestro-drive
LOG="$MD_HOME/dispatch.log"

_log() { printf '%s %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*" >> "$LOG" 2>/dev/null; }
_refuse() {
  echo "maestro-drive dispatcher: refused: $1" >&2
  echo "  This key runs only the toolkit's verbs. Nothing was run." >&2
  _log "refused: $1"
  exit 64
}
_dec() {  # one token: "a" + base64
  case "$1" in a*) ;; *) return 1 ;; esac
  local b=${1#a}
  case "$b" in *[!A-Za-z0-9+/=]*) return 1 ;; esac
  [ -z "$b" ] && return 0
  printf '%s' "$b" | base64 -d 2>/dev/null || printf '%s' "$b" | base64 -D 2>/dev/null
}

line=${SSH_ORIGINAL_COMMAND:-$*}
# The client sends the same text whichever key it holds: under the session key
# the forced command brings it here, and under the user's key the login shell
# runs this file with it. Only that exact prefix is taken off.
case "$line" in "bash ~/.maestro-drive/dispatch.sh "*) line=${line#"bash ~/.maestro-drive/dispatch.sh "} ;; esac
case "$line" in *[!A-Za-z0-9+/=.\ _-]*) _refuse "not a toolkit request: $(printf '%s' "$line" | cut -c1-120)" ;; esac
# shellcheck disable=SC2206
read -r -a tok <<< "$line"
[ "${#tok[@]}" -ge 4 ] && [ "${tok[0]}" = md1 ] ||
  _refuse "not a toolkit request: $(printf '%s' "$line" | cut -c1-120)"
ver=${tok[1]}; verb=${tok[3]}
case "$ver" in dev|[0-9]*.[0-9]*.[0-9]*) ;; *) _refuse "bad version: $ver" ;; esac
case "$ver" in *[!0-9.a-z]*) _refuse "bad version: $ver" ;; esac
case "$verb" in *[!a-z0-9-]*|"") _refuse "bad verb: $verb" ;; esac
ctx=$(_dec "${tok[2]}") || _refuse "bad context"
args=()
for t in "${tok[@]:4}"; do
  v=$(_dec "$t") || _refuse "bad argument to $verb"
  args+=("$v")
done
CODE="$MD_HOME/code/$ver"

if [ "$verb" = install-release ]; then
  [ "$ver" != dev ] || _refuse "dev code is installed with the user's key (install.sh --dev), not by a session"
  [ -r "$CODE/remote/verbs.sh" ] && { echo "maestro-drive $ver is already on the Mac"; exit 0; }
  mkdir -p "$MD_HOME/code" || exit 1
  T=$(mktemp -d "$MD_HOME/code/.in.XXXXXX") || exit 1
  url="https://github.com/$REPO_SLUG/releases/download/v$ver/maestro-drive.tar.gz"
  if ! curl -fsSL -m 120 "$url" -o "$T/r.tgz"; then
    rm -rf "$T"; echo "install-release: could not download $url" >&2; _log "install-release $ver: download failed"; exit 1
  fi
  # The release tarball holds maestro-drive/skill/... (release.yml's prefix).
  S="$T/maestro-drive/skill"
  if ! tar -xzf "$T/r.tgz" -C "$T" maestro-drive/skill/remote maestro-drive/skill/runners 2>/dev/null || [ ! -r "$S/remote/verbs.sh" ]; then
    rm -rf "$T"; echo "install-release: $ver has no dispatcher verbs (a release from before item 183)" >&2; _log "install-release $ver: no verbs"; exit 1
  fi
  rm -rf "$CODE.old"; [ -d "$CODE" ] && mv "$CODE" "$CODE.old"
  mkdir -p "$CODE" && mv "$S/remote" "$S/runners" "$CODE/" && rm -rf "$T" "$CODE.old" || exit 1
  _log "install-release $ver: installed"
  echo "maestro-drive $ver installed on the Mac"
  exit 0
fi

[ -r "$CODE/remote/verbs.sh" ] || {
  echo "maestro-drive dispatcher: version $ver is not installed on the Mac" >&2
  _log "missing $ver: $verb"; exit 3; }

# The context: the project's checkout on the Mac and where its JDK and Maestro
# are, from the project's conf. Each must be an existing directory, named by an
# absolute path, outside the scratch and code folders.
REPO=; RJAVA=; RMAESTRO=; BY=
while IFS= read -r kv; do
  [ -n "$kv" ] || continue
  k=${kv%%=*}; v=${kv#*=}
  # BY: the session's label identity, which the device-acting verbs compare
  # with a device's label (items 112, 183). Text, not a path.
  [ "$k" = BY ] && { BY=$v; continue; }
  case "$k" in REPO|RJAVA|RMAESTRO) ;; *) _refuse "bad context key: $k" ;; esac
  [ -z "$v" ] && continue
  case "$v" in /*) ;; *) _refuse "$k is not an absolute path" ;; esac
  case "/$v/" in */../*|*/./*) _refuse "$k has . or .. in it" ;; esac
  case "$v/" in /tmp/*|/private/tmp/*|"$MD_HOME"/*) _refuse "$k is under a scratch or code folder" ;; esac
  # A conf naming a checkout that is not there leaves it unset: the verbs that
  # need it say so, and the rest (labels, drivers, screenshots) still work.
  [ -d "$v" ] || continue
  eval "$k=\$v"
done <<< "$ctx"

_log "$ver $verb"
export MD_VIA=ssh MD_VERSION="$ver" RDIR="${MD_RDIR:-/tmp/maestro-mac}" \
  RHELP="$CODE/remote" RMODS="$CODE/runners" REPO RJAVA RMAESTRO BY
mkdir -p "$RDIR" 2>/dev/null
# ${a[@]+...}: the Mac's bash 3.2 calls an empty array unbound under set -u.
exec bash "$CODE/remote/verbs.sh" "$verb" ${args[@]+"${args[@]}"}
