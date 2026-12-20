#!/usr/bin/env bash
# Checks the library's checkable claims about itself.
#
# `sharpen`'s health pass looks for dangling references, disagreements and
# unreachable material. Three of its six checks are mechanical — a path either
# exists or does not, a count either matches `find` or does not — and doing them
# by hand is how they get skipped. In one audit round this file's checks were
# each run manually, from memory, three times.
#
# What it caught when it was written, all of which had been found by hand first:
# an orphaned root document, a frontmatter field documented in README that no
# rule carries, labels declared in .orrery/config.json that the tracker did not have, and
# four counter sentences that had gone stale in a single week.
#
# It cannot check prose. A skill that contradicts another skill in meaning, or a
# rule whose advice is wrong, is invisible here — that is what the reading half
# of a health pass is for, and this replaces none of it.
set -uo pipefail

cd "$(dirname "$0")/../.." || exit 1
fail=0
note() { printf '  %s\n' "$1"; fail=1; }
ok()   { printf '\033[32m✓\033[0m %s\n' "$1"; }
bad()  { printf '\033[31m✗\033[0m %s\n' "$1"; }

# Shows how two newline-separated lists differ, for a check that has already
# decided they do. Not `diff <(echo "$a") <(echo "$b")`: with the platform
# sandbox on, an external tool cannot open the descriptors process substitution
# hands it, so the explanation of a real failure would itself fail. The verdict
# here never depended on diff — string equality decides it — but a failure
# nobody can read is a failure nobody acts on.
show_difference() { # $1 = expected, $2 = actual
  local a b
  a="$(mktemp "${TMPDIR:-/tmp}/claims.XXXXXX")"
  b="$(mktemp "${TMPDIR:-/tmp}/claims.XXXXXX")"
  printf '%s\n' "$1" > "$a"
  printf '%s\n' "$2" > "$b"
  diff "$a" "$b" | sed 's/^/  /'
  rm -f "$a" "$b"
}

# Everything this repository holds that makes a claim about itself. `.githooks`
# is in the list because the hook names the gates it runs, and a gate whose
# files are not here is red on the first commit rather than on some later one.
SCOPE=(CANON.md README.md .claude/CLAUDE.md CHANGELOG.md .githooks
       skills agents rules hooks install tests)

# The same list without the changelog, for the counting pass below. A release
# note describes a past state by construction: 0.10.0's notes say seventeen
# rules and always will. Counting them as present-tense claims makes every
# future change to any counter unshippable, and the only way past it is
# rewriting the record of a release that already went out. Pass 1 still reads
# CHANGELOG.md, but only the newest release in it: a path named in the note
# being written should resolve, and a later release may remove a file an older
# note named — holding the old notes to resolving would mean rewriting them.
COUNT_SCOPE=() PATH_SCOPE=()
newest="$(mktemp "${TMPDIR:-/tmp}/claims-newest.XXXXXX")"
trap 'rm -f "$newest"' EXIT
[ ! -f CHANGELOG.md ] || awk '/^## / { n++ } n <= 1' CHANGELOG.md > "$newest"
for s in "${SCOPE[@]}"; do
  [ "$s" = CHANGELOG.md ] || COUNT_SCOPE+=("$s")
  if [ "$s" = CHANGELOG.md ]; then PATH_SCOPE+=("$newest"); else PATH_SCOPE+=("$s"); fi
done

# A test file's text is fixtures, not claims. A corpus names paths precisely
# because they must not resolve, and a suite builds a tree under mktemp and then
# asserts on paths and counts inside it. Resolving either against this
# repository fails on a *passing* test, so every suite and every corpus is
# excluded from both checks below.
#
# Do not write an example of a fixture path or a fixture count in this file. The
# exclusion is by filename and this file is not excluded from itself, so the
# example becomes the only place still asserting it.
FIXTURES=(--exclude='*.test.sh' --exclude=cases.tsv --exclude=agent-cases.tsv)

