# Configuration

**Audience:** DotForge users who want to change its defaults.  
**Topic:** session configuration, themes, choosing which tool fills each role, and the environment variables DotForge reads.
**Goal:** a config file that sets your theme, your package manager and the tools you want.

## Quick start

Put your settings in `~/.config/dotforge/config.psd1` (in `$XDG_CONFIG_HOME/dotforge` when that is
set). Every key is optional:

<!-- fragment -->

```powershell
@{
    Tools        = @('+core', '+manual')
    Theme        = 'catppuccin-mocha'
    InstallOrder = @('scoop', 'winget')
    Defaults     = @{ listing = 'eza' }
    ExcludeTools = @('lsd')
}
```

Your profile then needs only:

```powershell
Import-Module DotForge
Start-DFSession
```

1. `Tools` says which tools a new shell loads: here a group, and every tool you install by name. See [Which tools load](#which-tools-load).
2. `Theme` sets one color theme for every tool that has themes.
3. `InstallOrder` makes `Install-DFTool` prefer scoop, then winget, for tools whose own record doesn't say otherwise.
4. `Defaults` says that eza, not lsd, owns `ls`, `ll`, `la` and `tree`.
5. `ExcludeTools` leaves lsd unconfigured, even when a group requested it.

A key you don't set keeps its default. A misspelled key warns at startup and names the closest known key. To see what the session is using, read a setting back with `Get-DFConfig`, e.g. `Get-DFConfig Theme`.

The file is a PowerShell data file: the same hashtable you would write in a script, with comments,
`$true` and `$false`, but no code (no variables, no commands). With a mistake in it, no tool may load: see
[When the config has a mistake in it](#when-the-config-has-a-mistake-in-it). It never stops the shell.

`Start-DFSession -Config <hashtable>` uses that hashtable instead, for scripts and one-off sessions.
It replaces the file entirely: the two are never merged. The examples in this guide pass `-Config` so
each one is self-contained; the same keys go in your file.

## Which tools load

`Tools` decides what a new shell loads, out of the tools that are installed and set up. An entry is one of these:

| Entry | What it loads |
| --- | --- |
| `'bat'` | That tool |
| `'+core'` | The tools in a group. `Get-DFToolGroup` lists the groups |
| `'+manual'` | The tools you installed by name on this PC, with `Install-DFTool <name>`. Tools you adopted aren't among them: add their names, or `+managed` |
| `'+managed'` | Every tool DotForge manages on this PC: installed through it, or adopted |

- **Taking a tool out of `Tools`** stops it loading in new shells. The program, its settings and its setup stay. To uninstall it too, run `Sync-DFTool -Prune` or `Remove-DFTool`.
- **A tool that another one needs** loads with it. That includes the package manager, when a program is only found once that has loaded: with `hexyl` from cargo in `Tools`, `cargo` and `rustup` load too, and stop when you take hexyl out. `Update-DFTool hexyl` and `Remove-DFTool hexyl` still find it then: they load cargo in that shell first.
- **`+manual` and `+managed`** differ on each PC, and work in `Tools` only. They never cause an install.
- **Without a `Tools` line**, the tools you installed by name load, as with `+manual`. With `Tools = @()`, none does.
- **`ExcludeTools`** always wins, also over a tool that another one needs.
- **A tool you released on this PC** with `Reset-DFTool` doesn't load, also when `Tools` names it or a group has it. That way several PCs can share one config. A new shell says so in one line, until you adopt the tool again or your config stops asking for it.

### What you have, and what loads

`Get-DFToolStatus` shows the tools this shell worked with, and why each one was loaded, in `RequestedBy`: `Tools`, a group, or the tool that needs it. With a filter it looks at every tool DotForge knows:

| Filter | Shows the tools that |
| --- | --- |
| `-Installed` | are on this PC |
| `-Managed`, `-Unmanaged` | DotForge manages on this PC, or doesn't |
| `-Adoptable` | are on this PC and that you could adopt. Not the ones you released or told DotForge to skip |
| `-Released` | you released, with what stayed and how to go on using your settings |
| `-Enabled` | a new shell will ask for, going by your config as it is now |
| `-Loaded` | this shell loaded |
| `-Multiple` | are on this PC more than once |
| `-All` | DotForge knows |

`Initialize-DFTool` and `Reset-DFTool` take such a list: `Get-DFToolStatus -Adoptable | Initialize-DFTool -WhatIf`. Filters narrow each other down: `-Installed -Unmanaged` shows everything you have that DotForge doesn't manage, also what you released. Each column answers one question with `Yes`, `No` or `?`:

- **`?` means DotForge can't tell.** `Detail` says why. Such a tool fits no filter; `-All` and its name show it. In a script the value is `$null`.
- **`Enabled` and `Loaded` can differ.** After you edit your config, `Enabled` is about the next shell, and `Loaded` about this one.
- **`Managed` isn't the same as "installed by DotForge".** You can install a program yourself and let DotForge adopt it.

One tool by name shows everything, also for a tool you never asked for:

```powershell
Import-Module DotForge
Get-DFToolStatus bat
```

<!-- output: varies -->
```text
Name        : bat
State       : Active
Installed   : Yes
Available   : Yes
Managed     : Yes
Enabled     : Yes
Loaded      : Yes
RequestedBy : Tools
Reasons     : Tools
Roles       : pager
Source      : scoop
Path        : C:\Users\you\scoop\shims\bat.exe
Detail      :
```

- **`Available`** is `No` when the program is on this PC and this shell can't find it, for example because its package manager isn't loaded.
- **`Reasons`** are why a new shell will ask for it. There can be several.
- **`Source`** is where DotForge installed it from. It's empty when DotForge didn't install it, or doesn't know. Ask for one
  tool, and `Detail` also names the package, when DotForge noted it.

### When you have a tool more than once

Windows brings its own curl, and you may have one from scoop as well. Each of them is an *installation*. The status of a tool lists them when it found more than one, and `-Installations` gives each a row of its own:

```powershell
Import-Module DotForge
Get-DFToolStatus curl -Installations
```

<!-- output: varies -->
```text
Tool Version  Part of Via   In use Path
---- -------  ------- ---   ------ ----
curl 8.23.0   Windows       Yes    C:\WINDOWS\system32\curl.exe
curl 8.24.0_5         scoop No     ~\.local\share\scoop\apps\curl\current\bin\curl.exe
```

`-Installations` works with names, groups and the filters above. `Get-DFToolStatus -Multiple -Installations` shows every tool you have more than once.

- **`In use`** is the one DotForge uses. That's usually the one your shell finds first. When it isn't, the status says which one the shell finds.
- **`Part of`** is what it came with, such as Windows or Git.
- **`Via`** is the package manager that looks after it. It's empty when none does, and `?` when DotForge can't tell without starting one.
- **DotForge looks where it knows to look:** your `PATH`, the folders of package managers, and the list of programs Windows keeps. A copy somewhere else isn't in the list.
- **A drive that isn't connected** may hold another one. The status then says so, and doesn't count.

These rows are for looking. Commands work on tools, and do nothing when they get such a row: `Get-DFToolStatus curl -Installations | Update-DFTool` is an error that tells you what to type. A name you take out of a row yourself is the tool's name like any other.

### When the config has a mistake in it

Depending on the mistake, a new shell loads nothing or works around it:

| What is wrong | A new shell loads |
| --- | --- |
| There is no config file | Nothing. The message says where to make one |
| The file can't be read, for example a missing quote or bracket | Nothing. The message names the line |
| `Tools` is misspelled, or isn't a name or a list of names | Nothing |
| One name or `+group` in `Tools` is unknown | All the others, with a warning |
| Another setting is misspelled | Everything in `Tools`, with a warning |

```text
WARNING: DotForge: nothing was loaded, because the config has a mistake in it.
  Where    ~\.config\dotforge\config.psd1, line 12
  Mistake  Missing closing ')' in subexpression.
  To fix   Correct the file, then open a new shell.
```

`Install-DFTool`, `Initialize-DFTool` and `Sync-DFTool` read the file again each time, and stop on a mistake that leaves your tools unknown. With any mistake at all, no tool is offered for uninstall and none of your git settings is put back.

## All settings

| Key | Type | Default | What it does |
| --- | --- | --- | --- |
| `InstallVia` | hashtable | none | Tool → source to install it from, e.g. `@{ glow = 'scoop' }`. Beats everything, including `IncludeSources` and `ExcludeSources`. |
| `InstallOrder` | string[] | DotForge's order | Sources `Install-DFTool` prefers, in order (`scoop`, `winget`, `choco`, `npm`, `crates`, `psgallery`, …). Ordering only: a source you leave out is still used. A tool's own preference (`install.prefer` in its record) comes first. |
| `IncludeSources` | string[] | every source | The only sources `Install-DFTool` uses, registries included, e.g. `@('scoop', 'psgallery', 'npm', 'crates', 'fnm')`. A tool none of them has is not installed. `InstallVia` can still name another for one tool. |
| `ExcludeSources` | string[] | none | Sources `Install-DFTool` never uses, unless `InstallVia` names one for a tool. |
| `Tools` | string[] | `+manual` | The tools a new shell loads: names and `+groups`. See [Which tools load](#which-tools-load). |
| `ExcludeTools` | string[] | none | Tools and `+groups` removed from `Tools`; exclusions win. |
| `ExistingData` | hashtable | ask | What happens to the data a tool already has when it's set up: `Follow`, `KeepXdg`, `Skip` or `Ask`, per tool, with `'*'` for the rest. See [When DotForge finds your existing config](#when-dotforge-finds-your-existing-config). |
| `SkipSetup` | string[] | none | Tools whose one-time setup script never runs, and whose git settings are never made (`delta`, `gnupg`, `mdv`, `openssh`, `gitsign`). See [Safety](safety.md). |
| `Defaults` | hashtable | none | Role → tool: which installed tool fills each role (`prompt`, `pager`, `listing`, …). See [Choose a tool for each role](#choose-a-tool-for-each-role). |
| `SigningKey` | string | the key git has | The key that signs your commits, for the tool you name in `Defaults` under `commit-signing`: a GPG key id, or the path of a public SSH key. See [Signing your commits](tools.md#signing-your-commits). |
| `DirectoryJumpDepth` | int | `6` | How many levels below the current folder Alt+C's folder list scans. |
| `DirectoryJumpMinScore` | number | `3` | Lowest zoxide score a folder needs to appear at the top of Alt+C's list. `0` shows them all. |
| `DirectoryJumpRanked` | int | `10` | Most zoxide folders at the top of Alt+C's list. |
| `NerdFont` | bool | detected | `$true` turns Nerd Font icons on, `$false` off. Unset, icons follow whether a Nerd Font is installed (Windows). See [Fonts and icons](fonts.md). |
| `PSReadLineEditMode` | string | `Emacs` | `Emacs` or `Windows` key bindings for the command line. |
| `Theme` | string | `catppuccin-mocha` | Shared theme for every themed tool. Must be a family name, see [Themes](#themes). |
| `BatTheme`, `BottomTheme`, `BrootTheme`, `BtopTheme`, `ClaudeTheme`, `DeltaTheme`, `DufTheme`, `EzaTheme`, `FzfTheme`, `GlowTheme`, `GumTheme`, `HerdrTheme`, `LsdTheme`, `MdcatTheme`, `MdvTheme`, `MoorTheme`, `OhMyPoshTheme`, `OvTheme`, `PecoTheme`, `ProcsTheme`, `PsmuxTheme`, `PSReadLineTheme`, `SkimTheme`, `StarshipTheme`, `TealdeerTheme`, `TelevisionTheme`, `TlrcTheme`, `TmuxTheme`, `VividTheme`, `ZellijTheme` | string | `Theme` | Theme for one tool, overriding `Theme`. |
| `ShimsPath` | string | `$HOME\.local\bin` | Folder `New-DFShim` writes shims to. |
| `DotenvSafeMode` | bool | `$true` | ps-dotenv loads only `.env` files in approved folders. `$false` loads every one. |
| `DotenvApprovedDirs` | string[] | none | Folders whose `.env` files (recursively) ps-dotenv may load. `~` works. |
| `Commands` | hashtable | `@{}` | Who gets a command name: `@{ cat = 'coreutils'; sort = 'powershell' }`. See [Choose who gets a name](coreutils-conflicts.md#choose-who-gets-a-name). |
| `RepairAtStart` | bool | `$true` | `$false` stops new shells from repairing what an update made by another app broke. |
| `SkipConflictCheck` | bool | `$false` | `$true` turns the coreutils check off. |
| `ShowBanner` | bool | `$false` | Show the startup banner. See [Startup banner](#startup-banner). |
| `BannerLineDelay` | int | `8` | Milliseconds between banner lines; `0` prints at once. |
| `BannerWait` | int | `300` | Longest wait, in milliseconds, for an unfinished banner line before its last known value is used. |
| `BannerClear` | bool | `$true` | Clear the screen before the banner; `$false` keeps your scrollback. |

DotForge reads your config file (or the hashtable you pass to `Start-DFSession -Config`) when `Start-DFSession` runs, so a change takes effect the next time you call it (or in a new shell).

## Themes

One `Theme` setting colors bat, delta, fzf, glow, mdcat, mdv, PSReadLine and directory listings: file names through vivid's `LS_COLORS`, and the other columns of eza and lsd (dates, sizes, permissions) through their catppuccin themes. DotForge translates the name into each tool's own spelling: `catppuccin-mocha` becomes bat's `Catppuccin Mocha` and mdv's `catppuccin`.

`catppuccin-mocha` is the only theme every one of these tools has. Any other name applies only in the tools that know it; the rest warn and keep their default. Use a per-tool key to fill the gaps.

### Use one theme everywhere

Why: consistent colors across every viewer, prompt and listing.

```powershell
$DFConfig = @{ Theme = 'catppuccin-mocha' }
Import-Module DotForge
Start-DFSession -Config (@{ Tools = @('+core'); Theme = 'catppuccin-mocha' })
```

### Change one tool's theme

Why: a tool has a theme you prefer, or the shared theme isn't available in it.

```powershell
$DFConfig = @{
    Tools      = @('mdcat', 'vivid')
    Theme      = 'catppuccin-mocha'
    MdcatTheme = 'dracula'
    VividTheme = 'nord'
}
Import-Module DotForge
Start-DFSession -Config $DFConfig
"mdcat: $Env:MDCAT_THEME"
```

<!-- output: varies -->
```text
mdcat: dracula
```

1. `Theme` applies to every themed tool.
2. `MdcatTheme` and `VividTheme` override it for mdcat and for directory-listing colors.
3. A per-tool key accepts the shared family name or the tool's own theme names (`MdvTheme = 'nord'`, `BatTheme = 'Monokai Extended'`). The shared `Theme` accepts only family names.

### Theme names each tool accepts

| Tool | Key | Names | Unknown name |
| --- | --- | --- | --- |
| bat | `BatTheme` | any `bat --list-themes` name | bat warns when it runs and uses its default |
| broot | `BrootTheme` | the four catppuccin flavors, or a folder holding your own `skin.hjson`; passed to broot by `br` on every run | warning; broot's own skin |
| delta | `DeltaTheme` | `catppuccin-mocha`, `catppuccin-macchiato`, `catppuccin-frappe`, `catppuccin-latte` | silently ignored |
| fzf | `FzfTheme` | `catppuccin-mocha`, or `$XDG_CONFIG_HOME\fzf\themes\<name>.json` | warning; no colors set |
| glow | `GlowTheme` | `catppuccin-mocha`, glow's `auto`, `dark`, `light`, `dracula`, `pink`, `notty`, `ascii`, `tokyo-night`, or a path | warning; `auto` |
| mdcat | `MdcatTheme` | `auto`, `dark`, `light`, `catppuccin-mocha`, `catppuccin-latte`, `gruvbox-dark`, `gruvbox-light`, `dracula`, `nord`, `solarized-dark`, `solarized-light` | warning; `auto` |
| mdv | `MdvTheme` | `terminal`, `solarized-dark`, `nord`, `tokyonight`, `kanagawa`, `gruvbox`, `monokai`, `material-ocean`, `catppuccin` | warning; `terminal` |
| moor | `MoorTheme` | any moor `-style` name (`catppuccin-mocha`, `dracula`, `nord`, …); used only when you haven't set `MOOR` | moor uses its default style |
| peco | `PecoTheme` | `catppuccin-mocha`, `catppuccin-macchiato`, `catppuccin-frappe`, `catppuccin-latte`; seeded once into `$XDG_CONFIG_HOME\peco\config.json` | warning; nothing seeded |
| bottom | `BottomTheme` | `default`, `default-light`, `gruvbox`, `gruvbox-light`, `nord`, `nord-light` (catppuccin-latte maps to `default-light`, the dark flavors to `default`) | warning; `default` |
| btop | `BtopTheme` | the four catppuccin flavors; only names the theme in setup's note, since `btop.conf` is yours | warning; `catppuccin_mocha` |
| duf | `DufTheme` | `dark`, `light`, `ansi` (catppuccin-latte maps to `light`) | warning; `dark` |
| procs | `ProcsTheme` | `auto`, `dark`, `light` (catppuccin-latte maps to `light`) | warning; `dark` |
| oh-my-posh | `OhMyPoshTheme` | the four catppuccin flavors; used when you have no config of your own (`POSH_THEME` or `$XDG_CONFIG_HOME\oh-my-posh\*.omp.*`) | warning; `catppuccin-mocha` |
| claude-code | `ClaudeTheme` | the catppuccin flavors and the other claude-themes families (dracula, nord, gruvbox-dark, tokyo-night, …; DotForge adds the plugin first), any `custom:<plugin>:<theme>`, or one of Claude Code's own (`dark`, `light`, …) | status note; Claude's theme unchanged |
| starship | `StarshipTheme` | the four catppuccin flavors; swaps the `palette` line in a copy of your `starship.toml` | warning; `catppuccin-mocha` |
| PSReadLine | `PSReadLineTheme` | `catppuccin-mocha`, `dark`, `light`, or `$XDG_CONFIG_HOME\psreadline\themes\<name>.json` | warning; colors unchanged |
| skim | `SkimTheme` | the four catppuccin flavors, or `$XDG_CONFIG_HOME\skim\themes\<name>.json`; appended to `SKIM_DEFAULT_OPTIONS` as `--color` | warning; skim's own colors |
| television | `TelevisionTheme` | the four catppuccin flavors; seeded once into its `config.toml` (`ui.theme`), so change it there later | warning; nothing seeded |
| tealdeer | `TealdeerTheme` | the four catppuccin flavors; seeded once into `$XDG_CONFIG_HOME\tealdeer\config.toml` | warning; nothing seeded |
| tlrc | `TlrcTheme` | the four catppuccin flavors; seeded once into `$XDG_CONFIG_HOME\tlrc\config.toml` | warning; nothing seeded |
| gum | `GumTheme` | the four catppuccin flavors, or `$XDG_CONFIG_HOME\gum\themes\<name>.json`; sets `GUM_*` colors | warning; gum's own colors |
| psmux, tmux, zellij, herdr | `PsmuxTheme`, `TmuxTheme`, `ZellijTheme`, `HerdrTheme` | the four catppuccin flavors; seeded once into the tool's config, so change it there later | warning; nothing seeded |
| vivid (`LS_COLORS`) | `VividTheme` | any `vivid themes` name | warning; `LS_COLORS` unchanged |

To switch a tool's theme for the rest of the session, use `Set-DFToolTheme`:

<!-- system -->
```powershell
Set-DFToolTheme bat 'Monokai Extended'
```

It works for tools whose theme DotForge applies itself (bat, mdcat, moor, delta, glow). fzf, PSReadLine
and vivid have their own commands (`Invoke-DFApplyFzfTheme`, `Select-PSReadLineTheme`,
`Select-LSColorsTheme`). To keep a theme, set the tool's key (`BatTheme`, ...) in your config.

mdv's theme is written to its config file once, when mdv is set up. To change it later, edit `$XDG_CONFIG_HOME\mdv\config.yaml`.

To try themes interactively before you choose, use the theme pickers `fprl` (PSReadLine), `fls` (directory colors) and `fpot` (oh-my-posh prompt). They apply a theme to the current session only; see [Tools](tools.md).

### Add your own fzf or PSReadLine theme

Why: use a palette DotForge doesn't ship.

```powershell
Import-Module DotForge
Start-DFSession -Config @{ Tools = @() }
$dir = Join-Path $Env:XDG_CONFIG_HOME 'psreadline' 'themes'
New-DFDirectory $dir
@{ colors = @{ Command = '#89b4fa'; String = '#a6e3a1'; Comment = '#6c7086' } } |
    ConvertTo-Json | Set-Content (Join-Path $dir 'my-colors.json')
$DFConfig = @{ PSReadLineTheme = 'my-colors' }
Register-DFTool -Name psreadline
```

1. Theme files live in `$XDG_CONFIG_HOME\<tool>\themes\<name>.json`; a file there wins over a bundled theme with the same name.
2. A PSReadLine theme maps [PSReadLine color names](https://learn.microsoft.com/powershell/module/psreadline/set-psreadlineoption) (`Command`, `String`, `Comment`, …) to `#RRGGBB` colors.
3. An fzf theme has the same shape, with fzf's `--color` names (`bg`, `fg`, `hl`, …) as keys.

## Choose a tool for each role

A role is a job several tools can do: drawing the prompt, paging output, listing files. DotForge has two kinds:

- A **single** role has one winner. Only the winner sets the role's variables and aliases and installs its shell hooks. The others are still configured and you can run them by name. Examples: `prompt` (oh-my-posh, starship), `pager` (less, bat), `listing` (eza, lsd), `tldr-client` (tealdeer, tlrc), `editor`, `picker`, `diff`, `project-env`, `navigation`, `package-manager`.
- A **category** only groups tools, such as `grep` or `markdown-viewer`. Every member works as usual.

`Get-DFRole` lists the roles, which of your tools can fill each one, and which tool won:

```powershell
Get-DFRole | Format-Table Name, Kind, Winner, Reason, Candidates
```

`Defaults` picks the winner. Here eza gets `ls`, `ll`, `la` and `tree`, and lsd doesn't define them:

<!-- requires: eza, lsd -->
```powershell
$DFConfig = @{ Defaults = @{ listing = 'eza' } }
Import-Module DotForge
Start-DFSession -Config @{ Tools = @('eza', 'lsd'); Defaults = @{ listing = 'eza' } }
ls --version | Select-Object -First 1
```

<!-- output: varies -->
```text
eza - A modern, maintained replacement for ls
```

Without a `Defaults` entry, the installed tool with the highest priority wins (eza over lsd, oh-my-posh over starship, less over bat). For `prompt`, `project-env` and `navigation`, where two active tools would break each other, DotForge also warns once, naming its pick and the line that changes it. A tool name that isn't in that role writes a warning, and priority decides.

For per-folder environment variables, `project-env` holds mise (the default), ps-dotenv or direnv; see [Tools](tools.md#per-folder-environments-mise-ps-dotenv-direnv). mise's `.env` settings live in its own config file. To use ps-dotenv instead, name it and the folders it may load `.env` files from:

```powershell
$DFConfig = @{
    Tools               = @('ps-dotenv')
    Defaults           = @{ 'project-env' = 'ps-dotenv' }
    DotenvApprovedDirs = @('~\projects')
}
```

### Pagers

moor, ov and less page the same way, whichever wins the `pager` role (moor, then ov,
then less): output that fits one screen isn't paged, colors pass through, the output
stays on screen when you quit, and the mouse wheel scrolls. The winner sets `PAGER` and
`BAT_PAGER` (so bat pages the same way); with none of them installed, both are `more`.
ov also follows your theme (`OvTheme`, else `Theme`) unless you have your own
`$XDG_CONFIG_HOME\ov\config.yaml`. `Get-DFRole pager` shows the winner, or the fallback.

### Your own variables win, unless you pick a tool

A role's variables are `PAGER` and `BAT_PAGER` (pager), `EDITOR` and `VISUAL` (editor), `Picker` (picker) and `GIT_PAGER` (diff). If you set one yourself, say `$Env:PAGER = 'less'` in your profile, DotForge keeps it. The exception is when you also name a different tool in `Defaults`, such as `Defaults = @{ pager = 'bat' }`. Then the `Defaults` choice wins, and DotForge warns at each startup until you remove one of the two settings. `Get-DFRole` shows a kept value of yours under `Overridden`.

Ctrl+R and Ctrl+T are roles too, `history-search` and `path-insert`: `Defaults = @{ 'history-search' = 'television' }` gives Ctrl+R to television. A Ctrl+R or Ctrl+T binding you make before DotForge loads is kept unless `Defaults` names a tool for it. See [Ctrl+R and Ctrl+T](tools.md#ctrlr-and-ctrlt-psfzf-television-fzf-skim).

Which manager installs from a shared registry is a role too: `Defaults = @{ 'js-package-manager' = 'pnpm' }` makes pnpm, not npm, install npm-registry packages. The same goes for `python-package-manager` (PyPI: uv, then pipx, then pip), `rust-package-manager` (crates) and `powershell-package-manager` (the PowerShell Gallery).

`commit-signing` is the one role DotForge never fills by itself, because it decides which key signs your commits. Only a tool you name in `Defaults` gets it. See [Signing your commits](tools.md#signing-your-commits).

### Your own environment values win

If you set one of the variables a tool configures (in your profile, or system-wide) before DotForge
loads, DotForge keeps your value and `Get-DFToolStatus <tool>` says so, e.g.
`BAT_THEME kept as set outside DotForge ('Dracula'); DotForge wanted 'Catppuccin Mocha'`.
A choice you make in DotForge's own config overrides it (a `Defaults` role pick, a per-tool theme key
such as `BatTheme`, or a command like `Invoke-DFApplyFzfTheme`), with a one-time warning naming both.

## Skip a tool

Why: you have a tool installed but don't want DotForge to touch it.

```powershell
$DFConfig = @{ Tools = @('+core'); ExcludeTools = @('eza', 'lsd') }
Import-Module DotForge
Start-DFSession -Config $DFConfig
(Get-Command ls).Definition
```

```text
...
Get-ChildItem
```

With both listing tools skipped, `ls` is PowerShell's own alias again.

To keep a tool's configuration but skip its one-time setup script (delta's git-config include, mdv's seeded config), use `SkipSetup` instead:

```powershell
$DFConfig = @{ SkipSetup = @('delta') }
Import-Module DotForge
Start-DFSession -Config @{ Tools = @('delta'); SkipSetup = @('delta') }
```

## Startup banner

Why: a system summary when a shell opens, printed a line at a time like a boot screen, without slowing startup.

<!-- fragment -->

```powershell
Start-DFSession -Config @{ Tools = @('+core'); ShowBanner = $true }
```

<!-- fragment -->

```text
DotForge  0.7.0 · loading 31 tools…
OS  Windows 11 Pro (26H2) x86_64
...
Local IP (Ethernet)  192.168.99.20/24 (Ethernet)
Public IP  203.0.113.4
Disk (C:\)  C:\ (NTFS): 824.22 GiB / 930.62 GiB (89%)
Disk 990 PRO 2TB   NVMe · 99% life · 46°C · 14,014 h · 28 TB written
Disk WD10EZEX      HDD · no bad sectors · 29°C · 84,115 h
```

1. The screen clears and the first line prints at once (`BannerClear = $false` keeps your scrollback).
2. fastfetch, the drive checks and the public-IP lookup run in the background while your tools load; the rest prints when the load ends, `BannerLineDelay` milliseconds apart.
3. **Drive lines** come from smartmontools' `smartctl`, which reads drive health without admin rights: an SSD's remaining life, a hard drive's bad-sector count, temperature, hours powered on, and data written. A line turns red, with the reason, when a drive's self-check fails, media errors or bad sectors appear, or its life drops under 10%.
4. **Public IP** comes from `api.ipify.org` with a 2-second limit, so a slow network never holds up the shell.
5. A line whose check isn't back within `BannerWait` shows its last known value, marked `(cached)`, or is left out the first time.
6. fastfetch and smartmontools are in `+core`. Without smartmontools there are no drive lines; without fastfetch only the first line prints. The banner shows only in an interactive console, never in scripts or redirected output.

**Moving lines.** Your fastfetch config decides where the extra lines go: `{ "type": "custom", "key": "Public IP", "format": "@DF:publicip@" }` and `{ "type": "custom", "key": "Disk", "format": "@DF:drives@" }`. Move or delete those entries. DotForge's default config has them; a config you already have doesn't, so add them, or delete your config and run `Invoke-DFToolSetup fastfetch -Force` for the new default (which also drops the Packages and physical-disk lines). Running `fastfetch` by hand fills them from the last known values; to do that it captures fastfetch's output, so a config with an image logo or one that fits the terminal width shows as plain text there (the banner itself is unaffected).

**Not wanted?** `ExcludeTools = @('smartmontools')` drops the drive lines and the "isn't installed" notice; `ShowBanner = $false` (the default) turns the banner off.

**Colors** follow your fastfetch config (`display.color.keys`, `display.color.output`, `display.separator`).

**Speed.** The banner prints fastfetch's output only if fastfetch has finished by the time your tools have loaded, plus `BannerWait`. Slow fastfetch modules (`packages`, `publicip`, `weather`) can miss that; you then see a line saying so instead of the banner. Remove them from your fastfetch config (DotForge's default has none), or raise `BannerWait`. A drive that doesn't answer in time shows `no answer yet`; one that hangs is stopped after 4 seconds. The banner skips shells started to run a command or a script (`pwsh -c ...`, `pwsh -File ...`).

## When DotForge finds your existing config

If you already set a tool's variable to its XDG folder and there is data in it, nothing below applies: the tool keeps using that folder, and DotForge leaves any other one alone.

Why: you already use a tool, and its config or data is in the tool's own default place (or wherever a variable you or a package manager set points). DotForge points tools at XDG folders (bat's config at `$XDG_CONFIG_HOME\bat\bat.conf`, zoxide's database under `$XDG_DATA_HOME`), so taking over would hide what you have.

DotForge never moves or hides it:

1. A tool you don't list in `Tools` is never touched.
2. A tool you list isn't loaded until you adopt it with `Initialize-DFTool`, or set it up with `Install-DFTool`. Until then it works as it did before DotForge.
3. When setup finds data of yours, you decide what happens to it. Your data can stay where it is: DotForge links the XDG location to it (a junction; a single file gets a symlink when Windows Developer Mode is on, and is used where it is until then, or for good when the tool's variable names the folder it's in), leaves the variable that would hide it unset, and loads the tool. Everything stays findable under `~\.config` and `~\.local`, and the tool works the same inside and outside DotForge's shells. `Get-DFToolStatus <tool>` lists its links.
4. A new shell never looks for data and never makes links. It uses what was decided at setup.

### Deciding what happens to your data

`Initialize-DFTool` and `Install-DFTool` ask before they change anything:

| Answer | What happens |
| --- | --- |
| `Follow` | The tool keeps using your data where it is, and the XDG location is linked to it. If the XDG location holds data too, that copy is renamed to `<name>.dotforge-moved` |
| `KeepXdg` | Only when both places hold data: the tool uses the XDG copy, and the other one is renamed |
| `Skip` | DotForge leaves the tool alone on this PC and new shells don't load it. That stands until you answer again with `-Existing`; `Install-DFTool <tool>` also asks again |
| `Later` (or Enter) | Nothing changes. A tool that isn't installed yet stays uninstalled |

To answer without being asked, use `-Existing` for one call:

<!-- system -->

```powershell
Initialize-DFTool bat -Existing Follow
```

Or set `ExistingData` in your config file, which is useful on a new PC:

<!-- fragment -->

```powershell
@{
    Tools        = @('bat', 'fnm', 'rustup')
    ExistingData = @{ '*' = 'Ask'; fnm = 'Follow'; rustup = 'Skip' }
}
```

With `-UseDefaults` and no setting, the answer is `Follow`, except when both places hold data: DotForge doesn't guess which copy you want, so that tool is left undecided. `ExistingData` is only read when a tool is set up; a new shell never asks and never changes this.

`Remove-DFTool` removes the links DotForge made, never what they point to. If a link itself disappears, `Get-DFToolStatus` names it, and `Install-DFTool <tool> -Redo` makes it again. When a link's target disappears (you uninstalled the tool another way), `Get-DFToolStatus` says so, and `Install-DFTool <tool> -Redo` sets the tool up in the XDG folders.

For everything natively in the XDG folders, without links: uninstall the tool the way it was installed, then install it with `Install-DFTool`, which sets its variables before the installer runs. Copy anything you want to keep first.

## Desktop apps

Why: DotForge sets a tool's variables in each pwsh session. A program started another way, such as komorebi at sign-in, a desktop app or an editor, sees only the Windows user environment, so it never gets them.

A tool record suggests which of its variables those programs need. `Get-DFToolStatus` notes the ones they lack:

<!-- fragment -->

```text
KOMOREBI_CONFIG_HOME isn't set for desktop apps; Initialize-DFTool komorebi sets it
```

Setting a tool up writes them to the Windows user environment. The plan lists each one before you confirm:

<!-- fragment -->

```text
  komorebi     desktop KOMOREBI_CONFIG_HOME = C:\Users\you\.config\komorebi
```

Loading a shell never writes them. A variable you already set to something else is kept, and the plan says so. A variable isn't written when the tool follows your existing data (desktop apps find that data without it), or when you set that variable yourself in your shell. If you remove one that DotForge wrote, it stays gone unless you ask for it, with `Install-DFTool <tool> -Redo`.

Some packages set a tool's folder variable themselves each time they're updated, which would send desktop apps to another folder. `Update-DFTool` and the update pickers put DotForge's value back after such an update. When a tool was updated another way, your next shell does, just after its prompt appears. A value you changed yourself is kept.

To have DotForge leave the Windows user environment alone, set `DesktopConfig` in your config file. The notes stop too:

<!-- fragment -->

```powershell
@{
    Tools         = @('komorebi', 'fnm')
    DesktopConfig = $false
}
```

To stop new shells from repairing what an update made outside DotForge broke, set `RepairAtStart`. Shells then don't look for such updates at all; `Update-DFTool` and the update pickers still repair:

<!-- fragment -->

```powershell
@{
    RepairAtStart = $false
}
```

To use DotForge's value instead of your own, delete yours in Windows (**Edit environment variables for your account**), then run `Install-DFTool <tool> -Redo`.

A tool can also name a folder desktop apps need on the user `PATH`. fnm's is `$XDG_DATA_HOME\fnm\aliases\default`, which holds Node, npm, npx and every global npm package, and follows `fnm default`. `Get-DFToolStatus` notes it while it's missing:

<!-- fragment -->

```text
fnm's folder isn't on the desktop Path; Initialize-DFTool fnm adds it
```

`Initialize-DFTool fnm` adds the folder to the end of the user `PATH` and leaves every other entry as it was. A folder already there, written any way (other case, a trailing `\`, `%USERPROFILE%\...`, a junction to it), is left alone and stays yours.

If another copy of one of the tool's commands (`node`, `npm`, `npx`) is already on the `PATH`, the plan names the copy desktop apps find first. To have them find fnm's first, move its folder up in the same Windows dialog; DotForge still recognizes it there. A copy on the system `PATH` always comes first.

DotForge adds the folder only when the tool lives where its own variable puts it. If `FNM_DIR` is set to something else, in your shell or for desktop apps, the plan says that it keeps your `PATH` as it is, and `Get-DFToolStatus fnm` says why. Add your own folder's `aliases\default` yourself, or remove your `FNM_DIR`.

New programs see the change; programs already running keep their environment. DotForge records what it wrote in `$XDG_STATE_HOME\dotforge\tools.json`. `Remove-DFDesktopEnv` removes it, variables and `PATH` entries, and `Remove-DFTool` removes a tool's, each only while the value is still the one DotForge wrote. A `PATH` folder is removed wherever it now sits in the user `PATH`, but only an entry that names the folder the way DotForge wrote it (any spelling: case, trailing `\`, `%VARS%`); one of yours that only points at the same folder through a link (such as fnm's Node installation folder) stays, even when DotForge's own entry is gone. When Windows refuses a write, the tool's setup fails and is undone. A failed removal stays recorded, so `Remove-DFDesktopEnv` can try again.

## Prefer a package manager

```powershell
Import-Module DotForge
Start-DFSession -Config @{ Tools = @(); InstallOrder = @('winget', 'scoop'); ExcludeSources = @('choco') }
Install-DFTool -Name ripgrep -WhatIf
```

<!-- output: varies -->
```text
  stage 1  winget: ripgrep (BurntSushi.ripgrep.MSVC)
```

For each tool, `Install-DFTool` takes the first source that has a package for it and a manager you have (or are installing in the same run):

1. `InstallVia` for that tool;
2. the tool record's own preference (`install.prefer`), used where the curator knows one package is official or better maintained;
3. `InstallOrder`;
4. DotForge's order: scoop, winget, choco, then the registries and other sources (such as `script`, a vendor's own installer).

Which sources may be used at all: `IncludeSources` (only these) and `ExcludeSources` (never these), unless `InstallVia` names one for a tool. With `IncludeSources = @('scoop')`, nothing comes from anywhere else, PowerShell modules and npm tools included, so list every source you want.

A record can also mark a source as bad for its tool (`install.avoid`; rustup and pnpm avoid scoop, whose installs keep their files in scoop's own folders). That source goes last, unless you name it with `-Via` or `InstallVia`, or it's the only one allowed; then it's used, and the plan and the result say why it's a poor fit. `-Via` picks the source for one call: `Install-DFTool -Name glow -Via scoop`.

## Command-line editing keys

DotForge sets PSReadLine to Emacs keys. To keep Windows keys:

```powershell
$DFConfig = @{ PSReadLineEditMode = 'Windows' }
Import-Module DotForge
Start-DFSession -Config @{ Tools = @('psreadline'); PSReadLineEditMode = 'Windows' }
```

Set this in the hashtable passed to `Start-DFSession`, not with `Set-PSReadLineOption -EditMode` afterwards: changing the edit mode afterwards resets the Tab key DotForge set up.

## Environment variables DotForge reads

Set these in your profile, before or after importing DotForge:

| Variable | Used by | Example |
| --- | --- | --- |
| `EDITOR` | `ep` (edit profile), `frg` (open a search result); set by the `editor` role's winner when you haven't set it | `$Env:EDITOR = 'code'` |
| `PAGER` | `pg`, `hm`, `clhp`: output goes through it when set; set by the `pager` role's winner (else `more`) when you haven't set it | `$Env:PAGER = 'less -R'` |
| `Picker` | every picker; the fzf-compatible program to run; set by the `picker` role's winner when you haven't set it | `$Env:Picker = 'sk'` (skim) |
| `NO_COLOR` | `hm`, `clh`, `env`: any value turns colors off | `$Env:NO_COLOR = '1'` |
| `XDG_CONFIG_HOME`, `XDG_DATA_HOME`, `XDG_STATE_HOME`, `XDG_CACHE_HOME` | everything; set them yourself to move the folders | `$Env:XDG_CONFIG_HOME = 'D:\dotfiles\config'` |

`EDITOR` must be a single command or path; arguments such as `code -w` aren't supported. `PAGER` takes arguments; one holding a space goes in double quotes (`ov --config "C:\My Themes\ov.yaml"`). Single quotes aren't understood.

## Troubleshooting

| Symptom | Cause | Fix |
| --- | --- | --- |
| A setting has no effect | the key is misspelled, or `-Config` was passed, which replaces your config file | Check the key against [All settings](#all-settings); put it in the hashtable you pass, or drop `-Config`. |
| `no config file at <path>` or `can't read <path>` | the file is missing, has a syntax error, or holds code | Create or fix the file; only literal values are allowed. |
| `fzf theme '<name>' not found` or `PSReadLine theme '<name>' not found` | the shared `Theme` names a theme those tools don't ship | Set `FzfTheme`/`PSReadLineTheme` to `catppuccin-mocha`, or add a theme file. |
| `$DFConfig.Defaults['<role>'] names '<tool>', which is not a <role> tool` | misspelled tool, or a tool that can't fill that role | Pick one of the tools the warning lists. |
| `<tools> can each fill the <role> role; using <tool>` | two tools that would conflict are installed and `Defaults` doesn't choose | Add the `Defaults` line the warning shows. |
| `PAGER was '<value>' but $DFConfig.Defaults.pager is '<tool>'` | you set the variable and also chose a different tool | Remove one of the two settings. |
| `turn on Developer Mode to let DotForge link <path> to <target>` | the tool's existing config is a single file, and file links need Developer Mode | Turn on Developer Mode (Settings > System > For developers); the tool works meanwhile, from its existing file. |
| `doesn't see your existing <file>: a link to it needs Developer Mode` in the status | the tool's variable names DotForge's folder, which already had other files in it, so your file somewhere else isn't used | Turn on Developer Mode, then run `Install-DFTool <tool>`, which makes the link. |
| No drive lines in the banner | smartmontools isn't installed, or isn't in `Tools` | `Install-DFTool smartmontools`, and keep `+core` (or `smartmontools`) in `Tools`. |
| `@DF:...` text from fastfetch, or no Public IP line | an older fastfetch config without the placeholders, or one run outside DotForge | Add the placeholder entries shown in [Startup banner](#startup-banner). |
| Tab completion stopped working after changing keys | `Set-PSReadLineOption -EditMode` ran after session start | Use `PSReadLineEditMode` in the session configuration. |

More on the [troubleshooting page](troubleshooting.md).
