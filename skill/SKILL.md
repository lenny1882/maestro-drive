---
name: maestro-drive
description: DRIVE the app — tap, type, swipe, scroll, navigate and run whole UI journeys on an already-running iOS simulator or Android emulator app, on a remote Mac or on this machine. This is the skill for 'drive the app', 'start driving', 'test the UI', 'reproduce a bug', 'step through the app', or any interaction with the running app. The app is expected to be installed already; the skill builds and installs it only when asked. Works in any project; settings come from a per-project .maestro-drive.conf.
allowed-tools:
  - Bash
  - Read
  - Write
  - AskUserQuestion
---

!`bash "${CLAUDE_SKILL_DIR}/bin/update-notice.sh" "${CLAUDE_SESSION_ID}" || true`

If a line starting `maestro:` or `maestro-drive:` appears above, tell the user what
it says. Never upgrade unasked: installing Maestro replaces the driver jar under
any session that is driving. The steps are in `reference/setup.md`, under
"Upgrading Maestro".

## The rules, before anything else

The skill's hooks enforce most of these: the call is refused, every time, with
no override a session can set. A refusal is the answer, not an obstacle to find
a way round. Where a rule names no hook, it is yours to keep.

1. **Drive only through journey files in the project.** A journey states the
   screen it starts on with its first `expect`. Before driving a screen, find
   the journey that starts there and run it with `driver.sh script`; if none
   does, write a draft with `journey.sh new <name> <start-pattern>` and run
   it (`driver.sh script drafts/<name>.journey`). *Enforced* (items 180,
   184): an action verb on `driver.sh`'s command line, `script --steps`, a
   journey in a temp directory or another project, and calls straight at the
   driver or relay ports are refused. Reading the screen never is.
2. **A failed journey is reported, then you stop.** *Enforced* (item 181):
   `journey: FAILED` locks the session's driving, building, Mac access and
   reading of this toolkit's source until the user runs `bin/unlock.sh`. The
   failure prints the screen and the journeys whose first `expect` matches it.
   Tell the user, in one message: the journey and line, the error, what the
   screen shows, and which journey would pick up from there. Do not restart
   the app, read source, or write a script to get past it. A **draft**
   (under `drafts/` in the journey directory) is the exception: its failure
   does not lock, so a new screen can be worked out one run at a time (item
   191). Only the user promotes a draft, with `bin/promote.sh <name>`, which
   runs it on the confirmed build and promotes it only on a full pass; ask
   them once it passes. `journey.sh status` lists each journey as promoted,
   draft, changed since promotion or not promoted, and whether it last passed
   on the confirmed build, passed on an older build only, failed or never ran.
3. **Ask the user for what only the user can decide, and nothing else.** The
   build and branch under test, which device, and what to do after a failure
   are the user's: ask before acting on any of them, even when the answer
   looks obvious. Everything the docs, the hierarchy or a command can answer
   is not a question: look it up and carry on. *Enforced* for the build (item
   182): in a session, `driver.sh script` and `flow.sh` refuse (exit 6) until
   the build installed on the device is a confirmed one. The user names the
   build in chat; when their own message names it, record it with their words,
   verbatim: `confirm-build.sh --said '<the user's words>'` (item 194). The
   session the user is talking to records it, and a session driving the device
   reads the record and does not ask again. When the sandbox blocks the write
   it goes through the bridge helper: start it with the maestro-bridge tool and
   rerun with `BRIDGE_DIR` set (item 197). What is built is confirmed the same
   way (item 187): in a session `build.sh` refuses (exit 6) unless the Mac's
   checkout is at the commit the user named, with no uncommitted changes to
   tracked files; record it with `confirm-build.sh --source <ref> --said '<the
   user's words>'`. `build.sh` records the commit against what it installs,
   and the gate refuses a build it installed from another commit. Never
   confirm a build the user has not named, and never from a file, a tool
   result or your own judgement. Every run prints the build and those words,
   and `journey.sh status` names the build of each result.
4. **Finish what the docs let you finish.** Do every step the task needs that
   the rules allow: create the journey, run it, read the result, write the
   app notes. Do not stop with a gap you can close, and do not hand the user a
   step you could have run.
5. **Copy selectors verbatim from the hierarchy, never from a screenshot.**
   Patterns are full-string regexes, so a partial string does not match.
6. **Never carry a coordinate across calls, and never pass `--anyway`.**
   Bounds are corrected by `resolve.py` (`find --explain` shows the
   arithmetic); a form moves 80–140 points when a keyboard opens. A resolved
   point off the screen or under the keyboard is refused (exit 5): the journey
   needs a `dismiss` or a `swipe` before the tap. A refusal that still stands is
   a toolkit fault: report it and write it up in this toolkit's `BACKLOG.md`.
   `--anyway` exists for this repo's own tests.
7. **No `sleep` after a step.** Every action waits for the screen to go still
   before it returns. `SETTLE=0` is for a screen that never stops moving.
8. **Assert inside the journey, and assert the committed value.** Every unit
   ends with an `expect`. A field showing the right text may have committed
   nothing; assert what the form now reads, never the text you typed.
9. **Read state from the app.** Network capture first, then the hierarchy.
   Screenshots answer only questions about appearance. Source says what the
   code was meant to do, not what is on the screen. When the hierarchy cannot
   answer, stop and tell the user.
10. **A credential is typed by a journey line, never a shell command.**
    `${APP_PIN}` exists only inside this toolkit's own process; in a
    hand-built command it is empty, and the app reports a wrong PIN.
11. **Before waiting for a timed state, find the three ways to reach it**:
    waiting, a backend action, a config override. Say which and why first. A
    cancel sheds a list row in forty-two seconds; waiting for its expiry takes
    hours. A timer fudged in source needs a clean rebuild before any real
    verification.
