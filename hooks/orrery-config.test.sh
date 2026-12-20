#!/usr/bin/env bash
# Tests hooks/orrery-config.sh — where Orrery's state lives and what the project
# declared. Every hook that moves its files into `.orrery/` asks these functions,
# so a wrong answer here is the same wrong path in every one of them, silently.
set -uo pipefail

here="$(cd "$(dirname "$0")" && pwd -P)"
# shellcheck source=hooks/orrery-config.sh
. "$here/orrery-config.sh"

# The kit: assertions, a temp root, and git fixtures that inherit nothing.
. "$here/../tests/lib/kit.sh"
eq()  { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1" "expected [$2], got [$3]"; fi; }
tmp="$KIT_TMP"

main="$tmp/main"; kit_repo "$main"
git -C "$main" commit -q --allow-empty -m init
git -C "$main" worktree add -q -b feat/x "$main/.claude/worktrees/feat-x" 2>/dev/null
wt="$main/.claude/worktrees/feat-x"

# --- roots ---------------------------------------------------------------------
eq "1 the main checkout, from the main checkout" "$main" "$(orrery_main "$main")"
eq "2 the main checkout, from inside a worktree" "$main" "$(orrery_main "$wt")"
eq "3 the toplevel of a worktree is the worktree" "$wt" "$(orrery_toplevel "$wt")"
eq "4 outside a repository there is no main checkout" "" "$(orrery_main "$tmp")"
eq "4b from inside .git, which has no toplevel, the main checkout" "$main" "$(orrery_main "$main/.git")"
# Twelve callers run under `set -e`; a failed git inside the function must not
# end them, outside a repository or inside `.git`.
eq "4c a set -e caller survives a direct call where git fails" "survived survived" \
  "$(bash -c 'set -e; . "$1"; orrery_main "$2"; orrery_main "$3/.git" >/dev/null; printf "survived survived"' _ "$here/orrery-config.sh" "$tmp" "$main")"

# --- defaults, values, and a file that cannot be read --------------------------
eq "5 no config: the default" "none" "$(orrery_tracker "$main")"
eq "6 no config: an absent key's default" "true" "$(orrery_config callLog true "$main")"
mkdir -p "$main/.orrery"
printf '{"tracker":"github","callLog":false,"debtLabels":{"type":"t"}}' > "$main/.orrery/config.json"
eq "7 a declared tracker" "github" "$(orrery_tracker "$main")"
eq "8 a boolean prints as JSON, not as its default" "false" "$(orrery_config callLog true "$main")"
eq "9 an object prints as compact JSON" '{"type":"t"}' "$(orrery_config debtLabels "" "$main")"
eq "7a a GitHub tracker with no origin is reported" "tracker-without-host" "$(orrery_config_problem "$main")"
printf '{"tracker":"gitlab"}' > "$main/.orrery/config.json"
eq "10 an unknown tracker is none, not passed through" "none" "$(orrery_tracker "$main")"
eq "10a and is reported, not taken silently" "unknown-tracker" "$(orrery_config_problem "$main")"
printf '{"tracker":""}' > "$main/.orrery/config.json"
eq "10b an empty tracker is none, and reported as unknown" "none/unknown-tracker" \
  "$(orrery_tracker "$main")/$(orrery_config_problem "$main")"
printf 'not json' > "$main/.orrery/config.json"
eq "11 a malformed file is the defaults" "none" "$(orrery_tracker "$main")"
eq "12 and is reported as malformed" "malformed" "$(orrery_config_problem "$main")"
eq "13 the worktree reads its own tree's config, not the main checkout's" "none" "$(orrery_tracker "$wt")"

# --- a missing config is a problem only on GitHub ------------------------------
rm -f "$main/.orrery/config.json"
eq "14 no config and no GitHub remote is not a problem" "" "$(orrery_config_problem "$main")"
git -C "$main" remote add origin https://github.com/example/example.git
eq "15 no config beside a GitHub remote is reported" "missing" "$(orrery_config_problem "$main")"
printf '{"tracker":"github"}' > "$main/.orrery/config.json"
eq "15o a GitHub tracker beside a GitHub origin is clean" "" "$(orrery_config_problem "$main")"
mkdir -p "$main/.orrery/local"; printf '{"tracker":"gitlab"}' > "$main/.orrery/local/config.json"
printf 'nope' > "$main/.orrery/config.json"
eq "15p malformed is said before an unknown tracker" "malformed" "$(orrery_config_problem "$main")"
rm -rf "$main/.orrery/config.json" "$main/.orrery/local"

# --- the code host is the origin's host, never a word elsewhere in its URL -----
for u in https://github.com/a/b git@github.com:a/b ssh://git@github.com/a/b https://github.example.com/a/b \
         git@gitlab.com:x/github-tools.git https://gitlab.com/github/b; do
  git -C "$main" remote set-url origin "$u"
  case "$u" in *gitlab*) want=none ;; *) want=github ;; esac
  eq "15q $u is $want" "$want" "$(orrery_code_host "$main")"
