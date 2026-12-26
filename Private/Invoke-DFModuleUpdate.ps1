#Requires -Version 7.2

function New-DFModuleResult {
    <#
    .SYNOPSIS
        Creates one DotForge.ModuleResult: what Update-DFModule did with one module in one scope.
    .PARAMETER Row
        The module's row (Get-DFModuleUpdate).
    .PARAMETER Result
        Updated, UpToDate, Failed or Skipped.
    .PARAMETER Version
        The newest installed version now. Default: the row's.
    .PARAMETER Detail
        What changed, or why nothing did.
    .OUTPUTS
        DotForge.ModuleResult. Invoke-DFModulePrune fills in Removed (versions) and Kept (objects with Version and Reason).
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Only builds an object.')]
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][pscustomobject]$Row,
        [Parameter(Mandatory)][ValidateSet('Updated', 'UpToDate', 'Failed', 'Skipped')][string]$Result,
        [string]$Version = $Row.Installed,
        [string]$Detail
    )
    $moduleResult = [pscustomobject]@{
        PSTypeName = 'DotForge.ModuleResult'
        Module     = $Row.Module
        Scope      = $Row.Scope
        Result     = $Result
        Version    = $Version
        Removed    = [string[]]@()
        Kept       = @()
        Detail     = $Detail
    }
    # Four default columns, so it shows as a table. Detail names the versions, so Version can be left out.
    $display = [System.Management.Automation.PSPropertySet]::new('DefaultDisplayPropertySet', [string[]]@('Module', 'Scope', 'Result', 'Detail'))
    $moduleResult.PSObject.Members.Add([System.Management.Automation.PSMemberSet]::new('PSStandardMembers', [System.Management.Automation.PSMemberInfo[]]@($display)))
    $moduleResult
}

function Get-DFModuleSkipReason {
    <#
    .SYNOPSIS
        Why Update-DFModule must leave a module alone, or nothing when it may be updated.
    .PARAMETER Row
        The module's row (Get-DFModuleUpdate).
    .PARAMETER Elevated
        Whether this shell has administrator rights (Test-DFElevated).
    .OUTPUTS
        System.String, or nothing.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Row, [Parameter(Mandatory)][bool]$Elevated)
    if ($Row.State -eq 'Managed') { return $Row.Update }
    if ($Row.Scope -eq 'AllUsers' -and -not $Elevated) { return "installed for all users, so it needs an administrator shell (update: $($Row.Update))" }
    if ($Row.State -eq 'Unknown') {
        if (-not $Row.Repository) { return "available version unknown: PowerShell didn't record which gallery it came from" }
        return "available version unknown: no stable release found in $($Row.Repository), or it can't be reached (-Verbose shows why)"
    }
}

function Get-DFManagedModuleChange {
    <#
    .SYNOPSIS
        Describes the DotForge-managed modules an update installed as dependencies: text for its Detail, or nothing.
    .PARAMETER Before
        Installed versions in the update's scope before it (Get-DFInstalledModule).
    .PARAMETER After
        The same, read again afterwards. A version in both is no change, even if PowerShell reinstalled it.
    .PARAMETER Managed
        The DotForge-managed modules (Get-DFManagedModule).
    .OUTPUTS
        System.String, or nothing.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Before,
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$After,
        [Parameter(Mandatory)][hashtable]$Managed
    )
    $known = @($Before | ForEach-Object { "$($_.Name)|$($_.Version)" })
    $changed = @($After | Where-Object { $Managed.ContainsKey($_.Name) -and "$($_.Name)|$($_.Version)" -notin $known } | ForEach-Object { "$($_.Name) $($_.Version)" })
    if ($changed) { "also installed $($changed -join ', '), managed by DotForge" }
}

function Invoke-DFModuleUpdate {
    <#
    .SYNOPSIS
        Updates one module in one scope to an exact version, then reads the installed versions again to see what happened.
    .DESCRIPTION
        Update-PSResource can report success and install nothing, and can
        report an error after installing, so its answer alone is never enough.
        Updated needs both: no error, and the version there. The version, the
        repository and the scope are always named. Without a version,
        PowerShell offers previews once one is installed; without a scope, it
        updates your own copy.
    .PARAMETER Row
        An Outdated row (Get-DFModuleUpdate).
    .PARAMETER Installed
        Every installed version of every module, both scopes, as last read (Get-DFInstalledModule).
    .PARAMETER Managed
        The DotForge-managed modules (Get-DFManagedModule).
    .OUTPUTS
        PSCustomObject: Result (DotForge.ModuleResult), Installed (as -Installed, brought up to date).
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)][pscustomobject]$Row, [Parameter(Mandatory)][object[]]$Installed, [Parameter(Mandatory)][hashtable]$Managed)
    $change = "$($Row.Installed) -> $($Row.Available)"
    $before = @($Installed | Where-Object Scope -eq $Row.Scope)
    $current = Select-DFNewestModuleVersion -InputObject @($before | Where-Object Name -eq $Row.Module)
    if ((Compare-DFModuleVersion -Left $current.Version -Right $Row.Available) -ge 0) {
        $result = New-DFModuleResult -Row $Row -Result Updated -Version $current.Version -Detail "$change, with a module that needs it"
        return [pscustomobject]@{ Result = $result; Installed = $Installed }
    }

    # TrustRepository covers this call only. Update-DFModule has already asked, so PowerShell's command doesn't ask again.
    $arguments = @{ Name = $Row.Module; Version = $Row.Available; Scope = $Row.Scope; Repository = $Row.Repository; TrustRepository = $true; Confirm = $false }
    $outcome = Invoke-DFManagerCommand -Operation update -Manager ([pscustomobject]@{ name = 'PSResourceGet' }) -Function 'Microsoft.PowerShell.PSResourceGet\Update-PSResource' -Arguments $arguments
    $problem = if ($outcome.ExitCode -ne 0) { Format-DFManagerFailure -Tool $Row.Module -Manager 'PSResourceGet' -Output $outcome.Output }

    # Warnings are kept for the Detail: one about an unrelated module would otherwise repeat after every update.
    $readProblems = @()
    $after = @(Get-DFInstalledModule -Scope $Row.Scope -WarningVariable readProblems -WarningAction SilentlyContinue)
    $copies = @($after | Where-Object Name -eq $Row.Module)
    if (-not $copies) {
        $reasons = @($problem; "couldn't confirm that $($Row.Available) is installed"; $readProblems | ForEach-Object { "$_" }) | Where-Object { $_ }
        return [pscustomobject]@{ Result = (New-DFModuleResult -Row $Row -Result Failed -Detail ($reasons -join '; ')); Installed = $Installed }
    }

    $newest = (Select-DFNewestModuleVersion -InputObject $copies).Version
    $isThere = (Compare-DFModuleVersion -Left $newest -Right $Row.Available) -ge 0
    $result, $detail = if ($isThere -and -not $problem) { 'Updated', $change }
    elseif ($isThere) { 'Failed', "$newest is installed, but may be incomplete: $problem" }
    elseif ($problem) { 'Failed', $problem }
    else { 'Failed', "PowerShell reported no error, but $($Row.Available) is not installed (still $newest)" }
    $detail = @($detail; Get-DFManagedModuleChange -Before $before -After $after -Managed $Managed) -join '; '
    [pscustomobject]@{
        Result    = New-DFModuleResult -Row $Row -Result $result -Version $newest -Detail $detail
        Installed = @($Installed | Where-Object Scope -ne $Row.Scope) + $after
    }
}
