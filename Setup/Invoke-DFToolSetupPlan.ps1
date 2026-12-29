#Requires -Version 7.2

# Runs a setup plan (Get-DFToolSetupPlan), recording each step in the machine record as it goes, so
# a run that fails or is interrupted continues where it stopped.

function Invoke-DFToolSetupPlan {
    <#
    .SYNOPSIS
        Sets one tool up as planned: places its data, copies DotForge's files and its default config files, runs its setup script, then writes its desktop settings.
    .DESCRIPTION
        Never throws. The first step that fails ends the run: the tool is
        recorded as partial with that step's name, and what worked is kept. A
        tool that was already set up stays ready when a step a newer DotForge
        added fails; the next plan has that step again.

        A plan with a problem or an open question changes nothing.
    .PARAMETER Tool
        The normalized tool record.
    .PARAMETER Plan
        Its Get-DFToolSetupPlan result, made with the chosen answer.
    .PARAMETER ChosenBy
        Who chose: config, asked or default.
    .PARAMETER ToolsPath
        The folder of a record that has none of its own.
    .OUTPUTS
        pscustomobject: Tool; State (ready, partial, or empty when nothing was
        run); Step and Reason (what failed, or why nothing ran); Aside (where
        renamed copies went); Notes.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][pscustomobject]$Tool,
        [Parameter(Mandatory)][pscustomobject]$Plan,
        [ValidateSet('config', 'asked', 'default')][string]$ChosenBy = 'default',
        [string]$ToolsPath
    )
    $run = [pscustomobject]@{
        Tool = $Tool.name; State = ''; Step = ''; Reason = ''; Aside = [string[]]@(); Notes = [string[]]@()
    }
    if ($WhatIfPreference) { $run.Reason = 'nothing changes with -WhatIf'; return $run }
    if ($Plan.Problem) { $run.Reason = $Plan.Problem; return $run }
    if ($Plan.Question.Count) { $run.Reason = 'its existing data needs a choice first'; return $run }
    $wasReady = Test-DFSetupFinished -Entry (Get-DFSetupEntry -Name $Tool.name)
    try {
        Invoke-DFSetupPlacement -Tool $Tool -Plan $Plan -ChosenBy $ChosenBy -Run $run -KeepReady:$wasReady
        Invoke-DFSetupDeploy -Tool $Tool -Plan $Plan -Run $run -KeepReady:$wasReady -ToolsPath $ToolsPath
        Invoke-DFSetupConfiguration -Tool $Tool -Plan $Plan -Run $run -KeepReady:$wasReady -ToolsPath $ToolsPath
        Invoke-DFSetupDesktop -Tool $Tool -Plan $Plan -Run $run -KeepReady:$wasReady
        Set-DFSetupProgress -Name $Tool.name -State ready
        $run.State = 'ready'
        $run.Step = ''
    } catch {
        $run.State = if ($wasReady) { 'ready' } else { 'partial' }
        $run.Reason = $_.Exception.Message
        if (-not $wasReady) {
            try { Set-DFSetupProgress -Name $Tool.name -State partial -Step $run.Step -Reason $run.Reason }
            catch { $run.Reason += "; that couldn't be recorded either: $($_.Exception.Message)" }
        }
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
        Records a tool's state: ready, partial with the step it stopped at, or needs-action with what is missing.
    .PARAMETER Name
        The tool.
    .PARAMETER State
        ready, partial or needs-action.
    .PARAMETER Step
        The step, for partial and needs-action.
    .PARAMETER Reason
        Why it stopped there. The default is what's true if the run never comes back.
    .OUTPUTS
        None. Throws when the machine record can't be changed.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Invoke-DFToolSetupPlan stops before this with -WhatIf.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][ValidateSet('ready', 'partial', 'needs-action')][string]$State,
        [string]$Step,
        [string]$Reason = 'it was interrupted'
    )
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
        Names the step about to run, in the result and (unless the tool stays ready) in the machine record.
    .PARAMETER Step
        A New-DFSetupStep.
    .PARAMETER Run
        Invoke-DFToolSetupPlan's result.
    .PARAMETER KeepReady
        The tool was already set up: don't mark it partial.
    .OUTPUTS
        None.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Invoke-DFToolSetupPlan stops before this with -WhatIf.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Step, [Parameter(Mandatory)][pscustomobject]$Run, [switch]$KeepReady)
    $verb = @{ Aside = 'rename'; Link = 'link'; Folder = 'create'; Deploy = 'copy'; Seed = 'copy'; SetupScript = 'run'; DesktopVariable = 'set'; DesktopPath = 'add' }[$Step.Action]
    $where = @{ DesktopVariable = ' for desktop apps'; DesktopPath = ' to the user Path' }[$Step.Action]
    $Run.Step = "$verb $(Format-DFHomePath $Step.Path)$where"
    if (-not $KeepReady) { Set-DFSetupProgress -Name $Run.Tool -State partial -Step $Run.Step }
}

