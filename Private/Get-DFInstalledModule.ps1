#Requires -Version 7.2

function Get-DFInstalledModule {
    <#
    .SYNOPSIS
        Lists every installed version of every module installed from a gallery, with its scope. Tests replace this function.
    .DESCRIPTION
        Asks PSResourceGet for one scope at a time, so the scope asked for is
        the answer: without -Scope it returns only your own modules, and the
        location it reports is never corrected when a folder moves. Installed
        scripts are left out. A scope that can't be read, or a module whose
        version can't, gives a warning.

        Tools/psresource.manage.ps1 has its own reader for Update-DFTool,
        which covers only your own modules and one version of each.
    .PARAMETER Scope
        CurrentUser, AllUsers or both (default).
    .OUTPUTS
        PSCustomObject per installed version: Name, Scope, Version (ConvertTo-DFModuleVersion's text),
        Repository (the one it was installed from; may be empty).
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([ValidateSet('CurrentUser', 'AllUsers')][string[]]$Scope = @('CurrentUser', 'AllUsers'))
    foreach ($oneScope in $Scope) {
        try {
            # Module-qualified: an old PowerShellGet beta can hide PSResourceGet's commands.
            $resources = @(Microsoft.PowerShell.PSResourceGet\Get-InstalledPSResource -Scope $oneScope -ErrorAction Stop)
        } catch {
            # A scope with no modules is reported as an error; it's just empty.
            if ($_.FullyQualifiedErrorId -like 'InstalledPackageNotFound*') { continue }
            Write-Warning "DotForge: couldn't read the $oneScope modules: $($_.Exception.Message)"
            continue
        }
        foreach ($module in $resources | Where-Object { [string]$_.Type -eq 'Module' }) {
            if (-not $module.Version) { Write-Warning "DotForge: couldn't read the version of $($module.Name) ($oneScope), so it isn't listed."; continue }
            [pscustomobject]@{
                Name       = $module.Name
                Scope      = $oneScope
                Version    = ConvertTo-DFModuleVersion -Version $module.Version -Prerelease $module.Prerelease
                Repository = $module.Repository
            }
        }
    }
}

function Find-DFModuleVersion {
    <#
    .SYNOPSIS
        Looks up the latest stable version of modules in a gallery. Tests replace this function.
    .DESCRIPTION
        A module the gallery doesn't list, or can't be asked about, has no
        result; -Verbose shows the reason. Previews are never returned.
    .PARAMETER Name
        Module names.
    .PARAMETER Repository
        The registered repository to ask. Omitted or empty: all of them, and the newest version found counts.
    .OUTPUTS
        PSCustomObject per module found: Name, Version (ConvertTo-DFModuleVersion's text), Repository (the one that has it).
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)][string[]]$Name, [string]$Repository)
    $repositoryArgs = if ($Repository) { @{ Repository = $Repository } } else { @{} }
    $found = [System.Collections.Generic.List[object]]::new()
    $problems = @()
    try {
        # SilentlyContinue: one name that fails must not stop the others. Added one by one, so
        # an error that does stop the lookup keeps what came before it.
        Microsoft.PowerShell.PSResourceGet\Find-PSResource -Name $Name @repositoryArgs -ErrorAction SilentlyContinue -ErrorVariable problems |
            Where-Object { $_.Version -and -not $_.Prerelease } |
            ForEach-Object { $found.Add([pscustomobject]@{ Name = $_.Name; Version = ConvertTo-DFModuleVersion -Version $_.Version; Repository = $_.Repository }) }
    } catch {
        Write-Verbose "DotForge: gallery lookup stopped: $($_.Exception.Message)"
    }
    foreach ($problem in $problems) { Write-Verbose "DotForge: gallery lookup: $problem" }
    foreach ($group in $found | Group-Object Name) { Select-DFNewestModuleVersion -InputObject $group.Group }
}
