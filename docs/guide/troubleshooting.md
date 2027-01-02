# Troubleshooting

**Audience:** anyone seeing a DotForge warning, an error, or a command that doesn't behave as expected.  
**Topic:** every message DotForge prints, what causes it, and how to fix it.  
**Goal:** find your symptom, then fix it.

Messages are listed by area. Search this page for the text of the message you see; the parts in `<angle brackets>` vary.

## First checks

Most problems come from one of these. Check them in one go:

```powershell
Import-Module DotForge
Start-DFSession -Config @{ Tools = @() }
"PowerShell $($PSVersionTable.PSVersion)"
"DotForge $((Get-Module DotForge).Version)"
"fzf: $([bool](Get-Command fzf -ErrorAction Ignore))"
Get-DFEnv XDG_CONFIG_HOME
```

<!-- output: varies -->
```text
PowerShell 7.6.6
DotForge 0.7.0
fzf: True
XDG_CONFIG_HOME=C:\Users\you\.config
```

Then see which tools were configured and which were skipped, and why:

```powershell
Import-Module DotForge
Start-DFSession -Config @{ Tools = @('+core') }
Get-DFToolStatus
```

<!-- output: varies -->
```text
DotForge: bat registered
DotForge: 'lazygit.exe' not available - skipping lazygit
...
```

## Setup and profile

