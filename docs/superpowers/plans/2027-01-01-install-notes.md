# Corrections before release: plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to work through the tasks in order.
> Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** DotForge notes exactly which package it installed and which changes it made, changes and removes only what it made, and shows which installation an uninstall takes before you agree.

**How:** the notes get two more facts, and nothing fills them in afterwards. `Remove-DFTool` finds the package and its installation before the question, shows them, and looks again right before it uninstalls. `Sync-DFTool -Prune` uses the same code, with a stricter
standard.

**Built with:** PowerShell 7.2+, Pester 6.

**Spec:** [Corrections before release](../specs/2027-01-01-install-notes-design.md). Read it first: the decisions (C1 to C8), the tables and the tests are there, not here. The words are in the [glossary](../../glossary.md).

## The tasks

| Task | What you get | Decisions | What changes for you |
| --- | --- | --- | --- |
| 1 | The assumptions are checked | | nothing |
| 2 | The package is noted, and `-Prune` uses it | C1, C7 | `-Prune` offers only what DotForge can show it installed |
| 3 | It's noted who made each change, and only DotForge's own are changed or removed | C3, C8 | a newer version never overwrites a file of yours. `Remove-DFTool` leaves your own links alone |
| 4 | An uninstall says which installation goes | C2, C4, C5 | **you see it before you agree** |
| 5 | Another installation stays | C6 | curl stays managed when scoop's goes. When the one in use goes, DotForge says what to do |
| 6 | Review, trial, merge | | nothing new |

Built in a worktree, `../DotForge-install-notes`, and merged once. Tasks 2 and 3 don't depend on each other. Task 5 needs task 4.

## Rules for every task

- Each test is written first and seen to fail. Tests use `tests/TestSupport.ps1`, and none runs a real package manager.
- **Unknown is never a yes or a no.** An older note isn't completed by looking at the PC or at today's tool records.
- No tool or manager name in core code. What is true of one manager is in its record.
- With one installation, nothing gets longer than one line per tool.
- A new shell does nothing more than now. Measure it once, at the end.
- After a change in `Tools/*.json` or a setup script: rebuild the registry. In `Shared/`, `Private/` or `Public/`: the bundle. In help text: the reference.
- An older DotForge must still read a record with the new facts in it, and a newer one a record without them.
- Nothing on this PC is installed, uninstalled or set up. `Remove-DFTool` runs here only with `-WhatIf`.

## Watch for these

1. **A tool shared by two others that are uninstalled in one go,** one with a second installation and one without. Each is judged by itself. (Task 5)
2. **A package with a feed,** which scoop lists with or without the bucket's name. Both are the same package. (Task 2)
3. **A PowerShell module,** with several versions in two folders. It has no program to show, and still says what goes. (Task 4)
4. **An installation the package manager can't list,** such as node from fnm. (Task 4)
5. **A file DotForge made, that you then replaced with your own of the same content.** It's yours from then on, and mustn't be overwritten or removed. The dates show it (C8). What they can't show is in the spec. (Task 3)
6. **An uninstaller that goes on for a moment after the package manager is done.** The program is still there when DotForge looks. (Task 5)

## Task 1: check the assumptions

No code changes. Write the answers in "What was checked" at the end of this plan. If one is wrong, correct the spec before going on.

