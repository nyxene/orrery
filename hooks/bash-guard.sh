#!/usr/bin/env bash
# PreToolUse guard for the Bash tool. Reads the proposed command from stdin
# (Claude Code hook JSON) and refuses it if it names a secret store or deletes
# outside temp space (the session scratchpad, /tmp, $TMPDIR).
#
# **This is not a security boundary, and nothing here should be written as if it
# were.** It reasons about a string, and a string can be spelled another way:
# across every harness surveyed, the layer that keeps failing is the
# one that reasons about strings, and the layer that has not failed is the
# kernel. Thirty published advisories against Claude Code include eight pure
# pre-execution-matching bypasses, every one of them against a command on the
# *safe* list. Anthropic states the same thing in one clause about its own
# permission gate: it is a gate, not a sandbox.
#
# What this is instead: a nudge delivered at the one moment it can still change
# the outcome — before the command runs. It stops an accident, not an attacker,
# and the one thing that makes it worth keeping at all is that a hook's `deny`
# holds even in bypassPermissions mode, which no allow-list and no setting can
# say. Spend that on the few commands whose accident is unrecoverable, and
# nowhere else. Every additional check is another row in a future advisory
# table and another false refusal today.
#
# Against a malicious operator, a compromised plugin, or prompt injection in
# content the agent reads, this file does nothing at all — those need capability
# reduction, egress control and process isolation. Say so rather than implying
# otherwise; a nudge mistaken for a boundary is how the boundary never gets built.
#
# **A container is where this guard and the sandbox both end.** `docker exec` is
# unwrapped below like `sudo`, so the verb inside it is judged — but `docker run`
# with a bind mount is not, and cannot usefully be: the container path has to be
# mapped back to the host path to mean anything, and an image can delete on start
# with no command in the line at all. Both cases are `allow` entries in the
# corpus so the limit is a claim rather than a silence.
#
# What makes that worth saying here rather than only there: the sandbox does not
# cover it either. Seatbelt confines *this* process, and `docker` is a client
# handing work to a daemon that lives outside it — so the usual "the guard is a
# nudge, the kernel is the boundary" does not apply. Behind a container there is
# no second layer. Anyone reasoning about what happens when this file misses
# something should know that this is the one place where the answer is nothing.
#
# `hooks/cases.tsv` is the corpus that pins this file, and `hooks/bash-guard.test.sh` runs
# it. Change nothing here without running `hooks/bash-guard.test.sh --mutate` after: a
# mutation pass is what proves the corpus still holds the code, and this guard
# has now shipped two regressions that a corpus would have caught at the time.
#
# Exit contract: prints a permissionDecision JSON and exits 0 to deny;
# prints nothing and exits 0 to pass through (let normal permission flow decide).
set -euo pipefail

# An error anywhere below must refuse, not pass the command through.
#
# The harness reads a non-zero hook exit as a non-blocking error and runs the
# command anyway. So every failure this script did not anticipate — a `set -u`
# violation, a missing tool, a broken pipe — was an open door: the guard fell
# over and the command it never checked proceeded. The header above has always
# claimed the opposite, and only the `jq` branch made it true.
#
# Installed before anything else runs. The first version sat below the first
# jq call, so the parse failure it existed to catch happened while the trap
# did not yet exist.
#
# EXIT rather than ERR, because ERR does not fire on a `set -u` violation: that
# exits directly and would have walked straight past a trap that looked
# complete. Verified rather than assumed, after the ERR version was written.
#
# `printf` rather than `jq`, because jq may be exactly what is broken.
on_exit() {
  local rc=$?
  # An explicit `if`, not `[ ... ] && exit 0`: that form returns non-zero on a
  # non-zero rc, and `set -e` then kills the trap before it can refuse — which
  # is how the first version of this trap silently did nothing at all.
  if [ "$rc" -eq 0 ]; then exit 0; fi
  printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"The Bash guard failed while checking this command (exit %s), so it cannot say the command is safe. Refusing rather than passing it through. This is a defect in the guard — report it."}}\n' "$rc"
  exit 0
}
trap on_exit EXIT

