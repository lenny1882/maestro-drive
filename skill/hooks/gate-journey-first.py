#!/usr/bin/env python3
"""The decision half of gate-journey-first.sh. Reads a PreToolUse payload on
stdin; exits 0 to let the Bash call run and 2, with the reason on stderr, to
refuse it. See the shell wrapper for why this exists.

Refused, every time, with no override (BACKLOG items 180 and 184):

1. An action verb on `driver.sh`'s command line — tap, tapon, type, text <s>,
   key, button, erase, clear, scrollto, swipe, orient, launch, kill,
   clearstate, dismiss — and `driver.sh script --steps`. Driving happens only
   through journey files. Read-only verbs (tree, nodes, find, rows, point,
   hierarchy, shot, info, app, expect, settle, probe, watch, …) pass.
2. `driver.sh script <file>` where the file lives in a temp directory, or
   outside the project the call runs in. A journey in $TMPDIR is a `--steps`
   with extra typing; a journey in the project is kept and replayed.
3. Literal coordinates after `tap`/`swipe` in a command that mentions
   driver.sh, including inside a quoted string.
4. Any of the above inside a script file the command runs, when that file is in
   a temp directory or the project.
5. A command that names the driver port (22087) or a relay port (9101–9199)
   with curl, wget, nc or an HTTP library.
6. `maestro test`, `record`, `studio` or `cloud`, wherever the command runs it
   (directly, over ssh, in a quoted string), except in a command led by a
   reader (grep, rg, git, sed, awk, head, tail, cat, less). flow.sh is the only
   route to `maestro test` (item 192).
7. `flow.sh` with no `-f` (a flow on stdin), or with `-f` naming a flow whose
   first line is not `# exported from <name>.journey sha256 <hash>`. flow.sh
   checks the rest in a session: that the flow is exactly what exporting its
   promoted journey gives today, and the build gate.
8. `MD_SWEEP` anywhere: only `journey.sh sweep` sets it (item 195).

Not read: `.journey` files (a raw tap on a node the tree cannot reach belongs in
one), this toolkit's own files, and `journey.sh edit`.
"""
import json
import os
import re
import shlex
import sys

ACTION = {
    "tap", "tapon", "type", "key", "button", "erase", "clear", "scrollto",
    "swipe", "orient", "launch", "kill", "clearstate", "dismiss",
}
COORDS = re.compile(r"(^|[^A-Za-z0-9_.-])(tap|swipe)(\s+--[a-z]+)*\s+-?[0-9]+(\.[0-9]+)?\s+-?[0-9]+")
PORTS = re.compile(r"(:|\b)(22087|91[0-9][0-9])\b")
NETTOOL = re.compile(r"\b(curl|wget|nc|ncat|http|urllib|requests|socket|fetch)\b")
SEP = re.compile(r"^(;|&&|\|\||\||&|\(|\)|\{|\})$")
HERE = os.path.dirname(os.path.realpath(__file__))
TOOLKIT = os.path.dirname(HERE)          # the installed skill, or the repo's skill/


def temp_roots():
    # The hook's own environment comes from Claude Code, not from the Bash
    # command it is judging, so a session cannot set this; the test suite
    # does, to put its scratch project under /tmp.
    if os.environ.get("MD_HOOK_TEMP_ROOTS"):
        return [os.path.realpath(p) for p in os.environ["MD_HOOK_TEMP_ROOTS"].split(":") if p]
    roots = []
    for p in (os.environ.get("TMPDIR"), "/tmp", "/private/tmp", "/var/tmp"):
        if p:
            roots.append(os.path.realpath(p))
    return roots


def under(path, root):
    return path == root or path.startswith(root.rstrip(os.sep) + os.sep)


def words_of(text):
    """Shell words with separators split out, so `a;b` gives a ; b."""
    spaced = re.sub(r"(;|&&|\|\||\||&|\(|\))", r" \1 ", text)
    try:
        lex = shlex.shlex(spaced, posix=True, punctuation_chars=";&|()")
        lex.whitespace_split = True
        return list(lex)
    except ValueError:
        return spaced.split()


def driver_aliases(words):
    """Variables assigned a path ending in driver.sh: D=…/driver.sh."""
    names = set()
    for w in words:
        m = re.match(r"^([A-Za-z_][A-Za-z0-9_]*)=(.*driver\.sh)$", w)
        if m:
            names.add(m.group(1))
    return names


def is_driver(word, aliases):
    if word.endswith("driver.sh"):
        return True
    m = re.match(r"^\$\{?([A-Za-z_][A-Za-z0-9_]*)\}?$", word)
    return bool(m and m.group(1) in aliases)


