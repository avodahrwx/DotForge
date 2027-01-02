# The tool lifecycle

How DotForge looks at a tool from the day you find it on your PC to the day you let it go. This page has the ideas, the decisions that hold for more than one piece of work, and what waits for which piece. The
[glossary](glossary.md) has the words.

**The goal:** DotForge supports you for as long as you use your tools. You can adopt software, change how you get it, switch to another installation, keep your settings and data, and leave DotForge without having to build
your environment again.

**With one installation of each tool, you should never notice most of this.** It shows up when you ask for it, or when DotForge would otherwise have to guess.

## A tool and its installations

| Word | Meaning | Example |
| --- | --- | --- |
| **Tool** | What you want to use | gnupg |
| **Distribution** | A particular edition of it | Gpg4win, or the standalone GnuPG |
| **Source** | Where you can get it | winget |
| **Package** | Its name in a source | `GnuPG.Gpg4win` |
| **Installation** | One copy on this PC | the one in `C:\Program Files\GnuPG` |
| **Settings and data** | What belongs to you, and outlives any installation | your keys |
| **In use** | The installation DotForge uses for a tool on this PC | |

**A package describes an installation, and never identifies it.** On this PC winget lists two GnuPG packages for one `gpg.exe`.

It isn't always one of each:

- One tool can have several installations: curl from Windows and from scoop.
- Several packages can describe the same installation: Gpg4win and GnuPG.
- One package can bring several tools: openssh and sshd.
- One installation can bring several tools: Git brings GPG, less and nano.
- Nobody may know where an installation came from. That's a normal answer.
- A version manager can have several versions of a tool. It chooses between them. DotForge chooses the manager, and never competes with it.

**The one DotForge uses, and the one your shell finds, can differ.** When they do, the status shows both.

## Where each answer comes from

| Question | Answered by |
| --- | --- |
| What do you want? | Your config |
| What is here? | Looking at the PC, each time |
| What did DotForge do? | DotForge's notes |
| What did you decide for this PC? | DotForge's notes |
| What is loaded? | This shell |

No answer stands in for another. Above all, DotForge's notes never say what is here.

**Four facts are independent,** and no piece of work mixes them up:

1. Which tool it is
2. Which installation of it
3. Which package manager can manage that installation
4. Which installation you decided to use

Who installed it is a question of its own again. Knowing the program and its package manager doesn't tell you that.

## What belongs to what

| The tool's | The installation's | Both |
| --- | --- | --- |
| That you want it managed, or released it | Where DotForge installed it from, and its file | Git settings of a signing tool: the key is the tool's, the program's path is the installation's |
| Links to your existing data | The folder that goes first on `PATH` | The settings folder, when a build insists on its own |
| Variables for its folders, for desktop apps too | The manager that must load first | "Set up": it was checked with one installation |
| Default config files | Git's `gpg.program` | |
| DotForge's files in your config folders | DotForge's files beside the program | |
| A line in your git settings | Commands turned off in Microsoft's coreutils, the ssh server | |

| You | The tool's | The installation's |
| --- | --- | --- |
| **Release** the tool | Undone, where that's safe | Undone, where that's safe |
| **Switch** to another installation | Stays | Made again for the new one |
| **Uninstall** one of several | Stays | Undone, where that's safe |
| **Uninstall** the last one | Undone, where that's safe | Undone, where that's safe |

A dependency can belong to either. PSFzf always needs fzf. A program from cargo needs rustup only as long as it comes from cargo.

## Undoing a change

**DotForge must earn the right to change or remove something, through knowledge of what it originally did.** Finding a program, file, setting or link shows that it exists. Adopting a tool makes DotForge responsible for managing it. Neither makes it DotForge's.

So every change has one of three answers to "who made it?", and it keeps that answer for good:

- **Made:** DotForge created it.
- **Found:** it was there already.
- **Unknown:** DotForge's notes don't say, because they're from before it noted this.

They stay apart through installing, adopting, updating, repairing, releasing and uninstalling, and also when another tool takes something over. Only when DotForge really makes the thing again after it was gone is the answer "made" from then on.

One rule for releasing, uninstalling and switching. DotForge undoes a change only when it knows that it made it, when it's still as DotForge left it, and when nothing that stays needs it.

| DotForge made it | Still as it left it | Something that stays needs it | Then |
| --- | --- | --- | --- |
| Yes | Yes | No | Undone |
| Yes | Yes | Yes | Stays |
| Yes | Yes | Can't tell | Stays, and you're told |
| Yes | No | Either | Stays, and you're told |
| No: found | Either | Either | Stays |
| Unknown | Either | Either | Stays, and you're told |

"Something that stays" can be another tool, another installation, or your own settings and data: a file that a line in your git settings points to, or a variable that leads a program to your data.

