# 03: Update modules

> **Closed 2026-12-26: done.** Kept as a record; the [spec](../../specs/2026-12-25-update-modules-design.md) says what was built.

**Blocked by:** 02.
**Read first:** the [spec](../../specs/2026-12-25-update-modules-design.md), "Usage", "Updating",
"Dependencies" and "Output"; the [glossary](../../../glossary.md).

**Delivers:** `-All` and `-Name`, with one result per module: Updated, UpToDate, Failed or Skipped, and why.

**Done when**

- `-All` updates every one of your modules that has an update. Unknown modules are Skipped, with the reason.
- `-Name` updates only those named. An unknown name gives a warning and the rest continue.
- All-users modules are skipped with the reason, unless the shell has administrator rights.
- A closing line says to open a new shell, only if something was updated.
- The tests for these pass, and so does the full test run.

**Must not break**

- A DotForge-managed module is never passed to an update, even when named.
- `-WhatIf` changes nothing.
- Updates run through `Invoke-DFManagerCommand`, always with the scope and the exact version named, and from
  the gallery the module was installed from.
- The user's saved gallery trust setting doesn't change.
- Tests never reach a real update.

**Watch for**

- PowerShell switches to previews by itself if one is installed. Naming the exact version is meant to
  prevent that; test that it is always passed.
- PowerShell may reinstall a dependency at the same version. That is not a change to report.
- An update that reports success but installs nothing newer is Failed.
- `-WhatIf` doesn't exist on the command yet. Add it here, and remove the note in the code that says it isn't
  needed.
- One failure among several leaves the others Updated.
- A dependency update that changes a DotForge-managed module must be named in the result.
- An all-users module must not be "updated" by installing a second copy for the current user.