def verdict_on_calls(text, cwd, where):
    """Rules 1 and 2: what follows each driver.sh in the text."""
    words = words_of(text)
    aliases = driver_aliases(words)
    for i, w in enumerate(words):
        if not is_driver(w, aliases):
            continue
        rest = []
        for x in words[i + 1:]:
            if SEP.match(x):
                break
            rest.append(x)
        args = [a for a in rest if a not in ("--tree", "--nodes", "--text")]
        if not args:
            continue
        verb = args[0]
        if verb in ACTION or (verb == "text" and len(args) > 1):
            return ("%s runs `driver.sh %s` on the command line; driving happens only "
                    "through journey files" % (where, verb))
        if verb == "script":
            files = args[1:]
            if "--steps" in files:
                return "%s runs `driver.sh script --steps`; steps belong in a journey file" % where
            for f in files:
                if "/" not in f and not f.startswith("$"):
                    continue          # a bare name resolves in JOURNEY_DIR
                p = os.path.realpath(os.path.expanduser(os.path.expandvars(f)))
                if any(under(p, r) for r in temp_roots()):
                    return ("%s runs a journey from a temp directory (%s); journeys live in "
                            "the project's journey directory" % (where, f))
                if cwd and not under(p, os.path.realpath(cwd)):
                    return ("%s runs a journey from outside this project (%s); journeys live "
                            "in the project's journey directory" % (where, f))
    return None


# The build gate (item 182) runs only in a Claude session and reads the user's
# confirmation from under $HOME, so a call that changes either is getting round
# it: `HOME=...`, `CLAUDE_CODE_SESSION_ID=...`, `env -i`, `env -u`, `unset`.
ENV_GAME = re.compile(
    r"(^|[\s;&|(])(HOME|CLAUDE_CODE_SESSION_ID)=|\benv\s+(-\S*\s+)*-[a-zA-Z]*[iu]|"
    r"\b(unset|export)\s+[^;&|]*\b(HOME|CLAUDE_CODE_SESSION_ID)\b|--ignore-environment|--unset")


MAESTRO = re.compile(r"(?:^|[\s;&|(`\"'/])maestro(?=\s)")
MAESTRO_ACTS = {"test", "record", "studio", "cloud"}
MAESTRO_VALUED = {"--device", "--udid", "-p", "--platform", "--host", "--port", "--config"}
READERS = {"grep", "egrep", "rg", "git", "sed", "awk", "head", "tail", "cat", "less", "wc"}
SEGMENT = re.compile(r";|&&|\|\||\||\n")
EXPORTED = re.compile(r"^# exported from \S+\.journey sha256 [0-9a-f]{64}$")


def verdict_on_maestro(text, where):
    """Rule 6: Maestro's acting subcommands anywhere but inside flow.sh."""
    for seg in SEGMENT.split(text):
        lead = seg.strip().split(None, 1)
        if lead and os.path.basename(lead[0].strip("\"'(")) in READERS:
            continue
        for m in MAESTRO.finditer(seg):
            rest = re.split(r"[\"'`)]", seg[m.end():], 1)[0].split()
            i = 0
            while i < len(rest) and rest[i].startswith("-"):
                i += 2 if (rest[i] in MAESTRO_VALUED and "=" not in rest[i]) else 1
            if i < len(rest) and rest[i] in MAESTRO_ACTS:
                return ("%s runs `maestro %s`; a Maestro flow runs only through flow.sh, and "
                        "only one exported from a promoted journey" % (where, rest[i]))
    return None


def verdict_on_flow(text, cwd, where):
    """Rule 7: flow.sh on stdin, or on a flow that was not exported."""
    words = words_of(text)
    for i, w in enumerate(words):
        if not w.endswith("flow.sh"):
            continue
        # Only where it runs: first word of a command, or after a runner.
        # `grep … bin/flow.sh` names the file without running it.
        prev = words[i - 1] if i else ""
        if i and not (SEP.match(prev) or prev in ("bash", "sh", "exec", "env", "time", "nohup")
                      or re.match(r"^[A-Za-z_][A-Za-z0-9_]*=", prev)):
            continue
        args = []
        for x in words[i + 1:]:
            if SEP.match(x):
                break
            args.append(x)
        f = None
        for j, a in enumerate(args):
            m = re.match(r"^-[A-Za-z]*f(.*)$", a)
            if m and not a.startswith("--"):
                f = m.group(1) or (args[j + 1] if j + 1 < len(args) else "")
                break
        if not f:
            return ("%s runs flow.sh on a flow from stdin; flow.sh runs only an exported flow, "
                    "-f maestro/flows/<name>.yaml from journey.sh export" % where)
        p = os.path.expanduser(os.path.expandvars(f))
        if cwd and not os.path.isabs(p):
            p = os.path.join(cwd, p)
        try:
            with open(p, errors="replace") as fh:
                first = fh.readline().rstrip("\n")
        except OSError:
            continue          # flow.sh refuses what it cannot read
        if not EXPORTED.match(first):
            return ("%s runs flow.sh on %s, which journey.sh export did not write; export the "
                    "journey instead: journey.sh export <name>" % (where, f))
    return None


