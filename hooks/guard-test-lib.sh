#!/usr/bin/env bash
# Shared runner for the guard suites. Sourced by `hooks/bash-guard.test.sh` and
# `hooks/agent-guard.test.sh`; not runnable on its own.
#
# One corpus loop and one mutation pass serve both guards. What differs between
# them is not the machinery but three facts, and each is the caller's to state:
#
#   $CASES        the corpus file
#   $MUTANTS_RE   which lines of the guard are decisions worth mutating
#   payload()     the hook JSON one case becomes — the two guards read
#                 different fields of a different tool's input
#   probes()      the conditions a corpus cannot express, per guard
#
# The alternative was a second copy of both loops. A mutation pass that exists
# twice is a mutation pass that drifts in one copy, silently, in the direction
# of scoring less — and the thing it scores is the only executable defence in
# this library.
#
# The selector matters more than it looks. It is a regex over the guard's own
# text, so a decision line whose spelling it does not match is never mutated and
# never reported: the pass prints `survived=0` having skipped it. That is why
# each caller states its own, beside the guard it belongs to, rather than
# inheriting one written for the other file.

# Reads `git diff -U0` on stdin and prints the new-side line numbers it touches,
# one per line. A hunk header is `@@ -a[,b] +c[,d] @@`: an omitted length means
# one line, and `,0` means the hunk only deleted, so it touches no new line.
# Reading an omitted length as zero is the classic slip — it yields no lines,
# no mutants and a green pass — which is why the suite checks every form.
changed_lines() {
  local start len i
  sed -n 's/^@@ -[0-9,]* +\([0-9][0-9]*\)\(,\([0-9][0-9]*\)\)\{0,1\} @@.*/\1 \3/p' |
  while read -r start len; do
    [ -n "$len" ] || len=1
    i=0
    while [ "$i" -lt "$len" ]; do echo $((start + i)); i=$((i + 1)); done
  done
}

# The corpus's lines, each behind its line number and a tab. In file order,
# except under STOP_AT_FIRST, where the mutation pass needs only whether some
# case fails and the cases likeliest to fail come first: those that ran the
# mutated line on the unmutated guard ($FIRST_CASES, from the coverage), and
# ahead of them the ones that killed an earlier mutant of this pass ($KILLERS),
# most recent first — a mutant's neighbour is usually killed by the same case.
# Every case is printed exactly once, so a mutant no case kills still runs the
# whole corpus. Only the order moves, never the set, and with it the verdict.
# PART, with FIRST_CASES, splits that list in two: `first` is the cases that ran
# the line, `rest` every other, so the probes can run between the two halves.
corpus_order() {
  awk -v first="${STOP_AT_FIRST:+${FIRST_CASES:-}}" -v kfile="${STOP_AT_FIRST:+${KILLERS:-}}" -v part="${PART:-}" '
    BEGIN { nf = split(first, f, " "); for (i = 1; i <= nf; i++) cov[f[i]] = 1
            nk = 0; if (kfile != "") while ((getline l < kfile) > 0) kl[++nk] = l }
    { line[NR] = $0 }
    END { m = 0
          for (i = nk; i >= 1; i--) { c = kl[i]
            if ((c in line) && !(c in done) && (nf == 0 || (c in cov))) { o[++m] = c; done[c] = 1 } }
          for (j = 1; j <= NR; j++) if ((j in cov) && !(j in done)) { o[++m] = j; done[j] = 1 }
          if (part != "rest") for (i = 1; i <= m; i++) print o[i] "\t" line[o[i]]
          if (part != "first") for (j = 1; j <= NR; j++) if (!(j in done)) print j "\t" line[j] }' "$CASES"
}

