#Requires -Version 7.2

function Update-DFPowerShellHelp {
    <#
    .SYNOPSIS
        Updates PowerShell's help files for all modules. The only place that calls Update-Help; tests replace that command.
    .DESCRIPTION
        Never throws: any number of problems gives one warning. Update-Help
        passes over modules that declare no downloadable help, but reports an
        error for one whose help is missing online or in another language, and
        for many modules that is normal. Being offline looks the same, so the
        warning names both, and what PowerShell reported is shown with -Verbose. Without a
        scope, PowerShell saves help for the current user, which needs no
        administrator rights.
    .PARAMETER Cmdlet
        Update-DFModule's $PSCmdlet: its ShouldProcess asks first. Any type, so a test can answer.
    .OUTPUTS
        None.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Asks through its caller''s ShouldProcess.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSShouldProcess', '', Justification = 'The ShouldProcess it calls is its caller''s.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][object]$Cmdlet)
    # Update-Help's own -WhatIf still goes online for each module, so it isn't called at all then.
    if (-not $Cmdlet.ShouldProcess("PowerShell's help files for all modules", 'Update help')) { return }
    $problems = @()
    try {
        # Already asked, so PowerShell's command doesn't ask again for each module.
        Microsoft.PowerShell.Core\Update-Help -Confirm:$false -ErrorAction SilentlyContinue -ErrorVariable problems
    } catch {
        Write-Warning "DotForge: help wasn't updated: $($_.Exception.Message)"
        return
    }
    if (-not $problems) { return }
    foreach ($problem in $problems) { Write-Verbose "DotForge: help update: $problem" }
    Write-Warning 'DotForge: some or all help files were not updated. That is common, because many modules have no downloadable help, but it also happens when you are offline. -Verbose shows the details.'
}
