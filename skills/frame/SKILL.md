---
name: frame
description: Turn a request into an agreed goal, researched before any planning starts. Invoke on a plain request to start work or a wish — "something for X", "I want it better", "we should probably" — and when about to guess what someone meant. Ends with the goal restated and agreed.
argument-hint: "[what you need, in any words]"
---

# Frame — Find the Goal Before Planning It

Planning a misunderstood goal produces an excellent plan for the wrong thing,
and it fails late — after the work, when the cost is highest. This skill spends
a bounded look and one round of questions up front to avoid that.

Not brainstorming. Brainstorming diverges — many ideas, no judgement. This
converges: one goal, stated, agreed.

An item that already has a `## Goal` is not researched again or overwritten:
an agreed Goal goes to `plan`; a `Not agreed` one is re-opened only when the
owner has answered since.

## Research first

Before any question, look. Facts are yours to find (§Ask only what only they
can answer), and a question asked before the look is usually one the look
would have answered.

- **In this session, no agent.** A look this size does not earn a spawn.
- **Only what one of the five things in §The order turns on** — the problem,
  whose it is, what done looks like, what is out, which constraints are real.
  Not a survey of the codebase.
- **It stops** when each of the five is either settled from a source or turned
  into a question, or after at most ten reads or searches, whichever comes
  first.

Then sort what you found into two lists — fact apart from water:

- **Verified** — each with the command that showed it; for a fact read in a
  file, the `grep -n <pattern> <file>` that prints it.
- **Assumed** — what you are taking without a source, including everything the
  bound left unread.

Both go into the item's `## Assumptions` table (§Then hand off): a verified
entry as VERIFIED with its command beside it, an assumed one as REASONABLE.
`plan` audits those rows and does not look the same things up again.

## A request that is already a goal

A go-ahead is the owner telling you to do a named thing, and it covers exactly
that thing. A question ("can we…?", "what if…?"), a wish, an answer to a
clarifying question or a named priority is not one — Canon §1: "Answering a
clarifying question, or naming a priority, is direction — not authorisation to
begin."

A request is already a goal when it carries a go-ahead **and** says what done
looks like — something observable (§The order, item 3). An instruction that
names a result anyone can check says it: "add a `--json` flag to the export
command" does; "make onboarding better" does not. Such a request is itself the
agreement (Canon §1): write it as the Goal in their words, quoted and dated,
with no `Not agreed` line; restate it in one line and do not wait for a yes.

A go-ahead that does not say what done looks like is not this case: your
reading of done is inferred. While they are present, the turn ends on the
restated goal and the table — nothing is planned on a reading the person who
can confirm it has not seen. Only when they are away is the reading marked
`Not agreed`, planned, and stopped before the build (`plan`, §The pass). A
present owner's unconfirmed reading is never written; `Not agreed` marks a
reading taken in their absence.

## Every open question at once

After the research, every question still open goes to them together: one
table, written in the reply as markdown. Numbered rows, each saying in plain
words what the thing is, its options (A, B…), what each option would do, and
which one you recommend — so they can answer "all A, 9 — B". Not one question
and then the next: each round costs them a round trip, and their attention is
spent last and once (Canon §7).

A second table only for a question an answer opened that did not exist before.
While the goal still waits on their yes, the approaches (§Then hand off, step
2) are rows of this table.

**When the request is already a goal (§A request that is already a goal), the
table does not end the turn.** Show it with each recommendation already taken
and go on with the work in the same turn; they overrule a row afterwards, not
before. Only a row whose wrong answer is not cheaply undone — a licence, a
scope wider than the request, anything outward — waits for them (Canon §1).
The work goes on for everything that does not depend on that row; what does is
not built until they answer.

### Every row ships with your recommended answer

Not a survey — the answer you would pick, and why, with its alternatives shown.

A choice makes them decide. A recommendation lets them **ratify**, which is
cheaper still, and it puts your model of the problem on the table so they can
correct the model rather than just the answer.

It also disciplines you. An agent obliged to attach a recommendation to every
row discovers, while composing it, which questions it had no business asking.

Each row has 2-4 genuinely distinct options, the recommended one first. Three
shades of the same answer is not a choice, and a rejected option is still
information — "neither, actually what I want is…" is often the most useful
sentence in the exchange. The table is markdown in the reply, not a question
tool: one that holds at most four questions cannot carry it.

## Ask only what only they can answer

Canon §6 stands here. **If a question has a right answer, it is not a question
for them.** Facts are yours to find — the code, the manifest, the history, a
search. Decisions are theirs: the problem, the priority, the taste, the risk
they accept.

