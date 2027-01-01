#Requires -Version 7.2

$script:DFManagerOpsLoaded = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)

function Import-DFManagerOps {
    <#
    .SYNOPSIS
        Loads a manager's Tools/<name>.manage.ps1 (its list and outdated functions), once per session.
    .DESCRIPTION
        A manager's companion runs only when the manager is an active tool,
        but npm may have installed tools without npm being in Tools, so its
        list and outdated functions live in a separate file loaded when a
        command needs them. Each function the file defines becomes a function
        of DotForge's own scope. No file: nothing happens.
    .PARAMETER Manager
        The manager's tool record.
    .PARAMETER ToolsPath
        The Tools folder, for a record with no folder of its own; a loaded
        record's manage file is next to its JSON.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Manager, [string]$ToolsPath = (Join-Path $PSScriptRoot '../Tools'))
    $path = Join-Path (Get-DFToolFolder -Tool $Manager -Default $ToolsPath) "$($Manager.name).manage.ps1"
    if (-not $script:DFManagerOpsLoaded.Add($path) -or -not (Test-Path -LiteralPath $path)) { return }
    # Dot-sourcing here would define the functions in this function's scope
    # only; define each one at script scope instead.
    $ast = [System.Management.Automation.Language.Parser]::ParseFile($path, [ref]$null, [ref]$null)
    foreach ($fn in $ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $false)) {
        # Loading a function changes nothing on the PC, so a caller's -WhatIf doesn't apply to it.
        Set-Item -Path "function:script:$($fn.Name)" -Value $fn.Body.GetScriptBlock() -WhatIf:$false -Confirm:$false
    }
}

function Get-DFManagerInstalled {
    <#
    .SYNOPSIS
        What a manager has installed, from its list function: rows of Id, Installed and Available.
    .DESCRIPTION
        Calls the function named by the block's list with -Manager. A missing
        function, one that throws, and rows without a text Id all count as
        "nothing installed", never an error. With -Cache, each manager is asked
        once per command run. The manager sees its location variables, as when
        it installs: bun lists the packages in BUN_INSTALL.
    .PARAMETER Manager
        The manager's tool record.
    .PARAMETER Block
        Its installs block for the source.
    .PARAMETER Operation
        list (what is installed) or outdated (what has an update).
    .PARAMETER Cache
        A hashtable kept for one command run. A list that failed also leaves '<key>|failed' in it.
    .PARAMETER ToolDb
        Every tool record, for the variables of the tools the manager requires.
    .OUTPUTS
        PSCustomObject[]: Id, Installed, Available.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject[]])]
    param(
        [Parameter(Mandatory)][pscustomobject]$Manager,
        [Parameter(Mandatory)][pscustomobject]$Block,
        [ValidateSet('list', 'outdated')][string]$Operation = 'list',
        [hashtable]$Cache = @{},
        [hashtable]$ToolDb = @{}
    )
    $key = "$($Manager.name)|$($Block.from)|$Operation"
    if ($Cache.ContainsKey($key)) { return $Cache[$key] }
    # Asking changes nothing, so a caller's -WhatIf doesn't apply: under it, scoop's own list comes back empty.
    $WhatIfPreference = $false
    $function = $Block.$Operation
    $rows = @(if ($function -and (Get-Command $function -ErrorAction Ignore)) {
        $changes = @(Set-DFCommandEnvironment -Environment (Get-DFInstallEnvironment -Manager $Manager -ToolDb $ToolDb) -Manager $Manager.name)
        try {
            & $function -Manager $Manager | Where-Object { $_ -is [pscustomobject] -and $_.PSObject.Properties['Id']?.Value -is [string] -and $_.Id }
        } catch {
            $Cache["$key|failed"] = $true
            Write-Verbose "DotForge: $($Manager.name) $Operation failed: $($_.Exception.Message)"
        } finally { Restore-DFCommandEnvironment -Changes $changes }
    })
    $Cache[$key] = $rows
    $rows
}

