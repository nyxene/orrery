---
name: diagnose
description: Find the cause of a bug or performance regression, starting from a command that can prove it is gone. Not for proving a fix — that is `verify`. Invoke on "diagnose", "debug this", "why is this failing", "it's slow now", or any report that something is broken, throwing, hanging, or wrong.
argument-hint: "[the symptom, in the words it was reported in]"
---

# Diagnose — The Loop Before the Theory

This skill spends its first move building a command that goes red on the bug,
and it will not let you read code to build a theory before that command exists.

Reading first feels faster and is where debugging sessions die. A theory formed
from reading has nothing to disagree with it, so it survives every subsequent
observation by quietly reshaping itself — and the session ends with four
plausible explanations and no way to choose between them.

## The gate

**No red command, no hypothesis.** Before any theory about the cause, you have
run a command that fails *on this bug*, and you can paste its invocation and its
failing output.

It has to clear `verify`'s five conditions — red-capable, deterministic, fast,
runnable unattended, reading the real thing — with one inversion: there,
red-capable means it *would* fail if the claim were false; here it means it
**fails now**, and you have the failing output in front of you.

**A slowdown is made deterministic by a threshold.** One timing is noise. Time
the path at least five times on one machine, take the median, do the same on a
known-good revision when there is one, and fail when the median crosses a
threshold set between the two. That command is the red one.

If you catch yourself opening files to work out what might be wrong, stop. That
is the failure this skill exists to prevent, and it is the one that feels most
like progress.

## When no loop exists yet

Build one, cheapest first. Stop at the first rung that goes red.

1. **A test that already fails.** Run the suite before assuming there isn't one.
2. **A new test at the level the symptom appears.** Not the level you suspect —
   the level it was reported at.
3. **A script through the real entry point.** A `curl`, a CLI invocation, the
   actual command the user ran.
4. **A script driving the code path directly**, when the entry point is too
   expensive or needs credentials you should not be handling.
5. **An assertion over output.** Run the thing, grep its logs for the symptom,
   exit non-zero when it appears. Crude, and it counts.
6. **A scripted human loop**, only when a person genuinely has to click. Write
   the prompts out and capture the answers as values, so iteration seven costs
   them the same three keystrokes as iteration one. A human asked to
   "try it again and tell me what you see" is being asked to re-explain the
   setup every round.

The loop is the deliverable of this phase. Say which rung you landed on.

**When no rung goes red, the machine is the variable.** Every rung above runs
where you are, so a bug that is green here and red there — CI against local, one
machine against another, a container against a host — walks the whole ladder
without ever going red, and this skill used to end there while forbidding you to
open a file. That is a closed door, so here is the seventh rung.

The reproduction is not the code, it is **the difference between the two
environments**, and the loop runs where it is red. `verify`'s fifth condition is
why: a command green on every run here and red on every run there is
deterministic on both, so "flaky, retry it" is a misreading — the disagreement
*is* the measurement, and the two verdicts together are the failing output the
gate asks for.

1. **Run it where it is red, and read what it says there.** A CI run's own log
   before any theory about it — `rules/craft/make-the-tool-say-why-before-deciding-why.md`
   is the whole of this step. A gate that swallows its error is the first fix.
2. **Bisect the environment rather than the code.** Pull the image, use the
   container, take a scratch user account. Cheapest first, same as the ladder:
   the goal is one place you control where it goes red.
3. **Name what the command reads from outside the repository** — a path that
   happens to exist, a tool on `PATH`, config set months ago, a cache, a
   credential, a clock, a locale. That list is the hypothesis set, and it is
   usually short. `rules/craft/gates-must-run-where-nobody-works.md` is the
   incident this rung was written from: the corpus held exactly the right case
   and it passed, because the path it named happened to exist on every machine
   anybody checked.
4. **Only then instrument**, per *Instrument rather than speculate* below, in
   the environment where it fails rather than the one where it does not.

Reading files is licensed here in a way the gate above forbids elsewhere, and
the licence is narrow: you are reading to enumerate what the command touches,
not to guess what is wrong with it.

## Minimise before theorising

Cut the reproduction down until nothing more can be removed and it still goes
red. Fewer inputs, fewer steps, less data, one thread.

Every element you remove is a cause eliminated for free, without a hypothesis
and without an argument. What is left when you cannot cut further is usually the
answer, or one file away from it.

## One hypothesis, written down, before digging

State it in a sentence and commit to it in writing. An unstated hypothesis
reshapes itself to fit whatever turns up next, and you lose the ability to be
wrong — which is the only thing that makes the investigation converge.

Then test it against the code, citing `file:line` for each step of the argument.
Canon §5 applies: you are looking for the mechanism, not the line where the
symptom surfaced.

Where the mechanism is genuinely unclear after a real attempt, spawn `architect`
— diagnosing to a root cause with `file:line` behind every step is what that
role is for, and it reads the code fresh. Its brief names the mode, as every
brief does: this is a diagnosis, not a plan review, so there is no antithesis
to argue and no DELIBERATE additions to carry. That is a cheaper move than a fourth
hypothesis of your own.

## Fix it, at the size the cause turns out to be

The cause decides the shape of the change, and the loop already told you where
it is — **after `plan`'s disqualifier, which size never answers.** A fix that
touches data, money, security or auth, a migration, a production incident or a
public API, or that is hard to reverse, takes `plan`'s `consensus` route however
local it looks: a one-line fix to a login check after a bad deploy is all of
those at once. Only past that does the shape below apply:

- **Local and obvious** — fix it here, and add the regression test in the same
  change, where the project has tests. This is not a skipped plan: it is `plan`'s `inline` route, which is
  defined as *plan here, in this session, and say you did*. `plan`'s description
  claims every change including a one-line one, and it means the pricing, not an
  agent — the two read as contradicting each other and do not. Say you took the
  inline route.
- **Shared by callers** — Canon §5 governs: one guard where they all route
  through, not one per caller. This is usually still small.
- **Structural** — the fix changes an interface, a boundary, or several files.
  That is no longer a bug fix. Stop, and hand it to `plan`; the routing there
  will decide how many checkers it earns.

The regression test comes from the loop you already built. If the loop was a
throwaway script rather than a test, this is where it becomes one — a bug that
was reproducible once and is not pinned will return unannounced. Where the
project has no tests, none is invented for it: the reproducing
command is recorded in the report instead.

## Instrument rather than speculate

When reading cannot settle the hypothesis, add a probe. A log line, a counter, a
timing bracket, a breakpoint condition — something that makes the loop print
what you need.

Two rounds of "maybe it's…" cost more than one probe. Remove every probe before
you finish; a probe left behind is a change nobody planned.

## Three failed fixes means the model is wrong

After the third fix that does not work, stop producing variants. Three failures
is evidence the model of the problem is wrong, not that the fix needs another
tweak. Go back to the loop and re-read what it actually reports.

`architect` stops at three failed recommendations for the same reason. `handoff`
raises its hand at four entries on the tried-and-failed list — a different unit,
a different count, the same principle: repeated failure is evidence about the
model, not about the next variant.

## Finish

- The regression test — or, with no tests in the project, the reproducing
  command — is **seen failing, then passing**. A test written after the fix
  and green on its first run has proven nothing about the bug.
- Probes and scratch scripts are removed. The loop stays if it is a test.
- The fix is proved with `verify`, not asserted here.
- A shortcut taken to get there is put right in this change, even when that is
  large or leads away from the bug; the report says what it cost, and it is
  filed with `debt` only if the owner, before or during the fix, says to defer
  it.
- If the cause was a way of working rather than this code, it is a `learn` rule.
