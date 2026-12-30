#Requires -Version 7.2

# What Install-DFTool recorded about a tool's setup, as a load and the other commands use it. The code
# that sets tools up is in Setup/, loaded only by Install-DFTool.

# The tools an Install-DFTool run is about to set up. A manager reloaded between two install stages
# reloads the session, which must not load (and set up) them first.
$script:DFSetupHold = $null

function Set-DFSetupHold {
    <#
    .SYNOPSIS
        Names the tools an Install-DFTool run is about to set up, so a reload in between leaves them alone.
    .PARAMETER Name
        The tools; none ends the hold.
    .OUTPUTS
        None.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Changes only session state.')]
    [CmdletBinding()]
    param([AllowEmptyCollection()][string[]]$Name = @())
    $script:DFSetupHold = [System.Collections.Generic.HashSet[string]]::new($Name, [System.StringComparer]::OrdinalIgnoreCase)
}

function Get-DFSetupFile {
    <#
    .SYNOPSIS
        The Setup/ files Install-DFTool dot-sources into its own scope, or nothing when they are loaded already (tests).
    .OUTPUTS
        System.String[].
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param()
    if (Test-Path function:New-DFSetupStep) { return }
    [IO.Directory]::GetFiles((Join-Path $PSScriptRoot '../Setup'), '*.ps1') | Sort-Object
}

function Get-DFManualTool {
    <#
    .SYNOPSIS
        The tools you installed by name that aren't in Tools: every shell loads them.
    .OUTPUTS
        System.String[].
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param()
    $tools = (Get-DFMachineRecordState).Tools
    if (-not $tools) { return }
    @(foreach ($name in $tools.Keys) { if ($tools[$name]['requestedBy'] -eq 'manual') { $name } }) | Sort-Object
}

function Get-DFSetUpTool {
    <#
    .SYNOPSIS
        The tools that are set up because your config named them, whether or not it still does, or because another tool needs them.
    .OUTPUTS
        System.String[].
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param()
    $tools = (Get-DFMachineRecordState).Tools
    if (-not $tools) { return }
    @(foreach ($name in $tools.Keys) { if ($tools[$name]['requestedBy'] -in 'config', 'dependency' -and $tools[$name]['state'] -in 'ready', 'needs-action') { $name } }) | Sort-Object
}

function Get-DFRecordedLink {
    <#
    .SYNOPSIS
        The links the machine record lists for a tool: they keep its variables unset.
    .PARAMETER Name
        The tool.
    .OUTPUTS
        pscustomobject per link: key, path, target, made.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Name)
    $entry = (Get-DFMachineRecordState).Tools?[$Name]
    if ($entry) { (Get-DFEntryOwnership -Entry $entry)?.links | Where-Object { $_ } }
}

function Set-DFToolRequestedBy {
    <#
    .SYNOPSIS
        Records why tools are here: config, manual or dependency.
    .DESCRIPTION
        config always wins. A tool you installed by name stays manual when
        something else needs it too. Writes nothing when nothing changes.
    .PARAMETER Mark
        Tool name -> config, manual or dependency.
    .OUTPUTS
        System.String[]: the tools that became manual.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Install-DFTool stops before this with -WhatIf.')]
    [CmdletBinding()]
    [OutputType([string[]])]
    param([Parameter(Mandatory)][hashtable]$Mark)
    $current = (Get-DFMachineRecordState).Tools
    $newMark = @{}
    foreach ($name in $Mark.Keys) {
        $now = if ($current -and $current.ContainsKey($name)) { $current[$name]['requestedBy'] }
        if ($now -eq $Mark[$name] -or ($now -and $Mark[$name] -eq 'dependency')) { continue }
        $newMark[$name] = $Mark[$name]
    }
    if (-not $newMark.Count) { return }
    # (Not named $change: Update-DFMachineRecord's own $Change would hide it from this scriptblock.)
    Update-DFMachineRecord {
        param([hashtable]$Tools)
        foreach ($name in $newMark.Keys) { (Get-DFMachineRecordEntry -Tools $Tools -Name $name)['requestedBy'] = $newMark[$name] }
    }
    @($newMark.Keys | Where-Object { $newMark[$_] -eq 'manual' } | Sort-Object)
}

function Clear-DFToolRequest {
    <#
    .SYNOPSIS
        Forgets that a removed tool was wanted and whether its setup failed. What its setup made stays recorded.
    .PARAMETER Name
        The removed tool.
    .OUTPUTS
        None. Warns when the machine record can't be changed.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Remove-DFTool asks first.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Name)
    $tools = (Get-DFMachineRecordState).Tools
    if ($tools -and -not $tools.ContainsKey($Name)) { return }
    try {
        Update-DFMachineRecord {
            param([hashtable]$Tools)
            $entry = Get-DFMachineRecordEntry -Tools $Tools -Name $Name
            foreach ($field in 'requestedBy', 'state', 'problem', 'source', 'locations') { $entry.Remove($field) }
            if ($entry['choice'] -eq 'Skip') { foreach ($field in 'choice', 'chosenBy', 'chosenAt') { $entry.Remove($field) } }
        }
    } catch { Write-Warning "DotForge: couldn't clear $Name from the machine record ($($_.Exception.Message))." }
}

