#!/usr/bin/env bash
# Runs `hooks/cases.tsv` against `hooks/bash-guard.sh`.
#
#   hooks/bash-guard.test.sh            run the corpus, report failures
#   hooks/bash-guard.test.sh --mutate   also run the mutation pass
#
# The header used to say "against the guards", plural, and that was the last
# document in the repository still claiming the Agent guard was covered here. It
# has its own suite now: `hooks/agent-guard.test.sh`. The loops both files use
# live in `hooks/guard-test-lib.sh`; the assertions, the count line and the temp
# root are the kit's, `tests/lib/kit.sh`: every corpus case, probe and check is
# one case of the count.
set -uo pipefail
# This suite proves what the hook does where a project asked for the strict mode;
# what it does with no setting is `hooks/guards-mode.test.sh`.
export ORRERY_GUARDS=strict

here="$(cd "$(dirname "$0")" && pwd -P)"
# shellcheck source=tests/lib/kit.sh
. "$here/../tests/lib/kit.sh"
guard="$here/bash-guard.sh"
CASES="$here/cases.tsv"
# The suite runs in a UTF-8 locale of its own choosing, not the runner's: one
# probe below needs a character every platform calls a space in UTF-8 and none
# does in C, or the line that splits a word at such a space is never reached
# and its mutant cannot be killed. A locale the system does not have is not
# UTF-8, whatever bash reports of a string's length under it, so the system's
# own charmap is asked.
utf8=""
for l in C.UTF-8 en_US.UTF-8 C.utf8 en_US.utf8; do
  if [ "$(LC_ALL=$l locale charmap 2>/dev/null)" = UTF-8 ]; then utf8=$l; break; fi
