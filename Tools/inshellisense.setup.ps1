# One-time setup for inshellisense: unpack its completion specs and shell scripts into
# ~\.inshellisense (`is init`), which installing the npm package doesn't do. Resources that are
# already there and current are yours and are left alone. rc.toml is declared as a seed in
# Tools/inshellisense.json and runs before this. A failure throws, so the
# setup is backed out. To skip: SkipSetup = @('inshellisense').
. (Join-Path $PSScriptRoot 'inshellisense' 'common.ps1')

$_state = Get-DFInshellisenseState
if ($_state -ne 'Ready') { Protect-DFSetupPath -Path (Get-DFInshellisenseHome) }
if ($_state -ne 'Ready' -and -not (Update-DFInshellisenseResource)) {
    throw "couldn't unpack its completion specs; run 'is reinit' to see why"
}
$_configHome = Get-DFXdgPath Config
if ((ConvertTo-DFPath $_configHome) -ne (ConvertTo-DFPath (Join-Path $HOME '.config'))) {
    Add-DFToolSetupNote -Name 'inshellisense' -Text "on Windows inshellisense ignores XDG_CONFIG_HOME: copy your settings from $(Join-Path $_configHome 'inshellisense' 'rc.toml') to $(Join-Path $HOME '.config' 'inshellisense' 'rc.toml')."
}
# Only what DotForge created: Remove-DFTool lists it as left behind.
Complete-DFToolSetup -Name 'inshellisense' -Actions @(if ($_state -eq 'Missing') { @{ type = 'inshellisenseResources'; path = Get-DFInshellisenseHome } })
