#!/usr/bin/env python3
"""Did the text that was just typed actually land in the field?

Reads a `/viewHierarchy` response on stdin. The check is scoped to the node that
has focus — the field the keystrokes went to — and compares what that field now
holds against what was typed. Exit 0 means it matches, 1 means it does not.

`type` is a tap followed by keystrokes, and both halves fail quietly. A tap that
misses the field types into whatever had focus — that puts a stray character
into another field and the run carries on. A value that arrives
shortened looks like the app truncating it: `text ${USER}` with
`USER="Test User"` typed `Test`, which still filtered a list and still matched
something, so the journey reported success and set the wrong user (item 14).

Two earlier holes, both from checking the whole tree for a substring (item 31):
a field already holding `4001` that a non-searchable dropdown appended `LOC1` to
reads as `4001LOC1`, which *contains* `LOC1`; and a dropdown row whose own label is
`LOC1` puts the string on screen whether or not the field received it. Scoping to
the focused node and comparing its value for equality closes both — `4001LOC1` is
not `LOC1`, and a menu row is not the focused field.

Two things this deliberately does NOT do:

- **A secure field is exempt.** It never shows what it holds, so a PIN that
  arrived perfectly is invisible here; when the focused field is secure this says
  nothing rather than failing a login journey on its own PIN step.
  Secure means element type 50, or a value made only of mask characters: an
  obscured Flutter field reports as type 49 until it has focus (item 179).
  A failure message never prints an `APP_*` value; it names the variable and
  the length instead.
- **Nothing focused means no check.** If no node has focus there is no field to
  read the value from, so this says so and passes rather than falling back to a
  tree-wide search that reads as a check and is not one. A tap that missed onto
  another field is still caught, because that field then has focus and holds the
  wrong value; only a tap onto empty space goes unjudged.

Neither a Flutter field nor a native search field had focus set when measured on
5 Nov 2026, on Maestro 2.12.1, with the keyboard up. So when no node has focus and
the caller says where it tapped, the field at that point is read instead (item 148).
A field that moved when the keyboard came up is no longer at that point, so with no
field there, any field holding exactly the text passes.

What this still does NOT check is what the app then DID with the text. The
dropdown failure behind item 14 puts `LOC1` in the field correctly and commits
`4001` anyway; only an `expect` on the committed value catches that.
"""
import json
import os
import sys

from fieldvalue import fields, holds

SECURE_FIELD = 50
# The field's own content, not the placeholder (which is the hint, not what was
# typed) — matching placeholderValue would pass on an empty field.
CONTENT_KEYS = ("value", "label", "title")


def norm(v):
    return " ".join(str(v).split())


# What an obscured field shows instead of its text. Flutter's obscured
# TextField reports elementType 49 before it has focus and 50 after, and in
# both it shows only these (BACKLOG item 179).
MASK = set("\u2022\u25cf\u2219\u00b7*")


def is_secure(node):
    """A secure field, by its type or by a value made only of mask characters."""
    if node.get("elementType") == SECURE_FIELD:
        return True
    v = norm(node.get("value") or "").replace(" ", "")
    return bool(v) and set(v) <= MASK


def secrets():
    """The conf's APP_* values, other than the bundle id, longest first."""
    out = []
    for k, v in os.environ.items():
        if k.startswith("APP_") and k != "APP_ID" and v:
            out.append((k, v))
    return sorted(out, key=lambda kv: -len(kv[1]))


def redact(text):
    """Replace every APP_* value in text with its name and length.

    A failure message names what was typed and what the field holds, and a
    credential typed through a journey is both (item 179: a PIN printed in
    plain text on a failed check)."""
    text = str(text)
    for k, v in secrets():
        text = text.replace(v, "<%s, %d characters>" % (k, len(v)))
    return text


def field_texts(node):
    for k in CONTENT_KEYS:
        v = node.get(k)
        if v:
            yield norm(v)


def focused(node):
    if node.get("hasFocus"):
        return node
    for c in node.get("children") or []:
        f = focused(c)
        if f is not None:
            return f
    return None


def by_point(root, wanted, raw, x, y):
    """The check when nothing has focus: the field at the tapped point, or any field."""
    all_fields = list(fields(root))
    if not all_fields:
        print("typed: no text field on screen to read the typed value from — passing "
              "without checking (item 148)", file=sys.stderr)
        return 0
    at_point = [f for f in all_fields if holds(f.get("frame") or {}, x, y)]
    candidates = at_point or all_fields
    if any(is_secure(f) for f in candidates):
        return 0
    values = [norm(f.get("value") or "") for f in candidates]
    if wanted in values:
        return 0
    where = "the field at the tapped point holds" if at_point else "no field holds it; they hold"
    print('typed: "%s" did not land as typed: %s %s. A missed tap types into whatever '
          "had focus, and typing into a field that already held a value appends to it."
          % (redact(raw), where, ", ".join('"%s"' % (redact(v) or "(empty)") for v in values)),
          file=sys.stderr)
    return 1


def main():
    if len(sys.argv) not in (2, 4):
        print("usage: typed.py <text> [<x> <y>]   (hierarchy on stdin)", file=sys.stderr)
        return 2
    wanted = norm(sys.argv[1])
    if not wanted:
        return 0
    try:
        root = json.load(sys.stdin)
    except json.JSONDecodeError as e:
        print("typed: hierarchy is not valid JSON (%s)" % e, file=sys.stderr)
        return 2
    root = root.get("axElement", root)

    node = focused(root)
    if node is None and len(sys.argv) == 4:
        return by_point(root, wanted, sys.argv[1], float(sys.argv[2]), float(sys.argv[3]))
    if node is None:
        print("typed: nothing has focus, so there is no field to read the typed "
              "value from — passing without checking (item 31)", file=sys.stderr)
        return 0
    if is_secure(node):
        return 0

    have = list(field_texts(node))
    if wanted in have:
        return 0
    shown = have[0] if have else "(empty)"
    print('typed: the focused field holds "%s", not "%s" — the text did not land '
          "as typed. A missed tap types into whatever had focus, and typing into "
          "a field that already held a value appends to it." % (redact(shown), redact(sys.argv[1])),
          file=sys.stderr)
    return 1


if __name__ == "__main__":
    sys.exit(main())
