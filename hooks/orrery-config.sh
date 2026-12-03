#!/usr/bin/env bash
# Where Orrery's own state lives, and what the project declared. Sourced, never
# run: the hooks and scripts that need a path or a setting call these functions,
# so there is one answer to each question instead of one per caller.
#
#   .orrery/config.json   committed; every setting the project declares
#   .orrery/local/        per machine, never committed; written only by hooks
#   .orrery/work/<work>/  what a piece of work generates; kept out of git unless
#                         the project commits its records (orrery_records_committed)
#
# Orrery keeps nothing of its own in a folder that is not its own, and never
# edits the user's `.gitignore` — `local/` carries its own, and `work/` is
# ignored through the repository's `info/exclude`.
#
# Two roots, on purpose. `config.json` and `work/` are read from the toplevel of
# the tree the session stands in, so a branch that changes the config is
# exercised in its own worktree. `local/` belongs to the clone, so it is read
# from the main checkout, found through the common git directory — a session
# launched in the main checkout and working in a worktree, and one launched in
# the worktree itself, then reach the same log.
#
# Reading fails open: a missing or malformed config is the defaults. A session
# is never blocked by a settings file. Whether that silence is acceptable is the
# caller's question — the loader warns about it, see `orrery_config_problem`.

# The main checkout of the repository containing $1 (default: the current
# directory). Empty outside a repository.
orrery_main() {
  local both common top
  # One process for both answers. rev-parse prints them in order and stops at the
  # first it cannot give, so inside a `.git` directory, where there is no
  # toplevel, the common directory still arrives; its status is not the answer.
  both="$(git -C "${1:-.}" rev-parse --path-format=absolute --git-common-dir --show-toplevel 2>/dev/null)" || :
  common="${both%%$'\n'*}"; top=""
  [ "$common" = "$both" ] || top="${both#*$'\n'}"
  case "$common" in
    "")     return 0 ;;
    */.git) printf '%s' "${common%/.git}" ;;
    *)      printf '%s' "$top" ;;
  esac
}

# The toplevel of the tree $1 stands in — a worktree's own root, not the main
# checkout's. Empty outside a repository.
orrery_toplevel() {
  git -C "${1:-.}" rev-parse --show-toplevel 2>/dev/null || true
}

# The config file for the tree $1 stands in.
orrery_config_file() {
  local top; top="$(orrery_toplevel "${1:-.}")"
  # Returns 0 either way: a caller under `set -e` that assigns this outside a
  # repository must get an empty answer, not an exit. The loader was killed
  # that way once, silently, before it had printed the canon.
  [ -n "$top" ] || return 0
  printf '%s/.orrery/config.json' "$top"
}

# This machine's settings, shared by every worktree of the clone. Under `local/`,
# so ignored by construction — for a project that keeps its settings out of the
# repository. Resolution only: reading never creates the directory.
orrery_config_local_file() {
  local main; main="$(orrery_main "${1:-.}")"
  [ -n "$main" ] || return 0
  printf '%s/.orrery/local/config.json' "$main"
}

# Whether file $1 is exactly one JSON object. Slurped, because `{} {}` is two
# documents that each pass `type == "object"` and then reach a caller as two lines.
orrery_config_valid() { jq -e -s 'length == 1 and (.[0] | type) == "object"' "$1" >/dev/null 2>&1; }

# One file as a JSON object: `{}` when absent, empty, or not exactly one object.
orrery_config_obj() {
  local o=""
  [ -n "$1" ] && [ -r "$1" ] && o="$(jq -c -s 'if length == 1 and (.[0] | type) == "object" then .[0] else {} end' "$1" 2>/dev/null)"
  [ -n "$o" ] || o='{}'
  printf '%s' "$o"
}

# The settings in force: every key the committed file declares, and the local
# file's only where the committed one is silent. A file outside review never
# overrides one inside it; in a project with no committed file the local one is
# all there is, and the loader shows its gate keys to the person instead.
orrery_config_json() {
  jq -c -n --argjson c "$(orrery_config_obj "$(orrery_config_file "${1:-.}")")" \
    --argjson l "$(orrery_config_obj "$(orrery_config_local_file "${1:-.}")")" '$l + $c'
}

# orrery_config <key> [default] [dir] — the declared value, or the default.
# A string prints as itself; anything else as compact JSON.
orrery_config() {
  local v
  v="$(jq -r --arg k "$1" 'if (.[$k] | type) == "string" then .[$k] elif has($k) then (.[$k] | tojson) else empty end' \
    <<<"$(orrery_config_json "${3:-.}")" 2>/dev/null)" || v=""
  printf '%s' "${v:-${2:-}}"
}

