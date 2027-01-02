# Glossary

Words DotForge uses in a particular way. A term is added when it has caused confusion or a reader would
have to guess. No implementation details here.

Specs, plans, messages and help all use these words, and only these, for these things.

## Setting tools up

### The things

- **Tool:** a program or PowerShell module that DotForge knows how to install and configure.
- **Config:** what you ask for. Your settings, including the `Tools` list. You own it, and DotForge never edits it.
- **Record:** what you have on this PC. DotForge's own list of the tools it manages and what it did for each.
- **Distribution:** a particular edition of a tool, such as Gpg4win for gnupg. Only mentioned when a tool has more than one.
- **Package:** what a tool, or one distribution of it, is called in a source, such as `GnuPG.Gpg4win` in winget. It describes an installation, and never identifies it: two packages can describe the same one.
- **Installation:** one copy of a tool on this PC. There can be several. Nobody may know where one came from.
- **Found:** an installation DotForge came across in the places it looks: `PATH`, the folders of package managers, and Windows' list of programs. There can be others, so DotForge never says "all installations".
- **Part of:** the product an installation came with, such as Windows or Git. What belongs to one product counts as one installation, also when it has the program twice.
- **Other product:** a program that has the same name as a tool's and isn't that tool, such as NanaZip's `7z.exe` for 7-Zip. It isn't counted as an installation of the tool.
- **In use:** the installation DotForge uses for a tool on this PC. The one your shell finds first is usually the same, but doesn't have to be.
- **Settings and data:** what you configured and what a tool keeps for you, such as keys, history and sign-ins. They belong to you, and outlive any installation. (_Config_ is only for DotForge's own settings.)
- **Source:** where a tool is installed from, such as winget, scoop or npm. In a tool's status it's where DotForge installed it from; empty means that DotForge didn't install it, or doesn't know.
- **Plan:** the list of steps a command is about to run. You see it before anything changes.
- **Step:** one change in a plan, such as making a link or copying a file.
- **Run:** one use of a command that carries out a plan.

### Why a tool loads

- **Your `Tools` list** decides what a new shell loads. The record only says what can load.
- **Installed by name:** you asked for it with `Install-DFTool <name>`. DotForge remembers that until you uninstall or release the tool. `+manual` stands for all of them. An adopted tool isn't one of them.
- **Managed tools:** `+managed` stands for every tool DotForge manages, installed or adopted.
- **Helper:** a tool that loads because another one needs it, such as the package manager that puts a program's folder on `PATH`. You didn't ask for it, and it stops loading
  when nothing that loads needs it.

### What you can do with a tool

[The tool lifecycle](tool-lifecycle.md) explains how a tool and its installations belong together, and which parts aren't built yet.

These come in pairs: install and uninstall, adopt and release, enable and disable. DotForge can be told one without the other, so a tool can be installed and not managed, or managed and
not loaded.

- **Discover:** see which tools are already on this PC (`Get-DFToolStatus -Installed`). Looking changes nothing.
- **Install:** get a program that isn't on the PC, through its source (`Install-DFTool`). DotForge manages it from then on.
- **Adopt:** bring a tool that is already on the PC under DotForge's management. The installation stays as it is, and is never DotForge's to remove. `Initialize-DFTool` does this.
- **Set up:** do the lasting work a tool needs: folders, links, config files, desktop settings. Installing, adopting and repairing all use it, and some tools need none of it. It never happens
  when a shell opens. A tool that is managed can be set up further without being adopted again.
- **Manage:** look after a tool's configuration and its place in your shell. DotForge manages a tool once it's installed through DotForge or adopted.
- **Enable:** have every new shell load a tool, by naming it in `Tools`, by itself or with a group.
- **Load:** use a tool's variables, aliases, functions and theme in one shell. That happens when a shell opens, for the enabled tools, or with `Register-DFTool` for the shell you're in. It changes nothing on
  the PC.
- **Disable:** stop loading a tool in new shells, by taking it out of `Tools` or naming it in `ExcludeTools`. It stays installed and managed.
- **Release:** end DotForge's management of a tool. The program stays, and so do your settings and data. It holds for the whole tool, whichever installations there are, until you adopt it again. `Reset-DFTool` does this. DotForge undoes only what it
  made and nobody changed.
- **Switch:** use another installation of a tool, and keep your settings and data. Not built yet.
- **Uninstall:** remove one installation of a tool from the PC (`Remove-DFTool`). If it was the last one, DotForge stops managing the tool, and a release still holds. If another one stays, so do your settings, and DotForge goes on managing the tool. When
  the one in use was uninstalled, it waits until you adopt the one that stays.

**Install or adopt?** You install a package. You adopt an installation that is there.

**Release, disable or uninstall?** Disable, and a tool only stops loading: DotForge still manages it. Release, and DotForge lets go of it: the program stays. Uninstall, and the program goes.

**Adopt or set up?** Adopt says what you want: DotForge takes care of a tool you have. Set up says what work that takes, which can be none.

### What DotForge does on the way

- **Fail:** a step didn't work, and DotForge couldn't correct it. A failure always leads to backing out.
- **Back out:** undo every step of a failed run for that tool, so it ends up exactly as it was before the run.
- **Redo:** put back what is gone, or what an update changed, and run the setup script again, because you asked (`Install-DFTool <tool> -Redo`).
- **Sync:** install and set up what your config asks for and this PC doesn't have (`Sync-DFTool`). It removes nothing.
- **Prune:** offer to uninstall the tools you took out of your config (`Sync-DFTool -Prune`). For PowerShell modules the word has [another meaning](#updating-powershell-modules).
- **Repair:** DotForge puts back its own pieces by itself after an update broke them (`Update-DFTool`, the update pickers, or a new shell after another app's update). It never touches yours, and
  it isn't a command.
- **Put back:** give a git setting the value it had before DotForge changed it, because you chose another tool to sign your commits, or none.

### The state a tool is in

A tool is always in exactly one of these.

| State | Meaning | Loads? |
|---|---|---|
| **Missing** | You asked for it, and it isn't installed | no |
| **Not set up** | It's installed, but it hasn't been set up. Also the state of an installed tool whose setup failed | no |
| **Ready** | Everything is done | yes |
| **Needs action** | DotForge's part is done, but the tool needs one more thing, such as fnm without a default Node | yes |
| **Needs adoption** | The installation it used was uninstalled, and another one is here. DotForge kept its settings and still manages it, until you adopt the other one or release the tool | no |
| **Skipped** | You told DotForge to leave it alone on this PC | no |
| **Released** | You ended DotForge's management of it, and it stays so until you adopt it again, whatever your config asks for | no |

### What the status says about a tool

`Get-DFToolStatus` answers each of these with yes, no or unknown, for every tool DotForge knows.

- **Installed:** the program or module is on this PC.
- **Available:** this shell finds its program on `PATH`, or the module in a module folder. What starts when you type the name is a question for `whence`.
- **Managed:** DotForge manages it on this PC: it was installed through DotForge, or adopted.
- **Enabled:** a new shell will ask for it, going by your config as it is now.
- **Loaded:** this shell loaded it.
- **Unknown:** DotForge can't tell, and says why. Shown as `?`; in a script it's `$null`. It's never treated as a yes or a no.
- **Inactive:** the state of a tool that this shell wasn't asked for. Nothing is wrong with it.

### Files and folders

- **XDG folders:** the standard folders DotForge puts config, data, state and caches in, such as `~\.config`.
- **Native location:** where a tool keeps its files when nobody tells it otherwise.
- **Own folder:** where a program keeps its files whatever it is told, as portable builds do. DotForge leaves them there.
- **Existing data:** files a tool already had at its native location before DotForge set it up.
- **Default config file:** a starting config DotForge copies once, only if you have none. From then on it's yours.
- **DotForge's file:** a file DotForge copies and keeps up to date, such as delta's theme. If you edit or replace it, DotForge
  leaves it alone. One that was there before DotForge is yours, also when it's the same.
- **Piece:** something DotForge made for a tool and still counts as its own: a link, one of DotForge's files, a desktop
  setting it wrote. A default config file isn't one, and neither is a file that was there before DotForge.
- **Made, found, unknown:** who made a file, link or setting that a tool uses. DotForge made it, it was there already, or an older note doesn't say. Only what DotForge made is
  ever changed or removed.
- **Desktop settings:** variables and Path folders saved in your Windows account, for programs that don't start from a
  shell.
- **Set aside:** rename a file or folder so it's no longer used. Nothing is deleted.

### Your answer about existing data

- **Fresh:** there is none, so the tool starts in the XDG folders.
- **Follow:** use your data where it already is.
- **Keep XDG:** both places hold data. Use the XDG copy, and set the other aside.
- **Skip:** leave this tool alone on this PC.
- **Relocate:** move your data into the XDG folders. Not built yet.

## Updating PowerShell modules

- **All-users module:** a PowerShell module installed for everyone on the PC. Changing it needs
  administrator rights.
- **DotForge-managed module:** a PowerShell module that one of DotForge's tool records installs from the
  PowerShell Gallery. DotForge looks after its version, through `Update-DFTool`.
- **Prune (a module):** remove older installed versions of a module and keep the newest. It never removes the module
  itself.
- **Scope:** who a module is installed for, either you or everyone on the PC.
- **Your module:** any other module you installed from a gallery. DotForge changes it only when you ask.
