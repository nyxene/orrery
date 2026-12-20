#!/usr/bin/env bash
# Tests hooks/snapshot.sh — a snapshot of the tree before a command that can
# delete files, and the list and restore that read it back.
#
# What fails here fails silently. A trigger that misses a delete looks exactly
# like one that fired; a snapshot short of a file looks complete until the day
# it is needed; a restore that writes through a link or over a directory
# destroys what it was asked to protect. And the hook runs before every Bash
# call, so what it must not do is cost an ordinary call anything, or hold one.
#
# Every case keeps its store under its own temp directory through
# ORRERY_SNAPSHOT_DIR, and HOME is a temp directory too: nothing here reads or
# writes the machine's own store. The stores never collect garbage on their own
# (gc.auto 0, from the environment), except in the cases that are about gc.
set -uo pipefail

here="$(cd "$(dirname "$0")" && pwd -P)"
hook="$here/snapshot.sh"

# The kit: assertions, a temp root, and git fixtures that inherit nothing.
. "$here/../tests/lib/kit.sh"
eq() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1" "expected [$2], got [$3]"; fi; }

# Six parts, each on fixtures of its own, run side by side. The cases inside a
# part share state and stay in order; `$0 A` runs one part alone, which is how a
# part is shown not to lean on another. Each part is its own process with its
# own $KIT_TMP, and prints the kit's count line, summed here.
part="${1:-}"
if [ -z "$part" ]; then
  # The parts are this file's own openers, so a part added is a part run; an
  # opener this cannot read would leave its cases unrun, and is red.
  parts="$(sed -n 's/^if \[ "\$part" = \([A-Z]\) \]; then$/\1/p' "$0" | awk '!s[$0]++')"
  odd="$(grep -n '^[[:space:]]*if \[ "\$part" = ' "$0" | grep -vE '^[0-9]+:if \[ "\$part" = [A-Z] \]; then$')"
  [ -z "$odd" ] || bad "a part opener this run cannot read" "$odd"
  for p in $parts; do "$BASH" "$0" "$p" > "$KIT_TMP/$p" 2>&1 & done
  wait
  for p in $parts; do
    # A part that died before its tally is a failure, not a silence.
    sed '/^[0-9]* cases, /d' "$KIT_TMP/$p"
    t="$(grep -E '^[0-9]+ cases, ' "$KIT_TMP/$p")" || { bad "part $p reported no tally"; continue; }
    case "$t" in '0 cases, '*) bad "part $p ran no case"; continue ;; esac
    t="${t#* cases, }"; _kit_pass=$((_kit_pass + ${t%% passing*})); t="${t#*passing, }"; _kit_fail=$((_kit_fail + ${t%% failing*}))
  done
  kit_done
fi

tmp="$KIT_TMP"
mkdir -p "$tmp/home" "$tmp/t"
export HOME="$tmp/home" TMPDIR="$tmp/t" ORRERY_SNAPSHOT_DIR="$tmp/st"
export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=gc.auto GIT_CONFIG_VALUE_0=0
# Wide, so load never cuts a snapshot off; the cases about the limit set their own.
export ORRERY_SNAPSHOT_LIMIT=60; unset CLAUDE_PROJECT_DIR
S="$ORRERY_SNAPSHOT_DIR/snapshots.git"
# The hook runs under the bash this suite runs under: `/bin/bash hooks/snapshot.test.sh`
# proves it on bash 3.2, the default on bash 5.
HB="$BASH"
realgit="$(command -v git)"

payload() { # $1 = command, $2 = cwd, $3 = session, $4 = description — what Claude Code sends
  jq -cn --arg c "$1" --arg d "$2" --arg s "${3:-s1}" --arg x "${4:-run it}" \
    '{session_id:$s,transcript_path:"/x/t.jsonl",cwd:$d,permission_mode:"default",hook_event_name:"PreToolUse",
      tool_name:"Bash",tool_input:{command:$c,description:$x},tool_use_id:"toolu_1"}'
}
fire() { payload "$@" | "$HB" "$hook" 2>/dev/null; } # prints what the hook said
sg() { GIT_DIR="$S" git "$@"; }
snaps() { # $1 = a tree's path: its snapshots, newest first
  sg for-each-ref --sort=-refname --format='%(objectname)%09%(contents:subject)' refs/snapshots/ 2>/dev/null \
    | awk -F'\t' -v t="$1" '$2 == t { print $1 }'
}
latest() { snaps "$1" | head -1; }
count() { snaps "$1" | wc -l | tr -d ' '; }
holds() { sg ls-tree -r --name-only "$1" 2>/dev/null; } # $1 = a snapshot: its files
repo() { kit_repo "$1" && printf 'base\n' > "$1/base.txt" && git -C "$1" add base.txt && git -C "$1" commit -q -m init; }
ctx() { jq -r '.hookSpecificOutput.additionalContext // empty' 2>/dev/null <<<"$1"; }

# Counting wrappers: a PATH holding only these, each logging its name and
# running the real program, proves how many programs a call starts.
shim="$tmp/shim"; mkdir -p "$shim"
for p in git jq cksum cp mv rm mkdir find date sleep chmod mktemp wc cat ls tr sed awk grep head tail cut sort uniq \
         env dirname basename readlink stat touch id uname perl ps xargs od; do
  r="$(command -v "$p")" || continue
  printf '#!/bin/sh\necho %s >> "$SHIM_LOG"\nexec '\''%s'\'' "$@"\n' "$p" "$r" > "$shim/$p"; chmod +x "$shim/$p"
done
starts() { # $1 = command, $2 = cwd: the programs one call started
  : > "$tmp/shim.log"
  payload "$1" "$2" | PATH="$shim" SHIM_LOG="$tmp/shim.log" "$HB" "$hook" >/dev/null 2>&1
  wc -l < "$tmp/shim.log" | tr -d ' '
}

# =============================================================================
if [ "$part" = A ]; then
# --- the trigger: the command alone, word by word ------------------------------
plain="$tmp/plain"; mkdir -p "$plain"
fires() { # $1 = case, $2 = command, $3 = cwd, $4 = description
  : > "$tmp/shim.log"
  payload "$2" "${3:-$plain}" s1 "${4:-run it}" | PATH="$shim" SHIM_LOG="$tmp/shim.log" "$HB" "$hook" >/dev/null 2>&1
  [ -s "$tmp/shim.log" ]
}
for c in 'rm -rf build' 'rmdir old' 'unlink x' 'shred -u key' 'trash notes.md' 'mv a b' 'make clean' 'npm prune' \
         'apt-get purge x' 'find . -name "*.o" -delete' 'rsync -a --delete src/ dst/' 'git reset --hard' \
         'git checkout -- .' 'git restore file' 'git switch main' 'git stash' '/bin/rm x' 'ls | xargs rm' \
         'cd x && rm y' '(rm y)' '\rm -f y'; do
  if fires "" "$c"; then ok "1 fires: $c"; else bad "1 fires: $c" "no program started"; fi
