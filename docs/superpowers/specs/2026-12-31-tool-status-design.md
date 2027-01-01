# What you have, and what loads

**Status:** agreed, through your two reviews of 2026-12-31. The first changed V2, V6, V7, V10 and V11, and led to V12. The second approved V12 with four conditions,
and made `Available` mean less. [Plan](../plans/2026-12-31-tool-status.md).
**Piece 2 of 4** of the tool lifecycle, after [your config decides what loads](2026-12-31-tools-decide-loading-design.md). Later, each with its own short spec:
setting up tools you already have, and release.

## What it's for

`Get-DFToolStatus` only knows the tools this shell was asked to load. So it can't answer two ordinary questions:

- **What is on this PC that DotForge could set up?** On yours, 39 tools it knows are installed and not asked for, among them btop, hexyl, sd and yq. It mentions none of them.
- **What happened to a tool I took out of `Tools`?** It disappears from the list.

After this change the same command answers both. It looks, and changes nothing. Where it can't be sure, it says so: piece 3 will offer to set up what this list shows,
so a wrong "yes" is worse than an honest "unknown".

```text
PS> Get-DFToolStatus -Installed -Unmanaged

Name     State     Installed  Managed  Enabled  Loaded  Detail
btop     Inactive  Yes        No       No       No      can be set up: Install-DFTool btop
hexyl    Inactive  Yes        No       No       No      can be set up: Install-DFTool hexyl
yq       Inactive  Yes        No       No       No      nothing to set up: add it to Tools
```

**Not part of this:** a slower, deeper search that asks the package managers (your `-Verify` idea), setting those tools up in one go with a promise to install
nothing (piece 3), letting go of a tool (piece 4), a judgment of whether a tool is healthy, and a list of each tool's folders, functions and aliases (T-65 and the rest of T-80).

**It would be a failure if** a new shell got slower, if looking changed anything or started a package manager, if it said "installed" or "not installed" when it can't know,
or if a script that reads today's output broke.

## Decisions

All are yours: from your documents, or approved or changed in your reviews. The few smaller choices I made are marked, and you agreed to those too.

| | Decision | Status | Choice |
| --- | --- | --- | --- |
| V1 | Where you see it | selected | In `Get-DFToolStatus` |
| V2 | The facts shown beside the state | selected | `Installed`, `Available`, `Managed`, `Enabled`, `Loaded` |
| V3 | The state of a tool you haven't asked for | selected | `Inactive` |
| V4 | What it lists when you give no filter | selected | The same tools as today |
| V5 | The filters | selected | `-Installed`, `-Managed`, `-Unmanaged`, `-Enabled`, `-Loaded`, `-All` |
| V6 | What "enabled" is judged by | selected | Your config as it is now, read the way a new shell reads it |
| V7 | How it finds out what is installed | selected | It only looks, and the answer can be "unknown" |
| V8 | Who installed a tool | selected | Only what the record knows |
| V9 | How it looks on screen | selected | A table; one tool by name shows everything |
| V10 | Two tools whose programs have the same name | selected | Unknown, unless DotForge can tell whose it is |
| V11 | "All reasons" and "next step" | selected | `Reasons` for one tool by name; no `NextAction` |
| V12 | What the record notes about a program DotForge installs | selected | Where it is, with its date and size |

### V1. Where you see it

| Option | For | Against |
| --- | --- | --- |
| **`Get-DFToolStatus`** _(selected)_ | One place for every question about a tool. Nothing new to learn | The command gets more filters, and it means two things: this shell, and this PC |
| A new command, such as `Get-DFInventory` | Each command answers one question | You have to know which to ask, and a tool can be in both |

**Why:** your documents and your review both name `Get-DFToolStatus -Installed -Unmanaged`.

### V2. The facts shown beside the state

| Option | For | Against |
| --- | --- | --- |
| **`State`, plus five yes/no facts** _(selected)_ | Shows what one word can't: installed, but this shell can't find it; loaded here, but not in your config | Five more things to read. "Installed" and "available" are easy to mix up |
| The same without `Available` | One fewer | It hides the difference that caused most of piece 1's faults |
| `State` only | Short | "Inactive" could mean never set up, or taken out of `Tools` yesterday |
| All eight facts of your first document | Complete | Most of them repeat each other, and "healthy" has no clear test |

