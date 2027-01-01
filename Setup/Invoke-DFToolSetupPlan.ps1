#Requires -Version 7.2

# Runs a setup plan (Get-DFToolSetupPlan). It works completely or not at all: each change is recorded
# with its undo before it is made (DFSetupUndo.ps1), and a step that fails backs all of them out.

function Invoke-DFToolSetupPlan {
    <#
    .SYNOPSIS
        Sets one tool up as planned: places its data, copies DotForge's files and its default config files, runs its setup script, then writes its git and desktop settings, starts its service and turns its commands on or off.
    .DESCRIPTION
        Never throws. The first step that fails ends the run and everything it
        did is undone, down to a program this run installed. The tool is
        recorded as not set up, with that step's name. A tool that was already
        set up loses only the new steps and stays ready; the next plan has
        them again.

        A plan with a problem or an open question changes nothing.
    .PARAMETER Tool
        The normalized tool record.
    .PARAMETER Plan
        Its Get-DFToolSetupPlan result, made with the chosen answer.
    .PARAMETER ChosenBy
        Who chose: config, asked or default.
    .PARAMETER ToolsPath
        The folder of a record that has none of its own.
    .PARAMETER ToolDb
        Every tool record, to uninstall the program when this run installed it.
    .OUTPUTS
        pscustomobject: Tool; State (ready, not-set-up, or empty when nothing was
        run); Step and Reason (what failed, or why nothing ran); Aside (where
        renamed copies went); Notes; Report (Invoke-DFSetupUndo's result after a failure).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][pscustomobject]$Tool,
        [Parameter(Mandatory)][pscustomobject]$Plan,
        [ValidateSet('config', 'asked', 'default')][string]$ChosenBy = 'default',
        [string]$ToolsPath,
        [hashtable]$ToolDb
    )
    $run = [pscustomobject]@{
        Tool = $Tool.name; State = ''; Step = ''; Reason = ''; Aside = [string[]]@(); Notes = [string[]]@(); Report = $null
    }
    if ($WhatIfPreference) { $run.Reason = 'nothing changes with -WhatIf'; return $run }
    if ($Plan.Problem) { $run.Reason = $Plan.Problem; return $run }
    if ($Plan.Question.Count) { $run.Reason = 'its existing data needs a choice first'; return $run }
    $wasReady = Test-DFSetupFinished -Entry (Get-DFSetupEntry -Name $Tool.name)
    try {
        Start-DFSetupUndo -Tool $Tool
        if ($Plan.Redo) { Reset-DFSetupEntry -Tool $Tool -Repair $Plan.Repair -ToolsPath $ToolsPath }
        Invoke-DFSetupPlacement -Tool $Tool -Plan $Plan -ChosenBy $ChosenBy -Run $run -KeepReady:$wasReady
        Invoke-DFSetupDeploy -Tool $Tool -Plan $Plan -Run $run -KeepReady:$wasReady -ToolsPath $ToolsPath
        if ($null -eq $Plan.Repair) { Invoke-DFSetupConfiguration -Tool $Tool -Plan $Plan -Run $run -KeepReady:$wasReady -ToolsPath $ToolsPath }
        Set-DFSetupProgramFirst -Tool $Tool
        Invoke-DFSetupGitConfig -Tool $Tool -Plan $Plan -Run $run -KeepReady:$wasReady
        Invoke-DFSetupGitRole -Tool $Tool -Run $run -KeepReady:$wasReady -Repair:($null -ne $Plan.Repair)
        Invoke-DFSetupDesktop -Tool $Tool -Plan $Plan -Run $run -KeepReady:$wasReady
        if ($null -eq $Plan.Repair) { Invoke-DFSetupService -Tool $Tool -Run $run -ToolDb $ToolDb -KeepReady:$wasReady }
        # Last, so that only its own failure ever has to undo it.
        if ($null -eq $Plan.Repair) { Invoke-DFSetupCommandSwitch -Tool $Tool -Run $run -KeepReady:$wasReady }
        Complete-DFSetupUndo -Tool $Tool
        $run.State = 'ready'
        $run.Step = ''
    } catch {
        $run.State = if ($wasReady) { 'ready' } else { 'not-set-up' }
        $run.Reason = $_.Exception.Message
        $run.Aside = [string[]]@()
        $run.Report = Invoke-DFSetupUndo -Tool $Tool.name -Step $run.Step -Reason $run.Reason -ToolDb $ToolDb -ToolsPath $ToolsPath
        Add-DFSetupFailure -Report $run.Report -ErrorRecord $_ -Repair:($null -ne $Plan.Repair)
    }
    $run
}

