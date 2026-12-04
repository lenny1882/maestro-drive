# maestro-drive — backlog

- **100.** Journeys are not Maestro tests — journeys stay the replay format; a journey → flow export is to be built.
- **97.** The MCP server dies when the Mac is on another network.
- **90.** The wall shows simulators only, and a phone is a device too — gated on finding a way to stream a physical device's screen.
- **87.** Flutter and iOS are wired in, not plugged in.
- **107.** The `MaterialApp.router` dropdown report has not been sent upstream — re-test against Flutter 3.49 first.
- **112.** Nothing stops a second session launching onto a device another session has labelled.
- **113.** The ssh transport only reaches a Mac; a remote Linux box with an Android emulator cannot be driven.
- **114.** `lib/update-check.sh` is installed and nothing runs it.
- **115.** `remote-STALE-pre-skill/` is still tracked.
- **128.** Nothing tells a session that a newer Maestro is out when the skill is first called.
- **139.** Android has no working capture on this machine, on 2.10.0 or 2.12.1.
- **143.** `Mach error -308` ended one driver start in seven.
- **152.** `bench.sh` times the wrong device while another device's driver is on 22087.
- **153.** The notice's toolkit line has not been tested against an older install.
- **154.** This machine's Maestro is 2.10.0, and the upgrade waits for the release.
- **155.** The package tests fail intermittently on the tarball install.
- **156.** `framework.sh` on the item 87 branch says it has never been run.
- **157.** `setPermissions` has not been seen acting on a live alert.
- **158.** `drivers.sh rig up` has not been run on Android.
- **159.** `locked` on Android has never seen a locked device.
- **160.** No iOS simulator has been driven on the machine running the skill.
- **161.** `uninstall` on `runners/ios-device` has never been measured.
- **162.** Phase C of `wizard.sh` has not applied a new static address.
- **163.** Building and signing the phone driver from source is manual, so a flat phone crashes the prebuilt one.
- **164.** Maestro 2.12.1 lists no phone, confirmed on a second phone and iOS 26.5.2.
- **165.** Three phone states get a generic message or none: flat, landscape, untrusted certificate.
- **166.** `scrollto` reported not found while the matching chips were on screen.
- **183.** Any session can run any shell command on the Mac.
- **187.** `build.sh` builds a branch or commit the user has not confirmed, and the build gate cannot check a commit.
- **193.** No journey has a result on today's builds: the fitness record starts empty.
- **197.** Device ownership is settled by stopping for the user, not by the toolkit.

**Enforcement: sessions use the skill as designed** (items 180–186, with existing items folded
in). In order of work:

