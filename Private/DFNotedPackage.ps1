#Requires -Version 7.2

# The package DotForge noted when it installed a tool (package in the machine record, next to source): its id, and its feed when it has one.
# It's written once, with the installation, and never filled in from a tool record later: that one can name another package by then.

function Get-DFPackageListId {
    <#
    .SYNOPSIS
        The names a package manager can list a package under: its id, and the id with its feed.
    .PARAMETER Id
        The package's id.
    .PARAMETER Feed
        The name of its feed, if it has one (a scoop bucket).
    .PARAMETER Block
        The manager's installs block, whose feeds.id forms the second one.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([AllowEmptyString()][AllowNull()][string]$Id, [AllowEmptyString()][AllowNull()][string]$Feed, [AllowNull()][pscustomobject]$Block)
    if (-not $Id) { return }
    $Id
    if ($Feed -and ${Block}?.feeds) { $Block.feeds.id.Replace('{feed}', $Feed).Replace('{id}', $Id) }
}

function Test-DFNotedPackage {
    <#
    .SYNOPSIS
        Whether what a package manager lists is the package DotForge noted when it installed a tool.
    .PARAMETER Entry
        The tool's machine record entry.
    .PARAMETER Found
        Find-DFToolSource's result.
    .OUTPUTS
        System.Boolean. $false for a manager that can't list what it has, and for a note without a package.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([AllowNull()][System.Collections.IDictionary]$Entry, [Parameter(Mandatory)][pscustomobject]$Found)
    $noted = ${Entry}?['package']
    if (-not $noted -or -not $Found.Manager -or -not $Found.Installed -or $Found.Source -ne $Entry['source']) { return $false }
    # A list that names the feed has to name the noted one.
    $feed = $Found.PSObject.Properties['Feed']?.Value
    if ($feed -and $noted['feed'] -and $feed -ne $noted['feed']) { return $false }
    $Found.Id -in @(Get-DFPackageListId -Id $noted['id'] -Feed $noted['feed'] -Block $Found.Block)
}

function Format-DFNotedPackage {
    <#
    .SYNOPSIS
        Where DotForge installed a tool from, as shown to a person: "scoop (bat)", or "scoop" when the package wasn't noted.
    .PARAMETER Entry
        The tool's machine record entry.
    .OUTPUTS
        System.String; empty when DotForge didn't install it.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([AllowNull()][System.Collections.IDictionary]$Entry)
    $source = ${Entry}?['source']
    if (-not $source) { return '' }
    $package = $Entry['package']
    if (-not ${package}?['id']) { return "$source" }
    "$source ($($package['id'])$(if ($package['feed']) { " from $($package['feed'])" }))"
}