# Read by `cat`, as every other hook reads. Not `$(< /dev/stdin)`: Linux refuses
# to open /dev/stdin when it is a socket, which is what Node and Bun hand a
# child, so that spelling refused every call. Not the shell's `read` either: on
# a pipe or a socket it reads a byte at a time, as slow as `cat` on a short
# payload and far slower on a long one.
input="$(cat)"
# Not strict here: pass it through, see orrery_guards_strict. Sourced from the
# directory this file lives in, named without `dirname` or `cd`: every spelling
# of that directory holds the same file, and the path always has a slash in it,
# so `.` never searches PATH for it.
here="${0%/*}"
case "$0" in */*) [ -n "$here" ] || here=/ ;; *) here=. ;; esac
. "$here/orrery-config.sh"
# Under ORRERY_GUARDS the switch answers without a directory, so none is read.
gdir=""
case "${ORRERY_GUARDS:-}" in
  strict | off) ;;
  *)
    gdir="$(jq -r '.cwd // empty' <<<"$input" 2>/dev/null || true)"
    [ -n "$gdir" ] && [ -d "$gdir" ] || gdir="${CLAUDE_PROJECT_DIR:-.}"
    ;;
esac
orrery_guards_strict "$gdir" || exit 0

# A guard that cannot run must not fail open. Without jq every check below is
# skipped, the hook exits non-zero, and the harness treats that as a non-blocking
# error — so `rm -rf ~/dev` would simply proceed. Refusing everything is the only
# safe reading of "the guard is not working".
if ! command -v jq >/dev/null 2>&1; then
  printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"The Bash guard requires jq and cannot find it, so no command can be checked. Install jq before running anything through this shell."}}\n'
  exit 0
fi

# `uname` starts now and is read where the platform is decided, below: it has
# nothing to wait for, and running beside `jq` it costs no time of its own.
exec 3< <(uname)
cmd="$(jq -r '.tool_input.command // empty' <<<"$input")"
[ -z "$cmd" ] && exit 0

# Every refusal ends with the rule that governs it, because the rule file does
# not load here: `rules-loader.sh` enters the scope that holds it only on `gh`,
# filing or a first push, so a refused `rm` or `cat` arrived with nothing saying the refusal is
# the person's to overrule — and one host's session moved a refused edit into a
# script file this guard does not read. The sentence costs a line per refusal;
# the walk-around it names cost the owner finding it by screenshot. The two
# printf denials above do not carry it, on purpose: they report the guard
# failing, not a ruling, and there is no policy in them to argue with.
refusal_note="A refusal is the person's to rule on, not yours. If you think this one is wrong, stop, quote it to them and say why. Do not reach the same outcome another way — another tool, a script file, a respelling, a split command — unless this message names that way."

deny() {
  jq -n --arg reason "$1" --arg note "$refusal_note" '{
    hookSpecificOutput: {
      hookEventName: "PreToolUse",
      permissionDecision: "deny",
      permissionDecisionReason: ($reason + "\n\n" + $note)
    }
  }'
  exit 0
}


# The lowercase is what `tr '[:upper:]' '[:lower:]'` makes of the command, and
# `tr` stays the judge wherever it could answer differently from the shell:
# anything outside ASCII, which it lowers by this locale's letters and refuses
# when it is not text here; a Turkish or Azeri locale, where a capital I need
# not become i; and a command long enough that the shell is the slower. A
# command of ASCII alone is lowered by the shell, letter by letter — under a
# millisecond against `tr`'s four, on most commands a session runs, since a
# path under /Users already carries a capital.
#
# bytes_on and bytes_off put the shell in the C locale and back, around a
# substitution or a split on ASCII text. bash 3.2 does those quadratically in a
# multibyte locale — 2,000 words naming a secret took 44 s under macOS's own
# bash — and in UTF-8 an ASCII byte is never part of another character, so a
# byte at a time gives the same string. Only in UTF-8 ($u8, set before the scan):
# elsewhere the locale is left as it is.
bytes_on() {
  lc_was="${LC_ALL-}"; lc_set="${LC_ALL+set}"
  [ -z "$u8" ] || LC_ALL=C
}
bytes_off() {
  [ -n "$u8" ] || return 0
  if [ -n "$lc_set" ]; then LC_ALL="$lc_was"; else unset LC_ALL; fi
}

# ascii_lower puts the ASCII letters of $1 in lowercase into $folded, and every
# other character as it was.
ascii_lower() {
  folded="${1//A/a}"; folded="${folded//B/b}"; folded="${folded//C/c}"; folded="${folded//D/d}"
  folded="${folded//E/e}"; folded="${folded//F/f}"; folded="${folded//G/g}"; folded="${folded//H/h}"
  folded="${folded//I/i}"; folded="${folded//J/j}"; folded="${folded//K/k}"; folded="${folded//L/l}"
  folded="${folded//M/m}"; folded="${folded//N/n}"; folded="${folded//O/o}"; folded="${folded//P/p}"
  folded="${folded//Q/q}"; folded="${folded//R/r}"; folded="${folded//S/s}"; folded="${folded//T/t}"
  folded="${folded//U/u}"; folded="${folded//V/v}"; folded="${folded//W/w}"; folded="${folded//X/x}"
  folded="${folded//Y/y}"; folded="${folded//Z/z}"
}
lowercase() {
  case "$cmd" in
    *[![:ascii:]]*) ;;
    *[[:upper:]]*)
      case "${LC_ALL:-${LC_CTYPE:-${LANG:-}}}" in
        tr_* | az_*) ;;
        *)
          if [ "${#cmd}" -le 4096 ]; then
            ascii_lower "$cmd"; lower="$folded"
            return 0
          fi
          ;;
      esac
      ;;
    *) lower="$cmd"; return 0 ;;
  esac
  lower="$(tr '[:upper:]' '[:lower:]' <<<"$cmd")"
}
lowercase
project_root="$(pwd -P)"
# The scratchpad prefix is the one path here that differs per OS — and after
# section 1b was retired it is the only thing in this file that reads `uname` at
# all.
#
# The `else` used to be every other platform, which meant that on one this guard
# does not model — a Windows shell, where the delete verbs, the profile
# variable and the temp root are all spelled differently — nothing matched and
# everything was allowed, while the plugin still reported as installed. That is
# the same condition as a missing `jq` above, and it had the opposite answer.
# Now it refuses, for the same reason and in the same shape.
#
# `uname` stays a program, on purpose: the suite's probe puts a fake one first
# on PATH, and that is the only way this branch is ever exercised. The user id
# is the shell's own `$EUID`, which is what `id -u` printed.
os=""
IFS= read -r os <&3 || :
exec 3<&-
case "$os" in
  Darwin) scratchpad_root="/private/tmp/claude-$EUID" ;;
  Linux)  scratchpad_root="/tmp/claude-$EUID" ;;
  *)
    deny "The Bash guard does not model this platform ($(uname)), so it cannot say where the session scratchpad is or what a delete looks like here. Refusing rather than checking nothing: on an unmodelled platform every pattern in this file simply fails to match, which reads exactly like a command that was examined and found safe. Orrery supports macOS and Linux. To use it here, the platform has to be taught to this file — the scratchpad root, the delete verbs and the secret paths are what differ — or the hook removed deliberately, which is a decision rather than an accident."
    ;;
esac

# Splits a command into segments that each start with their own verb. Beyond the
# shell operators this also opens command substitutions: `echo $(rm -rf /usr)`
# has two verbs, and reading only the first one is how a destructive command
# hides behind a reader.
#
# Quote-aware, because the shell is. The previous version cut on every operator
# character wherever it appeared, including inside quoted strings — so
# `grep -cE "/System|/Library" f.json` became three segments and the second one's
# "verb" was `/Library`, a directory name read as a command nobody has listed.
# That produced four refusals of read-only commands in one session, each one
# inviting whoever hit it to route around the guard, which its own denial text
# names as the failure it exists to prevent.
#
# What is split is decided by what the shell would actually interpret, so this is
# narrower without being weaker:
#
#   * inside single quotes nothing is interpreted, so nothing splits;
#   * inside double quotes only `$(`, a backtick and a backslash are live — those
#     still split, because `echo "$(rm -rf /usr)"` really does run the deletion;
#   * outside quotes every operator splits, exactly as before.
#
# A destructive command hidden in a single-quoted string can only run through an
# interpreter, and both sections that care ask about interpreters separately and
# against the whole command rather than against these segments.
#
# The whole command is one record: quote state has to carry across newlines, or a
# heredoc body reopens the question on every line.
#
# One awk reads the command, once, and says everything the sections below ask
# of its shape. They used to start their own programs for it, per segment — an
# `awk` for each verb, a `grep`, `sed` or `tr` for each test: 44 to 127 programs
# and 130 to 480 ms a call, paid by every Bash call a session makes. The
# code that computed those answers is the code below, moved, not rewritten; the
# sections decide with the shell's own tests.
#
# It is handed the command and its lowercase, which `tr` made. Sections 1, 3a
# and 3a-bis read lowercase text, and `tr` decides what a lowercase letter is in
# this locale, so it stays the one judge of that — once per call instead of once
# per segment. A segment of the command is lowercased by giving each of its
# characters what `tr` gave the same character of the whole command (`lcmap`),
# so it is exactly what `tr` made of that segment.
#
# `verb` is the verb a segment actually runs. Leading variable assignments and
# exec wrappers are stripped rather than trusted — `env`, `command`, `sudo` and
# `xargs` all run something else, so judging them as the verb judges nothing.
#
# `interp` says `stdin` when interpreter v is handed no file in segment s — no
# word after its name that is not a flag — so it reads its code from a pipe or a
# herestring, which the segmenter puts in a segment of its own. One function for
# sections 1 and 3b: two copies of one contract are kept in step by nothing.
#
# It prints one line per fact, the first letter saying which:
#
#   C   how many non-empty lines the segmenter cut the command into
#   S   a segment of the command that is not blank; after it, for it,
#   L     its lowercase, V its verb, W the verb of its lowercase, and
#   I     what `interp` says of it with V, where V is an interpreter (`-` else)
#   T   a segment of the lowercase command that is not blank; after it,
#   U     its verb, and J what `interp` says of it with U, as I
#   X   a word of the command, lowercased — see command_words below
#
# No apostrophe may appear anywhere in this awk program. One in a comment ends
# the single-quoted string, turns the rest into shell words, and the guard
# stops parsing — which took every Bash call down until it was found.
# The program reaches awk as a here-string on fd 4, not as its argument: macOS
# pays for every byte of a new program's arguments, and these 38 KB cost 60 ms
# a call. Not `<(…)`, which forks a shell to write it and costs more CPU.
scan() { # $1 = 1 where this shell reads UTF-8
  local prog='
  # How many bytes the UTF-8 character starting with byte c takes.
  function ulen(c) {
    if (c < "\200") return 1
    if (c >= "\360") return 4
    if (c >= "\340") return 3
    if (c >= "\300") return 2
    return 1
  }
  # LC[i] is what tr made of the character of the command a that starts at
  # position i, read from b, the lowercase; empty inside a character. Position
  # for position wherever tr maps one unit to one unit: outside UTF-8, where it
  # maps bytes, and in an awk that counts characters. An awk that counts bytes
  # walks both by character in UTF-8, because a lowercase can take another number
  # of bytes than its capital: a dotted capital I is two, the i it becomes one.
  #
  # The characters are read from arrays split once, here and in the walks below,
  # never by `substr` on the whole command: an awk may measure the string on
  # every `substr`, which makes a walk of it a character at a time cost the
  # square of its length — eight thousand paths in a delete took half a minute.
  #
  # LJ[i] is where in b the character LC[i] starts, at every position the walk
  # stands on, and at the one after the last; LID says it is i itself.
  function lcmap(a, b,    n, i, j, k, la, lb, CA, CB, t) {
    n = length(a)
    split(b, CB, "")
    if (!u8 || length("\303\251") == 1) {
      for (i = 1; i <= n; i++) LC[i] = CB[i]
      LID = 1
      return
    }
    split(a, CA, "")
    i = 1; j = 1
    while (i <= n) {
      la = ulen(CA[i]); lb = ulen(CB[j])
      t = CB[j]; for (k = 1; k < lb; k++) t = t CB[j + k]
      LC[i] = t; LJ[i] = j
      for (k = 1; k < la; k++) LC[i + k] = ""
      i += la; j += lb
    }
    LJ[i] = j
  }
  function lj(i) { return LID ? i : ((i in LJ) ? LJ[i] : -1) }
  # The runs of s: the pieces between the characters re matches, in R, and in
  # AT the position each one that is not empty starts at, with its number. A
  # walk that stands at the start of a run, where none of its characters means
  # anything to that walk, takes the whole run at once: the same bytes, the
  # same order, without a step for each.
  function runs(s, re, R, AT,    k, nr, p) {
    split("", AT); nr = split(s, R, re); p = 1
    for (k = 1; k <= nr; k++) { if (R[k] != "") AT[p] = k; p += length(R[k]) + 1 }
  }
  # Buffer k, built a piece at a time: bput appends x, bget returns the whole,
  # bset replaces it. An awk appends by copying the string it appends to, so a
  # string grown a character at a time costs the square of its length, and a
  # delete of eight thousand paths took longer than the hook may run. The
  # pieces gather in a short string, which moves into a longer one every 64
  # pieces, which moves into the whole every 64 of those: the same bytes in the
  # same order, each copied a few times instead of once for every later piece.
  function bput(k, x) {
    B1[k] = B1[k] x
    if (++N1[k] < 64) return
    B2[k] = B2[k] B1[k]; B1[k] = ""; N1[k] = 0
    if (++N2[k] < 64) return
    B3[k] = B3[k] B2[k]; B2[k] = ""; N2[k] = 0
  }
  function bget(k) { return B3[k] B2[k] B1[k] }
  function bset(k, x) { B3[k] = x; B2[k] = ""; B1[k] = ""; N1[k] = 0; N2[k] = 0 }
  # What the segmenter writes: o(s) a separator of its own, oc(i) the character
  # at position i of what it reads, SC[i]. Both go to OUT and, while MK is set,
  # to LOW in lowercase, so the two hold the same segments, line for line.
  # OLEN and LLEN count what each holds, SSO and SSL where the segment being
  # written starts, SEGN numbers it, and SEGW says it has a word yet.
  # EK[s] is r where segment s was cut inside a command (a redirect, a
  # substitution, a line continuation), so words of its command follow it; set
  # from CE at the cut. SK[s] is r where segment s starts with a redirect target,
  # set from CS.
  function o(s) {
    bput("O", s); OLEN += length(s); if (MK) { bput("L", s); LLEN += length(s) }
    if (s == "\n") { EK[SEGN] = CE; SK[SEGN + 1] = CS; CE = ""; CS = ""; SSO = OLEN; SSL = LLEN; SEGN++; SEGW = 0 } else if (s != " ") SEGW = 1
  }
  function oc(i) {
    bput("O", SC[i]); OLEN++; if (MK) { bput("L", LC[i]); LLEN += length(LC[i]) }
    if (SC[i] == "\n") { EK[SEGN] = "r"; SSO = OLEN; SSL = LLEN; SEGN++; SEGW = 0 } else if (SC[i] != " " && SC[i] != "\t") SEGW = 1
  }
  # A substitution in a segment that already has words: a `$` word marks it, so
  # the words of a delete that held one are not read as plain paths. Cut out,
  # `rm -rf /tmp/x $(echo ~/dev)` was judged on `/tmp/x` alone.
  function mark() { if (SEGW) o(" $") }
  # Enter the body of the next queued heredoc at the newline at position i,
  # or say no. A body belongs to the command that opened it: when the line
  # was cut after its `<<` — `cat <<EOF | sh`, `python3 - <<EOF > out` — that
  # command is written again as a segment of its own, and the body goes there.
  # ` <<< ` marks where the body starts. The segmenter splits every `<<<`, so
  # the mark appears nowhere else, and `verb` stops at it: body text is never
  # the verb of the segment it is in.
  # HQ[s] says segment s holds the body of a heredoc whose delimiter is in
  # single quotes, opened by a line nothing cut after its `<<`.
  function body(i,    k, rest, m, t, b2, L, same) {
    while (PC < PN) {
      k = ++PC; same = (SEGN == PS[k])
      rest = substr(SB, i + 1); m = split(rest, L, "\n")
      for (t = 1; t <= m; t++) {
        b2 = L[t]
        if (PD[k]) { sub(/^\t+/, "", b2) }
        if (b2 == PH[k]) break
      }
      # The terminator has to actually be there. Entering body mode on a
      # heredoc that never closes hides everything after it from the
      # sections that matter, which is the single consequence every defect
      # in this class had. Checked by looking rather than by hoping.
      if (t > m) continue
      if (SEGN != PS[k]) {
        o("\n"); bput("O", PO[k]); OLEN += length(PO[k])
        if (MK) { bput("L", PL[k]); LLEN += length(PL[k]) }
        SEGW = 1
      }
      o(" <<< "); HQ[SEGN] = PQ[k] && same
      return k
    }
    return 0
  }

  # The segmenter. The whole command is one string: quote state has to carry
  # across newlines, or a heredoc body reopens the question on every line.
  function segments(buf,    n, inS, inD, i, c, nx, hd, hdash, hdq, j, ch, par, depth, savedS, savedD, q, dl, eol, line, bare, k, e, jp) {
    # Accumulated rather than read as one record. `RS = "\0"` was tried and is a
    # trap: awk sees an empty string there, an empty RS means paragraph mode, and
    # the input then splits on blank lines. Every multi-line command containing
    # one was segmented as several independent records with the quote and heredoc
    # state reset between them — which is how a commit message with a blank line
    # in it came back refused.
    split(buf, SC, ""); bset("O", ""); bset("L", ""); SB = buf
    OLEN = 0; LLEN = 0; SSO = 0; SSL = 0; SEGN = 0; SEGW = 0; PN = 0; PC = 0; BW = 0
    split("", EK); split("", SK); split("", HQ); CE = ""; CS = ""
    runs(buf, SEGRE, SR, SAT)
    n = length(buf); inS = 0; inD = 0
    for (i = 1; i <= n; i++) {
      # A run of characters no branch below tests, which every branch writes
      # out as they are, heredoc body or not. Its lowercase is the run of the
      # lowercase command that starts where LC[i] does and ends where the
      # character after the run maps to; where none does, a step at a time.
      if (i in SAT) {
        k = SAT[i]; e = i + length(SR[k]); jp = lj(i)
        if (!MK || ((jp in LAT) && lj(e) - jp == length(LR[LAT[jp]]))) {
          bput("O", SR[k]); OLEN += length(SR[k]); if (MK) { bput("L", LR[LAT[jp]]); LLEN += length(LR[LAT[jp]]) }
          if (SR[k] != " " && SR[k] != "\t") SEGW = 1
          i = e - 1; continue
        }
      }
      # Every character a branch below tests belongs in SEGRE, set in END.
      c = SC[i]
      nx = (i < n) ? SC[i + 1] : ""

      # Inside a heredoc body, first, because nothing else applies there. Quotes
      # are literal, parentheses are literal, and only an unquoted delimiter lets
      # a substitution through. Testing this after the other branches cost a
      # refusal: a commit message containing `fix(guard):` closed a substitution
      # that was still open, which split the body and put a word from the prose
      # at the head of a segment.
      if (hd != "") {
        if (c == "\n") {
          eol = index(substr(buf, i + 1), "\n")
          line = (eol > 0) ? substr(buf, i + 1, eol - 1) : substr(buf, i + 1)
          # `<<-` lets the terminator be indented with tabs, and bash strips them
          # before comparing. Not doing the same here left the heredoc open, and
          # an open heredoc swallows the rest of the command.
          bare = line
          if (hdash) { sub(/^\t+/, "", bare) }
          if (bare == hd) { hd = ""; i += length(line); o("\n"); continue }
          # Segments are read back a line at a time, so a newline separates them
          # whether or not anything split on it. The body is stdin for one
          # command: keep it on that same segment.
          o(" "); continue
        }
        if (!hdq && c == "$" && nx == "(") { CE = "r"; o("\n"); i++; continue }
        if (!hdq && c == "`")              { CE = "r"; o("\n"); continue }
        oc(i)
        continue
      }

      if (c == "\\" && !inS)            { oc(i); oc(i + 1); i++; continue }
      if (c == "\047" && !inD)          { inS = !inS; oc(i); continue }
      if (c == "\"" && !inS)            { inD = !inD; oc(i); continue }
      # ANSI-C quoting. Inside it a backslash escapes, including a backslash
      # before the closing quote — and the ordinary single-quote branch below
      # cannot see that, because it disables the escape branch while inS is set.
      # So `echo $(printf x)\047\134\047\047` inverted the quote state for the
      # rest of the command and everything after it stopped being segmented.
      if (!inS && !inD && c == "$" && nx == "\047") {
        j = i + 2
        while (j <= n) {
          ch = SC[j]
          if (ch == "\\") { j += 2; continue }
          if (ch == "\047") { j++; break }
          j++
        }
        i = j - 1
        # Not the text it holds, but a word bash builds from escapes. A `$`
        # stands in for it, so a delete target holding one is not read as a path.
        o("$")
        continue
      }
      # Arithmetic, not a command substitution. `$((1<<n))` was opened as one and
      # its `<<` was then read as a heredoc whose delimiter never appears, which
      # swallowed the rest of the command. Consumed whole: nothing executable can
      # live in an arithmetic expression.
      if (!inS && c == "$" && nx == "(" && SC[i + 2] == "(") {
        j = i + 3; par = 2
        while (j <= n && par > 0) {
          ch = SC[j]
          if (ch == "(") par++
          else if (ch == ")") par--
          j++
        }
        i = j - 1
        o("$")
        continue
      }
      # A command substitution starts a fresh command context: the quotes around
      # it do not reach inside. Without saving and clearing the state here,
      # a heredoc opened inside one was still marked as inside double quotes,
      # the heredoc branch never fired, and the delimiter came back as a verb.
      if (!inS && c == "$" && nx == "(") {
        depth++; savedS[depth] = inS; savedD[depth] = inD
        inS = 0; inD = 0
        mark(); CE = "r"; o("\n"); i++; continue
      }
      if (!inS && c == ")" && depth > 0) {
        inS = savedS[depth]; inD = savedD[depth]; depth--
        o("\n"); continue
      }
      if (!inS && c == "`")              { mark(); CE = "r"; o("\n"); continue }
      # A heredoc: the delimiter is a word naming where the body ends, and the
      # body is data on stdin. Splitting `python3 - <<PY` on the two `<`s left
      # `PY` at the head of a segment and the guard refused a read-only command
      # for leading with a verb called `py`; splitting the body then did it again
      # for every line of it.
      #
      # The body follows double-quote rules — only `$(` and a backtick are live —
      # or, when the delimiter is itself quoted, no rules at all. Both are handled
      # by entering the matching state and leaving it at the line that is exactly
      # the delimiter, so whatever follows the heredoc is segmented normally again.
      # A herestring is not a heredoc: `<<<` has no body and no terminator. Read
      # as one it produced the delimiter `<`, which never appears on a line of
      # its own — so the heredoc stayed open and every command after it was
      # swallowed, section 1b and section 3b included. This guard uses `<<<`
      # itself; it is ordinary shell, not an evasion.
      if (!inS && !inD && c == "<" && nx == "<" && SC[i + 2] == "<") {
        CE = "r"; CS = "r"; o("\n"); i += 2; continue
      }
      if (!inS && !inD && c == "<" && nx == "<") {
        j = i + 2
        hdash = 0
        while (j <= n && SC[j] == "-") { hdash = 1; j++ }
        while (j <= n && SC[j] == " ") j++
        q = ""
        ch = SC[j]
        if (ch == "\047" || ch == "\"") { q = ch; j++ }
        dl = ""
        while (j <= n) {
          ch = SC[j]
          if (q != "" && ch == q) { j++; break }
          # `<` and `>` end a delimiter word too. Without them
          # `cat <<EOF>/dev/null` took the redirect into the delimiter, and the
          # terminator that followed matched nothing.
          if (q == "" && index(" \t\n;&|)<>", ch) > 0) break
          dl = dl ch; j++
        }
        # The backstop for this whole class. A heredoc delimiter is a word; if
        # what was scanned is not one, this is not a heredoc and treating it as
        # one hides everything that follows. Four separate ways of getting here
        # were found by an audit after two of them shipped, and each cost the
        # guard its sight for the rest of the command. Anything unrecognised now
        # falls through to the redirect branch, which splits and sees.
        if (dl !~ /^[A-Za-z_][A-Za-z0-9_]*$/) {
          CE = "r"; CS = "r"; o("\n"); i++; continue
        }
        i = j - 1
        # The `<<` stays in the segment and the body stays with it, so the
        # command keeps its own verb at the head and the sections below can still
        # see that a heredoc is present — which is how inline interpreter code
        # delivered this way is recognised as code rather than as stdin data.
        o("<<")
        # Queued, and the rest of this line read as shell: the body starts at
        # the end of the line, as bash reads it. Entering it here hid whatever
        # followed the delimiter on its line, so `cat <<EOF | sh` and
        # `cat <<EOF; rm -rf ~/dev` were judged as `cat` alone and passed.
        PN++; PH[PN] = dl; PD[PN] = hdash; PQ[PN] = (q == "\047")
        PO[PN] = substr(bget("O"), SSO + 1); PL[PN] = MK ? substr(bget("L"), SSL + 1) : ""; PS[PN] = SEGN
        continue
      }
      # (The heredoc-body branch is handled first, at the top of the loop.)
      # A redirect splits wherever it appears, quoted or not: what follows it is
      # a filename, and reading that filename as a verb refused
      # `cat >> hooks/cases.tsv` for leading with a verb called cases.tsv.
      #
      # Those targets used to be marked with \001 so section 1b could judge them
      # as paths rather than verbs. Section 1b is gone, and section 3b only ever
      # stripped the marker again, so it went with it.
      if (!inS && !inD && (c == "<" || c == ">") && nx == "(") { mark(); CE = "r"; o("\n"); continue }
      # A descriptor number glued to its redirect, the 2 of `2>`, keeps the
      # operator, so it is read as part of the redirect and not as a word.
      if (c == "<" || c == ">") {
        j = i - 1; while (j >= 1 && SC[j] >= "0" && SC[j] <= "9") j--
        if (j < i - 1 && (j < 1 || SC[j] == " " || SC[j] == "\t")) o(c)
        CE = "r"; CS = "r"; o("\n"); continue
      }
      # `&>` and `&>>` are redirects, and `>&` and `<&` take a word after them.
      if (!inS && !inD && c == "&") {
        if (nx == ">") CE = "r"
        if (i > 1 && (SC[i - 1] == ">" || SC[i - 1] == "<")) CS = "r"
        o("\n"); continue
      }
      # A brace with a word after it is brace expansion, or `${…}`, or the
      # `{}` of find: bash builds words from it, so it stays in the word it is in.
      # Split out, `rm -rf /tmp/x/{a,../../y}` was judged as `/tmp/x/`. Only a
      # brace with a space or a newline after it opens a group of commands.
      if (!inS && !inD && c == "{" && nx != "" && index(" \t\n", nx) == 0) { BW++; oc(i); continue }
      if (!inS && !inD && c == "}" && BW > 0) { BW--; oc(i); continue }
      # A brace is a group only where a command starts; anywhere else bash reads
      # it as a word of the command it is in, so a cut there is inside one. So is
      # a parenthesis after a word: zsh reads `/tmp/x(:h)` as one word, a glob
      # qualifier. `>|` is a redirect, so the word after it is a file.
      if (!inS && !inD && index("(){};&|", c) > 0) {
        if (c == "{" || c == "}" || ((c == "(" || c == ")") && SEGW)) CE = "r"
        if (c == "|" && i > 1 && SC[i - 1] == ">") CS = "r"
        o("\n"); continue
      }
      # A newline separates segments in this output, so one that survives inside
      # a segment splits it later: the sections read segments a line at a time,
      # and a segment containing a newline is indistinguishable from two
      # segments. Outside quotes that is right — the shell ends a command there
      # too. Inside quotes it is text, and it made the guard refuse its own
      # documentation: a multi-line commit message or issue body quoting a command
      # had that line judged as if it were about to run. Four refusals in one
      # session, three of them blamed on the wrong rule.
      #
      # A space, not a marker: what the sections downstream want from a segment is
      # its verb and its paths, and neither changes when the line breaks become
      # spaces. The separator is what must not occur in the data, and now it does
      # not.
      if (c == "\n" && !inS && !inD && PC < PN) {
        k = body(i)
        if (k) { hd = PH[k]; hdash = PD[k]; hdq = PQ[k]; continue }
      }
      if (c == "\n") { o(inS || inD ? " " : "\n"); continue }
      oc(i)
    }
    OUT = bget("O"); LOW = bget("L")
  }

  # The verb of segment s.
  function verb(s,    F, nf, i, t, skip, wrapv, pmpending, pmname, ctr, ctrexec, rs, rq) {
    nf = split(s, F)
    skip = 0; rs = VSK
    for (i = 1; i <= nf; i++) {
      t = F[i]
      # Where a heredoc body starts (see body): what follows is data on stdin.
      # Read on, the shebang of a script written by `cat > f <<EOF` became
      # the verb of its body, and the script was judged as code that runs.
      if (t == "<<<") return ""
      # A segment that starts with a redirect target: that word, as far as its
      # quotes run, is a file, and the command follows it. Read as the verb,
      # `>/dev/null rm -rf ~/dev` was the command `null` and deleted unread.
      # A `!` the target starts with is zsh `>!`, part of the redirect.
      if (rs && rq == "" && t ~ /^!/) { sub(/^!/, "", t); if (t == "") continue }
      if (rs) { rq = rq t; if (gsub(/\042/, "&", rq) % 2 == 0 && gsub(/\047/, "&", rq) % 2 == 0) rs = 0; continue }
      # Assignment first, basename second. The other order stripped the
      # directory off `dir=/some/path/scratchpad` and left `scratchpad`, which no
      # longer looks like an assignment — so every variable holding a path became
      # a command nobody had listed, and section 1b refused read-only work for
      # leading with it. The line below was always meant to skip assignments; it
      # only ever saw the ones whose value had no slash in it.
      # A capital is a name too: `FOO=1 rm -rf ~/dev` read `FOO=1` as its verb
      # and passed.
      if (t ~ /^[A-Za-z_][A-Za-z0-9_]*=/) continue
      # Quoting and escaping are how bash spells the same verb, and this compared
      # the raw token: `rm -rf ~/dev` was refused while `\rm -rf ~/dev` was not,
      # and neither were the quoted forms — a backslash is what people type to
      # step around an `rm -i` alias, so this was one keystroke from the whole
      # delete boundary. Bash removes these before deciding what to run; so does
      # this now, and for the same reason. (No apostrophe below: \047 is one.)
      gsub(/\\/, "", t)
      gsub(/\042/, "", t)
      gsub(/\047/, "", t)
      # A brace group opened without a space, as zsh reads `{rmdir x}`: the verb
      # is what follows the brace.
      sub(/^[{]+/, "", t)
      # A parameter expansion inside the word hides the verb from a splitter that
      # only knows whitespace: `rm${IFS}-rf${IFS}~/dev` is a single token whose
      # basename was `dev`. What runs is whatever precedes the first expansion,
      # so that is what gets read. When nothing precedes it — `$r -rf ~/dev` —
      # the prefix is empty and this falls through to the checks below, which is
      # correct: the verb is genuinely unknown until the shell expands it, and
      # that case stays a written-down limit rather than a silent pass.
      if (t ~ /\$/) sub(/\$.*/, "", t)
      # A flag with its value, `--chdir=/x`: its basename is no verb.
      if (t ~ /^--?[A-Za-z][-A-Za-z]*=/) continue
      # And the folder of a wrapper glued to its flag, `env -C/x` or `sudo -D/x`: the
      # value is in the word, so nothing after it is skipped.
      if (t ~ /^-[CDP]./) continue
      sub(".*/", "", t)
      # Punctuation is not a command. A closing quote left over from a command
      # substitution arrived here as the verb `"` and was refused for not being
      # on the reader list. Anything executable has a letter or a digit in it.
      if (t !~ /[a-zA-Z0-9]/) continue
      # The *value* of a wrapper flag is not a verb either, and reading it as one
      # reads no verb at all: `sudo -u root rm -rf ~/dev` was judged on the word
      # `root` and passed. `-u` and `-g` always take a value (`sudo -u`, `env -u`);
      # `-n` does not always (`sudo -n` is non-interactive), so its value is
      # recognised by being a number rather than by the flag before it.
      # `skip` counts, because a wrapper that steps over one word can also take a
      # flag with a value before it: `flock -w 5 /tmp/l rm` read `l` as the verb.
      # `timeout -k`/`-s` and `flock -w`/`-E` are counted only after those two.
      if (t ~ /^-[ugCDP]$/ || t == "--chdir") { skip++; continue }
      if (wrapv && t ~ /^-[ksEw]$/) { skip++; continue }
      if (t ~ /^-/) continue
      if (skip) { skip--; continue }
      if (t ~ /^[0-9]+[<>]?$/) continue
      # A container runner is a wrapper like the ones below, with one extra word
      # to step over. Reported by a host project after its own hook was walked
      # around this way, and it is the same defect as the quoting one: what bash
      # runs and what this reads had drifted apart. `rm -rf ~/dev` was refused
      # while `docker exec pg rm -rf ~/dev` was not, and every rule in the file
      # went with it — not the delete boundary alone.
      #
      # Ahead of the wrapper list on purpose. `exec` is already a wrapper there,
      # so with this below it the container branch was unreachable: the plain
      # `exec` arm consumed the word, the marker was never set, and the verb came
      # back as the container name.
      #
      # Only `exec` here. `docker run` puts flags, their values and an image name
      # before the command, so finding the verb there means parsing the flag
      # grammar, and a bind mount moves the target outside every path check
      # anyway. That is a different fix and is filed as one, rather than being
      # half-done under cover of this line.
      # A package manager running a command is the same wrapper shape, found in
      # the same report: `pnpm exec rm -rf ~` walked past everything, exactly as
      # the container form did. One difference decides the code — after
      # `docker exec` comes a container name, after `pnpm exec` comes the command
      # itself — so this cannot reuse the skip-one-word branch below.
      #
      # The manager is held rather than consumed, because only the next word says
      # whether it is wrapping anything. `npm run build` must still read as `npm`,
      # and it would have become `run` if the name were dropped on sight.
      #
      # `dlx` and `npx <pkg>` are deliberately not here: what they run is a
      # package whose behaviour is not in the command line, which is the limit
      # already written down for `docker run <image>`. Corpus says so.
      if (pmpending) {
        pmpending = 0
        if (t == "exec") continue
        return pmname
      }
      if (t == "pnpm" || t == "yarn" || t == "npm") { pmpending = 1; pmname = t; continue }
      if (t == "docker" || t == "podman" || t == "nerdctl" || t == "kubectl") { ctr = 1; continue }
      if (ctr && t == "compose") continue
      if (ctr && t == "exec") { ctrexec = 1; continue }
      # The container or pod name. Only skipped once, and only after `exec`, so
      # `docker ps` still reads as `ps` rather than vanishing.
      if (ctrexec) { ctrexec = 0; ctr = 0; continue }
      # `source` is the same builtin as `.`, and the two spellings had different
      # verdicts for months. `.` has no letter in it, so the punctuation line
      # above drops it and the script lands in the verb position; `source` is a
      # word nobody had listed, so it *was* the verb and every rule judged at the
      # verb stopped at it. That is not a second wrapper list — it is this one,
      # missing the half of a builtin that happens to be spelled with letters.
      # A wrapper that takes one word before the command: a duration
      # (`timeout 5s`), a lock file (`flock /tmp/l`). Unlisted, `timeout` was
      # itself the verb, so `timeout 5 rm -rf ~/dev` reached no delete check at
      # all; `caffeinate` and `setsid` the same, with nothing to step over.
      if (t == "timeout" || t == "gtimeout" || t == "flock") { skip++; wrapv = 1; continue }
      if (t == "env" || t == "command" || t == "sudo" || t == "doas" ||
          t == "nohup" || t == "time" || t == "nice" || t == "ionice" ||
          t == "exec" || t == "builtin" || t == "source" ||
          t == "xargs" || t == "stdbuf" || t == "caffeinate" || t == "setsid" ||
          t == "noglob" || t == "nocorrect" ||
          t == "then" || t == "do" || t == "else") continue
      # Shell keywords are syntax, not commands. `then`, `do` and `else` were
      # here from the start and the rest were not, so a loop or a conditional put
      # `for` or `while` at the head of a segment and section 1b refused a
      # read-only command for leading with a verb nobody had listed. Whatever the
      # keyword introduces is still read: the segmenter cuts on `;`, so the body
      # has its own segment with its own verb.
      # `for` and `select` are followed by the name of the loop variable, which
      # is no more a command than the keyword is. Same mechanism as the wrapper
      # flags above: mark the next token to be skipped.
      if (t == "for" || t == "select") { skip = 1; continue }
      # After `in` comes a word list, not a command: every item of
      # `for f in /usr/lib/x /usr/lib/y` was being read as a verb, and the first
      # one refused the loop. Stop reading this segment — anything executable in
      # that list arrives through a substitution, which is its own segment.
      if (t == "in") return ""
      if (t == "while" || t == "until" || t == "if" ||
          t == "elif" || t == "fi" || t == "case" || t == "esac" ||
          t == "function" || t == "done" ||
          t == "coproc" || t == "[" || t == "[[" || t == "]" || t == "]]" ||
          t == "!") continue
      return t
    }
    return ""
  }

  # Whether interpreter v reads its code from stdin in segment s.
  function interp(v, s,    F, nf, i, t, seen, found) {
    nf = split(s, F)
    for (i = 1; i <= nf; i++) {
      t = F[i]; gsub(/[\042\047]/, "", t); sub(".*/", "", t)
      if (seen && t != "" && t !~ /^-/) found = 1
      if (t == v) seen = 1
    }
    return found ? "file" : "stdin"
  }

  # command_words: the words the shell would hand over, one X line each.
  # Lowercased here, on the way out, and not before lexing: `\U` and `\u` are
  # different escapes, and so are a heredoc delimiter and its lowercase.
  function emit() { if (inw) { w = bget("W"); gsub(/\n/, " ", w); print "X" tolower(w) } bset("W", ""); inw = 0 }
  # Is the line after position p the terminator of queued heredoc k? Sets tlen
  # to the length of that line, so the caller can step over it.
  function is_term(p, k,    e, line) {
    e = index(substr(buf, p + 1), "\n")
    line = (e > 0) ? substr(buf, p + 1, e - 1) : substr(buf, p + 1)
    tlen = length(line)
    if (hdd[k]) sub(/^\t+/, "", line)
    return line == hd[k]
  }
  function has_term(p, k,    rest, m, t, b2) {
    rest = substr(buf, p + 1); m = split(rest, L, "\n")
    for (t = 1; t <= m; t++) { b2 = L[t]; if (hdd[k]) sub(/^\t+/, "", b2); if (b2 == hd[k]) return 1 }
    return 0
  }
  # Enter the next queued body at position p (a newline). A quoted delimiter
  # makes the body pure data: skipped. An unquoted one expands `$(…)` and
  # backticks, so the body is walked in heredoc mode, where only those open a
  # command. One that never closes is neither: hiding the rest of the command
  # is worse than reading it.
  function next_body(p,    len) {
    while (cur <= hdn) {
      if (!has_term(p, cur)) { cur++; continue }
      # An empty unquoted body: its terminator is the very next line, which the
      # walk below only tests after a newline it has not reached yet. Missing
      # that held heredoc mode open over the commands that followed, and bash
      # runs them. Found by the third audit of this change.
      if (!hdq[cur] && is_term(p, cur)) { p += tlen + 1; cur++; continue }
      if (!hdq[cur]) { inH = 1; return p }
      len = 0
      while (!is_term(p + len, cur)) { e2 = index(substr(buf, p + len + 1), "\n"); len += e2 }
      p += len + tlen + 1; cur++
    }
    inH = 0; hdn = bs[depth]; cur = hdn + 1
    return p
  }
  # (The command is read once, below, into buf.)
  function command_words() {
    split(buf, SC, ""); n = length(buf); bset("W", ""); inw = 0; inS = 0; inD = 0; inH = 0; depth = 0; hdn = 0; cur = 1; bs[0] = 0
    runs(buf, WRDRE, WR, WAT)
    for (i = 1; i <= n; i++) {
      # Outside quotes and heredoc bodies, a run of characters no branch below
      # tests is added to the word as it is, which is what the last line does
      # with each of them.
      if (!inS && !inD && !inH && (i in WAT)) { wk = WAT[i]; bput("W", WR[wk]); inw = 1; i += length(WR[wk]) - 1; continue }
      # Every character a branch below tests outside quotes belongs in WRDRE.
      c = SC[i]; nx = (i < n) ? SC[i + 1] : ""
      if (inS) { if (c == "\047") inS = 0; else bput("W", c); continue }
      # Inside double quotes a backslash escapes only what bash says it does.
      # Escaping everything turned `rg "\.env" src`, a search, into the bare
      # name, and the first version of this lexer refused it.
      if (c == "\\" && i < n) {
        i++; ch = SC[i]
        if (inH) continue
        if (inD && index("$`\042\\\n", ch) == 0) { bput("W", c ch); continue }
        if (ch != "\n") { bput("W", ch); inw = 1 }
        continue
      }
      # A substitution is a command of its own — inside double quotes, inside
      # an unquoted heredoc body, inside `$((…))` and inside `${…}`, because
      # bash runs it in all four. The word around it is set aside and resumed
      # when it closes. Arithmetic is not skipped: `$((` opens a substitution
      # here, its second `(` is a separator, its operands are words, and a `<<`
      # inside it is a shift rather than a heredoc.
      if (c == "$" && nx == "(") {
        depth++; sw[depth] = bget("W"); sd[depth] = inD; sh[depth] = inH
        ar[depth] = (SC[i + 2] == "("); bk[depth] = 0
        # Heredocs queue per substitution. One opened inside `$(…)` inside an
        # unquoted body must not send the walk back into the outer body, which
        # skipped every command between the two terminators.
        sc[depth] = cur; bs[depth] = hdn; cur = hdn + 1
        bset("W", ""); inw = 0; inD = 0; inH = 0; i++; continue
      }
      # A backtick is the same substitution with a different closer, so it takes
      # the same stack — heredoc queue included.
      # On the close, the substitution was part of a word, so a word is open
      # whatever was there before it: `$(true)#` is one word in bash, and with
      # the old state restored here the `#` started a comment that hid the rest
      # of the line — `cat $(true)# <a key>` named no path at all. A lone
      # substitution now ends as an empty word, which no section matches.
      if (c == "`" && depth > 0 && bk[depth]) {
        emit(); bset("W", sw[depth]); inw = 1; inD = sd[depth]; inH = sh[depth]; hdn = bs[depth]; cur = sc[depth]; depth--; continue
      }
      if (c == "`") {
        depth++; sw[depth] = bget("W"); sd[depth] = inD; sh[depth] = inH
        ar[depth] = 0; bk[depth] = 1; sc[depth] = cur; bs[depth] = hdn; cur = hdn + 1
        bset("W", ""); inw = 0; inD = 0; inH = 0; continue
      }
      if (c == ")" && depth > 0 && !bk[depth] && !inD && !inH) { emit(); bset("W", sw[depth]); inw = 1; inD = sd[depth]; inH = sh[depth]; hdn = bs[depth]; cur = sc[depth]; depth--; continue }
      if (inH) {
        if (c == "\n" && is_term(i, cur)) { i += tlen + 1; cur++; i = next_body(i) }
        continue
      }
      if (inD) { if (c == "\042") inD = 0; else bput("W", c); continue }
      # ANSI-C quoting, decoded, because it is how a name is spelled without
      # its letters: an audit of this change found a dollar-quoted dot passing
      # here after the old whole-text match had refused it. `\u` and `\U` are
      # decoded below 128, which is every character a protected name uses.
      if (c == "$" && nx == "\047") {
        j = i + 2; inw = 1
        while (j <= n) {
          ch = SC[j]
          if (ch == "\047") break
          if (ch == "\\" && j < n) {
            j++; e = SC[j]
            if (e == "x" || e == "u" || e == "U") {
              lim = (e == "x") ? 2 : (e == "u") ? 4 : 8
              h = ""; while (length(h) < lim && index("0123456789abcdefABCDEF", SC[j + 1]) > 0) { j++; h = h SC[j] }
              v = 0; for (k = 1; k <= length(h); k++) v = v * 16 + index("0123456789abcdef", tolower(substr(h, k, 1))) - 1
              bput("W", (v > 0 && v < 128) ? sprintf("%c", v) : "?")
            } else if (e ~ /[0-7]/) {
              v = e + 0; for (k = 0; k < 2 && SC[j + 1] ~ /[0-7]/; k++) { j++; v = v * 8 + SC[j] }
              bput("W", sprintf("%c", v))
            } else if (e == "n") bput("W", "\n")
            else if (e == "t") bput("W", "\t")
            else bput("W", e)
            j++; continue
          }
          bput("W", ch); j++
        }
        i = j; continue
      }
      if (c == "\047") { inS = 1; inw = 1; continue }
      if (c == "\042") { inD = 1; inw = 1; continue }
      # `${HOME}` is one word. The segmenter splits on braces; this must not.
      # Only a plain name is taken whole: `${X:-$(cmd)}` runs `cmd`, so any
      # other expansion is lexed through and its substitution is seen.
      if (c == "$" && nx == "{") {
        j = index(substr(buf, i), "}")
        if (j > 0 && substr(buf, i, j) ~ /^\$\{[A-Za-z_][A-Za-z0-9_]*\}$/) { bput("W", substr(buf, i, j)); inw = 1; i += j - 1; continue }
      }
      # A heredoc: its delimiter is queued and its body entered at the next
      # newline, so words after the delimiter on this line are still read —
      # `cat <<EOF .env` reads the file and ignores stdin. A herestring is not
      # one: `<<<` falls through to the separator branch below.
      if (c == "<" && nx == "<" && SC[i + 2] != "<" && !ar[depth]) {
        emit(); j = i + 2; dash = 0
        while (j <= n && SC[j] == "-") { dash = 1; j++ }
        while (j <= n && SC[j] == " ") j++
        q = SC[j]; if (q == "\047" || q == "\042") j++; else q = ""
        # `<<\EOF` quotes the delimiter as surely as `<<'EOF'` does.
        bq = 0; if (q == "" && SC[j] == "\\") { bq = 1; j++ }
        d = ""
        while (j <= n) {
          ch = SC[j]
          if (q != "" && ch == q) { j++; break }
          if (q == "" && index(" \t\n;&|)<>", ch) > 0) break
          d = d ch; j++
        }
        if (d ~ /^[A-Za-z_][A-Za-z0-9_]*$/) { hdn++; hd[hdn] = d; hdd[hdn] = dash; hdq[hdn] = (q != "" || bq) }
        i = j - 1; continue
      }
      if (c == "\n") {
        emit()
        if (hdn >= cur) i = next_body(i)
        continue
      }
      # A comment is not lexed: `#` starting a word runs to the end of the line.
      if (c == "#" && !inw) { while (i < n && SC[i + 1] != "\n") i++; continue }
      if (index(" \t;&|()<>", c) > 0) { emit(); continue }
      bput("W", c); inw = 1
    }
    emit()
  }

  # The input is the command, then its lowercase: as many lines each, since tr
  # leaves every newline where it was.
  { R[NR] = $0 }
  END {
    N = NR / 2
    for (k = 1; k <= N; k++) bput("C", (k > 1 ? "\n" : "") R[k])
    for (k = N + 1; k <= NR; k++) bput("D", (k > N + 1 ? "\n" : "") R[k])
    cmd = bget("C"); lowc = bget("D")
    # What the walks test, as a class: SEGRE every character the segmenter
    # does, WRDRE every one the word lexer does outside quotes. The suite asks
    # the scan with runs and without them, for every ASCII punctuation mark.
    SEGRE = "[\\\\\047\"$()`<>{};&|\n]"
    WRDRE = "[\\\\\047\"$()`<> \t;&|#\n]"
    lcmap(cmd, lowc)
    runs(lowc, SEGRE, LR, LAT)
    MK = 1; segments(cmd); MK = 0
    ns = split(OUT, SO, "\n"); split(LOW, SL, "\n")
    cnt = 0
    for (k = 1; k <= ns; k++) {
      s = SO[k]
      if (s != "") cnt++
      # Blank: nothing but spaces, which every section passes over.
      if (s ~ /^ *$/) continue
      VSK = (SK[k - 1] == "r"); vb = verb(s)
      print "S" s; print "L" SL[k]; print "V" vb; print "W" verb(SL[k]); print "I" (vb ~ IRE ? interp(vb, s) : "-")
      print "E" (EK[k - 1] == "r" ? "r" : "s"); print "H" (HQ[k - 1] ? 1 : 0)
    }
    print "C" cnt
    VSK = 0
    segments(lowc)
    ns = split(OUT, SO, "\n")
    for (k = 1; k <= ns; k++) {
      s = SO[k]
      if (s ~ /^ *$/) continue
      VSK = (SK[k - 1] == "r"); vb = verb(s)
      print "T" s; print "U" vb; print "J" (vb ~ IRE ? interp(vb, s) : "-")
    }
    buf = cmd
    command_words()
  }'
  awk -v u8="$1" -v IRE="^($interpreters)\$" -f /dev/fd/4 4<<<"$prog" <<<"$cmd"$'\n'"$lower"
}
# Collapses `.` and `..` in an absolute path without asking the filesystem, so
# a path whose directory does not exist can still be compared against a prefix.
# Used only when physical resolution is impossible; symlinks stay a physical
# question and keep the physical answer wherever the directory is really there.
# The answer is put in $normalized rather than printed: a command substitution
# starts a process, once for every target of a delete. The names kept are held
# in a list and joined once; adding each to the path so far copied the path for
# every name, and one target of 260 kilobytes took the shell forty seconds.
normalize() {
  local seg d=0 IFS
  local -a segs keep
  # An absolute path with no `.`, `..` or empty name in it, and no newline,
  # where `read` would stop, is its own answer.
  case "$1" in
    *//* | */. | */./* | */.. | */../* | */ | *$'\n'*) ;;
    /*) normalized="$1"; return 0 ;;
  esac
  IFS=/ read -ra segs <<<"$1"
  for seg in "${segs[@]}"; do
    case "$seg" in
      ''|.) ;;
      ..) [ "$d" -eq 0 ] || d=$((d - 1)) ;;
      *) keep[d]="$seg"; d=$((d + 1)) ;;
    esac
  done
  IFS=/
  normalized="/${keep[*]:0:d}"
}


# `dirname` and `basename` of an absolute path, by the shell: $parent and $base.
# Only the directory `cd` lands in is read from $parent, and every spelling of
# it lands in the same one. One difference, kept on purpose: `dirname` and
# `basename` could not be started on an argument longer than the system passes
# to a program, and the old guard read that failure as a path outside the
# scratchpad and refused; the shell has no such limit, so an over-long target
# inside the scratchpad now resolves there and passes, which is what it is.
#
# Whether it ends in a slash is asked of its last character: `${p%/}` tries
# every ending of the path in turn, a second for a target of 260 kilobytes.
path_split() { # $1 = an absolute path
  local p="$1"
  while [ "${#p}" -gt 1 ] && [ "${p: -1}" = / ]; do p="${p%/}"; done
  if [ "$p" = / ]; then parent=/; base=/; return 0; fi
  base="${p##*/}"
  p="${p%/*}"
  while [ "${#p}" -gt 1 ] && [ "${p: -1}" = / ]; do p="${p%/}"; done
  [ -n "$p" ] || p=/
  parent="$p"
}

