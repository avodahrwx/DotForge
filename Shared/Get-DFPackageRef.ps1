#Requires -Version 7.2

function Get-DFPackageRef {
    <#
    .SYNOPSIS
        Reads one packages value: a plain id, or { id, feed, options, note, unless }.
    .DESCRIPTION
        A tool's packages map is keyed by source (a system manager or a
        registry). Each value is the package id in that source's default feed,
        or an object naming a feed the manager may have to add first:
        { "id": "ps-dotenv", "feed": { "name": "insomnia", "url": "https://..." } }.
        options are extra arguments for this package's install command, and note
        is a line the install plan shows when it comes from this source. unless
        is { path, reason }: with that file on the PC, the package can't be used.
        Every reader of packages goes through this, so a feed object is never
        stringified.
    .PARAMETER Value
        The packages value.
    .OUTPUTS
        PSCustomObject with Id, Feed ($null, or { name; url }), Options (string[]), Note and Unless; nothing for an empty value.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Position = 0)][AllowNull()][AllowEmptyString()][object]$Value)
    if ($null -eq $Value -or ($Value -is [string] -and -not $Value)) { return }
    if ($Value -is [string]) { return [pscustomobject]@{ Id = $Value; Feed = $null; Options = [string[]]@(); Note = ''; Unless = $null } }
    [pscustomobject]@{
        Id      = [string]$Value.PSObject.Properties['id']?.Value
        Feed    = $Value.PSObject.Properties['feed']?.Value
        Options = [string[]]@($Value.PSObject.Properties['options']?.Value | Where-Object { $_ })
        Note    = [string]$Value.PSObject.Properties['note']?.Value
        Unless  = $Value.PSObject.Properties['unless']?.Value
    }
}
