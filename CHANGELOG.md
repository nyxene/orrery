# Changelog

Every release of Orrery is recorded here, newest first. The version is the
`version` field in `.claude-plugin/plugin.json`: Claude Code decides an
installed plugin has an update from that number and nothing else, so a change
without a bump reaches nobody.

<!-- Assembled by tools/changelog.sh from changelog/<version>.md. Do not edit
     this file: one release is one file there, and that file is also the body
     of its GitHub release page. -->

## 1.1.0

**Minor.** Before a command that can delete files runs, Orrery now takes a
snapshot of the working tree, so that what one command destroys can be brought
back. It is on in every install, refuses nothing and asks nothing, and writes to
one store under `~/.claude/orrery` — outside your repository. One line in
`.orrery/config.json` turns it off:

```json
{ "snapshots": false }
```

A tool call waits on Orrery's hooks less than half as long as it did. And in a
project that declares `"guards": "strict"`, behaviour you can observe
changes in both directions: a plainly written delete in temp space now passes,
several deletes that slipped through are now refused, and a settings file the
guards cannot read is read as strict.

### Recovering what a command deleted

- `hooks/snapshot.sh` is an eleventh hook, run before every Bash command. A
  command that is not delete-shaped starts no program. Before one that is —
  `rm`, `rmdir`, `unlink`, `shred`, `trash`, `mv`, `clean`, `prune`, `purge`,
  `-delete`, `--delete`, or `git` with `reset`, `checkout`, `restore`, `switch`
  or `stash` — it copies the working tree the command runs in into one bare
  repository for the machine, `~/.claude/orrery/snapshots.git`.
- A snapshot holds tracked files as they are on disk, and untracked files
  nothing ignores. It never holds an ignored file or a secret-shaped name:
  `.env` files, keys, credential files — the names the shipped deny-list
  refuses to read.
- `hooks/snapshot.sh list [dir]` shows a tree's snapshots.
  `hooks/snapshot.sh restore <id> [--to <dir>] [-- <path>...]` writes back the
  files that are missing. It replaces a file only under `--overwrite`, and only
  after a snapshot of what it replaces; it never deletes and never writes
  through a link. A tree removed together with its `.git` comes back byte for
  byte.
- It never holds a command up for long. Once a tree has its first snapshot, a
  delete-shaped command waits about a quarter of a second on a tree of two
  thousand files; the first snapshot takes seconds. The hook gives up after ten
  seconds and lets the command run, and says so once in a session.
- The newest fifty snapshots of a tree are kept. A tree whose directory is gone
  and whose newest snapshot is over thirty days old is dropped.
- Not covered, and said so in the README: a delete the command's text hides — a
  script or a program that deletes — ignored files, and a directory that is not
  a git repository. It is a net under an honest mistake, not a guard, and it
  works the same whatever `guards` says.

### Faster hooks

Every decision is the same as before. Old and new were compared, verdict and
refusal text: the Bash guard on its corpus and on 85,000 commands from real
sessions, the process guard on its corpus and on 32,000. None differ.

- The Bash guard decides with three programs a call where it started 44 to
  127: about 30 ms a command on a Mac, where it took 80 to 325.
- The process guard decides with three to five programs where it started 23 to
  31: 24 to 29 ms for a call that gates nothing, where it took 83 to 123. The
  Agent guard reads its input with one program.
- The call log starts five programs a call where it started fourteen: about
  58 ms before and after every tool call, where it took 130.
- The rules loader takes 21 ms before a tool call where it took 32, and 57 on
  an edit that enters a scope where it took 98.
- In strict mode, a delete naming thousands of paths is decided in linear time.
  Eight thousand paths take a second or two; before, the guard ran past its
  hook's time limit and Claude Code ran the command undecided.

### Guards, in a strict project

What now passes:

- A plainly written delete that stays in temp space — `/tmp`, the per-user temp
  folder, or a variable the same command proved points there — where only the
  session scratchpad passed before. "Plainly written" is narrow on purpose:
  every statement naming a delete starts with its verb and holds only flags and
  plain paths, about sixty of them at most. Any other command, a longer list
  among them, is decided by the old rule.
- The body of a quoted heredoc is data unless a shell reads it. A script written
  with `cat > file <<'EOF'` is no longer refused for the delete words inside it,
  and Python handed to `python3 <<'EOF'` is read by its own words — as long as
  it names no `rm` or `shred` anywhere, even inside a string; code that does is
  judged as before.
- Replayed over the delete refusals of three months of real sessions, about
  half of the false ones are gone, and no command is newly allowed that deletes
  outside temp space.

What is now refused, and passed before:

- a heredoc piped into a shell, or followed by a delete on the same line
  (`cat <<EOF | sh`, `cat <<EOF; rm …`);
- a delete behind a leading redirect (`>/dev/null rm -rf ~/dev`,
  `>| log rmdir …`), behind `noglob` or `nocorrect`, or behind a capital
  assignment;
- a delete behind a wrapper that changes folder — `env -C <dir>`, `--chdir`,
  `sudo -D`, spaced or glued to the flag;
- a target beside one in the session scratchpad that the guard took for a
  duration or a wrapper word and never judged (`rmdir <scratchpad>/x ..`,
  `rmdir <scratchpad>/x env`);
- Ruby's `rm_rf`, and `eval` or `sh -c` whose code a substitution builds;
- a command that makes a link — `ln`, `link`, `cp -s`, `install -l` — gets no
  temp-space allowance, and links are followed as the kernel follows them;
- a very long list of words naming a secret in one command — thousands of
  them — could lose its hit and pass.

Settings:

- Where `.orrery/config.json` exists and cannot be read — no permission to read
  it, or neither `jq` nor `grep` to read it with — the project is strict. The
  same holds for this machine's `.orrery/local/config.json` and for a `.orrery`
  folder that cannot be searched. A file that is absent changes nothing, and
  one that can be read is read as before.
- The process guard refuses `chmod`, `chown`, `chgrp`, `chflags`, `setfacl` and
  `xattr -w`/`-c` aimed at `.orrery`, its settings file, or `.orrery/local` and
  what it holds, as it already refused a write there. A permission change
  anywhere else passes.
- A guard whose scan of the command comes back empty refuses the command. It
  passed before, unread.

### Smaller

- `doctor` asks git and jq once where it asked per check.
- The product's claims checker, which the pre-commit hook runs, takes 0.6 s
  where it took 1.3, and reads what it skipped: a file holding a NUL byte, and
  a line that is not UTF-8.
- For contributors: `tests/lib/kit.sh` ships, the kit the suites stand on. The
  process guard's mutation pass runs only when what it pins is in the change,
  as the Bash guard's does; the pre-commit hook, CI, CONTRIBUTING and the pull
  request template name the files. `hooks/snapshot.test.sh` is a gate.

### Upgrade

Nothing to change in a project that installs the plugin. Restart running
sessions after updating. The snapshot store appears under `~/.claude/orrery` at
the first delete-shaped command; add `"snapshots": false` to
`.orrery/config.json` if you do not want it.

A project that wires the hooks by hand adds the new `hooks/snapshot.sh` entry
from `hooks/hooks.json`.

A strict project whose settings file had become unreadable was running quiet
without saying so. It is strict again after this update.

### Going back

Pin 1.0.0. Nothing writes the store then; `~/.claude/orrery/snapshots.git` is an
ordinary bare git repository and can be read with git or removed by hand.

## 1.0.0

**Major — 1.0.** The first stable release. Behaviour you can observe changes
in both directions, and one of them needs a line from you if you relied on it:
Orrery no longer refuses or asks anything unless the project asks for it.
Until now every install denied deletes, pull requests without an audit,
some agent spawns and edits to its own settings, stopped the first compaction
of each session, and printed notices at every session start. All of that is now
off by default. One line in `.orrery/config.json` brings it back:

```json
{ "guards": "strict" }
```

A project that relied on the refusals must add that line after updating.

A work's records — its item, record and handoff under `.orrery/work/` — now stay
on your machine, outside git, by default. A project that wants them in git
declares it; one that already tracks files under `.orrery/work/` keeps
committing them with nothing to declare:

```json
{ "records": "committed" }
```

And no task owes a quota of debt any more: what is found is fixed in the change
that found it, and a debt item is filed only on the owner's word.

### Canon

- The canon says the same laws in fewer bytes. It was 6,390 bytes in 0.35.0 and
  is 5,154 now. Every session and every subagent start pays that text, so each
  pays 1,236 bytes less than before the update. All eight sections keep their
  numbers and titles and no law is dropped or softened. What went is the note to
  whoever maintains the file, the sentences that restated a law beside it, and
  connective prose, mostly in §7 and §8.
- The list of skills and agents Claude Code hands every session, to decide what
  to invoke, is 1,225 bytes shorter than in 0.35.0: its names and descriptions
  were 5,833 bytes and are 4,608 now. Each skill's description is at most 300
  bytes and each agent's at most 200. Nothing was removed, nothing became
  invoke-by-hand only, and every trigger a description named — "debug this",
  "is orrery working" and the rest — is still in it. Where a description says
  what a skill is not for, that now comes second, straight after what it is,
  so a list cut short from the end still carries it.
- The settings from `.orrery/config.json` that follow the canon at every session
  and subagent start are shorter: a 38-byte heading in place of 113, this
  machine's local file named only when a setting comes from it, and
  `planDirectory`, `debtLabels` and `debtPool` no longer listed, since no session
  acts on them — except `debtLabels` in a project with no `areas`, which is
  still served from it and sees it marked legacy. With the usual three settings
  each start pays 75 bytes less, and more where a retired key is declared. Every
  other setting's line and every warning read as before.

### Guards

- The Bash guard, the Agent guard and the process guard pass every call through
  and print nothing unless `"guards": "strict"` is declared. `ORRERY_GUARDS`
  (`strict` or `off`) overrides the file for one shell.
- The first compaction of a session is no longer stopped to ask for a handoff;
  `handoff` is yours to invoke. Strict mode keeps the stop.
- Session start no longer reports that a setting comes from this machine's
  local file, that a GitHub project has no settings file, that the area list is
  long, or that shipped deny rules are missing. A settings file that cannot be
  parsed, or names a tracker that cannot work, is still reported: that is
  broken, not a choice.
- In strict mode, `gh pr create --head <branch>` naming a branch that is not in
  the clone is refused as that, with how to fetch or create it. It was told to
  write and commit the work's record instead, or, for a branch only on the
  remote, shown its remote copy against an empty local one.
- The commit an audit names is now recorded when the auditor adds a note after
  it on the same line, or writes it on the `## Audited` heading itself. Until
  now such a report was recorded with no commit, and in strict mode the
  pull-request gate refused the branch as having no audit of its change. Only
  the report's first `## Audited` section is read, so an id the report quotes
  further down is never taken for the audited one. The auditor's template now
  asks for the id alone on its line.
- A named auditor's verdict is now read from its message. An auditor spawned
  with a name sends its report to `main`, which was never recorded, so in
  strict mode the pull-request gate refused the branch after a CLEAN audit. A
  named spawn is now remembered on this machine by a hash of its id, never its
  name. A session started before this update still misses that report: there
  the refusal says so, and the auditor is spawned without a name.
- In strict mode, the process guard no longer refuses a quoted message whose
  text holds a line starting with a gated command, such as
  `notify send dev "Done.⏎gh pr create --fill — after your reply"`. A refusal
  is lifted only in a simple command, where counting plain quotes is exact:
  none of `$(`, `${`, `$[`, a backtick, `\`, `#`, `<<`, `((` or a carriage
  return anywhere in it, even inside the quotes; every quote closed; no `(`
  or glob outside quotes and no `$name` outside single quotes; no shell or
  `eval`-like program; no word naming a shell's function, alias or command
  table. Every other command
  is read both by lines and by quotes, and a refusal from either stands. That
  closes four ways a multi-line quote hid a gated act, such as
  `X="a⏎b" gh pr create`. What now passes that was refused: a program or
  alias the guard does not know running quoted text, such as a git `!` alias.

### Doctor

- `doctor` prints only what is broken: the heading, each failing line with its
  detail, and the verdict. A healthy install answers in two lines. `--all`
  prints everything it printed before.
- Shipped deny rules missing from the project's settings are a failure only in
  strict mode; otherwise they are one line under `--all`.
- `check-install.sh --no-log [project]` (the flag before or after the
  project) runs every check and writes nothing: no run log, no cache
  baseline, no `.orrery/local/`. An existing baseline is still compared
  against; without one, the cache row reads `not recorded (--no-log)`.

### Onboard

- `update` saves an install record every time it changes the installed
  version, not only the first, and keeps the last two in
  `.orrery/local/onboard/install-record.json`. An update that finds nothing
  newer says so and saves none.
  `rollback` puts back the newest one not yet rolled back to, so a second
  `rollback` goes back one more version; once both are used it refuses and
  says so. A record file written by an earlier version still rolls back.
  The record is saved once the update has gone through: an update that
  fails leaves the records as they were.
- `prepare --mode local --keep-existing` leaves an existing
  `.orrery/local/config.json` exactly as it is and only merges the deny
  list; `--config` is needed only where there is no config yet.
- `prepare --mode local --exclude-work` adds `/.orrery/work/` to the
  repository's `.git/info/exclude` when nothing ignores it yet, so records
  stay on this machine and are never committed. It says when the path is
  already ignored.
- `--keep-existing` is for `--mode local`; with `--mode committed` it is
  refused before anything is written. `--exclude-work` is accepted in both
  modes: with `--mode committed` it is ignored, and with `--mode local`,
  where the project commits its records, it does nothing and says so.

### Diagnose

- `diagnose` asks for a regression test only where the project has tests;
  where it has none, the reproducing command goes in the report and is seen
  failing, then passing.

### Frame

- `frame`'s description now names a plain request to start work, not only a
  vague wish. It looks first — in the session, with no agent, at most ten
  reads or searches — and restates the goal with what it verified and what it
  assumes, both written into the work's item under `## Assumptions`, which
  `plan` keeps.
- Open questions arrive at once, after that look: one table, each row with its
  options, what each would do and a recommended answer, so one reply settles
  them all. They no longer come one per turn.
- A request that carries the go-ahead and says what done looks like is the
  agreement: `frame` shows its questions with the recommendations already
  taken and goes on in the same turn; only a licence, a wider scope or
  anything outward waits for an answer. A go-ahead that does not say what done
  looks like ends the turn on the restated goal while the owner is there; when
  they are away, the goal is marked `Not agreed`, planned and stopped before
  the build. Without a go-ahead, the restated goal asks "go ahead?", so a yes
  is both the agreement and the go-ahead. `plan` calls `frame` only when the item has no goal, and
  never twice for the same unanswered reading.

