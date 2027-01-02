#Requires -Version 7.2

# Backing out: a setup that fails leaves the tool as it was before the run. Each change is recorded in
# the tool's machine record entry (undo) before it is made, so a run that is cut off can be backed out
# by the next one. See docs/superpowers/specs/2026-12-24-tool-setup-design.md ("When a step fails").

$script:DFSetupRun = $null

function Start-DFSetupRun {
    <#
    .SYNOPSIS
        Begins one Install-DFTool run: what its undo lists belong to, and the failures to report at its end.
    .OUTPUTS
        None.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Changes only session state.')]
    [CmdletBinding()]
    param()
    $script:DFSetupRun = [pscustomobject]@{ Id = [guid]::NewGuid().ToString('n'); Variables = @{}; Notes = @{}; Back = @{}; Failures = [System.Collections.Generic.List[object]]::new() }
}

function Stop-DFSetupRun {
    <#
    .SYNOPSIS
        Lets go of the undo lists this run still has, after Ctrl+C or an error: nothing works on those tools any more, so any shell may back them out.
    .OUTPUTS
        None. Warns when the machine record can't be changed.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Install-DFTool stops before this with -WhatIf.')]
    [CmdletBinding()]
    param()
    $run = (Get-DFSetupRun).Id
    # A yes counts for the command that asked.
    $back = (Get-DFSetupRun).Back
    foreach ($name in @($back.Keys)) { if ($back[$name] -eq 'Yes') { $back.Remove($name) } }
    $tools = (Get-DFMachineRecordState).Tools
    $open = @(if ($tools) { $tools.Keys | Where-Object { $tools[$_]['undo'] -and $tools[$_]['undo']['run'] -eq $run } })
    if (-not $open) { return }
    try {
        Update-DFMachineRecord {
            param([hashtable]$Tools)
            foreach ($name in $open) { if ($Tools[$name]?['undo']) { $Tools[$name]['undo']['process'] = '' } }
        }
    } catch { Write-Warning "DotForge: couldn't record that the setup of $($open -join ', ') stopped ($($_.Exception.Message))." }
}

function Get-DFSetupRun {
    <#
    .SYNOPSIS
        The run in progress, begun when there is none.
    .OUTPUTS
        pscustomobject: Id; Variables (tool -> its variables before the run); Back (released tool you named -> Asked: you'll be asked about it, Nobody: no one can answer, or Yes); Failures.
    #>
    [CmdletBinding()]
    param()
    if (-not $script:DFSetupRun) { Start-DFSetupRun }
    $script:DFSetupRun
}

function New-DFSetupUndoList {
    <#
    .SYNOPSIS
        An empty undo list for an entry: which run and process it belongs to, and the entry as it is now.
    .PARAMETER Entry
        The entry, inside Update-DFMachineRecord.
    .OUTPUTS
        System.Collections.Specialized.OrderedDictionary: run, process, before, steps.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Builds an object.')]
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param([Parameter(Mandatory)][AllowEmptyCollection()][System.Collections.IDictionary]$Entry)
    $before = [ordered]@{}
    foreach ($field in $Entry.Keys) { if ($field -ne 'undo') { $before[$field] = $Entry[$field] } }
    [ordered]@{ run = (Get-DFSetupRun).Id; process = Get-DFSetupProcess; before = $before; steps = @() }
}

function Start-DFSetupUndo {
    <#
    .SYNOPSIS
        Begins a tool's undo list: keeps its machine record entry and its variables as they are now. Does nothing when this run already did.
    .PARAMETER Tool
        The tool record.
    .PARAMETER Installed
        For a program this run is about to install: { manager, source, id, feed (empty for the manager's own), needs (the tools it's only found with) }.
    .OUTPUTS
        None. Throws when the machine record can't be changed, or another shell began to work on the tool since it was planned.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Install-DFTool stops before this with -WhatIf.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [System.Collections.IDictionary]$Installed)
    Assert-DFReleaseOver -Name $Tool.name
    $run = Get-DFSetupRun
    if ((Get-DFSetupEntry -Name $Tool.name)['undo']?['run'] -eq $run.Id) { return }
    $written = (Get-DFEnvState).Written
    $run.Variables[$Tool.name] = @(foreach ($variable in @(if ($Tool.xdg?.vars) { $Tool.xdg.vars.PSObject.Properties.Name })) {
            [pscustomobject]@{ Name = $variable; Value = [Environment]::GetEnvironmentVariable($variable, 'Process'); Written = $written[$variable] }
        })
    Update-DFMachineRecord {
        param([hashtable]$Tools)
        $entry = Get-DFMachineRecordEntry -Tools $Tools -Name $Tool.name
        # Its list is the only way back for what it did.
        $busy = Get-DFSetupUndoProblem -Entry $entry
        if ($busy) { throw $busy }
        $undo = New-DFSetupUndoList -Entry $entry
        if ($Installed) { $undo['installed'] = $Installed }
        $entry['undo'] = $undo
        if (Test-DFSetupFinished -Entry $undo['before']) { return }
        # What's true if this run never comes back: a load leaves the tool alone.
        $entry['state'] = 'not-set-up'
        $entry['problem'] = [ordered]@{ step = ''; reason = 'it was interrupted' }
    }
}

function Confirm-DFSetupInstall {
    <#
    .SYNOPSIS
        Records that this run did install the program. Until then a cut-off run never uninstalls it: it may be yours by then.
    .PARAMETER Name
        The tool.
    .OUTPUTS
        None. Warns when the machine record can't be changed.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Name)
    try {
        Update-DFMachineRecord {
            param([hashtable]$Tools)
            $entry = Get-DFMachineRecordEntry -Tools $Tools -Name $Name
            $installed = $entry['undo']?['installed']
            # A recorded source means DotForge installed it: only such a program is ever offered for removal.
            if ($installed) { $installed['done'] = $true; Set-DFEntryInstalled -Entry $entry -Installed $installed }
        }
    } catch { Write-Warning "DotForge: couldn't record that $Name was installed ($($_.Exception.Message))." }
}

function Set-DFEntryInstalled {
    <#
    .SYNOPSIS
        Notes in an entry where DotForge installed the program from, as which package, which tools it's only found with, and its file once that is known. Replaces what an earlier install noted.
    .PARAMETER Entry
        The entry, inside Update-DFMachineRecord.
    .PARAMETER Installed
        The undo list's installed: { manager, source, id, feed, needs, program (Save-DFProgramNote) }.
    .OUTPUTS
        None.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Edits the table it is given.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Entry, [Parameter(Mandatory)][System.Collections.IDictionary]$Installed)
    $Entry['source'] = $Installed['source']
    $Entry['package'] = [ordered]@{ id = $Installed['id'] }
    if ($Installed['feed']) { $Entry['package']['feed'] = $Installed['feed'] }
    $needs = @($Installed['needs'] | Where-Object { $_ })
    if ($needs) { $Entry['needs'] = $needs } else { $Entry.Remove('needs') }
    if ($Installed['program']) { $Entry['program'] = $Installed['program'] } else { $Entry.Remove('program') }
}