done
if fires "" "$(printf 'echo one\nrm -f two')"; then ok "2 a command of two lines with rm on the second fires"
else bad "2 a command of two lines with rm on the second fires" "quiet"; fi
if fires "" "$(printf '\trm -f two')"; then ok "3 one led by a tab fires"; else bad "3 one led by a tab fires" "quiet"; fi
for c in 'format disk.img' 'perform --now' 'git status' 'git log --stat' 'ls -la' 'npm run reset' 'cat rmx.txt' \
         'echo armed' 'git commit -m "move on"'; do
  if fires "" "$c"; then bad "4 does not fire: $c" "a program started"; else ok "4 does not fire: $c"; fi
done
mkdir -p "$tmp/clean dir"
if fires "" 'ls -la' "$tmp/clean dir" 'rm -rf everything'; then
  bad "5 a cwd holding clean and a description holding rm do not fire" "a program started"
else ok "5 a cwd holding clean and a description holding rm do not fire"; fi
# A payload with no command where one is expected is read whole: it errs toward a snapshot.
: > "$tmp/shim.log"
printf '{"cwd":"%s","tool_input":{"cmd":"rm -rf x"}}' "$plain" | PATH="$shim" SHIM_LOG="$tmp/shim.log" "$HB" "$hook" >/dev/null 2>&1
if [ -s "$tmp/shim.log" ]; then ok "6 a payload whose command cannot be cut out is read whole"
else bad "6 a payload whose command cannot be cut out is read whole" "quiet"; fi

# --- what a call costs ------------------------------------------------------------
eq "7 a call that does not fire starts no program" "0" "$(starts 'git status' "$plain")"
eq "7b nor does one with a long command, a heredoc of 4,000 lines" "0" \
  "$(starts "$(printf 'cat > f <<EOF\n'; for i in $(seq 1 4000); do printf 'line %s with "quotes" and \\ x\n' "$i"; done; printf 'EOF')" "$plain")"
r="$tmp/cost"; repo "$r"
fire 'rm -f x' "$r" >/dev/null
n="$(starts 'rm -f x' "$r")"
printf 'note: a firing call on an unchanged tree started %s programs: %s\n' "$n" "$(sort "$tmp/shim.log" | uniq -c | tr -s ' \n' ' ')"
if [ "$n" -gt 0 ] && [ "$n" -le 20 ]; then ok "8 a firing call on an unchanged tree starts a bounded number of programs"
else bad "8 a firing call on an unchanged tree starts a bounded number of programs" "$n"; fi
eq "9 and made no second snapshot" "1" "$(count "$r")"
kit_done
fi

# =============================================================================
if [ "$part" = B ]; then
# --- what a snapshot holds ---------------------------------------------------------
r="$tmp/content"; repo "$r"
printf 'build/\nnode_modules/\nignored.log\n!server.key\n' > "$r/.gitignore"
printf 'tracked\n' > "$r/edited.txt"
mkdir -p "$r/build"; printf 'forced\n' > "$r/build/keep.txt"; printf 'bracket\n' > "$r/build/x[1].txt"
printf 'not forced\n' > "$r/build/x1.txt"; printf 'SECRET\n' > "$r/build/deploy.pem"
git -C "$r" add .gitignore edited.txt
git -C "$r" add -f -- ':(literal)build/keep.txt' ':(literal)build/x[1].txt' ':(literal)build/deploy.pem'
git -C "$r" commit -q -m files
printf 'edited on disk\n' > "$r/edited.txt"
printf 'new\n' > "$r/untracked.txt"
printf 'only info/exclude\n' > "$r/local-only.txt"; printf 'local-only.txt\n' >> "$r/.git/info/exclude"
printf 'log\n' > "$r/ignored.log"
# One file for each of the sixteen secret names, half of them one directory down.
secrets=(.env sub/.env.local .envrc sub/a.pem server.key a.p12 sub/a.pfx a.jks a.keystore .netrc sub/.npmrc
         .git-credentials sub/credentials.json sub/id_rsa id_ecdsa sub/id_ed25519)
mkdir -p "$r/sub"; for f in "${secrets[@]}"; do printf 'SECRET\n' > "$r/$f"; done
ln -s edited.txt "$r/link"
kit_repo "$r/nested"   # a nested repository with no commit
printf 'n\n' > "$r/nested/n.txt"
out="$(fire 'rm -rf build' "$r")"
eq "10 a snapshot is silent" "" "$out"
c="$(latest "$r")"; h="$(holds "$c")"
[ -n "$c" ] && ok "11 a nested repository with no commit does not stop the snapshot" \
  || bad "11 a nested repository with no commit does not stop the snapshot" "no snapshot"
eq "12 an edited tracked file is in, as on disk" "edited on disk" "$(sg cat-file -p "$c:edited.txt" 2>/dev/null)"
for f in untracked.txt local-only.txt build/keep.txt 'build/x[1].txt' .gitignore base.txt link; do
  if grep -qxF -- "$f" <<<"$h"; then ok "13 in: $f"; else bad "13 in: $f" "missing from [$h]"; fi
done
for f in ignored.log build/x1.txt build/deploy.pem "${secrets[@]}"; do
  if grep -qxF -- "$f" <<<"$h"; then bad "14 out: $f" "it was copied"; else ok "14 out: $f"; fi
done
eq "15 a symlink is kept as a link" "120000 edited.txt" \
  "$(sg ls-tree "$c" link | awk '{ print $1 }') $(sg cat-file -p "$c:link" 2>/dev/null)"
case "$(git -C "$r" check-ignore -v --no-index server.key)" in *'!server.key'*) ok "15b (the project does un-ignore server.key)" ;;
  *) bad "15b the fixture un-ignores server.key" "$(git -C "$r" check-ignore -v --no-index server.key)" ;; esac

# Nothing force-added: exclude pathspecs alone must not become the whole tree.
r2="$tmp/modules"; repo "$r2"
printf 'node_modules/\n' > "$r2/.gitignore"; mkdir -p "$r2/node_modules/pkg"; printf 'm\n' > "$r2/node_modules/pkg/i.js"
fire 'rm x' "$r2" >/dev/null
h="$(holds "$(latest "$r2")")"
if grep -q '^node_modules/' <<<"$h"; then bad "16 an ignored node_modules/ is out when nothing is force-added" "$h"
else ok "16 an ignored node_modules/ is out when nothing is force-added"; fi
grep -qxF .gitignore <<<"$h" && ok "16b and the rest is in" || bad "16b and the rest is in" "$h"

