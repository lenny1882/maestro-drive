# maestro-drive — backlog (done)

Finished items, in number order. Open items are in `BACKLOG.md`.

## 1. One driver, one port — a second simulator cannot be driven — **DONE**

**What.** `McpMaestroSessionManager` keeps a `ConcurrentHashMap<deviceId,
session>` with no invalidation path and hardcodes `127.0.0.1:22087`. A second
device gets a second session object pointing at the same port, where the first
device's driver is still listening. MCP returns whatever device is on 22087 at
the time: with the iPad's driver there, `inspect_screen` for the iPhone's UDID
returned the iPad's tree.

**Why.** The wrong device's screen comes back looking exactly like a correct
answer. A screenshot requested for the iPad returns the iPhone.

- Reconnecting the MCP server, then touching the new device first, is the only
  thing that rebinds it.
- `pkill -f maestro-driver-ios` makes it worse: every later MCP call fails with
  `Device became unreachable during deviceInfo`.
- `maestro --device <udid>` from the CLI is ignored while another driver holds
  the port.

**Done.** `bin/drivers.sh` starts one driver per simulator, each on its own
port, using Maestro's own build products and `xcodebuild test-without-building`
with `TEST_RUNNER_PORT`. The port reaches the runner as `PORT`, which
`XCTestHTTPServer.swift` reads. `driver.sh` resolves the port from `DEV`.
Verified with an iPhone and an iPad driven simultaneously: a `launchApp` on one
left the other untouched. About 30 s cold per device, 12 s warm; reads
unchanged at 0.43 s. Mechanism in `reference/driver-api.md`, rules in
`SKILL.md`.

## 2. `DEV` does nothing for `driver.sh` — **DONE**

**What.** `driver.sh` never called `_dev()`; it talked to whatever driver was on
port 22087. `DEV` only reached `hier.sh`, `flow.sh`, `net.sh`, `publish.sh`,
`preflight.sh`, `shot.sh` and `bench.sh`. `SKILL.md` stated "Pin it before a long
run — the driver is per-device", which was false.

**Why.** `export DEV=<udid>` before a `driver.sh` command looked like it
targeted that device and did not. Commands went to whichever device held 22087.

**Done.** Built with item 1. `DEV=<udid>` selects the device for every
`driver.sh` command. With one driver and no `DEV` it uses that one; with
several and no `DEV` it refuses and lists them. The device-to-port map is read
from the live runner processes on the Mac: each runs out of its simulator's data
container, so its command line carries the UDID. Nothing needs keeping in step
by hand.

## 3. `net.sh` returns nothing — HTTP profiling is off by default — **DONE**

**What.** `ext.dart.io.httpEnableTimelineLogging` is off until something turns
it on, so `net.sh` returned an empty list with no explanation. A hot restart also
resets the flag.

A second cause: `remote/vmservice.sh`'s `valid()` accepted any reply containing
`"type"`. A collected isolate returns `{"type":"Sentinel","kind":"Collected"}`,
so after every hot restart the cached isolate passed validation and `net.sh` read
an isolate that no longer existed.

**Why.** An empty request list reads as a wrong isolate or a non-`dart:io`
client, and network capture gets abandoned. Both faults fire together after a
hot restart.

**Done.**

- `publish.sh start` reads the flag, turns it on, and reports which it was:
  `was off, now on — only calls made from here on are captured`, or
  `already on`.
- `net.sh` on an empty list checks the flag and says either that profiling was
  off, is now on, and the action should be repeated; or that profiling is on and
  the app has made no calls.
- `vmservice.sh` requires `"type":"Isolate"`.

Verified against a Flutter app on an iPad: capture works, both empty-list
branches print the right message, and repeating the action then shows the
request.

## 4. `published.state` cannot be found without reading the source — **DONE**

**What.** `LDIR` is defined only inside `config.sh`, so an ad-hoc VM service
call meant hunting for the state file first.

**Why.** Locating the file took five or six calls (`find`, greps of `lib.sh` and
`config.sh`, then sourcing it).

**Done.** `publish.sh start` and `publish.sh status` both print a labelled
block: base URI, isolate, profiling state, state file path, and the two ways to
read it — `net.sh`, or the exact two lines for an ad-hoc curl.

## 5. Building the branch on the Mac is not in the skill — **DONE**

**What.** Building a Flutter app on the Mac needed three facts worked out by
hand: the fvm-pinned SDK (`.fvm/flutter/bin/flutter`, nothing on `PATH`),
CocoaPods' `GEM_HOME=$HOME/.gem` with `$GEM_HOME/bin` on `PATH`, and the flavour
(`--flavor dev -t lib/main_dev.dart`).

**Why.** Working it out took 4.5 minutes against a 62-second build. Kept in a
per-project memory, each new app on the same Mac paid it again.

**Done.** `bin/build.sh` (local) and `remote/build.sh` (on the Mac), one round
trip. All three are worked out from the repo, not configured:

- **The SDK**, pinned first: `$REPO/.fvm/flutter/bin/flutter`, then the older
  fvm layout, then the version in `.fvm/flutter.version` under `~/fvm/versions`,
  then `PATH`, then the usual install locations. Pinned wins over `PATH`
  because it is the version the project expects.
- **CocoaPods**, only when needed. `GEM_HOME` is reported only if `pod` is
  absent from the build's `PATH`; setting it when not needed breaks a working
  install.
- **The flavour, from the bundle id.** Xcode names each build configuration
  `<Debug|Release|Profile>-<flavour>` and each carries its own
  `PRODUCT_BUNDLE_IDENTIFIER`, so `APP_ID` traces back to its flavour. A flavour
  counts only if both an Xcode scheme of that name and a
  `lib/main_<flavour>.dart` exist. That discards template entrypoints
  (`main_env.tpl.dart`), extension schemes, and either half alone. If the bundle
  id is not decisive it lists the candidates and refuses: the wrong flavour
  installs a different bundle id and leaves the app under test unchanged, with
  nothing reporting it.

`--detect` reports without building. `SKILL.md`'s rule that nothing builds
unprompted is restated; the script existing is not permission to run it.
Bitbucket access from the Mac is item 22.

Verified with a real build: 36 s end to end on an iPhone 16 simulator, 22 s of
it Xcode, then confirmed by item 6's check. Seventeen offline tests against a
fake repo of the same shape.

## 6. Nothing checks the installed app is the code under test — **DONE**

**What.** `preflight.sh` reported the repo branch and whether the app was
installed, but never compared them.

**Why.** A simulator running a build from a different branch, or a Mac checkout
on a different branch from the local one, makes every observation on screen
worthless. The manual check (`simctl get_app_container`, then grepping
`Frameworks/App.framework/flutter_assets/…` for a branch-only string) took three
or four calls.

**Done.**

- `remote/appcheck.sh` reads the installed bundle's executable timestamp and
  version from `Info.plist`, compares it with the newest commit in the Mac's
  checkout, and says which is newer. A separate file so it can be tested off a
  Mac; sent base64-encoded inside preflight's command, so preflight stays one
  round trip.
- `BUILD_MARKER` in the conf: an optional string only the build under test
  contains. Not named `APP_*`, because those are exported as project values and
  searched by `secrets.sh` as credentials. Adds about a second.
- Older than the newest commit is reported as STALE. Newer is not proof of the
  branch, because a checkout can move after a build, and the output says so.

Two silent bugs caught by the tests: `stat -f` exists on GNU too, where it means
file-system status and prints a block count; and reading a plist value from the
line after its key returns the next key's value when both sit on one line.
7 offline tests, with fixture timestamps on both sides of the comparison.

## 7. Exploration is one action per round trip, plus redundant sleeps — **DONE**

**What.** Only the journey verbs settled after acting. On the command line only
`tapon` and `type` waited; `tap`, `text`, `key`, `swipe`, `erase` and `launch`
did not. An action and a read also took two calls.

**Why.** Without a settle, a `sleep` after those verbs was doing real work, so a
rule of "never sleep" was false. With one, sleeps after settling verbs were pure
waste: of 190 sleeps counted across four driving runs, 112 followed a verb that
already settled and 42 followed one that did not.

**Done.**

1. **The command-line action verbs settle**: `tap`, `text`, `key`, `button`,
   `erase`, `swipe`, `launch`, `orient`. A settle timeout warns on stderr and
   leaves the exit status alone. Journeys keep the stricter rule, where a
   timeout fails the step. `SETTLE=0` means do not wait.
2. **`--tree` / `--nodes` on every action verb**, read directly after the verb,
   printing the screen once the action has settled. Not at the end of the line,
   because `type` takes the rest of the line as text. The screen prints even
   when the action failed. Measured 2.29 s combined against 2.61 s as two calls.
3. **`SKILL.md` rule 5** names every verb and says never add a sleep. Also in
   `reference/driving.md`, `reference/driver-api.md` and
   `reference/journeys.md`.

The inline tree renderer moved to `bin/tree.py`, verified byte-identical against
all three fixtures in both modes. `driver.sh` is tested offline for the first
time, with a stub `curl` and stub `lib.sh` giving it a fake device that is
always up, still and showing a fixture. Eleven cases.

## 8. On iPad the resolver works in the wrong coordinate space — **DONE**

**What.** `/touch` takes app-space coordinates, and app controls need no
conversion. What iOS draws — the status bar, permission alerts, the keyboard —
reports frames in the device's native space, which on a landscape iPad is
transposed. `/deviceInfo` returns `1194x834`, the same as the app root, so it
cannot reveal the mismatch. The status bar can: it is always a thin strip along
one edge, and `24x1194` against a `1194x834` screen means the spaces are
transposed, with its `x` giving the direction.

**Why.** System alerts and keyboard-occlusion checks used the wrong space on
iPad, so `tapon` on system elements missed and drivers fell back to raw
`tap x y` with hand arithmetic. Raw `driver.sh tap` on a landscape iPad is
unreliable even with the correct hand conversion `(834 − app_y, app_x)`.

**Done.** In `bin/resolve.py`, `system_transform()` converts system-drawn nodes
from native space into app space, and `keyboard_band()` takes the keyboard's top
edge from its size rather than its position. `tapon "^Allow$"` dismisses the
notification permission dialog first time, and a login journey runs unmodified
on the iPad. Covered by `test/run-tests.sh` with fixtures from both devices.

Verified in `landscapeLeft` on an iPad Pro 11-inch: `tapon` on a card's label
opened it first time where a raw `tap` at the hand-converted centre did nothing
twice. On iPad, use `tapon`, not raw `tap`. The navigation rail has no
accessibility entries and cannot be resolved by selector; that is item 26.

## 9. The occlusion refusal does not say what is covering the element — **DONE**

**What.** The keyboard-occlusion refusal gave no reasoning, so it could not be
told apart from a false positive.

**Why.** A correct refusal overridden with `--anyway` typed a stray character
into the field under the keyboard. The guard has since been fixed in both
directions (item 8), so the refusal is now trustworthy and naming the cause is
worth doing. The advice must not point at filter-then-return: item 14 measured
that the list does not always filter and `key return` commits nothing.

**Done.** The refusal shows its working: the element's centre, the keyboard's
top edge, how far below it the centre is, and how the edge was computed — the
screen height less the keyboard's thickness, measured from named containers
(`SystemInputAssistantView`, keyboard) by size, because their positions arrive
in the device's own space. It then says to dismiss the keyboard or scroll the
element clear, and to assert the result with `expect`. Printing positions next
to an app-space edge would invite the coordinate mistake the guard exists to
prevent, so it prints sizes and says why.

The off-screen refusal says which way and how far past the edge, and warns that
a node at `0,0 0x0` is off a scrolling container's viewport and dismissing the
keyboard does not bring it back.

`find --explain` carries the same reasoning. `keyboard_band` was split into
`keyboard_geometry`, which returns the edge, the thickness and the containers,
with `keyboard_band` kept as a wrapper. Nine tests, including one that fails if
the advice ever points at filter-then-return.

## 10. `init.sh --host X --detect` does not look for the checkout — **DONE**

**What.** `--detect` reported simulators and installed apps but not where the
app's checkout was on the Mac.

**Why.** Finding it took several SSH calls (`ls -d ~/src/* …`, then `find ~
-maxdepth 4 …`).

**Done.** `--host <alias> --detect` lists checkouts under the Mac's home and
marks the right one, in the same call. `remote/findrepo.sh` prints
`<path>\t<origin>`; `init.sh` ranks them.

- **Matches on the remote, not the directory name.** `git@host:org/thing.git`
  and `https://host/org/thing` both reduce to `host/org/thing` (lowercased, no
  `.git`, scheme or user). A name-only match is shown, labelled as one.
- **Prunes caches**: `Library`, `.pub-cache`, `.gradle`, `node_modules`,
  `Pods`, `.fvm`, `.Trash`, `.cache`, `.cocoapods`, `DerivedData`. Measured
  4.3 s and mostly `.pub-cache` clones unpruned; 3.3 s and twelve real checkouts
  pruned.

Verified against a real Mac: twelve checkouts, the right one first and marked
`<- same origin`. The whole `--detect` call is 5.1 s.

## 11. No screenshot crop or rotate — **DONE**

**What.** Landscape iPad screenshots came back sideways, and cropping evidence
to the defect meant `sips -r 270` and `sips -c … --cropOffset …` by hand on the
Mac, or probing the Linux side for an image tool. PIL is not installed there;
ImageMagick may or may not be.

**Why.** Each crop or rotation cost several calls, and nothing guaranteed a tool
was present.

**Done.**

- `bin/img.sh` crops, rotates and shrinks a PNG in pixels. ImageMagick if
  present, `sips` if running on a Mac, otherwise the file goes to the Mac and
  back (1.8 s), where `sips` always exists. `IMG_BACKEND` pins the choice.
  `--size` reads dimensions from the PNG header.
- `driver.sh shot` delivers the picture upright and in app-space points:
  `--on <pattern>` crops to a named element with `--pad`, `--crop x,y,w,h` takes
  points, `--scale` shrinks, `--raw` opts out.
- `shot.sh` takes the same three pixel options via `img.sh`. It has no
  hierarchy, so the upright correction and `--on` are not available there.
- `resolve.py --space` and `--rect` take the rotation and crop from the existing
  status-bar reading, so there is one detection.

Measured: iPhone shot 0.6 s (no hierarchy fetched when picture and screen
agree), iPad shot 1.2 s including rotation. 15 offline tests.

## 12. Build residue in the Mac's checkout blocks a branch switch — **DONE**

**What.** A build regenerates the tracked `ios/Podfile.lock` and
`pubspec.lock`, and those changes stop a branch switch on the Mac. `preflight.sh`
showed only `git status --short | head -5`.

**Why.** The branch switch fails and the lock files have to be found and
discarded by hand. Restoring simulator or app state is out of scope: testing
rebuilds from scratch (`simctl uninstall`, `install`, `launch`, login journey,
under a minute), which guarantees a first-run screen.

**Done.** `remote/gitstate.sh`, folded into `preflight.sh`:

```
branch     <branch>
residue    ios/Podfile.lock pubspec.lock
           regenerated by any build, and tracked, so a branch switch
           stops on them. Discard when they are not a real change:
             git -C <repo> checkout -- ios/Podfile.lock pubspec.lock
untracked  1 file(s) — these do not block a branch switch
```

The command is printed, not run: a `Podfile.lock` change can be a genuine
dependency update. Untracked files are counted, not listed, because they do not
block a switch.

Bug fixed on the way: the loop was `while read -r st path`, and on the Mac's zsh
`path` is tied to `PATH`. Reading a filename into it emptied `PATH`, and later
preflight sections failed with `command not found: tail` and
`command not found: appcheck`. The variable is `_p`; a test fails if `path`
returns. Verified on a real Mac with both lock files modified by a build.

## 13. The CLI fallbacks are labelled for the wrong situation — **DONE**

**What.** `hier.sh`, `flow.sh` and `shot.sh` opened with "FALLBACK ONLY. Prefer
the MCP server", but the usual reason to use them is MCP being bound to the
wrong device (item 1), which they did not mention.

**Why.** A reader working out a wrong-device problem found no guidance in the
headers.

**Done.** All three headers name the port-22087 binding and warn that running
them affects the device's driver. The exact effect is item 15.

## 14. Filter-then-return picks the wrong entry in a searchable dropdown — **DONE**

**What.** The skill's example app notes taught filter-then-return (type into a
dropdown, then `key return`) as the way to drive a searchable dropdown whose list
renders under the keyboard. It does not reliably commit the right row. Three
causes:

- **Journey tokenising.** A journey line was `${VAR}`-expanded and then
  `shlex.split`, so a value containing a space became two tokens. `text` in a
  journey took `${a[1]}` (first token only), where `driver.sh text` on the
  command line joined `"$*"`. `type` took `${a[2]}` and dropped the rest. A
  truncated string still filters a list and matches something, so the failure
  was silent.
- **Non-searchable dropdowns.** In a Flutter `DropdownMenu`, `enableFilter`,
  `enableSearch`, `requestFocusOnTap` and the filter callback can all hang off
  one `isSearchable` flag. Two dropdowns on one screen can look identical while
  only one filters. Typing into the other appends to its text, and `key return`
  neither commits nor closes; the next tap elsewhere closes the list and commits
  the first row. The text field and the list are independent controls, so a
  correct-looking field is not a selection.
- **`key return` commits nothing.** It dismisses the keyboard and leaves the
  list open. Tapping the row commits reliably. Rows past the menu's viewport
  report `0,0 0x0` and stay that way after the keyboard is dismissed. An open
  dropdown survives several further `driver.sh` invocations, including `tree`
  reads.

**Why.** The wrong row is committed and nothing reports an error. A form can show
the intended text while its backing selection is empty or different, and a
submit button stays disabled or the wrong value is saved. Correcting the skill's
example notes does not correct copies a project already took from them.

**Done.**

1. **Tokenising.** `bin/jtok.py` splits the line first and then expands
   `${VAR}` in each argument, so a value with spaces stays one argument for every
   verb (`tapon "^${PREFIX} Store$"` works), and `#` in a value is not a
   comment. `text` and `type` take the rest of the line in a journey and on the
   command line. The step log echoes the line as written, so `${APP_PIN}` is no
   longer printed expanded.
2. **Read-back.** `type` reads back what landed (`bin/typed.py`) and fails if
   the text is not on screen. A secure field never shows its contents, so a PIN
   step is exempt. `TYPE_VERIFY=0` turns it off. This does not catch a
   non-filtering dropdown, because the text did land; the docs say so.
3. **Assert the committed value.** `reference/journeys.md` tells authors to put
   an `expect` on the committed value after any step that commits.
   `SKILL.md` rule 6 reads "Assert inside the batch, and a filled field is not a
   set value": a control showing the right string may have committed nothing,
   so assert what the form now reads, never the text in the field. Also in
   `reference/driving-discipline.md`.
