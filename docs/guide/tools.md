# Tools

**Audience:** DotForge users who want to know what it does to each of their tools.  
**Topic:** the tools DotForge configures, the commands they add, and tool-specific behavior.  
**Goal:** know what changes when a tool is registered, and use the commands it adds.

`Register-DFTool` configures a tool only if it's installed. For the exact environment variables, aliases and install ids of each tool, see the generated [tool records](../reference.md#tool-records); this page explains the behavior behind them.

## Groups

Request a group in `Start-DFSession -Config` with its leading `+`; use `Get-DFToolGroup` to inspect it. `+core`: psreadline, PSFzf, fzf, eza, bat, fd, ripgrep, zoxide, carapace, less, fastfetch, smartmontools; `+prompt`: starship; `+git`: git, delta, gh, lazygit; `+dev-tools`: jq, micro, mise, chezmoi; `+javascript-dev`: fnm, node, npm; `+python-dev`: uv, python, pip, pipx; `+rust-dev`: rustup, cargo; `+admin-tools`: gsudo, procs, fastfetch, curl, wget; `+markdown`: glow; `+package-managers`: scoop, winget; `+fuzzy`: fzf, skim, television, peco, gum; `+fonts`: NerdFonts, GoogleFonts, fontget, gfcli (see [Fonts and icons](fonts.md)).

## Quick start

Ask the registry what DotForge knows:

```powershell
Import-Module DotForge
Get-DFTool -Tag pager | Sort-Object name | Select-Object -ExpandProperty name
```

```text
bat
delta
less
moor
ov
```

```powershell
Import-Module DotForge
Find-DFTool markdown | Sort-Object name | Select-Object name, description
```

```text
name  description
----  -----------
glow  Render Markdown on the CLI
mdcat cat for markdown — render CommonMark in the terminal
mdv   Terminal markdown viewer with themes and syntax highlighting
```

1. `Get-DFTool -Tag` matches one tag exactly; `Get-DFTool -Name` returns one tool's full record.
2. `Find-DFTool` searches names, descriptions and tags for the text anywhere.
3. Both list every known tool, installed or not. To search what you could install, use [`trifle`](package-catalog.md).

## Included tools

