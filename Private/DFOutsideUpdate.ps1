#Requires -Version 7.2

# Updates made by another app (UniGetUI, a plain 'scoop update'): a load notices them by the program's date and
# size, and what they broke is repaired once the prompt waits for input. RepairAtStart = $false turns it off.
# See D41 in docs/superpowers/specs/2026-12-24-tool-setup-design.md.
$script:DFPendingRepair = $null

function Get-DFOutsideUpdate {
    <#
    .SYNOPSIS
        The tools whose program isn't the one the record last saw. Reads one file's date and size per tool, and nothing else.
    .DESCRIPTION
        Only tools with pieces an update could break have such a record. .NET
        calls, not cmdlets: every load runs this.
    .OUTPUTS
        pscustomobject per tool: Name; Now (the file as one text, 'gone' or 'unknown'); Checked (this state was checked
        before, and couldn't be settled); Fresh (seconds old, so its update may still be running).
    #>
    [CmdletBinding()]
    param()
    $entries = (Get-DFMachineRecordState).Tools
    if (-not $entries) { return }
    foreach ($name in $entries.Keys) {
        $seen = $entries[$name]['seen']
        if (-not $seen) { continue }
        $file = if ($seen['file']) { [IO.FileInfo]::new($seen['file']) }
        $now = if (-not $file) { 'unknown' } elseif (-not $file.Exists) { 'gone' } else { "$($file.LastWriteTimeUtc.ToString('o')) $($file.Length)" }
        if ($now -eq $seen['program']) { continue }
        [pscustomobject]@{
            Name = $name; Now = $now; Checked = $now -eq $seen['checked']
            Fresh = $now -notin 'gone', 'unknown' -and [DateTime]::UtcNow - $file.CreationTimeUtc -lt [TimeSpan]::FromSeconds(30)
        }
    }
}

function Start-DFOutsideRepair {
    <#
    .SYNOPSIS
        Before the tools load: corrects this shell's variables for tools another app updated, and notes which to repair after the prompt.
    .DESCRIPTION
        A shell starts with the folder the update wrote for desktop apps, and
        the tool would load with it. Only this shell's copy is changed here.
        Never throws: a load must not stop for this.
    .PARAMETER ToolsPath
        The folder of a record that has none of its own.
    .OUTPUTS
        None.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Changes only this shell.')]
    [CmdletBinding()]
    param([string]$ToolsPath)
    $script:DFPendingRepair = $null
    if (-not (Get-DFConfig RepairAtStart -Default $true)) { return }
    try {
        $updates = @(Get-DFOutsideUpdate)
        if (-not $updates) { return }
        $pending = @($updates | Where-Object { -not $_.Checked -and -not $_.Fresh } | ForEach-Object { $_.Name })
        if ($pending) { $script:DFPendingRepair = [pscustomobject]@{ Names = $pending; ToolsPath = $ToolsPath } }
        $entries = (Get-DFMachineRecordState).Tools
        $names = @($updates | Where-Object { -not $_.Checked -or $_.Now -ne 'gone' } | ForEach-Object { $_.Name } |
                Where-Object { Test-DFOtherVariable -Entry $entries[$_] })
        if (-not $names) { return }   # nearly always, even after an update
        $pathArgs = if ($ToolsPath) { @{ ToolsPath = $ToolsPath } } else { @{} }
        $db = Import-DFToolDb -Name $names @pathArgs 3>$null
        foreach ($name in $names | Where-Object { $db[$_] }) {
            $changed = @(Get-DFUpdateDamage -Tool $db[$name] -Entry $entries[$name] | Where-Object Problem -eq 'changed')
            foreach ($artifact in $entries[$name]['artifacts']) {
                if ($artifact -and $artifact['type'] -eq 'desktopVariable' -and $artifact['name'] -in $changed.Key) {
                    [Environment]::SetEnvironmentVariable($artifact['name'], [Environment]::ExpandEnvironmentVariables($artifact['value']), 'Process')
                }
            }
        }
    } catch { Write-Verbose "DotForge: couldn't check for updates made outside DotForge: $_" }
}

function Test-DFOtherVariable {
    <#
    .SYNOPSIS
        Whether this shell started with another value for a desktop variable DotForge wrote. Compares values, looks at nothing else.
    .PARAMETER Entry
        The tool's machine record entry.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Entry)
    foreach ($artifact in $Entry['artifacts']) {
        if (-not $artifact -or $artifact['type'] -ne 'desktopVariable') { continue }
        $here = [Environment]::GetEnvironmentVariable($artifact['name'], 'Process')
        if ($here -and $here -ne [Environment]::ExpandEnvironmentVariables($artifact['value'])) { return $true }
    }
    $false
}

function Register-DFIdleRepair {
    <#
    .SYNOPSIS
        Runs Invoke-DFIdleRepair once, when the prompt first waits for input. Does nothing when no tool needs it.
    .DESCRIPTION
        PSReadLine raises this event only while the line is empty, so it never
        interrupts typing. A shell without a prompt never raises it: the next
        one with a prompt repairs. The event doesn't pass data on, so the
        action finds the module by name.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param()
    if (-not $script:DFPendingRepair) { return }
    Register-EngineEvent -SourceIdentifier PowerShell.OnIdle -MaxTriggerCount 1 -SupportEvent -Action {
        $module = Get-Module DotForge | Select-Object -First 1
        if ($module) { & $module { Invoke-DFIdleRepair } }
    }
}

function Invoke-DFIdleRepair {
    <#
    .SYNOPSIS
        Repairs the tools Start-DFOutsideRepair noted, and prints what it did above a fresh prompt.
    .OUTPUTS
        None. Nothing is printed when there is nothing to say.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'Console text shown above the prompt.')]
    [CmdletBinding()]
    param()
    $pending = $script:DFPendingRepair
    $script:DFPendingRepair = $null
    if (-not $pending) { return }
    # Collected first: the cursor is on the prompt line.
    $said = @(try {
        # Into this function's scope, like Update-DFTool: only an update pays for this code.
        foreach ($setupFile in Get-DFSetupFile) { . $setupFile }
        Repair-DFOutsideUpdate -Name $pending.Names -ToolsPath $pending.ToolsPath 3>&1 6>&1
    } catch { "DotForge: couldn't check what an update outside DotForge changed ($($_.Exception.Message)). Get-DFToolStatus shows what is missing." })
    if (-not $said) { return }
    Write-Host ''
    foreach ($line in $said) {
        $color = if ($line -is [System.Management.Automation.InformationRecord]) { $line.MessageData.ForegroundColor }
        if ($line -is [System.Management.Automation.WarningRecord]) { Write-Warning $line.Message }
        elseif ($null -ne $color) { Write-Host "$line" -ForegroundColor $color }
        else { Write-Host "$line" }
    }
    Update-DFPromptLine
}

