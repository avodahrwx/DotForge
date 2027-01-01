# Adopting existing tools: plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to work through the tasks in order.
> Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** `Initialize-DFTool` adopts tools that are already on this PC: DotForge manages them from then on. It never installs, downloads, replaces, updates or removes a program, and it leaves the shell as it was.

**How:** it uses the plan, the questions, the steps and the way of backing out that `Install-DFTool` has, without its installing part. What is on the PC comes from the code behind
`Get-DFToolStatus`, and what loads next from the code that judges a new shell. Three rules are corrected on the way, for both commands: what counts as a program, what a tool needs comes along, and
which command a message names.

**Built with:** PowerShell 7.2+, Pester 6.

**Spec:** [Adopting existing tools](../specs/2027-01-01-set-up-existing-tools-design.md). Read it first: the decisions (E1 to E15), the tables and the tests are there, not here.
The words are in the [glossary](../../glossary.md). **Adopt** is what the user wants, and **set up** is the work it can take.

## The tasks

| Task | What you get | Decisions | What changes for you |
| --- | --- | --- | --- |
| 1 | The assumptions are checked, and the words are in the glossary | E14 | nothing |
| 2 | One idea of what counts as a program | E12 | `Install-DFTool python` works on a fresh Windows |
| 3 | What a tool needs is set up with it | E3 | `Install-DFTool PSFzf` also sets up fzf |
| 4 | Downloads in a setup are declared, and skipped when they aren't needed | E2 | television keeps the channels you have |
| 5 | `Initialize-DFTool`, as a preview only | E5, E6, E9, E10, E13, E15 | **you can look at what it would do** |
| 6 | It really adopts, and the shell stays as it was | E1, E7, E8 | **the command works** |
| 7 | A program from cargo, npm and the like gets its manager | E11 | nothing on this PC |
| 8 | Every message names the simplest command, in the new words | E4, E14 | the notice, the status, the guide |
| 9 | An independent review, a real trial, merge | | nothing new |

All of it is built in a worktree, `../DotForge-set-up-existing`, and merged once, after task 9. Tasks 2, 3 and 4 don't depend on each other. Each is a correction that is useful without the rest.

## Rules for every task

- Each test is written first and seen to fail. Tests use `tests/TestSupport.ps1`, and none runs a real package manager.
- **You say what you want, and never need to know how DotForge keeps track** (`CLAUDE.md`, "Design Around User Intent"). Read every new message with that in mind: no word about the record or its marks.
- **The same tools give the same result,** whichever way they come in. Nothing may ask how a name was passed.
- No tool or manager name in core code (`Private/`, `Public/`, `Shared/`, `Setup/`). What is true of one tool is in its record.
- **Unknown is never a yes or a no.** Nothing is set up on a guess.
- **A new shell does nothing more than now.** Only tasks 2 and 8 touch code that runs then, and each measures it.
- After a change in `Tools/*.json` or a setup script: rebuild the registry. In `Shared/`, `Private/` or `Public/`: the bundle. In help text: the reference.
- Run the tests of the files you touched during a task, and the full suite in task 9.
- Nothing on this PC's SSH, network or installed programs changes. On this PC, real setups only in an isolated folder, and never of a tool whose files go beside its program (btop) or
  that has desktop settings. Everything else in the virtual machine `DotForge-test`.

## Watch for these

The spec doesn't mention them, and they could easily go wrong. Each has its test in the task named.

1. **The same tool twice, in other capitals, in a name and a group, and an unknown name among them.** Each tool once, and one warning. (Task 5)
2. **A tool record of the user's own,** without a package source, or with a setup script in the user's folder. It's adopted by the same rules, and its script can't install either. (Task 6)
3. **Two shells that adopt the same tool at the same time.** The second leaves it alone and says why. (Task 6)
4. **A tool that is loaded in this shell already.** Its variables, aliases and keys stay as they are, also when its setup adds something. (Task 6)
5. **A setup script that goes to another folder, or changes a preference.** The shell is where it was, with its own preferences. (Task 6)

## Task 1: check the assumptions

No code changes. The glossary gets the words first: discover, install, adopt, set up, manage, enable, load, disable, release, uninstall. Release is marked as not built yet. Write the answers in "What was checked" at the end of this plan. If one is wrong, correct the spec before going on.

- [x] **The reason a tool is here:** today the record knows three (`manual`, `config`, `dependency`). A tool you adopt needs a fourth, `adopted`. Go through every place that reads the reason, and
  write down what each must do with the fourth. Check that an older DotForge can still read such a record
- [x] **What setting up changes in the shell:** run each kind of step, and each of the nine setup scripts, in an isolated folder. Compare the variables, `PATH`, aliases, functions, the folder, preferences
  and DotForge's own memory before and after. Is there anything that can't be put back?
- [x] Does any step need the tool to be loaded, or this shell to keep what it changed?
- [x] **Installed, and not found by this shell:** for each reason the status gives, does a new shell find the program once the tool is set up? A program in a folder of its own (7-Zip) and one behind another
  tool's copy (uutils) should, and one in a quoted `PATH` folder shouldn't
