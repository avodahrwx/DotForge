# One setup step for every starting point (T-91)

**Status:** draft for review, 2026-12-24. No code yet. Builds on the analysis
(`2026-11-06-install-session-separation-analysis.md`), whose eight decisions are settled and not
reopened here. Four questions for you are at the end.

## Why

Installing a tool and starting a shell share one code path today. First-time work (links, seeds,
setup scripts) runs in whichever shell loads the tool first, desktop config is a separate command
nobody calls, and nothing reacts to an update. So two PCs, or one PC before and after a restore,
end up in different states.

## In short

- **Setting a tool up is explicit.** `Install-DFTool` takes a tool from any starting point to the
  same end state: installed, in its place, configured, desktop config written.
- **A shell load applies, and never sets up.** A tool that isn't set up still gets its aliases,
  functions and completions, and `Get-DFToolStatus` says how to finish it.
- **One record per tool** says what DotForge decided and did on this machine. It replaces
  `ownership.json`, `setup-state.json` and `desktop-env.json`.
- **An update is noticed at the next load**, once, and only DotForge's own pieces are repaired.

## Goals

- A fresh PC, an already installed tool, leftovers of a removed tool, and a restore all end in the
  same state, or in one you chose and DotForge recorded.
- A load writes nothing outside its caches, except the repair after a detected update.
- Re-running any setup is safe: finished steps are recognized and skipped.
- Moving from today's three files needs nothing from you, and no tool you use now stops working.

## Non-goals

- Pinned runtimes for DotForge's own tools (T-97). The record holds each tool's source, so that
  design can build on it.
