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
