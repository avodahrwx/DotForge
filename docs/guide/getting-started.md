# Getting started

**Audience:** PowerShell users on Windows 11 who are comfortable editing their profile.  
**Topic:** installing DotForge and configuring your command-line tools with it.  
**Goal:** DotForge manages the tools you choose, every new shell loads the ones you want, and you know how to add another.

DotForge can install new tools or adopt tools you already have. When you adopt a tool, DotForge manages its configuration and shell integration while preserving your existing installation. You can choose which integrations load in your shell and, once release is available, stop managing a tool without uninstalling it.

| You want to | Command |
| --- | --- |
| See what you have | `Get-DFToolStatus -Installed` |
| Adopt a tool you have | `Initialize-DFTool bat` |
| Install a tool you don't have | `Install-DFTool bat` |
| Use a tool in this shell only | `Register-DFTool bat` |
| Load a tool in every shell | Add it to `Tools` in your config |
| Get everything your config asks for, on a new PC too | `Sync-DFTool` |
| Stop loading a tool | Take it out of `Tools` in your config |
| Keep a tool, without DotForge managing it | `Reset-DFTool bat` |
| Uninstall a tool | `Remove-DFTool bat` |
| Leave DotForge, and keep your tools and settings | [`Reset-DFTool +managed`](safety.md#undo-everything), before you uninstall it |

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

Read the [safety page](safety.md) before you run DotForge on a machine you care about. DotForge keeps the files of your tools under `~\.config` and `~\.local`. When a tool already has data somewhere else, you choose first what happens to it, and DotForge never deletes it.

## Step 1: install the module

Install DotForge from the PowerShell Gallery for your user account:

<!-- system -->

```powershell
Install-PSResource -Name DotForge -Scope CurrentUser
```

## Step 2: see what you have

List the tools on this PC that DotForge knows and doesn't manage yet. This only looks; it starts no program and changes nothing:

```powershell
Import-Module DotForge
Get-DFToolStatus -Adoptable
```

<!-- output: varies -->
```text
Name      State     Installed  Managed  Enabled  Loaded  Detail
----      -----     ---------  -------  -------  ------  ------
bat       Inactive  Yes        No       No       No      can be adopted
fzf       Inactive  Yes        No       No       No      can be adopted
yq        Inactive  Yes        No       No       No      no setup needed: add it to Tools
...
```

[What you have, and what loads](configuration.md#what-you-have-and-what-loads) explains the columns. If the list is empty, go on with [step 4](#step-4-choose-what-loads).

## Step 3: adopt your tools

See what adopting all of them would change. `-WhatIf` shows the plan and nothing else:

```powershell
Import-Module DotForge
Get-DFToolStatus -Adoptable | Initialize-DFTool -WhatIf
```

<!-- output: varies -->
```text
DotForge: adopt existing tools

  btop  file    themes\catppuccin_*.theme beside btop
  peco  file    ~\.config\peco\config.json
  No configuration changes needed: bat, fzf, hexyl, yq

  4  Adopt without configuration changes
  2  Adopt and create configuration files

No software will be installed, updated or removed.
Your current shell will stay as it is.
```

Then adopt the ones you want, or the whole list:

<!-- system -->

```powershell
Import-Module DotForge
Initialize-DFTool bat, fzf
```

1. **Your installation stays as it is.** `Initialize-DFTool` never installs, downloads, updates or removes software, and DotForge never uninstalls a tool it only adopted unless you ask it to with `Remove-DFTool`.
2. **It sets a tool up when that's needed:** folders, a default config file, links, settings for desktop apps. Many tools need none of it. The plan lists every change, and you confirm once.
3. **If a tool already has data of its own, you choose what happens to it.** To keep using it where it is: `Initialize-DFTool docker -Existing Follow`. See [When DotForge finds your existing config](configuration.md#when-dotforge-finds-your-existing-config).
4. **The shell you're in doesn't change.** To use a tool here, run `Register-DFTool bat`. For every shell, go on with step 4.
5. **What a tool needs comes along.** Adopting PSFzf also sets up the fzf you have, and the plan says "needed by PSFzf". If something it needs isn't on this PC, the tool is left as it is and you're told which command solves it.

Running it again is safe: a tool that is managed and complete isn't changed.

## Step 4: choose what loads

`Tools` in your config decides what a new shell loads. Try it in the current shell first:

```powershell
Import-Module DotForge
Start-DFSession -Config @{ Tools = @('+core', '+prompt') }
```

`+core` and `+prompt` are groups; `Get-DFToolGroup` lists them all. When every tool is installed and set up, this prints nothing. On a new PC it ends with notices like these:

<!-- output: varies -->
```text
WARNING: DotForge: 2 requested tools aren't installed: dust, eza. Run Install-DFTool -Missing to install them.
WARNING: DotForge: 3 tools your config asks for are installed but not set up: bat, delta, zoxide.
  Preview: Initialize-DFTool -Requested -WhatIf
  Set up:  Initialize-DFTool -Requested
```

A shell only loads tools that are set up, because setting one up can create files and links. Until then such a tool works as it did before DotForge. The [troubleshooting page](troubleshooting.md) explains each warning.

What each line does:

1. `Import-Module DotForge` loads the module and defines the general helpers (`which`, `touch`, `up`, `mkcd`, …). Nothing else changes yet.
2. `Start-DFSession` sets the XDG base-directory variables (`XDG_CONFIG_HOME` and the rest) and exports them, so the tools themselves use the same folders.
3. Its `Tools` list loads the requested tools that are installed and set up: environment variables, aliases, pickers, completions, prompt and theme.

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

Check the XDG folders DotForge uses:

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

### Make it permanent

Keep your settings in `~/.config/dotforge/config.psd1`. Name the tools you adopted, and the groups you want:

<!-- fragment -->

```powershell
@{
    Tools        = @('bat', 'fzf', '+prompt', '+manual')
    Theme        = 'catppuccin-mocha'
    Defaults     = @{ listing = 'eza' }
    ExcludeTools = @('lsd')
}
```

`+manual` stands for the tools you install by name later, with `Install-DFTool <name>`. To load everything DotForge manages on this PC, adopted tools too, write `+managed`. The [configuration guide](configuration.md) lists every setting.

Then add two lines to your profile, so that every new shell reads that file. Open it with `notepad $PROFILE` (or your editor):

```powershell
Import-Module DotForge
Start-DFSession
```

Open a new terminal to check that it loads without errors.

## Step 5: install new tools

When a tool your config asks for isn't installed, the session says so. Preview the install first with `-WhatIf`:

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
4. Each tool is also set up, as in step 3. The plan lists those changes too.
5. New tools are loaded in the current session right away. `Install-DFTool ripgrep` installs one tool by name. New shells load it when `Tools` has its name or `+manual`; otherwise it's loaded in this shell only, and a message says what to add. See [Which tools load](configuration.md#which-tools-load).

`Install-DFTool` also takes a tool you already have: it sets it up, and loads it here. A few tools need that command, because their setup downloads something; `Initialize-DFTool` then names it.

## When setting up fails, or has to be done again

A tool is set up completely or not at all. If a step fails, everything done for that tool is undone, and a program this run had just installed is uninstalled again. You're told what failed, why, and how to fix it, with the details in `$XDG_STATE_HOME\dotforge\logs`. A file you changed in the meantime is kept, and the message says so. If a run is cut off, by a closed window or a power cut, the next one undoes it before it starts.

A tool whose setup failed isn't loaded. Fix the cause and run the same command again.

A finished step isn't repeated, even if you deleted what it made. To get it back, ask for it:

<!-- system -->

```powershell
Install-DFTool -Name fastfetch -Redo
```

It makes missing links, folders, config files and desktop settings again, and runs the tool's setup script once more. It never overwrites a file or variable that is there: to get a default config file back, rename yours first.

After an update of DotForge, a shell can say that it has new setup steps. This goes through every tool DotForge manages:

<!-- system -->

```powershell
Install-DFTool -Pending -WhatIf
Install-DFTool -Pending
```

Some tools need one more thing before they work. fnm, for example, needs a default Node version. `Install-DFTool` asks whether to install that too, as part of the same plan (`-UseDefaults` includes it); `Initialize-DFTool` only names the command. Until it's there the tool still loads, and each new shell tells you what is missing. `Get-DFToolStatus -NeedsAction` lists those tools, and `Install-DFTool -Pending` offers the fix.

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
btop was updated. The update removed 4 files of its setup; they're back.
fnm was updated. The update changed FNM_DIR for desktop apps; it's ~\.local\share\fnm again.
```

Something you had deleted yourself stays gone. If an update changed something of yours, such as a config file, DotForge tells you and leaves it. The update pickers for winget, scoop and choco (`wup`, `sup`, `cup`) do the same, for every tool DotForge set up. If putting something back fails, that repair is undone, the tool still loads, and you're told what to run.

When another app updates a tool (UniGetUI, or a plain `scoop update`), your next shell notices and repairs it the same way, just after the prompt appears:

```
DotForge: fnm was updated outside DotForge. The update changed FNM_DIR for desktop apps; it's ~\.local\share\fnm again.
```

DotForge couldn't look right before such an update. So if you had deleted one of its files since its last look, that file comes back too. To turn that off, set `RepairAtStart = $false` in your config file. `Get-DFToolStatus` still shows what is missing, and `Install-DFTool <tool> -Redo` puts it back.

### Stop using a tool

There are three ways, and each one leaves your settings and data where they are:

| You want to | Type | The program | DotForge |
| --- | --- | --- | --- |
| Stop loading it in new shells | Take it out of `Tools`, or add it to `ExcludeTools` | stays | goes on managing it |
| Keep it, and look after it yourself | `Reset-DFTool bat` | stays | stops managing it, and undoes what it made |
| Get rid of it | `Remove-DFTool bat` | goes | stops managing it, unless another installation stays |

**To release a tool,** look at the plan first. It says what DotForge undoes, what stays and why, and whether the program needs a line in your profile, to find your settings or to start in each shell:

```powershell
Import-Module DotForge
Reset-DFTool bat -WhatIf
```

<!-- output: varies -->
```text
DotForge: release tools

  bat  your settings stay in ~\.config\bat\bat.conf, and bat needs a line to find them (below)

  Without DotForge, bat doesn't know where your settings are.
  To keep using them, add this to your PowerShell profile:

    $Env:BAT_CONFIG_PATH = "$HOME\.config\bat\bat.conf"
...
```

Then run it without `-WhatIf`. A released tool doesn't load any more, also when your config still asks for it. `Get-DFToolStatus -Released` lists the tools you released, with those lines, and `Initialize-DFTool bat` has DotForge manage it again. See [What releasing a tool does](safety.md#what-releasing-a-tool-does).

**To uninstall a tool,** run:

<!-- system -->

```powershell
Remove-DFTool -Name glow
```

Before it asks, it shows the package, the program and any other installation that stays. With several installations it uninstalls nothing unless it knows which one the package is, and your settings stay as long as one of them does. See [What an uninstall takes](safety.md#what-an-uninstall-takes).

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

`-Prune` offers only what DotForge installed itself and nothing else on this PC needs. DotForge has to have noted which package it installed, the package manager has to list that same package still, and it has to be certain which program that is: otherwise the tool stays, with the reason and the command that uninstalls it. It leaves out a tool you installed by name, and a package manager that still has packages. It never uninstalls without your answer: in a script, or with `-Confirm:$false` or `-UseDefaults`, it only adds. Nothing is offered either while your config has a mistake in it, or names no tool at all.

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
