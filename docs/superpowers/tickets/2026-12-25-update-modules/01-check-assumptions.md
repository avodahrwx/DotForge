# 01: Check two PowerShell behaviors

> **Closed 2026-12-26: done.** Kept as a record; the [spec](../../specs/2026-12-25-update-modules-design.md) says what was built.

**Blocked by:** nothing.
**Read first:** the [spec](../../specs/2026-12-25-update-modules-design.md), "To check before building on it".

**Delivers:** answers to both questions, written into the spec in place of that section, each with its
evidence:

1. When a module needs another one, does PowerShell refuse to remove only the version in use, or every
   version?
2. How can the command tell reliably whether a module is installed for you or for all users, even if the
   location PowerShell reports is out of date?

**Done when:** the spec states both answers, and its pruning and all-users rules still hold. If an answer
breaks a rule, stop and report it; don't redesign.

**Must not break**

- Nothing installed on this PC is changed, updated or removed.
- Read PSResourceGet's documentation and source for the installed version first. If they don't settle it,
  describe the experiment needed and ask the user before running it. A test install could land in the real
  module folder.

**Watch for:** source code that differs from the installed version, and behavior that depends on how the
module was installed.
