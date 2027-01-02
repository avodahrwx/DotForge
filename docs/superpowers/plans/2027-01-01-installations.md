# Seeing and choosing installations: plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to work through the tasks in order.
> Steps use checkbox (`- [ ]`) syntax for tracking.

**Status:** approved on 2027-01-01. Stage 5.1 is finished and merged (2027-01-02). Task 7 of stage 5.2 is finished too, and task 8 waits for your answer about N14. Each later stage starts after the one before is merged.

**Goal:** you see every installation of a tool that DotForge finds and which one is in use, and an update or uninstall is about exactly the one you mean.

**How:** first one place in the code says which installations there are, and the status shows them. Then one place decides which of them a command is about, and updating, uninstalling and installing all ask it. Then the cleanup after an uninstall uses
the release code, and can be finished later. Gpg4win comes last.

**Built with:** PowerShell 7.2+, Pester 6.

**Spec:** [Seeing and choosing installations](../specs/2027-01-01-installations-design.md). Read it first: the decisions (N1 to N15), the tables and the tests are there, not here. The rule for undoing, and what belongs to a tool or an installation, are in
[The tool lifecycle](../../tool-lifecycle.md). The words are in the [glossary](../../glossary.md).

## The tasks

| Stage | Task | What you get | Decisions |
| --- | --- | --- | --- |
| **5.1 See** | 1 | The assumptions are checked, and how things are today is saved | |
| | 2 | One place that says which installations there are | N5, N6, N7 |
| | 3 | Another product's program no longer counts as the tool | N6 |
| | 4 | The status shows installations | N1 |
| | 5 | No command takes an installation for a tool, or runs because of an empty pipeline | N13 |
| | 6 | Review, trial, merge | N12 |
| **5.2 Choose** | 7 | The assumptions about the package managers are checked | |
| | 8 | DotForge knows which program a package is | N5, N14 |
| | 9 | One place that decides which installation is meant | N2, N3 |
| | 10 | Uninstalling goes by it, and takes tools from a pipeline | N2, N3, N10, N13, N14 |
| | 11 | Updating goes by it, and takes tools from a pipeline | N4, N13 |
| | 12 | `Install-DFTool -Via` is honored or declined | N2 |
| | 13 | Review, trial, merge | N12 |
| **5.3 Clean up** | 14 | The assumptions about the release code are checked | |
| | 15 | An uninstall cleans up like a release | N8 |
| | 16 | An unfinished cleanup can be finished, or left for good | N9, N15 |
| | 17 | Installing again after the last one is gone | N8 |
| | 18 | Review, trial, merge | N12 |
| **5.4 Gpg4win** | 19 | What the two GnuPGs do to each other | N11 |
| | 20 | It's built, or the guide says why not | N11 |

**Each stage has its own worktree** (`../DotForge-see`, `-choose`, `-cleanup`, `-gpg4win`), and is merged and pushed before the next one starts. After each you can stop, and everything works. 5.4 needs 5.2 and not 5.3, and nothing waits for it.

## Rules for every task

- Each test is written first and seen to fail. Tests use `tests/TestSupport.ps1`, and none runs a real package manager. A stand-in reports errors as the real one does.
- **An explicit choice is honored or declined.** There is no place in the code where another installation takes over.
- **Not known is never a yes or a no,** and a place that can't be reached isn't empty.
- **Three facts stay three facts** (N5): which program it is, who looks after it, who installed it. No code works out one from another, and no message mixes them up. What you decided to use is a fourth, and no stage guesses it.
- **You say what you want, and never need to know how DotForge keeps track** (`CLAUDE.md`, "Design Around User Intent"). Every message that declines names the command to type.
- **The same tools give the same result,** whichever way they come in.
- No tool or manager name in core code (`Private/`, `Public/`, `Shared/`, `Setup/`). What is special about a package manager is in its record or its `Tools/<name>.manage.ps1`.
- **A new shell does nothing more than now.** Each stage measures it.
- **The status starts no program.** A test that lets every start of a program fail covers it.
- After a change in `Tools/*.json` or a setup script: rebuild the registry. In `Shared/`, `Private/` or `Public/`: the bundle. In help text: the reference.
- On this PC things are only looked at, or tried with `-WhatIf`. Real updates, installs and uninstalls are for the virtual machine. GnuPG on this PC is left out of everything, its folders too.

## Watch for these

The spec doesn't mention them, and they could easily go wrong. Each has its test in the task named.

