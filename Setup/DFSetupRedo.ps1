#Requires -Version 7.2

# Install-DFTool -Redo: forget what the machine record lists but is gone, then set the tool up as usual.

function Get-DFSetupRedoEntry {
    <#
    .SYNOPSIS
        A tool's machine record entry as -Redo sees it: without what is gone, and as if its setup script hadn't run.
    .DESCRIPTION
        What is still there stays recorded, so it's neither made again nor
        taken for yours. A default config file you renamed counts as gone,
        and so does a desktop variable that an update changed. Two extra
        fields say more: restore (each desktop setting to put back -> the value
        it has now), unlink ({ Path, Target } of its own links whose data is gone)
        and lost (the same for links DotForge didn't make, or may not have).
        Changes nothing: the result is a copy.

        With -Repair only the given pieces count as gone. Everything else, such
        as a file you deleted, stays recorded, and so does the setup script's run.
    .PARAMETER Tool
        The tool record.
    .PARAMETER Entry
        Its entry.
    .PARAMETER Repair
        The pieces an update broke (Get-DFUpdateDamage).
    .PARAMETER ToolsPath
        The folder of a record that has none of its own.
    .OUTPUTS
        System.Collections.Specialized.OrderedDictionary.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [Parameter(Mandatory)][System.Collections.IDictionary]$Entry, [AllowNull()][object[]]$Repair, [string]$ToolsPath)
    $repairing = $null -ne $Repair
    $redo = [ordered]@{}
    foreach ($field in $Entry.Keys) { $redo[$field] = $Entry[$field] }
    $missing = @{}
    foreach ($piece in $(if ($repairing) { $Repair } else { Get-DFMissingPiece -Tool $Tool -Entry $Entry })) { $missing["$($piece.Type)|$($piece.Key)"] = $piece }
    $changed = @($(if ($repairing) { $Repair } else { Get-DFUpdateDamage -Tool $Tool -Entry $Entry -Piece @($missing.Values) }) | Where-Object Problem -eq 'changed' | ForEach-Object { $_.Key })
    $restore = [ordered]@{}
    $dataGone = $false
    $unlink = [System.Collections.Generic.List[object]]::new()
    $lost = [System.Collections.Generic.List[object]]::new()
    if ($Entry['artifacts']) {
        $redo['artifacts'] = @(foreach ($artifact in $Entry['artifacts']) {
            if (-not $artifact) { continue }
            $key = Get-DFArtifactKey -Artifact $artifact
            if ($artifact['type'] -eq 'seed') { if ($repairing -or (Test-Path -LiteralPath $key)) { $artifact }; continue }
            if (-not $repairing -and $artifact['type'] -eq 'link' -and (Test-DFPathGone $artifact['target'])) {
                # The data it led to is gone, so the tool starts again in the XDG folder.
                if ((Get-DFToolLinkTarget $key) -eq $artifact['target']) { $(if ((Get-DFPieceOrigin -Artifact $artifact) -eq 'Made') { , $unlink } else { , $lost }).Add([pscustomobject]@{ Path = $key; Target = $artifact['target'] }) }
                $dataGone = $true
                $redo['locations'] = Get-DFFieldCopy -Table $redo['locations'] -Without $artifact['key']
                continue
            }
            $piece = $missing["$($artifact['type'])|$key"]
            if (-not $piece -or $piece.Problem -eq 'replaced') { $artifact; continue }
            # One that names a program that is gone stays recorded: that says the value is DotForge's to correct.
            if ($artifact['type'] -eq 'gitConfig') { if ($piece.Problem -ne 'gone') { $artifact }; continue }
            if ($artifact['type'] -eq 'link') {
                $again = Get-DFFieldCopy -Table $artifact
                $again['made'] = $false
                $again
            } elseif ($artifact['type'] -like 'desktop*') {
                # A variable with another value is put back only when an update changed it: else it's yours.
                if ($piece.Problem -eq 'changed' -and $key -notin $changed) { $artifact; continue }
                $restore[$key] = $piece.Current
            }
        })
    }
    # A role's git settings are looked at from the start again.
    if (-not $repairing) { $redo.Remove('gitRoles') }
    if ($dataGone -and -not @($redo['artifacts'] | Where-Object { $_ -and $_['type'] -eq 'link' })) { $redo['choice'] = 'Fresh' }
    if ($restore.Count) { $redo['restore'] = $restore }
    if ($unlink.Count) { $redo['unlink'] = $unlink.ToArray() }
    if ($lost.Count) { $redo['lost'] = $lost.ToArray() }
    if (-not $repairing -and (Get-DFSetupScriptPath -Tool $Tool -ToolsPath $ToolsPath) -and $Tool.name -notin @(Get-DFConfig SkipSetup)) { $redo.Remove('setupAt') }
    $redo
}

function Get-DFFieldCopy {
    <#
    .SYNOPSIS
        A copy of a record table, so a change to it doesn't reach the record.
    .PARAMETER Table
        The table; none gives an empty copy.
    .PARAMETER Without
        A field to leave out.
    .OUTPUTS
        System.Collections.Specialized.OrderedDictionary.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param([AllowNull()][System.Collections.IDictionary]$Table, [string]$Without)
    $copy = [ordered]@{}
    if ($Table) { foreach ($field in $Table.Keys) { if ($field -ne $Without) { $copy[$field] = $Table[$field] } } }
    $copy
}

function Reset-DFSetupEntry {
    <#
    .SYNOPSIS
        Writes Get-DFSetupRedoEntry's view to the machine record. Runs after Start-DFSetupUndo, so a failure brings the old entry back.
    .DESCRIPTION
        Also corrects this shell: one that started after an update changed a
        variable has the update's value, which would pass for yours.
    .PARAMETER Tool
        The tool record.
    .PARAMETER Repair
        See Get-DFSetupRedoEntry.
    .PARAMETER ToolsPath
        The folder of a record that has none of its own.
    .OUTPUTS
        None. Throws when the machine record can't be changed.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Invoke-DFToolSetupPlan stops before this with -WhatIf.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [AllowNull()][object[]]$Repair, [string]$ToolsPath)
    Update-DFMachineRecord {
        param([hashtable]$Tools)
        $entry = Get-DFMachineRecordEntry -Tools $Tools -Name $Tool.name
        $redo = Get-DFSetupRedoEntry -Tool $Tool -Entry $entry -Repair $Repair -ToolsPath $ToolsPath
        foreach ($field in 'artifacts', 'choice', 'locations', 'restore') { if ($redo.Contains($field)) { $entry[$field] = $redo[$field] } }
        foreach ($field in 'setupAt', 'gitRoles') { if (-not $redo.Contains($field)) { $entry.Remove($field) } }
    }
    $restore = (Get-DFSetupEntry -Name $Tool.name)['restore']
    if (-not $restore) { return }
    foreach ($want in Get-DFDesktopEnvExpected -Tool $Tool) {
        $changedTo = $restore[$want.Name]
        if (-not $changedTo -or [Environment]::GetEnvironmentVariable($want.Name, 'Process') -ne (Expand-DFDesktopEnvValue -Value $changedTo)) { continue }
        [Environment]::SetEnvironmentVariable($want.Name, $want.Value, 'Process')
        Set-DFEnv -Name $want.Name -Value $want.Value -Tool $Tool.name
    }
}
