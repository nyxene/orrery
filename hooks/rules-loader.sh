#!/usr/bin/env bash
# PreToolUse hook. Puts the rules of a scope into context the first time a
# session touches that scope.
#
# Almost every rule had no reader at the moment it applied. `rules/`
# never self-loaded; only `learn` and `sharpen` opened the directory, and both do
# so to *write*. Five more were cited by path from a skill. So a rule filed after
# a real incident sat in a directory nobody read while the incident repeated —
# which is what happened with the rule about named agents losing their reports:
# cited by four skills, and still broken twice by an author who had it open. That
# rule no longer exists — a guard enforces it now, which is the better ending.
#
# What loads is the rule sentence and what it cost, not the file. A whole scope
# is 2-4x the size of CANON.md and would be paid on every session that edits a
# file; the frontmatter is a few hundred words and carries the part that makes a
# rule evidence rather than preference. The header says once where the full text
# is — the plugin's own directory for the scope, as an absolute path, because a
# path relative to the plugin names nothing in the project the session runs in —
# and each line ends with its file's name. It states the place and does not tell
# the session to go and read it.
#
# Once per scope per session. This fires before every tool call, so re-emitting
# would bury the session in its own rules within a dozen calls.
#
# There is deliberately no `domain` scope. A rule about a host project's subject
# matter is that project's, not this library's — `rules/` holds only what is true
# of any project it installs into.
set -euo pipefail
# A loader cannot deny, and a hook that exits 2 refuses the call it ran before.
# So no failure below ends this with a blocking status: it exits 0. A signal
# still ends it with the signal's status.
#
# `taken` is the scope marker this call created, until its rules have reached
# the session. A call that dies holding it gives it back, so the next call tries
# again — once: the first failure leaves `<marker>.failed`, and a second keeps
# the marker and stays quiet, so a failure that will not go away is not retried
# before every call of the session — and says so once, in a fixed string that
# needs no jq. Only the call that created a marker ever removes it.
taken=""
give_back() {
  [ -n "$taken" ] || return 0
  if ( set -C; : > "$taken.failed" ) 2>/dev/null; then
    rm -f "$taken"
  else
    printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","additionalContext":"WARNING: the rules of a scope this session entered failed to load twice and will not be tried again in this session, so they will not reach you as you work."}}\n'
  fi
  taken=""
}
trap 'give_back; exit 0' EXIT

input="$(cat)"