# Bytes, not git's idea of them: line endings, a clean filter the machine's git
# config defines, an ident keyword, and a working-tree encoding.
r3="$tmp/crlf"; repo "$r3"
printf '* text=auto\n*.txt eol=crlf\n*.shout filter=shout\n*.id ident\n*.enc working-tree-encoding=UTF-16\n' > "$r3/.gitattributes"
printf 'lf only\n' > "$r3/lf.txt"; printf 'a\r\nb\r\n' > "$r3/crlf.txt"; printf 'mixed\r\nlf\n' > "$r3/mixed.dat"
printf 'lower case\n' > "$r3/s.shout"; printf '$Id$\n' > "$r3/k.id"; printf 'plain bytes, not UTF-16\n' > "$r3/w.enc"
printf '[filter "shout"]\n\tclean = tr a-z A-Z\n' > "$tmp/shout.cfg"
git -C "$r3" add .gitattributes lf.txt crlf.txt mixed.dat 2>/dev/null; git -C "$r3" commit -q -m eol
cp "$r3/lf.txt" "$r3/crlf.txt" "$r3/mixed.dat" "$r3/s.shout" "$r3/k.id" "$r3/w.enc" "$tmp/"
payload 'rm lf.txt' "$r3" | GIT_CONFIG_GLOBAL="$tmp/shout.cfg" "$HB" "$hook" >/dev/null 2>&1
c="$(latest "$r3")"
"$HB" "$hook" restore "${c:0:12}" --to "$tmp/crlf-back" >/dev/null 2>&1
for f in lf.txt crlf.txt mixed.dat s.shout k.id w.enc; do
  if cmp -s "$tmp/$f" "$tmp/crlf-back/$f"; then ok "17 with text=auto and eol=crlf, $f comes back byte for byte"
  else bad "17 $f comes back byte for byte" "$(od -c "$tmp/crlf-back/$f" 2>&1 | head -2)"; fi
done

# A file ignored after a snapshot held it leaves the next one; one the project
# itself tracks under an ignore rule stays.
r4="$tmp/later"; repo "$r4"; mkdir -p "$r4/node_modules/p" "$r4/vendor"
printf 'v1\n' > "$r4/dump.sql"; printf 'm1\n' > "$r4/node_modules/p/i.js"; printf 'kept\n' > "$r4/vendor/lib.js"
git -C "$r4" add vendor/lib.js; git -C "$r4" commit -q -m vendor
fire 'rm x' "$r4" >/dev/null
printf 'dump.sql\nnode_modules/\nvendor/\n' > "$r4/.gitignore"
printf 'v2\n' > "$r4/dump.sql"; printf 'm2\n' > "$r4/node_modules/p/i.js"; printf 'kept 2\n' > "$r4/vendor/lib.js"
fire 'rm x' "$r4" >/dev/null; h="$(holds "$(latest "$r4")")"
eq "18 files ignored since the last snapshot leave the next, a tracked one stays" "||vendor/lib.js" \
  "$(grep -xF dump.sql <<<"$h")|$(grep -F node_modules <<<"$h")|$(grep -xF vendor/lib.js <<<"$h")"
# And a changed tree does not take that tracked file out and add it again, which
# would hash it each time: a planted git logs every call.
lg="$tmp/logbin"; mkdir -p "$lg"; : > "$tmp/calls.log"
printf '#!/bin/sh\necho "$*" >> "%s"\nexec %s "$@"\n' "$tmp/calls.log" "$realgit" > "$lg/git"; chmod +x "$lg/git"
printf 'edit\n' > "$r4/base.txt"; payload 'rm x' "$r4" | PATH="$lg:$PATH" "$HB" "$hook" >/dev/null 2>&1
eq "18b and, unchanged, it is neither taken out nor added again" "0|1|yes" \
  "$(grep -c 'update-index' "$tmp/calls.log")|$(grep -c ' add -f ' "$tmp/calls.log")|$(grep -qxF vendor/lib.js <<<"$(holds "$(latest "$r4")")" && echo yes)"

# A name in decomposed Unicode is kept as the disk spells it, where the disk keeps it.
r5="$tmp/nfd"; repo "$r5"; nfd="$(printf 'e\314\201-nfd.txt')"; printf 'nfd\n' > "$r5/$nfd"
if grep -qF "$nfd" <<<"$(ls "$r5")"; then
  fire 'rm x' "$r5" >/dev/null
  "$HB" "$hook" restore "$(latest "$r5" | cut -c1-12)" --to "$tmp/nfd-back" >/dev/null 2>&1
  eq "19 a decomposed name comes back decomposed" "1" "$(grep -cF "$nfd" <<<"$(ls "$tmp/nfd-back")")"
fi
kit_done
fi

# =============================================================================
if [ "$part" = C ]; then
# --- bookkeeping -------------------------------------------------------------------
r="$tmp/book"; repo "$r"
fire 'rm x' "$r" >/dev/null; fire 'rm x' "$r" >/dev/null
eq "20 an unchanged tree makes no new ref" "1" "$(count "$r")"
printf 'v2\n' > "$r/base.txt"; fire 'rm x' "$r" >/dev/null
eq "21 a changed one does" "2" "$(count "$r")"
eq "21b and the store is mode 700" "700" "$(stat -c %a "$S" 2>/dev/null || stat -f %Lp "$S")"
# An edit of the same size, made in the second the last snapshot cached the
# file, and snapshotted in the next second, is seen. Git trusts a cached entry
# older than the index file; a copy of the index dated now would make the stale
# entry look older than it, where git compares whole seconds.
next_second() { local s; s="$(date +%s)"; while [ "$(date +%s)" = "$s" ]; do sleep 0.05; done; }
seen=""; for i in 1 2; do
  next_second; printf 'a%s\n' "$i" > "$r/same.txt"; fire 'rm x' "$r" >/dev/null; printf 'b%s\n' "$i" > "$r/same.txt"
  next_second; fire 'rm x' "$r" >/dev/null; seen="$seen$(sg cat-file -p "$(latest "$r"):same.txt" 2>/dev/null)"
