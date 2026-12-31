# Companion for tmux: switches the colors of running sessions. The config itself is written once,
# at setup (Tools/tmux.json). Nothing here runs at load.

function global:Invoke-DFApplyTmuxTheme {
    <#
    .SYNOPSIS
        Gives tmux's running sessions another Catppuccin flavor.
    .DESCRIPTION
        Set-DFToolTheme tmux calls it. New sessions started later use the colors
        in your tmux.conf, which isn't changed. With no session running, it
        says so and does nothing.
    .PARAMETER Name
        The theme's folder, as Set-DFToolTheme resolves it.
    .EXAMPLE
        Set-DFToolTheme tmux catppuccin-latte

        Switches the running sessions to Catppuccin Latte.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Name)
    $answer = & tmux.exe source-file (Join-Path $Name 'theme.conf') 2>&1
    if ($LASTEXITCODE -ne 0) { Write-Warning "DotForge: tmux didn't switch its colors: $answer" }
}