# orrery_config_source <key> [dir] — `committed`, `local` or `default`.
orrery_config_source() {
  if jq -e --arg k "$1" 'has($k)' <<<"$(orrery_config_obj "$(orrery_config_file "${2:-.}")")" >/dev/null 2>&1; then
    printf committed
  elif jq -e --arg k "$1" 'has($k)' <<<"$(orrery_config_obj "$(orrery_config_local_file "${2:-.}")")" >/dev/null 2>&1; then
    printf local
  else
    printf default
  fi
}

# `none` unless the project declared a tracker. Every tracker-dependent
# behaviour asks this and nothing else, so the adapter interface has one place
# to replace.
orrery_tracker() {
  local t; t="$(orrery_config tracker none "${1:-.}")"
  case "$t" in github) printf github ;; *) printf none ;; esac
}

# `github` when the origin's host contains "github": github.com, an Enterprise
# github.example.com, mygithub.example — a substring, not a suffix. The host only:
# a whole-URL grep missed Enterprise hosts, and widened took gitlab.com:x/github-x.
orrery_code_host() {
  local u; u="$(git -C "${1:-.}" remote get-url origin 2>/dev/null)" || u=""
  u="${u#*://}"; u="${u%%/*}"; u="${u##*@}"; u="${u%%:*}"
  case "$u" in *[Gg][Ii][Tt][Hh][Uu][Bb]*) printf github ;; *) printf none ;; esac
}

# Why the config would not be read as written, or nothing when it is fine — the
# first of: `malformed`, `malformed-local`, `malformed-both`; `unknown-tracker`, a
# declared one that reads as none (`""` too), once shown to the model as live;
# `tracker-without-host`, `github` with no GitHub origin, where no pull-request
# or first-push gate fires; `missing`, only where the project is plainly on
# GitHub, has no committed file — one that leaves the tracker out has decided —
# and no tracker locally: a local file setting only the language must not hide it.
orrery_config_problem() {
  local f l c=ok lo=ok t
  f="$(orrery_config_file "${1:-.}")"; l="$(orrery_config_local_file "${1:-.}")"
  [ -n "$f" ] || return 0
  [ ! -e "$f" ] || orrery_config_valid "$f" || c=bad
  [ ! -e "$l" ] || orrery_config_valid "$l" || lo=bad
  case "$c/$lo" in
    bad/bad) printf malformed-both ;;
    bad/ok)  printf malformed ;;
    ok/bad)  printf malformed-local ;;
    *) t="$(orrery_config tracker "" "${1:-.}")"  # empty: undeclared, or declared ""
       [ -n "$t" ] || [ "$(orrery_config_source tracker "${1:-.}")" = default ] || t='""'
       case "$t" in
         github) [ "$(orrery_code_host "${1:-.}")" = github ] || printf tracker-without-host ;;
         "") if [ ! -e "$f" ] && [ "$(orrery_code_host "${1:-.}")" = github ]; then printf missing; fi ;;
         none) ;;
         *) printf unknown-tracker ;;
       esac ;;
  esac
  return 0
}

# The name of the work the tree $1 stands in: the worktree's directory name, or
# on the main checkout the branch. No date: a record written one day would not
# be found under the next day's name. `/` in a branch name would make a nested
# directory, so it is replaced.
#
# One exception, narrow on purpose: a worktree the harness made for an isolated
# agent is `agent-<id>` on branch `worktree-agent-<id>`, and an agent that then
# creates its own task branch there works for that task. So in a linked tree
# named `agent-*` whose HEAD is a branch other than `worktree-<its name>`, the
# work is that branch — its progress, its record and the PR gate's lookup all
# land under the task, not under an `agent-*` work nobody closes. Every other
# tree keeps its directory name: an owner's `<name>` on `worktree-<name>`, an
# `agent-*` still on its harness branch, and one with a detached HEAD.
orrery_work() {
  local top main branch
  top="$(orrery_toplevel "${1:-.}")"; main="$(orrery_main "${1:-.}")"
  [ -n "$top" ] || return 0
  if [ "$top" != "$main" ]; then
    branch=""
    case "${top##*/}" in
      agent-*) branch="$(git -C "$top" symbolic-ref --short -q HEAD 2>/dev/null || :)" ;;
    esac
    case "$branch" in
      ""|"worktree-${top##*/}") printf '%s' "$(basename "$top")" ;;
      *) printf '%s' "${branch//\//-}" ;;
    esac
  else
    branch="$(git -C "$top" symbolic-ref --short -q HEAD 2>/dev/null || printf detached)"
    printf '%s' "${branch//\//-}"
  fi
}