**Why:** your first review settled on four, and your second added `Available`. What each one means:

| Fact | Yes when |
| --- | --- |
| `Installed` | The program or module is on this PC |
| `Available` | This shell can find its program on `PATH`. For a module: in a module folder |
| `Managed` | The record says that DotForge set it up here. Who installed it doesn't matter |
| `Enabled` | A new shell would ask for it: from `Tools`, a group, or because a tool that loads needs it. `ExcludeTools` always wins |
| `Loaded` | It was loaded in this shell |

- **Each can also be unknown.** Then the table shows `?`, and `Detail` says why.
- **`Available` isn't a column in the lists,** only in the view of one tool. It's on every object, for scripts and filters.
- **`Available` is only about finding the program.** An alias or a function with the same name still comes first when you type it, and DotForge makes some of those itself. What a word
  really starts is a question for `whence`.
- **The record says nothing about being installed.** `Managed` and not `Installed` is a tool that was set up, and is gone.
- **A tool with nothing to set up** can be loaded without being managed.

### V3. The state of a tool you haven't asked for

| Option | For | Against |
| --- | --- | --- |
| **`Inactive`** _(selected)_ | One word for "nothing is wrong, you just didn't ask" | It covers a tool that isn't installed too. `Installed` tells them apart |
| `Available` and `Inactive` | Tells the two apart by itself | `Available` sounds like "installed" to some and "can be installed" to others |

**Why:** it's the word in your documents. The states that exist keep their meaning: what the load decided. Together with the facts:

| Example | State | Installed | Available | Managed | Enabled | Loaded |
| --- | --- | --- | --- | --- | --- | --- |
| bat, in `Tools` and set up | Active | Yes | Yes | Yes | Yes | Yes |
| lsd, set up, then taken out of `Tools` | Inactive | Yes | Yes | Yes | No | No |
| bat, taken out of `Tools` while this shell is open | Active | Yes | Yes | Yes | No | Yes |
| starship, tried with `Register-DFTool` | Active | Yes | Yes | Yes | No | Yes |
| glow, set up, added to `Tools` while this shell is open | Inactive | Yes | Yes | Yes | Yes | No |
| hexyl, installed by DotForge from cargo, and cargo isn't loaded | Inactive | Yes | No | Yes | No | No |
| ripgrep, in `Tools`, never set up | NotSetUp | Yes | Yes | No | Yes | No |
| btop, on the PC, never asked for | Inactive | Yes | Yes | No | No | No |
| zoxide, in `Tools`, not installed | Missing | No | No | No | Yes | No |
| bat, uninstalled after this shell loaded it | Active | No | No | Yes | Yes | Yes |
| sd, not found, and cargo is on the PC but not loaded | Inactive | ? | No | No | No | No |
| tlrc, when only a `tldr.exe` is there (V10) | Inactive | ? | ? | No | No | No |
| pip, in `ExcludeTools`, not installed | Excluded | No | No | No | No | No |

When `Enabled` and `Loaded` differ, `Detail` says what a new shell will do.

### V4. What it lists when you give no filter

| Option | For | Against |
| --- | --- | --- |
| **The same tools as today** _(selected)_ | Short. Scripts that read it see the same tools | You have to know that `-Installed` exists. The getting-started guide and the command's help will lead with it |
| Every tool DotForge knows | Nothing is hidden | 111 rows, and 13 of those you neither have nor asked for |

**Why:** your document asks for a compact default, with filters that widen it.

### V5. The filters

`-Installed`, `-Managed`, `-Unmanaged`, `-Enabled`, `-Loaded` and `-All` look at every tool DotForge knows. Several together narrow the list: a tool must fit all of them.
Unknown never counts as yes or no, so only `-All` and a name show those.

| Option | For | Against |
| --- | --- | --- |
| **One filter for each fact** _(selected)_ | Easy to guess, and easy to read in a script | Six more switches on one command |
| Only `-All`, and `Where-Object` for the rest | One switch | The most useful question becomes a long line |

**Why:** these are the filters in your documents. Three rules go with them:

- **The old filters** (`-Missing`, `-Failed`, `-NotSetUp`, `-NeedsAction`) keep looking at this shell's tools only. So `Get-DFToolStatus -Missing` never
  lists a tool you didn't ask for, and `Install-DFTool -Missing` installs the same ones.
