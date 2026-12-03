#!/usr/bin/env bash
# Tests hooks/canon-loader.sh against its contract.
#
# This hook fires at every session start and its failure mode is silence: a
# session that never received the canon looks exactly like a session that did,
# from the inside. Nothing else in the repository would notice, which is why the
# cases below assert on what reaches the harness rather than on an exit code.
#
# The emission is JSON built by jq. Malformed JSON is dropped by the harness
# without a message, so "valid JSON carrying the file's own bytes" is the
# property, not "something was printed".
set -uo pipefail
# This suite proves what the hook does where a project asked for the strict mode;
# what it does with no setting is `hooks/guards-mode.test.sh`.
export ORRERY_GUARDS=strict

here="$(cd "$(dirname "$0")" && pwd -P)"
hook="$here/canon-loader.sh"

pass=0 fail=0
ok()  { pass=$((pass + 1)); printf '\033[32m✓\033[0m %s\n' "$1"; }
bad() { fail=$((fail + 1)); printf '\033[31m✗\033[0m %s — %s\n' "$1" "$2"; }

tmp="$(mktemp -d "${TMPDIR:-/tmp}/canon-loader-test.XXXXXX")"
# A PATH carrying no jq, for the branch that has to speak up rather than exit
# 127 into silence. It carries everything else the hook reaches before it gives
# up: a shadow missing `dirname` too kills the script under `set -e` one line
# earlier, and the case then passes or fails for the wrong reason. Only jq is
# plausibly absent on a real machine — coreutils are not.
fakebin="$tmp/nojq"
mkdir -p "$fakebin"
for c in cat bash dirname; do ln -s "$(command -v "$c")" "$fakebin/$c"; done
trap 'rm -rf "$tmp"' EXIT

run() { # $1 = plugin root, empty for unset — prints what the harness would read
  if [ -n "$1" ]; then CLAUDE_PLUGIN_ROOT="$1" bash "$hook" </dev/null 2>/dev/null
  else env -u CLAUDE_PLUGIN_ROOT bash "$hook" </dev/null 2>/dev/null; fi
}

context() { jq -r '.hookSpecificOutput.additionalContext // empty' 2>/dev/null <<<"$1"; }

# --- a canon that exists reaches the session, intact ------------------------
root="$tmp/root"; mkdir -p "$root"
marker='CANON FIXTURE MARKER'
printf '%s\n' "$marker" > "$root/CANON.md"
out="$(run "$root")"
if ! jq -e . >/dev/null 2>&1 <<<"$out"; then
  bad "a canon that exists is emitted" "output is not valid JSON: $out"
elif [ "$(jq -r '.hookSpecificOutput.hookEventName' <<<"$out")" != "SessionStart" ]; then
  bad "a canon that exists is emitted" "wrong hookEventName"
elif ! grep -qF "$marker" <<<"$(context "$out")"; then
  bad "a canon that exists is emitted" "the file's text is not in additionalContext"
else
  ok "a canon that exists is emitted as SessionStart context"
fi

# --- and the harness is told what it is reading -----------------------------
# The bare file would be a wall of text with no standing. The framing sentence is
# what makes it binding rather than informational, and it is one string away from
# being dropped by an edit that only meant to change the file.
if grep -q 'non-negotiable core' <<<"$(context "$out")"; then
  ok "the canon arrives framed as binding, not as a document"
else
  bad "the canon arrives framed as binding" "the framing sentence is gone"
fi

# --- a canon file that would break naive quoting -----------------------------
# Built with printf rather than a heredoc so the case is legible: a quote, a
# backslash and a newline are exactly what turns hand-rolled JSON into output the
# harness silently discards.
printf 'a "quoted" line\\\\ and a backslash\nsecond line\n' > "$root/CANON.md"
out="$(run "$root")"
if ! jq -e . >/dev/null 2>&1 <<<"$out"; then
  bad "quotes and backslashes survive" "output is not valid JSON"
elif ! grep -qF 'a "quoted" line' <<<"$(context "$out")"; then
  bad "quotes and backslashes survive" "the line came back changed"
else
  ok "quotes, backslashes and newlines survive the emission"
fi