function Find-DFToolSource {
    <#
    .SYNOPSIS
        Finds which manager a tool was installed through, by asking the managers of its own sources.
    .DESCRIPTION
        Asks only the managers of the sources in the tool's packages: first the
        one DotForge recorded when it installed the tool (winget also lists what
        choco installed), and there the package it noted before the one in the tool's record, which may name another by now. Then in install precedence (Get-DFInstallSourceOrder: InstallVia, the tool's
        install.prefer, InstallOrder, DotForge's order), then any source that
        order left out (IncludeSources, ExcludeSources), since a tool may have
        been installed through it before. Managers that aren't installed are skipped. The first
        manager whose list has the tool's id (or its feed-qualified id) wins,
        so a tool installed twice is reported under the first one found. A
        manager that declares no list (a version manager such as fnm) gets
        the tool only when no listing manager has it and the tool is installed.
    .PARAMETER Tool
        The tool record.
    .PARAMETER ToolDb
        Name -> tool record; must include the manager records.
    .PARAMETER Cache
        A hashtable kept for one command run, so each manager is asked once.
    .PARAMETER ToolsPath
        The Tools folder (for Tools/<manager>.manage.ps1).
    .PARAMETER All
        Every manager that lists the tool, not only the first. Nothing when none does.
    .OUTPUTS
        PSCustomObject: Tool, Source, Manager, Block, Id, Feed (when the manager lists it), Installed, Detail. Manager is $null when not found; Detail says why.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][pscustomobject]$Tool,
        [Parameter(Mandatory)][hashtable]$ToolDb,
        [hashtable]$Cache = @{},
        [string]$ToolsPath = (Join-Path $PSScriptRoot '../Tools'),
        [switch]$All
    )
    $have = @(if ($Tool.packages) { $Tool.packages.PSObject.Properties | Where-Object { Get-DFPackageRef $_.Value } | ForEach-Object { $_.Name } })
    $entry = (Get-DFMachineRecordState).Tools?[$Tool.name]
    $noted = ${entry}?['package']
    $recorded = @(${entry}?['source'] | Where-Object { $_ -and ($_ -in $have -or $noted) })
    $sources = @($recorded + @(Get-DFInstallSourceOrder -Tool $Tool -ToolDb $ToolDb 3>$null) + $have | Select-Object -Unique)
    $asked = [System.Collections.Generic.List[string]]::new()
    $unlisted = $null
    foreach ($source in $sources) {
        $ref = Get-DFPackageRef $Tool.packages?.PSObject.Properties[$source]?.Value
        $own = if ($source -in $recorded) { $noted }
        foreach ($manager in Get-DFSourceManager -Source $source -ToolDb $ToolDb) {
            if (-not (Test-DFToolFound -Tool $manager)) { continue }
            $block = Get-DFInstallBlock -Manager $manager -Source $source
            if (-not $asked.Contains($manager.name)) { $asked.Add($manager.name) }
            if (-not $block.list) {
                if (-not $unlisted) { $unlisted = [pscustomobject]@{ Source = $source; Manager = $manager; Block = $block; Id = ${own}?['id'] ?? $ref.Id } }
                continue
            }
            Import-DFManagerOps -Manager $manager -ToolsPath $ToolsPath
            $ids = @(Get-DFPackageListId -Id (${own}?['id']) -Feed (${own}?['feed']) -Block $block) + @(Get-DFPackageListId -Id (${ref}?.Id) -Feed (${ref}?.Feed?.name) -Block $block)
            $rows = @(Get-DFManagerInstalled -Manager $manager -Block $block -Cache $Cache -ToolDb $ToolDb)
            $row = foreach ($id in $ids) { $rows | Where-Object Id -eq $id | Select-Object -First 1 }
            $row = $row | Select-Object -First 1
            if (-not $row) { continue }
            $found = [pscustomobject]@{ Tool = $Tool.name; Source = $source; Manager = $manager; Block = $block; Id = $row.Id; Feed = "$($row.PSObject.Properties['Feed']?.Value)"; Installed = $row.Installed; Detail = "via $($manager.name)" }
            if (-not $All) { return $found }
            $found
        }
    }
    if ($All) { return }
    # A version manager (fnm, mise) can't list what it installed by the tool's
    # id (node's is "--lts"), so an installed tool no listing manager claims is
    # credited to the first installed one, in precedence.
    if ($unlisted -and (Test-DFToolFound -Tool $Tool)) {
        return [pscustomobject]@{ Tool = $Tool.name; Source = $unlisted.Source; Manager = $unlisted.Manager; Block = $unlisted.Block; Id = $unlisted.Id; Feed = ''; Installed = $null; Detail = "via $($unlisted.Manager.name) (it can't list what it installed)" }
    }
    $detail = if (-not $sources) { 'its record lists no packages' } elseif ($asked.Count) { "not installed through any of: $($asked -join ', ')" } else { "no manager for $($sources -join ', ') is installed" }
    [pscustomobject]@{ Tool = $Tool.name; Source = $null; Manager = $null; Block = $null; Id = $null; Feed = ''; Installed = $null; Detail = $detail }
}
