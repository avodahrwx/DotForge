# Slice 2: setting a tool up with `Install-DFTool` (T-91)

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to work through the
> tasks. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** one command takes a tool from any starting point to fully set up, shows everything it will
change first, and asks once.

**Status:** agreed 2026-12-28: S1 to S4 are decided. Nothing is built. Spec:
`docs/superpowers/specs/2026-12-24-tool-setup-design.md`.

## What you'll notice

- `Install-DFTool` also works on tools that are already installed. Today it says "nothing to install".
- It looks for existing data **before** installing, and asks what to do with it.
- The plan lists every change: packages, links, files, git config lines, desktop variables, Path entries.
- `Install-DFTool -Pending` finishes every tool that isn't fully set up.
- A tool you install by name stays, and loads in every shell, even if it isn't in `Tools`.
- If a tool needs one more step before it's usable, `Install-DFTool` offers to do it. If it can't, the tool
  still loads and is flagged `needs-action`.
- Two new config keys: `ExistingData` and `DesktopConfig`.

A run could look like this (the wording may change):

```text
> Install-DFTool -Pending
bat: your config is in C:\Users\you\AppData\Roaming\bat (3 files, 2026-10-02).
  [F]ollow it there, [S]kip bat, or Enter for not now: f

bat       link    ~\.config\bat -> C:\Users\you\AppData\Roaming\bat
delta     file    ~\.config\delta\catppuccin.gitconfig
          change  adds an include.path line to your global git config
komorebi  desktop KOMOREBI_CONFIG_HOME = C:\Users\you\.config\komorebi
Set up 3 tools as shown? [y/n] (Enter: y)
```

**What doesn't change yet:** a shell load still sets tools up as it does today, so `-Pending` usually
has little to do. That stops in slice 3. The old commands also stay until then.

## Checked for this plan

| Question | Result |
|---|---|
| Can the setup code load only when it's needed? | Yes. A small test module did it with nothing left behind, and `-WhatIf` still reached the inner steps. Loading 73 KB of similar code took about 50 ms, or 285 ms the first time. A shell load pays nothing |
| Can every step follow the package install directly? | No. fnm's check needs a default Node, and Node is installed later in the same run, by fnm (S2, S8) |
| What happens to a tool that isn't in `Tools`? | It's installed into its own default folders, then set up for the XDG folders in that shell only (S1) |
| Does adding Python's `Scripts` folder fix T-92? | Not for uv's Python, which is what this PC has (S4) |
| Does `fnm install --lts` leave a default Node? | Yes, with fnm 1.39.0 in an empty folder: the path fnm's check tests appears, and its `node` runs. It also comes back when Node is installed but the default was removed, so the `finish` step fixes that too (S2) |
| Can the build and test tools handle a `Setup/` folder? | Partly. The bundle rightly leaves it out and stays valid, and dev builds and releases include it. The test loader, the build scripts' file list, the docs sandbox and three test files that scan the source folders miss it (task 2) |

S1 is in the spec as D25 and D26, and S2 as D29.

## Decisions

*Selected* is your decision. *Proposed* is my choice, and stands unless you object.

