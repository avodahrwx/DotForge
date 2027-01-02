# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What This Project Is

DotForge is a PowerShell 7+ module that configures CLI tools (XDG paths, fzf pickers, aliases) from a JSON tool database.

PowerShell 7+ module that configures CLI tools (XDG paths, fzf pickers,
aliases) from a JSON tool database. Extracted and generalized from a real-world
PowerShell profile.

## Core Invariant: Plugin Architecture

**Adding or updating a tool never modifies core logic.** Each tool is a plugin
(`Tools/<tool>.json` + optional `Tools/<tool>.ps1`); a new core feature is an
optional declarative extension point the core reads when present and no-ops when
absent. Cross-tool queries resolve from the loaded tool DB or a build-time
generated index — never runtime reflection, and never a `switch ($tool.name)` in
core code. Startup speed is a first-class constraint; per-tool declarations are
free (JSON already loaded) and aggregation is paid once at build time. Full
statement, rules, and the realistic boundary (the psd1 manifest): **`docs/plugin-architecture.md`** —
read it before designing any new core feature or a central tool-keyed data file.

## Core Invariant: Builtin Safety

**Never overwrite a builtin PowerShell command or alias without explicit,
documented reasoning.** Check every new alias (general-helper or per-tool) against
`Get-Alias`/`Get-Command` before shipping it. Full statement and the `copy`→`yank`
incident that prompted it: **`docs/builtin-safety-policy.md`** — read it before
adding any new alias.

## Core Invariant: Design Around User Intent

**Users say what they want their environment to contain and how it should behave. DotForge works out the
operations, and keeps whatever state it needs for them.** Agreed on 2027-01-01, for every command name,
parameter, setting, preview, warning, status message and page of documentation.

- **Ordinary work never requires knowing** the machine record, its marks (`requestedBy`), ownership,
  dependency bookkeeping, state changes or any other implementation detail. Don't add a switch whose meaning
  depends on one.
- **The same intent gives the same behavior, whatever the input method:** typed names, `-Name`, a pipeline
  or a group. Only names are taken from a piped object; its other properties may be old.
- **Messages say what the user will notice and what they can do next,** with the simplest command that does
  it. Not "initialized but not marked as manual", but "btop was adopted. To load it in every shell, add it to
  Tools".
- **Judge an interface by asking:** what does the user want to accomplish, and what is the simplest way for
  them to say that?

## Structure

```
DotForge/
├── Public/          # The startup core's exported commands (+ DFAliases.ps1: every alias)
├── Private/         # The core's internal functions
├── Shared/          # Stateless helpers the core and the on-demand modules both load
├── Setup/           # Setting a tool up; dot-sourced by Install-DFTool when it runs, never at load
├── Bundle/          # Generated: the startup core as one file (build/Build-DFCoreBundle.ps1)
├── Modules/         # On-demand modules, auto-loaded on first use of one of their commands
│   ├── DotForge.Catalog/   # trifle: package catalogs, identity, categories (Private/, Public/)
│   └── DotForge.Helpers/   # general helpers: help, navigation, files, env, clipboard
├── Tools/           # Per-tool JSON + optional .ps1
├── docs/            # Specs and implementation plans
├── examples/        # Profile usage examples
└── tests/           # Pester 6 tests
```

## Conventions

- **All public functions** use the `DF` prefix: `Add-DFToPath`, `Invoke-DFPicker`, etc.
- **Private helpers** also use `DF` prefix but live in `Private/` and are not exported.
- **Tool JSON files** are named `<toolname>.json` (lowercase, no spaces).
- **Optional `.ps1` companions** share the same basename as the JSON file.
- **No `$ErrorActionPreference = 'Stop'`** in any module file — inherited from caller.
- **All directory creation** goes through `New-DFDirectory`, never raw `New-Item`.
- **All PATH additions** go through `Add-DFToPath`, never raw `$Env:Path +=`.
- **Paths are canonical.** Every path DotForge stores, compares, emits, or accepts as input goes
  through `ConvertTo-DFPath` (`Shared/ConvertTo-DFPath.ps1`): absolute, native separator, no `.`/`..`,
  no trailing separator. Write `$HOME` in module code — never `~`; a user-supplied `~` path is
  expanded by `ConvertTo-DFPath`. A relative path is returned unchanged with a warning, never bound to
  CWD. New path boundaries must route through it.
- **PowerShell regex on help output**: use `-creplace` (not `-replace`) for case-sensitive matching; use `\r?$` instead of `$` since `Get-Help | Out-String` produces CRLF on Windows.
- **A tool's folder comes from `Get-DFToolLocation -Name <tool> -Key <variable>`** (`Private/Get-DFToolLocation.ps1`): the variable, else the folder in the machine record, else the XDG default. A tool script never reads its `xdg.vars` variable itself: it's unset when DotForge links to existing data. `tests/DFSetupRecord.Tests.ps1` enforces it.
- **What a load needs is written at setup** (`Setup/DFSetupRecord.ps1`): `state`, `locations`, `requestedBy`, `source` and `needs` (only when DotForge installed the program) and `seen` (the program's path, date and size, and which of DotForge's pieces were missing, at the last check: `Get-DFUpdateDamage` in `Private/DFToolPiece.ps1` tells an update's damage from the user's own change by it). The file's `setupVersion` is `Get-DFSetupVersion`, a hash of all setup steps made by `build/Build-DFToolRegistry.ps1`; rebuild the registry after changing a deployed file or adding a setup script too.
- **XDG folders come from `Get-DFXdgPath`** (`Shared/ConvertTo-DFPath.ps1`): the `XDG_*_HOME` variable if set, else the XDG default under `$HOME`. Never read `$Env:XDG_*` directly or treat an unset one as "disabled". A `function:global:` closure (sidecar wrappers) reaches it, or any private helper, through a captured scriptblock: `$_xdgPath = ${function:Get-DFXdgPath}`, then `& $_xdgPath Cache`.
- **Settings come from `Start-DFSession -Config` and are read only through `Get-DFConfig -Key -Default`** (`Private/DFSessionConfig.ps1`). Nothing reads a global `$DFConfig`; a test enforces it. Read list settings with `@(Get-DFConfig Tools)`. **A new config key must be added to `$script:DFConfigKeys`** in the same file (a test fails otherwise), so unknown keys can warn.
- **Tool records are normalized at load** (`ConvertTo-DFToolRecord` in `Shared/Import-DFToolDb.ps1`): every known field exists, so read `$tool.type`, `$tool.aliases`, … directly. Only the free-form `settings` object needs defensive reads.
- **New public functions** go in the `FunctionsToExport` of the module whose `Public/` holds them (`DotForge.psd1`, or `Modules/DotForge.{Catalog,Helpers}/*.psd1`). **Every alias** is defined in `Public/DFAliases.ps1` (or next to a core function) and listed in `DotForge.psd1`'s `AliasesToExport` — never in an on-demand module, because an alias of a not-yet-loaded module loses to a program of the same name on PATH. `tests/ModuleSplit.Tests.ps1` checks both.
- **Readability rules** (adopted 2026-10-10):
  - A variable that lives across more than ~10 lines gets a full name (`$tool`, `$winner`), not `$t`/`$w`.
  - A function returns a result object; it doesn't fill hashtables or `[ref]` parameters its caller passes in.
  - A function past ~60 lines is split into named steps, so the top function reads as a list of them.
  - One home per rule: never re-implement logic another function already owns (e.g. `+group` expansion); call it.
