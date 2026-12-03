#!/usr/bin/env bash
# The one thing `onboard` writes with. A session drafts; a person runs this from a
# terminal, because what it writes — the settings that switch gates, the deny list —
# a session is denied, and should be.
#
#   onboard.sh check    <project>                    writes nothing in the project (it fetches origin): what is there, what the next verb does
#   onboard.sh prepare  <project> --config <file> --mode committed|local [--pr-gate] [--keep-existing] [--exclude-work]
#   onboard.sh update   <project>                    the plugin, once the settings are in force; keeps the last two install records
#   onboard.sh rollback <project>                    back to the newest install record not yet rolled back to
#
# `prepare --mode committed` commits, on a branch of its own,
# `.orrery/config.json`, the deny list merged into `.claude/settings.json`, a dead
# `orrery-method` entry removed, and with `--pr-gate` the PR-names-an-issue
# workflow. Where the draft's tracker is `github` it files an issue through
# `hooks/tracker.sh`, creating the labels that needs; where origin is on GitHub it
# pushes and opens a pull request closing that issue, if there is one; elsewhere
# it stops at the commit. It works in a worktree of its own, so the project's checkout and any
# work in it are not touched. Run again once the settings are on the default
# branch, it leaves them as reviewed and only brings the deny list up to date —
# what an update that adds a rule asks for; a run that would change nothing opens
# nothing. `--mode local` writes `.orrery/local/config.json` and
# merges the deny list into `.claude/settings.local.json` — this machine only, no
# pull request; `--keep-existing` leaves a config already there as it is, and
# `--exclude-work` ignores `/.orrery/work/` in the repository's `info/exclude` at
# once. The first record written does that anyway, unless the project commits its
# records (`orrery_records_committed`), so the flag asks for the default early.
#
# `update` is ordered after `prepare`: it refuses until settings are in force.
# `--records-ok` is accepted and ignored. It waived a refusal to update a project
# whose merges carried no record, from when the gate that asks for one was on by
# default; that gate now fires only under `"guards": "strict"`.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd -P)"
root="${CLAUDE_PLUGIN_ROOT:-$(cd "$here/../.." && pwd -P)}"
# shellcheck source=hooks/orrery-config.sh
. "$root/hooks/orrery-config.sh"

die() { printf 'onboard: %s\n' "$1" >&2; exit 1; }
usage() { sed -n '6,9p' "$0" | sed 's/^# //' >&2; exit 2; }

verb="${1:-}"; target="${2:-}"
[ -n "$verb" ] && [ -n "$target" ] || usage
shift 2
config="" mode="" prgate=0 keep=0 exclude=0
while [ $# -gt 0 ]; do
  case "$1" in
    --config) config="${2:-}"; shift 2 ;;
    --mode) mode="${2:-}"; shift 2 ;;
    --pr-gate) prgate=1; shift ;;
    --records-ok) shift ;;
    --keep-existing) keep=1; shift ;;
    --exclude-work) exclude=1; shift ;;
    *) usage ;;
  esac
done

main="$(orrery_main "$target")"
[ -n "$main" ] || die "$target is not a git repository"
plugins="${ORRERY_INSTALLED_PLUGINS:-$HOME/.claude/plugins/installed_plugins.json}"
saved="$main/.orrery/local/onboard/install-record.json"
deny="$root/hooks/permissions.json"
tracker_sh="$root/hooks/tracker.sh"
# An origin that cannot be reached is said, in git's words: what follows works
# from what was fetched last, and a silent fallback reads like a fresh answer.
if ! fetched="$(git -C "$main" fetch -q origin 2>&1)"; then
  printf 'onboard: cannot fetch origin; working from what was fetched last:\n%s\n' "$(sed 's/^/    /' <<<"$fetched")" >&2
fi
base="$(git -C "$main" symbolic-ref -q --short refs/remotes/origin/HEAD 2>/dev/null)" \
  || { base=main; echo "onboard: origin names no default branch; taking main" >&2; }