# Where absolute path $1 leads, into $resolved, as the kernel would follow it.
#
# `cd -P`, because a plain `cd` collapses `..` by the text: `$SCRATCH/l/../x`,
# with `l` a link to a home folder, resolved inside the scratchpad while the
# kernel followed the link and deleted beside its target. A directory that does
# not exist yet is resolved through the nearest one that does, so /tmp/new/x is
# /private/tmp/new/x on macOS rather than an unmatched /tmp. And a link to a
# folder is judged where it points: `rm -rf link/` and `find -L link -delete`
# delete through it, so the link's own place says nothing.
resolve_path() { # $1 = an absolute path
  local p rest="" d=""
  path_split "$1"
  # `x/..` names the folder above x, which `find x/.. -delete` empties.
  case "$base" in . | ..) parent="$1"; base="" ;; esac
  # In this shell, not in a `$(cd … && pwd -P)`: a process for every target
  # outlasted the hook on a long list. The caller goes back to the project.
  if cd -P "$parent" 2>/dev/null; then
    resolved="${PWD%/}${base:+/$base}"
  else
    normalize "$1"; p="$normalized"
    until [ -d "$p" ]; do path_split "$p"; rest="/$base$rest"; p="$parent"; done
    if cd -P "$p" 2>/dev/null; then d="$PWD"; else d=""; fi
    resolved="${d%/}$rest"
  fi
  if [ -L "$resolved" ] && [ -d "$resolved" ]; then
    if cd -P "$resolved" 2>/dev/null; then resolved="$PWD"; else resolved=""; fi
  fi
  return 0
}

