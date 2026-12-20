#!/usr/bin/env bash
# PreToolUse hook for Bash, and the two commands that read what it keeps.
#
#   snapshot.sh                          the hook: a PreToolUse payload on stdin
#   snapshot.sh list [dir]               the snapshots of the tree dir is in
#   snapshot.sh restore <id> [--overwrite] [--to <dir>] [-- <path>...]
#
# Before a command that can delete files runs, this copies the working tree the
# command runs in — tracked files as they are on disk, and untracked files that
# nothing ignores — into a repository of its own outside that tree, so one
# command cannot destroy uncommitted work at once. It refuses nothing and asks
# nothing, and it prints nothing when it works. The threat is an honest mistake
# by someone typing a delete; a command that hides the verb is not caught.
#
# ## The store
#
# One bare repository for the machine, `~/.claude/orrery/snapshots.git`, mode
# 700; ORRERY_SNAPSHOT_DIR names another parent directory. It needs nothing from
# the project, not even to be found: a copy that has to read the project's `.git`
# dies with it, and a deleted worktree cannot say where its main checkout was. A
# snapshot is one parentless commit under `refs/snapshots/<tree-id>/<time>-<n>-<pid>`,
# and its message is the tree's absolute path, which is how `list` finds a tree
# whose directory is gone. `<tree-id>` is the last component of that path and a
# checksum of all of it, so `/p/my project` and `/p/my-project` never share one.
# The newest 50 are kept per tree; a tree whose directory is gone loses its
# snapshots once the newest is 30 days old.
#
# The store's `info/attributes` switches off every conversion, since it outranks
# each `.gitattributes`: what is kept is the bytes on disk, not git's idea of
# them. Secret-shaped names are left out by pathspec, which a project's `!` rule
# cannot undo. A project's own `info/exclude` is not read, so a file it alone
# ignores is copied.
#
# ## Cheap first
#
# This runs before every Bash call, so whether the command is delete-shaped is
# decided from `tool_input.command` alone, by the shell, with no program
# started. The value is cut out of the raw payload with a pattern; in it the
# escapes `\n` and `\t` separate words, so a second line's `rm` is a word; a
# payload whose value cannot be cut out is read whole. Nothing else is read: a
# description that mentions `rm` or a directory called `clean` must not fire.
#
# ## Bounded
#
# Everything the hook waits for is ended a limit after it began — 10 seconds,
# ORRERY_SNAPSHOT_LIMIT to change it — in a process group of its own, so nothing
# it started outlives it but git's own detached `gc`, which it starts and does
# not wait for. A run cut off keeps the objects it wrote; one large untracked
# file can make every run end that way, so three cut-offs in a row stop the
# attempts on that tree until the next session. A failed or cut-off snapshot is
# said once a session; success is silent. Exit 0 always.
export LC_ALL=C

if [ $# -eq 0 ]; then
  # The payload, read by the shell: `$(<file)` starts no program.
  { input="$(</dev/stdin)"; } 2>/dev/null
  # _raw <text> <key> — sets _v to the key's string value as it stands in the
  # JSON, escapes and all. The value ends at the first quote no backslash escapes.
  _raw() {
    local r="${1#*\""$2"\"}" lead q='^(([^"\\]|\\.)*)"'
    [ "$r" != "$1" ] || return 1
    lead="${r%%[!$' \t\r\n:']*}"; r="${r#"$lead"}"
    case "$lead" in *:*) ;; *) return 1 ;; esac
    case "$r" in \"*) r="${r#\"}" ;; *) return 1 ;; esac
    [[ $r =~ $q ]] || return 1
    _v="${BASH_REMATCH[1]}"
  }
  if _raw "${input#*\"tool_input\"}" command; then cmd="$_v"; else cmd="$input"; fi
  # A word is letters, digits and `_`; `\n` and `\t` as JSON writes them end one.
  b='(^|[^[:alnum:]_]|\\[nt])' e='([^[:alnum:]_]|$)'
  del="${b}(rm|rmdir|unlink|shred|trash|mv|clean|prune|purge|-delete|--delete)$e"
  gitw="${b}git$e" sub="${b}(reset|checkout|restore|switch|stash)$e"
  if [[ $cmd =~ $del ]]; then :
  elif [[ $cmd =~ $gitw ]] && [[ $cmd =~ $sub ]]; then :
  else exit 0
  fi
