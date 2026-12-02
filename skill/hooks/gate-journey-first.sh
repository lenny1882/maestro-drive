#!/bin/bash
# PreToolUse hook (matcher: Bash) — refuses every Bash call that drives the app
# by raw coordinates or straight at the driver's port (BACKLOG item 184).
#
# Why. Hand-walking a screen the project already has a journey for is the most
# expensive habit in this workflow and the most repeated. This hook used to
# block the first such call in a session and then get out of the way; the
# blocked command was simply run again. Read across eleven sessions that drove
# an app, the second attempt went through in five, and one session made 82 raw
# coordinate calls after its single block. An override the caller controls is
# not a block, so there is none.
#
# What it refuses, every time:
#
#   - a command that mentions `driver.sh` and carries a `tap` or `swipe` verb
#     followed by literal numbers — `driver.sh tap 293 325`, `$D tap 179 481`,
#     and the same inside a `--steps '…'` string, since the regex reads the whole
#     command text;
#   - the same inside a script file the command runs, when that file lives in a
#     temporary directory ($TMPDIR, /tmp): writing the taps to a file first is
#     the same call;
#   - any command that names the driver's port (22087) or a relay port
#     (9101–9199) — `curl` straight at the runner skips the resolver and every
#     check driver.sh makes.
#
# What it does not refuse: `tapon` and every other verb that resolves by label;
# `driver.sh script <file>.journey`, because a journey is where a raw tap on a
# node the tree cannot reach (the iPad nav rail, item 26) belongs — written
# down, kept and replayed; and `journey.sh edit`, which rewrites a journey's
# lines and may be removing a coordinate.
#
# Fails closed. With no python3 it cannot read the payload, and a command that
# mentions driver.sh or a driver port is refused rather than passed.
#
# Ships with the skill: install.sh puts it at
# ~/.claude/skills/maestro-drive/hooks/gate-journey-first.sh, which the
# settings.json PreToolUse entry (reference/setup.md § 5) points at.

input=$(cat)

# Out of scope without parsing anything: no driver.sh, no driver or relay port.
printf '%s' "$input" | grep -Eq 'driver\.sh|:22087|[^0-9]22087[^0-9]|:91[0-9][0-9]([^0-9]|$)|\.(sh|bash|py)' || exit 0

PY=$(command -v python3)
if [ -z "$PY" ]; then
  echo "Blocked: python3 is missing, so this hook cannot read the command, and it" >&2
  echo "mentions driver.sh or a driver port. Refused rather than passed." >&2
  exit 2
fi

printf '%s' "$input" | "$PY" -c '
import json, os, re, shlex, sys

try:
    cmd = json.load(sys.stdin).get("tool_input", {}).get("command", "") or ""
except Exception:
    print("Blocked: the hook could not read the tool call.", file=sys.stderr)
    sys.exit(2)

COORDS = re.compile(r"(^|[^A-Za-z0-9_.-])(tap|swipe)(\s+--[a-z]+)*\s+-?[0-9]+(\.[0-9]+)?\s+-?[0-9]+")
PORTS = re.compile(r"(:|\b)(22087|91[0-9][0-9])\b")

def temp_scripts(text):
    roots = [os.path.realpath(p) for p in (os.environ.get("TMPDIR"), "/tmp") if p]
    try:
        words = shlex.split(text, posix=True)
    except ValueError:
        words = text.split()
    for w in words:
        for piece in re.split(r"[;&|<>()]", w):
            p = os.path.realpath(os.path.expanduser(os.path.expandvars(piece)))
            if not any(p == r or p.startswith(r + os.sep) for r in roots):
                continue
            if p.endswith(".journey") or not os.path.isfile(p):
                continue
            try:
                if os.path.getsize(p) > 512 * 1024:
                    continue
                with open(p, errors="replace") as f:
                    yield p, f.read()
            except OSError:
                continue

def why(text, where):
    if "driver.sh" in text and COORDS.search(text):
        return "%s taps or swipes literal coordinates through driver.sh" % where
    if PORTS.search(text) and re.search(r"\b(curl|wget|nc|http|urllib|requests|socket)\b", text):
        return "%s talks to the driver or relay port directly" % where
    return None

if re.search(r"\bjourney\.sh\s+edit\b", cmd) and "driver.sh" not in cmd:
    sys.exit(0)

reason = why(cmd, "this command")
if not reason:
    for path, body in temp_scripts(cmd):
        reason = why(body, "the script " + path)
        if reason:
            break
if not reason:
    sys.exit(0)

sys.stderr.write("""Blocked: %s.

The unit of work is a journey file, not a driver call, and this hook refuses
the call every time; running it again will not get through.

  1. ls the project'"'"'s journey directory (maestro/journeys/, or $JOURNEY_DIR).
     Each journey'"'"'s header names the screen it starts on.
  2. If one starts here, run it:  driver.sh script a.journey b.journey
  3. If none fits, write one and run it. A node the tree genuinely cannot reach
     (the iPad nav rail) gets its raw tap as a line in that journey file.
  4. If the resolver refuses a point that looks right, that is a toolkit fault:
     stop and tell the user what was refused.
""" % reason)
sys.exit(2)
'
