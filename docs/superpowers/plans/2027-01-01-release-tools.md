# Releasing tools: plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to work through the tasks in order.
> Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** `Reset-DFTool` ends DotForge's management of a tool. The program and your files stay, you're told how to keep using your settings, and the tool stays released until you adopt it again.

**How:** first DotForge learns to remember a release and to respect it everywhere. Then the plan is built: what can be undone, what stays and why. The command shows it before it can do anything. Undoing comes last, and puts itself back when a step
fails.

**Built with:** PowerShell 7.2+, Pester 6.

**Spec:** [Releasing tools](../specs/2027-01-01-release-tools-design.md). Read it first: the decisions (R1 to R18), the tables and the tests are there, not here. The rule for undoing, and what belongs to a tool or an installation, are in
[The tool lifecycle](../../tool-lifecycle.md). The words are in the [glossary](../../glossary.md).

**Comes after:** [the corrections](2027-01-01-install-notes.md), merged. This plan uses their notes about who made a change.

## The tasks

| Task | What you get | Decisions | What changes for you |
| --- | --- | --- | --- |
| 1 | The assumptions are checked | | nothing |
| 2 | DotForge remembers a release, and a new shell respects it | R2, R11 | nothing yet |
| 3 | Nothing brings a released tool back by itself | R2, R12 | nothing yet |
| 4 | What can be undone, and what stays | R4, R9, R14 | nothing yet |
| 5 | How each program finds your settings afterwards | R1 | nothing yet |
| 6 | `Reset-DFTool`, as a preview only | R3, R8, R10, R13 | **you can look at what it would do** |
| 7 | It really releases, and puts itself back when a step fails | R6, R7, R13 | **the command works** |
| 8 | Messages, guide and glossary | R2, R3 | "Undo everything" in the guide |
| 9 | Review, trial, merge | | nothing new |

Built in a worktree, `../DotForge-release`, and merged once, after task 9. Tasks 4 and 5 don't depend on 2 and 3.

## Rules for every task

- Each test is written first and seen to fail. Tests use `tests/TestSupport.ps1`, and none runs a real package manager.
- **You say what you want, and never need to know how DotForge keeps track** (`CLAUDE.md`, "Design Around User Intent"). No message talks about the record or its marks.
- **The same tools give the same result,** whichever way they come in. Nothing may ask how a name was passed.
- **DotForge undoes only what it knows it made.** Not known is never a yes, and a test that needs "made" says so in its own setup.
- **Nothing looks inside a folder** to plan or carry out a release. Whether something is there is enough. This holds for trying things out on this PC too.
- No tool or manager name in core code (`Private/`, `Public/`, `Shared/`, `Setup/`).
- **A new shell does nothing more than now.** Only task 2 touches code that runs then, and it measures it.
- After a change in `Tools/*.json` or a setup script: rebuild the registry. In `Shared/`, `Private/` or `Public/`: the bundle. In help text: the reference.
- On this PC nothing is released. Real releases only in an isolated folder, and with git's settings and the registry redirected as the tests do. Everything else in the virtual machine.

## Watch for these

The spec doesn't mention them, and they could easily go wrong. Each has its test in the task named.

1. **Your profile sets the variable already, before or after DotForge starts.** Then you get no line, and a second one isn't suggested. (Task 5)
2. **A path with an apostrophe, a space or a `$` in it.** The line works when it's pasted. (Task 5)
3. **Two shells at once:** one releases a tool while the other sets it up. The second leaves it alone and says why. (Task 7)
4. **A shell that was open before the release** and still has the tool loaded. A repair or an update started there doesn't bring it back. (Task 3)
5. **The program was uninstalled by you** before the release. The tool can still be released, and the plan doesn't say that the program stays. (Task 6)

## Task 1: check the assumptions

No code changes. Write the answers in "What was checked" at the end of this plan. If one is wrong, correct the spec before going on.