fi

here="${0%/*}"
case "$0" in */*) [ -n "$here" ] || here=/ ;; *) here=. ;; esac
store="${ORRERY_SNAPSHOT_DIR:-${HOME:+$HOME/.claude/orrery}}"
[ -z "$store" ] || store="${store%/}/snapshots.git"
limit="${ORRERY_SNAPSHOT_LIMIT:-10}"
case "$limit" in '' | *[!0-9.]* | .*) limit=10 ;; esac
# What would send git elsewhere, or sign the snapshots with someone's name.
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR GIT_OBJECT_DIRECTORY GIT_ALTERNATE_OBJECT_DIRECTORIES \
  GIT_NAMESPACE GIT_PREFIX GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_AUTHOR_DATE GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL \
  GIT_COMMITTER_DATE

# git on the store; _gitw adds the work tree _wt and the index _ix. A name is kept
# as the disk spells it, not recomposed; core.ignorecase stays as git init probed it.
_opts=(-c core.autocrlf=false -c core.fsmonitor=false -c core.safecrlf=false -c core.precomposeunicode=false)
_git() { GIT_DIR="$store" git "${_opts[@]}" "$@"; }
_gitw() { GIT_DIR="$store" GIT_WORK_TREE="$_wt" GIT_INDEX_FILE="$_ix" git "${_opts[@]}" "$@"; }

_sum() { local c; c="$(printf '%s' "$1" | cksum)"; printf '%s' "${c%% *}"; }
# _tid <path> [checksum] — the tree's id: its last component made safe for a ref.
_tid() {
  local n="${1##*/}"
  n="${n//[!A-Za-z0-9_-]/_}"; n="${n:0:100}"; [ -n "$n" ] || n=root
  printf '%s-%s' "$n" "${2:-$(_sum "$1")}"
}

