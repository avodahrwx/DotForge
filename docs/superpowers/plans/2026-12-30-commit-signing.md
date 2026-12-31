# Commit signing, OpenSSH and sshd: the plan

**Goal:** you name the tool that signs your commits, and `Install-DFTool` sets git up for it. DotForge can also install OpenSSH and its server.

**Design:** [commit signing](../specs/2026-12-30-commit-signing-design.md), with every decision (S1 to S14). The words are in the
[glossary](../../glossary.md).

**Status:** tasks 1 to 7 are built, 2026-12-30. Task 9 was added on 2026-12-30.
Still open: a real gitsign sign-in, and task 8, which waits until you're back at the PC.

All of it goes into one release (S9). The tasks are still small, and each is checked before the next one starts. Your own git settings and SSH
server aren't touched until task 8, and then only by you.

## Task 1: check what the design depends on

In a virtual machine with Windows 11, because the Sandbox can't install Windows' optional features.

- [x] Make the virtual machine and save its fresh state, so that every test starts from the same point
- [x] Install, list and remove Windows' client and server with DISM. Note the services, the firewall rule and what stays behind
- [x] What DISM says without admin rights, without internet, and when a restart is needed
- [x] The preview with its client-only option: does an update keep it that way?
- [x] The preview's server when its client is already there
- [x] scoop's `openssh`, and gitsign from winget and scoop
- [x] Which settings file git writes to when there are two, and whether the old values come back in the right one

If a check goes against the design, the spec changes first.

## Task 2: the `windows` source (S11)

- [x] A record for Windows' optional features as a package manager: install, remove and list, with admin rights
- [x] No update command: Windows Update does that. DotForge says so
- [x] A failed install names the reason and backs out
- [x] Try it in the virtual machine: a list, then `-WhatIf`, then an install and a removal

## Task 3: `openssh` and `sshd` (S10, S12, S13)

- [x] `openssh`: the client, from Windows first, then the preview with its client-only option
- [x] A way for a record to give one package an extra install option, which the preview needs
- [x] `sshd`: the server. The plan says that your PC will accept connections, and from which networks. It starts now and with Windows
- [x] A server that was already there isn't changed, and isn't removed with the tool
- [x] One OpenSSH at a time
- [x] Try each source on its own fresh machine

## Task 4: the `commit-signing` role (S1 to S6)

- [x] The role, which only `Defaults` can fill. A tool that is named but missing isn't replaced by another
- [x] The `SigningKey` setting, checked for the right kind of key. The private key is never opened
- [x] Git's kind, key and program are written together, with the old values recorded first. If one fails, all go back
- [x] Naming another tool, or none, puts the old values back where git still has DotForge's
- [x] gnupg joins the role. A PC that doesn't use the role sees no change
- [x] A note when signing every commit is off (S3), and one about the key agent for `openssh` (S5)

## Task 5: gitsign

- [x] The record, from the sources that passed task 1, with a note that GitHub shows its commits as unverified
- [x] It joins the role, and needs no key
- [ ] You sign in once for a real commit in a throwaway repository

## Task 6: noticing a change (S7)

- [x] A new shell compares the tool and key in your config with the record, and names the command to run
- [x] Add it to the list of what a load may check, in the setup design (D30) and the guide's safety page
- [x] Measure a load before and after

## Task 7: finish

- [x] Guide: choosing how to sign, moving from GPG to SSH, the list of trusted keys (S8), and running an SSH server
- [x] Changelog, generated files, full suite, and a last run of everything in the virtual machine
- [x] Merge and push, with GitHub's check green

## Task 9: the preview's server (S14)

Done before task 8, and only in the virtual machine.

- [x] By hand: switch from Windows' server, sign in, update while it runs, add the server to the client, remove it
- [x] A package that is used only when you name it. Naming a source that can't be used stops, with the reason
- [x] Two tools from one package: installed once, updated once, and never removed while you use the other
- [x] `sshd` from the preview, through DotForge itself
- [x] Guide, changelog and full suite
- [ ] Merge and push, with GitHub's check green

## Task 8: try it on your PC

Waits until you're back: it touches the PC you connect to over SSH.


- [ ] With no choice made, nothing changes and GPG keeps signing
- [ ] Make an SSH key and add it to GitHub as a signing key. Both are yours to do. Keep your GPG key there
- [ ] Name `openssh`, look at the plan with `-WhatIf`, then switch
- [ ] A signed commit shows as verified on GitHub, and an older GPG commit still does
- [ ] Switch back to GPG once, to see that the old values return