# The root is printed, so it is made absolute first — the fallback is a path
# relative to this script, which names nothing from the session's directory.
# This file's directory by the shell, not `dirname`: a program before every call.
here="${0%/*}"
case "$0" in */*) [ -n "$here" ] || here=/ ;; *) here=. ;; esac
root="${CLAUDE_PLUGIN_ROOT:-$here/..}"
root="$(CDPATH='' cd -- "$root" 2>/dev/null && pwd -P)" || root="${CLAUDE_PLUGIN_ROOT:-$here/..}"
# shellcheck source=hooks/orrery-config.sh
. "$here/orrery-config.sh"
# What the payload says, in one jq where four took a program each, before every
# tool call: each value as `jq -r` printed it into `$(…)`, without its NUL bytes
# and trailing newlines, a non-string as compact JSON; a command only from a
# `tool_input` that is an object; all of them empty unless the input is one JSON
# object. The tree the call runs in is the launch directory when the payload has
# none; the markers live in its `.orrery/local/`.
cwd="" tool="" session="" cmd=""
eval "$(jq -rs 'def v: if type == "string" then . else tojson end | explode | map(select(. != 0)) | . as $e
    | ((first(range(length - 1; -1; -1) | select($e[.] != 10))) // -1) as $i | $e[0:$i + 1] | implode;
  if length == 1 and (.[0] | type) == "object" then .[0]
    | @sh "cwd=\(.cwd // "" | v) tool=\(.tool_name // "" | v) session=\(.session_id // "nosession" | v) cmd=\((.tool_input | objects | .command) // "" | v)"
  else empty end' <<<"$input" 2>/dev/null)" 2>/dev/null || true
[ -n "$cwd" ] && [ -d "$cwd" ] || cwd="${CLAUDE_PROJECT_DIR:-$PWD}"

# A loader cannot deny. Without jq it says so once, then stays quiet rather than
# repeating itself before every tool call for the rest of the session. The
# message is a fixed string and names no path: nothing here can escape one into
# JSON.
if ! command -v jq >/dev/null 2>&1; then
  marker="$(orrery_marker rules-nojq "$cwd")"
  mkdir -p "$(dirname "$marker")" 2>/dev/null || exit 0
  ( set -C; : > "$marker" ) 2>/dev/null || exit 0
  printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","additionalContext":"WARNING: the rules loader needs jq and cannot find it, so the rules earned in this project will not reach you as you work until jq is installed."}}\n'
  exit 0
fi

# Which scope this tool call is about to enter. A tool with no scope is most
# tool calls, and they cost nothing here.
case "$tool" in
  Agent|Task) scope=agents ;;
  Edit|Write|NotebookEdit) scope=craft ;;
  Bash)
    case " $cmd " in
      # The process rules — consent, fix it now — ride `gh`, and a project with no
      # tracker types no `gh`: there the push is the outward act. The first push
      # of a session loads them; after that a push is a git command like any other.
      *" git push"*)
        scope=process; orrery_at "$cwd"
        [ ! -e "$(orrery_marker "rules-$session-process" "$cwd")" ] || scope=git ;;
      *" git "*|" git "*|"git "*) scope=git ;;
      *" gh "*|"gh "*) scope=process ;;
      # The tracker seam files and notes in `gh`'s place, by whatever path a skill
      # types it; its `list` and `labels` only read, and enter nothing.
      *tracker.sh*)
        re="tracker\\.sh[\"']?[[:space:]]+(-C[[:space:]]+(\"[^\"]*\"|'[^']*'|[^[:space:]]+)[[:space:]]+)?(file|note)([[:space:]]|\$)"
        [[ $cmd =~ $re ]] || exit 0
        scope=process ;;
      *) exit 0 ;;
    esac
    ;;
  *) exit 0 ;;
esac

# Two layers, same weight: the rules the plugin ships, then the host project's
# own local rules — the lessons `learn` filed in this repository. A shipped law
# and a local one differ only in where they were earned.
plugin_dir="$root/rules/$scope"
local_dir="${CLAUDE_PROJECT_DIR:-$PWD}/.claude/rules/$scope"
[ -d "$plugin_dir" ] || [ -d "$local_dir" ] || exit 0
# Where the header says the full text is: the plugin's directory when there is
# one. A local rule's line carries its own path from the project's root, so with
# no plugin directory the header names none. A directory goes into the session's
# context, so one whose path holds a control character is not printed at all: a
# newline in it would end the sentence and start a line that reads as a rule
# nobody filed.
shown() { case "$1" in *[[:cntrl:]]*) return 1 ;; esac; }
where="each line's file"
if [ -d "$plugin_dir" ] && shown "$plugin_dir"; then
  where="$where, in $plugin_dir/ unless it gives a path"
fi

# The repository's roots and its declared tracker, read once for the marker and
# the rules below: one git and one jq, where each question took its own.
orrery_at "$cwd"

# Taken atomically: of several calls made side by side exactly one creates the
# marker, and the others leave quietly. Testing for it and then writing it let
# each of them emit the scope.
marker="$(orrery_marker "rules-$session-$scope" "$cwd")"
[ -d "${marker%/*}" ] || mkdir -p "${marker%/*}" 2>/dev/null || exit 0
( set -C; : > "$marker" ) 2>/dev/null || exit 0
taken="$marker"

# `rule:` is the one-sentence form of the rule; `evidence:` (or a local rule's
# `cost:`) is what filing it was paid for. Single-line frontmatter values;
# anything else in the file is left where it is. A rule carrying `tracker: github`
# is about issues and pull requests, and loads only where the project declared
# that tracker — telling a project with no tracker that every merge needs an issue
# asks the impossible.
tracker="$(orrery_tracker "$cwd")"

# Bytes, not characters: under a UTF-8 locale one invalid byte in a rule file
# kills awk, and with it went the whole scope and the call. In the C locale
# every byte passes through, valid multibyte text included — so the no-break
# space a UTF-8 `[[:space:]]` used to strip after the key is named by its bytes.
# A file awk cannot read at all is counted, said so below, and its neighbours
# load; a link that points nowhere is such a file, so it is not passed over.
# `host` is set by a rule of the project's own that was emitted, which is what
# the crowding warning asks about.
#
# One awk reads each directory, file by file as before: a program for each file
# was most of a loader's run. So what awk could not open is told apart first —
# anything but a readable file — and if awk fails all the same, every file it
# was given is counted. A directory, which macOS's awk and gawk read as an
# empty file, is passed over on every awk. Anything else that is not a regular
# file — a FIFO, a device, a link to one — is counted: read, a FIFO held the
# call, and a device was read as whatever it gave.
body="" n=0 skipped=0 host=""
for dir in "$plugin_dir" "$local_dir"; do
  [ -d "$dir" ] || continue
  if [ "$dir" = "$plugin_dir" ]; then label="" note=""; else label=".claude/rules/$scope/" note=" (this project)"; fi
  files=()
  for f in "$dir"/*.md; do
    [ -e "$f" ] || [ -L "$f" ] || continue
    [ ! -d "$f" ] || continue
    if [ -f "$f" ] && [ -r "$f" ]; then files+=("$f"); else skipped=$((skipped + 1)); fi
  done
  [ "${#files[@]}" -gt 0 ] || continue
  if one="$(LC_ALL=C awk -v label="$label" -v note="$note" -v tracker="$tracker" '
      function val(s) { sub(/^[a-z]+:([[:space:]]|\302\240)*/, "", s); gsub(/^"|"$/, "", s); return s }
      # A file`s line, once the next file starts or the input ends. Not `next` in
      # an END block: it is illegal there, and awk exits 2 rather than skipping
      # the file — which once emptied the entire scope, from both directories,
      # over one rule missing its `rule:` line.
      function emit() {
        if (r != "" && !skip) {
          ev = (e != "" ? e : (c != "" ? c : "not recorded"))
          printf "- %s\n  evidence: %s · %s\n", r, ev, label path note; k++
        }
        fm = 0; r = ""; e = ""; c = ""; skip = 0; done = 0
      }
      FNR == 1 { if (path != "") emit(); path = FILENAME; sub(/.*\//, "", path) }
      done { next }
      /^---$/ { fm++; if (fm == 2) done = 1; next }
      fm == 1 && /^tracker:/  { skip = (val($0) != tracker) }
      fm == 1 && /^rule:/     { r = val($0) }
      fm == 1 && /^evidence:/ { e = val($0) }
      fm == 1 && /^cost:/     { c = val($0) }
      END { if (path != "") emit(); printf "\037%d", k }
    ' "${files[@]}" 2>/dev/null)"; then
    k="${one##*$'\037'}"; one="${one%$'\037'*}"
    [ "$k" -eq 0 ] || { body="$body$one"; n=$((n + k)); [ -z "$note" ] || host=1; }
  else
    skipped=$((skipped + ${#files[@]}))
  fi
done
body="${body%$'\n'}"

# Nothing to load and nothing unreadable is an answer: the marker stays.
[ -n "$body" ] || [ "$skipped" -gt 0 ] || { taken=""; exit 0; }

# A rule layer only ever grows: every incident files one and nothing retires
# one. Past a certain size the layer stops being read, which costs more than any
# single rule in it was worth — and nobody notices, because the failure is that
# a wall of text gets skimmed rather than that anything errors.
#
# The count is the trigger because a calendar is not one: "run a prune pass
# quarterly" is a reminder somebody has to hold, and this is the same failure
# the gates in this library exist to end. Ten is a threshold rather than a
# measurement; move it when a pass says the layer was fine at eleven.
#
# It warns and never blocks. A crowded scope is a maintenance signal, not a
# reason to refuse the call somebody is making right now.
#
# The directory it names is the one its reader can prune. The rules the plugin
# ships are under the limit on their own and an update overwrites them, so where
# the project has rules of its own for the scope, those are what crowd it and
# theirs is the directory named. Only a scope crowded by shipped rules alone
# names the plugin's.
if [ -n "$host" ]; then
  prune="$local_dir" own=" The rules the plugin ships are not this project's to delete."
else
  prune="$plugin_dir" own=""
fi
if shown "$prune"; then prune="\`$prune/\`"; else prune="this scope's directory"; fi
crowded=""
[ "$n" -le 10 ] || crowded="

**This scope is crowded — $n rules, and a layer nobody finishes reading is worse than no layer.** Run \`sharpen\`'s prune pass on $prune: each rule is kept, merged into a neighbour, absorbed into a gate that can enforce it, or retired because its incident cannot recur. Retirement is deletion, not an archive.$own"
# A file that could not be read is said, by count: dropped in silence, its rule
# is simply missing and nothing tells the session so.
[ "$skipped" -eq 0 ] || crowded="$crowded

**Rule files of this scope that could not be read, and so are not listed: $skipped.**"
# With no rule above it, the note follows the header's own blank line.
nl=$'\n'; [ -n "$body" ] || crowded="${crowded#"$nl$nl"}"

# The rules reach jq on its input and not as an argument: an argument has a size
# limit, and a scope past it failed with "Argument list too long" on every call.
printf '%s' "$body" | jq -Rs --arg s "$scope" --arg w "$where" --arg c "$crowded" '{
  hookSpecificOutput: {
    hookEventName: "PreToolUse",
    additionalContext: (
      "Rules earned for `" + $s + "`, which this call enters — a rule you disagree with is a rule whose incident you have not read; full text: " + $w + ".\n\n"
      + . + $c
    )
  }
}' && taken=""
