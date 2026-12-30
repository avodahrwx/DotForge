#Requires -Version 7.2

# After an update that DotForge ran: puts back what the update broke of DotForge's, and reports what it
# changed of yours. See docs/superpowers/specs/2026-12-24-tool-setup-design.md ("After an update").

function Start-DFUpdateCheck {
    <#
    .SYNOPSIS
        Notes how things are just before an update, so that afterwards only what the update did counts.
    .DESCRIPTION
        Records which of DotForge's pieces are missing already: those are your
        doing and stay gone.
    .PARAMETER Tool
        The records of the tools about to be updated.
    .OUTPUTS
        pscustomobject: Variables (your user environment) and Files (Get-DFOwnFileState per tool), for
        Complete-DFUpdateCheck. Nothing, with a warning, when the machine record can't be used.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Update-DFTool stops before this with -WhatIf.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject[]]$Tool)
    $ConfirmPreference = 'None'   # Update-DFTool -Confirm asked already
    $why = if ($null -eq (Get-DFMachineRecordState).Tools) { Get-DFMachineRecordError } else {
        try { Update-DFSeenProgram -Tool $Tool } catch { $_.Exception.Message }
    }
    if ($why) { Write-Warning "DotForge: $why. The tools are updated, but what the update did to their setup wasn't checked."; return }
    $files = @{}
    foreach ($item in $Tool) { $files[$item.name] = Get-DFOwnFileState -Entry (Get-DFSetupEntry -Name $item.name) }
    [pscustomobject]@{ Variables = Get-DFUserVariable; Files = $files }
}

function Complete-DFUpdateCheck {
    <#
    .SYNOPSIS
        Compares with Start-DFUpdateCheck: repairs what is DotForge's, reports what is yours, and says which tools need action.
    .PARAMETER Check
        Start-DFUpdateCheck's result.
    .PARAMETER Tool
        The records of the tools that were updated.
    .PARAMETER Failed
        The names of those whose update failed.
    .PARAMETER ToolsPath
        The folder of a record that has none of its own.
    .OUTPUTS
        None. One line per tool, only when there is something to say.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'Console text of Update-DFTool.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][pscustomobject]$Check,
        [Parameter(Mandatory)][pscustomobject[]]$Tool,
        [AllowEmptyCollection()][string[]]$Failed = @(),
        [string]$ToolsPath
    )
    $ConfirmPreference = 'None'
    # Before any repair: what the update itself did to your files.
    $after = @{}
    foreach ($item in $Tool) { foreach ($path in $Check.Files[$item.name].Keys) { $after[$path] = if (-not (Test-DFPathGone $path)) { (Get-FileHash -LiteralPath $path -ErrorAction Ignore)?.Hash ?? $Check.Files[$item.name][$path].Hash } } }
    Start-DFSetupRun
    try {
        $whole = @(foreach ($item in $Tool | Where-Object { Test-DFSetupFinished -Entry (Get-DFSetupEntry -Name $_.name) }) {
            $damage = @(Get-DFUpdateDamage -Tool $item -Entry (Get-DFSetupEntry -Name $item.name) -Updated)
            if ($damage) { Repair-DFUpdatedTool -Tool $item -Damage $damage -UpdateFailed:($item.name -in $Failed) -ToolsPath $ToolsPath } else { $item }
        })
        try { if ($whole) { Update-DFSeenProgram -Tool $whole } } catch { Write-Warning "DotForge: couldn't record the updated programs ($($_.Exception.Message))." }
        Write-DFUpdateNeed -Tool $Tool
        Write-DFSetupFailure
    } finally { Stop-DFSetupRun }
    $ownFiles = @(foreach ($item in $Tool) { Get-DFOwnFileNote -Name $item.name -Before $Check.Files[$item.name] -After $after })
    foreach ($line in $ownFiles + @(Get-DFOwnVariableNote -Before $Check.Variables)) { if ($line) { Write-Host $line } }
}

function Update-DFSeenProgram {
    <#
    .SYNOPSIS
        Records the program of each tool as it is now, and which of DotForge's pieces are missing (Set-DFEntrySeen), in one write.
    .PARAMETER Tool
        Tool records. One without such pieces, or not set up, is left out.
    .OUTPUTS
        None. Throws when the machine record can't be changed.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Update-DFTool stops before this with -WhatIf.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject[]]$Tool)
    $checked = @($Tool | Where-Object { $entry = Get-DFSetupEntry -Name $_.name; (Test-DFSetupFinished -Entry $entry) -and (Test-DFEntryPiece -Entry $entry) })
    if (-not $checked) { return }
    Update-DFMachineRecord {
        param([hashtable]$Tools)
        foreach ($item in $checked) { if ($Tools.ContainsKey($item.name)) { Set-DFEntrySeen -Entry $Tools[$item.name] -Tool $item } }
    }
}