# --- no canon is said, not swallowed -----------------------------------------
# CANON.md ships with the plugin, so a root without one is a broken install or a
# wrong root — and a session started without the canon looks, from inside,
# exactly like one started with it. This case used to pin that silence.
# The path goes through jq, so a quote in it cannot break the payload.
empty="$tmp/em\"pty"; mkdir -p "$empty"
out="$(run "$empty")"; rc=$?
if ! jq -e . >/dev/null 2>&1 <<<"$out"; then
  bad "a root with no CANON.md is announced" "output is not valid JSON: $out"
elif ! grep -q 'WARNING' <<<"$(context "$out")"; then
  bad "a root with no CANON.md is announced" "no WARNING in additionalContext: $out"
elif ! grep -qF "$empty/CANON.md" <<<"$(context "$out")"; then
  bad "a root with no CANON.md is announced" "the path looked at is not named: $out"
elif [ "$rc" -ne 0 ]; then
  bad "a root with no CANON.md is announced" "exit $rc — a loader cannot deny"
else
  ok "a root with no CANON.md is announced with its path, in valid JSON, exit 0"
fi

# --- an unset root falls back to the hook's own directory -------------------
# That fallback is what makes this repository work at all: the plugin lives here
# as a checkout, so CLAUDE_PLUGIN_ROOT is not set and the loader has to find its
# own canon. It is one expansion, and nothing else would report its loss.
out="$(run "")"
if grep -qF "$(head -1 "$here/../CANON.md")" <<<"$(context "$out")"; then
  ok "an unset CLAUDE_PLUGIN_ROOT falls back to the checkout's own canon"
else
  bad "an unset CLAUDE_PLUGIN_ROOT falls back to the checkout's own canon" \
      "the repository's CANON.md did not come through"
fi

# --- without jq it says so, rather than exiting 127 into silence ------------
out="$(printf '' | PATH="$fakebin" "$fakebin/bash" "$hook" 2>/dev/null)"
if grep -q 'WARNING' <<<"$out" && jq -e . >/dev/null 2>&1 <<<"$out"; then
  ok "no jq is announced, in valid JSON, instead of failing silently"
else
  bad "no jq is announced" "expected a WARNING payload, got: $out"
fi

# --- this loader carries this plugin's canon and no other -------------------
# The written method is text and is not loaded into a session. A canon found
# under method/ here would mean a second copy of it in this repository — the
# drift SHIPLIST exists to make impossible — so it is not read, and this case is
# what would notice if that changed.
foreign="$tmp/foreign"; mkdir -p "$foreign/method"
printf 'CONDUCT FIXTURE MARKER\n'   > "$foreign/CANON.md"
printf 'STRUCTURE FIXTURE MARKER\n' > "$foreign/method/CANON.md"
out="$(run "$foreign")"
if grep -qF 'STRUCTURE FIXTURE MARKER' <<<"$(context "$out")"; then
  bad "no second canon is read from this plugin's tree" \
      "a canon under method/ reached the session — the corpus is a dependency, not a copy"
elif grep -qF 'CONDUCT FIXTURE MARKER' <<<"$(context "$out")"; then
  ok "only this plugin's own canon is emitted"
else
  bad "only this plugin's own canon is emitted" "the conduct canon did not come through: $out"
fi

# --- the event is echoed, never assumed --------------------------------------
# SessionStart context does not reach a subagent, so this hook also runs on
# SubagentStart. An output labelled with the wrong event is the silent drop this
# file exists to prevent.
feed() { # $1 = event, $2 = cwd — the payload the harness would send
  printf '{"hook_event_name":"%s","cwd":"%s"}' "$1" "$2" > "$tmp/payload.json"
  env -u CLAUDE_PLUGIN_ROOT bash "$hook" < "$tmp/payload.json" 2>/dev/null
}
while IFS='=' read -r _var _; do unset "$_var"; done < <(env | grep '^GIT_')
repo="$tmp/repo"; mkdir -p "$repo"
git -C "$repo" init -q -b main
git -C "$repo" config user.email t@example.invalid; git -C "$repo" config user.name t
out="$(feed SubagentStart "$repo")"
if [ "$(jq -r '.hookSpecificOutput.hookEventName' <<<"$out" 2>/dev/null)" = SubagentStart ] \
   && grep -q 'non-negotiable core' <<<"$(context "$out")"; then
  ok "a SubagentStart payload gets the canon, labelled SubagentStart"
else
  bad "a SubagentStart payload gets the canon, labelled SubagentStart" "$out"
fi

