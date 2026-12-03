#!/usr/bin/env bash
# Tool-call recorder, on PreToolUse and PostToolUse, and an auditor's verdict on
# SubagentStop, SubagentHandback and SendMessage. Appends a line per event to
# a local file so that a change to how the library works can be observed instead
# of assumed.
#
#   .orrery/local/calls.tsv  where, in the main checkout. On unless the project
#                            declares `"callLog": false` in .orrery/config.json.
#   ORRERY_CALL_LOG_MAX=<n>  bytes to keep, default 262144. Trimmed oldest-first.
#   hooks/call-log.sh --purge   empties the log and agents.tsv beside it, and
#                               says how much it removed.
#
# On by default because the auditor gate in `process-guard.sh` reads it: a gate
# that works only where someone remembered to set a variable is a gate in one
# project of six. Nothing in it leaves the machine.
#
# ## Why a hook rather than a line inside each skill
#
# A skill that logs its own behaviour cannot record the run where it ignored its
# own instructions — the same omission removes the behaviour and the evidence of
# it. The case this exists to catch is exactly that: a plan that spiked and then
# skipped its checkers, which `skills/plan/SKILL.md` argues against and cannot
# enforce. From here it is a session with a `Skill plan` row, some Bash, and no
# critic — drafting is not a spawn, but invoking the skill is a row — visible
# without the skill cooperating and without reading anything it produced.
#
# ## What is recorded, and what is deliberately next to it and not recorded
#
# Seven fields, tab separated: an ISO-8601 UTC timestamp, a session fingerprint,
# the tool name, the kind where the tool has one — a subagent type for `Agent`,
# a skill name for `Skill` — whether the spawn was named, the event — `call` or
# `ran` — and the harness's id for this tool call. An auditor's verdict is one
# more row of the same shape: tool `Agent`, its type, the commit it names as
# audited (or `-`), the event `pass`, `fail` or `unread`, and the agent's id.
#
# `Skill` was added to the matcher after the fact. Until then no skill invocation
# was recorded anywhere, so which of this library's own skills had ever run was
# unknowable — and the gap was invisible, because the log looked complete. It
# had already produced a false statement in a report.
#
# ## Why two lines, and what the pair means
#
# For months this recorded intent and never outcome. A call refused by either
# guard, by the permission classifier, or by the person at the keyboard was
# written exactly like one that ran. Two adjacent lines in this repository's own
# log said `Agent critic` twice: the first returned "agent type not found", the
# second returned a working agent. Byte-identical record, opposite outcomes.
#
# `PostToolUse` fires only when a tool **succeeds**, and both events carry the
# same `tool_use_id`. That is the whole mechanism: a `call` line with no matching
# `ran` line did not run. It needs no list of the ways a call can be stopped, so
# there is no list to leave something off — guard, classifier, person and
# interrupt are all covered by the same absence.
#
# The two registrations in `hooks/hooks.json` carry the **same matcher**, on
# purpose: a pair can only form if both halves watch the same tools. Narrow the
# `PostToolUse` one — drop `Skill`, say — and every Skill call reads as "did not
# run", which is the false statement paragraph three above was written to end.
# The suite pins the two matchers equal, so that edit goes red instead of
# shipping. This sentence used to live beside the registration itself, as a
# `_comment` key the CLI now rejects at load; it moved here so the file that
# holds every hook carries only the keys the format defines.
#
# `PermissionDenied` exists as an event and is deliberately not used. It reports
# *why* rather than *whether*, and its coverage of the three denial paths is not
# documented — a mechanism whose completeness rests on an undocumented event is
# the same failure this pairing was written to end.
#
# **What the absence does not tell you**: refused, errored and interrupted look
# alike. An unpaired line means "did not complete", never "was refused", and a
# reader who counts them as refusals will overstate. Stated here because that
# reader is the one this field was added for.
#
# Lines written before the event field existed carry five and no event. Read an
# empty sixth field as `call`; every one of them is a call that was never paired.
#
# Two more ways an unpaired line means nothing. Updating leaves a window: the new
# format starts being written as soon as the plugin updates, but the
# `PostToolUse` registration only takes effect in the next session, and the calls
# in between can never pair. And reading a *live* log always finds one extra —
# the call doing the reading, whose `ran` is written after the read. The first
# time this number was read it was 27, and all 27 were these two things. None was
# a refusal.
#
# Not the prompt. Not the command. Not the file path, the branch, the cwd, or
# the name given to a named agent. `agent-guard.sh` reads `.tool_input.prompt`
# two files away, to make a decision and never to keep one — and this paragraph
# exists because the field sits right next to the ones below, so the first person
# who wants it "just for debugging" finds a sentence here instead of a silence.
# The commit an auditor names is kept: an identifier, like the tool-use id, and
# no text of the change — in a public repository it names a public commit.
# A named spawn also leaves a row in `.orrery/local/agents.tsv`, trimmed like
# the log: the time, the session fingerprint, a hash of the harness's id for the
# agent — the id embeds the name, so never the id itself — and whether its spawn
# type was an auditor (`auditor`, else `other`). Why is below the verdict reader.
#
# The session id is hashed rather than stored. It correlates calls within one
# session, which is the whole purpose, and identifies nothing outside the machine
# that wrote it. That matters because these lines are meant to be attachable to a
# feedback report by hand.
#
# ## It fails open, unlike every other hook here
#
# The guards deny when they cannot run, because a guard that cannot check must
# not let a command through. This is not a guard. A recorder that blocks work
# when its disk is full has done more damage than the missing line was worth, so
# every failure path here exits 0 silently.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd -P)"
# shellcheck source=hooks/orrery-config.sh
. "$here/orrery-config.sh"