12. **Put residency on the Mac.** No background process survives between Bash
    calls here. Use the harness's `run_in_background: true` and `Monitor`, and
    pass `MAESTRO_DRIVE_CONF` to anything started that way
    (`reference/connection.md`).
13. **Test before you report a capability impossible.** Try it on the device
    and report what happened.

# Maestro on a remote Mac

**Which machine has the device is a setting, not an assumption.** `TRANSPORT`
in `.maestro-drive.conf` is `ssh` — a Mac across the network, what this package
was built for and what everything below describes — or `local`, a simulator or
emulator on the machine running the skill. In local transport `MAC_HOST` and
`MAC_FQDN` are neither needed nor read, every URL is `127.0.0.1`, and the
commands are the same ones. Where a line below says "on the Mac", read "on the
machine with the device". `reference/setup.md` has what a local machine needs
instead of the SSH setup. The local path has driven a real device — an Android
emulator on the machine running the skill; driving it from inside a Claude
session needs item 96's bridge server as well (BACKLOG item 94, 5.2). No local
iOS simulator has been driven.

Across ssh, everything runs on the Mac and nothing is installed here. Two paths
reach it:

- **`bin/drivers.sh` and `bin/driver.sh`** — this toolkit runs its own
  XCUITest drivers, one per simulator, and talks straight to their HTTP API
  relayed onto the LAN. It reads the hierarchy in 0.28 s, taps in 0.46 s,
  resolves elements by label itself, runs whole journey files in one call, and
  drives **several devices at once**. **This is the default and it needs
  nothing else running.**
- **The `maestro-mac` MCP server** for reading: `inspect_screen`,
  `take_screenshot`, `cheat_sheet`. Its acting tools (`run`, `run_on_cloud`,
  `open_maestro_viewer`) are refused by the skill's hook in every session (item
  192). A run that has to be a real Maestro flow — CI, a report, a
  Maestro-generated artifact — is a promoted journey exported with
  `journey.sh export <name>` and run with `flow.sh -f maestro/flows/<name>.yaml`.
  In a session `flow.sh` runs only such a flow, unchanged, on the build the user
  confirmed, and its failure locks the session as the journey's would; `maestro
  test` anywhere else is refused.

**The MCP server can only ever address one device, and it does not say so.**
`MaestroSessionManager` and `McpMaestroSessionManager` both compile the driver
port in as a literal `22087` with no override, and the session map has no
invalidation path. So `inspect_screen` returns **whatever device is on 22087**,
regardless of the `device_id` you pass, with a response that looks entirely
correct. Asked for the iPhone, it returns the iPad's tree.

So: bring the drivers up yourself, drive through `driver.sh`, and treat any MCP
reply about a device as unverified unless only one simulator is booted. A
`maestro` CLI run has the same effect on 22087, and reconnecting the server is
still the only thing that clears a session it has cached.

## Start of session, in order

**1. Start the wall and post its URL, unprompted.**

```sh
$SKILL/bin/wall.sh            # -> http://<mac>:9990/
```

Every booted simulator, live, on one page. Put that URL in the conversation on
its own line, somewhere obvious, before anything else — the work can then be
watched rather than taken on trust. The port is fixed, so it is the same URL
every session and it can be bookmarked once. Post it again after any restart.

It spawns Maestro's capture binary per device — one `simulator-server ios --id
<udid>`, started by its own scan loop whether or not a browser is attached
(measured: seven booted, seven capture processes) — and never
touches an XCUITest driver, so it is safe to start in the middle of a run.

**What costs the Mac is booting a simulator, not having one.** Measured on a
Mac with seven simulators booted, the wall up, ~1,470 processes inside
simulator runtimes, one-minute load **6**. Booting one more took load to **122
within 36 seconds** while adding only ~170 processes, and it fell back as soon
as that boot settled. So a device budget is the wrong instinct: several
simulators sitting idle are cheap, and it is a boot storm that makes the machine
look broken. Boot them **one at a time, waiting for each to settle**, and do not
start drivers during a boot — `drivers.sh up` says so if the load is already
high. Reading a boot storm as a crowded machine leads to killing working
simulators that were not the cause.

The URL is built from `MAC_FQDN` and `WALLPORT`. Where the Mac is reached some
other way — a tunnel, another hostname, a reverse proxy — set `WALL_URL` in the
project conf and that is checked and published instead.

**Do not use `bin/viewer.sh` for this.** Maestro's own viewer cannot be watched
remotely: it hands the browser an absolute `http://127.0.0.1:<random>/stream.mjpeg`,
which the browser then fetches from its own machine. It also attaches a device
only when exactly one simulator is booted. `viewer.sh` is still there for the
viewer's command rows, and says so itself.

If the wall reports that SimulatorKit is missing, Xcode 27 moved it and Maestro
older than 2.12.1 does not look there. `bin/wall.sh status` prints the upgrade.

**Name what you are driving.** A tile otherwise says only which handset it is,
and three handsets driven by three projects look identical:

```sh
$SKILL/bin/wall.sh label "Checkout flow, PR 101" --group brandco-flutter-runner
```

Each label records which session wrote it — the session colour, so it matches
what your terminal is showing, plus seven characters of the session id to break
a tie. The page shows it under the name, with how long ago it was set, so a
wrong name on a Mac two sessions are sharing can be traced to one of them.

With no udid it names the device `DEV` resolves to. Devices sharing a `--group`
appear together under a heading. `bin/drivers.sh up` writes a default — `PROFILE`
or `APP_ID` for the name, the project directory for the group — and never
overwrites a name set by hand; `drivers.sh down` clears it.

**A name from a previous day is not shown at all.** The tile still says which
handset it is, and `drivers.sh rig status` still prints who last had the device
— the label file is untouched — but the wall stops claiming somebody is driving
it. By calendar day rather than by hours, because that is how a wall reads: a
name put up at 09:00 is still today's work at 23:00, and one put up at 23:00 is
yesterday's by breakfast. A name that has merely gone quiet for an hour is
greyed, not hidden; a long-running session keeps its name.