# --- 1. Every path the library names exists ---------------------------------
#
# The pattern is anchored to directory names on purpose. Matching any path with
# an extension was tried and reverted: it reads `$HOME/.claude/settings.json`
# and `${CLAUDE_PLUGIN_ROOT}/skills/doctor/check-install.sh` as repository paths
# and reports both as dangling, which is a checker that has to be argued with
# rather than believed.
missing=""
while read -r p; do
  [ -e "$p" ] || missing="$missing $p"
# Only the lines that can hold one, as the counts below; read as text (-a), since
# a file holding a NUL is "binary" to grep, which then says only that it matched;
# and matched byte by byte (C), or such a line yields half a character that stops
# the sed, and every path after it goes unread — and a line that is not UTF-8 is
# never printed at all. Every pattern here is ASCII, so a byte match is the match.
done < <(LC_ALL=C grep -rahF "${FIXTURES[@]}" -e skills/ -e agents/ -e rules/ -e hooks/ -e install/ -e tests/ \
           "${PATH_SCOPE[@]}" 2>/dev/null |
         LC_ALL=C grep -aoE '(^|[^A-Za-z0-9_.-])(skills|agents|rules|hooks|install|tests)/[A-Za-z0-9_./-]+\.(md|sh|json|tsv)' |
         LC_ALL=C sed -E 's#^[^a-z]##' | sort -u)
if [ -z "$missing" ]; then ok "every named path resolves"
else bad "dangling paths"; for p in $missing; do note "$p"; done; fi

# --- 2. Counters match what is on disk --------------------------------------
n_skills=$(find skills -maxdepth 1 -mindepth 1 -type d | wc -l | tr -d ' ')
n_rules=$(find rules -name '*.md' | wc -l | tr -d ' ')
n_agents=$(find agents -name '*.md' | wc -l | tr -d ' ')
# Distinct commands, not registration entries. Every sentence this is checked
# against counts hook *scripts*, and the two numbers were equal only by
# coincidence until one script was registered on a second event — the call log,
# which now records a call and its outcome. Counting entries then reports one
# more than there are files and blames the prose.
#
# `unique` on the command string, so a script registered twice collapses. Two
# registrations spelling the same path differently would not, and that is a
# limit rather than a bug: the same script under two spellings is worth a look.
n_hooks=$(jq -r '[.hooks[][].hooks[].command] | unique | length' hooks/hooks.json)
n_deny=$(jq '.permissions.deny | length' hooks/permissions.json)

# Written-out numbers are how these sentences read; digits are how they are kept.
word() { case "$1" in
  3) echo three;; 4) echo four;; 5) echo five;; 6) echo six;; 7) echo seven;;
  8) echo eight;; 9) echo nine;;
  10) echo ten;; 11) echo eleven;;
  12) echo twelve;; 13) echo thirteen;; 14) echo fourteen;;
  *) echo "$1";; esac; }

# The host's sharpen log records what each pass changed, and a logged
# before-and-after count is history rather than a claim about now — checking it
# against disk would make every change ever logged a permanent failure. Hosts
# declare that log's location as `sharpenLog` in .orrery/config.json; keep it outside the SCOPE
# directories above, or this sweep will read its history as stale claims.
#
# Do not write an example of such a count in this comment. One was written here,
# and this file was then the only place in the repository still asserting the old
# number: the checker failed on its own explanation of why not to fail on it. The
# same holds for a count spelled out beside its noun anywhere else in this file.
#
# Both greps are case-insensitive, and neither was until a count sentence on this
# repository's own front page turned out to be capitalised at the head of a list
# item — where no case-sensitive match could ever see it. The lower-case
# sentences were kept current, this check printed a tick, and the stale one was
# the first thing a reader saw. The extraction is lowered rather than matched
# twice, because the comparison below is against the lower-case word form.
#
# The scope is read once for all five, and only its lines naming a noun go through
# the patterns: five recursive case-blind greps were a third of this run. No match
# of one pattern overlaps another's — each ends at its own noun — so one grep finds
# what five did, and each count keeps what its own pattern matches whole.
count_re=('(eleven|ten|twelve|thirteen|fourteen|[0-9]+) skills' '[0-9]+ rules' '(three|four|five|[0-9]+) agents'
          '(four|five|six|seven|eight|nine|ten|eleven|[0-9]+) hooks' '[0-9]+ deny rules')
