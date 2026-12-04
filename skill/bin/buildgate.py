#!/usr/bin/env python3
"""Is the build on the device the one the user confirmed? (BACKLOG item 182)

    buildgate.py check   <app-id> <device>            installed-info on stdin
    buildgate.py confirm <app-id> <device> [note...]  installed-info on stdin
    buildgate.py show    [<app-id> <device>]
    buildgate.py source-confirm <app-id> <ref> <commit> [note...]
    buildgate.py source-check   <app-id> <commit> <ref-now> <dirty>
    buildgate.py built          <app-id> <artifact> <commit>
    buildgate.py built-commit   <app-id> <artifact>
    buildgate.py installed      <app-id> <device> [<commit>]  installed-info on stdin

installed-info is `platform.sh installed-info`: key=value lines. A simulator
gives container, epoch (the executable's mtime), version and build; a phone
gives version and build only. The fingerprint is whichever of those four the
platform answered, so a rebuild or reinstall on a simulator changes it, and on
a phone only a new version or build number does.

`confirm` runs through bin/confirm-build.sh: from the user's terminal, or from a
Claude session when the user's own message names the build (item 194), with
the user's words as the note. It writes $MD_BUILDS_DIR/<app-id>@<device>.json;
config.sh sets that to <project>/.maestro-drive-state/builds, a folder that
ignores itself in git. A confirmation written before item 194, under
~/.local/state/maestro-drive/builds/, is still read when the project has none.
`check` is run by driver.sh and flow.sh before a run, in a Claude session: it
prints the build and its note when it matches, and exits 6 naming what differs
when it does not.

The source to build (item 187) is confirmed the same way and kept beside it, in
$MD_BUILDS_DIR/source-<app-id>.json: the ref the user named and the commit it
resolved to in the Mac's checkout. `source-confirm` writes it (confirm-build.sh
--source). `source-check` is run by build.sh in a Claude session before it
builds: the checkout must be at that commit with no uncommitted changes to
tracked files, or it exits 6, so a session never spends a build on code the user
did not choose.

Which commit an installed build came from (item 187) is build.sh's record, not
the platform's: the platform reports a bundle path, a time, a version and a
build, never a commit. `built` keeps the commit each artefact was built from
(built-<app-id>.json, the last 20), so --install-only knows it too. After a
successful install, `installed` pairs the device's installed-info with that
commit (installed-<app-id>@<device>.json); with no commit known it pairs it
with none. `check` then refuses when the installed build matches that record
and its commit is not the confirmed source's. A build installed another way
(flutter run, Xcode) matches no record and is checked as before. On a phone the
fingerprint is version and build only, so a later install of the same version
and build by another route still reads as build.sh's.
"""
import json
import os
import re
import sys
import time

KEYS = ("container", "epoch", "version", "build")
OLD_DIR = os.path.join(os.path.expanduser("~"), ".local", "state", "maestro-drive", "builds")
DIR = os.environ.get("MD_BUILDS_DIR") or OLD_DIR


def name(app, dev):
    safe = lambda s: re.sub(r"[^A-Za-z0-9_.-]", "_", s)
    return "%s@%s.json" % (safe(app), safe(dev))


def path(app, dev):
    return os.path.join(DIR, name(app, dev))


def load(app, dev):
    """The confirmation for app on dev: the project's, else one from before item 194."""
    for d in (DIR, OLD_DIR):
        try:
            return json.load(open(os.path.join(d, name(app, dev))))
        except Exception:
            continue
    return None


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
            "which build they want tested. When their own message names it, record it\n"
            "with their words, verbatim:\n\n  DEV=%s %s --said '<the user's words>'\n\n"
            "Never confirm a build the user has not named. Do not build, install or\n"
            "drive anything until it is confirmed.\n"
            % (dev, "~/.claude/skills/maestro-drive/bin/confirm-build.sh"))
    if not info:
        sys.stderr.write("Blocked: cannot read the build installed on %s, so cannot check it "
                         "against the one the user confirmed.\n%s" % (dev, tail))
        return 6
    conf = load(app, dev)
    if conf is None:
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
    commit = ""
    inst, src = _read(ipath(app, dev)), _read(spath(app))
    if inst and inst.get("commit") and _same(inst.get("fingerprint", {}), info):
        commit = inst["commit"]
        if src and src.get("commit") and src["commit"] != commit:
            sys.stderr.write("Blocked: the build on %s was built by build.sh from %s, not the commit the "
                             "user confirmed: %s at %s.\n%s"
                             % (dev, commit[:9], src.get("ref", "?"), src["commit"][:9], tail))
            return 6
    print("build: %s%s — confirmed %s%s" % (describe(info), (", commit " + commit[:9]) if commit else "",
                                           conf.get("at", "?"),
                                           (": " + conf["note"]) if conf.get("note") else ""))
    return 0


def confirm(app, dev, note, text):
    info = read_info(text)
    if not info:
        sys.stderr.write("confirm-build: the platform reported nothing about %s on %s; "
                         "is it installed?\n" % (app, dev))
        return 1
    os.makedirs(DIR, exist_ok=True)
    if os.environ.get("MD_BUILDS_DIR"):
        ign = os.path.join(os.path.dirname(DIR.rstrip(os.sep)), ".gitignore")
        if not os.path.exists(ign):
            with open(ign, "w") as f:
                f.write("*")
    rec = {"app": app, "device": dev, "fingerprint": info, "note": note,
           "by": os.environ.get("MD_CONFIRM_BY") or "terminal",
           "at": time.strftime("%Y-%m-%d %H:%M")}
    with open(path(app, dev), "w") as f:
        json.dump(rec, f, indent=1)
    print("confirmed for %s on %s: %s%s" % (app, dev, describe(info), (" — " + note) if note else ""))
    return 0