function Set-DFToolSkipped {
    <#
    .SYNOPSIS
        Records that a tool with existing data is left alone on this PC.
    .PARAMETER Name
        The tool.
    .PARAMETER ChosenBy
        config or asked.
    .OUTPUTS
        None. Throws when the machine record can't be changed.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Install-DFTool stops before this with -WhatIf.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Name, [Parameter(Mandatory)][ValidateSet('config', 'asked')][string]$ChosenBy)
    Update-DFMachineRecord {
        param([hashtable]$Tools)
        $entry = Get-DFMachineRecordEntry -Tools $Tools -Name $Name
        # It stays released: that leaves it alone as well, and you're asked again when you name it.
        if (Test-DFReleasedEntry -Entry $entry) { return }
        $entry['state'] = 'skipped'
        $entry['choice'] = 'Skip'
        $entry['chosenBy'] = $ChosenBy
        $entry['chosenAt'] = [DateTime]::UtcNow.ToString('o')
        $entry.Remove('problem')
    }
}

function Get-DFSetupEntry {
    <#
    .SYNOPSIS
        A tool's machine record entry as it is now, to read only; empty when it has none.
    .PARAMETER Name
        The tool.
    .OUTPUTS
        System.Collections.IDictionary.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Name)
    $tools = (Get-DFMachineRecordState).Tools
    if ($tools -and $tools.ContainsKey($Name)) { $tools[$Name] } else { @{} }
}

function Test-DFSetupFinished {
    <#
    .SYNOPSIS
        Whether an entry says the tool was set up before. One from before entries had a state counts when its setup ran.
    .PARAMETER Entry
        The tool's machine record entry.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Entry)
    if ($Entry['state']) { return $Entry['state'] -in 'ready', 'needs-action' }
    [bool]$Entry['setupAt']
}

function Set-DFSetupProgress {
    <#
    .SYNOPSIS
        Records a tool's state: ready, or needs-action with what is missing.
    .PARAMETER Name
        The tool.
    .PARAMETER State
        ready or needs-action.
    .PARAMETER Step
        The step, for needs-action.
    .PARAMETER Reason
        What is missing.
    .OUTPUTS
        None. Throws when the machine record can't be changed.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Invoke-DFToolSetupPlan stops before this with -WhatIf.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][ValidateSet('ready', 'needs-action')][string]$State,
        [string]$Step,
        [string]$Reason
    )
    Assert-DFReleaseOver -Name $Name
    Update-DFMachineRecord {
        param([hashtable]$Tools)
        $entry = Get-DFMachineRecordEntry -Tools $Tools -Name $Name
        $entry['state'] = $State
        if ($State -ne 'ready') { $entry['problem'] = [ordered]@{ step = $Step; reason = $Reason } } else { $entry.Remove('problem') }
    }
}

function Start-DFSetupStep {
    <#
    .SYNOPSIS
        Names the step about to run, in the result and (unless the tool stays ready) in the machine record, and records how to undo it.
    .PARAMETER Step
        A New-DFSetupStep.
    .PARAMETER Run
        Invoke-DFToolSetupPlan's result.
    .PARAMETER KeepReady
        The tool was already set up: its record doesn't name the step.
    .PARAMETER Undo
        New-DFSetupUndoStep's results, for the change the step makes.
    .OUTPUTS
        None.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Invoke-DFToolSetupPlan stops before this with -WhatIf.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Step, [Parameter(Mandatory)][pscustomobject]$Run, [switch]$KeepReady, [AllowEmptyCollection()][object[]]$Undo = @())
    $verb = @{ Unlink = 'remove the link'; Aside = 'rename'; Link = 'link'; Folder = 'create'; Deploy = 'copy'; Seed = 'copy'; SetupScript = 'run'; DesktopVariable = 'set'; DesktopPath = 'add'; GitConfig = 'set'; GitRole = 'set'; Service = 'start'; CommandSwitch = 'switch' }[$Step.Action]
    $where = @{ DesktopVariable = ' for desktop apps'; DesktopPath = ' to the user Path'; GitConfig = ' in your git settings'; GitRole = ' in your git settings'; Service = ' (the service)'; CommandSwitch = ' on or off' }[$Step.Action]
    $Run.Step = "$verb $(Format-DFHomePath $Step.Path)$where"
    if ($KeepReady -and -not $Undo) { return }
    Update-DFMachineRecord {
        param([hashtable]$Tools)
        $entry = Get-DFMachineRecordEntry -Tools $Tools -Name $Run.Tool
        if (-not $KeepReady) { $entry['problem']['step'] = $Run.Step }
        if ($Undo) { $entry['undo']['steps'] = @(@($entry['undo']['steps']) + $Undo) }
    }
}

