# Corrections before release: what DotForge notes, and what it uninstalls

**Status:** approved 2027-01-01, with your refinements worked in (C3, C5, C6). C8 to C11 are my proposals: they stand unless you object. C9 to C11 came up while building.

These come before [piece 4, release](2027-01-01-release-tools-design.md). They follow from M3 and M4 in the [investigation](2027-01-01-installations-investigation.md), and from your review of it. Where this fits in the whole
is in [The tool lifecycle](../../tool-lifecycle.md). The [plan](../plans/2027-01-01-install-notes.md) has the tasks.

## What it's for

Three things are wrong today:

1. **DotForge notes the source of what it installs, and not the package.** If a later DotForge names another package for that source, `Sync-DFTool -Prune` can offer to uninstall something DotForge never installed.
2. **`Remove-DFTool curl` only asks "curl?".** You have two, and it would uninstall scoop's, while your shell uses Windows' own. Afterwards DotForge treats curl as gone.
3. **DotForge's notes don't always say who made a change.** So they can call something of yours DotForge's, and a later version of DotForge can overwrite it.

**The rule behind all of it,** in your words: DotForge must earn the right to modify or remove something through knowledge of what it originally did. Finding something shows that it exists. Adopting a tool makes DotForge responsible for managing it. Neither
makes it DotForge's.

## What I found about who made what

| Change | Is it noted who made it? |
| --- | --- |
| A link | Not reliably: a link of yours that led to the right place was noted as made. And `Remove-DFTool` removed any link that points where DotForge expects |
| One of DotForge's files | **No.** A file that was there already and is the same counts as DotForge's. **A newer version then overwrites it** |
| delta's line in your git settings | **No.** It's noted whether the script added it or found it, as you saw |
| A git setting, such as `gpg.program` | Yes: only noted when DotForge wrote it. For commit signing, the old value is noted too |
| A variable or `Path` folder for desktop apps | Yes: what was there already is never noted |
| Commands turned off in Microsoft's coreutils | Yes, with what they were |

**It has happened on this PC.** delta's theme and two of carapace's files (`mdv.yaml` and `scoop.yaml`) were here at 14:10 on 2026-10-19. DotForge first set those tools up at 18:57 that day. The files came from your
dotfiles repository, which still has them. DotForge's notes list them with its own.

Nothing was lost by it. But it means that "still the same as DotForge's file" doesn't prove that DotForge made it. And had DotForge shipped a newer theme for delta, the one from your dotfiles would have been replaced without a word.

## Decisions

| | Decision | Status | Choice |
| --- | --- | --- | --- |
| C12 | A package you had before DotForge "installed" it | proposed | DotForge asks the package manager first. What was there stays yours |
| C8 | A file you replaced or moved, with the same content | proposed | The file's dates and its real place are noted too, so DotForge notices |
| C9 | When DotForge can't see whether another installation stays | proposed | Your settings stay, and it says why |
| C10 | What ends the waiting for an adoption | proposed | Only naming the tool |
| C11 | A package manager that doesn't answer | proposed | An uninstall that isn't certain stops |
| C3 | Noting who made each change, and what follows from it | selected | Made, found or unknown. Only what DotForge made is ever changed or removed |
| C1 | The package DotForge installed (M3) | selected | Noted with its source and feed |
| C2 | What an uninstall shows (M4) | selected | Manager, package, version, installation, and what stays |
| C4 | An uninstall that isn't certain (M4) | selected | It stops, and says why |
| C5 | What DotForge must know before it uninstalls | selected | The package, the installation, and what else is affected: three questions, each with its own answer |
| C6 | Another installation stays (M4) | selected | Your settings stay. If the one in use was removed, you adopt the other one |
| C7 | Programs installed before this | selected | `-Prune` no longer offers them |

### C3. Who made each change, and what follows from it

| Option | For | Against |
| --- | --- | --- |
| **Now, and for changing as well as for removing** _(selected)_ | Nobody can find it out later: every tool set up before this has the gap for good. And nothing of yours is overwritten | One more thing before release. Files that were there before DotForge, and files from older notes, no longer get newer versions by themselves |
| Now, but only for removing (my draft) | Files keep getting newer versions | A file of yours that happens to be the same would be overwritten. You found that |
| With piece 4 | These corrections stay as you described them | Tools you set up until then can't be cleaned up completely by a release |

There are three answers, and they stay apart through installing, adopting, updating, repairing, `-Redo`, releasing and uninstalling:

| | Meaning | May DotForge change or remove it? |
| --- | --- | --- |
| **Made** | DotForge created it | Yes, as long as it's as DotForge left it |
| **Found** | It was there already | No |
| **Unknown** | An older note that doesn't say | No |

**When DotForge has a newer version of one of its files:**

| The file on your PC | What happens |
| --- | --- |
| Made, and as DotForge left it | It gets the newer version, as now |
| Made, and you edited it | It stays, as now |
| Found, or unknown | It stays. You're told that there is a newer version, and how to take it |
| Gone | It's made, when you install, adopt or redo the tool. From then on it's DotForge's |

```text
  delta  keeps ~\.config\delta\catppuccin.gitconfig: it was there when DotForge set delta up.
         DotForge has a newer version. To use it: delete the file, then Install-DFTool delta
```

- **Nothing turns found or unknown into made,** except that DotForge really makes the thing again after it was gone.
- **Older notes stay as they are.** On this PC that's 27 files, delta's line in your git settings, one default config file and two links.
- **Links and delta's line follow the same rule.** `Remove-DFTool` leaves a link alone that DotForge didn't make. `-Redo` stops at such a link when what it leads to is gone, and asks you to delete it.
- **The list of what stays after an uninstall** only says "DotForge's file" when that's certain.
- **Repairing after an update puts back only what DotForge had put there.** A file that was yours and is gone stays gone. One from an older note is put back, because nothing is overwritten by it, and it was DotForge's text either way.
- **A default config file is yours from the start.** DotForge writes the first version when there is none, and never changes or removes it. So "DotForge seeded" in the list only tells where it came from, also after you replaced it.
- **Your own link isn't a conflict.** When DotForge's folder is a link of yours to the data you already have, both are the same files, and nothing is asked or set aside. The trial found that DotForge set the only copy aside.
- **Delta's line in your git settings counts as yours in any spelling:** with `/` or `\`, with `~`, or relative to the settings file.

### C8. A file you replaced or moved, with the same content

DotForge made a file. You replace it with your own, which is the same, for example because you put it in your dotfiles. My draft called that harmless. It isn't: from then on you rely on your file, and a newer version would overwrite it.

| Option | For | Against |
| --- | --- | --- |
| **The file's dates are noted too, when it was created and last written** _(proposed)_ | DotForge notices nearly every replacement. Costs nothing when a shell opens | A file put back from a backup counts as replaced too. Then it stays, and you're told |
| The content only, as now | Simpler | It can never notice |

With other dates the file counts as yours, like one you edited: it stays, and nothing else changes.

**Its real place counts too.** When you move a whole folder into your dotfiles and leave a link in its place, every file in it keeps its dates. The review found that DotForge would then have changed the files in your dotfiles. So the place without links is noted with the dates.

**What DotForge still can't notice,** and then treats as its own:

- **A file deleted and created again within about 15 seconds,** with the date of its last change set back as well. Windows gives the new file the old one's creation date in that time.
- **A git line, a git setting or a variable** that you removed and then added again with exactly the same value. They have no date.

### C12. A package you had before DotForge "installed" it

The review found the worst gap here. A program can be on your PC without the shell finding it. `Install-DFTool` then asks the package manager to install it, which answers "already installed", and DotForge noted that as its own work. A setup that failed afterwards uninstalled your
program, and `-Prune` offered to.

| Option | For | Against |
| --- | --- | --- |
| **Ask the package manager first what it has** _(proposed)_ | The only moment at which it can be known. It works for every package manager that can list | One more question to the package manager, a second or two for each one |
| Read it from the answer ("already installed") | No extra question | Every package manager says it in other words, and some say it only in some languages |
| Look whether the program's file is older than the installation | No extra question | An installer keeps the dates from its package |

| The package manager said | DotForge |
| --- | --- |
| It has the package already | Sets the tool up. It doesn't count as installed by DotForge, and a failed setup leaves it |
| It doesn't | Installs it, and notes that, as before |
| Nothing, or it can't list | Installs it, and says that it can't tell whether you had it. A failed setup leaves it, and `-Prune` keeps it |

A package manager that can neither list nor uninstall (fnm, mise) counts as "doesn't have it": DotForge can't take anything away there.

**What DotForge can't notice:** it installed a package, you uninstalled it, and then installed the same one again yourself with the same package manager. `-Prune` then still counts it as DotForge's. It asks before it uninstalls, and names the package.

### C1. The package DotForge installed

| Option | For | Against |
| --- | --- | --- |
| **The package's name and its feed, next to the source** _(selected, M3)_ | Together they say exactly what was installed | One more fact to keep |
| The source only, as now | Nothing to build | The gap above |

