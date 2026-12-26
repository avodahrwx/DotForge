# 02: List modules and their updates

> **Closed 2026-12-26: done.** Kept as a record; the [spec](../../specs/2026-12-25-update-modules-design.md) says what was built.

**Blocked by:** 01, for how to tell the two scopes apart.
**Read first:** the [spec](../../specs/2026-12-25-update-modules-design.md), "Which modules" and "The table";
the [glossary](../../../glossary.md).

**Delivers:** `Update-DFModule` with no options. It shows every module you installed from a gallery, with
its scope, installed version and update, and changes nothing.

**Done when**

- Your modules show a newer version, "up to date" or "unknown".
- DotForge-managed modules show "managed by DotForge" and point to `Update-DFTool`.
- A module installed in both scopes has two rows.
- Installed scripts aren't listed.
- The tests for these pass, and so does the full test run.

**Must not break**

- The list of DotForge-managed modules comes from the tool records, never from names in the code.
- Tests use fake modules, and fail if a real gallery lookup is reached.
- Reading modules and looking up versions each sit behind a small function that tests can replace. Later
  tickets reuse them.

**Watch for**

- Ask PowerShell for each scope separately. Without a scope it returns only your own modules. The spec's
  "Checked before building on it" explains why the reported location can't be used.
- Versions come back in text order, so 1.9 lands before 1.10. Sort them properly, previews included.
- DotForge's existing function that reads installed modules covers only your own.
- An unreachable gallery, or one that doesn't list a module, must give "unknown", never "up to date".
- A preview version that is newer than the latest stable release counts as up to date.
- PSReadLine counts as yours if you installed a copy.
- The old PowerShellGet beta on this PC can hide the right commands.