function Invoke-DFSetupPlacement {
    <#
    .SYNOPSIS
        The Place steps: removes links that lead nowhere, renames copies aside, records the choice, makes the links and folders, and sets the tool's variables in this session.
    .DESCRIPTION
        Copies are renamed all or none, and the choice is recorded only then.
    .PARAMETER Tool
        The tool record.
    .PARAMETER Plan
        Its plan.
    .PARAMETER ChosenBy
        Who chose.
    .PARAMETER Run
        Invoke-DFToolSetupPlan's result; gets Step, Aside and Notes.
    .PARAMETER KeepReady
        See Start-DFSetupStep.
    .OUTPUTS
        None. Throws when a step fails.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][pscustomobject]$Tool,
        [Parameter(Mandatory)][pscustomobject]$Plan,
        [Parameter(Mandatory)][string]$ChosenBy,
        [Parameter(Mandatory)][pscustomobject]$Run,
        [switch]$KeepReady
    )
    foreach ($step in $Plan.Steps | Where-Object Action -eq 'Unlink') {
        Start-DFSetupStep -Step $step -Run $Run -KeepReady:$KeepReady -Undo ([ordered]@{ kind = 'unlink'; path = $step.Path; target = $step.Target; made = $true })
        Invoke-DFSetupRetry { Remove-DFToolLink -Path $step.Path }
    }
    $aside = @($Plan.Steps | Where-Object Action -eq 'Aside')
    if ($aside) {
        Start-DFSetupStep -Step $aside[0] -Run $Run -KeepReady:$KeepReady -Undo @($aside | ForEach-Object { New-DFSetupUndoStep -Kind aside -Path $_.Path -Tool $Tool.name })
        $renamed = $null
        foreach ($attempt in 1, 2) {
            $renamed = [pscustomobject]@{ Aside = [string[]]@(); Problems = [string[]]@() }
            # The problems go into the failure report, so no warning too.
            if (Invoke-DFConflictSetAside -Paths $aside.Path -Result $renamed -Tool $Tool.name 3>$null) { break }
            if ($attempt -eq 1) { Start-Sleep -Milliseconds 500 }
        }
        if ($renamed.Problems) { throw ($renamed.Problems -join '; ') }
        $Run.Aside = $renamed.Aside
    }
    $relocated = @(Get-DFToolRelocation -Tool $Tool)
    if ($relocated -and -not (Get-DFEntryOwnership -Entry (Get-DFSetupEntry -Name $Tool.name))) {
        $follows = $Plan.Links.Count -or @($relocated | Where-Object { Test-DFEnvSetOutside -Name $_.Key -Value $_.Target })
        $ownership = [pscustomobject]@{ since = [DateTime]::UtcNow.ToString('o'); how = $(if ($follows) { 'linked' } else { 'clean' }); links = $Plan.Links }
        Update-DFMachineRecord {
            param([hashtable]$Tools)
            $entry = Get-DFMachineRecordEntry -Tools $Tools -Name $Tool.name
            $entry['chosenBy'] = $ChosenBy
            Set-DFEntryOwnership -Entry $entry -Ownership $ownership
            if ($Plan.OwnFolder) { $entry['locations'] = [ordered]@{ $Tool.xdg.folderCheck.variable = [ordered]@{ path = $Plan.OwnFolder; how = 'program' } } }
        }
        # Said once, with the choice itself: the tool uses these files where they are, and a later plan links them when it can.
        $now = @($Plan.Steps | Where-Object Action -eq 'Link' | ForEach-Object { $_.Path })
        foreach ($link in $Plan.Links) { if ($link.path -notin $now -and -not (Test-DFPathInLink -Path $link.path -Links $Plan.InPlace)) { $Run.Notes += "turn on Developer Mode to let DotForge link $($link.path) to $($link.target)" } }
    }
    Set-DFSetupInPlace -Name $Tool.name -InPlace $Plan.InPlace
    foreach ($step in $Plan.Steps | Where-Object Action -eq 'Link') {
        Start-DFSetupStep -Step $step -Run $Run -KeepReady:$KeepReady -Undo (New-DFSetupUndoStep -Kind link -Path $step.Path -Target $step.Target -Tool $Tool.name)
        $link = Invoke-DFSetupRetry { New-DFToolLink -Path $step.Path -Target $step.Target }
        if ($link.Made) { Set-DFSetupLinkMade -Name $Tool.name -Path $step.Path } elseif ($link.Note) { $Run.Notes += $link.Note }
    }
    foreach ($step in $Plan.Steps | Where-Object Action -eq 'Folder') {
        Start-DFSetupStep -Step $step -Run $Run -KeepReady:$KeepReady -Undo (New-DFSetupUndoStep -Kind folder -Path $step.Path -Tool $Tool.name)
        New-DFDirectory $step.Path 3>$null
        if (-not (Test-Path -LiteralPath $step.Path -PathType Container)) { throw "couldn't create $($step.Path)" }
    }
    # A setup script and the next manager's command read these, as they would in a session that loaded the tool.
    Set-DFToolLinkState -Name $Tool.name -Links (@($Plan.Links) + @($Plan.InPlace))
    if ($Tool.xdg -and $Tool.xdg.method -eq 'env') { Set-DFToolXdgConfig -Tool $Tool -Skip (Get-DFToolLinkedVar -Name $Tool.name) }
}

