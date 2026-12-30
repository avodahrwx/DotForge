# Slice 3: a shell load that only loads (T-91)

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to work through the
> steps, one chunk at a time. Tasks use checkbox (`- [ ]`) syntax for tracking.

**Goal:** all the slow work happens once, when a tool is set up. Opening a shell only loads. A setup that fails leaves
the tool as it was and tells you why.

**Status:** agreed 2026-12-29, all five chunks built. D31 and D32 were answered on 2026-12-30.

The words are in the [glossary](../../glossary.md). Every decision, with its options, is in the
[spec](../specs/2026-12-24-tool-setup-design.md#decisions).

## The two rules

1. **Setup works completely or not at all** (D16). When a step fails, DotForge backs out and explains.
2. **A load doesn't check, scan or repair** (D30). Each exception is listed in the spec with its reason.

## The chunks

Each chunk is merged and tried on its own. You agree to one at a time, and later ones may change as we learn.

| Chunk | What you get | Changes what loads? |
|---|---|---|
| 1 | A failed setup backs out and explains itself | no |
| 2 | The record knows everything a load needs | no |
| 3 | `Sync-DFTool` and `-Redo` | no |
| 4 | The lighter load | **yes** |
| 5 | The old commands are gone | no |

## Chunk 1: back out and explain

**You'll notice:** a failed setup never leaves pieces behind. An example (the wording may change):

```text
bat wasn't set up. Everything was put back as it was.

  Failed at   copy ~\.config\bat\config
  Reason      Access to the path is denied. Another program may have the file open.
  Undone      1 link, 2 folders, and bat itself (installed by this run)
  To fix      Close programs that use ~\.config\bat, then run: Install-DFTool bat
  Details     ~\.local\state\dotforge\logs\install-2026-12-29.log
```

- [x] Give every kind of step its undo, and undo a failed run's steps in reverse order
- [x] Keep anything that changed after DotForge made it, and say so
- [x] Uninstall the program if this run installed it. Never uninstall one that was there before
- [x] After an interrupted run, have the next `Install-DFTool` back out the leftovers first
- [x] Make the setup scripts undoable, and make broot, btop and television fail instead of only leaving a note
- [x] Write the failure report and the log. If something can't be undone, name exactly what is left
- [x] Test every kind of step failing, an undo failing, and a run cut off after each step
- [x] Try it in a sandbox with a step made to fail, then merge

**What we learned:** the sandbox trial used the real delta and television. After a locked git config and a failed download,
the files were the same as before the run. A run killed during television's download left 9 paths behind, and the next
`Install-DFTool` put them back.

## Chunk 2: fill in the record

**You'll notice:** nothing in your shells. You run `Install-DFTool -Pending` once.

- [x] Record each tool's folders and source as it is set up
- [x] Have `Install-DFTool -Pending` add an entry for every tool that is already set up, or has nothing to set up (D27, D35)
- [x] Record which version of DotForge's setup steps this PC has, so a load can tell with one comparison (D8)
- [x] Add `Get-DFToolLocation`, and use it in every tool script that reads a folder variable (D20)
- [x] Test it with a PC set up by 0.7.0, a fresh PC, and a damaged record
- [x] Merge, install it on your PC, run `-Pending`, and check that all 46 loaded tools are in the record

## Chunk 3: `Sync-DFTool` and `-Redo`

**You'll notice:** one command makes the PC match your config, and one option repeats a setup step.

- [x] Add `Sync-DFTool`: one plan, one question. With no one to ask, it only adds (D28, D32)
- [x] Add `Install-DFTool <tool> -Redo` (D31)
- [x] Test that nothing DotForge didn't install is ever uninstalled
- [x] Try `Sync-DFTool -WhatIf` on your PC, then merge

## Chunk 4: the lighter load

**You'll notice:** shells open with no setup work. A tool that isn't set up is named in one line:

```text
WARNING: DotForge: 3 tools aren't set up, so they weren't loaded: bat, delta, fzf. Run Install-DFTool -Pending.
```

- [x] Measure each exception in D30's table on your 46 tools. Move it to setup, or list it with its reason
- [x] Load only what the record says is ready or needs action, plus tools with nothing to set up
- [x] Take the setup work out of the load, and stop carapace and delta from copying files on every load
- [x] Test that a load writes nothing but its caches, and that a tool that isn't loaded leaves nothing in the shell
- [x] Check that the load isn't slower. If it is, this chunk doesn't merge
- [ ] Merge, then compare the tools that load on your PC before and after

**Result:** a load takes 1.88 s instead of 2.09 s with 46 tools. `Resolve-DFToolConflict` and `Invoke-DFToolSetup` went
in this chunk, not in chunk 5: they only worked with the code this chunk removed.

## Chunk 5: remove the old commands

**You'll notice:** `Resolve-DFToolConflict`, `Invoke-DFToolSetup` and `Set-DFDesktopEnv` are gone (D3). The first two went in chunk 4.

- [x] Remove them, and name the replacement in every message and help text
- [x] Move the tests that still apply to `Install-DFTool`
- [x] Update the guide, with a "how to change over" page

## For your dotfiles

Before chunk 4 reaches your PC, change your restore script from `Install-DFTool -Missing -UseDefaults` to
`Sync-DFTool -UseDefaults`. The old line skips tools that are installed but not set up, and those would no longer load.

## Rules for every chunk

- Nothing of yours is changed, overwritten or uninstalled without asking.
- A record that can't be read is never overwritten (D17).
- No tool or manager name in core code.
- No test runs a real package manager or touches the real user environment.
- Docs, changelog and generated files are updated, and the full suite and CI are green, before the next chunk starts.
- Trying it on your PC needs your go-ahead each time.

## What was checked

On 2026-12-29, on this PC and in the code. Nothing real was changed.

- 27 of the 29 entries in your record have no state, and none has folders or a source. That's why chunk 2 comes before the
  lighter load.
- The setup check found nothing left to do for any of your 46 loaded tools. It took 0.18 s.
- 17 loaded tools have no entry. 16 of them have nothing to set up, and vcpkg needs one folder.
- Of the eight setup scripts, only starship's changes nothing. Three (broot, btop, television) count as finished even when
  their work fails.
- fnm puts Node and npm on the Path as it loads, so `-Pending` must run in a shell where fnm is loaded.
- `rustup`'s tool script fails without its folder variable. `bun`'s and `pnpm`'s quietly skip their Path folder.
