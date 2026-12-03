---
name: build
description: Execute the plan `plan` ruled across parallel agents tiered by what each task needs, with an independent audit before merge and a decision log. Not for planning itself (use `plan` for that) and not for `plan`'s `inline` route. Use once a plan exists and it's time to build it.
argument-hint: "[--interactive] [plan already in context — otherwise the work's item]"
---

# Build — Tiered Plan Execution

Executes a ruled plan — the work's item, `.orrery/work/<work>/item.md`, that
`plan` approved or took past the critic's cap, or one pasted into the
conversation — with a
fixed model-tier split, mandatory autonomous decision logging, an independent
pre-merge audit, and a final report. If no plan exists yet,
run `/plan` first — this skill does not draft plans, only builds them.

Fan-out runs through the harness's `Workflow` tool where it exists — a
deterministic script that spawns agents in parallel or in a pipeline, and whose
opt-in this skill's invocation supplies. **Where it does not exist, the fallback
is plain parallel `Agent` calls in one message**, which costs the pipelining and
nothing else; say which you used. Either way, pin `model`, and `effort` where
the row names one, per the table below — an agent left on the session's has left
its tier.
Every agent in the fan-out serves the one plan this build is for — parts of one
result. A silent agent likely lost its report; recovery, and the progress file
each brief names, are in
`<that directory>/reference.md`,
where `<that directory>` is the base directory this skill was loaded from.

## Flags

- `--interactive`: pause via `AskUserQuestion` after the architecture and
  task-breakdown step, or after intake, where step 2 was skipped (proceed /
  adjust). Without it, the whole pipeline runs unattended through to the final
  report. It never changes what may be decided without asking.
- Default (no flag): fully autonomous end to end. This skill's entire point is
  that decisions get made and logged, not deferred — don't stop to ask
  domain/convention/technical questions, per Canon §6.

## Model tiers (fixed — do not improvise a different split)

