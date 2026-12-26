# 04: Prune old versions

> **Closed 2026-12-26: done.** Kept as a record; the [spec](../../specs/2026-12-25-update-modules-design.md) says what was built.

**Blocked by:** 01, for how PowerShell protects needed versions, and 03.
**Read first:** the [spec](../../specs/2026-12-25-update-modules-design.md), "Pruning" and "Checked before
building on it"; the
[glossary](../../../glossary.md).

**Delivers:** `-Prune`, used with `-All` or `-Name`. It keeps each module's newest version and removes the
rest. Each result lists what was removed, and what was kept and why.

**Done when**

- Old versions are removed after a confirmed update, or when the module was already up to date.
- `-Prune` without `-All` or `-Name` is an error.
- `-WhatIf` lists the versions that would be removed, and removes nothing.
- The tests for these pass, and so does the full test run.

**Must not break**

- This is the only part that deletes anything. If it isn't certain a version is safe to remove, keep it and
  say why.
- The newest version is never removed, and neither is any version of a DotForge-managed module.
- DotForge's own check of what other modules need runs before every removal, and covers both scopes.
  PowerShell's check stays on too.
- Removals run through `Invoke-DFManagerCommand`, one exact version at a time, always with the scope.
- Tests never reach a real removal.

**Watch for**

- Modules that are already up to date are pruned too, not only those just updated.
- An update that ended in an error is Failed even if the new version is there, so nothing is removed.
- With `-WhatIf`, a module that is updated and pruned must preview both. The version it would install isn't
  there yet, so the preview must not claim that today's newest version stays the newest.
- `ForEach-Object Name` obeys `-WhatIf` and returns nothing. Use a script block instead. This caused a bug in 03.
- The table shows only Detail, so it must also say what was removed or kept.
- A module that accepts 1.1 to 1.9, with 1.5 and 2.0 installed: 1.5 must stay.
- "Every installed module" includes modules without a gallery record, such as ones another program installed,
  and DotForge-managed ones. They can need an old version too.
- PowerShell can remove a version and still report an error. Read the installed versions again to see what
  happened.
- A failed or unconfirmed update, or an unknown available version, means nothing is removed for that module.
- A version loaded in this shell is kept.
- When a preview is the newest version, it is the one kept.
- Each scope has its own newest version. Never remove a copy from the other scope.
- Windows may refuse to remove a version in use elsewhere. Report it; the update still counts as Updated.