# --- the project's declarations follow the canon -----------------------------
mkdir -p "$repo/.orrery"
printf '{"qualityGates":"make test","tracker":"github"}' > "$repo/.orrery/config.json"
ctx="$(context "$(feed SubagentStart "$repo")")"
if [ "$(grep -- '^- ' <<<"$ctx")" = "$(printf -- '- qualityGates: make test\n- tracker: github')" ]; then
  ok "declarations in .orrery/config.json reach the context, one line each, as declared"
else
  bad "declarations in .orrery/config.json reach the context, one line each, as declared" "$ctx"
fi
# The block is paid at every session start and every subagent start, so its
# header is held short and the local file is named only where a key came from it.
hdr="$(grep -B1 -m1 -- '^- ' <<<"$ctx" | head -1)"
if [ -n "$hdr" ] && [ "$(printf '%s' "$hdr" | wc -c)" -le 40 ]; then ok "the settings header is at most 40 bytes"
else bad "the settings header is at most 40 bytes" "$(printf '%s' "$hdr" | wc -c) bytes: $hdr"; fi
if grep -q 'local/config.json' <<<"$ctx"; then bad "with no key from the local file, that file is not mentioned" "$ctx"
else ok "with no key from the local file, that file is not mentioned"; fi
# A retired key stays read where code reads it (debtLabels, by tracker.sh in
# legacy mode), but a session acts on none, so none is printed into its context.
printf '{"planDirectory":"docs/p/","debtLabels":{"type":"type/debt"},"debtPool":["a"],"areas":["a","b","c","d","e","f","g","h"]}' > "$repo/.orrery/config.json"
ctx="$(context "$(feed SessionStart "$repo")")"
if ! grep -Eq -- '^- (planDirectory|debtLabels|debtPool):' <<<"$ctx" && ! grep -q 'retired' <<<"$ctx" \
   && grep -qxF -- '- areas: ["a","b","c","d","e","f","g","h"]' <<<"$ctx" && ! grep -q 'WARNING.*"areas"' <<<"$ctx"; then
  ok "planDirectory, debtLabels and debtPool are not printed, areas beside them is; eight areas pass"
else bad "planDirectory, debtLabels and debtPool are not printed, areas beside them is; eight areas pass" "$ctx"; fi
# The one exception: with no areas, tracker.sh is served from debtLabels, so that line is in effect.
printf '{"planDirectory":"docs/p/","debtLabels":{"type":"type/debt"},"debtPool":["a"]}' > "$repo/.orrery/config.json"
ctx="$(context "$(feed SessionStart "$repo")")"
if [ "$(grep -- '^- ' <<<"$ctx")" = '- debtLabels: {"type":"type/debt"} (legacy: serves as areas until areas is declared)' ]; then
  ok "a project still served from debtLabels sees that line, marked legacy, and no other retired key"
else bad "a project still served from debtLabels sees that line, marked legacy, and no other retired key" "$(grep -- '^- ' <<<"$ctx")"; fi
mkdir -p "$repo/.orrery/local"; printf '{"debtPool":["a"]}' > "$repo/.orrery/config.json"; printf '{"planDirectory":"p/"}' > "$repo/.orrery/local/config.json"
ctx="$(context "$(feed SessionStart "$repo")")"
if ! grep -q -- '^- \|local/config.json' <<<"$ctx" && grep -q 'non-negotiable core' <<<"$ctx"; then ok "retired keys alone print no settings block, and a retired local key names no local file"
else bad "retired keys alone print no settings block, and a retired local key names no local file" "$ctx"; fi; rm "$repo/.orrery/local/config.json"
printf '{"areas":["a","b","c","d","e","f","g","h","i"]}' > "$repo/.orrery/config.json"
if grep -qxF 'WARNING: "areas" declares 9 values; the method allows at most eight, since a longer axis stops sorting anything. Tell the owner; only they write that file.' <<<"$(context "$(feed SessionStart "$repo")")"; then
  ok "more than eight areas is warned at session start"
else bad "more than eight areas is warned at session start" "no warning"; fi

# --- a GitHub project with no config is told, once per session --------------
rm -f "$repo/.orrery/config.json"
git -C "$repo" remote add origin https://github.com/example/example.git
if grep -qxF 'WARNING: this project is on GitHub and has no .orrery/config.json, so Orrery runs as if no tracker were configured. Tell the owner; only they write that file.' <<<"$(context "$(feed SessionStart "$repo")")"; then
  ok "a GitHub project with no config is warned at session start"
