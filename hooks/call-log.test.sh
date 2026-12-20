#!/usr/bin/env bash
# Tests hooks/call-log.sh against its contract.
#
# Named `<script>.test.sh` per the convention decided in the testing umbrella
# issue: a test is named after what it tests and sits beside it, so the pairing
# is visible in a directory listing and a test can never be mistaken for a tool.
# The two older suites predated that decision and were renamed to match, so the
# repository now runs one convention rather than two.
#
# What is worth testing here is not that a line gets written. It is the two
# properties that make this recorder allowed to exist at all: it records no
# content, and it never blocks a tool call. Both are silent when broken.
#
# Each case gets its own repository, because the log's place is named by git:
# `.orrery/local/calls.tsv` in the main checkout. git exports its own
# environment into hooks and this file runs as a gate, so that is cleared first.
set -uo pipefail

here="$(cd "$(dirname "$0")" && pwd -P)"
hook="$here/call-log.sh"

# The kit: assertions, a temp root, and git fixtures that inherit nothing.
. "$here/../tests/lib/kit.sh"
tmp="$KIT_TMP"

# A new repository; prints the path its log will have.
fresh() { # $1 = name
  kit_repo "$tmp/$1"
  printf '%s/.orrery/local/calls.tsv' "$tmp/$1"
}
# One call through the hook, launched in the log's repository. Prints what the
# hook printed; the log is the output.
run_out() { # $1 = log path from fresh, $2 = payload JSON
  local r="${1%/.orrery/local/calls.tsv}"
  ( cd "$r" && env -u ORRERY_CALL_LOG CLAUDE_PROJECT_DIR="$r" bash "$hook" <<<"$2" 2>/dev/null )
}
run() { run_out "$@" >/dev/null; }

bash_payload='{"session_id":"abc-123","tool_name":"Bash","tool_input":{"command":"rm -rf /Users/someone/secret"}}'
agent_payload='{"session_id":"abc-123","tool_name":"Agent","tool_input":{"subagent_type":"critic","name":"my-reviewer","prompt":"a private brief mentioning /Users/someone"}}'

# --- declared off is off ---------------------------------------------------
log="$(fresh off)"
mkdir -p "$tmp/off/.orrery"; printf '{"callLog":false}' > "$tmp/off/.orrery/config.json"
run "$log" "$bash_payload"
if [ ! -e "$log" ]; then
  ok "\"callLog\": false means no file is created"
else
  bad "\"callLog\": false means no file is created" "something was written anyway"
fi

# --- a call is recorded, with the fields the analysis needs ----------------
log="$(fresh a)"
run "$log" "$bash_payload"
line="$(head -1 "$log" 2>/dev/null || true)"
if [ -z "$line" ]; then
  bad "a Bash call is recorded" "nothing was written to $log"
elif [ "$(awk -F'\t' '{print NF}' <<<"$line")" -ne 7 ]; then
  bad "a Bash call is recorded" "expected 7 tab-separated fields, got: $line"
elif [ "$(cut -f3 <<<"$line")" != "Bash" ]; then
  bad "a Bash call is recorded" "tool field is not Bash: $line"
elif [ "$(cut -f6 <<<"$line")" != "call" ]; then
  bad "a Bash call is recorded" "event field is not 'call': $line"
else
  ok "a Bash call is recorded, seven fields"
fi

# --- the content is NOT recorded -------------------------------------------
# The property the whole design rests on. Both payloads above carry a command, a
# prompt, a home path and a chosen agent name; none may reach the file.
log="$(fresh b)"
run "$log" "$bash_payload"
run "$log" "$agent_payload"
leak=""
for needle in 'rm -rf' 'secret' '/Users/someone' 'private brief' 'my-reviewer'; do
  grep -qF "$needle" "$log" 2>/dev/null && leak="$leak $needle"
done
if [ -z "$leak" ]; then ok "no command, prompt, path or agent name reaches the log"
else bad "no command, prompt, path or agent name reaches the log" "leaked:$leak"; fi

# --- one call is one line, whatever the caller supplies ---------------------
# `subagent_type` is free text the model chooses, and the record's separators are
# a tab and a newline. A newline in that field used to end the record early and
# begin another: one Agent spawn wrote two lines, the second a complete forgery
# with a chosen timestamp, a chosen fingerprint and a chosen tool. A log that the
# subject of the log can write into is not evidence about the subject.
#
# The forged first field is a marker rather than a date. A real timestamp here
# reads as a dated incident narrative to `tools/sanitize-scan.sh`, which refused
# the release that shipped this file — and the assertion never needed a date: it
# checks that the caller could not choose the field, whatever was put in it.
forge_log="$(fresh forge)"
forged_payload="$(jq -nc --arg a "$(printf 'critic\nFORGED-STAMP\tdeadbeef\tBash\t-\tno')" \
  '{tool_name:"Agent", session_id:"abc-123", tool_input:{subagent_type:$a}}')"
run "$forge_log" "$forged_payload"
lines="$(grep -c . "$forge_log" 2>/dev/null || echo 0)"
if [ "$lines" -ne 1 ]; then
  bad "one call writes exactly one line" "wrote $lines lines: $(cat "$forge_log")"
elif [ "$(cut -f1 < "$forge_log")" = "FORGED-STAMP" ]; then
  bad "one call writes exactly one line" "the caller chose the timestamp field"
