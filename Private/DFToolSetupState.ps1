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
        The Setup/ files a command dot-sources into its own scope, or nothing when they are loaded already (tests).
    .PARAMETER Name
        Only these, by their names without .ps1. Default: all of them, as Install-DFTool needs.
    .OUTPUTS
        System.String[].
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param([string[]]$Name)
    if (Test-Path function:New-DFSetupStep) { return }
    $folder = Join-Path $PSScriptRoot '../Setup'
    if ($Name) { return [string[]]@($Name | ForEach-Object { Join-Path $folder "$_.ps1" }) }
    [IO.Directory]::GetFiles($folder, '*.ps1') | Sort-Object
}

function Get-DFManualTool {
    <#
    .SYNOPSIS
        The tools you installed by name: what +manual stands for in Tools. Not one you released since.
    .OUTPUTS
        System.String[].
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param()
    $tools = (Get-DFMachineRecordState).Tools
    if (-not $tools) { return }
    @(foreach ($name in $tools.Keys) { if ($tools[$name]['requestedBy'] -eq 'manual' -and -not (Test-DFReleasedEntry -Entry $tools[$name])) { $name } }) | Sort-Object
}

function Get-DFSetUpTool {
    <#
    .SYNOPSIS
        The tools DotForge set up on this PC and that a load may use, whoever asked for them.
    .OUTPUTS
        System.String[].
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param()
    $tools = (Get-DFMachineRecordState).Tools
    if (-not $tools) { return }
    @(foreach ($name in $tools.Keys) { if ($tools[$name]['state'] -in 'ready', 'needs-action') { $name } }) | Sort-Object
}

function Test-DFManagedEntry {
    <#
    .SYNOPSIS
        Whether an entry is of a tool DotForge manages: set up, or waiting for you to adopt another installation.
    .PARAMETER Entry
        The tool's machine record entry.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([AllowNull()][System.Collections.IDictionary]$Entry)
    [bool]$Entry -and $Entry['state'] -in 'ready', 'needs-action', 'needs-adoption'
}

function Get-DFManagedTool {
    <#
    .SYNOPSIS
        The tools DotForge manages on this PC: what +managed stands for in Tools.
    .OUTPUTS
        System.String[].
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param()
    $tools = (Get-DFMachineRecordState).Tools
    if (-not $tools) { return }
    @(foreach ($name in $tools.Keys) { if (Test-DFManagedEntry -Entry $tools[$name]) { $name } }) | Sort-Object
}

function Get-DFAdoptionWait {
    <#
    .SYNOPSIS
        The tools whose installation in use was uninstalled while another one stayed. They wait until someone adopts that one by name.
    .OUTPUTS
        System.String[].
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param()
    $tools = (Get-DFMachineRecordState).Tools
    if (-not $tools) { return }
    @(foreach ($name in $tools.Keys) { if ($tools[$name]['state'] -eq 'needs-adoption') { $name } }) | Sort-Object
}

function Format-DFAdoptionWait {
    <#
    .SYNOPSIS
        What happened to such a tool, and what to do: a text that follows its name.
    .PARAMETER Name
        The tool.
    .PARAMETER Entry
        Its machine record entry.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Name, [Parameter(Mandatory)][System.Collections.IDictionary]$Entry)
    $day = Format-DFNotedDate -Value $Entry['uninstalledAt']
    "the installation it used was uninstalled$(if ($day) { " on $day" }). DotForge kept its settings, and leaves it out until you adopt the one that's here: $(Get-DFNextCommand -For NotSetUp -Name $Name)"
}

