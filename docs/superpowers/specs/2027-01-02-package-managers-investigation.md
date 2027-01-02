# What the package managers know and do

**Status:** finished on 2027-01-02. This is task 7 of [the plan](../plans/2027-01-01-installations.md) for [seeing and choosing installations](2027-01-01-installations-design.md). Nothing was built for it. Piece 6 will use the same tables.

Everything was tried in the virtual machine, with programs installed for the purpose. While a command ran, I recorded which programs it started, which network names it looked up, and which files it changed. On your PC I only counted entries in Windows' list of programs.

**winget** was tried as 1.11 and as 1.30. Where it matters, the table says which.

## In short

- **DotForge's own commands keep to your table.** A new shell, the status, adopting and releasing start no package manager and use no network.
- **Only winget has no list that is purely local.** It fetches its catalog again when the saved one is more than 15 minutes old. All the others answer from their own files.
- **A package manager that says "uninstalled" hasn't always looked.** With a drive unplugged, winget said "Successfully uninstalled". The program was still on the drive.
- **A package with its own uninstaller in its own folder can't be uninstalled once that folder is gone.** So N14's exception can only ever work for some packages.
- **One mistake in DotForge:** when the check for updates fails, `Update-DFTool` says "Everything is up to date".

## What DotForge starts today

| You do | Programs started | Network | Files changed, besides DotForge's own |
| --- | --- | --- | --- |
| Open a shell | None | None | None |
| `Get-DFToolStatus`, with each of its switches | None | None | None |
| `Initialize-DFTool`, `Reset-DFTool`, with and without `-WhatIf` | None | None | None |
| `Install-DFTool -WhatIf`, `Sync-DFTool -WhatIf`, `Sync-DFTool -Prune -WhatIf` | None, in the cases tried | None | None |
| `Remove-DFTool -WhatIf`, from scoop | None. scoop's list runs inside PowerShell | None | None |
| `Remove-DFTool -WhatIf`, from winget | winget's background program | winget's catalog and the Store | winget's saved catalog and its log |
| `Remove-DFTool -WhatIf`, from cargo | choco and cargo, to ask for their lists | None | choco's logs |
| `Update-DFTool -WhatIf`, with tools from scoop | git, once for scoop and once for each bucket | github.com | git's note of the last fetch, in each of those folders |

