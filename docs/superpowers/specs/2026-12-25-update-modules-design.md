# Updating your PowerShell modules (T-89)

**Status:** implemented 2026-12-26. Not yet tried on real modules: an update, and `-UpdateHelp`. Test feature for the ticket workflow trial.

A command, `Update-DFModule`, that shows which of your PowerShell modules have updates, updates them,
and on request removes old versions and updates help. Terms in *italics* are in the
[glossary](../../glossary.md).

## Why

PowerShell keeps every version of a module side by side and never removes the old ones. Your profile's
`Update-AllModules` handles that, but it hides update errors and still prints a check mark, always
removes old versions, always updates help, and permanently marks the PowerShell Gallery as trusted.

## Goals

- See what has an update before anything changes.
- Every failure is reported, with its reason.
- Nothing is removed unless you ask.
- Modules DotForge relies on can't be changed or removed directly through this command.

## Non-goals

- Supported versions or a private folder for DotForge's own modules (T-98).
- Asking for administrator rights.
- Installing modules, or updating installed scripts.
- Modules from other places, such as ps-dotenv from Scoop.
- Removing `Update-AllModules` from your profile. That's yours to do once this works for you.

## Usage

| Command | Result |
|---|---|
| `Update-DFModule` | Lists modules with installed and available versions. Changes nothing |
| `Update-DFModule -All` | Updates every one of *your modules* that has an update |
| `Update-DFModule -Name Pester, ImportExcel` | Updates only those |
| `-Prune`, with `-All` or `-Name` | Also *prunes* them, including any already up to date |
| `-UpdateHelp`, alone or with `-All` or `-Name` | Updates PowerShell's help files for all modules |
| `-WhatIf` | Shows what would change, and changes nothing |

`-Prune` without `-All` or `-Name` is an error, so it can never mean "everything" by accident.

## Which modules

**Your modules:** modules installed with PowerShell's module commands (`Get-InstalledPSResource`), except
*DotForge-managed modules*.

**DotForge-managed modules:** those whose tool record names a PowerShell Gallery package, whether or not
the tool is active in the session. Today: PSFzf, Terminal-Icons, posh-git, GoogleFonts and NerdFonts. The
list is read from the records, never written into the code. They are shown in the table, marked as
managed by DotForge, with `Update-DFTool` as the command to use. Naming one gives a Skipped result that
says the same.

**PSReadLine** has a record but no gallery package, so `Update-DFTool` can't update it. A copy you
installed counts as yours until T-98 decides otherwise.

**All-users modules** need administrator rights. Without them, they are listed and skipped, with the
reason. In an administrator shell they are updated like the rest. A module installed both for you and
for all users is two rows, each handled separately.

## Behavior

**The table** shows Module, Scope, Installed and Update. Update is the newer version, "up to date",
"managed by DotForge", or "unknown" when the gallery can't be reached or doesn't list the module. It never
shows "up to date" when the check failed. Each module is looked up only in the gallery it was installed from;
if that isn't recorded, it is "unknown". If one scope can't be read, a warning says so and the other is
still listed. A scope with no modules is simply empty.

**Updating**

- A module whose available version is unknown is Skipped, with the reason, for `-All` and `-Name` alike.
  There is no exact version to install. A module with only preview releases is one example.
- After each update the installed versions are read again. The result is Updated only if a newer version
  is really there.
- If PowerShell reports an error but the newer version is there, the result is Failed, and says the version may
  be incomplete.
- One failure doesn't stop the rest.
- The exact version to install is always named, so PowerShell can't choose a preview or a version already
  installed. Preview releases are never offered. If you installed a preview newer than the latest stable release, it
  counts as up to date.
- The gallery is trusted for that one call only. Your saved setting doesn't change. `-WhatIf` and `-Confirm` name it.
- If anything was updated, a closing line says to open a new shell to use the new versions.

**Dependencies.** Updating a module also updates the modules it needs. PowerShell does this itself. So
updating one of yours could install a newer copy of a DotForge-managed module. Turning that off could
break the module being updated, so version 1 allows it and names any DotForge-managed module that changed.
T-98 is the real fix.

**Pruning** keeps the newest installed version in each scope and removes the rest, with these exceptions:

- If the module's update failed or couldn't be confirmed, or its available version is unknown, nothing is
  removed.
