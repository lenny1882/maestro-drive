#!/usr/bin/env python3
"""Export a promoted journey as a Maestro flow (BACKLOG item 100).

    export-flow.py <journey-dir> <name> <app-id> --frame-correction 0|1 [--out <file>]
    export-flow.py verify <flow> <journey-dir> <app-id> --frame-correction 0|1

`verify` is flow.sh's check in a Claude session (BACKLOG item 192): the flow
must be exactly what exporting its journey gives today, so a hand-edited flow,
one whose journey changed or lost its promotion, or one for an app whose frames
need correcting is refused. It prints the journey's path when the flow passes.

Journeys stay the replay format; this is for a run wanted outside this toolkit
(CI, a device farm, Maestro Studio). The flow goes to stdout, or to --out.

It refuses, and writes nothing, when:
- the app's frames need correcting (--frame-correction 1, the framework
  module's `frame-correction` answer): a flow taps frames as reported, which on
  Flutter below 3.49 are wrong after a dropdown closes;
- the journey, or any journey it includes, is not promoted with its current
  content (bin/promote.sh, item 191);
- a line has no Maestro equivalent (`wait`, `expect-cmd`, an unknown key),
  naming the file and line.

Includes are inlined: `include` in place, `include-if`/`include-if-not` as a
`runFlow` with `when` and `commands`, so the flow stands alone.

Patterns. A journey pattern is a regex searched anywhere in the text; Maestro
matches its `text:` regex against the whole text. `^` and `$` are dropped, and
an unanchored end becomes `.*`.

Checks. Maestro reports COMPLETED for a tap that landed on nothing, and has no
readback of typed text. Every `tapOn` from a `tapon` or `type` gets
`retryTapIfNoChange: true`, and every `type` is followed by an `assertVisible`
of the typed text, unless the text is a `${VAR}` (a credential, which a secure
field never shows). The journey's own `expect` lines carry over as assertions.
"""
import hashlib
import json
import os
import re
import shlex
import sys

sys.path.insert(0, os.path.dirname(os.path.realpath(__file__)))
import journeyrec  # noqa: E402

KEYS = {"return": "Enter", "enter": "Enter", "delete": "Backspace", "backspace": "Backspace",
        "home": "Home"}


class Refuse(Exception):
    pass


def q(s):
    return json.dumps(s, ensure_ascii=False)


def pat(p):
    """A journey regex (searched) as a Maestro text regex (full match)."""
    head = p.startswith("^")
    tail = p.endswith("$") and not p.endswith("\\$")
    core = p[1 if head else 0: -1 if tail else None]
    return ("" if head else ".*") + core + ("" if tail else ".*")


def sel(p, extra=None):
    lines = ["text: %s" % q(pat(p))]
    for k, v in (extra or []):
        lines.append("%s: %s" % (k, v))
    return lines


def block(head, body):
    """`- head:` with body lines indented under it."""
    return ["- %s:" % head] + ["    " + b for b in body]


def literal(text):
    return re.escape(text)


