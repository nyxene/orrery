#!/usr/bin/env bash
# SubagentStart and PostToolUse hook. A subagent's progress survives its death:
# it is told, at its start, to append what it has done to a file as it goes, and
# reminded when it has gone a while without writing.
#
# A subagent that dies — the connection drops, the battery ends, the tokens run
# out — takes everything it did not hand back with it. Its edits stay in the
# tree; what it had finished, what it had decided and what it was about to do
# were only in its context. The file is where those go while it still runs.
#
#   .orrery/work/<work>/progress/<agent>.md   in the subagent's tree, beside the
#                                             record and handoff; <work> is
#                                             `orrery_work`'s, so an isolated
#                                             agent's file follows the task
#                                             branch it creates
#   "progressEvery": <n>   in .orrery/config.json — tool calls without a write
#                          before the reminder; 20 by default, 0 for none
#
# It sits under `.orrery/work/`, so it is kept as the records are: on this
# machine by default, where `hooks/work-archive.sh` copies it to the main
# checkout like any other record, and in git only where the project commits its
# records. `skills/build/record.sh` removes the folder when the work closes.
#
# It does not read `"guards"`: the instruction and the reminder are addressed to
# a subagent and refuse nothing, so they are given in quiet mode as in strict.
#
# ## SubagentStart: the instruction, and the path
#
# Additional context, so it does not depend on whoever wrote the brief. The file
# is named by the agent's type and the harness's id for it; a brief that names
# its own file wins, and `build` names one per task so a resumed session can
# tell whose it is.
#
# Some agents are told nothing, and they are skipped **by name**: critic,
# architect, auditor and their namespaced forms, and the harness's Explore,
# Plan, claude-code-guide and statusline-setup. The reason is that they have no
# Write tool or nothing to resume, but a hook cannot see an agent's tools — so
# a read-only agent under another name is told to write a file it cannot, and
# the list below is where it is added. A named spawn carries its name, not its
# type, so a named critic passes the list; the instruction and the reminder
# therefore both say that an agent its brief or role makes read-only keeps no
# file and ignores them.
#
# An agent isolated in a worktree made for it starts in `agent-<id>` on the
# harness's branch, where the work is `agent-<id>`; a pod then creates its task
# branch, and from there `orrery_work` names the task. The start comes before
# that switch, so in such a tree the instruction names the `agent-*` path and
# says the file follows the branch the agent creates — or stays the file it
# already keeps. The reminder re-reads the work (below), so it names the task's
# path once there is one. Either way the instruction calls the file scratch —
# never committed, named in the report: under the task it sits beside the
# record, and `record.sh write` at landing is not `--final`, so `progress/`
# would ride into the commit with it; `build`'s reference has the lead read and
# remove it when it takes the agent's result.
#
# ## PostToolUse: the reminder
#
# One marker per subagent in the temp directory, written at its start: the count
# of its tool calls since it last wrote, the threshold, the path, and whether it
# was already reminded. A Write, Edit, NotebookEdit or Bash call that names a
# file under a work's `progress/` folder restarts the count; reaching the
# threshold says so once, until the next write. A write is recognised by the
# tool and the path the call names, not by the file's time: the brief may have
# named another file than the one given here. A Read restarts nothing; a Bash
# command that only reads its progress file still does — a late reminder, never
# a wrong refusal.
#
# The marker holds no content: two numbers, a flag, and a path this hook made.
#
# ## Cheap first
#
# This runs after every tool call of every session. A call made by the session
# itself carries no `agent_id`: it costs this shell and the one `cat` that reads
# the payload, and exits on a string match before anything else is started.
# `cat` and not the `read` builtin, which takes a pipe a byte at a time —
# measured on a 267 KB payload, 0.13 s against 0.02 s. A subagent's call adds
# one jq and one small file. No git, no config: the threshold was read once, at
# the subagent's start. The one exception is the call that gives the reminder,
# at most once per threshold: it re-reads the work's name from the call's tree
# (a few git calls), because an isolated agent may have created its task branch
# since it started, and saves the path it names. A subagent with no marker —
# one skipped by name, one outside a repository, the reminder switched off —
# costs the jq and stops.
#
# Fails open and silent: a reminder that cannot be given never stops a call.
input="$(cat 2>/dev/null)"
case "$input" in *'"agent_id"'*) ;; *) exit 0 ;; esac
command -v jq >/dev/null 2>&1 || exit 0

