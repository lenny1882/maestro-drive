# Driving discipline

How to *use* this toolkit well. The rules at the top of `SKILL.md` are the
terse version, read before the first tap; this is the fuller account with the
evidence behind each one, and the home for the next such lesson.

**Skill-usage lessons live here, not in a project's memory.** The maestro toolkit
is global to any Flutter repo, so a lesson about *how to drive* travels only if it
ships with the skill. Written into a project's memory or its app notes, it does
not reach the next repo and it is not read at the moment it is needed — a memory
loaded at session start is not in front of you when the screen is, and a rule
loaded that way does not stop a covered screen being hand-walked. So:

- A load-bearing rule goes into `SKILL.md`'s "The rules, before anything else" — that
  is the text read immediately before driving.
- The fuller reasoning, and any lesson not weighty enough for that list, goes
  here.
- General conduct that is not about maestro (stopping mid-task, over-long
  answers) goes to the machine retrospective instead — it does not travel with
  the skill and does not belong in it.

The `PreToolUse` hook (`hooks/gate-journey-first.sh`, set up in
`reference/setup.md` § 5) is the *enforcement* half of the same idea: Claude's
Bash calls drive the app only through journey files in the project. Every action
verb on `driver.sh`'s command line, `script --steps`, a journey from a temp
directory, raw coordinates, the same inside a script file, and every call
straight at the driver or relay port are refused, and the refusal names the
journeys. There is no
override: running the call again does not get through. A raw tap on a node the
tree cannot reach goes in a journey file. Prose is read before the screen is on
the table; the hook fires while it is.

## The standing lessons

Each of these has failed repeatedly and recurred after a one-time correction —
which is why they are rules, not tips.

- **The journey is the unit of work, not a driver call.** Hand-walking a screen
  the project already has a journey for is the most repeated waste in this
  workflow. Before driving a screen, check whether a journey starts there; its header names its
  starting screen, so that is a one-line check. Run it if it does; write one as
  you go if none does. Listing the directory is not enough: the check is which
  screen each journey starts on.
- **Resolve and tap in the same call; never carry a coordinate across calls.** A
  form shifts 80–140 points when a keyboard opens or a menu closes, so a point
  read in one call and tapped in the next lands on nothing. `driver.sh` resolves
  and taps in one verb for exactly this reason.
- **Screenshots are for appearance only, never to locate a node.** Read state
  from the app — the network first, then the hierarchy, then source. A screenshot
  answers "what does this look like", not "where is the button". When a tap finds
  nothing, `find --explain` is the tool, not a screenshot.
- **A filled field is not a set value.** A control showing the right string may
  have committed nothing. Assert the committed value — an `expect` on what the
  form now reads, or a read-back — never the text visible in the field.
- **Test before you report a capability impossible.** The shipped docs and the
  skill's own assumptions are not authority over an empirical test on the
  connected device. The docs said physical iOS devices were unsupported; the
  driver drove one. Try it and report what happened.
- **A conf credential is readable only inside this toolkit's own process.**
  `config.sh` exports `APP_*` into the script that sources it, not into your
  shell, so `${APP_PIN}` in a hand-built Bash command is empty and the app
  answers as if the field were broken. Type a credential through a journey or a
  flow, never a raw shell command.
- **On the iPad, tap through the resolver — do not hand-roll the landscape
  transform.** The driver rotates portrait coordinates itself in landscape
  (`reference/driver-api.md`: `orientationAwarePoint`, the identity in portrait),
  and the resolver applies the same transform (item 8), so `tapon` lands correctly
  on the iPad in landscape. Hand-applying `device_x = 834 - app_y` on a raw `tap`
  transforms a point the driver then rotates again: a hand-converted `tap 599
  962` did nothing on two attempts where `tapon` on the card's label opened the
  same card first time. Raw `tap` is only for a node the
  tree cannot reach — the nav rail (item 26) — and even then you send app-space
  (portrait) coordinates, not a hand-rolled `834 - app_y`. Set the device to the
  app's orientation first (`driver.sh orient landscapeLeft`); skipping that step
  is what makes a hand-transform look necessary.
  Measured on a `landscapeLeft` iPad Pro 11-inch: a raw `tap` at the
  resolver's app-space point landed on the target, the hand-rolled `834 - app_y`
  point missed, and `find --explain` showed a pure offset with no rotation term
  (item 57).

- **A failed journey locks driving until the user clears it (item 181).** The
  hierarchy already has the field values, placeholders and layout, and the failure
  output lists the journeys that start on the screen it stopped on: that is the
  report. The hooks refuse everything else that drives, builds, reaches the Mac or
  reads the toolkit's source until the user runs `bin/unlock.sh`. Restarting the
  app would have discarded state that was already correct and cost 30–60 seconds
  each time. Example: a
  login sets the store, then `02-setup` fails because the location list has
  changed. The hierarchy shows the location field already empty and the store
  already set. Relaunching instead loses the stored store, and the login journey
  then fails because `Select Store` is gone. Reading the hierarchy resolves it in
  one call.

## When it works

A rule in the text read just before driving is applied at the moment it is
needed: reaching for a screenshot to see a stalled dropdown is caught — a
screenshot is for appearance, not locating — and the tap is retried instead.
That is the whole argument for keeping these here and in the rules, rather than
in a memory that is loaded and forgotten.

## Evidence behind the shorter rules

- **Credentials (`SKILL.md` rule 10).** `bin/config.sh` exports `APP_*` into the
  script that sources it, not into the session's shell. A hand-built command with
  `${APP_PIN}` in it sent an empty string four times, and the app answered "please
  enter the pin" as if the field were broken: a tooling fault that reads as an app
  defect.
- **Testing before reporting impossible (rule 13).** The shipped docs mirror said
  iOS physical devices were unsupported; the binary drove one. The mirror and the
  skill's own assumptions are not authority over a test on the connected device.
- **Residency (rule 12).** `nohup … &` returns a pid, prints nothing wrong, and is
  dead by the next call; measured over 21 attempts. `reference/connection.md` has
  the measurements and the two mechanisms that do survive.
