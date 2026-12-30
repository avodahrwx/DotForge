# age, rage and the file-encryption role

**Goal:** `Install-DFTool age` or `Install-DFTool rage` gives you a small tool that encrypts files, and DotForge knows which of its tools can do that.

**Status:** agreed and built 2026-12-30. Only the try on a real PC is left.

The words are in the [glossary](../../glossary.md).

## What you'll notice

- Two new tools, `age` and `rage`. You need only one: they do the same job and read each other's files.
- No setup, no questions and no settings. Neither tool has any.
- Tab completes the options of both, when carapace is set up.

## What was checked

On 2026-12-30, in Windows Sandbox, with age 1.4.0 and rage 0.13.0.

| Source | Works | Leaves files or variables behind | Differs in |
|---|---|---|---|
| winget `FiloSottile.age` | Yes | No | Leaves out three helper programs that scoop's has (`age-plugin-pq`, `-tag`, `-tagpq`) |
| scoop `extras/age` | Yes | No | |
| winget `str4d.rage` | Yes | No | Brings Microsoft's C++ runtime along |
| scoop `main/rage` | Only if Microsoft's C++ runtime is there already | No | Doesn't bring that runtime. On a fresh PC rage doesn't start, and shows no reason |
| Chocolatey `age.portable` | Not tried | | Only an old test version, 1.0.0-rc1 |
| `cargo install rage` | Yes, on a PC with Rust | No | Builds it from source: about a minute on your PC |

- **Each reads the other's files,** also with the newer kind of key that is meant to withstand quantum computers. Both make that kind by default now.
- **Without the helper programs, winget's age still made and used that kind of key.**
- **They don't get in each other's way.** No source installs rage under the name `age`, or the other way round. rage's download holds only `rage.exe` and `rage-keygen.exe`,
  and winget and scoop add only those two names. cargo's package has no `age` program either. Both were installed side by side, from winget and from scoop.
- **Neither reads a settings file or has a usual place for keys.** You name the key file each time. So there is nothing to move to an XDG folder, and nothing for setup to find.
- **`age-keygen` warned that the key file can be read by others.** In `C:\w` that was true. It warns inside your own user folder too, where only you,
  Windows and administrators can read it. The guide says so. rage gives no warning.
- **Text sent through PowerShell's pipe comes back unchanged,** accents included.
- **carapace completes `age`, but not `rage`.** rage's download has no completions for Windows.
- **rage asks for a passphrase in a window if it finds a program called `pinentry` on `PATH`,** and in the terminal otherwise. GPG and git both bring one. On your PC neither
  is on `PATH`, so it would ask in the terminal.

## Decisions

| # | Decision | Status | Choice |
|---|---|---|---|
| F1 | Which tools | Settled (2026-12-30) | Both age and rage |
| F2 | What the role does | Settled (2026-12-30) | It's a list, with no winner |
| F3 | Your keys | Agreed (2026-12-30) | DotForge never makes, moves or looks for them |
| F4 | Which sources | Settled (2026-12-30) | winget and scoop, and cargo for rage |
| F5 | Completions for rage | Agreed (2026-12-30) | DotForge ships a small file for carapace |
| F6 | gnupg in the role | Agreed (2026-12-30) | Yes |
| F7 | A group for them | Agreed (2026-12-30) | Not yet |

### F1. Which tools

| Option | Pros | Cons |
|---|---|---|
| **A. Both** (selected) | You choose. Someone who has either is supported | Two records for one job |
| B. Only age | One record. It's the original | Someone who has rage gets nothing |

**Why A:** you named both. Each record is a few lines.

### F2. What the role does

| Option | Pros | Cons |
|---|---|---|
| **A. A list of tools that can encrypt files, as `grep` is for searching** (selected) | No choice to make, no question. All of them work side by side | It only informs: it sets nothing |
| B. One winner, with shared commands such as `encrypt` | One command, whatever the tool | GPG works too differently from age for one command to be clear, and a mistake here can cost you a file |

**Why A:** there is no shared setting, such as `EDITOR`, for a winner to control.

### F3. Your keys

| Option | Pros | Cons |
|---|---|---|
| **A. DotForge never makes, moves or looks for them** (agreed) | No risk to your keys. The same rule as for GPG | You choose where to keep the file, and name it each time |
| B. Setup makes a key in an XDG folder | Ready to use at once | DotForge would create a secret that you may not know you have to back up |

**Why A:** a lost key means lost files. Making one should be something you do on purpose. The guide will show how.

### F4. Which sources

| Option | Pros | Cons |
|---|---|---|
| A. winget and scoop | Both were tried | No Chocolatey or cargo |
| B. Chocolatey's `age.portable` too | One more source | A test version that is years behind |
| **C. winget and scoop, and cargo for rage** (selected) | For people who use Rust, and always the newest version | Slower, and needs Rust and its build tools |

**Why C:** you want cargo for every tool written in Rust, as a general rule. The 18 older records that lack it are T-106 in `TODO.md`. For rage the order is winget, cargo, then scoop, because scoop's copy may not start.
Whatever the source, setup checks that the C++ runtime is there. If it isn't, the tool's status says what to install.
A copy you already have from another source still works, because no build needs anything from DotForge.

### F5. Completions for rage

| Option | Pros | Cons |
|---|---|---|
| **A. A small file for carapace, as DotForge has for mdv** (agreed) | Tab works for both. No new code | Written by hand, so a new rage option is missing until it's added |
| B. None | Nothing to keep up | `rage` is the only one of the two without them |

**Why A:** rage has about a dozen options and they rarely change.

### F6. gnupg in the role

| Option | Pros | Cons |
|---|---|---|
| **A. Yes** (agreed) | It does encrypt files. The list is honest | Its files can't be read by age or rage, and the other way round |
| B. No, only tools that read each other's files | Everything in the list fits together | GPG is missing from a list it belongs in |

**Why A:** the role says what a tool can do, not which files it reads. The guide will say that part.

### F7. A group for them

A group, such as `+git`, lets you ask for several tools at once.

| Option | Pros | Cons |
|---|---|---|
| **A. Not yet: name the tool you want in `Tools`** (agreed) | You get one tool, not two that do the same | One more name in your list |
| B. An `encryption` group with gnupg and age | One word for both | Too early: the commit signing role may want the same group |

**Why A:** decide it together with commit signing, which comes next.

## Tasks

### Task 1: the last check

- [x] In the Sandbox, scoop's rage on a PC without Microsoft's C++ runtime. If it doesn't start, name scoop as a source to avoid for rage, with the reason
- [x] Whether `age-keygen` also warns inside your own user folder, so the guide can say what to do

### Task 2: the tools and the role

- [x] Add the `file-encryption` role as a list, and put gnupg in it
- [x] Add the `age` and `rage` records, and their entries in the catalog's lists
- [x] Add the carapace file for rage, and check it against `rage --help`

### Task 3: finish

- [x] Guide: how to make a key, encrypt, decrypt and back up the key; that age and rage share files and GPG doesn't. Changelog and generated files
- [x] Full suite. Then install both through DotForge in the Sandbox, from winget and from scoop, and check that `age` is still age. (cargo was tried on
  its own, not through DotForge.)
- [x] Merge and push, with GitHub's check green
- [ ] Try one on your PC, with your go-ahead