else
  ok "one call writes exactly one line, and the caller cannot choose a field"
fi

# --- the session id is fingerprinted, not stored ---------------------------
if grep -qF 'abc-123' "$log" 2>/dev/null; then
  bad "the session id is hashed rather than written" "the raw session id is in the file"
else
  ok "the session id is hashed rather than written"
fi

# --- but it still correlates: two calls in one session share a fingerprint --
if [ "$(cut -f2 "$log" | sort -u | wc -l | tr -d ' ')" = "1" ]; then
  ok "two calls in one session share one fingerprint"
else
  bad "two calls in one session share one fingerprint" "fingerprints differ, so nothing can be correlated"
fi

# --- a named spawn records that it was named, and its type -----------------
aline="$(grep -P '\tAgent\t' "$log" 2>/dev/null || grep '	Agent	' "$log" 2>/dev/null || true)"
if [ "$(cut -f4 <<<"$aline")" = "critic" ] && [ "$(cut -f5 <<<"$aline")" = "yes" ]; then
  ok "an agent spawn records its type and that it was named"
else
  bad "an agent spawn records its type and that it was named" "got: $aline"
fi

# --- it never blocks a tool call -------------------------------------------
# A recorder that denies has done more damage than a missing line is worth. The
# guards in this directory print a deny JSON; this one must print nothing and
# exit 0, including when it cannot possibly work.
out="$(run_out "$(fresh c)" "$bash_payload")"
rc=$?
if [ "$rc" -eq 0 ] && [ -z "$out" ]; then ok "a recorded call prints nothing and exits 0"
else bad "a recorded call prints nothing and exits 0" "rc=$rc out=$out"; fi

# `.orrery/local` as a file: the directory cannot be made.
log="$(fresh unwritable)"; mkdir -p "$tmp/unwritable/.orrery"; : > "$tmp/unwritable/.orrery/local"
out="$(run_out "$log" "$bash_payload")"
rc=$?
if [ "$rc" -eq 0 ] && [ -z "$out" ]; then ok "an unwritable log path still exits 0 and blocks nothing"
else bad "an unwritable log path still exits 0 and blocks nothing" "rc=$rc out=$out"; fi

out="$(run_out "$(fresh d)" 'not json at all')"
rc=$?
if [ "$rc" -eq 0 ] && [ -z "$out" ]; then ok "a payload that is not JSON exits 0 and blocks nothing"
else bad "a payload that is not JSON exits 0 and blocks nothing" "rc=$rc out=$out"; fi

# --- the log is bounded ----------------------------------------------------
# Without this it grows forever in somebody else's repository.
log="$(fresh big)"
mkdir -p "$(dirname "$log")"
i=0
while [ "$i" -lt 400 ]; do
  printf 'x%.0s' $(seq 1 40) >> "$log"; printf '\n' >> "$log"
  i=$((i + 1))
done
before="$(wc -c < "$log" | tr -d ' ')"
( cd "$tmp/big" && ORRERY_CALL_LOG_MAX=4096 CLAUDE_PROJECT_DIR="$tmp/big" bash "$hook" <<<"$bash_payload" >/dev/null 2>&1 )
after="$(wc -c < "$log" | tr -d ' ')"
if [ "$after" -lt "$before" ]; then ok "the log is trimmed once it passes its size cap"
else bad "the log is trimmed once it passes its size cap" "before=$before after=$after"; fi

# --- purge empties it and says so ------------------------------------------
log="$(fresh p)"
run "$log" "$bash_payload"
msg="$(cd "$tmp/p" && env -u CLAUDE_PROJECT_DIR bash "$hook" --purge 2>&1)"
if [ -f "$log" ] && [ ! -s "$log" ] && grep -q 'purged' <<<"$msg"; then
  ok "--purge empties the log and reports what it removed"
else
  bad "--purge empties the log and reports what it removed" "msg=$msg size=$(wc -c < "$log" 2>/dev/null)"
fi

# --- the pair, which is the only thing that says a call ran ----------------
# Before this the log recorded intent and never outcome: a refused call and a
# completed one were byte-identical rows. PostToolUse fires only on success and
# carries the same tool_use_id, so a `call` with no `ran` did not run — and that
# holds for every cause at once, with no list of causes to leave something off.

pre='{"session_id":"s1","hook_event_name":"PreToolUse","tool_name":"Bash","tool_use_id":"tu_777","tool_input":{"command":"ls"}}'
post='{"session_id":"s1","hook_event_name":"PostToolUse","tool_name":"Bash","tool_use_id":"tu_777","tool_input":{"command":"ls"}}'

log="$(fresh pair)"
run "$log" "$pre"
run "$log" "$post"
ev="$(cut -f6 "$log" | tr '\n' ' ')"
ids="$(cut -f7 "$log" | sort -u | tr '\n' ' ')"
if [ "$ev" != "call ran " ]; then
  bad "a completed call writes call then ran" "events: $ev"
elif [ "$ids" != "tu_777 " ]; then
  bad "both halves carry the same tool_use_id" "ids: $ids"
else
  ok "a completed call writes call then ran, both under one tool_use_id"
fi