function Get-DFSetupProcess {
    <#
    .SYNOPSIS
        This process, named so that another one can tell whether it still runs: its id and start time.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()
    "$PID $([Diagnostics.Process]::GetCurrentProcess().StartTime.Ticks)"
}

function Test-DFSetupBusy {
    <#
    .SYNOPSIS
        Whether another process that still runs is setting this tool up.
    .PARAMETER Undo
        The entry's undo list.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Undo)
    $id, $started = "$($Undo['process'])" -split ' '
    if (-not $id -or [int]$id -eq $PID) { return $false }
    $process = Get-Process -Id $id -ErrorAction Ignore
    if (-not $process) { return $false }
    # Another user's or an elevated process may hide its start time: then assume it's the one.
    try { $process.StartTime.Ticks -eq [long]$started } catch { $true }
}

function Get-DFUndoWord {
    <#
    .SYNOPSIS
        What an undo list belongs to, as a word for a sentence: a release or a setup.
    .PARAMETER Undo
        The `undo` of a machine record entry.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Undo)
    if ($Undo['release']) { 'release' } else { 'setup' }
}

function Get-DFSetupUndoProblem {
    <#
    .SYNOPSIS
        Why a tool can't be planned because of an undo list that isn't this run's; nothing when it has none.
    .PARAMETER Entry
        The tool's machine record entry.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Entry)
    $undo = $Entry['undo']
    if (-not $undo -or $undo['run'] -eq (Get-DFSetupRun).Id) { return }
    $kind = Get-DFUndoWord -Undo $undo
    if (Test-DFSetupBusy -Undo $undo) { return "another shell is $(if ($kind -eq 'release') { 'releasing it' } else { 'setting it up' }); try again when that is done" }
    if ($undo['left']) { return "an earlier $kind failed, and this couldn't be put back: $($undo['left'] -join '; ')" }
    "an earlier $kind was cut off; it's put back before anything else is done"
}