done
eq "21c a same-size edit made in the second of the last snapshot is seen" "b1b2" "$seen"
# Within one second the names still sort as the snapshots were taken: a pid can
# be lower than the one before it. A `date` that never moves makes it one second.
mkdir -p "$tmp/still"; printf '#!/bin/sh\necho "20991231T235959Z 4102444799"\n' > "$tmp/still/date"; chmod +x "$tmp/still/date"
for i in 1 2 3; do printf 'q%s\n' "$i" > "$r/same.txt"; payload 'rm x' "$r" | PATH="$tmp/still:$PATH" "$HB" "$hook" >/dev/null 2>&1; done
eq "21d three snapshots in one second are numbered in the order taken" "003-q3 002-q2 001-q1" \
  "$(sg for-each-ref --sort=-refname --format='%(refname) %(objectname)' "refs/snapshots/$(sg for-each-ref --format='%(refname)' refs/snapshots/ | head -1 | cut -d/ -f3)/20991231T235959Z-*" \
    | while read -r n o; do n="${n#*Z-}"; printf '%s-%s ' "${n%%-*}" "$(sg cat-file -p "$o:same.txt")"; done | sed 's/ $//')"
for ref in $(sg for-each-ref --format='%(refname)' refs/snapshots/ | grep '/20991231T235959Z-'); do sg update-ref -d "$ref"; done

# The 51st snapshot removes the oldest: fifty planted, older by name, then one more.
tid="$(sg for-each-ref --format='%(refname)' refs/snapshots/ | head -1 | cut -d/ -f3)"
c0="$(latest "$r")"
for i in $(seq 10 59); do sg update-ref "refs/snapshots/$tid/20000101T0000${i}Z-0000001" "$c0"; done
printf 'v3\n' > "$r/base.txt"; fire 'rm x' "$r" >/dev/null
eq "22 the newest 50 are kept" "50" "$(sg for-each-ref --format=x "refs/snapshots/$tid" | wc -l | tr -d ' ')"
eq "23 and the oldest are the ones gone" "" "$(sg for-each-ref --format='%(refname)' "refs/snapshots/$tid/20000101T000010Z-0000001")"
[ -n "$(sg for-each-ref --format=x "refs/snapshots/$tid/20000101T000059Z-0000001")" ] \
  && ok "23b while a newer planted one stays" || bad "23b a newer planted one stays" "gone"

# A tree whose directory is gone and whose snapshots are old is dropped when
# another tree gets its first; one gone but recent, and one old but there, stay.
old=$(( $(date +%s) - 40 * 86400 ))
plant() { # $1 = tree id, $2 = recorded path, $3 = when
  local t c; t="$(sg hash-object -t tree -w --stdin </dev/null)"
  c="$(GIT_COMMITTER_DATE="$3 +0000" GIT_AUTHOR_DATE="$3 +0000" sg -c user.name=t -c user.email=t@t.invalid commit-tree -m "$2" "$t")"
  sg update-ref "refs/snapshots/$1/20000101T000000Z-0000001" "$c"
  : > "$S/index-$1"
}
plant gone-1 "$tmp/no/such/tree" "$old"
plant recent-2 "$tmp/no/such/other" "$(date +%s)"
plant there-3 "$r" "$old"
r2="$tmp/second"; repo "$r2"; fire 'rm x' "$r2" >/dev/null
eq "24 a gone tree with old snapshots is dropped when another tree gets its first" "|no" \
  "$(sg for-each-ref --format=x refs/snapshots/gone-1)|$([ -e "$S/index-gone-1" ] && echo yes || echo no)"
eq "25 a gone tree with a recent one, and a tree still there, stay" "x|x" \
  "$(sg for-each-ref --format=x refs/snapshots/recent-2)|$(sg for-each-ref --format=x refs/snapshots/there-3)"

# A dropped snapshot's objects go at the next gc: nothing else holds them. Two
# packs and autoPackLimit 1 make `gc --auto` run, here not detached.
r3="$tmp/gcd"; repo "$r3"; printf 'only in the old snapshot\n' > "$r3/old.txt"
fire 'rm x' "$r3" >/dev/null; oldc="$(latest "$r3")"; blob="$(sg rev-parse "$oldc:old.txt")"
sg repack -q; rm -f "$r3/old.txt"; printf 'new\n' > "$r3/new.txt"; fire 'rm x' "$r3" >/dev/null
sg update-ref -d "$(sg for-each-ref --format='%(refname)' --points-at="$oldc" refs/snapshots/)"
sg repack -q
GIT_CONFIG_COUNT=0 sg -c gc.autoDetach=false -c gc.autoPackLimit=1 -c gc.pruneExpire=now gc --auto --quiet
if sg cat-file -e "$blob" 2>/dev/null; then bad "26 gc --auto drops the objects of a snapshot whose ref is gone" "the blob is still there"
else ok "26 gc --auto drops the objects of a snapshot whose ref is gone"; fi
sg cat-file -e "$(latest "$r3"):new.txt" 2>/dev/null && ok "26b and keeps the newest" || bad "26b gc keeps the newest" "missing"

# Off, and outside a repository.
r4="$tmp/off"; repo "$r4"; mkdir -p "$r4/.orrery"; printf '{"snapshots": false}\n' > "$r4/.orrery/config.json"
eq "27 \"snapshots\": false takes none" "|0" "$(fire 'rm x' "$r4")|$(count "$r4")"
printf '{"snapshots": true}\n' > "$r4/.orrery/config.json"
r4b="$tmp/off-local"; repo "$r4b"; mkdir -p "$r4b/.orrery/local"; printf '{"snapshots": false}\n' > "$r4b/.orrery/local/config.json"
eq "27b true takes one; false in the machine's own settings file takes none" "1|0" \
  "$(fire 'rm x' "$r4" >/dev/null; count "$r4")|$(fire 'rm x' "$r4b" >/dev/null; count "$r4b")"
mkdir -p "$tmp/norepo"; printf 'x\n' > "$tmp/norepo/f"
eq "28 a directory outside a repository takes none" "|0" "$(fire 'rm f' "$tmp/norepo")|$(count "$tmp/norepo")"
# A store standing inside the tree it copies copies none of itself.
r6="$tmp/inner"; repo "$r6"; in="$r6/.store/snapshots.git"
for i in 1 2 3; do printf 'e%s\n' "$i" > "$r6/f.txt"; ORRERY_SNAPSHOT_DIR="$r6/.store" fire 'rm x' "$r6" >/dev/null; done
c="$(GIT_DIR="$in" git for-each-ref --sort=-refname --count=1 --format='%(objectname)' refs/snapshots/)"
eq "28b a store inside the tree copies none of itself" "3|0" \
  "$(GIT_DIR="$in" git for-each-ref refs/snapshots/ | wc -l | tr -d ' ')|$(GIT_DIR="$in" git ls-tree -r --name-only "$c" | grep -c '^\.store/')"

# A store that cannot be written: exit 0, and one sentence a session.
r5="$tmp/locked"; repo "$r5"; mkdir -p "$tmp/ro"; chmod 500 "$tmp/ro"
if ( : > "$tmp/ro/probe" ) 2>/dev/null; then
  printf 'note: this user writes into a read-only directory; the unwritable-store case cannot run here\n'
else
  o1="$(ORRERY_SNAPSHOT_DIR="$tmp/ro/x" fire 'rm x' "$r5" s9)"; rc=$?
  o2="$(ORRERY_SNAPSHOT_DIR="$tmp/ro/x" fire 'rm x' "$r5" s9)"
  eq "29 a store that cannot be written exits 0" "0" "$rc"
  case "$(ctx "$o1")" in *"could not take a snapshot"*) ok "30 and says so" ;; *) bad "30 and says so" "[$o1]" ;; esac
  eq "31 once a session" "" "$o2"
  case "$(ctx "$(ORRERY_SNAPSHOT_DIR="$tmp/ro/x" fire 'rm x' "$r5" s10)")" in *"could not take"*) ok "31b and again in the next" ;;
    *) bad "31b and again in the next session" "silent" ;; esac
  # A store that is there and has turned read-only fails later, in the snapshot itself.
  printf 'changed\n' > "$r5/base.txt"; chmod -R a-w "$S"
  o1="$(fire 'rm x' "$r5" s11)"; rc=$?; o2="$(fire 'rm x' "$r5" s11)"
  chmod -R u+w "$S"
  case "$rc|$(ctx "$o1")|$o2" in "0|"*"could not take a snapshot"*"|") ok "31c a store turned read-only: exit 0, said once" ;;
    *) bad "31c a store turned read-only: exit 0, said once" "[$rc] [$o1] [$o2]" ;; esac