# A refused call is the pre with no post, which is the state this whole change
# exists to make visible. Asserted as the absence, because that is how it will
# be read.
log="$(fresh refused)"
run "$log" "$pre"
if [ "$(wc -l < "$log" | tr -d ' ')" -eq 1 ] && [ "$(cut -f6 "$log")" = call ]; then
  ok "a call that never completes leaves one unpaired call line"
else
  bad "a call that never completes leaves one unpaired call line" "$(cat "$log")"
fi

# The pair can only form if both halves watch the same tools, so the two
# registrations in hooks.json must carry the same matcher. Narrow the PostToolUse
# one and every call to the dropped tool reads as "did not run" — the false
# statement the header records. This sentence lived in hooks.json as a `_comment`
# until the CLI began rejecting that key at load; the fact moved to the header
# and the check moved here, where an edit that breaks it goes red.
hj="$here/hooks.json"
# `any(…)` and not a bare `select(.hooks[].command | …)`: the bare form emits the
# entry once per matching hook, so a second call-log hook on one entry would make
# this two lines and the comparison red with identical matchers — a false red.
pre_m="$(jq -r '.hooks.PreToolUse[]  | select(any(.hooks[]; .command | test("call-log"))) | .matcher' "$hj" 2>/dev/null)"
# The verdict's own registration, on `SubagentHandback` and `SendMessage`, is not
# one of the pair and is left out.
post_m="$(jq -r '.hooks.PostToolUse[] | select(any(.hooks[]; .command | test("call-log"))) | .matcher | select(. != "^(SubagentHandback|SendMessage)$")' "$hj" 2>/dev/null)"
if [ -n "$pre_m" ] && [ "$pre_m" = "$post_m" ]; then
  ok "the PreToolUse and PostToolUse registrations watch the same tools"
else
  bad "the PreToolUse and PostToolUse registrations watch the same tools" "pre=[$pre_m] post=[$post_m]"
fi

# --- the two ways the event field can be wrong ------------------------------

# Absent: this hook fails open, the field is newer than the log, and going
# silent because one key moved is worse than mislabelling.
log="$(fresh noevent)"
run "$log" '{"session_id":"s2","tool_name":"Bash","tool_input":{"command":"ls"}}'
if [ "$(cut -f6 "$log" 2>/dev/null)" = call ]; then
  ok "a payload with no hook_event_name is still recorded, as a call"
else
  bad "a payload with no hook_event_name is still recorded" "$(cat "$log" 2>/dev/null)"
fi

# Present and unrecognised: someone registered a third event and did not teach
# this file. Recording it unlabelled would have every reader count it as a call.
log="$(fresh unknown)"
run "$log" '{"session_id":"s3","hook_event_name":"Nonesuch","tool_name":"Bash","tool_input":{"command":"ls"}}'
if [ ! -s "$log" ]; then
  ok "an unrecognised hook event records nothing rather than an unlabelled row"
else
  bad "an unrecognised hook event records nothing" "$(cat "$log")"
fi

# --- the id cannot break the line either ------------------------------------
# The forgery case, one field further right. `subagent_type` already has its own
# case; this is the same law applied to a field nobody expects to be hostile,
# because "harness-supplied" is an assumption and the property is not.
log="$(fresh forge-id)"
run "$log" "$(jq -nc '{session_id:"s4",hook_event_name:"PreToolUse",tool_name:"Bash",
                       tool_use_id:"tu_1\nFORGED\tx\ty\tz\tcall\ttu_2",tool_input:{command:"ls"}}')"
if [ "$(wc -l < "$log" | tr -d ' ')" -eq 1 ] && ! grep -q FORGED <<<"$(cut -f1 "$log")"; then
  ok "a newline inside tool_use_id cannot write a second line"
else
  bad "a newline inside tool_use_id cannot write a second line" "$(cat "$log")"
fi

# --- one log per clone, wherever the call runs ------------------------------
# The defect this placement was chosen to end. The log used to sit at a path an
# environment variable named, relative in every install, and this hook resolved
# it against the directory the tool call ran in — so every `cd` into a
# subdirectory started a new log. One host project accumulated twenty.

proj="$tmp/proj"; mkdir -p "$proj/sub/deeper"; kit_repo "$proj"
git -C "$proj" commit -q --allow-empty -m init
git -C "$proj" worktree add -q -b w "$proj/.claude/worktrees/w" 2>/dev/null
evt='{"session_id":"r1","hook_event_name":"PreToolUse","tool_name":"Bash","tool_use_id":"r_1","tool_input":{"command":"ls"}}'

for d in "$proj" "$proj/sub" "$proj/sub/deeper"; do
  ( cd "$d" && env CLAUDE_PROJECT_DIR="$proj" bash "$hook" <<<"$evt" >/dev/null 2>&1 )
done
# The harness's cwd, not the launch directory, names the tree: a call made in a
# worktree lands in the main checkout's log all the same.
( cd "$tmp" && env CLAUDE_PROJECT_DIR="$tmp" bash "$hook" \
    <<<"$(jq -c --arg c "$proj/.claude/worktrees/w" '. + {cwd: $c}' <<<"$evt")" >/dev/null 2>&1 )
found="$(cd "$proj" && find . -name calls.tsv | sort | tr '\n' ' ')"
if [ "$found" != "./.orrery/local/calls.tsv " ]; then
  bad "every call lands in the main checkout's one log" "found: $found"