- **A name** finds any tool DotForge knows. Today `Get-DFToolStatus hexyl` prints nothing at all, and so does a misspelled name. A name it doesn't know will give a
  warning, with the closest one.
- **They work before `Start-DFSession`.** Without a filter or a name, and without a session, you get today's message, with `-Installed` added to it.

### V6. What "enabled" is judged by

| Option | For | Against |
| --- | --- | --- |
| **Your config as it is now** _(selected)_ | Shows the effect of an edit before you open a new shell. `Sync-DFTool` reads it again too | Reads the file each time |
| The config this shell started with | Nothing to read | After an edit, it's wrong about the one thing you want to know |

**Why:** "will a new shell load it?" is a question about the file. Three rules go with it:

- **A mistake counts as it does in a new shell** (L4 in piece 1). My draft made `Enabled` unknown after any mistake, which contradicted that.

  | The config | `Enabled` |
  | --- | --- |
  | Can't be read, or `Tools` is misspelled or isn't a list of names | Unknown for every tool, with one warning that names the line |
  | Names one tool or group that doesn't exist | Right for all the others, with a warning about that name |
  | Has another setting wrong | Right, with a warning |
  | Is there without a `Tools` line | Decided by `+manual`, as in a new shell |
  | Has `Tools = @()` | No for every tool |
  | Isn't there | No for every tool. Nothing is asked for. _(my choice, agreed; otherwise the list on a PC with no config yet would be full of `?`)_ |

- **Reading it changes nothing in this shell.** The command reads a copy for itself. Your settings stay the ones this shell started with, so looking at the effect of an edit
  never applies half of it. The way `Install-DFTool` and `Sync-DFTool` read the file again isn't used here, because that replaces this shell's settings.
- **Settings from `Start-DFSession -Config`** are used instead of the file, if that's where yours came from.

### V7. How it finds out what is installed

Some programs are only found once their package manager has loaded: those from npm, bun, pnpm, fnm, mise and cargo. A shell doesn't load a manager nothing needs.

| Option | For | Against |
| --- | --- | --- |
| **Only look, and say "unknown" when that isn't enough** _(selected)_ | Fast: 0.13 s here for every program DotForge knows. Runs nothing, changes nothing | A few answers are `?` |
| Load those managers first, as install and remove do (L12) | Fewer unknowns | Looking would change your shell, and take longer |
| Ask every package manager for its list | Also says where each tool came from | Slow: scoop took 1.0 s here, winget 1.4 s and npm 13.6 s. Programs that no manager installed are still missing |

**Why:** you look often, and install rarely. So L12 doesn't apply here: a status never loads anything.

**What it never does:** load a tool, change `PATH` or a variable, start a package manager, run a program to find out what it is, or write a file. That includes the files of an older
DotForge, and a record that came from another PC: a load takes those over or sets them aside, and a status only reads them.

| What it finds | `Installed` |
| --- | --- |
| The program on `PATH` or in a folder its tool record names, or the module in a module folder | Yes |
| A file at the place DotForge noted when it installed the program (V12) | Yes |
| Nothing, and every place it could be was searched | No |
| Nothing, but it could have come from a manager that is on this PC and isn't loaded | Unknown. `Detail` names the manager |
| Nothing, but a place it could be can't be reached, such as a drive that isn't connected | Unknown. `Detail` names the place |
| A program whose name belongs to more than one tool | See V10 |
| Only the empty file that Windows has for an app that isn't the tool | No, or unknown when that app may have the tool. See V10 |

- **It looks each time.** DotForge remembers what it found while loading, and that isn't used here. So a tool you uninstalled five minutes ago shows `Installed` as no, even when it's still
  loaded.
- **A place that was noted and is empty now proves nothing.** An update can move a program. The other rows decide.
- **A folder on `PATH` that can't be read** doesn't make the rest unknown _(my choice, agreed)_. One of the 62 on your `PATH` is like that, and it would turn every "no" into `?`. It's
  different for a place that belongs to one tool: a folder its record names, or the place that was noted.
- **A program installed a moment ago by something else** may need a new shell before it's found, as with any command.