fi
chmod 700 "$tmp/ro"
kit_done
fi

# =============================================================================
if [ "$part" = D ]; then
# --- the limit ------------------------------------------------------------------
# A planted git whose `add` (or `gc`) sleeps 37 s, then leaves an end marker; the
# rest is real git. Proved by order, never a clock a loaded machine moves: the
# hook returned and the marker is not there. Shell and sleep record their pids.
slow="$tmp/slow"; mkdir -p "$slow"
cat > "$slow/git" <<EOF
#!/bin/sh
echo "\$*" >> "$tmp/git.log"
case " \$* " in *" \$SLOW_ON "*) echo \$\$ >> "$tmp/sleepers"; sleep 37 & echo \$! >> "$tmp/sleepers"; wait \$!; : > "$tmp/ended"; exit 0 ;; esac
exec "$realgit" "\$@"
EOF
chmod +x "$slow/git"
alive() { local p n=0; while read -r p; do kill -0 "$p" 2>/dev/null && n=$((n + 1)); done < "$tmp/sleepers" 2>/dev/null; echo "$n"; }
# Up to 10 s for a killed zombie to be reaped; a sleeper never killed lives 37.
gone() { local i; for i in $(seq 1 100); do [ "$(alive)" = 0 ] && break; sleep 0.1; done; alive; }
# A limit of 3 s, a margin against load for reaching the sleeper; it lives 37.
slowfire() { payload "$1" "$2" "${3:-s1}" | SLOW_ON="${SLOW_ON:-add}" ORRERY_SNAPSHOT_LIMIT="${LIMIT:-3}" PATH="$slow:$PATH" "$HB" "$hook" 2>/dev/null; }

# One snapshot first, so a run reaches the sleeper with the fewest programs before it.
r="$tmp/limit"; repo "$r"; fire 'rm x' "$r" s0 >/dev/null
all=""
for i in 1 2 3; do
  : > "$tmp/sleepers"; out="$(slowfire 'rm x' "$r" s1)"; all="$all$(ctx "$out")"$'\n'
  eq "40 a sleeping git is ended at the limit, not waited out, call $i" "started|no" \
    "$([ -s "$tmp/sleepers" ] && echo started)|$([ -e "$tmp/ended" ] && echo yes || echo no)"
  eq "41 no process is left, call $i" "0" "$(gone)"
done
eq "42 the cut-off is said once" "1" "$(grep -o 'cut off at its 3-second limit' <<<"$all" | wc -l | tr -d ' ')"
eq "43 the third says the session stops trying here" "1" "$(grep -o 'Three snapshots of' <<<"$all" | wc -l | tr -d ' ')"
: > "$tmp/git.log"; out="$(slowfire 'rm x' "$r" s1)"
eq "44 the fourth trigger of the session starts no git, and says nothing" "0|" "$(wc -l < "$tmp/git.log" | tr -d ' ')|$out"
printf 'changed\n' > "$r/base.txt"
eq "44b another session tries again" "2" "$(SLOW_ON=never-matches LIMIT=60 slowfire 'rm x' "$r" s2 >/dev/null; count "$r")"

# A gc that sleeps is not waited for. Limit and poll are wide, against load.
: > "$tmp/sleepers"; rm -f "$tmp/ended"
r2="$tmp/gc"; repo "$r2"; printf 'one\n' > "$r2/a.txt"
out="$(SLOW_ON=gc LIMIT=60 slowfire 'rm a.txt' "$r2")"
eq "45 with a sleeping gc the hook returns, and the snapshot is there, before gc ends" "1|no" \
  "$(count "$r2")|$([ -e "$tmp/ended" ] && echo yes || echo no)"
for i in $(seq 1 300); do [ "$(wc -l < "$tmp/sleepers")" -ge 2 ] && break; sleep 0.1; done
eq "46 (gc was started)" "2" "$(alive)"
while read -r p; do kill "$p" 2>/dev/null; done < "$tmp/sleepers"

# Killed from outside mid-run, as a harness ends a hook, its objects written: the
# next run completes the store, says the last was cut off, clears leftovers older
# than an hour. Its processes are found without `ps`, which a sandbox may refuse:
# planted git and sleep record their parents, the leaders of the hook's groups.
: > "$tmp/sleepers"; : > "$tmp/groups"
cat > "$slow/git" <<EOF
#!/bin/sh
echo \$PPID >> "$tmp/groups"
case " \$* " in *" add "*) "$realgit" "\$@"; echo \$\$ >> "$tmp/sleepers"; exec sleep 37 ;; esac
exec "$realgit" "\$@"
EOF
printf '#!/bin/sh\necho $PPID >> "%s"\nexec %s "$@"\n' "$tmp/groups" "$(command -v sleep)" > "$slow/sleep"; chmod +x "$slow/sleep"
r3="$tmp/killed"; repo "$r3"; for i in $(seq 1 200); do printf 'file %s\n' "$i" > "$r3/f$i.txt"; done
payload 'rm f1.txt' "$r3" s3 > "$tmp/p3"
PATH="$slow:$PATH" ORRERY_SNAPSHOT_LIMIT=30 "$HB" "$hook" < "$tmp/p3" >/dev/null 2>&1 &
hp=$!
# Bounds of 30 s and 10 s, against a loaded machine; neither is what is proved.
for i in $(seq 1 300); do [ -s "$tmp/sleepers" ] && break; sleep 0.1; done
kill -9 "$hp" 2>/dev/null; wait "$hp" 2>/dev/null
# Again until none is left: a group may register late; a zombie awaits reaping.
for i in $(seq 1 100); do
  left=0
  while read -r g; do
    kill -0 -- "-$g" 2>/dev/null || continue
    left=$((left + 1)); kill -9 -- "-$g" 2>/dev/null; kill -9 "$g" 2>/dev/null
  done < "$tmp/groups"
  [ "$left" -eq 0 ] && break; sleep 0.1