function Invoke-DFSetupPlacement {
    <#
    .SYNOPSIS
        The Place steps: renames copies aside, records the choice, makes the links and folders, and sets the tool's variables in this session.
    .DESCRIPTION
        Copies are renamed all or none, and the choice is recorded only then,
        with its links not made yet: until that point a new run asks again, and
        from there it only makes the links that are missing.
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
    $aside = @($Plan.Steps | Where-Object Action -eq 'Aside')
    if ($aside) {
        Start-DFSetupStep -Step $aside[0] -Run $Run -KeepReady:$KeepReady
        $renamed = [pscustomobject]@{ Aside = [string[]]@(); Problems = [string[]]@() }
        if (-not (Invoke-DFConflictSetAside -Paths $aside.Path -Result $renamed -Tool $Tool.name)) { throw ($renamed.Problems -join '; ') }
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
        }
    }
    foreach ($step in $Plan.Steps | Where-Object Action -eq 'Link') {
        Start-DFSetupStep -Step $step -Run $Run -KeepReady:$KeepReady
        $link = New-DFToolLink -Path $step.Path -Target $step.Target
        # Without Developer Mode a file can't be linked: the tool uses it where it is, and the next plan has this step again.
        if ($link.Made) { Set-DFSetupLinkMade -Name $Tool.name -Path $step.Path } else { $Run.Notes += $link.Note }
    }
    foreach ($step in $Plan.Steps | Where-Object Action -eq 'Folder') {
        Start-DFSetupStep -Step $step -Run $Run -KeepReady:$KeepReady
        New-DFDirectory $step.Path 3>$null
        if (-not (Test-Path -LiteralPath $step.Path -PathType Container)) { throw "couldn't create $($step.Path)" }
    }
    # A setup script and the next manager's command read these, as they would in a session that loaded the tool.
    Set-DFToolLinkState -Name $Tool.name -Links $Plan.Links
    if ($Tool.xdg -and $Tool.xdg.method -eq 'env') { Set-DFToolXdgConfig -Tool $Tool -Skip (Get-DFToolLinkedVar -Name $Tool.name) }
}

function Set-DFSetupLinkMade {
    <#
    .SYNOPSIS
        Records that one of a tool's links was made.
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
            if ($artifact -and $artifact['type'] -eq 'link' -and $artifact['path'] -eq $Path) { $artifact['made'] = $true }
        }
    }
}

function Invoke-DFSetupConfiguration {
    <#
    .SYNOPSIS
        The Configure steps: copies default config files that were never recorded, then runs the setup script once.
    .DESCRIPTION
        Each file is recorded as soon as it is copied, so a run that continues
        never brings back one you deleted since. For a tool whose setup already
        ran, only the plan's new files are copied.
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
            Start-DFSetupStep -Step (New-DFSetupStep -Action SetupScript -Path $script) -Run $Run -KeepReady:$KeepReady
            Invoke-DFSetupScript -Tool $Tool -Path $script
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
    Start-DFSetupStep -Step $Step -Run $Run -KeepReady:$KeepReady
    $actions = @(Invoke-DFToolSeed -Tool $Tool -ToolsPath $Folder -Only $Step.Path -ErrorAction Stop)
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
