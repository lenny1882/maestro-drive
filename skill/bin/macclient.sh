#!/bin/bash
# The dispatcher's client (BACKLOG item 183), sourced by bin/lib.sh and by
# bin/init.sh, which runs before there is a conf for lib.sh to read.
#
# A request is `md1 <version> <context> <verb> <args>`, every value
# base64-encoded, sent to remote/dispatch.sh: under the session key
# ($MD_SESSION_KEY) that is the only thing the key can run, and under the
# user's own key the same text runs the same file.
#
# The version is this checkout's (`dev`) or the installed release's. A release
# not yet on the Mac is installed there by the dispatcher, from GitHub, the
# first time; `dev` code goes there only by install.sh --dev, with the user's
# key, and a session is told so.
: "${MD_SESSION_KEY:=$HOME/.ssh/maestro_session}"
_MD_SKILL=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
_md_version() {
  if [ -n "${MD_CODE_VERSION:-}" ]; then printf '%s' "$MD_CODE_VERSION"
  elif [ -e "$_MD_SKILL/../.git" ]; then printf dev
  else tr -d ' \n' < "$_MD_SKILL/../VERSION" 2>/dev/null || printf dev
  fi
}
_md_tok() { printf 'a%s' "$(printf '%s' "$1" | base64 | tr -d '\n')"; }
_md_line() {  # _md_line <verb> [<arg>...]
  local l a
  l="md1 $(_md_version) $(_md_tok "$(printf 'REPO=%s\nRJAVA=%s\nRMAESTRO=%s' "${REPO:-}" "${RJAVA:-}" "${RMAESTRO:-}")") $1"
  shift
  for a in "$@"; do l="$l $(_md_tok "$a")"; done
  printf 'bash ~/.maestro-drive/dispatch.sh %s' "$l"
}
_sq() { printf "'%s'" "$(printf '%s' "$1" | sed "s/'/'\\\\''/g")"; }
_mac_send() {  # _mac_send <alias> <request>: one request, by the session key when there is one
  local k=()
  # With the session key, only the session key: not the ssh config's identity
  # file, not a key the user's agent holds.
  [ -r "$MD_SESSION_KEY" ] && k=(-i "$MD_SESSION_KEY" -o IdentitiesOnly=yes -o IdentityAgent=none)
  timeout "${TMO:-60}" ssh ${k[@]+"${k[@]}"} "${SSH_OPTS[@]}" "$1" "$2"
}

# _mac_at <alias> <verb> [<arg>...]: one verb on that alias. Exit 3 from the
# dispatcher is a version not on the Mac: a release is installed there from
# GitHub and the verb asked again; `dev` is named, since only the user's key
# installs it. stdin goes to the first request only.
_mac_at() {
  local host=$1 line rc; shift
  line=$(_md_line "$@")
  _mac_send "$host" "$line"; rc=$?
  [ "$rc" = 3 ] || return "$rc"
  if [ "$(_md_version)" = dev ]; then
    echo "maestro-drive: this checkout's Mac-side code is not on the Mac. It goes there only with" >&2
    echo "  the user's own key, for testing:  ! $_MD_SKILL/bin/install.sh --dev" >&2
    return 3
  fi
  echo "maestro-drive: release $(_md_version) is not on the Mac yet — installing it there from GitHub" >&2
  TMO=300 _mac_send "$host" "$(_md_line install-release)" </dev/null >&2 || return 1
  _mac_send "$host" "$line"
}
