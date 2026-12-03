#!/usr/bin/env bash
# SessionStart and SubagentStart hook. Puts CANON.md, and the settings the
# project declared in `.orrery/config.json`, into every session's context and
# every subagent's.
#
# SubagentStart because SessionStart context does not reach a subagent: probed,
# a spawned agent saw `.claude/CLAUDE.md` and another plugin's SubagentStart
# text, and not this canon — so before this, no auditor, critic or architect
# worked under it. The event name is echoed from the payload, never
# hardcoded — an output labelled with the wrong event is the silent drop this
# file exists to prevent.
#
# CANON.md opens with "Loaded every session, in every project." Nothing loaded
# it: the plugin manifest declares skills and hooks, and a markdown file at the
# repository root is neither. Skills load on invocation and rules surface when
# something reads them, so the one file claiming to be unconditional was the one
# file with no path into a session at all.
#
# This is why the file has to stay short. Every line here is paid in every
# session of every project — which is the tax `sharpen` weighs before allowing
# anything to be added to it.
set -euo pipefail

root="${CLAUDE_PLUGIN_ROOT:-$(dirname "$0")/..}"
canon="$root/CANON.md"
input=""; [ -t 0 ] || input="$(cat)"
# Without jq the payload cannot be parsed, so the event is read by its name in
# the raw text — the one field this branch needs.
case "$input" in *'"SubagentStart"'*) event=SubagentStart ;; *) event=SessionStart ;; esac

# One canon, and only this plugin's. The written method is text for people to
# read, not something loaded into a session: what an agent must do in it is
# carried by the skills and enforced by the guards. A second canon here would
# be a copy of that text, which is the drift SHIPLIST exists to make impossible.

# A loader cannot deny, so it says so instead. Without jq this used to exit 127
# and the session simply started without the file that claims to bind every
# session — silently, which is the worst of the three outcomes. The message is a
# fixed string, so it needs no escaping and no jq to emit.
if ! command -v jq >/dev/null 2>&1; then
  printf '{"hookSpecificOutput":{"hookEventName":"%s","additionalContext":"WARNING: the canon could not be loaded — this project ships CANON.md as the non-negotiable core of how work is done, and the loader needs jq to inject it. Install jq, then restart the session. Until then you are working without it, and should say so rather than guess at its contents."}}\n' "$event"
  exit 0
fi

# A missing file is the same silent start by another cause, and it was let through
# here before. CANON.md ships with the plugin, so its absence is a broken
# install or a wrong root — named with the path, which jq quotes.
if [ ! -f "$canon" ]; then
  jq -n --arg e "$event" --arg p "$canon" '{hookSpecificOutput: {hookEventName: $e,
    additionalContext: ("WARNING: the canon could not be loaded — this project ships CANON.md as the non-negotiable core of how work is done, and the loader found no file at " + $p + ". The install is broken or its root is wrong; reinstall, then restart the session. Until then you are working without it, and should say so rather than guess at its contents.")}}'
  exit 0
fi

# The project's declarations follow the canon. Read from the tree the session
# stands in (the payload's cwd), so a worktree reads its own branch's config.
# shellcheck source=hooks/orrery-config.sh
. "$(dirname "$0")/orrery-config.sh"
cwd="$(jq -r '.cwd // empty' <<<"$input" 2>/dev/null || true)"
[ -n "$cwd" ] || cwd="${CLAUDE_PROJECT_DIR:-.}"
# A key only this machine's `.orrery/local/config.json` supplies is marked, so the
# model can say where a setting came from.
committed="$(orrery_config_obj "$(orrery_config_file "$cwd")")"
merged="$(orrery_config_json "$cwd" 2>/dev/null || printf '{}')"
# This block is paid at every session start and every subagent start, so it
# holds only what a session acts on. The retired `planDirectory` and `debtPool`
# are never printed. `debtLabels` is printed only while it is in effect — declared
# with no `areas`, when `tracker.sh` serves the areas from it (legacy mode) — and
# is marked so. `doctor` names all three to the host as retired. The local file is
# named only when a key came from it. The tracker is printed as it resolves:
# `gitlab` reached the model as live while every script read it as none.
decl="$(jq -r --argjson c "$committed" --arg t "$(orrery_tracker "$cwd")" '. as $m | [to_entries[] | .key as $k | select($k != "planDirectory" and $k != "debtPool" and ($k != "debtLabels" or ($m | has("areas") | not))) | {local: ($c | has($k) | not), line: "- \($k): \(if $k == "tracker" then $t elif (.value | type) == "string" then .value else (.value | tojson) end)\(if $k == "debtLabels" then " (legacy: serves as areas until areas is declared)" else "" end)\(if ($c | has($k)) then "" else " (local)" end)"}] | (map(.line) + (if any(.[]; .local) then ["(local): set only in this machine'"'"'s .orrery/local/config.json."] else [] end))[]' <<<"$merged" 2>/dev/null || true)"
[ -z "$decl" ] || decl="

