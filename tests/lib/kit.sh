#!/usr/bin/env bash
# The kit a suite is written on: assertions that print only what fails,
# one count line at the end, a temp root removed on exit, and git fixtures
# isolated from whoever runs the suite.
#
#   here="$(cd "$(dirname "$0")" && pwd -P)"
#   . "$here/../tests/lib/kit.sh"
#
#   ok "name"                         a case that passed; prints nothing
#   bad "name" "why"                  a case that failed; printed, with why
#   assert "name" "$text" "needle"    passes when the text holds the fixed string
#   refute "name" "$text" "needle"    passes when it does not
#   kit_repo <dir>                    a fresh repository there: branch main, an
#                                     identity of its own
#   kit_done                          prints "N cases, P passing, F failing" and
#                                     exits 1 when a case failed or none ran
#
# $KIT_TMP is the suite's own directory, a physical path, removed on exit. A
# suite that sets an EXIT trap of its own replaces that removal, so it removes
# $KIT_TMP there too. Fixtures are built fresh under it; one copied with `cp -R`
# once let three process-guard mutants live, so a copy is made only of a set
# nothing has run in, by a suite with a run that says the copy changes nothing.
#
# bash 3.2, as macOS ships it: no `wait -n`, no associative arrays, no `mapfile`.

# Git exports GIT_DIR and its family into the hook that runs the gates, and an
# inherited GIT_DIR wins over `git -C "$dir"`: a fixture built under it writes
# into the repository being committed. And a machine's own config — its
# default branch, its identity, a signing key, an alias — makes a case pass on
# one machine and nowhere else. So the family is unset, and from here on git
# reads neither the user's config nor the system's; a fixture's settings are its
# own, in its own .git/config.
while IFS='=' read -r _kit_var _; do unset "$_kit_var"; done < <(env | grep '^GIT_')
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1

KIT_TMP="$(mktemp -d "${TMPDIR:-/tmp}/$(basename "$0" .sh).XXXXXX")" || exit 1
# Write permission back first: a case that locks a folder and stops before it
# unlocks it would leave that folder's files behind `rm -rf`.
trap 'chmod -R u+rwX "$KIT_TMP" 2>/dev/null; rm -rf "$KIT_TMP"' EXIT
KIT_TMP="$(cd "$KIT_TMP" && pwd -P)"

# On a Mac /usr/bin/git is xcrun's shim, and under a HOME it has not seen — any
# suite that fakes one — it takes some 60 ms a call to find Xcode again. The
# binary it would run, linked first on PATH, starts in 7: the same git. A part
# a suite starts inherits the link, and Linux has no xcrun.
if [ "$(command -v git)" = /usr/bin/git ] && _kit_git="$(xcrun -f git 2>/dev/null)" && [ -x "$_kit_git" ] &&
   mkdir "$KIT_TMP/.kit-bin" && ln -s "$_kit_git" "$KIT_TMP/.kit-bin/git"; then PATH="$KIT_TMP/.kit-bin:$PATH"; fi

_kit_pass=0 _kit_fail=0
ok()  { _kit_pass=$((_kit_pass + 1)); }
bad() { _kit_fail=$((_kit_fail + 1)); printf '\033[31m✗\033[0m %s — %s\n' "$1" "${2:-}"; }
assert() { if grep -qF -- "$3" <<<"$2"; then ok "$1"; else bad "$1" "expected: $3"; fi; }
refute() { if grep -qF -- "$3" <<<"$2"; then bad "$1" "did not expect: $3"; else ok "$1"; fi; }

kit_repo() { # $1 = the directory, made if it is not there
  mkdir -p "$1" && git -C "$1" init -q -b main &&
    git -C "$1" config user.email kit@example.invalid && git -C "$1" config user.name kit
}

# A suite that ran no case is red: a run that matched nothing reads exactly like
# one where everything passed.
kit_done() {
  local n=$((_kit_pass + _kit_fail))
  printf '%s cases, %s passing, %s failing\n' "$n" "$_kit_pass" "$_kit_fail"
  [ "$n" -gt 0 ] && [ "$_kit_fail" -eq 0 ] || exit 1
  exit 0
}
