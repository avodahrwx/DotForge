# Getting started

**Audience:** PowerShell users on Windows 11 who are comfortable editing their profile.  
**Topic:** installing DotForge and configuring your command-line tools with it.  
**Goal:** a profile that sets up only the tools you request on each new shell, plus one new tool installed with DotForge.

## Before you start

You need:

- PowerShell 7.2 or later (`pwsh`, not Windows PowerShell 5.1).
- Windows 11.
- At least one package manager: [scoop](https://scoop.sh), [winget](https://learn.microsoft.com/windows/package-manager/winget/) or [Chocolatey](https://chocolatey.org/). DotForge installs tools through it.
- [fzf](https://github.com/junegunn/fzf), for the fuzzy pickers. It's optional, but most of the interactive commands need it.
- A [Nerd Font](fonts.md) selected in your terminal, for icons. Optional: without one, DotForge turns icons off and says how to install one (`Install-DFNerdFont`).

Check your PowerShell version:

```powershell
$PSVersionTable.PSVersion.ToString()
```

<!-- output: varies -->
```text
7.6.6
```

Read the [safety page](safety.md) before you run DotForge on a machine you care about. Configuring a tool can move where it keeps its files. For example, DotForge points rustup at `~\.local\share\rustup`, and a toolchain installed in the old location is no longer found.

## Step 1: install the module

Install DotForge from the PowerShell Gallery for your user account:

<!-- system -->

```powershell
Install-PSResource -Name DotForge -Scope CurrentUser
```

## Step 2: try it in one session

Configure your tools in the current shell only, to see what DotForge does before you commit to it:

```powershell
Import-Module DotForge
Start-DFSession -Config @{ Tools = @('+core', '+prompt') }
```

When every requested tool is installed and set up, it prints nothing. On a new PC it ends with notices like these:

<!-- output: varies -->
```text
WARNING: DotForge: 2 requested tools aren't installed: bat, eza. Run Install-DFTool -Missing to install them.
WARNING: DotForge: 3 tools aren't set up, so they weren't loaded: delta, fzf, zoxide. Run Install-DFTool -Pending.
```

A shell only loads tools that are set up, because setting one up can create files and links. You ask for that once, with a plan to look at first ([step 5](#step-5-install-and-set-up-your-tools)). Until then such a tool works as it did before DotForge.

What each line does:

1. `Import-Module DotForge` loads the module and defines the general helpers (`which`, `touch`, `up`, `mkcd`, …). Nothing else changes yet.
2. `Start-DFSession` sets the XDG base-directory variables (`XDG_CONFIG_HOME` and the rest) and exports them, so the tools themselves use the same folders.
3. Its `Tools` list loads the requested tools that are installed and set up: environment variables, aliases, pickers, completions, prompt and theme. The others are named, with the command to run next.

The [troubleshooting page](troubleshooting.md) explains each warning.

## Step 3: see what changed

List the tools you already have that DotForge knows, and hasn't set up. This only looks; it starts no program and changes nothing:

```powershell
Import-Module DotForge
Get-DFToolStatus -Installed -Unmanaged
```

<!-- output: varies -->
```text
Name      State     Installed  Managed  Enabled  Loaded  Detail
----      -----     ---------  -------  -------  ------  ------
bat       Inactive  Yes        No       No       No      can be set up: Install-DFTool bat; DotForge has no record of ...
yq        Inactive  Yes        No       No       No      nothing to set up: add it to Tools; DotForge has no record of ...
...
```

To use one of them through DotForge, add it to `Tools` and run `Install-DFTool -Pending` ([step 5](#step-5-install-and-set-up-your-tools)). [What you have, and what loads](configuration.md#what-you-have-and-what-loads) explains the columns.

Look up one tool's record to see what DotForge will do with it:

```powershell
Import-Module DotForge
Get-DFTool -Name bat | Select-Object name, executable, description
```

```text
name executable description
---- ---------- -----------
bat  bat.exe    Modern cat replacement with syntax highlighting and Git integration
```

Check the XDG folders DotForge set up:

```powershell
Import-Module DotForge
Start-DFSession -Config @{ Tools = @() }
Get-DFEnv XDG*
```

```text
XDG_BIN_HOME=...\.local\bin
XDG_CACHE_HOME=...\.cache
XDG_CONFIG_HOME=...\.config
XDG_DATA_HOME=...\.local\share
XDG_STATE_HOME=...\.local\state
```

The paths are under your home folder unless you set the variables yourself first; DotForge never overrides a value that is already set. `XDG_BIN_HOME` is also added to the end of `PATH`, so programs installed there (Claude Code's own installer puts `claude.exe` there) are found.

## Step 4: make it permanent

Add the same two lines to your profile so every new shell is configured. Open your profile with `notepad $PROFILE` (or your editor), and add:

```powershell
Import-Module DotForge
Start-DFSession -Config @{ Tools = @('+core', '+prompt', '+manual') }
```

`+manual` stands for the tools you install by name later, with `Install-DFTool <name>`.

To customize what DotForge does (tools, themes, and which tool wins `ls`), keep your settings in
`~/.config/dotforge/config.psd1` instead. The [configuration guide](configuration.md) lists every
setting:

<!-- fragment -->

```powershell
@{
    Tools        = @('+core', '+prompt', '+manual')
    Theme        = 'catppuccin-mocha'
    Defaults     = @{ listing = 'eza' }
    ExcludeTools = @('lsd')
}
```

Then `Start-DFSession`, with no `-Config`, reads that file:

```powershell
Import-Module DotForge
Start-DFSession
```

Open a new terminal to check that it loads without errors.

## Step 5: install and set up your tools

When a requested tool isn't installed or set up, the session says so and points here. Preview the install first with `-WhatIf`:

```powershell
Import-Module DotForge
Start-DFSession -Config @{ Tools = @('ripgrep') }
Install-DFTool -Missing -WhatIf
```

<!-- output: varies -->
```text
  stage 1  scoop: ripgrep (ripgrep)
  ripgrep  file    ~\.config\ripgrep\ripgreprc
```

Then install everything that's missing at once:

<!-- system -->

```powershell
Import-Module DotForge
Start-DFSession
Install-DFTool -Missing
```

1. `Install-DFTool` builds one plan: a source for each tool (scoop, winget, choco, or a registry such as npm or the PowerShell Gallery), in stages, so that a manager or runtime installs before the tools that need it (for example fnm, then node, then a tool from npm).
2. It never installs something you didn't ask for. When a tool needs a manager you don't have (say, a JavaScript package manager), it asks which one, showing a default; Enter keeps it. Third-party feeds (a scoop bucket) and admin prompts (choco) appear in the plan before you confirm.
3. `-UseDefaults` answers every question with the default and doesn't ask for confirmation. From a script with no one to ask, and no `-UseDefaults`, only the tools that need no decision are installed; the rest are reported with the reason.
4. Each tool is also set up: its folders, links and default config files are created, and its one-time setup runs. The plan lists these changes too. If a tool already has data of its own, you choose what happens to it first; see [When DotForge finds your existing config](configuration.md#when-dotforge-finds-your-existing-config).
5. New tools are configured in the current session right away. `Install-DFTool -Name ripgrep` installs one tool by name. New shells load it when `Tools` has its name or `+manual`; otherwise it's loaded in this shell only, and a message says what to add. See [Which tools load](configuration.md#which-tools-load).

`Install-DFTool` also works on tools you already have: it sets them up. A tool that isn't set up isn't loaded. To see what's left to set up on this PC, and then do it, run:

<!-- system -->

```powershell
Install-DFTool -Pending -WhatIf
Install-DFTool -Pending
```

A finished step isn't repeated, even if you deleted what it made. To get it back, ask for it:

<!-- system -->

```powershell
Install-DFTool -Name fastfetch -Redo
```

It makes missing links, folders, config files and desktop settings again, and runs the tool's setup script once more. It never overwrites a file or variable that is there: to get a default config file back, rename yours first.

A tool is set up completely or not at all. If a step fails, everything done for that tool is undone, and a program this run had just installed is uninstalled again. You're told what failed, why, and how to fix it, with the details in `$XDG_STATE_HOME\dotforge\logs`. A file you changed in the meantime is kept, and the message says so. If a run is cut off, by a closed window or a power cut, the next `Install-DFTool` undoes it before it starts.

A tool whose setup failed isn't loaded. Fix the cause and run `Install-DFTool <tool>` again.

Some tools need one more thing before they work. fnm, for example, needs a default Node version. `Install-DFTool` asks whether to install that too, as part of the same plan (`-UseDefaults` includes it). If you say no, or the install fails, the tool still loads, and each new shell tells you what is missing until it's there. `Get-DFToolStatus -NeedsAction` lists those tools, and `Install-DFTool -Pending` offers the fix again.

## Updating and removing tools

To see updates for the active tools in your session, run the following command:

<!-- system -->

```powershell
Update-DFTool
```

The table shows `Tool`, `Manager`, `Installed`, and `Update`. The update column says `up to date`, `unknown`, or shows the available version. A runtime that a version manager owns (node through fnm or mise, Python through uv or pymanager) isn't updated here; the column names the manager to update it with.

To update every active tool with an available update, run the following command:

<!-- system -->

```powershell
Update-DFTool -All
```

Use `-Name` to update selected tools. Use `-WhatIf` to show the update plan without changing packages:

<!-- system -->

```powershell
Update-DFTool -Name fzf, bat -WhatIf
```

DotForge asks only the managers in the tool's own `packages` sources. It asks them in install precedence order. If a tool is installed through two managers, the table shows the first manager that reports it.

An update can break a tool's setup: some packages delete the files beside the program, or set a variable to their own folder. `Update-DFTool` looks right before and right after each update, and puts DotForge's own files, links and desktop settings back:

```
btop was updated. The update removed 4 files DotForge made; they're back.
fnm was updated. The update changed FNM_DIR for desktop apps; it's ~\.local\share\fnm again.
```

Something you had deleted yourself stays gone. If an update changed something of yours, such as a config file, DotForge tells you and leaves it. The update pickers for winget, scoop and choco (`wup`, `sup`, `cup`) do the same, for every tool DotForge set up. If putting something back fails, that repair is undone, the tool still loads, and you're told what to run.

When another app updates a tool (UniGetUI, or a plain `scoop update`), your next shell notices and repairs it the same way, just after the prompt appears:

```
DotForge: fnm was updated outside DotForge. The update changed FNM_DIR for desktop apps; it's ~\.local\share\fnm again.
```

DotForge couldn't look right before such an update. So if you had deleted one of its files since its last look, that file comes back too. To turn that off, set `RepairAtStart = $false` in your config file. `Get-DFToolStatus` still shows what is missing, and `Install-DFTool <tool> -Redo` puts it back.

To remove a package, run the following command:

<!-- system -->

```powershell
Remove-DFTool -Name glow
```

After you add tools to `Tools` in your config, install and set up what this PC doesn't have yet:

<!-- system -->

```powershell
Sync-DFTool -WhatIf
Sync-DFTool
```

It shows one plan and asks once. A tool you took out of `Tools` no longer loads in new shells, but stays installed. `Sync-DFTool` names it. With `-Prune` it also says whether it can be uninstalled, and asks first:

<!-- system -->

```powershell
Sync-DFTool -Prune -WhatIf
Sync-DFTool -Prune
```

`-Prune` offers only what DotForge installed itself and nothing else on this PC needs. It leaves out a tool you installed by name, and a package manager that still has packages. It never uninstalls without your answer: in a script, or with `-Confirm:$false` or `-UseDefaults`, it only adds. Nothing is offered either while your config has a mistake in it, or names no tool at all.

`Remove-DFTool` removes only the package. If another tool on this PC depends on it, also one that this shell didn't load, DotForge refuses and names the dependents, unless you name them too (`Remove-DFTool fzf, PSFzf`): then they are removed first. Use `-Force` to remove the requested tool anyway. Use `-IncludeDependents` to remove dependents first; DotForge shows the order and asks once for the whole removal.

A manager that still has packages installed also needs `-Force`. DotForge lists those packages and never removes them as dependents. A version manager (fnm, mise) always needs `-Force`, because it can't list what it installed. After a removal, DotForge reports seeded files, recorded setup changes, and the tool's entry in your `Tools` setting. It keeps the setup record, so reinstalling does not run setup twice. Aliases and functions stay in the current shell until you open a new one.

Some managers need administrator rights (choco). In an elevated shell the command just runs. Otherwise DotForge runs it through gsudo when it is installed, else through Windows' `sudo` when it is on in inline mode, else in a separate administrator window, which shows one UAC prompt and reports only whether the command succeeded. When no one can answer the prompt (a scheduled task, `-NonInteractive`), an install uses the tool's next source, and an update or removal reports that it needs administrator rights.

## Next steps

- [Configuration](configuration.md): every configuration key, themes, and choosing which tool fills each role.
- [Tools](tools.md): the tools DotForge configures, and the commands each one adds.
- [Fonts and icons](fonts.md): install a Nerd Font and see which icons depend on it.
- [Pickers and helpers](pickers-and-helpers.md): the fuzzy pickers and general commands you get from importing the module.
- [Package catalog](package-catalog.md): `trifle`, which searches every package catalog at once.
- [Reference](../reference.md): every command and parameter.

## Troubleshooting

| Symptom | Cause | Fix |
| --- | --- | --- |
| `Install-PSResource` is not recognized | Windows PowerShell 5.1, or PowerShell 7 older than 7.4 without PSResourceGet | Run `pwsh`, or use `Install-Module DotForge -Scope CurrentUser`. |
| `No supported package managers found` | none of scoop, winget or choco is on `PATH` | Install one; `Register-DFTool` still works without one. |

More symptoms and fixes are on the [troubleshooting page](troubleshooting.md).