# Whether delete target $1 names temp space through a variable. Sets $vt to
# `temp` when it does, to `path` with the target spelled out in $var_path when
# the variable holds a literal path to judge as one, and to nothing otherwise.
#
# A variable is read only when this command gave it its value: `$TMPDIR` when
# nothing here assigns it, or a name assigned once, at the start of a statement,
# before its first use, from `mktemp` (no template, `-t`, or a template in temp
# space), from `$TMPDIR/…` or from a literal path. Any other mention of the
# name — `read d`, `for d in`, `d=$HOME/dev` again, `${d%/*}` — and it is unknown.
#
# What a variable cannot promise is a value: `mktemp` can fail, and an
# assignment inside `( … )` or a pipe is gone after it. Empty, `$d/name` is
# `/name`, so a target is refused whose first name below the variable exists at
# the root, or carries a glob: `"$d"/*` is `/*` then.
var_ref='^\$([[:alpha:]_][[:alnum:]_]*|\{[[:alpha:]_][[:alnum:]_]*\})(/.*)?$'
mk_call='mktemp( +-[dqu]+)*( +-[dqu]*t +[A-Za-z0-9._-]+)?( +-[dqu]+)*( +"?(\$TMPDIR|\$\{TMPDIR\}|\$\{TMPDIR:?-(/private)?/tmp\}|(/private)?/tmp)/[A-Za-z0-9._-]+"?)?'
fresh_value='^("\$\('"$mk_call"'\)"|\$\('"$mk_call"'\)|`'"$mk_call"'`)'
tmpdir_value='^"?(\$TMPDIR|\$\{TMPDIR\}|\$\{TMPDIR:?-(/private)?/tmp\})((/[A-Za-z0-9._-]+)*)"?'
literal_value='^"?((/[A-Za-z0-9._+-]+)+)/?"?'
statement_end=$'^[[:space:]]*([;&|\n]|$)'
statement_start=$'(^|[;&\n]|(^|[[:space:]])(then|do|else|\\{))[[:space:]]*$'
link_verb='^(ln|gln|link|glink|mklink)$'
copy_verb='^(cp|gcp)$'
copy_link='(^|[[:space:]])(-[[:alpha:]]*s[[:alpha:]]*|--symbolic-link)([[:space:]=]|$)'
install_verb='^(install|ginstall)$'
install_link='(^|[[:space:]])(-[[:alpha:]]*l[[:alpha:]]*|--symbolic-link)([[:space:]=]|$)'
alnum='[[:alnum:]]'
# Temp space, as resolve_path spells it: the second group is the first name
# below a root. On macOS /tmp is /private/tmp, and the per-user temp folder
# that $TMPDIR names is /private/var/folders/<x>/<y>/T.
case "$os" in
  Darwin) temp_space='^/private/(tmp|var/folders/[^/]+/[^/]+/T)/([^/]+)' ;;
  *) temp_space='^/(tmp)/([^/]+)' ;;
