#!/usr/bin/env bash
# PreToolUse guard for the Bash tool, and for the edit tools on Orrery's two
# settings files (see that block below). It refuses only where the project
# declares `"guards": "strict"`; anywhere else every call passes, unread. One
# act refused until its obligation is met — where the work heads for the default
# branch, with no passing auditor's verdict about the change it carries, or with
# no record of the work, committed where the project commits them — and one
# act refused outright, because the harness does it the safe way:
# `git worktree add`. The act is `gh pr create` where the project's tracker is
# GitHub, and a branch's first `git push` where it has none.
#
# The gate does not reach: a pull request opened by a person, in
# the web UI, through `gh api`, or by a spelling its matcher misses; a heredoc
# fed to a shell (`bash <<EOF`), whose body runs although it is read as text,
# and `$(…)` or a backtick in the body of an unquoted `<<EOF`, which run too; a
# project that switched the call log off, where the auditor half has nothing to
# read; commits pushed to a pull request after its audit; a commit made in the
# same call as the gated act (`git commit … && gh pr create --head B`), which is
# read at B's tip before it runs and then opened with it; a first push whose
# words shell quoting hides, or, where the quoting cannot be read (below), a
# `;`, `|` or `&&` inside quotes cuts short, since it splits them on spaces, and
# one where `-d`, `--delete` or `--mirror` stands inside a quoted option value
# so read, or in a trailing comment — which ends its check unsent; a merge that
# needs no pull request where a project allows one; and a second head flag
# spelled so its count misses it (`--he"ad"`). It never takes the branch from
# the tree, which a command can change before the act runs: a create names it
# with `--head` first, and a first push names every branch it sends. It refuses
# falsely on a call that spells a head flag twice, or opens or pushes twice,
# which costs an argument or a second call, not a boundary.
#
# ## Lines, and quoting
#
# The matchers read lines: `^` is a command position at the start of every
# line. But a line of a multi-line quoted string starts no command, and a
# newline inside a quoted value ends none — `X="a⏎b" gh pr create` opens one.
# So a command that holds a quote is read twice: as lines, heredoc bodies
# dropped, and as a view of the same bytes in which a quoted space, tab, newline
# or `; & | ( )` is a placeholder no matcher reads as a blank or a boundary. It
# is refused where either reading finds a gated act; the view only adds.
#
# The view alone decides only in a simple command, whose quoting a count of
# quotes reads as bash and zsh do: none of `$(`, `${`, `$[`, a backtick, `\`,
# `#`, `<<`, `((` or a CR; every quote closed; outside quotes no `(`, no glob
# character and no `$name`; no word a shell or a program that runs a string
# (`executors`, below); and no word naming a shell's function, alias or command
# table. There a line of a quoted message that begins with `gh pr create` is
# text, and passes. The limit, stated: a builtin, program, alias or function
# that runs quoted text and is caught neither by that list nor by the table
# check — a git or gh alias, say — now passes where the line reading refused
# it. A bash string cannot carry a
# NUL, so none is looked for. A quote left open, or a command over 64 KB, is
# read as lines alone, as before.
#
# A heredoc body is dropped only where its terminator line follows; a `<<EOF`
# that is no heredoc — inside quotes, a shift in `$((…))` — and has one later
# still hides the lines between, and one that is a heredoc but has none is now
# read as commands, a false refusal. The view joins no newline inside `$(…)`,
# a backtick or parentheses, so `X=$(echo⏎) gh pr create` still passes. And in
# a command the view does not decide alone, a quoted line
# `ORRERY_WAIVE="x" gh pr create` that only the line reading sees records a
# waiver nobody issued.
#
# ## Why a separate file from hooks/bash-guard.sh
#
# That guard's own header argues against being loaded up: it is a nudge against
# an unrecoverable accident, spent "on the few commands whose accident is
# unrecoverable, and nowhere else", because every additional check is another
# false refusal today and another row in an advisory table later. This one is a
# different trade with a different failure direction — a false refusal here
# costs an argument, not a boundary — so it gets its own file, its own corpus,
# and its own answer to the question below.
#
# ## Fail open, deliberately, which is the opposite of the other two guards
#
# The Bash guard denies when it cannot parse its input: doubt about a delete is
# resolved toward refusing. Copying that here would mean a session with no `jq`
# cannot run *any* command, in exchange for enforcing bookkeeping. The first
# thing anyone would do is remove the hook, and then neither the bookkeeping
# nor the delete guard exists.
#
# So: anything this cannot read is passed through, and the corpus pins that.
# The gate is a nudge at the one moment it can still change the outcome, not a
# boundary — nothing here resists a session that means to get past it, and the
# waiver below is the supported way to do exactly that.
#
# One exception, and it is narrow. The pull-request gate reads an auditor's
# verdict from the call log, where `call-log.sh` writes it when the auditor
# finishes. That recorder fails open, so a verdict can be missing — a recorder
# without jq, a session older than its registration, an auditor that stopped
# without one — and a missing verdict is refused here rather than read as a
# pass. Refusing costs one more audit or a recorded waiver; passing would be the
# gate this exception exists to end, letting a BLOCKING verdict through.
#
# ## What it actually enforces, and what it stopped enforcing
#
# Measured over one week across three host projects: 179 issues closed, 218
# pull requests merged, 2 retrospectives. A step inside a skill nobody invokes is
# not a mechanism: what has a refusal behind it works, what relies on a session
# remembering does not.
#
# For months the refusal sat on `gh issue close`, with a workflow in the host
# repository reopening what a merge closed bare. Both are gone. The record is now
# a file written with the work (`skills/build/record.sh`) — kept on the machine
# by default, committed where the project says so — so the act it is owed at
# is the pull request, or a first push, and the refusal moved
# there in the same change — a forcing function retired without its successor
# is a gap. Closing an issue is the person's act again, and the workflow no
# longer rewrites a state a person sets.
#
# ## Without a program per check
#
# Every Bash call a session makes runs this, so it decides with the shell's own
# tests and starts a program only to read its input (cat, one jq), to read the
# settings (one git, one jq, shared with the mode), to drop heredoc bodies and
# read the quoting (awk, one or two), and for the git a gated act reads. Each
# grep it used to run is now a word looked for in the text — a line without
# it cannot match — and the shell's own regular expression on the lines that
# hold it, which is grep's, spelled with the platform's word boundary. Past 32
# such lines, or where the shell cannot spell a word boundary, grep reads the
# text again, the command that did before: the shell compiles a pattern anew
# for every line, and on thousands of lines that is seconds where grep takes
# milliseconds.
#
# Exit contract: prints a permissionDecision JSON and exits 0 to deny; prints
# nothing and exits 0 to pass through.
set -euo pipefail

