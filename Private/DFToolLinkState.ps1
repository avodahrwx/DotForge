#Requires -Version 7.2

# This session's links per tool (read from the machine record when a tool loads, or set by its setup).
# Session state, so it lives in the core, not Shared/.

function Set-DFToolLinkState {
    <#
    .SYNOPSIS
        Records, for this session, a tool's links (registration reads them).
    .PARAMETER Name
        The tool.
    .PARAMETER Links
        Its ownership entry's links (key, path, target, made); empty when it has none.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Name, [AllowEmptyCollection()][object[]]$Links = @())
    if ($script:DFToolLinks -isnot [hashtable]) { $script:DFToolLinks = @{} }
    $script:DFToolLinks[$Name] = @($Links)
}

function Get-DFToolLinkedVar {
    <#
    .SYNOPSIS
        The variables of a tool that registration must not set: they point at linked existing data, or its program ignores them.
    .PARAMETER Name
        The tool.
    .OUTPUTS
        System.String[].
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param([Parameter(Mandatory)][string]$Name)
    $links = if ($script:DFToolLinks -is [hashtable]) { $script:DFToolLinks[$Name] }
    $locations = (Get-DFMachineRecordState).Tools?[$Name]?['locations']
    [string[]]@(
        $links | ForEach-Object { $_.key } | Where-Object { $_ -and $_ -cnotmatch '^\$\{' }
        if ($locations) { $locations.Keys | Where-Object { $locations[$_]['how'] -eq 'program' } }
    )
}

function Test-DFInLinkedPath {
    <#
    .SYNOPSIS
        Whether a path is a tool's linked XDG location or inside it (DotForge never writes there: it's the user's existing data).
    .PARAMETER Name
        The tool.
    .PARAMETER Path
        A canonical path.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][string]$Name, [Parameter(Mandatory)][string]$Path)
    if ($script:DFToolLinks -isnot [hashtable] -or -not $script:DFToolLinks.ContainsKey($Name)) { return $false }
    Test-DFPathInLink -Path $Path -Links @($script:DFToolLinks[$Name])
}

function Test-DFPathInLink {
    <#
    .SYNOPSIS
        Whether a path is one of the given linked XDG locations or inside one.
    .PARAMETER Path
        A canonical path.
    .PARAMETER Links
        Links, each with a path.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][string]$Path, [AllowEmptyCollection()][object[]]$Links = @())
    $sep = [IO.Path]::DirectorySeparatorChar
    foreach ($link in $Links) {
        if ($Path -eq $link.path -or $Path.StartsWith($link.path + $sep, [StringComparison]::OrdinalIgnoreCase)) { return $true }
    }
    $false
}