class Exporter:
    def __init__(self, jdir):
        self.jdir = os.path.realpath(jdir)
        self.record = journeyrec.load(self.jdir)

    def resolve_include(self, including, name):
        beside = os.path.join(os.path.dirname(including), name)
        if os.path.exists(beside) or not os.path.exists(os.path.join(self.jdir, name)):
            return beside
        return os.path.join(self.jdir, name)

    def check_promoted(self, path):
        name = journeyrec.name_of(self.jdir, path)
        pr = self.record.get("promoted", {}).get(name)
        if not pr:
            raise Refuse("%s is not promoted; only a promoted journey is exported "
                         "(the user promotes with bin/promote.sh)" % name)
        if pr.get("hash") != journeyrec.digest(path):
            raise Refuse("%s has changed since it was promoted; promote it again first" % name)

    def convert(self, path, seen=()):
        if not os.path.exists(path):
            raise Refuse("cannot read %s" % path)
        real = os.path.realpath(path)
        if real in seen:
            raise Refuse("%s includes itself" % path)
        self.check_promoted(path)
        out = []
        for n, raw in enumerate(open(path, errors="replace"), 1):
            line = raw.strip()
            if not line or line.startswith("#"):
                continue
            where = "%s:%d" % (os.path.basename(path), n)
            try:
                a = shlex.split(line)
            except ValueError as e:
                raise Refuse("%s: cannot split the line (%s)" % (where, e))
            out += self.step(a, line, where, path, seen + (real,))
        return out

    def step(self, a, line, where, path, seen):
        v, r = a[0], a[1:]

        def need(k):
            if len(r) < k:
                raise Refuse("%s: %s needs %d argument(s): %s" % (where, v, k, line))

        if v == "tapon":
            need(1)
            extra = [("index", int(r[1]))] if len(r) > 1 and r[1].isdigit() else []
            return block("tapOn", sel(r[0], extra + [("retryTapIfNoChange", "true")]))
        if v == "tapon?":
            need(1)
            return block("tapOn", sel(r[0], [("optional", "true")]))
        if v == "type":
            idx = []
            if r[:1] == ["--index"]:
                need(3)
                idx, r = [("index", int(r[1]))], r[2:]
            need(2)
            text = " ".join(r[1:])
            out = block("tapOn", sel(r[0], idx + [("retryTapIfNoChange", "true")]))
            out.append("- inputText: %s" % q(text))
            if not re.search(r"\$\{[A-Za-z_][A-Za-z0-9_]*\}", text):
                out += block("assertVisible", ["text: %s" % q(literal(text))])
            return out
        if v == "text":
            need(1)
            return ["- inputText: %s" % q(" ".join(r))]
        if v == "tap":
            need(2)
            return block("tapOn", ["point: %s" % q("%s,%s" % (r[0], r[1]))])
        if v == "key":
            need(1)
            if r[0].lower() not in KEYS:
                raise Refuse("%s: no Maestro key for '%s'" % (where, r[0]))
            return ["- pressKey: %s" % KEYS[r[0].lower()]]
        if v == "button":
            need(1)
            if r[0].lower() != "home":
                raise Refuse("%s: no Maestro equivalent for button '%s'" % (where, r[0]))
            return ["- pressKey: Home"]
        if v == "erase":
            n = 9999 if r[:1] == ["--all"] else int(r[0]) if r else 50
            return ["- eraseText: %d" % n]
        if v == "clear":
            need(1)
            return (block("tapOn", sel(r[0], [("retryTapIfNoChange", "true")]))
                    + ["- eraseText: 9999"])
        if v == "swipe":
            need(4)
            ms = int(round(float(r[4]) * 1000)) if len(r) > 4 else 400
            return block("swipe", ["start: %s" % q("%s,%s" % (r[0], r[1])),
                                   "end: %s" % q("%s,%s" % (r[2], r[3])),
                                   "duration: %d" % ms])
        if v == "scrollto":
            need(1)
            d = (r[1] if len(r) > 1 else "down").upper()
            if d not in ("UP", "DOWN", "LEFT", "RIGHT"):
                raise Refuse("%s: unknown scroll direction '%s'" % (where, r[1]))
            return block("scrollUntilVisible", ["element:", "  " + sel(r[0])[0],
                                                "direction: %s" % d])
        if v == "dismiss":
            return ["- hideKeyboard"]
        if v == "expect":
            need(1)
            extra, rest = [], r[1:]
            if rest[:1] in (["enabled"], ["disabled"]):
                extra, rest = [("enabled", "true" if rest[0] == "enabled" else "false")], rest[1:]
            if rest:
                return block("extendedWaitUntil", ["visible:"] + ["  " + x for x in sel(r[0], extra)]
                             + ["timeout: %d" % int(float(rest[0]) * 1000)])
            return block("assertVisible", sel(r[0], extra))
        if v == "expect-not":
            need(1)
            if len(r) > 1:
                return block("extendedWaitUntil", ["notVisible:", "  " + sel(r[0])[0],
                                                   "timeout: %d" % int(float(r[1]) * 1000)])
            return block("assertNotVisible", sel(r[0]))
        if v == "settle":
            return ["- waitForAnimationToEnd"]
        if v == "launch":
            return ["- launchApp: %s" % q(r[0])] if r else ["- launchApp"]
        if v == "kill":
            return ["- stopApp: %s" % q(r[0])] if r else ["- stopApp"]
        if v == "clearstate":
            return ["- clearState"]
        if v == "log":
            return ["# " + " ".join(r)]
        if v == "include":
            need(1)
            return self.convert(self.resolve_include(path, r[0]), seen)
        if v in ("include-if", "include-if-not"):
            need(2)
            inner = self.convert(self.resolve_include(path, r[1]), seen)
            cond = "visible" if v == "include-if" else "notVisible"
            return block("runFlow", ["when:", "  %s:" % cond, "    " + sel(r[0])[0], "commands:"]
                         + ["  " + x for x in inner])
        raise Refuse("%s: '%s' has no Maestro equivalent: %s" % (where, v, line))


