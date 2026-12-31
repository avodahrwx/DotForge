---
status: approved
---

# Commit signing: choose what signs your commits

The words are in the [glossary](../../glossary.md). Follows the [gnupg plan](../plans/2026-12-30-gnupg.md), which left the kind of
signature to this design.

## In short

- You name the signing tool in your config: `gnupg`, `openssh` or `gitsign`. DotForge never chooses one.
- `Install-DFTool` then changes git's settings together, so signing never ends up half switched.
- If you name none, nothing happens. **Your PC keeps signing with GPG exactly as now.**
- DotForge never makes, moves, copies or opens a private key.
- DotForge can also install OpenSSH: Windows' own or Microsoft's newer preview. The SSH server is a tool of its own, `sshd`, so signing never
  brings it along.

## What was checked

On 2026-12-30, in Windows Sandbox with throwaway keys, using git 2.56.1. On your PC, settings were only read.

- **All kinds of signature share one key setting,** `user.signingkey`. With the kind changed to SSH and a GPG key id left there, every signed
  commit fails. So the kind and the key must change together.
- **Old signatures stay valid after a switch.** Git recognizes each commit's kind, whichever one you use now, in both directions.
- **Git brings its own `ssh-keygen`,** and it signs with a key file without any other setting.
- **Only Microsoft's OpenSSH can use a key held by Windows' key agent** (the service that remembers unlocked keys). Git's own copy can't
  reach it. A key in the agent still worked after the agent restarted.