esac
var_uses() { # $1 = a name; 0 when every mention is a read or the one assignment
  local name="$1" rest="$cmd" seen="" m before tail reads=0 v
  local re="(^|[^[:alnum:]_])$name([^[:alnum:]_]|\$)"
  var_kind=""
  while [[ $rest =~ $re ]]; do
    m="${BASH_REMATCH[0]}"
    before="$seen${rest%%"$m"*}${BASH_REMATCH[1]}"
    tail="${BASH_REMATCH[2]}${rest#*"$m"}"
    seen="$before$name"; rest="$tail"
    if [[ $before == *'$' ]] || { [[ $before == *'${' ]] && [[ $tail == '}'* ]]; }; then
      reads=$((reads + 1)); continue
    fi
    [ "$name" != TMPDIR ] && [ -z "$var_kind" ] && [ "$reads" -eq 0 ] || return 1
    [[ $tail == =* ]] && [[ $before =~ $statement_start ]] || return 1
    v="${tail#=}"
    if [[ $v =~ $fresh_value ]]; then var_kind=fresh; var_base=""
    elif [[ $v =~ $tmpdir_value ]]; then var_kind=tmpdir; var_base="${BASH_REMATCH[3]}"
    elif [[ $v =~ $literal_value ]]; then var_kind=path; var_base="${BASH_REMATCH[1]}"
    else return 1; fi
    # The value is not a mention: `d=$(mktemp -d)` names `d` twice.
    m="${BASH_REMATCH[0]}"; rest="${v:${#m}}"; seen="$seen=$m"
    [[ $rest =~ $statement_end ]] || return 1
  done
  [ "$name" = TMPDIR ] || [ -n "$var_kind" ]
}
var_target() { # $1 = a delete target
  local t="$1" name rest first
  vt=""
  # The gate has already made the rest of the word plain: no expansion, no glob.
  [[ $t =~ $var_ref ]] || return 0
  name="${BASH_REMATCH[1]#\{}"; name="${name%\}}"; rest="${BASH_REMATCH[2]}"
  case "$rest/" in */../*) return 0 ;; esac
  var_uses "$name" || return 0
  if [ "$name" = TMPDIR ]; then var_kind=tmpdir; var_base=""
  elif [ "$var_kind" = tmpdir ]; then var_uses TMPDIR || return 0; var_kind=tmpdir
  fi
  if [ "$var_kind" = path ]; then vt=path; var_path="$var_base$rest"; return 0; fi
  case "$var_base/" in */../*) return 0 ;; esac
  # The first name below the variable, and below $TMPDIR for one built on it.
  for first in "$rest" "$var_base"; do
    [ -n "$first" ] || continue
    first="${first#"${first%%[!/]*}"}"; first="${first%%/*}"
    [ -e "/$first" ] && return 0
  done
  if [ "$var_kind" = tmpdir ]; then
    first="$var_base$rest"; first="${first#"${first%%[!/]*}"}"; first="${first%%/*}"
    [[ $first =~ $alnum ]] || return 0
  fi
  vt=temp
}

# What `sed -E "s#$example_text# #g"` made of one line, into $stripped_line:
# every example name, with the character after it, becomes a space. Every match
# starts with `.env`, which cannot overlap itself, so the line is cut once
# before each `.env` and a match can only start a piece. Each piece is asked
# with the character that follows it — the `.` of the next `.env`, or the end
# of the line — so `$` holds only where sed's did; the longest match there is
# taken, as sed takes it, and a piece without one is kept whole. Searching the
# remainder of the line again for every `.env` in it was quadratic.
strip_examples() { # $1 = one line
  local line="$1" p probe f i=0 n=0 m
  local -a frag parts kept
  case "$line" in
    *.env*) ;;
    *) stripped_line="$line"; return 0 ;;
  esac
  # Cut at every `.` and start a new piece at each fragment that begins with
  # `env`: that is where a `.env` stands. Word splitting is linear, where bash
  # 3.2's `${line//.env/…}` was quadratic in the matches, in any locale. The `x`
  # keeps a last fragment that is empty, which a split would drop.
  bytes_on
  set -f
  IFS=.
  frag=(${line}x)
  unset IFS
  set +f
  bytes_off
  m=${#frag[@]}
  frag[m - 1]="${frag[m - 1]%x}"
  p="${frag[0]}"; i=1
  while [ "$i" -lt "$m" ]; do
    f="${frag[i]}"; i=$((i + 1))
    case "$f" in
      env*) parts[n]="$p"; n=$((n + 1)); p=".$f" ;;
      *) p="$p.$f" ;;
    esac
  done
  parts[n]="$p"
  i=0 n=0
  # The first piece is what comes before the first `.env`, empty when the line
  # starts with one, and is kept as it is. What is kept goes into an array and
  # is joined once: added to a string a piece at a time, it was copied whole for
  # every piece.
  kept[0]="${parts[0]}"; i=1; n=1
  while [ "$i" -lt "${#parts[@]}" ]; do
    p="${parts[i]}"; i=$((i + 1))
    if [ "$i" -lt "${#parts[@]}" ]; then probe="$p."; else probe="$p"; fi
    if [[ $probe =~ $example_here ]]; then
      kept[n]=" ${p:${#BASH_REMATCH[0]}}"
    else
      kept[n]="$p"
    fi
    n=$((n + 1))
  done
  printf -v stripped_line '%s' "${kept[@]}"
}

# What `sed -E "s#$reader_action# #g"` made of one segment, into $acts. Each
# match is the leftmost one, and its text first occurs where it matched: a match
# that starts with a space is a match wherever that text stands, and one that
# starts at `-` matched at the start of the line. After the first, sed no longer
# lets `^` match, and neither does the `x` set before the rest here.
strip_readers() { # $1 = one segment
  local rest="$1" probe out="" m pre lead=""
  while :; do
    probe="$lead$rest"
    [[ $probe =~ $reader_action ]] || break
    m="${BASH_REMATCH[0]}"
    pre="${probe%%"$m"*}"
    out="$out${pre#"$lead"} "
    rest="${probe#*"$m"}"
    lead=x
  done
  acts="$out$rest"
}


# An interpreter handed a file reads it; an interpreter handed inline code can do
# anything, so the two are judged apart rather than the name being trusted. Only
# section 3b asks this now; sections 1b and 3b used to carry a copy of the list
# each — two sources for one contract, kept in step by nothing but attention.
# `npx` takes `-c`, which is inline shell exactly like `sh -c`, so it belongs on
# this list for the same reason `sh` does. The wrapper forms — `pnpm exec` and
# its neighbours — are handled in `verb` instead, because there the command is
# a word in the line rather than a string to be read.
interpreters='node|python|python2|python3|ruby|perl|php|osascript|bash|sh|zsh|deno|bun|npx'

# --- 1. Machine config and credential stores ------------------------------
#
# **Sections 1 and 2 look redundant and are not.** Where a filesystem sandbox is
# switched on, every probe below is already refused by the kernel, from a layer
# no string can be spelled around — so reading this file there, the obvious
# conclusion is that these two sections duplicate the platform and should go.
#
# They do not duplicate it anywhere the sandbox is off, which is the default and
# is where most installs run. There, an inline interpreter reading a private key
# is matched by nothing else: not by the deny rules, which match a command's
# shape rather than what it opens, and not by section 3, which is about
# deletion. These sections are the only thing standing between the two.
#
# Deleting them on duplication grounds turns no test in this repository red. The
# corpus asserts the refusal, and the refusal still happens — from a layer the
# consumer does not have.

# Refusing rather than letting the clock decide, and ahead of every section that
# walks segments, which since sections 1 and 2 do is all of them. Every segment
# used to cost a few processes — an awk for its verb, greps after it — so 3 KB
# carrying 500 substitutions took 23 s. Not only that, which this comment said
# for months: macOS awk builds a string a character at a time, which costs per
# byte, so a single flat 200 KB command took about 18 s on an idle machine, and
# passes the timeout with no segment cap to stop it. The hook's timeout is 15
# seconds, and a guard killed by SIGTERM runs neither its checks nor its EXIT
# trap, so above roughly 300 segments every rule in this file silently stopped
# applying.
#
# Now the segments cost the shell's tests and no process, and the awk walks the
# command twice rather than seven times. Measured side by side on one machine
# under the same heavy load: 99 flat segments half a second against 15 s, and a
# flat 200 KB command 64 s against 143 s — still past the timeout, so that limit
# is narrowed, not closed.
#
# 100 is two orders of magnitude above real work — `ls -la` is one segment, a
# pipeline with a substitution is four, the largest thing measured here was six.
# Lower this before adding per-segment work, and re-measure with a protected
# name in the command, which sends section 1 into its walk. A command past it is
# a generated payload, and the answer to one is to refuse and let a person split
# it, not to check half of it and report success.
MAX_SEGMENTS=100
# The scan, read into arrays: for the segments of the command, seg_of, seg_low,
# seg_verb, seg_lverb and seg_input; for those of its lowercase, lseg_of,
# lseg_verb and lseg_input; and word_of. Split on newlines by the shell itself:
# every line carries its letter, so none is empty and none is lost.
#
# Whether this shell reads UTF-8 is whether `tr` did: they share the locale.
utf8_probe=$'\303\251'
u8=""
[ "${#utf8_probe}" -ne 1 ] || u8=1
facts="$(scan "$u8")"
# A scan that ran printed its C line, whatever the command. None means awk read
# no program or stopped short and still exited 0; the trap refuses, where an
# empty list of facts would pass the command unread.
case $'\n'"$facts" in *$'\n'C*) ;; *) exit 1 ;; esac
set -f
IFS=$'\n'
fact_lines=($facts)
unset IFS
set +f
n=0 m=0 words_n=0 seg_count=0
for fact in "${fact_lines[@]}"; do
  case "$fact" in
    C*) seg_count="${fact#C}" ;;
    S*) n=$((n + 1)); seg_of[n]="${fact#S}" ;;
    L*) seg_low[n]="${fact#L}" ;;
    V*) seg_verb[n]="${fact#V}" ;;
    W*) seg_lverb[n]="${fact#W}" ;;
    I*) seg_input[n]="${fact#I}" ;;
    E*) seg_end[n]="${fact#E}" ;;
    H*) seg_hq[n]="${fact#H}" ;;
    T*) m=$((m + 1)); lseg_of[m]="${fact#T}" ;;
    U*) lseg_verb[m]="${fact#U}" ;;
    J*) lseg_input[m]="${fact#J}" ;;
    X*) words_n=$((words_n + 1)); word_of[words_n]="${fact#X}" ;;
  esac
done
if [ "${seg_count:-0}" -gt "$MAX_SEGMENTS" ]; then
  deny "This command holds $seg_count separate segments and the guard checks at most $MAX_SEGMENTS. Past that it cannot finish inside its own timeout, and a guard that runs out of time does not deny — it stops applying entirely. Split the command, or write it to a script and run that."
fi

# Where a path is judged: the words a command is handed, never its text.
#
# Sections 1 and 2 used to grep the whole command line for a protected name, so
# a name refused the command wherever it stood — as the file `cat` is about to
# open, and equally as a word in a commit message, an issue body, a `sed`
# expression or a source file being written through a heredoc. Sections 3a and
# 3a-bis had that defect first and were narrowed to what executes; these were
# the last whole-text matchers left. What it cost was not only the refusals: a
# host project agent refused for adding two of these names to a deny list in
# its own source moved the same edit into a script file, which this guard does
# not read, and ran that. A false refusal is what teaches the walk-around.
#
# So a name is judged in one of two ways.
#
#   * As a word. The whole command is lexed into the words the shell hands
#     over, quotes removed, and a word is refused only when it *is* the path:
#     the whole word, after an optional `NAME=` or `--flag=`. `$(…)` and
#     backticks are lexed as commands of their own, inside double quotes too,
#     and a redirect target is a word of its own. A heredoc body is not read
#     here, though words after its delimiter on the same line are.
#
#     Lexed from the command rather than from `segments`, on purpose. The
#     segmenter splits inside quotes at `<`, `>`, `$(` and backticks, which is
#     right for finding verbs and wrong for finding words: a segment that starts
#     with the tail of a quoted string opens a quote that never closes, and the
#     path after it disappears into it. `grep KEY "$(pwd)" .env` was allowed
#     that way in the first draft of this change, which an audit caught.
#
#   * As text, for code that has no words to read. Inline interpreter code —
#     an inline-code flag, a heredoc or herestring to an interpreter, `eval`, an
#     `awk` program — and an interpreter handed no file, which reads its code
#     from stdin (`echo … | bash`). An inline read of a private key is the case
#     the section-1 note below says nothing else catches, so the name is matched
#     loosely there, as it always was. That keeps one false refusal on purpose:
#     inline code that only *writes* a name is refused too, and its denial says
#     to put that text into a file with the Edit or Write tool instead.
#
# The silence this trades for: a name that reaches a command some other way than
# as a word — assembled from variables, or read from a file — exactly as before.

# Words that consume the rest of a command as code. `-c`, `-e` and `-E` are the
# common ones; `-p` (node, bun, perl), `-r` (php) and the long and subcommand
# spellings were missed by the first draft of this change, which an audit
# caught: each was refused before it and allowed after. Short bundles only, up
# to three letters, so a long single-dash flag such as `-Werror` is not one.
inline_flag='(^|[[:space:]])(-[a-z]?[a-z]?[cepr]|--eval|--print|--command|eval)([[:space:]"'"'"'=]|$)'

# The three protected classes, as whole words. Lowercase throughout, because the
# filesystem this runs on is case-insensitive — see the note on section 1 below.
word_prefix='^(-{0,2}[a-z0-9_-]+=)?'
etc_word="${word_prefix}"'(/etc|/private/etc|/private/var/root|/var/root|/var/db)(/.*)?$'
home_word="${word_prefix}"'(~|\$home|\$\{home\})/(\.(ssh|aws|gnupg|kube|docker|npmrc|netrc|git-credentials)|library/(keychains|cookies|messages|mail|safari|accounts|suggestions|autosave information))(/.*)?$'
secret_word="${word_prefix}"'(.*/)?(\.env(\.[a-z0-9_-]+)?|credentials\.json|id_rsa|id_ed25519|id_ecdsa|\.pem|\.p12|\.pfx|\.jks|\.keystore|\.npmrc|\.netrc|\.git-credentials)$'
# The example files a project commits on purpose. Exempt one at a time: the old
# test exempted a whole command when any of them appeared anywhere in it, so
# `cat .env .env.example` passed.
example_word='(^|/|=)\.env\.(example|sample|template)$'

# And the same three, loosely, for code.
etc_text='(^|[[:space:]"'"'"'=])(/etc|/private/etc|/private/var/root|/var/root|/var/db)(/|[[:space:]"'"'"']|$)'
home_text='(^|[[:space:]"'"'"'=])(~|\$home|\$\{home\})/(\.(ssh|aws|gnupg|kube|docker|npmrc|netrc|git-credentials)|library/(keychains|cookies|messages|mail|safari|accounts|suggestions|autosave information))([/[:space:]"'"'"']|$)'
secret_text='(^|[/[:space:]"'"'"'])((\.env(\.[a-z0-9_-]+)?)|credentials\.json|id_rsa|id_ed25519|id_ecdsa|\.pem|\.p12|\.pfx|\.jks|\.keystore|\.npmrc|\.netrc|\.git-credentials)([/[:space:]"'"'"']|$)'
example_text='\.env\.(example|sample|template)([/[:space:]"'"'"']|$)'

example_here="^$example_text"
interpreter_word="^($interpreters)\$"

etc_hit=""; home_hit=""; secret_hit=""; inline_hit=""

# Whether text $1 holds a name one of the three classes spells out — what each
# of their patterns cannot match without. Text holding none is passed over
# before any regular expression is asked of it: a command of thousands of
# words, or a long heredoc, then costs a glob each and not three patterns.
names_one() {
  case "$1" in
    *"/etc"* | *"/var/root"* | *"/var/db"* | *"~/"* | *'$home'* | *'${home}'* | *".env"* | \
      *"credentials.json"* | *"id_rsa"* | *"id_ed25519"* | *"id_ecdsa"* | *".pem"* | *".p12"* | \
      *".pfx"* | *".jks"* | *".keystore"* | *".npmrc"* | *".netrc"* | *".git-credentials"*) return 0 ;;
  esac
  return 1
}

# Each word that names one, against the three classes, whole, as `grep -x` read
# the list: by the shell up to 64 such words, and past that by the greps that
# read it before, since the shell compiles each pattern again for every word.
k=0 nnamed=0
while [ "$k" -lt "$words_n" ]; do
  k=$((k + 1)); w="${word_of[k]}"
  names_one "$w" || continue
  nnamed=$((nnamed + 1)); named_word[nnamed]="$w"
done
k=0
if [ "$nnamed" -le 64 ]; then
  while [ "$k" -lt "$nnamed" ]; do
    k=$((k + 1)); w="${named_word[k]}"
    if [[ $w =~ $etc_word ]]; then etc_hit=yes; fi
    if [[ $w =~ $home_word ]]; then home_hit=yes; fi
    if [[ $w =~ $secret_word ]] && ! [[ $w =~ $example_word ]]; then secret_hit=yes; fi
  done
else
  words="$(printf '%s\n' "${named_word[@]}")"
  grep -qxE "$etc_word" <<<"$words" && etc_hit=yes
  grep -qxE "$home_word" <<<"$words" && home_hit=yes
  # Counted, not piped into a quiet grep: that one quits at its first line, the
  # first `grep` dies writing a long list to it, and under pipefail the pipe
  # reads false and a list of secrets passed.
  secrets="$(grep -xE "$secret_word" <<<"$words" || :)"
  [ -z "$secrets" ] || [ "$(grep -cvE "$example_word" <<<"$secrets" || :)" -eq 0 ] || secret_hit=yes
fi

# The code path asks of the lowercase command, a line at a time as `sed` and
# `grep` read it, with each example name made a space first. A line holding
# none of the names is passed over, as a word is above.
text_etc=""; text_home=""; text_secret=""
set -f
IFS=$'\n'
lower_lines=($lower)
unset IFS
set +f
k=0
while [ "$k" -lt "${#lower_lines[@]}" ]; do
  line="${lower_lines[k]}"; k=$((k + 1))
  names_one "$line" || continue
  strip_examples "$line"
  if [[ $stripped_line =~ $etc_text ]]; then text_etc=yes; fi
  if [[ $stripped_line =~ $home_text ]]; then text_home=yes; fi
  if [[ $stripped_line =~ $secret_text ]]; then text_secret=yes; fi
done
# It runs only when a protected name appears in the command at all — which
# almost no command does — and then asks whether any segment runs code.
if [ -n "$text_etc$text_home$text_secret" ]; then
  j=0
  while [ "$j" -lt "$m" ]; do
    j=$((j + 1)); v="${lseg_verb[j]}"
    code=""
    # The code is read from the whole command, not from this segment: the
    # segmenter splits inside quotes at `<` and `>`, so `getline < "x"` in an
    # awk program, or a comparison in inline Python, leaves the rest of the
    # program in a segment of its own.
    case "$v" in
      eval|awk|gawk|mawk|nawk) code="$lower" ;;
    esac
    if [ -z "$code" ] && [[ $v =~ $interpreter_word ]]; then
      if [[ ${lseg_of[j]} =~ $inline_flag ]] || [[ ${lseg_of[j]} == *'<<'* ]]; then
        code="$lower"
      # Handed no file, an interpreter reads its code from stdin.
      elif [ "${lseg_input[j]}" = stdin ]; then
        code="$lower"
      fi
    fi
    [ -n "$code" ] || continue
    # The code is the whole command, so what it names is what the lines above
    # found, for this segment and every one after it.
    if [ -n "$text_etc" ]; then etc_hit=yes; inline_hit=yes; fi
    if [ -n "$text_home" ]; then home_hit=yes; inline_hit=yes; fi
    if [ -n "$text_secret" ]; then secret_hit=yes; inline_hit=yes; fi
    break
  done