- [x] **Where each manager puts programs,** and how a record can say it: cargo, bun, pnpm, mise, fnm, and npm under each kind of Node. Can npm's folder be known without starting npm? When it can't, that program
  gets no note
- [x] What each setup script starts, and that only television's downloads
- [x] **Who calls `Invoke-DFManagerCommand`,** and which calls aren't about packages: turning coreutils' commands on and off, and starting a service. Can either happen while a tool is adopted, or while that is undone? Is there a download that doesn't go
  through it?
- [x] What DotForge remembers in this shell: which of it is about the shell (put back), and which about the PC (looked up again)
- [x] Which messages, help texts and pages name `Install-DFTool` for a tool that is here already. List them for task 8
- [x] Save, for task 9: the time a new shell takes, and what `Install-DFTool` prints today for hexyl, PSFzf, television, fnm and a tool that is set up

## Task 2: what counts as a program (T-114)

**You'll notice:** on a fresh Windows, `Install-DFTool python` offers to install Python.

**Files:** `Private/Test-DFToolAvailable.ps1` and its callers; `Setup/DFSetupProgramFolder.ps1`, `Setup/DFToolInventory.ps1`; `TODO.md`.
**Tests:** `Test-DFToolAvailable`, `DFSetupProgramFolder`, `Install-DFTool`, `Activation.Record`.

- [x] A file of Windows that only opens the Store isn't the program. A real copy further down `PATH` still counts, as now. Only a tool whose record has `appAlias` gets the extra look
- [x] The rule for such a file, and the one for a module folder, have one home. The status and a new shell both use it
- [x] A `PATH` folder in quotes isn't searched, because PowerShell doesn't search it. `Install-DFTool` finds the program there through the status's code, doesn't install a second copy, and says what to correct
- [x] An empty module folder isn't a module. A folder with only versions in it is one when a version holds the module
- [x] Test: for each case, the status, `Install-DFTool` and a new shell say the same
- [x] Measure a new shell: no difference from task 1
- [x] Take T-114 out of `TODO.md` and commit (`Closes T-114`)

## Task 3: what a tool needs comes along

**You'll notice:** `Install-DFTool PSFzf` with fzf on the PC sets up both, and says "needed by PSFzf".

**Files:** `Setup/DFInstallRun.ps1`, `Setup/Write-DFToolSetupPlan.ps1`.
**Tests:** `Install-DFTool.Setup`, `Sync-DFTool`, `ToolsDecide`.

- [x] `Get-DFMissingRequirement` only adds needed tools that aren't installed. It also has to add those that are here and not set up, and what those need in turn. Its new name is `Get-DFOpenRequirement`
- [x] It passes over a tool without packages of its own today. That must not hide what such a tool needs: cargo needs rustup, and has no packages
- [x] Each needed tool is in the plan once, before the tools that need it, with who needs it
- [x] **A needed tool that can't go on holds back those that need it:** not installed and can't be installed, excluded, skipped, undecided, or with a problem. Today that only works for tools that are being installed
- [x] **A needed tool whose setup fails** holds them back too. They aren't touched, and are reported as not set up, with the reason
- [x] The rest of the run goes on. A needed role (any Python for glances) never holds anything back, as now
- [x] `-Existing` counts for the tools that were asked for, not for those that only come along. One of those with open data waits for a decision, and so does the tool that needs it
- [x] **An earlier skip stands** for a tool that comes along, and with `-UseDefaults` for every tool. The rule that `-Pending` has for it, with a skip from the config, gets one home that all commands use
- [x] Test each row of the table in E3, for a name, `-Pending`, `-Missing` and `Sync-DFTool`. Also two tools that need fzf, and a chain of three
- [x] Try it: PSFzf in an isolated folder, first with `-WhatIf`, then for real
- [x] Commit

**Later tasks use:** `Get-DFOpenRequirement`, and the run's `Waiting`: each tool that is held back, and what it waits for.

## Task 4: downloads in a setup

**You'll notice:** `Install-DFTool television` leaves channels you already have as they are.

**Files:** `Tools/television.json`, `Tools/television.setup.ps1`, `Shared/Test-DFToolSchema.ps1`, `Shared/Import-DFToolDb.ps1`, `Setup/Get-DFToolSetupPlan.ps1`, `docs/guide/writing-a-tool.md`.
**Tests:** `Get-DFToolSetupPlan`, `ToolRegistry`, television's own; new `SetupScripts.Contract`.

- [x] **A new field in a tool record,** `setup.downloads`: what is downloaded, in words, and the folder or file that makes it unnecessary when it has content
- [x] The plan says whether the download is needed. It isn't when that content is there, or when the tool is in `SkipSetup`
- [x] **A script asks before it downloads,** through one function of DotForge's. While tools are adopted, that function stops the script, which is then backed out like any failure. So it holds when something
  disappears between the plan and the run
- [x] Television's script looks at the same place first, and starts nothing when the channels are there. The guide shows this as the pattern to follow
- [x] **A test that goes through every setup script:** each program one starts is in a list in the test, with "only works on this PC" or "downloads". A program that isn't in the list fails the test, and so does a
  download without `setup.downloads`, or one that doesn't ask first