done
eq "47 (the killed run left its objects and no snapshot)" "0|yes" \
  "$(count "$r3")|$([ -n "$(find "$S/objects" -type f -path '*/[0-9a-f][0-9a-f]/*' | head -1)" ] && echo yes)"
eq "47b (and nothing of it runs on)" "0|0" "$(alive)|$left"
when=$(( $(date +%s) - 7200 ))
stamp="$(date -u -d "@$when" +%Y%m%d%H%M 2>/dev/null || date -u -r "$when" +%Y%m%d%H%M)"
: > "$S/run-other-1-99999"   # another session's leftover, aged below with this run's
for f in "$S"/run-*; do TZ=UTC0 touch -t "$stamp" "$f"; done
: > "$S/run-1"; # a recent leftover of someone else's run stays
out="$(fire 'rm f1.txt' "$r3" s3)"; rc=$?
eq "48 the next run exits 0 and takes the snapshot" "0|1" "$rc|$(count "$r3")"
case "$(ctx "$out")" in *"was cut off"*) ok "49 and says the last one was cut off" ;; *) bad "49 and says the last one was cut off" "[$out]" ;; esac
eq "50 leftovers older than an hour are cleared, a recent one is not" "run-1" "$(cd "$S" && ls -d run-* 2>/dev/null | tr '\n' ' ' | sed 's/ $//')"
sg fsck --no-progress >/dev/null 2>&1 && ok "51 the store is sound" || bad "51 the store is sound" "$(sg fsck 2>&1 | head -3)"
"$HB" "$hook" restore "$(latest "$r3" | cut -c1-12)" --to "$tmp/killed-back" >/dev/null 2>&1
# .orrery/ is where the once-a-session markers were written after the snapshot.
rm -rf "$r3/.git" "$r3/.orrery"
diff -r "$r3" "$tmp/killed-back" >/dev/null && ok "52 and returns every file" || bad "52 and returns every file" "$(diff -r "$r3" "$tmp/killed-back" | head -3)"
while read -r p; do kill -9 "$p" 2>/dev/null; done < "$tmp/sleepers"

# Calls of one session at once, as subagents make them: three held inside their
# snapshot by a planted git until released (60 s at most), a fourth beside them.
# A run still going is no cut-off: nobody warns, and the fourth takes its snapshot.
hold="$tmp/hold"; mkdir -p "$hold"
printf '#!/bin/sh\ncase " $* " in *" add -A "*) : > "%s/held.$$"; i=0\n  while [ ! -e "%s/release" ] && [ $i -lt 1200 ]; do sleep 0.05; i=$((i + 1)); done ;; esac\nexec %s "$@"\n' \
  "$tmp" "$tmp" "$realgit" > "$hold/git"; chmod +x "$hold/git"
held() { local f n=0; for f in "$tmp"/held.*; do [ -e "$f" ] && n=$((n + 1)); done; echo "$n"; }
r4="$tmp/overlap"; repo "$r4"; fire 'rm x' "$r4" s4 >/dev/null; printf 'changed\n' > "$r4/base.txt"
for i in 1 2 3; do payload 'rm x' "$r4" s4 | PATH="$hold:$PATH" "$HB" "$hook" > "$tmp/held-out.$i" 2>&1 & done
for i in $(seq 1 300); do [ "$(held)" -ge 3 ] && break; sleep 0.1; done
out="$(fire 'rm y' "$r4" s4)"
eq "53 a call beside three running ones of its session says nothing, and takes its snapshot" "3||2" "$(held)|$out|$(count "$r4")"
: > "$tmp/release"; wait
eq "54 and the three, released, say nothing either" "" "$(cat "$tmp"/held-out.*)"
eq "55 none of the four leaves its run behind" "" "$(cd "$S" && ls -d run-s4-* 2>/dev/null)"

# A file a snapshot held, grown too large to copy, then ignored as the warning
# advises: the next run takes a snapshot. A planted git stands for the size: the
# first add sleeps out the limit while big.bin is still in the index it adds to.
grow="$tmp/grow"; mkdir -p "$grow"
printf '#!/bin/sh\ncase " $* " in *" add -A "*) "%s" ls-files --error-unmatch -- big.bin >/dev/null 2>&1 && exec sleep 37 ;; esac\nexec %s "$@"\n' \
  "$realgit" "$realgit" > "$grow/git"; chmod +x "$grow/git"
gfire() { payload 'rm x' "$r5" s5 | ORRERY_SNAPSHOT_LIMIT=3 PATH="$grow:$PATH" "$HB" "$hook" 2>/dev/null; }
r5="$tmp/grown"; repo "$r5"; printf 'small\n' > "$r5/big.bin"; fire 'rm x' "$r5" s5 >/dev/null
printf 'grown\n' > "$r5/big.bin"; out1="$(gfire)"
printf 'big.bin\n' > "$r5/.gitignore"; out2="$(gfire)"
eq "56 cut off while big.bin is copied; once it is ignored, the next run snapshots without it" "cut|2|" \
  "$(grep -q 'cut off' <<<"$(ctx "$out1")" && echo cut)|$(count "$r5")|$(grep -xF big.bin <<<"$(holds "$(latest "$r5")")")"
kit_done
fi

# =============================================================================
if [ "$part" = E ]; then
# --- restore ---------------------------------------------------------------------
r="$tmp/rs"; repo "$r"
printf 'a1\n' > "$r/a.txt"; printf 'b1\n' > "$r/b.txt"; printf 'f1\n' > "$r/f"
mkdir -p "$r/d" "$r/g/h"; printf 'x1\n' > "$r/d/x.txt"; printf 'y1\n' > "$r/g/h/y.txt"
fire 'rm a.txt' "$r" >/dev/null; s1="$(latest "$r" | cut -c1-12)"
restore() { "$HB" "$hook" restore "$@" 2>&1; }

printf 'a2\n' > "$r/a.txt"; rm -f "$r/b.txt"
out="$(restore "$s1")"
eq "60 restore writes only the missing files" "a2|b1" "$(cat "$r/a.txt")|$(cat "$r/b.txt")"
case "$out" in *"written: 1"*"already there: "*) ok "61 and counts them" ;; *) bad "61 and counts them" "$out" ;; esac

rm -f "$r/a.txt" "$r/b.txt"
restore "$s1" -- a.txt >/dev/null
eq "62 -- <path> limits it" "a1|no" "$(cat "$r/a.txt")|$([ -e "$r/b.txt" ] && echo yes || echo no)"
restore "$s1" >/dev/null

printf 'a3\n' > "$r/a.txt"; before="$(count "$r")"
out="$(restore "$s1" --overwrite -- a.txt)"
eq "63 --overwrite rewrites a changed file" "a1" "$(cat "$r/a.txt")"
eq "64 after a snapshot of what it replaced" "$((before + 1))|a3" "$(count "$r")|$(sg cat-file -p "$(latest "$r"):a.txt")"

