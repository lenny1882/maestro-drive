#!/usr/bin/env python3
"""A failed journey locks the session's driving until the user clears it
(BACKLOG item 181).

    journey-lock.py post   PostToolUse, matcher Bash: a `journey: FAILED` line
                           in a driver.sh call's output writes the lock
    journey-lock.py pre    PreToolUse, matcher Bash|Read|Write|Edit|...: while
                           the session holds a lock, refuse everything that
                           drives, builds, reaches the Mac or reads the
                           toolkit's source; at all times, refuse touching a
                           lock

Why. The failure is the point at which the user's decision is needed. Read
across eleven sessions that drove an app, nine went into source after a
failure, six wrote scripts or ran raw simctl, flutter or maestro over ssh, and
four relaunched or erased the app; the longest stretches cost about an hour.
While the lock is held a session can still read the screen (tree, nodes, find,
point, shot) and the docs, and its only useful move is to report.

Where the lock lives. Hooks run outside the Bash sandbox, so the lock goes
where a sandboxed Bash call cannot write: ~/.local/state/maestro-drive/locks/
(item 185 measured the home directory read-only from Bash). The Write and Edit
tools can reach it, so this hook refuses them on that path; the bridge helper
can reach it, so a Bash call that names the lock directory or unlock.sh is
refused too. MD_LOCK_DIR moves it, for the test suite: the hook's environment
comes from Claude Code, not from the call it judges.

Clearing. Only bin/unlock.sh, run by the user in their own terminal (a `!`
command in Claude Code runs outside the sandbox and works too). The lock file
names the journey, the line and the session.
"""
import glob
import json
import os
import re
import subprocess
import sys
import time

LOCK_DIR = os.path.realpath(os.path.expanduser(
    os.environ.get("MD_LOCK_DIR") or "~/.local/state/maestro-drive/locks"))
FAILED = re.compile(r"journey: FAILED at (\S+?):(\d+)(?: — (.*))?")
READ_VERBS = {"tree", "nodes", "find", "rows", "point", "shot", "hierarchy", "info",
              "app", "static", "expect", "expect-not", "settle", "probe", "text"}
# A Bash call mentioning any of these is refused while locked: it drives,
# builds, starts or stops something, or reaches the Mac. These are the
# toolkit's own; each framework and platform module adds its own tools through
# its `raw-tools` verb (BACKLOG item 189), read by module_tools().
LOCKED_BASH = re.compile(
    r"\b(drivers\.sh|build\.sh|device\.sh|flow\.sh|mac\.sh|wall\.sh|publish\.sh|net\.sh|"
    r"prefs\.sh|start\.sh|journey\.sh|ssh|scp|rsync|maestro|pkill|killall)\b")
SOURCE_DIRS = ("bin", "runners", "remote", "hooks", "lib")
MCP_ACTING = {"run", "run_on_cloud", "open_maestro_viewer"}
SOURCE_REF = re.compile(r"(?:skills/maestro-drive|maestro-drive/skill)/(?:%s)/([^\s'\";|&)]*/)*([^\s'\";|&)/]*)"
                        % "|".join(SOURCE_DIRS))


def failure_dirs():
    roots = [os.environ.get("TMPDIR"), "/tmp/claude-%d" % os.getuid(), "/tmp"]
    if os.environ.get("MD_FAILED_DIR"):
        roots = [os.environ["MD_FAILED_DIR"]]
        return roots
    return [os.path.join(r, "maestro-drive-failed") for r in roots if r]


def toolkit_roots():
    here = os.path.dirname(os.path.realpath(__file__))
    roots = {os.path.dirname(here)}
    roots.add(os.path.realpath(os.path.expanduser("~/.claude/skills/maestro-drive")))
    return roots


def module_tools():
    """Every installed runner module's raw-tools, as one pattern, or None.

    All modules, not the project's configured one: the hook does not read the
    project's conf, and a locked session should not switch toolchain either.
    Read only once a session is locked, so an unlocked call costs nothing."""
    names = set()
    here = os.path.dirname(os.path.dirname(os.path.realpath(__file__)))
    for m in glob.glob(os.path.join(here, "runners", "*", "*.sh")):
        if os.sep + "TEMPLATE" + os.sep in m or os.path.basename(m) not in ("framework.sh", "platform.sh"):
            continue
        try:
            out = subprocess.run(["sh", m, "raw-tools"], capture_output=True, text=True, timeout=5)
        except Exception:
            continue
        if out.returncode == 0:
            names.update(w for w in out.stdout.split() if re.fullmatch(r"[A-Za-z0-9_.+-]+", w))
    if not names:
        return None
    return re.compile(r"(?<![\w.-])(%s)(?![\w-])" % "|".join(sorted(map(re.escape, names))))


def lock_path(session):
    return os.path.join(LOCK_DIR, re.sub(r"[^A-Za-z0-9_.-]", "_", session or "nosession"))


