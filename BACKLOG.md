# maestro-drive — backlog

- **100.** Journeys are not Maestro tests — gated on Flutter 3.49 stable for the setup screens.
- **97.** The MCP server dies when the Mac is on another network.
- **90.** The wall shows simulators only, and a phone is a device too — gated on finding a way to stream a physical device's screen.
- **87.** Flutter and iOS are wired in, not plugged in.
- **107.** The `MaterialApp.router` dropdown report has not been sent upstream — re-test against Flutter 3.49 first.
- **109.** `wall.sh label <name> <udid>` labels the wrong device and reports success.
- **110.** `script --steps '…' file.journey` swallows the file name into the last step.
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
- **179.** `type` into a PIN field fails its check against the unscaled tap point.
- **180.** A session can drive an app one call at a time when a journey covers the screen.
- **181.** Nothing stops a session improvising after a journey fails.
- **182.** A session drives whatever build is installed without the user choosing it.
- **183.** Any session can run any shell command on the Mac.
- **184.** `gate-journey-first.sh` blocks once per session and fails open.
- **185.** No place is known where only the user can write a switch the toolkit reads.
- **186.** `SKILL.md` puts its rules at line 711 and some contradict the enforcement.

**Enforcement: sessions use the skill as designed** (items 180–186, with existing items folded
in). In order of work:

1. **185** first: the user-only switch that 180, 181 and 182 depend on.
2. **100**'s direction decided: whether replay stays as journeys or moves to Maestro flows.
   180 and 181 apply to whichever format replays.
3. False failures fixed, because under 181 each one stops the session and waits for the user:
   **178** (done), **179**, **166**, **143**, **163**, **165**.
4. **180** (journey-only driving; closes **110**), **181** (lock on failure), **182** (build
   gate).
5. **109** then **112** (device ownership; 112 reads the labels 109 corrupts).
6. **183** (the Mac refuses raw commands), which makes 180–182 and 112 binding.
7. **184** (hook fixes) and **186** (`SKILL.md`).

Items 116–125 are on `item-87-react-native-android`, not yet merged. Tried against the
upgrade branch on 5 Nov 2026: `BACKLOG.md` is the only conflict, the merged tree passes 695
skill tests and 161 package tests, and `oneiota-products-rn` flows 01 to 03 pass on 2.12.1.

Next item number: 187.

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

**To do.** Proposed shape, not decided:

1. `driver.sh` stays the way to read, look and explore: 0.28 s against 7.7 s
   for a hierarchy, and it drives several devices.
2. What gets kept and replayed becomes a Maestro flow, run with `maestro test`.
3. Screens after setup convert now. The setup screens wait for 3.49 stable or a
   launch argument that skips them; otherwise they need `point:` taps.
4. When 3.49 is stable, `resolve.py`'s scale correction is removed.

Questions to answer before building:

- Whether a journey → flow converter is worth writing, or flows are written by
  hand.
- Whether the byte-identical-tree check has a Maestro equivalent, since Maestro
  reports COMPLETED for a tap that landed on nothing. The 2.8.0 docs
  (`reference__commands-available__tapon.md`) give `tapOn` a
  `retryTapIfNoChange` option that retries when the hierarchy does not change —
  the same check, used to retry. They do not say whether the step fails when
  the retry also changes nothing, so a flow still needs an assertion after it.
  Per item 105, the raw hierarchy JSON differs read to read on an unchanged
  screen, so any comparison must be of the parsed tree.
- What per-run startup costs when iterating on one flow, and whether
  `maestro test --continuous` removes it. The docs
  (`maestro-cli__maestro-cli-commands-and-options.md`) do not say. Measuring it
  needs a `maestro test` run on a device whose driver can be stopped
  (`bin/flow.sh:7-10`).
- How `flow.sh` and several devices fit together, given each run takes that
  device's driver down.

**Gated on.** Flutter 3.49 stable, or a launch argument that skips them, for
the setup screens only.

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

## 109. `wall.sh label <name> <udid>` labels the wrong device and reports success — **OPEN**

**Part of the enforcement work (index, step 5).**

**What.** The usage is `label [<udid>] <name> [--group <g>]`. Passing the UDID
after the name — `wall.sh label "<release>: <ticket> iPad" EF266A1C-…
--group <project>` — labelled the `DEV` device (C61983AE, the
iPhone) with the text `<release>: <ticket> iPad EF266A1C-BB33-…` and
printed it as a success. Measured 21 Oct 2026.

**Why.** A wrong name on a shared wall is exactly what the label exists to
prevent, and the success line hides it unless it is read closely.

**To do.** When any trailing word matches a UDID, either take it as the target
or refuse with the usage line; never fold it into the name.

## 110. `script --steps '…' file.journey` swallows the file name into the last step — **OPEN**

**Closed by item 180** when `--steps` is removed; until then its to-do stands.

**What.** `driver.sh script --steps 'expect "ID - 1927-92626"' 22-cancel-request.journey`
ran one step, printed `ok … expect "ID - 1927-92626" 22-cancel-request.journey`,
and never ran the journey. The same happened with `--steps 'expect "Item
Picked Up" 10' 19-deliver.journey`. Measured twice, 21 Oct 2026.

**Why.** It reads as a pass. The steps that were meant to change state (a
cancel, a deliver) did not run, and nothing said so.

**To do.** Either run trailing journey names after the inline steps, or refuse
when `--steps` is followed by anything.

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

**To do.** Catch it again and see what is under `skill/` at the time. If that is the cause, build the
test's tarball from tracked files, as the release does.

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

## 179. `type` into a PIN field fails its check against the unscaled tap point — **OPEN, raised 2 Dec 2026**

**Part of the enforcement work (index, step 3).**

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

## 180. A session can drive an app one call at a time when a journey covers the screen — **OPEN, raised 2 Dec 2026**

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

## 181. Nothing stops a session improvising after a journey fails — **OPEN, raised 2 Dec 2026**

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

## 182. A session drives whatever build is installed without the user choosing it — **OPEN, raised 2 Dec 2026**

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

## 184. `gate-journey-first.sh` blocks once per session and fails open — **OPEN, raised 2 Dec 2026**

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

## 185. No place is known where only the user can write a switch the toolkit reads — **OPEN, raised 2 Dec 2026**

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

## 186. `SKILL.md` puts its rules at line 711 and some contradict the enforcement — **OPEN, raised 2 Dec 2026**

**What.** "The rules that matter most" starts at line 711 of 879, after the setup sections. Rule 4
offered `--anyway` and rule 7 listed source as a way to read state; both are rewritten in the working
tree, with `reference/journeys.md` and `reference/driving.md`. The skill says nothing against stopping
to ask about what the session can decide, or stopping with gaps it can close.

**Why.** Prose is not enforcement, but prose that permits what the tools refuse invites a session to
look for the way round.

**To do.** Move the rules to the top, cut each to what the tools enforce after 180–184 and say that
the tool refuses the rest, and add the two missing rules.