# Where this file is, as `cd "$(dirname "$0")" && pwd -P` said, without the
# program: the refusals name paths beside it.
here="${0%/*}"
case "$0" in */*) [ -n "$here" ] || here=/ ;; *) here=. ;; esac
here="$(cd "$here" && pwd -P)"
# shellcheck source=hooks/orrery-config.sh
. "$here/orrery-config.sh"

# Every refusal ends with the rule that governs it; see the same line in
# `bash-guard.sh` for why it is carried here rather than left to the loader.
refusal_note="A refusal is the person's to rule on, not yours. If you think this one is wrong, stop, quote it to them and say why. Do not reach the same outcome another way — another tool, a script file, a respelling, a split command — unless this message names that way."

deny() {
  jq -n --arg r "$1" --arg note "$refusal_note" \
    '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:"deny",permissionDecisionReason:($r + "\n\n" + $note)}}'
  exit 0
}

# No `command -v jq` probe and no `[ -n "$cmd" ]` guard above the matcher. Both
# were here and both were removed after a mutation pass showed neither could be
# killed: with jq absent the extraction below yields an empty string, an empty
# string matches nothing, and every `-n` test on a match below exits 0
# — the same fail-open the probes assert, reached by one path instead of three.
# A line whose deletion changes no observable behaviour is a line that reads as
# a decision and is not one.
# `--audited <branch>` asks the pull-request gate's audit question for one
# branch, from a terminal or a pod's landing: no payload is read — a terminal
# would wait on stdin — and no guards mode, since it says rather than refuses.
# Answered once the gate's functions exist, below.
checking=""
if [ "${1:-}" = --audited ]; then
  checking="${2:-}"; [ -n "$checking" ] || { echo "usage: process-guard.sh --audited <branch>" >&2; exit 2; }
  input='{}'
else input="$(cat)"; fi
# One jq reads the four fields a call carries — the command, the tree it runs
# in, an edit tool's path and the session — each as `jq -r '<field> // empty'`
# printed it into `$(…)`, trailing newlines dropped. A payload that is not one
# JSON object whose fields are strings, absent, null or false, which `-r`
# prints otherwise or once per document, is read a field at a time, as it
# always was. `parsed` says which.
parsed=""
if fields="$(jq -n -r '
    def one(f): [f] | if length == 0 then "" elif length == 1 and (.[0] | type) == "string" and (.[0] | index("\u0000") | not) then .[0] else error("odd") end
      | if endswith("\n") then explode | . as $e
          | ((first(range(length - 1; -1; -1) | select($e[.] != 10))) // -1) as $i | $e[0:$i + 1] | implode else . end | @sh;
    [inputs] | if length == 1 then .[0] else error("odd") end
    | "cmd=" + one(.tool_input.command // empty) + "\ndir=" + one(.cwd // empty)
      + "\ntarget=" + one(.tool_input.file_path // .tool_input.notebook_path // empty)
      + "\nsession=" + one(.session_id // "nosession") + "\nparsed=1"' <<<"$input" 2>/dev/null)"; then
  eval "$fields"
else
  cmd="$(jq -r '.tool_input.command // empty' <<<"$input" 2>/dev/null || true)"
  dir="$(jq -r '.cwd // empty' <<<"$input" 2>/dev/null || true)"
  target="$(jq -r '.tool_input.file_path // .tool_input.notebook_path // empty' <<<"$input" 2>/dev/null || true)"
fi
# The tree the command runs in, from the harness; the launch directory when the
# payload has none; with `--audited`, where it is run. Where the waiver is written.
[ -n "$dir" ] && [ -d "$dir" ] || dir="${CLAUDE_PROJECT_DIR:-.}"
[ -z "$checking" ] || dir="$PWD"
# Not strict here: pass it through, see orrery_guards_strict. Where the mode is
# read from the files, the one git and jq that read it read the settings the
# gates ask for too (orrery_at); under ORRERY_GUARDS they are read once a gate
# needs them, by `load`.
load() { orrery_at "$dir"; }
if [ -z "$checking" ]; then
  case "${ORRERY_GUARDS:-}" in strict|off) ;; *) load ;; esac
  orrery_guards_strict "$dir" || exit 0
fi

# `gh pr create`, however it is spaced or flagged, but only where a command can
# actually start. An unanchored match would refuse `echo "gh pr create"` and a
# commit message describing the guard itself. A false refusal is what gets a
# hook deleted, and a deleted hook enforces nothing.
#
# A command position is the start, or after `;`, `&`, `(`, an unescaped `|`,
# `then`, `do` or `if`, followed by any number of environment assignments. That
# last part is not decoration: the waiver below *is* an assignment prefix, so a
# pattern that stopped at the first `VAR=` would pass the waived form through
# without ever recording it — permitting exactly the case whose whole purpose is
# to leave a trace. The assignment's value has to allow quoted spaces for the
# same reason; a reason worth writing has spaces in it.
q="'"
assign="[A-Za-z_][A-Za-z0-9_]*=(\"[^\"]*\"|${q}[^${q}]*${q}|[^[:space:]]*)[[:space:]]+"
# `command`, `env` and a leading backslash are ordinary spellings rather than
# evasions, and each of them slipped past the first version. `gh -R owner/repo
# pr create` is not an evasion at all — it is what a session writes when it is
# being careful about which repository it is in.
# A `|` preceded by a backslash is not a pipe: `grep 'push\|gh pr create'` is a
# pattern with alternation, and reading its `\|` as a command boundary counted an
# auditor's own search as a pull request opened — after which the gate refused
# the real one, because the audit now looked older than the "pull request".
pos="(^|[;&(]|(^|[^\\\\])\\||\\bthen\\b|\\bdo\\b|\\bif\\b)[[:space:]]*(${assign})*(command[[:space:]]+|env[[:space:]]+|\\\\)*"
ghflags="(-[^[:space:]]+([[:space:]]+[^-][^[:space:]]*)?[[:space:]]+)*"

# The whole matched segment, not the whole command. `grep -q` over `$cmd` said
# only *whether* something matched, so the waiver check then searched the entire
# command for `ORRERY_WAIVE=` — which is how `ORRERY_WAIVE="x" echo hi; gh issue
# close 42` recorded a waiver that was never attached to the close. `|| true`
# because of `pipefail`: with no match, `grep` exits 1, the assignment fails and
# `set -e` ends the script with status 1 on every command that does not match —
# erroring thousands of times a day, invisibly, because the harness reads a
# non-zero hook as a non-blocking error. Found by the mutation pass.
# Heredoc bodies are text, never commands. `^` in `pos` matches at the start of
# every line, so a document written through `cat > f <<'EOF'` whose line reads
# `ORRERY_WAIVE="…" gh pr create` was a command here — refused, or worse,
# recorded as a waiver nobody issued. Everything between `<<WORD` and `WORD` is
# dropped before either matcher reads the command. `<<<` is a here-string and
# untouched; `<<-` strips leading tabs from the terminator, as bash does. A body
# opens only where its terminator line follows, the rule `bash-guard.sh` keeps:
# when a body ran to the end, `echo "see <<EOF"` hid every line after it. The
# lines are indexed once, so that look ahead costs nothing per line — searching
# forward from each `<<` took 11 s on 56 KB, past the hook's timeout, and a hook
# that times out passes the call. One heredoc per line is read — a second
# on the same line is the rare spelling this leaves to the matchers. A heredoc
# fed to a shell (`bash <<EOF`) runs its body, and this lets it through: that is
# the fail-open direction, and the header names it.
scan="$(awk '
  { l[NR] = $0; at[$0] = NR; t = $0; sub(/^\t+/, "", t); tat[t] = NR }
  END { for (i = 1; i <= NR; i++) {
    if (hd) { t = l[i]; if (dash) sub(/^\t+/, "", t); if (t == delim) hd = 0; continue }
    print l[i]; s = l[i]; gsub(/<<</, "\001", s)
    if (match(s, "<<-?[ \t]*[\"\047]?[A-Za-z_][A-Za-z0-9_]*")) {
      m = substr(s, RSTART, RLENGTH); dash = (m ~ /^<<-/)
      sub("^<<-?[ \t]*[\"\047]?", "", m); delim = m; hd = 1 }
    if (hd && (dash ? tat[delim] : at[delim]) <= i) hd = 0 } }' <<<"$cmd" 2>/dev/null || printf '%s' "$cmd")"

# A simple command: none of these, each of which opens a context where a quote
# counts otherwise, or text runs — `${x:-'"'}` and `$[ '"' ]` nest quotes in
# bash, zsh reads no quote inside `(( ))`. One line each, so each is pinned by a
# case of its own.
simple=1
case "$cmd" in *'$('*) simple="" ;; esac
case "$cmd" in *'${'*) simple="" ;; esac
case "$cmd" in *'$['*) simple="" ;; esac
case "$cmd" in *'`'*) simple="" ;; esac
case "$cmd" in *\\*) simple="" ;; esac
case "$cmd" in *'#'*) simple="" ;; esac
case "$cmd" in *'<<'*) simple="" ;; esac
case "$cmd" in *'(('*) simple="" ;; esac
case "$cmd" in *$'\r'*) simple="" ;; esac
# The view: the bytes of `scan`, each in place, but where a quote is open a
# space, tab, newline or `; & | ( )` is `\037` — neither a blank nor a word
# character in any locale, so a quoted line starts no command and a quoted
# value runs on to the act after it, while every path and flag reads as it
# did. A three-state count, outside, `'…'` and `"…"` (`$'…'` and `$"…"` are a
# `$` and a quote), byte by byte and printed as it goes, so linear. Its last
# line is `N` where the command is not simple for another reason: outside
# quotes a `(` — a subshell, a substitution, a zsh glob qualifier `(e:…:)` — a
# glob character (zsh's `^` too), or, outside `'…'`, a `$name` (zsh's
# `$=name`, `$~name`, `$^name`, `$+name` too), any of which leaves a word
# unknown until it runs; or a word that is an executor, read with its quotes
# and `$` deleted, after its last `/` or `=`, in any case — a macOS disk finds
# `/bin/BASH`; or a word that names a table a shell runs or looks commands up
# in, before a `[` or as the whole word — zsh's `functions`, `aliases`,
# `commands` and their `dis_`, `g` and `s` kinds, bash's `BASH_ALIASES` and
# `BASH_CMDS` — whichever builtin writes it (`read`, `printf -v`, `set -A`,
# `zparseopts -A`…). zsh's other such arrays are read-only. A quote left open
# or an awk that fails leaves no view.
#
# The executors: the shells, words that evaluate, schedule or replay a string,
# what runs its arguments through a shell or another host, and the
# interpreters `bash-guard.sh` lists. The list is not complete and cannot be:
# a builtin or program that runs quoted text and is caught neither here nor by
# the table check is the header's stated limit.
executors="sh bash zsh dash ksh mksh oksh yash ash fish csh tcsh busybox eval exec source . alias trap mapfile readarray complete compgen bind fc history typeset declare local export readonly integer float emulate sched zargs zstyle zpty ssh su sudo doas runuser xargs parallel watch env timeout nohup script flock find at batch tmux screen expect make gmake vi vim nvim ex emacs node python python2 python3 ruby perl php osascript deno bun npx npm pnpm yarn awk gawk mawk nawk sed gsed lua tclsh pwsh powershell"
us=$'\037'; nl=$'\n'; view=""
case "$scan" in *\"*|*"$q"*) [ "${#scan}" -gt 65536 ] || view="$(LC_ALL=C awk -v us="$us" -v ex="$executors" '
  function word() {
    if (tolower(w) in x) bad = 1
    if (w ~ /^((dis_)?[gs]?aliases|(dis_)?functions|commands|BASH_ALIASES|BASH_CMDS)$/) bad = 1
    w = "" }
  BEGIN { n = split(ex, e, " "); for (i = 1; i <= n; i++) x[e[i]] = 1 }
  { k = split($0, c, "")
    for (i = 1; i <= k; i++) { ch = c[i]; p = st
      if (p == 0 && ch == "\047") st = 1
      if (p == 0 && ch == "\"") st = 2
      if (p == 1 && ch == "\047") st = 0
      if (p == 2 && ch == "\"") st = 0
      if (p != st) { printf "%s", ch; continue }
      if (p != 1 && ch == "$" && c[i + 1] ~ /[A-Za-z0-9_@*#?!$=~^+-]/) bad = 1
      if (p == 0 && ch == "(") bad = 1
      if (p == 0 && index("*?[{^", ch)) bad = 1
      if (p == 0 && index(" \t;&|()<>", ch)) { word(); printf "%s", ch; continue }
      if (p && index(" \t;&|()", ch)) ch = us
      if (ch == "[" && w ~ /(functions|aliases|commands|BASH_ALIASES|BASH_CMDS)$/) bad = 1
      if (ch == "/" || ch == "=") w = ""; else if (ch != "$" && length(w) < 33) w = w ch
      printf "%s", ch }
    if (st) printf "%s", us; else { word(); print "" } }
  END { if (st) exit 1; print (bad ? "N" : "S") }' <<<"$scan" 2>/dev/null)" || view="" ;; esac
vflag="${view##*$'\n'}"; view="${view%$'\n'*}"
# The readings: the lines, and the view where it differs from them — or, in a
# simple command, the view alone. `txt` is both, one after the other, for the
# matchers that only ask whether something is there.
reads=("$scan")
[ -z "$view" ] || [ "$view" = "$scan" ] || reads=("$scan" "$view")
[ -z "$simple" ] || [ "$vflag" != S ] || [ "${#reads[@]}" = 1 ] || reads=("$view")
txt="${reads[0]}"; [ "${#reads[@]}" = 1 ] || txt="$txt$nl$view"

# The fingerprint `hooks/call-log.sh` writes, computed the same way, byte for
# byte — including `nosession` and `nohash` — because a waiver records it, and a
# reader joining waivers to the log matches the two spellings. The pull-request
# gate no longer looks a session up: a verdict counts whichever session wrote it.
fingerprint() {
  local s fp=""
  if [ -n "$parsed" ]; then s="$session"; else s="$(jq -r '.session_id // "nosession"' <<<"$input" 2>/dev/null || true)"; fi
  if command -v shasum >/dev/null 2>&1; then
    fp="$(printf '%s' "$s" | shasum -a 256 2>/dev/null | cut -c1-8 || true)"
  elif command -v sha256sum >/dev/null 2>&1; then
    fp="$(printf '%s' "$s" | sha256sum 2>/dev/null | cut -c1-8 || true)"
  fi
  printf '%s' "${fp:-nohash}"
}

# The escape, and the record, are the same act. Without this the gate has no
# supported way past it, and a gate with no supported way past it is removed
# rather than obeyed. $1 is the matched segment, $2 the act as recorded, $3 the
# segment's byte offset in its reading. Noted here, in `waived`, and recorded
# at the end, once every reading is gated: an act one reading waives may be one
# the other refuses, and a refused call records nothing.
waive() {
  local rest reason lead LC_ALL=C
  # Parameter expansion rather than sed, after the sed version accepted `""` as
  # a reason: the quoted branch returned empty, the unquoted fallback then
  # captured the two quote characters themselves, and an empty waiver was
  # recorded as a real one. The three cases are the three ways a shell value is
  # written, and each has to end at its own delimiter.
  rest="${1#*ORRERY_WAIVE=}"
  case "$rest" in
    '"'*) reason="${rest#\"}"; reason="${reason%%\"*}" ;;
    "'"*) reason="${rest#\'}"; reason="${reason%%\'*}" ;;
    *)    reason="${rest%% *}" ;;
  esac
  # Read from the view, a reason holds placeholders where the command has a
  # space, a newline or `;&|()`. The view keeps every byte in place, so the
  # command's own bytes are cut from the lines at the same offset — in bytes,
  # whatever the locale, hence `LC_ALL` above. A tab or newline is a space.
  case "$reason" in *"$us"*) lead="${rest%%"$reason"*}"; reason="${scan:$(($3 + ${#1} - ${#rest} + ${#lead})):${#reason}}" ;; esac
  [ -z "$reason" ] || reason="${reason//[$'\t\n']/ }"
  if [ -z "${reason// /}" ]; then
    deny "ORRERY_WAIVE is set with no reason behind it.

A waiver with an empty reason records that something was skipped and not why,
which is the silence the waiver exists to end. Write the reason:

  ORRERY_WAIVE=\"owner said to skip it, we are mid-incident\" $2"
  fi
  # One row per act and reason, though both readings find it.
  case "$nl$waived" in *"$nl$2"$'\t'"$reason$nl"*) ;; *) waived="$waived$2"$'\t'"$reason$nl" ;; esac
}
# `command`, never `typed`. The field says *how* the waiver arrived, and on
# this path the token was spelled by whichever agent composed the Bash call —
# not by the owner. Hardcoding the strongest provenance class here asserted
# owner authorization for a self-authorized skip, in the one file whose value
# is that its rows are true. `stated` is for a human running waiver.sh.
#
# And the record is what permits, rather than something attempted beside it.
# This was `|| true` with stderr discarded, so a recording that failed — no
# project root, an unwritable directory — granted the exemption silently and
# left nothing at all. Fail open on input this cannot read; fail closed on a
# record it cannot write. Those are different questions and they get opposite
# answers on purpose.
record_waivers() {
  local act reason record
  while IFS=$'\t' read -r act reason; do
    [ -n "$act" ] || continue
    if ! record="$(cd "$dir" 2>/dev/null && ORRERY_WAIVE_SESSION="$(fingerprint)" \
          bash "$here/waiver.sh" "$act" "$reason" command 2>&1)"; then
      deny "The waiver could not be recorded, so the exemption is not granted.

$record

An unrecorded skip is the silence this gate exists to end — it cannot be handed
out on the strength of having tried."
    fi
  done <<<"$waived"
}
waived=""; gated=" "

# --- the matchers ----------------------------------------------------------
# A matcher `x` is grep's pattern `G_x`, the words `K_x` and `K2_x` one of which
# every line it matches holds (a glob), and, built once one is needed, `R_x`,
# the pattern as the shell spells it, and `C_x`, that spelling with `^` taken
# out, for a search that goes on where a match ended. grep reads `\b` before a
# letter as a word's start and after one as a word's end, and the shell's
# regular expressions are the platform's: glibc spells a boundary `\b`, macOS
# `[[:<:]]` and `[[:>:]]`. Where it can spell neither, `lim` is -1, and every
# matcher is grep's.
lim=-1 rxd=""
rxs() { # $1 = the variable to set, $2 = a grep pattern: the shell's spelling of it
  local s="$2" o=""
  while :; do
    case "$s" in *'\b'*) ;; *) break ;; esac
    o="$o${s%%'\b'*}"; s="${s#*'\b'}"
    case "$s" in [abcdefghijklmnopqrstuvwxyz]*) o="$o$b0" ;; *) o="$o$b1" ;; esac
  done
  printf -v "$1" '%s' "$o$s"
}
need_rx() { # $1 = the matcher whose spellings to build
  local w x y
  if [ -z "$rxd" ]; then
    rxd=1 lim=-1
    for w in '\b \b' '[[:<:]] [[:>:]]' '\< \>'; do
      b0="${w% *}" b1="${w#* }" x="a${w#* }" y="${w% *}b"
      if [[ 'a b' =~ $x ]] && [[ 'a b' =~ $y ]] && ! [[ ab =~ $x ]] && ! [[ ab =~ $y ]]; then lim=32; break; fi
    done
  fi
  [ "$lim" -ge 0 ] || return 0
  eval "x=\${R_$1+x} y=\$G_$1"
  [ -z "$x" ] || return 0
  # Unquoted: bash 3.2 keeps the quotes of a quoted replacement in it.
  rxs "R_$1" "$y"
  # Only the counted matchers search on from a match's end.
  case "$1" in pr|push|hd) y="${y//$bol/$nobol}"; rxs "C_$1" "$y" ;; esac
}
# Sets $ml to the first line of $2 that matcher $1 matches, as `grep -m1 -E`
# would print it, or nothing; or sets $slow where grep is to read the text: past
# `lim` lines holding the matcher's words. A line equal to an earlier one
# matches as it did, so the first match is the first line of its content.
first_line() {
  local g r k k2 l m=0 IFS=$'\n'
  local -a ls
  eval "k=\$K_$1 k2=\$K2_$1"
  ml="" slow=""
  [[ $2 == $k || $2 == $k2 ]] || return 0
  need_rx "$1"; eval "r=\${R_$1-}"
  set -f; ls=($2); set +f
  for l in ${ls[@]+"${ls[@]}"}; do
    [[ $l == $k || $l == $k2 ]] || continue
    m=$((m + 1)); [ "$m" -le "$lim" ] || { slow=1; return 0; }
    if [[ $l =~ $r ]]; then ml="$l"; return 0; fi
  done
}
# Whether a line of $2 matches matcher $1, as `grep -qE` said.
matches() {
  local g
  first_line "$1" "$2"
  [ -n "$slow" ] || { [ -n "$ml" ]; return; }
  eval "g=\$G_$1"; grep -qE "$g" <<<"$2"
}
# Sets $cnt to how many matches `grep -oE` prints for matcher $1 in $2, any past
# the second not counted: on every line, each search from where the last match
# ended, where `^` no longer holds. Past `lim` lines, grep counts them all.
count2() {
  local g r c k k2 l m=0 re IFS=$'\n'
  local -a ls
  eval "k=\$K_$1 k2=\$K2_$1"
  cnt=0
  [[ $2 == $k || $2 == $k2 ]] || return 0
  need_rx "$1"; eval "r=\${R_$1-} c=\${C_$1-} g=\$G_$1"
  set -f; ls=($2); set +f
  for l in ${ls[@]+"${ls[@]}"}; do
    [[ $l == $k || $l == $k2 ]] || continue
    m=$((m + 1)); [ "$m" -le "$lim" ] || { cnt="$(grep -oE "$g" <<<"$2" | wc -l || true)"; return 0; }
    # The pattern, and what follows its match: the shell names no position, so
    # the line's rest is the last group. A POSIX match is the leftmost and then
    # the longest, and a group gets the longest it can after the groups before it.
    re="($r)(.*)\$"
    while [[ $l =~ $re ]]; do
      cnt=$((cnt + 1)); [ "$cnt" -lt 2 ] || return 0
      l="${BASH_REMATCH[${#BASH_REMATCH[@]}-1]}"; re="($c)(.*)\$"
    done
  done
}
# Sets $after to the lines of $1 after its first line equal to $2, as
# `sed -n 'N+1,$p'` printed them into `$(…)`: trailing newlines dropped.
after_line() {
  local nt="$nl$1$nl" pre
  pre="${nt%%"$nl$2$nl"*}"
  after="${nt:$((${#pre} + ${#2} + 2))}"
  after="${after%"${after##*[!$nl]}"}"
}
# `^` begins pos below, and the head-flag pattern; a search that goes on from a
# match's end reads them without it, as grep does.
bol='(^|' nobol='('

# --- a worktree is made by the harness, never by `git worktree add` ----------
# The sandbox protects `.claude/` paths in every checkout, so this fails there,
# and the retry a session reaches for is the same command with the sandbox off —
# every protection lifted for the whole call. The harness's own ways cover the
# need, so it is refused either way. `rtk` may have rewritten `git` already.
gitflags="(-[Cc][[:space:]]+([^[:space:]\"${q}]|\"[^\"]*\"|${q}[^${q}]*${q})+[[:space:]]+|--?[A-Za-z][A-Za-z-]*(=[^[:space:]]*)?[[:space:]]+)*"
G_wt="${pos}(rtk[[:space:]]+)?git[[:space:]]+${gitflags}worktree[[:space:]]+add\\b" K_wt='*worktree*' K2_wt='*worktree*'
wt_msg="A session does not make worktrees with git worktree add: in the sandbox it
fails on protected .claude/ paths, and outside it nothing is protected. Use
EnterWorktree for this session, or isolation: \"worktree\" on an Agent. If
neither fits, ask the person to run it in their terminal."
if matches wt "$txt"; then deny "$wt_msg"; fi

# --- the settings, and the records the gates read, are not a session's -------
# `.orrery/config.json` and this machine's `.orrery/local/config.json`: either
# can switch a gate off, and the local one is outside review entirely — written
# by a session, nothing would show it until the next session's start.
#
# And the records (`orrery-config.sh` states the rule: `.orrery/local/` is
# written only by hooks). What is at stake is the evidence, not the gates' force
# — every gate here is a nudge, and an idle auditor is cheaper than a forged
# row — so the threat is erasing or rewriting: the call log (its verdict rows
# are what the gate decides from), the waiver log, `deny.json` (a matching hash
# silences the startup line), the session markers (a worktree's creator record), the
# doctor's cache-digest baseline, the archived records, `onboard/install-record.json`
# (rollback writes it into the plugin registry), and the decline record with its
# legacy name, which silences the missing-deny-rules line. Every file directly in
# `.orrery/local/` is protected, and everything under `sessions/`, `doctor/` and
# `work/`; open are only onboard's draft directories, `onboard/<project>/`, and
# only on a path with no `.`/`..` segment after `.orrery/`. Their writers are
# hooks and scripts, whose command lines name none of this, so nothing they do is
# refused. The deny rules, once merged, cover the same files by name — never
# `Edit(**/.orrery/local/*)`, which as a directory pattern could deny the draft
# directories themselves.
#
# The edit tools. The deny list keeps them off both files, but only once it is
# merged into the project's settings, and a session in a fresh project wrote the
# local one with Write before that (the 0.33.0 rehearsal). Plugin hooks arrive
# with the install, so this holds from the first session; the deny rule, once
# merged, is the boundary, and this is the nudge before it. No `tool_name` test:
# the matcher already scopes, and a Bash payload has no file_path, so such a
# line could be deleted without anything changing. The pattern absorbs `//`;
# a `config.json` on a path with a `.` or `..` segment is refused outright, and
# so is anything below either file (`config.json/`, `config.json/x/..`), which
# a resolver folds back onto it — a legitimate one is rare where the tools take
# absolute paths, and rewriting the path first missed `/././` (one pass cannot
# see overlapping matches). Not modelled: a directory symlink written through
# (`link/config.json`), Windows separators.
#
# The shell. A redirect (`>`, `>>`, `>|`), `tee` (up to a `<`, which feeds it
# instead), `sed`/`perl` in place, either file anywhere in `mv`, `rm`, `ln`,
# `link` or `cp -l` — a link to it is a second name to write it by — or as the
# last argument of `cp`, `install` or `truncate`. A change of mode, owner, flags
# or ACL anywhere in `chmod`, `chown`, `chgrp`, `chflags`, `setfacl`, or
# `xattr -w`/`-c`, on the `.orrery` folder, its settings file, and
# `.orrery/local` with what it holds outside onboard's draft directories: who
# may read the settings is as much the owner's as what they say. Reads pass,
# and so does the file as a copy's source. The path is matched without regard
# to case on both sides — on macOS `.Orrery/Config.json` is the same file — and
# the flags are not: for `sed` any `i` or `I` in a flag group is in place (BSD's
# `-I` is, and `-ie` is `-i` with the backup suffix `e`; sed has no other flag
# of either letter), while for `perl` the `i` must end the group, so `perl -Mstrict` and
# `perl -I lib` are reads. The shell side is not anchored on the left, so it
# also refuses `x.orrery/config.json`, which the edit side passes; erring that
# way costs a false refusal, not a write. Deleting `.orrery` or
# `.orrery/local` whole is refused with them, and so is a glob in the file name
# (`rm .orrery/local/*`); `find … -delete` and a glob in a directory segment
# (`.orrery/l*/calls.tsv`) are not. `call-log.sh --purge` empties the call log without naming it, and is the
# owner's (`--reconcile` is refused by `bash-guard.sh`). A spelling this misses
# passes, as everywhere here.
settings_msg="Orrery's settings and the records its gates read — .orrery/config.json,
.orrery/deny-declined.json and its older name .claude/orrery-deny.json, and what
sits in .orrery/local/ outside onboard's draft directories — are written by a
person or by Orrery's own hooks, never by a session: they switch gates off, or
are what the gates decide from. Say what you
would change and why, and let the owner write it. A skip the owner gave you in
words is recorded with: hooks/waiver.sh \"<act>\" \"<reason>\" stated — and if
that fails with Operation not permitted, quote the skip to the owner instead.
call-log.sh --purge and permissions-check.sh --reconcile are the owner's to run.
A test fixture is written from a test script, not from the command line."
# The edit tools' path: only one naming `orrery` or `config.json`, either case of
# a letter in ASCII, can match; one outside ASCII is left to grep, whose case
# folding there is the platform's.
named() {
  case "$1" in *[oO][rR][rR][eE][rR][yY]*|*[cC][oO][nN][fF][iI][gG].[jJ][sS][oO][nN]*) return 0 ;; esac
  local LC_ALL=C
  case "$1" in *[$'\200'-$'\377']*) return 0 ;; esac
  return 1
}
if [ -n "$target" ] && named "$target" && grep -qiE "(^|/)\\.orrery/+(local/+)?config\\.json(/.*)?\$|(^|/)\\.\\.?/(.*/)?config\\.json\$|(^|/)\\.orrery/+(deny-declined\\.json|local/+([^/]+|(sessions|doctor|work)/.*|onboard/+[^/]+))/*\$|(^|/)\\.orrery/(.*/)?\\.\\.?(/|\$)|(^|/)\\.claude/+orrery-deny\\.json/*\$|(^|/)\\.\\.?/(.*/)?orrery-deny\\.json\$" <<<"$target"; then deny "$settings_msg"; fi
G_cl="${pos}([a-z]*sh[[:space:]]+|(\\.|source)[[:space:]]+)?[^;&|[:space:]]*call-log\\.sh([\"${q}[:space:];&|)${us}]|\$)" K_cl='*call-log.sh*' K2_cl='*call-log.sh*'
if matches cl "$txt"; then deny "$settings_msg"; fi
# `cfgpath` is the path alone and `cfg` the path with what may end it; the
# last-argument shape needs the first, since it reads its own ending — with both,
# `cp f .orrery/config.json; ls` had its `;` eaten by one and `ls` met by the
# other. A `.`/`..` segment anywhere after `.orrery/` or `.claude/` refuses the
# rest of the path. A draft directory under `onboard/` stays open, named with its
# trailing slash; bare, it cannot be told from `install-record.json`. Every
# shape names `.orrery` or `.claude`, so the patterns are built only for a
# command that does. They were one alternation; a line matches it where it
# matches one of its shapes, so each shape is a matcher of its own, tried only
# on a line naming its verb — the shell compiles a pattern for every line it
# asks, and the whole alternation took longer to compile than a call may cost.
K_st='*.[oO][rR][rR][eE][rR][yY]*' K2_st='*.[cC][lL][aA][uU][dD][eE]*'
if [[ $txt == $K_st || $txt == $K2_st ]]; then
# The names, each letter in either case: on the shell side the flags around them
# must keep their case, so the path cannot be matched with `grep -i`. Each is
# written out as `lit` once made it, a bracket of each lowercase letter and its
# capital: the brackets are ASCII, as awk's toupper read them.
l1='\.[oO][rR][rR][eE][rR][yY]/+' l3='[lL][oO][cC][aA][lL]/+'
l2='([lL][oO][cC][aA][lL]/+)?[cC][oO][nN][fF][iI][gG]\.[jJ][sS][oO][nN]|[dD][eE][nN][yY]-[dD][eE][cC][lL][iI][nN][eE][dD]\.[jJ][sS][oO][nN]'
l4='[lL][oO][cC][aA][lL]/+([sS][eE][sS][sS][iI][oO][nN][sS]|[dD][oO][cC][tT][oO][rR]|[wW][oO][rR][kK])/'
l5='\.[oO][rR][rR][eE][rR][yY]/+[lL][oO][cC][aA][lL]/+[oO][nN][bB][oO][aA][rR][dD]/+' l6='\.[oO][rR][rR][eE][rR][yY](/+[lL][oO][cC][aA][lL])?'
l7='\.[cC][lL][aA][uU][dD][eE]/+[oO][rR][rR][eE][rR][yY]-[dD][eE][nN][yY]\.[jJ][sS][oO][nN]' l8='\.([oO][rR][rR][eE][rR][yY]|[cC][lL][aA][uU][dD][eE])/'
cfgpath="(${l1}(${l2}|${l3}[^/[:space:]\"${q};&|]+|${l4}[^[:space:]\"${q};&|]*)/*|${l5}[^/[:space:]\"${q};&|]+|${l6}/*|${l7}/*|${l8}([^[:space:];&|]*/)?\\.\\.?(/[^[:space:]\"${q};&|]*)?)"
cfg="${cfgpath}([\"${q}[:space:];&|)${us}]|\$)"
# A change of mode or owner is refused on less: the `.orrery` folder, its
# settings file, and in `.orrery/local` exactly what `cfg` refuses there, so a
# draft directory under `onboard/` stays open; or a `.`/`..` segment after
# `.orrery/` — not the records beside them, nor anything under `.claude/`.
l9='[cC][oO][nN][fF][iI][gG]\.[jJ][sS][oO][nN]'
perm="(${l1}(${l9}|${l3}[^/[:space:]\"${q};&|]+|${l4}[^[:space:]\"${q};&|]*)/*|${l5}[^/[:space:]\"${q};&|]+|${l6}/*|${l1}([^[:space:];&|]*/)?\\.\\.?(/[^[:space:]\"${q};&|]*)?)([\"${q}[:space:];&|)${us}]|\$)"
G_st1=">[>|]?[[:space:]]*[\"${q}]?[^[:space:];&|]*${cfg}" K_st1='*>*' K2_st1='*>*'
G_st2="${pos}tee\\b[^;&|<]*${cfg}" K_st2='*tee*' K2_st2='*tee*'
G_st3="${pos}sed\\b[^;&|]*[[:space:]](-[A-Za-z]*[iI]|--in-place)[^;&|]*${cfg}" K_st3='*sed*' K2_st3='*sed*'
G_st4="${pos}perl\\b[^;&|]*[[:space:]](-[A-Za-z]*i([^A-Za-z]|$)|--in-place)[^;&|]*${cfg}" K_st4='*perl*' K2_st4='*perl*'
G_st5="${pos}(mv|rm|ln|link)\\b[^;&|]*${cfg}" K_st5='*[mrl][vmn]*' K2_st5='*link*'
G_st6="${pos}cp\\b[^;&|]*[[:space:]](-[A-Za-z]*l|--link)[^;&|]*${cfg}" K_st6='*cp*' K2_st6='*cp*'
G_st7="${pos}(cp|install|truncate)\\b[^;&|]*${cfgpath}[\"${q}]?[[:space:]${us}]*($|[;&|)${us}])" K_st7='*[ci][pn]*' K2_st7='*truncate*'
G_st8="${pos}(chmod|chown|chgrp|chflags|setfacl)\\b[^;&|]*${perm}" K_st8='*ch*' K2_st8='*setfacl*'
G_st9="${pos}xattr\\b[^;&|]*[[:space:]]-[A-Za-z]*[wc][^;&|]*${perm}" K_st9='*xattr*' K2_st9='*xattr*'
if matches st1 "$txt"; then deny "$settings_msg"; fi
if matches st2 "$txt"; then deny "$settings_msg"; fi
if matches st3 "$txt"; then deny "$settings_msg"; fi
if matches st4 "$txt"; then deny "$settings_msg"; fi
if matches st5 "$txt"; then deny "$settings_msg"; fi
if matches st6 "$txt"; then deny "$settings_msg"; fi
if matches st7 "$txt"; then deny "$settings_msg"; fi
if matches st8 "$txt"; then deny "$settings_msg"; fi
if matches st9 "$txt"; then deny "$settings_msg"; fi
fi

# --- a pull request is opened only on a passing audit ----------------------
# `build` held the only "auditor before commit", and told its reader to skip
# itself for small changes; `plan` said to implement at once with script gates
# only. So a change smaller than `build` reached `main` with nothing asking for
# an auditor, and one sharpen pass counted at least nine that did. Opening a pull
# request is the gated act rather than a commit: under a protected `main` it is
# where a change heads there, once per change — a commit gate refused every plan
# commit, every follow-up and every retry, each wanting a waiver the agent wrote
# for itself.
#
# Readable only where the project keeps a call log, because that is the only
# record of what an auditor ruled. It is on unless the project declared
# `"callLog": false`; switched off, or unreadable → pass through, per the
# header, and the text in `plan` and `build` carries it there.
#
# What passes is the latest verdict about the change being opened — not about
# this session, not since a time. The auditor names the commit it read under
# `## Audited`, `call-log.sh` keeps that id in field 5 of the verdict row, and
# the verdict is about that commit's change: its edits from where it left the
# default branch, the work's record set aside, as one patch id. A rebase that
# leaves those edits alone keeps the verdict; a fix commit, or anything else
# changed after the audit, does not — after the audit only the record lands.
# Any session's verdict counts: the change is the key, and a work crosses
# sessions. The newest row per commit stands for it; rows are compared newest
# first, an exact commit with no process, a patch id for at most 20 commits —
# about a second, well under the hook's timeout, whose effect on the command is
# not known — and once the bound has skipped a row, nothing older matches. With an empty id on the branch's side nothing is
# compared, even a row naming its exact commit: a change of nothing has nothing a
# pass could be about, and `"" = ""` would open it.
#
# The log is a session's to read and not to write: a row that says `pass` is the
# one forgery that would now open a gate, so the recorder named at a command's
# start, bare or after a shell, is refused below. A script file, `bash -c`,
# `exec`, `xargs` and the like still reach it; like every refusal here it is a
# nudge, not a boundary.
# The work's record, missing from commit $1 — or the one the default branch
# already holds, an earlier work's met again under a reused branch or worktree
# name. It travels with the work and arrives on the default branch with the
# merge, which is the closing act. Where the project keeps `.orrery/work/` out of
# git — ignored, or not committed and so ignored at its first write — on disk is
# all there can be: in this tree, or in the main checkout, where
# `work-archive.sh` copies it when another tree opens the pull request.
record_missing() { # $1 = commit, $2 = the work's name (default: this tree's)
  local last
  rec=".orrery/work/${2:-$(orrery_work "$dir")}/retrospective.md"
  base="$(base_ref)"
  last="$(git -C "$top" log -1 --format=%H "$1" -- "$rec" 2>/dev/null || true)"
  { ! git -C "$top" cat-file -e "$1:$rec" 2>/dev/null \
    || { [ -n "$base" ] && [ -n "$last" ] && git -C "$top" merge-base --is-ancestor "$last" "$base"; }; } \
    && ! { kept_local && { [ -f "$top/$rec" ] || [ -f "$(orrery_main "$dir")/$rec" ]; }; }
}
# The default branch's commit, which the record check and the change id share.
base_ref() { git -C "$top" rev-parse -q --verify refs/remotes/origin/HEAD 2>/dev/null \
  || git -C "$top" rev-parse -q --verify main 2>/dev/null || true; }
