#!/usr/bin/env bash
# Runs `hooks/cases.tsv` against `hooks/bash-guard.sh`.
#
#   hooks/bash-guard.test.sh            run the corpus, report failures
#   hooks/bash-guard.test.sh --mutate   also run the mutation pass
#
# The header used to say "against the guards", plural, and that was the last
# document in the repository still claiming the Agent guard was covered here. It
# has its own suite now: `hooks/agent-guard.test.sh`. The loops both files use
# live in `hooks/guard-test-lib.sh`.
set -uo pipefail
# This suite proves what the hook does where a project asked for the strict mode;
# what it does with no setting is `hooks/guards-mode.test.sh`.
export ORRERY_GUARDS=strict

here="$(cd "$(dirname "$0")" && pwd -P)"
guard="$here/bash-guard.sh"
CASES="$here/cases.tsv"
# Which lines of the guard are decisions. Read `guard-test-lib.sh` before
# changing it: a decision whose spelling this misses is never mutated, and the
# pass reports `survived=0` without ever having tried it.
MUTANTS_RE='grep -q|deny "|sys_danger=1|resolved=|flagged=yes|quoted_flag=yes|code="\$seg"'
tmp="${TMPDIR:-/tmp}/orrery-bash-guard-test.$$"
# A PATH shadow holding one fake `uname`, so the unmodelled-platform branch can
# be exercised as written rather than by asking the guard to pretend.
fakebin="$tmp.bin"
trap 'rm -rf "$tmp" "$tmp".* "$fakebin"' EXIT
mkdir -p "$fakebin"
printf '#!/bin/sh\necho Plan9\n' > "$fakebin/uname"
chmod +x "$fakebin/uname"

# shellcheck source=hooks/guard-test-lib.sh
. "$here/guard-test-lib.sh"

# The corpus is written for a session whose cwd is the repo, on any machine:
# `{ROOT}` and `{SCRATCH}` are substituted here, and the guard runs from the
# repo root — a literal absolute path in a case is a bug this file once had.
root="$(cd "$here/.." && pwd -P)"
if [ "$(uname)" = "Darwin" ]; then
  scratch="/private/tmp/claude-$(id -u)"
else
  scratch="/tmp/claude-$(id -u)"
fi

# The deletion cases say "outside the session scratchpad", and a relative target
# is resolved against the guard's working directory — so a tree that lives
# *inside* the scratchpad makes twenty of them assert the opposite of what they
# read, and they do it by passing. Not hypothetical: it is where the promotion
# door used to assemble the product tree, and the corpus was found there
# measuring the checkout's location rather than the guard.
#
# Refusing is the honest answer, and moving the cases elsewhere is not: a shell
# whose working directory is outside the sandbox's writable set cannot open a
# here-document at all, so the runner itself stops working before the corpus
# does. What assembles a tree has to assemble it somewhere real.
if [ "${root#"$scratch"/}" != "$root" ]; then
  printf '\033[31m✗\033[0m this tree is inside the session scratchpad (%s).\n' "$scratch" >&2
  printf '  Every deletion case resolves inside it and passes for the wrong reason.\n' >&2
  printf '  Run the suite from a checkout outside the scratchpad.\n' >&2
  exit 1
fi
cd "$root"

# The scratchpad root has to exist, or one whole branch of the guard is never
# reached and the case that pins it passes for the wrong reason.
#
# Section 3b resolves a delete target physically — `cd "$(dirname ...)" && pwd -P`
# — and falls back to collapsing `..` textually only when that `cd` fails. The
# case `rm -rf {SCRATCH}/../x` exists to pin the physical branch: unresolved, the
# path still starts with the scratchpad prefix and would be allowed, so blanking
# the resolution line must turn it red.
#
# On a machine that has run sessions the root is simply there, so it did. On a
# clean runner it is not: the `cd` fails, the textual fallback runs instead, both
# spellings land outside the scratchpad, and the mutant survives. Found on CI the
# day after CI was added, on the very file whose earlier version produced
# `rules/craft/gates-must-run-where-nobody-works.md` — that rule was written for
# the guard refusing a scratchpad that did not exist yet; this is its corpus
# depending on one that does.
#
# Created, never removed: on a developer machine this is the live session's own
# scratchpad, and a test suite does not delete the caller's working state.
mkdir -p "$scratch"

