# What you have, and what loads: plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to work through the tasks in order.
> Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** `Get-DFToolStatus` also shows the tools you have and didn't ask for, and what a new shell will load. It only looks, and says "unknown" when it can't be sure.

**How:** two new questions, each answered in one place: "is this program here?" and "what would a new shell load?". Neither changes anything in the shell. The status command puts
their answers next to what the load decided.

**Built with:** PowerShell 7.2+, Pester 6.

**Spec:** [What you have, and what loads](../specs/2026-12-31-tool-status-design.md). Read it first: the decisions (V1 to V12) and the tables are there, not here.
The words are in the [glossary](../../glossary.md).

## The tasks

| Task | What you get | What changes for you |
| --- | --- | --- |
| 1 | The assumptions are checked | nothing |
| 2 | The record notes where a program is that DotForge installs | nothing you can see |
| 3 | "Is this program here?": yes, no or unknown | only uutils' record |
| 4 | "What would a new shell load, and why?" | nothing yet |
| 5 | The status command, with its filters and its new look | **this is the one you'll notice** |
| 6 | An independent review, documents, a real trial, merge | nothing new |

All of it is built in a worktree, `../DotForge-tool-status`, and merged once, after task 6. Tasks 3 and 4 don't depend on each other.

## Rules for every task

- Each test is written first and seen to fail. Tests use `tests/TestSupport.ps1`, and none runs a real package manager.
- No tool or manager name in core code (`Private/`, `Public/`, `Shared/`, `Setup/`).
- **Looking changes nothing.** The code of tasks 3 and 4 never loads a tool, sets a variable, changes `PATH`, starts a program, or writes a file. It doesn't change DotForge's own memory of this
  session either: not the settings, not the statuses, not the list of programs found.
- **Unknown is `$null`,** never an empty text or "no". Whoever returns it also says why.
- **A new shell does nothing new.** The new code is in `Setup/`, which is read when a command needs it. The status command reads only the files it uses.
- After a change in `Tools/*.json`: rebuild the registry. In `Shared/`, `Private/` or `Public/`: the bundle. In help text: the reference.
- Run the tests of the files you touched during a task, and the full suite in task 6.
- While the user is away: nothing on this PC's SSH, network or installed programs. Real installs only in the virtual machine `DotForge-test`.

## Watch for these

The spec doesn't mention them, and they could easily go wrong. Each has its test in the task named.

1. **`PATH` with a folder in it twice, in quotes, empty, or a link that leads nowhere.** One answer for each program, and no error. (Task 3)
2. **A tool record of the user's own,** also one that replaces a shipped record. It's in the lists like any other, and its program is looked for by its own rules. (Task 3)
3. **A tool record of the user's own with the same program as a shipped one.** From then on, that program's name belongs to two tools, and V10 holds for both. (Task 3)
4. **The status asked for twice, with a change in between.** The second answer is fresh, and no note is there twice. (Task 5)
5. **Names with other capitals, the same name twice, and an unknown one among them.** Each tool once, and one warning. (Task 5)

## Task 1: check the assumptions

No code changes. Write the answers in "What was checked" at the end of this plan. If one is wrong, correct the spec before going on.

- [x] Does today's `Get-DFToolStatus` already keep to V7's "never" list? Look at all it calls: how a missing tool would be installed, the checks, the setup notes, and the desktop notes. Anything that runs a program or writes a file is corrected in task 5
- [x] The places where DotForge installs or updates a program: is there one point before and one after where the copies can be looked at, and where the record is written anyway?
- [x] What each manager leaves behind: a launcher that can be followed (scoop, winget), one that can't (Chocolatey, bun, mise), or a folder only this shell has (fnm). How DotForge can tell each
- [x] uutils from winget, scoop and Chocolatey: where its programs end up, and that `msys-2.0.dll` is beside none of them. The same file in Git for Windows from winget and scoop, and in MSYS2. If Cygwin has another one, add it
- [x] Which tool records share a program's name today, and which share one with a program Windows or Git brings (`find`, `sort`, `curl`, `ssh-keygen`)? For the second kind, decide from what is found whether any other record needs `notBeside`
- [x] "Nothing to set up: add it to Tools": does a new shell really load each such tool here without `Install-DFTool`? Try two of them in an isolated folder
- [x] How PowerShell chooses between several looks for one kind of object, and how long reading the description of a look takes the first time
- [x] Save today's list on this PC (names, states, reasons) and the time a load and a status take, for task 6

