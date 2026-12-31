# Choosing which tool gets a command name

**Status:** built, 2026-12-31. Tested in the test suite and in the virtual machine; not yet tried by the user.
**Asked for:** a way for the user to say which tool wins a name such as `cat`, `ls` or `rm`, coordinated between coreutils, uutils,
PowerShell, eza, bat and the rest.

## What it's for

DotForge has a fixed order for each name: the specialist (bat, eza, lsd), then the coreutils that won its role, then PowerShell or
DotForge. `Defaults` changes who wins a whole role. Nothing changes one name. So today you can't have:

- coreutils, but PowerShell's `sort` and `rm`, so that `ps | sort CPU` still sorts by CPU
- bat, but `cat` from coreutils
- eza, but PowerShell's `ls`
- a list of who has each name, and why

With this, you write down only what should differ:

```powershell
Commands = @{
    cat  = 'coreutils'
    sort = 'powershell'
    rm   = 'powershell'
}
```

**Not part of this:** key bindings (roles choose those), names DotForge doesn't know (make your own alias for `g` → `git`), and a
command that edits the config for you.

**It would be a failure if** scripts or modules began to run a different `rm` or `sort`, if a new shell started slower, or if a new shell
changed anything on the PC.

## Decisions

| | Decision | Status | Choice |
| --- | --- | --- | --- |
| N1 | Microsoft's coreutils has the name in your profile | selected | `Install-DFTool` turns it off, as a step in its plan |
| N2 | You defined the name yourself, and the setting names a tool | selected | The setting wins, with a note |
| N3 | What happens to `IgnoreConflicts` | selected | `Commands` replaces it |
| N4 | The form of the setting | proposed | A name and its tool |
| N5 | The words it takes | proposed | A tool, `powershell` or `dotforge` |
| N6 | Whether related names follow | proposed | No, each name by itself |
| N7 | A choice that can't work | proposed | Warn, and use the normal order |
| N8 | Seeing who has each name | proposed | `Get-DFCommandChoice` |
| N9 | The short name for it | selected | `whence` with zsh's flags; `which` becomes `whence -c` |

### N1. Microsoft's coreutils has the name in your profile

Microsoft's installer adds code to the PowerShell profile. It changes names in the typed line before PowerShell or DotForge can look at
them. `coreutils-manager disable sort` turns one off, for every user of the PC, and needs administrator rights. This matters only
where that code runs: without it, and always with uutils, DotForge hands out the names itself and needs no rights.

| Option | For | Against |
| --- | --- | --- |
| **`Install-DFTool` turns it off, as a step in its plan** _(selected)_ | You see it and agree once. It's Microsoft's own way, and lasts through updates | Asks for administrator rights. Editing the config isn't enough: until the step has run, the name stays coreutils' |
| Only print the command, as now | DotForge changes nothing | The setting would look as if it worked, and wouldn't |
| DotForge changes the name back in each typed line | No administrator rights, works at once | Works only if DotForge's code runs after Microsoft's, and Microsoft's may load later and replace it. It also depends on more undocumented code |

A line that can't work (N7) turns nothing off: with `cat = 'bat'` and no bat, `cat` stays coreutils'.

**Why:** the reasoning is mine. It follows what was settled for coreutils: only `Install-DFTool` turns names on or off, never a new shell.
It would now also do so for a coreutils you installed yourself, but only for names in `Commands`.

The step works both ways: `cat = 'coreutils'` turns `cat` on again if DotForge had turned it off. DotForge records the names it
changed and puts them back when you remove the line. If coreutils had a name off before DotForge touched it, it goes back to off.

### N2. You defined the name yourself, and the setting names a tool

For example, a function `ls` in your profile above DotForge, and `ls = 'eza'` in the config.

| Option | For | Against |
| --- | --- | --- |
| **The setting wins, with a note** _(selected)_ | The same as variables, theme settings and keys: what you write in DotForge's config beats what was there | Your function is replaced in that shell |
| Yours stays, with a note | Nothing you wrote is ever replaced | A setting that does nothing |

