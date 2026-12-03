#!/bin/bash
#
# For real Maestro flows on a chosen device. The MCP `run` tool is ~4.3s for a
# two-action flow against ~10.8s here, but one MCP session stays on the first
# device it reached and ignores later device ids, whereas --device here works.
#
# Either way it costs that device its driver. Measured: Maestro
# terminates the runner for the device it was given when the command finishes,
# whether the command worked or not, so a bin/drivers.sh layout loses that one
# entry — and only that one; other devices keep their ports. The next
# bin/driver.sh call for that device says so. For driving, prefer bin/driver.sh.
#
# Run a Maestro flow and read the resulting state in ONE round trip.
#
#   ./flow.sh <<'YAML'          # flow on stdin
#   - tapOn: "SEARCH.*"
#   - inputText: "5012345678900"
#   YAML
#
#   ./flow.sh -f signin.yaml -e STORE="42 - ..." -e PIN=1234
#   ./flow.sh -q <<<'- tapOn: "Back"'      # flow output only, no hierarchy
#   ./flow.sh -s shot1 <<'YAML' ... YAML   # also fetch a screenshot
#
# Batch aggressively. Maestro pays its full startup (JVM ~2.5s, plus iOS driver
# connect — about 11s all in) on EVERY invocation, whether the flow has one step
# or thirty. One journey per call, not one tap per call.
#
# Assert inside the flow. Maestro reports COMPLETED for a tap that landed on
# nothing, so follow every screen change with assertVisible / assertNotVisible
# / extendedWaitUntil. A wrong assumption then fails inside the batch instead
# of three round trips later.
set -uo pipefail
. "$(dirname "$0")/lib.sh"

FILE=""; QUIET=0; SHOT=""; SETTLE=1; ENVS=()
while getopts "f:qs:d:e:" o; do
  case "$o" in
    f) FILE="$OPTARG" ;;
    q) QUIET=1 ;;
    s) SHOT="$OPTARG" ;;
    d) SETTLE="$OPTARG" ;;
    e) ENVS+=(-e "$OPTARG") ;;
    *) exit 2 ;;
  esac
done
shift $((OPTIND - 1))

# Project values from the conf reach a flow as -e, the same way they reach a
# journey through the environment — so a flow can say ${APP_PIN} rather than
# carry the value. Anything given with -e on the command line is appended after
# these, so an explicit one still wins.
_conf_envs=()
while read -r _v; do
  [ -n "$_v" ] && _conf_envs+=(-e "$_v=${!_v}")
done < <(_app_vars)
[ "${#_conf_envs[@]}" -gt 0 ] && ENVS=("${_conf_envs[@]}" ${ENVS[@]+"${ENVS[@]}"})

# Flow body: from -f, else from stdin. appId header is prepended for stdin
# flows so ad-hoc snippets stay to the point.
#
# READ BEFORE ANY ROUND TRIP. _dev makes an _ssh call, and _ssh forwards this
# process's stdin to the far side — so resolving the device first ate the flow
# and left `appId:` with no commands under it, which Maestro reports as
# "Commands Section Required" (measured over the bridge). ssh is
# laxer about this than the bridge is, which made it a latent bug rather than a
# harmless ordering.
if [ -n "$FILE" ]; then
  BODY=$(cat "$FILE")
else
  BODY="appId: $APP_ID
---
$(cat)"
fi