**Changing a thing follows the same rule.** When DotForge has a newer version of one of its files, it only replaces a file that it made and that is as it left it. Any other stays, and you're told how to take the newer one.

**A place that can't be reached isn't gone.** Access denied, a drive that isn't connected or a network folder that doesn't answer never leads to removing something.

## The pieces

| Piece | What you can do afterwards | State |
| --- | --- | --- |
| 1. [Selection and activation](superpowers/specs/2026-12-31-tools-decide-loading-design.md) | Decide which tools load | built |
| 2. [Discovery and status](superpowers/specs/2026-12-31-tool-status-design.md) | See what is installed, and what DotForge manages | built |
| 3. [Adoption](superpowers/specs/2027-01-01-set-up-existing-tools-design.md) | Bring software you have under DotForge's management | built |
| [Corrections](superpowers/specs/2027-01-01-install-notes-design.md) | See what an uninstall removes before you agree, and keep your own files when DotForge has newer ones | built |
| 4. [Release](superpowers/specs/2027-01-01-release-tools-design.md) | Let go of a tool, and keep the software | built |
| 5. [Installations](superpowers/specs/2027-01-01-installations-design.md) | See every installation, where it came from and which one is in use. Update or uninstall a particular one | being built in [four stages](superpowers/plans/2027-01-01-installations.md). The first is done: you can see them, with `Get-DFToolStatus -Installations`. For the second, [what the package managers know and do](superpowers/specs/2027-01-02-package-managers-investigation.md) has been found out |
| 6. Packages | Ask for a particular distribution or package | later |
| 7. Switching | Use another installation, and keep your settings and data | later |

Each is useful by itself, and is reviewed and tried before the next.

## Decided for pieces 5 to 7

From the [investigation](superpowers/specs/2027-01-01-installations-investigation.md) and its review on 2027-01-01.

1. **You install a package, and you adopt an installation.**
2. **Uninstalling has two kinds of permission.** DotForge may *offer* to uninstall something (`-Prune`) only when it can show that it installed it, and that never passes to another package or installation. *You* can ask it to uninstall any program, also one it
   doesn't manage. Either way it first has to establish what will be removed and what else that affects, and it stops when it can't.
3. **`InstallVia` is a wish for the next install.** Changing it never replaces a program that is here. `@{ gnupg = 'winget' }` stays valid.
4. **Which installation is in use is a fact about one PC.** It's in DotForge's notes, and not in a config you share between PCs.
5. **Switching fits `Initialize-DFTool`,** as long as its promise holds: it never installs, downloads, updates, replaces or removes software, and starts no package manager.
6. **If switching fails,** everything stays as it was. The old installation stays installed. Removing it is a decision of its own.
7. **An update acts on the installation in use,** when it's certain which package that is.
8. **Whether an installation can use your settings is stated or asked, and never guessed.** When nobody knows, DotForge explains that and changes nothing. That another installation is there doesn't mean it's suitable.
9. **Keys, credentials and other sensitive data are never moved by DotForge.**
10. **Releasing and adopting again is never the way to switch.**

## What waits for which piece

| Piece | It has to settle |
| --- | --- |
| **5. Installations** | How several installations are noted, and older notes carried over |
| | How you see them (`Get-DFToolStatus -Installations`), and how you choose one to update or uninstall |
| | Where an installation came from: the package managers' folders, and Windows' list of programs. What stays unknown |
| | Cleaning up after an uninstall as thoroughly as after a release, with the same code. Only the installation's part while another one stays and is suitable (R5) |
| | An uninstall that failed changes nothing in how the tool is managed. A cleanup that failed after it says exactly what is left |
| | Two packages for one installation, and an installation that brings several tools |
| | It replaces the safeguard in the corrections (C6) |
| **6. Packages** | How a tool's record names several distributions, what each contains, and what they share |
| | `-Package`, and `InstallVia` with a package |
| | Whether a compatible product, such as NanaZip for 7-Zip, is a distribution or a tool of its own |
| **7. Switching** | Choosing an installation: a path, or one from the list, also through a pipeline |
| | How DotForge knows that an installation can use your settings |
| | Putting the program first on `PATH` without everything else in its folder. scoop has one folder for all its programs, and Git's has a `sort` and a `find` |
| | The part that is both the tool's and the installation's: the signing key stays, `gpg.program` changes |
| | What GnuPG and Gpg4win do when they're installed over each other, or one is uninstalled. To be tried in the virtual machine first |

**Examples to test with:** curl for several installations. GnuPG for two packages that describe one. openssh and sshd for one package with two tools.

**How rare this is, isn't known.** On one PC, one of 90 programs was on `PATH` twice. That doesn't count copies outside `PATH`, those that other programs bring along, or versions in a version manager.