Orrery settings (.orrery/config.json):
$decl"
# The keys that move or switch off a gate, when they come from the local file,
# go to the person and not only to the model: that file is outside review, and a
# line in the model's context is not something the owner sees. `records` is one:
# set to local there, the record gate asks for a file on disk, not in the commit.
# `guards` is not: the committed file's value wins, so a local one can only turn
# the refusals on for this machine, never off.
notice=""
# Said only where the project asked for the strict mode (orrery_guards_strict):
# elsewhere a setting kept on this machine is the owner's choice, not a finding.
strict=0; orrery_guards_strict "$cwd" && strict=1
if [ "$event" = SessionStart ] && [ "$strict" -eq 1 ]; then
  notice="$(jq -r --argjson c "$committed" '[to_entries[] | .key as $k | select(($k == "callLog" or $k == "tracker" or $k == "branchFlow" or $k == "records") and ($c | has($k) | not)) | "\(.key)=\(.value | tojson)"] | join(", ")' <<<"$merged" 2>/dev/null || true)"
  [ -z "$notice" ] || notice="Orrery: this machine's .orrery/local/config.json sets $notice — outside review; edit or delete that file to change it."
fi
# Said once per session, not once per spawn: a pool spawns dozens of agents.
problem=""
[ "$event" = SessionStart ] && problem="$(orrery_config_problem "$cwd")"
# No settings file is a project that took the defaults, not a problem to raise.
[ "$strict" -eq 1 ] || [ "$problem" != missing ] || problem=""
case "$problem" in
  missing)   decl="$decl

WARNING: this project is on GitHub and has no .orrery/config.json, so Orrery runs as if no tracker were configured. Tell the owner; only they write that file." ;;
  unknown-tracker) decl="$decl

WARNING: $(case "$(orrery_config_source tracker "$cwd")" in local) printf "this machine's .orrery/local/config.json declares" ;; *) printf '.orrery/config.json declares' ;; esac) tracker \"$(orrery_config tracker "" "$cwd")\", which Orrery does not know (github or none), so it runs as if no tracker were configured: tracker: none. Tell the owner; only they write that file." ;;
  tracker-without-host) decl="$decl

WARNING: the project declares tracker \"github\", but its origin is not on GitHub, so neither the pull-request gate nor the first-push gate fires and gh cannot infer a repository. Tell the owner: add a GitHub origin, or declare \"tracker\": \"none\"." ;;
  malformed*) decl="$decl

WARNING: $(case "$problem" in malformed) printf '.orrery/config.json is' ;; malformed-local) printf "this machine's .orrery/local/config.json is" ;; *) printf 'neither .orrery/config.json nor .orrery/local/config.json is' ;; esac) not a valid JSON object, so its settings fall back to their defaults. Tell the owner; only they write that file." ;;
esac
# The area axis is the project's own, and a long one stops being a classification.
guards_v="$(orrery_config guards "" "$cwd")"
if [ "$event" = SessionStart ] && [ -n "$guards_v" ] && [ "$guards_v" != strict ] && [ "$guards_v" != off ]; then decl="$decl

WARNING: \"guards\" is set to $guards_v, which is neither \"strict\" nor \"off\", so it is read as undeclared: the guards are $(if [ "$strict" -eq 1 ]; then printf 'strict all the same, because ORRERY_GUARDS or the project this session was started in asks for it'; else printf 'off'; fi). Tell the owner which was meant."; fi
records_v="$(orrery_config records "" "$cwd")"
if [ "$event" = SessionStart ] && [ -n "$records_v" ] && [ "$records_v" != committed ] && [ "$records_v" != local ]; then decl="$decl

WARNING: \"records\" is set to $records_v, which is neither \"committed\" nor \"local\", so it is read as undeclared: records are $(if orrery_records_committed "$cwd"; then printf 'committed, because the repository already tracks some'; else printf 'kept on this machine, outside git'; fi). Tell the owner which was meant."; fi
areas_n="$(jq -r '.areas | arrays | length' <<<"$merged" 2>/dev/null || true)"
if [ "$event" = SessionStart ] && [ "$strict" -eq 1 ] && [ "${areas_n:-0}" -gt 8 ]; then decl="$decl

WARNING: \"areas\" declares $areas_n values; the method allows at most eight, since a longer axis stops sorting anything. Tell the owner; only they write that file."; fi

jq -n --arg e "$event" --arg c "$(cat "$canon")" --arg d "$decl" --arg n "$notice" '{
  hookSpecificOutput: {
    hookEventName: $e,
    additionalContext: ("The following is the non-negotiable core of how work is done in this project. It binds in every session and overrides convenience.\n\n" + $c + $d)
  }
} + (if $n == "" then {} else {systemMessage: $n} end)'