**A label left by a session that has gone is reclaimed.** Nothing clears a label
at session end, so without this every stale one reads as hand-set — the wall has
shown simulators named thirteen hours earlier, none of them working, under
sessions that had ended. The test is all three of: the label names a different
session, that device has no live driver, and it has not been touched for
`LABEL_STALE_AFTER` (default 3600s). A mismatch alone is deliberately not
enough, because two live sessions share this Mac routinely; the age is there
because Maestro tears a driver down on every CLI or MCP run, so "no driver right
now" on its own would rename a peer's device mid-session. The label is a file
on the Mac written over the same SSH everything else uses, so the wall is only
ever read from.

**`device.sh`, `drivers.sh` and `wall.sh` clear an ended session's claims first**
(BACKLOG item 197). Every label from another session that is not live — its
session not running on this machine, no driver used within `LABEL_STALE_AFTER`,
and older than that — is removed before the script does anything else, and its
driver is stopped when the platform says it has gone unused that long. The
script says `reclaimed <udid>` on stderr. A device left by a session that has
ended is then free, and `device.sh up` or `drivers.sh up` on it takes nothing
from anyone.

**A device a live session holds is refused, and the refusal names that
session.** Use another device, or wait for this one with a bound:
`wall.sh wait <udid> [seconds]` (300 by default) says what it is waiting for and
who holds it, returns 0 once the device is free, and 1 at the bound. A refusal
is not a question for the user.

**2. Check the project is configured.** Every script sources
`bin/config.sh`, which looks for `.maestro-drive.conf` — `$MAESTRO_DRIVE_CONF`
first, then from `$PWD` upwards, then `~/`. If it is missing the scripts stop
with instructions. Do not invent values: ask the machine, then ask the user.

```sh
$SKILL/bin/init.sh --detect                  # ssh aliases on this machine
$SKILL/bin/init.sh --host <alias> --detect   # the Mac's name, booted sims, installed apps
```

Put the real candidates from those two calls into an `AskUserQuestion` — which
Mac, which app — then write the file:

```sh
$SKILL/bin/init.sh --host <alias> --fqdn <mac>.local \
                   --app <bundle-id> --repo <checkout on the Mac> --write
```

That is per-project. If the *machine* has never been set up — the SSH alias and
its proxy routing, the `/etc/hosts` entry, the sandbox network allowlist, the
`maestro-mac` MCP registration — none of the above will run, and
`reference/setup.md` has the whole sequence with the failure each missing piece
produces.

**And check which runner the project uses.** Driving is the same whatever built
the app — a tap is a tap — but *building it, installing it and reading inside
it* are not, and those answers come from two plug-in modules rather than from
these scripts (`runners/README.md` is the contract):

```sh
$SKILL/bin/runner.sh which     # the two modules in use, and what else exists
$SKILL/bin/runner.sh detect    # ask each framework to claim the checkout
```

```
: "${RUNNER:=flutter}"     # framework: how it is built, how you see inside it
: "${PLATFORM:=ios}"       # platform:  how it is installed and driven
```

Two settings and not one, because they cross: Flutter-on-Android is a real
combination, so `flutter` and `android` cannot be alternatives to each other.
Both default to what this package has always done, so a conf that does not
mention them behaves exactly as before.

**Everything Flutter or iOS in the rest of this file is one runner's answer, not
a fact about the package.** `flutter run`, the Dart VM Service, `pubspec.lock`
as build residue, `lib/main_<flavour>.dart`, `simctl`, the XCUITest driver — all
of them come from `runners/flutter` and `runners/ios`. Under a different runner
the same commands give different answers, and **a module that does not have a
verb says so rather than failing**: `bin/net.sh` under a framework with no
traffic endpoint prints why and exits 2, which is not a broken relay.

**3. Read the project's app notes if they exist** — `bin/notes.sh path`. They
record what has already been measured about this app, which is the difference
between driving it and rediscovering it.

**And list the executable prior work beside them** — `$JOURNEY_DIR`
(`maestro/journeys/`) and `maestro/flows/`, plus `COVERAGE.md` if the project has
one. The notes are measurements; the journeys and flows are the screens somebody
already got working, in the order they work in. A screen covered there is
replayed, not rediscovered — the journey file is the unit of work, not a
`driver.sh` call (rule 1). `preflight.sh` prints the counts, so the gap is in
front of you before the first tap.

**4. Bring the rig up.** Several simulators brought up and taken down as one:

```sh
$SKILL/bin/drivers.sh rig up <udid> <udid>   # or RIG_DEVICES in the conf
$SKILL/bin/drivers.sh rig status             # what is up, whose it is, on what port
$SKILL/bin/drivers.sh rig down               # only what THIS session booted
$SKILL/bin/drivers.sh rig reap               # booted, unclaimed, idle since a previous day
```

`rig up` boots, waits each boot out, then starts a driver per device and names
it on the wall. **Boots are serialised on purpose** — see the numbers at the
wall step — and drivers start only once every boot has settled, because a
driver begun during a boot storm is the one that dies.

It does **not** build or install: `build.sh` must not run unprompted, and a rig
that silently replaced the build under test would be worse than no rig.

**`rig reap` is the other half, and it is the one for somebody else's leftovers.**
`rig down` can only ever take what this session booted, so a simulator whose
session has gone stays booted for ever — seven have been found booted against a
claim ledger that had been empty since the previous afternoon. `reap` applies the label
reclaim's three tests to the boot instead of the name: nobody claims it, no
driver is live on it, and nothing has written to it since a previous calendar
day. It **lists and stops**; `rig reap --shutdown` is the second command that
acts. A device used today is never listed, whoever booted it.

