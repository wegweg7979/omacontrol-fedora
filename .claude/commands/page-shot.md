---
description: Screenshot the screen the OmaControl window is open on
argument-hint: "[output path]"
allowed-tools: Bash(cd:*), Bash(.claude/skills/omacontrol-testing/scripts/shot.sh:*), Bash(bin/omacontrol:*), Read
---

Capture the window:

!`cd "${CLAUDE_PROJECT_DIR:-$PWD}" && .claude/skills/omacontrol-testing/scripts/shot.sh "$ARGUMENTS" || true`

If it says the window is not open, open it with `bin/omacontrol` and try
again. Then read the image and describe what is on it.

To reach a page without clicking, ask the app for it — `bin/omacontrol showPage
power` — rather than editing `pageId`.