done
git -C "$main" remote set-url origin https://github.example.com/a/b
eq "15t no config beside a GitHub Enterprise origin is reported too" "missing" "$(orrery_config_problem "$main")"
git -C "$main" remote remove origin
eq "15r no origin is none" "none" "$(orrery_code_host "$main")"
eq "15s outside a repository is none" "none" "$(orrery_code_host "$tmp")"
git -C "$main" remote add origin https://github.com/example/example.git

# --- a machine-local config: the main checkout's, read from every worktree ----
loc="$main/.orrery/local/config.json"; mkdir -p "$main/.orrery/local"
printf '{"outputLanguage":"Russian"}' > "$loc"
eq "15a a local file with no tracker does not hide that it is missing" "missing" "$(orrery_config_problem "$wt")"
printf '{"tracker":"github","callLog":false}' > "$loc"
eq "15b a worktree reads the main checkout's local file" "github" "$(orrery_tracker "$wt")"
eq "15c and the tracker is no longer missing" "" "$(orrery_config_problem "$wt")"
eq "15d its source is named as local" "local" "$(orrery_config_source tracker "$wt")"
mkdir -p "$wt/.orrery"; printf '{"callLog":true}' > "$wt/.orrery/config.json"
eq "15e a key both declare: the committed file wins" "true" "$(orrery_config callLog x "$wt")"
eq "15f a key only the local file declares still fills in" "github" "$(orrery_tracker "$wt")"
eq "15g and the winning key's source is the committed file" "committed" "$(orrery_config_source callLog "$wt")"
printf '{}' > "$loc"
eq "15h a committed file that leaves the tracker out has decided" "" "$(orrery_config_problem "$wt")"
printf 'nope' > "$loc"
eq "15i a malformed local file is reported as such" "malformed-local" "$(orrery_config_problem "$wt")"
eq "15j and the committed file is still read" "true" "$(orrery_config callLog x "$wt")"
printf 'nope' > "$wt/.orrery/config.json"
eq "15k both malformed is said of both" "malformed-both" "$(orrery_config_problem "$wt")"
printf '[1]' > "$loc"; printf '{"tracker":"github"}' > "$wt/.orrery/config.json"
eq "15l a local file that is not an object is reported, and ignored" "malformed-local/github" \
  "$(orrery_config_problem "$wt")/$(orrery_tracker "$wt")"
printf '{"tracker":"github"} {}' > "$wt/.orrery/config.json"; rm -f "$loc"
eq "15n two documents in one file are malformed, not one setting each" "malformed/none" \
  "$(orrery_config_problem "$wt")/$(orrery_tracker "$wt")"
rm -rf "$wt/.orrery" "$loc"
eq "15m with neither file a key's source is the default" "default" "$(orrery_config_source tracker "$wt")"

