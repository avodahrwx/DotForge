#Requires -Version 7.2

function Get-DFToolStatus {
    <#
    .SYNOPSIS
        Shows what this session's Start-DFSession decided for each requested tool.
    .DESCRIPTION
        One object per requested (or excluded) tool:
            Name         the tool
            State        Active, Missing (not installed), Blocked (installed,
                         but a tool it requires isn't active), Failed (setup or
                         activation threw), Excluded (by ExcludeTools),
                         NotSetUp (installed, but not set up, or its setup
                         failed and was undone; see Install-DFTool -Pending), or
                         Skipped (you told Install-DFTool to leave it alone)
            RequestedBy  Tools, the +group that requested it, Install-DFTool
                         (installed by name, not in Tools), Register-DFTool, or
                         record (set up, but not in Tools: you deleted it, or
                         another tool needs it)
            Roles        roles it won this session, e.g. prompt
            NeedsAction  for a loaded tool that isn't usable yet, what is missing
                         and how to fix it (also in Detail); otherwise empty
            Detail       why it is Missing, Failed, or NotSetUp, or the tool standing in for it
        It reports what the load decided, and adds what a load doesn't look
        up: links, desktop settings, and whether each tool is usable. Pipe -Missing
        into Install-DFTool to install those tools.
    .PARAMETER Name
        Only these tools.
    .PARAMETER Missing
        Only tools that aren't installed.
    .PARAMETER Failed
        Only tools that failed to load.
    .PARAMETER NotSetUp
        Only installed tools that weren't loaded because they aren't set up.
    .PARAMETER NeedsAction
        Only loaded tools that aren't usable yet.
    .EXAMPLE
        Get-DFToolStatus

        Lists every requested tool and what happened to it.
    .EXAMPLE
        Get-DFToolStatus -Missing

        Lists the requested tools that aren't installed; Install-DFTool -Missing installs them.
    .EXAMPLE
        Get-DFToolStatus -NotSetUp

        Lists the installed tools that aren't set up; Install-DFTool -Pending sets them up.
    .OUTPUTS
        DotForge.ToolStatus objects.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Position = 0)][string[]]$Name,
        [switch]$Missing,
        [switch]$Failed,
        [switch]$NotSetUp,
        [switch]$NeedsAction
    )
    if (-not $script:DFSessionStatus -and $script:DFConfigProblem) {
        Write-Warning (Format-DFConfigProblem -Problem $script:DFConfigProblem -Result 'nothing was loaded' -Then 'open a new shell')
        return
    }
    if (-not $script:DFSessionStatus) {
        Write-Warning 'DotForge: no session yet. Start-DFSession configures the tools your config file (~/.config/dotforge/config.psd1) requests.'
        return
    }
    Add-DFInstallHint
    Add-DFSetupNoteDetail
    Update-DFToolCheckStatus
    Update-DFToolStatusNote
    foreach ($s in $script:DFSessionStatus.Values) {
        if ($Name -and $s.Name -notin $Name) { continue }
        if ($Missing -and $s.State -ne 'Missing') { continue }
        if ($Failed -and $s.State -ne 'Failed') { continue }
        if ($NotSetUp -and $s.State -ne 'NotSetUp') { continue }
        if ($NeedsAction -and -not $s.NeedsAction) { continue }
        $s
    }
}
