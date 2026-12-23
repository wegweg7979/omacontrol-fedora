# Part of OmaControl. Sourced by bin/omacontrol; not run on its own.

# ------------------------------------------------------------ image, rebase
#
# What image this machine is running, what a rebase onto the next one would do,
# and whether $HOME still matches the config payload baked into the image.
#
# None of the three is re-derived here. The image ships two tools that already
# answer them — `omarchy-hurunagus-configs --plan` (which files a replay would
# create or stash) and `hurubase --check <address>` (the preflight a rebase
# would run, refusals and all) — and a page that disagreed with the tool that
# applies the change would be worse than no page. This module reads them, and
# hands the two runs themselves to a terminal (see "the two runs" below).

# Where the image keeps the payload it replays into $HOME, and the Flatpaks it
# suggests rather than installs.
OMACONTROL_PAYLOAD=${OMACONTROL_PAYLOAD:-/usr/share/hurunagus/config}
OMACONTROL_PAYLOAD_FLATPAKS=${OMACONTROL_PAYLOAD_FLATPAKS:-/usr/share/hurunagus/flatpaks.list}
OMACONTROL_REBASE_STATE=${OMACONTROL_REBASE_STATE:-${HURUBASE_VAR_STATE:-/var/lib/hurubase}/state}

# The registry address a deployment came from, with the transport prefixes
# rpm-ostree and bootc put in front of it taken off. Same list hurubase's
# normalize_ref strips, because the two are handing the same string to the same
# tool.
image_ref_of() {
  local ref=${1:-}
  printf '%s' "$ref" | sed -E '
    s#^ostree-unverified-image:docker://##
    s#^ostree-unverified-image:registry:##
    s#^ostree-unverified-registry:##
    s#^ostree-image-signed:docker://##
    s#^ostree-unverified-image:##
    s#^docker://##'
}

