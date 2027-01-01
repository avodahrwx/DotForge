#Requires -Version 7.2

function Get-DFToolOnPC {
    <#
    .SYNOPSIS
        The recorded tools that are on this PC, whether or not this shell loaded them.
    .DESCRIPTION
        One that is only found with another tool can't be looked up from a
        shell that didn't load that one. It counts as here, so that nothing it
        needs is removed.
    .PARAMETER ToolDb
        Every tool record.
    .PARAMETER Without
        Tools to leave out.
    .OUTPUTS
        System.String[].
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param([Parameter(Mandatory)][hashtable]$ToolDb, [AllowEmptyCollection()][string[]]$Without = @())
    $entries = (Get-DFMachineRecordState).Tools
    if (-not $entries) { return }
    foreach ($name in $entries.Keys) {
        $tool = $ToolDb[$name]
        if (-not $tool -or $name -in $Without -or -not $entries[$name]['requestedBy']) { continue }
        $hidden = $entries[$name]['needs'] -or -not $tool.packages -or -not @($tool.packages.PSObject.Properties).Count
        if ($hidden -or (Test-DFToolAvailable -Executable $tool.executable -Type $tool.type)) { $name }
    }
}

function Get-DFToolWithNeed {
    <#
    .SYNOPSIS
        Tools, and every tool those can't work without or be found without: what they require and need, all the way down.
    .PARAMETER Name
        The tools.
    .PARAMETER ToolDb
        Every tool record.
    .OUTPUTS
        System.String[].
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param([AllowEmptyCollection()][string[]]$Name = @(), [Parameter(Mandatory)][hashtable]$ToolDb)
    $all = [System.Collections.Generic.List[string]]::new([string[]]@($Name | Where-Object { $_ } | Select-Object -Unique))
    for ($i = 0; $i -lt $all.Count; $i++) {
        $required = @($ToolDb[$all[$i]]?.requires | Where-Object { $_ } | ForEach-Object { ConvertFrom-DFToolReference -Reference $_ } | Where-Object Kind -eq 'Tool' | ForEach-Object { $_.Name })
        foreach ($other in $required + @(Get-DFToolNeed -Name $all[$i])) { if ($other -and $other -notin $all -and $ToolDb.ContainsKey($other)) { $all.Add($other) } }
    }
    $all.ToArray()
}

function Get-DFToolDependent {
    <#
    .SYNOPSIS
        The active tools that can't work without a tool: they require it, or require a role it is the only active member of.
    .DESCRIPTION
        Only active tools count, or the ones a caller passes as such. A tool requiring "role:<r>" depends on the
        tool when the tool is the only active member of <r>; with another
        active member, the role stays filled. One that is only found with the
        tool (Get-DFToolNeed) depends on it too. With -Transitive, follows the
        requires chains and returns every dependent, deepest first, so
        removing them in that order never leaves a tool without what it needs.
    .PARAMETER Name
        The tool.
    .PARAMETER ToolDb
        Name -> tool record.
    .PARAMETER Active
        Names of the session's active tools.
    .PARAMETER Transitive
        Follow requires chains.
    .OUTPUTS
        System.String[]. Tool names.
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param(
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][hashtable]$ToolDb,
        [string[]]$Active = @(),
        [switch]$Transitive
    )
    $direct = {
        param($target)
        $record = $ToolDb[$target]
        $activeRecords = @($Active | ForEach-Object { $ToolDb[$_] })
        $soleRoles = @(if ($record) {
            foreach ($role in $record.roles.PSObject.Properties.Name) {
                $members = @(Get-DFRoleMember -Role $role -Tools $activeRecords)
                if ($members.Count -eq 1 -and $members[0].name -eq $target) { $role }
            }
        })
        foreach ($other in $Active) {
            if ($other -eq $target -or -not $ToolDb[$other]) { continue }
            $needs = @($ToolDb[$other].requires | ForEach-Object { ConvertFrom-DFToolReference -Reference $_ })
            $needsTarget = @($needs | Where-Object { $_.Kind -eq 'Tool' -and $_.Name -eq $target }).Count
            $needsSoleRole = @($needs | Where-Object { $_.Kind -eq 'Role' -and $_.Name -in $soleRoles }).Count
            if ($needsTarget -or $needsSoleRole -or $target -in @(Get-DFToolNeed -Name $other)) { $other }
        }
    }
    if (-not $Transitive) { return [string[]]@(& $direct $Name) }

    # Post-order walk: a dependent's own dependents come before it.
    $ordered = [System.Collections.Generic.List[string]]::new()
    $visit = $null
    $visit = {
        param($target, $path)
        foreach ($dependent in & $direct $target) {
            if ($dependent -in $path -or $ordered.Contains($dependent)) { continue }
            & $visit $dependent (@($path) + $dependent)
            $ordered.Add($dependent)
        }
    }
    & $visit $Name @($Name)
    [string[]]$ordered.ToArray()
}