def spath(app):
    return os.path.join(DIR, "source-%s.json" % re.sub(r"[^A-Za-z0-9_.-]", "_", app))


def source_confirm(app, ref, commit, note):
    os.makedirs(DIR, exist_ok=True)
    rec = {"app": app, "ref": ref, "commit": commit, "note": note,
           "by": os.environ.get("MD_CONFIRM_BY") or "terminal",
           "at": time.strftime("%Y-%m-%d %H:%M")}
    with open(spath(app), "w") as f:
        json.dump(rec, f, indent=1)
    print("confirmed source for %s: %s at %s%s" % (app, ref, commit[:9], (" — " + note) if note else ""))
    return 0


def source_check(app, commit, ref_now, dirty):
    here = "%s at %s" % (ref_now or "detached", commit[:9])
    tail = ("\nThe user chooses what is built. Tell the user what the Mac's checkout is on\n"
            "(above) and ask which branch or commit they want built. When their own\n"
            "message names it, record it with their words, verbatim:\n\n"
            "  %s --source <ref> --said '<the user's words>'\n\n"
            "Never confirm a source the user has not named, and do not check out or\n"
            "build anything until it is confirmed.\n"
            % "~/.claude/skills/maestro-drive/bin/confirm-build.sh")
    try:
        conf = json.load(open(spath(app)))
    except Exception:
        conf = None
    if conf is None:
        sys.stderr.write("Blocked: no source is confirmed for %s.\nThe checkout is on %s.\n%s"
                         % (app, here, tail))
        return 6
    want = conf.get("commit", "")
    said = "%s at %s, confirmed %s%s" % (conf.get("ref", "?"), want[:9], conf.get("at", "?"),
                                         (": " + conf["note"]) if conf.get("note") else "")
    if want != commit:
        sys.stderr.write("Blocked: the checkout is on %s, not the commit the user confirmed:\n  %s.\n%s"
                         % (here, said, tail))
        return 6
    if dirty not in ("", "0"):
        sys.stderr.write("Blocked: the checkout is at the confirmed commit but has uncommitted changes\n"
                         "to tracked files, so the build would not be that commit. Confirmed: %s.\n%s"
                         % (said, tail))
        return 6
    print("source: %s — confirmed %s%s" % (here, conf.get("at", "?"),
                                           (": " + conf["note"]) if conf.get("note") else ""))
    return 0


def _safe(s):
    return re.sub(r"[^A-Za-z0-9_.-]", "_", s)


def bpath(app):
    return os.path.join(DIR, "built-%s.json" % _safe(app))


def ipath(app, dev):
    return os.path.join(DIR, "installed-%s" % name(app, dev))


def _read(p):
    try:
        return json.load(open(p))
    except Exception:
        return None


def built(app, artifact, commit):
    os.makedirs(DIR, exist_ok=True)
    rows = [r for r in (_read(bpath(app)) or []) if r.get("artifact") != artifact][-19:]
    rows.append({"artifact": artifact, "commit": commit, "at": time.strftime("%Y-%m-%d %H:%M")})
    with open(bpath(app), "w") as f:
        json.dump(rows, f, indent=1)
    return 0


def built_commit(app, artifact):
    for r in reversed(_read(bpath(app)) or []):
        if r.get("artifact") == artifact:
            print(r.get("commit", ""))
            return 0
    return 1


def installed(app, dev, commit, text):
    info = read_info(text)
    if not info:
        sys.stderr.write("build: the platform reported nothing about %s on %s after the install; "
                         "its commit is not recorded\n" % (app, dev))
        try:
            os.remove(ipath(app, dev))
        except OSError:
            pass
        return 1
    os.makedirs(DIR, exist_ok=True)
    with open(ipath(app, dev), "w") as f:
        json.dump({"app": app, "device": dev, "fingerprint": info, "commit": commit or None,
                   "at": time.strftime("%Y-%m-%d %H:%M")}, f, indent=1)
    return 0


def _same(a, b):
    return not [k for k in KEYS if (k in a or k in b) and a.get(k) != b.get(k)]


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
    if len(a) >= 4 and a[0] == "source-confirm":
        return source_confirm(a[1], a[2], a[3], " ".join(a[4:]))
    if len(a) >= 5 and a[0] == "source-check":
        return source_check(a[1], a[2], a[3], a[4])
    if len(a) >= 4 and a[0] == "built":
        return built(a[1], a[2], a[3])
    if len(a) >= 3 and a[0] == "built-commit":
        return built_commit(a[1], a[2])
    if len(a) >= 3 and a[0] == "installed":
        return installed(a[1], a[2], a[3] if len(a) > 3 else "", sys.stdin.read())
    if a and a[0] == "show":
        return show(*(a[1:3] if len(a) >= 3 else []))
    sys.stderr.write(__doc__.split("\n\n")[1] + "\n")
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
