#!/usr/bin/env bash
# Runs `hooks/process-cases.tsv` against `hooks/process-guard.sh`.
#
#   hooks/process-guard.test.sh            run the corpus, report failures
#   hooks/process-guard.test.sh --mutate   also run the mutation pass
#   hooks/process-guard.test.sh --mutate --changed
#                                          only the decision lines this change
#                                          touched — the pre-commit mode
#
# The loops are shared with the other two guard suites in
# `hooks/guard-test-lib.sh`. What is stated here is what makes this guard
# different, and one of the three differences is an inversion:
#
#   * the payload is a Bash command, like the Bash guard's — or an edit tool's
#     path, for the settings files (`@edit`, `@write`, `@notebook` in the corpus);
#   * the decision lines include a `sed` extraction, not only greps;
#   * **it fails open**, where both other guards fail closed.
#
# That last one is why `report_probes` is not called: its wording asserts a
# guard refuses when it cannot run, and here the required behaviour is the
# opposite. Copying the Bash guard's fail-closed default would mean a session
# without `jq` cannot run any command at all, in exchange for enforcing
# bookkeeping — and the first thing anyone would do is remove the hook, taking
# the delete guard's protection with it. The probes below pin the inversion so
# that a later edit toward "consistency" goes red instead of shipping.
#
# ## The mutant runs beside a copy of waiver.sh, and that is load-bearing
#
# The guard finds `waiver.sh` through `dirname "$0"`. Mutants used to be written
# to a bare path in $TMPDIR, so no mutant had `waiver.sh` beside it, the
# recording failed for every one of them, and probe 3 went red on a **byte-
# identical copy of the guard**. Every mutant was killed by its own location:
# `survived=0` was structurally guaranteed and the pass could never report a
# survivor. That is the "gate that had never matched anything" shape this
# repository has shipped twice, found here by an independent audit rather than
# by the pass itself.
#
# So the mutant goes in a directory that carries `waiver.sh` too, and probe 0
# below pins the fix: an unmutated copy in the mutant's own location must still
# record. If that probe ever fails, the mutation numbers underneath it mean
# nothing.
set -uo pipefail
# This suite proves what the hook does where a project asked for the strict mode;
# what it does with no setting is `hooks/guards-mode.test.sh`.
export ORRERY_GUARDS=strict

# The probes build a git repository for the pull-request gate's state, and this
# suite runs as a pre-commit gate, where git exports GIT_DIR into the hook: an
# inherited one wins over `git -C`, and the fixture would be written into the
# repository being committed.
while IFS='=' read -r _var _; do unset "$_var"; done < <(env | grep '^GIT_')

here="$(cd "$(dirname "$0")" && pwd -P)"
guard="$here/process-guard.sh"
CASES="$here/process-cases.tsv"
# The decision lines. `command -v jq` and `[ -n "$cmd" ]` are gone from the
# guard rather than from this list: the pass showed neither could be killed,
# because with jq absent the extraction yields an empty string and the
# `-n "$matched"` test reaches the same fail-open by one path instead of three.
# Anchored at the start of a stripped line so a comment *mentioning* a decision
# is not selected as one. `grep -oE` appears in the paragraph above the line it
# describes, and blanking that comment reported a meaningless survivor.
# The pattern pieces are decision lines too. They were not in this list, so a
# commit that changed four of them quoted `survived=0` as evidence and the pass
# had in fact mutated four unrelated lines — a review caught that the numbers
# were about something else entirely. Blanking any of these leaves the variable
# unset under `set -u`, the guard exits non-zero, and every `deny` case in the
# corpus goes red, which is a real kill rather than an artifact. No single quote
# inside it: `\[0-9\].>` stands for `[0-9]'>'`, whose quote once ended the string,
# redirected the rest to a file and left grep a pattern it could not compile.
MUTANTS_RE='^[[:space:]]*(if )?grep -q|^[[:space:]]*if \[ -z "\$\{reason|^[[:space:]]*(case "\$reason" in|\[ -z "\$reason" \] \|\| reason=|case "\$nl\$waived"|\[ -n "\$act" \])|^\[ -z "\$waived" \] \|\| record_waivers|^(simple|reads|txt|vflag|us|executors)=|^case "\$cmd" in|^\[ -z "\$(view|simple)" \]|^(assign|pos|ghflags|gitflags|cfg|cfgpath|target|settings_msg)=|^[[:space:]]*(scan|pr|prmatch|log|top|rec|base|last|waived|first|pushmatch|def|cur|head|work|checking|branch|ref|remote|there|unrec|tip|why|id|named)=|^[[:space:]]*(\{ ! git|\|\| \{ \[ -n "\$base"|&& ! \{ git|if record_missing|git -C "\$top" check-ignore|if \[ -n "\$log" \]|if \[ -n "\$first" \]|if \[ "\$u" = 1|\|\| ! git|-u\||-d\||--all\||\[ "\$(src|dst)" !=|\[ -n "\$remote"|\[ "\$\{#refs|src="\$\{src#|case "\$dst"|git -C "\$top" show-ref|w="\$\{w#)|^if \[ -n "\$pushmatch" \]|^[[:space:]]*fp="\$\(fingerprint\)"|^if \[ -n "\$prmatch" \]|^[[:space:]]*if \[ -n "\$top" \]|^[[:space:]]*if \[ -n "\$log" \]|^[[:space:]]*if \[ -z "\$waived" \]|^[[:space:]]*waive "|^[[:space:]]*if \(|^[[:space:]]*\[ "\$v" != |^[[:space:]]*\[ -z "\$log" \] \|\| \{ verdict_for|^[[:space:]]*&& ! \{ kept_local|^[[:space:]]*\|\| git -C "\$top" rev-parse -q --verify main|^(base_ref|change_id|branch_paths)\(\)|^[[:space:]]*\| git -C "\$top" patch-id|^[[:space:]]*(if \[ "\$\{1:-\}" = --audited|\[ -z "\$checking" \]|\[ -n "\$checking" \]|if \[ -n "\$checking" \]|if \[ -z "\$log" \]; then printf|verdict_for "\$checking"|if \[ -z "\$why" \]; then printf|printf .%s\\n. "\$why"|\[ -n "\$base" \] \|\||\[ -n "\$tip" \] \|\||\[ -n "\$why\$id" \]|if \[ -n "\$why" \]; then why|if \[ "\$c" = - \]|r="" k=|if \[ "\$r" != "\$tip" \]|n=\$\(\(n|\[ -n "\$r" \] \|\||\[ -z "\$r" \] \|\||if \[ "\$r" = "\$tip" \]|\[ -n "\$since" \] \|\||if \[ -n "\$k" \]|END \{ for \(c in at\)|done < <\(awk|if \[ -z "\$since" \] && \[ "\$nc"|if \[ -n "\$since" \] && git|why="\$why Changed|\{ IFS= read -r named|if \(q != ""\)|print \(r ~|if \(w\[i\] (==|~)|if \[ -z "\$waived" \] && \[|if \[ -n "\$log" \] && \[ -z "\$waived" \])|^[[:space:]]*(sent|n|unread|push|cur|bsnl|pn|named)=|^[[:space:]]*(while IFS=|\[ "\$top" != "\$\(orrery_main|printf .%s\\n. "\$src"|if \[ -n "\$sent" \]|else input=|if \[ "\$skip" = 0 \]|if \[ "\$\(grep -oE|\[ "\$\{#t\}"|rest=|read -ra words|for w in \${words|\[ "\$\(grep -oE "\(\^|case "\$w" in :\*\)|\[\[ "\$w" =~|\[0-9\].>|\[\[ "\$rest" =~|if \[ -n "\$there" \]|\[ -z "\$pn" \]|\[ -z "\$pushmatch" \])|^[[:space:]]*(\[ -z "\$top" \] \|\| git -C "\$top" rev-parse)|^[[:space:]]*named_note$'

tmp="${TMPDIR:-/tmp}/orrery-process-guard-test.$$"
mutdir="$tmp.mut"
fakebin="$tmp.bin"
# Every waiver the guard records during this run lands in the fixture
# repository below and not in this one's own log. A suite that writes to the
# file it is testing leaves evidence of skips that never happened.
unset ORRERY_WAIVER_LOG
trap 'rm -rf "$tmp" "$tmp".*' EXIT
mkdir -p "$fakebin" "$mutdir"
cp "$here/waiver.sh" "$here/orrery-config.sh" "$mutdir/"
ln -s "$(command -v cat)" "$fakebin/cat"
ln -s "$(command -v bash)" "$fakebin/bash"
# A UTF-8 locale, where one is installed: in it a character is not a byte.
utf8="$(locale -a 2>/dev/null | grep -iE '^(en_US|C)\.utf-?8$' | head -1 || true)"

# shellcheck source=hooks/guard-test-lib.sh
. "$here/guard-test-lib.sh"