1. **The same folder written in two ways:** other capitals, a short 8.3 name, a `\\?\` prefix, a drive made with `subst`. It's one installation. (Task 2)
2. **Two versions of a PowerShell module in one folder** aren't two installations. PowerShell chooses between them. (Task 2)
3. **scoop can have a tool twice,** once for you and once for everyone on the PC. Those are two from the same package manager. (Tasks 2 and 9)
4. **Several tools with one `-Via`,** and only some have it: each is honored or declined by itself, and the others go on. (Tasks 10 to 12)
5. **Updating the other one puts it first on `PATH`.** DotForge goes on using the same one, or tells you that it can't. (Task 11)
6. **DotForge can't write its note before an uninstall,** for example because the disk is full. Then nothing is uninstalled. (Task 16)
7. **Two shells at once:** one finishes a cleanup while the other installs the tool again. The second waits or declines, and says why. (Task 16)

---

## Stage 5.1: See

Nothing on the PC can change because of this stage. What an update or uninstall does stays as it is.

### Task 1: check the assumptions

No code changes. Write the answers in "What was checked" at the end of this plan. If one is wrong, correct the spec before going on.

- [x] Every place that looks for copies of a program today (`Get-DFInstallationHere`, `Get-DFProgramPresence`, `Get-DFFoundCopy`, `Get-DFKnownCopy`, `Get-DFNamedProgram`, `whence`), and what each would lose or gain from one shared answer
- [x] How long looking in the package managers' folders takes when each folder is gone through once for all tools. It was 0.5 seconds on this PC in a first try, and the limit is one second
- [x] Which launchers can be followed without starting them: scoop's, winget's links, npm's three files, cargo's, Chocolatey's, uv's. What the rest show
- [x] Which tools are only found through a Windows app on a fresh PC. Here they're winget, powershell and python
- [x] Which folders belong to Windows, PowerShell and Git, and how DotForge can tell without naming them in core code
- [x] Save for later: the status of all tools, every uninstall plan (`-WhatIf`), and the time for a new shell and for the status

### Task 2: one place that says which installations there are

**You'll notice:** nothing, except that two tools with one program name are told apart when a package's own folder says whose it is.

**Files:** new `Setup/DFInstallation.ps1`, `Setup/DFInstallationFact.ps1` and `Setup/DFPackageFolder.ps1`, with what moves there from `Setup/DFUninstallPlan.ps1` and `Setup/DFProgramManager.ps1`; `Setup/DFToolInventory.ps1`.
**Tests:** new `DFInstallation`; `DFToolInventory`, `DFUninstallPlan`.

- [x] One function gives a tool's installations, each with the properties in N5. Another gives them for many tools, and goes through each folder once
- [x] **Several ways to one program are one installation** (N6): two folders on `PATH`, a link, an alias, a launcher and its program. Every path is kept. Test 1 from "Watch for these"
- [x] A launcher that can't be followed is its own row, and says so
- [x] Two places with identical files are two installations. Modules: test 2. scoop twice: test 3
- [x] **In use and found first are two facts** (N7). Test them apart: a folder DotForge puts first, and a shell that was opened before a change
- [x] `Via` and `Package` only from what can be seen (N5's second table). `Source` only from DotForge's note, and only for the very file it noted
- [x] Programs inside another installation: shown only when a shell finds them, with what they're part of
- [x] A place that can't be reached makes the answer incomplete, and the answer says so. Test without access and with a drive that isn't there
- [x] "Installed" in the status comes from the same answer, so the two can't contradict each other. Compare with what task 1 saved: no tool changes except those in task 3
- [x] Uninstall plans come out the same as in task 1
- [x] Commit

**Later tasks use:** for each tool a list of installations, whether the list is complete, and why not.

### Task 3: another product's program

**You'll notice:** on a PC that has only NanaZip, DotForge no longer offers to adopt 7zip.

**Files:** `Private/Test-DFToolAvailable.ps1`, `Setup/DFInstallation.ps1`; the records of winget and powershell, and `appAlias` in the schema.
**Tests:** `DFInstallation`, `DFToolInventory`, `Test-DFToolAvailable`, the schema test.

- [x] A Windows app counts as a tool only when the tool's record names the app. winget and powershell get that, as python has it
- [x] Any other app with that program name is shown as part of that app, and marked as another product. It isn't "installed", it can't be adopted, and no command works on it
- [x] With scoop's 7zip and NanaZip: one installation of 7zip, and a row for the other product
- [x] **Nothing is added to what a new shell checks.** A tool that is set up loads as before
- [x] Look at T-122 (`-Missing` passes over a tool when only another tool's copy is here). If this solves it, it leaves `TODO.md`. If not, it stays as it is
- [x] Commit

### Task 4: the status shows installations

**You'll notice:** `Get-DFToolStatus curl` shows both, `-Installations` gives a row for each, and `-Multiple` lists the tools that are here more than once.

**Files:** `Public/Get-DFToolStatus.ps1`, `Setup/DFToolStatusView.ps1`, `Setup/DFToolStatus.format.ps1xml`.
**Tests:** `Get-DFToolStatus`, `New-DFToolStatus`.

- [x] Every status row has `Installations`, also for no and for one installation. It's the same kind of object that `-Installations` returns, and a test reads it without any formatting
- [x] **What you get is a copy** (N5). Change an installation, its list of paths, and the list it's in: the next status, and what DotForge works with, are the same as before. Two calls never share an object
- [x] `-Installations` works with names, groups and every filter. Without any it lists all that were found
- [x] `-Multiple` works with and without `-Installations`, and doesn't count another product
- [x] How one tool looks on screen: as in the spec, with one line for each installation. With one installation there's no extra part
- [x] When the one DotForge uses isn't the one this shell finds, the status names both
- [x] "Found" in every text, never "all"
- [x] The status changes nothing and starts nothing. Test DotForge's record, files and the session before and after
- [x] Measure: one second more at most for all tools, and no difference for one
- [x] Complete help, the reference, and commit

### Task 5: no command takes an installation for a tool

**You'll notice:** giving an installation to a command explains what to type. Piping something into `Sync-DFTool` no longer starts a sync.

**Files:** `Setup/DFInitializeRun.ps1` (where the name is taken from what is piped); every command in `Public/` that takes tools.
**Tests:** new `InstallationInput`; the tests of each command.

- [x] An installation is rejected by every command that takes tools: piped, and as an argument. Also after `Select-Object`, and read back from CSV and JSON. A test goes through all commands, so that a new one can't forget it
- [x] The message names the tool, and a command that works now. In this stage that isn't `-Via` for updating and uninstalling, which comes with 5.2
- [x] **A command that takes nothing from a pipeline does nothing when something is piped in,** or an empty pipeline. Today it runs as if nothing had been piped. Here that's `Sync-DFTool`, `Update-DFTool`, `Update-DFModule`, `Remove-DFDesktopEnv` and a few others: a test finds every command that changes something and runs without a name
- [x] **No new way to start an update or uninstall.** `Update-DFTool` and `Remove-DFTool` learn to take tools from a pipeline in 5.2, with the new rules (tasks 10 and 11)
- [x] The help says where the protection ends: a name you took out yourself is a tool's name
- [x] Complete help, the reference, and commit

### Task 6: review, trial, merge

- [x] The guide, the glossary (**found**, **part of**, **other product**), `docs/tool-lifecycle.md`, the changelog and `CLAUDE.md`
- [x] The full suite, and the project's checks
- [x] **An independent review** by a separate agent that gets the spec, the guideline and the code, and not this plan's reasoning. Ask for three things: two ways to one program that count as two; one that counts although it's another product; and a way for an
  installation to become a tool name
- [x] **On this PC,** from the worktree: compare the status of all tools with what task 1 saved, and explain every difference. The same tools load, in the same time
- [x] **In the virtual machine:** curl from Windows and scoop, one tool from scoop and winget, a tool from an ordinary installer, NanaZip alone, and a drive that is taken away
- [x] Write the results below, and correct the spec where the code ended up different
- [x] The full suite on the last commit, merge into `main`, push, wait for the checks, and remove the worktree

---

## Before 5.2: the program DotForge runs in

You asked whether the corrected list of installations had bypassed the protection of the running PowerShell. It hadn't. Checking it showed two other gaps, which were there before this piece. Both are closed.

| Question | Answer |
| --- | --- |
| Did I look at the plan apart from the command? | Yes. My comparison asked only for the plan. The command checks first whether the session runs in the program, and then makes no plan |
| Does the command still refuse? | Yes, with one installation and with several, as a Windows app in any of its folders, with `-Force`, `-IncludeDependents` and `-WhatIf`, and named together with other tools. `Sync-DFTool -Prune` and `Update-DFTool` leave it alone too |
| Did the correction change that? | No. That check asks only for the name of the running program, and never looks at installations |

**What was missing:**

- **Only the tool you named was checked.** One that would go along with it, because it needs it, wasn't. A zellij that came from cargo is only found with cargo, so `Remove-DFTool cargo -IncludeDependents` would have uninstalled it with its sessions open. PowerShell needs no other tool, so it was never at risk.
- **Nothing looked again right before an uninstall.** A session that you opened while the question was on the screen wasn't noticed.
- **A message said too much.** Where nobody can answer, `Sync-DFTool -Prune` named every tool that is no longer in `Tools`, as if each could be uninstalled. It now says that nothing was uninstalled, and how to see which can be.

**Tried in the virtual machine,** with the PowerShell from the Store, with both of its folders on `PATH`, and with a second PowerShell from scoop that the session ran in: 21 tries with `Remove-DFTool`, `Update-DFTool` and `Sync-DFTool -Prune`. PowerShell stayed every time, and winget and Windows still listed it.

**One thing is left for task 10:** with two PowerShells, the message names the command of a package manager that has one, and that needn't be the one the session runs in.

---

## Stage 5.2: Choose

### Task 7: check the assumptions about the package managers

No code changes. Everything here runs in the virtual machine, except for looking.

- [x] **winget's details:** the part with the entry's name in Windows' list, in English and two other languages. With an app, a program without an installer, and one that isn't installed. With no network, and with a version before 1.28: what does it say, and how can DotForge tell?
- [x] **From the entry to the program:** the folder, the uninstall command, and Windows Installer's list for one file. How long each takes. How often the folder in the entry is missing, wrong, or holds several products
- [x] **Chocolatey:** does it note which entry an installer made? If not, those programs stop, and the spec says so
- [x] uv's own list, the links of installer scripts, and the folder of Windows' optional features
- [x] Two packages of one package manager for one program, and one package with several programs
- [x] **For N14:** for which package managers it's known where a package has its program. What a package looks like after its program, or its whole folder, was deleted by hand. What the package manager then really does, and what it touches elsewhere
- [x] Whether `winget upgrade` and `winget uninstall` can be told exactly which entry is meant
- [ ] **Bring N14's open details back to you, and wait for the answer** before task 8 builds them

**Found on 2027-01-02:** [what the package managers know and do](../specs/2027-01-02-package-managers-investigation.md). German was the only other language that winget really answered in.

### Task 8: which program a package is

**You'll notice:** `Remove-DFTool gh -WhatIf` no longer says that winget doesn't know where it put this.

**Files:** new `Setup/DFPackageProgram.ps1`; `Tools/winget.manage.ps1`, `Tools/uv.manage.ps1`, and the other package managers that task 7 found; their records, and the schema; `Setup/DFUninstallPlan.ps1`.
**Tests:** new `DFPackageProgram`; each package manager's test.

- [ ] A package manager's record can name a function that says which programs a package is. Core asks it, and knows nothing about the package manager
- [ ] Three answers: this installation, not this one, and can't tell, with the reason in words. "Can't tell" stays so, whatever else points to it
- [ ] Each row of N5's second table. The folder in Windows' list only counts when it's there, and when it belongs to that one product
- [ ] **A package manager that knows a program it didn't install:** `Via` is set, and `Source` stays empty
- [ ] **A package without a program** (N14), as you decide it: each of its conditions is a question of its own, and each missing one is a test. A folder that holds other files, can't be opened, or belongs to several products, and a package that overlaps another installation. Test a drive that is away and another disk with its letter: neither counts as deleted. Check first that scoop runs none of a package's own scripts when its folder is empty
- [ ] **Programs in one product's folder** (N6): one installation only when the product is the tool, and version and architecture don't differ. Git's stay one. MSYS2's jq, and one in scoop's `msys2`, are two. Every path that was found stays in `Paths`
- [ ] winget is asked once for all packages, in English where it can (`--output-locale en-US`), and only its own catalog (`--source winget`)
- [ ] **The answer decides, and not the version.** DotForge asks for the details and looks at what comes back. Not supported, another language, an error, no answer in time, cut off, garbled, without the entry's name, or fitting two programs: "can't tell", also from a new winget. The message says what would help
- [ ] It's asked once for each command, and only for the tools in question
- [ ] On this PC, looking only and without GnuPG: 11 of the 12 tools in the spec's table are placed, and python isn't
- [ ] Each assumption about another program goes into `docs/external-dependencies.md`
- [ ] Commit

**Later tasks use:** for an installation the package managers that can act on it, or that it can't be told.

### Task 9: which installation is meant

**You'll notice:** nothing yet.

**Files:** new `Setup/DFInstallationChoice.ps1`.
**Tests:** new `DFInstallationChoice`.

- [ ] One function gets a tool's installations, what you typed, and what is to be done. It answers with one installation, or with the reason why not and the commands that would work
- [ ] Each row of N3's table is a test, and each of N4's. The same with `-Force`, and with confirmation turned off
- [ ] **`-Via`** with a package manager's name means that one. `npm`, `pnpm` and `bun` each with and without the others here, and with the tool from one of the others. A name that is only a source: the one that has the tool, and declined when two have it. One place in the code answers this, for task 12 too
- [ ] Each way it can't be honored is a test: not here, not clear which program it is, another product, two from the same one (test 3 from "Watch for these"), a package manager that isn't here or fails, a name that doesn't exist
- [ ] When it declines, the answer never holds an installation. So no caller can use one by mistake
- [ ] The commands it names are ones that work. A test runs each against the same situation
- [ ] The messages as in the spec: first what didn't happen, then why, then what to type
- [ ] Commit

### Task 10: uninstalling goes by it

**You'll notice:** `Remove-DFTool curl` explains instead of proposing scoop's. `Remove-DFTool curl -Via scoop` uninstalls that one.

**Files:** `Public/Remove-DFTool.ps1`, `Setup/DFUninstallPlan.ps1`, `Setup/DFUninstallRun.ps1`, `Private/Find-DFToolSource.ps1`.
**Tests:** `Remove-DFTool`, `DFUninstallPlan`, `Sync-DFTool`.

- [ ] The plan is made from the answer of task 9. "The first package that was found" is gone from the code
- [ ] **The two rows in the corrections' C5 that went on without knowing the program are gone,** and their tests say the opposite now
- [ ] The plan names the one that goes, and every one that stays
- [ ] Right before the package manager starts, everything is looked at again. An installation that changed, disappeared or moved since the plan: nothing is done, and it says what changed
- [ ] **Programs that come with it** (N10): named when they're in use or managed. When a managed tool that stays uses one, it stops, with the same message and the same ways out as for tools that need each other. It goes on only when that tool uses another installation already. Test one that is here and isn't used, one that no new shell finds, and one that would have to be adopted first
- [ ] **A package without a program** (N14): the plan as in the spec, only for a tool you named, and with each condition checked again right before. `-Prune` never offers it
- [ ] `-Prune` offers the same tools as before. Compare with task 1
- [ ] **The package manager is told which one:** winget with `--scope` and `--source winget`, and scoop with `-g` for the one that's there for the whole PC. winget's module can't say for whom, so it isn't used for this
- [ ] From a shell with admin rights, winget refuses to uninstall what was installed only for you. That's declined before anything starts
- [ ] Afterwards, when the package is still listed, DotForge waits a few seconds and looks again. An uninstaller can still be at work when winget says that it's finished
- [ ] With two PowerShells, the message that refuses to uninstall the running one names a command that fits that one, or none
- [ ] **Tools from a pipeline,** by the same code as `Initialize-DFTool`. All are collected and checked before anything is done, one wrong object stops all of them, and an empty pipeline does nothing. The same tools typed, from a group and from a pipeline give the same result
- [ ] Several tools in one call (test 4 from "Watch for these"), and two tools in one package
- [ ] `-WhatIf` shows the same plan and changes nothing
- [ ] Complete help, the reference, and commit

### Task 11: updating goes by it

**You'll notice:** `Update-DFTool curl` is about the one you use, and the table shows the other one's update.

**Files:** `Public/Update-DFTool.ps1`, `Private/Get-DFToolUpdate.ps1`, `Setup/DFSetupRepair.ps1`, `Setup/DFProgramNote.ps1`.
**Tests:** `Update-DFTool`, `Update-DFTool.Repair`, `DFProgramNote`.

- [ ] The table has a row for each other installation found that has an update, with its `Via`. `-All` leaves those alone, and the last line says so
- [ ] A named update is about the one in use. Each row of N4's tables
- [ ] **Not knowing the new version goes on, and not knowing the program stops.** Two separate tests
- [ ] **Right before each package manager starts, everything is looked at again,** with the code from task 10. An installation that disappeared, is another one now, or became unclear isn't updated, and it says what changed. Test it for one tool, for several of one package manager, and for `-All` where updating the first group changes one in the second. The others go on
- [ ] **The note is only renewed for the installation that was updated,** and only when DotForge had noted that one. Today it's whichever file changed
- [ ] **Updating one that isn't in use changes nothing else.** One test for each point of N4's list. Each compares before and after: DotForge's notes for the tool, git's settings, the files DotForge made, what the tool needs to load, and that no repair ran
- [ ] The same when DotForge had installed that one: only the note about it is renewed
- [ ] **A released tool** can be updated, with and without `-Via`, and stays released
- [ ] Afterwards one look at whether the one in use is the same. Test 5 from "Watch for these"
- [ ] An update that fails changes none of DotForge's notes
- [ ] **A check that failed is never "up to date".** Today a failed `scoop status` is, and winget's module the same way. Each package manager's check says that it failed, also when its exit code is 0. The table names it, and the last line doesn't say that everything is up to date. Where a package manager can't tell a saved answer from a new one (pnpm, pip, mise), nothing is claimed about it
- [ ] **Tools from a pipeline,** as in task 10. An empty one doesn't show the table, and doesn't update anything
- [ ] The update pickers use package names, and stay as they are. A test shows that they don't renew a note for another installation
- [ ] Complete help, the reference, and commit

### Task 12: `Install-DFTool -Via`

**You'll notice:** `Install-DFTool curl -Via scoop` no longer adopts Windows' curl.

**Files:** `Setup/Invoke-DFInstallCommand.ps1`, `Shared/DFInstallSource.ps1`, `Private/New-DFInstallPlan.ps1`.
**Tests:** `Install-DFTool`, `New-DFInstallPlan`, `DFInstallSource`.

- [ ] `-Via npm`, `-Via pnpm` and `-Via bun`: the one you named installs it, or is offered, or it's declined
- [ ] Each row of N2's table. Declined means for that tool: not installed, not adopted, not set up. The others in the same call go on
- [ ] The tool is here from that very source: as now, it's set up if it isn't yet
- [ ] The package manager isn't here: it's offered, as when no source is possible. With nobody to answer, it's declined
- [ ] `IncludeSources` or `ExcludeSources` rule the source out: `-Via` still wins, as now
- [ ] **`InstallVia` in the config keeps its meaning.** Its tests don't change
- [ ] What a tool needs may come from another source, as now: you named the tool, and not what it needs
- [ ] `-PassThru` says why it was declined
- [ ] Complete help, the reference, and commit

### Task 13: review, trial, merge

- [ ] The guide (updating, uninstalling, several installations, and when `winget` has to be used directly), `README.md`, `examples/`, the changelog, `CLAUDE.md`. The corrections spec says at C5 and C6 what replaced them. The investigation's sentence about
  winget gets a note
- [ ] The full suite, and the project's checks
- [ ] **An independent review,** as in task 6. Ask for four things: a way to another installation than the one named; a place that goes on without knowing the program; an update of one installation that changes something for another; and a message that
  names a command that won't work
- [ ] **In the virtual machine,** for real: the spec's first table with both curls. One tool from scoop and winget: update and uninstall each, both ways round. Git, gh and PowerShell from their installers. winget before 1.28. A tool in Git's folder that another tool needs. An unattended run with confirmation turned off
- [ ] **On this PC,** with `-WhatIf`: compare each tool's plan with task 1, and explain every difference
- [ ] Results, full suite, merge, push and checks, as in task 6

---

## Stage 5.3: Clean up

### Task 14: check the assumptions about the release code

No code changes.

- [ ] Can the release code undo only what's about one installation (`Get-DFChangeMark`)? Go through every kind of change, with real notes from before and after the corrections
- [ ] What DotForge still knows at each moment of an uninstall: before, while the package manager runs, and after. What has to be noted before it starts
- [ ] Which changes can only be undone while the program is still there, such as coreutils' commands or a service
- [ ] What an older DotForge does with a tool's entry that has an unfinished cleanup
- [ ] Each of the nine setup scripts, run twice in an isolated folder, and once with files of yours in the way
- [ ] **Bring N15 back to you, and wait for the answer** before task 16 builds it

### Task 15: an uninstall cleans up like a release

**You'll notice:** after `Remove-DFTool delta`, its theme file and its line in git are gone too, if DotForge made them. The plan says so beforehand.

**Files:** `Setup/DFUninstallRest.ps1`, `Setup/DFUninstallRun.ps1`, `Setup/DFUninstallPlan.ps1`, `Setup/DFReleasePlan.ps1`, `Setup/DFReleaseUndo.ps1`.
**Tests:** `DFUninstallRest`, `Remove-DFTool`, `DFReleasePlan`.

- [ ] The release code decides for both. There is no second rule, and the code it replaces is gone
- [ ] Each row of the cleanup table, for the last one and for one of several. Each kind of change, with made, found, unknown, edited, and needed by something that stays
- [ ] **A variable that leads to your settings or data stays,** while the place is there or can't be checked. Test a program that is the last one
- [ ] A folder on the account's `Path` goes only when it's really gone
- [ ] The plan shows what is undone and what stays, before the question. What wasn't shown isn't undone
- [ ] A change that needs the program is undone first. If the package manager then fails, or the window is closed before it's done, it's put back
- [ ] An uninstall that fails leaves the tool managed and set up as before
- [ ] The one in use goes and another stays: the tool waits for its adoption, as now
- [ ] Shared pieces go with the last tool that needs them, as in a release
- [ ] Nothing inside a folder is looked at
- [ ] Commit

### Task 16: an unfinished cleanup can be finished

**You'll notice:** when a file can't be deleted, it says so, and `Remove-DFTool delta` finishes it later. The status reminds you.

**Files:** new `Setup/DFUninstallFinish.ps1`; `Setup/DFUninstallRun.ps1`, `Public/Remove-DFTool.ps1`, `Setup/DFToolStatusView.ps1`, `Setup/DFReleasePlan.ps1`, `Setup/DFSetupSync.ps1`.
**Tests:** new `DFUninstallFinish`.

- [ ] Before the package manager starts, it's noted what you agreed to. If that can't be noted, nothing is uninstalled (test 6 from "Watch for these")
- [ ] One thing that fails doesn't stop the rest. Each is crossed off when it's done
- [ ] **No package manager can start while a cleanup is finished,** by the same refusal that holds for adopting and releasing. Every test in this task runs with it
- [ ] The plan names the earlier uninstall, says that the program is gone, and lists what's left. It has its own question, and `-WhatIf` works
- [ ] **Each row of N9's table.** For a failure at each step, and for a window closed at each step: before, while and after the package manager runs
- [ ] **Another installation is here:** it isn't touched, with confirmation turned off too, and the message names the command for it. This is the case from your review, and it's tested both with one that was there before and with one that came later
- [ ] The tool was installed again, or adopted, before the cleanup was finished: what the new setup uses is no longer part of the cleanup
- [ ] Something was changed since, is needed now, is gone, or can't be reached
- [ ] `-Via`: declined, with both commands
- [ ] **There is always a way out** (N15, as you decide it). Something that can never be undone doesn't block the tool for good, and you don't have to release the installation you use now. Test it with a drive that is gone, with another installation adopted in between, with Enter, with nobody to answer, and with confirmation turned off
- [ ] **Left isn't removed.** No message, result or note says that something left in place was removed, and the status goes on naming it
- [ ] `Reset-DFTool` takes over what's left, also when the tool isn't here any more. `Sync-DFTool -Prune` doesn't offer the tool, and says why
- [ ] Two shells at once (test 7 from "Watch for these")
- [ ] The status has a line for it, and a new shell doesn't look for it
- [ ] Commit

### Task 17: installing again after the last one is gone

**You'll notice:** a tool that you install again is set up completely.

**Files:** `Setup/DFUninstallRest.ps1`, `Private/DFToolSetupState.ps1`, `Setup/DFSetupRecord.ps1`.
**Tests:** `DFUninstallRest`, `Install-DFTool.Setup`, `SetupScripts.Contract`.

- [ ] Each row of N8's table, before and after the uninstall, and after installing again
- [ ] **What stayed counts as found,** also when it's identical to DotForge's file. Later updates and a release leave it alone
- [ ] Your answer about existing data holds while the data is there. When it's gone, the answer goes too
- [ ] A released tool stays released, through uninstalling and installing with a group or `Sync-DFTool`. Installing it by name asks, as now
- [ ] **Each setup script twice:** the second run changes nothing. With files of yours in the way: they stay as they are. A test goes through all scripts, so a new one is covered
- [ ] The plan names what a setup script changes, before you agree, also the second time
- [ ] Commit

### Task 18: review, trial, merge

- [ ] The guide (what an uninstall takes, and how to finish a cleanup), the glossary (**cleanup**), `docs/tool-lifecycle.md`, the changelog, `CLAUDE.md`
- [ ] The full suite, and the project's checks
- [ ] **An independent review,** as in task 6. Ask for four things: a way to uninstall something while finishing a cleanup; something of yours that is removed; something that another installation or your data needs; and a cleanup that is forgotten or never ends
- [ ] **In the virtual machine,** for real: uninstall delta, btop, coreutils and a tool with desktop settings, and compare every file, git setting and variable with before. Hold a file open so that it can't be deleted, install another delta, and finish the
  cleanup. Close the window while the package manager runs, and after it. Install each again
- [ ] **On this PC,** with `-WhatIf`, for a few tools: what would be undone, and what stays because of an older note
- [ ] Results, full suite, merge, push and checks, as in task 6. T-118 leaves `TODO.md`

---

## Stage 5.4: Gpg4win

### Task 19: what the two do to each other

No code changes. In the virtual machine only, with throwaway keys, from the same saved state each time.

- [ ] Each row of N11's table. Before and after every step: the programs and their versions, both packages in winget and in Windows' list, the folders, `PATH`, git's settings, services, and whether the throwaway key is still listed
- [ ] The same for Kleopatra and the other parts of Gpg4win: does it start, and does it still find GnuPG?
- [ ] What each uninstaller removes, and what it leaves
- [ ] The question: is there something, apart from the two entries in a list, that tells the cases apart for certain? Write down what, with its evidence. "Most of the time" is a no

### Task 20: build it, or say why not

- [ ] **If it can be told apart:** the record says what to look at, and core has no special case. The plan names everything that goes, Kleopatra too. Each case from task 19 is a test, and one that fits none of them is refused. Closes T-117
- [ ] **If not:** the refusal stays, and says how to uninstall it with winget. The guide and the spec have the reason and the evidence. T-117 leaves `TODO.md` with that answer
- [ ] An independent review, if anything was built. Then the trial, results, full suite, merge, push and checks, as in task 6
- [ ] The lifecycle page: piece 5 is built, and what pieces 6 and 7 got from it

Afterwards I ask whether to install the new development build on this PC. It isn't installed without a yes.

## Where your 15 tests are

| | Your case | Task |
| --- | --- | --- |
| 1 | Two paths to one installation | 2 |
| 2 | A launcher and its program, both on `PATH` | 2 |
| 3 | The one DotForge uses isn't the one the shell finds | 2, 4 |
| 4 | `-Via` that can't be honored | 9 to 12 |
| 5 | Updating one that isn't in use | 11 |
| 6 | Version not known, or program not known | 11 |
| 7 | A package manager that knows a program it didn't install | 8 |
| 8 | An installation disappears between plan and yes | 10 |
| 9 | An installation on a drive that isn't there now | 2, 15 |
| 10 | A cleanup fails, and is finished while another installation stays | 16 |
| 11 | Installed or adopted again before it's finished | 16 |
| 12 | The last one goes, and a variable leads to your data | 15 |
| 13 | A managed tool needs a program that comes with another | 10 |
| 14 | A released tool is updated, and stays released | 11 |
| 15 | Installations in a pipeline | 5 |

## What was checked

Each task adds its results here.

### Task 1

- **Three functions answered "where is this tool?" in three ways:** the status, the uninstall plan, and the search in a package's folder. They now read one list. Setup (`Get-DFNamedProgram`) and `whence` ask something else, which program a name starts, so they stay.
- **Time:** package managers' folders only have to be searched for a tool whose program isn't found there through `PATH`. The results are under task 2.
- **Launchers:** scoop's can be followed, and so can links (winget's, rustup's `cargo.exe`, uv's Python). npm's `.cmd` files, Chocolatey's, uv's and Windows apps' empty files can't. Chocolatey's is counted with the program in the package's own folder.
- **Wrong assumption: more than three tools come as a Windows app.** Of the packages in our records, winget's catalog has three as an app: PowerShell, Oh My Posh and the Python install manager. winget itself is one, and so is Python from the Store. All five get it in task 3.
- **What belongs to Windows is told by the owner.** Only Windows' own installer (TrustedInstaller) owns `curl.exe`, OpenSSH, `Dism.exe` and the modules that came with Windows PowerShell. Git's files don't have that owner. Modules that came with PowerShell are in its own folder.
  So PSReadLine 2.0.0 is part of Windows. The spec's example said "Windows PowerShell".
- **Windows' list of programs** names a folder for 175 entries here. It tells which program a folder belongs to for bun, coreutils, docker, git and komorebi. gh has an entry without a folder.
- **Saved:** the status of 110 tools with and without a session, and 110 uninstall plans. GnuPG is left out of every look on this PC.

### Task 2

- **All 110 uninstall plans are the same as before.** So is the status, but for two tools: winget's folder for tealdeer has the only `tldr.exe`, so tealdeer is installed, and tlrc isn't. Before, both were "unknown".
- **A tool that only its package manager's folder shows counts as installed now.** Nothing but the status relies on that: adopting, installing and uninstalling go by what a shell finds, as before. `Install-DFTool` had picked it up at first, and a test that was already there caught it.
- **DotForge's older notes name only the package, not the file.** For those, `Source` is filled in when exactly one installation is in that package's folder. Otherwise an empty `Source` would say "DotForge has no record of it", which is wrong.
- **Time for all tools:** 1.3 seconds before and 1.8 now for the first call, 0.8 and 1.1 after that. For one tool: 0.17 and 0.22.

### Task 3

- **`appAlias` says which apps are the tool** (`app`), for winget, powershell, script, oh-my-posh, pymanager and python. Any other app with a program of that name is another product.
- **Installing looked at it too.** With only NanaZip on a PC, `Install-DFTool 7zip` would have adopted NanaZip's file. It installs 7-Zip now.
- **A load is as before:** for a tool that's ready it only looks for a program with that name. So a shell still loads 7zip when only NanaZip has a `7z.exe`. The status then says that it isn't installed and whose file that is.
- **T-122 is solved with it.** `Install-DFTool -Missing` now also installs what your config asks for when only another product has a program of that name: NanaZip's `7z.exe`, or Git's `gpg.exe`.

### Task 4

- **The status took no groups.** The task said that `-Installations` works with them, but `Get-DFToolStatus +git` answered that there's no such tool. It takes groups now, also without `-Installations`.
- **A product can bring the same program twice.** Opened from Git Bash, or with Git's Unix tools on `PATH`, a shell finds `Git\cmd\git.exe` and `Git\ucrt64\bin\git.exe`, and git counted as two installations. Two files in the folder of one product, or in one version of a package, are one now. Two versions of a package
  are still two. This refines N6, and the spec says so.
- **`Path` is the one DotForge uses.** Until now it was the first one found, which can be another one when DotForge puts a folder first for a tool.
- **When the one in use isn't the one this shell finds,** the status says both, in `Detail` and with "this shell" in the list.
- **Places nobody can look in:** one warning with `-Installations` and `-Multiple`, and a line in `Detail` when you ask for one tool. The plain lists stay as they are.
- **A tool you name that may be here:** `-Installations` has no row for it, which would look like a no. So it says that it isn't certain, and why.
- **JSON needs one more level:** `ConvertTo-Json -Depth 4`. With PowerShell's own depth of 2 it warns, and writes the paths as one text. The help says so.
- **Time:** for all tools 1.4 seconds instead of 0.8 (2.0 instead of 1.3 the first time in a shell), and for one 0.23 instead of 0.17. It was 0.35 for one until DotForge looked at the tool's own packages before everyone else's.
- **On this PC** only the two known rows differ from before, tealdeer and tlrc, and all 110 uninstall plans are the same.

### Task 5

- **Every exported command is sorted into one of two lists in the test:** it takes tools, or it takes something else, and then the list says what. A new command with a name fails the test until someone has decided that. There are 12 that take tools. All reject an installation in seven forms: as it is, as a selection of its
  properties, with a `Name` added by `Select-Object`, and read back from CSV, JSON and PowerShell's own XML.
- **The form with a `Name` got through at first.** PowerShell leaves out what an object was made from when `Select-Object` makes a new one. So the properties decide now, and not the type.
- **What was piped in can't be named** by a command that takes nothing from a pipeline: PowerShell doesn't show it. The message then says `Update-DFTool <name>`. As an argument, and in `Initialize-DFTool` and `Reset-DFTool`, it names the tool.
- **PowerShell still writes its own error for each piped object first.** That can't be turned off without taking them.
- **19 commands that change something do nothing now when something is piped in,** also an empty pipeline. Not among them: `Add-DFToPath` and `New-DFDirectory`, which do nothing without a folder.
- **A real start never looks like a pipeline.** Tried with `-File`, `-Command`, commands read from the input, a redirected input, jobs and other runspaces: PowerShell never says that input is expected. So a profile's `Start-DFSession` can't be refused by mistake.
- **`Remove-DFDesktopEnv` with an empty list of names** took that for "all tools". It asked first, but it's the same mistake as an empty pipeline. It removes nothing now.

### Task 6

**The full suite found one fault, in the tests.** A test file left `PATH` and the XDG folders pointing at its own folder, and the files after it in the same run failed. `build/Test-DFFull.ps1` now checks that a run leaves them as they were. With that check, more test files turned out to do the same without harm so far.
They're corrected, most of them in the shared helper.

**The trials in the virtual machine** showed every installation right, and looking changed nothing. Two things were better afterwards:

- The version of winget's own packages wasn't shown. It's in Windows' list, next to the package's folder.
- `-Installations` for a tool that isn't here said nothing at all. It says now that none was found.

**The review found twelve things.** In none of them did a command act on an installation as if it were a tool. Each has a test that failed first:

| What was wrong | Now |
| --- | --- |
| `Initialize-DFTool -Requested` ignored what was piped in, also an empty pipeline, and planned what the config asks for | It does nothing and says why. A test goes through every form of every command that takes tools from a pipeline |
| A list of installations inside a list of names became blanks, and the command went on with the other names | All of it is rejected |
| For NanaZip's `7z.exe`, the message suggested the command for 7zip | It says that it's another product's program, and suggests nothing |
| `Sync-DFTool curl` took the name for a folder | It's an error. `Sync-DFTool` has no name to give |
| PowerShell from the Store was here two or three times | Once |
| A launcher of a version manager such as mise counted as a second installation when it's an `.exe` | It's shown as a launcher that can't be followed, and isn't counted as certain |
| A launcher of scoop's with arguments counted as a second installation | It leads to the program, when that has the tool's own name. What DotForge notes at an install stays as strict as it was: such a launcher isn't noted |
| Two nightly versions of a package were one | Two |
| The only installation wasn't "in use" while its package manager wasn't loaded | It is. An uninstall still doesn't count on it |
| With a note that fits two installations, `Source` was empty for both, which means "no record" | `$null`, and `Detail` says that DotForge installed one of them |
| Another product's file in a package manager's folder: `Via` was empty, which means "no package manager" | Not known |
| A module outside the module folders: the text named `PATH` | `PSModulePath` |

- **One plan changed with that, and no command did.** I compared the *plans* of 110 tools, which only say which package and which installation an uninstall is about. With both of its folders on `PATH`, PowerShell's plan couldn't tell which one is meant, and now it can. The other 109 are the same.
  _Corrected on 2027-01-02: this said that `Remove-DFTool powershell` now shows its plan and asks. That was wrong. The command refuses to uninstall the PowerShell it runs in before it makes a plan, also with `-Force`, and did so before and after this change. See "Before 5.2"._
- **`@() | Install-DFTool` and `@() | Remove-DFTool`** stop at PowerShell's own error about the missing name, and do nothing. Pipelines for them are part of 5.2.
- **The same 57 tools load on this PC,** in the same time: 2.64 seconds for a new shell, and 2.69 before.
- **Time:** the status of all tools takes 1.4 seconds instead of 0.8, and 2.0 instead of 1.3 the first time in a shell.