elif [ "$(wc -l < "$proj/.orrery/local/calls.tsv" | tr -d ' ')" -ne 4 ]; then
  bad "all four calls land in the one file" "$(cat "$proj/.orrery/local/calls.tsv")"
else
  ok "calls from three directories and a worktree write one file in the main checkout"
fi
if [ -z "$(git -C "$proj" status --porcelain -- .orrery)" ]; then
  ok "and git sees nothing to commit there"
else
  bad "and git sees nothing to commit there" "$(git -C "$proj" status --porcelain -- .orrery)"
fi

# Outside a repository: record nothing rather than somewhere. This hook fails
# open everywhere else, and deliberately does not here — a missing line costs a
# line, a file in someone's tree is damage they have to find.
lost="$tmp/lost"; mkdir -p "$lost/sub"
( cd "$lost/sub" && env CLAUDE_PROJECT_DIR="$lost" bash "$hook" <<<"$evt" >/dev/null 2>&1 )
rc=$?
if [ -n "$(find "$lost" -type f 2>/dev/null)" ]; then
  bad "outside a repository nothing is written" "$(find "$lost" -type f)"
elif [ "$rc" -ne 0 ]; then
  bad "and still exits 0, blocking nothing" "exit $rc"
else
  ok "outside a repository nothing is written, and nothing is blocked"
fi

# --- the old log comes with it, once, and stays ------------------------------
up="$tmp/upgrade"; log="$(fresh upgrade)"
mkdir -p "$up/.claude"; printf 'OLD-ROW\n' > "$up/.claude/orrery-calls.tsv"
run "$log" "$evt"
if [ "$(head -1 "$log" 2>/dev/null)" = OLD-ROW ] && [ "$(wc -l < "$log" | tr -d ' ')" -eq 2 ] \
   && [ "$(cat "$up/.claude/orrery-calls.tsv")" = OLD-ROW ]; then
  ok "an upgrade carries the old log's rows over and leaves the old file"
else
  bad "an upgrade carries the old log's rows over and leaves the old file" "$(cat "$log" 2>/dev/null)"
fi
log2="$(fresh upgrade-named)"
mkdir -p "$tmp/upgrade-named/logs"; printf 'NAMED-ROW\n' > "$tmp/upgrade-named/logs/x.tsv"
( cd "$tmp/upgrade-named" && ORRERY_CALL_LOG=logs/x.tsv CLAUDE_PROJECT_DIR="$tmp/upgrade-named" bash "$hook" <<<"$evt" >/dev/null 2>&1 )
if [ "$(head -1 "$log2" 2>/dev/null)" = NAMED-ROW ]; then
  ok "a log the old variable named elsewhere is the one carried over"
else
  bad "a log the old variable named elsewhere is the one carried over" "$(cat "$log2" 2>/dev/null)"
fi

# --- a skill invocation is recorded, and is not a spawn ----------------------
# `Skill` was added to the matcher after the fact. Before that no skill call was
# recorded anywhere, and the gap was invisible because the log looked complete.
# The name shares field four with the subagent type, so the pair below is what
# has to hold: the name arrives, and field three is what tells a reader which
# kind of name it is.
skill_log="$(fresh skill)"
run "$skill_log" '{"session_id":"abc-123","tool_name":"Skill","tool_input":{"skill":"sharpen","args":"the whole library"}}'
sline="$(grep '	Skill	' "$skill_log" 2>/dev/null || true)"
if [ -n "$sline" ]; then
  ok "a Skill call is recorded at all"
else
  bad "a Skill call is recorded at all" "no Skill row in $skill_log"
fi
if [ "$(printf '%s' "$sline" | cut -f4)" = sharpen ]; then
  ok "the skill name lands in the kind column"
else
  bad "the skill name lands in the kind column" "field 4 was: $(printf '%s' "$sline" | cut -f4)"
fi
if [ "$(printf '%s' "$sline" | cut -f3)" = Skill ]; then
  ok "and the tool column says which reading of that column applies"
else
  bad "and the tool column says which reading applies" "field 3 was: $(printf '%s' "$sline" | cut -f3)"
fi

# The property the whole recorder is built around, restated for the new field:
# names, never content. `args` is what a person typed and must not survive.
if grep -q 'the whole library' "$skill_log"; then
  bad "skill arguments are never recorded" "the args string reached the log"
else
  ok "skill arguments are never recorded"
fi

# The same forgery guard as the subagent type, because a skill name is
# caller-supplied free text by exactly the same route.
forge_skill="$(fresh forge-skill)"
# A marker rather than a timestamp, for the reason given at the case above: a
# real date here is a dated incident narrative to `tools/sanitize-scan.sh`, and
# the assertion never needed one.
run "$forge_skill" "$(jq -cn --arg s $'ok\nFORGED-STAMP\tdeadbeef\tBash\t-\tno\tcall\tforged' \
  '{tool_name:"Skill", session_id:"abc-123", tool_input:{skill:$s}}')"
if [ "$(wc -l < "$forge_skill" | tr -d ' ')" = 1 ]; then
  ok "a newline in a skill name cannot forge a second line"
else
  bad "a newline in a skill name cannot forge a second line" "$(wc -l < "$forge_skill") lines"
fi