def under(p, root):
    return p == root or p.startswith(root.rstrip(os.sep) + os.sep)


def touches_lock(text):
    """The lock, unlock.sh and promote.sh are the user's (items 181, 191)."""
    t = os.path.expanduser(text)
    return (LOCK_DIR in t or "maestro-drive/locks" in t or "unlock.sh" in t
            or "MD_LOCK_DIR" in t or "promote.sh" in t)


def is_draft(path):
    """A journey under a drafts/ folder: its failure does not lock (item 191)."""
    return (os.sep + "drafts" + os.sep) in os.path.normpath(path)


def ingest_fitness(session):
    """Write this session's journey results into the record (item 191).

    driver.sh in a session cannot write under home, so it leaves one marker
    per result in $TMPDIR; this hook runs outside the sandbox and can."""
    bindir = os.path.join(os.path.dirname(os.path.dirname(os.path.realpath(__file__))), "bin")
    rec = os.path.join(bindir, "journeyrec.py")
    d = os.environ.get("MD_FITNESS_DIR") or os.path.join(
        os.environ.get("TMPDIR") or "/tmp", "maestro-drive-fitness")
    try:
        names = sorted(os.listdir(d))
    except OSError:
        return
    pref = re.sub(r"[^A-Za-z0-9_.-]", "_", session or "nosession") + "."
    for n in names:
        if not n.startswith(pref):
            continue
        fp = os.path.join(d, n)
        try:
            subprocess.run([sys.executable, rec, "ingest", fp], capture_output=True, timeout=10)
            os.remove(fp)
        except Exception:
            pass


def driver_calls_read_only(cmd):
    """True when every driver.sh call in cmd uses a read-only verb."""
    for m in re.finditer(r"driver\.sh['\"]?\s+((?:--\S+\s+)*)(\S+)(\s+\S+)?", cmd):
        verb = m.group(2)
        if verb not in READ_VERBS:
            return False
        if verb == "text" and m.group(3) and not m.group(3).strip().startswith(("|", ";", "&", ">", "2>")):
            return False
    return True


def post(payload):
    resp = payload.get("tool_response") or {}
    if isinstance(resp, dict):
        out = "%s\n%s" % (resp.get("stdout", ""), resp.get("stderr", ""))
    else:
        out = str(resp)
    cmd = (payload.get("tool_input") or {}).get("command", "") or ""
    session = payload.get("session_id", "")
    ingest_fitness(session)
    # driver.sh also leaves the failure line in a marker file, so output piped
    # through tail or grep cannot hide it. Only this session's are read, and
    # each is removed once read.
    marked = []
    for d in failure_dirs():
        try:
            names = os.listdir(d)
        except OSError:
            continue
        for n in names:
            if session and not n.startswith(session + "."):
                continue
            fp = os.path.join(d, n)
            try:
                marked.append(open(fp, errors="replace").read())
                os.remove(fp)
            except OSError:
                pass
    if "driver.sh" not in cmd and not marked:
        return 0
    m = FAILED.search(out) or next((FAILED.search(x) for x in marked if FAILED.search(x)), None)
    if not m:
        return 0
    if is_draft(m.group(1)):
        sys.stderr.write(
            "maestro-drive: draft %s failed at line %s. A draft does not lock the session: "
            "change it with journey.sh edit and run it again.\n" % (m.group(1), m.group(2)))
        return 0
    os.makedirs(LOCK_DIR, exist_ok=True)
    rec = {
        "session": payload.get("session_id", ""),
        "cwd": payload.get("cwd", ""),
        "journey": m.group(1),
        "line": int(m.group(2)),
        "step": (m.group(3) or "").strip(),
        "at": time.strftime("%Y-%m-%d %H:%M:%S"),
    }
    with open(lock_path(rec["session"]), "w") as f:
        json.dump(rec, f, indent=1)
    # The bridge helper runs any shell outside the sandbox, so one this session
    # started before the failure could still delete the lock. Stop it: only
    # this session's, found the way the SessionEnd hook finds it (CLAUDE_PID,
    # or the Claude process above this hook). The lock refuses starting it
    # again.
    stopped = stop_bridge()  # item 181
    sys.stderr.write(stopped)
    sys.stderr.write(
        "maestro-drive: journey %s failed at line %d. Driving is now locked for this "
        "session until the user clears it. Report the failure to the user and stop.\n"
        % (rec["journey"], rec["line"]))
    return 0


def stop_bridge():
    mcp = os.path.join(os.path.dirname(os.path.dirname(os.path.realpath(__file__))),
                       "bin", "bridge-mcp.py")
    if not os.path.exists(mcp):
        return ""
    try:
        import subprocess
        r = subprocess.run([sys.executable, mcp, "--stop"], capture_output=True,
                           text=True, timeout=15)
    except Exception:
        return ""
    out = (r.stdout + r.stderr).strip()
    return ("maestro-drive: bridge helper: %s\n" % out) if out.startswith("told") else ""