function New-DFSetupUndoStep {
    <#
    .SYNOPSIS
        What it takes to undo one change, worked out before the change is made.
    .PARAMETER Kind
        path (a file or folder that is created or changed), folder, link or aside (a rename).
    .PARAMETER Path
        What changes.
    .PARAMETER Target
        What a link will point to.
    .PARAMETER Tool
        The tool, for the copy kept of a file or folder that is there already.
    .OUTPUTS
        System.Collections.Specialized.OrderedDictionary: kind, path, folders (the ones that don't exist yet), and target, to, backup (with dates, a file's own), or wasFolder.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Changes nothing but its own copies.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][ValidateSet('path', 'folder', 'link', 'aside')][string]$Kind,
        [Parameter(Mandatory)][string]$Path,
        [string]$Target,
        [Parameter(Mandatory)][string]$Tool
    )
    $step = [ordered]@{ kind = $Kind; path = $Path }
    if ($Kind -eq 'aside') { $step['to'] = Get-DFOldCopyPath -Path $Path; return $step }
    $step['folders'] = @(Get-DFMissingFolder -Path $(if ($Kind -eq 'folder') { $Path } else { Split-Path $Path }))
    if ($Kind -eq 'link') { $step['target'] = $Target; $step['wasFolder'] = [IO.Directory]::Exists($Path) }
    if ($Kind -eq 'path' -and (Test-Path -LiteralPath $Path)) {
        $folder = Join-Path (Get-DFSetupBackupFolder -Tool $Tool) ([guid]::NewGuid().ToString('n').Substring(0, 8))
        New-DFDirectory $folder | Out-Null
        $step['backup'] = Join-Path $folder (Split-Path $Path -Leaf)
        # .NET for a file: it may be a link, and what counts is what the link leads to.
        if ([IO.File]::Exists($Path)) { [IO.File]::Copy($Path, $step['backup']); if (-not (Get-DFToolLinkTarget -Path $Path)) { $step['dates'] = Get-DFPieceStamp -Path $Path } } else { Copy-Item -LiteralPath $Path -Destination $step['backup'] -Recurse -Force -ErrorAction Stop }
    }
    $step
}

function Get-DFSetupBackupFolder {
    <#
    .SYNOPSIS
        Where a run keeps the files it is about to change: $XDG_STATE_HOME\dotforge\undo\<tool>.
    .PARAMETER Tool
        The tool.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Tool)
    Join-Path (Get-DFXdgPath State) 'dotforge' 'undo' $Tool
}

function Get-DFMissingFolder {
    <#
    .SYNOPSIS
        A folder and its parents, those that don't exist, outermost first.
    .PARAMETER Path
        The folder.
    .OUTPUTS
        System.String per folder.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Path)
    $missing = [System.Collections.Generic.List[string]]::new()
    while ($Path -and -not (Test-Path -LiteralPath $Path)) { $missing.Insert(0, $Path); $Path = Split-Path $Path }
    $missing
}

function Add-DFSetupUndoStep {
    <#
    .SYNOPSIS
        Records how to undo a change that is about to be made. Throws, so the change isn't made, when that fails.
    .PARAMETER Name
        The tool.
    .PARAMETER Step
        New-DFSetupUndoStep's results.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Name, [Parameter(Mandatory)][object[]]$Step)
    Update-DFMachineRecord {
        param([hashtable]$Tools)
        $undo = (Get-DFMachineRecordEntry -Tools $Tools -Name $Name)['undo']
        $undo['steps'] = @($undo['steps']) + $Step
    }
}

function Set-DFSetupUndoHash {
    <#
    .SYNOPSIS
        Records what the changed files hold now, so that a later change to one is noticed and kept.
    .PARAMETER Name
        The tool.
    .OUTPUTS
        None.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Install-DFTool stops before this with -WhatIf.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Name)
    Update-DFMachineRecord {
        param([hashtable]$Tools)
        foreach ($step in (Get-DFMachineRecordEntry -Tools $Tools -Name $Name)['undo']['steps']) {
            if ($step['kind'] -in 'path', 'gitEdit' -and -not $step['hash'] -and [IO.File]::Exists($step['path'])) { $step['hash'] = (Get-FileHash -LiteralPath $step['path']).Hash }
        }
    }
}

function Complete-DFSetupUndo {
    <#
    .SYNOPSIS
        Ends a run that worked: the tool is ready, and its undo list and kept copies go.
    .PARAMETER Tool
        The tool record.
    .OUTPUTS
        None. Throws when the machine record can't be changed.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool)
    Assert-DFReleaseOver -Name $Tool.name
    Update-DFMachineRecord {
        param([hashtable]$Tools)
        $entry = Get-DFMachineRecordEntry -Tools $Tools -Name $Tool.name
        # needs-action too: the checks run again after this.
        $entry['state'] = 'ready'
        Set-DFEntryReady -Entry $entry -Tool $Tool
        Set-DFEntryNote -Entry $entry -Name $Tool.name
        foreach ($field in 'problem', 'undo', 'restore') { $entry.Remove($field) }
    }
    Remove-DFSetupBackup -Tool $Tool.name
}