function Get-DFToolNeed {
    <#
    .SYNOPSIS
        The tools that have to load for a program to be found: the package manager that installed it, when that one puts it on PATH only as it loads.
    .DESCRIPTION
        Written when DotForge installs the program, and replaced when it
        installs it from somewhere else.
    .PARAMETER Name
        The tool.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Name)
    $entry = (Get-DFMachineRecordState).Tools?[$Name]
    if (-not $entry) { return }
    foreach ($need in $entry['needs']) { if ($need -and $need -ne $Name) { [string]$need } }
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
        Records why tools are here: manual, config, adopted or dependency.
    .DESCRIPTION
        See Get-DFRequestMark for which one wins. Writes nothing when nothing changes, and nothing about a tool you released.
    .PARAMETER Mark
        Tool name -> manual, config, adopted or dependency.
    .OUTPUTS
        None.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Install-DFTool stops before this with -WhatIf.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][hashtable]$Mark)
    $current = (Get-DFMachineRecordState).Tools
    $newMark = @{}
    foreach ($name in $Mark.Keys) {
        if ($current -and (Test-DFReleasedEntry -Entry $current[$name])) { continue }
        $now = if ($current -and $current.ContainsKey($name)) { $current[$name]['requestedBy'] }
        $wins = Get-DFRequestMark -Now $now -New $Mark[$name]
        if ($wins -ne $now) { $newMark[$name] = $wins }
    }
    if (-not $newMark.Count) { return }
    # (Not named $change: Update-DFMachineRecord's own $Change would hide it from this scriptblock.)
    Update-DFMachineRecord {
        param([hashtable]$Tools)
        foreach ($name in $newMark.Keys) { (Get-DFMachineRecordEntry -Tools $Tools -Name $name)['requestedBy'] = $newMark[$name] }
    }
}

function Get-DFRequestMark {
    <#
    .SYNOPSIS
        Which of two reasons for having a tool the record keeps: manual before all, dependency after all, and of config and adopted the one that is there.
    .DESCRIPTION
        You installed it by name: that stays, whatever Tools says later, so a
        tool you asked for is never offered for uninstall. One that you adopted
        doesn't become your config's by being in Tools for a while, nor does
        adopting a tool again take it away from your config.
    .PARAMETER Now
        The recorded reason; empty for none.
    .PARAMETER New
        The reason it is wanted now.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([AllowEmptyString()][AllowNull()][string]$Now, [Parameter(Mandatory)][string]$New)
    if ('manual' -in $Now, $New) { return 'manual' }
    foreach ($mark in $Now, $New) { if ($mark -in 'config', 'adopted') { return $mark } }
    'dependency'
}

function Clear-DFToolRequest {
    <#
    .SYNOPSIS
        Forgets that a removed tool was wanted and whether its setup failed. What its setup made stays recorded, and so does that you released it.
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
            $released = Test-DFReleasedEntry -Entry $entry
            foreach ($field in 'requestedBy', 'state', 'problem', 'uninstalledAt', 'source', 'package', 'needs', 'program', 'locations') { $entry.Remove($field) }
            if ($released) { $entry['state'] = 'released' }
            if ($entry['choice'] -eq 'Skip') { foreach ($field in 'choice', 'chosenBy', 'chosenAt') { $entry.Remove($field) } }
        }
    } catch { Write-Warning "DotForge: couldn't clear $Name from the machine record ($($_.Exception.Message))." }
}

function Test-DFSetupMayDownload {
    <#
    .SYNOPSIS
        Whether setting a tool up can download something. Its setup script does that, and SkipSetup turns the script off.
    .PARAMETER Tool
        The tool record.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([AllowNull()][pscustomobject]$Tool)
    [bool]($Tool -and $Tool.setup -and $Tool.setup.downloads) -and $Tool.name -notin @(Get-DFConfig SkipSetup)
}