# --- the work's name -----------------------------------------------------------
eq "16 a worktree's work is its directory name" "feat-x" "$(orrery_work "$wt")"
git -C "$main" checkout -q -b team/fix 2>/dev/null
eq "17 on the main checkout: the branch, slashes replaced, no date" \
  "team-fix" "$(orrery_work "$main")"
born="$(orrery_born team/fix "$main")"
eq "17a a branch began at its first reflog entry, in the call log's spelling" ok \
  "$([[ $born =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$ ]] && [[ ! $born > $(date -u +%Y-%m-%dT%H:%M:%SZ) ]] && echo ok)"
eq "17b a branch with no reflog began at no known time" "" "$(orrery_born no-such-branch "$main")"

# An isolated agent's tree takes the task branch it creates as its work, and no
# other tree moves: an owner's worktree, an agent still on its harness branch,
# a detached one, and a tree on any other branch keep their directory name.
git -C "$main" worktree add -q -b worktree-owner-wt "$main/.claude/worktrees/owner-wt" 2>/dev/null
eq "17c an owner's worktree on worktree-<name> is still <name>" "owner-wt" \
  "$(orrery_work "$main/.claude/worktrees/owner-wt")"
ag="$main/.claude/worktrees/agent-x"
git -C "$main" worktree add -q -b worktree-agent-x "$ag" 2>/dev/null
eq "17d an agent's tree on its harness branch is agent-<id>" "agent-x" "$(orrery_work "$ag")"
git -C "$ag" switch -q -c t/one 2>/dev/null
eq "17e after the agent creates its task branch, the work is that branch, slashes replaced" "t-one" \
  "$(orrery_work "$ag")"
mkdir -p "$ag/sub"
eq "17f asked from a folder inside the tree, the same" "t-one" "$(orrery_work "$ag/sub")"
git -C "$ag" switch -q --detach 2>/dev/null
eq "17g an agent's tree with a detached HEAD is agent-<id>" "agent-x" "$(orrery_work "$ag")"
git -C "$main" worktree add -q -b b1 "$main/.claude/worktrees/task-one" 2>/dev/null
eq "17h a tree not named agent-* keeps its name whatever its branch" "task-one" \
  "$(orrery_work "$main/.claude/worktrees/task-one")"
git -C "$main" worktree add -q -b worktree-other "$main/.claude/worktrees/agent-y" 2>/dev/null
eq "17i only worktree-<this tree's name> is the harness's: agent-y on worktree-other is that branch" \
  "worktree-other" "$(orrery_work "$main/.claude/worktrees/agent-y")"
git -C "$main" worktree add -q -b b2 "$main/.claude/worktrees/my-agent-1" 2>/dev/null
eq "17j the name must start agent-: my-agent-1 on a branch keeps its name" "my-agent-1" \
  "$(orrery_work "$main/.claude/worktrees/my-agent-1")"

# --- the per-machine directory -------------------------------------------------
d="$(orrery_local_ensure "$wt")"
eq "18 local/ belongs to the main checkout, even from a worktree" "$main/.orrery/local" "$d"
eq "19 it ignores itself, so nothing in it can be committed" '*' "$(cat "$d/.gitignore" 2>/dev/null)"
touch "$d/calls.tsv"
eq "20 git add -A stages nothing under it" "" "$(git -C "$main" add -A --dry-run -- .orrery/local 2>/dev/null)"

# --- a file that moved: copied once, the old one kept --------------------------
mkdir -p "$main/.claude"; printf 'old row\n' > "$main/.claude/orrery-waivers.tsv"
eq "21 before the move a reader finds the old file" "$main/.claude/orrery-waivers.tsv" \
  "$(orrery_local_read waivers.tsv .claude/orrery-waivers.tsv "$wt")"