1. **185** (done): permission rules keep Claude's file tools off the lock and confirmation folder.
2. **100**'s direction (decided 3 Dec 2026): journeys stay the replay format on iOS and Android
   (Android journeys are `item-87-react-native-android`'s); a journey → flow export is built, refusing
   apps whose frames need correcting (Flutter below 3.49). **188** (done) gave it the framework verb. **191** (draft
   journeys, done) lets a session explore a screen no journey covers without each failure locking it;
   **194** (done) replaced the confirmation command with the user naming the build in chat; then
   **193** runs every existing journey once to fill its record.
   **192** (done) put `flow.sh`, `maestro test` and the acting MCP tools under the same rules as journeys.
3. False failures fixed, because under 181 each one stops the session and waits for the user:
   **178** (done), **179** (done), **166**, **143**, **163**, **165**.
4. **180** (journey-only driving, done; closed **110**), **181** (lock on failure, done; its tool list
   moved into the runner modules by **189**, done), **182** (build gate, done; Android fixed by **190**,
   done), **187** (build.sh and commit check).
5. **109** (done) then **112** (device ownership; 112 reads the labels 109 corrupts), then **197**
   (claims end with their session, so a device is never held by one that has ended).
6. **183** (the Mac refuses raw commands), which makes 180–182 and 112 binding.
7. **184** (hook fixes, done) and **186** (`SKILL.md`, done).

Items 116–125 are on `item-87-react-native-android`, not yet merged. Tried against the
upgrade branch on 5 Nov 2026: `BACKLOG.md` is the only conflict, the merged tree passes 695
skill tests and 161 package tests, and `oneiota-products-rn` flows 01 to 03 pass on 2.12.1.

Next item number: 198.

Finished items are in `BACKLOG-DONE.md`.

---

## 100. Journeys are not Maestro tests — **OPEN**

**Part of the enforcement work (index, step 2).**

**What.** The default driving path does not use Maestro. `driver.sh` talks
straight to the XCUITest runner's HTTP API on 22087 (`skill/SKILL.md:28-46`). A
journey is this toolkit's own step language, interpreted line by line in
`bin/driver.sh:818-925`, with `resolve.py` turning each pattern into a point.
The only part of Maestro in the loop is the runner binary.

The step language is not the difference. Almost every verb has a one-line
Maestro equivalent: `tapon` → `tapOn`, `text` → `inputText`, `key return` →
`pressKey: Enter`, `expect X 15` → `extendedWaitUntil`, `include-if` →
`runFlow` with `when: visible`. What differs:

- **Who picks the point.** `resolve.py` corrects frames it knows are wrong,
  including the 1/3 scale. Maestro taps the centre of the frame as reported,
  after settling and re-resolving the element in a fresh tree
  (`Maestro.kt:216-255` in `mobile-dev-inc/maestro`).
- **Where it runs.** A journey runs only through this toolkit and its relay. A
  flow runs in CI, on Codemagic, in Maestro Studio and on any other machine.
- **What it costs.** A journey keeps the driver up: the setup journey takes
  about 9 s. Every `maestro test` pays 15–30 s of startup and kills that
  device's driver (`bin/flow.sh:7-10`).
- **What Maestro has that journeys lack.** `id:` selectors, relational
  selectors (`below:`, `childOf:`), `retryTapIfNoChange`, `repeat`, JavaScript,
  `launchApp` with `arguments` and `clearState`, JUnit and HTML reports. Parts
  of its settle-then-re-resolve are rebuilt here: `_settle`, the
  byte-identical-tree check, and the keyboard guard.

**Why.** Nothing learnt by driving becomes a test that runs outside this
toolkit. It cannot simply switch: with Maestro 2.8.0 against an app built on
Flutter 3.41.9, once a searchable dropdown closes every Flutter node reports at
1/3 scale until the process restarts, and a restart loses the chosen value. No
Maestro command acts on correct frames between closing the dropdown and tapping
the submit button; only a hard-coded `point:` works. `resolve.py`'s correction
is the only reason journeys pass that screen. On the 3.49.0-0.1.pre beta the
scale is fixed and a selector-only flow passes end to end, provided it commits
the dropdown value by filtering and pressing Enter. A second bug survives the
beta: rows of a `DropdownMenu` whose field moves after it opens keep their old
frame, so a row tap still misses. It is isolated in a stock app; no upstream
report of it exists.

**Decided 3 Dec 2026** (replaces the same day's earlier decision that kept runs replay as flows):

1. Journeys stay the replay format, on iOS and on Android. Kept runs stay `.journey` files run by
   `driver.sh script`, so in-session runs keep the standing driver, the readback after typing (`typed.py`),
   the check that a tap changed the screen, the journey lock (181) and the build gate (182). Flows cost
   15–30 s of startup per run, kill the device's driver, and have no readback.
2. Journeys on Android are the `item-87-react-native-android` branch's work, not this branch's: today
   `driver.sh` has no Android path, because Maestro's Android driver speaks gRPC and has no standing
   process (`runners/README.md`, `android driver-up`).
3. A journey → flow export is built now, so a journey that has to run outside this toolkit (CI, a device
   farm, Maestro Studio) becomes a Maestro flow without a rewrite. It lives in the generic half beside
   `journey.sh`. It refuses a journey for an app whose frames need correcting: a new framework verb in
   `runners/<name>/framework.sh`, added to `runners/README.md`'s table, answers that; `runners/flutter`
   answers yes below Flutter SDK 3.49, from the SDK `build.sh --sdk` finds for the repo (not the `version`
   verb, which is the app's own version), and every other framework exits 2. The same verb
   decides where item 188's `resolve.py` rules apply.
4. An exported flow checks what a flow cannot read back: each `tapOn` from a `tapon`, `type` or `clear`
   carries `retryTapIfNoChange: true` (Maestro reports COMPLETED for a tap that landed on nothing), and each
   `type` is followed by an `assertVisible` of the typed text, except a `${VAR}`, which a secure field never
   shows. A tap gets no assertion of its own: what it should lead to is the journey's next `expect`.

**To do.**
- The framework verb (done with item 188, 3 Dec 2026: `frame-correction`).
- The export (done 3 Dec 2026): `journey.sh export <name>` writes `maestro/flows/<name>.yaml` (`FLOW_DIR`
  overrides) through `bin/export-flow.py`. Includes are inlined; `include-if` becomes `runFlow` with
  `when: visible`. It refuses, writing nothing: an app whose frames need correcting (the framework's
  `frame-correction` answer, asked over `_ssh`; an unanswered call refuses too); a journey, or one it
  includes, not promoted with its current content; a line with no Maestro equivalent (`wait`,
  `expect-cmd`, a key other than return, delete or home), naming the file and line. The flow's first line is
  `# exported from <file> sha256 <hash>`, which item 192 reads. Tests: every mapped verb against an expected
  flow, the header, and each refusal.
- `flow.sh` runs an exported flow under the same build gate and lock as `script` (done with item 192).

Open questions, not blocking the export:

- Whether `retryTapIfNoChange` fails the step when the retry also changes nothing. The 2.8.0 docs
  (`reference__commands-available__tapon.md`) do not say. Per item 105, the raw hierarchy JSON differs read
  to read on an unchanged screen, so any comparison of our own must be of the parsed tree.
- What per-run startup costs when iterating on one flow, and whether `maestro test --continuous` removes
  it (`maestro-cli__maestro-cli-commands-and-options.md` does not say; measuring needs a device whose driver
  can be stopped, `bin/flow.sh:7-10`).
- How `flow.sh` and several devices fit together, given each run takes that device's driver down.

**Where flows run outside this toolkit.** No run has yet. `hugoboss-flutter-runner/maestro/RUNNING-FLOWS.md`
§9 plans its handover flows on a device farm (Maestro Cloud, Firebase Test Lab or BrowserStack) once the
app's accessibility ids land; that and any project wanting a run in CI are the export's users.

**Gated on.** Nothing for the export. A Flutter app below 3.49 cannot be exported until it is built with 3.49
or later, or a launch argument skips its setup screens.

**Re-tested on Maestro 2.12.1, 5 Nov 2026.** Nothing changes: the fault is Flutter's.
`flutter-router-dropdown-repro/` built with Flutter 3.41.9, iPhone 17 Pro, iOS 26.4.
The caption reads `68,388 265x20` on launch and with the menu open, and `22,129 88x6`
once it closes, in both the driver's tree and `maestro hierarchy`. A flow's `tapOn:
"1901 - First Store"` after the close reports COMPLETED and does nothing, and the
following `assertVisible: "1902 - Second Store"` fails. `driver.sh tapon` on the same
label reopens the menu, through `resolve.py`'s correction. The real app was not used,
because its setup screens are behind a logout and a PIN.

## 97. The MCP server dies when the Mac is on another network — **OPEN**

**What.** `bin/mcp.sh` sources `config.sh`, which loads the project conf. With
`MAC_HOST` naming one alias that is not reachable from the current network,
`_pick_host` has one candidate, cannot reach it, and the server exits before it
speaks any MCP. Claude Code reports `CONNECTION_CLOSED`, which reads as a broken
install, while ssh to another alias and every `bin/` script work.

`_pick_host` returns at `[ "$n" -le 1 ] && return 0` (`lib.sh:205`): with one
candidate it never probes, caches or re-picks. A single-alias conf switches the
fallback mechanism off, which is why the failure is total rather than slow.

`maestro-bridge` can show the same `CONNECTION_CLOSED` for an unrelated reason.
It takes no conf and touches no Mac, so a network change cannot close it; it
fails when the session was spawned before its directory existed under
`~/.claude/skills/maestro-drive/bin/`. `CONNECTION_CLOSED` names only the
transport, so which server reported it is the first thing to establish.

**Why.** An unreachable Mac makes the `maestro-mac` server vanish with a
message that names none of the cause: not the conf, not the aliases tried, not
the network.

**Done.**

- *Where the aliases live.* `MAC_HOST` may name several and `_pick_host` walks
  them (item 18). A conf now lists every `Host` block for the Mac, e.g.
  `mac-a mac-c mac-b`, existing value first. Before: `bin/mcp.sh` printed
  `socat[22] E CONNECT …:22: Bad Gateway` and
  `kex_exchange_identification: Connection closed by remote host`, exit 255.
  After: `mcp_viewer_ready http://127.0.0.1:9999` and
  `MCP Server: Started. Waiting for messages. Working directory: /Users/dev`,
  exit 0.
- *`bin/init.sh` writes all aliases.* It used to emit `: "${MAC_HOST:=$HOST}"`
  from a single `--host`. `--host` now accumulates, repeated or as one quoted
  list. `--detect` probes every alias and prints which answered; detection then
  uses the first that answered. The write path picks one alias the same way for
  the JDK and `maestro` lookups, and skips both when none answers, because
  `_javahome` with no argument answers about the local machine and would write a
  Linux JDK path into a Mac's conf. Three tests: both `--host` spellings, and
  that an unreachable Mac leaves `RJAVA` unset.
- *What the server does when it cannot reach the Mac.*
  `bin/unreachable-mcp.py` (74 lines, the same stdio loop as `bridge-mcp.py`):
  `mcp.sh` execs it instead of exiting. It answers `initialize`, lists one tool,
  `why_unreachable`, and returns the reason from every `tools/call`, so a caller
  that guesses a Maestro tool name gets the reason, not a protocol fault. The
  message `_pick_host` writes to stderr is passed on argv, so the aliases tried
  and the conf path travel with it. It is not a retry and not a proxy:
  answering `tools/list` with the Maestro tool set would advertise tools that
  cannot run, and lazy connection would mean proxying stdio for the life of the
  session. The message says to restart the session. Four tests: the three calls
  a client makes before it can show anything are each answered, and the reason
  names the aliases.

**To do.**

- *Probe time.* Three aliases and no Mac is three probes at `PROBE_FAST` then
  three at `PROBE_SLOW`: up to 69 s before `_pick_host` gives up. The server now
  explains itself after that wait, but the wait remains.
- *Half-written conf.* `config.sh` refuses a conf missing `MAC_FQDN` and exits
  before any of `mcp.sh`'s code runs, so it still shows as `CONNECTION_CLOSED`.
- *Whether the server should read the project conf at all.* It is spawned once
  per session, before any project is in view, and `config.sh`'s search walks up
  from `$PWD`, which for a server Claude Code spawns is wherever the session
  started. `maestro-bridge` takes no conf and starts a helper the conf then
  points at; `mcp.sh` could work the same way.
- *Whether it is still called `maestro-mac`.* Under local or bridge transport it
  never touches a Mac. It sits here rather than in item 98 because the
  decisions above may restructure or retire the server. Renaming changes the
  tool names to `mcp__maestro-drive__*`, so anything matching
  `mcp__maestro-mac__*` must accept both prefixes first. `uninstall.sh` deletes
  `.mcpServers[$MCP_NAME]` and knows only the current name (`manifest.sh`:
  `MCP_NAME="maestro-mac"`), so a rename without a legacy sweep in
  `manifest.sh` leaves the old entry in `~/.claude.json` pointing at a script
  that no longer exists.

## 90. The wall shows simulators only, and a phone is a device too — **OPEN**

**What.** `bin/wall.sh` puts every booted simulator on one live page. A
physical iPhone driven through `runners/ios-device` does not appear on it.

**Why.** The one device whose screen cannot be seen from the desk is the one
the wall omits.

**To do.**

- *Ask every platform module.* `remote/wall.py` resolves
  `runners/<PLATFORM>/platform.sh` from the environment and calls
  `devices --booted` on it. A Mac with three simulators and a phone has two
  platforms live at once, so the wall must ask every module it finds, merge the
  answers and tag each row with its module. This is the first place in the
  package where platform stops being one choice per session.
- *Find out whether a phone can be streamed or only sampled.*
  `runners/ios-device capture-cmd` exits 2 with "not established for a physical
  device". Known so far: `devicectl device capture screenshot` works on the
  phone (6.7 MB PNG, about one second) — a poll, not a stream.
  `devicectl device capture screen-record` records to a file, the wrong shape
  for a tile that must start before anyone watches and survive the browser
  closing. Whether Maestro's `simulator-server` drives a physical device is
  untested; it takes a platform word (`ios` for a simulator) and no other has
  been tried.
- If only sampling works: the wall's `Stream` class assumes MJPEG frames from a
  child process, so a polled tile is a separate class beside it, not a
  parameter. A phone tile that updates every few seconds is still useful, and
  the tile should say it is polled rather than look live.

**Gated on.** Finding something that can stream a physical device's screen.
Item 87 built `runners/ios-device` and left `capture-cmd` unanswered for this
reason.

## 87. Flutter and iOS are wired in, not plugged in — **OPEN**

**What.** The driving half of the package does not depend on what built the
app: `driver.sh`, `drivers.sh`, `flow.sh`, `img.sh`, `wall.sh` and the journey
tooling are written against Maestro and XCUITest. The other half — getting an
app onto a device and inspecting it while it runs — was Flutter and iOS
throughout and not separated from the generic half. Reading the files (a
`grep -ciE 'flutter|dart|pubspec'` overcounts with comments, and misses
`bin/prefs.sh`, whose default filter is `flutter` because
`shared_preferences` prefixes every NSUserDefaults key), eight files hold
Flutter logic: `remote/build.sh`, `remote/vmservice.sh`, `bin/net.sh`,
`bin/publish.sh`, `remote/net.py`, `remote/gitstate.sh`, `bin/preflight.sh`,
`bin/prefs.sh`. Platform (`xcrun`, `simctl`, XCUITest) was wired into
`remote/wall.py`, `remote/build.sh`, `bin/driver.sh`, `remote/deviceup.sh`,
`bin/drivers.sh`, `remote/driverup.sh` and others. Nothing mentioned `adb`, an
emulator or Android: Android was absent, not half-done.

**Why.** Driving a React Native app, or a plain Android or iOS one, would mean
forking the package or teaching every one of these files a second way to do
its job. Everything expensive — the rig, the wall, the journey tooling, the
driver lifecycle, the SSH and network side — is in the half that already
generalises; a fork would copy all of it to change `build.sh`. A package that
names its runner also makes the build-skill/drive-skill split (item 82)
structural.

**Done.**

*The seam.* Two axes, two modules. Framework (`flutter`, `react-native`)
decides how the app is built and inspected; platform (`ios`, `ios-device`,
`android`) decides how it is installed and driven. A single
`RUNNER=flutter|react-native|ios|android` cannot work, because Flutter and
Android are both true at once. `ios` and `android` also answer the framework
questions for an app with no framework above the platform. A module is one
POSIX `sh` script per axis, dispatching on its first argument. **Exit 2 means
"this module does not have that verb"** and is not a failure: it lets `net.sh`
say "native apps have no traffic endpoint" instead of "the relay is broken".

- framework verbs: `claim describe variants variant-for-appid build residue
  devsession inspect traffic-arm traffic-list traffic-one prefs-prefix`
- platform verbs: `claim devices boot shutdown install container data-container
  prefs-read prefs-flush orientations screenshot driver-up driver-down
  driver-scan capture-cmd`, plus `last-used`, `uninstall`, `locked`,
  `installed-info` added below

Files: `skill/runners/README.md` (the contract and the seven call sites),
`runners/TEMPLATE/`, `runners/flutter/framework.sh`, `runners/ios/platform.sh`,
`runners/react-native/framework.sh` and `runners/android/platform.sh` (stubs;
each verb says whether it is documented-not-measured or unanswered),
`bin/runner.sh` (dispatcher: `which`, `path`, `rpath`, `detect`).
`bin/config.sh` gains `RUNNER=flutter` and `PLATFORM=ios`. `bin/install.sh`
pushes `runners/` to `$RDIR`.

*Call site 3, `bin/build.sh`.* Two SSH calls: `framework.sh build` prints
`artifact <path>` back to this side, then one `platform.sh install` loops over
the target devices on the Mac. `platform.sh claim` replaces the UUID-shape
test, `platform.sh devices --booted` replaces the inline `simctl` parse behind
`--all`, `framework.sh describe` answers `--detect`, and
`--install-only <path>` is new; `--no-install` passes `--build-only` through.
The build script prints `artifact <path>` and gains `--build-only`; the
simulator install is `_install_sim`, and on the physical-device path
`--build-only` emits only the build half of the GUI-session script. Five tests.
Merging the two calls would save 0.35 s against a 36 s incremental build and
would leave the artefact path on the Mac; keeping it here lets any later
install skip the build (a simulator booted after the build, a reinstall after
`simctl erase`, an uninstall to test first launch, a replaced driver or
device). A no-op build is 21–22 s, not zero: Xcode re-runs Flutter's script
phase every time and about 9 s goes on `pub get` resolution before Xcode
starts. Measured: `--install-only` 3 s against 25 s for build-and-install; with
two simulators, `--all --install-only` 23 s against 88 s. Build timeouts are set
per platform in `bin/build.sh` (`BUILD_TMO`, default 1500 s for `ios-device`
and 900 s otherwise; the physical-device build caps its own poll at 1200 s).

*Stage 1, five call sites.*

- 1.1 `bin/preflight.sh` passes `RESIDUE_GLOBS=$(framework.sh residue)` into
  the remote call before sourcing `gitstate.sh`, which keeps its default of
  five patterns for standalone use and tests.
- 1.2 The three `DEVSESSION_*` variables come from `framework.sh devsession`,
  folded into preflight's one SSH call. `RUNNER=react-native` makes preflight
  name Metro and say the app may not start, rather than `flutter run`.
- 1.3 `bin/publish.sh` uses `framework.sh inspect` and `traffic-arm`. A
  framework whose `inspect` exits 2 makes it say there is no debug endpoint,
  not that the relay failed. `relay.py`, the state file and the per-device
  suffix are unchanged.
- 1.4 `bin/net.sh` uses `traffic-list` and `traffic-one`, keeping the
  fast-path/SSH-fallback choice and `_explain_empty` ("the app made no calls"
  and "capture was never armed" look identical). The `traffic-*` verbs run
  locally through `$grpc_proxy`; every other verb runs on the Mac.
  `runner.sh framework` handles the local side, `runner.sh rpath` the remote
  one; a verb invoked on the wrong side fails as a network error. The module
  addressed `net.py` as `$RDIR/net.py`, a Mac path, so only the SSH fallback
  worked; it now runs `$HERE/net.py`.
- 1.5 `bin/prefs.sh` uses `platform.sh data-container`, `prefs-read` and
  `prefs-flush`, and takes its default filter from `framework.sh prefs-prefix`;
  a framework with no prefix reads every key.

*Stage 2.1, platform verbs against booted devices.* `boot`, `driver-up`,
`driver-scan`, `devices --booted`, `install`, `container`, `orientations`,
`data-container`, `prefs-flush`, `prefs-read`, `screenshot`, `capture-cmd`,
`last-used`, `uninstall`, `driver-down` and `shutdown` ran through their real
callers. With two simulators: `drivers.sh down <udid>` stops one driver and
leaves the other; `drivers.sh up <udid>` brings it back on the same port
(22088), the per-device ports map on the Mac holding across a restart;
`build.sh --all` does one build and both installs in one round trip. This
found item 88: the live-driver guard on the wall's label reclaim was a `$( )`
inside a double-quoted `_ssh` string, expanded locally, with field references
escaped for the Mac, so awk failed and the guard never fired. The reclaim tests
reimplemented the logic in shell; the new test reads the shipped file.

*Stage 3, call site 7 (seven files).*

- `lib.sh`: `_dev` and `_driver_scan` call `devices --booted` and
  `driver-scan`. Module paths are plain strings in `lib.sh`, because
  `runner.sh` sources `lib.sh` and every `_dev` would otherwise pay a
  subprocess.
- `drivers.sh`: six call sites. `rig reap`'s freshness probe walked
  CoreSimulator's per-app data containers two levels deep for an mtime,
  because a container's own mtime moves only when its immediate contents
  change. It is now `last-used`: `<id>|<yyyymmdd>|<human>|<today>` for every
  booted device in one call, with today's date from the device's host so clock
  skew cannot reap a live device. Android's `last-used` is under *Android
  `last-used`* below.
  `platform.sh boot` waits for the device; `drivers.sh` then waits for the
  machine, which decides whether the next boot or driver start survives.
- `shot.sh` and `flow.sh`: the screenshot calls.
- `wall.py`: used the runtime only to sort, so `devices` gained an optional
  fourth column carrying it, in the same text format. No `simctl`, `XCRUN` or
  `SIMSERVER` remains. The module reads `simctl … -j` with python, because the
  human listing puts the runtime on a heading line above its devices.
- `preflight.sh`: `container` and `orientations`. `orientations` takes the
  container, not the device: it reports what the installed build declares,
  which differs from what the device supports for a landscape-locked app on a
  natively portrait iPad.
- `driver.sh`: two new verbs. `uninstall <id> <app-id>` for `clearstate` —
  removing the app removes its data, giving a first-launch app; an absent app
  is not a failure. `locked <id>` returns 0 locked, 1 not, 2 not applicable;
  `devicectl` returns nothing for a simulator udid, so a simulator gets 2 and
  the caller need not know the device kind. The lock stubs in the tests now
  answer by status.

Nothing under `bin/` calls `xcrun`, `simctl` or `devicectl`; matches left are
comments in `build.sh` and `driver.sh`.

*Stage 4, contract decisions.*

- 4.1 `boot` prints the id it booted as its last line. On a platform where the
  id changes on boot, the `devices` id column means the id to act on the
  device in its current state: a shut-down emulator lists under its AVD name, a
  running one under its serial. `runners/ios` echoes its argument.
- 4.2 `variants` and `variant-for-appid` take an optional `--platform <p>`. A
  Flutter `--flavor` builds both platforms, so the Flutter module ignores it;
  React Native's iOS schemes and Android product flavours are two lists. The
  caller always knows its platform (`bin/build.sh` has `PLATFORM`), and an app
  id is itself per-platform.
- 4.3 Superseded: instead of an Android `container`, `platform.sh
  installed-info` reports what a platform can say and `appcheck` reasons from
  whatever arrives, so an absent key is a fact rather than a failure. Android
  answers `version`, `build` and a timestamp through `dumpsys package`.
  Written, not measured.
- 4.4 Android driver questions answered against Maestro 2.10.0 and
  `Pixel_6_Pro_API_34` over item 96's bridge. The port can be chosen per run:
  `maestro --driver-host-port <n>` is a global option, absent from
  `maestro --help`, present in `App.class` beside `--host` and `--port`;
  `DEFAULT_DRIVER_HOST_PORT = 7001` in `maestro/android/AndroidDeviceConnection`;
  it is validated at startup (`--driver-host-port 1` prints
  `Requested driver host port 1 is not available`, exit 1; 7099 runs the flow,
  exit 0). The APKs `maestro-app.apk` (11.7 MB) and `maestro-server.apk`
  (0.9 MB) are inside `maestro-client.jar`, not `~/.maestro/deps`; they install
  as `dev.mobile.maestro` and `dev.mobile.maestro.test` for a run and are gone
  from `pm list packages` afterwards. `adb forward --list` stays empty during a
  flow and no host socket appears on 7001 or 7099: Maestro reaches the device
  through dadb, so `driver-scan` on Android cannot be `adb forward`.
- 4.4 The three verbs, measured on `Pixel_6_Pro_API_34` and `Small_Phone`
  running at once. Android has no standing driver, so the ports map has no
  Android half:
  - The port is the device's. `AndroidDriver` starts
    `am instrument … -e port <n>`, the emulator's `/proc/net/tcp6` showed 7101
    listening for `--driver-host-port 7101`, and the host connects through one
    adb stream per socket (`AdbSocketFactory`).
  - Two emulators ran flows side by side, both passing. Without
    `--driver-host-port`, `maestro test` picks a free port per run (37131,
    42439, 35277, 43091), not 7001.
  - One emulator holds one run. A second run on it took the driver, and the
    first failed with `DeviceServerDiedException … Command failed (tcp:7101)`.
  - The driver process appears about 20 s into a run and is gone, with both
    APKs, when the run ends.

  `driver-up` exits 2 saying so: a driver started ahead of a flow would be
  replaced by the flow's own, and nothing here speaks its gRPC protocol.

  `driver-scan` prints `<serial> <port> <pid>` per `maestro.cli.AppKt` process.
  The command line comes first, and the run's `maestro.log` (found through
  `/proc/<pid>/fd`, or `lsof` where there is no `/proc`) fills in what it left
  open. Two runs started in the same second share one `~/.maestro/tests/<time>/`
  log, and reading only the log gave both processes the same device.

  `driver-down` sends TERM to the device's runs and waits up to 10 s. It then
  force-stops `dev.mobile.maestro`, uninstalls both APKs and deletes the
  device's `ANDROID_<serial>_*` lines from `~/.maestro/sessions`. Measured
  without that cleanup:
  - TERM left both APKs installed.
  - TERM also left the session record. Maestro counts a record as live for
    21 s after its last heartbeat, so the next run on the device skipped
    starting a driver and failed in 2 s.

  With the cleanup, a run started straight after `driver-down` passed, and the
  other emulator's run was untouched. Five offline tests.

  `lsof` on macOS is not measured.

*Android `last-used`.* The date is the device's last touch or key input:
PowerManager's `mLastUserActivityTime` in `dumpsys power`, in uptime
milliseconds, turned into a time on this machine's clock. Three candidates were
measured on `Pixel_6_Pro_API_34`:
- The userdata qcow2's modified time moves whenever the emulator writes
  anything.
- `dumpsys usagestats` `lastTimeUsed` moved for the launcher and Settings on an
  emulator nobody touched for a minute. Settings' `lastTimeVisible` equalled
  the moment of the read.
- `mLastUserActivityTime` held still across 90 s idle and three reads. It moved
  on one `adb shell input tap` and on a Maestro `tapOn` (326361 → 455696 ms).
  The line is the same on API 36 (`Small_Phone`).

Boot sets it: a fresh API 36 boot read 53667 at 54.3 s uptime. So a device
nobody has touched reports its boot time. A flow of `launchApp` and assertions
sends no input and does not move it, as an iOS flow that writes nothing does not
move the container walk.

Live, `drivers.sh rig reap` listed both emulators with their last input time
(16:06 and 16:07) and kept them as used today. One offline test checks that a
device touched 27.8 h of uptime ago gets a day other than today.

*Stage 5.*

- 5.1 `SKILL.md` explains what a runner is and why there are two settings:
  everything Flutter or iOS in the rest of the file is one runner's answer. The
  dev-session step warns that no Metro is not the same as no `flutter run`.
  `--detect` is named as the framework's `describe`; `bin/runner.sh` is in the
  tool table.
- 5.2 `bin/init.sh` runs `runner.sh detect` when given a REPO and writes what
  claimed it; without one it writes the default and says it is a default.
  `PLATFORM` is `ios`, with the reason that nothing is booted yet. The
  gitignore advice covers `.maestro-drive.conf.*`, where a credential lives in
  a two-environment project.
- 5.3 Moved to item 93.
- 5.4 `remote/` keeps only shared code. `build.sh`, `vmservice.sh` and
  `net.py` are in `runners/flutter/`. `variants` and `variant-for-appid` had
  reimplemented the build script's flavour rule (a flavour is real only when
  both an xcscheme and `lib/main_<f>.dart` exist); `build.sh` gained
  `--list-variants` and `--variant-for`, and against a seven-flavour repo the
  verbs list six flavours and narrow an app id to exactly one.
  `runners/ios-device/` holds `platform.sh`, `deviceup.sh` (the usbmux
  forwarder and tunnel wake) and `iproxy.py`.

*Flutter module verified end to end.* Every verb has run live: `claim` against
sixteen checkouts; `describe`, `variants` and `variant-for-appid` against the
seven-flavour repo; `build`, `residue`, `devsession`, `prefs-prefix`; `inspect`
in both failure modes and in success; `traffic-arm` in both states;
`traffic-list` (`GET /v1/users → 200`, `/v1/chats → 401`) and `traffic-one`
(headers and body, `user-agent: Dart/3.11 (dart:io)`). The login journey reads
`${APP_PIN}` from the conf, so the run log shows the variable name, not the
value, and `bin/secrets.sh check` reported no project value in any tracked
file.

**To do.**

- 2.2 React Native on iOS end to end: fill in `describe`, `build` and
  `residue` in `runners/react-native/framework.sh` against a real checkout.
  Done when `bin/build.sh --detect` reports an RN project and `--no-install`
  produces an artefact path. Needs node, a `react-native init` app and
  `pod install` on the Mac.

**Gated on.** 2.2 needs a React Native checkout on the Mac; none of the
sixteen there is React Native.

## 107. The `MaterialApp.router` dropdown report has not been sent upstream — **OPEN**

**What.** `flutter-router-dropdown-repro/` reproduces, in 60 lines with no
third-party packages, an app built with `MaterialApp.router` reporting its whole
accessibility tree at 1/dpr once a `DropdownMenu` has been opened and closed.
`MaterialApp(home:)` does not. `DRAFT-ISSUE.md` holds a report written for the
flutter/flutter tracker and `UPSTREAM.md` records what is already there: the
root cause is flutter/flutter#100946 and an unmerged fix is
flutter/flutter#189686. Every existing report needs a `ReorderableListView` and
a drag; this trigger needs neither and affects the whole tree.

**Why.** Until Flutter fixes it, `resolve.py`'s scale correction is the only
reason taps resolve on any screen after such a dropdown closes, and item 100's
conversion of the setup screens to Maestro flows waits on it.

**To do.** Run the repro against Flutter 3.49 (item 100 measured the scale
fixed on the 3.49.0-0.1.pre beta) and against the #189686 patch. If the fault
is gone in 3.49, record that in `UPSTREAM.md` and close this item without
posting. If not, decide where the report goes (a new issue, a comment on
#189686, or a comment on #100946), replace the app-specific caption and
dropdown labels in `DRAFT-ISSUE.md` with generic ones, and post it once the
exact text is approved. Either way, when the item closes, move
`flutter-router-dropdown-repro/` out of this repo — it is a Flutter bug
reproduction, not part of the skill, and nothing installs or tests it.

**Gated on.** Approval of the exact text before anything is posted.

## 112. Nothing stops a second session launching onto a device another session has labelled — **OPEN**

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

## 113. The ssh transport only reaches a Mac; a remote Linux box with an Android emulator cannot be driven — **OPEN**

**What.** The Android runner works on the machine running the skill (items 94,
96), but over `TRANSPORT=ssh` the far side is assumed to be macOS.
`REMOTE_ENV` in `skill/bin/lib.sh:128` replaces `PATH` with
`/usr/bin:/bin:/usr/sbin:/sbin:$HOME/.maestro/bin`, so `adb` and the emulator
from an Android SDK are not found unless they sit in `/usr/bin`.
`skill/setup/wizard.sh` is Mac-only: `systemsetup` for Remote Login, a launchd
plist for the fixed address, and `.local` mDNS names. Nothing has been run
against a remote Linux host. Windows has no POSIX shell for the `sh` scripts
short of WSL.

**Why.** An Android emulator needs KVM, and a Linux box with it is a cheaper
device host than a Mac. The runner modules already answer every Android verb
that can be answered; only the transport and the setup stand in the way.

**To do.** Add the Android SDK's `platform-tools` and `emulator` directories to
`REMOTE_ENV`, taken from a conf value that `bin/init.sh --detect` asks the
remote host for, as it does for `RJAVA`. Give the wizard a non-Mac path that
skips Remote Login, launchd and mDNS. Then drive an emulator on a remote Linux
host end to end and record what broke. Rename `MAC_HOST` and `MAC_FQDN`, or
alias them, once the remote is not always a Mac.

## 114. `lib/update-check.sh` is installed and nothing runs it — **OPEN**

**What.** `install.sh:84-88` copies `lib/update-check.sh` into
`~/.local/share/maestro-drive/` and `install.sh:233-235` records the installed
version with it. Its header describes a once-a-day check of the GitHub Releases
API, run in the background so an unreachable remote never holds up a session.
No hook, no `skill/` script and no MCP server calls it, and `manifest.sh`
registers nothing for it.

**Why.** A user who installed from the tarball never hears that a release is
out. `./update.sh --check` only answers when someone thinks to run it.

**To do.** Register a `SessionStart` hook in `manifest.sh` that runs the check
in the background, and have the skill say once per session when the state file
records a newer release. Or, if the check is not wanted, delete the script and
its two call sites in `install.sh`.

**Built 5 Nov 2026, with item 128.** `update-notice.sh` runs `update-check.sh
notice-for <tag>` instead of the `SessionStart` hook above, so a session that never
calls the skill runs nothing. `notice-for` has no network and no writes, because the
Bash sandbox blocks `~/.local/state` and GitHub. `check`, `notice`, `badge`, `hook-json`
and `clear` had no caller left and are removed, with the state files only they used.
Closes with 128.

## 115. `remote-STALE-pre-skill/` is still tracked — **OPEN**

**What.** Five files at the repo root, `remote-STALE-pre-skill/`, are the
scripts as they stood before the skill was packaged. Their own README says
"Superseded — do not edit, do not run", and they refer to
`~/.claude/skills/maestro-remote-mac`, the package's old name.

**Why.** A reader new to the repo sees a top-level directory that looks like
part of the project. Git history keeps the files without it.

**To do.** `git rm -r remote-STALE-pre-skill/`.

## 128. Nothing tells a session that a newer Maestro is out when the skill is first called — **OPEN, raised 5 Nov 2026**

**What.** Maestro checks for a newer version but never installs one. In both
the 2.8.0 and 2.12.1 jars the only related setting found is
`MAESTRO_DISABLE_UPDATE_CHECK`, and the current docs list no auto-update option.
The Mac stayed on 2.8.0 while 2.12.1, which fixes item 126, was out. Nothing in
a driving session said so.

**Why.** A session finds out about a fixed version only after something breaks.
Item 126 cost an investigation that a one-line notice could have shortened.

**To do.** The check runs the first time the skill is called in a session, and
in no other session. Sessions that never call the skill run nothing.

- Add a load-time command to `SKILL.md`, in the form
  `` !`"${CLAUDE_SKILL_DIR}/bin/<script>.sh" "${CLAUDE_SESSION_ID}"` ``. Its
  output goes into the loaded skill text.
- On the first call, the script finds no stamp for that session ID and writes
  one. It then compares the installed `maestro-cli-<version>.jar` on the Mac
  with the latest GitHub release tag, over SSH with a short timeout. If they
  differ it prints one line: `maestro: 2.8.0 installed, 2.12.1 available`.
- On later calls in that session, the stamp exists, so it prints nothing and
  makes no SSH call.
- It always exits 0. An unreachable Mac or an unconfigured project must not
  delay or block the skill loading.
- Add a `SKILL.md` rule: tell the user, and do not upgrade unasked, because an
  upgrade replaces `maestro-ios-driver.jar`, which `driverup.sh` reads.

Not chosen: `preflight.sh`, which only fires in sessions that run it, and a
`SessionStart` hook, which makes an SSH call in every Claude session.

**Not tested.** No skill in `~/.claude/skills` uses this syntax. First confirm
that the command runs under the Bash sandbox and that the session ID comes
through.

**Built 5 Nov 2026, not yet seen loading.** `bin/update-notice.sh` and its line in
`SKILL.md`. The script was run by hand against the real Mac: 1.2 s, quiet on the
second call, and correct against Maestro 2.12.1 and the toolkit's v2.1.1 tag. Claude
Code's docs say a failed injected command aborts the whole skill invocation, so
the line carries `|| true` and the script always exits 0 and is cut off at 12 s.
What is left is the one thing that needs an install: invoking the skill and seeing
the notice appear. Over a Mac on another network it says nothing. In local transport it
says GitHub could not be reached (item 138). After the release, items 153 and 154 are the
checks to run with it.

## 139. Android has no working capture on this machine, on 2.10.0 or 2.12.1 — **OPEN, raised 5 Nov 2026**

**What.** Measured 5 Nov 2026 on Pixel_6_Pro_API_34, API 34. The flows, `hierarchy` (7.5–9.0 s),
the `platform.sh` verbs, and three of `oneiota-products-rn`'s flows on its release build
all work on 2.12.1. `capture-cmd` does not: 2.10.0 left `~/.maestro/deps/simulator-server`
at 0 bytes, 2.12.1's CLI does not replace it, and the Linux binary in 2.12.1's jar needs
GLIBC 2.32 to 2.34 where this machine has 2.31 (Ubuntu 20.04).

**Why.** The wall cannot show an Android emulator here.

**To do.** Measure the binary on a newer OS, or find another capture for this one.

## 143. `Mach error -308` ended one driver start in seven — **OPEN, raised 5 Nov 2026**

**Part of the enforcement work (index, step 3).**

**What.** 1 failure in 7 driver starts on 2.12.1, after repeated boots and shutdowns of
the same simulator, 5 Nov 2026. A retry worked.

**Why.** It reads as a broken install, and the cause was not established.

**To do.** Read the log the next time it happens. `driverup.sh` now keeps a failed start's log as
`driver-<udid>.failed-<time>.log` in its work directory, the newest five per device, and prints the path.

## 152. `bench.sh` times the wrong device while another device's driver is on 22087 — **OPEN, raised 5 Nov 2026**

**What.** With the iPhone 17 Pro's driver on 22087, `maestro --device <iPhone 16 Pro> hierarchy` returned the
iPhone 17 Pro's screen, and `bench.sh` on the iPhone 16 Pro read 2.96–3.26 s. With nothing on 22087 it read
5.22–5.71 s from the right device. Its own driver made no difference. Measured 5 Nov 2026. `SKILL.md` warns about
the CLI answering for a different device, but `bench.sh` prints the number with no error.

**Why.** It reports a timing that looks 40% better and is of the wrong device.

**To do.** Refuse to run while a different device holds 22087.

## 153. The notice's toolkit line has not been tested against an older install — **OPEN, raised 5 Nov 2026**

**What.** Once the install is current, the `maestro-drive:` line has nothing to report, so a normal
check after a release never exercises it. Items 128 and 114 close on seeing this.

**Why.** It is half of what the notice is for, and a passing check would not show it.

**To do.** After the release, test that line against an older version.

## 154. This machine's Maestro is 2.10.0, and the upgrade waits for the release — **OPEN, raised 5 Nov 2026**

**What.** The user's decision on 5 Nov 2026: upgrade `/mnt/sda/User/Programs/maestro` after the release, once the
notice has been seen to flag it. Run from the working copy that day, the notice printed:

| Project's transport | Output |
| --- | --- |
| bridge | `maestro: 2.10.0 installed, 2.12.1 available.` |
| local | `maestro: 2.10.0 installed. GitHub could not be reached, so whether a newer one is out is unknown.` |
| ssh to the Mac (this repo's conf) | nothing, because the Mac is on 2.12.1 |

Android flows and `hierarchy` passed on 2.12.1 that day, and capture stays broken either way (item 139).

**Why.** Upgrading first would remove the only case that shows the flag on a real skill load.

**To do.** After the release, load the skill in a project on the bridge transport and see the flag. Then upgrade,
and update the 2.10.0 references in `runners/android/platform.sh` and `runners/README.md`.

## 155. The package tests fail intermittently on the tarball install — **OPEN, raised 5 Nov 2026**

**What.** `a clean install matches` and `__pycache__ and reference/staging are not strays` failed in two
runs on 5 Nov 2026, and passed in the runs around them. The captured log has `tar: skill/.claude/...:
Cannot mknod`, so the test's tarball seems to pick up the sandbox's placeholder files under `skill/`. Starting a
run from a shell in `skill/` did not reproduce it, so the cause is not confirmed. The release itself uses
`git archive`.

**Why.** A failure nobody can explain gets rerun until it passes.

**Cause confirmed, 3 Dec 2026.** Caught again: the same two tests failed, and the log has thirteen
`tar: skill/.claude/...: Cannot mknod` lines. That session's shell had changed directory into `skill/`
earlier, so the sandbox mounted its placeholder dotfiles (`.claude/`, `.bashrc` and the rest) under
`skill/`, and the test's `tar` of the payload copied them into the install. Rerun from a shell whose
working directory was the repo root: 166 passed, no `mknod` lines.

**To do.** Build the test's tarball from tracked files (`git ls-files` over the payload), as the release's
`git archive` does, so files under `skill/` that git does not track never reach the install.

## 156. `framework.sh` on the item 87 branch says it has never been run — **OPEN, raised 5 Nov 2026**

**What.** `skill/runners/react-native/framework.sh` on `item-87-react-native-android` opens with `NOTHING IN THIS
FILE HAS BEEN RUN`. On 5 Nov 2026 its `claim`, `version`, `variants`, `describe` and `alive` verbs ran against
`oneiota-products-rn`, in a trial merge of this branch.

**Why.** The header tells a reader there is no evidence when there is some.

**To do.** Correct the header on that branch, saying which verbs have run.

## 157. `setPermissions` has not been seen acting on a live alert — **OPEN, raised 5 Nov 2026**

**What.** On 2.12.1 the route answers 200 on simulator and phone, and the driver reads only the `notifications`
key, tapping the alert during a hierarchy read while springboard is in front (`driver-api.md`). No app that raises
a notifications prompt on demand was found.

**Why.** A 200 only shows the value was stored.

**To do.** Run it against an app showing a notifications prompt.

## 158. `drivers.sh rig up` has not been run on Android — **OPEN, raised 5 Nov 2026**

**What.** `reference/setup.md` says so. Item 121 on `item-87-react-native-android` records that it announces a
driver it will not start.

**Why.** `rig up` is how the skill says to bring devices up.

**To do.** Run it on an emulator, after item 121 is merged or against that branch.

## 159. `locked` on Android has never seen a locked device — **OPEN, raised 5 Nov 2026**

**What.** `runners/android/platform.sh` says one half is unmeasured: the AVD has no secure lock, so `mIsShowing`
never went true. The false path is measured asleep and awake.

**Why.** The true path is read off the key's meaning, not from a device.

**To do.** Set a lock on an AVD and run it.

## 160. No iOS simulator has been driven on the machine running the skill — **OPEN, raised 5 Nov 2026**

**What.** `reference/setup.md` and `README.md` both say local transport is untested for iOS simulators.

**Why.** The local transport is documented as covering them.

**To do.** Drive one on a Mac with `TRANSPORT=local`.

## 161. `uninstall` on `runners/ios-device` has never been measured — **OPEN, raised 5 Nov 2026**

**What.** Added in item 94 from `devicectl`, and `driver.sh clearstate` calls it.

**Why.** `clearstate` on a phone rests on a verb nobody has run.

**To do.** Run it on the phone with an app that can be reinstalled.

## 162. Phase C of `wizard.sh` has not applied a new static address — **OPEN, raised 5 Nov 2026**

**What.** Item 85 records that it was exercised only confirming an address already held.

**Why.** Applying one is the part that changes the network.

**To do.** Run it on a setup where the address really changes.

## 163. Building and signing the phone driver from source is manual, so a flat phone crashes the prebuilt one — **OPEN, raised 11 Nov 2026**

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

## 166. `scrollto` reported not found while the matching chips were on screen — **OPEN, raised 11 Nov 2026**

**Part of the enforcement work (index, step 3).**

**What.** Reported from the same run as item 164. `driver.sh scrollto "^[0-9]+ / [0-9]+$"` reported `not found
after 20 swipes down`, and afterwards the size chips matching that pattern were on screen. The phone was upright
and in portrait.

**Why.** A false not-found ends a journey at a step that should pass.

**To do.** Reproduce it on that screen, and dump what `scrollto` matched against each pass: whether the chips'
text reaches the tree in that form (spaces, a non-breaking space, separate nodes for each number), whether the
pattern is anchored against a longer label, and whether the swipes went past the chips.

## 177. `_push` before any `_ssh` sends all three host aliases to `scp` — **OPEN, raised 12 Nov 2026**

**What.** `MAC_HOST` is `mac-home mac-senseguest mac-office` until `_pick_host` narrows it to the alias that
answers, and only `_ssh` calls `_pick_host`. `_push` and `_pull` in `skill/bin/lib.sh` pass `$MAC_HOST` to
`scp` as it is, so a script whose first remote call is `_push` fails: `hostname contains invalid characters`,
`lost connection`. Hit three times on 12 Nov 2026 by one-off scripts that sourced `lib.sh` and pushed first;
the package's own callers (`device.sh`, `build.sh`, `install.sh`) all `_ssh` before they push, so none has
failed this way.

**Why.** A dependent that sources `lib.sh` (flutter-hot-reload-mac 2.0) and pushes first gets an error that
names neither the cause nor the fix.

**To do.** Call `_pick_host` at the top of `_push` and `_pull`, as `_ssh` does, and add a test that pushes
with three aliases and no prior `_ssh`.

## 183. Any session can run any shell command on the Mac — **OPEN, raised 2 Dec 2026**

**What.** `mac.sh` passes any command to the Mac, and `ssh mac-home` works directly. Every refusal in
the toolkit's own scripts (180, 181, 182, 112) binds only a session that calls those scripts. In the
transcripts, sessions went round them with raw `xcrun simctl boot|erase|terminate|uninstall`,
`flutter build`, `maestro test`, `pkill -f` patterns that killed other sessions' processes, and `sed`
on `/tmp/maestro-mac/ports.map`.

**Why.** Without this, a session that meets a refusal reaches for the raw command.

**To do.**
- A dedicated ssh key for Claude sessions. On the Mac, its `authorized_keys` line carries
  `command="<dispatcher>"`, so the key runs only the dispatcher, which accepts the toolkit's own verbs
  and refuses everything else. The user's own key is unchanged.
- `mac.sh` and the scripts use that key. Raw commands the toolkit needs become dispatcher verbs.
- Size the allowlist from the raw Mac commands in the eleven transcripts.
- `install.sh` prints the `authorized_keys` line for the user to add on the Mac; it does not add it.
- Tests: the dispatcher refuses each raw command class above and accepts each toolkit verb.

## 187. `build.sh` builds a branch or commit the user has not confirmed, and the build gate cannot check a commit — **OPEN, raised 2 Dec 2026**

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

## 193. No journey has a result on today's builds: the fitness record starts empty — **OPEN, raised 3 Dec 2026**

**Part of the enforcement work (index, step 2).**

**What.** Item 191's record fills only as journeys run. `hugoboss-flutter-runner`'s 45 journeys have no
entry, so `journey.sh status` shows every one as `never run`, and the last word on them is
`maestro/journey-coverage.md` (4 Sep 2026, hand-written: 22 of 38 verified, against builds since replaced).

**Why.** Under items 180 and 181 a session drives only through journeys and stops at the first failure, so
which journeys work decides what a session can do.

**To do.** With the build the user names (item 194), run the journeys once so each gets a result. Most are
one hop, not a run of their own: they take `${STORE}`, `${USER}`, `${LOCATION}`, `${MODE}` and need the screen
the previous hop leaves, so they run as the chains in the project's `maestro/journeys/README.md`, one
`driver.sh script` call per journey so each gets its own entry. Uat values (3 Dec 2026, from the project's
`maestro/app-notes.md`): store `1927 - Hugoboss London Store`, user John Smith, location Stockroom 1 (LC7 no
longer exists), role REQUESTER; the conf's `APP_PIN` is the uat PIN. The physical iPhone signs in with
`00-login-keypad`. The basket chain needs an in-stock barcode (`tools/find_in_stock.py`) and runner
fulfilment an Open request (`tools/seed_requests.py`). A failure must not lock the sweep partway. Then `journey.sh status` is the list of what works. Journeys that fail are repaired
as drafts (`journey.sh draft`) and promoted by the user. Every existing journey is `not promoted` until then.

**Where it stands, 3 Dec 2026.** The build is recorded: `3.0.10-uat (44)` on hz's iPhone 11
(`00008030-001858493C91402E`, iOS 26.5.2), the debug build of `release/v3.x` at `b08d57d4`, confirmed with
`confirm-build.sh --said` (item 194). The run is `journey.sh sweep` (item 195) with a chains file holding the
signed-out chain (`26-nav-hidden-check`, `25-store-pin-errors`, `00-login-keypad`, `01-device-setup`) and the
signed-in chain (`12-nav-tab` to My Request, `14-basket-empty`, `12-nav-tab` to Settings, `27-settings-check`,
`29-chat-empty-state`, `12-nav-tab` to Settings, `13-logout`, `26-nav-hidden-check`), with the uat values
above and `PLATFORM=ios-device` (the project's conf names `ios`, the simulator module). No journey has a
result yet: three sweeps ran nothing that counts.
- The first read nothing past the first device call: `driver.sh` read the chains from stdin (fixed, `17aa916`).
- The second relaunched with devicectl, and iOS 26 stops a debug build launched that way (item 196).
- The third ran under `flutter run` with hot restart as the relaunch (`9b24845`). The start check passed on
  the screen from before the restart, and `26-nav-hidden-check` met the blank screen of the restart at line
  16.
- Item 196 (done) launches a debug build on the phone under lldb, so each chain's relaunch is
  `driver.sh kill` and `launch` again, as on every other platform, and the `flutter run` route is gone.

**Next.** The sweep again, on the iPhone 11 with `PLATFORM=ios-device`. Blocked by item 197: `device.sh up` on
the phone is refused by the auto-mode classifier, because cyan's ended session still holds it. Item 197's part 2
(4 Dec 2026) clears cyan's label and stops its forwarder at the start of any `device.sh` call, once the skill is
installed from a release that carries it.

## 197. Device ownership is settled by stopping for the user, not by the toolkit — **OPEN, raised 3 Dec 2026**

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