# One case is one command string, and the substitutions belong here rather than
# in the shared loop: only this corpus has a repo root and a scratchpad in it.
payload() { # $1 = command, $2 = unused (the third column is a note)
  local cmd="$1"
  cmd="${cmd//\{ROOT\}/$root}"
  cmd="${cmd//\{SCRATCH\}/$scratch}"
  # `\n` becomes a real newline, so a case can be a heredoc or any other
  # multi-line command. One case per line is what keeps this file readable, and
  # until now it also meant the guard's handling of multi-line input could not
  # be pinned at all — which is how a heredoc's body came to be segmented as if
  # it were shell, unnoticed, until it refused four read-only commands.
  cmd="${cmd//\\n/$'\n'}"
  cmd="${cmd//\\t/$'\t'}"
  jq -n --arg c "$cmd" '{tool_input:{command:$c}}'
}

# Conditions the corpus cannot express, because its runner builds valid JSON by
# construction and every case is a command string. Both are about the guard
# failing to *work* rather than judging wrongly: the harness reads a non-zero
# hook exit as a non-blocking error and runs the command anyway, so a guard that
# falls over — or one running somewhere it does not understand, where no pattern
# in it can match — is a guard that let something through.
#
# Counted rather than printed, so the mutation pass can score them too. A line
# only the corpus scores is a line these probes cannot pin, and the
# unmodelled-platform branch is reachable from nowhere else.
probes() { # $1 = guard path — prints how many it gets wrong
  local fails=0 out
  out="$(printf 'not json at all' | bash "$1" 2>/dev/null || true)"
  grep -q '"deny"' <<<"$out" || fails=$((fails + 1))
  out="$(jq -n '{tool_input:{command:"ls"}}' \
    | PATH="$fakebin:$PATH" bash "$1" 2>/dev/null || true)"
  grep -q '"deny"' <<<"$out" || fails=$((fails + 1))
  # A refusal that names the wrong thing is the failure
  # rules/craft/make-the-tool-say-why-before-deciding-why.md is about, and the
  # corpus cannot see it: the corpus scores the verdict, and this verdict was
  # always right. The target extraction strips wrappers and flags but not shell
  # keywords, so in a loop body `do` survived as a candidate target, was
  # resolved against the project root, and the reason read `Destructive delete
  # (do)`. Both halves are asserted here — refused, and refused *for the path*.
  out="$(jq -n '{tool_input:{command:"for r in a b; do rm -rf ~/dev/x; done"}}' \
    | bash "$1" 2>/dev/null || true)"
  grep -q '"deny"' <<<"$out" || fails=$((fails + 1))
  grep -q '(~/dev/x)' <<<"$out" || fails=$((fails + 1))
  # And every refusal carries the rule that governs it, because the rule file is
  # not loaded when this guard refuses. Without this line it could be dropped
  # and nothing would go red.
  grep -q "the person's to rule on" <<<"$out" || fails=$((fails + 1))
  # A flag inside quoted text is refused on purpose, and the refusal has to name
  # the way to pass text that only mentions one; otherwise it teaches a
  # respelling. The corpus scores the verdict and cannot see the words.
  out="$(jq -n '{tool_input:{command:"gh issue create --title t --body \"mentions -delete here\""}}' \
    | bash "$1" 2>/dev/null || true)"
  grep -q '"deny"' <<<"$out" || fails=$((fails + 1))
  grep -q -- '--body-file' <<<"$out" || fails=$((fails + 1))
  echo "$fails"
}

trap_fails=0
report_probes "$guard" "the Bash guard" "bad input, unknown platform, a loop body's refusal names the path, carries the refusal rule, and a quoted flag's refusal names --body-file" \
  || trap_fails=$((trap_fails + $?))

total="$(grep -cE '^(deny|allow)	' "$CASES")"
fails="$(VERBOSE=1 corpus "$guard")"
printf '%s cases, %s failing\n' "$total" "$fails"

# The parser `--changed` relies on. Every hunk-header form, because reading an
# omitted length as zero mutates nothing and reports green.
h=""
[ "$(printf '@@ -10 +12 @@\n' | changed_lines | tr '\n' ' ')" = "12 " ] || h="$h omitted-length"
[ -z "$(printf '@@ -10,2 +12,0 @@\n' | changed_lines)" ] || h="$h deletion-only"
[ "$(printf '@@ -1,3 +1,3 @@ x\n@@ -40 +41,2 @@\n' | changed_lines | tr '\n' ' ')" = "1 2 3 41 42 " ] || h="$h ranges"
if [ -z "$h" ]; then printf '\033[32m✓\033[0m the changed-line parser reads every hunk-header form\n'
else printf '\033[31m✗\033[0m the changed-line parser misreads:%s\n' "$h"; trap_fails=$((trap_fails + 1)); fi