### Records

- `"records"` is a new setting: `"committed"` or `"local"`. Left out, records
  are local unless the repository already tracks a file under `.orrery/work/`.
  A value that is neither word is reported at session start, with what it is
  read as.
- Local means Orrery makes git ignore them itself, with one line,
  `/.orrery/work/`, in the repository's `info/exclude` — `.git/info/exclude` of
  the main checkout, which every worktree reads. `record.sh` writes it, and so
  does a hook after any Bash, Write or Edit call that touches `.orrery/work/`.
  Your `.gitignore` is never edited. Declaring `"records": "committed"` later
  removes every line that is exactly `/.orrery/work/` at the next such call.
  Nothing else in the file changes, except that a last line with no newline
  gains one; the same rule spelled any other way stays, and a file that is not
  writable is left alone. A hook still copies each record to the main checkout's
  `.orrery/local/work/`, so it outlives its worktree.
- `record.sh` says where the record went — "commit it with the work" only where
  records are committed and git does not ignore them. In strict mode the process
  guard accepts a record on disk wherever records are kept out of git. `doctor`
  names an exclude line left behind in a project that now commits its records,
  and the project's own ignore rule where that is what hides them.
- In strict mode the guards answer for the session's project as well as for the
  directory a call is made in: a call made in a nested repository, an older
  worktree or an added directory is still checked. Strict declared in this
  machine's local file holds when that file does not parse or `jq` is missing,
  as it does for the committed file; and a local-only `records` value is named
  at session start with the other local settings that move a gate.
- `onboard`: `update` no longer refuses a project whose merges carry no
  record; `--records-ok` is accepted and ignored. `check` says which way the
  project keeps its records.
- Nothing needs `gh` unless the project's origin is on GitHub or it declares
  the GitHub tracker. With a GitHub origin and no tracker, `gh` is still what
  opens and reads pull requests: `onboard prepare --mode committed`, `review`
  and `handoff` use it. The README said `debt` called `gh` directly, which it
  does not.

### Debt

- The rule that every feature task closes two debt items is gone, with `debt`'s
  `pay` mode. `debtPool` is retired: a settings file that still declares it is
  read as before and the key is ignored. Session start does not list it;
  `doctor` names it as retired, in whichever settings file declares it.
- `build`, step 7: an audit finding is fixed in the change, by the fix loop.
  When a fix is large or leads away from the task, the session still does it
  and says in its report what it cost; it files it as debt only if you choose
  to defer it.
- `debt` files what the owner chose to defer; it is no longer invoked on an
  agent's own decision to leave something.
- `review`, `pare`, `diagnose`, `learn` and `feedback` say the same: a finding,
  a shortcut or a corner cut is put right in the change, and reaches the debt
  register only on the owner's word. They told the session to file it itself.

### Rules

- The rules loader names files by a path that exists in an installed project.
  It printed `rules/<scope>/<file>`, relative to the plugin, which in your
  project is a file that is not there. Its header now gives the plugin's own
  directory for the scope as an absolute path, each line ends with its file's
  name, and a rule of your own prints `.claude/rules/<scope>/<file>`.
- The warning for a crowded scope names the directory you can prune, by its
  absolute path: your project's own `.claude/rules/<scope>/` when it holds
  rules, with a sentence saying the rules the plugin ships are not yours to
  delete. It named `rules/<scope>/`, which read as the plugin's.
- One rule file with an invalid byte no longer stops the loader. Under a UTF-8
  locale it ended with status 2, which refused the tool call, and the scope's
  rules were lost for the session. Such a file now loads with its neighbours.
  A rule file that cannot be read at all is counted, and the count is said
  beside the rules that did load. The loader never ends with a blocking
  status; a signal still ends it with the signal's status.
- Of several tool calls made at once, exactly one loads a scope's rules. Each
  of them could load it before. A scope whose rules did not reach the session
  is tried once more on the next call, and not again after that; the second
  failure is said once, as a warning.
- A scope's rules no longer have a size limit: past the length one program
  argument may have, the scope failed to load on every call.
- That header is one sentence, where it was two paragraphs, on each scope a
  session enters.
- Each rule's evidence line is at most 300 bytes, with one short clause for each
  incident behind the rule. A session that enters every scope is handed 3,954
  bytes less with the GitHub tracker and 3,785 without: 2,343 for `craft`, 1,423
  for `process` and 188 for `git` (19 without a tracker). For each rule whose
  line was shortened, the full account is now a paragraph in that rule's own
  file.

### Subagent progress

- Every subagent that is not a reviewer is told at its start to keep a progress
  file, `.orrery/work/<work>/progress/<agent>.md`: what is done, the files
  touched, the decisions taken and what is next, appended after each finished
  step. One that dies — no connection, no battery, no tokens — loses a step and
  not the work. `critic`, `architect`, `auditor` and the harness's read-only
  agents are told nothing. This is a tenth hook, `hooks/progress.sh`; it refuses
  nothing, so it speaks with or without `"guards": "strict"`.
- A subagent that has made 20 tool calls without writing its file is reminded
  once, and again only after it has written. `"progressEvery"` in
  `.orrery/config.json` changes the number; `0` turns the reminder off and
  leaves the instruction.
- `build` names a progress file per task in each brief, and a brief's file wins
  over the hook's. A resumed session — `handoff resume`, or `build` recovering a
  lost report — reads those files first: a task whose file shows it finished is
  checked against the tree, an unfinished one goes to a new agent with the file
  in its brief.
- Progress files are kept as the records are: on this machine by default, with
  a copy under the main checkout's `.orrery/local/work/`. An archived progress
  file whose worktree is gone is history, resumed only on the owner's word.
- `record.sh write --final` and every `record.sh close` remove the work's
  `progress/` folder with its handoff.
- An agent isolated in a worktree of its own treats its file as scratch: never
  committed, named in its report, read and removed by whoever takes its result.
  One that creates a task branch in its tree keeps its progress file, and has
  its record looked up, under that branch's name rather than the tree's.
- The cost: the new hook starts one short process after every tool call. A call
  made by the session itself ends on a string match; a subagent's adds one `jq`.

### Build

- `build`'s final report ends by saying where the next work starts: a new local
  session, from that work's committed `item.md` (and its `handoff.md` if it is
  being resumed), or else from the request through `frame` or `plan`. A session that
  carries on into the next work resends every earlier work's context on each
  turn.
- A record written with `record.sh write --not-captured` now names the session
  that wrote it, in a `session:` line, as a measured record always did. Only the
  spend is left blank.
- `record.sh write` and `retrospect.sh` take `--agents <prefix>`, which keeps
  only the agents whose spawn description starts with it, over the whole
  session rather than since the branch began, and leaves out the main session
  (a prefix no agent carries is refused rather than recorded as zeros);
  and `--main-only`, which keeps the main session and no agent. Tasks built
  side by side from one session each get a record of their own spend rather
  than everyone's.
- `build` given a feature builds its ready tasks at once: each in its own
  worktree, on a branch named after the task, landed one at a time by the
  session that started them, with no stop of its own. The feature's first task
  runs alone; after it, three at a time unless your project's instructions name
  another number. A task item names the works it waits for in `Depends on:` and
  the paths it changes in `Touches:`; two tasks touching the same path wait for
  each other, except the bookkeeping files your instructions name. How it runs
  is in the skill's `reference.md`, under *Pods*.
- A build or plan that reaches its cap no longer stops to ask. After three fix
  loops `build` drops the part the audits will not pass, back to how it was or
  down to what they accepted, says so in the record and the pull request, and
  lands the rest once that last audit passes; after two re-reviews `plan` goes
  on with its best version and hands what the critic will not pass to the
  auditor, unless the critic rejected the approach itself; then a trial run
  decides, and a second plan if one is still allowed. Only a product, licence or
  scope choice — dropping what the goal names is one — a destructive or
  irreversible step, a goal not yet agreed, what no drop can clear, or a
  rejected approach the trial run confirms with no second plan left, still goes
  to you.
- A feature's tasks may be built at the same time, each as its own work in its
  own worktree, branch and pull request, in order: the task that proves the
  feature's approach merges before any other starts, and a dependent task waits
  for what it depends on to merge, or, for research, to close with its answer.
  How many run at once is your project's to set. `build`, the two
  parallel-agent rules and `plan`'s item format said one task at a time; the
  item format now lists a feature's tasks in order, the one that proves the
  approach first. The rule that asks you to confirm a parallel fan-out now says
  it asks no confirmation per task for a feature's separate works.
- `build` names a model for every tier, the audit's included, and an effort for
  every tier but Data collection and the audit, and passes them on each spawn;
  `review` passes its auditor the same model. On a Claude Code version whose
  spawns take no effort, only the model applies. Fable may be unavailable on
  some plans and setups, or billed separately; a spawn refused for its model is
  re-run on the session's model and the report says so. The tiers: Architecture on Fable at `medium`; Critical on Opus at `high`; Core on
  Opus at `medium`, or Sonnet where its brief is a full specification with an
  automatic check; Routine on Sonnet at `low`, a task whose own check fails
  re-run once at `high`; Data collection on Haiku where its output is checked
  against its source, Sonnet otherwise; the audit on Fable. Your project's own
  instructions override them. `build` said the host project declares a model
  per tier, a declaration that did not exist, so every tier ran on the
  session's model.

### Fixes

- `install/ci/names-an-issue.sh` no longer refuses a pull request that names
  its issue when its title and description together pass 64 KiB — a
  description at GitHub's length limit, or a shorter one in a non-Latin
  script. They were piped into `grep -q` under `pipefail`: the match ended the
  read, the writer died of a broken pipe, and the check read that as "names no
  issue". A workflow that copied the script gets the fix by copying it again.
- `doctor`'s count of changes that brought a record read a commit's paths
  through a pipe that ended early: a commit listing more than 64 KiB of paths
  counted as unrecorded. It reads the list whole now.

### Upgrade

- A project that relied on Orrery's refusals adds `{ "guards": "strict" }` to
  `.orrery/config.json`.
- A project that wants its work records in git, and tracks nothing under
  `.orrery/work/` yet, adds `{ "records": "committed" }`.
- Restart running sessions after updating.

### Going back

Pin 0.35.0. An install-record file written by this version holds a list, which
0.35.0's `rollback` cannot read: delete it, or put back the newest entry's
`record` alone, before rolling back with 0.35.0.

## 0.35.0

**Minor.** Every tracker act goes through one script, `hooks/tracker.sh`, with
the method's classification, and nothing reaches `gh` in a project with no
tracker and no GitHub origin. `debt` follows: a debt item is a chore with an
origin. A plan lives in the work's item, and a ruled plan is built by agents
that did not write it. Behaviour you can observe changes in both directions —
some commands are refused that passed before, one that was refused passes.

### One door to the tracker

- `hooks/tracker.sh [-C <dir>] <op>` files, lists and notes items, says what
  closes one, and checks and creates labels. Two adapters ship: `none`, a register of files
  under `.orrery/work/debt/`, and `github`. A failure says why on stderr; a
  usage error names the values it accepts.
- Off GitHub nothing calls `gh`. `onboard` files its issue through the adapter
  only when the drafted config declares `github`; on a GitHub origin with no
  tracker it opens a pull request that closes nothing; with no GitHub origin it
  commits, stops, and names the branch whose pull request is yours to open.
  `review` and `handoff` use `gh pr` only on a GitHub origin. The skills say
  "the pull request, where the code host has one".
- `onboard prepare --label` is gone: the adapter files with the method's
  values only. An old invocation is refused before anything is written.
- The claims checker asks `tracker.sh labels` and tells a missing label from a
  tracker that could not answer; it also refuses `gh issue` or `gh label`
  called anywhere outside the adapter.
- The session start and `doctor` say what the tracker and the code host
  resolve to. A declared tracker Orrery does not know (`gitlab`, `""`) is
  shown as `none`, with a warning — it always ran as none; `github` with an
  origin not on GitHub is warned, since neither the pull-request gate nor the
  first-push gate fires there. The code host is read from the origin's host
  name, so a GitHub Enterprise host is recognised and a non-GitHub path that
  merely contains "github" is not.
- The rules loader enters process scope on `tracker.sh file` and `note`, the
  Bash guard reads their text as text, and the shipped allow-list takes
  `tracker.sh list` and `labels`.

### Debt is a chore with an origin

- `type/debt` is gone: a debt item is a `chore` whose body carries the heading
  `## Where it came from`, linking the work that left it. A chore without that
  heading is routine upkeep and is not counted as debt; `debt pay` prints it as
  not payable until it names its origin.
- `priority/medium` is gone: normal is the absence of a priority, and the three
  that remain are `critical`, `high` and `low`.
- `debtLabels` in `.orrery/config.json` is replaced by `areas`, the project's
  areas as bare values, and `debtPool`, the areas debt is paid from. While a
  project still declares `debtLabels` and no `areas`, it runs in legacy mode,
  and `doctor` warns. `doctor` and the session start also warn when `areas`
  holds more than eight.

### Plans live in the work's item

- A plan is written into `.orrery/work/<work>/item.md`, the work's own record,
  in the shape `skills/plan/item-format.md` gives: decisions with the
  alternative each beat, criteria, the command that checks each task — never
  the code. `planDirectory` is retired; `doctor` warns while it is declared.
- On `pair` and `consensus`, `plan` hands the ruled item to `build`, and the
  session that drafted the plan writes none of its code. `inline` is narrowed
  to one file and its tests with an obvious approach; `auditor` still runs.
- `frame` writes the agreed goal into the item, so a plan started later finds
  it. With the owner away it writes its own reading, marked not agreed, and
  the build waits for their yes.

### Guards

- The Bash guard no longer reads a `find` action that runs a reader
  (`-exec du …`) as a delete, and now refuses what it missed: `-okdir`, a
  quoted `-delete`, `rsync --delete-after`/`--remove-source-files`, `fd -x`,
  code piped into `sh` or passed to `eval`, and a delete behind `timeout`,
  `caffeinate`, `setsid` or `flock`.
- The pull-request gate's refusal for a missing record tells a project that
  ignores `.orrery/work/` to write the record — it is never committed there,
  and the file on disk is all the check needs — instead of asking it to commit
  what it cannot.
- Failures that said nothing now say why: `doctor` prints git's own message
  when the marketplace cannot be reached, the product's release workflow fails
  on anything but "release not found", and the process guard says when it
  cannot read or write its gate state.

### Smaller

- `learn` writes a standing ruling about what a project is into the project's
  own instructions, where every session and subagent reads it.
- A step written for the owner names its expected output only if that output
  was seen; otherwise it says so, and what success and failure look like.
