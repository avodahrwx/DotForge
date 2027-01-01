#Requires -Version 7.2

function Get-DFGroupDb {
    <#
    .SYNOPSIS
        Loads the predefined tool groups (data/groups.json), cached for the session.
    .DESCRIPTION
        Groups are DotForge-owned lists users request as +name in
        Start-DFSession's Tools and ExcludeTools. They are curated data kept in
        one file, a deliberate exception to the plugin rule against central
        tool-keyed lists (docs/plugin-architecture.md). tests/Groups.Tests.ps1
        checks that members exist and that groups don't nest.
    .PARAMETER Path
        Read this file instead of the shipped one. Not cached.
    .OUTPUTS
        System.Collections.Specialized.OrderedDictionary (case-insensitive):
        group name -> @{ Description; Tools }.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param([string]$Path)
    if (-not $Path -and $script:DFGroupDb) { return $script:DFGroupDb }
    $file = $Path ? $Path : (Join-Path $PSScriptRoot '..' 'data' 'groups.json')
    $db = [System.Collections.Specialized.OrderedDictionary]::new([System.StringComparer]::OrdinalIgnoreCase)
    $raw = Get-Content $file -Raw | ConvertFrom-Json
    foreach ($g in $raw.PSObject.Properties) {
        $db[$g.Name] = [pscustomobject]@{ Description = [string]$g.Value.description; Tools = [string[]]@($g.Value.tools) }
    }
    if (-not $Path) { $script:DFGroupDb = $db }
    $db
}

# The groups whose members are in the machine record, so they differ on each PC. They work in Tools only, and never install anything.
$script:DFRecordGroups = [ordered]@{
    manual  = 'Tools you installed by name on this PC (Install-DFTool <name>)'
    managed = 'Every tool DotForge manages on this PC, installed or adopted'
}

function Get-DFRecordGroup {
    <#
    .SYNOPSIS
        The groups that come from this PC's record: +manual and +managed.
    .OUTPUTS
        System.Collections.Specialized.OrderedDictionary, as Get-DFGroupDb: group name -> @{ Description; Tools }.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param()
    $groups = [System.Collections.Specialized.OrderedDictionary]::new([System.StringComparer]::OrdinalIgnoreCase)
    $groups['manual'] = [pscustomobject]@{ Description = $script:DFRecordGroups['manual']; Tools = [string[]]@(Get-DFManualTool) }
    $groups['managed'] = [pscustomobject]@{ Description = $script:DFRecordGroups['managed']; Tools = [string[]]@(Get-DFManagedTool) }
    $groups
}

function Test-DFRecordGroup {
    <#
    .SYNOPSIS
        Whether a Tools entry, or what requested a tool, is a group from the record (+manual, +managed).
    .PARAMETER Entry
        The entry, with its +.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([AllowEmptyString()][AllowNull()][string]$Entry)
    $Entry -and $Entry.StartsWith('+') -and $script:DFRecordGroups.Contains($Entry.Substring(1))
}