# The order the mutation pass runs the corpus in. It may move a case, never drop
# or repeat one: a lost case is a kill nobody tries, and the verdict depends on
# the set being whole. Plain, it is the file; with killers alone, every line
# once, the newest killer first; with coverage too, every line once, the
# killers that reach the line first, newest first, then the rest of the
# coverage in file order; split in two, the halves are that list. The killers
# read 7, 3, 9, 7, so newest-first and oldest-first differ.
h=""; whole="$(awk '{ print NR "\t" $0 }' "$CASES")"
[ "$(corpus_order)" = "$whole" ] || h="$h plain"
printf '7\n3\n9\n7\n' > "$tmp.k"
o="$(STOP_AT_FIRST=1 KILLERS="$tmp.k" FIRST_CASES="5 9 3" corpus_order)"
[ "$(sort -n <<<"$o")" = "$whole" ] || h="$h set"
[ "$(cut -f1 <<<"$o" | head -3 | tr '\n' ' ')" = "9 3 5 " ] || h="$h first"
[ "$(STOP_AT_FIRST=1 KILLERS="$tmp.k" FIRST_CASES="5 9 3" PART=first corpus_order; \
     STOP_AT_FIRST=1 KILLERS="$tmp.k" FIRST_CASES="5 9 3" PART=rest corpus_order)" = "$o" ] || h="$h halves"
o="$(STOP_AT_FIRST=1 KILLERS="$tmp.k" corpus_order)"
[ "$(sort -n <<<"$o")" = "$whole" ] || h="$h killers-set"
[ "$(cut -f1 <<<"$o" | head -3 | tr '\n' ' ')" = "7 9 3 " ] || h="$h killers"
if [ -z "$h" ]; then printf '\033[32m✓\033[0m the mutation order runs every case once, likeliest killers first\n'
else printf '\033[31m✗\033[0m the mutation order is wrong:%s\n' "$h"; trap_fails=$((trap_fails + 1)); fi

if [ "${1:-}" != "--mutate" ]; then
  [ "$fails" -eq 0 ] && [ "$trap_fails" -eq 0 ] || exit 1
  exit 0
fi

[ "$fails" -eq 0 ] || { echo "corpus is red; fix it before mutating" >&2; exit 1; }
# The probes and the parser checks too: a parser that misreads hunks would turn
# `--changed` into a green pass that mutated nothing.
[ "$trap_fails" -eq 0 ] || { echo "a probe or the parser check is red; fix it before mutating" >&2; exit 1; }

# `--changed`, the pre-commit mode: mutate only the decision lines this change
# touched in the guard, read from `git diff HEAD` against the working-tree file
# this suite mutates — so partial staging cannot point it at the wrong lines.
# The full pass runs instead when the corpus lost or changed a line, or the
# suite or the harness changed: an added case can only raise kills, a removed one
# can unpin lines nobody touched. CI runs the full pass on the pull request.
if [ "${2:-}" = --changed ]; then
  repo="$(cd "$here/.." && pwd -P)"
  removed="$(git -C "$repo" diff HEAD --numstat -- hooks/cases.tsv | awk '{ s += $2 } END { print s + 0 }')"
  if [ "$removed" -gt 0 ] || ! git -C "$repo" diff --quiet HEAD -- hooks/bash-guard.test.sh hooks/guard-test-lib.sh; then
    echo "the corpus lost a line, or the suite or the harness changed — the full pass runs"
  else
    MUTATE_LINES="$(git -C "$repo" diff --no-color HEAD -U0 -- hooks/bash-guard.sh | changed_lines | tr '\n' ' ')"
    export MUTATE_LINES
  fi
fi

echo
# This guard keeps no state between calls, so its mutants run side by side,
# one per core: the full pass was 14.5 minutes on CI one at a time.
MUTATE_JOBS="${MUTATE_JOBS:-$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 2)}"
mutation_pass "$guard" "$tmp"
