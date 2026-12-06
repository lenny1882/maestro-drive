# maestro-drive — backlog

- **100.** Journeys are not Maestro tests — journeys stay the replay format; a journey → flow export is to be built.
- **97.** The MCP server dies when the Mac is on another network.
- **90.** The wall shows simulators only, and a phone is a device too — gated on finding a way to stream a physical device's screen.
- **87.** Flutter and iOS are wired in, not plugged in.
- **107.** The `MaterialApp.router` dropdown report has not been sent upstream — re-test against Flutter 3.49 first.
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
- **164.** Maestro 2.12.1 lists no phone, confirmed on a second phone and iOS 26.5.2.
- **165.** Three phone states get a generic message or none: flat, landscape, untrusted certificate.
- **183.** Any session can run any shell command on the Mac.
- **193.** No journey has a result on today's builds: the fitness record starts empty.
- **198.** A control with no text is tapped at a fixed point, which moves with the content above it.
- **199.** A phone's debug launch gave up after 60 s while lldb was still loading.
- **200.** On the phone, the tree after a debug launch is SpringBoard's app switcher, not the app.

**Enforcement: sessions use the skill as designed** (items 180–186, with existing items folded
in). In order of work:

1. **185** (done): permission rules keep Claude's file tools off the lock and confirmation folder.
2. **100**'s direction (decided 3 Dec 2026): journeys stay the replay format on iOS and Android
   (Android journeys are `item-87-react-native-android`'s); a journey → flow export is built, refusing
   apps whose frames need correcting (Flutter below 3.49). **188** (done) gave it the framework verb. **191** (draft
   journeys, done) lets a session explore a screen no journey covers without each failure locking it;
   **194** (done) replaced the confirmation command with the user naming the build in chat; then
   **193** runs every existing journey once to fill its record: 3.0.10-uat (44) from `release/v3.x`
   is built, installed on the simulator and confirmed (4 Dec 2026), and the sweep is running.
   **192** (done) put `flow.sh`, `maestro test` and the acting MCP tools under the same rules as journeys.
3. False failures fixed, because under 181 each one stops the session and waits for the user:
   **178** (done), **179** (done), **166** (done), **143** (not reproduced in 15 starts; open until
   seen again), **163** (done), **165** (done).
4. **180** (journey-only driving, done; closed **110**), **181** (lock on failure, done; its tool list
   moved into the runner modules by **189**, done), **182** (build gate, done; Android fixed by **190**,
   done), **187** (build.sh and commit check, done).
5. **109** (done) then **112** (device ownership; 112 reads the labels 109 corrupts; done),
   then **197**
   (done: claims end with their session, so a device is never held by one that has ended).
6. **183** (the Mac refuses raw commands), which makes 180–182 and 112 binding. Built and checked
   live on 4 Dec 2026; its last check, a journey through the session key, runs with 193's.
7. **184** (hook fixes, done) and **186** (`SKILL.md`, done).

Items 116–125 are on `item-87-react-native-android`, not yet merged. Tried against the
upgrade branch on 5 Nov 2026: `BACKLOG.md` is the only conflict, the merged tree passes 695
skill tests and 161 package tests, and `oneiota-products-rn` flows 01 to 03 pass on 2.12.1.

No release until 193 and 183 are done.

Next item number: 201.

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

**4 Dec 2026: not reproduced in 15 starts.** On the Mac `oi-jamesl-mac` (Maestro 2.12.1, Xcode 27.2), the iPhone 16e
simulator `84CD38C8` booted, had its driver started and was shut down 15 times in a row (`drivers.sh rig up`, then
`rig down`; 18 to 58 s a cycle): 15 of 15 came up, and no `driver-*.failed-*.log` was kept. At the reported rate
of one in seven, 15 clean starts in a row happen about one time in ten, so this narrows it and does not rule it
out. The failed-start log stays the way to catch it.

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

**Design, decided 4 Dec 2026.**
- **Two keys.** Sessions reach the Mac with a key of their own, whose `authorized_keys` line on the Mac is
  `command="<dispatcher>",restrict`. The user's key `~/.ssh/mac_rc` stays as it is, and the sandbox
  denies sessions reading it; the user's `!` commands run outside the sandbox and keep it.
- **Named verbs.** Each of the 99 places the toolkit sends shell to the Mac becomes a verb in the
  dispatcher, holding the shell that place sends today, with each argument checked by shape (a udid,
  a port, a bundle id, a file name). The client sends the verb and its arguments base64-encoded, so no
  argument is ever parsed as shell on the Mac. Anything else is refused by the Mac. `mac.sh` loses its
  run-anything mode.
- **Code reaches the Mac only from a published release, in real use.** A verb `install-release
  <version>` downloads `releases/download/v<version>/maestro-drive.tar.gz` from GitHub and unpacks it
  into a code folder for that version. Each call names the client's version, and the dispatcher runs
  that version's code; a version not yet on the Mac is installed by the client through the verb, with
  no step from the user. The session key cannot write any code folder, so no copy of a changed script
  can be run. The twelve places that copy code to the Mac today (install.sh, wall.sh start,
  device.sh, drivers.sh, build.sh, driver.sh, viewer.sh) stop copying it.
- **Testing from this repo, and only testing, uses the user's key.** `install.sh --dev`, run by the
  user with `!`, copies this checkout's Mac-side code into a `dev` code folder with `mac_rc`; calls from
  a checkout whose version is `dev` run it. Nothing in real use asks the user to run a command: a
  session in any project works with releases alone.
- **Data, not code.** One verb puts a file into the scratch folder by base name only: flows, images,
  `mac.sh --send`. No verb runs a file from the scratch folder as a script.
- **One-time setup by the user:** `install.sh --setup` with `!` (makes the session key, adds its line
  to `authorized_keys` and installs the dispatcher), and the sandbox read-deny on `~/.ssh/mac_rc`.
- **Local and bridge transports** call the same dispatcher on this machine, so the suite runs every
  verb under `TRANSPORT=local`.

**Built, 4 Dec 2026; checked live on the Mac the same day, except a journey.**
- `skill/remote/dispatch.sh` is the forced command. A request is `md1 <version> <context> <verb>
  <arg>...`, each value "a" plus its base64; anything else exits 64, runs nothing, and is logged in
  `~/.maestro-drive/dispatch.log`. Exit 3 means the version's code is not on the Mac.
- `skill/remote/verbs.sh` holds the verbs, each argument checked by shape: device ids, ports, numbers,
  names, modules, and paths under the scratch folder, the checkout or `~/Library/Developer` with no
  `..`. Read-only verbs for sessions: `sim-log`, `test-artefacts`, `test-artefact`, `docs-ask`, `jar`.
- `skill/bin/macclient.sh` builds the request and sends it with the session key only
  (`IdentitiesOnly=yes`, `IdentityAgent=none`); on exit 3 it runs `install-release` and asks again, or
  for `dev` names `install.sh --dev`. `_mac` in lib.sh sends every Mac call through it; local and
  bridge transports run `verbs.sh` on this machine.
- No script copies code or sends shell to the Mac; a suite test greps `bin/` for it. `mac.sh` runs
  one verb, and `--send` is gone. Files travel on stdin to the verb that uses them (`flow-run`,
  `img-sips`), so there is no verb that puts a file in the scratch folder.
- `install.sh --setup` adds the session key's line to `authorized_keys` itself, with the user's key,
  rather than printing it.
- Tests (skill suite, fail-first against `992c75c`: 34 of 35 failed there): each raw command class
  from the transcripts refused, injection in an argument stored as text, paths, context and versions
  refused, release install on exit 3, the dev message, every verb used or documented, no raw ssh left
  in `bin/`, `mac.sh`, the client's key options, and the stdin linter now catching `_mac` in a piped
  loop.
- **Live, through the session key alone** (`-F /dev/null`, so the ssh config's `IdentityFile` is never
  offered): refused `id` with exit 64; ran `ping`, `label-rows`, `drivers.sh list` and `up`,
  `driver.sh app`, `tree` and `shot`, `shot.sh`, `installed-info`, and `wall.sh start`, `status` and
  `stop`. Three faults found and fixed there: the first `--setup` check ran `id` through the user's key
  from the ssh config; every verb with no arguments failed on the Mac's bash 3.2 (`args[@]: unbound
  variable`); and `wall-start` held the ssh channel to its 180 s timeout, because the subshell forked
  around `nohup` kept its stdout (now 9 s; `relay-start` had the same fault).
- **The read-deny is in force:** `sandbox.filesystem.denyRead` and `Read(~/.ssh/mac_rc)` in
  `~/.claude/settings.json` put the key in the sandbox's read-deny list in the running session, with no
  restart, and the session key still reached the Mac (`ping`, `drivers.sh list`).
- **Ran, 4 Dec 2026:** item 193's sweep passed 12 of 12 on 3.0.10-uat (44) through the session key
  alone, and `promote.sh` ran four drafts the same way. 183's last check is done.
- **The read-deny is lifted until the release is installed (4 Dec 2026).** The installed skill is an older
  release that signs in with `mac_rc`, so with the deny in force no session on the installed skill reached
  the Mac; only this checkout's scripts did. `Read(~/.ssh/mac_rc)` and `sandbox.filesystem.denyRead`
  come out of `~/.claude/settings.json` now, and go back in when a release carrying the session key is
  installed. Putting them back is part of this item's finish.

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

**Next.** The sweep again, on the iPhone 11 with `PLATFORM=ios-device`. On 3 Dec 2026 `device.sh up` on the phone
was refused by the auto-mode classifier, because cyan's ended session still held it. Item 197 (done 4 Dec 2026)
clears that label and stops its forwarder at the start of any `device.sh` call, once the installed skill is a
release that carries it.

**4 Dec 2026: the sweep on the simulator, through item 183's session key.** On the user's "test 3.0.10-uat"
and "release/v3.x", the Mac's checkout was moved by the user from `unit/HBD20-1770-idcloud-search-deeplink-quick`
(its one uncommitted change stashed as "HBD20-1770 wip before 3.0.10 uat sweep") to `release/v3.x` at
`b08d57d4` ("Update version to 3.0.10+44"). The source was confirmed with `confirm-build.sh --source
release/v3.x --said 'release/v3.x'`, `build.sh --flavor uat` built and installed it on the iPhone 16 Pro Max
simulator (`6EA2EBFE-7483-4422-9E51-A345A74DADEA`), and the installed build, 3.0.10-uat (44), was confirmed
with `--said 'test 3.0.10-uat'`. `journey.sh sweep` then started from the hugoboss checkout on this machine
(branch `maestro/journey-sweep-3.0.10`, its `maestro/journeys/sweep.chains`), with `APP_ID=…runner.uat`,
`DEV` the simulator and the PIN digits from the project's conf, logging to the session's scratchpad. Its
results are this item's, and its first journey through the session key is item 183's last check.

**Results on 3.0.10-uat (44), 4 Dec 2026: the chains file passes in full, 12 of 12.** Five sweeps on the
simulator, through the session key:
- The first ran nothing: a fresh install opens on iOS's notifications alert, so no chain found its start
  screen. `00a-dismiss-notifications` cleared it (run once per install; the chains don't include it).
- The second passed `26-nav-hidden-check`, `25-store-pin-errors` and `00-login-keypad`, and failed
  `01-device-setup` at line 75 with the user field empty.
- The third, signed in, passed `12-nav-tab` twice and `14-basket-empty`, and failed `27-settings-check`
  at line 17: it expected "App Version : 1.3.0" and the build shows 3.0.10.
- The fourth failed the promoted `01-device-setup` at line 59 having typed "james": the sweep let the
  login's `USER` override the chains file's `set USER=John Smith`. Fixed in `ecbb053` (a `set` line wins
  over `USER`, `LOGNAME` and `USERNAME`), test first.
- The fifth: 12 passed, 0 failed, 0 not run.

Repaired as drafts in a session in the hugoboss checkout and promoted by the user with `promote.sh` on this
build: `01-device-setup` (the user is filled first, then the keyboard's Done key, so the location row is not
under the keyboard), `27-settings-check` (any version number), `13-logout` (3.0.10 keeps the store on
logout within a launch; it ends on the store and an empty PIN) and `26-nav-hidden-check` (passes on both
signed-out screens). `sweep.chains` needed no change: a relaunch after logout clears the store.

**Still open.**
- The record: each result is a marker under `$TMPDIR/maestro-drive-fitness`, and the installed skill (an
  older release) registers no `journey-lock` hook to ingest them, so `journey.sh status` still shows
  `never run`. They are ingested once the release with the hook is installed.
- Coverage: see 5 Dec 2026 below.

**5 Dec 2026: every iPhone journey's chain, on the simulator.** The project's `sweep.chains` now has 17 chains
covering every iPhone journey, and `sweep-ipad.chains` the iPad ones (both written in a session in the
hugoboss checkout). Four Open requests were seeded with `seed_requests.py` and their reference ids put into
a copy of the chains file. The sweep ran on 3.0.10-uat (44) on the iPhone 16 Pro Max simulator: 41 runs
passed, 9 failed, 12 not run. 25 of the 45 journeys passed: the 11 above, and `00-login`,
`00-login-filtered`, `00-login-store-set`, `02-search`, `03-add`, `04-submit`, `06-switch-role`,
`07-open-request`, `08-add-note`, `10-general-request`, `11-filter-status`, `24-search-term`,
`30-scroll-task-list` and `31-scroll-task-list-up`. The failures, and what was done:
- `07-open-request`, 4 of 6 runs: the request was in the task list below the visible part. A `scrollto`
  was added. Promoted.
- `17-accept-task`: after ACCEPT the button reads "DISABLED DELIVER", so `^DELIVER$` never matched. It
  now expects `DELIVER$`. Promoted.
- `18-mark-item-found`, `15-edit-basket-item`, `16-remove-basket-item`: fixed points that move with the
  content above them. They now use `tapon --else-near` (item 198). Promoted.
- `23-filter-item-location`: the sweep ran it without `SETTLE=0`, which its header says it needs. Its run
  line now sets it, and the promoted journey passed under it.
- `05-switch-user`: "Tester Testiner" is below the visible part of the dropdown. The draft types the name
  and passes both ways, as requester and as runner. Its other branch, `05b`, scrolls a list that cannot
  be searched; that list was seen once and not again in four tries, so `05b` has never run. Not
  promoted: promoted alone, it would include files still under `drafts/`.
Promoted by the user with `promote.sh` on 3.0.10-uat (44): `07-open-request`, `17-accept-task`,
`15-edit-basket-item`, `16-remove-basket-item`, `18-mark-item-found`. `19-deliver`, `20-complete` and
`14-basket-empty` passed after the repaired journeys. Every request seeded for this was completed.
- Not yet re-run as a sweep: the chains that failed (settings, tasks-list, requester-chat,
  requester-photo, requester-cancel, runner-fulfil-chain, runner-cancel-item).
- Not yet reached: `21-cancel-item-with-reason`, `22-cancel-request`, `28-management-pin-gate`,
  `30-chat-open`, `33-requester-chat-stage-photo`, and `fulfil-chain` past its include of 18.
- In no chain: `00a-dismiss-notifications` (run once per install), `01-device-setup-preset`,
  `01-device-setup-v2`, `32-settings-switch-user`. The iPad chains have not run.
- The iPhone 11 (`00008030-001858493C91402E`): `device.sh up` failed with XCUITest "Timed out while
  enabling automation mode". It waits on the passcode and automation prompts on the phone itself.

**5 Dec 2026, afternoon: the failed chains re-run, and five more repaired and promoted.** A sweep of only the
chains that had failed, with four new seeded requests: 22 runs passed, 6 failed, 6 not run. `07-open-request`
passed on all six requests, `18-mark-item-found` fell back to its anchor on two more layouts (tick at y=560.6
and 575.5), and `22-cancel-request` passed for the first time. The repairs that followed, each run on the
simulator first:
- `21-cancel-item-with-reason`: the cross was a fixed point; it now uses `tapon --else-near` (item 198)
  with "Fulfilment History". The chain's `REASON='Item(s) damaged'` is a pattern and never matched the
  label; it is now `REASON='Item\(s\) damaged'` (the sweep keeps the backslashes). After SAVE, "Item
  Cancelled" needs a wait of 10 s.
- `13-logout`: after a role switch the login screen came a few seconds after the check; the check now
  waits 15 s.
- `23-filter-item-location`: under the status filter "All" the location picker shows no options, so it
  now runs before `11-filter-status` in the tasks-list chain. It left its picker open, so 11's tap only
  closed it; it now closes the picker and checks with `expect-not "^${LOCATION}$" 5` (the switch's label
  is the location alone; its value is a separate field). Its list check needs a wait of 10 s under
  `SETTLE=0`. Whether the empty picker under "All" is intended is not established.
- `30-chat-open` and `33-requester-chat-stage-photo`: the chat button was a fixed point measured on an
  iPhone 16; both now use `tapon "^requestDetail\.chat$" --else-near "^Back$" 388 0`.
Promoted by the user with `promote.sh` on 3.0.10-uat (44): `23-filter-item-location`, `30-chat-open`,
`33-requester-chat-stage-photo`, `21-cancel-item-with-reason`, `13-logout`. With the morning's five, ten
journeys were repaired and promoted on 5 Dec 2026. Every request seeded for this was completed or cancelled.
- `05-switch-user` is the one repaired draft not promoted: promoted alone it would include files still
  under `drafts/`, and its list branch `05b` has never run. `28-management-pin-gate` runs only after it.

**5 Dec 2026, 13:47: one full sweep of all 17 iPhone chains after the repairs.** Four new seeded requests,
the app signed out at the start, 3.0.10-uat (44) on the iPhone 16 Pro Max simulator: 59 runs passed, 1
failed, 2 not run. The one failure is the promoted `05-switch-user` (its repair is still a draft), so its
second run and `28-management-pin-gate` did not run. 35 of the 45 journeys passed in that one run: every
iPhone journey in a chain except 05 and 28. Every request seeded for it was completed or cancelled.
- Not covered by any run: the four iPad journeys (`sweep-ipad.chains`, which needs an iPad simulator),
  `28-management-pin-gate`, and the four journeys in no chain (`00a-dismiss-notifications`,
  `01-device-setup-preset`, `01-device-setup-v2`, `32-settings-switch-user`).
- The record: these results are markers under the session's `$TMPDIR`; `journey.sh status` shows them only
  once a release with the `journey-lock` hook is installed (above). The promotions are recorded already:
  `promote.sh` runs outside the session and writes the record itself.

**5 Dec 2026, 14:21: 05 and 28 repaired and promoted.** By the user's decision, `05-switch-user` is one file
with no branch: tap the current user's field, clear it, type the name, press return, check. The field
opened as a search box in every run on 3.0.10-uat (44), as requester and as runner, both directions; a
plain, non-searchable list was seen once and not reproduced, and 05 does not handle it (its last check fails
there with the screen dumped). The list branch was dropped untested: it acted on a list it never checked
was open, with one fixed drag towards the top. `28-management-pin-gate` tapped the user gear at a point
measured on the iPhone 16 Pro, which on the Pro Max lands on the user field; it now uses
`tapon "^device\.user\.settings$" --else-near "^${USER}$" 192 0` (item 198) and waits 10 s for "Enter Pin
to Continue". Both passed in the settings chain's order and were promoted by the user with `promote.sh`.
Twelve journeys were repaired and promoted on 5 Dec 2026; every iPhone journey in a chain has passed on
3.0.10-uat (44), the 35 in the 13:47 sweep and 05 and 28 since.
**5 Dec 2026, 14:37: a clean sweep.** All 17 iPhone chains, four new seeded requests, the app signed out
at the start, 3.0.10-uat (44) on the iPhone 16 Pro Max simulator: 62 runs passed, 0 failed, 0 not run. All
37 chained iPhone journeys passed in the one run; `tapon --else-near` fell back to its anchor 8 times and
each tap landed on its control. Every request seeded for it was completed or cancelled.

**5 Dec 2026: the iPad chain.** `sweep-ipad.chains` on the iPad Pro 11-inch simulator
(`EF266A1C-BB33-483F-BFD7-3B84677E1A5F`), landscape (1210x834), 3.0.10-uat (44) confirmed there on 4 Dec:
4 passed, 0 failed (`00-login-filtered-ipad`, `01-device-setup-ipad`, `12-ipad-tasks`, `09-ipad-rail`).
The two rail journeys tap fixed points: the iPad rail has no nodes in the tree, and the phase 43 branch's
rail ids are their fix. 41 of the project's 45 journeys have now passed on 3.0.10-uat (44).

**5 Dec 2026: the four journeys in no chain.** `00a-dismiss-notifications` passed on this build on 4 Dec
(it runs once per install). The other three were run on the iPhone 16 Pro Max simulator and, by the
user's decision, retired to `maestro/journeys/retired/`, each with its reason at the top:
- `01-device-setup-preset`: after a logout and login in one launch, the Store Device screen comes back
  empty on 3.0.10-uat (44), so the screen it starts on does not exist; `01-device-setup` covers setup.
- `01-device-setup-v2`: passed, with `LANGUAGE=English`, but does the same job as `01-device-setup` and
  ends on its SUBMIT tap with no check after it.
- `32-settings-switch-user`: failed. It was written for a Settings user list that cannot be searched
  (store 5111, Sep 2026); on 3.0.10 in store 1927 the list opens as a search box, and its fixed drag
  towards the top cannot reach a user below the current one. `05-switch-user` replaces it on this build.
Retiring them changed a comment in the promoted `01-device-setup.journey`, and a promotion is recorded
against the hash of the whole file, comments included, so it was copied to `drafts/` and promoted again
by the user. Every one of the project's 42 live journeys has now passed on 3.0.10-uat (44).
- Not run: the hugoboss checkout's drafts of `02-search` and `11-filter-status`, which differ from the
  promoted copies.

**What is left of this item:**
- The record: the sweep's results reach `journey.sh status` only once a release with the `journey-lock`
  hook is installed.
- The iPhone 11: on 5 Dec 2026 its driver came up once the user answered the phone's prompts, and
  with item 199's longer wait the app launched under lldb and came to the front; no journey could run,
  because the tree came back as SpringBoard's app switcher (item 200). Item 200 was investigated first
  (decided 5 Dec 2026): a debug build under lldb cannot be driven on the phone yet. Decided 6 Dec 2026:
  item 200's investigation of the hang goes on, so this sweep waits on it.
- The hugoboss checkout's journeys, drafts and chains files are uncommitted there.

## 198. A control with no text is tapped at a fixed point, which moves with the content above it — **OPEN, raised 5 Dec 2026**

**What.** `hugoboss-flutter-runner`'s request-detail tick, cross and chat, and the basket's pencil and bin, have
no label, so journeys 18, 15 and 16 tap them with `tap <x> <y>`. Those points move with what sits above
the control. On 3.0.10-uat (44) on the iPhone 16 Pro Max simulator, 18's tick was at 256,575 on two
requests and at 257,515 on a third, whose card starts 60 points higher, so a fixed point cannot pass on
every request. A Semantics identifier on each control is the app's own fix: the hugoboss branch
`feature/maestro-testing-accessibility-identifiers` (its phase 43, paused 24 Sep 2026 at plan 43-15)
tags them `requestDetail.item.<item>.size.<size>.check|close|chat` and `basket.item.<id>.edit|delete`,
and `resolve.py` already matches a node's `identifier`. No installed build has that branch.

**Why.** Under items 180 and 181 a session drives only through journeys and stops at the first failure,
so a journey that passes on one request and fails on the next stops the session.

**Built, 5 Dec 2026.** `tapon <pattern> --else-near <anchor> <dx> <dy>` in `driver.sh`, as a journey step
and on the command line. The pattern is tried first, so a build with the identifier is tapped by it.
Only when no visible node matches does it tap `<dx>,<dy>` screen points from the centre of `<anchor>`,
and it prints `tapon: no match for /<pattern>/, tapped near /<anchor>/ at <x> <y>`, so a sweep log shows
which builds still lack the identifier. A pattern that matches several nodes fails without falling back,
and a malformed `--else-near` exits 2 before anything is tapped. Documented in `reference/journeys.md`.
- Tests (skill suite, fail-first: 8 of the 10 new checks failed before the change; 1126 passed, 0
  failed after): the label wins over the anchor; the fallback taps the anchor's centre plus the offset
  and says so; neither on screen fails with no tap; an ambiguous label fails with no tap; the command
  line takes it; four malformed forms are refused.
- Live, 5 Dec 2026, on 3.0.10-uat (44), iPhone 16 Pro Max simulator, request 1927-88251, where the
  draft's `tap 256 575` had just failed: `tapon "\.check$" --else-near "^Fulfilment History$" 145 -108`
  fell back, tapped 257.7,515.9, and "Item Picked Up" appeared.

**Still open.**
- Done 5 Dec 2026: `18-mark-item-found`, `15-edit-basket-item` and `16-remove-basket-item` use it, preferring
  `^requestDetail\.item\..*\.check$`, `^basket\.item\..*\.edit$` and `^basket\.item\..*\.delete$`, and
  were promoted by the user on 3.0.10-uat (44). With no ids in that build each fell back: 18's tick at
  y=515.9, 566.6 and 571.5 on three requests, all found from "Fulfilment History".
- On a build with phase 43's ids, a request with more than one item or size matches several `.check`
  ids, and 18 fails rather than falling back.
- A device of another width can still need other offsets: the controls sit at the card's right edge and
  the anchors at its left. Measured on the iPhone 16 Pro Max only.

## 199. A phone's debug launch gave up after 60 s while lldb was still loading — **OPEN, raised 5 Dec 2026**

**What.** `debuglaunch.sh` (item 196) waits 60 s for each lldb step. On 5 Dec 2026, on the iPhone 11
(`00008030-001858493C91402E`, iOS 26.5.2) with 3.0.10-uat (44), lldb printed "could not find the on-disk
shared cache for this device" and the engine's breakpoint location did not come within 60 s after
`process continue`, three launches running. The 60 s could be changed only with `DBG_TMO` on the Mac,
and the dispatcher passes no environment.

**Built, 5 Dec 2026.** `LAUNCH_WAIT=<seconds>` (1 to 900) on this machine: `driver.sh` passes it to the
module's `launch` as a third argument and makes its own limit on the call the wait plus 60 s;
`runners/ios-device/platform.sh launch` checks it and exports it as `DBG_TMO` for `debuglaunch.sh`. With
none given, nothing changes. Documented in `skill/physical-device.md`.
- Tests (skill suite, fail-first: 7 of the 9 new checks failed before the change; 1135 passed, 0 failed
  after): the launcher's own limit stands with no wait given; a wait given as the third argument
  replaces it and a slow engine launches; waits of 0, abc, 5s and 9999 are refused before anything
  starts; `LAUNCH_WAIT=180` reaches the module as `180` with the call's limit at 240; no `LAUNCH_WAIT`
  calls as before; a non-number is refused before the Mac is asked.
- Live, 5 Dec 2026, through `install.sh --dev`: `LAUNCH_WAIT=180 driver.sh launch` on the iPhone 11
  returned 0, and `driver.sh app` reported the app in front.

**Still open.** Whether 60 s is the right default, or the shared-cache warning has a cause on the Mac
that can be fixed (Xcode's device support for iOS 26.5.2), is not established.

## 200. On the phone, the tree after a debug launch is SpringBoard's app switcher, not the app — **OPEN, raised 5 Dec 2026**

**What.** On 5 Dec 2026, after the iPhone 11's app was launched under lldb (items 196, 199) and
`driver.sh app` reported it in front, with its store/PIN screen on the phone's display (screenshot), the
driver's tree was SpringBoard's: `SBSwitcherWindow:Main`, `AppSwitcherContentView`, and the app only as
a card (`card:oneiota.e.hugoboss.runner.uat… UAT BRING`). `tapon "UAT BRING"` on the card changed
nothing. So no journey can find a node in the app on the phone. No journey has ever run on the phone
against an app launched under lldb: item 193's three sweeps of 3 Dec failed before that point.

**Why.** Item 193's phone sweep, and any journey on a phone with a debug build, wait on this.

**To do.** Find the cause first: whether the tree comes back after a tap or a wait; what the tree is for
an app the driver launches itself (its engine refuses, but its screen is in the tree); whether a build
that is not a debug build avoids it.

**Decided 5 Dec 2026:** investigate this before the release.

**Cause, 5 Dec 2026.** Maestro 2.12.1's driver finds the app in front two ways. `/runningApp` asks
`XCUIApplication(bundleIdentifier:)` for each id in the request's `appIds`. `/viewHierarchy` ignores
`appIds`: `RunningApp.getForegroundApp()` takes the ids from `XCUIApplication.activeAppsInfo()`, and when
none of them is `.runningForeground` it returns SpringBoard's tree (`ViewHierarchyHandler.swift`). An app
launched under lldb is never in `activeAppsInfo()`. Measured on the iPhone 11, iOS 26.5.2, 3.0.10-uat (44):
- The 220 tree requests of the afternoon's session all logged `Detected running apps:
  ["com.apple.springboard"]` in `~/devdrv-<udid>.log` on the Mac, so a tap or a wait does not bring it back.
- Launched again under lldb (`PLATFORM=ios-device`, `LAUNCH_WAIT=180`): the store/PIN screen on the
  display, `/runningApp` named the app, `activeAppsInfo()` held SpringBoard alone.
- Settings launched by the driver (`/launchApp`), and Settings launched by `devicectl device process
  launch`: each was in `activeAppsInfo()` and the tree was Settings' own. So a launch from outside the
  driver is not the cause; the debugger is.
- Not separated: whether `--start-stopped` or the attached lldb itself keeps the app off the list. Only a
  debuggable app can be attached to, and the only one installed is the app under test.
- With Settings launched earlier in the driver's session, the list kept Settings, still `.runningForeground`,
  while the app under lldb was in front: the list goes stale rather than empty, so the tree is whichever
  app the driver last saw.

**Built, 5 Dec 2026, not yet shown working.** `runners/ios-device/driver/foreground-appids.patch`: the tree
route asks first for the request's `appIds` by bundle id (`RunningApp.getForegroundAppId`, as `/runningApp`
does) and takes `activeAppsInfo()` only when none of them is in front. `driver/build.sh` resets the source
to the tag and applies every `*.patch` beside it in name order, stopping on one that no longer applies.
Tests (skill suite, fail-first: each new check failed before its change; 1141 passed, 0 failed after):
both patches applied to the upstream files (fixture `test/fixtures/maestro-driver-2.12.1`, Apache 2.0); a
second build applies nothing twice; a source patched by an older version of a patch is reset and patched
again; a patch that no longer applies stops the build, naming it. Built and signed on the Mac with
`device.sh driver-build`.

**Still open: the driver dies while the app starts under lldb.** From 23:19 on, three times, and once more
after `remoted` was restarted at 23:35: the driver started, the app was launched under lldb, and the
driver's main thread stopped answering, its own `GET /status` included (a handler that only builds a reply,
on `@MainActor`), before any tree request reached it. `driver.sh` restarted it, and each restart while the
app ran under lldb was refused: "Developer App Certificate is not trusted", SpringBoard denying the runner
for reason `Security`, with no certificate listed in VPN & Device Management. With the app stopped, the
driver started at the first try every time. At 22:34 and 23:05 the driver survived the same launch. So the
patched tree route has not yet run against the app under lldb.
- In the other order, the app launched under lldb first and left a minute, then `device.sh up` (23:43):
  refused at once, "Developer App Certificate is not trusted". So the driver cannot start while the app
  runs under lldb.
- Driver up first, then the launch (23:49, after `remoted` was restarted and UI Automation re-enabled on
  the phone): the first request, 38 s after the launch returned, got no answer, and every restart was
  refused as above.

**Decided 6 Dec 2026: keep investigating why the driver hangs while lldb holds the app**, rather than a
profile build on the phone or going back to the release. Item 193's phone sweep and the release both wait
on it.

**Measured 6 Dec 2026: the runner hangs when it reads the app, not when the app launches.** iPhone 11,
iOS 26.5.2, 3.0.10-uat, the driver built with `foreground-appids.patch`, the app launched under lldb with
`LAUNCH_WAIT=180` after the driver was up. The driver was polled with `GET /status` through the relay every
3 s; nothing restarted it (`driver.sh` restarts a silent driver, which kills the hung runner).
- Run 2: `/status` answered for 75 s after the launch returned. The first `POST /viewHierarchy` with the
  app's `appIds` got no answer in 60 s, and `/status` stopped answering 10 s after it was sent.
- Run 3: `/status` answered 5 polls; the tree request went at the fifth, and `/status` was silent from 13 s
  later.
- Both times the app went on taking taps and scrolls on the phone's display while the runner was hung, so
  lldb was not holding the app.
- lldb (`device process attach --pid`) cannot attach to the hung runner, 2 of 2: it loads the runner's
  modules but the process never stops, so `bt all` and `process detach` are refused. A runner that was not
  hung stopped on attach (`SIGSTOP`). lldb on the Mac also has no on-disk shared cache for iOS 26.5.2
  ("libobjc.A.dylib is being read from process memory"), so system frames would have no symbols.
- Run 1 does not count: lldb attached to the runner during the launch and quit with the attach pending;
  the runner was gone 11 s after the launch returned, and each restart was refused with "Developer App
  Certificate is not trusted".
- The app's lldb log (`dbg-<udid>/lldb.log` on the Mac) ends at "1 location added to breakpoint 1"; lldb
  writes it in blocks, so it shows no breakpoint stop after the launch either way.

With the patch the tree route reads the app; unpatched it read SpringBoard, which is never under lldb.
Whether the driver that survived the launch at 22:34 and 23:05 on 5 Dec was the unpatched one is not
recorded. Not yet separated: whether any XCTest query of an
app under lldb hangs the runner (`/runningApp` asks `XCUIApplication(bundleIdentifier:).state` and takes no
snapshot), or only the snapshot the tree route takes. That is the next run: launch under lldb, `/runningApp`
alone, then `/viewHierarchy`, polling `/status` throughout.