else
  bad "a GitHub project with no config is warned at session start" "no warning"
fi
if grep -q 'WARNING' <<<"$(context "$(feed SubagentStart "$repo")")"; then
  bad "the warning is not repeated in every subagent" "SubagentStart carried it"
else
  ok "the warning is not repeated in every subagent"
fi
printf '{"tracker":"gitlab"}' > "$repo/.orrery/config.json"; ctx="$(context "$(feed SessionStart "$repo")")"
if grep -qF -- '- tracker: none' <<<"$ctx" && grep -qF 'WARNING: .orrery/config.json declares tracker "gitlab"' <<<"$ctx"; then ok "an unknown tracker reaches the context as none, warned by name"
else bad "an unknown tracker reaches the context as none, warned by name" "$ctx"; fi
rm "$repo/.orrery/config.json"; mkdir -p "$repo/.orrery/local"; printf '{"tracker":"gitlab"}' > "$repo/.orrery/local/config.json"
if grep -qF "WARNING: this machine's .orrery/local/config.json declares tracker \"gitlab\"" <<<"$(context "$(feed SessionStart "$repo")")"; then ok "an unknown tracker from the local file names the local file"
else bad "an unknown tracker from the local file names the local file" "no local warning"; fi; rm "$repo/.orrery/local/config.json"
git -C "$repo" remote set-url origin git@gitlab.com:x/y.git; printf '{"tracker":"github"}' > "$repo/.orrery/config.json"
if grep -q 'WARNING.*origin is not on GitHub' <<<"$(context "$(feed SessionStart "$repo")")"; then ok "a GitHub tracker with no GitHub origin is warned"
else bad "a GitHub tracker with no GitHub origin is warned" "no warning"; fi
printf '{"records":"commited"}' > "$repo/.orrery/config.json"
if grep -q 'WARNING: "records" is set to commited, which is neither .* kept on this machine' <<<"$(context "$(feed SessionStart "$repo")")"; then ok "a records value that is neither word is said, with what it is read as"
else bad "a records value that is neither word is said, with what it is read as" "no warning"; fi
printf '{"records":"local"}' > "$repo/.orrery/config.json"
if grep -q 'WARNING' <<<"$(context "$(feed SessionStart "$repo")")"; then bad "a known records value is not warned about" "warned"; else ok "a known records value is not warned about"; fi
# An unknown guards value says what the guards are, not what the typo suggests:
# this suite's ORRERY_GUARDS=strict keeps them strict whatever the file holds.
printf '{"guards":"strct"}' > "$repo/.orrery/config.json"
ctx="$(context "$(feed SessionStart "$repo")")"
if grep -q 'WARNING: "guards" is set to strct, .* the guards are strict all the same' <<<"$ctx" && ! grep -q 'the guards are off' <<<"$ctx"; then ok "an unknown guards value under a strict session says the guards are strict"
else bad "an unknown guards value under a strict session says the guards are strict" "$(grep 'guards' <<<"$ctx")"; fi
if grep -q 'WARNING: "guards" is set to strct, .* the guards are off\.' <<<"$(context "$(ORRERY_GUARDS=off feed SessionStart "$repo")")"; then ok "an unknown guards value with nothing strict says the guards are off"
else bad "an unknown guards value with nothing strict says the guards are off" "no such warning"; fi
printf '{"records":"local"}' > "$repo/.orrery/config.json"

# --- a malformed config is said, and does not stop the canon -----------------
printf 'not json' > "$repo/.orrery/config.json"
out="$(feed SessionStart "$repo")"
if grep -q 'not a valid JSON object' <<<"$(context "$out")" && grep -q 'non-negotiable core' <<<"$(context "$out")"; then
  ok "a malformed config is warned about and the canon still loads"
else
  bad "a malformed config is warned about and the canon still loads" "$out"
fi

# --- this machine's local file: marked for the model, gate keys told the person
mkdir -p "$repo/.orrery/local"
printf '{"qualityGates":"p/"}' > "$repo/.orrery/config.json"
printf '{"callLog":false,"outputLanguage":"Russian"}' > "$repo/.orrery/local/config.json"
out="$(feed SessionStart "$repo")"; ctx="$(context "$out")"
if grep -qF -- '- callLog: false (local)' <<<"$ctx" && grep -qF -- '- qualityGates: p/' <<<"$ctx" \
   && ! grep -qF -- 'p/ (local)' <<<"$ctx"; then
  ok "a key from the local file is marked (local), a committed one is not"
