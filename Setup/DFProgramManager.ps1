#Requires -Version 7.2

# Which package manager a program came from that is here already, when a shell finds the program only once that manager has
# loaded (installs.foundAfterLoad). The folder says it; no manager is started. What DotForge installs itself has its own note.

function New-DFManagerFinder {
    <#
    .SYNOPSIS
        What Get-DFFoundManager needs, made once for a command.
    .PARAMETER ToolDb
        Every tool record.
    .PARAMETER Again
        Tools to look at although they are set up: they're set up again.
    .OUTPUTS
        pscustomobject: ToolDb; Source (source -> its managers, each with Tool and Block); Folder (manager -> its folders, as they are asked for); Found (tool -> its managers so far); Again.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Makes an object, changes nothing.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][hashtable]$ToolDb, [AllowEmptyCollection()][string[]]$Again = @())
    $source = @{}
    foreach ($tool in $ToolDb.Values) {
        foreach ($block in $tool.installs) {
            if ($block -and $block.foundAfterLoad -and $block.putsIn) { $source[$block.from] = @($source[$block.from] | Where-Object { $_ }) + [pscustomobject]@{ Tool = $tool; Block = $block } }
        }
    }
    [pscustomobject]@{ ToolDb = $ToolDb; Source = $source; Folder = @{}; Found = @{}; Again = [string[]]$Again }
}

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
    $program = (Get-DFToolInventory -Tool $Tool -ToolDb $Finder.ToolDb).Path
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

function Get-DFManagerFolder {
    <#
    .SYNOPSIS
        The folders a package manager may put programs in (installs.putsIn), each as the real folder.
    .DESCRIPTION
        A folder that follows a setting counts in every form it can have: the
        variable, the folder in the machine record, DotForge's, and the tool's
        own default. One that doesn't exist does no harm. A folder for one
        package ({id} in it) isn't one of these: see Get-DFPackagePlace.
    .PARAMETER Manager
        A manager of New-DFManagerFinder's Source: Tool and Block.
    .PARAMETER Finder
        New-DFManagerFinder's result.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param([Parameter(Mandatory)][pscustomobject]$Manager, [Parameter(Mandatory)][pscustomobject]$Finder)
    $key = "$($Manager.Tool.name)|$($Manager.Block.from)"
    if (-not $Finder.Folder.ContainsKey($key)) {
        $Finder.Folder[$key] = [string[]]@(foreach ($template in $Manager.Block.putsIn -notlike '*{id}*') { Resolve-DFManagerTemplate -Template $template -Manager $Manager.Tool -Finder $Finder }) | Select-Object -Unique
    }
    $Finder.Folder[$key]
}

function Resolve-DFManagerTemplate {
    <#
    .SYNOPSIS
        The real folders one entry of installs.putsIn stands for, without links.
    .PARAMETER Template
        A folder that starts with a variable or a drive.
    .PARAMETER Manager
        The manager's tool record.
    .PARAMETER Finder
        New-DFManagerFinder's result.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Template, [Parameter(Mandatory)][pscustomobject]$Manager, [Parameter(Mandatory)][pscustomobject]$Finder)
    $root, $rest = if ($Template -match '^\$\{(\w+)\}[\\/]*(.*)$') { @(Get-DFFolderSetting -Name $Matches[1] -Manager $Manager -Finder $Finder), $Matches[2] } else { @($Template), '' }
    foreach ($folder in $root | Where-Object { $_ }) {
        $path = ConvertTo-DFPath ([IO.Path]::Combine($folder, $rest))
        if ([IO.Path]::IsPathRooted($path)) { Get-DFRealPath -Path $path }
    }
}

function Get-DFFolderSetting {
    <#
    .SYNOPSIS
        The folders a name in installs.putsIn can stand for.
    .PARAMETER Name
        EXECUTABLE_DIR (beside the manager's own program), DOCUMENTS (the user's Documents folder, wherever it is), a root that xdg.native takes (HOME, APPDATA, …, XDG_DATA_HOME), or a variable. Another tool's record can hold that one: CARGO_HOME is rustup's.
    .PARAMETER Manager
        The manager's tool record.
    .PARAMETER Finder
        New-DFManagerFinder's result.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Name, [Parameter(Mandatory)][pscustomobject]$Manager, [Parameter(Mandatory)][pscustomobject]$Finder)
    if ($Name -eq 'EXECUTABLE_DIR') {
        $program = (Get-DFToolInventory -Tool $Manager -ToolDb $Finder.ToolDb).Path
        if ($program) { [IO.Path]::GetDirectoryName($program) }
        return
    }
    if ($Name -eq 'DOCUMENTS') { return [Environment]::GetFolderPath('MyDocuments') }
    if ($Name -match '^(HOME|APPDATA|LOCALAPPDATA|PROGRAMFILES|SCOOP|XDG_\w+)$') { return Expand-DFNativePath ('${' + $Name + '}') }
    [Environment]::GetEnvironmentVariable($Name, 'Process')
    foreach ($tool in $Finder.ToolDb.Values | Where-Object { $_.xdg?.vars -and $_.xdg.vars.PSObject.Properties[$Name] }) {
        (Get-DFSetupEntry -Name $tool.name)['locations']?[$Name]?['path']
        foreach ($item in Get-DFToolRelocation -Tool $tool | Where-Object Key -eq $Name) {
            $item.Target
            foreach ($template in ${item}.Native?.paths) { Expand-DFNativePath $template }
        }
    }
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