# The work's own record is what may land after an audit, so no change id or
# changed path counts it: a reviewer of the change never read it.
unrec=(':(exclude,glob).orrery/work/*/retrospective.md' ':(exclude,glob).orrery/work/*/handoff.md' ':(exclude,glob).orrery/work/*/progress/**')
# The change at commit $1, as one patch id; empty when anything fails or nothing
# is left. Context lines are kept: without them the same line added at another
# place is the same change, a false pass; with them a rebase that moved a line
# beside a hunk refuses, which is the price. The width is fixed at three and no
# textconv filter runs, so `diff.context` or a lossy driver in someone's config
# cannot make two changes one.
change_id() { git -C "$top" diff --no-color --no-ext-diff --no-textconv --no-renames -U3 --binary --full-index "$base...$1" -- . "${unrec[@]}" 2>/dev/null \
  | git -C "$top" patch-id --stable 2>/dev/null | cut -d' ' -f1; }
# The paths of that change, renames as both paths — what `545-audit-by-risk` tiers.
branch_paths() { git -C "$top" diff --name-only --no-renames "$base...$1" -- . "${unrec[@]}" 2>/dev/null; }
# Asked twice for one record when it is missing, and the second asking finds the
# exclude line as the first left it, so the first answer is kept, per record.
kept=""
kept_local() {
  case "$kept" in *"$nl$rec=0$nl"*) return 0 ;; *"$nl$rec=1$nl"*) return 1 ;; esac
  local r=0
  if orrery_records_committed "$top"; then
    orrery_records_ignore "$top"
    git -C "$top" check-ignore -q "$rec" 2>/dev/null || r=1
  fi
  kept="${kept:-$nl}$rec=$r$nl"
  return "$r"
}
no_record() { # $1 = the act, $2 = where the record had to be
  # An ignoring project passes on the file alone, so it is told to write, not commit.
  local why="$rec is not in $2, or is the one the default branch already holds
from an earlier work of the same name." how="Write it and commit it with the work:"
  kept_local && why="$rec is not on disk." \
    && how="This project keeps .orrery/work/ out of git, so it is never committed: write it,
and the file on disk is all this check needs:"
  deny "$1 is where the work heads for the default branch, and its record is
missing: $why

$how

  $here/../skills/build/record.sh write --what \"one line on what happened\"

It builds the spend table from this session's transcripts. Re-run it before a
later push and it refreshes. Work that ends without merging is closed with
record.sh close refused|withdrawn|answered|enacted instead.

If the owner told you in this session to skip the record, quote them:

  ORRERY_WAIVE=\"owner: <their words>\" $1 …"
}
# Sets $why to nothing when the latest verdict about the change on ref $2 is a
# pass, and to what refuses it otherwise; $1 names the branch. Reads $log, $top.
verdict_for() {
  local tip id c v r k n=0 nc=0 skip=0 seen="" since=""
  why="" base="$(base_ref)"
  tip="$(git -C "$top" rev-parse -q --verify "$2^{commit}" 2>/dev/null || true)"
  id=""; [ -z "$tip" ] || [ -z "$base" ] || id="$(change_id "$tip")"
  [ -n "$base" ] || why="the default branch does not resolve (no origin/HEAD, no main)"
  [ -n "$tip" ] || why="the branch is not in this clone"
  [ -n "$why$id" ] || why="nothing is left once the work's record files are set aside"
  if [ -n "$why" ]; then why="$1 has no change to compare: $why."; return; fi
  while IFS=$'\t' read -r _ c v; do
    if [ "$c" = - ]; then nc="$v"; continue; fi
    # Past a row the bound skipped, nothing matches: an older exact pass must not
    # outrank a newer verdict on the same change that was never compared.
    r="" k=""
    if [ "$skip" = 0 ]; then [ "${#c}" != 40 ] && [ "${#c}" != 64 ] || r="$c"; fi
    if [ "$r" != "$tip" ] && [ "$n" -lt 20 ]; then
      n=$((n + 1)) k="no match"; r="$(git -C "$top" rev-parse -q --verify "$c^{commit}" 2>/dev/null || true)"
      [ -n "$r" ] || k="not in this clone"
      [ -z "$r" ] || [ "$r" = "$tip" ] || [ "$(change_id "$r")" != "$id" ] || r="$tip"
    fi
    if [ "$r" = "$tip" ]; then
      [ "$v" != fail ] || why="The latest verdict on this change (${c:0:12}) is BLOCKING FINDINGS. Fix what it found, commit, and audit the new head; whether to open it anyway is the owner's to rule."
      [ "$v" != unread ] || why="The latest verdict on this change (${c:0:12}) is none of CLEAN, MINOR FINDINGS or BLOCKING FINDINGS, so it cannot be read as a pass. Audit again."
      return
    fi
    [ -n "$since" ] || since="$c"
    if [ -n "$k" ]; then seen="$seen ${c:0:12} $k,"; else skip=$((skip + 1)); fi
  done < <(awk -F'\t' '$3 == "Agent" && ($4 == "auditor" || $4 ~ /:auditor$/) && ($6 == "pass" || $6 == "fail" || $6 == "unread") {
             if ($5 ~ /^[0-9a-f]+$/) { at[$5] = NR; v[$5] = $6 } else nc++ }
           END { for (c in at) print at[c] "\t" c "\t" v[c]; print 0 "\t-\t" nc + 0 }' "$log" 2>/dev/null | sort -t$'\t' -k1,1nr)
  if [ -z "$since" ] && [ "$nc" -gt 0 ]; then
    why="The $nc recorded verdicts name no commit: an auditor older than this version, or a report without its ## Audited line. Commit, then audit the commit. If this session began before this version of Orrery, restart it first: a running session may still hold the old auditor, whose report has no ## Audited line, and auditing again in it repeats this refusal."
    return
  fi
  why="No auditor's verdict covers $1 at ${tip:0:12} (change ${id:0:12}). Compared:${seen:- nothing,} $skip older not compared, $nc naming no commit. A pass covers the whole change at the commit it names: audit ${tip}, and its report's ## Audited line must name it. It touches: $(branch_paths "$tip" | head -5 | tr '\n' ' ')"
  if [ -n "$since" ] && git -C "$top" merge-base --is-ancestor "$since" "$tip" 2>/dev/null; then
    why="$why Changed since ${since:0:12}: $(git -C "$top" diff --name-only "$since" "$tip" 2>/dev/null | head -5 | tr '\n' ' ')"
  fi
}
# Appends to $why when the newest named auditor spawn is newer than the newest
# verdict: a named auditor reports by message, which a session started before
# this version does not record. The decision is not changed.
named_note() {
  awk -F'\t' '$3 == "Agent" && ($4 == "auditor" || $4 ~ /:auditor$/) {
      if ($6 == "pass" || $6 == "fail" || $6 == "unread") v = NR; else if ($5 == "yes" && $6 == "ran") s = NR }
    END { exit !(s > v) }' "$log" 2>/dev/null || return 0
  why="$why A named auditor reports by message, which this version of Orrery records; in a session started before it, spawn the auditor without a name."
}
no_auditor() { # $1 = the act
  named_note
  deny "$1 is where a change heads for main, and no passing audit stands for it. $why

Spawn the auditor agent against the plan, or the change's stated intent, briefed
with the commit's full id; it names that commit under ## Audited, and a pull
request opens on CLEAN or MINOR FINDINGS.

If the owner told you in this session to skip the audit, quote them:

  ORRERY_WAIVE=\"owner: <their words>\" $1 …

That is recorded in .orrery/local/waivers.tsv, which the next sharpen pass
reads. Your own judgement that this change needs no audit is not a reason it
accepts."
}
# Sets $log: the call log, or nothing where the project switched it off or has
# none yet. Read only once a gated act matched — every Bash call passes here.
read_log() {
  log=""
  if [ "$(orrery_config callLog true "$dir")" != false ]; then
    log="$(orrery_local_read calls.tsv "${ORRERY_CALL_LOG:-.claude/orrery-calls.tsv}" "$dir")"
  fi
  [ -r "$log" ] || log=""
}