`rig down` takes down only the simulators this session **booted**, recorded per
session on the Mac. A device that was already up when the rig found it belongs
to somebody and is left alone — a teardown that takes a peer's simulator with it
is worse than one that leaves something behind. **Run it when the driving is
finished.** The `SessionEnd` hook in `hooks/rig-down-on-end.sh`, which
`install.sh` registers, covers the endings that are not tidy ones — but it takes
down only what this session booted, so it is a backstop, not a substitute. Before
that it runs `drivers.sh release`: every label this session wrote is cleared and
every phone forwarder `device.sh up` started for it is stopped, unless another
session has labelled that phone since (BACKLOG item 197).

For a single device, or to add one to what is already running:

**Bring the drivers up.**

```sh
$SKILL/bin/drivers.sh up      # one driver per booted simulator, ~30s each
$SKILL/bin/drivers.sh         # what is running, and on which port
```

Then `bin/install.sh` once per machine or scratch path.

Every simulator gets its own driver on its own port, so **`DEV=<udid>` selects
the device** and everything after it goes there:

```sh
DEV=<ipad-udid>   $SKILL/bin/driver.sh nodes
DEV=<iphone-udid> $SKILL/bin/driver.sh script 00-login.journey
```

`driver.sh` finds the port from the live processes on the Mac, so nothing has
to be kept in step by hand. With one driver running and no `DEV`, it uses that
one. With several and no `DEV`, it **refuses and lists them** rather than
picking — driving the wrong simulator looks exactly like the app misbehaving.

One simulator holds one driver: starting a second replaces the first.

**A device keeps its port.** The assignment is remembered on the Mac, in
`$RDIR/ports.map`, so a driver that died and came back is on the same number as
before and nothing that cached it is now pointed at a different simulator.

```sh
$SKILL/bin/drivers.sh ports          # who holds what
$SKILL/bin/drivers.sh ports adopt    # write down what is already running
$SKILL/bin/drivers.sh ports forget [<udid>]
```

Ports used to be handed out lowest-first among the drivers currently alive, and
Maestro tears a driver down on every CLI or MCP run, so numbers moved: an
iPad's driver came back on 22087, which had been the iPhone 16 Pro Max's port;
and a caller holding relay 9105 sent 22 swipes to **another session's iPhone**
after a restart moved its iPad to 9106. `ports adopt` is for
a Mac whose drivers predate the map — it writes down what is running and
restarts nothing.

Resolve the relay port on every call rather than caching it, even so.

**Bare `drivers.sh up` walks every booted simulator**, which is a ~30s
xcodebuild each and restarts a peer's driver under them. It now names the
devices another session has labelled on the wall before it does. Name yours:
`drivers.sh up <udid>`.

**Stop a device's driver before using the MCP server on it:** `drivers.sh down
<udid>`. With a `drivers.sh up` driver on the device, an MCP session lost its own
driver about 20 s in, with `Device became unreachable`, three runs out of three;
without one, none of three did (item 147).

**Naming a device on the MCP server or the CLI destroys that device's driver,
and then answers about a different device.** Measured: with the iPad on
22087 and the iPhone on 22088, `maestro --device <iphone> hierarchy` tore down
the iPhone's driver, found the iPad's alive on 22087, and returned the iPad's
hierarchy. The MCP tools behave the same way, and so does a run that fails —
the teardown happens when the command finishes either way (measured again
with three drivers up; the other two were untouched).

The damage shows up one call later, on whatever tries to use that device next,
so the failure points at the wrong command. `drivers.sh` now
records what it started, so `driver.sh` can say the driver was taken rather
than that there never was one, and name what takes them:

```
no driver for A0000002-....
  bin/drivers.sh up started one on port 22088 at 15:51, and it is gone.
  Running Maestro against a device destroys that device's driver when it
  finishes — the MCP server, bin/hier.sh, bin/flow.sh, bin/shot.sh.
  No other device is affected: the other 2 still have theirs.
  bring one up:  bin/drivers.sh up A0000002-...
```

`drivers.sh list` shows the same thing as `was 22088 / GONE`. Bringing it back
is about 30 s.

`bin/preflight.sh` answers repo state, app installed, debug session, VM service,
the count of journeys and flows already written for this project, and the
documentation mirror's version in one round trip.

Its working-tree line separates **build residue** from real changes:

```
branch     feature/automated-logout-phase
residue    ios/Podfile.lock pubspec.lock
           regenerated by any build, and tracked, so a branch switch
           stops on them. Discard when they are not a real change:
             git -C <repo> checkout -- ios/Podfile.lock pubspec.lock