# The names `hooks/permissions.json` denies for Read, kept out of every add.
_secrets() {
  local s
  names=(.env '.env.*' .envrc '*.pem' '*.key' '*.p12' '*.pfx' '*.jks' '*.keystore' .netrc .npmrc
         .git-credentials credentials.json id_rsa id_ecdsa id_ed25519) excl=() inside=""
  for s in "${names[@]}"; do excl+=(":(exclude,glob)**/$s"); done
}
# _kept <path> — whether a path the project tracks may be force-added: not a
# secret name, not in a store inside the tree. Decided here, not by pathspec: git
# adds nothing for one literal path given beside an exclude such as `**/.env`.
_kept() {
  local s
  for s in "${names[@]}"; do case "${1##*/}" in $s) return 1 ;; esac; done
  [ -z "$inside" ] || case "$1" in "$inside" | "$inside"/*) return 1 ;; esac
}

_init() {
  ( umask 077 && git init -q --bare --template= "$store" ) >/dev/null 2>&1 || return 1
  chmod 700 "$store" && mkdir -p "$store/info" || return 1
  printf '* -text -eol -filter -ident -working-tree-encoding -export-subst\n' > "$store/info/attributes"
}

# take <tree> <tree-id> <1 where the tree is a repository's toplevel> <1 to sweep>
# [1 to retire no snapshot] — 0 a new snapshot, 3 none needed: the tree is its
# newest snapshot's. $run names the copy of the index it builds in.
#
# Built in a copy of the tree's index kept in the store, so two runs at once
# never share one, and moved back on success; a reused pid meets no old lock.
# The first add takes the tracked files as on disk and the untracked files no
# `.gitignore` or global exclude ignores — to an empty index every file is
# untracked. The second takes the tracked files an ignore rule matches, by name:
# each `:(literal)`, so `x[1].txt` is not a pattern, and only when there is one,
# since exclude pathspecs alone mean the whole tree. Exit 1 from add has written
# the index: a nested repository with no commit cannot stop the rest.
# _drop — takes out of the copy $run what an ignore rule matches now, but what the
# forced add keeps: re-adding that would hash it again. Sets $dropped.
_drop() {
  local p fs=$'\n' gone=()
  for p in "${force[@]}"; do fs="$fs${p#:(literal)}"$'\n'; done
  while IFS= read -r -d '' p; do
    case "$fs" in *$'\n'"$p"$'\n'*) ;; *) gone+=("$p") ;; esac
  done < <(_gitw ls-files -ci --exclude-standard -z 2>/dev/null)
  dropped=${#gone[@]}
  [ "$dropped" -eq 0 ] || printf '%s\0' "${gone[@]}" | _gitw update-index -z --force-remove --stdin
}
take() {
  local idx="$store/index-$2" t refs newest stamp c seq p ps i=0 drop="" force=() dropped=0
  set +m
  cd "$1" || return 1
  if [ ! -f "$store/info/attributes" ] && ! _init; then
    # Another first run holds the new store's lock: it is ready once it has its attributes.
    for i in 1 2 3 4 5 6 7 8 9 10; do [ -f "$store/info/attributes" ] && break; sleep 0.2; done
    [ -f "$store/info/attributes" ] || _init || return 1
  fi
  # A store inside the tree it copies would copy itself, each snapshot holding the last.
  ps="$(cd "$store" && pwd -P)"
  case "$ps/" in "$1"/?*) inside="${ps#"$1"/}"; excl+=(":(exclude,literal)$inside") ;; esac
  # Leftovers of runs older than an hour; this session's are its count of cut-offs.
  [ "$4" != 1 ] && [ -f "$idx" ] || find "$store" -maxdepth 1 -name 'run-*' ! -name "run-$sid-*" -mmin +60 \
    -exec rm -f {} + 2>/dev/null
  [ ! -e "$run.lock" ] || rm -f "$run.lock"
  # The project's list is read from its own index, so it runs beside the first add.
  [ "$3" != 1 ] || exec 4< <(git ls-files -ci --exclude-standard -z 2>/dev/null)
  _wt="$1" _ix="$run"
  if [ -f "$idx" ]; then
    # -p: git trusts a cached entry whose time is older than the index file's, and
    # a copy dated now would hide a same-size edit made in the second it was cached.
    cp -p "$idx" "$run" || return 1
    # After a cut-off, before the add: a file grown too large to copy, ignored since,
    # would still be hashed by it and cut every run off. Only here, so no other pays.
    [ "$4" != 1 ] || _drop || return 1
  else
    # git reads no empty file as an index; filled in place, the marker stays standing.
    _gitw read-tree --empty || return 1
  fi
  _gitw add -A --ignore-errors -- "${excl[@]}" >/dev/null 2>&1
  [ $? -le 1 ] || return 1
  if [ "$3" = 1 ]; then
    while IFS= read -r -d '' p; do
      { [ -e "$p" ] || [ -L "$p" ]; } && _kept "$p" && force+=(":(literal)$p")
    done <&4
    exec 4<&-
  fi
  # An error here keeps what the first add took: a snapshot short of one
  # force-added file is worth more than none.
  _force() {
    [ ${#force[@]} -eq 0 ] || printf '%s\0' "${force[@]}" \
      | _gitw add -f --ignore-errors --pathspec-from-file=- --pathspec-file-nul >/dev/null 2>&1
  }
  _force
  # A cached index can name a blob gc has since dropped; the next run builds anew.
  t="$(_gitw write-tree 2>/dev/null)" || { rm -f "$idx"; return 1; }
  refs="$(_git for-each-ref --sort=-refname --format='%(refname) %(tree)' "refs/snapshots/$2")"
  newest="${refs%%$'\n'*}"; newest="${newest##* }"
  if [ -n "$refs" ] && [ "$newest" = "$t" ]; then mv -f "$run" "$idx"; return 3; fi
  # A file ignored since it was cached stays tracked in the copy, so add -A takes
  # it again: what an ignore rule matches now leaves, and what the project tracks
  # stays. Only here, where the tree changed: every .gitignore is in it, so
  # an unchanged tree has no new rule, and the listing costs more than that path.
  if [ -f "$idx" ]; then
    _drop || return 1
    if [ "$dropped" -gt 0 ]; then
      t="$(_gitw write-tree 2>/dev/null)" || return 1
      if [ "$newest" = "$t" ]; then mv -f "$run" "$idx"; return 3; fi
    fi
  fi
  stamp="$(date -u '+%Y%m%dT%H%M%SZ %s')" || return 1
  # Names sort as they were taken, which is what "newest" and the retention read:
  # a second holds a sequence, since a pid can be lower than the one before it.
  # Two runs at once may take one number; their pids keep the names apart.
  p="${refs%%$'\n'*}"; p="${p%% *}"; p="${p##*/}"; seq=1
  case "$p" in "${stamp%% *}"-*) p="${p#*-}"; p="${p%%-*}"; case "$p" in '' | *[!0-9]*) ;; *) seq=$((10#$p + 1)) ;; esac ;; esac
  printf -v seq '%03d' "$seq"
  c="$(_git -c user.name='Orrery snapshot' -c user.email=snapshot@orrery.invalid \
    commit-tree --no-gpg-sign -m "$1" "$t" 2>/dev/null)" || return 1
  _git update-ref "refs/snapshots/$2/${stamp%% *}-$seq-$$" "$c" || return 1
  mv -f "$run" "$idx"
  # Retention never fails a snapshot: what is written is written. A restore's own
  # snapshot retires none, or it could retire the very one being restored.
  if [ -z "$refs" ]; then _drop_gone "$2" "${stamp#* }"
  elif [ -z "${5:-}" ]; then
    i=0; while read -r p _; do i=$((i + 1)); [ "$i" -lt 50 ] || drop="${drop}delete $p"$'\n'; done <<<"$refs"
    [ -z "$drop" ] || printf '%s' "$drop" | _git update-ref --stdin >/dev/null 2>&1
  fi
  return 0
}

# When a tree gets its first snapshot: every other tree whose directory is gone
# and whose newest snapshot is older than 30 days is dropped, with its index.
_drop_gone() { # $1 = this tree's id, $2 = now, in seconds
  local r d s id cur="" max=0 path="" group="" drop="" ids=()
  _gone() {
    if [ -n "$cur" ] && [ "$cur" != "$1" ] && [ ! -d "$path" ] && [ $(($2 - max)) -gt 2592000 ]; then
      drop="$drop$group"; ids+=("$store/index-$cur")
    fi
  }
  while IFS=$'\t' read -r r d s; do
    [ -n "$r" ] || continue
    id="${r#refs/snapshots/}"; id="${id%/*}"
    if [ "$id" != "$cur" ]; then _gone "$1" "$2"; cur="$id" max=0 path="" group=""; fi
    case "$d" in '' | *[!0-9]*) d=0 ;; esac
    if [ "$d" -ge "$max" ]; then max="$d" path="$s"; fi
    group="${group}delete $r"$'\n'
  done <<<"$(_git for-each-ref --format='%(refname)%09%(committerdate:unix)%09%(contents:subject)' refs/snapshots/)"
  _gone "$1" "$2"
  [ -z "$drop" ] || { printf '%s' "$drop" | _git update-ref --stdin >/dev/null 2>&1; rm -f "${ids[@]}"; }
}

