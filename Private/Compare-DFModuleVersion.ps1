#Requires -Version 7.2

function ConvertTo-DFModuleVersion {
    <#
    .SYNOPSIS
        Writes a module version the way the PowerShell Gallery does: three numbers, a fourth only when it isn't 0, then any preview label.
    .DESCRIPTION
        PSResourceGet gives a version and its preview label apart, and the same
        release as 1.2, 1.2.0 or 1.2.0.0, which [version] calls different.
    .PARAMETER Version
        The version numbers.
    .PARAMETER Prerelease
        The preview label (beta1), or nothing for a stable release.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][version]$Version, [string]$Prerelease)
    $text = '{0}.{1}.{2}' -f $Version.Major, $Version.Minor, [Math]::Max($Version.Build, 0)
    if ($Version.Revision -gt 0) { $text += ".$($Version.Revision)" }
    if ($Prerelease) { $text += "-$Prerelease" }
    $text
}

function Compare-DFModuleVersion {
    <#
    .SYNOPSIS
        Compares two module versions, previews included: 1 when Left is newer, -1 when it is older, 0 when they are the same.
    .DESCRIPTION
        The gallery's own order. A preview comes before its stable release.
        Preview labels compare part by part between dots: numbers by value,
        and before text; text without regard to letter case; and a label that
        only adds parts is newer. [semver] can't do this: it refuses a fourth number.
    .PARAMETER Left
        A version such as 1.2.0, 1.2.3.4 or 2.0.0-beta1.
    .PARAMETER Right
        The version to compare it with.
    .OUTPUTS
        System.Int32.
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param([Parameter(Mandatory)][string]$Left, [Parameter(Mandatory)][string]$Right)
    $leftNumbers, $leftLabel = $Left -split '-', 2
    $rightNumbers, $rightLabel = $Right -split '-', 2
    # Both through ConvertTo-DFModuleVersion, so 1.2 and 1.2.0.0 are equal; a missing fourth number is -1, below any other.
    $order = ([version](ConvertTo-DFModuleVersion $leftNumbers)).CompareTo([version](ConvertTo-DFModuleVersion $rightNumbers))
    if ($order) { return [Math]::Sign($order) }
    if (-not $leftLabel -or -not $rightLabel) { return [int][bool]$rightLabel - [int][bool]$leftLabel }

    $leftParts = @($leftLabel -split '\.')
    $rightParts = @($rightLabel -split '\.')
    for ($n = 0; $n -lt [Math]::Min($leftParts.Count, $rightParts.Count); $n++) {
        $leftIsNumber = $leftParts[$n] -match '^[0-9]+$'
        $rightIsNumber = $rightParts[$n] -match '^[0-9]+$'
        $order = if ($leftIsNumber -and $rightIsNumber) { ([bigint]::Parse($leftParts[$n])).CompareTo([bigint]::Parse($rightParts[$n])) }
        elseif ($leftIsNumber -ne $rightIsNumber) { [int]$rightIsNumber - [int]$leftIsNumber }
        else { [string]::Compare($leftParts[$n], $rightParts[$n], [StringComparison]::OrdinalIgnoreCase) }
        if ($order) { return [Math]::Sign($order) }
    }
    [Math]::Sign($leftParts.Count - $rightParts.Count)
}

function Select-DFNewestModuleVersion {
    <#
    .SYNOPSIS
        Returns the object with the newest Version (Compare-DFModuleVersion's order).
    .PARAMETER InputObject
        Objects with a Version property, such as Get-DFInstalledModule's.
    .OUTPUTS
        One of the objects.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][object[]]$InputObject)
    $newest = $InputObject[0]
    foreach ($candidate in $InputObject) {
        if ((Compare-DFModuleVersion -Left $candidate.Version -Right $newest.Version) -gt 0) { $newest = $candidate }
    }
    $newest
}
