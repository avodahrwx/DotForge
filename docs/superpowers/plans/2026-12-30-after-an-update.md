# Slice 4: tools keep working after an update (T-91)

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to work through the
> steps, one chunk at a time. Tasks use checkbox (`- [ ]`) syntax for tracking.

**Goal:** when an update breaks something DotForge made, DotForge notices, puts it back, and says so in one line. In the end that
works no matter who ran the update: DotForge, a picker, or another app such as UniGetUI.

**Status:** draft, 2026-12-30, revised the same day. You answered D37 (no `Repair-DFTool`) and D38 (put DotForge's desktop
settings back), and added updates made outside DotForge. D41 needs your answer, but only before chunk 5.

The words are in the [glossary](../../glossary.md). Every decision, with its options, is in the
[spec](../specs/2026-12-24-tool-setup-design.md#decisions).

## One question for you, before chunk 5

**How may DotForge notice an update that another app made?** (D41) I recommend one quick look when a shell opens: did a
program's file change since the last time? That takes 2 to 4 ms for all your tools. Only a tool that did change is checked, after your
prompt appears. It would be a new exception to "a load doesn't check", so it's your decision.

## What can break

An update can break only a few things:

| What | Example | What DotForge does |
|---|---|---|
| A file DotForge copied is gone | btop's themes, which sit beside the program | Puts it back |
| A link DotForge made is gone | uv's tools folder | Puts it back |
| A variable or Path folder DotForge set for desktop apps was changed or removed | `FNM_DIR` | Puts it back (D38) |
| Something of yours changed: your own variable, a config file | your own `BAT_CONFIG_DIR` | Tells you, and touches nothing |
| The tool needs one more thing | fnm lost its default Node | Tells you what to run |

**How it knows the update did it (D39):** the record remembers what was in place at the last check, and the date and size of the
program's file. A piece that is gone while the program is newer was the update's doing. A piece that is gone while the program is
the same was probably deleted by you, so it's left alone.

An update that DotForge runs is exact, because it also looks just before. For an update made elsewhere there is one gap: if you delete
a piece and another app updates the tool before DotForge's next check, the piece comes back. One line tells you.

## How the managers differ

DotForge assumed they all update the same way. They don't:

Tried for real on 2026-12-30: 20 updates in Windows Sandbox.

| | scoop | winget | choco |
|---|---|---|---|
| **What an update does** | Makes a new folder for each version, and points `current` at it | Replaces the download's files, or runs the program's own installer | Updates the package's folder, or runs the program's own installer |
| **Files beside the program** | Lost, unless the package keeps that folder | Lost when the download has its own subfolder (bat, btop). Kept otherwise (bw, fnm, uv, starship) | Kept, unless the subfolder is named after the version (bat) |
| **Links beside the program** | Lost | Same as files | Lost. Kept with the program's own installer (starship) |
| **Folder variables** | Removed and set again on **every** update | Left alone | Left alone |
| **DotForge's Path folder** | Kept | Kept | Kept |
| **The program's date** | Changes | Changes | Changes: choco makes a new launcher each time |
| **Needs administrator rights** | no | for some programs | usually |

When a link was lost, the data it pointed to was always safe.

| | npm | uv | cargo | PowerShell Gallery | uv's own script |
|---|---|---|---|---|---|
| **Files and links beside the program** | Lost: the package's folder is replaced | Kept | Kept | Left in the old version's folder, which stays | Kept |
| **Variables and Path** | Left alone | Left alone | Left alone | Left alone | Left alone |
| **The program's date** | Changes | Changes | Changes | A new folder | Changes |

**Not tested:** Claude Code's own updater. It couldn't check for updates in the sandbox.

Ten of DotForge's tools set variables in their scoop package. For eight of them (bun, fnm, oh-my-posh, pnpm, rustup, tealdeer,
tlrc and uv), one is a variable DotForge sets too. You have none of those eight from scoop.

DotForge doesn't need to know any of this to repair a tool: it compares what was there before with what is there now (D39). So the
facts are written down, not built in (D42).

## The two rules still hold

1. **Completely or not at all** (D16). A repair that fails is backed out, and you're told why. The tool still loads.
2. **A load doesn't check** (D8, D30). Chunks 1 to 4 keep that completely. Chunk 5 needs the exception in D41.

## The chunks

Each chunk is merged and tried on its own. None changes what loads, and none breaks an existing command.

| Chunk | What you get |
|---|---|
| 1 | `Get-DFToolStatus` says what is broken and how to fix it |
| 2 | We know how each manager updates, from real updates |
| 3 | `Update-DFTool` repairs what an update broke |
| 4 | The update pickers do the same |
| 5 | So do updates made by another app, such as UniGetUI |

## Chunk 1: the status says what is broken

**You'll notice:** a line like this when a DotForge file or link is gone, however it happened (the wording may change):

```text
~\scoop\apps\btop\current\themes\catppuccin_mocha.theme is gone; Install-DFTool btop -Redo puts it back
```

Today the status covers a link whose target is gone, and settings for desktop apps. It misses DotForge's own files and links.

- [x] First, check in a sandbox that `-Redo` puts back each kind of piece in the table above, one at a time. If it misses one, fix that here
      - It missed four, now fixed: a variable an update changed, a link whose place holds an empty folder, a file whose program
        moved, and a link whose data is gone
- [x] Add one check that lists what is missing of the things DotForge made for a tool. Every later chunk uses it
- [x] Have setup record what is in place and the program's date and size, so a later check can compare (D39)
- [x] Show the result in `Get-DFToolStatus`, with the command that fixes it
- [x] Test that a load doesn't run the check, and that nothing of yours is ever listed as broken
- [x] Merge, and check that your 46 tools show no false warnings