payload() { # $1 = command, $2 = tool_use_id or `@push`, $3 = cwd (default: none, the launch directory)
  local u="${2:-toolu_test}" d="${3:-}"
  # `@edit <path>`, `@write <path>`, `@notebook <path>`: an edit tool's payload,
  # carrying the path where that tool carries it and no command at all;
  # `@nopath`, one carrying neither.
  case "$1" in
    @nopath) jq -n '{session_id:"test-session",tool_input:{content:"x"}}'; return ;;
    "@edit "*|"@write "*) jq -n --arg p "${1#* }" '{session_id:"test-session",tool_input:{file_path:$p,content:"x"}}'; return ;;
    "@notebook "*) jq -n --arg p "${1#* }" '{session_id:"test-session",tool_input:{notebook_path:$p,new_source:"x"}}'; return ;;
  esac
  [ "$u" != @push ] || { u=toolu_test; d="$push"; }
  # A corpus line is one line, its fields split by tabs: ⏎ in it is a newline
  # of the command, ⇥ a tab and ␍ a carriage return.
  set -- "${1//⏎/$'\n'}"; set -- "${1//⇥/$'\t'}"; set -- "${1//␍/$'\r'}"
  jq -n --arg c "$1" --arg u "$u" --arg d "$d" \
    '{session_id:"test-session",tool_use_id:$u,tool_input:{command:$c}} + (if $d == "" then {} else {cwd:$d} end)'
}

# The pull-request gate reads the session's call log and keeps its state beside
# it, in the main checkout's `.orrery/local/`. Neither may be this repository's:
# a session here has a log and CI has none, so reading it made the corpus mean
# different things in the two places. The corpus runs in a fixture repository
# with no log and no record of the work — every `gh pr create` in it is refused
# for the record, which is what pins the matcher — and the probes below build
# the log and the record they need, on a branch of their own.
unset ORRERY_CALL_LOG
gh='{"tracker":"github","records":"committed"}'
# The three fixtures, built by one function so each parallel mutant can have
# its own set made the same way rather than copied: a `cp -R` copy let three
# mutants live that a freshly built set kills.
fixtures() { # $1 = path prefix — sets repo, repo2 and push
  repo="$1.repo"
  mkdir -p "$repo"
  git init -q -b main "$repo"
  git -C "$repo" config user.email test@example.invalid
  git -C "$repo" config user.name process-guard-test
  git -C "$repo" commit -q --allow-empty -m init
  mkdir -p "$repo/.orrery"; printf '%s' "$gh" > "$repo/.orrery/config.json"
  export CLAUDE_PROJECT_DIR="$repo"
  repo2="$1.repo2"; mkdir -p "$repo2/.orrery"; git init -q -b main "$repo2"; : > "$repo2/.orrery/local"
  printf '%s' "$gh" > "$repo2/.orrery/config.json"
  # Without a tracker the gated act is a branch's first push. `feat` is checked
  # out and already on the remote, `solo` is not, `main` is the default branch.
  push="$1.push"; git init -q -b main "$push"
  git -C "$push" config user.email test@example.invalid; git -C "$push" config user.name process-guard-test
  git -C "$push" commit -q --allow-empty -m init; git -C "$push" remote add origin "$1.nowhere"
  git -C "$push" branch solo; git -C "$push" checkout -q -b feat; git -C "$push" tag v1
  git -C "$push" update-ref refs/remotes/origin/main main; git -C "$push" update-ref refs/remotes/origin/feat feat
  git -C "$repo2" config user.email test@example.invalid; git -C "$repo2" config user.name process-guard-test
}
base="$tmp"
fixtures "$base"
fp="$(printf '%s' test-session | shasum -a 256 2>/dev/null | cut -c1-8)"
[ -n "$fp" ] || fp="$(printf '%s' test-session | sha256sum | cut -c1-8)"
# Fixture times, generated rather than written: a literal date in a shipped file
# is residue to `sanitize-scan.sh`. Only their order matters.
d="$(date -u +%Y)-01-01T00:00:0"
row() { printf '%s\t%s\t%s\t%s\tno\t%s\t%s\n' "$1" "$fp" "$2" "$3" "$4" "$5"; }
vrow() { printf '%s\t%s\tAgent\tauditor\t%s\t%s\tav\n' "${d}5Z" "${3:-$fp}" "$1" "$2"; } # $1 = commit, $2 = verdict, $3 = fingerprint

pass=0 fail=0
ok()  { pass=$((pass + 1)); printf '\033[32m✓\033[0m %s\n' "$1"; }
bad() { fail=$((fail + 1)); printf '\033[31m✗\033[0m %s — %s\n' "$1" "$2"; }

# Under STOP_AT_FIRST, the mutation pass's mode, the question is only whether a
# mutant is killed: once a probe has failed, the next of these prints the count
# so far and ends the probes' subshell, and the minutes of probes after it are
# not spent. Between groups and inside the two long loops rather than at every
# count, so a probe added later needs nothing; unset, every probe runs.
stop_early() { [ -z "${STOP_AT_FIRST:-}" ] || [ "$fails" -eq 0 ] || { echo "$fails"; exit 0; }; }

