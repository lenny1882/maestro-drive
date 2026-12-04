#!/bin/bash
# Edit a journey file, loudly.
#
# Before this script, the only way to change a journey was `s.replace(old, new)`
# typed into a heredoc, and **a replace whose `old` does not match rewrites the
# file byte-identical and reports success**. A failed edit is then
# indistinguishable from an edit that did not help — and the next thing anybody
# does is re-run the journey and read the result as a fact about the app.
#
# Measured: five inline python edits to two journeys in eleven minutes,
# including a revert, every one of them silent on a miss. Item
# 49's "repair the journey in place" is the right rule; this is the mechanism it
# was missing (BACKLOG item 83).
#
#   journey.sh edit <file> --replace-once <old> <new> [--dry]
#   journey.sh edit <file> --replace-once --old-file <f> --new-file <f> [--dry]
#   journey.sh show <file>
#   journey.sh new <name> <start-pattern>   write drafts/<name>.journey (item 191)
#   journey.sh draft <name>                 copy a promoted journey into drafts/ to repair it
#   journey.sh status                       each journey's kind and last result
#   journey.sh export <name>                write maestro/flows/<name>.yaml (item 100)
#   journey.sh sweep [file]                 run the chains in maestro/journeys/sweep.chains (item 195)
#
# A draft is a journey under drafts/ in the journey directory. A failed draft
# does not lock the session (item 181's lock); a promoted journey's failure
# does. Only the user promotes a draft, with bin/promote.sh, which runs it on
# the build they confirmed and moves it out of drafts/ when it passes in full.
#
# A bare name resolves in the project's journey directory, the same as
# `driver.sh script`.
set -uo pipefail
# shellcheck disable=SC1091
. "$(dirname "$0")/config.sh" || exit 1

_resolve_file() {  # a bare name means the project's journey directory
  local f=$1
  [ -r "$f" ] && { echo "$f"; return 0; }
  [ -r "$JOURNEY_DIR/$f" ] && { echo "$JOURNEY_DIR/$f"; return 0; }
  echo "journey: no such journey — $f" >&2
  echo "  looked in .  and  $JOURNEY_DIR" >&2
  return 1
}

_edit() {
  local file="" old="" new="" dry=0 oldf="" newf=""
  file=$(_resolve_file "${1:?usage: $0 edit <file> --replace-once <old> <new>}") || return 1
  shift
  [ "${1:-}" = "--replace-once" ] || {
    echo "journey: edit takes --replace-once (the only mode there is, deliberately)" >&2
    return 2; }
  shift
  while [ $# -gt 0 ]; do
    case "$1" in
      --old-file) oldf=$2; shift 2 ;;
      --new-file) newf=$2; shift 2 ;;
      --dry)      dry=1; shift ;;
      *) if [ -z "$old" ] && [ -z "$oldf" ]; then old=$1
         elif [ -z "$new" ] && [ -z "$newf" ]; then new=$1
         else echo "journey: unexpected argument '$1'" >&2; return 2
         fi; shift ;;
    esac
  done
  [ -n "$oldf" ] && { old=$(cat "$oldf") || return 1; }
  [ -n "$newf" ] && { new=$(cat "$newf") || return 1; }
  [ -n "$old" ] || { echo "journey: nothing to replace" >&2; return 2; }

  FILE="$file" OLD="$old" NEW="$new" DRY="$dry" python3 - <<'PY'
import difflib, os, sys

path, old, new = os.environ["FILE"], os.environ["OLD"], os.environ["NEW"]
dry = os.environ["DRY"] == "1"
src = open(path).read()
n = src.count(old)

# The whole point of this script. Exit 3 on absent, 4 on ambiguous — never 0
# with the file untouched, which is what the heredoc idiom did.
if n == 0:
    print("journey: that text is not in %s" % path, file=sys.stderr)
    print("  Nothing was written. The edit did NOT happen.", file=sys.stderr)
    # Name the nearest thing in the file, because the usual cause is whitespace
    # or a line that has already been changed by an earlier edit.
    want = old.splitlines()
    if want:
        best = difflib.get_close_matches(want[0], src.splitlines(), n=1, cutoff=0.5)
        if best:
            # Delimited and unstripped: the usual cause of a miss is trailing
            # whitespace or an indent, and printing both sides stripped hides
            # exactly the difference being diagnosed.
            print("  The closest line in the file is:", file=sys.stderr)
            print("    wanted: [%s]" % want[0], file=sys.stderr)
            print("    found:  [%s]" % best[0], file=sys.stderr)
            if want[0].strip() == best[0].strip():
                print("    They differ only in whitespace.", file=sys.stderr)
    sys.exit(3)
if n > 1:
    print("journey: that text appears %d times in %s" % (n, path), file=sys.stderr)
    print("  Nothing was written. Include enough surrounding lines to be unique.",
          file=sys.stderr)
    sys.exit(4)

out = src.replace(old, new, 1)
diff = difflib.unified_diff(src.splitlines(True), out.splitlines(True),
                            "a/" + os.path.basename(path), "b/" + os.path.basename(path))
