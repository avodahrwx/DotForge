#Requires -Version 7.2

function Rename-DFOldCopy {
    <#
    .SYNOPSIS
        Moves a moved tool's old config out of the tool's way by renaming it next to where it was.
    .DESCRIPTION
        Renames it to <name>.dotforge-moved, or <name>.dotforge-moved-2, -3, ...
        when an earlier copy holds that name. Nothing is deleted and no window
        opens: the user deletes the renamed copy when satisfied. The rename
        fails cleanly when anything inside is in use.
    .PARAMETER Path
        The old location.
    .OUTPUTS
        System.String: the renamed copy's path. Throws when the rename fails.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Path)
    $copy = Get-DFOldCopyPath -Path $Path
    Rename-Item -LiteralPath $Path -NewName (Split-Path $copy -Leaf) -ErrorAction Stop
    $copy
}

function Get-DFOldCopyPath {
    <#
    .SYNOPSIS
        The first free name Rename-DFOldCopy would give a path.
    .PARAMETER Path
        The old location.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Path)
    $copy = "$Path.dotforge-moved"
    for ($n = 2; Test-Path -LiteralPath $copy; $n++) { $copy = "$Path.dotforge-moved-$n" }
    $copy
}
