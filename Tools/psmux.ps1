# Companion for psmux: switches the colors of running sessions. The config itself is written once,
# at setup (Tools/psmux.json). Nothing here runs at load.

function global:Invoke-DFApplyPsmuxTheme {
    <#
    .SYNOPSIS
        Gives psmux's running sessions another Catppuccin flavor.
    .DESCRIPTION
        Set-DFToolTheme psmux calls it. New sessions started later use the colors
        in your psmux.conf, which isn't changed. With no session running, it
        says so and does nothing.
    .PARAMETER Name
        The theme's folder, as Set-DFToolTheme resolves it.
    .EXAMPLE
        Set-DFToolTheme psmux catppuccin-latte

        Switches the running sessions to Catppuccin Latte.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Name)
    $answer = & psmux.exe source-file (Join-Path $Name 'theme.conf') 2>&1
    if ($LASTEXITCODE -ne 0) { Write-Warning "DotForge: psmux didn't switch its colors: $answer" }
}