entry() { jq -c --arg p "$main" '[.plugins["orrery@orrery"][]? | select(.projectPath == $p)] | .[0] // empty' "$plugins" 2>/dev/null || true; }
committed() { git -C "$main" cat-file -e "$base:.orrery/config.json" 2>/dev/null; }
in_force() { committed || [ -f "$main/.orrery/local/config.json" ]; }
# Merges into the settings file $1, creating it, keeping every other key and the
# order of the rules already there; a rule already present is not added twice.
merge_deny() {
  [ -s "$1" ] || { mkdir -p "$(dirname "$1")"; printf '{}\n' > "$1"; }
  jq --indent 2 --slurpfile s "$deny" '
      .permissions.deny = reduce $s[0].permissions.deny[] as $r ((.permissions.deny // []);
        if index([$r]) then . else . + [$r] end)
    | if has("enabledPlugins") then .enabledPlugins |= del(.["orrery-method@orrery-method"]) else . end
    | if has("extraKnownMarketplaces") then .extraKnownMarketplaces |= del(.["orrery-method"]) else . end
  ' "$1" > "$1.new" && mv "$1.new" "$1" || { rm -f "$1.new"; die "cannot merge the deny list into $1"; }
}
has_pr_gate() { grep -rlqE 'names-an-issue|pull_request\.body' "$main/.github/workflows" 2>/dev/null; }
# The install records `update` saved, oldest first: `[{record, at, used}]`, each the
# registry entry before that update. An older file holds one bare entry: one record.
records() {
  [ -f "$saved" ] || { echo '[]'; return; }
  jq -c 'if type == "array" then . else [{record: ., at: "", used: false}] end' "$saved" 2>/dev/null \
    || die "$saved does not parse — not touching it"
}

case "$verb" in
check)
  e="$(entry)"
  echo "project:      $main (default branch $base)"
  echo "installed:    $([ -n "$e" ] && jq -r '"\(.version), \(.scope) scope"' <<<"$e" || echo 'not for this project')"
  if committed; then echo "settings:     .orrery/config.json on $base"
  elif [ -f "$main/.orrery/local/config.json" ]; then echo "settings:     .orrery/local/config.json (this machine)"
  else echo "settings:     none in force -> prepare"; fi
  # Only the files that exist: jq exits 2 on a missing one, and under `set -e` that
  # ended `check` here, silently, in the usual project with no settings.local.json.
  have="$(for f in "$main/.claude/settings.json" "$main/.claude/settings.local.json"; do
            [ ! -f "$f" ] || jq -r '.permissions.deny[]?' "$f" 2>/dev/null || true; done | sort -u)"
  echo "deny rules:   $(jq -r '.permissions.deny[]' "$deny" | sort -u | comm -23 - <(printf '%s\n' "$have") | grep -c . || true) missing"
  echo "pr gate:      $(has_pr_gate && echo present || echo none)"
  echo "records:      $(orrery_records_committed "$main" && echo 'committed with the work' || echo 'kept on this machine, outside git')"
  ;;
