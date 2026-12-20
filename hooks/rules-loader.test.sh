#!/usr/bin/env bash
# Tests hooks/rules-loader.sh against its contract.
#
# This hook fires before every tool call and emits nothing on most of them, so
# "emitted nothing" is both its normal state and its total failure. A scope that
# stopped loading would look like a scope with no rules, in a session nobody was
# watching, for as long as it took someone to notice their own conventions
# drifting.
#
# Two of the cases below are about the second layer: the rules a host project
# filed for itself, under `.claude/rules/`. A shipped rule and a local one carry
# the same weight and differ only in where they were earned, so a loader that
# reads one and quietly drops the other is the failure worth pinning.
#
# The crowding warning gets its own boundary cases because it is the only thing
# that triggers a prune pass: if it stops firing, the rule layer grows until it
# is skimmed rather than read, which is the failure it was written to prevent.
#
# State — the once-per-scope-per-session markers — lives in a repository's
# `.orrery/local/sessions/`, and in $TMPDIR outside one. The fixture projects
# below are not repositories and $TMPDIR is pointed here, so every run gets its
# own and the live session's markers are neither read nor written; the last
# case stands in a repository on purpose.
set -uo pipefail

here="$(cd "$(dirname "$0")" && pwd -P)"
hook="$here/rules-loader.sh"

pass=0 fail=0
ok()  { pass=$((pass + 1)); printf '\033[32m✓\033[0m %s\n' "$1"; }
bad() { fail=$((fail + 1)); printf '\033[31m✗\033[0m %s — %s\n' "$1" "$2"; }

tmp="$(mktemp -d "${TMPDIR:-/tmp}/rules-loader-test.XXXXXX")"
state="$tmp/state"; mkdir -p "$state"
project="$tmp/project"; mkdir -p "$project"
fakebin="$tmp/nojq"; mkdir -p "$fakebin"
for c in cat bash dirname mkdir; do ln -s "$(command -v "$c")" "$fakebin/$c"; done
trap 'rm -rf "$tmp"' EXIT

mkrule() { # $1 = scope dir, $2 = file, $3 = rule sentence, $4 = field, $5 = value
  mkdir -p "$1"
  {
    echo '---'
    [ -n "$3" ] && echo "rule: $3"
    [ -n "$5" ] && echo "$4: $5"
    echo '---'
    echo 'The body, which must not be loaded.'
  } > "$1/$2"
}

run() { # $1 = plugin root (empty for unset), $2 = payload JSON
  if [ -n "$1" ]; then
    TMPDIR="$state" CLAUDE_PROJECT_DIR="$project" CLAUDE_PLUGIN_ROOT="$1" \
      bash "$hook" <<<"$2" 2>/dev/null
  else
    TMPDIR="$state" CLAUDE_PROJECT_DIR="$project" env -u CLAUDE_PLUGIN_ROOT \
      bash "$hook" <<<"$2" 2>/dev/null
  fi
}

edit_payload() { jq -n --arg s "$1" '{tool_name:"Edit",session_id:$s}'; }
bash_payload() { jq -n --arg s "$1" --arg c "$2" '{tool_name:"Bash",session_id:$s,tool_input:{command:$c}}'; }
context()      { jq -r '.hookSpecificOutput.additionalContext // empty' 2>/dev/null <<<"$1"; }
# Every path the loader prints has to exist where the session runs: the header's
# directory absolute and on disk, each shipped line's file inside it, and a
# local line's path under the project.
paths_exist() { # $1 = context
  local d n; d="$(sed -n '1s|.*, in \(/.*\)/ unless it gives a path\.$|\1|p' <<<"$1")"
  [ -d "$d" ] || return 1
  while IFS= read -r n; do
    case "$n" in *' (this project)') n="$project/${n% (this project)}" ;; *) n="$d/$n" ;; esac
    [ -f "$n" ] || return 1
  done < <(sed -n 's/^  evidence: .* · //p' <<<"$1")
}

# --- a scope with rules emits them, once each -------------------------------
root="$tmp/root"
mkrule "$root/rules/craft" first.md  'the first rule sentence' evidence 'an afternoon'
mkrule "$root/rules/craft" second.md 'the second rule sentence' evidence 'a lost report'
out="$(run "$root" "$(edit_payload s1)")"
body="$(context "$out")"
n="$(grep -c '^- ' <<<"$body")"
if ! jq -e . >/dev/null 2>&1 <<<"$out"; then
  bad "a scope with rules emits them" "output is not valid JSON: $out"
