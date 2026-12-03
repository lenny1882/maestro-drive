#!/usr/bin/env python3
"""Which journeys work, and which the user promoted (BACKLOG item 191).

    journeyrec.py record  <journey-dir> <journey> <app-id> <device> pass|fail <installed-info>
    journeyrec.py mark    <journey-dir> <journey> <app-id> <device> pass|fail <installed-info>
    journeyrec.py ingest  <marker-file>
    journeyrec.py promote <journey-dir> <journey> <app-id> <device> <installed-info>
    journeyrec.py status  <journey-dir> <app-id>

<installed-info> is `platform.sh installed-info` output, key=value, one per line
or space-separated; empty when it could not be read.

The record lives in ~/.local/state/maestro-drive/journeys/, one file per journey
directory. Claude cannot write there: sandboxed Bash cannot write under home,
and install.sh's permission rule refuses the Write and Edit tools on the folder
(item 185). So:

- `record` writes the result directly. driver.sh uses it outside a Claude
  session (the user's terminal, promote.sh).
- `mark` writes the same result as a marker file under $TMPDIR, for a run inside
  a session; hooks/journey-lock.py `ingest`s this session's markers after the
  call and removes them.
- `promote` records that the user promoted a journey, with its content hash.
  Only promote.sh calls it.

A result counts for the journey's current content only: each entry carries the
SHA-256 of the file, so an edited journey has not been run until it runs again.
The hash covers the file itself, not the journeys it includes.

`status` puts each journey in one of four states, against the build the user
confirmed for the device it last ran on (bin/buildgate.py):

    passed on the confirmed build   its last result is a pass on that build
    passed on an older build only   a pass, but on another build or none confirmed
    failed                          its last result is a failure
    never run                       nothing recorded for its current content

and in one of four kinds: `draft` (under drafts/), `promoted` (the user promoted
this content), `changed since promotion`, or `not promoted`.

A marker is a file in $TMPDIR, which a session can write. A forged pass
changes what `status` shows and nothing else: promotion does not read the
record, because promote.sh runs the draft itself.
"""
import glob
import hashlib
import json
import os
import re
import sys
import time

KEYS = ("container", "epoch", "version", "build")


def state_dir():
    return os.environ.get("MD_STATE_DIR") or os.path.join(
        os.path.expanduser("~"), ".local", "state", "maestro-drive")


def marks_dir():
    return os.environ.get("MD_FITNESS_DIR") or os.path.join(
        os.environ.get("TMPDIR") or "/tmp", "maestro-drive-fitness")


def rec_path(jdir):
    key = re.sub(r"[^A-Za-z0-9_.-]", "_", os.path.realpath(jdir).strip(os.sep))
    return os.path.join(state_dir(), "journeys", key + ".json")


def load(jdir):
    try:
        return json.load(open(rec_path(jdir)))
    except Exception:
        return {"dir": os.path.realpath(jdir), "fitness": {}, "promoted": {}}


def save(jdir, data):
    p = rec_path(jdir)
    os.makedirs(os.path.dirname(p), exist_ok=True)
    tmp = p + ".tmp"
    with open(tmp, "w") as f:
        json.dump(data, f, indent=1, sort_keys=True)
    os.replace(tmp, p)


def digest(path):
    return hashlib.sha256(open(path, "rb").read()).hexdigest()


def name_of(jdir, path):
    return os.path.relpath(os.path.realpath(path), os.path.realpath(jdir))


def fingerprint(text):
    out = {}
    for part in re.split(r"[\n ]+", text or ""):
        if "=" in part:
            k, v = part.split("=", 1)
            if k in KEYS and v:
                out[k] = v
    return out


def entry(jdir, path, app, dev, result, info):
    return {"dir": os.path.realpath(jdir), "name": name_of(jdir, path), "hash": digest(path),
            "app": app, "device": dev, "result": result, "fingerprint": fingerprint(info),
            "at": time.strftime("%Y-%m-%d %H:%M")}


def apply(e):
    data = load(e["dir"])
    slot = data.setdefault("fitness", {}).setdefault(e["name"], {})
    slot["last"] = e
    if e["result"] == "pass":
        slot["pass"] = e
    save(e["dir"], data)


def confirmed(app, dev):
    safe = lambda s: re.sub(r"[^A-Za-z0-9_.-]", "_", s)
    old = os.path.join(os.path.expanduser("~"), ".local", "state", "maestro-drive", "builds")
    for d in (os.environ.get("MD_BUILDS_DIR") or old, old):
        try:
            return json.load(open(os.path.join(d, "%s@%s.json" % (safe(app), safe(dev))))).get(
                "fingerprint") or None
        except Exception:
            continue
    return None


def journeys(jdir):
    out = []
    for sub in ("", "drafts"):
        for p in sorted(glob.glob(os.path.join(jdir, sub, "*.journey"))):
            out.append(p)
    return out


def state(slot, h, app):
    last, ok = slot.get("last"), slot.get("pass")
    if last and last.get("hash") == h and last.get("result") == "fail":
        return "failed", last
    if ok and ok.get("hash") == h:
        want = confirmed(app, ok.get("device", ""))
        if want and want == ok.get("fingerprint"):
            return "passed on the confirmed build", ok
        return "passed on an older build only", ok
    return "never run", None


def status(jdir, app):
    data = load(jdir)
    rows = []
    for p in journeys(jdir):
        name = name_of(jdir, p)
        h = digest(p)
        if name.startswith("drafts" + os.sep):
            kind = "draft"
        else:
            pr = data.get("promoted", {}).get(name)
            kind = ("promoted" if pr and pr.get("hash") == h
                    else "changed since promotion" if pr else "not promoted")
        st, e = state(data.get("fitness", {}).get(name, {}), h, app)
        fp = (e or {}).get("fingerprint", {})
        build = (", %s (%s)" % (fp.get("version", "?"), fp.get("build", "?"))
                 if fp.get("version") or fp.get("build") else "")
        where = ("  (%s, %s%s)" % (e.get("device", "?"), e.get("at", "?"), build)) if e else ""
        rows.append((name, kind, st + where))
    if not rows:
        print("no journeys in %s" % jdir)
        return 0
    w0 = max(len(r[0]) for r in rows)
    w1 = max(len(r[1]) for r in rows)
    for r in rows:
        print("%-*s  %-*s  %s" % (w0, r[0], w1, r[1], r[2]))
    return 0


def main(a):
    if len(a) == 7 and a[0] in ("record", "mark"):
        e = entry(a[1], a[2], a[3], a[4], a[5], a[6])
        if a[0] == "record":
            apply(e)
            return 0
        d = marks_dir()
        os.makedirs(d, exist_ok=True)
        sess = re.sub(r"[^A-Za-z0-9_.-]", "_", os.environ.get("CLAUDE_CODE_SESSION_ID") or "nosession")
        with open(os.path.join(d, "%s.%d.%d" % (sess, os.getpid(), time.time_ns())), "w") as f:
            json.dump(e, f)
        return 0
    if len(a) == 2 and a[0] == "ingest":
        apply(json.load(open(a[1])))
        return 0
    if len(a) == 6 and a[0] == "promote":
        jdir, path = a[1], a[2]
        data = load(jdir)
        data.setdefault("promoted", {})[name_of(jdir, path)] = {
            "hash": digest(path), "app": a[3], "device": a[4], "fingerprint": fingerprint(a[5]),
            "at": time.strftime("%Y-%m-%d %H:%M")}
        save(jdir, data)
        return 0
    if len(a) == 3 and a[0] == "status":
        return status(a[1], a[2])
    sys.stderr.write(__doc__.split("\n\n")[1] + "\n")
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
