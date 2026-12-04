---
description: Lint OmaControl without opening a window — bash syntax and Qt 6 qmllint
allowed-tools: Bash(cd:*), Bash(bash -n:*), Bash(.claude/skills/omacontrol-testing/scripts/lint-qml.sh:*)
---

Shell syntax:

!`cd "${CLAUDE_PROJECT_DIR:-$PWD}" && for f in bin/omacontrol bin/omacontrol-cli bin/omacontrol-migrate bin/install lib/*.sh; do bash -n "$f" || echo "FAILED: $f"; done; echo "bash -n: $(ls lib/*.sh | wc -l) modules + $(ls bin | wc -l) scripts checked"`

Qt 6 qmllint:

!`cd "${CLAUDE_PROJECT_DIR:-$PWD}" && .claude/skills/omacontrol-testing/scripts/lint-qml.sh 2>&1 | tail -25 || true`

Summarise what is wrong, if anything. The four expected classes of qmllint
finding are counted rather than listed — a change in those counts is worth a
look, but they are not errors. Nothing here opens the window, so it does not
tell you the change works; only `/verify` does that.