# _limited cmd... — its status, or 124 when the limit ended it. The command runs
# in a process group of its own, and the group is what is killed, at the limit
# and once more after it ends, so nothing it started is left. A dog in a group
# of its own sleeps out the limit and is killed itself when the command ends
# first.
_kill_group() {
  kill -TERM -- "-$1" 2>/dev/null || return 0
  local i; for i in 1 2 3 4 5; do kill -0 -- "-$1" 2>/dev/null || return 0; sleep 0.2; done
  kill -KILL -- "-$1" 2>/dev/null
  return 0
}
_limited() {
  local w d rc
  set -m
  ( "$@" ) </dev/null >/dev/null 2>&1 &
  w=$!
  ( sleep "$limit"; trap '' TERM; _kill_group "$w"; exit 124 ) </dev/null >/dev/null 2>&1 &
  d=$!
  set +m
  wait "$w" 2>/dev/null; rc=$?
  kill -TERM -- "-$d" 2>/dev/null
  wait "$d" 2>/dev/null; [ $? -ne 124 ] || rc=124
  _kill_group "$w"
  return "$rc"
}

# --- the hook -------------------------------------------------------------------
# _once <marker> <sentence> — the sentence joins what is said, once a session.
_once() {
  local m; m="$(orrery_marker "snapshot-$sid-$1" "$top")"
  ( set -C; : > "$m" ) 2>/dev/null || return 0
  msg="${msg:+$msg }$2"
}
_speak() {
  [ -n "$msg" ] || return 0
  local s="$msg"
  s="${s//\\/\\\\}"; s="${s//\"/\\\"}"; s="${s//[$'\n\r\t']/ }"
  printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","additionalContext":"%s"}}\n' "$s"
}

