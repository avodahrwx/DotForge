# Terminal multiplexers

**Audience:** DotForge users who work over SSH, or want programs to keep running when a window closes.  
**Topic:** psmux, tmux, zellij and herdr, and the `mux` commands that work with all of them.  
**Goal:** start a session, leave it, and come back to it from anywhere.

A multiplexer runs your shell in a session of its own. When you close the window or the SSH connection drops, the session and
its programs keep running, and you can open it again. Restarting the computer ends them. Signing out of Windows ends a session you
started on the desktop, but not one you started over SSH.

## Quick start

Add the ones you want to `Tools` in your config (`'psmux'`, or `'+multiplexers'` for all four), then:

<!-- system -->

```powershell
Install-DFTool psmux
mux
```

1. `mux` opens the session `main`, or creates it.
2. To leave it running, press `Ctrl+B`, then `D`, or just close the window.
3. `mux` opens it again, also from another computer over SSH.

## Commands

| Alias | Command | What it does |
| --- | --- | --- |
| `mux` | `Enter-DFMuxSession` | Opens the session `main`, or creates it. `mux work` does the same for `work`; `mux work -With zellij` uses another multiplexer, this once. |
| `muxl` | `Get-DFMuxSession` | Lists the sessions of all multiplexers you have set up. |
| `fmux` | `Select-DFMuxSession` | Picks one of them in fzf and opens it. |
| `muxk` | `Stop-DFMuxSession` | Ends a session and the programs in it, after asking. |

- `Tab` completes the names of sessions and multiplexers.
- A name can have letters, digits, `-` and `_`, which all four accept.
- Inside psmux or tmux, `mux work` switches to that session. Everywhere else it asks you to leave first, so you don't end up with one
  multiplexer inside another.
- A `Stopped` session (zellij, herdr) has no programs running, but `mux` opens its layout again. `muxk` deletes it.

## Which one?

| | psmux | tmux | zellij | herdr |
| --- | --- | --- | --- | --- |
| Good for | PowerShell | the original, as on Linux | seeing the keys on the screen | several AI coding agents |
| Keys start with | `Ctrl+B` | `Ctrl+B` | `Ctrl+G` | `Ctrl+B` |
| Leave | `Ctrl+B`, `D` | `Ctrl+B`, `D` | `Ctrl+G`, `O`, `D` | `Ctrl+B`, `Q` |
| Split | `Ctrl+B`, then <code>&#124;</code> or `-` | the same | `Ctrl+G`, `P`, then `R` or `D` | `Ctrl+B`, then `V` or `-` |
| Move | `Ctrl+B`, then `H J K L` or an arrow | the same | `Alt` and an arrow | `Ctrl+B`, then `H J K L` |
| New window or tab | `Ctrl+B`, `C` | the same | `Ctrl+G`, `T`, `N` | `Ctrl+B`, `C` |
| Config | `psmux\psmux.conf` | `tmux\tmux.conf` | `zellij\config.kdl` | `herdr\config.toml` |

They work side by side. `mux` uses the first of psmux, zellij, tmux and herdr that you have. To choose:
`Defaults = @{ multiplexer = 'tmux' }`.

## The base config

`Install-DFTool` writes one for each in `$XDG_CONFIG_HOME`, only when you have none. It's yours from then on. All four get
PowerShell 7 in new panes, the mouse, copying to the clipboard and Catppuccin colors. psmux, tmux and zellij also keep 50,000 lines.
To start over with DotForge's, rename your file and run `Install-DFTool <name> -Redo`.

- `Theme`, or `PsmuxTheme`, `TmuxTheme`, `ZellijTheme` and `HerdrTheme`, sets the Catppuccin flavor the config is written with.
- `Set-DFToolTheme tmux catppuccin-latte` (or psmux) also changes sessions that are running now. For zellij and herdr, change the
  theme in the config.
- zellij starts locked, so keys such as `Ctrl+T` stay with your shell. One line in its config changes that.

## Good to know

- **The name `tmux`.** psmux brings a `tmux` of its own. When you add the real tmux, `tmux` starts that one in every shell that
  loads DotForge; psmux keeps `psmux` and `pmux`. In cmd, whichever is first on `PATH` still runs.
- **tmux for Windows** only has preview builds so far. It comes from scoop's `versions` bucket or its own installer. winget's is an
  older one by someone else, which DotForge uses only with `-Via winget`.
- **New panes in tmux** open in the folder where the session started, because tmux on Windows doesn't notice `cd`.
- **Updating and removing** wait until the sessions have ended: `Update-DFTool` and `Remove-DFTool` name the ones still running.
- **A config you have already** stays in use: DotForge links to `~\.psmux.conf`, `~\.psmuxrc` or `~\.tmux.conf` (tmux) instead of
  writing a second one.

[All tools](tools.md) · [Pickers and helpers](pickers-and-helpers.md) · [Configuration](configuration.md)
