# Contributing

Thank you for looking. Orrery is small, opinionated, and shaped by incidents
rather than by preference — reading this page first will save you a rewrite.

## The one thing that surprises people

**Nothing is developed in this repository.** It is the released product of a
private workshop, and its contents arrive by promotion: every file here is
either shipped verbatim from the workshop or rewritten for you deliberately.
A pull request is welcome and will be read, but it lands upstream first and
arrives back here in the next release — so your commit is not what appears in
the history. You will be credited in the release notes.

If that trade is not what you expected, an issue is often the better tool: it
costs you less and reaches the same place.

## What is most useful

| | |
|---|---|
| **A friction report** | A skill that fired when it should not have, a guard that refused something reasonable, a rule whose advice was wrong in your context. This is the highest-value contribution and the hardest to get any other way. |
| **A bug** | A hook that errors, a script that fails on your OS, a path that does not resolve. |
| **A rule that cost you something** | Rules here exist because something broke. If you have one with a real incident behind it, say what happened and what it cost — that is the part that makes it a rule rather than advice. |
| **Documentation that was wrong** | If a sentence here made you do the wrong thing, that is a defect. |

## What will be declined, and why

- **General best practices.** Every rule in `rules/` traces to an incident. A
  rule with no incident is advice, and advice does not survive contact with a
  session that disagrees with it.
- **Configurability nobody asked for.** Canon §4. An option with one caller is
  a maintenance cost with no reader.
- **A second way to do something that already works.** Two paths to one outcome
  is the failure this library is built to prevent.
- **Anything that makes a guard permissive in strict mode.** The guards are off
  until a project declares `"guards": "strict"`; where it has, they fail closed
  on purpose, and widening one needs an argument, not a patch.

## Before you open a pull request

Enable the gates — they are in the repository but switched off in a fresh
clone, which looks exactly like having them:

```bash
git config core.hooksPath .githooks
```

Then make sure they pass — the hook is the list, so run it rather than a copy
of it that goes stale:

```bash
.githooks/pre-commit
```

The quick mutation passes are in it because they cost seconds. The Bash
guard's is not: if you changed `hooks/bash-guard.sh`, `hooks/cases.tsv`,
`hooks/bash-guard.test.sh`, the shared `hooks/guard-test-lib.sh`, `hooks/orrery-config.sh`, which the guard
reads, or `tests/lib/kit.sh`, which its suite stands on, run it too. It takes minutes, and it is
the only thing that proves the corpus still pins the guard rather than merely
running beside it:

```bash
./hooks/bash-guard.test.sh --mutate
```

The process guard's pass is the same kind: if you changed
`hooks/process-guard.sh`, `hooks/process-cases.tsv`, `hooks/process-guard.test.sh`,
the shared `hooks/guard-test-lib.sh`, `hooks/orrery-config.sh` or `hooks/waiver.sh`,
which the guard reads, or `tests/lib/kit.sh`, run it too:

```bash
./hooks/process-guard.test.sh --mutate
```

`jq` must be on `PATH` before any hook fires.

## Commits

Conventional commits, `type(scope): subject`. Write the subject as the thing
that was wrong, not the thing you did — `fix(guard): a trailing flag skipped the
segment` reads better a year later than `fix guard bug`.

## Reporting something sensitive

Do not open an issue for a security problem. [SECURITY.md](SECURITY.md) has the
private channel.

## Conduct

By participating you agree to the [Code of Conduct](CODE_OF_CONDUCT.md).