f="$(orrery_local_file waivers.tsv .claude/orrery-waivers.tsv "$wt")"
eq "22 the new path is under local/" "$main/.orrery/local/waivers.tsv" "$f"
eq "23 the old rows came with it" "old row" "$(cat "$f" 2>/dev/null)"
eq "24 the old file is left for a rollback" "old row" "$(cat "$main/.claude/orrery-waivers.tsv")"
printf 'new row\n' >> "$f"; printf 'later old row\n' >> "$main/.claude/orrery-waivers.tsv"
orrery_local_file waivers.tsv .claude/orrery-waivers.tsv "$wt" >/dev/null
eq "25 the copy happens once, never over newer rows" "old row
new row" "$(cat "$f")"
eq "26 after the move a reader finds the new file" "$f" \
  "$(orrery_local_read waivers.tsv .claude/orrery-waivers.tsv "$wt")"
mkdir -p "$tmp/olddir"; printf 'x\n' > "$tmp/olddir/a.md"
eq "27 an absolute old directory is copied whole" "x" \
  "$(cat "$(orrery_local_file doctor "$tmp/olddir" "$main")/a.md" 2>/dev/null)"
if orrery_local_file x "" "$tmp" >/dev/null; then bad "28 outside a repository there is no file" "returned 0"
else ok "28 outside a repository there is no file"; fi

# --- records: local unless the project commits them ----------------------------
yn() { if "$@"; then printf yes; else printf no; fi; }
ex="$main/.git/info/exclude"; excluded() { grep -c '^/\.orrery/work/$' "$ex" 2>/dev/null || true; }
eq "29 nothing declared, nothing tracked: records are not committed" "no" "$(yn orrery_records_committed "$wt")"
mkdir -p "$wt/.orrery"; printf '{"records":"committed"}' > "$wt/.orrery/config.json"
eq "30 declared committed" "yes" "$(yn orrery_records_committed "$wt")"
orrery_records_ignore "$wt"
eq "30a and then nothing is ignored" "0" "$(excluded)"
mkdir -p "$wt/.orrery/work/w"; printf 'r\n' > "$wt/.orrery/work/w/item.md"
git -C "$wt" add -f .orrery/work/w/item.md
printf '{"records":"elsewhere"}' > "$wt/.orrery/config.json"
eq "31 an unknown value is read as undeclared: tracked records stay committed" "yes" "$(yn orrery_records_committed "$wt")"
printf '{"records":"local"}' > "$wt/.orrery/config.json"
eq "32 declared local wins over what is tracked" "no" "$(yn orrery_records_committed "$wt")"
rm -f "$wt/.orrery/config.json"
eq "33 undeclared, with a record tracked in this tree: committed" "yes" "$(yn orrery_records_committed "$wt")"
git -C "$wt" rm -q --cached .orrery/work/w/item.md
mkdir -p "$main/.orrery/work/m"; printf 'r\n' > "$main/.orrery/work/m/item.md"; git -C "$main" add -f .orrery/work/m/item.md
eq "34 undeclared, tracked only in the main checkout: the clone's answer, committed" "yes" "$(yn orrery_records_committed "$wt")"
git -C "$main" rm -q --cached .orrery/work/m/item.md
eq "35 outside a repository: not committed, and ignoring does nothing" "no/0" \
  "$(yn orrery_records_committed "$tmp")/$(orrery_records_ignore "$tmp"; echo $?)"
printf '# kept' > "$ex"
orrery_records_ignore "$wt"; orrery_records_ignore "$wt"
eq "36 not committed: ignored through info/exclude, once, on a line of its own" "# kept|/.orrery/work/|1" \
  "$(sed -n 1p "$ex")|$(sed -n 2p "$ex")|$(excluded)"
eq "37 and git no longer sees the records, with no .gitignore written" "|no" \
  "$(git -C "$wt" status --porcelain -- .orrery/work)|$([ -e "$wt/.gitignore" ] && echo yes || echo no)"
: > "$ex"; printf '.orrery/work/\n' > "$wt/.gitignore"
orrery_records_ignore "$wt"
eq "38 where the project's own .gitignore ignores them, nothing is added" "0" "$(excluded)"
rm -f "$wt/.gitignore"
chmod a-w "$main/.git/info"; : > "$ex" 2>/dev/null; chmod a-w "$ex"
eq "39 an exclude file that cannot be written is not an error" "0" "$(orrery_records_ignore "$wt" 2>&1; echo $?)"
chmod u+w "$main/.git/info" "$ex"