- [x] The guide says what a setup may do: use what is on the PC and start the tool itself. Whatever it downloads is declared
- [x] Test: no channels, channels, an empty channels folder, `SkipSetup`, a download that fails, and channels that are deleted after the plan
- [x] Rebuild the registry and commit

**Later tasks use:** the plan's `Download`: what would be downloaded, and empty when nothing is.

## Task 5: `Initialize-DFTool`, as a preview

**You'll notice:** `Get-DFToolStatus -Installed -Unmanaged | Initialize-DFTool -WhatIf` shows what adopting your tools would change. Without `-WhatIf` the command says that it isn't finished, until task 6.

**Files:** new `Public/Initialize-DFTool.ps1`, `Setup/Invoke-DFInitializeCommand.ps1`, `Setup/DFInitializeRun.ps1`; `Setup/Write-DFToolSetupPlan.ps1`, `Setup/DFSetupUndo.ps1`, `Setup/DFToolInventory.ps1`, `DotForge.psd1`.
**Tests:** new `Initialize-DFTool`; `Install-DFTool.Setup`, `DFSetupUndo`.

- [x] **What can be piped in, settled first (E15):** names, and objects that stand for a tool. A file, a folder, a process or a command isn't bound by its `Name`: the command stops before it does anything, and says what
  it takes. Each row of E15's table is a test
- [x] **Names, a group and piped tools** all end in one list. It's worked on once, when the last one is in. `-Requested` is the other way, and can't be combined with names
- [x] An empty list does nothing and says so. Test 1 from "Watch for these"
- [x] Only the name is taken from an object. Test with a status object whose `Installed`, `Path` and `Source` were changed
- [x] **`-Requested`** takes what `Get-DFNextShell` says a new shell asks for
- [x] **What is here** comes from `Get-DFToolInventory`. Installed and unknown each go their own way, with the command or advice from E9's table. Task 1 says which tools that this shell can't find go on
- [x] No manager is loaded in this shell to look for a program, as `Install-DFTool` does. Test that `Enable-DFToolNeed` isn't called
- [x] **The plan** is made by the code `Install-DFTool` uses: existing data and `-Existing`, `SkipSetup`, `DesktopConfig`, what each tool needs (task 3), downloads (task 4), and checks such as fnm's. For a check it names
  the command, and never offers to install
- [x] Test each row of the table in E3 for this command. A needed tool that isn't installed holds back those that need it, and the line names `Install-DFTool`
- [x] A tool you skipped earlier stays skipped, for every way of selecting it, and with `-UseDefaults` and `-Confirm:$false`. `-Existing` changes that, and so does a config that now says something else (E13)
- [x] **Earlier runs that were cut off** are looked at first. When putting one back takes a package manager, the command stops there, for the preview too. It says which tool, and names `Install-DFTool <tool>`
- [x] **The preview,** as in the spec: a line for every tool, the counts for more than one, and the two closing sentences. `Install-DFTool` uses the same lines: "No configuration changes needed: hexyl", also with `-WhatIf`
- [x] A mistake in the config stops it, in the words `Install-DFTool` uses
- [x] `-WhatIf` changes no file, no variable and not the record. An older record isn't taken over either
- [x] With `-PassThru`, one object for each tool, with the new results `Adopted`, `Missing`, `Unknown` and `NeedsDownload`
- [x] Try it on this PC, from the worktree: all 34 tools with `-WhatIf`. Compare the counts with the spec, and check that nothing changed
- [x] Complete help, the reference, and commit

**Later tasks use:** the run object, in the shape `Invoke-DFInstallRun` takes, with nothing to install.

## Task 6: adopting for real

**You'll notice:** the command works, and the shell you're in stays as it was.

**Files:** `Setup/Invoke-DFInitializeCommand.ps1`, `Setup/DFInitializeRun.ps1`, new `Setup/DFShellState.ps1`; `Setup/DFSetupRecord.ps1`, `Private/DFToolSetupState.ps1`, `Private/Invoke-DFManagerCommand.ps1`, `Setup/DFSetupCommandSwitch.ps1`, `Private/DFToolService.ps1`, `Setup/DFSetupUndo.ps1`.
**Tests:** `Initialize-DFTool`, `DFSetupRecord`, `Sync-DFTool`, `ToolsDecide`, new `DFShellState`.

- [x] **One question** for the whole list, and none with `-UseDefaults` or `-Confirm:$false`, as with `Install-DFTool`
- [x] **After your yes, each program is looked at again:** same path, date and size as in the plan. One that is gone or changed is left alone, with those that need it. The others go on
- [x] **Running a program as administrator and running a package manager become two things.** Coreutils' commands and Windows services use the first, and `Invoke-DFManagerCommand` uses it too. Nothing else changes for them
- [x] **It can't install, even by mistake.** The run is marked, and `Invoke-DFManagerCommand`, the only place a manager is started, refuses every call while it lasts. Test it with a step that tries, with one that is backed out, and with test 2 from
  "Watch for these". Coreutils with a choice in `Commands` still works