# When branch $1 began, from its first reflog entry, as UTC `YYYY-MM-DDTHH:MM:SSZ`
# — the call log's spelling, so the two compare as strings. Nothing when the
# reflog holds none (expired after 90 days by default, or never kept).
orrery_born() {
  TZ=UTC0 git -C "${2:-.}" reflog show --date=format-local:%Y-%m-%dT%H:%M:%SZ \
    --format=%gd "refs/heads/$1" -- 2>/dev/null | tail -1 | sed -n 's/.*@{\(.*\)}$/\1/p' || true
}

# The per-machine directory, created with its own `.gitignore` before anything
# is written into it, so nothing there can reach a commit. Prints the path.
# Returns 1 outside a repository: a hook calling it under `set -e` writes
# `d="$(orrery_local_ensure)" || exit 0`, or it dies the way the loader once did.
# Needs git 2.31 or later (`--path-format`); older git reads every root as
# "not a repository".
orrery_local_ensure() {
  local main d
  main="$(orrery_main "${1:-.}")"
  [ -n "$main" ] || return 1
  d="$main/.orrery/local"
  mkdir -p "$d" 2>/dev/null || return 1
  [ -f "$d/.gitignore" ] || printf '*\n' > "$d/.gitignore" 2>/dev/null || return 1
  printf '%s' "$d"
}

# orrery_local_file <name> <old> [dir] — the path of a per-machine file, ensured.
# The first time it is asked for, the file it replaces is copied in, once, and
# left where it was: 0.31 still reads the old one, so a rollback loses only the
# rows written since. <old> is relative to the main checkout unless absolute.
# Returns 1 where orrery_local_ensure does.
orrery_local_file() {
  local d old
  d="$(orrery_local_ensure "${3:-.}")" || return 1
  if [ ! -e "$d/$1" ] && [ -n "$2" ]; then
    case "$2" in /*) old="$2" ;; *) old="$(orrery_main "${3:-.}")/$2" ;; esac
    if [ -f "$old" ]; then cp "$old" "$d/$1" 2>/dev/null || true
    elif [ -d "$old" ]; then cp -R "$old" "$d/$1" 2>/dev/null || true; fi
  fi
  printf '%s/%s' "$d" "$1"
}

# orrery_marker <name> [dir] — the path of a once-per-session marker, in
# `local/sessions/`. One file per session would only grow, so asking for a
# marker that does not exist yet removes those older than a week. Outside a
# repository it falls back to $TMPDIR: there is no `.orrery/` to keep it in, and
# without a marker a hook that fires before every tool call repeats itself.
orrery_marker() {
  local d
  if d="$(orrery_local_ensure "${2:-.}")" && mkdir -p "$d/sessions" 2>/dev/null; then
    [ -e "$d/sessions/$1" ] || find "$d/sessions" -type f -mtime +7 -delete 2>/dev/null || true
    printf '%s/sessions/%s' "$d" "$1"
  else
    printf '%s/orrery-%s' "${TMPDIR:-/tmp}" "$1"
  fi
}

# Where a reader finds a per-machine file without creating anything: the new
# place once it exists, else the old one, else the new one. A host that has not
# yet run a session under this version still has its history where it was.
orrery_local_read() {
  local main new old
  main="$(orrery_main "${3:-.}")"
  [ -n "$main" ] || return 0
  new="$main/.orrery/local/$1"
  case "$2" in /*) old="$2" ;; *) old="$main/$2" ;; esac
  if [ ! -e "$new" ] && [ -n "$2" ] && [ -e "$old" ]; then printf '%s' "$old"; else printf '%s' "$new"; fi
}

# orrery_work_archive <dir> — where the tree $1 stands in ignores `.orrery/work/`,
# copy its records into the main checkout's `.orrery/local/work/`, so they outlive
# `git worktree remove`: an ignored file is in no branch. Records stay written in
# the tree, where a sandboxed session can write them; this runs from a hook, which
# can reach the main checkout. Each work lands in `<work>@<when its branch began>`
# — a reused name is a new copy, never the old one's — or, with no reflog entry,
# `<work>@<its first own commit>`, or `<work>` alone. Copied over, never replaced:
# a record deleted or half-written in the tree takes nothing from the copy.
# `debt/` merges per file. The main checkout and committed records need nothing.
orrery_work_archive() {
  local top main base key d n dst
  top="$(orrery_toplevel "$1")"; main="$(orrery_main "$1")"
  [ -n "$top" ] && [ "$top" != "$main" ] && [ -d "$top/.orrery/work" ] || return 0
  git -C "$top" check-ignore -q .orrery/work/x 2>/dev/null || return 0
  key="$(orrery_born "$(git -C "$top" symbolic-ref --short -q HEAD 2>/dev/null)" "$top")"
  key="${key//[-:]/}"
  if [ -z "$key" ]; then
    base="$(git -C "$top" rev-parse -q --verify refs/remotes/origin/HEAD 2>/dev/null \
      || git -C "$top" rev-parse -q --verify main 2>/dev/null || true)"
    [ -z "$base" ] || key="$(git -C "$top" rev-list --reverse "$base..HEAD" 2>/dev/null | head -1 | cut -c1-12)"
  fi
  d="$(orrery_local_ensure "$top")" || return 0
  for n in "$top"/.orrery/work/*/; do
    [ -d "$n" ] || continue
    n="$(basename "$n")"
    if [ "$n" = debt ]; then dst="$d/work/debt"; else dst="$d/work/$n${key:+@$key}"; fi
    mkdir -p "$dst" && cp -R "$top/.orrery/work/$n/." "$dst/" 2>/dev/null || true
  done
  return 0
}

