<div align="center">

# Orrery

**A Claude Code plugin built to follow a method for software written by AI agents and directed by people.**

Consensus planning · fan-out execution · mess fixed where it is found ·
rules earned from real incidents · guards you switch on with one line

[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![Version](https://img.shields.io/badge/version-1.1.0-informational.svg)](CHANGELOG.md)
[![Claude Code](https://img.shields.io/badge/Claude%20Code-plugin-8A63D2.svg)](https://claude.com/claude-code)
[![Gates](https://github.com/nyxene/orrery/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/nyxene/orrery/actions/workflows/ci.yml?query=branch%3Amain)

</div>

---

> **Nothing below refuses or asks by default.** Every refusal, stop and
> session-start notice described below — the Bash, Agent and process guards, the
> pull-request gate, the stop before the first compaction, the notices about
> settings and deny rules — happens only in a project whose `.orrery/config.json`
> declares `"guards": "strict"`. Without that line Orrery loads its canon,
> rules, skills and agents and stays out of the way. To try strict mode in one
> shell, set `ORRERY_GUARDS=strict`.

## The problem it is built around

An agent with no memory proposes the same abstraction every session, re-walks
the dead end you hit yesterday, and reports success it never verified. None of
that is fixed by a better prompt. It is fixed by a method that is *executed*:
consent before work starts, evidence before a claim is made, and a rule filed
the moment something breaks — so the next session inherits the lesson instead
of the wall.

Orrery is a tool built to follow such a method. The method itself is
[Orrery Method](https://github.com/nyxene/orrery-method): text for people to
read, which installs nothing. The plugin depends on `jq`, and on GitHub only
where `.orrery/config.json` declares `"tracker": "github"`.

## Install

```bash
/plugin marketplace add nyxene/orrery
/plugin install orrery@orrery
```

`jq` must be on `PATH` before anything fires.

Then spend five minutes on **[install/into-project.md](install/into-project.md)**.
The skills read a handful of facts from your project's `.orrery/config.json` —
your tracker, your labels, your gates — instead of guessing, and that page says
exactly what to declare. Without a tracker, records, handoffs and debt are files
in `.orrery/work/`, kept on your machine and out of git unless you declare
`"records": "committed"`. A library that hard-codes one project's labels is
wrong in every project but one, and wrong silently.

## The fourteen skills

Each one is invoked by name (`/plan`, `/learn`) or proposed by the agent when
its moment arrives.

| | Skill | What it is for |
|---|---|---|
| 🎯 | **`frame`** | Turn a plain request or a wish into a stated goal — researched, restated, every open question asked at once — before any planning starts |
| 🗺️ | **`plan`** | A plan someone else can execute, checked by as many independent agents as the stake earns |
| 🔨 | **`build`** | Execute the plan `plan` ruled across parallel agents, with an independent audit before merge |
| 🔍 | **`review`** | Review a diff you did not write, through the same gate that reviews plans |
| 🩺 | **`diagnose`** | Find the cause, starting from a command that can prove it is gone |
| ✅ | **`verify`** | Turn "should work" into a command that was run and read |
| ✂️ | **`pare`** | Take the smallest solution that actually works |
| 📋 | **`debt`** | File what the owner chose to defer — the default is to fix it in the change that found it |
| 🧭 | **`doctor`** | Check the plugin is actually loaded and current, not just installed |
| 🚪 | **`onboard`** | Bring Orrery into a project, or an older install onto this version — settings drafted, one script to run |
| 📮 | **`feedback`** | Report friction with the tooling itself, sanitized, and only on your word |
| 🤝 | **`handoff`** | Carry the dead ends across a context reset, where they would otherwise evaporate |
| 🎓 | **`learn`** | Turn an incident into a rule, while the cause is still known |
| 🪒 | **`sharpen`** | Improve this plugin's skills and rules from accumulated evidence |

**When two of them seem to fire, the one that names the other is right.** Most
descriptions carry a *not for this — use that* clause, put there by whichever
skill knows where the boundary is. Where neither names the other, take the one
whose description names what you actually asked for rather than the one with the
wider scope: a skill claiming *any change* or *anything* is stating what it
charges, not staking a claim on the work.

## What else is in the box

- **[CANON.md](CANON.md)** — eight non-negotiable rules, loaded into every
  session by hook. Consent before work. Evidence before claims. Surgical
  changes. Root cause, not symptom. They are short because every line is paid
  for in every session of every project.
- **Three agents** — `architect`, `critic`, `auditor`: the checkers of the
  consensus-planning loop, and the independent audit that runs before anything
  is committed. Drafting a plan is not one of them — `plan` writes in the
  session that invoked it, and spends agents only on reading what it wrote.
- **Eleven hooks** — three guards (a Bash guard with a mutation-tested case
  corpus, an agent guard, and a process gate that in strict mode refuses to open a pull
  request — or, with no tracker, a branch's first push — before the work's
  record is written and the latest audit passed), two
  loaders for the canon and for scoped rules, a prompt that catches unfinished
  work before a context reset takes it, a reporter that tells you when your
  project's copy of the deny-list has fallen behind the one shipped here, a
  recorder of which tools were called, on by default and kept on your machine,
  an archiver that keeps a work's records out of git and past its worktree,
  unless your project declares that it commits them, and a progress keeper
  that has every subagent write down what it has finished as it goes, so one
  that dies — no connection, no battery, no tokens — is resumed and not
  restarted, and a snapshot taker that copies your working tree to a store on
  your machine before a command that looks like a delete runs, so what one
  command removed can be put back (see *Recovering what a command deleted*).
- **A deny-list** — 131 deny rules covering system paths, secret files and
  destructive git, additive to your existing settings and safe on any repo.

## Which platforms this holds on

The guards run before every shell call, so what they do — and what they cannot
do — is platform-specific in a way the rest of this page is not.

| Platform | What holds | What proves it |
|---|---|---|
| **macOS** | everything above | the maintainer's pre-commit hook, on the machine this is written on |
| **Linux** | everything above | CI, on every pull request and every push to main |
| **Windows** | **nothing yet — support is planned, see below** | — |
| **anything else** | **nothing — the Bash guard refuses every command and says why** | a probe the guard's mutation pass scores |

The last row is not a polite way of saying "untested". On a platform the guard
does not model, no pattern in it can match — and a guard that finds nothing
looks exactly like a guard that read the command and approved it. So it refuses
instead, names the platform, and says what would have to change. You do not get
a degraded guard; you get a stopped one, at the first command rather than after
the one that mattered. That is the guard where your project declares
`"guards": "strict"`; without that line it refuses nothing on any platform.

### Windows support is planned

It is not built, and this section says so rather than leaving you to find out at
the first command. What stands in the way is specific, which is the reason it is
worth stating as a plan and not as an aspiration:

- The hooks are `.sh` files. Whether they execute at all under the shell Claude
  Code uses on Windows has not been verified either way.
- The deny-list names POSIX paths, so it is inert there — the rules exist and
  match nothing.
- The Bash guard reads one `uname` and knows two answers. A third needs the
  scratchpad root, the delete verbs and the secret-store paths in their Windows
  spellings, and a CI runner to hold them, since a guard proven on one platform
  says nothing about another.

Until that lands the guard, in strict mode, refuses every command on Windows and names the
platform in the refusal. That is deliberate: a stopped guard is legible, a
silent one is not.

If you want this, say so through the friction form linked below — what a
consumer actually runs there decides which of the three bullets gets done first.

Everything else in the plugin — the canon, the rules, the skills, the agents —
is text loaded into a session and is not platform-specific.

## What makes the rules different

Almost every rule in **[rules/](rules/)** exists because something actually went
wrong, and each carries the evidence it was earned from — not general advice
that reads well and loses every argument it enters.

The exception is marked rather than hidden. A handful were set as policy before
they bit, about a harm nobody wants to meet even once — licensing, third-party
content, spending your money without asking. Those carry `evidence:` naming the
risk instead of an incident, and they are held to a higher bar for it: an earned
rule wins an argument on what it cost, a declared one only on the risk it names.

```yaml
rule: nothing goes outward without its own command — approving the mechanism is not it
scope: process
canon: 1
evidence: "a deploy went live off a mechanism approval that was never a publish
  command; the unreleased draft was publicly reachable until an urgent takedown"
```

They load by scope: a rule tagged `git` arrives when a session touches git, and
stays out of the way otherwise. Your own incidents land in your repository's
`.claude/rules/` via `learn` and load with exactly the same weight as these.

## Recovering what a command deleted

Before a Bash command that looks like a delete runs, a hook copies your working
tree. It refuses nothing, asks nothing and prints nothing when it works.

**When it fires.** The command contains one of `rm`, `rmdir`, `unlink`, `shred`,
`trash`, `mv`, `clean`, `prune`, `purge`, `-delete` or `--delete` as a word, or
`git` together with `reset`, `checkout`, `restore`, `switch` or `stash`. Any
other command starts nothing and pays nothing. When in doubt it fires: a
snapshot taken for a harmless `mv` costs a fraction of a second.

**What is copied, and where.** The working tree of the git repository the command
runs in: tracked files as they are on disk, and untracked files that nothing
ignores. The copy goes to one store for the machine, `~/.claude/orrery/snapshots.git`
(directory mode 700; set `ORRERY_SNAPSHOT_DIR` to use another parent directory).
It lives outside the project, so it survives the project's directory, and its
`.git`, being removed. Untracked files are copied too, so whatever sits in your
tree unignored ends up under `~/.claude/orrery`. Names that look like secrets
are left out: `.env`, `.env.*`, `.envrc`, `*.pem`, `*.key`, `*.p12`, `*.pfx`,
`*.jks`, `*.keystore`, `.netrc`, `.npmrc`, `.git-credentials`, `credentials.json`,
`id_rsa`, `id_ecdsa`, `id_ed25519`. The newest 50 snapshots of each tree are
kept; a tree whose directory is gone and whose newest snapshot is over 30 days
old is dropped. A tree identical to its newest snapshot adds nothing.

**It never holds up your command for long.** The first snapshot of a large tree
takes seconds; later ones about a quarter of a second on a tree of two thousand
files. The hook gives up after 10
seconds. If a snapshot was cut off or failed, it says so once in a session. After
three cut-offs in a row it stops trying for that tree until the next session. The
usual cause is a large untracked file that nothing ignores: ignore it.

**What is not covered.** These are limits, not bugs to be closed:

- A delete whose verb the command text hides: `$(echo rm)`, a script or program
  that deletes, `python -c`.
- Files your `.gitignore` or a global ignore file excludes, including
  `node_modules/` and build output.
- Commits that were never pushed and stashes, when `.git` goes with the tree.
- Other worktrees (`git worktree remove`) and nested repositories.
- A directory that is not a git repository.
- A command run outside the sandbox that also removes `~/.claude/orrery`.
- A tree with an untracked file too large to copy in 10 seconds.
- File modes other than the executable bit; git keeps nothing else.
- A repository that encrypts through a git filter: its files are copied as they
  are on disk, in clear.
- Overwrites that are not deletes: `>` redirection, `cp` over a file, `sed -i`.

**See what exists.** `hooks/snapshot.sh` is in the plugin; run it by its full path.

```bash
hooks/snapshot.sh list
```

Run inside a project, it shows that tree's snapshots, newest first: id, age,
number of files, and how many of them differ from the tree now. Run in a
directory that is not a tree with snapshots, it shows every tree in the store by
the path it had. That is how you find a tree whose directory is gone.

**Put back a deleted file.** Restore writes the files that are missing and
touches nothing that exists:

```bash
hooks/snapshot.sh restore <id> -- src/notes.md
```

Without `-- <path>` it restores every missing file. Add `--to <dir>` to write
somewhere else, for example `--to /tmp/recovered`. Restore prints how many files
it wrote, how many it skipped because they exist, and how many it skipped
because something of another kind now stands there (a directory where the
snapshot had a file), and names those.

**Get back a file that `git checkout` overwrote.** `git reset`, `checkout` and
`restore` leave the files in place with older contents, so nothing is missing.
Name the file and say you want it replaced:

```bash
hooks/snapshot.sh restore <id> --overwrite -- src/app.js
```

`--overwrite` first takes a snapshot of the tree as it is now, so the version it
replaces can itself be restored. If that snapshot cannot be written it writes
nothing and tells you to run the command in a terminal. It replaces a file only
with a file, never removes a directory, never writes through a symbolic link and
never deletes anything. The Bash tool of a sandboxed session cannot write under
`~/.claude`: a plain restore works there, `--overwrite` needs a terminal.

**Switch it off.** `"snapshots": false` in `.orrery/config.json`. The default is
on. Because untracked files are copied outside the project, this is the line to
set where that is not acceptable.

## Privacy

Everything runs locally. Nothing about you or your code is transmitted, and
nothing is written outside your repository on its own — except the snapshot
store described above, `~/.claude/orrery`, which is on your disk. **No hook makes a network
call** — the things that run automatically, before every tool call, never leave
your machine.

Some skills reach GitHub, and only when you run them. Nothing goes anywhere
but GitHub, and nothing is sent to this project.

- **Your own `gh` login is used in exactly two cases: the project declares
  `"tracker": "github"`, or its `origin` is on GitHub.** With the tracker
  declared, `onboard` and `debt` file their issues and `sharpen`'s claims check
  reads your label list through `hooks/tracker.sh` into `gh issue` and
  `gh label`, and in strict mode the pull-request gate fires on `gh pr create`.
  With a GitHub origin, `onboard` reads the repository's rulesets and opens its
  pull request, `review` reads a pull request
  with `gh pr diff` and `gh pr view`, and `handoff` lists pull requests. With
  neither — `"tracker": "none"` and an origin elsewhere — none of these
  calls `gh`; the tracker is a file register in the project. `learn` files to
  an incident inbox repository only if your project declares one. These are the
  work you asked for, written where you keep your work.
- **`doctor`**, one request: this plugin's own current commit, to tell you
  whether your installed copy has drifted from the marketplace source.
- **`feedback`** sends nothing: it hands you a prefilled link to this
  project's tracker, and you decide whether to open it.

One feature writes about your usage: a hook records which tools were called —
never a command, a prompt, a path or a name, and never anywhere but your own
disk, in `.orrery/local/`, which git ignores. It is on by default, because the
audit gate (before a pull request, or a first push without a tracker) reads it; `"callLog": false` in
`.orrery/config.json` switches both off. See
[install/into-project.md](install/into-project.md).

The lessons `learn` records are yours and stay in your repo. Sharing anything
with this project — an issue, a PR, feedback — is voluntary, explicit, and shown
to you before it happens.

## Contributing

Read **[CONTRIBUTING.md](CONTRIBUTING.md)** first: nothing is developed in this
repository, and knowing that up front saves you a rewrite. The most valuable
thing you can send is a **friction report** — a guard that refused something
reasonable, a skill that fired wrongly, a rule whose advice was wrong in your
context. There is [a form for it](../../issues/new?template=friction.yml).

Security problems go through **[SECURITY.md](SECURITY.md)**, never a public
issue: this plugin installs hooks that run before every shell call, so a defect
in one changes what an agent may do on your machine.

## Status

Pre-1.0. Skill names and layout may still move between releases; the
[CHANGELOG](CHANGELOG.md) says what changed and the version in
`.claude-plugin/plugin.json` is what decides whether your install is stale.

Releases are immutable from 0.30.4 on: once published, a release's tag and
files cannot change, and GitHub signs an attestation for it. To check that a
release is the one GitHub recorded when it was published (needs a recent
GitHub CLI):

```bash
gh release verify v0.30.4 -R nyxene/orrery
```

---

<div align="center">

Version 1.1.0 · Canon, fourteen skills, three agents, 23 rules, eleven hooks

[MIT](LICENSE) © Evgeniy Kovrov

</div>