- [x] **The shell is put back:** variables, `PATH`, the folder and preferences, in one place that runs on every way out. Test success, your no, a failing step, an unexpected error, Ctrl+C, and a pipeline that stops early.
  Test 4 and 5 from "Watch for these"
- [x] **What is new on the PC counts at once.** What DotForge remembers about the PC is looked up again. Test the status and `Register-DFTool` right after, in the same shell
- [x] Nothing is loaded: the aliases, functions, roles, and the list of loaded tools are the same before and after
- [x] **The reason in the record** is `config` for a tool in `Tools`, `dependency` for one that only came along, and `adopted` for the others. `adopted` is only written for a tool that wasn't managed, or that was there as a
  `dependency`. It never replaces `manual` or `config`, and `config` never replaces it
- [x] A tool that is managed and complete isn't touched: the record is the same file as before. Test it with a tool DotForge installed, and that `Sync-DFTool -Prune` offers the same as before
- [x] `source` and `program` are never written. Test that `Sync-DFTool -Prune` offers none of these tools, also after one was in `Tools` for a while
- [x] A skip is recorded as `Install-DFTool` does, and so is a tool that still needs something: fnm without Node is set up and "needs action", and the line names the command that installs Node
- [x] An earlier setup that was cut off is put back first, when that takes no package manager. Test 3 from "Watch for these"
- [x] **The last lines** say what a new shell does with these tools, by asking `Get-DFNextShell` after the run. They name the place your settings came from: the file, or `Start-DFSession -Config`. Test with `+manual`, `+managed`, a name, a
  group, an exclusion, and no config at all
- [x] "Adopted" is for a tool that wasn't managed. One that was, and got what was missing, is "already managed. Its setup was completed"
- [x] Test: the same tools by position, with `-Name`, and piped in two ways give the same files and the same record
- [x] Try it on this PC in an isolated folder, with peco, hexyl and PSFzf. Then the same again: "already managed"
- [x] Commit

## Task 7: programs that came from a package manager

**You'll notice:** nothing on this PC. Elsewhere, a program you installed with cargo is found by new shells once it's adopted.

**Files:** the records of the managers that have `foundAfterLoad`; `Shared/Test-DFToolSchema.ps1`, `Shared/Import-DFToolDb.ps1`, `Setup/DFSetupRecord.ps1`, `Setup/DFInitializeRun.ps1`.
**Tests:** `Initialize-DFTool`, `DFSetupRecord`, `ToolsDecide`, `Installs.Schema`.

- [x] **A new field in a manager's `installs`:** the folders it puts programs in, as task 1 found them. They follow the manager's own folder settings, which another tool's record may hold (`CARGO_HOME` is rustup's)
- [x] A manager fits when the real file, after launchers and links, lies in one of these folders, and the tool's record says that it can install the tool. Paths are compared in DotForge's one form
- [x] One that fits is noted in `needs`. With two, none is, and the plan says so. `source` stays empty
- [x] The manager joins the plan when it isn't set up, with what it needs in turn: "cargo, needed by sd" and "rustup, needed by cargo"
- [x] An excluded, skipped or undecided manager doesn't hold the tool back. The plan says that new shells may not find it
- [x] `Install-DFTool` notes the same for a tool that is here already, also with `-Redo`. A note from a real installation is never replaced by a guess
- [x] Test: `sd` with cargo in each state; node and an npm program in one folder; a link that leaves the folder; a folder written in another way
- [x] Try it: the preview for `sd` on this PC names cargo and rustup, and says that both are set up
- [x] Rebuild the registry and commit

## Task 8: every message names the simplest command

**You'll notice:** the notice in a new shell, the status and the guide lead you to `Initialize-DFTool`.

**Files:** new `Shared/Get-DFNextCommand.ps1`; `Private/Invoke-DFSessionActivation.ps1`, `Setup/DFToolStatusView.ps1`, `Setup/DFNextShell.ps1`, `Private/DFToolSetupState.ps1`, `Private/Get-DFToolSetupState.ps1`, `Public/Start-DFSession.ps1`; the help of both commands, `Sync-DFTool` and
`Get-DFToolStatus`; the guide, `README.md`, `examples/`, `docs/glossary.md`, `CHANGELOG.md`.
**Tests:** `Get-DFToolStatus`, `Activation.Record`, `Install-DFTool.Setup`, new `Get-DFNextCommand`; the documentation tests.

- [x] **E4's table in one function.** It gets a situation and the tools, and returns the command. The notice, the status and the summaries all use it
- [x] The notice in a new shell, in the spec's form, with the preview first. Missing tools stay a message of their own
- [x] The status says "can be adopted", and with one tool also the command. A tool that needs no setup keeps its own line: it only has to be in `Tools`. Television gets the install command, and a tool that is managed
  and not loaded gets `Register-DFTool` and `Tools`