# Prints the number of cases the given guard gets wrong; lists them when VERBOSE.
# Under STOP_AT_FIRST it returns at the first wrong case: the mutation pass needs
# only whether a mutant is killed, and the rest of the corpus after that answer
# was most of the pass's time. The case that killed is added to $KILLERS.
#
# COVER_OUT, when set, also records which of the guard's lines each case ran,
# as `line<TAB>case` rows in that file: the mutation pass reads it to try first
# the cases that reach a mutated line, and to run the probes first for a line
# no case reaches. It runs the guard under `bash -x`, so it is set only where a
# mutation pass follows; the trace goes to stderr, which the verdict never reads.
corpus() { # $1 = guard path
  local fails=0 line want rest f1 f2 out got k
  # Split by hand rather than with `IFS=$'\t' read`. Tab is an IFS *whitespace*
  # character, so that form collapses a run of tabs into one delimiter and an
  # empty field silently becomes the next one — which turned every unnamed-spawn
  # case into a spawn named after its own brief, and reported them as real
  # failures of the guard. A corpus that cannot express an empty field cannot
  # test a guard whose first decision is whether a field is empty.
  while IFS= read -r line; do
    k="${line%%$'\t'*}"; line="${line#*$'\t'}"
    want="${line%%$'\t'*}"
    case "$want" in deny|allow) ;; *) continue ;; esac
    rest="${line#*$'\t'}"
    case "$rest" in
      *$'\t'*) f1="${rest%%$'\t'*}"; f2="${rest#*$'\t'}" ;;
      *)       f1="$rest";          f2="" ;;
    esac
    if [ -n "${COVER_OUT:-}" ]; then
      out="$(payload "$f1" "$f2" | PS4='+@cov@${BASH_SOURCE##*/}@${LINENO}@ ' bash -x "$1" 2>"$COVER_OUT.$k")"
    else
      out="$(payload "$f1" "$f2" | bash "$1" 2>/dev/null)"
    fi
    got=allow
    grep -q '"deny"' <<<"$out" && got=deny
    if [ "$got" != "$want" ]; then
      fails=$((fails + 1))
      if [ -n "${STOP_AT_FIRST:-}" ]; then [ -z "${KILLERS:-}" ] || echo "$k" >> "$KILLERS"; break; fi
      [ -n "${VERBOSE:-}" ] && printf '  want=%-5s got=%-5s %s\n' "$want" "$got" "$f1${f2:+ | $f2}" >&2
    fi
  done < <(corpus_order)
  # One row per line a case ran, read by `index()` and not a regex: the marker
  # carries the guard's file name, which holds a dot. The name and not the path:
  # bash 3.2 cuts an expanded PS4 at about a hundred characters, and a worktree's
  # path alone is that long, so the marker came out cut short or garbled. A row
  # whose line is not one of the guard's is dropped rather than trusted.
  if [ -n "${COVER_OUT:-}" ]; then
    awk -v g="@cov@${1##*/}@" -v max="$(wc -l < "$1")" 'FNR == 1 { k = FILENAME; sub(/.*\./, "", k) }
      { s = $0; while ((i = index(s, g)) > 0) { s = substr(s, i + length(g)); n = s; sub(/@.*/, "", n)
          if (n !~ /^[0-9]+$/ || n + 0 < 1 || n + 0 > max + 1) continue
          if (!((n, k) in seen)) { seen[n, k] = 1; print n "\t" k } } }' "$COVER_OUT".* > "$COVER_OUT" 2>/dev/null
    rm -f "$COVER_OUT".*
  fi
  echo "$fails"
}

report_probes() { # $1 = guard path, $2 = label, $3 = what the probes cover
  local n; n="$(probes "$1")"
  if [ "$n" -eq 0 ]; then
    printf '\033[32m✓\033[0m %s refuses when it cannot run: %s\n' "$2" "$3"
  else
    printf '\033[31m✗\033[0m %s failed %s fail-closed probe(s) — it fails open\n' "$2" "$n"
  fi
  return "$n"
}