function Remove-DFSetupBackup {
    <#
    .SYNOPSIS
        Deletes the copies a run kept for a tool. A copy that can't be deleted is harmless and stays.
    .PARAMETER Tool
        The tool.
    .OUTPUTS
        None.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Deletes only DotForge''s own copies.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Tool)
    $folder = Get-DFSetupBackupFolder -Tool $Tool
    if (Test-Path -LiteralPath $folder) { Remove-Item -LiteralPath $folder -Recurse -Force -ErrorAction Ignore }
}

function Undo-DFSetupPath {
    <#
    .SYNOPSIS
        Puts a file or folder back as it was. One that changed since DotForge wrote it is kept.
    .DESCRIPTION
        After an interruption nobody knows who wrote a file without a recorded
        hash. One that is new is renamed aside, and one that was there before
        stays as it is, with the path of its earlier copy in the text.
    .PARAMETER Step
        A New-DFSetupUndoStep of kind path.
    .PARAMETER Interrupted
        The run was cut off.
    .OUTPUTS
        System.String: what was kept, and why; nothing when it is as it was.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Install-DFTool stops before this with -WhatIf.')]
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Step, [switch]$Interrupted)
    $path = $Step['path']
    $shown = Format-DFHomePath $path
    $backup = $Step['backup']
    $exists = Test-Path -LiteralPath $path
    $isFile = [IO.File]::Exists($path)
    if (-not $exists -and -not $backup) { return }
    if ($isFile) {
        $now = (Get-FileHash -LiteralPath $path -ErrorAction Stop).Hash
        if ($backup -and [IO.File]::Exists($backup) -and $now -eq (Get-FileHash -LiteralPath $backup).Hash) { return }
        if ($Step['hash'] -and $now -ne $Step['hash']) { return "$shown, which changed after DotForge wrote it" }
    }
    if ($Interrupted -and $exists -and -not $Step['hash']) {
        if ($backup) { return "$shown as it is now; a copy from before the setup is $(Format-DFHomePath $backup)" }
        return "$shown, renamed to $(Format-DFHomePath (Rename-DFOldCopy -Path $path))"
    }
    if ($isFile -and -not $backup) { [IO.File]::Delete($path); return }
    if ($backup -and [IO.File]::Exists($backup)) {
        Restore-DFSetupFile -Step $Step
        return
    }
    if ($exists) { Remove-Item -LiteralPath $path -Recurse -Force -ErrorAction Stop }
    if ($backup) { Copy-Item -LiteralPath $backup -Destination $path -Recurse -Force -ErrorAction Stop }
}

function Test-DFSetupStepMade {
    <#
    .SYNOPSIS
        Whether a recorded change was really made, so the report counts only what is undone.
    .PARAMETER Step
        A New-DFSetupUndoStep.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Step)
    $path = $Step['path']
    switch ($Step['kind']) {
        'aside' { return Test-Path -LiteralPath $Step['to'] }
        'unlink' { return -not (Get-DFToolLinkTarget -Path $path) }
        'link' { return (Get-DFToolLinkTarget -Path $path) -eq (ConvertTo-DFPath $Step['target']) }
        { $_ -in 'gitRole', 'commandSwitch', 'gitEdit', 'removed', 'accountVariable', 'accountPath' } { return $false }   # not files or folders that a setup made, which the report counts
        'folder' { return [bool]@($Step['folders'] | Where-Object { $_ -and (Test-Path -LiteralPath $_) }) }
    }
    $backup = $Step['backup']
    if (-not $backup) { return Test-Path -LiteralPath $path }
    if (-not [IO.File]::Exists($backup) -or -not [IO.File]::Exists($path)) { return $true }
    (Get-FileHash -LiteralPath $path).Hash -ne (Get-FileHash -LiteralPath $backup).Hash
}

function Restore-DFSetupLink {
    <#
    .SYNOPSIS
        Makes a link again. Its data may be gone, and Windows links only to a folder that exists, so it exists for that moment.
    .PARAMETER Path
        The link.
    .PARAMETER Target
        Where it led.
    .PARAMETER File
        It led to a file.
    .OUTPUTS
        None. Throws when the link can't be made.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Install-DFTool stops before this with -WhatIf.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string]$Target, [switch]$File)
    if (Get-DFToolLinkTarget -Path $Path) { return }
    if ($File) { $null = [IO.Directory]::CreateDirectory((Split-Path $Path)); New-DFFileSymlink -Path $Path -Target $Target; return }
    $made = @(Get-DFMissingFolder -Path $Target)
    try {
        $null = [IO.Directory]::CreateDirectory($Target)
        $null = New-DFToolLink -Path $Path -Target $Target
    } finally {
        foreach ($folder in $made | Sort-Object Length -Descending) { if ([IO.Directory]::Exists($folder)) { [IO.Directory]::Delete($folder) } }
    }
}

