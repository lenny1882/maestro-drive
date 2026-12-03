#!/usr/bin/env python3
"""Check and split a sweep's chains file for journey.sh sweep (BACKLOG item 195).

    sweepfile.py <file>

Prints one line per instruction, its words joined by \x1f, and refuses (exit 2,
naming the file and line) before anything runs when a line is not one of:

    set VAR=value (the rest of the line) | chain <name> | start <pattern, the rest of the line> [secs] | run <journey> [VAR=value ...]

`start` and `run` belong to a chain, so they cannot come before the first one.
"""
import re
import shlex
import sys

USAGE = ("  lines are: set VAR=value | chain <name> | start <pattern, the rest of the line> [secs] | "
         "run <journey> [VAR=value ...]\n")


def main(f):
    out, inchain = [], False
    for n, raw in enumerate(open(f, errors="replace"), 1):
        t = raw.strip()
        if not t or t.startswith("#"):
            continue
        if t.split(None, 1)[0] == "set":
            # The rest of the line is the value, spaces and all, as a conf line.
            rest = t.split(None, 1)[1] if len(t.split(None, 1)) > 1 else ""
            if not re.match(r"^[A-Za-z_][A-Za-z0-9_]*=", rest):
                sys.stderr.write("journey: %s:%d: not a sweep line: %s\n%s" % (f, n, t, USAGE))
                return 2
            out.append("\x1f".join(["set", rest]))
            continue
        if t.split(None, 1)[0] == "start" and inchain:
            # The rest of the line is the pattern; a last word of digits is the wait.
            rest = t.split(None, 1)[1].strip() if len(t.split(None, 1)) > 1 else ""
            m = re.match(r"^(.*\S)\s+([0-9]+)$", rest)
            pat, secs = (m.group(1), m.group(2)) if m else (rest, "")
            if not pat:
                sys.stderr.write("journey: %s:%d: not a sweep line: %s\n%s" % (f, n, t, USAGE))
                return 2
            out.append("\x1f".join(["start", pat] + ([secs] if secs else [])))
            continue
        try:
            a = shlex.split(t)
        except ValueError as e:
            sys.stderr.write("journey: %s:%d: %s\n" % (f, n, e))
            return 2
        k = a[0]
        good = ((k == "set" and len(a) == 2 and "=" in a[1])
                or (k == "chain" and len(a) == 2)
                or (k == "start" and len(a) in (2, 3) and inchain)
                or (k == "run" and len(a) >= 2 and inchain and all("=" in x for x in a[2:])))
        if not good:
            sys.stderr.write("journey: %s:%d: not a sweep line: %s\n%s" % (f, n, t, USAGE))
            return 2
        inchain = inchain or k == "chain"
        out.append("\x1f".join(a))
    print("\n".join(out))
    return 0


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.stderr.write(__doc__.split("\n\n")[1] + "\n")
        sys.exit(2)
    sys.exit(main(sys.argv[1]))