fi

inline_note=""
[ -n "$inline_hit" ] && inline_note=" It was named inside inline interpreter code, where a path cannot be told from text, so it is refused even when the code only writes the name. To put text that names one into a file, use the Edit or Write tool."

# 1a. Secrets and machine config: no access at all, read included — the risk here
#     is exfiltration, and `cat` is as dangerous as `rm`.
if [ -n "$etc_hit" ]; then
  deny "Access to a system config directory (/etc, /private/etc, /var/root, /var/db) is not allowed.$inline_note"
fi

# Section 1b lived here: deny-by-default over the system trees, admitting a
# system path only when the segment's verb was on a list of sixty-nine readers.
# It was the largest thing in this file — a hundred and forty lines, and most of
# the reason the segmenter has to resolve heredocs, ANSI-C quotes and arithmetic
# at all. It was retired by the decision that moved this class of check to the
# platform, and the reason is worth keeping.
#
# The list was the attack surface. Of the eight published pre-execution-matching
# bypasses of Claude Code, every one is against a command on the safe list, and
# five of those eight — `echo`, `rg`, `find`, `sed`, `cd` — were on ours. A
# reader list several times longer than the one that produced those CVEs, with a
# hand-written awk lexer behind it rather than a parser, is not a smaller version
# of the same defence. It is the same defence with more rows.
#
# And it was paid for daily. Nine of the entries in this file's own history of
# false refusals come from this section and the segmenter it required: a commit
# message with a blank line in it, a directory name read as a command, a shell
# function definition, `cases.tsv` read as a verb. The asymmetry argument said
# each miss costs exactly one refused command — true, and it kept being paid,
# six times in one day, all to the person working on the guard. The last one
# refused the command that deleted this section, for naming the directories it
# used to protect.
#
# What replaces it is not nothing. Writes into the system trees are denied for
# the Edit and Write tools by `hooks/permissions.json`, which is machinery
# rather than prose; the platform never auto-approves them and prompts on
# anything it cannot parse; and a filesystem write scope enforced by the kernel
# is the only form of this that has never been bypassed. Section 1a above still
# refuses the directories where reading is itself the risk.
#
# The `cd` check went with it, four lines lower: refusing an absolute `cd`
# outside the project only ever mattered as a way of reaching the trees 1b
# guarded, and `cd` bypasses are their own CVE row.

# Credential and personal-data stores under the home folder: no access at all,
# read included. The `~/Library` entries are as sensitive as `~/.ssh` and are
# reached by ordinary tools rather than by anything that looks like an attack —
# `cat ~/Library/Keychains/login.keychain-db` is one `cat`.
#
# Case-insensitive, like the branch beside it, and that was the one difference
# between them for as long as both existed. macOS's default filesystem is
# case-insensitive, so a capital letter opened exactly the same file and this
# half allowed it: the lowercase spelling of the AWS credential file was refused
# and the uppercase one was matched by nothing at all — section 2 carries only
# the `.json` credential name, and that file has no extension.
#
# Paths and filenames are matched without regard to case throughout this file;
# flags are not. `git branch -D` a few lines down is matched against `$cmd`
# deliberately, because `-d` and `-D` are different commands. Both rules have a
# case in `cases.tsv` now, so neither can be "tidied" into the other.
if [ -n "$home_hit" ]; then
  deny "Access to a credential or personal-data store under the home folder (~/.ssh, ~/.aws, ~/Library/Keychains, ~/Library/Cookies, ~/Library/Messages, ...) is not allowed.$inline_note"
fi

# --- 2. Secrets: read/print .env, credentials, keys, tokens, certs -------
# Judged with sections 1a and 1c, in the segment walk above.
if [ -n "$secret_hit" ]; then
  deny "Reading or printing secret files (.env, credentials.json, private keys, certs, tokens) is not allowed.$inline_note"
fi

# --- 3. Destructive operations --------------------------------------------
# 3a. The destructive git verbs — behind a global option, and only there.
#
# This section used to repeat the deny-list: every one of these verbs, matched
# against the whole command. That cost more than it bought.
# `hooks/permissions.json` already refuses each of them, and a deny rule applies
# in **every** permission mode, including bypassPermissions — this file claimed
# the opposite for months, and the claim was load-bearing until it was checked
# against the platform's own documentation.
#
# What a deny rule cannot do is match a subcommand sitting behind git's global
# options, because permission rules match by prefix: `git -C <path> reset --hard`
# does not begin with `git reset`. Measured, not assumed — that form is refused
# here and by nothing else. So that form is what stays, and the plain one goes
# back to the layer that already had it.
#
# What the duplication cost: three false refusals in a single day, each a command
# whose *text* named a destructive verb — a commit message, a pull-request title,
# and a search across this repository's own files. Requiring the option run
# removes nearly all of that, because prose does not spell `git -C <path>`.
#
# `+` rather than `*` is the entire change, and it is worth reading twice: with
# `*` the option run was optional, which is what made this match the plain form.
#
# And it is judged per segment, skipping a segment whose verb only carries text.
# Prose does spell `git -C <path>` once it is a script being edited: a `sed`
# rewriting a line of `tools/tidy.sh` that held `git -C "$root" branch -D` was
# refused, and so was the command reproducing that refusal.
#
# The skip holds only when **every** segment's verb is one of those, `git` or
# `cd`. Text skipped in one segment can run in the next — `echo '…' | sh`, a
# file written then run, `xargs env`, a `gh` alias — and three audit rounds
# each found runners a list of runners had missed (`ksh`, `SH` on a
# case-insensitive disk, `python3.12`). So nothing names runners: any verb not
# known to carry text, an empty one included, turns the skip off, and a word
# missing from the list costs a false refusal, never a pass. What stays unread
# is GNU `sed`'s `e` flag, and a file written in one call and run in a later
# one, which the Edit tool can do as well and no Bash guard sees.
gitpre='git([[:space:]]+(-c[[:space:]]*[^[:space:]]+|-C[[:space:]]*[^[:space:]]+|--git-dir[= ][^[:space:]]+|--work-tree[= ][^[:space:]]+|--no-pager|--paginate|--bare))+'
# `tracker.sh` is the tracker seam a skill files through instead of `gh`: its
# `--title` and `--search` are prose, and none of its ops runs an argument.
text_verbs='echo|printf|grep|egrep|fgrep|rg|sed|jq|gh|tracker\.sh|cat|head|tail'
text_verb_word="^($text_verbs)\$"
text_or_git_word="^($text_verbs|git|cd)\$"
alias_set='[[:space:]]alias[[:space:]]+(set|import)'
git_file='\.git/|\.githooks|\.gitconfig|\.gitmodules'
own_runner='(^|[[:space:]])path=|(^|[[:space:]"'"'"'])tracker\.sh|/('"$text_verbs"')([[:space:]"'"'"']|$)'
git_reset="$gitpre"'[[:space:]]+reset[[:space:]]+.*--hard'
git_push="$gitpre"'[[:space:]]+push[[:space:]]+.*(--force([^-]|$)|--force-with-lease|-f([[:space:]]|$))'
git_clean="$gitpre"'[[:space:]]+clean[[:space:]]+.*-[a-z]*f'
git_filter="$gitpre"'[[:space:]]+filter-branch'
git_checkout="$gitpre"'[[:space:]]+(checkout|restore)[[:space:]]+([^|;&]*[[:space:]])?\.\.?/*([[:space:]]|$)'
git_branch="$gitpre"'[[:space:]]+branch[[:space:]]+([^|;&]*[[:space:]])?-[a-zA-Z]*D'
git_ref="$gitpre"'[[:space:]]+(update-ref|symbolic-ref)[[:space:]]+([^|;&]*[[:space:]])?(-d([[:space:]]|$)|--delete)'
git_hit=""
skip_text=yes others=0 own=""
i=0
while [ "$i" -lt "$n" ]; do
  i=$((i + 1)); seg_lower="${seg_low[i]}"; v="${seg_lverb[i]}"
  [ "$v" = cd ] || others=$((others + 1))
  [[ $v =~ $text_or_git_word ]] || skip_text=""
  [[ $seg_lower =~ $alias_set ]] && skip_text=""
  # A file git runs, written by `sed -i` and run by the `git` beside it.
  [[ $seg_lower =~ $git_file ]] && skip_text=""
  # A text verb that may be a file this command wrote (`sed -i`, `>`, `cp`) — run by
  # a path, under PATH=, or the repo's own seam — is text only if it runs alone.
  [[ $seg_lower =~ $own_runner ]] && own=yes
done
[ -n "$own" ] && [ "$others" -gt 1 ] && skip_text=""
i=0
while [ "$i" -lt "$n" ]; do
  i=$((i + 1)); seg_lower="${seg_low[i]}"
  [ -n "$skip_text" ] && [[ ${seg_lverb[i]} =~ $text_verb_word ]] && continue
  if [[ $seg_lower =~ $git_reset ]] \
    || [[ $seg_lower =~ $git_push ]] \
    || [[ $seg_lower =~ $git_clean ]] \
    || [[ $seg_lower =~ $git_filter ]] \
    || [[ $seg_lower =~ $git_checkout ]] \
    || [[ ${seg_of[i]} =~ $git_branch ]] \
    || [[ $seg_lower =~ $git_ref ]]; then
    git_hit=yes
  fi
done
if [ -n "$git_hit" ]; then
  deny "A destructive git verb behind a global option (git -C, --git-dir, --work-tree, ...). The deny-list matches by command prefix and cannot see this form, so it is refused here. The plain spelling is refused by the deny-list instead."
fi

# 3a-bis. Destructive SQL, judged where something could execute it. No other
# layer carries these at all: there is no deny rule for SQL and the sandbox does
# not read statements.
#
# This matched the whole command line until it was measured, and the same defect
# 3a was shrunk to remove had simply moved here: a statement is a statement to a
# regex whether it sits behind a client or inside a sentence about the rule. In
# one session it refused a search of this repository, a batch of the guard's own
# test cases, and the command filing the issue that describes it — three
# refusals of the guard documenting itself.
#
# So the same shape as 3a: the segment has to be running a client. The list is
# the clients a person actually pipes a statement into, and it composes with the
# container unwrapping above, so `docker exec pg psql -c ...` is judged as
# `psql`.
#
# The silence this trades for: a statement reaching a client the list does not
# name, and `echo "..." | psql`, where the statement and the client are in
# different segments. Both are in the corpus as allow cases, so they are claims
# rather than gaps somebody discovers.
sql_clients='psql|mysql|mariadb|sqlite3|mongo|mongosh|redis-cli|clickhouse-client|cockroach|pgcli|mycli|usql'
sql_client_word="^($sql_clients)\$"
# `\b` is a word boundary to grep and not to the shell, so it is spelled out: no
# letter, digit or underscore on that side, or the end of the text.
sql_drop='(^|[^[:alnum:]_])drop[[:space:]]+(table|database|schema)([^[:alnum:]_]|$)'
sql_truncate='(^|[^[:alnum:]_])truncate[[:space:]]+table([^[:alnum:]_]|$)'
sql_hits=""
i=0
while [ "$i" -lt "$n" ]; do
  i=$((i + 1))
  [[ ${seg_verb[i]} =~ $sql_client_word ]] || continue
  seg_lower="${seg_low[i]}"
  [[ $seg_lower =~ $sql_drop ]] \
    || [[ $seg_lower =~ $sql_truncate ]] \
    || continue
  sql_hits=yes
done
if [ -n "$sql_hits" ]; then
  deny "Destructive SQL (DROP TABLE/DATABASE/SCHEMA, TRUNCATE TABLE) handed to a database client is always denied."
fi

# `update-ref` and `symbolic-ref` are plumbing: they remove a ref with none of
# the checks porcelain applies, so `-d` there is dangerous whatever it names.
# Nothing else was added, and a wider version was tried and withdrawn.
#
# For one day this file also carried a section 3c: deny-by-default over
# `stage/v*`, `refs/promote/*` and `refs/tags/v*`, written after a reserved
# stage branch was deleted from a session. It was removed on the owner's
# instruction, and the reason is worth keeping.
#
# It did not protect the product — the product is protected by `tools/promote.sh`
# being the only thing that can write to it, and by that phase needing a command
# typed at the moment it runs. What 3c restrained was this assistant, and it did
# so by restraining *everyone*: a PreToolUse hook cannot tell who typed a
# command, so the owner lost an operation they had explicitly kept for
# themselves, twice in one day. It also refused correct commands, because a
# read-only `git remote get-url` in the same line as a mention of a stage ref
# was judged by the mention.
#
# A guard earns its place by refusing what would be damage. One that refuses the
# owner, on their own repository, to enforce an instruction they gave — that is
# a guard doing the job of a rule, and it was made one instead: a reserved
# operation runs alone and announced, never as a line inside a batch composed
# for something else.

# 3b. Deletion: allowed ONLY if every path it names resolves into temp space —
#     the session scratchpad, /tmp, $TMPDIR or a folder mktemp made here.
#
#     This is a list of destructive verbs, and 1b was retired for being a list.
#     The difference is which way each one fails. 1b's list decided whether a
#     command could *run at all*, so every word missing from it was a refusal of
#     ordinary work, and it kept collecting them. This list only decides whether
#     to look harder at where a deletion points: a word missing from it costs a
#     warning nobody got, and a word on it costs nothing. A list that fails
#     towards silence can be incomplete; one that fails towards refusal cannot.
#
#     Kept honest by looking for the verb *anywhere* in a segment rather than
#     only at its head: that is what let `bash -c "rm -rf ~/dev"`, `xargs rm` and
#     `perl -e 'unlink ...'` walk past the old check.
#
#     A list of verbs is not a boundary, and this one is still not closed — see
#     the last paragraph. What was closed is everything that made the list not
#     even be *reached*: a `git` anywhere at the head exempted the whole command,
#     inline interpreter code was cut into pieces before it was read, and a
#     wrapper flag's value was read as the verb. Those are worth more than words:
#     each of them let every verb on the list through at once.
delete_verbs='rm|rmdir|unlink|shred|srm|grm|gshred|gunlink|safe-rm|trash|trash-put|rmtrash|gio|wipe|scrub'
# Inside inline interpreter code there is no verb position to read, so the words
# are matched loosely there — and only there. A leading `.` is part of the call,
# not a word boundary (`shutil.rmtree`, `fs.rmSync`), and a `Sync` suffix is the
# same call by its Node spelling; excluding either is how both were missed.
#
# Ruby's `FileUtils.rm_rf` and its kin were missing: the underscore that
# joins them is a word character here, so `rm_rf` matched nothing.
delete_words='(^|[^a-z0-9_-])(rm|rmdir|unlink|shred|srm|rmtree|remove_tree|removedirs|remove|rm_rf|rm_r|rm_f|remove_dir|remove_entry|remove_entry_secure|remove_file)(sync)?([^a-z0-9_-]|$)'
# Python code is read more narrowly, because there the words name calls and
# a word in a string is text. Python deletes a file through `os` or `posix`,
# `shutil` or `pathlib`, or by starting a program; so `remove` is a delete only
# when the code names `os` or `posix` — `list.remove` and a sentence saying
# "remove" are neither — and the code is read this way only while it cannot
# start one: no `py_runs` (which also names the ways to reach a function by a
# name built at run time), no call named like a runner (`py_calls`, since a
# library such as invoke runs a string), and no `rm` or `shred` at all, which
# could only be a program a call starts.
# Matched with case, as Python names are: `System` in a sentence is not
# `os.system`, and `getAttr` in a JS string is not `getattr`.
py_runs='(subprocess|posix_spawn|popen|Popen|pexpect|plumbum|importlib|__import__|getattr|ctypes|sys\.modules|__builtins__|__dict__|(^|[^[:alnum:]_])(system|spawn(l|le|lp|lpe|v|ve|vp|vpe)?|exec(l|le|lp|lpe|v|ve|vp|vpe)?|eval|pty|vars|globals)([^[:alnum:]_]|$)|(^|[^[:alnum:]_.])sh([^[:alnum:]_]|$))'
py_deletes='(^|[^[:alnum:]_-])(unlink|rmdir|rmtree|remove_tree|removedirs|send2trash)([^[:alnum:]_-]|$)'
py_os='(^|[^[:alnum:]_])(os|posix)([^[:alnum:]_]|$)'
py_remove='(^|[^[:alnum:]_-])remove([^[:alnum:]_-]|$)'
python_word='^python[23]?$'