The independent review (2026-12-31) found places this table missed. _My decisions, all in the direction you gave: when it isn't certain, say so._

- **Places it looks in too:** `~/.local/bin`, which a load adds to `PATH`, so a status before the load missed it; and the place where a vendor's own installer puts a program
  (claude, uv, herdr, tmux). Both give "installed, not available" while this shell can't find the program.
- **A folder in quotes on `PATH`:** PowerShell finds nothing there. So a program in one is installed and not available, and `Detail` says why.
- **A folder that belongs to the tool and can't be read,** and a module folder on a drive that isn't connected, make the answer unknown.
- **A drive on `PATH` that isn't connected** makes the answer unknown for a tool that was set up here, and for no other.
- **pip** can put a program in a folder that isn't on `PATH`. While pip is on this PC, a tool it could have installed is unknown when it isn't found. pip's record says that
  (`installs.offPath`).
- **Each version of Node has its own npm programs.** A tool that came from npm and isn't found is unknown while a version manager such as fnm is on this PC.
- **A module's folder counts only when the module is in it.** An uninstall can leave the folder.

### V8. Who installed a tool

| Option | For | Against |
| --- | --- | --- |
| **`Source`, filled only when DotForge installed it** _(selected)_ | Never a guess. It's also what `-Prune` goes by | Empty for nearly everything on this PC: DotForge installed 1 of the 58 tools in your record |
| A guess from the program's folder (`scoop\shims` means scoop) | Filled for most tools | A guess that looks like a fact, next to a word that decides what may be uninstalled |
| Ask the package managers | Right, when a manager installed it | The times in V7 |

**Why:** a wrong answer here could cost you a program.

- **What it means,** in the help and the glossary: the source DotForge recorded when it installed the package. Empty means that DotForge has no record of installing it, not that it didn't.
- **For one tool by name,** `Detail` says the same: "DotForge installed it from winget", or "DotForge has no record of installing it". `Path` shows where the program is.

### V9. How it looks on screen

Today the list isn't a table. PowerShell prints each tool as a block, so your 59 tools take 358 lines, and the guide tells you to add `| Format-Table`.

| Option | For | Against |
| --- | --- | --- |
| **A table for lists, everything for one tool by name** _(selected)_ | One line for each tool | A long `Detail` is cut off at the edge of the window. Ask for the tool by name to read it |
| The facts in every table | One layout | Without a filter, four columns of nearly only "Yes", and less room for `Detail` |
| As today | No work | 358 lines |

Without a filter:

```text
Name      State    RequestedBy  Detail
bat       Active   +core
fzf       Active   +core        FZF_DEFAULT_OPTS kept as set outside DotForge ('--color=bg+:#3…
zoxide    Missing  Tools        Install-DFTool -Missing will install it via scoop
```

With one of the new filters, the facts are shown, as in the example at the top. By name:

```text
PS> Get-DFToolStatus hexyl

Name        : hexyl
State       : Inactive
Installed   : Yes
Available   : No
Managed     : Yes
Enabled     : No
Loaded      : No
RequestedBy :
Reasons     :
Roles       :
Source      : crates
Path        : C:\Users\you\.local\share\cargo\bin\hexyl.exe
Detail      : DotForge installed it from crates; this shell can't find it, because cargo isn't loaded
```

**Why:** the reasoning is mine, and you agreed. Only the look changes:

- **In a script,** every property of today is still there with the same values. The facts are `$true`, `$false` or `$null`, and stay so when you sort, filter or export them.
- **The look is kept apart from the objects,** in PowerShell's own way of describing one.
- **You get copies,** of the lists inside them too, such as `Roles` and `Reasons`. Today the command hands out the objects DotForge itself works with, so a script that changes one
  changes what this shell thinks is loaded.
- **The wording** is "can be set up", not your "ready for setup" _(my choice, agreed)_: in the glossary, "ready" means that everything is done.

### V10. Two tools whose programs have the same name

Looking for a program by its name can find another tool's. On this PC:

| Found | What it really is |
| --- | --- |
| `tldr.exe`, for both tealdeer and tlrc | tealdeer |
| `dircolors.exe`, for uutils, in a shell started from Git Bash | Git's own copy. uutils isn't installed |