# --- an auditor's verdict, and nothing else it said --------------------------
# The PR gate reads these rows. Each payload carries a secret in the report; the
# log keeps only the enum.
stop() { # $1 = agent type, $2 = report text
  jq -cn --arg t "$1" --arg m "$2" '{session_id:"abc-123",hook_event_name:"SubagentStop",agent_type:$t,agent_id:"a1",last_assistant_message:$m}'
}
handback() { # $1 = agent type, $2 = report text
  jq -cn --arg t "$1" --arg m "$2" '{session_id:"abc-123",hook_event_name:"PostToolUse",tool_name:"SubagentHandback",agent_type:$t,agent_id:"a2",tool_input:{message:$m}}'
}
vrow() { # $1 = log; prints "tool kind named event id" of its last row
  tail -1 "$1" 2>/dev/null | awk -F'\t' '{ print $3, $4, $5, $6, $7 }'
}
log="$(fresh v1)"; run "$log" "$(handback auditor $'## Verdict\n\n**MINOR FINDINGS** — PASS. /Users/someone/secret')"
eq_v() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1" "expected [$2], got [$3]"; fi; }
eq_v "a handed-back MINOR FINDINGS verdict is a pass row, id the agent's" "Agent auditor - pass a2" "$(vrow "$log")"
grep -q 'someone' "$log" 2>/dev/null && bad "the report's text is not kept" "$(cat "$log")" || ok "the report's text is not kept"
log="$(fresh v2)"; run "$log" "$(stop orrery:auditor $'## Verdict\nBLOCKING FINDINGS — the gate is open')"
eq_v "a namespaced auditor's BLOCKING FINDINGS on stop is a fail row" "Agent orrery:auditor - fail a1" "$(vrow "$log")"
log="$(fresh v3)"; run "$log" "$(stop auditor $'## Verdict\nPASS WITH FINDINGS')"
eq_v "a verdict line that is none of the three is unread" "Agent auditor - unread a1" "$(vrow "$log")"
log="$(fresh v4)"; run "$log" "$(handback auditor $'## Verdict\nCLEAN')"; run "$log" "$(stop auditor 'Delivering the report.')"
eq_v "closing words with no verdict after a handback write nothing" "Agent auditor - pass a2" "$(vrow "$log")"
log="$(fresh v7)"; run "$log" "$(stop auditor $'**## Verdict**\nCLEAN')"; run "$log" "$(stop auditor $'## Verdict: BLOCKING FINDINGS')"
eq_v "a bolded heading, and a verdict on the heading's own line, are read" "pass fail" "$(awk -F'\t' '{ printf "%s%s", s, $6; s = " " }' "$log")"
# The template line as the auditor ships it, read from its definition.
tpl="$(awk '/## Verdict/ { getline; sub(/^[[:space:]]+/, ""); print; exit }' "$here/../agents/auditor.md")"
log="$(fresh v8)"; run "$log" "$(stop auditor "## Verdict"$'\n'"$tpl")"; run "$log" "$(stop auditor $'## Verdict\nCLEANUP NEEDED')"
eq_v "the unfilled template line and a word that only starts like CLEAN are unread" "unread unread" "$(awk -F'\t' '{ printf "%s%s", s, $6; s = " " }' "$log")"
log="$(fresh v5)"; run "$log" "$(stop critic $'## Verdict\nCLEAN')"; run "$log" "$(handback Explore $'## Verdict\nCLEAN')"
[ ! -s "$log" ] && ok "another agent's verdict is not recorded" || bad "another agent's verdict is not recorded" "$(cat "$log")"
log="$(fresh v6)"; run "$log" "$(stop $'x\tauditor' $'## Verdict\nCLEAN')"
[ ! -s "$log" ] && ok "a type with a tab in it is not taken for the auditor" || bad "a type with a tab in it is not taken for the auditor" "$(cat "$log")"