sys.stdout.writelines(diff)
if dry:
    print("\n(--dry: nothing written)")
    sys.exit(0)
open(path, "w").write(out)
print("\nwrote %s" % path)
PY
}

_name() {  # a draft's name: letters, digits, dot, dash, underscore
  local n=${1%.journey}
  printf '%s' "$n" | grep -qE '^[A-Za-z0-9][A-Za-z0-9._-]*$' || {
    echo "journey: '$1' is not a journey name (letters, digits, . _ - only)" >&2; return 1; }
  printf '%s' "$n"
}

_new() {  # _new <name> <start-pattern>
  local n pat=${2:-}
  n=$(_name "${1:?usage: $0 new <name> <start-pattern>}") || return 2
  [ -n "$pat" ] || { echo "usage: $0 new <name> <start-pattern> — a journey states the screen it starts on" >&2; return 2; }
  [ -e "$JOURNEY_DIR/$n.journey" ] && {
    echo "journey: $n.journey is already a journey. To change it: $0 draft $n" >&2; return 1; }
  [ -e "$JOURNEY_DIR/drafts/$n.journey" ] && {
    echo "journey: drafts/$n.journey exists already; change it with $0 edit drafts/$n.journey" >&2; return 1; }
  mkdir -p "$JOURNEY_DIR/drafts" || return 1
  {
    echo "# $n — draft, written $(date +%Y-%m-%d). Starts on: $pat"
    echo "# A promoted journey is included by its bare name: include 00-login.journey"
    printf 'expect "%s"\n' "$pat"
  } > "$JOURNEY_DIR/drafts/$n.journey" || return 1
  echo "wrote $JOURNEY_DIR/drafts/$n.journey"
  echo "  run it: driver.sh script drafts/$n.journey — a failed draft does not lock the session."
  echo "  When it passes in full, ask the user to promote it: bin/promote.sh $n"
}

_draft() {  # _draft <name>: copy a promoted journey into drafts/ for repair
  local n
  n=$(_name "${1:?usage: $0 draft <name>}") || return 2
  [ -r "$JOURNEY_DIR/$n.journey" ] || { echo "journey: no journey $n.journey in $JOURNEY_DIR" >&2; return 1; }
  [ -e "$JOURNEY_DIR/drafts/$n.journey" ] && { echo "journey: drafts/$n.journey exists already" >&2; return 1; }
  mkdir -p "$JOURNEY_DIR/drafts" && cp "$JOURNEY_DIR/$n.journey" "$JOURNEY_DIR/drafts/$n.journey" || return 1
  echo "copied to $JOURNEY_DIR/drafts/$n.journey; once it passes, the user promotes it with: bin/promote.sh $n --replace"
}

_export() {  # _export <name>: a promoted journey as a Maestro flow (BACKLOG item 100)
  local n fc rc out
  n=$(_name "${1:?usage: $0 export <name>}") || return 2
  # Whether the app's frames need correcting is the framework module's answer
  # (`frame-correction`, item 188); MD_FRAME_CORRECTION, as driver.sh exports
  # it, stands in for asking. A call that fails says nothing, so the export
  # refuses rather than guess.
  fc=${MD_FRAME_CORRECTION:-}
  if [ -z "$fc" ]; then
    # shellcheck disable=SC1091
    . "$(dirname "$0")/lib.sh" || return 1
    _mac framework "${RUNNER:-flutter}" frame-correction "$REPO" </dev/null; rc=$?
    case "$rc" in
      0) fc=1 ;;
      1|2) fc=0 ;;
      *) echo "journey: could not ask the ${RUNNER:-flutter} module whether frames need correcting (exit $rc); nothing was written." >&2
         return 1 ;;
    esac
  fi
  out="${FLOW_DIR:-$PROJECT_DIR/maestro/flows}/$n.yaml"
  python3 "$(dirname "$0")/export-flow.py" "$JOURNEY_DIR" "$n" "${APP_ID:?APP_ID is not set}" \
    --frame-correction "$fc" --out "$out"
}

