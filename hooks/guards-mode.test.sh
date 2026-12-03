#!/usr/bin/env bash
# Tests the one switch over the three guards (`orrery_guards_strict`, in
# hooks/orrery-config.sh): they refuse only where the project asked.
#
#   hooks/guards-mode.test.sh
#
# Each guard's own suite runs with the switch on and proves what it refuses.
# This one proves the other half, which those suites cannot see: that with no
# setting, the very calls they refuse pass through with nothing printed — and
# that one line in the project's settings brings every refusal back.
set -uo pipefail

here="$(cd "$(dirname "$0")" && pwd -P)"
while IFS='=' read -r _var _; do unset "$_var"; done < <(env | grep '^GIT_')
unset ORRERY_GUARDS ORRERY_WAIVE CLAUDE_PROJECT_DIR
tmp="$(mktemp -d "${TMPDIR:-/tmp}/guards-mode-test.XXXXXX")" || exit 1
trap 'rm -rf "$tmp"' EXIT
tmp="$(cd "$tmp" && pwd -P)"

pass=0 fail=0
ok()  { pass=$((pass + 1)); printf '\033[32m✓\033[0m %s\n' "$1"; }
bad() { fail=$((fail + 1)); printf '\033[31m✗\033[0m %s — %s\n' "$1" "$2"; }

# A repository with the given settings file content, or none.
repo() { mkdir -p "$tmp/$1/.orrery" && git -C "$tmp/$1" init -q -b main
  git -C "$tmp/$1" config user.email t@example.invalid; git -C "$tmp/$1" config user.name t
  if [ -n "${2:-}" ]; then printf '%s\n' "$2" > "$tmp/$1/.orrery/config.json"; fi; printf '%s' "$tmp/$1"; }

# One call each guard refuses when strict. The delete names an absolute path: the
# Bash guard resolves any other spelling, `~/dev` too, against the directory it
# was started in, and started under the session scratchpad it let that one pass.
payload() { # guard dir
  case "$1" in
    bash)    jq -n --arg d "$2" '{tool_name: "Bash", tool_input: {command: "rm -rf /opt/dev"}, cwd: $d}' ;;
    agent)   jq -n --arg d "$2" '{tool_name: "Agent", tool_input: {name: "worker", prompt: "do it", subagent_type: "general-purpose"}, cwd: $d}' ;;
    process) jq -n --arg d "$2" '{tool_name: "Bash", tool_input: {command: "git worktree add ../x"}, cwd: $d}' ;;
  esac
}
answer() { payload "$1" "$2" | "$here/$1-guard.sh" 2>&1; }
refuses() { grep -q '"permissionDecision": *"deny"' <<<"$1"; }

plain="$(repo plain)"; strict="$(repo strict '{"guards": "strict"}')"; off="$(repo off '{"guards": "off"}')"
odd="$(repo odd '{"guards": "yes"}')"; broken="$(repo broken '{"guards": ')"
for g in bash agent process; do
  out="$(answer "$g" "$plain")"
  if [ -z "$out" ]; then ok "$g guard: no setting, the call passes and nothing is printed"; else bad "$g guard: no setting" "$out"; fi
  out="$(answer "$g" "$strict")"
  if refuses "$out"; then ok "$g guard: \"guards\": \"strict\" refuses it"; else bad "$g guard: strict" "passed: $out"; fi
  out="$(answer "$g" "$off")"
  if [ -z "$out" ]; then ok "$g guard: \"guards\": \"off\" passes it"; else bad "$g guard: off" "$out"; fi
  out="$(answer "$g" "$odd")"
  if [ -z "$out" ]; then ok "$g guard: a value that is not strict is not strict"; else bad "$g guard: odd value" "$out"; fi
  out="$(answer "$g" "$broken")"
  if [ -z "$out" ]; then ok "$g guard: a settings file that cannot be read is not strict"; else bad "$g guard: broken file" "$out"; fi
  out="$(payload "$g" "$plain" | ORRERY_GUARDS=strict "$here/$g-guard.sh" 2>&1)"
  if refuses "$out"; then ok "$g guard: ORRERY_GUARDS=strict refuses with no setting"; else bad "$g guard: env strict" "passed: $out"; fi
  out="$(payload "$g" "$strict" | ORRERY_GUARDS=off "$here/$g-guard.sh" 2>&1)"
  if [ -z "$out" ]; then ok "$g guard: ORRERY_GUARDS=off passes in a strict project"; else bad "$g guard: env off" "$out"; fi
done

