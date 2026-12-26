#Requires -Version 7.2

function New-DFModuleUpdate {
    <#
    .SYNOPSIS
        Creates one DotForge.ModuleUpdate row, shown as Module, Scope, Installed, Update.
    .PARAMETER Installed
        The module's newest installed version in one scope (from Get-DFInstalledModule).
    .PARAMETER State
        Outdated, UpToDate, Unknown or Managed.
    .PARAMETER Available
        The newer version, for Outdated.
    .PARAMETER Update
        What the Update column says.
    .PARAMETER Repository
        Where the available version is, used when Installed doesn't record a repository.
    .OUTPUTS
        DotForge.ModuleUpdate.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Only builds an object.')]
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][pscustomobject]$Installed,
        [Parameter(Mandatory)][ValidateSet('Outdated', 'UpToDate', 'Unknown', 'Managed')][string]$State,
        [string]$Available,
        [Parameter(Mandatory)][string]$Update,
        [string]$Repository
    )
    $row = [pscustomobject]@{
        PSTypeName = 'DotForge.ModuleUpdate'
        Module     = $Installed.Name
        Scope      = $Installed.Scope
        Installed  = $Installed.Version
        Available  = $Available
        State      = $State
        Update     = $Update
        Repository = $Installed.Repository ? $Installed.Repository : $Repository
    }
    # Four default columns, so it shows as a table.
    $display = [System.Management.Automation.PSPropertySet]::new('DefaultDisplayPropertySet', [string[]]@('Module', 'Scope', 'Installed', 'Update'))
    $row.PSObject.Members.Add([System.Management.Automation.PSMemberSet]::new('PSStandardMembers', [System.Management.Automation.PSMemberInfo[]]@($display)))
    $row
}

function Get-DFManagedModule {
    <#
    .SYNOPSIS
        Lists the DotForge-managed modules: those a tool record installs from the PowerShell Gallery.
    .PARAMETER ToolDb
        Name -> tool record (Import-DFToolDb).
    .OUTPUTS
        System.Collections.Hashtable. Module name (any letter case) -> tool name.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param([Parameter(Mandatory)][hashtable]$ToolDb)
    $managed = @{}
    foreach ($tool in $ToolDb.Values | Where-Object packages) {
        $package = Get-DFPackageRef (Get-DFToolRecordProperty $tool.packages 'psgallery' $null)
        if ($package -and $package.Id) { $managed[$package.Id] = $tool.name }
    }
    $managed
}

function Get-DFModuleUpdate {
    <#
    .SYNOPSIS
        For each module and scope: the newest installed version, and whether an update is available.
    .DESCRIPTION
        One row per module and scope. State is Outdated (with Available),
        UpToDate, Unknown (the gallery couldn't be reached or doesn't list
        it) or Managed (a tool record installs it; it isn't looked up). Each
        module is looked up in the repository it was installed from, with one
        lookup per repository. An installed preview newer than the latest
        stable release is UpToDate.
    .PARAMETER Installed
        Every installed version of the modules to check (Get-DFInstalledModule).
    .PARAMETER Managed
        The DotForge-managed modules (Get-DFManagedModule).
    .OUTPUTS
        DotForge.ModuleUpdate, sorted by module, then scope.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Installed, [Parameter(Mandatory)][hashtable]$Managed)
    $newest = @($Installed | Group-Object Name, Scope | ForEach-Object { Select-DFNewestModuleVersion -InputObject $_.Group } | Sort-Object Name, Scope)

    $latest = @{}
    foreach ($group in $newest | Where-Object { -not $Managed.ContainsKey($_.Name) } | Group-Object Repository) {
        $repository = [string]$group.Group[0].Repository
        foreach ($found in Find-DFModuleVersion -Name @($group.Group.Name | Sort-Object -Unique) -Repository $repository) {
            $latest["$repository|$($found.Name)"] = $found
        }
    }

    foreach ($module in $newest) {
        if ($Managed.ContainsKey($module.Name)) {
            New-DFModuleUpdate -Installed $module -State Managed -Update "managed by DotForge: use Update-DFTool $($Managed[$module.Name])"
            continue
        }
        $available = $latest["$($module.Repository)|$($module.Name)"]
        if (-not $available) { New-DFModuleUpdate -Installed $module -State Unknown -Update 'unknown' }
        elseif ((Compare-DFModuleVersion -Left $available.Version -Right $module.Version) -gt 0) {
            New-DFModuleUpdate -Installed $module -State Outdated -Available $available.Version -Update $available.Version -Repository $available.Repository
        }
        else { New-DFModuleUpdate -Installed $module -State UpToDate -Update 'up to date' }
    }
}