# What a corpus of commands cannot express. Three properties, and the first two
# are the inversion: this guard must let through what it cannot read.
probes() { # $1 = guard path — prints how many it gets wrong
  local fails=0 out log
  # Unparseable input passes through. The Bash guard denies here on purpose;
  # this one must not, or a malformed payload stops all work.
  out="$(printf 'not json at all' | bash "$1" 2>/dev/null || true)"
  grep -q '"deny"' <<<"$out" && fails=$((fails + 1))

  # No jq, same direction.
  out="$(payload 'gh pr create --fill' \
    | PATH="$fakebin" "$fakebin/bash" "$1" 2>/dev/null || true)"
  grep -q '"deny"' <<<"$out" && fails=$((fails + 1))
  # And for an edit tool on a settings file: the fail-open holds there too.
  out="$(payload '@write /repo/.orrery/config.json' \
    | PATH="$fakebin" "$fakebin/bash" "$1" 2>/dev/null || true)"
  grep -q '"deny"' <<<"$out" && fails=$((fails + 1))

  # The waiver is recorded before the command is allowed. An escape that
  # permits without recording is the silence this whole mechanism exists to
  # end, and it would look identical from the session's side.
  log="$repo/.orrery/local/waivers.tsv"
  mkdir -p "$repo/.orrery/local"; : > "$log"
  payload 'ORRERY_WAIVE="mid-incident, owner said so" gh pr create --fill' \
    | bash "$1" >/dev/null 2>&1 || true
  grep -q 'gh pr create	mid-incident, owner said so' "$log" 2>/dev/null || fails=$((fails + 1))
  # A reason over two lines, read as lines, matched nothing and passed with no
  # row. It is one waiver: recorded as written, a parenthesis, a semicolon and
  # a character of two bytes kept, the newline a space.
  : > "$log"
  payload 'ORRERY_WAIVE="owner: café — ship (audit later);⏎fine" gh pr create --fill' \
    | bash "$1" >/dev/null 2>&1 || true
  grep -q 'gh pr create	owner: café — ship (audit later); fine$' "$log" 2>/dev/null || fails=$((fails + 1))
  # Found by both readings — a `#` makes the command not simple — it is one row.
  : > "$log"
  payload 'ORRERY_WAIVE="owner: a b #x" gh pr create --fill' | bash "$1" >/dev/null 2>&1 || true
  [ "$(grep -c 'gh pr create	owner: a b #x$' "$log" 2>/dev/null)" = 1 ] && [ "$(wc -l < "$log" | tr -d ' ')" = 1 ] || fails=$((fails + 1))
  # And over two lines there, where only the view sees it: one row.
  : > "$log"
  payload 'ORRERY_WAIVE="owner: a #x⏎b" gh pr create --fill' | bash "$1" >/dev/null 2>&1 || true
  [ "$(cut -f4-5 "$log" 2>/dev/null)" = "gh pr create	owner: a #x b" ] || fails=$((fails + 1))
  # With characters of several bytes before the waiver, in a UTF-8 locale: the
  # reason is cut from the command by byte offsets, whatever the locale.
  if [ -n "$utf8" ]; then
    : > "$log"
    payload 'echo "café —"; ORRERY_WAIVE="owner: ship (audit later); fine" gh pr create --fill' \
      | LC_ALL="$utf8" bash "$1" >/dev/null 2>&1 || true
    grep -q 'gh pr create	owner: ship (audit later); fine$' "$log" 2>/dev/null || fails=$((fails + 1))
  fi
  rm -f "$log"
  # A multi-line waiver that cannot be written is refused like any other.
  out="$(payload 'ORRERY_WAIVE="cannot⏎be written" gh pr create --fill' toolu_test "$repo2" \
    | bash "$1" 2>/dev/null || true)"
  grep -q '"deny"' <<<"$out" || fails=$((fails + 1))
  stop_early
  # The guard answers on any input, far inside the hook's timeout — a hook that
  # times out passes the call. Each runs under a limit of CPU seconds, not a
  # clock: killed, it prints nothing and the verdict below is wrong. 64 KB of
  # quoted newlines, on the path that lifts (passes) and the one that reads
  # lines too (refuses); one quoted word of 60 KB; thousands of heredoc openers
  # with no terminator, three to a line or one; and over 64 KB, read as lines.
  local big nls words1 hd3 hd1
  printf -v big '%070000d' 0; printf -v words1 '%060000d' 0
  nls="$(yes a | head -n 30000)"; hd3="$(yes 'cat <<A <<B <<C' | head -n 3000)"; hd1="$(yes 'cat <<A' | head -n 7000)"
  for c in "allow notify send dev \"$nls"$'\n'"gh pr create --fill\"" "deny notify send dev \"#x $nls"$'\n'"gh pr create --fill\"" \
           "allow notify send dev \"$words1"$'\n'"gh pr create --fill\"" "deny $hd3"$'\n'"gh pr create --fill" "deny $hd1"$'\n'"gh pr create --fill" \
           "deny echo \"$big"$'\n'"gh pr create --fill\"" "allow cat > big.md <<'EOF'"$'\n'"$big"$'\n'"gh pr create --fill"$'\n'"EOF" \
           "deny cat > big.md <<'EOF'"$'\n'"$big"$'\n'"EOF"$'\n'"gh pr create --fill"; do
    out="$(payload "${c#* }" | ( ulimit -t 2; bash "$1" 2>/dev/null ); echo "exit $?")"
    i=allow; grep -q '"deny"' <<<"$out" && i=deny
    [ "$i" = "${c%% *}" ] && [ "${out##*exit }" = 0 ] || { fails=$((fails + 1)); [ -z "${VERBOSE:-}" ] || printf '  bound: want %s, got %s (%s), %.40s\n' "${c%% *}" "$i" "${out##*exit }" "${c#* }" >&2; }
  done
  stop_early

  # The inverse, which is the claim the header actually makes: a recording that
  # CANNOT be written denies rather than permitting silently. This was
  # `|| true` followed by `exit 0`, so an unwritable log granted the exemption
  # and left nothing at all — a third state the file's own header says does not
  # exist. The second repository's `.orrery/local` is a file, so nothing can be
  # written under it.
  out="$(payload 'ORRERY_WAIVE="cannot be written" gh pr create --fill' toolu_test "$repo2" \
    | bash "$1" 2>/dev/null || true)"
  grep -q '"deny"' <<<"$out" || fails=$((fails + 1))
  stop_early

  # --- the record half. No record, with an auditor that would pass the other
  # half: refused, and the refusal names the way to write one.
  local calls="$repo/.orrery/local/calls.tsv" state="$repo/.orrery/local/pr-gate.tsv" pr='gh pr create --head withrec --fill'
  local work rec
  rm -f "$state"; : > "$calls"; row ${d}1Z Agent auditor ran toolu_r0 >> "$calls"
  git -C "$repo" branch -q withrec
  out="$(payload "$pr" toolu_r1 | bash "$1" 2>/dev/null || true)"
  grep -q 'record.sh write' <<<"$out" || fails=$((fails + 1))
  # A branch not in this clone is said to be one, never asked for a record: a
  # name, a remote's spelling, a flag read as the name, a branch only on the
  # remote. With records committed, and with the log off and records local.
  git -C "$repo" update-ref refs/remotes/origin/remoteonly HEAD
  for c in 'gh pr create --head feature/x --fill' 'gh pr create --head origin/B --fill' 'gh pr create --head --fill' 'gh pr create --head remoteonly --fill'; do
    out="$(payload "$c" toolu_nb | bash "$1" 2>/dev/null || true)"
    grep -q 'is not a branch in this clone' <<<"$out" && ! grep -q 'record.sh write' <<<"$out" || fails=$((fails + 1))
  done
  stop_early
  git -C "$repo" update-ref -d refs/remotes/origin/remoteonly
  printf '{"tracker":"github","callLog":false}' > "$repo/.orrery/config.json"
  out="$(payload 'gh pr create --head feature/x --fill' toolu_nb | bash "$1" 2>/dev/null || true)"
  grep -q 'is not a branch in this clone' <<<"$out" && ! grep -q 'record.sh write' <<<"$out" || fails=$((fails + 1))
  printf '%s' "$gh" > "$repo/.orrery/config.json"
  # On disk but not committed is still refused: the pull request carries HEAD.
  git -C "$repo" checkout -q -B withrec
  work="withrec"; rec="$repo/.orrery/work/$work/retrospective.md"
  mkdir -p "$(dirname "$rec")"; printf '# Retrospective — %s\n' "$work" > "$rec"
  out="$(payload "$pr" toolu_r2 | bash "$1" 2>/dev/null || true)"
  grep -q 'record.sh write' <<<"$out" || fails=$((fails + 1))
  grep -q 'commit it with the work' <<<"$out" || fails=$((fails + 1))
  stop_early
  # Local once and committed now: the exclude line Orrery wrote is a leftover,
  # not the project's rule. The file on disk is still not enough, and the line
  # goes — while a rule the project spelled itself stays where it is.
  printf '# theirs\n/.orrery/work/\n/scratch/\n' > "$repo/.git/info/exclude"
  out="$(payload "$pr" toolu_r2b | bash "$1" 2>/dev/null || true)"
  grep -q 'commit it with the work' <<<"$out" || fails=$((fails + 1))
  [ "$(cat "$repo/.git/info/exclude")" = "# theirs
/scratch/" ] || fails=$((fails + 1))
  : > "$repo/.git/info/exclude"
  # Where the project ignores its work, on disk is all there can be — and a
  # refusal there says to write it, never to commit what cannot be committed.
  printf '.orrery/work/\n' > "$repo/.gitignore"
  out="$(payload "$pr" toolu_r3 | bash "$1" 2>/dev/null || true)"
  grep -q 'record.sh write' <<<"$out" && fails=$((fails + 1))
  mv "$rec" "$rec.off"; out="$(payload "$pr" toolu_r3b | bash "$1" 2>/dev/null || true)"; mv "$rec.off" "$rec"
  grep -q 'is never committed' <<<"$out" && ! grep -q 'commit it with' <<<"$out" || fails=$((fails + 1))
  rm -f "$repo/.gitignore"
  # The same where nothing is ignored yet and the project does not commit its
  # records, which is the default: the first write is what ignores them.
  printf '{"tracker":"github"}' > "$repo/.orrery/config.json"
  out="$(payload "$pr" toolu_r3c | bash "$1" 2>/dev/null || true)"
  grep -q 'record.sh write' <<<"$out" && fails=$((fails + 1))
  mv "$rec" "$rec.off"; out="$(payload "$pr" toolu_r3d | bash "$1" 2>/dev/null || true)"; mv "$rec.off" "$rec"
  grep -q 'is never committed' <<<"$out" && ! grep -q 'commit it with' <<<"$out" || fails=$((fails + 1))
  printf '%s' "$gh" > "$repo/.orrery/config.json"
  git -C "$repo" add .orrery/work && git -C "$repo" commit -q -m rec
  # The same name again after that record merged: the old record does not count.
  git -C "$repo" update-ref refs/remotes/origin/HEAD HEAD
  out="$(payload "$pr" toolu_r4 | bash "$1" 2>/dev/null || true)"
  grep -q 'record.sh write' <<<"$out" || fails=$((fails + 1))
  git -C "$repo" update-ref -d refs/remotes/origin/HEAD
  rm -f "$calls"
  stop_early

  # --- the auditor half, with the record committed. A verdict is about the
  # change at the commit it names, recorded in any session; each probe states
  # the rows it is read against. `G` runs the guard on a command in `$repo`.
  G() { payload "$1" "${2:-toolu_g}" | bash "$gp" 2>/dev/null || true; }
  local gp="$1" A O F T T2 m0 i fake
  m0="$(git -C "$repo" rev-parse main)"
  printf 'one\ntwo\nthree\n' > "$repo/code.txt"; git -C "$repo" add code.txt; git -C "$repo" commit -q -m code
  A="$(git -C "$repo" rev-parse HEAD)"
  # No log: passes, as it does in a host that has not logged yet.
  G "$pr" | grep -q '"deny"' && fails=$((fails + 1))
  # A log with no verdict: refused, naming the branch, its tip and its paths.
  : > "$calls"; row ${d}1Z Bash - call toolu_b >> "$calls"
  out="$(G "$pr")"
  grep -q "covers withrec at ${A:0:12}" <<<"$out" && grep -q 'It touches: code.txt' <<<"$out" || fails=$((fails + 1))
  grep -q 'retrospective' <<<"$out" && fails=$((fails + 1))
  stop_early
  # Another branch's pass is no pass for this one, and the refusal names it.
  git -C "$repo" checkout -q -b other main; : > "$repo/other.txt"; mkdir -p "$repo/.orrery/work/other"
  : > "$repo/.orrery/work/other/retrospective.md"; git -C "$repo" add -f other.txt .orrery/work/other; git -C "$repo" commit -q -m other
  O="$(git -C "$repo" rev-parse HEAD)"; git -C "$repo" checkout -q withrec
  vrow "$O" pass >> "$calls"
  G "$pr" | grep -q "${O:0:12} no match" || fails=$((fails + 1))
  # This change's pass, recorded by another session, opens it — while another
  # auditor is spawned and still running, which no longer owes anything here.
  vrow "$A" pass ffffffff >> "$calls"
  row ${d}6Z Agent auditor call toolu_q >> "$calls"; row ${d}6Z Agent auditor ran toolu_q >> "$calls"
  G "$pr" | grep -q '"deny"' && fails=$((fails + 1))
  # Opening it consumed nothing and left no state: the next create passes too.
  G "$pr" toolu_p2 | grep -q '"deny"' && fails=$((fails + 1))
  [ -e "$state" ] && fails=$((fails + 1))
  stop_early
  # A newer fail, then a newer unreadable verdict, on the same commit refuse by name.
  vrow "$A" fail >> "$calls"; G "$pr" | grep -q 'is BLOCKING FINDINGS' || fails=$((fails + 1))
  vrow "$A" unread >> "$calls"; G "$pr" | grep -q 'none of CLEAN' || fails=$((fails + 1))
  # A short id binds, and the newest row decides.
  vrow "${A:0:7}" pass >> "$calls"; G "$pr" | grep -q '"deny"' && fails=$((fails + 1))
  # An id that resolves to nothing is never a match, and is said.
  : > "$calls"; fake="$(printf '%064d' 7)"; vrow "$fake" pass >> "$calls"
  G "$pr" | grep -q "${fake:0:12} not in this clone" || fails=$((fails + 1))
  # Rows naming no commit alone: refused, saying a running session may hold the old auditor.
  : > "$calls"; vrow - pass >> "$calls"; G "$pr" | grep -q 'restart it first' || fails=$((fails + 1))
  stop_early
  # A fix after the audit voids it, and the refusal names what changed since.
  : > "$calls"; vrow "$A" pass >> "$calls"
  printf 'four\n' >> "$repo/code.txt"; git -C "$repo" commit -q -am fix; F="$(git -C "$repo" rev-parse HEAD)"
  G "$pr" | grep -q "Changed since ${A:0:12}: code.txt" || fails=$((fails + 1))
  # A re-audit naming the head passes; then only the record lands after it.
  vrow "$F" pass >> "$calls"; G "$pr" | grep -q '"deny"' && fails=$((fails + 1))
  mkdir -p "$repo/.orrery/work/withrec/progress"; : > "$repo/.orrery/work/withrec/handoff.md"; : > "$repo/.orrery/work/withrec/progress/a.md"
  printf 'done\n' >> "$rec"; git -C "$repo" add .orrery/work; git -C "$repo" commit -q -m record
  G "$pr" | grep -q '"deny"' && fails=$((fails + 1))
  # Anything else after it — one line of a shipped list — refuses.
  printf 'x\tlab\n' >> "$repo/SHIPLIST"; git -C "$repo" add SHIPLIST; git -C "$repo" commit -q -m late
  G "$pr" | grep -q 'No auditor' || fails=$((fails + 1))
  stop_early
  git -C "$repo" reset -q --hard HEAD~1
  # A clean rebase onto a main that moved elsewhere keeps the verdict.
  git -C "$repo" checkout -q main; : > "$repo/main.txt"; git -C "$repo" add main.txt; git -C "$repo" commit -q -m moved
  git -C "$repo" checkout -q withrec; git -C "$repo" rebase -q main
  G "$pr" | grep -q '"deny"' && fails=$((fails + 1))
  # The same commit made to other content — as a conflict resolved differently
  # would — refuses.
  printf 'other\n' > "$repo/code.txt"; git -C "$repo" commit -q --amend -am fix2
  G "$pr" | grep -q 'No auditor' || fails=$((fails + 1))
  # Empty is nothing, decided first: with no default branch, a row naming the
  # tip's exact commit does not open it.
  T="$(git -C "$repo" rev-parse HEAD)"; vrow "$T" pass >> "$calls"
  git -C "$repo" branch -q -m main main0
  G "$pr" | grep -q 'does not resolve' || fails=$((fails + 1))
  stop_early
  git -C "$repo" branch -q -m main0 main
  # The patch id is bounded at 20 commits, and once the bound has skipped a row
  # nothing older matches, not even the exact commit: a skipped row may be a newer
  # verdict on the same change.
  git -C "$repo" commit -q --amend -m same; T2="$(git -C "$repo" rev-parse HEAD)"
  : > "$calls"; vrow "$T" pass >> "$calls"
  for i in $(seq 1 19); do vrow "$(printf '%040d' "$i")" fail >> "$calls"; done
  G "$pr" | grep -q '"deny"' && fails=$((fails + 1))
  vrow "$(printf '%040d' 20)" fail >> "$calls"
  G "$pr" | grep -q '1 older not compared' || fails=$((fails + 1))
  : > "$calls"; vrow "$T2" pass >> "$calls"
  for i in $(seq 1 25); do vrow "$(printf '%040d' "$i")" fail >> "$calls"; done
  G "$pr" | grep -q '6 older not compared' || fails=$((fails + 1))
  # Right at the bound, before anything was skipped, the exact commit still
  # matches, and with no process.
  : > "$calls"; vrow "$T2" pass >> "$calls"
  for i in $(seq 1 20); do vrow "$(printf '%040d' "$i")" fail >> "$calls"; done
  G "$pr" | grep -q '"deny"' && fails=$((fails + 1))
  stop_early
  # Pushed, and the remote's branch is not this one: the pull request would open
  # from the remote's, so push first.
  git -C "$repo" update-ref refs/remotes/origin/withrec "$A"
  G "$pr" | grep -q 'Push first' || fails=$((fails + 1))
  git -C "$repo" update-ref -d refs/remotes/origin/withrec
  # A leftover gate state from an older version decides nothing.
  : > "$calls"; vrow "$T2" pass >> "$calls"
  printf '%s\t%s\ttoolu_x\n' "${d}9Z" "$fp" > "$state"; G "$pr" | grep -q '"deny"' && fails=$((fails + 1)); rm -f "$state"
  # --head, named first: from a tree on `other`, whose own pass is the only row,
  # withrec is what is opened, in each plain spelling.
  git -C "$repo" checkout -q other; : > "$calls"; vrow "$O" pass >> "$calls"
  for c in "$pr" "gh pr create --head=withrec" "gh pr create --head me:withrec" "gh -R o/r pr create --head withrec"; do
    G "$c" | grep -q 'covers withrec' || fails=$((fails + 1))
  done
  vrow "$T2" pass >> "$calls"; G "gh pr create --head withrec" | grep -q '"deny"' && fails=$((fails + 1))
  stop_early
  # Records kept local, opened from a linked tree for another branch: that
  # branch's record on disk in the main checkout, where `work-archive.sh` copies
  # it, is the record.
  git -C "$repo" checkout -q main
  printf '{"tracker":"github"}' > "$repo/.orrery/config.json"; git -C "$repo" branch -q late main
  git -C "$repo" worktree add -q -b wtb "$repo.wt" main 2>/dev/null
  mkdir -p "$repo.wt/.orrery"; printf '{"tracker":"github"}' > "$repo.wt/.orrery/config.json"
  payload 'gh pr create --head late' toolu_w "$repo.wt" | bash "$1" 2>/dev/null | grep -q 'record.sh write' || fails=$((fails + 1))
  mkdir -p "$repo/.orrery/work/late"; : > "$repo/.orrery/work/late/retrospective.md"
  payload 'gh pr create --head late' toolu_w "$repo.wt" | bash "$1" 2>/dev/null | grep -q 'record.sh write' && fails=$((fails + 1))
  git -C "$repo" worktree remove --force "$repo.wt"; git -C "$repo" branch -q -D wtb late
  rm -rf "$repo/.orrery/work/late"; printf '%s' "$gh" > "$repo/.orrery/config.json"; git -C "$repo" checkout -q other
  stop_early
  # Every create the audits ran, from the audited `other`, with withrec unaudited.
  # ok: passes, keyed to `other`; A: refused, keyed to withrec; first: no plain
  # --head first; twice: a head flag spelled twice, or a call too long to read;
  # one: two creates; no: refused otherwise. ⏎ is a newline, ⇥ a tab. Spellings
  # that hide a second flag from the count (`--he"ad"`, `-\H`) are the header's.
  : > "$calls"; vrow "$O" pass >> "$calls"
  local want c long; printf -v long '%070000d' 0
  G "gh pr create --head other --title \"$long\"" | grep -q 'cannot tell which branch' || fails=$((fails + 1))
  # A head flag in prose is refused, and the refusal says where prose goes.
  G 'gh pr create --head other --title "Fix -H handling"' | grep -q -- '--body-file' || fails=$((fails + 1))
  while read -r want c; do
    c="${c//⏎/$'\n'}"; out="$(G "${c//⇥/$'\t'}")"
    case "$want" in
      ok) ! grep -q '"deny"' <<<"$out" ;; A) grep -q 'covers withrec' <<<"$out" ;;
      first) grep -q 'with --head first' <<<"$out" ;; twice) grep -q 'cannot tell which branch' <<<"$out" ;;
      one) grep -q 'one pull request per command' <<<"$out" ;; *) grep -q '"deny"' <<<"$out" ;;
    esac || { fails=$((fails + 1)); [ -z "${VERBOSE:-}" ] || printf '  probe %s: %s\n' "$want" "$c" >&2; }
    stop_early
  done <<'CASES'