- **Startup core vs on-demand code** (`docs/superpowers/specs/2026-10-10-module-split-design.md`): code a shell needs while it starts stays in the core; code only an explicit command needs goes in an on-demand module. A helper both need goes in `Shared/` and must hold no session state (on-demand modules get their own copy); they read session settings through the public `Get-DFConfig`. Paths from an on-demand module's file to repo-root files go up three levels (`Modules/<module>/<folder>`).

## Working Agreement

- **Standing permissions.** After a green full run (`build/Test-DFFull.ps1`), fast-forward the work
  into `main` and push it without asking. **Ask first** for: tags, releases and Gallery publishes, deleting
  branches or worktrees you didn't create, force-pushes, rewriting history, and anything touching the
  user's real profile, git config or installed tools.
- **The user's shell runs an installed DotForge, never this checkout.** Never link the checkout into a
  module folder (junction, symlink) or add it to `PSModulePath`. To try work in a real shell, publish a dev
  build to the local gallery: `./build/Publish-DFLocal.ps1` (version `<next patch>-dev<timestamp>`, built from
  the working tree: uncommitted edits and new files, never gitignored ones). `Start-DFSession` prints a
  one-line notice when it runs a dev build, so a private test build is never mistaken for a release. Publishing there needs no permission; installing it changes
  the user's shell, so the user runs `./build/Publish-DFLocal.ps1 -Install` (or asks you to). Gallery releases
  still follow Releasing below. `LocalGallery` is `~\repos\Local_PSGallery`, registered for
  PSResourceGet; an old PowerShellGet 3.0 beta on this machine shadows PSResourceGet's command names, so
  scripts call them module-qualified (`Microsoft.PowerShell.PSResourceGet\Publish-PSResource`).
- **Use a worktree** (`../DotForge-<topic>`) for risky or parallel work.
- **Search tracked files only** (`rg`, `git ls-files`, `git grep`): they skip ignored folders. A recursive
  `Get-ChildItem`/`grep -r` from the repo root can wander into large ignored data. The package-universe
  pipeline keeps its data (a winget-pkgs clone) in `$XDG_CACHE_HOME/dotforge/package-universe/`, outside
  the checkout; never put it back in the repo.
- **`trifle` and the package-universe pipeline are frozen until after 1.0** (`TODO.md`, last section): no
  feature work there, only fixes for bugs that break something else.
- **The gate is `build/Test-DFFull.ps1`** (sentinel XDG folders, failed containers, exit 1 on any
  failure). During a change, run it with `-Path` on the test files that cover the code you touched; run
  it on the whole suite before merging.
- **Static analysis is informational for now**: `build/Invoke-DFLint.ps1` runs PSScriptAnalyzer
  (`PSScriptAnalyzerSettings.psd1`; `tests/` has its own). Don't add findings to code you write; fix a
  finding with the idiom `docs/STATIC-ANALYSIS-PLAN.md` names, suppress only with a justification.
- **Plans are split into tasks and contain no code.** The first task checks any assumption the design
  depends on. Where it's safe, try each finished piece for real (a list, a `-WhatIf`) before building on it.
- **Words with a particular meaning here are in `docs/glossary.md`.** Use them as defined, give the file to
  anyone working on a single task, and add a term when it has caused confusion.
- **The backlog is `TODO.md`**, open items only, each with an ID (`T-12`). Name the ID in the commit that
  resolves it (`Closes T-12`) and delete the item in that commit; new items take the next free ID noted
  at the top of the file. Don't leave `TODO`/`FIXME` comments in code: fix a small hack on the spot,
  or add a `TODO.md` item with its location.

## Architecture (3 layers)

Layer 1 — Core Primitives (Phase 1)
Add-DFToPath, New-DFDirectory, Invoke-DFPicker, Invoke-DFWithPager

Layer 2 — Tool Registry (Phase 2)
Import-DFToolDb, Get-DFTool, Find-DFTool, Register-DFTool

Layer 3 — Tool Operations (Phase 3)
Start-DFSession, Get-DFToolStatus, Get-DFToolGroup, Install-DFTool, Sync-DFTool

General Helpers (Phase 5+)
DFHelpers.\*.ps1 — pager, help/discovery, navigation, filesystem, process, environment, clipboard

## Testing

Load module for development:

```powershell
Import-Module ./DotForge.psd1 -Force
```

Pester 6 (verified with 6.2.0). Pester 5 is no longer supported or tested. Install the development modules (Pester, plus PSSQLite and powershell-yaml for the package-universe pipeline) at the versions pinned in `build/requirements.psd1` with `./build/Install-DFDevDependencies.ps1`; a new test or build dependency goes in that file, never in the manifest's `RequiredModules` (`tests/Requirements.Tests.ps1` checks it). Run all tests:

```powershell
pwsh -NoProfile -File build/Test-DFFull.ps1
```

**Load the module with the shared loader, never a hand-kept list.** A test's `BeforeAll` starts with
`. "$PSScriptRoot/TestSupport.ps1"` then `foreach ($f in Get-DFTestModuleFile) { . $f }`, which
dot-sources every source file (`Shared/`, the core's `Private/` and `Public/`, then each on-demand module's) in load order (so `Mock` works on private
functions without `-ModuleName`). Load a `Tools/*.ps1` companion explicitly after it.

**Isolate every XDG folder a test can write to.** Use `Set-DFTestXdg` in `BeforeEach` and
`Restore-DFTestXdg` in `AfterEach` (`tests/TestSupport.ps1`): all four `XDG_*_HOME` go under `$TestDrive`. An unset `XDG_*` variable means the real default
folder under `$HOME` (`Get-DFXdgPath`), not "disabled", so a test that registers a tool or calls a
cache/state writer must point the relevant `XDG_*_HOME` at `$TestDrive` and restore it afterwards.
Never unset one to test "no folder" behavior; that path writes to the developer's real folders.