# ## One place, named by the repository rather than by a variable
#
# The log used to live wherever `ORRERY_CALL_LOG` pointed, and that path was
# relative in every install because the install guide recommended one. This hook
# appended relative to whatever directory the tool call ran in, so every `cd`
# started a new log: one host project collected twenty, six directories deep,
# and one was committed. Now the path comes from git — the main checkout's `.orrery/local/`,
# which carries its own `.gitignore` — so neither the cwd nor a worktree moves it.
#
# Outside a repository nothing is recorded: a file created in a stranger's tree
# is damage they have to find, and a missing line costs a line.
#
# `ORRERY_CALL_LOG` is still read, only to name the old file, whose rows are
# copied in the first time the new one is written. It stays while a host may
# upgrade from a version before 0.32.0, which moved the log; dropping it is a
# release's own change, named in that release's changelog.
old="${ORRERY_CALL_LOG:-.claude/orrery-calls.tsv}"

if [ "${1:-}" = --purge ]; then
  # Typed by a person standing in their project, so the directory is theirs.
  log="$(orrery_local_read calls.tsv "$old" "$PWD")"
  [ -n "$log" ] || { printf 'Not inside a git repository, so there is no log to purge.\n' >&2; exit 1; }
  # The named-spawn registry beside it goes too: it exists only for the log.
  for f in "$log" "${log%/*}/agents.tsv"; do
    if [ -f "$f" ]; then
      lines="$(wc -l < "$f" | tr -d ' ')"
      : > "$f"
      printf 'purged %s lines from %s\n' "$lines" "$f"
    else
      printf 'nothing to purge: %s does not exist\n' "$f"
    fi
  done
  exit 0
fi

input="$(cat 2>/dev/null || true)"
[ -n "$input" ] || exit 0
command -v jq >/dev/null 2>&1 || exit 0

# The tree the call runs in, from the harness; the launch directory when the
# payload has none.
dir="$(jq -r '.cwd // empty' <<<"$input" 2>/dev/null || true)"
[ -n "$dir" ] && [ -d "$dir" ] || dir="${CLAUDE_PROJECT_DIR:-$PWD}"
[ "$(orrery_config callLog true "$dir")" != false ] || exit 0
log="$(orrery_local_file calls.tsv "$old" "$dir")" || exit 0