## Task 2: what the record notes

**You'll notice:** nothing. From now on, the record knows where a program is that DotForge installs.

**Files:** new `Setup/DFProgramNote.ps1`; `Setup/DFSetupRecord.ps1`, `Private/Invoke-DFInstallPlan.ps1`, `Public/Update-DFTool.ps1`, `Private/DFToolSetupState.ps1`.
**Tests:** `DFMachineRecord`, `Install-DFTool.Setup`, `Update-DFTool`, `Remove-DFTool`.

- [x] **A new field in a tool's entry,** `program`: the full path of its file, and the file's date and size. Written when DotForge installs the program, together with `source` and `needs`
- [x] **Which file it is:** every copy of the program's name is looked at before and after. The one that is new or changed is the installation's. None or several: nothing is noted. `Get-DFProgramFile`, which takes the first on `PATH`, isn't used for this
- [x] **The real file:** a launcher is followed, and so are folder links on the way. A launcher that can't be followed isn't noted. `Resolve-DFExecutableTarget` returns the launcher itself then, so that has to be noticed
- [x] An install from another source replaces it. An update by DotForge does too when the file changed, and leaves it alone when nothing did. Removing the tool removes it
- [x] An update never writes `source`. Test with a tool that was there before DotForge, updated: no `source`, and `Sync-DFTool -Prune` doesn't offer it
- [x] Never written for a program that was there already, by no command. An install that is backed out leaves the old value
- [x] It's apart from `seen`, which every new shell reads. No new shell reads `program`, and a test says so
- [x] Test with another copy of the same name first on `PATH`: for an install, and for an update
- [x] Nothing that uninstalls or replaces reads the field, and a test says so
- [x] Test: installed from cargo, then from scoop; updated; two tools with one program name in one run; an install that fails; a tool that was there already; a module (no file to note)
- [x] Commit

**Later tasks use:** the entry's `program`, with `path` and `stamp`. The stamp is made by `Get-DFFileStamp`, as for `seen`.

## Task 3: is this program here?

**You'll notice:** `Install-DFTool uutils` no longer takes Git's program for uutils' in a shell started from Git Bash.

**Files:** new `Setup/DFToolInventory.ps1`; `Tools/uutils.json`, `Tools/script.json`, `Tools/windows.json`, `Shared/Import-DFToolDb.ps1`, `Shared/Test-DFToolSchema.ps1`.
**Tests:** new `DFToolInventory`; `DFSetupProgramFolder`, `ToolRegistry`.

- [x] **One function answers for a list of tools,** `Get-DFToolInventory`. For each: its name, `Installed`, `Available`, `Path`, and `Why` when something is unknown or worth saying. It reads each folder on `PATH` once, and finds every copy of each program
- [x] It doesn't use or change what `Test-DFToolAvailable` remembers. Test: found once, then deleted; the answer is no, and DotForge's memory is as it was
- [x] **V7's table,** one test for each row. A module is looked for in the module folders
- [x] A manager counts as searched only when it's loaded in this shell. It's asked about only when it's on this PC, or when that is unknown too
- [x] **`Available`** is yes when the first copy on `PATH` is this tool's. A copy further down that another tool's hides is installed and not available, and `Why` names the one that is found instead. Aliases and functions aren't looked at, and a test says so
- [x] **V10:** a program's name that several tools have. Only the noted file, with the same date and size, proves whose it is. Every row of V10's table is a test, and so is a launcher that was pointed at another program since
- [x] **`notBeside` for uutils,** with what task 1 found. Test it with a scoop folder that has launchers for Git's `sh.exe` and for uutils, one where a launcher can't be followed, Git's Unix folder, and each package's layout
- [x] **A mark in a tool record** for a way of installing that isn't a program you'd ask for. Set it for `script` and `windows`. Such a record never counts as sharing a program's name, so `powershell` stays certain
- [x] Test 1, 2 and 3 from "Watch for these"
- [x] Measure it with all tool records on this PC: at most 0.2 s
- [x] Rebuild the registry and commit

