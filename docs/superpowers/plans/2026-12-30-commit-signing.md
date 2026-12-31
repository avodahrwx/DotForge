# Commit signing, OpenSSH and sshd: the plan

**Goal:** you name the tool that signs your commits, and `Install-DFTool` sets git up for it. DotForge can also install OpenSSH and its server.

**Design:** [commit signing](../specs/2026-12-30-commit-signing-design.md), with every decision (S1 to S13). The words are in the
[glossary](../../glossary.md).

**Status:** draft, 2026-12-30. Nothing is built.

All of it goes into one release (S9). The tasks are still small, and each is checked before the next one starts. Your own git settings and SSH
server aren't touched until task 8, and then only by you.

## Task 1: check what the design depends on

In a virtual machine with Windows 11, because the Sandbox can't install Windows' optional features.

- [ ] Make the virtual machine and save its fresh state, so that every test starts from the same point
- [ ] Install, list and remove Windows' client and server with DISM. Note the services, the firewall rule and what stays behind
- [ ] What DISM says without admin rights, without internet, and when a restart is needed
- [ ] The preview with its client-only option: does an update keep it that way?
- [ ] The preview's server when its client is already there
- [ ] scoop's `openssh`, and gitsign from winget and scoop
- [ ] Which settings file git writes to when there are two, and whether the old values come back in the right one

If a check goes against the design, the spec changes first.

## Task 2: the `windows` source (S11)

- [ ] A record for Windows' optional features as a package manager: install, remove and list, with admin rights
- [ ] No update command: Windows Update does that. DotForge says so
- [ ] A failed install names the reason and backs out
- [ ] Try it in the virtual machine: a list, then `-WhatIf`, then an install and a removal

## Task 3: `openssh` and `sshd` (S10, S12, S13)

- [ ] `openssh`: the client, from Windows first, then the preview with its client-only option
- [ ] A way for a record to give one package an extra install option, which the preview needs
- [ ] `sshd`: the server. The plan says that your PC will accept connections, and from which networks. It starts now and with Windows
- [ ] A server that was already there isn't changed, and isn't removed with the tool
- [ ] One OpenSSH at a time
- [ ] Try each source on its own fresh machine

## Task 4: the `commit-signing` role (S1 to S6)

- [ ] The role, which only `Defaults` can fill. A tool that is named but missing isn't replaced by another
- [ ] The `SigningKey` setting, checked for the right kind of key. The private key is never opened
- [ ] Git's kind, key and program are written together, with the old values recorded first. If one fails, all go back
- [ ] Naming another tool, or none, puts the old values back where git still has DotForge's
- [ ] gnupg joins the role. A PC that doesn't use the role sees no change
- [ ] A note when signing every commit is off (S3), and one about the key agent for `openssh` (S5)

## Task 5: gitsign

- [ ] The record, from the sources that passed task 1, with a note that GitHub shows its commits as unverified
- [ ] It joins the role, and needs no key
- [ ] You sign in once for a real commit in a throwaway repository

## Task 6: noticing a change (S7)

- [ ] A new shell compares the tool and key in your config with the record, and names the command to run
- [ ] Add it to the list of what a load may check, in the setup design (D30) and the guide's safety page
- [ ] Measure a load before and after

## Task 7: finish

- [ ] Guide: choosing how to sign, moving from GPG to SSH, the list of trusted keys (S8), and running an SSH server
- [ ] Changelog, generated files, full suite, and a last run of everything in the virtual machine
- [ ] Merge and push, with GitHub's check green

## Task 8: try it on your PC

- [ ] With no choice made, nothing changes and GPG keeps signing
- [ ] Make an SSH key and add it to GitHub as a signing key. Both are yours to do. Keep your GPG key there
- [ ] Name `openssh`, look at the plan with `-WhatIf`, then switch
- [ ] A signed commit shows as verified on GitHub, and an older GPG commit still does
- [ ] Switch back to GPG once, to see that the old values return
