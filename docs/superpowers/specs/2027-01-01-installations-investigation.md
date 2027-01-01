# One tool, several installations: what it means for the lifecycle

**Status:** finished 2027-01-01. You approved M1 to M6, with refinements that are in the documents below. Nothing is built.

**What came out of it:** [the tool lifecycle](../../tool-lifecycle.md) has the model and what waits for which piece, [the corrections](2027-01-01-install-notes-design.md) have M3 and M4, and
[the release spec](2027-01-01-release-tools-design.md) has the effects on R1 to R11. Where this document differs from those, they're right.

## The answer in short

- **Your distinction is right, and DotForge doesn't make it.** What it knows about a program and what it knows about a tool are kept as one thing.
- **Release can still come first.** It lets go of the whole tool, whichever installations there are. It only has to undo what DotForge noted.
- **One decision in piece 4 should change: R5.** Cleaning up after an uninstall is wrong while another installation of the tool is still there. That part belongs to the next piece.
- **Two small corrections shouldn't wait.** DotForge doesn't note which package it installed, and `Remove-DFTool` doesn't say which installation it's about to remove.
- **On this PC one of 90 programs is on `PATH` twice:** curl. That doesn't say how common it is: it leaves out installations outside `PATH`, those other programs bring along, and versions in a version manager. Nobody with
  one installation should ever notice any of this.
- **GnuPG is a harder example than it looks:** Gpg4win and the standalone GnuPG are two packages for the same `gpg.exe`.

## Your assumptions, checked

| You wrote | In the code | Where |
| --- | --- | --- |
| One package per source | Right, for every tool. The format allows one id per source | `Shared/Get-DFPackageRef.ps1`, `Shared/Test-DFToolSchema.ps1` |
| `InstallVia` and `-Via` choose a source | Right. And `-Via` is ignored when the tool is here: "already on this PC, so -Via scoop isn't used: gnupg. To switch to scoop, remove it first" | `Setup/Invoke-DFInstallCommand.ps1` |
| No way to choose between packages in one source | Right. Three tools work around it with a second distribution in another source, used only when you name it: openssh, sshd and tmux | `onlyNamed` in their records |
| `Find-DFToolSource` returns the first match | Right: the noted source first, then the order for installing. Updating, uninstalling and `-Prune` all use it | `Private/Find-DFToolSource.ps1` |
| `Initialize-DFTool` can't be told which copy | Right. It takes names only, and uses the first suitable copy on `PATH` | `Public/Initialize-DFTool.ps1` |

## What this PC shows

Looked at on 2027-01-01, without changing anything.

- **111 tools in DotForge, 85 with more than one source.** Going by the records, nearly all of them have the same program in every source.
- **No tool is listed by two package managers.** 74 are listed by one. 19 programs are listed by none under the name DotForge knows: they come from Windows, a version manager, an installer script, or a package with another name. Gum is one: scoop calls it `charm-gum`, and our record says `gum`.
- **Git brings nine of our tools along,** outside `PATH`: GPG, less, nano, sed, `file`, ssh-keygen and others.

**curl is the clearest case.** Windows has one, and you have scoop's:

| You ask | The answer is about |
| --- | --- |
| `Get-DFToolStatus curl` | `C:\WINDOWS\system32\curl.exe`, which your shell uses |
| `Update-DFTool curl` | scoop's |
| `Remove-DFTool curl` | scoop's. The question only says "curl". Afterwards DotForge treats curl as gone, while Windows' copy is still there and in use |

**GnuPG is the opposite case.** winget lists two packages here:

```text
GnuPG.Gpg4win   5.1.2
GnuPG.GnuPG     2.5.24
```

There is one `gpg.exe`, in `C:\Program Files\GnuPG`. Gpg4win contains the standalone GnuPG, and its installer registers it under the same name that winget uses to recognize the other package. So:

- Your example, switching from Gpg4win to winget's GnuPG, would most likely change no path at all. It would change who updates GPG, and whether Kleopatra is there.
- Installing one over the other replaces the same files. What uninstalling Gpg4win does to a GnuPG you installed separately has to be tried in the virtual machine.
- **A list of packages isn't a list of installations.** What counts is the program on disk. A package is a statement about where it came from.