- A general plan/apply engine (approach C in the analysis).
- Changing how a source is chosen, beyond decision 5 (sources that set the tool's own variable last).
- Rolling back a package install when a later step fails.

## Anti-goals

- Changing or deleting anything of yours without asking. What was there first stays yours.
- Guessing when a file can't be read. Unknown is never treated as "nothing there".
- A tool name in core code.

## Design

### The record

`$XDG_STATE_HOME\dotforge\tools.json`, one file, read once per load:

```json
{
  "schema": 1,
  "machine": "<hash>",
  "tools": {
    "fnm": {
      "state": "ready",
      "source": "winget",
      "choice": "Fresh",
      "chosenBy": "default",
      "executable": { "path": "…\\fnm.exe", "size": 9123456, "time": 639021 },
      "locations": { "FNM_DIR": { "path": "…\\fnm", "how": "variable" } },
      "artifacts": [
        { "type": "desktopVariable", "name": "FNM_DIR", "value": "…" },
        { "type": "desktopPath", "entry": "…\\fnm\\aliases\\default" }
      ],
      "notes": []
    }
  }
}
```

- **`machine`** is a hash of the Windows `MachineGuid` (`/etc/machine-id` elsewhere). It changes when
  Windows is reinstalled, which a computer name doesn't. A record from another machine is set aside
  as `tools.<date>.json`, and every tool is then not set up here.
- **`state`** is `ready`, or `partial` with the step that failed.
- **`choice`** is `Fresh`, `Follow`, `Skip` or `Relocated`. `chosenBy` is `config`, `asked` or `default`.
- **`artifacts`** are typed: `seed` (path, hash), `deployed` (path, hash), `link`, `desktopVariable`,
  `desktopPath`, `gitInclude`, `jsonMerge`, `script`. Each type has one function that applies it,
  one that checks it and one that undoes it. That gives teardown (T-38) and purge (T-56) their data.
- **An unreadable file** is never overwritten. The load warns once, treats every tool's setup as
  unknown and repairs nothing. `Install-DFTool` refuses, naming the file.
- **Writes** are atomic and merge only the named tools' entries, as `Save-DFToolOwnership` does now,
  so two shells don't lose each other's entries.

### Setting a tool up

`Install-DFTool` runs these steps for each tool. Each checks first and does nothing when it's done.

| Step | What | When it fails |
|---|---|---|
| 1. Look | Is it installed? Is there data at the native or XDG locations, or a variable already set? | stop: nothing changed |
| 2. Choose | Pick `Fresh`, `Follow`, `Skip` or `Relocate` (below) | stop: nothing changed |
| 3. Install | Only when missing, with the tool's location variables set for the manager's command | stop: reported as Failed |
| 4. Place | Create folders and links; set the variables | `partial` |
| 5. Configure | Seeds, DotForge's deployed files, the setup script | `partial` |
| 6. Desktop | The record's desktop variables and Path entries | `partial` |
| 7. Verify | Run the tool record's `verify` checks | `partial` |

Look and Choose come **before** the install. Today the check runs after it, so an installer can
fill the XDG folder while your old data exists, which creates the conflict.

A `partial` tool loads its helpers, like one that isn't set up. Running `Install-DFTool` again
continues from the failed step.

`verify` is a new optional field, needed because "installed" and "working" differ: fnm can be
installed with no default Node.

```json
"verify": [{ "path": "${XDG_DATA_HOME}/fnm/aliases/default", "message": "fnm has no default Node version" }]
```

It checks paths only. A tool that needs a command run to check it does so in its setup script.

### The choice for existing data

| What Look finds | Choice |
|---|---|
| Nothing outside XDG | `Fresh`, never asked |
| Data only at the native location, or a variable you set | your intent, else ask |
| Data in both places | your intent, else ask, showing both paths, sizes and dates |
| A source that sets the tool's own variable, named by you | `Follow` (decision 5) |

- **Follow:** use the data where it is, through a link or your variable. Nothing moves.
- **Skip:** load helpers only, and don't ask again.
- **Relocate:** move it into the XDG folders. Offered only where the record allows it.
- **No one to ask and no intent set:** `-UseDefaults` takes `Follow`. Without it, the tool is
  reported as a gap, as an undecided manager is today.

When both places hold data, `Follow` keeps the native copy and sets the XDG copy aside. After a
restore, the XDG copy is usually the one you want, so that question has a fourth answer, `KeepXdg`.

Intent lives in the config, so it travels with your dotfiles:

```powershell
@{
    ExistingData  = @{ '*' = 'Ask'; fnm = 'Follow'; rustup = 'Skip' }
    DesktopConfig = $true
}
```

### Commands

| Command | Does |
|---|---|
| `Install-DFTool <name>` | installs if missing, then sets up. For a tool that is ready, says so |
| `Install-DFTool -Missing` | as today, plus setup |
| `Install-DFTool -Pending` | every requested tool that is installed but not set up, or `partial` |
| `Install-DFTool <name> -Existing Follow` | answers the choice for this call, and records it |
| `Repair-DFTool [<name>]` | re-verifies now, with the code a load runs after an update |
| `Remove-DFTool` | undoes the artifacts, then removes the entry |

The plan shown before the confirmation lists everything: installs, links, files, git config lines,
desktop variables and Path entries. `-WhatIf` prints the same plan.

`Resolve-DFToolConflict`, `Invoke-DFToolSetup` and `Set-DFDesktopEnv` go away (question 3).

### What a load does

1. Read the config and `tools.json`.
2. For a `ready` tool: set its variables from `locations`, then its aliases, functions, theme and
   completions, and run its companion.
3. For any other installed tool: the helpers only. No location variable is set, nothing is written.
4. Compare each tool's executable with the record. On a difference, repair that tool (below).
5. Print one line when tools aren't set up: `3 tools aren't set up: a, b, c. Run Install-DFTool -Pending.`

Removed from the load: ownership probes, links, seeds, setup scripts, `xdg.dirs`, deployed files, and
the registry reads for desktop notes (those move to `Get-DFToolStatus`).

**Companions need care.** Some assume a variable that a tool that isn't set up won't have
(`Tools/rustup.ps1` reads `$Env:CARGO_HOME`). A companion reads locations through a new
`Get-DFToolLocation -Key CARGO_HOME`, which returns the recorded path, else your variable, else the
native default. A contract test runs every companion with its variables unset.

**What stays, and why it's allowed:** `fnm env`, `oh-my-posh init`, `mise activate`, inshellisense,
module imports and the opt-in banner. Each gets a line in `docs/guide/safety.md`.

### After an update

A load compares path, size and time, resolving scoop's shims the way `Get-DFCachedCommandOutput`
does. That's one file stat per tool. When it differs, once:

- **Repair silently** what is DotForge's: a link that disappeared, a deployed file whose hash is
  still DotForge's, stale caches.
- **Report, never touch,** what is yours: an edited deployed file, a seed, a variable a manager
  rewrote.
- Then store the new executable facts, so it runs once per update.

`Update-DFTool` and the package pickers run the same function straight after they finish, which
means the pickers' manager calls go through `Invoke-DFManagerCommand`.

A manager plugin may define a function that lists the variables a package sets (scoop: `env_set` in
the installed `manifest.json`). Core uses it for decision 5 and to explain a rewritten variable.

### Relocate

Each location key in `xdg.native` can declare how it moves:

| Kind | Steps |
|---|---|
| `move` | copy, compare file count and hashes, switch, rename the old copy aside |
| `move` + `fixup` | the same, then declared commands (fnm: set the default version again) |
| `reinstall` | list what's installed through the manager, install it again in XDG, leave the old copy |
| `none` (default) | not offered, with the reason |

It stops before copying when a process runs from the old location or the disk lacks space. The old
copy is never deleted; the summary names it and its size.

### Moving from today's files

The first load with the new version builds `tools.json` from the three old files, once:

| Today | Becomes |
|---|---|
| ownership `clean` | `ready`, `Fresh` |
| ownership `linked` | `ready`, `Follow`, with its links |
| a setup-state entry | its actions, as artifacts |
| a desktop-env entry | `desktopVariable` and `desktopPath` artifacts |
| a requested, installed tool in none of them | not set up |

Entries whose paths don't exist on this machine become not set up. The old files are renamed to
`*.migrated`, not deleted. If one can't be read, nothing is migrated, the load warns, and tools load
their helpers only.

## Startup cost

One JSON file instead of up to three, one stat per tool, and no probing. The target is no slower than
today, measured before and after with the same 40-tool config. The slice that changes the load doesn't
merge if it's slower.

## Tests

- **A matrix of starting points against end states:** fresh, installed with native data, installed
  with your variable, both places full, leftovers, restored record from another machine. Each must
  end `ready` with the same locations, or in the recorded choice.
- **Every step fails once:** the record says `partial`, and a second run finishes it.
- **Nothing is written during a load:** hash the sentinel folders before and after.
- **Unreadable, empty and other-machine records:** never overwritten.
- **Real argument strings.** The fnm `lts` bug passed because the manager was mocked. A build-time
  check (`build/`, never in the suite) runs the version managers' install commands in an isolated folder.

## Order of work

Each slice is releasable alone.

| Slice | Contents | Breaking |
|---|---|---|
| 1 | `tools.json`: read, write, migrate; typed artifacts. Today's code uses it in place of the three files | no |
| 2 | The setup step in `Install-DFTool`, with `Fresh`, `Follow`, `Skip`, `-Pending`, `verify` and desktop config | no |
| 3 | The lighter load; `Get-DFToolLocation`; the old commands go | **yes** |
| 4 | Updates: detection, `Repair-DFTool`, pickers | no |
| 5 | Relocate | no |

Slice 3 must follow slice 2: until setup is explicit and covers existing data, a lighter load would
leave tools with no way to finish.

T-92 (Python's Scripts folder) becomes a `desktopPath` and `verify` entry in slice 2.

## Questions for you

1. **Can a tool that isn't set up win a role?** For example, bat as the pager before its config
   is in place. I recommend yes: its helpers load, and the role's aliases are helpers. The alternative
   gives the role to the next tool until you run the setup, so aliases change under you.
2. **Is `Follow` the right default for `-UseDefaults`?** I recommend it: it moves nothing and hides
   nothing. The cost is that an unattended restore keeps an old native copy over a restored XDG one,
   unless your config says otherwise.
3. **Remove the three old commands, or keep them for a release?** I recommend removing them in
   slice 3, with an entry in the changelog. This is before 1.0, and keeping them means keeping the old
   behavior working beside the new.
4. **Must Relocate be in 1.0?** I recommend slices 1 to 4 for 1.0 and slice 5 after it. It adds to the
   design without breaking anything, and it's the only slice that moves your data.
