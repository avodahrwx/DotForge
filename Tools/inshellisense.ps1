# Companion for inshellisense — keeps its unpacked resources current and defines
# Start-DFInshellisense, which the tab-completion hook calls when inshellisense wins.
# Registering inshellisense alone does not start it because its role membership is opt-in.
# Setup (Tools/inshellisense.setup.ps1) unpacks the resources the first time.
# Helpers: Tools/inshellisense/common.ps1 (shared with the setup script and carapace.ps1).
. (Join-Path $PSScriptRoot 'inshellisense' 'common.ps1')

# After an inshellisense update its old resources no longer work: `is` refuses to start, and a new
# spec it can't find crashes `is complete`. Refresh them once, like a cached init script. Missing
# ones are setup's business: if you deleted them, they stay deleted.
if ((Get-DFInshellisenseState) -eq 'Outdated' -and -not (Update-DFInshellisenseResource)) {
    Write-Warning "DotForge: inshellisense was updated but its completion specs couldn't be refreshed; run 'is reinit' to see why."
}

function global:Start-DFInshellisense {
    <#
    .SYNOPSIS
        Starts an inshellisense session in this shell unless one is already running.
    .DESCRIPTION
        Runs the startup script inshellisense unpacked for pwsh, which starts
        its IDE-style autocomplete around a new shell and closes this one when
        that shell exits. Does nothing inside an inshellisense session (it sets
        ISTERM) or in a pwsh started to run a script or a command. When inshellisense's
        unpacked files are missing or belong to another version it warns
        instead: inshellisense would fail to start, and its script would then
        close this shell.

        DotForge calls this when inshellisense wins the tab-completion role.
        Defined by DotForge's inshellisense companion; requires the is command.
    .EXAMPLE
        Start-DFInshellisense

        Starts inshellisense in the current shell.
    .OUTPUTS
        None.
    .LINK
        https://github.com/avodahrwx/DotForge/blob/main/docs/guide/completion.md
    #>
    # Not `is -c`: it exits 0 inside and outside a session, and costs a Node start.
    if ($Env:ISTERM -or -not (Test-DFInteractiveHost) -or -not (Test-DFReplStart)) { return }
    $init = Join-Path (Get-DFInshellisenseHome) 'init' 'pwsh' 'init.ps1'
    if ((Get-DFInshellisenseState) -ne 'Ready' -or -not (Test-Path -LiteralPath $init -PathType Leaf)) {
        Write-Warning "DotForge: inshellisense can't start: its unpacked files are missing or out of date. Run 'is reinit', then open a new shell."
        return
    }
    . $init
}

function Initialize-DFRoleTabCompletion {
    param($Tool, $Role)
    Start-DFInshellisense
}