# --- local first, committed afterwards: the line Orrery wrote is taken out -----
printf '# /.orrery/work/\n/.orrery/work/private/\n' > "$ex"
orrery_records_ignore "$wt"
eq "40 local: the line is written beside the project's own" "1|yes" "$(excluded)|$(yn orrery_records_ignored "$wt")"
printf '{"records":"committed"}' > "$wt/.orrery/config.json"
orrery_records_ignore "$wt"
eq "41 then declared committed: exactly that line is gone, and the rest of the file is as it was" \
  "# /.orrery/work/|/.orrery/work/private/|2|no" \
  "$(sed -n 1p "$ex")|$(sed -n 2p "$ex")|$(wc -l < "$ex" | tr -d ' ')|$(yn orrery_records_ignored "$wt")"
eq "42 and git add takes a record with no -f" "0" "$(git -C "$wt" add .orrery/work/w/item.md 2>&1; echo $?)"
git -C "$wt" rm -q --cached .orrery/work/w/item.md
printf '/.orrery/work/\n' > "$ex"; orrery_records_ignore "$wt"
eq "43 when it was the only line, the file is left empty" "0" "$(wc -c < "$ex" | tr -d ' ')"
printf '.orrery/work/\n' > "$ex"; orrery_records_ignore "$wt"
eq "44 a rule the project spelled its own way survives, and is reported as ignoring" ".orrery/work/|yes" \
  "$(cat "$ex")|$(yn orrery_records_ignored "$wt")"
printf '/.orrery/work/\n' > "$ex"; chmod a-w "$ex"
eq "45 a line that cannot be removed is not an error, and is not reported as gone" "0|yes" \
  "$(orrery_records_ignore "$wt" 2>&1; echo $?)|$(yn orrery_records_ignored "$wt")"
chmod u+w "$ex"
# Byte for byte: what is left is the original less the one line, whatever else it held.
left() { printf "$1" > "$ex"; orrery_records_ignore "$wt"; printf "$2" > "$tmp/want"
  if cmp -s "$ex" "$tmp/want"; then printf same; else od -c "$ex" | head -4; fi; }
eq "45a a NUL byte elsewhere in the file costs none of its other lines" "same" \
  "$(left '# keep\n/.orrery/work/\nbin\0ary\n/scratch/\n' '# keep\nbin\0ary\n/scratch/\n')"
eq "45b a line spelled with a carriage return stays, and so do trailing blank lines" "same" \
  "$(left '/.orrery/work/\r\n/.orrery/work/\n/x/\n\n\n' '/.orrery/work/\r\n/x/\n\n\n')"
eq "45c a last line with no newline is kept, and gains one" "same" "$(left '/.orrery/work/\n# last' '# last\n')"
eq "45d and no temporary file is left beside it" "" "$(ls "$main/.git/info" | grep -v '^exclude$')"
: > "$ex"
# One tree commits its records on a branch the others have not merged: the file
# is the clone's, so the line follows whichever tree touched its records last.
orrery_records_ignore "$main"
eq "46 trees that disagree: a local tree writes the line, and the committing one sees it" "1|yes" \
  "$(excluded)|$(yn orrery_records_ignored "$wt")"
orrery_records_ignore "$wt"
eq "47 and the committing tree's own call removes it again" "0|no" "$(excluded)|$(yn orrery_records_ignored "$wt")"
rm -f "$wt/.orrery/config.json"; : > "$ex"

# --- a settings file whose mode cannot be read is strict -------------------------
# The owner's ruling: a committed settings file the guards cannot
# read — no permission, or no grep where there is no jq — is read as strict,
# since the project may have asked for it. With no file nothing changes.
q4="$tmp/q4"; kit_repo "$q4"; mkdir -p "$q4/.orrery"
gitonly="$tmp/gitonly-bin"; mkdir -p "$gitonly"; ln -sf "$(command -v git)" "$gitonly/git"
mode() { # $1 = PATH for the call, or empty for this one — prints strict or quiet
  if ( unset ORRERY_GUARDS _oc_strict; [ -z "$1" ] || PATH="$1"; orrery_guards_strict_in "$q4" ); then echo strict; else echo quiet; fi; }
