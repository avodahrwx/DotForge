#Requires -Version 7.2

function Get-DFManagerPackage {
    <#
    .SYNOPSIS
        The package ids a package manager still has installed; nothing for a tool that isn't a manager.
    .PARAMETER Manager
        A tool record.
    .PARAMETER ToolsPath
        The Tools folder (for Tools/<manager>.manage.ps1).
    .PARAMETER ToolDb
        Every tool record, for the variables of the tools the manager requires.
    .OUTPUTS
        System.String[]. '?' stands for a block that can't list what it installed, or whose list failed.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([pscustomobject]$Manager, [string]$ToolsPath = (Join-Path $PSScriptRoot '../Tools'), [hashtable]$ToolDb = @{})
    if (-not $Manager -or -not $Manager.installs) { return }
    Import-DFManagerOps -Manager $Manager -ToolsPath $ToolsPath
    foreach ($block in $Manager.installs) {
        # A block with no list can't say what it holds: count that as "something".
        if (-not $block.list) { '?'; continue }
        $cache = @{}
        Get-DFManagerInstalled -Manager $Manager -Block $block -Cache $cache -ToolDb $ToolDb | ForEach-Object { $_.Id }
        if (@($cache.Keys) -like '*|failed') { '?' }
    }
}

function Set-DFRemovedToolStatus {
    <#
    .SYNOPSIS
        Marks a removed tool Missing in this session's status ("removed by Remove-DFTool").
    .PARAMETER Name
        The tool.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Name)
    if (-not $script:DFSessionStatus) { return }
    $requestedBy = if ($script:DFSessionStatus.Contains($Name)) { $script:DFSessionStatus[$Name].RequestedBy }
    $script:DFSessionStatus[$Name] = New-DFToolStatus -Name $Name -State Missing -RequestedBy $requestedBy -Detail 'removed by Remove-DFTool'
}

function Write-DFRemoveLeftover {
    <#
    .SYNOPSIS
        Lists what a removed tool left behind: seeded config files, recorded setup changes, and its Tools entry.
    .DESCRIPTION
        DotForge removes only the package. Seeded files are listed when they
        still exist; setup changes are listed as the tool's setup recorded
        them (core doesn't know how to undo them). The setup record itself is
        kept, so a reinstall doesn't run setup again.
    .PARAMETER Tool
        The removed tool's record.
    .OUTPUTS
        None. Writes to the host.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool)
    $lines = [System.Collections.Generic.List[string]]::new()
    if ($Tool.setup.seed) {
        foreach ($seed in $Tool.setup.seed.PSObject.Properties) {
            $path = ConvertTo-DFPath (Expand-DFXdgPath $seed.Name)
            if (Test-Path -LiteralPath $path) { $lines.Add("config file DotForge seeded: $path") }
        }
    }
    $tools = (Get-DFMachineRecordState).Tools
    foreach ($artifact in @(if ($tools -and $tools.ContainsKey($Tool.name)) { $tools[$Tool.name]['artifacts'] })) {
        if ($artifact -and $artifact['type'] -eq 'deployed' -and (Test-Path -LiteralPath $artifact['path'])) { $lines.Add("file DotForge copied: $($artifact['path'])") }
        if ($artifact -and $artifact['type'] -eq 'gitConfig' -and -not $artifact['role'] -and (Get-DFGitSetting -Name $artifact['name']).Value -eq $artifact['value']) {
            $lines.Add("git setting DotForge made: $($artifact['name']) = $($artifact['value']); remove it with: git config --global --unset $($artifact['name'])")
        }
    }
    $record = (Get-DFToolSetupState).PSObject.Properties[$Tool.name]?.Value
    foreach ($action in @(${record}?.actions | Where-Object { $_ })) {
        # Type first, then the other fields by name: a setup script's hashtable has no stable order.
        $fields = @($action.PSObject.Properties | Where-Object Name -ne 'type' | Sort-Object Name | ForEach-Object { "$($_.Name)=$($_.Value)" })
        $lines.Add("change its setup made: $(@($action.PSObject.Properties['type']?.Value) + $fields -join ' ')")
    }
    if ($Tool.name -in @(Get-DFConfig Tools)) { $lines.Add("remove '$($Tool.name)' from Tools in your profile") }
    elseif ($script:DFSessionStatus -and "$($script:DFSessionStatus[$Tool.name]?.RequestedBy)" -like '+*' -and -not (Test-DFRecordGroup $script:DFSessionStatus[$Tool.name].RequestedBy)) { $lines.Add("add '$($Tool.name)' to ExcludeTools in your profile (a group requests it)") }
    Write-Host "DotForge removed $($Tool.name). Left behind:"
    foreach ($line in $lines) { Write-Host "  $line" }
    Write-Host '  its aliases and functions stay until you open a new shell'
}

function Remove-DFToolLinkSet {
    <#
    .SYNOPSIS
        Removes the links DotForge made for a removed tool (never what they point to) and its ownership entry.
    .PARAMETER Name
        The removed tool.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Name)
    $ownership = Read-DFToolOwnership
    if ($null -eq $ownership -or -not $ownership.ContainsKey($Name)) { return }
    foreach ($link in @($ownership[$Name].PSObject.Properties['links']?.Value)) {
        # Only DotForge's own link: one you put there since, pointing elsewhere, stays.
        if ($link -and (Get-DFToolLinkTarget -Path $link.path) -eq (ConvertTo-DFPath $link.target)) { Remove-DFToolLink -Path $link.path }
    }
    $ownership.Remove($Name)
    Save-DFToolOwnership -Ownership $ownership -Name $Name
    Set-DFToolLinkState -Name $Name
}