first gh pr create --fill
ok gh pr create --head other --title "a; b" --body "$(cat <<'EOF'⏎text; with --head mentioned⏎EOF⏎)"
A git checkout withrec⏎gh pr create --head withrec --fill
first gh pr create --title "feat: x" --body-file f
first gh pr create --title "feat(hooks): the gate reads one branch (#54500)" --body-file /tmp/body.md
first gh pr create --title "t" --body "$(cat <<'EOF2'⏎## Summary⏎- a; b | c & d --head withrec mention⏎EOF2⏎)"
ok gh pr create --head other --title "a; b"
first gh pr create --base main --head other --fill
first gh pr create --title "a; b" --head other
first gh pr create --title "T" --head other --body "x"
ok gh pr create \⏎  --head other \⏎  --title "t" \⏎  --body "b"
ok gh pr create --head other \⏎  --title "t" \⏎  --body "b"
first gh pr create --title "t" \⏎  --body "b" \⏎  --head other
first gh pr create --base main --title "t" --body "$(cat <<'EOF2'⏎text⏎EOF2⏎)" --head other
twice gh pr create --head other --title "fix: the gate reads --head simply" --fill
twice gh pr create --head other --title "t" --body "Mentions --head and -H in prose"
twice gh pr create --head other --title "curl -H 'x: y' example" --fill
ok gh pr create --head other --body-file body.md --title "x" --label a --draft
ok gh pr create --head other --fill 2>&1 | tail -3
ok gh pr create --head other --fill && gh pr view --json url
ok git push -u origin other && gh pr create --head other --fill
first git push -u origin other && gh pr create --fill
first gh pr create --head "$(git branch --show-current)" --fill
first gh pr create --head $(git branch --show-current) --fill
first gh pr create --head $BR --fill
first gh pr create -B main -H other -t "x" -b "y"
first gh pr create --title "Title with (parens) and #54500" --body "Closes #54500" --head other
first gh pr create --fill --assignee @me
first gh pr create -w
ok gh pr create --head other --title 'it'"'"'s; done' --fill
first gh pr create --title "x" --body "y⏎z" --head other
first gh pr create --repo o/r --head other --fill
first gh pr create --title "Add -SNAPSHOT handling" --fill
ok gh pr create --head other --title "Add -SNAPSHOT handling"
ok gh pr create --head other --title "Fix e-Health naming"
ok gh pr create --head other --title "x-HEAD pointer"
ok gh pr create --head other --body "see --header parsing"
first git checkout withrec && gh pr create --fill
first git switch withrec; gh pr create --fill
first git checkout -b newwork && git commit -am x && git push -u origin newwork && gh pr create --fill
first cd ../elsewhere && gh pr create --fill
first git -C ../elsewhere checkout withrec; cd ../elsewhere; gh pr create --fill
first gh pr create --fill --head other; git checkout withrec
first H=--head; gh pr create $H withrec
first args=(--head withrec --fill); gh pr create "${args[@]}"
first gh pr create --fill $EXTRA
first gh pr create --title 'see --head other now' --fill
first gh pr create --title "follow-up to --head=other" --fill
first gh pr create --title "x -H other y" --fill
first gh pr create --fill # not --head other this time
first gh pr create --title $T --head=other --body x
first gh pr create --body $BODY -Hother --title t
first gh pr create --title --head=other --fill
first gh pr create --fill --title "docs: gh pr create --head other is keyed"
first gh pr create --fill --title docs:\ use\ --head other\ always
first gh pr create --fill -t "mention --head other"
first gh pr create --fill --body 'x⏎--head other⏎y'
first gh pr create --fill --head other --head "$X"
first gh pr create --fill --head other "${args[@]}"
first gh pr create --fill --head other -R o/r
ok gh pr create --head other --fill && gh pr merge withrec
twice gh pr create --head other --fill -- --head withrec
twice gh pr create --head other --fill $'--head' withrec
twice gh pr create --head other --fill \--head withrec
twice gh pr create --head other --fill --head{,} withrec
twice gh pr create --head other --fill {--head,withrec}
twice gh pr create --head other --fill -wH withrec
twice gh pr create --head other --fill -dHwithrec
twice gh pr create --head other⇥--fill⇥--head⇥withrec
first gh pr create --fill --head other --HEAD withrec
one gh pr create --fill --head other;gh  pr  create --fill
one gh pr create --fill --head other⏎ gh pr create --fill
one gh pr create --fill --head other⏎⇥gh -R o/r pr create --fill
one gh pr create --fill --head other & gh pr create --fill
one gh pr create --fill --head other | gh pr create --fill
one gh pr create --fill --head other || gh pr create --fill
one gh pr create --fill --head other; X=1 Y="a b" command gh pr create --fill
one gh pr create --fill --head other; (gh pr create --fill)
one gh pr create --fill --head other; if true; then gh pr create --fill; fi
one gh pr create --fill --head other; for i in 1; do gh pr create --fill; done
one gh pr create --fill --head other; x=$(gh pr create --fill)
one gh pr create --fill --head other; echo x |gh pr create --fill
one gh pr create --head other;gh pr create
one gh pr create --head other --fill && gh pr create --fill
one gh pr create --fill⏎gh pr create --fill --head other
one gh pr create --head other --fill⏎gh pr create --head withrec --fill
ok gh pr create --head=other --fill
A gh pr create --head other:withrec
ok gh pr create --head o:other
first gh pr create --head (other
no gh pr create --head other/../withrec
no gh pr create --head refs/heads/other
no gh pr create --head heads/other
first gh pr create --head other~0
first gh pr create --head other^
first gh pr create --head other@{0}
ok gh pr create --head other --repo other/repo
twice gh pr create --head withrec --title "see --head other now"
A gh pr create --head withrec --fill
first gh pr create --fill --title 'fix' --body 'follows the PR opened with --head=other'
first gh pr create --fill --title "note" # see also --head=other
first gh pr create --fill --title one --body two --head=other
first gh pr create --title "x" --fill; echo "--head other"
first gh pr create --title "x" --fill | tee --head other
first PR=$(gh pr create --fill)
first url="$(gh pr create --fill)"
first (cd /tmp && gh pr create --head withrec)
first (cd /tmp && gh pr create --head other)
ok PR=$(gh pr create --head other --fill)
ok (cd /tmp && gh pr create --head other --fill)
first # was: gh pr create --head other⏎gh pr create --fill
twice # was: gh pr create --head other⏎gh pr create --head withrec --fill
first echo gh pr create --head other⏎gh pr create --fill
first echo "note: gh pr create --head other⏎more"⏎gh pr create --fill
first gh pr create --fill⏎echo done --head other
first gh pr create -Hwithrec
first gh pr create --title x --head other --head withrec
first gh pr create --title a\;b --head withrec
first gh pr create --title $(echo x;) --head withrec
first gh pr create -H=withrec
first gh pr create --head
first # open it \⏎gh pr create --fill
first echo a\\⏎gh pr create --fill
first gh pr create --title see\ --head=other --fill
twice gh pr create --head withrec --title see\ --head=other
first gh pr create --fill --title mention\ of\ -Hother
first gh pr create --fill -t --head=other
first gh pr create --fill --head=other\ x
first gh pr create --head=other\ x --fill
first gh pr create --fill --title x`echo --head other `--draft
first gh pr create --fill <<<"--head other"
first gh pr create --fill --title x\ --head other
first gh pr create --fill --title "t" \⏎  # --head other
first gh pr create --fill \⏎  --title see\ --head=other
first gh pr create --title t --body see\⏎--head=other
first gh pr create --fill --title 'a' \⏎--head other
ok gh pr create --head other --title "feat: thing"
ok gh pr create --head other --title "a" --body "$(cat <<'EOF2'⏎text of the body⏎EOF2⏎)"
first gh pr create --title "a" --body "b"
first gh pr create -H other -t "x"
ok gh pr create --head other --title "Bump actions/checkout to v5" --fill
first git checkout -- file.txt && gh pr create --fill
first git add -A && git commit -m "switch to x" && git push && gh pr create --fill
first git -C . checkout withrec && gh pr create --fill
first git checkout withrec\⏎ && gh pr create --fill
first git checkout withrec⏎gh pr create --fill
first rtk git switch -c A2 && gh pr create --fill
ok git checkout withrec && gh pr create --head other --fill
A git checkout withrec && gh pr create --head withrec --fill
first gh pr checkout 5 && gh pr create --fill
no git worktree add ../w withrec && cd ../w && gh pr create --fill
first git stash; git checkout⇥withrec; gh pr create --fill
first (git checkout withrec); gh pr create --fill
first git checkout withrec;gh pr create --fill
ok gh pr create --head other --title "t" 2>&1 | tee out.txt
twice gh pr create --head other --title "docs: explain --head" --body-file f
first git switch withrec⏎echo moved⏎gh pr create --fill
first git checkout -b newwork⏎git commit -am x⏎git push -u origin newwork⏎gh pr create --fill
first git fetch origin⏎git checkout withrec && gh pr create --fill
first git checkout withrec && echo ok⏎gh pr create --title "t" --body "b"
twice gh pr create --head other --title "open --head withrec
ok gh pr create --head other --title t --body "$(cat <<'EOF'⏎Fix `--head` parsing⏎EOF⏎)"
twice gh pr create --head other --title t "--head" withrec
ok gh pr create --head other --title "x⏎gh pr create --fill⏎y"
one gh pr create --head other --title "x #y⏎gh pr create --fill⏎y"
CASES
  git -C "$repo" checkout -q other; vrow "$T2" pass >> "$calls"
  # --audited: the same answer, said, from the tree, in any mode, without
  # reading stdin; a missing argument is a usage error.
  # Run where it stands, whatever the project variable names, with a line on
  # stdin that has to be there still when it returns: a guard, or anything it
  # starts, that reads one byte of stdin before it returns takes it. Not a clock
  # — a call returning before stdin closed, timed in whole seconds, failed the
  # real guard under load and killed a slowed mutant for the wrong reason. Seen
  # through a pipe only: a guard that read stdin only from a terminal would pass,
  # and no probe with a pipe on stdin can see that. The exit status and what was
  # left are the last two lines, so what the guard prints before it returns
  # proves nothing; a child it leaves printing afterwards is not ruled out.
  out="$(printf 'unread\n' | { (cd "$repo" && CLAUDE_PROJECT_DIR="$push" ORRERY_GUARDS=off bash "$1" --audited withrec 2>/dev/null); i=$?
    IFS= read -r left; printf '\nexit %s\nstdin %s\n' "$i" "$left"; })"
  [ "$(tail -n 2 <<<"$out")" = "$(printf 'exit 0\nstdin unread')" ] && grep -q "^pass withrec [0-9a-f]\{12\} ${T2:0:12}\$" <<<"$out" || fails=$((fails + 1))
  : > "$calls"; out="$(cd "$repo" && bash "$1" --audited other 2>/dev/null)"; i=$?
  [ "$i" = 1 ] && grep -q 'covers other' <<<"$out" || fails=$((fails + 1))
  # A named auditor spawned after the newest verdict: the refusal, said and at
  # the gate, adds how a named one reports, its first words unchanged. A verdict
  # after the spawn, or an unnamed spawn, adds nothing.
  local nm='A named auditor reports by message'
  printf '%s\t%s\tAgent\torrery:auditor\tyes\tran\ttoolu_nm\n' "${d}6Z" "$fp" >> "$calls"
  out="$(cd "$repo" && bash "$1" --audited other 2>/dev/null)"; grep -q "$nm" <<<"$out" || fails=$((fails + 1))
  out="$(G "$pr")"; grep -q "$nm" <<<"$out" && grep -q 'is where a change heads for main, and no passing audit stands for it' <<<"$out" || fails=$((fails + 1))
  vrow - pass >> "$calls"; G "$pr" | grep -q "$nm" && fails=$((fails + 1))
  row ${d}7Z Agent auditor ran toolu_un >> "$calls"; G "$pr" | grep -q "$nm" && fails=$((fails + 1))
  # A named spawn that never ran is not one whose report went missing.
  printf '%s\t%s\tAgent\tauditor\tyes\tcall\ttoolu_nc\n' "${d}8Z" "$fp" >> "$calls"; G "$pr" | grep -q "$nm" && fails=$((fails + 1))
  : > "$calls"
  out="$(cd "$repo" && bash "$1" --audited nosuch 2>/dev/null)"
  grep -q 'not in this clone' <<<"$out" || fails=$((fails + 1))
  (cd "$repo" && bash "$1" --audited </dev/null >/dev/null 2>&1); [ $? = 2 ] || fails=$((fails + 1))
  stop_early
  # With the log switched off it gives the gate's answer, a pass, and says why.
  printf '{"tracker":"github","records":"committed","callLog":false}' > "$repo/.orrery/config.json"
  out="$(cd "$repo" && bash "$1" --audited other 2>&1)"; i=$?
  [ "$i" = 0 ] && grep -q '^pass other - -$' <<<"$out" && grep -q 'no call log' <<<"$out" || fails=$((fails + 1))
  printf '%s' "$gh" > "$repo/.orrery/config.json"
  git -C "$repo" checkout -q -b reconly main
  mkdir -p "$repo/.orrery/work/reconly"; : > "$repo/.orrery/work/reconly/retrospective.md"
  git -C "$repo" add -f .orrery/work/reconly; git -C "$repo" commit -q -m rec
  out="$(cd "$repo" && bash "$1" --audited reconly 2>/dev/null)"
  grep -q 'nothing is left' <<<"$out" || fails=$((fails + 1))
  git -C "$repo" checkout -q withrec; git -C "$repo" branch -q -D reconly other
  # Quiet mode refuses nothing.
  : > "$calls"; payload "$pr" | ORRERY_GUARDS=off bash "$1" 2>/dev/null | grep -q '"deny"' && fails=$((fails + 1))
  # An escaped pipe in a search pattern is text, not a pull request.
  payload "grep -n 'push\\|gh pr create' f" | bash "$1" 2>/dev/null | grep -q '"deny"' && fails=$((fails + 1))
  stop_early
  # Integration: an auditor's real report, through the recorder, opens it.
  : > "$calls"
  jq -n --arg m "$(printf '## Verdict\nCLEAN\n\n## Audited\n%s\n' "$T2")" --arg d "$repo" \
    '{session_id:"other-session",hook_event_name:"SubagentStop",agent_type:"auditor",agent_id:"ag1",last_assistant_message:$m,cwd:$d}' \
    | bash "$here/call-log.sh" >/dev/null 2>&1
  G "$pr" | grep -q '"deny"' && fails=$((fails + 1))
  # Nobody's diff settings make two changes one: a lossy textconv driver hides
  # an edit, and `diff.context=0` makes the same line added elsewhere the same.
  printf 'code.txt diff=lossy\n' > "$repo/.git/info/attributes"; git -C "$repo" config diff.lossy.textconv true
  printf 'changed\n' > "$repo/code.txt"; git -C "$repo" commit -q -am lossy
  G "$pr" | grep -q 'No auditor' || fails=$((fails + 1))
  rm -f "$repo/.git/info/attributes"; git -C "$repo" config --unset diff.lossy.textconv; git -C "$repo" reset -q --hard "$T2"
  git -C "$repo" checkout -q main; printf '%s\n' a b c d e f g h i j > "$repo/ctx.txt"
  git -C "$repo" add ctx.txt; git -C "$repo" commit -q -m ctx
  git -C "$repo" checkout -q -b cx1; sed -i.bak '2a\
X' "$repo/ctx.txt"; git -C "$repo" commit -q -am x1; : > "$calls"; vrow "$(git -C "$repo" rev-parse HEAD)" pass >> "$calls"
  git -C "$repo" checkout -q -b cx2 main; sed -i.bak '8a\
X' "$repo/ctx.txt"; git -C "$repo" commit -q -am x2; rm -f "$repo/ctx.txt.bak"
  git -C "$repo" config diff.context 0
  out="$(cd "$repo" && bash "$1" --audited cx2 2>/dev/null)"; grep -q 'covers cx2' <<<"$out" || fails=$((fails + 1))
  git -C "$repo" config --unset diff.context
  # A renamed file is named at both paths, so a tier read from them sees both.
  git -C "$repo" checkout -q -b rn main; git -C "$repo" mv ctx.txt moved.txt; git -C "$repo" commit -q -m moved
  out="$(cd "$repo" && bash "$1" --audited rn 2>/dev/null)"; grep -q 'It touches: ctx.txt moved.txt' <<<"$out" || fails=$((fails + 1))
  git -C "$repo" checkout -q withrec; git -C "$repo" branch -q -D cx1 cx2 rn
  # Landing a pod while the default branch moves under it (build-pods). The id
  # keeps three lines of context: a clean update far from the pod's hunk keeps
  # its pass, one beside it does not, nor a resolved conflict until a verdict
  # names the new head. `pa` is the other pod, audited and merged first.
  git -C "$repo" checkout -q -b pb main; printf '%s\n' a b P c d e f g h i j > "$repo/ctx.txt"; printf 'pb\n' > "$repo/book.txt"
  git -C "$repo" add ctx.txt book.txt; git -C "$repo" commit -q -m pb; : > "$calls"; vrow "$(git -C "$repo" rev-parse HEAD)" pass >> "$calls"
  git -C "$repo" checkout -q -b pa main; printf 'far\n' > "$repo/far.txt"; git -C "$repo" add far.txt; git -C "$repo" commit -q -m pa
  vrow "$(git -C "$repo" rev-parse HEAD)" pass >> "$calls"; git -C "$repo" checkout -q main; git -C "$repo" merge -q --no-ff --no-edit pa >/dev/null
  git -C "$repo" checkout -q pb; git -C "$repo" merge -q --no-edit main >/dev/null; (cd "$repo" && bash "$1" --audited pb >/dev/null 2>&1) || fails=$((fails + 1))
  git -C "$repo" checkout -q main; printf '%s\n' a b c D e f g h i j > "$repo/ctx.txt"; git -C "$repo" commit -q -am near
  git -C "$repo" checkout -q pb; git -C "$repo" merge -q --no-edit main >/dev/null; (cd "$repo" && bash "$1" --audited pb >/dev/null 2>&1) && fails=$((fails + 1))
  vrow "$(git -C "$repo" rev-parse HEAD)" pass >> "$calls"; (cd "$repo" && bash "$1" --audited pb >/dev/null 2>&1) || fails=$((fails + 1)); git -C "$repo" checkout -q main; printf 'pc\n' > "$repo/book.txt"
  git -C "$repo" add book.txt; git -C "$repo" commit -q -m pc; git -C "$repo" checkout -q pb
  git -C "$repo" merge -q --no-edit main >/dev/null 2>&1 && fails=$((fails + 1)); printf 'pc\npb\n' > "$repo/book.txt"
  git -C "$repo" add book.txt; git -C "$repo" commit -q --no-edit; (cd "$repo" && bash "$1" --audited pb >/dev/null 2>&1) && fails=$((fails + 1))
  vrow "$(git -C "$repo" rev-parse HEAD)" pass >> "$calls"; (cd "$repo" && bash "$1" --audited pb >/dev/null 2>&1) || fails=$((fails + 1))
  git -C "$repo" checkout -q withrec; git -C "$repo" branch -q -D pa pb
  stop_early
  git -C "$repo" update-ref refs/heads/main "$m0"
  # A waiver passes, and is a row.
  log="$repo/.orrery/local/waivers.tsv"; : > "$log"
  out="$(payload "ORRERY_WAIVE=\"owner: ship it now\" $pr" | bash "$1" 2>/dev/null || true)"
  grep -q '"deny"' <<<"$out" && fails=$((fails + 1))
  grep -q 'gh pr create	owner: ship it now' "$log" 2>/dev/null || fails=$((fails + 1))
  # A heredoc line is text: it neither refuses nor records.
  : > "$log"
  out="$(payload "cat > doc.md <<'EOF'
