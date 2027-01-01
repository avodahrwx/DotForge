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

Git for Windows, Cygwin and UnxUtils bring programs with the same names. `Get-DFToolStatus` doesn't count those as `uutils`.

Each name goes to the first of these that you have:

| You type | 1. A better tool | 2. Your coreutils | 3. Without either |
| --- | --- | --- | --- |
| `ls` | eza or lsd | `ls` | `Get-ChildItem` |
| `la`, `ll` | eza or lsd | `ls -A`, `ls -l` | `Get-ChildItem`; `la` with hidden files |
| `cat` | bat | `cat` | `Get-Content` |
| `touch`, `env` | | its own | DotForge's `New-DFFile`, `Get-DFEnv` |
| `cp`, `echo`, `mkdir`, `mv`, `pwd`, `rm`, `rmdir`, `sleep`, `sort`, `tee` | | its own | PowerShell's |
| `find` | | Microsoft's, or findutils' | Windows' `find`, which searches text |

### Choose who gets a name

`Commands` in your config changes that for the names you list. Everything else keeps the order above:

```powershell
Import-Module DotForge
Start-DFSession -Config @{
    Tools    = @('+core')
    Commands = @{ sort = 'powershell'; rm = 'powershell' }
}
```

Each name takes one of these:

| Value | Who gets the name |
| --- | --- |
| a tool in `Tools` | `cat = 'coreutils'`, `ls = 'lsd'`. A tool that lost its role can still have single names |
| `powershell` | PowerShell's own command, or else a program on `PATH`: `find = 'powershell'` is Windows' `find` |
| `dotforge` | DotForge's own: `touch`, `env`, `la`, `ll`, `top` |

- Each name stands alone: `ls = 'powershell'` leaves `ll` and `la` with eza.
- A line that can't work leaves the name as it was, and a warning says who could have it.
- An alias or function you defined above DotForge in your profile gives way to a line in `Commands`, and to bat's and eza's names in the table. One you define below DotForge always wins.
- `Defaults` picks the tool for a whole job. `Commands` wins over it for one name.

### See who has a name

`whence` says what runs when you type a name. It has the flags of zsh's `whence`, and they can be combined (`whence -ca cat`):

| You type | You get |
| --- | --- |
| `whence cat` | what `cat` runs: `bat -pp` |
| `whence -v cat` | a sentence, the reason, and who else has a `cat` |
| `whence -a cat` | everything called `cat`, in the order the shell looks |
| `whence -p cat` | only the program on `PATH` |
| `whence -w cat` | one word: `alias`, `function`, `builtin`, `command` or `none` |
| `whence -f mkdir` | the text of a function |
| `whence -m 'mux*'` | the names that match |
| `whence -s git` | where a link leads |
| `whence` | the names that more than one tool wants, and who has them |

`which` is `whence -c`, as in zsh. For a program it prints only the path, so `& (which git)` works; for an alias or function it says what runs: `cat: runs bat -pp`.

In a script, use `Get-DFCommandChoice`. It returns objects:

<!-- output: varies -->
```powershell
Import-Module DotForge
Get-DFCommandChoice sort | Format-Table Command, Runs, Why
```

### What changes when you type `rm` or `sort`

With a coreutils, these are the Unix commands, with Unix options: `rm -rf old`, not `rm -Recurse -Force old`. They pass text, not objects: `ps | sort CPU` no longer sorts by CPU. Use the full names for that: `Remove-Item`, `Sort-Object`.

**Only the line you type changes.** In scripts, in modules and in functions you define, `rm` and `sort` are still PowerShell's. `Get-Command rm` shows PowerShell's too.

With Microsoft's coreutils, load DotForge below its code in your profile. That code replaces the step that reads what you type, so names from other tools, such as diffutils' `diff`, are lost when it comes later.

Quotes work as on Linux: `rm '*.txt'` means a file with that name, and `rm *.txt` means every text file.

## When Microsoft's coreutils takes a command from bat or eza

Coreutils for Windows adds a hook to your PowerShell profile that rewrites some command names to `<name>.cmd` *before PowerShell looks them up*. No alias or function can win against that, because the name is changed before resolution starts. The confusing part: `Get-Command cat` still reports DotForge's version, so everything looks right while typing `cat` actually runs coreutils.

The commands that usually collide are `cat` (bat) and `ls`/`la` (eza or lsd). When `Install-DFTool coreutils` installs it, DotForge turns those off in coreutils for you, if you have the other tool. In a coreutils that was there already, it changes only the names in `Commands`.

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

Say in `Commands` who should have the name:

```powershell
Import-Module DotForge
Start-DFSession -Config @{ Tools = @('+core'); Commands = @{ cat = 'bat'; ls = 'coreutils' } }
```

- **For `coreutils`**, that's all: its version stays, and the warning goes.
- **For anything else**, coreutils has to give the name up. Run `Initialize-DFTool coreutils`: its plan shows which names it turns off, and it asks Windows for administrator rights. A new shell then has the change. It holds for every user of the PC, and through updates of coreutils.

Delete the line and run `Initialize-DFTool coreutils` again, and the name goes back to what it was. `la` can't be turned off alone: it goes with `ls`.

You can also do it yourself, in a shell with administrator rights: `coreutils-manager disable cat`, `coreutils-manager enable cat`, and `coreutils-manager status` for the list.

#### Turn the check off

```powershell
Import-Module DotForge
Start-DFSession -Config (@{ Tools = @('+core'); SkipConflictCheck = $true })
```

The check is cheap: it reads the same list the coreutils hook uses, and costs nothing when coreutils isn't installed.

## Things to avoid

- Don't hand-edit the `DO NOT MODIFY -- coreutils` block in your profile. The coreutils installer regenerates it on every upgrade.
- Don't rely on `Get-Command` to check which version runs; it can't see the rewrite. `whence` can.

## Troubleshooting

| Symptom | Cause | Fix |
| --- | --- | --- |
| `rm: unexpected argument '-R' found` | you typed PowerShell's options, and `rm` is coreutils' | `rm -r`, or `Remove-Item -Recurse` |
| uutils' commands print nothing | Microsoft's C++ runtime is missing; scoop doesn't bring it | `winget install Microsoft.VCRedist.2015+.x64` |
| `cat` prints plain text, without bat's colors | coreutils' `cat` wins | `Commands = @{ cat = 'bat' }`, then `Initialize-DFTool coreutils` |
| `coreutils-manager disable la` fails | there is no `la` utility | Disable `ls`; that removes `la` too. |
| The warning appears again after a coreutils upgrade | a new utility now collides | Run `Get-DFCommandConflict` and handle the new name. |
| The check stopped reporting anything after a coreutils upgrade | coreutils changed the internals DotForge reads | Nothing else breaks; see [external dependencies](../external-dependencies.md). |

More on the [troubleshooting page](troubleshooting.md).