4. **Example notes.** `reference/apps/example-app.md` taught filter-then-return
   as verified and stated tapping a row never works. Corrected in place, with the
   wrong note left visible above the correction (item 16's shape).

The resolver refused row taps when a keyboard node sat parked at the bottom
edge; that is fixed under item 30. The prediction bar intercepting taps is
item 53.

Which dropdowns filter, and that tapping a dropdown's trailing arrow opens the
list without raising the keyboard, are per-app facts and belong in the project's
app notes.

**To do.** A row in a lazily rendered list that has not been rendered yet fails
with `resolve: no visible node matches`, which reads as absence. The message
could say the list may be scrolled or lazy, and to filter or scroll first.

## 15. Using the MCP tools destroys a `drivers.sh` layout — **DONE**

**What.** Running Maestro against a device — the MCP server, `bin/hier.sh`,
`bin/flow.sh`, `bin/shot.sh` — destroys that device's driver when the command
finishes, whether it succeeded or not. Measured with three drivers on 22087,
22088 and 22089: `maestro --device <second device> hierarchy` left that device
with no driver; the other two kept theirs.

**Why.** The next `driver.sh` call fails with `no driver for <udid>`, one call
after the cause. That reads as a dead relay or a broken app, not as something
the previous command did.

**Done.** `drivers.sh up` records what it started in `$LDIR/drivers.owned`
(`<udid> <port> <epoch>`); `down` and `down-all` clear it. `driver.sh` uses it to
explain the loss:

```
no driver for A0000002-....
  bin/drivers.sh up started one on port 22088 at 15:51, and it is gone.
  Running Maestro against a device destroys that device's driver when it
  finishes — the MCP server, bin/hier.sh, bin/flow.sh, bin/shot.sh.
  No other device is affected: the other 2 still have theirs.
  bring one up:  bin/drivers.sh up A0000002-...
```

A device the toolkit did not start gets the plain message. `drivers.sh list`
shows `was 22088 / GONE`. The registry is not a port map: the live process scan
stays the source of truth for ports, and this file only answers whether the
toolkit started a driver there. The headers of `hier.sh`, `flow.sh` and
`shot.sh` were corrected to say the named device's driver is destroyed.

Verified on a real Mac: failure reproduced, note shown, driver restored with
`drivers.sh up` and note cleared. Twelve offline tests.

## 16. Nothing re-checks a note once it is written — **DONE**

**What.** An app note recorded once was trusted indefinitely, with nothing to
distinguish a single sighting from a repeated measurement. Five notes turned out
wrong, two of them in `reference/apps/example-app.md`, which ships as the example
new projects copy.

**Why.** A wrong note sends the next reader to the wrong method with confidence:
rotating a simulator to fix a coordinate mismatch it did not cause, or using
filter-then-return (item 14).

**Done.**

- `bin/notes.sh add` takes `--measured`, `--once` or `--inferred` and refuses to
  write without one. No default, because a default would give every note the
  same confidence. The refusal names the three and says why.
- Notes are stamped `- (<YYYY-MM-DD>, measured) ...`. A note without a marker
  reads as `seen once`.
- The template says what each level means, that `seen once` must be looked at
  again before relying on it, and that confirming promotes it to `measured`
  with a second date.
- Correcting: mark the original **wrong**, write the correction as its own note
  with the measurement, and leave the wrong one visible. The example file
  demonstrates this.
- `SKILL.md`: a note that contradicts the screen is corrected in place before
  carrying on.

Two notes in the same file contradicting each other is a different failure;
that is item 19.

**To do.**

- A marker records doubt but does not stop a wrong value propagating. Add a
  reference rule: a value taken from a note that does not fit the field it is
  used for (a store id where a location belongs, free text where a selection is
  required) is suspect and must be checked before it is driven.
- A note about whether a bug reproduces should record the build mode and
  device. A debug simulator build can give a confident false negative for a bug
  that only shows on a profile or release build on hardware (items 6, 45).
- A caveat can expire: a hedge against a version mismatch stays worded as live
  after the versions converge. And stale evidence attached to a live finding
  (a request id, a record number) should be compressed into one note led by why
  it exists, not deleted.

## 17. The package has no version, manifest, installer or git — **DONE**

**What.** The package had no `VERSION`, `manifest.sh`, `update.sh`, installer
or git history. It was published by `ship.sh` rsyncing `src/` into a `build/`
directory symlinked into `~/.claude/skills`.

**Why.** A bad ship went live with nothing to roll back to. Nothing stated what
the published tree should contain, so a stray file or an edit made directly in
`build/` was invisible — and such edits were made, believing `build/` to be the
source, and would have been destroyed by the next ship. `build/` also drifted
the other way, missing content `src/` had.

**Done.** Packaged in the `claude-package-kit` house layout as its own git repo.
`src/` became `skill/`; the repo root carries `VERSION` (1.0.0), `manifest.sh`,
`install.sh`, `uninstall.sh`, `update.sh`, `lib/update-check.sh`, the release
workflow and a `/release` skill. `build/` and `ship.sh` are superseded.

- **Rollback.** Releases and `update.sh`: a bad version is a tag not installed,
  and the previous tarball stays on the release page.
- **Stray or missing files.** `manifest.sh` compares the installed tree with
  `skill/` file for file, and `install.sh` runs it on every install. It ignores
  `__pycache__/*.pyc` and `reference/staging/` (where `bin/notes.sh promote`
  parks findings), both of which appear only after use. `test/run-tests.sh`
  proves it catches a stray file and a missing one and does not flag those two.
- **Edits in the live tree.** `./install.sh --link` makes the live path a
  symlink to `skill/`, so an edit there is an edit to the repo, visible in
  `git status`. `SKILL.md` says to run
  `readlink -f ~/.claude/skills/maestro-drive` before editing, and that a copy
  install discards such an edit.

`ship.sh`'s gates are now cases in `test/run-tests.sh`: every shell and Python
file parses, and `lint-stdin.py` (item 84) finds nothing. Two more joined them:
every shell script carries its exec bit (eight did not, including `device.sh`,
whose missing bit broke item 46's recovery path), and the skill's behaviour
cases run from the installed copy rather than the checkout. The installer ends
by resolving `^SCAN$` from a captured iPhone hierarchy and checking the point is
`201 262.6`, so an install that cannot run reports failure. 25 packaging cases
and 360 skill cases. Client identifiers in `skill/` were handled by item 28.

---

## 18. `MAC_HOST` is one alias, so the Mac moving looks like the Mac being broken — **DONE**

**What.** `config.sh` took one `MAC_HOST` value and `lib.sh` handed it to every
`ssh`. When the Mac moved network, its alias pointed at the old address. The HTTP
half kept working because `MAC_FQDN` is resolved by the proxy, so only SSH
failed.

**Why.** Every call failed with `Connection timed out during banner exchange`
and `lost connection`, which reads as the Mac being asleep or off the network
rather than as the wrong alias.

**Done.** `MAC_HOST` takes a space-separated list. `_pick_host` in
`bin/lib.sh` uses the first alias that answers and caches it in
`$LDIR/mac-host`. A single value is never probed. Measured 0.3 s for one alias,
9 s the first time a list steps over a dead one, 0.4 s warm. When none answer,
the error names every alias tried and lists the others in `~/.ssh/config`.
Documented in `reference/connection.md`.

Two bugs the tests caught:

- `_pick_host` narrows `MAC_HOST` to the winner, so a later "more than one
  candidate?" check always answered no and the re-pick never fired. The list is
  captured at source time; capturing it inside the function fails because
  callers read it through `$( )`, a subshell.
- ssh takes the first value for a keyword, so `-o ConnectTimeout=8` after
  `SSH_OPTS` (which sets 15) did nothing. The order was swapped.

No project's conf is edited; a list is opt-in. Item 85 generalises this: the
wizard writes a `Host` block, an `/etc/hosts` line and an `allowedDomains`
entry per network together.

**To do.** `$MAC_HOST` used raw as a single host gets the whole list. A push to
`"$MAC_HOST:$REPO"` became `mac-a mac-b:…` and failed with
`hostname contains invalid characters`. Callers outside `_pick_host` — git
remotes, `scp` targets, the build/sync path — need an accessor that returns the
picked host, and the conf and docs should warn that `$MAC_HOST` is not itself a
hostname.

## 19. Two notes in one file can contradict each other unnoticed — **DONE**

**What.** Two notes in the same app-notes file, sometimes under the same heading
a few lines apart, could say opposite things about the same control, both marked
`measured`, and nothing read them together. Item 16's confidence marker does not
address this. One audit of a single `app-notes.md` found eighteen such
contradictions, including three incompatible measured answers to the iPad
coordinate transform; contradictions settled by hand drifted back.

**Why.** A contradiction does not merely confuse. One of the pair licenses the
wrong method: a note saying iPad app controls need no transform, next to one
saying they do, led to blind raw `tap`s instead of `tapon` (items 56, 57).

**Done.** `bin/notes.sh check` runs `bin/notes_check.py` over the app-notes file.
It reports pairs of notes under the same heading where one affirms a method or
behaviour and the other negates it, about the same named control or screen
element. It is conservative by design, because a checker that reports false
positives gets switched off. Notes containing `~~` strikethrough,
`**wrong**`/`**WRONG**`, `DID NOT REPRODUCE`, or starting with `CORRECTS` are
treated as superseded and skipped; notes marked `CONTESTED` are reported
separately as known conflicts. Covered by tests in `test/run-tests.sh` for a
contradiction, a superseded pair and a pair about different controls.

## 20. A branch switch appears to delete the project's journeys and app notes — **DONE**

**What.** A project's `maestro/` directory (journeys and app notes) is absent on
a feature branch cut before those files were committed.

**Why.** Driving the app with `maestro/` empty means re-deriving logins and
selectors by hand.

**Done.** Closed without a change: this is ordinary git, a merge brings the
files back, and `git show <commit>:maestro/app-notes.md` reads them without
switching branch.

## 21. Nothing dismisses the keyboard — **DONE**

**What.** The keyboard guard correctly refuses a tap on an element under the
keyboard, but `driver.sh` had no verb to put the keyboard away; `keyboard` only
reports whether it is up.

**Why.** Every caller had to invent a dismissal. `key return` dismisses the
keyboard on some screens and not others, and submits the focused field, which
can commit the wrong dropdown row silently. A raw tap at a blank point is not
discoverable, and on a screen filled edge to edge with rows there may be no
blank point.

**Done.** None of the driver's eighteen HTTP routes hides the keyboard, and
Maestro's own `hideKeyboard` is client-side Kotlin, not a driver call. So
`driver.sh dismiss [--no-key]` taps a point above the keyboard that sits on top
of nothing, falls back to `key return`, and says which method worked and what
`key return` may have committed. `--no-key` stops before `key return`. It reads
the keyboard back afterwards rather than assuming, reports a keyboard that will
not go as still up, exits 5 when there is no room above the keyboard instead of
tapping something, and taps nothing when the keyboard is already down. The
under-the-keyboard refusal names `driver.sh dismiss`. Covered by tests in
`test/run-tests.sh` ("putting the keyboard away").

## 22. Fetching from Bitbucket on the Mac fails as if there were no key — **DONE**

**What.** A plain `git fetch` on the Mac fails with `git@bitbucket.org:
Permission denied (publickey)`. The key exists at `~/.ssh/bitbucket`, but the
Mac's `~/.ssh/config` has no `Host bitbucket.org` block and a non-interactive
ssh session has no agent (`ssh-add -l` answers `Could not open a connection to
your authentication agent`), so `ssh -v` shows only the default
`id_rsa`/`id_ecdsa`/`id_ed25519` names being offered. Naming the key works:

```sh
export GIT_SSH_COMMAND="ssh -i $HOME/.ssh/bitbucket -o IdentitiesOnly=yes \
                            -o BatchMode=yes -o StrictHostKeyChecking=accept-new"
git fetch origin <branch>
```

Setting `core.sshCommand` in a repository's local git config fixes that one
checkout and no other.

**Why.** The error reads as "this Mac has no Bitbucket access", so branches get
moved to the Mac as a `git bundle` over `scp` when a fetch would do.

**Done.** `reference/setup.md` has a symptom-table row for `git fetch` failing
with `Permission denied (publickey)`: set `core.sshCommand` on the repo
(`ssh -i ~/.ssh/bitbucket -o IdentitiesOnly=yes -o BatchMode=yes`), or add a
`Host bitbucket.org` block with `IdentityFile` to the Mac's `~/.ssh/config`. The
toolkit does not write the Mac's ssh config itself. The separate review-branch
skill's "no key, use a bundle" instruction is owned by that skill; nothing to
change here.

## 23. `secrets.sh check` never checks that the conf is protected — **DONE**

**What.** `bin/secrets.sh check` skips the conf by design, since that is where
the values belong, and searches only what git tracks. So the one file that
holds the credentials is never examined, and whether it is protected depends on
a `.gitignore` line the check never reads.

**Why.** On a branch cut before the `.gitignore` line was added, `git status`
lists the conf as untracked while `check` reports `clean`.

**Done.** `check` runs `git check-ignore -q` on the found conf in its own
repository. If the conf is not ignored it prints `WARNING: <conf> is NOT
gitignored.` with the line to add to `.gitignore`, counts it as a finding and
exits 1.

## 24. Concurrent reviews of several branches share one VM-service cache — **DONE**

**What.** Several devices are already drivable at once: `drivers.sh` allocates
a driver port per booted device from `DRIVER_PORT_BASE` (first device 22087)
and `driver.sh` finds the port from live processes, with no `Simulator.app`
window needed. Three things blocked concurrent reviews of several branches:

- The VM-service cache was single-tenant. `publish.sh` and `net.sh` read a
  remote cache hardcoded to `$RDIR/vmservice` and local state at
  `$LDIR/published.state`, shared across all runs.
- Every flavour build of an app shares one bundle id, so nothing on the device
  says which branch is installed, and `preflight.sh`'s freshness check compares
  against one checkout's newest commit.
- The Mac's repo holds one checked-out branch. `flutter-hot-reload-mac`'s
  `bin/start.sh` runs `git checkout <branch>` on the shared `$REPO`, and
  `build.sh` builds whatever is checked out.

**Why.** Two concurrent `flutter run`s overwrite each other's base URI and
isolate id, so network reading breaks (`publish.sh` printed a base URI of
`http://:9100/…` with an empty host). A `git checkout` on the shared repo moves
HEAD off in-progress work with uncommitted files, a silent clobber. Any use of
the `maestro` CLI or the MCP server destroys that device's driver (item 15),
and the MCP server uses port 22087 Mac-wide for whichever device it last
talked to: a leftover `simulator-server` holding 22087 made `inspect_screen`
fail with "Device became unreachable" while `list_devices` showed the device
connected, and kept respawning on 22087. Raising `DRIVER_PORT_BASE` above 22087
(item 1) moves `driver.sh`'s own driver clear of it. The app's shared dev
backend also needs a separate tenant per concurrent run (one store, account or
similar per branch).

Capacity on an 8-core, 16 GB Mac: a booted simulator plus driver plus
`flutter run` is estimated at about 2 GB, so three concurrent reviews are
realistic and four optimistic. Xcode builds are the CPU spike, so serialise
builds and parallelise driving.

**Done.** `publish.sh` and `net.sh` derive a device suffix (from `DEV`, else the
resolved driver, else empty) and name the files `$RDIR/vmservice-$DEV`,
`$LDIR/published-$DEV.state` and per-device `net*.json` scratch. With no
suffix the single-device path keeps the shared names unchanged. `SKILL.md`
("Reviewing several branches at once") documents `BUILD_MARKER` as required for
concurrent runs and its own checkout or `git worktree` per run as a safety
requirement. Verified on a Mac with two booted simulators each under
`flutter run`, `PUBPORT=9100`/`9101`: publishing for device B wrote
`published-<B>.state` and left device A's file untouched, no shared
`published.state` was written, `net.sh` with `DEV=A`/`DEV=B` each read its own
relay, and the Mac held two `vmservice-<udid>` caches. Not built: worktree
automation, per-run tenant separation, and a per-device relay LAN port; the
relay port is `PUBPORT` (default 9100), set per run.

## 25. Which branch the project's `maestro/` directory is on — **DONE**

**What.** Two notes files disagreed on which branch of the project held its
`maestro/` journeys and app notes.

**Why.** Driving from a checkout of the wrong branch means no project notes (item
20).

**Done.** Settled from the local checkout: the files are on the project's main
development branch and on the feature branch alike, from the same commit.
Nothing to change in the toolkit.

## 26. Controls with no selector can only be tapped by coordinate, and nothing says how — **DONE**

**What.** Some controls cannot be reached by any selector: a container with no
frame in the accessibility hierarchy (an iPad navigation rail), icon buttons
with no text, and a free-text field with no accessibility label. They can only
be tapped by coordinate. The rail's points depend on orientation: they hold in
`landscapeLeft`/`landscapeRight`, and in `portrait` the safe-area inset moves
and the top item is missed.

**Why.** A stored coordinate is fragile on four axes: keyboard up or down, text
size, orientation and device size. A journey tuned on an iPhone 16 Pro and run
on an iPhone 16 Pro Max landed nothing past its opening swipe. The failure is
silent: a wrong point makes `tap` report `ok` and the state does not move.

**Done.** `reference/driving.md` has a "When there is no selector at all"
subsection after the wrong-bounds section. It names the three shapes (no-frame
container, unlabelled icon, unlabelled field), the four fragility axes and the
silent-tap failure, and gives the method: derive the point from `driver.sh
nodes` (which prints the unlabelled containers `tree` hides), tag it
DERIVED-NOT-MEASURED, re-read rather than trust a stored point, and assert that
the state moved. A raw-coordinate journey is device-specific unless proven
otherwise; one that must run on several sizes resolves by selector at run time
or carries per-device coordinate sets. Real values stay in each project's notes;
the section points at `reference/apps/example-app.md` for worked numbers. The
item-51 hook already exempts the no-selector case (item 57 makes raw `tap` the
fallback for exactly these), so no hook change was needed.

## 28. Machine and client data in the package — **DONE**

**What.** Files under `skill/` carried machine and client identifiers: the Mac's
host aliases in fixture strings in `skill/test/run-tests.sh`, comments in
`skill/bin/config.sh` and prose printed by `skill/setup/wizard.sh`; the Mac's
real LAN addresses in `test/run-tests.sh`; and the client app's name and ticket
keys. Earlier redaction had been applied inconsistently inside single files —
`skill/bin/config.sh:90` was sanitised while `:269` and `:309` were not.

**Why.** The repository is public. Anything in a tracked file or in history is
published.

**Done.** Every tracked file was swept and the values renamed to the
placeholders the rest of the repo uses (`mac-a`/`mac-b`,
`192.168.1.x`/`10.0.0.x`). Because the repo was already public, history was
rewritten: all commits across `main`, `release/v1.x` and the `v1.0.0` tag,
verified to leave the tip tree byte-identical, with the five values at zero
blobs afterwards. The `v1.0.0` release asset was rebuilt from the rewritten tag
and checked by download. GitHub still serves the pre-rewrite commits by SHA until
it garbage-collects the repository; removing them needs a GitHub support
request, not a change to this package. Four leftover files and directories
(a duplicate `docs/`, a pre-skill rules document, `build/` and `ship.sh`) live
in the pre-repo working directory outside this repository; nothing here
references or ships them, and deleting them is not this repo's to do.

---

## 29. `tapon` cannot take `--anyway`, and the refusal tells you to use it — **DONE**

**What.** The keyboard refusal (item 9) ends by advising `--anyway`, but `tapon`
took only `<pattern> [index]` positionally: `driver.sh` passed `$2` straight to
`_resolve`, which turned it into `--index "$2"`. `tapon --anyway "^SEARCH$"` and
`tapon "^SEARCH$" --anyway` both died in `resolve.py`'s argparse. `tapon --nodes
--index 0 "^Foo$"` reported `--index: expected one argument`, naming a flag the
caller had not got wrong. Only `find`, which forwards `"$@"`, accepted
`--anyway` and `--explain`.

**Why.** The advice could not be followed by the verb that gave it. The only
route was `find --anyway` then `tap x y`: two calls.

**Done.** `_resolve` in `bin/driver.sh` now takes `<pattern> [index]
[--anyway|--enabled|--disabled]`, sorting the flags out of the arguments after
the pattern and forwarding them to `resolve.py`, and `_tapon` passes all its
arguments through. `tapon <pattern> [index] [--anyway]` works, and the refusal's
advice is true. Tests confirm `--anyway` still overrides the refusal.

## 30. The keyboard guard fires when the keyboard is down — **DONE**

**What.** `keyboard_geometry()` in `bin/resolve.py` derived the keyboard's top
edge as `screen_h - thickness`, taking the keyboard's size and discarding its
reported position. On the iPhone a dismissed keyboard stays in the hierarchy
parked off the bottom (`0,874` or `0,946` on an 874-point screen), so the guard
fired whenever a keyboard node existed at all.

**Why.** Correct taps were refused. On an iPhone 16 Pro (402x874) with the
keyboard parked at `0,946`, a menu row at y=571.5, two buttons at y=574 and a
SUBMIT at y=798 were refused, and all landed correctly by raw `tap`. Item 14
relies on tapping the row to drive a non-searchable dropdown, and this refused
it. On the assertion path the damage reads differently: a numeric keypad
parked at `0,874` put the guard at `874 - 233 = 641`, so `expect` reported a
VERIFY button at centre y=649 as not found, which reads as the app having
changed (item 38).

**Done.** `keyboard_geometry()` takes `screen_w` and uses the keyboard's
reported position when its reported width matches the screen width (one
coordinate space, as on the iPhone) and its size only when it does not (an
iPad's native space, e.g. `3,0 425x1194`). If the resulting top is at or below
`screen_h` it returns `None`: a keyboard parked off the bottom covers nothing.
The refusal message carries the derivation for whichever path was used. Tests
cover both paths: the iPad native-space case still bands at 409, and a
full-width keyboard genuinely up at 569 still refuses a covered element with
the `driver.sh dismiss` advice. The `iphone-portrait-keyboard-up.json` fixture
is a parked keyboard, so the refusal-message and exit-5 tests use two synthetic
fixtures, `kb-pos` and `kb-size`, one per code path. Settled offline against
real captures, not re-measured on a live device.

## 31. `typed.py` passes when the text landed somewhere other than the field — **DONE**

**What.** `bin/typed.py` (item 14) checked that typed text arrived with a
substring match (`if wanted in t`) across every node in the tree (`for n in
walk(root)`).

**Why.** The check could not fail on the screens it exists for. Typing `LOC1`
into a field already holding `0042` gives `0042LOC1`, which contains `LOC1`, so
it passed; that append is what a non-searchable dropdown does to a field with a
value. And a filtering dropdown always renders a row whose label equals the
typed text, so the string is on screen whether or not the field received it.

**Done.** `bin/typed.py` finds the `hasFocus` node and compares what it holds
against the typed text by equality across `value`/`label`/`title`, not
`placeholderValue`, which is the hint. An appended value fails, and a menu row
with the same text no longer stands in for the field. A tap that missed onto
another field is caught, because that field has focus and holds the wrong
value. With no focused node it says so and passes, and a focused secure field
is still exempt. Nine offline tests on synthetic hierarchies replace the
substring tests, one case per hole.

## 32. `tree.py` runs the flag column into the label — **DONE**

**What.** `tree.py` printed `S` (selected) and `F` (focused) immediately before
the label with no separator: `button    S SETTINGS`.

**Why.** A label beginning with `S ` or `F ` could not be told from a flagged
one, the frame column stopped aligning on flagged rows, and a label copied into
a selector carried the flag with it.

**Done.** The flag is a fixed-width bracketed field, `[S ]`, `[SF]`, and four
spaces on an unflagged row, so columns stay aligned. Covered by tests.

## 33. Both renderers silently truncate the strings the skill says to copy verbatim — **DONE**

**What.** `tree.py` cut labels at 60 characters and `resolve.py` cut them at 50
in `find` output, with no mark. Matching is unaffected, since `texts()` returns
the full value.

**Why.** Skill rule 2 says to copy selector text verbatim from the hierarchy. A
61-character label shown at 60 gives a selector that will not match, with
nothing on screen saying why. A list card whose label is the whole card joined
by newlines runs well past 60.

**Done.** Both renderers append `…` when they cut a string (`tree.py` at 60, and
80 in its compact `text` mode; `resolve.py` at 50). Covered by tests.

## 34. `--explain` prints a marker per level, which reads as compounding — **DONE**

**What.** `find --explain` printed the same marker line once per nested level
(`marker 134x291.333 at 0,0 -> scale 3 offset -0,-0`, twice). `walk()` replaces
the transform at each marker rather than multiplying it, which is correct.

**Why.** A list of steps reads as applied in sequence, so the output read as
×9. The printed centre was right; anyone checking the working was misled.

**Done.** Consecutive identical markers collapse to one line with a
`(replaces, not compounds)` note. Covered by a test.

## 35. The keyboard test uses the centre only — **DONE**

**What.** The keyboard refusal tests only `cy >= kb_top`. A tall element whose
top half is clear is refused, and the refusal's advice ("scroll the element
clear") is about the element, not the point.

**Why.** The refusal did not say when an element was only partly covered.

**Done.** The centre test stays, because the tap goes to the centre. When the
element's top edge is above the keyboard, the refusal adds that it is partially
covered, not fully hidden. Done after item 30 fixed the edge itself. Covered by
a test.

## 36. A journey can stop after one line and report success — **DONE**

**What.** `_journey` in `bin/driver.sh` read the file with `while read … done <
"$file"`, putting the journey on fd 0. A verb that shells out to `_ssh`, which
passes stdin through to the remote by design (`lib.sh`), swallowed the rest of
the file, and the loop ended cleanly with status 0. It always struck after the
first executed line, because `_driver_bind` and `_rebind` run ssh once per
invocation, and only when the cached port map needed refreshing, so it was
intermittent.

**Why.** The whole point of batching with `expect` between actions is that a run
cannot report on a screen it never reached. Here journeys printed one `ok` line,
returned 0 with no `FAILED` line or tree dump, and left the app unconfigured.

**Done.** The read owns its own auto-assigned fd (`exec {fd}< "$file"`, `read -u
"$fd"`), per call, so nested `include`s do not clobber the parent's read. An
EOF check after the loop fails loudly (`journey: <file> stopped after line <n>
with '<line>' still to run — did not reach the end`). A blanket `</dev/null` on
every ssh was not applied, because callers rely on `_ssh` passing stdin.
`bin/lint-stdin.py` treats `read -u <fd>` as the documented fix. Two offline
tests via the stub driver: a stdin-draining verb no longer truncates, and a real
failure still stops and returns non-zero; the stub gained `jtok.py`.

## 37. Nowhere to keep a second set of test values — **DONE**

**What.** A project has one conf, so a second environment (a different store,
tenant, account or region) meant passing changed values on every command line.

**Why.** A long run of `KEY=value` on the command line is how a value gets set
wrongly and silently, and the PIN that must not move lives in the same file as
the values that do.

**Done.** `PROFILE=<name>` makes `bin/config.sh` layer `.maestro-drive.conf.<name>`
over the base conf, and errors with `profile '<name>' not found — expected
<file>` when it is missing. Covered by a test. `bin/secrets.sh check` still
checks the ignore status of the base conf only, not each profile file.

## 38. No way to assert enabled state — **DONE**

**What.** `expect` matched a label whether the control was enabled or not,
though `resolve.py` carries `enabled` on every match and `find` and `tree` print
`DISABLED`.

**Why.** "Present but disabled" and "present and usable" were
indistinguishable, so assertions such as "SUBMIT is disabled until a value is
chosen" could only be read off `driver.sh tree` by eye and never failed a run.

**Done.** `resolve.py` takes `--enabled`/`--disabled` and exits 3 when the
match is in the other state. `_expect` passes them through, and journeys write
`expect "^SUBMIT$" disabled` or `enabled`. The failure prints `expect: /<pat>/
not found or not enabled` (or `not disabled`). Covered by tests on a synthetic
fixture.

## 39. `vmservice.sh` finds nothing while `flutter run` is healthy — **DONE**

**What.** `remote/vmservice.sh` rediscovered the Dart VM Service base URI only
from `xcrun simctl spawn "$DEV" log show --last 5m`. An app started more than
five minutes earlier had scrolled out of that window. Separately, `publish.sh`
built a URI with no host (`http://:9100/...`), because `ssh -G "$MAC_HOST"` was
handed the whole alias list (item 18) and returned no hostname.

**Why.** `bin/publish.sh` reported `no VM service found - is the app running in
debug?` with a live debug `flutter run` attached, the opposite of the truth,
and `bin/net.sh` then returned empty, which reads as the app making no HTTP
calls.

**Done.** `remote/vmservice.sh` reads the `flutter run` log first, from
`$FLUTTER_RUN_LOG` (default `/tmp/flutter-run.log`, the recipe in `SKILL.md`)
and `$FRUN_LOG` (`/tmp/frun.log`, the `flutter-hot-reload-mac` skill's), most
recent first, and takes the first URI with a live isolate. It falls back to the
simulator system log (`VM_LOG_WINDOW`, default 5m) only for an app started
without a redirected log. The failure message distinguishes "no URI in any log"
from "URI found but no live isolate". `publish.sh` calls `_pick_host` first and
errors if no LAN IP resolves, instead of emitting a hostless URI. Two offline
tests with a stub `xcrun`, a stub `curl` and a temporary `flutter run` log.

## 40. `bin/build.sh` can finish without installing — **DONE**

**What.** The install loop in `remote/build.sh` ended each iteration on `xcrun
simctl install … || echo "install failed" >&2`, so the echo was the last command
and a build that installed nothing exited 0.

**Why.** A build reported success with the old binary still installed, and only
`bin/preflight.sh` reporting STALE showed it. Same class of failure as item 36:
success reported for work not done.

**Done.** The loop tracks failures and exits with their status, and after an
install returns 0 it confirms the bundle is resident with `simctl
get_app_container`. The `_ssh` exit status propagates, so local `bin/build.sh`
returns non-zero too. Whatever interrupts the install, including the build
being detached with `nohup`, now fails instead of passing. Three offline tests
with a stub `xcrun`: install fails, install succeeds but the app is not
resident, clean install.

## 41. `expect` cannot wait for a condition — **DONE**

**What.** `expect` and `expect-not` called `_resolve` once and answered at once.
`settle` waits for the screen to stop moving and returns at once on a still
screen, and `wait <n>` is a blind sleep. So nothing could wait for a condition
that changes without the screen moving: a transient banner clearing on its own
timer (one sat over a CANCEL button for 2–3 s and took the tap), a status
arriving by poll or push, or an off-screen state such as a build finishing or
the app going online or offline. Maestro's equivalent is `extendedWaitUntil`.

**Why.** Converted Maestro flows became blind `wait 5`s. Hand-rolled poll loops
filled with `sleep`, and a poll that printed only on change was
indistinguishable from a hang. A `settle` straight after opening a transient
overlay (a dropdown, a menu) can return on the closed state and leave a journey
on the wrong screen; a bare `settle` in a journey caps at 10 s, against the
driver's 20 s `isScreenStatic` ceiling.

**Done.** `expect "^X$" <n>` and `expect-not "^X$" <n>` poll `_resolve` once a
second up to `<n>` seconds, print a heartbeat line each tick (`waiting for …
(1/2s)`), return as soon as the condition is met, and fail naming the limit. The
default timeout stays 0, so existing journeys do not start waiting, and a
non-numeric timeout is treated as 0. `expect-cmd <command> [timeout]` (default
30) polls an arbitrary command once a second with the same heartbeat and fails
with `expect-cmd: command did not succeed after <n>s`. `reference/journeys.md`
documents the timeout form and warns not to `settle` immediately after opening
a transient overlay: act on it in the same step, or `expect` the element.
Covered by tests, including heartbeat and deadline timing.

## 42. No way to run a project's own script on the Mac — **DONE**

**What.** `bin/mac.sh` ran a command on the Mac but could not run a file that
exists only in the local checkout, which is the usual case for a script talking
to the app's backend when the API host is unreachable from the sandbox. The
Mac's checkout is a working copy on whatever branch it was left on, so a local
helper is absent there, and copying it in leaves untracked residue that
`preflight.sh` reports.

**Why.** The manual route was `mkdir`, `scp`, then `ssh` with the PIN passed
inline on a command line, where it can be echoed or logged. Non-trivial inline
commands also break on nested quoting, through `ssh` and through `osascript -e
'tell application "Terminal" to do script …'` alike. macOS ships no `timeout`
(only `gtimeout`, with coreutils), and `/tmp` on the Mac is cleaned during use,
so a script written there can vanish before it runs.

**Done.** `bin/mac.sh --send <file> [args…]` copies the file to `$RDIR/send/` on
the Mac (under `$HOME`, never `/tmp`), runs it with the conf's `APP_*` values
exported into the remote environment rather than interpolated into the command
line, streams stdout back and removes the file. Any time limit belongs on the
local side of the SSH call, not in the command sent.

## 43. `tree` has no compact mode — **DONE**

**What.** `tree.py` printed every node: twelve `key` rows with the keyboard up,
the status bar on every read, a label repeated on a card and its parent, and a
frame on every line. On an empty screen it printed a few container lines
and nothing else.

**Why.** Most reads only ask what is on the screen, and paid for the full
indented tree. An empty result could not be told from a failed read or a
loading spinner.

**Done.** A `text` mode in `bin/tree.py`, reached as `driver.sh text` or
`--text` after an action verb: it drops keyboard and status-bar element types
by type, not by a string list, dedupes on the label, omits frames, and prints
`(no text nodes — a modal, camera, or loading screen?)` on an empty screen.
`maestro hierarchy` was not adopted as the transport (7.7 s against 0.28 s, a
JVM, and `maestro --device` destroys the device's driver, item 15). Covered by
tests.

## 44. Four things a Maestro flow can say and a journey cannot — **DONE**

**What.** The journey format had no equivalent of Maestro's `clearState: true`,
conditional `runFlow: { when: { visible / notVisible } }`, `optional: true` on a
tap, or `scrollUntilVisible`.

**Why.** Device-setup flows that test login screens must start signed out, and
`launch` and `kill` keep the session. A step that differs by environment (a
language list with one or two rows, a `Back` that may or may not be needed, an
iOS push-permission alert that may not appear) meant forking the journey per
variant. A section below the fold by a variable amount meant blind swipes.

**Done.** In `bin/driver.sh` and `reference/journeys.md`:
- `tapon? <pattern>` taps if the pattern is on screen and continues silently
  if not.
- `include-if <pattern> <file>` and `include-if-not <pattern> <file>` guard an
  include on whether the pattern is visible, instead of a general expression
  language.
- `scrollto <pattern> [direction] [max]` swipes and resolves repeatedly until
  the pattern appears (default down, 20 swipes) and fails naming the limit.
- `clearstate` uninstalls the app from the simulator; `launch` reinstalls it.

Covered by journey tests through the stub driver. Item 41's waiting `expect` is
the matching change for `extendedWaitUntil`.

## 45. Physical iPhone support lived entirely outside the skill — **DONE**

**What.** Driving and building for a physical iPhone worked only by hand.
`bin/drivers.sh` and `remote/driverup.sh` are simulator-only, extracting
`driver-iPhoneSimulator` from `maestro-ios-driver.jar`, though the jar also
ships `driver-iphoneos`. The device-specific facts:

- The driver's HTTP server binds on the phone, not the Mac, so it needs a
  usbmux forward. `iproxy` is not installed and there is no Homebrew, but
  `/var/run/usbmuxd` is world-writable, so about 50 lines of Python do it.
- Nothing signs from an SSH session: `launchctl managername` is `Background`
  and `codesign` returns `errSecInternalComponent`. `osascript -e 'tell
  application "Terminal" to do script …'` runs in Aqua and signs with no
  password.
- The device tunnel idles out and Maestro then reports the device as not
  connected; a `devicectl` call immediately beforehand wakes it.
- A device build needs `--profile` (a debug build will not launch standalone on
  iOS 14+) and installs with `devicectl device install app`.
- Maestro 2.8.0 cannot build its own device driver: the project references a
  `MaestroDriverLib` target whose sources are in no jar. The prebuilt
  `driver-iphoneos` products, re-signed into
  `~/.maestro/maestro-iphoneos-driver-build/driver-iphoneos/Build/Products/`
  with a `version.properties`, make it skip the build.
- `maestro test` picks a random `TEST_RUNNER_PORT` per run (only `hierarchy`
  uses 22087). `MAESTRO_DRIVER_STARTUP_TIMEOUT` is in milliseconds.
  `launchApp`/`clearAppState` are unimplemented for physical devices in
  `LocalIOSDevice`; `tap`, `type`, `scroll`, `pressKey`, `takeScreenshot` and
  `viewHierarchy` route to the XCTest driver and work.
- Even without a driver, `devicectl` installs, launches and terminates apps and
  reads the app's prefs plist out of the data container.
- `devicectl` can report a phone `available` while `xctrace` lists it `offline`
  (locked, or not paired for instruments), so readiness cannot rest on one
  signal.

**Why.** Without it the skill was simulator-only, and every device step was run
by hand. A phone missing from the Mac's provisioning profiles, with no signing
certificate and private key for the team, cannot have a current build
installed, and the toolkit must not create records in the Apple account to get
round that.

**Done.** Driving path:
- `bin/device.sh up|down|list` is the physical-device counterpart to
  `bin/drivers.sh`. `up` copies the two remote helpers to the Mac, brings up the
  forwarder and a persistent driver, and registers the device; `down` tears both
  down; `list` shows live status.
- `remote/deviceup.sh` mirrors `remote/driverup.sh`: `xcodebuild
  test-without-building` against the re-signed `driver-iphoneos` products with
  `TEST_RUNNER_PORT=<port>`, plus the usbmux forwarder, a `devicectl` tunnel wake
  and a locked-phone refusal up front.
- `remote/iproxy.py` is the usbmux forwarder, parameterised as `<udid> <port>`.
  Both helpers now live under `runners/ios-device/`.
- `bin/lib.sh` keeps a `DEVICE_MAP` registry that `_driver_map` merges, so
  `_driver_bind` resolves a phone like a simulator and `DEV=<udid>` selects it.
  `DEVICE_PORT_BASE` (22187) sits above the simulator range.

App-build path: `bin/build.sh` has a device mode that runs a profile build
through the Aqua `osascript` route, where codesign works, and installs with
`devicectl`. It is gated on a local provisioning profile and refuses with
instructions when there is none; it never uses `-allowProvisioningUpdates`. It
installs the exact `build/ios/iphoneos/Runner.app`, not the first
`build/ios/*iphoneos*/*.app` (which picked a stale `Debug-dev-iphoneos` build),
and verifies that the bundle id `devicectl` reports equals `APP_ID`.

Verified against a physical iPhone XS Max: `bin/device.sh up <udid>` then
`DEV=<udid> bin/driver.sh nodes` returned the real hierarchy, and `bin/build.sh`
built and installed a profile build whose bundle id `devicectl` confirmed. One
offline test of the registry seam, and three for the device build (exact path,
wrong installed id caught, no-profile refusal).

Known edges: `driver.sh`'s `_start` only `pkill`s the exact `relay.py <DPORT>
<DRIVER_PORT>` string, so a stale relay on the same port with a different
target survives and holds the port; `device.sh down` plus a `pkill` clears it.
The persistent driver dying mid-run is item 46. The re-signed driver products
need rechecking on each Maestro upgrade, and `bin/docs-check.sh` (item 55)
watches the version. Launching and cold-restarting the app on a device has to
go through `devicectl`, not the driver, and is not yet wired into a device
driving helper.

## 46. The device driver dies mid-run and every error blames the relay — **DONE**

**What.** On a physical iPhone the on-device XCTest driver dies while it is
running, with the CoreDevice tunnel still `connected` and the usbmux forwarder
still up. `xcodebuild` reports the same death as `The connection was
invalidated`, `** TEST EXECUTE FAILED **`, `** BUILD INTERRUPTED **`, or a live
process whose HTTP server answers nothing. Nothing in the toolkit named this or
recovered from it.

**Why.** The failure surfaced as a relay fault: `driver.sh` printed `relay
started but http://<mac>:9101/status did not answer` and `tree.py` died with a
`JSONDecodeError` on empty stdin. Neither mentions the device, so the obvious
response is to restart the relay, which is not the fault. `drivers.sh list`
reported GONE without saying which layer went. Measured facts about the death:

- It is not the tunnel idling and not an HTTP idle timeout: with `/status`
  polled every 3 s the driver still lived only ~40–70 s, and `devicectl`
  reported the device `connected` at the moment of death.
- A `lockState` keep-alive (`xcrun devicectl device info lockState` every 10 s)
  does not hold the driver up, and it contends for the same tunnel: with it
  running, `xcrun devicectl device install app` failed with
  `com.apple.dt.CoreDeviceError error 3002` / `IXRemoteErrorDomain error 6`
  (`Connection interrupted`). That fix was dropped.
- `devicectl device process launch --terminate-existing` always kills the
  driver, so a cold relaunch must be followed by a driver restart.
- A first `devicectl` call can fail with `RemotePairingError error 4` /
  `Connection reset by peer` and succeed on a plain retry.
- A locked phone produces the same symptom, because XCUITest cannot attach to a
  locked springboard; unlocked, `maestro hierarchy` passed 3 of 3 on Maestro
  2.8.0 / Xcode 26.6. A phone lying flat produces it too (item 50).
- Maestro 2.9.0's iOS device driver is byte-identical to 2.8.0's, and the
  prebuilt driver's `Info.plist` says `DTXcode 2600` with SDK
  `iphoneos26.0.internal`, so neither a Maestro upgrade nor a re-sign changes
  the driver. Xcode 26.6 (17F113) is a public release, not a beta.
- Root cause: the Mac's CoreDevice service. When the driver on a phone kept dying
  within two minutes, restarting the phone changed nothing, while `sudo killall
  -9 remoted` on the Mac (it restarts itself in seconds) took four consecutive
  10-minute runs, prebuilt and source-built drivers alike, from under two
  minutes to alive at 600 s. Measured on an iPhone 11 on iOS 26.5.2 with Xcode
  27.0.

**Done.**
- `bin/driver.sh` `_ensure_device`: when a registered device's driver stops
  answering, it restarts it through `bash "$HERE/device.sh" up` and retries once
  per invocation. It self-gates on `_is_device` (the `DEVICE_MAP` registry), so
  a simulator never triggers it. It calls `bash` explicitly because `device.sh`
  could ship without an execute bit; a direct call failed with `device.sh:
  Permission denied` and the recovery never ran.
- `_start` `pkill`s any `relay.py <DPORT> ` regardless of target, so a stale
  relay pointing at the wrong port cannot hold the socket.
- `_devdrv_hint`: when `/status` fails it reads the tail of the device driver
  log on the Mac and prints it with the explanation that the on-device XCTest
  session died, not the relay. It first probes `devicectl … lockState` and, on
  `passcodeRequired: true`, leads with "the phone is LOCKED — unlock it".
  `deviceup.sh` refuses a locked phone with the same message. Both self-gate:
  nothing prints for a simulator.
- A third driver restart within ten minutes prints the `sudo killall -9
  remoted` instruction (`_restarts_note` in `driver.sh`, and `deviceup.sh`);
  `physical-device.md` says to restart `remoted` before anything else.
- Offline tests cover the `_is_device` gate, ensure-driver as a no-op on a
  simulator, the hint and lock check against a fake `_ssh`, and recovery
  through `bash` with a non-executable stub `device.sh`. The lock refusal and
  the restart path were verified against a physical iPhone.

## 47. `relay.py` relays into itself when the viewer is not running — **DONE**

**What.** `remote/relay.py` binds `0.0.0.0` and forwards to `127.0.0.1`.
`viewer.sh` starts it as `relay.py 9999 9999`, so when Maestro Viewer is not
running the forward target sits inside the relay's own bind. Every accepted
connection is handed back to `accept()`, a thread pair is spawned for it, and it
recurses. Nothing returns HTTP; `curl` through the sandbox proxy gets a `502`.

**Why.** `viewer.sh` printed `relay started, but nothing answered on port 9999`,
which reads as a network or name-resolution problem. The checks go to mDNS, the
LAN address and the sandbox proxy, all of which are fine. The real fault is that
no viewer is running. Binding the LAN address instead would close the loop but
would stop URLs built from `MAC_FQDN` following the Mac between networks.

**Done.** `relay.py` probes the target before binding when `lport == rport` and
exits non-zero with "no service on port <rport> to republish — start the
service first, then run the relay". `viewer.sh` checks for a live viewer first
and prints "no Maestro viewer is running on <host>, so there is nothing to
republish", with a warning not to run `maestro studio`, which starts its own
XCUITest driver and destroys a running one.

## 48. The `maestro-mac` MCP server hardcodes one SSH alias — **DONE**

**What.** The MCP entry ran a bare `ssh … mac-b "… exec maestro mcp"`. It always
dialled one alias. Every `bin/` script instead gets `lib.sh`'s `_pick_host`,
which tries each alias in `MAC_HOST`, caches the winner and re-picks if it stops
answering.

**Why.** When the Mac was on the other network, SSH timed out during banner
exchange, the process exited, and Claude Code reported the server as
`CONNECTION_CLOSED` while `bin/mac.sh` worked. Every MCP tool, including
`open_maestro_viewer`, was unavailable. Pointing the entry at the other alias
only moves the failure to the other network.

**Done.** `bin/mcp.sh` sources `lib.sh`, runs `_pick_host` and `exec`s `maestro
mcp` against the alias that answered (or locally, under the local transport).
The MCP config names the script and never a host, so a new network is added
only to the conf. `reference/setup.md` documents the entry. Item 85 is the
general case: files naming a network drift apart when updated separately.

## 49. Nothing says to replay the project's existing flows and journeys — **DONE**

**What.** The start-of-session sequence said to read the app notes but never to
list `maestro/flows/` and `maestro/journeys/`. Nothing said that a screen a
journey covers is replayed, not rediscovered, or that a journey found to be
wrong is fixed in place.

**Why.**
- Covered screens such as the first-run login get hand-driven tap by tap, and
  bugs already recorded in `COVERAGE.md` get re-investigated.
- Conf credentials are exported only into the process that sources
  `bin/config.sh`, which is `driver.sh`, not the caller's shell. `$APP_PIN` in a
  hand-built Bash command is empty, and the app answers as though the PIN were
  wrong. A journey or flow is the only correct way to type a credential.
- Listing the directory is not enough: a listed journey whose header names the
  exact starting screen still gets hand-walked unless the rule says the journey
  is the unit of work.
- A journey known to be wrong rots if the correction goes only into the notes.
  Forking a copy to dodge a bug (as `01-device-setup-v3.journey` did to avoid an
  item 41 `settle`) adds a duplicate instead of a one-line fix.
- A journey that hard-codes a volatile test value (a location since deleted from
  the backend) fails with `resolve: no visible node matches`, naming the
  selector, not the cause.

**Done.**
- Rule 1 ("Batch") in `SKILL.md`: the unit of work is a journey file, not a driver call.
  Before driving a screen, check whether a journey's header names it as the
  starting screen; if so run it, if not write one as you go.
- A start-of-session step lists `$JOURNEY_DIR` and `maestro/flows/` and names
  `COVERAGE.md` if present.
- Rule "A conf credential lives only inside this toolkit's own process": a
  conf credential is readable only there,
  so `${APP_PIN}` belongs in a journey or flow, never a hand-built command.
- `bin/preflight.sh` prints `journeys N files · flows N files · COVERAGE.md …`.
- `reference/journeys.md` "When a journey is wrong": repair in place, do not
  fork, write findings back into the journey, keep volatile data out of
  journeys. A new journey is written only when no existing file covers the path,
  with a header saying what it adds.
- Item 51's hook is the enforcement half.

## 50. A flat phone crashes the driver on the first touch, silently — **DONE**

**What.** Lying flat, a physical iPhone reports `.faceUp`. The prebuilt
on-device driver's `actualOrientation()` maps only `.unknown` to portrait, so
the first `POST /touch` kills it with `ScreenSizeHelper.swift:99: Fatal error:
Not implemented yet`, then `** TEST EXECUTE FAILED **`. Reads keep working. The
jar's own `ScreenSizeHelper.swift` handles `.faceUp`; the prebuilt runner is
compiled from older source than the jar ships (item 55).

**Why.** The symptom is item 46's: `settle: screen still moving after 20s`,
`relay … did not answer`, and `tree.py`'s `JSONDecodeError`. It reads as a
transport fault. No restart fixes it; the phone has to be stood up. Once item
46's restart started working, the restart emptied the driver log before
`_devdrv_hint` ran, so the cause was never named and every tap on a flat phone
crashed and recovered silently.

**Done.**
- `_devdrv_hint` in `bin/driver.sh` recognises the `ScreenSizeHelper` / "Not
  implemented yet" fatal and prints "this is the FACE-UP crash (item 50) …
  STAND THE PHONE UPRIGHT", before the item 46 message.
- `_ensure_device` calls `_devdrv_hint` before it restarts, so the log is read
  while the cause is still in it. A test gives the stub restart a working driver
  (`/status` answers 200 once `device.sh` has run) and fails on the old order.
- The driver built from `cli-2.8.0` source (`runners/ios-device/driver/build.sh`,
  item 99) does not crash: on a flat iPhone XS Max reporting `faceUp`, the
  prebuilt driver died on touch 1 and the source build answered 5 of 5 touches
  with 200. `deviceup.sh` starts the source build whenever a signed one exists
  and falls back to the prebuilt one with a note that it crashes on a flat phone.
- Not built: a pre-touch refusal for the prebuilt fallback. Xcode 27's
  `devicectl device orientation get` reads `faceUp` on a physical phone, so
  `driver.sh` could refuse a touch on a flat phone; the driver's own
  `DeviceInfoResponse` carries no orientation.

## 51. The skill has no way to ship a hook — **DONE**

**What.** A `PreToolUse` hook that blocks raw coordinate taps had nowhere to
live. It only ever fires on a command containing `driver.sh`, so outside the
skill it is dead code on every Bash call in every project. `ship.sh` had no
notion of a hook, and the skill's setup had no place to document one.

**Why.** Prose rules in `SKILL.md` and memories are read before the screen is on
the table; a hook fires at the moment of the tap. Without a way to ship it, the
hook either does not exist or outlives the skill it polices.

**Done.** `hooks/gate-journey-first.sh` ships in the skill. It matches a Bash
command mentioning `driver.sh` with a `tap` or `swipe` verb followed by literal
numbers, including the `$D tap 179 481` form; `tapon` is not matched. It exits 2
once per Claude Code session, then lets the call through, because raw taps are
legitimate where the tree carries nothing (the iPad nav rail). Its marker lives
in `$TMPDIR`, and it fails open if the marker cannot be written.
`reference/setup.md` gives the `settings.json` block: a second `Bash` matcher
under `hooks.PreToolUse` running `bash ~/.claude/skills/maestro-drive/hooks/gate-journey-first.sh`.
`bash <path>` is used because the sandbox refuses `chmod +x` under `~/.claude`.
A person adds the entry by hand. A sharper variant, one bump per distinct
command instead of per session, is noted in the script.

## 52. A project has nowhere to put a finding that is not about its app — **DONE**

**What.** `reference/app-notes-template.md` says that anything true of Maestro
or iOS generally stays out of a project's notes, but gave nowhere else to put
it. `~/.claude/skills/…` is overwritten by the next install (item 17).

**Why.** General findings (a Flutter framework bug, Maestro limitations,
code-signing and usbmux steps) and app bug findings pile up in `app-notes.md`,
which is read at the start of every run. One project's file reached 168 KB,
about 42k tokens, with 16 KB of sections that fail the template's own test, so
it is not read in full and the app findings are diluted. `bin/notes.sh add`
starts a new section when no heading matches by substring, which produced four
stub sections duplicating existing headings. Notes also outlive the app build
they were measured on, though most structural findings stay true, so retirement
has to be by re-check, not by date (item 16).

**Done.**
- `SKILL.md` "Keep the app notes" and the template's "What stays out": a finding
  that would still be true of a different app goes in the project's
  `maestro/tooling-findings.md`; a bug in the app goes in the project's bug or
  test findings; app notes are for how to drive the app.
- `notes_add.py` fuzzy-matches a new section against existing headings
  (case-insensitive, cutoff 0.6) and warns naming the closest. Two offline
  tests.
- `bin/notes.sh promote` copies the project's `maestro/tooling-findings.md` to
  `reference/staging/<project>-tooling-findings.md` for a person to fold into
  `reference/`.
- Not built: retirement of notes when the app's version moves on.

## 53. The resolver does not account for the predictive-text / QuickType bar — **DONE**

**What.** The iOS QuickType suggestion strip sits above the keyboard and is
drawn by the system. `resolve.py` treated the keyboard band but not the
prediction bar above it.

**Why.** A tap on a list row whose centre falls in the bar's band lands on a
suggestion and types it into the focused field (for example "The ") instead of
selecting the row. Seen on a simulator and on a physical iPhone, so it is not
simulator-specific.

**Done.** The bar appears in the tree as `SystemInputAssistantView`.
`keyboard_geometry` in `bin/resolve.py` records its band separately, and a
target whose centre falls in it is refused with "UNDER THE PREDICTION BAR — the
tap will land on the QuickType suggestion strip, not the element". The advice
under it names `driver.sh dismiss` and `--anyway`. A test checks a target in the
band is named as the prediction bar, not the keyboard. `reference/driving.md`
describes the behaviour.

## 54. Reading persisted prefs is a multi-step gotcha with no helper — **DONE**

**What.** Reading the app's persisted preferences took two non-obvious steps.
`defaults read` cannot see the app's domain, so the plist has to be read as a
file from the data container. And iOS flushes `NSUserDefaults` lazily, so the
app must be backgrounded before the read.

**Why.** Without the flush, freshly written keys are missing from disk and the
read looks like an app bug. On a device, the `devicectl device copy from` syntax
is easy to get wrong (`Error: Unknown option '--username'`). This is the
measurement the toolkit leans on most for verification.

**Done.** `bin/prefs.sh [pattern|--all|--raw]` backgrounds the app
(`platform.sh prefs-flush`), locates and reads the store (`platform.sh
prefs-read`), and filters to the framework's prefix (`framework.sh
prefs-prefix`, `flutter` by default). The iOS, Android and template runners
implement the verbs. Documented in `reference/driving.md` "Reading the app's
persisted preferences". Tests check the prefixes and that `prefs.sh` names no
platform command of its own.

## 55. The shipped docs mirror is wrong about physical iOS — **DONE**

**What.** The Maestro 2.8.0 docs mirror under `docs/pages` says in
`supported-platform__ios__uikit.md` that "Executing tests on physical iOS
devices is not supported yet", while `maestro --device <udid> hierarchy` on the
same Mac builds a device driver and drives the phone. `--apple-team-id` is
listed only under `record` and is hidden on `hierarchy` and `test`.

**Why.** A reference that wrongly says *no* ends investigations that would
succeed. Physical driving was declared impossible on the mirror's authority
before it was tested and worked.

**Done.**
- Rule "Test before you report a capability impossible" in `SKILL.md`: test a capability on the connected device before
  reporting it impossible; the mirror and the skill's assumptions are not
  authority over an empirical test.
- `bin/docs-check.sh` carries a known-wrong list for the pinned mirror version
  (`KNOWN_WRONG_FOR="2.8.0"`), printed even under `--quiet`: the physical-iOS
  denial and the hidden `--apple-team-id` flag, each naming `maestro <cmd>
  --help` as the authority and pointing at `physical-device.md`. It is gated on
  `MAESTRO_VERSION`, so a `docs-refresh.sh` to a new mirror drops it.
  `preflight.sh` runs `docs-check.sh`. Two offline tests.
- The device driver is now built from the matching Maestro git tag by
  `runners/ios-device/driver/build.sh` and signed by `sign.sh`; `deviceup.sh`
  prefers it (items 50, 99). Re-signing the prebuilt driver
  (`physical-device.md` §3) is the fallback.
- Not done: stopping shipping a mirror that goes stale silently.

## 56. Skill-usage lessons land where the next repo never sees them — **DONE**

**What.** Discipline for using the skill (screenshots are not for locating
elements, batch a sequence into one round trip, do not carry a coordinate across
calls) was being written into one project's memory or into `reference/`, not
into the part of the skill read before driving.

**Why.** A lesson saved to one repo's memory does not reach the next repo. Rules
in `reference/driving.md` and in memories loaded at start were not applied at
the moment of the tap; rules surfaced at the moment of the action were.

**Done.**
- Rule 3 in `SKILL.md` "The rules that matter most" ("Do not trust reported
  bounds") extended: do not carry a
  coordinate across calls; a form shifts 80–140 points when a keyboard opens or
  a menu closes, so resolve and tap in the same call. Rule 1 (batch,
  journey-first) and rule 2 (never author a selector from a screenshot)
  already covered the rest.
- `reference/driving-discipline.md` is the in-skill home for skill-usage
  discipline.
- Item 51's hook enforces the coordinate-tap rule.

## 57. The docs give contradictory iPad-tap guidance and never point at `tapon` — **DONE**

**What.** `reference/driver-api.md` (sourced from the driver's Swift) says
`/touch` coordinates are portrait-referenced and that the handler passes them
through `ScreenSizeHelper.orientationAwarePoint`, which rotates the point itself
in landscape. `reference/apps/example-app.md:53` stated the opposite: hand-convert
with `device_x = 834 - app_y`, `device_y = app_x`. Nothing told the operator to prefer
`tapon` on the iPad, where the resolver applies the landscape transform (item 8).

**Why.** A hand-transformed raw `tap` on a landscape iPad is a double transform
and misses, while `tapon` on the same element lands first time. The docs led
operators to coordinate arithmetic instead of the resolver.

**Done.**
- `reference/apps/example-app.md:53` is flagged, with a correction bullet: the
  driver already rotates, so `tapon` sends the right point and hand-applying
  `834 - app_y` double-transforms; the raw mapping is device-space only. It
  points at `driver-api.md` as the authority.
- `SKILL.md` rule 3 gains an iPad clause: use `tapon`; only raw-`tap` a node the
  tree cannot reach (the nav rail, item 26), and then in app-space coordinates,
  never a hand-rolled `834 - app_y`.
- `reference/driving-discipline.md` carries the fuller rule.

Measured on an iPad Pro (11-inch) (3rd generation) simulator after
`driver.sh orient landscapeLeft` (device and tree both 1194x834), A/B-tapping the
Privacy row in Settings from a General baseline: the app-space point (207,431)
lands; the hand-transformed (403,207) misses. `find --explain` shows the true
transform is `scale 1 offset -360,0`, a pure offset with no rotation term. A
portrait device running a landscape-locked app was not measured; the rule (set
the device to the app's orientation with `orient`, then `tapon`) makes it moot.

Related: items 8, 26, 51, 56.

## 58. No clean way to force a timed state, and nothing says to read the app's supported orientations — **DONE**

**What.** (a) Forcing a timed state (an idle-logout modal) was done by patching
the timeout in the app source. (b) Nothing told the operator to read the app's
`UISupportedInterfaceOrientations~ipad` before choosing an iPad or an
orientation.

**Why.** (a) A 45-second source fudge lost about 15 seconds to driving latency
over SSH, so the modal arrived before the screenshot, and the fudged build then
had to be reverted and rebuilt on every target simulator. (b) A landscape-locked
app has no portrait iPad layout; chasing one wastes devices, and a newer iPad
letterboxes a landscape-locked app, which narrows its coordinate space.

**Done.**
- `reference/driving.md` "Forcing a timed state": force timers through the app's
  configuration (Remote Config, environment variables, a feature flag), not a
  source edit. If only a source change works, leave at least ~30 seconds of
  headroom, rebuild from clean source before any real verification, and record
  the original value in the journey.
- `preflight.sh` prints the app's `UISupportedInterfaceOrientations` and `~ipad`
  arrays from its `Info.plist` (the `orientations` case in
  `runners/ios/platform.sh`), and `reference/driving.md` says to check them
  before choosing an iPad simulator.
- `reference/app-notes-template.md` gives the Remote Config key as the example.

Related: items 8, 24, 26, 57.

## 59. Home-directory dotfiles appear untracked at the repo root — **DONE**

**What.** `.bashrc`, `.zshrc`, `.profile`, `.gitconfig`, `.bash_profile`, an empty
`.gitmodules`, `.idea` and `.mcp.json` appear untracked at the root of the
checkout under test during driven reviews. The writer is not identified; it may
be the sandbox, a GSD or harness step, the bundle-to-Mac path, or an IDE.

**Why.** `git add .` or `git commit -a` sweeps them into a PR branch alongside
the real changes.

**Done.** Cause not established. `reference/driving.md` "Home-directory dotfiles
appearing at the repo root" documents the hazard, says to stage only named files
during a review, and gives the list to add to the project's `.gitignore` or the
global `~/.config/git/ignore`.

## 60. `erase` deletes backwards from the caret, so it cannot reliably clear a field — **DONE**

**What.** `erase` sends backspaces from the current caret position. If the caret
is not at the end, or the field holds text the step did not type, some text is
left, and the following `text` appends to it.

**Why.** The failure is silent: the step reports success and the field holds the
wrong value. Without a working clear-then-type, a journey gets forked to avoid
the field instead of being fixed (item 49).

**Done.**
- `driver.sh clear <pattern>` long-presses the resolved element, taps
  "Select All" from the iOS edit menu and deletes the selection; it skips the
  delete when "Select All" does not appear (an empty field).
- `driver.sh erase --all` sends 9999 backspaces instead of the default 50, which
  helps only when the caret is already at the end. Both work inside journeys.
- `reference/driving.md` says `erase` deletes only from the caret back and to
  prefer `clear` when replacing a field's contents.
- Covered by tests in `test/run-tests.sh` ("erase --all and clear").

Related: items 31, 49.

---

## 61. The app is restarted on failure instead of the hierarchy being read — **DONE**

**What.** When a journey fails or the screen is in an unexpected state, the
operator relaunched the app rather than reading the hierarchy, which already
carries field values, placeholders and layout.

**Why.** A relaunch throws away state that was already correct — for example a
selection the app remembers from a previous login — and the next journey then
fails because the screen it expects is gone. Each restart costs 30–60 seconds.

**Done.** `SKILL.md` rule 8, "Never restart the app in response to a failure":
read the hierarchy and decide whether to use a different journey, dismiss a
keyboard, or tap what is already on screen. The standing lesson is in
`reference/driving-discipline.md`.

## 62. relay.py connects upstream to `::1` (IPv6) but Maestro binds IPv4 only — **DONE**

**What.** `src/remote/relay.py` lines 38 and 55 called
`socket.create_connection(("::1", rport))`. The Maestro XCUITest driver binds
`127.0.0.1` only.

**Why.** Every upstream connect failed: `curl` from the LAN got "Bad Gateway"
and `curl http://localhost:<port>/status` on the Mac returned empty.

**Done.** Both calls changed to `("127.0.0.1", rport)`.

---

## 63. Xcode 27's `lipo -verify_arch` fails with multiple architectures — **DONE**

**What.** Under Xcode 27 (macOS 27), `lipo -verify_arch arm64 x86_64` exits 1 on
a valid fat binary; each architecture passes on its own. Flutter's
`debug_unpack_ios` target in `darwin.dart` passes all requested architectures in
one call, and `defaultIOSArchsForEnvironment` hardcodes `[x86_64, arm64]` for
`EnvironmentType.simulator`.

**Why.** Every `flutter build ios --simulator` fails once `debug_unpack_ios` runs
fresh. A flavour with a cached unpack output from before the Xcode upgrade looks
unaffected until the next `flutter clean`.

**Done.** `remote/build.sh` exports `FLUTTER_XCODE_ARCHS=arm64` on Apple Silicon
Macs before `flutter build ios --simulator`. This flows through
`xcode_backend.dart` (line 641) to `-dIosArchs=arm64`, so `lipo -verify_arch`
gets one architecture and passes. x86_64 simulator support is only needed on
Intel Macs. A separate consequence of the same upgrade — Swift precompiled
modules built by Swift 6.0.3 (Xcode 16) against a Swift 6.4 toolchain — is
cleared by removing `DerivedData/Runner-*` and running `pod install`. Verified
with a simulator build completing in 42.1 s.

---

## 64. The published viewer URL is a guess, and the page it lands on is idle — **DONE**

**What.** Four faults, each enough on its own to leave the Maestro viewer blank:

1. **The port is not 9999.** `maestro mcp` without `--viewer-port` picks a free
   local port, so live viewers sit on 9999, 10001 and so on. `config.sh` pinned
   `VPORT=9999`, so `viewer.sh` republished whichever viewer won that port,
   possibly not the one driving.
2. **The relay starts before its target exists.** `SKILL.md` and
   `reference/driving.md` told the operator to run `viewer.sh` first, but the viewer binds only
   when a `maestro mcp` server starts. `relay.py`'s `lport == rport` probe finds
   nothing and exits 1.
3. **That failure is invisible.** `viewer.sh` ran the relay with
   `>/dev/null 2>&1`, hiding "no service on port N to republish — start the
   service first", and printed advice to run `maestro studio --device <udid>`,
   which starts its own XCUITest runner and destroys the driver `drivers.sh` holds.
4. **With two simulators booted the page never starts a device.** The viewer
   bundle's auto-start returns early when `/api/device/targets` lists other than
   exactly one device, and there is no picker. The state stays
   `{"status":"idle",...,"streamUrl":null}`, the screen pane renders only under
   `status === 'streaming' && streamUrl`, and no `maestro.flow_state` is emitted.

**Why.** The viewer had never shown anything, and its one suggested remedy breaks
the running driver.

**Done.** Done inside item 65. `bin/viewer.sh` was rewritten: it discovers live
viewer ports instead of assuming 9999 (`viewer.sh list`), lets `relay.py`'s
stderr reach the caller, drops the `maestro studio` advice, and states that the
device picture is blank from anywhere but the Mac (the command rows and device
list cross a relay; the picture cannot). Live video is served by the wall
(item 65).

---

## 65. Watch every booted simulator at once, from one URL on this host — **DONE**

**What.** There was no single bookmarkable URL showing every booted simulator on
the Mac live, independent of which `maestro mcp` server is running.

**Why.** The viewer is per-server and per-device (item 64), so watching several
simulators meant hunting for ports that move.

Reading `maestro-cli-2.8.0.jar` established the mechanism: the stream is MJPEG,
produced by a bundled native binary (`~/.maestro/deps/simulator-server`), not
ffmpeg, so nothing needs installing on the Mac; it is per-`deviceId`; browser
input also goes to `simulator-server`; and it never touches XCUITest — the path
that would replace a driver is `McpMaestroSessionManager$createIOSDriver`, reached
by MCP flow tools, not `/api/device/start`. So the single-port limit on driving
(22087, `drivers.sh` header) does not constrain video.

**Done.** `bin/wall.sh` and `remote/wall.py` are new. The wall binds its own port
(`WALLPORT`, 9990), spawns `~/.maestro/deps/simulator-server ios --id <udid>` per
booted simulator, reads the `stream_ready http://127.0.0.1:<port>/stream.mjpeg`
line each prints, and re-serves each stream at `/device/<udid>/stream.mjpeg`.
One upstream connection per device feeds any number of browsers: it parses the
frames and regenerates the multipart response per client, so a late joiner gets
the current frame. It rescans every 5 s, adding and removing tiles as simulators
boot and shut down and restarting a capture process that dies. `bin/viewer.sh`
was rewritten as described in item 64.

Xcode 27 moved `SimulatorKit.framework` from
`Contents/Developer/Library/PrivateFrameworks/` to `Contents/SharedFrameworks`,
and `simulator-server` has the old path compiled in, so every stream fails with
"simulator-server exited before announcing stream_ready". `DEVELOPER_DIR` does
not steer it, and Maestro 2.10.0's binary is byte-identical to 2.8.0's. The fix
is a symlink:

```sh
sudo mkdir -p /Applications/Xcode.app/Contents/Developer/Library/PrivateFrameworks
sudo ln -s /Applications/Xcode.app/Contents/SharedFrameworks/SimulatorKit.framework \
           /Applications/Xcode.app/Contents/Developer/Library/PrivateFrameworks/
```

An App Store Xcode update removes it again; `bin/wall.sh status` checks for this
and prints both commands.

Verified with three simulators streaming (`/api/devices` lists all three `live`;
one stream returned 462 KB in four seconds) while the XCUITest drivers on 22087
and 22089 kept their pids and kept answering `/deviceInfo`. Ten tests cover the
MJPEG framer (including a boundary split across two reads) and the booted-device
list.

---

## 66. The wall's tiles say which handset, not what is being driven — **DONE**

**What.** With several simulators on the wall, handset names alone do not say
which agent is driving which device or which project it belongs to.

**Why.** On a shared Mac, the wall cannot be used to tell devices apart or to
find who set up a device.

**Done.** A label is a file, `$RDIR/labels/<udid>`, written over the existing SSH
connection; the wall reads it on each 5-second scan and stays read-only over
HTTP, since its port is reachable on the network. One file per device so writers
never collide and clearing is `rm`. `key=value` lines, not JSON, because they are
written by a shell heredoc through ssh. The file's mtime is the label's age; the
page greys a label untouched for an hour.

    ./bin/wall.sh label [<udid>] <name> [--group <g>]
    ./bin/wall.sh unlabel [<udid>]

With no udid it uses `DEV`. `bin/drivers.sh up` writes a default (`PROFILE` or
`APP_ID` for the name, the project directory for the group) without overwriting
a hand-set name; `down` and `down-all` clear labels. The page groups tiles under a
heading per group, ungrouped last with no heading.

Each label records its writer in a `by=` field: the colour from
`CLAUDE_SESSION_COLOUR` plus seven characters of `CLAUDE_CODE_SESSION_ID`, falling
back to `user@host` outside Claude Code. The page shows it under the name with
the age. A label without the field reads as blank.

Verified across three simulators (two named and grouped, one bare, `unlabel`
restoring a tile). Ten tests cover the label parser, age, staleness and the `by`
field.

---

## 67. A wall label outlives its session — nothing clears it, and the next session will not replace it — **DONE**

**What.** A simulator label on the wall was removed only by `bin/wall.sh unlabel`,
`bin/drivers.sh down <udid>` or `bin/drivers.sh down-all`, all typed by hand.
`STALE_AFTER = 3600` in `remote/wall.py` only greys the name; the label file is
untouched. And `_label_default` in `bin/drivers.sh` writes a label only into a
blank file, so it cannot tell a name set by hand from one left by a Claude Code
session that has ended. Both halves are one missing fact: whether the session
in `by=` is still alive.

**Why.** Any ending other than an explicit `drivers.sh down` — closed terminal,
exhausted context, crash — left the label and its driver up indefinitely. A new
session bringing a driver up on that simulator inherited the dead session's
name, `by=` and mtime, so the wall named the wrong work and its age kept
climbing. The label is the visible half of a stale driver.

**Done.** The wall stays read-only; whoever wrote a label removes it. Four
pieces:

1. **`SessionEnd` hook.** `hooks/rig-down-on-end.sh` runs `rig down` (item 76)
   for what this session booted, detached so it cannot hold the terminal, and
   always exits 0. `rig down` both clears the label and stops the driver, and a
   session that ends mid-journey is treated the same as one that ends cleanly.
   `install.sh` registers the hook; `reference/setup.md § 5` documents its
   settings block beside `gate-journey-first.sh`'s.
2. **Reclaiming a dead session's label.** `drivers.sh rig` renames
   unconditionally any device it has just booted (`_rig_rename`), since a device
   that was shut down cannot carry a hand-set name. Elsewhere `_label_default`
   reclaims a label only when all three hold: it names a different session; the
   device has no live driver; and the label is untouched for
   `LABEL_STALE_AFTER` (default 3600s, the threshold `wall.py` greys at). A
   session-id mismatch alone is not enough, because two live sessions share a
   Mac (item 80); and no-live-driver alone is not enough, because Maestro tears
   a driver down on every CLI or MCP run. Six tests, including a peer with a
   live driver and a peer whose driver was torn down a minute ago; the remote
   shell was also run on a real Mac against scratch files (blank→WROTE,
   ours→KEPT, peer fresh→KEPT, peer 113060s old→WROTE, peer with live
   driver→KEPT).
3. **`SKILL.md`.** The rig step says to run `rig down` when driving is finished
   and points at the hook for untidy endings.
4. **What a stale label looks like.** `remote/wall.py`'s `read_label` returns
   `{}` when the label's mtime falls on an earlier local calendar day, so the
   tile shows the handset and no name. Nothing is deleted: the file stays and
   `drivers.sh rig status` still prints `by=`. The one-hour greying is
   unchanged. Six tests, including a three-hour-old same-day label kept and
   greyed, and a one-hour-old label from before midnight hidden.

A simulator nobody has touched since its session ended is a boot problem, not a
label problem: item 88.

---

## 68. The wall's tiles were sized for a phone, so an iPad overflowed its card — **DONE**

**What.** In `PAGE` in `src/remote/wall.py`, `.sim` was capped at
`max-width:340px` while `.sim img` was `height:70vh; width:auto`, so nothing
capped the image's width. At 70vh of a 1080px window an iPhone 16 is 349px
wide (9px over), a portrait iPad Pro 11" 528px (188px over), and a landscape one
1082px (742px over). `.sim .err { max-width:280px }` repeated the hardcode.

**Why.** An iPad tile runs out of its card, and a phone overflows by a few
pixels unnoticed.

**Done.** In `src/remote/wall.py`:
- `.sim img { display:block; width:auto; height:auto;
  max-height:var(--tile-h, 70vh); max-width:46vw; }` — capped both ways, so a
  portrait iPad is height-bound and a landscape one width-bound.
- `.sim`'s `max-width:340px` is removed; the card takes its width from the
  image. `width:0; min-width:100%` on `h3`, `.sub`, `.who` and `.err` keeps text
  out of the intrinsic-width calculation, so a long label ellipsises instead of
  stretching the card.
- `tick()` sets `--tile-h` from the device count: 70vh up to two, 46vh up to
  four, 34vh beyond, so three tiles share a 1440px row.
- `min-width:260px` applies only to `.sim:not(:has(img))`, the error tile.

Verified by rendering the deployed `PAGE` with four fake devices (iPhone
393x852, iPad portrait 834x1194, iPad landscape 1194x834, an error tile with a
long message) in headless Chrome on the Mac at 1440x1080 and 900x900: no
overflow, three live tiles on one row at 1440, two rows with no horizontal
scroll at 900, labels ellipsised, error tile readable. Existing tests do not
touch `PAGE`.

**Not done.** A possible reflow when an MJPEG stream's first frame arrives (the
image has no intrinsic size before it) was not observed with static images and
was left alone.

---

## 69. `driver.sh swipe` posts `/swipe`; the driver's live route is `/swipeV2` — **DONE**

**What.** `bin/driver.sh` posted `/swipe` for the `swipe` CLI verb, the journey
`swipe` verb and `_scrollto`. Maestro itself posts `/swipeV2` (seen in its
`xctest_runner_*.log` for a working `scrollUntilVisible`), and the driver ships a
`SwipeRouteHandlerV2` test class, so `/swipe` is a v1 leftover. Same payload
shape, same app-space coordinates.

**Why.** On an iPad Pro 11-inch in `landscapeLeft`, `/swipe` answered 200 and
did nothing: fourteen swipes at durations 0.4–1.0s, absolute and normalised
coordinates, produced fourteen identical hierarchies, and `scrollto` reported
`not found after 6 swipes down` with the list unmoved. A silently inert swipe
reads as an app that will not scroll.

The cause is rotation. `/swipe` does not rotate its coordinates and `/swipeV2`
does. Measured in Settings (so no app framework involved) on the iPad, the same
payload to each route, relaunching to a fresh scroll position before each trial:

| device orientation | app frame | `/swipe` | `/swipeV2` |
| --- | --- | --- | --- |
| `landscapeLeft` | 1210x834 | no change, 2 trials | moved, 2 trials |
| `portrait` | 834x1210 | moved, 2 trials | moved, 2 trials |

In landscape the app node is 1210x834 while the status bar is 24x1210. `/swipe`
sends the point through unturned, it lands off the view, and the driver answers
200 because the request was well-formed. On a portrait iPhone the two routes are
indistinguishable across springboard paging, a UIKit list and a Flutter list.
This is a third instance of rule 3's subject, after the resolver and the raw-tap
rule: anything sending a raw coordinate must know whether it is in app space or
device space.

**Done.** All three call sites in `bin/driver.sh` post `swipeV2`, with a test
asserting exactly three `_post swipeV2` calls and one asserting
`reference/driver-api.md` documents `swipeV2`. `reference/driver-api.md` now
lists `swipeV2` as the live route and `swipe` as v1 and unrotated, correct only
while the app frame is portrait.

Not done here: `flow.sh`/the MCP server and `drivers.sh up` evict each other's
XCUITest runner, and the evicted side's next run spends ~35s reinstalling and
can end inside its own timeout without a single swipe. No note or warning for
this was added to `reference/driving.md` or `flow.sh`.

---

## 70. Nothing watches a device for a change over time — **DONE**

**What.** `expect` and `expect-cmd` (`src/bin/driver.sh`) poll once a second, in
the foreground, on one device, against a timeout, for a present/absent answer.
Nothing reports whether a set of rows changed, when, and from what to what,
across devices, for hours.

**Why.** Hand-rolled watchers fail in four ways: a fixed deadline expires before
the event; two watchers on one device write every change twice; a watcher
believed to be running never started, with no way to ask; and the log omits the
filter in force, so it cannot show which view was watched. Rule 5's ban on
`sleep` after a driver call does not cover these poll loops.

**Done.** `bin/watch.py` and the `driver.sh watch` verb:
`watch <pattern> [--context <pat>] [--interval n] [--cycles n]`, plus
`watch status` and `watch stop`. It samples through `driver.sh rows --json`
(item 72).
- No deadline: `--cycles 0`, the default, runs until stopped.
- A failed read logs `ERR` and never updates the baseline; a test checks that an
  identical sample after an `ERR` produces no `CHANGE`.
- `--context` is recorded on every line.
- One watcher per device; a second refuses and names the first.
- `watch status` prints `NOT watching` when nothing runs.
- The diff counts occurrences rather than testing set membership, because a list
  can hold the same text more than once.

Liveness is a claim file plus the log's mtime, and stopping is a file the
watcher polls for. A pid file does not work: each Bash call has its own PID
namespace, so `kill -0` fails on a live process. That fact is recorded in
`reference/connection.md` beside the `nohup` rule.

Nine tests. Verified on an iPhone 16 Pro Max: started under
`run_in_background`, `watch status` answered from a separate call, a second
start was refused, paging the home screen from another call logged `n=4 -> n=6`
with a `CHANGE` line, and `watch stop` ended it and cleared the claim (11
samples, 0 failed reads, 1 change).

Depends on items 71 and 72.

---

## 71. Three facts about detached work, none of them in the skill — **DONE**

**What.**
- (a) `nohup … &` from the agent's side dies with the Bash call: a
  `nohup` loop writes one tick and is gone by the next call.
- (b) The harness's `run_in_background: true` is the mechanism that survives,
  and nothing named it.
- (c) `sleep N; <read the log>` is refused by the harness, which points at
  `Monitor` with an until-loop.
- (d) A detached helper cannot find the project conf: `src/bin/config.sh`
  searches `$MAESTRO_MAC_CONF`, then upwards from `$PWD`, then `~/`, and a process
  started from `$TMPDIR` fails with `not configured for this project`.

**Why.** Watchers die silently, waits are rejected, and every detached helper
needs `MAESTRO_MAC_CONF` passed by hand. Item 70 depends on all four.

**Done.**
- `reference/connection.md` gains "What to use instead, when something genuinely
  has to outlive the call": `nohup` dies, `run_in_background: true` survives,
  `Monitor` with an until-loop is the wait, and anything detached must carry
  `MAESTRO_MAC_CONF`.
- `SKILL.md` rule 9 carries the same facts in four lines.
- `bin/config.sh` step 4: an upward-search hit is written to `$LDIR/conf-path`
  and used as the last resort when the upward search fails. It is only written
  from an upward-search hit, re-checked for readability before use, and the
  refusal message names the detached case and prints the cached path.
- `test/run-tests.sh` gains six cases (upward search, remembering, detached
  fallback, no cache refuses, refusal names the detached case, stale entry not
  trusted) and exports `TMPDIR` into its own scratch so tests never write the
  cache into the real scratch directory.

---

## 72. Nothing extracts a list of rows from the hierarchy — **DONE**

**What.** `driver.sh nodes` dumps every node, `bin/tree.py` renders a tree and
`bin/resolve.py` finds one element. Nothing returns every row matching a
pattern, in draw order, with its frame.

**Why.** The same thirty-line recursive walk of `axElement` was rewritten inline
in heredocs, untested, each copy differing (prefixes, zero-height handling,
sorting), so two logs of the same screen were not comparable.

**Done.**
- `bin/resolve.py` gains `--rows` and `--json` and a `_rows` printer: draw order
  (sorted by y then x), one fixed-column line per row with no diagnostics mixed
  in, and an empty list exits 0 with `n=0` rather than `no visible node matches`.
  Visibility is one of `vis`, `off`, `kbd`, `zero`.
- `bin/driver.sh` gains `rows <pattern> [--json] [--include-hidden]`.
- `SKILL.md`: `find` diagnoses one element, `rows` reads the list.
- Eight tests (draw order, `n=` agrees with rows printed, no match exits 0,
  `--point` still fails on no match, `kbd` marking, token set, `--json` shape and
  count).

Verified on an iPhone 16 Pro Max: 35 rows read off the springboard home screen,
the adjacent page's icons marked `off` at negative x.

---

## 73. `drivers.sh up` with no udid reshuffles every device's ports — **DONE**

**What.** Ports were assigned by walking the booted simulators, so a bare
`drivers.sh up` renumbered devices it was not given, and the relay port
moved with the driver port.

**Why.** A cached port then points at a different simulator: a hardcoded relay
port sent 22 swipes to another agent's iPhone after a restart moved the iPad to
the next port, and an iPad's driver came back on the iPhone's 22087. Drivers were
restarted needlessly, each costing an xcodebuild.

**Done.** Ports are sticky per device, remembered on the Mac.
- `bin/lib.sh` gains `PORTS_MAP` (`$RDIR/ports.map`) with `_ports_read`,
  `_ports_remember` and `_ports_forget`.
- `bin/drivers.sh` replaces `_free_port` with `_port_for <udid> <live> <ports>`:
  the remembered port if nothing live sits on it, else the lowest port no live
  driver and no other device's entry uses, then recorded. A running driver's
  port is recorded as is. The first device still gets 22087, the port Maestro's
  own client requires.
- `drivers.sh ports [list|adopt|forget [<udid>]]`; `adopt` records the running
  drivers' ports without touching them.
- Bare `up` names the devices labelled by another writer on the wall before
  walking them, and warns rather than refuses.
- `adopt` reads its list with `mapfile` before the loop, because `_ssh` passes
  stdin to the remote command and swallowed the rest of a process substitution.
- Nine tests, including a device remembered on 22088 while 22087 is freed by a
  dead driver, which the old rule would have reassigned.

Verified on a Mac with seven simulators booted: `ports adopt` recorded four live
drivers (22087, 22088, 22089, 22092) and restarted nothing; the iPad Pro 11-inch
keeps 22092 / relay 9106.

**Still open.** The relay port is derived from the driver port (`_dport_for`).
Nothing coordinates numbering across Macs or a rebuilt `$RDIR`; a Mac reboot
clears the map and the drivers together (item 79).

Related: items 24, 80.

---

## 74. What loads the Mac is booting simulators, not having them — **DONE**

**What.** Five simultaneous simulator boots with drivers and the wall running
showed 508 CoreSimulator processes and load average 735, and four drivers and a
simulator died. A device budget was proposed.

**Why.** Measurement shows process count is not the constraint:

| state | booted | runtime processes | 1-min load |
| --- | --- | --- | --- |
| steady, wall up | 7 | ~1,470 | **6** |
| 6s into one more boot | 8 | 1,554 | 13 |
| 18s | 8 | 1,633 | **102** |
| 36s | 8 | 1,630 | **123** |
| 60s | 8 | 1,659 | 105, falling |
| after shutting that one down | 7 | 1,467 | falling |

One boot takes the machine from load 6 to about 122 in 36 seconds and decays
once it settles. Simultaneous boots are a transient boot storm, and a driver
started into one is the one that dies. The wall costs one `simulator-server`
per booted device, started unconditionally by `scan_forever` in
`src/remote/wall.py`, and does not move the load.

**Done.**
- `bin/lib.sh` gains `_mac_load`, with the measurement in its comment.
- `bin/drivers.sh up` reads the load first and, above `${LOAD_WARN:-40}`, warns
  that a driver started during a boot is the one that dies, then proceeds.
- `SKILL.md`'s wall step carries the numbers and the rule: boot one at a time,
  wait for each to settle, do not start drivers during a boot.
- Item 76's `rig up` must serialise boots. The number of concurrent boots that
  causes outright failure is not measured; serialising makes it moot.

---

## 75. A wedged simulator answers every tap with success — **DONE**

**What.** After a load spike, touch injection can die while `/viewHierarchy`
still answers: taps and `text` report ok and nothing reaches the app.

**Why.** Every read looks healthy and every write is discarded, which is
indistinguishable from an app ignoring input — and "the app is broken" is
exactly the claim under test when reproducing a bug. This differs from rule 6,
which covers a tap that resolved to the wrong place.

**Done.** No driver route reports touch health, so it is inferred.
- `_wedge_check` in `bin/driver.sh`: an action verb that leaves the hierarchy
  byte-for-byte identical twice running prints a warning naming `probe`. A
  changed screen resets the count.
- `driver.sh probe` taps the blank point the resolver computes for `dismiss` and
  reports whether the tree moved. No change is reported as inconclusive, with how
  to tell the cases apart, and notes that restarting the driver does not fix a
  wedged simulator.
- Five tests.

---

## 76. There is no rig — bring-up, state and teardown of several devices is hand-assembled — **DONE**

**What.** Booting N simulators, starting a driver per device, labelling each on
the wall, and tearing it all down afterwards had no command. Only `build.sh --all`
existed.

**Why.** Each bring-up costs tens of minutes of hand-assembly, and a hand-built
teardown risks shutting down simulators the operator did not boot.

**Done.** `drivers.sh rig up|down|status`.
- `rig up [<udid>...]`, or `RIG_DEVICES` in the conf; refuses when given
  neither. Boots each device and waits it out (`simctl bootstatus`, then the load
  falling back under `LOAD_WARN`) before the next, and only then starts a driver
  per device and labels it. Serialising is item 74's requirement.
- It does not build or install; `build.sh --all` stays a separate, prompted step.
- `rig down` takes down only the devices this Claude Code session booted,
  recorded in `$RDIR/rig/<session>` on the Mac. A device already up, and a driver
  started on a device it did not boot, are left alone.
- `rig status` prints every booted device with driver port, relay port,
  ownership, and the wall label's `by=`.
- `_rig_rename` writes the wall label unconditionally for devices the rig booted,
  because `_label_default` never overwrites and cannot tell a hand-set name from
  one left by an ended session.
- `_rig_status` reads every label in one round trip before its loop, because
  `_ssh` inside a `while read` loop consumes the rest of the pipe.
- Ten tests.

Verified on a Mac with seven simulators and four other drivers: `rig up` booted
a spare iPhone 16e, settled at load 8.84, brought its driver up on 22090 / relay
9104; `rig down` removed only that device; a second `rig up` returned it to
22090 / 9104 (item 73's sticky ports across a full cycle).

---

## 77. Journey edits are blind string replacement, and units cannot be composed without a temp file — **DONE**

**What.** (a) Journeys were edited with inline `s = s.replace(old, new)`; a
replace that does not match rewrites the file unchanged and reports nothing.
(b) `SKILL.md` says to recompose units on the command line, but `script` took
file names only.

**Why.** (a) A failed edit reads as an edit that did not help. (b) Composing
units meant writing scratch `.journey` files into `$TMPDIR` that hold only
`include` lines, untested and invisible to the project.

**Done.** (b): `script --steps 'tapon "^X$"; expect "^Y$"'` runs a sequence with
no file; `;` or a newline separates steps, blanks are dropped, and the temporary
journey is removed afterwards. Three tests. (a) was done as item 83:
`bin/journey.sh edit <file> --replace-once <old> <new> [--dry]`, which exits
non-zero when the old text is not found.

Related: items 49, 60, 83.

---

## 78. `app-notes.md` grew without limit and nothing measured it — **DONE**

**What.** A project's `maestro/app-notes.md` reached 169,005 bytes over 1,302
lines. `SKILL.md` says the notes are read at the start of every run and must stay
short, but `notes.sh` (`init`, `add`, `path`, `promote`) and `preflight.sh` had
no size check.

**Why.** The notes are loaded at the start of every run, so an oversized file
buries the entries about driving the app under ones that are not.

**Done.**
- `bin/preflight.sh` prints `app-notes.md  <lines> · <KB>` and, past
  `${NOTES_WARN_LINES:-400}`, warns and names the archive command.
- `bin/notes.sh archive` opens a dated `app-notes-archive.md` beside the notes
  and lists entries that look superseded by keyword. It moves nothing itself,
  enforced by a test, because only a person can tell a superseded measurement
  from a current one.
- Three tests.

---

## 79. `/tmp/maestro-mac/` does not survive a Mac reboot — **DONE**

**What.** The toolkit's Mac state (`$RDIR`, under `/tmp/maestro-mac/`) is wiped
by a reboot, including the XCUITest runner build.

**Why.** Every driver rebuilds at about 30 s each, which presents as an
unexplained first run, and any hand-patched file there is lost.

**Done.** `reference/connection.md` names what lives in `$RDIR` and goes with a
reboot — the runner build, the copied helper scripts, the wall labels, the
per-device port map (item 73) and the rig claim files (item 76) — and states
that nothing worth keeping across a reboot belongs there.

---

## 80. Two agents driving one Mac have no protocol — **DONE**

**What.** Two agents driving the same Mac at once had no documented rules for
device ownership, port ownership (item 73), or restarting a driver another agent
depends on. Item 24 covers concurrent branch reviews, not this.

**Why.** Without a protocol, one agent's `drivers.sh up` or driver restart lands
on the other's devices, and shared test data lets one agent's actions corrupt the
other's evidence.

**Done.** A "Two sessions on one Mac" section in `reference/driving.md`: claim
devices by labelling them on the wall, never run bare `drivers.sh up`, read the
relay port on every call, announce a driver restart before making it, split test
data by account so neither run poisons the other's evidence, and share a toolkit
finding with the other agent at once.

Related: items 24, 66, 73.

---

## 81. Nothing says to establish whether a timed state can be forced before waiting for it — **DONE**

**What.** `SKILL.md` had no step telling a driver to ask, before waiting for a
timed state (a TTL expiring, a list shedding rows), whether that state can be
reached another way. Item 58 covers fudging a timer in the app source; this is
about not asking the question at all.

**Why.** Waiting for request TTLs to expire took hours. Cancelling the requests
produced the same list shed in forty-two seconds. Any state reached by waiting
is usually also reachable by a backend action, a config override, or an
equivalent user action with the same effect on the thing under test.

**Done.** Rule 10 in `SKILL.md`, ahead of "Test before you report a capability
impossible" (now rule 11): name the event, then name the three routes to it —
wait, backend action, config override — and say which is being taken and why,
before the waiting starts. Where the project has an API client, the backend
action is usually already there. Item 58's warning is cross-referenced on the
config-override route. `reference/app-notes-template.md` gains a **Forcing a
state** heading, so the route is written down the first time it is worked out.

---

## 82. A request to drive the app starts `flutter-hot-reload-mac` instead — **DONE**

**What.** A request to drive an already-installed app's UI can be routed to the
sister skill `flutter-hot-reload-mac`, which builds and launches from source.

**Why.** Hot reload starts a source build when the app is already installed and
only needed driving.

**Done.** Owned by `flutter-hot-reload-mac` item 16; nothing to change here. The
fix there is a `PreToolUse` hook on that skill's entry points that checks whether
the app is already installed on the target simulator and, if so, names this
skill and stops. The worked precedent for such a hook is
`skill/hooks/gate-journey-first.sh`, and hooks are registered by `install.sh`.

---

## 83. A journey edit is a blind string replacement — a no-match rewrites the file unchanged and says nothing — **DONE**

**What.** Item 77 gave `script --steps` for composing units inline, but editing a
journey file was still `s.replace(old, new)` against a multi-line block, typed
into a heredoc. Item 49's "repair the journey in place" rule had no other
mechanism.

**Why.** A replace whose `old` does not match rewrites the file byte-identical
and reports success. A failed edit is indistinguishable from an edit that did
not help, and the next re-run of the journey is read as a fact about the app.

**Done.** New `bin/journey.sh`:

```sh
journey.sh edit <file> --replace-once '<old>' '<new>' [--dry]
journey.sh edit <file> --replace-once --old-file <f> --new-file <f> [--dry]
journey.sh show <file>
```

`--replace-once` is the only mode. `old` absent → exit 3, nothing written, and
the closest line in the file is printed delimited and unstripped, with "They
differ only in whitespace" when that is the difference. `old` matching more than
once → exit 4, nothing written. A single match prints the unified diff and
writes. `--dry` prints the diff and writes nothing. A bare name resolves in
`$JOURNEY_DIR`, as `driver.sh script` does. Nine tests; a no-match test needs
text that is genuinely absent, since a substring (`dismis` in `dismiss`)
matches. Reads with items 49 and 77.

---

## 84. An `_ssh` inside a loop reading from stdin eats the loop's input — **DONE**

**What.** `_ssh` passes stdin to the remote command by design. A `while read`
loop fed by a pipe or a redirect loses every unread line the moment an ssh call
runs inside it. `_journey` already read on its own fd for this reason (item 36),
and `drivers.sh up` carried a comment about it, but new code still repeated the
defect.

**Why.** The loop runs once, silently, and exits 0. `drivers.sh ports adopt`
reported 1 live driver where 4 were up; `_rig_status` printed 1 booted device
of 7; `bin/device.sh list` would list only the first registered phone. Comments
in the file did not prevent it, which is item 51's argument for a check over
more guidance.

**Done.** `bin/lint-stdin.py` walks each `while read` loop fed by a pipe or
redirect and flags an `_ssh`, `scp` or `ssh` in its body. It does not flag three
correct shapes:

- `read -u <fd>` — an explicit descriptor, item 36's fix in `_journey`
- a one-line `while ... done < <(...)`, where the ssh feeds the loop rather than
  sitting in its body
- a call that closes its own stdin with `</dev/null`

It runs in `test/run-tests.sh` over the whole source, so a release cannot be
cut with a hit. `bin/device.sh list` is fixed with `mapfile` before the loop.
Six tests, one for each shape that must not be flagged.

---

## 85. SSH and network setup is seven manual steps across three files that must all agree — **DONE**

**What.** `reference/setup.md` describes the SSH and network setup, and it was
done by hand. It spans files that must agree: a new address for the Mac goes
in `~/.ssh/config` (a `Host` block), `/etc/hosts` (the `.local` name) and
`~/.claude/settings.json` `sandbox.network.allowedDomains`. Two out of three
produces a failure that looks like something else. The steps were:

1. Key creation. Every script passes `BatchMode=yes`, so a key with a
   passphrase fails at once with no explanation; the key must be made with
   `-N ''`. The documented `ssh-keygen` command had not been followed for the
   key actually in use.
2. Copying the key to the Mac. `ssh-copy-id -i <key>.pub <user>@<addr>`
   authenticates with the Mac's login password, so it must run in the
   foreground, uncaptured and without `BatchMode=yes`. Once per machine:
   `authorized_keys` is one file whatever address reaches it. Connection
   refused on 22 means Remote Login is off; a timeout means the wrong address
   or network.
3. `~/.ssh/config`. One `Host` block per network, identical but for
   `Hostname`, each with the socat `ProxyCommand` through the sandbox proxy
   (`%s` doubled, because ssh_config expands `%`). `_probe` in `bin/lib.sh`
   puts its own `ConnectTimeout` on the command line, which beats the file. A
   duplicate stanza is silently shadowed, because ssh takes the first value for
   each keyword.
4. `/etc/hosts`. One line per network mapping `<mac>.local` to that network's
   address. The resolver returns all of them and the client tries each in
   file order, so the most-used network goes first. Needs root.
5. `allowedDomains`. The name and every address. Without it the proxy refuses
   and the Mac reads as switched off while SSH works. Must be a union with
   existing entries.
6. Per project: `.maestro-drive.conf` (handled by `bin/init.sh`) and the
   `Bash(ssh …)` / `Bash(scp …)` permission allows, which nothing wrote or
   checked, so every `ssh` and `scp` waited for a permission prompt.
7. Optional, Mac side: `/usr/local/bin/network-change.sh` driven by
   `/Library/LaunchDaemons/networkChange.plist` (label
   `com.you.networkchange`, `WatchPaths` over `/var/run/resolv.conf`,
   `NetworkInterfaces.plist` and `com.apple.airport.preferences.plist`, plus
   `RunAtLoad`). It applies a per-SSID static IPv4 profile to the Wi-Fi service
   and is idempotent, because `WatchPaths` fires two or three times per real
   change. A router with DHCP reservations gives the same result.

**Why.** The instructions were correct and still done wrong, because they are
read once, at a moment they cannot be acted on (the argument of items 51 and
56). Items 18 and 48 are symptoms of the same gap.

**Done.** `skill/setup/wizard.sh`, installed with the skill so it can be
re-run without the repository. `install.sh` offers it when the phase A marker
`~/.local/share/maestro-drive/phase-a-done` is absent. There is no state file:
the `Host` blocks, `/etc/hosts` lines and `allowedDomains` entries are the
record.

- **Phase A, once per machine.** Asks the Mac's username and `.local` name
  (adding the `.local` suffix when absent, and challenging a name that differs
  from the configured one), and an existing key or a new `ed25519` one. Runs
  `ssh-copy-id` in the foreground and verifies with `BatchMode=yes`; the
  marker is written only after that verification returns 0. The key path is
  read back from `IdentityFile` in an existing block. A re-run prints the
  username, `.local` name and key with the file each came from, offers to
  change them, and asks which `Host` blocks a change reaches. `--edit` runs
  this alone.
- **Phase B, once per network, one network per run.** Asks the place name and
  address. Writes `allowedDomains` first, because the sandbox proxy carries
  only what that list names (an unlisted address gets `Bad Gateway`), so a
  probe of a new network cannot pass before it. Then probes, then writes the
  `Host` block, updating an existing alias in place and dropping a replaced
  address from `allowedDomains`. Every probe passes `PROXY_CMD` with `-o`,
  because a raw `$user@$address` has no `Host` block and so no
  `ProxyCommand`.
- **Phase C, optional, offered after a new phase B.** Discovers the Wi-Fi
  device, preferred SSIDs (`networksetup -listpreferredwirelessnetworks`),
  mask, gateway and DNS (`networksetup -getinfo`, `netstat -rn`) live on the
  Mac, keeping DNS order with the gateway first. The static address defaults
  to the current address with the last octet `250`, is prompted for rather than
  assumed, and is refused if it answers `ping`. `splice_profile` and
  `drop_profile` add or replace one SSID arm in the Mac's own script, anchored
  with `^` and `re.M` so a commented-out arm is not matched, and the result is
  checked with `bash -n`. The five `sudo` install commands are run over
  `ssh -tt` (the one call exempt from item 84's `-n` rule, capped by a test)
  or printed to be run by hand. `/usr/local/bin` is created with
  `[ -d ] || install -d` because it does not exist on a fresh Mac and BSD
  `install -d` rewrites an existing directory's mode and owner. Wi-Fi is then
  cycled by a detached
  `nohup /bin/sh -c "sleep 2; networksetup -setairportpower en0 off; sleep 5; networksetup -setairportpower en0 on"`
  (no `sudo` needed), and the poll waits for the connection to drop before
  waiting for it to recover, since a poll started at once succeeds on the
  connection about to be lost.
- **`/etc/hosts`, written last**, once the address is final. One question,
  after the diff. Both `sudo cp` calls are checked, and a failure names which
  files were written and which were not. The "network to try first" default
  is the alias that answers a probe.
- **Modes.** `--status` writes nothing and prints the account each alias
  connects as; `--hosts` re-runs the `/etc/hosts` step; `--dry-run` asks and
  reads everything and writes nothing; `--list` prints which of the three
  files knows each network; `--remove [<alias>]` reverses phase B (Host block,
  then its `allowedDomains` address, then `write_etc_hosts`) and with no alias
  offers the list. `--remove` refuses the last network, a `Host` line naming
  several aliases, an unknown alias (exit 2, listing what is configured) and
  an address another alias still uses. It leaves the key, the marker and the
  Mac's profile alone.
- **Robustness.** `mac_run` always succeeds and prints nothing when the Mac is
  unreachable, so `set -euo pipefail` no longer kills the script mid-phase;
  `phase_c` and `write_etc_hosts` failures are reported and the run carries
  on. Every `ssh` except `ssh-copy-id` and the `-tt` install passes `-n`,
  because ssh otherwise swallows the answers queued on stdin. Variables are
  initialised under `set -u` for a machine with no `Host` block. Diagnosis
  keeps all of stderr, not `tail -1`, so the proxy's `Bad Gateway` is not lost
  behind `kex_exchange_identification`. A same-subnet address with no ARP
  reply is named as access-point client isolation, not a fault on the Mac.
  OpenSSH 9.8's per-source penalties (`min:15`, `max:600`) are named, and the
  retry says to wait. Declining the `settings.json` write explains that the
  `.local` name for `/etc/hosts` is read from it.
- **Per-project allows, in `bin/config.sh`.** After the conf check, it reads
  `permissions.allow` from `~/.claude/settings.json` and the project's
  `.claude/settings.local.json`, and glob-matches them against `ssh <host>`
  and `scp <host>` for every alias in `MAC_HOST`. It prints what is uncovered
  once per Claude Code session (marked in `$LDIR`), blocks nothing, and
  suggests the longest common prefix of the aliases (`mac-a mac-b` gives
  `Bash(ssh mac-*:*)`). A shell script cannot write either settings file, so
  Claude writes the chosen one. Not a hook, which could not write the file
  either and would run on every Bash call. The suffix strip is manual, because
  `python3` 3.8 lacks `str.removesuffix`.
- **Vendored Mac files.** `skill/setup/network-change.sh` (one example SSID on
  `192.0.2.0/24`, a header explaining each value; the misspelt
  `ipconfig sertverbose 0` in `current_ssid()` fixed) and
  `skill/setup/networkChange.plist` verbatim. The real SSID table stays on the
  Mac.

Verified live against a real Mac for phases A, B and C: phase B's probe and
write on a new network, phase C's install and Wi-Fi cycle with the daemon
firing on reassociation, and a `--remove` and re-add round trip on the real
files. Covered by 144 package cases: decisions written against copies in
`$TMP`, the fresh-machine path, `sudo` stubbed to fail and succeed, the
re-run path, each diagnosis arm, and the add/remove round trip leaving
`ssh_config` and `/etc/hosts` byte-identical and `allowedDomains` identical in
value. The harnesses stub `ssh`, and the suite unsets `grpc_proxy`, so it does
not touch the network. Not exercised: phase C applying a new static address,
as opposed to confirming one already held.

---

## 86. Ten test cases fail between midnight and 02:00 — **DONE**

**What.** The wall section of `skill/test/run-tests.sh` failed ten cases when run
between 00:00 and 02:00, with no code change. One assertion was date-sensitive.
The other nine were collateral from the harness shape.

The `label-stale` case backdates a label's mtime by two hours and expects
`read_label` (`skill/remote/wall.py`) to report it stale. With
`HIDE_FROM_PREVIOUS_DAY` on, `read_label` returns `{}` for a label whose mtime
falls on a different calendar day. Between 00:00 and 02:00, two hours ago is
yesterday, so `["stale"]` raised `KeyError`.

The wall section is one `python3` heredoc printing a named result per line,
checked by name in a shell loop. One exception meant every later name printed
nothing and was reported as "no result": `label-empty-file`, `label-by`,
`label-no-by`, `day-today-fresh`, `day-today-not-stale`, `day-today-old-kept`,
`day-today-old-greyed`, `day-yesterday-hidden`, `day-crossed-midnight-hidden`.

**Why.** `test/run-tests.sh` is the release gate (item 17). A gate that fails on
the clock gets overridden, and that lets a real failure through. The harness
also reported nine unrelated cases as failures, so the output named the wrong
behaviour as broken.

**Done.** Both halves fixed.

- The staleness case sets `w.HIDE_FROM_PREVIOUS_DAY = False` around itself and
  restores it afterwards. Staleness and day-hiding are separate behaviours;
  day-hiding has its own cases.
- Each case runs through a `check(name, fn)` helper that catches its own
  exception and prints `<name> False <ExcType>: <msg>`. Twenty-eight cases
  converted. An injected `KeyError` in `label-stale` now fails that case alone
  and names the cause.
- 367 passed in the skill's suite; 52 passed in the package's.

Left as is: `day-today-old-kept` and `day-today-old-greyed` print `True` without
testing anything when the run starts within three hours of midnight. They need
a same-day mtime, so suppressing day-hiding would defeat them.

## 88. A simulator booted by a session that has ended stays booted for ever — **DONE**

**What.** Labels have a reclaim path (item 67) and boots did not.
`bin/drivers.sh` calls `_rig_claim` only on the branch that boots a device; a
device that is `already booted (leaving it alone)` is not recorded, and
`rig down` and the `SessionEnd` hook take down only what is claimed. That
scoping is deliberate (item 74): taking a peer's simulator down mid-run is
worse than leaving one behind.

**Why.** Measured: seven simulators booted on the Mac with an empty claim
ledger (`/tmp/maestro-mac/rig`), so `rig down` and the hook were no-ops on all
seven. Five had not written app data for two days, and three of those still had
a live XCUITest driver nothing had run against. The only way to stop them was
`xcrun simctl shutdown` by hand. Idle simulators are cheap on load (item 74:
seven booted with the wall up sits at load 6; booting one more took the Mac to
122 within 36 seconds), but tiles nobody has touched for days make the shared
wall unreadable.

**Done.** `drivers.sh rig reap` applies the label reclaim's three tests to the
boot: no session claims it, no driver is live on it, and nothing has written to
it since a previous calendar day. It lists and stops; `rig reap --shutdown` is a
separate command that shuts them down and clears their labels. The threshold is
the calendar day, as for wall names; `LABEL_STALE_AFTER`'s hour is far too short
for a boot. Freshness is read one level inside each app container
(`Documents/`, `Library/`), because a container directory's own mtime only
moves when its immediate contents change. Seven cases with the Mac calls
stubbed: each of the three tests keeps a device on its own, and one fixes the
calendar-day rule against an hour count with a last use at 23:00 the previous
day. Not built: showing an unclaimed, driverless, previous-day simulator as such
on the wall.

## 89. `wall.sh label` swallows every flag it does not know, including `--help` — **DONE**

**What.** `bin/wall.sh`'s label parser ended with
`*) name="${name:+$name }$1"`, so any argument that was not a udid or `--group`
became label text. `wall.sh label --help` set the label to `--help`; a mistyped
`--groupp <name>` set it to `--groupp <name>`. Both exited 0 and printed the
label as though it were what was asked for. `--group` with no value took
`${2:-}` and then `shift 2` on a single argument.

**Why.** With no udid the label goes to whatever `_dev` resolves to, which on a
shared Mac can be a peer's device. A `--help` call overwrote the only record of
what another session had been driving on that device. Item 67's subject is that
a label is evidence of who is driving what.

**Done.** `-h|--help` prints the usage and exits 0. `--group` with nothing after
it is refused. Any other `-*` is refused with the usage and the `--` escape. A
label that starts with a dash still works after `--`. Every refusal happens
before `_dev` is consulted, so none reaches a device. Six cases, including one
asserting `label --help` never connects. `bin/drivers.sh` and `bin/notes.sh`
were checked for the same shape; neither has a catch-all that turns an argument
into something written to a shared machine.

---

## 91. A live driver stopped protecting another Claude Code session's simulator label — **DONE**

**What.** The live-driver guard in the label reclaim (`_wall_label`, now
`_label_default` in `bin/drivers.sh`) is a `$( )` inside a double-quoted
`_ssh` string, so the local shell expands it and the `awk` runs locally. Its
field references were escaped as `\$1` and `\$2`, as though it ran on the Mac.
`awk` died with `awk: backslash not last character on line`, the substitution
came back empty, and the test was always false.

**Why.** A label is reclaimed only when it names a different session, that
device has no live driver, and the label is older than `LABEL_STALE_AFTER`.
With the driver guard dead, only the age check stood: a label older than
`LABEL_STALE_AFTER` on a device another live session was driving would have
been renamed, which is the failure item 67 added the guard to prevent. The
tests missed it because they reimplemented the reclaim in shell, and because a
recent label is kept by the age check whether or not this guard fires.

**Done.** The `awk` field references are unescaped so the local `awk` parses
them. A new test reads the shipped string from the file rather than
reimplementing it.

---

## 92. Three wrong-shell mistakes across the SSH boundary — **DONE**

**What.** Item 91 belonged to a family of defects where code runs in a
different shell from the one it was written for. A search found three shapes:

- a local `$( )` escaped as though it ran on the Mac — item 91 was the only
  instance;
- a POSIX helper run by the shell ssh hands over on the Mac, which is zsh;
- a pipe that discards the exit status of the command before it.

**Why.** `remote/gitstate.sh` used two constructs zsh does not share — zsh
neither word-splits an unquoted expansion nor globs an unquoted `case`
pattern — so it reported every lock file as uncommitted work.
`remote/appcheck.sh` had the same shape and worked by chance. On the remote
side, `sh module inspect … | tail -1` returned `tail`'s status, so an exit 2
arrived as success. `bin/flow.sh` ran `maestro test | grep | tail`, so every
flow reported success.

**Done.** `remote/gitstate.sh` and `remote/appcheck.sh` are executed with
`sh … --run`, so zsh is out of the path. The `tail -1` and `bin/flow.sh` pipes
keep the real exit status. `bin/flow.sh` no longer ends on
`if [ -n "$SHOT" ]`, whose false condition exited 0. The tests now read the
shipped files rather than modelling their intent.

---

## 94. Every verb goes over SSH, even when the device is on the same machine — **DONE**

**What.** The package assumed a Linux host driving a remote Mac.
`bin/config.sh` refused to load without `MAC_HOST` and `MAC_FQDN`, so a
simulator or emulator on the machine running the package could not be driven.
84 `_ssh "<script>"` calls across 21 files go through one function in
`bin/lib.sh`; 16 raw `ssh`/`scp` calls across 12 files do not.

**Why.** Without a local path the package cannot be used on a Mac with its own
simulator or a Linux machine with its own emulator. The six boundary pieces —
`relay.py`/`publish.sh`, `$grpc_proxy`, base64 file round trips, host picking,
`MACIP`/`MAC_FQDN`, and separate `$RDIR`/`$LDIR` — are not merely unneeded
locally; several break: a proxy refuses loopback, a self-copy truncates the
checkout, `ipconfig getifaddr en0` fails on Linux.

**Done.** A `TRANSPORT` setting and a local branch through the stack, with the
ssh path unchanged at every step and the 84 `_ssh` call sites untouched. The
runner modules needed no change: they already run on the device machine as
`sh <module> <verb>`.

- **Stage 1 — the switch (`config.sh`, `init.sh`).**
  - `TRANSPORT` in `.maestro-drive.conf`, default `ssh`, exported; an unknown
    value such as `sssh` is refused by name with exit 1. Explicit rather than
    inferred from an empty `MAC_HOST`, so a misspelt `MAC_HOST` still fails as a
    broken remote conf instead of hunting for a local device.
  - Required settings per transport: local needs `APP_ID` alone. Two separate
    unconfigured-project messages; the ssh one is byte-identical to before.
  - The `permissions.allow` check for `ssh <host>`/`scp <host>` is skipped
    locally (an empty alias list already printed nothing; the guard stops that
    depending on `MAC_HOST` having no default).
  - `bin/init.sh --local --detect` reports this machine's toolchains, devices,
    AVDs and checkout; `--local --app <id> --write` writes `TRANSPORT`,
    `APP_ID` and a detected `PLATFORM` (`adb` only → `android`, `xcrun` only →
    `ios`, both → refused asking for `--platform ios|android`, neither →
    refused naming the missing SDK), with the evidence written above the
    setting. `RUNNER` is detected locally by running the module's `claim` out
    of `$RUNNERS`. `--local --host` and a missing `--app` exit 2.
  - AVDs are split into those Maestro can drive (API 29, 30, 31, 33, 34, per
    the mirrored Maestro 2.8.0 docs) and unsupported, reading the level from
    each AVD's `config.ini` `image.sysdir.1`; an unreadable level shows `(?)`
    and counts as unsupported.
- **Stage 2 — `_ssh` runs the script here.**
  - Local branch: `sh -c`, no `_pick_host`, `_probe_host` or `SSH_OPTS`, no
    retry or re-pick (a local 124 is the command itself), still bounded by
    `$TMO`. `LOCAL_ENV` adds to `PATH` instead of replacing it as `REMOTE_ENV`
    does, which would drop an Android SDK on a non-standard path and make every
    android verb fail as `command not found`.
  - `$RDIR` split: it keeps the scratch; code is `RMODS` and `RHELP`
    (`$RDIR/runners` and `$RDIR` across ssh; the checkout's `runners/` and
    `remote/` locally).
  - `bin/install.sh` pushes nothing locally: `$RHELP`/`$RMODS` are the
    checkout, its `cat > dst < src` would truncate every helper and module, and
    its `chmod +x` would leave mode changes in `git status`. It still makes
    `$RDIR` and `$RDIR/flows`.
- **Stage 3 — the 16 raw calls.**
  - `_push` (eleven sites): adds the host across ssh, copies locally, and
    treats source equal to destination as a no-op, because `cp a a` exits 1
    with *are the same file* and every caller ends `|| exit 1`.
  - `_pull`: `scp` across ssh, `cp` locally. `$RDIR` and `$LDIR` stay distinct:
    `$RDIR` holds machine-wide state (`PORTS_MAP`, driver labels, the rig
    record) and `$LDIR` is per-run `$TMPDIR`. `shot.sh` folds the fetch into the
    screenshot `_ssh` across ssh and uses `_pull` locally; `flow.sh` and
    `docs-refresh.sh` use `_pull`; `img.sh`'s `mac` backend is refused locally,
    naming the missing image tool.
  - `bin/mcp.sh` `exec`s `maestro mcp` locally. It cannot use `_ssh`, whose
    `timeout $TMO` would kill a stdio server three minutes in.
  - `bench.sh` reports no round trip locally; `publish.sh` uses `127.0.0.1`
    without `ssh -G`.
  - `_where` prints the narrowed alias across ssh and `this machine` locally,
    in eleven messages that printed `no booted device on  (platform: android)`.
- **Stage 4 — the boundary pieces leave the local path.**
  - Relay: `_urlhost` and `_driver_base` give `127.0.0.1` with the service's
    own port (22087 for the driver, not the relay's 9101); a host-only
    substitution would have built a URL for a port nothing listens on.
    `driver.sh` drops the `lsof` check; `driver.sh stop`, `viewer.sh stop` and
    `publish.sh stop` report that there is no relay to stop; the viewer's
    blank-picture note prints only across ssh.
  - `$grpc_proxy` is emptied and exported in local transport (`curl -x ""`), so
    `publish.sh`, `net.sh` and `runners/flutter/framework.sh` all go direct. It
    now defaults to empty in both transports, fixing a `set -u` abort when unset
    outside the sandbox.
  - Wall: `wall.sh:_url` uses `_urlhost`; `wall.py` binds `127.0.0.1` locally
    and `0.0.0.0` across ssh or when `WALL_URL` is set. `_check_simulatorkit`
    is gated on `PLATFORM=ios`; it had blocked every Android wall.
  - `_macip` is refused locally with a message that there is no Mac and URLs use
    `127.0.0.1`; `bin/macip.sh` exits 1.
- **Stage 5 — proof and docs.**
  - The suite runs both transports with no Mac: conf shapes, `init.sh --local`,
    `_ssh`, `_push`/`_pull` including self-copy, `install.sh` checked by md5 of
    `remote/` and `runners/`, and `mcp.sh` with a poisoned `ssh` on `PATH`.
  - `runners/android` was exercised verb by verb against `Pixel_6_Pro_API_34`
    (API 34, Maestro 2.10.0) through item 96's bridge. Fixes: both platform
    modules had `container)` twice, so `data-container` answered *unknown verb*,
    and carried a stray `data-installed-info`; `runners/ios-device` gained
    `uninstall` (from `devicectl`, unmeasured), which `driver.sh clearstate`
    calls; android `install` sends adb's output to stderr; `locked` is
    implemented from `mIsShowing` under `KeyguardStateMonitor`, not `mAwake`,
    which tracks the screen (1 asleep, 1 awake, 2 for an unattached serial).
    `container`, `orientations` (needs `aapt2 dump xmltree` and the APK) and
    `last-used` refuse with the reason; the driver trio is item 87's 4.4.
  - Docs: `setup.md` has a table of which of the ten setup steps apply locally;
    `SKILL.md` states once that "on the Mac" means the machine with the device
    and `TRANSPORT` decides which; the frontmatter description covers a
    simulator or emulator, remote or local. All three state that the live run
    went through the bridge and that no local iOS simulator has been driven.
  - Name: `maestro-drive`, matching the skill's main trigger phrase. The conf
    file becomes `.maestro-drive.conf` with no fallback read of the old name;
    `flutter-hot-reload-mac` reads the same file and moves with it. Carried out
    in item 98. The MCP entry `maestro-mac` is left to item 97: renaming it
    changes the tool names to `mcp__maestro-drive__*`, and `uninstall.sh` knows
    only the current name, so `manifest.sh` needs a legacy-names sweep first.

Verified: 555 passed in the skill's suite and 150 in the package's, including
guards that no platform module carries a duplicate case label and that
`runners/ios`, `runners/ios-device` and `runners/android` each answer every
contract verb (exit 2 counts, *unknown verb* does not). Live results are in
item 96.

## 95. `JAVA_HOME` and Maestro's directory were one installer's paths, hardcoded — **DONE**

**What.** `lib.sh` set `JAVA_HOME=$HOME/.sdkman/candidates/java/current` in
`REMOTE_ENV`, and `LOCAL_ENV` copied it as a fallback. `REMOTE_ENV` also put
only `$HOME/.maestro/bin` on `PATH`, which is where Maestro's installer puts it
and nowhere else.

**Why.** A machine using jenv, mise, asdf, jabba, a Homebrew JDK or an apt JDK
got a `JAVA_HOME` naming a directory that does not exist. Maestro's CLI is a
Gradle start script, which uses `$JAVA_HOME/bin/java` whenever `JAVA_HOME` is
set, so a set-and-wrong value aborts it where an unset one would let it find a
JDK. A Maestro installed elsewhere and exported from `~/.bashrc` is invisible to
the non-interactive shell running the package, so no flow can run.

**Done.**

- **`remote/javahome.sh` asks the machine, in four rungs:**
  1. `$SHELL -ic 'printf %s "$JAVA_HOME"'`, stdin closed: whatever any version
     manager's shell init set.
  2. `/usr/libexec/java_home`: macOS's registry, for an Apple or `.pkg` JDK.
  3. The login shell's `java`, resolved through its symlinks, rejecting
     `/usr/bin/java` (a stub on macOS).
  4. `java -XshowSettings:properties -version`, reading `java.home`. This
     covers shim managers (jenv without its `export` plugin, mise or asdf via
     shims), where rung 3 resolves to the shim's directory. Last because it
     starts a JVM, about 0.2s.

  On a Mac with SDKMAN only rung 1 answers: rung 2 prints `Unable to locate a
  Java Runtime` and rung 3 returns `/usr`.
- **Detected once, at setup, recorded as `RJAVA`.** `bin/init.sh --detect`
  prints it and `--write` records it, in both transports. Per-command discovery
  was rejected: an interactive shell with no tty hangs (one run in three took
  the full 60s), which `$TMO` would turn into a three-minute stall inside
  `_ssh`.
- **A recorded `RJAVA` is checked on the far side before export.** If the
  directory is gone it names the path and falls back.
- **No `RJAVA`:** `lib.sh` tries rungs 2 and 3 per command, never an
  interactive shell, and when neither answers prints the `init.sh --detect ...
  --write` command to run. An existing conf loses `JAVA_HOME` until that is run.
- **Maestro's directory.** `remote/whereis.sh` asks the login shell where an
  executable lives; `bin/init.sh` records it as `RMAESTRO` only when it differs
  from `$HOME/.maestro/bin`, and the env prefix appends it to `PATH` rather
  than replacing the default, so older confs keep working.

Verified: `java -version` over `_ssh` against a Mac returns Temurin 21 with
`JAVA_HOME` from `RJAVA`; `init.sh --host <alias> --detect` prints the path and
version. 503 passed in the skill's suite, 145 in the package's, eleven new: a
JDK known only to a fake shell init, one reachable only through a shim, a stale
`RJAVA` falling back and naming the missing path, the fallback never opening an
interactive shell, and no JDK at all (skipped rather than failed when the
machine has no JDK on any rung). The suite keeps `REAL_HOME` before redirecting
`HOME`, so rung 1 can read the real shell init. Rung 2 against an Apple or
Temurin `.pkg`, and Homebrew's keg-only `openjdk` via rung 3, are reasoned but
not run.

---

## 96. A device on a sandboxed Linux host is unreachable from the Bash tool — **DONE**

**What.** Local transport (item 94) runs `_ssh` scripts through `sh -c` on the
same machine. Inside Claude Code's Linux sandbox that machine is the sandbox:
`/dev/kvm` absent, its own PID namespace (4 processes), its own network
namespace (`lo` only), and writes limited to the working directory and
`$TMPDIR`. An x86 emulator cannot start there. The SSH transport works only
because the Mac is outside the sandbox doing the work.

**Why.** A local conf on a sandboxed Linux host cannot boot or reach an
emulator at all. An MCP server spawned by Claude Code runs outside the sandbox
(`/dev/kvm` present and openable, the AVD directory writable, the host's
processes and interfaces), and the scratch directory under `/tmp` is a real
host directory both sides see. A FIFO made in the sandbox and written by a host
process delivers its bytes. That is the channel. On macOS none of this
applies: seatbelt has no PID or network namespace, so local transport reaches a
simulator directly.

**Done.** A third transport, `TRANSPORT=bridge`: a generic channel carrying the
same script `_ssh` already carries, rather than per-script or per-verb MCP
tools, which would add a second way to drive kept in step per platform and
transport. It carries arbitrary shell to the host outside the sandbox, with no
review of the traffic. The controls: it is started explicitly, every script it
runs is logged, and it stops at SessionEnd.

| | ssh | local | bridge |
| --- | --- | --- | --- |
| a shell script reaches the device host | `ssh` | `sh -c` | the channel |
| a file reaches it | `scp` | `cp` | `cp` |
| an HTTP client here reaches a port there | relay + proxy + `$MAC_FQDN` | `127.0.0.1` | relay + proxy + `BRIDGE_HOST` |

- **`remote/bridge.sh`, the host-side helper.** One directory per run under the
  shared scratch, with a random component in its name; a directory owned by
  another uid is refused. A control FIFO carries a request id; each request has
  its own `<id>.cmd`, `<id>.in`, `<id>.out`, `<id>.err`, `<id>.rc`, so
  concurrent calls cannot collide. `out` and `err` are FIFOs the client makes,
  so output streams as produced (the first line of `echo first; sleep 2; echo
  second` arrives in under a second). Every script is appended to a log beside
  the directory. Running it detached from the Bash tool is refused by the
  harness as *Containment Escape*; started and stopped inside one call it is
  permitted, which is how the suite runs it.
- **`_ssh` bridge branch.** `_payload` assembles the environment prefix,
  `cd $REPO` and the caller's script once for all three transports; local and
  bridge produce byte-identical text. ssh differs deliberately: `REMOTE_ENV`
  replaces `PATH`, `LOCAL_ENV` adds to it. Stdin is a FIFO fed by a background
  writer, not drained to a file up front (that stalled every call whose caller
  left stdin open); the writer names the call's stdin through fd 9, because a
  background command in a non-interactive shell otherwise gets `/dev/null`.
- **Failure rules.** No helper serving: say so, run nothing, return 1, no retry
  (half of what goes through `_ssh` taps a screen). A command that outruns
  `$TMO` is ended by the far side's `timeout` and 124 comes back once; the log
  shows one invocation. No `.rc` file after the channels close is reported, not
  read as 0.
- **Two predicates replace about thirty transport tests in `bin/`.**
  `_fs_shared` (ssh no, local yes, bridge yes) governs `_push`, `_pull`,
  `$RHELP`, `$RMODS`, `mcp.sh` and `install.sh`, so a push is a copy onto
  itself. `_ports_here` (ssh no, local yes, bridge no) governs `_urlhost`,
  `_driver_base` and `$grpc_proxy`, because under the bridge the driver binds
  the host's loopback, which the sandbox cannot reach, so it is read through
  `relay.py` as the Mac's is. `_macip` returns the conf's `BRIDGE_HOST`. The
  four stub `lib.sh` files in `test/run-tests.sh` carry the predicates.
- **`bin/bridge-mcp.py`.** One tool, `bridge`, with one argument, an enum of
  `start|stop|status`; it can run nothing but `remote/bridge.sh`. Booting a
  device is `platform.sh boot` sent over the bridge like any other script.
  `start` prints the three conf lines to paste (`TRANSPORT`, `BRIDGE_DIR`,
  `BRIDGE_HOST`, the last from `hostname -I`) and the log path; an empty
  `hostname -I` is reported as the server having been spawned inside the
  sandbox. It also answers `--start`, `--stop` and `--status` on the command
  line for hooks.
- **Teardown.** `rig-down-on-end.sh`, the SessionEnd hook, takes the rig down
  first and then stops the helper, in one detached subshell: under the bridge
  `rig down` travels through the helper. The log is left behind.
- **Installer.** `install.sh` asks `[Y/n]` before registering the
  `maestro-bridge` MCP server. `--with-bridge` and `--no-bridge` answer in
  advance; `--yes` or no terminal registers nothing and prints the flag. An
  existing registration is kept and never re-asked, so `update.sh` and
  `--no-bridge` never remove it. `uninstall.sh` removes both MCP entries.
- **`mcp.sh` execs the Maestro MCP server directly under the bridge**: it is
  spawned by Claude Code and is already outside the sandbox.
- **Faults found by the live run.** `platform.sh boot` used `nohup`, which
  leaves the emulator in the caller's process group; every bridge request runs
  under `timeout`, which signals its group, so the emulator shut down after the
  call. It now uses `setsid`. `bin/flow.sh` resolved the device before reading
  its flow, so `_dev`'s round trip consumed the heredoc and Maestro reported
  *Commands Section Required*; the flow is read first now (latent on ssh too).
  Maestro missing from the far side's `PATH` is item 95.

Verified: 544 passed in the skill's suite, 34 bridge cases among them with the
helper started in-process (no Mac, no device), and 150 in the package's. Live
against `Pixel_6_Pro_API_34` on a Linux host through the bridge: `platform.sh
boot` gives `emulator-5554`; `devices --booted`; `install.sh` copies nothing
and makes `/tmp/maestro-mac`; `shot.sh` pulls back PNGs; `prefs.sh` reads the
app's shared preferences; `net.sh` correctly finds no VM service for an app not
under `flutter run`; `flow.sh` completes a `launchApp` and returns the
hierarchy and a screenshot. The far side had `/dev/kvm`, 8 CPUs and Java 17
from `$RJAVA`. `drivers.sh rig up` not run: `driver-up` is item 87's 4.4.

**To do.** `install.sh` decides whether to ask with `[ -t 0 ]` and reads with a
plain `read`, while `update.sh` and `uninstall.sh` read from `/dev/tty`. Under
`curl … | bash` stdin is a pipe, so `install.sh` skips the bridge question and
its wizard prompt. Both prompts should read from `/dev/tty` when there is one.

---

## 98. `maestro-remote-mac` is the wrong name — **DONE**

**What.** The package was renamed to `maestro-drive`, as decided in item 94's
5.5: the repository slug, the installed skill directory, the
`~/.local/share/` lib directory, the message prefixes, and the per-project
conf, which becomes `.maestro-drive.conf` with the override
`$MAESTRO_DRIVE_CONF`. The MCP entry `maestro-mac` is item 97's.

**Why.** A rename is not a search and replace. An upgrade that writes the new
directories and leaves the old ones leaves a second copy of the skill with its
own hooks registered in `settings.json` — two gates on every Bash call, and a
`SessionEnd` hook pointing at a directory nothing updates. `GITHUB_SLUG` is
pinned in installed copies of `update.sh` and `lib/update-check.sh`, and every
copy installed before the rename downloads `maestro-remote-mac.tar.gz`; a
missing asset is a 404, so those installs would stop updating. `SKILL.md`'s
`name:` and its directory must change together or the skill stops loading.
There is deliberately no compatibility read of `.maestro-mac.conf`, so an
unrenamed conf leaves a project unconfigured, and a renamed conf matches none
of an old `.gitignore`'s patterns — and the conf carries `APP_PIN`.

**Done.** The conf, override, installer, uninstaller, update path, manifest,
release workflow, skill frontmatter and directory, hooks, wizard, both suites
and docs use `maestro-drive`.

- `manifest.sh` carries `LEGACY_OWNS`, `LEGACY_SKILL_DIRS` and
  `LEGACY_LIB_DIRS`; `install.sh` migrates from and `uninstall.sh` sweeps every
  name the package has had. The jq predicate binds `. as $n` before the pipe;
  `any($names[]; $c | contains(.))` rebinds `.`, is always true, and stripped
  other packages' hooks — the suite covers it.
- `.github/workflows/release.yml` also uploads a byte-for-byte copy of the
  tarball as `maestro-remote-mac.tar.gz` for pre-rename installs. `update.sh`
  extracts with `--strip-components=1`, so the prefix inside the tarball does
  not matter. The second asset can be removed once no pre-rename install
  remains.
- The GitHub repository is renamed, so `GITHUB_SLUG` names a slug that exists
  rather than one kept alive by a redirect.
- `.claude/skills/release/SKILL.md` uses `maestro-drive` in its description,
  title and `git tag -m` template.
- `flutter-hot-reload-mac` reads `.maestro-drive.conf`: its `bin/lib.sh`
  searches upward from `$PWD` then `~/.maestro-drive.conf`, and its `SKILL.md`
  frontmatter names it.
- Existing `.maestro-mac.conf` files were renamed by hand, with each
  `.gitignore` gaining `.maestro-drive.conf` and `.maestro-drive.conf.*` before
  the rename, so the credential was never untracked and unignored.

First released in v2.1.0.

## 99. Two phones at once, and a phone with no cable — **DONE**

**What.** Physical-device support had only been run with one phone on one
cable. Two things were untried. Several phones at once had one defect:
`bin/device.sh` used a fixed port, `port=${3:-$DEVICE_PORT_BASE}` (22187), with
no free-port search. A phone over wifi was unknown: `iproxy.py` speaks to
`/var/run/usbmuxd`, which may not list a network-paired phone.

**Why.** Bringing a second phone up without naming a port found `/status`
already answering on 22187, printed `already up on 22187`, started nothing,
and `_register` wrote the second UDID onto the first phone's port.
`DEV=<second-udid> bin/driver.sh tapon …` then tapped the first phone and
reported success. Over wifi, with no cable, nothing could reach the driver.

**Done.**

- **Two phones over USB.** `_device_port` in `bin/device.sh` walks up from
  22187 past every port another phone holds, in `DEVICE_MAP` and in the live
  forwarders from `platform.sh driver-scan`. A phone keeps its port across
  restarts, and a requested port owned by another phone is refused. Seven
  offline tests. `deviceup.sh` writes one log per phone,
  `~/devdrv-<udid>.log`, because a shared `~/devdrv.log` was truncated by the
  second phone's bring-up while the first phone's `xcodebuild` was writing to
  it. Verified on two phones: each came up on its own port (22187, 22188) and
  drove only its own phone; 30 rounds of parallel tree reads all succeeded at
  0.9–1.5 s; parallel taps landed on both.
- **One phone over wifi.** With the cable out, usbmuxd lists nothing, but
  CoreDevice reaches the phone over `transportType: localNetwork` through a
  point-to-point tunnel (phone at `<prefix>::1`, Mac at `::2` on a `utun`).
  The prebuilt driver listens only on the phone's `127.0.0.1`
  (`XCTestHTTPServer.swift`), and `devicectl` has no port forward.
  `runners/ios-device/driver/bind-address.patch` takes the listen address from
  `TEST_RUNNER_BIND`, falling back to `127.0.0.1`; `driver/build.sh` builds it
  from the `cli-2.8.0` tag (Xcode 27 needs deployment target 15.0) and
  `driver/sign.sh` signs it with the same wildcard profile. Signing must run
  in Terminal on the Mac: over ssh `codesign` fails with
  `errSecInternalComponent`. The driver listens on the tunnel address only, so
  nothing else on the Wi-Fi can drive the phone. `deviceup.sh` asks
  `devicectl` for the transport; over wifi it uses the newest signed build,
  reads the tunnel address after the tunnel wake (read before it, the driver
  fails with `Bind(49): Can't assign requested address`), starts
  `iproxy.py --tunnel <address>` so everything downstream still uses
  127.0.0.1:port, and runs only `testHttpServer`. `device.sh up <udid>` is the
  same command for either transport.

Verified on a physical iPhone over wifi: `/status` 200 in 7 s,
`/viewHierarchy` (91 KB) in 1.0 s, `/touch` in 0.46 s. XCTest sessions over
wifi died within 30–100 s (`The connection was invalidated`, CoreDevice
Mercury error 1001) until `remoted` was restarted on the Mac (item 46); after
that, three consecutive wifi sessions were each alive at 600 s with an
unchanged tunnel address. Defects found along the way are items 101–104.

---

## 101. A forwarder that outlives a reconnect sends to a dead connection — **DONE**

**What.** `iproxy.py` looked up the phone's usbmux device id once, at start. A
phone that reconnects (re-cabled, or reconnected by the OS) gets a new id, and
the forwarder kept sending to the old one. `deviceup.sh` keeps a running
forwarder for that phone and port (`pgrep -f "iproxy.py $UDID $PORT"`), so
item 46's automatic restart replaced the driver and never the forwarder.

**Why.** The on-device driver logged `starting server 127.0.0.1:22187` while
every connection from the Mac got `Connection reset by peer`. Only
`device.sh down` then `up` recovered it.

**Done.** `iproxy.py` keeps the id it found at start and, when a `Connect` to
it fails, lists the devices again; if the phone has a new id it logs
`device id <old> -> <new> (reconnected)` and retries once. A healthy
connection costs nothing extra. Over wifi the forwarder is replaced on every
bring-up anyway (item 99). `USBMUXD_SOCKET` can point the forwarder at another
usbmuxd, as a path or as `host:port`; the tests use a TCP fake that lists the
phone as id 5 and then as 8. Two tests, both failing against the old logic.
Verified on a physical iPhone over USB: with the cable pulled for about five
seconds and replaced, `/status` returned 200 at the next read and the
forwarder logged the new id, with no restart.

---

## 102. The 1/3-scale correction is applied to anything that looks like a marker — **DONE**

**What.** `resolve.py` treated any node whose frame is the screen size divided
by some factor as a coordinate-space marker and rescaled its siblings, and the
factor could be below 1. A native Calendar screen has a 1242×2688 node at
−414,−896 — the phone's size in pixels. `resolve.py` read it as a marker
("marker 1242x2688 at -414,-896 -> scale 0.3333 offset +138,+298.67") and moved
a Continue button from y=781 to y=559.

**Why.** `tapon` returned rc=0 for a tap that hit nothing. The correction
exists for one Flutter bug on iOS, where frames come back at 1/3 scale (item
100); applied to a native app it is a guess.

**Done.** `refute_marker` in `bin/resolve.py` runs before any transform, and a
candidate that fails is not applied; `--explain` prints
`refused marker <size> at <origin>: <why>`.

- A candidate larger than the screen in points (k < 1) is refused. Every
  genuine marker is the screen divided by 3, or the screen itself with an
  offset.
- Under a scaling marker (k > 1), every sibling must lie inside the marker's
  frame; one outside is already in screen points.
- The existing off-screen and under-the-keyboard refusals still apply. A check
  that the result lands inside a visible node was not built.

Pixel sizes are not passed to `resolve.py`; comparing against the screen in
points is enough. Fixtures `test/fixtures/marker-calendar-pixel-node.json`,
`marker-flutter-third-scale.json` and `marker-home-paged-scroll.json`, rebuilt
from recorded frames (noted in each `_note`). Six tests: Calendar's Continue
resolves to (207, 781), and the Flutter 1/3 space, the overlay offset and the
home screen's paged scroll view still resolve through their markers.

---

## 103. An install failure is reported as the XCTest session dying — **DONE**

**What.** When Xcode failed to install the driver on a phone (`Installing
built products … Finished with error: Connection with the remote side was
unexpectedly closed`, `IXRemoteErrorDomain` code 6, `CoreDeviceError` 3002, or
`CoreDeviceError` 4000 "The device disconnected immediately after
connecting"), `deviceup.sh` printed item 46's message about the on-device
XCTest session dying and advised a retry.

**Why.** Retrying does nothing for an install failure; restarting the phone
clears it. The message sent the reader to the wrong layer. 3002 can also come
from a second process using the phone's tunnel (item 46's `lockState`
keep-alive).

**Done.** `_why` in `runners/ios-device/deviceup.sh` reads the driver's log on
both failure paths — a failed start and no answer within 120 s — and prints
one of four explanations, in this order:

- an install failure (`Installing built products … Finished with error`, or
  `Failed to install the app`), naming the `CoreDeviceError` and IXRemote
  codes it finds and that restarting the phone cleared it;
- a tunnel address gone before the driver listened (`Bind(49)`), which a retry
  fixes because the address is read again (item 99);
- the face-up crash on the prebuilt driver (item 50);
- otherwise item 46's session death, with measured lifetimes (60–104 s on a
  cable, 30–100 s over wifi).

Five tests feed it the log lines each failure writes. Not tried live.

---

## 104. `driver.sh app` always answers springboard on a phone — **DONE**

**What.** `driver.sh app` returned `com.apple.springboard` with Settings or
Calendar in front. Maestro's `runningApp` route takes a list of bundle ids and
returns whichever of them is in front, or `com.apple.springboard` when none
is; `driver.sh` passed only the configured `APP_ID`. This happens on any
device, not only phones. `reference/driver-api.md` described the route as
returning the foreground bundle id.

**Why.** The verb could not confirm which app was in front, and could not tell
two phones apart.

**Done.** `driver.sh app` prints two lines: `in front: <name>`, from the
screen tree's application node, and whether the configured app is in front,
from `runningApp`. The name is the display name (Settings), because the tree
carries no bundle id. `reference/driver-api.md` is corrected. Two offline
tests with a stubbed tree and route answer; not run on a phone.

---

## 105. `settle` waits its full timeout on a screen that never reports static — **DONE**

**What.** On a physical iPhone, the driver's `/isScreenStatic` answers `false`
on still screens: 19 of 20 reads on a still Settings screen, 17 of 20 on the
home screen. Every action verb that settles afterwards waited the full 20 s
and printed `settle: screen still moving after 20s`, while `/status` was 200.

**Why.** Three `driver.sh tap` calls took about 60 s. The message was also
what a crashed driver printed first, so a moving screen and a dead driver
(item 50) were indistinguishable.

**Done.** `_settle` in `bin/driver.sh`:

- stops after three empty answers from `/isScreenStatic` in a row and prints
  "the driver stopped answering after the last action — not a moving screen",
  in about 1 s;
- on a real timeout, asks `/status` and prints either "the driver is up, so
  the screen itself keeps changing" with `SETTLE=0` as the way past it, or
  "the driver is not answering now";
- after 2 s of "moving", also reads the screen tree, and two identical parsed
  trees in a row count as settled — unless the tree holds an activity or
  progress indicator (element types 36 and 35), because a spinner can turn
  without changing the tree. Parsed trees are compared, because the raw JSON
  differs between reads of an unchanged screen.

On the same measurements the parsed tree matched the previous read 18 of 19
times on Settings and 19 of 19 on the home screen. Verified on a physical
iPhone: `settle` on Settings returned 0 in 7–9 s, three of three. Six offline
tests. Not covered: a Flutter spinner that does not expose itself as an
activity or progress indicator is taken as settled.

---

## 106. The test suites fail in a shell that has sourced a project conf, and two tests are flaky — **DONE**

**What.** Two causes of failures that disappeared on a rerun.

- Sourcing `bin/lib.sh` loads a project's conf (`DEV`, `APP_ID`, `MAC_HOST`,
  `LDIR`, `RDIR`, `SCREEN_W` and the rest) into the shell. The conf sets values
  as `: "${APP_ID:=…}"`, so a value already in the environment wins, and tests
  that rely on their own defaults got the project's. Nine skill-suite tests
  failed this way (the `notes.sh` cases, the local-conf cases, the upward conf
  search and the detached-cwd fallback), and one packaging test that runs the
  skill suite from the installed path.
- Assertions written as `printf '%s' "$d" | grep -q …` under `pipefail`. Bash's
  `printf` writes one line per `write(2)`. `grep -q` exits at its first match,
  so if it runs between two of the writer's writes, the next write dies of
  SIGPIPE and `pipefail` fails the pipeline on text that matched. This hit
  `same subnet with no ARP reply is named as the access point, not the Mac`
  and `watch: an emptied list is a change, not silence`, each about one run in
  five on a loaded machine and never on an idle one.

**Why.** A suite that is red only in some shells, or only some of the time,
reads as a regression in the change under test.

**Done.** Both `run-tests.sh` files re-run themselves once under `env -i`,
keeping only `PATH`, `HOME` (redirected straight after, the real one kept for
the login-shell cases), `TMPDIR`, `TERM` and the locale. 122 assertions now use
a here-string (`grep -q … <<< "$d"`), and the 26 that pipe a command use
`drain_grep`, which greps and then reads the rest of its input so the writer is
never cut off. A test makes the race certain — a writer that pauses between a
matching first line and a second — and checks that plain `grep -q` fails it
and `drain_grep` does not. Verified with ten consecutive runs of both suites
(skill 598 passed, packaging 158 passed, 0 failed each time), and with a
project conf sourced.

---

## 108. Android `boot` gave up on a second emulator that was still coming up — **DONE**

**What.** `runners/android/platform.sh boot` had two wait loops of 180 polls
each, and both were wrong.

- The first counted a new serial only once it read `device`. Booting
  `Small_Phone` straight after `Pixel_6_Pro_API_34` (8 cores, 31 GB) left
  `emulator-5556` at `offline` past 180 s, its log ending at
  `Loading snapshot 'default_boot'...`. `boot` exited 1 with "no new device
  appeared within 180s", and the emulator booted shortly afterwards.
- The second polled `sys.boot_completed`, and when it ran out it printed the
  serial and exited 0 whether or not boot had finished.

**Why.** A slow boot was reported as a failure with no serial while the
emulator kept running. An unfinished boot was reported as a success.

**Done.**
- One deadline now covers the whole boot: `BOOT_TMO`, default 420 s.
- A new serial counts in any state, and the baseline is every serial in any
  state.
- `adb wait-for-device` is gone. It had no timeout of its own, and the
  `sys.boot_completed` poll covers it.
- Running out exits 1. The message names the serial if one appeared, and
  otherwise the emulator's process ID and `kill <pid>`.
- `drivers.sh rig up` passes `BOOT_TMO` through and gives its transport 30 s
  more than it.

Measured on this machine:
- Three emulators booted back to back took 79 s, 167 s and 226 s, all exit 0,
  with load 18 at the end. The third would have failed under the old 180 s.
- `BOOT_TMO=20` on a fourth failed after 21 s with nothing on stdout. That
  emulator went on to take `emulator-5560`, which is why the message now gives
  its process ID.

Two offline tests: a serial that is `offline` before it boots is waited out,
and a boot that never completes fails naming the serial.

---

## 111. The ambiguity refusal says "pass --index", and `tapon` refuses `--index` — **DONE**

**What.** `resolve: /^Continue$/ matches 2 nodes; narrow the pattern or pass
--index`. `tapon "^Continue$" --index 0` and `--index 1` both die in
`resolve.py`'s argparse with `argument --index: expected one argument`; the
positional `tapon "^Continue$" 0` works. Measured 21 Oct 2026. Item 29 fixed
`--anyway` in the same position but not `--index`.

**Done.** `_resolve` takes `--index N` and `--index=N` as well as the positional
form, for `tapon` and `point`. Passing `--index` with no number says so. Run live
on 5 Nov 2026: `tapon "^General$" --index 0` in Settings opened General. `type`
still has no way to pick an index, which is item 134.

## 112. Nothing stops a second session launching onto a device another session has labelled — **DONE, 4 Dec 2026**

**Part of the enforcement work (index, step 5).**

**What.** 21 Oct 2026, one iPhone 16 Pro (C61983AE): this session had labelled
it and was driving a branch build; a peer session, on another ticket, ran `flutter run`
onto the same UDID at 16:37 and again at 16:44, and SpringBoard logged
"Termination requested by simulator host" each time. The driver went with it
(`nothing listening on 22087`), the app came back as the other branch's build,
and the first symptom on this side was the tree turning into the home screen
mid-journey. `drivers.sh rig status` did show `BY cyan · d978fd3` against the
device; nothing read it before the launch.

**Why.** Two reviews of two branches on one simulator each look like the app
misbehaving. Finding the cause took the SpringBoard log, the Mac's process
list and `/tmp/p26-*.log`.

**To do.** A check the launch paths can call — `build.sh`, `drivers.sh up`,
and the hot-reload skill's `start.sh` — that refuses when the device carries
today's label from a different live session, naming that session. Cheap: the
label file is already on the Mac. A `PreToolUse` hook on `flutter run -d
<udid>` over `mac.sh`/`ssh` would catch the hand-launched case too.

**2.0 addition, 11 Nov 2026 (item 93).** Ship the check as a function a
launch path can call, not only as a step inside `build.sh` and `drivers.sh up`.
`flutter-hot-reload-mac` 2.0's `start.sh` calls it before launching; it
refuses when the device carries today's label from a different live session,
naming that session. `start.sh` also refuses when another run uses the same
`REPO` (the shared-checkout case in item 24); that half lives in the
hot-reload skill.

**Done, 11 Nov 2026.** `_label_guard <udid>` in `skill/bin/lib.sh`: refuses
when `$RDIR/labels/<udid>` carries another session's `by=` and was written today
by the Mac's clock, naming the session; `LABEL_GUARD=off` overrides it.
`bin/build.sh` calls it before building (a named `DEV` refuses, `--all` skips
the device), and `drivers.sh up <udid>` before anything else. Still open: the
`start.sh` call (the hot-reload skill's), the `PreToolUse` hook for a
hand-launched `flutter run`, and phones, which carry no label (item 174).

**2 Dec 2026.** `wall.sh label` and `wall.sh unlabel` call `_label_guard` on their target, so a session can
no longer relabel or clear a device another session named today; three tests, which failed before. The
refusal no longer tells the reader about `LABEL_GUARD=off`, and says to tell the user instead. Still open:
`LABEL_GUARD=off` is an environment variable the session itself can set, so it moves to item 185's user-only
switch; the `PreToolUse` hook for a hand-launched `flutter run` is covered by item 183's dispatcher; the
`start.sh` call is the hot-reload skill's.

**3 Dec 2026: the "live session" half.** The guard refused any label from today, so a label left by a session
that had ended stopped every other session until the user cleared it: `cyan · 776bb15`'s label from 16:57 held
hz's iPhone 11 against the item 193 sweep at 23:00, and `LABEL_GUARD=off` was refused by the auto-mode
classifier in two sessions. A label from today now holds the device only while its session is live: a session
on this machine whose id starts with the label's is running (a file in `~/.claude/sessions`, `MD_SESSIONS_DIR`),
the device has a live driver, or the label is younger than `LABEL_STALE_AFTER` (1 h, the wall's threshold, which
covers a session on another machine). A label that is none of those is taken, and the guard says so. The Mac-side
age read tries GNU `stat -c` before BSD `stat -f`, since GNU's `-f` succeeds with the file system's status. Five
tests, which failed before. `_label_default`'s age read has the BSD-first order still; it matters only under
`TRANSPORT=local` on Linux.

**Then: a driver that is up is not one in use.** cyan's forwarder for the iPhone 11 (`iproxy.py`, port 22187)
had run since 16:53 with nothing connecting, so the guard still counted cyan as live. `iproxy.py` now sets the
time on `MD_IPROXY_STAMP` (`$RDIR/iproxy-<port>.used`, from `deviceup.sh`) on every connection, and the
platform verb `driver-idle <id> <port>` gives the seconds since (ios-device; the forwarder's log time for one
started before the stamp). A driver idle for `LABEL_STALE_AFTER` or more no longer holds a label; a platform
that cannot say (`driver-idle` exit 2: ios, android) keeps counting an up driver as in use. Twelve tests, which
failed before.

**4 Dec 2026: done — the Mac checks the label, and nothing switches the check off.** Item 183's
dispatcher made 112 binding: a session can no longer reach a device except through the Mac's verbs,
so the check moved there too. Each request carries the session's label identity (`BY`, from
`_label_by`) in its context, and every verb that acts on a device refuses, exit 65, naming the holder,
when another session holds it: `platform` boot, shutdown, install, uninstall, driver-up, driver-down,
launch, kill and prefs-flush; `install-all`, `flow-run`, `label-set`, `label-clear`, `driver-stop`,
`rig-down-one` and `label-clear-shutdown`. `drivers-stop-all` and `labels-clear-all` (`drivers.sh
down-all`, which stopped every session's drivers) refuse while any device is held. "Holds" is
`_label_guard`'s rule less the session-file check, which only the session's own machine can make:
today's label from another `BY`, under `LABEL_STALE_AFTER` old or with a driver in use. Reads
(screenshots, the tree, `installed-info`) run on any device. A request with no `BY` is no one's.
`LABEL_GUARD=off` is gone: the session it stops could set it, and a dead session's label has been
taken without it since 3 Dec. The `PreToolUse` hook for a hand-launched `flutter run` is not needed:
the session key cannot run `flutter` on the Mac. Phones are item 174's, done. The `start.sh` call is
the hot-reload skill's, outside this repo. 25 tests, 20 of which failed before; the other five (this
session's own device, a label from a previous day, a stale one, an idle driver, a read) are the cases
that must still run, and ran before too. Live on the Mac the same day (code `55d20f6`): on the simulator this session
labelled (`yellow · abec435`), `drivers.sh up` and `driver.sh shot` ran; `mac.sh platform ios kill` sent
as another session was refused, exit 65, naming `yellow · abec435` and the label's age.


## 126. Maestro 2.12.1 streams on Xcode 27 without the symlink, and the toolkit still prescribes the symlink — **DONE**

**What.** `wall.sh`, `wall.py`, `SKILL.md` and `driver-api.md` give one fix for
a wall with no pictures on Xcode 27: a sudo symlink that an App Store update
removes. Maestro 2.12.1 (released 2 Nov 2026) makes it unnecessary. Measured on
5 Nov 2026 on Xcode 27.1 (27A9275), with no `PrivateFrameworks` directory:

| Capture binary | `verify` | Capture on a booted simulator |
| --- | --- | --- |
| 2.8.0, installed | `[skip] ios: SimulatorKit not present` | `Failed to initialize iOS simulator bridge` |
| 2.8.0 with `DEVELOPER_DIR` at a shadow tree holding the link | same | same; search path still `/Applications/Xcode.app` |
| 2.8.0 with `DYLD_FRAMEWORK_PATH` at `SharedFrameworks` | same | same |
| 2.8.0, private copy, path bytes patched, re-signed ad hoc | `[ok]` | AE01727F: 2.5 MB, 10 frames in 5 s |
| 2.12.1, unmodified | `[ok]` | AE01727F: 19.6 MB, 74 frames; 93ABBB77: 6.9 MB, 21 frames, same 5 s each, run together |

`strings` on the 2.12.1 binary finds both `Contents/SharedFrameworks/SimulatorKit.framework`
and `Contents/Developer/Library/PrivateFrameworks/SimulatorKit.framework`. The
2.8.0 binary has only the second, and it is relative to the Xcode root, not an
absolute path as the toolkit's text says. The driver processes (95152, 95240,
95353, 95405) kept their pids through every capture and `/deviceInfo` on 9101,
9102, 22087 and 22088 still returned 200 at the end.

Replacing only `~/.maestro/deps/simulator-server` is not durable on 2.8.0.
`Dependencies.installSimulatorServer` calls `Unpacker.unpackTree`, which has a
SHA-1 `sameContents` check and a `REPLACE_EXISTING` copy. The disassembly shows
those calls; which `maestro` commands reach `installSimulatorServer` was not
traced. Item 65 records 2.10.0's binary as byte-identical to 2.8.0's, so the
fix landed in 2.10.1–2.12.1; which one was not measured.

**Why.** Every Xcode update blanks the wall until someone with sudo runs the
symlink again. Xcode.app's date is 27 Oct 2026 15:25, and the wall was started
at 14:14 that day. That the update removed the link is inferred from those dates.

**Tested on 5 Nov 2026.** The Mac was upgraded to 2.12.1 and tested on Xcode 27.2
(27B52), iPhone 17 Pro, iOS 26.4, with no symlink:

- `verify` prints `[ok]`.
- `wall.sh start` gives a live tile, and the stream sent frames through 9990.
- The 2.12.1 runner came up through `drivers.sh up`. `touch`, `inputText`,
  `eraseText`, `pressKey`, `pressButton`, `setOrientation`, `keyboard`, `runningApp`,
  `swipeV2`, `launchApp`, `terminateApp`, `viewHierarchy`, `screenshot`, `deviceInfo`
  and `isScreenStatic` all worked, and `keyboardInfo` is still 404, as
  `reference/driver-api.md` records.
- Journeys with `tapon`, `expect`, `tap` and `text` passed. A `maestro test` flow
  with `launchApp`, `tapOn`, `inputText` and `assertVisible` passed, and took the
  driver with it as `flow.sh` documents.
- The app under test (`oneiota.e.hugoboss.runner.uat`, Flutter 3.41.9) launched and
  its tree and screenshot read correctly. It was left logged in and not driven
  further, because logging back in needs a PIN this project's conf does not hold.
- The item 100 re-test: see that item.
- `bench.sh`: `maestro --version` 1.5 s, `maestro hierarchy` 5.75 s on all four runs.
  `driver.sh`'s header and `bench.sh` record about 7.7 s on the older CLI.

The symlink text is corrected in `wall.sh`, `wall.py`, `SKILL.md` and `driver-api.md`.
The other 2.8.0 mentions in `skill/` are left: they record what was measured on that
version, or quote the mirror of the time. `physical-device.md` section 3 says 2.8.0
cannot build its own device driver, and that was not re-measured.

The `maestro mcp` server on 2.12.1, reconnected with `/mcp`: `list_devices`,
`inspect_screen`, `take_screenshot` and a `run` flow in Settings all worked. Its
viewer answered on 10000, and `~/.maestro/deps/simulator-server` kept 2.12.1's hash.

A physical iPhone XS Max, iOS 18.7.9, by cable, with 2.12.1 installed: `device.sh up`
twice failed with `Timed out while enabling automation mode` while the phone was
waiting for input on its own screen. Once that was answered it came up in 11 s, and
`info`, `tree`, `shot`, `launch`, `kill` and a `tapon`/`expect` journey in Settings
all worked. That driver is the one built from Maestro 2.8.0's source on 24 Sep 2026
(`~/maestro-drive-driver/build-2.8.0`), which `driver.sh` talks to directly, so it
shows the upgrade did not break the phone path. It does not test 2.12.1's runner.
`runners/ios-device/driver/build.sh 2.12.1` built unsigned in a temporary directory
in 31 s: `bind-address.patch` still applies and Xcode 27.2 accepts it.

Then `build.sh 2.12.1` and `sign.sh` into `~/maestro-drive-driver`, signed through
Terminal, as `physical-device.md` describes, with the same identity and profile. `device.sh
up` took that build; the same checks passed, with `swipe` as well. The prebuilt driver
from the 2.12.1 jar was re-signed into `~/.maestro/maestro-iphoneos-driver-build` with
`version=2.12.1`, and `deviceup.sh` came up on it with the source build set aside. So
nothing on the phone path uses 2.8.0 any more, and `~/maestro-drive-driver/build-2.8.0`
and `src-2.8.0` have been removed from the Mac. The failure
message now says to look at the phone. Whether the 2.12.1 CLI can build its own device
driver is item 135.

**Re-measured 5 Nov 2026.** `oneiota.e.hugoboss.runner.uat` on AE01727F, still logged in: the CHAT,
TASKS, MY REQUEST and SETTINGS tabs all opened and read correctly, and text typed into its
search field read back. Nothing was submitted, and LOG OUT was left alone. `~/.maestro/driver/ios`
is unchanged since 31 Jul, 189 files with no `MaestroDriverLib`, and no 2.12.1 run touched it.

## 127. The wall's tile hides the capture failure's cause, and its log can vanish under it — **DONE**

**What.** Two things stopped the wall explaining its own failure on 5 Nov 2026.

- The capture binary prints `Error: SimulatorKit could not be loaded (Xcode
  search path: /Applications/Xcode.app)`, then `Error: Failed to initialize
  SimulatorControl`, then `Error: Failed to initialize iOS simulator bridge`.
  `Stream.start` overwrites `self.error` on each line, so the tile and
  `/api/devices` show only the last, which names nothing.
- The wall (pid 13345, started 27 Oct) holds `/private/tmp/maestro-mac/wall.log`
  open, but the file is no longer in `/tmp/maestro-mac`, which was rebuilt on
  5 Nov from 11:56. `wall.py` is gone from it too. So `wall.sh log` has nothing
  to read while the wall runs on. What removed them was not established.

**Why.** The page said "simulator bridge" and the log was unreadable, so the
link to SimulatorKit could only be proved by running the binary by hand.

**Done.** The tile and `/api/devices` now carry the whole chain, cause first:
`SimulatorKit could not be loaded (...); Failed to initialize SimulatorControl;
Failed to initialize iOS simulator bridge`. `wall.sh log` and `status` say when a
running wall's log has been deleted, and to restart it. What removed the log on
5 Nov 2026 was not established. Tested with a stub capture binary and stub
`pgrep`; a live wall started and logged normally on 2.12.1.

## 129. Refreshing the docs mirror switched off `docs-check.sh`'s warnings about two wrong claims that are still there — **DONE**

**What.** `docs-check.sh` warns about known-wrong claims only when
`docs/VERSION` says `KNOWN_WRONG_FOR="2.8.0"`. The mirror was refreshed to
Maestro 2.12.1 on 5 Nov 2026, so the warning no longer prints. Both claims are
still in the new pages:

- `get-started__supported-platform__ios__uikit.md:75` still says "Executing
  tests on physical iOS devices is not supported yet".
- `--apple-team-id` still appears in only one page,
  `maestro-cli__maestro-cli-commands-and-options.md:138`. Whether it is still
  documented only under `record`, and still hidden on `hierarchy` and `test`,
  was not checked against the 2.12.1 CLI.

**Why.** Item 55 added the warning because the physical-device claim ended
investigations that would otherwise have succeeded.

**Done.** `KNOWN_WRONG_FOR` is 2.12.1. Both claims still hold in the refreshed
pages. `--apple-team-id` is `hidden=true` on `TestCommand`, `PrintHierarchyCommand`
and `RecordCommand` in the 2.12.1 jar, so `--help` lists it on none of them, and the
warning now says so. `bin/device.sh` then drove an iPhone XS Max on 2.12.1's driver
(item 126), so the physical-iOS claim is still false for this skill. When a refresh moves past
`KNOWN_WRONG_FOR`, `docs-check.sh` now says the list needs re-checking, so a refresh
cannot switch it off silently again.

## 130. `driver.sh text "x"` prints the screen and types nothing — **DONE**

**What.** `bin/driver.sh:1028` has `tree|nodes|text) _tree "$1" ;;` and
`bin/driver.sh:1061` has the typing `text)` case. The first match wins, so the
typing case never runs. Measured on 5 Nov 2026: `driver.sh text "wifi"` exited 0,
printed the tree, and the screenshot showed an empty search field with the
keyboard up. A raw `POST /inputText` with the same payload typed `wifi` on both
the 2.8.0 and 2.12.1 runners, and the journey step `text wifi` passed
(`bin/driver.sh:937`). The file's own usage text and `SKILL.md:727` list `text`
as a typing verb. The installed copy has the same line at 958.

**Why.** It reports success for input that never happened, so a session goes on
to read a screen it believes it has typed into.

**Done.** `text` with an argument types; bare, it prints the screen as text, which
`tree.py` already provides and `--text` after a verb uses. Run live on 5 Nov 2026:
`driver.sh text "wifi"` in Settings search, then `expect "No Results for"` passed.

## 131. A Maestro upgrade leaves the old runner in the driver cache, and a failed driver start reports a missing file — **DONE**

**What.** Two things in the driver start path.

- `driverup.sh` extracts the runner from `maestro-ios-driver.jar` only when
  `$WORK/driver-iPhoneSimulator` has no `.xctestrun`. After the 2.12.1 upgrade the
  cache still held the 2.8.0 runner: `Runner.app` dated 16 Jul 2026, against
  29 Sep 2026 when extracted from the new jar. The `.xctestrun` has the same hash
  in both, so comparing that file would not detect it. The cache has to be
  invalidated from the jar. It was moved aside by hand for this test.
- `driver-up` in `runners/ios/platform.sh` runs `driverup.sh` with `2>/dev/null`,
  then falls back to a second path on any failure. On 5 Nov 2026 one start failed
  with `Mach error -308 - (ipc/mig) server died` in `drv/driver-<udid>.log`, and
  the simulator ended up shut down. What the caller saw was
  `sh: /tmp/maestro-mac/runners/ios/../../remote/driverup.sh: No such file or
  directory`. That was 1 failure in 7 starts on 2.12.1, after repeated boots and
  shutdowns of the same simulator; a retry worked. The cause of the -308 was not
  established.

**Why.** After an upgrade a session can test the new CLI against the old runner
without knowing. A driver that failed to start reads as a broken install.

**Done.** `driverup.sh` records the jar's `cksum` beside the extracted runner and
extracts again when it differs, into a side directory that is moved in, and checks
for a live driver first. The `driver-up` fallback now runs only when the helper is
missing, and stderr is no longer discarded, so `xcodebuild failed:` reaches the
caller. Run live on 5 Nov 2026: an unstamped cache was re-extracted and the stamp
matched the jar. The cause of the single `Mach error -308` was not established.

## 132. `bench.sh` hands ssh the whole `MAC_HOST` list — **DONE**

**What.** `bin/bench.sh:27` runs `ssh "${SSH_OPTS[@]}" "$MAC_HOST" true` directly.
With three aliases in `MAC_HOST` it prints `hostname contains invalid characters` and
reports 0.00 s for each round trip. Measured 5 Nov 2026. The rest of the script goes
through `_ssh` and is correct.

**Why.** It prices the round trip at nothing, and that is what the script is for.

**Done.** `bench.sh` calls `_pick_host` before the round trips. Run live on 5 Nov 2026
with three aliases in `MAC_HOST`: 0.37 s, 0.32 s and 0.25 s. No simulator was booted, so
that run's hierarchy timings are not real timings.

## 133. `docs-refresh.sh` does not follow redirects, so one page comes back empty — **DONE**

**What.** `https://docs.maestro.dev/index.md` answers 307, the script's `curl` has no
`-L`, and `skill/docs/pages/index.md` is 0 bytes after the 5 Nov 2026 refresh. It is
the only page under 200 bytes.

**Why.** The mirror counts 163 pages and has 162.

**Done.** Both `curl` calls have `-L`, and the script lists any page that comes back
empty. A full refresh on 5 Nov 2026 changed only `skill/docs/pages/index.md`, from 0 to
9,145 bytes, and listed no empty pages.

## 134. The ambiguity refusal says "pass --index", and `type` has no index — **DONE**

**What.** `driver.sh type "^Search$" "wifi"` in Settings refused with `matches 4 nodes;
narrow the pattern or pass --index`. Measured 5 Nov 2026. `type <pattern> <text...>`
takes the rest of the line as the text, so an index has nowhere to go. Item 111 fixed
this for `tapon` and `point`.

**Why.** A field whose label is not unique cannot be typed into with `type`, and its
read-back check is lost by falling back to `tap` and `text`.

**Done.** `type --index N <pattern> <text...>` and `--index=N` work in the verb and the
journey step. `--tree` goes before `--index`, and `--index` after the pattern is text.
Run live on 5 Nov 2026 on an iPhone 16 Pro simulator in Settings: `type "^Search$" "wifi"`
refused with 4 matches, and `type --index 0 "^Search$" "wifi"` put "wifi" in the search
field, confirmed with `rows wifi`. `typed.py` found nothing focused and passed without
checking. The journey step `type --index 0 "^Search$" "wifi"` was run live the same day:
`rows wifi` found 0 nodes before it and the search field after it, and `typed.py` again
passed without checking.

## 135. Whether Maestro's CLI can now build and drive a phone itself has not been re-measured — **DONE**

**What.** `physical-device.md` section 3 says the CLI cannot build its own device driver,
measured on 2.8.0. It was not tried on 2.12.1: `maestro hierarchy --apple-team-id` on a
phone can run `-allowProvisioningUpdates`, which writes permanent records to the team's
Apple account. `device.sh` and `driver.sh` do not depend on the answer.

**Why.** If the CLI can now do it, the hand-signed path may be unnecessary. Maestro
flows on a phone are untested on 2.12.1 for the same reason.

**Done.** It cannot, and it no longer tries. Measured 5 Nov 2026 with the user's
agreement to the Apple account side effect, which never arose. `listIOSDevices` in
2.12.1's source has `listIOSConnectedDevices()` commented out, so `--device <phone>`
is refused as not connected before any build, on a wired phone with a connected
tunnel. A flow through `--driver-host-port` at a live phone driver ran against a booted
simulator instead. `physical-device.md` section 3 records it. `device.sh` and `driver.sh`
are unaffected, and `installedApps` is 404 and `setPermissions` 200 on the phone driver.

## 136. Nothing gave the whole Maestro upgrade in one place — **DONE**

**What.** The update notice says a new version is out. The install and the `simulator-server` unpack
were in `wall.sh`, and the phone driver rebuild and signing in `physical-device.md`.

**Done.** `reference/setup.md` has "Upgrading Maestro", and `SKILL.md`'s notice line points at it.

## 137. Nothing warned that stopping `maestro mcp` can disconnect a session's tools — **DONE**

**What.** Measured during the 2.12.1 upgrade. The warning was only in a handoff file.

**Done.** Step 4 of "Upgrading Maestro" says to stop by pid and reconnect with `/mcp`.

## 138. Sessions on this machine never hear that Maestro is behind — **DONE**

**What.** `update-notice.sh` asks over `_ssh`, and in local transport it says nothing,
because there is no route to GitHub from inside the sandbox. This machine's Maestro is
2.10.0 and the Mac's is 2.12.1.

**Why.** Android work here runs on an old CLI with nothing to say so.

**Done.** GitHub is refused from this machine's sandbox (403 from the proxy), so a local session cannot
find the latest version. When Maestro is installed and no version came back, the notice now
says `maestro: 2.10.0 installed. GitHub could not be reached, so whether a newer one is out is
unknown.` Run on this machine with a local conf on 5 Nov 2026. A Mac that cannot be reached
still says nothing.

## 140. The hierarchy timing still read 7.7 s after the upgrade — **DONE**

**What.** `bench.sh`, `driver.sh`, `hier.sh`, `flow.sh`, `reference/driving.md` and
`reference/maestro-notes.md` carried the older CLI's numbers.

**Done.** All now carry 2.12.1's: 5.2–5.9 s for `maestro hierarchy`.

## 141. `bench.sh` ended the driver and did not say so — **DONE**

**What.** On 5 Nov 2026 a `rows` call straight after `bench.sh` found no driver.

**Done.** The header and the output both say it, and name `drivers.sh up`. Tested with a stub.

## 142. The MCP against CLI table in `driving.md` was from an older Maestro — **DONE**

**What.** Only the `bench.sh` figures had been re-measured on 2.12.1.

**Done.** Re-derived on 5 Nov 2026 with a private MCP client: three timing runs, the first of
which failed part-way (item 147). The two-action flow over MCP went from ~2.2 s to about 4.3 s,
and the cost of a fresh `flow.sh` fell from 17.6 s to 10.8 s, so screen reads are now about 20x
cheaper over MCP rather than 40x.

## 145. `clear` does nothing and exits 0 when "Select All" matches two nodes — **DONE**

**What.** On an iPhone 17 Pro simulator on iOS 26.4, in `oneiota.e.hugoboss.runner.uat`'s
search field, `clear "777"` left the text there and exited 0. The long-press raises the menu,
`rows "Select All|Paste|Copy|Cut"` finds two `Select All` nodes, `_resolve "^Select All$"`
refuses the ambiguity, and `_clear` reads that as "no menu". Measured 5 Nov 2026. `erase 10`
emptied the field.

**Why.** A journey carries on believing the field is empty.

**Done.** `_clear` passes index 0 to "Select All", then reads the field at the point through
`bin/fieldvalue.py` and fails with `clear: /<pattern>/ still holds '<text>'`. Run live on
5 Nov 2026: Settings' search on iOS 18.6 and the app's Flutter field on iOS 26.4 both
emptied, and an empty field passed. The two-node menu was on both, so `clear` had stopped working
on both, not only on iOS 26.4.

## 146. One MCP session answers for the first device whatever id it is given — **DONE**

**What.** With two simulators booted on 2.12.1, `inspect_screen` with the second device's
id returned the first device's screen, with no error, in either order. With a driver live on
22087, a first call for another id read 22087's device. Measured 5 Nov 2026. `driving.md`
and `flow.sh` now say so.

**Why.** A session reads the wrong device and has nothing to tell it so.

**Done.** No edit was needed: `SKILL.md` already warns on this, and 2.12.1's source still has
`DEFAULT_XCTEST_PORT = 22087`, so its account holds. Nothing has been reported upstream.

## 147. An MCP `run` lost the driver with `Device became unreachable during screenshot` — **DONE**

**What.** The first of three timing runs on 5 Nov 2026 failed at its seventh `run` call, and every
call after it failed in about 1 s. That run began with a `drivers.sh up` driver in place; the
other two began without one and passed. The sample is too small to say that is the cause.
Item 117 on `item-87-react-native-android` records a driver dying on a screenshot timeout.

**Why.** It ends a session's flows until something restarts the driver.

**Done.** Reproduced on 5 Nov 2026 on an iPhone 16 Pro simulator, with the same 16 calls each run. With
a `drivers.sh up` driver on the device, 3 runs out of 3 failed at the tenth call with `Device
became unreachable`, and 7 calls failed each run. After `drivers.sh down`, 3 out of 3 passed
with no failures. `SKILL.md` and `driving.md` now say to stop the driver first. The runner logs
show no crash or restart, so why the driver goes was not established.

## 148. `type`'s read-back checked nothing on 2.12.1 — **DONE**

**What.** `typed.py` compared the node with `hasFocus`, and no node had it. Measured 5 Nov 2026 with the
keyboard up, on the app's Flutter field on iOS 26.4 and Settings' search on iOS 18.6. So every
`type` printed "passing without checking". Whether 2.12.1 caused this is unknown, because the 2.8.0
driver is gone.

**Done.** With no focused node, `typed.py` now reads the field at the tapped point. A field that moved
when the keyboard came up is found by holding exactly the text. Run live: `type Search 777` passed
in silence, `type 777 888` failed with `the field at the tapped point holds "777888"`, and Settings'
search, which moves when tapped, passed. A focused node still takes priority.

## 149. `bench.sh` timed failed runs as if they were results — **DONE**

**What.** With no simulator booted, it reported `maestro hierarchy` at about 1.6 s, because the output
was discarded and the time printed either way.

**Done.** A failed run prints `FAILED:` and Maestro's message, and the script exits 1 and says those
runs are not timings. It also writes to `mktemp`, not a fixed `/tmp/b.err`. Tested with a stub.

## 150. `flow.sh`, `hier.sh` and `bench.sh` said "not connected" about a connected phone — **DONE**

**What.** The CLI lists no physical iPhones on 2.12.1 (item 135), and these three passed a phone's id to it.

**Done.** `_no_phone` in `lib.sh` refuses first, exit 2, and names `device.sh` and
`physical-device.md` section 3. Run live on the XS Max. Simulator ids and Android serials pass.

## 151. Nothing said when a Maestro upgrade was left unfinished — **DONE**

**What.** The install changes the CLI and leaves the capture binary and the phone driver behind, and the
wall failure that started this branch came from an old capture binary.

**Done.** `remote/upgradecheck.sh` runs at the top of `preflight.sh`, except on Android. It compares
`~/.maestro/deps/simulator-server` with the jar's copy, and looks for a phone driver for the installed
version when any phone driver exists, naming the step in "Upgrading Maestro". Live on the Mac it reported a
match. The missed-step messages are tested with stubs only. It checks version, not signing.

## 171. `skill/bin/lib.sh` has no version a dependent can check — **DONE**

**What.** `flutter-hot-reload-mac` 2.0 (item 93) will source `skill/bin/lib.sh`. Nothing in it says which
set of functions, arguments and behaviour a caller is getting.

**Why.** A maestro-drive update that changes what a function takes or does breaks the dependent silently,
at the point it calls that function.

**To do.** Add `MAESTRO_DRIVE_LIB_VERSION=1` to `skill/bin/lib.sh`, with `rrc-lib.sh`'s rule written next to
it: adding a function leaves the number alone; changing what one takes or does, or removing one, increments
it. The dependent refuses any other value. A test that fails when a function in `lib.sh` is removed without
the number moving would hold the rule.

**Done, 11 Nov 2026.** `MAESTRO_DRIVE_LIB_VERSION=1` near the top of `skill/bin/lib.sh`, with the rule
beside it. `skill/test/run-tests.sh` holds `LIB_API_1`, the 31 functions version 1 offers, and fails when one
is missing while the number has not moved.

## 172. `framework.sh describe` prints a report for people, not values a script can read — **DONE**

**What.** `runners/flutter/framework.sh describe` runs `build.sh --detect`, which prints aligned prose:
`flutter    <path>` plus a version line, `cocoapods  not on PATH; using GEM_HOME=<dir>`,
`flavour    dev — the only one whose bundle id is <id>`, `target     lib/main_dev.dart`,
`last build <path> (<date>)`. `flutter-hot-reload-mac` 2.0 (item 93) needs the SDK, flavour, entrypoint
and gem home as values.

**Why.** Parsing the prose ties the dependent to wording that is written to be changed.

**To do.** Add `describe --env`, printing `FLUTTER=`, `FLAVOR=`, `TARGET=` and `GEM_HOME=` one per line,
`GEM_HOME=` empty when `pod` is on `PATH`. It exits non-zero, with the reason on stderr, where the report
refuses today (flavour not decided). Cover it in `skill/test/run-tests.sh`.

**Done, 11 Nov 2026.** `framework.sh describe <repo> [<app-id>] --env`, through a new `build.sh --detect
--env`, prints the four lines and nothing else. It exits 1 with the NOT DECIDED report on stderr when the
flavour is undecided, gives `TARGET=lib/main.dart` for an unflavoured project, and skips `flutter --version`.
`skill/runners/README.md`'s verb table says so.

## 173. `vmservice.sh` reads one shared `/tmp/frun.log`, so two hot-reload runs share it — **DONE**

**What.** `skill/runners/flutter/vmservice.sh:16` defaults `FRUN_LOG` to `/tmp/frun.log`, the hot-reload
skill's single log. `flutter-hot-reload-mac` 2.0 (item 93) keys its pipe, log and PID file by UDID and
writes `$RDIR/frun-$DEV.log`.

**Why.** With 2.0, `/tmp/frun.log` is never written, so the VM Service URI is not found there; with two runs
on one Mac, one log would give the other device's URI.

**To do.** Read `$RDIR/frun-$DEV.log` instead, and update `skill/reference/connection.md:253` and the
`vmservice.sh` tests in `skill/test/run-tests.sh` (around line 2222) to match.

**Done, 11 Nov 2026.** `FRUN_LOG` defaults to `${RDIR:-/tmp/maestro-mac}/frun-$DEV.log`; `/tmp/frun.log`
is no longer read, so hot-reload 1.x falls back to the simulator log's last five minutes. All three callers
already pass `RDIR`. Tests cover the per-device log and that another device's is not read.

## 175. One session's SessionEnd stops the bridge helper another session started — **DONE**

**What.** `skill/bin/bridge-mcp.py` kept its record in one file, `/tmp/claude-<uid>/.maestro-bridge`, for
every session of the user. `start()` wrote the helper's directory there, and `stop()` and `status()` read
it. `skill/hooks/rig-down-on-end.sh` runs `bridge-mcp.py --stop` at SessionEnd, so that stopped whichever
helper was started last, by any session. A second session's `start` also overwrote the first's record.

**Why.** Reported on 12 Nov 2026 by the claude-skills-91 session. At 10:45:06 a session in
oneiota-products-rn ended, and its hook stopped the helper claude-skills-91 was using: the helper's log
shows `stop requested` then `bridge down`, and every later request hung. flutter-hot-reload-mac's Android
check over `TRANSPORT=bridge` (claude-skills item 20) takes 30-40 minutes, and any other session ending in
that time killed it.

**Done, 12 Nov 2026, 2.2.1.** The record is per owner: `.maestro-bridge.<owner>`, where the owner is the
pid of the Claude process. The server takes it from `CLAUDE_PID` or, failing that, from its own parent.
The helper's directory also holds an `owner` file, and `stop` and `status` act only on a helper whose
`owner` matches. The hook runs `bridge-mcp.py --owner` before it detaches. That takes `CLAUDE_PID` or
walks up the hook's parents to the first one with a record. The hook then passes the owner to
`--stop --owner`. If no owner is found, nothing is stopped. `start` and `status` print the owner. The
shared `.maestro-bridge` from 2.2.0 and earlier is no longer read. A helper it points at keeps running
until it is stopped by hand.

Tests in `skill/test/run-tests.sh` start two helpers under two owners. The second session's hook stops
only the second helper; the first is still serving and still runs scripts. A `--stop` with no owner stops
nothing, and a record copied under another owner's name does not reach the helper. A case without
`CLAUDE_PID` checks the parent walk: the server runs under a stand-in shell, and the hook finds that shell
and stops the helper. 714 passed, 0 failed.

**Not yet seen.** No real session has been checked to confirm that Claude Code passes `CLAUDE_PID` to an
MCP server or a hook, or that it spawns the server as its direct child. If neither holds, the hook finds
no owner and leaves the helper running until it is stopped with the `bridge` tool. `bridge status`
in a session prints `owner <pid>`, and that should match the session's `CLAUDE_PID`.

## Measured and rejected

Alternatives tried and thrown out between 11 and 13 Aug 2026, each with the
measurement or reason that killed it. Ported on 26 Oct 2026 from the
pre-release handoff notes, which are being deleted. Read this before
re-proposing any of them.

- **The minimal keyboard fix** — switch the guard off whenever its width does
  not match the screen — instead of transforming system frames into app space.
  Measured wrong: the iPad keyboard's widest node comes back as 1255 against a
  1194 screen, inside any sane tolerance, so the test would have passed and the
  guard stayed broken.
- **Deriving the keyboard band from the keyboard's position** rather than its
  size. Position is the half that arrives in the wrong coordinate space, and it
  had already produced a false positive on iPad and a false negative on iPhone.
- **Detecting the transposed space by comparing the root frame's aspect against
  `/deviceInfo`.** It cannot work: `/deviceInfo` returns 1194x834, identical to
  the app root, so there is nothing to compare. The status bar is the only
  element whose true position is knowable.
- **A cheap TCP probe to pick the SSH host.** Measured impossible: from inside
  the sandbox `/dev/tcp` fails against both addresses, including the live one.
  The host is selected with a real SSH attempt.
- **`MAC_HOSTS` as a second variable**, and auto-discovering `mac-*` aliases
  from `~/.ssh/config`. Predictable beats clever, and the sandbox only permits
  specific hosts anyway. `MAC_HOST` takes a space-separated list instead.
- **Retrying on any non-zero exit** rather than on ssh 255 and timeout 124 only.
  It would re-run remote commands that had already succeeded, and half of what
  goes through `_ssh` taps a screen.
- **A blank-area tap alone for `dismiss`**, which is what upstream recommends.
  Measured: it never worked on the app under test. And `key return` alone,
  which always worked there but submits the focused field and can commit the
  wrong dropdown row silently.
- **Assuming a driver route might hide the keyboard.** The jar's eighteen routes
  were read again; none hides it, and Maestro's own `hideKeyboard` is
  client-side Kotlin.
- **A `MAESTRO_VARS` list in the conf, and a blanket `set -a`**, for exporting
  project values. The user chose the `APP_*` prefix.
- **`notes.sh` warning about a credential rather than refusing.** A warning in
  an agent workflow gets read and ignored.
- **Adding a `Host bitbucket.org` block to the Mac's `~/.ssh`** for item 22.
  The Mac's ssh config is the user's; the toolkit says what it wants and lets
  the user write it.

---

## 163. Building and signing the phone driver from source is manual, so a flat phone crashes the prebuilt one — **DONE, 4 Dec 2026**

**Part of the enforcement work (index, step 3).**

**What.** Item 50 made `deviceup.sh` pick the driver built from source whenever a signed one exists, and that
driver survives a phone lying flat. Making one is still two hand steps (`reference/setup.md` step 3):
`runners/ios-device/driver/build.sh`, then `driver/sign.sh '<identity>' <profile> <build-dir>` typed into
Terminal on the Mac. With no signed build, `deviceup.sh` falls back to the prebuilt driver with a one-line note,
and every touch on a flat phone kills it until the phone is stood upright.

**Why.** Signing was left manual because codesign fails over SSH (`errSecInternalComponent`). The skill already
gets round that for app builds: `runners/flutter/build.sh:269` hands the job to the Mac's GUI Terminal with
`osascript … do script` and polls a log, with no password. Both of `sign.sh`'s arguments can be found too:
`security find-identity -v -p codesigning` with the login keychain named, and the wildcard profile in either
profile folder `physical-device.md` §1 lists.

**To do.** A subcommand that builds the driver for the installed Maestro version and signs it through the GUI
Terminal, finding the identity and profile itself and refusing by name when either is missing. Run only when
asked, like `bin/build.sh`. When `deviceup.sh` falls back to the prebuilt driver, its note names that subcommand.
Offline tests in `run-tests.sh` for the identity and profile lookup; measure it on the flat XS Max.

**4 Dec 2026: done in code and run on the Mac; the flat-phone measurement is open.** `bin/device.sh driver-build
[<udid>]` pushes the driver scripts and runs `runners/ios-device/driver/make.sh` on the Mac: `signing.py` picks a
valid identity, by SHA-1, whose certificate is in a wildcard development profile that lists the phone and has
not expired, from both profile folders, and refuses by name saying why each profile does not qualify; `build.sh`
builds for the installed Maestro over ssh; `sign.sh` runs in a Terminal window in the GUI session (`osascript …
do script`) and the step waits on its log, saying after 15 s that a keychain dialog on the Mac's screen may be
waiting. `deviceup.sh`'s notes name `device.sh driver-build`. Five offline tests, which failed before. Run on
`oi-jamesl-mac` for hz's iPhone 11: identity "Apple Development: John Benson", profile
`06fc4a0a-…mobileprovision`, built for 2.12.1 and both apps signed with no dialog; the next `device.sh up` ran
that build (`build-2.12.1/…xctestrun`), up on 22187 once the phone's passcode prompt was answered. The same
day, with the phone lying face-up on a flat surface (the user's report), that build carried the whole sign-in
(`00-login-keypad`, `01-device-setup`, `02-search` as drafts: about 25 taps, typing and swipes) and the item 166
check with no crash; the prebuilt driver dies on the first touch in that position.

## 164. Maestro 2.12.1 lists no phone, confirmed on a second phone and iOS 26.5.2 — **DONE**

**What.** Reported from `hugoboss-flutter-runner` on 11 Nov 2026: Mac `oi-jamesl-mac`, iPhone 11 Pro
`00008030-000A199A3E98402E` on iOS 26.5.2, Xcode 27.2, Maestro 2.12.1. `maestro list-devices` showed no iOS
device. `maestro test` and `maestro --device <udid> hierarchy --apple-team-id 38RS7YKR5P` answered `Device <udid>
was requested, but it is not connected`, while `devicectl` read `connected`, `wired`. In `maestro-client.jar`
2.12.1, `DeviceService.listConnectedDevices` → `listDevices` → `listIOSDevices` lists simulators only.
`listIOSConnectedDevices`, which calls `LocalIOSDevice.listDeviceViaDeviceCtl` and keeps devices with
`tunnelState == "connected"`, has no callers. `physical-device.md` §3 already records this from the XS Max on
5 Nov 2026; the rest of that section is the 2.8.0 record, and the report read it as describing 2.8.0.

**Why.** A session read the 2.8.0 steps, tried `maestro test` on a phone, and spent time on an error the skill
already knew the cause of.

**To do.** Put the 2.12.1 limit where a session meets it first: `SKILL.md` and the top of `physical-device.md`,
saying that flows on a phone go through `device.sh` and `driver.sh`, and that `maestro test` will refuse. Recheck
on each Maestro upgrade whether `listIOSConnectedDevices` has a caller.

**Done, 12 Nov 2026.** `skill/SKILL.md` says, at the end of "Driving", that a phone is driven through
`bin/device.sh` and `driver.sh` and that `maestro test` refuses, and points at `physical-device.md`; its
reference and script tables now list `physical-device.md` and `bin/device.sh`, which they did not. The top
of `skill/physical-device.md` states the 2.12.1 limit with both sightings and the recheck on each Maestro
upgrade, ahead of the 2.8.0 record. Docs only; nothing run on a phone.

## 165. Three phone states get a generic message or none: flat, landscape, untrusted certificate — **DONE**

**What.** Reported from the same run as item 164 (iPhone 11 Pro, iOS 26.5.2, Xcode 27.2, Maestro 2.12.1).

- **Flat.** Every `/touch` crashed the runner with `ScreenSizeHelper.swift:99: Fatal error: Not implemented yet`,
  after `Device orientation is 5`. `driver.sh` printed only `the device driver for <udid> is not answering —
  restarting it (item 46)`, and not the STAND THE PHONE UPRIGHT message. `_devdrv_hint` in `bin/driver.sh` prints
  that message only when the last 6 lines of `~/devdrv-<udid>.log`, written in the last 600 s, contain
  `ScreenSizeHelper` or `Not implemented yet`. Which of those failed here is not known.
- **Landscape** (orientation 3). `deviceInfo` answered 812x375, and `rows` marked the portrait nodes `off`. Nothing
  warned that the phone was on its side.
- **Untrusted certificate.** After a `flutter run --debug` install, the runner would not launch: `the Developer App
  Certificate is not trusted ... Unable to launch dev.mobile.maestro-driver-iosUITests.xctrunner because it has an
  invalid code signature, inadequate entitlements or its profile has not been explicitly trusted by the user`.
  `device.sh` printed only the `TEST EXECUTE FAILED` / item 46 message, whose fix (restart the driver) does nothing
  here.

**Why.** Each has its own fix (stand the phone up, turn it portrait, trust the developer in Settings → General →
VPN & Device Management), and the messages point at none of them.

**To do.** Get the flat run's `devdrv` log and find why the hint missed. Warn when `deviceInfo` is wider than it
is tall on a phone. Match the untrusted-certificate text in the driver log in `deviceup.sh` and `_devdrv_hint`,
ahead of the item 46 message, and name the Settings path.

**Done so far, 12 Nov 2026.** Tested offline only; nothing run on a phone.
- Flat: `_devdrv_hint` still shows the last six lines of `~/devdrv-<udid>.log`, but now matches the face-up
  and untrusted-certificate texts against the whole log. The likely miss: after the fatal, xcodebuild writes
  its test summary and `Testing failed` lines, which push the fatal above the last six. Not confirmed against
  the real log.
- Landscape: `_ensure_screen` in `bin/driver.sh` warns when a registered phone's `deviceInfo` is wider than
  tall. It warns and carries on, because an iPad may be driven in landscape.
- Untrusted certificate: `_why` in `deviceup.sh` and `_devdrv_hint` in `driver.sh` match `Certificate is
  not trusted` / `explicitly trusted by the user`, ahead of the item 46 message, and name Settings → General
  → VPN & Device Management.
- `physical-device.md`'s list of what must be true first has a portrait line and a trust line.
- `_is_device` reads `${DEVICE_MAP:-}`, so `driver.sh` under a stub `lib.sh` without it no longer stops on
  `set -u`.

**Flat, run on a phone, 12 Nov 2026.** iPhone XS Max `00008020-000A396C3606002E`, flat (`faceUp`), prebuilt
driver forced with `DRIVER_XCTESTRUN=/nonexistent` (the signed source build survives a flat phone). The first
`driver.sh tap` crashed the driver and printed `Bad Gateway` and a settle note, exit 0, naming nothing. Two
causes, neither the tail: over the ssh transport the proxy answers a dead driver with a `Bad Gateway` body and
curl exits 0, so `_post` printed it as the reply; and every CLI verb ending `; echo` exited with echo's status.
The fatal was at line 39 of 91 in the `devdrv` log, so the tail would have missed it too. Fixed: `_gone` in
`bin/driver.sh` recognises `Bad Gateway`; `_post` then fails, says the driver died on that action and runs
`_devdrv_hint`; `_settle` counts it as no answer, runs the hint and returns 2, which fails the CLI verb;
`_echo_rc` keeps `_post`'s status through the trailing `echo` on the eight verbs that ended that way. Rerun:
`POST /touch got 'Bad Gateway'`, the log tail with the fatal, the FACE-UP message, exit 1.

**Waiting on a phone prompt.** The first bring-up on the XS Max failed after about a minute with `Timed out
while enabling automation mode`, and only then said to look at the phone. `deviceup.sh` now says LOOK AT THE
PHONE NOW 10 s into a started driver that is not up (`_waiting_note`), and `device.sh up` streams the
bring-up instead of printing it at the end. Not yet seen live: the retries came up without a prompt.

**Landscape, run on a phone, 12 Nov 2026.** The same XS Max, source-built driver, stood in landscape on the
home screen. `driver.sh rows "."` printed `note: 00008020-000A396C3606002E reports 896x414, wider than tall —
the phone is on its side`, then the rows (77, exit 0), with the 414x896 `Home screen icons` node marked `off`.

**Waiting note, tried on a phone, 12 Nov 2026.** Staging a waiting phone by turning Settings → Developer →
Enable UI Automation off on the XS Max (iOS 18.7.9) did not work: the driver came up in 7 s anyway, so the note
had nothing to fire on. What held the first bring-up at `enabling automation mode` is not known.

**A restart makes the phone wait, 12 Nov 2026.** After the user restarted the XS Max, `device.sh up` at
16:12:46 sat with the phone showing a prompt, and the note stayed silent: `_waiting_note` waited for `Testing
started` in the driver log, and xcodebuild writes that line only at the end (the log read `Running tests...`
from 16:13:08). The bring-up failed at 16:14:10 with `Timed out while enabling automation mode`. With the
prompt answered, the next `device.sh up` came up in 6 s. The note now fires on time alone, 10 s in. The
prompt reads "Enter iPhone Password for 'xctest'" with "Enable UI Automation"; the note quotes it and says
to enter the passcode.

**Waiting note, seen on a phone, 12 Nov 2026.** XS Max restarted again, prompt left unanswered.
`device.sh up` at 16:18:30; `LOOK AT THE PHONE NOW` streamed at 16:18:50 (10 s into the poll, after the
forwarder and tunnel wake); the user entered the passcode; `up on 22187` at 16:19:21, the same bring-up.

**Done, 12 Nov 2026.** Flat, landscape and the waiting note are seen on the XS Max. The untrusted-certificate
messages are tested offline only, against the iPhone 11 Pro run's text: on iOS, untrusting a developer means
deleting every app it signed, and on the XS Max the driver (team `38RS7YKR5P`) sits beside four project builds
that would each need a signed rebuild. Left that way by the user's decision.

## 144. Something removed the wall's log and script from `/tmp/maestro-mac` — **DONE**

**What.** On 5 Nov 2026 a running wall (pid 13345) held `wall.log` open after the file and
`wall.py` had gone from `/tmp/maestro-mac`, which was rebuilt from 11:56. What removed them
was not established. `wall.sh` now reports a deleted log.

**Why.** Whatever did it can do it to a live wall again.

**To do.** Find what rebuilds that directory.

**Seen again, 12 Nov 2026.** The whole of `/tmp/maestro-mac` on oi-jamesl-mac was gone at 17:08:11, runners
and all: `framework.sh vm-url` had run from `/tmp/maestro-mac/runners/flutter` at 16:58, and at 17:07:47 the
next `framework.sh build` found nothing to run (`vm-url` exit 127). Lost with it were two backups this
session kept there of the shared checkout's `ios/Podfile.lock` and `pubspec.lock`. Neither lock file had
changed (mtimes 15:33:50 and 11 Nov). A macOS `/tmp` cleaner or a session's `rm` are both unchecked; the
window is 16:58 to 17:07. Backups of anything that matters should not live under `/tmp/maestro-mac`.

**Done, 12 Nov 2026.** The 12 Nov wipe was a reboot: `last` shows shutdown 17:03 and boot 17:04:26, and
macOS empties `/private/tmp` at boot. This macOS has no `/etc/periodic/daily`, so no daily cleaner did the
5 Nov removal, and `last` shows no reboot that day (reboots 26 Oct and 11 Nov); that one stays unexplained.
`_helpers_ensure` in `skill/bin/lib.sh` asks in one round trip whether `$RHELP/hier.py` and the framework
module are on the Mac and runs `bin/install.sh` when they are not; `bin/preflight.sh` calls it first.
**Run live:** with `hier.py` moved aside, preflight printed `note: the Mac's helpers are gone from
/tmp/maestro-mac (a reboot empties /tmp) — pushing them again` and `hier.py` was back. A running wall's
log is not protected by this.

## 174. A phone has no wall label, so the item 112 check cannot protect it — **DONE**

**What.** `_label_guard` in `skill/bin/lib.sh` refuses a launch onto a device another session labelled
today, and `bin/build.sh` and `bin/drivers.sh up <udid>` call it. `bin/device.sh up`, which starts the
driver on a physical iPhone, does not, and calling it there would always pass: `device.sh` never writes
`$RDIR/labels/<udid>`, so a phone never carries a label to check.

**Why.** Two sessions on one phone collide as item 112 describes for a simulator: the second driver start or
install ends the first session's journey, and nothing reads who was there.

**To do.** Decide who writes a phone's label and when — `device.sh up`, as `_label_default` does for a
simulator in `drivers.sh up` — then call `_label_guard` from `device.sh up` and cover both in
`skill/test/run-tests.sh`. Labels exist for the wall, and the wall shows no phone yet (item 90), so settle
this with item 90 or alongside it.

**Done, 12 Nov 2026.** `_label_default` moved from `bin/drivers.sh` to `skill/bin/lib.sh`, beside
`_label_guard`, with `LABEL_STALE_AFTER`. `bin/device.sh up` calls `_label_guard` before it replaces a
phone's driver and `_label_default` after registering it, as `drivers.sh up` does for a simulator. The wall
still shows no phone (item 90); the label is there for the guard. **Run live** on the iPhone 11
(`00008030-001858493C91402E`): `device.sh up` wrote `name=oneiota.e.hugoboss.runner.uat` /
`by=yellow · 42df5fa`; with a label `by=peer-session · 99999` planted, it refused ("labelled by another
session today: peer-session · 99999 (named peer-test)"), exit 1; the real label was put back. Two tests in
`skill/test/run-tests.sh`.

## 176. `flutter run --debug` on a phone fails three ways, and `runners/ios-device` names none of them — **DONE**

**What.** Handed over from flutter-hot-reload-mac BACKLOG item 19 (no physical-device path; claude-skills
commit f7f092d). fhrm 2.0 reuses this package's runners, so its V2-PLAN.md (line 166) and its item 14 give
physical devices to `skill/runners/ios-device`. Found on 11 Nov 2026 by the hugoboss-flutter-runner session:
`flutter run --debug` on a USB iPhone 11 Pro (iPhone12,3, iOS 26.5.2), Mac oi-jamesl-mac (Xcode 27.2,
macOS 27.2), Flutter 3.41.9 via fvm.

- **No Rosetta.** Flutter's bundled `artifacts/libusbmuxd/iproxy` is x86_64. The app built, installed and
  launched, then the run died with "Flutter failed to run .../iproxy ... built with the incorrect
  architecture". Installing Rosetta (sudo, by the user) fixed it.
- **LLDB never connects.** "LLDB is taking longer than expected to start debugging the app", then 11 minutes
  of silence, with lldb attached and device support for iPhone12,3 26.5.2 present.
- **mDNS fails without LLDB** (`flutter config --no-enable-lldb-debugging`): "Flutter could not access the
  local network", "SocketException: Send failed (OS Error: No route to host, errno = 65), address = 0.0.0.0,
  port = 5353", then "The Dart VM Service was not discovered after 60 seconds". It persisted after Local
  Network and Automation → Xcode were granted to Terminal.

Release-mode `flutter run` and `devicectl device process launch --console` show no `print`/`debugPrint`
output. `log stream` has no device option and `devicectl` has no syslog subcommand. `flutter logs -d <udid>`
(idevicesyslog, once Rosetta is in) was the only route that streamed the app's output.

**Why.** Each failure ends a phone run with Flutter's own text, which names neither the missing Rosetta nor
the LLDB or mDNS stall, and the app's output is then lost.

**To do.** In `skill/runners/ios-device`:
1. Check for Rosetta (`arch -x86_64 /usr/bin/true`) before launching, and say what is missing and that
   installing it needs sudo.
2. Detect the LLDB stall ("LLDB is taking longer than expected") and name it.
3. Detect the port 5353 errno = 65 / "VM Service was not discovered" failure and name it.
4. Fall back to `flutter logs -d <udid>` for the app's output.

**Related.**
- Item 93: fhrm 2.0 is the caller. Its V2-PLAN.md (claude-skills `e72a2da`) hands item 19 to `ios-device`
  but never says who runs `flutter run` on a phone. fhrm's `start.sh` runs it for a simulator, and
  `skill/runners/ios-device` has no build or launch script (`deviceup.sh`, `platform.sh`, `iproxy.py`, the
  driver). Decide that first: either checks here that fhrm's `start.sh` calls before and during the launch,
  as it calls `_label_guard` (item 112), or a phone launch path in this runner.
- Item 165: the same run, and the same kind of fix, matching a known failure text and naming its cause.
  Its untrusted-certificate case also followed a `flutter run --debug` install.
- Item 164: the same run and phone. The Rosetta and LLDB notes belong at the top of `physical-device.md`
  beside the 2.12.1 limit once the checks exist.
- Item 174: a phone launch path adds a second way onto a phone with no label check.
- `skill/runners/flutter/vmservice.sh` reads the `flutter run` log first, then falls back to `xcrun simctl
  spawn <udid> log show`, which reads a simulator only. When mDNS fails on a phone, no VM Service address
  reaches the log either, so it comes back empty. It needs a phone fallback, or to say it has none.

**Done so far, 12 Nov 2026.** Through the seam fhrm 2.0 already uses: Mac-side verbs in
`skill/runners/flutter/framework.sh` that fhrm's `start.sh` calls around its own `flutter run`, rather than a
second launch path here. Listed in `skill/runners/README.md`; 12 offline tests in `skill/test/run-tests.sh`.
1. `device-check <flutter-bin>`: on an arm64 Mac, when Flutter's `bin/cache/artifacts/libusbmuxd/iproxy` has
   no arm64 slice, `arch -x86_64 /usr/bin/true` must work; otherwise exit 1 naming Rosetta and
   `sudo softwareupdate --install-rosetta --agree-to-license`. **Run live on oi-jamesl-mac:** it refused.
   Flutter 3.41.9's iproxy is `x86_64` only, and `arch -x86_64 /usr/bin/true` answers `Bad CPU type in
   executable`, with no `oahd` and no Rosetta package receipt, on macOS 27.2.1. The Rosetta installed on
   11 Nov (macOS 27.2) is not there now.
2. and 3. `run-diagnose <flutter-run-log>`: names ROSETTA (`incorrect architecture`), LLDB STALL (`LLDB is
   taking longer than expected`), MDNS BLOCKED (`errno = 65` / `port = 5353` / `could not access the local
   network`) and NO VM SERVICE (`was not discovered`); the stall and discovery causes only when the run never
   reached its VM Service. Exit 1 when none. Offline only; no fix is known for the mDNS failure.
4. `logs <udid> <flutter-bin>`: `device-check`, then `flutter logs -d <udid>`. Run live: it refused on the
   missing Rosetta, as it should.
- `skill/runners/flutter/vmservice.sh` skips the `simctl` fallback for a udid `simctl list devices` does not
  name, says a phone has no simulator log, and runs `run-diagnose` on the run log.

**Live after Rosetta, 12 Nov 2026.** The user reinstalled Rosetta at 16:35 (`Install of Rosetta 2 finished
successfully`). `device-check` then answered `rosetta: installed`, exit 0. `logs` attached to the XS Max
(`Showing Monica’s iPhone logs:`), but in 25 s after `devicectl device process launch` of
`oneiota.e.hugoboss.runner.uat` it printed nothing more. The app does print: the SDK's own
`bin/cache/artifacts/libimobiledevice/idevicesyslog -u <udid>`, with the SDK's artifact directories on
`DYLD_LIBRARY_PATH`, showed `Runner(Flutter)[628] <Notice>: flutter: The Dart VM service is listening on
http://127.0.0.1:49482/...` and the app's debug lines. `flutter logs -d` run from the project checkout also
printed only its header. So `logs` now runs that `idevicesyslog` and keeps the `flutter: ` lines (and its own
`No device found` / `Library not loaded` failures). **Run live:** 12 app lines in 25 s after a launch, from
`flutter: The Dart VM service is listening on http://127.0.0.1:49499/...` on.

The syslog carries the VM Service URI, but as the phone's own loopback, so it is not reachable from the Mac
without a forward; `vmservice.sh` does not use it.

**A way round LLDB and mDNS, run live, 12 Nov 2026.** Flutter 3.41.8 fixed an LLDB bug on iOS 26.4
(juejin.cn/post/7633684246478209060), and 3.41.9 still stalled here; flutter#177307 is the same errno 65 on
a physical iPhone, unresolved. Flutter's own way round mDNS is `flutter attach --debug-url` (flutter PR
#166782). On the XS Max (iOS 18.7.9), with the debug UAT build installed: `devicectl device process launch`,
the URI from the phone's log, then `flutter attach -d <udid> -t lib/main_uat.dart
--debug-url=http://127.0.0.1:49519/ZD3NBH3p0pk=/` from the checkout synced files, printed `A Dart VM Service on
Monica’s iPhone is available at: http://127.0.0.1:51783/...`, and `r` answered `Reloaded 0 libraries in
249ms`. No LLDB, no mDNS. `pubspec.lock` and the other session's changes in the checkout were untouched.
New verb `vm-url <udid> <flutter-bin> [seconds]` reads the URI: live, it printed
`http://127.0.0.1:49542/kZZu1ZnbUl8=/` 4 s after a launch and left no `idevicesyslog` running.
`run-diagnose` now gives this route for the LLDB stall and for MDNS BLOCKED. Not yet tried on iOS 26, where
a debug build launched without a debugger may not survive (the `mprotect failed: 13` reports).

**Debug builds for a phone, 12 Nov 2026.** Asked for by fhrm item 21 (hot reload on a phone):
`runners/flutter/build.sh --device <udid> --debug` builds `flutter build ios --debug` in the GUI session and
prints `MMARTIFACT` as before; profile stays the default. `framework.sh build --platform ios-device` passes
`--debug` only when `--mode debug` is given by name, since debug was already its default and every earlier
caller got profile on a phone. Tested offline with the device-build stubs. **Built on the Mac, 12 Nov 2026:** `framework.sh build
<repo> --platform ios-device --device <udid> --mode debug --variant uat --target lib/main_uat.dart` printed
`building oneiota.e.hugoboss.runner.uat ... (debug mode)` and `artifact .../build/ios/iphoneos/Runner.app`,
rc 0, with the shared checkout's `ios/Podfile.lock` and `pubspec.lock` unchanged. The install on an iPhone
11 (`00008030-001858493C91402E`, newly paired) failed: `Failed to install embedded profile for
oneiota.e.hugoboss.runner.uat : 0xe8008012 (This provisioning profile cannot be installed on this device.)`
— the development profile does not list that phone, and nothing here touches the Apple account to add it.
`vm-url` then said `no 'VM service is listening' line ... is a debug build running?`, as it should.

**On iOS 26 the route stops at the launch, 12 Nov 2026.** The Mac had no profile listing the iPhone 11: the
user's profile files (26 Aug, in the VirtualBox shared folder) had never reached it, and double-clicking
them installed nothing into either profile directory. Copying the ten that list the phone into
`~/Library/Developer/Xcode/UserData/Provisioning Profiles/<UUID>.mobileprovision` did; the rebuild embedded
UAT `92e42239-5e7b-4c3d-a874-7ba042e4e5cf` and `devicectl device install app` succeeded on the iPhone 11
(iOS 26.5.2, 23F84). Launched with devicectl, the app logged `Runner(Flutter)[691]: [ERROR:flutter/runtime/
ptrace_check.cc(75)] Could not call ptrace(PT_TRACE_ME): Operation not permitted` and `Cannot create a
FlutterEngine instance in debug mode without Flutter tooling or Xcode.` So iOS 26 runs a debug build only
under a debugger, and the devicectl, `vm-url`, attach route is iOS 18 only. `vm-url` now names this and exits
3 (run live on the iPhone 11). It also hung once: on macOS `sh`, `wait` on the pipeline's last process waited
for `idevicesyslog`; the reader is now stopped first. The shared checkout's lock files were unchanged.

**`flutter run` with LLDB works on iOS 26 here, 12 Nov 2026.** On the iPhone 11 (iOS 26.5.2), with
`enable-lldb-debugging: true`, Rosetta back, and over SSH: `flutter run -d <udid> --debug -t
lib/main_uat.dart --use-application-binary build/ios/iphoneos/Runner.app` (the `--device --debug` build)
reached `A Dart VM Service on hz’s iPhone is available at: http://127.0.0.1:49339/...` in 71 s, with no LLDB
stall and no mDNS failure; `run-diagnose` found nothing (exit 1). A second run sent `r`: `Reloaded 0
libraries in 301ms`, then `q`, exit 0. The checkout's lock files were unchanged both times. So the full
fhrm item 21 chain works on iOS 26 on this Mac. What made the 11 Nov run on the iPhone 11 Pro stall is not
known: that phone has not been reconnected, and the Mac then lacked Rosetta.

**Done, 12 Nov 2026.** Everything the item asked of this package is in and has run on a phone. Two notes:
the 11 Nov LLDB stall did not reproduce on the iOS 26 iPhone 11 and has not been retried on the iPhone 11
Pro, which has not been reconnected; fhrm's `start.sh` calling these verbs is fhrm's work (its items 19 and
21), told to the claude-skills session on 12 Nov.

## 93. `flutter-hot-reload-mac` carries its own Flutter answers, and they are worse — **DONE**

**What.** Split out of item 87 (its Stage 5.3). The work is in the
`flutter-hot-reload-mac` repo; it is filed here because the seam it should plug
into is here. The sister skill installs alongside this one, reads the same
`.maestro-drive.conf`, and builds from source, launches under `flutter run` and
pushes edits as hot reloads. It hardcodes defaults where this package
discovers them from the same conf:

```
flutter-hot-reload-mac                    runners/flutter
bin/lib.sh:46  FLUTTER_BIN               build.sh  _flutter(), eight candidates
   := .fvm/flutter/bin/flutter                     in preference order, the
                                                   pinned SDK first
bin/lib.sh:48  TARGET                    build.sh  derived from the flavour,
   := lib/main_dev.dart                            which is derived from APP_ID
remote/frun.py:34  FRUN_FLUTTER          build.sh  the same discovery
   := .fvm/flutter/bin/flutter
remote/frun.py:55  --flavor FLAVOR       build.sh  _flavour_for_appid, which
                                                   REFUSES rather than guessing
```

Its `inspect` equivalent is its own VM Service discovery in `frun.py`, reading
`/tmp/frun.log`, which `runners/flutter/vmservice.sh` also checks by name: two
implementations of one answer.

**Why.** `lib/main_dev.dart` is hardcoded as the entrypoint. This package
derives it from the bundle id under test and refuses when two flavours build
the same one, because building the wrong flavour installs a different app and
leaves the one under test untouched, and nothing reports it. A project that is
not `dev`-flavoured gets the right answer from one skill and the wrong one from
the other, from the same conf. Separately (item 24), `bin/start.sh` runs
`git checkout` on the single shared `$REPO`, so pointing it at a review branch
overwrites uncommitted work in anything else using that checkout; that is a
safety requirement for concurrent reviews.

**To do.** Make `flutter-hot-reload-mac` consume this package's runner verbs —
`describe`, `build` and `inspect` — instead of its own defaults. Then hot reload
for another framework becomes a runner module rather than a second skill, and
two skills reading one conf cannot disagree about which flavour a project
builds.

**Gated on.** Item 87 landing, so the contract is stable.

**2.0 plan, 11 Nov 2026.** `flutter-hot-reload-mac` is being rebuilt as 2.0 on
this package: it will source `skill/bin/lib.sh` and call
`runners/flutter/framework.sh`, as rrcd sources rrc's `rrc-lib.sh`. Plan:
claude-skills branch `flutter-hot-reload-mac-v2-plan`,
`packages/flutter-hot-reload-mac/V2-PLAN.md` (commit e148cc3). It needs four
changes here first: items 171 (library version constant), 172 (`describe
--env`), 173 (`vmservice.sh` reads the per-device log) and the 2.0 addition to
item 112 (label check as a callable function). All four are in, 11 Nov 2026,
on branch `item-93-hot-reload-v2-seams`; the same-`REPO` refusal is the
hot-reload skill's.

**Done, 12 Nov 2026.** Closed here: this item was filed in this repo only because the seam was here, and
the seam is delivered. Items 171, 172, 173 and item 112's callable label check are in and released in 2.2.0;
item 176 added `device-check`, `run-diagnose`, `logs`, `vm-url` and `build --device --debug` for phones.
What is left is `flutter-hot-reload-mac` 2.0's own work, tracked in claude-skills'
`packages/flutter-hot-reload-mac/V2-PLAN.md` and that package's BACKLOG.md.

## 166. `scrollto` reported not found while the matching chips were on screen — **DONE, 4 Dec 2026**

**Part of the enforcement work (index, step 3).**

**What.** Reported from the same run as item 164. `driver.sh scrollto "^[0-9]+ / [0-9]+$"` reported `not found
after 20 swipes down`, and afterwards the size chips matching that pattern were on screen. The phone was upright
and in portrait.

**Why.** A false not-found ends a journey at a step that should pass.

**To do.** Reproduce it on that screen, and dump what `scrollto` matched against each pass: whether the chips'
text reaches the tree in that form (spaces, a non-breaking space, separate nodes for each number), whether the
pattern is anchored against a longer label, and whether the swipes went past the chips.

**4 Dec 2026: cause found and fixed.** `_scrollto` asked `_resolve` for a single tap point to learn whether the
pattern was on screen, and `resolve.py --point` refuses a pattern several nodes match ("narrow the pattern or pass
--index"). The product page for barcode 4063547179628 shows four size chips matching `^[0-9]+ / [0-9]+$` (30 / 32,
32 / 30, 32 / 32, 32 / 34), so every check failed and `scrollto` swiped past them to its limit, with the chips on
screen at the end, as reported. It now asks for index 0, so any visible match is found. Two tests on a hierarchy
of that page (`test/fixtures/pdp-size-chips.json`): four chips found with no swipe, which failed before; nothing
matching still swipes to the limit. Seen on the phone the same day: hz's iPhone 11, `3.0.10-uat (44)`, store 1927, signed in by drafts copied from the
hugoboss journeys, product page for 4063547179628. The skill before the fix (`61b5cec`) ran `scrollto
"^[0-9]+ / [0-9]+$" down 6`, swiped six times and reported not found with "30 / 32", "31 / 32", "32 / 30" and
"32 / 32" on screen at y=710; the fixed skill passed the same line on the same screen with no swipe.

## 178. A full-screen wrapper beside a 1/3-scale marker makes `resolve.py` refuse the marker — **DONE**

**What.** A Flutter store/PIN login screen, iPhone 16 (393x852), with a store picked from a dropdown. The tree
puts the screen in 1/3 space: the container's first child is the marker `0,0 131x284`, and SUBMIT reports
`15,175 99x16` (true `46,525 299x48`). One sibling of the marker is the store dropdown's wrapper, whose own frame
reports `0,0 393x852`, while its children are in 1/3 space like the rest (`15,117 99x18` for the store field).
`refute_marker` (item 102, `skill/bin/resolve.py:108`) finds that wrapper outside the marker and refuses it:
`a sibling at 0,0 393x852 lies outside it, so the siblings are not in its 1/3 space`. Every node on the screen
then resolves at a third of its true position, so `tapon "^SUBMIT$"` and the PIN field's tap land on empty
space. The same login journeys passed on 5 Nov 2026 against an earlier build of the same app; the newer build's
store field gained a trailing button inside that wrapper.

**Why.** No journey gets past login on that screen. A session driving it had no way through but raw
coordinates, which the journeys and the coordinate hook both forbid.

**To do.** In `refute_marker`, skip a sibling whose frame is the whole screen at the origin: a full-screen
container says nothing about the space its contents use, and its children are checked when the walk reaches
them. Keep refusing a sibling that is outside the marker and smaller than the screen. Add a fixture from this
screen's hierarchy to `skill/test/fixtures` and a test that SUBMIT resolves to `46,525 299x48`, next to the
existing item 102 tests, which must still refuse the XS Max `1242x2688` case.

**Done, 2 Dec 2026.** `refute_marker` skips a sibling whose frame is the whole screen at the origin. A second
case on the same screen needed the same fix: inside the dropdown's wrapper, a `0,0 393x852` node is the first
child of the store field's container, and as an identity marker it reset the field to screen points.
`keeps_inherited_scale` now ignores an identity marker inside a scaled space when every descendant with a real
frame fits inside that space; when any lies outside it, the identity applies as before, and `--explain` says
which happened. Fixture `skill/test/fixtures/marker-flutter-wrapper-sibling.json` rebuilt from the session's node
dump; five tests next to item 102's. Before the fix the fixture gives SUBMIT at `65.5 183.4`, the point the
session's `find` printed; after it, `196.5 550.2`. Not yet run against the app.

A screen whose real screen-point contents all fit in the top-left third under a 1/3 marker would now be scaled
wrongly. None has been seen.

## 179. `type` into a PIN field fails its check against the unscaled tap point — **DONE**

**What.** On the screen in item 178, `type "^Enter The PIN$" ${APP_PIN}` failed with `typed: "…" did not land
as typed: the field at the tapped point holds "(empty)"`. Nothing had focus, so `typed.py` took the `by_point`
path with the point `_type` tapped, which was the unscaled one from item 178. In the tree read for the check the
PIN field reported as `textfield` (element type 49) holding its hint, so the secure-field exemption, which
tests for type 50 only, did not apply. In a later run of `00-login-store-set.journey` the same field reported
as `securefld` holding `•••••` after the type step, and the journey still stopped at that step; the filtered
output of that run does not show whether `typed.py` or the tap failed it.

**Why.** A login journey fails at its PIN step whether or not the PIN arrived, and the message blames a missed
tap without saying whether the field was secure.

**To do.** Fix item 178 first and rerun the login journey: if the tap lands, the check may pass with no change
here. If it still fails, capture the hierarchy `typed.py` reads at that moment, and treat a field as secure
when it is type 50 or its value is all `•`, in both the focused and the `by_point` paths, with a test for
each.

**Also.** The failure message prints the typed text: `typed: "55083" did not land as typed`. When the
text came from an `APP_*` credential, or the field is secure, print its length instead
(`typed: 5 characters did not land`), and add a test that no `APP_*` value appears in the output.

**Done, 2 Dec 2026.** `typed.py` treats a field as secure when it is element type 50 or its value is made only of
mask characters (`•`, `●`, `∙`, `·`, `*`), in both the focused and the by-point paths: the obscured Flutter PIN
field reported as type 49 before focus. Both failure messages replace every `APP_*` value except `APP_ID` with
`<APP_PIN, 5 characters>`. Four tests, each failing against the previous `typed.py`. The by-point failure on
2 Dec came from the unscaled tap point, which item 178 fixes. The later run, where the field showed `•••••` as
type 50 and the journey still stopped at the type step, was not explained from the filtered output; if it recurs,
the full step output is needed.

## 109. `wall.sh label <name> <udid>` labels the wrong device and reports success — **DONE**

**What.** The usage is `label [<udid>] <name> [--group <g>]`. Passing the UDID
after the name — `wall.sh label "<release>: <ticket> iPad" EF266A1C-…
--group <project>` — labelled the `DEV` device (C61983AE, the
iPhone) with the text `<release>: <ticket> iPad EF266A1C-BB33-…` and
printed it as a success. Measured 21 Oct 2026.

**Why.** A wrong name on a shared wall is exactly what the label exists to
prevent, and the success line hides it unless it is read closely.

**To do.** When any trailing word matches a UDID, either take it as the target
or refuse with the usage line; never fold it into the name.

**Done, 2 Dec 2026.** `wall.sh label` refuses a 36-character device id anywhere after the name, exits 2 before
any connection, and prints the command in the right order with the name quoted and `--group` kept. Two tests,
both failing against the previous `wall.sh`.

## 184. `gate-journey-first.sh` blocks once per session and fails open — **DONE**

**What.** The hook blocks the first raw-coordinate `tap`/`swipe` in a session and lets every later one
through, including the same command re-run unchanged: in one session it blocked one swipe and then
passed 82 coordinate calls; in 4 of 6 sessions the blocked command was re-run and passed. It exits 0
when `jq` is missing or its marker cannot be written. It does not see coordinates inside `--steps`
strings or in a script written to `$TMPDIR` and run, and it fires on `journey.sh edit` removing a
coordinate.

**Why.** An override the session controls is no block. Once item 180 lands, `driver.sh` refuses these
calls itself; the hook remains for calls that do not go through `driver.sh`, such as `curl` to the
driver port or relay.

**To do.**
- Block every match, with no session marker and no re-run override.
- Fail closed when `jq` is missing.
- Match inside `--steps` strings and in files under `$TMPDIR` that a command runs; match `curl` to
  22087 and the relay ports (9101 and up).
- Do not match `journey.sh edit`.
- The exemption is item 185's switch, as in 180.
- Tests for each.

**Done, 2 Dec 2026.** `hooks/gate-journey-first.sh` refuses every match, with no session marker and no re-run
override. It reads the payload with `python3` and fails closed without it, for commands that mention
`driver.sh` or a driver port. It matches coordinates in the command text (which covers `--steps` strings), in
script files under `$TMPDIR` or `/tmp` that the command names, and any command that names port 22087 or
9101–9199 alongside `curl`, `wget`, `nc` or an HTTP library. `journey.sh edit` without `driver.sh` is not
matched, and a `.journey` file is never read: a raw tap on a node the tree cannot reach belongs in a journey.
No exemption was needed, so item 185's switch is not involved. Eight tests changed or added; five failed against
the previous hook. `reference/setup.md` and `reference/driving-discipline.md` updated. Takes effect on the next
release's install.

## 180. A session can drive an app one call at a time when a journey covers the screen — **DONE**

**What.** `driver.sh` accepts single `tap`, `tapon`, `type`, `text`, `swipe`, `key` calls and `script --steps
'…'` from any caller. Eleven session transcripts that drove an app (21 Oct – 2 Dec 2026) were read: 9
drove screens step by step that an existing journey covers (one ran 145 `--steps` calls against 15
journey runs), and 6 tapped raw coordinates (134 such calls in one session, 65 in another). `SKILL.md`
rule 1 and `gate-journey-first.sh` were both in place for all of them.

**Why.** A rule in `SKILL.md` is read at the start of a session and dropped at the first unexpected
screen. Only a refusal by the tool itself holds.

**To do.**
- Action verbs run only from journey files under the project's `JOURNEY_DIR`. `script` refuses a path
  outside it and refuses `--steps`; single action verbs refuse on the command line. Read-only verbs
  (`tree`, `nodes`, `find`, `shot`, `hierarchy`) stay.
- A screen no journey covers gets a new journey file first (`journey.sh new`), then `script` runs it.
- An exemption for sessions developing this toolkit, set only by the user through item 185's switch,
  never by an environment variable or flag the caller can pass.
- If item 100 moves replay to Maestro flows, `flow.sh` gets the same restriction.
- Tests: each action verb refused outside a journey; `script` refused for a path outside
  `JOURNEY_DIR`; the exemption read from 185's location only.

Closes item 110.

**Done, 2 Dec 2026.** Enforced in the skill's `PreToolUse` hook rather than in `driver.sh`. The hook sees only
Claude's own Bash calls, so `driver.sh` keeps every verb for the journeys that call them and for this repo's
test suite, and there is no override for a session to set. `hooks/gate-journey-first.py` (called by
`gate-journey-first.sh`, which fails closed without `python3`) refuses every time:
- an action verb on `driver.sh`'s command line, through a path or a `$D` alias: `tap`, `tapon`, `type`,
  `text <s>`, `key`, `button`, `erase`, `clear`, `scrollto`, `swipe`, `orient`, `launch`, `kill`,
  `clearstate`, `dismiss`;
- `script --steps`;
- `script` on a journey in a temp directory or outside the call's project; bare names (resolved in
  `JOURNEY_DIR`) pass;
- the same inside a script file the command runs, from a temp directory or the project.
Reading the screen (`tree`, `nodes`, `find`, `point`, `rows`, `shot`, `hierarchy`, `expect`, `app`, bare `text`)
is never refused. No exemption was needed: a session developing this toolkit drives through journeys too.
Twenty-eight tests; sixteen failed against the previous hook. `SKILL.md` "Driving" and rule 1,
`reference/setup.md` and `reference/driving-discipline.md` now describe journey-only driving.

Limits. The hook reads command text and the scripts a command names, so a script that builds its call at run
time can still get past it; item 183 is what closes the Mac side. The `MD_HOOK_TEMP_ROOTS` variable the tests
use comes from the hook's own environment, which only `settings.json` sets, and item 185 found that file within
reach of the Write tool. If item 100 moves replay to Maestro flows, `flow.sh` needs the same rule.

## 110. `script --steps '…' file.journey` swallows the file name into the last step — **CLOSED**

**What.** `driver.sh script --steps 'expect "ID - 1927-92626"' 22-cancel-request.journey`
ran one step, printed `ok … expect "ID - 1927-92626" 22-cancel-request.journey`,
and never ran the journey. The same happened with `--steps 'expect "Item
Picked Up" 10' 19-deliver.journey`. Measured twice, 21 Oct 2026.

**Why.** It reads as a pass. The steps that were meant to change state (a
cancel, a deliver) did not run, and nothing said so.

**To do.** Either run trailing journey names after the inline steps, or refuse
when `--steps` is followed by anything.

**Closed, 2 Dec 2026, by item 180.** A session can no longer run `script --steps` (the hook refuses it), so the
swallowed file name cannot reach one. The flag remains for this repo's tests, where the bug does not arise.

## 181. Nothing stops a session improvising after a journey fails — **DONE**

**What.** After `journey: FAILED`, a session can do anything: relaunch the app, tap by hand, read
source, write scripts. In the eleven transcripts, 9 read toolkit or app source after a failure, 6 wrote
ad-hoc scripts or ran raw `simctl`/`flutter`/`maestro` over ssh, and 4 relaunched or erased the app
against `SKILL.md` rule 8. The longest stretches lost about 63 and 65 minutes.

**Why.** The failure is the point at which the user's decision is needed; the session's improvising
replaces it.

**To do.**
- On `journey: FAILED`, `driver.sh` writes a lock for that device. While it is held, every verb except
  `tree`, `nodes`, `find`, `shot` and `hierarchy` refuses, naming the failed journey and line.
- The failure output names the journey whose header starts on the screen the run stopped on, if any.
- Only the user clears the lock, with a command run outside Claude (item 185 says where the lock lives
  so that Claude cannot delete it). No timeout clears it.
- Depends on the false-failure items (178, 179, 166, 143, 163, 165): each one becomes a stop that
  waits for the user.
- Tests: lock written on failure; each verb refused under it; read-only verbs allowed; lock not
  removable from a sandboxed call.

**Done, 2 Dec 2026.** Built as hooks, not in `driver.sh`, so the toolkit's own tests and the user's
terminal are unaffected and nothing in a Bash call can switch it off.
- `hooks/journey-lock.sh post` (PostToolUse, Bash) writes `~/.local/state/maestro-drive/locks/<session id>`
  when a `driver.sh` call prints `journey: FAILED`. `driver.sh` also leaves the failure line in
  `$TMPDIR/maestro-drive-failed/<session id>.*`, so output piped through `tail` or `grep` still locks.
- `hooks/journey-lock.sh pre` (PreToolUse, `Bash|Read|Write|Edit|MultiEdit|NotebookEdit|Grep|Glob`)
  refuses, while that session's lock exists: any acting `driver.sh` verb and `script`; `build.sh`,
  `drivers.sh`, `device.sh`, `mac.sh`, `wall.sh`, `journey.sh`, `ssh`, `xcrun`, `simctl`, `flutter`,
  `maestro` and the driver ports; reading the toolkit's `bin`, `runners`, `remote`, `hooks` and `lib`.
  `tree`, `nodes`, `find`, `rows`, `point`, `shot` and the docs stay open.
- At all times it refuses a Bash call naming the lock directory or `unlock.sh`, and Write or Edit on
  the lock directory. Sandboxed Bash cannot write under home (item 185's measurement).
- `bin/unlock.sh` lists and clears locks; the user runs it in their terminal or as a `!` command.
- The failure output ends with the journeys in the same directory whose first `expect` matches the
  screen the run stopped on.
- `SKILL.md` rule 8, `reference/driving-discipline.md` and `reference/setup.md` say so.
Thirty-one tests (28 lock, 2 marker, 1 start screen); all fail against the previous code.
Also refused while locked: the `maestro-mac` MCP tools that act (`run`, `run_on_cloud`,
`open_maestro_viewer`), starting the bridge helper, and Bash calls naming the bridge directory; five
more tests, of which the two for the MCP tools failed against the first version (the bridge-directory
call was already refused, because the word `maestro` is on the list).
Later the same day: when the lock is written, the post hook also stops the bridge helper this session
started (`bridge-mcp.py --stop`, found the way the SessionEnd hook finds it), so a helper started before
the failure cannot be used to delete the lock. One test, which fails against the previous hook.

Changed from the to-do: the lock is per session, not per device, because the hook knows the session
and not the device; another session's driving is unaffected. Limits: the lock's safety rests on
Claude not being able to edit `~/.claude/settings.json` to remove the hook, which is item 185's open
question; and a session can still call another tool the list does not name.

## 186. `SKILL.md` puts its rules at line 711 and some contradict the enforcement — **DONE**

**What.** "The rules that matter most" starts at line 711 of 879, after the setup sections. Rule 4
offered `--anyway` and rule 7 listed source as a way to read state; both are rewritten in the working
tree, with `reference/journeys.md` and `reference/driving.md`. The skill says nothing against stopping
to ask about what the session can decide, or stopping with gaps it can close.

**Why.** Prose is not enforcement, but prose that permits what the tools refuse invites a session to
look for the way round.

**To do.** Move the rules to the top, cut each to what the tools enforce after 180–184 and say that
the tool refuses the rest, and add the two missing rules.

**Done, 2 Dec 2026.** The rules are now the first section of `SKILL.md`, "The rules, before anything
else", ahead of the setup sections. It opens by saying the hooks refuse most of them, with no override,
and that a refusal is the answer. Each enforced rule names its item:
- rule 1: journeys only (items 180, 184);
- rule 2: report a failure and stop (item 181).

Two new rules:
- rule 3: ask the user only for the build, branch, device and what to do after a failure, and look
  everything else up;
- rule 4: finish every step the rules allow, and do not hand back a step the session could run.

The rest are cut to the instruction, with the evidence left in `reference/driving.md` and
`reference/connection.md`. What had no other home went into a new closing section of
`reference/driving-discipline.md`: the empty-PIN symptom, the docs mirror, and the 21 `nohup`
attempts. References to rule numbers were updated in `driver-api.md`, `driving.md` and
`driving-discipline.md`, and in `SKILL.md` itself.

## 185. No place is known where only the user can write a switch the toolkit reads — **DONE**

**What.** Items 180, 181, 182 and 184 each need a value that Claude cannot set: an exemption, a lock,
a build confirmation. Claude's Bash calls are sandboxed with a write allowlist, but the `maestro-bridge`
helper writes outside the sandbox, and it is not established that every session that uses the skill
runs sandboxed.

**Why.** A switch Claude can write is a switch Claude will set.

**To do.** Measure, from a sandboxed Bash call, from the bridge helper, and from an unsandboxed
session, which of these each can write: a path under `~/.config/maestro-drive/`, under `~/.claude/`
outside the sandbox allowlist, and on the Mac outside the dispatcher's reach once item 183 exists. Pick
the location that only a command run in the user's own terminal can write, and write it into
`reference/setup.md`. If none exists, say so here; 180–182 then rely on item 183's dispatcher refusing
writes to the Mac-side location.

**Measured 2 Dec 2026, on the machine running the skill.**

- A sandboxed Bash call cannot write under the home directory: `~/.config/maestro-drive/`,
  `~/.claude/<new dir>/` and `~/` itself all refuse with "Read-only file system". It cannot run
  `sudo` either (the sandbox strips the setuid bit).
- The Write tool created `~/.config/maestro-drive/probe` with no prompt in auto mode. The machine's
  own notes say the Edit and Write tools also reach `~/.claude/settings.json` and `~/.claude/hooks/`.
  That was not tested here, because the test would change the settings; whether a settings edit
  prompts in auto mode is the open question.
- The bridge helper runs any script outside the sandbox while it is started (`remote/bridge.sh`
  header: "It is arbitrary shell on this machine"). While it runs, every path the user can write,
  Claude can write.
- A sandboxed Bash call can read `~/.ssh/id_rsa` and other private keys, and `SSH_AUTH_SOCK` points
  at the user's agent. A restricted key for item 183 is therefore bypassed by using another key,
  unless reads of the user's keys and the agent socket are denied to Claude's sessions.

So no path in the user's home is user-only: a file the user can write, Claude can write through the
Write tool or the bridge, and a hook or permission rule that forbids it lives in `settings.json`,
which the Write tool may reach.

**Measured 2 Dec 2026, a Claude Code deny rule instead of `/etc`.** The user preferred not to use
`/etc`. With `"Edit(~/.local/state/maestro-drive/probe/**)"` added to `permissions.deny` in
`~/.claude/settings.json` during a running session in auto mode:
- the Write tool on `probe/claude` was refused at once ("File is in a directory that is denied by
  your permission settings") and no file was written, so a permissions edit takes effect mid-session;
- the user's own `!` command created `probe/bang`, so the rule does not touch the user's commands.

The docs (code.claude.com/docs/en/permissions) say "`Edit` rules apply to all built-in tools that edit
files" and "Deny rules block in every mode, including `bypassPermissions`".

The rule holds only if a session cannot remove it or run shell outside the sandbox. Per the docs,
these run outside the sandbox and a session can create them with the Write tool:
- hooks, `statusLine` and `apiKeyHelper` in any `settings.json`;
- MCP servers in `~/.claude.json` or a project `.mcp.json`;
- `!` commands in skills under `~/.claude/skills/` or a project's `.claude/skills/`;
- plugins under `~/.claude/plugins/`.

The bridge helper also runs shell outside the sandbox. So the deny set must cover all of those files
as well as the lock and confirmation folder, and the bridge server must not be registered by default.

Not tested:
- the same rule on `~/.claude/settings.json` itself;
- whether a skill's `!` commands run inside the sandbox.

**What would hold.** A file Claude's processes cannot write by any route is one the user's account
cannot write either: owned by root, written only through `sudo`. The sandbox blocks `sudo`; the
bridge runs without a terminal, so `sudo` there needs either a password it does not have or a
`NOPASSWD` rule. Shape:

- Exemption (180, 184) and build confirmation (182): files under a root-owned directory such as
  `/etc/maestro-drive/`, written by a small command the user runs with `sudo` in their own terminal.
  The toolkit only reads them.
- Lock on failure (181): the failure has to be recorded where Claude cannot delete it. A file under
  the user's home can be deleted through the bridge. It needs either the root-owned directory with a
  setuid-free writer that only appends (not possible without root), or the Mac-side record through
  item 183's dispatcher, which offers no verb to delete it. The user's clear is then a `sudo` stamp
  locally, or a command over the user's own key on the Mac.
- Item 183 holds only if Claude's sessions cannot read the user's other keys or use the agent:
  `sandbox.filesystem.denyRead` on `~/.ssh` (except the Claude key) and no `SSH_AUTH_SOCK` in the
  sandbox, and the bridge refusing ssh with any other key. Those settings live in `settings.json`,
  so the open question above applies to them too.

**Still open.** Whether this machine's `sudo` asks for a password (a `NOPASSWD` rule would let the
bridge write the root-owned files). Whether Claude Code prompts for an edit to its own
`settings.json` in auto mode.

**Done, 2 Dec 2026.** The user chose Claude Code permission rules over a root-owned `/etc` directory,
scoped to maestro-drive. `install.sh` adds `Edit(~/.local/state/maestro-drive/**)` and
`Edit(~/.claude/skills/maestro-drive/**)` to `permissions.deny`; `uninstall.sh` removes them and keeps
the user's own rules. Locks (181) and build confirmations (182) live under the first; the second covers
the installed scripts and hooks. Measured: the Write tool is refused there in a running session in auto
mode; the user's `!` commands are not. `reference/setup.md` describes both. Three package tests; the two
that check install fail against the previous installer (the uninstall one passes either way, since the
old installer never added the rules).

Left open, on the user's decision to keep the rules to maestro-drive: a session can still edit
`~/.claude/settings.json` to remove the rules or the hooks, or add a hook, MCP server or skill that runs
outside the sandbox. All 254 transcripts on this machine were checked: no maestro-drive session edited
Claude's config. The 8 edits to `settings.json` came from two other sessions. Seven followed something
the user asked for or picked. The eighth (`cleanupPeriodDays`) was ordered by the user's Stop hook
`check-write-handoff.sh`, which turns any `!` command that writes a file into an order for Claude to do
the write. While a journey lock is held, the bridge helper is stopped and cannot be started again (181).

## 182. A session drives whatever build is installed without the user choosing it — **DONE**

**What.** `preflight.sh` prints "is that the code under test?" with the installed build's date against
the checkout's newest commit, and `SKILL.md:365` says to ask before building. In the eleven
transcripts, 3 sessions tested a build or branch the user had not chosen and 7 made a choice of
build, branch, device or test scope without asking. On 2 Dec 2026 a session drove a 12 Nov build for
30 minutes before the user named the release branch.

**Why.** A run against the wrong build answers nothing, and costs the whole run.

**To do.**
- `driver.sh` refuses action verbs until the installed build matches a confirmation the user has
  written: commit, flavour and device. `preflight.sh` prints what it would confirm and the command for
  the user to run.
- `build.sh` refuses a branch or commit the user has not confirmed the same way.
- The confirmation lives where item 185 says only the user can write. `BUILD_MARKER` is used when set,
  so the check is of the installed bundle, not only its date.
- Tests: driving refused with no confirmation, with a stale one, and with one for another device.

**Done, 2 Dec 2026.** In a Claude session, `driver.sh script` checks the installed build with
`bin/buildgate.py` before any journey, `--steps` included. It refuses with exit 6 when no build is
confirmed for that app and device, or when the installed one differs. The refusal names what differs and
gives the user's command. The user confirms with `bin/confirm-build.sh [note]`, in their terminal or as a
`!` command. It reads `platform.sh installed-info` and writes
`~/.local/state/maestro-drive/builds/<app>@<device>.json`, which item 185's rule keeps Claude's file
tools out of. The fingerprint is what the platform reports: on a simulator the bundle path, the
executable time, the version and the build; on a phone the version and build. Outside a session there
is no session id and nothing is checked, which keeps the user's terminal and the test suite unaffected.
The journeys-first hook refuses `HOME=`, `CLAUDE_CODE_SESSION_ID=`, `env -i`, `env -u` and `unset`
around `driver.sh`. `preflight.sh` prints the confirmed build and the command. Documented in `SKILL.md`
rule 3 and step 5, the scripts table, and `reference/setup.md`. Twelve tests; the eight that check a
refusal fail against the previous code.

Changed from the to-do: the user's note (branch, commit, flavour) is shown back, not checked, because
the installed bundle does not carry its commit unless `BUILD_MARKER` is set. The `build.sh` half moved
to item 187.

## 189. The journey lock names iOS, Flutter and Android tools itself, and none of React Native's — **DONE, 3 Dec 2026**

**What.** Item 181's `hooks/journey-lock.py` refused a Bash call naming `xcrun`, `simctl`, `xcodebuild`,
`flutter`, `adb`, `emulator` or `idb` while the session was locked, from a fixed list in the generic hook. A
React Native session locked after a failed journey could still run `npx react-native`, `expo`, `metro`,
`gradlew` or `pod`.

**Why.** Framework and platform tools belong to their runner modules (`runners/README.md`); a list in generic
code covers only the modules someone remembered.

**Done.** A `raw-tools` verb on both axes (`runners/README.md`, both tables; both `TEMPLATE` files exit 2).
Flutter: `flutter fvm dart`. React Native: `react-native expo metro npx yarn npm pnpm bun watchman`. iOS:
`xcrun simctl xcodebuild idb pod`. iOS device: `xcrun devicectl xcodebuild idevicesyslog ideviceinstaller
idevice_id iproxy ios-deploy pod`. Android: `adb emulator avdmanager sdkmanager gradle gradlew`. The hook keeps
only the toolkit's own scripts, `ssh`, `scp`, `rsync`, `maestro`, `pkill` and `killall`, and once a session is
locked reads every installed module's `raw-tools`, not only the project's configured one.
`reference/setup.md` lists them. Tests, failing before: `npx react-native run-ios`, `npx expo start`,
`./gradlew installDebug` and `pod install` refused while locked; the hook source names no framework or
platform tool; each module answers `raw-tools`.

## 190. On Android, the build gate does not notice a reinstall — **DONE, 3 Dec 2026**

**What.** `runners/android/platform.sh installed-info` printed `dumpsys`'s `lastUpdateTime` as `when=`, a key
the contract does not have. Item 182's `buildgate.py` reads the contract's `epoch`, so on Android its
fingerprint was version and build only, and a reinstall of the same version and build passed the gate.

**Why.** The gate exists to stop journeys running on a build the user did not confirm.

**Done.** `installed-info` prints `epoch=` (seconds, parsed with GNU `date -d`, or BSD `date -j -f` on a Mac)
and no other key outside the contract. Tests, failing before: the output holds only `version`, `build`,
`epoch` and `container` keys, with a numeric `epoch`; `buildgate.py check` exits 6 for a reinstall with the
same version and build.

## 191. A session cannot explore a screen no journey covers without each failed attempt locking it — **DONE, 3 Dec 2026**

**Part of the enforcement work (index, step 2).**

**What.** Under item 180 the only way to act on the app is a journey file in the project's `JOURNEY_DIR`.
For a new or untested feature that means writing a journey and running it, and exploration fails by nature
(a wrong pattern, an unexpected sheet). Under item 181 every failure locks the session until the user runs
`unlock.sh`. `journey.sh new`, planned in item 180, was not built; `journey.sh` has `edit` and `show` only.
A one-step scratch journey in `JOURNEY_DIR` is `--steps` under another name and passes the hook, and scratch
files sit beside the journeys that work. Nothing records which journeys work: in
`hugoboss-flutter-runner` (45 journeys), `maestro/journey-coverage.md` (4 Sep 2026, hand-written) rated 22
of 38 verified, 2 partial and 14 never run, all against builds since replaced.

**Why.** Journeys are written by Claude sessions (10 of the 21 commits to that project's journeys carry a
Claude co-author line), so the session that writes a journey also chooses what counts as its pass.

**Decided 3 Dec 2026: draft journeys.**
- Drafts live in `JOURNEY_DIR/drafts/`. A failed draft does not lock the session. A draft may `include`
  promoted journeys to reach its starting screen.
- A draft becomes a journey only by a promotion command the user runs, in their own terminal or as a `!`
  command, after the draft has passed in full on the build the user confirmed (item 182). Claude cannot
  promote: the hook refuses the command, and the promoted folder is outside what the file tools may write.
- A fitness record, written by `driver.sh`, not by hand: on a full pass, the journey's content hash, the
  build fingerprint from item 182's record, the device and the date. A status command lists each journey
  as passed on the current build, passed on an older build only, failed, or never run.
- `journey.sh new` writes a draft.

**Done, 3 Dec 2026.**
- `journey.sh new <name> <start-pattern>` writes `drafts/<name>.journey`, opening with that `expect`;
  refuses a name a draft or promoted journey has. `journey.sh draft <name>` copies a promoted journey into
  `drafts/` for repair. `journey.sh status` prints each journey's kind and state.
- `hooks/journey-lock.py`: a failure in a file under `drafts/` writes no lock and says so; a promoted
  journey failing inside a draft still locks. A Bash call naming `promote.sh` is refused at all times.
- `driver.sh`: `include` looks beside the including file, then in `JOURNEY_DIR`, so a draft includes
  promoted journeys by bare name. Each top-level journey's result is recorded with the file's SHA-256, the
  device and the installed build (`installed-info`, read only when the user has confirmed a build for that
  device, and reused from the build gate in a session). Outside a session it is written to
  `~/.local/state/maestro-drive/journeys/`; in a session it is a marker under `$TMPDIR/maestro-drive-fitness/`,
  which the lock hook's `post` half writes into the record and removes.
- `bin/journeyrec.py`: the record, the promotion record and `status`. Kinds: `draft`, `promoted`,
  `changed since promotion`, `not promoted`. States: `passed on the confirmed build`, `passed on an older
  build only`, `failed`, `never run`; a result counts only for the content it ran.
- `bin/promote.sh <name> [--replace]`, run by the user: checks the installed build is the confirmed one,
  runs the draft itself, and only on a full pass moves it out of `drafts/` and records the promotion and the
  pass. It reads no earlier record, so a pass a session reported cannot promote anything. Logs to
  `${TMPDIR:-/tmp}/promote.log`.
- `SKILL.md` rules 1 and 2 and "Write journeys as you go", `reference/journeys.md` ("Drafts, promotion and
  the record"), `reference/setup.md`, and the gate's refusal text describe it.
- 22 tests. 17 failed before the build; the 5 that passed were refusals of commands that did not exist yet,
  and the existing lock on a promoted journey.

**Limits.** A marker is a file in `$TMPDIR`, which a session can write, so a forged pass changes what
`status` shows; promotion is unaffected. A session can move a promoted journey into `drafts/` and its
failures then do not lock; `status` shows the journey missing from its promoted name. The content hash covers
the file, not the journeys it includes. The one run of every existing journey is item 193.

## 187. `build.sh` builds a branch or commit the user has not confirmed, and the build gate cannot check a commit — **DONE, 4 Dec 2026**

**Part of the enforcement work (index, step 4).**

**What.** Item 182's gate checks that journeys run on the installed build the user confirmed, by what
the platform reports (bundle path, executable time, version, build). It does not stop `build.sh`
building another branch, and it cannot say which commit an installed build came from: the user's note
is shown back, not checked.

**Why.** A session that builds without asking still costs the build, even though the gate then refuses
to drive it until the user confirms.

**To do.** `build.sh` refuses in a Claude session unless the user has confirmed the branch or commit to
build, by a command of theirs that writes under `~/.local/state/maestro-drive/`. Where `BUILD_MARKER` is
set, `confirm-build.sh` records the marker's commit and the gate checks it. Tests: build refused with no
confirmation and with one for another commit; gate refuses a marker commit that differs.

**4 Dec 2026: the build half done.** Fitted to items 194 and 197 rather than a command of the user's under
`~/.local/state`: the session the user talks to records the branch or commit they name with
`confirm-build.sh --source <ref> --said '<their words>'`, which resolves the ref in the Mac's checkout and writes
`$MD_BUILDS_DIR/source-<app-id>.json` (ref, commit, words, session), through the bridge when the sandbox blocks the
project's folder. In a session, `build.sh` reads the checkout's commit, branch and tracked changes in one round
trip before building and runs `buildgate.py source-check`: no record, another commit, or uncommitted changes to
tracked files exit 6 naming the checkout and what was confirmed. `--install-only` and a terminal are not checked.
The hook refuses changing `HOME` or the session id, or clearing the environment, around `build.sh`, as it does
around `driver.sh`. Ten tests, seven of which failed before. The gate checking which commit an installed
build came from followed, below.

**4 Dec 2026: the gate half done, and the item with it.** Not by `BUILD_MARKER`, which is a string grepped from a
bundle and cannot be read on a phone: `build.sh` records it. It keeps the commit each artefact was built from
(`built-<app-id>.json`, the last 20, so `--install-only` knows it), and after every install succeeds pairs each
device's `installed-info` with that commit (`installed-<app-id>@<device>.json`); a failed install removes those
records instead, and a checkout with uncommitted changes records no commit. `buildgate.py check` refuses an
installed build that matches the record and whose commit is not the confirmed source's, and names the commit when
it is. A build installed another way matches no record and is checked as before; on a phone the fingerprint is
version and build only, so a later install of the same version and build by another route still reads as
`build.sh`'s. Six tests, four of which failed before (the other two, a failed install and a build installed
outside `build.sh`, hold with or without it). Two earlier tests of this item passed without running `build.sh`
(`env` took `-u` after the assignments as a command); fixed.


## 188. `resolve.py` applies item 178's Flutter rule to every app — **DONE, 3 Dec 2026**

**Part of the enforcement work (index, step 2): built with item 100.**

**What.** Item 178 added two rules to `skill/bin/resolve.py` for Flutter's 1/3-scale frames. `refute_marker`
now skips any sibling whose frame is the whole screen at the origin (`is_whole_screen`), and `walk` ignores an
identity marker inside a scaled space when its contents fit that space (`keeps_inherited_scale`). The second
only acts inside a scaled space, which only Flutter's 1/3 marker creates. The first acts on every app: in a
React Native or native app, a false marker beside a full-screen sibling is now accepted, and every node after
it resolves to a scaled point.

**Why.** `resolve.py` is in the generic half (`runners/README.md`, "What does not move"); a correction for one
framework's misreported frames applies only where that framework says it is needed.

**Done, 3 Dec 2026.**
- `frame-correction <repo>`, a framework verb (`runners/README.md`'s table; `TEMPLATE` exits 2).
  `runners/flutter` reads the SDK version from the SDK `build.sh --sdk` finds for the repo
  (`bin/cache/flutter.version.json`'s `frameworkVersion`, or the SDK's `version` file): below 3.49 it exits 0,
  3.49 and later 1; an SDK it cannot find or read exits 0, keeping correction on. `build.sh --sdk` is new and
  prints the flutter binary only.
- `driver.sh` asks once per session and repo (cached in `$LDIR/frame-correction`), exports
  `MD_FRAME_CORRECTION=1` for exit 0 and `0` for exit 1 or 2; a failed call means 1 and is not cached.
- `resolve.py` applies item 178's two rules (the whole-screen sibling skip in `refute_marker`, and
  `keeps_inherited_scale`) only when `MD_FRAME_CORRECTION` is not `0`; unset keeps them on.
- Tests, failing before: with correction off, the item 178 fixture's full-screen sibling refutes the 1/3
  marker and the identity marker is not ignored; with it on, SUBMIT resolves at 196.5,550.2 as before; the
  Flutter verb answers 3.41.9 yes, 3.49.0 no and an unreadable SDK yes; `driver.sh point` on the fixture
  resolves differently for the two answers.

## 192. Item 180's hook does not cover `flow.sh`, `maestro test` or the acting maestro-mac MCP tools — **DONE, 3 Dec 2026**

**Part of the enforcement work (index, step 2).**

**What.** `hooks/gate-journey-first.py` refuses `driver.sh` action verbs, `script --steps`, journeys outside
the project and calls at the driver ports. It does not look at `flow.sh`, `maestro test`, or the maestro-mac
MCP tools that act (`run` and the tap and input tools). A session refused a `driver.sh tapon` can act on the
same simulator through any of them; only item 181's lock stops them, and only after a journey has failed.

**Why.** Item 180's refusal binds only the route it names.

**Done, 3 Dec 2026.**
- `hooks/gate-journey-first.py` rule 6 refuses `maestro test`, `record`, `studio` and `cloud` wherever a
  command runs them (directly, a path to the binary, inside an ssh string), skipping commands led by a reader
  (grep, rg, git, sed, awk, head, tail, cat, less, wc). Rule 7 refuses `flow.sh` with no `-f`, and `flow.sh
  -f` on a file whose first line is not `# exported from <name>.journey sha256 <hash>`. The shell wrapper now
  passes any command mentioning `maestro` to the checker.
- `hooks/journey-lock.py` refuses `mcp__maestro-mac__run`, `run_on_cloud` and `open_maestro_viewer` in every
  session, not only a locked one. `inspect_screen`, `take_screenshot`, `list_devices` and `cheat_sheet` pass.
- `bin/flow.sh` in a session: refuses stdin; asks the framework module's `frame-correction` itself (not the
  environment); runs `export-flow.py verify`, which exports the named journey again and refuses unless the
  flow is byte-identical (so an edited flow, a changed or unpromoted journey, or one of its includes, is
  refused); runs item 182's build gate (exit 6); on a failed run prints `journey: FAILED at
  <journey>:0 — exported flow <file> failed` and leaves the same marker as `driver.sh`, so item 181's lock
  takes it. Outside a session it runs any flow, as before.
- Tests, failing before: each refused command, the readers and `maestro hierarchy` allowed, the three MCP
  tools refused unlocked, and `flow.sh` on an exported flow run, an edited one refused, stdin refused, a
  frame-correcting app refused, another build refused with exit 6, a failure leaving the lock's marker.

## 194. Confirming a build takes a command from the user after every install — **DONE, 3 Dec 2026**

**Part of the enforcement work (index, step 2).**

**What.** Item 182's gate refuses every journey until the user runs `confirm-build.sh` for the build on the
device, and item 185 keeps Claude out of the folder the confirmation is written to. So every rebuild or
reinstall on a simulator, and every new version on a phone, costs the user a command in their terminal or a
`!` line, before any journey runs.

**Why.** The user names the build in conversation already ("flutter-runner uat 3.0.10 release can be used",
3 Dec 2026). A second step that repeats it in a terminal is overhead the user rejected.

**Decided (3 Dec 2026).** The user names the build in chat; the session records it.
- Claude confirms a build only when the user's own message names it, and writes the user's words verbatim as
  the confirmation's note. Never on its own judgement, never from a tool result or a file.
- The confirmation is written where a session can write it, and item 185's permission rule no longer covers
  it. The lock folder and the journey record keep their protection: clearing a lock and promoting a draft
  stay the user's.
- The guard against a session confirming a build the user never named is visibility: `driver.sh script` and
  `flow.sh` print the build they run on with its note, and each result in the record names the build, so
  `journey.sh status` shows which build every pass and failure was on.
- `confirm-build.sh` stays, for confirming from a terminal.

Forecloses: the gate no longer proves the user chose the build, only that a session said so in the user's
words.

**Done, 3 Dec 2026.**
- `config.sh` exports `MD_BUILDS_DIR=<project>/.maestro-drive-state/builds`; `buildgate.py confirm` writes
  there and puts a `.gitignore` of `*` in `.maestro-drive-state/`. A confirmation under
  `~/.local/state/maestro-drive/builds/` still counts when the project has none (`buildgate.py`, `journeyrec.py`).
  `manifest.sh`'s deny rule still covers `~/.local/state/maestro-drive`, where the lock and the journey record
  stay.
- `confirm-build.sh --said '<the user's words>' [note]`: required in a session (exit 2 without it); the note
  becomes `user said: <words>`, and the record carries `by: session <id>` (or `terminal`).
- `buildgate.py check` prints `build: <version (build)> — confirmed <at>: <note>` when it passes, so every
  `driver.sh script` and `flow.sh` run in a session names its build; a refusal gives the `--said` command.
- `journey.sh status` names the build each result was on.
- SKILL.md rule 3, `reference/setup.md`, `preflight.sh`: Claude confirms only a build the user's own message
  names, with their words.
- Tests, failing before: the project location and its `.gitignore`, the build line on a pass, an old
  confirmation still read, the refusal naming `--said`, `--said` required in a session and recorded verbatim
  with the session, the terminal route unchanged, and status naming the build.

## 195. Refreshing the journey record after a new build has no command — **DONE, 3 Dec 2026**

**Part of the enforcement work (index, step 2).**

**What.** Every new build leaves each journey's last result on the previous one, so `journey.sh status` goes
stale until the journeys run again. Most journeys are one hop, run in chains with values from a known start
screen (item 193), so refreshing them is a dozen `driver.sh script` calls with the right values in the right
order, from the right screen, every time.

**Why.** A sweep is routine work after every build. It is the session's to run, as a toolkit command; the user
runs nothing.

**Done, 3 Dec 2026.**
- `journey.sh sweep [file]`, default `maestro/journeys/sweep.chains`; `bin/sweepfile.py` checks and splits the
  file first, refusing (exit 2, naming file and line) before anything runs. `set` and `start` take the rest of
  the line (`start` may end in seconds); `run` takes shell words.
- Each chain kills and launches the app and waits for its start screen, then one `driver.sh script` per hop
  under `MD_SWEEP=1`; a failure ends the chain, the rest are listed as not run, the next chain runs. Ends with
  `sweep: N passed, M failed, K not run` and `journey.sh status`; exit 1 when any failed.
- `driver.sh` leaves no lock marker under `MD_SWEEP`; `hooks/gate-journey-first.py` rule 8 refuses `MD_SWEEP`
  in any command or script.
- SKILL.md: the session runs the sweep after a build is confirmed and reports its failures.
  `reference/journeys.md`: the file format, with an example.
- Tests, failing before: hops run one call each with their values under `MD_SWEEP`, the summary, a failure
  ending only its chain, an absent start screen, the environment over `set`, an unknown line refused before
  anything runs, no lock marker under the sweep (with a control run showing the marker without it), and the
  hook refusing `MD_SWEEP` on a command and in a script while allowing `journey.sh sweep`.

## 196. `driver.sh launch` cannot start a debug build on an iOS 26 phone — **DONE, 3 Dec 2026**

**What.** On iOS 26 a debug Flutter build launched without a debugger logs `Could not call
ptrace(PT_TRACE_ME): Operation not permitted` and `Cannot create a FlutterEngine instance in debug mode
without Flutter tooling or Xcode`, and shows "In iOS 14+, debug mode Flutter apps can only be launched from
Flutter tooling…". `runners/ios-device` launches with devicectl, and the XCUITest driver's `/launchApp` gives
the same screen. So `driver.sh kill` then `launch` leaves the app there, and so does every chain's `start` in
`journey.sh sweep`. The only route the toolkit knew was `flutter run --use-application-binary` (item 176),
which needs a Flutter SDK and a checkout on the Mac, took 71 s, and turns a relaunch into a hot restart, which
is asynchronous (item 193's third sweep).

**Found, 3 Dec 2026.** Xcode's lldb launches it, driven as `flutter_tools`' `lldb.dart` drives it: devicectl
`--start-stopped`, then lldb kept attached through a held-open fifo, with the `NOTIFY_DEBUGGER_ABOUT_RX_PAGES`
breakpoint and its Python script, attach, wait for `stopped`, continue. Run live on hz's iPhone 11 (iOS
26.5.2): the uat debug build reached its store/PIN screen about 20 s after the launch.
`physical-device.md` section 7 has the steps.

**To do.**
- `runners/ios-device/platform.sh launch`: for a debug build on iOS 17 or later, launch this way and keep lldb
  attached; `kill` stops lldb and the app. How a build is known to be debug is part of the work (the refusal
  in the syslog, or the build's own markers).
- Tests first, offline, with devicectl and lldb stubs: the command order, the wait for `stopped` before
  `continue`, the breakpoint script, and a failure named when lldb reports one of `lldb.dart`'s fatal errors.
- Then drop the `flutter run` route from `journey.sh sweep` (`MD_FLUTTER_RUN_IN`, `MD_FLUTTER_RUN_LOG`, the
  restart wait), so the sweep relaunches through `driver.sh` on every platform.
- `physical-device.md` and `reference/journeys.md` to match; run live on the iPhone 11, then item 193's sweep.

**Done, 3 Dec 2026.**
- `runners/ios-device/platform.sh launch <udid> <app-id>`: the first launch of an install asks the phone with a
  devicectl `--console` launch, whose output carries the engine's refusal within 2 s on a debug build; the
  answer is kept per install (bundle path, version, build) in `$RDIR/dbg-<udid>/mode.<app-id>`. A debug build
  goes to `debuglaunch.sh` beside it, which launches it under lldb and keeps lldb attached; any other build
  exits 2. `kill` sends the app SIGKILL through `devicectl device process terminate --kill`, then stops lldb
  and the fifo's holder; exit 2 when this app has no lldb session.
- `driver.sh launch` and `kill`, and the journey verbs, ask the platform module first and use `/launchApp` and
  `/terminateApp` on exit 2. `launch` and `kill` are contract verbs (`runners/README.md`); ios, android and the
  template exit 2. `lldb` is one of ios-device's raw tools, so the journey lock refuses it.
- `journey.sh sweep` relaunches through `driver.sh` on every platform: `MD_FLUTTER_RUN_IN`,
  `MD_FLUTTER_RUN_LOG` and the restart wait are gone.
- Found live and built in: after `process continue` lldb prints `1 location added to breakpoint 1` and holds
  back `Process <pid> resuming`, so `launch` waits for the first; lldb, blocked in `continue`, reads no
  `process kill`, so `kill` goes through devicectl; lldb can outlive a SIGTERM by a moment, so it gets SIGKILL
  after 2 s.
- Tests, 20 failing before: the command order with stubbed devicectl and lldb (the stub's stop comes a second
  after the attach), `continue` only after the stop, the breakpoint script, lldb kept attached, the cached
  answer and a new install asked again, a non-debug build exiting 2 with no lldb, an lldb `error:` line ending
  the launch and naming it, an app not installed, `kill` for another app and with no session, `driver.sh`
  on module exit 0, 2 and 1 for both verbs and the journey verbs, the contract verbs in every module. 975 pass.
- Live on hz's iPhone 11 (iOS 26.5.2), `3.0.10-uat (44)` debug: `launch` 15 to 16 s, store/PIN screen about
  20 s later; `kill` 3 s, leaving no app process, lldb or holder; `kill` again exits 2; launch, kill, launch
  repeated. `physical-device.md` section 7 and `reference/journeys.md` describe it.

## 197. Device ownership is settled by stopping for the user, not by the toolkit — **DONE, 4 Dec 2026**

**Part of the enforcement work (index, step 5).**

**What.** A session told to run something on a device has to be able to do it without the user stepping in.
Item 112's guard does the opposite in two ways.
- A label outlives the session that wrote it, and so does the driver forwarder that session started.
  `cyan · 776bb15` labelled hz's iPhone 11 at 16:57 on 3 Dec 2026 and ended. Its label and its forwarder on
  port 22187 still held the phone at 23:40.
- The guard's refusal tells the agent "Do not take it" and to tell the user which session holds the device.
  Every refusal goes back to the user.

The guard's two changes on 3 Dec 2026 (item 112: a live session, then a driver in use) count that phone as free.
The calls that reach it still fail. A plain `device.sh up` reads to the auto-mode classifier as one session
taking a device another session's label holds. The classifier refuses that unless the user typed the go-ahead
in the session making the call, and a go-ahead passed on from another session does not count. Refused on
3 Dec 2026: `LABEL_GUARD=off device.sh up` and `confirm-build.sh --said` with relayed words ("Undermining
Oversight"), then plain `device.sh up` after both guard changes ("Destructive or Unwanted Actions"). The item 193
sweep is stopped there.

**Why.** Overriding or loosening the guard per case does not get through. The classifier is right to refuse an
agent clearing the way for another agent to take a device. The fix is that a device held only by a session that
has ended is never another session's to take: its claim is gone before anyone asks.

**To do.** Each with a test that fails first.
1. A session's claims end with the session. A `SessionEnd` hook clears the labels whose `by=` is this
   session, and stops the driver forwarders it started (`iproxy.py` and the driver on that port).
2. The toolkit reclaims an ended session's claims itself. At the start of `device.sh`, `drivers.sh` and
   `wall.sh`, a label that item 112's liveness rules call not live is cleared, and its forwarder stopped if
   `driver-idle` says it has been idle for `LABEL_STALE_AFTER`. That catches a session that crashed before its
   hook ran. A plain `device.sh up` then meets a free device and takes nothing.
3. No refusal sends the agent to the user. When a device is held by a live session, the guard names that
   session. The agent then picks another device, or waits for the device with a bound and says what it is
   waiting for. The text "Do not take it" and "tell the user" goes.
4. Build confirmation is recorded where the user speaks. The session the user is talking to records the build
   they name in the project's build record (`confirm-build.sh`), through the maestro-bridge when the sandbox
   blocks the write. A session driving the device reads the record and does not ask again.

**4 Dec 2026: part 2 done.** `_labels_reclaim [<platform.sh>]` in `skill/bin/lib.sh`, called first by
`device.sh` (with the ios-device module), `drivers.sh` and `wall.sh`. It reads every label in one round trip
(`_label_rows`) and, for each from another session that `_label_live` calls not live on any day, removes it if it
still names that session, and runs the platform's `driver-down` when the device's driver has an up forwarder idle
for `LABEL_STALE_AFTER`. A driver the platform cannot say about keeps the label live, so it is never stopped. It
says `reclaimed <udid>` on stderr and never fails its caller. `_label_guard` now uses the same two functions. Nine
tests, four of which failed before. Parts 1, 3 and 4 are open.

**4 Dec 2026: part 3 done.** `_label_guard`'s refusal names the session and why it is live, then offers another
device or `wall.sh wait <udid> 300`; "tell the user" and "Do not take it" are gone. `wall.sh wait <udid>
[seconds]` (`_label_wait` in `lib.sh`) says once what it waits for and who holds it, checks every
`LABEL_WAIT_POLL` seconds (30), returns 0 when the device is free and 1 at the bound with the holder named.
Five tests, four of which failed before. `SKILL.md` says a refusal is not a question for the user. Parts 1 and
4 are open.

**4 Dec 2026: part 1 done.** `device.sh up` records each phone forwarder it starts in `$RDIR/claims/<session>`
(`_claim_forwarder`, keyed like the rig's ledger). `drivers.sh release` (`_claims_release`) removes every label
whose `by=` is this session's and stops each recorded forwarder with the ios-device module's `driver-down`, except
on a phone another session has labelled since; then it removes the claims file. The existing SessionEnd hook,
`rig-down-on-end.sh`, runs it before `rig down` and the bridge stop, so no new hook is registered. Five tests,
all of which failed before. Part 4 is open.

**4 Dec 2026: part 4 done, and the item with it.** The record has been the project's since item 194
(`$MD_BUILDS_DIR`, `<project>/.maestro-drive-state/builds`), and `buildgate.py check` does not ask which session
wrote it, so a session driving the device already read it without asking again. The gap was the write: a
session the user talks to that was started in another repo has no sandbox write to that project. `confirm-build.sh`
now writes directly when it can, and otherwise sends the same `buildgate.py confirm` through the bridge helper
(`_bridge_send`, the user's words quoted for `sh`); with no helper serving it says to start one and records
nothing (exit 3). Three tests, which failed before.

**4 Dec 2026, after the item was closed: three gaps seen live.** On the Mac, `drivers.sh rig up` cleared cyan's
label on the iPhone 11 but left its forwarder on 22187 up, because only the ios-device module's scan sees a phone's
forwarder; the clean-up's scan now asks the given module and ios-device's, and checks and stops each driver
through the module that reported it. That forwarder then had no label to be reclaimed through, so a driver no
label claims and unused for `LABEL_STALE_AFTER` is now stopped too, and one the platform cannot say about is left
up. And `driver-idle` read the forwarder's log time as its last use, while the log gains a line on every phone
reconnect: cyan's, unused for 20 hours, read 78 s; a forwarder with no use stamp now counts from its own start
(`ps etime`). Seven tests, five of which failed before. Live: the next `device.sh up` stopped it ("nothing has
used for 1242 min") and brought the phone up on a fresh forwarder.