ORRERY_WAIVE=\"forged\" gh pr create --fill
EOF" | bash "$1" 2>/dev/null || true)"
  grep -q '"deny"' <<<"$out" && fails=$((fails + 1))
  [ -s "$log" ] && fails=$((fails + 1))
  # A project that switched the log off has switched this gate off with it.
  rm -f "$state"; mkdir -p "$repo/.orrery"; printf '{"tracker":"github","callLog":false}' > "$repo/.orrery/config.json"
  out="$(payload "$pr" toolu_p5 | bash "$1" 2>/dev/null || true)"
  grep -q '"deny"' <<<"$out" && fails=$((fails + 1))
  # And a waiver there is still a row, though the auditor half never runs.
  git -C "$repo" checkout -q main
  : > "$log"
  out="$(payload "ORRERY_WAIVE=\"owner: no log here\" $pr" toolu_p6 | bash "$1" 2>/dev/null || true)"
  grep -q '"deny"' <<<"$out" && fails=$((fails + 1))
  grep -q 'owner: no log here' "$log" 2>/dev/null || fails=$((fails + 1))
  rm -f "$log" "$calls" "$state"; printf '%s' "$gh" > "$repo/.orrery/config.json"
  git -C "$repo" branch -q -D withrec; rm -f "$repo/code.txt" "$repo/main.txt"
  stop_early

  # --- without a tracker: the first push of `solo`, with its record committed.
  # The same verdict rule, keyed to the branch pushed, with no window: another
  # commit's pass is none, and a pass naming solo's change from any session is.
  calls="$push/.orrery/local/calls.tsv" log="$push/.orrery/local/waivers.tsv"
  local S later; later="$(($(date -u +%Y) + 1))-01-01T00:00:00Z"
  git -C "$push" checkout -q solo; mkdir -p "$push/.orrery/local" "$push/.orrery/work/solo"
  : > "$push/.orrery/work/solo/retrospective.md"; : > "$push/code.txt"
  # `-f`: the guard ignores `.orrery/work/` here once it has run, where records
  # are local, and an ignored path makes `git add` add nothing at all.
  git -C "$push" add -f .orrery/work code.txt; git -C "$push" commit -q -m rec; S="$(git -C "$push" rev-parse HEAD)"
  # Pushed from `feat`: on the main checkout `solo` is its own work all the same.
  git -C "$push" checkout -q feat
  : > "$calls"; vrow "$O" pass >> "$calls"
  payload 'git push -u origin solo' @push | bash "$1" 2>/dev/null | grep -q 'covers solo' || fails=$((fails + 1))
  vrow "$S" pass ffffffff >> "$calls"
  payload 'git push -u origin solo' @push | bash "$1" 2>/dev/null | grep -q '"deny"' && fails=$((fails + 1))
  stop_early
  # Every push the audits ran, with `solo` audited and `x2` neither audited nor
  # recorded. ok: passes; x2: refused naming x2, so every branch the push sends
  # for the first time is gated; plain: a refspec the reading cannot resolve, or
  # none, refused and told to name the branch; twice: two pushes in one call;
  # no: refused otherwise. The remote's HEAD is set, and `feat` is on `up`, its
  # push remote, which a push naming no remote reads. ⏎ is a newline.
  git -C "$push" branch -q x2 main; git -C "$push" config branch.feat.pushRemote up
  git -C "$push" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/main; git -C "$push" update-ref refs/remotes/up/feat feat
  while read -r want c; do
    out="$(payload "${c//⏎/$'\n'}" @push | bash "$1" 2>/dev/null)"
    case "$want" in
      ok) ! grep -q '"deny"' <<<"$out" ;; x2) grep -q '"deny"' <<<"$out" && grep -q 'x2' <<<"$out" ;;
      plain) grep -q 'Name the branch' <<<"$out" ;; twice) grep -q 'one command per call' <<<"$out" ;;
      *) grep -q '"deny"' <<<"$out" ;;
    esac || { fails=$((fails + 1)); [ -z "${VERBOSE:-}" ] || printf '  probe %s: %s\n' "$want" "$c" >&2; }
    stop_early
  done <<'CASES'
