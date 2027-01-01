# DotForge profile examples

**Audience:** DotForge users setting up or reorganizing their PowerShell profile.  
**Topic:** complete example profiles to copy, and what each one is for.  
**Goal:** pick the example closest to what you want and use it as your `$PROFILE`.

Copy one of these files as your `$PROFILE` starting point, or borrow parts of them. Examples 01–04 are complete profiles that the test suite runs in a sandbox; 05–07 are walkthroughs of interactive commands.

| File | When to use |
| --- | --- |
| `01-minimal.ps1` | Getting started, CI, shared machines: no configuration |
| `02-standard.ps1` | A typical setup: a configuration hashtable and an explicit tool profile |
| `03-selective.ps1` | A lean startup: register tools in groups instead of all at once |
| `04-vscode-fastpath.ps1` | A full profile with a lighter path for VS Code's terminal |
| `05-trifle-catalog.ps1` | Package catalog lookups (`trifle`) and a scheduled cache refresh |
| `06-winget-pickers.ps1` | winget pickers (`wins`, `wrm`, `wup`) and their keys |
| `07-scoop-choco-pickers.ps1` | scoop (`sins`, `srm`, `sup`) and Chocolatey (`cins`, `crm`, `cup`) pickers |

## Quick start

The smallest useful profile, the same as `01-minimal.ps1`:

```powershell
Import-Module DotForge
Start-DFSession -Config @{ Tools = @('+core', '+manual') }
```

The examples pass `-Config` so each one runs on its own. In your own profile, keep the settings in
`~/.config/dotforge/config.psd1` and call `Start-DFSession` with no `-Config`; see the
[configuration guide](../docs/guide/configuration.md#quick-start).

## Common patterns

### Adopt the tools you have

See what you have that DotForge doesn't manage, and what adopting it would change:

```powershell
Import-Module DotForge
Get-DFToolStatus -Adoptable | Initialize-DFTool -WhatIf
```

Remove `-WhatIf` to adopt them. To leave some out, put a filter in between: `Where-Object Name -ne docker`. New shells load the ones you name in `Tools`.

### Let go of a tool, and keep it

See what releasing a tool would undo, and what the program needs to find your settings without DotForge:

```powershell
Import-Module DotForge
Reset-DFTool bat -WhatIf
```

Remove `-WhatIf` to release it. `Get-DFToolStatus -Released` shows the instructions again, and `Initialize-DFTool bat` takes it back.

### Install missing tools on first run

The session already knows which requested tools are missing (each record knows its real executable: ripgrep's is `rg.exe`), so let it plan the install:

```powershell
Import-Module DotForge
Start-DFSession -Config @{ Tools = @('eza', 'bat', 'fzf', 'ripgrep') }
Install-DFTool -Missing -WhatIf
```

Remove `-WhatIf` to install for real.

### Query the registry

```powershell
Import-Module DotForge
Get-DFTool -Tag pager | Sort-Object name | Select-Object -ExpandProperty name
```

```text
bat
delta
less
moor
ov
```

For themes, choosing between eza and lsd, and skipping tools, see the [configuration guide](../docs/guide/configuration.md). For everything else, start at the [documentation index](../README.md#documentation).