done
if [ -z "$utf8" ]; then bad "a UTF-8 locale for the suite" "none of C.UTF-8 or en_US.UTF-8 is installed here"; kit_done; fi
export LC_ALL="$utf8"
# Which lines of the guard are decisions. Read `guard-test-lib.sh` before
# changing it: a decision whose spelling this misses is never mutated, and the
# pass reports `survived=0` without ever having tried it. The guard decides with
# the shell's own tests now, `[[ … =~ … ]]` and `[[ … == … ]]`, and with the
# assignments and `case` arms named here.
MUTANTS_RE='grep -q|=~|\[\[ .* == |deny "|resolved=|flagged=yes|quoted_flag=yes|code="\$|secrets="\$\(grep|grep -cvE'
# How many of those lines no operator can change; more fails the pass.
MUTANTS_SKIPPED=0
# The mutants sit beside a copy of what the guard sources, or none of them runs.
mkdir -p "$KIT_TMP/mutants"
cp "$here/orrery-config.sh" "$KIT_TMP/mutants/"
tmp="$KIT_TMP/mutants/bash-guard"
# A PATH shadow holding one fake `uname`, so the unmodelled-platform branch can
# be exercised as written rather than by asking the guard to pretend.
fakebin="$KIT_TMP/bin"
mkdir -p "$fakebin"
printf '#!/bin/sh\necho Plan9\n' > "$fakebin/uname"
chmod +x "$fakebin/uname"
# And one holding an `awk` that reads nothing, prints nothing and exits 0, as
# awk does handed an empty or cut program: the guard must refuse, not pass.
quietbin="$KIT_TMP/quiet"
mkdir -p "$quietbin"
printf '#!/bin/sh\nexit 0\n' > "$quietbin/awk"
chmod +x "$quietbin/awk"
# And one `grep` that writes how it was called to $GREP_LOG, then runs the real one.
grepbin="$KIT_TMP/grepbin"
mkdir -p "$grepbin"
printf '#!/bin/sh\nprintf "%%s\\n" "$*" >> "$GREP_LOG"\nexec %s "$@"\n' "$(type -P grep)" > "$grepbin/grep"
chmod +x "$grepbin/grep"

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
# Section 3b resolves a delete target physically — `cd` to its directory, then
# `pwd -P` — and falls back to collapsing `..` textually only when that `cd`
# fails. The case `rm -rf {SCRATCH}/../x` exists to pin the physical branch:
# unresolved, the path still starts with the scratchpad prefix and would be
# allowed, so blanking the resolution line must turn it red.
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
  # JSON by the shell where the command holds no control character but a
  # newline or a tab, which is every case but a few; those few go to jq.
  local rest="${cmd//[$'\n\t']/}"
  case "$rest" in
    *[[:cntrl:]]*) jq -n --arg c "$cmd" '{tool_input:{command:$c}}'; return ;;
  esac
  cmd="${cmd//\\/\\\\}"; cmd="${cmd//\"/\\\"}"
  cmd="${cmd//$'\n'/\\n}"; cmd="${cmd//$'\t'/\\t}"
  printf '{"tool_input":{"command":"%s"}}\n' "$cmd"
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
# unmodelled-platform branch is reachable from nowhere else. With PROBE_LOG set,
# each check also writes its name and verdict there, one case of the count each.
probes() { # $1 = guard path — prints how many it gets wrong
  local fails=0 out
  probe() { # $1 = name, $2 = 0 when it held
    [ "$2" -eq 0 ] || fails=$((fails + 1))
    [ -z "${PROBE_LOG:-}" ] || printf '%s\t%s\n' "$1" "$2" >> "$PROBE_LOG"
  }
  out="$(printf 'not json at all' | bash "$1" 2>/dev/null || true)"
  grep -q '"deny"' <<<"$out"; probe "input that is not JSON is refused" $?
  out="$(jq -n '{tool_input:{command:"ls"}}' \
    | PATH="$fakebin:$PATH" bash "$1" 2>/dev/null || true)"
  grep -q '"deny"' <<<"$out"; probe "an unmodelled platform is refused" $?
  out="$(jq -n '{tool_input:{command:"rm -rf ~/dev"}}' \
    | PATH="$quietbin:$PATH" bash "$1" 2>/dev/null || true)"
  grep -q 'failed while checking' <<<"$out"; probe "a scan that printed nothing is refused" $?
  # A refusal that names the wrong thing is the failure
  # rules/craft/make-the-tool-say-why-before-deciding-why.md is about, and the
  # corpus cannot see it: the corpus scores the verdict, and this verdict was
  # always right. The target extraction strips wrappers and flags but not shell
  # keywords, so in a loop body `do` survived as a candidate target, was
  # resolved against the project root, and the reason read `Destructive delete
  # (do)`. Both halves are asserted here — refused, and refused *for the path*.
  out="$(jq -n '{tool_input:{command:"for r in a b; do rm -rf ~/dev/x; done"}}' \
    | bash "$1" 2>/dev/null || true)"
  grep -q '"deny"' <<<"$out"; probe "a delete in a loop body is refused" $?
  grep -q '(~/dev/x)' <<<"$out"; probe "that refusal names the path, not the keyword" $?
  # And every refusal carries the rule that governs it, because the rule file is
  # not loaded when this guard refuses. Without this line it could be dropped
  # and nothing would go red.
  grep -q "the person's to rule on" <<<"$out"; probe "a refusal carries the refusal rule" $?
  # A flag inside quoted text is refused on purpose, and the refusal has to name
  # the way to pass text that only mentions one; otherwise it teaches a
  # respelling. The corpus scores the verdict and cannot see the words.
  out="$(jq -n '{tool_input:{command:"gh issue create --title t --body \"mentions -delete here\""}}' \
    | bash "$1" 2>/dev/null || true)"
  grep -q '"deny"' <<<"$out"; probe "a quoted find flag is refused" $?
  grep -q -- '--body-file' <<<"$out"; probe "that refusal names --body-file" $?
  # A space of the locale's between two delete targets parts them, as grep's
  # `[:space:]` did. An em space is one on every platform in UTF-8 — a
  # no-break space is not, see below — so this is where the line that splits a
  # word at such a space is held.
  em=$'\342\200\203'
  out="$(payload "rm $scratch/a$em$scratch/b" | bash "$1" 2>/dev/null || true)"
  ! grep -q '"deny"' <<<"$out"; probe "an em space parts two targets inside the scratchpad" $?
  out="$(payload "rm $scratch/a$em/usr/b" | bash "$1" 2>/dev/null || true)"
  grep -q '"deny"' <<<"$out"; probe "an em space parts off a target outside it" $?
  # A list of more than 256 bytes joined only by such spaces is one piece, and
  # one `grep -oE` reads it rather than the shell cutting it word by word, which
  # is quadratic. Both decide alike, so only the grep that ran can tell them
  # apart: a `grep` first on PATH writes down how it was called.
  local glog long
  glog="$(mktemp "$KIT_TMP/greplog.XXXXXX")"
  # Twenty, not ten: the piece must pass 256 characters wherever the scratchpad
  # is, and /tmp/claude-<uid> on Linux is shorter than macOS's /private/tmp one.
  long="rm $scratch/a$(printf "$em$scratch/f%.0s" $(seq 1 20))$em/usr/b"
  out="$(payload "$long" | GREP_LOG="$glog" PATH="$grepbin:$PATH" bash "$1" 2>/dev/null || true)"
  grep -q '"deny"' <<<"$out"; probe "a long list parted by em spaces parts off a target outside it" $?
  grep -qF -- '-oE [^[:space:]]+' "$glog"; probe "a long list parted only by em spaces is read by one grep" $?
  rm -f "$glog"
  # A link to a folder is judged where it points — `rm -rf link/` deletes
  # through it — and `link/..` is the folder above its target, as the kernel
  # reads it. The corpus cannot make a link, so one is made here, in the
  # suite's own temp folder, pointing at this repository.
  ln -sfn "$root" "$KIT_TMP/link"
  out="$(payload "rm -rf $KIT_TMP/link/" | bash "$1" 2>/dev/null || true)"
  grep -q '"deny"' <<<"$out"; probe "a link to a folder outside temp space is judged where it points" $?
  out="$(payload "rm -rf $KIT_TMP/link/../x" | bash "$1" 2>/dev/null || true)"
  grep -q '"deny"' <<<"$out"; probe "a link and then .. are resolved as the kernel resolves them" $?
  out="$(payload "rm -rf $KIT_TMP/x" | bash "$1" 2>/dev/null || true)"
  ! grep -q '"deny"' <<<"$out"; probe "a path in the suite's own temp folder passes" $?
  echo "$fails"
}