stated_all=$(LC_ALL=C grep -rahiF "${FIXTURES[@]}" -e skills -e rules -e agents -e hooks "${COUNT_SCOPE[@]}" 2>/dev/null |
               LC_ALL=C grep -aoiE "${count_re[@]/#/-e}")   # as text and by byte, as the path check
check_count() { # $1 = what, $2 = expected, $3 = regex capturing the stated number
  local stated
  stated=$(grep -xiE "$3" <<<"$stated_all" \
             | grep -oiE '[0-9]+|three|fourteen|four|five|six|seven|eight|nine|ten|eleven|twelve|thirteen' \
             | tr 'A-Z' 'a-z' | sort -u | tr '\n' ' ')
  if [ -z "$stated" ]; then note "$1: nothing states it ($2 on disk)"; return; fi
  for s in $stated; do
    if [ "$s" != "$2" ] && [ "$s" != "$(word "$2")" ]; then
      bad "$1: text says '$s', disk says $2"; fail=1; return
    fi
  done
  ok "$1: $2, and every sentence agrees"
}
check_count "skills"     "$n_skills" "${count_re[0]}"
check_count "rules"      "$n_rules"  "${count_re[1]}"
check_count "agents"     "$n_agents" "${count_re[2]}"
check_count "hooks"      "$n_hooks"  "${count_re[3]}"
check_count "deny rules" "$n_deny"   "${count_re[4]}"

# --- 3. The manifest ships every skill --------------------------------------
# A skill missing from this list does not ship, and nothing reports it.
declared=$(jq -r '.skills[]' .claude-plugin/plugin.json | sed 's|^\./||' | sort)
ondisk=$(find skills -maxdepth 1 -mindepth 1 -type d | sort)
if [ "$declared" = "$ondisk" ]; then ok "plugin manifest lists every skill"
else bad "manifest and skills/ disagree"; show_difference "$declared" "$ondisk"; fail=1; fi

# --- 4. One version, stated in both places ----------------------------------
# The version lives in the plugin manifest, because that is what Claude Code
# reads to decide an installed plugin has an update. README restates it for a
# human. There is no package.json here: this repository is a plugin, not an npm
# package, and reading one produced a jq error and an empty half of a comparison
# that then reported a split which did not exist.
#
# Every version-shaped string in the README, not the first one. This read only
# the prose form, `Version 0.10.9`, which matched the sentence in the footer and
# stopped — while the shields.io badge at the top, written `version-0.10.7`, sat
# two releases behind and was never looked at. A checker that reads one of the
# two places a fact is written certifies that the other one is wrong.
v_plugin=$(jq -r '.version' .claude-plugin/plugin.json)
stated=$(grep -ohE '(Version |version-)[0-9]+\.[0-9]+\.[0-9]+' README.md \
           | sed -E 's/^(Version |version-)//' | sort -u)
if [ -z "$stated" ]; then
  note "version: README states none ($v_plugin in plugin.json)"
elif [ "$stated" = "$v_plugin" ]; then
  ok "version $v_plugin, and every place the README states it agrees"
else
  bad "version split: plugin.json=$v_plugin, README states: $(tr '\n' ' ' <<<"$stated")"
  fail=1
fi

