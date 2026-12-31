#Requires -Version 7.2

# Sync-DFTool's other half: what to do with the tools that were deleted from the config.

function Get-DFSyncDropped {
    <#
    .SYNOPSIS
        The tools recorded as wanted by your config that it no longer names.
    .DESCRIPTION
        None, with a warning, when Tools is empty or names something DotForge
        doesn't know: a mistake there must not look like a deleted tool.
    .PARAMETER Config
        The tools in Tools, +groups expanded.
    .PARAMETER ToolDb
        Every tool record.
    .OUTPUTS
        System.String[].
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param([AllowEmptyCollection()][string[]]$Config = @(), [Parameter(Mandatory)][hashtable]$ToolDb)
    $entries = (Get-DFMachineRecordState).Tools
    $dropped = @(foreach ($name in $entries.Keys) { if ($entries[$name]['requestedBy'] -eq 'config' -and $name -notin $Config -and $ToolDb.ContainsKey($name)) { $name } })
    if (-not $dropped) { return }
    $groups = Get-DFGroupDb
    $listed = @(Get-DFConfig Tools | Where-Object { $_ })
    $unknown = @($listed | Where-Object { if ("$_".StartsWith('+')) { -not $groups.Contains("$_".Substring(1)) } else { -not $ToolDb.ContainsKey("$_") } })
    if ($unknown -or -not $listed) {
        $why = if ($unknown) { "names $($unknown -join ', '), which DotForge doesn't know" } else { 'is empty' }
        Write-Warning "DotForge: Tools in your config $why, so no tool is offered for removal."
        return
    }
    $dropped | Sort-Object
}

function Get-DFSyncRemoval {
    <#
    .SYNOPSIS
        What to do with each tool deleted from the config: uninstall it, stop loading it, or keep it. Changes nothing.
    .DESCRIPTION
        Uninstall only when the machine record says DotForge installed it, and
        that same source still lists it. A package manager that still has
        packages is never uninstalled. A tool that one you keep needs stays,
        and so does one whose package also holds a tool you use.
    .PARAMETER Dropped
        Get-DFSyncDropped's result.
    .PARAMETER Wanted
        The tools that stay.
    .PARAMETER ToolDb
        Every tool record.
    .PARAMETER IsAvailable
        See Get-DFInstallRequest.
    .PARAMETER ToolsPath
        Tools folder, when not the module's.
    .OUTPUTS
        pscustomobject per tool: Tool; Action (Uninstall, Stop or Keep); Reason.
    #>
    [CmdletBinding()]
    param(
        [AllowEmptyCollection()][string[]]$Dropped = @(),
        [AllowEmptyCollection()][string[]]$Wanted = @(),
        [Parameter(Mandatory)][hashtable]$ToolDb,
        [Parameter(Mandatory)][scriptblock]$IsAvailable,
        [string]$ToolsPath
    )
    $pathArgs = if ($ToolsPath) { @{ ToolsPath = $ToolsPath } } else { @{} }
    $cache = @{}
    $rows = @(foreach ($name in $Dropped) {
        $row = [pscustomobject]@{ Tool = $name; Action = 'Stop'; Reason = "it stays installed: DotForge didn't install it" }
        $row
        $source = (Get-DFSetupEntry -Name $name)['source']
        if (-not (& $IsAvailable $ToolDb[$name])) { $row.Reason = "it isn't installed any more"; continue }
        if (-not $source) { continue }
        if (Test-DFRunningProgram -Tool $ToolDb[$name]) { $row.Reason = 'it stays installed: DotForge runs in it'; continue }
        $found = Find-DFToolSource -Tool $ToolDb[$name] -ToolDb $ToolDb -Cache $cache @pathArgs
        # Installed is empty for a source that can't list what it has: then nobody can say whose copy it is.
        if (-not $found.Manager -or $found.Source -ne $source -or -not $found.Installed) { $row.Reason = "it stays installed: DotForge installed it from $source, but can't confirm that this is that copy"; continue }
        if (@(Get-DFManagerPackage -Manager $ToolDb[$name] @pathArgs).Count) { $row.Reason = 'it stays installed: it still has packages of its own'; continue }
        $shared = @(Get-DFSharedPackageTool -Tool $ToolDb[$name] -ToolDb $ToolDb -Source $source | Where-Object { Test-DFSharedPackageInUse -Tool $_ -Dropped $Dropped } | ForEach-Object { $_.name })
        if ($shared) { $row.Reason = "it stays installed: $($shared -join ', ') comes from the same package"; continue }
        $inUse = Get-DFInUseReason -Tool $ToolDb[$name] -Found $found -Operation remove
        if ($inUse) { $row.Reason = "it stays installed: $inUse"; continue }
        $row.Action = 'Uninstall'
        $row.Reason = "DotForge installed it from $source"
    })
    # Each answer can change another: a tool stays for one that stays.
    do {
        $changed = $false
        foreach ($row in $rows | Where-Object Action -ne 'Keep') {
            $going = @($rows | Where-Object { $_.Action -eq 'Uninstall' -and $_.Tool -ne $row.Tool } | ForEach-Object Tool)
            $staying = @(@($Wanted) + @($rows.Tool) | Where-Object { $_ -notin $going } | Select-Object -Unique)
            $needs = @(Get-DFToolDependent -Name $row.Tool -ToolDb $ToolDb -Active $staying)
            if (-not $needs) { continue }
            $kept = @($needs | Where-Object { $_ -in $Wanted -or $_ -in @($rows | Where-Object Action -eq 'Keep' | ForEach-Object Tool) })
            $action = if ($kept) { 'Keep' } else { 'Stop' }
            if ($action -eq $row.Action) { continue }
            $row.Action = $action
            $row.Reason = if ($kept) { "$($kept -join ', ') needs it" } else { "it stays installed: $($needs -join ', ') needs it" }
            $changed = $true
        }
    } while ($changed)
    $rows
}

