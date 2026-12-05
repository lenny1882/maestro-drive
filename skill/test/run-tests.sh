#!/usr/bin/env bash
# Tests for maestro-drive.
#
# These are the skill's behaviour tests, and they are the ones that matter. They
# run against real hierarchies captured off real devices in test/fixtures/, not
# hand-written JSON, and nothing here touches a device, a network or the real
# config — so they run just as well from ~/.claude/skills/maestro-drive as
# from a checkout, which is what ../test/run-tests.sh uses them for: it installs
# the skill into a throwaway CLAUDE_DIR and runs this file out of the installed
# copy. The packaging tests live in ../test/run-tests.sh; run that one to get
# both.
#
# Fixtures, all captured from live devices:
#   ipad-landscape-keyboard-up   iPad Pro 11-inch, iOS 16.4, landscape-locked
#                                app on a natively-portrait device, keyboard up
#   ipad-landscape-system-alert  the same, showing the notification permission
#                                dialog on first launch after a clean install
#   iphone-portrait-keyboard-up  iPhone 16 Pro, iOS 18.6, keyboard up — the
#                                case where app and device space already agree
#   quadrants-200x100.png        not a device capture: four flat quadrants,
#                                written by hand so a rotation's direction and a
#                                crop's rectangle can both be read back exactly
set -uo pipefail

# Start from a clean environment (BACKLOG item 106). A shell that has sourced a
# project's lib.sh carries that project's conf — APP_ID, DEV, MAC_HOST, LDIR
# and the rest — and config.sh keeps any value already set, so nine tests saw
# the brandco app instead of their own and failed. Rather than unset a list
# that has to follow config.sh, run once more under env -i, keeping only what
# the tests need from outside: PATH, HOME (redirected below, but the real one
# is kept for the cases that ask a login shell), TMPDIR (the only writable
# scratch inside a sandbox), TERM and the locale.
if [ -z "${MAESTRO_DRIVE_CLEAN_ENV:-}" ]; then
  exec env -i MAESTRO_DRIVE_CLEAN_ENV=1 PATH="$PATH" HOME="$HOME" \
    ${TMPDIR:+TMPDIR="$TMPDIR"} ${TERM:+TERM="$TERM"} \
    ${LANG:+LANG="$LANG"} ${LC_ALL:+LC_ALL="$LC_ALL"} \
    bash "${BASH_SOURCE[0]}" "$@"
fi

# grep that reads its whole input (BACKLOG item 106). Under pipefail,
# `writer | drain_grep -q` fails when grep matches, exits, and the writer — bash's
# printf writes one line per write(2) into a pipe — is killed by SIGPIPE on its
# next line: a false FAIL on text that matched. Rare, because it needs the
# scheduler to run grep between two of the writer's writes; seen as two
# different tests failing once each in five runs. Assertions on a variable use
# a here-string instead; this is for the ones that pipe a command.
drain_grep() { local r=0; grep "$@" || r=$?; cat > /dev/null; return "$r"; }

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
FIX="$REPO/test/fixtures"

# Scratch, and HOME redirected with it: nothing here may touch the real config
# or the real ~/.ssh.
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
# The real one, kept before HOME is redirected: remote/javahome.sh asks the
# login shell where its JDK is, and the login shell's init is in the user's own
# home. A case that needs a real machine's real answer uses this (item 95).
REAL_HOME=$HOME
export HOME="$TMP/home"; mkdir -p "$HOME"
# $TMPDIR with it: config.sh remembers the conf it found under $LDIR, which
# defaults to $TMPDIR (item 71), and a case that sources config.sh without
# setting LDIR would otherwise write that into the real session scratch.
export TMPDIR="$TMP/scratch"; mkdir -p "$TMPDIR"
R="python3 $REPO/bin/resolve.py"

IPAD="--width 1194 --height 834"
IPHONE="--width 402 --height 874"

pass=0; fail=0
ok(){ printf '  ok    %s\n' "$1"; pass=$((pass+1)); }
no(){ printf '  FAIL  %s\n    %s\n' "$1" "$2"; fail=$((fail+1)); }

echo "sanity"
for f in "$REPO"/bin/*.sh "$REPO"/hooks/*.sh; do
  bash -n "$f" && ok "$(basename "$f") parses" || no "$(basename "$f") parses" "syntax error"
done
# The runner modules are POSIX sh, and the template's stubs are the shape every
# new module starts from — a syntax error in one is a module nobody can copy.
for f in "$REPO"/runners/*/*.sh; do
  [ -r "$f" ] || continue
  n="runners/$(basename "$(dirname "$f")")/$(basename "$f")"
  sh -n "$f" && ok "$n parses" || no "$n parses" "syntax error"
done
# A duplicate case label is silent: `case` takes the first arm and the second is
# dead, so a verb the contract names answers "unknown verb" while the file looks
# like it implements it. Both platform modules once carried one —
# `container)` twice, with `data-container` unreachable behind it (item 94, 5.3).
for f in "$REPO"/runners/*/platform.sh; do
  [ -r "$f" ] || continue
  n="runners/$(basename "$(dirname "$f")")/platform.sh"
  dup=$(grep -oE '^[a-z][a-z0-9|-]*\)' "$f" | tr -d ')' | tr '|' '\n' | sort | uniq -d | tr '\n' ' ')
  [ -z "$dup" ] && ok "$n has no duplicate case label" \
    || no "$n has no duplicate case label" "these appear twice: $dup"
done
# Every verb runners/README.md's table names has to be reachable in the two
# modules that claim to implement it. Refusing with exit 2 counts — answering
# "unknown verb" does not.
for m in ios ios-device android; do
  f="$REPO/runners/$m/platform.sh"
  [ -r "$f" ] || continue
  have=$(grep -oE '^[a-z][a-z0-9|-]*\)' "$f" | tr -d ')' | tr '|' '\n')
  miss=
  for v in claim devices boot shutdown install installed-info container \
           data-container prefs-read prefs-flush orientations screenshot \
           driver-up driver-down driver-scan uninstall locked last-used \
           capture-cmd launch kill driver-idle; do
    printf '%s\n' "$have" | drain_grep -qx "$v" || miss="$miss $v"
  done
  [ -z "$miss" ] && ok "runners/$m/platform.sh answers every contract verb" \
    || no "runners/$m/platform.sh answers every contract verb" "missing:$miss"
done
python3 -c "import py_compile,sys; py_compile.compile('$REPO/bin/resolve.py', doraise=True)" \
  && ok "resolve.py compiles" || no "resolve.py compiles" "syntax error"
for f in ipad-landscape-keyboard-up ipad-landscape-system-alert iphone-portrait-keyboard-up; do
  python3 -c "import json,sys; json.load(open('$FIX/$f.json'))" >/dev/null 2>&1 \
    && ok "fixture $f is valid JSON" || no "fixture $f is valid JSON" "will not parse"
done

echo
echo "system coordinate space (landscape-locked app on a portrait device)"
# iOS draws the status bar, alerts and the keyboard in the device's native
# portrait space while the app draws in its own landscape one. Before this was
# handled, tapon on a permission dialog resolved a point in the wrong space and
# missed in silence. 664.8,474.5 is not arithmetic — it is the tap that was
# confirmed to dismiss the dialog, twice.
got=$($R "^Allow$" $IPAD --point < "$FIX/ipad-landscape-system-alert.json" 2>&1)
[ "$got" = "664.8 474.5" ] \
  && ok "alert Allow resolves to the tap that works" \
  || no "alert Allow resolves to the tap that works" "got '$got', want '664.8 474.5'"

$R "^Allow$" $IPAD --explain < "$FIX/ipad-landscape-system-alert.json" 2>&1 | drain_grep -q "system space" \
  && ok "--explain shows the system-space step" || no "--explain shows the system-space step" "no mention of it"

# The status bar is the tell, and the clock inside it is the checkable part:
# reported at 815,16 in native space, it has to land in the 24-point strip
# across the top of the app's UI once transformed.
clock=$($R "^[0-9]{1,2}:[0-9]{2} (AM|PM)$" $IPAD --point < "$FIX/ipad-landscape-system-alert.json" 2>&1)
awk -v c="$clock" 'BEGIN{split(c,p," "); exit !(p[2] > 0 && p[2] < 24)}' \
  && ok "the status bar clock lands in the app's top strip" \
  || no "the status bar clock lands in the app's top strip" "got '$clock', want y under 24"

# An upright app must be left completely alone.
got=$($R "^SCAN$" $IPHONE --point < "$FIX/iphone-portrait-keyboard-up.json" 2>&1)
[ "$got" = "201 262.6" ] \
  && ok "iPhone frames are untouched" || no "iPhone frames are untouched" "got '$got', want '201 262.6'"
$R "^SCAN$" $IPHONE --explain < "$FIX/iphone-portrait-keyboard-up.json" 2>&1 | drain_grep -q "system space" \
  && no "iPhone gets no system transform" "one was applied" || ok "iPhone gets no system transform"

echo
echo "keyboard guard"
# Item 30: use the keyboard's POSITION when it is in the screen's space (its
# width matches the screen width) and its SIZE only when it is not (an iPad's
# native space). A keyboard parked at or below the bottom edge covers nothing
# and produces no band. band() takes the fixture, screen_w and screen_h.
band(){ python3 - "$1" "$2" "$3" <<PY
import json,sys,importlib.util
s=importlib.util.spec_from_file_location("r","$REPO/bin/resolve.py")
r=importlib.util.module_from_spec(s); s.loader.exec_module(r)
b=r.keyboard_band(json.load(open(sys.argv[1]))["axElement"], float(sys.argv[2]), float(sys.argv[3]))
print("None" if b is None else int(b))
PY
}
b=$(band "$FIX/ipad-landscape-keyboard-up.json" 1194 834)
[ "$b" = "409" ] && ok "iPad keyboard band top is 409 (native space, size path)" || no "iPad keyboard band top is 409 (native space, size path)" "got $b"
# The iPhone fixture is item 30's own case: the menu is open and the keyboard is
# parked off-screen at y=874/946 on an 874-point screen, covering nothing. The
# old size-only code produced a phantom band at 569 and refused taps on a screen
# the keyboard was not covering; the fix reads the position and produces no band.
b=$(band "$FIX/iphone-portrait-keyboard-up.json" 402 874)
[ "$b" = "None" ] && ok "iPhone: a keyboard parked off-screen produces no band (item 30)" || no "iPhone: a keyboard parked off-screen produces no band (item 30)" "got $b"
# The other direction must still hold: a keyboard genuinely up still produces a
# band and still refuses a covered element. Two synthetic fixtures, one per code
# path, each with a keyboard up and a target beneath it — the real fixtures no
# longer carry an up keyboard (the iPhone one is parked off-screen, the iPad one
# is all keys below the band). kb-pos: full-width keyboard, position path, top
# 569. kb-size: iPad native-space keyboard (width 425 ≠ screen 1194), size path,
# top 409.
printf '%s' '{"axElement":{"elementType":0,"frame":{"X":0,"Y":0,"Width":402,"Height":874},"children":[
 {"elementType":19,"label":"SystemInputAssistantView","frame":{"X":0,"Y":569,"Width":402,"Height":48}},
 {"elementType":19,"label":"UIKeyboardLayoutStar","frame":{"X":0,"Y":617,"Width":402,"Height":257}},
 {"elementType":9,"label":"SETTINGS","frame":{"X":0,"Y":700,"Width":200,"Height":44}},
 {"elementType":9,"label":"SEARCH","frame":{"X":0,"Y":100,"Width":200,"Height":44}}]}}' > "$TMP/kb-pos.json"
printf '%s' '{"axElement":{"elementType":0,"frame":{"X":0,"Y":0,"Width":1194,"Height":834},"children":[
 {"elementType":19,"label":"SystemInputAssistantView","frame":{"X":373,"Y":0,"Width":55,"Height":1194}},
 {"elementType":19,"label":"UIKeyboardLayoutStar","frame":{"X":3,"Y":0,"Width":370,"Height":1194}},
 {"elementType":9,"label":"SUBMIT","frame":{"X":100,"Y":500,"Width":200,"Height":44}}]}}' > "$TMP/kb-size.json"
b=$(band "$TMP/kb-pos.json" 402 874)
[ "$b" = "569" ] && ok "a keyboard genuinely up (full-width, top 569) still produces a band" || no "a keyboard genuinely up (full-width, top 569) still produces a band" "got $b"
b=$(band "$TMP/kb-size.json" 1194 834)
[ "$b" = "409" ] && ok "a keyboard in native space (size path, top 409) still produces a band" || no "a keyboard in native space (size path, top 409) still produces a band" "got $b"

# The regression: SCAN sits at the very top of the iPad screen and was being
# refused as covered, which made every keyboard screen on iPad undriveable.
$R "^SCAN$" $IPAD < "$FIX/ipad-landscape-keyboard-up.json" 2>&1 | drain_grep -q "UNDER THE KEYBOARD" \
  && no "iPad: SCAN at the top is tappable" "still refused" || ok "iPad: SCAN at the top is tappable"
$R "^SEARCH$" $IPAD --point < "$FIX/ipad-landscape-keyboard-up.json" >/dev/null 2>&1 \
  && ok "iPad: SEARCH above the keyboard is tappable" || no "iPad: SEARCH above the keyboard is tappable" "refused"

# The other direction: the guard must still fire on something genuinely covered.
$R "^SETTINGS" $IPHONE < "$FIX/iphone-portrait-keyboard-up.json" 2>&1 | drain_grep -q "UNDER THE KEYBOARD" \
  && no "iPhone: with the keyboard parked off-screen, the tab bar is not refused as covered (item 30)" "still refused" \
  || ok "iPhone: with the keyboard parked off-screen, the tab bar is not refused as covered (item 30)"
$R "^SEARCH$" $IPHONE < "$FIX/iphone-portrait-keyboard-up.json" 2>&1 | drain_grep -q "UNDER THE KEYBOARD" \
  && no "iPhone: SEARCH above the keyboard is tappable" "wrongly refused" || ok "iPhone: SEARCH above the keyboard is tappable"

# A refusal nobody believes is a refusal nobody obeys. Overridden as a false
# positive, one sends a stray character into the field underneath, so the
# message carries the arithmetic behind it.
# Collapsed to one line first: the message is wrapped for reading, so a phrase
# can fall across two lines and a literal match would miss it.
msg=$($R "^SETTINGS" --width 402 --height 874 --point < "$TMP/kb-pos.json" 2>&1 | tr '\n' ' ' | tr -s ' ')
case "$msg" in
  *"top edge is y=569"*) ok "the refusal gives the edge it measured against" ;;
  *) no "the refusal gives the edge it measured against" "said: $msg" ;;
esac
case "$msg" in
  *"UIKeyboardLayoutStar"*|*"SystemInputAssistantView"*)
    ok "the refusal names the containers the band came from" ;;
  *) no "the refusal names the containers the band came from" "no container named" ;;
esac
# On the position path the message says the top edge is the reported one because
# the keyboard spans the full screen width — so no phantom-position mistake.
case "$msg" in
  *"full screen width"*) ok "the position-path refusal says why the reported edge is trusted" ;;
  *) no "the position-path refusal says why the reported edge is trusted" "not explained" ;;
esac
# The size path still explains itself: the keyboard reports its position in the
# device's own space, so only the size was used. Measured on the native-space
# (iPad) fixture, where that path is taken.
msg_sz=$($R "^SUBMIT" --width 1194 --height 834 --point < "$TMP/kb-size.json" 2>&1 | tr '\n' ' ' | tr -s ' ')
case "$msg_sz" in
  *"sizes, not positions"*) ok "the size-path refusal says why only the size was used" ;;
  *) no "the size-path refusal says why only the size was used" "not explained: $msg_sz" ;;
esac
# The method this used to point at commits the wrong row — item 14 measured it.
case "$msg" in
  *"filter"*|*"press return"*|*"key return"*)
    no "the refusal does not send anyone to filter-then-return" "it still does" ;;
  *) ok "the refusal does not send anyone to filter-then-return" ;;
esac
case "$msg" in
  *"expect"*) ok "the refusal says to assert what the tap did" ;;
  *) no "the refusal says to assert what the tap did" "no assert advice" ;;
esac

# Item 53: a target in the prediction bar band is named as UNDER THE PREDICTION
# BAR, not just "the keyboard". The prediction bar sits between y=569 and y=617
# in kb-pos.json; an element at y=580 falls in that band.
printf '%s' '{"axElement":{"elementType":0,"frame":{"X":0,"Y":0,"Width":402,"Height":874},"children":[
 {"elementType":19,"label":"SystemInputAssistantView","frame":{"X":0,"Y":569,"Width":402,"Height":48}},
 {"elementType":19,"label":"UIKeyboardLayoutStar","frame":{"X":0,"Y":617,"Width":402,"Height":257}},
 {"elementType":9,"label":"LOC1","frame":{"X":50,"Y":580,"Width":200,"Height":30}},
 {"elementType":9,"label":"SETTINGS","frame":{"X":0,"Y":700,"Width":200,"Height":44}},
 {"elementType":9,"label":"SEARCH","frame":{"X":0,"Y":100,"Width":200,"Height":44}}]}}' > "$TMP/kb-predict.json"
msg=$($R "^LOC1$" --width 402 --height 874 --point < "$TMP/kb-predict.json" 2>&1 | tr '\n' ' ' | tr -s ' ')
case "$msg" in
  *"PREDICTION BAR"*) ok "a target in the prediction bar band is named as such (item 53)" ;;
  *"UNDER THE KEYBOARD"*) no "a target in the prediction bar band is named as such (item 53)" "got: UNDER THE KEYBOARD" ;;
  *) no "a target in the prediction bar band is named as such (item 53)" "got: $msg" ;;
esac
# A target further down is still "UNDER THE KEYBOARD"
msg=$($R "^SETTINGS" --width 402 --height 874 --point < "$TMP/kb-predict.json" 2>&1 | tr '\n' ' ' | tr -s ' ')
case "$msg" in
  *"UNDER THE KEYBOARD"*) ok "a target under the keyboard proper is still named as such" ;;
  *"PREDICTION BAR"*) no "a target under the keyboard proper is still named as such" "wrongly said prediction bar" ;;
  *) no "a target under the keyboard proper is still named as such" "got: $msg" ;;
esac

# Off screen is the other refusal, and it has the same problem: "scroll it into
# view" does not say which way or how far.
msg=$($R "Typing Predictions" $IPHONE --point < "$FIX/iphone-portrait-keyboard-up.json" 2>&1 | tr '\n' ' ' | tr -s ' ')
case "$msg" in
  *"402x874"*"19.0 points below"*) ok "off screen says by how much, and which way" ;;
  *) no "off screen says by how much, and which way" "said: $msg" ;;
esac
case "$msg" in
  *"0,0 0x0"*) ok "off screen warns about a node off a scrolling viewport" ;;
  *) no "off screen warns about a node off a scrolling viewport" "not mentioned" ;;
esac

# find --explain is the read that precedes the tap, so it carries the same
# reasoning rather than only the one-line warning.
out=$($R "^SETTINGS" $IPHONE --explain < "$TMP/kb-pos.json" 2>&1)
case "$out" in
  *"top edge is y=569"*) ok "the listing explains the warning too, not just the refusal" ;;
  *) no "the listing explains the warning too, not just the refusal" "only the headline" ;;
esac

# --anyway is still the way past it, and must not have become harder to find.
$R "^SETTINGS" $IPHONE --point --anyway < "$TMP/kb-pos.json" >/dev/null 2>&1 \
  && ok "--anyway still overrides the refusal" || no "--anyway still overrides the refusal" "refused anyway"

echo
echo "screenshot orientation and cropping"
# A landscape-locked app on a natively-portrait iPad gets its picture back on
# its side. Which way to turn it is the same status-bar reading that separates
# system space from app space, so there is one detection, not two — and these
# are the degrees that were confirmed by rotating the simulator both ways and
# looking at the result.
got=$($R --width 1194 --height 834 --space < "$FIX/ipad-landscape-system-alert.json" 2>&1)
[ "$got" = "landscapeLeft 270" ] \
  && ok "iPad landscapeLeft asks for 270 degrees" \
  || no "iPad landscapeLeft asks for 270 degrees" "got '$got'"

got=$($R $IPHONE --space < "$FIX/iphone-portrait-keyboard-up.json" 2>&1)
[ "$got" = "upright 0" ] \
  && ok "an upright screen asks for no rotation" || no "an upright screen asks for no rotation" "got '$got'"

# --rect is what a crop is aimed with, so it gives the frame rather than the
# centre, and unlike --point it does not refuse a node the keyboard covers:
# cropping a picture to a covered element is fine, tapping it is not.
got=$($R "^SCAN$" $IPHONE --rect < "$FIX/iphone-portrait-keyboard-up.json" 2>&1)
[ "$got" = "15 131.5 372 262.2" ] \
  && ok "--rect gives the frame, not the centre" || no "--rect gives the frame, not the centre" "got '$got'"

$R "SEARCH" $IPHONE --rect < "$FIX/iphone-portrait-keyboard-up.json" >/dev/null 2>&1
[ $? = 4 ] && ok "--rect refuses an ambiguous pattern" || no "--rect refuses an ambiguous pattern" "did not exit 4"

# bin/img.sh, offline. It picks a backend at run time and the only one that is
# guaranteed lives on the Mac, so the cases below are skipped rather than failed
# on a machine with no local image tool — a test that needs the network would be
# no test at all.
IMG="$REPO/bin/img.sh"
PNG="$FIX/quadrants-200x100.png"
got=$("$IMG" --size "$PNG" 2>&1)
[ "$got" = "200 100" ] && ok "--size reads a PNG header without decoding it" \
  || no "--size reads a PNG header without decoding it" "got '$got'"

if command -v magick >/dev/null 2>&1 || command -v convert >/dev/null 2>&1 || command -v sips >/dev/null 2>&1; then
  # One pixel, decoded here rather than with another tool: for a 1x1 image every
  # PNG filter reduces to the sample itself, so this is exact whatever the
  # backend chose to write.
  topleft() {
    python3 -c '
import struct, sys, zlib
d = open(sys.argv[1], "rb").read()
i, idat, plte, ct = 8, b"", b"", 0
while i < len(d):
    n = struct.unpack(">I", d[i:i+4])[0]; t = d[i+4:i+8]; b = d[i+8:i+8+n]; i += 12 + n
    if t == b"IHDR": ct = b[9]
    elif t == b"PLTE": plte = b
    elif t == b"IDAT": idat += b
s = zlib.decompress(idat)[1:]
if ct == 3: print(*plte[s[0]*3:s[0]*3+3])
elif ct in (0, 4): print(s[0], s[0], s[0])
else: print(s[0], s[1], s[2])' "$1"
  }
  # Quadrants: top-left black, top-right red, bottom-left green.
  for spec in "270 255 0 128 the right edge comes up to the top" \
              "90 0 255 128 the left edge comes up to the top"; do
    set -- $spec; deg=$1; want="$2 $3 $4"; shift 4; what="$*"
    cp "$PNG" "$TMP/r.png"
    "$IMG" "$TMP/r.png" --rotate "$deg" >/dev/null 2>&1
    dims=$("$IMG" --size "$TMP/r.png")
    "$IMG" "$TMP/r.png" --out "$TMP/px.png" --crop 0,0,1,1 >/dev/null 2>&1
    got="$(topleft "$TMP/px.png" 2>&1)"
    { [ "$dims" = "100 200" ] && [ "$got" = "$want" ]; } \
      && ok "rotate $deg: $what" \
      || no "rotate $deg: $what" "got ${dims} and pixel '$got', want '100 200' and '$want'"
  done

  cp "$PNG" "$TMP/c.png"
  "$IMG" "$TMP/c.png" --crop 10,20,50,30 >/dev/null 2>&1
  got=$("$IMG" --size "$TMP/c.png")
  [ "$got" = "50 30" ] && ok "crop cuts exactly the rectangle asked for" \
    || no "crop cuts exactly the rectangle asked for" "got '$got', want '50 30'"

  # Rotate first, then crop: the rectangle is read against the upright picture,
  # which is the only order that lets app-space points be used unchanged.
  cp "$PNG" "$TMP/rc.png"
  "$IMG" "$TMP/rc.png" --rotate 90 --crop 0,0,80,150 >/dev/null 2>&1
  got=$("$IMG" --size "$TMP/rc.png")
  [ "$got" = "80 150" ] && ok "a crop is measured against the rotated picture" \
    || no "a crop is measured against the rotated picture" "got '$got', want '80 150'"

  # ImageMagick narrows an over-wide rectangle and sips slides it — 1748x180
  # against 1750x180 when it was measured. Clamped here so the two agree.
  cp "$PNG" "$TMP/ov.png"
  "$IMG" "$TMP/ov.png" --crop 150,80,100,100 >/dev/null 2>&1
  got=$("$IMG" --size "$TMP/ov.png")
  [ "$got" = "50 20" ] && ok "a rectangle past the edge is trimmed, not slid" \
    || no "a rectangle past the edge is trimmed, not slid" "got '$got', want '50 20'"

  cp "$PNG" "$TMP/s.png"
  "$IMG" "$TMP/s.png" --scale 25 >/dev/null 2>&1
  got=$("$IMG" --size "$TMP/s.png")
  [ "$got" = "50 25" ] && ok "scale shrinks by percentage" \
    || no "scale shrinks by percentage" "got '$got', want '50 25'"

  cp "$PNG" "$TMP/n.png"
  "$IMG" "$TMP/n.png" --out "$TMP/n2.png" >/dev/null 2>&1
  cmp -s "$PNG" "$TMP/n2.png" && ok "no operations copies the file untouched" \
    || no "no operations copies the file untouched" "the bytes changed"
else
  echo "  skip  bin/img.sh pixel tests — no local image tool (the Mac backend is not used here)"
fi

"$IMG" "$PNG" --out "$TMP/z.png" --rotate 45 >/dev/null 2>&1
[ $? = 2 ] && ok "img.sh refuses a rotation that is not a quarter turn" \
  || no "img.sh refuses a rotation that is not a quarter turn" "did not exit 2"
"$IMG" "$PNG" --out "$TMP/z.png" --crop 300,0,10,10 >/dev/null 2>&1
[ $? = 2 ] && ok "img.sh refuses an origin outside the picture" \
  || no "img.sh refuses an origin outside the picture" "did not exit 2"

echo
echo "cli contract"
$R "^definitely not on this screen$" $IPAD < "$FIX/ipad-landscape-keyboard-up.json" >/dev/null 2>&1
rc=$?; [ "$rc" = 3 ] && ok "no match exits 3" || no "no match exits 3" "exit was $rc"
# SEARCH is both a button and a tab on the iPhone search screen.
$R "SEARCH" $IPHONE --point < "$FIX/iphone-portrait-keyboard-up.json" >/dev/null 2>&1
rc=$?; [ "$rc" = 4 ] && ok "an ambiguous pattern exits 4 rather than guessing" || no "an ambiguous pattern exits 4 rather than guessing" "exit was $rc"
$R "^SETTINGS" $IPHONE --point < "$TMP/kb-pos.json" >/dev/null 2>&1
rc=$?; [ "$rc" = 5 ] && ok "an untappable match exits 5" || no "an untappable match exits 5" "exit was $rc"
$R "^SETTINGS" $IPHONE --point --anyway < "$TMP/kb-pos.json" >/dev/null 2>&1 \
  && ok "--anyway overrides it" || no "--anyway overrides it" "still refused"

echo
echo "truncated labels are marked (item 33)"
# tree.py truncates at 60 chars, resolve.py at 50. Both must show … when cut.
long='{"axElement":{"elementType":0,"frame":{"X":0,"Y":0,"Width":402,"Height":874},"children":[
 {"elementType":9,"label":"ABCDEFGHIJ ABCDEFGHIJ ABCDEFGHIJ ABCDEFGHIJ ABCDEFGHIJ ABCDEFGHIJ EXTRA","frame":{"X":10,"Y":10,"Width":100,"Height":44}}]}}'
treeout=$(printf '%s' "$long" | python3 "$REPO/bin/tree.py" 2>&1)
case "$treeout" in
  *"…"*) ok "tree.py appends … when a label is cut" ;;
  *) no "tree.py appends … when a label is cut" "no ellipsis in: $treeout" ;;
esac
resolveout=$(printf '%s' "$long" | $R "ABCDEFGHIJ" --width 402 --height 874 2>&1)
case "$resolveout" in
  *"…"*) ok "resolve.py appends … when a label is cut" ;;
  *) no "resolve.py appends … when a label is cut" "no ellipsis in: $resolveout" ;;
esac

echo
echo "journey lines: split first, then expand"
# The order is the defect from BACKLOG.md item 14. Expanding the file and then
# splitting it turned USER="Test User" into two arguments and dropped the
# second, so `text ${USER}` typed "Test" — which still filtered the list and
# still matched something, and set a device to the wrong user for a session.
J="python3 $REPO/bin/jtok.py"
toks() { printf '%s' "$1" | $J | tr '\0' '|'; }   # NULs are hard to eyeball

got=$(U="Test User" toks 'text ${U}')
[ "$got" = "text|Test User" ] \
  && ok "a value with a space stays one argument" \
  || no "a value with a space stays one argument" "got '$got', want 'text|Test User'"

got=$(P="Camden Road" toks 'tapon "^${P} Store$"')
[ "$got" = "tapon|^Camden Road Store$" ] \
  && ok "a variable inside a quoted pattern does not break it" \
  || no "a variable inside a quoted pattern does not break it" "got '$got'"

# Unset stays as written. Becoming an empty string would type nothing and carry
# on, which is the same silent-success failure in a different disguise.
got=$(toks 'text ${NOT_SET_ANYWHERE}')
[ "$got" = 'text|${NOT_SET_ANYWHERE}' ] \
  && ok "an unset variable is left alone rather than emptied" \
  || no "an unset variable is left alone rather than emptied" "got '$got'"

got=$(N="two # three" toks 'log ${N}')
[ "$got" = "log|two # three" ] \
  && ok "a # inside a value is not treated as a comment" \
  || no "a # inside a value is not treated as a comment" "got '$got'"

got=$(toks 'type "^Field$" "a b c"')
[ "$got" = 'type|^Field$|a b c' ] \
  && ok "quoting still works as it always did" || no "quoting still works as it always did" "got '$got'"

printf '%s' 'text "unbalanced' | $J >/dev/null 2>&1
[ $? = 2 ] && ok "an unparseable line fails rather than guessing" \
  || no "an unparseable line fails rather than guessing" "did not exit 2"

# The PIN is the reason this matters beyond argument counts: the journey runner
# echoes each line as written, and it used to echo the expanded one.
got=$(APP_PIN=9999 toks 'type "^Passcode$" ${APP_PIN}')
case "$got" in *9999*) ok "the value still reaches the verb" ;;
  *) no "the value still reaches the verb" "got '$got'" ;; esac

echo
echo "app notes carry how well they are known"
# Five notes have turned out to be wrong and every one was written from a single
# sighting stated as fact, two of them inside this skill's own example notes.
# The marker is required so that nobody can decline to answer the question.
NOTES="$TMP/proj/maestro/app-notes.md"
mkdir -p "$TMP/proj"
cat > "$TMP/proj/.maestro-drive.conf" <<'CONF'
: "${MAC_HOST:=nowhere}"
: "${MAC_FQDN:=nowhere.invalid}"
: "${APP_ID:=com.example.notes}"
: "${APP_SECRET:=hunter2}"
CONF
N() { (cd "$TMP/proj" && MAESTRO_DRIVE_CONF="$TMP/proj/.maestro-drive.conf" "$REPO/bin/notes.sh" "$@"); }

N init >/dev/null 2>&1
[ -s "$NOTES" ] && ok "notes.sh init writes the file from the template" \
  || no "notes.sh init writes the file from the template" "nothing was created"

N add "screen quirks" "the tab bar is 80 points tall" --measured >/dev/null 2>&1
grep -q ", measured) the tab bar is 80 points tall" "$NOTES" \
  && ok "a measured note is stamped measured" \
  || no "a measured note is stamped measured" "$(grep -n 'tab bar' "$NOTES" 2>&1 | head -1)"

N add "screen quirks" "the dropdown seems not to raise the keyboard" --once >/dev/null 2>&1
grep -q ", seen once) the dropdown seems not to raise" "$NOTES" \
  && ok "--once is recorded as seen once" || no "--once is recorded as seen once" "not stamped"

N add "screen quirks" "filtering is on, from the widget source" --inferred >/dev/null 2>&1
grep -q ", inferred) filtering is on" "$NOTES" \
  && ok "--inferred is recorded" || no "--inferred is recorded" "not stamped"

# The whole mechanism rests on this: a default would make every note claim the
# same confidence, which is the state being fixed.
out=$(N add "screen quirks" "no marker given" 2>&1); rc=$?
[ "$rc" = 2 ] && ok "a note with no confidence is refused" \
  || no "a note with no confidence is refused" "exited $rc"
case "$out" in *--measured*--once*) ok "the refusal names the choices" ;;
  *) no "the refusal names the choices" "got '$out'" ;; esac
grep -q "no marker given" "$NOTES" \
  && no "nothing is written when it is refused" "the text was appended anyway" \
  || ok "nothing is written when it is refused"

out=$(N add "screen quirks" "made up" --probably 2>&1); rc=$?
[ "$rc" = 2 ] && ok "an unknown confidence is refused" || no "an unknown confidence is refused" "exited $rc"

# The credential guard predates this and must still hold with the new argument
# in place — a marker is no reason to start writing secrets into a committed file.
out=$(N add "known test data" "the PIN is hunter2" --measured 2>&1); rc=$?
[ "$rc" = 3 ] && ok "a note quoting a conf value is still refused" \
  || no "a note quoting a conf value is still refused" "exited $rc"
grep -q "hunter2" "$NOTES" \
  && no "the credential never reaches the file" "it was written" \
  || ok "the credential never reaches the file"

# A new section that nearly duplicates an existing heading warns and names the
# closest one, at the moment of writing (item 52). "screen qwirks" does not
# substring-match "Screen quirks", so it would silently start a rival section.
out=$(N add "screen qwirks" "a typo'd heading" --measured 2>&1)
case "$out" in
  *"NEW section 'screen qwirks'"*"Screen quirks"*) ok "a near-miss new section warns and names the closest heading (item 52)" ;;
  *) no "a near-miss new section warns and names the closest heading (item 52)" "got: $out" ;;
esac
# A genuinely new, unrelated section is not warned about, or the warning is noise.
out=$(N add "teleporter latency" "warp factor 9" --measured 2>&1)
case "$out" in
  *"closest existing"*) no "a genuinely new section is not warned about" "cried wolf: $out" ;;
  *) ok "a genuinely new section is not warned about" ;;
esac

echo
echo "contradiction checker (item 19)"
# A synthetic notes file with a known contradiction: two notes under the same
# heading, about the same named control, one affirming and one negating.
cat > "$TMP/contra-notes.md" <<'NOTES'
## Screen quirks

- (2026-08-12, measured) Select Store filters the list when you type.
- (2026-08-12, measured) Select Store does not filter — typing leaves the list unchanged.
NOTES
out=$(python3 "$REPO/bin/notes_check.py" < "$TMP/contra-notes.md" 2>&1); rc=$?
[ "$rc" = 1 ] && case "$out" in *CONTRADICTION*"Select Store"*"filter"*) true ;; *) false ;; esac \
  && ok "two notes about the same control with opposite verbs are caught" \
  || no "two notes about the same control with opposite verbs are caught" "rc=$rc: $out"

# A superseded note (strikethrough) is skipped — no false positive.
cat > "$TMP/contra-super.md" <<'NOTES'
## Screen quirks

- (2026-08-12, measured) ~~Select Store filters the list.~~ **WRONG — see below.**
- (2026-08-12, measured) Select Store does not filter.
NOTES
out=$(python3 "$REPO/bin/notes_check.py" < "$TMP/contra-super.md" 2>&1); rc=$?
[ "$rc" = 0 ] && ok "a superseded (strikethrough/wrong) note is skipped" \
  || no "a superseded (strikethrough/wrong) note is skipped" "rc=$rc: $out"

# Notes about different controls are not compared even if verbs clash.
cat > "$TMP/contra-diff.md" <<'NOTES'
## Screen quirks

- (2026-08-12, measured) The keyboard works fine here.
- (2026-08-12, measured) The tab bar does not work on iPad.
NOTES
out=$(python3 "$REPO/bin/notes_check.py" < "$TMP/contra-diff.md" 2>&1); rc=$?
[ "$rc" = 0 ] && ok "notes about different subjects are not flagged" \
  || no "notes about different subjects are not flagged" "rc=$rc: $out"

# CONTESTED notes are reported as contested, not as contradictions.
cat > "$TMP/contra-contested.md" <<'NOTES'
## Does this app report bounds correctly?

- (2026-08-12) **CONTESTED** iPad Pro controls need the transform — worked on 12 Aug.
- (2026-08-21) **CONTESTED** iPad Pro controls did nothing with the transform.
NOTES
out=$(python3 "$REPO/bin/notes_check.py" < "$TMP/contra-contested.md" 2>&1); rc=$?
case "$out" in
  *"0 contradiction"*"1 contested"*) ok "CONTESTED notes are reported as contested, not contradictions" ;;
  *) no "CONTESTED notes are reported as contested, not contradictions" "got: $out" ;;
esac

echo
echo "docs mirror: surfaces its known-wrong claims (item 55)"
# The mirror flatly denies physical-iOS support the skill has; a claim believed
# twice. docs-check.sh carries a maintained known-wrong list, gated on the pinned
# version so a refresh to a new mirror drops corrections that may not apply.
mkdir -p "$TMP/dckit/bin" "$TMP/dckit/docs"
cp "$REPO/bin/docs-check.sh" "$TMP/dckit/bin/"
printf '_ssh(){ echo 2.8.0; }\nMAC_HOST=x; MAC_FQDN=x; APP_ID=x; SSH_OPTS=(-o X=y)\n' > "$TMP/dckit/bin/lib.sh"

printf 'MAESTRO_VERSION=2.12.1\nMIRRORED=2026-11-05\nPAGES=163\n' > "$TMP/dckit/docs/VERSION"
out=$(bash "$TMP/dckit/bin/docs-check.sh" --quiet 2>&1)
case "$out" in
  *"KNOWN-WRONG"*"physical iOS"*"device.sh"*) ok "the pinned mirror's physical-iOS denial is surfaced as known-wrong" ;;
  *) no "the pinned mirror's physical-iOS denial is surfaced as known-wrong" "got: $out" ;;
esac

printf 'MAESTRO_VERSION=9.9.9\nMIRRORED=2027-01-01\nPAGES=154\n' > "$TMP/dckit/docs/VERSION"
out=$(bash "$TMP/dckit/bin/docs-check.sh" --quiet 2>&1)
case "$out" in
  *"KNOWN-WRONG"*) no "the known-wrong list is gated on the pinned version" "printed for the wrong version" ;;
  *) ok "the known-wrong list is gated on the pinned version" ;;
esac
# A refresh turned that list off without a word (item 129), so the gate says so.
case "$out" in
  *"last checked against Maestro 2.12.1, this mirror is 9.9.9"*) ok "a mirror past the known-wrong list says the list needs re-checking" ;;
  *) no "a mirror past the known-wrong list says the list needs re-checking" "got: $out" ;;
esac

echo
echo "reading typed text back"
# `type` is a tap plus keystrokes and both halves fail quietly. The check is
# scoped to the FOCUSED field (item 31): the whole-tree substring search it
# replaced passed on an appended value and on a menu row carrying the same text.
T="python3 $REPO/bin/typed.py"

cat > "$TMP/typed-ok.json" <<'JSON'
{"axElement":{"elementType":2,"children":[{"elementType":49,"hasFocus":true,"value":"LOC1"}]}}
JSON
$T "LOC1" < "$TMP/typed-ok.json" >/dev/null 2>&1
[ $? = 0 ] && ok "text that landed in the focused field passes" || no "text that landed in the focused field passes" "did not exit 0"

# A missed tap types into whatever had focus, so the focused field holds the
# wrong thing — which is exactly what this now catches.
cat > "$TMP/typed-missed.json" <<'JSON'
{"axElement":{"elementType":2,"children":[{"elementType":49,"hasFocus":true,"value":"Store name"}]}}
JSON
$T "LOC1" < "$TMP/typed-missed.json" >/dev/null 2>&1
[ $? = 1 ] && ok "text that did not land in the focused field fails" || no "text that did not land in the focused field fails" "did not exit 1"

# Truncation (item 14): "Test" arrived, "Test User" was asked for.
cat > "$TMP/typed-short.json" <<'JSON'
{"axElement":{"elementType":2,"children":[{"elementType":49,"hasFocus":true,"value":"Test"}]}}
JSON
$T "Test User" < "$TMP/typed-short.json" >/dev/null 2>&1
[ $? = 1 ] && ok "a value that arrived shortened is caught" || no "a value that arrived shortened is caught" "did not exit 1"

# Item 31, hole 1: typing into a field that already held a value appends to it.
# The old substring check passed on this because "4001LOC1" contains "LOC1".
cat > "$TMP/typed-append.json" <<'JSON'
{"axElement":{"elementType":2,"children":[{"elementType":49,"hasFocus":true,"value":"4001LOC1"}]}}
JSON
$T "LOC1" < "$TMP/typed-append.json" >/dev/null 2>&1
[ $? = 1 ] && ok "an appended value is caught, not passed on the substring (item 31)" || no "an appended value is caught, not passed on the substring (item 31)" "did not exit 1"

# Item 31, hole 2: a menu row carries the same text as the value but the focused
# field did not receive it. The row must not make the check pass.
cat > "$TMP/typed-row.json" <<'JSON'
{"axElement":{"elementType":2,"children":[
  {"elementType":49,"hasFocus":true,"value":""},
  {"elementType":48,"label":"LOC1"}]}}
JSON
$T "LOC1" < "$TMP/typed-row.json" >/dev/null 2>&1
[ $? = 1 ] && ok "a menu row with the same text does not pass the check (item 31)" || no "a menu row with the same text does not pass the check (item 31)" "did not exit 1"

# A secure field never shows what it holds; passing beats failing a PIN step.
cat > "$TMP/typed-secure.json" <<'JSON'
{"axElement":{"elementType":2,"children":[{"elementType":50,"hasFocus":true,"placeholderValue":"Enter The PIN","value":"••••"}]}}
JSON
$T "1234" < "$TMP/typed-secure.json" >/dev/null 2>&1
[ $? = 0 ] && ok "a focused secure field suspends the check" || no "a focused secure field suspends the check" "it cried wolf"

# Nothing focused but the caller knows where it tapped (item 148), which is every
# field measured on 2.12.1.
TF(){ printf '{"axElement":{"elementType":2,"children":[%s]}}' "$1"; }
F1='{"elementType":49,"value":"%s","frame":{"X":10,"Y":100,"Width":300,"Height":50}}'
fld(){ printf "$F1" "$1"; }
TF "$(fld LOC1)" | $T LOC1 20 110 >/dev/null 2>&1; [ $? = 0 ] && ok "by point: text in the tapped field passes" || no "by point: text in the tapped field passes" "failed"
out=$(TF "$(fld 4001LOC1)" | $T LOC1 20 110 2>&1); rc=$?
[ "$rc" = 1 ] && case "$out" in *'holds "4001LOC1"'*) true ;; *) false ;; esac && ok "by point: an appended value fails and says what is there" || no "by point: an appended value fails and says what is there" "rc=$rc $out"
TF "$(fld "")" | $T LOC1 20 110 >/dev/null 2>&1; [ $? = 1 ] && ok "by point: an empty field fails" || no "by point: an empty field fails" "passed"
TF "$(fld LOC1)" | $T LOC1 390 800 >/dev/null 2>&1; [ $? = 0 ] && ok "by point: a field that moved is still found by its text" || no "by point: a field that moved is still found by its text" "failed"
TF "$(fld other)" | $T LOC1 390 800 >/dev/null 2>&1; [ $? = 1 ] && ok "by point: no field holding the text fails" || no "by point: no field holding the text fails" "passed"
TF '{"elementType":48,"label":"LOC1"}' | $T LOC1 20 110 >/dev/null 2>&1; [ $? = 0 ] && ok "by point: no field on screen passes and says so" || no "by point: no field on screen passes and says so" "failed"
TF '{"elementType":49,"value":"","frame":{"X":10,"Y":100,"Width":300,"Height":50}},{"elementType":48,"label":"LOC1"}' | $T LOC1 20 110 >/dev/null 2>&1
[ $? = 1 ] && ok "by point: a menu row with the text does not pass" || no "by point: a menu row with the text does not pass" "passed"
TF '{"elementType":50,"value":"••••","frame":{"X":10,"Y":100,"Width":300,"Height":50}}' | $T 1234 20 110 >/dev/null 2>&1
[ $? = 0 ] && ok "by point: a secure field suspends the check" || no "by point: a secure field suspends the check" "failed"
TF '{"elementType":49,"hasFocus":true,"value":"other","frame":{"X":10,"Y":100,"Width":300,"Height":50}},{"elementType":49,"value":"LOC1","frame":{"X":10,"Y":200,"Width":300,"Height":50}}' | $T LOC1 20 210 >/dev/null 2>&1
[ $? = 1 ] && ok "a focused field still wins over the point" || no "a focused field still wins over the point" "passed"
TF '{"elementType":49,"value":"•••••","frame":{"X":10,"Y":100,"Width":300,"Height":50}}' | $T 55083 20 110 >/dev/null 2>&1
[ $? = 0 ] && ok "by point: a type-49 field showing only mask characters is secure (item 179)" || no "by point: a type-49 field showing only mask characters is secure (item 179)" "failed"
printf '%s' '{"axElement":{"elementType":2,"children":[{"elementType":49,"hasFocus":true,"value":"•••••"}]}}' | $T 55083 >/dev/null 2>&1
[ $? = 0 ] && ok "a focused type-49 field showing only mask characters is secure (item 179)" || no "a focused type-49 field showing only mask characters is secure (item 179)" "failed"
out=$(TF "$(fld "")" | APP_PIN=55083 $T 55083 20 110 2>&1); rc=$?
case "$out" in *55083*) no "a failure message never prints an APP_ value (item 179)" "printed: $out" ;;
  *"<APP_PIN, 5 characters>"*) [ "$rc" = 1 ] && ok "a failure message never prints an APP_ value (item 179)" || no "a failure message never prints an APP_ value (item 179)" "rc=$rc" ;;
  *) no "a failure message never prints an APP_ value (item 179)" "got: $out" ;; esac
out=$(printf '%s' '{"axElement":{"elementType":2,"children":[{"elementType":49,"hasFocus":true,"value":"5508"}]}}' | APP_PIN=55083 $T 55083 2>&1)
case "$out" in *55083*) no "the focused-field message never prints an APP_ value (item 179)" "printed: $out" ;;
  *"<APP_PIN, 5 characters>"*) ok "the focused-field message never prints an APP_ value (item 179)" ;;
  *) no "the focused-field message never prints an APP_ value (item 179)" "got: $out" ;; esac

# Nothing focused: no field to read, so it says so and passes rather than a
# tree-wide search that is not really a check.
cat > "$TMP/typed-nofocus.json" <<'JSON'
{"axElement":{"elementType":2,"children":[{"elementType":48,"label":"anything"}]}}
JSON
$T "LOC1" < "$TMP/typed-nofocus.json" >/dev/null 2>&1
[ $? = 0 ] && ok "no focused field means no check, and it passes" || no "no focused field means no check, and it passes" "did not exit 0"

# Values wrap mid-string, which is why whitespace is collapsed; this has to agree
# with the resolver about the same screen.
cat > "$TMP/typed-wrapped.json" <<'JSON'
{"axElement":{"elementType":2,"children":[{"elementType":49,"hasFocus":true,"value":"Test\n  User"}]}}
JSON
$T "Test User" < "$TMP/typed-wrapped.json" >/dev/null 2>&1
[ $? = 0 ] && ok "a value wrapped mid-string still matches" || no "a value wrapped mid-string still matches" "whitespace was not collapsed"

echo "not json" | $T "anything" >/dev/null 2>&1
[ $? = 2 ] && ok "bad input exits 2, not 1" || no "bad input exits 2, not 1" "wrong exit"

echo
echo "is the installed app the code under test"
# remote/appcheck.sh runs on the Mac but is a file so that it can be run here.
# The fixtures are a fake .app with an XML Info.plist and a throwaway git repo,
# with both timestamps set by hand — the whole point of the check is the
# comparison between them, so it has to be tested at both signs.
. "$REPO/remote/appcheck.sh"

APP="$TMP/Fake.app"; mkdir -p "$APP"
cat > "$APP/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Fake</string>
<key>CFBundleShortVersionString</key><string>1.0.0-dev</string>
<key>CFBundleVersion</key><string>26</string>
</dict></plist>
PLIST
echo 'a binary, with a marker: PROJ-1002-widget-key' > "$APP/Fake"

# appcheck takes `platform.sh installed-info` output, not a path — so that a
# platform which cannot give a path (a phone gives version and build and nothing
# else) still gets an answer. This writes what runners/ios would, from the fake
# bundle above, and the tests below go on testing appcheck's REASONING, which is
# what they are for. The modules' extraction is verified against real devices.
mkinfo() {  # mkinfo <bundle> [epoch] -> path to an info file
  _f=$TMP/appinfo.$$; : > "$_f"
  [ -n "${1:-}" ] || { printf '%s' "$_f"; return; }
  echo "container=$1" >> "$_f"
  _e=${2:-$(stat -c %Y "$1/Fake" 2>/dev/null || stat -f %m "$1/Fake" 2>/dev/null)}
  [ -n "$_e" ] && echo "epoch=$_e" >> "$_f"
  echo "version=1.0.0-dev" >> "$_f"
  echo "build=26" >> "$_f"
  printf '%s' "$_f"
}
# A phone's answer: version and build, no epoch and no container.
mkinfo_device() {  # mkinfo_device <version> <build>
  _f=$TMP/appinfo-dev.$$
  printf 'version=%s\nbuild=%s\n' "${1:?}" "${2:?}" > "$_f"
  printf '%s' "$_f"
}

GIT="$TMP/checkout"; mkdir -p "$GIT"
(cd "$GIT" && git init -q . \
  && git -c user.email=t@t -c user.name=t commit -q --allow-empty -m first \
     --date="2026-08-10T14:21:00" 2>/dev/null) >/dev/null 2>&1
git -C "$GIT" log -1 --format=%ct >/dev/null 2>&1 || echo "  note: no usable git, the two comparison cases will be skipped"
HEAD_AT=$(git -C "$GIT" log -1 --format=%ct 2>/dev/null)

got=$(appcheck "$(mkinfo "")" "$GIT" 2>&1)
case "$got" in *"not installed"*) ok "an app that is not installed says so" ;;
  *) no "an app that is not installed says so" "got '$got'" ;; esac

got=$(appcheck "$(mkinfo "$APP")" "" 2>&1)
case "$got" in *"no checkout on the Mac"*) ok "no REPO says what is missing, not nothing" ;;
  *) no "no REPO says what is missing, not nothing" "got '$got'" ;; esac

case "$(appcheck "$(mkinfo "$APP")" "" 2>&1)" in
  *"1.0.0-dev build 26"*) ok "the installed version and build number are read from the bundle" ;;
  *) no "the installed version and build number are read from the bundle" "not in the output" ;;
esac

if [ -n "$HEAD_AT" ]; then
  # A build from before the newest commit cannot contain it. This is the case
  # that bit sessions A and B, both of which found the simulator running a
  # build from another branch.
  touch -d "@$((HEAD_AT - 172800))" "$APP/Fake" 2>/dev/null
  got=$(appcheck "$(mkinfo "$APP")" "$GIT" 2>&1)
  case "$got" in *STALE*"2 days"*) ok "a build older than HEAD is called stale, with the gap" ;;
    *) no "a build older than HEAD is called stale, with the gap" "got '$got'" ;; esac

  # And the reverse must not overclaim: newer than HEAD is not proof of which
  # branch it came from, because a checkout can move after a build.
  touch -d "@$((HEAD_AT + 3600))" "$APP/Fake" 2>/dev/null
  got=$(appcheck "$(mkinfo "$APP")" "$GIT" 2>&1)
  case "$got" in
    *STALE*) no "a build newer than HEAD is not called stale" "it was" ;;
    *"does not prove"*) ok "a newer build is reported without claiming the branch" ;;
    *) no "a newer build is reported without claiming the branch" "got '$got'" ;;
  esac
fi

got=$(appcheck "$(mkinfo "$APP")" "" "PROJ-1002-widget-key" 2>&1)
case "$got" in *"marker: found"*) ok "a marker that is in the bundle is found" ;;
  *) no "a marker that is in the bundle is found" "got '$got'" ;; esac

# A PHONE'S ANSWER: version and build, no install time and no bundle. This is
# the case that had no answer at all before — appcheck needed a path, so "is the
# app on this device the code under test" could not be asked of a device.
got=$(appcheck "$(mkinfo_device 3.0.4-uat 43)" "$GIT" "" "3.0.4+43" 2>&1)
case "$got" in
  *"no install time"*"version ok"*) ok "a device with no install time is checked on its version instead" ;;
  *) no "a device with no install time is checked on its version instead" "got: $got" ;;
esac
case "$got" in
  *"flavour decorating the version"*) ok "a flavour suffix is named, not treated as a mismatch" ;;
  *) no "a flavour suffix is named, not treated as a mismatch" "got: $got" ;;
esac
# The whole point: a build that is NOT this code is caught by the version even
# when nothing can be read from the device but a version.
got=$(appcheck "$(mkinfo_device 3.0.3-uat 41)" "$GIT" "" "3.0.4+43" 2>&1)
case "$got" in
  *"VERSION MISMATCH"*"not this code"*) ok "a device running an older build is caught by the version" ;;
  *) no "a device running an older build is caught by the version" "got: $got" ;;
esac
# 1.0.0-beta against a checkout building 1.0.0 must still fail — the suffix rule
# matches "the built version plus -<suffix>", it does not strip everything after
# a dash.
got=$(appcheck "$(mkinfo_device 1.0.0 9)" "$GIT" "" "2.0.0+9" 2>&1)
case "$got" in
  *"VERSION MISMATCH"*) ok "a different version is a mismatch whatever the suffix rule" ;;
  *) no "a different version is a mismatch whatever the suffix rule" "got: $got" ;;
esac
# A marker cannot be checked without a bundle, and saying so beats reporting it
# missing — "MARKER MISSING" on a device would read as the wrong build.
got=$(appcheck "$(mkinfo_device 3.0.4 43)" "$GIT" "some-marker" "3.0.4+43" 2>&1)
case "$got" in
  *"cannot be checked"*"no readable app bundle"*) ok "a marker on a device says it cannot be checked, not that it is missing" ;;
  *) no "a marker on a device says it cannot be checked, not that it is missing" "got: $got" ;;
esac
# And nothing at all to go on must not read as a pass.
got=$(appcheck "$(mkinfo_device 3.0.4 43)" "" "" "" 2>&1)
case "$got" in
  *"nothing could be compared"*) ok "no comparable facts says so rather than looking like a pass" ;;
  *) no "no comparable facts says so rather than looking like a pass" "got: $got" ;;
esac

got=$(appcheck "$(mkinfo "$APP")" "" "not-in-this-build" 2>&1)
case "$got" in *"MARKER MISSING"*) ok "a marker that is absent is called out" ;;
  *) no "a marker that is absent is called out" "got '$got'" ;; esac

echo
echo "wall.sh label refuses a flag rather than wearing it (item 89)"
# Every one of these must exit before anything reaches a device: with no udid a
# label goes to whatever _dev resolves to, which on a shared Mac is a peer's
# simulator. That is how `label --help` overwrote one.
LW() { MAC_HOST=x MAC_FQDN=x APP_ID=x MAESTRO_DRIVE_CONF=/dev/null "$REPO/bin/wall.sh" "$@" 2>&1; }

lw_out=$(LW label --help); lw_rc=$?
[ "$lw_rc" = 0 ] && grep -q "^usage: " <<< "$lw_out" \
  && ok "label --help prints the usage and exits 0" \
  || no "label --help prints the usage and exits 0" "rc=$lw_rc: $lw_out"

grep -qi "ssh\|Host key\|Connection" <<< "$lw_out" \
  && no "label --help never reaches a device" "it tried to connect" \
  || ok "label --help never reaches a device"

lw_out=$(LW label -h); lw_rc=$?
[ "$lw_rc" = 0 ] \
  && ok "label -h is the same as --help" \
  || no "label -h is the same as --help" "rc=$lw_rc"

lw_out=$(LW label --groupp brandco); lw_rc=$?
[ "$lw_rc" = 2 ] && grep -q "unknown option --groupp" <<< "$lw_out" \
  && ok "label refuses an unknown flag instead of labelling with it" \
  || no "label refuses an unknown flag instead of labelling with it" "rc=$lw_rc: $lw_out"

lw_out=$(LW label somename --group); lw_rc=$?
[ "$lw_rc" = 2 ] && printf '%s' "$lw_out" | drain_grep -q -- "--group needs a value" \
  && ok "label refuses --group with nothing after it" \
  || no "label refuses --group with nothing after it" "rc=$lw_rc: $lw_out"

# A label that really does start with a dash is still writable, after --.
lw_out=$(LW label -- --odd-name); lw_rc=$?
grep -q "unknown option" <<< "$lw_out" \
  && no "label takes a dashed name after --" "it still refused it" \
  || ok "label takes a dashed name after --"

lw_out=$(LW label); lw_rc=$?
[ "$lw_rc" = 2 ] && grep -q "^usage: " <<< "$lw_out" \
  && ok "label with no name prints the usage" \
  || no "label with no name prints the usage" "rc=$lw_rc: $lw_out"

# A device id after the name is refused before anything reaches a device (item 109).
lw_out=$(LW label "R1: T-80 iPad" EF266A1C-BB33-4C2A-9D1E-0123456789AB --group proj); lw_rc=$?
[ "$lw_rc" = 2 ] && grep -q "is a device id; it goes before the name" <<< "$lw_out" \
  && grep -q "label EF266A1C-BB33-4C2A-9D1E-0123456789AB 'R1: T-80 iPad' --group proj" <<< "$lw_out" \
  && ok "label refuses a device id after the name and prints the right order (item 109)" \
  || no "label refuses a device id after the name and prints the right order (item 109)" "rc=$lw_rc: $lw_out"
grep -qi "ssh\|Host key\|Connection" <<< "$lw_out" \
  && no "a misplaced device id never reaches a device (item 109)" "it tried to connect" \
  || ok "a misplaced device id never reaches a device (item 109)"

echo "ssh host fallback"
# No Mac needed: a stub ssh on PATH answers for one alias and hangs up on the
# rest, which is exactly what a Mac on the other network looks like.
STUB="$TMP/stub"; mkdir -p "$STUB"
cat > "$STUB/ssh" <<'STUBSH'
#!/usr/bin/env bash
# The host is the first bare word that is not an option or an option's value.
skip=0
for a in "$@"; do
  if [ "$skip" = 1 ]; then skip=0; continue; fi
  case "$a" in
    -o|-i|-p|-F|-l) skip=1 ;;
    -*) ;;
    *) host=$a; break ;;
  esac
done
[ "$host" = "$WORKS" ] && exit 0
exit 255                       # ssh's own "could not connect"
STUBSH
chmod +x "$STUB/ssh"

# Each call gets its own cache dir unless one is named, so ordering between
# cases cannot leak a previous answer — which it did the first time round.
pick(){ # pick <MAC_HOST value> <alias that works> [cache dir]
  PATH="$STUB:$PATH" WORKS="$2" MAC_HOST="$1" LDIR="${3:-$(mktemp -d)}" bash -c '
    mkdir -p "$LDIR"
    MAC_FQDN=x APP_ID=x MAESTRO_DRIVE_CONF=/dev/null
    . '"$REPO"'/bin/lib.sh 2>/dev/null
    _pick_host >/dev/null 2>&1
    printf "%s" "$MAC_HOST"'
}

got=$(pick "mac-a mac-b" mac-b)
[ "$got" = "mac-b" ] && ok "falls through to the alias that answers" \
  || no "falls through to the alias that answers" "chose '$got'"

got=$(pick "mac-a mac-b" mac-a)
[ "$got" = "mac-a" ] && ok "takes the first alias when it answers" \
  || no "takes the first alias when it answers" "chose '$got'"

# A single alias must not be probed at all — that is the existing behaviour and
# the cost of the whole feature has to stay zero for anyone not using it.
got=$(PATH="$STUB:$PATH" WORKS=nothing MAC_HOST="mac-b" LDIR="$TMP/hc2" bash -c '
  mkdir -p "$LDIR"; MAC_FQDN=x APP_ID=x MAESTRO_DRIVE_CONF=/dev/null
  . '"$REPO"'/bin/lib.sh 2>/dev/null; _pick_host >/dev/null 2>&1; printf "%s" "$MAC_HOST"')
[ "$got" = "mac-b" ] && ok "a single alias is used without probing" \
  || no "a single alias is used without probing" "got '$got'"

mkdir -p "$TMP/hostcache"
pick "mac-a mac-b" mac-b "$TMP/hostcache" >/dev/null
[ "$(cat "$TMP/hostcache/mac-host" 2>/dev/null)" = "mac-b" ] \
  && ok "the choice is cached" || no "the choice is cached" "cache holds '$(cat "$TMP/hostcache/mac-host" 2>/dev/null)'"

# A cache naming an alias that is no longer configured must be ignored, not used.
printf 'mac-somewhere-else' > "$TMP/hostcache/mac-host"
got=$(pick "mac-a mac-b" mac-a "$TMP/hostcache")
[ "$got" = "mac-a" ] && ok "a cache outside the list is ignored" \
  || no "a cache outside the list is ignored" "chose '$got'"

mkdir -p "$TMP/hc4"; printf 'mac-b' > "$TMP/hc4/mac-host"
got=$(pick "mac-a mac-b" mac-a "$TMP/hc4")
[ "$got" = "mac-b" ] && ok "a cached choice is used ahead of the list order" \
  || no "a cached choice is used ahead of the list order" "chose '$got'"

# A host that is up but slow must be found by the second, longer pass rather
# than reported as unreachable — the same class of wrong answer as the bug this
# fixes. The stub sleeps past the fast probe and answers inside the slow one.
cat > "$STUB/ssh-slow" <<'STUBSH'
#!/usr/bin/env bash
skip=0
for a in "$@"; do
  if [ "$skip" = 1 ]; then skip=0; continue; fi
  case "$a" in -o|-i|-p|-F|-l) skip=1 ;; -*) ;; *) host=$a; break ;; esac
done
[ "$host" = "$WORKS" ] || exit 255
sleep "${SLOW_BY:-3}"; exit 0
STUBSH
chmod +x "$STUB/ssh-slow"
mkdir -p "$TMP/slow"; cp "$STUB/ssh-slow" "$TMP/slow/ssh"
got=$(PATH="$TMP/slow:$PATH" WORKS=mac-b SLOW_BY=3 PROBE_FAST=1 PROBE_SLOW=6 \
  MAC_HOST="mac-a mac-b" LDIR="$TMP/hc5" bash -c '
  mkdir -p "$LDIR"; MAC_FQDN=x APP_ID=x MAESTRO_DRIVE_CONF=/dev/null
  . '"$REPO"'/bin/lib.sh 2>/dev/null; _pick_host 2>/dev/null >/dev/null; printf "%s" "$MAC_HOST"')
[ "$got" = "mac-b" ] && ok "a slow but working alias is found on the second pass" \
  || no "a slow but working alias is found on the second pass" "chose '$got'"

# The Mac moving mid-session: the cached alias stops answering, ssh returns its
# own 255, and _ssh must re-pick rather than report an absence.
mkdir -p "$TMP/hc6"; printf 'mac-b' > "$TMP/hc6/mac-host"
out=$(PATH="$STUB:$PATH" WORKS=mac-a MAC_HOST="mac-a mac-b" LDIR="$TMP/hc6" bash -c '
  MAC_FQDN=x APP_ID=x MAESTRO_DRIVE_CONF=/dev/null
  . '"$REPO"'/bin/lib.sh 2>/dev/null
  _ssh "true" >/dev/null 2>&1 && printf "rc0 %s" "$MAC_HOST" || printf "rc%s %s" "$?" "$MAC_HOST"' 2>/dev/null)
case "$out" in
  "rc0 mac-a") ok "a cached alias that stops answering is re-picked mid-session" ;;
  *) no "a cached alias that stops answering is re-picked mid-session" "got '$out'" ;;
esac

out=$(PATH="$STUB:$PATH" WORKS=nothing MAC_HOST="mac-a mac-b" LDIR="$TMP/hc3" bash -c '
  mkdir -p "$LDIR"; MAC_FQDN=x APP_ID=x MAESTRO_DRIVE_CONF=/dev/null
  . '"$REPO"'/bin/lib.sh 2>/dev/null; _pick_host 2>&1 >/dev/null')
case "$out" in
  *"mac-a"*"mac-b"*) ok "when none answer, the error names what was tried" ;;
  *) no "when none answer, the error names what was tried" "said: $out" ;;
esac


echo
echo "an action and the read after it are one round trip"
# driver.sh has never been testable offline: it binds to a driver on the Mac at
# load. A stub curl and a stub lib.sh give it a whole fake device, which is what
# lets the --tree flag and the settle-after-acting rule be checked at all.
DBIN="$TMP/dbin"; mkdir -p "$DBIN"
cp "$REPO/bin/driver.sh" "$REPO/bin/tree.py" "$REPO/bin/resolve.py" "$REPO/bin/typed.py" "$REPO/bin/fieldvalue.py" \
   "$REPO/bin/jtok.py" "$DBIN/"
cat > "$DBIN/lib.sh" <<'LIBSH'
# config.sh defines these and a stub lib.sh replaces config.sh (item 96, 1.3).
_fs_shared()  { [ "${TRANSPORT:-ssh}" != ssh ]; }
_ports_here() { [ "${TRANSPORT:-ssh}" = local ]; }
MAC_FQDN=stub.invalid; APP_ID=test.app; DEV=stub; DPORT=1; DRIVER_PORT=1
DRIVER_PORT_BASE=1; RDIR=/tmp/none; JOURNEY_DIR=/tmp/none; SSH_OPTS=(-o X=y)
# The ssh form of the helper lib.sh grew in item 94's 4.1; driver.sh asks for
# the URL rather than building it, so a stub lib.sh has to answer.
_driver_base(){ printf 'http://%s:%s' "$MAC_FQDN" "$DPORT"; }
# RHELP is where the pushed helpers live; config.sh sets it beside RDIR (item 94).
RHELP=/tmp/none; RMODS=/tmp/none/runners
_driver_bind(){ return 0; }
_ssh(){ return 0; }
_mac(){ return 0; }
# _push stands where scp was before item 94's 3.1; the real one is in lib.sh.
_push(){ return 0; }
LIBSH
cat > "$TMP/stub/curl" <<'CURLSH'
#!/usr/bin/env bash
# A device that is always up, always still, and always shows one fixture.
prev=; for a in "$@"; do
  case "$a" in http*) url=$a ;; esac
  [ "$prev" = -d ] && body=$a; prev=$a
done
echo "$url ${body:-}" >> "$CURL_LOG"
case "$url" in
  */status)          printf '200' ;;
  */isScreenStatic)  printf '{"isScreenStatic":true}' ;;
  */deviceInfo)      printf '{"widthPoints":402,"heightPoints":874}' ;;
  */viewHierarchy)   cat "$FIXTURE" ;;
  */keyboard)
    # The keyboard is up until the route named in KB_UNTIL has been called, so
    # a test can say "this is the thing that puts it away" rather than counting
    # polls. KB_UNTIL=never keeps it up whatever happens; unset means down.
    v=false
    if [ -n "${KB_UNTIL:-}" ]; then
      v=true
      [ "$KB_UNTIL" != never ] && [ -n "$CURL_LOG" ] &&
        grep -q "/$KB_UNTIL" "$CURL_LOG" && v=false
    fi
    printf '{"isKeyboardVisible":%s}' "$v" ;;
  *)                 printf '{}' ;;
esac
CURLSH
chmod +x "$TMP/stub/curl"
drv(){ PATH="$TMP/stub:$PATH" CURL_LOG="$TMP/curl.log" \
       FIXTURE="$FIX/iphone-portrait-keyboard-up.json" bash "$DBIN/driver.sh" "$@" 2>&1; }

: > "$TMP/curl.log"
out=$(drv tap 10 20)
grep -q '/isScreenStatic' "$TMP/curl.log" \
  && ok "the CLI tap waits for the screen, as the journey verb always has" \
  || no "the CLI tap waits for the screen, as the journey verb always has" "never called isScreenStatic"

: > "$TMP/curl.log"
out=$(SETTLE=0 drv tap 10 20)
grep -q '/isScreenStatic' "$TMP/curl.log" \
  && no "SETTLE=0 turns the wait off rather than failing" "still polled" \
  || ok "SETTLE=0 turns the wait off rather than failing"

: > "$TMP/curl.log"
out=$(drv tapon --tree '^SCAN$')
case "$out" in
  *textfield*|*searchfld*) ok "--tree prints the screen in the same call as the action" ;;
  *) no "--tree prints the screen in the same call as the action" "got: $(printf '%s' "$out" | head -2)" ;;
esac

# tree hides the unlabelled containers, nodes keeps them, and that is the whole
# difference between the two flags.
a=$(drv tap --tree 1 2 | wc -l); b=$(drv tap --nodes 1 2 | wc -l)
[ "$b" -gt "$a" ] && ok "--nodes shows more than --tree, as the commands do" \
  || no "--nodes shows more than --tree, as the commands do" "tree $a lines, nodes $b"

# `type` takes the rest of the line, so a flag on the end would be typed. It is
# only ever read directly after the verb.
: > "$TMP/curl.log"
out=$(drv type '^SCAN$' hello --tree)
if grep -q 'inputText.*hello --tree' "$TMP/curl.log"; then
  ok "a --tree after the text is typed, not obeyed"
else
  no "a --tree after the text is typed, not obeyed" "sent: $(grep inputText "$TMP/curl.log")"
fi
: > "$TMP/curl.log"
out=$(drv type --tree '^SCAN$' hello)
if grep -q 'inputText.*"hello"' "$TMP/curl.log"; then
  ok "a --tree before the pattern is obeyed, not typed"
else
  no "a --tree before the pattern is obeyed, not typed" "sent: $(grep inputText "$TMP/curl.log")"
fi

out=$(drv tree extra 2>&1); rc=$?
[ "$rc" = 0 ] && ok "the tree command itself still works after the split into tree.py" \
  || no "the tree command itself still works after the split into tree.py" "rc=$rc: $out"

# The read is worth most when the action failed — that is when you go and look.
: > "$TMP/curl.log"
out=$(drv tapon --tree '^NoSuchElement$'); rc=$?
[ "$rc" != 0 ] && case "$out" in
  *textfield*|*searchfld*) ok "a failed action still prints the screen, and still fails" ;;
  *) no "a failed action still prints the screen, and still fails" "no tree in the output" ;;
esac || no "a failed action still prints the screen, and still fails" "rc=$rc"

echo
echo "erase --all and clear (item 60)"
# erase --all sends eraseText with 9999 instead of the default 50
: > "$TMP/curl.log"
out=$(drv erase --all 2>&1)
if grep -q 'eraseText.*9999' "$TMP/curl.log"; then
  ok "erase --all sends 9999 characters, not the default 50"
else
  no "erase --all sends 9999 characters, not the default 50" "sent: $(grep eraseText "$TMP/curl.log")"
fi

# plain erase still sends the default 50
: > "$TMP/curl.log"
out=$(drv erase 2>&1)
if grep -q 'eraseText.*50' "$TMP/curl.log"; then
  ok "plain erase still sends 50"
else
  no "plain erase still sends 50" "sent: $(grep eraseText "$TMP/curl.log")"
fi

# erase with a count still sends that count
: > "$TMP/curl.log"
out=$(drv erase 12 2>&1)
if grep -q 'eraseText.*12' "$TMP/curl.log"; then
  ok "erase <n> still sends the specified count"
else
  no "erase <n> still sends the specified count" "sent: $(grep eraseText "$TMP/curl.log")"
fi

# clear resolves the pattern, long-presses it, then looks for "Select All"
: > "$TMP/curl.log"
out=$(drv clear '^SCAN$' 2>&1)
if grep -q 'touch.*duration.*1' "$TMP/curl.log"; then
  ok "clear long-presses the resolved element"
else
  no "clear long-presses the resolved element" "sent: $(cat "$TMP/curl.log")"
fi

# clear on a pattern that does not resolve fails cleanly
: > "$TMP/curl.log"
out=$(drv clear '^NoSuchElement$' 2>&1); rc=$?
[ "$rc" != 0 ] && ok "clear on a non-existent element exits non-zero" \
  || no "clear on a non-existent element exits non-zero" "rc=$rc"

# journey: erase --all in a journey sends 9999
jf="$TMP/erase-all.journey"
printf 'erase --all\n' > "$jf"
: > "$TMP/curl.log"
out=$(drv script "$jf" 2>&1)
if grep -q 'eraseText.*9999' "$TMP/curl.log"; then
  ok "journey: erase --all sends 9999"
else
  no "journey: erase --all sends 9999" "sent: $(grep eraseText "$TMP/curl.log")"
fi

# journey: clear verb resolves, long-presses
jf="$TMP/clear.journey"
printf 'clear "^SCAN$"\n' > "$jf"
: > "$TMP/curl.log"
out=$(drv script "$jf" 2>&1)
if grep -q 'touch.*duration.*1' "$TMP/curl.log"; then
  ok "journey: clear long-presses the resolved element"
else
  no "journey: clear long-presses the resolved element" "sent: $(cat "$TMP/curl.log")"
fi

echo
echo "journey features from Maestro flows (item 44)"
# tapon? skips silently when the pattern is not on screen
jf="$TMP/tapon-opt.journey"
printf 'tapon? "^NoSuchElement$"\ntapon "^SCAN$"\n' > "$jf"
: > "$TMP/curl.log"
out=$(drv script "$jf" 2>&1); rc=$?
if [ "$rc" = 0 ] && grep -q '/touch' "$TMP/curl.log"; then
  ok "tapon? skips a missing element and the journey continues"
else
  no "tapon? skips a missing element and the journey continues" "rc=$rc"
fi

# tapon? taps when the pattern IS on screen
jf="$TMP/tapon-opt-hit.journey"
printf 'tapon? "^SCAN$"\n' > "$jf"
: > "$TMP/curl.log"
out=$(drv script "$jf" 2>&1); rc=$?
if [ "$rc" = 0 ] && grep -q '/touch' "$TMP/curl.log"; then
  ok "tapon? taps when the pattern is present"
else
  no "tapon? taps when the pattern is present" "rc=$rc"
fi

echo
echo "tapon --else-near: the label first, a point near an anchor when it is missing (item 198)"
# A control with no text is tapped by its label or identifier when the build
# has one, and otherwise at an offset from an anchor that does have text. The
# offset is from the anchor's centre, in screen points.
scan=$(drv point '^SCAN$'); sx=${scan% *}; sy=${scan#* }
touched(){ grep -o '/touch {[^}]*}' "$TMP/curl.log" | head -1 | sed 's#/touch ##'; }
want(){ python3 -c 'import sys,json;print(json.dumps({"x":float(sys.argv[1])+float(sys.argv[3]),"y":float(sys.argv[2])+float(sys.argv[4])},separators=(",",":")))' "$@"; }
same_point(){ python3 -c 'import sys,json;a=json.loads(sys.argv[1] or "{}");b=json.loads(sys.argv[2]);sys.exit(0 if a and abs(a["x"]-b["x"])<0.01 and abs(a["y"]-b["y"])<0.01 else 1)' "$1" "$2"; }

jf="$TMP/else-near-label.journey"
printf 'tapon "^SCAN$" --else-near "^NoSuchAnchor$" 10 -20\n' > "$jf"
: > "$TMP/curl.log"
out=$(drv script "$jf" 2>&1); rc=$?
if [ "$rc" = 0 ] && same_point "$(touched)" "$(want "$sx" "$sy" 0 0)" && ! grep -q 'tapped near' <<<"$out"; then
  ok "the label wins: it is tapped at its own point and the anchor is never used"
else
  no "the label wins: it is tapped at its own point and the anchor is never used" "rc=$rc touched=$(touched): $(tail -3 <<<"$out")"
fi

jf="$TMP/else-near-anchor.journey"
printf 'tapon "^NoSuchElement$" --else-near "^SCAN$" 10 -20\n' > "$jf"
: > "$TMP/curl.log"
out=$(drv script "$jf" 2>&1); rc=$?
if [ "$rc" = 0 ] && same_point "$(touched)" "$(want "$sx" "$sy" 10 -20)"; then
  ok "with no label on screen it taps the anchor's centre plus the offset"
else
  no "with no label on screen it taps the anchor's centre plus the offset" "rc=$rc touched=$(touched) want=$(want "$sx" "$sy" 10 -20)"
fi
grep -q 'no match for /^NoSuchElement$/, tapped near /^SCAN$/' <<<"$out" \
  && ok "the fallback says which route it took, so a sweep log shows the missing label" \
  || no "the fallback says which route it took, so a sweep log shows the missing label" "$(tail -3 <<<"$out")"

jf="$TMP/else-near-neither.journey"
printf 'tapon "^NoSuchElement$" --else-near "^NoSuchAnchor$" 10 -20\n' > "$jf"
: > "$TMP/curl.log"
out=$(drv script "$jf" 2>&1); rc=$?
if [ "$rc" != 0 ] && ! grep -q '/touch' "$TMP/curl.log"; then
  ok "with neither on screen it fails and taps nothing"
else
  no "with neither on screen it fails and taps nothing" "rc=$rc"
fi

# Only a missing label falls back. A pattern that matches several nodes is a
# journey fault, and tapping near the anchor instead would hide it.
jf="$TMP/else-near-ambiguous.journey"
printf 'tapon "." --else-near "^SCAN$" 10 -20\n' > "$jf"
: > "$TMP/curl.log"
out=$(drv script "$jf" 2>&1); rc=$?
if [ "$rc" != 0 ] && ! grep -q '/touch' "$TMP/curl.log"; then
  ok "a label that matches several nodes fails rather than falling back"
else
  no "a label that matches several nodes fails rather than falling back" "rc=$rc touched=$(touched)"
fi

: > "$TMP/curl.log"
out=$(drv tapon '^NoSuchElement$' --else-near '^SCAN$' 10 -20); rc=$?
if [ "$rc" = 0 ] && same_point "$(touched)" "$(want "$sx" "$sy" 10 -20)"; then
  ok "the command line takes --else-near too"
else
  no "the command line takes --else-near too" "rc=$rc touched=$(touched)"
fi

for bad in '--else-near "^SCAN$"' '--else-near "^SCAN$" 10' '--else-near "^SCAN$" ten -20' '--else-near "^SCAN$" 10 -20 extra'; do
  jf="$TMP/else-near-bad.journey"
  printf 'tapon "^NoSuchElement$" %s\n' "$bad" > "$jf"
  : > "$TMP/curl.log"
  out=$(drv script "$jf" 2>&1); rc=$?
  if [ "$rc" = 2 ] && ! grep -q '/touch' "$TMP/curl.log"; then
    ok "a malformed --else-near is refused before anything is tapped: $bad"
  else
    no "a malformed --else-near is refused before anything is tapped: $bad" "rc=$rc"
  fi
done

# include-if runs the included file when the pattern matches
jf="$TMP/incif-main.journey"
printf 'include-if "^SCAN$" incif-sub.journey\n' > "$jf"
printf 'log included\n' > "$TMP/incif-sub.journey"
: > "$TMP/curl.log"
out=$(drv script "$jf" 2>&1); rc=$?
if [ "$rc" = 0 ] && grep -q 'included' <<< "$out"; then
  ok "include-if runs the sub-journey when the pattern is visible"
else
  no "include-if runs the sub-journey when the pattern is visible" "rc=$rc out=$out"
fi

# include-if skips when the pattern does not match
jf="$TMP/incif-skip.journey"
printf 'include-if "^NoSuchElement$" incif-sub.journey\nlog continued\n' > "$jf"
: > "$TMP/curl.log"
out=$(drv script "$jf" 2>&1); rc=$?
if [ "$rc" = 0 ] && grep -q 'continued' <<< "$out" && ! grep -q 'included' <<< "$out"; then
  ok "include-if skips when the pattern is not visible"
else
  no "include-if skips when the pattern is not visible" "rc=$rc out=$out"
fi

# include-if-not is the inverse
jf="$TMP/incifnot.journey"
printf 'include-if-not "^NoSuchElement$" incif-sub.journey\n' > "$jf"
: > "$TMP/curl.log"
out=$(drv script "$jf" 2>&1); rc=$?
if [ "$rc" = 0 ] && grep -q 'included' <<< "$out"; then
  ok "include-if-not runs the sub-journey when the pattern is absent"
else
  no "include-if-not runs the sub-journey when the pattern is absent" "rc=$rc out=$out"
fi

echo
echo "putting the keyboard away"
# iOS has no API for it, so there is no driver route either — see the block in
# driver.sh. What is testable here is that both measured methods are tried, in
# the order that puts the harmless one first, and that the answer is read back
# rather than assumed.

: > "$TMP/curl.log"
out=$(drv dismiss); rc=$?
if [ "$rc" = 0 ] && case "$out" in *"already down"*) true ;; *) false ;; esac &&
   ! grep -q '/touch' "$TMP/curl.log"; then
  ok "dismiss on a keyboard that is already down taps nothing"
else
  no "dismiss on a keyboard that is already down taps nothing" "rc=$rc: $out"
fi

: > "$TMP/curl.log"
pt=$(drv blank | tr ' ' ',')
out=$(KB_UNTIL=touch drv dismiss); rc=$?
if [ "$rc" = 0 ] && case "$out" in *"with a tap at $pt"*) true ;; *) false ;; esac; then
  ok "dismiss tries the blank tap first, and says where it tapped"
else
  no "dismiss tries the blank tap first, and says where it tapped" "blank=$pt rc=$rc: $out"
fi

# The point has to be somewhere a tap does nothing, which is the whole claim.
chk=$(REPO="$REPO" python3 - "$FIX/iphone-portrait-keyboard-up.json" 402 874 \
        "$FIX/ipad-landscape-keyboard-up.json" 1194 834 <<'PYCHK'
import json, os, sys
sys.path.insert(0, os.environ["REPO"] + "/bin")
import resolve
bad = []
for i in (0, 3):
    path, w, h = sys.argv[1 + i], float(sys.argv[2 + i]), float(sys.argv[3 + i])
    hier = json.load(open(path))
    b = resolve.blank_point(hier, w, h)
    if "point" not in b:
        bad.append("%s: %s" % (path, b["error"]))
        continue
    px, py = b["point"]
    g = resolve.keyboard_geometry(hier["axElement"], w, h)
    top = h if g is None else g[0]
    if py >= top:
        bad.append("%s: %g is not above the keyboard at %g" % (path, py, top))
    for (rx, ry, rw, rh), why in resolve.obstacles(hier, w, h):
        if rx <= px <= rx + rw and ry <= py <= ry + rh:
            bad.append("%s: %s,%s is inside %r" % (path, px, py, why))
print("|".join(bad))
PYCHK
)
[ -z "$chk" ] && ok "the blank point is above the keyboard and on top of nothing" \
  || no "the blank point is above the keyboard and on top of nothing" "$chk"

out=$(python3 "$REPO/bin/resolve.py" --blank --width 60 --height 60 \
        < "$FIX/iphone-portrait-keyboard-up.json" 2>&1); rc=$?
[ "$rc" = 5 ] && ok "a screen with no room above the keyboard is refused, not guessed at" \
  || no "a screen with no room above the keyboard is refused, not guessed at" "rc=$rc: $out"

: > "$TMP/curl.log"
out=$(KB_UNTIL=pressKey drv dismiss); rc=$?
if [ "$rc" = 0 ] && case "$out" in *'`key return`'*commit*) true ;; *) false ;; esac; then
  ok "when only key return works, dismiss says so and what it may have committed"
else
  no "when only key return works, dismiss says so and what it may have committed" "rc=$rc: $out"
fi

: > "$TMP/curl.log"
out=$(KB_UNTIL=pressKey drv dismiss --no-key); rc=$?
if [ "$rc" = 1 ] && ! grep -q '/pressKey' "$TMP/curl.log"; then
  ok "--no-key stops before the method that can submit the field"
else
  no "--no-key stops before the method that can submit the field" "rc=$rc: $out"
fi

: > "$TMP/curl.log"
out=$(KB_UNTIL=never drv dismiss); rc=$?
if [ "$rc" = 1 ] && case "$out" in *"still up after a tap"*) true ;; *) false ;; esac; then
  ok "a keyboard that will not go is reported as still up, not as dismissed"
else
  no "a keyboard that will not go is reported as still up, not as dismissed" "rc=$rc: $out"
fi

# The refusal is the place a caller meets this problem, so that is where the
# verb has to be named.
out=$(python3 "$REPO/bin/resolve.py" '^SETTINGS' --width 402 --height 874 --point \
        < "$TMP/kb-pos.json" 2>&1 | tr '\n' ' ' | tr -s ' ')
case "$out" in
  *"driver.sh dismiss"*) ok "the under-the-keyboard refusal names the verb that fixes it" ;;
  *) no "the under-the-keyboard refusal names the verb that fixes it" "$out" ;;
esac

echo
echo "expect / expect-not wait for a condition (item 41)"
# Default timeout 0: one check, answered at once, no heartbeat and no sleep — so
# existing journeys do not silently start waiting.
out=$(drv expect '^SCAN$' 2>&1); rc=$?
[ "$rc" = 0 ] && ok "expect passes at once when the element is present" \
  || no "expect passes at once when the element is present" "rc=$rc: $out"

out=$(drv expect '^ZZNOPE$' 2>&1); rc=$?
{ [ "$rc" = 1 ] && ! grep -q 'waiting for' <<< "$out"; } \
  && ok "expect with no timeout fails immediately, with no heartbeat" \
  || no "expect with no timeout fails immediately, with no heartbeat" "rc=$rc: $out"

out=$(drv expect-not '^ZZNOPE$' 2>&1); rc=$?
[ "$rc" = 0 ] && ok "expect-not passes at once when the element is absent" \
  || no "expect-not passes at once when the element is absent" "rc=$rc: $out"

# A timeout>0 on a condition that never comes: poll to the deadline, one
# heartbeat a second, then fail naming the limit. The stub never changes, so this
# exercises the give-up path; returning the moment it is met is the loop checking
# before it sleeps.
start=$(date +%s); out=$(drv expect '^ZZNOPE$' 2 2>&1); rc=$?
elapsed=$(( $(date +%s) - start ))
{ [ "$rc" = 1 ] && grep -q '1/2s' <<< "$out" \
    && grep -q 'not found after 2s' <<< "$out" && [ "$elapsed" -ge 2 ]; } \
  && ok "expect <timeout> polls with a per-second heartbeat, then fails naming the limit" \
  || no "expect <timeout> polls with a per-second heartbeat, then fails naming the limit" \
       "rc=$rc t=${elapsed}s: $(printf '%s' "$out" | tr '\n' '|')"

out=$(drv expect-not '^SCAN$' 1 2>&1); rc=$?
{ [ "$rc" = 1 ] && grep -q 'to clear (1/1s)' <<< "$out" \
    && grep -q 'is present after 1s' <<< "$out"; } \
  && ok "expect-not <timeout> waits for it to clear, then fails naming the limit" \
  || no "expect-not <timeout> waits for it to clear, then fails naming the limit" \
       "rc=$rc: $(printf '%s' "$out" | tr '\n' '|')"

# A non-numeric timeout must not crash the step — treat it as no timeout.
out=$(drv expect '^ZZNOPE$' notanumber 2>&1); rc=$?
{ [ "$rc" = 1 ] && ! grep -q 'waiting for' <<< "$out"; } \
  && ok "a non-numeric timeout is treated as zero, not a crash" \
  || no "a non-numeric timeout is treated as zero, not a crash" "rc=$rc: $out"

echo
echo "flag column is bracketed and fixed-width (item 32)"
# A selected element must show [S ] not bare S before the label
sel_fix='{"axElement":{"elementType":0,"frame":{"X":0,"Y":0,"Width":402,"Height":874},"children":[
 {"elementType":9,"label":"SETTINGS","selected":true,"frame":{"X":0,"Y":770,"Width":80,"Height":70}},
 {"elementType":9,"label":"CHAT","frame":{"X":80,"Y":770,"Width":80,"Height":70}}]}}'
treeout=$(printf '%s' "$sel_fix" | python3 "$REPO/bin/tree.py" tree 2>&1)
case "$treeout" in
  *"[S ]"*SETTINGS*) ok "a selected element shows [S ] before the label" ;;
  *) no "a selected element shows [S ] before the label" "got: $treeout" ;;
esac
case "$treeout" in
  *"    "*CHAT*) ok "an unflagged element has a blank field keeping columns aligned" ;;
  *) no "an unflagged element has a blank field keeping columns aligned" "got: $treeout" ;;
esac

echo
echo "explain: consecutive identical markers collapse (item 34)"
# resolve.py explain should show one marker with "(replaces, not compounds)"
exp_fix='{"axElement":{"elementType":0,"frame":{"X":0,"Y":0,"Width":402,"Height":874},"children":[
 {"elementType":1,"frame":{"X":0,"Y":0,"Width":134,"Height":291.333},"children":[
  {"elementType":1,"frame":{"X":0,"Y":0,"Width":134,"Height":291.333},"children":[
   {"elementType":9,"label":"LOC1","frame":{"X":12.5,"Y":182.5,"Width":91.7,"Height":16}}]}]}]}}'
expout=$(printf '%s' "$exp_fix" | $R "^LOC1$" --width 402 --height 874 --explain 2>&1)
case "$expout" in
  *"replaces, not compounds"*) ok "consecutive identical markers collapse with a note" ;;
  *) no "consecutive identical markers collapse with a note" "got: $expout" ;;
esac

echo
echo "a marker is used only after it passes a check against the screen (item 102)"
# Three fixtures rebuilt from recorded frames (each says so in its _note): a
# pixel-sized node that is not a marker, and three real markers that must still
# be applied. Before item 102, Calendar's Continue resolved to y=559.3.
mk=$($R '^Continue$' --width 414 --height 896 --point --index 0 < "$FIX/marker-calendar-pixel-node.json" 2>&1)
[ "$mk" = "207 781" ] && ok "a node the size of the screen in pixels is not taken as a 1/3 marker" \
  || no "a node the size of the screen in pixels is not taken as a 1/3 marker" "got: $mk"
mk=$($R '^Continue$' --width 414 --height 896 --explain --index 0 < "$FIX/marker-calendar-pixel-node.json" 2>&1)
case "$mk" in *"refused marker 1242x2688 at -414,-896: larger than the screen"*) ok "--explain names the refused marker and why" ;;
  *) no "--explain names the refused marker and why" "got: $mk" ;; esac
mk=$($R '^THIRD SCALE LABEL$' --width 402 --height 874 --point < "$FIX/marker-flutter-third-scale.json" 2>&1)
[ "$mk" = "200.7 146.1" ] && ok "Flutter's 1/3-scale marker is still applied" \
  || no "Flutter's 1/3-scale marker is still applied" "got: $mk"
mk=$($R '^42 - Camden' --width 402 --height 874 --point < "$FIX/marker-flutter-third-scale.json" 2>&1)
[ "$mk" = "200.6 331" ] && ok "an overlay's offset marker is still applied" \
  || no "an overlay's offset marker is still applied" "got: $mk"
mk=$($R '^App Library$' --width 414 --height 896 --point < "$FIX/marker-home-paged-scroll.json" 2>&1)
[ "$mk" = "207 90" ] && ok "a paged scroll view's offset marker is still applied" \
  || no "a paged scroll view's offset marker is still applied" "got: $mk"
# A 1/3 marker whose sibling already lies in screen points is refuted by the
# sibling: 44,756 cannot be inside a 138x298.7 space.
mk=$(printf '%s' '{"axElement":{"elementType":0,"frame":{"X":0,"Y":0,"Width":414,"Height":896},"children":[
 {"elementType":1,"frame":{"X":0,"Y":0,"Width":414,"Height":896},"children":[
  {"elementType":1,"frame":{"X":0,"Y":0,"Width":138,"Height":298.667}},
  {"elementType":9,"label":"GO","frame":{"X":44,"Y":756,"Width":326,"Height":50}}]}]}}' |
  $R '^GO$' --width 414 --height 896 --point 2>&1)
[ "$mk" = "207 781" ] && ok "a 1/3 marker is refused when a sibling lies outside it" \
  || no "a 1/3 marker is refused when a sibling lies outside it" "got: $mk"

echo
echo "a full-screen wrapper beside a 1/3 marker does not refute it (item 178)"
# Rebuilt from a Flutter store/PIN screen after a dropdown pick: the wrapper
# reports 0,0 393x852 and its contents are in the 1/3 space like the rest.
W178="$FIX/marker-flutter-wrapper-sibling.json"
mk=$($R '^SUBMIT$' --width 393 --height 852 --point < "$W178" 2>&1)
[ "$mk" = "196.5 550.2" ] && ok "SUBMIT resolves in the 1/3 space despite a full-screen sibling" \
  || no "SUBMIT resolves in the 1/3 space despite a full-screen sibling" "got: $mk"
mk=$($R '^Enter The PIN$' --width 393 --height 852 --point < "$W178" 2>&1)
[ "$mk" = "196.5 473.8" ] && ok "the PIN field resolves in the 1/3 space" \
  || no "the PIN field resolves in the 1/3 space" "got: $mk"
mk=$($R '^4887 - Boss' --width 393 --height 852 --point < "$W178" 2>&1)
[ "$mk" = "196.5 378" ] && ok "a field under a nested full-screen wrapper keeps the 1/3 space" \
  || no "a field under a nested full-screen wrapper keeps the 1/3 space" "got: $mk"
mk=$($R '^4887 - Boss' --width 393 --height 852 --explain < "$W178" 2>&1)
case "$mk" in *"identity marker 393x852 at 0,0 ignored"*) ok "--explain says the identity marker was ignored" ;;
  *) no "--explain says the identity marker was ignored" "got: $mk" ;; esac
# Item 188: the two item 178 rules are Flutter's, and apply only where the
# framework says frames need correcting. MD_FRAME_CORRECTION=0 is a framework
# that says they do not: the full-screen sibling refutes the 1/3 marker again.
mk=$(MD_FRAME_CORRECTION=0 $R '^SUBMIT$' --width 393 --height 852 --point < "$W178" 2>&1)
[ "$mk" != "196.5 550.2" ] && ok "without frame correction, item 178's sibling rule does not apply" \
  || no "without frame correction, item 178's sibling rule does not apply" "got: $mk"
mk=$(MD_FRAME_CORRECTION=0 $R '^4887 - Boss' --width 393 --height 852 --explain < "$W178" 2>&1)
case "$mk" in *"identity marker 393x852 at 0,0 ignored"*) no "without frame correction, an identity marker is not ignored" "got: $mk" ;;
  *) ok "without frame correction, an identity marker is not ignored" ;; esac
mk=$(MD_FRAME_CORRECTION=1 $R '^SUBMIT$' --width 393 --height 852 --point < "$W178" 2>&1)
[ "$mk" = "196.5 550.2" ] && ok "with frame correction on, item 178's rules apply" \
  || no "with frame correction on, item 178's rules apply" "got: $mk"
# An identity marker whose contents are in screen points still resets the space.
mk=$(printf '%s' '{"axElement":{"elementType":0,"frame":{"X":0,"Y":0,"Width":393,"Height":852},"children":[
 {"elementType":1,"frame":{"X":0,"Y":0,"Width":393,"Height":852},"children":[
  {"elementType":1,"frame":{"X":0,"Y":0,"Width":131,"Height":284}},
  {"elementType":1,"frame":{"X":10,"Y":10,"Width":100,"Height":100},"children":[
   {"elementType":1,"frame":{"X":0,"Y":0,"Width":393,"Height":852},"children":[
    {"elementType":9,"label":"BIG","frame":{"X":40,"Y":600,"Width":300,"Height":50}}]}]}]}]}}' |
  $R '^BIG$' --width 393 --height 852 --point 2>&1)
[ "$mk" = "190 625" ] && ok "an identity marker with contents in screen points still resets the space" \
  || no "an identity marker with contents in screen points still resets the space" "got: $mk"

echo
echo "partial keyboard coverage noted (item 35)"
# An element whose top (y=540) is above the keyboard (top=569) but centre
# (y=580) is below it should note the partial coverage.
printf '%s' '{"axElement":{"elementType":0,"frame":{"X":0,"Y":0,"Width":402,"Height":874},"children":[
 {"elementType":19,"label":"SystemInputAssistantView","frame":{"X":0,"Y":569,"Width":402,"Height":48}},
 {"elementType":19,"label":"UIKeyboardLayoutStar","frame":{"X":0,"Y":617,"Width":402,"Height":257}},
 {"elementType":9,"label":"PARTIAL","frame":{"X":50,"Y":540,"Width":200,"Height":80}},
 {"elementType":9,"label":"ABOVE","frame":{"X":50,"Y":100,"Width":200,"Height":44}}]}}' > "$TMP/kb-partial.json"
msg=$($R "^PARTIAL$" --width 402 --height 874 --point < "$TMP/kb-partial.json" 2>&1 | tr '\n' ' ' | tr -s ' ')
case "$msg" in
  *"partially covered"*) ok "an element with its top above the keyboard is noted as partially covered" ;;
  *) no "an element with its top above the keyboard is noted as partially covered" "got: $msg" ;;
esac

echo
echo "expect-cmd polls a command (item 41 remainder)"
# expect-cmd with a passing command succeeds
out=$(drv expect-cmd "true" 2 2>&1); rc=$?
[ "$rc" = 0 ] && ok "expect-cmd passes when the command succeeds" \
  || no "expect-cmd passes when the command succeeds" "rc=$rc: $out"
# expect-cmd with a failing command fails
start=$(date +%s); out=$(drv expect-cmd "false" 1 2>&1); rc=$?
elapsed=$(( $(date +%s) - start ))
{ [ "$rc" = 1 ] && [ "$elapsed" -ge 1 ]; } \
  && ok "expect-cmd fails after the timeout when the command never succeeds" \
  || no "expect-cmd fails after the timeout when the command never succeeds" "rc=$rc t=${elapsed}s"

echo
echo "named value profiles (item 37)"
# PROFILE=<name> loads .maestro-drive.conf.<name> on top of the base
mkdir -p "$TMP/prof"
printf ': "${APP_ID:=base.app}"\n: "${APP_USER:=baseuser}"\n: "${MAC_HOST:=stub}"\n: "${MAC_FQDN:=s}"\n' > "$TMP/prof/.maestro-drive.conf"
printf 'APP_USER=altuser\n' > "$TMP/prof/.maestro-drive.conf.alt"
base_user=$(cd "$TMP/prof" && bash -c '. "'"$REPO"'/bin/config.sh" && echo "$APP_USER"' 2>/dev/null)
alt_user=$(cd "$TMP/prof" && PROFILE=alt bash -c '. "'"$REPO"'/bin/config.sh" && echo "$APP_USER"' 2>/dev/null)
[ "$base_user" = "baseuser" ] && ok "base conf loads its own APP_USER" \
  || no "base conf loads its own APP_USER" "got: $base_user"
[ "$alt_user" = "altuser" ] && ok "PROFILE=alt overrides APP_USER from the profile" \
  || no "PROFILE=alt overrides APP_USER from the profile" "got: $alt_user"

echo
echo "compact tree mode (item 43)"
# text mode filters keyboard/status-bar, dedupes, omits frames
treeout=$(python3 "$REPO/bin/tree.py" text < "$FIX/iphone-portrait-keyboard-up.json" 2>&1)
grep -q "key " <<< "$treeout" \
  && no "text mode filters keyboard keys" "key still present" \
  || ok "text mode filters keyboard keys"
grep -q "statusbar" <<< "$treeout" \
  && no "text mode filters the status bar" "statusbar still present" \
  || ok "text mode filters the status bar"
# frames (the "1234,567 " column) should be absent
grep -qE '^ *[0-9]+,[0-9]' <<< "$treeout" \
  && no "text mode omits frames" "frames present" \
  || ok "text mode omits frames"
# an empty screen prints the hint
emptyfix='{"axElement":{"elementType":0,"frame":{"X":0,"Y":0,"Width":402,"Height":874},"children":[]}}'
hintout=$(printf '%s' "$emptyfix" | python3 "$REPO/bin/tree.py" text 2>&1)
case "$hintout" in
  *"no text nodes"*) ok "text mode prints a hint on an empty screen" ;;
  *) no "text mode prints a hint on an empty screen" "got: $hintout" ;;
esac

echo
echo "assert enabled/disabled state (item 38)"
# resolve.py --enabled/--disabled filter, tested directly against a synthetic fixture
dis_fix='{"axElement":{"elementType":0,"frame":{"X":0,"Y":0,"Width":402,"Height":874},"children":[
 {"elementType":9,"label":"SUBMIT","enabled":false,"frame":{"X":50,"Y":100,"Width":200,"Height":44}},
 {"elementType":9,"label":"CANCEL","enabled":true,"frame":{"X":50,"Y":200,"Width":200,"Height":44}}]}}'
# --enabled on a disabled element fails
printf '%s' "$dis_fix" | $R "^SUBMIT$" --width 402 --height 874 --point --enabled >/dev/null 2>&1
rc=$?; [ "$rc" = 3 ] && ok "resolve --enabled rejects a disabled match" \
  || no "resolve --enabled rejects a disabled match" "rc=$rc"

# --enabled on an enabled element passes
printf '%s' "$dis_fix" | $R "^CANCEL$" --width 402 --height 874 --point --enabled >/dev/null 2>&1
rc=$?; [ "$rc" = 0 ] && ok "resolve --enabled passes an enabled match" \
  || no "resolve --enabled passes an enabled match" "rc=$rc"

# --disabled on a disabled element passes
printf '%s' "$dis_fix" | $R "^SUBMIT$" --width 402 --height 874 --point --disabled >/dev/null 2>&1
rc=$?; [ "$rc" = 0 ] && ok "resolve --disabled passes a disabled match" \
  || no "resolve --disabled passes a disabled match" "rc=$rc"

# --disabled on an enabled element fails
printf '%s' "$dis_fix" | $R "^CANCEL$" --width 402 --height 874 --point --disabled >/dev/null 2>&1
rc=$?; [ "$rc" = 3 ] && ok "resolve --disabled rejects an enabled match" \
  || no "resolve --disabled rejects an enabled match" "rc=$rc"

# journey: expect "^SUBMIT$" disabled passes on a disabled element
printf '%s' "$dis_fix" > "$TMP/dis-fix.json"
jf="$TMP/expect-dis.journey"
printf 'expect "^SUBMIT$" disabled\n' > "$jf"
out=$(PATH="$TMP/stub:$PATH" CURL_LOG="$TMP/curl.log" \
      FIXTURE="$TMP/dis-fix.json" bash "$DBIN/driver.sh" script "$jf" 2>&1); rc=$?
[ "$rc" = 0 ] && ok "journey: expect <pat> disabled passes on a disabled element" \
  || no "journey: expect <pat> disabled passes on a disabled element" "rc=$rc: $out"

echo
echo "a journey runs to the end even when a verb drains stdin (item 36)"
# The read must own its own fd: a verb that shells out to something reading stdin
# (ssh, historically) would otherwise swallow the rest of the file and end the run
# at line 1 with status 0. Reproduce the eater with a curl stub that drains stdin,
# and assert every line still runs. With the read on fd 0 (the old bug) the drain
# eats the journey; on its own fd it cannot.
mkdir -p "$TMP/stub-eat"
cat > "$TMP/stub-eat/curl" <<'CURLSH'
#!/usr/bin/env bash
cat >/dev/null 2>&1 || true       # the stdin eater, like ssh reading fd 0
prev=; for a in "$@"; do case "$a" in http*) url=$a ;; esac
  [ "$prev" = -d ] && body=$a; prev=$a; done
case "$url" in
  */status)         printf '200' ;;
  */isScreenStatic) printf '{"isScreenStatic":true}' ;;
  */deviceInfo)     printf '{"widthPoints":402,"heightPoints":874}' ;;
  *)                printf '{}' ;;
esac
CURLSH
chmod +x "$TMP/stub-eat/curl"
printf 'tap 1 1\ntap 2 2\ntap 3 3\nlog done\n' > "$TMP/eat.journey"
out=$(PATH="$TMP/stub-eat:$PATH" FIXTURE="$FIX/iphone-portrait-keyboard-up.json" \
      bash "$DBIN/driver.sh" script "$TMP/eat.journey" </dev/null 2>&1); rc=$?
oks=$(printf '%s\n' "$out" | grep -c '  ok   ')
{ [ "$rc" = 0 ] && [ "$oks" = 4 ]; } \
  && ok "all 4 lines run despite a stdin-draining verb, exit 0" \
  || no "all 4 lines run despite a stdin-draining verb, exit 0" "rc=$rc oks=$oks: $(printf '%s' "$out" | tr '\n' '|')"

# The failure path still stops the run and returns non-zero (the fd is closed on
# it too), and the line after the failure does not run.
printf 'expect ^ZZNOPE$\nlog unreached\n' > "$TMP/fail.journey"
out=$(drv script "$TMP/fail.journey" 2>&1); rc=$?
{ [ "$rc" != 0 ] && grep -q 'FAILED at' <<< "$out" \
    && ! grep -q 'unreached' <<< "$out"; } \
  && ok "a failing step stops the journey, returns non-zero, and runs no further" \
  || no "a failing step stops the journey, returns non-zero, and runs no further" "rc=$rc: $(printf '%s' "$out" | tr '\n' '|')"
# And it leaves the failure line for the journey lock (item 181), under the
# session id, so piping the output away cannot hide it.
rm -rf "$TMPDIR/maestro-drive-failed"
# A session id turns the build gate on (item 182): give it a device that reports
# a build, and a confirmation of that build.
GBIN="$TMP/gbin"; rm -rf "$GBIN"; cp -r "$DBIN" "$GBIN"; cp "$REPO/bin/buildgate.py" "$GBIN/"
cat >> "$GBIN/lib.sh" <<'GLIB'
_dev(){ printf '%s' "$DEV"; }
PLATFORM_SH=/stub/platform.sh
_ssh(){ case "$*" in *installed-info*) printf 'container=/c/App.app\nepoch=1700000000\nversion=1.0\nbuild=%s\n' "${STUB_BUILD:-7}" ;; esac; }
_mac(){ _ssh "$*"; }
GLIB
gdrv(){ PATH="$TMP/stub:$PATH" CURL_LOG="$TMP/curl.log" \
        FIXTURE="$FIX/iphone-portrait-keyboard-up.json" bash "$GBIN/driver.sh" "$@" 2>&1; }
rm -rf "$HOME/.local/state/maestro-drive/builds"
printf 'container=/c/App.app\nepoch=1700000000\nversion=1.0\nbuild=7\n' \
  | python3 "$REPO/bin/buildgate.py" confirm test.app stub "release/3.49" >/dev/null
CLAUDE_CODE_SESSION_ID=sess-181 gdrv script "$TMP/fail.journey" >/dev/null 2>&1
mk=$(cat "$TMPDIR"/maestro-drive-failed/sess-181.* 2>/dev/null)
case "$mk" in *"journey: FAILED at $TMP/fail.journey:1"*) ok "a failed journey leaves a marker under the session id (item 181)" ;;
  *) no "a failed journey leaves a marker under the session id (item 181)" "got: $mk $(ls "$TMPDIR/maestro-drive-failed" 2>&1)" ;; esac
rm -rf "$TMPDIR/maestro-drive-failed"
# The failure names the journeys whose first step is an expect that matches
# the screen the run stopped on (item 181).
mkdir -p "$TMP/here"
printf 'expect ^ZZNOPE$\n' > "$TMP/here/01-fail.journey"
printf '# comment\nlog starting\nexpect "^SCAN$"\ntapon x\n' > "$TMP/here/02-from-here.journey"
printf 'expect "^Nowhere At All$"\n' > "$TMP/here/03-elsewhere.journey"
out=$(drv script "$TMP/here/01-fail.journey" 2>&1)
{ grep -q '02-from-here.journey' <<< "$out" && ! grep -q '03-elsewhere' <<< "$out"; } \
  && ok "a failure names the journeys that start on the screen it stopped on (item 181)" \
  || no "a failure names the journeys that start on the screen it stopped on (item 181)" "$(printf '%s' "$out" | tail -5 | tr '\n' '|')"

echo
echo "in a session, no journey runs on a build the user has not confirmed (item 182)"
printf 'expect "^SCAN$"\n' > "$TMP/ok.journey"
out=$(CLAUDE_CODE_SESSION_ID=s182 gdrv script "$TMP/ok.journey"); rc=$?
{ [ "$rc" = 0 ] && grep -q 'ok   ' <<< "$out"; } \
  && ok "the confirmed build runs" || no "the confirmed build runs" "rc=$rc: $(printf '%s' "$out" | tr '\n' '|')"
out=$(CLAUDE_CODE_SESSION_ID=s182 STUB_BUILD=8 gdrv script "$TMP/ok.journey"); rc=$?
{ [ "$rc" = 6 ] && grep -q 'not the one the user confirmed' <<< "$out" && grep -q 'build' <<< "$out" \
  && grep -q 'confirm-build.sh' <<< "$out" && ! grep -q 'ok   ' <<< "$out"; } \
  && ok "a different build is refused, naming what differs and the user's command" \
  || no "a different build is refused, naming what differs and the user's command" "rc=$rc: $(printf '%s' "$out" | tr '\n' '|')"
mv "$HOME/.local/state/maestro-drive/builds/test.app@stub.json" "$HOME/.local/state/maestro-drive/builds/test.app@other-device.json"
out=$(CLAUDE_CODE_SESSION_ID=s182 gdrv script "$TMP/ok.journey"); rc=$?
mv "$HOME/.local/state/maestro-drive/builds/test.app@other-device.json" "$HOME/.local/state/maestro-drive/builds/test.app@stub.json"
{ [ "$rc" = 6 ] && grep -q 'no build is confirmed' <<< "$out"; } \
  && ok "a confirmation for another device does not count" \
  || no "a confirmation for another device does not count" "rc=$rc: $(printf '%s' "$out" | tr '\n' '|')"
out=$(CLAUDE_CODE_SESSION_ID=s182 gdrv script --steps 'expect "^SCAN$"'); rc=$?
[ "$rc" = 0 ] && ok "--steps passes through the same gate" || no "--steps passes through the same gate" "rc=$rc"
rm -rf "$HOME/.local/state/maestro-drive/builds"
out=$(CLAUDE_CODE_SESSION_ID=s182 gdrv script "$TMP/ok.journey"); rc=$?
{ [ "$rc" = 6 ] && grep -q 'no build is confirmed' <<< "$out"; } \
  && ok "with no confirmation at all, nothing runs" || no "with no confirmation at all, nothing runs" "rc=$rc: $(printf '%s' "$out" | tr '\n' '|')"
out=$(gdrv script "$TMP/ok.journey"); rc=$?
[ "$rc" = 0 ] && ok "outside a session (the user's terminal, these tests) there is no gate" \
  || no "outside a session (the user's terminal, these tests) there is no gate" "rc=$rc"

echo
echo "a dead device driver names the real cause, not the relay (item 46)"
# _devdrv_hint asks the platform whether the device is locked, and reads the
# Mac's device driver log, on a status failure. Extract just that function and
# drive it with a fake _ssh, so no Mac is needed.
#
# The lock probe answers by EXIT STATUS now, not by printing: 0 locked, 1 not,
# 2 the question does not apply — which is what a simulator udid gets, and is
# how the check self-gates. PLATFORM_SH is what lib.sh would have set.
DRVLOG='Testing started\nThe connection was invalidated\n** TEST EXECUTE FAILED **\n'
if ( DEV=devudid
     PLATFORM_SH=/x/platform.sh
     _ssh(){ case "$*" in *locked*) return 1 ;; *devdrv-*) printf "$DRVLOG" ;; esac; }
     _mac(){ _ssh "$*"; }
     source <(sed -n '/^_devdrv_hint()/,/^}/p' "$REPO/bin/driver.sh")
     out=$(_devdrv_hint 2>&1)
     grep -q 'devdrv-devudid.log' <<< "$out" &&
     grep -q 'connection was invalidated' <<< "$out" &&
     grep -q 'item 46' <<< "$out" &&
     ! grep -q 'LOCKED' <<< "$out" ); then
  ok "an unlocked device with a dead driver surfaces ~/devdrv-<udid>.log and item 46"
else
  no "an unlocked device with a dead driver surfaces ~/devdrv-<udid>.log and item 46" "hint missing or wrong"
fi
if ( DEV=devudid
     PLATFORM_SH=/x/platform.sh
     _ssh(){ case "$*" in *locked*) return 0 ;; *devdrv-*) printf "$DRVLOG" ;; esac; }
     _mac(){ _ssh "$*"; }
     source <(sed -n '/^_devdrv_hint()/,/^}/p' "$REPO/bin/driver.sh")
     out=$(_devdrv_hint 2>&1)
     grep -q 'LOCKED' <<< "$out" &&
     grep -qi 'unlock' <<< "$out" ); then
  ok "a locked phone is named first — unlock it — ahead of the relay/log noise"
else
  no "a locked phone is named first — unlock it — ahead of the relay/log noise" "lock hint missing"
fi
# A simulator: the lock question does not apply, so the verb exits 2 and the
# hint must stay silent. `return 0` here would mean "locked" and is the bug this
# guards.
if ( DEV=simudid; PLATFORM_SH=/x/platform.sh
     _ssh(){ case "$*" in *locked*) return 2 ;; *) return 0 ;; esac; }
     _mac(){ _ssh "$*"; }
     source <(sed -n '/^_devdrv_hint()/,/^}/p' "$REPO/bin/driver.sh")
     out=$(_devdrv_hint 2>&1); [ -z "$out" ] ); then
  ok "no lock and no device log means no extra output (a simulator run is unaffected)"
else
  no "no lock and no device log means no extra output (a simulator run is unaffected)" "printed something"
fi

# Item 165. The fake _ssh runs the remote half for real, against a log in a
# scratch HOME, so the tail and the whole-log match are both exercised.
HH="$TMP/hint165"; mkdir -p "$HH"
_hint165() {  # _hint165 <log text>
  printf '%b' "$1" > "$HH/devdrv-devudid.log"
  ( DEV=devudid; PLATFORM_SH=/x/platform.sh
    _mac(){ case "$*" in *locked*) return 1 ;; *) HOME="$HH" RDIR="$HH" bash "$REPO/remote/verbs.sh" "$@" ;; esac; }
    source <(sed -n '/^_devdrv_hint()/,/^}/p' "$REPO/bin/driver.sh")
    _devdrv_hint 2>&1 ); }
out=$(_hint165 'Device orientation is 5\nScreenSizeHelper.swift:99: Fatal error: Not implemented yet\nRestarting after unexpected exit\nTest Suite All tests failed\nExecuted 1 test, with 1 failure\nTest session results\n** TEST EXECUTE FAILED **\nTesting failed:\n\tmaestro-driver-iosUITests crashed\n')
case "$out" in
  *"FACE-UP crash (item 50)"*) ok "the face-up fatal is named when it sits above the last six log lines (item 165)" ;;
  *) no "the face-up fatal is named when it sits above the last six log lines (item 165)" "got: $out" ;; esac
case "$out" in *"@@match"*) no "and the match marker is not shown" "marker printed" ;; *) ok "and the match marker is not shown" ;; esac
out=$(_hint165 "Unable to launch dev.mobile.maestro-driver-iosUITests.xctrunner because it has an invalid code signature, inadequate entitlements or its profile has not been explicitly trusted by the user.\nthe Developer App Certificate is not trusted\n** TEST EXECUTE FAILED **\n")
case "$out" in
  *"NOT TRUST the developer certificate"*"VPN & Device Management"*) ok "an untrusted developer certificate is named with the Settings path (item 165)" ;;
  *) no "an untrusted developer certificate is named with the Settings path (item 165)" "got: $out" ;; esac
case "$out" in *"XCTest session dying"*) no "and item 46's restart advice is not printed for it" "both printed" ;;
  *) ok "and item 46's restart advice is not printed for it" ;; esac
out=$(_hint165 'The connection was invalidated\n** TEST EXECUTE FAILED **\n')
case "$out" in *"session dying (item 46)"*) ok "a log with neither cause still gets item 46's message" ;;
  *) no "a log with neither cause still gets item 46's message" "got: $out" ;; esac

# Item 165, live on the flat XS Max: the touch killed the driver, the proxy
# answered "Bad Gateway" with curl exiting 0, and the tap exited 0 naming nothing.
out=$( ( DEV=PHONEUDID; BASE=http://x; _start(){ :; }; curl(){ printf 'Bad Gateway'; }
         _is_device(){ return 0; }; _devdrv_hint(){ echo "HINT-RAN" >&2; }
         source <(sed -n '/^_gone()/p' "$REPO/bin/driver.sh")
         source <(sed -n '/^_echo_rc()/p' "$REPO/bin/driver.sh")
         source <(sed -n '/^_post()/,/^}/p' "$REPO/bin/driver.sh")
         _post touch '{"x":1,"y":2}'; _echo_rc; echo "rc=$?" ) 2>&1 )
case "$out" in *"died on this action"*"HINT-RAN"*"rc=1"*) ok "a 'Bad Gateway' reply fails the verb and runs the device hint (item 165)" ;;
  *) no "a 'Bad Gateway' reply fails the verb and runs the device hint (item 165)" "got: $out" ;; esac
out=$( ( BASE=http://x; _start(){ :; }; curl(){ printf '{"ok":true}'; }
         source <(sed -n '/^_gone()/p' "$REPO/bin/driver.sh")
         source <(sed -n '/^_echo_rc()/p' "$REPO/bin/driver.sh")
         source <(sed -n '/^_post()/,/^}/p' "$REPO/bin/driver.sh")
         _post touch '{}'; _echo_rc; echo "rc=$?" ) 2>&1 )
case "$out" in *'{"ok":true}'*"rc=0"*) ok "a normal reply is printed and the verb exits 0" ;;
  *) no "a normal reply is printed and the verb exits 0" "got: $out" ;; esac

# Item 165, landscape. A registered phone answering wider than tall is warned
# about; a simulator, or a phone upright, is not.
_screen165() {  # _screen165 <udid> <w> <h>
  ( LDIR="$TMP/scr165"; mkdir -p "$LDIR"; DEVICE_MAP="$LDIR/devices.map"
    echo "PHONEUDID 22187 device" > "$DEVICE_MAP"; DEV=$1; BASE=http://x
    _start(){ :; }; curl(){ printf '{"widthPoints": %s, "heightPoints": %s}' "$W" "$H"; }
    W=$2 H=$3
    source <(sed -n '/^_is_device()/,/^}/p' "$REPO/bin/driver.sh")
    source <(sed -n '/^_gt()/p' "$REPO/bin/driver.sh")
    source <(sed -n '/^_ensure_screen()/,/^}/p' "$REPO/bin/driver.sh")
    _ensure_screen 2>&1; echo "rc=$?" ); }
out=$(_screen165 PHONEUDID 812 375)
case "$out" in *"wider than tall"*"rc=0"*) ok "a phone on its side is warned about, and the read still succeeds (item 165)" ;;
  *) no "a phone on its side is warned about, and the read still succeeds (item 165)" "got: $out" ;; esac
out=$(_screen165 PHONEUDID 375 812)
case "$out" in *"wider than tall"*) no "an upright phone gets no landscape warning" "got: $out" ;; *) ok "an upright phone gets no landscape warning" ;; esac
out=$(_screen165 SIMUDID 812 375)
case "$out" in *"wider than tall"*) no "a landscape simulator gets no phone warning" "got: $out" ;; *) ok "a landscape simulator gets no phone warning" ;; esac

echo
echo "a registered physical device resolves like a simulator (item 45)"
# bin/device.sh registers a phone in DEVICE_MAP; _driver_map must merge it so
# _driver_bind finds it. Test the seam by extracting the two functions.
if ( LDIR="$TMP/devseam"; mkdir -p "$LDIR"
     DRIVER_MAP="$LDIR/drivers.map"; DEVICE_MAP="$LDIR/devices.map"
     DPORT_BASE=9101; DRIVER_PORT_BASE=22087
     : > "$DRIVER_MAP"                                   # no simulators
     echo "DEVUDID 22187 device" > "$DEVICE_MAP"         # one phone
     _driver_scan(){ cat "$DRIVER_MAP"; }               # no Mac
     source <(sed -n '/^_driver_map()/,/^}/p' "$REPO/bin/lib.sh")
     source <(sed -n '/^_dport_for()/,/^}/p' "$REPO/bin/lib.sh")
     _driver_map | drain_grep -q "DEVUDID 22187 device" &&
     [ "$(_dport_for 22187)" = 9201 ] ); then
  ok "a device in DEVICE_MAP shows up in the driver map, with the right relay port"
else
  no "a device in DEVICE_MAP shows up in the driver map, with the right relay port" "seam broken"
fi

echo
echo "a second phone gets its own port (item 99)"
# _device_port against a DEVICE_MAP and a canned driver-scan (`<udid> <port>
# <pid>`, one row per live forwarder on the Mac). Extracted, so no Mac.
_dp() {  # _dp <map-rows> <live-rows> <udid> [asked]
  ( DEVICE_MAP="$TMP/dp.map"; DEVICE_PORT_BASE=22187
    printf '%b' "$1" > "$DEVICE_MAP"
    source <(sed -n '/^_device_port()/,/^}/p' "$REPO/bin/device.sh")
    _device_port "$3" "${4:-}" "$(printf '%b' "$2")" 2>/dev/null )
}
[ "$(_dp '' '' PHONE1)" = 22187 ] \
  && ok "the first phone gets the base port" \
  || no "the first phone gets the base port" "got $(_dp '' '' PHONE1)"
[ "$(_dp 'PHONE1 22187 device\n' 'PHONE1 22187 111\n' PHONE2)" = 22188 ] \
  && ok "a second phone with no port asked for gets the next port, not the first phone's" \
  || no "a second phone with no port asked for gets the next port, not the first phone's" "got $(_dp 'PHONE1 22187 device\n' 'PHONE1 22187 111\n' PHONE2)"
[ "$(_dp '' 'PHONE1 22187 111\n' PHONE2)" = 22188 ] \
  && ok "a live forwarder nobody registered still keeps its port" \
  || no "a live forwarder nobody registered still keeps its port" "got $(_dp '' 'PHONE1 22187 111\n' PHONE2)"
[ "$(_dp 'PHONE1 22187 device\nPHONE2 22190 device\n' '' PHONE2)" = 22190 ] \
  && ok "a phone keeps its registered port" \
  || no "a phone keeps its registered port" "got $(_dp 'PHONE1 22187 device\nPHONE2 22190 device\n' '' PHONE2)"
[ "$(_dp 'PHONE2 22187 device\n' 'PHONE1 22187 111\n' PHONE2)" = 22188 ] \
  && ok "a registered port another phone's forwarder now holds is given up" \
  || no "a registered port another phone's forwarder now holds is given up" "got $(_dp 'PHONE2 22187 device\n' 'PHONE1 22187 111\n' PHONE2)"
_dp 'PHONE1 22187 device\n' '' PHONE2 22187 >/dev/null; rc=$?
[ "$rc" = 2 ] \
  && ok "asking for another phone's port is refused" \
  || no "asking for another phone's port is refused" "rc=$rc"
[ "$(_dp '' '' PHONE2 22300)" = 22300 ] \
  && ok "a free port asked for is used as given" \
  || no "a free port asked for is used as given" "got $(_dp '' '' PHONE2 22300)"

echo
echo "the usbmux forwarder follows a phone that reconnected (item 101)"
# A fake usbmuxd, over TCP because a sandbox may forbid Unix sockets, lists
# the phone as DeviceID 5 when the forwarder starts, then
# as 8, as a reconnect does. Connect succeeds only for the current id and then
# echoes. Before item 101 the forwarder kept 5 and reset every connection.
fwd_out=$(timeout 30 python3 - "$REPO/runners/ios-device/iproxy.py" <<'PY'
import os, socket, struct, plistlib, subprocess, sys, threading, time
cur = {"id": 5}
def send(c, p):
    b = plistlib.dumps(p); c.sendall(struct.pack("<IIII", 16 + len(b), 1, 8, 1) + b)
def recv(c):
    h = b""
    while len(h) < 16: h += c.recv(16 - len(h))
    n = struct.unpack("<I", h[:4])[0] - 16; b = b""
    while len(b) < n: b += c.recv(n - len(b))
    return plistlib.loads(b)
def serve(c):
    m = recv(c)
    if m["MessageType"] == "ListDevices":
        send(c, {"DeviceList": [{"DeviceID": cur["id"], "Properties": {"SerialNumber": "PHONE"}}]}); c.close()
    elif m["DeviceID"] == cur["id"]:
        send(c, {"Number": 0})
        while True:
            d = c.recv(100)
            if not d: break
            c.sendall(d)
    else:
        send(c, {"Number": 2}); c.close()
srv = socket.socket(); srv.bind(("127.0.0.1", 0)); srv.listen(8)
os.environ["USBMUXD_SOCKET"] = "127.0.0.1:%d" % srv.getsockname()[1]
threading.Thread(target=lambda: [threading.Thread(target=serve, args=(srv.accept()[0],), daemon=True).start() for _ in iter(int, 1)], daemon=True).start()
s = socket.socket(); s.bind(("127.0.0.1", 0)); port = s.getsockname()[1]; s.close()
stamp = os.path.join(os.environ.get("TMPDIR", "/tmp"), "iproxy-stamp-%d" % os.getpid())
os.environ["MD_IPROXY_STAMP"] = stamp
p = subprocess.Popen([sys.executable, sys.argv[1], "PHONE", str(port)], stdout=subprocess.PIPE, text=True, env=os.environ)
p.stdout.readline()                      # "forwarding ...": it has looked up id 5
cur["id"] = 8                            # the phone reconnects
c = socket.create_connection(("127.0.0.1", port), timeout=5)
c.sendall(b"ping"); got = c.recv(10)
print("echo:", got.decode(errors="replace"))
print("stamped:", os.path.exists(stamp))
p.terminate(); p.wait()
print(p.stdout.read().strip())
PY
)
case "$fwd_out" in *"echo: ping"*) ok "a connection after a reconnect reaches the phone's new device id" ;;
  *) no "a connection after a reconnect reaches the phone's new device id" "got: $fwd_out" ;; esac
case "$fwd_out" in *"stamped: True"*) ok "the forwarder stamps MD_IPROXY_STAMP on a connection (item 112)" ;;
  *) no "the forwarder stamps MD_IPROXY_STAMP on a connection (item 112)" "got: $fwd_out" ;; esac
case "$fwd_out" in *"device id 5 -> 8 (reconnected)"*) ok "the forwarder says the id changed" ;;
  *) no "the forwarder says the id changed" "got: $fwd_out" ;; esac

echo
echo "driver.sh app names the app in front, not just the configured one (item 104)"
# Stubbed like the face-up case below: a curl that serves a tree with Settings
# in front and a runningApp answer of springboard, which is what both phones
# gave with Settings open.
ADIR="$TMP/appverb"; ASTUB="$TMP/appstub"; mkdir -p "$ADIR" "$ASTUB"
cp "$REPO/bin/driver.sh" "$REPO/bin/tree.py" "$REPO/bin/resolve.py" "$REPO/bin/jtok.py" "$ADIR/"
cat > "$ADIR/lib.sh" <<LIBSH
_fs_shared()  { [ "\${TRANSPORT:-ssh}" != ssh ]; }
_ports_here() { [ "\${TRANSPORT:-ssh}" = local ]; }
MAC_HOST=stub; MAC_FQDN=stub.invalid; APP_ID=test.app; DEV=stub; DPORT=1; DRIVER_PORT=1
DRIVER_PORT_BASE=1; RDIR=$TMP/none; JOURNEY_DIR=$TMP/none; SSH_OPTS=(-o X=y); LDIR=$TMP/appverb
_driver_base(){ printf 'http://%s:%s' "\$MAC_FQDN" "\$DPORT"; }
RHELP=$TMP/none; RMODS=$TMP/none/runners; DEVICE_MAP=$TMP/none/devmap; PLATFORM_SH=/x/platform.sh
_driver_bind(){ return 0; }
_rebind(){ return 1; }
_push(){ return 0; }
_ssh(){ return 0; }
_mac(){ return 0; }
LIBSH
cat > "$ASTUB/curl" <<'CURL'
#!/usr/bin/env bash
for a in "$@"; do case "$a" in http*) u=$a;; esac; done
case "$u" in
  */status) printf 200 ;;
  */viewHierarchy) printf '%s' '{"axElement":{"elementType":0,"frame":{"X":0,"Y":0,"Width":0,"Height":0},"children":[{"elementType":2,"label":"Settings","frame":{"X":0,"Y":0,"Width":414,"Height":896}}]}}' ;;
  */runningApp) printf '%s' '{"runningAppBundleId":"com.apple.springboard"}' ;;
  *) printf '{}' ;;
esac
CURL
chmod +x "$ASTUB/curl"
aout=$(PATH="$ASTUB:$PATH" timeout 30 bash "$ADIR/driver.sh" app 2>&1)
case "$aout" in *"in front:      Settings"*) ok "the app in front is named from the tree" ;;
  *) no "the app in front is named from the tree" "got: $aout" ;; esac
case "$aout" in *"configured app test.app: not in front"*) ok "and springboard from runningApp reads as 'configured app not in front'" ;;
  *) no "and springboard from runningApp reads as 'configured app not in front'" "got: $aout" ;; esac

echo
echo "settle tells a moving screen from a dead driver (item 105)"
# The item-104 harness again, with two curls: a screen that never reports
# static while /status answers, and a driver that answers nothing at all.
mkdir -p "$TMP/settle-moving" "$TMP/settle-dead"
printf '#!/usr/bin/env bash\nfor a in "$@";do case "$a" in http*) u=$a;; esac;done\ncase "$u" in */status) printf 200;; */isScreenStatic) printf %%s "{\\"isScreenStatic\\":false}";; *) printf "{}";; esac\n' > "$TMP/settle-moving/curl"
printf '#!/usr/bin/env bash\nfor a in "$@";do case "$a" in http*) u=$a;; esac;done\ncase "$u" in */status) printf 200;; *) exit 7;; esac\n' > "$TMP/settle-dead/curl"
chmod +x "$TMP/settle-moving/curl" "$TMP/settle-dead/curl"
sout=$(PATH="$TMP/settle-moving:$PATH" timeout 30 bash "$ADIR/driver.sh" settle 1 2>&1); src=$?
case "$sout" in *"still moving after 1s — the driver is up"*"SETTLE=0"*) ok "a screen that never settles, with the driver up, is called a moving screen" ;;
  *) no "a screen that never settles, with the driver up, is called a moving screen" "got: $sout" ;; esac
[ "$src" = 1 ] && ok "and settle still fails" || no "and settle still fails" "rc=$src"
t0=$(date +%s)
sout=$(PATH="$TMP/settle-dead:$PATH" timeout 30 bash "$ADIR/driver.sh" settle 20 2>&1)
t1=$(( $(date +%s) - t0 ))
case "$sout" in *"driver stopped answering"*"not a moving screen"*) ok "a driver that answers nothing is named as that, not as a moving screen" ;;
  *) no "a driver that answers nothing is named as that, not as a moving screen" "got: $sout" ;; esac
[ "$t1" -lt 10 ] && ok "and it stops in seconds, not after the 20s limit (${t1}s)" \
  || no "and it stops in seconds, not after the 20s limit" "took ${t1}s"

echo
echo "a third restart in ten minutes names the remoted restart (item 46)"
rn() { ( LDIR="$TMP/rn"; DEV=PHONE; mkdir -p "$LDIR"
  source <(sed -n '/^_restarts_note()/,/^}/p' "$REPO/bin/driver.sh"); _restarts_note 2>&1 ); }
rm -rf "$TMP/rn"
r1=$(rn); r2=$(rn); r3=$(rn)
[ -z "$r1$r2" ] && ok "the first two restarts say nothing extra" || no "the first two restarts say nothing extra" "got: $r1$r2"
case "$r3" in *"restart 3 for PHONE in 10 minutes"*"sudo killall -9 remoted"*) ok "the third names sudo killall -9 remoted" ;;
  *) no "the third names sudo killall -9 remoted" "got: $r3" ;; esac
old=$(( $(date +%s) - 3600 )); printf '%s\n%s\n' "$old" "$old" > "$TMP/rn/restarts-PHONE"
r4=$(rn)
[ -z "$r4" ] && ok "restarts older than ten minutes do not count" || no "restarts older than ten minutes do not count" "got: $r4"

echo
echo "settle falls back to comparing trees, but not past a spinner (item 105)"
# /isScreenStatic always false, as a still phone screen answers; the
# tree the same every read. Settles once the fallback starts (about 2s). With
# an activity indicator (elementType 36) in the tree it must wait the limit.
mkdir -p "$TMP/settle-tree" "$TMP/settle-spin"
for kind in tree spin; do
  et=9; [ "$kind" = spin ] && et=36
  cat > "$TMP/settle-$kind/curl" <<CURL
#!/usr/bin/env bash
for a in "\$@"; do case "\$a" in http*) u=\$a;; esac; done
case "\$u" in
  */status) printf 200 ;;
  */isScreenStatic) printf '%s' '{"isScreenStatic":false}' ;;
  */viewHierarchy) printf '%s' '{"axElement":{"elementType":2,"label":"Settings","children":[{"elementType":$et,"label":"x"}]}}' ;;
  *) printf '{}' ;;
esac
CURL
  chmod +x "$TMP/settle-$kind/curl"
done
t0=$SECONDS; PATH="$TMP/settle-tree:$PATH" timeout 30 bash "$ADIR/driver.sh" settle 8 >/dev/null 2>&1; rc=$?; t=$((SECONDS - t0))
[ "$rc" = 0 ] && [ "$t" -lt 7 ] && ok "a still tree settles although /isScreenStatic says moving (${t}s)" \
  || no "a still tree settles although /isScreenStatic says moving" "rc=$rc after ${t}s"
t0=$SECONDS; PATH="$TMP/settle-spin:$PATH" timeout 30 bash "$ADIR/driver.sh" settle 4 >/dev/null 2>&1; rc=$?; t=$((SECONDS - t0))
[ "$rc" = 1 ] && [ "$t" -ge 4 ] && ok "a tree with a spinner is not taken as settled" \
  || no "a tree with a spinner is not taken as settled" "rc=$rc after ${t}s"

echo
echo "a pipe into grep -q can fail on text that matched; drain_grep cannot (item 106)"
# The race made certain: the writer pauses between its first line, which
# matches, and its second. grep -q has exited by then, so the second write dies
# of SIGPIPE and pipefail fails the pipeline.
if { echo match; sleep 0.3; echo rest; } | grep -q match; then
  no "the race is real: grep -q fails a matching pipeline under pipefail" "it passed — has pipefail been turned off?"
else
  ok "the race is real: grep -q fails a matching pipeline under pipefail"
fi
{ echo match; sleep 0.3; echo rest; } | drain_grep -q match \
  && ok "drain_grep passes the same pipeline" \
  || no "drain_grep passes the same pipeline" "failed"
{ echo other; sleep 0.3; echo rest; } | drain_grep -q match \
  && no "drain_grep still fails when nothing matches" "passed" \
  || ok "drain_grep still fails when nothing matches"

echo
echo "deviceup.sh names the failure the log shows (item 103)"
# _why is extracted and fed the lines each failure actually wrote.
why() { printf '%b' "$1" > "$TMP/why.log"
  ( source <(sed -n '/^_why()/,/^}/p' "$REPO/runners/ios-device/deviceup.sh"); _why "$TMP/why.log" 2>&1 ); }
w=$(why 'IDELaunchReport: Installing built products Finished with error: Connection with the remote side was unexpectedly closed\nERROR: Failed to install the app on the device. (com.apple.dt.CoreDeviceError error 3002 (0xBBA))\n** TEST EXECUTE FAILED **\n')
case "$w" in *"could not be INSTALLED"*"CoreDeviceError error 3002"*"restarting the phone"*) ok "an install failure is named as one, with its error, not as item 46" ;;
  *) no "an install failure is named as one, with its error, not as item 46" "got: $w" ;; esac
case "$w" in *"XCTest session dying"*) no "and item 46's message is not printed for it" "both printed" ;;
  *) ok "and item 46's message is not printed for it" ;; esac
w=$(why "[FlyingFox] server error: SocketError. Bind(49): Can't assign requested address\n** TEST EXECUTE FAILED **\n")
case "$w" in *"was rebuilt with a new address"*) ok "a gone tunnel address is named" ;; *) no "a gone tunnel address is named" "got: $w" ;; esac
w=$(why 'ScreenSizeHelper.swift:99: Fatal error: Not implemented yet\n** TEST EXECUTE FAILED **\n')
case "$w" in *"FACE-UP crash"*) ok "the face-up crash is named at bring-up" ;; *) no "the face-up crash is named at bring-up" "got: $w" ;; esac
w=$(why "Unable to launch dev.mobile.maestro-driver-iosUITests.xctrunner because it has an invalid code signature, inadequate entitlements or its profile has not been explicitly trusted by the user.\n** TEST EXECUTE FAILED **\n")
case "$w" in *"NOT TRUST the developer certificate"*"VPN & Device Management"*) ok "an untrusted developer certificate is named at bring-up (item 165)" ;;
  *) no "an untrusted developer certificate is named at bring-up (item 165)" "got: $w" ;; esac
wn() { printf '%b' "$1" > "$TMP/wn.log"
  ( source <(sed -n '/^_waiting_note()/,/^}/p' "$REPO/runners/ios-device/deviceup.sh"); _waiting_note "$TMP/wn.log" 2>&1 ); }
case "$(wn 'Running tests...\n')" in *"LOOK AT THE PHONE NOW"*) ok "a driver not up yet says to look at the phone while it waits, before any 'Testing started' (item 165)" ;;
  *) no "a driver not up yet says to look at the phone while it waits, before any 'Testing started' (item 165)" "no note" ;; esac
w=$(why 'Failed to initialize for UI testing: Timed out while enabling automation mode.\n** TEST EXECUTE FAILED **\n')
case "$w" in *"waiting for"*"input"*) ok "a phone that would not enter automation mode says to look at it" ;; *) no "a phone that would not enter automation mode says to look at it" "got: $w" ;; esac
w=$(why 'The connection was invalidated.\n** TEST EXECUTE FAILED **\n')
case "$w" in *"XCTest session dying (item 46)"*) ok "anything else is item 46's session death" ;; *) no "anything else is item 46's session death" "got: $w" ;; esac

# The ensure-driver recovery (item 46) must fire only for a registered phone, and
# never reach bin/device.sh for a simulator.
if ( LDIR="$TMP/ensure1"; mkdir -p "$LDIR"; DEVICE_MAP="$LDIR/devices.map"
     echo "PHONEUDID 22187 device" > "$DEVICE_MAP"
     source <(sed -n '/^_is_device()/,/^}/p' "$REPO/bin/driver.sh")
     DEV=PHONEUDID; _is_device &&
     { DEV=SIMUDID; _is_device && exit 1; true; } ); then
  ok "_is_device tells a registered phone from a simulator"
else
  no "_is_device tells a registered phone from a simulator" "gate wrong"
fi
if ( LDIR="$TMP/ensure2"; mkdir -p "$LDIR"; DEVICE_MAP="$LDIR/devices.map"; : > "$DEVICE_MAP"
     _ensure_dev_retry=0; HERE=/nonexistent-would-fail-if-reached; DEV=SIMUDID
     source <(sed -n '/^_is_device()/,/^}/p' "$REPO/bin/driver.sh")
     source <(sed -n '/^_ensure_device()/,/^}/p' "$REPO/bin/driver.sh")
     _ensure_device; [ $? = 1 ] ); then
  ok "ensure-driver no-ops for a simulator, never reaching device.sh"
else
  no "ensure-driver no-ops for a simulator, never reaching device.sh" "did not self-gate"
fi

echo
echo "the tree renderer"
for f in ipad-landscape-keyboard-up iphone-portrait-keyboard-up; do
  t=$(python3 "$REPO/bin/tree.py" tree < "$FIX/$f.json" | wc -l)
  n=$(python3 "$REPO/bin/tree.py" nodes < "$FIX/$f.json" | wc -l)
  [ "$t" -gt 0 ] && [ "$n" -gt "$t" ] \
    && ok "$f renders, and nodes is the longer of the two ($t/$n)" \
    || no "$f renders, and nodes is the longer of the two" "tree $t, nodes $n"
done
# An unlabelled container has a frame and nothing else, so it is exactly what
# `tree` drops and `nodes` keeps.
python3 "$REPO/bin/tree.py" tree < "$FIX/ipad-landscape-system-alert.json" | drain_grep -q 'Allow' \
  && ok "a labelled node survives the tree filter" \
  || no "a labelled node survives the tree filter" "Allow is missing"
python3 "$REPO/bin/tree.py" nodes < "$FIX/ipad-landscape-system-alert.json" | drain_grep -qE '^ *[0-9]+,[0-9-]+ +[0-9]+x[0-9]+ +[a-z]' \
  && ok "every line carries a frame and a type" \
  || no "every line carries a frame and a type" "no line matched the shape"



echo
echo "a driver that was taken, not one that was never there"
# Measured on three simulators: running Maestro against a device
# destroys THAT device's driver when the command finishes, and leaves every
# other one alone. The failure lands one call later, on whatever tries to use
# that device next, where "no driver" reads as if there had never been one.
lib(){ # lib <LDIR> <script...>
  local d=$1; shift
  LDIR="$d" MAC_HOST=x MAC_FQDN=x APP_ID=x DEV= MAESTRO_DRIVE_CONF=/dev/null bash -c '
    . '"$REPO"'/bin/lib.sh 2>/dev/null
    '"$*" 2>&1
}
OWN="$TMP/own"; mkdir -p "$OWN"

got=$(lib "$OWN" '_driver_own AAA 22087; _driver_own BBB 22088; _driver_owned BBB')
case "$got" in
  "22088 "*) ok "a started driver is recorded against its device" ;;
  *) no "a started driver is recorded against its device" "got '$got'" ;;
esac

# Starting the same device again must replace its line, not add a second one —
# `up` records on the already-up path as well as the fresh one.
got=$(lib "$OWN" '_driver_own AAA 22090; grep -c "^AAA " "$DRIVER_OWNED"')
[ "$got" = 1 ] && ok "re-recording a device replaces its line" \
  || no "re-recording a device replaces its line" "got $got lines"
got=$(lib "$OWN" '_driver_owned AAA')
case "$got" in 22090*) ok "and keeps the newer port" ;; *) no "and keeps the newer port" "got '$got'" ;; esac

got=$(lib "$OWN" '_driver_disown AAA; _driver_owned AAA; _driver_owned BBB')
case "$got" in
  22088*) ok "disowning one device leaves the others" ;;
  *) no "disowning one device leaves the others" "got '$got'" ;;
esac
got=$(lib "$OWN" '_driver_disown; _driver_owned BBB')
[ -z "$got" ] && ok "down-all clears the lot" || no "down-all clears the lot" "got '$got'"

# The note itself. Two other drivers still running, so it must say the loss was
# confined to this device — that is the fact that stops the next ten minutes
# being spent suspecting the app or the relay.
note=$(lib "$OWN" '_driver_own CCC 22088
  _driver_gone_note CCC "AAA 22087 1
BBB 22089 2"' | tr '\n' ' ' | tr -s ' ')
case "$note" in
  *"port 22088"*) ok "the note names the port the driver had" ;;
  *) no "the note names the port the driver had" "said: $note" ;;
esac
case "$note" in
  *"destroys that device's driver"*) ok "the note says what takes a driver away" ;;
  *) no "the note says what takes a driver away" "said: $note" ;;
esac
case "$note" in
  *"bin/hier.sh"*"bin/flow.sh"*"bin/shot.sh"*) ok "the note names the scripts that do it" ;;
  *) no "the note names the scripts that do it" "said: $note" ;;
esac
case "$note" in
  *"the other 2 still have theirs"*) ok "the note says the other devices are fine" ;;
  *) no "the note says the other devices are fine" "said: $note" ;;
esac

# A device nobody started must not get the explanation — there is nothing to
# explain, and inventing a cause is worse than the plain message.
note=$(lib "$OWN" '_driver_gone_note NEVERSTARTED "AAA 22087 1"')
[ -z "$note" ] && ok "a device that was never started gets no explanation" \
  || no "a device that was never started gets no explanation" "said: $note"

# The count wording has to survive both edges.
note=$(lib "$OWN" '_driver_own DDD 22087; _driver_gone_note DDD ""' | tr '\n' ' ')
case "$note" in
  *"none has a driver either"*) ok "with nothing else running it says so" ;;
  *) no "with nothing else running it says so" "said: $note" ;;
esac
note=$(lib "$OWN" '_driver_own EEE 22087; _driver_gone_note EEE "AAA 22088 1"' | tr '\n' ' ')
case "$note" in
  *"the remaining one still has its driver"*) ok "one survivor is not called 'the other 1'" ;;
  *) no "one survivor is not called 'the other 1'" "said: $note" ;;
esac



echo
echo "working out how a project is built"
# remote/build.sh runs on the Mac but touches nothing but the filesystem when
# detecting, so the whole of its discovery is testable here against a repo
# built to the same shape as the real one: a pinned SDK, seven entrypoints of
# which one is a template, and schemes that do not all have an entrypoint.
mkrepo(){ # mkrepo <dir> <flavour>...
  local d=$1; shift
  mkdir -p "$d/lib" "$d/.fvm/flutter/bin" "$d/ios/Runner.xcodeproj/xcshareddata/xcschemes"
  printf '#!/bin/sh\necho "Flutter 3.41.9 - test stub"\n' > "$d/.fvm/flutter/bin/flutter"
  chmod +x "$d/.fvm/flutter/bin/flutter"
  echo 3.41.9 > "$d/.fvm/flutter.version"
  : > "$d/ios/Runner.xcodeproj/xcshareddata/xcschemes/Runner.xcscheme"
  : > "$d/ios/Runner.xcodeproj/xcshareddata/xcschemes/Demo AnalyticsExtension.xcscheme"
  : > "$d/lib/main_env.tpl.dart"          # a template, not an entrypoint
  : > "$d/lib/main_orphan.dart"           # an entrypoint with no scheme
  : > "$d/ios/Runner.xcodeproj/xcshareddata/xcschemes/noentry.xcscheme"
  : > "$d/ios/Runner.xcodeproj/project.pbxproj"
  for f in "$@"; do
    : > "$d/lib/main_$f.dart"
    : > "$d/ios/Runner.xcodeproj/xcshareddata/xcschemes/$f.xcscheme"
  done
}
pbx(){ # pbx <dir> <config> <bundle id>
  printf '\t\t\t\tPRODUCT_BUNDLE_IDENTIFIER = %s;\n\t\t\tname = "%s";\n' \
    "$3" "$2" >> "$1/ios/Runner.xcodeproj/project.pbxproj"
}
B="sh $REPO/runners/flutter/build.sh"
RP="$TMP/repo"; mkrepo "$RP" dev uat prod
pbx "$RP" Debug           com.example.app.dev      # the unflavoured default
pbx "$RP" Debug-dev       com.example.app.dev
pbx "$RP" Release-dev     com.example.app.dev
pbx "$RP" Debug-uat       com.example.app.uat
pbx "$RP" Debug-prod      com.example.app.prod

out=$($B --repo "$RP" --detect --app-id com.example.app.dev 2>&1)
case "$out" in
  *".fvm/flutter/bin/flutter"*) ok "the SDK the repo pins is the one it uses" ;;
  *) no "the SDK the repo pins is the one it uses" "got: $out" ;;
esac
case "$out" in
  *"flavour    dev — the only one whose bundle id is"*)
    ok "the flavour comes from which configuration builds that bundle id" ;;
  *) no "the flavour comes from which configuration builds that bundle id" "got: $out" ;;
esac
case "$out" in
  *"target     lib/main_dev.dart"*) ok "the entrypoint follows from the flavour" ;;
  *) no "the entrypoint follows from the flavour" "got: $out" ;;
esac

# A flavour needs BOTH halves. This is what discards a template entrypoint, an
# extension's scheme, and either half on its own — without knowing about any of
# them by name.
out=$($B --repo "$RP" --detect 2>&1)
for absent in main_env.tpl Runner "Demo Analytics" noentry orphan; do
  case "$out" in
    *"$absent"*) no "'$absent' is not offered as a flavour" "it was listed" ;;
    *) ok "'$absent' is not offered as a flavour" ;;
  esac
done
n=$(printf '%s\n' "$out" | grep -cE '^ +(dev|uat|prod)  \(-t ')
[ "$n" = 3 ] && ok "the three real flavours are all offered" \
  || no "the three real flavours are all offered" "listed $n"

# Refusing is the point. Building the wrong flavour installs a different bundle
# id and leaves the app under test exactly as it was, which nothing reports.
$B --repo "$RP" --app-id com.example.app.dev --flavor "" >/dev/null 2>&1
out=$($B --repo "$RP" 2>&1); rc=$?
[ "$rc" != 0 ] && case "$out" in
  *"NOT DECIDED"*) ok "with no bundle id to go on it refuses rather than picking" ;;
  *) no "with no bundle id to go on it refuses rather than picking" "got: $out" ;;
esac || no "with no bundle id to go on it refuses rather than picking" "rc=$rc"

# Two flavours can legitimately build the same id; then there is no evidence.
RP2="$TMP/repo2"; mkrepo "$RP2" dev alt
pbx "$RP2" Debug-dev com.example.app.dev
pbx "$RP2" Debug-alt com.example.app.dev
out=$($B --repo "$RP2" --app-id com.example.app.dev 2>&1); rc=$?
[ "$rc" != 0 ] && case "$out" in
  *"2 of them build com.example.app.dev"*) ok "two flavours building one id is reported, not resolved" ;;
  *) no "two flavours building one id is reported, not resolved" "got: $out" ;;
esac || no "two flavours building one id is reported, not resolved" "rc=$rc"

# describe --env: the same answers as values (item 172). An undecided flavour
# has no value, so it refuses rather than printing an empty FLAVOR=.
out=$($B --repo "$RP2" --detect --env --app-id com.example.app.dev 2>/dev/null); rc=$?
[ "$rc" != 0 ] && [ -z "$out" ] && ok "describe --env refuses an undecided flavour and prints nothing" \
  || no "describe --env refuses an undecided flavour and prints nothing" "rc=$rc: $out"

# --detect must never stop at the refusal: reporting is the whole job.
$B --repo "$RP2" --detect --app-id com.example.app.dev >/dev/null 2>&1 \
  && ok "--detect reports and exits 0 even when the flavour is undecided" \
  || no "--detect reports and exits 0 even when the flavour is undecided" "it exited non-zero"

out=$($B --repo "$RP" --detect --flavor nosuch 2>&1)
case "$out" in
  *"no scheme and entrypoint pair of that name"*) ok "a flavour that does not exist is called out, not obeyed silently" ;;
  *) no "a flavour that does not exist is called out, not obeyed silently" "got: $out" ;;
esac

# An unflavoured project must not be told to choose a flavour it has not got.
RP3="$TMP/repo3"; mkdir -p "$RP3/lib" "$RP3/.fvm/flutter/bin"
printf '#!/bin/sh\necho stub\n' > "$RP3/.fvm/flutter/bin/flutter"; chmod +x "$RP3/.fvm/flutter/bin/flutter"
: > "$RP3/lib/main.dart"
out=$($B --repo "$RP3" --detect 2>&1)
case "$out" in
  *"flavour    none"*) ok "a project with lib/main.dart and no schemes needs no flavour" ;;
  *) no "a project with lib/main.dart and no schemes needs no flavour" "got: $out" ;;
esac

out=$(sh "$REPO/runners/flutter/framework.sh" describe "$RP" com.example.app.dev --env 2>/dev/null); rc=$?
exp="FLUTTER=$RP/.fvm/flutter/bin/flutter
FLAVOR=dev
TARGET=lib/main_dev.dart
GEM_HOME="
[ "$rc" = 0 ] && [ "$out" = "$exp" ] && ok "describe --env prints FLUTTER, FLAVOR, TARGET and GEM_HOME and nothing else (item 172)" \
  || no "describe --env prints FLUTTER, FLAVOR, TARGET and GEM_HOME and nothing else (item 172)" "rc=$rc: $out"
out=$(sh "$REPO/runners/flutter/framework.sh" describe "$RP3" --env 2>/dev/null)
[ "$out" = "FLUTTER=$RP3/.fvm/flutter/bin/flutter
FLAVOR=
TARGET=lib/main.dart
GEM_HOME=" ] && ok "an unflavoured project gets an empty FLAVOR and flutter's default TARGET" \
  || no "an unflavoured project gets an empty FLAVOR and flutter's default TARGET" "got: $out"

# No SDK at all is the one failure that has to name the fix, because a repo
# that pins with fvm needs `fvm install` before anything here can work.
RP4="$TMP/repo4"; mkdir -p "$RP4/lib" "$TMP/minbin"
# A PATH with a shell on it and nothing else: this machine has a flutter on its
# own PATH, and the point is a Mac that has none.
ln -sf "$(command -v sh)" "$TMP/minbin/sh"
out=$(PATH="$TMP/minbin" HOME="$TMP/nohome" "$TMP/minbin/sh" "$REPO/runners/flutter/build.sh" \
        --repo "$RP4" --detect 2>&1); rc=$?
[ "$rc" != 0 ] && case "$out" in
  *"fvm install"*) ok "no SDK anywhere says what to do about it" ;;
  *) no "no SDK anywhere says what to do about it" "got: $out" ;;
esac || no "no SDK anywhere says what to do about it" "rc=$rc"

# GEM_HOME is only right when `pod` is genuinely missing — setting it when it
# is not needed breaks a working CocoaPods just as effectively.
mkdir -p "$TMP/gemhome/.gem/bin"
printf '#!/bin/sh\n' > "$TMP/gemhome/.gem/bin/pod"; chmod +x "$TMP/gemhome/.gem/bin/pod"
out=$(HOME="$TMP/gemhome" $B --repo "$RP" --detect --app-id com.example.app.dev 2>&1)
case "$out" in
  *"using GEM_HOME=$TMP/gemhome/.gem"*) ok "a pod outside PATH is found and GEM_HOME reported" ;;
  *) no "a pod outside PATH is found and GEM_HOME reported" "got: $(printf '%s' "$out" | grep cocoapods)" ;;
esac
out=$(PATH="$TMP/gemhome/.gem/bin:$PATH" $B --repo "$RP" --detect --app-id com.example.app.dev 2>&1)
case "$out" in
  *"GEM_HOME"*) no "a pod already on PATH is left alone" "GEM_HOME set anyway" ;;
  *) ok "a pod already on PATH is left alone" ;;
esac
out=$(PATH="$TMP/minbin:$TMP/gemhome/.gem/bin:/usr/bin:/bin" HOME="$TMP/gemhome" $B --repo "$RP" --detect --env --app-id com.example.app.dev 2>/dev/null)
grep -qx 'GEM_HOME=' <<< "$out" && ok "describe --env leaves GEM_HOME empty when pod is on PATH" \
  || no "describe --env leaves GEM_HOME empty when pod is on PATH" "got: $out"
out=$(HOME="$TMP/gemhome" $B --repo "$RP" --detect --env --app-id com.example.app.dev 2>/dev/null)
grep -qx "GEM_HOME=$TMP/gemhome/.gem" <<< "$out" && ok "and names it when pod is only under a gem dir" \
  || no "and names it when pod is only under a gem dir" "got: $out"

# A build that installs nothing must not exit 0 (item 40). Stub xcrun so the
# install and the residency check can each be made to fail, and drop a fake built
# .app in place so the build step reaches the install loop.
mkdir -p "$RP/build/ios/iphonesimulator/Runner.app" "$TMP/xcstub"
cat > "$TMP/xcstub/xcrun" <<'XC'
#!/bin/sh
case "$2" in
  install)           exit "${XC_INSTALL_RC:-0}" ;;
  get_app_container) [ "${XC_CONTAINER_RC:-0}" = 0 ] && echo /fake/container
                     exit "${XC_CONTAINER_RC:-0}" ;;
  *) exit 0 ;;
esac
XC
chmod +x "$TMP/xcstub/xcrun"
bld(){ PATH="$TMP/xcstub:$PATH" $B --repo "$RP" --app-id com.example.app.dev \
         --flavor dev --install SIMUDID 2>&1; }

out=$(XC_INSTALL_RC=1 bld); rc=$?
{ [ "$rc" != 0 ] && grep -q 'install failed: SIMUDID' <<< "$out"; } \
  && ok "a failed install makes the build exit non-zero" \
  || no "a failed install makes the build exit non-zero" "rc=$rc: $(printf '%s' "$out" | tr '\n' '|')"

out=$(XC_INSTALL_RC=0 XC_CONTAINER_RC=1 bld); rc=$?
{ [ "$rc" != 0 ] && grep -q 'not on SIMUDID afterwards' <<< "$out"; } \
  && ok "install returning 0 but the app not resident is caught, not passed" \
  || no "install returning 0 but the app not resident is caught, not passed" "rc=$rc: $(printf '%s' "$out" | tr '\n' '|')"

out=$(XC_INSTALL_RC=0 XC_CONTAINER_RC=0 bld); rc=$?
{ [ "$rc" = 0 ] && grep -q 'installed  SIMUDID' <<< "$out"; } \
  && ok "a real install reports installed and exits 0" \
  || no "a real install reports installed and exits 0" "rc=$rc: $(printf '%s' "$out" | tr '\n' '|')"


echo
echo "vmservice: the flutter run log fallback, and the two failures kept apart (item 39)"
mkdir -p "$TMP/vmstub"
# xcrun stub: the simulator system log yields no URI — the app scrolled out of
# the 5-minute window — which is exactly what forces the flutter-run-log fallback.
# `simctl list devices` names SIMUDID, so it reads as a simulator; any other udid
# reads as a phone (item 176).
printf '#!/bin/sh\ncase "$*" in *"simctl list"*) echo "    iPhone 16 Pro (SIMUDID) (Booted)" ;; esac\nexit 0\n' > "$TMP/vmstub/xcrun"; chmod +x "$TMP/vmstub/xcrun"
# curl stub: /getVM answers with one live isolate. No cache file, so the
# getVersion/getIsolate validation path is not reached.
cat > "$TMP/vmstub/curl" <<'CURLV'
#!/bin/sh
for a in "$@"; do case "$a" in http*) u=$a;; esac; done
case "$u" in
  *getVM*) echo '{"result":{"isolates":[{"id":"isolates/123"}]}}' ;;
  *)       echo '{}' ;;
esac
CURLV
chmod +x "$TMP/vmstub/curl"
VMS="bash $REPO/runners/flutter/vmservice.sh"

printf 'A Dart VM Service on iPhone 16 Pro is available at: http://127.0.0.1:55407/R-KhdenhVwM=/\n' > "$TMP/frun-test.log"
out=$(PATH="$TMP/vmstub:$PATH" FLUTTER_RUN_LOG="$TMP/frun-test.log" FRUN_LOG="$TMP/none.log" \
      $VMS SIMUDID "$TMP/vmcache" 2>&1)
case "$out" in
  *"55407/R-KhdenhVwM= isolates/123"*) ok "vmservice reads the URI from the flutter run log after the system log has scrolled past it" ;;
  *) no "vmservice reads the URI from the flutter run log after the system log has scrolled past it" "got: $out" ;;
esac

# No log anywhere: the failure must not claim the app is not in debug, which is a
# different thing from no service being found at all.
out=$(PATH="$TMP/vmstub:$PATH" FLUTTER_RUN_LOG="$TMP/none.log" FRUN_LOG="$TMP/none2.log" \
      $VMS SIMUDID "$TMP/vmcache2" 2>&1); rc=$?
{ [ "$rc" != 0 ] && grep -q "NOT the same as 'the app is not in debug'" <<< "$out"; } \
  && ok "vmservice tells 'no service found' apart from 'not in debug'" \
  || no "vmservice tells 'no service found' apart from 'not in debug'" "rc=$rc: $out"

# The hot-reload skill's log is per device from 2.0 (item 173): FRUN_LOG unset,
# vmservice.sh finds $RDIR/frun-<udid>.log for the device it was asked about,
# and does not read another device's.
mkdir -p "$TMP/vmrdir"
printf 'A Dart VM Service on iPhone 16 Pro is available at: http://127.0.0.1:55408/Per-Device=/\n' > "$TMP/vmrdir/frun-SIMUDID.log"
out=$(PATH="$TMP/vmstub:$PATH" FLUTTER_RUN_LOG="$TMP/none.log" RDIR="$TMP/vmrdir" \
      $VMS SIMUDID "$TMP/vmcache3" 2>&1)
case "$out" in
  *"55408/Per-Device= isolates/123"*) ok "vmservice reads the hot-reload skill's per-device log, \$RDIR/frun-<udid>.log (item 173)" ;;
  *) no "vmservice reads the hot-reload skill's per-device log, \$RDIR/frun-<udid>.log (item 173)" "got: $out" ;;
esac
out=$(PATH="$TMP/vmstub:$PATH" FLUTTER_RUN_LOG="$TMP/none.log" RDIR="$TMP/vmrdir" \
      $VMS OTHERUDID "$TMP/vmcache4" 2>&1); rc=$?
[ "$rc" != 0 ] && ok "and another device's log is not read for this one" \
  || no "and another device's log is not read for this one" "rc=$rc: $out"


# A phone (item 176): no simulator log, and the run log's own failure is named.
printf 'Flutter could not access the local network.\nSocketException: Send failed (OS Error: No route to host, errno = 65), address = 0.0.0.0, port = 5353\nThe Dart VM Service was not discovered after 60 seconds.\n' > "$TMP/vmrdir/frun-PHONEUDID.log"
out=$(PATH="$TMP/vmstub:$PATH" FLUTTER_RUN_LOG="$TMP/none.log" RDIR="$TMP/vmrdir" \
      $VMS PHONEUDID "$TMP/vmcache5" 2>&1); rc=$?
case "$rc:$out" in
  [1-9]*"a phone has no simulator log"*"MDNS BLOCKED"*"NO VM SERVICE"*) ok "on a phone vmservice says there is no simulator log, and names the run log's failure (item 176)" ;;
  *) no "on a phone vmservice says there is no simulator log, and names the run log's failure (item 176)" "rc=$rc: $out" ;;
esac

echo
echo "flutter on a phone: Rosetta, the LLDB stall, mDNS, and the logs fallback (item 176)"
FW="$REPO/runners/flutter/framework.sh"
rd() { printf '%b' "$1" > "$TMP/rd.log"; sh "$FW" run-diagnose "$TMP/rd.log" 2>&1; echo "rc=$?"; }
case "$(rd 'Installing and launching...\nFlutter failed to run "/x/bin/cache/artifacts/libusbmuxd/iproxy". The binary was built with the incorrect architecture to run on this machine.\n')" in
  *"ROSETTA"*"softwareupdate --install-rosetta"*"rc=0"*) ok "run-diagnose names the missing Rosetta from the iproxy error" ;;
  *) no "run-diagnose names the missing Rosetta from the iproxy error" "$(rd x)" ;; esac
case "$(rd 'Installing and launching...\nLLDB is taking longer than expected to start debugging the app.\n')" in
  *"LLDB STALL"*"rc=0"*) ok "run-diagnose names the LLDB stall" ;; *) no "run-diagnose names the LLDB stall" "missed" ;; esac
case "$(rd 'LLDB is taking longer than expected to start debugging the app.\nA Dart VM Service on iPhone is available at: http://127.0.0.1:5/a=/\n')" in
  *"LLDB STALL"*) no "a run that reached its VM Service is not called stalled" "named" ;;
  *"rc=1"*) ok "a run that reached its VM Service is not called stalled" ;; *) no "a run that reached its VM Service is not called stalled" "rc" ;; esac
case "$(rd 'Flutter could not access the local network.\nSocketException: Send failed (OS Error: No route to host, errno = 65), address = 0.0.0.0, port = 5353\nThe Dart VM Service was not discovered after 60 seconds.\n')" in
  *"MDNS BLOCKED"*"vm-url"*"--debug-url"*"NO VM SERVICE"*"rc=0"*) ok "run-diagnose names the port 5353 errno 65 failure, the vm-url way round it, and the undiscovered VM Service" ;;
  *) no "run-diagnose names the port 5353 errno 65 failure and the undiscovered VM Service" "missed" ;; esac
case "$(rd 'Launching lib/main.dart\nSyncing files\n')" in
  *"no known phone failure"*"rc=1"*) ok "a log with none of them says so and exits 1" ;; *) no "a log with none of them says so and exits 1" "wrong" ;; esac

# device-check: a fake SDK and stub uname/lipo/arch, so no Mac is needed.
FR="$TMP/fsdk"; mkdir -p "$FR/bin/cache/artifacts/libusbmuxd" "$TMP/dcstub"
printf '#!/bin/sh\necho "flutter $*"\n' > "$FR/bin/flutter"; : > "$FR/bin/cache/artifacts/libusbmuxd/iproxy"; chmod +x "$FR/bin/flutter"
printf '#!/bin/sh\necho "${DC_M:-arm64}"\n' > "$TMP/dcstub/uname"
printf '#!/bin/sh\necho "${DC_ARCHS:-x86_64}"\n' > "$TMP/dcstub/lipo"
printf '#!/bin/sh\n[ "${DC_ROSETTA:-0}" = 1 ]\n' > "$TMP/dcstub/arch"
chmod +x "$TMP/dcstub/"*
dc() { env PATH="$TMP/dcstub:$PATH" "$@" sh "$FW" device-check "$FR/bin/flutter" 2>&1; echo "rc=$?"; }
case "$(dc DC_ROSETTA=0)" in *"ROSETTA IS NOT INSTALLED"*"sudo softwareupdate"*"rc=1"*) ok "device-check refuses on an arm64 Mac without Rosetta, before the build" ;;
  *) no "device-check refuses on an arm64 Mac without Rosetta, before the build" "$(dc DC_ROSETTA=0)" ;; esac
case "$(dc DC_ROSETTA=1)" in *"rosetta: installed"*"rc=0"*) ok "and passes once Rosetta is in" ;; *) no "and passes once Rosetta is in" "wrong" ;; esac
case "$(dc DC_ARCHS='x86_64 arm64')" in *"not needed"*"rc=0"*) ok "an iproxy with an arm64 slice needs no Rosetta" ;; *) no "an iproxy with an arm64 slice needs no Rosetta" "wrong" ;; esac
case "$(dc DC_M=x86_64)" in *"not needed on x86_64"*"rc=0"*) ok "an Intel Mac needs no Rosetta" ;; *) no "an Intel Mac needs no Rosetta" "wrong" ;; esac
mkdir -p "$FR/bin/cache/artifacts/libimobiledevice"
printf '#!/bin/sh\necho "[connected:$2]"\necho "Nov 12 16:37:39 kernel(Sandbox)[0] <Error>: Sandbox: Runner(625) deny(1)"\necho "Nov 12 16:37:43 Runner(Flutter)[628] <Notice>: flutter: The Dart VM service is listening on http://127.0.0.1:49482/eK=/"\necho "Nov 12 16:37:44 Runner(Flutter)[628] <Notice>: flutter: hello from the app"\n' > "$FR/bin/cache/artifacts/libimobiledevice/idevicesyslog"
chmod +x "$FR/bin/cache/artifacts/libimobiledevice/idevicesyslog"
out=$(env PATH="$TMP/dcstub:$PATH" DC_ROSETTA=1 sh "$FW" logs PHONEUDID "$FR/bin/flutter" 2>&1)
case "$out" in *"flutter: hello from the app"*) case "$out" in *Sandbox*) no "logs streams the app's flutter: lines from the SDK's idevicesyslog, and nothing else" "kept a system line" ;;
  *) ok "logs streams the app's flutter: lines from the SDK's idevicesyslog, and nothing else" ;; esac ;;
  *) no "logs streams the app's flutter: lines from the SDK's idevicesyslog, and nothing else" "got: $out" ;; esac
out=$(env PATH="$TMP/dcstub:$PATH" DC_ROSETTA=1 TMPDIR="$TMP" sh "$FW" vm-url PHONEUDID "$FR/bin/flutter" 5 2>&1); rc=$?
[ "$rc:$out" = "0:http://127.0.0.1:49482/eK=/" ] && ok "vm-url prints the URI the phone logged, for flutter attach --debug-url" || no "vm-url prints the URI the phone logged, for flutter attach --debug-url" "rc=$rc: $out"
printf '#!/bin/sh\necho "[connected:$2]"\n' > "$FR/bin/cache/artifacts/libimobiledevice/idevicesyslog"
out=$(env PATH="$TMP/dcstub:$PATH" DC_ROSETTA=1 TMPDIR="$TMP" sh "$FW" vm-url PHONEUDID "$FR/bin/flutter" 2 2>&1); rc=$?
case "$rc:$out" in 1:*"is a debug build running"*) ok "and says no debug build logged one when none did" ;; *) no "and says no debug build logged one when none did" "rc=$rc: $out" ;; esac
printf '#!/bin/sh\necho "[connected:$2]"\necho "Nov 12 17:15:22 Runner(Flutter)[691] <Notice>: [ERROR:flutter/runtime/ptrace_check.cc(75)] Could not call ptrace(PT_TRACE_ME): Operation not permitted"\necho "Nov 12 17:15:22 Runner(Flutter)[691] <Notice>: Cannot create a FlutterEngine instance in debug mode without Flutter tooling or Xcode."\nsleep 30\n' > "$FR/bin/cache/artifacts/libimobiledevice/idevicesyslog"
out=$(env PATH="$TMP/dcstub:$PATH" DC_ROSETTA=1 TMPDIR="$TMP" sh "$FW" vm-url PHONEUDID "$FR/bin/flutter" 10 2>&1); rc=$?
case "$rc:$out" in 3:*"refused to start without a debugger"*"iOS 26"*) ok "vm-url names iOS 26's refusal to run a debug build without a debugger, exit 3" ;; *) no "vm-url names iOS 26's refusal to run a debug build without a debugger, exit 3" "rc=$rc: $out" ;; esac
out=$(env PATH="$TMP/dcstub:$PATH" DC_ROSETTA=0 sh "$FW" logs PHONEUDID "$FR/bin/flutter" 2>&1); rc=$?
case "$rc:$out" in 1:*"ROSETTA IS NOT INSTALLED"*) ok "and refuses without it, naming Rosetta" ;; *) no "and refuses without it, naming Rosetta" "rc=$rc: $out" ;; esac

echo
echo "device build: exact app path, installed-bundle check, and the profile gate (item 45)"
# The device path (profile build via the Aqua session + devicectl install) is
# Mac-only, but stubbing osascript to run its payload directly exercises the
# branch offline. Reuses the mkrepo/pbx harness. A stale wrong-flavour build dir
# is present precisely because the first live run's glob picked one over the
# fresh output.
DVREPO="$TMP/devrepo"; mkrepo "$DVREPO" uat
pbx "$DVREPO" Debug-uat com.example.app.uat
mkdir -p "$DVREPO/build/ios/iphoneos/Runner.app"          # the fresh, correct output
mkdir -p "$DVREPO/build/ios/Debug-dev-iphoneos/Runner.app" # a stale wrong-flavour build
DVSTUB="$TMP/dvstub"; mkdir -p "$DVSTUB"
# osascript: run the do-script payload directly, no GUI, so the build script runs.
cat > "$DVSTUB/osascript" <<'OSA'
#!/bin/sh
for a in "$@"; do last=$a; done
eval "$(printf '%s' "$last" | sed -n 's/.*do script "\(.*\)"$/\1/p')"
OSA
# security cms: decode a profile to a plist covering PROFILE_APPID.
cat > "$DVSTUB/security" <<'SEC'
#!/bin/sh
[ "$1" = cms ] && printf '<key>application-identifier</key>\n<string>TEAMID.%s</string>\n' "${PROFILE_APPID:-com.example.app.uat}"
exit 0
SEC
# xcrun: flutter build produced the app; devicectl install echoes the path it got
# and the bundle id it installed (INSTALL_BUNDLE).
cat > "$DVSTUB/xcrun" <<'XR'
#!/bin/sh
case "$*" in
  *"devicectl device install app"*)
    for a in "$@"; do app=$a; done
    printf 'installing %s\nApp installed:\n bundleID: %s\n' "$app" "${INSTALL_BUNDLE:-com.example.app.uat}" ;;
  *) exit 0 ;;
esac
XR
chmod +x "$DVSTUB/osascript" "$DVSTUB/security" "$DVSTUB/xcrun"
DPROF="$TMP/dvhome/Library/Developer/Xcode/UserData/Provisioning Profiles"
mkdir -p "$DPROF"; : > "$DPROF/x.mobileprovision"
DVB(){ PATH="$DVSTUB:$PATH" HOME="$TMP/dvhome" sh "$REPO/runners/flutter/build.sh" \
         --repo "$DVREPO" --app-id com.example.app.uat --flavor uat --device DEVUDID "$@" 2>&1; }

out=$(INSTALL_BUNDLE=com.example.app.uat DVB)
case "$out" in
  *"iphoneos/Runner.app"*"installed  DEVUDID (com.example.app.uat)"*)
    case "$out" in
      *Debug-dev-iphoneos*) no "the device build installs the exact flutter output, not a stale build dir" "picked the stale dir" ;;
      *) ok "the device build installs the exact flutter output, not a stale build dir" ;;
    esac ;;
  *) no "the device build installs the exact flutter output, not a stale build dir" "got: $out" ;;
esac

out=$(INSTALL_BUNDLE=com.example.app.dev DVB); rc=$?
{ [ "$rc" != 0 ] && grep -q "not com.example.app.uat" <<< "$out"; } \
  && ok "a build that installs the wrong bundle id is caught, not passed (item 45)" \
  || no "a build that installs the wrong bundle id is caught, not passed (item 45)" "rc=$rc: $out"

out=$(PATH="$DVSTUB:$PATH" HOME="$TMP/noprof" sh "$REPO/runners/flutter/build.sh" \
        --repo "$DVREPO" --app-id com.example.app.uat --flavor uat --device DEVUDID 2>&1); rc=$?
{ [ "$rc" != 0 ] && grep -q "no local provisioning profile" <<< "$out"; } \
  && ok "the device build refuses when no profile covers the app (never touches the account)" \
  || no "the device build refuses when no profile covers the app (never touches the account)" "rc=$rc: $out"

# --debug on a phone (fhrm item 21): debug build in the GUI session, artefact
# printed as before; profile stays the default.
printf '#!/bin/sh\necho "FLUTTER-ARGS $*"\n' > "$DVREPO/.fvm/flutter/bin/flutter"
out=$(DVB --debug --build-only)
case "$out" in *"FLUTTER-ARGS build ios --debug"*"(debug mode)"*|*"(debug mode)"*"FLUTTER-ARGS build ios --debug"*)
  case "$out" in *"artifact"*"iphoneos/Runner.app"*) ok "--device --debug builds debug in the GUI session and prints the artefact" ;;
    *) no "--device --debug builds debug in the GUI session and prints the artefact" "no artifact: $out" ;; esac ;;
  *) no "--device --debug builds debug in the GUI session and prints the artefact" "got: $out" ;; esac
out=$(DVB --build-only)
case "$out" in *"FLUTTER-ARGS build ios --profile"*) ok "and without --debug a phone still builds profile" ;; *) no "and without --debug a phone still builds profile" "got: $out" ;; esac
FWB(){ PATH="$DVSTUB:$PATH" HOME="$TMP/dvhome" sh "$REPO/runners/flutter/framework.sh" build "$DVREPO" --platform ios-device --device DEVUDID --app-id com.example.app.uat --variant uat "$@" 2>&1; }
case "$(FWB --mode debug)" in *"build ios --debug"*) ok "framework.sh build --mode debug on ios-device asks for --debug" ;; *) no "framework.sh build --mode debug on ios-device asks for --debug" "$(FWB --mode debug | tail -3)" ;; esac
case "$(FWB)" in *"build ios --profile"*) ok "and with no --mode a phone keeps profile, as every earlier caller had" ;; *) no "and with no --mode a phone keeps profile, as every earlier caller had" "wrong" ;; esac

echo
echo "build and install are separable (item 87)"
# The framework's job ends at an artefact; installing it is the platform's. The
# split is what lets a Flutter build reach an Android emulator, and the proof
# that it is a real split is that --build-only produces the path and runs no
# install command at all.
SMSTUB="$TMP/smstub"; mkdir -p "$SMSTUB"
cat > "$SMSTUB/xcrun" <<XR
#!/bin/sh
echo "XCRUN \$*" >> "$TMP/xcrun.calls"
exit 0
XR
chmod +x "$SMSTUB/xcrun"
SMREPO="$TMP/smrepo"; mkrepo "$SMREPO" uat
pbx "$SMREPO" Debug-uat com.example.app.uat
mkdir -p "$SMREPO/build/ios/iphonesimulator/Runner.app"

: > "$TMP/xcrun.calls"
out=$(PATH="$SMSTUB:$PATH" sh "$REPO/runners/flutter/build.sh" --repo "$SMREPO" \
        --app-id com.example.app.uat --flavor uat --build-only --install SIMUDID 2>&1); rc=$?
case "$out" in
  *"artifact   "*"iphonesimulator/Runner.app"*) ok "--build-only names the artefact it produced" ;;
  *) no "--build-only names the artefact it produced" "rc=$rc: $out" ;;
esac
grep -q 'simctl install' "$TMP/xcrun.calls" 2>/dev/null \
  && no "--build-only installs nothing, even when a device was named" "it ran simctl install" \
  || ok "--build-only installs nothing, even when a device was named"

# Without it, the old behaviour is untouched: build, then install, then confirm.
: > "$TMP/xcrun.calls"
out=$(PATH="$SMSTUB:$PATH" sh "$REPO/runners/flutter/build.sh" --repo "$SMREPO" \
        --app-id com.example.app.uat --flavor uat --install SIMUDID 2>&1); rc=$?
case "$out" in
  *"artifact   "*"installed  SIMUDID"*) ok "a full run still installs, and names the artefact as well" ;;
  *) no "a full run still installs, and names the artefact as well" "rc=$rc: $out" ;;
esac
grep -q 'simctl install SIMUDID' "$TMP/xcrun.calls" 2>/dev/null \
  && ok "the install went to the device that was named" \
  || no "the install went to the device that was named" "calls: $(cat "$TMP/xcrun.calls" 2>/dev/null)"

# The physical-device path is the one where the two were genuinely welded
# together, inside the script handed to the GUI session. --build-only must stop
# the devicectl half without stopping the codesigning build.
out=$(INSTALL_BUNDLE=com.example.app.uat DVB --build-only); rc=$?
case "$out" in
  *"artifact   "*"iphoneos/Runner.app"*)
    case "$out" in
      *"installed  DEVUDID"*) no "--build-only skips devicectl on the device path" "it installed anyway" ;;
      *) ok "--build-only skips devicectl on the device path" ;;
    esac ;;
  *) no "--build-only skips devicectl on the device path" "rc=$rc: $out" ;;
esac


echo
echo "the runner modules the split calls out to (item 87)"
# bin/build.sh needs SSH and cannot be tested here, but everything it now
# delegates to is pure logic and can be. These are the verbs it depends on.
RS="$REPO/runners"

# platform.sh claim replaces the UUID-shape test that used to sit inside
# bin/build.sh. A physical iPhone reaching the simulator path builds for the
# wrong target and installs nothing, silently, which is what it is there to stop.
sh "$RS/ios/platform.sh" claim A0000001-0000-4000-8000-000000000001 \
  && ok "ios claims a simulator UDID" || no "ios claims a simulator UDID" "it refused"
sh "$RS/ios/platform.sh" claim 00008020-0011223344556677 2>/dev/null \
  && no "ios refuses a physical device's udid" "it claimed the phone" \
  || ok "ios refuses a physical device's udid"
# 4.1: boot returns the id it booted, last line. A simulator keeps one UDID
# whether it is up or not, so it echoes its argument — the verb returns it for
# the platforms where it changes, which is Android: an AVD name becomes
# emulator-NNNN once the emulator takes a port.
grep -q 'echo "\$_id"' "$RS/ios/platform.sh" \
  && ok "ios boot ends by printing the id it booted" \
  || no "ios boot ends by printing the id it booted" "it does not"

sh "$RS/android/platform.sh" claim emulator-5554 \
  && ok "android claims an emulator serial" || no "android claims an emulator serial" "it refused"
sh "$RS/android/platform.sh" claim A0000001-0000-4000-8000-000000000001 2>/dev/null \
  && no "android refuses a simulator UDID" "it claimed it" \
  || ok "android refuses a simulator UDID"

# Item 87, 4.4. A maestro run brings its own driver and removes it, so there is
# none to start: driver-up refuses, and the live map is the runs in flight.
out=$(sh "$RS/android/platform.sh" driver-up emulator-5554 7101 2>&1); rc=$?
{ [ "$rc" = 2 ] && grep -q 'no standing driver' <<< "$out"; } \
  && ok "android driver-up exits 2 saying there is no standing driver" \
  || no "android driver-up exits 2 saying there is no standing driver" "rc=$rc: $out"

# driver-scan, offline. The pids do not exist, so the module reads open files
# through lsof, which is stubbed. Two runs started in the same second share one
# maestro.log (measured): each must still get its own device and port, which
# only the command line can decide. A run with --device whose log has no
# "Selected device" line yet gets "?" for the port, not a guess.
AS="$TMP/a44"; mkdir -p "$AS/stub" "$AS/home/.maestro/tests/2026-10-05_150000"
ALOG="$AS/home/.maestro/tests/2026-10-05_150000/maestro.log"
printf '%s\n' \
  '15:00:05.1 [ INFO] maestro.cli.command.TestCommand.runShardSuite: [shard 1] Selected device emulator-5556 using port 7101 with execution plan x' \
  '15:00:05.2 [ INFO] maestro.cli.command.TestCommand.runShardSuite: [shard 1] Selected device emulator-5554 using port 37567 with execution plan x' \
  > "$ALOG"
: > "$AS/empty.log"
cat > "$AS/stub/pgrep" <<'EOF'
#!/bin/sh
printf '%s\n' 999999901 999999902 999999903
EOF
cat > "$AS/stub/ps" <<'EOF'
#!/bin/sh
case "$*" in
  *999999901*) echo "java -classpath x maestro.cli.AppKt --device emulator-5554 test hold.yaml" ;;
  *999999902*) echo "java -classpath x maestro.cli.AppKt --device emulator-5556 --driver-host-port 7101 test hold.yaml" ;;
  *999999903*) echo "java -classpath x maestro.cli.AppKt --udid=emulator-5558 test hold.yaml" ;;
esac
EOF
cat > "$AS/stub/lsof" <<EOF
#!/bin/sh
case "\$*" in
  *999999903*) echo n$AS/empty.log ;;
  *) echo n$ALOG ;;
esac
EOF
chmod +x "$AS/stub/"*
got=$(PATH="$AS/stub:$PATH" sh "$RS/android/platform.sh" driver-scan 2>&1)
want=$(printf '%s\n' 'emulator-5554 37567 999999901' 'emulator-5556 7101 999999902' 'emulator-5558 ? 999999903')
[ "$got" = "$want" ] \
  && ok "android driver-scan gives each run its own device and port from a shared log" \
  || no "android driver-scan gives each run its own device and port from a shared log" "got: $got"

# driver-down: stops the runs on that device and no other, puts the device back
# as a finished run leaves it, and drops that device's session records — a
# record left behind made the next run skip starting a driver and fail in 2s.
cat > "$AS/stub/adb" <<EOF
#!/bin/sh
echo "\$*" >> "$AS/adb.log"
EOF
chmod +x "$AS/stub/adb"
rm -f "$AS/stub/pgrep" "$AS/stub/ps" "$AS/stub/lsof" "$AS/adb.log"
printf '%s\n' 'ANDROID_emulator-5554_aaaa=1' 'ANDROID_emulator-5556_bbbb=2' 'IOS_X_cccc=3' \
  > "$AS/home/.maestro/sessions"
sh -c 'sleep 30; :' maestro.cli.AppKt --device emulator-5554 & d1=$!
sh -c 'sleep 30; :' maestro.cli.AppKt --device emulator-5556 & d2=$!
sleep 0.3
HOME="$AS/home" PATH="$AS/stub:$PATH" sh "$RS/android/platform.sh" driver-down emulator-5554; rc=$?
sleep 0.2
{ [ "$rc" = 0 ] && ! kill -0 "$d1" 2>/dev/null && kill -0 "$d2" 2>/dev/null; } \
  && ok "android driver-down stops the runs on that device and no other" \
  || no "android driver-down stops the runs on that device and no other" "rc=$rc"
grep -q 'emulator-5554 uninstall dev.mobile.maestro$' "$AS/adb.log" \
  && grep -q 'emulator-5554 uninstall dev.mobile.maestro.test' "$AS/adb.log" \
  && ok "android driver-down removes both driver APKs" \
  || no "android driver-down removes both driver APKs" "$(cat "$AS/adb.log" 2>&1)"
[ "$(cat "$AS/home/.maestro/sessions")" = "$(printf '%s\n' 'ANDROID_emulator-5556_bbbb=2' 'IOS_X_cccc=3')" ] \
  && ok "android driver-down drops that device's session records and keeps the rest" \
  || no "android driver-down drops that device's session records and keeps the rest" "$(cat "$AS/home/.maestro/sessions")"
kill "$d2" 2>/dev/null; wait "$d1" "$d2" 2>/dev/null

# last-used, offline. The date is the last touch or key input, from
# PowerManager's mLastUserActivityTime in uptime ms. emulator-5554 was touched
# 100000s (27.8h) of uptime ago, so its day is not today and reap may take it;
# emulator-5556 was touched 60s ago. The line shape is API 34's and 36's.
cat > "$AS/stub/adb" <<'EOF'
#!/bin/sh
case "$*" in
  "devices") printf 'List of devices attached\nemulator-5554\tdevice\nemulator-5556\tdevice\nemulator-5558\toffline\n' ;;
  *emulator-5554*) printf '100500.25 9.0\r\n mLastUserActivityTime(excludingAttention)=500000\r\n' ;;
  *emulator-5556*) printf '600.10 9.0\r\n mLastUserActivityTime(excludingAttention)=540000\r\n' ;;
esac
EOF
chmod +x "$AS/stub/adb"
lu=$(PATH="$AS/stub:$PATH" sh "$RS/android/platform.sh" last-used 2>&1); rc=$?
today=$(date +%Y%m%d)
d54=$(awk -F'|' '$1=="emulator-5554"{print $2}' <<< "$lu")
d56=$(awk -F'|' '$1=="emulator-5556"{print $2"|"$4}' <<< "$lu")
{ [ "$rc" = 0 ] && [ -n "$d54" ] && [ "$d54" != "$today" ] && [ "$d56" = "$today|$today" ] \
  && ! grep -q emulator-5558 <<< "$lu"; } \
  && ok "android last-used dates each booted device by its last input, not by today" \
  || no "android last-used dates each booted device by its last input, not by today" "rc=$rc: $lu"

# boot, offline (item 108). The new emulator's serial shows `offline` first —
# a second emulator sat there past the old 180s and then booted — so it must
# count as the new device. And a boot that never completes must fail naming
# the serial, where the old loop printed it and exited 0.
cat > "$AS/stub/emulator" <<'EOF'
#!/bin/sh
sleep 6
EOF
cat > "$AS/stub/adb" <<EOF
#!/bin/sh
st="$AS/boot.state"
case "\$*" in
  devices)
    n=\$(cat "\$st.dev" 2>/dev/null || echo 0); echo \$((n + 1)) > "\$st.dev"
    echo 'List of devices attached'
    printf 'emulator-5554\tdevice\n'
    [ "\$n" -ge 1 ] && printf 'emulator-5556\toffline\n'
    ;;
  *"getprop sys.boot_completed"*)
    n=\$(cat "\$st.prop" 2>/dev/null || echo 0); echo \$((n + 1)) > "\$st.prop"
    [ "\$(cat "\$st.mode")" = never ] && exit 1
    [ "\$n" -ge 2 ] && echo 1
    ;;
esac
EOF
chmod +x "$AS/stub/emulator" "$AS/stub/adb"
rm -f "$AS"/boot.state*; echo slow > "$AS/boot.state.mode"
out=$(EMULATOR="$AS/stub/emulator" RDIR="$AS" BOOT_TMO=15 PATH="$AS/stub:$PATH" \
      sh "$RS/android/platform.sh" boot Small_Phone 2>"$AS/boot.err"); rc=$?
[ "$rc" = 0 ] && [ "$out" = emulator-5556 ] \
  && ok "android boot takes a new serial that is still offline and waits it out" \
  || no "android boot takes a new serial that is still offline and waits it out" "rc=$rc out=$out $(cat "$AS/boot.err")"
rm -f "$AS"/boot.state*; echo never > "$AS/boot.state.mode"
out=$(EMULATOR="$AS/stub/emulator" RDIR="$AS" BOOT_TMO=3 PATH="$AS/stub:$PATH" \
      sh "$RS/android/platform.sh" boot Small_Phone 2>"$AS/boot.err"); rc=$?
{ [ "$rc" = 1 ] && [ -z "$out" ] && grep -q 'emulator-5556 has not finished booting after 3s' "$AS/boot.err"; } \
  && ok "android boot that never completes fails naming the serial, not success" \
  || no "android boot that never completes fails naming the serial, not success" "rc=$rc out=$out $(cat "$AS/boot.err")"

# installed-info follows the contract's keys (BACKLOG item 190). dumpsys's
# lastUpdateTime comes back as `epoch`, the key buildgate.py reads, so a
# reinstall of the same version and build changes the fingerprint on Android
# as it does on a simulator.
AI="$TMP/a190"; mkdir -p "$AI/stub"
cat > "$AI/stub/adb" <<'EOF'
#!/bin/sh
cat <<D
    versionCode=100 minSdk=24 targetSdk=34
    versionName=3.0.6-dev
    lastUpdateTime=${STUB_WHEN:-2026-04-02 16:55:14}
D
EOF
chmod +x "$AI/stub/adb"
ai=$(PATH="$AI/stub:$PATH" sh "$RS/android/platform.sh" installed-info emulator-5554 com.example.app 2>&1)
{ grep -qE '^epoch=[0-9]+$' <<< "$ai" && grep -qx 'version=3.0.6-dev' <<< "$ai" && grep -qx 'build=100' <<< "$ai" \
  && ! grep -qv -E '^(version|build|epoch|container)=' <<< "$ai"; } \
  && ok "android installed-info prints only the contract's keys, with lastUpdateTime as epoch" \
  || no "android installed-info prints only the contract's keys, with lastUpdateTime as epoch" "got: $ai"
HOME="$AI/home" python3 "$REPO/bin/buildgate.py" confirm com.example.app emulator-5554 x <<< "$ai" >/dev/null 2>&1
ai2=$(STUB_WHEN='2026-04-03 09:00:00' PATH="$AI/stub:$PATH" sh "$RS/android/platform.sh" installed-info emulator-5554 com.example.app 2>&1)
HOME="$AI/home" python3 "$REPO/bin/buildgate.py" check com.example.app emulator-5554 <<< "$ai2" >/dev/null 2>&1; rc=$?
[ "$rc" = 6 ] && ok "the build gate refuses an Android reinstall of the same version and build" \
  || no "the build gate refuses an Android reinstall of the same version and build" "rc=$rc"

# frame-correction (items 100, 188): Flutter below 3.49 reports frames at 1/3
# scale after a dropdown closes, so it answers yes (0); 3.49 and later no (1).
# The version is the SDK's the module finds for the repo, not the app's.
FC="$TMP/fc"; mkdir -p "$FC/home"
fcrepo(){ # fcrepo <dir> <sdk-version or empty>
  mkdir -p "$1/.fvm/flutter/bin/cache" "$1/lib" "$1/ios"
  printf 'name: x\nversion: 1.0.0+1\ndependencies:\n  flutter:\n    sdk: flutter\n' > "$1/pubspec.yaml"
  printf '#!/bin/sh\nexit 0\n' > "$1/.fvm/flutter/bin/flutter"; chmod +x "$1/.fvm/flutter/bin/flutter"
  [ -n "$2" ] && printf '{"frameworkVersion":"%s","channel":"stable"}\n' "$2" > "$1/.fvm/flutter/bin/cache/flutter.version.json"
  return 0
}
fcrepo "$FC/old" 3.41.9; fcrepo "$FC/new" 3.49.0; fcrepo "$FC/unknown" ""
out=$(HOME="$FC/home" sh "$RS/flutter/framework.sh" frame-correction "$FC/old" 2>&1); rc=$?
[ "$rc" = 0 ] && grep -q '3.41.9' <<< "$out" && ok "flutter frame-correction: 3.41.9 needs correction" \
  || no "flutter frame-correction: 3.41.9 needs correction" "rc=$rc: $out"
out=$(HOME="$FC/home" sh "$RS/flutter/framework.sh" frame-correction "$FC/new" 2>&1); rc=$?
[ "$rc" = 1 ] && ok "flutter frame-correction: 3.49.0 does not" || no "flutter frame-correction: 3.49.0 does not" "rc=$rc: $out"
out=$(HOME="$FC/home" sh "$RS/flutter/framework.sh" frame-correction "$FC/unknown" 2>&1); rc=$?
[ "$rc" = 0 ] && ok "flutter frame-correction: an unknown SDK version keeps correction on" \
  || no "flutter frame-correction: an unknown SDK version keeps correction on" "rc=$rc: $out"
sh "$RS/react-native/framework.sh" frame-correction "$FC/old" >/dev/null 2>&1; rc=$?
[ "$rc" = 2 ] && ok "react-native has no frame-correction verb (exit 2)" || no "react-native has no frame-correction verb (exit 2)" "rc=$rc"

# ios and ios-device are exact complements: every device id belongs to one of
# them and never to both, which is what lets a caller pick without knowing
# which kind of device it holds.
for _d in A0000001-0000-4000-8000-000000000001 00008020-000A11B22C33D44E; do
  sh "$RS/ios/platform.sh" claim "$_d" 2>/dev/null; _a=$?
  sh "$RS/ios-device/platform.sh" claim "$_d" 2>/dev/null; _b=$?
  [ "$_a$_b" = "01" ] || [ "$_a$_b" = "10" ] \
    && ok "exactly one of ios / ios-device claims $_d" \
    || no "exactly one of ios / ios-device claims $_d" "ios=$_a ios-device=$_b"
done

# driver-idle: the seconds since the phone's forwarder last carried a connection
# (item 112), from the stamp iproxy.py sets, else, for a forwarder started before
# the stamp, the time since the forwarder process started. Not its log's time:
# the log gains a line whenever the phone reconnects, and on 4 Dec 2026 that made
# cyan's forwarder, unused for 20 hours, read 78 s idle (item 197).
DI="$TMP/didle"; mkdir -p "$DI"; : > "$DI/iproxy-22187.log"; touch -d '2 hours ago' "$DI/iproxy-22187.log"
bash -c 'exec -a "python3 /x/iproxy.py PHONE 22187" sleep 30' & DIP=$!
sleep 1
out=$(RDIR="$DI" sh "$RS/ios-device/platform.sh" driver-idle PHONE 22187); rc=$?
[ "$rc" = 0 ] && [ "$out" -le 20 ] 2>/dev/null \
  && ok "ios-device driver-idle with no stamp counts from the forwarder's start, not its log" \
  || no "ios-device driver-idle with no stamp counts from the forwarder's start, not its log" "rc=$rc: $out"
kill "$DIP" 2>/dev/null; wait "$DIP" 2>/dev/null
RDIR="$DI" sh "$RS/ios-device/platform.sh" driver-idle PHONE 22187 >/dev/null 2>&1; rc=$?
[ "$rc" = 1 ] && ok "ios-device driver-idle with no stamp and no forwarder running exits 1" \
  || no "ios-device driver-idle with no stamp and no forwarder running exits 1" "rc=$rc"
: > "$DI/iproxy-22187.used"
out=$(RDIR="$DI" sh "$RS/ios-device/platform.sh" driver-idle PHONE 22187); rc=$?
[ "$rc" = 0 ] && [ "$out" -le 5 ] 2>/dev/null \
  && ok "ios-device driver-idle reads the use stamp first" || no "ios-device driver-idle reads the use stamp first" "rc=$rc: $out"
RDIR="$DI" sh "$RS/ios-device/platform.sh" driver-idle PHONE 22999 >/dev/null 2>&1; rc=$?
[ "$rc" = 1 ] && ok "ios-device driver-idle with no forwarder files exits 1" || no "ios-device driver-idle with no forwarder files exits 1" "rc=$rc"
grep -q 'MD_IPROXY_STAMP="$WORK/iproxy-$PORT.used" nohup python3 "$HERE/iproxy.py" "$UDID" "$PORT" >' "$RS/ios-device/deviceup.sh" \
  && [ "$(grep -c 'MD_IPROXY_STAMP=' "$RS/ios-device/deviceup.sh")" = 2 ] \
  && ok "deviceup.sh starts both forwarders with the use stamp" || no "deviceup.sh starts both forwarders with the use stamp" "missing"

# The verbs a phone genuinely cannot answer. They exit 2 and say why, because a
# missing container is not a failure to read one — and the consequence, that
# appcheck has no device form, is the thing a reader needs told.
for _v in container prefs-read orientations; do
  out=$(sh "$RS/ios-device/platform.sh" "$_v" x y 2>&1); rc=$?
  { [ "$rc" = 2 ] && grep -q 'no readable app container' <<< "$out"; } \
    && ok "ios-device $_v exits 2 naming the reason" \
    || no "ios-device $_v exits 2 naming the reason" "rc=$rc: $out"
done

# devices --booted is what --all now reads. Tab separated, one per line, so the
# caller's `IFS=$'\t' read` takes the id and leaves the name alone however many
# spaces are in it.
SIMSTUB="$TMP/simstub"; mkdir -p "$SIMSTUB"
# -j, because that is what the module asks for: simctl's human listing puts the
# runtime on a heading line above its devices, so a line-at-a-time parse cannot
# carry it down to the rows.
cat > "$SIMSTUB/xcrun" <<'XR'
#!/bin/sh
cat <<'OUT'
{"devices": {
  "com.apple.CoreSimulator.SimRuntime.iOS-18-6": [
    {"udid": "A0000001-0000-4000-8000-000000000001", "name": "iPhone 16 Pro", "state": "Booted"},
    {"udid": "7C0331AA-1111-2222-3333-444455550331", "name": "iPad Pro 11-inch", "state": "Booted"},
    {"udid": "9999AAAA-1111-2222-3333-444455550000", "name": "iPhone SE", "state": "Shutdown"}
  ],
  "com.apple.CoreSimulator.SimRuntime.iOS-26-4": []
}}
OUT
XR
chmod +x "$SIMSTUB/xcrun"
out=$(PATH="$SIMSTUB:$PATH" sh "$RS/ios/platform.sh" devices --booted)
[ "$(printf '%s\n' "$out" | grep -c .)" = 2 ] \
  && ok "devices --booted lists every booted simulator" \
  || no "devices --booted lists every booted simulator" "got: $out"
# A here-string, not a pipe: `read` in a pipeline runs in a subshell and the
# variables never reach here — which is the same trap bin/build.sh's --all loop
# avoids with process substitution.
# Four fields, not three: `read` puts every remaining field into the last
# variable, so a three-variable read glues the runtime onto the name.
IFS=$'\t' read -r _u _st _nm _rt <<< "$(printf '%s\n' "$out" | head -1)"
case "$_u:$_nm" in
  "7C0331AA-1111-2222-3333-444455550331:iPad Pro 11-inch")
    ok "devices --booted separates the id from a name with spaces in it" ;;
  *) no "devices --booted separates the id from a name with spaces in it" "got '$_u' / '$_nm'" ;;
esac

# framework.sh build maps the contract's arguments onto remote/build.sh, and it
# must always pass --build-only: the whole point of the split is that the
# framework stops at an artefact.
# The module calls the build script BESIDE ITSELF, not one at $RDIR — they are
# one runner's files and travel together. So the stub is a copy of the module
# with a fake build.sh next to it, which also checks the sibling resolution.
FWSTUB="$TMP/fwstub"; mkdir -p "$FWSTUB"
cp "$RS/flutter/framework.sh" "$FWSTUB/framework.sh"
printf '#!/bin/sh\necho "ARGS $*"\n' > "$FWSTUB/build.sh"; chmod +x "$FWSTUB/build.sh"
FB(){ sh "$FWSTUB/framework.sh" build /some/repo "$@" 2>&1; }

# variants and variant-for-appid ASK build.sh rather than reproducing its rule.
# Two copies of "what counts as a flavour" is one too many: the pair test is
# subtle, and a second implementation drifting from it would refuse the right
# build or accept the wrong one.
vo=$(sh "$RS/flutter/framework.sh" variants "$RP" | sort | tr '\n' ' ')
bo=$($B --repo "$RP" --list-variants | sort | tr '\n' ' ')
{ [ "$vo" = "$bo" ] && [ -n "$vo" ]; } \
  && ok "variants comes from build.sh, not a second copy of the rule" \
  || no "variants comes from build.sh, not a second copy of the rule" "module '$vo' / build '$bo'"
vo=$(sh "$RS/flutter/framework.sh" variant-for-appid "$RP" com.example.app.uat | tr '\n' ' ')
[ "$vo" = "uat " ] \
  && ok "variant-for-appid comes from build.sh too" \
  || no "variant-for-appid comes from build.sh too" "got '$vo'"
grep -q 'xcshareddata/xcschemes' "$RS/flutter/framework.sh" \
  && no "the flavour rule has one home" "framework.sh still reproduces it" \
  || ok "the flavour rule has one home"

# 4.2: --platform is optional, and a framework whose variants span both
# platforms accepts it and answers the same. Flutter's do — one --flavor uat
# builds the iOS app and the Android one — so ignoring it is the right answer
# rather than an omission, and a caller can pass it unconditionally.
vo=$(sh "$RS/flutter/framework.sh" variants "$RP" | sort | tr '\n' ' ')
vp=$(sh "$RS/flutter/framework.sh" variants "$RP" --platform ios | sort | tr '\n' ' ')
{ [ "$vo" = "$vp" ] && [ -n "$vo" ]; } \
  && ok "--platform is accepted and changes nothing for a framework that spans both" \
  || no "--platform is accepted and changes nothing for a framework that spans both" \
       "without '$vo' / with '$vp'"
vo=$(sh "$RS/flutter/framework.sh" variant-for-appid "$RP" com.example.app.uat --platform ios | tr '\n' ' ')
[ "$vo" = "uat " ] \
  && ok "variant-for-appid takes --platform too" \
  || no "variant-for-appid takes --platform too" "got '$vo'"

out=$(FB --platform ios --variant uat --app-id com.example.app.uat)
case "$out" in
  *--build-only*--flavor\ uat*) ok "build passes --build-only and maps --variant to --flavor" ;;
  *) no "build passes --build-only and maps --variant to --flavor" "got: $out" ;;
esac
case "$out" in
  *--install*) no "build never asks remote/build.sh to install" "it passed --install" ;;
  *) ok "build never asks remote/build.sh to install" ;;
esac

out=$(FB --platform ios --mode release)
case "$out" in
  *--release*) ok "build maps --mode release" ;;
  *) no "build maps --mode release" "got: $out" ;;
esac

# $DEV does not cross an SSH boundary, so a device build that was not told which
# device must refuse rather than build for an empty udid.
out=$(FB --platform ios-device); rc=$?
{ [ "$rc" != 0 ] && grep -q 'needs --device' <<< "$out"; } \
  && ok "a device build with no --device refuses rather than guessing" \
  || no "a device build with no --device refuses rather than guessing" "rc=$rc: $out"

out=$(FB --platform ios-device --device DEVUDID)
case "$out" in
  *--device\ DEVUDID*) ok "a device build passes the udid it was given" ;;
  *) no "a device build passes the udid it was given" "got: $out" ;;
esac

# Flutter-on-Android is the combination the seam exists for, and remote/build.sh
# has no android path. Exit 2 says "not this runner's job yet", not "failed".
out=$(FB --platform android 2>&1); rc=$?
{ [ "$rc" = 2 ] && grep -q 'no android path' <<< "$out"; } \
  && ok "an android build exits 2 saying why, rather than failing obscurely" \
  || no "an android build exits 2 saying why, rather than failing obscurely" "rc=$rc: $out"

echo
echo "the conf init.sh writes names its runner (item 87, 5.2)"
# No --repo, so nothing is asked of a Mac and this runs offline. The point is
# that the conf SAYS which modules it uses: a conf that does not mention them
# inherits flutter and ios silently, which is a modular package set up
# non-modularly.
ICONF="$TMP/initproj"; mkdir -p "$ICONF"
( cd "$ICONF" && MAESTRO_DRIVE_CONF= bash "$REPO/bin/init.sh" --host mac-x --fqdn mac-x.local \
    --app com.example.app --write >/dev/null 2>&1 )
if [ -r "$ICONF/.maestro-drive.conf" ]; then
  grep -q 'RUNNER:=' "$ICONF/.maestro-drive.conf" \
    && ok "init writes RUNNER" || no "init writes RUNNER" "absent"
  grep -q 'PLATFORM:=ios' "$ICONF/.maestro-drive.conf" \
    && ok "init writes PLATFORM" || no "init writes PLATFORM" "absent"
  # With no REPO there is nothing to ask, and the conf must not claim it found
  # out. A default presented as a finding is how a wrong runner survives.
  grep -q 'default rather than a finding' "$ICONF/.maestro-drive.conf" \
    && ok "an undetected runner is written as a default, not as a finding" \
    || no "an undetected runner is written as a default, not as a finding" \
         "$(grep -A1 'RUNNER:=' "$ICONF/.maestro-drive.conf" | head -2)"
else
  no "init writes RUNNER" "no conf written"
fi
# --host takes several aliases (item 97). A conf naming one makes _pick_host
# return at its `[ "$n" -le 1 ]` guard without probing, caching or re-picking —
# so a single-alias conf does not make the mechanism unlucky, it switches the
# mechanism off, and bin/mcp.sh exits before it speaks a word of MCP when the
# Mac has moved network. Both spellings are tested because both are natural:
# the flag repeated, and one quoted list.
IMH="$TMP/initmulti"; mkdir -p "$IMH"
( cd "$IMH" && MAESTRO_DRIVE_CONF= bash "$REPO/bin/init.sh" --host mac-x --host mac-y \
    --fqdn mac-x.local --app com.example.app --write >/dev/null 2>&1 )
grep -q 'MAC_HOST:=mac-x mac-y}' "$IMH/.maestro-drive.conf" 2>/dev/null \
  && ok "--host repeated writes both aliases, in the order given" \
  || no "--host repeated writes both aliases, in the order given" \
       "$(grep MAC_HOST "$IMH/.maestro-drive.conf" 2>/dev/null || echo 'no conf written')"

IMQ="$TMP/initquoted"; mkdir -p "$IMQ"
( cd "$IMQ" && MAESTRO_DRIVE_CONF= bash "$REPO/bin/init.sh" --host "mac-x mac-y" \
    --fqdn mac-x.local --app com.example.app --write >/dev/null 2>&1 )
grep -q 'MAC_HOST:=mac-x mac-y}' "$IMQ/.maestro-drive.conf" 2>/dev/null \
  && ok "--host takes one quoted list too" \
  || no "--host takes one quoted list too" \
       "$(grep MAC_HOST "$IMQ/.maestro-drive.conf" 2>/dev/null || echo 'no conf written')"

# Neither alias answers here, so nothing was asked of any machine. The danger is
# asking THIS one: _javahome with no argument answers about the local box, and a
# Linux JDK path written into a Mac's conf is a finding that is wrong rather
# than absent.
# The commented-out `#: "${RJAVA:=}"` placeholder is the WANTED output; what
# must not appear is a live setting carrying a path.
grep -q '^: "${RJAVA:=..*}"' "$IMQ/.maestro-drive.conf" 2>/dev/null \
  && no "an unreachable Mac leaves RJAVA unset rather than answering locally" \
        "$(grep RJAVA "$IMQ/.maestro-drive.conf")" \
  || ok "an unreachable Mac leaves RJAVA unset rather than answering locally"

# The gitignore advice it prints in a git tree covers the PROFILE layering too:
# .maestro-drive.conf.uat is where APP_PIN actually lives in a two-environment
# project, and an entry that names only the base file leaves it exposed.
grep -q 'maestro-drive\.conf\.\*' "$REPO/bin/init.sh" \
  && ok "the gitignore advice covers the profile confs, where the credentials are" \
  || no "the gitignore advice covers the profile confs, where the credentials are" "base file only"

echo
echo "build residue in the checkout, told apart from real changes"
# A branch switch stops dead on lock files that the checkout's own builds
# regenerated. `git status --short` is a flat list, so they looked
# exactly like work someone had done.
if command -v git >/dev/null 2>&1; then
  GR="$TMP/gitrepo"
  git init -q "$GR" 2>/dev/null
  git -C "$GR" config user.email t@t; git -C "$GR" config user.name t
  for f in pubspec.lock ios/Podfile.lock ios/Flutter/Generated.xcconfig lib.dart README.md; do
    mkdir -p "$GR/$(dirname "$f")"; echo one > "$GR/$f"
  done
  git -C "$GR" add -A >/dev/null 2>&1; git -C "$GR" commit -qm first >/dev/null 2>&1
  gs(){ sh -c '. '"$REPO"'/remote/gitstate.sh; gitstate "$1"' _ "$1" 2>&1; }

  out=$(gs "$GR")
  case "$out" in *"tree       clean"*) ok "a clean tree says so" ;;
    *) no "a clean tree says so" "got: $out" ;; esac

  echo two > "$GR/pubspec.lock"; echo two > "$GR/ios/Podfile.lock"
  echo two > "$GR/ios/Flutter/Generated.xcconfig"
  echo two > "$GR/lib.dart"; echo new > "$GR/untracked.txt"
  out=$(gs "$GR" | tr '\n' ' ' | tr -s ' ')
  case "$out" in
    *"changed lib.dart"*) ok "a real edit is listed as a change" ;;
    *) no "a real edit is listed as a change" "got: $out" ;;
  esac
  case "$out" in
    *"residue"*"pubspec.lock"*) ok "a lock file is called build residue" ;;
    *) no "a lock file is called build residue" "got: $out" ;;
  esac
  case "$out" in
    *"residue"*"Generated.xcconfig"*) ok "a generated xcconfig is residue too" ;;
    *) no "a generated xcconfig is residue too" "got: $out" ;;
  esac
  # The distinction is the whole point: a real edit swept in with the lock
  # files would be discarded by the command this prints.
  case "$out" in
    *"checkout --"*"lib.dart"*) no "the discard command covers only the residue" "lib.dart is in it" ;;
    *) ok "the discard command covers only the residue" ;;
  esac

  # Call site 1: the list is the framework's answer, and preflight exports it
  # into the remote shell before sourcing this. A React-Native-shaped list must
  # reclassify BOTH ways round — yarn.lock becomes residue and pubspec.lock
  # becomes somebody's change — or the override is only half working.
  echo two > "$GR/yarn.lock"; git -C "$GR" add yarn.lock >/dev/null 2>&1
  git -C "$GR" commit -qm yarn >/dev/null 2>&1; echo three > "$GR/yarn.lock"
  rngs(){ RESIDUE_GLOBS='yarn.lock
*/yarn.lock' sh -c '. '"$REPO"'/remote/gitstate.sh; gitstate "$1"' _ "$1" 2>&1; }
  rgo=$(rngs "$GR" | tr '\n' ' ' | tr -s ' ')
  case "$rgo" in
    *"residue yarn.lock"*) ok "an overridden residue list is the one that is used" ;;
    *) no "an overridden residue list is the one that is used" "got: $rgo" ;;
  esac
  case "$rgo" in
    *"changed"*"pubspec.lock"*) ok "a path the override does not name is a change again" ;;
    *) no "a path the override does not name is a change again" "got: $rgo" ;;
  esac

  # The entry point preflight actually uses. It once sourced this file and called the
  # function, which put the matching inside zsh — where an unquoted
  # expansion neither splits nor globs, so `*/Podfile.lock` matched only a file
  # of that literal name. Nothing here can run zsh, so the test is that the
  # executable entry point exists and behaves, and that preflight uses it.
  rno=$(sh "$REPO/remote/gitstate.sh" --run "$GR" | tr '\n' ' ' | tr -s ' ')
  case "$rno" in
    *"residue"*"Podfile.lock"*) ok "sh gitstate.sh --run classifies a nested residue path" ;;
    *) no "sh gitstate.sh --run classifies a nested residue path" "got: $rno" ;;
  esac
  grep -q "\. '\$RDIR/gitstate.sh'" "$REPO/bin/preflight.sh" \
    && no "preflight runs gitstate.sh rather than sourcing it into zsh" "it still sources it" \
    || ok "preflight runs gitstate.sh rather than sourcing it into zsh"

  # Same rule for appcheck.sh. Nothing in it happens to need zsh's differences
  # today — no unquoted expansion in a `for`, no variable standing as a `case`
  # pattern — but that is luck, and gitstate.sh had both while nobody was
  # watching. Both files take the same entry point so the next edit cannot
  # reintroduce the bug in whichever one is not being looked at.
  grep -q "\. '\$RDIR/appcheck.sh'" "$REPO/bin/preflight.sh" \
    && no "preflight runs appcheck.sh rather than sourcing it into zsh" "it still sources it" \
    || ok "preflight runs appcheck.sh rather than sourcing it into zsh"
  # NOT $out: the untracked check further down still reads the one from the
  # gitstate run above, and clobbering it fails a test that has nothing to do
  # with this. Second time in this file.
  aco=$(sh "$REPO/remote/appcheck.sh" --run "" "" 2>&1)
  case "$aco" in
    *"not installed"*) ok "sh appcheck.sh --run answers without being sourced" ;;
    *) no "sh appcheck.sh --run answers without being sourced" "got: $aco" ;;
  esac

  # flow.sh ran `maestro test | grep | tail`, so the pipeline returned tail's
  # status — always 0 — and a FAILED flow reported success to anything reading
  # the exit code. The failure text was in the output and the status disagreed
  # with it. Third instance of this shape: item 88, item 87's 1.3, and this.
  # Comment lines stripped first — flow.sh's own explanation of this bug names
  # the shape it is warning about, and would otherwise match the lint.
  grep -v '^ *#' "$REPO/bin/flow.sh" | drain_grep -qE "maestro .*test .*\| *grep" \
    && no "flow.sh takes maestro's status before filtering the output" "it still pipes it" \
    || ok "flow.sh takes maestro's status before filtering the output"
  # flow.sh must END on that status. The first version of this test grepped for
  # `exit $_rc` and was satisfied by the one inside the REMOTE string — while
  # flow.sh itself ended on `if [ -n "$SHOT" ]`, whose false condition exits 0.
  # Measured: a flow asserting text on no screen returned 0 with the test
  # passing. So check the last line of the file, which is the status the caller
  # actually sees.
  [ "$(grep -v '^ *$' "$REPO/bin/flow.sh" | tail -1)" = 'exit "$rc"' ] \
    && ok "flow.sh ends on the flow's status, not on its last conditional" \
    || no "flow.sh ends on the flow's status, not on its last conditional" \
         "last line: $(grep -v '^ *$' "$REPO/bin/flow.sh" | tail -1)"

  # Call site 2. The two frameworks must give OPPOSITE advice from the same empty
  # result — no flutter run costs only the inside-the-app reads, no Metro may
  # cost the app starting at all — which is the whole reason the text belongs to
  # the module. A module that copied Flutter's wording would pass a "says
  # something" test and fail a reader.
  dso=$(sh "$REPO/runners/flutter/framework.sh" devsession 2>&1 | tr '\n' ' '); rc=$?
  { [ "$rc" = 1 ] && grep -q 'Driving still works' <<< "$dso"; } \
    && ok "flutter devsession says driving is unaffected" \
    || no "flutter devsession says driving is unaffected" "rc=$rc: $dso"
  dso=$(sh "$REPO/runners/react-native/framework.sh" devsession 2>&1 | tr '\n' ' '); rc=$?
  { [ "$rc" = 1 ] && grep -q 'may *not start' <<< "$dso"; } \
    && ok "react-native devsession says the app may not start at all" \
    || no "react-native devsession says the app may not start at all" "rc=$rc: $dso"
  grep -q 'DEVSESSION_PGREP' "$REPO/bin/preflight.sh" \
    && no "preflight asks the module rather than pgrepping for itself" "it still has its own pattern" \
    || ok "preflight asks the module rather than pgrepping for itself"

  # Call site 3 (publish.sh). traffic-arm prints TWO words — what it found and
  # what it left — because "already on" and "was off, now on" are different
  # facts: in the second, nothing before that moment was recorded, and a short
  # list afterwards is not a quiet app.
  ta=$(sh "$REPO/runners/flutter/framework.sh" traffic-arm http://127.0.0.1:1/x iso 2>&1); rc=$?
  [ "$(printf '%s' "$ta" | wc -w | tr -d ' ')" = 2 ] \
    && ok "traffic-arm prints the state it found and the state it left" \
    || no "traffic-arm prints the state it found and the state it left" "got: $ta"
  { [ "$rc" = 1 ] && [ "$ta" = "unknown unknown" ]; } \
    && ok "an unreachable endpoint is unknown rather than off" \
    || no "an unreachable endpoint is unknown rather than off" "rc=$rc: $ta"

  # And the two failures publish.sh must keep apart. React Native has a debug
  # endpoint that is not written yet; a plain Xcode app has none at all. Both
  # exit 2, and neither is "the relay is broken".
  sh "$REPO/runners/react-native/framework.sh" inspect dev cache >/dev/null 2>&1
  [ $? = 2 ] && ok "a framework with no written inspect exits 2, not 1" \
              || no "a framework with no written inspect exits 2, not 1" "wrong status"
  # The traffic verbs run on EITHER side, so every file they touch must resolve
  # from the module rather than from $RDIR — which is a path on the MAC and
  # means nothing in the sandbox. net.py was once addressed as $RDIR/net.py,
  # so the fast path through the published relay could never have
  # worked; only the SSH fallback did, and nothing had exercised the fast path.
  grep -q '\$RDIR' "$RS/flutter/framework.sh" \
    && no "the flutter module addresses its own files, not \$RDIR" \
          "$(grep -n '\$RDIR' "$RS/flutter/framework.sh" | head -1)" \
    || ok "the flutter module addresses its own files, not \$RDIR"
  for f in build.sh vmservice.sh net.py; do
    [ -r "$RS/flutter/$f" ] || no "the flutter module carries $f" "missing"
  done
  ok "the flutter module carries build.sh, vmservice.sh and net.py"

  grep -q '_profiling' "$REPO/bin/publish.sh" \
    && no "publish.sh arms capture through the module" "it still has _profiling" \
    || ok "publish.sh arms capture through the module"

  # Call site 5 (net.sh). No VM Service RPC names left in it, and no curl of its
  # own — both halves, the published-relay fast path and the SSH fallback, go
  # through the same three verbs.
  grep -q 'ext\.dart\.io' "$REPO/bin/net.sh" \
    && no "net.sh names no VM Service RPC of its own" "it still has ext.dart.io" \
    || ok "net.sh names no VM Service RPC of its own"
  grep -q 'net\.py' "$REPO/bin/net.sh" \
    && no "net.sh leaves the profile format to the module" "it still calls net.py" \
    || ok "net.sh leaves the profile format to the module"

  # Call site 6 (prefs.sh), the only one that needs both modules. WHERE the store
  # lives is the platform's; WHICH keys are the app's own is the framework's.
  [ "$(sh "$REPO/runners/flutter/framework.sh" prefs-prefix)" = flutter ] \
    && ok "flutter's prefs prefix is the shared_preferences one" \
    || no "flutter's prefs prefix is the shared_preferences one" "got: $(sh "$REPO/runners/flutter/framework.sh" prefs-prefix)"
  # AsyncStorage keeps its own store rather than the platform's, so there is no
  # prefix. Empty with exit 0 means "no prefix", and the caller must then show
  # every key — showing none would be reading the absence as a filter.
  rnp=$(sh "$REPO/runners/react-native/framework.sh" prefs-prefix); rc=$?
  { [ "$rc" = 0 ] && [ -z "$rnp" ]; } \
    && ok "react-native has no prefs prefix, and says so with exit 0" \
    || no "react-native has no prefs prefix, and says so with exit 0" "rc=$rc: '$rnp'"
  grep -qE 'plutil|get_app_container|notifyutil' "$REPO/bin/prefs.sh" \
    && no "prefs.sh names no platform command of its own" "it still runs one" \
    || ok "prefs.sh names no platform command of its own"

  # And the flutter runner's answer is the list gitstate defaults to, so wiring
  # the two together cannot change what this project sees.
  a=$(sh "$REPO/runners/flutter/framework.sh" residue | sort)
  b=$(sh -c '. '"$REPO"'/remote/gitstate.sh; printf "%s\n" $RESIDUE_GLOBS' | sort)
  [ "$a" = "$b" ] \
    && ok "the flutter runner's residue list matches gitstate's default exactly" \
    || no "the flutter runner's residue list matches gitstate's default exactly" \
          "runner: $(echo "$a" | tr '\n' ' ') / default: $(echo "$b" | tr '\n' ' ')"
  case "$out" in
    *"untracked 1 file"*) ok "untracked files are counted and excused" ;;
    *) no "untracked files are counted and excused" "got: $out" ;;
  esac
  # zsh ties `path` to PATH, and reading a filename into it emptied PATH for
  # everything that ran after this inside preflight. The Mac's login shell is zsh.
  grep -q 'read -r st _p' "$REPO/remote/gitstate.sh" \
    && ok "the loop variable is not \$path, which zsh ties to \$PATH" \
    || no "the loop variable is not \$path, which zsh ties to \$PATH" "it is back"

  out=$(gs "$TMP/not-a-repo")
  case "$out" in *"not a git checkout"*) ok "a directory that is not a checkout says so" ;;
    *) no "a directory that is not a checkout says so" "got: $out" ;; esac
  out=$(gs "")
  case "$out" in *"REPO not set"*) ok "no REPO says what is missing" ;;
    *) no "no REPO says what is missing" "got: $out" ;; esac
else
  ok "git absent — residue tests skipped"
fi

echo
echo "finding the checkout on the Mac"
# Two URLs for one repository barely look alike, and matching on the directory
# name alone picks the wrong one whenever two repositories share a name.
norm(){ sh -c '
  _norm() { printf "%s" "${1:-}" |
    sed -E "s#^[a-z+]+://##; s#^[^@]+@##; s#:#/#; s#\.git\$##; s#/+\$##" | tr "A-Z" "a-z"; }
  _norm "$1"' _ "$1"; }
a=$(norm 'git@bitbucket.org:acme/brandco-flutter-runner.git')
b=$(norm 'https://bitbucket.org/acme/Brandco-Flutter-Runner')
[ "$a" = "$b" ] && [ "$a" = "bitbucket.org/acme/brandco-flutter-runner" ] \
  && ok "ssh and https forms of one remote match each other" \
  || no "ssh and https forms of one remote match each other" "'$a' vs '$b'"
a=$(norm 'git@github.com:someone/other.git')
[ "$a" = "github.com/someone/other" ] && ok "a different repository does not" \
  || no "a different repository does not" "got '$a'"

# The find has to prune the caches: without it the answer is a screenful of
# .pub-cache clones with the real checkouts lost among them.
for p in .pub-cache node_modules Pods DerivedData Library; do
  grep -q -- "-name $p" "$REPO/remote/findrepo.sh" \
    && ok "findrepo prunes $p" || no "findrepo prunes $p" "not pruned"
done
mkdir -p "$TMP/fakehome/proj/.git" "$TMP/fakehome/.pub-cache/dep/.git"
out=$(HOME="$TMP/fakehome" sh "$REPO/remote/findrepo.sh" 5 2>&1)
case "$out" in
  *"/proj"*) ok "a real checkout is found" ;;
  *) no "a real checkout is found" "got: $out" ;;
esac
case "$out" in
  *pub-cache*) no "a cached clone is not offered as a checkout" "it was listed" ;;
  *) ok "a cached clone is not offered as a checkout" ;;
esac

echo
echo "journeys-first hook (gate a raw coordinate tap once per session)"
# The hook reads a PreToolUse payload on stdin and exits 2 to block, 0 to pass.
HOOK="$REPO/hooks/gate-journey-first.sh"
hk(){ # hk <session> <command> [cwd] -- the payload is real JSON, as the harness sends it
  python3 -c 'import json,sys; print(json.dumps({"session_id":sys.argv[1],"cwd":sys.argv[3],"tool_input":{"command":sys.argv[2]}}))' "$1" "$2" "${3:-$HKPROJ}" \
    | TMPDIR="$TMP/hookstate" MD_HOOK_TEMP_ROOTS="$TMP/hookstate" bash "$HOOK" >/dev/null 2>&1; echo $?
}
# A project outside the temp directory the hook is told about, as a real
# session's cwd is outside $TMPDIR.
HKPROJ="$TMP/hk-project"; mkdir -p "$HKPROJ/maestro/journeys" "$TMP/hookstate"
mkdir -p "$TMP/hookstate"
[ "$(hk s-tap 'driver.sh tap 293 325')" = 2 ] \
  && ok "a raw driver.sh tap is blocked the first time" \
  || no "a raw driver.sh tap is blocked the first time" "not exit 2"
# Same session, same command, second time: still blocked (item 184). Running
# the blocked command again was how five sessions got past it.
hk s-tap 'driver.sh tap 293 325' >/dev/null
[ "$(hk s-tap 'driver.sh tap 293 325')" = 2 ] \
  && ok "the same command is blocked again in the same session (item 184)" \
  || no "the same command is blocked again in the same session (item 184)" "passed the second time"
[ "$(hk s-swipe 'driver.sh swipe 100 200 100 500')" = 2 ] \
  && ok "a raw swipe with coordinates is blocked" \
  || no "a raw swipe with coordinates is blocked" "not exit 2"
[ "$(hk s-flag 'driver.sh tap --nodes 200 483')" = 2 ] \
  && ok "a --tree/--nodes flag between verb and coordinates is still caught" \
  || no "a --tree/--nodes flag between verb and coordinates is still caught" "not exit 2"
# The $D form: shell state does not persist between calls, so the assignment
# that defines $D is always in the same command and carries driver.sh with it.
[ "$(hk s-dform 'D=$SKILL/bin/driver.sh; $D tap 179 481')" = 2 ] \
  && ok "the \$D=driver.sh; \$D tap form is caught" \
  || no "the \$D=driver.sh; \$D tap form is caught" "not exit 2"
# Item 180: driving happens only through journey files, so every action verb on
# the command line is refused, tapon included. Reading the screen is not.
for v in "tapon '^CONTINUE\$'" "type '^PIN\$' 1234" "text hello" "key return" "launch" "kill" \
         "dismiss" "scrollto '^Row\$'" "erase --all" "clear '^X\$'" "orient portrait" "button home"; do
  [ "$(hk s-act "driver.sh $v")" = 2 ] \
    && ok "driver.sh $v on the command line is refused (item 180)" \
    || no "driver.sh $v on the command line is refused (item 180)" "not exit 2"
done
for v in "tree" "nodes" "find '^SUBMIT\$' --explain" "point '^SUBMIT\$'" "shot /x.png" "hierarchy" \
         "expect '^Done\$' 10" "text" "app" "rows '^Row'"; do
  [ "$(hk s-read "driver.sh $v")" = 0 ] \
    && ok "driver.sh $v (reading) is not refused (item 180)" \
    || no "driver.sh $v (reading) is not refused (item 180)" "blocked"
done
[ "$(hk s-alias 'S=~/.claude/skills/maestro-drive; D=$S/bin/driver.sh; DEV=x $D tapon "^OK$" && $D tree')" = 2 ] \
  && ok "an action verb through a \$D alias is refused (item 180)" \
  || no "an action verb through a \$D alias is refused (item 180)" "not exit 2"
[ "$(hk s-steps2 "driver.sh script --steps 'tapon \"^OK\$\"'")" = 2 ] \
  && ok "script --steps is refused even with no coordinates (item 180)" \
  || no "script --steps is refused even with no coordinates (item 180)" "not exit 2"
printf 'tapon "^OK$"\n' > "$TMP/hookstate/scratch.journey"
[ "$(hk s-tmpj "driver.sh script $TMP/hookstate/scratch.journey")" = 2 ] \
  && ok "a journey in a temp directory is refused (item 180)" \
  || no "a journey in a temp directory is refused (item 180)" "not exit 2"
[ "$(hk s-projj "driver.sh script $HKPROJ/maestro/journeys/00-login.journey 01-setup.journey")" = 0 ] \
  && ok "journeys in the project, by path or by bare name, run (item 180)" \
  || no "journeys in the project, by path or by bare name, run (item 180)" "blocked"
printf '#!/bin/bash\nD=driver.sh\n$D tapon "^OK$"\n' > "$HKPROJ/drive.sh"
[ "$(hk s-projs "bash drive.sh")" = 2 ] \
  && ok "an action verb in a script file in the project is refused (item 180)" \
  || no "an action verb in a script file in the project is refused (item 180)" "not exit 2"
[ "$(hk s-suite "bash $REPO/test/run-tests.sh")" = 0 ] \
  && ok "this toolkit's own test suite is not read (item 180)" \
  || no "this toolkit's own test suite is not read (item 180)" "blocked"
[ "$(hk s-nondrv 'ls tap 1 2')" = 0 ] \
  && ok "a command without driver.sh is out of scope" \
  || no "a command without driver.sh is out of scope" "wrongly blocked"
[ "$(hk s-steps "driver.sh script --steps 'tap 196 474; text x; tap 196 549'")" = 2 ] \
  && ok "coordinates inside a --steps string are blocked (item 184)" \
  || no "coordinates inside a --steps string are blocked (item 184)" "not exit 2"
[ "$(hk s-curl 'curl -s -X POST http://mac.local:22087/touch -d {}')" = 2 ] \
  && ok "curl straight at the driver port is blocked (item 184)" \
  || no "curl straight at the driver port is blocked (item 184)" "not exit 2"
[ "$(hk s-relay 'curl -s http://mac.local:9101/viewHierarchy')" = 2 ] \
  && ok "curl straight at a relay port is blocked (item 184)" \
  || no "curl straight at a relay port is blocked (item 184)" "not exit 2"
printf 'D=driver.sh\n$D tap 120 480\n' > "$TMP/hookstate/taps.sh"
[ "$(hk s-file "bash $TMP/hookstate/taps.sh")" = 2 ] \
  && ok "taps in a script file under TMPDIR are blocked (item 184)" \
  || no "taps in a script file under TMPDIR are blocked (item 184)" "not exit 2"
printf 'tap 120 480\n' > "$HKPROJ/maestro/journeys/rail.journey"
[ "$(hk s-journey "driver.sh script $HKPROJ/maestro/journeys/rail.journey")" = 0 ] \
  && ok "a raw tap inside a journey file is the journey's business (item 184)" \
  || no "a raw tap inside a journey file is the journey's business (item 184)" "blocked"
[ "$(hk s-jedit "journey.sh edit login.journey 4 'tapon ^SUBMIT$' # was tap 196 549")" = 0 ] \
  && ok "journey.sh edit is not matched (item 184)" \
  || no "journey.sh edit is not matched (item 184)" "blocked"
# Fails closed: no python3 means the payload cannot be read, so a driver call
# is refused rather than passed.
NOPY="$TMP/nopy"; mkdir -p "$NOPY"; ln -sf "$(command -v grep)" "$NOPY/grep"; ln -sf "$(command -v cat)" "$NOPY/cat"
printf '{"session_id":"x","tool_input":{"command":"driver.sh tapon ^OK$"}}' \
  | PATH="$NOPY" "$(command -v bash)" "$HOOK" >/dev/null 2>&1
[ $? = 2 ] && ok "with no python3 a driver call is refused, not passed (item 184)" \
  || no "with no python3 a driver call is refused, not passed (item 184)" "did not exit 2"
printf '{"session_id":"x","tool_input":{"command":"ls -la"}}' \
  | PATH="$NOPY" "$(command -v bash)" "$HOOK" >/dev/null 2>&1
[ $? = 0 ] && ok "with no python3 an unrelated command still passes" \
  || no "with no python3 an unrelated command still passes" "blocked"
rm -rf "$HKPROJ"

echo
echo "device driver: the face-up crash and the recovery invocation (items 50, 46)"
# Both reproduced live on the XS Max. Offline, a stub _ssh returns a
# canned devdrv.log carrying the ScreenSizeHelper fatal, and a /status that never
# answers forces _start down its recovery path — the path the existing driver.sh
# tests never reach because their stub is always up.
DDIR="$TMP/ddin"; DSTUB="$TMP/dstub"; mkdir -p "$DDIR" "$DSTUB"
cp "$REPO/bin/driver.sh" "$REPO/bin/tree.py" "$REPO/bin/resolve.py" "$REPO/bin/jtok.py" "$DDIR/"
# device.sh WITHOUT an execute bit — the exact condition that broke the item-46
# recovery. driver.sh must call it with `bash`, not the bare path.
printf '#!/usr/bin/env bash\necho ran > "$DEVMARK"\n' > "$DDIR/device.sh"
chmod -x "$DDIR/device.sh" 2>/dev/null || true
echo "stub 1 device" > "$DDIR/devmap"   # _is_device greps "^$DEV " -> "stub "
cat > "$DDIR/lib.sh" <<LIBSH
# config.sh defines these and a stub lib.sh replaces config.sh (item 96, 1.3).
_fs_shared()  { [ "\${TRANSPORT:-ssh}" != ssh ]; }
_ports_here() { [ "\${TRANSPORT:-ssh}" = local ]; }
MAC_HOST=stub; MAC_FQDN=stub.invalid; APP_ID=test.app; DEV=stub; DPORT=1; DRIVER_PORT=1
DRIVER_PORT_BASE=1; RDIR=$TMP/none; JOURNEY_DIR=$TMP/none; SSH_OPTS=(-o X=y)
_driver_base(){ printf 'http://%s:%s' "\$MAC_FQDN" "\$DPORT"; }
RHELP=$TMP/none; RMODS=$TMP/none/runners
DEVICE_MAP=$DDIR/devmap
PLATFORM_SH=/x/platform.sh
_driver_bind(){ return 0; }
_rebind(){ return 1; }
# The lock probe answers by status; 1 is "not locked", which is what this case
# is about — the failure is the face-up crash in the log, not a locked screen.
_push(){ return 0; }
_ssh(){ case "\$*" in *locked*) return 1 ;; esac
        echo "ScreenSizeHelper.swift:99: Fatal error: Not implemented yet"; return 0; }
_mac(){ _ssh "\$*"; }
LIBSH
printf '#!/usr/bin/env bash\nfor a in "$@";do case "$a" in http*) u=$a;; esac;done\ncase "$u" in */status) printf 500;; *) printf "{}";; esac\n' > "$DSTUB/curl"
printf '#!/usr/bin/env bash\nexit 0\n' > "$DSTUB/scp"
chmod +x "$DSTUB/curl" "$DSTUB/scp"
rm -f "$TMP/devmark"
dout=$(DEVMARK="$TMP/devmark" PATH="$DSTUB:$PATH" timeout 30 bash "$DDIR/driver.sh" nodes 2>&1)
case "$dout" in
  *"FACE-UP crash (item 50)"*) ok "a ScreenSizeHelper fatal in devdrv.log is named as the face-up crash, not a relay fault" ;;
  *) no "a ScreenSizeHelper fatal in devdrv.log is named as the face-up crash, not a relay fault" "got: $(printf '%s' "$dout" | tail -3)" ;;
esac
[ "$(cat "$TMP/devmark" 2>/dev/null)" = ran ] \
  && ok "the item-46 recovery calls device.sh through bash, so a non-executable device.sh still restarts" \
  || no "the item-46 recovery calls device.sh through bash, so a non-executable device.sh still restarts" "marker not written — recovery did not run device.sh"
case "$dout" in
  *"XCTest session dying"*) no "the face-up hint replaces the misleading XCTest-death message" "both were printed" ;;
  *) ok "the face-up hint replaces the misleading XCTest-death message" ;;
esac
# The case above only reaches the hint because its stub restart never brings
# the driver back. A real restart does, and it empties the log it would have
# read, so the hint has to come BEFORE the restart. When it came after, two
# phones lying flat crashed on every tap and restarted silently,
# the crash never named (items 50, 46). Here the restart works: /status answers
# 200 once device.sh has run.
printf '#!/usr/bin/env bash\nfor a in "$@";do case "$a" in http*) u=$a;; esac;done\ncase "$u" in */status) [ -f "$DEVMARK" ] && printf 200 || printf 500;; *) printf "{}";; esac\n' > "$DSTUB/curl"
rm -f "$TMP/devmark"
dout=$(DEVMARK="$TMP/devmark" PATH="$DSTUB:$PATH" timeout 30 bash "$DDIR/driver.sh" nodes 2>&1)
case "$dout" in
  *"FACE-UP crash (item 50)"*) ok "a restart that brings the driver back still names the face-up crash first" ;;
  *) no "a restart that brings the driver back still names the face-up crash first" "got: $(printf '%s' "$dout" | tail -3)" ;;
esac
[ "$(cat "$TMP/devmark" 2>/dev/null)" = ran ] \
  && ok "and the restart still happens" \
  || no "and the restart still happens" "device.sh did not run"

echo
echo "local transport: no relay, and the driver's own port (item 94, 4.1)"
# The two URL helpers, against the real lib.sh rather than a stub, because what
# they answer decides whether a URL names a port anything is listening on. A
# local conf has no MAC_FQDN at all, so the old form built http://:9101 and curl
# refused it — which reads as a dead relay rather than as a missing setting.
nrl_out=$(TRANSPORT=local APP_ID=x MAESTRO_DRIVE_CONF=/dev/null bash -c '
  . '"$REPO"'/bin/lib.sh 2>/dev/null
  DRIVER_PORT=22087; DPORT=9101
  printf "%s %s" "$(_urlhost)" "$(_driver_base)"' 2>/dev/null)
[ "$nrl_out" = "127.0.0.1 http://127.0.0.1:22087" ] \
  && ok "locally a driver URL is the loopback and the driver's OWN port" \
  || no "locally a driver URL is the loopback and the driver's OWN port" "got '$nrl_out'"

nrl_out=$(MAC_HOST=m MAC_FQDN=m.local APP_ID=x MAESTRO_DRIVE_CONF=/dev/null bash -c '
  . '"$REPO"'/bin/lib.sh 2>/dev/null
  DRIVER_PORT=22087; DPORT=9101
  printf "%s %s" "$(_urlhost)" "$(_driver_base)"' 2>/dev/null)
[ "$nrl_out" = "m.local http://m.local:9101" ] \
  && ok "across ssh it is still the Mac and the relay's port" \
  || no "across ssh it is still the Mac and the relay's port" "got '$nrl_out'"

# And driver.sh itself, with a driver that does not answer: across ssh that is
# where relay.py gets staged and started, so this is the case that says the
# local branch really does neither. The stub records every _ssh and _push.
NRL="$TMP/nrl"; mkdir -p "$NRL"
cp "$REPO/bin/driver.sh" "$REPO/bin/tree.py" "$REPO/bin/resolve.py" "$REPO/bin/jtok.py" "$NRL/"
cat > "$NRL/lib.sh" <<LIBSH
# config.sh defines these and a stub lib.sh replaces config.sh (item 96, 1.3).
_fs_shared()  { [ "\${TRANSPORT:-ssh}" != ssh ]; }
_ports_here() { [ "\${TRANSPORT:-ssh}" = local ]; }
MAC_FQDN=; APP_ID=test.app; DEV=stub; DPORT=9101; DRIVER_PORT=22087
DRIVER_PORT_BASE=22087; RDIR=$TMP/none; JOURNEY_DIR=$TMP/none; SSH_OPTS=(-o X=y)
RHELP=$TMP/none; RMODS=$TMP/none/runners; DEVICE_MAP=$NRL/nodevmap
PLATFORM_SH=/x/platform.sh
TRANSPORT=local
_driver_bind(){ return 0; }
_rebind(){ return 1; }
_where(){ printf 'this machine'; }
_driver_base(){ printf 'http://127.0.0.1:%s' "\$DRIVER_PORT"; }
_push(){ echo "PUSH \$*" >> "\$SSHLOG"; return 0; }
_ssh(){ echo "SSH \$*" >> "\$SSHLOG"
        case "\$*" in *locked*) return 1 ;; esac
        return 0; }
_mac(){ _ssh "\$*"; }
LIBSH
rm -f "$TMP/nrl.log"
nrl_out=$(SSHLOG="$TMP/nrl.log" PATH="$DSTUB:$PATH" timeout 30 bash "$NRL/driver.sh" nodes 2>&1)
grep -q 'relay.py' "$TMP/nrl.log" 2>/dev/null \
  && no "locally a driver that does not answer starts no relay" "$(grep relay.py "$TMP/nrl.log" | head -1)" \
  || ok "locally a driver that does not answer starts no relay"
case "$nrl_out" in
  *"nothing is listening on 22087"*) ok "and it names the driver port, not a relay port" ;;
  *) no "and it names the driver port, not a relay port" "said: $(printf '%s' "$nrl_out" | tail -2)" ;;
esac

rm -f "$TMP/nrl.log"
nrl_out=$(SSHLOG="$TMP/nrl.log" PATH="$DSTUB:$PATH" timeout 30 bash "$NRL/driver.sh" stop 2>&1)
case "$nrl_out" in
  *"no relay in local transport"*) ok "stop says there is no relay rather than reporting one killed" ;;
  *) no "stop says there is no relay rather than reporting one killed" "said: $nrl_out" ;;
esac
grep -q 'pkill' "$TMP/nrl.log" 2>/dev/null \
  && no "and stop kills nothing" "$(grep pkill "$TMP/nrl.log" | head -1)" \
  || ok "and stop kills nothing"

echo
echo "local transport: the sandbox proxy is not on the way to a loopback (item 94, 4.2)"
# A proxy handed a 127.0.0.1 target refuses it, and the refusal reads as the
# service being down. The value is emptied rather than each call site branching,
# because one of the call sites is the framework module, in a process bin/net.sh
# spawns — so the check is what a CHILD sees, not just this shell.
px_out=$(TRANSPORT=local APP_ID=x MAESTRO_DRIVE_CONF=/dev/null grpc_proxy=http://proxy:3128 bash -c '
  . '"$REPO"'/bin/lib.sh 2>/dev/null
  sh -c "printf %s \"\${grpc_proxy-UNSET}\""' 2>/dev/null)
[ -z "$px_out" ] \
  && ok "locally a set proxy is emptied, and the module inherits the empty value" \
  || no "locally a set proxy is emptied, and the module inherits the empty value" "child saw '$px_out'"

px_out=$(MAC_HOST=m MAC_FQDN=m.local APP_ID=x MAESTRO_DRIVE_CONF=/dev/null grpc_proxy=http://proxy:3128 bash -c '
  . '"$REPO"'/bin/lib.sh 2>/dev/null
  sh -c "printf %s \"\${grpc_proxy-UNSET}\""' 2>/dev/null)
[ "$px_out" = "http://proxy:3128" ] \
  && ok "across ssh the proxy is left alone — it is the only route to the Mac" \
  || no "across ssh the proxy is left alone — it is the only route to the Mac" "child saw '$px_out'"

# Outside a sandbox there is no proxy at all, and every caller runs under set -u:
# a bare "$grpc_proxy" there is an unbound-variable crash, not a direct request.
px_out=$(env -u grpc_proxy MAC_HOST=m MAC_FQDN=m.local APP_ID=x MAESTRO_DRIVE_CONF=/dev/null bash -c '
  set -u; . '"$REPO"'/bin/lib.sh 2>/dev/null
  printf "[%s]" "$grpc_proxy"' 2>&1)
[ "$px_out" = "[]" ] \
  && ok "with no proxy set at all it is empty, not unbound" \
  || no "with no proxy set at all it is empty, not unbound" "got '$px_out'"

echo
echo "the wall, locally: the URL it prints and the interface it serves on (item 94, 4.3)"
# wall.sh with a stub lib.sh, so _url and _bind are the real ones and the _ssh
# it would have sent is recorded instead. $WALLPORT never moves, so the whole of
# 4.3 is which host the URL names and which interface the server binds.
WL="$TMP/wl"; mkdir -p "$WL"
cp "$REPO/bin/wall.sh" "$WL/"
cat > "$WL/lib.sh" <<LIBSH
# config.sh defines these and a stub lib.sh replaces config.sh (item 96, 1.3).
_fs_shared()  { [ "\${TRANSPORT:-ssh}" != ssh ]; }
_ports_here() { [ "\${TRANSPORT:-ssh}" = local ]; }
APP_ID=test.app; WALLPORT=9990; RDIR=$TMP/none; RHELP=$TMP/none; RMODS=$TMP/none/runners
SSH_OPTS=(-o X=y); DEV=stub
TRANSPORT=\${T_TRANSPORT:-ssh}; MAC_FQDN=\${T_FQDN:-}; WALL_URL=\${T_WALL_URL:-}
PLATFORM=\${T_PLATFORM:-ios}
_urlhost(){ if [ "\$TRANSPORT" = local ]; then printf '127.0.0.1'; else printf '%s' "\$MAC_FQDN"; fi; }
_where(){ printf 'stub'; }
_push(){ return 0; }
_ssh(){ echo "SSH \$*" >> "\$SSHLOG"; case "\$*" in *verify*) echo "[ok] ios: fine" ;; esac; return 0; }
_mac(){ _ssh "\$*"; }
LIBSH
printf '#!/usr/bin/env bash\nfor a in "$@";do case "$a" in http*) u=$a;; esac;done\nprintf 200\n' > "$TMP/stub/curl"
chmod +x "$TMP/stub/curl"

rm -f "$TMP/wl.log"
wl_out=$(SSHLOG="$TMP/wl.log" T_TRANSPORT=local T_PLATFORM=android PATH="$TMP/stub:$PATH" \
  timeout 30 bash "$WL/wall.sh" status 2>&1)
case "$wl_out" in
  *"http://127.0.0.1:9990/ -> HTTP 200"*) ok "locally the wall URL is the loopback, with the port unchanged" ;;
  *) no "locally the wall URL is the loopback, with the port unchanged" "said: $(printf '%s' "$wl_out" | tail -2)" ;;
esac

rm -f "$TMP/wl.log"
SSHLOG="$TMP/wl.log" T_TRANSPORT=local T_PLATFORM=android PATH="$TMP/stub:$PATH" \
  timeout 30 bash "$WL/wall.sh" start >/dev/null 2>&1
grep -q "wall-start 9990 127.0.0.1" "$TMP/wl.log" 2>/dev/null \
  && ok "and it binds the loopback, not every interface this machine is on" \
  || no "and it binds the loopback, not every interface this machine is on" "started: $(grep -o "wall-start [0-9]* [0-9.]*" "$TMP/wl.log" | head -1)"

rm -f "$TMP/wl.log"
SSHLOG="$TMP/wl.log" T_TRANSPORT=ssh T_FQDN=mac.local PATH="$TMP/stub:$PATH" \
  timeout 30 bash "$WL/wall.sh" start >/dev/null 2>&1
grep -q "wall-start 9990 0.0.0.0" "$TMP/wl.log" 2>/dev/null \
  && ok "across ssh it still binds every interface — the browser is elsewhere" \
  || no "across ssh it still binds every interface — the browser is elsewhere" "started: $(grep -o "wall-start [0-9]* [0-9.]*" "$TMP/wl.log" | head -1)"

rm -f "$TMP/wl.log"
wl_out=$(SSHLOG="$TMP/wl.log" T_TRANSPORT=local T_PLATFORM=android T_WALL_URL=http://tunnel:8080/ \
  PATH="$TMP/stub:$PATH" timeout 30 bash "$WL/wall.sh" start 2>&1)
case "$wl_out" in
  *"http://tunnel:8080/"*) ok "WALL_URL still overrides the URL in local transport" ;;
  *) no "WALL_URL still overrides the URL in local transport" "said: $(printf '%s' "$wl_out" | tail -2)" ;;
esac
grep -q "wall-start 9990 0.0.0.0" "$TMP/wl.log" 2>/dev/null \
  && ok "and it takes the open bind with it — a tunnel reaches the wall from off this machine" \
  || no "and it takes the open bind with it — a tunnel reaches the wall from off this machine" "started: $(grep -o "wall-start [0-9]* [0-9.]*" "$TMP/wl.log" | head -1)"

# The SimulatorKit check is a question about iOS, and it ran before everything.
rm -f "$TMP/wl.log"
SSHLOG="$TMP/wl.log" T_TRANSPORT=local T_PLATFORM=android PATH="$TMP/stub:$PATH" \
  timeout 30 bash "$WL/wall.sh" start >/dev/null 2>&1
grep -q 'simulator-server verify' "$TMP/wl.log" 2>/dev/null \
  && no "an Android wall is not asked about Apple's SimulatorKit" "it ran the verify anyway" \
  || ok "an Android wall is not asked about Apple's SimulatorKit"

echo
echo "local transport: there is no Mac to ask for an address (item 94, 4.4)"
# `ipconfig getifaddr en0` is a macOS command against a macOS interface name.
# Run here it fails, and the failure message — "could not determine the Mac's
# LAN address" — is a true sentence about a machine that is not in this
# configuration. Refused instead, the way img.sh's mac backend was in 3.2.
mi_out=$(TRANSPORT=local APP_ID=x MAESTRO_DRIVE_CONF=/dev/null bash -c '
  . '"$REPO"'/bin/lib.sh 2>/dev/null; _macip; printf "rc=%s" "$?"' 2>&1)
case "$mi_out" in
  *"no Mac to ask in local transport"*rc=1) ok "_macip refuses locally instead of asking this machine for an en0" ;;
  *) no "_macip refuses locally instead of asking this machine for an en0" "got: $mi_out" ;;
esac
case "$mi_out" in
  *"could not determine the Mac's LAN address"*) no "and it does not report a Mac that is not in the configuration" "said it anyway" ;;
  *) ok "and it does not report a Mac that is not in the configuration" ;;
esac

mi_out=$(TRANSPORT=local APP_ID=x MAESTRO_DRIVE_CONF=/dev/null timeout 30 bash "$REPO/bin/macip.sh" 2>&1; printf "rc=%s" "$?")
case "$mi_out" in
  *rc=1) ok "bin/macip.sh exits 1 locally rather than printing an address" ;;
  *) no "bin/macip.sh exits 1 locally rather than printing an address" "got: $mi_out" ;;
esac

echo
echo "the suite runs all three transports (item 94 5.1, item 96 3.1)"
# Everything above this point is the ssh path. These are the shapes that exist
# only locally: what a conf must set, what init.sh writes, and the copies that
# become no-ops. Still no Mac — and no device either.
LP="$TMP/localpass"; mkdir -p "$LP/proj" "$LP/ldir" "$LP/rhelp" "$LP/rdir" "$LP/dst" "$LP/bin"
LPLIB=". $REPO/bin/lib.sh 2>/dev/null"

# --- 1.2, what a local project must set -------------------------------------
printf ': "${TRANSPORT:=local}"\n: "${APP_ID:=com.example.app}"\n' > "$LP/proj/ok.conf"
lp=$(MAESTRO_DRIVE_CONF="$LP/proj/ok.conf" LDIR="$LP/ldir" bash -c \
  '. '"$REPO"'/bin/config.sh || exit 1; printf "%s %s" "$TRANSPORT" "$APP_ID"' 2>&1)
[ "$lp" = "local com.example.app" ] \
  && ok "a local conf loads with APP_ID and nothing else" \
  || no "a local conf loads with APP_ID and nothing else" "got '$lp'"

printf ': "${TRANSPORT:=local}"\n' > "$LP/proj/bare.conf"
lp=$(MAESTRO_DRIVE_CONF="$LP/proj/bare.conf" LDIR="$LP/ldir" bash -c \
  '. '"$REPO"'/bin/config.sh' 2>&1)
case "$lp" in
  *"TRANSPORT=local"*"APP_ID=(unset)"*) ok "an unconfigured local project is told the local shape" ;;
  *) no "an unconfigured local project is told the local shape" "said: $(printf '%s' "$lp" | head -3)" ;;
esac
# The ssh diagnostic line names MAC_HOST and MAC_FQDN as missing values. Locally
# they are not missing, they are not settings — printing that line would send a
# reader to configure a machine that is not in the picture.
case "$lp" in
  *"MAC_HOST=(unset)"*) no "and it is not asked for a Mac it does not have" "printed the ssh diagnostic" ;;
  *) ok "and it is not asked for a Mac it does not have" ;;
esac

# 1.1's reason for an explicit setting: an ssh conf whose MAC_HOST is missing or
# misspelt must keep failing AS a broken remote conf. If emptiness meant local,
# the typo would start hunting for a device on this machine instead.
printf ': "${MAC_FQDN:=m.local}"\n: "${APP_ID:=c.e.a}"\n' > "$LP/proj/broken.conf"
lp=$(MAESTRO_DRIVE_CONF="$LP/proj/broken.conf" LDIR="$LP/ldir" bash -c \
  '. '"$REPO"'/bin/config.sh' 2>&1)
case "$lp" in
  *"MAC_HOST=(unset)"*) ok "an ssh conf with no MAC_HOST still fails as a broken remote conf" ;;
  *) no "an ssh conf with no MAC_HOST still fails as a broken remote conf" "said: $(printf '%s' "$lp" | head -3)" ;;
esac

# --- 1.4, the conf init.sh writes -------------------------------------------
LPI="$LP/initlocal"; mkdir -p "$LPI"
( cd "$LPI" && MAESTRO_DRIVE_CONF= bash "$REPO/bin/init.sh" --local --platform android \
    --app com.example.app --write >/dev/null 2>&1 )
if [ -r "$LPI/.maestro-drive.conf" ]; then
  grep -q 'TRANSPORT:=local' "$LPI/.maestro-drive.conf" \
    && ok "init.sh --local writes TRANSPORT=local" \
    || no "init.sh --local writes TRANSPORT=local" "absent"
  # The settings, not the prose: the conf's own comment explains that MAC_HOST
  # and MAC_FQDN are neither needed nor read, and saying so is the point.
  grep -q 'MAC_HOST:=\|MAC_FQDN:=' "$LPI/.maestro-drive.conf" \
    && no "and sets no MAC_HOST or MAC_FQDN" "$(grep -n 'MAC_HOST:=\|MAC_FQDN:=' "$LPI/.maestro-drive.conf" | head -1)" \
    || ok "and sets no MAC_HOST or MAC_FQDN"
else
  no "init.sh --local writes TRANSPORT=local" "no conf written"
  no "and sets no MAC_HOST or MAC_FQDN" "no conf written"
fi
lp=$(cd "$LP" && MAESTRO_DRIVE_CONF= bash "$REPO/bin/init.sh" --local --host mac-x --app a 2>&1); rc=$?
{ [ "$rc" != 0 ] && grep -q 'no --host or --fqdn' <<< "$lp"; } \
  && ok "--host with --local is refused rather than silently dropped" \
  || no "--host with --local is refused rather than silently dropped" "rc=$rc: $lp"

# --- 3.1 and 3.2, the copies that become no-ops ------------------------------
# `cp a a` exits 1 with "are the same file", and every _push call site ends in
# `|| exit 1`, so a bare cp would fail every local run. Worse, the `cat > dst`
# form truncates before it reads.
printf 'original\n' > "$LP/rhelp/hier.py"
lp=$(TRANSPORT=local APP_ID=x MAESTRO_DRIVE_CONF=/dev/null LDIR="$LP/ldir" bash -c \
  "$LPLIB; _push '$LP/rhelp/hier.py' '$LP/rhelp/hier.py'; printf 'rc=%s %s' \"\$?\" \"\$(cat '$LP/rhelp/hier.py')\"" 2>&1)
[ "$lp" = "rc=0 original" ] \
  && ok "_push of a file onto itself succeeds and leaves it intact" \
  || no "_push of a file onto itself succeeds and leaves it intact" "got '$lp'"

lp=$(TRANSPORT=local APP_ID=x MAESTRO_DRIVE_CONF=/dev/null LDIR="$LP/ldir" bash -c \
  "$LPLIB; _push '$LP/rhelp/hier.py' '$LP/rhelp/'; printf 'rc=%s %s' \"\$?\" \"\$(cat '$LP/rhelp/hier.py')\"" 2>&1)
[ "$lp" = "rc=0 original" ] \
  && ok "and the same file through a directory destination is still a no-op" \
  || no "and the same file through a directory destination is still a no-op" "got '$lp'"

lp=$(TRANSPORT=local APP_ID=x MAESTRO_DRIVE_CONF=/dev/null LDIR="$LP/ldir" bash -c \
  "$LPLIB; _push '$LP/rhelp/hier.py' '$LP/dst/'; printf 'rc=%s %s' \"\$?\" \"\$(cat '$LP/dst/hier.py')\"" 2>&1)
[ "$lp" = "rc=0 original" ] \
  && ok "a real local push is a real copy, taking the basename as scp does" \
  || no "a real local push is a real copy, taking the basename as scp does" "got '$lp'"

# $RDIR and $LDIR do NOT collapse (2.2, 3.2), so _pull is a real copy locally.
printf 'shot\n' > "$LP/rdir/shot.png"
lp=$(TRANSPORT=local APP_ID=x MAESTRO_DRIVE_CONF=/dev/null LDIR="$LP/ldir" bash -c \
  "$LPLIB; _pull '$LP/rdir/shot.png' '$LP/ldir/shot.png'; printf 'rc=%s %s' \"\$?\" \"\$(cat '$LP/ldir/shot.png')\"" 2>&1)
[ "$lp" = "rc=0 shot" ] \
  && ok "_pull locally copies between the two scratch directories" \
  || no "_pull locally copies between the two scratch directories" "got '$lp'"

# --- 2.1, _ssh runs the script here ------------------------------------------
printf '#!/usr/bin/env bash\necho "SSH WAS CALLED" >&2\nexit 99\n' > "$LP/bin/ssh"
chmod +x "$LP/bin/ssh"
lp=$(TRANSPORT=local APP_ID=x MAESTRO_DRIVE_CONF=/dev/null LDIR="$LP/ldir" PATH="$LP/bin:$PATH" bash -c \
  "$LPLIB; _ssh 'printf ran-here'" 2>/dev/null)
[ "$lp" = "ran-here" ] \
  && ok "_ssh runs the script on this machine and never reaches for ssh" \
  || no "_ssh runs the script on this machine and never reaches for ssh" "got '$lp'"

# --- 2.3, install.sh has nothing to push -------------------------------------
# The danger is not that it copies needlessly: $RHELP and $RMODS ARE the
# checkout locally, so a copy is a file onto itself and the chmod leaves mode
# changes in git status. This checksums the tree it would have written into.
lp_before=$(find "$REPO/remote" "$REPO/runners" -type f -exec md5sum {} + 2>/dev/null | LC_ALL=C sort | md5sum)
lp=$(TRANSPORT=local APP_ID=x MAESTRO_DRIVE_CONF=/dev/null LDIR="$LP/ldir" RDIR="$LP/instscratch" \
  timeout 30 bash "$REPO/bin/install.sh" 2>&1)
lp_after=$(find "$REPO/remote" "$REPO/runners" -type f -exec md5sum {} + 2>/dev/null | LC_ALL=C sort | md5sum)
[ "$lp_before" = "$lp_after" ] \
  && ok "install.sh locally leaves every file in the checkout byte-identical" \
  || no "install.sh locally leaves every file in the checkout byte-identical" "the tree changed"
case "$lp" in
  *"nothing was copied"*) ok "and says so rather than reporting a push that did not happen" ;;
  *) no "and says so rather than reporting a push that did not happen" "said: $(printf '%s' "$lp" | head -2)" ;;
esac
[ -d "$LP/instscratch/flows" ] \
  && ok "and still makes the scratch directory, which is its job in both transports" \
  || no "and still makes the scratch directory, which is its job in both transports" "no $LP/instscratch/flows"

# --- 3.3, mcp.sh execs the server here ---------------------------------------
printf '#!/usr/bin/env bash\necho "maestro $*" > "$MCPMARK"\n' > "$LP/bin/maestro"
chmod +x "$LP/bin/maestro"
rm -f "$LP/mcpmark"
MCPMARK="$LP/mcpmark" TRANSPORT=local APP_ID=x MAESTRO_DRIVE_CONF=/dev/null LDIR="$LP/ldir" \
  PATH="$LP/bin:$PATH" timeout 30 bash "$REPO/bin/mcp.sh" >/dev/null 2>&1
[ "$(cat "$LP/mcpmark" 2>/dev/null)" = "maestro mcp" ] \
  && ok "mcp.sh execs the server on this machine, not through ssh" \
  || no "mcp.sh execs the server on this machine, not through ssh" "marker: $(cat "$LP/mcpmark" 2>/dev/null)"

# --- when no alias answers, the reason becomes the server (item 97) ----------
# Exiting here is what made the failure unreadable: Claude Code says
# CONNECTION_CLOSED, which names the transport and neither the Mac, the conf nor
# the aliases tried. The three calls below are the whole protocol a client makes
# before it can show anything, so all three have to be answered by something.
mkdir -p "$LP/unldir"
mcpun=$(MAC_HOST="nope-alpha nope-beta" MAC_FQDN=nope.local TRANSPORT=ssh APP_ID=x MAESTRO_DRIVE_CONF=/dev/null \
  LDIR="$LP/unldir" PROBE_FAST=1 PROBE_SLOW=1 timeout 90 bash "$REPO/bin/mcp.sh" 2>/dev/null <<'RPC'
{"jsonrpc":"2.0","id":1,"method":"initialize","params":{}}
{"jsonrpc":"2.0","id":2,"method":"tools/list"}
{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"anything"}}
RPC
)
grep -q '"protocolVersion"' <<< "$mcpun" \
  && ok "an unreachable Mac leaves a server that answers initialize" \
  || no "an unreachable Mac leaves a server that answers initialize" "got: $(printf '%s' "$mcpun" | head -1)"
grep -q '"why_unreachable"' <<< "$mcpun" \
  && ok "and lists one tool, which says what it is for" \
  || no "and lists one tool, which says what it is for" "got: $(printf '%s' "$mcpun" | sed -n 2p)"
# Any tool name, not just its own. A caller that guessed a Maestro tool name
# would otherwise get a protocol error instead of the reason.
printf '%s' "$mcpun" | sed -n 3p | drain_grep -q '"isError": true' \
  && ok "and answers a call it does not recognise with an error rather than a protocol fault" \
  || no "and answers a call it does not recognise with an error rather than a protocol fault" \
       "got: $(printf '%s' "$mcpun" | sed -n 3p)"
# The aliases that were tried, by name. "could not connect" without them is the
# sentence this whole item exists to replace.
printf '%s' "$mcpun" | sed -n 3p | drain_grep -q 'nope-alpha' \
  && ok "and the reason names the aliases it tried" \
  || no "and the reason names the aliases it tried" "$(printf '%s' "$mcpun" | sed -n 3p)"

# --- and the same three, under the bridge ------------------------------------
# The bridge shares the filesystem with the device host, so these behave as they
# do locally. What differs is that the script travels, which is why the helper
# has to be up for install.sh's mkdir to happen at all.
LPB="$TMP/localpass-bridge"; mkdir -p "$LPB"
sh "$REPO/remote/bridge.sh" "$LPB" > "$LPB/serve.log" 2>&1 &
LPB_PID=$!
timeout 5 sh -c 'until [ -p "$1/control" ]; do :; done' _ "$LPB"

lp_before=$(find "$REPO/remote" "$REPO/runners" -type f -exec md5sum {} + 2>/dev/null | LC_ALL=C sort | md5sum)
lp=$(TRANSPORT=bridge APP_ID=x BRIDGE_DIR="$LPB" BRIDGE_HOST=10.0.0.9 MAESTRO_DRIVE_CONF=/dev/null \
  LDIR="$LP/ldir" RDIR="$LP/bridgescratch" timeout 60 bash "$REPO/bin/install.sh" 2>&1)
lp_after=$(find "$REPO/remote" "$REPO/runners" -type f -exec md5sum {} + 2>/dev/null | LC_ALL=C sort | md5sum)
{ [ "$lp_before" = "$lp_after" ] && grep -q "nothing was copied" <<< "$lp"; } \
  && ok "install.sh over the bridge copies nothing and leaves the checkout alone" \
  || no "install.sh over the bridge copies nothing and leaves the checkout alone" "said: $(printf '%s' "$lp" | head -2)"
[ -d "$LP/bridgescratch/flows" ] \
  && ok "and still makes the scratch, through the helper" \
  || no "and still makes the scratch, through the helper" "no $LP/bridgescratch/flows"

printf 'shot\n' > "$LP/rdir/bridge.png"
lp=$(TRANSPORT=bridge APP_ID=x BRIDGE_DIR="$LPB" BRIDGE_HOST=10.0.0.9 MAESTRO_DRIVE_CONF=/dev/null bash -c \
  ". $REPO/bin/lib.sh 2>/dev/null; _pull '$LP/rdir/bridge.png' '$LP/ldir/bridge.png'; printf 'rc=%s %s' \"\$?\" \"\$(cat '$LP/ldir/bridge.png')\"" 2>/dev/null)
[ "$lp" = "rc=0 shot" ] \
  && ok "_pull over the bridge is a copy, not an scp" \
  || no "_pull over the bridge is a copy, not an scp" "got '$lp'"

rm -f "$LP/mcpmark"
MCPMARK="$LP/mcpmark" TRANSPORT=bridge APP_ID=x BRIDGE_DIR="$LPB" BRIDGE_HOST=10.0.0.9 \
  MAESTRO_DRIVE_CONF=/dev/null LDIR="$LP/ldir" PATH="$LP/bin:$PATH" timeout 30 bash "$REPO/bin/mcp.sh" >/dev/null 2>&1
[ "$(cat "$LP/mcpmark" 2>/dev/null)" = "maestro mcp" ] \
  && ok "mcp.sh execs the server here under the bridge too — it is already outside the sandbox" \
  || no "mcp.sh execs the server here under the bridge too — it is already outside the sandbox" \
       "marker: $(cat "$LP/mcpmark" 2>/dev/null)"

kill $LPB_PID 2>/dev/null; wait $LPB_PID 2>/dev/null

echo
echo "the docs describe both shapes (item 94, 5.4)"
# A reader whose device is on this machine must not be sent through the SSH
# setup. The entry point, the README and the setup page each have to say that
# where the device is is a setting.
# README.md is the repository's, not the skill's — it is not installed, so the
# package's own suite checks that one.
for f in SKILL.md reference/setup.md; do
  n=$(basename "$f")
  grep -q 'TRANSPORT' "$REPO/$f" 2>/dev/null \
    && ok "$n says where the device is is a setting" \
    || no "$n says where the device is is a setting" "no mention of TRANSPORT"
done
# Step 2 is ssh-copy-id. The local table has to send the reader past it.
grep -q 'skip' "$REPO/reference/setup.md" && grep -q 'ssh-copy-id' "$REPO/reference/setup.md" \
  && ok "setup.md names the steps a local machine skips" \
  || no "setup.md names the steps a local machine skips" "no skip table"

echo
echo "the JDK is asked of the machine, not assumed (item 94)"
# This package carried $HOME/.sdkman/candidates/java/current for weeks, which is
# true of one Mac and makes SDKMAN a requirement. What every version manager has
# in common is the login shell's init, so that is what gets asked — once, at
# setup, and recorded as RJAVA.
JH="$TMP/jh"; mkdir -p "$JH/bin" "$JH/empty"
# A PATH with the three tools the script uses and no java on it. An empty PATH
# would fail for the wrong reason — env could not find sh to run it with.
for _t in sh dirname readlink; do ln -sf "$(command -v $_t)" "$JH/bin/$_t"; done
jh_out=$(HOME="$REAL_HOME" sh "$REPO/remote/javahome.sh" 2>/dev/null); jh_rc=$?
if [ "$jh_rc" = 0 ]; then
  [ -x "$jh_out/bin/java" ] \
    && ok "javahome.sh finds this machine's JDK and prints its home" \
    || no "javahome.sh finds this machine's JDK and prints its home" "rc=0 but no java under '$jh_out'"
else
  # Not a failure. A machine with no JDK is the case the next assertion is
  # about, and this suite must not require one to be installed.
  echo "  skip  javahome.sh finds this machine's JDK — this machine has none on any rung"
fi

# A machine with no java at all must say so rather than name a directory that
# happens to exist elsewhere. An empty PATH, an empty HOME so no dotfile sets
# JAVA_HOME, and /bin/sh as the shell.
jh_out=$(env -u JAVA_HOME HOME="$JH/empty" SHELL=/bin/sh PATH="$JH/bin" \
  sh "$REPO/remote/javahome.sh" 2>/dev/null); jh_rc=$?
{ [ "$jh_rc" != 0 ] && [ -z "$jh_out" ]; } \
  && ok "and exits 1 with nothing when the machine has no JDK" \
  || no "and exits 1 with nothing when the machine has no JDK" "rc=$jh_rc out='$jh_out'"

# The login shell's answer wins, because that is where every version manager
# puts it. A fake manager: a shell whose init exports JAVA_HOME.
mkdir -p "$JH/fake/bin"
printf '#!/bin/sh\nexit 0\n' > "$JH/fake/bin/java"; chmod +x "$JH/fake/bin/java"
printf 'export JAVA_HOME=%s\n' "$JH/fake" > "$JH/empty/.shinit"
jh_out=$(env -u JAVA_HOME HOME="$JH/empty" ENV="$JH/empty/.shinit" SHELL=/bin/sh PATH="$JH/bin" \
  sh "$REPO/remote/javahome.sh" 2>/dev/null)
[ "$jh_out" = "$JH/fake" ] \
  && ok "a JDK only the login shell knows about is found — any manager, no name" \
  || no "a JDK only the login shell knows about is found — any manager, no name" "got '$jh_out'"

# What lib.sh builds from a recorded RJAVA, and what it builds without one.
jh_out=$(RJAVA=/opt/jdk MAC_HOST=m MAC_FQDN=m.local APP_ID=x MAESTRO_DRIVE_CONF=/dev/null bash -c \
  '. '"$REPO"'/bin/lib.sh 2>/dev/null; printf "%s" "$REMOTE_ENV"')
case "$jh_out" in
  *"export JAVA_HOME='/opt/jdk'"*) ok "a recorded RJAVA is what the remote script exports" ;;
  *) no "a recorded RJAVA is what the remote script exports" "got: $(printf '%s' "$jh_out" | tr '\n' ' ')" ;;
esac
jh_out=$(MAC_HOST=m MAC_FQDN=m.local APP_ID=x MAESTRO_DRIVE_CONF=/dev/null bash -c \
  '. '"$REPO"'/bin/lib.sh 2>/dev/null; printf "%s%s" "$REMOTE_ENV" "$LOCAL_ENV"')
case "$jh_out" in
  *sdkman*) no "no installer's directory is left in either environment" "sdkman is still in it" ;;
  *) ok "no installer's directory is left in either environment" ;;
esac
case "$jh_out" in
  *java_home*) ok "without RJAVA the far side is asked, per command" ;;
  *) no "without RJAVA the far side is asked, per command" "no fallback in the env" ;;
esac
# The fallback must NOT use an interactive shell: that is what hangs with no tty.
case "$jh_out" in
  *' -ic '*|*'-ic '*) no "and the fallback never opens an interactive shell" "found -ic in the env" ;;
  *) ok "and the fallback never opens an interactive shell" ;;
esac

# A shim manager: jenv without its export plugin, or mise and asdf through
# shims, put a shell SCRIPT called java on PATH. It is not a symlink into a JDK,
# so resolving it lands on the shim's own directory and a machine with a working
# Java came back empty. Asking java itself is what covers them.
mkdir -p "$JH/real/bin" "$JH/shim"
printf '#!/bin/sh\nexit 0\n' > "$JH/real/bin/java"; chmod +x "$JH/real/bin/java"
printf '#!/bin/sh\necho "    java.home = %s" >&2\n' "$JH/real" > "$JH/shim/java"
chmod +x "$JH/shim/java"
for _t in sed head tr; do ln -sf "$(command -v $_t)" "$JH/bin/$_t"; done
jh_out=$(env -u JAVA_HOME HOME="$JH/empty" SHELL=/bin/sh PATH="$JH/shim:$JH/bin" \
  sh "$REPO/remote/javahome.sh" 2>/dev/null)
[ "$jh_out" = "$JH/real" ] \
  && ok "a JDK reachable only through a shim is found by asking java itself" \
  || no "a JDK reachable only through a shim is found by asking java itself" "got '$jh_out'"

# A recorded RJAVA that no longer exists must not be exported. Maestro's CLI is
# a Gradle start script: a JAVA_HOME that is set and wrong aborts it, where an
# absent one lets the fallback find whatever is there now.
#
# A JDK the fallback can reach without an interactive shell, because this
# machine's real one is only on the login shell's PATH (item 95, rung 1).
mkdir -p "$JH/onpath/bin"
printf '#!/bin/sh\nexit 0\n' > "$JH/onpath/bin/java"; chmod +x "$JH/onpath/bin/java"
JH_PATH="$JH/onpath/bin:$PATH"
jh_out=$(PATH="$JH_PATH" RJAVA=/nonexistent/jdk MAC_HOST=m MAC_FQDN=m.local APP_ID=x MAESTRO_DRIVE_CONF=/dev/null bash -c \
  '. '"$REPO"'/bin/lib.sh 2>/dev/null; sh -c "$LOCAL_ENV
printf JH=%s \"\$JAVA_HOME\"" 2>/dev/null' 2>/dev/null)
case "$jh_out" in
  JH=/*) ok "a stale RJAVA falls back to the JDK that is actually there" ;;
  *) no "a stale RJAVA falls back to the JDK that is actually there" "got '$jh_out'" ;;
esac
jh_out=$(RJAVA=/nonexistent/jdk MAC_HOST=m MAC_FQDN=m.local APP_ID=x MAESTRO_DRIVE_CONF=/dev/null bash -c \
  '. '"$REPO"'/bin/lib.sh 2>/dev/null; sh -c "$LOCAL_ENV
true" 2>&1 >/dev/null')
case "$jh_out" in
  *"records RJAVA=/nonexistent/jdk"*) ok "and says which recorded path is gone, rather than failing quietly" ;;
  *) no "and says which recorded path is gone, rather than failing quietly" "said: $jh_out" ;;
esac

# Maestro's own directory is the same class of question as the JDK's, and was
# found the same way — by it not being there. This machine keeps Maestro under
# /mnt/sda, exported from ~/.bashrc, which no non-interactive shell reads
# (item 96, measured).
wi_out=$(HOME="$REAL_HOME" sh "$REPO/remote/whereis.sh" maestro 2>/dev/null); wi_rc=$?
if [ "$wi_rc" = 0 ]; then
  [ -x "$wi_out/maestro" ] \
    && ok "whereis.sh finds maestro's directory by asking the login shell" \
    || no "whereis.sh finds maestro's directory by asking the login shell" "no maestro under '$wi_out'"
else
  echo "  skip  whereis.sh finds maestro — this machine has none"
fi
wi_out=$(sh "$REPO/remote/whereis.sh" definitely-not-a-real-binary 2>/dev/null); wi_rc=$?
{ [ "$wi_rc" != 0 ] && [ -z "$wi_out" ]; } \
  && ok "and exits 1 with nothing when there is no such executable" \
  || no "and exits 1 with nothing when there is no such executable" "rc=$wi_rc out='$wi_out'"

wi_out=$(RMAESTRO=/opt/m/bin MAC_HOST=m MAC_FQDN=m.local APP_ID=x MAESTRO_DRIVE_CONF=/dev/null bash -c \
  ". $REPO/bin/lib.sh 2>/dev/null; printf %s \"\$REMOTE_ENV\"" 2>/dev/null)
case "$wi_out" in
  *".maestro/bin:/opt/m/bin"*) ok "a recorded RMAESTRO is appended to PATH, not substituted for the default" ;;
  *) no "a recorded RMAESTRO is appended to PATH, not substituted for the default" "got: $(printf '%s' "$wi_out" | head -2 | tr '\n' ' ')" ;;
esac
wi_out=$(MAC_HOST=m MAC_FQDN=m.local APP_ID=x MAESTRO_DRIVE_CONF=/dev/null bash -c \
  ". $REPO/bin/lib.sh 2>/dev/null; printf %s \"\$REMOTE_ENV\"" 2>/dev/null)
case "$wi_out" in
  *'.maestro/bin'*) ok "and a conf without one keeps the default, so an old conf is unchanged" ;;
  *) no "and a conf without one keeps the default, so an old conf is unchanged" "no default in PATH" ;;
esac

# init.sh records it as a finding.
JHI="$TMP/jhinit"; mkdir -p "$JHI"
( cd "$JHI" && PATH="$JH_PATH" MAESTRO_DRIVE_CONF= bash "$REPO/bin/init.sh" --local --platform android \
    --app com.example.app --write >/dev/null 2>&1 )
grep -q '"${RJAVA:=/' "$JHI/.maestro-drive.conf" 2>/dev/null \
  && ok "init.sh --local records the JDK it found as RJAVA" \
  || no "init.sh --local records the JDK it found as RJAVA" "$(grep -n RJAVA "$JHI/.maestro-drive.conf" 2>/dev/null | head -2)"

echo
echo "the bridge helper carries what _ssh carries (item 96, 1.1)"
# One script in, stdin attached, stdout and stderr streamed back separately, the
# real exit status. Those four are what every call site already depends on: half
# of them read output line by line, publish.sh tells exit 2 from exit 1, and
# wall.sh pipes into a cat on the far side.
#
# The helper is started here and killed at the end of the block. In use it is
# started outside the sandbox, which is the whole point of it — but the protocol
# is the same either way, and this exercises the protocol.
BR="$TMP/bridge"; mkdir -p "$BR"
sh "$REPO/remote/bridge.sh" "$BR" > "$BR/serve.log" 2>&1 &
BR_PID=$!
timeout 5 sh -c 'until [ -p "$1/control" ]; do :; done' _ "$BR" \
  && ok "the helper comes up and opens its control fifo" \
  || no "the helper comes up and opens its control fifo" "$(cat "$BR/serve.log" 2>/dev/null | head -2)"

# _bridge_call <id> <script> [stdin-text] -- the client half, spelled out here so
# the test exercises the protocol rather than a helper function's idea of it.
_bridge_call() {
  local id=$1 script=$2 input=${3:-}
  printf '%s\n' "$script" > "$BR/$id.cmd"
  printf '%s' "$input" > "$BR/$id.in"
  echo 20 > "$BR/$id.tmo"
  rm -f "$BR/$id.out" "$BR/$id.err" "$BR/$id.rc"
  mkfifo "$BR/$id.out" "$BR/$id.err"
  cat "$BR/$id.err" > "$BR/$id.errtext" &
  echo "$id" > "$BR/control"
  cat "$BR/$id.out"
  timeout 5 sh -c 'until [ -f "$1" ]; do :; done' _ "$BR/$id.rc"
}

brout=$(_bridge_call one 'echo out-line; echo err-line >&2; exit 7')
brrc=$(cat "$BR/one.rc" 2>/dev/null)
[ "$brout" = "out-line" ] \
  && ok "stdout comes back, and only stdout" \
  || no "stdout comes back, and only stdout" "got '$brout'"
[ "$(cat "$BR/one.errtext" 2>/dev/null)" = "err-line" ] \
  && ok "stderr comes back on its own channel" \
  || no "stderr comes back on its own channel" "got '$(cat "$BR/one.errtext" 2>/dev/null)'"
[ "$brrc" = "7" ] \
  && ok "the exit status is the script's own, not the channel's" \
  || no "the exit status is the script's own, not the channel's" "got '$brrc'"

brout=$(_bridge_call two 'cat' 'piped-in')
[ "$brout" = "piped-in" ] \
  && ok "stdin is forwarded — wall.sh label pipes into a cat on the far side" \
  || no "stdin is forwarded — wall.sh label pipes into a cat on the far side" "got '$brout'"

brout=$(_bridge_call three 'echo first; echo second')
[ "$(printf '%s' "$brout" | tr "\n" " ")" = "first second" ] \
  && ok "several lines come back, in order" \
  || no "several lines come back, in order" "got '$brout'"

# Streaming rather than a file read at the end, which lib.sh calls load-bearing:
# journeys read line by line and shot.sh pipes base64 through. The first line
# has to arrive while the script is still running, so this reads one line and
# checks the clock rather than checking the whole output.
printf 'echo first; sleep 2; echo second\n' > "$BR/four.cmd"
: > "$BR/four.in"; echo 20 > "$BR/four.tmo"
rm -f "$BR/four.out" "$BR/four.err"; mkfifo "$BR/four.out" "$BR/four.err"
cat "$BR/four.err" >/dev/null &
echo four > "$BR/control"
br_t0=$(date +%s)
br_first=$(timeout 10 head -1 < "$BR/four.out")
br_t1=$(date +%s)
{ [ "$br_first" = "first" ] && [ $((br_t1 - br_t0)) -lt 2 ]; } \
  && ok "the first line arrives before the script has finished" \
  || no "the first line arrives before the script has finished" \
       "got '$br_first' after $((br_t1 - br_t0))s"

# Every script it runs is in the log, which is what makes it auditable.
grep -q 'echo out-line' "$BR/log" 2>/dev/null \
  && ok "every script is appended to the log" \
  || no "every script is appended to the log" "not in $BR/log"

# A directory owned by somebody else is a door somebody else propped open.
brout=$(sh "$REPO/remote/bridge.sh" /tmp 2>&1); brrc=$?
{ [ "$brrc" != 0 ] && grep -q 'owned by' <<< "$brout"; } \
  && ok "it refuses a directory that is not ours" \
  || no "it refuses a directory that is not ours" "rc=$brrc: $brout"

kill $BR_PID 2>/dev/null
wait $BR_PID 2>/dev/null

echo
echo "_ssh over the bridge, and one payload for all three (item 96, 1.2)"
# The message every transport sends is the same three parts — the environment,
# a cd into the checkout, the caller's script. It was written out twice; a third
# copy is how transports drift, so it is assembled once and this asserts the
# three produce identical text.
bx_a=$(MAC_HOST=m MAC_FQDN=m.local APP_ID=x MAESTRO_DRIVE_CONF=/dev/null bash -c \
  '. '"$REPO"'/bin/lib.sh 2>/dev/null; TRANSPORT=local _payload "SCRIPT-BODY"')
bx_b=$(TRANSPORT=bridge APP_ID=x BRIDGE_DIR=/tmp MAESTRO_DRIVE_CONF=/dev/null bash -c \
  '. '"$REPO"'/bin/lib.sh 2>/dev/null; _payload "SCRIPT-BODY"')
[ "$bx_a" = "$bx_b" ] && [ -n "$bx_a" ] \
  && ok "local and bridge assemble byte-identical script text" \
  || no "local and bridge assemble byte-identical script text" "differ"
bx_c=$(MAC_HOST=m MAC_FQDN=m.local APP_ID=x MAESTRO_DRIVE_CONF=/dev/null bash -c \
  '. '"$REPO"'/bin/lib.sh 2>/dev/null; _payload "SCRIPT-BODY"')
case "$bx_c" in
  *"cd '"*"' 2>/dev/null || true"*"SCRIPT-BODY") ok "and ssh's differs only in the environment it prefixes" ;;
  *) no "and ssh's differs only in the environment it prefixes" "got: $(printf '%s' "$bx_c" | tr '\n' '|')" ;;
esac

BR2="$TMP/bridge2"; mkdir -p "$BR2"
sh "$REPO/remote/bridge.sh" "$BR2" > "$BR2/serve.log" 2>&1 &
BR2_PID=$!
timeout 5 sh -c 'until [ -p "$1/control" ]; do :; done' _ "$BR2"

bx_out=$(TRANSPORT=bridge APP_ID=x BRIDGE_DIR="$BR2" MAESTRO_DRIVE_CONF=/dev/null bash -c \
  '. '"$REPO"'/bin/lib.sh 2>/dev/null; _ssh "echo over-the-bridge; echo noise >&2; exit 3"' 2>/dev/null)
bx_rc=$?
[ "$bx_out" = "over-the-bridge" ] \
  && ok "_ssh over the bridge returns stdout, and only stdout" \
  || no "_ssh over the bridge returns stdout, and only stdout" "got '$bx_out'"

bx_rc=$(TRANSPORT=bridge APP_ID=x BRIDGE_DIR="$BR2" MAESTRO_DRIVE_CONF=/dev/null bash -c \
  '. '"$REPO"'/bin/lib.sh 2>/dev/null; _ssh "exit 3" >/dev/null 2>&1; echo $?')
[ "$bx_rc" = "3" ] \
  && ok "and the caller sees the script's own exit status" \
  || no "and the caller sees the script's own exit status" "got '$bx_rc'"

bx_out=$(TRANSPORT=bridge APP_ID=x BRIDGE_DIR="$BR2" MAESTRO_DRIVE_CONF=/dev/null bash -c \
  'echo piped | { . '"$REPO"'/bin/lib.sh 2>/dev/null; _ssh "cat"; }' 2>/dev/null)
[ "$bx_out" = "piped" ] \
  && ok "and stdin reaches the far side" \
  || no "and stdin reaches the far side" "got '$bx_out'"

kill $BR2_PID 2>/dev/null; wait $BR2_PID 2>/dev/null

# A helper that is not running is like a host that is not answering: say so,
# run nothing, and do not retry — half of what goes through _ssh taps a screen.
bx_out=$(TRANSPORT=bridge APP_ID=x BRIDGE_DIR="$TMP/no-such-bridge" MAESTRO_DRIVE_CONF=/dev/null bash -c \
  '. '"$REPO"'/bin/lib.sh 2>/dev/null; _ssh "echo SHOULD-NOT-RUN"' 2>&1); bx_rc=$?
{ [ "$bx_rc" != 0 ] && grep -q 'no bridge helper is serving' <<< "$bx_out" \
  && ! grep -q 'SHOULD-NOT-RUN' <<< "$bx_out"; } \
  && ok "no helper: it says so, runs nothing, and fails" \
  || no "no helper: it says so, runs nothing, and fails" "rc=$bx_rc: $bx_out"

# The conf has to say where the helper serves; there is no sensible default.
bx_out=$(TRANSPORT=bridge APP_ID=x MAESTRO_DRIVE_CONF=/dev/null bash -c \
  '. '"$REPO"'/bin/config.sh' 2>&1); bx_rc=$?
{ [ "$bx_rc" != 0 ] && grep -q 'no BRIDGE_DIR' <<< "$bx_out"; } \
  && ok "a bridge conf without BRIDGE_DIR is refused, and says what to set" \
  || no "a bridge conf without BRIDGE_DIR is refused, and says what to set" "rc=$bx_rc: $(printf '%s' "$bx_out" | head -1)"

bx_out=$(TRANSPORT=carrier-pigeon APP_ID=x MAESTRO_DRIVE_CONF=/dev/null bash -c \
  '. '"$REPO"'/bin/config.sh' 2>&1)
case "$bx_out" in
  *"use ssh, local or bridge"*) ok "an unknown transport is refused, naming the three" ;;
  *) no "an unknown transport is refused, naming the three" "said: $(printf '%s' "$bx_out" | head -1)" ;;
esac

echo
echo "the bridge takes local's answers for files and ssh's for ports (item 96, 1.3)"
# Local versus remote is three questions, and the bridge answers them from two
# different columns: the device host shares this filesystem, and its ports are
# still only reachable the way the Mac's are — the sandbox is in the way.
bv() {  # bv <transport> <expression>
  TRANSPORT=$1 APP_ID=x BRIDGE_DIR=/tmp BRIDGE_HOST=10.0.0.9 MAC_HOST=m MAC_FQDN=m.local \
  MAESTRO_DRIVE_CONF=/dev/null bash -c ". $REPO/bin/lib.sh 2>/dev/null; $2" 2>/dev/null
}
[ "$(bv bridge '_urlhost')" = "10.0.0.9" ] \
  && ok "a bridge URL names the device host, not the loopback" \
  || no "a bridge URL names the device host, not the loopback" "got '$(bv bridge '_urlhost')'"
[ "$(bv bridge 'DRIVER_PORT=22087; DPORT=9101; _driver_base')" = "http://10.0.0.9:9101" ] \
  && ok "and the driver is read through the relay's port, as across ssh" \
  || no "and the driver is read through the relay's port, as across ssh" \
       "got '$(bv bridge 'DRIVER_PORT=22087; DPORT=9101; _driver_base')'"
bv_px=$(TRANSPORT=bridge APP_ID=x BRIDGE_DIR=/tmp BRIDGE_HOST=10.0.0.9 MAESTRO_DRIVE_CONF=/dev/null \
  grpc_proxy=http://proxy:3128 bash -c ". $REPO/bin/lib.sh 2>/dev/null; printf %s \"\$grpc_proxy\"" 2>/dev/null)
[ "$bv_px" = "http://proxy:3128" ] \
  && ok "the proxy stays set — it is still the only route to those ports" \
  || no "the proxy stays set — it is still the only route to those ports" "got '$bv_px'"
[ "$(bv bridge '_macip')" = "10.0.0.9" ] \
  && ok "_macip answers from the conf instead of refusing" \
  || no "_macip answers from the conf instead of refusing" "got '$(bv bridge '_macip')'"
[ "$(bv bridge '_where')" = "this machine" ] \
  && ok "and a message still says the device is on this machine" \
  || no "and a message still says the device is on this machine" "got '$(bv bridge '_where')'"

# $RHELP and $RMODS are the checkout itself, as they are locally: there is one
# filesystem, so there is nothing to push and nowhere else to push it.
bv_h=$(bv bridge 'printf %s "$RHELP"')
case "$bv_h" in
  */remote) ok "the helpers and modules are the checkout, so a push is a copy" ;;
  *) no "the helpers and modules are the checkout, so a push is a copy" "RHELP=$bv_h" ;;
esac
BV="$TMP/bridgefiles"; mkdir -p "$BV"
printf 'original\n' > "$BV/hier.py"
bv_out=$(TRANSPORT=bridge APP_ID=x BRIDGE_DIR=/tmp BRIDGE_HOST=10.0.0.9 MAESTRO_DRIVE_CONF=/dev/null bash -c \
  ". $REPO/bin/lib.sh 2>/dev/null; _push '$BV/hier.py' '$BV/hier.py'; printf 'rc=%s %s' \"\$?\" \"\$(cat '$BV/hier.py')\"" 2>/dev/null)
[ "$bv_out" = "rc=0 original" ] \
  && ok "a push of a file onto itself is a no-op, not an scp" \
  || no "a push of a file onto itself is a no-op, not an scp" "got '$bv_out'"

echo
echo "what a bridge failure means (item 96, 1.4)"
# ssh re-picks a host on 255 and 124 because the command never ran. A timeout on
# a live helper is the command's own, and half of what goes through _ssh taps a
# screen — so it is reported, not retried.
BR3="$TMP/bridge3"; mkdir -p "$BR3"
sh "$REPO/remote/bridge.sh" "$BR3" > "$BR3/serve.log" 2>&1 &
BR3_PID=$!
timeout 5 sh -c 'until [ -p "$1/control" ]; do :; done' _ "$BR3"
bx_rc=$(TRANSPORT=bridge APP_ID=x BRIDGE_DIR="$BR3" BRIDGE_HOST=10.0.0.9 MAESTRO_DRIVE_CONF=/dev/null bash -c \
  ". $REPO/bin/lib.sh 2>/dev/null; TMO=1 _ssh 'sleep 5' >/dev/null 2>&1; echo \$?")
[ "$bx_rc" = "124" ] \
  && ok "a command that outruns \$TMO comes back as 124, from the far side" \
  || no "a command that outruns \$TMO comes back as 124, from the far side" "got '$bx_rc'"
[ "$(grep -c 'sleep 5' "$BR3/log" 2>/dev/null)" = "1" ] \
  && ok "and it is not retried — one invocation in the log, not two" \
  || no "and it is not retried — one invocation in the log, not two" \
       "$(grep -c 'sleep 5' "$BR3/log" 2>/dev/null) invocations"
kill $BR3_PID 2>/dev/null; wait $BR3_PID 2>/dev/null

echo
echo "the bridge server starts a helper and nothing else (item 96, 2.1)"
# The whole point of the verb list is what is NOT in it: no boot, no device, no
# paths. Booting is platform.sh boot, which travels over the bridge like every
# other verb, so an Android answer and an iOS answer never end up in a server.
_mcp() {  # _mcp <json-rpc line>... -- returns the text of the last result
  { printf '%s\n' '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{}}'
    printf '%s\n' "$@"; } | timeout 60 python3 "$REPO/bin/bridge-mcp.py" |
  python3 -c '
import sys, json
last = ""
for line in sys.stdin:
    m = json.loads(line)
    r = m.get("result", {})
    if "content" in r:
        last = r["content"][0]["text"]
    elif "tools" in r:
        t = r["tools"]
        last = "TOOLS %d %s %s" % (
            len(t), t[0]["name"],
            ",".join(sorted(t[0]["inputSchema"]["properties"])))
print(last)'
}

# Each _mcp is a fresh server; CLAUDE_PID makes them one session, as a real
# session's single long-lived server is (item 175).
export CLAUDE_PID=999989
mc_out=$(_mcp '{"jsonrpc":"2.0","id":2,"method":"tools/list"}')
[ "$mc_out" = "TOOLS 1 bridge action" ] \
  && ok "one tool, named bridge, taking one argument and no path" \
  || no "one tool, named bridge, taking one argument and no path" "got '$mc_out'"

mc_out=$(_mcp '{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"bridge","arguments":{"action":"boot"}}}')
case "$mc_out" in
  *"unknown action"*) ok "an action outside the three is refused by name" ;;
  *) no "an action outside the three is refused by name" "said: $mc_out" ;;
esac

# start, drive a script over it, stop — the round trip the server exists for.
mc_out=$(_mcp '{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"bridge","arguments":{"action":"start"}}}')
mc_dir=$(printf '%s' "$mc_out" | sed -n 's/^serving //p' | head -1)
{ [ -n "$mc_dir" ] && [ -p "$mc_dir/control" ]; } \
  && ok "start leaves a helper serving a directory of its own" \
  || no "start leaves a helper serving a directory of its own" "said: $(printf '%s' "$mc_out" | head -2)"
case "$mc_out" in
  *'TRANSPORT:=bridge'*'BRIDGE_DIR:='*) ok "and prints the conf lines that point at it" ;;
  *) no "and prints the conf lines that point at it" "no conf in the reply" ;;
esac

if [ -n "$mc_dir" ]; then
  mc_ran=$(TRANSPORT=bridge APP_ID=x BRIDGE_DIR="$mc_dir" BRIDGE_HOST=10.0.0.9 \
    MAESTRO_DRIVE_CONF=/dev/null bash -c ". $REPO/bin/lib.sh 2>/dev/null; _ssh 'echo through'" 2>/dev/null)
  [ "$mc_ran" = "through" ] \
    && ok "and _ssh runs a script through the helper it started" \
    || no "and _ssh runs a script through the helper it started" "got '$mc_ran'"
fi

mc_out=$(_mcp '{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"bridge","arguments":{"action":"stop"}}}')
case "$mc_out" in
  *"to stop"*) ok "stop tells the helper to stop between requests" ;;
  *) no "stop tells the helper to stop between requests" "said: $mc_out" ;;
esac
mc_out=$(_mcp '{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"bridge","arguments":{"action":"stop"}}}')
case "$mc_out" in
  *"no helper of mine"*) ok "and stopping twice says so rather than pretending" ;;
  *) no "and stopping twice says so rather than pretending" "said: $mc_out" ;;
esac

unset CLAUDE_PID

echo
echo "the helper stops when the session does (item 96, 2.2)"
# A helper that outlives the session that asked for it is a shell channel into
# this machine that nobody is watching — the thing the item's controls are
# about. SessionEnd already takes down the rig; the bridge goes with it.
mc_out=$(CLAUDE_PID=999990 timeout 30 python3 "$REPO/bin/bridge-mcp.py" --status 2>&1)
case "$mc_out" in
  *"no helper"*) ok "the server answers on the command line, for a hook that is not a session" ;;
  *) no "the server answers on the command line, for a hook that is not a session" "said: $mc_out" ;;
esac

# CLAUDE_PID stands in for the Claude process both the server and the hook run
# under; the case after these runs without it, on the parent walk.
mc_out=$(CLAUDE_PID=999991 _mcp '{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"bridge","arguments":{"action":"start"}}}')
mc_dir=$(printf '%s' "$mc_out" | sed -n 's/^serving //p' | head -1)
if [ -n "$mc_dir" ] && [ -p "$mc_dir/control" ]; then
  CLAUDE_PID=999991 TRANSPORT=ssh MAESTRO_DRIVE_CONF=/dev/null timeout 60 bash "$REPO/hooks/rig-down-on-end.sh" >/dev/null 2>&1
  timeout 20 sh -c 'until [ ! -f "$1/pid" ]; do sleep 0.1; done' _ "$mc_dir" \
    && ok "the SessionEnd hook stops it" \
    || no "the SessionEnd hook stops it" "pid file still in $mc_dir"
  # A failed journey stops it too (item 181): the helper runs shell outside the
  # sandbox, and could otherwise delete the session's lock.
  mc_dir2=$(CLAUDE_PID=999989 _mcp '{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"bridge","arguments":{"action":"start"}}}' | sed -n 's/^serving //p' | head -1)
  if [ -n "$mc_dir2" ] && [ -f "$mc_dir2/pid" ]; then
    python3 -c 'import json; print(json.dumps({"session_id":"s-bridge","cwd":"/p","tool_name":"Bash","tool_input":{"command":"driver.sh script a.journey"},"tool_response":{"stdout":"journey: FAILED at /p/a.journey:2 — tapon x","stderr":""}}))' \
      | CLAUDE_PID=999989 MD_LOCK_DIR="$TMP/locks-bridge" MD_FAILED_DIR="$TMP/failed-bridge" bash "$REPO/hooks/journey-lock.sh" post >/dev/null 2>&1
    timeout 20 sh -c 'until [ ! -f "$1/pid" ]; do sleep 0.1; done' _ "$mc_dir2" \
      && ok "a failed journey stops this session's bridge helper (item 181)" \
      || { no "a failed journey stops this session's bridge helper (item 181)" "pid file still in $mc_dir2"
           CLAUDE_PID=999989 timeout 30 python3 "$REPO/bin/bridge-mcp.py" --stop >/dev/null 2>&1; }
  else
    no "a failed journey stops this session's bridge helper (item 181)" "no helper started"
  fi
  # The log stays: what ran on this machine is the record, and a teardown that
  # takes the evidence with it is worse than one that leaves a directory.
  [ -s "$mc_dir/log" ] \
    && ok "and leaves the log behind to be read" \
    || no "and leaves the log behind to be read" "no log in $mc_dir"
else
  no "the SessionEnd hook stops it" "no helper started"
  no "and leaves the log behind to be read" "no helper started"
fi

echo
echo "each session stops only the helper it started (item 175)"
# Every session of the user shares /tmp/claude-<uid>. Until 2.2.0 the record
# was one file there, so one session's SessionEnd stopped another's helper in
# the middle of a 40-minute run, and a second start overwrote the first's.
_start_as() {  # _start_as <owner> -- prints the helper directory
  CLAUDE_PID=$1 _mcp '{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"bridge","arguments":{"action":"start"}}}' |
    sed -n 's/^serving //p' | head -1
}
iso_a=$(_start_as 999992)
iso_b=$(_start_as 999993)
if [ -n "$iso_a" ] && [ -n "$iso_b" ] && [ "$iso_a" != "$iso_b" ] && [ -p "$iso_a/control" ] && [ -p "$iso_b/control" ]; then
  ok "a second session's start gets a helper of its own"
  CLAUDE_PID=999993 TRANSPORT=ssh MAESTRO_DRIVE_CONF=/dev/null timeout 60 bash "$REPO/hooks/rig-down-on-end.sh" >/dev/null 2>&1
  timeout 20 sh -c 'until [ ! -f "$1/pid" ]; do sleep 0.1; done' _ "$iso_b" \
    && ok "the second session's SessionEnd stops the second helper" \
    || no "the second session's SessionEnd stops the second helper" "pid file still in $iso_b"
  iso_st=$(CLAUDE_PID=999992 timeout 30 python3 "$REPO/bin/bridge-mcp.py" --status 2>&1)
  case "$iso_st" in
    "serving $iso_a"*) ok "and the first session's helper is still serving" ;;
    *) no "and the first session's helper is still serving" "status said: $(printf '%s' "$iso_st" | head -1)" ;;
  esac
  iso_ran=$(TRANSPORT=bridge APP_ID=x BRIDGE_DIR="$iso_a" BRIDGE_HOST=10.0.0.9 \
    MAESTRO_DRIVE_CONF=/dev/null bash -c ". $REPO/bin/lib.sh 2>/dev/null; TMO=10 _ssh 'echo still'" 2>/dev/null)
  [ "$iso_ran" = "still" ] \
    && ok "and still runs scripts" \
    || no "and still runs scripts" "got '$iso_ran'"
  iso_none=$(env -u CLAUDE_PID timeout 30 python3 "$REPO/bin/bridge-mcp.py" --stop 2>&1)
  case "$iso_none" in
    *"no helper of mine"*) ok "a --stop that belongs to no session stops nothing" ;;
    *) no "a --stop that belongs to no session stops nothing" "said: $iso_none" ;;
  esac
  # A record under one name whose helper names another owner is not that owner's.
  cp "$(dirname "$iso_a")/.maestro-bridge.999992" "$(dirname "$iso_a")/.maestro-bridge.999994" 2>/dev/null
  iso_fake=$(timeout 30 python3 "$REPO/bin/bridge-mcp.py" --stop --owner 999994 2>&1)
  case "$iso_fake" in
    *"no helper of mine"*) ok "a record copied to another owner does not reach the helper" ;;
    *) no "a record copied to another owner does not reach the helper" "said: $iso_fake" ;;
  esac
  rm -f "$(dirname "$iso_a")/.maestro-bridge.999994"
  [ -f "$iso_a/pid" ] \
    && ok "and after both, the first helper is still up" \
    || no "and after both, the first helper is still up" "pid file gone from $iso_a"
else
  for t in "a second session's start gets a helper of its own" \
           "the second session's SessionEnd stops the second helper" \
           "and the first session's helper is still serving" "and still runs scripts" \
           "a --stop that belongs to no session stops nothing" \
           "a record copied to another owner does not reach the helper" \
           "and after both, the first helper is still up"; do
    no "$t" "helpers: '$iso_a' '$iso_b'"
  done
fi
CLAUDE_PID=999992 timeout 30 python3 "$REPO/bin/bridge-mcp.py" --stop >/dev/null 2>&1

# Without CLAUDE_PID: the server is a direct child of the Claude process, and
# the hook walks up its own parents to it. A shell stands in for Claude, and the
# server runs straight under it — no timeout in between, or timeout would be
# the parent. Its stdin ends after the start call, so it exits by itself.
walk_out=$(env -u CLAUDE_PID REPO="$REPO" TRANSPORT=ssh MAESTRO_DRIVE_CONF=/dev/null bash -c '
  printf "%s\n" "{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"initialize\",\"params\":{}}" \
    "{\"jsonrpc\":\"2.0\",\"id\":2,\"method\":\"tools/call\",\"params\":{\"name\":\"bridge\",\"arguments\":{\"action\":\"start\"}}}" |
    python3 "$REPO/bin/bridge-mcp.py" > "$TMPDIR/walk-start.json"
  d=$(python3 -c "import json,sys; t=[json.loads(x) for x in open(sys.argv[1])][-1][\"result\"][\"content\"][0][\"text\"]; print(t.splitlines()[0][8:])" "$TMPDIR/walk-start.json")
  echo "dir $d"
  echo "self $$"
  echo "found $(timeout 10 python3 "$REPO/bin/bridge-mcp.py" --owner)"
  timeout 60 bash "$REPO/hooks/rig-down-on-end.sh" >/dev/null 2>&1
  timeout 20 sh -c "until [ ! -f \"\$1/pid\" ]; do sleep 0.1; done" _ "$d" && echo stopped
' 2>&1)
walk_self=$(printf '%s\n' "$walk_out" | sed -n 's/^self //p')
case "$walk_out" in
  *"found $walk_self"*) ok "without CLAUDE_PID, the hook finds the server's owner among its own parents" ;;
  *) no "without CLAUDE_PID, the hook finds the server's owner among its own parents" "$(printf '%s' "$walk_out" | tr '\n' ' ')" ;;
esac
case "$walk_out" in
  *stopped*) ok "and stops that helper" ;;
  *) no "and stops that helper" "$(printf '%s' "$walk_out" | tr '\n' ' ')" ;;
esac

# The order matters: under the bridge, `rig down` travels through the helper.
grep -n 'DRIVERS" rig down' "$REPO/hooks/rig-down-on-end.sh" | head -1 | cut -d: -f1 > "$TMP/rigline"
grep -n 'BRIDGE_MCP" --stop' "$REPO/hooks/rig-down-on-end.sh" | head -1 | cut -d: -f1 > "$TMP/bridgeline"
[ "$(cat "$TMP/rigline")" -lt "$(cat "$TMP/bridgeline")" ] 2>/dev/null \
  && ok "and takes the rig down first, since the rig travels through it" \
  || no "and takes the rig down first, since the rig travels through it" "wrong order in the hook"

echo
echo "the wall: MJPEG framing and the booted-device list (items 64, 65)"
# The two pieces of remote/wall.py that are pure logic. Everything else in it
# needs a Mac and a simulator, so it is exercised by running it, not here.
wall_out=$(python3 - "$REPO/remote/wall.py" <<'PYEOF'
import importlib.util, json, sys
spec = importlib.util.spec_from_file_location("wall", sys.argv[1])
w = importlib.util.module_from_spec(spec); spec.loader.exec_module(w)

def check(name, fn):
    """One case. An exception fails THIS case and nothing else.

    The whole block is one python run printing a named result per line, which
    the shell loop below then checks by name. Without this, a raise part-way
    through prints nothing for every later name and the loop reports them all
    as failures of their own — which is how one date-sensitive assertion was
    read as ten broken behaviours (item 86).
    """
    try:
        print(name, fn())
    except Exception as exc:
        print(name, "False", "%s: %s" % (type(exc).__name__, exc))


def part(body):
    return b"--NextFrame\r\nContent-Type:image/jpeg\r\n\r\n" + body + b"\r\n"

# a frame is only complete once the NEXT boundary has arrived
frames, rest = w.split_frames(part(b"AAA") + b"--NextFrame\r\nContent-Type:image/jpeg\r\n\r\nBB")
check("one-complete", lambda: frames == [b"AAA"])
check("partial-kept", lambda: rest.startswith(b"--NextFrame") and rest.endswith(b"BB"))

# several in one read
frames, rest = w.split_frames(part(b"1") + part(b"22") + part(b"333") + b"--NextFrame\r\nContent-Type:image/jpeg\r\n\r\n")
check("three", lambda: frames == [b"1", b"22", b"333"])

# a boundary split across two reads must not lose the frame
buf = part(b"XY") + b"--Next"
frames, buf = w.split_frames(buf)
check("split-boundary-waits", lambda: frames == [])
frames, buf = w.split_frames(buf + b"Frame\r\nContent-Type:image/jpeg\r\n\r\n")
check("split-boundary-then-emits", lambda: frames == [b"XY"])

# nothing at all, and rubbish, are both survivable
check("empty", lambda: w.split_frames(b"") == ([], b""))
check("rubbish", lambda: w.split_frames(b"not multipart at all") == ([], b"not multipart at all"))

# The platform runner filters and sorts; the wall reads four tab-separated
# columns and keeps two. The runtime is the fourth and exists only so that two
# iPhone 16s on different iOS versions sort with their own kind.
rows = "\t".join(("A" * 36, "Booted", "iPhone 8", "iOS-15-5")) + "\n" + \
       "\t".join(("B" * 36, "Booted", "iPhone 16", "iOS-18-6")) + "\n"
got = w.parse_booted(rows)
check("booted-only", lambda: [n for _, n in got] == ["iPhone 8", "iPhone 16"])
check("empty-rows", lambda: w.parse_booted("") == [])
check("none-at-all", lambda: w.parse_booted(None) == [])
# The runtime column is optional by contract; the id is not. A row without one
# is skipped rather than guessed at.
check("short-row", lambda: w.parse_booted("X\tBooted\tiPhone X\n\tBooted\tno id\nrubbish\n")
      == [("X", "iPhone X")])

# labels: written by whoever drives, read by the wall, never posted to it
import os, tempfile, time
w.LABELS = tempfile.mkdtemp()
lab = w.parse_label("name=Checkout flow, PR 101\ngroup=brandco\n")
check("label-basic", lambda: lab == {"name": "Checkout flow, PR 101", "group": "brandco"})
# a name with an = in it keeps the rest of the line
check("label-equals", lambda: w.parse_label("name=a=b")["name"] == "a=b")
# comments, blanks, unknown keys and junk are all ignored rather than fatal
check("label-junk", lambda: w.parse_label("# c\n\nnope\nGROUP= g \ncolour=red")["group"] == "g")
check("label-none", lambda: w.parse_label("") == {})

udid = "D" * 36
check("label-missing", lambda: w.read_label(udid) == {})
with open(os.path.join(w.LABELS, udid), "w") as fh:
    fh.write("name=Fresh\ngroup=\n")
got = w.read_label(udid)
check("label-read", lambda: got["name"] == "Fresh" and got["stale"] is False and got["age"] < 5)
# a label nobody has touched for an hour is shown as stale rather than expired.
# Day-hiding is suppressed for this one case: it is a separate behaviour with
# its own cases below, and leaving it on means that between midnight and 02:00
# "two hours ago" is yesterday, the label is hidden rather than stale, and the
# case raises instead of failing (item 86).
old_path = os.path.join(w.LABELS, udid)
os.utime(old_path, (time.time() - 7200, time.time() - 7200))
_hide = w.HIDE_FROM_PREVIOUS_DAY
w.HIDE_FROM_PREVIOUS_DAY = False
check("label-stale", lambda: w.read_label(udid)["stale"] is True)
w.HIDE_FROM_PREVIOUS_DAY = _hide
# an empty file is not a label
with open(os.path.join(w.LABELS, "E" * 36), "w") as fh:
    fh.write("")
check("label-empty-file", lambda: w.read_label("E" * 36) == {})

# who wrote it. A label written before `by` existed must still read cleanly,
# so its absence is a blank rather than a missing key.
check("label-by", lambda: w.parse_label("name=N\nby=purple \u00b7 3fa41c7")["by"] == "purple \u00b7 3fa41c7")
check("label-no-by", lambda: "by" not in w.parse_label("name=N\ngroup=G"))

# A name from an earlier CALENDAR DAY is hidden, not merely greyed (item 67
# piece 4). Nothing removes a label at session end, so a device nobody picks up
# again would otherwise keep its name for good — the wall has shown four of those
# at once, none of them working.
import datetime
udid2 = "D" * 36
with open(os.path.join(w.LABELS, udid2), "w") as fh:
    fh.write("name=Yesterday\nby=cyan \u00b7 1111111")
p2 = os.path.join(w.LABELS, udid2)

# 10 minutes old, same day -> shown, and not yet greyed
check("day-today-fresh", lambda: w.read_label(udid2).get("name") == "Yesterday")
check("day-today-not-stale", lambda: w.read_label(udid2)["stale"] is False)

# 3 hours old but STILL TODAY -> shown, greyed. A long-running session must not
# lose its name just for going quiet.
now = time.time()
same_day_3h = now - 3 * 3600
if time.localtime(same_day_3h).tm_yday == time.localtime(now).tm_yday:
    os.utime(p2, (same_day_3h, same_day_3h))
    check("day-today-old-kept", lambda: w.read_label(udid2).get("name") == "Yesterday")
    check("day-today-old-greyed", lambda: w.read_label(udid2)["stale"] is True)
else:
    # run started within 3h of midnight; the case is covered by the next one
    check("day-today-old-kept", lambda: True)
    check("day-today-old-greyed", lambda: True)

# yesterday, whatever the hour -> hidden entirely
y = datetime.datetime.now() - datetime.timedelta(days=1)
ts = y.timestamp()
os.utime(p2, (ts, ts))
check("day-yesterday-hidden", lambda: w.read_label(udid2) == {})

# and a name only 10 hours old is still hidden if it crossed midnight, which is
# the whole point of doing this by day rather than by hours
midnight = datetime.datetime.now().replace(hour=0, minute=0, second=0, microsecond=0)
late = (midnight - datetime.timedelta(hours=1)).timestamp()
os.utime(p2, (late, late))
check("day-crossed-midnight-hidden", lambda: w.read_label(udid2) == {})
PYEOF
)
for line in one-complete partial-kept three split-boundary-waits split-boundary-then-emits empty rubbish booted-only empty-rows none-at-all short-row label-basic label-equals label-junk label-none label-missing label-read label-stale label-empty-file label-by label-no-by day-today-fresh day-today-not-stale day-today-old-kept day-today-old-greyed day-yesterday-hidden day-crossed-midnight-hidden; do
  case "$wall_out" in
    *"$line True"*) ok "wall.py: $line" ;;
    *)              no "wall.py: $line" "$(printf '%s' "$wall_out" | grep "^$line " || echo 'no result')" ;;
  esac
done

echo "reading a list off the screen (item 72)"
rows_ipad=$($R "." $IPAD --rows < "$FIX/ipad-landscape-keyboard-up.json" 2>/dev/null)

# draw order, not walk order: every y must be >= the one before it
echo "$rows_ipad" | sed 1d | awk '{split($3,f,","); print f[2]+0}' \
  | awk 'NR>1 && $1 < prev { bad=1 } { prev=$1 } END { exit bad?1:0 }' \
  && ok "rows: draw order, top to bottom" \
  || no "rows: draw order, top to bottom" "a y went backwards"

# the count line is the first line and agrees with the rows printed
n=$(echo "$rows_ipad" | sed -n '1s/^n=//p')
printed=$(echo "$rows_ipad" | sed 1d | grep -c .)
[ -n "$n" ] && [ "$n" = "$printed" ] \
  && ok "rows: n= agrees with the rows printed" \
  || no "rows: n= agrees with the rows printed" "n=$n, printed=$printed"

# an empty list is a result, not an error — this is the case a watcher needs,
# because a list that has emptied IS the finding
empty=$($R "ZZZ-NOTHING-MATCHES-THIS" $IPAD --rows < "$FIX/ipad-landscape-keyboard-up.json" 2>/dev/null)
rc=$?
[ "$rc" = 0 ] && [ "$empty" = "n=0" ] \
  && ok "rows: no match exits 0 with n=0" \
  || no "rows: no match exits 0 with n=0" "rc=$rc out='$empty'"

# ... whereas every other mode still treats no match as an error
$R "ZZZ-NOTHING-MATCHES-THIS" $IPAD --point < "$FIX/ipad-landscape-keyboard-up.json" >/dev/null 2>&1
[ "$?" = 3 ] && ok "rows: --point still fails on no match" \
              || no "rows: --point still fails on no match" "expected rc 3"

# the keyboard fixture has nodes under the keyboard, so kbd must appear, and
# every visibility token must be one of the four
echo "$rows_ipad" | sed 1d | drain_grep -q " kbd " \
  && ok "rows: nodes under the keyboard are marked kbd" \
  || no "rows: nodes under the keyboard are marked kbd" "no kbd token"
bad_tok=$(echo "$rows_ipad" | sed 1d | awk '{print $2}' | grep -vE '^(vis|off|kbd|zero)$' | head -1)
[ -z "$bad_tok" ] && ok "rows: visibility tokens are vis/off/kbd/zero" \
                  || no "rows: visibility tokens are vis/off/kbd/zero" "saw '$bad_tok'"

# --json parses, is an array, and carries the same count
json=$($R "." $IPAD --rows --json < "$FIX/ipad-landscape-keyboard-up.json" 2>/dev/null)
echo "$json" | python3 -c '
import json,sys
d=json.load(sys.stdin)
assert isinstance(d,list) and d, "not a non-empty list"
assert set(d[0]) == {"i","text","vis","frame","centre","enabled"}, d[0].keys()
assert [m["i"] for m in d] == list(range(len(d))), "indices not contiguous"
' 2>/dev/null && ok "rows: --json shape" || no "rows: --json shape" "bad or unparseable JSON"
[ "$(echo "$json" | python3 -c 'import json,sys; print(len(json.load(sys.stdin)))' 2>/dev/null)" = "$n" ] \
  && ok "rows: --json count matches the text mode" \
  || no "rows: --json count matches the text mode" "differs from n=$n"

echo "a detached helper finds the project conf (item 71)"
cdir="$TMP/conf71"; mkdir -p "$cdir/proj/deep/er" "$cdir/ld" "$cdir/ld-empty" "$cdir/home"
cat > "$cdir/proj/.maestro-drive.conf" <<'CONF'
: "${MAC_HOST:=mac-test}"
: "${MAC_FQDN:=test.local}"
: "${APP_ID:=com.example.item71}"
CONF

# found by walking up from $PWD, as it always was — and remembered
got=$(cd "$cdir/proj/deep/er" && HOME="$cdir/home" LDIR="$cdir/ld" \
      bash -c '. "'"$REPO"'/bin/config.sh" && echo "$APP_ID"' 2>/dev/null)
[ "$got" = "com.example.item71" ] && ok "conf: upward search still works" \
                                  || no "conf: upward search still works" "got '$got'"
[ "$(cat "$cdir/ld/conf-path" 2>/dev/null)" = "$cdir/proj/.maestro-drive.conf" ] \
  && ok "conf: a step-2 find is remembered in \$LDIR" \
  || no "conf: a step-2 find is remembered in \$LDIR" "cache holds '$(cat "$cdir/ld/conf-path" 2>/dev/null)'"

# the case this exists for: started detached, nowhere near the project
got=$(cd / && HOME="$cdir/home" LDIR="$cdir/ld" \
      bash -c '. "'"$REPO"'/bin/config.sh" && echo "$APP_ID"' 2>/dev/null)
[ "$got" = "com.example.item71" ] && ok "conf: a detached cwd falls back to the cache" \
                                  || no "conf: a detached cwd falls back to the cache" "got '$got'"

# with no cache it must still refuse, and say why a detached process fails
out=$(cd / && HOME="$cdir/home" LDIR="$cdir/ld-empty" \
      bash -c '. "'"$REPO"'/bin/config.sh"' 2>&1)
case "$out" in
  *"not configured for this project"*) ok "conf: no cache still refuses" ;;
  *) no "conf: no cache still refuses" "did not refuse" ;;
esac
case "$out" in
  *"started detached"*) ok "conf: the refusal names the detached case" ;;
  *) no "conf: the refusal names the detached case" "no detached hint in the message" ;;
esac

# a cached path that has since gone must not be trusted
rm -f "$cdir/proj/.maestro-drive.conf"
out=$(cd / && HOME="$cdir/home" LDIR="$cdir/ld" \
      bash -c '. "'"$REPO"'/bin/config.sh"' 2>&1)
case "$out" in
  *"not configured for this project"*) ok "conf: a stale cache entry is not trusted" ;;
  *) no "conf: a stale cache entry is not trusted" "accepted a conf that no longer exists" ;;
esac

echo "the swipe route is swipeV2, not swipe (item 69)"
# All three call sites — the CLI verb, the journey verb and _scrollto — must
# post swipeV2. /swipe answers 200 and does nothing, so a leftover here is a
# scroll that silently moves nothing and reports success.
[ "$(grep -c '_post swipeV2 ' "$REPO/bin/driver.sh")" = 3 ] \
  && ok "swipe: all three call sites post swipeV2" \
  || no "swipe: all three call sites post swipeV2" "found $(grep -c '_post swipeV2 ' "$REPO/bin/driver.sh")"
grep -q '_post swipe ' "$REPO/bin/driver.sh" \
  && no "swipe: no call site posts the dead /swipe route" "a bare '_post swipe' remains" \
  || ok "swipe: no call site posts the dead /swipe route"
grep -q 'swipeV2' "$REPO/reference/driver-api.md" \
  && ok "swipe: driver-api.md documents swipeV2" \
  || no "swipe: driver-api.md documents swipeV2" "reference still says swipe works"

echo "device.sh driver-build finds the signing identity and profile itself (item 163)"
SP="$TMP/sign163"; mkdir -p "$SP"; SPY="$REPO/runners/ios-device/driver/signing.py"
python3 - "$SP" <<'PY'
import datetime, hashlib, plistlib, sys
d = sys.argv[1]
cert, other = b"cert-der-A", b"cert-der-B"
now = datetime.datetime.now(datetime.timezone.utc)
def prof(n, appid="TEAM.*", dev=True, exp=365, devices=("00008030-001858493C91402E",), certs=(cert,)):
    plistlib.dump({"Name": n, "Entitlements": {"application-identifier": appid, "get-task-allow": dev},
                   "ExpirationDate": (now + datetime.timedelta(days=exp)).replace(tzinfo=None),
                   "ProvisionedDevices": list(devices), "DeveloperCertificates": list(certs)},
                  open("%s/%s.plist" % (d, n), "wb"))
prof("good"); prof("good-later", exp=700); prof("app-only", appid="TEAM.com.x.app")
prof("distribution", dev=False); prof("expired", exp=-1); prof("other-phone", devices=("OTHER",))
prof("other-cert", certs=(other,))
open(d + "/ids", "w").write('  1) %s "Apple Development: Jo Bloggs (ABCDE12345)"\n     1 valid identities found\n'
                            % hashlib.sha1(cert).hexdigest().upper())
open(d + "/noids", "w").write("     0 valid identities found\n")
print(hashlib.sha1(cert).hexdigest().upper())
PY
H=$(python3 -c 'import hashlib;print(hashlib.sha1(b"cert-der-A").hexdigest().upper())')
PH=00008030-001858493C91402E
pp() { local a=(); for n in "$@"; do a+=("/p/$n.mobileprovision=$SP/$n.plist"); done; printf '%s\n' "${a[@]}"; }
mapfile -t all < <(pp good good-later app-only distribution expired other-phone other-cert)
out=$(python3 "$SPY" pick $PH "$SP/ids" "${all[@]}" 2>&1); rc=$?
[ "$rc" = 0 ] && [ "$out" = "$H	Apple Development: Jo Bloggs (ABCDE12345)	/p/good-later.mobileprovision" ] \
  && ok "picks the identity by SHA-1 and the qualifying profile that expires last" \
  || no "picks the identity by SHA-1 and the qualifying profile that expires last" "rc=$rc: $out"
mapfile -t bad < <(pp app-only distribution expired other-phone other-cert)
out=$(python3 "$SPY" pick $PH "$SP/ids" "${bad[@]}" 2>&1); rc=$?
{ [ "$rc" = 1 ] && grep -q "no provisioning profile can sign the driver for $PH" <<< "$out" \
  && grep -q 'app-only: not a wildcard' <<< "$out" && grep -q 'distribution: not a development profile' <<< "$out" \
  && grep -q 'expired: expired' <<< "$out" && grep -q "other-phone: does not list $PH" <<< "$out" \
  && grep -q 'other-cert: no identity in the keychain holds its certificate' <<< "$out"; } \
  && ok "refuses by name, saying why each profile does not qualify" \
  || no "refuses by name, saying why each profile does not qualify" "rc=$rc: $out"
out=$(python3 "$SPY" pick $PH "$SP/noids" "${all[@]}" 2>&1); rc=$?
{ [ "$rc" = 1 ] && grep -q 'no valid code-signing identity' <<< "$out"; } \
  && ok "refuses when the keychain has no signing identity" || no "refuses when the keychain has no signing identity" "rc=$rc: $out"
out=$(python3 "$SPY" pick $PH "$SP/ids" 2>&1); rc=$?
{ [ "$rc" = 1 ] && grep -q 'none found in' <<< "$out"; } \
  && ok "refuses when no profile is installed, naming both folders" || no "refuses when no profile is installed, naming both folders" "rc=$rc: $out"
grep -q 'bin/device.sh driver-build' "$REPO/runners/ios-device/deviceup.sh" \
  && ! grep -q 'echo .*driver/sign.sh' "$REPO/runners/ios-device/deviceup.sh" \
  && ok "deviceup.sh's notes name device.sh driver-build, not the hand steps" \
  || no "deviceup.sh's notes name device.sh driver-build, not the hand steps" "$(grep -n 'driver/' "$REPO/runners/ios-device/deviceup.sh")"

echo "driver/build.sh applies every patch beside it, the tree's foreground fallback included (item 200)"
# The fixture is the two upstream files the patches touch; the source dir exists,
# so build.sh clones nothing, and xcodebuild is a stub that only records its call.
DB="$TMP/drvbuild200"; mkdir -p "$DB/work" "$DB/bin"
cp -R "$FIX/maestro-driver-2.12.1" "$DB/work/src-2.12.1"
rm -f "$DB/work/src-2.12.1/LICENSE" "$DB/work/src-2.12.1/README.md"
( cd "$DB/work/src-2.12.1" && git init -q && git add -A && git -c user.name=t -c user.email=t@t commit -qm upstream )
printf '#!/bin/sh\necho xcodebuild >> "%s/calls"\nexit 0\n' "$DB" > "$DB/bin/xcodebuild"; chmod +x "$DB/bin/xcodebuild"
VH="$DB/work/src-2.12.1/maestro-ios-xctest-runner/maestro-driver-iosUITests/Routes/Handlers/ViewHierarchyHandler.swift"
SV="$DB/work/src-2.12.1/maestro-ios-xctest-runner/maestro-driver-iosUITests/Routes/XCTestHTTPServer.swift"
out=$(PATH="$DB/bin:$PATH" bash "$REPO/runners/ios-device/driver/build.sh" 2.12.1 "$DB/work" 2>&1); rc=$?
{ grep -q 'let foregroundApp = requestedForegroundApp(requestBody.appIds) ?? RunningApp.getForegroundApp()' "$VH" \
  && grep -q 'guard !appId.isEmpty, appId != RunningApp.springboardBundleId else { return nil }' "$VH"; } \
  && ok "the tree route takes a requested app in front before activeAppsInfo, which goes stale under lldb" \
  || no "the tree route takes a requested app in front before activeAppsInfo, which goes stale under lldb" "rc=$rc: $out"
grep -q 'environment\["BIND"\]' "$SV" && ok "the bind-address patch is applied with it" \
  || no "the bind-address patch is applied with it" "rc=$rc: $out"
[ "$(grep -c 'xcodebuild' "$DB/calls" 2>/dev/null)" = 1 ] && ok "the build runs once both are applied" \
  || no "the build runs once both are applied" "rc=$rc: $out"
out=$(PATH="$DB/bin:$PATH" bash "$REPO/runners/ios-device/driver/build.sh" 2.12.1 "$DB/work" 2>&1); rc=$?
[ "$(grep -c 'requestedForegroundApp(requestBody.appIds)' "$VH")" = 1 ] && [ "$(grep -c 'xcodebuild' "$DB/calls")" = 2 ] \
  && ok "a second build over the patched source applies nothing twice and builds" \
  || no "a second build over the patched source applies nothing twice and builds" "rc=$rc: $out"
# A source left patched by an older version of a patch (item 200's first
# version was replaced) is reset to the tag, so the new version applies.
( cd "$DB/work/src-2.12.1" && sed -i 's/requestedForegroundApp(requestBody.appIds) ?? RunningApp.getForegroundApp()/RunningApp.getForegroundApp() ?? requestedForegroundApp(requestBody.appIds)/' \
  maestro-ios-xctest-runner/maestro-driver-iosUITests/Routes/Handlers/ViewHierarchyHandler.swift )
out=$(PATH="$DB/bin:$PATH" bash "$REPO/runners/ios-device/driver/build.sh" 2.12.1 "$DB/work" 2>&1); rc=$?
{ [ "$rc" = 0 ] && grep -q 'let foregroundApp = requestedForegroundApp(requestBody.appIds) ?? RunningApp.getForegroundApp()' "$VH" \
  && [ "$(grep -c 'xcodebuild' "$DB/calls")" = 3 ]; } \
  && ok "a source patched by an older version of a patch is reset to the tag and patched again" \
  || no "a source patched by an older version of a patch is reset to the tag and patched again" "rc=$rc: $out"
( cd "$DB/work/src-2.12.1" && git checkout -q -- . && sed -i 's/let foregroundApp = RunningApp.getForegroundApp()/let foregroundApp = RunningApp.moved()/' \
  maestro-ios-xctest-runner/maestro-driver-iosUITests/Routes/Handlers/ViewHierarchyHandler.swift \
  && git -c user.name=t -c user.email=t@t commit -qam 'upstream moves the line' )
out=$(PATH="$DB/bin:$PATH" bash "$REPO/runners/ios-device/driver/build.sh" 2.12.1 "$DB/work" 2>&1); rc=$?
{ [ "$rc" = 1 ] && grep -q 'foreground-appids.patch does not apply to cli-2.12.1' <<< "$out" \
  && [ "$(grep -c 'xcodebuild' "$DB/calls")" = 3 ]; } \
  && ok "a patch that no longer applies stops the build, naming the patch" \
  || no "a patch that no longer applies stops the build, naming the patch" "rc=$rc: $out"

echo "scrollto finds a pattern several nodes match (item 166)"
# scrollto asked _resolve for a single point, which refuses a pattern several
# nodes match, so with four size chips on screen it swiped past them and said
# "not found after 20 swipes". Any visible match is found.
ST="$TMP/st166"; mkdir -p "$ST"
{ echo 'HERE='"$REPO"'/bin; APP_ID=x; _appids="\"appIds\":[]"'
  echo '_ensure_screen(){ SCREEN_W=402; SCREEN_H=874; }'
  echo '_hier(){ cat "'"$FIX"'/pdp-size-chips.json"; }'
  echo '_post(){ echo "$1" >> "'"$ST"'/posts"; }'
  echo '_settle(){ :; }'
  sed -n '/^_resolve() {/,/^}/p' "$REPO/bin/driver.sh"
  sed -n '/^_scrollto() {/,/^}/p' "$REPO/bin/driver.sh"; } > "$ST/h.sh"
out=$(bash -c '. "$1"; _scrollto "^[0-9]+ / [0-9]+\$" down 3' _ "$ST/h.sh" 2>&1); rc=$?
{ [ "$rc" = 0 ] && [ ! -s "$ST/posts" ]; } \
  && ok "scrollto finds four matching size chips on screen without swiping" \
  || no "scrollto finds four matching size chips on screen without swiping" "rc=$rc swipes=$(wc -l < "$ST/posts" 2>/dev/null): $out"
rm -f "$ST/posts"
out=$(bash -c '. "$1"; _scrollto "^ABSENT\$" down 3' _ "$ST/h.sh" 2>&1); rc=$?
{ [ "$rc" = 1 ] && [ "$(wc -l < "$ST/posts")" = 3 ] && grep -q 'not found after 3 swipes' <<< "$out"; } \
  && ok "scrollto still swipes to its limit and says so when nothing matches" \
  || no "scrollto still swipes to its limit and says so when nothing matches" "rc=$rc: $out"

echo "watching a list change (item 70)"
W="$TMP/watch"; mkdir -p "$W"
# A stub row source: a different sample per call, with a failed read in the
# middle. Nothing here touches a device.
cat > "$W/stub.sh" <<'STUB'
#!/bin/bash
n=$(cat "$1" 2>/dev/null || echo 0); echo $((n+1)) > "$1"
case $n in
  0|1) echo '[{"i":0,"text":"A","vis":"vis"},{"i":1,"text":"B","vis":"vis"},{"i":2,"text":"C","vis":"vis"}]' ;;
  2)   echo "driver gone" >&2; exit 1 ;;
  3)   echo '[{"i":0,"text":"A","vis":"vis"},{"i":1,"text":"B","vis":"vis"},{"i":2,"text":"C","vis":"vis"}]' ;;
  4)   echo '[{"i":0,"text":"A","vis":"vis"},{"i":1,"text":"D","vis":"vis"}]' ;;
  *)   echo '[]' ;;
esac
STUB
chmod +x "$W/stub.sh"; echo 0 > "$W/n"
wout=$(python3 "$REPO/bin/watch.py" --rows-cmd "$W/stub.sh $W/n" --interval 0.05 \
         --cycles 6 --log "$W/log" --claim-file "$W/claim" --stop-file "$W/stop" 2>&1)

grep -q "ERR  rows rc=1 driver gone" <<< "$wout" \
  && ok "watch: a failed read logs ERR" \
  || no "watch: a failed read logs ERR" "no ERR line"

# The one that matters: the sample after an ERR is identical to the one before
# it, so if the ERR had overwritten the baseline there would be a false CHANGE.
[ "$(echo "$wout" | grep -c '>>> CHANGE')" = 2 ] \
  && ok "watch: an ERR does not become a change" \
  || no "watch: an ERR does not become a change" "$(echo "$wout" | grep -c '>>> CHANGE') changes, expected 2"

grep -q "added=\['D'\] removed=\['B', 'C'\]" <<< "$wout" \
  && ok "watch: names what arrived and what left" \
  || no "watch: names what arrived and what left" "$(echo "$wout" | grep '>>> CHANGE' | head -1)"

# a list that has emptied is the finding, so it must be a change with n=0
grep -q "OK n=0" <<< "$wout" && grep -q "removed=\['A', 'D'\]" <<< "$wout" \
  && ok "watch: an emptied list is a change, not silence" \
  || no "watch: an emptied list is a change, not silence" "no n=0 change: $(echo "$wout" | tr '\n' '|')"

# the claim is cleared on a clean exit, so a later call can tell it is over
[ ! -e "$W/claim" ] && ok "watch: the claim is cleared on a clean exit" \
                    || no "watch: the claim is cleared on a clean exit" "claim still there"

# counted, not set-based: four rows reading the same text is a real screen
python3 - "$REPO/bin/watch.py" <<'PYW' >/dev/null 2>&1
import importlib.util, sys
spec = importlib.util.spec_from_file_location("w", sys.argv[1])
w = importlib.util.module_from_spec(spec); spec.loader.exec_module(w)
was = [("S", "vis"), ("S", "off"), ("S", "off")]
now = [("S", "vis"), ("S", "vis"), ("S", "vis"), ("S", "off")]
a, r, m = w.diff(was, now)
assert a == ["S"], ("added", a)
assert r == [], ("removed", r)
assert w.diff(was, was) == ([], [], []), "identical samples differ"
assert w.diff([("A", "vis")], []) == ([], ["A"], []), "emptying not reported"
assert w.diff([("A", "vis")], [("A", "off")]) == ([], [], ["A"]), "visibility change"
PYW
[ "$?" = 0 ] && ok "watch: the diff counts duplicates rather than testing membership" \
             || no "watch: the diff counts duplicates rather than testing membership" "see diff()"

# a stop file ends the run, and a stale one from a previous run does not kill
# the next before it has taken a sample
echo 0 > "$W/n2"; : > "$W/stop2"
wout2=$(python3 "$REPO/bin/watch.py" --rows-cmd "$W/stub.sh $W/n2" --interval 0.05 \
          --cycles 3 --log "$W/log2" --stop-file "$W/stop2" 2>&1)
grep -q "^0001 " <<< "$wout2" \
  && ok "watch: a stale stop file does not kill the next run" \
  || no "watch: a stale stop file does not kill the next run" "took no samples"

echo "the watcher lock survives the PID namespace (item 70)"
# A pid cannot be the lock: every Bash call has its own PID namespace, so a pid
# from one call is meaningless to the next. Liveness is the log's mtime.
grep -q '_WATCH_CLAIM' "$REPO/bin/driver.sh" && ! grep -q '_WATCH_PID' "$REPO/bin/driver.sh" \
  && ok "watch: liveness is a claim plus log mtime, not a pid file" \
  || no "watch: liveness is a claim plus log mtime, not a pid file" "a pid file is still in use"
grep -q 'kill -0' "$REPO/bin/driver.sh" \
  && no "watch: nothing tests liveness with kill -0" "kill -0 is back in driver.sh" \
  || ok "watch: nothing tests liveness with kill -0"

echo "a device keeps its driver port (item 73)"
# The seam is _port_for alone: live map, remembered map, and what it hands back.
# _ports_remember would go over SSH, so it is stubbed to a file here.
pf(){ # pf <udid> <live-map> <ports-map>
  ( DRIVER_PORT_BASE=22087; REMEMBERED="$TMP/remembered"
    _ports_remember(){ echo "$1 $2" >> "$REMEMBERED"; }
    source <(sed -n '/^_port_for()/,/^}/p' "$REPO/bin/drivers.sh")
    _port_for "$1" "$2" "$3" )
}
: > "$TMP/remembered"

# nothing known yet: the first device takes 22087, the port Maestro insists on
[ "$(pf A "" "")" = 22087 ] && ok "ports: the first device takes 22087" \
                            || no "ports: the first device takes 22087" "got $(pf A "" "")"

# THE CASE THIS ITEM EXISTS FOR. B is remembered on 22088. A's driver has died,
# so 22087 is free — under the old lowest-free rule B would be handed 22087,
# which is exactly how an iPad came back on an iPhone's port.
[ "$(pf B "" "A 22087
B 22088")" = 22088 ] \
  && ok "ports: a device whose driver died comes back on its own port" \
  || no "ports: a device whose driver died comes back on its own port" "got $(pf B "" "A 22087
B 22088")"

# and it must not be handed a port another device is remembered on, even when
# no driver is live on it
[ "$(pf C "" "A 22087
B 22088")" = 22089 ] \
  && ok "ports: a new device skips ports others are remembered on" \
  || no "ports: a new device skips ports others are remembered on" "got $(pf C "" "A 22087
B 22088")"

# nor one a live driver is sitting on
[ "$(pf D "X 22087 111
Y 22088 222" "")" = 22089 ] \
  && ok "ports: a new device skips live drivers" \
  || no "ports: a new device skips live drivers" "got $(pf D "X 22087 111
Y 22088 222" "")"

# a remembered port that something else has actually taken is given up rather
# than fought over — correctness beats stickiness
[ "$(pf E "Z 22087 999" "E 22087")" = 22088 ] \
  && ok "ports: a remembered port that is occupied is given up" \
  || no "ports: a remembered port that is occupied is given up" "got $(pf E "Z 22087 999" "E 22087")"

# a device sitting on its own remembered port keeps it (its own live entry must
# not read as someone else occupying it)
[ "$(pf F "F 22090 777" "F 22090")" = 22090 ] \
  && ok "ports: a device already on its remembered port keeps it" \
  || no "ports: a device already on its remembered port keeps it" "got $(pf F "F 22090 777" "F 22090")"

# every new assignment is written down, so it is the last time that port moves
grep -q "^A 22087$" "$TMP/remembered" && grep -q "^C 22089$" "$TMP/remembered" \
  && ok "ports: a new assignment is remembered" \
  || no "ports: a new assignment is remembered" "$(cat "$TMP/remembered" | tr '\n' ' ')"
# ... and a port that was simply recalled is not rewritten
[ "$(grep -c '^B ' "$TMP/remembered" || true)" = 0 ] \
  && ok "ports: recalling a port does not rewrite it" \
  || no "ports: recalling a port does not rewrite it" "B was written again"

grep -q '_free_port' "$REPO/bin/drivers.sh" \
  && no "ports: the lowest-free allocator is gone" "_free_port is still there" \
  || ok "ports: the lowest-free allocator is gone"

echo "the rig (item 76)"
rigfn(){ ( RDIR=/tmp/maestro-mac
           CLAUDE_SESSION_COLOUR=teal CLAUDE_CODE_SESSION_ID=abcdef1234
           source <(sed -n '/^_label_by()/,/^}/p' "$REPO/bin/lib.sh")
           RIG_OWNED="$RDIR/rig"
           source <(sed -n '/^_rig_devices()/,/^}/p' "$REPO/bin/drivers.sh")
           source <(sed -n '/^_rig_mine()/,/^}/p' "$REPO/bin/drivers.sh")
           "$@" ) }

# devices come from the arguments first
[ "$(rigfn _rig_devices AAA BBB | tr '\n' ' ')" = "AAA BBB " ] \
  && ok "rig: named devices win" || no "rig: named devices win" "got $(rigfn _rig_devices AAA BBB | tr '\n' ' ')"
# then RIG_DEVICES from the conf
[ "$(RIG_DEVICES='CCC DDD' rigfn _rig_devices | tr '\n' ' ')" = "CCC DDD " ] \
  && ok "rig: RIG_DEVICES is the fallback" || no "rig: RIG_DEVICES is the fallback" "wrong"
# and with neither it must refuse rather than pick something
rigfn _rig_devices >/dev/null 2>&1 \
  && no "rig: no devices is a refusal, not a guess" "returned success" \
  || ok "rig: no devices is a refusal, not a guess"

# the claim file is per SESSION, so one session's teardown cannot reach another's
m1=$(rigfn _rig_mine)
m2=$( ( RDIR=/tmp/maestro-mac; CLAUDE_SESSION_COLOUR=rose; CLAUDE_CODE_SESSION_ID=9999999zz
        source <(sed -n '/^_label_by()/,/^}/p' "$REPO/bin/lib.sh")
        RIG_OWNED="$RDIR/rig"
        source <(sed -n '/^_rig_mine()/,/^}/p' "$REPO/bin/drivers.sh")
        _rig_mine ) )
[ -n "$m1" ] && [ "$m1" != "$m2" ] \
  && ok "rig: each session claims into its own file" \
  || no "rig: each session claims into its own file" "$m1 vs $m2"
# and that file name must be safe to put in a shell command
case "$m1" in
  *[!A-Za-z0-9./_-]*) no "rig: the claim path has no shell-unsafe characters" "$m1" ;;
  *) ok "rig: the claim path has no shell-unsafe characters" ;;
esac

# rig down must only ever act on the claim file, never on the booted list
sed -n '/^_rig_down()/,/^}/p' "$REPO/bin/drivers.sh" | drain_grep -q '_rig_claimed' \
  && ok "rig: teardown reads the claim, not the booted list" \
  || no "rig: teardown reads the claim, not the booted list" "no _rig_claimed"
sed -n '/^_rig_down()/,/^}/p' "$REPO/bin/drivers.sh" | drain_grep -q '_booted\|down-all' \
  && no "rig: teardown never walks every booted device" "it reads the booted list" \
  || ok "rig: teardown never walks every booted device"

# boots are serialised and waited out (item 74), so _rig_up must settle in the
# same loop that boots, and start drivers only afterwards
rigup=$(sed -n '/^_rig_up()/,/^}/p' "$REPO/bin/drivers.sh")
grep -q '_rig_settle' <<< "$rigup" && ok "rig: a boot is waited out" \
                                      || no "rig: a boot is waited out" "no _rig_settle"
[ "$(echo "$rigup" | grep -n '_rig_settle' | cut -d: -f1)" -lt "$(echo "$rigup" | grep -n '_up_one' | cut -d: -f1)" ] \
  && ok "rig: every boot settles before any driver starts" \
  || no "rig: every boot settles before any driver starts" "drivers start inside the boot loop"

# a device the rig booted gets its wall label written OVER — the stale-label
# half of item 67. _label_default deliberately never overwrites.
sed -n '/^_rig_rename()/,/^}/p' "$REPO/bin/drivers.sh" | drain_grep -q "_mac label-set " \
  && ok "rig: a booted device is renamed, not merely filled in if blank" \
  || no "rig: a booted device is renamed, not merely filled in if blank" "still conditional"

echo "a wedged simulator answers every tap with success (item 75)"
wcheck(){ ( _WEDGE_SEEN=${1:-0}
        source <(sed -n '/^_wedge_check()/,/^}/p' "$REPO/bin/driver.sh")
        _WEDGE_SEEN=${1:-0}
        _wedge_check "$2" "$3" 2>&1; echo "seen=$_WEDGE_SEEN" ) }
# one identical pair is not enough — a static screen is normal
out=$(wcheck 0 "TREE" "TREE")
case "$out" in *"seen=1"*) ok "wedge: one identical pair only counts it" ;;
               *) no "wedge: one identical pair only counts it" "$out" ;; esac
# two in a row is the signature, and it says what to do
out=$(wcheck 1 "TREE" "TREE")
case "$out" in *"dead touch injection"*) ok "wedge: two in a row warns" ;;
               *) no "wedge: two in a row warns" "$out" ;; esac
case "$out" in *"probe"*) ok "wedge: the warning names the probe" ;;
               *) no "wedge: the warning names the probe" "no probe in message" ;; esac
# a screen that changed resets the count, so an intermittent pair never adds up
out=$(wcheck 1 "TREE" "DIFFERENT")
case "$out" in *"seen=0"*) ok "wedge: a changed screen resets the count" ;;
               *) no "wedge: a changed screen resets the count" "$out" ;; esac
# the probe must refuse to claim a pass it cannot prove
sed -n '/^_probe()/,/^}/p' "$REPO/bin/driver.sh" | drain_grep -q "did not change" \
  && ok "wedge: the probe reports an inconclusive result as inconclusive" \
  || no "wedge: the probe reports an inconclusive result as inconclusive" "claims a pass"

echo "composing journey units without a file (item 77)"
steps=$(printf '%s\n' 'tapon "^A$"; expect "^B$";; settle' | tr ';' '\n' | sed 's/^ *//; s/ *$//' | grep -v '^$')
[ "$(printf '%s\n' "$steps" | wc -l | tr -d ' ')" = 3 ] \
  && ok "steps: ';' splits, blanks and padding are dropped" \
  || no "steps: ';' splits, blanks and padding are dropped" "got: $steps"
grep -q 'script --steps' "$REPO/bin/driver.sh" && grep -q 'steps-XXXXXX.journey' "$REPO/bin/driver.sh" \
  && ok "steps: script --steps exists and builds a throwaway journey" \
  || no "steps: script --steps exists and builds a throwaway journey" "missing"
sed -n '/--steps/,/^            fi/p' "$REPO/bin/driver.sh" | drain_grep -q 'rm -f "\$_tmp_journey"' \
  && ok "steps: the throwaway is removed" \
  || no "steps: the throwaway is removed" "left behind"

echo "the app notes are measured (item 78)"
grep -q 'NOTES_WARN_LINES' "$REPO/bin/preflight.sh" \
  && ok "notes: preflight prints the size against a threshold" \
  || no "notes: preflight prints the size against a threshold" "not measured"
grep -q '  archive)' "$REPO/bin/notes.sh" \
  && ok "notes: there is an archive path" || no "notes: there is an archive path" "missing"
# archive must never move anything on its own — losing a live note is worse
# than a long file
sed -n '/^  archive)/,/^    ;;/p' "$REPO/bin/notes.sh" | drain_grep -qE '^\s*(mv|sed -i|rm) ' \
  && no "notes: archive moves nothing by itself" "it edits the notes" \
  || ok "notes: archive moves nothing by itself"

echo "a journey edit that does not match must be loud (item 83)"
JD="$TMP/jed"; mkdir -p "$JD/maestro/journeys"
cat > "$JD/.maestro-drive.conf" <<'CONF'
: "${MAC_HOST:=mac-test}"
: "${MAC_FQDN:=test.local}"
: "${APP_ID:=com.example.t}"
CONF
mkj(){ printf 'launch\ntapon "^Select Store$"\ntext "${STORE}"\ndismiss\ntapon "^SUBMIT$"\n' \
         > "$JD/maestro/journeys/x.journey"; }
jed(){ ( cd "$JD" && MAESTRO_DRIVE_CONF="$JD/.maestro-drive.conf" \
         bash "$REPO/bin/journey.sh" "$@" 2>&1 ) }

mkj; jed edit x.journey --replace-once 'dismiss' 'settle' >/dev/null 2>&1
grep -q '^settle$' "$JD/maestro/journeys/x.journey" \
  && ok "journey: a matching replace is written" \
  || no "journey: a matching replace is written" "not written"

# THE ITEM. The old idiom rewrote the file unchanged and reported success.
mkj; before=$(cat "$JD/maestro/journeys/x.journey")
# genuinely absent — note 'dismis' would NOT do: it is a substring of 'dismiss'
# and matches, which is correct behaviour and cost this test a false failure
out=$(jed edit x.journey --replace-once 'hideKeyboard' 'settle'); rc=$?
[ "$rc" = 3 ] && ok "journey: a no-match exits non-zero" \
              || no "journey: a no-match exits non-zero" "rc=$rc"
[ "$before" = "$(cat "$JD/maestro/journeys/x.journey")" ] \
  && ok "journey: a no-match writes nothing" || no "journey: a no-match writes nothing" "file changed"
case "$out" in *"did NOT happen"*) ok "journey: a no-match says so plainly" ;;
               *) no "journey: a no-match says so plainly" "$out" ;; esac

# ambiguity is the other silent corruption: replacing the first of several
mkj; out=$(jed edit x.journey --replace-once 'tapon' 'TAPON'); rc=$?
[ "$rc" = 4 ] && ok "journey: an ambiguous match refuses" || no "journey: an ambiguous match refuses" "rc=$rc"
grep -q 'TAPON' "$JD/maestro/journeys/x.journey" \
  && no "journey: an ambiguous match writes nothing" "it replaced one" \
  || ok "journey: an ambiguous match writes nothing"

# the usual cause of a miss is whitespace, so the hint must show it rather than
# print both sides stripped and identical
mkj; out=$(jed edit x.journey --replace-once 'tapon "^SUBMIT$" ' 'x')
case "$out" in *"differ only in whitespace"*) ok "journey: a whitespace-only miss is named as one" ;;
               *) no "journey: a whitespace-only miss is named as one" "$out" ;; esac

mkj; before=$(cat "$JD/maestro/journeys/x.journey")
out=$(jed edit x.journey --replace-once 'launch' 'kill' --dry); rc=$?
[ "$rc" = 0 ] && [ "$before" = "$(cat "$JD/maestro/journeys/x.journey")" ] \
  && ok "journey: --dry shows the diff and writes nothing" \
  || no "journey: --dry shows the diff and writes nothing" "rc=$rc"

# a bare name resolves in the project's journey directory, like driver.sh script
mkj; jed edit x.journey --replace-once 'launch' 'kill' >/dev/null 2>&1
grep -q '^kill$' "$JD/maestro/journeys/x.journey" \
  && ok "journey: a bare name resolves in JOURNEY_DIR" \
  || no "journey: a bare name resolves in JOURNEY_DIR" "not resolved"

echo "rig reap: a boot nobody claims, and only that (item 88)"
# The decision is local, so call the function with the three things it asks the
# Mac for stubbed: who claims what, which drivers are live, and when each device
# was last written to.
reap() { # reap <claimed-udids> <driver-map> <rows> [--shutdown] -> the verdict lines
  # T_ prefixes, because _rig_reap declares `local claimed`, `local map` and
  # `local rows` of its own — and bash scopes dynamically, so a stub reading
  # $claimed from inside the call sees the function's EMPTY local, not this one.
  local T_CLAIMED="$1" dmap="$2" rws="$3"; shift 3
  ( eval "$(sed -n '/^_rig_reap() {/,/^}/p' "$REPO/bin/drivers.sh")"
    MAC_HOST=x; RIG_OWNED=/x; RDIR=/x
    # The reap probe is a platform verb now, so the stub needs its path to
    # discriminate on — lib.sh would normally set it.
    PLATFORM_SH=/x/runners/ios/platform.sh
    _booted()      { printf 'AAAA\tiPhone A\nBBBB\tiPhone B\n'; }
    _driver_map()  { printf '%s' "$dmap"; }
    _driver_scan() { :; }
    # The claimed list arrives as `cat '/x'/* ...` and the rows as a call to the
    # platform's last-used; matching on the quoted path does not work through the
    # quotes, so discriminate on the verb instead.
    _ssh() { case "$*" in *last-used*) printf '%s' "$rws" ;;
                          cat*|rig-all*) printf '%s' "$T_CLAIMED" ;;
                          *)           : ;; esac; }
    _mac(){ _ssh "$*"; }
    _rig_reap "$@" ) 2>&1
}
TDY=$(date +%Y%m%d)
ROWS_OLD="AAAA|20260916|2026-09-16 14:37|$TDY
BBBB|20260916|2026-09-16 15:02|$TDY"
ROWS_TODAY="AAAA|$TDY|today 09:00|$TDY
BBBB|20260916|2026-09-16 15:02|$TDY"

# Nobody claims them, no driver, last written on an earlier day: both orphans.
out=$(reap "" "" "$ROWS_OLD")
[ "$(printf '%s' "$out" | grep -c ORPHAN)" = 2 ] \
  && ok "reap: an unclaimed, driverless, stale boot is an orphan" \
  || no "reap: an unclaimed, driverless, stale boot is an orphan" "$(printf '%s' "$out" | tr '\n' '/')"

grep -q "Nothing has been shut down" <<< "$out" \
  && ok "reap: listing alone shuts nothing down" \
  || no "reap: listing alone shuts nothing down" "it did not say so"

# Each of the three tests on its own has to be enough to keep a device.
out=$(reap "AAAA" "" "$ROWS_OLD")
grep -q "AAAA.*keep — a session claims it" <<< "$out" \
  && ok "reap: a device its session still claims is kept" \
  || no "reap: a device its session still claims is kept" "$(printf '%s' "$out" | grep AAAA)"

out=$(reap "" "AAAA 22087" "$ROWS_OLD")
grep -q "AAAA.*keep — a driver is live on 22087" <<< "$out" \
  && ok "reap: a device with a live driver is kept" \
  || no "reap: a device with a live driver is kept" "$(printf '%s' "$out" | grep AAAA)"

out=$(reap "" "" "$ROWS_TODAY")
grep -q "AAAA.*keep — used today" <<< "$out" \
  && ok "reap: a device used today is kept, whoever booted it" \
  || no "reap: a device used today is kept, whoever booted it" "$(printf '%s' "$out" | grep AAAA)"

# Calendar day, not an hour count: yesterday at 23:00 is yesterday's work.
out=$(reap "" "" "AAAA|$(date -d yesterday +%Y%m%d 2>/dev/null || date -v-1d +%Y%m%d)|yesterday 23:00|$TDY
BBBB|$TDY|today|$TDY")
grep -q "AAAA.*ORPHAN" <<< "$out" \
  && ok "reap: the rule is the calendar day, not a count of hours" \
  || no "reap: the rule is the calendar day, not a count of hours" "$(printf '%s' "$out" | grep AAAA)"

# Nothing to do must say so rather than printing an empty list.
# One udid per line, as `cat $RIG_OWNED/*` yields them — grep -qx is strict
# about that on purpose, so a space-separated list matches nothing.
out=$(reap "$(printf 'AAAA\nBBBB\n')" "" "$ROWS_OLD")
grep -q "nothing to reap" <<< "$out" \
  && ok "reap: nothing to reap says so" \
  || no "reap: nothing to reap says so" "$(printf '%s' "$out" | tail -2 | tr '\n' '/')"

echo "a dead session's wall label is reclaimed, a live one is not (item 67)"
# The decision is made by the remote shell, so test the shell script it sends
# rather than mocking ssh: same conditions, same order.
LB="$TMP/labels"; mkdir -p "$LB"
# The rules run as the dispatcher's label-default verb does them (item 183).
reclaim(){ # reclaim <label-contents> <mine> <live-port-or-empty> <age-secs> -> WROTE|KEPT
  local RD="$LB/rd" L="$LB/rd/labels/dev"; mkdir -p "$RD/labels"; printf '%s' "$1" > "$L"
  touch -d "@$(( $(date +%s) - $4 ))" "$L" 2>/dev/null || touch -t "$(date -d @$(( $(date +%s) - $4 )) +%Y%m%d%H%M.%S)" "$L"
  RDIR="$RD" bash "$REPO/remote/verbs.sh" label-default dev newname grp "$2" "$([ -n "$3" ] && echo 1 || echo 0)" 3600 2>/dev/null
  grep -qx 'name=newname' "$L" && echo WROTE || echo KEPT
}
[ "$(reclaim "" "blue · aaa" "" 0)" = WROTE ] \
  && ok "label: a blank is filled" || no "label: a blank is filled" "not filled"
[ "$(reclaim "by=blue · aaa" "blue · aaa" "" 99999)" = KEPT ] \
  && ok "label: our own name is never rewritten" || no "label: our own name is never rewritten" "rewrote it"
# THE CASE THE ITEM EXISTS FOR — 13h old, no driver, another session's name
[ "$(reclaim "by=orange · zzz" "blue · aaa" "" 46800)" = WROTE ] \
  && ok "label: a dead session's 13h-old label is reclaimed" \
  || no "label: a dead session's 13h-old label is reclaimed" "left stale"
# THE CASE THAT MUST NOT REGRESS — a peer with a live driver keeps its name
[ "$(reclaim "by=orange · zzz" "blue · aaa" "22087" 46800)" = KEPT ] \
  && ok "label: a peer with a live driver keeps its name" \
  || no "label: a peer with a live driver keeps its name" "renamed a live peer"

# ...and the same case against the SHIPPED code rather than a model of it.
#
# Everything above reimplements the reclaim in shell, which is why it passed
# throughout a period when the live-driver guard did not work at all. The guard
# is a $( ) inside a double-quoted _ssh string, so THIS shell expands it and the
# awk runs locally — but its field references were escaped as \$1 and \$2, as
# though they ran on the Mac. awk died with "backslash not last character on
# line", the substitution came back empty, and the test was always false. A
# recent label is kept by the age check regardless, so nothing showed until a
# live `rig up` printed the awk error.
#
# Reading the file rather than running it, because the string cannot be
# extracted from the function without rebuilding the very thing under test.
if grep -nE 'awk -v d=.*\\\$[12]' "$REPO/bin/drivers.sh" "$REPO/bin/lib.sh" >/dev/null 2>&1; then
  no "no awk inside a local \$( ) escapes its field references" \
     "$(grep -nE 'awk -v d=.*\\\$[12]' "$REPO/bin/drivers.sh" "$REPO/bin/lib.sh" | head -1)"
else
  ok "no awk inside a local \$( ) escapes its field references"
fi
# ... and a peer whose driver Maestro just tore down is still protected by age
[ "$(reclaim "by=orange · zzz" "blue · aaa" "" 60)" = KEPT ] \
  && ok "label: a recently-named peer survives a torn-down driver" \
  || no "label: a recently-named peer survives a torn-down driver" "renamed too eagerly"
# a session-id mismatch alone must NOT be sufficient — two live sessions share
# this Mac routinely (item 80)
sed -n '/^  label-default)/,/;;$/p' "$REPO/remote/verbs.sh" | drain_grep -q 'AGE' \
  && ok "label: the reclaim needs age, not just a mismatch" \
  || no "label: the reclaim needs age, not just a mismatch" "mismatch alone would rename"

# Item 174: a phone carries a label. device.sh up asks _label_guard before it
# replaces a driver, and writes the label after registering, as drivers.sh up
# does for a simulator.
_up=$(sed -n '/^  up)/,/^    ;;/p' "$REPO/bin/device.sh")
g=$(printf '%s\n' "$_up" | grep -n '_label_guard "$udid" || exit 1' | cut -d: -f1)
d=$(printf '%s\n' "$_up" | grep -n "driver-up" | head -1 | cut -d: -f1)
l=$(printf '%s\n' "$_up" | grep -n '_label_default "$udid"' | cut -d: -f1)
r=$(printf '%s\n' "$_up" | grep -n '_register "$udid" "$port"' | cut -d: -f1)
{ [ -n "$g" ] && [ -n "$d" ] && [ "$g" -lt "$d" ] && [ -n "$l" ] && [ "$l" -gt "$r" ]; } \
  && ok "device.sh up refuses a phone another session labelled, then labels its own (item 174)" \
  || no "device.sh up refuses a phone another session labelled, then labels its own (item 174)" "guard=$g driver-up=$d register=$r label=$l"
if ( . "$REPO/bin/lib.sh" >/dev/null 2>&1 <<< ""; type _label_default ) >/dev/null 2>&1 || grep -q '^_label_default()' "$REPO/bin/lib.sh"; then
  ok "_label_default lives in lib.sh, for drivers.sh and device.sh both"
else
  no "_label_default lives in lib.sh, for drivers.sh and device.sh both" "not in lib.sh"
fi
# Items 144, 183: _helpers_ensure asks the Mac, in one round trip, whether this
# version's code is there; _mac installs a missing release, or names a missing
# dev copy. Nothing is pushed: no session copies code to the Mac.
out=$( ( _fs_shared(){ return 1; }; _mac(){ echo "$*" > "$TMP/he.call"; return 3; }
         source <(sed -n '/^_helpers_ensure()/,/^}/p' "$REPO/bin/lib.sh")
         _helpers_ensure; echo "rc=$?" ) 2>&1 )
[ "$out" = "rc=3" ] && [ "$(cat "$TMP/he.call" 2>/dev/null)" = ping ] \
  && ok "_helpers_ensure is one ping, and fails with it when the version's code is not on the Mac (items 144, 183)" \
  || no "_helpers_ensure is one ping, and fails with it when the version's code is not on the Mac (items 144, 183)" "got: $out"
rm -f "$TMP/he.call"
out=$( ( _fs_shared(){ return 0; }; _mac(){ echo "$*" > "$TMP/he.call"; return 1; }
         source <(sed -n '/^_helpers_ensure()/,/^}/p' "$REPO/bin/lib.sh"); _helpers_ensure; echo "rc=$?" ) 2>&1 )
[ "$out" = "rc=0" ] && [ ! -e "$TMP/he.call" ] && ok "and locally asks nothing" || no "and locally asks nothing" "got: $out"

echo "no ssh call sits inside a loop reading from stdin (item 84)"
# The lint runs over the whole source, every time. _ssh passes stdin to the
# remote command, so an ssh inside a loop fed by a pipe or a file redirect eats
# every line not yet read — the loop runs once, silently, exit 0.
if python3 "$REPO/bin/lint-stdin.py" "$REPO"/bin/*.sh "$REPO"/remote/*.sh "$REPO"/hooks/*.sh >"$TMP/lint.out" 2>&1; then
  ok "lint: no ssh inside a loop reading from stdin"
else
  no "lint: no ssh inside a loop reading from stdin" "$(head -4 "$TMP/lint.out")"
fi

# and the lint itself has to catch the shape, or it is decoration
LT="$TMP/lintcases"; mkdir -p "$LT"
cat > "$LT/bad.sh" <<'CASE'
list(){
  _booted | while read -r u name; do
    _ssh "echo $u"
  done
}
CASE
python3 "$REPO/bin/lint-stdin.py" "$LT/bad.sh" >/dev/null 2>&1 \
  && no "lint: it catches a pipe into while read" "passed a known-bad file" \
  || ok "lint: it catches a pipe into while read"
cat > "$LT/badmac.sh" <<'CASE'
list(){
  _booted | while read -r u name; do
    _mac label-clear "$u"
  done
}
CASE
python3 "$REPO/bin/lint-stdin.py" "$LT/badmac.sh" >/dev/null 2>&1 \
  && no "lint: a _mac verb in the loop is caught too (item 183)" "passed a known-bad file" \
  || ok "lint: a _mac verb in the loop is caught too (item 183)"

cat > "$LT/bad2.sh" <<'CASE'
list(){
  while read -r u p; do
    _ssh "echo $u"
  done < "$MAP"
}
CASE
python3 "$REPO/bin/lint-stdin.py" "$LT/bad2.sh" >/dev/null 2>&1 \
  && no "lint: it catches a file redirect too" "passed a known-bad file" \
  || ok "lint: it catches a file redirect too"

# read -u <fd> is the documented fix (item 36) and must NOT be flagged, or the
# lint trains people to undo it
cat > "$LT/good.sh" <<'CASE'
run(){
  exec {fd}< "$file"
  while IFS= read -r -u "$fd" line; do
    _ssh "echo $line"
  done
  exec {fd}<&-
}
CASE
python3 "$REPO/bin/lint-stdin.py" "$LT/good.sh" >/dev/null 2>&1 \
  && ok "lint: read -u on an explicit fd is not flagged" \
  || no "lint: read -u on an explicit fd is not flagged" "false positive on the documented fix"

# a one-line loop fed by a process substitution is safe — the ssh is in what
# FEEDS the loop, not in its body
cat > "$LT/good2.sh" <<'CASE'
run(){
  while read -r u _; do args+=("$u"); done < <(
    _ssh 'xcrun simctl list devices booted' | sed -n 's/x/y/p')
}
CASE
python3 "$REPO/bin/lint-stdin.py" "$LT/good2.sh" >/dev/null 2>&1 \
  && ok "lint: a substitution feeding a one-line loop is not flagged" \
  || no "lint: a substitution feeding a one-line loop is not flagged" "false positive"

# an ssh that closes its own stdin is the documented escape hatch
cat > "$LT/good3.sh" <<'CASE'
list(){
  _booted | while read -r u name; do
    _ssh "echo $u" </dev/null
  done
}
CASE
python3 "$REPO/bin/lint-stdin.py" "$LT/good3.sh" >/dev/null 2>&1 \
  && ok "lint: </dev/null is accepted as the escape hatch" \
  || no "lint: </dev/null is accepted as the escape hatch" "flagged a safe call"

echo "permission allows for ssh and scp (item 85)"
# Every call to the Mac is an ssh or scp through the Bash tool, and without an
# allow entry each one waits for a prompt. config.sh names what is uncovered at
# the same moment it checks the conf — the first thing a project runs, before
# any SSH. Detection only: a shell script cannot write either settings file.
#
# No Mac and no real config: a scratch project, a redirected HOME, and a fresh
# LDIR per case so the once-per-session marker cannot leak between them.
PA="$TMP/perm"; mkdir -p "$PA/proj/.claude" "$PA/home/.claude"
printf ': "${MAC_HOST:=mac-a mac-b}"\n: "${MAC_FQDN:=e.local}"\n: "${APP_ID:=c.e.a}"\n' \
  > "$PA/proj/.maestro-drive.conf"

perm_run() { # perm_run <case-name> -> stderr of a config.sh load
  ( cd "$PA/proj" && HOME="$PA/home" LDIR="$PA/ldir-$1" bash -c \
      'mkdir -p "$LDIR"; . '"$REPO"'/bin/config.sh' ) 2>&1 >/dev/null
}
perm_set() { printf '%s' "$2" > "$1"; }

perm_set "$PA/home/.claude/settings.json" '{}'
rm -f "$PA/proj/.claude/settings.local.json"
out=$(perm_run none)
grep -q "ssh mac-a" <<< "$out" && grep -q "ssh mac-b" <<< "$out" \
  && ok "allows: nothing configured names every uncovered call" \
  || no "allows: nothing configured names every uncovered call" "$out"
grep -q 'Bash(ssh mac-\*:\*)' <<< "$out" \
  && ok "allows: the suggestion uses the aliases' common prefix" \
  || no "allows: the suggestion uses the aliases' common prefix" "$out"
grep -q "settings.local.json" <<< "$out" \
  && ok "allows: both candidate files are named" \
  || no "allows: both candidate files are named" "$out"

# A wide entry in the global file covers every project and every alias.
perm_set "$PA/home/.claude/settings.json" \
  '{"permissions":{"allow":["Bash(ssh mac-*:*)","Bash(scp mac-*:*)"]}}'
out=$(perm_run wide)
[ -z "$out" ] && ok "allows: a wide global entry silences it" \
              || no "allows: a wide global entry silences it" "$out"

# A project file covering one alias of two leaves the other uncovered, and only
# the other should be reported.
perm_set "$PA/home/.claude/settings.json" '{}'
perm_set "$PA/proj/.claude/settings.local.json" \
  '{"permissions":{"allow":["Bash(ssh mac-a:*)","Bash(scp mac-a:*)"]}}'
out=$(perm_run partial)
grep -q "ssh mac-b" <<< "$out" \
  && ! grep -q "ssh mac-a " <<< "$out" \
  && ok "allows: a narrow project entry covers its own alias only" \
  || no "allows: a narrow project entry covers its own alias only" "$out"

# Once per session. The second load is silent whatever it would have said.
perm_set "$PA/proj/.claude/settings.local.json" '{}'
( cd "$PA/proj" && HOME="$PA/home" LDIR="$PA/ldir-once" bash -c \
    'mkdir -p "$LDIR"; . '"$REPO"'/bin/config.sh' ) >/dev/null 2>&1
out=$( cd "$PA/proj" && HOME="$PA/home" LDIR="$PA/ldir-once" bash -c \
    '. '"$REPO"'/bin/config.sh' 2>&1 >/dev/null )
[ -z "$out" ] && ok "allows: said once per session, not once per call" \
              || no "allows: said once per session, not once per call" "$out"

# A settings file that is not JSON is somebody else's problem to fix, but it
# must not stop the skill loading.
perm_set "$PA/home/.claude/settings.json" 'not json {'
( cd "$PA/proj" && HOME="$PA/home" LDIR="$PA/ldir-bad" bash -c \
    'mkdir -p "$LDIR"; . '"$REPO"'/bin/config.sh' ) >/dev/null 2>&1 \
  && ok "allows: a malformed settings.json does not stop the skill loading" \
  || no "allows: a malformed settings.json does not stop the skill loading" "config.sh returned non-zero"

echo
echo "driver.sh text types, and --index works as the refusal says (items 130, 111)"
# Its own stub: tests above this point rewrite the shared one.
mkdir -p "$TMP/stub130"
cat > "$TMP/stub130/curl" <<'CURLSH'
#!/usr/bin/env bash
prev=; for a in "$@"; do
  case "$a" in http*) url=$a ;; esac
  [ "$prev" = -d ] && body=$a; prev=$a
done
echo "$url ${body:-}" >> "$CURL_LOG"
case "$url" in
  */status)          printf '200' ;;
  */isScreenStatic)  printf '{"isScreenStatic":true}' ;;
  */deviceInfo)      printf '{"widthPoints":402,"heightPoints":874}' ;;
  */viewHierarchy)   cat "$FIXTURE" ;;
  *)                 printf '{}' ;;
esac
CURLSH
chmod +x "$TMP/stub130/curl"
D130="$TMP/d130"; mkdir -p "$D130"
cp "$REPO/bin/driver.sh" "$REPO/bin/tree.py" "$REPO/bin/resolve.py" "$REPO/bin/typed.py" "$REPO/bin/fieldvalue.py" "$REPO/bin/jtok.py" "$D130/"
cat > "$D130/lib.sh" <<'LIBSH'
_fs_shared()  { [ "${TRANSPORT:-ssh}" != ssh ]; }
_ports_here() { [ "${TRANSPORT:-ssh}" = local ]; }
MAC_FQDN=stub.invalid; APP_ID=test.app; DEV=stub; DPORT=1; DRIVER_PORT=1
DRIVER_PORT_BASE=1; RDIR=/tmp/none; JOURNEY_DIR=/tmp/none; SSH_OPTS=(-o X=y)
_driver_base(){ printf 'http://%s:%s' "$MAC_FQDN" "$DPORT"; }
RHELP=/tmp/none; RMODS=/tmp/none/runners; DEVICE_MAP=/tmp/none/devmap; PLATFORM_SH=/x/platform.sh
_driver_bind(){ return 0; }
_ssh(){ return 0; }
_mac(){ return 0; }
_push(){ return 0; }
_dev(){ echo stub; }
LIBSH
drv(){ PATH="$TMP/stub130:$PATH" CURL_LOG="$TMP/curl.log" \
       FIXTURE="$FIX/iphone-portrait-keyboard-up.json" bash "$D130/driver.sh" "$@" 2>&1; }
: > "$TMP/curl.log"
out=$(drv text hello there)
grep -q 'inputText.*hello there' "$TMP/curl.log" \
  && ok "text with an argument types it" \
  || no "text with an argument types it" "$(cat "$TMP/curl.log" | head -5): $out"
: > "$TMP/curl.log"
out=$(drv text)
grep -q inputText "$TMP/curl.log" \
  && no "text with no argument reads and types nothing" "it posted inputText" \
  || { case "$out" in
         *SCAN*) ok "text with no argument reads and types nothing" ;;
         *) no "text with no argument reads and types nothing" "$out" ;;
       esac; }
a=$(drv point e 10); b=$(drv point e --index 10); c=$(drv point e --index=10)
case "$a" in [0-9]*" "[0-9]*) : ;; *) a= ;; esac
[ -n "$a" ] && [ "$a" = "$b" ] && [ "$a" = "$c" ] \
  && ok "--index N and --index=N pick what the positional index picks" \
  || no "--index N and --index=N pick what the positional index picks" "'$a' '$b' '$c'"
case "$(drv tapon e --index)" in
  *"--index needs a number"*) ok "--index with nothing after it says so" ;;
  *) no "--index with nothing after it says so" "$(drv tapon e --index)" ;;
esac

echo
echo "clear finds a two-node Select All and reads the field back (item 145)"
C145="$TMP/c145"; mkdir -p "$C145/stub"
field(){ printf '{"elementType":49,"label":"%s","value":"%s","frame":{"X":10,"Y":100,"Width":300,"Height":50},"children":[]}' "$1" "$2"; }
menu='{"elementType":9,"label":"Select All","frame":{"X":10,"Y":40,"Width":96,"Height":44},"enabled":true,"children":[]},{"elementType":48,"label":"Select All","frame":{"X":20,"Y":50,"Width":64,"Height":18},"enabled":true,"children":[]}'
tree(){ printf '{"axElement":{"elementType":0,"label":"","frame":{"X":0,"Y":0,"Width":402,"Height":874},"children":[%s]},"depth":1}' "$1"; }
tree "$(field "" 777),$menu" > "$C145/full.json"
tree "$(field Search "")" > "$C145/empty.json"
tree "$(field "" 777)" > "$C145/nomenu.json"
cat > "$C145/stub/curl" <<'CURLSH'
#!/usr/bin/env bash
prev=; for a in "$@"; do
  case "$a" in http*) url=$a ;; esac
  [ "$prev" = -d ] && body=$a; prev=$a
done
echo "$url ${body:-}" >> "$CURL_LOG"
case "$url" in
  */status)          printf '200' ;;
  */isScreenStatic)  printf '{"isScreenStatic":true}' ;;
  */deviceInfo)      printf '{"widthPoints":402,"heightPoints":874}' ;;
  */viewHierarchy)   if grep -q eraseText "$CURL_LOG"; then cat "$FIXTURE_AFTER"; else cat "$FIXTURE"; fi ;;
  *)                 printf '{}' ;;
esac
CURLSH
chmod +x "$C145/stub/curl"
clr(){ : > "$TMP/curl.log"; PATH="$C145/stub:$PATH" CURL_LOG="$TMP/curl.log" FIXTURE="$1" FIXTURE_AFTER="$2" bash "$D130/driver.sh" clear 777 2>&1; }
out=$(clr "$C145/full.json" "$C145/empty.json"); rc=$?
[ "$rc" = 0 ] && grep -q eraseText "$TMP/curl.log" \
  && ok "two Select All nodes: it selects, erases and passes" \
  || no "two Select All nodes: it selects, erases and passes" "rc=$rc $out"
out=$(clr "$C145/full.json" "$C145/full.json"); rc=$?
[ "$rc" != 0 ] && case "$out" in *"still holds '777'"*) true ;; *) false ;; esac \
  && ok "text still there after the erase fails and says what it holds" \
  || no "text still there after the erase fails and says what it holds" "rc=$rc $out"
out=$(clr "$C145/nomenu.json" "$C145/nomenu.json"); rc=$?
[ "$rc" != 0 ] && ! grep -q eraseText "$TMP/curl.log" \
  && ok "no menu over a field holding text fails, where it used to pass" \
  || no "no menu over a field holding text fails, where it used to pass" "rc=$rc $out"
FV(){ python3 "$REPO/bin/fieldvalue.py" "$@"; }
[ -z "$(tree "$(field Search "")" | FV 20 110)" ] && ok "fieldvalue: an empty field's label is not its value" || no "fieldvalue: an empty field's label is not its value" "$(tree "$(field Search "")" | FV 20 110)"
[ -z "$(tree "$(field "" 777)" | FV 390 860)" ] && ok "fieldvalue: no field at the point prints nothing" || no "fieldvalue: no field at the point prints nothing" ""
ph='{"elementType":45,"label":"Search","value":"Search","placeholderValue":"Search","frame":{"X":10,"Y":100,"Width":300,"Height":50},"children":[]}'
[ -z "$(tree "$ph" | FV 20 110)" ] && ok "fieldvalue: a value equal to the placeholder counts as empty" || no "fieldvalue: a value equal to the placeholder counts as empty" "$(tree "$ph" | FV 20 110)"

echo
echo "type takes an index before the pattern (item 134)"
touch_of(){ grep -o '"x":[^,]*,"y":[^,}]*' "$TMP/curl.log" | head -1; }
typed_of(){ grep -o '"text":"[^"]*"' "$TMP/curl.log" | head -1; }
pt=$(drv point e --index 10); want="\"x\":${pt% *},\"y\":${pt#* }"
for form in "--index 10" "--index=10"; do
  : > "$TMP/curl.log"
  # shellcheck disable=SC2086
  out=$(TYPE_VERIFY=0 drv type $form e hello there)
  grep -q "touch.*$want" "$TMP/curl.log" && [ "$(typed_of)" = '"text":"hello there"' ] \
    && ok "type $form taps match 10 and types all the text" \
    || no "type $form taps match 10 and types all the text" "$out: $(cat "$TMP/curl.log" | tail -5)"
done
: > "$TMP/curl.log"
out=$(TYPE_VERIFY=0 drv type --index 10 e --index 3)
[ "$(typed_of)" = '"text":"--index 3"' ] \
  && ok "--index after the pattern is text, and is typed" \
  || no "--index after the pattern is text, and is typed" "$out: $(typed_of)"
: > "$TMP/curl.log"
out=$(TYPE_VERIFY=0 drv type e hello)
case "$out" in
  *"pass --index"*) grep -q inputText "$TMP/curl.log" \
    && no "type on an ambiguous pattern with no index refuses" "it typed" \
    || ok "type on an ambiguous pattern with no index refuses" ;;
  *) no "type on an ambiguous pattern with no index refuses" "$out" ;;
esac
for bad in "--index" "--index 10" "--index 10 e" "--index=10 e" "e"; do
  : > "$TMP/curl.log"
  # shellcheck disable=SC2086
  out=$(TYPE_VERIFY=0 drv type $bad)
  case "$out" in
    *"usage:"*"type [--index n]"*) grep -q touch "$TMP/curl.log" \
      && no "type $bad gives usage and taps nothing" "it tapped" \
      || ok "type $bad gives usage and taps nothing" ;;
    *) no "type $bad gives usage and taps nothing" "$out" ;;
  esac
done
: > "$TMP/curl.log"
out=$(TYPE_VERIFY=0 drv script --steps 'type --index 10 e hello there')
grep -q "touch.*$want" "$TMP/curl.log" && [ "$(typed_of)" = '"text":"hello there"' ] \
  && ok "the journey step takes --index" \
  || no "the journey step takes --index" "$out: $(tail -5 "$TMP/curl.log")"
: > "$TMP/curl.log"
out=$(TYPE_VERIFY=0 drv script --steps 'type --index 10 e')
case "$out" in
  *"type needs a pattern and some text"*) grep -q touch "$TMP/curl.log" \
    && no "the journey step with no text refuses before tapping" "it tapped" \
    || ok "the journey step with no text refuses before tapping" ;;
  *) no "the journey step with no text refuses before tapping" "$out" ;;
esac
: > "$TMP/curl.log"
out=$(TYPE_VERIFY=0 drv type --tree --index 10 e hello)
[ "$(typed_of)" = '"text":"hello"' ] \
  && ok "--tree goes before --index" \
  || no "--tree goes before --index" "$out: $(typed_of)"

echo
echo "bench.sh gives ssh one alias (item 132)"
B132="$TMP/b132"; mkdir -p "$B132/bin" "$B132/stub"
cp "$REPO/bin/bench.sh" "$B132/bin/"
cat > "$B132/bin/lib.sh" <<'LIBSH'
MAC_HOST="mac-a mac-b mac-c"; SSH_OPTS=(-o X=y)
_fs_shared(){ return 1; }
_dev(){ echo stub; }
_pick_host(){ MAC_HOST=mac-b; }
. "$BENCH_CLIENT"
_mac(){ _pick_host; case "$1" in
  bench) [ -n "${BENCH_REMOTE:-}" ] || return 0; RDIR=$BENCH_RDIR bash "$BENCH_VERBS" "$@" ;;
  *) _mac_at "$MAC_HOST" "$@" ;; esac; }
LIBSH
sed -n '/^_no_phone()/,/^}/p' "$REPO/bin/lib.sh" >> "$B132/bin/lib.sh"
cat > "$B132/stub/ssh" <<'SSHSH'
#!/usr/bin/env bash
for a in "$@"; do printf '[%s]' "$a"; done >> "$SSH_LOG"; echo >> "$SSH_LOG"
SSHSH
chmod +x "$B132/stub/ssh"
: > "$B132/ssh.log"
export BENCH_CLIENT="$REPO/bin/macclient.sh" BENCH_VERBS="$REPO/remote/verbs.sh" BENCH_RDIR="$B132" MD_SESSION_KEY=/nonexistent
out=$(PATH="$B132/stub:$PATH" SSH_LOG="$B132/ssh.log" bash "$B132/bin/bench.sh" 2>&1)
case "$out" in
  *"ended stub's driver"*"drivers.sh up stub"*) ok "bench.sh says it ended the driver and how to bring it back" ;;
  *) no "bench.sh says it ended the driver and how to bring it back" "$out" ;;
esac
[ "$(grep -c '\[mac-b\]\[bash ~/.maestro-drive/dispatch.sh md1 [^]]* ping\]$' "$B132/ssh.log")" = 3 ] && ! grep -q 'mac-a' "$B132/ssh.log" \
  && ok "each round trip goes to the one picked alias" \
  || no "each round trip goes to the one picked alias" "$(cat "$B132/ssh.log")"

cat > "$B132/stub/maestro" <<'STUB'
#!/bin/sh
case "$*" in *hierarchy*) echo "Device with id stub is not connected" >&2; exit 1 ;; esac
exit 0
STUB
chmod +x "$B132/stub/maestro"
out=$(BENCH_REMOTE=1 PATH="$B132/stub:$PATH" SSH_LOG="$B132/ssh.log" bash "$B132/bin/bench.sh" 2>&1); rc=$?
case "$out" in
  *"run 1: FAILED: Device with id stub is not connected"*"are not timings"*)
    case "$out" in
      *"ended stub's driver"*) no "a failed hierarchy is reported as failed, not timed" "it still claims the driver ended" ;;
      *) [ "$rc" = 1 ] && ok "a failed hierarchy is reported as failed, not timed" || no "a failed hierarchy is reported as failed, not timed" "rc=$rc" ;;
    esac ;;
  *) no "a failed hierarchy is reported as failed, not timed" "$out" ;;
esac

echo
echo "the CLI scripts refuse a phone before Maestro does (item 150)"
NP(){ bash -c 'sed -n "/^_no_phone()/,/^}/p" "$1" > "$2"; . "$2"; PLATFORM=$3 _no_phone "$4"' _ "$REPO/bin/lib.sh" "$B132/np.sh" "$1" "$2" 2>&1; }
case "$(NP ios 00008020-000A396C3606002E)" in
  *"is a phone"*"bin/device.sh up 00008020-000A396C3606002E"*) ok "an iPhone id is refused and pointed at device.sh" ;;
  *) no "an iPhone id is refused and pointed at device.sh" "$(NP ios 00008020-000A396C3606002E)" ;;
esac
[ -z "$(NP ios C61983AE-1974-4ACD-8087-8FD849CF89B1)" ] && ok "a simulator id passes" || no "a simulator id passes" "refused"
[ -z "$(NP android 00008020-000A396C3606002E)" ] && ok "an Android serial of that shape passes" || no "an Android serial of that shape passes" "refused"
[ -z "$(NP ios emulator-5554)" ] && ok "an emulator id passes" || no "an emulator id passes" "refused"
for f in flow hier bench; do
  grep -q '^_no_phone "\$d" || exit 2$' "$REPO/bin/$f.sh" \
    && ok "$f.sh checks before it calls Maestro" || no "$f.sh checks before it calls Maestro" "no call"
done

echo
echo "preflight says when an upgrade was left unfinished (item 151)"
UC="$TMP/uc"; mkdir -p "$UC/home/.maestro/lib" "$UC/home/.maestro/deps" "$UC/bin"
: > "$UC/home/.maestro/lib/maestro-cli-2.12.1.jar"
cat > "$UC/bin/unzip" <<'STUB'
#!/bin/sh
echo jar-binary
STUB
chmod +x "$UC/bin/unzip"
ucr(){ PATH="$UC/bin:$PATH" HOME="$UC/home" sh "$REPO/remote/upgradecheck.sh" 2>&1; }
echo jar-binary > "$UC/home/.maestro/deps/simulator-server"
case "$(ucr)" in
  *"Maestro 2.12.1: capture binary and phone driver match"*) ok "a finished upgrade with no phone driver says it matches" ;;
  *) no "a finished upgrade with no phone driver says it matches" "$(ucr)" ;;
esac
echo old-binary > "$UC/home/.maestro/deps/simulator-server"
case "$(ucr)" in
  *"simulator-server is not the one in Maestro 2.12.1 (step 2)"*"unzip -p"*) ok "an old capture binary names step 2 and the command" ;;
  *) no "an old capture binary names step 2 and the command" "$(ucr)" ;;
esac
rm "$UC/home/.maestro/deps/simulator-server"
case "$(ucr)" in
  *"(step 2)"*) ok "a missing capture binary names step 2" ;;
  *) no "a missing capture binary names step 2" "$(ucr)" ;;
esac
echo jar-binary > "$UC/home/.maestro/deps/simulator-server"
mkdir -p "$UC/home/maestro-drive-driver/build-2.8.0"
case "$(ucr)" in
  *"no phone driver for Maestro 2.12.1 (step 3)"*) ok "a phone driver for an older version names step 3" ;;
  *) no "a phone driver for an older version names step 3" "$(ucr)" ;;
esac
mkdir -p "$UC/home/.maestro/maestro-iphoneos-driver-build"
echo version=2.12.1 > "$UC/home/.maestro/maestro-iphoneos-driver-build/version.properties"
case "$(ucr)" in
  *"(step 3)"*) no "the prebuilt driver at the right version is enough" "$(ucr)" ;;
  *) ok "the prebuilt driver at the right version is enough" ;;
esac
grep -q '_mac preflight' "$REPO/bin/preflight.sh" && grep -q 'sh "$RHELP/upgradecheck.sh"' "$REPO/remote/verbs.sh" \
  && ok "preflight runs it" || no "preflight runs it" "no call"

echo
echo "docs-refresh.sh follows redirects and names empty pages (item 133)"
D133="$TMP/d133"; mkdir -p "$D133/bin" "$D133/ball/pages" "$D133/l"
cp "$REPO/bin/docs-refresh.sh" "$D133/bin/"
: > "$D133/ball/pages/index.md"
echo content > "$D133/ball/pages/reference__run.md"
echo https://docs.maestro.dev/index.md > "$D133/ball/urls.txt"
echo PAGES=2 > "$D133/ball/VERSION"
tar czf "$D133/docs.tgz" -C "$D133/ball" pages urls.txt VERSION
cat > "$D133/bin/lib.sh" <<LIBSH
RDIR=/tmp/none; LDIR=$D133/l
_where(){ echo stub; }
_mac(){ :; }; _fs_shared(){ return 0; }
_pull(){ cp "$D133/docs.tgz" "\$2"; }
LIBSH
out=$(bash "$D133/bin/docs-refresh.sh" --into "$D133/dest" 2>&1)
# The download runs on the Mac as the docs-mirror verb (item 183).
sed -n '/^  docs-mirror)/,/;;$/p' "$REPO/remote/verbs.sh" > "$D133/remote.sh"
grep -o 'curl [^|]*' "$D133/remote.sh" | grep -v -- '-sSL' \
  && no "every curl follows redirects" "see above" \
  || { [ "$(grep -c 'curl ' "$D133/remote.sh")" -ge 2 ] \
       && ok "every curl follows redirects" \
       || no "every curl follows redirects" "$(cat "$D133/remote.sh")"; }
case "$out" in
  *"came back empty"*index.md*) ok "an empty page is named" ;;
  *) no "an empty page is named" "$out" ;;
esac
case "$out" in
  *reference__run.md*) no "a page with content is not named" "$out" ;;
  *) ok "a page with content is not named" ;;
esac
rm "$D133/ball/pages/index.md"
tar czf "$D133/docs.tgz" -C "$D133/ball" pages urls.txt VERSION
out=$(bash "$D133/bin/docs-refresh.sh" --into "$D133/dest" 2>&1)
case "$out" in
  *"came back empty"*) no "no empty pages, no list" "$out" ;;
  *) ok "no empty pages, no list" ;;
esac

echo
echo "the driver cache follows the jar, and a failed start says why (item 131)"
DU="$TMP/du"; mkdir -p "$DU/home/.maestro/lib" "$DU/bin" "$DU/work"
cat > "$DU/bin/unzip" <<'STUB'
#!/bin/sh
# The real layout, with the jar's own content in the runner so a test can see
# which jar a tree came from.
case "$*" in
  *driver-iPhoneSimulator*)
    jar=$3; echo x >> "$UNZIP_LOG"
    mkdir -p driver-iPhoneSimulator/Debug-iphonesimulator
    cp "$jar" driver-iPhoneSimulator/Debug-iphonesimulator/runner
    echo run > driver-iPhoneSimulator/maestro-driver-ios-config.xctestrun ;;
esac
STUB
cat > "$DU/bin/curl" <<'STUB'
#!/bin/sh
case "$*" in *"%{http_code}"*) printf 200 ;; *) exit 7 ;; esac
STUB
printf '#!/bin/sh\nexit 0\n' > "$DU/bin/xcodebuild"
# The helper needs the Mac's sh, which takes pipefail; dash, which is sh here, does not.
printf '#!/usr/bin/env bash\nexec bash "$@"\n' > "$DU/bin/sh"
chmod +x "$DU/bin/"*
du_up(){ PATH="$DU/bin:$PATH" HOME="$DU/home" UNZIP_LOG="$DU/unzips" bash "$REPO/remote/driverup.sh" U 7000 "$DU/work" 2>&1; }
du_runner="$DU/work/driver-iPhoneSimulator/Debug-iphonesimulator/runner"
echo old > "$DU/home/.maestro/lib/maestro-ios-driver.jar"
du_up >/dev/null; du_up >/dev/null
[ "$(wc -l < "$DU/unzips" | tr -d ' ')" = 1 ] && [ "$(cat "$du_runner")" = old ] \
  && ok "an unchanged jar is extracted once" \
  || no "an unchanged jar is extracted once" "unzips: $(cat "$DU/unzips" | wc -l), runner: $(cat "$du_runner" 2>&1)"
echo new > "$DU/home/.maestro/lib/maestro-ios-driver.jar"
du_up >/dev/null
[ "$(cat "$du_runner")" = new ] \
  && ok "an upgraded jar replaces the cached runner" \
  || no "an upgraded jar replaces the cached runner" "runner: $(cat "$du_runner" 2>&1)"
rm -f "$DU/work/driver-iPhoneSimulator/.jar-cksum"; echo stale > "$du_runner"
du_up >/dev/null
[ "$(cat "$du_runner")" = new ] \
  && ok "a cache from before this check counts as stale" \
  || no "a cache from before this check counts as stale" "runner: $(cat "$du_runner" 2>&1)"
ls -A "$DU/work" | grep -q '^\.extract' \
  && no "no half-built tree is left behind" "$(ls -A "$DU/work")" \
  || ok "no half-built tree is left behind"

# A failed start keeps its log, because the next start deletes the plain one (item 143).
cat > "$DU/bin/xcodebuild" <<'STUB'
#!/bin/sh
echo "xcodebuild: error: Mach error -308"
STUB
cat > "$DU/bin/curl" <<'STUB'
#!/bin/sh
case "$*" in *"%{http_code}"*) printf 000 ;; *) exit 7 ;; esac
STUB
out=$(du_up 2>&1); rc=$?
kept=$(ls "$DU"/work/driver-U.failed-*.log 2>/dev/null | head -1)
[ "$rc" != 0 ] && [ -n "$kept" ] && grep -q 'Mach error -308' "$kept" \
  && case "$out" in *"log kept: $kept"*) true ;; *) false ;; esac \
  && ok "a failed start keeps its log and says where" \
  || no "a failed start keeps its log and says where" "rc=$rc kept=$kept: $out"
for i in 1 2 3 4 5 6 7; do touch "$DU/work/driver-U.failed-2020010$i.log"; done
touch -t 202001010000 "$DU"/work/driver-U.failed-2020010*.log
du_up >/dev/null 2>&1
[ "$(ls "$DU"/work/driver-U.failed-*.log | wc -l | tr -d ' ')" = 5 ] \
  && ok "only the newest five failed logs stay" \
  || no "only the newest five failed logs stay" "$(ls "$DU/work" | grep -c failed)"

PU="$TMP/pu"; mkdir -p "$PU/help"
printf 'echo "xcodebuild failed: Mach error -308" >&2\nexit 1\n' > "$PU/help/driverup.sh"
out=$(RHELP="$PU/help" RDIR="$PU" sh "$REPO/runners/ios/platform.sh" driver-up U 7000 "$PU" 2>&1); rc=$?
case "$out" in
  *"Mach error -308"*"No such file"*|*"No such file"*) no "a failed start reports its own error" "$out" ;;
  *"Mach error -308"*) [ "$rc" != 0 ] && ok "a failed start reports its own error and fails" \
                       || no "a failed start reports its own error and fails" "rc=$rc" ;;
  *) no "a failed start reports its own error" "$out" ;;
esac
out=$(PATH="$DU/bin:$PATH" HOME="$PU" RHELP="$PU/nothing" RDIR="$PU" bash "$REPO/runners/ios/platform.sh" driver-up U 7000 "$PU" 2>&1)
case "$out" in
  *"no maestro-ios-driver.jar"*) ok "with no helper on the Mac it still falls back to the checkout's" ;;
  *) no "with no helper on the Mac it still falls back to the checkout's" "$out" ;;
esac

echo
echo "the wall names the cause, and says when its log has gone (items 127, 126)"
WE="$TMP/we"; mkdir -p "$WE"
cat > "$WE/capture" <<'STUB'
#!/bin/sh
echo "2026-11-05 12:08:48 simulator-server[1:2] JPEG encoder initialized"
echo "2026-11-05 12:08:48 simulator-server[1:3] Error: SimulatorKit could not be loaded (Xcode search path: /Applications/Xcode.app)"
echo "2026-11-05 12:08:48 simulator-server[1:3] Error: Failed to initialize SimulatorControl"
echo "Error: Failed to initialize iOS simulator bridge"
STUB
chmod +x "$WE/capture"
out=$(WE="$WE" REPO="$REPO" PYTHONDONTWRITEBYTECODE=1 python3 - <<'PY' 2>&1
import os, sys
sys.path.insert(0, os.environ["REPO"] + "/remote")
import wall
wall.capture_cmd = lambda u: os.environ["WE"] + "/capture"
s = wall.Stream("u", "n")
print(s.start(), s.error)
PY
)
case "$out" in
  *"False SimulatorKit could not be loaded"*"Failed to initialize iOS simulator bridge"*)
    ok "the tile leads with the first error in the chain, not the last" ;;
  *) no "the tile leads with the first error in the chain, not the last" "$out" ;;
esac

WK="$TMP/wk"; mkdir -p "$WK/bin" "$WK/rdir" "$WK/stub"
cp "$REPO/bin/wall.sh" "$WK/bin/"
cat > "$WK/bin/lib.sh" <<'LIBSH'
RDIR=$WK_RDIR; RHELP=$WK_RDIR; RMODS=$WK_RDIR; WALLPORT=9990; WALL_URL=http://stub.invalid/
_ports_here(){ return 1; }
_mac(){ case "$1" in simkit-verify) printf '%s\n' "${WK_VERIFY:-[ok] ios: fine}" ;; *) RDIR=$WK_RDIR bash "$WK_VERBS" "$@" ;; esac; }
_labels_reclaim(){ :; }
_where(){ echo stub; }
LIBSH
printf '#!/bin/sh\nexit "${WK_PGREP:-0}"\n' > "$WK/stub/pgrep"
printf '#!/bin/sh\nprintf 000\n' > "$WK/stub/curl"
chmod +x "$WK/stub/"*
wk(){ PATH="$WK/stub:$PATH" WK_RDIR="$WK/rdir" WK_VERBS="$REPO/remote/verbs.sh" bash "$WK/bin/wall.sh" "$@" 2>&1; }
case "$(wk log)" in
  *"log was deleted while it ran"*) ok "wall.sh log says the running wall's log has gone" ;;
  *) no "wall.sh log says the running wall's log has gone" "$(wk log)" ;;
esac
case "$(wk status)" in
  *"wall: running"*"log was deleted"*) ok "wall.sh status says so too" ;;
  *) no "wall.sh status says so too" "$(wk status)" ;;
esac
case "$(WK_PGREP=1 wk log)" in
  *"no log yet"*) ok "no wall and no log is still just no log" ;;
  *) no "no wall and no log is still just no log" "$(WK_PGREP=1 wk log)" ;;
esac
echo "a line" > "$WK/rdir/wall.log"
case "$(wk log)" in
  *"a line"*) ok "a log on disk is shown" ;;
  *) no "a log on disk is shown" "$(wk log)" ;;
esac
out=$(WK_VERIFY='[skip] ios: SimulatorKit not present' wk status)
case "$out" in
  *"MAESTRO_VERSION=2.12.1"*"simulator-server > ~/.maestro/deps/simulator-server"*"sudo ln -s"*)
    ok "the wall gives the upgrade first, and the symlink only as what is left" ;;
  *) no "the wall gives the upgrade first, and the symlink only as what is left" "$out" ;;
esac

echo
echo "the update notice runs once a session and can never stop the skill (items 128, 114)"
UN="$TMP/un"; mkdir -p "$UN/bin" "$UN/home/.local/share/maestro-drive" "$UN/tmp"
cp "$REPO/bin/update-notice.sh" "$UN/bin/"
cat > "$UN/home/.local/share/maestro-drive/update-check.sh" <<'STUB'
[ "$1" = notice-for ] && [ "$2" = v9.9.9 ] && echo "maestro-drive: v1 installed, v9.9.9 available."
exit 0
STUB
cat > "$UN/bin/lib.sh" <<'LIBSH'
[ -n "${UN_LIB_FAILS:-}" ] && exit 1
echo "config.sh saying something of its own"
_ssh(){ echo x >> "$UN_CALLS"; [ -n "${UN_HANG:-}" ] && sleep 20; [ -n "${UN_DOWN:-}" ] && return 255
        printf '%s\n' "$UN_ANSWER"; }
_mac(){ _ssh "$*"; }
LIBSH
un(){ HOME="$UN/home" TMPDIR="$UN/tmp" UN_CALLS="$UN/calls" CLAUDE_CODE_SESSION_ID= bash "$UN/bin/update-notice.sh" "$@"; }
UN_NEWER='installed 2.8.0
latest mobile-dev-inc/maestro cli-2.12.1
latest lenny1882/maestro-drive v9.9.9'
out=$(UN_ANSWER=$UN_NEWER un s1); rc=$?
[ "$rc" = 0 ] && [ "$out" = 'maestro: 2.8.0 installed, 2.12.1 available.
maestro-drive: v1 installed, v9.9.9 available.' ] \
  && ok "an older Maestro and an older toolkit each get a line, and nothing else prints" \
  || no "an older Maestro and an older toolkit each get a line, and nothing else prints" "rc=$rc: $out"
: > "$UN/calls"
out=$(UN_ANSWER=$UN_NEWER un s1)
[ -z "$out" ] && [ ! -s "$UN/calls" ] \
  && ok "a later load in the same session says nothing and asks nothing" \
  || no "a later load in the same session says nothing and asks nothing" "$out; calls: $(wc -l < "$UN/calls")"
out=$(UN_ANSWER=$UN_NEWER un s2)
[ -n "$out" ] && ok "a new session asks again" || no "a new session asks again" "said nothing"
out=$(UN_ANSWER='installed 2.12.1
latest mobile-dev-inc/maestro cli-2.12.1
latest lenny1882/maestro-drive v1' un s3)
[ -z "$out" ] && ok "up to date says nothing" || no "up to date says nothing" "$out"
out=$(UN_ANSWER='installed 2.9.0
latest mobile-dev-inc/maestro cli-2.10.0' un s4)
case "$out" in
  *"2.9.0 installed, 2.10.0 available"*) ok "2.10.0 counts as newer than 2.9.0" ;;
  *) no "2.10.0 counts as newer than 2.9.0" "$out" ;;
esac
out=$(UN_ANSWER='installed 2.12.1
latest mobile-dev-inc/maestro cli-2.10.0' un s5)
[ -z "$out" ] && ok "a local build ahead of the release says nothing" || no "a local build ahead of the release says nothing" "$out"
out=$(UN_ANSWER='installed 2.10.0
latest mobile-dev-inc/maestro 
latest lenny1882/maestro-drive ' un s5b); rc=$?
[ "$rc" = 0 ] && [ "$out" = 'maestro: 2.10.0 installed. GitHub could not be reached, so whether a newer one is out is unknown.' ] \
  && ok "no route to GitHub says so, rather than reading as up to date" \
  || no "no route to GitHub says so, rather than reading as up to date" "rc=$rc: $out"
out=$(UN_ANSWER='latest mobile-dev-inc/maestro 
latest lenny1882/maestro-drive ' un s5c)
[ -z "$out" ] && ok "no Maestro installed and no route says nothing" || no "no Maestro installed and no route says nothing" "$out"
out=$(UN_DOWN=1 un s6); rc=$?
[ "$rc" = 0 ] && [ -z "$out" ] && ok "a Mac that cannot be reached says nothing and exits 0" \
  || no "a Mac that cannot be reached says nothing and exits 0" "rc=$rc: $out"
out=$(UN_LIB_FAILS=1 un s7); rc=$?
[ "$rc" = 0 ] && [ -z "$out" ] && ok "a project with no conf says nothing and exits 0" \
  || no "a project with no conf says nothing and exits 0" "rc=$rc: $out"
t0=$SECONDS; out=$(UN_HANG=1 UPDATE_NOTICE_LIMIT=1 un s8); rc=$?
[ "$rc" = 0 ] && [ "$((SECONDS - t0))" -lt 10 ] && ok "a hung connection is cut off and exits 0" \
  || no "a hung connection is cut off and exits 0" "rc=$rc after $((SECONDS - t0))s"
: > "$UN/calls"
out=$(UN_ANSWER=$UN_NEWER un ""); rc=$?
[ "$rc" = 0 ] && [ -z "$out" ] && [ ! -s "$UN/calls" ] \
  && ok "no session id asks nothing rather than asking on every load" \
  || no "no session id asks nothing rather than asking on every load" "rc=$rc: $out"
# A failed command in SKILL.md aborts the skill, so the guard is part of the line.
grep -qE '^!`bash "\$\{CLAUDE_SKILL_DIR\}/bin/update-notice\.sh" "\$\{CLAUDE_SESSION_ID\}" \|\| true`$' "$REPO/SKILL.md" \
  && ok "SKILL.md runs it from the start of a line, guarded with || true" \
  || no "SKILL.md runs it from the start of a line, guarded with || true" "line not found"
sed -n '/^---$/,/^---$/p' "$REPO/SKILL.md" | grep -qE '^ *- Bash$' \
  && ok "SKILL.md's allowed-tools pre-approves it" \
  || no "SKILL.md's allowed-tools pre-approves it" "no Bash in allowed-tools"

echo
echo "lib.sh's version counts what a dependent can call (item 171)"
# The functions each MAESTRO_DRIVE_LIB_VERSION offers. A dependent such as
# flutter-hot-reload-mac 2.0 refuses any version but its own, so removing or
# renaming one of these without moving the number breaks it at the call. When
# the number moves, add the new version's list here; adding a function only
# needs it appended to the current list.
LIB_API_1="_java_env _mac_load _host_candidates _probe_host _pick_host _ssh_aliases _payload
_bridge_id _bridge_send _ssh _where _urlhost _driver_base _push _pull _label_by _label_guard
_macip _no_phone _dev _driver_own _driver_disown _driver_owned _driver_scan _driver_map
_ports_read _ports_remember _ports_forget _dport_for _driver_gone_note _driver_bind
_labels_reclaim _label_wait _claim_forwarder _claims_release"
lv=$(sed -n 's/^MAESTRO_DRIVE_LIB_VERSION=\([0-9][0-9]*\)$/\1/p' "$REPO/bin/lib.sh")
[ -n "$lv" ] && ok "lib.sh sets MAESTRO_DRIVE_LIB_VERSION to a plain integer ($lv)" \
  || no "lib.sh sets MAESTRO_DRIVE_LIB_VERSION to a plain integer" "no such line"
eval "api=\${LIB_API_$lv:-}"
if [ -z "$api" ]; then
  no "test/run-tests.sh lists the functions of lib version $lv" "no LIB_API_$lv"
else
  have=$(grep -oE '^[A-Za-z_][A-Za-z0-9_]*\(\)' "$REPO/bin/lib.sh" | tr -d '()')
  gone=; for f in $api; do grep -qx "$f" <<< "$have" || gone="$gone $f"; done
  [ -z "$gone" ] && ok "every function lib version $lv offers is still defined" \
    || no "every function lib version $lv offers is still defined" "missing:$gone — increment MAESTRO_DRIVE_LIB_VERSION"
fi
lv_out=$(TRANSPORT=local APP_ID=x MAESTRO_DRIVE_CONF=/dev/null bash -c '
  . '"$REPO"'/bin/lib.sh 2>/dev/null; printf "%s" "$MAESTRO_DRIVE_LIB_VERSION"' 2>/dev/null)
[ "$lv_out" = "$lv" ] && ok "a script that sources lib.sh sees the version" \
  || no "a script that sources lib.sh sees the version" "got '$lv_out'"

echo
echo "_label_guard refuses a device another session labelled today (item 112)"
LG="$TMP/lg"; mkdir -p "$LG/labels"
lg() {  # lg <udid> [env...] -- run _label_guard as session "blue · aaaaaaa"
  local u=$1; shift
  env MD_SESSIONS_DIR="$LG/sessions" "$@" TRANSPORT=local APP_ID=x MAESTRO_DRIVE_CONF=/dev/null RDIR="$LG" \
    CLAUDE_SESSION_COLOUR=blue CLAUDE_CODE_SESSION_ID=aaaaaaa1111 bash -c '
    . '"$REPO"'/bin/lib.sh 2>/dev/null; RDIR="'"$LG"'"; _label_guard "$1"' _ "$u" 2>&1
}
printf 'name=com.example.app\ngroup=other\nby=cyan \xc2\xb7 d978fd3\n' > "$LG/labels/PEER"
printf 'name=com.example.app\ngroup=mine\nby=blue \xc2\xb7 aaaaaaa\n' > "$LG/labels/MINE"
cp "$LG/labels/PEER" "$LG/labels/OLD"; touch -d '2 days ago' "$LG/labels/OLD"
out=$(lg PEER); rc=$?
{ [ "$rc" = 1 ] && grep -q 'cyan · d978fd3' <<< "$out" && ! grep -q 'LABEL_GUARD' <<< "$out"; } \
  && ok "a peer's label from today refuses the launch and names the peer" \
  || no "a peer's label from today refuses the launch and names the peer" "rc=$rc: $out"
# Item 197: no refusal sends the agent to the user. It names another device or a
# bounded wait for this one.
{ ! grep -qi 'tell the user\|do not take it' <<< "$out" && grep -q 'another device' <<< "$out" \
  && grep -q 'wall.sh wait PEER 300' <<< "$out"; } \
  && ok "the refusal sends the agent to another device or a bounded wait, not to the user (item 197)" \
  || no "the refusal sends the agent to another device or a bounded wait, not to the user (item 197)" "$out"
out=$(lg MINE); rc=$?
[ "$rc" = 0 ] && [ -z "$out" ] && ok "this session's own label lets it through" \
  || no "this session's own label lets it through" "rc=$rc: $out"
out=$(lg OLD); rc=$?
[ "$rc" = 0 ] && ok "a peer's label from a previous day is work that has ended" \
  || no "a peer's label from a previous day is work that has ended" "rc=$rc: $out"
out=$(lg NONE); rc=$?
[ "$rc" = 0 ] && ok "an unlabelled device lets it through" || no "an unlabelled device lets it through" "rc=$rc: $out"
# The session it stops could set it, so there is no override (item 112, 4 Dec 2026).
out=$(lg PEER LABEL_GUARD=off); rc=$?
[ "$rc" = 1 ] && ok "LABEL_GUARD=off does not override it" || no "LABEL_GUARD=off does not override it" "rc=$rc: $out"

# A label from today holds the device only while its session is live: running
# on this machine, driving the device, or labelled within the hour. One that is
# none of those was left by a session that has gone, and stopped every session
# until the user cleared it by hand (3 Dec 2026, cyan · 776bb15 on the iPhone 11).
mkdir -p "$LG/sessions" "$LG/mods/stubp"
printf '#!/bin/sh\n[ "$1" = driver-scan ] && [ -n "${STUB_DRIVER:-}" ] && echo "$STUB_DRIVER 22090 4242"\n[ "$1" = driver-idle ] && { [ -n "${STUB_IDLE:-}" ] || exit 2; echo "$STUB_IDLE"; }\nexit 0\n' \
  > "$LG/mods/stubp/platform.sh"
STALE=STALE0000; cp "$LG/labels/PEER" "$LG/labels/$STALE"
if [ "$(date -d '2 hours ago' +%Y-%m-%d)" = "$(date +%Y-%m-%d)" ]; then
  touch -d '2 hours ago' "$LG/labels/$STALE"
  out=$(lg $STALE RMODS="$LG/mods" PLATFORM=stubp); rc=$?
  [ "$rc" = 0 ] && grep -q "carries a label from cyan · d978fd3.*no driver in use: taking the device" <<< "$out" \
    && ok "a peer's label from today, 2 h old, with no running session and no driver, is taken and said so" \
    || no "a peer's label from today, 2 h old, with no running session and no driver, is taken and said so" "rc=$rc: $out"
  printf '{"pid":1,"sessionId":"d978fd3e-0000-4000-8000-000000000000","status":"idle"}\n' > "$LG/sessions/1.json"
  out=$(lg $STALE RMODS="$LG/mods" PLATFORM=stubp); rc=$?
  [ "$rc" = 1 ] && grep -q 'its session is running on this machine' <<< "$out" \
    && ok "the same label refuses while its session is running on this machine" \
    || no "the same label refuses while its session is running on this machine" "rc=$rc: $out"
  rm -f "$LG/sessions/1.json"
  out=$(lg $STALE RMODS="$LG/mods" PLATFORM=stubp STUB_DRIVER=$STALE); rc=$?
  [ "$rc" = 1 ] && grep -q 'driver in use, on port 22090' <<< "$out" \
    && ok "the same label refuses while the device has a driver up and the platform cannot say when it was used" \
    || no "the same label refuses while the device has a driver up and the platform cannot say when it was used" "rc=$rc: $out"
  out=$(lg $STALE RMODS="$LG/mods" PLATFORM=stubp STUB_DRIVER=$STALE STUB_IDLE=120); rc=$?
  [ "$rc" = 1 ] && grep -q 'driver in use, on port 22090' <<< "$out" \
    && ok "the same label refuses while its driver was used 2 min ago" \
    || no "the same label refuses while its driver was used 2 min ago" "rc=$rc: $out"
  # cyan's forwarder on the iPhone 11 ran for six hours after its session ended.
  out=$(lg $STALE RMODS="$LG/mods" PLATFORM=stubp STUB_DRIVER=$STALE STUB_IDLE=22000); rc=$?
  [ "$rc" = 0 ] && grep -q 'no driver in use: taking the device' <<< "$out" \
    && ok "a driver left up but unused for 6 h does not hold the label" \
    || no "a driver left up but unused for 6 h does not hold the label" "rc=$rc: $out"
  out=$(lg $STALE RMODS="$LG/mods" PLATFORM=stubp LABEL_STALE_AFTER=99999); rc=$?
  [ "$rc" = 1 ] && grep -q 'min ago' <<< "$out" \
    && ok "the same label refuses while it is younger than LABEL_STALE_AFTER" \
    || no "the same label refuses while it is younger than LABEL_STALE_AFTER" "rc=$rc: $out"
else
  ok "stale-label tests skipped: two hours ago was yesterday"
fi
out=$(lg PEER RMODS="$LG/mods" PLATFORM=stubp); rc=$?
[ "$rc" = 1 ] && grep -q 'min ago' <<< "$out" \
  && ok "a peer's label written just now refuses, with no session or driver seen" \
  || no "a peer's label written just now refuses, with no session or driver seen" "rc=$rc: $out"

# And the two launch paths item 112 names call it before doing anything.
LGU=11111111-2222-3333-4444-555555555555
cp "$LG/labels/PEER" "$LG/labels/$LGU"
lgenv=(TRANSPORT=local APP_ID=x MAESTRO_DRIVE_CONF=/dev/null RDIR="$LG" REPO="$TMP"
       CLAUDE_SESSION_COLOUR=blue CLAUDE_CODE_SESSION_ID=aaaaaaa1111)
out=$(env "${lgenv[@]}" DEV=$LGU timeout 60 bash "$REPO/bin/build.sh" 2>&1); rc=$?
{ [ "$rc" = 2 ] && grep -q 'labelled by another session today: cyan' <<< "$out"; } \
  && ok "bin/build.sh refuses to install onto a peer's device before building" \
  || no "bin/build.sh refuses to install onto a peer's device before building" "rc=$rc: $out"
out=$(env "${lgenv[@]}" timeout 60 bash "$REPO/bin/drivers.sh" up $LGU 2>&1); rc=$?
{ [ "$rc" = 1 ] && grep -q 'labelled by another session today: cyan' <<< "$out" \
  && ! grep -q 'starting on' <<< "$out"; } \
  && ok "drivers.sh up <udid> refuses a peer's device and starts no driver" \
  || no "drivers.sh up <udid> refuses a peer's device and starts no driver" "rc=$rc: $out"
out=$(env "${lgenv[@]}" timeout 60 bash "$REPO/bin/wall.sh" label $LGU mine 2>&1); rc=$?
{ [ "$rc" = 1 ] && grep -q 'labelled by another session today: cyan' <<< "$out" \
  && grep -q 'by=cyan' "$LG/labels/$LGU"; } \
  && ok "wall.sh label refuses to relabel a peer's device (item 112)" \
  || no "wall.sh label refuses to relabel a peer's device (item 112)" "rc=$rc: $out"
out=$(env "${lgenv[@]}" timeout 60 bash "$REPO/bin/wall.sh" unlabel $LGU 2>&1); rc=$?
{ [ "$rc" = 1 ] && [ -s "$LG/labels/$LGU" ]; } \
  && ok "wall.sh unlabel refuses to clear a peer's label (item 112)" \
  || no "wall.sh unlabel refuses to clear a peer's label (item 112)" "rc=$rc: $out"
LGM=99999999-2222-3333-4444-555555555555
out=$(env "${lgenv[@]}" timeout 60 bash "$REPO/bin/wall.sh" label $LGM mine 2>&1); rc=$?
{ [ "$rc" = 0 ] && grep -q 'by=blue' "$LG/labels/$LGM"; } \
  && ok "wall.sh label still labels an unlabelled device (item 112)" \
  || no "wall.sh label still labels an unlabelled device (item 112)" "rc=$rc: $out"

# Item 197: waiting for a held device is bounded and says what it waits for.
out=$(env "${lgenv[@]}" LABEL_WAIT_POLL=1 timeout 60 bash "$REPO/bin/wall.sh" wait $LGM 5 2>&1); rc=$?
[ "$rc" = 0 ] && ok "wall.sh wait on this session's own device returns at once" \
  || no "wall.sh wait on this session's own device returns at once" "rc=$rc: $out"
s0=$(date +%s)
out=$(env "${lgenv[@]}" LABEL_WAIT_POLL=1 timeout 60 bash "$REPO/bin/wall.sh" wait $LGU 3 2>&1); rc=$?
el=$(( $(date +%s) - s0 ))
{ [ "$rc" = 1 ] && [ "$el" -lt 30 ] && grep -q "waiting up to 3 s for $LGU, held by cyan" <<< "$out" \
  && grep -q "still held by cyan" <<< "$out" && ! grep -qi 'tell the user' <<< "$out"; } \
  && ok "wall.sh wait on a held device gives up at its bound and names the holder" \
  || no "wall.sh wait on a held device gives up at its bound and names the holder" "rc=$rc after ${el}s: $out"
( sleep 2; rm -f "$LG/labels/$LGU" ) &
out=$(env "${lgenv[@]}" LABEL_WAIT_POLL=1 timeout 60 bash "$REPO/bin/wall.sh" wait $LGU 30 2>&1); rc=$?
wait
{ [ "$rc" = 0 ] && grep -q "$LGU is free" <<< "$out"; } \
  && ok "wall.sh wait returns once the holder lets the device go" \
  || no "wall.sh wait returns once the holder lets the device go" "rc=$rc: $out"
out=$(env "${lgenv[@]}" timeout 60 bash "$REPO/bin/wall.sh" wait 2>&1); rc=$?
[ "$rc" = 2 ] && ok "wall.sh wait with no device is a usage error" || no "wall.sh wait with no device is a usage error" "rc=$rc: $out"

echo
echo "device.sh, drivers.sh and wall.sh reclaim an ended session's claims first (item 197)"
# cyan · 776bb15 labelled hz's iPhone 11 at 16:57 on 3 Dec 2026 and ended; its
# label and its forwarder on port 22187 still held the phone at 23:40, and every
# call that reached the phone went back to the user. A label item 112's rules
# call not live is cleared before anything else, and its driver stopped once it
# has been idle LABEL_STALE_AFTER.
RC="$TMP/rc197"; mkdir -p "$RC/labels" "$RC/sessions" "$RC/mods/stubp" "$RC/mods/ios-device"
printf '#!/bin/sh\ncase $1 in\ndriver-scan) [ -n "${STUB_DRIVER:-}" ] && echo "$STUB_DRIVER 22187 4242" ;;\ndriver-idle) [ -n "${STUB_IDLE:-}" ] || exit 2; echo "$STUB_IDLE" ;;\ndriver-down) echo "$2" >> "$STUB_DOWN" ;;\nesac\nexit 0\n' \
  > "$RC/mods/stubp/platform.sh"
cp "$RC/mods/stubp/platform.sh" "$RC/mods/ios-device/platform.sh"
RCU=AAAA0000-1111-2222-3333-444444444444
rcenv=(TRANSPORT=local APP_ID=x MAESTRO_DRIVE_CONF=/dev/null RDIR="$RC" RMODS="$RC/mods" REPO="$TMP"
       PLATFORM=stubp MD_SESSIONS_DIR="$RC/sessions" LABEL_STALE_AFTER=60 STUB_DOWN="$RC/down"
       CLAUDE_SESSION_COLOUR=blue CLAUDE_CODE_SESSION_ID=aaaaaaa1111)
rcset() {  # rcset <by>: a label on RCU from <by>, two minutes old (stale at 60 s)
  printf 'name=com.example.app\ngroup=other\nby=%s\n' "$1" > "$RC/labels/$RCU"
  touch -d '2 minutes ago' "$RC/labels/$RCU"; rm -f "$RC/down"
}
if [ "$(date -d '2 minutes ago' +%Y-%m-%d)" = "$(date +%Y-%m-%d)" ]; then
  for s in "device.sh list" "drivers.sh list" "wall.sh status"; do
    rcset 'cyan · 776bb15'
    out=$(env "${rcenv[@]}" timeout 60 bash "$REPO/bin/${s%% *}" ${s#* } 2>&1)
    { [ ! -e "$RC/labels/$RCU" ] && grep -q "reclaimed $RCU.*cyan · 776bb15" <<< "$out" && [ ! -e "$RC/down" ]; } \
      && ok "$s clears an ended session's label with no driver, and says so" \
      || no "$s clears an ended session's label with no driver, and says so" "label $( [ -e "$RC/labels/$RCU" ] && echo kept || echo gone): $out"
  done
  rcset 'cyan · 776bb15'
  out=$(env "${rcenv[@]}" STUB_DRIVER=$RCU STUB_IDLE=22000 timeout 60 bash "$REPO/bin/device.sh" list 2>&1)
  { [ ! -e "$RC/labels/$RCU" ] && grep -qx "$RCU" "$RC/down" 2>/dev/null && grep -q 'stopped its driver on port 22187' <<< "$out"; } \
    && ok "an ended session's label is cleared and its driver, idle 6 h, stopped" \
    || no "an ended session's label is cleared and its driver, idle 6 h, stopped" "down=$(cat "$RC/down" 2>/dev/null): $out"
  rcset 'cyan · 776bb15'
  out=$(env "${rcenv[@]}" STUB_DRIVER=$RCU STUB_IDLE=10 timeout 60 bash "$REPO/bin/device.sh" list 2>&1)
  { [ -e "$RC/labels/$RCU" ] && [ ! -e "$RC/down" ]; } \
    && ok "a label whose driver was used 10 s ago is kept, and the driver left up" \
    || no "a label whose driver was used 10 s ago is kept, and the driver left up" "$out"
  rcset 'cyan · 776bb15'
  out=$(env "${rcenv[@]}" STUB_DRIVER=$RCU timeout 60 bash "$REPO/bin/device.sh" list 2>&1)
  { [ -e "$RC/labels/$RCU" ] && [ ! -e "$RC/down" ]; } \
    && ok "a label whose driver is up, on a platform that cannot say when it was used, is kept" \
    || no "a label whose driver is up, on a platform that cannot say when it was used, is kept" "$out"
  rcset 'cyan · 776bb15'
  printf '{"pid":1,"sessionId":"776bb150-0000-4000-8000-000000000000","status":"idle"}\n' > "$RC/sessions/1.json"
  out=$(env "${rcenv[@]}" timeout 60 bash "$REPO/bin/device.sh" list 2>&1)
  [ -e "$RC/labels/$RCU" ] && ok "a label whose session is running on this machine is kept" \
    || no "a label whose session is running on this machine is kept" "$out"
  rm -f "$RC/sessions/1.json"
  rcset 'blue · aaaaaaa'
  out=$(env "${rcenv[@]}" timeout 60 bash "$REPO/bin/device.sh" list 2>&1)
  [ -e "$RC/labels/$RCU" ] && ok "this session's own label is kept" || no "this session's own label is kept" "$out"
  printf 'name=com.example.app\ngroup=other\nby=cyan \xc2\xb7 776bb15\n' > "$RC/labels/$RCU"
  out=$(env "${rcenv[@]}" timeout 60 bash "$REPO/bin/device.sh" list 2>&1)
  [ -e "$RC/labels/$RCU" ] && ok "a label written just now is kept" || no "a label written just now is kept" "$out"
  # Seen live 4 Dec 2026: drivers.sh, on the simulator module, cleared cyan's
  # label on the iPhone 11 and left its forwarder on 22187 up, because only the
  # ios-device module's scan sees a phone's forwarder.
  mkdir -p "$RC/mods/simq"; printf '#!/bin/sh\nexit 0\n' > "$RC/mods/simq/platform.sh"
  rcset 'cyan · 776bb15'
  out=$(env "${rcenv[@]}" PLATFORM=simq STUB_DRIVER=$RCU STUB_IDLE=22000 timeout 60 bash "$REPO/bin/drivers.sh" list 2>&1)
  { [ ! -e "$RC/labels/$RCU" ] && grep -qx "$RCU" "$RC/down" 2>/dev/null && grep -q 'stopped its driver on port 22187' <<< "$out"; } \
    && ok "drivers.sh on the simulator module also stops an ended session's idle phone forwarder" \
    || no "drivers.sh on the simulator module also stops an ended session's idle phone forwarder" "down=$(cat "$RC/down" 2>/dev/null): $out"
  rcset 'cyan · 776bb15'
  out=$(env "${rcenv[@]}" PLATFORM=simq STUB_DRIVER=$RCU STUB_IDLE=10 timeout 60 bash "$REPO/bin/drivers.sh" list 2>&1)
  { [ -e "$RC/labels/$RCU" ] && [ ! -e "$RC/down" ]; } \
    && ok "and keeps a label whose phone forwarder was used 10 s ago" \
    || no "and keeps a label whose phone forwarder was used 10 s ago" "$out"
  # Seen live the same day: the label went first, so cyan's forwarder had no
  # label left to be reclaimed through, and ran on with nobody's claim on it.
  rm -f "$RC/labels/"* "$RC/down"
  out=$(env "${rcenv[@]}" PLATFORM=simq STUB_DRIVER=$RCU STUB_IDLE=22000 timeout 60 bash "$REPO/bin/drivers.sh" list 2>&1)
  { grep -qx "$RCU" "$RC/down" 2>/dev/null && grep -q "stopped the driver on $RCU, port 22187, which no label claims and nothing has used for 366 min" <<< "$out"; } \
    && ok "an unlabelled driver idle for LABEL_STALE_AFTER is stopped and said so" \
    || no "an unlabelled driver idle for LABEL_STALE_AFTER is stopped and said so" "down=$(cat "$RC/down" 2>/dev/null): $out"
  rm -f "$RC/down"
  out=$(env "${rcenv[@]}" PLATFORM=simq STUB_DRIVER=$RCU STUB_IDLE=10 timeout 60 bash "$REPO/bin/drivers.sh" list 2>&1)
  [ ! -e "$RC/down" ] && ok "an unlabelled driver used 10 s ago is left up" || no "an unlabelled driver used 10 s ago is left up" "$out"
  out=$(env "${rcenv[@]}" PLATFORM=simq STUB_DRIVER=$RCU timeout 60 bash "$REPO/bin/drivers.sh" list 2>&1)
  [ ! -e "$RC/down" ] && ok "an unlabelled driver whose use the platform cannot say is left up" \
    || no "an unlabelled driver whose use the platform cannot say is left up" "$out"
else
  ok "reclaim tests skipped: two minutes ago was yesterday"
fi

# Item 197 part 1: a session's claims end with it. The SessionEnd hook runs
# `drivers.sh release`, which clears the labels this session wrote and stops the
# phone forwarders device.sh up recorded for it, except on a device another
# session has labelled since.
rm -f "$RC/labels/"* "$RC/down"
P1=BBBB0000-1111-2222-3333-444444444444; P2=CCCC0000-1111-2222-3333-444444444444
printf 'name=a\ngroup=g\nby=blue \xc2\xb7 aaaaaaa\n' > "$RC/labels/$P1"
printf 'name=b\ngroup=g\nby=cyan \xc2\xb7 776bb15\n' > "$RC/labels/$P2"
printf 'name=c\ngroup=g\nby=blue \xc2\xb7 aaaaaaa\n' > "$RC/labels/$RCU"
mkdir -p "$RC/claims"; printf '%s\n%s\n' "$P1" "$P2" > "$RC/claims/blue____aaaaaaa"
out=$(env "${rcenv[@]}" timeout 60 bash "$REPO/bin/drivers.sh" release 2>&1); rc=$?
{ [ "$rc" = 0 ] && [ ! -e "$RC/labels/$P1" ] && [ ! -e "$RC/labels/$RCU" ] && [ -e "$RC/labels/$P2" ]; } \
  && ok "drivers.sh release clears this session's labels and no other's" \
  || no "drivers.sh release clears this session's labels and no other's" "rc=$rc labels=$(ls "$RC/labels" | tr '\n' ' '): $out"
{ grep -qx "$P1" "$RC/down" 2>/dev/null && ! grep -qx "$P2" "$RC/down" && [ ! -e "$RC/claims/blue____aaaaaaa" ]; } \
  && ok "and stops the forwarders it started, except on a device another session has labelled since" \
  || no "and stops the forwarders it started, except on a device another session has labelled since" "down=$(cat "$RC/down" 2>/dev/null | tr '\n' ' ') claims=$(ls "$RC/claims")"
out=$(env "${rcenv[@]}" timeout 60 bash "$REPO/bin/drivers.sh" release 2>&1); rc=$?
[ "$rc" = 0 ] && ok "drivers.sh release with nothing held does nothing and succeeds" \
  || no "drivers.sh release with nothing held does nothing and succeeds" "rc=$rc: $out"
_up=$(sed -n '/^  up)/,/^    ;;/p' "$REPO/bin/device.sh")
r=$(printf '%s\n' "$_up" | grep -n '_register "$udid" "$port"' | cut -d: -f1)
c=$(printf '%s\n' "$_up" | grep -n '_claim_forwarder "$udid"' | cut -d: -f1)
{ [ -n "$c" ] && [ -n "$r" ] && [ "$c" -gt "$r" ]; } \
  && ok "device.sh up records the forwarder it started as this session's" \
  || no "device.sh up records the forwarder it started as this session's" "register at ${r:-none}, claim at ${c:-none}"
rl=$(grep -n 'DRIVERS" release' "$REPO/hooks/rig-down-on-end.sh" | head -1 | cut -d: -f1)
dl=$(grep -n 'DRIVERS" rig down' "$REPO/hooks/rig-down-on-end.sh" | head -1 | cut -d: -f1)
{ [ -n "$rl" ] && [ -n "$dl" ] && [ "$rl" -lt "$dl" ]; } \
  && ok "the SessionEnd hook releases this session's claims, before the rig and the bridge go" \
  || no "the SessionEnd hook releases this session's claims, before the rig and the bridge go" "release at ${rl:-none}, rig down at ${dl:-none}"

echo
echo "the hook refuses changing what the build gate reads (item 182)"
for c in 'HOME=/tmp/x ~/.claude/skills/maestro-drive/bin/driver.sh script a.journey' \
         'env -u CLAUDE_CODE_SESSION_ID ~/.claude/skills/maestro-drive/bin/driver.sh script a.journey' \
         'env -i PATH=$PATH bash ~/.claude/skills/maestro-drive/bin/driver.sh script a.journey' \
         'unset CLAUDE_CODE_SESSION_ID; ~/.claude/skills/maestro-drive/bin/driver.sh script a.journey' \
         'CLAUDE_CODE_SESSION_ID= ~/.claude/skills/maestro-drive/bin/driver.sh script a.journey'; do
  [ "$(hk s182 "$c")" = 2 ] && ok "hook refuses: $c" || no "hook refuses: $c" "passed"
done
[ "$(hk s182 'DEV=abc ~/.claude/skills/maestro-drive/bin/driver.sh script a.journey')" = 0 ] \
  && ok "hook still allows DEV=<udid> before driver.sh" || no "hook still allows DEV=<udid> before driver.sh" "refused"
# Item 187: build.sh's source gate runs only in a session, so the same games get round it.
for c in 'env -u CLAUDE_CODE_SESSION_ID ~/.claude/skills/maestro-drive/bin/build.sh' \
         'CLAUDE_CODE_SESSION_ID= ~/.claude/skills/maestro-drive/bin/build.sh --no-install'; do
  [ "$(hk s187 "$c")" = 2 ] && ok "hook refuses: $c" || no "hook refuses: $c" "passed"
done
[ "$(hk s187 'DEV=abc ~/.claude/skills/maestro-drive/bin/build.sh')" = 0 ] \
  && ok "hook still allows DEV=<udid> before build.sh" || no "hook still allows DEV=<udid> before build.sh" "refused"

echo
echo "a failed journey locks the session's driving until the user clears it (item 181)"
LK="$TMP/locks"; LOCKH="$REPO/hooks/journey-lock.sh"
LF="$TMP/failed"; mkdir -p "$LF"
lpost(){ # lpost <session> <command> <output>
  python3 -c 'import json,sys; print(json.dumps({"session_id":sys.argv[1],"cwd":"/p","tool_name":"Bash","tool_input":{"command":sys.argv[2]},"tool_response":{"stdout":sys.argv[3],"stderr":""}}))' "$1" "$2" "$3" \
    | MD_LOCK_DIR="$LK" MD_FAILED_DIR="$LF" bash "$LOCKH" post >/dev/null 2>&1
}
lpre(){ # lpre <session> <tool> <command-or-path>
  python3 -c '
import json,sys
s,t,v=sys.argv[1:4]
inp={"command":v} if t=="Bash" else {"file_path":v}
print(json.dumps({"session_id":s,"cwd":"/p","tool_name":t,"tool_input":inp}))' "$1" "$2" "$3" \
    | MD_LOCK_DIR="$LK" bash "$LOCKH" pre >/dev/null 2>&1; echo $?
}
D='~/.claude/skills/maestro-drive/bin/driver.sh'
lpost s-ok 'driver.sh script 00-login.journey' '== 00-login.journey
  ok   00-login.journey:4  tapon "^SUBMIT$"'
[ -e "$LK/s-ok" ] && no "a passing journey writes no lock" "locked" || ok "a passing journey writes no lock"
lpost s-fail 'S=x; $S/bin/driver.sh script 00-login.journey 01-setup.journey' '== 00-login.journey
journey: FAILED at /p/maestro/journeys/00-login.journey:17 — type "^Enter The PIN$" ${APP_PIN}'
grep -q '"line": 17' "$LK/s-fail" 2>/dev/null \
  && ok "journey: FAILED writes a lock naming the journey and line" \
  || no "journey: FAILED writes a lock naming the journey and line" "$(cat "$LK/s-fail" 2>&1)"
lpost s-other 'grep FAILED log.txt' 'journey: FAILED at x.journey:3'
[ -e "$LK/s-other" ] && no "FAILED in output that is not a driver.sh call writes no lock" "locked" \
  || ok "FAILED in output that is not a driver.sh call writes no lock"
# Output piped away: driver.sh's marker file still locks, for its own session only.
printf 'journey: FAILED at /p/maestro/journeys/02-search.journey:9 — tapon "^Go$"\n' > "$LF/s-pipe.4242.9"
printf 'journey: FAILED at /p/x.journey:1 — tapon "^X$"\n' > "$LF/s-elsewhere.4243.1"
lpost s-pipe "$D script 02-search.journey | tail -1" '  ok   02-search.journey:8  expect "^Results$"'
grep -q '"line": 9' "$LK/s-pipe" 2>/dev/null \
  && ok "a failure piped through tail still locks, from driver.sh's marker" \
  || no "a failure piped through tail still locks, from driver.sh's marker" "$(ls "$LK" "$LF")"
[ -e "$LF/s-pipe.4242.9" ] && no "the marker is removed once read" "still there" || ok "the marker is removed once read"
[ -e "$LK/s-elsewhere" ] && no "another session's marker does not lock this one" "locked" \
  || { [ -e "$LF/s-elsewhere.4243.1" ] && ok "another session's marker does not lock this one, and is left for it" \
       || no "another session's marker does not lock this one, and is left for it" "consumed"; }
rm -f "$LK/s-pipe"
D='~/.claude/skills/maestro-drive/bin/driver.sh'
for c in "$D script 00-login.journey" "$D tapon '^SUBMIT\$'" "$D launch" "$REPO/bin/drivers.sh up X" \
         "$REPO/bin/build.sh" "ssh mac-home xcrun simctl launch booted x" "mac.sh 'ls'" \
         "maestro test flow.yaml" "curl http://m:22087/touch" "cat ~/.claude/skills/maestro-drive/bin/resolve.py"; do
  [ "$(lpre s-fail Bash "$c")" = 2 ] && ok "locked: refused: $c" || no "locked: refused: $c" "passed"
done
for c in "$D tree" "$D find '^SUBMIT\$' --explain" "$D nodes | head" "$D shot /x.png" "git status" \
         "cat ~/.claude/skills/maestro-drive/reference/journeys.md"; do
  [ "$(lpre s-fail Bash "$c")" = 0 ] && ok "locked: still allowed: $c" || no "locked: still allowed: $c" "refused"
done
# The lock's tool list (BACKLOG item 189): each runner module names its own
# build and device tools with `raw-tools`, and the hook reads every module, so
# a React Native or Android session's tools are refused like Flutter's and iOS's.
for c in "npx react-native run-ios" "npx expo start" "cd android && ./gradlew installDebug" \
         "adb install app.apk" "flutter run -d x" "xcrun simctl boot x" "pod install"; do
  [ "$(lpre s-fail Bash "$c")" = 2 ] && ok "locked: refused: $c" || no "locked: refused: $c" "passed"
done
grep -nE "LOCKED_BASH|^    r\"" "$REPO/hooks/journey-lock.py" \
  | grep -qiE 'flutter|xcrun|simctl|xcodebuild|adb|emulator|idb|gradle|expo' \
  && no "the lock hook names no framework or platform tool itself" "$(grep -n 'xcrun' "$REPO/hooks/journey-lock.py")" \
  || ok "the lock hook names no framework or platform tool itself"
for m in "$REPO"/runners/*/framework.sh "$REPO"/runners/*/platform.sh; do
  case "$m" in */TEMPLATE/*) continue ;; esac
  t=$(sh "$m" raw-tools 2>/dev/null); rc=$?
  [ "$rc" = 0 ] && [ -n "$t" ] && ok "raw-tools answers: ${m#$REPO/}" || no "raw-tools answers: ${m#$REPO/}" "rc=$rc"
done
lmcp(){ # lmcp <session> <tool> <json-input>
  printf '{"session_id":"%s","cwd":"/p","tool_name":"%s","tool_input":%s}' "$1" "$2" "$3" \
    | MD_LOCK_DIR="$LK" bash "$LOCKH" pre >/dev/null 2>&1; echo $?
}
[ "$(lmcp s-fail mcp__maestro-mac__run '{"device_id":"x","yaml":"- tapOn: Go"}')" = 2 ] \
  && ok "locked: the maestro-mac run tool is refused" || no "locked: the maestro-mac run tool is refused" "passed"
[ "$(lmcp s-fail mcp__maestro-mac__inspect_screen '{"device_id":"x"}')" = 0 ] \
  && ok "locked: inspect_screen still allowed" || no "locked: inspect_screen still allowed" "refused"
[ "$(lmcp s-fail mcp__maestro-bridge__bridge '{"action":"start"}')" = 2 ] \
  && ok "locked: starting the bridge helper is refused" || no "locked: starting the bridge helper is refused" "passed"
[ "$(lmcp s-fail mcp__maestro-bridge__bridge '{"action":"stop"}')" = 0 ] \
  && ok "locked: stopping the bridge helper is allowed" || no "locked: stopping the bridge helper is allowed" "refused"
[ "$(lpre s-fail Bash 'echo x > /tmp/maestro-bridge-ab12/control')" = 2 ] \
  && ok "locked: a Bash call into the bridge directory is refused" || no "locked: a Bash call into the bridge directory is refused" "passed"
[ "$(lpre s-fail Read "$HOME/.claude/skills/maestro-drive/bin/resolve.py")" = 2 ] \
  && ok "locked: the Read tool on the toolkit's source is refused" \
  || no "locked: the Read tool on the toolkit's source is refused" "passed"
[ "$(lpre s-fail Read "$HOME/.claude/skills/maestro-drive/SKILL.md")" = 0 ] \
  && ok "locked: the Read tool on the docs is allowed" \
  || no "locked: the Read tool on the docs is allowed" "refused"
[ "$(lpre s-ok Bash "$D tapon '^SUBMIT\$'")" = 0 ] \
  && ok "another session without a lock is not affected" \
  || no "another session without a lock is not affected" "refused"
# The lock is never Claude's to touch, locked or not.
[ "$(lpre s-ok Write "$LK/s-fail")" = 2 ] \
  && ok "the Write tool on a lock file is refused" || no "the Write tool on a lock file is refused" "passed"
[ "$(lpre s-ok Bash "rm $LK/s-fail")" = 2 ] \
  && ok "a Bash call naming the lock directory is refused" || no "a Bash call naming the lock directory is refused" "passed"
[ "$(lpre s-ok Bash "bash ~/.claude/skills/maestro-drive/bin/unlock.sh --all")" = 2 ] \
  && ok "a Bash call naming unlock.sh is refused" || no "a Bash call naming unlock.sh is refused" "passed"
# unlock.sh, run by the user, lists and clears.
ul=$(MD_LOCK_DIR="$LK" bash "$REPO/bin/unlock.sh" 2>&1)
case "$ul" in *"s-fail"*"00-login.journey line 17"*) ok "unlock.sh lists the lock with its journey and line" ;;
  *) no "unlock.sh lists the lock with its journey and line" "$ul" ;; esac
MD_LOCK_DIR="$LK" bash "$REPO/bin/unlock.sh" s-fail >/dev/null 2>&1
[ -e "$LK/s-fail" ] && no "unlock.sh <session> clears it" "still there" || ok "unlock.sh <session> clears it"
[ "$(lpre s-fail Bash "$D tapon '^SUBMIT\$'")" = 0 ] \
  && ok "once cleared, the session drives again" || no "once cleared, the session drives again" "refused"


echo
echo "draft journeys: exploring without a lock, promotion by the user, a fitness record (item 191)"
DJ="$TMP/dj/maestro/journeys"; mkdir -p "$DJ/drafts"
# A draft's failure writes no lock; a promoted journey's failure still does,
# including one a draft includes to reach its starting screen.
lpost s-draft "$D script drafts/new-thing.journey" "journey: FAILED at $DJ/drafts/new-thing.journey:3 — tapon \"^Nope\$\""
[ -e "$LK/s-draft" ] && no "a failed draft writes no lock" "locked" || ok "a failed draft writes no lock"
lpost s-draftinc "$D script drafts/new-thing.journey" "journey: FAILED at $DJ/00-login.journey:4 — tapon \"^SUBMIT\$\""
[ -e "$LK/s-draftinc" ] && ok "a promoted journey failing inside a draft still locks" \
  || no "a promoted journey failing inside a draft still locks" "no lock"
rm -f "$LK/s-draftinc"
[ "$(lpre s-ok Bash "bash ~/.claude/skills/maestro-drive/bin/promote.sh new-thing")" = 2 ] \
  && ok "a Bash call naming promote.sh is refused" || no "a Bash call naming promote.sh is refused" "passed"

# journey.sh new writes a draft that starts by stating its screen.
JS="$REPO/bin/journey.sh"
out=$(JOURNEY_DIR="$DJ" bash "$JS" new basket-edit '^Basket$' 2>&1); rc=$?
{ [ "$rc" = 0 ] && grep -qx 'expect "^Basket\$"' "$DJ/drafts/basket-edit.journey"; } \
  && ok "journey.sh new writes drafts/<name>.journey opening with expect" \
  || no "journey.sh new writes drafts/<name>.journey opening with expect" "rc=$rc: $out"
JOURNEY_DIR="$DJ" bash "$JS" new basket-edit '^Basket$' >/dev/null 2>&1 \
  && no "journey.sh new refuses a draft that exists" "it wrote" || ok "journey.sh new refuses a draft that exists"
printf 'expect "^Home$"\n' > "$DJ/00-login.journey"
JOURNEY_DIR="$DJ" bash "$JS" new 00-login '^Home$' >/dev/null 2>&1 \
  && no "journey.sh new refuses a name a promoted journey has" "it wrote" \
  || ok "journey.sh new refuses a name a promoted journey has"
JOURNEY_DIR="$DJ" bash "$JS" draft 00-login >/dev/null 2>&1
cmp -s "$DJ/00-login.journey" "$DJ/drafts/00-login.journey" \
  && ok "journey.sh draft copies a promoted journey into drafts for repair" \
  || no "journey.sh draft copies a promoted journey into drafts for repair" "$(ls "$DJ/drafts")"
rm -f "$DJ/drafts/00-login.journey"

# A draft includes a promoted journey by its bare name.
DB2="$TMP/dbin191"; cp -r "$DBIN" "$DB2"; cp "$REPO/bin/journeyrec.py" "$REPO/bin/buildgate.py" "$DB2/"
sed -i 's|JOURNEY_DIR=/tmp/none|JOURNEY_DIR=${JOURNEY_DIR:-/tmp/none}|' "$DB2/lib.sh"
# The build gate runs in a session: this stub reports an installed build, and the
# session's HOME carries the user's confirmation of it.
printf '%s\n' "_ssh(){ case \"\$*\" in *installed-info*) printf 'container=/c\\nepoch=7\\n' ;; esac; return 0; }" >> "$DB2/lib.sh"
echo '_mac(){ _ssh "$*"; }' >> "$DB2/lib.sh"
echo '_dev(){ printf "%s" "$DEV"; }' >> "$DB2/lib.sh"
echo 'PLATFORM_SH=/tmp/none/platform.sh' >> "$DB2/lib.sh"
printf 'container=/c\nepoch=7\n' | HOME="$TMP/fh-s" python3 "$REPO/bin/buildgate.py" confirm test.app stub x >/dev/null
printf 'log base reached\n' > "$DJ/base.journey"
printf 'include base.journey\nlog after\n' > "$DJ/drafts/uses-base.journey"
out=$(PATH="$TMP/stub:$PATH" FIXTURE="$FIX/iphone-portrait-keyboard-up.json" JOURNEY_DIR="$DJ" \
      HOME="$TMP/fh" bash "$DB2/driver.sh" script drafts/uses-base.journey 2>&1); rc=$?
{ [ "$rc" = 0 ] && grep -q 'base reached' <<< "$out"; } \
  && ok "a draft's include of a bare name finds the promoted journey" \
  || no "a draft's include of a bare name finds the promoted journey" "rc=$rc: $out"

# driver.sh asks the framework once and passes the answer to resolve.py (item 188).
DB3="$TMP/dbin188"; cp -r "$DBIN" "$DB3"
echo '_ssh(){ case "$*" in *frame-correction*) return "${FC_RC:-0}" ;; esac; return 0; }' >> "$DB3/lib.sh"
echo '_mac(){ _ssh "$*"; }' >> "$DB3/lib.sh"
echo 'FRAMEWORK_SH=/tmp/none/framework.sh; REPO=/r; LDIR=${LDIR:-/tmp/none}' >> "$DB3/lib.sh"
mkdir -p "$TMP/ld188a" "$TMP/ld188b" "$TMP/stub188"
# the fixture's screen is an iPhone 16's, 393x852
cat > "$TMP/stub188/curl" <<'CURLSH'
#!/usr/bin/env bash
for a in "$@"; do case "$a" in http*) url=$a ;; esac; done
case "$url" in
  */status)          printf '200' ;;
  */isScreenStatic)  printf '{"isScreenStatic":true}' ;;
  */deviceInfo)      printf '{"widthPoints":393,"heightPoints":852}' ;;
  */viewHierarchy)   cat "$FIXTURE" ;;
  */keyboard)        printf '{"isKeyboardVisible":false}' ;;
  *)                 printf '{}' ;;
esac
CURLSH
chmod +x "$TMP/stub188/curl"
pt=$(PATH="$TMP/stub188:$PATH" CURL_LOG="$TMP/curl188.log" FIXTURE="$W178" FC_RC=1 LDIR="$TMP/ld188a" \
     bash "$DB3/driver.sh" point '^SUBMIT$' 2>&1)
pt2=$(PATH="$TMP/stub188:$PATH" CURL_LOG="$TMP/curl188.log" FIXTURE="$W178" FC_RC=0 LDIR="$TMP/ld188b" \
     bash "$DB3/driver.sh" point '^SUBMIT$' 2>&1)
{ grep -q '196.5 550.2' <<< "$pt2" && ! grep -q '196.5 550.2' <<< "$pt"; } \
  && ok "driver.sh applies item 178's rules only when the framework asks for correction" \
  || no "driver.sh applies item 178's rules only when the framework asks for correction" "no-correction: $pt | correction: $pt2"

# The fitness record. Outside a session driver.sh writes it directly; in a
# session it leaves a marker the hook writes from (the sandbox cannot write home).
st=$(HOME="$TMP/fh" python3 "$REPO/bin/journeyrec.py" status "$DJ" test.app 2>&1)
grep -qE '^drafts/uses-base\.journey +draft +passed' <<< "$st" \
  && ok "a full pass outside a session is recorded" || no "a full pass outside a session is recorded" "$st"
FM="$TMP/fmarks"; mkdir -p "$FM"
out=$(PATH="$TMP/stub:$PATH" FIXTURE="$FIX/iphone-portrait-keyboard-up.json" JOURNEY_DIR="$DJ" \
      HOME="$TMP/fh-s" CLAUDE_CODE_SESSION_ID=s-fit MD_FITNESS_DIR="$FM" \
      bash "$DB2/driver.sh" script base.journey 2>&1); rc=$?
[ -n "$(ls "$FM" 2>/dev/null)" ] && [ ! -d "$TMP/fh-s/.local/state/maestro-drive/journeys" ] \
  && ok "in a session the pass goes to a marker, not to the state folder" \
  || no "in a session the pass goes to a marker, not to the state folder" "rc=$rc marks=$(ls "$FM") $out"
python3 -c 'import json,sys; print(json.dumps({"session_id":"s-fit","cwd":"/p","tool_name":"Bash","tool_input":{"command":"driver.sh script base.journey"},"tool_response":{"stdout":"  ok","stderr":""}}))' \
  | HOME="$TMP/fh-s" MD_LOCK_DIR="$LK" MD_FAILED_DIR="$LF" MD_FITNESS_DIR="$FM" bash "$LOCKH" post >/dev/null 2>&1
st=$(HOME="$TMP/fh-s" python3 "$REPO/bin/journeyrec.py" status "$DJ" test.app 2>&1)
grep -qE '^base\.journey +not promoted +passed' <<< "$st" && [ -z "$(ls "$FM")" ] \
  && ok "the hook writes the session's marker into the record and removes it" \
  || no "the hook writes the session's marker into the record and removes it" "$st | $(ls "$FM")"

# The four states, against the build the user confirmed for the device.
RJ="$TMP/rj/maestro/journeys"; mkdir -p "$RJ"; RH="$TMP/rh"
for n in cur old bad never; do printf 'log %s\n' "$n" > "$RJ/$n.journey"; done
printf 'container=/c\nepoch=200\nversion=1\nbuild=2\n' | HOME="$RH" python3 "$REPO/bin/buildgate.py" confirm test.app devA x >/dev/null
rec(){ HOME="$RH" python3 "$REPO/bin/journeyrec.py" record "$RJ" "$RJ/$1.journey" test.app devA "$2" "$3"; }
rec cur pass 'container=/c epoch=200 version=1 build=2'
rec old pass 'container=/c epoch=100 version=1 build=1'
rec bad pass 'container=/c epoch=200 version=1 build=2'; rec bad fail 'container=/c epoch=200 version=1 build=2'
st=$(HOME="$RH" python3 "$REPO/bin/journeyrec.py" status "$RJ" test.app 2>&1)
for want in 'cur\.journey .* passed on the confirmed build' 'old\.journey .* passed on an older build only' \
            'bad\.journey .* failed' 'never\.journey .* never run'; do
  grep -qE "^$want" <<< "$st" && ok "status: $want" || no "status: $want" "$st"
done
printf 'log cur edited\n' > "$RJ/cur.journey"
st=$(HOME="$RH" python3 "$REPO/bin/journeyrec.py" status "$RJ" test.app 2>&1)
grep -qE '^cur\.journey .* never run' <<< "$st" \
  && ok "an edited journey's old passes do not count" || no "an edited journey's old passes do not count" "$st"

# promote.sh, run by the user: it runs the draft itself on the confirmed build,
# and only a full pass moves it out of drafts and records the promotion.
PJ="$TMP/pj/maestro/journeys"; mkdir -p "$PJ/drafts"; PH="$TMP/ph"
printf 'log one\n' > "$PJ/drafts/flow-a.journey"
pr(){ # pr <installed-info> <run-rc> <args...>
  local info=$1 rrc=$2; shift 2
  HOME="$PH" JOURNEY_DIR="$PJ" APP_ID=test.app DEV=devA bash -c '
    . "$1"; INFO=$2; RRC=$3
    _installed_info(){ printf "%s\n" "$INFO"; }; _run_draft(){ return "$RRC"; }
    shift 3; _promote "$@"' _ "$REPO/bin/promote.sh" "$info" "$rrc" "$@" 2>&1
}
INF=$'container=/c\nepoch=200\nversion=1\nbuild=2'
out=$(pr "$INF" 0 flow-a); rc=$?
[ "$rc" != 0 ] && [ -e "$PJ/drafts/flow-a.journey" ] \
  && ok "promote refuses when no build is confirmed" || no "promote refuses when no build is confirmed" "rc=$rc: $out"
printf '%s\n' "$INF" | HOME="$PH" python3 "$REPO/bin/buildgate.py" confirm test.app devA x >/dev/null
out=$(pr "$INF" 1 flow-a); rc=$?
[ "$rc" != 0 ] && [ -e "$PJ/drafts/flow-a.journey" ] && [ ! -e "$PJ/flow-a.journey" ] \
  && ok "promote refuses a draft whose run fails" || no "promote refuses a draft whose run fails" "rc=$rc: $out"
out=$(pr $'container=/c\nepoch=999\nversion=1\nbuild=3' 0 flow-a); rc=$?
[ "$rc" != 0 ] && [ -e "$PJ/drafts/flow-a.journey" ] \
  && ok "promote refuses when the installed build is not the confirmed one" \
  || no "promote refuses when the installed build is not the confirmed one" "rc=$rc: $out"
out=$(pr "$INF" 0 flow-a); rc=$?
st=$(HOME="$PH" python3 "$REPO/bin/journeyrec.py" status "$PJ" test.app 2>&1)
{ [ "$rc" = 0 ] && [ -e "$PJ/flow-a.journey" ] && [ ! -e "$PJ/drafts/flow-a.journey" ] \
  && grep -qE '^flow-a\.journey +promoted +passed on the confirmed build' <<< "$st"; } \
  && ok "a passing draft is promoted, recorded and passed on the confirmed build" \
  || no "a passing draft is promoted, recorded and passed on the confirmed build" "rc=$rc: $out | $st"
printf 'log two\n' > "$PJ/drafts/flow-a.journey"
out=$(pr "$INF" 0 flow-a); rc=$?
[ "$rc" != 0 ] && grep -qx 'log one' "$PJ/flow-a.journey" \
  && ok "promote will not replace a promoted journey without --replace" \
  || no "promote will not replace a promoted journey without --replace" "rc=$rc: $out"
out=$(pr "$INF" 0 flow-a --replace); rc=$?
[ "$rc" = 0 ] && grep -qx 'log two' "$PJ/flow-a.journey" \
  && ok "promote --replace replaces it" || no "promote --replace replaces it" "rc=$rc: $out"
printf 'log changed by a session\n' > "$PJ/flow-a.journey"
st=$(HOME="$PH" python3 "$REPO/bin/journeyrec.py" status "$PJ" test.app 2>&1)
grep -qE '^flow-a\.journey +changed since promotion' <<< "$st" \
  && ok "status shows a promoted journey changed since promotion" \
  || no "status shows a promoted journey changed since promotion" "$st"


echo
echo "journey -> Maestro flow export (item 100)"
XJ="$TMP/xj/maestro/journeys"; mkdir -p "$XJ"; XH="$TMP/xh"
cat > "$XJ/00-login.journey" <<'J'
# login
expect "^Sign in$" 10
J
cat > "$XJ/05-basket.journey" <<'J'
include 00-login.journey
tapon "^Basket$"
tapon? "^Dismiss$"
type "^Search$" "LOC1"
key return
expect "^LOC1$"
expect-not "Loading" 5
type "^Passcode$" ${APP_PIN}
scrollto "^Item 9$" up
swipe 10 20 30 40 0.5
dismiss
log checking the total
expect "^SUBMIT$" disabled
include-if "^Cookie banner$" 00-login.journey
launch
J
for f in 00-login 05-basket; do
  HOME="$XH" python3 "$REPO/bin/journeyrec.py" promote "$XJ" "$XJ/$f.journey" test.app devA ''
done
EX="$REPO/bin/export-flow.py"
out=$(HOME="$XH" python3 "$EX" "$XJ" 05-basket test.app --frame-correction 0 2>&1); rc=$?
want='appId: test.app
---
- extendedWaitUntil:
    visible:
      text: "Sign in"
    timeout: 10000
- tapOn:
    text: "Basket"
    retryTapIfNoChange: true
- tapOn:
    text: "Dismiss"
    optional: true
- tapOn:
    text: "Search"
    retryTapIfNoChange: true
- inputText: "LOC1"
- assertVisible:
    text: "LOC1"
- pressKey: Enter
- assertVisible:
    text: "LOC1"
- extendedWaitUntil:
    notVisible:
      text: ".*Loading.*"
    timeout: 5000
- tapOn:
    text: "Passcode"
    retryTapIfNoChange: true
- inputText: "${APP_PIN}"
- scrollUntilVisible:
    element:
      text: "Item 9"
    direction: UP
- swipe:
    start: "10,20"
    end: "30,40"
    duration: 500
- hideKeyboard
# checking the total
- assertVisible:
    text: "SUBMIT"
    enabled: false
- runFlow:
    when:
      visible:
        text: "Cookie banner"
    commands:
      - extendedWaitUntil:
          visible:
            text: "Sign in"
          timeout: 10000
- launchApp'
body=$(printf '%s\n' "$out" | grep -v -e '^# exported from' -e '^# by maestro-drive')
[ "$rc" = 0 ] && [ "$body" = "$want" ] && ok "export converts every mapped verb and inlines includes" \
  || no "export converts every mapped verb and inlines includes" "rc=$rc: $(diff <(printf '%s\n' "$want") <(printf '%s\n' "$body") | head -20)"
h=$(sha256sum "$XJ/05-basket.journey" | cut -d' ' -f1)
grep -qx "# exported from 05-basket.journey sha256 $h" <<< "$out" \
  && ok "the flow names its journey and the journey's hash" || no "the flow names its journey and the journey's hash" "$(head -3 <<< "$out")"
out=$(HOME="$XH" python3 "$EX" "$XJ" 05-basket test.app --frame-correction 1 2>&1); rc=$?
[ "$rc" != 0 ] && grep -qi 'frame' <<< "$out" && ok "export refuses an app whose frames need correcting" \
  || no "export refuses an app whose frames need correcting" "rc=$rc: $out"
printf 'expect "^A$"\nwait 2\n' > "$XJ/06-wait.journey"
HOME="$XH" python3 "$REPO/bin/journeyrec.py" promote "$XJ" "$XJ/06-wait.journey" test.app devA ''
out=$(HOME="$XH" python3 "$EX" "$XJ" 06-wait test.app --frame-correction 0 2>&1); rc=$?
[ "$rc" != 0 ] && grep -q '06-wait.journey:2' <<< "$out" && ok "export refuses a verb with no equivalent, naming the line" \
  || no "export refuses a verb with no equivalent, naming the line" "rc=$rc: $out"
printf 'expect "^B$"\n' > "$XJ/07-unpromoted.journey"
out=$(HOME="$XH" python3 "$EX" "$XJ" 07-unpromoted test.app --frame-correction 0 2>&1); rc=$?
[ "$rc" != 0 ] && grep -q 'not promoted' <<< "$out" && ok "export refuses a journey that is not promoted" \
  || no "export refuses a journey that is not promoted" "rc=$rc: $out"
printf 'log edited\n' >> "$XJ/00-login.journey"
out=$(HOME="$XH" python3 "$EX" "$XJ" 05-basket test.app --frame-correction 0 2>&1); rc=$?
[ "$rc" != 0 ] && grep -q '00-login.journey' <<< "$out" && ok "export refuses when an included journey changed since promotion" \
  || no "export refuses when an included journey changed since promotion" "rc=$rc: $out"
XF="$TMP/xflows"
out=$(HOME="$XH" JOURNEY_DIR="$XJ" FLOW_DIR="$XF" APP_ID=test.app MD_FRAME_CORRECTION=0 \
      bash "$REPO/bin/journey.sh" export 06-wait 2>&1); rc=$?
[ "$rc" != 0 ] && [ ! -e "$XF/06-wait.yaml" ] && ok "journey.sh export writes nothing when the export refuses" \
  || no "journey.sh export writes nothing when the export refuses" "rc=$rc: $out"
printf 'expect "^C$"\ntapon "^Go$"\n' > "$XJ/08-go.journey"
HOME="$XH" python3 "$REPO/bin/journeyrec.py" promote "$XJ" "$XJ/08-go.journey" test.app devA ''
out=$(HOME="$XH" JOURNEY_DIR="$XJ" FLOW_DIR="$XF" APP_ID=test.app MD_FRAME_CORRECTION=0 \
      bash "$REPO/bin/journey.sh" export 08-go 2>&1); rc=$?
[ "$rc" = 0 ] && grep -q '^appId: test.app$' "$XF/08-go.yaml" 2>/dev/null && grep -q 'text: "Go"' "$XF/08-go.yaml" \
  && ok "journey.sh export writes maestro/flows/<name>.yaml" || no "journey.sh export writes maestro/flows/<name>.yaml" "rc=$rc: $out"

echo
echo "flows under the journey rules (item 192)"
# The Bash hook: maestro test outside flow.sh, and flow.sh on anything but an
# exported flow, are refused; reading about them is not.
mkdir -p "$HKPROJ/maestro/flows"
printf 'appId: x\n---\n- tapOn: "Go"\n' > "$HKPROJ/maestro/flows/hand.yaml"
printf '# exported from 08-go.journey sha256 %s\n# by maestro-drive journey.sh export. Regenerate rather than edit.\nappId: x\n---\n- tapOn: "Go"\n' \
  "$(printf x | sha256sum | cut -d' ' -f1)" > "$HKPROJ/maestro/flows/exp.yaml"
for c in "maestro test flows/a.yaml" "ssh mac \"maestro --device ABC test /r/f.yaml\"" \
         "cd x && /opt/homebrew/bin/maestro test a.yaml" "maestro studio" "maestro record a.yaml" \
         "bin/flow.sh <<'Y'
- tapOn: Go
Y" "bin/flow.sh -q <<<'- tapOn: \"Back\"'" "bin/flow.sh -f $HKPROJ/maestro/flows/hand.yaml"; do
  [ "$(hk s-192 "$c")" = 2 ] && ok "hook refuses: ${c%%$'\n'*}" || no "hook refuses: ${c%%$'\n'*}" "passed"
done
for c in "bin/flow.sh -f $HKPROJ/maestro/flows/exp.yaml" "grep -n 'maestro test' bin/flow.sh" \
         "maestro hierarchy" "ssh mac 'maestro --version'"; do
  [ "$(hk s-192 "$c")" = 0 ] && ok "hook allows: $c" || no "hook allows: $c" "refused"
done
# The acting maestro-mac MCP tools are refused in every session, not only a locked one.
for t in run run_on_cloud open_maestro_viewer; do
  [ "$(lmcp s-unlocked "mcp__maestro-mac__$t" '{"device_id":"x","yaml":"- tapOn: Go"}')" = 2 ] \
    && ok "unlocked: mcp__maestro-mac__$t is refused" || no "unlocked: mcp__maestro-mac__$t is refused" "passed"
done
[ "$(lmcp s-unlocked mcp__maestro-mac__inspect_screen '{"device_id":"x"}')" = 0 ] \
  && ok "unlocked: inspect_screen allowed" || no "unlocked: inspect_screen allowed" "refused"

# flow.sh itself, in a session: only a flow that is exactly what journey.sh
# export makes of a promoted journey today, on the confirmed build.
FB="$TMP/flowbin"; mkdir -p "$FB"
cp "$REPO/bin/flow.sh" "$REPO/bin/export-flow.py" "$REPO/bin/journeyrec.py" "$REPO/bin/buildgate.py" "$FB/"
cat > "$FB/lib.sh" <<LIBSH
APP_ID=test.app; JOURNEY_DIR="$XJ"; RDIR=/r; LDIR="$TMP/flowld"; RHELP=/r; REPO=/repo
PLATFORM_SH=/r/platform.sh; FRAMEWORK_SH=/r/framework.sh; RUNNER=flutter
_app_vars(){ :; }; _dev(){ echo devA; }; _no_phone(){ return 0; }; _pull(){ :; }
_ssh(){ case "\$*" in
  *frame-correction*) return \${FC_RC:-1} ;;
  *installed-info*)   printf '%s\n' "\${INFO:-container=c1 epoch=1}" | tr ' ' '\n' ;;
  *"maestro --device"*|*flow-run*) cat >/dev/null; echo "ran maestro"; return \${FLOW_RC:-0} ;;
esac; }
_mac(){ _ssh "\$*"; }
LIBSH
printf 'container=c1\nepoch=1\n' | HOME="$XH" python3 "$FB/buildgate.py" confirm test.app devA test >/dev/null
fl(){ HOME="$XH" TMPDIR="$TMP/flowtmp" CLAUDE_CODE_SESSION_ID=s192 bash "$FB/flow.sh" -q "$@" 2>&1; }
mkdir -p "$TMP/flowtmp"
out=$(fl -f "$XF/08-go.yaml"); rc=$?
[ "$rc" = 0 ] && grep -q 'ran maestro' <<< "$out" && ok "flow.sh runs an exported flow of a promoted journey" \
  || no "flow.sh runs an exported flow of a promoted journey" "rc=$rc: $out"
cp "$XF/08-go.yaml" "$TMP/flowtmp/edited.yaml"; printf -- '- tapOn: "Other"\n' >> "$TMP/flowtmp/edited.yaml"
out=$(fl -f "$TMP/flowtmp/edited.yaml"); rc=$?
[ "$rc" != 0 ] && ! grep -q 'ran maestro' <<< "$out" && ok "flow.sh refuses an exported flow edited by hand" \
  || no "flow.sh refuses an exported flow edited by hand" "rc=$rc: $out"
out=$(printf -- '- tapOn: "Go"\n' | fl); rc=$?
[ "$rc" != 0 ] && ! grep -q 'ran maestro' <<< "$out" && ok "flow.sh refuses a flow on stdin in a session" \
  || no "flow.sh refuses a flow on stdin in a session" "rc=$rc: $out"
out=$(FC_RC=0 fl -f "$XF/08-go.yaml"); rc=$?
[ "$rc" != 0 ] && ! grep -q 'ran maestro' <<< "$out" && ok "flow.sh refuses on an app whose frames need correcting" \
  || no "flow.sh refuses on an app whose frames need correcting" "rc=$rc: $out"
out=$(INFO="container=c2 epoch=9" fl -f "$XF/08-go.yaml"); rc=$?
[ "$rc" = 6 ] && ! grep -q 'ran maestro' <<< "$out" && ok "flow.sh runs the build gate (exit 6 on another build)" \
  || no "flow.sh runs the build gate (exit 6 on another build)" "rc=$rc: $out"
rm -rf "$TMP/flowtmp/maestro-drive-failed"
out=$(FLOW_RC=1 fl -f "$XF/08-go.yaml"); rc=$?
mk=$(cat "$TMP"/flowtmp/maestro-drive-failed/s192.* 2>/dev/null)
[ "$rc" = 1 ] && grep -q "journey: FAILED at $XJ/08-go.journey:" <<< "$mk" \
  && ok "a failed exported flow leaves the journey failure the lock reads" \
  || no "a failed exported flow leaves the journey failure the lock reads" "rc=$rc marker=$mk out=$out"
out=$(printf -- '- tapOn: "Go"\n' | HOME="$XH" env -u CLAUDE_CODE_SESSION_ID bash "$FB/flow.sh" -q 2>&1); rc=$?
[ "$rc" = 0 ] && grep -q 'ran maestro' <<< "$out" && ok "outside a session flow.sh still runs any flow" \
  || no "outside a session flow.sh still runs any flow" "rc=$rc: $out"

echo
echo "the user names the build in chat; the session records it (item 194)"
CP="$TMP/cbproj"; mkdir -p "$CP/maestro/journeys"; printf ': "${APP_ID:=test.app}"\n' > "$CP/.maestro-drive.conf"
bd=$(cd "$CP" && HOME="$TMP/cbhome" bash -c '. "'"$REPO"'/bin/config.sh" >/dev/null 2>&1; printf %s "${MD_BUILDS_DIR:-}"; env | grep -c "^MD_BUILDS_DIR="')
[ "$bd" = "$CP/.maestro-drive-state/builds1" ] && ok "config.sh exports MD_BUILDS_DIR inside the project" \
  || no "config.sh exports MD_BUILDS_DIR inside the project" "got: $bd"
BD="$CP/.maestro-drive-state/builds"
printf 'version=3.0.10-uat\nbuild=44\n' | MD_BUILDS_DIR="$BD" HOME="$TMP/cbhome" \
  python3 "$REPO/bin/buildgate.py" confirm test.app devP "uat 3.0.10 release can be used" >/dev/null 2>&1
[ -r "$BD/test.app@devP.json" ] && [ "$(cat "$CP/.maestro-drive-state/.gitignore" 2>/dev/null)" = "*" ] \
  && ok "confirm writes into the project, in a folder that ignores itself" \
  || no "confirm writes into the project, in a folder that ignores itself" "$(ls -la "$CP/.maestro-drive-state" 2>&1)"
out=$(printf 'version=3.0.10-uat\nbuild=44\n' | MD_BUILDS_DIR="$BD" HOME="$TMP/cbhome" \
  python3 "$REPO/bin/buildgate.py" check test.app devP 2>&1); rc=$?
[ "$rc" = 0 ] && grep -q '^build: version 3.0.10-uat (44)' <<< "$out" && grep -q 'uat 3.0.10 release can be used' <<< "$out" \
  && ok "a passing check names the build and the user's words" || no "a passing check names the build and the user's words" "rc=$rc: $out"
mkdir -p "$TMP/cbhome2/.local/state/maestro-drive/builds"
printf '{"fingerprint":{"version":"1.0","build":"1"},"note":"old"}' > "$TMP/cbhome2/.local/state/maestro-drive/builds/test.app@devQ.json"
printf 'version=1.0\nbuild=1\n' | MD_BUILDS_DIR="$BD" HOME="$TMP/cbhome2" python3 "$REPO/bin/buildgate.py" check test.app devQ >/dev/null 2>&1 \
  && ok "a confirmation made before item 194 still counts" || no "a confirmation made before item 194 still counts" "refused"
out=$(printf 'version=3.0.11-uat\nbuild=45\n' | MD_BUILDS_DIR="$BD" HOME="$TMP/cbhome" \
  python3 "$REPO/bin/buildgate.py" check test.app devP 2>&1)
grep -q -- "--said" <<< "$out" && ! grep -q 'own terminal' <<< "$out" \
  && ok "a refused check says how the session records the build the user names" \
  || no "a refused check says how the session records the build the user names" "$out"

# confirm-build.sh from a session: only with --said, carrying the user's words.
CB="$TMP/cbbin"; mkdir -p "$CB"; cp "$REPO/bin/confirm-build.sh" "$REPO/bin/buildgate.py" "$CB/"
cat > "$CB/lib.sh" <<'LIBSH'
APP_ID=test.app; PLATFORM_SH=/r/platform.sh
_dev(){ echo devP; }; _helpers_ensure(){ :; }
_ssh(){ printf 'version=3.0.10-uat\nbuild=44\n'; }
_mac(){ _ssh "$*"; }
LIBSH
out=$(MD_BUILDS_DIR="$TMP/cbs1" TMPDIR="$TMP" CLAUDE_CODE_SESSION_ID=s194 bash "$CB/confirm-build.sh" uat 2>&1); rc=$?
[ "$rc" = 2 ] && [ ! -e "$TMP/cbs1/test.app@devP.json" ] && ok "in a session confirm-build.sh needs --said" \
  || no "in a session confirm-build.sh needs --said" "rc=$rc: $out"
out=$(MD_BUILDS_DIR="$TMP/cbs2" TMPDIR="$TMP" CLAUDE_CODE_SESSION_ID=s194 bash "$CB/confirm-build.sh" \
      --said "flutter-runner uat 3.0.10 release can be used" 2>&1); rc=$?
[ "$rc" = 0 ] && grep -q '"note": "user said: flutter-runner uat 3.0.10 release can be used"' "$TMP/cbs2/test.app@devP.json" 2>/dev/null \
  && grep -q '"by": "session s194"' "$TMP/cbs2/test.app@devP.json" \
  && ok "--said records the user's words verbatim and the session" || no "--said records the user's words verbatim and the session" "rc=$rc: $out $(cat "$TMP/cbs2/test.app@devP.json" 2>&1)"
out=$(MD_BUILDS_DIR="$TMP/cbs3" TMPDIR="$TMP" env -u CLAUDE_CODE_SESSION_ID bash "$CB/confirm-build.sh" release/3.49 2>&1); rc=$?
[ "$rc" = 0 ] && grep -q '"by": "terminal"' "$TMP/cbs3/test.app@devP.json" 2>/dev/null \
  && ok "from a terminal confirm-build.sh works as before" || no "from a terminal confirm-build.sh works as before" "rc=$rc: $out"

# Item 197: the session the user talks to records the build, even when its
# sandbox does not cover the project's folder: the write goes through the bridge
# helper. A folder this test cannot write stands for the sandbox's block, and the
# stub _bridge_send for the helper outside it, which can.
CBRO="$TMP/cbro"; mkdir -p "$CBRO"; chmod 555 "$CBRO"
out=$(MD_BUILDS_DIR="$CBRO/builds" TMPDIR="$TMP" CLAUDE_CODE_SESSION_ID=s197 BRIDGE_DIR= bash "$CB/confirm-build.sh" \
      --said "use the uat build" 2>&1); rc=$?
{ [ "$rc" = 3 ] && grep -q 'no bridge helper is serving' <<< "$out" && grep -q 'maestro-bridge MCP tool' <<< "$out" \
  && ! grep -qi 'tell the user\|ask the user' <<< "$out"; } \
  && ok "confirm-build.sh with the project's folder blocked and no bridge says to start the bridge" \
  || no "confirm-build.sh with the project's folder blocked and no bridge says to start the bridge" "rc=$rc: $out"
CBB="$TMP/cbbridge"; mkdir -p "$CBB"; mkfifo "$CBB/control"
cat >> "$CB/lib.sh" <<'LIBSH'
_bridge_send(){ chmod 755 "$(dirname "$MD_BUILDS_DIR")"; echo "$1" > "$BRIDGE_DIR/sent"; sh -c "$1"; }
LIBSH
out=$(MD_BUILDS_DIR="$CBRO/builds" TMPDIR="$TMP" CLAUDE_CODE_SESSION_ID=s197 BRIDGE_DIR="$CBB" bash "$CB/confirm-build.sh" \
      --said "it's the uat build, \$HOME and all" 2>&1); rc=$?
{ [ "$rc" = 0 ] && grep -q 'through the bridge helper' <<< "$out" && [ -s "$CBB/sent" ] \
  && grep -qF '"note": "user said: it'"'"'s the uat build, $HOME and all"' "$CBRO/builds/test.app@devP.json" 2>/dev/null \
  && grep -q '"by": "session s197"' "$CBRO/builds/test.app@devP.json" \
  && grep -q '"build": "44"' "$CBRO/builds/test.app@devP.json"; } \
  && ok "with the folder blocked, the record goes through the bridge, the user's words intact" \
  || no "with the folder blocked, the record goes through the bridge, the user's words intact" "rc=$rc: $out $(cat "$CBRO/builds/test.app@devP.json" 2>&1)"
chmod 755 "$CBRO"
# And a second session reads that record and is not asked again.
out=$(printf 'version=3.0.10-uat\nbuild=44\n' | MD_BUILDS_DIR="$CBRO/builds" CLAUDE_CODE_SESSION_ID=other python3 "$REPO/bin/buildgate.py" check test.app devP 2>&1); rc=$?
{ [ "$rc" = 0 ] && grep -q 'confirmed' <<< "$out" && ! grep -q -- '--said' <<< "$out"; } \
  && ok "another session driving the device reads that record and does not ask again" \
  || no "another session driving the device reads that record and does not ask again" "rc=$rc: $out"

echo
echo "build.sh builds only the commit the user named (item 187)"
# A session that builds without asking still costs the build. In a session,
# build.sh refuses unless the Mac's checkout is at the commit the user named,
# recorded by confirm-build.sh --source <ref> --said '<their words>', with no
# uncommitted changes to tracked files.
SG="$TMP/src187"; mkdir -p "$SG/repo"
git -C "$SG/repo" init -q && git -C "$SG/repo" checkout -q -b main && git -C "$SG/repo" -c user.email=t@t -c user.name=t commit -q --allow-empty -m one
git -C "$SG/repo" -c user.email=t@t -c user.name=t commit -q --allow-empty -m two
c2=$(git -C "$SG/repo" rev-parse HEAD); c1=$(git -C "$SG/repo" rev-parse HEAD~1)
sgenv=(TRANSPORT=local APP_ID=test.app MAESTRO_DRIVE_CONF=/dev/null RDIR="$SG/rdir" REPO="$SG/repo"
       MD_BUILDS_DIR="$SG/builds" TMPDIR="$TMP")
out=$(env "${sgenv[@]}" CLAUDE_CODE_SESSION_ID=s187 timeout 60 bash "$REPO/bin/build.sh" --no-install 2>&1); rc=$?
{ [ "$rc" = 6 ] && grep -q 'no source is confirmed for test.app' <<< "$out" && grep -q "main at ${c2:0:9}" <<< "$out" \
  && grep -q -- "--source" <<< "$out"; } \
  && ok "in a session, build.sh with no confirmed source refuses before building, naming the checkout" \
  || no "in a session, build.sh with no confirmed source refuses before building, naming the checkout" "rc=$rc: $out"
# The session the user talks to records the ref they named; it resolves on the Mac.
out=$(env "${sgenv[@]}" CLAUDE_CODE_SESSION_ID=s187 timeout 60 bash "$REPO/bin/confirm-build.sh" --source main~1 2>&1); rc=$?
[ "$rc" = 2 ] && [ ! -e "$SG/builds/source-test.app.json" ] && ok "confirm-build.sh --source from a session needs --said" \
  || no "confirm-build.sh --source from a session needs --said" "rc=$rc: $out"
out=$(env "${sgenv[@]}" CLAUDE_CODE_SESSION_ID=s187 timeout 60 bash "$REPO/bin/confirm-build.sh" --source main~1 \
      --said "build the commit before last" 2>&1); rc=$?
{ [ "$rc" = 0 ] && grep -q "\"commit\": \"$c1\"" "$SG/builds/source-test.app.json" 2>/dev/null \
  && grep -q '"note": "user said: build the commit before last"' "$SG/builds/source-test.app.json" \
  && grep -q '"by": "session s187"' "$SG/builds/source-test.app.json"; } \
  && ok "confirm-build.sh --source records the commit the ref names on the Mac, the user's words and the session" \
  || no "confirm-build.sh --source records the commit the ref names on the Mac, the user's words and the session" "rc=$rc: $out $(cat "$SG/builds/source-test.app.json" 2>&1)"
out=$(env "${sgenv[@]}" CLAUDE_CODE_SESSION_ID=s187 timeout 60 bash "$REPO/bin/build.sh" --no-install 2>&1); rc=$?
{ [ "$rc" = 6 ] && grep -q "not the commit the user confirmed" <<< "$out" && grep -q "${c1:0:9}" <<< "$out"; } \
  && ok "build.sh refuses when the checkout is at another commit than the one confirmed" \
  || no "build.sh refuses when the checkout is at another commit than the one confirmed" "rc=$rc: $out"
git -C "$SG/repo" checkout -q "$c1"
out=$(env "${sgenv[@]}" CLAUDE_CODE_SESSION_ID=s187 timeout 60 bash "$REPO/bin/build.sh" --no-install 2>&1); rc=$?
{ [ "$rc" != 6 ] && grep -q "source: detached at ${c1:0:9} — confirmed" <<< "$out"; } \
  && ok "build.sh goes on to build when the checkout is at the confirmed commit" \
  || no "build.sh goes on to build when the checkout is at the confirmed commit" "rc=$rc: $out"
echo x > "$SG/repo/f"; git -C "$SG/repo" add f
out=$(env "${sgenv[@]}" CLAUDE_CODE_SESSION_ID=s187 timeout 60 bash "$REPO/bin/build.sh" --no-install 2>&1); rc=$?
{ [ "$rc" = 6 ] && grep -q "uncommitted changes" <<< "$out"; } \
  && ok "build.sh refuses a checkout with uncommitted changes, which is not the commit" \
  || no "build.sh refuses a checkout with uncommitted changes, which is not the commit" "rc=$rc: $out"
out=$(env -u CLAUDE_CODE_SESSION_ID "${sgenv[@]}" timeout 60 bash "$REPO/bin/build.sh" --no-install 2>&1); rc=$?
! grep -q "source is confirmed\|not the commit\|uncommitted changes" <<< "$out" \
  && ok "from a terminal build.sh builds whatever is checked out, as before" \
  || no "from a terminal build.sh builds whatever is checked out, as before" "rc=$rc: $out"

# The build gate checks which commit an installed build came from (item 187):
# build.sh records the commit against the installed fingerprint, and the gate
# refuses a build from another commit than the confirmed source.
git -C "$SG/repo" reset -q --hard "$c1"; rm -f "$SG/builds/"*
mkdir -p "$SG/mods/stubfw" "$SG/mods/stubp"
printf '#!/bin/sh\n[ "$1" = build ] && echo "artifact $2/build/$(git -C "$2" rev-parse --short HEAD).app"\nexit 0\n' > "$SG/mods/stubfw/framework.sh"
cat > "$SG/mods/stubp/platform.sh" <<'STUB'
#!/bin/sh
case $1 in
devices) printf 'DEVX\tStub phone\n' ;;
install) [ -n "${STUB_INSTALL_FAIL:-}" ] && exit 1; echo "$3" > "$RDIR/installed" ;;
installed-info) [ -s "$RDIR/installed" ] && printf 'version=1.0\nbuild=%s\n' "$(basename "$(cat "$RDIR/installed")" .app)" ;;
esac
exit 0
STUB
mkdir -p "$SG/rdir"; bgenv=("${sgenv[@]}" RMODS="$SG/mods" RUNNER=stubfw PLATFORM=stubp)
out=$(env -u CLAUDE_CODE_SESSION_ID "${bgenv[@]}" timeout 60 bash "$REPO/bin/build.sh" --all 2>&1); rc=$?
{ [ "$rc" = 0 ] && grep -q "\"commit\": \"$c1\"" "$SG/builds/installed-test.app@DEVX.json" 2>/dev/null; } \
  && ok "build.sh records the commit it built against the installed build" \
  || no "build.sh records the commit it built against the installed build" "rc=$rc: $out $(cat "$SG/builds/installed-test.app@DEVX.json" 2>&1)"
ii() { RDIR="$SG/rdir" sh "$SG/mods/stubp/platform.sh" installed-info; }
ii | MD_BUILDS_DIR="$SG/builds" python3 "$REPO/bin/buildgate.py" confirm test.app DEVX "uat" >/dev/null
MD_BUILDS_DIR="$SG/builds" python3 "$REPO/bin/buildgate.py" source-confirm test.app main "$c2" >/dev/null
out=$(ii | MD_BUILDS_DIR="$SG/builds" python3 "$REPO/bin/buildgate.py" check test.app DEVX 2>&1); rc=$?
{ [ "$rc" = 6 ] && grep -q "built by build.sh from ${c1:0:9}, not the commit the user confirmed: main at ${c2:0:9}" <<< "$out"; } \
  && ok "the gate refuses an installed build from another commit than the confirmed source" \
  || no "the gate refuses an installed build from another commit than the confirmed source" "rc=$rc: $out"
MD_BUILDS_DIR="$SG/builds" python3 "$REPO/bin/buildgate.py" source-confirm test.app main~1 "$c1" >/dev/null
out=$(ii | MD_BUILDS_DIR="$SG/builds" python3 "$REPO/bin/buildgate.py" check test.app DEVX 2>&1); rc=$?
{ [ "$rc" = 0 ] && grep -q "commit ${c1:0:9}" <<< "$out"; } \
  && ok "and passes one from the confirmed commit, naming it" \
  || no "and passes one from the confirmed commit, naming it" "rc=$rc: $out"
# Installed another way: the fingerprint matches no record, so the check is as before.
printf 'version=1.0\nbuild=other\n' | MD_BUILDS_DIR="$SG/builds" python3 "$REPO/bin/buildgate.py" confirm test.app DEVX "" >/dev/null
out=$(printf 'version=1.0\nbuild=other\n' | MD_BUILDS_DIR="$SG/builds" python3 "$REPO/bin/buildgate.py" check test.app DEVX 2>&1); rc=$?
{ [ "$rc" = 0 ] && ! grep -q "commit" <<< "$out"; } \
  && ok "a build installed outside build.sh is checked as before" \
  || no "a build installed outside build.sh is checked as before" "rc=$rc: $out"
# --install-only knows the commit its artefact was built from.
rm -f "$SG/builds/installed-test.app@DEVX.json"; git -C "$SG/repo" checkout -q main
out=$(env -u CLAUDE_CODE_SESSION_ID "${bgenv[@]}" timeout 60 bash "$REPO/bin/build.sh" --all --install-only "$SG/repo/build/${c1:0:7}.app" 2>&1); rc=$?
{ [ "$rc" = 0 ] && grep -q "\"commit\": \"$c1\"" "$SG/builds/installed-test.app@DEVX.json" 2>/dev/null; } \
  && ok "build.sh --install-only records the commit its artefact was built from" \
  || no "build.sh --install-only records the commit its artefact was built from" "rc=$rc: $out $(cat "$SG/builds/installed-test.app@DEVX.json" 2>&1)"
# A failed install leaves the old build, so no record may pair it with the new commit.
out=$(env -u CLAUDE_CODE_SESSION_ID "${bgenv[@]}" STUB_INSTALL_FAIL=1 timeout 60 bash "$REPO/bin/build.sh" --all 2>&1); rc=$?
{ [ "$rc" != 0 ] && [ ! -e "$SG/builds/installed-test.app@DEVX.json" ]; } \
  && ok "a failed install removes the device's record rather than pairing the old build with the new commit" \
  || no "a failed install removes the device's record rather than pairing the old build with the new commit" "rc=$rc: $out"

# status names the build each result was on
SJ="$TMP/sj194"; mkdir -p "$SJ"; printf 'expect "^A$"\n' > "$SJ/a.journey"
HOME="$TMP/cbhome" python3 "$REPO/bin/journeyrec.py" record "$SJ" "$SJ/a.journey" test.app devP pass 'version=3.0.10-uat build=44'
out=$(HOME="$TMP/cbhome" python3 "$REPO/bin/journeyrec.py" status "$SJ" test.app 2>&1)
grep -q '3.0.10-uat (44)' <<< "$out" && ok "journey.sh status names the build of each result" \
  || no "journey.sh status names the build of each result" "$out"

echo
echo "journey.sh sweep (item 195)"
# (the driver stub reads stdin, as driver.sh does over ssh)
SW="$TMP/sweep"; mkdir -p "$SW/bin" "$SW/proj/maestro/journeys"
cp "$REPO/bin/journey.sh" "$REPO/bin/config.sh" "$REPO/bin/journeyrec.py" "$REPO/bin/sweepfile.py" "$SW/bin/"
printf ': "${MAC_HOST:=h}"\n: "${MAC_FQDN:=h.local}"\n: "${APP_ID:=test.app}"\n' > "$SW/proj/.maestro-drive.conf"
cat > "$SW/bin/driver.sh" <<'DRV'
#!/bin/bash
# A device: kill/launch work, the start screen is there unless NO_START names it,
# and the journey named in FAIL_J fails.
# Like ssh, it reads whatever stdin it is given, so a sweep that lends it the
# chains file loses the rest of the file.
cat >/dev/null
case "$1" in
  kill|launch) echo "$1" >> "$SWLOG.kl"; exit 0 ;;
  expect) case " ${NO_START:-} " in *" $2 "*) exit 1 ;; esac; exit 0 ;;
  script) echo "$2|${TAB:-}|${STORE:-}|${MD_SWEEP:-}" >> "$SWLOG"
          echo "${USER:-}|${HOME:-}" >> "$SWLOG.user"
          [ "$2" = "${FAIL_J:-}.journey" ] && { echo "journey: FAILED at $2:1 — x" >&2; exit 1; }
          echo "ok"; exit 0 ;;
esac
exit 0
DRV
for j in a b c d e; do printf 'expect "^X$"\n' > "$SW/proj/maestro/journeys/$j.journey"; done
cat > "$SW/proj/maestro/journeys/sweep.chains" <<'CH'
# two chains
set STORE=1927 - London
chain one
  start ^Select Store$ 20
  run a
  run b TAB='MY REQUEST.*Tab'
  run c
chain two
  start SETTINGS.*Tab
  run d
  run e
CH
sw(){ ( cd "$SW/proj" && SWLOG="$SW/log" HOME="$SW/home" JOURNEY_DIR="$SW/proj/maestro/journeys" APP_ID=test.app \
        bash "$SW/bin/journey.sh" sweep "$@" 2>&1 ); }
: > "$SW/log"; out=$(sw); rc=$?
want='a.journey||1927 - London|1
b.journey|MY REQUEST.*Tab|1927 - London|1
c.journey||1927 - London|1
d.journey||1927 - London|1
e.journey||1927 - London|1'
[ "$(cat "$SW/log")" = "$want" ] && ok "sweep runs each hop as its own script call, with its values, under MD_SWEEP" \
  || no "sweep runs each hop as its own script call, with its values, under MD_SWEEP" "$(cat "$SW/log") / $out"
grep -q '^sweep: 5 passed, 0 failed, 0 not run$' <<< "$out" && [ "$rc" = 0 ] && ok "sweep sums up" || no "sweep sums up" "rc=$rc: $out"
: > "$SW/log"; out=$(FAIL_J=b sw); rc=$?
[ "$(cut -d'|' -f1 "$SW/log" | tr '\n' ' ')" = "a.journey b.journey d.journey e.journey " ] \
  && grep -q 'not run after b.journey failed: c' <<< "$out" && grep -q '^sweep: 3 passed, 1 failed, 1 not run$' <<< "$out" && [ "$rc" = 1 ] \
  && ok "a failure stops its chain and the next chain still runs" || no "a failure stops its chain and the next chain still runs" "rc=$rc: $(cat "$SW/log") / $out"
: > "$SW/log"; out=$(NO_START='SETTINGS.*Tab' sw)
[ "$(cut -d'|' -f1 "$SW/log" | tr '\n' ' ')" = "a.journey b.journey c.journey " ] && grep -q "chain two: not run, the start screen SETTINGS.\*Tab is not showing" <<< "$out" \
  && grep -q '^sweep: 3 passed, 0 failed, 2 not run$' <<< "$out" \
  && ok "a chain whose start screen is absent is not run" || no "a chain whose start screen is absent is not run" "$(cat "$SW/log") / $out"
: > "$SW/log"; out=$(STORE=5111 sw)
grep -q '^a.journey||5111|1$' "$SW/log" && ok "the environment wins over a set line" || no "the environment wins over a set line" "$(cat "$SW/log")"
# The shell sets USER (and HOME, LOGNAME ...) for every login, so they are not a
# caller's override: hugoboss's chains set USER=John Smith, and the sweep typed
# the login name into the user field (4 Dec 2026).
printf 'set USER=John Smith\nset HOME=/nowhere\nchain u\n  start x\n  run a\n' > "$SW/proj/user.chains"
: > "$SW/log.user"; out=$(USER=james sw "$SW/proj/user.chains")
[ "$(cat "$SW/log.user")" = "John Smith|$SW/home" ] && ok "a set line wins over the login's USER, and HOME is left alone" \
  || no "a set line wins over the login's USER, and HOME is left alone" "$(cat "$SW/log.user") / $out"
# A run line's values expand ${VAR} from the set lines and the environment, so a
# chains file can name seeded ids once (REQ_ID=${REQ_A}) and a sweep after the
# next build passes new ones in without an edit. An unset one fails that run,
# rather than typing an empty value into the app.
printf 'set REQ_A=1927-51752\nchain v\n  start x\n  run a TAB=${REQ_A}\n  run b TAB=s-${STORE}-$5\nchain w\n  start x\n  run c TAB=${NOPE}\n  run d\n' > "$SW/proj/vars.chains"
: > "$SW/log"; out=$(STORE=5111 sw "$SW/proj/vars.chains"); rc=$?
[ "$(cut -d'|' -f1,2 "$SW/log" | tr '\n' ' ')" = 'a.journey|1927-51752 b.journey|s-5111-$5 ' ] \
  && grep -qF '${NOPE} is not set' <<< "$out" && grep -q 'not run after c.journey failed: d' <<< "$out" \
  && grep -q '^sweep: 2 passed, 1 failed, 1 not run$' <<< "$out" && [ "$rc" = 1 ] \
  && ok "a run line's \${VAR} expands from the set lines and the environment; an unset one fails that run" \
  || no "a run line's \${VAR} expands from the set lines and the environment; an unset one fails that run" "rc=$rc: $(cat "$SW/log") / $out"
# The "journeys that start here" hint after a failure reads the screen size, which
# a journey that failed before any tap never loaded: under set -u that was
# "SCREEN_W: unbound variable" after every such failure (4 Dec 2026).
fn=$(sed -n '/^_journeys_starting_here()/,/^}/p' "$REPO/bin/driver.sh")
e=$(grep -n '_ensure_screen' <<< "$fn" | head -1 | cut -d: -f1); u=$(grep -n '"\$SCREEN_W"' <<< "$fn" | head -1 | cut -d: -f1)
[ -n "$e" ] && [ -n "$u" ] && [ "$e" -lt "$u" ] && ok "the start-here hint loads the screen size before it reads it" \
  || no "the start-here hint loads the screen size before it reads it" "_ensure_screen at ${e:-none}, SCREEN_W at ${u:-none}"
printf 'chain x\n  bogus a\n' > "$SW/proj/bad.chains"
: > "$SW/log"; out=$(sw "$SW/proj/bad.chains"); rc=$?
[ "$rc" = 2 ] && [ ! -s "$SW/log" ] && grep -q 'bad.chains:2' <<< "$out" && ok "an unknown line refuses before anything runs" \
  || no "an unknown line refuses before anything runs" "rc=$rc: $out"
: > "$SW/log"; out=$(NO_START='^Select Store$' sw)
[ "$(cut -d'|' -f1 "$SW/log" | tr '\n' ' ')" = "d.journey e.journey " ] && grep -q '^sweep: 2 passed, 0 failed, 3 not run$' <<< "$out" \
  && ok "a chain whose start is missing does not stop the next chain" \
  || no "a chain whose start is missing does not stop the next chain" "$(cat "$SW/log") / $out"
# Each chain starts with kill then launch through driver.sh, on every platform:
# a debug build on a phone is launched under lldb by the ios-device module (item
# 196), so the flutter run route is gone and MD_FLUTTER_RUN_IN changes nothing.
printf '_ssh(){ echo "ssh: $*" >> "$SWLOG.kl"; }\n' > "$SW/bin/lib.sh"
: > "$SW/log.kl"; out=$(MD_FLUTTER_RUN_IN=/tmp/maestro-mac/fr-hz/in sw)
[ "$(tr '\n' ' ' < "$SW/log.kl")" = "kill launch kill launch " ] && grep -q '^sweep: 5 passed' <<< "$out" \
  && ok "each chain kills and launches through driver.sh, with or without MD_FLUTTER_RUN_IN" \
  || no "each chain kills and launches through driver.sh, with or without MD_FLUTTER_RUN_IN" "$(cat "$SW/log.kl") / $out"
# driver.sh under a sweep leaves no lock marker; the hook refuses MD_SWEEP from a session
mkdir -p "$TMP/swfail"
( cd "$TMP" && unset CLAUDE_CODE_SESSION_ID && PATH="$TMP/stub:$PATH" TMPDIR="$TMP/swfail" MD_SWEEP=1 \
  FIXTURE="$FIX/iphone-portrait-keyboard-up.json" bash "$DBIN/driver.sh" script --steps 'expect "^NoSuchThing$"' >/dev/null 2>&1 )
mkdir -p "$TMP/swfail2"
( cd "$TMP" && unset CLAUDE_CODE_SESSION_ID && PATH="$TMP/stub:$PATH" TMPDIR="$TMP/swfail2" \
  FIXTURE="$FIX/iphone-portrait-keyboard-up.json" bash "$DBIN/driver.sh" script --steps 'expect "^NoSuchThing$"' >/dev/null 2>&1 )
[ -n "$(ls "$TMP/swfail2/maestro-drive-failed" 2>/dev/null)" ] && ok "the same failure outside a sweep leaves the lock marker" \
  || no "the same failure outside a sweep leaves the lock marker" "no marker, so the sweep test below proves nothing"
[ -z "$(ls "$TMP/swfail/maestro-drive-failed" 2>/dev/null)" ] && ok "a failure under the sweep leaves no lock marker" \
  || no "a failure under the sweep leaves no lock marker" "$(ls "$TMP/swfail/maestro-drive-failed")"
[ "$(hk s-195 'MD_SWEEP=1 bin/driver.sh script a.journey')" = 2 ] && ok "hook refuses MD_SWEEP on a command" || no "hook refuses MD_SWEEP on a command" "passed"
printf 'export MD_SWEEP=1\nbin/driver.sh script a.journey\n' > "$HKPROJ/sw.sh"
[ "$(hk s-195 "bash $HKPROJ/sw.sh")" = 2 ] && ok "hook refuses MD_SWEEP in a script" || no "hook refuses MD_SWEEP in a script" "passed"
[ "$(hk s-195 'bin/journey.sh sweep')" = 0 ] && ok "hook allows journey.sh sweep" || no "hook allows journey.sh sweep" "refused"
echo "a debug build on a phone launches under lldb (item 196)"
# Offline: a stub xcrun answers devicectl as the iPhone 11 did on 3 Dec 2026,
# and a stub lldb answers as Xcode's did, with its stop arriving a second after
# the attach, as a real one does. DBG_LOG records the order things happened in.
DS="$TMP/dbg196"; rm -rf "$DS"; mkdir -p "$DS/bin" "$DS/rd"
cat > "$DS/bin/xcrun" <<'XR'
#!/bin/bash
case "$*" in
  "devicectl device info apps"*)
    [ -n "${NOT_INSTALLED:-}" ] && { echo '{"result":{"apps":[]}}'; exit 0; }
    printf '{"result":{"apps":[{"bundleIdentifier":"com.example.app","url":"%s","version":"1.0","bundleVersion":"7"}]}}\n' \
      "${APP_URL:-file:///private/var/containers/Bundle/Application/A/Runner.app/}" ;;
  *"process launch"*--console*)
    echo probe >> "$DBG_LOG"
    if [ "${PROBE:-debug}" = debug ]; then
      echo "Runner[890:154264] Cannot create a FlutterEngine instance in debug mode without Flutter tooling or Xcode."
      echo "App terminated due to signal 14."; exit 0
    fi
    sleep 30 ;;
  *"process launch"*--start-stopped*)
    echo launch-stopped >> "$DBG_LOG"
    j=; prev=; for a in "$@"; do [ "$prev" = --json-output ] && j=$a; prev=$a; done
    echo '{"result":{"process":{"processIdentifier":833}}}' > "$j" ;;
  *"process terminate"*--kill*)
    echo terminate >> "$DBG_LOG"
    # lldb sees its process die, as Xcode's did.
    for f in "$RDIR"/dbg-*/lldb.log; do echo "Process 833 exited with status = 9 (0x00000009) killed" >> "$f"; done ;;
  lldb) exec bash "$(dirname "$0")/lldb-stub" ;;
esac
XR
cat > "$DS/bin/lldb-stub" <<'LL'
#!/bin/bash
st="$DBG_LOG.stopped"; rm -f "$st"
while IFS= read -r l; do
  echo "(lldb) $l"; echo "lldb: $l" >> "$DBG_LOG"
  case "$l" in
    "breakpoint set"*) echo "Breakpoint 1: no locations (pending)." ;;
    "device process attach --pid "*)
      p=${l##* }
      [ "${LLDB_FAIL:-}" = attach ] && { echo "error: attach failed: lost connection"; continue; }
      ( sleep 1; echo "Process $p stopped"; touch "$st" ) & ;;
    "process continue")
      # Xcode's lldb, under SetAsync(False), prints no "resuming" line here.
      if [ -e "$st" ]; then echo "1 location added to breakpoint 1"
      else echo "error: Process must be launched."; fi ;;
  esac
done
LL
chmod +x "$DS/bin/xcrun" "$DS/bin/lldb-stub"
U=00008030-001858493C91402E
pl(){ PATH="$DS/bin:$PATH" DBG_LOG="$DS/log" RDIR="$DS/rd" DBG_TMO=10 DBG_PROBE_TMO=1 \
      sh "$RS/ios-device/platform.sh" "$@" 2>&1; }
order(){ grep -E '^(probe|launch-stopped|terminate|lldb: (device select|breakpoint set|breakpoint command add|DONE|script lldb|device process attach|process continue))' "$DS/log"; }

: > "$DS/log"; out=$(pl launch "$U" com.example.app); rc=$?
want="probe
launch-stopped
lldb: device select $U
lldb: breakpoint set --func-regex '^NOTIFY_DEBUGGER_ABOUT_RX_PAGES\$'
lldb: breakpoint command add --script-type python 1
lldb: DONE
lldb: script lldb.debugger.SetAsync(False)
lldb: device process attach --pid 833
lldb: process continue"
[ "$rc" = 0 ] && [ "$(order)" = "$want" ] \
  && ok "a debug build: probe, launch stopped, breakpoint and script, attach, then continue" \
  || no "a debug build: probe, launch stopped, breakpoint and script, attach, then continue" "rc=$rc: $out / $(order)"
grep -q 'Process must be launched' "$DS/rd/dbg-$U/lldb.log" \
  && no "continue waits for lldb to report the stop" "continue was sent before the stop" \
  || ok "continue waits for lldb to report the stop"
scr=$(sed -n '/^lldb: breakpoint command add/,/^lldb: DONE/p' "$DS/log")
grep -qF "data[0:8] = b'IHELPED!'" <<< "$scr" && grep -qF 'WriteMemory(base, data, error)' <<< "$scr" \
  && grep -qx 'lldb: return False' <<< "$scr" \
  && ok "the breakpoint script is lldb.dart's: it writes IHELPED! into the page and returns False" \
  || no "the breakpoint script is lldb.dart's: it writes IHELPED! into the page and returns False" "$scr"
lp=$(cat "$DS/rd/dbg-$U/lldb.pid" 2>/dev/null)
[ -n "$lp" ] && kill -0 "$lp" 2>/dev/null && ok "lldb stays attached after launch returns" \
  || no "lldb stays attached after launch returns" "lldb pid '$lp' is not running"
grep -q "^file:///private/var/containers/Bundle/Application/A/Runner.app/ 1.0 7 debug$" "$DS/rd/dbg-$U/mode.com.example.app" \
  && ok "the probe's answer is kept per install" || no "the probe's answer is kept per install" "$(cat "$DS/rd/dbg-$U/mode.com.example.app" 2>&1)"

: > "$DS/log"; out=$(pl launch "$U" com.example.app); rc=$?
[ "$rc" = 0 ] && ! grep -qx probe "$DS/log" && [ "$(head -1 "$DS/log")" = terminate ] \
  && [ "$(grep -c '^launch-stopped$' "$DS/log")" = 1 ] && ! kill -0 "$lp" 2>/dev/null \
  && ok "a second launch asks nothing, and ends the previous lldb session first" \
  || no "a second launch asks nothing, and ends the previous lldb session first" "rc=$rc: $out / $(cat "$DS/log")"
lp=$(cat "$DS/rd/dbg-$U/lldb.pid" 2>/dev/null); hp=$(cat "$DS/rd/dbg-$U/holder.pid" 2>/dev/null)

: > "$DS/log"; pl kill "$U" com.other.app >/dev/null; rc=$?
[ "$rc" = 2 ] && kill -0 "$lp" 2>/dev/null && ok "kill for another app leaves the session and exits 2" \
  || no "kill for another app leaves the session and exits 2" "rc=$rc"
: > "$DS/log"; out=$(pl kill "$U" com.example.app); rc=$?
sleep 0.3
[ "$rc" = 0 ] && [ "$(cat "$DS/log")" = terminate ] \
  && ! kill -0 "$lp" 2>/dev/null && ! kill -0 "$hp" 2>/dev/null \
  && ok "kill sends the app SIGKILL through devicectl, then stops lldb and the fifo's holder" \
  || no "kill sends the app SIGKILL through devicectl, then stops lldb and the fifo's holder" "rc=$rc: $out / $(cat "$DS/log")"
pl kill "$U" com.example.app >/dev/null; rc=$?
[ "$rc" = 2 ] && ok "kill with no lldb session exits 2, for the driver to stop the app" \
  || no "kill with no lldb session exits 2, for the driver to stop the app" "rc=$rc"

: > "$DS/log"; out=$(APP_URL=file:///private/var/containers/Bundle/Application/B/Runner.app/ PROBE=plain pl launch "$U" com.example.app); rc=$?
[ "$rc" = 2 ] && grep -qx probe "$DS/log" && ! grep -q 'launch-stopped\|^lldb' "$DS/log" \
  && ok "a new install is asked again, and a build that does not refuse exits 2 with no lldb" \
  || no "a new install is asked again, and a build that does not refuse exits 2 with no lldb" "rc=$rc: $out / $(cat "$DS/log")"
: > "$DS/log"; APP_URL=file:///private/var/containers/Bundle/Application/B/Runner.app/ pl launch "$U" com.example.app >/dev/null; rc=$?
[ "$rc" = 2 ] && [ ! -s "$DS/log" ] && ok "and that answer is kept too" || no "and that answer is kept too" "rc=$rc: $(cat "$DS/log")"

: > "$DS/log"; out=$(LLDB_FAIL=attach pl launch "$U" com.example.app); rc=$?
sleep 0.3
lp=$(cat "$DS/rd/dbg-$U/lldb.pid" 2>/dev/null)
[ "$rc" = 1 ] && grep -q 'error: attach failed: lost connection' <<< "$out" && [ -z "$lp" ] \
  && ! grep -qx 'lldb: process continue' "$DS/log" \
  && ok "an lldb error ends the launch, names the line, and stops lldb" \
  || no "an lldb error ends the launch, names the line, and stops lldb" "rc=$rc lldb=$lp: $out"
out=$(NOT_INSTALLED=1 pl launch "$U" com.example.app); rc=$?
[ "$rc" = 1 ] && grep -q 'com.example.app is not installed on' <<< "$out" \
  && ok "launch of an app that is not installed says so" || no "launch of an app that is not installed says so" "rc=$rc: $out"
for _m in ios android; do
  sh "$RS/$_m/platform.sh" launch x y >/dev/null 2>&1; _a=$?
  sh "$RS/$_m/platform.sh" kill x y >/dev/null 2>&1; _b=$?
  [ "$_a$_b" = 22 ] && ok "runners/$_m launch and kill exit 2, so the driver launches" \
    || no "runners/$_m launch and kill exit 2, so the driver launches" "launch=$_a kill=$_b"
done
sh "$RS/ios-device/platform.sh" raw-tools | grep -qx lldb && ok "lldb is one of ios-device's raw tools, for the journey lock" \
  || no "lldb is one of ios-device's raw tools, for the journey lock" "missing"

# driver.sh asks the module first: 0 is launched (no /launchApp), 2 is the
# driver's launch, anything else fails without one.
LBIN="$TMP/lbin196"; rm -rf "$LBIN"; cp -r "$DBIN" "$LBIN"
cat >> "$LBIN/lib.sh" <<'LLIB'
_dev(){ printf '%s' "$DEV"; }
PLATFORM_SH=/stub/platform.sh
_ssh(){ echo "$1" >> "$SSH_LOG"; case "$1" in *" launch "*|*" kill "*) echo "module said"; return "${MOD_RC:-0}" ;; esac; }
_mac(){ _ssh "$*"; }
LLIB
# Its own curl stub: an earlier test replaced $TMP/stub/curl with one that
# answers 200 to everything and logs nothing.
mkdir -p "$TMP/stub196"
cat > "$TMP/stub196/curl" <<'CURL196'
#!/usr/bin/env bash
for a in "$@"; do case "$a" in http*) url=$a ;; esac; done
echo "$url" >> "$CURL_LOG"
case "$url" in
  */status)         printf '200' ;;
  */isScreenStatic) printf '{"isScreenStatic":true}' ;;
  */deviceInfo)     printf '{"widthPoints":402,"heightPoints":874}' ;;
  */viewHierarchy)  cat "$FIXTURE" ;;
  */keyboard)       printf '{"isKeyboardVisible":false}' ;;
  *)                printf '{}' ;;
esac
CURL196
chmod +x "$TMP/stub196/curl"
ldrv(){ PATH="$TMP/stub196:$PATH" CURL_LOG="$TMP/curl.log" SSH_LOG="$TMP/ssh196.log" SETTLE=1 \
        FIXTURE="$FIX/iphone-portrait-keyboard-up.json" bash "$LBIN/driver.sh" "$@" 2>&1; }
for _v in launch kill; do
  case $_v in launch) _r=launchApp ;; kill) _r=terminateApp ;; esac
  : > "$TMP/curl.log"; : > "$TMP/ssh196.log"; out=$(MOD_RC=0 ldrv $_v); rc=$?
  [ "$rc" = 0 ] && grep -q "^platform ios $_v stub test.app$" "$TMP/ssh196.log" && ! grep -q "/$_r" "$TMP/curl.log" \
    && ok "driver.sh $_v: the module did it, so no /$_r" || no "driver.sh $_v: the module did it, so no /$_r" "rc=$rc: $out / $(cat "$TMP/ssh196.log")"
  : > "$TMP/curl.log"; out=$(MOD_RC=2 ldrv $_v); rc=$?
  [ "$rc" = 0 ] && grep -q "/$_r" "$TMP/curl.log" \
    && ok "driver.sh $_v: exit 2 from the module goes to /$_r" || no "driver.sh $_v: exit 2 from the module goes to /$_r" "rc=$rc: $out"
  : > "$TMP/curl.log"; out=$(MOD_RC=1 ldrv $_v); rc=$?
  [ "$rc" != 0 ] && ! grep -q "/$_r" "$TMP/curl.log" && grep -q "module said" <<< "$out" \
    && ok "driver.sh $_v: a module failure fails, with its words, and no /$_r" || no "driver.sh $_v: a module failure fails, with its words, and no /$_r" "rc=$rc: $out"
done
printf 'kill\nlaunch\n' > "$TMP/l196.journey"
: > "$TMP/curl.log"; : > "$TMP/ssh196.log"; out=$(MOD_RC=0 ldrv script "$TMP/l196.journey"); rc=$?
[ "$rc" = 0 ] && [ "$(grep -c "^platform ios \(kill\|launch\) " "$TMP/ssh196.log")" = 2 ] && ! grep -q '/launchApp\|/terminateApp' "$TMP/curl.log" \
  && ok "the journey verbs kill and launch go to the module too" || no "the journey verbs kill and launch go to the module too" "rc=$rc: $out / $(cat "$TMP/ssh196.log")"

echo
echo "the phone launch's wait for the engine is the caller's to set (item 199)"
# On 5 Dec 2026 the iPhone 11's lldb printed "could not find the on-disk shared
# cache" and the engine's breakpoint location did not come within the 60 s the
# launcher waits. The wait is set from this machine, as an argument: the
# dispatcher passes no environment to the Mac.
plw(){ PATH="$DS/bin:$PATH" DBG_LOG="$DS/log" RDIR="$DS/rd" DBG_TMO=1 DBG_PROBE_TMO=1 CONT_DELAY=2 \
       sh "$RS/ios-device/platform.sh" "$@" 2>&1; }
sed -i 's/^    "process continue")$/    "process continue")\n      [ -n "${CONT_DELAY:-}" ] \&\& sleep "$CONT_DELAY"/' "$DS/bin/lldb-stub"
: > "$DS/log"; out=$(plw launch "$U" com.example.app); rc=$?
[ "$rc" = 1 ] && grep -q "from lldb in 1 s" <<< "$out" \
  && ok "with no wait given, the launcher's own limit stands" \
  || no "with no wait given, the launcher's own limit stands" "rc=$rc: $out"
: > "$DS/log"; out=$(plw launch "$U" com.example.app 6); rc=$?
[ "$rc" = 0 ] && grep -q '^launched ' <<< "$out" \
  && ok "a wait given as the third argument replaces it, and a slow engine still launches" \
  || no "a wait given as the third argument replaces it, and a slow engine still launches" "rc=$rc: $out"
pl kill "$U" com.example.app >/dev/null 2>&1
for _w in 0 abc 5s 9999; do
  : > "$DS/log"; out=$(pl launch "$U" com.example.app "$_w"); rc=$?
  [ "$rc" = 1 ] && grep -q 'launch wait' <<< "$out" && [ ! -s "$DS/log" ] \
    && ok "a launch wait of '$_w' is refused before anything starts" \
    || no "a launch wait of '$_w' is refused before anything starts" "rc=$rc: $out / $(cat "$DS/log")"
done
LBIN2="$TMP/lbin199"; rm -rf "$LBIN2"; cp -r "$LBIN" "$LBIN2"
cat >> "$LBIN2/lib.sh" <<'LLIB2'
_mac(){ echo "TMO=$TMO $*" >> "$SSH_LOG"; return 0; }
LLIB2
ldrv2(){ PATH="$TMP/stub196:$PATH" CURL_LOG="$TMP/curl.log" SSH_LOG="$TMP/ssh199.log" SETTLE=1 \
         FIXTURE="$FIX/iphone-portrait-keyboard-up.json" bash "$LBIN2/driver.sh" "$@" 2>&1; }
: > "$TMP/ssh199.log"; out=$(LAUNCH_WAIT=180 ldrv2 launch); rc=$?
[ "$rc" = 0 ] && grep -qx 'TMO=240 platform ios launch stub test.app 180' "$TMP/ssh199.log" \
  && ok "LAUNCH_WAIT goes to the module as the wait, and the call's own limit is a minute longer" \
  || no "LAUNCH_WAIT goes to the module as the wait, and the call's own limit is a minute longer" "rc=$rc: $out / $(cat "$TMP/ssh199.log")"
: > "$TMP/ssh199.log"; out=$(ldrv2 launch); rc=$?
[ "$rc" = 0 ] && grep -qx 'TMO=120 platform ios launch stub test.app' "$TMP/ssh199.log" \
  && ok "with no LAUNCH_WAIT, the call is as before" \
  || no "with no LAUNCH_WAIT, the call is as before" "rc=$rc: $(cat "$TMP/ssh199.log")"
: > "$TMP/ssh199.log"; out=$(LAUNCH_WAIT=soon ldrv2 launch); rc=$?
[ "$rc" != 0 ] && [ ! -s "$TMP/ssh199.log" ] && grep -q 'LAUNCH_WAIT' <<< "$out" \
  && ok "a LAUNCH_WAIT that is not a number of seconds is refused before the Mac is asked" \
  || no "a LAUNCH_WAIT that is not a number of seconds is refused before the Mac is asked" "rc=$rc: $out / $(cat "$TMP/ssh199.log")"

echo
echo "the Mac runs only the toolkit's verbs (item 183)"
# A fake Mac: a home with the dispatcher and a dev code folder that is this
# checkout, and an ssh stub that hands its last argument to the dispatcher as
# SSH_ORIGINAL_COMMAND, as the session key's forced command does.
FM="$TMP/fakemac183"; mkdir -p "$FM/home/.maestro-drive/code" "$FM/rd" "$FM/stub"
cp "$REPO/remote/dispatch.sh" "$FM/home/.maestro-drive/dispatch.sh"
ln -sfn "$REPO" "$FM/home/.maestro-drive/code/dev"
cat > "$FM/stub/ssh" <<SSHSH
#!/usr/bin/env bash
for a in "\$@"; do printf '[%s]' "\$a"; done >> "$FM/ssh.log"; echo >> "$FM/ssh.log"
# ssh -G: what the user's ssh config says for the alias, identity file included.
[ "\$1" = -G ] && { printf 'hostname fakehost\nuser u\nport 2222\nidentityfile ~/.ssh/mac_rc\nproxycommand nc %%h %%p\n'; exit 0; }
HOME="$FM/home" MD_RDIR="$FM/rd" SSH_ORIGINAL_COMMAND="\${@: -1}" exec bash "$FM/home/.maestro-drive/dispatch.sh"
SSHSH
chmod +x "$FM/stub/ssh"
fm(){ HOME="$FM/home" MD_RDIR="$FM/rd" SSH_ORIGINAL_COMMAND="$1" bash "$FM/home/.maestro-drive/dispatch.sh" 2>&1; }

# Each raw command class the transcripts show sessions running round a
# refusal, and the shapes ssh itself sends (scp, a shell): every one refused,
# exit 64, and none of them ran.
for raw in "xcrun simctl erase all" "xcrun simctl boot 0000AAAA" "xcrun simctl uninstall booted x.y" \
           "flutter build ios --simulator" "maestro test flow.yaml" "pkill -f relay.py" \
           "sed -i s/a/b/ /tmp/maestro-mac/ports.map" "scp -t /tmp/x" "bash -c id" "sh" \
           "touch $FM/pwned" "md1 dev a touch $FM/pwned" 'md1 dev a $(touch '"$FM"'/pwned) ping' \
           "bash ~/.maestro-drive/dispatch.sh touch $FM/pwned"; do
  out=$(fm "$raw"); rc=$?
  [ "$rc" = 64 ] && grep -q 'refused' <<< "$out" && [ ! -e "$FM/pwned" ] \
    && ok "refused: $raw" || no "refused: $raw" "rc=$rc: $out"
done
grep -q 'refused: not a toolkit request: xcrun simctl erase all' "$FM/home/.maestro-drive/dispatch.log" \
  && ok "each refusal is in the Mac's dispatch.log" || no "each refusal is in the Mac's dispatch.log" "$(tail -3 "$FM/home/.maestro-drive/dispatch.log" 2>&1)"

# The client's request, through the stub ssh, end to end.
. "$REPO/bin/macclient.sh"
# dev: the code folder this fake Mac has, from a checkout or an installed copy.
# REPO here is this suite's, not a Mac checkout: the context goes empty.
fmac(){ REPO= RJAVA= RMAESTRO= PATH="$FM/stub:$PATH" MD_CODE_VERSION=${MD_CODE_VERSION:-dev} MD_SESSION_KEY=/nonexistent SSH_OPTS=() _mac_at fake "$@" 2>&1; }
out=$(fmac ping); [ "$out" = "maestro-drive dev" ] && ok "a verb runs: ping" || no "a verb runs: ping" "$out"
U=0000AAAA-1111-2222-3333-444455556666
fmac label-set "$U" 'it'"'"'s $(touch '"$FM"'/pwned2); `id`' grp 'blue · abc1234' >/dev/null
[ ! -e "$FM/pwned2" ] && grep -qxF 'name=it'"'"'s $(touch '"$FM"'/pwned2); `id`' "$FM/rd/labels/$U" \
  && ok "an argument with quotes, \$( ) and backticks is stored as text, never run" \
  || no "an argument with quotes, \$( ) and backticks is stored as text, never run" "$(cat "$FM/rd/labels/$U" 2>&1)"
out=$(fmac label-rows "$U"); case "$out" in "$U|"*"|blue · abc1234|it's"*) ok "the label reads back through label-rows" ;; *) no "the label reads back through label-rows" "$out" ;; esac
fmac ports-set "$U" 22087 >/dev/null; [ "$(fmac ports-read)" = "$U 22087" ] && ok "ports-set and ports-read" || no "ports-set and ports-read" "$(fmac ports-read)"
out=$(fmac label-set '../../etc/x' n g b); rc=$?
[ "$rc" = 64 ] && [ ! -e "$FM/etc" ] && ok "a device id that is a path is refused" || no "a device id that is a path is refused" "rc=$rc: $out"
out=$(fmac platform ios screenshot X /etc/passwd); rc=$?
[ "$rc" = 64 ] && grep -q 'outside the scratch folder' <<< "$out" && ok "a module path argument outside the scratch folder, checkout and simulators is refused" \
  || no "a module path argument outside the scratch folder, checkout and simulators is refused" "rc=$rc: $out"
out=$(fmac platform ios screenshot X "$FM/rd/../../x"); rc=$?
[ "$rc" = 64 ] && ok "a path with .. is refused" || no "a path with .. is refused" "rc=$rc: $out"
out=$(fmac nosuchverb); rc=$?
[ "$rc" = 64 ] && grep -q 'no verb named nosuchverb' <<< "$out" && ok "an unknown verb is refused" || no "an unknown verb is refused" "rc=$rc: $out"
out=$(fmac 'git status'); rc=$?
[ "$rc" = 64 ] && ok "a command as a verb name is refused" || no "a command as a verb name is refused" "rc=$rc: $out"
out=$(fm "md1 dev $(printf a; printf 'REPO=/tmp/x' | base64) ping"); rc=$?
[ "$rc" = 64 ] && grep -q 'under a scratch or code folder' <<< "$out" && ok "a checkout under /tmp is refused as the context" \
  || no "a checkout under /tmp is refused as the context" "rc=$rc: $out"
out=$(fm "md1 dev $(printf a; printf 'PATH=/x' | base64) ping"); rc=$?
[ "$rc" = 64 ] && ok "a context key other than REPO, RJAVA, RMAESTRO is refused" || no "a context key other than REPO, RJAVA, RMAESTRO is refused" "rc=$rc: $out"
out=$(MD_CODE_VERSION=9.9.9 fmac ping 2>&1); rc=$?
grep -q 'version 9.9.9 is not installed' <<< "$out" && grep -q 'installing it there from GitHub' <<< "$out" \
  && grep -q 'install-release' "$FM/ssh.log" 2>/dev/null; [ $? = 0 ] && ok "a release not on the Mac is installed through install-release, then asked again" \
  || no "a release not on the Mac is installed through install-release, then asked again" "rc=$rc: $out"
rm "$FM/home/.maestro-drive/code/dev"
out=$(fmac ping 2>&1); rc=$?
[ "$rc" = 3 ] && grep -q 'install.sh --dev' <<< "$out" && ! grep -q 'from GitHub' <<< "$out" \
  && ok "dev code not on the Mac is named, with the user's install.sh --dev" || no "dev code not on the Mac is named, with the user's install.sh --dev" "rc=$rc: $out"
out=$(fm "md1 dev a install-release"); rc=$?
[ "$rc" = 64 ] && ok "a session cannot install dev code through the dispatcher" || no "a session cannot install dev code through the dispatcher" "rc=$rc: $out"
ln -sfn "$REPO" "$FM/home/.maestro-drive/code/dev"

# Every verb bin/ asks for is one verbs.sh has, and every verb verbs.sh has is
# asked for (or is ping, mcp's stdio, or a setup verb init.sh asks by _mac_at).
have=$(sed -n 's/^  \([a-z][a-z0-9-]*\)) .*/\1/p; s/^  \([a-z][a-z0-9-]*\))$/\1/p' "$REPO/remote/verbs.sh" | sort -u)
used=$(cat "$REPO"/bin/*.sh | grep -o '_mac\(_at "[^"]*"\)\? [a-z][a-z0-9-]*' | awk '{print $NF}' | sort -u)
grep -q '_md_line mcp' "$REPO/bin/mcp.sh" || used="$used"$'\n'"mcp-missing"
miss=$(comm -13 <(echo "$have") <(echo "$used")); unused=$(comm -23 <(echo "$have") <(echo "$used") | grep -vx 'ping\|get\|install-release\|mcp')
[ -z "$miss" ] && ok "every verb bin/ asks for is in verbs.sh" || no "every verb bin/ asks for is in verbs.sh" "missing: $miss"
# A verb no script asks for is one the docs give sessions as mac.sh <verb>.
undoc=; for v in $unused; do grep -rqE "mac\.sh $v( |\$|\`)" "$REPO"/SKILL.md "$REPO"/reference/*.md || undoc="$undoc $v"; done
[ -z "$undoc" ] && ok "every verb in verbs.sh is asked for by a script or given in the docs" \
  || no "every verb in verbs.sh is asked for by a script or given in the docs" "neither:$undoc"
# The docs give sessions no command the Mac now refuses.
left=$(grep -rnE "mac\.sh '|mac\.sh \"|mac\.sh --send" "$REPO"/SKILL.md "$REPO"/reference/*.md "$REPO"/physical-device.md "$REPO"/runners 2>/dev/null)
[ -z "$left" ] && ok "no doc gives mac.sh a raw command" || no "no doc gives mac.sh a raw command" "$left"
mkdir -p "$FM/home/.maestro/lib"; : > "$FM/home/.maestro/lib/maestro-x.jar"
for bad in "sim-log ../x 90 Runner" "sim-log $U 90 a;b" "test-artefact ../../.ssh/id" "docs-ask ../etc q" \
           "docs-ask https://evil.example/x q" "jar javap a;id" "jar cat ../x" "jar run x"; do
  read -r -a bv <<< "$bad"
  out=$(fmac "${bv[@]}"); rc=$?
  [ "$rc" = 64 ] && ok "refused: $bad" || no "refused: $bad" "rc=$rc: $out"
done
: > "$FM/key"; : > "$FM/ssh.log"
PATH="$FM/stub:$PATH" REPO= MD_CODE_VERSION=dev MD_SESSION_KEY="$FM/key" SSH_OPTS=() _mac_at fake ping >/dev/null 2>&1
grep -qF "[-F][/dev/null][-i][$FM/key][-o][IdentitiesOnly=yes][-o][IdentityAgent=none][-p][2222][-l][u][-o][ProxyCommand=nc %h %p]" "$FM/ssh.log" \
  && grep -qF "[fakehost][bash ~/.maestro-drive/dispatch.sh md1 " "$FM/ssh.log" && ! grep -q 'mac_rc' "$FM/ssh.log" \
  && ok "with the session key the client offers no other key and no agent" \
  || no "with the session key the client offers no other key and no agent" "$(cat "$FM/ssh.log")"
# No script sends shell to the Mac any more: the only ssh left is the client's
# own, install.sh's with the user's key, and _ssh itself (kept for packages
# built on lib.sh).
raw=$(grep -nE '(^|[^a-z_])(_ssh ["'"'"']|_push |ssh "\$\{SSH_OPTS)' "$REPO"/bin/*.sh | grep -v ':[0-9]*: *#' \
      | grep -v '^[^:]*/lib.sh:\|^[^:]*/install.sh:\|^[^:]*/macclient.sh:')
[ -z "$raw" ] && ok "no script in bin/ sends shell or copies code to the Mac" || no "no script in bin/ sends shell or copies code to the Mac" "$raw"
out=$(TRANSPORT=local bash "$REPO/bin/mac.sh" --send /etc/hostname 2>&1); rc=$?
[ "$rc" = 2 ] && grep -q 'gone' <<< "$out" && ok "mac.sh --send is gone" || no "mac.sh --send is gone" "rc=$rc: $out"
out=$(TRANSPORT=local RDIR="$FM/rd" bash "$REPO/bin/mac.sh" 'git status' 2>&1); rc=$?
[ "$rc" = 64 ] && ok "mac.sh with a raw command is refused" || no "mac.sh with a raw command is refused" "rc=$rc: $out"
out=$(TRANSPORT=local RDIR="$FM/rd" bash "$REPO/bin/mac.sh" ping 2>&1); rc=$?
[ "$rc" = 0 ] && grep -q 'maestro-drive' <<< "$out" && ok "mac.sh runs a verb" || no "mac.sh runs a verb" "rc=$rc: $out"
# The Mac's bash is 3.2, where "${a[@]}" of an empty array is an unbound
# variable under set -u: every array expansion in the Mac-side code is guarded.
bad=$(grep -nE '"\$\{[A-Za-z_]+\[@\]\}"' "$REPO"/remote/*.sh | grep -vE '\$\{([A-Za-z_]+)\[@\]\+"\$\{\1\[@\]\}"\}')
[ -z "$bad" ] && ok "no bare array expansion in the Mac-side code (bash 3.2 under set -u)" \
  || no "no bare array expansion in the Mac-side code (bash 3.2 under set -u)" "$bad"
# A server a verb leaves running holds none of the ssh channel: stdin from
# /dev/null and output to a file, or the verb's ssh call never returns (seen
# live: wall-start hung until its 180 s timeout).
# $( ) waits for every process holding its pipe, as ssh waits on the channel.
HG="$TMP/hang183"; mkdir -p "$HG/stub" "$HG/rd"; printf '#!/bin/sh\nsleep 20\n' > "$HG/stub/python3"; printf '#!/bin/sh\nexit 0\n' > "$HG/stub/lsof"; chmod +x "$HG/stub/python3" "$HG/stub/lsof"
t0=$(date +%s); out=$(PATH="$HG/stub:$PATH" RDIR="$HG/rd" timeout 15 bash "$REPO/remote/verbs.sh" wall-start 9991 127.0.0.1 ios); rc=$?; t=$(( $(date +%s) - t0 ))
[ "$rc" = 0 ] && [ "$t" -lt 12 ] && ok "wall-start returns while the wall runs on (${t}s)" || no "wall-start returns while the wall runs on" "rc=$rc after ${t}s"
t0=$(date +%s); out=$(PATH="$HG/stub:$PATH" RDIR="$HG/rd" timeout 15 bash "$REPO/remote/verbs.sh" relay-start 9992 1 r.log); t=$(( $(date +%s) - t0 ))
[ "$t" -lt 12 ] && ok "relay-start returns while the relay runs on (${t}s)" || no "relay-start returns while the relay runs on" "after ${t}s"
pkill -f "$HG/stub/python3" 2>/dev/null
bad=$(grep -n 'nohup' "$REPO/remote/verbs.sh" | grep -v '^[0-9]*: *#' | grep -v 'exec nohup .*) < /dev/null > [^&]* 2>&1 &$')
[ -z "$bad" ] && ok "every server a verb starts is a redirected group" || no "every server a verb starts is a redirected group" "$bad"

echo
echo "the Mac's verbs refuse a device another session holds (items 112, 183)"
# The guard above runs on this machine, so mac.sh went round it. The verbs that
# act on a device check the label on the Mac, against the BY the client sends.
HD="$TMP/held112"; mkdir -p "$HD/rd/labels" "$HD/mods/stubp"
printf '#!/bin/sh\ncase "$1" in\n  driver-scan) cat "%s/drivers" 2>/dev/null ;;\n  driver-idle) cat "%s/idle" 2>/dev/null ;;\n  *) echo "module $*" ;;\nesac\nexit 0\n' "$HD" "$HD" > "$HD/mods/stubp/platform.sh"
PEER=0000AAAA-0000-0000-0000-00000000000P; MINE=0000AAAA-0000-0000-0000-00000000000M
OLD=0000AAAA-0000-0000-0000-00000000000O; STALE=0000AAAA-0000-0000-0000-00000000000S
printf 'name=n\ngroup=g\nby=cyan \xc2\xb7 d978fd3\n' > "$HD/rd/labels/$PEER"
printf 'name=n\ngroup=g\nby=blue \xc2\xb7 aaaaaaa\n' > "$HD/rd/labels/$MINE"
cp "$HD/rd/labels/$PEER" "$HD/rd/labels/$OLD"; touch -d '2 days ago' "$HD/rd/labels/$OLD"
cp "$HD/rd/labels/$PEER" "$HD/rd/labels/$STALE"; touch -d "@$(( $(date +%s) - 7300 ))" "$HD/rd/labels/$STALE"
hv(){ RDIR="$HD/rd" RMODS="$HD/mods" BY='blue · aaaaaaa' bash "$REPO/remote/verbs.sh" "$@" 2>&1 </dev/null; }
for call in "platform stubp launch $PEER app" "platform stubp install $PEER /x" "platform stubp boot $PEER" \
            "platform stubp driver-up $PEER" "platform stubp kill $PEER app" "platform stubp uninstall $PEER app" \
            "install-all stubp $HD/rd/a.app app $MINE $PEER" "label-set $PEER n g blue" "label-clear $PEER" \
            "rig-down-one stubp $PEER" "label-clear-shutdown stubp $PEER" "driver-stop 99999 $PEER" \
            "drivers-stop-all" "labels-clear-all"; do
  read -r -a cv <<< "$call"
  out=$( [ "${cv[0]}" = flow-run ] && echo || true; hv "${cv[@]}"); rc=$?
  { [ "$rc" = 65 ] && grep -q "held by another session: cyan · d978fd3" <<< "$out" && ! grep -q '^module' <<< "$out" \
    && [ -e "$HD/rd/labels/$PEER" ]; } && ok "refused on a peer's device: $call" || no "refused on a peer's device: $call" "rc=$rc: $out"
done
out=$(printf 'appId: x\n---\n- back\n' | RDIR="$HD/rd" RMODS="$HD/mods" BY='blue · aaaaaaa' bash "$REPO/remote/verbs.sh" flow-run stubp $PEER 0 1 - 2>&1); rc=$?
[ "$rc" = 65 ] && ok "refused on a peer's device: flow-run" || no "refused on a peer's device: flow-run" "rc=$rc: $out"
out=$(hv platform stubp launch "$MINE" app); rc=$?
[ "$rc" = 0 ] && grep -q "^module launch $MINE" <<< "$out" && ok "this session's own device runs" || no "this session's own device runs" "rc=$rc: $out"
out=$(hv platform stubp launch "$OLD" app); rc=$?
[ "$rc" = 0 ] && ok "a label from a previous day does not hold the device" || no "a label from a previous day does not hold the device" "rc=$rc: $out"
out=$(hv platform stubp launch "$STALE" app); rc=$?
[ "$rc" = 0 ] && ok "a label from today over an hour old, with no driver, does not hold it" || no "a label from today over an hour old, with no driver, does not hold it" "rc=$rc: $out"
echo "$STALE 22099" > "$HD/drivers"; : > "$HD/idle"
out=$(hv platform stubp launch "$STALE" app); rc=$?
[ "$rc" = 65 ] && grep -q 'driver in use, on port 22099' <<< "$out" && ok "an hour-old label with a driver in use holds it" \
  || no "an hour-old label with a driver in use holds it" "rc=$rc: $out"
echo 7200 > "$HD/idle"
out=$(hv platform stubp launch "$STALE" app); rc=$?
[ "$rc" = 0 ] && ok "a driver idle over an hour does not" || no "a driver idle over an hour does not" "rc=$rc: $out"
rm -f "$HD/drivers" "$HD/idle"
out=$(hv platform stubp installed-info "$PEER" app); rc=$?
[ "$rc" = 0 ] && ok "a read on a peer's device runs" || no "a read on a peer's device runs" "rc=$rc: $out"
out=$(RDIR="$HD/rd" RMODS="$HD/mods" bash "$REPO/remote/verbs.sh" platform stubp launch "$PEER" app 2>&1); rc=$?
[ "$rc" = 65 ] && ok "a request with no BY is no one's, and is refused a held device" || no "a request with no BY is no one's, and is refused a held device" "rc=$rc: $out"
# The client sends BY in the request's context.
( . "$REPO/bin/macclient.sh"; _label_by(){ printf 'blue · aaaaaaa'; }
  l=$(MD_CODE_VERSION=dev _md_line ping); t=$(set -- $l; echo "$5")
  printf '%s' "${t#a}" | base64 -d ) > "$HD/ctx" 2>&1
grep -qx 'BY=blue · aaaaaaa' "$HD/ctx" && ok "the client sends the session's BY in the context" || no "the client sends the session's BY in the context" "$(cat "$HD/ctx")"
out=$(fm "md1 dev $(printf a; printf 'BY=blue · aaaaaaa' | base64 | tr -d '\n') ping"); rc=$?
[ "$rc" = 0 ] && ok "the dispatcher takes BY in the context" || no "the dispatcher takes BY in the context" "rc=$rc: $out"
printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" = 0 ]