tool="$(jq -r '.tool_name // empty' <<<"$input" 2>/dev/null || true)"
hook="$(jq -r '.hook_event_name // empty' <<<"$input" 2>/dev/null || true)"
session="$(jq -r '.session_id // "nosession"' <<<"$input" 2>/dev/null || true)"

# ## An auditor's verdict, and nothing else it said
#
# `process-guard.sh` lets a pull request through on the latest audit's verdict,
# not on an auditor having been spawned: a background spawn is `ran` the moment
# it launches, so a gate reading spawns let a BLOCKING verdict and an opened pull
# request coexist. The report arrives one of three ways — through the
# `SubagentHandback` tool, whose `message` it is, by `SendMessage` to `main`,
# which is how a named auditor reports (`agents/auditor.md`), or as the
# subagent's final text on `SubagentStop` — and all three are read. Only the
# enum, and the commit below, are kept: `pass` for CLEAN
# or MINOR FINDINGS, `fail` for BLOCKING FINDINGS, `unread` for a verdict line
# that is neither. A report with no `## Verdict` heading writes nothing, so the
# closing words after a handback cannot overwrite the verdict it carried.
# The heading may be bolded, and the verdict may share its line after a colon.
verdict() { # $1 = the report; prints the enum, or nothing without a heading
  # `[` is not stripped: the auditor's own template line is `[CLEAN / MINOR …]`,
  # and an auditor that echoes it unfilled has ruled nothing.
  awk 'function rule(s) { sub(/^[*[:space:]]+/, "", s)
                          if (s ~ /^(CLEAN|MINOR FINDINGS)([^A-Za-z]|$)/) return "pass"
                          if (s ~ /^BLOCKING FINDINGS([^A-Za-z]|$)/) return "fail"
                          return "unread" }
       !f && /^[*[:space:]]*##[[:space:]]*Verdict[*[:space:]]*(:|$)/ {
         f = 1; sub(/^[*[:space:]]*##[[:space:]]*Verdict[*[:space:]]*:?/, "")
         if (NF) { print rule($0); exit }
         next }
       f && NF { print rule($0); exit }' <<<"$1"
}
# The commit it names under `## Audited`, read the same way: the gate binds the
# verdict to that commit's change. The first `## Audited` decides, by the rest of
# its heading line or else its section's first non-blank line, and only that
# line's first word counts: `*`, backticks and blanks stripped, kept only as 7 to
# 64 lower-case hex. A note after the id is dropped, so an auditor that explains
# which ref it read still names the commit. Any other first word — `none`
# included — is `-`, and no later `## Audited` is read: one the report quotes
# must not stand in for its own. Only a section with no line before the next
# heading hands over to a later `## Audited`. Nothing but that hex word is ever
# printed, so no other word of the report can reach the log, and a reader that
# fails prints `-` rather than an empty field.
audited() { # $1 = the report; prints the id or -
  local id
  id="$(awk 'function id(s, t) { sub(/^[*`[:space:]]+/, "", s); t = s; sub(/[[:space:]].*/, "", t); sub(/[*`]+$/, "", t)
                                 return (t ~ /^[0-9a-f]+$/ && length(t) >= 7 && length(t) <= 64) ? t : "-" }
       /^[*[:space:]]*##[[:space:]]*Audited([*[:space:]:]|$)/ {
         sub(/^[*[:space:]]*##[[:space:]]*Audited[*[:space:]]*:?/, ""); if (NF) { print id($0); exit }
         f = 1; next }
       f && /^[*[:space:]]*#/ { f = 0; next }
       f && NF { print id($0); exit }' <<<"$1" 2>/dev/null)" || id=""
  printf '%s\n' "${id:--}"
}
# The whole sha-256 of $1; nothing where no hashing tool runs.
sha() {
  if command -v shasum >/dev/null 2>&1; then printf '%s' "$1" | shasum -a 256 2>/dev/null | cut -d' ' -f1 || true
  elif command -v sha256sum >/dev/null 2>&1; then printf '%s' "$1" | sha256sum 2>/dev/null | cut -d' ' -f1 || true; fi
}
reg="${log%/*}/agents.tsv"
# Which agent is an auditor. A named spawn runs as a teammate whose hook payloads
# carry its name as `agent_type`, not its spawn type, so the type test alone
# never saw a named auditor's verdict — and would take any agent named `auditor`
# for one. Its spawn's result carries the id its hooks carry, so a named spawn is
# registered below by that id's hash and its spawn type's class, and a registered
# id's class decides over the payload's type. An unregistered id meets the type
# test, as an unnamed spawn always has. A message counts only from a subagent to
# `main`; anything else, and any SendMessage this does not read, writes nothing.
# A registered agent's row carries its kind as `auditor` and its id as the hash's
# first 16 characters: its name is in neither. An id the type test passes can
# hold no name but an auditor-shaped one, so it is kept as it always was.
if [ "$hook" = SubagentStop ] || { [ "$hook" = PostToolUse ] && { [ "$tool" = SubagentHandback ] || [ "$tool" = SendMessage ]; }; }; then
  id="$(jq -r '.agent_id // empty' <<<"$input" 2>/dev/null || true)"
  if [ "$tool" = SendMessage ]; then
    [ -n "$id" ] && [ "$(jq -r '.tool_input.to // empty' <<<"$input" 2>/dev/null || true)" = main ] || exit 0
  fi
  h="" class=""; [ -z "$id" ] || h="$(sha "$id")"
  [ -z "$h" ] || class="$(awk -F'\t' -v h="$h" '$3 == h { c = $4 } END { print c }' "$reg" 2>/dev/null || true)"
  case "$class" in
    auditor) agent=auditor id="${h:0:16}" ;;
    other) exit 0 ;;
    *) agent="$(jq -r '.agent_type // empty' <<<"$input" 2>/dev/null || true)"
       case "$agent" in auditor|*:auditor) ;; *) exit 0 ;; esac ;;
  esac
  report="$(jq -r '.last_assistant_message // .tool_input.message // empty' <<<"$input" 2>/dev/null || true)"
  event="$(verdict "$report")"
  [ -n "$event" ] || exit 0
  tool=Agent named="$(audited "$report")" use_id="${id:--}"
