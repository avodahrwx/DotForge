# The Unix commands: coreutils, uutils and findutils

**Audience:** DotForge users who want `rm -rf`, `head` or `wc` in PowerShell, or who already have a coreutils.  
**Topic:** which program runs when you type `cat`, `ls`, `rm` or `touch`, and what to do when Microsoft's coreutils gets in the way of bat or eza.  
**Goal:** every command name runs the version you expect.

## Which one runs

Name the one you want in `Tools`:

| Tool | What it is |
| --- | --- |
| `coreutils` | [Microsoft's build](https://github.com/microsoft/coreutils). It has `find`, `grep` and `xargs` too. Needs administrator rights to install, and adds code to your PowerShell profile |
| `uutils` | [The original](https://github.com/uutils/coreutils) that Microsoft's is built from. Leaves your profile alone |
| `findutils` | `find` and `xargs`, to go with `uutils`. fd and rg do the same work with fewer words |

With both `coreutils` and `uutils`, Microsoft's wins unless you set `Defaults = @{ coreutils = 'uutils' }`. It's better to have only one: Microsoft's code in your profile takes the commands before uutils can.

Each name goes to the first of these that you have:

| You type | 1. A better tool | 2. Your coreutils | 3. Without either |
| --- | --- | --- | --- |
| `ls` | eza or lsd | `ls` | `Get-ChildItem` |
| `la`, `ll` | eza or lsd | `ls -A`, `ls -l` | `Get-ChildItem`; `la` with hidden files |
| `cat` | bat | `cat` | `Get-Content` |
| `touch`, `env` | | its own | DotForge's `New-DFFile`, `Get-DFEnv` |
| `cp`, `echo`, `mkdir`, `mv`, `pwd`, `rm`, `rmdir`, `sleep`, `sort`, `tee` | | its own | PowerShell's |
| `find` | | Microsoft's, or findutils' | Windows' `find`, which searches text |

An alias or function that you defined under one of these names always stays.

### What changes when you type `rm` or `sort`

With a coreutils, these are the Unix commands, with Unix options: `rm -rf old`, not `rm -Recurse -Force old`. They pass text, not objects: `ps | sort CPU` no longer sorts by CPU. Use the full names for that: `Remove-Item`, `Sort-Object`.

**Only the line you type changes.** In scripts, in modules and in functions you define, `rm` and `sort` are still PowerShell's. `Get-Command rm` shows PowerShell's too.

With Microsoft's coreutils, load DotForge below its code in your profile. That code replaces the step that reads what you type, so names from other tools, such as diffutils' `diff`, are lost when it comes later.

Quotes work as on Linux: `rm '*.txt'` means a file with that name, and `rm *.txt` means every text file.

## When Microsoft's coreutils takes a command from bat or eza

Coreutils for Windows adds a hook to your PowerShell profile that rewrites some command names to `<name>.cmd` *before PowerShell looks them up*. No alias or function can win against that, because the name is changed before resolution starts. The confusing part: `Get-Command cat` still reports DotForge's version, so everything looks right while typing `cat` actually runs coreutils.

The commands that usually collide are `cat` (bat) and `ls`/`la` (eza or lsd). When `Install-DFTool coreutils` installs it, DotForge turns those off in coreutils for you, if you have the other tool. It never changes a coreutils that was there already.

`Register-DFTool` detects this and warns once per session, listing the affected commands and the fix.

### See the conflicts

```powershell
Import-Module DotForge
Get-DFCommandConflict | Format-Table Command, ShadowedBy, WouldResolveTo, Ignored, DisableWith
```

In a shell where the coreutils hook is active, the output looks like this. With no conflicts, it prints nothing.

<!-- output: varies -->
```text
Command ShadowedBy WouldResolveTo Ignored DisableWith
------- ---------- -------------- ------- -----------
cat     coreutils  bat            False   cat
la      coreutils  eza            False   ls
```

`DisableWith` is the name to give `coreutils-manager`. It differs from `Command` for `la`: there is no separate `la` utility, and coreutils adds `la` only while `ls` is enabled, so disabling `ls` removes both.

The hook is loaded only by the console host's profile, so in hosts that don't load it (the VS Code terminal, for example) there is genuinely no conflict, and none is reported.

### Pick a side

Resolving a conflict needs administrator rights and is your choice to make, so for a coreutils that DotForge didn't install, it only prints the command.

#### Keep bat's and eza's

Run this once in an elevated shell. It persists across coreutils upgrades, because the installer regenerates its profile block from this list:

<!-- system -->

```powershell
coreutils-manager disable cat ls
```

Check the result with `coreutils-manager status` (no elevation needed). Undo it with `coreutils-manager enable cat ls`.

#### Keep coreutils' versions

List the commands in `IgnoreConflicts` to accept coreutils' version and silence the warning for them:

```powershell
$DFConfig = @{ IgnoreConflicts = @('cat', 'ls') }
Import-Module DotForge
Start-DFSession -Config (@{ Tools = @('+core'); IgnoreConflicts = @('cat', 'ls') })
Get-DFCommandConflict -IncludeIgnored | Format-Table Command, Ignored
```

`-IncludeIgnored` shows ignored conflicts too, marked `Ignored = True`; without it they're left out.

#### Turn the check off

```powershell
$DFConfig = @{ SkipConflictCheck = $true }
Import-Module DotForge
Start-DFSession -Config (@{ Tools = @('+core'); SkipConflictCheck = $true })
```

The check is cheap: it reads the same list the coreutils hook uses, and costs nothing when coreutils isn't installed.

## Things to avoid

- Don't hand-edit the `DO NOT MODIFY -- coreutils` block in your profile. The coreutils installer regenerates it on every upgrade.
- Don't rely on `Get-Command` to check which version runs; it can't see the rewrite.

## Troubleshooting

| Symptom | Cause | Fix |
| --- | --- | --- |
| `rm: unexpected argument '-R' found` | you typed PowerShell's options, and `rm` is coreutils' | `rm -r`, or `Remove-Item -Recurse` |
| uutils' commands print nothing | Microsoft's C++ runtime is missing; scoop doesn't bring it | `winget install Microsoft.VCRedist.2015+.x64` |
| `cat` prints plain text, without bat's colors | coreutils' `cat` wins | `coreutils-manager disable cat` (elevated), or accept it with `IgnoreConflicts`. |
| `coreutils-manager disable la` fails | there is no `la` utility | Disable `ls`; that removes `la` too. |
| The warning appears again after a coreutils upgrade | a new utility now collides | Run `Get-DFCommandConflict` and handle the new name. |
| The check stopped reporting anything after a coreutils upgrade | coreutils changed the internals DotForge reads | Nothing else breaks; see [external dependencies](../external-dependencies.md). |

More on the [troubleshooting page](troubleshooting.md).