**Why:** the reasoning is mine. You wrote both, and the setting is the more exact one. Nothing in your profile changes. Without a line in
`Commands`, it's as it was: bat's and eza's names replace yours, and the others leave it. One defined after DotForge loads always wins.

### N3. What happens to `IgnoreConflicts`

`IgnoreConflicts = @('cat')` means "I accept coreutils' `cat`, stop warning me". `cat = 'coreutils'` says the same.

| Option | For | Against |
| --- | --- | --- |
| **`Commands` replaces it** _(selected)_ | One setting for one question | Anyone who has it must change a line |
| Keep both | Nobody changes anything | Two settings that can contradict each other |

**Why:** DotForge isn't at 1.0 yet, so this is the time. An old config still loads, and a warning gives the exact new line.
`SkipConflictCheck` stays.

### N4. The form of the setting

| Option | For | Against |
| --- | --- | --- |
| **A name and its tool** _(proposed)_ | Says exactly what changes. New tools don't disturb it | One line for each name |
| An order of tools: `@('coreutils', 'eza', 'bat')` | Short | Changes many names at once, and a new tool or command can change what you type without warning |
| A list for each tool: `bat = @{ Commands = @() }` | Close to the tool | You must look in several places to know who has `cat`, and two can claim it |

### N5. The words it takes

| Option | For | Against |
| --- | --- | --- |
| **A tool's name, `powershell` or `dotforge`** _(proposed)_ | Few words, each means one thing | `coreutils` is Microsoft's, not "whichever coreutils won". Someone with only uutils must write `uutils` |
| Also the role `coreutils`, for whichever won | Works with both | The same word would mean two things |
| Also `none` | Can turn a name off | `powershell` already does that |

- **A tool:** any in your `Tools` that offers the name: `cat = 'bat'`, `tree = 'lsd'`, `touch = 'uutils'`. A tool that lost its role
  can still have single names.
- **`powershell`:** what you'd have without DotForge: PowerShell's own command, or else a program on `PATH`. So
  `find = 'powershell'` gives Windows' `find`. If there is neither, as for `la`, the line can't work (N7): PowerShell would load DotForge again to look for the
  name, and bring DotForge's `la` back.
- **`dotforge`:** DotForge's own command: `touch`, `env`, `la`, `ll`, `top` and the like.

### N6. Whether related names follow

| Option | For | Against |
| --- | --- | --- |
| **No, each name by itself** _(proposed)_ | Nothing changes that you didn't write | To drop eza's `ls`, `ll` and `la`, you write three lines |
| `ls` takes `ll` and `la` along | Shorter | You can't keep eza's `ll` with PowerShell's `ls` |

One exception that isn't DotForge's: Microsoft's `la` exists only while its `ls` is on.

### N7. A choice that can't work

The name is misspelled, the tool isn't in `Tools`, isn't installed, or doesn't have that command.

| Option | For | Against |
| --- | --- | --- |
| **Warn, and use the normal order** _(proposed)_ | The shell works, and you know what to fix | One more warning until you fix it |
| Leave the name without a command | Strict | A typing error takes `ls` away, perhaps while you're connected over SSH |

The warning says what would work: `Commands gives 'cat' to 'coreutils', which isn't in Tools. It could go to: bat, uutils, powershell.`

### N8. Seeing who has each name

| Option | For | Against |
| --- | --- | --- |
| **A new command, `Get-DFCommandChoice`** _(proposed)_ | One list with the reason for each | One more command |
| Change `which` to do it | Nothing new to learn | `which` returns a path, and lines such as `& (which git)` need exactly that |
| Add it to `Get-DFCommandConflict` | It already knows about coreutils | That lists problems. Most names aren't one |

### N9. The short name for it

The user asked for something like `whence`, `type`, `which` or `where`, and then for zsh's flags. They don't like a `which` that can't say what
runs when you type the command.