else
[ -n "$tool" ] || exit 0

# The event decides the marker, read from the harness rather than inferred from
# which fields happen to be present.
#
# Three branches, and the split between the last two is the whole decision. An
# *absent* field records a call: this hook fails open by design, the field is
# newer than the log it writes to, and a recorder that goes silent because one
# key moved is worse than one that mislabels. A field that is *present and
# unrecognised* records nothing: that can only happen if someone registers a
# third event and does not teach this file, and an unlabelled row would then be
# counted as a call by everything that reads the log.
case "$hook" in
  PostToolUse) event=ran ;;
  PreToolUse|"") event=call ;;
  *)           exit 0 ;;
esac
# Harness-supplied, unlike the two fields below it, but cleaned with them all the
# same — the one-line-per-event property is worth more than the assumption.
use_id="$(jq -r '.tool_use_id // "-"' <<<"$input" 2>/dev/null || true)"

# Whichever of the two is present. Neither is a personal identifier, and both are
# **caller-supplied free text** — `subagent_type` is whatever string the model
# passes on a spawn, not a value from a fixed list. The comment here claimed the
# opposite for as long as it existed, and that claim is why nothing sanitized the
# field; see the `clean` call below.
# `.skill` shares this column with the two agent-type keys because they answer
# the same question — which *kind* of thing this call was, for the tools that
# have a kind. The tool name in field three says which reading applies, so a
# skill named `critic` and an agent typed `critic` are never confused. An eighth
# field instead would have changed the record format for every reader of a log
# already holding thousands of lines, to carry a value that is never present at
# the same time as its neighbour.
agent="$(jq -r '.tool_input.subagent_type // .tool_input.agentType // .tool_input.skill // "-"' <<<"$input" 2>/dev/null || true)"
# The class a named spawn registers under, read before `clean` below: stripped,
# `x:audi<TAB>tor` would register an auditor the type test refuses.
case "$agent" in auditor|*:auditor) class=auditor ;; *) class=other ;; esac
# Whether a name was given, never the name itself.
named=no
[ -z "$(jq -r '.tool_input.name // empty' <<<"$input" 2>/dev/null || true)" ] || named=yes
fi

