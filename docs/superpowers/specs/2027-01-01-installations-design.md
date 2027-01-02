# Seeing and choosing installations

**Status:** approved on 2027-01-01, with your refinements from both reviews worked in. Built in four stages, by the [plan](../plans/2027-01-01-installations.md). Stage 5.1 is finished. For stage 5.2, [what the package managers know and do](2027-01-02-package-managers-investigation.md) is known since 2027-01-02.

**Piece 5** of [the tool lifecycle](../../tool-lifecycle.md): see the installations of a tool, which one is in use, and which package manager looks after each. Update or uninstall a particular one. What was settled before is in
[the investigation](2027-01-01-installations-investigation.md) and [the corrections](2027-01-01-install-notes-design.md).

**The idea behind it:** what DotForge finds, what it tells you and what it then does are about the same program. When it isn't clear which one you mean, it says so before it changes anything.

## Still open

**N14 is next:** the investigation is finished, and building stage 5.2 waits for your answer.

| | What | Before |
| --- | --- | --- |
| [N14](#n14-a-package-without-a-program) | For which packages it applies, and when a deleted folder counts as an empty one | 5.2, **now** |
| [N15](#n15-something-that-can-never-be-undone) | How you end a cleanup that can't be finished, without giving up the installation you use now | 5.3 |

## What was wrong until now

Found while checking your points, and corrected by this piece:

- **`Install-DFTool -Via` falls back in three cases.** When the tool is here from somewhere else, it warns and adopts that one. When the source doesn't have the tool, or its package manager is missing, it installs from another source ([N2](#n2-how-you-say-which-one-you-mean)).
- **An update can note the wrong program.** DotForge notes whichever copy changed, and repairs "the tool". With two installations that can be the other one ([N4](#n4-updating)).
- **Two rows in the corrections (C5) let an uninstall go on without knowing which program it is.** Of the 12 programs DotForge can't place on this PC, one is left, and DotForge doesn't update or uninstall that one anyway ([N5](#n5-what-dotforge-knows-about-an-installation)).
- **A command that takes nothing from a pipeline runs all the same.** `Get-DFToolStatus -Adoptable | Sync-DFTool` shows an error for each tool, and then syncs everything your config asks for. An empty pipeline does the same, without an error ([N13](#n13-installations-in-a-pipeline)).

## What it's for

You have two curls: one from Windows, which your shell uses, and one from scoop. Today DotForge gives you three answers that don't fit together:

| You ask | Today | After |
| --- | --- | --- |
| `Get-DFToolStatus curl` | Shows Windows' curl, and doesn't mention the other one | Shows both, and which is in use |
| `Update-DFTool curl` | "Everything is up to date". That's about scoop's, which you don't use | Is about the one you use |
| `Remove-DFTool curl` | Proposes uninstalling scoop's | Explains, and names the command for scoop's |

| You want to | You type |
| --- | --- |
| See how curl is doing, and every curl that was found | `Get-DFToolStatus curl` |
| See each installation of curl by itself | `Get-DFToolStatus curl -Installations` |
| See every installation that was found | `Get-DFToolStatus -Installations` |
| See which tools are here more than once | `Get-DFToolStatus -Multiple` |
| Update the curl you use | `Update-DFTool curl` |
| Update or uninstall scoop's | `Update-DFTool curl -Via scoop`, `Remove-DFTool curl -Via scoop` |

**With one installation of a tool, you notice almost nothing.** Two things get better: DotForge knows more often which program an update or uninstall is about, and uninstalling the last one cleans up as a release does.

**Not part of this:** changing which installation is in use (piece 7), naming a package (piece 6), and managing the versions inside a version manager such as fnm or uv.

**It would be a failure if** it updated or uninstalled another installation than the one you meant, if it fell back to another one without being asked, if it guessed, if the status became slow or started a package manager, or if uninstalling
one installation took away something that another one or your data needs.

## What this PC shows

Looked at on 2027-01-01, without changing anything. GnuPG was left out.

| Tool | In use | Also here |
| --- | --- | --- |
| curl | 8.23.0, part of Windows | scoop's 8.24.0_5 |
| PSReadLine | 2.4.5, part of PowerShell 7 | 2.0.0, part of Windows |
| 7zip | scoop's 26.07 | No second 7-Zip, but the `7z.exe` of another app, NanaZip |

So two of 110 tools are here more than once, and only for curl is there anything to choose.

**For 12 programs DotForge can't say for certain which package they belong to.** Here is what would settle each. I compared the first seven by hand, and looked at the source of the answer for the rest:

| Tool | What connects it to its package |
| --- | --- |
| coreutils, docker, git, komorebi | winget names the entry in Windows' list of programs, and that names the folder |
| gh | The same entry, and Windows Installer's own list of files |
| rustup | The same entry: its uninstall command is the program itself |
| powershell | winget names the Windows app, and so does the file that starts it |
| glances | uv says which file it made for it |
| herdr | Its record names the place its installer script uses. Today DotForge doesn't follow the link there |
| openssh, sshd | Windows' own folder for that optional feature |
| python | Nothing yet. It's one of uv's Pythons, and uv looks after those |

**I have to correct the investigation here.** It said that starting winget wouldn't help with ordinary installers. Since winget 1.28 it does. It still can't say who installed a program, but it says which one it would update or uninstall.

## What you see

**One tool:**

```text
PS> Get-DFToolStatus curl

Name                : curl
State               : Active
Path                : C:\WINDOWS\system32\curl.exe
Installations found : in use   8.23.0     part of Windows   C:\WINDOWS\system32\curl.exe
                               8.24.0_5   via scoop         ~\.local\share\scoop\apps\curl\current\bin\curl.exe
Detail              : a new shell will load it
```

**Installations as rows:**

```text
PS> Get-DFToolStatus curl, git, 7zip -Installations

Tool  Version   Part of   Via    In use  Path
----  -------   -------   ---    ------  ----
curl  8.23.0    Windows          Yes     C:\WINDOWS\system32\curl.exe
curl  8.24.0_5            scoop  No      ~\.local\share\scoop\apps\curl\current\bin\curl.exe
git   2.56.1              ?      Yes     C:\Program Files\Git\cmd\git.exe
7zip  26.07               scoop  Yes     ~\.local\share\scoop\apps\7zip\current\7z.exe
7zip  ?         NanaZip          No      ~\AppData\Local\Microsoft\WindowsApps\7z.exe  (another product)
```

`Part of` names what it came with. `?` means not known without asking a package manager, and the status never starts one. An empty `Via` means that no package manager looks after it.

**Updating:**

```text
PS> Update-DFTool curl

curl wasn't updated. The one you use, C:\WINDOWS\system32\curl.exe, is part of Windows and is updated with it.
You also have curl from scoop. To update that one:
  Update-DFTool curl -Via scoop
```

**Uninstalling:**

```text
PS> Remove-DFTool curl

Nothing was uninstalled. The curl you use, C:\WINDOWS\system32\curl.exe, is part of Windows, and DotForge can't uninstall it.
You also have curl from scoop. To uninstall that one:
  Remove-DFTool curl -Via scoop
```

**A choice that can't be honored:**

```text
PS> Remove-DFTool curl -Via winget

Nothing was uninstalled: no curl from winget was found.
scoop has one: Remove-DFTool curl -Via scoop
```

**Finishing a cleanup:**

```text
PS> Remove-DFTool delta

DotForge: finish cleaning up

  delta   scoop uninstalled delta 0.26.3 on 2027-01-02
          undo   ~\.config\delta\catppuccin.gitconfig   (access was denied then)

  Nothing will be uninstalled.
```

## What an uninstall cleans up

The same code and the same rule as for a release: only what DotForge made, that's unchanged, and that nothing needs. Where this table says "as a release", there is no second rule.

| Thing | The last one goes | Another one stays |
| --- | --- | --- |
| Links to files, DotForge's files in your config folders, its line in your git settings | As a release | Stay |
| What is about the program itself: DotForge's files beside it, its folder first on `PATH`, git's path to it | Undone | Undone if it's about the one that goes |
| A variable for desktop apps that leads to your settings or data | As a release: stays while the place is there or can't be checked | Stays |
| A folder on your account's `Path` | As a release: goes only when the folder is really gone | The same |
| Links to folders | As a release: stay | Stay |
| Default config files, your settings, data and history | Stay | Stay |

**I had the third row wrong.** I wrote that no program reads those variables any more. DotForge can't know that: another program can, or one it didn't find, or the same one after you install it again. R1 from the release spec holds here too.

**When the one in use goes and another stays,** the tool waits until you adopt the other one, as since the corrections. An uninstall that fails changes nothing in how the tool is managed.

## Decisions

| | Decision | Status | Choice |
| --- | --- | --- | --- |
| N14 | A package without a program | recommended, needs your answer before 5.2 | Approved in principle. Only for packages without an installer. A deleted folder counts only with proof |
| N15 | Something that can never be undone | recommended, needs your answer before 5.3 | `Remove-DFTool` tries again, and then asks whether to leave it for good |
| N1 | How you see installations | selected | `-Installations` says what you get, filters say which. `-Multiple` is a filter |
| N2 | How you say which one you mean | selected | `-Via`. It's honored or declined, and never replaced by another one. A package manager's name means that package manager |
| N3 | Uninstalling without saying which | selected | Only the one in use, and only when nothing is unclear |
| N4 | Updating | selected | The one in use. Others are shown, and updated with `-Via`. It stops when it isn't known which program would be updated, or when that changed since the plan |
| N5 | What DotForge knows about an installation | selected | Three separate facts: which program it is, who looks after it, and who installed it |
| N6 | What counts as an installation | selected; how to tell programs in one folder apart is proposed | What can be found quickly. Called "found", because there can be more. Programs in one product's folder are one installation only when that product is the tool |
| N7 | What DotForge notes | selected | No list of installations |
| N8 | What it remembers after the last one is gone | selected | What you decided, and what isn't finished |
| N9 | A cleanup that fails after the uninstall | selected | It can be finished later, and that never uninstalls anything |
| N10 | Programs that come with another one | selected | Named when they're in use or managed. The uninstall stops when a managed tool uses one |
| N11 | Gpg4win, which brings GnuPG | selected | Tried in the virtual machine first. Built only if the two can be told apart |
| N12 | How it's built | selected | Four stages, each finished and tried before the next |
| N13 | Installations in a pipeline | selected | Rejected with an explanation, until piece 7 |

### N1. How you see installations

| Option | For | Against |
| --- | --- | --- |
| **`-Installations` gives a row for each installation. Filters choose which, and `-Multiple` is one of them** _(selected, yours)_ | One question per switch, and they can be combined | Without a filter the list is long: about 90 rows here |
| `-Installations` shows only tools that are here more than once (my draft) | Short, and the usual reason to look | The name promises more than it gives. You'd have to know the exception |
| A command of its own | One kind of row per command | One more command to know |

- **Combining works as you'd expect:** `Get-DFToolStatus -Multiple -Installations` gives the installations of tools that are here more than once, and `-Managed -Installations` those of managed tools.
- **`-Multiple` doesn't count another product's program,** so 7zip isn't in it.
- **Scripts get the same facts:** every status row has `Installations`, a list of the same objects that `-Installations` returns, also when there is one or none. How it looks on screen has no influence on it.
- **One more second at most.** Looking took 0.5 seconds for all tools here, and next to nothing for one.

### N2. How you say which one you mean

| Option | For | Against |
| --- | --- | --- |
| **`-Via scoop`** _(selected)_ | The word you know from `Install-DFTool` | Can't tell two from the same package manager apart |
| `-Path <program>` | Always exact | Long. A package is uninstalled and not a path. It fits piece 7 |
| A number from the list | Short | The list can have changed since you saw it |

**An explicit choice is honored, or declined with an explanation.** DotForge never goes over to another installation because the one you named isn't here, isn't clear or isn't suitable. That holds for every command with `-Via`:

| You type | Today | After |
| --- | --- | --- |
| `Install-DFTool curl -Via scoop`, and curl is here from elsewhere | A warning, and it adopts the other one | Declined. To adopt the one that's here: `Initialize-DFTool curl` |
| `Install-DFTool jq -Via choco`, and Chocolatey isn't here | Installs from another source | Offers to install Chocolatey, as it does when no source is possible, or declines |
| `Install-DFTool gh -Via npm`, and npm has no such package | Ignores it | Declined, and names the sources that have it |
| `Update-DFTool` or `Remove-DFTool` with `-Via` | | That one, or declined |

- **A package manager's name means that package manager.** npm, pnpm and bun install the same packages, and `-Via npm`, `-Via pnpm` and `-Via bun` each use the one you named. When it isn't here, it's offered or declined, and another one never takes over. You don't need to know
  that npm is also the name of the place the packages come from.
- **A name that is only a source,** such as `-Via crates` or `-Via pypi`, leaves the package manager to DotForge. For an install the plan names it. For an update or uninstall it's the one that has the tool, and when two have it, it's declined and both are named.
- **Two from the same package manager** are declined, and both are named.
- **`InstallVia` in your config stays a wish** for the next install, as you decided. It may be passed over, with an explanation.

### N3. Uninstalling without saying which

| Option | For | Against |
| --- | --- | --- |
| **Only the one in use, when that can be uninstalled. Otherwise it explains and names the command** _(selected, yours)_ | All three commands are about the same program. Nothing goes that you didn't think of, also in a script | One more command in a rare case |
| The only one that can go, whichever it is (my recommendation) | One step for curl | The command that said "the curl you use" before is suddenly about another one. With confirmation turned off, nobody would notice |

**My assessment:** I gave too much weight to the saved command. My reason was that the plan says which one goes. But a plan only protects you if somebody reads it.

| What was found | `Remove-DFTool curl` |
| --- | --- |
| One installation, and it's clear which package it is | Goes on, as now |
| Several, and more than one can be uninstalled | Stops, and names a command for each |
| Several, and only one that isn't in use can be uninstalled | Stops, explains, and names the command |
| Several, and only the one in use can be uninstalled | Goes on, with the usual plan and question |
| Several, and it isn't known which is in use | Stops, and names them |
| None that DotForge can uninstall | Stops, and says what each is part of |
| It isn't clear which program the package is | Stops, and says how to do it with the package manager |
| `-Via` is given | Only that one, or declined |

- **`-Force` changes none of this.** It's only for tools that others need, as now.
- **`Sync-DFTool -Prune` is an offer, and stays as it is:** only a package that DotForge noted when it installed it, whose program is there and unchanged, and never without a person's yes.

### N4. Updating

**I take back "an update takes nothing away".** It can replace and delete files, move a program and change settings, and DotForge's own repairs exist because of that. So the same rule holds as for uninstalling: first it has to be clear which program it is.

| You type | What is updated |
| --- | --- |
| `Update-DFTool` | Nothing. The table has your active tools, and a row for each other installation found that has an update |
| `Update-DFTool curl` | The one in use |
| `Update-DFTool -All` | Your active tools, each the one in use |
| `Update-DFTool curl -Via scoop` | Scoop's |

**Two things that can be unknown, and they're treated differently:**

| Not known | Example | Then |
| --- | --- | --- |
| Whether there is a newer version | cargo can't say beforehand | Goes on, as now: the package manager finds out |
| Which program would be updated | An older winget, and a program from an ordinary installer | Stops, and names the package manager's own command |

**Updating one that isn't in use runs its package manager, and nothing else.** It can't:

- replace what DotForge noted about the program in use, or about who installed what
- set up, repair or load the tool again
- change what the tool needs to load
- change git's or another program's settings
- make a released tool managed again

**Right before each update, DotForge looks again,** as it does before an uninstall. An installation that disappeared, is another one now, or can no longer be told apart isn't updated, and you're told what changed. With several tools, each group is looked at right before its package
manager starts, because the one before may have changed something. The others go on.

Each of these has a test. Afterwards DotForge looks once whether the one in use is still the same file. If it isn't, you're told, and nothing is repaired.

**What DotForge notes about a program it installed is only renewed when that very installation was updated,** whether it's in use or not. Otherwise the note would end up on a program it never installed.

### N5. What DotForge knows about an installation

**Three facts, and none of them proves another.** That holds for the data, for every message, and for the code that decides:

| Fact | Example |
| --- | --- |
| Which program it is | This `git.exe` is the one in `C:\Program Files\Git` |
| Who looks after it | winget can update and uninstall it as `Git.Git` |
| Who installed it | DotForge did, with winget |

**What an installation tells you:**

| Property | What it tells you | Fact |
| --- | --- | --- |
| `Tool` | Which tool it provides | |
| `Version` | Which version it is | Which program |
| `Path` | Where it's found | Which program |
| `Paths` | Every path that leads to it, with `Path` first | Which program |
| `Program` | The file that runs, when `Path` is a link or a launcher | Which program |
| `PartOf` | Which other product it came with | Which program |
| `OtherProduct` | Whether it only has the tool's file name, and is something else | Which program |
| `Via` | Which package manager can manage it | Who looks after it |
| `Package` | What it's called there | Who looks after it |
| `Source` | Where DotForge installed it from, when it did. Empty means that DotForge has no record of it, and `$null` that its note fits several installations | Who installed it |
| `InUse` | Whether DotForge uses this one | |
| `Resolved` | Whether this shell finds this one | |
| `Detail` | What can't be told, and why | |

`InUse` and `Resolved` are explained in [N7](#n7-what-dotforge-notes). `Via` is the one to filter by when you want scoop's, because `Source` is only about what DotForge installed.

**They're copies.** Changing one that you got, or the list it's in, changes nothing in DotForge: not what it does next, not what it remembers, and not which installation it uses.

**How `Via` is known:**

| It's | Known from | In the status |
| --- | --- | --- |
| In a package manager's own folder (scoop, npm, cargo, winget's folders, …) | The folder | Yes |
| The unchanged file DotForge noted when it installed it | The note | Yes |
| At a fixed place: an installer script's, or a Windows feature's | The tool's record | Yes |
| From an ordinary installer that winget knows | winget's entry in Windows' list | `?`, and known when you update or uninstall |
| A program that uv started for you | uv's own list | `?`, the same |
| Part of Windows, PowerShell or another installation such as Git | The folder | Empty: it's updated with that |

| Option | For | Against |
| --- | --- | --- |
| **The status uses what it can see. An update or uninstall also asks the package managers** _(selected)_ | The status stays quick. When it matters, DotForge knows | `?` for git and docker, where asking would tell |
| The status asks too | No `?` | 25 seconds here |
| Only folders and notes, as now | Nothing new to rely on | 11 programs here couldn't be updated or uninstalled any more |

**What counts is winget's answer, and not its version.** The details came with winget 1.28. An older one doesn't give them, and a newer one can give an answer that is incomplete, garbled or fits two programs. In each case DotForge knows too little, stops, and names winget's own
command. When the details aren't supported at all, it adds that a newer winget helps.

### N6. What counts as an installation

| Option | For | Against |
| --- | --- | --- |
| **What this shell or a new one finds, what's in the package managers' folders, and the places a tool's record names** _(selected)_ | Quick, and everything it shows can be used | A copy somewhere else isn't seen. So it says "found", and never "all" |
| The whole disk | Complete | Minutes, and hundreds of copies inside other programs |

- **Several ways to one program are one installation:** two folders on `PATH`, a link, an alias, or a launcher and the program it starts. `Paths` has all of them. A launcher that can't be followed is a row of its own, and says so.
- **Several packages for one program are one installation,** and never a reason to uninstall both.
- **Two places are two installations,** also with the same version or the same files. Nothing is merged because it looks the same.
- **A Windows app is one installation.** Windows puts an empty file for it in one folder, the same file in a folder named after the app, and the program itself in a third. PowerShell from the Store can have all three on `PATH`.
- **Several programs of one installation are one installation** _(selected, with your clarification)_. An installation can have several programs, paths, launchers and ways in, and `Paths` keeps every one that was found. Git has a `git.exe` in `cmd` and one in `ucrt64\bin`, and a shell can find both.
- **The same product name or the same folder isn't enough for that.** MSYS2 has packages of its own in one product folder, and two of them can each bring the same tool. When the package, who it's for, its version, its architecture or other good evidence says that they're separate, they stay separate.

**How DotForge tells the two apart** _(proposed)_:

| Option | For | Against |
| --- | --- | --- |
| **By whose folder it is.** Two programs in one product's folder are one installation only when that product is the tool itself, and version and architecture don't differ _(proposed)_ | Right for Git and for MSYS2. Needs nothing from the package manager | Two rows for a tool that one package really brings twice into another product's folder |
| By what the files say | Simple | Wrong: MSYS2's three openssl say exactly the same |
| By the product's own list of packages | Exact for MSYS2 | DotForge would have to know how each such product keeps its list |

In Git's folder, two `git.exe` are one Git. In MSYS2's folder, two `jq.exe` are two, because MSYS2 isn't jq. The same goes for a package: scoop's `git` is one, and two jq in scoop's `msys2` are two. When it's unclear, they stay two, because too many rows do less harm than a merged one.
Stage 5.1 still goes by the folder alone, so it shows MSYS2's jq once. Stage 5.2 corrects it.

**More rules:**

- **Two versions of a package are two.** A hard link in a second folder looks like a second copy.
- **The same file name isn't the same product.** NanaZip's `7z.exe` is shown as part of NanaZip, and `OtherProduct` is true for it. It can't be updated, uninstalled or adopted as 7zip, and when it's the only one, 7zip isn't installed. A Windows app counts as a tool only when the tool's record names
  that app. Piece 6 decides what NanaZip is.
- **A place that can't be reached isn't empty.** The status then says that there may be one on that drive.
- **Left out unless your shell finds them:** programs inside another installation (Git has nine of our tools), older versions that scoop keeps, and versions in a version manager.

### N7. What DotForge notes

| Option | For | Against |
| --- | --- | --- |
| **No list of installations. What's here is looked at each time** _(selected)_ | Can't be out of date. Older notes stay valid, and nothing has to be carried over | Room for one installation that DotForge made. Enough until it can install a second one |
| A list in DotForge's record | Ready for piece 7 | Wrong as soon as you change something without DotForge |

The principle behind it is now in [the lifecycle](../../tool-lifecycle.md#where-each-answer-comes-from): what you want is in your config, what's here is looked at, and the record has what DotForge did and what you decided on this PC.

**The one DotForge uses, and the one this shell finds, are two facts.** DotForge uses the one whose folder it puts first for that tool, and otherwise the first a new shell finds. This shell can find another one, for example when it was opened before a change.
The status then names both. When there's only one, and it's found once its package manager has loaded, that's the one in use, also before. One that no shell finds isn't in use. Updates and uninstalls go by the one DotForge uses. Piece 7 will also have to note the one you chose, so that it survives a change of `PATH`.

### N8. What it remembers after the last one is gone

When the last one is gone and everything is cleaned up, installing the tool again sets it up completely.

| What | After the last one is gone |
| --- | --- |
| Which installation it was, and that DotForge installed it | Forgotten |
| That it was set up, and what it needed to load | Forgotten |
| Your settings and data | Stay |
| That you released the tool | Kept |
| Your answers about existing data | Kept while that data is there. Installing the tool again doesn't ask again |
| A cleanup that isn't finished | Kept until it is |

| Option | For | Against |
| --- | --- | --- |
| **As in this table** _(selected, yours)_ | A new installation is complete, and your decisions hold | A setup script runs again |
| Nothing but a release (my draft) | Simple | You'd answer the same question twice |
| Everything about the setup stays, as now | Setup isn't repeated | After a cleanup the tool would never get its links and git line back |

**Setup running again is safe. I read all nine setup scripts:** each only adds what's missing, and none deletes or replaces anything of yours. What they can do is add something again that you had taken out yourself, such as delta's line in git, one of three settings for
Claude Code, or a channel of television's. The plan names that before you agree. A test will run each script twice, and with files of yours in the way.

**What stayed is yours.** The next setup finds it like any file that was there, and doesn't claim it, also when it's identical to DotForge's.

### N9. A cleanup that fails after the uninstall

An uninstall can't be taken back because a file couldn't be deleted afterwards. So the rest of the cleanup goes on, DotForge notes what's left, and `Remove-DFTool` finishes it later.

| Option | For | Against |
| --- | --- | --- |
| **It can be finished later. That never uninstalls anything** _(selected)_ | Nothing is forgotten, and your yes counts only for what you saw | If you also want to uninstall another one, you need a second command |
| Finish and uninstall in one go | One command | It's the danger you described |
| Everything is put back, as a release does | One rule for both | It would set up a program that is gone |

**The rule: while a cleanup for a tool is unfinished, `Remove-DFTool` starts no package manager for it.** It doesn't matter what it finds, or whether you turned confirmation off.

**How it works:** before the package manager starts, DotForge notes what you agreed to: the package, the program, and what would be undone. Each thing is crossed off when it's done. Later it looks at everything again, with the same rules as the first time:

| What it finds later | What `Remove-DFTool` does |
| --- | --- |
| The program is gone, and nothing else is here | Undoes what's left |
| Another installation is here, or the tool was installed again | What belongs to the tool stays from now on. Only what's about the program that went is undone. The other one is named, with the command to uninstall it afterwards |
| You adopted the tool again | The same. What the new setup uses is its own |
| Something was changed, or something needs it now | It stays, and is named |
| It's already gone, because you deleted it yourself | Crossed off |
| It still can't be undone | It stays noted, and you're told why and how to do it yourself |
| The window was closed before the package manager was done, and the program is still here | Nothing is uninstalled. What had to be undone before the uninstall, such as a service, is put back. Then the note ends, and it says that the command can be given again |

- **With `-Via` for another installation,** it declines: first finish the cleanup, then uninstall. It names both commands.
- **`Install-DFTool` and `Initialize-DFTool` go on working.** They cross off what the new setup uses, and undo nothing of the rest.
- **`Reset-DFTool`** takes it over: what's left is in its plan, by the same rules. Releasing a tool also ends its cleanup, and names what stayed.
- **Something that can never be undone** doesn't block the tool for good: [N15](#n15-something-that-can-never-be-undone).
- **`Get-DFToolStatus` says it** as long as something is left, and a new shell doesn't look for it.

### N10. Programs that come with another one

| Option | For | Against |
| --- | --- | --- |
| **The plan names those that are in use or managed. When a managed tool that stays needs one, the uninstall stops** _(selected)_ | You know what disappears, and nothing that DotForge looks after breaks | |
| Only naming them (my draft) | Simple | A tool that needs Git's less would stop working, with a line in a plan as the only warning |

- It's the protection that exists for tools that need each other, with the same way out: name both, or `-Force`.
- **Another installation only counts when the tool that needs it uses that one already.** Then nothing changes for it, and the uninstall goes on. A program with the same name somewhere else proves nothing: it can be too old, or a shell may never find it.
- **If the tool would have to use another one from now on,** the uninstall stops and says so: which tool, which program it uses today, and which other one is here. Choosing another one is piece 7. Until then there are the two ways out above.
- They're never updated or uninstalled by themselves: "less is part of Git, and is updated with it".

### N11. Gpg4win, which brings GnuPG

Tried in the virtual machine with throwaway keys. For each row: which programs, packages, git settings and files are there afterwards, and what happens to Kleopatra and the other parts of Gpg4win.

| Installed | Then |
| --- | --- |
| Only Gpg4win | Uninstall it |
| Only GnuPG | Uninstall it |
| GnuPG, then Gpg4win | Update each. Uninstall each, from a fresh start |
| Gpg4win, then GnuPG | The same |

| Option | For | Against |
| --- | --- | --- |
| **Built only if the trials show how to tell these apart. Otherwise it goes on refusing, and the guide says why** _(selected)_ | Nothing is uninstalled on an assumption | Perhaps `Remove-DFTool gnupg` never works, and you use winget |
| The record says that Gpg4win brings GnuPG, so both go (my draft) | Simple | Two packages in a list don't show that both may go |

Your GnuPG and your keys aren't part of this. Stages 1 to 3 don't wait for it.

### N12. How it's built

| Stage | What you have then |
| --- | --- |
| 5.1 See | The status shows the installations found, and scripts can use them. Nothing on the PC can change because of it |
| 5.2 Choose | `-Via` for updating and uninstalling. Updates and uninstalls are about the one in use, and stop when it isn't clear |
| 5.3 Clean up | Uninstalling cleans up like a release, and an unfinished cleanup can be finished |
| 5.4 Gpg4win | `Remove-DFTool gnupg` works, if the trials allow it |

Each stage is reviewed, tried, merged and pushed by itself.

### N13. Installations in a pipeline

You'd like this to work one day:

```powershell
Get-DFToolStatus curl -Installations | Where-Object Via -eq 'scoop' | Update-DFTool
```

| Option | For | Against |
| --- | --- | --- |
| **Every command that takes tools rejects an installation, and names the command to type. Piece 7 makes it work** _(selected)_ | It can't turn into "curl" by accident. Nothing has to be decided now | You type `-Via scoop` yourself |
| It works for `Update-DFTool` and `Remove-DFTool` now | Handy | Until now only names are taken from a piped object, because the rest can be old. An exception needs its own rule for what happens when the program changed in between. Piece 7 needs that anyway |

| Stage | What it does about pipelines |
| --- | --- |
| 5.1 | No command takes an installation for a tool. A command that takes nothing from a pipeline does nothing when something is piped into it, or an empty pipeline |
| 5.2 | `Update-DFTool` and `Remove-DFTool` take tools from a pipeline, together with the new rules about which installation is meant |
| Piece 7 | Installations in a pipeline |

- **An installation has `Tool` and no `Name`,** and commands recognize it by its properties. So no command takes it for a tool, also not after `Select-Object`, with a `Name` you add to it, or from a CSV or JSON file.
- **PowerShell doesn't show a command what was piped into it,** when it takes nothing from a pipeline. Such a command can't name the tool, and says how to type it: `Update-DFTool <name>`.
- **Where that ends:** once you take the name out yourself, as with `(Get-DFToolStatus curl -Installations).Tool`, it's the word "curl" like any other. DotForge can't see where it came from, and it means the tool.
- **The whole pipeline is collected and checked before anything is done.** One wrong object stops all of it. So does a list inside a list of names, which PowerShell hands over as blanks.
- **A switch that stands for its own list of tools takes none from a pipeline.** `Initialize-DFTool -Requested` means the ones your config asks for, so with something piped in it does nothing.
- **For another product's program, no command is suggested.** NanaZip's `7z.exe` has `Tool` 7zip, and a command for 7zip would be about another program.
- **An empty pipeline does nothing.** It never turns into what the command does without a name.

### N14. A package without a program

winget can go on listing a package whose program you deleted by hand. Three questions have to be answered apart:

1. **Which package is it?**
2. **Is its program really gone?**
3. **What would its uninstaller do?** An empty folder says nothing about that. An installer may have made services, shared parts, settings in the registry, variables, entries in menus, and files elsewhere.

| Option | For | Against |
| --- | --- | --- |
| **It can be uninstalled when all three are answered, and when you ask for it** _(selected in principle, with your conditions)_ | You can get rid of what's left in the list. Nothing else goes by mistake | One more case, and it will often decline |
| Always stops | One rule less | You use the package manager yourself |
| Goes on whenever no program is found, as now | Most convenient | "Not found" can also mean that DotForge looked in the wrong place, and the uninstaller can touch another installation |

**What the investigation showed** ([all of it](2027-01-02-package-managers-investigation.md#when-the-program-is-missing)):

| | You expected | Found | My recommendation |
| --- | --- | --- | --- |
| The program is missing, its folder has other files | Decline | winget refuses by itself when there's no installer. Others go on | Decline |
| The folder is empty and can be opened | Possible | Works, unless the uninstaller was in that folder | Possible, for packages without an installer |
| The folder was deleted | Needs more evidence | Of the packages without an installer, only winget's are still listed. The others are forgotten | Possible, with proof |
| The drive isn't connected | Decline | **winget says "Successfully uninstalled", and the program is still on the drive** | Decline |
| The network folder isn't available | Decline | Windows reports an error, so it can be told apart | Decline |
| The folder can't be opened | Decline | It can be told apart | Decline |
| It overlaps another installation | Decline | winget and Chocolatey can both manage one 7-Zip | Decline |
| No reliable folder is known | Decline | 68 of 228 entries on your PC name no folder, and 8 name one that isn't there | Decline |

**For which packages** _(recommended)_:

| Option | For | Against |
| --- | --- | --- |
| **Only those without an installer:** winget's own folders, scoop, npm, bun, uv and pipx _(recommended)_ | It's known what goes: the entry, and the package manager's own links. So your third condition is met | An MSI package stays in the list. DotForge names the command |
| MSI packages too | They worked in every case. Windows has the uninstaller, and a list of the package's files | An MSI can do more than remove its files, and DotForge can't see what. So the third question stays open |
| Every package | One rule | Can't work. An uninstaller that was in the folder is gone with it |

**A folder that was deleted** _(recommended)_. With the first choice above, this is only about winget.

| Option | For | Against |
| --- | --- | --- |
| **It counts as empty, with proof** _(recommended)_ | Deleting the whole folder is what people do | One more rule |
| It never counts | Simplest | The usual case is declined |
| It counts whenever Windows says "not found" | Simple | Windows says that about an unplugged drive too |

**The proof is all of this:**

- The package manager's own record names the folder.
- The folder is on the drive that Windows or your user folder is on. Another disk can have the same letter as the one that's away, and then it looks deleted.
- The folder above it can be opened, and it isn't in there.

**All of these have to hold, in both cases:**

- It's certain which package it is, and for whom it's installed. winget gives both entries the same name when a package is here for you and for the whole PC.
- No other package names that folder, or one inside it.
- No other copy of the tool was found that no package manager looks after. That one could be this package, moved.
- No managed tool needs it, and no other tool shares the package.
- You asked to uninstall this tool. `Sync-DFTool -Prune` never offers it.
- All of it is checked again right before the package manager starts.

**The plan says what it is:**

```text
DotForge found a package for ripgrep, but its program is missing.

  Package manager   winget, installed for you
  Package           BurntSushi.ripgrep.GNU
  Installation      ~\AppData\Local\Microsoft\WinGet\Packages\BurntSushi.ripgrep.GNU_…
  Program           missing, and its folder was deleted

winget will be asked to take this package off its list.
The link rg.exe in winget's folder Links stays. It leads nowhere.
```

**When it's declined,** it says which condition isn't met, and names the package manager's own command. Where that can't work either, because the uninstaller is gone, it names the two commands that do: installing it again with `--force`, and then uninstalling it. That was tried with Notepad++ and 7-Zip.

When another installation of the tool is here too, it counts as one of several, so you also need `-Via`.

**My assessment:** this is narrower than what you approved in principle. The reason is your third condition. For a package without an installer I can say exactly what goes. For an MSI I can't, although it worked each time. It can be added later without changing anything else.

### N15. Something that can never be undone

An uninstall went well, but one file can't be deleted: it's on a drive that no longer exists. You use another installation now, and DotForge manages it. You want the reminder to end, and the tool to stay managed.

| Option | For | Against |
| --- | --- | --- |
| **`Remove-DFTool` tries again, shows what still can't be undone, and asks whether to leave it for good** _(recommended)_ | It's your choice in the place where it comes up. No new command or switch, and your installation isn't touched | It needs somebody to answer. Without that it stays noted |
| A switch that forgets it | Works in a script | It only means something to somebody who knows that DotForge keeps a note |
| It ends by itself when you adopt another installation | Nothing to do | You'd never be told that something was left behind |
| Releasing the tool, as in N9 | Exists anyway | You'd give up managing the one you use. That's your objection, and it's right |

```text
One thing from the earlier uninstall can't be undone:

  D:\OldTools\delta\theme.gitconfig   the drive isn't there

You can try again later with the same command, or leave it where it is.
The delta you use now stays managed either way.

Leave it for good? [y/N]
```

- **It's only asked after another try,** and only about what failed in it. Enter means no.
- **Leaving isn't removing.** DotForge says "left in place", and never "removed" or "cleaned up". It goes on knowing what it left, where and when, and the status has it in the tool's details.
- **It's yours from then on.** If the drive comes back, DotForge treats the file like any it finds.
- With confirmation turned off, or nobody to answer, nothing is left for good.

## What changes for you

| You do | Today | After |
| --- | --- | --- |
| `Get-DFToolStatus curl` | One curl | Both, and which is in use |
| `Update-DFTool curl` | Updates scoop's | Says that Windows updates the one you use, and names the command for scoop's |
| `Remove-DFTool curl` | Proposes uninstalling scoop's | Explains, and names the command for scoop's |
| `Remove-DFTool gh` | "winget doesn't say where it put this", and goes on | Knows the program for certain |
| The same with winget before 1.28 | The same | Stops, and names winget's command |
| `Install-DFTool curl -Via scoop` | Adopts Windows' curl | Declined, and says why |
| `Remove-DFTool delta` | Leaves a file and a git setting, and names them | Undoes both, if DotForge made them. On this PC they're from before it noted that, so they stay |
| Installing a tool again after uninstalling it | Its setup isn't repeated | It's set up completely, and your files are left alone |
| A PC that has only NanaZip | DotForge offers to adopt 7zip | 7zip isn't installed |
| A new shell | | As long as before. Nothing here runs when a shell opens |

## Tests

No test starts a package manager. A stand-in answers, and reports errors as the real one does. The last column is your list.

| Case | Expected | |
| --- | --- | --- |
| Two curls, Windows' in use | Both are found, and the right one is marked. Every command is about that one | |
| Two paths to one installation | One installation, with both paths | 1 |
| Changing an installation you got, or the list it's in | Nothing changes in DotForge: the next status, update and uninstall are the same | |
| A launcher and its program, both on `PATH` | One installation. If the launcher can't be followed, two rows that say so | 2 |
| Two installations with identical files | Two installations | |
| Two packages for one program | One installation. Nothing is uninstalled | |
| The one DotForge uses isn't the one this shell finds | Both are named. Updates and uninstalls are about the first | 3 |
| NanaZip's `7z.exe`, with 7zip and without | Shown as another product. Never adopted, updated or uninstalled as 7zip | |
| A place nobody can look in | Said, and never taken for "none" | 9 |
| `Installations` of a status row, for none, one and several | Always a list of the same objects, whatever the screen shows | |
| Each row of N3's table, with `-Force`, and with confirmation turned off | As it says there | |
| `-Via` that can't be honored, for each command and each reason | Declined. Nothing is installed, adopted, updated or uninstalled | 4 |
| Updating one that isn't in use | Each point of N4's list, compared before and after | 5 |
| Updating it when DotForge had installed that one | Only the note about that one is renewed | 5 |
| No known new version; no known program | The first goes on, the second stops | 6 |
| A package manager that knows a program it didn't install | `Via` is set when it's asked, and `Source` stays empty | 7 |
| An installation that disappears, changes or becomes unclear between the plan and the uninstall or update | Nothing is done to it, and it says what changed. With several tools and package managers the others go on | 8 |
| `-Via npm`, `-Via pnpm` and `-Via bun`, each with and without the others here | The one you named, or declined. Never another one | 4 |
| An older winget, one in another language, one that fails, and a new one whose answer is incomplete, garbled or fits two programs | Stops where it has to. Nothing is guessed, and the version alone decides nothing | |
| A package whose program is missing: all of N14's conditions, and each one missing by itself | Only the first can be uninstalled, and only when it was asked for. `-Prune` never offers it | |
| A package without a program, on a drive that is away, or with another disk at the same letter | Declined. Neither counts as deleted | |
| Two programs in one product's folder: Git's, MSYS2's, and a package of scoop's | One when the product is the tool, and two otherwise. Every path stays in `Paths` | |
| A check for updates that fails, with each exit code | Named as failed, and never "up to date" | |
| Its folder holds other files, can't be opened, or belongs to several products; the package overlaps another installation | Declined, each with its reason | |
| A folder in Windows' list that is gone, or holds several products | No proof of anything | |
| Each row of the cleanup table, for both columns | As it says there | 12 |
| Something you changed, and something from an older note | Stays, and is named | |
| Each row of N9's table, for a failure at each step and a window closed at each step | As it says there. No package manager runs | 10, 11 |
| Uninstalling the last one, then installing it again | Set up completely. What stayed counts as found. Your answers still hold | |
| Each setup script, run twice, and with your files in the way | The second run changes nothing, and your files stay | |
| A managed tool needs a program that comes with Git | Uninstalling Git stops. It goes on when the tool uses another one already, and not merely because one is here | 13 |
| A released tool, updated with and without `-Via` | It stays released | 14 |
| An installation piped or passed to each command, as it is, selected, and from CSV and JSON | Rejected before anything is done | 15 |
| Something piped into a command that takes nothing, and an empty pipeline | Nothing is done. The command's default behavior doesn't start | |
| The same tools typed, from a group and from a pipeline | The same result | |
| `-WhatIf` | Nothing changes, DotForge's record included | |
| The time for a new shell, and for the status | A new shell as before. The status at most a second longer for all tools | |

**In the virtual machine:** curl from Windows and scoop, one tool from scoop and winget, tools from ordinary installers, a cleanup that fails and is finished with another installation there, winget before 1.28, without network and in another language, and the trials of N11.

## To check first

| Question | Answer |
| --- | --- |
| Is the part of winget's answer that DotForge needs the same in every language? | Yes, tried in English and German. Only the words before it change. Asked for Japanese and French, winget answered in English |
| How long does it take to find the product a file belongs to? | winget's details give the folder of every package in half a second. Windows Installer's list for one package takes 0.02 seconds |
| What does Chocolatey know about the ordinary installers it starts? | It notes the exact entry in Windows' list, with the folder and the uninstaller |
| Can the release code undo only what's about one installation? | Still to check, before stage 5.3 |

## Later

- **Piece 6:** naming a package, and whether NanaZip counts as 7-Zip.
- **Piece 7:** using another installation and remembering that choice, `-Path`, and installations in a pipeline.

**What both build on:** which tool it is, which installation, which package manager can manage it, and which one you decided to use are four independent facts.