# --- a named auditor, known by its spawn and read from its message -----------
# A named spawn's hooks carry its name as `agent_type`. Its spawn's result
# carries the id they carry, which binds the id's hash to the spawn type.
nid=asecond-look-0f1e2d3c4b5a6978
nc40=89abcdef0123456789abcdef0123456789abcdef
spawn() { # $1 = hook event, $2 = spawn type, $3 = agent id
  jq -cn --arg e "$1" --arg t "$2" --arg i "$3" '{session_id:"abc-123",hook_event_name:$e,tool_name:"Agent",tool_use_id:"tu_n",
    tool_input:{subagent_type:$t,name:"second-look",prompt:"a private brief"},tool_response:{agentId:$i,agent_type:$t,name:"second-look",status:"teammate_spawned"}}'
}
msg() { # $1 = agent type, $2 = agent id or "", $3 = to, $4 = message
  jq -cn --arg t "$1" --arg i "$2" --arg to "$3" --arg m "$4" \
    '{session_id:"abc-123",hook_event_name:"PostToolUse",tool_name:"SendMessage",agent_type:$t,tool_input:{to:$to,message:$m}} + (if $i == "" then {} else {agent_id:$i} end)'
}
stop_as() { jq -cn --arg t "$1" --arg i "$2" --arg m "$3" '{session_id:"abc-123",hook_event_name:"SubagentStop",agent_type:$t,agent_id:$i,last_assistant_message:$m}'; }
reg_of() { printf '%s/agents.tsv' "${1%/*}"; }
nh="$(printf '%s' "$nid" | shasum -a 256 2>/dev/null | cut -c1-16)"; [ -n "$nh" ] || nh="$(printf '%s' "$nid" | sha256sum | cut -c1-16)"
log="$(fresh n1)"; run "$log" "$(spawn PreToolUse orrery:auditor "$nid")"
[ ! -e "$(reg_of "$log")" ] && ok "a named spawn's call registers nothing, even with a response" || bad "a named spawn's call registers nothing" "$(cat "$(reg_of "$log")")"
run "$log" "$(spawn PostToolUse orrery:auditor "$nid")"
eq_v "a named spawn that ran registers four fields, the id hashed, the class" "4 auditor $nh" "$(awk -F'\t' '{ print NF, $4, substr($3, 1, 16) }' "$(reg_of "$log")")"
grep -qE 'second-look|0f1e2d3c|private' "$log" "$(reg_of "$log")" && bad "no name, id or brief is kept" "$(cat "$log" "$(reg_of "$log")")" || ok "no name, id or brief is kept"
run "$log" "$(msg second-look "$nid" main $'## Verdict\nCLEAN\n\n## Audited\n'"$nc40")"
eq_v "a registered named auditor's CLEAN by message to main is a pass row with its commit" "Agent auditor $nc40 pass $nh" "$(vrow "$log")"
run "$log" "$(stop_as second-look "$nid" $'## Verdict\nBLOCKING FINDINGS')"
eq_v "and its final text on stop is a row" "Agent auditor - fail $nh" "$(vrow "$log")"
grep -q second-look "$log" && bad "the name never reaches the verdict rows" "$(cat "$log")" || ok "the name never reaches the verdict rows"
log="$(fresh n2)"; run "$log" "$(spawn PostToolUse general-purpose "$nid")"
run "$log" "$(msg auditor "$nid" main $'## Verdict\nCLEAN')"; run "$log" "$(stop_as auditor "$nid" $'## Verdict\nCLEAN')"
eq_v "a named general-purpose typed auditor by its name, registered other, writes nothing" "other 1" "$(cut -f4 "$(reg_of "$log")") $(wc -l < "$log" | tr -d ' ')"
log="$(fresh n3)"; run "$log" "$(msg orrery:auditor a9f3 main $'## Verdict\nMINOR FINDINGS')"
eq_v "an unregistered id typed orrery:auditor still writes its row" "Agent orrery:auditor - pass a9f3" "$(vrow "$log")"
log="$(fresh n4)"; run "$log" "$(spawn PostToolUse auditor "$nid")"; run "$log" "$(msg x "$nid" team-lead $'## Verdict\nCLEAN')"
run "$log" "$(msg auditor "" main $'## Verdict\nCLEAN')"; run "$log" "$(msg x "$nid" main 'Delivering the report.')"
eq_v "to another address, with no agent id, or with no heading: nothing, and no ran row" "1 ran" "$(wc -l < "$log" | tr -d ' ') $(cut -f6 "$log")"
log="$(fresh n6)"; run "$log" "$(spawn PostToolUse $'x:audi\ttor' "$nid")"
eq_v "a named spawn typed with a tab inside auditor registers as other" "other" "$(cut -f4 "$(reg_of "$log")")"
msg="$(cd "$tmp/n6" && env -u CLAUDE_PROJECT_DIR bash "$hook" --purge 2>&1)"
[ -f "$(reg_of "$log")" ] && [ ! -s "$(reg_of "$log")" ] && grep -q "purged 1 lines from .*agents.tsv" <<<"$msg" \
  && ok "--purge empties the registry too, and says so" || bad "--purge empties the registry too" "$msg"
log="$(fresh n7)"; run "$log" "$(msg $'x:audi\ttor' a9f3 main $'## Verdict\nCLEAN')"; run "$log" "$(msg orrery:auditor a9f3 $'ma\tin' $'## Verdict\nCLEAN')"
eq_v "a message typed with a tab inside auditor, or sent to a tab inside main, writes nothing" "0" "$(cat "$log" 2>/dev/null | wc -l | tr -d ' ')"
log="$(fresh n5)"; mkdir -p "${log%/*}"; for i in $(seq 1 100); do printf 'T\tfp\t%064d\tother\n' "$i"; done > "$(reg_of "$log")"
( cd "$tmp/n5" && ORRERY_CALL_LOG_MAX=4096 CLAUDE_PROJECT_DIR="$tmp/n5" bash "$hook" <<<"$(spawn PostToolUse auditor "$nid")" >/dev/null 2>&1 )
eq_v "the registry is trimmed by bytes like the log, the new row kept" "yes auditor" \
  "$([ "$(wc -c < "$(reg_of "$log")")" -le 4096 ] && echo yes) $(tail -1 "$(reg_of "$log")" | cut -f4)"