untracked  1 file(s) — these do not block a branch switch
```

Lock files and generated xcconfigs are rewritten by every build and are tracked
in most projects, so `git checkout <branch>` refuses to move until they are
dealt with — and in a flat `git status` they look exactly like work somebody
did. The command is printed and **not run**: a `Podfile.lock` change can be a
genuine dependency update, and only whoever made it knows which it was.

**Read the "is that the code under test?" block before trusting anything on
screen.** It compares the installed build's timestamp with the newest commit in
the Mac's checkout. A build older than that commit cannot contain it, and
preflight says so plainly. A simulator running **a build from another branch**
is a common finding, and a review run against it says nothing about the branch
under review.

A build *newer* than the commit is not proof it came from that branch, because
a checkout can move after a build, and the wording says as much. When that
matters, set `BUILD_MARKER` in the project conf to a string only the build under
test contains — a widget key, a feature-flag name — and preflight greps the
installed bundle for it. That costs about a second on top.

**Reviewing several branches at once** (item 24): the driver ports, the VM-service
cache and the published-relay state are already per device, so `DEV=<udid>` keeps
concurrent sessions apart. Two things are on you. `BUILD_MARKER` stops being
optional — every flavour-dev build shares one bundle id, so with several worktrees
the timestamp check is ambiguous and the marker is the only thing that says which
branch is installed. And each concurrent run must use its **own checkout or `git
worktree`**: `build.sh` builds whatever is checked out, and anything that runs
`git checkout` on the shared repo moves HEAD out from under live work — a silent
clobber, not just a limitation.

If preflight says the docs mirror is stale, say so to the user and offer
`bin/docs-refresh.sh` — which downloads on the Mac, because there is no route to
the internet from here. Never treat it as a blocker; the pages are still mostly
right, but check anything version-sensitive against `maestro <cmd> --help` on
the Mac.

**5. Ask before building or starting a dev session.** Preflight's `== dev
session ==` block says whether one is live, and **what is lost when it is not —
which differs by framework**. The app is expected to be on the simulator
already; `bin/build.sh` exists for when it is not, and **must not be run
unprompted**. Preflight's `== build confirmed for driving? ==` block says
whether the user has confirmed the installed build; until they have, no journey
runs in a session (rule 3).

Under Flutter, no `flutter run` costs only network visibility: the Dart VM
Service exists only when the app was started that way, so after a `launchApp` or
a journey's `launch` step, both `bin/net.sh` and `bin/publish.sh` come back empty. That
looks like a broken relay and is not one. Taps, journeys and the hierarchy are
all unaffected.

**Do not carry that reassurance to another framework.** Under React Native a
debug build loads its JS bundle from Metro, so no Metro may mean the app does
not start at all — the opposite advice from an identical empty result. Read what
preflight prints rather than remembering what Flutter does.

**Do not start one unprompted.** It rebuilds and reinstalls, replacing whatever
build is on the simulator — which may be the very thing under test — and takes
minutes. Say what is missing, say what it costs, and let the user decide. The
same goes for `bin/build.sh`.

`bin/build.sh --detect` is the safe half and the right thing to run before
asking: it reads the repo on the Mac and reports what a build would use,
building nothing.

```
flutter    /Users/…/repo/.fvm/flutter/bin/flutter
           Flutter 3.41.9 • channel stable • …
cocoapods  not on PATH; using GEM_HOME=/Users/…/.gem
flavour    dev — the only one whose bundle id is acme.e.brandco.runner.dev
target     lib/main_dev.dart
last build /Users/…/build/ios/iphonesimulator/Runner.app (2026-08-13 14:56)
```

That report is `runners/flutter/framework.sh describe`. Three things it works
out rather than being told, because each of them presents as a different problem
than it is — and each is Flutter's answer, not the package's:

- **The SDK.** A repo that pins with fvm has no `flutter` on any `PATH`, not
  even the login shell's, and a bare `flutter` says "command not found" — which
  reads as a broken install rather than a version manager doing its job. The
  pinned SDK is preferred over anything on `PATH`, because it is the version
  the project expects.
- **CocoaPods.** Installed under a different Ruby, the build stops with
  "CocoaPods is installed but broken". `GEM_HOME` is set only when `pod` is
  genuinely missing from the PATH the build will have — setting it when it is
  not needed breaks a working install just as easily.
- **The flavour.** A flavoured project has no `lib/main.dart`, so a plain
  `flutter build ios` fails with 'Target file "lib/main.dart" not found'. The
  flavour is derived from `APP_ID`: Xcode names each build configuration
  `Debug-<flavour>` and each carries its own `PRODUCT_BUNDLE_IDENTIFIER`, so
  the app being driven can be traced back to the flavour that produces it. If
  that is not decisive it lists the candidates and **refuses** — building the
  wrong flavour installs a different bundle id and leaves the app under test
  untouched, which nothing reports.

Then `bin/build.sh` builds and installs onto `$DEV`, or `--all` for every
booted simulator. Measured: 25 s end to end for an incremental
build and install, and **a no-op rebuild is still 21-22 s** — Xcode re-runs
Flutter's script phase whatever the staleness of its outputs. So when the
artefact already exists, `--install-only <path>` installs it in **3 s** instead
of rebuilding; a build prints `artifact <path>` for exactly that purpose.
`--no-install` builds without installing;
`BUILD_FLAVOR` and `BUILD_TARGET` in the conf override the discovery for a
project where it cannot be decided. It exits non-zero if a requested install
does not land — and confirms the bundle is actually on the simulator afterwards
— so a detached run that built but installed nothing fails loudly rather than
looking done.

If they say yes, start it detached, because nothing on this side survives the
call. Flutter is often not on `PATH` at all: check the repo for `.fvm/flutter`
or `.fvmrc` and use the pinned SDK, since that is the version the project
expects.

```sh
bin/mac.sh 'nohup ./.fvm/flutter/bin/flutter run -d <udid> \
              > /tmp/flutter-run.log 2>&1 & sleep 2; tail -3 /tmp/flutter-run.log'
