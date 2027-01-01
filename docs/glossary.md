# Glossary

Words DotForge uses in a particular way. A term is added when it has caused confusion or a reader would
have to guess. No implementation details here.

Specs, plans, messages and help all use these words, and only these, for these things.

## Setting tools up

### The things

- **Tool:** a program or PowerShell module that DotForge knows how to install and configure.
- **Config:** what you ask for. Your settings, including the `Tools` list. You own it, and DotForge never edits it.
- **Record:** what you have on this PC. DotForge's own list of the tools it manages and what it did for each.
- **Source:** where a tool is installed from, such as winget, scoop or npm. In a tool's status it's where DotForge installed it from; empty means that DotForge didn't install it, or doesn't know.
- **Plan:** the list of steps a command is about to run. You see it before anything changes.
- **Step:** one change in a plan, such as making a link or copying a file.
- **Run:** one use of a command that carries out a plan.

### Why a tool loads

- **Your `Tools` list** decides what a new shell loads. The record only says what can load.
- **Installed by name:** you asked for it with `Install-DFTool <name>`. The record remembers that until you remove the tool. `+manual` stands for all of them.
- **Helper:** a tool that loads because another one needs it, such as the package manager that puts a program's folder on `PATH`. You didn't ask for it, and it stops loading
  when nothing that loads needs it.

### What can happen to a tool

- **Install:** put the program on the PC, through its source.
- **Set up:** do everything the tool needs once: folders, links, config files, desktop settings. It happens in
  `Install-DFTool`, never when a shell opens.
- **Load:** make a tool that is set up usable in one shell: its variables, aliases, functions and theme. It happens every
  time a shell opens, and changes nothing on the PC.
- **Fail:** a step didn't work, and DotForge couldn't correct it. A failure always leads to backing out.
- **Back out:** undo every step of a failed run for that tool, so it ends up exactly as it was before the run.
- **Redo:** put back what is gone, or what an update changed, and run the setup script again, because you asked (`Install-DFTool <tool> -Redo`).
- **Sync:** install and set up what your config asks for and this PC doesn't have (`Sync-DFTool`). It removes nothing.
- **Prune:** offer to uninstall the tools you took out of your config (`Sync-DFTool -Prune`). For PowerShell modules the word has [another meaning](#updating-powershell-modules).
- **Repair:** DotForge puts back its own pieces by itself after an update broke them (`Update-DFTool`, the update pickers, or a new shell after another app's update). It never touches yours, and
  it isn't a command.
- **Remove:** uninstall a tool and take it out of the record.

- **Put back:** give a git setting the value it had before DotForge changed it, because you chose another tool to sign your commits, or none.

### The state a tool is in

A tool is always in exactly one of these.

| State | Meaning | Loads? |
|---|---|---|
| **Missing** | You asked for it, and it isn't installed | no |
| **Not set up** | It's installed, but it hasn't been set up. Also the state of an installed tool whose setup failed | no |
| **Ready** | Everything is done | yes |
| **Needs action** | DotForge's part is done, but the tool needs one more thing, such as fnm without a default Node | yes |
| **Skipped** | You told DotForge to leave it alone on this PC | no |

### What the status says about a tool

`Get-DFToolStatus` answers each of these with yes, no or unknown, for every tool DotForge knows.

- **Installed:** the program or module is on this PC.
- **Available:** this shell finds its program on `PATH`, or the module in a module folder. What starts when you type the name is a question for `whence`.
- **Managed:** the record says that DotForge set it up here. Who installed it doesn't matter.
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
- **DotForge's file:** a file DotForge copies and keeps up to date, such as delta's theme. If you edit it, DotForge
  leaves it alone.
- **Piece:** something DotForge made for a tool and still counts as its own: a link, one of DotForge's files, a desktop
  setting it wrote. A default config file isn't one.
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
