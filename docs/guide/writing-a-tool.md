# Writing a tool record

**Audience:** contributors adding a tool to DotForge, or changing how one is configured.  
**Topic:** the `Tools/<name>.json` record, companion scripts, one-time setup scripts, and the rules every tool follows.  
**Goal:** a new tool that `Register-DFTool` configures, with tests passing.

Read [docs/plugin-architecture.md](../plugin-architecture.md) and [docs/builtin-safety-policy.md](../builtin-safety-policy.md) first. The short version: adding a tool never changes DotForge's core code, and a tool never replaces a built-in PowerShell command without documented reasons.

## Quick start

A tool is one JSON file. Try one out from a scratch folder with `-ToolsPath`, which reads records from that folder instead of the module's `Tools\`:

```powershell
Import-Module DotForge
Start-DFSession -Config @{ Tools = @() }
$tools = Join-Path $HOME 'scratch-tools'
New-DFDirectory $tools
@'
{
  "name": "whereexe",
  "description": "Windows where.exe, as a demo tool",
  "executable": "where.exe",
  "tags": ["search", "demo"],
  "xdg": { "method": "default" },
  "env": { "WHEREEXE_DEMO": "on" },
  "aliases": { "wh": { "command": "where.exe" } }
}
'@ | Set-Content (Join-Path $tools 'whereexe.json')

Register-DFTool -Name whereexe -ToolsPath $tools
"WHEREEXE_DEMO=$Env:WHEREEXE_DEMO"
(Get-Alias wh).Definition
```

```text
...
WHEREEXE_DEMO=on
where.exe
```

1. DotForge finds `where.exe` on `PATH`, so the tool counts as installed.
2. The `env` block sets `WHEREEXE_DEMO` for the session.
3. The `aliases` block defines `wh`. Without `args` (or with `"args": []`) it's a plain alias; with arguments it becomes a small function that adds them.

To keep the tool for yourself, put the file in your own tools folder instead: see [Your own tools](your-own-tools.md). To add it to DotForge for everyone, put it in the repository's `Tools\` folder and run the tests (see [Check your work](#check-your-work)).

## The record