**Drop the question the research already settled.** An unnecessary row costs
the same attention as a necessary one, and asking what you could have read
spends their attention on your homework.

## The order is derived, not fixed

Five things need establishing. The order of the rows comes from what depends
on what, not from this list.

1. **The problem, not the requested solution.** People describe solutions.
   Under every solution is a want, and it is frequently served better by
   something else.
2. **Whose problem it is.** "Users" is not an answer. Which ones, doing what.
3. **What done looks like.** Something observable. If nobody could tell whether
   it happened, it cannot be built.
4. **What is explicitly out.** The cheapest question in the set, and the one
   that prevents the most rework.
5. **Which constraints are real.** Deadline, budget, compatibility — and which
   are assumed rather than actual.

A row nothing else waits on comes first. A question another answer would make
moot is left out, or written with its condition — "if 2 is A". A fixed order
asks question 4 after the answer to question 2 already killed it.

### The why-ladder

When the request names a solution, find what it would let them do. Repeat.

> "I want a dashboard." → what would you do with it?
> "See which jobs failed." → and then?
> "Rerun them." → so the goal is rerunning failed jobs, and a dashboard is one
> way to reach it.

The research climbs the first rungs itself — the code, the history and the
request usually say what a dashboard is for. A rung still open is a row of the
table: "what would this let you do?", with your reading recommended. A rung an
answer opens belongs to the second table.

Stop climbing when the next answer is obviously terminal. Two or three rungs is
usually the whole ladder; more than that and you are interrogating.

## Stop condition

You can state the goal in one sentence, and they agree with it — or their
request was already a goal (§A request that is already a goal).

That sentence *is* the deliverable. Say it back with the two lists, and unless
the request was already a goal, get a yes before going further — a goal you
inferred but never confirmed is still a guess, just a better-dressed one. While
they are present, a go-ahead with no stated done ends the turn here too.

When they have not given a go-ahead — a wish, a question — the sentence you
ask them to confirm is "this is what will be built — go ahead?", so their yes
is both the agreement and the go-ahead for exactly that goal (Canon §1), and
the Goal is written agreed. Answers to the table's rows are not the yes:
restate the goal with those answers taken and ask "go ahead?" again. While
they are there, that is not a question gone unanswered.

**If they are away, do not block on the yes** (Canon §7). Away means the
session runs without them, or a question has gone unanswered. Take your
recommendations and name in the item which you took; write your reading as the
goal and mark it `Not agreed` (below), so the first person to read the item sees it
is a guess and whose. A reading taken in their absence is a goal, not consent
to build (Canon §1).

## The cap

If a second table has not produced a goal, stop asking. Say plainly what is
still unclear and what you would assume in order to proceed. Endless
questioning is its own failure — it feels diligent and reads as stalling.

## Then hand off

Once the goal is agreed, given in a request that is already a goal, or taken
in their absence:

1. **Write it into the work's item**, `.orrery/work/<work>/item.md`, in the
   work's own tree — `<work>` is the worktree's name, or the branch on the main
   checkout. Three sections, in the form `skills/plan/item-format.md` gives:
   - `## Goal` — the sentence; for a request that is already a goal, their own
     words, quoted and dated. A reading taken in their absence gets the line
     `Not agreed: the owner has not confirmed this reading.`
   - `## Out of scope` — what was ruled out, and where each piece went.
   - `## Assumptions` — the two lists from the research.

   Create the file if the work has none, and leave every other section to
   `plan`. The conversation is lost at the next reset; the item is not, and
   `plan` keeps the Goal, Out of scope and Assumptions it finds there rather
   than re-deriving them.
2. Offer 2-3 approaches with real trade-offs, carrying your recommendation the
   same way every row above did. Once the goal stands — already a goal,
   confirmed, or taken in their absence — take your recommendation, say so in
   the item under the Goal, and go on in the same turn. An approach whose wrong choice is not cheaply undone — a licence, a
   scope wider than the request, anything outward — waits for them even then
   (Canon §1).
3. Hand to `plan`. It prices the work itself — a reversible change of one file
   plus its tests, whose approach is obvious, takes its `inline` route and
   spends no checker — so there is no judgement to make here about whether the
   work is "big enough".

The thinking behind the sentence matters as much as the sentence. Whatever of
it the plan will need — a constraint they named, a reading they rejected —
goes into the item with the Goal, not only into the conversation.

## The one guardrail

Keep the goal theirs until it is agreed. Proposing a solution first anchors
them, and from then on they answer about your idea rather than their problem —
which produces agreement that means nothing.
