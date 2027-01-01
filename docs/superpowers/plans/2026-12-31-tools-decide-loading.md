# Your config decides what loads: plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to work through the tasks in order.
> Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** `Tools` decides what a new shell loads. The record only says what can load, what a program needs, and what may be uninstalled.

**How:** loading stops reading "everything that is set up" from the record. Three smaller rules replace it: two groups you can put in `Tools`, a list of what each
program needs, and one place that judges whether the config can be trusted.

**Built with:** PowerShell 7.2+, Pester 6.

**Spec:** [Your config decides what loads](../specs/2026-12-31-tools-decide-loading-design.md). Read it first: the decisions (L1 to L11) are there, not here.
The words are in the [glossary](../../glossary.md).

## The tasks

| Task | What you get | Changes what loads? |
| --- | --- | --- |
| 1 | The assumptions are checked | no |
| 2 | The record keeps your requests, and what each program needs | no |
| 3 | A config with a mistake is handled as in L4 and L11 | only with a mistake in the config |
| 4 | `Tools` decides, with `+manual` and `+managed` | **yes** |
| 5 | Sync only adds; `-Prune` offers to uninstall | no |
| 6 | An independent review, documents, a real trial, merge | no |

All of it is built in a worktree, `../DotForge-tools-decide`, and merged once, after task 6. Between tasks 4 and 5, sync and loading would disagree.

## Rules for every task

- Each test is written first and seen to fail. Tests use `tests/TestSupport.ps1`, and none runs a real package manager.
- No tool or manager name in core code (`Private/`, `Public/`, `Shared/`, `Setup/`).
- A new shell writes nothing, and checks nothing new on disk. The config and the record are in memory already.
- A record that can't be read is never overwritten.
- After a change in `Tools/*.json`: rebuild the registry. In `Shared/`, `Private/` or `Public/`: the bundle. In help text: the reference.
- Run the tests of the files you touched during a task, and the full suite in task 6.
- While the user is away: nothing on this PC's SSH, network or installed programs. Real installs only in the virtual machine `DotForge-test`.

## Watch for these

The spec doesn't mention them, and they could easily go wrong. Each has its test in the task named.

1. **`Tool` and `Tools` both in the config.** The real one counts, with a warning about the other. (Task 3)
2. **A second `Start-DFSession` in one shell, with a config that got broken in between.** What was loaded stays, and the message is the L4 one. (Task 3)
3. **A damaged record with `+manual`, or without a `Tools` line.** The groups are empty, and there is one warning about the record. (Task 4)
4. **A tool that `Tools` names and that is also in `+manual`.** It loads once, and its status says `Tools`. (Task 4)
5. **A helper that is recorded as needed, but was uninstalled.** The program that needs it is reported with the helper's name, and nothing else is affected. (Task 4)

## Task 1: check the assumptions

No code changes. Write the answers in "What was checked" at the end of this plan. If one is wrong, correct the spec before going on.

- [x] In `New-DFInstallPlan`, does each item name its manager, and which tool of a role was picked for it? What it needs is taken from there
- [x] For pipx, uv and pymanager: are their programs found in a shell where the manager isn't loaded? Look at where each puts them, and who adds that folder to `PATH`
- [x] For npm: does requiring node cover every way node can be installed (fnm, mise, scoop, winget)?
- [x] List everything else that relies on the record deciding: `Update-DFTool`, `Remove-DFTool`, `Get-DFToolDependent`, the update repair (`Private/DFOutsideUpdate.ps1`), `ShowBanner`, `Private/DFSharedPackage.ps1`
- [x] When does `Get-DFSetupGitRole` put your git settings back, besides from `Undo-DFGitRole`? L4 has to stop every one of them
- [x] Save the list of tools this PC loads now, and the time a load takes, for task 6

## Task 2: what the record keeps

**You'll notice:** a tool you installed by name is no longer offered for uninstall after it was in `Tools` for a while.