# In a Claude session a flow runs under the journey rules (BACKLOG item 192):
# only a flow `journey.sh export` wrote from a promoted journey, unchanged, for
# an app whose frames need no correcting, on the build the user confirmed. The
# framework is asked here, not read from the environment, so a session cannot
# answer for it. Outside a session (the user's terminal) any flow runs.
JFILE=""
if [ -n "${CLAUDE_CODE_SESSION_ID:-}" ]; then
  [ -n "$FILE" ] || { echo "flow: in a session flow.sh runs only an exported flow (-f maestro/flows/<name>.yaml, from journey.sh export). To explore a screen, write a draft journey: journey.sh new <name> '<start pattern>'." >&2; exit 2; }
  _ssh "sh '$FRAMEWORK_SH' frame-correction '$REPO'" </dev/null >/dev/null 2>&1; _fc_rc=$?
  case "$_fc_rc" in
    0) _fc=1 ;;
    1|2) _fc=0 ;;
    *) echo "flow: could not ask the ${RUNNER:-flutter} module whether frames need correcting (exit $_fc_rc)." >&2; exit 1 ;;
  esac
  JFILE=$(python3 "$(dirname "$0")/export-flow.py" verify "$FILE" "$JOURNEY_DIR" "$APP_ID" --frame-correction "$_fc") || exit 1
fi

d=$(_dev) || exit 1
_no_phone "$d" || exit 2

# The build gate (item 182), as driver.sh runs it before a journey.
if [ -n "${CLAUDE_CODE_SESSION_ID:-}" ]; then
  _ssh "sh '$PLATFORM_SH' installed-info '$d' '$APP_ID'" </dev/null 2>/dev/null \
    | python3 "$(dirname "$0")/buildgate.py" check "$APP_ID" "$d" || exit 6
fi

POST=""
[ "$QUIET" -eq 0 ] && POST="
sleep $SETTLE
echo '--- hierarchy ---'
maestro --device $d hierarchy > '$RDIR/hier.json' 2>/dev/null
python3 '$RHELP/hier.py' '$RDIR/hier.json'"

[ -n "$SHOT" ] && POST="$POST
echo '--- screenshot ---'
sh '$PLATFORM_SH' screenshot '$d' '$RDIR/$SHOT.png' && echo '$RDIR/$SHOT.png'"

# Body goes over stdin, so quotes and \$ in the YAML survive intact.
# The status is captured BEFORE the filter, not after it. `maestro test | grep
# | tail` returns tail's status, which is always 0, so a failed flow used to
# read as a passed one to anything checking the exit code — the failure text was
# in the output and the status said fine. Same shape as items 88 and 87's 1.3.
#
# $POST still runs on a failure: a screenshot of a flow that went wrong is worth
# more than one of a flow that did not.
printf '%s\n' "$BODY" | _ssh "cat > '$RDIR/flows/_adhoc.yaml'
maestro --device $d test ${ENVS[*]+\"${ENVS[*]}\"} '$RDIR/flows/_adhoc.yaml' > '$RDIR/flow.out' 2>&1
_rc=\$?
grep -vE '^\s*\$|Maestro Cloud|maestro cloud|Debug tests faster|^[│╭╰]' '$RDIR/flow.out' | tail -15
$POST
exit \$_rc"
# The flow's status, caught the moment it arrives. Everything below runs
# whatever it was — a screenshot of a flow that failed is the evidence — so
# without this the script would end on the `if` and exit 0 for a failed flow,
# which is the bug the remote `exit $_rc` above was meant to fix and did not.
# Measured: a flow asserting text that is on no screen returned 0.
rc=$?

# A failed exported flow is its journey failing: the same line and marker as
# driver.sh, so item 181's hook locks the session on it.
if [ "$rc" -ne 0 ] && [ -n "$JFILE" ]; then
  echo "journey: FAILED at $JFILE:0 — exported flow $FILE failed" >&2
  _fd="${TMPDIR:-/tmp}/maestro-drive-failed"
  mkdir -p "$_fd" 2>/dev/null && printf 'journey: FAILED at %s:0 — exported flow %s failed\n' "$JFILE" "$FILE" \
    > "$_fd/${CLAUDE_CODE_SESSION_ID:-nosession}.$$.flow" 2>/dev/null
fi

if [ -n "$SHOT" ]; then
  # Already a second connection before this change — a raw ssh of its own — so
  # scp costs nothing extra across ssh and saves the encode locally.
  _pull "$RDIR/$SHOT.png" "$LDIR/$SHOT.png" || exit 1
  echo "local: $LDIR/$SHOT.png"
fi

exit "$rc"