# The session's project counts as well as the directory a call is made in: a
# strict project's session that steps into a repository with no settings — a
# nested one, another clone, an added directory — is still that project's session.
nested="$(repo strict/vendor/inner)"; mkdir -p "$tmp/added"
for g in bash agent process; do
  for where in "$plain" "$nested" "$tmp/added"; do
    out="$(payload "$g" "$where" | CLAUDE_PROJECT_DIR="$strict" "$here/$g-guard.sh" 2>&1)"
    if refuses "$out"; then ok "$g guard: a strict project's call made in ${where#"$tmp"/} is refused"
    else bad "$g guard: strict project, call in ${where#"$tmp"/}" "passed: $out"; fi
  done
  out="$(payload "$g" "$strict" | CLAUDE_PROJECT_DIR="$plain" "$here/$g-guard.sh" 2>&1)"
  if refuses "$out"; then ok "$g guard: a call made in a strict tree is refused whatever the session's project says"; else bad "$g guard: strict cwd, quiet project" "passed: $out"; fi
  out="$(payload "$g" "$off" | CLAUDE_PROJECT_DIR="$plain" "$here/$g-guard.sh" 2>&1)"
  if [ -z "$out" ]; then ok "$g guard: a quiet project's call made in another quiet repository passes"; else bad "$g guard: quiet project, foreign cwd" "$out"; fi
  out="$(payload "$g" "$plain" | ORRERY_GUARDS=off CLAUDE_PROJECT_DIR="$strict" "$here/$g-guard.sh" 2>&1)"
  if [ -z "$out" ]; then ok "$g guard: ORRERY_GUARDS=off overrides the session's project too"; else bad "$g guard: env off over the project" "$out"; fi
done
out="$(jq -n --arg d "$plain" '{session_id: "f1", cwd: $d}' | CLAUDE_PROJECT_DIR="$strict" "$here/handoff-prompt.sh" 2>&1)"
if grep -q '"decision": *"block"' <<<"$out"; then ok "compaction: a strict project's session standing elsewhere is still stopped"; else bad "compaction, strict project, foreign cwd" "$out"; fi

# A settings file that names strict and does not parse — a stray comma, a merge marker — is still strict.
bs="$(repo broken-strict '{"guards": "strict",
,,
"tracker": "x"}')"
out="$(answer bash "$bs")"
if refuses "$out"; then ok "bash guard: a strict settings file that does not parse still refuses"; else bad "broken strict file" "passed: $out"; fi
two="$(repo two-docs '{"guards": "strict"} {}')"
out="$(answer bash "$two")"
if refuses "$out"; then ok "bash guard: a strict settings file holding two documents still refuses"; else bad "two documents" "passed: $out"; fi
lo="$(repo broken-local '{"tracker": "none",,')"; mkdir -p "$lo/.orrery/local"; printf '*\n' > "$lo/.orrery/local/.gitignore"
printf '{"guards": "strict"}\n' > "$lo/.orrery/local/config.json"
out="$(answer bash "$lo")"
if refuses "$out"; then ok "bash guard: strict in this machine's file holds though the committed file does not parse"; else bad "local strict, broken committed" "passed: $out"; fi
# Strict declared only in this machine's file fails closed the same way when that file does not parse.
local_cfg() { mkdir -p "$1/.orrery/local"; printf '*\n' > "$1/.orrery/local/.gitignore"; printf '%s\n' "$2" > "$1/.orrery/local/config.json"; }
lb="$(repo local-broken-strict)"; local_cfg "$lb" '{"guards": "strict",,'
out="$(answer bash "$lb")"
if refuses "$out"; then ok "bash guard: strict in this machine's file still refuses when that file does not parse"; else bad "broken local strict" "passed: $out"; fi
lw="$(repo local-loses '{"guards": "off"}')"; local_cfg "$lw" '{"guards": "strict",,'
out="$(answer bash "$lw")"
if [ -z "$out" ]; then ok "bash guard: a committed value still wins over a local file that does not parse"; else bad "committed off, broken local strict" "$out"; fi
nest="$(repo nested '{"notes": {"guards": "strict"}}')"
out="$(answer bash "$nest")"
if [ -z "$out" ]; then ok "bash guard: the words nested in a valid file are not the setting"; else bad "nested words" "$out"; fi
out="$(printf 'not json' | ORRERY_GUARDS=strict "$here/handoff-prompt.sh" 2>&1)"; rc=$?
if [ -z "$out" ] && [ "$rc" -eq 0 ]; then ok "compaction: strict does not block on a payload it cannot read"; else bad "compaction strict garbage" "rc=$rc $out"; fi

# Outside a repository the settings file is still found, by path: strict stays strict.
mkdir -p "$tmp/bare/.orrery"; printf '{"guards": "strict"}\n' > "$tmp/bare/.orrery/config.json"; mkdir -p "$tmp/bare-plain"
out="$(answer bash "$tmp/bare")"
if refuses "$out"; then ok "bash guard: strict declared outside a repository still refuses"; else bad "strict outside a repository" "passed: $out"; fi
out="$(answer bash "$tmp/bare-plain")"
if [ -z "$out" ]; then ok "bash guard: no setting outside a repository passes"; else bad "plain outside a repository" "$out"; fi

# With no jq the committed file is read by grep: a strict project fails closed, a plain one stays quiet.
nojq="$tmp/nojq-bin"; mkdir -p "$nojq"
for t in bash sh cat grep sed git dirname basename pwd printf env tr head cut awk uname; do
  p="$(command -v "$t" 2>/dev/null)" && [ -x "$p" ] && ln -sf "$p" "$nojq/$t"; done