- A version loaded in the current shell is kept.
- A version another module needs is kept. DotForge checks this itself: it reads what every installed
  module's manifest asks for (exact, minimum and maximum versions) and keeps the newest version that meets
  each need. Each scope is checked on its own, against what modules in both scopes need. PowerShell's own
  check, which ignores maximum versions, stays on as well.
- If any module's manifest can't be read, nothing at all is removed in that run, because it could need
  anything. The reason names the file.

Pruning starts after every update has finished, because an update can change what a module needs. It doesn't
ask for confirmation unless `-Confirm` is used. Every old version that stays is listed in Kept with the reason,
including one that PowerShell or Windows refused to remove; the update still counts as Updated.

With `-WhatIf`, the versions that would be removed are shown, and `-Verbose` adds those that would be kept, and
why.

Some needs can't be seen: a version that only a script, a profile or another user's module asks for, or one
loaded in a different shell. The command's help says so.

**Help** is updated last, for every module on the PC, even with `-Name`. It is saved for you, not for all users.
Modules without downloadable help are common, so problems there are shown as one short warning and don't change
any module's result. Being offline looks the same to PowerShell, so the warning mentions that too. With `-WhatIf`,
PowerShell's help command isn't called at all, because it would still go online.

**Output** is one object per module: Module, Scope, Result (Updated, UpToDate, Failed or Skipped),
Version, Removed, Kept and Detail. Module, Scope, Result and Detail are shown by default, so Detail also says
what was removed or kept. With no options, it is the table rows. With `-WhatIf`, a module that would change
gives PowerShell's "What if" line and no result.

**An unknown name** gives a warning, and the other names are still handled. Names are exact; wildcards aren't
supported.

## How it is built

- A public function next to `Update-DFTool`, using the same private helpers. Commands that change modules
  go through `Invoke-DFManagerCommand`, the one place DotForge runs a package manager.
- Reading installed modules, looking up available versions, reading loaded modules and updating help each
  sit behind a small function that tests can replace.
- PSResourceGet commands are called with their module name, because an old PowerShellGet beta can hide
  them.
- No alias, no picker and no new setting.

## Testing

Every test uses fake modules. A test fails if a real update, removal, gallery lookup or help update is
reached. At least these cases are covered:

1. With no options, nothing that changes modules is called.
2. `-WhatIf` changes nothing, with every combination of options.
3. A DotForge-managed module is never passed directly to an update or removal, with `-All` or `-Name`.
4. All-users modules are skipped without administrator rights, and updated with them.
5. An update that reports success but installs nothing newer is Failed, and nothing is pruned.
6. One failure among several leaves the others Updated.
7. Pruning keeps the newest, a loaded version, and one that another module needs, including when the need
   is only an upper limit.
8. A preview version sorts correctly against stable ones, and is kept when it is the newest.
9. An unreachable gallery gives "unknown", never "up to date".
10. An unknown module is Skipped with the reason, and never passed to an update or removal.
11. A dependency update that changes a DotForge-managed module is named.
12. `-Prune` alone is an error.

One check by hand, by you, on your own PC: run it with no options, then with `-All -Prune -WhatIf`, and
see whether the list is right before running it for real.

## Decisions

| Chosen | Rejected | Why |
|---|---|---|
| Show first, change with `-All` or `-Name` | Update everything straight away | Works like `Update-DFTool` |
| Skip and list all-users modules | One administrator prompt; ignoring them | Simple to test, and they don't go stale unseen |
| Leave DotForge's modules to `Update-DFTool` | Treat all modules alike | A breaking update could stop DotForge's integrations |
| Pin DotForge's modules separately (T-98) | Include it here | It's a feature of its own, and this one stays small |
| Prune only when asked, keeping only the newest | Always prune; keep two; a `-Keep` number | An old version can be reinstalled from the gallery |
| `-UpdateHelp` | `-Help` | `-Help` looks like it shows the command's own help |
| DotForge checks what other modules need before pruning | PowerShell's check alone; never pruning a needed module | PowerShell ignores upper limits; never pruning would let old versions pile up |
| One unreadable manifest stops all pruning | Remove what looks unrelated anyway | That module could need any version |
| `-Prune` doesn't ask first | Confirm by default | You asked for it by name, and `-WhatIf` shows what would go |
| Skip modules whose available version is unknown | Try them anyway, as `Update-DFTool -All` does | An update always names an exact version, and PowerShell choosing one could install a preview |
| Treat a module with no recorded gallery as unknown (proposed 2026-12-26) | Search every registered gallery and take the newest, as first built | Another gallery could offer a different module by the same name, and it would be trusted without asking. Such a module must be updated by hand |
| Let dependencies update | Skip dependencies | Skipping could break the module being updated |