# Blanks one decision line at a time and reruns the corpus and the probes. A
# mutant that still passes both is a line nothing holds — either a missing case
# or a line that does nothing.
#
# What it cannot do: find a check that is not there. A missing branch has no
# line to blank, so the six bypasses in audit round 3 were found adversarially,
# not by this. Mutation score is a claim about the corpus, never about the guard.
#
# MUTATE_LINES, when set, narrows the pass to the candidate lines it names — the
# pre-commit mode, where only what the change touched is worth minutes. Unset
# means every candidate, which is what CI and a manual `--mutate` run.
#
# MUTATE_JOBS runs that many mutants at once, each in its own file. Default 1. A guard that keeps state between
# invocations runs in parallel only if its suite defines `mutant_env`, called in
# each mutant's own subshell with the line number, to give that mutant its own
# copy of the state: process-guard's gate file and call log would otherwise be
# shared by every mutant.
#
# A mutant survives only if every case and every probe passes, so which runs
# first changes the time and never the verdict. With a coverage file ($COVER,
# written by `corpus` under COVER_OUT) the cases that ran the line on the
# unmutated guard run first, then the probes, then every other case: a case that
# never reaches a line cannot see it changed — short of a mutation that reshapes
# a multi-line command, which the cases after the probes still catch. A line no
# case reaches runs the probes first, then the whole corpus. Without coverage,
# the corpus and then the probes, as before. STOP_AT_FIRST is set for both; a
# suite whose probes read it ends them at the first wrong one.
#
# That holds only if the probes leave the fixtures as the corpus needs them: a
# probe that left a setting changed would fail, on every mutant that reached the
# probes, a case after them, and a weak probe would read as a kill. The
# unmutated copy below runs the corpus, the probes and the corpus again in one
# environment, so such a leftover fails the pass rather than every mutant.
passes_corpus() { [ "$(STOP_AT_FIRST=1 PART="${2:-}" corpus "$1")" -eq 0 ]; } # $2 = PART
passes_probes() { [ "$(STOP_AT_FIRST=1 probes "$1")" -eq 0 ]; }
# The awk program holding line $2 of file $1, as its first and last line, or
# nothing: one passed as a single-quoted argument, opened on a line that names
# awk and leaves a quote open, closed on the next line with a quote. `bash -n`
# cannot judge a mutant of such a line, and `bash -x` never traces one.
awk_span() {
  awk -v n="$2" '
    !open && /awk/ && !/^[[:space:]]*#/ { t = $0; if (gsub(/\047/, "", t) % 2) { open = NR; next } }
    open && /\047/ { if (open < n && n <= NR) print open, NR; open = 0 }' "$1"
}
# The awk program holding line $2 of the mutant $1 no longer compiles: run once
# on no input, awk says so. A guard that falls back when its awk fails would
# read that as one mutant, the program disabled, killed by any case it serves.
awk_broken() {
  local s p; s="$(awk_span "$1" "$2")"; [ -n "$s" ] || return 1
  p="$(awk -v a="${s% *}" -v b="${s#* }" 'NR == a { sub(/.*\047/, "") } NR == b { sub(/\047.*/, "") } NR >= a && NR <= b' "$1")"
  [ -n "$(LC_ALL=C awk "$p" </dev/null 2>&1 >/dev/null)" ]
}
mutant_verdict() { # $1 = guard, $2 = line, $3 = mutant file — prints one verdict word
  local op s order=corpus FIRST_CASES=""
  if [ -n "${COVER:-}" ] && [ -f "$COVER" ]; then
    FIRST_CASES="$(awk -F'\t' -v n="$2" '$1 == n { printf "%s ", $2 }' "$COVER")"
    # A line of an awk program is never traced: the cases that ran the program stand for it.
    if [ -z "$FIRST_CASES" ]; then s="$(awk_span "$1" "$2")"; [ -z "$s" ] || FIRST_CASES="$(awk -F'\t' -v a="${s% *}" -v b="${s#* }" '$1 >= a && $1 <= b && !seen[$2]++ { printf "%s ", $2 }' "$COVER")"; fi
    order=split; [ -n "$FIRST_CASES" ] || order=probes
  fi
  # Four operators, first one that both changes the line and keeps the file
  # parseable. Neutralising a grep is preferred over blanking, because blanking
  # a line inside a multi-line condition is a syntax error, not a mutant. An
  # awk `if (` line is made never to hold — blanked, it would not compile, and a
  # mutant whose awk does not compile is no mutant: it counts as SKIP.
  for op in 's/grep -q[^;\\]*/false /' 's/grep -q[a-zA-Z]* .*<<<"[^"]*"/false/' 's/^\([[:space:]]*\)if (/\1if (0 \&\& /' 's/.*/:/'; do
    sed "${2}${op}" "$1" > "$3"
    cmp -s "$3" "$1" && continue
    bash -n "$3" 2>/dev/null || continue
    ! awk_broken "$3" "$2" || continue
    case "$order" in
      probes) passes_probes "$3" && passes_corpus "$3" ;;
      split)  passes_corpus "$3" first && passes_probes "$3" && passes_corpus "$3" rest ;;
      *)      passes_corpus "$3" && passes_probes "$3" ;;
    esac && echo SURVIVED || echo KILLED
    return
  done
  echo SKIP
}