- `sharpen` reads a message typed mid-turn, which its transcript scan missed.

### Upgrade

Move `debtLabels` to `areas` and `debtPool` in `.orrery/config.json`, then run
the plugin's `hooks/tracker.sh -C <your project> labels-create` once, so a
GitHub repository has the labels the classification files with. A project that
declared a tracker other than `github` or `none` is now told so at session
start; it ran as none before too. Remove `planDirectory` if it is
declared; existing plan files stay where they are.

`debtQuota` is no longer read: when `debtPool` is declared, a feature task
closes two debt items from it. A project that declared `debtQuota` should
remove it.

The shipped `hooks/permissions.json` gains four allow entries for
`tracker.sh list` and `tracker.sh labels`; merge them into your settings if you
want those two to run without a prompt. Restart running sessions after
updating.

### Going back

Pin the previous version. A project that has moved to `areas` keeps working on
0.34.0 only after restoring `debtLabels`, since 0.34.0 does not read `areas`.

## 0.34.0

**Minor.** The audit gate before a pull request now reads what the auditor
ruled, not only that one was spawned.

### The gate reads the verdict

Until now `gh pr create` (or, without a tracker, a branch's first push) opened
once an `auditor` had been spawned in the session — and a background spawn
counts the moment it launches, so a BLOCKING verdict and an opened pull request
could coexist. When an auditor finishes, the call log now records its verdict
line as one word, `pass`, `fail` or `unread`, never the report's text; the
gate opens on the latest audit's verdict:

- CLEAN or MINOR FINDINGS — the pull request opens;
- BLOCKING FINDINGS — refused until a later audit passes;
- a verdict line that is none of the three — refused, audit again;
- an auditor spawned after the last verdict — refused until it rules.

The auditor's verdict line is BLOCKING FINDINGS whenever any of its findings is
BLOCKING or SIGNIFICANT — both are what `build` requires fixed — so a report
with a SIGNIFICANT finding no longer opens the pull request under "MINOR
FINDINGS".

A session's command line may no longer run `hooks/call-log.sh` itself: a
`pass` row is now what opens the gate, so the log is written by the hooks only.

### Smaller

- After compaction Claude Code keeps the first 5,000 tokens of each invoked
  skill. `sharpen`, `build` and `plan` were longer, so their tails — `build`'s
  final report among them — were gone for the rest of a session. Their
  reference parts now live beside them, each named where it is needed
  (`sharpen`: the prune pass, retiring a rule, reading the call log; `build`:
  the record, licensing and provenance, a lost report, why the audit tier is
  its own session; `plan`: the re-review), and the checker refuses a
  `SKILL.md` over 12,500 bytes.

- `build`'s decision-log table keeps its column headings in English in every
  output language; only the prose around it is translated. It asked for them to
  be translated, which gave one fixed identifier a second name per language.
- Text that contradicted the method it follows: `doctor` and `sharpen` name the
  events they run on — after an install or update, a release's close, a session
  that went badly — instead of a schedule or cron; `plan` prices a route in
  agent runs and tokens, not minutes; parallel agents are stated as parts of one
  task, never several tasks at once; and this README, the plugin manifest and
  the marketplace entry say Orrery is built to follow the method rather than
  that it runs it.

### Upgrade

Restart running sessions after updating. A session begun before the update has
no verdict recorder registered, so its audits leave no verdict and the gate
answers that one is still owed.

### Going back

For one pull request, the owner's word as a waiver, as before:
`ORRERY_WAIVE="owner: <their words>" gh pr create …` (without a tracker, the same
prefix on the branch's first `git push …`). To switch the gate off for
a project, `"callLog": false` in `.orrery/config.json`, which also stops the
call log.

## 0.33.0

**Minor.** A new skill brings Orrery into a project, settings can stay on the
machine, records outlive their worktree where a project does not commit them, and a
shell write to either settings file is now refused.

### `onboard`

`/orrery:onboard <project>` reads the project — the install, its `CLAUDE.md`, gates,
labels, rulesets — asks you only what is yours to decide, drafts the settings, and
hands you `onboard.sh` to run from a terminal:

- `check` — what is there and what the next step would do; writes nothing in the
  project, but fetches `origin` to read its default branch.
- `prepare --mode committed` — an issue and a pull request carrying
  `.orrery/config.json`, the deny list merged into `.claude/settings.json`, and,
  with `--pr-gate`, the PR-names-an-issue workflow where you have no gate of your own.
- `prepare --mode local` — the same settings and deny list on this machine only, no
  pull request.
- `prepare` again after an update that adds deny rules — in committed mode it
  leaves the reviewed settings alone and brings only the deny list up to date.
- `update` — the plugin, once the settings are in force; it refuses while your
  recent merges carry no work record, because the gate would then stop agents that
  open pull requests without one. `rollback` undoes it.

It runs from any session that has it, against a path — so an install still on an
older version is moved onto this one from a project that already has it.

### Settings that stay on this machine

`.orrery/local/config.json`, in the main checkout, takes the same keys as
`.orrery/config.json`, is read from every worktree of the clone, and is never
committed — `local/` ignores itself. For a repository that will be public, or
settings that are one person's.

- **The committed file wins** on a key both declare; the local one fills the rest.
- **A gate setting from the local file is said to you.** When `callLog`, `tracker`
  or `branchFlow` comes from it, every session starts with a line naming it and its
  value, and `doctor` says the same. Other keys are marked `(local)` in what the
  session is told.
- A local file that sets only, say, the language no longer hides a missing tracker:
  the warning is about the tracker, not about whether a file exists.

### Records that outlive their worktree

Where a project ignores `.orrery/work/`, a work's records were in no branch and
went with `git worktree remove`. A new hook, `work-archive`, copies them — each
time `record.sh` or the Write and Edit tools touch them — to the main checkout's
`.orrery/local/work/<work>@<when its branch began>/`. A reused name is a new copy,
never the old one's; a record deleted in the tree is kept in the copy. Committed
records are unchanged, and so is the gate.

### Upgrade

Merge `hooks/permissions.json` again: it adds nine deny rules —
`Edit(**/.orrery/local/config.json)` and the eight for the records listed under
*Smaller*. `onboard.sh prepare` does the merge; until it is done, `doctor` and the
line at session start name the rules missing.

### Smaller

- The process guard refuses a write to `.orrery/config.json` or
  `.orrery/local/config.json` from the first session after install, before the
  deny list is merged: by the edit tools (Edit, Write, MultiEdit, NotebookEdit), and by the
  shell — a redirect, `tee`, `sed`/`perl` in place (BSD `sed -I` included),
  either file anywhere in `mv`, `rm` or a link (`ln`, `link`, `cp -l`), or as the
  last argument of `cp`, `install` or `truncate`. Reading them, and copying out
  of them, pass.
- The same refusal keeps a session off the records the gates read: the call log,
  the pull-request gate's state, the waiver log, the deny-list check's hash and
  decline record, the session markers, the doctor's baseline, archived records
  and onboard's install record. `call-log.sh --purge` is refused from a session
  too. A skip you gave in words is still recorded with `hooks/waiver.sh … stated`.
- `onboard.sh rollback` refuses a saved record naming a path outside the plugin
  cache.
- **Eight more deny rules** for those records and the legacy decline record, 131
  in all — see *Upgrade*.
- A settings file holding two JSON documents is reported as malformed rather than
  read as the defaults.
- `handoff` lists archived handoffs as history, never as work to resume.

### Going back

Install 0.32.x. It does not read `.orrery/local/config.json`; what was declared
there reads as its default until it is moved into `.orrery/config.json`. Archived
records stay where they are; nothing new is copied.

## 0.32.0

**Minor, and it changes what an install that does nothing gets.** Everything
Orrery keeps in a project moves into `.orrery/`, the tracker becomes a setting,
and a project with no `.orrery/config.json` runs as if it had no tracker — on
GitHub that moves the audit gate from `gh pr create` to a branch's first push.
Five steps put it back where it was; do them in this order.

### Upgrade, in order

1. **Delete a copied `retrospective-on-close.yml`** from `.github/workflows/`, if
   you have one. Records are files now, never comments, so left in place it
   reopens every issue a merge closes. `doctor` fails while it is there.
2. **Create `.orrery/config.json`, by hand, and commit it.** On GitHub at least
   `{"tracker": "github"}`; move the declarations your `CLAUDE.md` carried for
   Orrery into it — the keys are in `install/into-project.md`, *What the project
   declares*.
3. **Update the plugin** and restart Claude Code.
4. **Merge `hooks/permissions.json` again**, from the updated plugin — the old
   one does not have it. It adds `Edit(**/.orrery/config.json)`, which keeps a
   session from editing the file that switches gates off.
5. **Run `doctor`.** It names a missing or malformed config, the files left at
   the places used before, and how many changes on the default branch brought a
   record.

### Where things live

| What | Before | Now |
|---|---|---|
| Settings | a table in your `CLAUDE.md` | `.orrery/config.json` |
| Call log, waivers, pull-request gate state | `.claude/`, `.git/` | `.orrery/local/` |
| Deny-list report state | `~/.claude/orrery/permissions/` | `.orrery/local/` |
| Deny rules you declined | `.claude/orrery-deny.json` | `.orrery/deny-declined.json`, committed |
| `doctor`'s log and cache baseline | `~/.claude/orrery/doctor/` | `.orrery/local/doctor/` |
| Session markers | `$TMPDIR` | `.orrery/local/sessions/` |
| A work's record and handoff | tracker comments | `.orrery/work/<work>/` |
| A plan, with no plan directory declared | `docs/planning/plans/` | `.orrery/work/<work>/plan.md` |
| Debt, with no tracker | — | `.orrery/work/debt/<slug>.md` |

`.orrery/local/` carries its own `.gitignore`; Orrery never edits yours. Each
old file is copied once, the first time a hook needs it, and left where it was.

### A work's record is a file

`build`'s record — the spend table, from the session's own transcripts, now with
model, cache writes and fix-loop retries — is written by `skills/build/record.sh`
to `.orrery/work/<work>/retrospective.md` and committed with the work. It
reaches the default branch with the merge, which is the closing act. Work that
ends unmerged is closed on its branch with `record.sh close`.

- `gh issue close` is no longer gated. Closing an issue is yours again.
- `gh pr create` is refused until the record is committed — and a record the
  default branch already holds, from an earlier work of the same name, does not
  count. The auditor half of the gate is unchanged.
- `close-issue.sh` and the `retrospective-on-close` workflow are gone.

### Without a tracker

- The gated act is a branch's **first push**: it needs the record in the pushed
  branch and an auditor from this session since the branch began. Later pushes,
  tags, deletes and a push to the default branch pass.
- `debt` keeps its register as files; `doctor` runs without one.
- What a tracker gives is stated rather than imitated, and is missing: issues
  containing their work, a release container, closure by merge, links between
  items, and a gate for a push straight to the default branch.

### Smaller

- The call log is on by default; `"callLog": false` switches it off, and the
  audit gate with it.
- The project's declarations reach subagents too, not only the main session.
- `handoff` writes `.orrery/work/<work>/handoff.md`; it needs no tracker.
- A project that ignores `.orrery/work/` keeps records only in their worktree;
  `doctor` says so on every run.
- `ORRERY_CALL_LOG` now only names an old log to copy rows from, once; remove
  it from your settings once the new log exists.
- An umbrella issue a merge closed early is reported to you and reopened on your
  word, never on an agent's own judgement.
- Rules about issues and pull requests carry `tracker: github` and load only
  where that tracker is declared; skills and rules say what to do without one.
- The process rules — consent, fix it now — load on a session's first
  `git push` as well as on `gh`, so a project with no tracker gets them too.
- `sharpen`'s log defaults to `.orrery/sharpen-log.md`. A log at the old
  default, `docs/sharpen-log.md`, is moved there by the next `sharpen` pass;
  a project that declared `sharpenLog` keeps its own place.

### Going back

Install 0.31.x. It reads the files this release left at their old places; rows
written since live only in `.orrery/local/`, and 0.31 does not see them. Its
close gate is back, without the workflow step 1 deleted — copy it again if you
want issues a merge closed bare reopened. A `sharpen` log moved into `.orrery/`
is not read by 0.31: move it back, or declare `sharpenLog`. A fix to this release
ships as 0.32.1.

## 0.31.0

**Minor.** A command that used to run is now refused: a session can no longer
make a worktree with `git worktree add`.

### Worktrees are made by the harness

Where the sandbox is on, it protects the `.claude/` paths every checkout of a
project carries, so `git worktree add` fails there — and the retry a session
reaches for is the same command with the sandbox off, which lifts every
protection for the whole call. The process guard now refuses the command in
every spelling it can read and names the harness's own ways instead:

- `EnterWorktree` — a worktree for the session itself;
- `isolation: "worktree"` on the `Agent` tool — a worktree for a subagent.

`git worktree list`, `remove` and `prune` still pass. A person running the
command in a terminal is not affected: hooks do not reach a terminal.

### Parallel agents

The rule on parallel agents said the `Agent` tool had no isolation and told
sessions to make worktrees by hand before a batch. Both were wrong. It now says
to set `isolation: "worktree"` on each writing agent, and that an agent's
worktree branches from the default branch unless the settings carry
`worktree.baseRef: "head"` — which is what agents need when they must start
from a commit on the task branch, such as the build skill's committed plan.

**What you need to do:** if your agents must see commits on the current branch,
add `"worktree": { "baseRef": "head" }` to the project's settings.

**If you use RTK:** its hook rewrites `git` to `rtk git`, which Claude Code
refuses inside an isolated worktree. Write `RTK_DISABLED=1 git …` there.

## 0.30.4

**Patch.** Install instructions lose a step, and releases become verifiable.
Nothing a session runs changes.

### Public

This repository is public. The auto-update step that asked you to run
`gh auth setup-git`, because the background check had to reach a private
repository, is gone: a public marketplace needs no credential.

### Verifiable releases

From this release on, releases are immutable: once published, a release's tag
and files cannot change, and GitHub signs an attestation for it. Check that a
release is the one GitHub recorded when it was published (needs a recent
GitHub CLI):

```bash
gh release verify v0.30.4 -R nyxene/orrery
```

**What you need to do:** nothing.

## 0.30.3

**Patch.** The README and the plugin's descriptions change; nothing a session
runs does.

### A tool, not a method

The README's first lines called the plugin a method. Since 0.30.1 the method is
[Orrery Method](https://github.com/nyxene/orrery-method), text for people to
read, and Orrery is the tool that executes it. The README, the manifest and the
marketplace now say so.

### Privacy names every request to GitHub

The README said one skill reaches the network, `doctor`, with one request. In
fact `doctor` makes two — the plugin's own current commit, and your project's
closed issues to count retrospectives — and `build`, `debt`, `learn` and
`sharpen` read or write your own tracker through your `gh` login, while
`feedback` only hands you a link to this project's tracker. All of it is now named. None of
it runs unless you run the skill, and none of it goes anywhere but GitHub.

**What you need to do:** nothing.

## 0.30.2

**Patch.** One file changes, and nothing a session runs.

### No promised response time

`SECURITY.md` promised an acknowledgement of a security report within 72
hours. Orrery is free software under the MIT licence, maintained by one person
in their own time, and makes no such promise: reports are read and answered as
time allows. How to report is unchanged.

**What you need to do:** nothing.

## 0.30.1

**Patch.** Orrery stops depending on `orrery-method`. Nothing a session runs
decides differently; one plugin fewer loads beside it.

### The method is text

[Orrery Method](https://github.com/nyxene/orrery-method) is now plain text for
people to read: the documents, their site and an appendix on applying them. It
ships no plugin, so Orrery no longer declares it as a dependency, and the
install is the two lines it always was:

```bash
/plugin marketplace add nyxene/orrery
/plugin install orrery@orrery
```

What an agent must do under the method was always carried by Orrery's skills
and enforced by its guards. The dependency added only a second canon to every
session.

### The doctor names a leftover method plugin

Where `orrery-method` is still installed as a plugin from an earlier release,
`doctor` says so and gives the command that takes it out. The check that
called orrery without the method a failure is gone with the dependency.

### Contributing

`CONTRIBUTING.md` and the pull request template listed seven gates where the
pre-commit hook runs eleven. Both now say to run `.githooks/pre-commit`, which
is the list.

**What you need to do:** if `orrery-method` is installed as a plugin, remove
its marketplace, which takes the plugin with it:

```bash
/plugin marketplace remove orrery-method
```

## 0.30.0

**Minor.** Two guards change what they refuse, and one starts refusing a new
act: opening a pull request before an auditor has run, where a call log is
kept. Two rules arrive. No file leaves the product and no deny rule is added
or withdrawn.

### A pull request waits for its audit

Where `ORRERY_CALL_LOG` is set, `hooks/process-guard.sh` refuses
`gh pr create` until an `auditor` agent has run in the session since its last
pull request. `plan` and `build` now say the audit runs before every pull
request, on every route, not only inside `build`. The way past is a waiver,
`ORRERY_WAIVE="<reason>"`, which is recorded. With no call log nothing changes.

### Every refusal says who rules on it

Each guard's refusal of a command now ends with the rule that governs refusals: the person
decides, and the same outcome is not reached another way — another tool, a
script file, a respelling — unless the message names that way.

### The Bash guard stops refusing text

A destructive git verb behind a global option (`git -C <path> reset --hard`)
is no longer refused when it only appears as text — inside a `sed` edit, a
search, an issue body. It is still refused wherever anything in the command
could run it: an interpreter, a pipe into a shell, a script written and run,
an alias, a file git executes. What it does not see is written down in its
comment.

### Machine manners

The canon's surgical-changes section gains a paragraph: stop every process
you started once nothing needs it, say what you leave running, and on battery
let heavy work wait for whoever directs the work. Two rules arrive with it:
`a-subagent-leaves-nothing-running` and
`heavy-work-on-battery-waits-for-the-owner`.

The canon's attention section also says a question reaches the person in
their words: what the thing is, what it affects, what each answer does.

### Skills and agents

- `build` commits its plan to the task branch, not the default one.
- `debt` does not file a defect: a defect is fixed now. The quota is per
  feature task, and the pool is a set of area labels, queried one at a time.
- `diagnose` applies `plan`'s risk disqualifier before choosing a fix size,
  and a slowdown gets a threshold-based red command.
- `learn` files a correction only when it was meant to last.
- `doctor` says what to do about its usage, untyped-spawn and pull-request
  gate rows.
- `handoff`, `sharpen`, `architect`, `critic` and `auditor` lose statements
  their own files contradicted.

### Guard suites

The mutation pass stops at a mutant's first failing case, and the Bash
guard's suite runs its mutants side by side, one per core. The same verdicts, a
fraction of the time. `process-guard`'s status message names both of its acts.

### Install guide

`install/into-project.md` says plugin updates arrive only once auto-update is
switched on for this marketplace, and how.

**What you need to do:** nothing required. To receive future releases on
their own, enable auto-update: `/plugin` → Marketplaces → orrery → Enable
auto-update, and once per machine `gh auth setup-git` — see the install
guide, *Updates arrive only once you switch them on*. Without the second step
the background check fails quietly and the old version stays.

## 0.29.0

**Minor.** One rule leaves the product: it is merged into another. That
changes which rule lines the loader puts into a session.

### The retrospective format joins the umbrella rule

The process rule `retrospectives-always-use-the-table-format` is removed. Most
of what it asked for no longer needs a rule, because the tools enforce it:

- `skills/build/close-issue.sh` generates an ordinary issue's retrospective:
  the header, the spend table and one line of what happened.
- `hooks/process-guard.sh` refuses a bare `gh issue close` and points to that
  script.
- `install/ci/retrospective-on-close.yml` reopens an issue that a merge closed
  without a retrospective.

The one part nothing generates is the phase retrospective on an umbrella issue,
and `rules/git/closing-an-umbrella-posts-the-phase-retrospective.md` already
listed its four parts. That rule now carries the rest:

- never prose alone;
- say which numbers are agent compute and which are wall-clock time;
- never add a harness-reported token total to a transcript-summed one without
  saying they measure different things.

Its rule line now names the four-part table form, because that line is what the
loader shows a session.

`skills/build/SKILL.md`, `close-issue.sh`, `retrospect.sh` and the report-shape
rule now point at the umbrella rule or at `retrospect.sh` instead of the removed
file.

**What you need to do:** nothing. If you copied the removed rule into
`.claude/rules/`, you can delete your copy; the umbrella rule carries it.

**This release removes one file from the product:**
the process rule `retrospectives-always-use-the-table-format`. No deny rule is
added or withdrawn.

## 0.28.0

**Minor.** A session that starts without the canon now says so. And on the
plan route with two checkers, the architect re-checks its own findings after
every revision, not only when the approach changed.

### A missing canon is announced

The canon loader already warned when `jq` was missing. When `CANON.md` itself
was missing, it printed nothing and the session started without the canon. From
inside, that session looks exactly like one that loaded it. The plugin always
ships the file, so a missing one means a broken install or a wrong plugin root.

Now the session receives a warning that names the path the loader looked at and
says to reinstall and restart. The loader still exits 0: a session-start hook
cannot block, so it reports instead.

### The architect re-checks its own findings

On the consensus route, after a non-APPROVE verdict the critic re-checks only
its own findings. The architect used to re-run only when the approach changed.
So an architect finding that the revision claimed to fix was checked by no one.
Now the architect re-checks each of its prior findings whenever it raised any,
narrowly: did the fix hold. It still re-argues the direction only when the
approach changed or the revision rejected its antithesis.

**What it costs:** one more short architect pass on revisions it had findings
on.

**What you need to do:** nothing.

No file leaves the product. No deny rule is added or withdrawn.

## 0.27.0

**Minor.** The Bash guard refuses five kinds of inline deletion it used to
let through. When it refuses a deletion found inside inline code, it now
says how to do what you most likely meant.

### More inline deletions are caught

The delete check reads inline interpreter code for delete calls. It only
treated `-c` and `-e` as inline code, so these passed:

- `node -p` / `node --print`
- `node --eval`
- `deno eval`
- `php -r`
- `bash --command`

Each of them can delete, and each is refused now. Long flag bundles such as
`bash -xeuc`, and a flag glued to its code such as `bash -c'…'`, count as
inline code too.

**What it costs:** `-r` and `-p` are also ordinary flags for some tools.
`node -r ts-node/register src/remove.ts` and `npx -p <pkg> … remove.ts` are
now refused when a delete word sits in the same command. `node --require`
passes.

### A delete refusal in inline code says what to do

Inside inline code (`python3 -c`, a heredoc into an interpreter, `node -e`)
the check reads delete words in strings too. So code that only *writes* text
containing "remove" or `rm -rf` is refused as if it deleted something. That is
deliberate. Emptying string literals before matching was built and tested,
and every version of it could be fooled into hiding a real delete call. This
check is the only one protecting your working directory, so it does not take
that risk.

What changes is the denial. When the word was found in inline code, it now
says that strings count too, and that text which only mentions a deletion goes
into a file with the Edit or Write tool. Before, the refusal gave no way
forward. An agent that thinks a refusal is wrong should say so, not find
another route to the same command.

**What you need to do:** nothing.

No file leaves the product. No deny rule is added or withdrawn.

## 0.26.0

**Minor.** The Bash guard refuses a different set of commands, in both
directions. A secret file named as text no longer refuses a command. A file
named as a path is refused in many forms that used to pass. Separately,
`CLAUDE.md` moves into `.claude/` in this repository, because the current
`claude plugin validate --strict` refuses it at the plugin root.

### The guard judges the words a command is handed, not its text

The checks for system config (`/etc` and its neighbours), the credential stores
under your home folder (`~/.ssh`, `~/.aws`, `~/Library/Keychains` and the rest)
and secret files (`.env`, `.netrc`, `.npmrc`, private keys) used to search the
whole command line for a name. So the name refused a commit message, an issue
body, a `sed` expression or a heredoc writing source code exactly as it refused
`cat .env`. A false refusal like that teaches the walk-around: in one project an
agent moved a refused edit into a script file, which the guard does not read,
and ran that.

A name is now refused when it *is* a word the shell hands a command, or a
redirect target. The guard reads quoting the way bash does, follows `$(…)` and
backticks wherever they run, reads heredoc bodies as bash does, and decodes
`$'…'` escapes.

- **Now allowed:** a name inside a quoted message, a `--body`, a `sed`
  expression, `echo "…"`, a heredoc body handed to `cat`, a comment.
- **Now refused**, where the old matcher let them through: forms such as
  `cat .env;`, `cat .env>out`, `(cat .env)`, `echo "$(cat .env)"`,
  `cat ${HOME}/.aws/credentials`, `cat $'\x2eenv'`, a substitution hidden in
  arithmetic or in a parameter expansion, and `cat .env .env.example`. One
  example file used to exempt the whole command.
- **Unchanged, on purpose:** inline interpreter code is still read as text —
  `python3 -c`, `node -e`/`-p`, `php -r`, a heredoc or pipe into an
  interpreter, `eval`, an `awk` program. Where no sandbox is on, that is the
  only catch for an inline read of a private key, so inline code that merely
  *writes* a name is still refused. The denial now says so and names the Edit
  and Write tools as the way to put that text into a file.

**What you need to do:** nothing. If a command of yours was refused only because
a message or string named one of these files, it passes now.

### This repository's own instructions and gates

`CLAUDE.md` moves to `.claude/CLAUDE.md`, where Claude Code reads it too. The
pre-commit hook now runs every gate without the `GIT_*` variables git exports
into hooks. From a linked worktree those include an absolute `GIT_DIR`, and a
suite building a git fixture then wrote into the repository being committed.

**What you need to do:** nothing, unless you work in a clone of this repository.
Then the root `CLAUDE.md` is gone and `.claude/CLAUDE.md` holds the same text.

One file leaves the product: `CLAUDE.md`, moved rather than removed. No deny rule
is added or withdrawn.

## 0.25.0

**Minor.** `/doctor` stops making two false claims. Behaviour you can observe
changes, because two lines it prints are different. Nothing you run is refused
that was not refused before, and nothing else ships changed.

### A write that failed is no longer reported as recorded

The doctor keeps two pieces of state under your home directory: the cache
baseline its edited-install check compares against, and a log of its runs.
When that directory refuses a write, as it does in a sandboxed session, a
locked-down machine or CI, the run used to print `✓ … new baseline recorded`
right under the shell's own `Operation not permitted`, followed by the path of
a log it had not written. Every later run was then another first run, and
nothing said so.

The writes are now checked. A failure reads `could not record a cache
baseline … whether the cache was edited cannot be checked`, and the last line
reads `log not written`.

### A project's own issue gate is no longer reported missing

The doctor knew only this library's pull-request matcher by name. A project
that refuses a pull request naming no issue through a workflow of its own was
told that nothing refuses one. A gate like that has to read the pull request
body, so the doctor now finds it by that. It reports the gate as *likely*, with
a neutral mark rather than a ✓. The matcher is not this library's, so what it
refuses is not verified, and a notifier reads the body too.

**What you need to do:** nothing.

No file leaves the product. No deny rule is added or withdrawn.

## 0.24.0

**Minor.** The retrospective gate gains its server half. An issue closed by a
merge — `Closes #N` — was never seen by the hook that refuses a bare close,
and on a project that lands work through pull requests that is most closes. An
opt-in workflow now covers it, and `close-issue.sh` gains the three modes it
needs to live alongside it.

Nothing you run is refused that was not refused before. What changes is what
the process guard's refusal tells you, one line the doctor prints, and every
close `close-issue.sh` makes, which now says it was completed.

### A merge-closed issue owes its retrospective too

Measured on one host over a week: more than a hundred issues closed as finished
work, one carrying a retrospective — while every merged pull request named an
issue, because a gate held that half. The method was followed exactly where
something enforced it and nowhere else.

`install/ci/retrospective-on-close.yml` runs on `issues: closed`. An issue
closed as *not planned* or *duplicate* is left alone. One carrying a
retrospective, or a recorded waiver, is left alone. Otherwise it is reopened,
with one comment naming the command that closes it properly.

It waits 45 seconds before reading, because a session that merges and then
posts does so a few seconds later, and reads again after reopening so a
retrospective that lands in between closes it back. If it cannot read the
comments it fails the run and reopens nothing. Its matcher is a separate script
with a suite, and its test for a retrospective is the one `/doctor` counts with,
so the two cannot disagree.

**What you need to do:** nothing, unless you want it. It is a copy, like the
pull-request gate beside it:

```bash
cp "$ORRERY/install/ci/retrospective-on-close.yml" .github/workflows/
cp "$ORRERY/install/ci/retrospective-on-close.sh" "$ORRERY/install/ci/retrospective-on-close.test.sh" install/ci/
```

**What it costs, said before you meet it.** On a project that has been closing
issues by merge without retrospectives, the first days reopen a lot of them.
That is the gate working. An issue you close by hand as *completed* is reopened
too; close it with `--waive` instead, or as *not planned* when that is what it
was. If agents on your project take work from open issues, a reopened one looks
like work — the comment says why it reopened.

It cannot see a merge made by a workflow running on `GITHUB_TOKEN`, a bot
auto-merge for instance, because that raises no `issues` event. `/doctor`'s
count of closed issues without a retrospective still catches those, and now
names this workflow beside the number.

### `close-issue.sh` gains three modes

- **`--no-close`** posts the retrospective and leaves the issue open. `build`
  now posts it **before** the merge this way, so the merge closes an issue that
  already carries one and the workflow never has anything to do. Merging first
  and posting after is the order that loses the race.
- **`--not-captured`** is for closing an issue from a session that did not do
  the work — the usual case after the workflow reopens one. Without it the spend
  table measures whichever session runs it and posts your numbers as the work's.
- **`--waive "<reason>"`** closes without a retrospective, on purpose. It posts a
  marker the workflow reads and writes the local waiver row. The marker shares no
  prefix with the retrospective header, so `/doctor` never counts a skip as a
  retrospective.

Every close it makes now passes `--reason completed`.

### The guard's refusal points at the path that survives the server

When `gh issue close` is refused, the way past it the guard names is now
`close-issue.sh <N> --waive "why"`. The older `ORRERY_WAIVE="why" gh issue
close <N>` still works and still records the row — but only locally, so on a
project running the workflow the server sees a bare close and reopens it. The
refusal and the install guide both say so.

**What you need to do:** if a script of yours closes issues through
`ORRERY_WAIVE`, and you install the workflow, switch it to `--waive`.

### Also

The process guard's own header claimed the server half of this gate had been
filed as separate work. It had not. That sentence is corrected, and the half it
promised is the workflow above.

No file leaves the product. No deny rule is added or withdrawn.

## 0.23.0

**Minor.** A command you have been able to run since the first release starts
being refused, and a hook now runs before every shell call. Both are the same
change: the method's bookkeeping obligations stop being honour-system and start
having a gate behind them — with a supported, recorded way past.

Also here: a pull-request gate that has been named in the manifest since the day
after 0.22.0 shipped and therefore reached nobody, and a doctor that can finally
see an install it has been reporting as absent.

### `gh issue close` is refused unless the issue carries its retrospective

Measured across three projects over one week: **179 issues closed, 218 pull
requests merged, 2 retrospectives.** Nothing in the method had a refusal behind
it, so following it and not following it left identical traces — which is to say
no trace — and the only reason anyone found out was somebody going and looking.

`hooks/process-guard.sh` is a third guard, and it is a different trade from the
two you already have. The Bash guard exists for accidents that cannot be undone
and stays deliberately thin; this one is bookkeeping, where a false refusal
costs an argument rather than a boundary. So it is a separate file with its own
case corpus, and it **fails open**: anything it cannot parse is passed through.
That direction is deliberate and its corpus pins it. A bookkeeping gate that
blocks every command when `jq` is missing gets removed within the hour, and
removing it takes the delete guard with it.

`skills/build/close-issue.sh` is what it refuses the bare command in favour of:
it posts the retrospective and closes the issue in one act, so there is nothing
to verify — the only close that happens is one that posted. It generates the
machine-readable header and the spend table from your session's own transcripts,
which means the half of a retrospective that actually answers *what did this
cost* is the half nobody has to write.

**What you need to do:** nothing, unless you close issues from a script. If you
do, point it at `close-issue.sh` or waive deliberately — see below. If you have
been closing issues by hand and wondering whether the retrospective step was
real, it is real now.

### Skipping stays possible, and stops being invisible

`hooks/waiver.sh` records one line per waived obligation: the act, the reason,
and whether the reason was stated or inferred. **The only way past the gate is a
command that writes that line.**

This is the argument `--no-verify` already earns in a pre-commit hook. The point
was never that skipping is impossible — it is that skipping becomes something
somebody typed. Either a row carries a reason, or the gate was circumvented, and
that is a violation with a name instead of a silence indistinguishable from
obedience.

### The pull-request gate a hook cannot be

`install/ci/pr-names-an-issue.yml`, with `names-an-issue.sh` and its test, now
actually ship. They were added to the manifest one day after 0.22.0 was
published, which means every consumer on that version has been reading an
install guide that does not mention them and running an install that does not
contain them.

A hook cannot do this job. Hooks see commands a session types; a merge closes an
issue server-side, from an event no local hook is present for. Measured across
three projects in one week before this existed: **nine pull requests merged
carrying no issue reference at all**, in projects where the rule was loaded into
every session.

**What you need to do:** it is a copy, not something the plugin supplies at
runtime, because GitHub Actions runs against your checkout and cannot read a
plugin cache. `install/into-project.md` carries the copy step under *Copy in the
one gate a hook cannot be*, and `/doctor` reports when the workflow is missing.

Two things to check before you copy it in, because neither is universal: a
second workflow does not block a merge unless the branch ruleset names its
check, and if your repository already refuses a pull request that names no
issue, you do not need this one. Installing it anyway costs you a duplicate run
on every pull request and buys nothing.

### `/doctor` can see a local-scope install

A plugin enabled in `.claude/settings.local.json` rather than in the tracked
`.claude/settings.json` — which is what any repository whose index other people
read ends up doing, private ones included — was invisible to two checks. In a
project where the plugin was installed, enabled and demonstrably running, the
doctor printed:

```
✗ no orrery install found for this project
✗ enabledPlugins missing/false on branch '<branch>'
```

Both false, and they are the two lines anybody reads first when asking whether
the plugin is on at all. Those two reds are why a working install was believed
to be broken.

Three things changed with it. Enablement is now resolved across **both**
settings files, and the report says **which one answered** — the tracked file
varies by branch, which is what makes *not enabled on this branch* a true
sentence, while the untracked one does not vary by branch and now says so
instead of naming a branch the answer does not depend on. And enabled-versus-
disabled now comes from the install record's own field rather than from a
plain-text block that carries no project attribution: on a machine with orrery
in several projects, that block belongs to whichever one the CLI printed first.
Where the text is too ambiguous to rule out a load failure, the report says
`enabled (load failure not ruled out)` rather than a clean pass it cannot
establish.

**What you need to do:** nothing. If you saw either of those reds and changed
your settings to satisfy them, change them back — a local-scope install was
always correct.

### A correction to what this plugin told you

`skills/doctor/SKILL.md` said that having both `orrery` and `orrery-method`
installed loads the canon twice and that you should disable one of them. That is
backwards, and the doctor's own code has been saying the opposite for weeks:
`orrery` is the machinery and it **declares** the method as a dependency rather
than carrying a copy, so both installed is the healthy state and `orrery` alone
is the failure — every skill loads, every guard fires, and the corpus they are
written against is simply absent.

**What you need to do:** if you disabled `orrery-method` on the strength of that
paragraph, re-enable it. You have been running the machinery without the law it
implements.

### Also

Two shipped rules gain the case that would have caught a real error. *State
owned elsewhere is fetched before it is read* was written about a stale mirror —
a local copy of the same fact — and did not reach the case where your own tree
is not a copy at all but a different artefact ahead of what you published; its
advice now widens from versions to what files an install has and what its
documents instruct. *A command proves only the question it asked* gains a sixth
substitution: a commit message, changelog entry or pull-request title read as a
fact about current state, which is evidence of what somebody meant when they
wrote it and about today establishes nothing.

The deny-list gains no rules and withdraws none. It gains a long measured note
on what a Bash deny rule actually binds — the spelling is matched per
subcommand, an env-assignment prefix and a loop body escape, and the platform's
documentation and the machine disagree on two of the probed spellings. Read it
before assuming a rule covers a spelling you have not tried.

No file leaves the product. No deny rule is withdrawn.

## 0.22.0

**Minor.** Nothing you run behaves differently, but `build` stops asking for
something the method does not require, and the install guide starts asking for
something it always read. Both are corrections to what this plugin *tells* you,
which is the part of a method that executes.

### `build` no longer demands a second model family

The audit tier's requirement read **"a different model family from the
implementers"**, under a heading saying the split is fixed, and the paragraph
below equated family with independence outright.

The corpus says otherwise, and it is the corpus this skill implements: a station
is passed in **a session of its own**, and different model families "on top of
that are an improvement rather than the mechanism […] not what independence
rests on".

So the Audit row now names the session as the requirement and the family as an
amplifier bought where the stake earns it.

**What you need to do:** nothing, unless you wrote the old requirement into your
own `CLAUDE.md`. If you recorded a single-model setup as a deviation from the
method, it is not one — an auditor spawned as its own agent already has its own
context, which is the mechanism. Delete the note.

The error ran both ways, and the quiet direction is the one worth knowing about:
a project with two model families that runs its audit *inside* the implementing
session read as conformant against the old table while breaking the only thing
that produces independence. If that describes yours, the fix is the `auditor`
agent type rather than a model choice.

### The install guide names the debt pool

`skills/debt/SKILL.md` reads a project declaration — the one active area whose
debt feeds the per-task quota — and the declarations table in
`install/into-project.md` never listed it. The word appeared in the table only
inside another row's consequence column, so a reader met the term and took it as
covered.

A project that followed the guide exactly declared labels and a quota, never a
pool, and got the fallback: the area the current task touches. Across several
area labels that is close to none of the narrowing the skill calls "narrow on
purpose", and nothing reported the difference.

**What you need to do:** if you have more than one area label in flight, add
`Debt pool: <the one active area>` to your `CLAUDE.md`. If your project works one
area at a time, the fallback is what you want and there is nothing to change.

### Also

One shipped rule — *a suite proves only the conditions it actually had* — gains
two environment conditions that are properties of the process rather than of the
disk: the uid the suite runs as, which decides whether a permission-based
refusal can be proved at all, and the locale, which decides whether a comparator
agrees with the sorts feeding it. Both were learned by moving a suite onto a
machine that disagreed with every machine it had run on before.

No file leaves the product. No deny rule is withdrawn.

## 0.21.0

**Minor.** `doctor` starts failing runs it used to pass. If `orrery` is
installed and `orrery-method` is not, the doctor now says so and exits non-zero —
because the corpus this plugin's skills are written against is, from this
version, a separate plugin that orrery declares as a dependency.

Nothing else changes. No skill behaves differently, no deny rule is withdrawn,
and no file leaves the product.

### What is new

`orrery-method` is the method itself: the corpus in English and Russian, a canon
that loads into every session, and a skill that routes to the document answering
a question. It is published on its own, and `orrery` depends on it rather than
carrying a copy — one corpus, one home, and no second copy to fall behind the
first.

The doctor grew a check for that arrangement. It reads every installed plugin
whose name starts with `orrery`, so a rename or a third product is named rather
than silently missed, and it reports three states:

| Installed | Verdict |
|---|---|
| both | healthy |
| `orrery` alone | **fails** — the machinery is here and the method it implements is not |
| `orrery-method` alone | reported: the corpus, without the machinery that executes it |

### What you need to do

Nothing, in the ordinary case: the dependency installs with orrery, so updating
brings the method with it.

If your first doctor run after updating says the method is missing, the
dependency did not install — most often because the marketplace refused the
cross-marketplace reference. Reinstall orrery. If it recurs, report it; that is a
defect here, not a setting on your side.

### Why the failure is worth an exit code

Every skill still loads without the corpus. Every guard still fires. The plan
ruling still runs, the gates still run, the evidence package is still written —
and the method all of them are written against is simply not in the session.
Nothing errors, nothing is red, and the only signal that anything is wrong is
that the answers are subtly the answers of a session working from memory.

That is the class of failure this doctor exists for, and the only honest report
of it is a red one.

## 0.20.0

**Minor.** `doctor`'s drift check starts running on installs where it had been
skipping since the day they were installed. If your project never wrote an
`extraKnownMarketplaces` entry into its own `.claude/settings.json`, that check
has never once told you anything — and it did not look like it was failing,
because a skip leaves the run green and the report's row reads `n/a`.

Nothing else changes.

### What you need to do

Nothing to your settings. No deny rule is withdrawn, no file leaves the product,
and no other command behaves differently.

One thing to expect on the first run after updating: if this check has been
skipping for you, it will now produce a verdict, and that verdict may be that
your cache is stale. That is not a new problem appearing — it is an old one
becoming visible.

### Where the marketplace source is read from

The drift check compares the SHA recorded when you installed against the source's
current HEAD. It is what catches a source that has moved on **without a version
bump**, which no other check here does.

To do that it has to know where your marketplace lives, and that was read from
one place:

```sh
jq -r '.extraKnownMarketplaces.orrery.source.source' \
  "$PROJECT/.claude/settings.json"
```

No entry there, no source, no check — for as long as the install existed. Claude
Code, meanwhile, records every marketplace it knows in
`~/.claude/plugins/known_marketplaces.json`, keyed by name, with a `source`
object of exactly the shape the project entry uses. The answer was usually
already on the machine.

Both files are now read, your project's entry first — a project that writes its
own entry means it, and the two can disagree. Which file answered is named in the
messages, because a source path that will not resolve is worth chasing in the
file that named it. Where neither has it, the skip says so and names both places
it looked, instead of printing the empty value it found.

### What was deliberately left alone

A skipped drift check is still a `–`, not a `✗`. A checked-out copy rather than
an installed one legitimately has no marketplace source to compare against, and
failing a project for that is how a doctor stops being run at all.

### How this surfaced

The duplicate-`installPath` defect fixed in 0.19.0 lived in a project where this
check had never run once. It was found only when somebody added the missing entry
by hand and the check ran for the first time. The finding did not come from an
insight — it came from a check finally being allowed to run, which is the whole
argument for this change.

## 0.19.0

**Minor.** `doctor` stops reporting two failures that were never true. If you ran
it on 0.18.0 and were told your install had been edited in place, or that your
cache was stale against a SHA identical to the one beside it, nothing was wrong
with your install and nothing needs reinstalling.

Minor rather than patch because two checks go from ✗ to ✓ on a healthy install,
and observable behaviour counts in either direction. Nothing else changes.

### What you need to do

Nothing to your settings. No deny rule is withdrawn, no file leaves the product,
and every other command behaves as it did.

If you reinstalled the plugin because `doctor` told you the cache was edited,
that reinstall was unnecessary and harmless.

### `.in_use` is a directory, and the exclusion was written for a file

The cache-integrity check digests every file under the install path and compares
it against the digest taken at install time. Claude Code writes its own marker
into that same directory, which moves on its own, so the digest excluded it:

```sh
find "$install_path" -type f ! -name '.in_use' …
```

`.in_use` is a directory holding one file per live session, named after the PID.
`-type f` never yields the directory itself, so the name filter had nothing to
reject and every session marker went into the digest. Opening a second session
changed the digest, and the check called it an edit:

```
✗ cache unedited: no — edited in place
```

The exclusion now matches the path as well as the name, so both shapes are
covered.

### One install path, several projects, several SHAs in one variable

The staleness check reads the SHA recorded at install time out of
`installed_plugins.json`, matching on the install path. Installing at project
scope in more than one project produces one entry *per project*, all carrying
the same path — so the query returned two SHAs joined by a newline, which can
never equal a 40-character live SHA.

The report printed the first seven characters of that value, which truncated the
second copy away and produced a mismatch against what looked like itself:

```
✗ cache is stale: cached @72e56ff (0.18.0), source is @72e56ff
```

The query now takes the first match. A single-project install was never affected,
which is why this survived: the shape that triggers it is having installed
orrery in two places.

### Both were invisible from inside the tests

The suite planted `.in_use` as a plain file — the one shape the old filter
handled — so the fixture agreed with the code instead of with a real install.
Both defects now have probes built the way the cache actually looks, and each
one goes red when its own fix is removed.

## 0.18.0

**Minor.** One file you run starts refusing something it used to pass, and the
first thing it catches is a defect this release also fixes: `plan`'s own
description was not valid YAML, and had not been for as long as anyone can date.

### What you need to do

Nothing to your settings. No deny rule is withdrawn, nothing you have merged into
your own needs removing, and no file leaves the product.

Two files change. `skills/plan/SKILL.md` is a one-line correction with no
behaviour behind it. `skills/sharpen/check-claims.sh` gains a check, which means
it can now refuse a tree that passed on 0.17.0 — only a tree you have edited
yourself, since the shipped one is clean.

### A description Claude Code reads and a parser refuses

`plan`'s frontmatter carried this:

```yaml
description: Produce a plan … including a one-line one: it prices the work …
```

A plain scalar in a YAML block mapping may not contain a colon followed by a
space. That line ends the value at `one` and leaves `it prices the work` where a
key belongs, so a strict parser refuses the entire block:

```
mapping values are not allowed in this context at line 3 column 233
```

Claude Code loaded the skill anyway. Its reader splits the line on the first
colon rather than parsing it, so the description displayed intact in every
session — which is exactly why nobody looked. `description` is the only field
read when deciding whether a skill fires, and the one place it was whole was the
place that needed it least. Anything else reading the tree got a parse error.

The fix is quotes. Nothing about what the skill does or when it fires changes.

### The reason it survived is that nothing read frontmatter as YAML

`check-claims.sh` greps a frontmatter block for the fields it cares about, one
name at a time, and never asks whether the block parses. `claude plugin validate
--strict` validates the marketplace manifest and does not descend into a skill.
Both were green on the file above, for every release it shipped in.

A twelfth check closes that: every value in a skill, agent or rule frontmatter
that is unquoted and carries a colon followed by a space is now named and
refused.

**Its ceiling is stated rather than implied.** This is one pattern, not a YAML
parser. Colon-plus-space is the rule prose trips over; tabs, stray anchors and
unbalanced quotes go unchecked, and the first one of those to land is the
argument for putting a real parser behind it. The comment above the check says
so, so the next person meets it as a decision rather than as a gap.

Agreement with a real parser was measured rather than assumed: Ruby's
`YAML.safe_load` over all 74 frontmatter blocks in the workshop returns the same
verdict — one unparseable before the fix, none after.

## 0.17.0

**Minor.** The guard starts refusing things it used to allow, the call log starts
recording something it never saw, and `build`'s retrospective stops reporting
numbers it had made up. Two of the three were invisible from the inside: a check
that cannot fire and a log that looks complete read exactly like a clean result.

### What you need to do

Nothing to your settings. No deny rule is withdrawn, and nothing you have merged
into your own needs removing.

**Two things will behave differently, both deliberately.** Commands that the
Bash guard used to allow are now refused — see below, and if one of them was
load-bearing for you, that is worth knowing before you meet it mid-task. And
`orrery:call-log` begins writing a row for every `Skill` invocation, so a log you
already keep grows a kind of line it has never held.

**One rule file leaves the product.** Under `rules/process/`, the file
`fix-it-now-if-cheap-and-adjacent.md` is replaced by
`fix-what-you-find-when-you-find-it.md`. Nothing of yours points at the old path
unless you wrote it into something by hand.

### The guard was walked past by one keystroke of casing

Two of its refusals matched paths case-sensitively while the section beside them
matched case-insensitively — the same statement, the same subject, opposite
treatment, with nothing marking the difference as deliberate:

```
  §1  home credential stores            §4  the reserved operation
  ────────────────────────────          ─────────────────────────────
  cat ~/.aws/cre*        REFUSED        …/permissions-check.sh --reconcile  REFUSED
  cat ~/.AWS/cre*        allowed        …/Permissions-Check.sh --reconcile  allowed
  cat ~/.Ssh/config      allowed        bash …/PERMISSIONS-CHECK.sh …       allowed
```

**macOS's default filesystem is case-insensitive**, so every "allowed" line above
opened exactly the file the refused line names. macOS is one of the two platforms
the guard models. Both sections now fold case, and the corpus carries the variant
spellings so the next edit cannot quietly drop them again.

### The call log never saw a skill run

Its matcher listed `Agent`, `Edit`, `Write`, `NotebookEdit` and `Bash`, and no
skill invocation was recorded anywhere — so which of this library's own skills had
ever run was unknowable, and the gap was invisible because the log looked
complete. It had already produced a false statement in a report.

`Skill` joins the matcher. The kind column carries the skill name where the tool
is `Skill` and the subagent type where it is `Agent` — the tool name in field
three says which reading applies, so a skill named `critic` and an agent typed
`critic` are never confused. The record format is unchanged: no eighth field, and
still no content of any call.

Skill invocations also stop being counted as spawns anywhere that counts.

### `build`'s retrospective was reporting numbers it had reconstructed

The totals in the retrospective comment — agents, tokens, cost — were recovered by
re-parsing the markdown the script had just rendered, with `awk -F'|'`. One pipe
character inside an agent's description shifted every column, and 140 output
tokens were reported as 0, including inside the machine-readable block. The totals
now come from the data the table was rendered from. The script has a suite, and
seven of its cases go red against the version that shipped before this one.

### Canon gained two clauses, and both are about what you are already doing

**§2, on surgical changes.** A defect is not a drive-by: something *wrong* — a
wrong answer, a check that cannot fire, a claim the code does not keep — is fixed
the moment it is found, in the change you are already making, at whatever size the
fix turns out to be. What stays deferred is code outside the repository you do not
control. Dead code is still flagged rather than deleted; it is not telling anyone
anything false.

**§7, on the owner's attention.** The prose beside a shape says only what the
shape cannot. A paragraph restating the diagram spends that attention twice on one
fact, and depth is held rather than spent — everything else waits to be asked for,
and asking is cheap.

### Three rules, two of them new to you

- **Every merge is recorded in an issue** — the pull request names it, and work
  found mid-task joins the issue already open rather than starting a new one.
  Earned from a merge that reached a default branch with nothing in the tracker
  behind it.
- **A report is a shape plus what the shape cannot say** — the practice §7 now
  states, written down because it was holding only while somebody remembered to
  ask for it.
- **Fix what you find when you find it** replaces the older, narrower rule about
  fixing what is cheap and adjacent. "Cheap and adjacent" was the test being
  applied, and it deferred a finding that produced a wrong result in its own
  subject matter. The test is *is this wrong*, not *is this small*.

### `sharpen` — a correction is not a change

Its one-item-at-a-time rule is about decisions. Where a project states something
about itself that the disk contradicts, there is nothing to decide — the fix is
what the file already says — so corrections go as one batch and the batch is one
item. Anything whose fix could reasonably be written two ways is a change, and
goes alone.

## 0.16.0

**Minor.** Mostly the library correcting what it says about itself, which sounds
like housekeeping and is not: three of the corrections were sentences a reader
would have acted on. Plus one rule that got wider, one agent that goes, and a
skill that now knows what to do when a bug only reproduces somewhere else.

### What you need to do

Nothing. No deny rule is withdrawn, and nothing you have merged into your own
settings needs removing.

**One agent type disappears.** `orrery:planner` is gone. If you have written it
into a script, a workflow or a prompt, it will stop resolving — see below for
why it never did anything you would have noticed.

### `orrery:planner` is removed, having never been spawned

`plan` was written throughout as though a planner agent ran: a node in its route
table, "its brief opens with the route", "Planner revises against the findings".
Its only spawn instruction names `critic` and `architect`. Nothing anywhere
named the type, so its model pin and its tool restrictions had never once
applied.

Two honest fixes existed. Routing to it would have added an agent to every
planned change including the route defined as spending nothing; what that buys
is a model pin on the one step whose job is to write the plan. So the role
language goes instead. `plan` drafts in the session that invoked it, and spends
agents only on reading what it wrote — which is what it was already doing.

### `verify` gained a fifth condition, and `diagnose` gained a rung

`verify` asked four things of a proving command: red-capable, deterministic,
fast, unattended. All four are properties of the command; none was about what
the command **reads**.

The fifth is **reading the real thing** — the environment, the inputs and the
state it touches are the ones the claim is about — and it arrives with the
corollary that catches people out: *deterministic has no environment
coordinate*. A command green on every run here and red on every run there
satisfies determinism on both machines. Two machines disagreeing is not
flakiness, and a retry is the wrong reflex.

`diagnose` imports those conditions, and that is why "fails on CI, passes
locally" had no path through it: all six rungs of its ladder run where you are,
so that class walks the whole ladder without going red — and the skill then
asked which rung you landed on while forbidding you to open a file. It now has a
seventh rung, where the reproduction is the difference between the two
environments and the loop runs on the side that is red.

### One rule got wider, one is new to you

The rule about running gates where nobody works now covers both conditions a
suite most often lies about: the **machine** it ran on, and the **size** of what
it was handed. It absorbed a second rule rather than sitting beside it — case
coverage, environment coverage and scale coverage are three axes, and being
complete in the first proves nothing about the other two.

`learn` also stops claiming that every rule in the set was earned from an
incident. Most were. A few are declared policy — about a harm nobody wants to
meet even once, like licensing — and they carry `evidence:` naming the risk
rather than an incident. The difference decides how a rule loses an argument: an
earned rule wins on what it cost, a declared one only on the risk it names.

### Skills that seem to both fire

The index now says which one wins: **the one that names the other**. Where
neither does, take the one whose description names what you actually asked for
rather than the one with the wider scope — a skill claiming *any change* or
*anything* is stating what it charges, not staking a claim on the work.
`pare` and `verify` gained the clauses they were missing, and `diagnose` now
says that fixing a local, obvious bug on the spot **is** planning's cheapest
route rather than a skipped step.

## 0.15.0

**Minor.** Four rules you did not have before. Nothing else changes: no skill,
no hook, no agent, no deny rule.

No deny rule is withdrawn by this release. Nothing you have merged into your own
settings needs removing.

### Four more rules, all about tooling rather than about us

Rules load by scope, so these cost you nothing until a call enters `craft` — at
which point one line each arrives with the rest. All four had been earning their
keep in the workshop and were never shipped, which is a gap in what was
promoted rather than a judgement that they were too local.

**`gates-must-run-where-nobody-works`** — a suite that has only ever executed on
developers' machines has been passing against what those machines accumulated.
The incident behind it: a check resolved a path against the filesystem, that
path always exists where the tool has run, and the case was green in every
pre-commit and red the first time it ran anywhere clean — after shipping twice.

**`make-the-tool-say-why-before-deciding-why`** — read a refusal before theorising
about it, and probe the path that actually failed rather than the one that is
easy to type at a prompt. Four wrong conclusions about one sandbox came out of
skipping both halves.

**`name-the-members-never-the-count`** — a count in prose decays on its own, and
the dangerous form is the one spelled as a word, because a checker that catches
`[0-9]+ skills` does not catch "the four phases". A stale digit is an error; a
stale word is an error wearing a passing test.

**`state-owned-elsewhere-is-fetched-before-it-is-read`** — a local mirror answers
the right question with full confidence whether or not it was refreshed, and
every local reading agrees with every other because they descend from one
snapshot. Cross-checking locally raises confidence while proving nothing.

### Why this is a minor and not a patch

A rule that loads is behaviour you can observe. Four of them arrive in sessions
that touch `craft` work, and they will argue with choices you would otherwise
have made — which is the point, and is worth knowing before you update rather
than after.

## 0.14.0

**Minor.** Two fixes, and one of them changes what the Bash guard refuses. A
command that *starts* being refused counts the same way a withdrawn refusal would,
so it is named below with what does and does not change.

No deny rule is withdrawn by this release. Nothing you have merged into your own
settings needs removing.

### The Bash guard reads past `source`

The guard strips wrappers before judging a command, so `sudo`, `env`, `xargs`,
`bash -c` and a container `exec` all reveal what they actually run. `source` was
not on that list, and `.` never needed to be — it has no letter in it, so the
guard's "punctuation is not a command" line already dropped it.

So the two spellings of one shell builtin got different answers, and the letters
one won: anything sourced was judged on the word `source` rather than on the
script it runs, and every rule that decides at the verb stopped there.

**What starts being refused:** the sourced spelling of the one command this guard
reserves for you — the reconcile mode of the deny-list check, which records every
missing rule as one you declined on purpose. The other spelling was already
refused. A nonsense form like `source rm -rf ~/dev` is now read as `rm` and
refused too.

**What does not change:** sourcing an rc file, a virtualenv activation or a shell
library, and the read-only modes of the same check. Measured against the previous
guard over every `source`-led shape worth trying: three verdicts move and all
three tighten, none loosen.

### `sharpen`'s claim checker explains a mismatch under a sandbox

When the plugin manifest and `skills/` disagree, the checker printed the
difference with process substitution. Under the platform sandbox an external tool
cannot open the descriptors that hands it, so the *explanation* of a real failure
failed with `Operation not permitted` — and what you read was an error rather than
a difference.

The verdict never depended on it. Only the explanation did, and now it survives
the sandbox, which is the ordinary way you would run this from a session.

## 0.13.0

**Minor.** Behaviour you can observe changes in four places, and one of them is a
bug fix worth updating for on its own: with the call log enabled, a relative log
path used to create a new log in every directory a session worked in.

### What you need to do

**If you enabled `ORRERY_CALL_LOG` before this release, look for strays.** The
path was resolved against the working directory of each tool call, so every
change of directory started another log. A `.gitignore` line is anchored to the
directory holding it, so the copies were not ignored and could be committed.

```bash
find . -name orrery-calls.tsv -not -path ./.claude/'*'      # look first
git ls-files '*orrery-calls.tsv'                            # any that got committed
```

They hold no content — a hashed session id, tool names and timestamps — so
removing them is tidying rather than a security step. Nothing new appears after
updating.

No deny rule is withdrawn by this release. Nothing you have merged into your own
settings needs removing.

### The call log records outcomes, not just intent

It used to write one line when a tool call was *proposed*. A call refused by a
guard, by the permission system or by you looked exactly like one that ran.

Now a successful call writes two lines — `call` and `ran` — under one
`tool_use_id`, and a call that was stopped writes only the first. Reading the
pair tells you what happened; the absence needs no list of the ways a call can
be stopped, so no way of being stopped is missed.

What it cannot tell you: refused, errored and interrupted are one number. An
unpaired line means "did not complete", never "was refused".

**Cost, stated plainly:** one extra hook invocation per successful tool call.
The log has seven fields now instead of five, appended, so anything reading the
first five still works — but anything *counting rows* now counts double, and
should filter to `call` lines. `orrery:report` already does.

### `orrery:doctor` reports the platform sandbox

The defence has five layers and installing this plugin gives you three. Layers 4
and 5 are a `sandbox` block in `settings.json`, and a plugin cannot write that
file — the same reason it never merges the deny list for you.

That was true before and nothing said so. The doctor now reports the sandbox as
on, off, or absent, and **fails the run for none of them**: whether to sandbox is
your decision. The install guide gained the block to paste and an honest account
of what it costs day to day.

### The deny-list drift report is ranked

When rules are missing from your settings, they were listed flat, in whatever
order they happened to be in. A list opening with thirty enumerated `git
checkout` path variants buries the three that let a credential be printed.

Grouped by class now — credentials, the session's own control plane,
irreversible data loss, then everything else — and the one line a session shows
names the worst class present and how many are in it.

### Reports arrive with a shape

Canon §7 said what reaches you and never in what form. It now asks for a table,
a list or a diagram before prose, in both directions: what an agent reports to
you, and what it asks a subagent to return.

### `sharpen` counts from a stated denominator

Two corrections to the skill that reads your history for patterns. It now reads
every transcript, or says how many it read — a pass that quietly took the newest
few produced counts low by a factor of three. And a candidate is not promoted to
a finding until the other side of the conversation is checked: a complaint is
what you perceived, not proof of what the agent did.

## 0.12.1

Nothing changes for a project that installs this plugin. The release exists so
that the next one can be made by merging a pull request instead of running a
command.

### What you need to do

Nothing. No skill, hook, rule or deny rule moved, and no behaviour in a session
is different. Update at your convenience or wait for the next release that
carries something for you.

### What is in it

One file: `.github/workflows/release.yml`. It fires when a release pull request
is merged here, reads the version out of the branch name, refuses unless the
manifest agrees with it and the release notes exist, then tags the merge commit
and publishes those notes as the page.

It matters because the last step of publishing used to be a command somebody had
to remember to run, on a machine, after the merge. A tag that nobody applies is a
release consumers never see — and the gap between "merged" and "tagged" is
exactly where that is easy to forget.

## 0.12.0

### What you need to do

Nothing, unless this release or an earlier one added a deny rule you have not
merged. `hooks/permissions.json` is copied into your project's
`.claude/settings.json` by hand at install, and nothing has ever told you when
that copy fell behind. From this release something does: one line at session
start, and only when the answer changes — merge the rules and it stops; change
nothing and it stays quiet until the answer is different. `orrery:doctor` lists
exactly which rules are missing, and prints the `--reconcile` command with its
path already filled in. If you declined some on purpose, record that once with
that command; it writes `.claude/orrery-deny.json` in your
repository, so the decision is committed, reviewable, and true for everyone on
the team rather than for one laptop.

The match is by exact rule text. If you narrowed a rule rather than copying it —
`Read(/Users/someone/**/*.key)` for our `Read(**/*.key)` — it reads as missing,
and `--reconcile` is the right answer.

Worth checking now even if you have never seen the message: release 0.10.8 moved
nine classes of rule out of the Bash guard and into the deny-list — `git
checkout .` in all its spellings, `gh auth token`, `~/.claude/**`, `**/*.key`,
`~/.config/gh`, `~/.config/gcloud`, `~/.azure`, `/boot`, `/lib`. If your copy
predates that release, the guard stopped refusing them and nothing took over.

### Why it took a release to notice

An install was found sitting 28 rules behind the shipped deny-list, more than a
month after the release that added them, with every check in `orrery:doctor`
green. The missing ones were exactly the rules that release had handed over from
the Bash guard: the guard was shrunk *because* the deny-list had picked them up,
and in the plugin it had — in a settings file nobody re-merged, it had not. No
part of the system was in a position to say so, because nothing had ever
compared the two lists.

### The check

`hooks/permissions-check.sh`, a `SessionStart` hook with the `startup` matcher:
once when a session begins, and not again on `/clear` or a resume.

It compares as a **subset**. Rules you hold that this plugin does not ship are
never mentioned and never counted, and the `allow` block is not compared at all —
those rules name this plugin's own scripts by path and are none of your
project's business. It reads your project settings, your project-local settings,
your own user settings and any managed policy, so a rule you keep at user scope
counts as merged.

**It never writes a settings file, at any scope.** The finding is emitted as a
`systemMessage`, which reaches you and not the model, so nothing here can decide
to widen your permissions on your behalf. The one file it writes is the decline
record, and only when you type `--reconcile`.

**A comparison that could not be made is said out loud.** No `jq`, a settings
file that will not parse, a shipped list that cannot be read: each of those
prints what happened rather than nothing. Silence would read as all-clear, and
that reading is the whole of the failure above.

Its suite ships beside it — 36 cases, run by the same gate that runs the other
hook suites.

### `orrery:doctor` gained a seventh check

It calls `--report` rather than repeating the comparison, so there is one
implementation and one answer. Three outcomes are kept apart: **current**,
**behind** — the missing rules printed underneath, and below them the
`--reconcile` command with the plugin root resolved, because that path moves on
every update and no document can carry it — and **could not be compared**, which
is not a drift finding and says so in those words. `--report`
prints how many rules you have on record as declined on every run, clean ones
included, so a `--reconcile` typed in error cannot become invisible.

### The install page says the merge recurs

`install/into-project.md` told you to merge the deny-list once, at install. It
now says the part that was missing: every release that adds a rule adds it to the
file you copied by hand, so this is a step that comes back rather than one you
finish. It also documents `--reconcile`, why that record belongs in the
repository rather than on one machine, and why nothing here merges the list for
you.

Pre-1.0: skill names and layout may still move between releases. `jq` must be on
`PATH` before any hook fires — without it this check reports that it could not
run, which is the one thing it must never do silently.

## 0.11.0

Four ways past the Bash guard, closed. Three commands it refused that it should
never have refused. And a doctor that can tell an edited install from a fresh
one.

This is a minor rather than a patch because commands change answer in both
directions. If you have scripts or habits built on either, read the two lists.

### Commands the guard now refuses

Each of these walked past every rule in the guard, not merely the deletion rule.

- **`\rm -rf ~/dev`** — and `'rm'`, `"rm"`, `r""m`, `rm${IFS}-rf`. The guard
  compared the raw token while the shell removes quoting before deciding what to
  run. A backslash is what people type to step around an `rm -i` alias, so the
  delete boundary was one keystroke deep.
- **`docker exec <container> rm -rf ~/dev`** — and the `podman`, `nerdctl`,
  `kubectl exec` and `docker compose exec` spellings. A container runner is a
  wrapper like `sudo`, with one extra word to step over.
- **`pnpm exec rm -rf ~/dev`** — and `yarn exec`, `npm exec --`. Same wrapper
  shape, different family.
- **`npx -c "rm -rf ~/dev"`** — inline shell, exactly like `sh -c`.
- **A command carrying more than about a hundred segments.** The guard costs
  three processes per segment, and past that it could not finish inside its own
  timeout — where it is killed rather than refusing, so every rule stopped
  applying. It now refuses and says how to split the command.

### Commands the guard no longer refuses

- **A multi-line quoted argument containing a command.** A commit message with a
  command in its body, an issue body quoting a shell line, any tool handed a
  multi-line string. The guard separated segments with a newline and read them
  back a line at a time, so a newline *inside* a quoted argument split it into
  imaginary commands.
- **Prose naming a destructive SQL statement.** `git commit -m "docs: why DROP
  TABLE is denied"` and `grep -rn "DROP TABLE"` were refused. The rule now
  requires a database client at the head of the segment, which is the shape the
  git rules already use.
- Both directions are pinned by cases, including what the second one gives up:
  `echo "..." | psql` and `cat schema.sql | psql` reach a database and are not
  seen, because the client and the statement are in different segments.

### What the guard still does not cover, stated rather than implied

`docker run` with a bind mount. The container path would have to be mapped back
to the host path to mean anything, and an image can delete on start with no
command in the line at all. The guard's header now says the part that makes this
matter: **behind a container there is no second layer** — the sandbox confines
the process running `docker`, and `docker` hands work to a daemon outside that
confinement. Two `allow` cases in the corpus keep this a claim rather than a
silence.

### The doctor sees an edited install

`orrery:doctor` compared the recorded commit sha of your installed cache against
the source. That answers whether a different revision was installed; it cannot
answer whether a file inside the install was edited afterwards — the recorded
sha does not move when that happens. A content digest now answers the second
question. The baseline is trust-on-first-use, so an edit made before the check
first ran on your machine is recorded as the baseline; every edit after that is
reported.

Its state directory moves from `~/.claude/orrery-doctor-log/` to
`~/.claude/orrery/doctor/`, carrying existing history on the first run.

### The call log cannot be forged

With `ORRERY_CALL_LOG` set, one tool call could write two lines: a newline in a
field the caller controls ended the record early and began another, with a
chosen timestamp and a chosen session fingerprint. The log exists because a
session that ignores its instructions cannot be trusted to report that it did,
so a session that can also write into it leaves nothing worth reading. One call
now writes one line.

### A self-check that printed a failure and exited zero

`skills/sharpen/check-claims.sh` looks for a `hooks` key in `plugin.json`
duplicating the auto-discovered `hooks/hooks.json` — the shape that makes every
install fail to load with "Duplicate hooks file detected", and which
`claude plugin validate --strict` passes.

It found that shape, printed a red line, and exited 0 anyway: it called the
function that prints without the one that moves the failure counter. So the one
check covering a defect that breaks every install was green in any hook or CI
job reading the exit code. Fixed, and covered by a mutation suite.

The same file now also reads *every* version-shaped string in the README rather
than the first one. The version badge on this page had been two releases behind
while the check reported the version consistent, because it matched the prose
form in the footer and never the badge.

### Recording tool calls needs a gitignore line

`install/into-project.md` told you how to switch the call log on and never
mentioned that its path has to be ignored. The file grows by a line on every
tool call and is trimmed from the head at its cap, so committing it puts a
conflict in front of everyone who runs a session in your repository — and the
hashed session id it carries tells a second reader nothing. The instruction now
says so in the same place it tells you to enable it.

### Windows

Still unsupported, and the README now says support is planned and names the
three specific obstacles rather than leaving you to find out at the first
command.

---

Version 0.10.9 was prepared and cancelled before it shipped; everything it
described is in this release.

## 0.10.8

A loader that stopped loading, two guards that now have tests, and a smaller
guard with a larger deny list behind it.

### One malformed rule file silenced a whole scope

`hooks/rules-loader.sh` closed its frontmatter reader with `next` inside an awk
`END` block. That is illegal there: awk exits non-zero instead of skipping the
file, `set -e` takes the loader down with it, and every rule in that scope stops
arriving — not just the one that was malformed.

Nothing reported it. A loader that emits nothing looks exactly like a scope with
no applicable rules, so the failure was a session quietly working without the
layer it was supposed to be carrying.

Fixed, and pinned by the suite that found it.

### Every hook that runs in your session now has a test

Four of them had none: the Agent guard, the two loaders and the compaction
prompt. The Agent guard runs before every subagent spawn and had a single
assertion — that it refuses when it cannot parse its own input — while three
documents said it had a corpus.

Each now has one, beside the file it tests, and the two guards have a mutation
pass that proves the corpus still pins the code rather than merely running next
to it. `hooks/guard-test-lib.sh` holds the loops both guard suites use; what
each states for itself is the payload shape, the fail-closed probes and which of
its own lines are decisions worth mutating.

The Agent guard's accepted limit is now written as a case rather than left to be
rediscovered: a brief that mentions `SendMessage` without meaning it passes, and
no grep can tell the two apart.

### The Bash guard is smaller, and the platform carries the rest

The section that reasoned about system trees is gone — it was the largest thing
in the file, and it defended by matching strings against a list of readers,
which is the layer that keeps failing across every harness surveyed. The deny
rules take that over: file reads and edits are matched by Claude Code itself,
which the guard cannot be talked around.

The destructive git verbs went the same way. The guard now refuses only their
global-option form, because the deny list already carries the plain ones — and a
check now fails if a rule the corpus defers to has been dropped from
`hooks/permissions.json`, so that hand-off cannot rot into a comment.

What stays in the guard is what no other layer does: deletion outside the
session scratchpad, and access to credential stores and machine config from
inline interpreters. Those two sections carry a note saying why they are not the
duplication they look like where a sandbox is switched on.

`hooks/permissions.json` grows to 121 deny rules and gains an `allow` block.
That block is Orrery's own gate scripts by path — in your project those rules
match nothing, and `install/into-project.md` now says so rather than leaving you
to merge a list that does nothing for you.

### Hook matchers are anchored

`Agent|Task|Edit|Write|NotebookEdit|Bash` matched any tool name containing one
of those words, not the tool itself. They are anchored now, `Task` is gone, and
the two guard timeouts are raised to fit the work they actually do.

### The shipped bytes stopped carrying workshop provenance

Files that ship verbatim were carrying tracker references and dated incident
narratives — a pointer to an issue in a repository you cannot open. The incident
stays, since a guard's comments are where the reason for each line lives; the
date and the number are gone, and the publication scan now refuses both classes.

### One rule retired

`arm-auto-merge-only-when-told` required an explicit instruction before arming
auto-merge. Where the standing instruction is the opposite, the rule fires
against the person whose incident produced it. Retired rather than inverted, and
its two cross-references go with it.

Pre-1.0: skill names and layout may still move between releases. `jq` must be
on `PATH` before any hook fires.

## 0.10.7

A guard that stopped refusing ordinary work, a planning skill that has to run
something, and a recorder you can switch on.

This release was audited before it was assembled, by an agent that did not write
it. That audit found six commands the guard used to refuse and had stopped
refusing — two of them introduced by the very changes meant to make it safer.
All six are fixed below, and they are the reason this release is worth taking.

### The Bash guard stopped refusing read-only work

The command splitter cut on operator characters wherever they appeared,
including inside quoted strings. A grep with an alternation, a jq filter, a
heredoc delimiter and a shell keyword each arrived at the head of a segment and
were read as commands nobody had listed — nine refusals of plainly read-only
commands in a single session.

The inconvenience is not the point. This guard's own denial text says that a
refusal which gets routed around is the failure it exists to prevent, and during
that session it was routed around twice before the cause was found. A guard that
cries wolf teaches people to walk past it.

Splitting is now decided by what the shell would actually interpret: nothing
inside single quotes, only substitutions inside double quotes, everything
outside. Redirects still split everywhere, because inside an awk program a `>`
really is a write. Heredoc bodies are data rather than shell. Shell keywords and
the loop variable after `for` are syntax, not commands. A variable holding a
path is an assignment, not a verb.

Two things that closed rather than loosened: an interpreter fed by a heredoc is
running inline code exactly as `-c` does and is judged on those terms, and a
command substitution now starts a fresh context so the quotes around it stop
leaking into it.

### An open heredoc was hiding the rest of the command

Found by the audit, and the most serious thing in this release.

The splitter entered heredoc-body mode on any `<<` and left only at a line
exactly equal to the delimiter — so anything it mistook for an open heredoc
swallowed everything after it, including a deletion or a write to a system
directory. Four ways in: a herestring `<<<`, whose delimiter scanned as `<`; an
arithmetic left shift `$((1<<n))`; `<<-` with the tab-indented terminator bash
allows; and `cat <<EOF>/dev/null`, where the redirect was taken into the
delimiter.

Each is fixed, and two backstops now make the class safe rather than the four
instances: a delimiter has to look like a word, and its terminator has to
actually appear ahead in the input. Both are checked before the body is trusted
to end.

Also from the audit: ANSI-C quoting (`$'...'`) inverted the quote state for the
rest of the command, and deletion verbs were matched case-sensitively on a
filesystem that is not — `RM -rf` runs the same binary as `rm` and matched
nothing.

### A delete could land one character outside the scratchpad

The check that a deletion targets the session scratchpad compared a prefix and
nothing else, so a sibling directory whose name merely began with the same
string passed it — as did a path that reached one through `..`.

### The Write and Edit tools were missing three system trees

The Linux system trees were in the Bash guard and absent from the deny-list, so
on Linux a write there was refused through the shell and allowed through the
editing tools. The deny-list is 99 entries.

### `plan` has to run something before it plans around it

A question whose answer is a number or an observable behaviour is now settled by
running the smallest thing that answers it, and the result enters the plan as a
fact. Bounded so it stays a question rather than the start of the work: nothing
written outside the scratchpad, no external service changed, the code thrown
away and only the result kept.

VERIFIED has a definition — a command was run, its output was read, and the
command is written beside the assumption. A three-tier confidence scale handed
out with no command behind it is the evidence rule suspended at exactly the
point where it decides a design.

The route is chosen by the *kind* of uncertainty rather than its size.
Uncertainty about the present is settled by a reader; uncertainty about the
future is not, and hiring more readers for it is the most expensive mistake
available. After a spike the route is decided again, usually one step lower.

The pre-mortem moved from the heaviest mode to all of `consensus` — it was
behind the narrowest gate in the file while being the only technique there aimed
at assumptions nobody stated. And the iteration cap counts the work rather than
the document: two rounds per plan, with nothing counting plans, is how five of
them each stayed inside the limit while ten review rounds produced no code.

### `debt` could no longer tell an empty pool from a blind one

A debt issue filed without a scope label, then a pool query that filters by
scope, returns nothing and reports a clean pool. The unfiltered count now runs
first, and debt existing while the pool reads empty is named as a defect with a
fix rather than as a result. Both queries page to 200, because a page boundary
and a clean tracker look identical.

### Optional: record which tools were called

Set `ORRERY_CALL_LOG` to a path and a hook appends one line per tool call: a
timestamp, a fingerprint of the session, the tool name, the subagent type, and
whether the spawn was named. Never a command, a prompt, a path, a branch, or an
agent's name. Unset by default, capped, and `--purge` empties it.

It exists because a skill cannot record the run in which it ignored its own
instructions — the same omission removes the behaviour and the evidence of it.
`sharpen` reads it.

Nothing is transmitted. The privacy section is more precise than it was: no hook
makes a network call, one skill does when you run it and the page says which and
what it sends, and the only thing ever written about your usage is this log, on
your disk, if you asked for it.

### The rule set shrank, and two rules became machinery

Four rules left `rules/process/`, none of them because the incident stopped
being real.

Three of them described the same law from different angles — a command that
answered a neighbouring question, output cut by a limit, a decision read as an
observation — and are now one rule carrying all three incidents. A rule set only
grows unless something shrinks it, and three files saying nearly the same thing
is how one stops being read.

The fourth was about checking, before closing an epic, that nothing already
tracking its doneness disagrees with you. That is a step in `verify` now rather
than a rule of its own: a procedure beats a sentence asking someone to remember.

A fifth left because the deny-list already enforces it. Staying out of system
folders is a machine's job, and it has been doing it since the deny-list gained
those entries.

Sixteen rules ship, down from nineteen. One of the three left because it
restated a canon section almost word for word, and its own body opened by
saying so — the canon line gained the one thing the rule had that it did not,
and the file went. A law stated twice is a law that drifts in one of the two
places.

Four more left the workshop's own rule set the same way, and two of them landed
in skills you have: `build` now says to commit the plan document before any
worktree agent launches — a worktree is made from a commit, so a plan that
exists only in the working tree is not in it — and to wait for a chained task's
pull request to actually merge rather than for a workflow to report success.
`handoff` now says that a follow-up somebody flagged and nobody closed comes
back every relevant session until it does, which is the one thing that survives
a handoff being rewritten.

### The guards failed open on their own errors

The most important fix here, and the one nobody would have noticed.

The harness reads a non-zero hook exit as a non-blocking error and runs the
command anyway. Both guards run under `set -euo pipefail`, so any failure they
did not anticipate — a malformed payload, a missing tool, an unset variable —
made them fall over and the command they never checked proceeded. Their own
headers had always claimed the opposite, and only the branch handling a missing
`jq` made it true.

Both now refuse on any internal failure. Feeding either one input it cannot
parse produces a refusal rather than silence, which the test suite asserts
directly — that check cannot live in the case corpus, because the corpus builds
valid input by construction.

Two things about the fix are worth stating, because each was wrong first. An
`ERR` trap does not fire on an unset-variable exit, so it looked complete and
was not. And a trap whose body starts `[ "$rc" -eq 0 ] && exit 0` is killed by
`set -e` before it can refuse, which made the first version silently do nothing
at all.

### A guard that refused reading because a delete appeared elsewhere

Inline interpreter code — `python3 -c "…rmtree(…)"`, or the same program handed
over as a heredoc — is judged inside the segment that runs the interpreter now,
rather than across the whole command. The wider test refused any command holding
both an interpreter and the word `rm` anywhere in it: a test payload, a path, an
unrelated second command. It did that four times in one day to the person who
wrote it. Every hole it existed to close is still closed and now has a case.

### One new rule

`rules/process/a-command-proves-only-the-question-it-asked.md` — a command that
exited 0 proves only what it tested. Before reporting, say the claim in words
and check that the command asked that question. Existence is not occupancy; a
commit is not a push.

Pre-1.0: skill names and layout may still move between releases. `jq` must be
on `PATH` before any hook fires.

## 0.10.5

One rule, about the way a check can be green and beside the point.

### A command proves only the question it asked

`rules/process/a-command-proves-only-the-question-it-asked.md`.

Canon §3 says run the proving command and read its output. It is possible to do
exactly that and still report something false: the command succeeds, its output
is read, and it proves a fact next to the one being claimed. Existence is not
occupancy. A commit is not a push. A file being present is not it being
non-empty.

What makes this hard to catch is that nothing looks wrong from inside — no
error, no truncation, no gap. The missing step leaves no trace when it is
skipped, which is why *did I verify this* answers yes and catches nothing. The
question that catches it is *does this command answer this sentence*.

The rule is to write the sentence you are about to report, name the command
under it, and check that every word the sentence commits to — held, pushed,
empty, running, all — is a word the command actually evaluated.

It loads on `process` scope.

Pre-1.0: skill names and layout may still move between releases. `jq` must be
on `PATH` before any hook fires.

## 0.10.4

An eighteenth rule, and a counter that could no longer be changed.

### A rule for the operation that was reserved

`rules/git/reserved-operations-never-ride-in-a-batch.md` covers the case where
someone has said an operation is theirs — not to be delegated, or needing their
word each time — and it is then performed anyway as one line inside a block run
for some other purpose. Not defiance: the reservation was remembered when it was
made and never consulted when the batch was composed, and inside a block whose
stated purpose is *run the gates*, a destructive line reads as routine because
its neighbours are.

The rule is that such an operation runs alone, in its own call, with its own
sentence announcing it. No guard can carry this one — it is about how a command
is run rather than what the command is — so the rule is the whole of it.

It loads on `git` scope, so it arrives when a session touches git and stays out
of the way otherwise.

### Release notes are no longer read as claims about the present

`sharpen`'s claims checker requires every number a document states to match what
is on disk, and the assembled changelog was in its scope. That file carries
every count any past release ever stated, and a release note describes a past
state by construction: 0.10.0's notes say seventeen rules and always will.

So the checker blocked any future change to any counter — rules, skills, agents,
hooks, deny rules — and the only way past it was rewriting the record of a
release that had already gone out. This is why the rule above is arriving now
rather than in 0.10.2.

The counting pass now skips the changelog. The pass that verifies every named
path still resolves keeps reading it, because a path named in a release note
should still be there.

### The gates badge reports `main`

The badge on the front page pinned no branch, and the same workflow runs on
release branches inside every release pull request — so it could show the
verdict of a pull-request run rather than of `main`. Both the badge and the link
beside it now filter to `main`.

Pre-1.0: skill names and layout may still move between releases. `jq` must be
on `PATH` before any hook fires.

## 0.10.3

Three refusals that were wrong, and one of them had been wrong since 0.10.0.

### The guard no longer refuses your own scratchpad

A delete inside the session scratchpad was denied whenever that directory did
not exist yet. The check resolves the target against the filesystem before
comparing it, and when the parent is missing the resolution produced `/x` — a
path outside the scratchpad by construction, so the deny was certain.

It only ever happened where the directory was absent, which is never on a
machine that has been running sessions and always on a fresh one. That is why
0.10.0 and 0.10.2 shipped with it: the corpus is green on any developer's
machine and red on every clean checkout.

Resolution now falls back to collapsing `.` and `..` textually when the
filesystem cannot answer. A path that climbs out of the scratchpad is still
refused — the fallback is normalisation, not the raw string, and the difference
is exactly what a prefix test can be fooled by.

### `git tag -d` is allowed again

0.10.2 shipped a section that refused every spelling of ref removal, including
`git tag -d`, `git tag --delete`, `git branch -d` and `git push --delete`. It
was withdrawn in the workshop the day after it was written and this release is
the first that could carry the withdrawal.

The reason it went: a `PreToolUse` hook sees a command, not who typed it, so a
rule meant to stop an agent from destroying a ref the operator reserved stops
the operator too. Two deny-list entries go with it.

### `feedback` files nothing, and hands you a link instead

The skill used to run `gh issue create` against a fixed repository. It is
installed into projects that are not that repository, so the command was
reachable from every one of them, and only the surrounding prose stood between
that and an issue nobody asked for.

Now it prints the report and a URL with the form already filled in from it, and
you submit it or it does not get submitted. Long reports do not fit in a URL, so
the summaries are prefilled and the rest is printed underneath to paste — the
skill says so rather than sending a link that arrives cut.

Pre-1.0: skill names and layout may still move between releases. `jq` must be
on `PATH` before any hook fires.

## 0.10.2

Release notes get their own files, and this release is the first to have one.

### One release is one file

`changelog/<version>.md` is now the whole of a release's notes, and it is what
the GitHub release page carries — sent byte for byte, with nothing reading it on
the way. `CHANGELOG.md` is assembled from those files and is never edited by
hand.

The version before this one located its notes by finding the right section
inside `CHANGELOG.md`, which meant deciding where a section ends: the next
heading, unless it is inside a fenced code block, unless that fence is inside
another fence. Every valid changelog that broke it broke it silently — a
truncated release page and a successful exit. A boundary you have to find is a
boundary you can get wrong; a file has one already.

### Also

- `SECURITY.md` and the Code of Conduct route reports through GitHub rather than
  an address, so no inbox has to be watched for a channel to work.
- `install/into-project.md` lists the `feedback` skill, which 0.10.0 shipped
  without naming, and states the deny-list count that ships with it.

There is no 0.10.1. Its build was assembled, refused by the publication checks
over a stale number in this README, and never left the workshop — and a stage
build is frozen once made, so the correction is the next version rather than a
second attempt at the same one. Nothing was published under it.

Pre-1.0: skill names and layout may still move between releases. `jq` must be
on `PATH` before any hook fires.

## 0.10.0

First release.

Earlier version numbers exist in the workshop's history and never reached
anyone; this is the first tree that leaves it.

### The method

- **[CANON.md](CANON.md)** — eight non-negotiable working rules, loaded into
  every session by hook.
- **Thirteen skills** — `frame`, `plan`, `build`, `review`, `diagnose`, `pare`,
  `verify`, `debt`, `doctor`, `feedback`, `handoff`, `learn`, `sharpen`.
- **Four agents** — `planner`, `architect`, `critic`, `auditor`: the
  consensus-planning loop and the independent audit.
- **Five hooks** — the Bash guard and the agent guard, the canon and scoped-rule
  loaders, and the handoff prompt that fires before compaction.
- **17 rules** in [rules/](rules/), each carrying the evidence it was earned
  from.
- **[install/into-project.md](install/into-project.md)** — the facts a host
  project declares in its own `CLAUDE.md` so the skills read its labels, gates
  and model tiers instead of guessing.

### The repository

- [LICENSE](LICENSE) — MIT, matching what the manifest and README have always
  declared and what no file previously carried.
- [CONTRIBUTING.md](CONTRIBUTING.md), [SECURITY.md](SECURITY.md) and a
  [Code of Conduct](CODE_OF_CONDUCT.md).
- Issue forms for bugs and for friction, a pull-request template naming the
  gates, and `CODEOWNERS`.
- A CI workflow running the same gates as `.githooks/pre-commit`, because
  `core.hooksPath` is local config and a fresh clone has the hook on disk and
  switched off — which looks exactly like having it.

Pre-1.0: skill names and layout may still move between releases. `jq` must be
on `PATH` before any hook fires.