function Undo-DFSetupStep {
    <#
    .SYNOPSIS
        Undoes one recorded change. Safe to repeat.
    .PARAMETER Step
        A New-DFSetupUndoStep.
    .PARAMETER Interrupted
        The run was cut off.
    .OUTPUTS
        System.String per thing that was kept. Throws when the change can't be undone.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Install-DFTool stops before this with -WhatIf.')]
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Step, [switch]$Interrupted)
    $path = $Step['path']
    switch ($Step['kind']) {
        'path' { Undo-DFSetupPath -Step $Step -Interrupted:$Interrupted }
        'aside' {
            if (-not (Test-Path -LiteralPath $Step['to'])) { break }   # never renamed, or renamed back already
            if (Test-Path -LiteralPath $path) { throw "$(Format-DFHomePath $path) is there again, so $(Format-DFHomePath $Step['to']) can't get its name back" }
            Rename-Item -LiteralPath $Step['to'] -NewName (Split-Path $path -Leaf) -ErrorAction Stop
        }
        'gitRole' {
            # Another tool had the role: its record gets its settings back.
            Update-DFMachineRecord {
                param([hashtable]$Tools)
                $entry = Get-DFMachineRecordEntry -Tools $Tools -Name $path
                $entry['artifacts'] = @($Step['artifacts'])
                $entry['gitRoles'] = $Step['gitRoles']
            }
        }
        'commandSwitch' { Undo-DFCommandSwitch -Step $Step }
        'unlink' { Restore-DFSetupLink -Path $path -Target $Step['target'] -File:([bool]$Step['file']) }
        { $_ -in 'gitEdit', 'removed', 'accountVariable', 'accountPath' } { Undo-DFReleaseStep -Step $Step }
        'link' {
            if ((Get-DFToolLinkTarget -Path $path) -eq (ConvertTo-DFPath $Step['target'])) { Remove-DFToolLink -Path $path }
            if ($Step['wasFolder'] -and -not (Test-Path -LiteralPath $path)) { $null = [IO.Directory]::CreateDirectory($path) }
        }
    }
    foreach ($folder in @($Step['folders']) | Where-Object { $_ } | Sort-Object Length -Descending) {
        if (-not [IO.Directory]::Exists($folder) -or (Get-DFToolLinkTarget -Path $folder)) { continue }
        if ([IO.Directory]::GetFileSystemEntries($folder)) { "$(Format-DFHomePath $folder), which isn't empty"; break }
        [IO.Directory]::Delete($folder)
    }
}