| Group | Tools |
| --- | --- |
| Completion | carapace, inshellisense |
| Files and folders | bat, broot, eza, fd, lsd, ripgrep, vivid |
| Archives | 7zip, ouch (the `archiver` category; see below) |
| Text and data | sd, sed, yq, jq, hexyl, glow, mdcat, mdv |
| Comparing | difftastic, diffutils, delta (delta becomes git's pager; see below) |
| Measuring | hyperfine |
| Pictures, video and PDF | chafa, ffmpeg, imagemagick, poppler, exiftool, file (see below) |
| Help pages | tealdeer, tlrc (one is active; see below) |
| System | fastfetch, gsudo, smartmontools |
| Processes | procs, btop, bottom, glances, ntop, pstop (the `process-viewer` category) |
| Disk usage | dust, dua, gdu, duf (the `disk-usage` category) |
| Network | curl, wget |
| Containers | docker |
| Per-folder environments | mise, ps-dotenv, direnv (one is active; see below) |
| Prompt | oh-my-posh, starship |
| Window manager | komorebi |
| Editor | micro, nano |
| Fuzzy finding and navigation | fzf, skim, television, peco, gum, zoxide |
| Pager | moor, ov, less (one sets `PAGER`; see below) |
| Signing and encryption | gnupg, age, rage (all three are in the `file-encryption` category); gnupg, openssh, gitsign sign commits (`commit-signing`; you choose, see below) |
| Remote access | openssh, sshd |
| Terminal multiplexers | psmux, tmux, zellij, herdr; see [Terminal multiplexers](multiplexers.md) |
| Package managers | choco, npm, scoop, windows (Windows' own optional features), winget |
| Unix commands | coreutils (Microsoft's), uutils (one gets the names), findutils; see [The Unix commands](coreutils-conflicts.md) |
| Shell | powershell |
| Development | bitwarden, chezmoi, claude-code, delta, fnm, gh, git, lazygit, rustup, uv, vcpkg |
| PowerShell modules | posh-git, PSFzf, psreadline, Terminal-Icons |

## Commands each tool adds

| Tool | Commands and keys |
| --- | --- |
| bat | `cat` → `bat -pp` |
| bitwarden | `fbw` picks a vault item and copies its password, clearing the clipboard after 30 s |
| chezmoi | `cz`; `czf` picks a managed file and runs `chezmoi edit` on it |
| choco | `cins`, `crm`, `cup` pickers; `Ctrl+G` `C` |
| docker | `fdc` opens a shell in a running container; `fdi` outputs an image's `repo:tag` |
| eza | `ls`, `ll`, `la`, `tree` and the `ff` file picker, when it wins the `listing` role (see lsd) |
| fd | `ffd` file picker |
| fnm | `cd` also switches Node versions |
| gh | `fpr` checks out a pull request; `fgi` opens an issue in the browser (both preview it) |
| glow | `fgl` picks a Markdown file and reads it in glow |
| gsudo | `sudo` → gsudo; `please` re-runs the last command elevated |
| jq | `fjq` live jq playground: type a filter, see its output, Enter runs it |
| lazygit | `lg` |
| lsd | When it wins the `listing` role ([roles](configuration.md#choose-a-tool-for-each-role)), the same commands as eza: `ls` (names, directories first), `ll` (long, with git status), `la` (`ll` plus hidden entries), `tree`, and `ff` (pick a file, outputs its path) |
| npm | `nls` → `npm list -g --depth=0`; `fns` runs a `package.json` script with the project's manager |
| oh-my-posh | `fpot` prompt theme picker (when it wins the `prompt` role) |
| posh-git | `fco` (checkout branch), `flog` (show commit), `fga` (stage files), `fstash` (apply stash) |
| procs | `fkill` process picker |
| btop | `btop` runs btop-lhm through gsudo, when btop-lhm is the build on `PATH` and gsudo is in your `Tools` |
| PSFzf | `Ctrl+T` (insert a path) and `Ctrl+R` (history) when it wins those roles (it does by default), `Alt+A` (pick an argument from history), fuzzy Tab |
| psreadline | `fprl` color theme picker; `Ctrl+P` / `Ctrl+N` history search |
| ripgrep | `frg` search-and-open picker |
| rustup | `frtc` picks the default toolchain |
| scoop | `sins`, `srm`, `sup` pickers; `Ctrl+G` `S` |
| tealdeer | `ftldr` picks a tldr page from every platform's list, previews it, and shows it, when it wins the `tldr-client` role (see tlrc) |
| tlrc | `ftldr`, the same picker, when it wins the `tldr-client` role |
| uv | `fvenv` activates a Python venv below the current folder |
| vivid | `fls` directory-color theme picker |
| winget | `wins`, `wrm`, `wup` pickers; `Ctrl+G` `W` |
| zoxide | `cd` jumps to frequent folders, `cdi` picks one; `fzo` folder picker |

Every command has help: `Get-Help fco -Full`, or the [reference](../reference.md#tool-companion-functions). Commands defined by a tool exist only after that tool is registered.

## Package manager pickers

The winget, scoop and Chocolatey pickers work the same way: search and install, uninstall, and update.

| Picker | Enter | Other keys |
| --- | --- | --- |
| `wins`, `sins`, `cins` | returns the install command, without running it | `Alt-R` installs now; `Alt-I` installs the highlighted package and keeps the picker open |
| `wrm`, `srm`, `crm` | uninstalls the selection | `Alt-X` uninstalls in place; `Alt-C` returns the command |
| `wup`, `sup`, `cup` | updates the marked packages | `Tab` marks; `Alt-A` updates everything |

<!-- interactive -->

```powershell
Import-Module DotForge
Start-DFSession -Config @{ Tools = @() }
Register-DFTool -Name winget
wins ripgrep
```

Pick ripgrep and press Enter to get `winget install --id BurntSushi.ripgrep.MSVC --exact`.

To put an install command on the command line instead, type a search term at the prompt, press `Ctrl+G` then `W` (winget), `S` (scoop) or `C` (Chocolatey), and pick. The term is replaced with the install command, ready to edit or run.

Requirements:

- winget pickers need the `Microsoft.WinGet.Client` module: `Install-Module Microsoft.WinGet.Client -Scope CurrentUser`.
- scoop pickers need the `Scoop` module: `Install-Module Scoop -Scope CurrentUser`. Search is much faster with `scoop install scoop-search`, which DotForge also hooks into `scoop search`.
- Chocolatey changes need an elevated shell. With gsudo registered, they run through it and show a UAC prompt.

## Notes on individual tools

### Claude Code (claude-code)

`Install-DFTool claude-code` uses Claude Code's own installer (`irm https://claude.ai/install.ps1 | iex`), which puts `claude.exe` in `~\.local\bin` and its versions in `~\.local\share\claude`, and updates itself. winget and npm are the other sources. Its config lives in `$XDG_CONFIG_HOME\claude` (`CLAUDE_CONFIG_DIR`); an existing `~\.claude` or `~\.claude.json` is linked, not moved. Desktop apps and editors need `CLAUDE_CONFIG_DIR` too: `Install-DFTool claude-code` sets it for them ([Desktop apps](configuration.md#desktop-apps)).

Its one-time setup adds to `settings.json`, only where you haven't set them: `defaultShell: "powershell"`, the PowerShell tool (`CLAUDE_CODE_USE_POWERSHELL_TOOL`), and Git Bash's path for the Bash and Monitor tools (`CLAUDE_CODE_GIT_BASH_PATH`, from your git; scoop's `current` folder when git came from scoop). Its theme follows yours through the [claude-themes](https://github.com/matcra587/claude-themes) plugin: DotForge adds that marketplace and installs and enables the theme's plugin with Claude Code's own `claude plugin` commands, then sets `theme`. DotForge's theme names map to the marketplace's themes (catppuccin, dracula, nord, gruvbox, tokyo-night, rose-pine, solarized, everforest, one-dark, onehalf, monokai, github); `ClaudeTheme` picks another, such as `light` or any `custom:<plugin>:<theme>`. The status says which plugin was installed, and from where. Nothing runs when the theme is already set. Aliases: `cc` (claude), `ccc` (`claude --continue`), `ccr` (`claude --resume`), each skipped if a program of that name exists.

To move a winget or npm install to the native one: uninstall it the way it was installed, then `Install-DFTool claude-code`.

### Script installers

Some tools are installed with their vendor's own script (`irm <url> | iex`). DotForge runs only the https URL written in the tool's record, shows it in the install plan, and asks once more before running it (not with `-Confirm:$false`). The script runs in a separate `pwsh`, with the tool's install variables set. The record also says how the tool updates (a command, or "updates itself") and which files `Remove-DFTool` deletes; those must be inside your home folder.

### bat

`BAT_THEME` is set to `Catppuccin Mocha`. A theme name bat doesn't know makes bat warn and use its own default.

### delta

delta becomes git's pager (`GIT_PAGER=delta`) when it wins the `diff` role. Its theme comes from `DELTA_FEATURES`, which adds a theme to the `features` in your git config rather than replacing them. The theme definitions are in `$XDG_CONFIG_HOME\delta\catppuccin.gitconfig`, which `Install-DFTool` keeps up to date.

When it sets delta up, `Install-DFTool` adds one line to your **global git config** so git can find that file:

```text
[include]
	path = C:\\Users\\you\\.config\\delta\\catppuccin.gitconfig
```

It prints the command to remove the line, and never adds it again after you remove it. To skip this step, set `$DFConfig.SkipSetup = @('delta')` before you set delta up.

### difftastic and diffutils

`difft old.py new.py` compares code by its structure, so moved brackets and new line breaks don't count as changes. To see git's diffs that way, choose it:

```powershell
$config = @{ Tools = @('git', 'delta', 'difftastic'); Defaults = @{ diff = 'difftastic' } }
```

git then runs difftastic itself (`GIT_EXTERNAL_DIFF`), and delta isn't used. DotForge never chooses this for you, because what `git diff` prints is then only for reading. For a patch file, use `git diff --no-ext-diff > my.patch`.

diffutils gives you the Unix `diff`, `cmp`, `diff3` and `sdiff`. `diff` replaces PowerShell's alias for `Compare-Object` only in what you type, so scripts still get PowerShell's.

**diffutils comes only from Chocolatey for now.** scoop's build says that two different files are the same when they have the same size and were saved in the same second. If you have it, remove it with `scoop uninstall diffutils`. Without Chocolatey, use `git diff --no-index old.txt new.txt`.

### sd, sed, yq, hexyl and hyperfine

- They keep no files and need no setup.
- sd, hexyl, hyperfine and difftastic need Microsoft's C++ runtime. winget brings it along for all of them but hexyl; scoop doesn't. If it's missing, `Install-DFTool` and `Get-DFToolStatus` say how to get it.
- Chocolatey's `sd` is another program, so DotForge doesn't use it.

### Pictures, video and PDF

File managers and previews use these programs, and each is useful by itself:

| Tool | Command | What for |
| --- | --- | --- |
| file | `file` | Says what kind of file something is |
| chafa | `chafa` | Shows a picture in the terminal |
| ffmpeg | `ffmpeg`, `ffprobe`, `ffplay` | Video and sound |
| imagemagick | `magick` | Converts and edits pictures |
| poppler | `pdftotext`, `pdftoppm`, `pdfinfo` | Text and pages from PDF files |
| exiftool | `exiftool` | Details stored in photos and other files |

- ImageMagick looks for its settings in `$XDG_CONFIG_HOME\ImageMagick` and then ignores `%LOCALAPPDATA%\ImageMagick`. If you have settings there, `Install-DFTool` links to them.
- winget only has a `file` from 2009, so DotForge takes it from scoop or Chocolatey.
- Chocolatey's exiftool leaves a broken `exiftool` command behind when you remove it, so DotForge uses it only when you name it (`-Via choco`).

### Per-folder environments: mise, ps-dotenv, direnv

These fill the `project-env` role, so only one is active: your `Defaults['project-env']` choice, otherwise mise, then ps-dotenv, then direnv.

- **mise** activates (`mise activate pwsh`) only when it's the `project-env` tool. Its shims folder is on PATH either way, so tools mise installed keep working under another `project-env` tool. Its setup adds `$XDG_CONFIG_HOME\mise\conf.d\dotenv.toml`, which makes mise load `.env` files as you change folders: the one in the current folder and each parent's, the nearest winning. A `.env` loads only after you approve its contents:

  <!-- system -->
  ```powershell
  mise trust .env
  ```

  Editing the file revokes the approval. Until you approve it, the shell warns that it isn't trusted and skips it, and mise's own commands (`mise ls`, `mise exec`, the shims) stop with an error. A `.env` in a parent folder counts too, so a stray `~\.env` blocks every folder under your home; DotForge notes it when that file exists. To approve whole folders, uncomment `trusted_config_paths` in that file:

  ```toml
  trusted_config_paths = ["~/projects/my-repo"]
  ```

  A trusted folder skips approval for every mise config file in it, not only `.env` files. A `mise.toml` can run commands (hooks, `exec()` templates), so list only folders whose files you write yourself, never a folder you clone other people's repos into.

  Delete the `paranoid` line to load every `.env` without approval, or delete the file to stop loading `.env` files. DotForge never overwrites it, and your `config.toml` overrides it. A project can also name its own files in `mise.toml` (`[env] _.file = ".env.local"`).
- **ps-dotenv** loads `.env` files from the current folder and its parents as you change folders. DotForge turns its safe mode on, so only folders you approve load. Pick it and add the folders to your `$DFConfig` block:

  ```powershell
  $DFConfig = @{
      Defaults           = @{ 'project-env' = 'ps-dotenv' }
      DotenvApprovedDirs = @('~\projects')
  }
  ```

  Set `DotenvSafeMode = $false` to load every `.env` without approval. Install it with `Install-DFTool -Name ps-dotenv`, which adds its scoop bucket (shown in the plan) first.
- **direnv** gets Git for Windows' bash through `DIRENV_BASH` unless your `direnv.toml` sets `bash_path`. Up to version 2.37.1 it unloads unrelated variables on Windows ([direnv#1488](https://github.com/direnv/direnv/issues/1488)), so DotForge warns while it's active.

### Pagers: moor, ov, less

These fill the `pager` role, so one of them sets `PAGER`: your `Defaults['pager']` choice, otherwise moor, then ov, then less. A `PAGER` you set yourself is kept unless you name a different tool in `Defaults`.

- **moor** gets `MOOR=-style <theme>` from your theme (`MoorTheme` or `Theme`), unless you've set `MOOR` yourself.
- **ov** gets a catppuccin config that follows your theme (`OvTheme` or `Theme`), passed with `--config` unless you have your own `$XDG_CONFIG_HOME\ov\config.yaml`.
- **less**: DotForge points `PAGER` at the native Windows build (scoop, winget `jftuga.less` or choco), not Git for Windows' copy in `Git\usr\bin`, which needs `TERM` set correctly. With only Git's copy installed, `PAGER` is plain `less`. Key bindings and less's options (`--RAW-CONTROL-CHARS --quit-if-one-screen --no-init`, in the file's `#env` section) come from `$XDG_CONFIG_HOME\less\lesskey` (`LESSKEYIN`), which DotForge seeds once and never overwrites; search history goes to `$XDG_STATE_HOME\less\history`. If you already had a `lesskey` there, add an `#env` section with a `LESS = ...` line to keep those options.

bat isn't a pager here: when it pages, it uses the `PAGER` above.

### Ctrl+R and Ctrl+T: PSFzf, television, fzf, skim

Ctrl+R (search history) and Ctrl+T (insert a path) are two roles, `history-search` and `path-insert`, so a different tool can own each key. Only the winner binds the key: your `Defaults` choice, otherwise PSFzf, then television, then fzf, then skim. For example, `Defaults = @{ 'history-search' = 'television'; 'path-insert' = 'skim' }`. A Ctrl+R or Ctrl+T binding you make yourself before DotForge loads is kept (`Get-DFToolStatus` says so) unless `Defaults` names a tool for that key.

- **skim** (`sk`) takes fzf's options, so it can also run every DotForge picker: `Defaults = @{ picker = 'skim' }`. It gets fzf's default layout through `SKIM_DEFAULT_OPTIONS`, plus catppuccin colors (`SkimTheme` or `Theme`).
- **television** (`tv`): its one-time setup downloads its channels (`tv update-channels`) unless you have some already and seeds `config.toml` with a catppuccin theme (`TelevisionTheme` or `Theme`). If you already had a `config.toml`, it's kept and setup tells you to set `ui.theme` yourself. To change the theme later, edit `ui.theme` in `$XDG_CONFIG_HOME\television\config.toml`; `Set-DFToolTheme` can't change it. Its Ctrl+R searches history and its Ctrl+T is a smart autocomplete that picks a channel from what you've typed.
- **fzf** and **skim** bind Ctrl+R and Ctrl+T through DotForge's own handler when they win: history is newest first without repeats, and picked paths are quoted when they hold a space.
- **fzf**'s layout (`--layout=reverse`, `--height=40%`, …) is in `$XDG_CONFIG_HOME\fzf\fzfrc` (`FZF_DEFAULT_OPTS_FILE`), seeded once: edit it to change fzf everywhere. If you delete it, fzf uses its own defaults until `Install-DFTool fzf -Redo` restores it. `FZF_DEFAULT_OPTS` holds only the theme colors, which a theme switch replaces.

### Alt+C: change folder (fzf, skim, broot)

Alt+C is the `directory-jump` role: a TUI version of `cd`. Pick a folder and the shell moves there. Only the winner binds it: your `Defaults` choice, otherwise fzf, then skim, then broot. For example, `Defaults = @{ 'directory-jump' = 'broot' }`. An Alt+C binding you make yourself before DotForge loads is kept unless `Defaults` names a tool for it. PSFzf no longer binds Alt+C.

With fzf or skim, the list shows zoxide's folders first, most used and most recent at the top, with no wait. They show as full paths in your theme's accent color: the folders scoring at least `DirectoryJumpMinScore` (3), at most `DirectoryJumpRanked` (10) of them, so folders you visited once don't crowd the list. Then the folders under the current one stream in, one level at a time, down to `DirectoryJumpDepth` levels (6 by default). Nearby folders show up within a moment, even in your home folder, and you can type while the deeper ones arrive. fd does the scan when it's in your `Tools` (it skips hidden folders and what `.gitignore` excludes); without it, DotForge scans by itself. Moving goes through zoxide's `cd`, so the folders you pick count toward its ranking. Without zoxide, the list is just the scan.

### broot

broot browses folders as a tree. `br` runs it in the current folder: leave it on a folder with Ctrl+Enter (or `:cd`) and the shell moves there. broot's own key for this, Alt+Enter, still works where the terminal lets it through; Windows Terminal takes Alt+Enter for fullscreen, so DotForge's seeded `verbs.hjson` adds Ctrl+Enter. A `verbs.hjson` you already had is kept: add `{ key: ctrl-enter, cmd: ":cd" }` to its `verbs` list yourself. Quit any other way and nothing changes. With broot as `directory-jump`, Alt+C runs `br` on folders only.

- Its config lives in `$XDG_CONFIG_HOME\broot` (`BROOT_CONFIG_DIR`). DotForge seeds `conf.hjson` and `verbs.hjson` once, from broot's own defaults.
- Its skin follows `Theme` (`BrootTheme`; the four catppuccin flavors) and is passed after your `conf.hjson` on every `br`, so `Set-DFToolTheme broot catppuccin-latte` takes effect on the next run. For a skin of your own, put it in a folder as `skin.hjson` and set `BrootTheme` to that folder's path.
- broot's one-time setup tells broot that DotForge provides `br`, so broot never offers to install its own. Its installer would add a line to your shell profiles.
- DotForge's `br` reads only the target folder from what broot writes, and never runs it. broot's own `br` does run it, and fails on a folder name with a `'` in it.

### peco and gum

- **peco** gets a catppuccin `$XDG_CONFIG_HOME\peco\config.json` once (`PecoTheme` or `Theme`); after that the file is yours.
- **gum** gets catppuccin colors through its `GUM_*` variables (`GumTheme` or `Theme`); a `GUM_*` color you set yourself is kept. Nothing else changes, since scripts expect gum's stock behavior.

### tldr pages: tealdeer and tlrc

Both show [tldr pages](https://tldr.sh): short help for a command, made of examples. Both install a program called `tldr`, and they fill the `tldr-client` role, so one of them gets the `ftldr` picker: your `Defaults['tldr-client']` choice, otherwise tealdeer. `ftldr` lists every page for every platform, previews the highlighted one, and shows it when you press Enter.

- **tealdeer** reads `$XDG_CONFIG_HOME\tealdeer\config.toml` (DotForge sets `TEALDEER_CONFIG_DIR`).
- **tlrc** reads `$XDG_CONFIG_HOME\tlrc\config.toml` (DotForge sets `TLRC_CONFIG`, which names the file itself).

`Install-DFTool` creates that file with catppuccin colors (`TealdeerTheme`/`TlrcTheme`, or `Theme`), titles on, and pages downloaded on first use and refreshed weekly. After that the file is yours. The page cache stays in each tool's own folder under `%LOCALAPPDATA%`, since neither tool reads its cache location from a variable it supports.

Install them with winget, DotForge's first choice for both. Scoop's packages set `TEALDEER_CONFIG_DIR` or `TLRC_CONFIG` in your Windows user environment to scoop's own folder, which competes with the one DotForge sets. Keep only one of the two installed: both are `tldr.exe`, so the one first on `PATH` runs whichever client wins the role.

Because of that shared name, `Get-DFToolStatus` only says which of the two you have when DotForge installed it and the file hasn't changed since. Otherwise both show `?`.

### gnupg

`Install-DFTool gnupg` installs [Gpg4win](https://www.gpg4win.org), which has GPG and a window for managing keys, and keeps your keys in `$XDG_CONFIG_HOME\gnupg` (`GNUPGHOME`), for desktop apps too. If you already have GPG, from any source, that copy is used.

- DotForge never opens your keys. If they are in GPG's usual folder, `%APPDATA%\gnupg`, DotForge links to them where they are.
- Scoop's `gpg` package always uses its own folder. DotForge leaves it that way and doesn't set `GNUPGHOME`.
- Git comes with its own, older GPG, which can't use a Windows folder. It doesn't count as installed. When it comes first on `PATH`, DotForge puts the other copy's folder before it, in your shells.
- If git has no `gpg.program`, setup sets it to the GPG it set up, in your global git config. Otherwise git would use its own, which can't find the keys. A value of yours is never changed. When an update moves GPG, DotForge corrects the value it wrote. It never turns signing on or picks the kind of signature.
- Not checked: a `gpg.program` in a file that git includes only for some repositories (`includeIf`). DotForge's value can win over that one. `SkipSetup = @('gnupg')` keeps DotForge out of your git config.

### Signing your commits

Name the tool that signs, and the key. `Install-DFTool` then sets git up for it:

```powershell
$DFConfig = @{
    Tools      = @('openssh')
    Defaults   = @{ 'commit-signing' = 'openssh' }
    SigningKey = '~/.ssh/id_ed25519.pub'
}
```

| Tool | `SigningKey` | On GitHub |
| --- | --- | --- |
| `openssh` | the path of your **public** key, or `key::` and the key itself | Verified, once you add the key there as a **signing** key |
| `gnupg` | the id of your GPG key | Verified, once you add the key there |
| `gitsign` | none: you sign in through your browser | Unverified |

- **Nothing changes until you name a tool.** DotForge never picks one, and if the one you name isn't there, no other takes its place.
- The plan shows each git setting it changes, with the old and the new value: `gpg.format`, `user.signingkey` and the signing program. `Install-DFTool openssh -WhatIf` shows the plan and changes nothing.
- DotForge records your old values. Name another tool, or none, and the next `Install-DFTool <tool>` or `Sync-DFTool` puts them back. So does `Remove-DFTool`. A value you changed since then is left alone.
- If the key is missing or the wrong kind, nothing changes and you're told why. DotForge never opens a private key. Leave `SigningKey` out, and the key git already has is kept if it's the right kind.
- `commit.gpgsign`, which signs every commit, is yours. DotForge only says so when it's off. To turn it on: `git config --global commit.gpgsign true`.
- After you change the tool or the key in your config, a new shell names the command that updates git.

**From GPG to SSH.** Make a key if you have none (`ssh-keygen -t ed25519`), and add its `.pub` file to GitHub as a signing key. Change your config as above, then run `Install-DFTool openssh`. **Keep your GPG key on GitHub,** or the commits it signed show as unverified.

**Key with a passphrase.** Windows' key agent can remember it. It is off until you turn it on, as administrator:

<!-- system -->
```powershell
Set-Service ssh-agent -StartupType Automatic
Start-Service ssh-agent
```

Then run `ssh-add` once, in a normal shell. DotForge has git sign with Windows' `ssh-keygen` when it's there, because git's own can't use that agent.

**Checking SSH signatures on your PC.** GitHub needs nothing more, but `git log --show-signature` needs a list of the keys you trust, one line for each: an email address, then the public key. DotForge doesn't make that list. To trust your own key:

<!-- system -->
```powershell
$trusted = "$HOME/.ssh/allowed_signers"
"$(git config user.email) $(Get-Content ~/.ssh/id_ed25519.pub)" | Add-Content $trusted
git config --global gpg.ssh.allowedSignersFile $trusted
```

### OpenSSH and its server

- **`openssh`** is the client: `ssh`, `scp`, `ssh-keygen`. Windows 11 comes with it, so there is usually nothing to install.
- **`sshd`** is the server. `Install-DFTool sshd` starts it, now and each time Windows starts. **Computers on your private networks can then sign in to your PC** with your Windows password, or with a key you allow. Older versions of Windows allow it on public networks too; the firewall rule is `OpenSSH-Server-In-TCP`. DotForge doesn't change that rule or the server's settings, which are in `C:\ProgramData\ssh`.
- A server that is on your PC already stays as it is.
- Both come from Windows Update, through DISM. That needs administrator rights and the internet, and can take ten minutes.
- `Remove-DFTool sshd` stops the server and uninstalls it. Its settings and keys in `C:\ProgramData\ssh` stay.

**The preview.** Microsoft also has a newer OpenSSH, as a preview. Only one OpenSSH can be on the PC, because both use the same services, so remove Windows' own first. DotForge uses the preview only when you ask for it with `-Via winget`:

<!-- system -->
```powershell
Remove-DFTool sshd, openssh
Install-DFTool openssh -Via winget         # the client only
Install-DFTool sshd, openssh -Via winget   # or: the server and the client
```

- **What the preview's server adds:** it blocks an address for a while after repeated wrong sign-ins, and it can use encryption that should resist future quantum computers. Windows' own (9.5) does neither.
- **What it costs:** Microsoft says it isn't ready for production, and Windows Update doesn't update it. `Update-DFTool sshd` does.
- Your server's settings and keys stay when you switch, because both use `C:\ProgramData\ssh`.
- The server and the client are one package, so they go together: `Remove-DFTool sshd, openssh`. If you use both, DotForge refuses to remove only one.
- **Switch while you sit at the PC,** never over SSH. The server is gone between the two commands, so you couldn't get back in.

### git and PowerShell

`Install-DFTool git` installs git and changes none of its settings. lazygit, posh-git and gitsign can't work without git, so asking for one of them asks for git too, in your config or with `Install-DFTool`.

`Install-DFTool powershell` is for a PC where PowerShell came from somewhere else, or to have it in your list of tools. **DotForge never updates or removes the PowerShell it runs in:** that could close your shell halfway, and an SSH connection with it. `Update-DFTool` shows the new version, `Remove-DFTool` says why it refuses, and both give you the command to run in `cmd` instead. `-Force` doesn't change that.

### 7zip and ouch

7-Zip opens almost every kind of archive, and other programs often need it. ouch does the common kinds with one short command, and also opens and makes `.7z` files without 7-Zip. Having both is fine.

- winget's 7-Zip doesn't put `7z` where the command line finds it. `Install-DFTool 7zip` remembers where it is, and every shell that loads DotForge can then run `7z`. It works the same if you already installed 7-Zip yourself.
- winget's `7zip.7zr` is a smaller 7-Zip for the command line only. It can't open zip or rar files and its command is `7zr`, so DotForge doesn't use it.
- winget doesn't have ouch, so it comes from scoop or cargo. It needs Microsoft's C++ runtime, which many programs install. If the runtime is missing, `Install-DFTool` and `Get-DFToolStatus` say how to get it.
- With carapace set up, Tab completes the options of both.

### age and rage

Both encrypt files, with a small key or a passphrase. They do the same job and read each other's files, so you need only one; having both does no harm. GPG can't read their files, nor they GPG's.

- **You make and keep your keys.** DotForge never makes, moves or looks for them, and neither tool has a usual place for them. **If you lose the key, the files are lost too,** so keep a copy of it somewhere safe.
- rage needs Microsoft's C++ runtime. winget installs it along with rage; scoop doesn't, so DotForge tries scoop last for rage. If the runtime is missing, `Get-DFToolStatus` says so.
- With carapace set up, Tab completes the options of both.

Make a key, encrypt a file, and get it back. With rage, the commands are `rage-keygen` and `rage`:

<!-- Not run by the tests: age-keygen writes to stderr even when it works. Run by hand in Windows Sandbox, 2026-12-30. -->
<!-- fragment -->
```powershell
Set-Content notes.txt 'something private'
age-keygen -o key.txt
age --encrypt -i key.txt -o notes.txt.age notes.txt
age --decrypt -i key.txt -o notes-again.txt notes.txt.age
```

<!-- output: varies -->
```text
age-keygen: warning: writing secret key to a world-readable file
Public key: age1pq1...
```

You can ignore the warning in your own user folder: only you, Windows itself and administrators can read the file. The public key is about 2,000 characters long. To let someone else encrypt files for you, give them your public key, never the key file: `age-keygen -y key.txt` prints it.

### fnm and zoxide

zoxide replaces `cd` with a smart version: `cd proj` jumps to the most-used folder matching `proj`, and `cdi` picks from a list. fnm wraps the same `cd` to switch Node versions when a folder has a `.nvmrc` or `.node-version`. DotForge chains the two, so `cd` does both.

zoxide hooks the prompt, so it must be set up after your prompt engine; DotForge orders that for you. If you switch oh-my-posh themes with `fpot`, folder tracking stops until you open a new shell.

Desktop apps and editors that run `npx` or a global npm package (an agent launcher, an editor's language server) don't start from pwsh, so they need fnm's folder and npm's config and cache in the Windows user environment: `Install-DFTool fnm, npm` writes them ([Desktop apps](configuration.md#desktop-apps)). Without it, their npm reads `~\.npmrc` and caches in `%LOCALAPPDATA%\npm-cache`. The same command adds `$XDG_DATA_HOME\fnm\aliases\default` to the user `PATH`, so they find Node; that folder always points at fnm's default version (`fnm default`). fnm needs a default Node version before anything finds Node: `Install-DFTool fnm` offers to install one through fnm, and fnm is marked as needing action until there is one. Never add a `fnm_multishells` folder: each belongs to one shell and stops working when it closes.

### glow and fastfetch

glow reads its config from `$XDG_CONFIG_HOME\glow\glow.yml` (DotForge sets `GLOW_CONFIG_HOME`); DotForge wraps it only to pass the session's style with `-s`. fastfetch doesn't read its config location from environment variables on Windows, so DotForge wraps it to pass `$XDG_CONFIG_HOME\fastfetch\config.jsonc` explicitly. You use them as normal:

<!-- system -->
```powershell
Import-Module DotForge
Start-DFSession -Config @{ Tools = @('glow') }
Register-DFTool -Name glow
'# Hello' | Set-Content hello.md
Set-DFToolTheme glow notty | Out-Null
glow hello.md
```

<!-- output: varies -->
```text
  # Hello
```

1. `Set-DFToolTheme glow <style>` switches glow's style for the rest of the session.
2. fastfetch's config file is created from DotForge's template when it is set up, then left for you to edit.
3. fastfetch and smartmontools make up the [startup banner](configuration.md#startup-banner): `ShowBanner = $true`. smartmontools adds no commands of its own; its `smartctl` reads each drive's health for the banner.

### gsudo

`sudo` runs gsudo. If Windows' own `sudo.exe` would otherwise win, DotForge moves gsudo's folder to the front of `PATH`. `please` runs the previous command again, elevated, in a new process.

Windows' own `sudo` isn't a separate DotForge tool: when DotForge needs admin rights (an install through choco), it uses gsudo if it's in your `Tools`, else Windows' `sudo` when it's turned on in inline mode, else a separate administrator window.

### Process viewers and disk usage

These tools all do their own thing and live side by side; none of them takes a classic name such as `top`, `du` or `df`. `Get-DFRole process-viewer` and `Get-DFRole disk-usage` list them. `+admin-tools` installs a sensible pair: procs and dust.

- **procs**, **bottom** (`btm`) and **duf** follow `Theme` with their own light or dark colors (`ProcsTheme`, `BottomTheme`, `DufTheme`).
- **Config folders:** procs, bottom, glances and gdu read their config from `$XDG_CONFIG_HOME\<tool>\` once you create it there (for example `$XDG_CONFIG_HOME\bottom\bottom.toml`), and dust reads `$XDG_CONFIG_HOME\dust\config.toml` itself. A config you already have in the tool's own location (for example `%APPDATA%\bottom\bottom.toml`) holds the tool back until you run `Resolve-DFToolConflict`.
- **dua** keeps its config in `%APPDATA%\dua-cli` whatever `XDG_CONFIG_HOME` says, and has no flag to change that.
- **btop** comes in two builds, both installed as `btop.exe`. Plain `btop` (the default) runs as you. `btop-lhm` (`scoop install btop-lhm`) adds hardware sensors through LibreHardwareMonitor and needs admin rights; with gsudo in your `Tools`, DotForge runs it through gsudo in the same console. btop keeps `btop.conf` beside its exe, so it can't move under XDG; setup copies catppuccin themes into its themes folder, and you choose one with `color_theme` in `btop.conf` or in btop's options. scoop keeps each build's folder separately, so after switching builds run `Invoke-DFToolSetup btop` to copy the themes again.
- **pstop:** winget's install also adds an `htop` link to pstop. htop itself has no Windows build. ncdu has none either; gdu is its port.

### komorebi

komorebi reads its config (`komorebi.json`, `applications.json`, `komorebi.bar.json`) from `KOMOREBI_CONFIG_HOME`, which DotForge points at `$XDG_CONFIG_HOME\komorebi`. komorebi starts at sign-in, outside pwsh, so it needs the variable in the Windows user environment too: `Install-DFTool komorebi` sets it ([Desktop apps](configuration.md#desktop-apps)). Existing config files in your home folder are linked from the XDG folder, never moved.

### lsd

lsd crashes when pointed at a config file that doesn't exist (lsd 1.2.0), so DotForge passes `--config-file $XDG_CONFIG_HOME\lsd\config.yaml` only while that file exists; without it, lsd uses its own defaults. If you already have a config in lsd's own locations (`%USERPROFILE%\.config\lsd` or `%APPDATA%\lsd`), lsd stays inactive as a conflict until you run `Resolve-DFToolConflict lsd -Move` or `-Adopt`.

### mdcat and mdv

mdcat's theme is set through `MDCAT_THEME`, and its completions are registered. mdv has no theme variable, so its theme is written to `$XDG_CONFIG_HOME\mdv\config.yaml` when mdv is set up, and never changed after that.

### oh-my-posh and starship

These are prompt engines; install one. Both follow `Theme` (or `StarshipTheme`, `OhMyPoshTheme`), and `Set-DFToolTheme` switches them live.

- **oh-my-posh** uses `$Env:POSH_THEME` if you set it, otherwise the single `*.omp.*` file in `$XDG_CONFIG_HOME\oh-my-posh\` (it warns when there are several). With neither, it uses the catppuccin theme that matches `Theme`: a same-named `.omp.json` in `POSH_THEMES_PATH`, else the copy DotForge ships (oh-my-posh's own catppuccin themes). `Set-DFToolTheme oh-my-posh catppuccin-latte` switches to that theme for the rest of the session, even over your own config.
- **starship** reads `$XDG_CONFIG_HOME\starship\starship.toml`, which DotForge never writes. If its top-level `palette` line names a different catppuccin flavor than `Theme`, DotForge writes a copy to `$XDG_CACHE_HOME\dotforge\starship\starship-<palette>.toml` with only that line changed (one per palette, so open shells using different flavors don't affect each other) (adding the flavor's `[palettes.*]` table if your file lacks it), and points `STARSHIP_CONFIG` at the copy. When the palette already matches, starship reads your file, so your edits show at once. While the copy is in use, an edit to your file shows from the next shell (or the next `Set-DFToolTheme starship …`). A `STARSHIP_CONFIG` you set yourself is used the same way: it's the file DotForge copies, and it's never written. A config without a `palette` line keeps its own colors; setup says so once.

`fpot` previews and applies oh-my-posh themes for the current session. It lists the `*.omp.json` files in `POSH_THEMES_PATH`, which DotForge sets to `$XDG_DATA_HOME\oh-my-posh\themes`; copy the themes you want to browse there.

### PSReadLine

DotForge sets Emacs editing keys, history predictions, a 10,000-entry history saved incrementally without duplicates, and a color theme. It moves the history file to `$XDG_STATE_HOME\psreadline\history`; your old history in PowerShell's default location isn't copied there. See [configuration](configuration.md#command-line-editing-keys) to keep Windows keys.

### rustup, uv and other relocated tools

Some tools move their data under the XDG folders: rustup to `$XDG_DATA_HOME\rustup` and `$XDG_DATA_HOME\cargo`, uv's tools and Pythons to `$XDG_DATA_HOME\uv`. A toolchain or package already installed in the old location stays there, linked from the XDG folder. `Install-DFTool` and `Update-DFTool` set these variables while the installer runs, so installing rustup, or a crate through cargo, lands in the new folders without setting anything first. The [safety page](safety.md) lists every relocated tool.

bun, pnpm, pipx, pip and python follow too:

- **bun:** global packages and their commands go in `$XDG_DATA_HOME\bun` (its `bin` goes on `PATH`), and its cache in `$XDG_CACHE_HOME\bun`.
- **pnpm:** its global commands go in `$XDG_DATA_HOME\pnpm` (on `PATH`). pnpm reads the `XDG_*` folders itself for its config, store, cache and state.
- **pipx:** its apps' environments go in `$XDG_DATA_HOME\pipx`. Their commands stay in `~\.local\bin`.
- **pip:** its config file is `$XDG_CONFIG_HOME\pip\pip.ini`, and its cache `$XDG_CACHE_HOME\pip`.
- **Python:** the REPL keeps its history in `$XDG_STATE_HOME\python\history` (Python 3.13+).

An old home that already holds packages or history (`~\.bun`, pnpm's `%LOCALAPPDATA%\pnpm`, pipx's `%LOCALAPPDATA%\pipx\pipx`, `~\.python_history`, an existing `pip.ini`) stays where it is: DotForge links the XDG location to it. Caches are never linked; an old cache can simply be deleted.

### vivid

vivid generates `LS_COLORS`, which eza, lsd and many other listing tools read. DotForge seeds `$XDG_CONFIG_HOME\vivid\filetypes.yml`, vivid's list of file types trimmed to the common ones, so `LS_COLORS` stays around 6,500 characters instead of 18,000 (cmd and batch files ignore a variable over 8,191). Add a file type there and the next shell picks it up; delete the file and vivid looks for its own (`%APPDATA%\vivid\filetypes.yml`), else uses its full built-in list. The generated value is cached, so vivid runs only when the theme or that file changes. After upgrading vivid, refresh it with `Invoke-DFApplyLSColorsTheme -Name <theme> -Force`.

## Troubleshooting

| Symptom | Cause | Fix |
| --- | --- | --- |
| `the 'Microsoft.WinGet.Client' module is required` | winget pickers without their module | `Install-Module Microsoft.WinGet.Client -Scope CurrentUser`. |
| `the 'Scoop' module is required` | scoop pickers without their module | `Install-Module Scoop -Scope CurrentUser`. |
| `no oh-my-posh config found` | no theme file where DotForge looks | Set `$Env:POSH_THEME`, or put one `*.omp.json` in `$XDG_CONFIG_HOME\oh-my-posh\`. |
| `direnv requires PowerShell 7.2+` | older PowerShell | Upgrade PowerShell. |
| `direnv <v> on Windows unloads environment variables it didn't set` | direnv 2.37.1 or older is your `project-env` tool | Switch with `$DFConfig.Defaults = @{ 'project-env' = 'mise' }`, or update direnv once a fixed release ships. |
| `direnv needs Git for Windows' bash` | no `bin\bash.exe` above `git.exe` | Install Git for Windows, or set `bash_path` in `direnv.toml`. |
| `mise WARN <file> is not trusted` (or `mise ERROR The environment file ... is not trusted`) | mise found a `.env` you haven't approved, in this folder or a parent | Review it, then `mise trust <file>`; add the folder to `trusted_config_paths`; or move a stray one (often `~\.env`). |
| `dotenv info: <file> is not authorized` | ps-dotenv's safe mode found a `.env` outside your approved folders | Add the folder to `DotenvApprovedDirs`, or set `DotenvSafeMode = $false`. |
| rustup can't find your toolchain | `RUSTUP_HOME` now points under `$XDG_DATA_HOME` | Move `~\.rustup` and `~\.cargo` there, or run `rustup toolchain install stable`. |
| `zoxide` stops learning folders after `fpot` | the theme switch replaced the prompt hook | Open a new shell. |

More on the [troubleshooting page](troubleshooting.md).