# A delete has to be the thing the segment *runs*. Matching the word anywhere
# reads `gh pr create --title "chore: rm dead code"` as a deletion; matching only
# at the head of a segment misses `bash -c "rm -rf ~/dev"`. So: the segment's
# verb is a delete, or it carries a flag that deletes (`find -delete`, and
# `rsync --delete`, whose second dash the old pattern did not allow).
#
# Every allow below is decided on the raw segment, never on lexed words. Inside
# quotes, a flag in prose and a flag in code are the same bytes — `bash -c`,
# `eval`, `| sh`, `$c` all run quoted text — so a flag inside quotes still
# counts, and the denial says how to pass text that only mentions one. The
# lexer was tried as a veto and lost on two facts: it emits a substitution's
# words before the word around it, so the word after `-exec` is not what find
# runs; and the segmenter cuts inside quotes at `>`, so a fragment can swallow
# a real flag. A flag is matched after a quote or a backslash too: `"-delete"`
# and `\-delete` are `-delete` to find.
#
# A find action is a delete unless it runs a listed reader, judged by
# adjacency: whitespace, the action, whitespace, a bare reader or one under
# `/bin` or `/usr/bin`, whitespace. A substitution, a quote, `./du` or `$X` in
# that place breaks the match, so it refuses. The readers are listed — what is
# missing refuses — and nothing that runs code is among them (`rg --pre`,
# `env`, `xargs`, a shell). The actions are named once, for the trigger and the
# exemption both: `-okdir` was missing from the trigger alone.
#
# `rsync` and `fd` carry deleting flags whose spelling means something else
# elsewhere (`--del…` is `gh … --delete-branch` too; `-x` is everywhere), so
# those are asked only of a segment where the tool's name is a word — not of
# the verb, which `timeout`, `bash -c` and any unlisted wrapper hide.
action_flags='exec|execdir|ok|okdir'
find_readers='du|wc|ls|stat|file|cat|head|tail|grep|md5|md5sum|shasum|sha1sum|sha256sum|cksum|basename|dirname|realpath|readlink|echo|printf|test|jq'
flag_lead='(^|[[:space:]]|["'"'"'\\])'
flag_tail='([[:space:]"'"'"'}]|$)'
delete_flag="$flag_lead--?delete$flag_tail"
action_flag="$flag_lead--?($action_flags)$flag_tail"
reader_action="(^|[[:space:]])-($action_flags)[[:space:]]+((/usr)?/bin/)?($find_readers)[[:space:]]"
# Spelled in both cases by hand: the filesystem is case-insensitive, so `RSYNC`
# runs rsync, and the shell's regex test has no flag for it short of a shopt.
rsync_word='(^|[[:space:]/"'"'"'])[Rr][Ss][Yy][Nn][Cc]([[:space:]"'"'"']|$)'
rsync_delete='(^|[[:space:]])(--del(ete(-[a-z]+)*)?|--remove-source-files)([[:space:]="'"'"']|$)'
# fd's exec flag counts only after fd's own name, so `ls -x /dev/fd` and
# `tar -xzf fd` are not read as `fd -x`.
fd_exec='(^|[[:space:]/"'"'"'])[Ff][Dd]([Ff][Ii][Nn][Dd])?[[:space:]"'"'"'](.*[[:space:]])?(-[A-Za-z]*[xX]|--exec(-batch)?)([[:space:]="'"'"']|[A-Za-z]|$)'
quote_char='["'"'"']'
# These tests are the shell's own, not grep: they run on every segment, and a
# process per test per segment put a 99-segment command at 9 s against the
# hook's 15. Each decision sets the flag on its own line, which is what the
# mutation pass looks for, so it can blank the line and watch a delete pass.
delete_verb_word="^($delete_verbs)\$"
brace_delete='(^|[[:space:]])[{]+([^[:space:]]*[,/])?('"$delete_verbs"')([[:space:]},]|$)'
# The gate. Everything this section lifts beyond the old rule — temp space past
# the scratchpad, a variable proved to point there, an assignment before the
# verb, Python read by its own words — is lifted only for a command whose
# deletes are written plainly. Otherwise the old rule decides, unchanged: the
# scratchpad alone, and every delete word in inline code. Each audit of the
# lifts found a shape they misread, and the last ones were all a gate reading
# the text by rules of its own, so the gate reads what the segmenter found.
#
# Plainly means, for every segment that is a delete — by its verb, its flags or
# a delete word in inline code: the segmenter did not cut it inside its command
# (a redirect, `&>`, a substitution, a line continuation), so no word of its
# command lies past it; it starts with the delete verb, after assignments; and
# every word after the verb is a flag or a path of plain characters, or one
# wholly in matching quotes with plain characters inside. Plain is a list of
# what may be there, never of what may not: ASCII letters and digits and
# `._/+:@%,=-`, read byte by byte, with no word starting with `=`. Every other
# character is a reading some shell has, a zsh glob qualifier in `x(:h)` among
# them. A path may start with a variable, `$name` or `${name}`, which
# var_target then has to prove. Inline code is never plain. Nor is a command
# that names IFS anywhere, since IFS decides how an unquoted variable splits
# into paths.
#
# Python is read by its own words only in a segment the segmenter marks as a
# heredoc body under a single-quoted delimiter, from a line nothing cut after
# its `<<`, whose command is `python3 [-flags] <<` and nothing else; and only
# while its code names no `rm` or `shred` at all and calls nothing whose name
# says it runs something (`py_calls`).
plain_word='^([A-Za-z0-9._/+:@%,-][A-Za-z0-9._/+:@%,=-]*)?$'
plain_assign='^[A-Za-z_][A-Za-z0-9_]*=[A-Za-z0-9._/+:@%,-]*$'
lead_var='^\$(\{[A-Za-z_][A-Za-z0-9_]*\}|[A-Za-z_][A-Za-z0-9_]*)'
single_word="^'([^']*)'\$"
double_word='^"([^"]*)"$'
gate_verb="^($delete_verbs|find|rsync)\$"
py_owner='^[[:space:]]*([[:alpha:]_][[:alnum:]_]*=[[:alnum:]._/+:@%,-]*[[:space:]]+)*python[23]?([[:space:]]+-[[:alpha:]]*)*[[:space:]]+<<[[:space:]]*<<< '
py_shell='(^|[^[:alnum:]_-])(rm|shred)([^[:alnum:]_-]|$)'
py_calls='([Rr]un|[Cc]all|[Ss]ystem|[Pp]open|[Ee]xec|[Ss]pawn|[Oo]utput|[Pp]rocess)[[:alnum:]_]*[[:space:]]*\('
plain_delete() { # $1 = a segment number; 0 when that segment is a delete written plainly
  local r=0
  bytes_on
  plain_words "$1" || r=1
  bytes_off
  return "$r"
}
plain_words() {
  local w first="" n=0
  local -a ws
  [[ ${seg_end[$1]} == s ]] || return 1
  set -f; IFS=$' \t'; ws=(${seg_of[$1]}); unset IFS; set +f
  [ "${#ws[@]}" -le 64 ] || return 1
  for w in "${ws[@]}"; do
    if [ -z "$first" ]; then
      [[ $w =~ $plain_assign ]] && continue
      first="$w"
      shopt -s nocasematch
      if ! [[ $w =~ $gate_verb ]]; then shopt -u nocasematch; return 1; fi
      shopt -u nocasematch
      continue
    fi
    if [[ $w =~ $single_word ]] || [[ $w =~ $double_word ]]; then w="${BASH_REMATCH[1]}"; fi
    if [[ $w =~ $lead_var ]]; then w="${w:${#BASH_REMATCH[0]}}"; fi
    [[ $w =~ $plain_word ]] || return 1
  done
  [ -n "$first" ]
}
lift_targets=yes lift_python=yes
if [[ $cmd == *IFS* ]]; then lift_targets="" lift_python=""; fi
# The targets of a hit plain_delete proved plain are the words after its verb,
# every one that is not a flag; a list that dropped known words wherever they
# stood let `env`, `.` and `1.0` beside a target pass unjudged. The verb is the
# first word that reads as the verb the scan found, among the first sixteen;
# not found, the whole segment is the list, which only refuses more. Of find,
# the paths before its expression are the list, and with an action that runs
# or writes something (`-exec`, `-ok`, `-fprint`, `-fls`) every word after that
# action as well. Plain text holds no backslash and
# no partial quote, so these patterns read it as the shell does.
verb_word='^[[:space:]]*([^[:space:]]+)'
find_roots='^(([[:space:]]+[^-(!\\[:space:]][^[:space:]]*)*)'
find_action='[[:space:]]-(execdir|exec|okdir|ok|fprint0|fprintf|fprint|fls)([[:space:]].*)?$'
# Every other hit, inline code among them, is read as it always was: all its
# words, less the words of a language and the wrappers that name no path.
inline_skip='^('"$delete_verbs"'|rmtree|rmsync|remove_tree|removedirs|remove|find|xargs|env|command|sudo|doas|nohup|time|nice|exec|builtin|eval|timeout|gtimeout|caffeinate|setsid|flock|noglob|nocorrect|[0-9.]+[smhd]?|'"$interpreters"'|import|from|os|shutil|fs|glob|do|done|then|else|fi|-[a-z-]*|[0-9]*>>?.*|[0-9]*<.*|&&|\|\||\{\}|\+|\\;)$'
# A wrapper's folder glued to its flag, `env -C/x`, is a target as the spaced
# `env -C /x` is.
inline_words() { # $1 = segment of inline code; sets tail
  tail="$(printf '%s\n' "$1" | tr -d "\"'" | tr -s ' \t' '\n\n' | sed -E 's/^-[CDP]([/~.])/\1/' | grep -viE "$inline_skip" || true)"
}
after_verb() { # $1 = segment, $2 = its verb; sets tail
  local rest="$1" w n=0 more roots
  tail="$1"
  while [ "$n" -lt 16 ] && [[ $rest =~ $verb_word ]]; do
    w="${BASH_REMATCH[1]}"; rest="${rest:${#BASH_REMATCH[0]}}"; n=$((n + 1))
    w="${w//[\\\"\']/}"
    while [ "${w#\{}" != "$w" ]; do w="${w#\{}"; done
    w="${w%%\$*}"; w="${w##*/}"
    shopt -s nocasematch
    if [[ $w == "$2" ]]; then
      shopt -u nocasematch
      tail="$rest"
      if [[ $2 == find ]] && [[ $tail =~ $find_roots ]]; then
        roots="${BASH_REMATCH[1]}"
        if [[ $tail =~ $find_action ]]; then
          more="${BASH_REMATCH[2]}"
          roots="$roots $more"
        fi
        tail="$roots"
      fi
      return 0
    fi
    shopt -u nocasematch
  done
  return 0
}
hits=""
quoted_flag=""
i=0
while [ "$i" -lt "$n" ]; do
  i=$((i + 1)); seg="${seg_of[i]}"; v="${seg_verb[i]}"
  # `git rm` stages a removal and keeps the history that makes it recoverable;
  # 3a governs the destructive git verbs, and `sharpen` retires a rule this way.
  # Asked of the segment, because asking it of the whole command exempted
  # everything downstream of a `git`: `git status && rm -rf ~/dev` reached none
  # of this section.
  [ "$v" = "git" ] && continue
  # Case-insensitive, because the filesystem this runs on is. macOS resolves
  # `RM` on PATH to the same binary as `rm`, so `RM -rf` really deletes and was
  # matching nothing here. Costs a false positive only on a command whose name
  # differs from a delete verb by case alone, which is not a thing.
  shopt -s nocasematch
  deletes=""
  if [[ $v =~ $delete_verb_word ]]; then deletes=yes; fi
  # `{rm,-rf,~/dev}` is `rm -rf ~/dev` after brace expansion.
  if [[ $seg =~ $brace_delete ]]; then deletes=yes; fi
  shopt -u nocasematch
  # A plain hit keeps the words after its verb (after_verb); any other all of them (inline_words).
  if [ -n "$deletes" ]; then
    if plain_delete "$i"; then after_verb "$seg" "$v"; else lift_targets=""; inline_words "$seg"; fi
    hits="$hits$tail"$'\n'; continue
  fi
  flagged=""
  if [[ $seg =~ $delete_flag ]]; then flagged=yes; fi
  # The reader strip runs only where an action appears at all.
  if [[ $seg =~ $action_flag ]]; then
    strip_readers "$seg"
    if [[ $acts =~ $action_flag ]]; then flagged=yes; fi
  fi
  if [[ $seg =~ $rsync_word ]]; then
    if [[ $seg =~ $rsync_delete ]]; then flagged=yes; fi
  fi
  if [[ $seg =~ $fd_exec ]]; then flagged=yes; fi
  [ -n "$flagged" ] || continue
  if plain_delete "$i"; then after_verb "$seg" "$v"; else lift_targets=""; inline_words "$seg"; fi
  if [[ $seg =~ $quote_char ]]; then quoted_flag=yes; fi
  hits="$hits$tail"$'\n'
done

# Inline interpreter code: `python3 -c "import shutil; shutil.rmtree(...)"`, or
# the same program handed over as a heredoc body. Neither has a verb position to
# read, so the delete word is matched loosely — and only inside the segment that
# actually runs the interpreter.
#
# It used to be asked of the whole command, because the splitter cut inline code
# into pieces and the interpreter and the deletion landed in different ones. The
# splitter is quote-aware now and keeps them together, so the wider test bought
# nothing and cost a great deal: any command containing both an interpreter and
# the word `rm` anywhere — a test payload, a path, another segment entirely —
# was refused. Four times in one day, to the author of the check.
#
# The word is still matched inside the code's own strings, and that is a
# decision, not an oversight. A Python edit whose text contained "remove" was
# refused as a deletion, and the session it refused walked around it. The fix
# tried first emptied every string literal before matching, and three audit
# rounds beat it: pairing quotes with a regex is wrong on an apostrophe in a
# comment, on two of them, on a quote inside the other kind of literal, on a
# JS regex or template literal. Each wrong pairing emptied a real
# `os.remove(…)`, and `osascript -e 'do shell script "rm …"'` can only delete
# from inside a string. This is the only layer protecting the working
# directory, so it keeps the false refusal and says what to do about it
# instead: the denial names the Edit and Write tools, which is how text naming
# a deletion gets into a file.
#
# Python is the exception, and not by emptying strings: by asking which words
# can delete there at all (`py_runs` above). An edit script quoting text that
# names a deletion is the commonest false refusal of this section.
#
# The flags are wider than they were. `-[a-z]*[ce]` missed `node -p`,
# `node --eval`, `deno eval`, `php -r` and `bash --command`, and each deletes.
flag_3b='(^|[[:space:]])(-[a-z]*[cepr]|--eval|--print|--command|eval)([[:space:]"'"'"'=]|$)'
#
# Section 1's two other code sources are read here too: `eval`, whose code is
# its own segment, and an interpreter handed no file, which reads its code from
# stdin — `echo "rm -rf ~/dev" | sh`. That code sits in another segment, so it
# is the whole command that is read, as section 1 reads it. The cost is the one
# recorded above, narrowed to pipes into a file-less interpreter: one of those
# with a delete word anywhere in the command is refused.
#
# And code handed over as an argument may be built by a substitution, which is
# a segment of its own: `eval "$(cat <<EOF … EOF)"` ran a heredoc's `rm` and
# passed. Where a shell or `eval` runs it and the command holds one outside
# single quotes, the whole command is that code too. Inside them a backtick is
# text, and another interpreter is left as it was: a JS template literal or
# Markdown in `perl -e` code is no substitution, and reading every interpreter
# this way refused such commands that deleted nothing.
shell_word='^(eval|sh|bash|zsh)$'
substitution='\$\(|`'
single_quoted="'[^']*'"
unquoted=""
inline_delete=""
i=0
while [ "$i" -lt "$n" ]; do
  i=$((i + 1)); seg="${seg_of[i]}"; v="${seg_verb[i]}"
  code=""
  if [[ $v == eval ]]; then code="$seg"; fi
  if [[ $v =~ $interpreter_word ]]; then
    if [[ $seg =~ $flag_3b ]]; then code="$seg"; fi
    if [[ $seg == *'<<'* ]]; then code="$seg"; fi
    if [ "${seg_input[i]}" = stdin ]; then code="$cmd"; fi
  fi
  [ -n "$code" ] || continue
  if [[ $v =~ $shell_word ]] && [[ $seg != *'<<'* ]] && [ -z "$unquoted" ]; then
    unquoted="$cmd"
    while [[ $unquoted =~ $single_quoted ]]; do unquoted="${unquoted/"${BASH_REMATCH[0]}"/ }"; done
  fi
  if [[ $v =~ $shell_word ]] && [[ $seg != *'<<'* ]] && [[ $unquoted =~ $substitution ]]; then code="$cmd"; fi
  # Asked of the whole code at once, where grep asked line by line. The same
  # answer: a newline is one of the characters either side of a delete word may
  # be, and the word itself never spans one.
  deletes="" py_lift=""
  if [[ $v =~ $python_word ]] && [ -n "$lift_python" ] && [[ ${seg_hq[i]} == 1 ]] && [[ $seg =~ $py_owner ]]; then py_lift=yes; fi
  if [[ $code =~ $py_runs ]]; then py_lift=""; fi
  if [[ $code =~ $py_shell ]]; then py_lift=""; fi
  if [[ $code =~ $py_calls ]]; then py_lift=""; fi
  if [ -n "$py_lift" ]; then
    if [[ $code =~ $py_deletes ]]; then deletes=yes; fi
    if [[ $code =~ $py_os ]] && [[ $code =~ $py_remove ]]; then deletes=yes; fi
  else
    shopt -s nocasematch
    if [[ $code =~ $delete_words ]]; then deletes=yes; fi
    shopt -u nocasematch
  fi
  if [ -n "$deletes" ]; then inline_words "$seg"; hits="$hits$tail"$'\n'; inline_delete=yes; lift_targets=""; fi