HEADER = re.compile(r"^# exported from (\S+\.journey) sha256 ([0-9a-f]{64})$")


def render(jdir, name, app, fc):
    """The flow text for a journey, or raise Refuse."""
    if fc == "1":
        raise Refuse("this app's frames need correcting (the framework's frame-correction "
                     "answer), so a Maestro flow would tap the wrong places. It stays a journey")
    path = os.path.join(jdir, name if name.endswith(".journey") else name + ".journey")
    body = Exporter(jdir).convert(path)
    h = hashlib.sha256(open(path, "rb").read()).hexdigest()
    return path, "\n".join(["# exported from %s sha256 %s" % (os.path.basename(path), h),
                            "# by maestro-drive journey.sh export. Regenerate rather than edit.",
                            "appId: %s" % app, "---"] + body) + "\n"


def verify(flow, jdir, app, fc):
    try:
        text = open(flow, errors="replace").read()
    except OSError as e:
        sys.stderr.write("flow: cannot read %s (%s).\n" % (flow, e))
        return 1
    m = HEADER.match(text.split("\n", 1)[0])
    if not m:
        sys.stderr.write("flow: %s was not exported from a journey (its first line is not "
                         "`# exported from <name>.journey sha256 <hash>`). In a session, flow.sh "
                         "runs only a flow journey.sh export wrote from a promoted journey.\n" % flow)
        return 1
    try:
        path, want = render(jdir, m.group(1), app, fc)
    except Refuse as e:
        sys.stderr.write("flow: %s: %s.\n" % (flow, e))
        return 1
    if text != want:
        sys.stderr.write("flow: %s is not what exporting %s gives today: it was edited, or the "
                         "journey changed. Export it again: journey.sh export %s\n"
                         % (flow, m.group(1), m.group(1)[:-len(".journey")]))
        return 1
    print(path)
    return 0


def main(argv):
    args, opts = [], {}
    it = iter(argv)
    for x in it:
        if x in ("--frame-correction", "--out"):
            opts[x] = next(it, "")
        else:
            args.append(x)
    if opts.get("--frame-correction") not in ("0", "1"):
        sys.stderr.write(__doc__.split("\n\n")[1] + "\n")
        return 2
    if len(args) == 4 and args[0] == "verify":
        return verify(args[1], args[2], args[3], opts["--frame-correction"])
    if len(args) != 3:
        sys.stderr.write(__doc__.split("\n\n")[1] + "\n")
        return 2
    jdir, name, app = args
    try:
        _, text = render(jdir, name, app, opts["--frame-correction"])
    except Refuse as e:
        sys.stderr.write("export: %s. Nothing was written.\n" % e)
        return 1
    if opts.get("--out"):
        os.makedirs(os.path.dirname(os.path.abspath(opts["--out"])), exist_ok=True)
        with open(opts["--out"], "w") as f:
            f.write(text)
        print("wrote %s" % opts["--out"])
    else:
        sys.stdout.write(text)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
