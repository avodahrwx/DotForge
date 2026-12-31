# Tools to add

Tools DotForge doesn't have yet, in the order they'll be added. What it already has is in `Tools/` (83 records on 2026-12-30),
`data/roles.json` (33 roles) and the [reference](docs/reference.md), so finished tools aren't listed here. T-35 in `TODO.md` points
to this file. A few items here have an ID of their own: name it in the commit that finishes them, as for `TODO.md`.

Order agreed 2026-12-30: first what you have installed and still set up by hand.

## Two kinds of tool

- **Full:** install, update and remove; XDG folders; good defaults; theme; aliases, pickers and completions where they help; its role;
  one-time setup notes.
- **Simple:** install, update and remove, plus completions if there are any. XDG folders only if the tool keeps files.

## Before writing a record: try every source

People install the same tool in different ways, and the copies don't always behave the same. Before its record is written:

1. List every source: winget, scoop, Chocolatey, the vendor's own download, and copies that come with other programs, as git's GPG does.
2. Try each in Windows Sandbox. Does it use the folder DotForge sets? Does it keep, copy or change your files, or set variables itself?
3. Where they differ, have setup find out by itself: `xdg.folderCheck` asks the program which folder it uses. Ask the user only when nothing else works.
4. Put a source DotForge can't work with in `install.avoid`, with the reason.

A tool written in Rust also lists cargo (`crates`), unless the name on crates.io isn't that tool (T-106 has the older records).

The table of results goes in the tool's plan, as in [gnupg's](docs/superpowers/plans/2026-12-30-gnupg.md), G7.

## Next, in batches

### Now: core tools

What every command line needs (asked for 2026-12-30), before the batches below. Plan: [core tools](docs/superpowers/plans/2026-12-30-core-tools.md).
Built, not yet tried on the user's PC: 7zip, ouch, git, PowerShell, coreutils (Microsoft's and uutils'), findutils,
sd, sed, yq, hexyl, hyperfine, difftastic, diffutils, file, chafa, ffmpeg, imagemagick, poppler, exiftool.

### 1. gnupg (full)

Plan: [gnupg](docs/superpowers/plans/2026-12-30-gnupg.md).

Then, from the same subject (agreed 2026-12-30):

- **Built, not yet tried on the user's PC:** a **commit-signing** role. Git's `gpg.format` picks the kind of signature, and each kind has its own program setting, so gnupg's `gpg.program` doesn't
  have to change. **DotForge never picks the winner by itself:** it decides which key signs your commits, so only `Defaults` does.
  With it: OpenSSH from Windows (DISM) and from winget, and `sshd`. Spec: [commit signing](docs/superpowers/specs/2026-12-30-commit-signing-design.md).
  - OpenSSH (`ssh`): comes with Windows and git. GitHub can verify it.
  - gitsign (`x509`): no keys to look after, but GitHub shows its commits as unverified.
  - Later: Sequoia Chameleon, which replaces `gpg` itself. Not complete yet, and on Windows signing still needs GnuPG.

### 2. yazi (full), with vifm: a file-manager role

- They join `directory-jump` through `Invoke-DFCdFileCommand`, as broot does. broot may join `file-manager` too.
- yazi's `YAZI_FILE_ONE` (the `file.exe` it uses for MIME detection on Windows, shipped with Git under `usr\bin`) must also go in
  `desktop`, so yazi started outside pwsh works. Its value is found at load (scoop Git or Program Files Git), and `desktop` today takes only
  static `xdg.vars`/`env` values (`Get-DFDesktopEnvExpected`, `Shared/DFDesktopEnv.ps1`). So the spec needs a declarative way for a record to
  give a found value.
- Later members: superfile, lf.

### 3. Editors (full)

- neovim, Zed, VS Code, edit, vim. nano has a record but isn't in the `editor` role; micro is its only member.
- The role sets `EDITOR` and `VISUAL`. Some editors need an argument to wait (`zed --wait`, `code --wait`).

### 4. Data tools: a json role

- fx, jid, jc, dasel, xidel; jq and yq have records and join them.

### 5. Small ones (mostly simple)

- **diff role:** livediff, winmerge, meld, kdiff3.
- **Terminal multiplexers:** zellij, psmux (it also installs `tmux`).

