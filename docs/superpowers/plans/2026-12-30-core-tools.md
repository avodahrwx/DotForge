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

### C1. Who gets a name

| Option | Pros | Cons |
|---|---|---|
| **A. The tool that does it best** (selected) | `cat` is bat's and `ls`, `ll` and `la` are eza's or lsd's when you have them. Everything else works as on Linux | A name can mean something else on a PC with other tools |
| B. Only names that nothing else uses | Nothing you type now changes | No `rm -rf` or `cp -r`, and those are why many people install it |
| C. Everything goes to coreutils | No extra step | bat and eza stop working under their usual names |

So, for each name:

| Name | Who gets it | Why |
|---|---|---|
| `cat` | bat; without it, Microsoft's coreutils | bat adds colors and paging |
| `ls`, `ll`, `la`, `tree` | eza or lsd; without them, Microsoft's coreutils has `ls` and `la` | Icons, colors, git |
| `touch` | coreutils, else DotForge's | Theirs can also set a date or copy one from another file |
| `env` | coreutils, else DotForge's | Theirs can run a program with a variable set (`env DEBUG=1 app`). DotForge's list, with its colors and wildcards, stays as `Get-DFEnv` |
| `paste` | coreutils | Theirs joins files side by side. DotForge's reads the clipboard, so it's now called `put`, the pair of `yank` (selected; the name `put` is proposed) |
| `find`, `grep` | coreutils. fd and rg keep their own names | They take other options, so an alias would break commands you copy |
| `rm`, `cp`, `mv`, `sort`, `sleep` and other PowerShell names | Microsoft's coreutils takes them, when you type them (not in scripts). uutils' doesn't | DotForge never replaces PowerShell's own commands, and with uutils' that includes `cat` and `ls`. Microsoft's installer does it by itself, and `rm -Recurse` then no longer works |

**The rule:** a DotForge command never takes the name of a core tool that does something else.

On your PC you already turned off exactly the names that DotForge uses and kept `rm`, `cp` and `sort`. A coreutils that is there already stays as it is;
to give it `touch`, `env` and `paste`, turn those three on yourself, or run `Install-DFTool coreutils -Redo`, which shows the change first.

Turning names on or off in Microsoft's needs administrator rights, so only `Install-DFTool` does it, never a new shell. When you add bat or eza
later, DotForge says which name to turn off, as it does now.

### C2. Which coreutils

| Option | Pros | Cons |
|---|---|---|
| **A. Both, in a `coreutils` role where one wins** (selected) | Both are popular, and people choose | Two records for one job |
| B. Only Microsoft's | One package with `find`, `xargs` and `grep` | Needs administrator rights, and changes the profile |
| C. Only uutils' | No administrator rights, profile untouched | PowerShell's own `rm` and `sort` keep their names. No `find` or `grep` |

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

- **uutils':** its role block points `touch` and `env` at its own programs. Every other name either works already or is PowerShell's. No new core code.
- **Microsoft's:** when `Install-DFTool` sets it up, it turns off the names that bat, eza or lsd get on this PC, and lists them in the plan first.
  If setup fails, they are turned on again.
- **The warning about clashing commands** no longer mentions `touch` and `env`: coreutils is meant to have them.
- **uutils' from scoop** may need Microsoft's C++ runtime, as ouch does. winget brings it along. To check first.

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

- [ ] The role, with `coreutils` (Microsoft's) and `uutils`
- [ ] Each name goes where C1 says, for both of them. Microsoft's names are turned on and off only by `Install-DFTool`, and put back if it fails
- [ ] `touch` and `env` go to the winner; without one they stay DotForge's
- [ ] `findutils`
- [ ] Removal leaves the profile as it was

### Chunk 4: small everyday tools

- [ ] `sd`, `yq`, `hexyl`, `hyperfine`, `difftastic`, `sed`, `diffutils`: install, update, remove, and completions where there are any
- [ ] difftastic can fill the `diff` role, when you name it

### Chunk 5: programs that file previews use

- [ ] `file`, `chafa`, `ffmpeg`, `imagemagick`, `poppler`, `exiftool`. They prepare for yazi, the next big one

### When you're back

- [ ] Try the new tools on your PC with a dev build