function Set-DFSetupLinkMade {
    <#
    .SYNOPSIS
        Records that DotForge made one of a tool's links, and when.
    .PARAMETER Name
        The tool.
    .PARAMETER Path
        The link.
    .OUTPUTS
        None.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Invoke-DFToolSetupPlan stops before this with -WhatIf.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Name, [Parameter(Mandatory)][string]$Path)
    Update-DFMachineRecord {
        param([hashtable]$Tools)
        foreach ($artifact in @((Get-DFMachineRecordEntry -Tools $Tools -Name $Name)['artifacts'])) {
            if ($artifact -and $artifact['type'] -eq 'link' -and $artifact['path'] -eq $Path) { $artifact['made'] = $true; $artifact['stamp'] = Get-DFPieceStamp -Path $Path -Link }
        }
    }
}

function Invoke-DFSetupConfiguration {
    <#
    .SYNOPSIS
        The Configure steps: copies default config files that were never recorded, then runs the setup script once.
    .DESCRIPTION
        For a tool whose setup already ran, only the plan's new files are
        copied.
    .PARAMETER Tool
        The tool record.
    .PARAMETER Plan
        Its plan.
    .PARAMETER Run
        Invoke-DFToolSetupPlan's result; gets Step.
    .PARAMETER KeepReady
        See Start-DFSetupStep.
    .PARAMETER ToolsPath
        The folder of a record that has none of its own.
    .OUTPUTS
        None. Throws when a step fails.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][pscustomobject]$Tool,
        [Parameter(Mandatory)][pscustomobject]$Plan,
        [Parameter(Mandatory)][pscustomobject]$Run,
        [switch]$KeepReady,
        [string]$ToolsPath
    )
    if ($Tool.name -in @(Get-DFConfig SkipSetup)) { return }
    $entry = Get-DFSetupEntry -Name $Tool.name
    $seeds = @($Plan.Steps | Where-Object Action -eq 'Seed')
    $folder = Get-DFToolFolder -Tool $Tool -Default $ToolsPath
    if ($entry['setupAt']) {
        foreach ($step in $seeds) { Copy-DFSetupSeed -Tool $Tool -Step $step -Run $Run -Folder $folder -KeepReady:$KeepReady }
        return
    }
    $script = Get-DFSetupScriptPath -Tool $Tool -ToolsPath $ToolsPath
    if (-not $script -and -not $Tool.setup?.seed -and -not @(if ($Tool.setup) { $Tool.setup.notes | Where-Object { $_ } })) { return }
    try {
        # Before the files are copied: a note's ifFile then means a file you already had.
        $earlier = @(Get-DFRecordedSeed -Entry $entry)
        Add-DFDeclaredSetupNote -Tool $Tool -SeededPath @($earlier | Where-Object { $_['created'] } | ForEach-Object { $_['path'] })
        foreach ($step in $seeds) { Copy-DFSetupSeed -Tool $Tool -Step $step -Run $Run -Folder $folder -KeepReady:$KeepReady }
        $recorded = @(Get-DFRecordedSeed -Entry (Get-DFSetupEntry -Name $Tool.name))
        # Files that were there already are recorded too, as kept.
        $kept = @(if ($Tool.setup?.seed) { Invoke-DFToolSeed -Tool $Tool -ToolsPath "$folder" -Skip @($recorded | ForEach-Object { $_['path'] }) })
        # Complete-DFToolSetup replaces what is recorded with these and the script's own actions.
        Set-DFPendingSeedAction -Name $Tool.name -Actions @(@($recorded | ForEach-Object { ConvertFrom-DFSetupArtifact -Artifact $_ }) + $kept)
        if ($script) {
            Start-DFSetupStep -Step (New-DFSetupStep -Action SetupScript -Path $script) -Run $Run -KeepReady:$KeepReady -Undo @(
                # A script that declares [] changes nothing; one that declares nothing may change anything.
                $changes = $Tool.setup?.changes
                if ($Tool.setup?.installChanges -and $entry['undo']?['installed']) { $changes = @($changes) + $Tool.setup.installChanges }
                if ($Tool.setup?.downloads) { $changes = @($changes) + "downloads $($Tool.setup.downloads.what)" }
                if ($null -eq $changes -or @($changes).Count) { [ordered]@{ kind = 'setupScript'; path = $script; changes = @($changes | Where-Object { $_ }) } }
            )
            Set-DFSetupScriptTool -Name $Tool.name
            try { Invoke-DFSetupScript -Tool $Tool -Path $script } finally { Set-DFSetupScriptTool -Name '' }
            Set-DFSetupUndoHash -Name $Tool.name
            if (-not (Get-DFSetupEntry -Name $Tool.name)['setupAt']) { throw "it ended without recording that it finished" }
        } else { Complete-DFToolSetup -Name $Tool.name }
    } finally {
        Clear-DFPendingSetupNote -Name $Tool.name
        Clear-DFPendingSeedAction -Name $Tool.name
    }
}