- [x] **Every way a tool becomes managed.** Go through each place that writes the reason, or "ready", and say what it has to do with a released tool. Compare with R2's table. Is one missing from it?
- [x] Where a new shell decides what loads, and whether "released" fits beside "skipped". What an older DotForge does with such a note
- [x] **For each kind of change:** is the note enough to undo it, and to put it back? Try each in an isolated folder, with a record from the code before the corrections, and one from after
- [x] Does any program keep a path through one of DotForge's links, so that removing the link breaks it? Look at what uv's tools and Bitwarden store, without opening anything secret
- [x] **The line for each tool that needs one, and the command for the Windows account:** does the program find its settings with only that? Try it in an isolated folder. Which programs need more than a variable, such as an argument their wrapper adds?
- [x] Which of the five programs that "may look there by themselves" really do
- [x] What undoing uses today (`Undo-DFSetupStep`, `Undo-DFGitRole`, the desktop settings, coreutils' commands), and which of it can start a package manager
- [x] Save, for task 9 (moved there): the time a new shell takes, and every file, git setting and variable after adopting ten tools in the virtual machine

## Task 2: remembering a release

**You'll notice:** nothing. A test writes the note, because the command doesn't exist yet.

**Files:** `Shared/DFMachineRecord.Views.ps1`, `Private/DFToolSetupState.ps1`, `Private/Invoke-DFSessionActivation.ps1`, `Setup/DFNextShell.ps1`, `Setup/DFToolStatusView.ps1`, `Public/Get-DFToolStatus.ps1`.
**Tests:** `Activation.Record`, `DFNextShell`, `Get-DFToolStatus`, `DFMachineRecord`.

- [x] The note: when, what stayed and why, and the variables with their paths. It replaces everything else DotForge noted about the tool, the claim to its installations included
- [x] A new shell loads no released tool, with or without something to set up, and says it in one line for all of them. Nothing is said when your config doesn't ask for it
- [x] `+managed` and `+manual` don't include it
- [x] The status has the three separate answers, the date, and the two things you can do, as in R2. It names the group, or the line in `Tools`
- [x] `-Released` lists them. `-Unmanaged` still means exactly "not managed", and has them too. Test it against every tool's `Managed` (R12)
- [x] `-Adoptable`: installed, not managed or waiting for adoption, and neither released nor skipped. Each state is a test (R12)
- [x] `Register-DFTool` loads one for this shell when it needs no setup, and changes no note
- [x] Measure a new shell with four released tools: no difference from task 1
- [x] Commit

**Later tasks use:** one function that says whether a tool is released, one that writes the note, and one that ends it.

## Task 3: nothing brings it back by itself

**You'll notice:** nothing yet.

**Files:** `Setup/DFInstallRun.ps1`, `Setup/DFInitializeRun.ps1`, `Setup/DFSetupSync.ps1`, `Setup/DFSetupRecord.ps1`, `Private/DFOutsideUpdate.ps1`, `Public/Update-DFTool.ps1`, `Private/DFGitRole.ps1`, `Public/Remove-DFTool.ps1`.
**Tests:** `Sync-DFTool`, `Initialize-DFTool`, `Install-DFTool`, `Remove-DFTool`, `ToolsDecide`, the tests of repairs and roles.

- [x] Each row of R2's table is a test, written first
- [x] **A group, `-Requested` and `Sync-DFTool`** leave it, in the plan too, and name it once
- [x] **A name** adopts or installs it again after your yes, however it's passed. Released tools have a part of their own in the plan, and the question counts them
- [x] **With `-Confirm:$false`** it stays released, typed or piped, and the result says so. The other tools go on
- [x] **A tool that another one offers** (fnm offers Node) isn't offered
- [x] **A tool that needs a released one** waits, and the line names both. One whose package manager has to load first is adopted, as E11 says for a manager that can't come along, and the line names both too
- [x] **The note ends only when the tool is ready.** Backing out marks a tool "not set up" today, and uninstalling clears its state: both have to keep the release. Test a setup that fails, your answer to leave its existing data alone, your no, a run that is cut off, and a download that isn't possible
- [x] The claim to an installation doesn't come back. Test: installed by DotForge, released, adopted, taken out of `Tools`, and `-Prune`
- [x] One place refuses to make a released tool managed unless it was named. So a new command can't forget to ask
- [x] Uninstalling a released tool works, and it stays released
- [x] Test 4 from "Watch for these"
- [x] Commit

## Task 4: what can be undone

**You'll notice:** nothing yet.

**Files:** new `Setup/DFReleasePlan.ps1`, and the first part of `Setup/DFReleaseAccess.ps1` (is a place there?); the records of btop, delta and gnupg.
**Tests:** new `DFReleasePlan`.

- [x] **The rule from the lifecycle page in one function.** It gets the facts about one change and answers: undo, or stay with a reason. Each row is a test, for each kind of change
- [x] The facts come from the notes and from looking at the thing itself: the link's target, the file's hash, the setting's value
- [x] Each change is marked as the tool's, the installation's, or both, as in the lifecycle page's table. Nothing uses it yet. A test goes through every kind, and fails for a new one without a mark
- [x] **Still needed (R14):** another managed tool's notes or record, a git line that stays, a variable that leads to your data. When another managed tool needs it, the note goes to that tool, with who made it unchanged
- [x] A link to a folder stays, whoever made it (R15), and only a link to a file can go
- [x] What always stays is listed with its reason: default config files, copies that were renamed, what setup scripts did, and the service
- [x] Older notes: every kind, with the command to remove it yourself when there is one
- [x] **A setting of yours that uses one of DotForge's files (R17):** it stays. Found while building this task
- [x] Commit

**Later tasks use:** for each tool a list of changes, each with what it is, whose it is, undo or stay, and the reason.

## Task 5: how programs find your settings afterwards

**You'll notice:** nothing yet.

**Files:** new `Setup/DFReleaseAccess.ps1`; tool records where task 1 found that a variable isn't enough.
**Tests:** new `DFReleaseAccess`.

- [x] For each tool: its variables, the real path on this PC, and whether the program finds it without DotForge. Custom XDG folders, a folder chosen with `Get-DFToolLocation`, and a link each have a test
- [x] No line when the variable is saved in the Windows account or for the whole PC, when it came from outside DotForge, when it only leads to a cache, when nothing is there, or when the program looks there by itself
- [x] The desktop settings that stay are in the plan, with the command that removes them
- [x] **Whether a place is there has three answers:** yes, no, and can't be reached. Only a certain no lets a setting go. Test without access, with a drive that isn't there, and with a network name that doesn't answer, and measure how long that one takes
- [x] A program that only this shell finds, through a folder DotForge puts on `PATH`: the plan names the folder
- [x] **The other ways (R16):** the XDG variable, an argument and a PowerShell command. The record says which, and a test fails for a record that names such a file and doesn't say. Programs are only tried with a folder of their own: zoxide ignores a redirected one
- [x] The line and the command are made in one place, and a test runs both in a fresh PowerShell. Tests 1 and 2 from "Watch for these"
- [x] A test makes a folder that can't be read, for a made-up tool and for GnuPG's record, and plans a release. Nothing tries to open it
- [x] Commit

## Task 6: `Reset-DFTool`, as a preview

**You'll notice:** `Reset-DFTool +managed -WhatIf` shows what leaving DotForge would change. Without `-WhatIf` it says that it isn't finished, until task 7.

**Files:** new `Public/Reset-DFTool.ps1`, `Setup/Invoke-DFReleaseCommand.ps1`, `Setup/DFReleaseReport.ps1`; `DotForge.psd1`.
**Tests:** new `Reset-DFTool`.

- [x] Names, groups and piped tools end in one list, by the same code as `Initialize-DFTool`. What can be piped in is the same
- [x] An empty list, no name at all, the same tool twice, an unknown name, a tool that isn't managed, one that is skipped, and one that only loads because it needs no setup
- [x] **Tools that need each other (R10):** every managed tool on the PC counts, directly and through others, and with what its installation needs. Named together they go in the right order
- [x] The plan as in the spec: every tool has a line, then the block with instructions, what your config still asks for, and the closing sentences. What changes at once for other programs is said when there is such a thing
- [x] An earlier run that was cut off is looked at first. When finishing it can take a package manager, that tool isn't released, and the line names the command
- [x] `-WhatIf` changes no file, variable, git setting or note, and saves no page. It does say where the page would be
- [x] Test 5 from "Watch for these"
- [x] Try it on this PC from the worktree: all 57 tools, with `-WhatIf`. Compare with the spec's table, and check that nothing changed
- [x] Complete help, the reference, and commit

## Task 7: releasing for real

**You'll notice:** the command works.

**Files:** `Setup/Invoke-DFReleaseCommand.ps1`, new `Setup/DFReleaseRun.ps1`, `Setup/DFSetupUndo.ps1`, `Private/Invoke-DFManagerCommand.ps1`.
**Tests:** `Reset-DFTool`, `DFSetupUndo`.

- [x] One question for the whole list. None with `-Confirm:$false`. Nobody to answer: nothing changes
- [x] **It can't install or uninstall, even by mistake.** The same refusal as for adopting holds while it runs
- [x] **Before each change, it's noted how to put it back,** with the code that setting up uses. Just before, the thing is looked at again: changed since the plan means that it stays
- [x] **What is put back is DotForge's again.** A link that was removed and made again has a new date, and counts as somebody else's today. That is wrong for `-Redo` too, so correct it there
- [x] **A step that fails** puts that tool back, and it stays managed. The tools it needs stay managed too, and the others go on. Test a failure at every step, for every kind of change
- [x] **Putting back fails too:** it says what is missing, doesn't call the tool restored, and the tool doesn't load. Both commands it names finish it. Test each
- [x] A release that is cut off at any step is put back by each of the four commands in R6
- [x] The note is written in the same moment the tool stops being managed
- [x] Nothing in this shell changes: variables, aliases, functions, keys, roles, and the list of loaded tools
- [x] **The result:** what was released, the instructions, and the page with its six parts (R13). Test that the page reads well as Markdown, that its profile block works in a fresh PowerShell, that it never replaces a file, and that nothing from inside a file gets
  into it. When it can't be saved, the release counts, and the instructions are on the screen and in the status
- [x] **Something shared goes last,** when every tool that needs it has really been released. Test two tools with one file: both work, either one fails, and putting back (R14)
- [x] `-PassThru`, with the results in R8
- [x] Test 3 from "Watch for these"
- [x] Try it in an isolated folder: adopt bat, delta, btop and PSFzf, release them, and compare with before. Then the same with notes from before the corrections
- [x] Commit

## Task 8: messages, guide and glossary

**You'll notice:** the guide says how to let go of a tool, and how to leave DotForge.

**Files:** the guide's pages on getting started, safety, configuration and troubleshooting; `README.md`, `examples/`, `docs/glossary.md`, `docs/tool-lifecycle.md`, `CHANGELOG.md`, `CLAUDE.md`, `TODO.md`; `Shared/Get-DFNextCommand.ps1`.
**Tests:** the documentation tests, `Get-DFNextCommand`.

- [x] "Release" and "adopt" in every message and help text. The help says early that the program, your settings and your data stay
- [x] "Undo everything" starts with `Reset-DFTool +managed`, then the page with the instructions, then the rest
- [x] A table with what you want and what to type: stop loading, release, uninstall
- [x] The configuration page says that a release holds against `Tools`, which narrows what piece 1 said. `CLAUDE.md` too
- [x] The glossary's "not built yet" goes for release, and **Released** is one of the states
- [x] The guide, `README.md`, `examples/`, the help and the messages show `Get-DFToolStatus -Adoptable` where they now have `-Installed -Unmanaged` for adopting
- [x] T-112 leaves `TODO.md`. Pieces 5 to 7 get an item each, which points to the lifecycle page
- [x] Commit (`Closes T-112`)

## Task 9: review, trial, merge

- [x] The full suite, and the project's checks
- [x] **An independent review** by a separate agent that gets the spec, the lifecycle page, the guideline and the code, and not this plan's reasoning. Ask it for four things: a way to lose or change something that is yours; a way for a released tool to
  come back without being named; a program that loses your settings without a word about it; and a message that needs knowledge of how DotForge works. Correct what it finds, with a test that fails on the code from before
- [x] **The trial in the virtual machine:**
  - [x] Adopt ten tools on a PC that had its own settings, release them, and compare every file, git setting and variable with before
  - [x] The same with tools DotForge installed, and with one from each kind of change
  - [x] Leave DotForge: release everything, follow the guide to the end, uninstall the module, and start each program from PowerShell and from the Start menu. Are the settings there?
  - [x] GnuPG with a throwaway key: the key is still listed after the release
  - [x] `Sync-DFTool`, the lists from `-Adoptable` and from `-Installed`, both with and without somebody to answer, and a new shell after a release
  - [x] Close the window in the middle of a release, then open a new one
- [x] On this PC: the same tools load as before, in the same time. `Reset-DFTool +managed -WhatIf` shows what the spec shows
- [x] Write the results below, and correct the spec where the code ended up different
- [x] The full suite on the last commit, merge into `main`, push, wait for the checks, and remove the worktree
- [ ] Ask whether to install the new development build on this PC. It isn't installed without a yes

## What was checked

### Task 1, 2027-01-01

**Ways a tool becomes managed.** "Ready" is written in three places: `Set-DFEntryReady`, `Set-DFSetupProgress`, and when an earlier entry is put back. So one refusal covers every command. R2's table missed one way, which is added: a tool that another one offers.

**A new shell and an older DotForge.** "Released" fits beside "skipped", but the check has to come before the one that lets tools without a setup through. Today's version keeps such a note when it writes the record. It leaves bat alone, and loads eza.

**Undoing and putting back.** The notes are enough for each kind. Two exceptions: a link that is put back counts as somebody else's (task 7), and a link from before the corrections counts as unknown, so both links on this PC stay. Undoing a setup can start a package manager only when that setup
installed the program and was cut off. A release stops before that.

**A path through a link.** Yes: three launchers that uv made have one. This led to R15. Bitwarden's own data wasn't looked at.

**Programs without DotForge.** Tried with a made-up settings file in an isolated folder:

| Result | Programs |
| --- | --- |
| Finds it with the variable alone | bat (tested earlier), bun, curl, fzf, ripgrep, starship, uv, wget, zellij |
| Looks in `~\.config` by itself | fastfetch, gdu, micro, mise, ov, psmux (its own help says so) |
| Needs `XDG_CONFIG_HOME` | carapace, herdr, lazygit |
| Needs an argument | procs. bottom couldn't be tried without a window |
| Needs a PowerShell command | PSReadLine, for its history |
| Not tried | broot, glow, less, mdv and python: they write to your real folders, or need a window. Their documentation names the variable. glances didn't start in the isolated folder |

**A mistake of mine:** zoxide ignored the isolated folder, and my test added one entry to its list in `%LOCALAPPDATA%\zoxide`, which your shells don't use. I removed that entry, and the other 9 are as they were.

**Left for task 9:** the state of the virtual machine after adopting ten tools. It's saved there right before the release, which compares the same thing.

### Task 2, 2027-01-01

A new shell takes as long as before: 2.09 to 2.19 s without released tools, 2.01 to 2.09 s with four. The related tests pass.

### Task 3, 2027-01-01

56 new tests, in a file of their own (`tests/ReleasedTools.Tests.ps1`), and the 24 related test files pass.

- **Where the refusal is:** every write of "ready" and every start of a setup asks `Setup/DFReleaseAgain.ps1`, and throws without your yes. The yes counts for one command.
- **The question's default is no** when a released tool is in the plan. With only other tools it's still yes.
- **Different from the plan:** a tool whose package manager you released (cargo) is adopted, and the line says that new shells may not find it. Piece 3 decided the same for a manager you excluded. To install something, DotForge takes another source, or says that you released the manager.
- **A released package manager that isn't here** isn't picked to install something else either. That wasn't in R2's table.

### Task 4, 2027-01-01

89 new tests (`tests/DFReleasePlan.Tests.ps1`), with the real git and real links, and the related test files pass. Planning all tools on this PC takes 2.1 s and changes nothing: the record is the same, byte for byte.

- **Done here instead of in task 5:** whether a place is there. Windows says "not there" for something in a folder you have no access to, so a no needs proof: the drive answers, and the nearest folder above can be read. A network folder that doesn't
  answer takes 3 seconds, and is asked once a minute at most.
- **New: R17.** btop, delta and gnupg have something that a setting of yours may use.
- **Settings for signing stay together.** When you changed one of them, the others stay, because your key is no use with the settings for another kind of key.
- **A bug that was there already:** the command DotForge printed for removing delta's line from your git settings did nothing, because git read the path as a pattern. It has `--fixed-value` now, and a test runs it.
- **The advice for a variable** uses `[NullString]::Value`. With `$null`, this PowerShell leaves an empty variable behind.

### Task 5, 2027-01-01

56 new tests (`tests/DFReleaseAccess.Tests.ps1`), and the related test files pass. Each kind of line, and the command for the Windows account, ran in a fresh PowerShell, with an apostrophe, a space, a `$`, a backtick and typographic quotes in the path.

- **On this PC,** releasing everything would give 16 lines for variables and one for PSReadLine's history. With the `Path` of a new shell, no program needs a line for its folder. Working all of that out takes about 2 s, and only looks.
- **The sources of ten programs were read** to see where they look (peco, inshellisense, vivid, dust, gh, direnv, mise, chezmoi, git, nano). tmux was tried for real, with its own home folder.
- **A second copy of a program:** when PowerShell finds another copy without DotForge, no line is given, except when setup chose this copy because the other can't be used. Then the line puts the folder first.
- **Different from the plan:** the files and folders come from the record and DotForge's notes, and not from `Get-DFToolLocation`. That function answers for this shell, where a variable of yours counts first.

### Task 6, 2027-01-01

**On this PC,** `Reset-DFTool` with every tool but GnuPG, and `-WhatIf`: 56 are released, and pipx is the one that isn't managed. 16 programs need a variable and PSReadLine needs its history line, as in task 5. Everything from before the corrections stays, each with its reason. The machine record, your git settings, the Windows account, this shell and your home folder were the same afterwards.

**GnuPG was left out by name.** What stays managed is only looked up in DotForge's own notes, so its folder wasn't opened.

**It took 5.7 seconds at first.** Half of that was asking for every pair of tools whether one needs the other. Now it's worked out once, and planning all 56 takes under 3.

**XDG folders:** the first version told you to set `XDG_CONFIG_HOME` for one released tool while others stayed managed. Your shells still start DotForge then, and it sets that variable. The line now comes only when nothing stays managed.

**A tool whose program is gone** gets no line for your profile. The plan says that it isn't installed any more, and where your settings are.

**A mistake in your config doesn't keep you from leaving.** DotForge then says that it can't tell whether the config still asks for the tools.

### Task 7, 2027-01-01

79 new tests, in two files: `tests/Reset-DFTool.Run.Tests.ps1` for what you see, and `tests/Reset-DFTool.Undo.Tests.ps1` for putting back. They use the real git, links, files and a test copy of the Windows account.

**Every one of the nine kinds of change is undone, and put back when something fails.** A test makes the release fail before and after each one. Another cuts it off there, and then each of the four commands in R6 puts it back.

**The trial,** in a folder of its own with the real bat, delta, btop, fzf and PSFzf:

| Adopted with | Gone after the release | Still there |
| --- | --- | --- |
| This version | delta's line and file, btop's four themes. Your git settings are the same as before, byte for byte | fzf's settings file, which is yours from the start (R9), three empty folders, and the page |
| A version from before the corrections | nothing | the same, and delta's line and file and the themes, each with the reason and a command to undo it yourself |

With the line from the page, bat found its settings in a fresh PowerShell. Adopting all five again worked. The real settings, home folder and Windows account were the same afterwards.

**The trial showed three mistakes in the page,** corrected, with a test: a git line was shown as code in full, "It stays" was said of four files, and there was an empty line too many.

**Different from the plan:**

- **What you changed while the question was open** stays, also when the plan said it would be undone. The result says so.
- **A tool that couldn't be put back completely** counts as not set up. It doesn't load, and the status names both commands.

### Task 8, 2027-01-01

Every example in the guide was run by the documentation tests, and all links lead somewhere.

- **Three ways to stop using a tool** are in one table in Getting started: stop loading it, release it, uninstall it.
- **"Undo everything"** starts with `Reset-DFTool +managed`, then your profile, then a new shell to try your programs in, and only then uninstalls DotForge. Until that step you can go back.
- **Different from the plan:** the messages needed no new words, because tasks 2 to 7 wrote them with "release" and "adopt" already.
- Pieces 5 to 7 are T-118 to T-120 in `TODO.md`.

### Task 9, 2027-01-01

**The independent review** found seven points. All are corrected, and those in the code have tests:

| Found | Now |
| --- | --- |
| Removing the link of a tool that looks only in the XDG folder would hide your settings (lazygit, herdr) | The link stays, with that reason |
| zoxide, starship, fnm and others would stop working without a word | You get the line that starts each ([R18](../specs/2027-01-01-release-tools-design.md#r18-programs-that-dotforge-starts-in-each-shell)), and the plan says what new shells lose |
| Two messages asked you to adopt Microsoft's coreutils again after you released it | They say nothing then |
| `Get-DFToolStatus -Released` showed lines that your profile has already | They're left out |
| Ctrl+C left the run open, so another window thought it was still busy | The run always ends |
| Some texts promised something else than the code did, and the page's reason for the lines was missing | Corrected |
| The guide didn't say that a cut-off release leaves a copy of your git settings file until the next command | It does |

**The trials in the virtual machine** (each from a clean state, with programs from scoop, winget, cargo and the gallery):

| Trial | Result |
| --- | --- |
| Adopt 16 tools on a PC with its own settings, then `Reset-DFTool +managed` | Your files are the same, byte for byte, git settings included. What stayed is what the plan said: 4 links to folders, 2 default config files, folders, and the page |
| Leave DotForge: put the page's lines in the profile, uninstall the module, delete its folders | fnm, zoxide, PSFzf's keys and fzf's settings work in a new shell. Started outside PowerShell, bat and zoxide find their own |
| 10 tools, 5 of them installed by DotForge, with every kind of change | Links, files, git's line, the signing key, desktop variables, the `Path` folder and coreutils' commands: each is undone, or stays with its reason. The programs stay |
| GnuPG with a throwaway key | After the release, in a shell without DotForge, the key is listed and signs a commit |
| The lists, `Sync-DFTool` and a new shell, with and without somebody to answer | A released tool comes back only when it's named and somebody says yes. Enter is a no |
| The window closed in the middle of a release, before and after git's change | The next command puts everything back, or releases it. The git settings were the same as before |

**The trials showed four more mistakes,** corrected:

- **glow ignored your settings while it was managed.** They can't be linked without Developer Mode, and DotForge set its folder to an empty one, while the status said that it uses them. Now a file that can't be linked is used where it is, when the XDG folder holds nothing else. That's in the [spec about links](../specs/2026-10-25-link-existing-design.md).
- The plan said that PowerShell finds fnm only through DotForge. It's what you installed with fnm.
- PSFzf's line only imported the module, which doesn't bind Ctrl+R or Tab.
- A release that was cut off was called a setup.

Two older ones are in `TODO.md`: T-122 and T-123.

**On this PC,** previewed only, without GnuPG: 56 of 57 tools would be released, 17 need a line to find your settings, and 7 a line that starts them. Planning takes 3 to 4 seconds. Everything was the same afterwards. A new shell takes as long as before (1.9 to 2.1 s, on both) and loads the same 57 tools.

**Two slips during development:**

- The reviewer's first test of lazygit picked up your real `LG_CONFIG_FILE`, and made a link in a temporary folder that led to your real settings file. Only the link was deleted; your file is unchanged since 2026-10-19. Since then no test sees such a variable.
- My trial of zoxide in task 1, described there.

**Merged** as `c15d793`: 7,166 tests passed in 275 files, and so did GitHub's check.