| Field | Required | Meaning |
| --- | --- | --- |
| `name` | yes | Tool name; the file must be `Tools/<name>.json`. |
| `executable` | yes | What must be on `PATH` (e.g. `bat.exe`); for `"type": "module"`, the module name. |
| `executableExclude` | | Glob patterns of install locations to skip when a role's `env` uses `${DF_TOOL_EXE}`, e.g. `["*\\Git\\usr\\bin\\*"]`. Detection ignores them. |
| `type` | | `exe` (default) or `module`. A module tool is detected with `Get-Module -ListAvailable`. |
| `description` | | One line; shown by `Get-DFTool` and `Find-DFTool`. |
| `tags` | | Words for `Get-DFTool -Tag` and `Find-DFTool`. |
| `packages` | | Install ids per **source**: a system manager (`scoop`, `winget`, `choco`), a registry (`npm`, `crates`, `psgallery`), or a version manager (`fnm`, `mise`). A value is an id, or `{ "id": "...", "feed": { "name": "...", "url": "..." } }` for a package in a third-party feed such as a scoop bucket; `Install-DFTool` adds the feed (shown in the plan first), then installs `<feed>/<id>`. A `script` value installs with the vendor's own script: `{ "id": "<https url>", "installed": "${HOME}/…/tool.exe", "update": ["tool", "update"] or "self", "remove": ["${HOME}/…", "${XDG_DATA_HOME}/…"] }`; DotForge runs only that URL, treats the tool as installed when `installed` exists, and deletes only the `remove` paths (inside the home folder). |
| `install` | | `{ "prefer": ["winget", "scoop"] }`: this tool's preferred sources, for when one package is official or better maintained. `{ "avoid": { "scoop": "<why>" } }`: sources that install this tool where DotForge can't fix it (one sentence each, shown to the user); they go last unless the user names one. Only sources in `packages`, and never one source in both. The user's `-Via` and `InstallVia` still win, and `IncludeSources`/`ExcludeSources` still decide which sources are allowed. |
| `installs` | | Makes the tool a **package manager**; see [Package managers](#package-managers). |
| `xdg` | | How the tool's files move to XDG folders; see below. |
| `env` | | Other environment variables to set every session. When the tool reads a config file, put settings there instead (`setup.seed`) and keep only a variable that points at it; `env` is for settings a tool takes only from a variable (fzf's `FZF_DEFAULT_COMMAND`), live theme values, and role variables. Values may use `${XDG_*}`. A role's variables (`PAGER`, `EDITOR`, `GIT_PAGER`, …) go in the role block instead. A value you set outside DotForge is kept (see [Your own environment values win](configuration.md#your-own-environment-values-win)). |
| `desktop` | | Variables from `xdg.vars` or `env` that programs started outside pwsh need too (a sign-in task, a desktop app): `["KOMOREBI_CONFIG_HOME"]`. DotForge writes them to the Windows user environment when the user runs `Install-DFTool`, never at load; until then the tool's status notes them. See [Desktop apps](configuration.md#desktop-apps). |
| `verify` | | Paths that exist once the tool is usable, for a tool that installing alone doesn't make usable: `[{ "path": "${XDG_DATA_HOME}/fnm/aliases/default", "message": "fnm has no default Node version", "finish": { "tool": "node", "source": "fnm" } }]`. `path` starts with `${XDG_CONFIG_HOME}`, `${XDG_DATA_HOME}`, `${XDG_STATE_HOME}` or `${XDG_CACHE_HOME}`, or is a full path; it follows the tool's own variable when the user set that elsewhere. `finish` (optional) names a tool that fixes it and the source to install it from; `Install-DFTool` offers it. While a path is missing the tool still loads, and `message` is shown. Nothing is run. |
| `typed` | | Commands the tool takes only in lines you type, never in scripts: `{ "rm": "Remove-Item", "find": {}, "ls": { "replaces": "Get-ChildItem", "args": ["--color=auto"] } }`. The value names the PowerShell command that may be replaced; a name that means anything else by then is left alone. The programs sit beside the tool's `executable`. Also in a role block, for the role's winner. |
| `programFolders` | | Folders an installer puts the program in without adding them to `PATH`: `["${PROGRAMFILES}/7-Zip"]`. Each starts with `${PROGRAMFILES}`, `${HOME}`, `${APPDATA}`, `${LOCALAPPDATA}` or `${SCOOP}`. `Install-DFTool` looks there when the program isn't on `PATH` and records the folder; a load puts the recorded one last on `PATH`, without looking. |
| `commandSwitch` | | For a tool that takes command names by itself, through code in the profile: `{ "status": ["status"], "on": ["enable"], "off": ["disable"] }`, the arguments that list its commands and turn them on and off. `Install-DFTool` uses it for `Commands` in the config. |
| `notBeside` | | For a program whose name another tool uses too: `["psmux.exe"]` in tmux's record says that a `tmux.exe` beside a `psmux.exe` is psmux's. `Install-DFTool` passes that copy over, also looks in `programFolders`, and records the right one's folder; a load puts it first on `PATH`. |
| `appAlias` | | For a program that a Windows app has too, as an empty file in `%LOCALAPPDATA%\Microsoft\WindowsApps`: which apps are the tool, and which aren't. `app` names the ones that are: `{ "app": ["Microsoft.PowerShell"] }`; a name may end in `*` (`PythonSoftwareFoundation.Python.3.*`). `placeholder` names apps whose file only opens the Store, and `launcher` those whose file may have no program behind it; the tool is then unknown. An app that no list names is another product: NanaZip's `7z.exe` isn't 7-Zip, so the status and `Install-DFTool` don't take it for that. App names are those of the folders beside the file, without the part after the last `_`. Name the app when winget or the Store installs your tool as one. |
| `installerOnly` | | `true` for a record that stands for a way of installing, not for a program you'd ask for (`script` runs pwsh, `windows` runs dism). Its program's name then never counts as shared with another tool's. |
| `start` | | The line of PowerShell that starts the program in each shell without DotForge, for when the user releases the tool: `"zoxide init powershell \| Out-String \| Invoke-Expression"`. In a role block when only the role's winner is started. See [Starting without DotForge](#starting-without-dotforge). |
| `desktopPath` | | Folders desktop apps need on the Windows user `PATH`: `[{ "path": "${XDG_DATA_HOME}/fnm/aliases/default", "commands": ["node", "npm", "npx"] }]`. `path` starts with `${XDG_CONFIG_HOME}`, `${XDG_DATA_HOME}`, `${XDG_STATE_HOME}` or `${XDG_CACHE_HOME}`, or is a full path: a relative folder is a schema error. `commands` (optional) are the command names the folder provides; DotForge looks for another copy of them on the `PATH` before it adds the folder. Written by `Install-DFTool`, never at load. See [Desktop apps](configuration.md#desktop-apps). |
| `aliases` | | `{ "<alias>": { "command": "...", "args": [ ... ], "ifFree": true } }`; `args` is optional. `ifFree` skips the alias, with a status note, when a program of that name is on PATH (claude-code's `cc` never hides a C compiler). A role's aliases (`ls`, `ll`, …) go in the role block instead. |
| `picker` | | A declarative fzf picker, or a list of them; see below. |
| `after` | | Tools (`"zoxide"`) or roles (`"role:version-manager"`) this one is registered after, when both are requested. Ordering only: it requests nothing. |
| `requires` | | Tools (`"fzf"`) or roles (`"role:js-runtime"`) this tool can't work without. A required tool is requested automatically and registered first; if it's missing or excluded, this tool isn't activated. A role requirement orders this tool after the role's requested members; it never picks a member for the user, and never blocks. |
| `roles` | | The roles the tool joins, e.g. `{ "pager": { "priority": 10, "env": { "PAGER": "less" } } }`; see [Joining a role](#joining-a-role). |
| `theme` | | The tool's theme: `{ "key": "BatTheme", "default": "catppuccin-mocha", "map": { … }, "env": { "BAT_THEME": "{theme}" } }`. Optional `files` (theme files in `Tools/<files>/` and `$XDG_CONFIG_HOME\<files>\themes`: `<theme>.json`, or a `<theme>` folder for a tool that reads its theme from a folder; with `files` and no `valid`, a theme with no match is left unset), `valid` + `fallback` (names the tool accepts, and what to use otherwise), `command` (for a theme your companion applies: the command that switches it), `apply` (for a theme your companion applies: a global function taking `-Name <value>`, which `Set-DFToolTheme` calls to switch it live). See [Themes and wrappers](#themes-and-wrappers). |
| `wrapper` | | Runs the executable through a function that adds arguments: `{ "args": ["-s", "{theme}", { "ifFile": "${XDG_CONFIG_HOME}/x/config", "args": ["--config", "{file}"] }] }`. `ifFile` may use `{theme}` (lsd: `{theme}/config.yaml`); it is checked on each call. `custom: true` when your companion builds it with `New-DFToolWrapper -Invoke`. |
| `themeMap` | | Legacy: use `theme.map`. Still read when `theme.map` is absent. |
| `settings` | | Free-form values for the tool's companion script (`$DFCurrentTool.settings`). |
| `prewarm` | | `false` stops DotForge pre-loading a module tool in the background. |
| `setup` | | `{ "seed": { "<destination>": "<file under Tools/>" }, "deploy": { "<destination>": "<file or folder under Tools/>" }, "notes": [ { "text", "ifFile"?, "unlessFile"? } ], "gitConfig": { "<setting>": "<value>" } }`: default config files copied once, files DotForge keeps up to date, git settings, and notes for steps only the user can take, in the one-time setup step (see below). |

### `xdg.method`

| Method | What DotForge does |
| --- | --- |
| `default` | Nothing: the tool already follows XDG. |
| `env` | Sets each `xdg.vars` variable that isn't already set (a value you set yourself is kept), and creates each folder in `xdg.dirs`. Values are `${XDG_*}` path templates only. |
| `wrapper` | Nothing in the record; the companion script wraps the executable (as glow and fastfetch do). |
| `manual` | Warns, with `xdg.instructions`, that the user must configure it. |

Non-path values (flags, theme names) belong in `env`, not `xdg.vars`.

In a companion or setup script, get such a folder with `Get-DFToolLocation -Name <tool> -Key <VARIABLE>`, never from `$Env:<VARIABLE>`: DotForge leaves the variable unset when it links to a user's existing data.

### `xdg.native`

Where the tool keeps its config, data or state when DotForge doesn't relocate it, so DotForge finds a user's existing data and links the XDG location to it instead of hiding it ([When DotForge finds your existing config](configuration.md#when-dotforge-finds-your-existing-config)). One entry per relocated path, keyed by its `xdg.vars` variable, its `setup.seed` target, or (for a path a wrapper or companion sets) the target template itself:

<!-- fragment -->

```json
"xdg": {
  "method": "env",
  "vars": { "BAT_CONFIG_PATH": "${XDG_CONFIG_HOME}/bat/bat.conf" },
  "native": {
    "BAT_CONFIG_PATH": ["${APPDATA}/bat/config", "${HOME}/.config/bat/config"]
  }
}
```

The object form `{ "paths": [...], "guide": "..." }` adds a guide: what to do before keeping the XDG copy instead (`Install-DFTool`'s `KeepXdg` answer), shown when both locations hold content (`move` and `block` were retired: DotForge never moves data).

1. List the defaults for Windows, Linux and macOS as `${HOME}`, `${APPDATA}`, `${LOCALAPPDATA}`, `${SCOOP}` (where a manager keeps data beside the program, e.g. `${SCOOP}/persist/bitwarden-cli/bw-data`) or `${XDG_*}` templates; a path that doesn't exist on a machine is skipped.
2. Use `[]` when the tool's own default already is the XDG location.
3. Order matters: the first path with content is the one DotForge links to.
4. When a `settings` field can point the tool somewhere else (fastfetch's `configPath`), add `"setting": "configPath"` to the object form: that value, when set, is the target.
5. When an installer leaves files in a default location, name them: `"ignore": ["common.conf", "*.lock"]` in the object form. A folder with only those files counts as empty. File names only, and never a file that can hold something the user would miss.
6. Caches need no entry. `tests/ToolNative.Coverage.Tests.ps1` fails when a relocated config, data or state path has none.

### `xdg.without`

When somebody stops using DotForge for your tool, the program has to go on finding its settings. For a file or folder that one of `xdg.vars` leads to, DotForge knows the answer: that variable. For any other one, say it here:

```json
"without": {
  "${XDG_CONFIG_HOME}/peco/config.json": { "looks": ["${HOME}/.config/peco/config.json", "${XDG_CONFIG_HOME}/peco/config.json"] },
  "${XDG_CONFIG_HOME}/fzf/fzfrc": { "variable": "FZF_DEFAULT_OPTS_FILE" }
}
```

The key is the path as it is in the rest of the record, or the name of one of `xdg.vars`. Each value has at least one of these:

| Field | Meaning |
| --- | --- |
| `looks` | The places where the program looks by itself. One that starts with an XDG folder counts only while that variable is set |
| `variable` | A variable that leads the program there |
| `command` | A PowerShell command that does it, with `{path}` in it |
| `none` | Why nothing is needed, for a file that something else names |

A file that an argument in `wrapper` names needs no entry. A test fails when a record has a file that nothing leads to.

### `xdg.folderCheck`

The same program can come from several sources, and some builds ignore the variable DotForge sets: a portable build always uses its own folder, and one of Git's Unix programs can't read a Windows path. `folderCheck` lets setup ask the program itself:

```json
"xdg": {
  "method": "env",
  "vars": { "GNUPGHOME": "${XDG_CONFIG_HOME}/gnupg" },
  "folderCheck": { "variable": "GNUPGHOME", "args": ["--version"], "match": "^Home: (?<folder>.+)$" }
}
```

- `variable` is the `xdg.vars` variable to test. The program gets it with a folder that doesn't exist, so your own folders are never named.
- `args` must only print something: pick a command that never creates or changes a file.
- `match` is a regular expression whose group `folder` holds the folder the program reports.
- `notBeside` (optional) lists files that only lie beside a copy that can't use a Windows folder, such as `msys-2.0.dll`. `Get-DFToolStatus` goes by it, because it never starts a program.

If the program reports the folder it was given, the tool is set up as usual. If it reports another Windows folder, DotForge leaves the files there and sets nothing. A copy that reports no Windows folder doesn't count as installed. With no answer at all, setup stops and says why. Only `Install-DFTool` asks; a load never does.

### `banner`

Adds lines to the [startup banner](configuration.md#startup-banner): `"banner": { "script": "<tool>.banner.ps1", "body": true, "fills": ["publicip"] }`.

1. `script` is a file next to the record. DotForge dot-sources it and it outputs one object with script blocks: `Style` (optional: `@{ KeyColor; OutputColor; Separator }`), `Work` (background jobs: `@{ Name; ScriptBlock; ArgumentList }`, run in a runspace with only their arguments) and `Complete` (`param($Results, $Context)`: returns `@{ Body = lines or $null; Fills = @{ <name> = items } }`, where an item is `@{ Key; Value; Alert }`).
2. `body: true` makes the part's `Body` the banner (fastfetch does this); a `fills` name fills the body's `@DF:<name>@` placeholder lines.
3. `Complete` gets only the jobs that finished in time. DotForge caches fills and uses the last known values when a job is late. See `Tools/fastfetch.banner.ps1` and `Tools/smartmontools.banner.ps1`.

### `picker`

An object describes one picker; a list of objects (`"picker": [ { … }, { … } ]`) gives the tool several, as docker's `fdc` and `fdi`. A picker that needs more than these fields lives in the companion `.ps1`, calls `Invoke-DFPicker`, and the record says `"picker": "custom"`.

| Field | Meaning |
| --- | --- |
| `function`, `alias` | Name of the generated function, and its short alias. |
| `list` | Command whose output lines fill the picker. |
| `list_accepts_path` | `true` adds a `-Path` parameter appended to `list`. |
| `preview`, `preview_window` | fzf preview command (`{}` is the item; runs in `cmd.exe`) and its layout. |
| `ansi` | `true` when `list` prints colors. |
| `header` | Text above the list; say what Enter does. |
| `parse` | Optional PowerShell turning the chosen line into a value. |
| `action` | `output` to return the value, or a command with `{}` for the value (`"Set-Location {}"`). |

Check every alias against `Get-Alias` and `Get-Command` before you ship it; see the [builtin safety policy](../builtin-safety-policy.md).

## Package managers

A tool whose record has `installs` is a package manager: `Install-DFTool` uses it for every tool with a package in its source. Core code never names a manager, so adding one is only a JSON file.

```json
"installs": {
  "from": "scoop",
  "install": ["scoop", "install", "{id}"],
  "batch": true,
  "feeds": {
    "list": ["scoop", "bucket", "list"],
    "add":  ["scoop", "bucket", "add", "{name}", "{url}"],
    "id":   "{feed}/{id}"
  }
}
```

| Field | What it means |
| --- | --- |
| `from` | The source it installs from: its own name for a system manager (`scoop`), or a registry several managers share (`npm` for npm, pnpm and bun). Which of those does the work is a role (`js-package-manager`): the user's `Defaults` choice, else the highest priority. |
| `install` | The install command as an argv. `{id}` is the package id; with `batch`, it expands to every id in the batch. |
| `function` / `args` | Instead of `install`, a PowerShell command and its parameters (`Install-PSResource` with `Name = "{id}"`). A `true` argument is a switch. |
| `update` / `remove` | How to update or remove a package: an argv like `install`, or `{ "function": ..., "args": { ... } }`. Without one, DotForge says it can't update or remove through this manager. |
| `list` / `outdated` | Names of functions in `Tools/<manager>.manage.ps1` that report what the manager has installed and what has an update. |
| `batch` | It can install several ids in one call. |
| `restartCode` | The exit code that means it worked, but Windows has to restart to finish (3010 for DISM). |
| `exitCodes` | What some exit codes mean, `{ "87": "this version of Windows doesn't have that feature" }`, for a manager whose output doesn't say it well. |
| `retry` | A second way to update or remove a package when the first can't find it: `{ "exitCode": ..., "update": [argv], "remove": [argv] }`. DotForge runs it only after a failure with that exit code. winget needs it for some packages, which it can't find by their own id. |
| `elevate` | It needs administrator rights (choco). Unless the shell is elevated, DotForge runs it through the `elevator` role's tool (gsudo) when one is installed or being installed in the same run, else through Windows' `sudo` when it is on in inline mode, else in a separate administrator window (which reports only an exit code). With no one to answer an admin prompt, it uses the tool's next source. |
| `reactivate` | Re-run this manager's companion after it installs something, so a new runtime reaches `PATH` in the same shell (fnm, mise). |
| `foundAfterLoad` | What it installs is found only after this manager has loaded, because it puts the folder on `PATH` itself (cargo, fnm, npm). DotForge then records that each program it installs needs this manager, and loads the two together. Leave it out when the programs land in a folder that is always on `PATH` (scoop, winget, uv). |
| `putsIn` | Required with `foundAfterLoad`: the folders this manager puts programs in, such as `["${CARGO_HOME}/bin"]`. When someone adopts a program that is already in one of them, and its record has a package from this manager, DotForge records the same need as if it had installed the program. Start each with a variable: one from any tool's `xdg.vars`, `${HOME}`, `${APPDATA}`, `${LOCALAPPDATA}`, `${XDG_DATA_HOME}`, or `${EXECUTABLE_DIR}` for the folder of the manager itself (npm).<br>A manager that gives each package a folder of its own puts `{id}` in it: `["${SCOOP}/apps/{id}"]`, or `{id}_*` when more follows the name (winget). Without `foundAfterLoad` that changes nothing in a shell. `Remove-DFTool` uses it to tell which installation a package is, and that a program belongs to another package. Any environment variable can start these, and `${DOCUMENTS}` is the user's Documents folder. |
| `offPath` | This manager can put programs in a folder that isn't on `PATH`, even after it has loaded (pip with `--user`). While it's on the PC, `Get-DFToolStatus` shows `?` for a tool it could have installed and that isn't found. |
| `launchers` | What this manager puts on `PATH` only starts the program, and DotForge can't follow it there (Chocolatey, npm, uv). DotForge then doesn't record where the program is. Leave it out for launchers it can follow: scoop's, and links such as winget's. |
| `feeds` | How to list and add third-party feeds (buckets, marketplaces) and how a feed-qualified id is written. |

A manager that installs from more than one source gives `installs` as a list of blocks, one per `from`. uv installs PyPI tools (`uv tool install`) and Python itself (`uv python install --default`).

A tool with no `packages` that `requires` another tool is installed by installing that tool: npm comes with node, and pip comes with python.

A package can carry more than its id. `options` are extra arguments for this one package, added to the install command, `note` is a line shown with it in the plan, and `unless` rules the package out while a file is on the PC (`{ "path", "reason" }`, or a list of them; the path may use `%ProgramFiles%` and the like). When someone names a source that is ruled out, DotForge stops with the reason. `onlyNamed` keeps a package out unless someone names its source (`-Via` or `InstallVia`), for a preview or a test version:

```json
"winget": { "id": "Microsoft.OpenSSH.Preview", "onlyNamed": true, "options": ["--custom", "ADDLOCAL=Client"], "note": "the client only" }
```

Two packages can hold one program. Name the others in `overlaps` (gnupg: `"winget": { "id": "GnuPG.Gpg4win", "overlaps": ["GnuPG.GnuPG"] }`). While the manager lists more than one of them, `Remove-DFTool` uninstalls none, because nobody can say what that does to the program.

Two tools can come from one package: both list the same id for that source. The one whose install brings the other along says so with `with` (sshd: `"with": ["openssh"]`), so asking for both installs the package once. `Remove-DFTool` and `Sync-DFTool` never remove such a package while you use its other tool.

### `Tools/<manager>.manage.ps1`

Add this companion when a manager supports `list` or `outdated`. It defines the functions named by those fields. Each function accepts `-Manager` and returns objects with `Id`, `Installed`, and `Available`. `Id` must exactly match the value that the manager's `packages` source writes. Use an empty `Available` value for `list`. **A list that can't be read must throw.** Return nothing only when the manager answered and has nothing: DotForge decides from it whether a program is yours and whether it's gone.

Run the manager only through `Invoke-DFManagerCommand`. Never throw when its output cannot be parsed. Return no rows for output that you cannot parse. DotForge loads these companions on demand, not at startup. Test each parser against recorded manager output in `tests/fixtures/managers/<manager>/`.

## Companion scripts

When JSON isn't enough, add `Tools/<name>.ps1`. `Register-DFTool` dot-sources it after applying the record:

- `$DFCurrentTool` holds the parsed record; read your `settings` from it.
- `$PSScriptRoot` is the `Tools\` folder, for bundled files in `Tools/<name>/`.
- Define user-facing functions as `function global:Name` (or `Set-Item function:global:Name`) and aliases with `-Scope Global`, or they vanish when registration returns.
- Give every global function complete comment-based help (`.SYNOPSIS`, `.DESCRIPTION`, `.PARAMETER` for each parameter, `.EXAMPLE`, `.OUTPUTS`). `tests/Docs.Help.Tests.ps1` enforces it.
- Declare your theme in the record's `theme` block. If your companion applies it in code (a theme file
  it converts, an API call), read the resolved theme with `Get-DFToolTheme -Tool $DFCurrentTool`
  (`.Native` is the tool's own name, `.Value` the file or name to use) and set `theme.command`.
- Anything that depends on another tool's undocumented behavior must fail quietly and be listed in [docs/external-dependencies.md](../external-dependencies.md).

### Themes and wrappers

Most tools need no theme code. bat takes its theme from a variable:

```json
"theme": {
  "key": "BatTheme",
  "default": "catppuccin-mocha",
  "map": { "catppuccin-mocha": "Catppuccin Mocha" },
  "env": { "BAT_THEME": "{theme}" }
}
```

glow takes it as an argument, from a style file it ships in `Tools/glow/` or a name it knows:

```json
"theme": {
  "key": "GlowTheme",
  "default": "catppuccin-mocha",
  "files": "glow",
  "valid": ["auto", "dark", "light", "dracula", "pink", "notty", "ascii", "tokyo-night"],
  "fallback": "auto"
},
"wrapper": { "args": ["-s", "{theme}"] }
```

The theme comes from the per-tool key (`BatTheme`), then the shared `Theme`, then `default`. An
explicit per-tool key, or `Set-DFToolTheme <tool> <theme>`, overrides a variable set outside DotForge.

### Starting without DotForge

Some tools work only because a companion script starts something in each shell: a prompt, a hook, a completer. When the user releases such a tool, DotForge gives them the line for their own profile. Declare it as `start`, at the top level, or in the role block when the script starts it only for the role's winner:

<!-- fragment -->

```json
"roles": { "navigation": { "start": "zoxide init --hook pwd --cmd cd powershell | Out-String | Invoke-Expression" } }
```

When the line depends on a file, give a list. The first entry whose `ifFile` exists counts, and `{file}` is that file, in quotes. `ifFile` starts with an `${XDG_…_HOME}` token, and its last part may be a pattern:

<!-- fragment -->

```json
"start": [
  { "ifFile": "${XDG_CONFIG_HOME}/oh-my-posh/*.omp.*", "line": "oh-my-posh init pwsh --config {file} | Out-String | Invoke-Expression" },
  { "line": "oh-my-posh init pwsh | Out-String | Invoke-Expression" }
]
```

Write what the program's own documentation says, and try the line in a PowerShell without DotForge. Steps are separated by `; `. Leave `start` out when the program works without it.

## Joining a role

A role is a job several tools can do, such as `prompt` or `pager`. The roles and what each one reserves are defined in `data/roles.json`; `Get-DFRole` lists them. A tool joins in its own record:

```json
"roles": {
  "pager": {
    "priority": 20,
    "env": { "PAGER": "moor" }
  }
}
```

- `priority` decides the winner when the user hasn't chosen one in `$DFConfig.Defaults`; higher wins.
- `env` and `aliases` in the role block are applied **only when your tool wins** the role. A role's reserved variables and aliases may appear only here, never in the top-level `env`/`aliases`.
- For behavior that needs code, define a plain function with the role's hook name in your companion: `Initialize-DFRolePrompt` for `prompt`, `Initialize-DFRoleProjectEnv` for `project-env`, and so on. DotForge calls it with `-Tool` and `-Role`, only when your tool wins, right after running the companion. Never make it `global:`, and don't set a role's reserved variables in it.
- Code a role reserves (for example `Invoke-Expression` for prompt engines) may run only inside that hook.
- In a role block's `env`, `${DF_TOOL_EXE}` becomes the full path of your tool's executable (forward slashes, quoted if it has a space), skipping `executableExclude` locations; with no other copy, it's the bare name. less uses it so `PAGER` names the native build.
- A *category* role (such as `grep`) takes an empty block: `"grep": {}`.
- A `multiplexer` block's `sessions` says how your program handles sessions, for `mux`, `muxl`, `fmux` and `muxk`. `list` (arguments)
  prints them, and `match` (a regular expression with a group `name`, and optionally `windows`, `attached` and `stopped`) reads that;
  `none` matches the error it gives when there are none. `open`, `stop` and optionally `forget` (delete a stopped one) take `{name}`.
  `create` and `switch` move between sessions from inside one. `inside` maps a variable the program sets in its panes to a regular
  expression, and `leave` says which keys leave a session. See `Tools/psmux.json`.
- A role block can also say what your tool offers Alt+C (`directory-jump`). In a `navigation` block, `directories` is a command that prints ranked folders, one per line, and `enter` is the command that moves the shell to one; `directoriesScored: true` says each line is `<score> <path>` (zoxide: `["zoxide", "query", "--list", "--score"]`, scored, and `"cd"`). In a `file-search` block, `directoryScan` lists folders exactly `{depth}` levels down (fd: `["fd", "--type", "d", "--exact-depth", "{depth}"]`). DotForge reads them from the tools in the session (`Get-DFRoleDeclaration`), so a new tool joins without core changes.

Some roles define their aliases and pickers themselves, in words: `listing` defines
`ls`, `ll`, `la`, `tree` and the `ff` picker. Join one by mapping each of its words to
your tool's flags in a `flags` block; `[]` means your tool does that by default:

```json
"roles": { "listing": { "priority": 5, "flags": {
  "color": ["--color=auto"], "color-always": ["--color=always"],
  "icons": ["--icon=auto"], "icons-always": ["--icon=always"],
  "dirs-first": ["--group-directories-first"], "literal": ["--literal"],
  "long": ["--long"], "all": ["--all"], "git": ["--git"],
  "tree": ["--tree"], "one-per-line": ["-1"]
} } }
```

`data/roles.json` lists each role's words and what they mean. With `flags`, don't write
the role's aliases yourself: they're ignored. If your tool lacks a word, the aliases
that use it are built without it, and `Get-DFToolStatus <tool>` says which. A record
without `flags` (written before the role had words) keeps its own aliases.

A role's words can also build variables: `pager` builds `PAGER` and `BAT_PAGER` as your
executable followed by your flags for its words, so don't set those in your block's
`env`. A flag can be a group passed only while a file exists (`ifFile`, which `{file}`
names in `args`) or doesn't (`unlessFile`); paths may use `{theme}`, `${XDG_*}` and
`{settings.<name>}`. ov's theme word:

```json
"theme": [ { "ifFile": "{theme}/config.yaml", "unlessFile": "${XDG_CONFIG_HOME}/ov/config.yaml", "args": ["--config", "{file}"] } ]
```

A role can also name a `fallback` for when no requested tool fills it; `pager` falls back
to `more`.

The key-binding roles, `history-search` (Ctrl+R) and `path-insert` (Ctrl+T), bind only through
`Set-DFRoleKeyHandler -Role -Chord -Tool -Bind { … }` from the hook; it keeps a binding the user made
themselves. An engine that takes fzf's options and ships no PowerShell bindings calls
`Register-DFFuzzyKeyHandler -Engine <exe> -Key History|Path -Tool $Tool.name` instead (fzf, skim).

starship's companion is a complete example:

<!-- fragment -->

```powershell
function Initialize-DFRolePrompt {
    param([PSCustomObject]$Tool, [string]$Role)
    Invoke-Expression (Get-DFCachedCommandOutput -Name 'starship-init' -Executable 'starship' -Generate {
        starship init powershell --print-full-init | Out-String
    })
}
```

`tests/Roles.Contract.Tests.ps1` checks every rule above for every tool.

## One-time setup

Setting a tool up happens once per machine, when it's installed (`Install-DFTool`) or adopted (`Initialize-DFTool`). A load never does it: it applies tools that are set up, and leaves the others alone. A tool with nothing to set up (no `xdg.dirs`, `setup`, `desktop`, `verify` or `native` paths, and no setup script) loads wherever it is installed. So a companion must never create files, except caches: declare them here. It has two parts, either or both.

**Deploying a file that stays DotForge's.** A theme or a completion spec that nobody needs to edit goes in `setup.deploy`, not `setup.seed`. The destination starts with an `${XDG_…_HOME}` token, or with `${EXECUTABLE_DIR}` for a file that belongs beside the program (a scoop shim or link is followed to the real one). A folder as the source stands for every file in it. DotForge notes each copy with its hash, its dates and who made it. It updates only a file it made itself that is still as it left it. One that the user edited or replaced, or that was there already, stays, also when it's the same; the plan then says that there is a newer version and how to take it. When the files are named after something else, say what they are with `"deployText": "Tab completions for {name}"`: the plan shows that, with the file names in place of `{name}`.

**When a setting of the user's uses it.** Releasing a tool removes a file or a git setting that DotForge made. If the user may have pointed a setting of their own at it, name that place in `setup.usedBy`, and DotForge leaves the file while the setting uses it:

<!-- fragment -->

```json
"setup": { "usedBy": [{ "file": "${EXECUTABLE_DIR}/btop.conf", "match": "{name}" }] }
```

Each entry has a `file` (starting with an `${XDG_…_HOME}` token or `${EXECUTABLE_DIR}`) or a `git` setting. `match` is a text, or a list of texts, that means it's used; `{name}` is the deployed file's name without its extension. Without `match`, any value counts. When DotForge can't read the place, it leaves the file too, and says why.

**Seeding a default config file.** Ship the file under `Tools/<name>/` and declare it in `setup.seed`, keyed by its destination:

```json
"setup": { "seed": { "${XDG_CONFIG_HOME}/fastfetch/config.jsonc": "fastfetch/config.jsonc" } }
```

A source may use `{theme}`, the tool's theme this session. With `theme.files` that's the theme's own file or folder, so a tool can seed a themed config: `"${XDG_CONFIG_HOME}/peco/config.json": "{theme}"` or `"…/config.toml": "{theme}/config.toml"`.

A file that already exists is kept. Because seeding is part of setup, a file the user deletes on purpose isn't recreated.

**A git setting.** When git has to know about the tool, declare the setting in `setup.gitConfig`. `${EXECUTABLE}` is the program's full path, and `same` lists git's other names for the setting:

<!-- fragment -->

```json
"setup": { "gitConfig": { "gpg.program": { "value": "${EXECUTABLE}", "same": ["gpg.openpgp.program"] } } }
```

It's written to the user's global git config once, only when git has no value in any of its settings files. A line the user removes stays removed. When an update moves the program, DotForge corrects the value if it's still the one it wrote.

**Git settings that follow a choice.** A tool in the `commit-signing` role declares the settings in its role block instead. They're written only when `Defaults` names the tool, old values are recorded, and they go back when it no longer does:

<!-- fragment -->

```json
"roles": { "commit-signing": {
  "optIn": true,
  "gitConfig": {
    "gpg.format": "ssh",
    "user.signingkey": "${KEY}",
    "gpg.ssh.program": ["%SystemRoot%/System32/OpenSSH/ssh-keygen.exe"]
  },
  "key": { "is": "the path of a public SSH key", "required": true, "file": "^ssh-", "text": "^key::" },
  "notes": ["add the public key to GitHub as a signing key"]
} }
```

- A `gitConfig` value is a text, a list of programs (the first that exists is used; with none, git uses its own), or `{ "value", "default": true }` for what git does anyway, which is written only when git has something else.
- `${KEY}` is the user's `SigningKey`. `key.is` says what kind it must be, `file` is what a key file starts with, and `text` is what a key given as text starts with. `args` is a command of the tool that fails when it doesn't have the key. With `required`, setup stops without one.
- `notes` are shown with the plan.

**A Windows service.** `setup.service` starts a service the tool brings, now and with Windows. `text` says in the plan what that means for the user. It happens only when the same run installs the tool; a service that was there already isn't changed:

<!-- fragment -->

```json
"setup": { "service": { "name": "sshd", "text": "starts the SSH server, now and each time Windows starts" } }
```

**A setup script.** For a persistent change the user may later undo, such as a line in their global git config, add `Tools/<name>.setup.ps1`. It runs after the seeds:

- It must call `Complete-DFToolSetup -Name <name>` as its last line, and only after its work succeeded. If it can't do its work, it throws with a message that says why and what to do. The whole setup is then undone. Don't leave a note instead: a tool is set up completely or not at all.
- Call `Protect-DFSetupPath -Path <file or folder>` before creating or changing anything, so it can be put back when this script or a later step fails. A test requires it for shipped tools.
- **Say whether the script made the thing, or found it there.** Pass each change to `Complete-DFToolSetup` in `-Actions`: `@{ type = 'gitConfigInclude'; path = $path; made = $added }` for a line in the git config, `@{ type = 'seedConfig'; path = $path; created = $created }` for a config file. What was there already is the user's, and DotForge never removes it. So look before you write, and keep the answer. When setup runs again, the first answer stays.
- Once recorded in `$XDG_STATE_HOME\dotforge\tools.json`, it never runs again, so a user's edit or removal sticks.
- Print what you changed and how to undo it.
- Say what it changes in the record, one short text per change, so it can be shown to the user before it runs: `"setup": { "changes": ["adds an include.path line to your global git config, if it isn't there"] }`. Use `[]` for a script that changes nothing. A test requires it for shipped tools. What it changes only when DotForge installs the tool in the same run goes in `installChanges`, written the same way: coreutils turns off commands in a copy DotForge installed, and leaves yours as it is.
- **Leave the shell alone:** no global functions, aliases or variables, no key bindings, no modules loaded for the whole shell. Setting a tool up doesn't load it, and DotForge puts only `PATH` and the environment variables back. What the shell needs goes in `Tools/<name>.ps1`, which runs when the tool loads. A test checks it for shipped tools.
- **It may use what is on the PC and start the tool itself. Whatever it downloads is declared** in `setup.downloads`: what it is, and the file or folder that makes the download unnecessary, in one of the tool's own `xdg.vars` folders. The script asks before it downloads, and leaves what is there as it is:

  <!-- fragment -->

  ```json
  "setup": { "changes": [], "downloads": { "what": "television's channels", "unless": "${TELEVISION_CONFIG}/cable" } }
  ```

  <!-- fragment -->

  ```powershell
  if (Request-DFSetupDownload -Tool $DFCurrentTool) {
      # Protect-DFSetupPath, then the download
  }
  Complete-DFToolSetup -Name television
  ```

  The plan shows the download only when it's needed. `Initialize-DFTool` may not download anything: it names `Install-DFTool` instead, and if a script gets that far, `Request-DFSetupDownload` stops it and the setup is undone. `tests/SetupScripts.Contract.Tests.ps1` lists every program a shipped script starts, with "here" or "downloads": a new one has to be added there.
- Without a script, DotForge records the seeds itself.
- Users can opt out of the whole setup step with `SkipSetup = @('<name>')` in their `Start-DFSession` config.
- `Install-DFTool <name> -Redo` runs setup again: a deleted seed comes back, an edited one is kept.

**Setup notes.** When the user has to do something DotForge can't, say so with a note rather than printing from the script. Declare it in `setup.notes`, optionally with `ifFile`/`unlessFile` (read like a role flag group's). Conditions are checked *before* the seeds are copied, so `ifFile` on a seed's own destination means "the user already had one" (television's note about `ui.theme`). A setup script adds one with `Add-DFToolSetupNote -Name <name> -Text '…'` before `Complete-DFToolSetup`. Notes are printed once, at the end of the load, and stay in `Get-DFToolStatus <name>`.

## Check your work

From the repository root:

<!-- fragment -->

```powershell
Invoke-Pester tests/ -Output Detailed
./build/Build-DFReferenceDocs.ps1
./build/Build-DFToolRegistry.ps1
```

`Build-DFToolRegistry.ps1` stores your validated record in `data/tool-registry.json`, so loading it at startup skips the checks. Until you run it, your tool still loads the slower way, from its JSON.

1. Watch for warnings when DotForge loads your tool.
   - The tool database skips a record, with a warning naming the problem, when:
     - `name` or `executable` is missing;
     - `type` or `xdg.method` has an unknown value;
     - a field has the wrong shape. For example, an object `picker` without `function` and `list`, `"false"` in quotes where `true`/`false` belongs, or an `aliases` entry without a `command`;
     - a picker's `action` or `parse` isn't valid PowerShell.
   - A field name that looks like a misspelling of a known one (`dependson`, `themMap`, `preview_windows`) gets a "did you mean" warning, but the tool still loads. Other extra fields are allowed.
   - The tests check every shipped tool against these rules, and check companion help (`tests/Docs.Help.Tests.ps1`). Add a `tests/<name>.Tests.ps1` for any companion logic. Checking new aliases against `Get-Alias` and `Get-Command` is up to you.
2. The reference generator adds your tool to [the tool records](../reference.md#tool-records); commit the regenerated `docs/reference.md`.
3. Add your tool to the tables in [Tools](tools.md), and a note there if it behaves unusually.

## Troubleshooting

| Symptom | Cause | Fix |
| --- | --- | --- |
| The tool isn't configured | `executable` isn't on `PATH` (or the module isn't installed) | Run `Register-DFTool -Name <tool> -Verbose` to see why it was skipped. |
| `Unknown tool '<name>'` | the record was skipped as invalid, or you used a different name than its `name` field | Look for a `schema errors` warning; tools are looked up by `name`, not file name. |
| An edit to a record in `Tools\` has no effect | the tool database is read once per session | `Import-Module ./DotForge.psd1 -Force`, or a new shell. |
| A companion's function disappears after registration | defined without `global:` | Use `function global:Name`. |
| `circular dependency detected in tool after/requires` | two tools depend on each other | Remove one direction; DotForge falls back to an unordered registration. |
| An `xdg.vars` value isn't applied | the variable was already set | Expected: user values win. Clear it to test. |

More on the [troubleshooting page](troubleshooting.md).
