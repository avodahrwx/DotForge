# Safety

**Audience:** anyone deciding whether to run DotForge on a machine they care about.  
**Topic:** what DotForge reads, writes, runs and sends over the network, and what it changes outside the current session.  
**Goal:** know every change before you make it, and how to undo it.

## Summary

| | |
| --- | --- |
| **Reads** | the configuration passed to `Start-DFSession`, environment variables, its own tool records, your requested installed tools and modules, package managers' local catalog files. |
| **Writes** | Folders and files under your XDG folders (`~\.config`, `~\.local\share`, `~\.local\state`, `~\.cache`, `~\.local\bin`). A line in your global git config for delta and one for gnupg, each once. Shims, only when you run `New-DFShim`. |
| **Changes for the session only** | Environment variables, `PATH`, aliases, functions, PSReadLine options and key bindings, the prompt. Nothing is written to the registry or to user/machine environment variables. |
| **Runs** | Your installed tools' own setup commands while registering; package managers only when you run `Install-DFTool`, `Sync-DFTool`, `Update-DFTool`, `Remove-DFTool`, `Update-DFModule` or a picker action. `Initialize-DFTool` and `Reset-DFTool` never start one. |
| **Network** | DotForge itself makes no requests while importing or registering. Only `trifle`/`ftrifle`, `Update-DFPackageCache`, `Update-DFCategoryDb`, `Update-DFToolIdentityGuide`, `Install-DFTool`, `Update-DFModule` and the package-manager pickers use it. |
| **Elevation** | Never on its own. `please`, `sudo` and the Chocolatey pickers ask through gsudo's UAC prompt when you use them. |

## Relocated tool data

For many tools, DotForge sets environment variables that point the tool at XDG folders. A tool that already has files in its old default location keeps them there: DotForge links the empty XDG location to them and leaves that variable unset, so the tool still finds its toolchains, packages or history, inside and outside DotForge's shells ([When DotForge finds your existing config](configuration.md#when-dotforge-finds-your-existing-config)). `Install-DFTool` asks you first, and a new shell never makes links.

DotForge never moves or deletes your files, and removing a link never touches what it points to. It also never overrides a variable you've already set; if that variable points elsewhere, DotForge links the XDG location there too.