| Option | For | Against |
| --- | --- | --- |
| **`whence` with zsh's flags, and `which` as `whence -c`** _(selected)_ | zsh does the same, and both tell the truth. A program still gives only its path, so `& (which git)` works | `which cat` gives a text, not a path, when `cat` is an alias. `which -p cat` gives the path |
| `whence`, and a hint from `which` | Nothing that uses `which` changes | `which cat` keeps giving coreutils' path while `cat` runs bat |
| `type` | bash's word for it | In PowerShell it's `Get-Content`, and `type file.txt` shows a file, as in cmd |
| `where` | cmd's word for it | In PowerShell it's `Where-Object`, used in the middle of pipelines everywhere |

**Why:** `type` and `where` are ruled out by DotForge's own rule: never take the name of a PowerShell command that does something else. PowerShell has no
`which`: it was DotForge's own.

The flags are zsh's: `-v` (a sentence, plus DotForge's reason and the others), `-c`, `-a`, `-p`, `-w`, `-f`, `-m` and `-s`, also combined (`-ca`). `-S` and
`-x` are left out.

## How it works

**The rule for each name,** first match wins:

1. the tool in `Commands`
2. the specialist (bat, eza, lsd)
3. your own alias or function
4. the coreutils that won, then PowerShell or DotForge

The last three are today's order. Without `Commands`, nothing changes.

**Typed lines and scripts stay as they are.** A coreutils gets `rm`, `sort` and `cat` only in the line you type, also when `Commands`
gives it the name. bat's `cat` and eza's `ls` are aliases, as now.

**What `whence` shows.** `whence cat` works for any command, also one DotForge has nothing to do with. It prints what runs, and `-v` adds why and who else has
the name. Without a name it lists the names that more than one tool wants, and those in `Commands`: the same as `Get-DFCommandChoice`, whose `-All` lists every
name DotForge gives out.

```text
Command Runs       Why                     Others
------- ----       ---                     ------
cat     coreutils  Commands                bat, uutils, powershell
ls      eza        DotForge's order        lsd, coreutils, uutils, powershell
rm      powershell Commands                coreutils, uutils
sort    coreutils  its code in your profile uutils, powershell
```

In the last line, `sort = 'powershell'` is in the config but waits for N1's step. `Get-DFToolStatus` says so too, with the command to run.

**One place decides.** The tools take their names as before, and then one step applies `Commands`. `Get-DFCommandChoice`, the warnings and `Install-DFTool` use
the same answers. A coreutils record gets one new field, `commandSwitch`: how its program turns commands on and off.

**At startup** it's one lookup for each name, in settings already loaded. The check for Microsoft's code exists today.

## Testing

- **In the test suite:** each word of N5 for a name of each kind (alias, role alias, typed command, picker, DotForge's own); each reason in N7; your
  own function with and without a setting; a script that uses `rm` and `sort` while `Commands` gives them to a coreutils; and that
  nothing changes without `Commands`; `whence` for an alias, a function, a program and a name that doesn't exist; and `& (which git)`.
- **In the virtual machine:** Microsoft's coreutils with its code in the profile: turn off, turn on, put back, administrator rights refused, and an
  update of coreutils. Then uutils, and both together.
- **Not on the user's PC** while they're away: coreutils there stays as it is.

## Order of work

1. Check that `coreutils-manager` turns names on and off as described, and that this lasts through an update.
2. `Commands` and its warnings. Without the setting, all existing tests must still pass.
3. `whence`, `which` and `Get-DFCommandChoice`.
4. The step for Microsoft's coreutils, and the end of `IgnoreConflicts`.
5. The guide: "Which one runs" and "Pick a side" become one short section.

## Outcome

Built as described, with these differences from the first draft:

- A line such as `la = 'powershell'` warns instead of removing the name: PowerShell loads DotForge again to look for a name it doesn't know.
- The warning about Microsoft's code now shows the line to write in `Commands`, not an administrator command.
- In the shell that ran `Install-DFTool`, the old code is still loaded, so `whence` says that a new shell gives the name away.

**Checked in the virtual machine,** with a coreutils that DotForge didn't install: names turned off and on, put back exactly as they were (also one that
was off before), the same after an update of coreutils, and uutils beside it. **Checked only in the test suite:** administrator rights refused, and a step that
fails half-way. **Not checked:** the real User Account Control prompt.