- [x] Is the package known wherever an installation is noted: a normal install, one with a feed, `-Via`, a fallback to a second command, a package that brings others along, a tool from a script?
- [x] Go through every place that reads `source`, and say what each does with a note that has no package
- [x] Every place that notes a change (files, links, git lines, git settings, desktop settings, commands), and whether it knows at that moment if the thing was there before. **And every place that changes or replaces something because of such a note**
- [x] For each package manager: where it puts programs, and whether that's certain. Which of them have no such place?
- [x] For each tool on this PC with a package manager: would DotForge know which installation goes? List the ones where it would stop
- [x] What is undone after an uninstall today, and by which code. Who else uses that code?
- [ ] Try in the virtual machine: what winget and scoop list when a program was installed without them (moved to task 6's trial)

## Task 2: the package is noted

**You'll notice:** `Sync-DFTool -Prune` keeps a program when it can't show that DotForge installed that package, and says why.

**Files:** `Setup/DFSetupUndo.ps1`, `Setup/DFSetupRecord.ps1`, `Setup/DFSetupSync.ps1`, `Private/DFToolSetupState.ps1`.
**Tests:** `DFSetupUndo`, `DFSetupRecord`, `Sync-DFTool`, `Install-DFTool`.

- [x] The package and its feed are noted together with the source, when the installation has succeeded. They go wherever the source goes: kept, taken back, or cleared with it
- [x] `-Prune` compares the noted package with the one the package manager lists. Test: the same; another one in today's record; a feed, listed in both ways; no note
- [x] A setup that fails uninstalls the noted package, also when a newer DotForge picks up an older cut-off run whose record names another one
- [x] The reasons `-Prune` gives are in the spec's words, with the command that does work
- [x] The status says "DotForge installed it from scoop (bat)" only when it's asked for one tool, and nothing about the package when there is no note
- [x] Commit

## Task 3: who made each change

**You'll notice:** `Remove-DFTool` leaves a link of your own where it is. When DotForge ships a newer file, one that it didn't make stays, and you're told how to take the newer one.

**Files:** `Setup/DFSetupDeploy.ps1`, `Setup/DFSetupRecord.ps1`, `Setup/DFSetupUndo.ps1`, `Setup/DFSetupRedo.ps1`, `Setup/DFSetupRepair.ps1`, `Private/DFToolPiece.ps1`, `Tools/delta.setup.ps1`, `Tools/mdv.setup.ps1`, `Shared/DFMachineRecord.Views.ps1`, `Private/Write-DFRemoveLeftover.ps1`, `Public/Complete-DFToolSetup.ps1`,
`docs/guide/writing-a-tool.md`.
**Tests:** `DFSetupDeploy`, `DFSetupRecord`, `DFSetupUndo`, `Remove-DFTool`, the tests of each script, of `-Redo` and of repairs.

- [x] **Whether a thing is DotForge's gets one home,** with the answers made, found, unknown, edited, replaced and gone. Updating, removing and, in piece 4, releasing ask it. Each answer is a test
- [x] One of DotForge's files is noted as made when there was none before, and as found when there was. One that is gone and made again is made
- [x] **A newer version goes only over a file that was made and is as DotForge left it.** See it fail first with your example: the same file is there, the tool is adopted, a newer one is shipped. Then the same with an older note
- [x] The plan says which files stay, why, and how to take the newer version. Test that following it works, and that a tool with nothing else to do says it too
- [x] The dates are noted when a file is written, read from the file itself. A file you replaced with the same content stays. A step that fails puts a file back with its dates
- [x] delta's line: made when the script added it, found when it was there. Running the script again never turns "found" or "unknown" into "made". The same for the file that mdv's script writes
- [x] Older notes stay without an answer, through an update, a repair and `-Redo`
- [x] `Remove-DFTool` removes a link only when it's noted as made. Test first that today it removes yours
- [x] Its list of what stays says "DotForge's file" only for one it made. For the others: "the same as DotForge's file, and it isn't noted who made it"
- [x] The guide for writing a tool says how a setup script notes whether it made something
- [x] Commit

## Task 4: an uninstall says which installation goes

**You'll notice:** `Remove-DFTool curl -WhatIf` shows that scoop's goes and Windows' stays.

**Files:** new `Setup/DFUninstallPlan.ps1`; `Public/Remove-DFTool.ps1`, `Setup/DFSetupSync.ps1`, `Setup/DFToolInventory.ps1`, the records of the package managers with a folder of their own, gnupg's record, `Shared/Test-DFToolSchema.ps1`.
**Tests:** new `DFUninstallPlan`; `Remove-DFTool`, `Sync-DFTool`, `Installs.Schema`.

- [x] **C5's three questions each get their own answer:** the package, the installation (certain, not certain, none), and what else is affected. Nothing turns "not certain" into "certain" on the way
- [x] **C5's table gets one home.** It's given the three answers and who asks, `Remove-DFTool` or `-Prune`, and looks nothing up itself. Each row is a test for both
- [x] Package managers that always use their own folder say so in their records, as cargo and fnm do now, and say when a folder belongs to one package only. Test that this doesn't make any of them load along with a program, which is another rule
- [x] Packages that overlap are in the tool's record, for gnupg. The schema checks it, and the guide for writing a tool explains it
- [x] The installations come from the code behind the status. No program is started to find them
- [x] **The plan comes before the question,** with one line for a certain installation, the full block with several, and a sentence about what isn't known. Several tools line up
- [x] **Right before each uninstall it's all looked up again and compared** with what you saw. Test a change in each part: the package, its feed, its version, the program, the other installations. Each stops that tool, nothing else is chosen in its place, and the
  others go on
- [x] When it stops, the tool is left alone with the paths, the packages and the package manager's own commands. `-Force` doesn't change it
- [x] `-Prune` uses the same plan: it shows the package and the program, and keeps what isn't certain
- [x] `-WhatIf` shows the same plan. Results for scripts stay as they are, with the reason in `Detail`
- [x] Tests 3 and 4 from "Watch for these"
- [x] Try it on this PC, only with `-WhatIf`: curl, gnupg, git, a module, node, and everything at once. Compare with task 1's list
- [x] Commit

## Task 5: another installation stays

**You'll notice:** after uninstalling scoop's curl, curl is still managed and loads as before.

**Files:** `Public/Remove-DFTool.ps1`, `Setup/DFSetupSync.ps1`, `Private/DFToolSetupState.ps1`, `Setup/DFToolStatusView.ps1`, `Private/Invoke-DFSessionActivation.ps1`, `Setup/DFInitializeRun.ps1`, `docs/glossary.md`.
**Tests:** `Remove-DFTool`, `Sync-DFTool`, `Activation.Record`, `Get-DFToolStatus`, `Initialize-DFTool`.

- [x] What happens after an uninstall gets one home, for `Remove-DFTool` and `-Prune`. It looks at what is here now, and doesn't assume it from the plan
- [x] When the one in use is still here: links, files, git settings, desktop settings and the reason the tool is managed stay, and it loads as before. What DotForge noted about the one that went is cleared
- [x] When the one in use went, and another is here: the same things stay, and the tool is in the state `NeedsAdoption`. Not known which one was in use counts like this too
- [x] That state everywhere a state is read: a new shell holds the tool and says so in one line, `+managed` and the status still count it as managed, `Sync-DFTool` and `-Requested` leave it and say why. Nothing calls it missing or released
- [x] `Initialize-DFTool` ends it, after looking whether the installation that stays is suitable. When it isn't, or you say no, the state stays
- [x] An uninstall that fails changes nothing in the notes
- [x] Tests 1 and 6 from "Watch for these"
- [x] The guide's page on safety says what an uninstall shows and what stays. The glossary gets the state. Commit

## Task 6: review, trial, merge

- [ ] The full suite, and the project's checks
- [ ] **An independent review** by a separate agent that gets the spec and the code. Ask it for three things: a way to uninstall something the plan didn't show, a way to make DotForge call something its own that it didn't make, and a way to have a file of yours overwritten. Correct what it
  finds, with a test that fails on the code from before
- [ ] **The trial in the virtual machine:** curl from scoop beside Windows'. Uninstall scoop's, and in a second round the one in use. GnuPG with both of winget's packages listed. A program installed without a package manager that winget lists all
  the same. A delta line and theme file of your own, then a newer theme in DotForge, and then an uninstall
- [ ] On this PC: a new shell loads the same tools in the same time
- [ ] `CHANGELOG.md`, and the state of this piece in `docs/tool-lifecycle.md`. Write the results below, and correct the spec where the code ended up different
- [ ] The full suite on the last commit, merge into `main`, push, wait for the checks, and remove the worktree
- [ ] Ask whether to install the new development build on this PC. Tools set up before that don't get the better notes. It isn't installed without a yes

## What was checked

**Task 1, the assumptions**

- **The package is known wherever an installation is noted,** also with a feed, `-Via`, a second command after a failed one, and a script, whose id is its address. A tool that only came along with another one's package gets no source and no package. A run that
  was cut off under an older DotForge has the package's id and no feed.
- **Who reads the source:** pruning and undoing a failed setup, which now go by the package too; updating and uninstalling, which ask that manager first; the status; `Install-DFTool -Via`, which leaves a tool alone that came from there already; working out which package manager a tool needs; and a new shell, for
  a tool that finishes another one, such as Node for fnm. Only the first two uninstall because of it.
- **Who notes a change:** DotForge's files, default config files, links and the scripts of delta and mdv now say who made it. Git settings, desktop variables and `Path` folders were only ever noted when DotForge wrote them. Found while looking: a link of yours that led to the right place was noted as made.
- **A folder of its own:** scoop, cargo, npm, bun, pnpm, fnm, mise, PowerShell modules, and winget and Chocolatey for programs without an installer. Not the ordinary installers that those two run, and not pip and uv.
- **On this PC** 79 tools have a package manager. It stops for gnupg (two packages) and node (fnm has no command for it), and says that it isn't certain for the ones with an ordinary installer, such as git and gh.

**Task 2.** Only `age` has a noted source on this PC, and no package. `-Prune` keeps it, and says why.

**Task 3.** On this PC 27 of DotForge's files and delta's git line have no known maker. Of the default config files 11 were made, 3 found and 1 isn't known. Two links, bitwarden's and uv's, were noted as made without a date, and count as not known. So none of these is changed or removed any more.

**Task 4.** `-WhatIf` on this PC, with the record unchanged each time: curl is scoop's, and Git's and Windows' stay. less, nano, 7zip, bat and age are certain. gh says that winget doesn't tell where it put it. gnupg stops and names both packages. Each takes 2 to 6 seconds.

**Task 5.** 22 of the 27 tests for what stays failed on the code from before, and so did those for a new shell, adopting and the status. Found on the way: `-Prune` promised to put back your git settings also when another installation stays, and a program that always uses its own folder would have
passed that folder on to the next one.