function Repair-DFUpdatedTool {
    <#
    .SYNOPSIS
        Puts back the pieces an update broke, with setup's own steps, and says so. A repair that fails is backed out.
    .PARAMETER Tool
        The tool record.
    .PARAMETER Damage
        Get-DFUpdateDamage's result.
    .PARAMETER UpdateFailed
        The update itself failed.
    .PARAMETER ToolsPath
        The folder of a record that has none of its own.
    .OUTPUTS
        None.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'Console text of Update-DFTool.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [Parameter(Mandatory)][object[]]$Damage, [switch]$UpdateFailed, [string]$ToolsPath)
    $entry = Get-DFSetupEntry -Name $Tool.name
    $targets = @{}
    foreach ($artifact in $entry['artifacts']) { if ($artifact -and $artifact['type'] -eq 'link') { $targets[$artifact['path']] = $artifact['target'] } }
    # Not a link whose place holds files now, or whose data is gone: that needs you.
    $fixable = @($Damage | Where-Object { $_.Problem -ne 'replaced' -and -not ($_.Type -eq 'link' -and (Test-DFPathGone $targets[$_.Key])) })
    $fixed = @(if ($fixable) {
        $run = Invoke-DFToolSetupPlan -Tool $Tool -Plan (Get-DFToolSetupPlan -Tool $Tool -Repair $fixable -ToolsPath $ToolsPath) -ToolsPath $ToolsPath
        if ($run.Report) { return }   # Write-DFSetupFailure says everything
        if ($run.Reason) { Write-Host "$($Tool.name): the update broke its setup, and it couldn't be put back: $($run.Reason). Then run: Install-DFTool $($Tool.name) -Redo" -ForegroundColor Yellow; return }
        $still = @(Get-DFMissingPiece -Tool $Tool -Entry (Get-DFSetupEntry -Name $Tool.name) | ForEach-Object Key)
        $fixable | Where-Object Key -notin $still
    })
    if ($fixed) { Write-Host (Format-DFUpdateRepair -Tool $Tool -Piece $fixed -Target $targets -UpdateFailed:$UpdateFailed) }
    $left = @($Damage | Where-Object Key -notin @($fixed | ForEach-Object Key))
    if ($left) { foreach ($note in Get-DFToolPieceNote -Tool $Tool -Entry $entry -Piece $left) { Write-Host "$($Tool.name): $note" -ForegroundColor Yellow } }
}

function Format-DFUpdateRepair {
    <#
    .SYNOPSIS
        One line that says what an update broke and that it's back.
    .PARAMETER Tool
        The tool record.
    .PARAMETER Piece
        The pieces that were put back.
    .PARAMETER Target
        Link -> what it leads to.
    .PARAMETER UpdateFailed
        The update itself failed.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [Parameter(Mandatory)][object[]]$Piece, [hashtable]$Target = @{}, [switch]$UpdateFailed)
    $values = @{}
    foreach ($want in Get-DFDesktopEnvExpected -Tool $Tool) { $values[$want.Name] = Format-DFHomePath $want.Value }
    $files = @($Piece | Where-Object Type -eq 'deployed')
    $parts = @(
        if ($files.Count -eq 1) { "removed $(Format-DFHomePath $files[0].Key), which DotForge made; it's back." }
        elseif ($files) { "removed $($files.Count) files DotForge made; they're back." }
        foreach ($item in $Piece) {
            switch ($item.Type) {
                'link' { "removed the link $(Format-DFHomePath $item.Key) to your $(Format-DFHomePath $Target[$item.Key]); it's back." }
                'desktopVariable' { "$(if ($item.Problem -eq 'gone') { 'removed' } else { 'changed' }) $($item.Key) for desktop apps; it's $($values[$item.Key]) again." }
                'desktopPath' { "removed $(Format-DFHomePath $item.Key) from the user Path; it's back." }
            }
        }
    )
    $start = if ($UpdateFailed) { "$($Tool.name)'s update failed, but it" } else { "$($Tool.name) was updated. The update" }
    "$start $($parts -join ' It also ')"
}