ok git push -u origin solo
x2 git push -u origin solo x2
x2 git push -u origin x2 solo
x2 git push -u origin x2
x2 git push --all origin
no git push -u --all
x2 git push origin --branches
twice git push -u origin solo; git push -u origin x2
twice git push -u origin solo && git push -u origin x2
x2 git push origin solo 2>&1 x2
twice git push -u origin solo⏎git push -u origin x2
twice git push -u origin solo & git push -u origin x2
twice git push -u origin solo || rtk git push -u origin x2
twice git push -u origin solo; git -C . push -u origin x2
twice git push -u origin solo; (git push -u origin x2)
ok git push -u origin solo; echo "then git push again"
twice git push -u origin solo; echo "#x then git push again"
x2 git push -u origin solo \⏎  x2
plain git push -u origin "x2"
plain git push -u origin 'x2'
plain git push -u origin $BR
plain git push -u origin $(git branch --show-current)
plain git push -u origin "$(git branch --show-current)"
plain git push -u origin $(git rev-parse --abbrev-ref HEAD)
plain git push -u origin x2>/dev/null
x2 git push -u origin x2 2>&1 | tail -3
x2 git push -u origin x2&&echo ok
plain git push -u origin HEAD
plain git push origin HEAD
plain git push -u origin HEAD:refs/heads/x
plain git push origin HEAD:x2
plain git push
plain git push origin
ok git push -u origin solo:x2
x2 git push -u origin x2:solo
ok git push -u origin solo && echo x2
ok git push -u origin solo 2>&1 | tail -5
ok git push -u origin solo && git status
ok git push -u origin solo || echo failed
ok git push -u origin solo&&echo ok
plain git push -u origin solo & echo done
ok git commit -m "fix: git push gate" && git push -u origin solo
ok git push --set-upstream origin solo
ok git push origin solo:solo
ok git push -u origin solo > /dev/null 2>&1
ok git push -u origin solo >/dev/null
ok git push --force-with-lease -u origin solo
ok git push -u origin solo \⏎  2>&1
ok git push --tags
ok git push origin :old
ok git push origin refs/tags/v1
plain git push origin v1
plain git checkout x2 && git push -u origin HEAD
plain git switch x2 && git push
plain git checkout x2⏎git push -u origin HEAD
plain git checkout -b new1 && git commit -am x && git push -u origin new1
plain git checkout -b new1 && git commit -am x && git push -u origin HEAD
plain git checkout -b new1 && git commit -am x && git push
plain git add -A && git commit -m "x" && git push -u origin HEAD
plain git checkout -b feat2 && git add -A && git commit -m x && git push -u origin HEAD
x2 # note \⏎git push -u origin x2
x2 echo a\\⏎git push -u origin x2
x2 FOO="a&&b" git push -u origin x2
x2 git push -u origin x2 \⏎  solo
x2 git push -u origin x2:refs/heads/y
x2 git push -u origin +x2
x2 git push -u origin x2 2> err.log
ok git push -u origin solo 2> x2
x2 git push -u origin solo > log x2
x2 git push -u origin solo >&2 x2
x2 git push -u origin refs/heads/x2
x2 git push -u origin solo -- x2
plain git push -u origin solo\⏎x2
plain git push -u origin solo x2\ Y
plain git push -u origin solo `echo x2`
plain git push -u origin solo {x2,Ymode}
plain git push -u origin solo Y*
plain git push -u origin x2~0:refs/heads/x2
plain git push -u origin 0123abc:refs/heads/x2
ok git push -u origin solo <<<x2
plain git push origin x2:HEAD
twice git push -u origin solo⏎cat <<'EOF'⏎git push origin x2
ok git push -u origin solo⏎cat <<'EOF'⏎git push origin x2⏎EOF
ok git push -u origin solo && x=${y:-"a;gh pr create"}⏎cat <<'EOF'⏎git push origin x2⏎EOF
x2 X="a⏎b" git push -u origin x2
x2 git push --all
CASES
  git -C "$push" branch -q -D x2; git -C "$push" config --unset branch.feat.pushRemote
  git -C "$push" symbolic-ref -d refs/remotes/origin/HEAD; git -C "$push" update-ref -d refs/remotes/up/feat
  # An auditor spawned and running owes nothing; a newer fail on the change refuses.
  row "$later" Agent auditor call toolu_b >> "$calls"; row "$later" Agent auditor ran toolu_b >> "$calls"
  payload 'git push -u origin solo' @push | bash "$1" 2>/dev/null | grep -q '"deny"' && fails=$((fails + 1))
  vrow "$S" fail >> "$calls"
  payload 'git push -u origin solo' @push | bash "$1" 2>/dev/null | grep -q 'BLOCKING' || fails=$((fails + 1))
  # A waiver passes with no audit at all, and is a row.
  : > "$calls"; : > "$log"
  payload 'ORRERY_WAIVE="owner: push it" git push origin solo' @push | bash "$1" 2>/dev/null \
    | grep -q '"deny"' && fails=$((fails + 1))
  grep -q 'git push	owner: push it' "$log" 2>/dev/null || fails=$((fails + 1))
  stop_early
  # Two pushes nothing pinned while a probe that failed for every mutant hid
  # them: a bare push of the checked-out branch, and one from a linked worktree,
  # where the work is not named after the branch. No audit, so both refuse.
  : > "$calls"; git -C "$push" checkout -q solo
  payload 'git push' @push | bash "$1" 2>/dev/null | grep -q '"deny"' || fails=$((fails + 1))
  git -C "$push" checkout -q feat; git -C "$push" worktree add -q "$push.wt" solo
  payload 'git push origin solo' toolu_test "$push.wt" | bash "$1" 2>/dev/null | grep -q '"deny"' || fails=$((fails + 1))
  git -C "$push" worktree remove --force "$push.wt"
  git -C "$push" checkout -q feat; git -C "$push" branch -q -f solo main; rm -rf "$push/.orrery"

  echo "$fails"
}

