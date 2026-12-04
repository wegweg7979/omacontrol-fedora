#!/usr/bin/env bash
# The whole of "is it done": the syntax holds, the app starts as its own
# process, the window maps with a page drawn, and it has nothing to say about
# itself on stderr.
#
# The app is not a plugin any more, so there is no manifest to validate and no
# shell to restart: the window is a process of its own, started the way the
# launcher starts it and quizzed through its own IPC target.
set -uo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
root=$(cd "$here/../../../.." && pwd)
cd "$root" || exit 1

fail=0
step() { printf '\n\033[1m── %s\033[0m\n' "$*"; }

step "shell syntax"
for f in bin/omacontrol bin/omacontrol-cli bin/omacontrol-migrate bin/install lib/*.sh; do
  [ -e "$f" ] || continue
  bash -n "$f" || { echo "  ^ $f"; fail=1; }
done
echo "checked $(ls lib/*.sh 2>/dev/null | wc -l) modules and $(ls bin | wc -l) scripts"

step "qmllint (Qt 6)"
"$here/lint-qml.sh" || fail=1

step "the app starts"
./bin/omacontrol quit >/dev/null 2>&1
rm -f "${TMPDIR:-/tmp}/omacontrol-verify.log"
./bin/omacontrol >"${TMPDIR:-/tmp}/omacontrol-verify.log" 2>&1 &
sleep 4

if ! ./bin/omacontrol status >/dev/null 2>&1; then
  echo "NOT UP — the process did not answer its own IPC target"
  fail=1
else
  status=$(./bin/omacontrol status)
  echo "$status"
  # A window mapped with a page that failed to load looks exactly like a
  # window mapped with a page drawn: the difference is what the window says
  # about itself, not the fact that it is there.
  if ! jq -e '.mapped == true and .loaded == true and .page != ""' <<<"$status" >/dev/null; then
    echo "UP BUT NOT DRAWN — see the log below"
    fail=1
  fi
  geom=$(hyprctl clients -j 2>/dev/null | jq -r '[.[]|select(.title=="OmaControl")][0]
    | if .==null then "" else "\(.size[0]) \(.size[1]) \(.floating)" end')
  if [ -z "$geom" ]; then
    echo "NO WINDOW — the process runs but nothing is mapped on the desktop"
    fail=1
  fi
fi

step "app log"
log=$(grep -v 'Ignoring unresolvable import' "${TMPDIR:-/tmp}/omacontrol-verify.log" 2>/dev/null)
[ -n "$log" ] && printf '%s\n' "$log" || echo "(nothing)"

# Every one of these has shipped here and none of them contains the word
# "error": a binding loop, an undefined reaching a QString, a page that did
# not load, and the case-mismatch message Quickshell gives for an ambiguous
# import. Grepping for "error" alone was how the first version of this passed
# a broken build.
if printf '%s' "$log" | grep -qiE \
   'error|binding loop|unable to assign|cannot assign|failed to load|not a type|non-existent property|TypeError|ReferenceError|is not a function|is not defined|\[undefined\]|case mismatch'; then
  fail=1
fi

step "verdict"
if [ "$fail" -eq 0 ]; then
  echo "clean — the change has been seen working (the window is still open)"
  rm -f "${XDG_RUNTIME_DIR:-/tmp}/omacontrol-unverified"
else
  echo "NOT clean — see above. This change is not done."
fi
exit "$fail"
