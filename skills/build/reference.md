# Build — reference

The parts of `build` that are read when they are needed rather than on every
invocation. They live beside the skill rather than in it, so the skill fits
what Claude Code keeps of it after compaction.

## Why each tier gets what it gets

Architecture, Critical and Core need the strongest reasoning available: a wrong
boundary, a subtle formula error or a misread specification costs more than a
cheaper model saves. Routine and Data collection get the cheap tier: their work
is mechanical, and something outside the agent — a test, the source it copied
from — says whether it is right.

Architecture runs on the auditor's model family. The audit is bought as a
different family from the implementers, and Architecture writes no code, so the
separation that matters — implementer against auditor — still holds.

Effort is a spawn parameter, not a sentence in the brief: the `Agent` tool
takes `model` and `effort` (`low`, `medium`, `high`, `xhigh`, `max`) on each
call, and the `Workflow` script's `agent()` takes `model` — and `effort` too,
where the harness's workflow-authoring reference lists it among `agent()`'s
options. A row that names no effort leaves it unset, and that agent runs at the
session's. Per-call `effort` needs a Claude Code version whose spawns take it;
on one that does not, only the `model` pin applies and every agent runs at the
session's effort.

A spawn refused for its model — one the host cannot run, is not offered, or
does not route — is re-run on the session's model, and the report says so.

**A `low` brief names its check.** Routine runs at `low` because a check
decides whether its work stands: the brief names the command — a test, a
linter, a diff against a golden — that the agent runs before it reports, and
the report carries that command's result. A task whose check fails is re-run
once at `high` from the same brief; a task with no check to name is not
Routine. "Fails" means that check, before the audit — never an audit finding,
which step 6 routes to the tier that owns the file, at that tier's effort.

Core moves to the cheaper model only where its brief is a full specification
with an automatic check — the same reason, one tier up. Data collection runs on
the cheapest model only where its output is checked against its source, and on
the cheap tier otherwise.

## Why the audit tier is its own session

The audit tier is the one that is about context rather than capability. A judge
that ran inside the session which produced the work inherits its reasoning whole
— the same files in the same order, the same alternatives already dismissed — so
whatever was missed is missing from the judge as well. A fresh session is the
mechanism, and it is what the gate buys. Spawning the `auditor` agent type is
what supplies it.

A different model family on top of that is an amplifier rather than the
mechanism: two fresh sessions of one model already have separate contexts, and
two families additionally have separate blind spots, which is worth buying where
the stake earns it. The tier table buys it, in its audit row, but a project
with one family available conforms, its own instructions naming the models it
has.

## The record, in full

Step 9 runs `<that directory>/record.sh write --what "<one line>" [--retries <n>]`.

Re-run it before every later push and it refreshes; it measures from the
branch's first reflog entry unless `--since` says otherwise. `--retries` is
how many times step 6 went round — no transcript says it, so you do, and an
unstated count is written `not recorded`, never 0. `--final` on the last
write also deletes the work's handoff and its `progress/` folder. **No other step of `build` records
anything for it** — the transcripts already hold the usage, which is why this step is at
the end and costs the run nothing. If it reports no transcripts, the cells
are `not captured`; never fill them with an estimate. Writing from a session
that did not do the work: `--not-captured`, or the table reports the
writer's spend as the work's.

Work that ends without merging is closed in its own tree, once:
`record.sh close refused|withdrawn|answered|enacted --why "<one line>"`. The
outcome cannot be overwritten, and the record stays where records are kept: on
this machine, or on the branch where the project commits them.

An umbrella or a phase is summed from its children's records rather than
measured — the closer's spend is not the phase's — and written with
`record.sh write --body-file <path>`. Do not invent a second format — the
rule exists because a second one was invented.

## Licensing and provenance

Read the moment a decision touches third-party material, in any step.

**Licensing/legal questions get escalated scrutiny, never a silent
default**: anything touching data provenance (third-party constant or
reference tables, named-author formulas, scraped or verbatim text,
patented algorithms) defaults to the most independently-defensible
option — attribute to the original human or public-domain source,
re-derive rather than copy, avoid copyleft-triggering redistribution —
per `rules/craft/third-party-content-splits-into-idea-vs-expression.md`. The defensible
option costs a little now; the other one carries an unbounded liability
the moment the work reaches anyone outside the room.

**Taking the defensible default is autonomous. Ruling on a licence is
not.** Re-deriving instead of copying sidesteps the question and needs
nobody's permission. Deciding that a particular third-party artifact may
be used *as it is* is a legal judgement, and Canon §6 reserves it — an
agent presents the risk and the mechanism, never the verdict. Where no
defensible default exists, stop and put it to the owner, in any mode.
Either way the decision is mandatory in the log, never omitted for being
"obviously fine."