elif [ "$n" -ne 2 ]; then
  bad "a scope with rules emits them" "expected 2 rule lines, got $n"
elif ! grep -q 'the first rule sentence' <<<"$body" || ! grep -q 'the second rule sentence' <<<"$body"; then
  bad "a scope with rules emits them" "a rule sentence is missing"
elif ! grep -q 'an afternoon' <<<"$body"; then
  bad "a scope with rules emits them" "the evidence is missing, and it is what makes the rule evidence"
elif ! grep -q ' · first.md$' <<<"$body"; then
  bad "a scope with rules emits them" "the file name is missing, so the full text cannot be reached"
else
  ok "a scope with rules emits each one once, with its evidence and file"
fi

# --- every path it prints exists ----------------------------------------------
# The header named `rules/<scope>/<file>`, relative to the plugin: in a project
# that installed the plugin that is a file that is not there.
if paths_exist "$body"; then ok "the header's directory is absolute and holds every file a line names"
else bad "every printed path exists" "$(sed -n 1p <<<"$body")"; fi

# --- the header is one short sentence, and keeps the clause that matters ------
head="$(sed -n 1p <<<"$body")"; real="$(cd "$root" && pwd -P)"
n="$(printf '%s' "${head//"$real"/}" | wc -c)"
if ! grep -q 'a rule you disagree with is a rule whose incident you have not read' <<<"$head"; then
  bad "the header keeps its clause" "$head"
elif [ "$n" -gt 198 ] || [ -n "$(sed -n 2p <<<"$body")" ] || ! sed -n 3p <<<"$body" | grep -q '^- '; then
  bad "the header is one sentence of at most 200 bytes besides the root" "$n bytes: $head"
elif grep -qiwE 'read|open|see' <<<"${head/whose incident you have not read/}"; then
  bad "the header states where the text is and orders no read" "$head"
else
  ok "the header is one sentence, names the scope and keeps 'whose incident you have not read'"
fi

# --- and never the body -----------------------------------------------------
if grep -q 'must not be loaded' <<<"$body"; then
  bad "only the frontmatter is loaded" "the rule body came through too"
else
  ok "only the frontmatter is loaded, never the body"
fi

# --- the host project's own rules load beside the shipped ones --------------
mkrule "$project/.claude/rules/craft" local.md 'a rule this project earned' cost 'a broken deploy'
out="$(context "$(run "$root" "$(edit_payload s2)")")"
if ! grep -q 'a rule this project earned' <<<"$out"; then
  bad "local rules load beside shipped ones" "the project's own rule never arrived"
elif [ "$(grep -c '^- ' <<<"$out")" -ne 3 ]; then
  bad "local rules load beside shipped ones" "expected 3 rule lines, got $(grep -c '^- ' <<<"$out")"
elif ! grep -q ' · \.claude/rules/craft/local\.md (this project)$' <<<"$out"; then
  bad "local rules load beside shipped ones" "nothing says which layer the rule came from, or by what path"
elif ! paths_exist "$out"; then
  bad "local rules load beside shipped ones" "a printed path is not on disk"
else
  ok "a host project's own rules load beside the shipped ones, labelled, by a path that exists"
fi

# --- a local rule keeps carrying cost: ---------------------------------------
# Shipped rules carry `evidence:`; a rule `learn` files locally carries `cost:`.
# Reading only one of the two silently drops half the layer.
if grep -q 'a broken deploy' <<<"$out"; then
  ok "a local rule's cost: is read, not only a shipped rule's evidence:"
else
  bad "a local rule's cost: is read" "the local rule arrived without what it cost"
fi

# --- only local rules: the header names no plugin directory -------------------
only="$tmp/only-local"; mkrule "$only/.claude/rules/craft" mine.md 'a rule with no shipped neighbour' cost 'a day'
out="$(context "$(TMPDIR="$state" CLAUDE_PROJECT_DIR="$only" CLAUDE_PLUGIN_ROOT="$tmp/absent" \
        bash "$hook" <<<"$(edit_payload s-only)" 2>/dev/null)")"
if grep -q ' · \.claude/rules/craft/mine\.md (this project)$' <<<"$out" && ! sed -n 1p <<<"$out" | grep -q '/'; then
  ok "with no shipped rules for the scope, the header names no directory"
else bad "with no shipped rules for the scope, the header names no directory" "$out"; fi

# --- once per scope per session ---------------------------------------------
out="$(run "$root" "$(edit_payload s2)")"
if [ -n "$out" ]; then
  bad "a scope loads once per session" "it emitted a second time"
else
  ok "a second call in the same scope and session emits nothing"
fi

# --- but a new session starts over ------------------------------------------
out="$(run "$root" "$(edit_payload s3)")"
if [ -z "$(context "$out")" ]; then
  bad "a new session loads the scope again" "the second session got nothing"
else
  ok "a new session loads the same scope again"
fi

# --- the tool decides the scope ---------------------------------------------
mkrule "$root/rules/git" g.md 'a rule about git' evidence 'a lost branch'
out="$(context "$(run "$root" "$(bash_payload s4 'git status')")")"
if grep -q 'a rule about git' <<<"$out"; then
  ok "a Bash call running git enters the git scope"
else
  bad "a Bash call running git enters the git scope" "nothing was emitted"
fi

out="$(run "$root" "$(bash_payload s5 'ls -la')")"
if [ -z "$out" ]; then
  ok "a Bash call with no scope costs nothing"
else
  bad "a Bash call with no scope costs nothing" "it emitted: $out"
fi

# --- neither directory present is not an error ------------------------------
bare="$tmp/bare"; mkdir -p "$bare"
empty_project="$tmp/empty-project"; mkdir -p "$empty_project"
out="$(TMPDIR="$state" CLAUDE_PROJECT_DIR="$empty_project" CLAUDE_PLUGIN_ROOT="$bare" \
        bash "$hook" <<<"$(edit_payload s6)" 2>/dev/null)"; rc=$?
if [ -z "$out" ] && [ "$rc" -eq 0 ]; then
  ok "no rules directory at all prints nothing and exits 0"
else
  bad "no rules directory at all prints nothing and exits 0" "exit $rc, output: $out"
fi

# --- a rule without the field the loader reads is skipped, not half-emitted --
partial="$tmp/partial"
mkrule "$partial/rules/craft" good.md 'a complete rule' evidence 'a real cost'
mkrule "$partial/rules/craft" nofield.md '' evidence 'evidence with no rule'
out="$(context "$(TMPDIR="$state" CLAUDE_PROJECT_DIR="$empty_project" CLAUDE_PLUGIN_ROOT="$partial" \
        bash "$hook" <<<"$(edit_payload s7)" 2>/dev/null)")"
n="$(grep -c '^- ' <<<"$out")"
if [ "$n" -eq 1 ] && grep -q 'a complete rule' <<<"$out"; then
  ok "a rule with no rule: line is skipped and its neighbour still loads"
else
  bad "a rule with no rule: line is skipped" "expected 1 rule line, got $n"
fi

# --- a rule with nothing recorded says so rather than emitting a blank ------
nocost="$tmp/nocost"
mkrule "$nocost/rules/craft" c.md 'a rule that cost nothing yet' evidence ''
out="$(context "$(TMPDIR="$state" CLAUDE_PROJECT_DIR="$empty_project" CLAUDE_PLUGIN_ROOT="$nocost" \
        bash "$hook" <<<"$(edit_payload s8)" 2>/dev/null)")"
if grep -q 'not recorded' <<<"$out"; then
  ok "a rule with nothing recorded is emitted as 'not recorded'"
else
  bad "a rule with nothing recorded is emitted as 'not recorded'" "got: $out"
fi

# --- the crowding warning, at both sides of its threshold -------------------
ten="$tmp/ten"
for i in 1 2 3 4 5 6 7 8 9 10; do mkrule "$ten/rules/craft" "r$i.md" "rule number $i" evidence 'a cost'; done
out="$(context "$(TMPDIR="$state" CLAUDE_PROJECT_DIR="$empty_project" CLAUDE_PLUGIN_ROOT="$ten" \
        bash "$hook" <<<"$(edit_payload s9)" 2>/dev/null)")"
if grep -q 'crowded' <<<"$out"; then
  bad "ten rules do not trigger the prune warning" "it warned at ten"
else
  ok "ten rules do not trigger the prune warning"
fi

eleven="$tmp/eleven"
for i in 1 2 3 4 5 6 7 8 9 10 11; do mkrule "$eleven/rules/craft" "r$i.md" "rule number $i" evidence 'a cost'; done
out="$(context "$(TMPDIR="$state" CLAUDE_PROJECT_DIR="$empty_project" CLAUDE_PLUGIN_ROOT="$eleven" \
        bash "$hook" <<<"$(edit_payload s10)" 2>/dev/null)")"
if grep -q 'crowded' <<<"$out" && grep -q '11 rules' <<<"$out"; then
  ok "eleven rules trigger the prune warning, and it names the count"
else
  bad "eleven rules trigger the prune warning" "no warning, or it did not name 11"
fi
d="$(sed -n 's|.*prune pass on `\(/[^`]*\)/`.*|\1|p' <<<"$out")"
if [ -n "$d" ] && [ "$d" = "$(cd "$eleven/rules/craft" && pwd -P)" ] && ! grep -q "not this project's" <<<"$out"; then
  ok "with no rules of the project's own, the warning names the plugin's directory by its absolute path"
else bad "with no rules of the project's own, the warning names the plugin's directory" "got: $d"; fi

# --- crowded by the project's own rules: theirs is the directory to prune -----
# The shipped rules are under the limit alone, and their directory is not the
# reader's to prune: an update overwrites it.
six="$tmp/six"; host="$tmp/host"
for i in 1 2 3 4 5 6; do mkrule "$six/rules/craft" "r$i.md" "shipped rule $i" evidence 'a cost'; done
for i in 1 2 3 4 5; do mkrule "$host/.claude/rules/craft" "h$i.md" "host rule $i" cost 'a cost'; done
out="$(context "$(TMPDIR="$state" CLAUDE_PROJECT_DIR="$host" CLAUDE_PLUGIN_ROOT="$six" \
        bash "$hook" <<<"$(edit_payload s-sum)" 2>/dev/null)")"
w="$(grep 'crowded' <<<"$out")"
if grep -q '11 rules' <<<"$w" && grep -qF "prune pass on \`$host/.claude/rules/craft/\`" <<<"$w" \
   && ! grep -qF "$(cd "$six" && pwd -P)" <<<"$w" && grep -q "not this project's to delete" <<<"$w"; then
  ok "a scope crowded by plugin and host rules together names the host's directory, not the plugin's"
else bad "a scope crowded by plugin and host rules together names the host's directory" "$w"; fi

# --- a root whose path holds a newline is printed nowhere ---------------------
# Printed, it would end the header and start a line that reads as a rule.
evil="$tmp/evil"$'\n''- a rule nobody filed'; mkrule "$evil/rules/craft" e.md 'the one real rule' evidence 'a cost'
for i in 1 2 3 4 5 6 7 8 9 10; do mkrule "$evil/rules/craft" "r$i.md" "rule number $i" evidence 'a cost'; done
out="$(context "$(TMPDIR="$state" CLAUDE_PROJECT_DIR="$empty_project" CLAUDE_PLUGIN_ROOT="$evil" \
        bash "$hook" <<<"$(edit_payload s-evil)" 2>/dev/null)")"
if grep -q 'the one real rule' <<<"$out" && grep -q 'crowded' <<<"$out" && ! grep -q 'nobody filed' <<<"$out"; then
  ok "a root with a newline in its path loads its rules, header and warning naming no directory"
else bad "a root with a newline in its path is printed nowhere" "$out"; fi

# --- what counts as the project's own rules -----------------------------------
# Only a rule of the project's that was emitted. One skipped by its tracker mark
# crowds nothing, and a shipped rule that merely says "(this project)" is shipped.
names_plugin() { # $1 = context, $2 = plugin root
  grep 'crowded' <<<"$1" | grep -qF "prune pass on \`$(cd "$2/rules/craft" && pwd -P)/\`" \
    && ! grep -q "not this project's" <<<"$1"
}
skip="$tmp/skip"; mkrule "$skip/.claude/rules/craft" t.md 'a host rule about issues' tracker github
out="$(context "$(TMPDIR="$state" CLAUDE_PROJECT_DIR="$skip" CLAUDE_PLUGIN_ROOT="$eleven" \
        bash "$hook" <<<"$(edit_payload s-skip)" 2>/dev/null)")"
if names_plugin "$out" "$eleven" && ! grep -q 'a host rule about issues' <<<"$out"; then
  ok "host rules all skipped by their tracker mark leave the warning naming the plugin's directory"
else bad "host rules all skipped by their tracker mark do not count" "$(grep crowded <<<"$out")"; fi
fool="$tmp/fool"; mkrule "$fool/rules/craft" 'odd (this project).md' 'a shipped rule (this project)' evidence 'paid (this project)'
for i in 1 2 3 4 5 6 7 8 9 10; do mkrule "$fool/rules/craft" "r$i.md" "rule number $i" evidence 'a cost'; done
out="$(context "$(TMPDIR="$state" CLAUDE_PROJECT_DIR="$empty_project" CLAUDE_PLUGIN_ROOT="$fool" \
        bash "$hook" <<<"$(edit_payload s-fool)" 2>/dev/null)")"
if names_plugin "$out" "$fool"; then ok "a shipped rule that says '(this project)' is not taken for the project's own"
else bad "a shipped rule that says '(this project)' is not taken for the project's own" "$(grep crowded <<<"$out")"; fi

# --- one rule file with an invalid byte stops nothing -------------------------
# Under a UTF-8 locale it killed awk on the last file: exit 2, which refuses the
# call, and no rules for the session. Read as bytes, a no-break space after the
# key is still stripped. Both are spelled as bytes so this file stays ASCII.
cyr="$(printf '\320\277\321\200\320\260\320\262\320\270\320\273\320\276')"
bytes="$tmp/bytes"; mkrule "$bytes/rules/craft" a.md "$cyr one" evidence 'a day'
mkrule "$bytes/rules/craft" b.md "$(printf '\302\240')led by a no-break space" evidence "$(printf 'bad\377byte')"
mkrule "$bytes/.claude/rules/craft" c.md 'a rule with a bad byte' cost "$(printf 'worse\377byte')"
out="$(LC_ALL=en_US.UTF-8 TMPDIR="$state" CLAUDE_PROJECT_DIR="$bytes" CLAUDE_PLUGIN_ROOT="$bytes" \
        bash "$hook" <<<"$(edit_payload s-bytes)" 2>/dev/null)"; rc=$?
if [ "$rc" -ne 0 ] || ! jq -e . >/dev/null 2>&1 <<<"$out"; then
  bad "a rule file with an invalid byte does not stop the loader" "exit $rc: $out"
elif [ "$(context "$out" | LC_ALL=C grep -c '^- ')" -ne 3 ]; then
  bad "a rule file with an invalid byte loses no neighbour" "$(context "$out")"
elif ! context "$out" | LC_ALL=C grep -q "^- $cyr one\$"; then
  bad "multibyte text in a rule comes out intact" "$(context "$out")"
elif ! context "$out" | LC_ALL=C grep -q '^- led by a no-break space$'; then
  bad "a no-break space after the key is stripped" "$(context "$out")"
else ok "an invalid byte in one rule file stops nothing: exit 0, valid JSON, every rule, Cyrillic intact"; fi

bare() { # $1 = plugin root, $2 = payload: a project with no rules of its own
  TMPDIR="$state" CLAUDE_PROJECT_DIR="$empty_project" CLAUDE_PLUGIN_ROOT="$1" bash "$hook" <<<"$2" 2>/dev/null
}
# --- a file that cannot be read is counted, and its neighbours load -----------
# A link that points nowhere: unreadable for root too, which a mode is not. A
# directory named like a rule is beside them, and passed over, not counted.
gone="$tmp/gone"; mkrule "$gone/rules/craft" a.md 'a rule beside the gap' evidence 'a day'
ln -s "$tmp/nowhere" "$gone/rules/craft/z.md"; mkdir "$gone/rules/craft/y.md"
out="$(bare "$gone" "$(edit_payload s-gone)")"; rc=$?
if [ "$rc" -eq 0 ] && context "$out" | grep -q '^- a rule beside the gap$' \
   && context "$out" | grep -q 'could not be read, and so are not listed: 1\.'; then
  ok "an unreadable rule file is counted in the context, exit 0, its neighbour loaded"
else bad "an unreadable rule file is counted and its neighbour loads" "exit $rc: $(context "$out")"; fi
mkdir -p "$tmp/allgone/rules/craft"; ln -s "$tmp/nowhere" "$tmp/allgone/rules/craft/z.md"
out="$(context "$(bare "$tmp/allgone" "$(edit_payload s-allgone)")")"
if [ "$(wc -l <<<"$out" | tr -d ' ')" -eq 3 ] && [ -z "$(sed -n 2p <<<"$out")" ] \
   && sed -n 3p <<<"$out" | grep -q '^\*\*Rule files of this scope that could not be read, and so are not listed: 1\.\*\*$'; then
  ok "a scope with no readable file is the header, one blank line, the count"
else bad "a scope with no readable file is the header, one blank line, the count" "$out"; fi

# --- each file is read on its own: nothing carries over to the next ----------
# One awk reads each directory, so what a file sets is cleared before the next:
# a skipped rule does not skip its neighbour, evidence is not lent, and a file
# with no rule line does not repeat the one before.
seq3="$tmp/seq3"; mkdir -p "$seq3/rules/craft"
printf -- '---\nrule: a rule for github only\nevidence: its evidence\ntracker: github\n---\n' > "$seq3/rules/craft/a.md"
mkrule "$seq3/rules/craft" b.md 'a rule with no evidence' '' ''
mkrule "$seq3/rules/craft" c.md '' evidence 'evidence with no rule'
out="$(context "$(bare "$seq3" "$(edit_payload s-seq3)")")"
if [ "$(grep -c '^- ' <<<"$out")" -eq 1 ] && grep -q '^- a rule with no evidence$' <<<"$out" \
   && grep -q '^  evidence: not recorded · b\.md$' <<<"$out"; then
  ok "each rule file is read on its own: nothing it sets carries over to the next"
else bad "each rule file is read on its own: nothing it sets carries over to the next" "$out"; fi
# A value the payload ends with a newline is read as `$(…)` read it: without.
out="$(context "$(bare "$seq3" '{"tool_name":"Edit\n","session_id":"s-nl"}')")"
grep -q '^- a rule with no evidence$' <<<"$out" && ok "a tool name ending in a newline is read without it" ||
  bad "a tool name ending in a newline is read without it" "$out"
# A file its mode keeps unread is counted and its neighbour loads, as a link to
# nowhere is; root reads it anyway, so there the case is not run.
if [ "$(id -u)" -ne 0 ]; then
  locked="$tmp/locked"; mkrule "$locked/rules/craft" a.md 'a rule beside a locked one' evidence 'a day'
  mkrule "$locked/rules/craft" b.md 'a locked rule' evidence 'x'; chmod 000 "$locked/rules/craft/b.md"
  out="$(context "$(bare "$locked" "$(edit_payload s-locked)")")"
  if grep -q '^- a rule beside a locked one$' <<<"$out" && ! grep -q 'a locked rule' <<<"$out" \
     && grep -q 'could not be read, and so are not listed: 1\.' <<<"$out"; then
    ok "a rule file its mode keeps unread is counted, and its neighbour loads"
  else bad "a rule file its mode keeps unread is counted, and its neighbour loads" "$out"; fi
fi
# And if awk fails all the same, every file it was given is counted: the scope
# is said to be unread, never silently empty.
badawk="$tmp/badawk"; mkdir -p "$badawk"; printf '#!/bin/sh\nexit 2\n' > "$badawk/awk"; chmod +x "$badawk/awk"
out="$(context "$(PATH="$badawk:$PATH" bare "$seq3" "$(edit_payload s-badawk)")")"
if ! grep -q '^- ' <<<"$out" && grep -q 'could not be read, and so are not listed: 3\.' <<<"$out"; then
  ok "an awk that fails counts every file it was given"
else bad "an awk that fails counts every file it was given" "$out"; fi

# --- input that is not JSON ends quietly, never with a blocking status --------
out="$(bare "$root" 'not json')"; rc=$?
if [ "$rc" -eq 0 ] && [ -z "$out" ]; then ok "input that is not JSON prints nothing and exits 0"
else bad "input that is not JSON prints nothing and exits 0" "exit $rc: $out"; fi

# --- the marker: who takes it, who gives it back, and how often ---------------
# A jq that fails on the emit only stands in for any emit that does not arrive.
mark() { printf '%s' "$state/orrery-rules-$1-craft"; }
badjq="$tmp/badjq"; mkdir -p "$badjq"
printf '#!/bin/sh\ncase " $* " in *" -Rs "*) exit 5 ;; esac\nexec "%s" "$@"\n' "$(command -v jq)" > "$badjq/jq"
chmod +x "$badjq/jq"
out="$(PATH="$badjq:$PATH" bare "$root" "$(edit_payload s-fail)")"; rc=$?
if [ "$rc" -eq 0 ] && [ -z "$out" ] && [ ! -e "$(mark s-fail)" ] && [ -e "$(mark s-fail).failed" ]; then
  ok "an emit that fails exits 0 and gives the marker back"
else bad "an emit that fails exits 0 and gives the marker back" "exit $rc, marker: $(ls "$(mark s-fail)"* 2>&1)"; fi
if [ -n "$(context "$(bare "$root" "$(edit_payload s-fail)")")" ]; then ok "so the next call loads the scope"
else bad "after a failed emit the next call loads the scope" "it stayed quiet"; fi
PATH="$badjq:$PATH" bare "$root" "$(edit_payload s-fail2)" >/dev/null
out="$(PATH="$badjq:$PATH" bare "$root" "$(edit_payload s-fail2)")"
if [ -e "$(mark s-fail2)" ] && [ -z "$(bare "$root" "$(edit_payload s-fail2)")" ]; then
  ok "a second failed emit keeps the marker, and the session is not retried again"
else bad "a second failed emit keeps the marker" "$(ls "$(mark s-fail2)"* 2>&1)"; fi
if context "$out" | grep -q '^WARNING: .* failed to load twice and will not be tried again' && ! context "$out" | grep -q '/'; then
  ok "and that second failure is said, once, as a warning that names no path"
else bad "a second failed emit is said as a warning" "$out"; fi
mkrule "$tmp/none/rules/craft" nofield.md '' evidence 'evidence with no rule'
out="$(bare "$tmp/none" "$(edit_payload s-none)")"
if [ -z "$out" ] && [ -e "$(mark s-none)" ] && [ ! -e "$(mark s-none).failed" ]; then
  ok "a scope with nothing to load keeps its marker"
else bad "a scope with nothing to load keeps its marker" "$(ls "$(mark s-none)"* 2>&1), output: $out"; fi
# Atomic, without a race to win: a marker tested and then written sees no file
# at a link that points nowhere, writes through it and emits. One created
# exclusively is refused by the link itself.
ln -s "$tmp/void" "$(mark s-link)"
out="$(bare "$root" "$(edit_payload s-link)")"
if [ -z "$out" ] && [ ! -e "$tmp/void" ]; then ok "a marker path held by a link to nowhere is not taken, and nothing is emitted"
else bad "a marker path held by a link to nowhere is not taken" "$(printf '%s' "$out" | wc -c) bytes out"; fi

# --- calls made side by side: exactly one of them emits -----------------------
# Each waits at a gate so they start together; started one after another they
# are apart by more than the window a marker tested and then written leaves.
par="$tmp/par"; mkdir -p "$par"; payload="$(edit_payload s-par)"
for i in 1 2 3 4 5 6 7 8; do
  ( until [ -e "$tmp/go" ]; do :; done; bare "$root" "$payload" > "$par/$i" ) &
done
: > "$tmp/go"; wait
n="$(find "$par" -type f -size +0 | wc -l | tr -d ' ')"
if [ "$n" -eq 1 ]; then ok "of eight calls made at once, exactly one emits the scope"
else bad "of eight calls made at once, exactly one emits the scope" "$n emitted"; fi

# --- a scope larger than an argument may be still loads -----------------------
big="$tmp/big"; pad="$(head -c 320000 /dev/zero | tr '\0' x)"
for i in 1 2 3 4 5; do mkrule "$big/rules/craft" "r$i.md" "rule number $i" evidence "$pad"; done
out="$(bare "$big" "$(edit_payload s-big)")"
if [ "$(context "$out" | grep -c '^- ')" -eq 5 ]; then ok "a scope of a megabyte and a half loads whole"
else bad "a scope of a megabyte and a half loads whole" "$(printf '%s' "$out" | wc -c) bytes out"; fi

# --- an unset plugin root falls back to the hook's own directory ------------
out="$(context "$(run "" "$(edit_payload s11)")")"
if grep -q '^- ' <<<"$out" && paths_exist "$out"; then
  ok "an unset CLAUDE_PLUGIN_ROOT falls back to the plugin's own rules, by an absolute path"
else
  bad "an unset CLAUDE_PLUGIN_ROOT falls back to the plugin's own rules" "$(sed -n 1p <<<"$out")"
fi

# --- a rule about issues loads only where there is a tracker ------------------
mkrule "$root/rules/git" plain.md  'a rule for every project' evidence x
mkrule "$root/rules/git" issues.md 'a rule about issues' tracker github
saved="$project"; project="$tmp/tracker-repo"; git init -q -b main "$project"
body="$(context "$(run "$root" "$(bash_payload s-notracker 'git status')")")"
if grep -q 'a rule for every project' <<<"$body" && ! grep -q 'a rule about issues' <<<"$body"; then
  ok "with no tracker, a rule marked tracker: github stays out"
else
  bad "with no tracker, a rule marked tracker: github stays out" "$body"
fi
mkdir -p "$project/.orrery"; printf '{"tracker":"github"}' > "$project/.orrery/config.json"
body="$(context "$(run "$root" "$(bash_payload s-github 'git status')")")"
project="$saved"
if grep -q 'a rule about issues' <<<"$body" && grep -q 'a rule for every project' <<<"$body"; then
  ok "with a GitHub tracker it loads"
else
  bad "with a GitHub tracker it loads" "$body"
fi

# --- a push loads the process rules once, then is a git command -------------
mkrule "$root/rules/process" consent.md 'a process rule' evidence z
body="$(context "$(run "$root" "$(bash_payload s-push 'git push origin feat')")")"
if grep -q 'a process rule' <<<"$body"; then ok "a session's first push loads the process rules"
else bad "a session's first push loads the process rules" "$body"; fi
body="$(context "$(run "$root" "$(bash_payload s-push 'git push origin feat')")")"
if grep -q 'a rule for every project' <<<"$body" && ! grep -q 'a process rule' <<<"$body"; then
  ok "and the next push enters the git rules instead"
else bad "and the next push enters the git rules instead" "$body"; fi

# --- filing or noting through the tracker seam enters process, in every form --
i=0
for c in 'hooks/tracker.sh file --type bug --title t --body-file b' './hooks/tracker.sh note 12 --body-file b' \
         '"${CLAUDE_PLUGIN_ROOT:-.}/hooks/tracker.sh" file --title t --body-file b' \
         '/p/skills/build/../../hooks/tracker.sh -C /some/dir note 12 --body-file b' \
         "'/a b/hooks/tracker.sh' -C '/a dir' file --title t --body-file b"; do
  i=$((i + 1)); body="$(context "$(run "$root" "$(bash_payload "s-trk$i" "$c")")")"
  if grep -q 'a process rule' <<<"$body"; then ok "it enters process: $c"
  else bad "it enters process: $c" "$body"; fi
done
for c in 'hooks/tracker.sh list --search file' 'hooks/tracker.sh -C /d labels'; do
  if [ -z "$(run "$root" "$(bash_payload s-trk-read "$c")")" ]; then ok "a read enters nothing: $c"
  else bad "a read enters nothing: $c" "it loaded a scope"; fi
done

# --- without jq it says so once, then stops repeating itself ----------------
# The payload is built before PATH is narrowed: a here-string is expanded with
# the command's environment already in place, so building it inline would run jq
# with jq removed and feed the hook an empty document.
nojq_payload="$(edit_payload s12)"
nojq() { TMPDIR="$state/nojq" PATH="$fakebin" CLAUDE_PLUGIN_ROOT="$root" \
           "$fakebin/bash" "$hook" <<<"$nojq_payload" 2>/dev/null; }
out="$(nojq)"
if ! grep -q 'WARNING' <<<"$out"; then
  bad "no jq is announced" "expected a WARNING payload, got: $out"
elif [ -n "$(nojq)" ]; then
  bad "no jq is announced once" "it warned again on the next tool call"
elif context "$out" | grep -q '/'; then
  bad "the no-jq warning names no path" "$(context "$out")"
else
  ok "no jq is announced once, then the loader stays quiet"
fi
# The no-jq marker is taken the same way: a link to nowhere already holds it.
name="$(ls "$state/nojq" 2>/dev/null | head -1)"; mkdir -p "$state/nojq2"; ln -s "$tmp/void2" "$state/nojq2/$name"
out="$(TMPDIR="$state/nojq2" PATH="$fakebin" CLAUDE_PLUGIN_ROOT="$root" "$fakebin/bash" "$hook" <<<"$nojq_payload" 2>/dev/null)"
if [ -n "$name" ] && [ -z "$out" ] && [ ! -e "$tmp/void2" ]; then ok "the no-jq marker is not taken through a link to nowhere"
else bad "the no-jq marker is not taken through a link to nowhere" "marker '$name', output: $out"; fi

# --- in a repository the markers are Orrery's own ----------------------------
while IFS='=' read -r _var _; do unset "$_var"; done < <(env | grep '^GIT_')
repo="$tmp/repo"; mkdir -p "$repo"; git -C "$repo" init -q -b main
git -C "$repo" config user.email t@example.invalid; git -C "$repo" config user.name t
( cd "$repo" && TMPDIR="$state" CLAUDE_PROJECT_DIR="$repo" CLAUDE_PLUGIN_ROOT="$root" \
    bash "$hook" <<<"$(edit_payload s-repo)" >/dev/null 2>&1 )
if [ -n "$(find "$repo/.orrery/local/sessions" -name 'rules-s-repo-*' 2>/dev/null)" ] \
   && [ -z "$(git -C "$repo" status --porcelain)" ]; then
  ok "in a repository the marker lands in .orrery/local/sessions/, where git does not see it"
else
  bad "in a repository the marker lands in .orrery/local/sessions/" "$(ls -R "$repo/.orrery" 2>&1)"
fi

printf '\n%s cases, %s passing, %s failing\n' "$((pass + fail))" "$pass" "$fail"
[ "$fail" -eq 0 ]