What DotForge knows then, each by itself:

| Fact | Noted |
| --- | --- |
| The source | As now |
| The package, and the feed if it has one (a scoop bucket of its own) | **New** |
| The program that came out of it | As now: the file, with date and size, when it's certain |
| Whether DotForge installed it | As now: only then is there a source |
| Which installation is in use | Not yet. That's piece 5 |

- **It's noted when the installation has succeeded,** as it was asked for at that moment. DotForge never fills it in later from its own list of packages.
- **A setup that fails and takes its installation back** uses the noted package too.

### C2. What an uninstall shows

With one installation it stays one line per tool:

```text
PS> Remove-DFTool bat

DotForge: uninstall

  bat   scoop   bat 0.26.1   ~\scoop\apps\bat\current\bat.exe
```

With another one on the PC:

```text
PS> Remove-DFTool curl

DotForge: uninstall

  curl
    Package manager   scoop
    Package           curl 8.24.0_5
    Installation      ~\scoop\apps\curl\current\bin\curl.exe
    In use            C:\Windows\System32\curl.exe

  C:\Windows\System32\curl.exe stays, and so do DotForge's settings for curl
```

| Option | For | Against |
| --- | --- | --- |
| **The details before the question, and more of them when there are several installations** _(selected, M4)_ | You see what you agree to. Nothing extra with one installation | DotForge has to ask the package managers before the question, so it comes a few seconds later |
| The same full block for every tool | One form | Five lines for each tool, for nearly nobody |

- **What you see is what is uninstalled.** Today DotForge looks for the package after your answer. It will look before, and keep to it.
- **`-WhatIf`** shows the same.
- **`Sync-DFTool -Prune`** shows the package and the installation too.

### C4. An uninstall that isn't certain

| Option | For | Against |
| --- | --- | --- |
| **It stops, says why, and names the command to do it yourself** _(selected, M4)_ | A question is only worth something when what it says is right | You have to use the package manager directly |
| It asks, and says that it isn't sure | You can go on | You'd be asked about something DotForge doesn't know either |

```text
git wasn't uninstalled: winget lists Git.Git 2.53.0, and there are two gits here. DotForge can't tell which one that is.
  C:\Program Files\Git\cmd\git.exe
  D:\tools\git\cmd\git.exe
To uninstall winget's yourself: winget uninstall --id Git.Git
```

`-Force` doesn't change that. It's about tools that need this one, and not about which program goes.

### C5. What DotForge must know before it uninstalls

My draft had one question, "which installation is this package?". It had two rows that could contradict C4. You asked to keep three questions apart:

1. **Which package will the manager remove?** Its name, feed and version, as the manager lists it.
2. **Which installation is that?** Certain when the program is where this manager puts programs, or when it's the file DotForge noted when it installed it, and that file hasn't changed.
3. **What else is affected?** Other installations, other tools from the same package, and other packages for the same program.