## Each agent's progress file

An agent that dies mid-task — the connection drops, the battery ends, the
tokens run out — hands nothing back, and what it had finished, decided and
meant to do next was only in its context. So each implementing agent appends to
a file as it goes, and a resumed session starts from those files.

**Name it in the brief**: `.orrery/work/<work>/progress/<task>.md`, in the tree
the agent works in — one file per task, named for the task so a later session
can tell whose it is. After each finished step the agent appends a few lines:
what is done, the files touched, the decisions taken, what is next. Never a
secret or a credential: the shape, not the value, as `handoff` redacts.

`hooks/progress.sh` backs the brief, with or without `"guards": "strict"` — it
refuses nothing. At every subagent's start it gives the
same instruction, with a path of its own (`<agent type>-<agent id>.md`) for a
brief that named none, and it reminds an agent that has made `progressEvery`
tool calls without writing — 20 unless `.orrery/config.json` says otherwise,
`0` for never. Some agents are told nothing, and they are skipped by name:
`critic`, `architect`, `auditor`, and the harness's `Explore`, `Plan`,
`claude-code-guide` and `statusline-setup` — they write no files, or have
nothing to resume. The hook cannot see an agent's tools, and a named spawn
carries its name rather than its type, so a read-only agent under any other
name is told too — with the line that an agent its brief or role makes
read-only keeps no file; say so in its brief as well.

**An agent isolated in a worktree of its own** starts in `agent-<id>` on the
harness's branch, where the work is `agent-<id>`. Once it creates a branch of
its own — a pod's first command, `git switch -c <task>` — the work is that
branch, `/` as `-`, so its progress, its record and the PR gate's record lookup
land under `<task>`; every other worktree keeps its directory name; the main
checkout stays its branch. The hook's
start comes before that switch, so it names the `agent-*` path and says the
file follows the branch the agent creates; its reminder reads the work again
and names the task's path. An agent that never branches writes under
`.orrery/work/agent-<id>/progress/` — a work nobody closes. Either way the hook
tells it the file is scratch, never to be committed, and to name the path in
its report. When you take its result, read
that file, carry what matters into this work's own `progress/`, delete it, and
check that what you take from its branch does not carry one.

The files sit beside the record and are kept as it is: on this machine by
default, outside git and copied to the main checkout's `.orrery/local/work/` as
they are written; in git only where the project commits its records
(`"records": "committed"`, or a repository that already tracks
`.orrery/work/`). `record.sh write --final` and every `close` delete the folder in the
tree; the archived copy stays, as every archived record does.

## At the fix loop's cap

After three iterations without a clean or minor-only audit, the session takes
the conservative way out itself rather than asking. It drops the part the
findings keep landing in — restores it to the base's behaviour, or narrows it
to what the audits accepted — names what was dropped and why in the record and
the pull request, and audits once more. That audit is the last; if it is still
BLOCKING, the owner gets that in one line. A drop that removes what the Goal
names is a scope change and goes to the owner (Canon §1). Otherwise only a
choice the canon makes theirs — product, audience, price or licence (§6),
consent or scope (§1) — goes to them, in one line, not a table of technical
options.

## Recovering a lost report

Under `"guards": "strict"`, `hooks/agent-guard.sh` denies a named spawn whose
brief never tells the agent to send its deliverable back, so the lost-report
failure is blocked rather than remembered; without that setting the brief is
yours to check. Recovering an already-lost report is the part no guard can do: the
payloads are in `~/.claude/projects/<project>/<session>/subagents/agent-*.jsonl`,
and an agent that "went silent" is this failure until proven otherwise.

**Read the progress files first**: `.orrery/work/<work>/progress/*.md`, then
`.claude/worktrees/*/.orrery/work/*/progress/*.md` for an agent that worked in
a tree of its own, and, where records are kept out of git, the copy
under the main checkout's `.orrery/local/work/`. A task whose file shows it
finished is taken as done only after its result is checked against the tree —
the file is the agent's word, the tree is the evidence. An unfinished one goes
to a new agent whose brief carries that file, so it starts from the last
finished step and not from nothing.

**An archived copy is not proof of open work.** Closing deletes `progress/` in
the tree and leaves the archive, so a file under `.orrery/local/work/` whose
worktree is gone, or whose tree no longer has a `progress/` folder, is history:
say so, and resume from it only on the owner's word — the rule `handoff` has
for an archived handoff.

## Pods: a feature's tasks at once