prepare)
  valid() { [ -r "$config" ] && jq -e -s 'length == 1 and (.[0] | type) == "object"' "$config" >/dev/null 2>&1; }
  case "$mode" in
  local)
    # With --keep-existing, settings this machine already has are the owner's, as
    # they stand: only a missing one is written, so only then is a draft needed.
    if [ "$keep" = 1 ] && [ -f "$main/.orrery/local/config.json" ]; then config=""
    else valid || die "--config must name one JSON object"; fi
    d="$(orrery_local_ensure "$main")" || die "cannot create $main/.orrery/local"
    if [ -n "$config" ]; then cp "$config" "$d/config.json"; wrote="written: $d/config.json"
    else wrote="kept as it was: $d/config.json"; fi
    merge_deny "$main/.claude/settings.local.json"
    echo "$wrote, and the deny list in .claude/settings.local.json — this machine only"
    # Records stay on this machine by default, ignored when the first is written;
    # the flag does it now, through the same function, and says what happened.
    if [ "$exclude" = 1 ]; then
      if git -C "$main" check-ignore -q .orrery/work/x/retrospective.md; then
        echo ".orrery/work/ is already ignored here — nothing added"
      elif orrery_records_committed "$main"; then
        echo "--exclude-work does nothing: this project commits its records"
      else
        # The function is silent by design; the file is what says whether it wrote.
        orrery_records_ignore "$main"
        if orrery_records_ignored "$main"; then
          echo "added /.orrery/work/ to the repository's info/exclude — records are kept on this machine and never committed"
        else
          echo "could not add /.orrery/work/ to the repository's info/exclude ($(git -C "$main" rev-parse --path-format=absolute --git-common-dir)/info/exclude is not writable from here) — .orrery/work/ is NOT ignored yet; it is tried again when the first record is written"
        fi
      fi
    fi
    ;;
  committed)
    # This machine's: a committed project's settings are reviewed. --exclude-work
    # is taken and does nothing here: records are ignored by default, and a
    # project that wants them in git says so in the settings this commits.
    [ "$keep" = 0 ] || die "--keep-existing is for --mode local"
    # Where the default branch already carries the settings, they stay as reviewed
    # and only the deny list is brought up to date — the step every update that
    # adds a rule asks for. The change is built before the issue is opened, so a
    # run that changes nothing opens nothing; and whatever fails, the worktree and
    # the draft branch go with the exit. `set +e` first: the draft is usually
    # renamed by then, and under -e its failed delete became the exit status.
    if committed; then what="Orrery's deny list brought up to date"
    else valid || die "--config must name one JSON object"; what="Orrery settings in .orrery/config.json"; fi
    wt="$(mktemp -d "${TMPDIR:-/tmp}/onboard.XXXXXX")"; draft="onboard-draft-$$"
    trap 'set +e; git -C "$main" worktree remove --force "$wt" 2>/dev/null; rm -rf "$wt" "$wt.body"; git -C "$main" branch -D "$draft" >/dev/null 2>&1' EXIT
    git -C "$main" worktree add -q -b "$draft" "$wt" "$base"
    committed || { mkdir -p "$wt/.orrery"; cp "$config" "$wt/.orrery/config.json"; }
    merge_deny "$wt/.claude/settings.json"
    # The config being onboarded exists only in the draft tree, so the tracker is
    # asked of that tree, here and in every tracker.sh call.
    tracker="$(orrery_tracker "$wt")"
    if [ "$prgate" = 1 ]; then
      if [ "$tracker" != github ]; then echo "--pr-gate does nothing: the tracker is $tracker, and that gate asks every pull request for an issue number"
      elif has_pr_gate; then echo "--pr-gate does nothing: the project has a gate of its own"
      else
        mkdir -p "$wt/.github/workflows" "$wt/install/ci"
        cp "$root/install/ci/pr-names-an-issue.yml" "$wt/.github/workflows/"
        cp "$root/install/ci/names-an-issue.sh" "$root/install/ci/names-an-issue.test.sh" "$wt/install/ci/"
      fi
    fi
    git -C "$wt" add -A
    if git -C "$wt" diff --cached --quiet; then echo "nothing to change: $what is already so on $base"; exit 0; fi
    printf '%s\n' "Brings this project's Orrery settings into the repository: \`.orrery/config.json\` where it is missing, Orrery's deny list merged into \`.claude/settings.json\`, and a dead \`orrery-method\` plugin entry removed if there is one." > "$wt.body"
    n="" closes="" branch="chore/orrery-settings"
    if [ "$tracker" = github ]; then
      # Filing needs the type label; a project new to the tracker has none of them.
      "$tracker_sh" -C "$wt" labels-create | sed 's/^/label created: /'
      id="$("$tracker_sh" -C "$wt" file --type chore --title "chore: $what" --body-file "$wt.body")"
      n="${id#\#}"; branch="chore/$n-orrery-settings"; closes="$("$tracker_sh" -C "$wt" closer "$id")"
    fi
    git -C "$wt" branch -m "$draft" "$branch"
    git -C "$wt" commit -q -m "chore: $what${n:+ (#$n)}"
    # A pull request is the code host's, not the tracker's: `gh pr create` only where
    # origin is on GitHub, and spelled as itself, since the audit gate matches it.
    if [ "$(orrery_code_host "$wt")" != github ]; then
      echo "committed on branch $branch in $main. origin is not on GitHub, so the pull request is yours to open from that branch."
      exit 0
    fi
    git -C "$wt" push -q -u origin "$branch"
    (cd "$wt" && gh pr create --base "${base#origin/}" --head "$branch" --title "chore: $what" --body "${closes:-$(cat "$wt.body")}")
    ;;
  *) die "--mode is committed or local" ;;
  esac
  ;;