# orrery_records_committed [dir] — whether this project keeps its work records
# in git. `"records": "committed"` says yes and `"local"` says no. Undeclared,
# or declared as anything else, the repository's own history answers: yes only
# where it already tracks a file under `.orrery/work/` — in this tree or in the
# main checkout, so a worktree on an orphan branch does not answer for the
# clone — because a project that commits its records chose that before the
# setting existed, and an update must take nothing from it.
orrery_records_committed() {
  local top main
  case "$(orrery_config records "" "${1:-.}")" in committed) return 0 ;; local) return 1 ;; esac
  top="$(orrery_toplevel "${1:-.}")"; main="$(orrery_main "${1:-.}")"
  [ -n "$top" ] || return 1
  [ -n "$(git -C "$top" ls-files -- .orrery/work 2>/dev/null | head -1)" ] \
    || { [ "$main" != "$top" ] && [ -n "$(git -C "$main" ls-files -- .orrery/work 2>/dev/null | head -1)" ]; }
}

# orrery_records_ignore [dir] — keep git's view of the records in step with the
# project's answer, through one line Orrery owns: `/.orrery/work/` in the
# repository's own `info/exclude`, which no commit carries and every worktree
# reads. Never the project's `.gitignore`.
#
#   not committed   the line is appended, once; nothing where something ignores
#                   the records already
#   committed       that line is removed: a project that was local and then
#                   declared `"records": "committed"` would otherwise have
#                   `git add` refuse the records it was just told to commit.
#
# What is removed is every line whose bytes are exactly `/.orrery/work/`. Every
# other line is kept byte for byte and in order — comments, blank lines, trailing
# ones too, and the same rule spelled any other way: with a carriage return,
# with spaces, without the leading slash. One thing changes besides: a last line
# that had no newline gains one. The result is written beside the file and
# renamed over it, never truncated in place, and only when it holds exactly the
# original's lines less the ones removed; a count that does not agree — a grep
# that printed nothing for a file with a NUL byte in it did this once — or a file
# that is not writable leaves everything as it was.
#
# The file is the clone's and the answer is the tree's, so trees can disagree —
# one worktree declares `committed` on an unmerged branch, or force-adds its
# first record, while the others are still local. Then the line follows the tree
# that touched its records last: written from a local one, removed from a
# committing one. A record already tracked stays tracked either way; a new one
# in the committing tree needs `git add -f` until that tree writes a record
# again. So no caller reports from the setting alone: `orrery_records_ignored`
# reads what git does. The disagreement ends when the branch merges.
#
# Silent and always 0: a sandboxed session may not reach that file, and the hook
# that runs after the write, outside the sandbox, calls this too.
orrery_records_ignore() {
  local top ex tmp total ours
  top="$(orrery_toplevel "${1:-.}")"; [ -n "$top" ] || return 0
  ex="$(git -C "$top" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)/info/exclude"
  if orrery_records_committed "$top"; then
    # `-a`: one NUL byte makes grep call the file binary and print no line of it.
    [ -w "$ex" ] && grep -aqxF '/.orrery/work/' "$ex" 2>/dev/null || return 0
    total="$(wc -l < "$ex" 2>/dev/null | tr -d ' ')"
    [ -z "$(tail -c 1 "$ex" 2>/dev/null)" ] || total=$((total + 1))
    ours="$(grep -acxF '/.orrery/work/' "$ex" 2>/dev/null)" || true
    tmp="$ex.orrery-$$"
    { grep -avxF '/.orrery/work/' "$ex" || true; } 2>/dev/null > "$tmp" || return 0
    if [ "$(wc -l < "$tmp" 2>/dev/null | tr -d ' ')" = "$((total - ours))" ]; then
      mv -f "$tmp" "$ex" 2>/dev/null || rm -f "$tmp" 2>/dev/null || true
    else
      rm -f "$tmp" 2>/dev/null || true
    fi
    return 0
  fi
  ! orrery_records_ignored "$top" || return 0
  mkdir -p "$(dirname "$ex")" 2>/dev/null || return 0
  # A last line with no newline would swallow the one appended after it.
  { [ ! -s "$ex" ] || [ -z "$(tail -c 1 "$ex" 2>/dev/null)" ] || echo; printf '/.orrery/work/\n'; } 2>/dev/null >> "$ex" || true
  return 0
}