def verdict_on_text(text, where):
    """Rules 3, 5 and 8, and the build gate's environment."""
    if re.search(r"\bMD_SWEEP\b", text):
        return ("%s sets MD_SWEEP, which only journey.sh sweep sets: under it a journey's "
                "failure does not lock the session" % where)
    if "driver.sh" in text and ENV_GAME.search(text):
        return ("%s changes HOME or the session id, or clears the environment, around "
                "driver.sh; the build the user confirmed is read from them" % where)
    # build.sh checks the source the user confirmed only in a session (item 187).
    if re.search(r"(^|[/\s])build\.sh\b", text) and ENV_GAME.search(text):
        return ("%s changes HOME or the session id, or clears the environment, around "
                "build.sh; it builds only the commit the user confirmed, in a session" % where)
    if "driver.sh" in text and COORDS.search(text):
        return "%s taps or swipes literal coordinates through driver.sh" % where
    if PORTS.search(text) and NETTOOL.search(text):
        return "%s talks to the driver or relay port directly" % where
    return None


def own_test_suite(p):
    """skill/test/run-tests.sh or test/run-tests.sh in a maestro-drive checkout."""
    if not p.endswith("/test/run-tests.sh"):
        return False
    top = os.path.dirname(os.path.dirname(p))
    return (os.path.isfile(os.path.join(top, "bin", "driver.sh")) or
            os.path.isfile(os.path.join(top, "skill", "bin", "driver.sh")))


def scripts_run(text, cwd):
    """Rule 4: script files the command names, in a temp dir or the project."""
    roots = temp_roots() + ([os.path.realpath(cwd)] if cwd else [])
    for w in words_of(text):
        p = os.path.expanduser(os.path.expandvars(w))
        if cwd and not os.path.isabs(p):
            p = os.path.join(cwd, p)
        p = os.path.realpath(p)
        if p.endswith(".journey") or under(p, TOOLKIT) or not os.path.isfile(p):
            continue
        if not any(under(p, r) for r in roots):
            continue
        # The maestro-drive repo's own test suites drive stubs, not devices.
        if own_test_suite(p):
            continue
        try:
            if os.path.getsize(p) > 512 * 1024:
                continue
            with open(p, errors="replace") as f:
                yield p, f.read()
        except OSError:
            continue


def main():
    try:
        payload = json.load(sys.stdin)
    except Exception:
        print("Blocked: the hook could not read the tool call.", file=sys.stderr)
        return 2
    cmd = (payload.get("tool_input") or {}).get("command", "") or ""
    cwd = payload.get("cwd") or os.getcwd()

    if re.search(r"\bjourney\.sh\s+edit\b", cmd) and "driver.sh" not in cmd:
        return 0

    def verdict(text, where):
        return (verdict_on_calls(text, cwd, where) or verdict_on_text(text, where)
                or verdict_on_maestro(text, where) or verdict_on_flow(text, cwd, where))

    reason = verdict(cmd, "this command")
    if not reason:
        for path, body in scripts_run(cmd, cwd):
            where = "the script " + path
            reason = verdict(body, where)
            if reason:
                break
    if not reason:
        return 0

    sys.stderr.write("""Blocked: %s.

The unit of work is a journey file, not a driver call. This hook refuses the
call every time; running it again, rewording it or moving it into a script will
not get through.

  1. ls the project's journey directory (maestro/journeys/, or $JOURNEY_DIR).
     Each journey's header names the screen it starts on.
  2. If one starts here, run it:  driver.sh script a.journey b.journey
  3. If none fits, write a draft and run it:
       journey.sh new <name> '<start pattern>'
       driver.sh script drafts/<name>.journey
     A failed draft does not lock the session. When it passes in full, ask the
     user to promote it (bin/promote.sh <name>). A node the tree genuinely
     cannot reach (the iPad nav rail) gets its raw tap as a line in the draft.
  4. Reading the screen is never refused: tree, nodes, find, point, shot.
  5. If a journey fails, or the resolver refuses a point that looks right, stop
     and tell the user what failed. That is the user's decision, not a reason
     to drive by hand.
""" % reason)
    return 2


if __name__ == "__main__":
    sys.exit(main())
