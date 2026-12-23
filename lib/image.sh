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
# applies the change would be worse than no page. This module only reads them.

# Where the image keeps the payload it replays into $HOME, and the Flatpaks it
# suggests rather than installs.
OMACONTROL_PAYLOAD=${OMACONTROL_PAYLOAD:-/usr/share/hurunagus/config}
OMACONTROL_PAYLOAD_FLATPAKS=${OMACONTROL_PAYLOAD_FLATPAKS:-/usr/share/hurunagus/flatpaks.list}
OMACONTROL_REBASE_STATE=${OMACONTROL_REBASE_STATE:-/var/lib/hurubase/state}

# The registry address this machine booted from: the same string the menu's
# rebase row hands hurubase, taken out of the deployment rather than asked for.
image_booted_ref() {
  capture rpm-ostree status --json 2>/dev/null | jq -r '
    (.deployments[]? | select(.booted == true)
     | (."container-image-reference" // .origin // ""))
    | sub("^ostree-unverified-image:docker://"; "")
    | sub("^ostree-unverified-registry:"; "")
    | sub("^ostree-image-signed:docker://"; "")
    | sub("^ostree-unverified-image:"; "")' 2>/dev/null | head -n1
}

# hurubase is deliberately not baked into the image — the menu wrapper fetches
# one into ~/.cache on first use — so it is found the way that wrapper finds it.
image_hurubase() {
  local candidate
  for candidate in "${HURUBASE:-}" "$HOME/.local/bin/hurubase" \
                   /usr/bin/hurubase /usr/local/bin/hurubase \
                   "$HOME/Documents/GitHub/hurunagus-rebase/hurubase"; do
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
image_plugins_off() {
  local tool user_shell payload_shell plugin_dirs
  tool=$(image_replay_tool) || { echo '[]'; return; }
  user_shell="$HOME/.config/omarchy/shell.json"
  payload_shell="$OMACONTROL_PAYLOAD/.config/omarchy/shell.json"
  [[ -f $user_shell && -f $payload_shell ]] || { echo '[]'; return; }
  plugin_dirs=$(find "$HOME/.config/omarchy/plugins" -mindepth 1 -maxdepth 1 -type d -printf '%f\n' 2>/dev/null \
    | jq -Rn '[inputs | select(length > 0)]')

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
image_replay() {
  local tool plan
  tool=$(image_replay_tool) || { printf '{"available":false}'; return; }
  plan=$(capture "$tool" --plan 2>/dev/null) || plan=""

  emit_json "$(printf '%s\n' "$plan" \
    | awk -F'\t' '$1 ~ /^(identical|create|backup)$/ && NF >= 2 { print $1 "\t" $2 }' \
    | jq -R -n -c --argjson off "$(image_plugins_off)" '
        [ inputs | split("\t") | { action: .[0], path: .[1] } ] as $files
        | { available: true,
            files: ($files | length),
            identical: ([ $files[] | select(.action == "identical") ] | length),
            create: ([ $files[] | select(.action == "create") ] | length),
            backup: ([ $files[] | select(.action == "backup") ] | length),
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

# hurubase records the rebase it started, in its own file, so the page knows
# which step the machine is on without guessing from the deployments.
image_rebase_state() {
  [[ -r $OMACONTROL_REBASE_STATE ]] || { echo '{}'; return; }
  emit_json "$(jq -Rn -c '
    [ inputs | capture("^(?<key>[a-z]+)=(?<value>.*)$") | { key, value } ]
    | from_entries' <"$OMACONTROL_REBASE_STATE" 2>/dev/null)" '{}'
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
  par_wait

  local deployment rebase replay flatpaks hurubase replay_tool ref

  deployment=$(emit_json "$(par_get deployment '{}')" '{}')
  rebase=$(emit_json "$(par_get rebase '{}')" '{}')
  replay=$(emit_json "$(par_get replay '{}')" '{}')
  flatpaks=$(emit_json "$(par_get flatpaks '{"offered":[],"total":0}')" '{}')
  ref=$(image_booted_ref)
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
# nothing. It reaches the registry for the target digest, which is why this is
# asked for on opening the page and never on the poll.
OMACONTROL_PLAN_TIMEOUT=${OMACONTROL_PLAN_TIMEOUT:-45}

image_plan() {
  local tool ref out rc
  tool=$(image_hurubase) || { printf '{"available":false}'; return; }
  ref=${1:-}
  [[ -n $ref ]] || ref=$(image_booted_ref)
  if [[ -z $ref ]]; then
    printf '{"available":true,"ref":"","error":"cannot read the address this machine booted from"}'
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
        [ inputs | split("\t") | { section: .[0], kind: .[1], text: (.[2:] | join("\t")) } ]
        | group_by(.section)
        | map({ title: (.[0].section), items: [ .[] | { kind, text } ] }) as $sections
        | { available: true,
            ref: $ref,
            tool: $tool,
            exit: $rc,
            sections: $sections,
            refusals: ([ $sections[].items[] | select(.kind == "error") ] | length),
            warnings: ([ $sections[].items[] | select(.kind == "warning") ] | length) }')" \
    '{"available":true}'
}

image_cmd() {
  local action=${1:-}
  case $action in
    state) image_state ;;
    plan) shift; image_plan "${1:-}" ;;
    *) die "unknown image action '$action'" ;;
  esac
}