For trying out switching, two really separate copies are better: curl (Windows' and scoop's), or Gpg4win from winget and from scoop.

## Where DotForge mixes them up

| Place | What it assumes | What goes wrong with two |
| --- | --- | --- |
| A tool's record (`packages`) | One package per source | A second distribution in the same source can't be named |
| Planning an install | The program is there, so there is nothing to install | Your explicit choice of source is ignored |
| `Find-DFToolSource` | The first package found is the program in use | Updates and uninstalls can hit the copy you don't use |
| DotForge's note about an install (`source`) | The source says enough | The package isn't noted. If a later DotForge names another package for that source, its claim passes to something it never installed |
| The machine record | One program per tool | What DotForge knows about a copy lies next to what it knows about the tool, with no line between them |
| After an uninstall | The tool is gone | Links, git settings and DotForge's notes go, even when another copy remains |
| Git's `gpg.program` | Only wrong when the file is gone | After a switch, git would go on using the old copy |

**Much of what you need exists already, for single tools:**

| Exists | For | Becomes |
| --- | --- | --- |
| The status collects every copy it finds, and shows the first | all tools | The list of installations |
| `programFolder`: setup notes the right copy's folder, and a shell puts it first on `PATH` | gnupg and tmux, when another copy comes first, and programs whose folder isn't on `PATH` | The installation in use |
| Setup asks the program which settings folder it uses | gnupg | The check for compatibility |
| `notBeside`: a copy beside certain files is another program's | findutils, gnupg, tmux, uutils | Bundled copies |
| `program`: the file DotForge installed, with date and size. Proof, never permission | what DotForge installs | Who installed it |
| `needs`: the manager that must load first | programs from cargo, npm and the like | Part of an installation |

## Other tools

| Tool | What's special | What follows |
| --- | --- | --- |
| git | Brings programs of its own | A bundled copy can be used, but is never updated or uninstalled by itself |
| tmux | psmux also brings a `tmux.exe` | The same file name can be another product. Solved already |
| 7zip | NanaZip answers to `7z.exe` too | Another product with a compatible program. We'd have to say whether that's a distribution or another tool |
| openssh, sshd | One package contains two tools | An installation can belong to several tools |
| node (fnm) | The path has a number that changes with every shell | An installation can't be identified by its path alone |
| python (uv), rustup | Several versions beside each other: three Pythons, two Rust toolchains | The version manager chooses. DotForge chooses the manager, and never competes with it |
| claude-code, uv | Installed by the vendor's script | A source without a package list |
| git, docker, gh | Ordinary installers | Windows lists them, but nothing says which manager installed them |

**Can adopting know where a copy came from, without starting a package manager?** Partly, from the disk and Windows' own list of programs:

| Came from | Known from | Certain? |
| --- | --- | --- |
| scoop, npm, cargo, uv, mise, fnm | Its folder | Yes |
| winget, a program without an installer | Its folder and a mark in Windows' list: 19 of them here | Yes |
| Chocolatey | A folder that says the package is installed | The package yes, this copy not always |
| An ordinary installer, also one that winget started | Windows' list names the product and version | The product yes, who installed it no |

Starting winget wouldn't help with the last row: it recognizes products, also ones it didn't install. That is how it came to list two GnuPGs. So "unknown" stays a normal answer, as in piece 2.

## The model

Your table, with three changes to the words:

| Word | Meaning | Changed? |
| --- | --- | --- |
| **Tool** | What you want to use, such as gnupg | |
| **Distribution** | A particular edition of it, such as Gpg4win. Only mentioned when a tool has more than one | |
| **Source** | Where you can get it | |
| **Package** | Its name in one source | |
| **Installation** | One copy on this PC | |
| **Settings and data** | What belongs to you, and outlives any installation | You wrote "configuration". Our glossary has _config_ for DotForge's own settings, and the two are easily confused |
| **In use** | The one installation DotForge uses for a tool on this PC | You wrote "selection". Piece 1 uses that for choosing which tools load |

The third change is a rule: **a package describes an installation, and never identifies it.** GnuPG shows why.