**A load leaves a tool that isn't set up alone, in tests too.** `Register-DFTestTool` and `Start-DFTestSession` (`tests/TestSupport.ps1`) run the real setup step first; `Set-DFTestToolReady` runs only that, and throws when a setup fails. Use plain `Start-DFSession` to test what happens without setup.

**Set config with `Set-DFTestConfig`, and isolate session state with `Reset-DFTestSession`** (`tests/TestSupport.ps1`). `Set-DFTestConfig @{...}` sets the session config the module reads (`$null` clears it); never set a global `$DFConfig`. Session state (`Get-DFToolStatus`, the role winners, record caches) persists across tests in one file, and `Register-DFTool` folds it into each call, so every `Describe` that registers tools calls `Reset-DFTestSession` from its `BeforeEach`.

**Pester 6 syntax only.** Use `Should -Invoke`, never `Assert-MockCalled`: Pester 6 removed it, and
calling it makes PowerShell auto-import Windows PowerShell's bundled Pester 3.4.0, which then breaks
every `Mock`. Pester can only mock a command that exists, so stub a function a sidecar or an
uninstalled module defines (e.g. `function Set-PsFzfOption {}`) before mocking it. A mock
with only a `-ParameterFilter` does **not** fall through to the real command in Pester 6: unmatched calls
fail. Add a default mock, or prefer an assertion that needs no mock.

**A fake command behaves like the real one, including how it reports errors.** Check the real command's source or
documentation first. A fake that returned nothing for an empty module folder hid a false warning, because the real
command reports an error there.

**A stand-in never calls the command it replaces**, not even indirectly: it can call itself until PowerShell stops it,
and may do so only on another machine. Use .NET instead (`[IO.File]::Copy`).

**Remove test-defined globals with `Remove-DFTestGlobal`** (`tests/TestSupport.ps1`). `Remove-Item
function:global:<name>` (or `alias:global:`) silently does nothing, so a stub such as `function global:git {}`
leaks into every later test file in the run; an unqualified `Remove-Item function:<name>` removes the nearest
definition, which may be the test file's own dot-sourced copy. `tests/TestSupport.Tests.ps1` rejects the
qualified form. `Test-Path alias:global:<name>` is always false, even for an existing global alias: check
aliases with `Get-Alias -Name <name> -Scope Global`.

Run a single file:

```powershell
Invoke-Pester tests/Add-DFToPath.Tests.ps1 -Output Detailed
```

## Before Commiting

