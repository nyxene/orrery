---
rule: a skill shipped in a library names what the host project must declare, and never bakes one project's labels, paths, issue numbers or write destinations into itself
scope: craft
evidence: "two incidents: a skill queried a label spelled the way one host spelled it, empty everywhere else and read as a clean backlog, caught in audit; another named a fixed repository in a create command, and an agent in an unrelated project filed an issue into it"
---

A library skill states the distinction it owns and delegates the vocabulary. It
declares what the host project must supply — areas, paths, commands —
documented in the library's install guide, read from `.orrery/config.json` at
runtime, and hard-codes none of it.

Classification is the exception, split three ways. The method fixes the values
(six types, three priorities, four flags), the tracker adapter's binding fixes
their spelling (`type/<v>`, `area/<v>`, `priority/<v>`, `flag/<v>` on GitHub),
and the project declares only its areas. A skill passes the method's value to
`hooks/tracker.sh` and spells no label itself; a label the binding fixes is not
a host's fingerprint.

**Why:** a baked-in taxonomy is correct in exactly one project and wrong in
every other, and it is wrong *silently*. `gh issue list --label tech-debt`
against a project that labels debt `type/debt` does not error — it returns an
empty list, which is indistinguishable from a clean backlog. The skill then
reports success. This is worse than a crash by the usual margin: a crash names
its own cause, and this reports the opposite of what happened.

The same divergence is invisible from inside the library, because nothing there
runs the query. It surfaces on the first real install, by which time the skill
has been trusted for however long it sat unexecuted.

One skill carried this for months: a label spelling from a single host, plus
nine of that host's scope labels, two of its issue numbers as reference
examples, and a `priority: <level>` spelling — all from one project, inside a
library whose whole purpose is installing into any of them.

**How to apply:** when writing or reviewing a library skill, grep it — **case
insensitively**, which is how a capitalised host name survived the first sweep —
for the host's fingerprints:

| Fingerprint | Verdict |
|---|---|
| Literal label strings | Pass the method's value to the tracker adapter; only an area is the project's to declare |
| Package names, toolchain commands | Move to the project's declaration |
| The host's subject matter used as the only example | Generalise; state the mechanism, not the field |
| The host's business facts ("this is commercial software being sold") | Delete. State the consequence unconditionally instead |
| A path | Fine **if** it is a stated default with an override, named in the install declaration |
| An issue number as **provenance** for a rule or an incident | Fine. That is the library's whole thesis |
| An issue number as a **reference example of a category** | A fingerprint. Describe the category instead |
| A model name outside the one line that pins the current assignment | A fingerprint of *time* rather than of a project, and it rots on the next release |
| A fixed repository, host or address as a **write** destination | Delete the command. See below — this class does not degrade, it acts |

Where a query can return empty, say which reading is more likely: **an empty
result means the labels are wrong before it means the work is done.**

**A write destination is not a taxonomy mistake and does not fail like one.** A
wrong label reads nothing and returns nothing; a fixed repository named in a
create command is reachable from every project the library is ever installed in,
and it *succeeds*. What appears is an artifact in somebody else's repository,
attributed to nobody the reader recognises, at a moment they were working on
something unrelated — which is indistinguishable from an intrusion and is
reasonably treated as one.

So this class is not fixed by declaring it in the host's configuration. It is
fixed by **removing the capability**: build the URL, print it, and let a person
submit it. A skill that cannot create anything cannot create it in the wrong
place, and no wording anywhere else has to hold the line. Prose is not a
mechanism — a skill that says "only on an explicit word" is one misreading away
from acting, and the misreading happens in a session nobody else will ever read.

A skill may still hard-code the *distinction* — what counts as debt, what counts
as a rule. That part is the same everywhere and is why the skill exists.

**The incidents:** a library skill queried an issue label spelled the way one
host project spelled it; in any other host the query returns an empty list,
indistinguishable from a clean backlog. It was caught in audit before the first
install, so it cost nothing. A second skill in the same library named a fixed
repository in a create command: an agent working in an unrelated project filed
an issue into it, the repository's owner read the arrival as an intrusion, and
it had to be deleted.