# The address this machine booted from: the same string the menu's rebase row
# hands hurubase, taken out of the deployment rather than asked for.
image_booted_ref() {
  image_ref_of "$(capture rpm-ostree status --json 2>/dev/null \
    | jq -r '(.deployments[]? | select(.booted == true)
             | (."container-image-reference" // .origin // ""))' 2>/dev/null)" | head -n1
}

# The address a staged deployment will boot, when there is one. The plan is
# about the image that is *next*, so a staged deployment is what it should be
# asked about rather than the one already running.
image_staged_ref() {
  image_ref_of "$(capture rpm-ostree status --json 2>/dev/null \
    | jq -r '([.deployments[]? | select(.staged == true)] | .[0]
             | (."container-image-reference" // .origin // "")) // ""' 2>/dev/null)" | head -n1
}

# hurubase is deliberately not baked into the image — the menu wrapper fetches
# one on first use — so it is found the way that wrapper finds it, including the
# cache it fetches into.
image_hurubase() {
  local candidate cache
  cache="${XDG_CACHE_HOME:-$HOME/.cache}/hurunagus-rebase/hurubase"
  for candidate in "${HURUBASE:-}" "$HOME/.local/bin/hurubase" \
                   /usr/bin/hurubase /usr/local/bin/hurubase \
                   "$cache" "$HOME/Documents/GitHub/hurunagus-rebase/hurubase"; do
    [[ -n $candidate && -x $candidate ]] && { printf '%s' "$candidate"; return 0; }
  done
  return 1
}

image_replay_tool() {
  local candidate
  for candidate in "${OMARCHY_HURUNAGUS_CONFIGS:-}" \
                   "$(command -v omarchy-hurunagus-configs 2>/dev/null)" \
                   /usr/sbin/omarchy-hurunagus-configs /usr/bin/omarchy-hurunagus-configs; do
    [[ -n $candidate && -x $candidate ]] && { printf '%s' "$candidate"; return 0; }
  done
  return 1
}

# The plugins a replay would switch off. The replay writes shell.json whole
# from the image's copy, and "enabled" *is* a reference in that file — so a
# plugin of yours that the image's shell.json does not name loses its slot, and
# the page says which ones with the command that brings each back.
#
# Both files are read here and compared; no tool is needed for that, and asking
# for one would answer "nothing at risk" on a machine that cannot replay at all.
image_plugins_off() {
  local user_shell payload_shell plugin_dirs
  user_shell="$HOME/.config/omarchy/shell.json"
  payload_shell="$OMACONTROL_PAYLOAD/.config/omarchy/shell.json"
  [[ -f $user_shell && -f $payload_shell ]] || { echo '[]'; return; }
  # -L, so a plugin symlinked in from a checkout counts as installed — the same
  # reason lib/plugins.sh follows links.
  plugin_dirs=$(find -L "$HOME/.config/omarchy/plugins" -mindepth 1 -maxdepth 1 -type d \
    -printf '%f\n' 2>/dev/null | jq -Rn '[inputs | select(length > 0)]')

  emit_json "$(jq -c -s --argjson dirs "${plugin_dirs:-[]}" '
    def ids:
      ([.. | objects | .id? | select(type == "string" and length > 0)] | unique)
      - ([.. | objects | .disabledPlugins? // [] | .[]
          | select(type == "string")] | unique);
    (.[0] | ids) as $running
    | (.[1] | ids) as $payload
    | [ $running[] | select(. as $id | ($payload | index($id)) == null)
        | select(. as $id | ($dirs | index($id)) != null) ]' \
    "$user_shell" "$payload_shell")" '[]'
}

# What a replay would do, file by file. `--plan` prints one `action<TAB>path`
# line per payload file and writes nothing, so the answer is the tool's own.
#
# A refused entry prints no action line and says so on stderr, which `capture`
# does not carry — so the refusal count is read separately, rather than letting
# the totals quietly understate what would happen.
image_replay() {
  local tool plan refused
  tool=$(image_replay_tool) || { printf '{"available":false}'; return; }
  # Both streams, one run: the action lines are on stdout and the refusals are
  # named on stderr, and the parser below only reads lines that begin with an
  # action, so the prose that comes with them costs nothing.
  plan=$(read_bounded err "${OMACONTROL_REPLAY_TIMEOUT:-15}" "$tool" --plan) || true
  # Only the summary line counts: an action line is a path, and a path is free
  # to contain the words "refuse 2".
  refused=$(printf '%s' "$plan" | grep -E 'would create [0-9]+' \
    | grep -oE 'refuse [0-9]+' | awk '{s += $2} END {print s + 0}')
  # The tool ends with a summary line. Without it the read was cut short, and a
  # prefix of a plan counted as a whole one is a wrong answer, not a small one.
  complete=false
  grep -q 'leave .* unchanged' <<<"$plan" && complete=true

  emit_json "$(printf '%s\n' "$plan" \
    | awk -F'\t' '$1 ~ /^(identical|create|backup)$/ && NF >= 2 { print $1 "\t" $2 }' \
    | jq -R -n -c --argjson off "$(image_plugins_off)" --argjson refused "${refused:-0}" \
        --argjson complete "${complete:-false}" '
        [ inputs | split("\t") | { action: .[0], path: .[1] } ] as $files
        | { available: true,
            files: ($files | length),
            identical: ([ $files[] | select(.action == "identical") ] | length),
            create: ([ $files[] | select(.action == "create") ] | length),
            backup: ([ $files[] | select(.action == "backup") ] | length),
            refused: $refused,
            complete: $complete,
            changes: [ $files[] | select(.action != "identical") ],
            pluginsOff: $off }')" '{"available":true}'
}

# The Flatpaks the image suggests and this machine does not have. Reads the
# image's own list; installing is somebody else's decision, so nothing here
# does more than name them.
image_flatpaks() {
  local list=$OMACONTROL_PAYLOAD_FLATPAKS offered installed
  [[ -f $list ]] || { echo '{"offered":[],"total":0}'; return; }
  offered=$(awk -F'#' '
    /^[[:space:]]*#/ { next }
    {
      id = $1
      gsub(/^[[:space:]]+|[[:space:]]+$/, "", id)
      if (id == "") next
      summary = ""
      if (NF > 1) { summary = $2; gsub(/^[[:space:]]+|[[:space:]]+$/, "", summary) }
      printf "%s\t%s\n", id, summary
    }' "$list" | jq -Rn '[ inputs | split("\t") | { id: .[0], summary: (.[1] // "") } ]')
  installed=$(capture flatpak list --app --columns=application 2>/dev/null \
    | jq -Rn '[ inputs | select(length > 0) ]')

  emit_json "$(jq -cn --argjson offered "${offered:-[]}" --argjson installed "${installed:-[]}" '
    { total: ($offered | length),
      offered: [ $offered[] | select(.id as $id | ($installed | index($id)) == null) ] }' 2>/dev/null)" \
    '{"offered":[],"total":0}'
}

# hurubase records the rebase it started, in its own file, so the page knows one
# is under way without guessing from the deployments.
#
# It writes that file as root with mode 600, so the user's own poll can only
# see that it exists — which is enough for the one thing that matters here: the
# preflight must not be run while a rebase is recorded (see image_plan). The
# fields are read when the file happens to be readable.
image_rebase_state() {
  [[ -e $OMACONTROL_REBASE_STATE ]] || { echo '{"recorded":false}'; return; }
  if [[ -r $OMACONTROL_REBASE_STATE ]]; then
    emit_json "$(jq -Rn -c '
      [ inputs | capture("^(?<key>[a-z]+)=(?<value>.*)$") | { key, value } ]
      | from_entries | . + { recorded: true }' <"$OMACONTROL_REBASE_STATE" 2>/dev/null)" \
      '{"recorded":true}'
    return
  fi
  echo '{"recorded":true}'
}

# What the page polls: the deployment, the replay plan and the Flatpak list.
# All three read the machine, none reads the network — the rebase preflight,
# which does, is `image plan` and is asked for rather than polled.
image_state() {
  par_begin || { echo '{}'; return; }
  par_run deployment fedora_image
  par_run rebase image_rebase_state
  par_run replay image_replay
  par_run flatpaks image_flatpaks
  # The two addresses are asked in the same block as everything else: both are
  # an `rpm-ostree status`, and reading one after the wait would put a second
  # serial call in front of every poll.
  par_run ref image_booted_ref
  par_wait

  local deployment rebase replay flatpaks hurubase replay_tool ref

  deployment=$(emit_json "$(par_get deployment '{}')" '{}')
  rebase=$(emit_json "$(par_get rebase '{"recorded":false}')" '{}')
  replay=$(emit_json "$(par_get replay '{}')" '{}')
  flatpaks=$(emit_json "$(par_get flatpaks '{"offered":[],"total":0}')" '{}')
  ref=$(par_get ref '')
  hurubase=$(image_hurubase || true)
  replay_tool=$(image_replay_tool || true)
  par_end

  jq -cn \
    --argjson deployment "$deployment" \
    --argjson rebase "$rebase" \
    --argjson replay "$replay" \
    --argjson flatpaks "$flatpaks" \
    --arg ref "${ref:-}" \
    --arg hurubase "${hurubase:-}" \
    --arg replayTool "${replay_tool:-}" \
    --arg payload "${OMACONTROL_PAYLOAD:-}" \
    '{ deployment: $deployment,
       rebase: $rebase,
       replay: $replay,
       flatpaks: $flatpaks,
       ref: $ref,
       tools: { hurubase: $hurubase, replay: $replayTool },
       payload: $payload }'
}

# The rebase preflight, in the tool's own words: `hurubase --check` prints a
# plan, its warnings, its refusals and the target's notes, then changes
# nothing — while no rebase is recorded.
#
# It is NOT read-only in one case, and that case decides the guard below: with a
# state file present hurubase dispatches to its continue/finish paths before it
# ever looks at `--check`, and those prompt on /dev/tty and can adopt files into
# $HOME. A page that ran it on open mid-rebase would be asking questions on
# somebody else's terminal. So while a rebase is recorded the preflight is not
# run at all, and says so.
#
# The registry round trip is why this is asked for on opening the page and never
# on the poll.
OMACONTROL_PLAN_TIMEOUT=${OMACONTROL_PLAN_TIMEOUT:-45}

image_plan() {
  local tool ref out rc reason
  # The rebase guard comes before anything else — including the hunt for
  # hurubase: mid-rebase the answer is "not now", and it does not become "not
  # installed" just because the tool is missing.
  if [[ -e $OMACONTROL_REBASE_STATE ]]; then
    printf '{"available":true,"skipped":"rebase-recorded","sections":[]}'
    return
  fi

  tool=$(image_hurubase) || { printf '{"available":false,"sections":[]}'; return; }

  ref=${1:-}
  if [[ -n $ref ]]; then
    ref=$(printf '%s' "$ref" | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')
    reason=$(image_ref_reason "$ref") || {
      jq -cn --arg error "$reason" \
        '{ available: true, ref: "", error: $error, exit: 2, completed: false, sections: [] }'
      return
    }
  else
    # The image that is next, not the one already running: a staged deployment
    # is what a reboot will boot, and asking about the booted one short-circuits
    # to "already running" and certifies nothing.
    ref=$(image_staged_ref)
    [[ -n $ref ]] || ref=$(image_booted_ref)
  fi
  if [[ -z $ref ]]; then
    printf '{"available":true,"ref":"","error":"no deployment could be read, so there is nothing to plan for","exit":2,"completed":false,"sections":[]}'
    return
  fi

  out=$(read_bounded err "$OMACONTROL_PLAN_TIMEOUT" "$tool" --check "$ref")
  rc=$?

  emit_json "$(printf '%s\n' "$out" \
    | sed -E 's/\x1b\[[0-9;]*m//g' \
    | awk -F'\t' '
        /^== / { heading = $0; sub(/^==[[:space:]]*/, "", heading); next }
        {
          line = $0
          sub(/^[[:space:]]+/, "", line)
          sub(/[[:space:]]+$/, "", line)
          if (line == "") next
          kind = "note"
          if (line ~ /^! /) { kind = "warning"; sub(/^![[:space:]]*/, "", line) }
          else if (line ~ /^• /) { kind = "info"; sub(/^•[[:space:]]*/, "", line) }
          else if (line ~ /^✓ /) { kind = "ok"; sub(/^✓[[:space:]]*/, "", line) }
          else if (line ~ /^error:/) { kind = "error"; sub(/^error:[[:space:]]*/, "", line) }
          printf "%s\t%s\t%s\n", heading, kind, line
        }' \
    | jq -R -n -c --arg ref "$ref" --argjson rc "${rc:-0}" --arg tool "$tool" '
        [ inputs | split("\t") | { section: .[0], kind: .[1], text: (.[2:] | join("\t")) } ] as $rows
        # Hurubase prints its sections in the order it wants them read. group_by
        # sorts by name and would put Plan first and Warnings last; the headings
        # are collected in the order they arrived instead, and the rows follow.
        | ($rows | map(.section)
           | reduce .[] as $title ([]; if index($title) == null then . + [$title] else . end)) as $order
        | [ $order[] as $title
            | { title: $title,
                items: [ $rows[] | select(.section == $title) | { kind, text } ] } ] as $sections
        | { available: true,
            ref: $ref,
            tool: $tool,
            exit: $rc,
            # hurubase exits 1 both for "refused, see the refusals" and for an
            # early die (unreachable registry, unreadable deployments). The two
            # are told apart by whether it got as far as printing its headings:
            # an early failure prints one error line under no heading at all.
            completed: (($rc == 0)
                        or (($rc == 1) and ([ $sections[] | select(.title != "") ] | length > 0))),
            sections: $sections,
            refusals: ([ $sections[].items[] | select(.kind == "error") ] | length),
            warnings: ([ $sections[].items[] | select(.kind == "warning") ] | length) }')" \
    '{"available":true}'
}


# ------------------------------------------------------------- the two runs
#
# Neither run happens in this process. A replay rewrites $HOME and a rebase
# reboots the box; both tools print progress, ask questions, and — for the
# rebase — need root. So they run in a terminal, where a prompt is a prompt and
# a password is typed into sudo and nowhere else. This follows the menu's own
# rebase wrapper for the same reason: the window decides that this is worth
# doing, the terminal does it.

# A terminal of its own, detached, so the caller is not left waiting on a
# window: the command line ends with its own "press enter to close".
#
# A real terminal comes first, because these launches are one-shot. Omarchy's
# `launch-or-focus-tui` derives its window id from the *first word* of the
# command — `bash` here — so two launches share one window: a replay started
# while a rebase terminal was still open would only focus that window, run
# nothing, and still look started. It is the fallback, with an id per call.
image_terminal() {
  local line=$1 term
  for term in foot kitty alacritty; do
    if command -v "$term" >/dev/null 2>&1; then
      setsid "$term" -e bash -c "$line" >/dev/null 2>&1 &
      return 0
    fi
  done
  if command -v omarchy-launch-or-focus-tui >/dev/null 2>&1; then
    setsid omarchy-launch-or-focus-tui \
      "--app-id=org.omacontrol.image.$$" "bash -c $(printf '%q' "$line")" >/dev/null 2>&1 &
    return 0
  fi
  return 1
}

# An address a rebase may be handed. hurubase refuses the same three things
# itself; a row that launches a terminal should not do so for a typo.
image_ref_reason() {
  local ref=${1:-}
  [[ -n $ref ]] || { echo "no image address"; return 1; }
  case $ref in
    *[[:space:]\'\"]*) echo "an image address has no spaces or quotes: '$ref'"; return 1 ;;
    *nvidia*) echo "this project does not ship nvidia-flavoured images: '$ref'"; return 1 ;;
  esac
  [[ $ref == */*:* ]] || { echo "'$ref' is not an image address (registry/owner/name:tag)"; return 1; }
  return 0
}

# The payload's own tool, run. In a terminal already, it runs here: its output
# and its exit status are then the caller's, which is what someone typing this
# wants. From the window there is nowhere for that output to go, so it gets a
# terminal of its own.
image_replay_run() {
  local tool flags="" flag
  tool=$(image_replay_tool) || die "omarchy-hurunagus-configs is not on this machine"
  for flag in "$@"; do
    case $flag in
      --no-theme|--no-reload) flags+=" $flag" ;;
      *) die "image replay: unknown option '$flag'" ;;
    esac
  done

  # Asked of stdin, not stdout: bin/omacontrol-cli pipes everything it prints
  # through a bounded head, so its own stdout is never a terminal — but a person
  # running this has one on stdin, and the window does not.
  if [[ -t 0 ]]; then
    # shellcheck disable=SC2086 # flags is a list of known words, built above
    "$tool" $flags
    return
  fi

  image_terminal "$(printf '%q' "$tool")$flags; printf '\n[press enter to close] '; read -r _" \
    || die "no terminal to run the replay in"
  jq -cn --arg tool "$tool" '{ started: true, tool: $tool, inTerminal: true }'
}

# A rebase, handed to a terminal under sudo. hurubase asks its own questions
# there, one at a time, exactly as it does from the menu.
image_rebase_run() {
  local hurubase ref reason
  ref=${1:-}
  [[ -n $ref ]] || ref=$(image_booted_ref)
  reason=$(image_ref_reason "$ref") || die "$reason"
  hurubase=$(image_hurubase) \
    || die "hurubase is not installed; the menu's Rebase row fetches one on first use"

  # stdin, for the reason above: sudo and hurubase both read /dev/tty, and a
  # caller with no terminal cannot answer either of them.
  if [[ -t 0 ]]; then
    sudo "$hurubase" "$ref"
    return
  fi

  image_terminal "sudo $(printf '%q' "$hurubase") $(printf '%q' "$ref"); printf '\n[press enter to close] '; read -r _" \
    || die "no terminal to hand the rebase to"
  jq -cn --arg ref "$ref" '{ started: true, ref: $ref, inTerminal: true }'
}

# ------------------------------------------------------- saying so at login
#
# The image's autostart entry asks this, not the page. It answers one question —
# is there something about the image worth a window today — and remembers the
# image it said it for: a drift that is still there at the next login has
# already been said, and a box that repeats itself every morning is a box whose
# notices stop being read. The two reasons are remembered apart: a configs
# notice must not mark the flatpak list as offered, or that one never fires.
image_notice_state() {
  printf '%s' "${XDG_STATE_HOME:-$HOME/.local/state}/omacontrol/image-notice.json"
}

image_notice_read() {
  local file
  file=$(image_notice_state)
  [[ -f $file ]] && { emit_json "$(read_file "$file")" '{}' && return; }
  echo '{}'
}

image_notice() {
  local seen version replay changes offers due=false reason=""
  # Nothing about an image to say on a host that is not one: a mutable Fedora or
  # an Arch machine has no payload and no deployments, and the autostart entry
  # must not open a window there to say so.
  if ! omacontrol_image_mode; then
    jq -cn '{ due: false, reason: "not-an-image", version: "", changes: 0, offers: 0, seen: {} }'
    return
  fi
  seen=$(image_notice_read)
  version=$(fedora_image | jq -r '.version // ""')
  replay=$(image_replay)
  changes=$(( $(jq -r '.create // 0' <<<"$replay") + $(jq -r '.backup // 0' <<<"$replay") ))
  offers=$(image_flatpaks | jq -r '.offered | length')

  if (( changes > 0 )) && [[ $version != "$(jq -r '.seenImage // ""' <<<"$seen")" ]]; then
    due=true reason="configs"
  elif (( offers > 0 )) && [[ $(jq -r '.flatpaksOffered // false' <<<"$seen") != true ]]; then
    due=true reason="flatpaks"
  fi

  jq -cn --arg version "$version" --arg reason "$reason" --argjson due "$due" \
    --argjson changes "$changes" --argjson offers "$offers" \
    --argjson seen "$seen" \
    '{ due: $due, reason: $reason, version: $version, changes: $changes,
       offers: $offers, seen: $seen }'
}

# Records what the window actually showed. An empty flatpak list means there was
# nothing to offer, so it stays false and is offered again when the image starts
# suggesting one.
image_notice_mark() {
  local file version offers body
  file=$(image_notice_state)
  version=$(fedora_image | jq -r '.version // ""')
  offers=$(image_flatpaks | jq -r '.offered | length')
  body=$(jq -cn --arg version "$version" --arg at "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
    --argjson offers "${offers:-0}" \
    '{ seenImage: $version, seenAt: $at, flatpaksOffered: ($offers > 0) }')
  printf '%s\n' "$body" | write_file "$file" managed \
    || die "could not record that the notice was shown"
  printf '%s\n' "$body"
}

image_cmd() {
  local action=${1:-}
  case $action in
    state) image_state ;;
    plan) shift; image_plan "${1:-}" ;;
    replay) shift; image_replay_run "$@" ;;
    rebase) shift; image_rebase_run "${1:-}" ;;
    notice) shift; [[ ${1:-} == --mark ]] && image_notice_mark || image_notice ;;
    *) die "unknown image action '$action'" ;;
  esac
}