mutation_pass() { # $1 = guard path, $2 = scratch file to write mutants to
  local guard="$1" tmp="$2" n v killed=0 survived=0 skipped=0 all=0 tried=0
  local jobs="${MUTATE_JOBS:-1}" lines="" f KILLERS="$tmp.killers"
  : > "$KILLERS"
  # Where a suite gives each mutant its own environment, an unmutated copy runs
  # in that environment too, as one more job: it must pass every case and every
  # probe, or each mutant is killed by where it ran and `survived=0` means
  # nothing. A `mutant_env` that copied a fixture from a path that did not exist
  # went one run unnoticed, because both passes it was compared with said 0.
  # The corpus runs again after the probes, as it does for a mutant they pass.
  if declare -F mutant_env >/dev/null; then
    cp "$guard" "$tmp.clean"
    ( mutant_env 0
      [ "$(corpus "$tmp.clean")" -eq 0 ] && [ "$(probes "$tmp.clean")" -eq 0 ] \
        && [ "$(corpus "$tmp.clean")" -eq 0 ] && echo CLEAN ) > "$tmp.clean.v" &
  fi
  for n in $(grep -nE "$MUTANTS_RE" "$guard" | cut -d: -f1); do
    all=$((all + 1))
    if [ -n "${MUTATE_LINES+set}" ]; then
      case " $MUTATE_LINES " in *" $n "*) ;; *) continue ;; esac
    fi
    tried=$((tried + 1))
    lines="$lines $n"
    # One at a time the mutant sits exactly at the path the caller named,
    # which process-guard's probe 0 pins; side by side each needs its own.
    f="$tmp"; [ "$jobs" -gt 1 ] && f="$tmp.$n"
    # A pool, not batches. A batch waits for its slowest mutant, and one the
    # corpus does not kill runs every case and every probe: eight slots in
    # batches kept two cores busy. Read into a file, because `jobs` in a
    # command substitution would list the subshell's jobs; polled, because
    # bash 3.2 has no `wait -n`.
    while jobs -rp > "$tmp.running" && [ "$(wc -l < "$tmp.running")" -ge "$jobs" ]; do sleep 0.2; done
    ( if declare -F mutant_env >/dev/null; then mutant_env "$n"; fi
      mutant_verdict "$guard" "$n" "$f" ) > "$tmp.$n.v" &
  done
  rm -f "$tmp.running"
  wait
  rm -f "$KILLERS"
  if [ -f "$tmp.clean.v" ]; then
    v="$(cat "$tmp.clean.v")"; rm -f "$tmp.clean" "$tmp.clean.v"
    [ "$v" = CLEAN ] || { printf 'an unmutated copy fails where the mutants run — no verdict here means anything\n'; return 1; }
  fi
  # A pattern grep cannot compile selects nothing and read as survived=0: one
  # suite's closed its own quote mid-pattern, and a full pass mutated no line.
  [ "$all" -gt 0 ] || { printf 'no line matches MUTANTS_RE, so nothing was mutated\n'; return 1; }
  for n in $lines; do
    v="$(cat "$tmp.$n.v")"
    rm -f "$tmp.$n.v"; [ "$jobs" -gt 1 ] && rm -f "$tmp.$n"
    case "$v" in
      KILLED) killed=$((killed + 1)); continue ;;
      SURVIVED) survived=$((survived + 1)) ;;
      *) v=SKIP; skipped=$((skipped + 1)) ;;
    esac
    printf 'L%-4s %-9s %s\n' "$n" "$v" "$(sed -n "${n}p" "$guard" | sed 's/^ *//' | cut -c1-70)"
  done
  printf '\nkilled=%s survived=%s skipped=%s\n' "$killed" "$survived" "$skipped"
  [ -z "${MUTATE_LINES+set}" ] \
    || printf 'mutated %s of %s candidates — the lines this change touched; the full pass runs in CI\n' "$tried" "$all"
  [ "$survived" -eq 0 ]
}
