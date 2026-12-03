#!/usr/bin/env bash
# Tests hooks/progress.sh — a subagent is told where to keep its progress, and
# reminded when it has not written for a while.
#
# Both halves fail silently. A start that says nothing looks like a subagent
# with no instruction to give; a reminder that never comes looks like a
# subagent that wrote on time. And the hook runs after every tool call of every
# session, so the other property is what it does not do: start anything for a
# call that is not a subagent's, or stop one it cannot read.
#
# Every case stands in a fixture repository with its own temp directory, so the
# live session's markers are neither read nor written.
set -uo pipefail

here="$(cd "$(dirname "$0")" && pwd -P)"
hook="$here/progress.sh"

pass=0 fail=0
ok()  { pass=$((pass + 1)); printf '\033[32m✓\033[0m %s\n' "$1"; }
bad() { fail=$((fail + 1)); printf '\033[31m✗\033[0m %s — %s\n' "$1" "$2"; }
eq()  { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1" "expected [$2], got [$3]"; fi; }

while IFS='=' read -r _var _; do unset "$_var"; done < <(env | grep '^GIT_')
tmp="$(mktemp -d "${TMPDIR:-/tmp}/progress-test.XXXXXX")" || exit 1
trap 'rm -rf "$tmp"' EXIT
tmp="$(cd "$tmp" && pwd -P)"
state="$tmp/state"; mkdir -p "$state"
main="$tmp/main"; mkdir -p "$main"
git -C "$main" init -q -b main
git -C "$main" config user.email t@example.invalid; git -C "$main" config user.name t
git -C "$main" commit -q --allow-empty -m init
git -C "$main" worktree add -q -b b1 "$main/wt/task-one" 2>/dev/null
wt="$main/wt/task-one"

run() { TMPDIR="$state" bash "$hook" <<<"$1" 2>/dev/null; }
start() { # $1 = agent type, $2 = agent id, $3 = cwd
  run "$(jq -cn --arg t "$1" --arg i "$2" --arg c "${3:-$wt}" \
    '{session_id:"s1",hook_event_name:"SubagentStart",agent_type:$t,agent_id:$i,cwd:$c}')"
}
call() { # $1 = agent id, $2 = tool, $3 = tool_input as JSON, $4 = cwd — a subagent's finished call
  run "$(jq -cn --arg i "$1" --arg t "$2" --argjson in "${3:-{\}}" --arg c "${4:-$wt}" \
    '{session_id:"s1",hook_event_name:"PostToolUse",agent_type:"general-purpose",agent_id:$i,cwd:$c,tool_name:$t,tool_input:$in}')"
}
calls() { # $1 = agent id, $2 = how many, $3 = cwd
  local i out=""; for ((i = 0; i < $2; i++)); do out="$out$(call "$1" Read '{"file_path":"/x/a.txt"}' "${3:-$wt}")"; done; printf '%s' "$out"; }
ctx() { jq -r '.hookSpecificOutput.additionalContext // empty' 2>/dev/null <<<"$1"; }
file="$wt/.orrery/work/task-one/progress/general-purpose-a1.md"

# --- the start: the instruction and the exact path ----------------------------
out="$(start general-purpose a1)"
eq "1 a subagent's start is answered under its own event" "SubagentStart" \
  "$(jq -r '.hookSpecificOutput.hookEventName' 2>/dev/null <<<"$out")"
case "$(ctx "$out")" in *"$file"*) ok "2 and names the file: the work's progress folder, the agent's type and id" ;;
  *) bad "2 and names the file" "$(ctx "$out")" ;; esac
case "$(ctx "$out")" in *"files touched"*"decisions"*"next"*) ok "3 says what goes into it" ;;
  *) bad "3 says what goes into it" "$(ctx "$out")" ;; esac
case "$(ctx "$out")" in *"Never a secret"*) ok "4 and what never does" ;; *) bad "4 and what never does" "no redaction line" ;; esac
case "$(ctx "$out")" in *"20 tool calls"*) ok "5 the reminder is announced at the default, 20" ;;
  *) bad "5 the reminder is announced at the default" "$(ctx "$out")" ;; esac
eq "6 a namespaced type is a plain file name" "1" \
  "$(ctx "$(start 'plug:worker' n1)" | grep -c '/progress/plug-worker-n1\.md')"
eq "7 on the main checkout the work is the branch" "1" \
  "$(ctx "$(start general-purpose m1 "$main")" | grep -c "$main/.orrery/work/main/progress/")"