# orrery_records_ignored [dir] — whether git ignores a record written in the tree
# $1 stands in, by any rule: Orrery's line, the project's `.gitignore`, a global
# excludes file. What git does, not what the settings say.
orrery_records_ignored() {
  git -C "${1:-.}" check-ignore -q .orrery/work/x 2>/dev/null
}

# orrery_guards_strict [dir] — whether the guards may refuse a call made in $1.
# They refuse only where the project asked for it: `"guards": "strict"` in its
# settings. Anywhere else they pass every call through and say nothing: a tool
# that stops ordinary work is uninstalled, and then it guards nothing.
# `ORRERY_GUARDS` (strict or off) overrides every file, for a suite and for one
# shell.
#
# Two trees, and strict if either says so: the one $1 stands in, and the one the
# session was launched in, `CLAUDE_PROJECT_DIR`. A call's directory alone would
# let a strict project's session step out of the setting — into a nested
# repository with no settings, a worktree on a branch older than the line, or an
# added directory — and every guard would pass the call. Decided here, so no
# caller has a reading of its own.
orrery_guards_strict() {
  case "${ORRERY_GUARDS:-}" in strict) return 0 ;; off) return 1 ;; esac
  orrery_guards_strict_in "${1:-.}" && return 0
  [ -n "${CLAUDE_PROJECT_DIR:-}" ] && [ -d "$CLAUDE_PROJECT_DIR" ] && orrery_guards_strict_in "$CLAUDE_PROJECT_DIR"
}

# orrery_guards_strict_in <dir> — the settings of the one tree $1 stands in: no
# override and no second tree. Callers ask orrery_guards_strict.
#
# Two readings, and strict if either says so. The settings as every other
# caller reads them — jq, the committed file and this machine's merged — are
# trusted for "not strict" only where each of the two files is absent or exactly
# one JSON object. Wherever that reading is unavailable or would see `{}` — no
# jq, no repository, a file that does not parse — both files are found by path
# and read by grep, so strict fails closed instead of going quiet, whichever
# file declared it. The grep reading keeps the merge's order — a committed file
# that names `guards` at all answers, and the local one is asked only where it
# does not — and is cruder: the key and its value on one line and at any depth,
# and outside a repository only the settings beside the directory it was given.
orrery_guards_strict_in() {
  local d="${1:-.}" f l re='"guards"[[:space:]]*:[[:space:]]*"strict"'
  f="$(orrery_config_file "$d")"; l="$(orrery_config_local_file "$d")"
  if command -v jq >/dev/null 2>&1 && [ -n "$f" ]; then
    [ "$(orrery_config guards off "$d")" != strict ] || return 0
    if { [ ! -f "$f" ] || orrery_config_valid "$f"; } && { [ ! -f "$l" ] || orrery_config_valid "$l"; }; then return 1; fi
  fi
  [ -n "$f" ] || { f="$d/.orrery/config.json"; l="$d/.orrery/local/config.json"; }
  if [ -f "$f" ]; then
    ! grep -Eq "$re" "$f" || return 0
    ! grep -Eq '"guards"[[:space:]]*:' "$f" || return 1
  fi
  [ -f "$l" ] && grep -Eq "$re" "$l"
}
