#Requires -Version 7.2

function Get-DFWindowsInstalled {
    <#
    .SYNOPSIS
        Lists the optional features Windows has installed.
    .DESCRIPTION
        Reads Windows' own list of them in the registry, because DISM needs
        administrator rights even to list them. Each feature has a package per
        version; it is installed when one of those is, or will be after the
        next restart.
    .PARAMETER Manager
        The windows manager tool record.
    .EXAMPLE
        Get-DFWindowsInstalled -Manager $manager

        Returns the installed features' names, such as OpenSSH.Client~~~~0.0.1.0.
    .OUTPUTS
        PSCustomObject with Id, Installed, and Available.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Manager', Justification = 'Every list function gets the manager record.')]
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)][pscustomobject]$Manager)
    foreach ($package in Get-DFWindowsFeaturePackage | Where-Object { $_.State -ge 0x60 } | Group-Object Id) {   # 0x60: installed after a restart; 0x70: installed; 0x80: part of Windows
        $version = $package.Group | ForEach-Object { [version](($_.Package -split '~')[-1]) } | Sort-Object -Descending | Select-Object -First 1
        [pscustomobject]@{ Id = $package.Name; Installed = "$version"; Available = $null }
    }
}

function Get-DFWindowsFeaturePackage {
    <#
    .SYNOPSIS
        Every package of every optional feature Windows knows, with its state.
    .EXAMPLE
        Get-DFWindowsFeaturePackage

        Returns one row per package.
    .OUTPUTS
        PSCustomObject with Id, Package and State.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param()
    $root = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing'
    foreach ($feature in Get-ChildItem -LiteralPath "$root\CapabilityIndex" -ErrorAction Stop) {
        foreach ($package in $feature.Property) {
            $key = Get-Item -LiteralPath "$root\Packages\$package" -ErrorAction Ignore
            if ($key) { [pscustomobject]@{ Id = "$($feature.GetValue($package))"; Package = $package; State = [int]$key.GetValue('CurrentState', 0) } }
        }
    }
}
