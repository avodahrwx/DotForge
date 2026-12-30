# Companion for bun: its global commands live in BUN_INSTALL (set from xdg.vars, or by you), so
# they go on PATH. Reads nothing from $DFConfig; writes no files.
Add-DFToPath (Join-Path (Get-DFToolLocation -Name bun -Key BUN_INSTALL) 'bin')