# One parse. The id and the type are caller-visible strings that become part of
# a file name, so everything outside a safe alphabet becomes `-`. `wrote` is
# whether the call names a progress file, never which or what it wrote.
fields="$(jq -r '
  def safe: tostring | gsub("[^A-Za-z0-9_-]"; "-");
  (.hook_event_name // ""),
  ((.agent_id // "") | if type == "string" then safe else "" end),
  ((.agent_type // "") | if type == "string" then . else "" end | gsub("[\n\r]"; "")),
  ((.cwd // "") | tostring | gsub("[\n\r]"; "")),
  ((.tool_name // "") as $t | (["Write", "Edit", "NotebookEdit", "Bash"] | index($t)) != null
    and ([.tool_input.file_path?, .tool_input.notebook_path?, .tool_input.command?]
      | map(strings) | any(test("\\.orrery/work/[^/]+/progress/"))))
' <<<"$input" 2>/dev/null)" || exit 0
{ IFS= read -r event; IFS= read -r id; IFS= read -r type; IFS= read -r cwd; IFS= read -r wrote; } <<<"$fields"
[ -n "$id" ] || exit 0
marker="${TMPDIR:-/tmp}/orrery-progress-$id"

save() { # $1 = count, $2 = threshold, $3 = path, $4 = reminded; fails where it cannot write
  # Grouped, so a temp directory that refuses the write is silent too: a
  # redirection on the command itself is opened before its own `2>` applies.
  { printf '%s\n%s\n%s\n%s\n' "$1" "$2" "$3" "$4" > "$marker.$$" && mv -f "$marker.$$" "$marker"; } 2>/dev/null && return 0
  rm -f "$marker.$$" 2>/dev/null
  return 1
}

case "$event" in
  SubagentStart)
    case "$type" in critic|architect|auditor|*:critic|*:architect|*:auditor|Explore|Plan|claude-code-guide|statusline-setup) exit 0 ;; esac
    here="$(cd "$(dirname "$0")" && pwd -P)"
    # shellcheck source=hooks/orrery-config.sh
    . "$here/orrery-config.sh"
    [ -n "$cwd" ] && [ -d "$cwd" ] || cwd="${CLAUDE_PROJECT_DIR:-$PWD}"
    top="$(orrery_toplevel "$cwd")"; work="$(orrery_work "$cwd")"
    [ -n "$top" ] && [ -n "$work" ] || exit 0
    name="$(LC_ALL=C tr -c 'A-Za-z0-9_-' '-' <<<"${type:-agent}" | sed 's/-*$//')"
    path="$top/.orrery/work/$work/progress/${name:-agent}-$id.md"
    # Anything that is not a whole number is the default: a setting that cannot
    # be read must not switch the reminder off.
    every="$(orrery_config progressEvery 20 "$cwd")"
    case "$every" in ''|*[!0-9]*) every=20 ;; esac
    # One marker per agent would only grow, so each start removes the week-old.
    find "${TMPDIR:-/tmp}" -maxdepth 1 -name 'orrery-progress-*' -type f -mtime +7 -delete 2>/dev/null
    # The reminder is promised only where its marker was saved: without one no
    # call of this subagent is counted, and a promise nothing keeps is worse
    # than none.
    remind=""
    if [ "$every" -gt 0 ] 2>/dev/null && save 0 "$every" "$path" 0; then
      remind=" A hook reminds you once you have made $every tool calls without writing it."
    fi
    # An isolated agent's tree still on the harness's branch: the work moves to
    # the branch the agent creates, so the instruction says so.
    follows=""
    if [ "$work" = "${top##*/}" ] && [ "$top" != "$(orrery_main "$cwd")" ]; then
      case "$work" in agent-*)
        follows=" In this tree the file follows your branch: once you create a branch of your own, it is $top/.orrery/work/<that branch, with / as ->/progress/${path##*/}; until then the path above — or the file you already keep." ;;
      esac
    fi
    jq -n --arg p "$path" --arg f "$follows" --arg r "$remind" '{hookSpecificOutput: {hookEventName: "SubagentStart",
      additionalContext: ("Keep a progress file, so that what you have done survives this session ending without warning — a dropped connection, a dead battery, spent tokens. After each finished step, append a few lines to " + $p + " (create it; if your brief names a progress file, use that one instead): what is done, the files touched, the decisions taken, and what is next." + $f + " Never a secret or a credential in it: write the shape, not the value. If you work in a worktree made for you alone, the file is scratch: never commit it, and name its path in your report, so whoever takes your result can read it and remove it. If your brief or role makes you read-only, keep no file and ignore this." + $r)}}' 2>/dev/null
    ;;
  PostToolUse)
    [ -f "$marker" ] || exit 0
    { IFS= read -r n; IFS= read -r every; IFS= read -r path; IFS= read -r reminded; } < "$marker" 2>/dev/null || exit 0
    case "$n" in ''|*[!0-9]*) exit 0 ;; esac
    case "$every" in ''|*[!0-9]*) exit 0 ;; esac
    if [ "$wrote" = true ]; then save 0 "$every" "$path" 0; exit 0; fi
    n=$((n + 1))
    if [ "$n" -ge "$every" ] && [ "$reminded" != 1 ]; then
      # Only here is the work read again: an isolated agent may have created
      # its task branch since it started. Only within the tree the path is in,
      # so a call made from another repository never moves it there.
      if [ -n "$cwd" ] && [ -d "$cwd" ]; then
        here="$(cd "$(dirname "$0")" && pwd -P)"
        # shellcheck source=hooks/orrery-config.sh
        . "$here/orrery-config.sh"
        top="$(orrery_toplevel "$cwd")"
        if [ -n "$top" ]; then
          case "$path" in
            "$top/.orrery/work/"*/progress/*)
              work="$(orrery_work "$cwd")"
              [ -z "$work" ] || path="$top/.orrery/work/$work/progress/${path##*/}" ;;
          esac
        fi
      fi
      save "$n" "$every" "$path" 1
      jq -n --arg n "$n" --arg p "$path" '{hookSpecificOutput: {hookEventName: "PostToolUse",
        additionalContext: ("You have made " + $n + " tool calls since you last wrote your progress file. Write it now, before the next step: append what is done, the files touched, the decisions taken, and what is next to " + $p + " — or to the progress file your brief named, or the one you already keep. Never a secret or a credential in it. If your brief or role makes you read-only, keep no file and ignore this.")}}' 2>/dev/null
    else
      save "$n" "$every" "$path" "${reminded:-0}"
    fi
    ;;
esac
exit 0
