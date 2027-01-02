# Releasing tools

**Status:** approved 2027-01-01, with R12 as the last answer. Built on 2027-01-01; [what the trials and the review showed](../plans/2027-01-01-release-tools.md#task-9-2027-01-01). R15 to R18 came up while building, and wait for your opinion.

**Piece 4** of [the tool lifecycle](../../tool-lifecycle.md): stop managing a tool, and keep the software. It comes after the [corrections](2027-01-01-install-notes-design.md), and its [plan](../plans/2027-01-01-release-tools.md) has the
tasks. The reasons for the order are in the [investigation](2027-01-01-installations-investigation.md).

**New since your second review:**

- **R12:** `-Unmanaged` keeps its meaning, and `-Adoptable` is the list to adopt from. You agreed on 2027-01-01.
- **R1:** a place that can't be reached right now is never a reason to remove something.
- **R13:** the instructions are saved as a Markdown page to read, and no longer as a script.
- **R14:** something keeps its maker when another tool needs it, and a release of several tools goes by what really stays managed.

**Found while checking the assumptions, before anything was built.** Both are my proposals, and both leave more in place or say more than you approved:

- **R15:** a link to a folder stays. On this PC three programs have a path through one stored inside them, and would stop working.
- **R16:** more programs need a line than I had counted, and some need something other than a variable.

## What it's for

You adopted bat to see what DotForge does with it, and you'd rather have it on your own again. Today there is no way to say that:

- Taking bat out of `Tools` stops it loading, but what DotForge set up for it stays.
- `Remove-DFTool bat` undoes some of that, and uninstalls bat.

After this change one command ends DotForge's management of a tool. Your program stays, so does every file of yours, and you're told how to go on using your settings.

| You want to | You type |
| --- | --- |
| Stop loading bat, and keep it managed | Take it out of `Tools` |
| **Have bat on your own again** | `Reset-DFTool bat` |
| See first what that would change | `Reset-DFTool bat -WhatIf` |
| Have all your tools on your own again, before you leave DotForge | `Reset-DFTool +managed` |
| See which tools you released, and how to use their settings | `Get-DFToolStatus -Released` |
| Have DotForge manage bat again | `Initialize-DFTool bat` |
| Uninstall bat | `Remove-DFTool bat` |

**Not part of this:** moving your settings back to where a program keeps them by default, restoring a program's own default settings, and changing to another installation. To switch, you never have to release a tool: that's piece 7.

**It would be a failure if** it uninstalled a program, if it deleted or moved a file of yours, if it undid something DotForge didn't make, if a program seemed to have lost your settings and nobody told you, if it stopped a tool another
one needs, or if a released tool came back by itself.

## What you see

Before, with tools adopted after the corrections:

```text
PS> Reset-DFTool bat, delta, eza -WhatIf

DotForge: release tools

  bat    your settings stay in ~\.config\bat, and bat needs a line to find them (below)
  delta  undo   the line for delta's theme in your git settings
         undo   ~\.config\delta\catppuccin.gitconfig
  eza    nothing to undo

  Without DotForge, bat doesn't know where your settings are.
  To keep using them, add this to your PowerShell profile:

    $Env:BAT_CONFIG_PATH = "$HOME\.config\bat\bat.conf"

  For programs you don't start from PowerShell, run this once instead:

    [Environment]::SetEnvironmentVariable('BAT_CONFIG_PATH', "$HOME\.config\bat\bat.conf", 'User')

Your config still asks for all three (+core, +git). They won't load, and new shells will say so.

No software will be removed. Your own files stay where they are.
What is loaded in this shell stays loaded. New shells won't have what DotForge adds for them, such as aliases, keys, completions and themes.
```

After:

```text
3 tools released: bat, delta, eza.

To keep using bat's settings, add this to your PowerShell profile:
  $Env:BAT_CONFIG_PATH = "$HOME\.config\bat\bat.conf"

The page below also says what to do for programs you don't start from PowerShell, and what else is left.

Saved for you to read:   ~\dotforge-released-2027-01-01.md
To see it per tool:      Get-DFToolStatus -Released
To adopt one again:      Initialize-DFTool bat
To stop asking for them: add 'bat', 'delta', 'eza' to ExcludeTools in ~\.config\dotforge\config.psd1
```

- **A tool DotForge doesn't manage:** "hexyl isn't managed by DotForge. Nothing to release." Running the command twice is safe.
- **A tool another one needs:** "fzf wasn't released, because PSFzf needs it. To release both: Reset-DFTool fzf, PSFzf".
- **Something you edited:** "~\.config\carapace\specs\scoop.yaml stays, because you changed it."
- **Something from before the corrections:** "carapace: 26 files in ~\.config\carapace\specs stay. DotForge didn't note who made them."

## What happens to each thing

The rule is the one in [Undoing a change](../../tool-lifecycle.md#undoing-a-change). The last column is this PC today: 57 managed tools, looked at without changing anything.

| Thing | When you release the tool | Here now |
| --- | --- | --- |
| A link to a file that DotForge made | Removed. What it points to stays | 0 |
| A link to a folder | Stays, and the plan says how to remove it ([R15](#r15-links-to-folders)) | 2 (bitwarden, uv): stay. It also isn't known for certain who made them |
| One of DotForge's files | Removed, if DotForge made it and you didn't change it | 27 (carapace, delta): stay. Not known who made them, and 3 came from your dotfiles |
| A line or setting in git | Gets back the value it had, or is removed if it had none | 1 (delta's theme): stays. Not known who made it |
| A file that something staying needs | Stays, such as delta's theme while git's line for it stays, or btop's while `btop.conf` uses it ([R17](#r17-a-setting-of-yours-that-uses-one-of-dotforges-files)) | |
| A variable or `Path` folder for desktop apps | Stays when what it leads to is there or can't be checked, and is yours from then on ([R1](#r1-settings-and-data)) | 3 (1 of fnm, 2 of npm): stay |
| Commands turned on or off in Microsoft's coreutils | As they were before. Needs administrator rights | 0 |
| A default config file | Stays ([R9](#r9-default-config-files)) | 15 |
| Your settings, data, history and caches | Stay | |
| A copy that was renamed when you adopted the tool (`….dotforge-moved`) | Stays, and the plan names it | |
| Other changes by a setup script | Stay, and the plan names them ([R4](#r4-what-dotforge-may-undo)) | up to 3 tools |
| Folders DotForge made | Stay, also empty ones. DotForge doesn't look inside | |
| The ssh server | Goes on running, and starts with Windows as now | not managed |
| The program | Stays | 57 |

**A tool you adopted with its existing data** is the simplest case. DotForge linked to that data and never moved it, so the program goes on exactly as before.

## Decisions

| | Decision | Status | Choice |
| --- | --- | --- | --- |
| R12 | Adopting a released tool again, from a list | selected | `-Adoptable` lists what you can adopt. A tool you released is only adopted again when a person says yes |
| R1 | Settings and data the program won't find by itself | selected | They stay, desktop settings that lead to them stay too, and you get a line for the rest |
| R2 | Your config still asks for the tool | selected | It stays released until you adopt it again |
| R3 | The command's name | selected | `Reset-DFTool` |
| R4 | What DotForge may undo | selected | Only what it knows it made, that's unchanged, and that nothing needs |
| R5 | Uninstalling cleans up the same way | selected | Yes, in piece 5 |
| R6 | A step that fails | selected | The whole release of that tool is taken back |
| R7 | This shell | selected | What is loaded stays loaded |
| R8 | Which tools it takes, and what it asks | selected | Names, a group or a list. One plan, one question |
| R9 | Default config files | selected | They stay |
| R10 | Another managed tool needs it | selected | It isn't released, unless you release both |
| R11 | What DotForge remembers | selected | That you released it, when, what stayed and why |
| R13 | How you keep the instructions | selected | On the screen, and as a Markdown page in your home folder |
| R14 | How DotForge knows that something is still needed | selected | From its notes, and two cases it checks |
| R15 | Links to folders | proposed | They stay, because other programs may have stored a path through them |
| R16 | Settings that don't come through the tool's own variable | proposed | The tool's record says how the program gets them, and you get that line |
| R17 | A setting of yours that uses one of DotForge's files | proposed | The file stays while your setting uses it. The tool's record says where to look |
| R18 | Programs that DotForge starts in each shell | proposed | The tool's record has the line that starts it, and you get that line |

### R12. Adopting a released tool again, from a list

What you asked for, together:

1. `Initialize-DFTool bat` stays as simple as it is.
2. A tool gives the same result, however its name arrives.
3. `-Unmanaged` means exactly "not managed", so a released tool is in it.
4. Adopting everything you have doesn't bring back what you released.
5. A list you saved, or a wider one such as `Get-DFToolStatus -Installed`, can still have released tools in it. The plan has to make that obvious, and something that runs unattended mustn't adopt them again.
6. No switch that only exists because of how DotForge works inside.

**Two things are needed for that: a list that says what you mean, and a yes from a person.**

**The list.** `Get-DFToolStatus -Adoptable` shows the tools that are installed and waiting to be adopted.

| Filter | Lists |
| --- | --- |
| `-Installed` | Installed on this PC |
| `-Managed` | DotForge manages it |
| `-Unmanaged` | DotForge doesn't manage it, for whatever reason |
| `-Released` | You released it |
| **`-Adoptable`** | Installed, not managed, and you neither released nor skipped it. Also a tool that waits for you to adopt the installation that stayed (`NeedsAdoption`) |

| Option for the list | For | Against |
| --- | --- | --- |
| **`-Adoptable`, and `-Unmanaged` unchanged** _(selected, your idea)_ | Each filter means what its name says. Tools you skipped aren't in the list either, which `-Installed -Unmanaged` gets wrong today. One word instead of two | One more filter to know |
| `-Unmanaged` leaves released tools out (my draft) | No new word | A filter that isn't true: a released tool isn't managed, and isn't listed. A script that counts on it gets a wrong answer without noticing |

**The yes.** Naming a released tool asks to adopt it again, whether you type it or pipe it in. The plan puts it in a part of its own, and so does the question:

```text
PS> Get-DFToolStatus -Installed -Unmanaged | Initialize-DFTool

DotForge: adopt tools

  eza    nothing to set up
  fd     nothing to set up

  Adopted again, though you released them:
    bat    released on 2027-01-01
    delta  released on 2027-01-01

Adopt 4 tools, 2 of them released by you? [y/N]
```

**Where nobody answers, a released tool stays released.** That's `-Confirm:$false`, in a script or a scheduled task. The other tools are adopted, and the result says:

```text
bat and delta stay released: adopting a released tool again needs your answer. In a shell: Initialize-DFTool bat, delta
```

| Option for a released tool that is named | For | Against |
| --- | --- | --- |
| **It needs a person's yes** _(selected)_ | All six points, and no new switch. The same result for the same tools, typed or piped. Nothing unattended can undo a decision you made | A script can't adopt a released tool again. If you ever need that, it can be added without changing anything else |
| Naming it is always enough, unattended too | One rule less | A weekly script with a saved list would take back your decision, and you'd read about it later, if at all |
| It needs a switch, such as `-Force` or `-Again` | Works in scripts too | `Initialize-DFTool bat` would no longer be enough, or the switch would only matter in scripts. That's hard to remember |
| Names you type count, a list doesn't | What you'd guess | The result depends on how PowerShell passes the name. You turned that down twice (E1, E13) |

- **`Install-DFTool bat` follows the same rule,** because it also makes DotForge manage bat.
- **A group, `-Requested` and `Sync-DFTool` don't name a tool.** They leave released tools alone, and say which.
- **What is documented now goes on working.** `Get-DFToolStatus -Installed -Unmanaged | Initialize-DFTool` has never been in a release: it came with piece 3, and only you have it. It still adopts everything you have. New is that it asks about released tools. The guide, the
  README and the messages will show `-Adoptable`.
- **A tool you skipped stays skipped** when you name it, as you decided for piece 3 (E13). Skipping is your answer about existing data, and you change it with another answer.

### R1. Settings and data

DotForge tells many programs through a variable to keep their files in the XDG folders. Without DotForge that variable is gone, and the program looks in its own default place. Your files are all there, but it can look as if
you'd lost them.

On this PC **15 tools need a line:** bat, broot, bun, fzf, glow, less, mdv, PSReadLine, python, ripgrep, starship, uv, wget, zellij and zoxide. (I had counted 12 before: fzf, PSReadLine and zoxide were missing.) For six the variable is saved in your Windows account, so they
go on working: Claude Code, fnm, GnuPG, komorebi, npm and rustup. Others look in the folder by themselves, such as micro and psmux, or through `XDG_CONFIG_HOME`, which is in your Windows account too, such as lazygit and carapace.

Settings that are there already can stay, as you asked:

| Option | For | Against |
| --- | --- | --- |
| **The desktop settings DotForge wrote stay, and are yours. For the rest you get a line** _(selected)_ | What matters most goes on working, in every program: these are the tools whose sign-ins, keys and installed versions desktop apps use too. Nothing new is added to your PC | Something DotForge made stays after you let go. If you really want it gone, you remove it yourself: the plan says how |
| Everything DotForge wrote goes, and you get a line for all of them (my first draft) | Nothing of DotForge's is left | Claude Code could ask you to sign in again, and a desktop app might not find Node, until you've followed the instructions |
| DotForge saves all the missing variables in your Windows account as its last act | You have nothing to do at all | Up to 12 new lasting settings on this PC, at the moment you want DotForge to let go. They hold for every program, which a line in your profile doesn't |
| Link the program's own place to your files | Works at once, in every program | A link nobody looks after. For some programs DotForge knows several possible places, and not which one yours uses |
| Move the files back | As it was before | It can go wrong: files in use, paths written inside them, a folder that isn't empty. You've ruled it out |

**Which desktop settings stay, and which go:**

| The setting leads to | Then |
| --- | --- |
| A file or folder that is there | Stays |
| **A place that can't be reached:** access denied, a drive that isn't connected, a network folder that doesn't answer | **Stays, and the plan says why** |
| Nothing, and DotForge can be certain of that | Removed, if DotForge made it and it's unchanged |

- **Certain means:** the drive or network folder answers, the folder above can be read, and what the setting names isn't in it. Anything else isn't a no. A network folder that doesn't answer isn't waited for longer than a few seconds.
- **The plan names every program that could lose sight of something,** with its real folder on this PC, before you say yes.
- **No line for a program that doesn't need one:** the variable is in your Windows account or set by your own profile, or the program looks in that folder by itself.
- **PowerShell and desktop apps are told apart.** A line in your profile works for PowerShell and what you start from it. The other command saves the variable for your whole Windows account.
- **You find the instructions again** with `Get-DFToolStatus -Released`, or `Get-DFToolStatus bat`. Each line goes away once your profile or your Windows account has it.
- **DotForge doesn't edit your profile.**
- **If the program isn't on `PATH` without DotForge,** the plan says that, with the folder.
- **DotForge never lists what is in a folder to work this out.** It asks Windows for one name, and whether that is there, for every tool, GnuPG's included. The price is small: on this PC you'd get one line you don't need, for curl, whose folder is empty. One exception came with R18: when a tool's own record names a file by a pattern (oh-my-posh's `*.omp.*`), DotForge asks for that pattern, as it does in every new shell.

**Adopting GnuPG stays as it is,** as you decided: it compares the names of the files in GnuPG's folders, and opens none. Your real GnuPG folder stays out of development. Those cases are tried in the virtual machine, with throwaway keys.

### R2. Your config still asks for the tool

That will be the normal case: `Tools` on this PC asks for all 57, most of them through groups such as `+core`.

| Option | For | Against |
| --- | --- | --- |
| **It stays released until you adopt or install it by name. New shells don't load it, and say so** _(selected)_ | What you decided holds, also when several PCs share a config. The same for every tool, with or without something to set up | DotForge has to remember it. Adding the tool to `Tools` later isn't enough: you also adopt it |
| `Sync-DFTool` adopts it again (my first draft) | The config always wins | A release would last until the next `Sync-DFTool` |
| It isn't released while your config asks for it | Config and PC never disagree | To leave DotForge you'd have to empty `Tools` first |

| What happens | A released tool |
| --- | --- |
| A new shell | Doesn't load it. One line names all of them |
| `Sync-DFTool` | Leaves it, and says so |
| `Sync-DFTool -Prune` | Never offers to uninstall it |
| `Initialize-DFTool -Requested`, `Initialize-DFTool +core`, `Install-DFTool +core` | Leave it, and say so |
| `Install-DFTool -Missing`, `-Pending` | Leave it |
| Another tool offers it: fnm offers to install Node | Isn't offered |
| Another tool needs it, and you adopt or install that one | Left. The other tool waits: "PSFzf needs fzf, which you released. To adopt both: Initialize-DFTool fzf, PSFzf" |
| It's a package manager, and another tool can be installed with it | Isn't picked when it isn't here, or when its programs are only found while it's loaded. Another source is used, or the line says that you released it |
| It's a package manager, and a tool in its folder is adopted | The tool is adopted. The line says that new shells may not find it, and how to adopt both (as E11 in piece 3) |
| `Defaults` names it for a role | Doesn't fill the role. Git keeps the settings it got back |
| `Update-DFTool bat` | Updates the program, and nothing else |
| DotForge's own repairs after an update | Don't touch it |
| `Register-DFTool bat` | Loads it for this shell, if it can without being set up |
| `Initialize-DFTool bat`, `Install-DFTool bat` | **Manage it again,** after your yes ([R12](#r12-adopting-a-released-tool-again-from-a-list)) |
| `Remove-DFTool bat` | Uninstalls it. It stays released, so nothing installs it again by itself |

**The line in a new shell:** "You released bat, delta and eza, and your config still asks for them. They aren't loaded: Get-DFToolStatus -Released says what you can do."

**What the status says:**

```text
bat is installed, and you released it on 2027-01-01.

Your config still asks for it through +core. It doesn't load by itself.

To adopt it again:       Initialize-DFTool bat
To stop asking for it:   add 'bat' to ExcludeTools
```

- **Enabled, managed and loaded stay three separate answers.** bat can be enabled (your config asks for it), not managed, and still loaded in the shell where you released it.
- **If `Tools` names the tool itself,** and not through a group, it says to take the name out.
- **A tool that loads without being managed,** because `Tools` asks for it and it needs no setup, has nothing to release. The command says so, and how to stop it loading. (I had written that it can be released too. But DotForge never managed it, so there is nothing to let go of.)
- **This narrows a decision from piece 1.** `Tools` still says what you ask for. A release says whether DotForge may manage that tool on this PC.

### R3. The command's name

| Option | For | Against |
| --- | --- | --- |
| **`Reset-DFTool`** _(selected)_ | PowerShell's word for setting something back to its original state, the opposite of `Initialize` | Can sound like "restore the default settings". So the help, the plan and the result all say "release" |
| `Undo-DFTool` | Short | Undo what? It could be the last update |
| `Initialize-DFTool -Undo` | No new command | One command that does two opposite things |
| `Release-DFTool` | The word we use | Not one of PowerShell's approved verbs, so importing DotForge would show a warning |

It takes a tool, and never one installation.

### R4. What DotForge may undo

| Option | For | Against |
| --- | --- | --- |
| **Only what it knows it made, that's still as it left it, and that nothing staying needs** _(selected)_ | Nothing of yours is ever removed | More stays behind, above all for tools set up before the corrections |
| Everything in its notes that's unchanged (my first draft) | Cleaner | On this PC it would have deleted three files that came from your dotfiles |
| It asks about what it isn't sure of | You decide | Questions you can't easily answer either |

- **For changes made before the corrections,** DotForge knows who made a desktop setting, `gpg.program`, the settings for commit signing and coreutils' commands. It doesn't for its own files, its links and delta's line. Those stay, with the command that
  removes them, so you can do it yourself.
- **A value is put back only when DotForge noted it.**
- **Setup scripts of a few tools do more:** claude-code adds up to three settings for PowerShell and Git Bash to Claude Code's own settings, broot is told not to offer its `br` function, and inshellisense unpacks its specs into `~\.inshellisense`. These
  stay and are named. They're harmless without DotForge, and it isn't noted which of them were there before.

### R5. Uninstalling cleans up the same way

| Option | For | Against |
| --- | --- | --- |
| **Yes, in piece 5** _(selected, M2)_ | It has to know whether another installation stays, and that's what piece 5 finds out | Until then `Remove-DFTool delta` leaves a file and a git setting, and names them |
| In this piece | Sooner | With two installations, uninstalling one would take away the other's settings |

This piece builds the undoing so that piece 5 can use it: change by change, each marked as the tool's or the installation's (M6).

### R6. A step that fails

| Option | For | Against |
| --- | --- | --- |
| **Everything already undone for that tool is put back, and it stays managed** _(selected)_ | Your rule for setting up: completely or not at all | More work than going on: each step has to note how to put itself back |
| The rest is undone, and the failed step is named | Gets further | The tool is neither managed nor released until you try again |

- **The other tools go on.** A tool that the failed one needs stays managed too.

- **If putting back fails as well,** DotForge says so, and doesn't call the tool restored:

  ```text
  delta wasn't released: ~\.gitconfig can't be written (access denied).
  Not everything could be put back. Still missing: ~\.config\delta\catppuccin.gitconfig (access denied).
  delta isn't loaded until that's solved. Then: Reset-DFTool delta releases it, or Initialize-DFTool delta puts it back.
  ```

- **A release that is cut off,** for example by closing the window, is put back by the next `Reset-DFTool`, `Initialize-DFTool`, `Install-DFTool` or `Sync-DFTool`. That never needs a package manager.

- **If an earlier installation of that tool was cut off,** it isn't released: putting that back can mean uninstalling. It names `Install-DFTool <tool>`, which finishes that first.

- **Something you edited isn't a failure.** It stays, and the release goes on.

### R7. This shell

| Option | For | Against |
| --- | --- | --- |
| **What is loaded stays loaded, and a new shell is without the tool** _(selected)_ | Nothing you're working with changes under your hands | bat's aliases and variables are there until you open a new shell |
| The tool is unloaded here | You see the result at once | Can't be done reliably: another tool may have built on the same prompt, keys or functions |

Aliases, functions, variables and keys stay. But files, links and git settings are shared with every program, so what was undone there counts at once, also for what you start from this shell. The plan says so when there is something
like that.

### R8. Which tools it takes, and what it asks

| Option | For | Against |
| --- | --- | --- |
| **Names, a group, or a list from `Get-DFToolStatus`, and always one question** _(selected)_ | The same ways as adopting, all with the same result. Nothing is released by accident | One question even when no file changes |
| Ask only when something on disk changes | Quicker for tools like eza | A mistyped name or group releases tools without a question |

- **You have to name something.** Releasing everything is `+managed`. An empty list releases nothing, and says so.
- **Every tool is in the plan,** also one with nothing to undo.
- **Pressing Enter releases nothing.** The question is "Release bat and delta?", and only a yes goes on. My choice: releasing is rare, and you just read a plan that may scroll. For installing, Enter still means yes.
- **`-WhatIf`** shows the plan and changes nothing. **`-Confirm:$false`** answers yes, for scripts. Where nobody can answer and it isn't given, nothing changes.
- **`-PassThru`** gives one result per tool: `Released`, `NotManaged`, `Needed` or `Failed`, with the details and the variables it needs.
- **It never starts a package manager,** installs or uninstalls anything, or adopts another tool.

### R9. Default config files

When you had no config for a tool, DotForge may have copied one. On this PC there are 15, and 11 of them are still as DotForge wrote them.

| Option | For | Against |
| --- | --- | --- |
| **They stay** _(selected)_ | They're yours from the day they were copied, as the glossary says. Nothing you may rely on disappears | Some programs, such as tmux, go on using a config you didn't write |
| The ones you never changed are removed | Closer to how it was | You may have read one and been happy with it. DotForge can't tell |

### R10. Another managed tool needs it

On this PC: fzf (for PSFzf), git (lazygit), node (npm) and rustup (cargo).

| Option | For | Against |
| --- | --- | --- |
| **That tool isn't released, and DotForge says which one needs it** _(selected)_ | Nothing stops working behind your back | You may have to name two tools |
| Both are released | One step | You lose a tool you didn't name |
| It's released anyway | You get what you asked for | PSFzf no longer works in your next shell |

- **Every managed tool counts,** loaded in this shell or not, and also one that needs it through another tool.
- **Name both and both are released,** the one that needs the other first. If that one fails, the other stays managed.
- **A need can come from the installation.** A program from cargo needs rustup only because it came from cargo. DotForge notes those separately already, and asks both notes. So a later switch can end one without touching the other.
- **A role counts too:** a tool that needs some JavaScript runtime keeps the last one managed, and not a second one.
- **A package manager can be released while its packages stay managed,** unless one of them is only found once the manager has loaded.

### R11. What DotForge remembers

| Option | For | Against |
| --- | --- | --- |
| **That you released it, when, what stayed and why, and where your settings are** _(selected)_ | Enough for R2, and for the instructions later | A small note stays for a tool DotForge doesn't manage |
| Nothing | Clean | R2 isn't possible, and a file that stayed can't be explained later |
| Everything | Adopting again could restore the same state | DotForge would act on old facts |

- **The note has** the date, what stayed and why, the files and folders with your settings, and the lines for your profile. It has nothing from inside your files.
- **DotForge gives up its claim to every installation of the tool,** also one it installed itself. Adopting it again doesn't bring the claim back.
- **The note ends when the tool has really been adopted or installed again.** An attempt that fails or that you decline leaves it as it is.
- **What stayed is yours.** When you adopt the tool again, DotForge treats it like anything else it finds.

### R13. How you keep the instructions

When you leave DotForge, `Get-DFToolStatus` is gone too.

| Option | For | Against |
| --- | --- | --- |
| **On the screen, and saved as a Markdown page to read** _(selected)_ | You still have it after uninstalling DotForge, and after closing the window. It can explain what stays and why | One more file on your PC. You copy the commands from it yourself |
| The same as a PowerShell script (my draft) | Could be run | My draft had every line commented out, and its test expected that running the file sets every variable. Both can't be true. And a script hides what it's about in comments |
| Only on the screen | No file | It's gone with the window |
| A parameter that says where to save it | Only when you want it | You have to know about it before you need it |

**The page** is `~\dotforge-released-2027-01-01.md`. It's in your home folder and not in DotForge's, because the guide tells you to delete those when you leave. In this order:

1. The tools you released
2. The settings and data you keep, and where they are
3. What DotForge changed and left in place, why, and how to undo it yourself
4. What to add to your PowerShell profile, as one block to copy
5. What to run for programs you don't start from PowerShell, as one block. Your profile then doesn't need its lines for the same variables
6. What else is left to do, such as taking tools out of your config

- **The plan shows where it will be saved,** also with `-WhatIf`, which saves nothing.
- **It never goes over a file that exists.** On a second release the same day it's `dotforge-released-2027-01-01-2.md`.
- **It has names, paths and commands,** and never credentials, tokens, keys or anything from inside your files. A setting whose value isn't a path is named without its value.
- **If it can't be saved,** the release still counts. DotForge says so clearly, the instructions are on the screen, and `Get-DFToolStatus -Released` has them.
- **No page when there's nothing to keep:** no line to add, nothing that stays, nothing to do.

### R14. How DotForge knows that something is still needed

| Option | For | Against |
| --- | --- | --- |
| **From its notes, and by checking two cases** _(selected)_ | Covers everything that exists today, and is easy to test | A new kind of connection between tools has to be thought of when it's added |
| Every tool's record says what it uses from others | Complete | 111 records to fill in, for something no two tools do today |

- **Another managed tool has the same file, link, variable or git setting in its notes, or its record asks for it:** it stays, and that tool is responsible for it from then on. I compared all 111 records: no two of them have one in common today.
- **A line in your git settings that stays** and points to a file: the file stays.
- **A variable that leads a program to your data** (R1).

**Who made it goes along, unchanged.** A file of yours doesn't become DotForge's because another managed tool needs it. So made, found and unknown stay what they are when a tool takes something over, and the later release of that tool decides by them.

**Several tools at once:** what counts is which tools are still managed at the end, and not what the plan expected.

- Two tools share a file, and both are released: it goes with the last one.
- One of the two fails and stays managed: the file stays, and is that tool's.
- The file was already removed when the other one fails: it's put back, as DotForge's own.
- So something shared is only removed after all tools that need it have been released.

### R15. Links to folders

DotForge links its own folder to data you had already: `~\.local\share\uv\tools` leads to `%APPDATA%\uv\tools`. I had planned to remove such a link, because the data stays where it is.

**On this PC that would break beets, glances and rich.** uv stored the path through the link in their launchers when it updated them on 2026-12-27. DotForge can't know which programs did something like that.

| Option | For | Against |
| --- | --- | --- |
| **A link to a folder stays. One to a file is removed** _(proposed)_ | Nothing stops working. It follows your rule: DotForge can't tell whether something needs it, so it stays. It's easy to explain | A harmless link stays behind, nearly always: links to files need Developer Mode |
| Every link DotForge made is removed (before) | Cleaner | Breaks programs, as here, and you'd find out later |
| DotForge looks for programs that have the path in them | Would remove more | It would have to read through your folders and programs, and still couldn't find them all |
| No link is removed | One rule less | A file has nothing in it that another program could have a path to |

The plan names the link, where it leads, why it stays, and the command that removes it. The tool itself doesn't need it: without DotForge it looks in its own folder.

### R16. Settings that don't come through the tool's own variable

I tried real programs without DotForge, in an isolated folder. There are four ways a program gets its settings from DotForge, and the first was the only one I had planned for:

| Through | For example | The line |
| --- | --- | --- |
| The tool's own variable | bat, ripgrep, fzf | `$Env:BAT_CONFIG_PATH = …` |
| `XDG_CONFIG_HOME`, which DotForge sets in every shell | carapace, herdr: without it they look in `%APPDATA%` | `$Env:XDG_CONFIG_HOME = …`, once for all of them, and only when it isn't set by you or in your Windows account |
| An argument that DotForge adds | procs, bottom, lsd | A function for your profile that adds it. It works in PowerShell only, and the plan says so |
| A PowerShell command | PSReadLine's history | `Set-PSReadLineOption -HistorySavePath …` |

| Option | For | Against |
| --- | --- | --- |
| **The tool's record says which of them it is, for each file that its own variable doesn't lead to** _(proposed)_ | No tool is forgotten: a test fails when a record names such a file and doesn't say. No tool's name in core code | About 20 records get a short entry |
| Only variables, as planned | Nothing to add | PSReadLine's history and fzf's settings would be gone from sight without a word |
| DotForge says for every tool where its folder is, and nothing else | Simple | You'd have to find out yourself how to tell the program |

What building it showed (22 records have an entry):

- **Two programs would have lost more than settings.** Without `XDG_CONFIG_HOME`, `gh` looks in `%APPDATA%` and seems signed out. Without `XDG_DATA_HOME`, mise looks for its installed programs in `%LOCALAPPDATA%`. DotForge sets nothing of their own for them, so only the record can say it.
- **No line when the program looks there anyway.** fastfetch, gdu, micro, mise, peco, psmux, tmux and a few more look in `~\.config` by themselves. They need a line only when your config folder is somewhere else.
- **For one program no line helps:** inshellisense looks at two fixed places. With another config folder, the plan says where to copy the file.
- **Your profile is read as text** for variables it sets and for lines you already have. Nothing in it runs. What it loads from other files isn't followed, so you may then get a line you don't need.
- **When nothing stays managed,** DotForge also gives the lines for the XDG folders and `~\.local\bin`, unless your Windows account has them. It sets those in every shell, and programs it doesn't manage may use them. While other tools stay managed, your shells go on starting DotForge, so nobody needs those lines yet.
- **A program that PowerShell finds only because of DotForge** gets a line for its folder. Where that folder is a new one for each shell, as with fnm, the plan says that your profile has to load the package manager.

### R17. A setting of yours that uses one of DotForge's files

R14 covers other tools and git's lines. Going through all records, I found a third case: **you may have pointed a setting of your own at something DotForge put there**, in three tools because DotForge told you to, or because git needs it.

| Tool | DotForge's | Your setting that uses it |
| --- | --- | --- |
| btop | Four themes beside the program | `color_theme` in `btop.conf`, which DotForge's note tells you to set |
| delta | The theme file, and git's line for it | `delta.features = catppuccin-mocha` in git |
| gnupg | git's `gpg.program` | `user.signingkey`, `commit.gpgsign`, `tag.gpgsign`: you sign your commits with it |

Without a check, releasing btop would leave it with a theme that's gone, and releasing gnupg could stop your signed commits.

| Option | For | Against |
| --- | --- | --- |
| **The tool's record names the setting, and the file or git setting stays while yours uses it** _(proposed)_ | Nothing breaks. No tool's name in core code. Three short entries | DotForge reads that one config file or git setting. A new record can forget to name it |
| Remove it, and say so in the plan | No new field | Breaks something you set up, which R4 rules out for what is still needed |
| Files beside a program, and `gpg.program`, always stay | Simplest | Leaves things behind that nobody uses, and doesn't cover delta |

When the place can't be read, DotForge can't tell, so the file stays and the plan says why. Git settings that the same release puts back count as they will be afterwards.

### R18. Programs that DotForge starts in each shell

The independent review found this one. zoxide, starship and fnm work only because something starts them in every new shell, and DotForge does that. After a release they'd just stop: `cd` no longer learns your folders, your prompt is PowerShell's own, and `node` isn't found. The plan said nothing about it.

| Option | For | Against |
| --- | --- | --- |
| **The tool's record has the line that starts it, and you get it with the others** _(proposed)_ | It goes on working, in your own hands. It's the line from the program's own documentation. No tool's name in core code | 12 records get a short entry, and a new record can forget it |
| The plan only says that it won't start anymore | No new field | You have to find out yourself how to start it |
| DotForge's own code for it is copied into your profile | You'd keep everything, also its keys and themes | Long, and it needs DotForge |

- **Only for tools that new shells load now.** One you adopted and never enabled has nothing to lose.
- **Two tools that do the same:** only the one that's in use gets a line, and none when another tool takes over (oh-my-posh for starship, for example).
- **No line when your profile has it already,** also when it's written a bit differently.
- **The lines are in the order that works:** first variables and folders, then the programs, with the prompt before zoxide.
- **What you lose is said too:** new shells won't have the aliases, keys, completions and themes that DotForge adds. They're DotForge's, so there is no line for them.

Each line was tried with the real program, in a PowerShell without DotForge. oh-my-posh, posh-git and Terminal-Icons aren't on this PC; theirs come from their documentation.

## What changes for you

| You do | Today | After |
| --- | --- | --- |
| `Reset-DFTool bat` | No such command | bat is released, and stays installed |
| Open a shell, with a released tool still in `Tools` | | One line that names it. It doesn't load |
| `Get-DFToolStatus -Released` | No such filter | The tools you released, what stayed, and how to use your settings |
| `Get-DFToolStatus -Adoptable` | No such filter | What you have and can adopt, without what you released or skipped (R12) |
| `Get-DFToolStatus -Unmanaged` | Every tool DotForge doesn't manage | The same, with those you released |
| "Undo everything" in the guide | Tells you to edit your git settings by hand, and says nothing about links and desktop settings | Starts with `Reset-DFTool +managed` |
| Everything else | | As now |

Nothing changes on your PC by updating DotForge. No tool is released until you type the command.

## Tests

Numbers in the last column are from your review.

| Case | Expected | |
| --- | --- | --- |
| Every case below | No package manager is started: a stand-in fails the test if one is | 17 |
| Any tool, GnuPG too, planned and released | Nothing looks inside its folders | 18 |
| Adopt a tool, then release it | Folders, git settings and variables are as before, except for what the plan said would stay | |
| A git line, a link, and a file the same as DotForge's, each there before you adopted | All three stay | 7, 8 |
| A tool with older notes | What isn't certain stays, and is explained. Nothing else differs | 9 |
| Another managed tool needs one of its changes | It stays, that tool is responsible for it, and who made it is unchanged. Test with made, found and unknown | 10 |
| Two tools that share a file, released together: both work; the first fails; the second fails | It goes; it stays; it stays or is put back | |
| git's line for delta's theme stays | The theme file stays | 10 |
| btop's theme while `btop.conf` uses it; `gpg.program` while you sign with it; the same when the place can't be read | Stays in each case, with the reason (R17) | |
| A file you edited, a desktop variable you changed, a git setting you changed | All three stay, and are named | |
| A link to a file | Only the link is removed. Its target is unchanged. A file in its place is left alone | |
| A link to a folder | It stays, whoever made it, and the plan has the command that removes it (R15) | |
| A program that gets its settings through the XDG variable, an argument or a PowerShell command | The line has that, and works in a fresh PowerShell (R16) | |
| A git setting DotForge replaced | Has its old value again | |
| Release, then `Sync-DFTool`, then a new shell | Still released, in all three | 11 |
| Release, then adopt the list from `-Adoptable`, `+core`, and `-Requested` | Still released | 12 |
| Release, then the list from `-Installed` or `-Unmanaged`, or one saved before | The plan and the question name it. Adopted again with your yes | 12 |
| The same, and the same tool typed, with `-Confirm:$false` | Still released, and the result says so. The others are adopted | 12 |
| `-Unmanaged`, compared with every tool whose `Managed` is no | The same tools | |
| `-Adoptable` with a tool that is skipped, released, not installed, not known, managed, or waiting for adoption | Only the last one, and the ones nobody decided about | |
| The same tool typed, with `-Name`, and piped as a name or a status object | Adopted again, each time the same | |
| Adopting it again fails, or you say no | Still released, with the same note | 13 |
| A tool DotForge installed: released, adopted again, taken out of `Tools` | `-Prune` doesn't offer it | 14 |
| PSFzf and fzf together, and PSFzf fails | Both stay managed, as they were | 15 |
| fzf alone, with PSFzf managed and not loaded | Not released, and nothing changes | |
| Adopting PSFzf after releasing fzf | fzf stays released, and PSFzf waits | |
| Your own XDG folders | The instructions have those paths, and the program finds its settings with them | 16 |
| The line in a profile; the command for the Windows account | The program finds its settings, started from PowerShell; started from elsewhere | |
| A variable that's in the Windows account already | No line for it | |
| A desktop setting that leads to a folder; one that certainly leads nowhere | Stays, and DotForge drops it from its notes; removed | |
| A desktop setting to a folder without access, on a drive that isn't there, and on a network folder that doesn't answer | Stays in all three, with the reason, and the plan isn't held up | |
| `+managed` | One block, and one page for all tools with the six parts. Its profile block, pasted into a fresh PowerShell, sets every variable | |
| The page: one exists already; it can't be saved | The old one is untouched; the release counts, and says so | |
| The page and the screen, with a made-up token in a config file and in a variable that isn't a path | Neither has it | |
| `-WhatIf` | The full plan. No file, variable, git setting or note changes | |
| Each step made to fail, and a release that is cut off | Everything is back as it was, and the tool is still managed | |
| Putting back fails too | It says what is missing, the tool doesn't load, and the next command finishes it | |
| A released tool in `Tools`, with and without something to set up | Neither loads. One line names both | |
| `Defaults`, `-Pending`, `-Missing`, an update, a repair | Still released | |
| An empty list; the same tool twice; an unknown name | Nothing; once; a warning, and the others go on | |
| This shell | The same variables, aliases and functions as before the command | |
| On a clean Windows in a virtual machine | Adopt ten tools, release them, and compare with before. Then with tools DotForge installed, and with every tool released at once | |

## Later

- Saving the missing variables in your Windows account for you, if the instructions turn out to be too much work. It's the third option in R1, and could be a switch.
- Offering to release helpers that nothing needs anymore, as T-110 does for uninstalling.
- Pieces 5 to 7: [what waits for which piece](../../tool-lifecycle.md#what-waits-for-which-piece).
