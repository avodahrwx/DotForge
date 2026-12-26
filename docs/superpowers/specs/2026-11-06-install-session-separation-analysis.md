# Install, ownership and session: the architecture today (T-91 analysis)

**Status:** analysis for T-91, 2026-11-06. Not a design yet: the decisions at the end come first.
**Question:** how does DotForge separate putting a tool in place (install, take ownership,
configure) from setting it up in every session, and what has to change so that every starting
point ends like a fresh PC?

Sources: eight independent read-throughs of the code (session load, companions a–m and n–z,
install/update/remove, ownership and links, desktop, starting points, every tool record), each with
file:line evidence. The claims marked **(checked)** were re-verified by hand on 2026-11-06, in the
code or on this machine. The others are from code reading with the evidence given; none of them
was reproduced by running a real tool.

## The target

T-91 sets five principles. They're numbered P1–P5 below.

- **P1 Fresh PC.** Installing a tool is one atomic step: set up the install environment, install,
  configure, add desktop config where it applies.
- **P2 Every starting point converges** on that same end state unless you back out:
  - the tool is already installed (you ask DotForge to take ownership and apply XDG);
  - the tool was uninstalled, but config or variables were left behind;
  - a restore (chezmoi or similar).

  For a tool that is already installed, you choose:
  1. leave it where it is and point DotForge at it;
  2. skip it;
  3. relocate it to the XDG folders and take full ownership, only where that can be done correctly
     and safely.
- **P3 Once, on request.** A tool is installed only when you ask. Setup and seeding never run again
  during session creation.
- **P4 Cheap sessions.** A session tells each tool where its files are and adds helpers: variables,
  aliases, functions. Anything more is an explicit, documented decision.
- **P5 Updates never break.** A package-manager update never breaks what DotForge configured.

## Summary

1. **There is no install phase.** `Install-DFTool` runs the manager, then calls `Register-DFTool`,
   which is the session path (`Public/Install-DFTool.ps1:125`) **(checked)**. Every first-time step
   runs at a tool's *first activation*, whichever shell load that is: the ownership check, links,
   seeds and setup scripts. This was designed on purpose.
   - The setup spec says "this check runs on every Register-DFTool call"
     (`2026-09-04-tool-setup-lifecycle-design.md:110-114`).
   - The link spec says links are "made automatically at registration"
     (`2026-10-25-link-existing-design.md`, Decided 1).
   - The restore notes say the link is made at registration "so it follows a later update".
2. **Install isn't atomic.** Desktop config is a separate command that nothing calls
   (`Set-DFDesktopEnv`). The install environment covers only tools the current session requested.
   The post-install registration throws its warnings away.
3. **Nothing reacts to an update.** `Update-DFTool`'s only post-update step (`reactivate`) never
   fires for a shipped record. Updates made through the pickers or a manager's own CLI get nothing.
4. **The state records what happened, not what you decided.** It mixes facts about one machine
   with choices that should travel, and a restored copy describes another machine.
5. **The three choices don't exist as choices.** Choice 1 is taken silently, choice 2 is only
   `ExcludeTools`, and choice 3 doesn't exist.

Of the 78 records, 44 declare install-time work:

| Install-time work | Records |
|---|---|
| relocate a variable | 28 |
| `xdg.native` | 41 |
| seeds | 9 |
| setup scripts | 7 |
| desktop entries | 4 |

The other 34 declare none. Some of those companions still do install-time work that no record
declares: carapace deploys its spec files, and eza's `theme.env` points eza's config folder at
DotForge's.

## How it works today

```text
Install-DFTool ─► manager command (install variables only for tools in this session)
              └─► Register-DFTool -Name ... 3>$null ─┐
Start-DFSession ─────────────────────────────────────┴─► Invoke-DFSessionActivation, per tool:
      ownership check (link / Conflict / clean) ─► xdg variables (Set-DFEnv) ─► xdg.dirs
      ─► env, theme, wrapper, aliases, pickers, role blocks
      ─► companion: setup gate (setup-state.json → notes, seeds, <tool>.setup.ps1)
                    ─► <tool>.ps1 ─► role hook
Set-DFDesktopEnv ─► HKCU variables and user Path   (separate, explicit, never called by install)
Update-DFTool    ─► manager command; reactivate     (never fires for a shipped record)
Remove-DFTool    ─► manager; links; ownership entry; desktop entries (setup-state kept on purpose)
```

