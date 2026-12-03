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

# ../remote/appcheck.sh is sent as part of the command rather than scp'd, so
# this is still one round trip. base64 because it would otherwise be expanded
# by the local shell along with everything else in the string below — and
# without -w0, which macOS's base64 does not have.
AC=$(base64 < "$(dirname "$0")/../remote/appcheck.sh" | tr -d '\n')
GS=$(base64 < "$(dirname "$0")/../remote/gitstate.sh" | tr -d '\n')
UC=$(base64 < "$(dirname "$0")/../remote/upgradecheck.sh" | tr -d '\n')

# "Is a dev session live, and what is lost when it is not" is the framework's
# question, not this script's: React Native looks for Metro, a plain Xcode app
# has no such thing at all and loses nothing by it. Same for which tracked paths
# a build regenerates — a React Native checkout rewrites yarn.lock, a Gradle one
# rewrites neither of the files gitstate.sh knows about.
#
# Both now come from the framework runner, on the Mac, inside the same SSH call
# (BACKLOG item 87, runners/README.md call sites 1 and 2).
_helpers_ensure || exit 1
FW=$("$(dirname "$0")/runner.sh" rpath framework) || exit 1

_ssh "
if [ '${PLATFORM:-ios}' != android ]; then
  echo '== maestro upgrade =='
  printf '%s' '$UC' | base64 -d > '$RDIR/upgradecheck.sh' 2>/dev/null
  # Run with sh, do NOT source — same reason as gitstate.sh below.
  sh '$RDIR/upgradecheck.sh'
  echo
fi
# The framework's residue list, if it has one. Only an exit 0 overrides
# gitstate.sh's own default: a module that exits 2 has no opinion, and taking
# its empty output as 'nothing is residue' would quietly reclassify every lock
# file as somebody's work — which is the flat list this check exists to undo.
if _RG=\$(RDIR='$RDIR' sh '$FW' residue 2>/dev/null); then
  RESIDUE_GLOBS=\$_RG; export RESIDUE_GLOBS
fi
echo '== branch / working tree =='
printf '%s' '$GS' | base64 -d > '$RDIR/gitstate.sh' 2>/dev/null
# Run with sh, do NOT source: this shell is zsh, which neither word-splits an
# unquoted expansion nor globs an unquoted case pattern, and gitstate.sh needs
# both to tell a lock file from somebody's work. gitstate.sh says so at length.
sh '$RDIR/gitstate.sh' --run '$REPO'
echo; echo '== app installed on $d? =='
# What the platform can say about the installed app, and only what it CAN say.
# A simulator answers all four keys; a phone answers version and build and has
# neither a timestamp nor a readable bundle (item 87, F40).
sh '$PLATFORM_SH' installed-info '$d' '$APP_ID' > '$RDIR/appinfo' 2>/dev/null
C=\$(sed -n 's/^container=//p' '$RDIR/appinfo' | tail -1)
if [ -s '$RDIR/appinfo' ]; then sed 's/^/  /' '$RDIR/appinfo'
else echo '  not installed, or the platform cannot see it'
fi
echo; echo '== is that the code under test? =='
printf '%s' '$AC' | base64 -d > '$RDIR/appcheck.sh' 2>/dev/null
# Run with sh, do NOT source — same reason as gitstate.sh above.
# The fourth argument is what a build from this checkout WOULD produce, which is
# the only thing a device can be compared against.
BV=\$(RDIR='$RDIR' sh '$FW' version '$REPO' 2>/dev/null) || BV=
sh '$RDIR/appcheck.sh' --run '$RDIR/appinfo' '$REPO' '${BUILD_MARKER:-}' \"\$BV\"
echo; echo '== supported orientations =='
if [ -n \"\$C\" ]; then
  sh '$PLATFORM_SH' orientations \"\$C\" 2>&1
else
  echo 'app not installed — cannot read'
fi
echo; echo '== dev session =='
# The framework's question and the framework's answer, both. It prints the
# processes when one is live and what is lost when none is, and those are not the
# same sentence per framework: with no flutter run, driving is unaffected and
# only the inside-the-app reads go. With no Metro, a debug React Native build has
# no bundle to load and may not start at all. Opposite advice from the same empty
# result, which is why the text belongs to the module and not to this script.
#
# The heading is generic because the module's own output names what it looked
# for. An exit 2 — a framework with no dev session at all — is an answer, not a
# failure, so the status is not allowed to stop the rest of the report.
RDIR='$RDIR' sh '$FW' devsession 2>&1 || true
echo; echo '== debug endpoint =='
RDIR='$RDIR' sh '$FW' inspect '$d' '$RDIR/vmservice' 2>&1 | tail -1
"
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