function Write-DFSyncRemoval {
    <#
    .SYNOPSIS
        Prints what happens to the tools deleted from the config.
    .PARAMETER Removal
        Get-DFSyncRemoval's rows.
    .OUTPUTS
        None.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'The plan is console text shown before a question.')]
    [CmdletBinding()]
    param([AllowEmptyCollection()][object[]]$Removal = @())
    if (-not $Removal) { return }
    Write-Host '  Deleted from your config:'
    $width = ($Removal.Tool | Measure-Object -Property Length -Maximum).Maximum
    foreach ($row in $Removal) {
        $label = @{ Uninstall = 'uninstall'; Stop = 'stop loading'; Keep = 'keep' }[$row.Action]
        $color = if ($row.Action -eq 'Uninstall') { @{ ForegroundColor = 'Yellow' } } else { @{} }
        $git = if ($row.Action -ne 'Keep' -and (Get-DFSetupEntry -Name $row.Tool)['gitRoles']) { '; puts back the git settings you had before it' }
        Write-Host ("  {0}  {1,-12} {2}{3}" -f $row.Tool.PadRight([int]$width), $label, $row.Reason, $git) @color
    }
}

function Invoke-DFSyncRemoval {
    <#
    .SYNOPSIS
        Carries out Get-DFSyncRemoval's rows. Runs after you agreed.
    .PARAMETER Removal
        The rows.
    .PARAMETER ToolsPath
        Tools folder, when not the module's.
    .OUTPUTS
        pscustomobject per tool: Tool, Result (Removed, NotLoaded, Refused, NotInstalled, Failed), Detail.
    #>
    [CmdletBinding()]
    param([AllowEmptyCollection()][object[]]$Removal = @(), [string]$ToolsPath)
    $pathArgs = if ($ToolsPath) { @{ ToolsPath = $ToolsPath } } else { @{} }
    $stopped = @($Removal | Where-Object Action -eq 'Stop' | ForEach-Object Tool)
    $records = if ($stopped) { Import-DFToolDb -Name $stopped @pathArgs } else { @{} }
    foreach ($row in $Removal | Where-Object Action -eq 'Stop') {
        if ($records[$row.Tool]) { Undo-DFGitRole -Tool $records[$row.Tool] }
        Clear-DFToolRequest -Name $row.Tool
        if ((Get-DFSetupEntry -Name $row.Tool)['requestedBy']) { [pscustomobject]@{ Tool = $row.Tool; Result = 'Failed'; Detail = "couldn't change DotForge's record" }; continue }
        [pscustomobject]@{ Tool = $row.Tool; Result = 'NotLoaded'; Detail = 'new shells no longer load it' }
    }
    $uninstall = @($Removal | Where-Object Action -eq 'Uninstall' | ForEach-Object Tool)
    if ($uninstall) { Remove-DFTool -Name $uninstall -Confirm:$false @pathArgs }
}