function Get-DFHeldTool {
    <#
    .SYNOPSIS
        The tools a load leaves alone: not set up, skipped, or being set up right now.
    .PARAMETER Records
        The records to load: one that the machine record doesn't call set up is
        held too, unless it has nothing to set up. With an unreadable record,
        that is every tool that needs setup.
    .PARAMETER ToolsPath
        The folder of a record that has none of its own.
    .OUTPUTS
        System.Collections.Hashtable: name -> { State (NotSetUp, Skipped, or empty for one being set up); Detail; Failed (why its setup failed) }.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param([AllowEmptyCollection()][object[]]$Records = @(), [string]$ToolsPath)
    $held = @{}
    $tools = (Get-DFMachineRecordState).Tools
    foreach ($name in $(if ($tools) { $tools.Keys })) {
        $entry = $tools[$name]
        if ($entry['state'] -eq 'not-set-up') {
            $problem = $entry['problem']
            $what = if (${problem}?['step']) { "couldn't $($problem['step']): $($problem['reason'])" } else { "its setup didn't finish: $(${problem}?['reason'])" }
            $held[$name] = [pscustomobject]@{ State = 'NotSetUp'; Detail = "$what. Install-DFTool $name tries again"; Failed = $what }
        } elseif ($entry['state'] -eq 'skipped') {
            $held[$name] = [pscustomobject]@{ State = 'Skipped'; Detail = "left alone, as you chose. Install-DFTool $name asks again"; Failed = '' }
        }
    }
    foreach ($record in $Records) {
        $entry = if ($tools) { $tools[$record.name] }
        if ($held.ContainsKey($record.name) -or ($entry -and $entry['state'] -in 'ready', 'needs-action')) { continue }
        if (-not (Test-DFToolNeedsSetup -Tool $record -ToolsPath $ToolsPath)) { continue }
        $detail = if ($null -eq $tools) { "DotForge's record can't be read" } else { "not set up on this PC yet. Install-DFTool $($record.name) sets it up" }
        $held[$record.name] = [pscustomobject]@{ State = 'NotSetUp'; Detail = $detail; Failed = '' }
    }
    foreach ($name in $script:DFSetupHold) { $held[$name] = [pscustomobject]@{ State = ''; Detail = ''; Failed = '' } }
    $held
}

function Set-DFHeldToolStatus {
    <#
    .SYNOPSIS
        Records the status of a tool a load leaves alone.
    .PARAMETER Name
        The tool.
    .PARAMETER Held
        Its Get-DFHeldTool item.
    .PARAMETER RequestedBy
        What requested it.
    .OUTPUTS
        None.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Changes only session state.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Name, [Parameter(Mandatory)][pscustomobject]$Held, [string]$RequestedBy)
    if (-not $Held.State) { return }
    $status = New-DFToolStatus -Name $Name -State $Held.State -RequestedBy $RequestedBy -Detail $Held.Detail
    $status | Add-Member -NotePropertyName SetupFailed -NotePropertyValue $Held.Failed
    # Named by an earlier load of this session: not again.
    $earlier = $script:DFSessionStatus[$Name]
    if ($earlier -and $earlier.State -eq $Held.State) { $status.Warned = $earlier.Warned }
    $script:DFSessionStatus[$Name] = $status
}

function Select-DFLoadableRecord {
    <#
    .SYNOPSIS
        Drops the tools a load leaves alone, recording their status, before roles are given out.
    .DESCRIPTION
        One that isn't set up and isn't installed stays in: it is
        reported as Missing, so Install-DFTool -Missing finds it.
    .PARAMETER Records
        The requested records.
    .PARAMETER Held
        Get-DFHeldTool's result.
    .PARAMETER RequestedBy
        Name -> RequestedBy.
    .OUTPUTS
        List[object].
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][System.Collections.Generic.List[object]]$Records,
        [Parameter(Mandatory)][hashtable]$Held,
        [Parameter(Mandatory)][hashtable]$RequestedBy
    )
    $kept = [System.Collections.Generic.List[object]]::new()
    foreach ($record in $Records) {
        $hold = $Held[$record.name]
        if (-not $hold -or (Test-DFToolActive $record.name)) { $kept.Add($record); continue }
        if ($hold.State -eq 'NotSetUp' -and -not (Test-DFToolAvailable -Executable $record.executable -Type $record.type)) { $kept.Add($record); continue }
        Set-DFHeldToolStatus -Name $record.name -Held $hold -RequestedBy $RequestedBy[$record.name]
    }
    , $kept
}
