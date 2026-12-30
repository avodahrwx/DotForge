# Companion for pnpm: its global commands live in PNPM_HOME (set from xdg.vars, or by you), so
# they go on PATH. Reads nothing from $DFConfig; writes no files.
Add-DFToPath (Get-DFToolLocation -Name pnpm -Key PNPM_HOME)