# The sweep (BACKLOG item 195): after a new build, run every chain once so each
# journey's result is on that build. The session runs it. A chains file:
#
#   set STORE=1927 - Hugoboss London Store     a default; the environment wins
#   chain signed-in                            a new chain
#     start SETTINGS.*Tab 30                   relaunch, then wait for this screen
#     run 12-nav-tab TAB='MY REQUEST.*Tab'     one hop, with its own values
#     run 14-basket-empty
#
# Each hop is its own `driver.sh script` call, so each journey gets its own
# result in the record. A failure ends its chain (the rest are reported not run)
# and the next chain still runs, from its own relaunch. Under the sweep
# driver.sh leaves no lock marker: a sweep replays journeys and nothing else, so
# its failures are reported, not locked on. The journeys-first hook refuses
# MD_SWEEP anywhere else.
_sweep() {  # _sweep [file]
  local f=${1:-$JOURNEY_DIR/sweep.chains} D parsed
  D="$(dirname "$0")/driver.sh"
  [ -r "$f" ] || { echo "journey: no sweep file $f" >&2; return 2; }
  parsed=$(python3 "$(dirname "$0")/sweepfile.py" "$f") || return 2

  local preset passed=0 failed=0 notrun=0 chain="" dead="" pending="" line k v j
  local -a a
  # A variable already in the environment is the caller's override and wins over
  # a `set` line, except the ones every login has: USER is the login name, not
  # the app user a chains file means by it.
  preset=" $(compgen -e | grep -vxE 'USER|LOGNAME|USERNAME' | tr '\n' ' ') "
  _sweep_close() {
    if [ -n "$pending" ]; then
      echo "  not run after $dead: ${pending# }"
      notrun=$((notrun + $(wc -w <<< "$pending")))
    fi
    pending=""; dead=""
  }
  # The instructions come in on descriptor 3 and every driver.sh call gets
  # /dev/null: driver.sh reads stdin (ssh does), so given the instructions it
  # swallows the rest of the file after the first call, and given the session's
  # stdin it waits on it.
  # A chain starts from a fresh app: kill, then launch. On a phone a debug build
  # is launched under lldb by the ios-device module (item 196), so this is the
  # same on every platform.
  _sweep_relaunch() {
    bash "$D" kill </dev/null >/dev/null 2>&1; bash "$D" launch </dev/null >/dev/null 2>&1
  }
  # A run line's values expand ${VAR} from the set lines and the environment,
  # so seeded ids are named once (REQ_ID=${REQ_A}) and a later sweep passes new
  # ones in. Nothing else expands: no $VAR, no commands. An unset one fails the
  # run rather than typing an empty value into the app.
  _sweep_vals() {
    local x k v n first=1 out=""
    for x in "$@"; do
      k=${x%%=*}; v=${x#*=}; n=""
      local done_v=""
      while [[ $v =~ ^([^$]*)\$\{([A-Za-z_][A-Za-z0-9_]*)\}(.*)$ ]]; do
        n=${BASH_REMATCH[2]}
        if [ -z "${!n+set}" ]; then echo "journey: sweep: \${$n} is not set, in $x" >&2; return 1; fi
        done_v+="${BASH_REMATCH[1]}${!n}"; v=${BASH_REMATCH[3]}
      done
      [ $first = 1 ] || out+=$'\x1f'; first=0
      out+="$k=$done_v$v"
    done
    printf '%s' "$out"
  }
  while IFS= read -r line <&3; do
    [ -n "$line" ] || continue
    IFS=$'\x1f' read -r -a a <<< "$line"
    case "${a[0]}" in
      set)   k=${a[1]%%=*}; v=${a[1]#*=}
             case "$preset" in *" $k "*) ;; *) export "$k=$v" ;; esac ;;
      chain) _sweep_close; chain=${a[1]}; echo "== chain $chain" ;;
      start) _sweep_relaunch
             if ! bash "$D" expect "${a[1]}" "${a[2]:-30}" </dev/null >/dev/null 2>&1; then
               echo "chain $chain: not run, the start screen ${a[1]} is not showing"
               dead="the start screen was missing"
             fi ;;
      run)   j=${a[1]%.journey}
             if [ -n "$dead" ]; then pending="$pending $j"; continue; fi
             if ! vals=$(_sweep_vals "${a[@]:2}"); then
               echo "  FAILED  $j"; failed=$((failed + 1)); dead="$j.journey failed"; continue
             fi
             local -a kv=()
             [ -n "$vals" ] && IFS=$'\x1f' read -r -a kv <<< "$vals"
             if env MD_SWEEP=1 ${kv[@]+"${kv[@]}"} bash "$D" script "$j.journey" </dev/null; then
               echo "  ok      $j"; passed=$((passed + 1))
             else
               echo "  FAILED  $j"; failed=$((failed + 1)); dead="$j.journey failed"
             fi ;;
    esac
  done 3<<< "$parsed"
  _sweep_close
  echo "sweep: $passed passed, $failed failed, $notrun not run"
  python3 "$(dirname "$0")/journeyrec.py" status "$JOURNEY_DIR" "${APP_ID:-}"
  [ "$failed" -eq 0 ]
}

case "${1:-}" in
  edit) shift; _edit "$@" ;;
  sweep) shift; _sweep "$@" ;;
  export) shift; _export "$@" ;;
  new)  shift; _new "$@" ;;
  draft) shift; _draft "$@" ;;
  status) python3 "$(dirname "$0")/journeyrec.py" status "$JOURNEY_DIR" "${APP_ID:-}" ;;
  show) f=$(_resolve_file "${2:?usage: $0 show <file>}") || exit 1; grep -vE '^\s*(#|$)' "$f" ;;
  *) echo "usage: $0 edit <file> --replace-once <old> <new> [--dry]" >&2
     echo "       $0 edit <file> --replace-once --old-file <f> --new-file <f> [--dry]" >&2
     echo "       $0 show <file>" >&2
     echo "       $0 new <name> <start-pattern> | draft <name> | status | export <name> | sweep [file]" >&2
     echo "  A replace that does not match exits non-zero and writes nothing —" >&2
     echo "  which is the whole reason this exists (BACKLOG item 83)." >&2
     exit 2 ;;
esac