eq "48 no settings file, no jq and no grep: quiet" "quiet" "$(mode "$gitonly")"
printf '{"guards":"quiet"}\n' > "$q4/.orrery/config.json"
eq "49 a readable quiet file is quiet" "quiet" "$(mode "")"
eq "50 a quiet file with no jq and no grep to read it: strict" "strict" "$(mode "$gitonly")"
chmod 000 "$q4/.orrery/config.json"
if [ -r "$q4/.orrery/config.json" ]; then ok "51 skipped: this user reads a file with no permission (root)"
else eq "51 a quiet file nobody may read: strict" "strict" "$(mode "")"; fi
chmod 644 "$q4/.orrery/config.json"
# This machine's file the same, and either file behind a directory that cannot
# be searched, which would otherwise read as no file. Both readers: the one
# every guard asks, and orrery_at's, which the process guard asks first.
mode_at() { if ( unset ORRERY_GUARDS _oc_at; orrery_at "$q4"; orrery_guards_strict_in "$q4" ); then echo strict; else echo quiet; fi; }
both() { echo "$(mode "")|$(mode_at)"; }
rm -f "$q4/.orrery/config.json"; mkdir -p "$q4/.orrery/local"
printf '{"guards":"quiet"}\n' > "$q4/.orrery/local/config.json"
eq "52 a readable quiet local file is quiet" "quiet|quiet" "$(both)"
chmod 000 "$q4/.orrery/local/config.json"
if [ -r "$q4/.orrery/local/config.json" ]; then ok "53 skipped: this user reads a file with no permission (root)"
else eq "53 a quiet local file nobody may read: strict" "strict|strict" "$(both)"; fi
chmod 644 "$q4/.orrery/local/config.json"
chmod 000 "$q4/.orrery/local"
if [ -x "$q4/.orrery/local" ]; then ok "54 skipped: this user searches a directory with no permission (root)"
else eq "54 a local directory nobody may search: strict" "strict|strict" "$(both)"; fi
chmod 755 "$q4/.orrery/local"
printf '{"guards":"quiet"}\n' > "$q4/.orrery/config.json"
chmod 000 "$q4/.orrery"
if [ -x "$q4/.orrery" ]; then ok "55 skipped: this user searches a directory with no permission (root)"
else eq "55 a .orrery nobody may search: strict" "strict|strict" "$(both)"; fi
chmod 755 "$q4/.orrery"
eq "56 both readable again: quiet" "quiet|quiet" "$(both)"
# A committed file that names guards only inside another key leaves the mode to
# this machine's file, so that file unread is strict; a committed top-level
# guards decides the merge whatever this machine's file says.
printf '{"x":{"guards":"quiet"}}\n' > "$q4/.orrery/config.json"
chmod 000 "$q4/.orrery/local/config.json"
if [ -r "$q4/.orrery/local/config.json" ]; then ok "57 skipped: this user reads a file with no permission (root)"
else
  eq "57 guards only at depth in the committed file, the local file unread: strict" "strict|strict" "$(both)"
  eq "57b and orrery_at answers it itself, without the slower reader" "strict" \
    "$( unset ORRERY_GUARDS _oc_at; orrery_at "$q4"; echo "$_oc_strict" )"
  printf '{"guards":"quiet"}\n' > "$q4/.orrery/config.json"
  eq "57a a committed top-level quiet beside an unread local file: quiet" "quiet|quiet" "$(both)"
fi
chmod 644 "$q4/.orrery/local/config.json"
rm -f "$q4/.orrery/config.json"
eq "58 a quiet local file with no jq and no grep to read it: strict" "strict" "$(mode "$gitonly")"

kit_done