def refuse(rec, what):
    sys.stderr.write("""Blocked: %s while this session's driving is locked.

A journey failed: %s, line %d%s, at %s. Until the user clears the lock, this
session can read the screen (driver.sh tree, nodes, find, point, shot) and the
docs, and nothing else that drives, builds, reaches the Mac or reads the
toolkit's source.

Tell the user, in one message: which journey and line failed, the error, and
what the screen shows now. Then stop. The user clears the lock in their own
terminal with:

  ~/.claude/skills/maestro-drive/bin/unlock.sh %s
""" % (what, rec.get("journey", "?"), rec.get("line", 0),
       (" (" + rec["step"] + ")") if rec.get("step") else "",
       rec.get("at", "?"), rec.get("session", "")))
    return 2


def pre(payload):
    tool = payload.get("tool_name", "")
    inp = payload.get("tool_input") or {}
    path = inp.get("file_path") or inp.get("notebook_path") or inp.get("path") or ""
    cmd = inp.get("command", "") or ""

    # At all times: the lock is not Claude's to touch.
    if tool == "Bash" and touches_lock(cmd):
        sys.stderr.write("Blocked: this call names the journey lock, unlock.sh or promote.sh. "
                         "Only the user clears a lock or promotes a draft, in their own "
                         "terminal.\n")
        return 2
    if path and tool in ("Write", "Edit", "MultiEdit", "NotebookEdit"):
        if under(os.path.realpath(os.path.expanduser(path)), LOCK_DIR):
            sys.stderr.write("Blocked: the journey lock is not Claude's to write. "
                             "Only the user clears a lock, in their own terminal.\n")
            return 2

    # At all times (item 192): the Maestro MCP tools that act on a device run a
    # flow nobody exported from a journey. Reading tools (inspect_screen,
    # take_screenshot, list_devices, cheat_sheet) pass.
    if tool.startswith("mcp__maestro-mac__") and tool.split("__")[-1] in MCP_ACTING:
        sys.stderr.write("Blocked: %s acts on the device with a flow that was not exported from a "
                         "promoted journey. Run a journey (driver.sh script), or an exported flow "
                         "(journey.sh export <name>, then flow.sh -f maestro/flows/<name>.yaml). "
                         "Reading the screen through this server is not refused.\n" % tool)
        return 2

    lp = lock_path(payload.get("session_id", ""))
    if not os.path.exists(lp):
        return 0
    try:
        rec = json.load(open(lp))
    except Exception:
        rec = {"journey": "?", "line": 0, "session": payload.get("session_id", "")}

    # The device MCP tools that act, and starting the bridge helper (which
    # runs any shell outside the sandbox), are driving by another route.
    if tool.startswith("mcp__maestro-mac__") and tool.split("__")[-1] in MCP_ACTING:
        return refuse(rec, "this Maestro tool acts on the device")
    if tool.startswith("mcp__maestro-bridge__") and inp.get("action") == "start":
        return refuse(rec, "starting the bridge helper")

    if tool == "Bash":
        if re.search(r"maestro-bridge|BRIDGE_DIR", cmd):
            return refuse(rec, "this command reaches the bridge helper")
        if "driver.sh" in cmd and not driver_calls_read_only(cmd):
            return refuse(rec, "this driver.sh call acts on the app")
        # The toolkit's own name contains "maestro"; only other mentions count.
        bare = cmd.replace("maestro-drive", "")
        if LOCKED_BASH.search(bare) or re.search(r":(22087|91[0-9][0-9])\b", cmd):
            return refuse(rec, "this command drives, builds or reaches the Mac")
        tools = module_tools()
        if tools and tools.search(bare):
            return refuse(rec, "this command runs a framework or platform tool")
        for m in SOURCE_REF.finditer(os.path.expanduser(cmd)):
            if m.group(2) != "driver.sh":
                return refuse(rec, "this command reads the toolkit's source")
        return 0

    if path and tool in ("Read", "Grep", "Glob", "Write", "Edit", "MultiEdit"):
        p = os.path.realpath(os.path.expanduser(path))
        for root in toolkit_roots():
            if any(under(p, os.path.join(root, d)) for d in SOURCE_DIRS):
                return refuse(rec, "reading or changing the toolkit's source")
    return 0


def main():
    mode = sys.argv[1] if len(sys.argv) > 1 else ""
    try:
        payload = json.load(sys.stdin)
    except Exception:
        return 0 if mode == "post" else 2
    if mode == "post":
        return post(payload)
    if mode == "pre":
        return pre(payload)
    sys.stderr.write("usage: journey-lock.py pre|post\n")
    return 2


if __name__ == "__main__":
    sys.exit(main())