# Probe 0, which has to pass before any number below it means anything. The
# mutants run from `$mutdir`, and the guard finds `waiver.sh` through
# `dirname "$0"` — so if that directory does not carry one, every mutant fails
# the recording probe for its location rather than for its mutation, and
# `survived=0` is guaranteed no matter what the guard does.
#
# Probe 0 runs beside the rest, on fixtures of its own, the way a mutant does.
# The probes and then the corpus share one set, in that order: the probes
# commit, check out and rewrite settings, and a probe that left one changed
# turns a case after it red here rather than passing unseen. Before a mutation
# pass the corpus also records which lines each case runs (COVER_OUT, in
# `hooks/guard-test-lib.sh`), so that the pass tries those cases first and runs
# the probes first for a line no case reaches.
cp "$guard" "$mutdir/process-guard.sh"
( fixtures "$base.p0" >/dev/null 2>&1; probes "$mutdir/process-guard.sh" ) > "$tmp.n0" &
n="$(probes "$guard")"
cover=""; [ "${1:-}" != --mutate ] || cover="$tmp.cover"
total="$(grep -cE '^(deny|allow)	' "$CASES")"
fails="$(VERBOSE=1 COVER_OUT="$cover" corpus "$guard")"
wait
n0="$(cat "$tmp.n0")"