hook() {
  local cwd g key n=0 f p top tid rc sweep="" msg="" dead=()
  exec 2>/dev/null
  [ -n "$store" ] || return 0
  if _raw "$input" cwd; then
    case "$_v" in *\\*) _v="${_v//\\\\/$'\1'}"; _v="${_v//\\\"/\"}"; _v="${_v//\\\//\/}"; _v="${_v//$'\1'/\\}" ;; esac
    cwd="$_v"
  else cwd="$PWD"; fi
  [ -d "$cwd" ] || return 0
  sid=""; ! _raw "$input" session_id || sid="${_v//[!A-Za-z0-9_-]/_}"
  sid="${sid:-nosession}"
  # The tree, found the way git would find it but by the shell, keys the count
  # of cut-offs: past three, this session waits for nothing here, not even git.
  # A run's index copy, run-<session>-<key>-<pid>, stands from before its work
  # until its success moves it away; one whose process is gone was cut off.
  # Subagents share a session, so a copy whose process still runs is not counted.
  g="$cwd"; while [ -n "$g" ] && [ ! -e "$g/.git" ]; do g="${g%/*}"; done
  [ -n "$g" ] || g="$cwd"
  key="$(_sum "$g")"; run="$store/run-$sid-$key-$$"
  for f in "$store/run-$sid-$key-"*; do
    p="${f##*-}"; case "$p" in '' | *[!0-9]*) continue ;; esac
    kill -0 "$p" 2>/dev/null || dead+=("$f" "$f.lock")
  done
  n=$((${#dead[@]} / 2))
  [ "$n" -lt 3 ] || return 0

  # shellcheck source=hooks/orrery-config.sh
  . "$here/orrery-config.sh" || return 0
  orrery_at "$cwd"
  top="$(orrery_toplevel "$cwd")"
  [ -n "$top" ] || return 0
  # Off only where a settings file names the key, so the shell looks for it first:
  # reading every setting through jq costs a delete-shaped call tens of ms.
  local f cfg=""
  for f in "$top/.orrery/config.json" "$(orrery_main "$cwd")/.orrery/local/config.json"; do
    [ ! -f "$f" ] || cfg="$cfg$(<"$f")"
  done 2>/dev/null
  case "$cfg" in *'"snapshots"'*) [ "$(orrery_config snapshots true "$cwd")" != false ] || return 0 ;; esac
  local failed="WARNING: Orrery could not take a snapshot of $top before a command that can delete files, so what it deletes may not be recoverable. The store is $store, and most often it cannot be written. \"snapshots\": false in .orrery/config.json turns snapshots off."
  local cutoff="WARNING: Orrery's snapshot of $top before a command that can delete files was cut off at its $limit-second limit, so files changed since the last snapshot may not be recoverable. That usually means a large untracked file nothing ignores: add it to .gitignore. What was copied is kept and the next such command tries again. Snapshots: $here/snapshot.sh list."
  local stopped="Three snapshots of $top in a row were cut off, so this session takes no more of that tree; a new session tries again."
  if [ ! -d "$store" ] && ! mkdir -p -m 700 "$store"; then _once failed "$failed"; _speak; return 0; fi
  if [ "$g" = "$top" ]; then tid="$(_tid "$top" "$key")"; else tid="$(_tid "$top")"; fi

  # Standing before the work starts, so a run ended from outside counts too.
  : > "$run"
  [ "$n" -eq 0 ] || sweep=1
  _secrets
  _limited take "$top" "$tid" 1 "$sweep"; rc=$?
  case "$rc" in
    0 | 3)
      # A success ends the row of cut-offs.
      [ "$n" -eq 0 ] || rm -f "${dead[@]}"
      # Left to detach, as git's default has it: never waited for. Started alone,
      # its output nowhere: a background list holding this hook's stdout would
      # keep the caller reading until gc ended.
      if [ "$rc" = 0 ]; then ( GIT_DIR="$store" exec git gc --auto --quiet ) </dev/null >/dev/null 2>&1 & fi ;;
    124)
      _once cut "$cutoff"
      [ $((n + 1)) -lt 3 ] || _once "stopped-$key" "$stopped" ;;
    *)
      rm -f "$run" "$run.lock"
      _once failed "$failed" ;;
  esac
  [ "$n" -eq 0 ] || _once cut "$cutoff"
  _speak
  return 0
}

