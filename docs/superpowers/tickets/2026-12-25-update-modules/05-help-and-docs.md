# 05: Update help, and finish the documentation

> **Closed 2026-12-26: done.** Kept as a record; the [spec](../../specs/2026-12-25-update-modules-design.md) says what was built.

**Blocked by:** 04, because the guide describes the whole command.
**Read first:** the [spec](../../specs/2026-12-25-update-modules-design.md), "Help" and "Documentation"; the
[glossary](../../../glossary.md).

**Delivers:** `-UpdateHelp`, alone or with `-All` or `-Name`, plus the user documentation for the finished
command.

**Done when**

- `-UpdateHelp` alone updates help and touches no modules.
- With `-All` or `-Name`, help is updated last: after pruning, before the closing line about a new shell.
- `-Prune` with `-UpdateHelp`, but without `-All` or `-Name`, is still an error.
- Help problems give one short warning and don't change any module's result.
- `docs/guide/pickers-and-helpers.md` has a short section, with every example that uses the network or
  changes the PC marked so the documentation tests don't run it.
- `docs/guide/safety.md`, which lists the commands that use the network, includes this one.
- `CHANGELOG.md` has an entry, and T-89 is gone from `TODO.md`.
- The tests for these pass, and so does the full test run.

**Must not break**

- `-WhatIf` updates no help.
- Tests never reach a real help update.

**Watch for:** many modules have no downloadable help. That is normal and must not look like a failure.