### 6. AI tools

- **Antigravity CLI** (`agy`): install with Google's own installer, `irm https://antigravity.google/cli/install.ps1 | iex` (the user's
  choice, 2026-12-28), into `%LOCALAPPDATA%\agy\bin`; `agy install` sets up the PATH. Also winget `Google.AntigravityCLI`. Its data is in
  `~\.gemini\antigravity-cli`. Once the record is released, delete its line in the dotfiles' `packages.yaml`.
- Codex, OpenCode, Pi. Later: Oh-my-pi, Hermes, Herdr.

### 7. Linters and formatters (simple)

- **biome** (JavaScript/TypeScript, JSON, CSS): `irm https://biomejs.dev/install.ps1 | iex` installs to `%LOCALAPPDATA%\Biome\bin` and adds
  it to the user PATH; also in winget (`BiomeJS.Biome`) and scoop (`biome`).
- **rumdl** (Markdown): winget `rvben.rumdl`.
- **ruff** (Python): uv. **shellcheck, shfmt** (shell scripts): scoop.
- **qmllint, qmlformat** (QML): `uv tool install pyside6-essentials`, which names them `pyside6-qmllint` and `pyside6-qmlformat`. aqtinstall
  is the alternative, but it only downloads Qt, so it needs a second step.
- **csharpier, roslynator** (C#): `dotnet tool install -g csharpier` and `-g roslynator.dotnet.cli`, whose rules are a separate NuGet package
  (`Roslynator.Analyzers`). They need `dotnet` as a new source.
- **clang-format, clang-tidy** (C/C++): part of scoop `llvm`.
- **tsc** (TypeScript type checks): `bun add -g typescript`.

## Gaps in tools that are already here

- [ ] **T-41 Catppuccin for lazygit, micro and procs** — no integration yet; each needs its own look at how to point it at a theme.
- [ ] **T-47 More tool configs** — XDG, completions and pickers for `ssh`, `choco`, `winget` (search picker), `dotnet`; document or automate
  `scoop config use_sqlite_cache true`.
- **No role:** bat (as a pager, or a cat role?), lazygit (git-tui, with gitui), chezmoi (dotfiles), bitwarden (secrets), gh, docker.
- **carapace:** its colors don't follow `Theme` (`carapace --style`).
- **psresource:** no picker for installed modules.
- **markdown-viewer:** make it a single role once something uses the winner.

## Still in the user's profile

What the user's own PowerShell profile does because DotForge can't, or doesn't here yet (checked line by line 2026-12-31). When one is
done, remove it here and in the profile.

**DotForge has it; only the switch is left:**

- `GNUPGHOME`, and reading `config.psd1` in the profile: both go after the next release.
- `BUN_INSTALL`, `KOMOREBI_CONFIG_HOME`: bun and komorebi have records. Add them to `Tools`, run `Install-DFTool`, then remove the lines.
- `touch`, `env` and `paste` from coreutils: add `coreutils` to `Tools`, once a version that has it is installed.

**Should be built (already in a batch above or in `TODO.md`):**

- **yazi** (batch 2): `YAZI_CONFIG_HOME`, `YAZI_FILE_ONE`, and `y`, which ends in the folder yazi was in.
- **Editors** (batch 3): `EDITOR` and `VISUAL` as `zed --wait`, and another editor for git (`GIT_EDITOR`), so the role needs a way to
  name one for git.
- **Weekly module updates** (T-48): the profile runs `Update-DFModule -All -Prune -UpdateHelp` on Fridays.
- **ssh** (T-47): `ssh-copy-id`, which Windows' OpenSSH doesn't have. The profile's always sends `id_rsa.pub`; DotForge's should let
  the user pick the key.
- **Chocolatey's completions** (T-47): Chocolatey adds its own module to the profile. Load it at the first Tab instead, as uv's.
- **Terminal marks** (T-94): Intelligent Terminal adds its script to the profile.

**Could be built (small, no ID yet):**

- **moor:** a setting for its other options; the profile adds `-no-linenumbers` to `MOOR`.
- **gh:** a `theme` block that sets `GLAMOUR_STYLE`, which gh uses for Markdown.
- **python:** `PYTHONUTF8=1`. Check first which Python versions still need it.
- **Microsoft.WinGet.CommandNotFound** (simple): suggests a package for a command that isn't installed. T-40 has its load time.
- **Public IP:** a command. The startup banner already looks it up.
- **starship:** a transient prompt and a layout that follows the window's width, as in the user's p9cat preset.
- **sfsu** (simple): a faster search for scoop. It has no completions.
- **mosquitto** (simple): its config is in `~/.mosquitto`, not an XDG folder.

**Better left in the profile:** transcripts, `cc` and `oc`, removing the alias `r`, filling in `TERM_PROGRAM`, and the profile's own messages.

## Later

- [ ] **T-67 atuin and mcfly in `history-search`** — history navigators that fill only Ctrl+R; join the `history-search` role from the
  fuzzy-finders batch (`docs/superpowers/specs/2026-10-17-fuzzy-finders-design.md`) with their own init (`atuin init powershell`,
  `mcfly init powershell`), binding only Ctrl+R.
- **url-fetch:** httpie, aria2, xh, curlie
- **Network:** dig (scoop `bind`), doggo, nmap, rustscan, bandwhich, iperf3, psnet, ssh
- **Search and text:** grep
- **Files and media:** exiftool, pandoc, mpv, yt-dlp, ffmpeg, imagemagick
- **Help:** cheat.sh (`cht`), navi
- **Development:** cmake, ctags, duckdb, gitleaks, watchexec, tokei, scc
- **Windows:** sysinternals, nircmd, sfsu, Windows' own sudo
- **Library managers:** luarocks, gem, conan, cpanm
- **Terminals:** Windows Terminal (T-74), Intelligent Terminal, WezTerm, Alacritty

## Not planned

Not on the user's PC, or covered by another tool. Any of them can come back when someone asks.

- **No native Windows version:** iptables, ip, yay, lsix, locate, mlocate, free, uptime, pkill, lsof, tcpdump, ncdu (gdu is its port), htop
  (pstop installs an htop link), top, nix, devenv.sh
- **Another tool does it:** z (zoxide), gojq and jaq (jq), jless (fx), nvm, volta and asdf (fnm, mise), winfetch and neofetch (fastfetch),
  ranger and midnight commander (yazi), the original tldr client (tealdeer, tlrc), xxd and hexdump (hexyl)
- **Not asked for so far:** yadm, stow, pass, 1Password CLI, frogmouth, nap, qmd, Warp, Tabby, PowerShellGet, make, thefuck, jdupes, detox,
  rip, mkcd, dc3dd, dcfldd, foremost, nc, ngrep, netstat, scp, rsync, idna, pseverything, tar, zip, unzip, carton, zbar, cowsay, fortune, lolcat
- **Another project's job:** yasb
- **Fonts:** winget's `DEVCOM.*NerdFont` and choco's packages install for the whole machine with admin rights. `+fonts` covers fonts.

## Tool Collections (Don't change unless explicitly agreed upon)

Collections of tools that can be installed, managed, uninstalled together as a group. These are just a few random brainstormed groups currently. Still TODO.

- Core
- Required
- Recommended
- File Tools
- Dev Tools
- Javascript Dev
- Python Dev
- Admin/Management Tools
- Network Tools

### Groups that exist today (`data/groups.json`, used as `+name` in `Tools`)

| Group            | Tools                                                                                           |
| ---------------- | ----------------------------------------------------------------------------------------------- |
| core             | psreadline, PSFzf, fzf, eza, bat, fd, ripgrep, zoxide, carapace, less, fastfetch, smartmontools |
| fuzzy            | fzf, skim, television, peco, gum                                                                |
| prompt           | starship                                                                                        |
| git              | delta, gh, lazygit                                                                              |
| dev-tools        | jq, micro, mise, chezmoi                                                                        |
| javascript-dev   | fnm, node, npm                                                                                  |
| python-dev       | uv, python, pip, pipx                                                                           |
| rust-dev         | rustup, cargo                                                                                   |
| admin-tools      | gsudo, procs, fastfetch, curl, wget                                                             |
| markdown         | glow                                                                                            |
| fonts            | NerdFonts, GoogleFonts, fontget, gfcli                                                          |
| package-managers | scoop, winget                                                                                   |

Not yet a group: Required, Recommended, File Tools, Network Tools.