**Later tasks use:** `Get-DFToolInventory -Tool <records>`, which returns one object for each.

## Task 4: what would a new shell load?

**You'll notice:** nothing yet.

**Files:** new `Setup/DFNextShell.ps1`; `Private/Resolve-DFRequestedTools.ps1`, `Private/Invoke-DFSessionActivation.ps1`, `Private/DFSessionConfig.ps1`.
**Tests:** new `DFNextShell`; `Resolve-DFRequestedTools`, `DFSessionConfig`, `ToolsDecide`.

- [x] **One function answers it,** `Get-DFNextShell`: the tools a new shell asks for, all reasons for each, and the mistake when that can't be known
- [x] It reads the config file into a copy of its own, and judges it with the code a new shell uses (`Read-DFConfigFile`, `Get-DFToolsProblem`). With settings from `-Config`, it uses those
- [x] The functions that turn settings into tools (`Get-DFSessionRequest`, `Get-DFLoadName`, `Get-DFExcludedToolNames`) can be given settings. Without, they use this shell's, as now. There's no second version of any rule
- [x] **Reasons:** `Tools` first, then the groups in the order of your list, then "needed by" each tool that loads and requires it, needs it, or is finished by it. A new shell does no extra work for this
- [x] `ExcludeTools` wins: an excluded tool isn't in the answer, and has no reasons
- [x] Every row of V6's table is a test. A warning about an unknown name comes once for each time you ask
- [x] Test that the settings, the tools, the roles and the mistake this shell knows of are the same before and after, with a config that has other tools, another theme and other defaults in it
- [x] Test that it gives the same tools as `Start-DFSession` really loads in a new PowerShell process, for the configs in `ToolsDecide`
- [x] Commit

**Later tasks use:** `Get-DFNextShell`, which returns `Problem`, and `Tools`: each name with its reasons.

## Task 5: the status command

**You'll notice:** a list you can read, and an answer for every tool:

```text
PS> Get-DFToolStatus bat

Name        : bat
State       : Active
Installed   : Yes
Available   : Yes
Managed     : Yes
Enabled     : No
Loaded      : Yes
RequestedBy : Tools
Reasons     :
Roles       :
Source      :
Path        : C:\Users\you\scoop\apps\bat\current\bat.exe
Detail      : a new shell won't load it; DotForge has no record of installing it
```

**Files:** `Public/Get-DFToolStatus.ps1`, `Private/Invoke-DFSessionActivation.ps1`, new `Setup/DFToolStatusView.ps1` and `Setup/DFToolStatus.format.ps1xml`.
**Tests:** new `Get-DFToolStatus`; `New-DFToolStatus`, `Activation.Record`, `UserTools.Files`.

- [x] **The object:** today's properties, with the facts, `Reasons`, `Source` and `Path` added. It's a copy, and so are the lists in it. Test by changing the state, and by adding to `Roles`, `Reasons` and `DetailItems`
- [x] **The state `Inactive`,** for a tool this shell wasn't asked to load. Every row of V3's table is a test
- [x] **The lists (V4, V5):** without a new filter, the same tools in the same order as today. Each new filter looks at all tool records, and they narrow each other. Unknown never fits a filter
- [x] **By name:** any tool DotForge knows, in the order you gave them. An unknown one gives a warning with the closest name, found the way the config's warning finds it
- [x] **Before `Start-DFSession`:** the filters and names work. Without either, today's message, with `-Installed` added
- [x] **`Detail`:** what `Why` says; what a new shell will do when that differs from now; how to set up a tool that isn't; and for one tool by name, V8's sentence. Each only when it's true
- [x] **The look (V9):** two tables and one list, described in the format file, which is read the first time the command runs. Yes, No and `?` are only in the look. Test the three layouts as text
- [x] The facts stay `$true`, `$false` or `$null` through sorting, filtering, JSON, PowerShell's own XML and a job
- [x] Compare everything before and after each form of the command: `PATH`, variables, aliases, functions, loaded modules, roles, and every file DotForge keeps
- [x] Correct the help: `RequestedBy` can't be "record". Add the facts, what an empty `Source` means, and an example for a PC that already has tools
- [x] Test 4 and 5 from "Watch for these"
- [x] Rebuild the bundle and the reference, and commit