done
delete_note=""
[ -n "$inline_delete" ] && delete_note=" A delete word was found inside inline interpreter code, which is read as text, so a word in a string counts too. To put text that mentions a deletion into a file, use the Edit or Write tool."
[ -n "$quoted_flag" ] && delete_note="$delete_note A find, rsync or fd flag inside quoted text counts too, because quoted text can be run (bash -c, eval, a pipe into sh, a variable). To pass text that only mentions one, such as an issue or pull request body, write it with the Write tool and use --body-file; to search for one, use the Grep tool."

if [ -n "$hits" ]; then
  # The words of the hits, quotes removed, in order — what `tr -d` and
  # `grep -o` made of them, after each verb (after_verb) — less every word that
  # is a flag or a redirect rather than a path, without regard to case.
  # The quotes go by splitting at them and joining the rest, which is linear;
  # `${hits//…}` was not, under bash 3.2. The `x` keeps a last empty part.
  bytes_on
  set -f
  IFS="\"'"
  qparts=(${hits}x)
  unset IFS
  set +f
  printf -v rest '%s' "${qparts[@]}"
  rest="${rest%x}"
  first_word='^[[:space:]]*([^[:space:]]+)'
  any_space='*[[:space:]]*'
  not_a_target='^(-[a-z-]*|[0-9]*>>?.*|[0-9]*<.*|\{\}|\+|;|\\;)$'
  # Split once at the ASCII spaces, all of which are `[:space:]`; a piece that
  # still holds a space of the locale's (a no-break space) is split again by
  # the regular expression, which is cheap on a piece. Cutting the remainder
  # of the whole list for every word made a delete of thirty thousand paths
  # take longer than the hook may run.
  set -f
  IFS=$' \t\n\v\f\r'
  pieces=($rest)
  unset IFS
  set +f
  bytes_off
  ntokens=0 k=0
  while [ "$k" -lt "${#pieces[@]}" ]; do
    rest="${pieces[k]}"; k=$((k + 1))
    # A long piece the locale's spaces part — tens of kilobytes joined by no-break
    # spaces, with no ASCII one — would be cut again for every word, which is
    # quadratic; one `grep -oE`, as the old guard split the whole list, reads it.
    # The pattern is named in a variable so the mutation pass can change the test.
    if [ "${#rest}" -gt 256 ] && [[ $rest == $any_space ]]; then
      set -f; IFS=$'\n'
      for t in $(grep -oE '[^[:space:]]+' <<<"$rest" || true); do ntokens=$((ntokens + 1)); token[ntokens]="$t"; done
      unset IFS; set +f
      continue
    fi
    while [ -n "$rest" ]; do
      case "$rest" in
        *[[:space:]]*)
          [[ $rest =~ $first_word ]] || break
          t="${BASH_REMATCH[1]}"; rest="${rest:${#BASH_REMATCH[0]}}" ;;
        *) t="$rest"; rest="" ;;
      esac
      ntokens=$((ntokens + 1)); token[ntokens]="$t"
    done
  done
  # Each word is asked by the shell up to 64 of them. Past that the list goes to
  # one `grep -viE`, the command that asked it before: the shell compiles the
  # pattern again for every word, a fifth of a millisecond each, and thirty
  # thousand of them outlasted the hook.
  ntargets=0 k=0
  if [ "$ntokens" -le 64 ]; then
    while [ "$k" -lt "$ntokens" ]; do
      k=$((k + 1)); t="${token[k]}"
      shopt -s nocasematch
      named=yes
      if [[ $t =~ $not_a_target ]]; then named=""; fi
      shopt -u nocasematch
      [ -n "$named" ] || continue
      ntargets=$((ntargets + 1)); target[ntargets]="$t"
    done
  else
    named="$(printf '%s\n' "${token[@]}" | grep -viE "$not_a_target" || true)"
    set -f
    IFS=$'\n'
    for t in $named; do ntargets=$((ntargets + 1)); target[ntargets]="$t"; done
    unset IFS
    set +f
  fi

  if [ "$ntargets" -eq 0 ]; then
    deny "Could not determine what this delete targets; denying by default. Use explicit paths under the session scratchpad. Elsewhere in temp space (/tmp, \$TMPDIR, a mktemp folder) does too.$delete_note"
  fi

  # A link made by this same command is not there yet to be resolved, and
  # `ln -s ~/dev /tmp/l && rm -rf /tmp/l/` deletes through it. Such a command
  # gets no temp space at all: ln and its Homebrew and Windows names, link,
  # `cp -s` in any spelling, and `install -l`.
  made_links=""
  i=0
  while [ "$i" -lt "$n" ]; do
    i=$((i + 1)); seg="${seg_of[i]}"; v="${seg_verb[i]}"
    lv="" cv="" iv=""
    shopt -s nocasematch
    if [[ $v =~ $link_verb ]]; then lv=yes; fi
    if [[ $v =~ $copy_verb ]]; then cv=yes; fi
    if [[ $v =~ $install_verb ]]; then iv=yes; fi
    shopt -u nocasematch
    [ -z "$lv" ] || made_links=yes
    if [ -n "$cv" ] && [[ $seg =~ $copy_link ]]; then made_links=yes; fi
    if [ -n "$iv" ] && [[ $seg =~ $install_link ]]; then made_links=yes; fi
  done
  k=0
  while [ "$k" -lt "$ntargets" ]; do
    k=$((k + 1)); t="${target[k]}"
    vt=""
    [ -z "$lift_targets" ] || [ -n "$made_links" ] || var_target "$t" || :
    [ "$vt" = temp ] && continue
    [ "$vt" = path ] && t="$var_path"
    case "$t" in
      /*) resolved="$t" ;;
      *) resolved="$project_root/$t" ;;
    esac
    # The old rule, for a command the gate did not pass: the scratchpad alone.
    if [ -z "$lift_targets" ]; then
      path_split "$resolved"
      if cd -P "$parent" 2>/dev/null; then resolved="$PWD/$base"; else normalize "$resolved"; resolved="$normalized"; fi
      if [ "$resolved" != "$scratchpad_root" ] && [[ "$resolved" != "$scratchpad_root"/* ]]; then
        deny "Destructive delete ($t) targets a path outside the session scratchpad ($scratchpad_root) and the rest of temp space (/tmp, \$TMPDIR, a mktemp folder); only temp files created this session may be deleted this way.$delete_note"
      fi
      continue
    fi
    # Physical resolution needs the directory to exist, and a scratchpad has to
    # be deletable from before anything created it. The previous spelling put
    # two substitutions side by side, so the `||` read the exit status of
    # `basename` — which always succeeds — and a failed `cd` silently produced
    # `/x`. Outside the scratchpad by construction, so every delete inside a
    # scratchpad that did not exist yet was refused, and only on a machine where
    # it did not: locally the directory is always there and the corpus was green.
    #
    # The literal path cannot stand in for the resolved one. `$SCRATCH/../../..`
    # passes a prefix test unresolved and fails it resolved, which is the entire
    # reason for resolving. See resolve_path.
    resolve_path "$resolved"
    # Temp space, and not the session scratchpad alone: the scratchpad is in
    # it, and a delete under /tmp, $TMPDIR or a mktemp folder removes what no
    # reboot would have kept. The test is a
    # name below the root, never the root, with a letter or a digit in that
    # name, so `/tmp` and `/tmp/*` stay refused; the root is matched up to its
    # slash, so `/private/tmp-evil` is not under it. A glob is allowed only in
    # the last name and never before a slash: `/tmp/a*/x` and `/tmp/a*/` go
    # through whatever the glob matches, links included.
    in_temp=""
    if [[ $resolved =~ $temp_space ]] && [[ ${BASH_REMATCH[2]} =~ $alnum ]]; then in_temp=yes; fi
    # A word bash would expand — braces, a variable or a substitution inside
    # it, `~user`, a glob — never reaches this line: the gate leaves such a
    # command to the old rule.
    if [ -n "$made_links" ]; then in_temp=""; fi
    if [ -z "$in_temp" ]; then
      deny "Destructive delete ($t) targets a path outside the session scratchpad ($scratchpad_root) and the rest of temp space (/tmp, \$TMPDIR, a mktemp folder); only temp files created this session may be deleted this way.$delete_note"
    fi
  done
  cd "$project_root" 2>/dev/null || :
fi

# What section 3b still does not catch, stated rather than implied:
#
#   * A deletion inside a script file. `node clean.js` calling `fs.rmSync` is
#     invisible here — the guard is handed a command, not a filesystem, and
#     reading the file would deny `node methodology/build.mjs` for containing the
#     word. The only honest closure is that a script run is a script trusted.
#   * A verb nobody has named yet. `delete_verbs` is a list and a list cannot be
#     completed; the words above cover the tools that exist today on this machine
#     and the trash family that was the next guess.
#   * Destruction that is not deletion: `> important.txt`, `dd of=`, `tee`,
#     `mv` over something. Denying those means denying every write in the project.
#   * A flag, or the rsync or fd name its flags are scoped by, spelled so the
#     raw text never shows it: quoting inside the word (`-de''lete`,
#     `rs""ync`), ANSI-C escapes (`$'-delete'`, whose body the segmenter drops,
#     and its octal and hex forms), or a flag assembled from a variable
#     (`x=-exec; find . $x rm {} +`).
#   * Code that reaches an interpreter by a road the stdin test does not read:
#     `| sh -s x` and `| bash /dev/stdin` look handed a file; `xargs … sh -c {}`
#     brings the code through xargs; and inline code split at a `>` puts the
#     delete word in a segment with no interpreter verb, as does a redirect
#     before the code: `python3 >out - <<EOF`.
#   * A link below a variable. `$TMPDIR/l/` and `$d/l/` are judged by their
#     text, because the value is not known here: a link planted there by an
#     earlier command is followed by `rm` and not by this. A link made by the
#     same command with `ln`, `link`, `cp -s` or `install -l` takes temp space
#     away; one made by `tar x`, `rsync -a` or `mv` does not.
#
# So: narrowed, not closed. The verb list is the part that cannot be finished —
# which is why the three fixes above were structural instead, closing the paths
# that skipped the check entirely rather than adding more words to it.

# --- 4. The one operation this library reserves for a person -----------------
#
# `permissions-check.sh --reconcile` records every deny rule a project is
# currently missing as one it declined on purpose, and the startup warning about
# them then stops — for good, and quietly. Nothing else reachable from here
# removes a warning instead of leaving a mess somebody can see, and the reporter
# it silences was built so a model cannot even read the finding (`systemMessage`
# only, never `additionalContext`) for exactly that reason.
#
# Then `orrery:doctor` began printing that command fully resolved, into output a
# model reads by construction. What kept it a human's after that was one
# sentence in a skill file: an audit deleted the sentence with a mutant and
# every suite stayed green.
#
# The guard is the right layer here and the deny-list is not. A deny rule
# matches by prefix, and this command arrives at a version-pinned absolute path
# that changes on every plugin update. More than that, section 3c's tombstone
# above says what a hook costs when it enforces an instruction the owner gave —
# it refuses the owner too. Not here: this hook fires on the agent's Bash tool
# and on nothing else, so a person typing the same line in their own terminal
# never reaches it. The rule is "never on the user's behalf", and "through this
# hook" is precisely that set.
#
# Judged at the verb, the way 3a and 3a-bis both had to be. This rule is written
# about in this repository far more often than it is ever run, and a match
# against the whole line refuses the sentence describing it. `--report` and the
# plain hook mode are read-only, are what the doctor delegates to, and are not
# judged at all.
reconcile_flag='(^|[[:space:]])--reconcile([[:space:]]|$)'
reconcile_name='[Pp][Ee][Rr][Mm][Ii][Ss][Ss][Ii][Oo][Nn][Ss]-[Cc][Hh][Ee][Cc][Kk].[Ss][Hh]'
i=0
while [ "$i" -lt "$n" ]; do
  i=$((i + 1)); seg="${seg_of[i]}"
  # The flag first: it is one cheap match and almost never present.
  [[ $seg =~ $reconcile_flag ]] || continue
  v="${seg_verb[i]}"
  # An interpreter is asked separately, and without the `-c` test section 3b
  # uses: `bash script.sh` and `bash -c "script.sh"` both run it, and neither
  # leaves the script in the verb position.
  # Matched without regard to case, for the reason section 1 carries: on a
  # case-insensitive filesystem `Permissions-Check.sh` runs this exact file, and
  # the check that reserves this operation for a person was walked past by one
  # capital letter. What is being protected here is a decision, not a file. The
  # interpreter list is matched with regard to case, as it always was.
  #
  # Folded in ASCII alone, as `grep -iF` folded, and not by the shell's
  # nocasematch, which also takes a dotted capital I for an i: each letter is a
  # bracket of its two cases, which match those two characters and no other.
  runs_it="" names_it=""
  if [[ $v == $reconcile_name ]]; then runs_it=yes; fi
  if [[ $seg == *$reconcile_name* ]]; then names_it=yes; fi
  if [ -z "$runs_it" ] && [ -n "$names_it" ] && [[ $v =~ $interpreter_word ]]; then runs_it=yes; fi
  [ -n "$runs_it" ] || continue
  deny "permissions-check.sh --reconcile records every deny rule this project is currently missing as one it declined on purpose, and permanently silences the startup warning about them. That is a decision about the project's own permissions, so it is typed by the person whose project it is, in their own terminal — never run on their behalf. This hook only ever sees the agent's Bash tool, so reaching it here is the one spelling that cannot have been theirs. Print the command for them if that is what was asked. The read-only modes are refused by nothing: --report lists the same rules, and the plain hook mode is what runs at startup."
done

exit 0