# --- list and restore -------------------------------------------------------------
_usage() {
  printf 'usage: %s list [dir]\n       %s restore <id> [--overwrite] [--to <dir>] [-- <path>...]\n' "$0" "$0" >&2
  exit 2
}
_die() { printf '%s\n' "$1" >&2; exit 1; }
_age() {
  local s="$1"; [ "$s" -ge 0 ] 2>/dev/null || s=0
  if [ "$s" -lt 60 ]; then printf '%ss' "$s"
  elif [ "$s" -lt 3600 ]; then printf '%sm' $((s / 60))
  elif [ "$s" -lt 86400 ]; then printf '%sh' $((s / 3600))
  else printf '%sd' $((s / 86400)); fi
}
_tmpdir() {
  _tmp="$(mktemp -d "${TMPDIR:-/tmp}/orrery-snapshot.XXXXXX")" || _die "cannot make a temporary directory"
  trap 'rm -rf "$_tmp"' EXIT
}

# list [dir] — the snapshots of the tree dir is in, newest first; where dir is
# not a tree with snapshots, every tree in the store by its recorded path. It
# only reads the store; the index it compares with lives in $TMPDIR.
cmd_list() {
  local dir="${1:-.}" top tid refs sha d d2 now files differ newest
  [ -f "$store/info/attributes" ] || { printf 'No snapshots: %s does not exist.\n' "$store"; return 0; }
  if [ -d "$dir" ]; then
    top="$(cd "$dir" && git rev-parse --show-toplevel 2>/dev/null)" && [ -n "$top" ] || top="$(cd "$dir" && pwd -P)"
  else
    case "$dir" in /*) top="$dir" ;; *) top="$PWD/$dir" ;; esac
    while :; do case "$top" in ?*/) top="${top%/}" ;; *) break ;; esac; done
  fi
  tid="$(_tid "$top")"
  refs="$(_git for-each-ref --sort=-refname --format='%(objectname)%09%(committerdate:unix)' "refs/snapshots/$tid")"
  now="$(date +%s)"
  [ -n "$refs" ] || { _list_all "$now"; return 0; }
  printf '%s\n' "$top"
  differ=""
  if [ -d "$top" ]; then
    _tmpdir; _wt="$top" _ix="$_tmp/index"
    newest="${refs%%$'\t'*}"
    if [ -f "$store/index-$tid" ]; then cp -p "$store/index-$tid" "$_ix"; else _gitw read-tree "$newest"; fi
    # Refreshed once, so a file whose time changed and bytes did not is not counted.
    ( cd "$top" && _gitw update-index -q --refresh ) >/dev/null 2>&1
    differ=1
  else
    printf '  (the directory is gone: restore writes it back)\n'
  fi
  printf '  %-12s  %5s  %6s  %s\n' id age files differ
  while IFS=$'\t' read -r sha d; do
    files="$(_git ls-tree -r --name-only "$sha" | wc -l)"
    if [ -n "$differ" ]; then
      # Only the snapshot's own files: one added since is not in the cached index.
      d2="$( (cd "$top" && _gitw diff-index --name-only --diff-filter=MDT "$sha" 2>/dev/null) | wc -l)"; d2=$((d2))
    else d2=-; fi
    printf '  %-12s  %5s  %6s  %s\n' "${sha:0:12}" "$(_age $((now - d)))" $((files)) "$d2"
  done <<<"$refs"
  printf 'differ: files of the snapshot changed or missing in the tree now.\n'
}
_list_all() { # $1 = now
  local r sha d s id cur="" n=0 max=0 nsha="" path="" out=""
  _row() {
    [ -n "$cur" ] || return 0
    out="$out  $path"$'\n'"      $n snapshot$([ "$n" -eq 1 ] || printf s), newest ${nsha:0:12}, $(_age $(($1 - max))) ago"
    [ -d "$path" ] || out="$out, directory gone"
    out="$out"$'\n'
  }
  while IFS=$'\t' read -r r sha d s; do
    [ -n "$r" ] || continue
    id="${r#refs/snapshots/}"; id="${id%/*}"
    if [ "$id" != "$cur" ]; then _row "$1"; cur="$id" n=0 max=0; fi
    n=$((n + 1))
    if [ "$d" -ge "$max" ] 2>/dev/null; then max="$d" nsha="$sha" path="$s"; fi
  done <<<"$(_git for-each-ref --format='%(refname)%09%(objectname)%09%(committerdate:unix)%09%(contents:subject)' refs/snapshots/)"
  _row "$1"
  if [ -z "$out" ]; then printf 'No snapshots in %s.\n' "$store"; return 0; fi
  printf 'Snapshots in %s, by tree:\n%s' "$store" "$out"
  printf 'A tree'"'"'s own snapshots: %s list <its path>\n' "$0"
}