function Undo-DFSetupDesktop {
    <#
    .SYNOPSIS
        Removes the desktop variables and Path folders this run wrote: those recorded now and not before, and those -Redo put back.
    .DESCRIPTION
        A variable an update had changed gets the update's value again: that is
        how the run found it.
    .PARAMETER Tool
        The tool.
    .PARAMETER Entry
        Its machine record entry.
    .OUTPUTS
        pscustomobject: Undone (how many); Kept (texts); Left (artifacts that couldn't be removed); Reason.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Install-DFTool stops before this with -WhatIf.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Tool, [Parameter(Mandatory)][System.Collections.IDictionary]$Entry)
    $result = [pscustomobject]@{ Undone = 0; Kept = [string[]]@(); Left = [object[]]@(); Reason = '' }
    $earlier = (Get-DFRecordDesktop -Tools @{ $Tool = $Entry['undo']['before'] })
    $state = Get-DFRecordDesktop -Tools @{ $Tool = $Entry }
    $restore = $Entry['restore'] ?? @{}
    foreach ($name in @($earlier.Vars.Keys)) { if (-not $restore.Contains($name)) { $state.Vars.Remove($name) } }
    foreach ($folder in @($earlier.Path.Keys)) { if (-not $restore.Contains($folder)) { $state.Path.Remove($folder) } }
    if (-not $state.Vars.Count -and -not $state.Path.Count) { return $result }
    $variables = Remove-DFDesktopEnvVariable -Tool $Tool -State $state 6>$null
    $folders = Remove-DFDesktopEnvPathEntry -Tool $Tool -State $state 6>$null
    foreach ($row in $variables.Results) { if ($row.Action -eq 'Removed' -and $restore[$row.Name]) { Set-DFDesktopEnvValue -Name $row.Name -Value $restore[$row.Name] } }
    if ($variables.Removed -or $folders.Removed) { Send-DFEnvironmentChange }
    $rows = @($variables.Results) + @($folders.Results) | Where-Object { $_ }
    $result.Undone = @($rows | Where-Object Action -EQ 'Removed').Count
    $result.Kept = [string[]]@($rows | Where-Object Action -EQ 'Changed' | ForEach-Object { "$($_.Name) = $($_.Current) for desktop apps, which changed after DotForge set it" })
    $failed = @($rows | Where-Object Action -EQ 'Failed' | ForEach-Object { if ($_.Kind -eq 'Variable') { $_.Name } else { $_.Value } })
    $result.Left = @($Entry['artifacts'] | Where-Object { $_ -and ($_['type'] -eq 'desktopVariable' -and $_['name'] -in $failed) -or ($_ -and $_['type'] -eq 'desktopPath' -and $_['entry'] -in $failed) })
    $result.Reason = (@($variables.Errors) + @($folders.Errors) | Where-Object { $_ }) -join ' '
    $result
}

function Undo-DFSetupInstall {
    <#
    .SYNOPSIS
        Uninstalls the program this run installed.
    .PARAMETER Tool
        The tool's name.
    .PARAMETER Installed
        The undo list's installed: manager, source, id.
    .PARAMETER ToolDb
        Every tool record.
    .PARAMETER ToolsPath
        Tools folder, when not the module's.
    .OUTPUTS
        System.String: why it is still installed; nothing when it's gone.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Install-DFTool stops before this with -WhatIf.')]
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$Tool,
        [Parameter(Mandatory)][System.Collections.IDictionary]$Installed,
        [Parameter(Mandatory)][hashtable]$ToolDb,
        [string]$ToolsPath
    )
    $record = $ToolDb[$Tool]
    $manager = $ToolDb["$($Installed['manager'])"]
    if (-not $record -or -not $manager) { return "DotForge no longer knows $($Installed['manager'])" }
    $isInstalled = { Test-DFToolFound -Tool $record -Force }
    if (-not (& $isInstalled)) { return }
    $pathArgs = if ($ToolsPath) { @{ ToolsPath = $ToolsPath } } else { @{} }
    try {
        Import-DFManagerOps -Manager $manager @pathArgs
        $found = [pscustomobject]@{ Manager = $manager; Block = Get-DFInstallBlock -Manager $manager -Source $Installed['source']; Id = $Installed['id'] }
        $outcome = @(Invoke-DFManagerOperation -Operation remove -Found $found -Tool $record -Ids @($found.Id) -ToolDb $ToolDb)[0]
    }
    catch { return $_.Exception.Message }
    $null = & $isInstalled   # later checks in this session see the new answer
    if ($outcome.ExitCode -ne 0) { (ConvertTo-DFManagerResult -Tool $Tool -Outcome $outcome -Manager $manager.name -Success 'Removed').Detail }
}

