#!/usr/bin/env python3
"""Is the build on the device the one the user confirmed? (BACKLOG item 182)

    buildgate.py check   <app-id> <device>            installed-info on stdin
    buildgate.py confirm <app-id> <device> [note...]  installed-info on stdin
    buildgate.py show    [<app-id> <device>]

installed-info is `platform.sh installed-info`: key=value lines. A simulator
gives container, epoch (the executable's mtime), version and build; a phone
gives version and build only. The fingerprint is whichever of those four the
platform answered, so a rebuild or reinstall on a simulator changes it, and on
a phone only a new version or build number does.

`confirm` is run by the user, through bin/confirm-build.sh, and writes
~/.local/state/maestro-drive/builds/<app-id>@<device>.json. Claude cannot write
there: sandboxed Bash cannot write under home, and install.sh adds a Claude
Code permission rule that refuses the Write and Edit tools on that folder
(item 185). `check` is run by driver.sh before a journey, in a Claude session,
and exits 6 naming what differs and the command for the user to run.
"""
import json
import os
import re
import sys
import time

KEYS = ("container", "epoch", "version", "build")
DIR = os.path.join(os.path.expanduser("~"), ".local", "state", "maestro-drive", "builds")


def path(app, dev):
    safe = lambda s: re.sub(r"[^A-Za-z0-9_.-]", "_", s)
    return os.path.join(DIR, "%s@%s.json" % (safe(app), safe(dev)))


def read_info(text):
    info = {}
    for line in text.splitlines():
        if "=" in line:
            k, v = line.split("=", 1)
            if k.strip() in KEYS and v.strip():
                info[k.strip()] = v.strip()
    return info


def describe(info):
    parts = []
    if info.get("version") or info.get("build"):
        parts.append("version %s (%s)" % (info.get("version", "?"), info.get("build", "?")))
    if info.get("epoch", "").isdigit():
        parts.append("built %s" % time.strftime("%Y-%m-%d %H:%M", time.localtime(int(info["epoch"]))))
    return ", ".join(parts) or "nothing the platform could report"


def check(app, dev, text):
    info = read_info(text)
    tail = ("\nThe user chooses the build. Tell the user what is installed (above) and ask\n"
            "which build and branch they want tested; they confirm it in their own\n"
            "terminal, or as a `!` command, with:\n\n  DEV=%s %s\n\n"
            "Do not build, install or drive anything until they have.\n"
            % (dev, "~/.claude/skills/maestro-drive/bin/confirm-build.sh"))
    if not info:
        sys.stderr.write("Blocked: cannot read the build installed on %s, so cannot check it "
                         "against the one the user confirmed.\n%s" % (dev, tail))
        return 6
    try:
        conf = json.load(open(path(app, dev)))
    except Exception:
        sys.stderr.write("Blocked: no build is confirmed for %s on %s.\nInstalled: %s.\n%s"
                         % (app, dev, describe(info), tail))
        return 6
    want = conf.get("fingerprint", {})
    diff = [k for k in KEYS if (k in info or k in want) and info.get(k) != want.get(k)]
    if diff:
        sys.stderr.write("Blocked: the build on %s is not the one the user confirmed.\n"
                         "Confirmed %s: %s%s.\nInstalled now: %s.\nDiffers in: %s.\n%s"
                         % (dev, conf.get("at", "?"), describe(want),
                            (" — " + conf["note"]) if conf.get("note") else "",
                            describe(info), ", ".join(diff), tail))
        return 6
    return 0


def confirm(app, dev, note, text):
    info = read_info(text)
    if not info:
        sys.stderr.write("confirm-build: the platform reported nothing about %s on %s; "
                         "is it installed?\n" % (app, dev))
        return 1
    os.makedirs(DIR, exist_ok=True)
    rec = {"app": app, "device": dev, "fingerprint": info, "note": note,
           "at": time.strftime("%Y-%m-%d %H:%M")}
    with open(path(app, dev), "w") as f:
        json.dump(rec, f, indent=1)
    print("confirmed for %s on %s: %s%s" % (app, dev, describe(info), (" — " + note) if note else ""))
    return 0


def show(app=None, dev=None):
    files = [path(app, dev)] if app else sorted(
        os.path.join(DIR, f) for f in (os.listdir(DIR) if os.path.isdir(DIR) else []))
    if not files or not all(os.path.exists(f) for f in files):
        print("no confirmed build%s" % ((" for %s on %s" % (app, dev)) if app else ""))
        return 1
    for f in files:
        r = json.load(open(f))
        print("%s on %s: %s%s  (confirmed %s)" % (r.get("app"), r.get("device"),
              describe(r.get("fingerprint", {})), (" — " + r["note"]) if r.get("note") else "",
              r.get("at")))
    return 0


def main(a):
    if len(a) >= 3 and a[0] == "check":
        return check(a[1], a[2], sys.stdin.read())
    if len(a) >= 3 and a[0] == "confirm":
        return confirm(a[1], a[2], " ".join(a[3:]), sys.stdin.read())
    if a and a[0] == "show":
        return show(*(a[1:3] if len(a) >= 3 else []))
    sys.stderr.write(__doc__.split("\n\n")[1] + "\n")
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