# _dirs_ok <root> <relative directory> — 0 when every component from the top
# down is a real directory, or missing: a link, or a file where a directory
# belongs, is never written through.
_dirs_ok() {
  local p="$1" rest="$2/" c
  while [ -n "$rest" ]; do
    c="${rest%%/*}"; rest="${rest#*/}"; p="$p/$c"
    [ ! -L "$p" ] || return 1
    [ -e "$p" ] || return 0
    [ -d "$p" ] || return 1
  done
  return 0
}

# restore <id> [--overwrite] [--to <dir>] [-- <path>...] — writes the snapshot's
# files into its recorded path, or into --to. Path by path, decided here: a path
# is written when nothing is there, or, with --overwrite, when a file or a link
# of the same kind is; a path where the kind changed, or under a leading
# directory that is a link or not a directory, is skipped. Nothing is deleted. A
# forced checkout is never used: it deletes a directory that stands where the
# snapshot has a file, and writes through a link higher up.
#
# Without --overwrite only the store is read, so it works where the store cannot
# be written. --overwrite first takes a snapshot of the tree as it is, and writes
# nothing unless that snapshot was written — or was not needed, the tree being
# its newest snapshot's.
cmd_restore() {
  local id="" over="" to="" paths=() sha path dest rc ent meta p mode d f okdir="" total=0 exists=0 write=() kind=()
  while [ $# -gt 0 ]; do
    case "$1" in
      --overwrite) over=1 ;;
      --to) [ $# -ge 2 ] || _usage; to="$2"; shift ;;
      --to=*) to="${1#--to=}" ;;
      --) shift; paths=("$@"); break ;;
      -*) _usage ;;
      *) [ -z "$id" ] || _usage; id="$1" ;;
    esac
    shift
  done
  [ -n "$id" ] || _usage
  [ -f "$store/info/attributes" ] || _die "No snapshots: $store does not exist."
  case "$id" in *[!0-9a-f]* | ? | ?? | ???) _die "Not a snapshot id: $id (see: $0 list)" ;; esac
  sha="$(_git rev-parse -q --verify "$id^{commit}" 2>/dev/null)" || _die "No snapshot $id in $store, or more than one starts so."
  path="$(_git for-each-ref --points-at="$sha" --count=1 --format='%(contents:subject)' refs/snapshots/)"
  [ -n "$path" ] || _die "$id is not a snapshot in $store."
  if [ -n "$to" ]; then
    mkdir -p "$to" && dest="$(cd "$to" && pwd -P)" || _die "Cannot write to $to."
  else
    dest="$path"
  fi
  if [ -L "$dest" ] || { [ -e "$dest" ] && [ ! -d "$dest" ]; }; then
    _die "Nothing written: $dest is not a directory now. Name another with --to."
  fi

  if [ -n "$over" ] && [ -d "$dest" ]; then
    local repo=""
    [ "$(cd "$dest" && git rev-parse --show-toplevel 2>/dev/null)" != "$dest" ] || repo=1
    _secrets
    run="$store/run-restore-$$"
    _limited take "$dest" "$(_tid "$dest")" "$repo" "" 1; rc=$?
    [ "$rc" = 0 ] || [ "$rc" = 3 ] || rm -f "$run" "$run.lock" 2>/dev/null
    case "$rc" in
      0) printf 'Took a snapshot of %s first.\n' "$dest" ;;
      3) printf '%s is unchanged since its newest snapshot, which holds what this replaces.\n' "$dest" ;;
      *) _die "Nothing written: --overwrite takes a snapshot of $dest first, and none could be written to $store$([ "$rc" != 124 ] || printf ' within %s seconds' "$limit"). Run it in a terminal, or outside the sandbox through the permission flow." ;;
    esac
  fi

  mkdir -p "$dest" || _die "Cannot write to $dest."
  _tmpdir; _wt="$dest" _ix="$_tmp/index"
  _gitw read-tree "$sha" || _die "Cannot read snapshot $id from $store."
  while IFS= read -r -d '' ent; do
    meta="${ent%%$'\t'*}"; p="${ent#*$'\t'}"; mode="${meta%% *}"
    # A nested repository is kept as its commit only: there is nothing to write.
    [ "$mode" != 160000 ] || continue
    total=$((total + 1))
    d="${p%/*}"; [ "$d" != "$p" ] || d=""
    if [ -n "$d" ] && [ "$d" != "$okdir" ]; then
      _dirs_ok "$dest" "$d" || { kind+=("$p"); continue; }
      okdir="$d"
    fi
    f="$dest/$p"
    if [ -L "$f" ] || [ -e "$f" ]; then
      [ -n "$over" ] || { exists=$((exists + 1)); continue; }
      if [ "$mode" = 120000 ]; then [ -L "$f" ] || { kind+=("$p"); continue; }
      elif [ -L "$f" ] || [ ! -f "$f" ]; then kind+=("$p"); continue; fi
    fi
    write+=("$p")
  done < <(_git ls-tree -r -z --full-tree "$sha" -- "${paths[@]}")

  rc=0
  if [ ${#write[@]} -gt 0 ]; then
    printf '%s\0' "${write[@]}" | ( cd "$dest" && _gitw checkout-index ${over:+-f} -z --stdin ) || rc=1
  fi
  printf 'Snapshot %s of %s, into %s:\n' "${sha:0:12}" "$path" "$dest"
  [ "$total" -gt 0 ] || printf '  nothing in the snapshot matches what was asked for\n'
  printf '  written: %s\n' "${#write[@]}"
  printf '  skipped, already there: %s%s\n' "$exists" "$([ "$exists" -eq 0 ] || printf ' (--overwrite replaces a file of the same kind)')"
  printf '  skipped, a directory or link stands there or above it: %s\n' "${#kind[@]}"
  [ ${#kind[@]} -eq 0 ] || printf '    %s\n' "${kind[@]}"
  return "$rc"
}

if [ $# -eq 0 ]; then hook; exit 0; fi
case "$1" in
  list) shift; [ $# -le 1 ] || _usage; cmd_list "$@" ;;
  restore) shift; cmd_restore "$@" ;;
  *) _usage ;;
esac