case "$(ctx "$out")" in *"worktree made for you alone"*"never commit it"*"name its path in your report"*)
    ok "5b an agent isolated in its own worktree is told the file is scratch, and to report it" ;;
  *) bad "5b an isolated agent is told the file is scratch" "$(ctx "$out")" ;; esac
case "$(ctx "$out")" in *"follows your branch"*) bad "5c a tree not made for an agent is not told the file moves" "it was" ;;
  *) ok "5c a tree not made for an agent is not told the file moves" ;; esac
case "$(ctx "$out")" in *"If your brief or role makes you read-only, keep no file and ignore this."*)
    ok "5d the start tells an agent that is read-only to keep no file" ;;
  *) bad "5d the start tells a read-only agent to keep no file" "$(ctx "$out")" ;; esac
case "$(ctx "$(start my-critic k1)")" in *"read-only, keep no file"*)
    ok "5e so does a named one the list cannot know, such as my-critic" ;;
  *) bad "5e a named read-only agent is told to keep no file" "no clause" ;; esac

# --- an isolated agent's tree: the file follows the task branch it creates ----
ag="$main/wt/agent-p1"
git -C "$main" worktree add -q -b worktree-agent-p1 "$ag" 2>/dev/null
out="$(start general-purpose p1 "$ag")"
case "$(ctx "$out")" in
  *"$ag/.orrery/work/agent-p1/progress/general-purpose-p1.md"*"once you create a branch of your own, it is $ag/.orrery/work/<that branch, with / as ->/progress/general-purpose-p1.md"*"the file you already keep"*)
    ok "7b in an agent's tree on its harness branch: the agent-* path now, the task's once it branches" ;;
  *) bad "7b an agent's tree is told the file follows its branch" "$(ctx "$out")" ;; esac
git -C "$ag" switch -q -c t/two 2>/dev/null
eq "7c nineteen calls after the switch are quiet" "" "$(calls p1 19 "$ag")"
out="$(calls p1 1 "$ag")"
case "$(ctx "$out")" in *"$ag/.orrery/work/t-two/progress/general-purpose-p1.md"*"the one you already keep"*)
    ok "7d the reminder after git switch -c names the task's progress folder" ;;
  *) bad "7d the reminder after git switch -c names the task's folder" "[$(ctx "$out")]" ;; esac
eq "7e and the marker keeps that path" "$ag/.orrery/work/t-two/progress/general-purpose-p1.md" \
  "$(sed -n 3p "$state/orrery-progress-p1")"
out="$(start general-purpose p2 "$ag")"
case "$(ctx "$out")" in *"$ag/.orrery/work/t-two/progress/general-purpose-p2.md"*) ok "7f an agent started after the switch is given the task's path" ;;
  *) bad "7f an agent started after the switch is given the task's path" "$(ctx "$out")" ;; esac
case "$(ctx "$out")" in *"follows your branch"*) bad "7g and is not told it moves again" "it was" ;; *) ok "7g and is not told it moves again" ;; esac
start general-purpose q3 >/dev/null
calls q3 20 "$ag" >/dev/null
eq "7h a reminder for a call made in another tree keeps the path the agent was given" \
  "$wt/.orrery/work/task-one/progress/general-purpose-q3.md" "$(sed -n 3p "$state/orrery-progress-q3")"

# --- the agents skipped by name are told nothing ------------------------------
# By name, because a hook cannot see an agent's tools: this list is the hook's.
for t in critic architect auditor orrery:critic orrery:architect orrery:auditor Explore Plan claude-code-guide statusline-setup; do
  out="$(start "$t" "r-$t")"
  if [ -z "$out" ] && [ ! -e "$state/orrery-progress-r-${t//:/-}" ]; then ok "8 $t is told nothing and is never reminded"
  else bad "8 $t is told nothing" "said [$out], or left a marker"; fi
done

# --- the reminder: once, past the threshold, until the next write -------------
eq "9 nineteen calls without a write say nothing" "" "$(calls a1 19)"
out="$(call a1 Bash '{"command":"ls"}')"
case "$(ctx "$out")" in *"20 tool calls"*"$file"*) ok "10 the twentieth says to write now, and where" ;;
  *) bad "10 the twentieth says to write now" "[$out]" ;; esac