# --- the commit it audited, in field 5, and nothing else of that section ------
# The gate binds the verdict to this commit's change. One case per spelling the
# auditor may use, and one per thing that must not pass as an id.
h40=0123456789abcdef0123456789abcdef01234567 h64=0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef
f5() { # $1 = text of the Audited section; prints field 5 of the row it writes
  local l; l="$(fresh "f5.$RANDOM$RANDOM")"
  run "$l" "$(stop auditor $'## Verdict\nCLEAN\n\n'"$1"$'\n\n## Plan conformance\nmet, /Users/someone/secret')"
  awk -F'\t' '{ print $5 }' "$l" 2>/dev/null; grep -q someone "$l" 2>/dev/null && echo LEAK
}
eq_v "the audited commit is field 5" "$h40" "$(f5 $'## Audited\n'"$h40")"
eq_v "a bolded heading, the id on its line, in backticks" "$h40 $h40" "$(f5 $'**## Audited**\n`'"$h40"'`') $(f5 "## Audited: **$h40**")"
eq_v "a short id and a SHA-256 id are kept" "0123abc $h64" "$(f5 $'## Audited\n0123abc') $(f5 $'## Audited\n'"$h64")"
eq_v "no section, none, too short, too long, upper case, a range" "- - - - - -" \
  "$(f5 '') $(f5 $'## Audited\nnone') $(f5 $'## Audited\n0123ab') $(f5 $'## Audited\n'"${h64}0") $(f5 $'## Audited\n'"$(tr a-f A-F <<<"$h40")") $(f5 $'## Audited\n'"$h40..$h40")"
tpl="$(awk '/## Audited/ { getline; sub(/^[[:space:]]+/, ""); print; exit }' "$here/../agents/auditor.md")"
eq_v "the unfilled template line, a word before the id, an id after a section's first line" "- - -" \
  "$(f5 "## Audited"$'\n'"${tpl:-[}") $(f5 $'## Audited\ncommit '"$h40") $(f5 $'## Audited\nnone\n\n'"$h40")"
# Only the id is kept when the auditor adds a note after it: the note never
# reaches the log, and a tab after the id cannot forge the fields that follow.
eq_v "an id with a note after it, a path in the note" "$h40" "$(f5 $'## Audited\n'"$h40 (base $h64; /Users/someone/secret)")"
log="$(fresh f5t)"; run "$log" "$(stop auditor $'## Verdict\nCLEAN\n## Audited\n'"$h40"$'\tpass\tforged')"
eq_v "a tab after the id: the id, and still seven fields" "7 $h40 pass" "$(awk -F'\t' '{ print NF, $5, $6 }' "$log")"
# A real report that was recorded with no commit: a note after the id, and the
# id again on a later heading.
h40b=af9b9e8562f0c76272b005606f119a6c9b5e1a80
eq_v "the live report: a note on the id's line, the id again on a later heading" "$h40b" \
  "$(f5 $'## Audited\n'"$h40b (base e1f5fbccdb90ae9a8f6243ccfb1d6dfe6d6016d7; the worktree HEAD is the same commit, …)"$'\n...\n## Audited '"$h40b"$'\n\nMINOR FINDINGS')"
eq_v "an empty first section, the next one's id, past another heading; the id on its heading" "$h40 $h40 $h40" \
  "$(f5 $'## Audited\n\n## Audited\n'"$h40") $(f5 $'## Audited\n## Scope\nall of it\n## Audited '"$h40") $(f5 "**## Audited:** \`$h40\` (the brief's ref)")"
# The first section decides: a later `## Audited` the report merely quotes —
# from the brief, a finding or a code block — never stands in for it.
eq_v "none, a word, a malformed id, each before a later heading with an id" "- - -" \
  "$(f5 $'## Audited\nnone\n\n## Audited '"$h40") $(f5 $'## Audited\nsee below\n\n## Audited\n'"$h40") $(f5 $'## Audited\n`'"$h40"$'`,\n\nthe brief said: ## Audited '"$h64"$'\n## Audited '"$h64")"
eq_v "an id in a code block after the real section" "$h40" "$(f5 $'## Audited\n'"$h40"$'\n\n## Findings\n```\n## Audited '"$h64"$'\n```')"
# An awk that dies leaves `-`, never an empty field 5.
mkdir -p "$tmp/deadawk"; printf '#!/bin/sh\ncase "$*" in *Audited*) exit 2 ;; esac\nexec %s "$@"\n' "$(command -v awk)" > "$tmp/deadawk/awk"; chmod +x "$tmp/deadawk/awk"
log="$(fresh f5d)"; PATH="$tmp/deadawk:$PATH" run "$log" "$(stop auditor $'## Verdict\nCLEAN\n## Audited\n'"$h40")"
eq_v "a reader that dies records -" "7 - pass" "$(awk -F'\t' '{ print NF, $5, $6 }' "$log")"
log="$(fresh f5x)"; run "$log" "$(handback auditor $'## Verdict\nCLEAN\n## Audited\n'"$h40")"
eq_v "a handed-back report names it too, one row" "1 $h40" "$(wc -l < "$log" | tr -d ' ') $(awk -F'\t' '{ print $5 }' "$log")"
log="$(fresh f5i)"; run "$log" "$(handback auditor $'  ## Verdict\n  MINOR FINDINGS\n\n  ## Audited\n\t'"$h40 (base $h64)"$'\n\n  ## Audited '"$h64")"
eq_v "a handed-back report with its lines indented" "pass $h40" "$(awk -F'\t' '{ print $6, $5 }' "$log")"
log="$(fresh f5j)"; run "$log" "$(handback auditor $'  ## Verdict\n  CLEAN\n  ## Audited '"$h64")"
eq_v "an indented heading carrying the id" "$h64" "$(awk -F'\t' '{ print $5 }' "$log")"

