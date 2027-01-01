# Companion for pnpm: its global commands live in PNPM_HOME\bin since pnpm 11, and in PNPM_HOME
# itself before that, so both go on PATH: 'pnpm add -g' refuses to run without the one it uses.
$_pnpmHome = Get-DFToolLocation -Name pnpm -Key PNPM_HOME
Add-DFToPath (Join-Path $_pnpmHome 'bin')
Add-DFToPath $_pnpmHome