| Tier | Model, effort | Work |
|---|---|---|
| Architecture | Fable, `medium` | Turns the plan into a concrete task breakdown: module boundaries, interfaces, data flow, and which tier below owns each unit of work. It builds its own architecture, not a sketch for someone else. |
| Critical | Opus, `high` | Code where a subtle error is expensive: formulas and precision-sensitive calculation in whatever the project's subject is, security and auth paths, anything touching third-party data provenance. |
| Core | Opus, or Sonnet if its brief is a full spec with an automatic check; `medium` | The bulk of substantive logic once architecture is set — scoped work that is not in the critical tier. |
| Routine | Sonnet, `low`, with a check its brief names; re-run once at `high` if it fails | Wiring, glue code, mechanical repetition, tests over already-understood shapes, boilerplate. |
| Data collection | Haiku if its output is checked against its source, else Sonnet | Gathering reference values, transcribing source material, building fixtures and goldens — collecting facts, not deciding how to compute something. |
| Audit | Fable, in **its own session**; a different model family where the stake earns it | Independent, read-only, adversarial — spawned via the `auditor` agent type. Always after implementation, before the pull request (with no tracker, before the branch's first push) — on every change, this skill or not. |

Unless the host project's own instructions name other models — a budget regime
that reassigns tiers among them — tiers run on the second column. Why each tier gets what it gets: `<that directory>/reference.md`.

## Procedure

1. **Intake.** Read the work's item (or the plan in context). Extract
   scope, files touched, acceptance criteria, and any open questions the plan
   already flagged.

   **Hand each agent its task's text from the item in its brief.** By default
   the item is in no commit, so the brief is the only channel
   (tasks at once: `<that directory>/reference.md`, *Pods*). Where records are
   committed (`"records": "committed"`), also commit the item to the task's
   own branch before any worktree agent launches: a worktree is created from a
   commit, so an item only in the working tree is not in it. Never the default
   branch: where it is protected the commit is refused, and where it is not,
   the plan reaches it unreviewed.

   **A task starts once what it depends on has merged** (research: closed with
   its answer), and a feature's other tasks once the one that
   proves the feature's approach has; each its own work, worktree, branch and
   pull request, as many at once as the project allows. Not "the workflow
   reported success": an unmerged base is a tree nobody has.

2. **Architecture** (single agent). Produce a concrete task breakdown:
   for each work item, its target tier and a **self-contained** brief (no
   "see step 2 above" back-references — implementation agents run
   independently and don't share context with each other or with this step).

   **The direct path skips this step** when every task in the item names
   nothing outside the item. Each brief is then its task's text plus every
   *Decided* row and Assumption that task names — the whole item where it is
   small — and each task runs at the tier the table above gives its work.

3. **Fan-out implementation.** Run the task list through `Workflow`
   (`pipeline`/`parallel` — independent items in parallel, not serialized),
   one agent per item, `model` and `effort` pinned to its tier. Each agent:
   - Implements only its own slice (own files, own scope — no drive-by
     refactors elsewhere).
   - Leaves a runnable check behind for non-trivial logic, per this repo's
     normal testing conventions.
   - Leaves nothing running: stops every process it started, children
     included, before it reports, and its output names anything it could not
     stop. Check the process table after it returns rather than its word for it.
   - Returns structured output: files touched, a summary, and `decisions[]`
     — any genuinely open/disputed question it resolved itself, each with a
     unique id, the question, the decision made, the options considered, and
     the rationale. An agent that hits no open question returns an empty list
     — don't manufacture entries.
   - **Licensing/legal questions get escalated scrutiny, never a silent
     default**: the defensible option is autonomous, a ruling on a licence is
     the owner's. Read *Licensing and provenance* in
     `<that directory>/reference.md` the moment one comes up.

4. **Aggregate.** Collect every agent's diff and `decisions[]` into one
   running list, assigning each entry a stable id in the order it was made
   (`D1`, `D2`, ...).

5. **Commit, then audit** (one independent read-only agent via the `auditor`
   agent type, `model` as the audit row names). The landing bookkeeping a gate asks for — a count, a pinned
   hash once both copies were edited, a size ceiling with its reason, a file
   `<that directory>/../../hooks/tracker.sh closer <id>` says to delete — goes
   into this commit; anything that changes behaviour goes to an agent. Hand
   the auditor the plan, the decision log and
   the commit's full id from `git rev-parse` — nothing else. It reads the change
   with `git diff <base>...<id>` and names that id under `## Audited`; the
   pull-request gate binds the verdict to that commit's change, so any later
   edit but the record voids it.

6. **Fix loop** (max 3 iterations). Any BLOCKING/SIGNIFICANT audit finding
   routes back to the tier that owns the affected file for a fix, committed,
   then re-audits naming the new head. If 3 iterations pass without a clean or
   minor-only audit, drop what the findings keep landing in, unless the Goal
   names it, and audit once more, the last time — not ask
   (`<that directory>/reference.md`).
   Landing stays refused while the latest verdict is BLOCKING: landing anyway
   is the user's ruling, given as a waiver, not the loop's way out.

7. **Findings are fixed here, not filed.** An audit finding is fixed in this
   change, by the fix loop of step 6, while the agents that hold its context
   still do. A fix that is large or leads away from the task is still done in
   this change, and the report says what it cost. Only deferring it needs the
   owner's word: then it becomes a debt item, filed through the `debt` skill
   with its origin pointing at this task — never left in a chat report.

8. **Write the record, then land it**, per the project's declared branch and PR
   flow — which is a required declaration precisely because it differs
   everywhere. Prove the work with `verify` before making any claim about it.
   After the audit only the record lands: write it, per step 9. By default it
   stays on this machine, outside git. Where the project commits its records
   (`"records": "committed"`), **commit it with the work**, before the pull
   request, where the code host has one: the record reaches the default branch
   through the merge, and that merge is the closing act — nothing is written
   after it. `<that directory>/../../hooks/tracker.sh closer <id>` names what
   closes the originating item: a line for the pull request, or step 5's
   deleted file. In strict mode `hooks/process-guard.sh` refuses
   `gh pr create --head <branch>`, which names its branch first — with no
   tracker, the branch's first `git push <remote> <branch>` — while the record
   is missing, or the latest verdict on the change is not a pass.

9. **The record**, `record.sh`, which writes
   `.orrery/work/<work>/retrospective.md` in the work's tree: a heading naming
   the work, the one line of what happened, the machine-readable header, and
   the per-stage table — model, output, input, cache read, cache write, tool
   calls and duration per row, built by `retrospect.sh` from this
   session's transcripts. Both scripts ship in the plugin, not in the host
   repository: run them from `<that directory>`, not from the project root,
   where `skills/build/` does not exist.

   ```
   <that directory>/record.sh write --what "<one line>" [--retries <n>]
   ```

   Re-running it, `--retries`, `--final`, work that ends without merging and an
   umbrella's record are in `<that directory>/reference.md`; read it before the
   first write of a work.

10. **Final report — in chat, in the project's configured output language**
   (Canon §8; English unless the project declares otherwise). Summarize what
   was built and the audit outcome (tests run, verdict), what the run left
   running — read from `ps` and `lsof`, ideally nothing — then the mandatory
   decision-log table covering every autonomously-resolved question from
   any step that produced one (including ones the audit merely confirmed, not just ones it
   disputed — and never omitting a licensing decision, however minor it
   seemed). The columns and their headings are fixed, in English whatever the
   output language; only the prose around the table is translated:

   | ID | Question | Decision taken | Options available | Rationale |
   |---|---|---|---|---|

   The report ends with where the next work starts: a new local session, from
   its committed `item.md` (and `handoff.md` if resumed), or else from the
   request through `frame` or `plan`.

## Autonomous decision policy

- Default is fully autonomous: don't surface domain/convention/technical
  questions to the user — research, decide, record. Only genuine
  product-level choices (what the user sees or pays for) or scope changes go
  to them, per Canon §6.
- Every decision gets its id and one-line rationale the moment it's made, not
  reconstructed after the fact for the report.
- Licensing and provenance are the exception, in every mode: the defensible
  default is autonomous, a ruling on a licence is the owner's (Canon §6).
- Everything else stays autonomous even in `--interactive` mode.

## When to use

- A plan already exists: every item `plan` ruled, whatever its size, or one
  the user just handed you.
- Skip for: `plan`'s `inline` route, or when no plan exists yet (run `plan`
  first). `inline` skips the agents, never the audit (`plan` §Ship).
