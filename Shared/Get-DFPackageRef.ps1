#Requires -Version 7.2

function Get-DFPackageRef {
    <#
    .SYNOPSIS
        Reads one packages value: a plain id, or { id, feed, options, note, unless, onlyNamed, with, overlaps }.
    .DESCRIPTION
        A tool's packages map is keyed by source (a system manager or a
        registry). Each value is the package id in that source's default feed,
        or an object naming a feed the manager may have to add first:
        { "id": "ps-dotenv", "feed": { "name": "insomnia", "url": "https://..." } }.
        options are extra arguments for this package's install command, and note
        is a line the install plan shows when it comes from this source. unless
        is { path, reason }, or a list of them: with that file on the PC, the
        package can't be used. onlyNamed: used only when you name its source
        for the tool. with lists the tools the package brings along. overlaps
        lists other packages of that source that hold the same program.
        Every reader of packages goes through this, so a feed object is never
        stringified.
    .PARAMETER Value
        The packages value.
    .OUTPUTS
        PSCustomObject with Id, Feed ($null, or { name; url }), Options (string[]), Note, Unless (a list), OnlyNamed, With and Overlaps (string[]); nothing for an empty value.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Position = 0)][AllowNull()][AllowEmptyString()][object]$Value)
    if ($null -eq $Value -or ($Value -is [string] -and -not $Value)) { return }
    if ($Value -is [string]) { return [pscustomobject]@{ Id = $Value; Feed = $null; Options = [string[]]@(); Note = ''; Unless = [object[]]@(); OnlyNamed = $false; With = [string[]]@(); Overlaps = [string[]]@() } }
    [pscustomobject]@{
        Id      = [string]$Value.PSObject.Properties['id']?.Value
        Feed    = $Value.PSObject.Properties['feed']?.Value
        Options = [string[]]@($Value.PSObject.Properties['options']?.Value | Where-Object { $_ })
        Note    = [string]$Value.PSObject.Properties['note']?.Value
        Unless  = [object[]]@($Value.PSObject.Properties['unless']?.Value | Where-Object { $_ })
        OnlyNamed = [bool]$Value.PSObject.Properties['onlyNamed']?.Value
        With    = [string[]]@($Value.PSObject.Properties['with']?.Value | Where-Object { $_ })
        Overlaps = [string[]]@($Value.PSObject.Properties['overlaps']?.Value | Where-Object { $_ })
    }
}