**Files:** `Private/DFToolSetupState.ps1`, `Setup/DFInstallRun.ps1`, `Setup/DFSetupRecord.ps1`, `Shared/Import-DFToolDb.ps1`, `Shared/Test-DFToolSchema.ps1`, the managers' `Tools/*.json`.
**Tests:** `DFMachineRecord`, `Install-DFTool.Setup`, `Sync-DFTool`, `ToolRegistry`.

- [x] **By name stays (L5).** In `Set-DFToolRequestedBy` and `Save-DFReadyTool`, `manual` wins over `config`, and `config` over `dependency`. Test: by name, then in `Tools`, then in a `+group`, then out; the mark stays `manual`, and sync offers nothing
- [x] **A new field for managers,** `foundAfterLoad` in an `installs` block: true when what it installs is only found after the manager loads. Normalized to false when absent. Set it for bun, pnpm, fnm, mise, cargo and npm, and for what task 1 adds
- [x] **A new field in a tool's entry,** `needs`: the names of the tools that must load for it. Written when DotForge installs it: its manager, if that has `foundAfterLoad`
- [x] Every install writes `needs` again, so another source replaces it. `Clear-DFToolRequest` removes it with the rest
- [x] Test: hexyl from cargo needs `cargo`; hexyl from scoop needs nothing; changing from one to the other empties the list; node from fnm needs `fnm`
- [x] Rebuild the registry and commit

**Later tasks use:** `Get-DFToolNeed -Name <tool>`, which returns the names in `needs`, or nothing. It goes next to `Get-DFManualTool`.

## Task 3: a config with a mistake in it

**You'll notice:** a missing bracket gives a message you can act on, and it's true:

```text
WARNING: DotForge: nothing was loaded, because the config has a mistake in it.
  Where    ~\.config\dotforge\config.psd1, line 12
  Mistake  Missing closing ')' in subexpression.
  To fix   Correct the file, then open a new shell.
```

**Files:** `Private/DFSessionConfig.ps1`, `Public/Start-DFSession.ps1`, `Setup/Invoke-DFInstallCommand.ps1`, `Public/Sync-DFTool.ps1`, `Private/DFGitRole.ps1`, `Setup/DFSetupGitRole.ps1`.
**Tests:** `DFSessionConfig`, `Activation.Record`, `Install-DFTool`, `Sync-DFTool`, `DFSetupGitRole`.

- [x] **One place judges the config:** `Get-DFConfigProblem`, for the config file and for `-Config` alike. It returns the mistakes found, each with a text and whether it stops loading (the first four rows of the table in L4) or not
- [x] `Start-DFSession` loads nothing when a mistake stops loading, and shows that message only, without a second one about tools
- [x] `Install-DFTool` and `Sync-DFTool` read the file again first, and stop on such a mistake (L11). With no config file, `Install-DFTool <name>` goes on, and `Sync-DFTool` stops as it does now
- [x] While there is any mistake, nothing is offered for uninstall and no git setting is put back. `Get-DFSyncDropped` uses the same judgement instead of its own check of names
- [x] Test every row of the table in L4, for the file and for `-Config`. Test that a stopped `Install-DFTool` leaves the record as it was, byte for byte
- [x] Test 1 and 2 from "Watch for these"
- [x] Commit

## Task 4: `Tools` decides

**You'll notice:** a tool you take out of `Tools` is gone in the next shell, and the status says why each one is there:

```text
Name     State   RequestedBy        Roles  Detail
bat      Active  Tools
glow     Active  +manual
cargo    Active  needed by hexyl
rustup   Active  requires (cargo)
```

**Files:** `Private/Resolve-DFRequestedTools.ps1`, `Private/Get-DFGroupDb.ps1`, `Private/Invoke-DFSessionActivation.ps1`, `Private/DFToolSetupState.ps1`, `Private/DFToolStatusNote.ps1`, `Public/Start-DFSession.ps1`,
`Public/Get-DFToolGroup.ps1`, `Setup/DFInstallRun.ps1`.
**Tests:** `Resolve-DFRequestedTools`, `Groups`, `Activation.Record`, `Install-DFTool.Setup`.