**That fits what you expect.** The last three rows are the side effects to document. For tools from elsewhere, an update check does what [the table below](#asking-without-side-effects) says. Nothing here installs, updates or removes anything.

## What each package manager can tell

| Package manager | A package is | Where its program is | For you, or for the whole PC | Lists only what it installed itself |
| --- | --- | --- | --- | --- |
| scoop | A folder with its name | In that folder | Both, in separate folders | Yes |
| winget, no installer | An entry in Windows' list, which winget wrote | The entry names the folder | Both. **The two entries have the same name** | Yes, the entry says so |
| winget, MSI | An entry with a unique number | The entry, or Windows Installer's list of files (0.02 seconds for one package) | The entry says it | **No** |
| winget, other installers | An entry, with a name the installer chose | The entry, when the installer wrote it. Notepad++ doesn't | The entry says it | **No** |
| winget, Windows apps | The app's full name | Windows knows | Not said | **No** |
| choco, files | A folder with its name | In that folder | The whole PC | Yes |
| choco, installers | A folder, and a note with the exact entry in Windows' list | The note has the entry, its folder and its uninstaller | The whole PC | Yes |
| cargo | A line in cargo's own list | One folder for all packages. The list names the programs | You | Yes |
| npm, pnpm, bun | A folder in its own place | In that folder, with launchers in another | You | Yes, and none lists another one's |
| uv, pipx | A folder in its own place | Both name the folder and the launchers | You | Yes |
| pip | A note beside Python's packages | One folder for all packages. The note names the files | You (`--user`), or that Python | Yes |
| mise | A folder for each version | `mise ls` names it | You | Yes |
| PowerShell Gallery | A folder for each version | In that folder | Both | Yes |
| Windows' optional features | A name Windows knows | A fixed folder, from the tool's record | The whole PC | Yes |

**winget lists what it recognizes, and not only what it installed.** I installed 7-Zip with Chocolatey. winget listed it as `7zip.7zip`, and `winget uninstall` removed it. Chocolatey went on listing its own package. So both can manage that one program, and neither answer says who installed it.

**winget's details** (`winget list --details`) came with 1.28. They give the entry's name, the folder, who it's for and the architecture, for all packages in one call of half a second. The words are translated, but the entry's name isn't:
`ARP\User\X64\sharkdp.bat_Microsoft.Winget.Source_8wekyb3d8bbwe` is the same in German. I also asked for Japanese and French, and got English. With `--output-locale en-US`, winget 1.30 answers in English on a German Windows too. Version 1.11 answers with its help text and an error code, so DotForge can tell.

## Naming exactly one installation

| Package manager | Can you name exactly one? | How |
| --- | --- | --- |
| winget | Yes | The package, and `--scope user` or `--scope machine`. Without the scope it refuses when both are here. **The entry's name alone isn't enough**, because both have the same |
| winget's PowerShell module | No | Its uninstall has no way to say which scope |
| scoop | Yes | `-g` means the one for the whole PC. Without it, yours. **Its exit code is 0 even when it did nothing** |
| choco | Yes | There is one for the PC |
| npm, pnpm, bun, uv, pipx | Yes | Each has one, in its own place. Removing npm's leaves pnpm's and bun's, and the same goes for pip, pipx and uv |

winget also uninstalls without a network. Unless it's told `--source winget`, it asks the Store too.

**From a shell with admin rights, winget refuses to uninstall what was installed only for you.** It says so, and does nothing.

## Asking without side effects

| Package manager | The list | The check for updates |
| --- | --- | --- |
| scoop | Local, and changes nothing | `scoop status` fetches from GitHub, and updates git's notes. `scoop status --local` doesn't |
| winget | **Fetches its catalog when the saved one is more than 15 minutes old.** Without a network it uses the saved one. Writes a log | The same |
| choco | Local. Writes its logs | Asks community.chocolatey.org |
| cargo | Local, and changes nothing | Has none |
| npm | Local. Writes a log | Asks registry.npmjs.org |
| pnpm | Local, and changes nothing | Asks registry.npmjs.org |
| bun | Local | DotForge doesn't ask for it |
| uv | Local. With `--show-paths` it changes nothing | Asks pypi.org |
| pip | Local, and changes nothing | No lookup was seen, so it probably used saved answers |
| pipx | Local. Writes a log | DotForge doesn't ask for it |
| mise | Local, and changes nothing | No lookup was seen, as with pip |
| PowerShell Gallery | Local, and changes nothing | Not tried |
| Windows' optional features | Local, and changes nothing | None |

winget has a [setting for those 15 minutes](https://learn.microsoft.com/windows/package-manager/winget/settings#updating-settings), and with 0 it looked nothing up. It's your setting, so DotForge leaves it alone.

**A failed check can look like "nothing new".** With the network off, scoop, choco, pnpm, pip and mise all ended with exit code 0. scoop and choco print an error above it. pnpm, pip and mise gave the same answer as with a network. Only npm and uv reported an error.

- **DotForge passes that on:** with scoop's fetch failed, `Update-DFTool` says "Everything is up to date". An update that couldn't be checked has to say so. Task 11 corrects it, for every package manager.
- winget's module failed in two of four runs with "Failed to create instance", while `winget` itself worked. DotForge's list then stops with an error, which is right. By its code, its check for updates says nothing, which is the same mistake.

## When the program is missing

What happened when I deleted things by hand and then asked the package manager to uninstall the package:

| Package | Only the program is gone | Its folder is empty | Its folder is deleted |
| --- | --- | --- | --- |
| winget, no installer | **Refuses:** "has been modified" | Works. Leaves the link `rg.exe` | Works. Leaves the link |
| winget, MSI | Works | Works | Works |
| winget, other installers | Works, if the uninstaller is still there | **Fails,** and stays in the list | **Fails,** and stays in the list |
| scoop | Works | Works. Leaves two launchers | Not listed any more. Leaves two launchers |
| choco, files | Works. Leaves the launcher | Not listed any more | Not listed any more |
| choco, installers | Works | **Fails,** and stays in the list | **Fails,** and stays in the list |
| cargo | **Fails,** and stays in the list | (all share one folder) | (all share one folder) |
| npm | Works | Works. Leaves three launchers | Not listed any more. Leaves them |
| bun | Works | Works | Not listed any more |
| uv | Works | Works. Leaves the launcher | Not listed any more. Leaves it |
| pipx | Works | Works | Not listed any more. Leaves the launcher |
| pip | Works | Works. Leaves the folder | Works |
| PowerShell Gallery | Works | Not listed any more. Leaves the folder | Not tried |

pnpm keeps its packages in folders with generated names. I didn't find the right one to delete, so its last two columns are unknown. mise wasn't tried.

**Why some fail:** their uninstaller was in the folder. Without it nothing is left that could do the work. MSI packages work because Windows keeps a copy of the uninstaller elsewhere.

**What helps then:** `winget install --id … --exact --force`, and then uninstalling it. That worked for Notepad++ and for 7-Zip. Without `--force`, winget finds "an existing package already installed" and does nothing.

**An uninstaller can still be at work when winget says that it's finished.** Right after uninstalling Notepad++, winget listed it once more, and its folder was gone a second later.

### Deleted, or only out of reach?

| The place | What Windows answers | DotForge's check says |
| --- | --- | --- |
| A deleted folder, or its parent is gone too | Not found | Gone |
| An unplugged drive | **Also "not found"** | Can't be reached |
| A network folder that is off, or a server that doesn't exist | An error | Can't be reached |
| A folder that can't be opened | It's there | It's there. Opening it fails |
| Something inside a folder that can't be opened | **Also "not found"** | Can't be reached |
| A link to an unplugged drive | The link is there | It's there. Opening it fails |
| **Another disk that got the same letter** | Not found | **Gone, which is wrong** |

So a deleted and an unreachable folder can be told apart, with one exception: two disks that take turns at the same letter.

**What happens without that difference:** I installed ripgrep on a second drive and unplugged it. winget listed it and said "Successfully uninstalled". After plugging the drive in, ripgrep was there, and winget didn't know it any more. Notepad++ on the same drive failed, and stayed in the list.

### Windows' list isn't proof of a folder

On your PC, with GnuPG left out, it has 228 entries:

| | Entries |
| --- | --- |
| Name a folder that is there | 152 |
| Name no folder | 68 |
| **Name a folder that isn't there** | 8 |
| Folders that several entries name | 2 |
| On another drive than Windows | 5 |

Those 8 all have an uninstaller of their own. I don't know whether their programs are gone or only somewhere else, and that's the point: the entry alone doesn't say.

## Programs in one folder

| | Git | MSYS2 |
| --- | --- | --- |
| The entry in Windows' list | `Git`, one folder | `MSYS2`, one folder |
| The same program more than once | `git.exe` in `cmd`, `bin` and `ucrt64\bin` | `jq.exe` in `usr\bin`, `ucrt64\bin` and `clang64\bin` |
| What the files say | All "Git", the same version, 64-bit | jq's say nothing. openssl's all say the same, with the same version |
| What they are | One installation | Three packages, with three different files |
| What stage 5.1 shows | One | **One, which is wrong** |

The files can't tell them apart, since openssl's three look the same. What does is **which product the folder belongs to:** Git's folder is Git. MSYS2's folder isn't jq.

## What this changes

| | For |
| --- | --- |
| [N14](2027-01-01-installations-design.md#n14-a-package-without-a-program) gets a narrower recommendation, and needs your answer | Task 8 |
| [N6](2027-01-01-installations-design.md#n6-what-counts-as-an-installation) gets its rule for programs in one folder | Task 8 |
| For winget, an update or uninstall always says for whom (`--scope`), and asks only winget's own catalog | Tasks 10 and 11 |
| For scoop, the one for the whole PC needs `-g` | Tasks 10 and 11 |
| "Uninstalled" and exit code 0 prove nothing. DotForge looks afterwards, as it does since the corrections. When the package is still listed, it waits a few seconds and looks again | Task 10 |
| A check for updates that failed is shown as failed | Task 11 |
| From a shell with admin rights, a package installed only for you is declined before anything starts | Tasks 10 and 11 |