| What DotForge finds | `Remove-DFTool` | `-Prune` |
| --- | --- | --- |
| The installation is certain. Others may be there too | Goes on, and names those that stay | Goes on, if it's the package DotForge noted |
| One program is here, and nothing shows that it came from this package | Goes on, and says what isn't known | Keeps it |
| No program is here, though the manager lists the package | Goes on, and says so: it may be a broken installation | Keeps it |
| One program is here, and it's in another package manager's folder | Stops: the package is something else | Keeps it |
| Several are here, and it can't tell which one it is | Stops | Keeps it |
| Several packages are listed for the same program | Stops, and names them | Keeps it |
| One package manager has the same package in two places (scoop's own folder and the one for all users) | Stops, and names both | Keeps it |

What an uncertain one looks like before the question:

```text
  gh   winget   GitHub.cli 2.95.0
       winget doesn't say where it put this. The only gh here is C:\Program Files\GitHub CLI\gh.exe

  jq   winget   jqlang.jq 1.8.2
       No jq was found on this PC. Uninstalling removes what winget still has of it.
```

**GnuPG stops, for now.** winget lists Gpg4win and GnuPG for your one `gpg.exe`. My draft went on with Gpg4win. DotForge names both packages and winget's commands. The trial showed what they have to do with each other: Gpg4win brings GnuPG, so winget lists both even when you only installed Gpg4win, and
Gpg4win's uninstaller takes both away. So DotForge can't uninstall a Gpg4win that it installed itself. Going on when that's certain is T-117. Which packages overlap is in the tool's record,
because no package manager says it.

**Two things that the uninstall says before the question, and that the draft didn't have:**

- **A package manager that DotForge has no uninstall command for** (fnm, mise, Python's install manager): it says so, and asks nothing.
- **A PowerShell module goes with all its versions** in your own module folder, because that's what the command for it does. The plan lists them. Versions you only saved there (`Save-PSResource`) aren't known to PowerShell's list and stay. Then DotForge says that the module is still here, and keeps its settings.

**A package with two tools goes as a whole or not at all.** When one of them stays, because a tool that stays needs it or because its plan stopped, the other one stays too. The order you name them in makes no difference.

**What you agreed to is what goes.** Right before each uninstall DotForge asks the package manager again and looks at the program again. If the package, its version, the program or the other installations are no longer what you saw, it stops:

```text
curl wasn't uninstalled: when you agreed it was scoop's curl 8.24.0_5, and now it's 8.25.0. Nothing was changed.
To look again: Remove-DFTool curl
```

| Option for knowing the installation | For | Against |
| --- | --- | --- |
| **By where a manager puts its programs, and by DotForge's own note of the file** _(selected)_ | Certain, quick, and no program has to be started. The first half is part of piece 5 anyway | winget and Chocolatey also run ordinary installers, which put programs anywhere. With two installations it then often stops |
| Also by Windows' list of installed programs | Settles more of winget's | That's the larger half of piece 5, with its own doubts: it names the product, and not who installed it |
| By leaving out the others | Nearly always an answer | It's a guess |

### C6. Another installation stays

Today an uninstall takes the links, the git settings and DotForge's notes with it, even when another installation stays.

| Option | For | Against |
| --- | --- | --- |
| **The tool's settings stay. If the one in use was removed, the tool doesn't load until you adopt the other one** _(selected)_ | Nothing you still use is taken away, and DotForge never goes over to another installation by itself | One more command when you removed the one in use |
| The settings stay, and the other one is used from the next shell on | Nothing to do | It may be another version, or a build that can't use your settings folder. Nobody has looked |
| It refuses while there are two | Nothing can go wrong | You can't use DotForge to get rid of a second installation |

| Afterwards | DotForge |
| --- | --- |
| The one in use is still here (curl) | Goes on managing it, and only forgets the other one. It loads as before |
| The one in use is gone, and another is here | Keeps your settings and that you want it managed. It waits for you to adopt the other one |
| None is here | As now |

**What is here is looked at after the uninstall,** and not assumed from before. So if the program turns out to be something the package manager didn't remove, DotForge goes on managing it.

**Waiting for you is a state of its own, `NeedsAdoption`.** You didn't release the tool, and it isn't missing:

```text
scoop uninstalled curl. Another one is here: C:\Windows\System32\curl.exe
DotForge kept its settings for curl, and new shells leave it out until you adopt this one:
  Initialize-DFTool curl
```

That command looks whether the one that stays is suitable, and its plan names the one it uses from then on. A program that always uses a folder of its own is asked again: when the one that stays can't use the folder your settings are in, it isn't adopted, and it says
so. A new shell says the same in one line. A tool that needs this one waits too.

This is the safeguard you asked for. Piece 5 replaces it.

### C9. When DotForge can't see whether another installation stays

After the uninstall a drive may be unplugged, or another package manager may list the tool while this shell doesn't find it. **Not finding a program proves nothing:** an ordinary installer's folder can be missing from this shell's `Path`. So whenever no program is found, DotForge asks
every package manager that knows the tool. Only when each one answers, none lists it, and the noted file is gone, is the tool gone. The same holds before an uninstall: a tool is only called "not on this PC" on that condition, and otherwise nothing is changed.

| Option | For | Against |
| --- | --- | --- |
| **The settings stay, as with C6's second row, and it says why** _(proposed)_ | Nothing is taken away because of something DotForge can't see | If there was none after all, you clean up yourself |
| Counts as none | Cleaned up at once | Takes settings away that another installation may use |

**An uninstaller can go on for a moment after the package manager is done.** DotForge waits up to ten seconds for its program to go, and says so. One that takes longer counts as still here, also when this shell doesn't find it. Then your settings stay, and the next `Get-DFToolStatus` tells you that the program is gone.

### C10. What ends the waiting for an adoption

| Option | For | Against |
| --- | --- | --- |
| **Naming the tool: `Initialize-DFTool curl` or `Install-DFTool curl`, typed or from a pipeline** _(proposed)_ | Going over to another installation is always something you asked for | `Sync-DFTool` leaves the tool for you to do, and names the command |
| `Sync-DFTool` and `Initialize-DFTool -Requested` too | One command for everything | It's the going over by itself that C6 rules out |

### C11. A package manager that doesn't answer

DotForge asks every package manager that knows the tool, so that it notices two packages for one program. **A list that fails is no empty list.** The review found that winget, scoop, cargo, uv, pip, npm, Chocolatey and PowerShell's own modules could fail without saying so, and that DotForge then took it for "has nothing". Now each of them fails aloud.

| Option | For | Against |
| --- | --- | --- |
| **When the installation is certain, it goes on. When it isn't, it stops and names the manager that didn't answer** _(proposed)_ | The list that's missing may be the one that says whose program it is | You try again later, or use the package manager directly |
| It goes on, and says so | Never in the way | It asks you about something it could have known |

### C7. Programs installed before this

| Option | For | Against |
| --- | --- | --- |
| **No noted package: `-Prune` keeps the program, and says why** _(selected, M3)_ | DotForge only uninstalls what it can show it installed | You uninstall those by name, with `Remove-DFTool` |
| Treated as now | Nothing changes for you | The gap stays for them |

On this PC that is one tool: age. It would read: "age: DotForge installed it from winget, but didn't note which package. To uninstall it: Remove-DFTool age".

## What changes for you

| You do | Today | After |
| --- | --- | --- |
| `Remove-DFTool bat` | "bat", and a question | A line with the package and the program, and the question |
| `Remove-DFTool curl` | "curl", and a question. Then curl counts as gone | You see that it's scoop's, and that Windows' stays. curl stays managed |
| `Remove-DFTool gnupg` | Uninstalls Gpg4win | Nothing goes: two packages are listed for one program, and it names both |
| `Remove-DFTool` with two installations, when it can't tell | One of them goes | Nothing goes, and it says why |
| `Sync-DFTool -Prune` | Offers what came from the same source | Offers only the package DotForge noted, when it's certain which program that is |
| A link of your own | `Remove-DFTool` can remove it | It stays |
| A newer version of one of DotForge's files | Overwrites any file you haven't edited | Overwrites only a file DotForge made. On this PC, carapace's 26 files and delta's theme stay until you delete them |

Updating still works as now: with two installations, it updates the one its package manager knows. Piece 5 changes that.

## Tests

| Case | Expected | Your list |
| --- | --- | --- |
| No test starts a package manager | A stand-in answers | |
| Two curls, Windows' in use, scoop's uninstalled | The plan names both. Only scoop's goes. Settings, links and notes stay, and the status doesn't say "missing" | 1 |
| The one in use is uninstalled, and another stays | `NeedsAdoption`: it doesn't load until it's adopted. Settings stay. The status says neither "missing" nor "released" | 1 |
| Two installations, and no way to tell | Nothing is uninstalled, also with `-Force`. It names both, and the command | 1 |
| Each row of C5's table | As it says there, for `Remove-DFTool` and for `-Prune` | |
| Two packages of winget for one `gpg.exe` | Nothing is uninstalled. Both are named | 2 |
| One program that the package doesn't account for, uninstalled, and the program is still there | DotForge goes on managing it | |
| The record names another package than the one that was installed | `-Prune` keeps the program, and says why. A failed setup takes back the one it installed | 3 |
| A note without a package | The same, and the note isn't completed by guessing | 4 |
| openssh and sshd, from one package | As now: only together | 5 |
| A package manager lists a program that lies in another manager's folder | Not uninstalled | 6 |
| The package, version, program or other installations change between the plan and the uninstall | Nothing is uninstalled, and it says what changed | |
| A file of yours that is the same as DotForge's; a link of yours to the same place; a git line that was there | Noted as found, and not as made | 7, 8 |
| The same file, and then DotForge ships a newer one | Yours stays. You're told about the newer one | New |
| The same with an older note that doesn't say who made it | The same | New |
| DotForge's own file, and then a newer one | Updated | |
| A found file that you delete, and then install the tool again | Made, and from then on updated | |
| DotForge's file replaced by yours with the same content | Yours stays when a newer one is shipped | New |
| A step that fails after a file was written | The file is back with its dates, and still counts as DotForge's | |
| The same three, made by DotForge; then deleted and made again | Noted as made | |
| A note from before | Stays unknown, also after an update, a repair or `-Redo` | 9 |
| `Remove-DFTool` with a link of yours | The link stays | 8 |
| A new shell | Takes as long as before | |

## Later

Finding every installation, choosing one to update or uninstall, and Windows' list of programs: piece 5. See [what waits for which piece](../../tool-lifecycle.md#what-waits-for-which-piece).