# --- verdicts outlive the trim ----------------------------------------------
# The log is halved by bytes, and a busy session fills it in hours while a pod
# waits overnight for its landing. The newest 200 verdict rows of the dropped
# half are carried in front of the kept half, in time order.
log="$(fresh keep)"; mkdir -p "$(dirname "$log")"
{ for i in $(seq 1 250); do printf 'T%03d\tfp\tAgent\tauditor\t%s\tpass\tv%d\n' "$i" "$h40" "$i"; done
  for i in $(seq 1 300); do printf 'T9\tfp\tBash\t-\tno\tcall\tfiller-%d-%s\n' "$i" "$h64"; done; } > "$log"
before="$(wc -c < "$log" | tr -d ' ')"
( cd "$tmp/keep" && ORRERY_CALL_LOG_MAX=40000 CLAUDE_PROJECT_DIR="$tmp/keep" bash "$hook" <<<"$bash_payload" >/dev/null 2>&1 )
kept="$(awk -F'\t' '$6 == "pass" { print $7 }' "$log" | tr '\n' ' ')"
eq_v "the newest 200 verdicts survive the trim, oldest first" "v51 v250 200" \
  "$(awk '{ print $1 }' <<<"$kept") $(awk '{ print $NF }' <<<"$kept") $(wc -w <<<"$kept" | tr -d ' ')"
[ "$(wc -c < "$log" | tr -d ' ')" -lt "$before" ] && [ "$(head -201 "$log" | tail -1 | cut -f6)" = call ] \
  && ok "and the rest is still halved, verdicts first" || bad "and the rest is still halved, verdicts first" "$(head -c 300 "$log")"

# --- what a call costs --------------------------------------------------------
# The hook runs before and after every tool call, and on a Mac each program it
# starts costs that call 3 to 15 ms: asking one question at a time it started 14
# and took 130 ms. Counted on a PATH of wrappers that log each start, and held
# to the exact number: cat, jq, git, a hashing tool and stat; a second stat
# where the first spelling is not this platform's; `date` under a bash with no
# clock; and a second jq only where the project has a settings file to read.
shim="$tmp/shim"; mkdir -p "$shim"
for p in git jq awk cat grep sed head tail tr cut wc sort uniq date mkdir rm mv cp env dirname basename shasum sha256sum \
         stat find ls readlink mktemp tee id uname perl touch chmod ln od xargs cmp expr seq locale; do
  r="$(command -v "$p")" || continue
  printf '#!/bin/sh\necho %s >> "$SHIM_LOG"\nexec '\''%s'\'' "$@"\n' "$p" "$r" > "$shim/$p"; chmod +x "$shim/$p"
done
starts() { # $1 = a new repository's name, $2 = its settings, if any; prints the rows two calls left and the programs the second started
  local log; log="$(fresh "$1")"
  [ -z "${2:-}" ] || { mkdir -p "$tmp/$1/.orrery"; printf '%s' "$2" > "$tmp/$1/.orrery/config.json"; }
  run "$log" "$bash_payload"; : > "$tmp/shim.log"
  ( cd "$tmp/$1" && env -u ORRERY_CALL_LOG CLAUDE_PROJECT_DIR="$tmp/$1" PATH="$shim" SHIM_LOG="$tmp/shim.log" "$(command -v bash)" "$hook" <<<"$bash_payload" >/dev/null 2>&1 )
  printf '%s %s' "$(wc -l < "$log" | tr -d ' ')" "$(wc -l < "$tmp/shim.log" | tr -d ' ')"
}
want=5
stat -f%z "$tmp" >/dev/null 2>&1 || want=$((want + 1))
"$(command -v bash)" -c '[ "${BASH_VERSINFO[0]}" -gt 4 ] || { [ "${BASH_VERSINFO[0]}" -eq 4 ] && [ "${BASH_VERSINFO[1]}" -ge 3 ]; }' || want=$((want + 1))
got="$(starts cost)"
if [ "$got" = "2 $want" ]; then ok "a call starts $want programs"
else bad "a call starts $want programs" "rows written and programs started: $got; $(sort "$tmp/shim.log" | uniq -c | tr -s ' \n' ' ')"; fi
got="$(starts cost-set '{"callLog":true}')"
if [ "$got" = "2 $((want + 1))" ]; then ok "and one more, a jq, where the project has settings"
else bad "and one more, a jq, where the project has settings" "rows written and programs started: $got, not $((want + 1)); $(sort "$tmp/shim.log" | uniq -c | tr -s ' \n' ' ')"; fi
# Under a bash with no clock the time is `date`'s, and a `date` that fails
# leaves the field empty and the row written: the hook never ends a call.
if /bin/bash -c '[ "${BASH_VERSINFO[0]}" -lt 4 ]' 2>/dev/null; then
  mkdir -p "$tmp/nodate-bin"; printf '#!/bin/sh\nexit 1\n' > "$tmp/nodate-bin/date"; chmod +x "$tmp/nodate-bin/date"
  log="$(fresh nd)"
  ( cd "$tmp/nd" && env -u ORRERY_CALL_LOG CLAUDE_PROJECT_DIR="$tmp/nd" PATH="$tmp/nodate-bin:$PATH" /bin/bash "$hook" <<<"$bash_payload" >/dev/null 2>&1 ); rc=$?
  eq_v "a date that fails still leaves the row, its time empty" "0 7 1" "$rc $(awk -F'\t' '{ print NF, ($1 == "") }' "$log" 2>/dev/null)"
fi

kit_done