## Task 6: review, documents, a real trial, merge

- [x] **Independent review** of tasks 2 to 5 by a fresh reviewer, for: a "yes" or "no" that should be unknown, anything changed by looking, a config judged differently than in a new shell, and startup time. Fix what is real
- [x] **Guide:** `getting-started.md` starts an existing PC with `Get-DFToolStatus -Installed -Unmanaged`. `troubleshooting.md` loses its `| Format-Table` and explains `?`. Also `configuration.md`, `tools.md` (tldr and uutils), and `writing-a-tool.md` (`notBeside`, the new mark)
- [x] **Glossary:** installed, available, managed, enabled, inactive, unknown. "Source" says what an empty one means
- [x] `CLAUDE.md`, the changelog, and the backlog: T-112 (this piece), and T-80, which keeps only what this didn't do
- [x] Tick the last box of piece 1's plan, which was done on 2026-12-31
- [x] **In the virtual machine:** a PC with tools and no config; hexyl from cargo, then a shell without cargo; tealdeer, replaced by tlrc; uutils with Git's Unix folder on `PATH`, and with scoop's Git; a config with a missing bracket
- [x] **On this PC, without installing it:** the plain list has the same tools, states and reasons as in task 1. The load takes the same time. `-Installed -Unmanaged` gives the 35 in the spec, or the difference is explained
- [ ] Full suite green, merge into `main`, push, and check CI
- [ ] Ask before installing the development build here

## What was checked

On 2026-12-31, on this PC and in the code, before this plan was written:

- **Reading every folder on `PATH` once** takes 0.13 s (62 folders, 7,868 files). Asking each folder for each program takes 0.20 s. One folder can't be read, and DotForge has to go on without it.
- **Reading the config and working out what a new shell loads** takes 0.03 s. The two functions that read and judge the file don't change anything, so a copy is possible. The one that
  `Install-DFTool` and `Sync-DFTool` use replaces this shell's settings.
- **The path of a program** is in the record for 6 of 58 tools.
- **Two pairs of tool records share a program's name:** tealdeer and tlrc (`tldr.exe`), and powershell and script (`pwsh.exe`).
- **What is found depends on where the shell was started:** from Git Bash, Git's Unix programs are on `PATH` too. Every count here is from PowerShell.
- **Scoop's Git puts a launcher for `sh.exe`** in the folder where uutils' launchers go. `msys-2.0.dll` is in Git's own folder only.
- **`Get-DFToolStatus` hands out its own objects,** and prints 358 lines for 59 tools.
- **Reading the description of a look** took 0.08 s the first time.

Task 1, on 2026-12-31, before building:

- **Today's status keeps to the "never" list,** with one exception that stays: it runs `git config --get` to read a git setting that DotForge wrote. It writes no file and starts no package
  manager. Two things are corrected in task 5: it uses and fills DotForge's memory of the programs found, and it gives the hint for installing a missing tool only once in a shell.
- **Before and after:** an install has one point for each, at the start of a stage and after the programs are looked for again. An update has them around the groups of `Update-DFTool`.
- **Launchers:** scoop's and winget's can be followed. fnm's folder for this shell leads to the real one through links. Those of Chocolatey, bun, npm, pnpm, mise, uv, pip, pipx and Python's
  manager can't be followed, so their records say that (`launchers`).
