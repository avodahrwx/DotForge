#Requires -Version 7.2

# What Install-DFTool says about a setup that failed: what went wrong, what was undone, how to fix it.

function Add-DFSetupFailure {
    <#
    .SYNOPSIS
        Keeps a failure to report at the end of the run, and writes its details to the log.
    .PARAMETER Report
        Invoke-DFSetupUndo's result.
    .PARAMETER ErrorRecord
        The error that stopped the setup.
    .PARAMETER Repair
        It was a repair after an update.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Report, [Parameter(Mandatory)][System.Management.Automation.ErrorRecord]$ErrorRecord, [switch]$Repair)
    $Report | Add-Member -NotePropertyMembers @{ Repair = [bool]$Repair }
    $Report | Add-Member -NotePropertyMembers @{ Fix = Get-DFSetupFix -Report $Report -Exception $ErrorRecord.Exception; Log = '' }
    try {
        $path = Join-Path (Get-DFXdgPath State) 'dotforge' 'logs' "install-$([DateTime]::Now.ToString('yyyy-MM-dd')).log"
        New-DFDirectory (Split-Path $path) | Out-Null
        $lines = @("[$([DateTime]::Now.ToString('HH:mm:ss'))] $(Format-DFSetupFailure -Report $Report)", "  Error       $($ErrorRecord.Exception.GetType().FullName)", ($ErrorRecord.ScriptStackTrace -replace '(?m)^', '  '), '')
        Add-Content -LiteralPath $path -Value $lines -Encoding UTF8 -ErrorAction Stop
        $Report.Log = $path
    }
    catch { Write-Verbose "DotForge: couldn't write the install log: $($_.Exception.Message)" }
    (Get-DFSetupRun).Failures.Add($Report)
}

function Get-DFSetupFix {
    <#
    .SYNOPSIS
        What you can do about a failure, ending with the command that tries again.
    .PARAMETER Report
        Invoke-DFSetupUndo's result.
    .PARAMETER Exception
        What stopped the setup.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Report, [Parameter(Mandatory)][Exception]$Exception)
    # The low word of an HRESULT is the Windows error: 32 and 33 in use, 39 and 112 disk full.
    $code = if ($Exception -is [IO.IOException]) { $Exception.HResult -band 0xFFFF }
    $first = if ($code -in 32, 33) { 'Close the programs that use that file or folder' }
    elseif ($code -in 39, 112) { 'Free some disk space' }
    elseif ($Exception -is [UnauthorizedAccessException]) { 'Check that you may change that file or folder, and that no program is using it' }
    else { 'Fix the cause above' }
    "$first, then run: $(if ($Report.Repair) { "Install-DFTool $($Report.Tool) -Redo" } else { "$(Get-DFSetupCommandName) $($Report.Tool)" })"
}

function Format-DFSetupFailure {
    <#
    .SYNOPSIS
        A failure as text: a headline, then one labeled line per fact.
    .PARAMETER Report
        A failure Add-DFSetupFailure completed.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Report)
    $head = if ($Report.Repair) { "DotForge couldn't put back what the update of $($Report.Tool) broke" } elseif ($Report.Ready) { "A new setup step for $($Report.Tool) failed. The tool still works as before" } else { "$($Report.Tool) wasn't set up" }
    $end = if ($Report.Repair -and -not $Report.Left -and -not $Report.Kept) { 'Nothing else changed, and the tool still loads' }
    elseif ($Report.Left) { "Not everything could be put back; the next $(Get-DFSetupCommandName) tries again" }
    elseif ($Report.Kept) { 'Everything was put back, except what is kept below' }
    elseif ($Report.Undone) { 'Everything was put back as it was' } else { 'Nothing was changed' }
    $facts = [ordered]@{
        'Failed at' = $Report.Step; Reason = $Report.Reason; Undone = $Report.Undone -join ', '; Kept = $Report.Kept -join '; '
        'Still there' = $Report.Left -join '; '; 'To fix' = $Report.Fix; Details = $(if ($Report.Log) { Format-DFHomePath $Report.Log })
    }
    @("$head. $end.") + @(foreach ($label in $facts.Keys) { if ($facts[$label]) { "  $($label.PadRight(12))$($facts[$label])" } }) -join [Environment]::NewLine
}

function Write-DFSetupFailure {
    <#
    .SYNOPSIS
        Prints every failure of this run.
    .OUTPUTS
        None.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'Console text of Install-DFTool.')]
    [CmdletBinding()]
    param()
    foreach ($report in (Get-DFSetupRun).Failures) {
        Write-Host ''
        Write-Host (Format-DFSetupFailure -Report $report) -ForegroundColor Yellow
    }
}