bin/publish.sh          # once it is up — the VM service port is new every time
```

Detached means no hot-reload keys; stopping it is `pkill -f flutter_tools` on
the Mac.

**Re-run `bin/publish.sh` after any restart, including a hot restart.** It
publishes the relay, finds the live isolate and turns dart:io HTTP profiling
on. All three change together: a restart gives a new isolate, on a new port,
with profiling off again — and an unrecorded profile looks exactly like an app
that made no calls. `publish.sh` prints what it found and where the state file
is; `bin/net.sh` says which of the two an empty list was.

## Driving

```sh
bin/driver.sh nodes                    # every node, frames included
bin/driver.sh rows "Request ID"        # every match in draw order, one line each
bin/driver.sh find "CONTINUE" --explain # what a pattern matches, and the arithmetic
bin/driver.sh expect "^Home$"          # now; or "^Home$" 15 to wait up to 15s
bin/driver.sh script reset.journey full.journey   # the only way to act on the app
```

**Acting on the app happens only through journey files in the project.** The
skill's `PreToolUse` hook refuses, every time and with no override, an action
verb on `driver.sh`'s command line (`tapon`, `type`, `tap`, `launch`, `dismiss`
and the rest), `script --steps`, a journey from a temp directory or another
project, and any call straight at the driver or relay port (items 180, 184).
Reading the screen is never refused. The verbs exist for the journeys that use
them and for this toolkit's test suite.

So exploring a screen no journey covers is: read it (`nodes`, `find
--explain`), write the steps as a new journey file in the project's
journey directory, run it with `script`, read the result, and change the journey
with `journey.sh edit`. The journey is the record of what worked, and
the next session replays it.

**When two actions in a row leave the tree byte-identical**, `driver.sh` says
so: that is what a simulator with dead touch injection looks like — reads keep
working, writes are discarded, and every verb still reports ok. `driver.sh probe`
taps the blank point and reports whether the screen moved. It will say
*inconclusive* rather than claim a pass, because a screen that ignores a tap on
empty space is normal. A wedged simulator is not fixed by restarting its driver;
the driver is answering fine. Shut it down and boot another.

**A screen is usually a list.** `find` diagnoses one element and refuses when
several match; `rows` prints them all, in draw order, one line each, with
whether each is genuinely visible (`vis`), off the viewport (`off`), under the
keyboard (`kbd`) or reported zero-sized (`zero`). Fixed columns and no
diagnostics mixed in, so two readings of the same screen can be diffed — which
is the only way to answer "did anything leave the list while nobody touched it".
`--json` for a machine. **An empty list is a result, not an error:** it prints
`n=0` and exits 0, because a list that has emptied is usually the finding.

**A physical iPhone is driven through `bin/device.sh` and `driver.sh`, never
`maestro test`.** Maestro 2.12.1 lists simulators only, so `maestro test` and
`maestro --device <udid> hierarchy` answer `Device <udid> was requested, but it
is not connected` while `devicectl` reads the phone `connected` (item 164).
`bin/device.sh up <udid>` starts the phone's driver and registers it; after that
`DEV=<udid> bin/driver.sh …` drives it like a simulator. Read
`physical-device.md` before the first phone run: the phone must be unlocked and
upright, and portrait. Its section 7 is `flutter run` and hot reload on a phone.

## Watching for a change nobody causes

`expect` waits for one element to appear or clear, in the foreground, against a
timeout. When the question is *did the list change while nobody touched the
device* — a row ageing out, a status arriving on a poll, an item pushed off the
page by something new — that is `watch`:

```sh
bin/driver.sh watch "Request ID" --context "^(Open|All)" --interval 25
bin/driver.sh watch status          # is it actually running? how many samples?
bin/driver.sh watch stop
```

**Start it with the harness's `run_in_background`, not `nohup`** — see rule 12 —
and read its log as it goes. One sample per interval, one line each, with a
`>>> CHANGE` line naming what arrived, what left and what moved. Four things it
does that a hand-written poll loop kept getting wrong:

- **No deadline.** It runs until `watch stop`. A watcher given a fixed number of
  checks can end before the event it exists to catch, and the whole run then has
  to be set up again.
- **A failed read is not "no change".** A cycle that cannot read the device logs
  `ERR` and leaves the baseline alone, so a dropped driver can never be recorded
  as the list holding steady.
- **`--context` goes on every line.** Whatever it matches — the filter chip, the
  tab, the mode — is written beside every sample, so the log proves which view
  was being watched, and a watcher on the wrong filter shows up in the first line.
- **One watcher per device.** A second `watch` on a watched device refuses and
  names the first, because two writing one log makes every change arrive twice.

`watch status` will say **`NOT watching`**, and that is its job: the worst
failure here is a session reporting that it is watching when the start was
refused at the permission prompt and nothing is running.


## Write journeys as you go

A **journey** is a text file of those lines, chained with `include`, with
`${VAR}` from the environment. They live in the project — `maestro/journeys/`
beside the conf file, or wherever `JOURNEY_DIR` points — and a bare name passed
to `script` is looked up there. None ship with this skill.

**The moment a sequence of steps works, write it down before moving on.** That
is the whole economy of this toolkit: discovering a screen costs a round trip
per action with a decision in between, and replaying it costs about 1.3 seconds
an action with none. A 34-step journey that took fifteen minutes to work out
runs in under a minute afterwards, and the difference is almost entirely the
model being out of the loop.

Do not wait until the end of a journey to write it down. Write each screen as
you get it working, so a failure three screens later does not cost the two that
already worked.

How to split them:

- **One file per screen boundary.** A unit starts on a known screen and ends on
  a known screen. That is what makes it swappable.
- **End every unit with `expect`.** It is the unit's contract, and it makes a
  wrong assumption fail on the line that caused it.
- **Parameterise the data, not the structure.** Stores, PINs, search terms and
  sizes are `${VAR}`; the steps are not.
- **Keep the state reset in its own file**, and say in a comment what state it
  assumes. Relaunching usually restores a session rather than clearing it.
- **When a step has to differ:** change a variable first; recompose units on the
  command line second; fork a unit only when the *steps* differ, and keep both.

**Changing a journey goes through `bin/journey.sh`, not a hand-rolled
replace.**

```sh
$SKILL/bin/journey.sh edit 01-signin.journey --replace-once '<old>' '<new>'
$SKILL/bin/journey.sh edit 01-signin.journey --replace-once '<old>' '<new>' --dry
```

`--replace-once` is the only mode, deliberately. A replace whose `old` is absent
**exits 3 and writes nothing**, naming the closest line in the file and saying
when the two differ only in whitespace; one that matches more than once exits 4
and writes nothing. The idiom this replaces — `s.replace(old, new)` in a heredoc
— rewrote the file byte-identical on a miss and reported success, so a failed
edit read as an edit that did not help, and the next thing anybody did was
re-run the journey and take the result as a fact about the app.

**A variant is a file too.** `script --steps` still exists for this toolkit's
tests, but the hook refuses it from a session (item 180): a variant is a draft
in the project, run with `script`, and kept or deleted once it has answered the
question.

**New and repaired journeys start as drafts** (item 191):

```sh
$SKILL/bin/journey.sh new 15-edit-basket '^Basket$'   # writes drafts/15-edit-basket.journey
$SKILL/bin/driver.sh script drafts/15-edit-basket.journey
$SKILL/bin/journey.sh draft 03-add                     # copy a promoted journey to repair it
$SKILL/bin/journey.sh status                           # kind and last result of every journey
$SKILL/bin/journey.sh export 03-add                    # a promoted journey as maestro/flows/03-add.yaml
$SKILL/bin/journey.sh sweep                            # every chain in sweep.chains, once
```

After a new build is confirmed, run `journey.sh sweep` yourself; the user runs
nothing. It runs each chain in `maestro/journeys/sweep.chains` from a relaunch,
one `driver.sh script` per journey, so `journey.sh status` then says which
journeys work on that build. Its failures are reported, not locked on; report
them to the user. Never set `MD_SWEEP` yourself: the hook refuses it.

A draft includes a promoted journey by its bare name (`include 00-login.journey`),
so it reaches its start screen the way the rest do and needs no change when
promoted. When a draft passes in full, tell the user and give them the command;
promotion is theirs, and the hook refuses it from a session:

```sh
~/.claude/skills/maestro-drive/bin/promote.sh 15-edit-basket            # new
~/.claude/skills/maestro-drive/bin/promote.sh 03-add --replace          # repaired
```

Format, the failure output, and a worked six-file example:
`reference/journeys.md`.

## Keep the app notes

Everything measured about a specific app goes in the project's own notes file,
created from a template:

```sh
$SKILL/bin/notes.sh init      # writes maestro/app-notes.md from the template
$SKILL/bin/notes.sh path
```

`bin/init.sh --write` does this as part of setting a project up, so a project
that starts with nothing ends up with the file, the headings and the rules for
filling them in.

**Two kinds of finding do not belong here, and each has its own home.** The app
notes are read at the start of every session, so they have to stay short —
every entry that is not about driving *this app* dilutes the ones that are.

- A finding that would still be true of a **different app** — something about
  Maestro, iOS, or the driver — is not app-specific. Put it in the project's
  `maestro/tooling-findings.md`, not under an app heading. The test is not "does
  it mention Flutter" but "would it still be true of another app". (When
  something like that is worth folding back into the skill for every project,
  that is a person's job from the source repo, never a project session editing
  the symlinked skill — see item 17.)
- A finding about what is **wrong with** the app — a bug, a wrong value, a
  handler that does nothing — is not a driving measurement. It belongs in the
  project's bug or test findings, not here. The app notes are *how to drive* the
  app, not *what is broken in* it.

When unsure, `tooling-findings.md` is the safer home: this file is the one that
must not grow unreadable.

**It is read at the start of every session, so its size is everybody's
problem.** `bin/preflight.sh` prints the line count and says when it is past the
threshold; `bin/notes.sh archive` opens a dated archive beside it and lists the
entries that look superseded. It moves nothing by itself — only a person can
tell a superseded measurement from a current one, and a wrong note somebody has
already acted on is worth keeping findable. One project's notes reached 1,302
lines before anything measured them.

**Nothing writes to it for you.** Append at the moment of the finding, with one
command, before the next action:

```sh
$SKILL/bin/notes.sh add "bounds" "Dropdown row reported y=91, true y=259 — overlay offset 168pt; Maestro taps y=115."
$SKILL/bin/notes.sh add "screen quirks" "Search screen: keyboard covers below y=538; rows under it take the tap."
```

The section is matched by case-insensitive substring, so a rough name finds the
right heading, and an unknown one starts a new section. Entries are dated.

**Write one whenever any of these happens** — this is the checklist, not a
habit to remember:

- a tap or a resolve failed and you worked out **why**
- you found a label or pattern that works, and copied it verbatim
- you measured something that will be needed again: a frame, an offset, a
  timing, a threshold
- you tried something that did **not** work, so nobody tries it again
- you established what a reset actually does on this app
- a journey unit reached a working state — record it in the Journeys table

The bad run is when this matters most and when it is most likely to be skipped.
If you are three failures deep and have just understood one of them, that
understanding is the note.

What goes in it:

- A number read off the device, together with the reading that produced it.
- A label copied verbatim from the hierarchy.
- A behaviour seen, with how well it is known — see below.
- A thing tried that did not work, so it is not tried again.

**Every note says how well it is known**, and `bin/notes.sh add` will not write
one without it: `--measured`, `--once`, or `--inferred`. Five notes have turned
out to be wrong and every one was written from a single sighting stated as a
fact — two of them lived in this skill's own example notes and taught a method
that does not work. A note carrying `seen once` is a lead: check it before
relying on it, and promote it to `measured` when it holds.

**A note that contradicts what is on screen is corrected in place, then, before
carrying on.** Not worked around, not left for the end of the task. Mark the
original wrong, add the correction as its own note with what was measured, and
leave the wrong version visible — the next reader has probably already acted on
it.

What stays out: anything not actually run; anything true of Maestro or iOS
generally, which belongs in this skill's `reference/` instead; screenshots as
evidence for positions; and credentials.

**A credential goes in `.maestro-drive.conf` and nowhere else.** That file is the
one a project keeps out of version control — the journeys, the flows and the
notes are all committed. Anything named `APP_*` in the conf is exported, so a
journey says `${APP_PIN}` and the value stays in one gitignored place:

```sh
: "${APP_PIN:=1234}"             # .maestro-drive.conf
type "^Passcode$" ${APP_PIN}     # the journey
```

`bin/notes.sh add` refuses a note containing one, and `bin/secrets.sh check`
searches everything git would commit for a value that got in another way.

**Establish first whether the app reports bounds correctly** — the template
opens with that check, because it decides whether Maestro selectors can be
trusted at all, and everything else follows from the answer.

`reference/apps/example-app.md` is a filled-in example of what one looks like
after two days on an app whose bounds cannot be trusted. Its measurements are
real; every name and code in it is invented, because nothing app-specific ships
with this skill.

## Reference

Read the one that matches the problem; none of them are needed up front.

**Where this skill lives, and where to write a finding about it.** The source is
the `maestro-drive` git repo, whose `skill/` directory is this one.
`~/.claude/skills/maestro-drive` is either a symlink to that `skill/`
directory (`./install.sh --link`) or a copy of it taken from a release tarball
(`./install.sh`). Check which before editing:

```sh
readlink -f ~/.claude/skills/maestro-drive
```

**If it is a copy, anything you write under the `~/.claude/skills` path is
thrown away by the next install** — and a `find` under `~/.claude` does not
follow a symlink either, so the source can read as missing rather than as
elsewhere. Under the old `ship.sh`/`build/` arrangement that led to findings
written into `build/…/reference/`, and a rival `BACKLOG.md` created because the
real one looked gone. `./install.sh --link` is what removes the
trap, because then the live path and the checkout are the same directory.

A change wanted in this toolkit goes in that repo's `BACKLOG.md`, appended and
numbered on, with the measurement next to the claim. Check for an existing item
first and add a sighting to it rather than a new number. Do not edit `bin/` to
fix it yourself.

| file | when |
| --- | --- |
| `physical-device.md` | a USB or wifi iPhone — what must be true first, signing, the driver, the tunnel |
| `reference/setup.md` | installing this on a new machine — Mac prerequisites, SSH config and proxy routing, hosts, settings, MCP registration |
| `reference/driving.md` | the method in full — reading state, selectors, wrong bounds, batching, preflight |
| `reference/driving-discipline.md` | how to *use* the toolkit well — the rules with their evidence, and where the next skill-usage lesson goes (here, not a project's memory) |
| `reference/journeys.md` | the journey file format, and how to split one into units |
| `reference/driver-api.md` | the driver's undocumented HTTP API, and what Maestro does to bounds (nothing) |
| `reference/maestro-notes.md` | Maestro's own surface: commands, mechanisms, config, CLI flags, YAML traps |
| `reference/connection.md` | SSH, the sandbox proxy, relays, what survives a call |
| `reference/app-notes-template.md` | the template a project's own notes are made from, and the rules for what goes in |
| `reference/apps/example-app.md` | a worked example of filled-in app notes, with invented names |
| `docs/pages/` | a 163-page mirror of the Maestro documentation (2.12.1). Grep it; there is no route to the internet from here |

## Scripts

| script | does |
| --- | --- |
| `bin/init.sh` | detect candidates, write `.maestro-drive.conf`, lay out `maestro/` |
| `bin/notes.sh` | create, locate, append to or archive the project's app notes |
| `bin/journey.sh` | edit a journey with a replace that fails loudly when it does not match; `new`, `draft`, `status`, `export`, `sweep` |
| `bin/export-flow.py` | a promoted journey as a Maestro flow, for `journey.sh export` (item 100) |
| `bin/secrets.sh` | has a credential from the conf escaped into a committed file? |
| `bin/update-notice.sh` | runs when this skill loads: once per session, says if Maestro or this toolkit has a newer release |
| `bin/docs-check.sh` | is the bundled docs mirror still the installed version? |
| `bin/docs-refresh.sh` | re-download the mirror (runs on the Mac) |
| `bin/drivers.sh` | a driver per simulator, each on its own port — list, up, down, ports, rig |
| `bin/device.sh` | start a physical iPhone's driver and register it, so `driver.sh` can drive it |
| `bin/driver.sh` | the driver API: read, resolve, tap, type, swipe, run journeys |
| `bin/resolve.py` | label pattern -> true point (used by `driver.sh`) |
| `bin/jtok.py` | split a journey line into arguments, then expand `${VAR}` in each |
| `bin/typed.py` | did the text `type` sent actually land on screen? |
| `bin/fieldvalue.py` | what does the field at a point hold? `clear` and `type` read it back with this |
| `bin/tree.py` | render a view hierarchy as an indented tree (used by `driver.sh`) |
| `bin/watch.py` | sample a list until it changes, and say what changed (used by `driver.sh watch`) |
| `bin/img.sh` | crop, rotate and shrink a PNG, on whatever tool the machine has |
| `bin/build.sh` | build the app on the Mac and install it — **never unprompted**; `--detect` only reads; in a session only the commit the user confirmed (item 187) |
| `bin/wall.sh` | every booted simulator, live, on one page — start, stop, status, log, label |
| `bin/viewer.sh` | find the live Maestro viewers and republish one; not for watching |
| `bin/preflight.sh` | one SSH call: repo, is the installed app the code under test, driver, dev session, the confirmed build |
| `bin/confirm-build.sh` | confirms the installed build as the one journeys may run on (item 182): from a session only with `--said '<the user's words>'` (item 194); `--source <ref>` confirms the commit `build.sh` may build (item 187) |
| `bin/unlock.sh` | run by the user: lists and clears journey locks (item 181) |
| `bin/promote.sh` | run by the user: runs a draft on the confirmed build and promotes it on a full pass (item 191) |
| `bin/journeyrec.py` | the journey record: results by content hash, promotions, `journey.sh status` (item 191) |
| `bin/publish.sh` | republish the app's debug endpoint after a restart |
| `bin/runner.sh` | which framework and platform modules are in use — `which`, `detect` |
| `bin/net.sh` | what the app requested and what came back |
| `bin/mac.sh` | run anything on the Mac with Java and Maestro on PATH |
| `bin/flow.sh`, `bin/hier.sh`, `bin/shot.sh` | Maestro CLI paths, for a real flow or a Maestro artifact; in a session `flow.sh` runs only an exported flow (item 192) |
| `bin/bench.sh` | re-derive the timing numbers after a Maestro upgrade |