# --- 5. Every rule carries what the loader reads ----------------------------
# `rules-loader.sh` emits `rule` and `evidence`; a rule missing either reaches a
# working session as a blank line. `cost:` is the loader's fallback for a host's
# own rules under .claude/rules/, which this sweep never sees — a rule shipped
# here carries `evidence:` and the check says so, rather than accepting both and
# letting an unsanitized one through.
#
# One awk says of every rule whether it carries both, and whether it carries the
# provenance the check below refuses, where up to three greps a rule asked. A
# file it cannot open stops it, so then it reads them one at a time and only that
# one goes unnamed. Byte by byte (C), here and at the frontmatter's awk: in a
# UTF-8 locale macOS's awk stops at the first line that is not UTF-8, and what
# that file held after it went unread.
thin="" rule_files=(rules/*/*.md)
rule_awk='FNR == 1 { r = e = 0 } /^rule:/ { r = 1 } /^evidence:/ { e = 1 }
          r && e && !(FILENAME in whole) { whole[FILENAME]; print "whole " FILENAME }
          /^(learned|origin):/ && !(FILENAME in res) { res[FILENAME]; print "residue " FILENAME }'
marks=$(LC_ALL=C awk "$rule_awk" "${rule_files[@]}" 2>/dev/null) ||
  marks=$(for f in "${rule_files[@]}"; do LC_ALL=C awk "$rule_awk" "$f"; done)
for f in "${rule_files[@]}"; do
  case $'\n'"$marks"$'\n' in *$'\n'"whole $f"$'\n'*) ;; *) thin="$thin $f" ;; esac
done
if [ -z "$thin" ]; then ok "every rule has rule/evidence"
else bad "rules missing frontmatter the loader requires"; for f in $thin; do note "$f"; done; fi

# The workshop keeps `learned:` and `origin:` — a date and a narrative naming
# what happened, to whom, in which repository. Sanitization replaces both with a
# single neutral `evidence:` line, and a rule arriving here with either field
# still on it is private residue that a promotion missed. CLAUDE.md states the
# discipline; this is the part of it a command can hold.
residue=""
for f in "${rule_files[@]}"; do
  case $'\n'"$marks"$'\n' in *$'\n'"residue $f"$'\n'*) residue="$residue $f" ;; esac
done
if [ -z "$residue" ]; then ok "no rule carries workshop provenance"
else bad "rules carrying provenance that sanitization should have stripped"; for f in $residue; do note "$f"; done; fi

# --- 6. Declared labels exist in the tracker --------------------------------
# A label nobody created returns an empty list, not an error — and an empty list
# is indistinguishable from a clean backlog. This is the failure
# rules/craft/library-skills-declare-taxonomy-rather-than-hardcode-it.md is about.
#
# The probe is the payload. A guard verb in front of the call that matters can
# fail for reasons the real call would not have, and then the check announces
# the tracker is unreachable when it is not. Nothing is sent to /dev/null
# either: whichever of "no gh", "no token" or "the network is down" happened,
# the line a person reads should carry what gh actually said.
#
# It asks hooks/tracker.sh, whatever the tracker is: the labels needed are the
# method's binding plus the project's areas, so this file no longer reads them
# from config. Exit 3 is an adapter with no labels (`none`); exit 1 with nothing
# on stdout is a tracker that could not answer (no gh, no token, the sandbox),
# and its stderr is printed.
tr_err=$(mktemp "${TMPDIR:-/tmp}/claims-tracker.XXXXXX")
tr_out=$(hooks/tracker.sh labels 2>"$tr_err"); tr_rc=$?
case "$tr_rc:${tr_out:+out}" in
  0:*) ok "declared labels exist in the tracker" ;;
  3:*) printf '\033[33m–\033[0m label check skipped: %s\n' "${tr_out#unsupported: }" ;;
  1:out) bad "labels the tracker needs and does not have"; for l in $tr_out; do note "$l"; done ;;
  1:*) printf '\033[33m–\033[0m label check skipped: the tracker could not answer\n'
       sed 's/^/    /' "$tr_err" ;;
  *) bad "hooks/tracker.sh labels exited $tr_rc"; note "$(cat "$tr_err")" ;;
esac
rm -f "$tr_err"

# --- 7. plugin.json doesn't redeclare an auto-discovered path ---------------
# Claude Code loads hooks/hooks.json by convention. Declaring it again in
# plugin.json's "hooks" key made every install fail with "Duplicate hooks
# file detected" — `claude plugin validate --strict` passed it anyway. Caught
# once by hand; a mechanical check on the exact shape belongs here so it
# cannot ship a second time unnoticed.
#
# `bad` prints and `note` is what moves the counter, so this branch reported the
# defect and exited 0 for as long as it existed — a red line in a run that
# passed. Evidence: a mutation suite over the equivalent check.
if jq -e '.hooks | strings | endswith("hooks.json")' .claude-plugin/plugin.json >/dev/null 2>&1; then
  bad "plugin.json redeclares a hooks path — Claude Code auto-discovers hooks/hooks.json; remove the key"
  fail=1
else
  ok "plugin.json doesn't redeclare the auto-discovered hooks path"
fi

# --- 8. A case that defers to a deny rule names one that exists -------------
# The Bash guard does not refuse the plain destructive git verbs, because the
# deny list carries them — so each of those verbs is refused in exactly one
# place. The corpus records which rule took over, beside the `allow` it
# justifies, as a comment. Drop that rule from `hooks/permissions.json` and the
# verb stops being refused anywhere, with the corpus still green and still
# asserting that letting it through is correct.
#
# This says nothing about whether the rule is right — only that the thing the
# corpus points at is still there. A rule contains spaces, so misses are
# collected one per line and read back with field splitting off.
# One jq names the absent ones, where a jq a rule asked. The file is slurped and
# its last document decides, as the last output decided each jq's status: an empty
# file is then no document, whose deny list holds nothing, so every rule is named
# — read unslurped, jq ran on nothing, printed nothing and exited 0, which read as
# none absent. A file jq cannot read names them all too, as each failing jq did.
# The rules go in as one argument, a line each, which any jq takes.
absent="" deferred=()
while IFS= read -r rule; do
  [ -n "$rule" ] && deferred+=("$rule")
done < <(grep -oE '#[[:space:]]*Bash\([^)]*\)' hooks/cases.tsv | sed 's/^#[[:space:]]*//' | sort -u)
[ "${#deferred[@]}" -eq 0 ] ||
  absent=$(jq -rs --arg rules "$(printf '%s\n' "${deferred[@]}")" '.[-1].permissions.deny as $d
             | $rules | split("\n")[] | select(. != "") | . as $r | select(($d | index($r)) == null)' \
             hooks/permissions.json 2>/dev/null) || absent=$(printf '%s\n' "${deferred[@]}")
if [ -z "$absent" ]; then ok "every deny rule the corpus defers to still exists"
else
  bad "the corpus defers to deny rules that are not in permissions.json"
  while IFS= read -r r; do [ -n "$r" ] && note "$r"; done <<<"$absent"
fi

# --- 9. A hook exists, is registered, and its suite is run ------------------
# A script sitting in `hooks/` that `hooks/hooks.json` never names is a hook
# that was written, tested and shipped without ever firing — indistinguishable
# from one that works. Three arms, because that silence arrives from three
# directions: a script nothing registers, a suite no gate runs, and a
# registration whose path resolves to nothing. The last one is what catches an
# assembly that omitted a file the manifest still points at.
#
# `guard-test-lib.sh` is excluded by name: the guard suites source it and
# Claude Code never runs it, so it is a library that happens to live in `hooks/`.
# `waiver.sh` is excluded for the same reason from the other direction — the
# process guard calls it to record a deliberate skip, and registering it on an
# event would make it fire on every tool call. Both are named individually
# rather than matched by a pattern, so the next unregistered guard is still
# caught. `orrery-config.sh` is the same kind of file: the hooks source it for
# Orrery's paths and settings, and it is never an event's command.
# `tracker.sh` is a library script too: skills call it, no event does.
#
# The first token of a command, not the whole string — a registration may carry
# arguments, and reading one as part of the path invents two defects at once: a
# script nothing registers, and a registration with no script.
#
# Every arm reports through `note`, which is what moves the counter; `bad` only
# prints. Check 7 above is what forgetting that costs.
cmds=$(jq -r '[.hooks[][].hooks[].command] | .[]' hooks/hooks.json | awk '{print $1}' | tr -d '"')
scripts=$(ls hooks/*.sh | sed 's#hooks/##' | grep -v '\.test\.sh$' | grep -v '^guard-test-lib\.sh$' | grep -v '^waiver\.sh$' | grep -v '^orrery-config\.sh$' | grep -v '^tracker\.sh$' | sort)
registered=$(printf '%s\n' "$cmds" | sed 's#.*/hooks/##' | sort -u)
if [ "$scripts" = "$registered" ]; then ok "every hook script is registered in hooks.json"
else bad "hooks/ and hooks.json name different scripts"
     note "on disk:    $(printf '%s' "$scripts" | tr '\n' ' ')"
     note "registered: $(printf '%s' "$registered" | tr '\n' ' ')"; fi

# The hook is read once and each name looked for in it by the shell, where a grep
# a suite did the same; a name holds no newline, so a match within a line is all grep could find.
unrun="" gates_text="$(cat .githooks/pre-commit)"
for f in hooks/*.test.sh; do
  case "$gates_text" in *"$f"*) ;; *) unrun="$unrun $f" ;; esac
done
if [ -z "$unrun" ]; then ok "every hook suite is run by the pre-commit gate"
else bad "hook suites that no gate runs"; for f in $unrun; do note "$f"; done; fi

dangling=""
while IFS= read -r p; do
  [ -f "$p" ] || dangling="$dangling $p"
done < <(printf '%s\n' "$cmds" | sed 's#[$]{CLAUDE_PLUGIN_ROOT}#.#' | sort -u)
if [ -z "$dangling" ]; then ok "every registered hook command resolves to a file"
else bad "hooks.json registers commands with no script behind them"
     for p in $dangling; do note "$p"; done; fi

# --- 9b. No hook entry carries a key that exists to hold prose ----------------
# The CLI validates every hook entry's keys at load and prints `unknown key
# "_comment" … ignored` at the start of each session — attributed to this plugin
# by name, on every host. `claude plugin validate --strict` passes such a tree,
# so this is the gate that sees it. A hook-group entry has exactly two keys in
# the format, `matcher` and `hooks`, so that level is an allowlist; below it the
# hook objects carry keys that change, so only a `_` prefix is refused there.
# The prefix arm reads the whole document. Not covered: a non-`_` stray key
# at the top level or inside a hook object.
stray=$(jq -r '[(.hooks[][] | keys[] | select(. != "matcher" and . != "hooks")), (.. | objects | keys[] | select(startswith("_")))] | unique | .[]' hooks/hooks.json)
if [ -z "$stray" ]; then ok "no hook entry carries a prose key"
else bad "hooks.json carries a prose key the CLI rejects at load — move it to the script header"
     for k in $stray; do note "$k"; done; fi

# --- 10. Every frontmatter block is YAML somebody else can read -------------
# `description` decides whether a skill or an agent fires, and the block it
# sits in is YAML. Claude Code reads that line by splitting on its first colon
# rather than parsing it, so a description a strict parser refuses installs
# and displays perfectly, and breaks only in whatever else reads the tree.
#
# One pattern rather than a parser: a plain scalar may not carry a colon
# followed by a space, and that is the rule a prose description trips over.
#
# One awk reads every file, a line `file:key,key` for each with such a value, where
# an awk and a tr a file did; a file it cannot open stops it, so then one at a time.
unparseable="" fm_files=() fm_all=""
for f in skills/*/SKILL.md agents/*.md rules/*/*.md; do [ -f "$f" ] && fm_files+=("$f"); done
fm_awk='function flush() { if (keys != "") print file ":" keys; keys = "" }
  FNR == 1 { flush(); file = FILENAME; stop = ($0 != "---"); next }
  stop { next }
  $0 == "---" { stop = 1; next }
  match($0, /^[A-Za-z_-]+: /) {
    v = substr($0, RLENGTH + 1)
    if (v !~ /^["'"'"'[{]/ && v ~ /: /) keys = keys (keys == "" ? "" : ",") substr($0, 1, RLENGTH - 2)
  }
  END { flush() }'
[ "${#fm_files[@]}" -eq 0 ] || fm_all=$(LC_ALL=C awk "$fm_awk" "${fm_files[@]}" 2>/dev/null) ||
  fm_all=$(for f in "${fm_files[@]}"; do LC_ALL=C awk "$fm_awk" "$f"; done)
while IFS= read -r l; do [ -n "$l" ] && unparseable="$unparseable $l"; done <<<"$fm_all"
if [ -z "$unparseable" ]; then ok "every skill, agent and rule frontmatter parses as YAML"
else bad "frontmatter carries an unquoted value containing a colon and a space"
     for f in $unparseable; do note "$f"; done; fi

# --- 11. A skill fits what Claude Code keeps of it after compaction ---------
# After compaction Claude Code re-attaches each invoked skill and keeps its first
# 5,000 tokens (code.claude.com/docs/en/skills, "Skill content lifecycle"); the
# rest is gone for the rest of the session. These files run 2.6 to 3.0
# characters to a token, measured from session transcripts, so 12,500 bytes is
# about 4,800 tokens at the worst sample and 4,450 at the mean. Bytes, not
# characters: `wc -m` follows the locale. A skill past it loses its tail;
# reference read only when needed goes in a file beside the skill.
skill_ceiling=12500
long=""
for f in skills/*/SKILL.md; do
  n=$(wc -c < "$f" | tr -d ' ')
  [ "$n" -le "$skill_ceiling" ] || long="$long $f:${n}bytes"
done
if [ -z "$long" ]; then ok "every SKILL.md fits what survives compaction"
else bad "skills longer than what survives compaction (ceiling $skill_ceiling bytes)"
     for f in $long; do note "$f"; done; fi

# --- 12. Nothing outside the adapter calls the tracker -----------------------
# `hooks/tracker.sh` is the one door: `gh issue` and `gh label` live in
# `hooks/tracker/github.sh` alone, and a skill spelling either breaks on every
# other tracker. Red only on the verb as a command's first word — line start, or
# after `$(`, `|`, `&&`, `;` — in a script or a SKILL.md fenced block, because
# the guards match these verbs in their own patterns. Comment lines are skipped
# (`hooks/process-guard.sh` quotes one); so are suites, corpora, and `feedback`,
# which links to the product's own tracker. A scan that fails says so.
if ! bypass=$(awk 'FNR==1 { f=0; skip = FILENAME ~ "^(hooks/tracker|skills/feedback)/" }
  skip { next } /^[[:space:]]*```/ { f=!f; next } /^[[:space:]]*#/ { next }
  (f || FILENAME ~ /[.]sh$/) && /(^|[$][(]|[|]|&&|;)[[:space:]]*gh[[:space:]]+(issue|label)([^[:alnum:]_-]|$)/ { print FILENAME ":" FNR ": " $0 }' \
  $(find skills hooks -name '*.sh' ! -name '*.test.sh' | sort) skills/*/SKILL.md); then
  bad "the tracker-verb scan did not run"; fail=1
elif [ -z "$bypass" ]; then ok "no tracker verb is called outside hooks/tracker/"
else bad "a tracker verb called around hooks/tracker.sh"
     while IFS= read -r l; do note "$l"; done <<<"$bypass"; fi

echo
[ "$fail" -eq 0 ] && echo "claims check: clean" || echo "claims check: $fail area(s) need attention"
exit "$fail"
