# Core tools: the ones every command line needs

**Goal:** `Install-DFTool` can give a new PC the basics: archives, the Unix commands, git and PowerShell itself.

**Status:** in progress, 2026-12-30. You settled C1 and C2. The rest goes ahead as proposed unless you object.

The words are in the [glossary](../../glossary.md). The list of tools still to come is [TODO-Tools.md](../../../TODO-Tools.md).

## What was checked

On 2026-12-30, in the virtual machine with a fresh Windows 11.

| Tool | Source | Result |
|---|---|---|
| 7-Zip | winget | Installs, but `7z` isn't found: its folder isn't put on `PATH` |
| 7-Zip | scoop | `7z` works |
| ouch | scoop | Opens and makes `.7z` files without 7-Zip, but starts only with Microsoft's C++ runtime, which scoop doesn't bring. winget doesn't have it |
| 7-Zip | Chocolatey | `7z` works. Its `7zip` package only points to `7zip.install`, and removing it leaves the program, so DotForge uses `7zip.install` |
| ouch | cargo | Built on the user's PC in a temporary folder: the same program |
| Coreutils | winget `Microsoft.Coreutils` | 78 commands, with `find`, `xargs` and `grep`. **Adds code to your PowerShell profile.** Removing it takes that code out again |
| Coreutils | winget `uutils.coreutils`, scoop `uutils-coreutils` | The same commands without `find`, `xargs` and `grep`. Doesn't touch your profile |
| findutils | scoop `uutils-findutils` | `xargs` works. Its `find` is hidden by Windows' own, which does something else |
| sd, sed, yq, hexyl, hyperfine, difftastic, diffutils | every source in their records | Work, and are removed completely (2026-12-31). sd, hexyl, hyperfine and difftastic need Microsoft's C++ runtime, which scoop doesn't bring |
| sd | Chocolatey | Another program with the same name. Left out |
| diffutils | Chocolatey | Right in every test |
| diffutils | scoop | **Wrong answers:** two different files with the same size, saved in the same second, count as identical. Left out |
| diffutils | winget `uutils.diffutils` | Right, but can't compare folders (`-r`) or ignore spaces or capitals yet. Left out |
| diffutils | winget `GnuWin32.DiffUtils` | Right, but its uninstall opens a window and waits for you, so it would hang an unattended run. Left out |
| yq, ffmpeg | winget | winget can't find them by their own id, so it couldn't update or remove them. DotForge now has a second way for that |
| file, chafa, ffmpeg, imagemagick, poppler, exiftool | every source in their records | Work, and are removed completely (2026-12-31) |
| imagemagick | scoop | Works only in shells you open after the install. The install plan says so |
| file | winget `GnuWin32.File` | From 2009, and not on `PATH`. Left out |
| exiftool | Chocolatey | Removing it leaves a broken command behind. Used only when you name it |

**What Microsoft's code in the profile does:** when you type a command such as `ls`, `cat`, `rm` or `sort`, it runs the Unix one, whatever alias or
function has that name. So bat, eza and PowerShell's own `rm` and `sort` lose. It works only on what you type, never inside scripts. Its own
`coreutils-manager` can turn commands off one by one, as administrator.

## Decisions