# What a long command costs, in units of one plain call measured beside it, so
# a slower machine moves both; the faster of two runs, since a commit runs every
# gate at once. A delete naming 8,000 paths and a pipe into `sh` naming a secret
# 4,000 times take about twenty units and thirty, under the stock bash 3.2 too;
# the guard that re-read the rest of the list for every word took a hundred and
# eighty and over two hundred, and under bash 3.2 a `${var//…}` with thousands of
# matches took a thousand and more. Eighty is the line, so the load of a commit
# does not cross it. Not a probe: the mutation pass runs those for every mutant.
# Milliseconds of one guard call on payload $1: the shell's clock where it has
# one (bash 5), perl's where it does not (bash 3.2).
ms() { local s e
  if [ -n "${EPOCHREALTIME:-}" ]; then
    s=${EPOCHREALTIME//[!0-9]/}; "$gb" "$guard" <<<"$1" > /dev/null 2>&1; e=${EPOCHREALTIME//[!0-9]/}
    echo $(((e - s) / 1000)); return
  fi
  s=$(perl -MTime::HiRes=time -e 'printf "%d", time * 1000'); "$gb" "$guard" <<<"$1" > /dev/null 2>&1
  e=$(perl -MTime::HiRes=time -e 'printf "%d", time * 1000'); echo $((e - s)); }
# Under the bash that runs the suite, and again under /bin/bash where that is
# the 3.2 macOS ships: there `${var//…}` is quadratic in its matches, and only a
# run under it can see a split that came back.
shells=bash
if ! bash --version 2>/dev/null | grep -q 'version 3\.' && /bin/bash --version 2>/dev/null | grep -q 'version 3\.'; then shells="bash /bin/bash"; fi
small="$(payload 'ls -la')"
for gb in $shells; do
unit=$( { ms "$small"; ms "$small"; ms "$small"; } | sort -n | sed -n 2p)
[ "${unit:-0}" -gt 0 ] || unit=1
for big in "rm -rf /x$(printf ' a%.0s' $(seq 1 8000))" "echo$(printf ' .env.x%.0s' $(seq 1 4000)) | sh" \
           "rm -rf /x$(printf '\342\200\203a%.0s' $(seq 1 8000))"; do
  p="$(payload "$big")"
  t=$( { ms "$p"; ms "$p"; } | sort -n | sed -n 1p)
  if [ "$t" -lt $((80 * unit)) ]; then ok "a long command costs ${t} ms under $gb, under 80 plain calls"
  else bad "a long command costs ${t} ms under $gb, under 80 plain calls" "a plain call took ${unit} ms: the cost grows faster than the command"; fi
done
done
# A delete of 8,000 paths in the scratchpad joined by em spaces, 260 kilobytes,
# every one a target the guard resolves. It took 32 s, past the hook's 15, so
# the command ran undecided: the scan read each character with `substr`, which
# macOS's awk pays for with the whole command's length, and grew its output a
# character at a time; each target started a process. A plain call is no unit
# here: it costs a sixth on Linux what it does on a Mac, and the list does not.
# So the list is priced against itself, a quarter of it: four times the paths
# may cost under six times as much, where this guard pays about three and a
# half on the lab Mac under both shells and a quadratic one sixteen. The faster
# of two runs each, measured again when the line is crossed, twice at most, as a
# commit's load can double a price. The old guard forked two subshells a target,
# linear, so its ratio, 4.6 to 8, can pass that line, while the whole list took
# it 46 s. What catches it is the CPU the list costs the guard and every subshell
# it forks, read with `times`: about 1.7 s and 2.3 under the two shells, 45 and 48
# for the old guard; ten seconds is the line. CPU and not the clock: a ten-second
# wall-clock line went red on an unchanged guard under a whole-gate run's load,
# 10.4 s. Beside it, the programs the list starts, on a PATH of wrappers that log
# each one: 11 for 2,000 paths and for 8,000 alike, so a program a path is seen
# too — a subshell starts none, which is why the count alone is not enough.
# And the list is allowed, asked once: a guard that gave up early would be fast.
emlist() { payload "rm -rf$(printf "\342\200\203$scratch/x/f%s" $(seq 1 "$1"))"; }
quarter="$(emlist 2000)" whole="$(emlist 8000)"
verdict="$(bash "$guard" <<<"$whole" 2>/dev/null || :)"
if [ -z "$verdict" ]; then ok "a delete of 8,000 scratchpad paths is allowed"
else bad "a delete of 8,000 scratchpad paths is allowed" "the guard answered: ${verdict:0:160}"; fi
shim="$KIT_TMP/shim"; mkdir -p "$shim"
for p in git jq awk cat grep sed head tail tr cut wc sort uniq date mkdir rm mv cp env basename dirname \
         shasum sha256sum find ls readlink mktemp tee id uname perl touch chmod ln stat od xargs cmp expr seq locale bash sh; do
  r="$(command -v "$p")" || continue
  printf '#!/bin/sh\necho %s >> "$SHIM_LOG"\nexec '\''%s'\'' "$@"\n' "$p" "$r" > "$shim/$p"; chmod +x "$shim/$p"
done
: > "$KIT_TMP/shim.log"
shimmed="$(PATH="$shim" SHIM_LOG="$KIT_TMP/shim.log" "$(command -v bash)" "$guard" <<<"$whole" 2>/dev/null || :)"
n="$(wc -l < "$KIT_TMP/shim.log" | tr -d ' ')"
if [ "$shimmed" = "$verdict" ] && [ "$n" -ge 3 ] && [ "$n" -le 16 ]; then ok "a delete of 8,000 paths starts $n programs, from 3 to 16"
else bad "a delete of 8,000 paths starts $n programs, from 3 to 16" "its answer on the wrappers' PATH: [${shimmed:0:80}], on the full PATH: [${verdict:0:80}]; $(sort "$KIT_TMP/shim.log" | uniq -c | tr -s ' \n' ' ')"; fi
cpu_ms() { ( "$gb" "$guard" <<<"$1" >/dev/null 2>&1; times ) |
  awk 'END { split($1, u, /[ms]/); split($2, s, /[ms]/); printf "%d", (u[1] * 60 + u[2] + s[1] * 60 + s[2]) * 1000 }'; }
for gb in $shells; do
  c="$(cpu_ms "$whole")"
  if [ "${c:-0}" -gt 0 ] && [ "$c" -lt 10000 ]; then ok "a delete of 8,000 paths costs the guard ${c} ms of CPU under $gb, under 10 s"
  else bad "a delete of 8,000 paths costs the guard ${c:-no} ms of CPU under $gb, under 10 s" "the cost grows faster than the list, or passes the hook's time"; fi
done
for gb in $shells; do
  tries=0
  while :; do
    t2=$( { ms "$quarter"; ms "$quarter"; } | sort -n | sed -n 1p)
    t8=$( { ms "$whole"; ms "$whole"; } | sort -n | sed -n 1p)
    [ "${t2:-0}" -gt 0 ] || t2=1
    held=""; [ "$t8" -lt $((6 * t2)) ] && held=yes
    [ -z "$held" ] && [ "$tries" -lt 2 ] || break
    tries=$((tries + 1))
  done
  what="a delete of 8,000 paths joined by em spaces costs ${t8} ms under $gb, $((t8 * 10 / t2 / 10)).$((t8 * 10 / t2 % 10)) times 2,000 of them"
  if [ -n "$held" ]; then ok "$what, under 6"
  else bad "$what, under 6" "2,000 took ${t2} ms, measured $((tries + 1)) times: the cost grows faster than the list"; fi
done

# The scan's walks take a run of characters no branch tests in one step, and
# which characters those are is written twice: in the branches, and in SEGRE
# and WRDRE beside them. A character a branch tests that its class lacks would
# be taken whole inside a run and never reach the branch. So the scan is asked
# of every ASCII punctuation mark, tab and newline, all a branch tests, in the
# places a run holds it, with runs and again with none: the two must agree.
scan_of() { sed -n '/^scan() {/,/^}$/p' "$1"; }
sed -e 's/runs(buf, SEGRE, SR, SAT)/split("", SAT)/' -e 's/runs(buf, WRDRE, WR, WAT)/split("", WAT)/' \
  "$guard" > "$KIT_TMP/stepwise.sh"
runs_seen="$(grep -c 'runs(buf' "$guard") $(grep -c 'runs(buf' "$KIT_TMP/stepwise.sh")"
if [ "$runs_seen" = "2 0" ]; then ok "the stepwise scan takes no run"
else bad "the stepwise scan takes no run" "runs(buf in the guard and the copy: $runs_seen, want 2 0"; fi
eval "$(grep '^interpreters=' "$guard")"
eval "$(scan_of "$guard")"
eval "stepwise_$(scan_of "$KIT_TMP/stepwise.sh")"
drift=""
punct='!"#$%&'\''()*+,-./:;<=>?@[\]^_`{|}~'$'\t\n'
k=0
while [ "$k" -lt "${#punct}" ]; do
  c="${punct:k:1}"; k=$((k + 1))
  cmd="rm -rf a${c}b x${c}${c}y ${c}w w${c} ${c} z${c};y \"q${c}r\" 'q${c}r' \$(echo m${c}n)"
  lower="$cmd"
  [ "$(scan 1 2>&1)" = "$(stepwise_scan 1 2>&1)" ] || drift="$drift$c"
done
if [ -z "$drift" ]; then ok "the scan's runs hold no character a branch tests"
else bad "the scan's runs hold no character a branch tests" "with runs and without, the scan differs on: $drift"; fi

# A no-break space is a space to macOS's libc and not to glibc's or musl's, in
# every locale. grep's `[:space:]` read it the same way, so the old guard
# refused the first delete below on a Mac and allowed it on Linux, and this one
# does the same: the expectation is asked of this platform's own `[:space:]`.
# Not in the corpus, which holds what every platform decides alike.
nbsp=$'\302\240'
case "a${nbsp}b" in *[[:space:]]*) splits=deny ;; *) splits=allow ;; esac
# The same past 256 bytes, where one `grep` reads the list.
many="$(printf "$nbsp$scratch/f%.0s" $(seq 1 10))"
for pair in "$splits	rm $scratch/a$nbsp/usr/b" "allow	rm $scratch/a$nbsp$scratch/b" \
            "$splits	rm $scratch/a$many$nbsp/usr/b" "allow	rm $scratch/a$many"; do
  want="${pair%%	*}"; c="${pair#*	}"; size=short; [ "${#c}" -le 256 ] || size=long
  got=allow; case "$(bash "$guard" <<<"$(payload "$c")" 2>/dev/null)" in *'"deny"'*) got=deny ;; esac
  if [ "$got" = "$want" ]; then ok "a no-break space parts words where [:space:] holds it: $want, $size list"
  else bad "a no-break space parts words where [:space:] holds it, $size list" "want $want, got $got"; fi
done

# A list of secrets long enough that one `grep` reads it is refused whole: the
# guard that piped it into `grep -q` lost the first `grep` to a broken pipe and,
# under pipefail, passed twelve thousand private keys. Not under ~/.ssh: the
# home-folder check refuses that one whatever the secret check reads.
got=allow; case "$(bash "$guard" <<<"$(payload "cat$(printf ' keys/id_rsa%.0s' $(seq 1 12000))")" 2>/dev/null)" in *'"deny"'*) got=deny ;; esac
if [ "$got" = deny ]; then ok "twelve thousand private keys in one cat are refused"
else bad "twelve thousand private keys in one cat are refused" "want deny, got $got"; fi

# The probes, then the corpus, one case each.
PROBE_LOG="$KIT_TMP/probes" probes "$guard" > /dev/null
while IFS=$'\t' read -r name rc; do
  if [ "$rc" -eq 0 ]; then ok "probe: $name"; else bad "probe: $name" "the guard fails open"; fi
done < "$KIT_TMP/probes"

total="$(grep -cE '^(deny|allow)	' "$CASES")"
# Before a mutation pass the corpus also records which lines each case ran, so a
# mutant tries first the cases that reach its line, as process-guard's does: with
# no coverage every mutant the corpus kills late ran most of the 700 cases first.
cover=""; [ "${1:-}" != "--mutate" ] || cover="$KIT_TMP/cover"
fails="$(VERBOSE=1 COVER_OUT="$cover" corpus_shards "$guard" "$KIT_TMP/shard" 2> "$KIT_TMP/corpus.err")"
while IFS= read -r line; do bad "corpus" "$line"; done < "$KIT_TMP/corpus.err"
k=0
while [ "$k" -lt $((total - fails)) ]; do ok "corpus"; k=$((k + 1)); done

# The parser `--changed` relies on. Every hunk-header form, because reading an
# omitted length as zero mutates nothing and reports green.
check() { # $1 = name, $2 = got, $3 = want
  if [ "$2" = "$3" ]; then ok "$1"; else bad "$1" "got [$2], want [$3]"; fi
}
check "hunk parser: an omitted length is one line" "$(printf '@@ -10 +12 @@\n' | changed_lines | tr '\n' ' ')" "12 "
check "hunk parser: a deletion touches no line" "$(printf '@@ -10,2 +12,0 @@\n' | changed_lines)" ""
check "hunk parser: ranges" "$(printf '@@ -1,3 +1,3 @@ x\n@@ -40 +41,2 @@\n' | changed_lines | tr '\n' ' ')" "1 2 3 41 42 "

# The order the mutation pass runs the corpus in. It may move a case, never drop
# or repeat one: a lost case is a kill nobody tries, and the verdict depends on
# the set being whole. Plain, it is the file; with killers alone, every line
# once, the newest killer first; with coverage too, every line once, the
# killers that reach the line first, newest first, then the rest of the
# coverage in file order; split in two, the halves are that list. The killers
# read 7, 3, 9, 7, so newest-first and oldest-first differ.
whole="$(awk '{ print NR "\t" $0 }' "$CASES")"
check "mutation order: plain is the file" "$(corpus_order)" "$whole"
printf '7\n3\n9\n7\n' > "$KIT_TMP/k"
o="$(STOP_AT_FIRST=1 KILLERS="$KIT_TMP/k" FIRST_CASES="5 9 3" corpus_order)"
check "mutation order: with coverage, every case once" "$(sort -n <<<"$o")" "$whole"
check "mutation order: with coverage, killers that reach the line first" "$(cut -f1 <<<"$o" | head -3 | tr '\n' ' ')" "9 3 5 "
check "mutation order: the halves are that list" "$(STOP_AT_FIRST=1 KILLERS="$KIT_TMP/k" FIRST_CASES="5 9 3" PART=first corpus_order; \
     STOP_AT_FIRST=1 KILLERS="$KIT_TMP/k" FIRST_CASES="5 9 3" PART=rest corpus_order)" "$o"
o="$(STOP_AT_FIRST=1 KILLERS="$KIT_TMP/k" corpus_order)"
check "mutation order: with killers, every case once" "$(sort -n <<<"$o")" "$whole"
check "mutation order: with killers, newest first" "$(cut -f1 <<<"$o" | head -3 | tr '\n' ' ')" "7 9 3 "
# The shards run every case once: a guard that allows everything gets each deny
# case wrong, and three shards must name the same five as one run, none twice.
printf 'cat >/dev/null\n' > "$KIT_TMP/allow-all"
printf 'deny\tc1\nallow\tc2\ndeny\tc3\n# x\ndeny\tc5\ndeny\tc6\nallow\tc7\ndeny\tc8\n' > "$KIT_TMP/few.tsv"
one="$(CASES="$KIT_TMP/few.tsv" VERBOSE=1 corpus "$KIT_TMP/allow-all" 2>&1 >/dev/null | sort)"
many="$(CASES="$KIT_TMP/few.tsv" VERBOSE=1 CORPUS_JOBS=3 corpus_shards "$KIT_TMP/allow-all" "$KIT_TMP/few" 2>&1 >/dev/null | sort)"
check "corpus shards: every case once, as one run" "$(wc -l <<<"$many" | tr -d ' ') $many" "5 $one"
# And a shard that could not run, or no shard at all, says so on stderr, which the
# suite reads as red, rather than counting a slice of the corpus as passed.
check "corpus shards: a shard that never ran is named" "$(CASES="$KIT_TMP/few.tsv" CORPUS_JOBS=2 corpus_shards \
  "$KIT_TMP/allow-all" "$KIT_TMP/no-such-dir/x" 2>&1 >/dev/null | grep -c 'printed no count')" "2"
check "corpus shards: no shard is named" "$(CORPUS_JOBS=0 corpus_shards "$KIT_TMP/allow-all" "$KIT_TMP/few" 2>&1 >/dev/null)" \
  "corpus_shards: '0' shards, so no case ran"

[ "${1:-}" = "--mutate" ] || kit_done

# The probes and the parser checks too: a parser that misreads hunks would turn
# `--changed` into a green pass that mutated nothing.
[ "$_kit_fail" -eq 0 ] || { echo "a case, a probe or a check is red; fix it before mutating" >&2; kit_done; }

# `--changed`, the pre-commit mode: mutate only the decision lines this change
# touched in the guard, read from `git diff HEAD` against the working-tree file
# this suite mutates — so partial staging cannot point it at the wrong lines.
# The full pass runs instead when the corpus lost or changed a line, or the
# suite or the harness changed: an added case can only raise kills, a removed one
# can unpin lines nobody touched. CI runs the full pass on the pull request.
if [ "${2:-}" = --changed ]; then
  repo="$(cd "$here/.." && pwd -P)"
  removed="$(git -C "$repo" diff HEAD --numstat -- hooks/cases.tsv | awk '{ s += $2 } END { print s + 0 }')"
  if [ "$removed" -gt 0 ] || ! git -C "$repo" diff --quiet HEAD -- hooks/bash-guard.test.sh hooks/guard-test-lib.sh tests/lib/kit.sh; then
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
if COVER="$cover" mutation_pass "$guard" "$tmp"; then ok "mutation pass"; else bad "mutation pass" "a mutant survived, or the pass could not mean anything"; fi
kit_done
