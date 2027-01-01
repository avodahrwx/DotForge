#Requires -Version 7.2

# What a setup script downloads (setup.downloads in a tool record), and whether it's needed.

function Get-DFSetupDownload {
    <#
    .SYNOPSIS
        What setting a tool up would download, in words. Nothing when it downloads nothing, or has it already.
    .PARAMETER Tool
        A normalized tool record.
    .PARAMETER Links
        The links its plan makes: what is behind one of them counts as there.
    .OUTPUTS
        System.String.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', 'DFCurrentTool', Justification = 'Get-DFToolLocation reads it, for a tool that isn''t loaded.')]
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [AllowEmptyCollection()][object[]]$Links = @())
    if (-not (Test-DFSetupMayDownload -Tool $Tool)) { return }
    $download = $Tool.setup.downloads
    # ${VARIABLE}/rest: one of the tool's own folders, as it's used on this PC.
    $null = $download.unless -cmatch '^\$\{(?<key>\w+)\}[\\/]?(?<rest>.*)$'
    $key, $rest = $Matches['key'], $Matches['rest']
    $DFCurrentTool = $Tool
    $link = $Links | Where-Object { $_.key -eq $key } | Select-Object -First 1
    $folder = if ($link) { $link.target } else { Get-DFToolLocation -Name $Tool.name -Key $key }
    if (-not $folder -or -not (Test-DFHasContent -Path (Join-Path $folder $rest))) { $download.what }
}

function Test-DFHasContent {
    <#
    .SYNOPSIS
        Whether a file that isn't empty is there, or a folder with a file somewhere in it.
    .PARAMETER Path
        The file or folder.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][string]$Path)
    if ([IO.File]::Exists($Path)) { return [IO.FileInfo]::new($Path).Length -gt 0 }
    if (-not [IO.Directory]::Exists($Path)) { return $false }
    foreach ($file in [IO.Directory]::EnumerateFiles($Path, '*', [IO.SearchOption]::AllDirectories)) { return [bool]$file }
    $false
}

function Request-DFSetupDownload {
    <#
    .SYNOPSIS
        For a setup script: whether to download what its record's setup.downloads names. Call it before any download.
    .DESCRIPTION
        $false when it's there already. While tools are adopted nothing may be
        downloaded: then it throws, and the setup is undone like any other that
        fails. So it holds when something disappears after the plan was made.
    .PARAMETER Tool
        The tool record: $DFCurrentTool in a setup script.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][pscustomobject]$Tool)
    $what = Get-DFSetupDownload -Tool $Tool
    if (-not $what) { return $false }
    if (Test-DFLocalOnly) { throw "its setup needs a download: $what. Install-DFTool $($Tool.name) downloads it" }
    $true
}