function Invoke-DFSetupUndo {
    <#
    .SYNOPSIS
        Backs a tool's run out: undoes its changes, last one first, and puts its machine record entry back.
    .DESCRIPTION
        Never throws. What can't be undone stays in the record, so the next
        Install-DFTool tries again. A program that can't be uninstalled isn't
        retried: installed and not set up is a state DotForge knows.
    .PARAMETER Tool
        The tool's name.
    .PARAMETER Step
        What failed.
    .PARAMETER Reason
        Why.
    .PARAMETER ToolDb
        Every tool record, to uninstall what the run installed.
    .PARAMETER ToolsPath
        Tools folder, when not the module's.
    .PARAMETER Interrupted
        The run was cut off, by a closed window or a power cut.
    .OUTPUTS
        pscustomobject: Tool, Step, Reason, Ready (it was set up before, and still is), Undone, Kept and Left (texts), Uninstalled.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Tool,
        [string]$Step,
        [string]$Reason,
        [hashtable]$ToolDb,
        [string]$ToolsPath,
        [switch]$Interrupted
    )
    $report = [pscustomobject]@{ Tool = $Tool; Step = $Step; Reason = $Reason; Ready = $false; Undone = [string[]]@(); Kept = [string[]]@(); Left = [string[]]@(); Uninstalled = $false }
    $entry = Get-DFSetupEntry -Name $Tool
    $undo = $entry['undo']
    if (-not $undo) { return $report }
    $report.Ready = Test-DFSetupFinished -Entry $undo['before']
    $kept = [System.Collections.Generic.List[string]]::new()
    $left = [System.Collections.Generic.List[string]]::new()
    $count = [ordered]@{}
    $desktop = try { Undo-DFSetupDesktop -Tool $Tool -Entry $entry } catch {
        # Nothing is known to be removed, so everything this run wrote stays recorded.
        $restore = $entry['restore'] ?? @{}
        $earlier = @($undo['before']['artifacts'] | Where-Object { $_ -and -not $restore.Contains((Get-DFArtifactKey -Artifact $_)) } | ForEach-Object { "$($_['type'])|$($_['name'])|$($_['entry'])" })
        $new = @($entry['artifacts'] | Where-Object { $_ -and $_['type'] -like 'desktop*' -and "$($_['type'])|$($_['name'])|$($_['entry'])" -notin $earlier })
        [pscustomobject]@{ Undone = 0; Kept = @(); Left = $new; Reason = "desktop settings ($($_.Exception.Message))" }
    }
    if ($desktop.Undone) { $count['desktop setting'] = $desktop.Undone }
    foreach ($text in $desktop.Kept) { $kept.Add($text) }
    if ($desktop.Left) { $left.Add($desktop.Reason) }

    $steps = @($undo['steps'])
    $leftSteps = [System.Collections.Generic.List[object]]::new()
    for ($n = $steps.Count - 1; $n -ge 0; $n--) {
        $item = $steps[$n]
        if ($item['kind'] -eq 'setupScript') {
            # Its own list of what it changes: complete only when it recorded any (Protect-DFSetupPath).
            $recorded = @($steps | Select-Object -Skip ($n + 1) | Where-Object { $_['kind'] -eq 'path' })
            if (-not $recorded) { $kept.Add("whatever its setup script changed, because it doesn't record its changes$(if ($item['changes']) { ": $($item['changes'] -join '; ')" })") }
            continue
        }
        try {
            $made = Test-DFSetupStepMade -Step $item
            $texts = @(Undo-DFSetupStep -Step $item -Interrupted:$Interrupted)
            foreach ($text in $texts) { if (-not $kept.Contains($text)) { $kept.Add($text) } }
            if ($texts -or -not $made) { continue }
            $what = @{ path = 'file'; folder = 'folder'; link = 'link'; unlink = 'link'; aside = 'renamed copy' }[$item['kind']]
            $count[$what] = 1 + $count[$what]
        }
        catch {
            $leftSteps.Insert(0, $item)
            $left.Add("$($item['what'] ?? (Format-DFHomePath $item['path'])) ($($_.Exception.Message))")
        }
    }
    if ($undo['installed'] -and -not $undo['installed']['done']) {
        $record = ${ToolDb}?[$Tool]
        if ($record -and (Test-DFToolFound -Tool $record -Force)) {
            $kept.Add("$Tool itself, because it isn't certain that DotForge installed it")
        }
    } elseif ($undo['installed']) {
        $why = Undo-DFSetupInstall -Tool $Tool -Installed $undo['installed'] -ToolDb ($ToolDb ?? @{}) -ToolsPath $ToolsPath
        if ($why) { $kept.Add("$Tool itself is still installed: $why") } else { $report.Uninstalled = $true }
    }
    $report.Undone = [string[]]@(@($count.Keys | ForEach-Object { "$($count[$_]) $_$(if ($count[$_] -ne 1) { 's' })" -replace 'copys$', 'copies' }) + @(if ($report.Uninstalled) { "$Tool itself (installed by this run)" }))
    $report.Kept = $kept.ToArray()

    Restore-DFSetupVariable -Tool $Tool
    Remove-DFNewSetupNote -Name $Tool
    try {
        Update-DFMachineRecord {
            param([hashtable]$Tools)
            $restored = [ordered]@{}
            foreach ($field in $undo['before'].Keys) { $restored[$field] = $undo['before'][$field] }
            # It couldn't be uninstalled, so DotForge still is who installed it.
            if ($undo['installed'] -and $undo['installed']['done'] -and -not $report.Uninstalled) { Set-DFEntryInstalled -Entry $restored -Installed $undo['installed'] }
            # A link that was made again has a new date. It's DotForge's own as before.
            foreach ($link in $steps | Where-Object { $_['kind'] -eq 'unlink' -and $_['made'] -and (Get-DFToolLinkTarget -Path $_['path']) -eq (ConvertTo-DFPath $_['target']) }) {
                foreach ($note in $restored['artifacts'] | Where-Object { $_ -and $_['type'] -eq 'link' -and $_['path'] -eq $link['path'] }) { $note['stamp'] = Get-DFPieceStamp -Path $link['path'] -Link }
            }
            # A release that couldn't be put back completely leaves the tool out of new shells. One that waits for you to adopt another
            # installation goes on waiting, and one you released stays released.
            if ((-not $report.Ready -or ($undo['release'] -and $left.Count)) -and $restored['state'] -notin 'needs-adoption', 'released') {
                $restored['state'] = 'not-set-up'
                $restored['problem'] = [ordered]@{ step = $Step; reason = $Reason }
            }
            if ($left.Count) {
                $restored['undo'] = [ordered]@{ run = ''; process = ''; before = $undo['before']; steps = $leftSteps.ToArray(); left = $left.ToArray() }
                if ($undo['release']) { $restored['undo']['release'] = $true }
                if ($entry['restore']) { $restored['restore'] = $entry['restore'] }
                if ($desktop.Left) { $restored['artifacts'] = @(@($restored['artifacts'] | Where-Object { $_ }) + $desktop.Left) }
            }
            $Tools[$Tool] = $restored
        }
        # A copy named in Kept is the only way back to that file.
        if (-not $left.Count -and -not ($Interrupted -and $kept.Count)) { Remove-DFSetupBackup -Tool $Tool }
    }
    catch { $left.Add("the machine record ($($_.Exception.Message))") }
    $report.Left = $left.ToArray()
    $report
}