- [x] **The groups (L6).** `+manual` holds what `Get-DFManualTool` returns, and `+managed` every tool the record calls ready or needing action. `Get-DFToolGroup` lists both, marked as different on each PC. No shipped group may use these names
- [x] They work in `Tools` only. `ExcludeTools`, `Install-DFTool` and `Register-DFTool` say so and go on without them. A tool that only a record group selects never gets the mark `config`, and is never installed by a sync
- [x] **Loading (L1).** `Resolve-DFRequestedTools` loses `-Manual` and `-Recorded`, and `Start-DFSession` stops passing them. `Get-DFSetUpTool` becomes the content of `+managed`. The reason `record` goes, with its status notes
- [x] **No `Tools` line (L7)** means `+manual`. `Tools = @()` loads nothing, without a warning
- [x] **Needs (L3).** `Resolve-DFToolRequirements` also follows `Get-DFToolNeed`: the needed tool is added, loads first, and its reason is "needed by <tool>". Unlike `requires`, a missing or excluded one doesn't block the program: if the program isn't found, its status names the helper
- [x] **Finishing.** A tool named by `finish` in a loading tool's record loads along with it, only if it's set up here and its recorded source is the one `finish` names. It adds nothing to the order, installs nothing, and never overrides `ExcludeTools`
- [x] **The messages (L2)** after `Install-DFTool <name>`: for the config file, for `-Config`, for no file yet, and none when `+manual` is there
- [x] Test the loading cases in the spec's table, the helper cases in a new PowerShell process, and 3, 4 and 5 from "Watch for these"
- [x] Turn around the two tests in `Activation.Record` that hold today's rule, and commit

## Task 5: sync and `-Prune`

**You'll notice:** a plain sync never asks about removing anything:

```text
DotForge: this PC has what your config asks for.
  No longer in Tools, still installed: lsd, vivid. Sync-DFTool -Prune says which of them can be uninstalled, and asks first.
```

It names only what `-Prune` could offer: installed by DotForge, and not loaded for another tool.

**Files:** `Public/Sync-DFTool.ps1`, `Setup/DFSetupSync.ps1`, `Setup/Invoke-DFInstallCommand.ps1`, `Private/Get-DFToolDependent.ps1`.
**Tests:** `Sync-DFTool`, `DFSetupGitRole`.

- [x] Add `-Prune`. Without it, sync names what you took out and leaves those entries alone (L8). The "stop loading" step and its result `NotLoaded` go
- [x] With it, all of today's checks stay. A program that another one lists in `needs` is kept, also when that one isn't loaded
- [x] The question about uninstalling is always asked, and its default is no. With `-Confirm:$false`, `-UseDefaults` or no one to ask, `-Prune` only adds, and says that uninstalling needs your answer (L9)
- [x] Nothing is offered when `Tools` has no tool or shipped group in it: only `+manual` or `+managed`, or no line at all
- [x] A plain sync puts back your git settings from before a signing tool, when `Defaults` no longer names it and the config has no mistake. A setting you changed since stays
- [x] Test the sync cases in the spec's table. Test that a sync before `-Prune` changes nothing about what `-Prune` offers
- [x] Commit

## Task 6: review, documents, a real trial, merge