| Option | For | Against |
| --- | --- | --- |
| **Unknown for both, unless DotForge can tell whose it is** _(selected)_ | A "yes" can be trusted, and piece 3 can rely on it | You have tealdeer, and see `?` |
| List both as installed, with a note (my draft) | Nothing looks missing | One program counts as two. `-Installed -Unmanaged` would offer both, and one of them is wrong |
| The one DotForge set up, whatever is there now | Simple | You may have replaced it since |
| Run the program and read its version | Exact | Runs programs just to look, and needs a rule for each tool |

**What counts as telling:** the file is the one DotForge noted when it installed that tool, at the same place, with the same date and size (V12). That it was once set up isn't enough.

| What is there | tealdeer | tlrc |
| --- | --- | --- |
| One `tldr.exe`, and nothing says whose | ? | ? |
| One, and it's the file DotForge installed for tealdeer | Yes | No, if every place could be searched. Otherwise ? |
| Two, and DotForge installed one of them for tealdeer | Yes | ? |
| Two, one noted for each | Yes | Yes |
| None, and every place could be searched | No | No |

- **`Detail`** says "tldr.exe found; it could also be tealdeer's". Both tools show up with `-All` and by name, and never in `-Installed` or `-Unmanaged -Installed`.
- **The folder's name isn't used as proof,** although winget's says `dbrgn.tealdeer` here. That follows your rule for V8.
- **After an update by something other than DotForge,** the date and size no longer match, so the answer goes back to `?` until DotForge installs or updates it again.

**uutils** gets the rule that tmux has, `notBeside`: a copy beside `msys-2.0.dll` is Git's (or MSYS2's), not uutils'. I first had `sh.exe` there. But scoop puts a
launcher for Git's `sh.exe` in the same folder as the ones for uutils, so that would only work as long as DotForge can follow each launcher to its program. The same goes for a copy beside
`cygwin1.dll` (Cygwin) or `agrep.exe` (scoop's UnxUtils): _my additions while building_. It also corrects `Install-DFTool uutils`, which in such a shell says there is nothing to install.

**GnuPG** has the same problem, and setup solves it by asking the program which folder it uses. A status never starts a program, so its record also names the files that give Git's copy away
(`xdg.folderCheck.notBeside`, _my addition while building_).

**findutils** has it too, which the review found: the `xargs.exe` of Git is GNU's, and the one in Microsoft's coreutils is Microsoft's. So the 35 tools in "What changes for you" are 34 on this PC now.

**python** has another kind of wrong "yes". A fresh Windows has an empty `python.exe` that only opens the Store. So python's record names the apps whose file isn't Python (`appAlias`):
with App Installer's alone it isn't installed, and with Python's install manager it's unknown, because that may have no Python yet. _(my addition, found in the virtual machine and by the review)_

**A tool record of your own** can spell a program without `.exe`. It counts as the same name.

`script` and `windows` are DotForge's names for two ways of installing, not programs you'd ask for. Their records will say so, and only `-All` or their name shows them _(my choice, agreed)_.

### V11. "All reasons" and "next step"

Your lifecycle document also had `Reasons` (everything that asks for a tool) and `NextAction`.

| Option | For | Against |
| --- | --- | --- |
| **`Reasons` in the view of one tool, and no `NextAction`** _(selected)_ | Answers "why does it still load?" before you ask | One more property, and it can differ from `RequestedBy` |
| Neither | Nothing new to learn | Take `bat` out of `Tools`, and only then do you see that `+core` has it too |
| Both | A script can read the next step without reading text | `NextAction` beside today's `NeedsAction` is easy to mix up. `Detail` already ends with the command to run |

**Why:** you asked for it if it's easy to collect, and it is. The two aren't the same question:

- **`RequestedBy`** is why this shell loaded it, as today.
- **`Reasons`** is every reason a new shell has, from your config as it is now: `Tools`, each group, and "needed by" each tool that loads and needs it. Empty when it isn't enabled.
  Two tools that only bring each other along don't count as a reason for each other. fnm loads its own node, and that node is only found with fnm. With only fnm in `Tools`, fnm's one
  reason is `Tools`: take it out, and neither loads. _(my addition while building)_

```text
RequestedBy : Tools
Reasons     : +core, +manual
```

Here `bat` was just taken out of `Tools`, and will keep loading.

**What `Detail` says about a new shell is what one really does.** The review found cases where it promised too much. "A new shell will load it" now needs all of these: the program is here,
this shell finds it, it's set up and you didn't skip it, every tool it requires is here and loads too, and icons are on for a tool that only draws icons. Otherwise `Detail` names what is
in the way.

### V12. What the record notes about a program DotForge installs

Your example shows hexyl from cargo as installed and not available, with its path. DotForge can't say that today: the record knows the source and the manager, but the path of only 6 of your 58
tools, the ones with files an update could damage. The same is missing for V10.

| Option | For | Against |
| --- | --- | --- |
| **When DotForge installs or updates a program, it notes the file's path, date and size** _(selected)_ | Both questions get a real answer. Nothing is looked up when a shell opens | One more thing in the record. It can get out of date, so it only ever proves "yes", and only while the file is there |
| The same for every tool it sets up | More tools covered | For one that was there already, DotForge doesn't know whose program it is, and would write down a guess |
| Nothing | No change to the record | hexyl from cargo shows `?` wherever cargo isn't loaded, and tealdeer shows `?` even right after DotForge installed it |

Four conditions, from your review:

- **It's evidence, not proof.** The same file at the same place supports "yes". A file that is gone means looking in the usual way. A file that changed no longer says whose it is, when
  that was in doubt. And it never allows an uninstall, a replacement, or anything else that can't be undone.
- **Only the program this installation put there.** Another `tldr.exe` can be first on `PATH`. So DotForge compares the copies before and after: the one that is new or changed is the one it
  installed. When that isn't exactly one, it notes nothing.
- **Only a place that lasts.** A launcher is followed to its program, and a folder that only this shell has (fnm makes those) to the real one. When that can't be done, it notes nothing.
  The same for a script (`.cmd`, `.bat`, `.ps1`): scoop makes one for a program that is a script itself.
- **An update isn't an installation.** Updating a tool you had already can note where its program is. It never fills `Source`.

Three small things I decided while building it:

- **Managers whose launchers can't be followed say so in their own record** (`installs.launchers`: Chocolatey, npm, pnpm, bun, mise, pip, pipx, uv and Python's manager). Nothing is noted for
  what they install.