# `|| true` on both hashing lines in `sha`, because the claim above is that every
# failure path here exits 0 and these were the two that did not: under `set -e` a
# hashing tool that fails takes the hook down with it. Nothing blocks either way
# — the harness treats a non-zero hook as a non-blocking error — but a recorder
# that exits non-zero is a recorder that shows up in logs as broken.
fp="$(sha "$session" | cut -c1-8)"
[ -n "${fp:-}" ] || fp=nohash

# One call must be one line, and two of these fields are supplied by the caller
# rather than by the harness. A newline inside `subagent_type` used to end the
# record early and start a second one: a single Agent spawn wrote two lines, the
# second a complete forgery with a chosen timestamp, a chosen fingerprint and a
# chosen tool name. This log exists because a session that ignores its own
# instructions cannot be trusted to report that it did — so a session that can
# also write whatever it likes into the record leaves nothing behind worth
# reading.
#
# Tabs matter for the same reason, one field over instead of one line down, and
# control characters because the text form of `tools/report.sh` prints tool names
# straight to a terminal.
clean() { LC_ALL=C tr -d '\000-\037\177' <<<"$1"; }
tool="$(clean "$tool")"
agent="$(clean "$agent")"
fp="$(clean "$fp")"
use_id="$(clean "$use_id")"

printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
  "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$fp" "$tool" "${agent:--}" "$named" \
  "$event" "${use_id:--}" >> "$log" 2>/dev/null || exit 0

# Trimming is checked by size rather than by counting lines: this runs on every
# tool call, and `wc -l` on a file that only grows is the kind of cost that is
# invisible until the file is large. `stat` is one syscall.
max="${ORRERY_CALL_LOG_MAX:-262144}"
trim() { # $1 = the file
  local size tmp
  size="$(stat -f%z "$1" 2>/dev/null || stat -c%s "$1" 2>/dev/null || echo 0)"
  [ "$size" -gt "$max" ] 2>/dev/null || return 0
  # By bytes, not by a line count. Keeping "the last N lines" does not shrink a
  # file whose lines are long — the first version kept 2000 of them and left a
  # file of 401 unchanged, which the test caught. Halving is what makes the trim
  # amortised: it happens once every max/2 bytes rather than on every call from
  # the moment the cap is first crossed.
  tmp="$1.trim.$$"
  # The newer half is kept by whole lines, and the newest 200 verdict rows of the
  # older half go in front of it: the pull-request gate reads verdicts, and a
  # busy session fills the cap in a few hours while a pod waits overnight for the
  # owner to read it. The verdicts that still age out refuse, never pass.
  if LC_ALL=C awk -F'\t' -v cut="$((size - max / 2))" '{ at += length($0) + 1 }
       at <= cut { if ($6 == "pass" || $6 == "fail" || $6 == "unread") v[++n] = $0; next }
       !kept++ { for (i = n > 200 ? n - 199 : 1; i <= n; i++) print v[i] }
       { print }' "$1" > "$tmp" 2>/dev/null; then
    mv "$tmp" "$1" 2>/dev/null || rm -f "$tmp" 2>/dev/null || true
  else
    rm -f "$tmp" 2>/dev/null || true
  fi
}
trim "$log"

# A named spawn that ran: its id's hash and its class, which the verdict reader
# above looks up. Never on `call`, whose spawn may not run; no id, no row.
if [ "$event" = ran ] && [ "$tool" = Agent ] && [ "$named" = yes ]; then
  aid="$(jq -r '(.tool_response | objects | .agentId) // empty' <<<"$input" 2>/dev/null || true)"
  h=""; [ -z "$aid" ] || h="$(sha "$aid")"
  [ -z "$h" ] || printf '%s\t%s\t%s\t%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$fp" "$h" "$class" >> "$reg" 2>/dev/null || exit 0
  trim "$reg"
fi

exit 0