function Update-DFPromptLine {
    <#
    .SYNOPSIS
        Draws the prompt again on the cursor's line, after text was printed while it waited for input.
    .OUTPUTS
        None.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Only draws.')]
    [CmdletBinding()]
    param()
    $readLine = 'Microsoft.PowerShell.PSConsoleReadLine' -as [type]
    if ($readLine) { $readLine::InvokePrompt($null, [Console]::CursorTop) }   # without the row, it draws over the text
}

function Open-DFRepairLock {
    <#
    .SYNOPSIS
        Claims the right to repair, so that no other shell repairs at the same time, or while an update runs.
    .DESCRIPTION
        An open file, like tools.lock, that disappears when it's closed or the
        shell ends. Not that lock itself: a repair changes the record, which
        needs it.
    .PARAMETER TimeoutMilliseconds
        How long to wait for another shell. 0: don't.
    .OUTPUTS
        System.IO.FileStream to dispose; nothing when another shell has it.
    #>
    [CmdletBinding()]
    param([int]$TimeoutMilliseconds = 0)
    $path = Join-Path (Split-Path (Get-DFMachineRecordPath) -Parent) 'repair.lock'
    $waited = [Diagnostics.Stopwatch]::StartNew()
    while ($true) {
        try { return [IO.FileStream]::new($path, [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None, 1, [IO.FileOptions]::DeleteOnClose) }
        catch [IO.IOException], [UnauthorizedAccessException] {
            if ($waited.ElapsedMilliseconds -ge $TimeoutMilliseconds) { return }
            Start-Sleep -Milliseconds 50
        }
    }
}