### What every load does

Each step below runs on every `Start-DFSession`, or at first activation and then again on every
load until it succeeds.

| Step | Where | Writes outside the shell | Documented? | Belongs in |
|---|---|---|---|---|
| Hash all ~100 core source files to choose the bundle | `DotForge.psm1:14-21` | no | for dev edits | decided when the build is published or installed |
| Create the five XDG folders and 22 records' `xdg.dirs` | `Invoke-DFSessionActivation.ps1:377-381`, `Set-DFToolXdgConfig.ps1:39-42` | folders (recreates ones you deleted) | no | install / take ownership |
| Read `ownership.json`. Probe native paths (recursively) of every installed tool not yet owned, forever when a check can't complete | `Shared/DFToolOwnership.ps1:215-255` | no | no | install / take ownership |
| Make, repair and remove links | `Invoke-DFSessionActivation.ps1:521-645` | junctions, symlinks, `ownership.json` | yes (link spec) | install / take ownership, then after an update |
| Keep a variable set outside DotForge, silently | `Private/Set-DFEnv.ps1:70-77` **(checked)** | no | yes ("the session never contradicts the desktop") | session, but against a recorded choice |
| Read `setup-state.json` once per tool with seeds, notes or a setup script | `Invoke-DFToolCompanion.ps1:90-92` **(checked)** | no | no | install / take ownership |
| Run seeds and setup scripts at first activation; a failed one retries on every load | `Invoke-DFToolCompanion.ps1:93-108` | the global git config, Claude's `settings.json`, files in a manager's folder; network (television, up to 60 s) | yes (setup spec) | install / take ownership |
| Redeploy DotForge's files: carapace's 18 specs (overwrites your edits; the comment says otherwise) and delta's theme | `Tools/carapace.ps1:58-73` **(checked)**, `Tools/delta.ps1:18-27` | files | no | install, and after a DotForge update |
| claude-code: when the theme differs, add the claude-themes marketplace, install a plugin, rewrite `settings.json` | `Tools/claude-code/common.ps1:185-240` | network, a file; overrides a theme you picked in Claude | no | install, or `Set-DFToolTheme` |
| `fnm env --use-on-cd`, uncached. Each run leaves a junction | `Tools/fnm.ps1:32` | a junction per shell: **119** under `~/.local/state/fnm_multishells` since 2026-10-19 **(checked)** | 39 ms accepted (perf audit); the junctions aren't | session (to document), plus cleanup |
| Uncached init spawns: `oh-my-posh init` (T-66), `mise activate` and `mise hook-env`, `is -c` and `is init` | the companions | no | partly (external-dependencies #14) | session (to document) |
| Import Terminal-Icons (~352 ms; rewrites its XML in `%APPDATA%` on every import), posh-git (spawns git) and PSFzf. The prewarm imports each a second time | the companions, `Start-DFModulePrewarm.ps1` | Terminal-Icons' `%APPDATA%` files | perf audit only | session (to document) |
| Read HKCU per desktop variable; probe user Path segments while a desktopPath folder is missing | `Shared/DFDesktopEnv.ps1:243-249`, `Shared/DFDesktopPath.ps1:352-363` | no | "measure it" (never measured for variables) | when the status is read |
| Banner: `api.ipify.org`, fastfetch, drive health | `Private/DFBanner.ps1:94-111` | `banner.json`; network | contradicts `safety.md:15,121` | session (opt-in; to document) |
| Cached completions and init scripts (carapace, direnv, dua, mdcat, starship, zoxide, …) | `Get-DFCachedCommandOutput` | cache files | yes (keyed on the executable) | session |

Also per load: `role-state.json`, `nerd-font.json` and the Fonts registry keys, the alias-taken
caches, and the coreutils check, which reads two profile files.

### The starting points, traced

#### A. Fresh PC: DotForge installs the tool

- **The install environment covers only the session's tools** **(checked)**:
  `Get-DFInstallEnvironment.ps1:65-68`. `Install-DFTool rustup`, with rustup not in Tools, installs
  into `~\.rustup` and `~\.cargo`. The registration that follows then links XDG to those folders
  instead of ending XDG-native. `docs/guide/tools.md:293` claims more than this.
- **The source decides the layout.** fnm, uv, bun and bat have no `install.prefer` or
  `install.avoid`, and scoop ranks first.
  - scoop's fnm manifest sets `FNM_DIR=$dir` through `env_set` and persists `aliases` and
    `node-versions` **(checked, local main bucket)**.
  - The post-install registration sees an outside `FNM_DIR` and links `~\.local\share\fnm` to
    scoop's folder. From winget, the same request lands in XDG.
  - So two fresh PCs end up with two layouts.
- **No working Node.**
  - `Tools/node.json:8` installs Node with `fnm install lts`. fnm 1.39.0 documents `lts/NAME`
    and `--lts` **(checked: `fnm install --help`)**. A bare `lts` parses as an alias, which fnm
    can't install (fnm `src/version.rs`; not run).
  - So node fails, npm is skipped, `aliases\default` is never created, and fnm's desktopPath
    names a folder that doesn't exist.
  - The tests mock the command as a success (`tests/Invoke-DFInstallPlan.Tests.ps1:59,72`).
  - On this machine `aliases` holds `default` and `lts-latest`, which is what `fnm install --lts`
    creates.
  - fnm's install block never sets a default, so a leftover `default` from earlier data stays.
- **Desktop config isn't part of the install.** `Set-DFDesktopEnv` has no caller in the core, so
  komorebi, Claude, editors and IDEs keep using native locations until you run it.
- **Install hides what went wrong.** `Register-DFTool ... 3>$null` **(checked)** discards the
  post-install warnings. A tool that ends in Conflict is reported as Installed, and
  `Write-DFSessionNotice` marks it as already warned, so this shell never hears about it.
- **Install is best effort, not atomic.** A tool that installed but isn't on PATH yet (NotFound) is
  never activated, so its setup waits for some later load. A failed configure step rolls nothing
  back.
- **The pickers bypass the lifecycle.** `sins`, `wins`, `sup`, `wup` and Alt-A update-all call the
  managers directly: no install environment, no registration. CLAUDE.md says
  `Invoke-DFManagerCommand` is the only place a manager runs.

#### B. Installed outside DotForge

The first load after you add the tool to Tools does the whole adoption, unasked:

- It links XDG to the existing data and leaves the variable unset (choice 1).
- It copies the seeds.
- It runs the setup script. delta adds an include to your global git config. claude-code merges its
  settings into `settings.json`. btop copies themes into the manager's folder. television downloads
  channels for up to 60 s. broot spawns itself to write its install state.

Variables and links:

- A variable set outside DotForge is kept with a status note.
- A variable that points at a missing folder makes the check incomplete. The tool is never
  recorded and is probed again on every load, forever.
- **Partial link failure** (code reading, no test): one link is made, another fails. The entry is
  recorded as `linked`. On the next load the tool is owned, so the failed key is never retried, and
  its variable is set to the XDG path, which hides your native data.

Companions that assume DotForge's variable break when choice 1 leaves it unset:

- `Tools/rustup.ps1:4` runs `Join-Path $Env:CARGO_HOME 'bin'`, which throws when `CARGO_HOME`
  is linked, so the tool is Failed.
- bun adds nothing to PATH.
- Without Developer Mode, starship's single-file link waits, so the theme never applies.

#### C. Uninstalled, with leftovers

- **Nothing is reconciled until a reinstall or `Remove-DFTool`.** A tool that isn't installed is
  `Unchecked`. Its ownership entry, links, setup-state entry and desktop values all stay.
- **A reinstall doesn't re-seed.** `Remove-DFTool` keeps `setup-state.json` on purpose, so a
  reinstall never re-seeds files you deleted. ripgrep and wget then fail, because
  `RIPGREP_CONFIG_PATH` and `WGETRC` point at missing files. delta's include is never added back.
- **A leftover variable redirects the reinstall.** A variable pointing at a missing folder is kept,
  and the reinstall writes there instead of XDG.
- **The install environment is built before the existing-data check.** A tool that is Missing at
  load is never checked. So the installer fills XDG while native data exists, and the check after
  the install finds content in both places: Conflict.

#### D. Restore

If `$XDG_STATE_HOME\dotforge` comes back with the restore:

- `setup-state.json` skips every setup step, so no seeds are copied and ripgrep errors on every
  search.
- `clean` entries turn the existing-data check off.
- `linked` entries carry the old machine's absolute paths.
- `desktop-env.json` lets `Remove-DFDesktopEnv` remove values DotForge never wrote on this machine.

If it doesn't come back:

- Every setup step runs again in the first shell.
- Restored XDG content meets native defaults that tools wrote before XDG was set, which gives a
  Conflict.
- The resolver's default (Adopt) keeps the native copy, which is the wrong one after a restore.

Either way:

- delta's include can land in a git config file that chezmoi manages. The next `chezmoi apply` then
  reverts it, while `setup-state.json` still says it's done.

### Package-manager updates (P5)

| Risk | Tools | Severity |
|---|---|---|
| scoop's `env_set` rewrites variables on every install, update and reset, and deletes them on uninstall. DotForge then keeps scoop's value as "set outside" and never re-checks a `clean` tool, so the tool silently changes folders and its XDG data (Node versions, uv tools and Pythons) is orphaned. A `Set-DFDesktopEnv` Replace is undone by the next `scoop update`. | fnm, uv, bun, bat; rustup and pnpm fix their location at install | high |
| `scoop update` moves its `env_add_path` folders back to the front of the user Path, so scoop's node is in front of fnm's `aliases\default` again for desktop apps. | nodejs, nodejs-lts | medium |
| Setup artifacts inside install folders are lost on update and never redone. | btop themes | medium |
| A link target that moves or vanishes on update: the link is removed with "was X uninstalled?". The tool then falls back to an empty XDG folder, or the data at the new place is hidden. | oh-my-posh themes, bitwarden in scoop's persist folder, any link into a versioned folder | medium |
| Seeds pinned to the tool version at seed time. fzf refuses an unknown option, and the file applies to every fzf call, including Ctrl+R, Ctrl+T and Alt+C. | fzfrc (`--inline-info` is deprecated), fastfetch (`$schema` 2.68.1), mdv and television themes, broot's `installed-v5` | medium–low |
| npm globals live inside the current fnm Node version (there is no `NPM_CONFIG_PREFIX`), so a new default Node drops npm-installed tools from PATH. | inshellisense and every npm-source tool | medium |
| Desktop values are written expanded. After an XDG root or record template changes, DotForge's own stale value counts as yours. | fnm, npm, komorebi, claude-code | medium |
| Updates made outside `Update-DFTool` get no handling at all. | everything | medium |
| An elevated install through RunAs loses the install environment, with no warning. | choco today | low |
| Caches not keyed on the binary. | vivid's `LS_COLORS` | low |

### The three choices today

| Choice | What exists |
|---|---|
| 1. Point at it | Silent. `Set-DFEnv` keeps the variable, the load links native data automatically, and the T-90 guard skips the Path entry. Nothing is recorded. `Set-DFDesktopEnv` asks Keep/Replace on every run and never records Keep. |
| 2. Skip | Only `Tools` / `ExcludeTools`, which travel to every machine and drop the helpers too. The resolver's S only postpones the question. |
| 3. Relocate | Doesn't exist. `-Move` was dropped on 2026-10-25. `-KeepXdg` sets the native copy aside only when XDG already holds content, and refuses while a variable points at it. What is movable lives only in prose (the native guides: "reinstall", "absolute paths"). `xdg.compliance` and `xdg.instructions` are read by no code. |

What choice 3 would take, per record (from the records read-through):

| Takes | Count | Tools |
|---|---|---|
| nothing to relocate | 31 | |
| a variable only | 4 | |
| moving data | 27 | mostly one file or one self-contained folder: bat, lazygit, starship, zoxide, micro, broot, claude-code, fnm, … |
| a reinstall | 8 | bun, cargo, pipx, pnpm, pymanager, rustup, scoop, uv |
| not possible | 4 | btop, choco, dua, winget |
| unclear | 4 | docker, eza, gh, mise |

Two smaller findings:

- `xdg.native: []` has four meanings today:
  - the default is the XDG location;
  - no default exists;
  - the natives are listed file by file;
  - a seed target.

  An adopt step can't tell "nothing to adopt" from "adopt per file".
- Exporting `XDG_*` can move a default-method tool with no check. gh and mise are candidates; this
  is unverified.

### State files today

| File | Holds | Problem |
|---|---|---|
| `ownership.json` | how (`clean` / `linked`) and links | How DotForge came to own the tool, not your choice. `clean` is a permanent snapshot, never re-checked. Absolute machine paths. |
| `setup-state.json` | that setup ran, plus opaque actions | A corrupt file reruns every setup, and `Complete-DFToolSetup` then overwrites the other tools' entries **(checked: `Get-DFToolSetupState.ps1:44-48`, `Complete-DFToolSetup.ps1:52-61`)**. No code reads the actions. `Remove-DFTool` keeps the file. |
| `desktop-env.json` | values DotForge wrote | Keep is never recorded. A restored copy removes values DotForge didn't write on this machine. |
| session env state | Written / Kept | lives for one session only |
| `role-state.json`, `nerd-font.json`, `banner.json`, caches | | written by loads; missing from safety.md's "Files DotForge writes" |

None of them records your decision, the source or manager, the tool's version at setup, or which
machine it describes.

### Bugs found along the way

Each of these can be fixed on its own, now, or folded into T-91.

1. `Tools/node.json:8`: the fnm id `lts` can't be installed. The tests mock it as a success.
2. `Set-DFDesktopEnv` adds fnm's `aliases\default` to the user Path without checking that it exists.
3. A corrupt `setup-state.json` reruns every setup and drops the other tools' entries.
4. `Install-DFTool` discards post-install warnings and reports Installed for a tool in Conflict.
5. carapace overwrites specs you edited; its own comment says it doesn't.
6. `Tools/rustup.ps1` throws when `CARGO_HOME` is linked (code reading).
7. A partial link failure hides native data on the next load (code reading, no test).
8. The `ifFree` alias cache is keyed on the PATH string, so it misses a program a manager drops into
   a folder already on PATH (scoop shims). The DotForge alias then shadows the new program.
9. claude-code reasserts DotForge's theme over yours and installs plugins during a load.
10. fnm's multishell junctions pile up (119 here).
11. The pickers run managers outside `Invoke-DFManagerCommand`.
12. `Set-DFDesktopEnv` acts on tools in Conflict or Blocked.
13. The T-90 guard compares strings, not links, and checks the shell's value before this run's
    plan.
14. Docs are out of date:
    - `safety.md` (no network while registering; the "Files DotForge writes" table);
    - `getting-started.md:28`;
    - `Register-DFTool`'s help, lines 37-38;
    - the setup spec's "not yet implemented" status;
    - the link spec's `links.json`.

## A direction to discuss

This is a proposal, not a decision: it shows how the pieces could fit. The decisions below come
first.

### Three phases, one record per tool

1. **Converge.** Converging is explicit, and it is the only place first-time work runs. One
   command brings a tool to the fresh-PC end state from any starting point: `Install-DFTool` for a
   missing tool, and the same step for one that's installed but not yet DotForge's. In order:
   1. Decide where its files go. Fresh: XDG. Existing data or variable: your choice 1, 2 or 3, from
      config or asked once.
   2. Set the install environment and install, if the tool is missing.
   3. Put the locations in place: variables, links (choice 1), a move or a reinstall (choice 3).
   4. Seed and run setup, as typed actions with what's needed to undo them.
   5. Write desktop variables and Path entries, where the record declares them.
   6. Verify: fnm has a default Node, the desktopPath folder exists, the tool runs.
   7. Write the record of all this.
2. **Session.** Every load applies only cheap things. It reads the config and the per-tool records
   once, then:
   - sets variables from the recorded locations, with no probing;
   - defines aliases, functions, wrappers, completions and key handlers.

   Each remaining spawn or import is a documented exception: fnm env, oh-my-posh init, mise,
   inshellisense, the module imports, the banner. No folder creation, links, setup-state reads,
   registry reads or file deploys. Desktop notes move to when the status is read.
3. **Maintain.** After an update, re-verify what depends on the tool's version or location. It
   can be triggered by:
   - `Update-DFTool`;
   - the pickers, routed through `Invoke-DFManagerCommand`;
   - a DotForge module update;
   - a cheap per-load fingerprint check: the executable's path, size and time against the record.
     This catches `scoop update` run directly.

   On a trigger it re-checks links, re-checks variables a manager rewrites against the record,
   redeploys DotForge's own files, checks version-pinned seeds and refreshes caches. A repair that
   touches nothing of yours runs by itself. Anything that would touch your data asks, or becomes a
   status item.

### The record: what DotForge decided and did

One machine-local file replaces `ownership.json`, `setup-state.json` and `desktop-env.json`. Per
tool, it holds:

- the machine;
- the source or manager;
- the executable's fingerprint;
- your decision (fresh, follow, skip or relocated);
- the locations (key → path, and how: variable or link);
- typed artifacts: seed (path, hash), link, desktop variable, desktop Path entry, git include, JSON
  merge, install state.

A record from another machine is ignored. Typed artifacts give teardown and purge for free (T-38,
T-56).

A manager plugin can say which variables a package sets: scoop's installed `manifest.json` holds
`env_set`, read through a function in `scoop.manage.ps1`. Then P5 is handled generically, with no
tool names in core.

### Records gain adopt facts

Each location key gets a relocate kind: `move`, `move-then-fixup` (fnm: re-create the default
alias), `reinstall` (inventory through the manager's `list`), `baked` (fixed at install) or `none`.
Core implements choice 3 from those, and only where the record says it's safe. `xdg.native: []`
gets one meaning.

### Three shapes this could take

| Approach | What | For | Against |
|---|---|---|---|
| **A. Record + converge command** (recommended) | The three phases above. Sessions apply from the record and never adopt. | Meets P1–P5 directly. One home per rule. Restores and second machines become explicit. | The largest change: install, ownership, setup and desktop all move behind one step. |
| B. Keep lazy first activation, add a gate | Today's flow, but a load only *reports* a tool that needs first-time work, and a command runs it. | Smaller. Keeps today's code paths. | State stays split. Updates and restores are still unhandled. Choice 3 still has no home. |
| C. Desired-state reconcile | A generalization of A: records describe the whole end state, and a plan/apply engine diffs it against the machine for every tool, every time you run it. | The most uniform. `-WhatIf` shows every difference. | More machinery than one user needs today. A can grow into it. |

### Rough order of work, under A

1. Fix the bugs above. They're small, and some (fnm's `lts`, setup-state corruption) undermine
   any design.
2. The per-tool record and the converge step, starting with fresh installs (P1), then taking
   ownership of installed tools (choices 1 and 2).
3. The session diet (P3, P4): remove first-time work from the load path, then document each
   exception that remains.
4. Maintain (P5): the fingerprint, post-update re-verification, and routing the pickers.
5. Choice 3: relocate kinds in records, then move and reinstall.

## Decided (2026-11-06)

Your answers to the questions below. Together they choose approach A.

1. **A tool that isn't set up loads its helpers only.** That means aliases, functions and
   completions. The load sets none of its location variables and writes nothing: no links, seeds
   or setup. The tool keeps using its files where they are now. The status says it isn't set up
   and names the command that sets it up.
   **Changed 2026-12-26:** such a tool isn't loaded at all (D6 in `2026-12-24-tool-setup-design.md`).
2. **Your choice lives in both places.** `config.psd1` may hold your intent: a default policy,
   plus per-tool overrides such as `fnm = 'Follow'`. A restore then converges unattended in the
   same way. The machine-local record holds the result. With no intent set, an interactive run
   asks once and records the answer locally; `-UseDefaults` applies the safe default.
3. **Updates made outside DotForge: detect and repair at load.** Each load compares every tool's
   resolved executable (path, size, time) with the record. Only when it changed does that load
   re-verify the tool and repair what is DotForge's. Anything that touches your data becomes a
   status item. This is a documented exception to P4; it fires once per update. `Update-DFTool` and
   the pickers re-verify right after they run.
4. **Choice 3 may move data, where a record declares how.** Every location key declares its kind:
   - `move`: a verified copy, then the old copy renamed aside, never deleted;
   - `move + fixup`: a move, then declared fix commands (fnm: re-create the default alias);
   - `reinstall`: list what's installed through the manager, reinstall into XDG, and leave the
     old copy for you;
   - `none`: choice 3 isn't offered.

   A running tool blocks a move. This reverses "DotForge never moves data" (2026-10-25).
5. **A source that sets the tool's own location variable ranks last.** This is generic: the manager
   plugin reports it (for scoop, from the bucket manifest's `env_set`), and the reason is shown. If
   you name that source anyway, converging records choice 1 ("follow the manager"), so the
   manager's value is expected and is never a conflict.
6. **DotForge's own deployed files are DotForge's, tracked by hash.** That covers carapace specs,
   delta's theme and btop's themes. They are written when converging, and refreshed only when
   DotForge or the tool updates, never on a plain load. A copy you edited is kept, with a note that
   a newer version exists. Your customizations go in separate files.
7. **Desktop config is part of converging.** A tool's declared desktop variables and Path entries
   are written in the same step, and listed in the plan before you confirm. An existing different
   value is yours and goes through the same choice 1, 2 or 3, recorded so you're never asked again.
   A config switch turns desktop writes off.
8. **`Install-DFTool` does it all.** It installs a missing tool and takes ownership of an
   installed one. `-Missing` works as today. A new `-Pending` covers every requested tool that
   isn't set up yet (after a restore, say). `Repair-DFTool` re-verifies by hand, with the same code
   a load runs after an update. `Resolve-DFToolConflict`, `Invoke-DFToolSetup` and
   `Set-DFDesktopEnv` fold into these.

## Decisions for you

The questions as asked, kept for the record. They're ordered by how much they shape the design.

1. **A requested tool that's installed but not yet DotForge's:** what does a load do with it?
   Options: load only its helpers, with nothing durable written; leave it unloaded until it's
   converged; or keep today's automatic first activation.
2. **Where your per-tool choice lives:** in `config.psd1`, so it travels with chezmoi and a restore
   re-applies it unattended; only on the machine, asked again on each one; or both (config holds a
   policy, the machine record holds the result).
3. **Updates made outside DotForge:** detect them at load with a cheap fingerprint and repair
   automatically (a documented exception to P4); handle them only through `Update-DFTool` and a
   maintenance command; or both.
4. **Choice 3:** may DotForge move data again, where a record declares the key movable? This
   reverses "DotForge never moves data" (2026-10-25).
5. **scoop's `env_set` tools** (fnm, uv, bun, bat): avoid scoop for them in the records, so every
   fresh PC has one layout; or follow scoop's layout as a recorded choice 1.
6. **DotForge's own deployed files** (carapace specs, delta's theme, btop themes, starship's palette
   copy): DotForge-owned and refreshed on converge and on updates (your edits go elsewhere); or
   seeds, copied once and yours after.
7. **Desktop config during converge:** always part of the step, where the record declares it; or
   opt-in per tool, as today.
8. **The command:** `Install-DFTool` also takes ownership of installed tools; or a separate command
   for that.