eq "11 under the event it answers" "PostToolUse" "$(jq -r '.hookSpecificOutput.hookEventName' 2>/dev/null <<<"$out")"
case "$(ctx "$out")" in *"If your brief or role makes you read-only, keep no file and ignore this."*)
    ok "11b and tells an agent that is read-only to ignore it" ;;
  *) bad "11b the reminder tells a read-only agent to ignore it" "$(ctx "$out")" ;; esac
eq "12 and it is said once, not on every call after" "" "$(calls a1 30)"

call a1 Write "$(jq -cn --arg f "$file" '{file_path:$f,content:"done: x"}')" >/dev/null
eq "13 a write of the file restarts the count" "0" "$(head -1 "$state/orrery-progress-a1")"
eq "14 so the next nineteen are quiet again" "" "$(calls a1 19)"
case "$(ctx "$(calls a1 1)")" in *"Write it now"*) ok "15 and the twentieth after a write reminds again" ;;
  *) bad "15 the twentieth after a write reminds again" "silent" ;; esac

call a1 Bash '{"command":"printf x >> .orrery/work/task-one/progress/builder.md"}' >/dev/null
eq "16 a shell append to a file the brief named restarts it too" "0" "$(head -1 "$state/orrery-progress-a1")"
call a1 Read "$(jq -cn --arg f "$file" '{file_path:$f}')" >/dev/null
eq "16b reading the file is not writing it: the count goes on" "1" "$(head -1 "$state/orrery-progress-a1")"
call a1 Edit '{"file_path":"/x/progress/notes.md"}' >/dev/null
call a1 Edit "$(jq -cn --arg f "$wt/.orrery/work/task-one/item.md" '{file_path:$f}')" >/dev/null
eq "17 a folder merely called progress does not, nor another file of the work" "3" "$(head -1 "$state/orrery-progress-a1")"

# --- one count per subagent ---------------------------------------------------
start general-purpose b2 >/dev/null; calls b2 4 >/dev/null
eq "18 two subagents count apart" "3|4" "$(head -1 "$state/orrery-progress-a1")|$(head -1 "$state/orrery-progress-b2")"

# --- progressEvery ------------------------------------------------------------
cfg() { mkdir -p "$wt/.orrery"; printf '%s\n' "$1" > "$wt/.orrery/config.json"; }
cfg '{"progressEvery": 3}'
case "$(ctx "$(start general-purpose c3)")" in *"3 tool calls"*) ok "19 progressEvery moves the threshold" ;;
  *) bad "19 progressEvery moves the threshold" "not announced" ;; esac
eq "20 two calls are quiet under it" "" "$(calls c3 2)"
case "$(ctx "$(calls c3 1)")" in *"3 tool calls"*) ok "21 and the third reminds" ;; *) bad "21 and the third reminds" "silent" ;; esac
cfg '{"progressEvery": 0}'
out="$(start general-purpose d4)"
case "$(ctx "$out")" in *"$wt/.orrery/work/task-one/progress/general-purpose-d4.md"*) ok "22 with 0 the file is still asked for" ;;
  *) bad "22 with 0 the file is still asked for" "[$out]" ;; esac
case "$(ctx "$out")" in *"reminds"*) bad "23 but no reminder is promised" "it was" ;; *) ok "23 but no reminder is promised" ;; esac
eq "24 and none comes" "" "$(calls d4 40)"
cfg '{"progressEvery": "often"}'
case "$(ctx "$(start general-purpose e5)")" in *"20 tool calls"*) ok "25 a value that is not a whole number is the default, not off" ;;
  *) bad "25 an unreadable value is the default" "not 20" ;; esac
rm -f "$wt/.orrery/config.json"

# --- cheap first, and open ----------------------------------------------------
# The header's claim is one `cat` and nothing else, so `cat` is counted and every
# other program the hook could reach leaves a mark.
fake="$tmp/bin"; mkdir -p "$fake"; realcat="$(command -v cat)"; shell="$(command -v bash)"
for c in jq git find mv rm tr sed dirname; do printf '#!/bin/sh\n: > "%s/%s-ran"\nexit 1\n' "$tmp" "$c" > "$fake/$c"; chmod +x "$fake/$c"; done
printf '#!/bin/sh\necho x >> "%s/cat-count"\nexec "%s" "$@"\n' "$tmp" "$realcat" > "$fake/cat"; chmod +x "$fake/cat"
out="$(printf '{"session_id":"s1","hook_event_name":"PostToolUse","cwd":"%s","tool_name":"Bash","tool_input":{"command":"ls"}}' "$wt" \
  | PATH="$fake" TMPDIR="$state" "$shell" "$hook")"
