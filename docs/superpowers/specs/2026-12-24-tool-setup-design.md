---
status: built
verified: 2026-12-30T19:50:53Z
code:
  - Setup/
  - Shared/DFMachineRecord.ps1
  - Private/DFToolPiece.ps1
  - Private/DFOutsideUpdate.ps1
  - Private/Invoke-DFSessionActivation.ps1
  - Public/Install-DFTool.ps1
  - Public/Sync-DFTool.ps1
  - Public/Update-DFTool.ps1
plans:
  - ../plans/2026-12-26-machine-record.md
  - ../plans/2026-12-26-tool-setup-step.md
  - ../plans/2026-12-29-lighter-load.md
  - ../plans/2026-12-30-after-an-update.md
---

# One setup step for every starting point (T-91)

The words are in the [glossary](../../glossary.md). Builds on the
[analysis](2026-11-06-install-session-separation-analysis.md). Every choice is in [Decisions](#decisions).

## Outcome

Slices 1 to 4 are built. Slice 5, Relocate, is T-104 and gets its own design after 1.0 (D4).

**Different from the design:**

- There is no `Repair-DFTool` (D37).
- Updates made by other apps are noticed after all (D41, which reopened D8).
- A default config file is recorded without a hash.
- The planned check that runs the version managers' real install commands wasn't built (T-105).

**Tested:** the full suite and GitHub's check; real updates in Windows Sandbox through scoop (fnm) and winget (btop), run by
`Update-DFTool`, by the pickers and without DotForge. On a real PC, a load of 46 tools went from 2.09 s to 1.88 s with slice 3.

**Not tried yet:** a picker update and a repair after another app's update on a real PC; a real update through `cup`; Claude
Code's own updater.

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
- **Setup works completely or not at all.** When a step fails, DotForge backs out, so the tool is as it was, and
  explains what went wrong and how to fix it.
- **The slow work happens once, at setup.** A load doesn't check, scan or repair; each exception is listed with its
  reason (D30).

## Goals

- A fresh PC, an already installed tool, leftovers of a removed tool, and a restore all end in the
  same state, or in one you chose and DotForge recorded.
- A tool is always in a known state. Failing and backing out is better than an inconsistent or unknown one.
- A load writes nothing outside its caches, with two exceptions, each once per event: the move from the three old
  files (D21), and setting aside another machine's record (D15).
- Re-running any setup is safe: finished steps are recognized and skipped.
- Moving from today's three files needs nothing from you: a tool DotForge has already set up keeps
  loading, and any it can't bring across is named.

## Non-goals

- Pinned runtimes for DotForge's own tools (T-97). The record holds each tool's source, so that
  design can build on it.
- A general plan/apply engine (approach C in the analysis).
- Changing how a source is chosen, beyond D10 (sources that set the tool's own variable last).

## Anti-goals

- Changing or deleting anything of yours without asking. What was there first stays yours.
- Guessing when a file can't be read. Unknown is never treated as "nothing there".
- A tool name in core code.

## Decisions

Every choice that shapes this design, with the options considered. The status says who decided:

- **Settled:** you chose it, on 2026-11-06 unless the entry gives another date. The
  reasoning is mine, from the analysis; your own reasons weren't recorded, except for D6.
- **Proposed:** I chose it while writing this draft. It stands unless you object.

D1 (can a tool that isn't set up win a role?) was removed on 2026-12-26: D6 answers it. The other
numbers stay the same.

| # | Decision | Status | Choice |
|---|---|---|---|
| [D41](#d41-noticing-an-update-another-app-made) | Noticing an update another app made | Settled (2026-12-30) | A quick look at load, repair after the prompt, and a setting to turn it off |
| [D37](#d37-a-repair-command) | A repair command | Settled (2026-12-30) | None, `-Redo` does it |
| [D38](#d38-a-desktop-setting-an-update-changes) | A desktop setting an update changes | Settled (2026-12-30) | Put DotForge's value back |
| [D31](#d31-repeating-a-finished-step) | Repeating a finished step | Settled (2026-12-30) | `Install-DFTool <tool> -Redo` |
| [D32](#d32-what-sync-dftool-may-uninstall) | What `Sync-DFTool` may uninstall | Settled (2026-12-30), refined by [L8 and L9](2026-12-31-tools-decide-loading-design.md#l8-what-sync-dftool-does-with-tools-you-took-out) | Only what DotForge installed, and only with `-Prune` |
| [D16](#d16-when-a-setup-step-fails) | When a setup step fails | Settled (2026-12-29) | Back out completely, and explain |
| [D30](#d30-what-a-load-may-check) | What a load may check | Settled (2026-12-29) | Nothing, except what is listed |
| [D8](#d8-updates-made-outside-dotforge) | Updates made outside DotForge | Settled (2026-12-29), reopened by D41 | Not at load |
| [D27](#d27-a-tool-with-nothing-to-set-up-gets-an-entry) | A tool with nothing to set up gets an entry | Settled (2026-12-29), for a new reason ([L10](2026-12-31-tools-decide-loading-design.md#l10-a-record-entry-for-a-tool-with-nothing-to-set-up)) | A command writes it, never a load |
| [D35](#d35-tools-that-are-already-set-up) | Tools that are already set up | Settled (2026-12-29) | You run `-Pending` once |
| [D25](#d25-what-you-asked-for-and-what-you-have) | What you asked for and what you have | Settled (2026-12-26) | Config and record, with a reason per tool |
| [D26](#d26-deleting-a-tool-from-the-config) | Deleting a tool from the config | Reversed (2026-12-31) by [L1](2026-12-31-tools-decide-loading-design.md#l1-what-decides-which-tools-load) | It stops loading in new shells |
| [D2](#d2-what--usedefaults-does-with-existing-data) | What `-UseDefaults` does with existing data | Settled (2026-12-26) | `Follow`, unless both places hold data |
| [D3](#d3-the-three-old-commands) | The three old commands | Settled (2026-12-26) | Remove in slice 3 |
| [D4](#d4-relocate-and-10) | Relocate and 1.0 | Settled (2026-12-26) | After 1.0 |
| [D5](#d5-overall-approach) | Overall approach | Settled | A record and one setup step |
| [D6](#d6-what-a-load-does-with-a-tool-that-isnt-set-up) | What a load does with a tool that isn't set up | Settled (2026-12-26) | Nothing: it isn't loaded |
| [D7](#d7-where-your-choice-lives) | Where your choice lives | Settled | Intent in the config, result on the machine |
| [D9](#d9-may-dotforge-move-data) | May DotForge move data? | Settled | Yes, where a record says how |
| [D10](#d10-sources-that-set-the-tools-own-variable) | Sources that set the tool's own variable | Settled | Rank them last |
| [D11](#d11-files-dotforge-deploys) | Files DotForge deploys | Settled | DotForge's, tracked by hash |
| [D12](#d12-desktop-config) | Desktop config | Settled | Part of setup |
| [D13](#d13-the-command) | The command | Settled | `Install-DFTool` does it all |
| [D23](#d23-tools-with-nothing-to-set-up) | Tools with nothing to set up | Settled (2026-12-26) | Always ready |
| [D24](#d24-a-dotforge-update-that-adds-a-setup-step) | A DotForge update that adds a setup step | Settled (2026-12-26) | The tool stays ready |
| [D29](#d29-when-a-verify-check-fails) | When a `verify` check fails | Settled (2026-12-28) | Finish it in the same run, else load and flag it |
| [D28](#d28-the-command-that-matches-the-config) | The command that matches the config | Proposed, changed by [L8](2026-12-31-tools-decide-loading-design.md#l8-what-sync-dftool-does-with-tools-you-took-out) | `Sync-DFTool`, which only adds without `-Prune` |
| [D14](#d14-how-the-record-is-stored) | How the record is stored | Proposed | One file |
| [D15](#d15-how-a-record-from-another-machine-is-recognized) | How a record from another machine is recognized | Proposed | Hash of the machine ID |
| [D17](#d17-when-the-record-cant-be-read) | When the record can't be read | Proposed | Change nothing, warn |
| [D18](#d18-data-in-both-places) | Data in both places | Proposed | Ask, with a `KeepXdg` answer |
| [D19](#d19-what-verify-can-check) | What `verify` can check | Proposed | Paths only |
| [D20](#d20-how-companions-find-a-tools-folders) | How companions find a tool's folders | Proposed | `Get-DFToolLocation` |
| [D21](#d21-moving-from-todays-three-files) | Moving from today's three files | Proposed | Automatic, at the first load |
| [D22](#d22-how-the-work-is-split) | How the work is split | Proposed | Five slices, slice 3 in five chunks |
| [D33](#d33-register-dftool-with-a-tool-that-isnt-set-up) | `Register-DFTool` with a tool that isn't set up | Proposed | It names the command to run |
| [D34](#d34-remove-dfdesktopenv) | `Remove-DFDesktopEnv` | Proposed | Keep it |
| [D36](#d36-where-a-load-gets-a-tools-folders) | Where a load gets a tool's folders | Proposed | From the record |
| [D39](#d39-telling-an-updates-damage-from-your-own-change) | Telling an update's damage from your own change | Proposed | Compare with what the record last saw |
| [D40](#d40-how-the-pickers-check) | How the pickers check | Proposed | Check every tool once |
| [D43](#d43-keepxdg-without-an-xdg-copy) | `KeepXdg` without an XDG copy | Proposed | Treat it as `Follow` |
| [D42](#d42-how-the-managers-differ) | How the managers differ | Settled (2026-12-30) | Write the facts down; compare before and after |

### Settled

#### D41. Noticing an update another app made

On 2026-12-30 you asked for this: UniGetUI, for example, updates tools without DotForge. It reopens D8. Setup records the
date of each program's file, so a change is easy to see.

| Option | Pros | Cons |
|---|---|---|
| **A. A quick look at each load, then check only the changed tools after the prompt appears** (selected) | Works for any app. Costs about 1 ms, 11 ms with the time to compile it; loads with and without it take the same time. Repairs by itself | A new exception to D30. Something may change shortly after your shell opens |
| B. The same quick look, but only say so | Nothing changes unless you act | A line to act on after many updates, and the tool looks in the wrong folder until then |
| C. A command that UniGetUI runs after each update | No work at load. Fixed at once | Only for UniGetUI, and you must unlock that setting as administrator |
| D. Only when you ask for the status, as now | A load stays as it is | You find out when something already doesn't work |

You selected A on 2026-12-30, and asked for an option to turn it off: `RepairAtStart = $false`.

**Why A (my reasoning):** it's the only one that both covers every app and fixes the problem. The slow part happens only after a real
update, and never holds up the prompt.

#### D37. A repair command

This spec planned `Repair-DFTool`, before `Install-DFTool -Redo` existed (D31). The two now overlap.

| Option | Pros | Cons |
|---|---|---|
| **A. None: use `Install-DFTool <tool> -Redo`** (selected) | One command and one word less to learn. It shows a plan and asks first | It also runs the setup script again, which can be slow (television downloads its channels). You name the tools |
| B. Add `Repair-DFTool` | Puts back only DotForge's pieces. Without a name, it checks every tool | A third way to put something back, next to `-Pending` and `-Redo` |
| C. Have `-Pending` do it for every tool | One command finds everything | It would bring back things you deleted on purpose |

**Why A (my reasoning; you agreed on 2026-12-30):** after an update the repair happens by itself, so a command is only for the rare rest.
`Get-DFToolStatus` names the tool and the command.

#### D38. A desktop setting an update changes

Some packages set the tool's own folder variable: scoop's bat, fnm and uv do. This spec said to report that and touch
nothing.

| Option | Pros | Cons |
|---|---|---|
| **A. Put it back if it was DotForge's, else only report** (selected) | The tool keeps finding its data. Your own values are never touched | Such a package sets it again at each update, so DotForge corrects it each time |
| B. Only report, as this spec said | DotForge never argues with a package manager | Until you act, the tool looks in an empty folder, so your Node versions seem to be gone |

**Why A (my reasoning; you agreed on 2026-12-30):** a value DotForge wrote and recorded is its own piece, like a link or a file. Leaving it changed is the
kind of inconsistent state you asked to avoid.

#### D31. Repeating a finished step

`Install-DFTool` treats a finished step as done, even if you deleted what it made. That's right by default, but you need
a way to ask for it again. `Invoke-DFToolSetup` and `Set-DFDesktopEnv` do that today, and both go away (D3).

| Option | Pros | Cons |
|---|---|---|
| **A. `Install-DFTool fastfetch -Redo`** (selected) | One command. It shows the same plan and asks once | One more option to learn |
| B. Wait for `Repair-DFTool` | No new option | No way to do it until then. Repair fixes only DotForge's pieces, not your config files |
| C. Keep `Invoke-DFToolSetup` | Nothing breaks | Two ways to set a tool up, which D3 removes |

**Why A:** it's the same work, so it belongs in the same command. It brings back what is missing and runs the setup
script again. It never overwrites a file or variable of yours: to get a default config file back, rename yours first.

#### D32. What `Sync-DFTool` may uninstall

Some tools were on your PC before DotForge, or came from your dotfiles' package list.

**Changed on 2026-12-31:** uninstalling is offered only with `-Prune`, and the "stop loading" step is gone, because taking a tool out of `Tools` already does that
([L8 and L9](2026-12-31-tools-decide-loading-design.md#l8-what-sync-dftool-does-with-tools-you-took-out)).

| Option | Pros | Cons |
|---|---|---|
| **A. It offers to uninstall only what DotForge installed. For any other tool it offers to stop loading it** (selected) | Never removes something you installed yourself | Tools installed before the record held a source stay installed until you run `Remove-DFTool` |
| B. Every tool marked `config` | The PC matches the config completely | Can uninstall something DotForge never installed |

**Why A:** what was there first is yours. The recorded source says what DotForge installed.

#### D16. When a setup step fails

Changed on 2026-12-29. The draft proposed A, and slice 2 was built that way.

| Option | Pros | Cons |
|---|---|---|
| A. Keep what worked, record `partial`, continue later | Running it again finishes the job | Leaves a half-finished tool behind, in a state that is hard to describe |
| **B. Back out everything that run did for the tool, and explain** (selected) | The tool is always in a known state. No `partial` state | Every step needs an undo. An undo can fail too. Trying again starts over |

**Why B:** your rule: failing completely is better than any inconsistent or unknown state. See
[When a step fails](#when-a-step-fails).

#### D30. What a load may check

Your guide, 2026-12-29: normal startup rarely scans or checks. The slow work happens when a tool is installed.

| Option | Pros | Cons |
|---|---|---|
| **A. Nothing, except what is on a list with its reason** (selected) | Fast, and easy to predict | Something broken outside DotForge isn't noticed until you look or run a command |
| B. Whatever is cheap enough | Notices more | Small checks add up, and no one decides on them |

**The list.** Each was measured on your 46 tools (2026-12-30; a whole load took 2.09 s before and 1.88 s after):

| Check | Cost | Decision |
|---|---|---|
| Is the tool still installed? | 65 ms | Stays: an uninstalled tool would leave aliases that don't work, or win a role |
| Is a cached startup script older than its program? | about 5 ms each | Stays: an updated program would run an old script |
| Do the paths of a `needs-action` tool exist now? | 0.3 ms | Stays: the message goes away by itself |
| Do the five XDG folders exist? | under 1 ms | Stays: programs expect them |
| Which btop, gsudo, `sudo` and `scoop-search` are on `PATH`? | 12 ms | Stays: what DotForge defines depends on it |
| Did another app update a tool whose setup an update can break? One file's date and size per tool | about 1 ms | Added (D41): the repair itself waits for the prompt. `RepairAtStart = $false` turns it off |
| Does git still have the tool and key you chose for signing commits? The config against the record, both in memory | about 1.5 ms | Added (S7 in [commit signing](2026-12-30-commit-signing-design.md)): otherwise a change in the config does nothing, and nothing says so |
| Is git there, for scoop? | 2 ms | Gone |
| Where is your existing data? | 88 ms | Moved to setup |
| Folders in `xdg.dirs` | 27 ms | Moved to setup |
| Has setup run, and is there a setup script? | 22 ms | Gone: the record says so |
| Copies of carapace's specs and delta's theme | 16 ms | Moved to setup |
| What desktop apps see | 23 ms | Moved to `Get-DFToolStatus` |

Two writes outside the caches stay as well: inshellisense's specs after it was updated, and Claude Code's theme when you change it.

#### D27. A tool with nothing to set up gets an entry

Without an entry, a tool you delete from the config would stop loading, which breaks D26.

**Since 2026-12-31** D26 no longer holds. The entry stays for another reason: `+managed` and `Sync-DFTool -Prune` know the tool by it ([L10](2026-12-31-tools-decide-loading-design.md#l10-a-record-entry-for-a-tool-with-nothing-to-set-up)).

| Option | Pros | Cons |
|---|---|---|
| A. The first load that finds it writes its entry | It happens by itself | A load has to check, and writes the record |
| **B. `Install-DFTool` and `Sync-DFTool` write it. Until then it loads without one** (selected) | A load never writes. D23 stays | Until one of those has run, deleting the tool from the config stops it loading |
| C. Never write one | Nothing to do | Deleting a tool works differently for different tools |

**Why B:** it follows D30.

#### D35. Tools that are already set up

Older versions set tools up without recording that they finished.

| Option | Pros | Cons |
|---|---|---|
| A. The first load checks every tool once | Nothing for you to run | A slow load that checks and writes |
| **B. You run `Install-DFTool -Pending` once, before the load changes** (selected) | A load stays simple | Anyone who updates straight to the lighter load has tools missing until they run it. One line says so |

**Why B:** it follows D30. The command arrives before the lighter load does, so on your PC nothing is ever missing.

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

**Reversed on 2026-12-31 by [L1](2026-12-31-tools-decide-loading-design.md#l1-what-decides-which-tools-load).** `Tools` decides what loads, so B is how it works now. The table is the choice as it was made.

| Option | Pros | Cons |
|---|---|---|
| **A. It keeps loading until you ask for something else** (selected) | Editing the config never changes a shell by surprise | The config alone no longer tells you what loads |
| B. It stops loading in the next shell, as today | Quick to try a shell without a tool | Installed but not loaded, for no recorded reason |

**Why A, then:** your choice, and it followed from D25: the record decided. To keep a tool installed but not
loaded, you used `ExcludeTools`.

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
`Install-DFTool` (D13). They went on 2026-12-30; only `Invoke-DFToolSetup` had been released.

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

Changed on 2026-12-29. On 2026-11-06 you chose A.

| Option | Pros | Cons |
|---|---|---|
| A. Detect at load and repair | Catches a plain `scoop update` | A file check per tool on every load. A load may write |
| **B. Only in `Update-DFTool`, the pickers and `Repair-DFTool`** (selected; without `Repair-DFTool` since D37) | A load checks and writes nothing | If an update made another way breaks a tool's setup, no load notices |

**Why B:** it follows D30. `Get-DFToolStatus` shows what is broken when you ask.

**When DotForge itself is updated,** its setup steps may have changed. A load compares one recorded value with its own, and
if they differ it says in one line to run `Install-DFTool -Pending`. When a requested tool is missing too, the line names
`Sync-DFTool` instead, which does both (2026-12-30).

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
| C. Treat it as a failure: back out | "Loaded" always means it works | fnm can't be used to install the Node it lacks |
| D. `ready`, with a note | No new state | A failed check looks almost like success |

**Why A:** this isn't a failed step (D16). DotForge's part worked and the tool's state is known: its folders are right, and
one named thing is missing from the tool itself.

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

**Changed on 2026-12-31:** a plain `Sync-DFTool` only adds. Offering to uninstall is `Sync-DFTool -Prune` ([L8](2026-12-31-tools-decide-loading-design.md#l8-what-sync-dftool-does-with-tools-you-took-out)).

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
| **A. Five slices, each releasable, with slice 3 in five small chunks** (proposed) | Problems show up early and in small pieces. Only slice 3 breaks anything | Old and new code live side by side until slice 3 |
| B. One large change | No in-between state | Hard to review, and hard to find what broke |

**Why A:** each slice can be tested on a real PC before the next one builds on it. Small chunks are also easier to review.
Slice 3 can be published without waiting for slice 4, because no load repairs anything any more (D8).

#### D33. `Register-DFTool` with a tool that isn't set up

| Option | Pros | Cons |
|---|---|---|
| **A. It doesn't load the tool, and names the `Install-DFTool` command** (proposed) | The same rule as a shell load | One more command when trying a tool out |
| B. It sets the tool up, as today | Convenient | A second way to set a tool up, with no plan shown |

**Why A:** setup happens in one place. A tool with nothing to set up still loads, for that shell only.

#### D34. `Remove-DFDesktopEnv`

D3 names three commands to remove, and this isn't one of them.

| Option | Pros | Cons |
|---|---|---|
| **A. Keep it** (proposed) | The only way to undo desktop settings without removing the tool | Its partner command is gone |
| B. Remove it too | Fewer commands | You'd have to edit the registry by hand |

**Why A:** T-38 (undoing a tool's setup) can replace it later.

#### D36. Where a load gets a tool's folders

| Option | Pros | Cons |
|---|---|---|
| **A. From the record** (proposed) | The tool keeps the folders it was set up with, even if an XDG variable changes later | The two can differ, so `Get-DFToolStatus` must say so |
| B. Worked out at each load, as today | Nothing to write | Changing `XDG_CONFIG_HOME` silently points every tool at an empty folder |

**Why A:** it's one lookup, and it matches what setup did. A variable you set yourself still wins.

#### D39. Telling an update's damage from your own change

| Option | Pros | Cons |
|---|---|---|
| **A. Compare with the record: what was in place at the last check, and the program's date and size** (proposed) | Works no matter who ran the update. Exact when DotForge runs it, because it then checks just before too | Two checks per update that DotForge runs, about 0.2 s each. After an update made elsewhere, a piece you had deleted since the last check comes back |
| D. Look only just before and just after | Exact | Can't work for another app's update: there is no "before" |
| B. Look only after, and put back whatever is missing | One check | Brings back things you deleted on purpose |
| C. Look only after, and ask | Nothing happens by surprise | A question after an update that you may not be able to answer |

**Why A:** it's the only one that also covers updates made elsewhere (D41). It never needs to ask.

#### D40. How the pickers check

| Option | Pros | Cons |
|---|---|---|
| **A. Check every tool DotForge set up, once per picker** (proposed) | Works for "update all", which doesn't say what it touched. The pickers' own commands stay as they are | Checks tools that weren't updated, about 0.25 s before and after (measured, 47 tools) |
| B. Send every picker command through DotForge's own update step | One place runs every update | Much more to change, and "update all" still names no tools |

**Why A:** it's the smaller change, and it covers more.

#### D43. `KeepXdg` without an XDG copy

`KeepXdg` says which copy wins when both places hold data. A config can also give it for a tool that has data in only one place.

| Option | Pros | Cons |
|---|---|---|
| **A. Treat it as `Follow`** (proposed) | `'*' = 'KeepXdg'` works for a whole restore | The answer does something its name doesn't say |
| B. Leave the question open | Does only what you said | A restore stops at each such tool |

**Why A:** nothing is moved or hidden either way, and a restore can finish unattended.

#### D42. How the managers differ

scoop, winget and choco each treat files and variables differently during an update. The plan for slice 4 has the comparison.

| Option | Pros | Cons |
|---|---|---|
| **C. Write the facts down, and compare before and after** (selected) | No code depends on a manager's habits, so a new version of one can't make DotForge wrong. A new manager works right away | A message can say what changed, but not that "scoop always does this" |
| A. Each manager's own files say what its updates do | A message can say why something changed | The facts depend on the package too (winget, choco), so one answer per manager would be wrong. They can change with a new version |

**Why C:** I first proposed A. After the updates were tried for real (2026-12-30) I proposed C, and you agreed. Comparing what was there before with what is there now (D39)
gave the right answer for every manager. The facts are in `docs/external-dependencies.md`. If a message ever needs one, it goes in
that manager's own files, never in the core.

## Design

### The record

`$XDG_STATE_HOME\dotforge\tools.json`, one file, read once per load:

```json
{
  "schema": 1,
  "machine": "<hash>",
  "setupVersion": "<hash of DotForge's setup steps>",
  "tools": {
    "fnm": {
      "state": "ready",
      "requestedBy": "config",
      "source": "winget",
      "choice": "Fresh",
      "chosenBy": "default",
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
- **`setupVersion`** changes only when a DotForge update changes a setup step. `Install-DFTool -Pending` and
  `Sync-DFTool` store it (D8).
- **`state`** is `ready`, `needs-action` with the check that failed (D29), or `skipped`. While a run is setting a tool
  up, its entry lists the steps to undo; that list is gone when the run ends. `ready` and `needs-action` tools are loaded. A tool that needs setup and has
  no entry isn't ready.
- **`seen`** (D39) is the program's path (`file`), date and size (`program`) at the last check, and which of DotForge's pieces
  were missing then (`missing`). `checked` is there only after a check that couldn't settle something, so it's reported once. Only
  tools with such pieces have it. While an update's damage isn't put back, it keeps the older values.
- **`requestedBy`** is `config`, `manual` or `dependency` (D25). It's `config` when the tool was in `Tools` as it
  was installed or set up. A `manual` tool stays `manual` until you remove it ([L5](2026-12-31-tools-decide-loading-design.md#l5-a-tool-installed-by-name-that-tools-names-later)).
- **`needs`** lists the tools that must load for the program to be found: the package manager that installed it, if its record says `foundAfterLoad` ([L3](2026-12-31-tools-decide-loading-design.md#l3-helpers-tools-that-another-tool-needs)).
- **`choice`** is `Fresh`, `Follow` or `Skip`; T-104 would add `Relocated`. `chosenBy` is `config`, `asked` or `default`.
- **`artifacts`** are typed: `seed` (path, and whether DotForge created it), `deployed` (path, hash), `link`, `desktopVariable`,
  `desktopPath`, `gitInclude`, `setupAction`. Each type has one function that applies it,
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
| 4. Place | Create folders and links; set the variables | back out |
| 5. Configure | Seeds, DotForge's deployed files, the setup script | back out |
| 6. Desktop | The record's desktop variables and Path entries | back out |
| 7. Verify | Run the tool record's `verify` checks, after its `finish` step if it has one | `needs-action` |

Look and Choose come **before** the install. Today the check runs after it, so an installer can
fill the XDG folder while your old data exists, which creates the conflict.

When the last step succeeds, the tool is loaded in the current shell too.

#### When a step fails

1. **Correct it if DotForge can.** A file in use or a failed download is tried once more.
2. **Otherwise back out,** in reverse order: desktop settings, the setup script's changes, copied files, links, folders
   that are still empty, and copies that were set aside. If this run installed the program, it's uninstalled too.
   A program that was there before never is.
3. **Explain:** the step, the real error, what was undone, how to fix it, the command to try again, and a log file.

- **Changed since:** a file you edited after DotForge copied it is kept, and the report says so.
- **An undo fails:** the report names exactly what is left. It stays in the record, so the next run tries again.
- **The run is cut off** (a power cut, a closed window): each step is recorded before it starts. The next
  `Install-DFTool` backs out the leftovers first. Until then the tool isn't loaded. A program is uninstalled only when
  the record says that the install worked: otherwise you may have installed it yourself since. A new file that nobody
  can vouch for is renamed, not deleted.
- **Another shell is still working on the tool:** it's left alone, and you're told to try again later.
- **Several tools in one run:** each succeeds or fails by itself. A tool that needs a failed one isn't installed.
- **A tool that was ready** and fails at a new step (D24) loses only that step, and stays ready.
- **Setup scripts** follow the same rule: a script that can't do its work fails, instead of leaving a note, and
  everything it changes can be undone.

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
| `Install-DFTool <name> -Redo` | makes what is gone again, and runs the setup script again (D31) |
| `Sync-DFTool` | installs and sets up what the config asks for. Refuses when the config can't be read or doesn't say which tools you want |
| `Sync-DFTool -Prune` | also offers to uninstall what you took out of the config (D32). Offers nothing while the config has any mistake in it or names no tool |
| `Remove-DFTool` | undoes the artifacts, then removes the entry. If the tool is still in `Tools`, says that `Sync-DFTool` would bring it back |
| `Get-DFToolStatus` | also shows where the config and the record differ |

The plan shown before the confirmation lists everything: installs, links, files, git config lines,
desktop variables and Path entries. `-WhatIf` prints the same plan.

`Resolve-DFToolConflict`, `Invoke-DFToolSetup` and `Set-DFDesktopEnv` go away (D3).

### What a load does

1. Read the config and `tools.json`. The tools to load are those in `Tools`, with what they need, minus `ExcludeTools`
   ([L1](2026-12-31-tools-decide-loading-design.md#l1-what-decides-which-tools-load)). The record says which of them are set up. With a mistake in the config that leaves `Tools` unknown, load nothing and say so.
2. For a `ready` or `needs-action` tool: set its variables from `locations`, then its aliases, functions, theme and
   completions, and run its companion.
3. For a tool in `Tools` with nothing to set up: the same, with no entry needed first (D23, D27). This is read
   from the tool's own record, only for a tool with no entry (chunk 4: that made a list in the registry unnecessary).
4. Skip every other tool completely. A tool that requires one of them isn't loaded either, and the
   message names the one to set up.
5. Compare `setupVersion` with DotForge's own. If they differ, print one line that says to run `Install-DFTool -Pending` (D8).
6. Print one line when installed tools aren't ready: `3 tools aren't set up and weren't loaded: a, b, c.
   Run Install-DFTool -Pending.` A `needs-action` tool gets its own line with the check's message.

Removed from the load: ownership probes, links, seeds, setup scripts, `xdg.dirs`, deployed files, and
the registry reads for desktop notes (those move to `Get-DFToolStatus`).

**Companions need care.** Some assume a variable that isn't set when the tool follows your data
through a link (`Tools/rustup.ps1` reads `$Env:CARGO_HOME`). A companion reads locations through a new
`Get-DFToolLocation -Key CARGO_HOME`, which returns the recorded path, else your variable, else the
native default. A contract test runs every companion with its variables unset.

**What stays, and why it's allowed:** the checks listed in D30, `fnm env`, `oh-my-posh init`, `mise activate`, inshellisense,
module imports and the opt-in banner. Each gets a line in `docs/guide/safety.md`.

### After an update

`Update-DFTool` and the update pickers check the tools against the record (D39, D40). For an update made elsewhere (D41), a load only
looks at the programs' dates and sizes, and a changed tool is checked after the prompt appears.

- **Repair, without asking,** what is DotForge's and was there before the update: a link, a file it copied, a desktop setting it
  wrote. One line says what was put back.
- **Report, never touch,** what is yours: an edited copy of DotForge's file, a default config file, a variable you or a
  manager set.
- **Leave alone** what is gone although the program hasn't changed: you may have deleted it.

A repair that fails is backed out (D16) and explained. The tool stays ready and loaded, and `Get-DFToolStatus` keeps naming what is
missing and the command that fixes it, `Install-DFTool <tool> -Redo`.

When the record can't be read, `Update-DFTool` still updates and says once that nothing was checked. A repair puts back only what the
update broke: setup steps that are new in this version of DotForge wait for `Install-DFTool` (`Setup/DFSetupRepair.ps1`).

A picker doesn't say what it updated, so a tool counts as updated only when its program changed. A repair of any other says "an update".

After an update made elsewhere (`Private/DFOutsideUpdate.ps1`):

- A shell that started with a folder variable the update wrote gets DotForge's value before its tools load. A third value is yours and stays.
- The repair runs when the prompt waits for input and the line is empty. One shell at a time repairs (`repair.lock`), and none does while
  `Update-DFTool` or a picker runs. A program only seconds old waits for the next shell: its update may still be running.
- What can't be settled, such as a repair that failed, is reported once. `Get-DFToolStatus` keeps naming it.
- **Not noticed:** a tool that was installed again somewhere else while its old program is still there. `Get-DFToolStatus` shows it.

Cached startup scripts need no repair: a load already makes a new one when the program is newer (D30).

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

One JSON file instead of up to three, and no probing beyond the list in D30. The target is no slower than
today, measured before and after with the same 40-tool config. The slice that changes the load doesn't
merge if it's slower.

## Tests

- **A matrix of starting points against end states:** fresh, installed with native data, installed
  with your variable, both places full, leftovers, restored record from another machine. Each must
  end `ready` with the same locations, or in the recorded choice.
- **Every step fails once:** every folder, file, variable and Path entry is as it was before the run, and the report names the
  cause. Also with an undo that fails, and with a run cut off after each step.
- **A failed check:** the tool is `needs-action` and loaded, and the message goes away once the path
  exists. Test it with the `finish` step accepted, declined and failing.
- **A tool that isn't loaded leaves no trace in the shell:** no alias, function, variable, completion or
  role.
- **Migration:** a machine set up by today's version loads the same tools before and after.
- **Nothing is written during a load** beyond the exceptions in Goals: hash the sentinel folders
  before and after.
- **Unreadable, empty and other-machine records:** never overwritten.
- **Real argument strings.** The fnm `lts` bug passed because the manager was mocked. A build-time
  check (`build/`, never in the suite) should run the version managers' install commands in an isolated folder. Not built: T-105.

## Order of work

Each slice is releasable alone.

| Slice | Contents | Breaking |
|---|---|---|
| 1 | `tools.json`: read, write, migrate; typed artifacts. Today's code uses it in place of the three files | no |
| 2 | The setup step in `Install-DFTool`, with `Fresh`, `Follow`, `Skip`, `KeepXdg`, `-Pending`, `verify` with `needs-action`, and desktop config; `requestedBy`, with `manual` tools loading in every shell. Delivered in two parts | no |
| 3 | Backing out (D16); the lighter load, driven by the record (D26, D30); `Sync-DFTool`; `Get-DFToolLocation`; the old commands go. In five chunks | **yes** |
| 4 | Updates: `Update-DFTool` and the update pickers put back what an update broke; the status names it (D37 to D42). It also covers updates made by other apps. In five chunks | no |
| 5 | Relocate. Not built: T-104 | no |

Slice 3 must follow slice 2: until setup is explicit and covers existing data, a lighter load would
leave tools unloaded with no way to finish.

T-92 (Python's Scripts folder) isn't part of this work. It's solved with T-97, which decides which Python
you and DotForge's tools use (2026-12-28).