Given a feature — its item and one item per task — rather than one task,
`build` builds the tasks that are ready side by side. Each is a pod: one
implementer in a worktree of its own, on a branch named after its task, built,
audited and fixed as step 3 to step 6 build one task. This session is the lead.
It works in the main checkout and edits nothing tracked there, and only it
pushes, opens pull requests and merges. Where records are kept out of git, the
task items are in the lead's tree and nowhere else, so each pod's brief carries
its task's text.

**The go-ahead** for the feature is given on a proposal that names the ceiling,
each task's tier and the planned waves. That one confirmation is the count,
model and scope `rules/agents/confirm-scope-before-parallel-agents.md` asks
for, and it covers every wave; a wave beyond it goes back to the owner.

**Which tasks, and how many.** The feature's first task — the one its plan
names as proving the approach — is built and landed alone. After it, before
each wave, fetch the default branch, and take a task only when every work its
`Depends on:` names has merged and that merge is an ancestor of `origin/<default>`, the fetched ref an
isolated agent's tree starts from. A dependency that is not a
work name is an act of the owner's, and keeps its task out until it is
recorded as given. Where more tasks are ready than the ceiling allows, a
critical item goes first, then discoveries and filed findings, then new scope.
Two tasks whose `Touches:` share a path are never in one wave — except the
landing bookkeeping the project's instructions name, which each pod writes for
itself before its audit. The ceiling is three, the default for one machine,
where every pod also runs the gates; a number the project's own instructions
name instead wins.

Each wave, the order taken and why each task left out is out go into the lead's
own progress file, `.orrery/work/<feature>/progress/lead.md`, and the owner's
reports are built from it and the pods' files. The feature's item is not edited
during the build: an edit to an item on a branch voids that branch's verdict.

**The pod.** The wave is plain `Agent` calls in one message, each with
`isolation: "worktree"`, `run_in_background`, its tier's `model`, and `effort`
where the row names one, and a description that starts `<task>:`. The brief carries the task's text and says:
the first command is `git switch -c <task>` — the branch is the claim, and it
fails where the branch exists; the second creates its progress file,
`.orrery/work/<task>/progress/<task>.md`, since a short pod ends before the
hook's reminder fires; git runs as plain, separate commands, since Claude
Code refuses git in a chain it cannot keep inside the tree; the pod writes its
own bookkeeping, commits, and returns the full commit id, and opens no pull
request — the lead does, from the main checkout. No `.orrery/work/agent-*` path may be
on its branch. The auditor runs unisolated on that id, its description
`<task>: audit`, its brief naming the pod tree's absolute path as where it runs
suites: an unisolated auditor starts in the lead's main checkout; a fix goes back to the same pod by `SendMessage`, which resumes
it in its own tree, three rounds at most, as step 6.

A pod that no longer answers is resumed from its progress file and its branch by
a fresh agent, unisolated, briefed with the pod tree's absolute path: one writer
per tree, never a new isolated agent, which would get a new tree. An unisolated
agent starts in the lead's main checkout, so the hook's own path for it lies
under the lead's work there; its brief names the pod's progress file by its
absolute path, and that one wins. Its
description keeps the `<task>:` prefix, so its spend lands in the pod's record. A refusal
inside a pod stops that pod and is reported verbatim; a refusal in the lead
stops the feature. A pod whose change needs a path a session cannot write
ships a script for the owner to run in a terminal and is reported as waiting.

**Landing, one pod at a time,** with no stop of its own beyond the project's
branch flow:

1. `<that directory>/../../hooks/process-guard.sh --audited <task>` says pass.
2. In the pod's tree — never the main checkout, since the record is written
   under the toplevel of the directory it runs in —
   `<that directory>/record.sh write --work <task> --agents "<task>:" --what "<one line>"`,
   committed on `<task>` where records are committed. The prefix selects the
   pod's agents; no window is taken from the branch, which its first command
   created after its first calls.
3. Push, and open the pull request.
4. Behind the default branch: `gh pr update-branch`. Where that conflicts, merge
   `origin/<default>` in the pod's tree, resolve, have the auditor read the new
   head, and push only once `--audited` passes again. Never a rebase.
5. Gates, merge, then fast-forward the main checkout.

A clean server-side update is the gates' to cover, not re-read: the verdict's
change id keeps three lines of context, so a change beside a pod's hunk would
void it, and only a conflict gets a new audit. After the last pod, the
feature's record. The lead's own row is
`<that directory>/retrospect.sh --main-only --since <the feature's start>`, the time of the
go-ahead; its children's records summed and that row make one body, written with
`<that directory>/record.sh write --body-file <path> --work <feature>` — into the last pod's
tree before its push where records are committed, in the lead's tree where they
are kept out of git. Never a bare `record.sh write --main-only`: its window is the
birth of whatever branch it runs on, and without `--work` it overwrites that
branch's own record.