- **A key with a passphrase needs a person or the agent.** Without either, git's program fails and Microsoft's waits.
- **Git can't check SSH signatures until it has a list of trusted keys.** Making them works without it.
- **gitsign** installs from winget and scoop. A commit with it didn't finish by itself in 20 seconds, probably because it waits for you to
  sign in. Its own [documentation](https://github.com/sigstore/gitsign) says GitHub shows its commits as unverified, and that signing every commit
  makes committing depend on the internet.

**Installing OpenSSH,** also in the Sandbox:

- **Microsoft's preview** (winget `Microsoft.OpenSSH.Preview`, 10.4), installed the usual way, also installs and starts an SSH server. It accepts
  connections on port 22 and adds a firewall rule for private networks. It turns the key agent on too.
- **It has a client-only option,** which winget can pass along. Then there is no server, no open port and no firewall rule.
- **Removing it** takes the programs, services and firewall rule away. The server's keys and settings stay in `C:\ProgramData\ssh`.
- **Windows' own OpenSSH** is two optional features, client and server, installed with DISM as administrator.
  [Microsoft says](https://learn.microsoft.com/windows-server/administration/openssh/openssh_install_firstuse) the server adds a firewall rule that is on.
  The Sandbox can't install them (DISM error 12006), so this needs a real PC.

**On your PC** (only looked at): Windows' client and server are both installed. The server is running, and its firewall rule covers every network,
public ones too. The key agent is turned off. Windows' OpenSSH (9.5) signed a throwaway commit correctly, with settings kept apart from yours.

**Not checked:** a finished gitsign commit, which needs an account. Installing the preview beside Windows' own was checked later, see below.

## Decisions

| # | Decision | Status | Choice |
|---|---|---|---|
| [S10](#s10-what-installing-the-server-opens) | What installing the server opens | Selected (2026-12-30) | Start it, and say so in the plan |
| [S1](#s1-git-already-signs-another-way) | Git already signs another way | Selected (2026-12-30) | Switch it, because you asked, and remember the old values |
| [S2](#s2-who-names-the-key) | Who names the key | Selected (2026-12-30) | You do, in your DotForge config |
| [S3](#s3-signing-every-commit) | Signing every commit | Selected (2026-12-30) | DotForge leaves that setting alone |
| [S4](#s4-who-picks-the-tool) | Who picks the tool | Selected (2026-12-30) | Only you, in `Defaults` |
| [S5](#s5-which-ssh-program-git-uses) | Which SSH program git uses | Agreed (2026-12-30) | Microsoft's if it's there, else git's own |
| [S6](#s6-changing-your-mind) | Changing your mind | Agreed (2026-12-30) | Put the old values back |
| [S7](#s7-noticing-that-the-config-changed) | Noticing that the config changed | Agreed (2026-12-30) | Compare two names when a shell opens |
| [S8](#s8-the-list-of-trusted-keys) | The list of trusted keys | Agreed (2026-12-30) | Explain it in the guide |
| [S9](#s9-order-of-work) | Order of work | Selected (2026-12-30) | All together |
| [S11](#s11-where-openssh-comes-from) | Where OpenSSH comes from | Sources selected (2026-12-30), order proposed | Windows' own first, the preview when you ask for it |
| [S12](#s12-the-server-is-its-own-tool) | The server is its own tool | Proposed | `openssh` is the client, `sshd` the server |
| [S13](#s13-one-openssh-at-a-time) | Windows' own and the preview together | Proposed | One at a time |
| [S14](#s14-the-previews-server) | The preview's server | Selected (2026-12-30), details proposed | Offered, only when you name it |

### S10. What installing the server opens

A server lets other computers sign in to yours, with your Windows password unless its settings say otherwise.

| Option | Pros | Cons |
|---|---|---|
| **A. `Install-DFTool sshd` starts the server, now and with Windows. The plan says that your PC will accept connections, and from which networks** (selected) | One command gives a working server. You know what it opens before you say yes | Password sign-in is open to every network the firewall rule covers |
| B. As A, but only for private networks | Not reachable on public Wi-Fi | Changes a rule that Windows made. Every fresh install differs from what Microsoft's guide says |
| C. Install it, but don't start it | Nothing opens by itself | Not usable until you start it yourself |

**Why A:** you only get it by naming `sshd`. DotForge leaves the server's settings file and the firewall rule as the installer made them. A server you already
have, like yours, isn't touched.

### S1. Git already signs another way

DotForge's rule is that a git setting you already have is yours and stays. Yours names a GPG key, so with that rule `openssh` could never be set up on your PC.

| Option | Pros | Cons |
|---|---|---|
| **A. Naming a tool is your permission to switch. The plan shows each old and new value, and the old ones are recorded** (selected) | One command. The settings change together. It can be put back | An exception to the rule. Your git settings file changes, also if your dotfiles manage it |
| B. Stop, and show the commands to run | Your settings are changed only by you | More steps. Signing fails if you stop halfway |

**Why A:** you name the tool on purpose, and you see the change before it's made. The exception covers only this role.

### S2. Who names the key

| Option | Pros | Cons |
|---|---|---|
| **A. A new setting in your DotForge config, `SigningKey`:** a GPG key id, or the path of a public SSH key (selected) | Tool and key are in one place and change together. No question | One more setting. The key is named in DotForge's config and in git's |
| B. You set git's `user.signingkey` yourself | No new setting | Your current signing breaks between that moment and `Install-DFTool` |
| C. DotForge looks in `~\.ssh` for a key | Nothing to fill in | A guess about which key signs your work. Unclear with several keys |

**Why A:** it's the only one that is never half switched and never guesses. The setting holds no secret. If the key is missing or is the wrong kind for the
tool, setup fails, says so and changes nothing. If you leave `SigningKey` out, a key already in git is kept when it fits the tool. gitsign needs none.

### S3. Signing every commit

Git signs every commit only when `commit.gpgsign` is on. Yours is.

| Option | Pros | Cons |
|---|---|---|
| **A. DotForge leaves it alone, and says so when it's off** (selected) | Whether to sign stays your choice. gitsign never makes all your commits need the internet by surprise | On a fresh PC you turn it on yourself, once |
| B. Turn it on when you name a tool | Signing works at once | Every commit in every repository then needs the key, also ones made by scripts |

**Why A:** choosing how to sign isn't the same as choosing to sign everything.

### S4. Who picks the tool

| Option | Pros | Cons |
|---|---|---|
| **A. Only `Defaults`** (selected) | Your signing key never changes because you installed a tool | One line to write |
| B. The usual rule: the highest priority wins | Nothing to write | Installing `openssh` could change who your commits are signed by |

**Why A:** it decides which key speaks for you. A record can already say "only when named", so this needs no new rule. If the tool you
named isn't installed, no other takes its place.

### S5. Which SSH program git uses

| Option | Pros | Cons |
|---|---|---|
| **A. Microsoft's when it's on the PC, else git's own** (agreed) | Works with a key file and with Windows' key agent, so you can enter a passphrase once | A path in your git settings. It's corrected if the program moves, as for gnupg |
| B. Always git's own | Nothing to set | No key agent: a passphrase at every commit, and no signing from a session that can't ask |

**Why A:** the key agent is what makes a key with a passphrase practical. DotForge doesn't turn the agent on: that needs admin rights, so a
note says how. This also decides what an `openssh` record is: Windows' copy counts as installed.

### S6. Changing your mind

| Option | Pros | Cons |
|---|---|---|
| **A. When you name another tool or none, put the old values back first, where git still has DotForge's** (agreed) | You end where you began. A value you changed since stays yours | DotForge has to keep the old values in its record |
| B. Leave the settings as they are | Less to build | Signing breaks once the tool is removed |

**Why A:** it's how DotForge treats everything else it wrote. It happens in `Install-DFTool`, `Sync-DFTool` or `Remove-DFTool`, and the plan shows it.

### S7. Noticing that the config changed

Git's settings are written only by setup, but `Defaults` can change at any time.

| Option | Pros | Cons |
|---|---|---|
| **A. When a shell opens, compare the tool and key in your config with those in the record. If they differ, one line names the command to run** (agreed) | You're told. Git isn't started and no file is read that isn't read already | One more exception to "a load checks nothing" ([D30](2026-12-24-tool-setup-design.md#d30-what-a-load-may-check)) |
| B. Say nothing | Nothing to check | You change the config, nothing happens, and nothing says why |

**Why A:** it's two comparisons of text already in memory.

### S8. The list of trusted keys

Without it, `git log --show-signature` can't check your own SSH commits. GitHub doesn't need it.

| Option | Pros | Cons |
|---|---|---|
| **A. The guide shows how to make it** (agreed) | You decide whom you trust | Checking on your own PC doesn't work until you do it |
| B. DotForge makes one with your own key and email | Your own commits check out at once | One more file and setting to look after. It says "trusted" on your behalf |

**Why A:** signing works without it. B can be added later without changing anything else.

### S9. Order of work

| Option | Pros | Cons |
|---|---|---|
| A. gnupg and openssh first, then gitsign as its own piece | The part GitHub verifies comes first | The role has two tools for a while |
| **B. All of it together** (selected) | Finished in one go | More to try at once. gitsign needs someone to sign in for each real test |

**Why B:** you chose it. The plan still has small tasks, each checked before the next. Sequoia comes later, as agreed.

### S11. Where OpenSSH comes from

| Option | Pros | Cons |
|---|---|---|
| **A. Two sources. Windows' own first, and the preview when you name winget** (sources: selected; order: proposed) | The default is the finished version, and Windows Update looks after it. The newer one is one option away | Needs a new source in DotForge, `windows`, for optional features. Both need admin rights |
| B. The preview first | Newer | Microsoft calls it a preview |

**Why A:** the finished version is the safer default. It comes before winget even if your `InstallOrder` starts with winget, because the tool's own
preference counts first. The new source is a tool record like the other package managers, so other optional features can use it later. scoop
has an `openssh` too. It gets the usual check of every source before it's listed.

### S12. The server is its own tool

| Option | Pros | Cons |
|---|---|---|
| **A. `openssh` for the client, `sshd` for the server** (proposed) | Signing commits never opens your PC to the network | Two names to know |
| B. One tool with both | One name | Everyone who signs with SSH gets a server |

**Why A:** the client and server do different jobs, and Windows splits them the same way. For the preview, `openssh` uses its client-only option.

### S13. One OpenSSH at a time

Both use the same service names, `sshd` and `ssh-agent`, and the same port.

| Option | Pros | Cons |
|---|---|---|
| **A. Whichever is there counts as installed. To switch, remove it, then install the other** (proposed) | Never two servers fighting over one name and port | Two steps to switch. Remote connections drop meanwhile |
| B. Install the preview beside Windows' own | One step | Not tried. Which one runs isn't clear |

**Why A:** it keeps the PC in a known state.

### S14. The preview's server

The preview is one package with a client and a server. Windows' server is version 9.5, the preview's 10.4.

| Option | Pros | Cons |
|---|---|---|
| **A. Offer it, only when you name it** (selected) | Blocks an address after repeated wrong sign-ins, has newer encryption, and years of fixes. Ready for the day it becomes the full release | Microsoft calls it "non-production ready". Windows Update doesn't update it. DotForge has to know that two tools share a package |
| B. Windows' server only | Nothing to add. Microsoft recommends it for most users | The older one stays the only choice |

**Why A:** you want DotForge to be ready when the preview becomes a full release.

How it works (proposed):

- `Install-DFTool sshd -Via winget` installs the server and the client, once. Without `-Via` or `InstallVia`, DotForge never takes the preview.
- If the preview's client is there already, you remove it first and then install both. Adding the server to it works too, but a failed setup would
  then uninstall the client you were using.
- Removing one of the two is refused while you use the other. Naming both removes them together.
- Naming a source that can't be used on this PC stops with the reason. It used to take the next source. If the tool is there already, `-Via` does
  nothing, and DotForge now says so.

## What you would do

To switch to SSH, you add `openssh` to `Tools`, name it under `Defaults` for `commit-signing`, and give the path of your public key in `SigningKey`. Then
you run `Install-DFTool openssh`. The plan lists the git settings with their old and new values. You add the public key to GitHub yourself, as a
signing key, and keep your GPG key there so that your older commits stay verified.

Your key agent is turned off. If your SSH key has a passphrase, turning the agent on saves typing it at each commit. It also means anything running
as you can sign without asking.

A repository with its own signing settings keeps them: git puts those first.

## What setup does

1. Check that the key exists and is the right kind. No private key is opened, and nothing is signed as a test.
2. Record the old values.
3. Write the kind of signature, the key and, where needed, the program, together.
4. Ask git which values it now uses. If one differs, back out.

## What was checked

In a virtual machine with a fresh Windows 11 (build 26300), 2026-12-30. Each source ran through DotForge itself.

| What | Result |
|---|---|
| Windows' client | Comes with Windows 11. Signing with a real key works, and git calls the signature good |
| Windows' client and server through DISM | About nine minutes each to add, three seconds to remove. The server gets a firewall rule for private networks |
| Removing a server that runs | Windows leaves it running, with its port open, until a restart. So DotForge stops it first; then it's gone at once |
| What the server leaves behind | Its settings and keys in `C:\ProgramData\ssh` |
| No internet | DISM gives only a code. DotForge says that Windows Update can't be reached, and nothing is left behind |
| The preview, client only | An update keeps it that way, so it can be a source for `openssh` |
| The preview beside Windows' client | It takes over the key agent, and removing it deletes the agent of Windows' client too. This settles S13 |
| The preview's server | Can be added later, but only removed together with the client |
| From Windows' server to the preview's | Settings, server keys and allowed keys stay. The same key signs in before and after |
| Updating the preview while its server runs | Eight seconds, no restart. The server runs again afterwards, with the same settings |
| Wrong sign-ins, one after another | The preview refused 8 of 12 before they could try, without any setting |
| Removing the preview while its server runs | Gone at once, with its port and firewall rule |
| scoop's `openssh` | Not listed. It also puts `sshd.exe` on `PATH` without its service, and its own notes advise Windows' copy |
| gitsign from winget and scoop | Both work up to the sign-in in the browser. A GPG key left in git doesn't matter |
| Two git settings files | The new values go to the file git writes to. Both files are exactly as before after switching back |

**Not checked:** a finished gitsign commit, which needs an account, and the administrator prompt, because the machine's session had those rights already.

## What was built differently

- Windows' server can't be installed while the preview is there, and the preview's client can't while Windows' server is. The plan says which one to remove.
- `Remove-DFTool sshd` uninstalls a server you installed yourself too, because you name it. `Sync-DFTool` doesn't.
- A server program without its service (scoop's) stops the setup, with the reason.