update)
  in_force || die "no settings in force yet — run prepare, and merge its pull request"
  e="$(entry)"; [ -n "$e" ] || die "orrery is not installed for $main"
  all="$(records)"
  (cd "$main" && claude plugin marketplace update orrery && claude plugin update orrery@orrery --scope "$(jq -r .scope <<<"$e")")
  # An update that changed nothing saves nothing: its record would name the
  # version still installed and push the real previous one out of the two kept.
  if [ "$(jq -c '{version, installPath}' <<<"$(entry)")" = "$(jq -c '{version, installPath}' <<<"$e")" ]; then
    echo "already on $(jq -r .version <<<"$e") — nothing updated, no record saved"; exit 0
  fi
  # A record every update that went through, the newest last; two are kept, so a
  # rollback can go back past an update that followed one already gone wrong.
  mkdir -p "$(dirname "$saved")"; jq -n --indent 2 --argjson r "$all" --argjson e "$e" --arg at "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
    '($r + [{record: $e, at: $at, used: false}])[-2:]' > "$saved.new" && mv "$saved.new" "$saved"
  echo "updated; the record before it is in $saved. Restart this project's sessions, then run /orrery:doctor."
  ;;
rollback)
  [ -f "$saved" ] || die "no saved install record for $main"
  # The newest record not rolled back to yet, so a second rollback goes one further.
  all="$(records)"
  i="$(jq '[to_entries[] | select(.value.used != true) | .key] | last // empty' <<<"$all")"
  [ -n "$i" ] || die "no unused install record for $main — every one has been rolled back to already"
  old="$(jq -c --argjson i "$i" '.[$i].record' <<<"$all")"
  # The record is written back into the plugin registry, so its path has to be
  # the plugin cache's, beside that registry: a record naming anywhere else would
  # install that.
  # Both resolved first, so `cache/../../x` is judged by where it lands.
  [ -d "$(jq -r .installPath <<<"$old")" ] || die "the saved version's files are no longer in the plugin cache"
  case "$(cd "$(jq -r .installPath <<<"$old")" && pwd -P)" in
    "$(cd "$(dirname "$plugins")/cache" 2>/dev/null && pwd -P)/"*) ;;
    *) die "the saved record names a path outside the plugin cache — not restoring it" ;;
  esac
  jq --indent 2 --arg p "$main" --argjson o "$old" \
    '.plugins["orrery@orrery"] |= map(if .projectPath == $p then $o else . end)' "$plugins" > "$plugins.new" \
    && mv "$plugins.new" "$plugins"
  jq --indent 2 --argjson i "$i" '.[$i].used = true' <<<"$all" > "$saved.new" && mv "$saved.new" "$saved"
  echo "back on $(jq -r .version <<<"$old"). Restart this project's sessions."
  ;;
*) usage ;;
esac
