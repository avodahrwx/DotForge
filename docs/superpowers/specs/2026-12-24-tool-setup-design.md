# One setup step for every starting point (T-91)

**Status:** design agreed 2026-12-26 (drafted 2026-12-24), slice 1 built. D25 and D26 were added the same
day, and D29 on 2026-12-28; D27 and D28 are new and open. Builds on the analysis
(`2026-11-06-install-session-separation-analysis.md`). Every choice is in
[Decisions](#decisions).

## Why

Installing a tool and starting a shell share one code path today. First-time work (links, seeds,
setup scripts) runs in whichever shell loads the tool first, desktop config is a separate command
nobody calls, and nothing reacts to an update. So two PCs, or one PC before and after a restore,
end up in different states.

## In short

- **Setting a tool up is explicit.** `Install-DFTool` takes a tool from any starting point to the
  same end state: installed, in its place, configured, desktop config written.
- **A shell load applies, and never sets up.** DotForge either manages a tool fully or doesn't touch
  it: a load applies everything for a tool that is ready and nothing for one that isn't, and one line
  says how to finish it.
- **One record per tool** says what DotForge decided and did on this machine. It replaces
  `ownership.json`, `setup-state.json` and `desktop-env.json`.
- **The config says what you asked for; the record says what you have.** The record decides what
  loads. Editing the config changes nothing until you ask DotForge to match it.
- **An update is noticed at the next load**, once, and only DotForge's own pieces are repaired.

## Goals

- A fresh PC, an already installed tool, leftovers of a removed tool, and a restore all end in the
  same state, or in one you chose and DotForge recorded.
- A load writes nothing outside its caches, with a few exceptions, each once per event: the repair
  after an update (D8), an entry for a tool with nothing to set up (D27, open), the move from today's files (D21), and setting aside another machine's
  record (D15).
- Re-running any setup is safe: finished steps are recognized and skipped.
- Moving from today's three files needs nothing from you: a tool DotForge has already set up keeps
  loading, and any it can't bring across is named.

## Non-goals

- Pinned runtimes for DotForge's own tools (T-97). The record holds each tool's source, so that
  design can build on it.
- A general plan/apply engine (approach C in the analysis).
- Changing how a source is chosen, beyond D10 (sources that set the tool's own variable last).
- Rolling back a package install when a later step fails.

## Anti-goals

- Changing or deleting anything of yours without asking. What was there first stays yours.
- Guessing when a file can't be read. Unknown is never treated as "nothing there".
- A tool name in core code.

## Decisions

Every choice that shapes this design, with the options considered. The status says who decided:

- **Settled:** you chose it, on 2026-11-06 unless the entry gives another date. The
  reasoning is mine, from the analysis; your own reasons weren't recorded, except for D6.
- **Recommended:** needs your answer.
- **Proposed:** I chose it while writing this draft. It stands unless you object.

D1 (can a tool that isn't set up win a role?) was removed on 2026-12-26: D6 answers it. The other
numbers stay the same.

| # | Decision | Status | Choice |
|---|---|---|---|
| [D27](#d27-a-tool-with-nothing-to-set-up-gets-an-entry) | A tool with nothing to set up gets an entry | **Recommended** | The first load writes it |
| [D25](#d25-what-you-asked-for-and-what-you-have) | What you asked for and what you have | Settled (2026-12-26) | Config and record, with a reason per tool |
| [D26](#d26-deleting-a-tool-from-the-config) | Deleting a tool from the config | Settled (2026-12-26) | It keeps loading until you ask |
| [D2](#d2-what--usedefaults-does-with-existing-data) | What `-UseDefaults` does with existing data | Settled (2026-12-26) | `Follow`, unless both places hold data |
| [D3](#d3-the-three-old-commands) | The three old commands | Settled (2026-12-26) | Remove in slice 3 |
| [D4](#d4-relocate-and-10) | Relocate and 1.0 | Settled (2026-12-26) | After 1.0 |
| [D5](#d5-overall-approach) | Overall approach | Settled | A record and one setup step |
| [D6](#d6-what-a-load-does-with-a-tool-that-isnt-set-up) | What a load does with a tool that isn't set up | Settled (2026-12-26) | Nothing: it isn't loaded |
| [D7](#d7-where-your-choice-lives) | Where your choice lives | Settled | Intent in the config, result on the machine |
| [D8](#d8-updates-made-outside-dotforge) | Updates made outside DotForge | Settled | Detect and repair at load |
| [D9](#d9-may-dotforge-move-data) | May DotForge move data? | Settled | Yes, where a record says how |
| [D10](#d10-sources-that-set-the-tools-own-variable) | Sources that set the tool's own variable | Settled | Rank them last |
| [D11](#d11-files-dotforge-deploys) | Files DotForge deploys | Settled | DotForge's, tracked by hash |
| [D12](#d12-desktop-config) | Desktop config | Settled | Part of setup |
| [D13](#d13-the-command) | The command | Settled | `Install-DFTool` does it all |
| [D23](#d23-tools-with-nothing-to-set-up) | Tools with nothing to set up | Settled (2026-12-26) | Always ready |
| [D24](#d24-a-dotforge-update-that-adds-a-setup-step) | A DotForge update that adds a setup step | Settled (2026-12-26) | The tool stays ready |
| [D29](#d29-when-a-verify-check-fails) | When a `verify` check fails | Settled (2026-12-28) | Finish it in the same run, else load and flag it |
| [D28](#d28-the-command-that-matches-the-config) | The command that matches the config | Proposed | `Sync-DFTool` |
| [D14](#d14-how-the-record-is-stored) | How the record is stored | Proposed | One file |
| [D15](#d15-how-a-record-from-another-machine-is-recognized) | How a record from another machine is recognized | Proposed | Hash of the machine ID |
| [D16](#d16-when-a-setup-step-fails) | When a setup step fails | Proposed | Keep what worked, continue later |
| [D17](#d17-when-the-record-cant-be-read) | When the record can't be read | Proposed | Change nothing, warn |
| [D18](#d18-data-in-both-places) | Data in both places | Proposed | Ask, with a `KeepXdg` answer |
| [D19](#d19-what-verify-can-check) | What `verify` can check | Proposed | Paths only |
| [D20](#d20-how-companions-find-a-tools-folders) | How companions find a tool's folders | Proposed | `Get-DFToolLocation` |
| [D21](#d21-moving-from-todays-three-files) | Moving from today's three files | Proposed | Automatic, at the first load |
| [D22](#d22-how-the-work-is-split) | How the work is split | Proposed | Five slices |

### Your answer needed

#### D27. A tool with nothing to set up gets an entry

D23 lets such a tool load with no entry in the record. Deleting it from the config would then stop it
loading, which breaks D26.

| Option | Pros | Cons |
|---|---|---|
| **A. The first load that finds it installed and in `Tools` writes its entry** (recommended) | D23 stays: it loads with no command. D26 then holds for every tool | A fourth case where a load writes a file, once per new tool |
| B. It needs `Install-DFTool` like the others | One rule: only what's in the record loads. A load never adds a tool | Reverses D23. After a restore, even simple tools wait for a command |
| C. Leave it as it is | Nothing to write | Deleting a tool from the config works differently for different tools |

**Why A:** it keeps both of your decisions. The entry only notes a tool that is already loading.

### Settled

#### D25. What you asked for and what you have

DotForge is both a package manager and a config manager, and each needs its own file. Your idea,
2026-12-26.

| Option | Pros | Cons |
|---|---|---|
| **A. You own the config, DotForge owns the record** (selected) | You can install something without touching the config. DotForge knows what it may remove | The two can differ, so something must show the difference |
| B. The config is the full list | One place to look | A tool installed by hand is either left half managed or not allowed |
| C. DotForge edits the config for you | The two always match | It writes to your file, which your dotfiles also manage |

**Why A:** your model. It's close to Homebrew's `Brewfile` plus apt's manual and automatic marks. The record
notes why each tool is there: `config`, `manual` or `dependency`. That mark is what makes removal
safe.

**The limit:** you can uninstall a tool without DotForge, or have one from before it. The record lists what
DotForge manages, and is checked against what is really there; differences are reported.

#### D26. Deleting a tool from the config

| Option | Pros | Cons |
|---|---|---|
| **A. It keeps loading until you ask for something else** (selected) | Editing the config never changes a shell by surprise | The config alone no longer tells you what loads |
| B. It stops loading in the next shell, as today | Quick to try a shell without a tool | Installed but not loaded, for no recorded reason |

**Why A:** your choice, and it follows from D25: the record decides. To keep a tool installed but not
loaded, use `ExcludeTools`.

D2, D3 and D4 were settled on 2026-12-26, as recommended.

#### D2. What `-UseDefaults` does with existing data

Nobody is there to ask, and the config has no `ExistingData` entry for the tool.

| Option | Pros | Cons |
|---|---|---|
| A. `Follow`, always | Every tool ends up set up | With data in both places, it sets the XDG copy aside unasked. After a restore, that's usually the copy you want |
| **B. `Follow`, unless both places hold data** (selected) | Nothing is moved or hidden. The one risky case is reported and waits for you | An unattended restore can finish with some tools still waiting, and those aren't loaded (D6) |
| C. `Skip` | Touches nothing | Most tools on an existing PC would never be loaded |
| D. `Fresh` | Every PC gets the same layout | Hides your existing data |

**Why B:** A breaks this spec's own anti-goal, "changing anything of yours without asking". To leave
nothing waiting, set `ExistingData` in the config.

#### D3. The three old commands

`Resolve-DFToolConflict`, `Invoke-DFToolSetup` and `Set-DFDesktopEnv` are replaced by
`Install-DFTool` and `Repair-DFTool` (D13).

| Option | Pros | Cons |
|---|---|---|
| **A. Remove them in slice 3** (selected) | One way to do each thing. No old code to keep working | A script that calls one breaks at that release |
| B. Keep the names for one release, calling the new code | Scripts keep working, with a warning | Their options don't map cleanly onto the new ones. More to test and document |
| C. Keep them as they are | Nothing breaks | Two systems write the same state, which is the problem this spec removes |

**Why A:** before 1.0 is the cheapest time to break something, and slice 3 is a breaking release
anyway. The changelog names each replacement.

#### D4. Relocate and 1.0

| Option | Pros | Cons |
|---|---|---|
| A. In 1.0 | All three choices for an installed tool are there from the start | Delays 1.0 for the riskiest slice, the only one that moves your data |
| **B. After 1.0** (selected) | 1.0 comes sooner. Relocate gets its own testing | Until then, a tool with data outside XDG can only be followed or skipped |

**Why B:** Relocate adds to the design without changing it, so waiting breaks nothing.

#### D5. Overall approach

| Option | Pros | Cons |
|---|---|---|
| **A. One record per tool and one setup step** (selected) | Meets all five T-91 principles. Restores and second PCs become explicit | The largest change: install, ownership, setup and desktop all move |
| B. Keep today's first-load setup, but only report it | Smaller. Keeps today's code paths | State stays split. Updates and restores still unhandled. No place for Relocate |
| C. A general plan/apply engine | The most uniform. `-WhatIf` shows every difference | More machinery than is needed today |

**Why A:** it's the smallest option that fixes updates and restores, and it can grow into C.

#### D6. What a load does with a tool that isn't set up

Changed on 2026-12-26. On 2026-11-06 you chose B.

| Option | Pros | Cons |
|---|---|---|
| **A. Nothing: it isn't loaded** (selected) | A tool is either managed fully or untouched. The same config behaves the same on every PC once set up | After a restore, a tool that needs setup has no aliases until you run one command |
| B. Load its helpers only | The tool's aliases work at once | A third state: loaded but not set up. The same command can behave differently on two PCs |
| C. Set it up automatically, as today | No extra step | A load makes links and edits config files unasked |

**Why A:** your reason is that B creates an inconsistent state. A shell that clearly says what's
missing is easier to trust than one that looks finished and isn't. It also means only a ready tool can
win a role.

#### D7. Where your choice lives

| Option | Pros | Cons |
|---|---|---|
| A. The config only | Travels with your dotfiles | Can't say what happened on this machine |
| B. The machine only | Always matches the machine | You're asked again on every PC |
| **C. Both: intent in the config, result on the machine** (selected) | A restore can run unattended, and the record stays true | Two places to look when they differ |

**Why C:** what you want is the same everywhere; what was done isn't.

#### D8. Updates made outside DotForge

| Option | Pros | Cons |
|---|---|---|
| **A. Detect at load and repair** (selected) | Catches a plain `scoop update`. Runs once per update | One file check per tool on every load. A load may write |
| B. Only through `Update-DFTool` and a maintenance command | Loads never write | Updates made any other way break things silently |

**Why A:** updates often happen outside DotForge. `Update-DFTool` and the pickers use the same code
straight after they run, so the load is the safety net.

#### D9. May DotForge move data?

| Option | Pros | Cons |
|---|---|---|
| A. Never | No risk to your data | Relocate is impossible; you move things by hand |
| **B. Only where a tool's record says how** (selected) | Safe tools can move. Others say why they can't | Each record needs that knowledge, and testing |

**Why B:** 27 of the 78 tools need only a data move. The copy is verified, and the old one is never
deleted. This reverses "DotForge never moves data" (2026-10-25).

#### D10. Sources that set the tool's own variable

Scoop's fnm, uv, bun and bat packages set the tool's location variable themselves.

| Option | Pros | Cons |
|---|---|---|
| **A. Rank such a source last** (selected) | Fresh PCs get one layout. Still available if you name it | Those tools may come from a different manager than you expect |
| B. Follow that source's layout | Respects the usual source order | Layout depends on the source, and each update rewrites the variable |

**Why A:** two fresh PCs should match. If you name the source anyway, that's recorded as `Follow`,
so its value is expected and never a conflict.

#### D11. Files DotForge deploys

Carapace's specs, delta's theme, btop's themes.

| Option | Pros | Cons |
|---|---|---|
| **A. DotForge's, tracked by hash** (selected) | They stay current. An edited copy is noticed and kept | An edited copy stops getting updates |
| B. Seeds: copied once, then yours | Simple | They go stale, and nothing says so |

**Why A:** nobody needs to edit these. Your changes go in separate files.

#### D12. Desktop config

| Option | Pros | Cons |
|---|---|---|
| **A. Part of setup** (selected) | Desktop apps and the shell use the same folders from the start | Setup writes to your user environment |
| B. Opt-in per tool, as today | Nothing is written to the environment unasked | Easy to forget, and then the two differ |

**Why A:** the plan lists each write before you confirm, and `DesktopConfig = $false` turns it off.

#### D13. The command

| Option | Pros | Cons |
|---|---|---|
| **A. `Install-DFTool` does it all** (selected) | One command from any starting point | "Install" also covers a tool that's already installed |
| B. A separate command for installed tools | Names say exactly what happens | You must know a tool's state before choosing a command |

**Why A:** reaching the same end from any start is the goal, so the command shouldn't depend on the
start.

#### D23. Tools with nothing to set up

Settled on 2026-12-26. 34 of the 78 records declare no setup work today.

| Option | Pros | Cons |
|---|---|---|
| **A. Always ready** (selected) | They load wherever they're installed, with no command to run | Setup work that a companion does without declaring it must be found and declared first |
| B. Need `Install-DFTool` like the others | One rule for every tool | A command that would do nothing except write a record |

**Why A:** with no setup work, there is no difference between installed and ready. Carapace and eza
have undeclared work today, so the number will drop a little.

#### D24. A DotForge update that adds a setup step

For example, a new version ships a default config file for a tool that is already ready.

| Option | Pros | Cons |
|---|---|---|
| **A. The tool stays ready; `-Pending` offers the new step** (selected) | Updating DotForge never takes a tool away | The new step waits until you run the command |
| B. The tool is no longer ready | The record always matches the newest version | Updating DotForge makes working tools disappear |
| C. The load runs the new step | Nothing to do | A load sets things up unasked, which D6 rules out |

**Why A:** the tool is still in the complete state it was set up to. `Get-DFToolStatus` lists the new
step.

#### D29. When a `verify` check fails

The package is installed and DotForge's own steps worked, but the tool isn't usable yet. fnm with no
default Node is the known case. Your idea, 2026-12-28.

| Option | Pros | Cons |
|---|---|---|
| **A. Finish it in the same run where DotForge can. Otherwise load the tool and flag it `needs-action`** (selected) | Usually no middle state. When there is one, it's visible, and you can use the tool to fix it | A fourth state, and a new field for tool authors |
| B. Only finish it in the same run | No new state | Can't cover a step you decline, a download that fails, or a sign-in only you can do |
| C. `partial`: don't load it | "Loaded" always means it works | fnm can't be used to install the Node it lacks |
| D. `ready`, with a note | No new state | A failed check looks almost like success |

**Why A:** the states then say who has to act. `partial` means one of DotForge's steps failed, so loading the
tool could make it use the wrong folders. `needs-action` means the folders are right and something is
missing from the tool itself.

### Proposed in this draft

#### D28. The command that matches the config

It installs what the config asks for and you don't have, and offers to uninstall tools marked `config`
that you deleted from it. `manual` tools are never offered. It shows one plan and asks once.

| Option | Pros | Cons |
|---|---|---|
| **A. A new `Sync-DFTool`** (proposed) | The name says it works both ways. `Install-DFTool` never removes anything | One more command |
| B. `Install-DFTool -Sync` | No new command | An install command that uninstalls |

**Why A:** removing should never hide behind "install". `Install-DFTool -Missing` stays, and only adds.
With no one to ask, nothing is removed.

#### D14. How the record is stored

| Option | Pros | Cons |
|---|---|---|
| **A. One file for all tools** (proposed) | One read per load | A damaged file affects every tool. Two shells may write at once |
| B. One file per tool | Damage stays local. No shared writes | A read per tool on every load |
| C. Keep today's three files | No migration | A tool's state stays split, and the files can disagree |

**Why A:** startup speed is a core rule. Atomic, merged writes and D17 cover its two weaknesses.

#### D15. How a record from another machine is recognized

| Option | Pros | Cons |
|---|---|---|
| **A. A hash of the machine ID** (proposed) | Changes when Windows is reinstalled. The ID itself isn't stored | Cloned disks can share an ID. One more value to read per load |
| B. The computer name | Easy to read | Usually reused after a reinstall, so a restore looks like the same machine |
| C. Check that the recorded paths exist | Needs no ID | The same user name gives the same paths on another PC |

**Why A:** a restore onto a reinstalled PC is the main case, and B and C both miss it.

#### D16. When a setup step fails

| Option | Pros | Cons |
|---|---|---|
| **A. Keep what worked, record `partial`, continue later** (proposed) | Running it again finishes the job. Nothing is lost | The tool isn't loaded until you do, even if only the last step failed |
| B. Undo everything | All or nothing | Undo can fail too, and uninstalling a package is slow and may remove data |

**Why A:** every step is safe to repeat, so continuing is simpler and safer than undoing.
The load's message names the failed step.

#### D17. When the record can't be read

| Option | Pros | Cons |
|---|---|---|
| **A. Warn and change nothing** (proposed) | Nothing of yours is at risk. The file can still be rescued | Every tool that needs setup stays unloaded until you fix the file |
| B. Treat it as empty | Setup can run again at once | Forgets which links and files are DotForge's |
| C. Rebuild it from what's on disk | Repairs itself | Has to guess who made what |

**Why A:** "unknown is never treated as nothing there" is an anti-goal of this spec.

#### D18. Data in both places

| Option | Pros | Cons |
|---|---|---|
| **A. Ask, and add a `KeepXdg` answer** (proposed) | Both copies can win. The other is set aside, never deleted | A fourth answer to explain |
| B. Ask with only the usual three | Fewer answers | No way to keep a restored XDG copy |
| C. Keep the newest | No question | Dates after a restore are unreliable |

**Why A:** after a restore, the XDG copy is usually the right one, and only you can tell.

#### D19. What `verify` can check

| Option | Pros | Cons |
|---|---|---|
| **A. Paths only** (proposed) | Fast and safe. Nothing runs | Can't tell whether a tool really works |
| B. Paths and commands | Proves the tool runs | Slower, and a tool may write files when it starts |

**Why A:** it covers the known case, fnm with no default Node. A tool that needs more can do it in
its setup script.

#### D20. How companions find a tool's folders

A ready tool can still lack its variable: `Follow` through a link leaves it unset, and a new DotForge
version may add one (D24).

| Option | Pros | Cons |
|---|---|---|
| **A. A shared `Get-DFToolLocation`** (proposed) | One rule for recorded path, your variable, then the default | Every companion that reads a variable must change |
| B. Each companion handles a missing variable | No new function | The same logic repeated, and easy to forget |
| C. Always set the variables | Companions don't change | Under `Follow`, can point the tool away from your data |

**Why A:** the project's "one home per rule". A contract test catches a companion that forgets.

#### D21. Moving from today's three files

| Option | Pros | Cons |
|---|---|---|
| **A. Automatically, at the first load** (proposed) | Nothing for you to do. Tools keep working | One load writes the record |
| B. Through a command | Loads never write | Tools stop loading until you run it |
| C. Start empty | No migration code | Every tool must be set up again, and DotForge forgets its own links |

**Why A:** tools that are already set up must keep loading. The old files are renamed, not deleted.

#### D22. How the work is split

| Option | Pros | Cons |
|---|---|---|
| **A. Five slices, each releasable** (proposed) | Problems show up early and in small pieces. Only slice 3 breaks anything | Old and new code live side by side until slice 3 |
| B. One large change | No in-between state | Hard to review, and hard to find what broke |

**Why A:** each slice can be tested on a real PC before the next one builds on it.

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
      "requestedBy": "config",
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
- **`state`** is `ready`, `needs-action` with the check that failed (D29), `partial` with the step that
  failed, or `skipped`. `ready` and `needs-action` tools are loaded. A tool that needs setup and has
  no entry isn't ready.
- **`requestedBy`** is `config`, `manual` or `dependency` (D25). It's `config` when the tool was in `Tools` as it
  was installed or set up. A `manual` tool you later add to `Tools` becomes `config`.
- **`choice`** is `Fresh`, `Follow`, `Skip` or `Relocated`. `chosenBy` is `config`, `asked` or `default`.
- **`artifacts`** are typed: `seed` (path, hash), `deployed` (path, hash), `link`, `desktopVariable`,
  `desktopPath`, `gitInclude`, `jsonMerge`, `setupAction`. Each type has one function that applies it,
  one that checks it and one that undoes it. That gives teardown (T-38) and purge (T-56) their data.
- **An unreadable file** is never overwritten. The load warns once, loads only the tools
  with nothing to set up, and repairs nothing. `Install-DFTool` refuses, naming the file.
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
| 7. Verify | Run the tool record's `verify` checks, after its `finish` step if it has one | `needs-action` |

Look and Choose come **before** the install. Today the check runs after it, so an installer can
fill the XDG folder while your old data exists, which creates the conflict.

A `partial` tool isn't loaded (D6). Running `Install-DFTool` again continues from the failed step. When
the last step succeeds, the tool is loaded in the current shell too.

`verify` is a new optional field, needed because "installed" and "working" differ: fnm can be
installed with no default Node.

```json
"verify": [{
  "path": "${XDG_DATA_HOME}/fnm/aliases/default",
  "message": "fnm has no default Node version",
  "finish": { "tool": "node", "source": "fnm" }
}]
```

It checks paths only, and fails for a link whose target is gone. A tool that needs a command run to check it does so in its setup script.

**Finishing (D29).** `finish` is optional and names a tool to install, and the source to install it from, when
the check fails. Core reads both names from the record.

- You're asked about it before the plan is shown, because it installs something you didn't name. If you
  agree, it's part of the plan and the one confirmation, and is marked `dependency`.
- `-UseDefaults` includes it. With no one to ask and no `-UseDefaults`, it's left out.
- If you decline, if it fails, or if the check has no `finish`, the tool becomes `needs-action`. The
  summary, `Get-DFToolStatus` and the load show the check's message.
- `Install-DFTool -Pending` offers it again.
- A load tests the paths of `needs-action` tools only, and stops showing the message once they exist. It
  doesn't write the record: the next `Install-DFTool` run that checks the tool marks it `ready`.
- `Get-DFToolStatus` and `-Pending` test every tool's checks, so they also notice a tool that stopped
  working later.

### The choice for existing data

| What Look finds | Choice |
|---|---|
| Nothing outside XDG | `Fresh`, never asked |
| Data only at the native location, or a variable you set | your intent, else ask |
| Data in both places | your intent, else ask, showing both paths, sizes and dates |
| A source that sets the tool's own variable, named by you | `Follow` (D10) |

- **Follow:** use the data where it is, through a link or your variable. Nothing moves.
- **Skip:** leave the tool alone on this PC: it isn't loaded, isn't listed as waiting, and isn't asked
  about again. To keep your files where they are and still get the aliases, choose `Follow`.
- **Relocate:** move it into the XDG folders. Offered only where the record allows it.
- **No one to ask and no intent set:** `-UseDefaults` takes `Follow`, unless both places hold data
  (D2). That case, and any run without `-UseDefaults`, is reported as a gap, as an undecided manager
  is today.

When both places hold data, `Follow` keeps the native copy and sets the XDG copy aside. After a
restore, the XDG copy is usually the one you want, so that question has a fourth answer,
`KeepXdg`: it sets the native copy aside and is recorded as `Fresh` (D18).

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
| `Install-DFTool <name>` | installs if missing, then sets up. A tool that isn't in `Tools` is marked `manual` and loads in every shell. For a tool that is ready, says so |
| `Install-DFTool -Missing` | as today, plus setup |
| `Install-DFTool -Pending` | every installed tool in `Tools` or the record that isn't ready (`needs-action` included), and new steps for ready ones (D24) |
| `Install-DFTool <name> -Existing Follow` | answers the choice for this call, and records it |
| `Sync-DFTool` | makes this PC match the config (D28) |
| `Repair-DFTool [<name>]` | re-verifies now, with the code a load runs after an update |
| `Remove-DFTool` | undoes the artifacts, then removes the entry. If the tool is still in `Tools`, says that `Sync-DFTool` would bring it back |
| `Get-DFToolStatus` | also shows where the config and the record differ |

The plan shown before the confirmation lists everything: installs, links, files, git config lines,
desktop variables and Path entries. `-WhatIf` prints the same plan.

`Resolve-DFToolConflict`, `Invoke-DFToolSetup` and `Set-DFDesktopEnv` go away (D3).

### What a load does

1. Read the config and `tools.json`. The tools to load are those in the record, whether or not `Tools` still
   names them, minus `ExcludeTools`. Other settings, such as themes, still come from the config.
2. For a `ready` or `needs-action` tool: set its variables from `locations`, then its aliases, functions, theme and
   completions, and run its companion.
3. For a tool in `Tools` with nothing to set up: the same, with no entry needed first (D23, D27). Which tools these are is
   worked out when the tool registry is built, not at load.
4. Skip every other tool completely. A tool that requires one of them isn't loaded either, and the
   message names the one to set up.
5. Compare each tool's executable with the record. On a difference, repair that tool (below).
6. Print one line when installed tools aren't ready: `3 tools aren't set up and weren't loaded: a, b, c.
   Run Install-DFTool -Pending.` A `needs-action` tool gets its own line with the check's message.

Removed from the load: ownership probes, links, seeds, setup scripts, `xdg.dirs`, deployed files, and
the registry reads for desktop notes (those move to `Get-DFToolStatus`).

**Companions need care.** Some assume a variable that isn't set when the tool follows your data
through a link (`Tools/rustup.ps1` reads `$Env:CARGO_HOME`). A companion reads locations through a new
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

A repair that fails leaves the tool ready and loaded, with a note in its status.

`Update-DFTool` and the package pickers run the same function straight after they finish, which
means the pickers' manager calls go through `Invoke-DFManagerCommand`.

A manager plugin may define a function that lists the variables a package sets (scoop: `env_set` in
the installed `manifest.json`). Core uses it for D10 and to explain a rewritten variable.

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
| a requested, installed tool in none of them, with a location variable you set | `ready`, `Follow`, with your variable |
| any other requested, installed tool in none of them | not ready, unless it has nothing to set up |

A tool in `Tools` is marked `config`. An entry for a tool that isn't in `Tools` any more keeps its artifacts
but gets no mark and isn't loaded, so old tools don't suddenly return; the status lists them.

Entries whose paths don't exist on this machine become not ready. That load lists every tool it
couldn't bring across, with the reason, so nothing disappears silently. The old files are renamed to
`*.migrated`, not deleted. If one can't be read, nothing is migrated: the load names the file, loads
only the tools with nothing to set up, and tries again next time.

## Startup cost

One JSON file instead of up to three, one stat per tool, and no probing. The target is no slower than
today, measured before and after with the same 40-tool config. The slice that changes the load doesn't
merge if it's slower.

## Tests

- **A matrix of starting points against end states:** fresh, installed with native data, installed
  with your variable, both places full, leftovers, restored record from another machine. Each must
  end `ready` with the same locations, or in the recorded choice.
- **Every step fails once:** the record says `partial`, the tool isn't loaded, and a second run finishes it.
- **A failed check:** the tool is `needs-action` and loaded, and the message goes away once the path
  exists. Test it with the `finish` step accepted, declined and failing.
- **A tool that isn't loaded leaves no trace in the shell:** no alias, function, variable, completion or
  role.
- **Migration:** a machine set up by today's version loads the same tools before and after.
- **Nothing is written during a load** beyond the exceptions in Goals: hash the sentinel folders
  before and after.
- **Unreadable, empty and other-machine records:** never overwritten.
- **Real argument strings.** The fnm `lts` bug passed because the manager was mocked. A build-time
  check (`build/`, never in the suite) runs the version managers' install commands in an isolated folder.

## Order of work

Each slice is releasable alone.

| Slice | Contents | Breaking |
|---|---|---|
| 1 | `tools.json`: read, write, migrate; typed artifacts. Today's code uses it in place of the three files | no |
| 2 | The setup step in `Install-DFTool`, with `Fresh`, `Follow`, `Skip`, `KeepXdg`, `-Pending`, `verify` with `needs-action`, and desktop config; `requestedBy`, with `manual` tools loading in every shell. Delivered in two parts | no |
| 3 | The lighter load, driven by the record (D26); `Sync-DFTool`; `Get-DFToolLocation`; the old commands go | **yes** |
| 4 | Updates: detection, `Repair-DFTool`, pickers | no |
| 5 | Relocate | no |

Slice 3 must follow slice 2: until setup is explicit and covers existing data, a lighter load would
leave tools unloaded with no way to finish.

T-92 (Python's Scripts folder) isn't part of this work. It's solved with T-97, which decides which Python
you and DotForge's tools use (2026-12-28).