- [x] **Independent review** of tasks 2 to 5 by a fresh reviewer, for: uninstalling by accident, a lost "installed by name", helpers that load wrongly or in a circle, config mistakes, git settings, and startup time. Fix what is real
- [x] **Guide:** `getting-started.md`, `configuration.md` (the groups and the table of mistakes), `safety.md`, `changing-over.md`, `troubleshooting.md`, `writing-a-tool.md` (`foundAfterLoad`). `+manual` goes in the example configs
- [x] **Glossary:** "sync" and both meanings of "prune". Add "helper" and "installed by name"
- [x] **Design:** in the tool setup spec, D26 becomes "reversed by L1", D27 gets its new reason, and D25, D28 and D32 get a link. Update `CLAUDE.md` and the changelog
- [x] **Backlog:** offering helpers that nothing needs any more, and loading only the `PATH` part of a manager
- [x] **In the virtual machine:** fnm, node and one npm program, with only that program in `Tools`. In a new shell it's found. Take it out: neither it nor fnm loads. Then `Sync-DFTool -Prune`, and one config with a missing bracket
- [x] **On this PC, without installing it:** compare the loaded tools and the load time with task 1. Both must be the same
- [x] Full suite green, merge into `main`, push, and check CI
- [ ] Ask before installing the development build here

## What was checked

On 2026-12-31, in the code and with tests in a temporary folder:

- By name, then in `Tools`, then out: sync offers to uninstall it.
- A missing bracket, or no config file: everything in the record still loads.
- `Tool`, `Toolz` and `Tols` are all recognized as a misspelled `Tools`. Today they load everything in the record.
- `Tools = 'bat'` works, as one name. `Tools = 5` and `Tools = @{ … }` give an odd message about an unknown tool.
- `Install-DFTool` with a missing bracket in the config: marks the tool as installed by name, and says nothing.
- `Sync-DFTool -Confirm:$false`: uninstalls without a question.
- All 58 tools in this PC's record are in `Tools`.

Task 1's answers, 2026-12-31:

- Each item in an install plan names its manager. **A role's tool is never picked by DotForge:** the user chooses it, so only the manager is recorded (spec and task 2 corrected).
- pipx, uv and pymanager: what they install is found without them. Every load puts `~\.local\bin` on `PATH`, where pipx and uv put programs (uv's Python too). Loading pymanager adds
  nothing. So the field is for bun, pnpm, fnm, mise, cargo and npm.
- npm requires node, so node always loads with it. When node came from fnm or mise, its own entry says that it needs that one.
- cargo requires rustup. So hexyl needs `cargo`, and rustup comes with that (the example in task 4 is corrected).
- What else relied on the record deciding: `Update-DFTool` without a name (loaded tools), the count of tools that need one (`Get-DFToolDependent`, now also counts `needs`), `Commands`
  and the coreutils setup (now use what a new shell loads), and the hint after `Remove-DFTool`. The update repair and `ShowBanner` use loaded tools only.
- Git settings are put back in two places: `Undo-DFGitRole` (`Remove-DFTool`, sync) and a tool's setup, when `Defaults` names none.

Found while building, on 2026-12-31:

- **`ForEach-Object Name` returns nothing under `-WhatIf`.** PowerShell treats reading a property that way as an action. About 35 places in DotForge used it, so some `-WhatIf` plans were
  silently incomplete. All are changed, and a test in `ModuleSplit` forbids it.
- **Repeat loads were 80 ms slower at first,** because each of the 59 tools asked for the record again. It's read once now, and the times are the same as before.

The independent review (after task 5) and the trials that followed, on 2026-12-31: what they changed is in the spec, under
[What the review changed](../specs/2026-12-31-tools-decide-loading-design.md#what-the-review-changed). Two lessons for later pieces:

- **"Not on `PATH`" used to mean "not installed",** because every tool in the record loaded. Now a program can be here without this shell finding it. Any new check has to go through `Test-DFToolPresent`.
- **A trial with one package manager doesn't speak for the others.** fnm and npm worked; bun and pnpm each had faults that no test with a stand-in had shown.

Results, 2026-12-31: 5,993 tests pass and 5 are skipped. 35 of the new or changed tests fail on the code from before the review. On this PC a new shell loads the same 59 tools for the same reasons, and takes the
same time. In the virtual machine, programs from npm (with Node from fnm and from scoop), bun and pnpm were installed, taken out of `Tools`, put back, and uninstalled.
