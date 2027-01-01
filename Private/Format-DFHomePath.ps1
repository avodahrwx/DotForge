#Requires -Version 7.2

function Format-DFHomePath {
    <#
    .SYNOPSIS
        A path to show, with the home folder written as ~.
    .PARAMETER Path
        A canonical path.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Path)
    $home_ = $HOME + [IO.Path]::DirectorySeparatorChar
    if ($Path.StartsWith($home_, [StringComparison]::OrdinalIgnoreCase)) { '~' + $Path.Substring($HOME.Length) } else { $Path }
}
