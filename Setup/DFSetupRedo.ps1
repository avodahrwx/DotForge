#Requires -Version 7.2

# Install-DFTool -Redo: forget what the machine record lists but is gone, then set the tool up as usual.

function Get-DFSetupRedoEntry {
    <#
    .SYNOPSIS
        A tool's machine record entry as -Redo sees it: without what is gone, and as if its setup script hadn't run.
    .DESCRIPTION
        What is still there stays recorded, so it's neither made again nor
        taken for yours. A default config file you renamed counts as gone.
        Changes nothing: the result is a copy.
    .PARAMETER Tool
        The tool record.
    .PARAMETER Entry
        Its entry.
    .PARAMETER ToolsPath
        The folder of a record that has none of its own.
    .OUTPUTS
        System.Collections.Specialized.OrderedDictionary.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [Parameter(Mandatory)][System.Collections.IDictionary]$Entry, [string]$ToolsPath)
    $redo = [ordered]@{}
    foreach ($field in $Entry.Keys) { $redo[$field] = $Entry[$field] }
    if ($Entry['artifacts']) {
        $redo['artifacts'] = @(foreach ($artifact in $Entry['artifacts']) {
            if (-not $artifact) { continue }
            switch ($artifact['type']) {
                'seed' { if (Test-Path -LiteralPath $artifact['path']) { $artifact } }
                'link' {
                    if ((Get-DFToolLinkTarget $artifact['path']) -or (Test-Path -LiteralPath $artifact['path'])) { $artifact; break }
                    $again = [ordered]@{}
                    foreach ($field in $artifact.Keys) { $again[$field] = $artifact[$field] }
                    $again['made'] = $false
                    $again
                }
                'desktopVariable' { if (Get-DFDesktopEnvValue -Name $artifact['name']) { $artifact } }
                'desktopPath' { if ((Find-DFDesktopPathSegment -Value "$(Get-DFUserPathValue)" -Folder $artifact['entry'] -AsWritten) -ge 0) { $artifact } }
                default { $artifact }
            }
        })
    }
    if ((Get-DFSetupScriptPath -Tool $Tool -ToolsPath $ToolsPath) -and $Tool.name -notin @(Get-DFConfig SkipSetup)) { $redo.Remove('setupAt') }
    $redo
}

function Reset-DFSetupEntry {
    <#
    .SYNOPSIS
        Writes Get-DFSetupRedoEntry's view to the machine record. Runs after Start-DFSetupUndo, so a failure brings the old entry back.
    .PARAMETER Tool
        The tool record.
    .PARAMETER ToolsPath
        The folder of a record that has none of its own.
    .OUTPUTS
        None. Throws when the machine record can't be changed.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Invoke-DFToolSetupPlan stops before this with -WhatIf.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [string]$ToolsPath)
    Update-DFMachineRecord {
        param([hashtable]$Tools)
        $entry = Get-DFMachineRecordEntry -Tools $Tools -Name $Tool.name
        $redo = Get-DFSetupRedoEntry -Tool $Tool -Entry $entry -ToolsPath $ToolsPath
        if ($redo.Contains('artifacts')) { $entry['artifacts'] = $redo['artifacts'] }
        if (-not $redo.Contains('setupAt')) { $entry.Remove('setupAt') }
    }
}