- [x] Go through task 1's list. A test looks for messages that still name `Install-DFTool` for a tool that is here and only needs setting up
- [x] **Getting started** opens with what DotForge is for, in the spec's words: install new tools, or adopt the ones you have. Then it leads with what you have: look, preview, adopt, add to `Tools`. Release is only named as coming. The pages on configuration, troubleshooting, changing over and safety follow. Every example runs in the documentation tests or is marked
- [x] The guide says in one table which command is for which wish, as at the top of the spec
- [x] "Adopt" and "set up" are used as E14 says, in every message, help text and page. `+manual` and `+managed` are explained in plain words
- [x] Measure a new shell with four tools that aren't set up: no difference from task 1
- [x] Update T-112 in `TODO.md` (only letting go of a tool is left), and commit

## Task 9: review, trial, merge

- [x] The full suite, and the project's checks
- [x] **An independent review** by a separate agent that gets the spec, the guideline and the code, and not this plan's reasoning. Ask it for three things: a way to make the command install, download or uninstall
  something; a way to get two results for the same tools; and a message that needs knowledge of how DotForge works. Correct what it finds, with a test that fails on the code from before
- [x] **The trial in the virtual machine:** a PC with tools from scoop, winget and cargo, and no DotForge record. Follow only the new getting-started page:
  - [x] Look, preview, adopt everything in one go, and compare each file, the variables and `PATH` before and after
  - [x] Open new shells with an empty `Tools`, names, `+managed`, and `+manual`. Compare with what the last lines said
  - [x] Television without a network; PSFzf with fzf; fnm without Node; `sd` from cargo; Python as Windows brings it; `tldr` from nobody knows where
  - [x] Close the window in the middle of a setup, then run it again. Do the same in the middle of a real installation, and see that it stops
  - [x] Remove a program between the preview and the real run
- [x] On this PC: the same tools load as before, in the same time. `-WhatIf` for the 34 tools shows what the spec shows
- [x] Write the results below, and correct the spec where the code ended up different
- [x] The full suite on the last commit, merge into `main`, push, wait for CI, and remove the worktree
- [x] The public page of the spec links to this plan in the repository
- [x] Ask whether to install the new development build on this PC. It isn't installed without a yes

## What was checked

While writing this plan (2027-01-01, read-only):

- **How names come in:** piped names, status objects and other objects with a `Name` all bind to one parameter, one at a time, so one plan for all has to wait for the last. An empty pipeline doesn't ask for a name.
- **Ctrl+C:** code in `finally` runs when a command is cancelled, and when a pipeline stops early. So the shell can be put back in those cases too.
- **What changes the shell during a setup:** four places set variables (`DFInstallerVariable`, `DFSetupRedo`, `DFSetupUndo`, and `Invoke-DFToolSetupPlan`), and two add a folder to `PATH` (both in `DFSetupProgramFolder`).
  The setup scripts themselves do neither.
- **The reason in the record** is read in nine places, in `Private/DFSharedPackage.ps1`, `Private/DFToolSetupState.ps1`, `Private/Get-DFToolDependent.ps1`, `Setup/DFInstallRun.ps1`, `Setup/DFSetupRecord.ps1` and `Setup/DFSetupSync.ps1`.
- **A failed tool that others need:** `Invoke-DFInstallRun` tells the tools it installs, and not the ones that were here already. Task 3 corrects that.
- **Today's wording** is in 31 places in tests, the guide and the changelog.
- **Television** has no channels on this PC, so it's the one tool of the 34 that needs its download.

Task 1 (2027-01-01). Real setups ran in an isolated home folder, with its own record, git settings and desktop settings. The comparison was tested first with a variable and a `PATH` folder that did change.

- **No decision has to change.** E1 to E15 hold.
- **A fourth reason, `adopted`:** nine places read the reason.

  | Where | What it must do with `adopted` | Today |
  | --- | --- | --- |
  | `+manual` (`DFToolSetupState`) | Not count it | right |
  | `+managed` | Count it | right: tried with a new shell |
  | Shared packages, tools that depend on another | Any reason counts | right |
  | What a new PC setup looks at (`DFInstallRun`) | Any reason counts | right |
  | `Sync-DFTool -Prune` | Never offer it: only `config` is offered | right |
  | Which reason wins (`Get-DFRequestMark`) | The order from task 6. Today it returns nothing for two times `adopted` | task 6 |
  | Completing a record (`Save-DFReadyTool`) | `dependency` becomes `adopted` when you adopt the tool | task 6 |
  | Setting a reason, and forgetting it after an uninstall | Nothing special | right |

  An older DotForge reads such a record without an error. It can turn the reason into `config` or `dependency` when that tool is part of one of its runs.
