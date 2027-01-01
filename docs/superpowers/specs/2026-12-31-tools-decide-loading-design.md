# Your config decides what loads

**Status:** agreed, 2026-12-31, through the reviews you sent. They refined L4, L8, L9 and L11. Built the same day. An independent review and trials
in a virtual machine then added L12 and the rules under [What the review changed](#what-the-review-changed). [Plan](../plans/2026-12-31-tools-decide-loading.md).
**Reopens:** D26 in the [tool setup design](2026-12-24-tool-setup-design.md), which you chose on 2026-12-26. D25 stays. D27 stays, for a new reason.
**Piece 1 of 4** of the tool lifecycle. Later, each with its own short spec: status, setting up tools you already have, and release.

## What it's for

Today a tool you delete from `Tools` keeps loading, because DotForge's record still lists it. So the config doesn't tell you what a new
shell will load. After this change:

- **The config** says what you want loaded.
- **The record** says what DotForge did on this PC, so whether a tool can load and what may be uninstalled.
- **Taking a tool out of `Tools`** stops it loading in new shells. The program, its settings and its setup stay.
- **Uninstalling** is always a separate request.

```powershell
Tools = @('+core', '+git', 'starship', '+manual')
```

`+manual` is new: the tools you installed by name on this PC.

**Not part of this:** new columns in `Get-DFToolStatus`, a "set up only" command, letting go of a tool without uninstalling it, and unloading a tool
from a shell that is already open.

**It would be a failure if** a new shell got slower, if a program stopped being found because its package manager no longer loads, or
if taking a line out of `Tools` ever uninstalled something by itself.

## Decisions

| | Decision | Status | Choice |
| --- | --- | --- | --- |
| L1 | What decides which tools load (was D26) | selected | `Tools` |
| L2 | A tool installed by name, when `Tools` has no `+manual` | selected | Loads in this shell only, and says so |
| L3 | Helpers: tools that another tool needs | selected | The record says what each program needs |
| L4 | The config is missing or has a mistake in it | selected | Depends on the mistake: see the table |
| L5 | A tool installed by name that `Tools` names later | selected | It stays "installed by name" |
| L6 | Which groups come from the record | selected | `+manual` and `+managed` |
| L7 | No `Tools` line, or an empty one | selected | No line means `+manual`; empty means nothing |
| L8 | What `Sync-DFTool` does with tools you took out | selected | Names them; `-Prune` offers to uninstall |
| L9 | Whether `-Prune` can run without a question | selected | No |
| L10 | A record entry for a tool with nothing to set up (D27) | selected | Stays |
| L11 | Installing while the config has a mistake in it | selected | `Install-DFTool` stops, as `Sync-DFTool` does |
| L12 | How a command finds a program that this shell didn't load | proposed | It loads the program's package manager first, in that shell |

### L1. What decides which tools load

| Option | For | Against |
| --- | --- | --- |
| **`Tools`** _(selected)_ | One place tells you what loads. The same config loads the same tools on every PC. "Deleted, but still loaded" goes away | Editing the config changes your next shell, even by accident. Helpers need a rule of their own (L3), and so does a broken config (L4) |
| `Tools` plus everything in the record (D26, today) | An edit never changes a shell by surprise. A broken config still gives you your tools | The config doesn't tell you what loads. Trying a shell without a tool takes a second setting, `ExcludeTools` |

**Why:** the reasoning is mine, and both reviews of 2026-12-31 agree. D26 was chosen because a tool could end up "installed but not loaded, for no
recorded reason". There is a reason: your config doesn't ask for it.

### L2. A tool installed by name, when `Tools` has no `+manual`

You run `Install-DFTool glow`, and `glow` isn't in `Tools`.

| Option | For | Against |
| --- | --- | --- |
| **It loads in this shell only, unless `Tools` has `+manual`** _(selected)_ | You choose: a strict list, or a list plus what you install by hand | Everyone who wants today's behavior has to add `+manual` once |
| It loads in every shell, as today | Installing is enough | `Tools` still isn't the full answer, which is the point of L1 |

**Why:** it follows from L1. To soften the drawback, the example configs get `+manual`, and `Install-DFTool` says what to do:

```text
glow is loaded in this shell only. For every new shell, add 'glow' or '+manual' to Tools in ~\.config\dotforge\config.psd1.
```

When your settings came from `Start-DFSession -Config` instead, it says "to Tools in the settings you pass to Start-DFSession". With no config file yet, it says
to make one, and shows the line.

### L3. Helpers: tools that another tool needs

You ask for `hexyl` and install it from cargo. That brings `cargo` and `rustup`, which aren't in `Tools`. Hexyl is only found when they load,
because rustup puts cargo's folder on `PATH`. Today they load because they're in the record. With L1 alone they would stop, and hexyl would be
"missing".

| Option | For | Against |
| --- | --- | --- |
| **The record says what each program needs, and that loads with it** _(selected)_ | Exact: a helper stops loading when nothing that loads needs it. Several programs can share one. Installing from another source replaces the list | A new field in the record. It covers only programs that DotForge installed: for others, put the manager in `Tools` until piece 3 |
| Every tool marked as a helper keeps loading | Nothing new to record | A helper loads forever, even when nothing needs it. One you had in `Tools` and took out isn't marked, so its programs disappear |
| Work it out in every new shell | Nothing new to record | More work at startup, and it guesses: a role can't tell which of its tools you picked |

**The rule:** having installed a program doesn't by itself mean its manager must load. When the program is only found after the manager loads, that is
recorded when it's installed, and followed in every new shell.

**The relationships there are today:**

| Relationship | Example | Loads by itself today? | After |
| --- | --- | --- | --- |
| Needs a named tool (`requires`) | PSFzf needs fzf, cargo needs rustup, npm needs node, lazygit needs git | Yes, from its tool record | The same |
| Needs any tool with a role | inshellisense needs a JavaScript runtime | No. It can also come from outside DotForge, and DotForge never picks one for you | The same |
| Its package manager must load for it to be found | bun, pnpm, fnm and mise; cargo through rustup; npm through node, when node came from fnm or mise | Only because it's in the record | Recorded as needed |
| Its package manager needn't load | scoop, winget, choco | Not needed | Not recorded |
| Finishes another tool's setup | node, for an fnm without a default version | Only because it's in the record | Loads along with fnm. This never sets the order |
| Only an order (`after`) | zoxide after starship | Never makes a tool load | The same |

- **What each kind of link does:**

  | Link | Makes the other tool load? | Decides the order? |
  | --- | --- | --- |
  | `requires` (tool record) | Yes | Yes |
  | `needs` (this PC's record) | Yes | Yes |
  | `finish` (tool record) | Only one that is set up here, and that came from the tool it finishes | No |
  | `after` (tool record) | No | Yes, when both load |

  None of them installs anything in a new shell, and none loads a tool that `ExcludeTools` names. A node from winget isn't fnm's, so fnm doesn't bring it along.
- **No circles:** node from fnm needs fnm, so fnm loads first. Fnm needs node only to finish its setup, once. That second link makes node load along with
  fnm, and has no say in the order.
- **Which managers must load** is a new field in their tool records, so DotForge's core never names one. They are bun, pnpm, fnm, mise, cargo and npm. What pipx, uv and pymanager
  install is found without them.
- **`ExcludeTools` always wins.** An excluded helper doesn't load. The program that needs it still loads if it's found without it, and is otherwise missing, with a
  status that names the helper.
- **More than you asked for:** a helper loads completely. Fnm also brings its hook for changing folders, and mise its project settings. Loading only the
  `PATH` part of a manager is a later idea.
- **Helpers marked by a development build before this** don't say who needs them. They stop loading. This PC has none.

### L4. The config is missing or has a mistake in it

Tried on today's code: with a typo in the file, DotForge warns that "no tools are configured", and then loads every tool in the record. The warning is wrong.

A mistake in one name isn't the same as a file that can't be read:

| What is wrong | A new shell loads | Message |
| --- | --- | --- |
| There is no config file | Nothing | Where to make one |
| The file can't be read (a missing quote or bracket) | Nothing | The file, the line and the mistake |
| `Tools` isn't a name or a list of names | Nothing | What it should look like |
| `Tools` itself is misspelled (`Tool = …`), and there is no real one | Nothing | "Did you mean `Tools`?" |
| One name or `+group` in `Tools` is unknown | All the others | The name, and the likely right one |
| Another setting is misspelled | Everything in `Tools` | The setting, and the likely right one |
| Nothing: `Tools = @()` | Nothing | None: you asked for it |

The options for the first four:

| Option | For | Against |
| --- | --- | --- |
| **Nothing loads, and the message says what to do** _(selected)_ | Never a half-right shell. The message becomes true | One missing quote, and your next shell has no prompt theme or aliases until you fix it |
| Everything in the record loads, as today | You keep your tools | `ExcludeTools` and `Defaults` can't be read either, so tools you excluded load, and another tool can win a role |
| Use the last config that worked | An almost normal shell | A copy to keep, and an easy way to miss that your edit did nothing |

The options for one unknown name:

| Option | For | Against |
| --- | --- | --- |
| **Load the others** _(selected)_ | A misspelled `zoxide` doesn't cost you your prompt. It works like this today | You can miss the warning, and wonder where zoxide is |
| Load nothing | You can't miss it | One wrong letter takes everything away |

**Undoing is stricter than loading.** While the config has any of these mistakes, also a single unknown name or setting, nothing is offered for uninstall and no git setting is
put back. A setting that no longer exists and an unknown role in `Defaults` count as well. A mistake must never look like a request to remove something.

### L5. A tool installed by name that `Tools` names later

The record keeps one reason per tool, and the config replaces "installed by name". Tried on today's code: install a tool by name, add it to `Tools`, take it out
again. `Sync-DFTool` then offers to uninstall it, and does if you say yes.

| Option | For | Against |
| --- | --- | --- |
| **"Installed by name" stays until you remove the tool** _(selected)_ | Your request is never lost. One rule | With `+manual`, taking `glow` out of `Tools` doesn't stop it if you once installed it by name. Its status says so, and `ExcludeTools` stops it |
| The config replaces it, as today | Taking it out of `Tools` always stops it | The problem above |
| Only a line with the tool's own name replaces it, not a `+group` | Closest to what people mean | Two rules, and the result depends on whether a command ran in between |

**Why:** the reasoning is mine. The other mistake is worse: offering to uninstall something you asked for. Tools whose mark was already
replaced can't be told apart any more, so they stay as they are.

### L6. Which groups come from the record

| Option | For | Against |
| --- | --- | --- |
| **`+manual` (you installed it by name) and `+managed` (DotForge set it up here)** _(selected)_ | `+manual` covers L2. `+managed` gives today's behavior to anyone who wants it | Their contents differ per PC |
| `+manual` only | Less to explain | No way back to today's behavior |
| Also `+installed`, `+configured` and `+all` | Fits more ways of working | Only tools that are set up can load, so these mostly add "not set up" messages, and `+installed` looks for 111 tools in every new shell |

Both only choose among what is on this PC. They never cause an install, and they don't count as "the config asked for it". They work in `Tools` only: in `ExcludeTools`
or `Install-DFTool` they give a message. `Get-DFToolGroup` lists them.

### L7. No `Tools` line, or an empty one

| Option | For | Against |
| --- | --- | --- |
| **No line means `+manual`; `Tools = @()` means nothing** _(selected)_ | Someone who only uses `Install-DFTool` needs no list | Two things that look alike differ |
| Both mean nothing | One rule | Installing a tool never seems to work until you write a list |

This is only for a config without the mistakes in L4. A misspelled `Tools` never counts as "no line".

### L8. What `Sync-DFTool` does with tools you took out

| Option | For | Against |
| --- | --- | --- |
| **It adds, and names the ones you took out. `Sync-DFTool -Prune` also offers to uninstall them** _(selected)_ | Syncing is always safe. Uninstalling is a clear request | One more switch. Programs you no longer use stay until you ask |
| One plan for both, as today | One command makes the PC match | You can't add without being asked about removals |

**Why:** taking a tool out already stops it loading, so sync no longer has to do anything about it. Its "stop loading" step goes away.

- A plain sync names only what `-Prune` could offer: a tool that DotForge installed, and that nothing on this PC still needs. It doesn't ask the package managers, which takes
  seconds, so it promises no more than "`Sync-DFTool -Prune` says whether it can be uninstalled, and asks first".
- `-Prune` keeps a package manager that still has packages of its own, or that can't say which ones it has, and one that the same run installs something with.
- A plain sync never changes the record of a tool you took out, so a later `-Prune` still knows about it. Today "stop loading" erases that.
- `-Prune` keeps every check there is now: only what DotForge installed, from the same source, not needed by anything else, not shared, not installed by name, and never when
  `Tools` is empty or names something unknown. With `+managed` in `Tools` it finds nothing, because you still ask for everything.
- `-Prune` needs at least one tool or shipped group in `Tools`. With only `+manual` or `+managed`, or without a `Tools` line, the config says what to load, not what this PC should have, so
  nothing is offered.
- Your git settings from before a signing tool are put back by a plain sync, when the role really no longer names that tool. What you changed since stays yours, and L4 decides
  when it doesn't happen at all.
- A helper that nothing needs any more stays installed. Offering those is a later idea.
- "Prune" already means removing old versions of a module. The glossary gets both meanings.

### L9. Whether `-Prune` can run without a question

| Option | For | Against |
| --- | --- | --- |
| **No. With `-Confirm:$false`, `-UseDefaults` or no one to ask, it only adds, and says that uninstalling needs your answer** _(selected)_ | Nothing is uninstalled without a person saying yes. A script never stops at a question | A script has to use `Remove-DFTool` |
| `-Confirm:$false` skips the question, as today | Works in a script | It breaks that rule. Tried on today's code: `Sync-DFTool -Confirm:$false` uninstalls without asking |

### L10. A record entry for a tool with nothing to set up

| Option | For | Against |
| --- | --- | --- |
| **`Install-DFTool` and `Sync-DFTool` still write one** _(selected)_ | `+managed` and `-Prune` know about it. Nothing to change | Entries with little in them |
| Only when DotForge installed it, or you did by name | A smaller record | `+managed` leaves some tools out, for a reason that's hard to see |

Such a tool loads without an entry, as now.

### L11. Installing while the config has a mistake in it

Tried on today's code: the config names `bat` but has a missing bracket, and you run `Install-DFTool bat`. DotForge can't see that the config names it, says nothing, and marks bat
as installed by name. With L5 that mark would stay.

| Option | For | Against |
| --- | --- | --- |
| **`Install-DFTool` reads the file again first, and stops with the same message as a new shell** _(selected)_ | Nothing wrong is written to the record. After you fix the file, it works without a new shell | You can't install anything until the file is right |
| It installs, and marks nothing | You can go on | The tool is in no list, so no new shell loads it, and nothing says why |
| It installs and marks it as installed by name, as today | You can go on | The wrong mark stays |

**Why:** fixing a bracket is less work than finding a wrong mark later. Settings you passed with `Start-DFSession -Config` are used as they are, and the file isn't read.

| The config | `Install-DFTool <name>` | `Sync-DFTool` | `Sync-DFTool -Prune` |
| --- | --- | --- | --- |
| No file yet | Goes on, for a new PC | Stops | Stops |
| Can't be read, or `Tools` is wrong or misspelled | Stops | Stops | Stops |
| One unknown name, group or setting | Goes on, with a warning | Adds the others | Adds the others, uninstalls nothing |
| `Tools = @()` | Goes on | Adds nothing | Uninstalls nothing |
| Only `+manual`, `+managed`, or no `Tools` line | Goes on | Installs nothing new | Uninstalls nothing |
| Without mistakes | Goes on | Adds | Adds, and asks before it uninstalls |

### L12. How a command finds a program that this shell didn't load

Found by the review. Hexyl came from cargo, and you take it out of `Tools`. New shells no longer load cargo, so hexyl isn't on `PATH` there. Every command that checks whether a tool is installed
looks on `PATH`, and so said that hexyl isn't installed: sync didn't name it, `Remove-DFTool` didn't find it, and putting it back in `Tools` installed it a second time.

| Option | For | Against |
| --- | --- | --- |
| **The command first loads the package manager that the record says the program needs, in that shell only** _(proposed)_ | Uses what the record already has. Finds the program exactly as a new shell would | That shell then has the manager, with its variables and folder, until you close it |
| Record each program's folder, and look there | Nothing is loaded | A second place to keep right: fnm's folder changes with each shell, and an update can move a program |
| Ask the package manager for its list | The manager knows best | Seconds for each manager, each time. fnm and mise have no list |

**Why:** it's the same rule as in L3, so there's only one answer to "is it here?". The reasoning is mine. Only commands that you run do this (`Install-DFTool`, `Sync-DFTool`,
`Update-DFTool <name>`, `Remove-DFTool`), never a new shell, and never for a manager in `ExcludeTools`.

## What changes for you

**On this PC, nothing.** All 58 tools in the record are in `Tools`, and none is a helper or installed by name (checked 2026-12-31).

| You do | Today | After |
| --- | --- | --- |
| Take `lsd` out of `Tools` | It keeps loading | New shells don't load it. The program stays |
| Take out `+git`, with `delta` also named in `Tools` | delta stays | The same |
| `Install-DFTool glow`, not in `Tools` | Loads in every shell | Loads in every shell only with `+manual` |
| `Sync-DFTool` after taking a tool out | Offers to uninstall it | Names it. `-Prune` offers |
| Forget a quote or bracket in the config | A wrong warning, and your tools load | A right warning, and nothing loads |
| Misspell one tool in `Tools` | A warning, and the others load | The same |

- **The last release (0.7.0) isn't affected.** D26 has only been in development builds since 2026-12-30, so nobody else has to change over.
- **Updates:** `Update-DFTool` without a name covers loaded tools, so it no longer covers one you took out. `Update-DFTool lsd` and the update
  pickers still do.
- **What setup made stays:** links and desktop settings of a tool you took out remain until you remove it. Piece 4 adds a way to let go of them.
- **Git settings** of a signing tool you took out are put back today by sync's "stop loading" step. That step goes away, so a plain sync does this itself.
- **An open shell** keeps what it has loaded, as now. It keeps its settings too, when you run `Start-DFSession` again with a config that has a mistake in it.

## Tests

| Case | Expected |
| --- | --- |
| A tool in the record but not in `Tools` | Isn't loaded, and leaves no alias, variable or message |
| The same with `+managed`; one installed by name with `+manual` | Loads, and its status names the group |
| Each row of the table in L4, and no `Tools` line | What the table says; `+manual` |
| `Tool = @('bat')`, with a tool installed by name | Nothing loads |
| Any mistake in the config, then `Sync-DFTool` with and without `-Prune` | Nothing is offered for uninstall, and git's settings stay |
| `Install-DFTool` with a missing bracket in the file | Stops. The record is unchanged |
| `Install-DFTool` by name, with a config file, with `-Config`, and with neither | Each message says where to add it |
| Installed by name, then in `Tools` or a `+group`, then out again | Still installed by name. Never offered for uninstall |
| hexyl from cargo, with cargo and rustup not in `Tools`, in a new PowerShell process | Hexyl is found. Without hexyl, neither loads |
| Two programs from cargo; take one out, then the other | Both still load after the first, and not after the second |
| hexyl again, now from scoop | Neither loads for it |
| node installed to finish fnm, with either one in `Tools` | Both load, fnm first, without a warning about a circle |
| fnm in `Tools`, and a node from winget, or an excluded node | Node doesn't load because of fnm |
| The same with cargo or rustup in `ExcludeTools` | Neither loads. Hexyl's status names cargo if hexyl isn't found |
| `+managed` with a program you uninstalled yourself | Sync doesn't bring it back |
| Sync, then `Sync-DFTool -Prune` | The second still offers what you took out |
| `-Prune` with `-Confirm:$false`, `-UseDefaults` or no one to ask | Asks nothing, uninstalls nothing, and says why |
| `-Prune -WhatIf` | Shows what it would offer |
| `-Prune` after `Tools` went from `+core` and `+manual` to only `+manual` | Offers nothing |
| Startup time with your config, before and after | No difference that can be measured |
| hexyl from cargo, taken out, in a shell that didn't load cargo: sync, `-Prune`, update, remove, put back | Each finds it. Putting it back installs nothing |
| A program installed by name needs cargo, and rustup is taken out | `-Prune` keeps rustup, and names cargo |
| bun or pnpm taken out with packages in it, or with a list that fails | `-Prune` keeps it, and says why |
| pnpm and a program from pnpm, installed in one run | Both are installed and found |

## What the review changed

A reviewer who hadn't seen the work read it after task 5 and ran cases of their own. No case uninstalled anything without an answer. These rules were missing or wrong, and are built now:

- **"Needed" counts every tool on this PC, loaded or not,** and everything those tools need in turn. Before, `-Prune` offered rustup while hexyl, installed by name, still needed cargo.
- **A package manager with packages stays** when you take it out of `Tools`, also in a shell that didn't load it. A manager whose list fails counts as "can't tell", not as empty.
- **A tool whose required tool is gone doesn't load,** whichever list it comes from (`Tools`, `+manual`, `+managed`). Its status names what is missing.
- **The order of the names in `Tools` never matters.** A tool that one in `Tools` requires counts as asked for, so a sync installs it when it's missing.
- **With only `+manual` or `+managed`, a sync installs nothing,** as the table in L11 says. It used to install what a tool in the record requires.
- **A config file that another program has locked** gives one message, which says so.
- **`Defaults` that isn't a table** is ignored with a warning, and stops uninstalling like any other mistake.

The trials in the virtual machine found four more, all about package managers:

- **pnpm 11 puts programs in `PNPM_HOME\bin`,** and refuses to install while that isn't on `PATH`. DotForge only added `PNPM_HOME`.
- **A manager installed by the same run is loaded before it installs something,** not after.
- **winget's pnpm** is `pnpm.exe`, and DotForge looked for `pnpm.cmd`.
- **bun's list couldn't be read** in a console that isn't set to UTF-8, which is Windows' default, so bun's packages looked like they weren't there.

Left as they are:

- When DotForge says to run `Install-DFTool <tool>` for a tool that only `+managed` loads, running it marks the tool as installed by name. That follows from L5.
- A config file with two `@{ }` tables in it uses the first one and says nothing (T-113).

## Later pieces

- **2, status:** what is installed, set up, asked for and loaded, also for tools you haven't asked for.
- **3, setting up tools you already have,** with a promise never to install anything. It must also find what such a program needs, or the same program would behave differently
  depending on who installed it.
- **4, release:** let go of a tool and keep the program.