ran="$(ls "$tmp" | grep -- '-ran$' | tr '\n' ' ')"
eq "26 the session's own call starts one cat and nothing else, and says nothing" "||1" \
  "$out|$ran|$(wc -l < "$tmp/cat-count" 2>/dev/null | tr -d ' ')"

# A subagent's call below the threshold starts no git; only the reminding one
# re-reads the work. git is wrapped so each run leaves a mark and still works.
gitbin="$tmp/gitbin"; mkdir -p "$gitbin"; realgit="$(command -v git)"
printf '#!/bin/sh\necho x >> "%s/git-count"\nexec "%s" "$@"\n' "$tmp" "$realgit" > "$gitbin/git"; chmod +x "$gitbin/git"
gcall() { TMPDIR="$state" PATH="$gitbin:$PATH" bash "$hook" 2>/dev/null <<<"$(jq -cn --arg c "$wt" \
  '{session_id:"s1",hook_event_name:"PostToolUse",agent_type:"general-purpose",agent_id:"h8",cwd:$c,tool_name:"Read",tool_input:{file_path:"/x"}}')"; }
start general-purpose h8 >/dev/null; rm -f "$tmp/git-count"
for ((i = 0; i < 19; i++)); do gcall >/dev/null; done
eq "26e nineteen calls of a subagent below the threshold start no git" "0" \
  "$(cat "$tmp/git-count" 2>/dev/null | wc -l | tr -d ' ')"
case "$(ctx "$(gcall)")" in *"Write it now"*) ;; *) bad "26f the twentieth reminds" "silent" ;; esac
eq "26f the reminding call does re-read the work, so the probe can see git" "yes" \
  "$([ "$(cat "$tmp/git-count" 2>/dev/null | wc -l | tr -d ' ')" -gt 0 ] && echo yes)"

# A temp directory that cannot be written: silent, and no reminder is promised.
out="$(TMPDIR="$tmp/no/such/dir" bash "$hook" 2>"$tmp/err" <<<"$(jq -cn --arg c "$wt" \
  '{session_id:"s1",hook_event_name:"SubagentStart",agent_type:"general-purpose",agent_id:"u9",cwd:$c}')")"; rc=$?
eq "26b a marker that cannot be saved prints nothing to stderr and exits 0" "0|" "$rc|$(cat "$tmp/err")"
case "$(ctx "$out")" in *"/progress/general-purpose-u9.md"*) ok "26c the file is still asked for" ;; *) bad "26c the file is still asked for" "[$out]" ;; esac
case "$(ctx "$out")" in *"reminds"*) bad "26d and no reminder is promised that nothing would keep" "it was" ;;
  *) ok "26d and no reminder is promised that nothing would keep" ;; esac
before="$(ls "$state" | wc -l | tr -d ' ')"
out="$(call zz Read '{"file_path":"/x"}')"
eq "27 a subagent that was never started here is not counted" "|$before" "$out|$(ls "$state" | wc -l | tr -d ' ')"
out="$(call '../../evil' Read '{}')"; start general-purpose '../../evil' >/dev/null
eq "28 an id cannot name a marker outside the temp directory" "0|yes" \
  "$(find "$tmp" -name 'evil*' | wc -l | tr -d ' ')|$([ -f "$state/orrery-progress-------evil" ] && echo yes)"
printf 'not json "agent_id" at all' | TMPDIR="$state" bash "$hook"; eq "29 an unreadable payload exits 0" "0" "$?"
out="$(start general-purpose f6 "$tmp")"
eq "30 outside a repository there is no work, so nothing is said" "" "$out"
printf 'x\n20\n/p\n0\n' > "$state/orrery-progress-g7"
out="$(call g7 Read '{}')"; eq "31 a damaged marker is left alone, silently" "|0" "$out|$?"

# --- the marker holds no content ----------------------------------------------
call a1 Bash '{"command":"echo SECRET-TOKEN-123 >> .orrery/work/task-one/progress/x.md"}' >/dev/null
if grep -rq 'SECRET-TOKEN-123' "$state"; then bad "32 nothing a call carried is kept" "the command reached the marker"
else ok "32 nothing a call carried is kept"; fi

printf '\n%s checks, %s failing\n' "$((pass + fail))" "$fail"
[ "$fail" -eq 0 ]
