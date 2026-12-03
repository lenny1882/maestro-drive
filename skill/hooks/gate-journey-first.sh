#!/bin/bash
# PreToolUse hook (matcher: Bash) — Claude's Bash calls drive the app only
# through journey files (BACKLOG items 180 and 184). The rules are in
# gate-journey-first.py beside this file; this wrapper only fails closed when
# python3 is missing.
#
# Why. Read across eleven sessions that drove an app, nine walked screens step
# by step that an existing journey covered, six tapped raw coordinates, and the
# old version of this hook (block once per session, then pass) was got past by
# running the blocked command again. A rule a session reads is dropped at the
# first unexpected screen; a refusal is not.
#
# Why here and not in driver.sh. The hook sees only Claude's own Bash calls.
# driver.sh keeps every verb for the journeys that call them and for this
# repo's test suite, so there is no override for a session to set.
#
# Refused, every time:
#   - an action verb on driver.sh's command line (tap, tapon, type, text <s>,
#     key, button, erase, clear, scrollto, swipe, orient, launch, kill,
#     clearstate, dismiss) and `driver.sh script --steps`;
#   - `driver.sh script` on a journey in a temp directory or outside the project;
#   - literal coordinates after tap/swipe in a command that mentions driver.sh;
#   - any of those inside a script file the command runs, from a temp directory
#     or the project;
#   - curl, wget, nc or an HTTP library aimed at the driver port (22087) or a
#     relay port (9101-9199);
#   - `maestro test`, `record`, `studio` or `cloud` outside flow.sh, and flow.sh
#     on stdin or on a flow journey.sh export did not write (item 192).
# Never refused: reading the screen (tree, nodes, find, point, rows, shot,
# hierarchy, expect, app), journeys in the project, and journey.sh edit.
#
# Ships with the skill: install.sh puts it at
# ~/.claude/skills/maestro-drive/hooks/gate-journey-first.sh, which the
# settings.json PreToolUse entry (reference/setup.md § 5) points at.

input=$(cat)

# Out of scope without parsing anything: no driver.sh, no driver or relay port.
printf '%s' "$input" | grep -Eq 'driver\.sh|:22087|[^0-9]22087[^0-9]|:91[0-9][0-9]([^0-9]|$)|\.(sh|bash|py)|maestro' || exit 0

PY=$(command -v python3)
if [ -z "$PY" ]; then
  echo "Blocked: python3 is missing, so this hook cannot read the command, and it" >&2
  echo "mentions driver.sh or a driver port. Refused rather than passed." >&2
  exit 2
fi

printf '%s' "$input" | "$PY" "$(dirname "$0")/gate-journey-first.py"
