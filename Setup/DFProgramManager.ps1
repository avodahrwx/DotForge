#Requires -Version 7.2

# Which package manager a program came from that is here already, when a shell finds the program only once that manager has
# loaded (installs.foundAfterLoad). The folder says it; no manager is started. What DotForge installs itself has its own note.

function Get-DFFoundManager {
    <#
    .SYNOPSIS
        The package managers whose own folder holds a tool's program, and that can install the tool.
    .DESCRIPTION
        Both have to fit: node and the programs from npm can lie in one folder,
        and only node comes from fnm. Nothing for a tool that DotForge
        installed, whose record says it better, and for one that is set up.
    .PARAMETER Tool
        The tool record.
    .PARAMETER Finder
        New-DFManagerFinder's result.
    .OUTPUTS
        System.String: none, one, or more when it isn't certain.
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [Parameter(Mandatory)][pscustomobject]$Finder)
    $name = $Tool.name
    if ($Finder.Found.ContainsKey($name)) { return $Finder.Found[$name] }
    $managers = @(foreach ($source in $(if ($Tool.packages) { $Tool.packages.PSObject.Properties.Name })) { $Finder.Source[$source] | Where-Object { $_ -and $_.Tool.name -ne $name } })
    if (-not $managers -or $Tool.type -eq 'module') { return }
    $entry = Get-DFSetupEntry -Name $name
    if ($entry['source'] -or ((Test-DFSetupFinished -Entry $entry) -and $name -notin $Finder.Again)) { return }
    $here = Get-DFToolInventory -Tool $Tool -ToolDb $Finder.ToolDb
    # One that no shell finds isn't what an install or a setup works with.
    $program = if ($here.Because -ne 'Hidden') { $here.Path }
    # The real file: a shell can see it through a link (fnm), and a folder can be one.
    if ($program) { $program = Resolve-DFProgramFolderLink -Path $program }
    $Finder.Found[$name] = [string[]]@(if ($program) {
        foreach ($manager in $managers) {
            $folders = Get-DFManagerFolder -Manager $manager -Finder $Finder
            if (@($folders | Where-Object { $program.StartsWith("$_$([IO.Path]::DirectorySeparatorChar)", [StringComparison]::OrdinalIgnoreCase) })) { $manager.Tool.name }
        }
    }) | Sort-Object -Unique
    $Finder.Found[$name]
}

function Get-DFManagerRemark {
    <#
    .SYNOPSIS
        What a manager's folder means for new shells, for the plan: what loads along, or why a new shell may not find the tool.
    .PARAMETER Run
        New-DFInstallRun's result.
    .PARAMETER Finder
        New-DFManagerFinder's result.
    .OUTPUTS
        System.String: a sentence per tool.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Run, [Parameter(Mandatory)][pscustomobject]$Finder)
    $excluded = @(Get-DFExcludedToolNames)
    foreach ($decision in @($Run.Decision.Values | Where-Object Action -in 'Go', 'Ready')) {
        $managers = @(Get-DFFoundManager -Tool $Finder.ToolDb[$decision.Tool] -Finder $Finder)
        if (-not $managers) { continue }
        if ($managers.Count -gt 1) { "$($decision.Tool) can have come from $(Join-DFNameList -Name $managers -Word 'or'), so new shells may not find it."; continue }
        $along = @(Get-DFToolWithNeed -Name $managers -ToolDb $Finder.ToolDb)
        $out = @($along | Where-Object { $_ -in $excluded })
        $open = @($along | Where-Object { $Run.Decision[$_]?.Action -notin 'Go', 'Ready' -and ($Run.Decision.Contains($_) -or $Run.Waiting.Contains($_) -or (Test-DFNeedOpen -Name $_ -Finder $Finder)) })
        $start = "$($decision.Tool) is in $($managers[0])'s folder"
        $released = @($along | Where-Object { Test-DFStandingRelease -Name $_ })
        if ($out) { "$start, and $($out[0]) is in ExcludeTools, so new shells may not find it." }
        elseif ($released) { "$start, and you released $(Join-DFNameList -Name $released), so new shells may not find it. To adopt $(if ($released.Count -eq 1) { 'both' } else { 'them' }): $(Get-DFNextCommand -For NotSetUp -Name ($released + $decision.Tool))" }
        elseif ($open) { "$start, and $($managers[0]) isn't set up, so new shells may not find it." }
        else { "$start, so a new shell that loads it also loads $(Join-DFNameList -Name $along)." }
    }
}

function Test-DFNeedOpen {
    <#
    .SYNOPSIS
        Whether a tool that should load along still has something to set up, or was skipped.
    .PARAMETER Name
        The tool.
    .PARAMETER Finder
        New-DFManagerFinder's result.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][string]$Name, [Parameter(Mandatory)][pscustomobject]$Finder)
    $entry = Get-DFSetupEntry -Name $Name
    -not (Test-DFSetupFinished -Entry $entry) -and ($entry['state'] -or (Test-DFToolNeedsSetup -Tool $Finder.ToolDb[$Name]))
}

function Get-DFManagerNeed {
    <#
    .SYNOPSIS
        The package manager that has to load with each tool, for the tools where that was looked up.
    .PARAMETER Name
        The tools.
    .PARAMETER Finder
        New-DFManagerFinder's result.
    .OUTPUTS
        System.Collections.Hashtable: name -> string[]: one manager, or none when nothing or more than one fits. A tool that no manager of this kind can have installed, or that DotForge
        installed, isn't in it.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param([AllowEmptyCollection()][string[]]$Name = @(), [Parameter(Mandatory)][pscustomobject]$Finder)
    $need = @{}
    foreach ($tool in $Name) {
        $managers = @(Get-DFFoundManager -Tool $Finder.ToolDb[$tool] -Finder $Finder)
        if ($Finder.Found.ContainsKey($tool)) { $need[$tool] = [string[]]@(if ($managers.Count -eq 1) { $managers[0] }) }
    }
    $need
}

function Save-DFFoundManager {
    <#
    .SYNOPSIS
        Notes in the record which package manager has to load with tools that were set up just now, from the folder their program is in.
    .DESCRIPTION
        As for a program DotForge installed (needs). It says what has to load,
        never who installed it: source stays empty. A tool with a source keeps
        what its installation noted.
    .PARAMETER Name
        The tools.
    .PARAMETER Finder
        New-DFManagerFinder's result.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param([AllowEmptyCollection()][string[]]$Name = @(), [Parameter(Mandatory)][pscustomobject]$Finder)
    if ($WhatIfPreference -or -not $Name) { return }
    $Finder.Again = [string[]]@($Finder.Again + $Name | Select-Object -Unique)
    $need = Get-DFManagerNeed -Name $Name -Finder $Finder
    foreach ($tool in @($need.Keys)) { if (($need[$tool] -join ',') -eq (@(Get-DFToolNeed -Name $tool) -join ',')) { $need.Remove($tool) } }
    if (-not $need.Count) { return }
    try {
        Update-DFMachineRecord {
            param([hashtable]$Tools)
            foreach ($tool in $need.Keys) { $entry = Get-DFMachineRecordEntry -Tools $Tools -Name $tool; if ($need[$tool]) { $entry['needs'] = $need[$tool] } else { $entry.Remove('needs') } }
        }
    } catch { Write-Warning "DotForge: couldn't record what has to load with $(@($need.Keys) -join ', ') ($($_.Exception.Message)); new shells may not find them." }
}
