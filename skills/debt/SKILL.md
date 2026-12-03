---
name: debt
description: File a technical-debt item on the owner's word. Do NOT use for something wrong, such as a stale comment — fixed now, per Canon §2 — nor for a deferred feature or product scope (the roadmap). Invoke only after the owner has said to defer it.
argument-hint: "[what the owner said to defer]"
---

# Debt

**A task is solved at once; debt is not something an agent creates.** Whoever
found the mess holds its context right now and fixes it faster than anyone who
has to rediscover it later, so the default is to fix it in the change already
being made. This skill is for what remains: the item the owner decided to defer.

**This skill owns the distinction, not the taxonomy.** What counts as debt is
settled here and is the same everywhere. What it is filed with is the method's
classification: debt is a `chore` whose body carries `## Where it came from`,
linking the work that left it — no value of its own. The spellings are the
tracker adapter's; the project declares only its `areas`
(in `.orrery/config.json`, or this machine's `.orrery/local/config.json`). A
label list baked in here would be wrong in every project but one, and wrong
silently, because a query against a label nobody uses returns an empty list
rather than an error.

Every act goes through one script, `<that directory>/../../hooks/tracker.sh`,
where `<that directory>` is the base directory this skill was loaded from —
called `tracker.sh` below. It writes to the register the project's `tracker` setting names: the
tracker where there is one, otherwise `.orrery/work/debt/` — one file per item,
kept like every other record: on this machine by default, and committed with
the work that found it where the project commits its records
(`"records": "committed"`). The commands are the same for both. **One register
per project, never both:** a second ledger beside the first has no reader, and
it rots within a week of the first item that only lands in one of the two.
`debt` is never a work's name, so no branch or worktree may be called that —
its record would land in the register. Where records are kept out of git, the
register is still the tree's `work/debt/`; the copy a hook keeps in
`.orrery/local/work/debt/` is history — a closed item stays there.

A non-zero exit says why on stderr, and exit 2 names the values it accepts.
Read it; an empty answer and a failed one must never be taken for each other.

---

## Before filing — fix it; only deferring needs the owner's word

Filing is the owner's decision, never the agent's way of leaving a mess.

1. **Fix it now**, in the change being made. That is the default, and it needs
   nobody's leave.
2. **When the fix is large, or leads away from the task, it is still done** in
   this change, and the report says what it cost — unless it changes what the
   task is: that is a scope change, and the owner's (Canon §1). Size is not a
   reason to ask first.
3. **File it only on the owner's word to defer.** Quote that word in the item's
   *Where it came from*.

A deferral is the owner's word, given before or during the fix — never a
question the session asks instead of fixing.

Something *wrong* never reaches step 3 as a choice: Canon §2 has a defect fixed
in the change that found it.

---

## Filing

File it the moment the owner says to defer, not at the end of the task: by the
end you will have lost the origin, which is the single most valuable field here.

### Step 1 — the classification gate

This is the whole discipline, and it is the part that transfers between
projects unchanged. Answer honestly — a feature counted as debt makes the
register unreadable.

- **Debt** — mess *we left behind* that is not wrong. A shortcut taken
  knowingly, a duplication we created, an error path nothing reaches yet.
- **NOT debt — a defect.** Something *wrong*: a comment that no longer
  describes the code, a test that passes whatever the production code does, a
  gate that failed to catch something. Canon §2 has it fixed in the change you
  are already making, at whatever size — so it never reaches this skill, and
  deciding not to fix it is not one of the choices. The one exception is code
  outside this repository, which is filed where it lives.
- **NOT debt — a deferred feature.** Something not built yet. It ships on the
  roadmap as a feature request. The tell is that it came out of a task and is
  scope of the product itself: nobody made a mess, the work simply has not happened.
- **NOT debt — product scope.** A decision awaiting the owner.
- **NOT debt — a domain question.** Research, not cleanup.

If it is not debt, say so and file it where it belongs — a feature request on
the roadmap, or `tracker.sh file` with its own type; a bug stays a bug. Never
reclassify a feature as debt.

### Step 2 — check it is not already filed

```bash
tracker.sh list --search "<a few words of the subject>"
```

If it already exists, record the new sighting on it with
`tracker.sh note <id> --body-file <f>` — in a file register it lands under
*What surfaced it*. A second occurrence is evidence for raising the priority,
not a second item.

### Step 3 — file it

The body answers five questions, and a sixth where there is an answer, each
under a `## ` heading spelled exactly as the left column — in both registers.
A body written freehand each time cannot be read across items, and reading
across items is the whole reason the first two questions exist. And debt is
found by the first heading: a chore without `## Where it came from` is listed
as `no-origin`, a chore nobody can trace to the work that left it.

| The answer | Why it earns its slot |
|---|---|
| **Where it came from** | A link to the issue, PR or work that left it, the date, and the owner's word to defer. Use the number so the tracker backlinks it — from that PR you can see what the shortcut bought |
| **What surfaced it** | One of: a pre-commit gate · a gate that caught it late · **a gate that did not catch it** · code review · an audit · a live check · a user report · noticed in passing. The closed list is what makes these countable, and counting them is how you learn which gates earn their keep |
| **Priority, and why** | By consequence, never by effort. One or two sentences of reasoning, because the level alone is unarguable |
| **Where it lives** | Paths or packages, so whoever touches them finds this |
| **What is wrong** | Concrete enough to act on without re-researching, with the failure scenario: what input or state produces the wrong behaviour, and what the reader ends up believing |
| **What would make it urgent** | Optional. Omit it rather than inventing one |

Priority is set by consequence:

- `critical` — blocks a release, loses data, or is user-visible breakage
- `high` — do it before adding feature scope in the same area
- normal — no `--priority` at all: real cost, no deadline. The default for debt
- `low` — waits until something is already in the file

One area, from the project's `areas`; `tracker.sh` refuses any other and names
the declared ones. If the project declares none, say so and file without one
rather than inventing a scheme — a taxonomy invented per session is worse than
no taxonomy.

Write the body to a temporary file and file it. The title and the header are
`tracker.sh`'s to write, never yours; in a file register the title also names
the file, so it says what is wrong in a few words.

```bash
tracker.sh file --type chore --area <area> [--priority critical|high|low] \
  --title "<what is wrong>" --body-file <body.md>
```

```markdown
## Where it came from
The work that added the second key read on the same hook path. The owner, shown
the fix in progress: "leave it, file it".
## What surfaced it
Noticed in passing.
## Priority, and why
Low: a few milliseconds per hook call, which nobody has measured as felt.
## Where it lives
hooks/orrery-config.sh, `orrery_config`.
## What is wrong
A hook reading three keys starts jq three times on one small file.
```

If the project keeps an issue template for debt, it states these same answers.
Nothing here depends on that file existing, and this skill never edits it.

### Step 4 — say it out loud

Report the id `tracker.sh file` printed — `#N`, or the file's path — in the
task's final report, under the origin task. Debt filed silently is debt hidden.

---

## Reading the register, and closing an item

No task owes a quota of debt. An item is closed when the owner names it as
work, or when a task is already changing the files it lives in — and then it is
work like any other.

```bash
tracker.sh list --type chore --origin | grep -cv 'no-origin$'   # debt anywhere
tracker.sh list --type chore --area <area> --origin             # in one area
```

A line is the id, the date, the title and a mark; debt is the lines marked
`origin`. In legacy mode — a project still served from its retired `debtLabels`
key — no mark is printed, because the old label already means debt.

**Count without the filter first.** A filtered query that returns nothing cannot
tell a clean area from one it could not see. Debt that exists while every area
is empty means those items carry no area, and the fix is to give them one — not
to report nothing filed. `tracker.sh` lists at most 200 and warns on stderr when
a list reaches that, because a page boundary and a clean tracker look identical.

The closing change carries what `tracker.sh closer <id>` prints — `Closes #N`
for its PR on a tracker, the file's deletion without one — through the same
gates and the same audit as any other change. Name what was closed in the
task's final report.