**What belongs to what.** This sorts everything DotForge notes today:

| The tool's | The installation's | Both |
| --- | --- | --- |
| That you want it managed, and why | Where DotForge installed it from, and its file | Git settings of a signing tool: the key is the tool's, the program's path is the installation's |
| Links to your existing data | The folder that goes first on `PATH` | The settings folder, when a build insists on its own |
| Variables for its folders, for desktop apps too | The manager that must load first | "Set up": it was checked with one installation |
| Default config files | Git's `gpg.program` | |
| DotForge's files in your config folders (carapace, delta) | DotForge's files beside the program (btop's themes) | |
| delta's line in your git settings | Commands turned off in Microsoft's coreutils, the ssh server | |

Releasing undoes both columns. Switching keeps the first and redoes the second. Uninstalling undoes the second, and the first only when no installation is left.

## My view on your open questions

These don't need an answer now.

- **You install a package, and you adopt an installation.** So `-Via` and `-Package` fit `Install-DFTool`. For `Initialize-DFTool` a path, or a choice from the list of installations, is clearer. `Initialize-DFTool gnupg -Via winget -Package GnuPG.GnuPG` can't be checked here without winget, and winget would say yes to
  the copy that came with Gpg4win.
- **Switching fits `Initialize-DFTool`:** "use this copy from now on", also for a tool that is managed already. It needs no new command, and its promise never to install or remove anything still holds.
- **`InstallVia` is a wish for the next install, and stays one.** It can grow to `@{ Source = …; Package = … }` and keep the short form. Changing it never touches a program that is here. Which installation is in use is a fact about one PC, so it belongs in DotForge's notes and not in a config you share between PCs.
- **Updating acts on the installation in use. Uninstalling asks which one** when there are several. `-Prune` only ever offers the one DotForge installed.
- **Compatibility has to be stated or asked, never guessed.** The same distribution from another source can normally share your settings. Another distribution needs a line in the tool's record or a question to the program itself, as for gnupg. Without either, nothing is switched.
- **Putting a copy first has a catch.** Putting a folder first on `PATH` affects every program in it. scoop has one such folder for all its programs, and Git's contains its own `sort` and `find`. So the program's real folder has to be used, and that needs trying out first. It also works only in shells that load DotForge.

## Decisions

| | Decision | Status | Choice |
| --- | --- | --- | --- |
| M1 | The order of work | selected | Two corrections, release, then installations, packages and switching |
| M2 | R5: cleaning up after an uninstall | selected | Out of piece 4, into the piece about installations |
| M3 | Note the package DotForge installs | selected | Now |
| M4 | Uninstalling says which copy it removes | selected | Now |
| M5 | The words | selected | Your table, with the three changes above |
| M6 | How release undoes things | selected | Piece by piece, each marked as the tool's or the installation's |

### M1. The order of work

| Option | For | Against |
| --- | --- | --- |
| **M3 and M4, then 4 release, 5 installations, 6 packages, 7 switching** _(selected)_ | Every piece is useful by itself and small enough to try. Release needs nothing from the later ones | Two more pieces than we planned. Until 7, switching stays "remove, then install" |
| Your order: 4 release, 5 distributions and installations, 6 switching | Fewer steps | Piece 5 would hold four things: finding copies, where they came from, several packages per source, and choosing one. Choosing one where you already use another is switching, so it can't be finished before 6 |
| Installations first, then release | Uninstalling is right from the start | Release waits for the largest and least certain piece, and gains nothing from it |
| All of it as one piece | One design | Too large to review or try in one go |

| Piece | What you can do afterwards |
| --- | --- |
| Corrections (M3, M4) | See which copy `Remove-DFTool` is about to uninstall |
| 4. Release | Let go of a tool, and keep the program |
| 5. Installations | See every copy, where it came from and which one is in use. Update or uninstall a particular one. Includes R5 |
| 6. Packages | Ask for a particular distribution: `-Package`, `InstallVia` with a package |
| 7. Switching | Adopt a particular copy, or change to another one and keep your settings |

### M2. R5: cleaning up after an uninstall

My draft recommends that `Remove-DFTool` cleans up as thoroughly as a release does.

| Option | For | Against |
| --- | --- | --- |
| **Move it to piece 5** _(selected)_ | Your rule, "ends if no replacement is selected", needs to know whether another copy is left | Until then uninstalling delta leaves a file and a git setting, and names them as it does now |
| Keep it in piece 4 | Sooner | With two deltas, uninstalling one would take away the theme and git setting of the other |
| Keep it, but only when no other copy is found | Mostly right | Builds the first part of piece 5 in passing, without its tests |

Some of this is wrong today already: after uninstalling one of two copies, links and git settings go. Piece 5 corrects that too.

### M3. Note the package DotForge installs

| Option | For | Against |
| --- | --- | --- |
| **Note the package with the source, from now on** _(selected)_ | Later nobody can find out what was installed. It closes the gap where a claim passes to another package | One more fact to keep. Older installs don't have it, and `-Prune` keeps those |
| Wait for piece 5 | Designed together with the rest | Everything installed until then lacks it |

`-Prune` would then offer a tool only if the noted package is the one it finds.

### M4. Uninstalling says which copy it removes

| Option | For | Against |
| --- | --- | --- |
| **The question names the manager, the package, and other copies that stay** _(selected, and it stops when it isn't certain)_ | You see it before you say yes. A small change | You still can't choose the copy |
| Refuse when there are two | Safest | Stops something that works, and with no way to go on until piece 5 |
| Wait for piece 5 | One change instead of two | Until then you can lose a copy you didn't mean |

It would read: "Uninstall curl from scoop (curl 8.24.0_5)? Another curl stays: C:\WINDOWS\system32\curl.exe".

### M5. The words

| Option | For | Against |
| --- | --- | --- |
| **Your table, with "settings and data" and "in use"** _(selected)_ | No word gets two meanings | Differs from your text |
| Your table as it is | Your words | _Config_ and _configuration_ would mean different things. _Selection_ too, next to piece 1 |

They go into the glossary together with piece 4, marked "not built yet" where that applies, as we did with release.

### M6. How release undoes things

| Option | For | Against |
| --- | --- | --- |
| **Piece by piece, each marked as the tool's or the installation's** _(selected)_ | Switching can later reuse the same code for the second column only | A little more care in piece 4 for something that comes later |
| One routine that undoes everything for a tool | Simplest now | Switching would have to take it apart again |

## What it means for R1 to R11

| | Effect |
| --- | --- |
| R1 Settings the program won't find | None. The folder is the tool's, and the line for your profile works with any installation that follows the variable |
| R2 Your config still asks for it | None. You release a tool, so the note is about the tool |
| R3 `Reset-DFTool` | None. It takes a tool and never one installation: to stop using one copy you switch |
| R4 Setup scripts | None |
| **R5 Uninstalling cleans up too** | **Moves to piece 5 (M2)** |
| R6 A step that fails | None. Switching will need the same rule |
| R7 This shell | None |
| R8 Which tools, one question | None |
| R9 Default config files | None: they're the tool's |
| R10 Another tool needs it | Clearer: a program from cargo needs rustup because of its installation. If you switch it to winget, it no longer does |
| R11 What DotForge remembers | Wording: it gives up its claim to **every** installation of the tool |

**Releasing and adopting again isn't the way to switch,** for the reasons you give. The release spec should say so, and point to piece 7.

## What can wait

- How several installations are written down in DotForge's record
- The commands' details: `-Installations`, `-Package`, `-Path`, and how a list of installations is passed on. Today only names are taken from a piped object
- The form of `InstallVia` with a package
- How a tool's record states several distributions, what each contains, and what it shares
- Checking and stating compatibility
- Whether NanaZip is a distribution of 7-Zip or a tool of its own

None of these limits what piece 4 writes. What release leaves behind is one small note about the tool, and that stays right whatever we decide here.

## Not checked

- What happens when GnuPG and Gpg4win are installed over each other, or one is uninstalled. That belongs in the virtual machine, before piece 7.
- Whether each tool's other sources really share its settings. I looked at the 111 records, and not at each program.
- Chocolatey's folders: nothing but Chocolatey itself is installed with it here.