else
  bad "a key from the local file is marked (local), a committed one is not" "$ctx"
fi
if grep -qF "this machine's .orrery/local/config.json" <<<"$ctx"; then ok "a key from the local file brings the sentence naming that file"
else bad "a key from the local file brings the sentence naming that file" "$ctx"; fi
if jq -e '(.systemMessage == "Orrery: this machine'"'"'s .orrery/local/config.json sets callLog=false — outside review; edit or delete that file to change it.") and (.hookSpecificOutput.additionalContext | test("non-negotiable"))' <<<"$out" >/dev/null 2>&1; then
  ok "a local gate key reaches the person, beside the canon, and only gate keys do"
else
  bad "a local gate key reaches the person, beside the canon, and only gate keys do" "$out"
fi
printf '{"qualityGates":"p/","callLog":true}' > "$repo/.orrery/config.json"
if jq -e 'has("systemMessage") | not' <<<"$(feed SessionStart "$repo")" >/dev/null 2>&1; then
  ok "a gate key the committed file declares is not told as local"
else
  bad "a gate key the committed file declares is not told as local" "systemMessage present"
fi
printf '{"records":"local","guards":"strict"}' > "$repo/.orrery/local/config.json"
if jq -e '(.systemMessage | test("records=\"local\"")) and (.systemMessage | test("guards") | not)' <<<"$(feed SessionStart "$repo")" >/dev/null 2>&1; then
  ok "a local-only records value, which moves the record gate, reaches the person; a local guards value does not"
else
  bad "a local-only records value, which moves the record gate, reaches the person; a local guards value does not" "$(feed SessionStart "$repo" | jq -c .systemMessage)"
fi
printf '{"tracker":"github"}' > "$repo/.orrery/local/config.json"
if jq -e 'has("systemMessage") | not' <<<"$(feed SubagentStart "$repo")" >/dev/null 2>&1; then
  ok "the person is told once per session, not once per subagent"
else
  bad "the person is told once per session, not once per subagent" "SubagentStart carried it"
fi
printf 'nope' > "$repo/.orrery/local/config.json"
if grep -q "local/config.json is not a valid JSON object" <<<"$(context "$(feed SessionStart "$repo")")"; then
  ok "a malformed local file is named as the local one"
else
  bad "a malformed local file is named as the local one" "no warning"
fi
rm -rf "$repo/.orrery/local" "$repo/.orrery/config.json"

# --- outside a repository the canon still arrives ----------------------------
# A project that is not a git repository, a payload cwd that no longer exists:
# the config lookup finds nothing, and that must mean defaults, not an exit.
for d in "$tmp" /nonexistent/dir; do
  out="$(feed SessionStart "$d")"
  if grep -q 'non-negotiable core' <<<"$(context "$out")"; then
    ok "the canon arrives with cwd $d"
  else
    bad "the canon arrives with cwd $d" "got: $out"
  fi
done

# --- the two fallback paths label the event too ------------------------------
printf '{"hook_event_name":"SubagentStart"}' > "$tmp/sub.json"
out="$(PATH="$fakebin" "$fakebin/bash" "$hook" < "$tmp/sub.json" 2>/dev/null)"
if [ "$(jq -r '.hookSpecificOutput.hookEventName' <<<"$out" 2>/dev/null)" = SubagentStart ]; then
  ok "without jq a SubagentStart payload is still labelled SubagentStart"
else
  bad "without jq a SubagentStart payload is still labelled SubagentStart" "$out"
fi
out="$(CLAUDE_PLUGIN_ROOT="$empty" bash "$hook" < "$tmp/sub.json" 2>/dev/null)"
if [ "$(jq -r '.hookSpecificOutput.hookEventName' <<<"$out" 2>/dev/null)" = SubagentStart ]; then
  ok "with no canon a SubagentStart payload is still labelled SubagentStart"
else
  bad "with no canon a SubagentStart payload is still labelled SubagentStart" "$out"
fi

printf '\n%s cases, %s passing, %s failing\n' "$((pass + fail))" "$pass" "$fail"
[ "$fail" -eq 0 ]
