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
# Who is asking: the session's label identity, from lib.sh's _label_by (items
# 112, 183). The Mac refuses a device-acting verb on a device another BY holds.
_md_by() { if type _label_by >/dev/null 2>&1; then _label_by; fi; }
_md_line() {  # _md_line <verb> [<arg>...]
  local l a
  l="md1 $(_md_version) $(_md_tok "$(printf 'REPO=%s\nRJAVA=%s\nRMAESTRO=%s\nBY=%s' "${REPO:-}" "${RJAVA:-}" "${RMAESTRO:-}" "$(_md_by)")") $1"
  shift
  for a in "$@"; do l="$l $(_md_tok "$a")"; done
  printf 'bash ~/.maestro-drive/dispatch.sh %s' "$l"
}
_sq() { printf "'%s'" "$(printf '%s' "$1" | sed "s/'/'\\\\''/g")"; }
# _md_ssh <alias>: sets MD_SSH (options) and MD_SSH_HOST for reaching the Mac
# with the session key and nothing else. The ssh config is not read (-F
# /dev/null), because its IdentityFile line names the user's own key and ssh
# offers that whatever -i says; the host, user, port, proxy and known-hosts
# settings are taken from `ssh -G <alias>` instead. No agent either: a key the
# user's agent holds would be offered too.
_md_ssh() {
  local g v
  g=$(ssh -G "$1" 2>/dev/null) || return 1
  MD_SSH_HOST=$(sed -n 's/^hostname //p' <<< "$g" | head -1)
  [ -n "$MD_SSH_HOST" ] || return 1
  MD_SSH=(-F /dev/null -i "$MD_SESSION_KEY" -o IdentitiesOnly=yes -o IdentityAgent=none)
  v=$(sed -n 's/^port //p' <<< "$g" | head -1);  [ -n "$v" ] && MD_SSH+=(-p "$v")
  v=$(sed -n 's/^user //p' <<< "$g" | head -1);  [ -n "$v" ] && MD_SSH+=(-l "$v")
  v=$(sed -n 's/^proxycommand //p' <<< "$g" | head -1); [ -n "$v" ] && [ "$v" != none ] && MD_SSH+=(-o "ProxyCommand=$v")
  v=$(sed -n 's/^proxyjump //p' <<< "$g" | head -1); [ -n "$v" ] && [ "$v" != none ] && MD_SSH+=(-J "$v")
  v=$(sed -n 's/^hostkeyalias //p' <<< "$g" | head -1); [ -n "$v" ] && MD_SSH+=(-o "HostKeyAlias=$v")
  v=$(sed -n 's/^userknownhostsfile //p' <<< "$g" | head -1); [ -n "$v" ] && MD_SSH+=(-o "UserKnownHostsFile=$v")
  return 0
}
_mac_send() {  # _mac_send <alias> <request>: one request, by the session key when there is one
  if [ -r "$MD_SESSION_KEY" ]; then
    _md_ssh "$1" || { echo "maestro-drive: ssh -G $1 gave no host name" >&2; return 255; }
    timeout "${TMO:-60}" ssh "${MD_SSH[@]}" "${SSH_OPTS[@]}" "$MD_SSH_HOST" "$2"
  else
    timeout "${TMO:-60}" ssh "${SSH_OPTS[@]}" "$1" "$2"
  fi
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
