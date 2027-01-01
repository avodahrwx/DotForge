# Changing over from 0.7

**Audience:** anyone who used DotForge 0.7 or a development build after it.  
**Topic:** what to run once after updating, and what replaces the removed commands.  
**Goal:** get the same tools as before in your shell.

## Run this once

In 0.7, starting a shell also set your tools up. Now you ask for that once, and a shell only loads tools that are set up. After updating, open a new shell and run:

<!-- system -->

```powershell
Install-DFTool -Pending -WhatIf   # shows what it would do
Install-DFTool -Pending
```

It lists the tools that aren't set up yet, shows a plan, and asks once. If you already have data for a tool, it asks what to do with it. Tools that an earlier DotForge set up completely stay as they are. If a tool's setup fails, everything it did for that tool is put back, and it tells you why.

## Commands that are gone

| You used | Now |
| --- | --- |
| `Invoke-DFToolSetup bat` | `Install-DFTool bat -Redo` |
| `Invoke-DFToolSetup bat -Force` | Delete or rename the config file, then `Install-DFTool bat -Redo` |

Only development builds had these:

| You used | Now |
| --- | --- |
| `Resolve-DFToolConflict` | `Install-DFTool -Pending`: it asks about each tool |
| `Resolve-DFToolConflict bat -Adopt` | `Initialize-DFTool bat -Existing Follow` |
| `Resolve-DFToolConflict bat -KeepXdg` | `Initialize-DFTool bat -Existing KeepXdg` |
| `Get-DFToolStatus -Conflict` | `Get-DFToolStatus -NotSetUp` |
| `Set-DFDesktopEnv komorebi` | `Initialize-DFTool komorebi`, or `Install-DFTool komorebi -Redo` to bring back a setting you removed |
| `Set-DFDesktopEnv`, answering Replace | Delete your own value in Windows, then `Install-DFTool komorebi -Redo` |
| `Set-DFDesktopEnv fnm`, answering Before | `Initialize-DFTool fnm`, then move its folder up in the Windows `PATH` dialog |

`Remove-DFDesktopEnv` stays.

## Other things that work differently

- **A tool you install by name loads in new shells only when `Tools` asks for it.** Add its name, or `+manual` for every tool you install that way. In development builds after 0.7 it always loaded, and so did a tool you took out of `Tools`. To get that back, add `+managed`.
- **`Sync-DFTool` only adds.** It names the tools you took out of `Tools`; `Sync-DFTool -Prune` offers to uninstall them.
- **`Remove-DFTool` keeps your settings when another installation of the tool stays,** such as Windows' own `curl`. If the one you used went, `Initialize-DFTool` adopts the other one. See [What an uninstall takes](safety.md#what-an-uninstall-takes).
- **A mistake in the config file** can leave a new shell without tools. The message names the line. See [When the config has a mistake in it](configuration.md#when-the-config-has-a-mistake-in-it).
- **`Register-DFTool` doesn't set a tool up.** For a tool that isn't set up, it names the command that does it.
- **Tools you installed yourself** have a command of their own: [`Initialize-DFTool`](getting-started.md#step-3-adopt-your-tools) adopts them, and never installs anything.
- **In a script** that prepares a new PC, use `Sync-DFTool -UseDefaults` instead of `Install-DFTool -Missing -UseDefaults`. It installs what is missing and sets everything up.

See [When DotForge finds your existing config](configuration.md#when-dotforge-finds-your-existing-config) for what `Follow` and `KeepXdg` do.
