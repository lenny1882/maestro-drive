#!/bin/bash
# What the MCP server cannot tell you, in one round trip.
#
# Simulators and their drivers are NOT listed here — `bin/drivers.sh` does that,
# and it reports which device is on which port. This covers the rest: repo
# state, whether the app is built and installed, whether a debug session is
# live, and where the VM service is.
set -uo pipefail
. "$(dirname "$0")/lib.sh"
d=$(_dev) || exit 1

# remote/appcheck.sh, gitstate.sh and upgradecheck.sh are in the version's
# code on the Mac, and the preflight verb runs them, in one round trip (items
# 87, 183).

# "Is a dev session live, and what is lost when it is not" is the framework's
# question, not this script's: React Native looks for Metro, a plain Xcode app
# has no such thing at all and loses nothing by it. Same for which tracked paths
# a build regenerates — a React Native checkout rewrites yarn.lock, a Gradle one
# rewrites neither of the files gitstate.sh knows about.
#
# Both now come from the framework runner, on the Mac, inside the same SSH call
# (BACKLOG item 87, runners/README.md call sites 1 and 2).
_helpers_ensure || exit 1

_mac preflight "${PLATFORM:-ios}" "${RUNNER:-flutter}" "$d" "${APP_ID:-}" "${BUILD_MARKER:-}" </dev/null
# The project's executable prior work, counted locally — journeys and flows live
# here, not on the Mac. Put in front of the one call everybody makes so a covered
# screen is replayed, not rediscovered (item 49).
_md=$(dirname "$JOURNEY_DIR")
_nj=$(ls -1 "$JOURNEY_DIR"/*.journey 2>/dev/null | wc -l | tr -d ' ')
_nf=$(ls -1 "$_md"/flows/*.yaml "$_md"/flows/*.yml 2>/dev/null | wc -l | tr -d ' ')
if [ -f "$_md/COVERAGE.md" ]; then _cov='COVERAGE.md present'; else _cov='no COVERAGE.md'; fi
echo; echo '== journeys / flows =='
echo "journeys $_nj files · flows $_nf files · $_cov"
if [ "$_nj" != 0 ] || [ "$_nf" != 0 ]; then
  echo '  a screen covered here is replayed, not rediscovered — the journey file is'
  echo "  the unit of work, not a driver call. ls $JOURNEY_DIR"
fi

# The app notes are read at the start of every session, so their SIZE is a fact
# about every session, not about the file. SKILL.md says they must stay short,
# and without a measurement one project's reached 1,302 lines / 169 KB — loaded
# cold into every session. Printed here rather than enforced: only a person can say which entries have
# been superseded.
_notes=${APP_NOTES:-}
if [ -n "$_notes" ] && [ -r "$_notes" ]; then
  _nl=$(wc -l < "$_notes" | tr -d ' ')
  _nk=$(( $(wc -c < "$_notes" | tr -d ' ') / 1024 ))
  echo; echo '== app notes =='
  printf 'app-notes.md  %s lines · %s KB\n' "$_nl" "$_nk"
  if [ "$_nl" -gt "${NOTES_WARN_LINES:-400}" ]; then
    echo "  past ${NOTES_WARN_LINES:-400} lines, and this is read at the start of every session."
    echo "  Move superseded and corrected-in-place entries out:  bin/notes.sh archive"
  fi
fi

# The build gate (item 182): what the user has confirmed for this device, and
# the command that confirms the installed build. In a Claude session no journey
# runs until the two match; the choice is the user's, so this says what to ask.
echo; echo '== build confirmed for driving? =='
python3 "$(dirname "$0")/buildgate.py" show "$APP_ID" "$d" | sed 's/^/  /'
echo "  In a Claude session, journeys run only on the build the user confirmed."
echo "  Ask the user which build to test. When their own message names it, record"
echo "  it with their words, verbatim (item 194):"
echo "    DEV=$d ~/.claude/skills/maestro-drive/bin/confirm-build.sh --said '<the user's words>'"

# Never blocks: a stale docs mirror is worth saying out loud, not stopping for.
echo; "$(dirname "$0")/docs-check.sh"
