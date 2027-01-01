# Adopting existing tools

**Status:** approved 2027-01-01, with the changes from two reviews, and built the same day. An independent review and trials on a clean Windows led to corrections, listed in the [plan](../plans/2027-01-01-set-up-existing-tools.md#task-9). E15 is how I settled a question you left to the plan.

**Piece 3 of 4** of the tool lifecycle:

| Piece | What it's for |
| --- | --- |
| 1. [Selection and activation](2026-12-31-tools-decide-loading-design.md) | Decide which tools load |
| 2. [Discovery and status](2026-12-31-tool-status-design.md) | See what is installed, and what DotForge manages |
| **3. Adoption** | Bring software you already have under DotForge's management |
| 4. Release, with its own short spec | Stop managing a tool, and keep the software |

## What it's for

DotForge can install new tools, or adopt tools you already have. When you adopt a tool, DotForge manages its configuration and its place in your shell, and your installation stays as it is. You choose which
tools load, and once release is there, you can stop managing one without uninstalling it.

You install DotForge on a PC that already has dozens of tools. `Get-DFToolStatus -Installed -Unmanaged` lists them. The next step today is `Install-DFTool`, which is the wrong
name for it, and it can't promise what you want to hear: it may also install something the tool needs, such as Node for fnm.

After this change there is a command that only adopts. It uses the programs you have, and never installs, downloads, replaces, updates or removes anything.

## Adopting and setting up

**Adopting is what you want. Setting up is the work it takes,** and often there is none: 30 of the 34 tools on this PC that DotForge doesn't manage need no change to their configuration.

```text
New software                Existing software
     |                              |
  Install                         Adopt
     |                              |
     +--------------+---------------+
                    |
            Set up, if needed
                    |
                 Managed
                    |
             Load, when asked
```

- Setting up also happens when a tool is installed, and when it's repaired. A managed tool can need more of it later, and isn't adopted again for that.
- Each has an opposite: install and uninstall, adopt and release, enable and disable. All the words are in the [glossary](../../glossary.md).

**What you want, and how you say it.** This piece follows a rule that is now in the project's guidelines (`CLAUDE.md`): you say what you want, and DotForge works out how. You never need to
know what its record looks like, or which command leaves which mark in it.

| You want to | You type |
| --- | --- |
| See what you already have | `Get-DFToolStatus -Installed -Unmanaged` |
| Adopt the bat you have | `Initialize-DFTool bat` |
| Install bat | `Install-DFTool bat` |
| Use bat in this shell | `Register-DFTool bat` |
| Use these tools in every shell | `Tools` in your config |
| Load what your config asks for | `Start-DFSession` |
| Make this PC match your config | `Sync-DFTool` |

**Not part of this:** letting go of a tool (piece 4), `Install-DFTool -NoLoad`, and choosing between two copies of a program.

**It would be a failure if** it ever started a package manager or downloaded something, if it adopted a tool on a guess, if it made DotForge the owner of a program you installed, if it
changed the shell you're working in, or if the same tools gave another result depending on how you passed them.

## What you see

Before:

```text
PS> Get-DFToolStatus -Installed -Unmanaged | Initialize-DFTool -WhatIf

DotForge: adopt existing tools

  btop    file    4 of DotForge's files in ~\.local\share\scoop\apps\btop\current\themes
  peco    file    ~\.config\peco\config.json
  docker  asks    about your existing data in ~\.docker
  No configuration changes needed: 7zip, bottom, difftastic, diffutils, …

  30  Adopt without configuration changes
   2  Adopt and create configuration files
   1  Needs your decision about existing data: docker
   1  Needs a download, and is skipped: television

No software will be installed, updated or removed.
Your current shell will stay as it is.
```

After:

```text
32 tools adopted.
 1 tool needs your decision: docker (Initialize-DFTool docker -Existing Follow, or Skip).
 1 tool skipped, because its setup needs a download: television (Install-DFTool television).

Your configuration selects none of these tools.

To load a tool in every shell, add its name to Tools in ~\.config\dotforge\config.psd1.
To use one in this shell: Register-DFTool <name>
```

One tool:

```text
hexyl was adopted. No configuration changes were needed.

To use it in this shell: Register-DFTool hexyl
To load it in every shell: add 'hexyl' to Tools in ~\.config\dotforge\config.psd1
```

- **The last part says what really happens next,** from your config as it is now: which of them a new shell will load, and what is in the way for the others. It knows `+managed`, `+manual`, the
  groups and `ExcludeTools`, and where your settings come from: a file, or `Start-DFSession -Config`. With a tool your config asks for already: "hexyl was adopted, and will load in your next shell."
- **A tool DotForge manages already** isn't adopted again: "bat is already managed, and its setup is complete." If something was still missing: "fzf is already managed. Its setup was completed." While that waits for your decision, or fails, it's still
  managed, and the message says that and not "wasn't adopted". Leaving it alone with `-Existing Skip` says that new shells won't load it any more.
- **One that can't be adopted** says why: "television couldn't be adopted, because its setup needs a download: television's channels."
- **No word about marks or records** in what you read, also in `Install-DFTool`, which shares these lines. "Nothing to change, only recorded as set up" becomes "No configuration changes needed".

## Measured on this PC

Read-only, on 2027-01-01. The last column is this PC as it would look to someone who installs DotForge today: the same programs, and an empty record.

| | Your record | Empty record |
| --- | --- | --- |
| Tools that are here and not managed | 34 | 91 |
| Nothing to change on disk | 30 | 76 |
| Gets files, a folder, or a setup script | 3 (btop, peco, television) | 10 |
| Already has data, so you choose what happens to it | 1 (docker) | 5 |
| Needs something that isn't installed | 0 | 0 |

## Decisions

| | Decision | Status | Choice |
| --- | --- | --- | --- |
| E15 | What you can pipe in | proposed | Names, and objects that stand for a tool. Files and the like are refused |
| E14 | What to call this | selected | You adopt a tool. Setting up is the work it can take |
| E13 | A tool you once told DotForge to skip | selected | It stays skipped until you answer with `-Existing`, or change your config |
| E1 | Which of these tools count as "installed by name" | selected | None. `Tools` decides what loads |
| E2 | A setup that downloads something | selected | Not by this command, when the download is really needed |
| E3 | The tool needs another one that is here, but isn't set up | selected | Both are set up, and the plan says so |
| E4 | Which command DotForge's messages name | selected | The simplest one that does what you want |
| E5 | How you ask for it | selected | `Initialize-DFTool` |
| E6 | Which tools it takes | selected | Names, a group, a list from `Get-DFToolStatus`, or `-Requested`, all with the same result |
| E7 | What "never installs" covers | selected | Everything a package manager does, and every download |
| E8 | Whether the tool loads in this shell | selected | No, and this shell is left as it was |
| E9 | A tool DotForge isn't certain about | selected | Nothing is changed, and it says what you can do |
| E10 | An earlier run that was cut off | selected | It looks first, and stops when putting that back means uninstalling |
| E11 | A program that came from cargo, npm and the like | selected | It gets the same note as one DotForge installed |
| E12 | `Install-DFTool` takes Windows' empty `python.exe` for Python (T-114) | selected | Fixed first, as part of this piece |

### E15. What you can pipe in

PowerShell would take the `Name` of anything. With `Get-ChildItem | Initialize-DFTool`, a folder called `bat` would adopt bat.

| Option | For | Against |
| --- | --- | --- |
| **Names, and objects that stand for a tool. Anything else stops the command** _(proposed)_ | Each list you'd make on purpose works. An accident changes nothing | The command has to look at each object, and a list with one wrong thing in it does nothing |
| Everything with a `Name` | Nothing to build | An accident can adopt a tool |
| Only what `Get-DFToolStatus` gives | Safest | No list from a file, and none you made yourself |

| You pipe in | What happens |
| --- | --- |
| Names, also from a text file | Used |
| What `Get-DFToolStatus` or `Get-DFTool` gives, also after `Select-Object` or `Where-Object` | Its name is used |
| Objects you made, such as from a CSV or JSON file, with a `Name` | Its name is used |
| Files, folders, processes, commands, modules, also when you only selected their `Name` | The command stops before anything happens, and says what it takes |
| An object without a name | The same |
| Nothing | It says there's nothing to adopt |
| The same tool twice | Once |
| A name DotForge doesn't know | One warning for all of them. The others go on |

### E14. What to call this

| Option | For | Against |
| --- | --- | --- |
| **Adopt, for what you want. Set up, for the work** _(selected)_ | It says what happens to the 30 tools that need no work. Its opposite is ready for piece 4: release | One more word to learn. The command can't have that name |
| Set up, for both (my draft) | One word less | You'd "set up" 30 tools and nothing would be set up |
| Initialize, like the command | The same word everywhere | It says nothing about what you get |

**Why:** your review. **The command keeps its name,** `Initialize-DFTool`: PowerShell has a list of approved verbs, and "adopt" isn't on it.

- **Adopt** is for bringing existing software under management, for finding what can be adopted, and for starting on a PC that already has tools.
- **Set up** is for files, folders, links, desktop settings and setup scripts, and for finishing or repeating that work.
- **The status** says "can be adopted". With one tool: "Already installed. DotForge can adopt it: Initialize-DFTool btop". A tool that needs no setup still only has to be in `Tools`: "no setup needed".

### E13. A tool you once told DotForge to skip

Your first review says that a tool you name can be asked about again, and that a list should respect an earlier skip. It also says that the same tools must give the same result, however you pass them. Typed or
piped, `docker` is the same tool, so both rules can't hold.

| Option | For | Against |
| --- | --- | --- |
| **It stays skipped, however you select it. `-Existing` changes that** _(selected)_ | The same result each time, and no question. You change your decision by giving the new one | One more thing to type. `Install-DFTool` does ask again for a name |
| Every selection asks again | Nothing to remember | The list of 34 asks about each skipped tool, every time |
| Typed names ask again, a list doesn't | Each does what you'd guess | It depends on how PowerShell passes the name, which you turned down in E1 |

**Why:** skipping was your decision. Selecting the tool again doesn't say that you want to change it. You see:

```text
docker was left alone, as you decided earlier.
To adopt it with your existing configuration: Initialize-DFTool docker -Existing Follow
```

- **`-UseDefaults` never overrides an earlier skip.** Today it does in `Install-DFTool`, so that is corrected there too. `-Confirm:$false` only leaves out the last question, and decides nothing about your data. `-Confirm` always asks that one question, with `-UseDefaults` too, and never one for each file. When nobody can answer it, nothing changes.
- **`-Existing` counts for the tools you selected.** A tool that only comes along because another needs it keeps the decision you made about it. Without one, it waits for you, and so does the tool that needs it.
- **A skip that came from your config** (`ExistingData`) ends when your config says something else. One you gave as an answer doesn't. `Install-DFTool -Pending` has the same rule.

### E1. Which of these tools count as "installed by name"

`+manual` in `Tools` stands for the tools you installed by name.

| Option | For | Against |
| --- | --- | --- |
| **None: this command adopts, and `Tools` decides what loads** _(selected)_ | One meaning, however you pass the tools. Your choice of what loads is in one place | With `+manual` in `Tools`, `Initialize-DFTool bat` doesn't make bat load, and `Install-DFTool bat` does |
| The names you type count, a list doesn't (my draft) | A typed name works as with `Install-DFTool` | The same tool is treated in two ways, depending on how PowerShell passes it |
| A `-Manual` switch | You choose each time | You'd have to understand `+manual` and its mark before you can adopt a tool |
| Every one counts | One rule | Pipe in the list once, and every new shell loads all 34 |

**Why:** your review. The config already has a way to say each wish:

| You want to load | `Tools` |
| --- | --- |
| These tools | `@('bat', 'eza', 'fzf')` |
| A group, and what you install by name | `@('+core', '+manual')` |
| Everything DotForge manages here | `@('+managed')` |
| All of that, except a few | `@('+managed')`, and `ExcludeTools = @('lsd')` |

- **Nothing is taken away:** a tool you installed by name keeps that, and one DotForge installed keeps its `Source`.
- **DotForge remembers why it manages a tool:** you installed it by name, your config asked for it, you adopted it, or another tool needs it. You never see these. Later pieces need them, for letting go of a tool
  and for helpers nothing needs any more.
- **Adopting is only noted when it's what really happened:** the tool wasn't managed before, or was only there for another tool. For one that is managed and complete, the command changes nothing at all. So what
  `Sync-DFTool -Prune` may offer for uninstall never changes because a tool was in a list you adopted.

### E2. A setup that downloads something

One tool of the 111 does this: television's setup downloads its channels.

| Option | For | Against |
| --- | --- | --- |
| **It isn't adopted by this command, which names `Install-DFTool television` instead** _(selected)_ | The promise stays simple: nothing is installed or downloaded | One of your 34 tools needs the other command, though it's installed |
| It downloads, and the plan says so | One command for every tool you have | "Never installs" needs a footnote |
| It's set up without its channels, and marked "needs action" | Also works without a network | A tool that is half set up, which your rule "completely or not at all" excludes |

- **Only when the download is needed.** With channels already there, or television in `SkipSetup`, it's adopted like any other tool. Its setup then doesn't download either, from both commands.
- **It holds while the setup runs, not only in the plan.** When the channels are deleted between the preview and your yes, television's setup stops instead of downloading, and is backed out.
- **The tool's own record says it:** that its setup downloads, what, and which files make that unnecessary.
- **For whoever adds a tool,** the guide will say what a setup may do here: use what is on the PC, and start the tool itself. A test goes through every setup script, and fails
  for one that starts a program nobody has judged yet.

### E3. The tool needs another one that is here, but isn't set up

Tried today, with fzf on the PC and not set up: `Install-DFTool PSFzf` sets up PSFzf, and then PSFzf can't load, because fzf isn't set up. pip has the same problem with Python, and cargo with rustup.

| Option | For | Against |
| --- | --- | --- |
| **Both are set up, and the plan says "needed by PSFzf"** _(selected)_ | What you asked for works | It sets up a tool you didn't name |
| Only PSFzf, with a message that names the command for fzf | Does exactly what you typed | It counts as set up, and doesn't load. That's how it is today |
| Nothing, until fzf is set up | Never half done | You type two commands for one wish |

What happens, by the state of the tool it needs:

| The needed tool | Then |
| --- | --- |
| Is set up | Nothing more to do |
| Is here, not set up | It joins the plan |
| Isn't installed, is uncertain (E9), or needs a download | The tool you named is left as it is, and it says why, with the command that solves it |
| Is in `ExcludeTools`, or was skipped (E13) | The same: your earlier choice stands, and the tool that needs it can't load without it |
| Fails during its setup | The tool that needs it isn't set up, and is reported that way |
| Any program of a kind, such as a Python for glances | Set up all the same, as now: it can come from outside DotForge |

What the needed tool needs joins too. Each one is there once, before the tools that need it. The tools that don't depend on it go on.

`Install-DFTool` and `Sync-DFTool` get the same rule. They can install what is missing, as now.

### E4. Which command DotForge's messages name

| Option | For | Against |
| --- | --- | --- |
| **The simplest command that does what you seem to want, everywhere** _(selected)_ | You find `Initialize-DFTool` by using DotForge | `Initialize-DFTool -Requested` and `Install-DFTool -Pending` overlap, and both stay |
| The new command in the status only | One text changes | The notice and the status name different commands for the same thing |
| None: only the guide mentions it | Nothing changes | The people it's for won't find it |

| The situation | The command |
| --- | --- |
| Not installed | `Install-DFTool bat`; for several your config asks for, `Install-DFTool -Missing` |
| Here, not set up | `Initialize-DFTool bat`; for several your config asks for, `Initialize-DFTool -Requested` |
| Its setup needs a download | `Install-DFTool television` |
| Set up, and something more has to be installed | `Install-DFTool -Pending` |
| DotForge was updated, and has new setup steps | `Install-DFTool -Pending`, which goes through every tool it manages |
| Set up, and not loaded here | `Register-DFTool bat`, and `Tools` for every shell |
| Uncertain | What makes it certain (E9) |

This holds for the notice when a shell opens, the status, the summaries, the help, the guide and the troubleshooting page. The notice:

```text
WARNING: DotForge: 4 tools your config asks for are installed but not set up: bat, delta, fzf, zoxide.
  Preview: Initialize-DFTool -Requested -WhatIf
  Set up:  Initialize-DFTool -Requested
```

When the setup of one of them needs a download, a line more names the command for it, for example `Needs a download: Install-DFTool television`. The first two lines then name the other tools.

### E5. How you ask for it

| Option | For | Against |
| --- | --- | --- |
| **`Initialize-DFTool`** _(selected)_ | A wish of its own gets a command of its own. Nothing in its name suggests installing | One more command. Its name isn't the word we use, "adopt" |
| `Install-DFTool -SetupOnly` | A small change | You run an install command on something you have, and the promise depends on remembering a switch |
| `Install-DFTool -Pending`, as now | Nothing new | It can offer to install, and it only looks at tools you asked for before |
| `Set-DFTool` | Short | Says nothing about what is set |

**It isn't a second way of setting up.** Both commands use the same plan, questions, steps and way of backing out. This one just has no installing part.

### E6. Which tools it takes

| Option | For | Against |
| --- | --- | --- |
| **Names, a group, a list from `Get-DFToolStatus`, or `-Requested`** _(selected)_ | Look, pick, adopt: each step uses the one before | Several ways in |
| Names only | Simplest | You type 34 names |
| Also `-All` | One word | Too easy to adopt everything without looking |

```powershell
Initialize-DFTool bat, eza, fzf
Initialize-DFTool +core
Initialize-DFTool -Requested
Get-DFToolStatus -Installed -Unmanaged | Where-Object Name -ne docker | Initialize-DFTool -WhatIf
```

- **The same tools give the same result,** whichever way they come in. There is always one plan and one question, also for thirty piped tools.
- **Only the names are used** from what is piped in (E15 says what can be). Whether a tool is here is looked up again, so an old or changed list can't mislead it.
- **`-Requested`** means every tool a new shell would ask for, and what those need.
- **The rest is as in `Install-DFTool`:** `-WhatIf`, `-Confirm`, `-Existing`, `-UseDefaults` and `-PassThru`, and `ExistingData`, `SkipSetup` and `DesktopConfig` in your config. A mistake in the config
  stops the command.

### E7. What "never installs" covers

| Option | For | Against |
| --- | --- | --- |
| **Everything a package manager does, and every download** _(selected)_ | A promise you can rely on without reading the plan | A few tools stay unfinished, and need a second command |
| Only the tool itself; what it needs may be installed after a question | More tools end up finished | It's `Install-DFTool` with another name |

It holds with and without questions, and with `-UseDefaults`:

- **No package manager is started,** not even to ask it something. None is installed or set up in order to install.
- **Nothing a tool needs is installed:** no tool, no runtime, no default Node version. fnm is adopted and "needs action", with the command that installs Node.
- **Your copy is never replaced,** updated, moved or removed.
- **The program stays yours.** `Source` stays as it was, so `Sync-DFTool -Prune` never offers a program you installed.
- **A step that fails is undone for that tool,** and the others go on. Your program isn't touched.

Setting up can start the tool itself: broot, for one, is told that DotForge provides its `br` command.

**How that is kept:** DotForge starts package managers in one place, and while you adopt tools, that place refuses. Two steps that aren't about packages use it too today: turning commands of Microsoft's coreutils
on or off, and starting a Windows service. They get their own way of running a program as administrator. So a setup that only changes settings works, and the refusal needs no exception.

### E8. Whether the tool loads in this shell

| Option | For | Against |
| --- | --- | --- |
| **No, and the shell is as it was before** _(selected)_ | You can prepare a tool without using it. Setting up thirty changes nothing in the shell you're working in | To use it at once, you run one more command |
| Yes, as `Install-DFTool` does | It works right away | Thirty tools' aliases and keys in the middle of your work |

Not loading isn't enough for that. Setting a tool up changes this shell for a moment: it sets the tool's variables, because the tool may be started, and can put a folder on `PATH`. All of it is put back
when the command ends, also after a failure and after Ctrl+C: `PATH`, environment variables, roles, and what DotForge knows about this shell. Functions, aliases, key bindings and modules need no putting back,
because nothing that sets a tool up touches them. That is a rule for setup scripts, and a test checks the ones DotForge ships.

Desktop settings you agreed to in the plan stay, because programs outside the shell use them.

**What is new on the PC counts at once.** Right after `Initialize-DFTool btop`, `Get-DFToolStatus btop` says that it's managed and not loaded, and `Register-DFTool btop` loads it. You don't need a new shell.

### E9. A tool DotForge isn't certain about

It uses the answers of `Get-DFToolStatus`, which looks at the PC and says "unknown" when that isn't enough.

| Option | For | Against |
| --- | --- | --- |
| **It changes nothing for that tool, and says what you can do** _(selected)_ | A setup never rests on a guess | You may know better than DotForge, and have to use another command |
| It asks you | You can settle it at once | A question, which you'd rather avoid, and in a script nobody answers |
| It believes you, because you typed the name | No extra step | A slip of the finger adopts tlrc on tealdeer's program |

| The status says | What you get |
| --- | --- |
| Not installed | `Install-DFTool <tool>` |
| Unknown, because two tools have that program name | Whose it could be. `Install-DFTool tealdeer` takes your word for it |
| Unknown, because it may have come from a package manager that isn't loaded | `Register-DFTool cargo`, then try again |
| Unknown, because a drive or folder can't be reached | Which one |
| Installed, but no new shell could find it, such as a folder in quotes on `PATH` | What to correct |

Just before it changes anything, it looks at each program again. One that is gone, or isn't the file the plan showed, is left alone.

### E10. An earlier run that was cut off

`Install-DFTool` first puts back what an earlier, cut-off run left behind. When that run had just installed a program, putting it back means uninstalling it.

| Option | For | Against |
| --- | --- | --- |
| **It looks at all of it first. It puts back what needs no package manager, and otherwise stops before doing anything, and names `Install-DFTool <tool>`** _(selected)_ | It keeps its promise in this case too | You have to finish the other tool first |
| It leaves everything alone and goes on | Never in your way | It would build on a PC that is in an unknown state |

`-WhatIf` puts nothing back, and says what it found. This is rare: no tool on this PC is in that state.

### E11. A program that came from cargo, npm and the like

What bun, pnpm, fnm, mise, cargo and npm install may only be found once they have loaded. When DotForge installs such a program, it notes which manager has to load with it. For one you installed, it notes
nothing, so the same program can behave differently depending on who installed it.

| Option | For | Against |
| --- | --- | --- |
| **The same note, when the program lies in that manager's own folder** _(selected)_ | Same program, same behavior | cargo and rustup load along with `sd`, even where Windows' own `PATH` has the folder, as on this PC |
| Only when Windows' own `PATH` lacks the folder | Loads less | Some programs also use the manager's settings. And when that `PATH` changes, the program disappears |
| Ask the managers what they installed | Also says who installed it | It would start a package manager |
| No note | Nothing to build | You have to know to put `cargo` in `Tools` |

- **When it counts:** the real file, after following launchers and links, lies in the folder where that manager puts programs, and the tool's record says that the manager can install it. Both are needed:
  node and the programs from npm can lie in the same folder, and only node comes from fnm.
- **When two managers fit,** none is noted, and the plan says so.
- **The manager is set up too** if it isn't yet, as in E3, and the plan shows it: "cargo, needed by sd" and "rustup, needed by cargo".
- **A manager that is excluded, skipped or waits for your decision doesn't stop the tool.** The program was found, and piece 1 has the same rule (L3). The plan says that new shells may not find it.
- **It says what has to load, and nothing about who installed it.** `Source` stays empty.

Of your 34 tools it concerns only `sd`, and you'd notice nothing: cargo and rustup load already. Tools that were set up before this piece get the note the next
time they're set up, or with `Install-DFTool <tool> -Redo`.

### E12. `Install-DFTool` takes Windows' empty `python.exe` for Python (T-114)

On a fresh Windows, `Initialize-DFTool python` will say that Python isn't installed and name `Install-DFTool python`. Today that one answers "nothing to install".

| Option | For | Against |
| --- | --- | --- |
| **Fixed first, for `Install-DFTool` and for a new shell** _(selected)_ | The commands agree, and the advice works | It touches the code that runs when a shell opens, so its time has to be measured |
| Only for `Install-DFTool` | Nothing changes when a shell opens | A new shell still sets Python's variables when there is no Python |
| Later | A smaller piece | The new command sends people to one that does nothing |

T-114 has two more cases, and they go with it:

- **An empty module folder,** which an uninstall can leave: the module isn't installed.
- **A program in a `PATH` folder in quotes:** it's installed, and PowerShell can't find it there. A new shell no longer loads it, and `Install-DFTool` says what to correct instead of installing a
  second copy.

After this, the status, both commands and a new shell agree on what counts as a program. They still look in their own way: a new shell has to be fast, and never says "unknown".

## What changes for you

| You do | Today | After |
| --- | --- | --- |
| `Initialize-DFTool hexyl` | No such command | Hexyl is adopted, nothing is installed, and this shell is as it was |
| `Get-DFToolStatus -Installed -Unmanaged` | "can be set up: Install-DFTool btop" | "can be adopted" |
| `Get-DFToolStatus lsd`, set up and not in `Tools` | Nothing about what you can do | "to use it here: Register-DFTool lsd" |
| `Install-DFTool hexyl -WhatIf` | Prints nothing at all | "No configuration changes needed: hexyl" |
| `Install-DFTool PSFzf`, with fzf here and not set up | PSFzf is set up and can't load | Both are set up |
| `Install-DFTool television`, with channels already there | Downloads them again | Leaves them as they are |
| `Install-DFTool docker -UseDefaults`, after you skipped it | Uses your data after all | Left alone |
| `Install-DFTool PSFzf -Existing Follow` | Also decides for fzf | Only for PSFzf |
| `Install-DFTool python` on a fresh Windows | "nothing to install" | Offers to install Python |
| A new shell | | The same tools. Its notice names the new command |

- **Results for scripts:** with `-PassThru`, each tool has `Tool`, `Result` and `Detail`, as from `Install-DFTool`. New results: `Adopted`, `Missing` (not installed), `Unknown` (E9) and `NeedsDownload` (E2).
- **Running it twice** changes nothing the second time, and says "already managed".
- **The guide:** getting started will lead with it: look at what you have, preview, adopt, add to `Tools`.

## Tests

| Case | Expected |
| --- | --- |
| Every case below | No package manager is started: a stand-in fails the test if one is |
| Two tools here, one missing | Two adopted, one reported, nothing installed. A second run changes nothing, not even the record |
| `-WhatIf`, also with nothing to change | A line for every tool. No file, variable or record changes |
| The same tools by position, with `-Name`, and piped as names, as status objects, and as other objects with a `Name` | The same files, the same record and the same new shell |
| Thirty tools piped in | One plan, one question |
| An empty list piped in | Nothing is adopted, and it says so |
| Files, folders, processes and commands piped in, one of them named `bat` | The command stops, and nothing is adopted |
| A piped status object that is old, or was changed by a script | What is on the PC decides, not the object |
| `+manual` in `Tools`, and a tool is adopted | It isn't loaded for that reason |
| `+managed` in `Tools` | New shells load it |
| A tool you installed by name; one DotForge installed | It stays so; its `Source` stays |
| A tool outside your selection | No new shell loads it |
| A tool you adopted, then put in `Tools`, and taken out | `-Prune` doesn't offer it |
| A skipped tool, by each way of passing it; with `-UseDefaults`; with `-Confirm:$false`; with `-Existing` | Left alone three times; adopted as answered |
| A skip from the config, and then another `ExistingData` | The config as it is now decides |
| A named tool that needs a skipped one, with `-Existing` | The skipped one stays so, and the named one waits |
| A tool DotForge installed, managed and complete, in the list again | `Source`, the reason, and what `-Prune` offers stay the same |
| A helper you adopt by name | It's there for itself from then on |
| `PATH`, variables, aliases, functions, roles and loaded tools, before and after: success, your no, a failing step, an unexpected error, Ctrl+C, `| Select-Object -First 1` | The same |
| The same, for a tool that was loaded already | The same |
| The status right after, and `Register-DFTool` right after | Managed and not loaded; it loads |
| Television: without channels, with channels, in `SkipSetup` | Left alone, and it names the other command; adopted; adopted |
| Television's channels are deleted after the plan | No download, and it's backed out |
| `-Confirm`, also with `-UseDefaults`, and with nobody to answer | One question; nothing changes without an answer |
| The run is cut off after some of the tools | Those are complete: what they need, and who asked for them, was written together with "ready" |
| Coreutils with a choice in `Commands` | Its commands are switched, and no package manager could have run |
| A setup script that starts a program nobody has judged | The test that goes through them fails |
| PSFzf with fzf: each row of the table in E3 | That row |
| Two tools that need fzf; a tool whose needed tool needs another | fzf once, before both; all three, in order |
| The needed tool fails | Both are as before, and the second isn't called set up |
| The needed tool needs a download | No download, and nothing half set up |
| fnm without a default Node | Set up, needs action, and Node isn't installed |
| `tldr.exe`, and nothing says whose | Neither tealdeer nor tlrc is changed |
| Each row of the table in E9 | That message, and no changes |
| The program is replaced, or removed, between the plan and your yes | That tool is left alone, and the others go on |
| Existing data: followed, kept apart, skipped, undecided | As with `Install-DFTool` |
| A cut-off setup; a cut-off installation beside it; each with `-WhatIf` | Put back; stops before either is touched; nothing changes |
| `sd` in cargo's folder: cargo set up, not set up, excluded | Cargo and rustup load with it; are set up too; aren't, and it says so. `Source` is empty each time |
| A program in two managers' folders; node and an npm program in one folder | No note; each gets its own manager |
| Settings from the file, and others from `-Config` | The last lines follow the ones in use, and name that place |
| Each situation in the table in E4 | That command, in the notice, the status and the summary |
| Windows' empty `python.exe`; an empty module folder | Not installed, for the status, both commands and a new shell |
| A program in a `PATH` folder in quotes | Installed, and no new shell loads it. Both commands leave it alone, and say what to correct |
| A config with a mistake in it | Nothing changes |
| Startup time before and after | No difference that can be measured |
| In the virtual machine | A PC with tools from scoop, winget and cargo, adopted from the list. Then new shells |

## Later

- **Piece 4, release:** the opposite of adopting. DotForge undoes what it set up, and your program stays. Together they let you try DotForge on a PC you've used for years, tool by tool, and change your mind without
  reinstalling anything.
