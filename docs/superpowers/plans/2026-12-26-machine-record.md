# Slice 1: one record per machine (T-91)

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to work through the
> remaining tasks. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** `tools.json` replaces `ownership.json`, `setup-state.json` and `desktop-env.json`, with no
other change in what DotForge does.

**Status:** for your review, 2026-12-26. Spec: `2026-12-24-tool-setup-design.md`. **P1 needs your
answer.** To check that this plan works, I built it first as a prototype on the local branch
`machine-record`. It isn't merged or pushed, and can be changed or thrown away.

## What you'll notice

- One file, `$XDG_STATE_HOME\dotforge\tools.json`, instead of three. An empty `tools.lock` sits beside it.
- The first load after the update moves the old contents over and renames the old files to
  `*.migrated`. No tool is set up again.
- A record from another PC, or from before Windows was reinstalled, is set aside with one warning.
  Today it's taken as this PC's own, which skips setup that never ran here.
- If the file is damaged, one warning says so and nothing is overwritten. Today each of the three
  files has its own message.

Nothing else changes: the same tools load, with the same links and variables. Not loading tools that
aren't set up comes in slice 3.

## Checked so far

| Check | Result |
|---|---|
| Full test suite on the branch | 4,808 passed, 0 failed, 3 skipped |
| A copy of your real three files, read before and after the move | same facts, apart from psreadline's old `move` label, which now reads `clean`; both mean "uses the XDG folder" |
| Six shells writing 30 tools at once | none lost |
| Full `Start-DFSession`, 10 tools, 15 runs each | median 828 ms before, 842 ms after |

Not checked: a real update of your installed DotForge. Task 3 covers that.

## Decisions

*Recommended* needs your answer. *Proposed* is my choice, and stands unless you object.

| # | Decision | Status | Choice |
|---|---|---|---|
| P1 | A load gets about 14 ms slower | **Recommended** | Accept it until slice 3 |
| P2 | Switching the three files over | Proposed | All at once |
| P3 | Two shells writing at the same time | Proposed | A lock file |
| P4 | Going back to an older DotForge | Proposed | One-way, old files kept |
| P5 | Fields and functions only later slices need | Proposed | Add them in those slices |

### P1. A load gets about 14 ms slower

The first version cost 45 ms; most of that is gone. The rest is the larger file, the machine check and
the extra code to load.

| Option | Pros | Cons |
|---|---|---|
| **A. Accept it until slice 3** (recommended) | Slice 1 is ready now. Slice 3 removes the checks for existing data and the setup checks from every load, which should more than make up for it | About 2% slower until then. The gain in slice 3 is expected, not measured |
| B. Keep optimizing before merging | No slowdown at any point | More special-case code for a cost that slice 3 may remove anyway |
| C. Merge slices 1 to 3 together | Users never see the slower version | One large change, which D22 rejected |

**Why A:** 14 ms is within the normal variation between two loads. Slice 3 is already blocked from
merging if the load ends up slower than **today's** 828 ms, not slower than slice 1.

### P2. Switching the three files over

| Option | Pros | Cons |
|---|---|---|
| **A. All at once** (proposed) | One move, one commit to undo | A larger commit |
| B. One file at a time | Smaller commits | Three moves, and a released version could hold a half-moved state |

**Why A:** the move reads all three files together and is all or nothing.

### P3. Two shells writing at the same time

Three separate files rarely collided. One file would.

| Option | Pros | Cons |
|---|---|---|
| **A. A lock file** (proposed) | No lost entries. Works between normal, admin and SSH shells | One more, empty file. A shell can wait up to 5 seconds, then warns |
| B. A Windows mutex | No file | One made by an admin shell can refuse a normal one |
| C. Re-read just before writing, as today | Nothing new | A small gap remains in which an entry can be lost |

**Why A:** you use both admin SSH shells and normal ones on this PC, which is where B fails.

### P4. Going back to an older DotForge

| Option | Pros | Cons |
|---|---|---|
| **A. One-way, old files kept as `*.migrated`** (proposed) | Simple. You can go back by renaming the files | An older version forgets what was set up unless you rename them. A shell still open on the old version can write an old file that is then ignored |
| B. Write both formats for one release | Going back just works | Two copies that can disagree, which this slice exists to remove |

