#Requires -Version 7.2

# Two tools can come from one package: Microsoft's OpenSSH preview holds both the client (openssh) and the server (sshd).
# Uninstalling it takes both away, so whoever removes one asks here about the other.

function Get-DFSharedPackageTool {
    <#
    .SYNOPSIS
        The other tools that come from the same package as this one.
    .PARAMETER Tool
        The tool record.
    .PARAMETER ToolDb
        Every tool record.
    .PARAMETER Source
        Only this source. Omitted: any source.
    .OUTPUTS
        PSCustomObject[]: Tool records.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject[]])]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [Parameter(Mandatory)][hashtable]$ToolDb, [string]$Source)
    if (-not $Tool.packages) { return }
    $own = @{}
    foreach ($package in $Tool.packages.PSObject.Properties | Where-Object { -not $Source -or $_.Name -eq $Source }) { $own[$package.Name] = (Get-DFPackageRef $package.Value).Id }
    foreach ($other in $ToolDb.Values) {
        if ($other.name -eq $Tool.name -or -not $other.packages) { continue }
        foreach ($name in $own.Keys) {
            $id = (Get-DFPackageRef $other.packages.PSObject.Properties[$name]?.Value).Id
            if ($id -and $id -eq $own[$name]) { $other; break }
        }
    }
}

function Test-DFSharedPackageInUse {
    <#
    .SYNOPSIS
        Whether removing a package would take a tool away that you use: it is installed, and your config or DotForge's record asks for it, or its service runs.
    .PARAMETER Tool
        The tool record.
    .PARAMETER Dropped
        Tools you deleted from your config: the record still asks for them, but you don't.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [AllowEmptyCollection()][string[]]$Dropped = @())
    if (-not (Test-DFToolAvailable -Executable $Tool.executable -Type $Tool.type -Force)) { return $false }
    if ($Tool.setup?.service -and (Get-Service -Name $Tool.setup.service.name -ErrorAction Ignore).Status -eq 'Running') { return $true }
    if ($Tool.name -in $Dropped) { return $false }
    if ((Get-DFMachineRecordState).Tools?[$Tool.name]?['requestedBy']) { return $true }
    $Tool.name -in @(Resolve-DFRequestedTools -Tools @(Get-DFConfig Tools) -GroupDb (Get-DFGroupDb) -KnownTools @($Tool.name) 3>$null | ForEach-Object { $_.Name })
}