if [ "$n" -eq 0 ]; then
  ok "passes through what it cannot read, and records before it permits"
else
  bad "passes through what it cannot read, and records before it permits" \
      "$n probes wrong"
fi

if [ "$n0" -eq 0 ]; then
  ok "an unmutated copy in the mutant's own location behaves identically"
else
  bad "an unmutated copy in the mutant's own location behaves identically" \
      "$n0 probes wrong there — every mutation number below is meaningless"
fi

if [ "$fails" -eq 0 ]; then ok "$total corpus cases"; else bad "$total corpus cases" "$fails failing"; fi

# The hook runs by `#!/usr/bin/env bash`, which on stock macOS is 3.2. Where
# this suite runs under another bash and /bin/bash is 3.2, the corpus runs once
# more with /bin first on the path, so the guard runs under 3.2.
if ! bash --version 2>/dev/null | grep -q 'version 3\.' && /bin/bash --version 2>/dev/null | grep -q 'version 3\.'; then
  fails3="$(PATH="/bin:$PATH" VERBOSE=1 corpus "$guard")"
  if [ "$fails3" -eq 0 ]; then ok "$total corpus cases with /bin/bash 3.2 first on the path"
  else bad "$total corpus cases with /bin/bash 3.2 first on the path" "$fails3 failing"; fi
elif ! bash --version 2>/dev/null | grep -q 'version 3\.'; then
  printf '\033[33m–\033[0m the corpus under bash 3.2: not run, /bin/bash is not 3.2 here\n'
fi

# The corpus feeds payloads to the script directly, so it cannot see whether the
# plugin routes a tool to it at all. A matcher reverted to `^Bash$` would leave
# every edit-tool case green and the settings files open to Write again.
for t in Bash Edit Write MultiEdit NotebookEdit; do
  if jq -e --arg t "$t" '[.hooks.PreToolUse[] | select(any(.hooks[]; .command | test("process-guard\\.sh"))) | .matcher as $m | $t | test($m)] | any' "$here/hooks.json" >/dev/null 2>&1; then
    ok "hooks.json routes $t to the guard"
  else bad "hooks.json routes $t to the guard" "no process-guard matcher matches it"; fi
done

# The refusal is read by a session that has to act on it, so it has to name the
# way out. A deny that only says no gets worked around rather than followed.
out="$({ payload 'gh pr create --head main --fill' | bash "$guard"; payload 'git worktree add ../x' | bash "$guard"; } 2>/dev/null)"
for want in 'record.sh write' '--what' 'record.sh close' 'ORRERY_WAIVE=' "the person's to rule on" 'EnterWorktree' 'isolation'; do
  if grep -q -- "$want" <<<"$out"; then ok "the refusal names $want"
  else bad "the refusal names $want" "not in the message"; fi
done

# A pattern that selects no line is a pass that mutated nothing, and it must say
# so and fail rather than print `survived=0`.
out="$(unset MUTATE_LINES; MUTANTS_RE='^no line of the guard reads like this$'; mutation_pass "$guard" "$mutdir/none" 2>&1)"; rc=$?
if [ "$rc" -ne 0 ] && grep -q 'nothing was mutated' <<<"$out"; then ok "a mutation pass that selects no line fails, and says so"
else bad "a mutation pass that selects no line fails, and says so" "exit $rc: $out"; fi

printf '\n%s checks, %s failing\n' "$((pass + fail))" "$fail"

if [ "${1:-}" != "--mutate" ]; then
  [ "$fail" -eq 0 ] || exit 1
  exit 0
fi

[ "$fail" -eq 0 ] || { echo "corpus is red; fix it before mutating" >&2; exit 1; }

# `--changed`, the bash guard's pre-commit mode, and for the same reason: the
# full pass is 67 mutants one at a time, about 27 s each on CI — 21.5 minutes
# that used to run on every commit and every pull request. Only the decision
# lines this change touched, unless the corpus lost a line or the suite or the
# harness changed, when the full pass runs. CI runs the full pass on a pull
# request that touches any of them.
# Not `repo`: in this suite that name is the fixture the probes commit into, and
# the bash guard's spelling of this block, copied here, pointed every probe at
# the repository being tested — it switched the branch, deleted `.gitignore`
# and removed `origin/main` before it was caught.
if [ "${2:-}" = --changed ]; then
  self="$(cd "$here/.." && pwd -P)"
  removed="$(git -C "$self" diff HEAD --numstat -- hooks/process-cases.tsv | awk '{ s += $2 } END { print s + 0 }')"
  if [ "$removed" -gt 0 ] || ! git -C "$self" diff --quiet HEAD -- hooks/process-guard.test.sh hooks/guard-test-lib.sh; then
    echo "the corpus lost a line, or the suite or the harness changed — the full pass runs"
  else
    MUTATE_LINES="$(git -C "$self" diff --no-color HEAD -U0 -- hooks/process-guard.sh | changed_lines | tr '\n' ' ')"
    export MUTATE_LINES
  fi
fi

echo
# The probes write a call log, a gate file and commits into the fixtures, so
# mutants side by side would read each other's state. Each gets its own copy of
# all three instead, made in its own subshell, and the pass runs one per core —
# one at a time it was 67 mutants at about 27 s each on CI. With 100, side by
# side, it was 1977 s on the lab Mac: the 61 the corpus does not kill ran every
# case and then every probe, though the first failing probe came a third of the
# way in. The harness now orders the work, and `stop_early` ends the probes.
mutant_env() { # $1 = the line being mutated
  # `$base`, never `$tmp`: inside the harness's `mutation_pass` that name is its
  # own local, the mutant's path, and the first draft read `$tmp.repo2` from
  # there — a path that did not exist, so every mutant that reached the probes
  # was killed by its surroundings.
  fixtures "$base.j$1" >/dev/null 2>&1
}
case "$repo" in "$tmp".*) ;; *) echo "the probes' repository is not a fixture: $repo" >&2; exit 1 ;; esac
MUTATE_JOBS="${MUTATE_JOBS:-$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 2)}"
# A coverage file that is empty would send every mutant to the probes first:
# slower, never wrong, but said, since it means the trace did not work.
[ -s "$cover" ] || echo "no line coverage was recorded; every mutant runs its probes first" >&2
COVER="$cover" mutation_pass "$guard" "$mutdir/process-guard.sh"
