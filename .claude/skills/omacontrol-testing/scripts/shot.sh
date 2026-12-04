#!/usr/bin/env bash
# `grim -g` takes logical coordinates while a full `grim -o` capture is
# physical pixels, so: capture the window's monitor, and crop from that with
# the scale read out of hyprctl rather than assumed.
#
# The window is an ordinary toplevel now, so its geometry comes from
# `hyprctl clients` and the monitor from the client's own entry — not from
# `hyprctl layers`, which no longer has an OmaControl surface in it. The
# monitor is the one the client is on, not the focused one: the window stays
# where it was opened when the focus moves. The offset is taken relative to
# that monitor's origin, because a client's `at` is in the global layout and
# cropping with a global x falls outside a capture of a monitor that is not
# at 0,0.
set -uo pipefail
out=${1:-${XDG_RUNTIME_DIR:-/tmp}/omacontrol-page.png}

read -r monid wx wy ww wh < <(hyprctl clients -j | jq -r '
  [.[] | select(.title == "OmaControl")
   | "\(.monitor) \(.at[0]) \(.at[1]) \(.size[0]) \(.size[1])"][0] // empty')
[ -n "${monid:-}" ] || { echo "the OmaControl window is not open" >&2; exit 1; }

# The client's monitor is Hyprland's monitor id, not an index into the
# `hyprctl monitors` array — the two disagreed here, and cropping against the
# wrong monitor's origin captured the other screen.
read -r mon mx my s < <(hyprctl -j monitors | jq -r --argjson id "$monid" '
  (.[] | select(.id == $id)) // .[0] | "\(.name) \(.x) \(.y) \(.scale)"')

# Global unless it would land before the monitor's origin, in which case the
# compositor was already reporting it relative to that monitor.
xoff=$(( wx - mx )); [ "$xoff" -lt 0 ] && xoff=$wx
yoff=$(( wy - my )); [ "$yoff" -lt 0 ] && yoff=$wy

geom=$(awk -v w="$ww" -v h="$wh" -v x="$xoff" -v y="$yoff" -v s="$s" \
  'BEGIN { printf "%dx%d+%d+%d", w*s, h*s, x*s, y*s }')

full=$(mktemp --suffix=.png)
grim -o "$mon" "$full" || exit 1
magick "$full" -crop "$geom" +repage "$out" && rm -f "$full"
echo "$out"
