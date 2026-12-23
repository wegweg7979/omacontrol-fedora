---
name: omacontrol-testing
description: Verify an OmaControl change in the running app. Use after editing any .qml file or shell.qml — QML is compiled into the running process, so a change that has not been seen in a window started after it has not been seen working. Covers the relaunch loop, reading QML errors off the app's stderr, Qt 6 qmllint against a baseline, driving the window with wtype, and screenshotting a page.
allowed-tools: Bash, Read, Grep, Glob
---

# Verifying a change in the running app

## What needs the app restarted

OmaControl is its own Quickshell process now, not a plugin inside
`omarchy-shell`, so restarting it costs nothing but this window.

| Changed | Live when |
| --- | --- |
| `*.qml`, `shell.qml` | Quickshell reloads a changed config by itself, but a reload that failed is silent — restart it with `bin/omacontrol quit` then `bin/omacontrol`, and read `bin/omacontrol status` |
| `lib/*.sh`, `bin/omacontrol-cli` | **immediately** — the window spawns `bash bin/omacontrol-cli …` per call and it re-sources every module at the top of each invocation |

The one exception on the last row: a long-lived watcher already running —
`audio watch` and `power watch` — holds the code it started with until its
page is closed and reopened. Close the page and come back.

## The loop

```bash
.claude/skills/omacontrol-testing/scripts/verify.sh
```

Runs `bash -n` over `lib/` and `bin/`, runs qmllint, starts the app the way the
launcher does, asks it through its own IPC target whether the window is
**mapped with a page drawn**, and prints what the app said on stderr. It exits
non-zero if any of that failed.

Two things about it are deliberate:

- **It asks the app, not the compositor.** `bin/omacontrol status` reports what
  the process believes — mapped, and `loaded` — so a window that is up with a
  page that failed to load reads differently from one that drew.
- **It reads stderr, not the journal.** The app runs as its own process, so
  that is where Quickshell prints QML errors and where the previous version of
  this, watching the journal, saw nothing.

## qmllint, and why it is a baseline

```bash
.claude/skills/omacontrol-testing/scripts/lint-qml.sh            # what is new
.claude/skills/omacontrol-testing/scripts/lint-qml.sh --update   # re-record
```

The `qmllint` on `PATH` is Qt 5's and Quickshell is Qt 6: Qt 5's cannot parse
a typed function signature — `function show(): void`, which `IpcHandler`
requires — and exits 255 with no output when it meets one, so a file with one is
never linted by it and a clean run from it is worth nothing. The script looks
for a Qt 6 binary — `$OMACONTROL_QMLLINT`, then `/usr/lib64/qt6/bin/qmllint` on
Fedora, then `/usr/lib/qt6/bin/qmllint` on Arch — asks it `--version`, and
refuses anything that does not answer 6.x with exit 2, so a host without one
fails loudly instead of passing unverified. It links the `qs` import root
Quickshell aliases.

Qt 6's emits about two hundred findings on a clean tree, because it cannot
type the `Style` and `ShellColor` singletons, the parent chain a row walks to reach
its page, or anything reached through a `Loader`'s `item`. Excusing those by
*category* was tried and removed 679 findings out of 679 — an undefined
identifier anywhere read as clean. So `qmllint-baseline.txt` records a
known-good tree and the script reports the difference. Its first line records
which qmllint recorded it (`# qmllint 6.12.1`): a run under a different version
says so, because a Qt bump otherwise shows up as a diff nobody can explain.
Regenerate it with `--update` when a real fix removes findings, and read the
diff before committing it.

The authoritative check is still the app loading the file. qmllint passes
nearly everything regardless of merit.

## Driving it from the keyboard

`wtype` types into whatever holds keyboard focus, and the window has it while
it is focused — so check it is the active window before every burst:

```bash
hyprctl activewindow -j | jq -e 'select(.title=="OmaControl")' >/dev/null \
  && wtype "/" && wtype "blur"
```

Skip that check and the keystrokes go to the terminal you are working in.

## Screenshotting a page

```bash
.claude/skills/omacontrol-testing/scripts/shot.sh [out.png]
```

The window is an ordinary toplevel now, so its geometry comes from
`hyprctl clients` and its monitor from the client's own `monitor` field — which
is Hyprland's monitor **id**, not an index into the `hyprctl monitors` array;
the two disagreed on this host and cropping against the wrong monitor's origin
captured the other screen's contents. `grim -g` takes logical coordinates while
a full `grim -o` capture is physical pixels, so the script captures that monitor
and crops from it, with the scale read out of `hyprctl monitors` rather than
assumed.

The shot is the window itself, so what it shows is what the page shows.

To reach a page without clicking, ask the app for it — `bin/omacontrol showPage
power` — rather than editing `pageId` and restarting.

## Gotchas

- **`bin/omacontrol quit` is how a test ends.** Closing the window kills the
  process, and the window is the app: there is no hidden instance to return to.
- **`Escape` closes the window, and so does `toggle` when it is already open.**
  Both will end a test half way through. `Escape` only clears the search when
  the search box has focus.
- **QML errors surface on the app's stderr.** Grep for `qml`, `not a type`,
  `non-existent property`, `binding loop`, `unable to assign` and
  `case mismatch` — a binding loop and an undefined reaching a QString contain
  no word "error" and were how an earlier version of `verify.sh` passed a
  broken build.
- **A `git` command inside a plugin directory no longer affects this window.**
  It used to: the shell reloaded its plugins on any change under
  `~/.config/omarchy/plugins`, and the window lived there. It does not any
  more — but `bin/omacontrol plugin update` still detaches for the updates it
  starts, because the *shell* may go down and back up under them.
- **Before refactoring `lib/`, capture the state document** with
  `scripts/state-diff.sh capture` and compare afterwards. The document is the
  whole contract between the shell side and the window.