function Write-DFUpdateNeed {
    <#
    .SYNOPSIS
        Tests the checks of the updated tools, records the result, and names each tool that needs action.
    .PARAMETER Tool
        The tool records.
    .OUTPUTS
        None.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'Console text of Update-DFTool.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject[]]$Tool)
    $db = @{}
    foreach ($item in $Tool) { $db[$item.name] = $item }
    $rows = @(foreach ($item in $Tool) { if (Test-DFSetupFinished -Entry (Get-DFSetupEntry -Name $item.name)) { [pscustomobject]@{ Tool = $item.name; Result = 'Ready'; Detail = '' } } })
    Set-DFSetupCheckResult -Result $rows -ToolDb $db
    foreach ($row in $rows | Where-Object Result -eq 'NeedsAction') { Write-Host "$($row.Tool) needs action: $($row.Detail)." -ForegroundColor Yellow }
}

function Get-DFOwnFileState {
    <#
    .SYNOPSIS
        The files of yours in a tool's record that exist: its default config files, and copies of DotForge's files you edited.
    .PARAMETER Entry
        Its machine record entry.
    .OUTPUTS
        System.Collections.Hashtable: path -> { Hash; Edited }.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Entry)
    $files = @{}
    foreach ($artifact in $Entry['artifacts']) {
        if (-not $artifact -or $artifact['type'] -notin 'seed', 'deployed') { continue }
        $hash = (Get-FileHash -LiteralPath $artifact['path'] -ErrorAction Ignore)?.Hash
        $edited = $artifact['type'] -eq 'deployed'
        if ($hash -and -not ($edited -and $hash -eq $artifact['hash'])) { $files[$artifact['path']] = [pscustomobject]@{ Hash = $hash; Edited = $edited } }
    }
    $files
}

function Get-DFOwnFileNote {
    <#
    .SYNOPSIS
        A line for each file of yours that an update changed or removed.
    .PARAMETER Name
        The tool.
    .PARAMETER Before
        Get-DFOwnFileState's result from before the update.
    .PARAMETER After
        Path -> hash right after it, before any repair; empty when the file was gone.
    .OUTPUTS
        System.String per file.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Name, [Parameter(Mandatory)][hashtable]$Before, [Parameter(Mandatory)][hashtable]$After)
    foreach ($path in $Before.Keys | Sort-Object) {
        if ($After[$path] -eq $Before[$path].Hash) { continue }
        $what = "your $(if ($Before[$path].Edited) { 'edited ' })$(Format-DFHomePath $path)"
        if ($After[$path]) { "$Name's update changed $what. DotForge left it."; continue }
        $replaced = $Before[$path].Edited -and (Test-Path -LiteralPath $path)
        "$Name's update removed $what.$(if ($replaced) { " DotForge's own copy is there now." } else { ' DotForge left it.' })"
    }
}

function Get-DFUserVariable {
    <#
    .SYNOPSIS
        Every variable of the Windows user environment, unexpanded, except Path.
    .OUTPUTS
        System.Collections.Hashtable: name -> value.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param()
    $values = @{}
    if (-not (Test-DFIsWindows)) { return $values }
    $key = Open-DFDesktopEnvKey
    if (-not $key) { return $values }
    try { foreach ($name in $key.GetValueNames()) { if ($name -and $name -ne 'Path') { $values[$name] = "$($key.GetValue($name, $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames))" } } }
    finally { $key.Dispose() }
    $values
}

function Get-DFOwnVariableNote {
    <#
    .SYNOPSIS
        A line for each variable of yours that an update changed or removed. The values are named only when both are folders: others may be secret.
    .PARAMETER Before
        Get-DFUserVariable's result from before the update.
    .OUTPUTS
        System.String per variable.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][hashtable]$Before)
    $after = Get-DFUserVariable
    # What DotForge wrote is a piece, with a line of its own.
    $ours = @((Get-DFMachineRecordState).Tools.Values | ForEach-Object { $_['artifacts'] } | Where-Object { $_ -and $_['type'] -eq 'desktopVariable' } | ForEach-Object { $_['name'] })
    foreach ($name in $Before.Keys | Sort-Object) {
        if ($name -in $ours -or $after[$name] -ceq $Before[$name]) { continue }
        if (-not $after.ContainsKey($name)) { "The update removed your $name for desktop apps. DotForge left it."; continue }
        $folders = -not @($Before[$name], $after[$name] | Where-Object { -not [IO.Path]::IsPathFullyQualified([Environment]::ExpandEnvironmentVariables($_)) })
        "The update changed your $name for desktop apps$(if ($folders) { " from $(Format-DFHomePath $Before[$name]) to $(Format-DFHomePath $after[$name])" }). DotForge left it."
    }
}