- Update the user docs with any changes: the relevant page in `docs/guide/` (README.md is a short landing page; keep it that way), and `.\examples`.
- **Regenerate the core bundle** after changing any file in `Shared/`, `Private/` or `Public/`: `./build/Build-DFCoreBundle.ps1` rewrites `Bundle/DotForge.Core.ps1` (the startup core as one file, ~0.3 s faster to load). The module uses it only when its source hash matches, so a forgotten rebuild costs speed, never correctness; `tests/CoreBundle.Tests.ps1` fails when it is stale. Set `$Env:DF_NO_BUNDLE = '1'` to load the separate files (errors then report real file and line numbers).
- **Regenerate the tool registry** after changing any `Tools/*.json`: `./build/Build-DFToolRegistry.ps1` rewrites `data/tool-registry.json` (each record validated and normalized, keyed by a hash of its JSON, so startup skips those checks; a record whose hash doesn't match is read the slow way). `tests/ToolRegistry.Tests.ps1` fails when it is stale.
- **Regenerate the reference**: `./build/Build-DFReferenceDocs.ps1` rewrites `docs/reference.md` from comment-based help and `Tools/*.json`. Never edit `docs/reference.md` by hand; `tests/Docs.Reference.Tests.ps1` fails when it is stale.
- **Every public function, and every global function a `Tools/*.ps1` companion defines, must have complete comment-based help**: `.SYNOPSIS`, `.DESCRIPTION`, `.PARAMETER` for each param, at least one `.EXAMPLE` (code, then a blank line, then prose), and `.OUTPUTS`. `tests/Docs.Help.Tests.ps1` enforces this. Run `Get-Help <FunctionName> -Full` to confirm `Get-Help` renders all sections correctly.
- **Doc code blocks run.** `tests/Docs.Examples.Tests.ps1` runs every ```` ```powershell ```` block in README.md, `examples/README.md` and `docs/guide/*.md` in a sandbox and compares a following ```` ```text ```` block with the real output. Mark blocks that need a person (`<!-- interactive -->`), the network (`<!-- network -->`, read-only lookups), or change the machine outside the sandbox — installs, elevation, scheduled tasks, global git config, clipboard (`<!-- system -->`). A block that runs real tools gets `<!-- requires: eza, lsd -->`: it runs only where they are installed (CI has none). **Never leave a state-changing block unmarked**: unmarked blocks are executed. Rules for markers and output wildcards are at the top of `build/DFDocExamples.ps1`.

## Releasing

Publishing to the PowerShell Gallery follows this exact sequence. **The release must be tagged before it is published** — a `PreToolUse` hook in `.claude/settings.json` blocks `Publish-PSResource`/`Publish-Module` (real publishes, not `-WhatIf`) whenever `git HEAD` is not sitting on an exact tag.

1. **Bump the version** in `DotForge.psd1` (`ModuleVersion`; keep/adjust `PrivateData.PSData.Prerelease`) and refresh `ReleaseNotes`. We follow SemVer; preview releases carry `Prerelease = 'preview'` (published as e.g. `0.3.0-preview`).
2. **Finalize `CHANGELOG.md`**: rename the `[Unreleased]` heading to `[<version>] - <YYYY-MM-DD>` and open a fresh empty `[Unreleased]` above it.
3. **Commit** the version bump + changelog (scope the commit to release files; leave unrelated working-tree changes out).
4. **Validate**: `Test-ModuleManifest ./DotForge.psd1` and a publish dry-run: `Publish-PSResource -Path . -Repository PSGallery -ApiKey DRYRUN -WhatIf`.
5. **Tag** the release commit: `git tag -a v<version> -m "DotForge <version>"` (tag format is `v` + the full prerelease string, e.g. `v0.3.0-preview`).
6. **Push** `main` and the tag: `git push origin main && git push origin v<version>`.
7. **GitHub Release**: `gh release create v<version> --title v<version> --prerelease --notes "<CHANGELOG section>"` (drop `--prerelease` for stable releases).
8. **Publish to PSGallery**: read the API key from the gitignored `.env` (`PSGALLERY_API_KEY=...`) — never hardcode or commit it. Publish from a clean export of the tag, never the working tree: the publish command packs everything under `-Path`, ignoring `.gitignore`, so local leftovers would ship (and a large ignored folder once made it hang for hours with no output). The exported folder's name must equal the module name, since the publish command looks for `<folder>.psd1`:
   ```bash
   rm -rf /tmp/DotForge && mkdir -p /tmp/DotForge
   git archive v<version> | tar -x -C /tmp/DotForge
   ```
   Then: `Publish-PSResource -Path /tmp/DotForge -Repository PSGallery -ApiKey $key`.
9. **Verify** via the Gallery API (the local `Find-PSResource` view normalizes away the prerelease suffix, so confirm against the source of truth): `Invoke-RestMethod "https://www.powershellgallery.com/api/v2/FindPackagesById()?id='DotForge'"` and check the new `Version` / `IsPrerelease`.

## Tool JSON Schema

Each `Tools/*.json` must have at minimum:

- `name` (string, required)
- `executable` (string, required)
- `packages` (optional): install ids keyed by **source** — a system manager (`scoop`, `winget`,
  `choco`, `windows` for Windows' optional features), a registry (`npm`, `crates`, `psgallery`) or a version manager (`fnm`, `mise`). A value is
  an id or `{ id, feed: { name, url } }` (a third-party scoop bucket; also `options`, `note`, `unless: { path, reason }` (or a list), a file that rules the package out, `onlyNamed`, used only with `-Via`/`InstallVia`, `with`, the tools it brings along, and `overlaps`, other packages of that source that hold the same program; two tools with one id share a package, `Private/DFSharedPackage.ps1`), or for the `script` source
  (a vendor's installer script, T-84: `Tools/script.manage.ps1`) `{ id: <https url>, installed, update,
  remove }`; DotForge runs only that URL and deletes only `remove` paths inside `$HOME`. Read values only through
  `Get-DFPackageRef`. `install.prefer` (optional) is the tool's own source preference; `install.avoid`
  (optional) maps a source that installs it badly to the reason, ranked last unless the user names it.
- `installs` (optional): makes the tool a package manager — `from` (its source), `install` (argv,
  `{id}`) or `function`/`args`, `update`/`remove` (argv or `{ function, args }`), `list`/`outdated` (function
  names in `Tools/<manager>.manage.ps1`), `batch`, `elevate`, `reactivate`, `foundAfterLoad` (what it installs is found only once it has loaded: cargo, npm, fnm), `putsIn` (with it: the folders it
  puts programs in, so one that is here already gets the same `needs`: `Setup/DFProgramManager.ps1`; with `{id}` in it, each package's own folder, by which an uninstall knows its installation), `offPath` (it may use a folder that isn't on `PATH`: pip), `launchers` (`true`: what it puts on `PATH` only starts the program and can't be followed, so no `program` is recorded), `feeds`, `restartCode`,
  `exitCodes` (code → what it means), `retry` (a second command when the first fails with its `exitCode`). A list of blocks when it
  installs from several sources (uv); records always normalize to a list, read one with
  `Get-DFInstallBlock -Manager -Source`. Core never names a manager.
- `xdg.method`: one of `default | env | wrapper | manual` (`wrapper`: the `wrapper` block builds it; seed a default config file with `setup.seed`, not an xdg method)
- `xdg.vars`: env vars to set when applying XDG config — values are `${XDG_*}` path templates only (expanded via `Expand-DFXdgPath`). Non-path values (flag strings, etc.) belong in `env` below, never in `xdg.vars`.
- `xdg.native`: the tool's own default locations for each relocated config, data or state path (keyed
  by the `xdg.vars` variable, seed target, or target template; roots `${HOME}`, `${APPDATA}`,
  `${LOCALAPPDATA}`, `${SCOOP}`), so a user's existing data is never hidden: with the XDG location
  empty, setup links it to the existing data (junction; file symlink with Developer Mode) and leaves
  that variable unset (also for good when it names the folder of a single file that can't be linked: `how: inPlace`, `Setup/DFSetupInPlace.ps1`); with content in both, `Install-DFTool` asks (`Follow` keeps the
  existing copy, `KeepXdg` sets it aside). Never moves data; caches are never linked; links are recorded in `tools.json` and
  removed with the tool, never their targets (`Shared/DFToolLink.ps1`). `[]` when the default is the
  XDG location; `{ paths, guide }` adds what to do before keeping the XDG copy. `tests/ToolNative.Coverage.Tests.ps1`
  enforces it. Design: `docs/superpowers/specs/2026-10-25-link-existing-design.md`.
- `xdg.folderCheck` (optional): `{ variable, args, match }`, for a tool whose builds differ in whether they take the folder
  DotForge sets (`Setup/DFSetupProgramFolder.ps1`): setup asks the program, with a folder that doesn't exist. A build that
  always uses its own folder gets a location with `how: program` and no variable; one that can't use a Windows folder
  doesn't count as installed. Never asked at load. When an unusable copy comes first on `PATH`, setup records the right one's folder (`programFolder`) and a load puts it first. Try every source before writing a record (`TODO-Tools.md`).
- `xdg.without` (optional): how the program finds a file or folder when DotForge isn't there, keyed by an `xdg.vars` variable or a `${XDG_…_HOME}/…` path: `{ looks, variable, command, none }`
  (`looks`: where it looks by itself; `variable`: one that leads it there; `command`: PowerShell with `{path}`; `none`: why nothing is needed). Needed for every file that no variable of the record leads to and no
  `wrapper` argument names; a test fails without it. `Get-DFReleaseAccess` (`Setup/DFReleaseAccess.ps1`) makes the lines you get at a release from it.
- `desktop` (optional): variables from `xdg.vars`/`env` that programs started outside pwsh need
  (komorebi at sign-in). Written to `HKCU\Environment` by `Install-DFTool` (`Setup/DFSetupDesktop.ps1`; off with
  `DesktopConfig = $false`), never at load,
  recorded in `tools.json`, removed by `Remove-DFDesktopEnv`/`Remove-DFTool` while unchanged;
  the status notes missing ones (`Shared/DFDesktopEnv.ps1`; tests redirect the registry key through
  `DFTestDesktopEnvKey`). Design: `docs/superpowers/specs/2026-10-26-desktop-variables-design.md`.
  `desktopPath` (optional): `[{ path, commands }]`, folders desktop apps need on the user `PATH`
  (fnm's `aliases\default`); `commands` drive the other-copy check. Added by the same step;
  whatever is already there (a variable or a `PATH` entry) is the user's and is never recorded or removed. `Get-DFToolStatus` notes only a missing or skipped entry;
  the other-copy check runs only in `Install-DFTool` (it is slow), whose plan names the copy.
  Design: `docs/superpowers/specs/2026-11-03-desktop-path-design.md`.
- `typed` (optional; also in a role block, for its winner): commands taken only in typed lines, name -> the PowerShell command it may replace, or `{ replaces, args }`
  (`Private/DFTypedCommand.ps1`: coreutils' `rm`, `sort`, `cat`). Never make these aliases: scripts and modules use the short names. Quoted wildcards must stay quoted.
- `programFolders` (optional): folders an installer uses without adding them to `PATH` (`${PROGRAMFILES}/7-Zip`). `Install-DFTool` looks there
  and records the folder as `programFolder` (`Save-DFUnlistedProgramFolder`); a load only adds the recorded one (`Add-DFRecordedProgramFolder`).
- `commandSwitch` (optional): `{ status, on, off }`, the arguments that make a program list its commands and turn them on and off, for a tool whose own code in
  the profile takes names (Microsoft's coreutils). `Commands` in the config says who gets a name: `Private/DFCommandChoice.ps1` applies it once, after all
  tools are loaded, and `Setup/DFSetupCommandSwitch.ps1` turns the names on or off, recording what they were (`commands` in the tool's entry). `whence` and `which` read
  `Private/DFCommandMeaning.ps1` (`docs/superpowers/specs/2026-12-31-command-choice-design.md`).
- `notBeside` (optional): `["psmux.exe"]` in tmux's record: a copy of the program beside one of these files belongs to another tool
  (`Get-DFNamedProgram`, `Setup/DFSetupProgramFolder.ps1`). Setup passes it over and records the right one's folder as `programFolder`.
- `appAlias` (optional): `{ app, placeholder, launcher }`, the Windows apps that have an empty file with this program's name: `app` is the tool itself (a name may end in `*`), and every app that isn't named is another product (NanaZip's `7z.exe`). A load only skips `placeholder`; it never asks whose app a file is. The other two aren't the tool (python: App Installer's only opens
  the Store). Windows keeps each such file again in a folder named after its app, so `Get-DFAppAliasKind` can tell without starting anything.
- `start` (optional; also in a role block, for its winner): the line of PowerShell that starts the program in each shell without DotForge, given to the user when they release the tool (`Setup/DFReleaseStart.ps1`);
  or a list of `{ line, ifFile }`, where the first whose `ifFile` exists counts (`{file}`). Add it when a companion starts something in the shell (a prompt, a hook, a completer), and try the line in a PowerShell without DotForge.
- `installerOnly` (optional): `true` for a record that stands for a way of installing (`script`, `windows`). Its program's name never counts as shared,
  and the status shows it only by name, with `-All`, or when asked for. `xdg.folderCheck.notBeside` names files that only lie beside a copy that can't
  use a Windows folder (Git's GnuPG), because the status never starts a program to ask.
- `env` (optional): a top-level map of environment variable → value for **non-XDG** session
  settings a tool takes only from a variable (`FZF_DEFAULT_COMMAND`, …); a setting the tool's config
  file can hold goes in a seeded file instead (policy, T-79: fzf's `fzfrc`, less's `lesskey`,
  vivid's `filetypes.yml`), and theme and role variables stay variables. Expanded through `Expand-DFXdgPath` (flag strings pass
  through; `${XDG_*}` still expands) and written through `Set-DFEnv` (`Private/Set-DFEnv.ps1`):
  a value set outside DotForge is kept and noted in the tool's status; an explicit config choice
  overrides it with a warning. Keep `xdg.vars` for `${XDG_*}` path templates only.
- `theme` (optional): `{ key, default, map, env, files, valid, fallback, command, apply }`. Resolved per
  tool key → `Theme` → `default`, translated by `map` (canonical family → native name; no central
  theme registry), checked against `valid`/`fallback` or the theme `files`, then applied through
  `env` (`{theme}` placeholder) or the wrapper. A companion that applies its theme in code reads
  `Get-DFToolTheme -Tool $DFCurrentTool` and sets `command`, or `apply` (a global function taking
  `-Name <value>`, which `Set-DFToolTheme` calls). `Set-DFToolTheme` switches it live.
  The legacy `themeMap` is still read when `theme.map` is absent.
- `wrapper` (optional): `{ args, custom }`: a global function runs the executable with extra
  arguments (`{theme}`; `{ ifFile, args }` groups passed only while the file exists, `{file}`).
  `custom: true` when the companion builds it with `New-DFToolWrapper -Invoke`.
- `roles` (optional): the roles this tool joins, an object keyed by role name; each value is
  `{ priority, env, aliases }` (`"grep": {}` for a category). Roles are defined in `data/roles.json`
  (keyed by role, never by tool). Only the role's winner (`Defaults`, else highest priority; a role is filled only by a requested tool)
  gets the block's `env`/`aliases` and its hook: a plain `function Initialize-DFRole<Role>` in the
  sidecar, called by `Invoke-DFToolCompanion`. A role's reserved env vars and aliases may appear only
  in role blocks, and its reserved code only in the hook; `tests/Roles.Contract.Tests.ps1` enforces
  it. The legacy `role` string still loads. Read `docs/superpowers/specs/2026-10-05-roles-v2-design.md`
  before adding a role.
  A role may define `behaviors` (words, aliases, pickers) in `data/roles.json`; its members then map
  each word to their flags (`flags`) instead of writing the aliases, and the winner's are built from them
  (`docs/superpowers/specs/2026-10-16-role-behaviors-design.md`). `behaviors.env` builds variables the same way
  (pager: `PAGER`, `BAT_PAGER`); a flag may be an `{ ifFile, unlessFile, args }` group; a role may name a
  `fallback` env for when nothing in the session fills it (`docs/superpowers/specs/2026-10-16-pager-role-design.md`).
  `history-search` (Ctrl+R) and `path-insert` (Ctrl+T) bind keys only through `Set-DFRoleKeyHandler`, which keeps a
  user's own binding (`docs/superpowers/specs/2026-10-17-fuzzy-finders-design.md`). `directory-jump` (Alt+C)
  does too; its folder list comes from role-block declarations (`navigation`: `directories`, `directoriesScored`, `enter`;
  `file-search`: `directoryScan`), read with `Get-DFRoleDeclaration`
  (`docs/superpowers/specs/2026-10-17-directory-jump-design.md`).
  `multiplexer` blocks declare `sessions` (how the program lists, opens and ends them), read by `mux`, `muxl`, `fmux` and `muxk`, and by the update and
  remove checks, only through `Shared/DFToolSession.ps1` (`docs/superpowers/specs/2026-12-31-multiplexers-design.md`).
  `commit-signing` is `onlyNamed`: only `Defaults` fills it. Its role blocks declare `gitConfig`, `key` and `notes`; setup replaces the user's git
  settings with them, records the old values (`was`) and puts them back when `Defaults` names another tool or none (`Setup/DFSetupGitRole.ps1`,
  `Private/DFGitRole.ps1`; `docs/superpowers/specs/2026-12-30-commit-signing-design.md`). A load only compares the config with the record.
- `verify` (optional): `[{ path, message, finish? }]`, paths that exist once the tool is usable (fnm's default Node);
  `finish: { tool, source }` is what `Install-DFTool` offers to install when one is missing. Paths only, nothing runs.
  A failing check makes the recorded state `needs-action`: the tool loads, and its status has `NeedsAction`. A load
  tests only tools recorded so (`Private/DFToolCheck.ps1`, `Setup/DFSetupCheck.ps1`).
- `setup` (optional): `seed` (destination → file under `Tools/`; a source may use `{theme}`), `deploy` (destination
  → file or folder, for files that stay DotForge's: updated while unedited, tracked by hash; `${EXECUTABLE_DIR}` is the
  program's folder; `deployText` says in the plan what they are, `{name}` = the file names; `Setup/DFSetupDeploy.ps1`) and `notes` (`{ text,
  ifFile?, unlessFile? }`, checked before seeding, printed once at the end of the load and kept in `Get-DFToolStatus`;
  a setup script adds one with `Add-DFToolSetupNote`), `gitConfig` (git setting → value or `{ value, same }`; `${EXECUTABLE}` is the program;
  written once, only when git has no value, corrected when the program moves; `Setup/DFSetupGitConfig.ps1`),
  `service` (`{ name, text }`: a Windows service started now and with Windows, only when this run installs the program; `Setup/DFSetupService.ps1`), `usedBy` (`[{ git } or { file }, match? ]`: where a setting of the user's may use what
  `deploy` or `gitConfig` put there, so a release leaves it; `Get-DFOwnUse` in `Setup/DFReleasePlan.ps1`), and `changes` (one text per thing the setup script
  changes, shown before it runs; `[]` for none; required with a script) with `installChanges` (the same, for what it changes only when this run installs the tool: coreutils' commands).
- `requires` (optional): tools (`"fzf"`) or roles (`"role:js-runtime"`) the tool can't work without.
  Read a `requires`/`after` entry only through `ConvertFrom-DFToolReference`, and list a role's members
  among records only through `Get-DFRoleMember` (`Shared/DFToolReference.ps1`).
  Resolved by `Resolve-DFToolRequirements` (`Private/Invoke-DFSessionActivation.ps1`): required tools
  are auto-requested and ordered first, and a missing/excluded one blocks the tool. A role requirement
  orders after the role's requested members, never requests a member itself (the user chooses in
  `Tools`), and never blocks.

## External Dependencies

DotForge relies on undocumented internals of several tools it configures (coreutils' `$__COREUTILS__`
variable and section-marker GUID, PSReadLine's `Colors` suppression, zoxide's prompt hooking, …).
**All of them are catalogued in `docs/external-dependencies.md` — read it before changing
`Private/Get-DFCoreutilsShadowSet.ps1` or any `Tools/*.ps1` sidecar, and add an entry there when you
take a new dependency on another tool's internals.** Each entry records what breaks and how it
degrades; the rule is that undocumented dependencies must degrade silently, never fail.

## Tool Conformance (author-time)

Whether a tool actually honors its configuration is verified, not assumed. The harness
`build/Test-DFToolConformance.ps1` reads probe descriptors (`build/conformance/*.jsonc`),
spawns the real tool through an injectable seam (defaulting to a real isolated
`ProcessStartInfo`; tests inject a canned scriptblock — same pattern as
`build/Build-DFToolIdentities.ps1`'s `-ResolveLinkage`), and writes per-claim verdicts to
the versioned ledger `data/tool-conformance.json` plus `reports/tool-conformance-issues.md`.
Sidecar adapters cite the failing claim (`# adapter for <claim-id>`); the harness flags
orphaned and upstream-fixed adapters. **Author-time only** — the module never loads or runs
any of it, and there is no runtime cost. The shared logic lives in `build/DFConformance.ps1`
(dot-sourced by the harness and by `tests/DFConformance.Tests.ps1`). Optional `[pscustomobject]`
fields parsed from fragments must be read StrictMode-safe (`$obj.PSObject.Properties['name']?.Value`).

## Key Design Decisions

- `Invoke-DFPicker` uses a private `Invoke-DFFzf` wrapper so tests can mock fzf
  without spawning a real process.
- The `Parse` scriptblock in `Invoke-DFPicker` receives `$_` via `ForEach-Object`,
  not as a positional argument.
- Scriptblocks passed to `Invoke-DFPicker -List` that capture local variables must use
  `.GetNewClosure()` (e.g., `{ $topics }.GetNewClosure()`). Without it, `& $List` inside
  `Invoke-DFPicker` silently sees nothing — the variable lookup happens in the wrong scope.
- **Prompt engine + zoxide prompt hook ordering**: zoxide's `--hook pwd` wraps
  `function:prompt` (not `LocationChangedAction` — both hook modes use prompt wrapping;
  `pwd` mode just skips `zoxide add` when the directory hasn't changed). The prompt engine
  (oh-my-posh or starship) must initialize _before_ zoxide so zoxide wraps its prompt.
  `zoxide.json` declares `"after": ["oh-my-posh", "starship"]`, so the session
  topo-sorts either engine ahead of zoxide whenever both are in the registration set. (The
  tool DB is a plain hashtable, so without `after` the order is hash order, not
  alphabetical.) After an oh-my-posh theme switch via
  `fpot`/`Select-PoshTheme`, OMP re-inits and replaces `function:prompt`; zoxide's
  `$global:__zoxide_hooked = 1` guard prevents re-hooking, so directory tracking stops
  until the next shell session. This is a known limitation with no clean workaround.
- **`direnv` does not need prompt-hook ordering**: unlike zoxide/oh-my-posh, direnv's `hook
  pwsh` output attaches to `$ExecutionContext.SessionState.InvokeCommand.LocationChangedAction`
  (fires on `Set-Location`), not `function:prompt` — confirmed against direnv's own
  `internal/cmd/shell_pwsh.go` source. So registering `direnv` before or after oh-my-posh/zoxide
  makes no difference; it was deliberately given no `after`. Requires PowerShell 7.2+
  (direnv's generated hook throws below that); `Tools/direnv.ps1` guards this with a warning.
- **Opt-in tool selection: `Tools` decides what loads** (`docs/superpowers/specs/2026-12-31-tools-decide-loading-design.md`, L1). `Start-DFSession` configures only the tools in `Tools` (names and `+groups` from `data/groups.json`, minus `ExcludeTools`) that are installed and set up, with what they need; the machine record never adds a tool by itself, and a tool released on this PC doesn't load whatever `Tools` says. Two groups come from the record and work in `Tools` only (`Get-DFRecordGroup`): `+manual` (installed by name; also what no `Tools` line means) and `+managed`. Ask `Get-DFSessionRequest`/`Get-DFLoadName` what a new shell loads, never the record. Four kinds of link, not interchangeable: `requires` (record field; loads and orders), `needs` (in the machine record: the manager a program is only found with, from `installs.foundAfterLoad`; loads and orders, never blocks), `verify.finish` (loads along a tool that is set up here and came from the one it finishes; no order) and `after` (order only). Only those records are read (`Import-DFToolDb -Name`), role winners are picked among them, and nothing is ever installed during a load: missing tools are listed at the end and installed with `Install-DFTool -Missing`. `Invoke-DFSessionActivation` is the shared core of `Start-DFSession` and `Register-DFTool -Name`; it records a `DotForge.ToolStatus` per tool for `Get-DFToolStatus`. Full design: `docs/superpowers/specs/2026-10-09-tool-selection-design.md`.
- **Installing** (`Install-DFTool`, `docs/superpowers/specs/2026-10-09-install-design.md`): managers are plugins (`installs`); a source is chosen per tool by `InstallVia`, the tool's `install.prefer`, `InstallOrder`, then DotForge's order (sources in `install.avoid` last), among those `IncludeSources`/`ExcludeSources` allow (`Shared/DFInstallSource.ps1`); `New-DFInstallPlan` stages the install (a manager or runtime before what needs it; nothing unrequested unless the user picks it or passes `-UseDefaults`); `Invoke-DFInstallPlan` runs it, and **`Invoke-DFManagerCommand` is the only place a manager runs** (every operation: install, update, remove, list, outdated; admin rights come from `Get-DFElevationMethod`) — tests mock it, and no test may run a real package manager. `Start-DFSession` builds the install layer only when something is missing.
- **`after` ordering**: Any tool JSON may declare `"after": ["othertool"]` (ordering only; `requires` also requests the tool). The old `dependsOn` is a schema error. `Invoke-DFSessionActivation` (shared by `Start-DFSession` and `Register-DFTool -Name`) calls `Invoke-DFTopoSort` (private, `Private/Invoke-DFTopoSort.ps1`) to sort the requested tools using Kahn's algorithm before iterating. Dependencies outside the current registration set are skipped silently. Cycles emit `Write-Warning` and fall back to original order.
- **`$DFCurrentTool` sidecar contract**: `Invoke-DFToolCompanion` (called from `Invoke-DFSessionActivation`'s per-tool loop) sets `$DFCurrentTool = $tool` immediately before dot-sourcing a companion `.ps1` and clears it after. Sidecars may read `$DFCurrentTool.settings` and other fields. Existing sidecars that do not reference `$DFCurrentTool` are unaffected. Sidecars needing their own subdirectory use `$PSScriptRoot`, which resolves to `Tools/` at dot-source time.
- **`Install-DFTool` and `Sync-DFTool` share one body**, `Setup/Invoke-DFInstallCommand.ps1`. `-Redo` prunes the record entry of what is gone (`Setup/DFSetupRedo.ps1`) and then plans as usual. `Sync-DFTool` only adds; `-Prune` offers to uninstall what you took out of `Tools`: only a tool whose recorded `source` still lists it, never without a person saying yes (`Setup/DFSetupSync.ps1`).
- **What is here and what loads: one home each** (`docs/superpowers/specs/2026-12-31-tool-status-design.md`). `Get-DFToolInventory` (`Setup/DFToolInventory.ps1`) says for every tool
  whether it's installed and available; `Get-DFNextShell` (`Setup/DFNextShell.ps1`) says what a new shell would ask for, and why, from the config as it is now.
  Both only look: no program started, no file or session state changed. Even reading the machine record can import older files or set another PC's aside,
  so the status reads it inside `Invoke-DFWithRecordAsIs`; other code that only looks does too. **Each fact is `$true`, `$false` or `$null` (unknown, with `Why`), and unknown never becomes a
  yes or a no.** `program` in the record (`Setup/DFProgramNote.ps1`: path, date, size) is written only for a program DotForge itself installed or updated; it's evidence,
  never permission to uninstall or replace, and a changed file ends it (an uninstall reads it only to tell which installation the noted package is). Code that needs the names of the loaded tools calls `Get-DFSessionTool`, never the public
  `Get-DFToolStatus`, which returns copies.
- **One list of a tool's installations** (`docs/superpowers/specs/2027-01-01-installations-design.md`): `Get-DFInstallation` (`Setup/DFInstallation.ps1`) is the only code that finds them, for the status, for adopting and for an uninstall. Ask it; never look through `PATH` or a manager's folders
  yourself. `Setup/DFPackageFolder.ps1` knows where each manager keeps its packages (from `installs`, without starting one), and `Setup/DFInstallationFact.ps1` says what one is: version, `PartOf`, `Via`, `OtherProduct`. Two ways to one file, two files of one product and one package version are one
  installation. Which tool, which installation, which manager and which one is in use are four separate facts. A row (`DotForge.Installation`) is a copy to look at, and messages say "found", never "all".
- **A command rejects what it doesn't take** (`Shared/DFCommandInput.ps1`, N13). One that takes tools' names, or changes something and takes nothing from a pipeline, starts with `Get-DFInputRefusal -Invocation $MyInvocation` (with `-Name $Name` for tools): PowerShell reports an error for a piped object and then runs
  the command all the same, and it turns an object given for a name into text. `tests/InstallationInput.Tests.ps1` goes through every exported command, and a new one has to be sorted there.
- **"Not on `PATH`" doesn't mean "not installed".** A program from cargo, bun, pnpm, fnm, mise or npm is only found once its manager has loaded (`installs.foundAfterLoad`, `needs` in the record), and a shell that doesn't need it doesn't load that. A command asks `Test-DFToolPresent` (`Setup/DFSetupProgramFolder.ps1`) or calls `Enable-DFToolNeed` first; what is needed on this PC comes from `Get-DFToolOnPC` and `Get-DFToolWithNeed` (`Private/Get-DFToolDependent.ps1`), never from the loaded tools alone. A manager's list that fails throws; it never returns nothing.
- **One place judges the config**: `Private/DFSessionConfig.ps1`. `Use-DFSessionConfig` returns the mistake that leaves the wanted tools unknown (then nothing loads, and install and sync stop); `Get-DFConfigProblem` returns every mistake, and while there is one nothing is offered for uninstall and no git setting is put back. `requestedBy` priority is `manual` > `config` > `adopted` > `dependency` (`Get-DFRequestMark`); `adopted` never counts as installed by name.
- **Adopting is a command of its own** (`Initialize-DFTool`, `docs/superpowers/specs/2027-01-01-set-up-existing-tools-design.md`): it shares planning, setup and undo with `Install-DFTool` (`Setup/DFInitializeRun.ps1`), and never installs, downloads or starts a package
  manager. It loads nothing into the shell. Every program a setup starts goes through `Invoke-DFNativeCommand`, and `Invoke-DFManagerCommand` and `Request-DFSetupDownload` refuse while it runs. A new way to start a program or download something must refuse there too.
- **Which command a message names comes from `Get-DFNextCommand`** (`Shared/Get-DFNextCommand.ps1`), by situation: `Initialize-DFTool` for a tool that is here, `Install-DFTool` for one that isn't or whose setup downloads something. `tests/Get-DFNextCommand.Tests.ps1` scans
  the module's texts for a hand-written `Install-DFTool` and lists the allowed ones. Use *adopt* for what the user wants and *set up* for the work (`docs/glossary.md`).
- **`-Name ${x}?.Prop` passes the text `?.Prop`**: in an argument, put `?.` and `?[]` in parentheses, `-Name (${x}?.Prop)`.
- **Never `ForEach-Object Name`** in module code (the property form): under `-WhatIf` it returns nothing. Write `ForEach-Object { $_.Name }`; `tests/ModuleSplit.Tests.ps1` checks it.
- **Finding something doesn't make it DotForge's** (`docs/superpowers/specs/2027-01-01-install-notes-design.md`). Every file, link and git line DotForge handles is Made, Found or Unknown, and only `Get-DFPieceOrigin` (`Private/DFPieceOrigin.ps1`) answers that.
  Update, overwrite or delete only what is Made; a new kind of piece notes `made` and its stamp when it's created, and an old note without them stays Unknown.
- **A program that was there before an install is the user's** (`Get-DFPackageBefore`, `Private/Invoke-DFInstallPlan.ps1`): package managers answer "already installed" with exit code 0, so DotForge asks for the list first. Only a package that is new gets `source`, `package` and `program` in the record, and only that one is uninstalled when its setup fails.
- **Not found is not gone.** `Get-DFHiddenInstallation` (`Setup/DFUninstallRest.ps1`) says what still speaks for an installation: a list that names one, a list that failed, a place nobody can look in. Nothing is undone, and no tool is called gone, unless it's empty.
- **An uninstall is planned, shown, and then done exactly so** (`Setup/DFUninstallPlan.ps1`, `Setup/DFUninstallRun.ps1`; `Remove-DFTool` and `-Prune` share them). `Get-DFUninstallPlan` answers three questions apart: which package, which installation, what else. `Get-DFUninstallAnswer` is the only
  place that says whether a plan may go on. Right before each uninstall a fresh plan is compared with the one that was shown. Never pick an installation by leaving the others out.
  What happens afterwards is `Setup/DFUninstallRest.ps1`'s: it looks at what is here now. While another installation stays, so does everything DotForge made; when the one in use went, the state is `needs-adoption`,
  which only naming the tool ends (`Get-DFAdoptionWait`). Ask `Get-DFManagedTool` whether DotForge manages a tool, never the states `ready` and `needs-action` alone.
- **A release undoes only what DotForge made, and holds until a person says otherwise** (`Reset-DFTool`, `docs/superpowers/specs/2027-01-01-release-tools-design.md`). `Get-DFReleaseChange` (`Setup/DFReleasePlan.ps1`) decides per piece; `Get-DFPlaceState` says whether a place is there,
  and an unreachable one is never "gone". `Setup/DFReleaseAccess.ps1` says how each program finds its settings without DotForge. `Invoke-DFReleaseRun` notes how to put each change back before making it, like a setup, and something shared goes with the last tool that needs it.
  The note stays in the record (`state: released`): ask `Test-DFStandingRelease`/`Get-DFReleasedTool`. Every write of `ready` and every start of a setup goes through `Setup/DFReleaseAgain.ps1`, which throws without a person's yes. A new kind of piece needs its answer
  in the plan, its undo (`Setup/DFReleaseUndo.ps1`), and a test that makes it fail.
- **Setup works completely or not at all** (`docs/superpowers/specs/2026-12-24-tool-setup-design.md`, D16): `Setup/Invoke-DFToolSetupPlan.ps1` records how to undo each step in the tool's record entry (`undo`) *before* making the change (`New-DFSetupUndoStep` + `Start-DFSetupStep -Undo`), and a step that fails backs all of them out (`Setup/DFSetupUndo.ps1`), down to a program that run installed. A run that is cut off is backed out by the next `Install-DFTool`. A new kind of step needs its undo and a test that makes it fail. A `Tools/<name>.setup.ps1` calls `Protect-DFSetupPath -Path <path>` before it creates or changes anything, and throws when it can't do its work; it never leaves a note in place of a failure.
- **A load applies, `Install-DFTool` sets up.** A load reads the machine record (`$XDG_STATE_HOME/dotforge/tools.json`, `Shared/DFMachineRecord.ps1`, the only code that reads or writes it) and loads only tools it calls `ready` or `needs-action`, plus tools with nothing to set up (`Private/Test-DFToolNeedsSetup.ps1`); the rest are `NotSetUp` (`Get-DFHeldTool`) and leave nothing in the shell. **A load never creates a file or folder outside the caches, looks for existing data, or repairs anything.** (An update made by another app is noticed by the date and size of the program, and repaired only when the prompt is idle: `Private/DFOutsideUpdate.ps1`, D41, off with `RepairAtStart = $false`.) Every check it does make is listed with its reason in the setup design's D30 and in `docs/guide/safety.md`; add one there before adding it to code. What a load doesn't look up, `Get-DFToolStatus` does (`Private/DFToolStatusNote.ps1`). `tests/Activation.Record.Tests.ps1` holds the contract.
- **Tool setup scripts**: `Install-DFTool` copies `setup.seed` files (`Invoke-DFToolSeed`, only when absent), then runs an optional `Tools/<name>.setup.ps1`, once per machine, for a persistent, user-visible change (an `[include]` line in the user's real git config) that must never be silently reasserted after the user removes it. The script calls `Complete-DFToolSetup -Name <tool> [-Actions <object[]>]` itself, as its last line, once its work has succeeded. `SkipSetup` (tool names, in the session config) opts out. Design: `docs/superpowers/specs/2026-09-04-tool-setup-lifecycle-design.md`.
- **PSReadLine + PSFzf ordering**: PSFzf declares `"after": ["psreadline"]` and `"requires": ["fzf"]`. `psreadline.ps1` runs first and applies `Set-PSReadLineOption` settings + theme via `$DFCurrentTool.settings`. PSFzf then overlays its key bindings via `Set-PsFzfOption`. Each tool owns only what it touches. The global `$DFPSReadLineColors` hashtable is set by `Invoke-DFApplyPSReadLineTheme` as a test-observable side channel (PSReadLine suppresses `Colors` in non-VT terminals).