# `--audited <branch>`: the answer above, said rather than enforced.
if [ -n "$checking" ]; then
  top="$(orrery_toplevel "$dir")"; read_log
  if [ -z "$log" ]; then printf 'pass %s - -\n' "$checking"; echo "no call log is read here, so the gate passes it unread" >&2; exit 0; fi
  verdict_for "$checking" "refs/heads/$checking"
  if [ -z "$why" ]; then printf 'pass %s %s %s\n' "$checking" "$(change_id "refs/heads/$checking" | cut -c1-12)" "$(git -C "$top" rev-parse --short=12 "refs/heads/$checking")"; exit 0; fi
  named_note
  printf '%s\n' "$why"; exit 1
fi

# With a GitHub tracker the gated act is the pull request; without one, the
# first push of a branch, below. One gated act per mode, never two on one state.
pr="gh[[:space:]]+${ghflags}pr[[:space:]]+create\\b"
G_pr="${pos}${pr}" K_pr='*create*' K2_pr='*create*'
# The head-flag count below, a matcher of its own: `--head` or a capital H.
G_hd="(^|[^A-Za-z0-9_-])[\"']*(--head([^A-Za-z0-9_-]|\$)|-[a-z]*H)" K_hd='*H*' K2_hd='*--head*'
# Once per reading, `t`: the count, the line index and the head reader each
# read one text, and the same act in both would count twice. A deny from either
# reading ends the call; an act both find is gated once, by its branch. Not
# indented, so its lines read as they did before there were two readings.
# `prmatch` is grep's first match, `at` its byte offset, read only for a waiver
# whose reason the view cut (`waive`), and `line` the line it is on.
for t in "${reads[@]}"; do
first_line pr "$t"; prmatch="" at=""
if [ -n "$slow" ]; then prmatch="$(grep -obE "$G_pr" <<<"$t" | head -1 || true)"; at="${prmatch%%:*}"; prmatch="${prmatch#*:}"
elif [ -n "$ml" ] && [[ $ml =~ $R_pr ]]; then prmatch="${BASH_REMATCH[0]}"; fi
if [ -n "$prmatch" ] && load && [ "$(orrery_tracker "$dir")" = github ]; then
  top="$(orrery_toplevel "$dir")"; read_log
  # One gated act per call. The gate does not model the shell, so a call that
  # opens two pull requests — two pods' at once, say — is refused, and each is
  # opened by a command of its own, gated on its own branch.
  count2 pr "$t"
  if [ "$cnt" -gt 1 ]; then
    deny "This command opens more than one pull request. Open one pull request per command, so each is gated on the branch it opens."
  fi
  # A waiver passes both halves, and is noted before anything else — with the
  # call log switched off, the auditor half below never runs, and a waiver
  # noted only there would pass unrecorded.
  if [[ $prmatch == *ORRERY_WAIVE=* ]]; then
    [ -n "$slow" ] || case "$prmatch" in *"$us"*) at="$(grep -obE "$G_pr" <<<"$t" | head -1 || true)"; at="${at%%:*}" ;; esac
    waive "$prmatch" "gh pr create" "$at"; continue
  fi
  # Which branch it opens is named, never inferred: `--head <branch>` or
  # `--head=<branch>` as the create's first argument — only spaces, tabs or a
  # backslash-newline before it — a plain name, an `owner:` prefix dropped, then
  # a space or the line's end. Anything else is refused. So is a call that spells
  # a head flag anywhere else, before or after — `--head` as a word, quoted or
  # escaped, or a group of lowercase short flags ending in H — since that may be
  # the one the shell hands gh; and a call too long to read.
  unread="The gate cannot tell which branch this pull request opens. The call spells a head flag more than once, or is too long to read. Name the branch once, as gh pr create --head <branch> …, or open the pull request in a call of its own. Text that mentions a head flag (--head, -H) goes in the body, through --body-file or a heredoc. A title that mentions one is reworded, or given through a heredoc, whose lines the gate does not read: --title \"\$(cat <<'EOF', the title on the next line, then EOF and )\" on lines of their own."
  [ "${#t}" -le 65536 ] || deny "$unread"
  if [ -n "$slow" ]; then
    n="$(grep -nE "$G_pr" <<<"$t" | head -1 | cut -d: -f1)"; line="$(sed -n "${n}p" <<<"$t")"
    grep -qE "$G_pr" <<<"${line%%"$prmatch"*}$prmatch" || deny "$unread"
    after="$(sed -n "$((n + 1)),\$p" <<<"$t")"
  else
    line="$ml"; after_line "$t" "$line"
    [[ "${line%%"$prmatch"*}$prmatch" =~ $R_pr ]] || deny "$unread"
  fi
  rest="${line#*"$prmatch"}"$'\n'"$after"
  named=$'^([ \t]|\\\\\n)*--head([ \t]+|=)([A-Za-z0-9._/-]+:)?([A-Za-z0-9._/-]+)([ \t\n]|$)'
  [[ "$rest" =~ $named ]] || deny "Open the pull request as gh pr create --head <branch> …, with --head first: the gate keys a pull request to the branch it names, never to the tree's, which a command can change before it runs. The branch is a plain name, outside quotes, with nothing glued to it."
  head="${BASH_REMATCH[4]}"
  count2 hd "$t"; [ "$cnt" -eq 1 ] || deny "$unread"
  case "$gated" in *" $head "*) continue ;; esac; gated="$gated$head "
  cur="$(git -C "$top" symbolic-ref -q --short HEAD 2>/dev/null || true)"
  ref="refs/heads/$head"
  # A branch not in this clone has nothing to key to — not a record to ask for,
  # nor a remote to compare with. With no tree, `git -C ""` would read the hook's.
  [ -z "$top" ] || git -C "$top" rev-parse -q --verify "$ref^{commit}" >/dev/null || deny "$head is not a branch in this clone, so the gate has nothing to key the pull request to. Name a local branch: gh pr create --head <branch> …. A branch only on the remote is fetched and created here first (git fetch <remote> <branch>, then git branch <branch> <remote>/<branch>); a new one is created and committed to."
  work=""; [ "$head" = "$cur" ] || work="${head//\//-}"
  if [ -n "$top" ] && record_missing "$ref" "$work"; then no_record "gh pr create" "$ref"; fi
  remote="$(git -C "$top" config "branch.$head.remote" 2>/dev/null || echo origin)"
  there="$(git -C "$top" rev-parse -q --verify "refs/remotes/$remote/$head" 2>/dev/null || true)"
  if [ -n "$there" ] && [ "$there" != "$(git -C "$top" rev-parse -q --verify "$ref" 2>/dev/null)" ]; then
    deny "$head here is $(git -C "$top" rev-parse --short=12 "$ref" 2>/dev/null), but $remote/$head is ${there:0:12}; the pull request would open from the remote's. Push first, then open it."
  fi
  if [ -n "$log" ]; then verdict_for "$head" "$ref"; [ -z "$why" ] || no_auditor "gh pr create"; fi