- **Only a tool that is in the record gets a note.** An update doesn't add a tool to the record just to write down its place.
- **The update lists you pick from** (`Invoke-WingetUpdate`, `Invoke-ScoopUpdate`) hand package names to the manager, and don't say which tools those are. So they don't refresh a note. For a name that two tools have, the
  answer is `?` after that, until DotForge installs or updates the tool again.

**Why:** the record is the place for what DotForge did, and this is part of it. In piece 1 (L12), noting each program's folder was turned down as the way to find programs, because it can get
out of date. That still holds: commands that act don't use it. Programs you already have don't get a note, so nothing changes for the 58 tools in your record.

## What changes for you

| You do | Today | After |
| --- | --- | --- |
| `Get-DFToolStatus` | 358 lines | A table with the same tools |
| `Get-DFToolStatus -Installed -Unmanaged` | An error | 35 tools that DotForge could set up: the 39, without tealdeer and tlrc (V10), `script` and `windows` |
| `Get-DFToolStatus hexyl` | Nothing | Everything DotForge knows about it on this PC |
| Take `bat` out of `Tools`, then `Get-DFToolStatus bat` | `Active`, and nothing about your edit | `Active`, not enabled: "a new shell won't load it" |
| A new shell | | The same. Nothing new runs when a shell opens |

- **Time:** the plain command takes about 0.2 s here now. Looking at every folder on `PATH` adds 0.13 s, and working out what a new shell would load 0.03 s (measured). All 111 tool records add
  another 0.06 s, only when a filter needs them. _(As built, on this PC: about 0.45 s, and 0.8 s the first time in a shell. A new shell opens as fast as before.)_
- **Setting up what you find:** `Install-DFTool hexyl` already does it, and doesn't install hexyl again. A tool with nothing to set up, such as yq, only has to be added to `Tools`.
  The command can install something hexyl needs, and it marks hexyl as installed by name. So don't send the whole list to it: that would mark all 35. Piece 3 is for that.