| # | Decision | Status | Choice |
|---|---|---|---|
| [C1](#c1-who-gets-a-name) | Who gets a name such as `cat` or `touch` | Selected (2026-12-30) | The tool that does it best: bat and eza before coreutils, coreutils before DotForge's own |
| [C2](#c2-which-coreutils) | Which coreutils | Selected (2026-12-30) | Both, in a `coreutils` role where one wins |
| [C3](#c3-findutils) | findutils | Selected (2026-12-30), details proposed | A tool of its own, as a fallback |
| [C4](#c4-7-zip-from-winget) | 7-Zip from winget | Proposed | DotForge puts its folder on `PATH` |
| [C5](#c5-git-and-powershell) | git and PowerShell | Proposed | Install and update only |
| [C6](#c6-the-core-group) | The `+core` group | Proposed | Leave it as it is for now |
| [C7](#c7-difftastic-and-git) | difftastic and git | Proposed | Only when you name it in `Defaults` |
| [C8](#c8-packages-winget-cant-find) | Packages winget can't find | Proposed | A second command in winget's record |

### C1. Who gets a name

| Option | Pros | Cons |
|---|---|---|
| **A. The tool that does it best** (selected) | `cat` is bat's and `ls`, `ll` and `la` are eza's or lsd's when you have them. Everything else works as on Linux | A name can mean something else on a PC with other tools |
| B. Only names that nothing else uses | Nothing you type now changes | No `rm -rf` or `cp -r`, and those are why many people install it |
| C. Everything goes to coreutils | No extra step | bat and eza stop working under their usual names |

Each name has one ordered list, and the first tool you have on it gets the name (selected 2026-12-31):

**specialist (eza, lsd, bat) → the coreutils winner (Microsoft's or uutils') → PowerShell or DotForge**

| Name | Specialist | Microsoft's or uutils' | Neither |
|---|---|---|---|
| `ls` | eza or lsd | its `ls` | PowerShell's |
| `la` | eza or lsd | its `ls -A` | DotForge's (new) |
| `ll` | eza or lsd | its `ls -l` | DotForge's (new) |
| `cat` | bat | its `cat` | PowerShell's |
| `touch`, `env` | none | its own | DotForge's |
| `rm`, `cp`, `mv`, `sort`, `sleep`, `tee`, `echo`, `pwd`, `mkdir`, `rmdir` | none | its own | PowerShell's |
| `find`, `grep`, `xargs` | none; fd and rg keep their own names | Microsoft's has them; for uutils', findutils has `find` and `xargs` | Windows' `find` |
| `paste`, `wc`, `head` and the rest | none | its own | nothing |

DotForge's old `paste` reads the clipboard, so it's now called `put`, the pair of `yank` (selected; the name `put` is proposed).

#### PowerShell's own names: how they are replaced

`rm`, `sort` and `cat` are aliases that scripts and modules use too.

| Option | Pros | Cons |
|---|---|---|
| **A. Only in the line you type** (selected 2026-12-31) | Scripts and modules keep working. Both coreutils behave the same | DotForge reads each typed line. `Get-Command rm` still shows PowerShell's |
| B. Replace the aliases | Simple, and `Get-Command` shows the truth | `rm -Recurse` or `sort Name` in a script or module breaks |

Either way, `ps | sort CPU` typed at the prompt goes to coreutils' `sort`. Use `Sort-Object` there.

**Quoted wildcards stay quoted.** Coreutils expands `*` itself, and PowerShell removes your quotes, so `rm '*.txt'` would delete every text file. DotForge
hands the quotes through, and does the same for variables.

**The rule:** a DotForge command never takes the name of a core tool that does something else.

A Microsoft coreutils that is there already stays as you had it. On your PC, on 2026-12-31, all its commands were on, but its code wasn't in your
profile, so nothing you typed went to it. Once `coreutils` is in `Tools`, DotForge does that part itself.

Turning names on or off in Microsoft's needs administrator rights, so only `Install-DFTool` does it, never a new shell. When you add bat or eza
later, DotForge says which name to turn off, as it does now.

### C2. Which coreutils

| Option | Pros | Cons |
|---|---|---|
| **A. Both, in a `coreutils` role where one wins** (selected) | Both are popular, and people choose | Two records for one job |
| B. Only Microsoft's | One package with `find`, `xargs` and `grep` | Needs administrator rights, and changes the profile |
| C. Only uutils' | No administrator rights, profile untouched | No `find` or `grep` |

Names (proposed): `coreutils` is Microsoft's and `uutils` the other. If neither is named in `Defaults`, Microsoft's wins. With both installed and
`uutils` named, Microsoft's code in the profile would still win, so the plan tells you to remove one.

### C3. findutils

| Option | Pros | Cons |
|---|---|---|
| **A. A tool of its own** (selected) | `xargs` and `find` for those who use uutils' coreutils, or none | Most people use fd and rg instead |
| B. No tool of its own | Nothing to clash | No `xargs` without Microsoft's coreutils |

It comes from scoop only. Windows' own `find` comes before it on `PATH`, so DotForge gives it the name `find` when it's requested (proposed). With
Microsoft's coreutils you don't need it: that brings both. Your only `xargs` comes from there too.

**How it works (proposed)**

- **Both:** the record lists the names it takes in typed lines, and what each may replace. A name that bat, eza or you defined isn't touched.
- **Microsoft's:** where its own code is in the profile, that code does the work. It would beat bat and eza, so when `Install-DFTool` installs it, setup
  turns off those names in it, and the plan says so first. If that fails, coreutils is uninstalled again.
- **The warning about clashing commands** no longer mentions `touch` and `env`: coreutils is meant to have them.
- **uutils' from scoop** needs Microsoft's C++ runtime, as ouch does. winget and Chocolatey bring it along. `Get-DFToolStatus` says when it's missing.
- **uutils' from cargo** isn't offered: its crate builds one `coreutils.exe` without the separate commands. findutils' crate does have them.

### C4. 7-Zip from winget

| Option | Pros | Cons |
|---|---|---|
| **A. Setup finds its folder, and a new shell puts it on `PATH`** (proposed) | `7z` works from both sources. DotForge does something like it for GPG | Other programs still don't find `7z` |
| B. winget's `7zip.7zr` | Made for the command line only | Its command is `7zr`, and it can't open zip or rar |
| C. Only scoop | Nothing to add | Someone who has 7-Zip's normal install gets a second copy |

### C5. git and PowerShell

| Option | Pros | Cons |
|---|---|---|
| **A. Install and update, and nothing else** (proposed) | delta, lazygit, gh and posh-git can say that they need git. Your settings stay yours | No defaults for a new user |
| B. Also set good defaults for git | A better start for new users | Your git settings are personal, and dotfiles usually hold them |

DotForge doesn't update or remove the PowerShell it runs in (proposed). scoop refuses to while it runs, and another installer could close the shell
halfway, and an SSH connection with it. `Update-DFTool` shows the new version and the command to run in `cmd`.

The `+git` group now includes git (proposed). A tool and a group may share a name only when the tool is in that group.

`Install-DFTool lazygit` also plans git when it's missing (proposed). The plan lists it before anything is installed, and the same goes for every
tool that can't work without another.

### C6. The `+core` group

| Option | Pros | Cons |
|---|---|---|
| **A. Leave it as it is** (proposed) | Nobody who uses `+core` suddenly gets new tools | You name the new ones yourself |
| B. Add them | One word for a new PC | coreutils changes how typed commands behave, which nobody asked for with `+core` |

Groups can be decided later, all together.

### C7. difftastic and git

| Option | Pros | Cons |
|---|---|---|
| **A. Only when `Defaults` names it** (proposed) | `git diff` stays usable for patches until you decide otherwise | One more line in your config |
| B. Whenever you have difftastic and not delta | No config needed | `git diff > my.patch` silently stops giving a patch, also in scripts |

The reasoning is mine: difftastic's output is for reading only.

### C8. Packages winget can't find

| Option | Pros | Cons |
|---|---|---|
| **A. A second command in winget's record** (proposed) | Updating and removing work. Any manager can use it | It depends on how winget names its own entries, which Microsoft doesn't document |
| B. Say that it failed | Nothing to maintain | yq and ffmpeg could never be updated or removed, and a failed setup couldn't be backed out |
| C. Offer them from scoop only | Avoids the fault | Many people only have winget, and other packages may have the same fault |

Seen with winget 1.11.510 and 1.30.320.

## Chunks

Each is built, tested and pushed before the next. All real installs happen in the virtual machine. **Nothing touches this PC's SSH, network,
firewall or programs, and nothing needs a restart, until you're back.**

### Chunk 1: archives

- [x] `7zip` and `ouch`, each tried from every source
- [x] ouch also from cargo: its crate builds the same program
- [x] DotForge's `paste` becomes `put`

### Chunk 2: git and PowerShell

- [x] `git` and `powershell`: install, update, and leave the running PowerShell alone
- [x] The tools that can't work without git ask for it: lazygit, posh-git, gitsign. delta and gh also do things without it

### Chunk 3: coreutils and findutils

- [x] The role, with `coreutils` (Microsoft's) and `uutils`
- [x] Each name goes where C1 says, for both of them. Microsoft's names are turned on and off only by `Install-DFTool`, and put back if it fails
- [x] `touch` and `env` go to the winner; without one they stay DotForge's
- [x] `findutils`
- [x] Removal leaves the profile as it was

### Chunk 4: small everyday tools

- [x] `sd`, `yq`, `hexyl`, `hyperfine`, `difftastic`, `sed`, `diffutils`: install, update, remove, and completions where there are any
- [x] difftastic can fill the `diff` role, when you name it

### Chunk 5: programs that file previews use

- [x] `file`, `chafa`, `ffmpeg`, `imagemagick`, `poppler`, `exiftool`. They prepare for yazi, the next big one

### When you're back

- [ ] Try the new tools on your PC with a dev build