rm -f "$r/f"; mkdir -p "$r/f"; printf 'keep me\n' > "$r/f/inner"
out="$(restore "$s1" --overwrite)"
eq "65 over a directory standing where the snapshot has a file, the directory stays" "keep me" "$(cat "$r/f/inner" 2>/dev/null)"
case "$out" in *"stands there or above it: "*"    f"*) ok "66 and the path is named" ;; *) bad "66 and the path is named" "$out" ;; esac

mkdir -p "$tmp/elsewhere" "$tmp/elsewhere2/h"
rm -rf "$r/d" "$r/g"; ln -s "$tmp/elsewhere" "$r/d"; ln -s "$tmp/elsewhere2" "$r/g"
restore "$s1" >/dev/null
eq "67 a missing path under a symlinked parent is not written through it" "no|yes" \
  "$([ -e "$tmp/elsewhere/x.txt" ] && echo yes || echo no)|$([ -L "$r/d" ] && echo yes)"
eq "68 nor under a symlinked grandparent" "no|yes" \
  "$([ -e "$tmp/elsewhere2/h/y.txt" ] && echo yes || echo no)|$([ -L "$r/g" ] && echo yes)"
printf 'other\n' > "$tmp/elsewhere/x.txt"; printf 'other\n' > "$tmp/elsewhere2/h/y.txt"
out="$(restore "$s1" --overwrite)"
eq "69 --overwrite writes through neither, and both are still links" "other|other|yes|yes" \
  "$(cat "$tmp/elsewhere/x.txt")|$(cat "$tmp/elsewhere2/h/y.txt")|$([ -L "$r/d" ] && echo yes)|$([ -L "$r/g" ] && echo yes)"
case "$out" in *"d/x.txt"*"g/h/y.txt"*) ok "69b both are named" ;; *) bad "69b both are named" "$out" ;; esac

# The tree equal to its newest snapshot: --overwrite goes ahead with no new ref.
r2="$tmp/eqs"; repo "$r2"; printf 'v1\n' > "$r2/v.txt"
fire 'rm v.txt' "$r2" >/dev/null; o1="$(latest "$r2" | cut -c1-12)"
printf 'v2\n' > "$r2/v.txt"; fire 'rm v.txt' "$r2" >/dev/null
out="$(restore "$o1" --overwrite)"
eq "70 --overwrite on a tree equal to its newest snapshot goes ahead and makes no new ref" "v1|2" "$(cat "$r2/v.txt")|$(count "$r2")"

# A store that cannot be written: plain restore reads, --overwrite writes nothing.
rm -f "$r2/v.txt"; printf 'v9\n' > "$r2/w.txt"
chmod -R a-w "$S"
if ( : > "$S/probe" ) 2>/dev/null; then
  printf 'note: this user writes into a read-only store; the read-only cases cannot run here\n'
else
  out="$(restore "$o1")"; rc=$?
  eq "71 with the store read-only, plain restore works" "0|v1" "$rc|$(cat "$r2/v.txt" 2>/dev/null)"
  printf 'v8\n' > "$r2/v.txt"
  out="$(restore "$o1" --overwrite)"; rc=$?
  eq "72 and --overwrite writes nothing" "1|v8" "$rc|$(cat "$r2/v.txt")"
  case "$out" in *"Nothing written"*"Run it in a terminal"*) ok "73 and says why" ;; *) bad "73 and says why" "$out" ;; esac
fi
chmod -R u+w "$S"

out="$("$HB" "$hook" list "$r2" 2>&1)"
case "$out" in *"$r2"*"$o1"*) ok "74 list shows a tree's snapshots" ;; *) bad "74 list shows a tree's snapshots" "$out" ;; esac
mv "$r2" "$tmp/moved"
out="$("$HB" "$hook" list "$r2" 2>&1)"
case "$out" in *"$r2"*"directory is gone"*"$o1"*) ok "75 and those of a tree whose directory is gone, by its path" ;;
  *) bad "75 list of a gone tree by its path" "$out" ;; esac
out="$("$HB" "$hook" list "$tmp/never/was" 2>&1)"
case "$out" in *"by tree:"*"$r2"*"directory gone"*"$r"*) ok "76 list on a directory that never was shows every tree" ;;
  *) bad "76 list on a directory that never was shows every tree" "$out" ;; esac
eq "77 an unknown id writes nothing and says so" "1" "$(restore 0123456789ab >/dev/null; echo $?)"

# The oldest of fifty, restored twice with --overwrite: the snapshot taken before
# the first must not retire the very id being restored. 48 planted, newer by name.
r3="$tmp/oldest"; repo "$r3"; printf 'f0\n' > "$r3/f.txt"; printf 'g0\n' > "$r3/g.txt"
fire 'rm x' "$r3" >/dev/null; old="$(latest "$r3")"
printf 'n\n' > "$r3/n.txt"; fire 'rm x' "$r3" >/dev/null; other="$(latest "$r3")"
t3="$(sg for-each-ref --format='%(refname)' --points-at="$other" refs/snapshots/)"; t3="${t3%/*}"
for i in $(seq 10 57); do sg update-ref "$t3/29990101T0000${i}Z-001-1" "$other"; done
printf 'f1\n' > "$r3/f.txt"; printf 'g1\n' > "$r3/g.txt"
restore "${old:0:12}" --overwrite -- f.txt >/dev/null; restore "${old:0:12}" --overwrite -- g.txt >/dev/null
eq "78 --overwrite from the oldest of fifty retires none of them: it restores twice" "f0|g0" "$(cat "$r3/f.txt")|$(cat "$r3/g.txt")"

# list counts what its line says: a file added since an older snapshot is no
# difference of that one's own files.
r4="$tmp/differ"; repo "$r4"; fire 'rm x' "$r4" >/dev/null; d1="$(latest "$r4")"
printf 'added\n' > "$r4/added.txt"; fire 'rm x' "$r4" >/dev/null
eq "79 list counts only an older snapshot's own files, changed or missing" "0" \
  "$("$HB" "$hook" list "$r4" | awk -v id="${d1:0:12}" '$1 == id { print $4 }')"
kit_done
fi

# =============================================================================
if [ "$part" = F ]; then
# --- the payload Claude Code sends, under each bash and locale ----------------------
r="$tmp/int"; repo "$r"; printf 'x\n' > "$r/файл.txt"
# Read once: under pipefail, `grep -q` closing the pipe early fails `locale -a`.
locales="$(locale -a 2>/dev/null)"; utf=""
for l in en_US.UTF-8 C.UTF-8 C.utf8 en_US.utf8; do grep -qxF "$l" <<<"$locales" && { utf="$l"; break; }; done
[ -n "$utf" ] || printf 'note: no UTF-8 locale on this machine; the hook ran in the C locale only\n'
shells="/bin/bash"; [ "$("$BASH" -c 'echo $BASH_VERSION')" = "$(/bin/bash -c 'echo $BASH_VERSION')" ] || shells="$shells $BASH"
n=0
for sh in $shells; do
  for loc in C $utf; do
    n=$((n + 1)); printf '%s\n' "$n" >> "$r/base.txt"
    out="$(payload 'rm "файл.txt"' "$r" "i$n" | LC_ALL="$loc" "$sh" "$hook" 2>&1)"; rc=$?
    eq "80 under $sh in the $loc locale a delete takes a snapshot, silently" "0||$n" "$rc|$out|$(count "$r")"
  done