- **What a setup changes in the shell:** 20 tools and six of the nine setup scripts ran (broot, television, delta, mdv, claude-code, inshellisense; television's download was replaced). **Only the tool's own variables changed.** No alias, function, key, preference or
  folder did. `PATH` changes for a program in a folder of its own, and for one behind another tool's copy (7-Zip, uutils). Starship's script only gives a note, coreutils' only runs after DotForge installed it, and btop's copies files beside the program, which is for the virtual machine. All of it can be put back.
- **Nothing needs the tool to be loaded.** All 20 were set up in a shell without any tool. Variables have to stay until the run is over, because a later tool can use them, and are put back once at the end.
- **What DotForge remembers in a shell:**
  - About the shell, so put back: which variables it wrote, the themes in use, the notes for the end of a load, and the current run
  - About the PC, so looked up again: which programs are there, each tool's links, and the record
- **Installed, and not found by this shell.** With stand-in programs, and then a new shell:

  | Why | Does a new shell find it after the setup? |
  | --- | --- |
  | In a folder of its own that the tool's record names (7-Zip) | yes |
  | Behind another tool's copy (uutils behind Git's) | yes |
  | Its manager isn't loaded (`sd` from cargo) | only with cargo noted in `needs`. Without the note, the new shell calls it not installed. That is task 7 |
  | Its folder is in quotes on `PATH` | no. Today the new shell even says it's loaded, and can't start it. That is task 2 |
  | Any other folder that isn't on `PATH` (`claude` in `~\.local\bin`) | no |

