#Requires -Version 7.2

# A tool you released comes back only when you name it and say yes. Every command that could make DotForge manage a tool asks
# here first, and everything that writes "ready" refuses without that yes.
# See docs/superpowers/specs/2027-01-01-release-tools-design.md (R2, R12).

function Test-DFStandingRelease {
    <#
    .SYNOPSIS
        Whether a tool is released, and this run may not change that.
    .PARAMETER Name
        The tool.
    .PARAMETER Answered
        Also when the yes is still to come: for everything that changes something. A plan already counts a tool you'll be asked about.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][string]$Name, [switch]$Answered)
    if (-not (Test-DFReleasedEntry -Entry (Get-DFSetupEntry -Name $Name))) { return $false }
    (Get-DFSetupRun).Back[$Name] -notin $(if ($Answered) { 'Yes' } else { 'Yes', 'Asked' })
}

function Assert-DFReleaseOver {
    <#
    .SYNOPSIS
        Refuses to go on with a tool that you released, unless you said yes to managing it again in this run.
    .PARAMETER Name
        The tool.
    .OUTPUTS
        None. Throws.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Name)
    if (Test-DFStandingRelease -Name $Name -Answered) { throw "$Name is left alone, because $(Format-DFReleased -Entry (Get-DFSetupEntry -Name $Name))" }
}

function Select-DFReleasedName {
    <#
    .SYNOPSIS
        The released tools that a command leaves alone. The ones you named are noted in the run: you'll be asked about them, when someone can answer.
    .PARAMETER Request
        Resolve-DFRequestedTools' rows. One that came with a group wasn't named.
    .PARAMETER CanAsk
        The question before the changes will be asked.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([AllowEmptyCollection()][object[]]$Request = @(), [switch]$CanAsk)
    $back = (Get-DFSetupRun).Back
    foreach ($item in $Request | Where-Object { Test-DFReleasedEntry -Entry (Get-DFSetupEntry -Name $_.Name) }) {
        if ($item.RequestedBy -eq 'Tools') { $back[$item.Name] = if ($CanAsk) { 'Asked' } else { 'Nobody' } }
        if (Test-DFStandingRelease -Name $item.Name) { $item.Name }
    }
}

function Confirm-DFReleasedName {
    <#
    .SYNOPSIS
        You said yes: the released tools in the plan may be managed again.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param()
    $back = (Get-DFSetupRun).Back
    foreach ($name in @($back.Keys)) { if ($back[$name] -eq 'Asked') { $back[$name] = 'Yes' } }
}

function Get-DFReleasedAgain {
    <#
    .SYNOPSIS
        The tools of a run that you released and that it would manage again.
    .PARAMETER Run
        New-DFInstallRun's result.
    .OUTPUTS
        System.String[].
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param([Parameter(Mandatory)][pscustomobject]$Run)
    $back = (Get-DFSetupRun).Back
    @($Run.Decision.Values | Where-Object { $_.Action -in 'Go', 'Ready' -and $back[$_.Tool] -in 'Asked', 'Yes' } | ForEach-Object { $_.Tool }) | Sort-Object
}

function Write-DFReleasedAgain {
    <#
    .SYNOPSIS
        The part of a plan with the tools you released, and when.
    .PARAMETER Name
        Get-DFReleasedAgain's result.
    .OUTPUTS
        None.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'The plan is console text shown before a question.')]
    [CmdletBinding()]
    param([AllowEmptyCollection()][string[]]$Name = @())
    if (-not $Name) { return }
    Write-Host ''
    Write-Host "  $(if (Test-DFLocalOnly) { 'Adopted' } else { 'Managed' }) again, though you released $(if ($Name.Count -eq 1) { 'it' } else { 'them' }):"
    $width = ($Name | Measure-Object -Property Length -Maximum).Maximum
    foreach ($tool in $Name) { Write-Host "    $($tool.PadRight($width))  $((Format-DFReleased -Entry (Get-DFSetupEntry -Name $tool)) -replace '^you released it', 'released')" }
}

function Format-DFReleasedCount {
    <#
    .SYNOPSIS
        What a question says about the released tools it is about: ", 2 of them released by you". Empty when there are none.
    .PARAMETER Released
        How many were released.
    .PARAMETER All
        How many tools the question is about.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][int]$Released, [Parameter(Mandatory)][int]$All)
    if (-not $Released) { return '' }
    if ($Released -eq $All) { ', which you released' } else { ", $Released of them released by you" }
}

function Get-DFReleasedCommand {
    <#
    .SYNOPSIS
        "To adopt both: Initialize-DFTool fzf, bat": how tools are managed again, or for the first time.
    .PARAMETER Name
        The tools.
    .PARAMETER IsAvailable
        See Get-DFInstallRequest.
    .PARAMETER ToolDb
        Every tool record.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string[]]$Name, [Parameter(Mandatory)][scriptblock]$IsAvailable, [Parameter(Mandatory)][hashtable]$ToolDb)
    $here = -not @($Name | Where-Object { -not (& $IsAvailable $ToolDb[$_]) })
    $command = Get-DFNextCommand -For $(if ($here) { 'NotSetUp' } else { 'Missing' }) -Name $Name -Download:([bool]@($Name | Where-Object { Test-DFSetupMayDownload -Tool $ToolDb[$_] }))
    "To $(if ($here) { 'adopt' } else { 'install' }) $(if ($Name.Count -eq 2) { 'both' } else { 'them' }): $command"
}

function Get-DFReleasedSentence {
    <#
    .SYNOPSIS
        Says which released tools a command left alone, why, and how to manage them again.
    .PARAMETER Name
        The tools.
    .PARAMETER IsAvailable
        See Get-DFInstallRequest.
    .PARAMETER ToolDb
        Every tool record.
    .OUTPUTS
        System.String: a sentence for those you named, and one for those that only came with a group or your config.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([AllowEmptyCollection()][string[]]$Name = @(), [Parameter(Mandatory)][scriptblock]$IsAvailable, [Parameter(Mandatory)][hashtable]$ToolDb)
    $back = (Get-DFSetupRun).Back
    foreach ($group in $Name | Sort-Object -Unique | Group-Object { $back[$_] -eq 'Nobody' }) {
        $tools = [string[]]@($group.Group)
        $one = $tools.Count -eq 1
        $many = $tools.Count -gt 8
        $gone = @($tools | Where-Object { -not (& $IsAvailable $ToolDb[$_]) }).Count
        $command = Get-DFNextCommand -For $(if ($gone) { 'Missing' } else { 'NotSetUp' }) -Name $tools -Download:([bool]@($tools | Where-Object { Test-DFSetupMayDownload -Tool $ToolDb[$_] }))
        $start = "$(if ($many) { "$($tools.Count) tools" } else { Join-DFNameList -Name $tools }) $(if ($one) { 'stays' } else { 'stay' }) released"
        if ($group.Name -eq 'True') { "${start}: adopting a released tool again needs your answer. In a shell: $command" }
        elseif ($many) { "$start, as you decided: Get-DFToolStatus -Released lists them." }
        else { "$start, as you decided. To adopt $(if ($one) { 'it' } else { 'them' }) again: $command" }
    }
}