- **The help is corrected.** It still says that `RequestedBy` can be "record", which piece 1 ended.
- **The glossary gets** installed, available, managed, enabled, inactive, and a clearer "source".

## Tests

| Case | Expected |
| --- | --- |
| Each row of the table in V3 | The state and facts in that row |
| A tool on the PC, no record, no session | `-Installed -Unmanaged` lists it. Nothing is written, no package manager runs |
| Each row of the table in V6 | `Enabled` and the warning as it says |
| The config edited, then a status | This shell's settings, tools and roles are the same as before |
| The record can't be read | `Managed` is unknown, and it says why |
| Every filter, alone and in pairs | Only tools that fit all of them, each one once |
| `-Missing`, `-Failed`, `-NotSetUp`, `-NeedsAction` | The same tools as before |
| A program in a folder its record names, not on `PATH` | Installed, not available |
| A program from cargo that DotForge installed, with cargo not loaded | Installed, not available, with its path. Cargo isn't loaded by looking |
| The same one, not installed by DotForge | `?`, and the note names cargo. With cargo loaded: yes. Without cargo on the PC: no |
| Its noted file is gone, or on a drive that isn't connected | Never yes because of the note |
| A tool uninstalled after this shell found and loaded it | `Active`, not installed, and a note |
| A tool in the record whose program is gone | Managed, and not installed |
| Each row of the table in V10 | The answers in that row. A `?` is never in `-Installed` |
| `tldr.exe` noted for tealdeer, then replaced by another file | `?` again |
| A scoop launcher that starts another program than when it was noted | `?` again. The old answer isn't given to the new program |
| Another `tldr.exe` is first on `PATH` while DotForge installs or updates tealdeer | tealdeer's own is noted, or none. Never the other |
| An installation that leaves a launcher DotForge can't follow | Nothing is noted |
| A tool you already had, updated by `Update-DFTool` | `Source` stays empty, and `-Prune` never offers it |
| An alias or a function with a program's name | Changes nothing about `Available` |
| A program in `~/.local/bin` before a load, or where its vendor's installer puts it | Installed, not available |
| A folder of the tool that can't be read, or a module folder on a drive that isn't connected | `?`, and the note names it |
| A `PATH` folder in quotes | Installed, not available, as in PowerShell |
| pip on this PC, and a tool it could have installed isn't found | `?`, whether pip is loaded or not |
| An empty module folder | Not installed |
| Only Windows' own `python.exe`; Python's install manager; a real Python | No; `?`; yes |
| `xargs.exe` of Git, and of Microsoft's coreutils | findutils isn't installed |
| A record of your own that says `tldr` where tealdeer's says `tldr.exe` | `?` for both |
| A record from another PC, or files of an older DotForge, before a load | The files stay as they are |
| In `Tools`, and skipped, not set up, without a tool it requires, or without a Nerd Font | `Detail` says what is in the way, never that a new shell will load it |
| Git's Unix folder on `PATH`, without uutils | uutils isn't installed. `Install-DFTool uutils -WhatIf` offers to install it |
| uutils from each of its sources, with scoop's Git in the same folder | uutils is installed |
| A tool in `ExcludeTools` that is also in `Tools` | Not enabled, and no reasons |
| A tool that `Tools`, `+core` and `+manual` all name | Once, with all three reasons. Without the first, still enabled with the other two |
| A tool that loads only because two others need it | Enabled, and `Reasons` names both |
| A misspelled name | A warning with the closest name |
| A list, a filtered list and one name, printed in a window 120 characters wide | The layouts in V9 |
| Facts that are unknown, sorted, filtered, and through JSON, XML and a PowerShell job | Still `$null`, not no |
| A script changes an object it got: the state, and something in `Roles`, `Reasons` or `DetailItems` | The next status is the same as before, and so is what this shell does |
| `PATH`, variables, aliases, functions, modules, and every file DotForge keeps, before and after each form of the command | Unchanged |
| Startup time before and after | No difference that can be measured |

## Later pieces

- **3, setting up tools you already have,** with a promise never to install anything. It starts from the list this piece makes, and only from what is certain. It also
  gives a preview with nothing in it a line of its own: today `Install-DFTool hexyl -WhatIf` prints nothing, because nothing on disk would change.
- **4, release:** let go of a tool and keep the program.