function Get-DFRecordedSeed {
    <#
    .SYNOPSIS
        The seed artifacts of a machine record entry.
    .PARAMETER Entry
        The entry.
    .OUTPUTS
        System.Collections.IDictionary per file.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Entry)
    foreach ($artifact in @($Entry['artifacts'])) { if ($artifact -and $artifact['type'] -eq 'seed') { $artifact } }
}

function Copy-DFSetupSeed {
    <#
    .SYNOPSIS
        Copies one default config file and records it.
    .PARAMETER Tool
        The tool record.
    .PARAMETER Step
        The Seed step.
    .PARAMETER Run
        Invoke-DFToolSetupPlan's result.
    .PARAMETER Folder
        The tool's folder.
    .PARAMETER KeepReady
        See Start-DFSetupStep.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][pscustomobject]$Tool,
        [Parameter(Mandatory)][pscustomobject]$Step,
        [Parameter(Mandatory)][pscustomobject]$Run,
        [Parameter(Mandatory)][string]$Folder,
        [switch]$KeepReady
    )
    Start-DFSetupStep -Step $Step -Run $Run -KeepReady:$KeepReady -Undo (New-DFSetupUndoStep -Kind path -Path $Step.Path -Tool $Tool.name)
    $actions = @(Invoke-DFSetupRetry { Invoke-DFToolSeed -Tool $Tool -ToolsPath $Folder -Only $Step.Path -ErrorAction Stop })
    Set-DFSetupUndoHash -Name $Tool.name
    Update-DFMachineRecord {
        param([hashtable]$Tools)
        $entry = Get-DFMachineRecordEntry -Tools $Tools -Name $Tool.name
        $entry['artifacts'] = @(@($entry['artifacts'] | Where-Object { $_ }) + @($actions | ForEach-Object { ConvertTo-DFSetupArtifact -Action $_ }))
    }
}

function Invoke-DFSetupScript {
    <#
    .SYNOPSIS
        Runs a tool's setup script, with $DFCurrentTool set as a companion sees it. Nothing it assigns reaches the caller.
    .PARAMETER Tool
        The tool record.
    .PARAMETER Path
        Its Tools/<name>.setup.ps1.
    .OUTPUTS
        None.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', 'DFCurrentTool', Justification = 'The script reads it.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [Parameter(Mandatory)][string]$Path)
    $DFCurrentTool = $Tool
    . $Path | Out-Null
}
