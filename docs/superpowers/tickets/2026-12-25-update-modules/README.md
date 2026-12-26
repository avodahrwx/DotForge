# Tickets: Update-DFModule (T-89)

**Status:** closed 2026-12-26, all five tickets done. Spec: [implemented](../../specs/2026-12-25-update-modules-design.md);
its Outcome says what differs from these tickets and what is still untried.

| Ticket | Delivers | Blocked by |
|---|---|---|
| [01](01-check-assumptions.md) (done) | Answers to two questions about PowerShell | nothing |
| [02](02-list-modules.md) (done) | The list of modules and their updates | 01 |
| [03](03-update-modules.md) (done) | Updating, with `-All` and `-Name` | 02 |
| [04](04-prune-old-versions.md) (done) | Removing old versions, with `-Prune` | 01, 03 |
| [05](05-help-and-docs.md) (done) | `-UpdateHelp`, and the documentation | 04 |

They run one after another, since most of them change the same command. Every ticket also follows
DotForge's `CLAUDE.md`: complete command help, a rebuilt core bundle and reference page, and a passing
`build/Test-DFFull.ps1`.

After 05, the user made a first real run, and the work was closed out.