- **uutils:** `msys-2.0.dll` is only in Git's `usr\bin`, and in none of the folders where scoop, winget or Chocolatey put launchers. Cygwin has `cygwin1.dll`. scoop's UnxUtils also has a
  `dircolors.exe`, in a folder with `agrep.exe`.
- **Shared names:** Git's Unix folder also has `diff`, `file`, `xargs`, `less`, `nano`, `sed`, `ssh-keygen` and `gpg`. All but `gpg` and `xargs` are the same program as the tool's, so only
  uutils, GnuPG and findutils need a rule. (I had missed `xargs`; the review found it.)
- **"Nothing to set up":** in an isolated folder with `Tools = yq, sd, btop`, a new shell loaded `yq`. `sd` and `btop` needed `Install-DFTool`. `Test-DFToolNeedsSetup` tells them apart.
- **Looks:** PowerShell takes the one for the first type name that fits, so an extra name at the front chooses it. Reading a small description took 0.04 s the first time.
- **Today's list** is saved: 59 tools, 57 active and 2 excluded. A load takes 2.1 to 2.9 s here, and a status 0.14 to 0.32 s.

Task 3, on this PC: 95 tools here, 14 not, 2 unknown (tealdeer and tlrc). `script` and `windows` are among the 95. The inventory of all 111 tools takes 0.2 s, and 0.3 s the first time.

Task 4, on this PC: the same 57 tools that this shell loaded, in 0.07 to 0.1 s. The plan's estimate was 0.03 s, for reading and judging the config alone.

Task 5, on this PC: the plain list takes 0.35 s, where it took 0.14 s before. Of that, 0.15 s is the code from before, which looks at links and folders. The first time in a shell
it takes 0.8 s, where it took 0.3 s. One tool by name: 0.14 s. `Update-DFTool`, `Remove-DFTool` and `mux` only need the names of what is loaded. They no longer ask the status
command, so they didn't get slower.

Task 6, the independent review (2026-12-31): the reviewer ran the status against real programs and files, and proved 11 faults. All are fixed, each with a test that fails on the code from before:

- **A certain answer that was wrong.** Windows' empty `python.exe` counted as Python, and the `xargs` of Git and of Microsoft's coreutils as findutils'. Programs in `~/.local/bin` were missed
  before a load, and so were those a vendor's own installer puts somewhere else. A folder that can't be read, a drive that isn't connected, pip's own folder and an empty module folder gave
  a wrong answer. A record of your own that leaves out `.exe` wasn't seen as the same name.
- **Looking changed a file:** before a load, it took over an older DotForge's files, or set another PC's record aside.
- **`Detail` promised too much** about a new shell, and called a program missing that is here now.
- **The note** could hold a script that only starts the program.
- **Right from the start:** 20 configs, each judged as a real new shell does; a record that can't be read; updates never fill `Source`; `PATH` unchanged; no program started.
- **Suspected by the reviewer, and fixed too:** a tool that came from npm under another version of Node.
- **Left as it is:** two records of your own for one program can show "updated" for an update that changed nothing.

Task 6, in the virtual machine, with real installs: each case in the list does what the spec says. Two more rounds after the review covered uv from its own installer, 7-Zip in its own folder, glances
from pip, Git's and Microsoft's `xargs`, a record from another PC, and lazygit without git. What the status says about a new shell was then compared with a real new shell. That showed two
more things to correct: the order of the checks, and no next step for 7-Zip. The trial also found that a load and `Install-DFTool` take Windows' empty `python.exe` for Python (T-114).

Task 6, on this PC: the plain list has the same 59 tools, states, reasons and order as in task 1. `-Installed -Unmanaged` lists 34 tools, the 35 from the spec without findutils. The plain list takes
about 0.45 s (0.14 s before), the first time in a shell 0.8 s, and one tool by name 0.18 s. **A load takes the same time:** 2.43 s, against 2.45 s for both of two copies of `main` (13 loads each).