| Tool | Variable | New location |
| --- | --- | --- |
| bat | `BAT_CONFIG_PATH` | `$XDG_CONFIG_HOME\bat\bat.conf` |
| bottom | `-C` (wrapper, once the file exists) | `$XDG_CONFIG_HOME\bottom\bottom.toml` |
| bun | `BUN_INSTALL`, `BUN_INSTALL_CACHE_DIR` | `$XDG_DATA_HOME\bun` (global packages), `$XDG_CACHE_HOME\bun\install\cache` |
| curl | `CURL_HOME` | `$XDG_CONFIG_HOME\curl` |
| docker | `DOCKER_CONFIG` | `$XDG_CONFIG_HOME\docker` |
| gdu | `--config-file` (wrapper, once the file exists) | `$XDG_CONFIG_HOME\gdu\gdu.yaml` |
| glances | `-C` (wrapper, once the file exists) | `$XDG_CONFIG_HOME\glances\glances.conf` |
| fnm | `FNM_DIR` | `$XDG_DATA_HOME\fnm` (installed Node versions) |
| gnupg | `GNUPGHOME` | `$XDG_CONFIG_HOME\gnupg` (your keys; DotForge never opens them) |
| lazygit | `LG_CONFIG_FILE` | `$XDG_CONFIG_HOME\lazygit\config.yml` |
| less | `LESSHISTFILE`, `LESSKEY` | `$XDG_STATE_HOME\less\history`, `$XDG_CONFIG_HOME\less\lesskey` |
| mdv | `MDV_CONFIG_PATH` | `$XDG_CONFIG_HOME\mdv` |
| micro | `MICRO_CONFIG_HOME` | `$XDG_CONFIG_HOME\micro` |
| npm | `NPM_CONFIG_USERCONFIG`, `NODE_REPL_HISTORY`, `NPM_CONFIG_CACHE` | `$XDG_CONFIG_HOME\npm\npmrc`, `$XDG_DATA_HOME\node_repl_history`, `$XDG_CACHE_HOME\npm` |
| oh-my-posh | `POSH_THEMES_PATH` | `$XDG_DATA_HOME\oh-my-posh\themes` |
| procs | `--load-config` (wrapper, once the file exists) | `$XDG_CONFIG_HOME\procs\config.toml` |
| pip | `PIP_CONFIG_FILE`, `PIP_CACHE_DIR` | `$XDG_CONFIG_HOME\pip\pip.ini`, `$XDG_CACHE_HOME\pip` |
| pipx | `PIPX_HOME` | `$XDG_DATA_HOME\pipx` (installed apps' environments) |
| pnpm | `PNPM_HOME` | `$XDG_DATA_HOME\pnpm` (global commands) |
| PSReadLine | history file (`HistorySavePath`) | `$XDG_STATE_HOME\psreadline\history` |
| python | `PYTHON_HISTORY` | `$XDG_STATE_HOME\python\history` |
| ripgrep | `RIPGREP_CONFIG_PATH` | `$XDG_CONFIG_HOME\ripgrep\ripgreprc` |
| rustup | `RUSTUP_HOME`, `CARGO_HOME` | `$XDG_DATA_HOME\rustup`, `$XDG_DATA_HOME\cargo` (toolchains and installed crates) |
| starship | `STARSHIP_CONFIG`, `STARSHIP_CACHE` | `$XDG_CONFIG_HOME\starship\starship.toml`, `$XDG_CACHE_HOME\starship` |
| uv | `UV_CACHE_DIR`, `UV_TOOL_DIR`, `UV_PYTHON_INSTALL_DIR` | `$XDG_CACHE_HOME\uv`, `$XDG_DATA_HOME\uv\tools` (installed tools' environments), `$XDG_DATA_HOME\uv\python` |
| vcpkg | `VCPKG_DOWNLOADS` | `$XDG_CACHE_HOME\vcpkg\downloads` (`VCPKG_ROOT` is where vcpkg is installed, left to scoop or your own clone) |
| wget | `WGETRC` | `$XDG_CONFIG_HOME\wget\wgetrc` |
| zoxide | `_ZO_DATA_DIR` | `$XDG_DATA_HOME\zoxide` (folder history) |

glow and fastfetch get their config paths through wrapper functions instead (`$XDG_CONFIG_HOME\glow\glow.yml`, `$XDG_CONFIG_HOME\fastfetch\config.jsonc`). The [tool records](../reference.md#tool-records) are the authoritative list.

ripgrep and wget stop working properly when their variable names a file that doesn't exist (rg reports an error on every search; wget won't run). So `Install-DFTool` copies a starter file there, only when none exists: a `ripgreprc` with `--smart-case`, `--hidden` and `--glob=!.git/`, and a `wgetrc` that sets nothing. If you delete one, recreate it (an empty file is fine) or run `Install-DFTool ripgrep -Redo` (or `wget`).

## What a new shell does

A new shell loads the tools in your `Tools` list that are set up, with the tools those need, and nothing else. It sets variables, aliases, functions, completions and key bindings, all for that shell only. It doesn't look for your data, make links, copy config files or run setup scripts: that is setting a tool up, and only `Install-DFTool`, `Initialize-DFTool` and `Sync-DFTool` do it, after showing you a plan.

## What adopting a tool does

`Initialize-DFTool` takes over the configuration and shell integration of a program you installed yourself:

- It never installs, downloads, updates, replaces or removes software, and starts no package manager. The plan names every file, folder, link and desktop setting it would make.
- DotForge doesn't count the program as its own. `Sync-DFTool -Prune` never offers it for uninstall. Only `Remove-DFTool <tool>`, which you type yourself, uninstalls it.
- Your data stays where it is. When a tool has some, nothing happens until you choose.
- The shell you run it in is the same afterwards, also when a step fails.
- A step that fails is undone for that tool, and the other tools go on.
- You can go back: [`Reset-DFTool`](#what-releasing-a-tool-does) undoes it, and your program is as before.

## What releasing a tool does

`Reset-DFTool` ends DotForge's management of a tool. It shows a plan, asks once, and releases nothing when you press Enter.

- **The program stays, and so do your settings, data and history.** It never installs, updates or uninstalls anything, starts no package manager, and moves no files.
- **DotForge undoes only what it knows it made,** that is still as it left it, and that nothing else needs: a link to a file, one of its own files, a line or setting in git (which gets its old value back), commands it turned off in Microsoft's coreutils.
- **Everything else stays, and the plan says why:** you changed it, it was there before, DotForge didn't note who made it, a setting of yours uses it, or a drive can't be reached.
- **A default config file stays.** It's yours from the moment it's there.
- **A link to a folder stays** too, because programs may have stored a path that goes through it. The plan says where it leads, and the saved page has the command that removes it.
- **A program that only finds your settings through DotForge** gets a line for your PowerShell profile, and a command for programs you don't start from PowerShell. Variables for desktop apps stay when what they lead to is there, or when nobody can look.
- **A program that DotForge starts in each shell,** such as zoxide, starship or fnm, gets the line that starts it, unless your profile has one. What else DotForge adds to a shell goes with it: aliases, keys, completions and themes.
- **The instructions are saved** in `~\dotforge-released-<date>.md`, when there is something to keep. The page has names, paths and commands, and nothing from inside your files. It never goes over a file that exists.
- **When a step fails,** everything done for that tool is put back and it stays managed. The other tools go on. A release that was cut off, for example because the window closed, is put back by the next command that works on the tool, such as `Initialize-DFTool` or `Reset-DFTool`. Until then, a copy of the git settings file it was changing lies in `~\.local\state\dotforge\undo`.
- **A tool that another managed tool needs** isn't released, unless you name both.
- **The shell you run it in stays as it is.**

A released tool stays released until you name it and say yes: `Initialize-DFTool bat`, or `Install-DFTool bat`. A new shell, a group, `Sync-DFTool` and a script leave it alone.

## What happens on every load

A few things happen each time, each for a reason:

| What | Why |
| --- | --- |
| Checks that each tool is still installed | Otherwise a tool you uninstalled would leave aliases that don't work |
| Checks whether a cached startup script is older than its program | Otherwise an updated program would run an old script |
| For a tool that needs action, checks whether the missing part is there now | So that the message goes away by itself |
| Compares the date and size of a tool's program with the last time, for tools whose files, links or desktop settings an update could break | So that an update made by another app doesn't leave the tool broken. `RepairAtStart = $false` turns it off |
| Compares the tool and key you chose for signing commits with the ones git was set up with | So that you hear about a change that isn't in git yet. It reads only DotForge's own record |
| Creates the five XDG folders if one is gone | Programs expect them to exist |
| Looks up `btop`, `gsudo`, `sudo` and `scoop-search` on `PATH` | What DotForge defines depends on which one is installed |
| Runs `fnm env`, `oh-my-posh init` and `mise activate`, and starts inshellisense when it owns Tab | Their output is different for each shell, so it can't be cached |
| Imports the PowerShell modules in your `Tools` | They work only once imported |
| Refreshes inshellisense's specs after inshellisense was updated | Old specs stop it from starting |
| Writes your theme to Claude Code's settings when you changed it in your config | Claude Code has no variable for it |
| Shows the startup banner, with `ShowBanner = $true` | You asked for it |

## What an uninstall takes

Installing a program twice is common: Windows has a `curl`, Git brings another, and scoop a third. So before `Remove-DFTool` asks, it shows which package goes, which installation that is, and which ones stay:

```text
  curl
    Package manager   scoop
    Package           curl 8.24.0_5
    Installation      ~\scoop\apps\curl\current\bin\curl.exe
    In use            C:\Windows\System32\curl.exe

  C:\Windows\System32\curl.exe stays, and so do DotForge's settings for curl
```

DotForge knows which installation a package is in two cases: the program is where that package manager puts its programs, or it's the file DotForge noted when it installed the package, and that file hasn't changed.

| What DotForge finds | `Remove-DFTool` | `Sync-DFTool -Prune` |
| --- | --- | --- |
| It knows which installation the package is | Asks, and names the others | Offers it, if DotForge installed that package |
| One program, and nothing shows that it came from this package (an ordinary installer from winget) | Asks, and says what it doesn't know | Keeps it |
| No program, though the package is listed | Asks, and says so | Keeps it |
| Several, and it can't tell which one | Uninstalls nothing | Keeps it |
| The program is in another package's folder | Uninstalls nothing | Keeps it |
| Several packages for one program, such as Gpg4win and GnuPG | Uninstalls nothing | Keeps it |

When it uninstalls nothing, it says why and shows the package manager's own command. `-Force` doesn't change that.

**What you had stays yours.** Before `Install-DFTool` has a package installed, it asks the package manager whether it's there already, perhaps where your shell didn't find it. Then DotForge sets the tool up and never counts the installation as its own: a setup that fails leaves it, and `-Prune` keeps it.

**What you agreed to is what goes.** Right before each uninstall DotForge looks again. If the package, its version, the program or the other installations are no longer what you saw, that tool stays.

For a PowerShell module, all its versions in your own module folder go. A copy for all users stays.

**When another installation stays, so do your settings.** DotForge looks at what is here after the uninstall:

| What is here | What DotForge does |
| --- | --- |
| The one you use | Goes on managing it, with the same settings. New shells load it as before |
| Only another one | Keeps the settings, links and git settings. New shells leave the tool out until you adopt the other one: `Initialize-DFTool curl` |
| It can't tell: a drive isn't connected, a package manager couldn't say what it has, or one lists the tool and this shell doesn't find it | The same: it keeps them, and says why |
| None | Takes away its links, desktop variables and `PATH` entries, and puts back your git settings. It lists the files that stay |

DotForge never goes over to another installation by itself: that one can be another version, or a build that can't use the same settings folder. `Initialize-DFTool curl` looks whether it's suitable before you agree. `Get-DFToolStatus` calls the state `NeedsAdoption`, and a new shell says it in one line.

## Files DotForge writes

"Setting up" stands for `Install-DFTool`, `Initialize-DFTool` and `Sync-DFTool`.

| Path | Written by | When |
| --- | --- | --- |
| `$XDG_CONFIG_HOME`, `$XDG_DATA_HOME`, `$XDG_STATE_HOME`, `$XDG_CACHE_HOME`, `$XDG_BIN_HOME` | `Start-DFSession` | exports the folders for the session, and adds `$XDG_BIN_HOME` to the end of `PATH` |
| Tool folders listed in each record's `xdg.dirs` | setting up | creates them if missing |
| `$XDG_CONFIG_HOME\carapace\specs\*.yaml` (`scoop.yaml`, `mdv.yaml`, …) | setting up | updated when DotForge's copy changes, but only a file DotForge made and you left as it was (see below) |
| `$XDG_CONFIG_HOME\delta\catppuccin.gitconfig` | setting up | updated when DotForge's copy changes, but only a file DotForge made and you left as it was (see below) |
| `themes\catppuccin_*.theme` in btop's program folder | setting up | updated when DotForge's copy changes, but only a file DotForge made and you left as it was (see below) |
| `$XDG_CONFIG_HOME\fastfetch\config.jsonc` | setting up | once, only if missing |
| `$XDG_CONFIG_HOME\mdv\config.yaml` | setting up | once, only if missing |
| `$XDG_STATE_HOME\dotforge\tools.json` (an empty `tools.lock`, and `repair.lock` during an update or repair) | setting up, `Update-DFTool`, the update pickers, a new shell after another app updated a tool, and the commands that undo their work | records, per tool, which data it uses, which setup ran, and the links, files, git settings and desktop variables DotForge made; if it can't be read, only tools with nothing to set up are loaded, no setup runs, and it's never overwritten |
| `ownership.json.migrated`, `setup-state.json.migrated`, `desktop-env.json.migrated` in the same folder | the first load after updating DotForge | your older state files, kept after their contents moved to `tools.json`; safe to delete |
| `tools.<date>.json` in the same folder | a load on another PC, or after reinstalling Windows | a record written on another machine, set aside; safe to delete |
| `$XDG_STATE_HOME\psreadline\history` | PSReadLine | your command history from now on |
| `~\dotforge-released-<date>.md` | `Reset-DFTool` | when you release tools and there is something to keep; never over a file that exists. Yours to delete |
| `$XDG_CACHE_HOME\dotforge\*` | init-script, help-topic, help-flag and `LS_COLORS` caches; catalog caches in `catalogs\` | as needed; safe to delete |
| `$XDG_DATA_HOME\dotforge\tool-categories.json`, `tool-identities.json` | `Update-DFCategoryDb`, `Update-DFToolIdentityGuide` | only when you run them |
| `$HOME\.local\bin\<name>.cmd` (or `$DFConfig.ShimsPath`) | `New-DFShim` | only when you run it |
| your PowerShell module folders | `Update-DFModule` | only with `-All` or `-Name`; it removes old versions only with `-Prune` |
| PowerShell's help files | `Update-DFModule -UpdateHelp` | only when you run it |
| a `dotforge-preview-<pid>` folder in your temp folder | `ftrifle <query>` | removed when the picker closes |

`Update-DFTool` and the update pickers also put back the files, links and desktop settings in this list that an update removed or changed, if DotForge made them and they were there right before the update. So does a new shell, after its prompt appears, when another app updated the tool (`RepairAtStart = $false` turns that off). They say so each time.

Everything under `$XDG_CACHE_HOME\dotforge` can be deleted at any time; it's rebuilt as needed.

**Who made a file decides what may happen to it.** DotForge notes for each file, link and git line it uses whether it made it or found it there. Only what it made, and what is still as it left it, is ever updated or removed. A file of yours stays yours, also when it's the same as DotForge's and you adopt the tool. When an older DotForge didn't note who made a file, it stays too.

When DotForge has a newer version of a file it leaves alone, `Install-DFTool` and `Initialize-DFTool` say so and change nothing. To use the newer one, delete the file and run the command again. From then on DotForge keeps it up to date.

To tell its own file from one you put in its place with the same content, DotForge compares the dates of the file. Two cases look alike to it. Restoring a backup can give the file another date, so DotForge leaves it alone from then on. The same goes for a file that you moved into your dotfiles, with a link in its place. And when you replace a file and give the new one exactly the old one's dates, DotForge can't tell them apart.

## Your global git config

When `Install-DFTool` sets delta up on a machine, it runs `git config --global --add include.path <path>` to include its delta theme file, and prints the command that removes it again:

<!-- system -->

```powershell
git config --global --get-all include.path
git config --global --fixed-value --unset-all include.path "$Env:XDG_CONFIG_HOME\delta\catppuccin.gitconfig"
```

The first line shows your includes; the second removes DotForge's. `Reset-DFTool delta` removes it too, if DotForge added it. Once you remove it, DotForge doesn't add it again, because the setup is recorded as done. To stop it from ever being added, set `$DFConfig.SkipSetup = @('delta')` before you set delta up. Your existing delta settings aren't changed.

When it sets gnupg up and git has no `gpg.program`, it sets that to the GPG it set up, so that git can sign with your keys. A value of yours is never changed. When an update moves GPG, DotForge corrects its own value. To see the value and where it is set, or to remove it:

<!-- system -->

```powershell
git config --show-origin --get gpg.program
git config --global --unset gpg.program
```

Once you remove it, only `Install-DFTool gnupg -Redo` adds it again.

When you name a tool for `commit-signing`, setup changes the git settings the plan lists, and records the old values. This is the one case where it replaces a git setting of yours. Naming no tool, or removing it, puts them back. See [Signing your commits](tools.md#signing-your-commits).

## Programs DotForge runs

While a shell loads, for tools that are set up:

- each tool's own shell-setup command: `carapace _carapace powershell`, `zoxide init`, `starship init`, `oh-my-posh init`, `direnv hook pwsh`, `fnm env`, `mdcat --completions`, `scoop-search --hook`, `vivid generate`, `is init` (inshellisense mode). Their output is run in your session with `Invoke-Expression`, the way these tools document. Most of these outputs are cached and reused until the tool is upgraded.
- a background thread that pre-loads PowerShell modules being registered, to speed up startup. It's removed when registration finishes.

When a tool is set up: `git config --get` and `git config --global` (for delta, gnupg and the tool that signs your commits), `gpg --list-keys` to check a GPG signing key, and the setup commands the plan lists.

When you use them: package managers (`Install-DFTool`, picker actions), `gsudo` (`please`, `sudo`, Chocolatey pickers), `pipx list` (`trifle`'s installed check), `gh` (`trifle -GitInfo`), and whatever command a picker's preview runs. `trifle` refreshes stale catalog data on background threads in the same PowerShell process.

While a package manager installs, updates or removes a tool, DotForge sets the location variables of
that tool, of the manager and of what the manager needs, for each of them you requested in `Tools`
that is set up (cargo needs rustup's `RUSTUP_HOME` and
`CARGO_HOME`), for that one command, so the installer writes to the XDG folders. A variable you set
outside DotForge is kept, and every variable goes back to what it was when the command ends, unless
the manager itself changed it (scoop saves some to your Windows environment). gsudo passes
them to an elevated command; Windows' own `sudo` and a separate administrator window (Chocolatey
without gsudo) don't, and DotForge warns when Windows' `sudo` runs one. Chocolatey installs for the
whole machine anyway.

## Network

| Command | Sends | To |
| --- | --- | --- |
| `trifle`, `ftrifle`, `Update-DFPackageCache` | package names and search words | registry.npmjs.org, pypi.org, crates.io, community.chocolatey.org, www.powershellgallery.com |
| `trifle -GitInfo`, `-Readme` | repository names | api.github.com, through `gh` when signed in |
| `Update-DFCategoryDb`, `Update-DFToolIdentityGuide` | a download request | github.com (DotForge's latest release) |
| `Install-DFTool`, package pickers | whatever the package manager sends | scoop buckets, winget, Chocolatey, PowerShell Gallery, crates.io |
| `Update-DFModule` | module names and versions | the galleries your modules came from (usually the PowerShell Gallery) |
| `Update-DFModule -UpdateHelp` | whatever `Update-Help` sends | the help address each module names |

DotForge sends nothing while importing the module or registering tools, and has no telemetry. The tools' own setup commands that registration runs (listed above) behave as those tools document.

## What not to do

- Don't register a tool you already rely on without checking [Relocated tool data](#relocated-tool-data) for it.
- Don't put secrets in `$DFConfig` or in a tool record's `env` block: values become ordinary environment variables, visible to every program you start.
- Don't point `New-DFShim -Target` at a program you don't trust: the shim runs it whenever its name is typed.
- Don't run `coreutils-manager` changes or Chocolatey actions in an elevated shell unless you meant to; DotForge prints those commands, and runs `coreutils-manager disable` itself only from `Install-DFTool`: when it installs Microsoft's coreutils and bat, eza or lsd has the same command, and for the names in `Commands`. The plan says so first.

## Undo everything

To leave DotForge and keep your tools, settings and data:

1. **Release every tool.** The first line shows what would happen, and the second does it:

   <!-- system -->

   ```powershell
   Reset-DFTool +managed -WhatIf
   Reset-DFTool +managed
   ```

2. **Read the page it saved,** `~\dotforge-released-<date>.md`. It has the lines your programs need to find your settings, and those that start the ones DotForge started in each shell. It also names what stayed, why, and how to undo that yourself.
3. **Change your profile:** take the DotForge lines out, and put the lines from the page in. For programs you don't start from PowerShell, also run the page's second block. Your profile then doesn't need the lines for the same variables.
4. **Open a new shell** and try the programs you use. To go back, put the DotForge lines in again and run `Initialize-DFTool` with the names of your tools.
5. **Uninstall DotForge:** `Uninstall-PSResource DotForge`.
6. **Delete what it kept for itself:** the `dotforge` folders in `~\.cache`, `~\.local\state` and `~\.local\share`. Your DotForge config, with any tool records of your own, is in `~\.config\dotforge`; keep it if you may come back.

Your settings and data stay in the XDG folders. To move a tool's files back to where the program looks by itself, move them yourself while the program is closed, and leave its line out. Commands you made with `New-DFShim` go on working.