**Why A:** going back is rare, and running setup again keeps files that already exist.

### P5. Fields and functions only later slices need

The spec's record also has `state`, `source`, `executable` and `locations`, and each artifact type gets
functions to apply, check and undo it.

| Option | Pros | Cons |
|---|---|---|
| **A. Add each with the slice that uses it** (proposed) | No untested code. No field that nothing keeps correct | Slice 2 must work out `state` for entries written by slice 1 |
| B. Add them all now | The file's shape is final | Values that nothing reads or checks can be wrong without anyone noticing |

**Why A:** slice 2 has what it needs: an entry with a `choice` and finished setup is `ready`. Unknown
fields are kept on every write, so later versions can add theirs safely.

## The file

```json
{
  "schema": 1,
  "machine": "3f9c0a1b2c3d4e5f",
  "tools": {
    "delta": {
      "choice": "Fresh",
      "chosenBy": "default",
      "chosenAt": "2026-10-22T21:35:58Z",
      "setupAt": "2026-10-22T21:36:01Z",
      "artifacts": [{ "type": "gitInclude", "path": "…\\catppuccin.gitconfig" }],
      "notes": []
    }
  }
}
```

| Today | In `tools.json` |
|---|---|
| ownership `clean` (or the older `move`, `adopt`) | `choice: Fresh` |
| ownership `linked` | `choice: Follow`, with `link` artifacts |
| setup's `ranAt` and `notes` | `setupAt` and `notes` |
| setup actions | `seed`, `gitInclude`, or `setupAction` for any other kind, kept as it was |
| desktop variables and Path entries | `desktopVariable` and `desktopPath` artifacts of their tool |

The spec called the last setup type `script`. That's also the name of a DotForge tool, and a test
forbids tool names in core code, so it's `setupAction` now.

## Code

| File | Role |
|---|---|
| `Shared/DFMachineRecord.ps1` | the only code that reads, locks and writes `tools.json` |
| `Shared/DFMachineRecord.Views.ps1` | turns entries into the objects today's code expects, and back |
| `Shared/DFMachineRecord.Import.ps1` | moves the three old files over |
| `tests/DFMachineRecord.Tests.ps1` | 27 tests for the three above |

Every change goes through one function, which holds the lock, reads the newest file, changes it and
writes it atomically:

```powershell
Update-DFMachineRecord {
    param([hashtable]$Tools)
    Set-DFEntrySetup -Entry (Get-DFMachineRecordEntry -Tools $Tools -Name $Name) -Setup $setup
}
```

The existing functions keep their names and results (`Read-DFToolOwnership`, `Save-DFToolOwnership`,
`Read-DFToolSetupState`, `Complete-DFToolSetup`, `Read-DFDesktopEnvState`, `Save-DFDesktopEnvState`), so
the code that calls them barely changes.

## Global constraints

- An unreadable file is never overwritten, and never treated as empty.
- Nothing on disk changes under `-WhatIf`.
- A record that can't be written never makes a load fail.
- No tool name in core code. All writes go through `Write-DFFileAtomic`.

## Tasks

### Task 1: The code

- [x] Write the record, the views and the import, with tests
- [x] Switch ownership, setup and desktop code to them
- [x] Record ownership in two starship tests that only passed because an earlier test left a file behind
- [x] Update the guide pages, `CLAUDE.md` and the changelog; rebuild the bundle and the reference
- [x] Full suite on the branch: 0 failures

### Task 2: Review and merge

- [ ] Apply your changes to this plan and the code, if any
- [ ] Rebase `machine-record` on `main` and run `build/Test-DFFull.ps1`. Expected: `Failed 0`
- [ ] Fast-forward `main`, push, and check that CI is green

### Task 3: Try it on your PC

This changes your installed DotForge, so you run it, or ask me to.

- [ ] Copy `$XDG_STATE_HOME\dotforge` somewhere safe
- [ ] Run `./build/Publish-DFLocal.ps1 -Install` and open a new shell. Expected: no setup messages
- [ ] Run `Get-DFToolStatus`. Expected: the same tools are active as before
- [ ] Check that the folder holds `tools.json` and three `*.migrated` files
- [ ] Open a second shell. Expected: no warnings, and `tools.json` isn't rewritten

After that comes the plan for slice 2, the setup step.