| # | Decision | Status | Choice |
|---|---|---|---|
| [S1](#s1-a-tool-that-isnt-in-tools) | A tool that isn't in `Tools` | Selected (2026-12-26) | Set it up and load it in every shell |
| [S2](#s2-when-a-verify-check-fails) | When a `verify` check fails | Selected (2026-12-28) | Finish it in the same run, else load and flag it |
| [S3](#s3-one-delivery-or-two) | One delivery or two | Selected (2026-12-28) | Two |
| [S4](#s4-pythons-scripts-folder-t-92) | Python's `Scripts` folder (T-92) | Selected (2026-12-28) | Leave it out, solve it with T-97 |
| [S5](#s5-what-a-load-does-with-partial-and-skipped-tools) | What a load does with partial and skipped tools | Proposed | Doesn't load them, from now on |
| [S6](#s6-what-enter-does-when-asked-about-existing-data) | What Enter does when asked about existing data | Proposed | Not now: nothing changes |
| [S7](#s7-naming-a-tool-you-skipped) | Naming a tool you skipped | Proposed | Asks again |
| [S8](#s8-the-order-of-steps-across-tools) | The order of steps across tools | Proposed | Set up after each stage, verify at the end |
| [S9](#s9-showing-what-a-setup-script-will-change) | Showing what a setup script will change | Proposed | A description in the tool's record |
| [S10](#s10-how--pending-finds-work) | How `-Pending` finds work | Proposed | It builds the same plan |
| [S11](#s11-a-variable-the-installer-sets) | A variable the installer sets | Proposed | Look again after installing |
| [S12](#s12-where-the-code-lives) | Where the code lives | Proposed | Its own folder, loaded on use |

### Selected

#### S1. A tool that isn't in `Tools`

`Install-DFTool glow` works even when `glow` isn't in your `Tools` setting. Today DotForge then
configures it for the current shell only, so its files end up in two places.

| Option | Pros | Cons |
|---|---|---|
| A. Install it, but don't set it up or load it | The config stays the full list | Keeping the tool takes two steps |
| **B. Set it up, mark it `manual`, and load it in every shell** (selected) | One command does everything, and nothing is half managed | The next PC doesn't get it unless you add it to `Tools` |
| C. Offer to add it to your config file | One command, and the config stays right | DotForge edits a file you own |
| D. Keep today's behavior | No change | The tool's files end up in two places |

**Why B:** your model: the config says what you asked for, and DotForge's record says what you have. I had
recommended A, which treated the config as both. The summary says the tool isn't in `Tools`, so you can add
it for your next PC.

Slice 2 writes the mark and loads `manual` tools. Two parts of your model come with slice 3, because they
change what a load does: a tool deleted from the config keeps loading, and `Sync-DFTool` matches a PC to
the config.

#### S2. When a `verify` check fails

The spec said the tool is then `partial` and isn't loaded. For fnm that's a trap: its check fails until
a default Node exists, you install Node through fnm, and fnm wouldn't be loaded. Your idea fixes it in
two ways. The options and details are in the spec (D29 and "Setting a tool up").

1. **Finish it in the same run.** The check can name what's missing. For fnm, `Install-DFTool` offers to
   install Node through fnm, as part of the same plan. You can decline only that step.
2. **Flag what's left.** If you decline, the step fails, or only you can do it, the tool is `needs-action`.

| State | Meaning | Loaded | Shown |
|---|---|---|---|
| `ready` | Set up, and its checks pass | Yes | Nothing |
| `needs-action` | DotForge's part is done, but a check fails | Yes | What to do |
| `partial` | One of DotForge's steps failed | No | The failed step |
| `skipped` | You told DotForge to leave it alone | No | Nothing at load |

#### S3. One delivery or two

The finished feature is the same either way. The question is whether you get it, and try it, in one go.

| Option | Pros | Cons |
|---|---|---|
| **A. Two deliveries, each merged on its own** (selected) | The riskier half, which handles your existing data, gets its own trial. A problem is easier to find | Two rounds of trying it out |
| B. One delivery | You try it once | It arrives later, and a problem in either half holds up everything |

After part 1, `Install-DFTool` handles existing data, packages, links, config files, setup scripts and
`-Pending`. Until part 2 you still run `Set-DFDesktopEnv` yourself, and there are no checks or
`needs-action` state: fnm behaves as it does today. Part 2 adds all of that.

#### S4. Python's `Scripts` folder (T-92)

The spec has slice 2 add this folder to the Path. On this PC that wouldn't help. uv installed Python, and
each Python version has its own `Scripts` folder, so no single entry stays right. Those Pythons are also
marked as managed by uv, which tells `pip` to refuse to install into them.

| Option | Pros | Cons |
|---|---|---|
| **A. Leave it out, and solve it with T-97** (selected) | T-97 decides which Python you and DotForge's tools use, which is the real question | `pip` stays off the Path until then. `uv pip` and `uv tool install` work today |
| B. Add the folder of the current version | `pip` is found | Wrong after the next Python version, and `pip install` would still refuse |
| C. Add it only for Pythons not from uv | Helps those installs | The same version problem, and it doesn't help this PC |

**Why A:** the Path entry treats the symptom. T-92 stays in `TODO.md` with these findings.

### Proposed

#### S5. What a load does with partial and skipped tools

| Option | Pros | Cons |
|---|---|---|
| **A. Doesn't load them, from this slice on** (proposed) | `Skip` works at once. A failed setup isn't retried in every shell | One part of slice 3's behavior arrives early |
| B. Ignores both until slice 3 | The load doesn't change at all | You answer `Skip` and the next shell loads the tool anyway |

**Why A:** only the new command writes these states, so nobody's shell changes until they use it. A
partial tool gets one line at load naming the failed step. A skipped one is silent.

#### S6. What Enter does when asked about existing data

| Option | Pros | Cons |
|---|---|---|
| **A. Not now: nothing changes, and it asks next time** (proposed) | A stray Enter can't move or hide anything | One more keypress for the usual answer |
| B. `Follow` | Fast, and matches `Resolve-DFToolConflict` today | When both places hold data, it sets the XDG copy aside. After a restore, that's the one you want |

**Why A:** the safe answer should be the easy one. Tools you leave for later are listed at the end.

#### S7. Naming a tool you skipped

| Option | Pros | Cons |
|---|---|---|
| **A. `Install-DFTool rustup` asks again; `-Pending` and `-Missing` leave it alone** (proposed) | Naming the tool is a clear sign you changed your mind | None found, apart from the extra question |
| B. Refuse until the record is cleared | `Skip` is firm | Needs another command to undo it |

If your config says `rustup = 'Skip'`, the command says so and stops. Pass `-Existing` to override it.

#### S8. The order of steps across tools

| Option | Pros | Cons |
|---|---|---|
| **A. Set each stage's tools up before the next stage installs; run every `verify` at the end** (proposed) | fnm is ready when Node installs. fnm's check runs after Node exists | A failure can stop later stages, as a failed install does today |
| B. Install everything, then set everything up | Simpler | Node would be installed before fnm's folder is set, so it lands in the wrong place |

#### S9. Showing what a setup script will change

Links and files are declared, so the plan can list them. Eight tools also run a setup script, and the
plan can't see inside it.

| Option | Pros | Cons |
|---|---|---|
| **A. A `setup.changes` list of short descriptions in the tool's record** (proposed) | Small change. A test requires one for every script | The text can drift from what the script does |
| B. Replace the scripts with declared steps | The plan is always exact, and each step can be undone | New step types for git config, JSON, downloads and commands, some used by one tool |
| C. Scripts get a preview mode | Exact | Eight scripts to rewrite, and each can get the preview wrong |

**Why A:** it tells you what you need before saying yes. B is worth another look with teardown (T-38).

#### S10. How `-Pending` finds work

| Option | Pros | Cons |
|---|---|---|
| **A. Build each tool's plan; a tool with an empty plan is done** (proposed) | One piece of code decides what `-Pending` finds, what `-WhatIf` prints and what runs. New steps are found too (D24) | A change inside an existing setup script isn't noticed |
| B. Compare a version number per tool | Would notice script changes | Someone must remember to raise it |

A step in the record counts as done **even if you later removed what it made**. A seeded file you deleted
on purpose doesn't come back.

#### S11. A variable the installer sets

Scoop's fnm, for example, sets `FNM_DIR` itself.

| Option | Pros | Cons |
|---|---|---|
| **A. After installing, look at your user environment again. If the tool's variable is now set there, record `Follow`** (proposed) | Works for every package manager, with no code per manager | Found only after the install, so the plan can't show it |
| B. Read each manager's package files first | The plan can show it | Code per manager, which only scoop has today |

**Why A:** the sources known to do this are already ranked last with a warning (D10). B can come with
slice 4, which needs it to explain a rewritten variable.

#### S12. Where the code lives

| Option | Pros | Cons |
|---|---|---|
| **A. A `Setup/` folder that `Install-DFTool` loads when it runs** (proposed) | No cost for a shell load, and it can use DotForge's internal functions | About 50 ms per run of the command. A new kind of folder to document |
| B. In the startup core | Nothing new | Every shell pays to load code it rarely uses |
| C. In an on-demand module | An existing pattern | Those modules can't see the internal functions that installing needs |

The steps `Resolve-DFToolConflict` and `Set-DFDesktopEnv` use today move there too, and both commands use
them from there until slice 3 removes them.

## Code

| File | Role |
|---|---|
| `Setup/Get-DFToolSetupPlan.ps1` | Look: what one tool still needs, as a list of steps. Changes nothing |
| `Setup/DFSetupChoice.ps1` | Choose: the config's intent, `-Existing`, or a question |
| `Setup/Invoke-DFToolSetupPlan.ps1` | Place, Configure, Desktop: runs the steps and records each one |
| `Setup/Test-DFToolVerify.ps1` | Verify, and the `finish` step (part 2) |
| `Setup/Write-DFToolSetupPlan.ps1` | prints the plan and the summary |
| `Setup/DFDesktop*.ps1`, `Setup/DFSetAside.ps1` | moved from `Modules/DotForge.Helpers/Private/` |
| `Public/Install-DFTool.ps1` | split into named steps; gains `-Pending` and `-Existing` |
| `Private/Invoke-DFInstallPlan.ps1` | sets a stage's tools up before the next stage |
| `Private/Get-DFInstallEnvironment.ps1` | uses the tool's choice, not its status in the session |
| `Private/Invoke-DFSessionActivation.ps1` | leaves partial and skipped tools alone (S5), loads `manual` tools (S1), and shows what `needs-action` tools need (S2) |
| `Shared/DFMachineRecord*.ps1` | writes `state`, `requestedBy`, `source`, and the `deployed` artifact type |

An entry written by slice 1 has no `state`. It counts as `ready` when its setup is finished.

## Global constraints

- Nothing on disk or in the registry changes under `-WhatIf`, or before the one confirmation.
- A choice that needs you is never guessed. With no one to ask, the tool is reported and left alone.
  The exception is `-UseDefaults`, which follows D2.
- Whatever already exists is yours: DotForge records and removes only what it made.
- Each step is recorded as soon as it succeeds, so an interrupted run can continue.
- `SkipSetup` keeps its meaning: no files or script for that tool, and it still counts as ready.
- No tool or manager name in core code.
- No test runs a real package manager or touches the real user environment.
- A shell load is no slower than before this slice, measured with the same 10 tools as in slice 1.

## Tasks

### Task 1: Settle the design

- [x] Put your answers into this plan
- [x] Update the spec for S1 (D25 and D26)
- [x] Update the spec: S2 (D29 and step 7), S4 (T-92), and add T-92's findings to `TODO.md`
- [x] In an isolated folder, run the real fnm and install Node with it. Check that a default
  Node exists afterwards, which S2's `finish` step and S8 depend on
- [x] Check that `Get-DFTestModuleFile`, the bundle and the publish script handle a `Setup/` folder

### Part 1: existing data, installing and files

#### Task 2: The plan for one tool

- [x] Create `Setup/` and move the set-aside steps there, with `Resolve-DFToolConflict` unchanged for users
- [x] Add `Setup/` to `Get-DFTestSourceDir`, `Get-DFSourceFile`, `New-DFDocModuleCopy` and the tests that list the
  source folders by hand (`DFSessionConfig`, `ModuleState`, `TabCompletionRole`); have those use `Get-DFTestSourceDir`
- [x] Build the plan: links, folders, seeds, script changes, and what the record says is done
- [x] Add `setup.changes` to the schema and to the eight tools with a script; a test requires it
- [x] Try it: print the plan for all your tools, read-only

Result (2026-12-28): with the user's config, all 46 installed tools were planned in 0.2 s. 43 need nothing; the
other three appeared only because the trial used a copy of the state folder. With an empty record, five tools ask
about existing data and none is planned without asking.

#### Task 3: Choosing

- [x] Add the `ExistingData` config key and the `-Existing` answer, with checks for wrong tool names and values
- [x] Ask with paths, sizes and dates; offer `KeepXdg` only when both places hold data
- [x] With no one to ask, report a gap; with `-UseDefaults`, follow D2

Result (2026-12-28), tried on this PC with an empty record: five tools ask, each within half a second. `-UseDefaults`
settles three; zoxide and claude-code stay open because both places hold data.

- `KeepXdg` for a tool with no XDG copy means `Follow`, so `'*' = 'KeepXdg'` in the config suits a restore.
- `ExistingData` is checked when `Install-DFTool` runs, not when a shell starts, since nothing else reads it.
- Counting stops at 20,000 files, and then no date is shown.
- `Install-DFTool` gets the `-Existing` parameter in task 5, with the code that uses it.

#### Task 4: Running it

- [x] Run Place and Configure, recording each step; a failure records `partial` with the step's name
- [x] Set tools up between install stages, with their variables set for the manager's command
- [x] Look for variables the installer set (S11)
- [x] Test each step failing once: a second run finishes the job

Result (2026-12-28): each kind of step was made to fail once, and a second run finished the job. This PC's tool list
was set up in a sandbox with its own home, AppData, XDG and git config: 28 tools had something to do, all ended ready, and the
second plan was empty. Two setup scripts were left out (inshellisense, claude-code). Nothing real changed.

- A tool that was already set up stays `ready` when a step a newer DotForge added fails. `-Pending` offers it again.
- When an installer sets the tool's variable but the XDG folder holds data too, the tool is left with an open question.
- A tool that is installed but can't be set up is reported as `NotSetUp`, and the tools that need it are skipped.
- A package manager's command now keeps a location variable you set yourself, instead of getting DotForge's.
- Task 5 must print the new results in the summary, and clear a removed tool's state in `Remove-DFTool`.

#### Task 5: The command and the load

- [x] Split `Install-DFTool` into named steps; add `-Pending` and `-Existing`; one plan and one confirmation
- [x] Write `requestedBy`, and load `manual` tools in every shell (S1). Test that a second shell gets them, and
  that `Remove-DFTool` ends it
- [x] Leave partial and skipped tools out of the load (S5), and show both in `Get-DFToolStatus`
- [x] Test the spec's matrix: fresh, native data, your variable, both places, leftovers, another PC's record
- [x] Update the guide (with the `ExistingData` key), examples and changelog; rebuild the generated files; run the
  full suite; measure a load
- [x] Merge to `main` and push, with CI green

Result (2026-12-29): `Install-DFTool -Pending` set up this PC's tool list in a sandbox: 28 tools, then nothing left to do.
Nothing real changed. A shell load takes as long as before (median 7.7 s before, 7.9 s after; six runs each, varying by more
than a second).

- A question is asked before the package plan is final. A tool you leave for later, or skip, isn't installed, and neither is
  what needs it. These show as `Undecided` and `Skipped`.
- `-Existing` works with tool names only, not with `-Pending` or `-Missing`.
- `-Pending` leaves skipped tools alone, except when `Skip` came from the config and the config now says something else.
- A partly set up tool that was uninstalled shows as `Missing`, so `-Missing` brings it back.
- Only `Install-DFTool` reads `ExistingData`. A load still follows existing data by itself until slice 3.
- With a damaged `tools.json`, `Install-DFTool` installs nothing and names the file, as the spec says.
- `tests/ModuleState.Tests.ps1` now rejects two files that define the same function: that hid a bug here.

### Part 2: desktop config, deployed files and checks

#### Task 6: Desktop config

- [x] Move the desktop steps to `Setup/` and add them to the plan and the run
- [x] Add the `DesktopConfig` key. A variable with a different value is kept, and the plan says so
- [x] Test through the redirected registry key only

Result (2026-12-29): in a sandbox with a scratch registry key, `Install-DFTool -Pending` set up 28 tools, wrote four
variables and fnm's `PATH` folder, then had nothing left to do. The real user environment didn't change.

- `Install-DFTool` never asks where a `PATH` folder goes: it adds it at the end, and the plan names the copy desktop apps find
  first. `Set-DFDesktopEnv` still asks, until slice 3.
- A variable isn't written when the tool follows existing data, or when the user set it in the shell: desktop apps would look
  somewhere the shell doesn't.
- What DotForge wrote and the user removed isn't written again. The status note then names `Set-DFDesktopEnv`.
- `DesktopConfig = $false` also stops the status notes about desktop apps.
- Tools that are already set up show their missing desktop settings under `-Pending`.

#### Task 7: Deployed files and `verify`

- [x] Declare the files DotForge deploys (carapace's specs, delta's and btop's themes) and record their hashes
- [x] Until slice 3, let the load keep refreshing carapace's and delta's copies as it does now
- [x] Add `verify` to the schema, with paths only and an optional `finish`; add fnm's check; run all checks at the end
- [x] Offer the `finish` step before the plan is shown, and include it in the plan. It installs from the named
  source even when the tool is already there from another one (Node from winget doesn't give fnm a default). Test it accepted, declined,
  failing, and with no one to ask
- [x] Record `needs-action`, load those tools, and show the message at load and in `Get-DFToolStatus`. Test that
  it goes away once the path exists, and that `-Pending` offers the step again

Result (2026-12-29): in a sandbox with a pretend Node install, `Install-DFTool -Pending -UseDefaults` added Node through
fnm to the plan, set up 29 tools, then had nothing left to do.

- Such a tool's `State` in `Get-DFToolStatus` stays `Active`, because it is loaded. `NeedsAction` holds the message, and
  `-NeedsAction` lists those tools.
- The fix isn't offered when `ExcludeSources` or `IncludeSources` rules its source out.
- A check follows the tool's own variable when you set it elsewhere, and a link whose target is gone counts as missing.
- btop's theme files go beside `btop.exe`, so `setup.deploy` also knows `${EXECUTABLE_DIR}`.
- Until slice 3 a load still overwrites an edited copy of carapace's and delta's files; `Install-DFTool` keeps it.

#### Task 8: Finish

- [x] Update the guide, `writing-a-tool.md` and the changelog; rebuild the generated files
- [x] Run the full suite and measure a load; merge, push, and check that CI is green

### Task 9: Try it on your PC

You run this, or ask me to. It changes your installed DotForge.

- [x] Finish slice 1's trial first, so a problem can be traced to one slice
- [x] Install the dev build, run `Install-DFTool -Pending -WhatIf`, and read the plan before running it

Result (2026-12-29): CI passed on `c0ce83f`. A load took about 2.2 s, against 2.4 s before part 2. With the dev build
installed, `Install-DFTool -Pending` recorded carapace's 18 files and delta's one, and changed nothing else: not those
files, the user environment or the global git config. A second run had nothing left to do, and a new shell loaded 46
tools with none needing action. Accepting, declining and failing the `finish` step were tested only with a pretend
package manager, because fnm already has a default Node on this PC.
