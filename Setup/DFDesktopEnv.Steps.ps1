#Requires -Version 7.2

# Planning and writing the desktop variables of a tool's setup (DFSetupDesktop.ps1). See
# docs/superpowers/specs/2026-10-26-desktop-variables-design.md.

function New-DFDesktopEnvResult {
    <#
    .SYNOPSIS
        One planned desktop variable or Path entry.
    .PARAMETER Tool
        The tool.
    .PARAMETER Name
        The variable; Path for a Path entry.
    .PARAMETER Value
        DotForge's value; the folder for a Path entry.
    .PARAMETER Current
        The value in the user environment before the setup, or for a Path entry the matching segment as written; may be $null.
    .PARAMETER Action
        Set, AlreadySet, Kept or Failed; for a Path entry Set, AlreadySet, Skipped or Failed.
    .PARAMETER Kind
        Variable or Path.
    .PARAMETER Shadowed
        A Path entry's other copies (Find-DFDesktopPathOtherCopy's results).
    .OUTPUTS
        DotForge.DesktopEnvResult.
    #>
    param(
        [string]$Tool, [string]$Name, [string]$Value, [AllowNull()][string]$Current, [string]$Action,
        [ValidateSet('Variable', 'Path')][string]$Kind = 'Variable',
        [AllowEmptyCollection()][object[]]$Shadowed = @()
    )
    # A [string] parameter turns $null into ''; the result keeps $null for "none".
    [pscustomobject]@{
        PSTypeName = 'DotForge.DesktopEnvResult'; Kind = $Kind; Tool = $Tool; Name = $Name; Value = $Value
        Current = if ($Current) { $Current } else { $null }; Action = $Action
        Shadowed = $Shadowed
    }
}

function Get-DFDesktopEnvPlan {
    <#
    .SYNOPSIS
        Classifies each desktop variable a tool suggests against the user environment: Set, AlreadySet or Kept (yours, with another value).
    .PARAMETER Tool
        The tool record.
    .PARAMETER Restore
        Variable -> the value an update gave it: Set while it still has that value.
    .OUTPUTS
        DotForge.DesktopEnvResult per variable.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [AllowNull()][System.Collections.IDictionary]$Restore)
    foreach ($want in @(Get-DFDesktopEnvExpected -Tool $Tool)) {
        $current = Get-DFDesktopEnvValue -Name $want.Name
        $action = if (-not $current) { 'Set' } elseif (Test-DFDesktopEnvMatch -Current $current -Value $want.Value) { 'AlreadySet' }
            elseif ($Restore -and $Restore[$want.Name] -ceq $current) { 'Set' } else { 'Kept' }
        New-DFDesktopEnvResult -Tool $Tool.name -Name $want.Name -Value $want.Value -Current $current -Action $action
    }
}

function Write-DFDesktopEnvPlan {
    <#
    .SYNOPSIS
        Records the planned Set variables and Set Path entries, then writes them and broadcasts once if any.
    .DESCRIPTION
        An AlreadySet variable or Path entry is the user's and is never
        recorded. When the record can't be saved, nothing is written (it
        throws). The user Path is read and written once, each folder appended
        in plan order. A write that
        fails turns its plan items to Failed, puts back the record DotForge
        had before (or none), and writes a non-terminating error; the other
        writes still happen.
    .PARAMETER Plan
        Get-DFDesktopEnvPlan's and Get-DFDesktopPathPlan's results; a failed item's Action becomes Failed.
    .PARAMETER State
        Read-DFDesktopEnvState's object; its Vars and Path are updated and saved.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][object[]]$Plan, [Parameter(Mandatory)][pscustomobject]$State)
    $writes = @($Plan | Where-Object Action -eq 'Set')
    if (-not $writes) { return }
    $previous = Add-DFDesktopEnvPlanRecord -Writes $writes -State $State
    # Recorded first: a write never happens unrecorded, so removal can always find it.
    Save-DFDesktopEnvState -State $State -ErrorAction Stop
    $failures = @(Invoke-DFDesktopEnvPlanWrite -Writes $writes)
    $failedItems = @($failures | ForEach-Object { $_.Items })
    if ($failedItems.Count -lt $writes.Count) { Send-DFEnvironmentChange }
    if (-not $failures) { return }
    foreach ($item in $failedItems) {
        $section = if ($item.Kind -eq 'Path') { $State.Path } else { $State.Vars }
        $key = if ($item.Kind -eq 'Path') { $item.Value } else { $item.Name }
        $old = $previous["$($item.Kind)|$key"]
        if ($old) { $section[$key] = $old } else { $section.Remove($key) }
        $item.Action = 'Failed'
    }
    try { Save-DFDesktopEnvState -State $State -ErrorAction Stop }
    catch { Write-Warning "DotForge: $(Get-DFMachineRecordPath) still records what couldn't be written ($($_.Exception.Message)); Remove-DFDesktopEnv drops it." }
    foreach ($failure in $failures) { Write-Error "DotForge: $($failure.Message)" }
}

function Add-DFDesktopEnvPlanRecord {
    <#
    .SYNOPSIS
        Records each planned write in the state (not saved) and returns the records they replaced.
    .PARAMETER Writes
        The plan items to write, all Set.
    .PARAMETER State
        Read-DFDesktopEnvState's object; its Vars and Path are updated.
    .OUTPUTS
        System.Collections.Hashtable: '<Kind>|<variable or folder>' -> the record it replaced, for each that had one.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param([Parameter(Mandatory)][object[]]$Writes, [Parameter(Mandatory)][pscustomobject]$State)
    $since = [DateTime]::UtcNow.ToString('o')
    $previous = @{}
    foreach ($item in $Writes) {
        $isPath = $item.Kind -eq 'Path'
        $section = if ($isPath) { $State.Path } else { $State.Vars }
        $key = if ($isPath) { $item.Value } else { $item.Name }
        if ($section.ContainsKey($key)) { $previous["$($item.Kind)|$key"] = $section[$key] }
        $section[$key] = if ($isPath) { [pscustomobject]@{ tool = $item.Tool; since = $since } }
                         else { [pscustomobject]@{ tool = $item.Tool; value = $item.Value; since = $since } }
    }
    $previous
}

function Invoke-DFDesktopEnvPlanWrite {
    <#
    .SYNOPSIS
        Writes the planned variables, then the user Path once; returns what failed instead of stopping.
    .PARAMETER Writes
        The plan items to write, all Set.
    .OUTPUTS
        pscustomobject per failed write: Items (the plan items it covered) and Message.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][object[]]$Writes)
    foreach ($item in @($Writes | Where-Object Kind -eq 'Variable')) {
        try { Set-DFDesktopEnvValue -Name $item.Name -Value $item.Value }
        catch { [pscustomobject]@{ Items = @($item); Message = "couldn't set $($item.Name) ($($_.Exception.Message)), so it isn't recorded." } }
    }
    $pathWrites = @($Writes | Where-Object Kind -eq 'Path')
    if (-not $pathWrites) { return }
    try {
        $userPath = Get-DFUserPathValue
        foreach ($item in $pathWrites) { $userPath = Add-DFDesktopPathSegment -Value $userPath -Segment $item.Value }
        Set-DFUserPathValue -Value $userPath
    } catch {
        $folders = @($pathWrites.Value) -join ', '
        [pscustomobject]@{ Items = $pathWrites; Message = "couldn't write the user Path ($($_.Exception.Message)), so $folders isn't on it or recorded." }
    }
}
