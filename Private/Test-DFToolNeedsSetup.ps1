#Requires -Version 7.2

function Test-DFToolNeedsSetup {
    <#
    .SYNOPSIS
        Whether a tool has anything to set up. One that hasn't loads without an entry in the machine record.
    .DESCRIPTION
        Read from its record: folders to make, files to copy, notes, git and
        desktop settings, checks, program folders to look in, a place where you may
        already have data, or a setup script. A load asks this only for a tool that has no entry.
    .PARAMETER Tool
        A normalized tool record.
    .PARAMETER ToolsPath
        The folder of a record that has none of its own.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [string]$ToolsPath)
    if ($Tool.xdg?.method -eq 'env' -and @($Tool.xdg.dirs | Where-Object { $_ })) { return $true }
    if ($Tool.setup -and ($Tool.setup.seed -or $Tool.setup.deploy -or $Tool.setup.gitConfig -or @($Tool.setup.notes | Where-Object { $_ }))) { return $true }
    if (@($Tool.desktop).Count -or @($Tool.desktopPath).Count -or @($Tool.verify).Count -or @($Tool.programFolders).Count) { return $true }
    if (@(Get-DFToolRelocation -Tool $Tool | Where-Object { $_.Native -and @($_.Native.paths | Where-Object { $_ }) })) { return $true }
    $folder = Get-DFToolFolder -Tool $Tool -Default $ToolsPath
    [bool]($folder -and [IO.File]::Exists((Join-Path $folder "$($Tool.name).setup.ps1")))
}