done

# Two first calls at once on a store not there yet: the one whose init loses the
# race still snapshots. A planted git loses the first init as that one would.
lose="$tmp/lose"; mkdir -p "$lose"
printf '#!/bin/sh\ncase " $* " in *" init "*) [ -e "%s/lost" ] || { : > "%s/lost"; exit 128; } ;; esac\nexec %s "$@"\n' \
  "$tmp" "$tmp" "$realgit" > "$lose/git"; chmod +x "$lose/git"
out="$(payload 'rm x' "$r" k1 | ORRERY_SNAPSHOT_DIR="$tmp/fresh1" PATH="$lose:$PATH" "$HB" "$hook" 2>&1)"; rc=$?
eq "80b a run whose store init lost the race still takes its snapshot, silently" "0||1" \
  "$rc|$out|$(GIT_DIR="$tmp/fresh1/snapshots.git" git for-each-ref refs/snapshots/ | wc -l | tr -d ' ')"
payload 'rm a' "$r" k2 > "$tmp/pf"
ORRERY_SNAPSHOT_DIR="$tmp/fresh2" "$HB" "$hook" < "$tmp/pf" > "$tmp/pf1" 2>&1 & a=$!
ORRERY_SNAPSHOT_DIR="$tmp/fresh2" "$HB" "$hook" < "$tmp/pf" > "$tmp/pf2" 2>&1 & b=$!
wait "$a"; ra=$?; wait "$b"; rb=$?
eq "80c two first calls at once on a new store both exit 0 and say nothing" "0 0|" "$ra $rb|$(cat "$tmp/pf1" "$tmp/pf2")"

# Two at once on one tree: both exit 0, every snapshot reads back, nothing is
# left. Whether one sees the other's ref before writing its own is a race, so
# one or two new snapshots are both right; each of them must hold the change.
printf 'both\n' > "$r/both.txt"; before="$(count "$r")"
payload 'rm a' "$r" j1 > "$tmp/pa"; payload 'rm b' "$r" j2 > "$tmp/pb"
"$HB" "$hook" < "$tmp/pa" >/dev/null 2>&1 & a=$!
"$HB" "$hook" < "$tmp/pb" >/dev/null 2>&1 & b=$!
wait "$a"; ra=$?; wait "$b"; rb=$?
eq "81 two hooks at once on one tree both exit 0" "0 0" "$ra $rb"
new=$(( $(count "$r") - before )); unread=0
for c in $(snaps "$r" | head -"$new"); do grep -qxF both.txt <<<"$(holds "$c")" || unread=$((unread + 1)); done
for c in $(snaps "$r"); do sg ls-tree -r "$c" >/dev/null 2>&1 || unread=$((unread + 1)); done
eq "82 and leave readable snapshots, the new ones holding the change" "yes|0" \
  "$([ "$new" -ge 1 ] && [ "$new" -le 2 ] && echo yes)|$unread"
eq "83 with no run of either left behind" "" "$(cd "$S" && ls -d run-* 2>/dev/null)"
sg fsck --no-progress >/dev/null 2>&1 && ok "84 and a sound store" || bad "84 and a sound store" "$(sg fsck 2>&1 | head -3)"

# A path that is not UTF-8, where the file system takes one.
odd="$(printf 'bad-\377-name.txt')"
if ( printf 'odd\n' > "$r/$odd" ) 2>/dev/null; then
  fire 'rm x' "$r" >/dev/null
  "$HB" "$hook" restore "$(latest "$r" | cut -c1-12)" --to "$tmp/odd-back" >/dev/null 2>&1
  eq "85 a path that is not UTF-8 is kept and comes back" "odd" "$(cat "$tmp/odd-back/$odd" 2>/dev/null)"
  rm -f "$r/$odd"
fi

# --- end to end: the tree and its .git removed, then everything back ------------------
e="$tmp/e2e"; repo "$e"
printf 'committed\n' > "$e/c.txt"; mkdir -p "$e/src/deep"; printf 'code\n' > "$e/src/deep/m.sh"; chmod +x "$e/src/deep/m.sh"
git -C "$e" add c.txt src; git -C "$e" commit -q -m more
printf 'uncommitted edit\n' > "$e/c.txt"; printf 'new, never added\n' > "$e/src/new.txt"
printf 'staged\n' > "$e/staged.txt"; git -C "$e" add staged.txt; ln -s src/deep/m.sh "$e/shortcut"
fire 'rm -rf .' "$e" >/dev/null; id="$(latest "$e" | cut -c1-12)"
mkdir -p "$tmp/before"; cp -pR "$e" "$tmp/before/"; rm -rf "$tmp/before/e2e/.git"
rm -rf "$e"
out="$("$HB" "$hook" restore "$id" 2>&1)"; rc=$?
eq "86 after the tree and its .git are removed, restore exits 0" "0" "$rc"
diff -r "$tmp/before/e2e" "$e" >/dev/null && ok "87 and returns every file byte for byte" \
  || bad "87 and returns every file byte for byte" "$(diff -r "$tmp/before/e2e" "$e" 2>&1 | head -3)"
eq "88 links as links, and the executable bit" "src/deep/m.sh|yes" "$(readlink "$e/shortcut")|$([ -x "$e/src/deep/m.sh" ] && echo yes)"

m="$tmp/main"; repo "$m"; git -C "$m" worktree add -q -b feature "$tmp/wt" 2>/dev/null
printf 'work in progress\n' > "$tmp/wt/wip.txt"; printf 'changed\n' > "$tmp/wt/base.txt"
# `git worktree remove` is a recorded limit; the delete here is the one typed by hand.
fire "rm -rf $tmp/wt" "$tmp/wt" >/dev/null; id="$(latest "$tmp/wt" | cut -c1-12)"
mkdir -p "$tmp/before-wt"; cp -pR "$tmp/wt/." "$tmp/before-wt/"; rm -f "$tmp/before-wt/.git"
rm -rf "$tmp/wt"
"$HB" "$hook" restore "$id" >/dev/null 2>&1
diff -r "$tmp/before-wt" "$tmp/wt" >/dev/null && ok "89 the same for a worktree's directory" \
  || bad "89 the same for a worktree's directory" "$(diff -r "$tmp/before-wt" "$tmp/wt" 2>&1 | head -3)"
kit_done
fi

kit_done