## Chunk 2: how each manager updates

**You'll notice:** nothing yet. This chunk replaces guesses with facts, because the next three depend on them.

- [x] Update real packages with scoop, winget and choco in a throwaway Windows (Windows Sandbox), never on your PC. For each, note
      what happens to extra files, links, variables, Path folders and the program's date
- [x] Do the same for the other sources DotForge installs from: npm, uv, cargo, the PowerShell Gallery and vendors' own scripts
      (Claude Code's updater couldn't be tried)
- [x] Record the results (D42, `docs/external-dependencies.md`), and check them against the table above
- [x] Look for DotForge tools that put files beside the program, and move those files where an update can't reach, when the tool allows it.
      Only btop does, and it can't look anywhere else. Its themes survive a scoop update but not a winget one, so chunk 3 puts them back
- [x] Found on the way: removing a winget package failed where winget's terms were never accepted. Fixed
- [x] Review this plan with you if a result changes it, then merge. D42 changed: the facts are written down, not built in

## Chunk 3: `Update-DFTool`

**You'll notice:** nothing, unless an update broke something. Then:

```text
btop was updated. The update removed 4 files DotForge made; they're back.
fnm was updated. The update changed FNM_DIR for desktop apps; it's ~\.local\share\fnm again.
```

- [x] Look at the tools being updated before and after the update, also when the update itself fails
- [x] Put back what the update broke, using the same steps as setup, so a failure is backed out and explained
- [x] Report what changed of yours, with the old and new value, and touch nothing
- [x] Report a tool that needs action after the update, with the command to run
- [x] When the record can't be read, still update, and say in one line that nothing was checked
- [x] Test each row of "What can break" with a fake manager that breaks exactly that, the way chunk 2 found. Test that something you deleted earlier stays gone
- [x] Try it in a sandbox, then merge. fnm through scoop got its variable back, and btop through winget its three themes; the one deleted
  before the update stayed gone. A real failed btop update left everything as it was

## Chunk 4: the update pickers

**You'll notice:** the same lines after you update something in the winget, scoop or choco picker.

A picker's "update all" doesn't say which tools it touched. So it checks every tool DotForge set up (D40). Tools with nothing an update could break are
left out. On your PC that leaves 16 of 47, about 0.25 s before the update and 0.25 s after.

- [x] Run the same check around the update pickers, once per picker, not once per package
- [x] Do nothing when the picker is closed without updating
- [x] Test it with fake pickers, for one package, several, and "update all"
- [x] Try real updates in a sandbox: "update all" through scoop (fnm), and one package through winget (btop)
- [ ] Merge, and try it on your PC the next time you have updates

## Chunk 5: updates made by another app

**You'll notice:** after UniGetUI, or a plain `scoop update`, changes a tool, your next shell says something like:

```text
DotForge: fnm was updated outside DotForge, which changed FNM_DIR. It's ~\.local\share\fnm again.
```

This follows my recommendation for D41, and changes if you choose otherwise.

- [ ] Measure the quick look on your PC. If opening a shell gets noticeably slower, this chunk doesn't merge
- [ ] Check only the tools whose program changed, after the prompt appears, and repair them as in chunk 3
- [ ] Make this shell right too: it started with the variable the update changed. Tell DotForge's old value from one you set yourself
- [ ] When several shells open at once, let only one of them do the repair
- [ ] Test it with updates made the way UniGetUI makes them. It runs scoop without your profile, so DotForge isn't loaded then
- [ ] List the new check and its reason in the spec (D30) and in the safety guide
- [ ] Merge. Then close T-91, and move relocating to its own item for after 1.0 (D4)

## What this doesn't cover

- **Until chunk 5,** nothing notices an update made outside DotForge by itself. From chunk 1 on, the status shows it when you ask, and
  `-Redo` fixes it.
- **Desktop apps,** between an update made elsewhere and your next shell: they can see the changed variable until then.
- **Moving your data** into the XDG folders (Relocate): slice 5, after 1.0.

## Rules for every chunk

- Nothing of yours is changed, overwritten or uninstalled without asking.
- A record that can't be read is never overwritten (D17).
- No tool or manager name in core code.
- No test runs a real package manager or touches the real user environment.
- Docs, changelog and generated files are updated, and the full suite and CI are green, before the next chunk starts.
- Trying it on your PC needs your go-ahead each time.

## What was checked

On 2026-12-30, on this PC and in the code. Nothing was changed.

- **Nothing is broken now.** All 46 loaded tools are completely set up.
- **Checking all 46 takes 0.15 to 0.29 s,** plus 0.3 s once to load the setup code. That's small next to an update.
- **Little on this PC can break:** 19 files DotForge copied (carapace and delta), 2 links (bitwarden and uv) and 3 desktop
  variables (fnm and npm). That's why this slice is small.
- **scoop** (its own code, on this PC): each update removes the package's variables and sets them again. It keeps btop's themes,
  because the package asks for that.
- **winget** ([documentation](https://learn.microsoft.com/windows/package-manager/winget/upgrade)): what happens to the old
  version depends on each package and its installer. Chunk 2 has since tried it.
- **choco** ([documentation](https://docs.chocolatey.org/en-us/why/)): only files it installed, and that haven't changed, are removed.
  You don't have choco; chunk 2 tried it in a sandbox.
- **UniGetUI** can run a command after an update, but only after you unlock that setting as administrator.
- **Reading the date of 64 program files takes 2 to 4 ms.** That date changed in every update chunk 2 tried.
- **`Update-DFTool` checks nothing after an update today,** and neither do the pickers.
