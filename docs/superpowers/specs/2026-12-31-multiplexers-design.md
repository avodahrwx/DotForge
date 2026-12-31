# Terminal multiplexers: psmux, tmux, herdr and zellij

**Status:** built, 2026-12-31. Waiting for the user to try it.
**Asked for:** all four in DotForge, side by side if possible, each with a useful base config, plus helpers, aliases, completions,
pickers and themes. The user wants persistent sessions while working over SSH, and wants to try all four.

## What it's for

A multiplexer keeps your programs running when the window closes or the connection drops, and lets you come back to them. With this,
you name the ones you want in `Tools`, and:

- each works on its own, with its own config, and none gets in another's way
- one word, `mux`, brings you back to your session, whichever multiplexer you use
- one picker shows the sessions of all of them

**Not part of this:** starting a multiplexer by itself, plugins, keeping sessions over a restart of Windows, and the programs that only
share herdr's name (herdr-app, herdr-core).

**It would be a failure if** DotForge ended a running session, changed a config the user already has, or made `tmux` mean something the
user didn't expect.

## What was checked (2026-12-31)

In a virtual machine with Windows' own SSH server, all four installed by scoop. Each was started inside an SSH connection, and then the
connection was cut.

| | Version | Programs still running after the cut | New connection sees the session |
| --- | --- | --- | --- |
| psmux | 3.4.0 | yes | yes |
| tmux | preview 2026-12-28 | yes | yes |
| herdr | 0.9.5 | yes | yes |
| zellij | 0.46.2 | yes | yes |

psmux didn't start in the first try, when all four were started at the same moment. It did in the next one, started by itself. The cause isn't known.

Also found:

- **psmux brings its own `tmux.exe`.** With scoop, whichever of the two is installed last gets the name.
- **There is an official tmux for Windows now** ([tmux/tmux-windows](https://github.com/tmux/tmux-windows), since 2026-12-10). It has only
  preview builds so far. winget's `arndawg.tmux-windows` is someone else's older port (3.6a, last changed in March).
- **Config folders:** tmux and herdr follow `XDG_CONFIG_HOME`. zellij needs `ZELLIJ_CONFIG_DIR`. psmux always looks in `~/.config/psmux`,
  unless `PSMUX_CONFIG_FILE` names a file.
- **psmux reads `~/.tmux.conf` too**, if it has no config of its own in the home folder.
- **New panes:** in the virtual machine, tmux and zellij opened `cmd`, and herdr opened Windows PowerShell 5. None of them opened
  PowerShell 7.
- **Completions:** carapace has tmux, herdr and zellij, but not psmux.

## Decisions

| | Decision | Status | Choice |
| --- | --- | --- | --- |
| M1 | Who gets the name `tmux` | selected | The real tmux, when it's there |
| M2 | Which one `mux` uses | selected | psmux, unless `Defaults` names another |
| M3 | Trying it before the user leaves | selected | Yes, if every test passes in time |
| M4 | Which tmux | selected | The official one |
| M5 | A config that's already there | selected | Stays as it is |
| M6 | Prefix key | selected | Each program's own (Ctrl+B) |
| M7 | zellij's keys | selected | Starts locked; Ctrl+G unlocks |
| M8 | Start by itself over SSH | selected | No |
| M9 | Plugins | selected | None |
| M10 | Updating while sessions run | selected | Refuse, and say how to end them |

### M1. Who gets the name `tmux`

| Option | For | Against |
| --- | --- | --- |
| **The real tmux, when it's there** _(selected)_ | A name means the program it belongs to. Follows the rule agreed for coreutils | Changes what `tmux` runs for someone who had only psmux, once they add tmux |
| psmux, always | Nothing changes for psmux users | The real tmux could only be started by its full path |
| Whichever was installed last | No work | It changes with every update |

**Why:** it's the user's own rule: a core tool isn't replaced by another one of the same name. psmux always has `psmux` and `pmux`, and
gives `tmux` too when the real one isn't there.

### M2. Which one `mux` uses

| Option | For | Against |
| --- | --- | --- |
| **psmux first, then zellij, tmux, herdr** _(selected)_ | Made for PowerShell, has regular releases, uses tmux's keys | Not the real tmux |
| tmux first | The one most people know | Only previews so far |
| zellij first | Shows its keys on the screen, easiest to learn | Different keys from the other three |
| No default | No choice made for the user | `mux` wouldn't work until something is set |

**Why:** the reasoning is mine. The order matters only for someone who has several. `Defaults = @{ multiplexer = 'tmux' }` changes it, and
`mux -With zellij` uses another one just once.

### M3. Trying it before the user leaves

| Option | For | Against |
| --- | --- | --- |
| **Install a development build before leaving, if every test passes in time** _(selected)_ | The time away is the best test. All four programs are on the PC already, so only configs and commands are added | A new DotForge just before days of remote work. It also brings the core tools that haven't been tried on the PC |
| Wait until the user is back | Nothing changes on the PC | The programs still work, but without the configs and `mux` |

**Why:** a fault in DotForge can't lock anyone out, because SSH doesn't depend on it. Going back is one command, and it'll be tried in the
virtual machine first. The choice stays open until the build is ready.

### M4. Which tmux

| Option | For | Against |
| --- | --- | --- |
| **The official one** _(selected)_ | Follows tmux closely, tested on Windows, keeps sessions over SSH | Previews only; from scoop's `versions` bucket or its own installer, not winget |
| arndawg's, from winget | In winget | 3.6a, not changed since March |

arndawg's is still used if the user asks for it with `-Via winget`.

### M5. A config that's already there

| Option | For | Against |
| --- | --- | --- |
| **Stays as it is** _(selected)_ | It's the user's | They don't get the new base config |
| Set aside and replaced | Everyone gets the same start | Changes a working setup |

The user's own `psmux.conf` is the exception, on their word (2026-12-31): it was copied from elsewhere and hardly used, so it's removed
with its plugins, and all four start from the same base. DotForge itself never does this.

### M6. Prefix key

| Option | For | Against |
| --- | --- | --- |
| **Each program's own, Ctrl+B** _(selected)_ | Every tutorial works. The same for tmux, psmux and herdr | Farther to reach. In PowerShell's Emacs keys it means "back one character" |
| Ctrl+A | Easier to reach, common in personal configs | "Start of line" in the same Emacs keys, which people use more |

One line in the config changes it, and a comment there says so.

### M7. zellij's keys

| Option | For | Against |
| --- | --- | --- |
| **Starts locked; Ctrl+G unlocks** _(selected)_ | Ctrl+T, Ctrl+N, Ctrl+P and the others stay with the shell. DotForge's file picker is on Ctrl+T | One more key before each command |
| zellij's own | As in its documentation | Takes keys from PowerShell and DotForge |

### M8. Start by itself over SSH

| Option | For | Against |
| --- | --- | --- |
| **No** _(selected)_ | Signing in never depends on a multiplexer. `mux` is one word | One word to type |
| A setting, off by default | Can't be forgotten | A fault there could make signing in fail, at the worst time. Can be added later |

### M9. Plugins

| Option | For | Against |
| --- | --- | --- |
| **None** _(selected)_ | Nothing is downloaded, and the config works offline. tmux's plugin manager needs bash | No saved layouts after a restart |
| psmux's plugin manager | Has tmux's well-known plugins | Only for psmux, and it runs downloaded scripts |

### M10. Updating or removing while sessions run

| Option | For | Against |
| --- | --- | --- |
| **Refuse, and say how to end them** _(selected)_ | Nobody loses running work | One more step |
| End the sessions first | Always works | Loses work |

scoop already refuses. DotForge does the same for every source, before anything changes.

## The four tools

| | psmux | tmux | herdr | zellij |
| --- | --- | --- | --- | --- |
| Sources | scoop, winget, choco, cargo | scoop (`versions`), its installer; winget by name only | scoop, winget, choco, its installer | scoop, winget, choco, cargo |
| Config | `psmux/psmux.conf` | `tmux/tmux.conf` | `herdr/config.toml` | `zellij/config.kdl` |
| Found through | `PSMUX_CONFIG_FILE` | XDG | XDG | `ZELLIJ_CONFIG_DIR` |
| Completions | added to carapace | carapace | carapace | carapace |
| Theme | color file | color file | built in | built in |

All configs are in `~/.config`. psmux's `~/.psmux` and zellij's data and cache can't be moved, and the guide says so.

**Telling tmux from psmux's copy:** setup looks for a `psmux.exe` in the same folder as `tmux.exe`, after following scoop's link. That
needs no program to run. If psmux's copy comes first on `PATH`, setup records the real one's folder and a load puts it first, as it does
for gnupg. psmux's copy alone doesn't count as tmux being installed.

## Base configs

Few settings, each with a comment that says what it does and how to undo it.

| | psmux and tmux | herdr | zellij |
| --- | --- | --- | --- |
| New panes | PowerShell 7 (psmux too: over SSH it opened `cmd` without this) | PowerShell 7 | PowerShell 7 |
| Mouse | on | on (its default) | on (its default) |
| Lines kept | 50,000 | its default | 50,000 |
| Copying | to Windows' clipboard, also over SSH | when you select (its default) | when you select |
| Numbering | windows and panes from 1, without gaps | from 1 (its default) | from 1 (its default) |
| New split | psmux: in the same folder. tmux: where the pane started, because it doesn't notice `cd` on Windows. The keys for a bar and `-` work as well as the usual ones | in the same folder (its default) | in the same folder |
| Moving | arrows and `h j k l` | `h j k l` (its default) | arrows |
| Esc key | no delay, for editors | | |
| Also | reload with `r`; a plain status line with the session, windows and time | no update messages, because DotForge updates it | locked at the start; no tips or release notes; no web server |

A setting goes in only after it's been seen to work on Windows.

## Theme

All four follow `Theme`, with Catppuccin Mocha as the default. DotForge has a base config for each of the four flavors and writes the
one that fits, without plugins. `Set-DFToolTheme` changes psmux and tmux in running sessions. For herdr and zellij, the user changes
the theme in the config.

## The `multiplexer` role

One winner, for `mux`. The others stay fully set up. Each record says how its program lists, opens, creates and ends a session, so
no shared code knows a tool's name and a fifth multiplexer needs only a record.

| You type | What happens |
| --- | --- |
| `mux` | Opens the session `main`, or creates it |
| `mux work` | The same for `work` |
| `mux work -With zellij` | With another multiplexer, this once |
| `muxl` | Lists the sessions of every multiplexer that is in `Tools` and set up |
| `fmux` | Picks one of them and opens it |
| `muxk work` | Ends a session, after asking |

The full names are `Enter-DFMuxSession`, `Get-DFMuxSession`, `Select-DFMuxSession` and `Stop-DFMuxSession`. None of the names is in use in
PowerShell or DotForge.

**Session names** can have letters, digits, `-` and `_`. That is what all four accept: herdr refuses spaces, and tmux changes a `.`.

**Inside a session:** `mux` in psmux or tmux switches to the other session of the same program. In every other case it says how to
leave first, so you don't end up with one multiplexer inside another by accident.

**Two sessions with one name** in different multiplexers: `mux` uses the winner's. `muxk` asks for `-With`.

**At startup,** nothing runs: the commands and their completions load when first used.

## When something goes wrong

- A setup step that fails backs everything out, as for every tool.
- `muxl` leaves out a multiplexer that gives an error, says so once, and lists the rest.
- `mux` with no multiplexer installed names the four and the command to install one.

## Testing

- **In the test suite:** the records; the rule for `tmux` with either, both and neither; each program's list output, saved from the real
  ones; inside and outside a session; names that aren't allowed.
- **In the virtual machine:** install, update and remove from every source; each config loads without an error; every row in the table
  of base configs; the cut SSH connection again, now with DotForge's configs and `mux`; going back to the old DotForge.
- **By the user:** the look, the keys in a real window, and days of real use.

## Order of work

1. The four records, with configs, themes and the rule for `tmux`.
2. The role, `mux`, `muxl`, `fmux`, `muxk`, and psmux's completions.
3. The guide, the full suite and the last run in the virtual machine. Then the choice in M3.

## Outcome (2026-12-31)

Built as designed, with the differences already written into the text above. Tested in the virtual machine:

- All four side by side with DotForge's configs. `mux` typed in an SSH connection, the connection cut, and `mux` again: the same shell was
  still running.
- Install, update and remove: scoop (install only), winget, Chocolatey, and the installers of tmux and herdr. **Not tested:** cargo.
- winget's tmux and winget's psmux fight over one link, and then winget can't remove psmux. So DotForge doesn't add winget's tmux
  where winget's psmux is.
- Going back to the development build of 2026-12-30: it loads, warns about `+multiplexers`, and running sessions go on.

Found on the way and fixed: `Set-DFToolTheme <Tab>` listed files. The same fault in `trifle` is T-109.