fi
done

# --- without a tracker, the first push of a branch ------------------------
# A project with no tracker opens no pull request through `gh`, so the moment a
# work leaves the machine is its branch's first push: no remote-tracking ref for
# it yet, a remote that is a URL, or `-u` given. The verdict is read as for a
# pull request, about the pushed branch's change. Later pushes pass — the
# same gap as commits pushed after an audit. Not gated, and stated as lacking:
# a push straight to the default branch. Read against the payload's tree even
# for `git -C <path> push`; a remote-tracking ref left after its branch was
# deleted on the remote reads as pushed; `push.default=upstream` naming another
# branch is read as the same name.
#
# Prints every local branch this push sends for the first time, one a line:
# each is gated, since a verdict is about one branch's change. A push names its
# branches: one sending to a branch with a refspec that is not plain — quoted,
# `$`, a redirection glued on — that names no local branch, or that is `HEAD`,
# and a push naming none, print `?`, which refuses. The tree's branch is never
# the key, since a command before the push can change it. A redirection word and
# its target are skipped. $1 = the push's own words, split on spaces with
# quoting not honoured.
first_push() {
  local w remote="" u=0 tags=0 skip=0 cur def src dst
  local -a words refs=()
  read -ra words <<<"$1 "
  # `${a[@]+…}`: bash 3.2 calls an empty array unbound under `set -u`.
  for w in ${words[@]+"${words[@]}"}; do
    # The value of an option that takes one separately is neither the remote nor
    # a refspec. `--repo <remote>` is not among them: its value is the remote.
    [ "$skip" = 0 ] || { skip=0; continue; }
    case "$w" in
      -o|--push-option|--receive-pack|--exec) skip=1 ;;
      -u|--set-upstream) u=1 ;;
      # `--tags` pushes tags in addition to any refspec named, and alone only tags.
      --tags) tags=1 ;;
      -d|--delete|--mirror) return 0 ;;
      --all|--branches) while IFS= read -r src; do refs+=("$src"); done \
          < <(git -C "$top" for-each-ref --format='%(refname:short)' refs/heads) ;;
      -*) ;;
      [0-9]'>'*|[0-9]'<'*|'>'*|'<'*|'&>'*) case "$w" in *'>'|*'<') skip=1 ;; esac ;;
      *) if [ -z "$remote" ]; then remote="$w"; else refs+=("$w"); fi ;;
    esac
  done
  cur="$(git -C "$top" symbolic-ref --short -q HEAD || true)"
  def="$(git -C "$top" symbolic-ref -q --short refs/remotes/origin/HEAD 2>/dev/null || true)"
  def="${def#origin/}"; def="${def:-main}"
  [ -n "$remote" ] || remote="$(git -C "$top" config "branch.$cur.pushRemote" || git -C "$top" config remote.pushDefault \
    || git -C "$top" config "branch.$cur.remote" || echo origin)"
  [ "${#refs[@]}" -gt 0 ] || { [ "$tags" = 1 ] || echo '?'; return 0; }
  for w in "${refs[@]}"; do
    # `:name` and a destination outside refs/heads (`refs/tags/v1`) send no
    # branch. A source not a local branch's plain name fails the show-ref; a HEAD
    # destination is refused, as the remote's HEAD reads as pushed already.
    case "$w" in :*) continue ;; esac
    w="${w#+}"; src="${w%%:*}"; dst="${w#*:}"
    case "$dst" in refs/heads/*) dst="${dst#refs/heads/}" ;; refs/*) continue ;; esac
    src="${src#refs/heads/}"
    [ "$dst" != HEAD ] || { echo '?'; continue; }
    git -C "$top" show-ref -q --verify "refs/heads/$src" || { echo '?'; continue; }
    [ "$dst" != "$def" ] || continue
    # A URL for a remote has no remote-tracking ref, so it reads as first too.
    if [ "$u" = 1 ] || ! git -C "$top" rev-parse -q --verify "refs/remotes/$remote/$dst" >/dev/null; then
      printf '%s\n' "$src"
    fi
  done
}
# The push's words run to `;`, `|` or `&&`, so a branch after a redirection
# (`2>&1 X`) is read and the next command is not. They start on the push's own
# line, so a comment or an escaped backslash above it hides nothing, and a
# backslash-newline after it continues them, joined as the shell joins it. Once
# per reading, as for a pull request; a branch both readings send is gated once.
push="${pos}(rtk[[:space:]]+)?git[[:space:]]+${gitflags}push\\b"
G_push="$push" K_push='*push*' K2_push='*push*'
# The push's line, and the lines a backslash ending one continues, joined as
# `${…//\⏎/}` joined them: a line ending in a backslash, unless it is the last,
# loses it and runs on into the next. Sets $pj, or $slow past `lim` such lines.
join_push() { # $1 = the text, $2 = the push's line
  local cur="$2" rest more m=0
  pj=""
  case "$cur" in *\\) ;; *) pj="$cur"; return 0 ;; esac
  after_line "$1" "$2"; rest="$after"; more=""; [ -z "$rest" ] || more=1
  while :; do
    case "$cur" in *\\) [ -n "$more" ] || break ;; *) break ;; esac
    m=$((m + 1)); [ "$m" -le "$lim" ] || { slow=1; return 0; }
    pj="$pj${cur%\\}"
    case "$rest" in *"$nl"*) cur="${rest%%"$nl"*}"; rest="${rest#*"$nl"}" ;; *) cur="$rest"; rest=""; more="" ;; esac
  done
  pj="$pj$cur"
}
for t in "${reads[@]}"; do
first_line push "$t"; pushmatch=""
[ -z "$ml" ] || join_push "$t" "$ml"
if [ -n "$slow" ]; then
pn="$(grep -nE "$push" <<<"$t" | head -1 | cut -d: -f1 || true)"
[ -z "$pn" ] || pushmatch="$(sed -n "$pn,\$p" <<<"$t")"
bsnl=$'\\\n'; pushmatch="${pushmatch//"$bsnl"/}"
[ -z "$pushmatch" ] || pushmatch="$(grep -oE "${push}[^;|]*" <<<"${pushmatch%%$'\n'*}" | head -1 || true)"
else
  re="${R_push-}[^;|]*"
  [ -z "$ml" ] || ! [[ $pj =~ $re ]] || pushmatch="${BASH_REMATCH[0]}"
fi
pushmatch="${pushmatch%%&&*}"
if [ -n "$pushmatch" ] && load && [ "$(orrery_tracker "$dir")" = none ] \
   && top="$(orrery_toplevel "$dir")" && [ -n "$top" ]; then
  read_log
  # One push per call, as one pull request: a second is refused, not walked.
  count2 push "$t"
  if [ "$cnt" -gt 1 ]; then
    deny "This command runs more than one git push. Push one command per call, so each branch is gated on its own."
  fi
  # The words after the matched head: `push` can also sit in `-c push.default=…`
  # or in a `-C` path before it.
  if [ "$lim" -ge 0 ]; then head=""; ! [[ $pushmatch =~ $R_push ]] || head="${BASH_REMATCH[0]}"
  else head="$(grep -oE "$push" <<<"$pushmatch" | head -1 || true)"; fi
  sent="$(first_push "${pushmatch#"$head"}" || true)"
  if [ -n "$sent" ]; then
    if [[ $pushmatch == *ORRERY_WAIVE=* ]]; then
      at=""; case "$pushmatch" in *"$us"*) at="$(grep -obE "$push" <<<"$t" | head -1 | cut -d: -f1)" ;; esac
      waive "$pushmatch" "git push" "$at"; continue
    fi
    if [[ $nl$sent$nl == *"$nl?$nl"* ]]; then
      deny "This push names a branch the gate cannot read, or one that does not exist here. Name the branch: git push -u <remote> <branch>, one plain name that exists before the push, outside quotes and with nothing glued to it — never HEAD, and never no branch at all, which the gate cannot key. A tag goes as refs/tags/<tag>."
    fi
    cur="$(git -C "$top" symbolic-ref --short -q HEAD || true)"
    while IFS= read -r first <&3; do
      case "$gated" in *" $first "*) continue ;; esac; gated="$gated$first "
      # A linked tree's own branch is that tree's work; any other branch is its own.
      work=""
      [ "$top" != "$(orrery_main "$dir")" ] && [ "$first" = "$cur" ] || work="${first//\//-}"
      if record_missing "refs/heads/$first" "$work"; then no_record "git push" "the pushed branch $first"; fi
      [ -z "$log" ] || { verdict_for "$first" "refs/heads/$first"; [ -z "$why" ] || no_auditor "git push"; }
    done 3<<<"$sent"
  fi
fi
done
[ -z "$waived" ] || record_waivers