function Get-DFHeldTool {
    <#
    .SYNOPSIS
        The tools a load leaves alone: released, not set up, skipped, waiting for you to adopt another installation, or being set up right now.
    .PARAMETER Records
        The records to load: one that the machine record doesn't call set up is
        held too, unless it has nothing to set up. With an unreadable record,
        that is every tool that needs setup.
    .PARAMETER ToolsPath
        The folder of a record that has none of its own.
    .PARAMETER Named
        The tools you named for this shell only (Register-DFTool): one you released loads all the same, when it has nothing to set up.
    .OUTPUTS
        System.Collections.Hashtable: name -> { State (Released, NotSetUp, Skipped, NeedsAdoption, or empty for one being set up); Detail; Failed (why its setup failed) }.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param([AllowEmptyCollection()][object[]]$Records = @(), [string]$ToolsPath, [AllowEmptyCollection()][string[]]$Named = @())
    $held = @{}
    # Whether a download is really needed is looked up when it's set up, not in every new shell.
    $setUp = { param($Name, $Record) Get-DFNextCommand -For NotSetUp -Name $Name -Download:(Test-DFSetupMayDownload -Tool $Record) }
    $tools = (Get-DFMachineRecordState).Tools
    foreach ($name in $(if ($tools) { $tools.Keys })) {
        $entry = $tools[$name]
        # First, and whatever the state is: a setup of it that failed or was cut off leaves it released.
        if (Test-DFReleasedEntry -Entry $entry) {
            $record = $Records | Where-Object name -eq $name | Select-Object -First 1
            $open = $record -and (Test-DFToolNeedsSetup -Tool $record -ToolsPath $ToolsPath)
            if ($name -in $Named -and -not $open) { continue }
            $held[$name] = [pscustomobject]@{ State = 'Released'; Detail = "$(Format-DFReleased -Entry $entry). To adopt it again: $(& $setUp $name $record)"; Failed = '' }
        } elseif ($entry['state'] -eq 'not-set-up' -and $entry['undo']?['release']) {
            $what = if ($entry['undo']['left']) { 'releasing it failed, and not everything could be put back' } else { 'releasing it was cut off' }
            $held[$name] = [pscustomobject]@{ State = 'NotSetUp'; Detail = "$what. Initialize-DFTool $name puts it back, and Reset-DFTool $name releases it"; Failed = $what }
        } elseif ($entry['state'] -eq 'not-set-up') {
            $record = $Records | Where-Object name -eq $name | Select-Object -First 1
            $problem = $entry['problem']
            $what = if (${problem}?['step']) { "couldn't $($problem['step']): $($problem['reason'])" } else { "its setup didn't finish: $(${problem}?['reason'])" }
            $held[$name] = [pscustomobject]@{ State = 'NotSetUp'; Detail = "$what. $(& $setUp $name $record) tries again"; Failed = $what }
        } elseif ($entry['state'] -eq 'skipped') {
            $held[$name] = [pscustomobject]@{ State = 'Skipped'; Detail = "left alone, as you chose. To adopt it with your existing configuration: $(Get-DFNextCommand -For Skipped -Name $name)"; Failed = '' }
        } elseif ($entry['state'] -eq 'needs-adoption') {
            $held[$name] = [pscustomobject]@{ State = 'NeedsAdoption'; Detail = Format-DFAdoptionWait -Name $name -Entry $entry; Failed = '' }
        }
    }
    foreach ($record in $Records) {
        $entry = if ($tools) { $tools[$record.name] }
        if ($held.ContainsKey($record.name) -or ($entry -and ($entry['state'] -in 'ready', 'needs-action' -or (Test-DFReleasedEntry -Entry $entry)))) { continue }
        if (-not (Test-DFToolNeedsSetup -Tool $record -ToolsPath $ToolsPath)) { continue }
        $detail = if ($null -eq $tools) { "DotForge's record can't be read" } else { "not set up on this PC yet. $(& $setUp $record.name $record) sets it up" }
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
        if ($hold.State -in 'NotSetUp', 'NeedsAdoption' -and -not (Test-DFToolFound -Tool $record)) { $kept.Add($record); continue }
        Set-DFHeldToolStatus -Name $record.name -Held $hold -RequestedBy $RequestedBy[$record.name]
    }
    , $kept
}