- **Where managers put programs:**

  | Manager | Folder |
  | --- | --- |
  | cargo | `bin` in `CARGO_HOME`, which is a setting of rustup's record |
  | bun | `bin` in `BUN_INSTALL` |
  | pnpm | `PNPM_HOME`, and `bin` in it |
  | fnm | `node-versions` in `FNM_DIR`. A shell sees it through a link that has to be followed |
  | mise | `shims` and `installs` in its data folder |
  | npm | Beside `node.exe` (fnm, mise, scoop), or `%APPDATA%\npm` (Node's own installer) |

  For a manager's folder, all of these count: the variable, the folder in the record, the XDG folder, and the tool's own default. npm doesn't have to be started. With a `prefix` of your own in npm's settings, neither folder fits, and the program gets no note.
- **What the setup scripts start:** broot itself (`--set-install-state`), git, `is` (it unpacks files it brought along), and `tv update-channels`. Only the last one downloads.
- **Calls of `Invoke-DFManagerCommand` that aren't about packages:** coreutils' commands on and off, which can happen while it's adopted and while that is undone, and starting a service, which only happens after an installation. No setup downloads anything without that function,
  except television's.
- **Messages for task 8:**
  - In a new shell: the notice (`Invoke-DFSessionActivation`), "new setup steps" (`Start-DFSession`), a record that can't be read (`Get-DFToolSetupState`), `Commands` (`DFCommandChoice`, `DFCommandMeaning`) and commit signing (`DFGitRole`)
  - In the status: `Get-DFHeldTool`'s three texts, `Get-DFStatusNextLine`, `DFNextShell`
  - After a failed setup: `DFSetupReport`, `DFSetupUndo`, `DFSetupRepair`, `DFSetupProgramFolder`
  - `mux` (`DFMuxTool`), the help of `Start-DFSession`, `Register-DFTool`, `Sync-DFTool` and `Get-DFToolStatus`, and six pages of the guide
- **To compare with in task 9:** a new shell takes 2.24 to 2.46 s (the middle of seven is 2.33 s). `Install-DFTool` with `-WhatIf` prints nothing at all for hexyl and PSFzf, five files and a download for television, and a folder, two desktop settings and the missing Node for fnm.
  For a tool that is set up it says `Ready: peco`.

Task 2 (2027-01-01):

- A new shell takes 2.35 s before and after (the middle of eight, old and new in turns).
- **Python Manager's file still counts as Python,** because it can start one. Only the file that opens the Store doesn't.
- Every question about a tool now goes through its whole record (`Test-DFToolFound`), and a test holds that.

Task 3 (2027-01-01):

- **Tried with PSFzf** in an isolated home folder, with fzf on the PC and not set up. Before: "NotActive: PSFzf (installed and set up, but Blocked: requires fzf, which isn't set up)". Now fzf is set up first, "needed by PSFzf", and both load. With fzf in `ExcludeTools`, PSFzf
  isn't touched, and the reason is shown.
- **A tool with nothing to set up that waits for another** is only recorded once the other one works. It used to be recorded first.
- **`-Pending` and `Sync-DFTool` also load such a tool** in the shell you're in, because it can work from then on.
- **One shape isn't held back:** a tool to install, that needs a tool that is here, that needs a third one to install. If the middle one's setup then fails, the first is installed and reported as not loaded, with the reason. No tool in DotForge has that shape.
- "Which tools does this one need" was written out in five places. It's one function now (`Get-DFRequiredTool`).

Task 4 (2027-01-01):

- **Tried with the real `tv`** in an isolated home folder, with the download replaced. With a channel of your own, the plan shows no download, nothing is started and your file stays. Without channels, and with `-Redo`, it downloads.
- **The folder that makes a download unnecessary is one of the tool's own** (`${TELEVISION_CONFIG}/cable`), so a folder you chose yourself and data that will be linked count too.
- **The nine setup scripts start seven different commands,** and one of them downloads. The test follows the functions a script calls in its `common.ps1`.
- "Nothing may be installed or downloaded now" is one switch in DotForge's core (`Invoke-DFLocalOnly`). Task 6 uses it for package managers.

### Task 5

- **The preview works, and agrees with the spec.** All 34 tools on this PC that are installed and not managed: 30 without configuration changes, 2 with files (btop, peco), docker asks, television needs a download. It took
  0.8 seconds. The record, the config folders, your user variables and the shell were the same before and after.
- **Two things came out while building it.** `Select-Object -First 1` puts a name of its own in front of an object's type, so a piped group of tools first got through: all type names are looked at now. And a tool that
  is held back didn't say who needed it. That line is better in `Install-DFTool` too.
- **The inventory's reason became a field** (`Because`, and `By` for the package managers), next to the sentence. The advice for a tool that isn't certain depends on it, and code shouldn't read sentences.
- **What is decided by the command that runs, and not by a parameter:** that a skip stands, that a download holds a tool back, and which command a message names. All three ask whether anything may be installed now.
- **With `-WhatIf -PassThru`** there are objects only for the tools that would be left alone, as with `Install-DFTool`.
- `Initialize-DFTool -Requested` found something on this PC: a new completion file for psmux that carapace doesn't have yet. It says "Already managed, with setup to complete".
- Tests: `Initialize-DFTool` 57, and 19 files around it. All passed.

### Task 6

- **Tried with peco, hexyl, PSFzf, bat, glow, ripgrep and zellij** in an isolated home folder. fzf came along, "needed by PSFzf". Only the files in the plan were made, `source` and `program` stayed empty, and the variables, modules and
  aliases of the shell were the same before and after. The second time: "3 tools already managed, with nothing to do", in 0.35 seconds.
- **Results are handed on after the shell is put back.** PowerShell runs the next command of a pipeline while this one is still working, so `Initialize-DFTool … -PassThru | ForEach-Object { Register-DFTool $_.Tool }` would have loaded tools
  into a shell that was then put back.
- **Something older came out:** after a setup that failed, a variable that wasn't set before was left there, empty. PowerShell hands `$null` to .NET as an empty text. It's gone now, for `Install-DFTool` too.
- **The last lines name your other tools when a new `Tools` line would lose them.** Without a `Tools` line, DotForge loads what you installed by name. A line with only the new tool would have ended that, so the advice is
  `Tools = @('+manual', 'hexyl')`.
- **With nothing to change there's no plan,** only what the report says.
- **A program that changed between the plan and your yes** is left alone: "its program was changed after the plan was made: run the command again". So are those that need it.
- **After a failed setup** the advice is the command you ran: "then run: Initialize-DFTool btop".
- Running a program as administrator is `Invoke-DFNativeCommand` now. Only package managers, Windows services and coreutils' command switch may use it, and a test holds that.
- Tests: `Initialize-DFTool.Run` 64, `DFShellState` 5, and 24 files around them. All passed.

### Task 7

- **The field is `putsIn`,** required for every manager with `foundAfterLoad` (a test holds that). The lookup is in `Setup/DFProgramManager.ps1`. A folder that follows a setting counts in every form it can have: the variable, the folder in the
  record, the XDG folder and the tool's own default.
- **On this PC** the preview for `sd` says "sd is in cargo's folder, so a new shell that loads it also loads cargo and rustup", and changes nothing. Of the tools set up earlier, inshellisense (npm), mdv (cargo) and node (fnm) would get the note
  the next time they're set up.
- **Tried in three isolated home folders,** each with a new shell afterwards whose `PATH` lacks the folder: `sd` in DotForge's cargo folder, `sd` in `~/.cargo`, and node in a shell whose profile runs `fnm env`. In all three the new shell didn't find
  the program before loading, and found it after. With `~/.cargo`, rustup first asked about the existing data, as it should; once that was decided, `sd` worked without adopting it again.
- **What it can't solve:** when `rustup.exe` is only in cargo's folder, and that folder is on `PATH` in one shell only, a new shell can't find rustup, and so not `sd` either. rustup's installer puts the folder on `PATH`, unless it's told not to. A
  program that DotForge installed has the same limit.
- **Two mistakes from task 6 came out.** After the first adoption on a fresh PC, every new shell said that there are new setup steps: `Initialize-DFTool` now records the setup version there, as `Install-DFTool` does. And the commands for a decision
  about existing data were printed on one line.
- Tests: `Initialize-DFTool.Manager` 23 (new), `Initialize-DFTool.Run` 67, and 16 files around them. All passed.

### Task 8

- **`Get-DFNextCommand` is in `Shared/`,** not in `Private/`: the texts about desktop settings there use it too. A test reads the texts of all modules for a hand-written `Install-DFTool`, with a short list of the right ones and why.
- **One case keeps `Install-DFTool -Pending`:** new setup steps after an update of DotForge. Only that goes through every managed tool.
- **The examples in the guide found a mistake that the tests had missed:** `Get-DFToolStatus` loads only some of the setup files, and one it needed wasn't among them. A test now reads the code: whoever loads only some of them names every file those use.
- **Following a message found another:** a managed tool whose folder isn't on `PATH` (7-Zip from winget) was told to run a command that then said "nothing to do". `Initialize-DFTool` now notes the folder, and the plan says so.
- **Shorter than in the status design:** "DotForge has no record of installing it" is left out for a tool that isn't managed and not loaded. The line before it says what you can do with it.
- **Getting started** opens with the text above and a table of wishes and commands. All 177 examples in the documentation run.
- **On this PC:** 34 tools aren't managed: 16 "can be adopted", 17 "no setup needed", and television names the install command.
- **Startup,** 7 rounds in turns with `main`: 2.39 s and 2.38 s with the config of this PC, 0.68 s and 0.67 s with four tools that aren't set up. No difference.

### Task 9

The machine had Windows 11, PowerShell 7, 7-Zip and rustup from winget, 11 tools from scoop, `sd` from cargo, PSFzf from the Gallery, a `tldr.exe` from nowhere, a config of its own for bat and for glow, and no DotForge record.

- **Looking and previewing changed no file.** Adopting everything in one go: 17 adopted, four need a decision (bat, fnm, glow, rustup), television needs its download, and cargo waits on rustup. Besides DotForge's own record, only the files and folders in the plan were written, and the shell stayed as it was.
- **New shells did what the last lines said:** without a config or with an empty `Tools` nothing loads, `+manual` loads none of the adopted tools, `+managed` loads all of them, and with names the ones that are set up load. fnm and rustup, which still need a decision, are named with the command for it.
- **Without a network** television says at once that it needs a download. The command it names then fails, and puts its six files back. Windows' empty `python.exe` isn't Python, and nobody guesses whose `tldr.exe` it is.
- **Cut off in the middle of a setup:** a new shell says so, and the next run puts it back first. The half-written file is kept under another name. **In the middle of an installation:** adopting puts it back and never uninstalls the program. If the package manager hadn't finished, it names `Install-DFTool`, which finishes it. If it had, the tool is adopted like one you installed.
- **A program removed between the preview and the run** is reported as not installed, and the others go on.
- **Three things were wrong, and are corrected:**
  - Without Windows' Developer Mode a single file can't be linked. The plan listed the link on every run, and every run said that the setup was completed. Now it isn't a step until it can be done: the tool uses your file where it is, and a second run has nothing to do.
  - A tool nobody decided about said "choose with -Existing", without a command. It now names one.
  - For a `tldr.exe` that could be another tool's, the status named `Initialize-DFTool`, which refuses to guess. It now names `Install-DFTool`, as the plan does.
- **Getting started** still said that existing rustup toolchains get lost. That hasn't been so since DotForge links existing data.
- **On this PC:** the same 59 tools load in the same order as with `main`. The preview of the 34 tools shows what the spec shows, and the record didn't change.

**The independent review** found no way to make the command install, download or remove anything, no difference between the ways of naming the same tools except the last one in this list, and a shell that was the same before and after with 15 real tools. It brought 17 findings. All were right, and each is corrected with a test that failed before:

- **Cut off between two tools,** a finished tool could stay without the package manager it needs, or without a note of who asked for it. Both are now written together with "ready". `Install-DFTool` had the same gap.
- **`-Confirm`** asked about every file. It now asks the one question, also with `-UseDefaults`, and changes nothing when nobody can answer. `Install-DFTool` and `Sync-DFTool` too.
- **The notice in a new shell** named `Initialize-DFTool` for tools whose setup needs a download. They get a line of their own. A tool in `SkipSetup` downloads nothing, and no longer counts as one that does.
- **Managed tools were treated like new ones:** one whose program could also be another tool's "wasn't adopted", and so did one with an open question or a failed new step. They're still managed, and the messages say so. Leaving one alone now says that new shells won't load it any more.
- **Coreutils' plan** announced a change that only happens when DotForge installs it in the same run. Tool records can now say that (`installChanges`).
- **A first run that only left tools alone** led to a notice about "new setup steps" later.
- **A Python behind Windows' empty `python.exe`** wasn't adopted, although new shells load it.
- **PSFzf with an fzf that isn't set up** was "no setup needed: add it to Tools". It "can be adopted".
- **Texts:** "all of these tools" when some weren't adopted; "Its setup was completed, and will load"; `-Requested` with nothing to ask for didn't say why; `-Existing` with a list warned about every tool without data, and its summary left out `KeepXdg`.
- **Setup scripts could leave functions or aliases in the shell.** None does. It's a rule now, in the guide and in a test.
- **Objects as an argument** (`Initialize-DFTool (Get-DFToolStatus bat)`) were refused, and piped they worked. Both work.

Left as it is: for a program that two tools could have, the notice in a new shell still names `Initialize-DFTool`, which then explains and names `Install-DFTool`. Finding that out earlier would cost every start time. For the backlog: television's own channel folder (T-116).

**Three of the four trials were repeated with the corrected code** (everything in one go, new shells, cut off). They differ only where a correction shows: PSFzf and cargo "can be adopted", and the notice names `Install-DFTool television` in its own line.

**Merged and pushed** as `26bf7b9`: 6,541 tests passed, 6 were skipped, and GitHub's checks passed.