function Restore-DFSetupVariable {
    <#
    .SYNOPSIS
        Puts a tool's variables back in this session as they were before the run.
    .PARAMETER Tool
        The tool.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Tool)
    $written = (Get-DFEnvState).Written
    foreach ($variable in (Get-DFSetupRun).Variables[$Tool]) {
        Set-DFProcessVariable -Name $variable.Name -Value $variable.Value
        if ($null -eq $variable.Written) { $written.Remove($variable.Name) } else { $written[$variable.Name] = $variable.Written }
    }
    Set-DFToolLinkState -Name $Tool
}

function Clear-DFSetupUndo {
    <#
    .SYNOPSIS
        Ends a tool's undo list when nothing was changed for it, and puts its machine record entry back.
    .PARAMETER Name
        The tool.
    .OUTPUTS
        None. Warns when the machine record can't be changed.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Name)
    $undo = (Get-DFSetupEntry -Name $Name)['undo']
    if (-not $undo -or $undo['run'] -ne (Get-DFSetupRun).Id) { return }
    try {
        Update-DFMachineRecord {
            param([hashtable]$Tools)
            if ($undo['before'].Count) { $Tools[$Name] = $undo['before'] } else { $Tools.Remove($Name) }
        }
    }
    catch { Write-Warning "DotForge: couldn't put $Name's record back ($($_.Exception.Message))." }
}

function Get-DFInterruptedSetup {
    <#
    .SYNOPSIS
        The tools whose setup was cut off, or couldn't be put back completely: what Restore-DFInterruptedSetup backs out. Not one that another shell is setting up now.
    .OUTPUTS
        pscustomobject: Tool; CutOff (the run never ended; $false when some of it couldn't be put back); Installed (that run installed the program, so a package manager removes it again); Release (it was releasing the tool).
    #>
    [CmdletBinding()]
    param()
    $tools = (Get-DFMachineRecordState).Tools
    if (-not $tools) { return }
    foreach ($name in @($tools.Keys | Where-Object { $tools[$_]['undo'] } | Sort-Object)) {
        $undo = $tools[$name]['undo']
        if (Test-DFSetupBusy -Undo $undo) { continue }
        [pscustomobject]@{ Tool = $name; CutOff = -not $undo['left']; Installed = [bool]($undo['installed'] -and $undo['installed']['done']); Release = [bool]$undo['release'] }
    }
}

function Restore-DFInterruptedSetup {
    <#
    .SYNOPSIS
        Backs out every setup that was cut off, or that couldn't be put back completely, and says so. With -WhatIf it changes nothing.
    .PARAMETER ToolDb
        Every tool record.
    .PARAMETER KeepInstalled
        Leave one alone whose program was installed by that run: a package manager would have to uninstall it.
    .PARAMETER ToolsPath
        Tools folder, when not the module's.
    .OUTPUTS
        None.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'Console text of Install-DFTool.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][hashtable]$ToolDb, [switch]$KeepInstalled, [string]$ToolsPath)
    if ($WhatIfPreference) { return }
    foreach ($item in @(Get-DFInterruptedSetup | Where-Object { -not $KeepInstalled -or -not $_.Installed })) {
        $name = $item.Tool
        $entry = Get-DFSetupEntry -Name $name
        $report = Invoke-DFSetupUndo -Tool $name -Step "$($entry['problem']?['step'])" -Reason "$($entry['problem']?['reason'])" -ToolDb $ToolDb -ToolsPath $ToolsPath -Interrupted
        $kind = if ($item.Release) { 'release' } else { 'setup' }
        $what = if ($item.CutOff) { "an earlier $kind was cut off" } else { "an earlier $kind wasn't put back completely" }
        Write-Host "DotForge: ${name}: $what. $(if ($report.Left) { "Still there: $($report.Left -join '; ')" } else { "It is put back now$(if ($item.Release) { ', and managed as before' })." })" -ForegroundColor Yellow
        foreach ($text in $report.Kept) { Write-Host "  Kept $text" }
    }
}

function Invoke-DFSetupRetry {
    <#
    .SYNOPSIS
        Runs a step, and once more after half a second when a file was in use.
    .PARAMETER Action
        The step.
    .OUTPUTS
        What Action returns.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][scriptblock]$Action)
    try { & $Action }
    catch [IO.IOException] {
        Start-Sleep -Milliseconds 500
        & $Action
    }
}