## Outcome

Built as designed, with three changes made along the way:

- `-All` skips modules whose available version is unknown. The first version of this spec had it try them, which
  conflicted with always naming an exact version.
- One unreadable manifest stops all pruning in that run, not only for modules it might need.
- A module with no recorded gallery is skipped, not looked up everywhere. A security review found the risk on 2026-12-26.

Tested with fake modules. On a real PC, the list and `-WhatIf` were correct (2026-12-25). In the first real run, by the
user over SSH the same day, `-Prune` removed `Microsoft.WinGet.Client` 1.29.380 and kept 1.30.320. Checked the next day:
no other module folder had changed, and nothing was left to prune.

No real update or help update has been run yet. Every module the command may update was already current.

## Checked before building on it

Read on 2026-12-25 from the source of PSResourceGet 1.3.1, the installed version, and PowerShell 7.7.1.
Nothing was run against installed modules. Another version may behave differently.

**Does PowerShell refuse to remove only the version in use, or every version?** Only particular versions,
and not always the one in use. It looks at what each installed module's manifest asks for:

| The other module asks for | Removal is refused for |
|---|---|
| An exact version | That version |
| A minimum version, with or without a maximum | The version equal to the minimum, even if a newer one would do |
| Only a maximum version, or no version | The last copy left, whatever its version |

So PowerShell doesn't protect every version that is needed. If a module accepts 1.1 up to 1.9, and 1.5 and
2.0 are installed, removing 1.5 is allowed and that module stops loading. That is why
DotForge does its own check before pruning (decided 2026-12-25). The other pruning rules hold as written.

Evidence: `CheckIfDependency` in [UninstallPSResource.cs][uninstall], lines 394-498, and
`CreateFakeModuleObject` in [ModuleCmdletBase.cs][modulebase], lines 1462-1475, which drops the maximum
version. PSResourceGet's own tests cover two of these cases: a needed version is refused, and an older one
that isn't needed is removed.

**How can the command tell whether a module is installed for you or for all users?** Ask for each scope
separately, with `-Scope CurrentUser` and then `-Scope AllUsers`. PowerShell then looks only in that
scope's folder, so the scope asked for is the answer. The all-users rules hold.

- Without `-Scope`, only your own modules are returned, not both. Updating and removing also default to
  your own, so the scope is always passed.
- The reported location (`InstalledLocation`) isn't used. It is text saved when the module was installed,
  and is never corrected if the folder moves.
- Your folder is looked up each time. If it has moved and the modules weren't moved with it, they aren't
  listed at all, rather than listed under the wrong scope.

Evidence: `GetPathsFromEnvVarAndScope` and `GetStandardPlatformPaths` in [Utils.cs][utils], lines 1134-1157
and 1274-1305; `Scope` in [GetInstalledPSResource.cs][getinstalled], line 57; and `CreateMetadataXMLFile` in
[InstallHelper.cs][install], lines 1602-1626. Microsoft's help page gives no default for `-Scope`, and its
example says all modules on the machine are returned. The source shows otherwise.

[uninstall]: https://github.com/PowerShell/PSResourceGet/blob/v1.3.1/src/code/UninstallPSResource.cs#L394-L498
[modulebase]: https://github.com/PowerShell/PowerShell/blob/v7.7.1/src/System.Management.Automation/engine/Modules/ModuleCmdletBase.cs#L1462-L1475
[utils]: https://github.com/PowerShell/PSResourceGet/blob/v1.3.1/src/code/Utils.cs#L1134-L1305
[getinstalled]: https://github.com/PowerShell/PSResourceGet/blob/v1.3.1/src/code/GetInstalledPSResource.cs#L57
[install]: https://github.com/PowerShell/PSResourceGet/blob/v1.3.1/src/code/InstallHelper.cs#L1602-L1626

## Documentation

`docs/guide/pickers-and-helpers.md` gets a short section, `docs/guide/safety.md` lists what the command changes
and contacts, and `CHANGELOG.md` gets an entry. The reference page
and core bundle are regenerated. T-89 is deleted from `TODO.md` in the commit that finishes it.