| Message or symptom | Cause | Fix |
| --- | --- | --- |
| `nothing was loaded, because the config has a mistake in it` | the config file can't be read, or `Tools` is misspelled or isn't a list of names | Correct the file at the line in the message, then open a new shell. Shells that are open keep their tools. |
| `nothing was loaded, because there is no config file yet` | `Start-DFSession` has no `-Config`, and the file isn't there | Make the file the message names. See [Configuration](configuration.md). |
| `nothing was changed, because the config has a mistake in it` | the same mistake, found by `Install-DFTool` or `Sync-DFTool` | Correct the file and run the command again. You don't need a new shell. |
| `<tool> is loaded in this shell only` | you installed it by name, and `Tools` has neither its name nor `+manual` | Add one of them to `Tools`. |
| A tool no longer loads in new shells | it isn't in `Tools` any more, or the tool that needed it isn't | Add it to `Tools`. To load every tool DotForge set up, add `+managed`. |
| `it was installed with <manager>, which isn't loaded` | a program from that package manager is found only after the manager loads | Take the manager out of `ExcludeTools`, or install it again with `Install-DFTool`. |
| `?` in `Get-DFToolStatus` | DotForge can't tell. `Detail` says why: a package manager isn't loaded, or can use a folder that isn't on `PATH`; two tools share a program name; a drive isn't connected; a folder can't be read; or the config or record can't be read | Do what `Detail` says, or leave it: nothing is broken. |
| `N installations found` | the tool is on this PC more than once | Nothing is broken. `Get-DFToolStatus <tool> -Installations` shows them. See [When you have a tool more than once](configuration.md#when-you-have-a-tool-more-than-once). |
| `this shell finds …, and DotForge uses …` | the copy your shell finds first isn't the one DotForge set up | Leave it, or change the order of the folders on `PATH`. |
| `takes nothing from a pipeline, so it did nothing` | you piped something into a command that only takes typed names | Type the name after the command, as the message shows. |
| `got an installation of <tool>, so it did nothing` | commands work on tools, not on a row of `Get-DFToolStatus -Installations` | Run the command in the message. |
| `can't tell what a new shell loads` | your config has a mistake in it, so `Enabled` is unknown for every tool | Correct the file at the line in the message. |
| `this shell loaded it, and its program is gone` | the program was uninstalled or moved while this shell was open | Install it again, or take it out of `Tools`. |
| `no tool is offered for uninstall: …` | `Sync-DFTool -Prune` never offers anything while your config has a mistake in it or names no tool | Correct what the message names first. |
| `Unknown tool '<name>'` | not a DotForge tool name | `Get-DFTool \| Select-Object name` lists valid names. |
| `needs a manager for <source> (<managers>), and none is installed or requested` | the tool's only packages are in a source whose manager you don't have (e.g. the npm registry) | Run `Install-DFTool` interactively to pick one, pass `-UseDefaults`, or add a manager (`npm`, `pnpm`, …) to `Tools`. |
| `no source left (only <sources> have it, and …)` | `IncludeSources` doesn't list, or `ExcludeSources` forbids, every source the tool has | Allow one for this tool with `InstallVia = @{ <tool> = '<source>' }`, or add the source to `IncludeSources`. |
| `no package in any source` | the tool record lists no packages | Install the tool yourself. |
| `<manager> needs administrator rights: no one to answer the admin prompt` | the manager (choco) needs admin rights, and PowerShell is running without a person to answer a prompt (a scheduled task, `-NonInteractive`) | Run it in an interactive shell, run the shell as administrator, install gsudo, or pick another source with `-Via`. |
| `installed, but '<exe>' isn't found yet: open a new shell` | the installer changed PATH in a way this shell can't pick up | Open a new shell. |
| `NotSetUp: <tool> (it's installed in <folder>, which is in quotes on PATH …)` | PowerShell finds nothing in a `PATH` folder that is written in quotes, so DotForge can't use the program and doesn't install a second copy | Take the quotes out of `PATH` and open a new shell. A folder with a space in its name doesn't need them. |
| `skipped: <tool> failed` | an earlier stage failed, so tools that need it were not attempted | Fix the first failure (its output is in the summary) and run `Install-DFTool -Missing` again; installed tools aren't reinstalled. |
| `<n> tools your config asks for are installed but not set up: <tools>` | they are new in `Tools`, or you updated from [an older DotForge](changing-over.md). They work as they did before DotForge | Run the `Preview` line in the message, then the `Set up` line: `Initialize-DFTool -Requested`. New shells load them from then on. A line `Needs a download` names `Install-DFTool` for the tools whose setup downloads something. |
| `this version has new setup steps` | a DotForge update changed what setup does for some tool | Run `Install-DFTool -Pending`. Your tools keep working until you do. When a requested tool is missing too, the message names `Sync-DFTool`, which does both. |
| `Not installed: <tool>` at the end of `Install-DFTool -Pending` | `-Pending` only sets up tools that are installed | Run the command in the line, or delete the tool from `Tools`. |
| The same message, with a reason: `<tool> (couldn't …)` | a setup step failed, and everything was put back; the details are in `$XDG_STATE_HOME\dotforge\logs` | Fix the cause, then run the `Set up` line in the message: it tries again from the start. |
| `<n> tools are loaded but need action: <tool> (…)` or `NeedsAction: <tool> (…)` | the tool is set up, but something it needs is missing (fnm without a default Node version) | Run the command in the message, or `Install-DFTool -Pending`. The message goes away once the missing part exists. |
| `<tool> isn't loaded, because the installation it used was uninstalled` | you had two installations, and the one in use is gone. DotForge kept your settings and doesn't go over to the other one by itself | `Initialize-DFTool <tool>` adopts the one that's here. To stop using the tool, take it out of `Tools`. |
| `you released <tools>, and your config still asks for them` | you let go of them with `Reset-DFTool`, and that holds until you say otherwise | `Initialize-DFTool <tool>` adopts one again. To stop the message, take the tool out of `Tools`, or add it to `ExcludeTools`. |
| `<tools> stay released: adopting a released tool again needs your answer` | the command ran where nobody could answer, or with `-Confirm:$false` | Run `Initialize-DFTool <tool>` in a shell and answer yes. |
| A program doesn't find its settings after you released it, or zoxide, your prompt or fnm doesn't work any more | DotForge told it where they are, or started it in each shell | `Get-DFToolStatus -Released` shows the lines for your profile. |
| `<tool> wasn't released: <reason>` | a step failed, so everything done for that tool was put back, and it's still managed | Fix the cause, then run `Reset-DFTool <tool>` again. |
| `<tool> stays managed, because <other tool> needs it`, or `<tool> stays managed too, because …` | the other tool would stop working. In the second case you named both, and the other one couldn't be released | Release both: `Reset-DFTool <tool>, <other tool>`. In the second case, fix what stopped the other one first. |
| `releasing it was cut off` | the window was closed, or the PC stopped, in the middle of it | `Initialize-DFTool <tool>` puts it back, and `Reset-DFTool <tool>` releases it. |
| `NotSetUp: <tool> (…)` | the tool is installed, but a setup step failed | As above. Tools that need it were skipped; run the same command for them again afterwards. |
| `Undecided: <tool> (it already has data in …)`, or `<tool> wasn't adopted: it already has data in …` | DotForge won't choose for you what happens to data you already have | Run one of the commands in the message, or set `ExistingData`. See [the choices](configuration.md#deciding-what-happens-to-your-data). |
| `<tool> wasn't loaded: left alone, as you chose`, or `<tool> was left alone, as you decided earlier` | you answered `Skip` for it. That stands, whichever way you name the tool | `Initialize-DFTool <tool> -Existing Follow` adopts it with your existing data. |
| `<tool> is still managed, and its setup waits for your decision`, or `… but its setup couldn't be completed` | DotForge set the tool up earlier, and has something new to do for it since | Decide with one of the commands in the message, or fix the cause it names and run the command again. |
| `nothing was changed, because -Confirm asks a question and nobody can answer it here` | the command ran in a script, a scheduled task or a shell without a console | Leave `-Confirm` out, or run the command in a terminal. |
| `<tool> couldn't be adopted, because its setup needs a download` | `Initialize-DFTool` never downloads anything | Run `Install-DFTool <tool>`. Your program is kept; only the download is added. |
| `<tool> wasn't adopted, because it isn't certain that it's here` | two tools have the same program name, its package manager isn't loaded in this shell, or a drive can't be reached; the message says which | Follow the advice in the message. |
| `<tool> is in <manager>'s folder … new shells may not find it` | the program is only found once that package manager has loaded, and the manager is in `ExcludeTools`, or isn't set up | Take it out of `ExcludeTools`, or run the command shown for it. |
| `NotActive: <tool> (installed via …)` | `Install-DFTool` installed the tool, but this session couldn't load it, for example because a tool it needs isn't active | Follow the advice in the message; `Get-DFToolStatus` shows it again. |
| `…tools.json can't be read (<reason>)` | DotForge's record of what it set up on this machine is damaged, in use, or from a newer DotForge | Fix the file, or delete it to set every tool up again (seeded files that exist are kept; `Remove-DFDesktopEnv` then no longer knows which variables DotForge set). Until then only tools with nothing to set up are loaded, and the file isn't changed. If the message names `ownership.json`, `setup-state.json` or `desktop-env.json`, that older file couldn't be moved into `tools.json`: fix or delete that one. |
| `…tools.json was written on another machine, so it was set aside` | a restore brought another PC's record, or Windows was reinstalled | Nothing: DotForge sets the tools up for this PC. |
| `circular dependency detected in tool after/requires` | two tool records depend on each other | A bug in the tool records; tools still register, unordered. |
| `<file> schema errors: <errors>` or `Failed to parse <file>` | a tool record is invalid | That tool is skipped. See [writing a tool record](writing-a-tool.md). |
| A tool you installed isn't configured | it isn't on `PATH` in this shell yet, or it isn't in `Tools` | Open a new shell; add it to `Tools`, or run `Register-DFTool -Name <tool> -Verbose`. |

| Requested tools aren't installed | the requested tools are missing | Run `Get-DFToolStatus -Missing`; when ready, run `Install-DFTool -Missing`. |
| A tool failed to load | its setup or activation failed | Run `Get-DFToolStatus -Failed` and inspect `Detail`. |
| Unknown tool or group | a name in `Tools`, `ExcludeTools`, or `Register-DFTool` is not known | Check spelling with `Get-DFTool` or `Get-DFToolGroup`. |
| A global `$DFConfig` has no effect | DotForge does not read it by itself | Pass it explicitly with `Start-DFSession -Config $DFConfig`. |
| `reload` didn't remove a function you deleted | reloading runs the profile again; it doesn't undo | Open a new shell. |
| `$PROFILE not found at <path>` | you have no profile yet | `New-Item -ItemType File -Path $PROFILE -Force`. |

## Configuration and themes

| Message or symptom | Cause | Fix |
| --- | --- | --- |
| A `$DFConfig` setting has no effect | set after `Register-DFTool`, or the key is misspelled (no warning) | Set it before `Import-Module`; check the [settings table](configuration.md#all-settings). |
| `$DFConfig.Defaults['<role>'] names an unknown role` | misspelled role name | Run `Get-DFRole` for the list. |
| `$DFConfig.Defaults['<role>'] names '<tool>', which is not a <role> tool` | misspelled tool, or a tool that can't fill that role | Pick one of the tools the warning lists. |
| `$DFConfig.Defaults['<role>']: '<role>' is a category, which has no winner` | `Defaults` names a grouping-only role such as `grep` | Remove that entry; every member of a category is configured. |
| `<tools> can each fill the <role> role; using <tool>` | two tools that would conflict are installed and you haven't chosen | Add the `Defaults` line the warning shows. |
| `<VAR> was '<value>' but $DFConfig.Defaults.<role> is '<tool>'` | you set the variable yourself and also chose a different tool | Remove one of the two settings. |
| `<tool> declares the <role> role but its companion defines no Initialize-DFRole…` | a tool record or companion is incomplete | Report it; the tool works, but not as that role's winner. |
| `invalid PSReadLineEditMode '<x>'` | typo | `Emacs` or `Windows`. |
| `fzf theme '<name>' not found`, `PSReadLine theme '<name>' not found` | the theme isn't bundled or in your themes folder | Use `catppuccin-mocha`, or add a theme file; see [themes](configuration.md#themes). |
| `mdcat theme '<name>' not recognized`, `mdv theme '<name>' not recognized`, `glow style '<name>' not found` | not a theme that tool has | Pick from the [theme table](configuration.md#theme-names-each-tool-accepts). |
| `vivid theme '<name>' failed` | vivid doesn't have that theme | `vivid themes` lists them. |
| `invalid color '<hex>' for token '<name>'`, `invalid fzf color entry` | a bad value in your theme file | Fix the file; other colors still apply. |
| `unknown PSReadLine setting '<name>'` | a bad key in the psreadline record | A bug in the tool record; please report it. |
| `PSReadLine option 'PredictionSource' not supported in this terminal` | the host has no virtual-terminal support (redirected output, some IDE consoles) | Harmless; predictions are simply off there. |
| Tab stopped completing | `Set-PSReadLineOption -EditMode` after `Register-DFTool` | Use `PSReadLineEditMode` in `$DFConfig`. See [Completion](completion.md). |

## Commands and pickers

| Message or symptom | Cause | Fix |
| --- | --- | --- |
| `'fzf' is not on PATH` | fzf isn't installed, or `$Env:Picker` names a program that isn't | `Install-DFTool -Name fzf`; check `$Env:Picker`. |
| A picker opens with an empty list | your `-List` scriptblock uses local variables without `.GetNewClosure()` | Add `.GetNewClosure()`. |
| `cat`, `ls`, `touch` or `env` runs a different program than `Get-Command` says | Coreutils for Windows rewrites the name first | See [Coreutils conflicts](coreutils-conflicts.md). |
| `coreutils' code in your profile takes cat, ls before your other tools get them` | same | Say in `Commands` who should have them; same page. |
| `$Env:EDITOR is not set` | `ep` or `frg` needs an editor | `$Env:EDITOR = 'code'`. |
| `Single-quoted arguments in $Env:Pager are not supported` | single quotes in the pager command | Use double quotes, or `--key=value`: `bat --paging=always`. |
| `Show-DFCliHelp: could not determine a help flag for '<cmd>'` | none of `--help`, `-help`, `-?`, `help`, `-h` produced help | `clh <cmd> -Flag <flag>`. |
| `'<dir>' is not on PATH — shims won't be invocable until it is added` | the shims folder isn't on `PATH` | `Add-DFToPath "$HOME\.local\bin"` in your profile. |
| `Shim '<path>' already exists. Use -Force to overwrite.` | a shim with that name exists | Add `-Force`, or pick another `-Name`. |
| `no command history to elevate` | `please` in a new session | Run the command first. |
| `the 'Microsoft.WinGet.Client' module is required` | `wins`/`wrm`/`wup` without the module | `Install-Module Microsoft.WinGet.Client -Scope CurrentUser`. |
| `the 'Scoop' module is required` | `sins`/`srm`/`sup` without the module | `Install-Module Scoop -Scope CurrentUser`. |
| `choco is not installed` | `cins`/`crm`/`cup` without Chocolatey | Install Chocolatey. |
| `git is not installed — scoop bucket operations will fail` | scoop needs git for buckets | `scoop install git`. |

## Tools

| Message or symptom | Cause | Fix |
| --- | --- | --- |
| `<tool> requires manual XDG configuration` | the tool can't be relocated safely | Informational; skip the tool to silence it. |
| `no oh-my-posh config found`, `multiple oh-my-posh configs found` | zero or several `*.omp.*` files in `$XDG_CONFIG_HOME\oh-my-posh\` | Set `$Env:POSH_THEME` to one file. |
| `POSH_THEMES_PATH not set or directory not found` | `fpot` has no themes folder | Put `*.omp.json` themes in `$XDG_DATA_HOME\oh-my-posh\themes`. |
| `direnv requires PowerShell 7.2+` | older PowerShell | Upgrade. |
| A tool can't find data it had before (rustup toolchains, vcpkg packages, PSReadLine history) | DotForge moved the tool's folders to XDG locations | Move the old folders, or reinstall what's missing. See [Safety](safety.md#relocated-tool-data). |
| zoxide stops tracking folders after `fpot` | the theme switch replaced the prompt hook | Open a new shell. |

## Package catalog (trifle)

| Message or symptom | Cause | Fix |
| --- | --- | --- |
| `-Readme/-GitInfo need an exact match — showing the match table instead.` | the query matched several packages | Use a qualified `source:id` query. |
| `No package '<id>' found in <source>` | the qualified id doesn't exist there | Check the `Id` column of `trifle <name> -All`. |
| `unknown -Category value(s)` | not a taxonomy term | `tcats` lists them. |
| `no local catalog data yet` | `ftrifle` with no query before anything was cached | Run a `trifle` query or `Update-DFPackageCache`. |
| `category database unavailable` | the data file is missing or damaged | Reinstall the module, or `Update-DFCategoryDb`. |
| `<catalog> re-warm of '<query>' failed` | a background refresh hit a network error | Harmless; the cached answer is still used. |
| winget results are old | winget refreshes its catalog file only when winget runs | `winget source update`. |

## Still stuck

Run with `-Verbose` to see each step, and include the output, your PowerShell version and `(Get-Module DotForge).Version` when you [open an issue](https://github.com/avodahrwx/DotForge/issues).