# Without jq the payload's directory cannot be read; the harness's own variable names the project.
out="$(payload bash "$strict" | CLAUDE_PROJECT_DIR="$strict" PATH="$nojq" "$here/bash-guard.sh" 2>&1)"
if grep -q 'requires jq' <<<"$out"; then ok "bash guard: strict by file and no jq refuses, as before"; else bad "strict, no jq" "passed: $out"; fi
# A hook that cannot read its payload and is told no project asks the directory
# it was started in. So the quiet cases name their project and are started in a
# strict repository: run from this one once it declared strict, they went red.
host="$(repo host '{"guards": "strict"}')"
out="$(payload bash "$plain" | (cd "$host" && CLAUDE_PROJECT_DIR="$plain" PATH="$nojq" "$here/bash-guard.sh" 2>&1))"
if [ -z "$out" ]; then ok "bash guard: no setting and no jq passes in silence, started in a strict repository"; else bad "plain, no jq" "$out"; fi
out="$(payload bash "$plain" | (cd "$host" && PATH="$nojq" "$here/bash-guard.sh" 2>&1))"
if grep -q 'requires jq' <<<"$out"; then ok "bash guard: no jq and no project named, the directory it was started in answers"; else bad "no jq, no project, strict directory" "passed: $out"; fi
ls="$(repo local-strict)"; local_cfg "$ls" '{"guards": "strict"}'
out="$(payload bash "$ls" | CLAUDE_PROJECT_DIR="$ls" PATH="$nojq" "$here/bash-guard.sh" 2>&1)"
if grep -q 'requires jq' <<<"$out"; then ok "bash guard: strict in this machine's file and no jq refuses"; else bad "local strict, no jq" "passed: $out"; fi

# The hooks that only speak. Quiet: nothing. Strict, by the file: what they said before.
out="$(jq -n --arg d "$plain" '{session_id: "q1", cwd: $d}' | "$here/handoff-prompt.sh" 2>&1)"; rc=$?
if [ -z "$out" ] && [ "$rc" -eq 0 ]; then ok "compaction: no setting, it proceeds and nothing is printed"; else bad "compaction quiet" "rc=$rc $out"; fi
out="$(jq -n --arg d "$strict" '{session_id: "s1", cwd: $d}' | "$here/handoff-prompt.sh" 2>&1)"
if grep -q '"decision": *"block"' <<<"$out"; then ok "compaction: strict stops the first one"; else bad "compaction strict" "$out"; fi
out="$(printf 'not json' | "$here/handoff-prompt.sh" 2>&1)"; rc=$?
if [ -z "$out" ] && [ "$rc" -eq 0 ]; then ok "compaction: an unreadable payload is silence and exit 0"; else bad "compaction garbage" "rc=$rc $out"; fi
out="$(jq -n --arg d "$plain" '{session_id: "q2", cwd: $d}' | (cd "$host" && CLAUDE_PROJECT_DIR="$plain" PATH="$nojq" "$here/handoff-prompt.sh" 2>&1))"
if [ -z "$out" ]; then ok "compaction: no setting and no jq says nothing, started in a strict repository"; else bad "compaction quiet, no jq" "$out"; fi
out="$(jq -n --arg d "$plain" '{session_id: "q3", cwd: $d}' | (cd "$host" && PATH="$nojq" "$here/handoff-prompt.sh" 2>&1))"
if grep -q 'needs jq' <<<"$out"; then ok "compaction: no jq and no project named, the directory it was started in answers"; else bad "compaction, no jq, no project, strict directory" "$out"; fi

out="$("$here/permissions-check.sh" "$plain" 2>&1)"; rc=$?
if [ -z "$out" ] && [ "$rc" -eq 0 ]; then ok "deny list: no setting, session start says nothing"; else bad "deny list quiet" "rc=$rc $out"; fi
out="$("$here/permissions-check.sh" "$strict" 2>&1)"
if grep -q 'systemMessage' <<<"$out"; then ok "deny list: strict reports the missing rules"; else bad "deny list strict" "$out"; fi

local_only() { mkdir -p "$1/.orrery/local"; printf '*\n' > "$1/.orrery/local/.gitignore"; printf '{"tracker": "none", "callLog": false}\n' > "$1/.orrery/local/config.json"; }
local_only "$plain"; local_only "$strict"
start() { jq -n --arg d "$1" '{hook_event_name: "SessionStart", session_id: "c1", cwd: $d}' | "$here/canon-loader.sh" 2>&1; }
out="$(start "$plain")"
if ! grep -q 'outside review' <<<"$out"; then ok "session start: no setting, a local-only setting is not announced"; else bad "loader quiet" "announced"; fi
out="$(start "$strict")"
if grep -q 'outside review' <<<"$out"; then ok "session start: strict announces it"; else bad "loader strict" "not announced"; fi
out="$(start "$odd")"
if grep -q 'neither' <<<"$out"; then ok "session start: a guards value that is neither word is said"; else bad "loader odd value" "silent"; fi

printf '\n%s cases, %s failing\n' "$((pass + fail))" "$fail"
[ "$fail" -eq 0 ]
