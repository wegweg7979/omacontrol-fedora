#!/usr/bin/env bash
# The qmllint on PATH is Qt 5's and Quickshell is Qt 6. Qt 5's cannot parse a
# typed function signature — `function show(): void`, which IpcHandler
# requires — and exits 255 with no output when it meets one, so shell.qml is
# never linted by it and a clean run from it is worth nothing.
#
# `qs.*` is what Quickshell aliases to the Omarchy shell directory, so the
# import root has to carry a `qs` link or every import fails.
#
# With no Qt 6 qmllint to be found this used to print "skipped" and exit 0 —
# which verify.sh then reported as a pass, turning "not verified" into
# "verified fine" (the exact failure qmllint-filter.py was written against).
# It now fails loudly: install qt6-declarative (Arch: /usr/lib/qt6/bin/qmllint;
# Fedora: /usr/lib64/qt6/bin/qmllint, in image via the hurunagus-hyprland
# build), or point OMACONTROL_QMLLINT at a binary.
set -uo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)

lint=${OMACONTROL_QMLLINT:-}
if [ -z "$lint" ]; then
  for candidate in /usr/lib64/qt6/bin/qmllint /usr/lib/qt6/bin/qmllint "$(command -v qmllint6 2>/dev/null)"; do
    [ -n "$candidate" ] && [ -x "$candidate" ] && { lint=$candidate; break; }
  done
fi
if [ -z "$lint" ] || [ ! -x "$lint" ]; then
  cat >&2 <<'EOF'
lint-qml: no executable Qt 6 qmllint found — refusing to pass unverified.
Looked in: /usr/lib64/qt6/bin/qmllint (Fedora), /usr/lib/qt6/bin/qmllint (Arch),
$OMACONTROL_QMLLINT if set. Install qt6-declarative, or run inside the
hurunagus-hyprland image where /usr/lib64/qt6/bin/qmllint ships.
EOF
  exit 2
fi
# A path check is not enough: a Qt 5 qmllint (or any stub) at an odd path
# would lint nothing and the filter would report "nothing new". Ask the
# binary what it is, and refuse anything that does not answer 6.x.
ver=$("$lint" --version 2>&1 | head -1)
case "$ver" in
  *" 6."*) ;;
  *) echo "lint-qml: $lint reports '$ver' — not a Qt 6 qmllint, refusing (set OMACONTROL_QMLLINT to a Qt 6 binary)" >&2; exit 2 ;;
esac
# The baseline records which qmllint made it, so a version bump reads as one.
ver_num=$(printf '%s\n' "$ver" | grep -oE '[0-9]+(\.[0-9]+)+' | head -1)

imports="${XDG_RUNTIME_DIR:-/tmp}/omacontrol-qsimports"
mkdir -p "$imports"
ln -sfn /usr/share/omarchy/shell "$imports/qs"

"$lint" -I "$imports" "$root"/*.qml "$root"/ui/*.qml "$root"/sections/*.qml 2>&1 \
  | ROOT="$root" QMLLINT_VERSION="$ver_num" python3 "$(dirname "${BASH_SOURCE[0]}")/qmllint-filter.py" "$@"
