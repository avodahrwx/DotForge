#Requires -Version 7.2

# Install-DFTool's steps: which tools, what each needs, the answers, one plan, and the run.

function Get-DFInstallRequest {
    <#
    .SYNOPSIS
        The tools a call is about, and why each is wanted.
    .DESCRIPTION
        -Pending takes the installed tools in Tools, those they require, those
        you installed by name and those whose setup failed or that need action. It leaves alone
        excluded tools, those that wait until you adopt another installation,
        the ones you released, and skipped ones, unless Skip came from your config and your config now
        says something else. -Sync adds the tools in Tools, and
        what they require, that aren't installed, and leaves out the ones
        deleted from it.
    .PARAMETER Mode
        Missing, Name, Pending or Sync.
    .PARAMETER Name
        The names given.
    .PARAMETER ToolDb
        Every tool record.
    .PARAMETER IsAvailable
        { param($record) } -> whether that tool is installed.
    .PARAMETER Setting
        Get-DFExistingDataSetting's result.
    .PARAMETER ToolsPath
        Tools folder, when not the module's.
    .PARAMETER Finder
        New-DFManagerFinder's result, to let the package manager come along in whose folder a program is.
    .PARAMETER CanAsk
        Someone answers the question before the changes, so a released tool you named can come back.
    .OUTPUTS
        pscustomobject: Names (what a tool needs before the tool); Needed (those of them that only come along, because another one requires them); Mark (name -> config, manual or dependency); Config (the tools in Tools); Dropped (Sync: those deleted from it); Released (the tools left out because you released them).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][ValidateSet('Missing', 'Name', 'Pending', 'Sync')][string]$Mode,
        [AllowEmptyCollection()][string[]]$Name = @(),
        [Parameter(Mandatory)][hashtable]$ToolDb,
        [Parameter(Mandatory)][scriptblock]$IsAvailable,
        [hashtable]$Setting = @{},
        [pscustomobject]$Finder,
        [switch]$CanAsk,
        [string]$ToolsPath
    )
    $groups = Get-DFGroupDb
    $known = @($ToolDb.Keys)
    # What +manual and +managed pick is already here: your config doesn't ask for it, so it's never installed or marked as such.
    # Without a config file, a tool you name is one you installed by name, whatever an open shell still has of an earlier file.
    $tools = @(if ($Mode -ne 'Name' -or ${script:DFConfigProblem}?.Kind -ne 'NoFile') { Get-DFConfig Tools })
    $selected = @(Resolve-DFRequestedTools -Tools $tools -GroupDb $groups -RecordGroup (Get-DFRecordGroup) -KnownTools $known)
    $config = @($selected | Where-Object { -not (Test-DFRecordGroup $_.RequestedBy) } | ForEach-Object { $_.Name })
    $dropped = @(if ($Mode -eq 'Sync') { Get-DFSyncDropped -Selected @($selected | ForEach-Object { $_.Name }) -ToolDb $ToolDb })
    $asked = @(if ($Mode -eq 'Name') { Resolve-DFRequestedTools -Tools $Name -GroupDb $groups -KnownTools $known -Source 'Install-DFTool' })
    $wanted = @(if ($Mode -eq 'Name') { $asked } else { $excluded = @(Get-DFExcludedToolNames); $config | Where-Object { $_ -notin $excluded } | ForEach-Object { [pscustomobject]@{ Name = $_; RequestedBy = 'config' } } })
    $released = @(Select-DFReleasedName -Request $wanted -CanAsk:$CanAsk)
    $names = switch ($Mode) {
        'Missing' { @(Get-DFSessionTool -State Missing) + @(Get-DFMistakenTool -ToolDb $ToolDb -IsAvailable $IsAvailable) }
        'Name' { @($asked | ForEach-Object { $_.Name }) }
        'Pending' { @(Get-DFPendingCandidate -Config $config -ToolDb $ToolDb -IsAvailable $IsAvailable -Setting $Setting -ToolsPath $ToolsPath) }
        'Sync' { @(Get-DFPendingCandidate -Config $config -ToolDb $ToolDb -IsAvailable $IsAvailable -Setting $Setting -ToolsPath $ToolsPath -Without $dropped -IncludeMissing) }
    }
    $names = @($names | Where-Object { $ToolDb.ContainsKey($_) -and -not (Test-DFStandingRelease -Name $_) } | Select-Object -Unique)
    $needed = @(Get-DFOpenRequirement -Name $names -ToolDb $ToolDb -IsAvailable $IsAvailable -Setting $Setting -Finder $Finder -ToolsPath $ToolsPath -InstalledOnly:($Mode -in 'Pending', 'Sync'))
    $mark = @{}
    foreach ($tool in $names) { $mark[$tool] = if ($tool -in $config) { 'config' } elseif ($Mode -eq 'Name') { 'manual' } else { 'dependency' } }
    foreach ($tool in $needed) { $mark[$tool] = if ($tool -in $config) { 'config' } else { 'dependency' } }
    # -Pending and Sync look at those themselves, when Tools or the record brings them.
    $along = @(if ($Mode -in 'Pending', 'Sync') { $names | Where-Object { $mark[$_] -eq 'dependency' -and ((Get-DFSetupEntry -Name $_)['requestedBy'] ?? 'dependency') -eq 'dependency' } })
    $records = @($names + $needed | ForEach-Object { $ToolDb[$_] })
    $ordered = @(Invoke-DFTopoSort -Tools $records -ExtraEdges (Get-DFRequireEdge -Tools $records) | ForEach-Object { $_.name })
    [pscustomobject]@{ Names = [string[]]$ordered; Needed = [string[]]@($needed + $along); Mark = $mark; Config = [string[]]$config; Dropped = [string[]]$dropped; Released = [string[]]$released }
}

function Get-DFMistakenTool {
    <#
    .SYNOPSIS
        This shell's tools that aren't here, although the load found a program with their name: only another product has one. A load doesn't look whose it is.
    .PARAMETER ToolDb
        Every tool record.
    .PARAMETER IsAvailable
        Says whether a tool is installed, given its record.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][hashtable]$ToolDb, [Parameter(Mandatory)][scriptblock]$IsAvailable)
    foreach ($name in Get-DFSessionTool -State NotSetUp) { if ($ToolDb[$name] -and -not (& $IsAvailable $ToolDb[$name])) { $name } }
    # One that loaded may be asked whether it can be used here, which starts it. Whose app it is can be seen.
    foreach ($name in Get-DFSessionTool -State Active) { if ($ToolDb[$name] -and (Test-DFOtherAppOnly -Tool $ToolDb[$name])) { $name } }
}

function Get-DFRequireEdge {
    <#
    .SYNOPSIS
        The order requires asks for, as Invoke-DFTopoSort -ExtraEdges takes it.
    .PARAMETER Tools
        Tool records.
    .OUTPUTS
        System.Collections.Hashtable: tool name -> the tools it requires. Roles aren't in it.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param([AllowEmptyCollection()][object[]]$Tools = @())
    $edges = @{}
    foreach ($tool in $Tools) { $edges[$tool.name] = [string[]]@(Get-DFRequiredTool -Tool $tool) }
    $edges
}

function Get-DFRequirementObstacle {
    <#
    .SYNOPSIS
        Why a tool outside a run keeps the tools that need it from working: a text that follows its name. Nothing when it's ready for them.
    .PARAMETER Name
        The needed tool.
    .PARAMETER ToolDb
        Every tool record.
    .PARAMETER IsAvailable
        See Get-DFInstallRequest.
    .PARAMETER Setting
        Get-DFExistingDataSetting's result.
    .PARAMETER Uncertain
        See New-DFInstallRun.
    .PARAMETER For
        The tool that needs it.
    .PARAMETER ToolsPath
        The folder of a record that has none of its own.
    .OUTPUTS
        pscustomobject: Kind (Unknown, Excluded, Released, Uncertain, Missing, Skipped, NeedsAdoption, NotSetUp); Text. Nothing when there is no obstacle.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Name, [Parameter(Mandatory)][hashtable]$ToolDb, [Parameter(Mandatory)][scriptblock]$IsAvailable, [hashtable]$Setting = @{}, [hashtable]$Uncertain = @{}, [string]$For, [string]$ToolsPath)
    $tool = $ToolDb[$Name]
    $command = Get-DFSetupCommandName
    $kind, $text = if (-not $tool) { 'Unknown', "which DotForge doesn't know" }
        elseif ($Name -in @(Get-DFExcludedToolNames)) { 'Excluded', 'which is in ExcludeTools' }
        elseif (Test-DFStandingRelease -Name $Name) { 'Released', "which you released$(if ($For) { ". $(Get-DFReleasedCommand -Name $Name, $For -IsAvailable $IsAvailable -ToolDb $ToolDb)" })" }
        elseif ($Uncertain[$Name]) { 'Uncertain', $Uncertain[$Name] }
        elseif (-not (& $IsAvailable $tool)) { 'Missing', "which isn't installed: $(Get-DFNextCommand -For Missing -Name $Name)" }
        elseif (Test-DFSkipStands -Name $Name -Setting $Setting) { 'Skipped', "which you decided to leave alone: $command $Name -Existing Follow" }
        elseif ($Name -in @(Get-DFAdoptionWait)) { 'NeedsAdoption', "which waits until you adopt another installation of it: $(Get-DFNextCommand -For NotSetUp -Name $Name)" }
        else {
            $entry = Get-DFSetupEntry -Name $Name
            if (-not (Test-DFSetupFinished -Entry $entry) -and ($entry['state'] -or (Test-DFToolNeedsSetup -Tool $tool -ToolsPath $ToolsPath))) { 'NotSetUp', "which isn't set up: $command $Name" }
        }
    if ($kind) { [pscustomobject]@{ Kind = $kind; Text = $text } }
}

function Get-DFOpenRequirement {
    <#
    .SYNOPSIS
        The tools that others can't work without and that aren't ready for them, theirs included: they join the plan.
    .DESCRIPTION
        One that isn't installed, or is here and not set up. Not one that you
        excluded or told DotForge to leave alone: New-DFInstallRun holds back
        what needs it. What a tool without packages of its own comes with (npm
        comes with node) isn't installed for it: the plan says what to add.
    .PARAMETER Name
        The tools of the run.
    .PARAMETER ToolDb
        Every tool record.
    .PARAMETER IsAvailable
        See Get-DFInstallRequest.
    .PARAMETER Setting
        Get-DFExistingDataSetting's result.
    .PARAMETER ToolsPath
        The folder of a record that has none of its own.
    .PARAMETER InstalledOnly
        Only those that are on this PC.
    .PARAMETER Uncertain
        See New-DFInstallRun.
    .PARAMETER Finder
        New-DFManagerFinder's result, to let the package manager come along in whose folder a program is.
    .OUTPUTS
        System.String[].
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param(
        [AllowEmptyCollection()][string[]]$Name = @(),
        [Parameter(Mandatory)][hashtable]$ToolDb,
        [Parameter(Mandatory)][scriptblock]$IsAvailable,
        [hashtable]$Setting = @{},
        [hashtable]$Uncertain = @{},
        [pscustomobject]$Finder,
        [string]$ToolsPath,
        [switch]$InstalledOnly
    )
    $all = [System.Collections.Generic.List[string]]::new([string[]]$Name)
    for ($i = 0; $i -lt $all.Count; $i++) {
        $tool = $ToolDb[$all[$i]]
        $ownPackages = $tool.packages -and @($tool.packages.PSObject.Properties).Count
        foreach ($needed in Get-DFRequiredTool -Tool $tool) {
            if ($needed -in $all -or -not $ToolDb.ContainsKey($needed)) { continue }
            $obstacle = Get-DFRequirementObstacle -Name $needed -ToolDb $ToolDb -IsAvailable $IsAvailable -Setting $Setting -Uncertain $Uncertain -ToolsPath $ToolsPath
            # With nothing to set up it works as it is, unless its package manager has to be noted.
            $joins = $obstacle.Kind -eq 'NotSetUp' -or ($obstacle.Kind -eq 'Missing' -and $ownPackages -and -not $InstalledOnly) -or
                (-not $obstacle -and $Finder -and @(Get-DFFoundManager -Tool $ToolDb[$needed] -Finder $Finder).Count -eq 1)
            if ($joins) { $needed }
            # One that is ready can still need one that isn't.
            if ($joins -or -not $obstacle) { $all.Add($needed) }
        }
        # The manager whose folder it's in: set up too when that's possible, and no reason to hold the tool back.
        $manager = @(if ($Finder) { Get-DFFoundManager -Tool $tool -Finder $Finder })
        if ($manager.Count -ne 1 -or $manager[0] -in $all) { continue }
        $obstacle = Get-DFRequirementObstacle -Name $manager[0] -ToolDb $ToolDb -IsAvailable $IsAvailable -Setting $Setting -Uncertain $Uncertain -ToolsPath $ToolsPath
        if ($obstacle -and $obstacle.Kind -ne 'NotSetUp') { continue }
        $all.Add($manager[0])
        if (-not (Test-DFSetupFinished -Entry (Get-DFSetupEntry -Name $manager[0]))) { $manager[0] }
    }
}

function Get-DFPendingCandidate {
    <#
    .SYNOPSIS
        The installed tools -Pending looks at. Whether each still has something to do is its plan's to say.
    .PARAMETER Config
        The tools in Tools.
    .PARAMETER ToolDb
        Every tool record.
    .PARAMETER IsAvailable
        See Get-DFInstallRequest.
    .PARAMETER Setting
        See Get-DFInstallRequest.
    .PARAMETER ToolsPath
        See Get-DFInstallRequest.
    .PARAMETER Without
        Recorded tools to leave out.
    .PARAMETER IncludeMissing
        Also the tools in Tools, and what those require, that aren't installed.
    .OUTPUTS
        System.String[].
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param(
        [AllowEmptyCollection()][string[]]$Config = @(),
        [Parameter(Mandatory)][hashtable]$ToolDb,
        [Parameter(Mandatory)][scriptblock]$IsAvailable,
        [hashtable]$Setting = @{},
        [string]$ToolsPath,
        [AllowEmptyCollection()][string[]]$Without = @(),
        [switch]$IncludeMissing
    )
    $entries = (Get-DFMachineRecordState).Tools
    $excluded = @(Get-DFExcludedToolNames)
    $recorded = @(foreach ($tool in $entries.Keys) { if (-not (Test-DFReleasedEntry -Entry $entries[$tool]) -and ($entries[$tool]['requestedBy'] -or $entries[$tool]['state'] -in 'not-set-up', 'needs-action')) { $tool } })
    $waits = @(Get-DFAdoptionWait)
    $records = [System.Collections.Generic.List[object]]::new()
    $wanted = @{}
    foreach ($tool in @($Config) + @($recorded | Sort-Object) | Select-Object -Unique) {
        if ($tool -in $excluded -or $tool -in $Without -or -not $ToolDb.ContainsKey($tool) -or (Test-DFStandingRelease -Name $tool)) { continue }
        # Only its name, typed by someone, makes DotForge go over to another installation.
        if ($tool -in $waits -and (& $IsAvailable $ToolDb[$tool])) { continue }
        # Your config doesn't ask for it, and you uninstalled it: it isn't brought back.
        if ($IncludeMissing -and $tool -notin $Config -and -not (& $IsAvailable $ToolDb[$tool])) { continue }
        $records.Add($ToolDb[$tool])
        $wanted[$tool] = $ToolDb[$tool]
    }
    # Adds what they require, as a load does.
    $pathArgs = if ($ToolsPath) { @{ ToolsPath = $ToolsPath } } else { @{} }
    $by = @{}
    foreach ($record in $records) { if ($record.name -notin $Config) { $by[$record.name] = '+managed' } }
    $requirements = Resolve-DFToolRequirements -Records $records -ToolDb $wanted -RequestedBy $by -Excluded $excluded @pathArgs
    foreach ($record in $records) {
        # Gone, and no tool in Tools requires it: it isn't brought back.
        if ($requirements.FromRecord.ContainsKey($record.name) -and -not (& $IsAvailable $record)) { continue }
        if (Test-DFSkipStands -Name $record.name -Setting $Setting) { continue }
        if ($IncludeMissing -or (& $IsAvailable $record)) { $record.name }
    }
}

function Get-DFPendingMissing {
    <#
    .SYNOPSIS
        The tools in Tools that aren't installed: -Pending sets up installed tools only, so it leaves these.
    .PARAMETER Config
        The tools in Tools.
    .PARAMETER ToolDb
        Every tool record.
    .PARAMETER IsAvailable
        See Get-DFInstallRequest.
    .OUTPUTS
        System.String[].
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param([AllowEmptyCollection()][string[]]$Config = @(), [Parameter(Mandatory)][hashtable]$ToolDb, [Parameter(Mandatory)][scriptblock]$IsAvailable)
    $excluded = @(Get-DFExcludedToolNames)
    foreach ($tool in $Config) {
        if ($tool -notin $excluded -and $ToolDb.ContainsKey($tool) -and -not (& $IsAvailable $ToolDb[$tool]) -and -not (Test-DFStandingRelease -Name $tool)) { $tool }
    }
}

function Write-DFPendingMissing {
    <#
    .SYNOPSIS
        The last line of -Pending: what it didn't install, and the command that does. Nothing when there is none.
    .PARAMETER Name
        Get-DFPendingMissing's names.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param([AllowEmptyCollection()][string[]]$Name = @())
    if (-not $Name) { return }
    $names = if ($Name.Count -le 5) { $Name -join ', ' } else { "$($Name.Count) tools" }
    Write-Host "  Not installed: $names (Install-DFTool $(if ($Name.Count -eq 1) { $Name[0] } else { '-Missing' }))"
}

function Write-DFAdoptionWait {
    <#
    .SYNOPSIS
        The last line of -Pending and Sync-DFTool about the tools they left alone, because the installation in use was uninstalled and another one is here.
    .PARAMETER ToolDb
        Every tool record.
    .PARAMETER IsAvailable
        See Get-DFInstallRequest.
    .OUTPUTS
        None.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'Console text of Install-DFTool.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][hashtable]$ToolDb, [Parameter(Mandatory)][scriptblock]$IsAvailable)
    $excluded = @(Get-DFExcludedToolNames)
    $names = @(Get-DFAdoptionWait | Where-Object { $_ -notin $excluded -and $ToolDb[$_] -and (& $IsAvailable $ToolDb[$_]) })
    if (-not $names) { return }
    $one = $names.Count -eq 1
    Write-Host "  Left alone, because the installation$(if (-not $one) { 's' }) $(if ($one) { 'it' } else { 'they' }) used $(if ($one) { 'was' } else { 'were' }) uninstalled: $($names -join ', '). To adopt the one$(if (-not $one) { 's' }) that $(if ($one) { 'is' } else { 'are' }) here: $(Get-DFNextCommand -For NotSetUp -Name $names)"
}

function Get-DFSetupCommandName {
    <#
    .SYNOPSIS
        The command that messages name for a tool that is here: the one that is running.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()
    if (Test-DFLocalOnly) { 'Initialize-DFTool' } else { 'Install-DFTool' }
}

function Get-DFSetupDecision {
    <#
    .SYNOPSIS
        One tool's setup plan with its existing data decided, or why it can't go ahead.
    .PARAMETER Tool
        The tool record.
    .PARAMETER Answer
        Resolve-DFSetupChoice's Existing, Setting, Interactive and UseDefaults.
    .PARAMETER Redo
        See Get-DFToolSetupPlan.
    .PARAMETER Along
        The tool only comes along with one you asked for: what you decided about it before stands, and -Existing isn't about it.
    .PARAMETER ToolsPath
        The folder of a record that has none of its own.
    .OUTPUTS
        pscustomobject: Tool; Plan; ChosenBy; Action (Go, Ready, Skip, Undecided, Problem, or Download: its setup needs one, and nothing may be downloaded now); Reason;
        Earlier (a Skip that is in the record already).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [hashtable]$Answer = @{}, [switch]$Redo, [switch]$Along, [string]$ToolsPath)
    if ($Along) { $Answer = $Answer.Clone(); $Answer['Existing'] = '' }
    $decision = [pscustomobject]@{ Tool = $Tool.name; Plan = $null; ChosenBy = 'default'; Action = 'Go'; Reason = ''; Earlier = $false; NoData = $false }
    # Installing a tool by name asks again, when someone can answer. Adopting one doesn't: a list of what is here isn't a new decision.
    $adopting = Test-DFLocalOnly
    if (-not $Answer['Existing'] -and ($Along -or $Answer['UseDefaults'] -or $adopting) -and (Test-DFSkipStands -Name $Tool.name -Setting ($Answer['Setting'] ?? @{}))) {
        $decision.Action = 'Skip'
        $decision.Earlier = $true
        $decision.Reason = if ($adopting) { "left alone, as you decided earlier. To adopt it with your existing configuration: Initialize-DFTool $($Tool.name) -Existing Follow" }
            else { "left alone, as you decided earlier: Install-DFTool $($Tool.name) -Existing Follow uses your data" }
        return $decision
    }
    $decision.Plan = Get-DFToolSetupPlan -Tool $Tool -Redo:$Redo -ToolsPath $ToolsPath
    if ($decision.Plan.Question.Count) {
        $choice = Resolve-DFSetupChoice -Plan $decision.Plan @Answer
        $decision.ChosenBy = $choice.ChosenBy
        $decision.Reason = $choice.Reason
        if (-not $choice.Choice) { $decision.Action = 'Undecided'; return $decision }
        if ($choice.Choice -eq 'Skip') {
            $decision.Action = 'Skip'
            $decision.Reason = if ($choice.ChosenBy -eq 'config') { 'your config says to leave it alone (ExistingData); -Existing overrides that' } else { 'left alone, as you chose' }
            return $decision
        }
        $decision.Plan = Get-DFToolSetupPlan -Tool $Tool -Choice $choice.Choice -Redo:$Redo -ToolsPath $ToolsPath
    } elseif ($Answer['Existing']) {
        $decision.NoData = $true
    }
    if ($decision.Plan.Problem) { $decision.Action = 'Problem'; $decision.Reason = $decision.Plan.Problem }
    elseif ($adopting -and $decision.Plan.Download) { $decision.Action = 'Download'; $decision.Reason = "its setup needs a download: $($decision.Plan.Download). Install-DFTool $($Tool.name) downloads it" }
    elseif ($decision.Plan.Done) { $decision.Action = 'Ready' }
    $decision
}

function Get-DFNobodyToAskText {
    <#
    .SYNOPSIS
        What a command says when -Confirm was passed and nobody can answer.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()
    "DotForge: nothing was changed, because -Confirm asks a question and nobody can answer it here. Without -Confirm, the command goes on without one."
}

function Get-DFQuotedDecision {
    <#
    .SYNOPSIS
        Why a tool that this shell can't find isn't installed again: it's in a PATH folder that is written in quotes.
    .PARAMETER Tool
        The tool record.
    .OUTPUTS
        See Get-DFSetupDecision: Action is Problem. Nothing for every other tool.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool)
    $program = Get-DFQuotedProgram -Tool $Tool
    if (-not $program) { return }
    $reason = "it's installed in $(Format-DFHomePath ([IO.Path]::GetDirectoryName($program))), which is in quotes on PATH. PowerShell doesn't look there: take the quotes out of PATH, and open a new shell"
    [pscustomobject]@{ Tool = $Tool.name; Plan = $null; ChosenBy = 'default'; Action = 'Problem'; Reason = $reason; Earlier = $false }
}

function New-DFInstallRun {
    <#
    .SYNOPSIS
        Everything a call will do: the packages to install, and what setting each tool up changes. Asks what is still open; changes nothing.
    .DESCRIPTION
        A tool whose existing data stays undecided or is to be left alone isn't
        installed either, nor is anything that needs it touched: the package
        plan is made again without them.
    .PARAMETER Names
        The tools, what one needs before it.
    .PARAMETER Needed
        Those of them that only come along, because another one requires them.
    .PARAMETER ToolDb
        Every tool record.
    .PARAMETER IsAvailable
        See Get-DFInstallRequest.
    .PARAMETER Via
        Tool -> source, for this call.
    .PARAMETER Answer
        See Get-DFSetupDecision.
    .PARAMETER AskManager
        How to pick a manager for a source that has none: Default, Ask, or None to report it.
    .PARAMETER AskFinish
        Get-DFSetupCheck's Ask.
    .PARAMETER Uncertain
        Name -> text, for tools that may not be here: what follows the name when another tool needs one.
    .PARAMETER Redo
        For the tools in -Names: see Get-DFToolSetupPlan.
    .PARAMETER ToolsPath
        The folder of a record that has none of its own.
    .PARAMETER Finder
        New-DFManagerFinder's result, to let the package manager come along in whose folder a program is.
    .OUTPUTS
        pscustomobject: Install (New-DFInstallPlan's result); Decision (name -> Get-DFSetupDecision's result); Waiting (name -> Get-DFHeldBackTool's result);
        NeededBy (name -> the tools it only comes along for); Check (Get-DFSetupCheck's results).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][string[]]$Names,
        [AllowEmptyCollection()][string[]]$Needed = @(),
        [Parameter(Mandatory)][hashtable]$ToolDb,
        [Parameter(Mandatory)][scriptblock]$IsAvailable,
        [hashtable]$Via = @{},
        [hashtable]$Answer = @{},
        [ValidateSet('Default', 'Ask', 'None')][string]$AskManager = 'None',
        [ValidateSet('Default', 'Ask', 'Later', 'None')][string]$AskFinish = 'None',
        [hashtable]$Uncertain = @{},
        [pscustomobject]$Finder,
        [switch]$Redo,
        [string]$ToolsPath
    )
    $decision = [ordered]@{}
    $waiting = [ordered]@{}
    $install = [System.Collections.Generic.List[string]]::new()
    $setting = $Answer['Setting'] ?? @{}
    foreach ($name in $Names) {
        if (& $IsAvailable $ToolDb[$name]) { $decision[$name] = Get-DFSetupDecision -Tool $ToolDb[$name] -Answer $Answer -Along:($name -in $Needed) -Redo:($Redo -and $name -notin $Needed) -ToolsPath $ToolsPath }
        else { $install.Add($name) }
    }
    $choice = @{}
    $check = $null
    $Via = $Via.Clone()
    while ($true) {
        $plan = Resolve-DFInstallGap -Names $install.ToArray() -ToolDb $ToolDb -IsAvailable $IsAvailable -Via $Via -Choice $choice -AskManager $AskManager
        foreach ($item in $plan.Items) {
            if ($decision.Contains($item.Tool)) { continue }
            $asked = $item.Tool -in $Names -and $item.Tool -notin $Needed
            $decision[$item.Tool] = (Get-DFQuotedDecision -Tool $ToolDb[$item.Tool]) ??
                (Get-DFSetupDecision -Tool $ToolDb[$item.Tool] -Answer $Answer -Along:(-not $asked) -Redo:($Redo -and $asked) -ToolsPath $ToolsPath)
        }
        $back = Get-DFHeldBackTool -Decision $decision -Install $plan -Waiting $waiting -ToolDb $ToolDb -IsAvailable $IsAvailable -Setting $setting -Uncertain $Uncertain -ToolsPath $ToolsPath
        foreach ($name in $back.Keys) { $waiting[$name] = $back[$name]; $decision.Remove($name) }
        $drop = @($plan.Items | Where-Object { -not $decision.Contains($_.Tool) -or $decision[$_.Tool].Action -notin 'Go', 'Ready' } | ForEach-Object { $_.Tool })
        if (-not $drop) {
            if ($null -ne $check) { break }
            $check = @(Get-DFSetupCheck -Decision $decision -Install $plan -ToolDb $ToolDb -Ask $AskFinish)
            $finish = @($check | Where-Object { $_.Included -and $_.Finish.tool -notin $plan.Items.Tool } | ForEach-Object { $_.Finish })
            if (-not $finish) { break }
            foreach ($item in $finish) { if (-not $install.Contains($item.tool)) { $install.Add($item.tool); $Via[$item.tool] = $item.source } }
            continue
        }
        foreach ($name in $drop) { $null = $install.Remove($name) }
        foreach ($source in @($choice.Keys)) { if ($choice[$source] -in $drop) { $choice.Remove($source) } }
    }
    foreach ($item in @($check | Where-Object { $_.Included -and $_.Finish.tool -notin $plan.Items.Tool })) { $item.Included = $false; $item.Text = $item.Message }
    # For a list, -Existing is meant for the tools that have data. It's only worth a word when none has.
    $idle = @($decision.Values | Where-Object { ${_}?.NoData } | ForEach-Object { $_.Tool } | Sort-Object)
    if ($idle -and -not @($decision.Values | Where-Object ChosenBy -eq 'asked')) {
        Write-Warning "DotForge: $(Join-DFNameList -Name $idle) $(if ($idle.Count -eq 1) { 'has' } else { 'have' }) no existing data left to decide about, so -Existing isn't used for $(if ($idle.Count -eq 1) { 'it' } else { 'them' })."
    }
    $neededBy = @{}
    foreach ($name in $Needed) { $neededBy[$name] = [string[]]@(@($decision.Keys) + @($waiting.Keys) | Where-Object { $name -in @(Get-DFRequiredTool -Tool $ToolDb[$_]) -or ($Finder -and $name -eq (@(Get-DFFoundManager -Tool $ToolDb[$_] -Finder $Finder) -join ',')) } | Sort-Object) }
    $run = [pscustomobject]@{ Install = $plan; Decision = $decision; Waiting = $waiting; NeededBy = $neededBy; Check = @($check); Remark = [string[]]@() }
    if ($Finder) { $run.Remark = [string[]]@(Get-DFManagerRemark -Run $run -Finder $Finder) }
    $run
}

function Get-DFHeldBackTool {
    <#
    .SYNOPSIS
        The tools of a run that can't go on, because one they need can't.
    .DESCRIPTION
        A tool that is set up already, with nothing left to do, isn't held back.
    .PARAMETER Decision
        Name -> Get-DFSetupDecision's result, of the tools that are here and those to install.
    .PARAMETER Install
        New-DFInstallPlan's result.
    .PARAMETER Waiting
        The ones held back before.
    .PARAMETER ToolDb
        Every tool record.
    .PARAMETER IsAvailable
        See Get-DFInstallRequest.
    .PARAMETER Setting
        Get-DFExistingDataSetting's result.
    .PARAMETER Uncertain
        See New-DFInstallRun.
    .PARAMETER ToolsPath
        The folder of a record that has none of its own.
    .OUTPUTS
        System.Collections.Specialized.OrderedDictionary: name -> pscustomobject: Needs (the tool it waits for); Text.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][System.Collections.Specialized.OrderedDictionary]$Decision,
        [Parameter(Mandatory)][pscustomobject]$Install,
        [Parameter(Mandatory)][System.Collections.Specialized.OrderedDictionary]$Waiting,
        [Parameter(Mandatory)][hashtable]$ToolDb,
        [Parameter(Mandatory)][scriptblock]$IsAvailable,
        [hashtable]$Setting = @{},
        [hashtable]$Uncertain = @{},
        [string]$ToolsPath
    )
    $held = [ordered]@{}
    $item = @{}
    foreach ($entry in $Install.Items) { $item[$entry.Tool] = $entry }
    $gap = @($Install.Gaps | ForEach-Object { $_.Tool; $_.Dependents })
    do {
        $more = $false
        foreach ($name in @($Decision.Keys)) {
            $own = $Decision[$name]
            if ($held.Contains($name) -or $own.Action -notin 'Go', 'Ready') { continue }
            if ($own.Action -eq 'Ready' -and (Test-DFSetupFinished -Entry (Get-DFSetupEntry -Name $name))) { continue }
            foreach ($needed in @(Get-DFRequiredTool -Tool $ToolDb[$name]) + @($item[$name]?.DependsOn) | Where-Object { $_ } | Select-Object -Unique) {
                $text = if ($held.Contains($needed) -or $Waiting.Contains($needed) -or $needed -in $gap) { "waits on $needed" }
                    elseif ($Decision.Contains($needed)) { if ($Decision[$needed].Action -notin 'Go', 'Ready') { "waits on $needed" } }
                    elseif ($obstacle = Get-DFRequirementObstacle -Name $needed -ToolDb $ToolDb -IsAvailable $IsAvailable -Setting $Setting -Uncertain $Uncertain -For $name -ToolsPath $ToolsPath) { "needs $needed, $($obstacle.Text)" }
                if (-not $text) { continue }
                $held[$name] = [pscustomobject]@{ Needs = $needed; Text = $text }
                $more = $true
                break
            }
        }
    } while ($more)
    $held
}

function Resolve-DFInstallGap {
    <#
    .SYNOPSIS
        The package plan, after picking a manager for each source that has none.
    .PARAMETER Names
        The tools to install.
    .PARAMETER ToolDb
        Every tool record.
    .PARAMETER IsAvailable
        See Get-DFInstallRequest.
    .PARAMETER Via
        Tool -> source, for this call.
    .PARAMETER Choice
        Source -> manager. Answers are added, so a second call doesn't ask again.
    .PARAMETER AskManager
        See New-DFInstallRun.
    .OUTPUTS
        New-DFInstallPlan's result.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][string[]]$Names,
        [Parameter(Mandatory)][hashtable]$ToolDb,
        [Parameter(Mandatory)][scriptblock]$IsAvailable,
        [hashtable]$Via = @{},
        [Parameter(Mandatory)][hashtable]$Choice,
        [Parameter(Mandatory)][string]$AskManager
    )
    if (-not $Names) { return [pscustomobject]@{ Items = @(); Stages = @(); Gaps = @() } }
    # One that has to load for its programs to be found: you released it, so it doesn't load.
    $onPC = $IsAvailable   # (The plan calls its own copy $IsAvailable, and that would be this one.)
    $canUse = { param($Record) (& $onPC $Record) -and -not (@($Record.installs | Where-Object { ${_}?.foundAfterLoad }).Count -and (Test-DFStandingRelease -Name $Record.name)) }
    while ($true) {
        $plan = New-DFInstallPlan -Name $Names -ToolDb $ToolDb -IsAvailable $canUse -Choice $Choice -Via $Via
        foreach ($gap in $plan.Gaps | Where-Object { $_.Options }) {
            $released = @($gap.Options | Where-Object { Test-DFStandingRelease -Name $_ })
            if (-not $released) { continue }
            $gap.Options = [string[]]@($gap.Options | Where-Object { $_ -notin $released })
            # Another one can still be picked. Without one, it's yours to decide.
            $gap.Reason = "needs a manager for $($gap.Source), and you released $(Join-DFNameList -Name $released). To install $(if ($released.Count -eq 1) { 'both' } else { 'one with it' }): $(Get-DFNextCommand -For Missing -Name $released[0], $gap.Tool)"
        }
        $open = @($plan.Gaps | Where-Object { $_.Options -and $_.Source -and -not $Choice.ContainsKey($_.Source) })
        if (-not $open -or $AskManager -eq 'None') { return $plan }
        $gap = $open[0]
        $Choice[$gap.Source] = if ($AskManager -eq 'Default') { $gap.Options[0] }
            else { Read-DFInstallChoice -Prompt "$($gap.Tool) needs a manager for $($gap.Source)" -Options $gap.Options -Default $gap.Options[0] }
    }
}

function Write-DFInstallRun {
    <#
    .SYNOPSIS
        Prints what a run will install and change.
    .PARAMETER Run
        New-DFInstallRun's result.
    .PARAMETER Ready
        Also name the tools that are new to DotForge and need no changes.
    .OUTPUTS
        None.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'The plan is console text shown before a question.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Run, [switch]$Ready)
    Write-DFInstallPlan -Plan $Run.Install -NeededBy $Run.NeededBy
    $installing = @($Run.Install.Items | ForEach-Object { $_.Tool })
    # A tool on its install line with nothing else to change needs no second line.
    $plans = @($Run.Decision.Values | Where-Object { ($_.Action -eq 'Go' -and ($_.Tool -notin $installing -or $_.Plan.Steps.Count)) -or ($_.Action -in 'Go', 'Ready' -and $_.Plan.Newer) } | ForEach-Object { $_.Plan })
    $neededBy = @{}
    foreach ($name in $Run.NeededBy.Keys) { if ($name -notin $installing) { $neededBy[$name] = $Run.NeededBy[$name] } }
    $managed = @(if ($Ready) { Get-DFSetUpTool })
    $plain = @(if ($Ready) { $Run.Decision.Values | Where-Object { $_.Action -eq 'Ready' -and $_.Tool -notin $installing -and $_.Tool -notin $managed } | ForEach-Object { $_.Tool } })
    Write-DFToolSetupPlan -Plan $plans -NeededBy $neededBy -Plain $plain
    Write-DFRunRemark -Run $Run -Plan $plans
    Write-DFReleasedAgain -Name @(Get-DFReleasedAgain -Run $Run)
}

function Write-DFRunRemark {
    <#
    .SYNOPSIS
        What to know about a run's plan: what a tool still misses, and when desktop settings count.
    .PARAMETER Run
        New-DFInstallRun's result.
    .PARAMETER Plan
        The setup plans that are carried out.
    .OUTPUTS
        None.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'The plan is console text shown before a question.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Run, [AllowEmptyCollection()][object[]]$Plan = @())
    foreach ($check in $Run.Check | Where-Object Text) { Write-Host "  $($check.Tool): $($check.Text)" -ForegroundColor Yellow }
    foreach ($text in $Run.Remark) { Write-Host "  $text" }
    if (@($Plan | ForEach-Object { $_.Steps } | Where-Object Action -in 'DesktopVariable', 'DesktopPath')) {
        Write-Host '  Desktop settings go to your Windows user environment. Programs that are already running see them after a restart.'
    }
}

function Get-DFInstallRunQuestion {
    <#
    .SYNOPSIS
        The confirmation for a run, or nothing when there is nothing to confirm.
    .PARAMETER Run
        New-DFInstallRun's result.
    .PARAMETER Removal
        Get-DFSyncRemoval's rows.
    .PARAMETER GitRelease
        Get-DFSyncGitRelease's tools.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Run, [AllowEmptyCollection()][object[]]$Removal = @(), [AllowEmptyCollection()][string[]]$GitRelease = @())
    $installing = @($Run.Install.Items | ForEach-Object { $_.Tool })
    $only = @($Run.Decision.Values | Where-Object { $_.Action -eq 'Go' -and $_.Tool -notin $installing }).Count
    $count = { param($Number) "$Number tool$(if ($Number -ne 1) { 's' })" }
    $uninstall = @($Removal | Where-Object Action -eq 'Uninstall').Count
    $again = @(Get-DFReleasedAgain -Run $Run)
    # Nothing to set up, and still a change: you released it.
    $manage = @($Run.Decision.Values | Where-Object { $_.Action -eq 'Ready' -and $_.Tool -in $again -and $_.Tool -notin $installing }).Count
    $parts = @(
        if ($installing) { "install $(& $count $installing.Count)" }
        if ($only) { if ($installing) { "set up $only more" } else { "set up $(& $count $only)" } }
        if ($manage) { if ($installing -or $only) { "manage $manage more" } else { "manage $(& $count $manage)" } }
        if ($uninstall) { "uninstall $(& $count $uninstall)" }
        if ($GitRelease) { 'put your git settings back' }
    )
    if (-not $parts) { return }
    $text = if ($parts.Count -eq 1) { $parts[0] } else { "$($parts[0..($parts.Count - 2)] -join ', ') and $($parts[-1])" }
    $text += Format-DFReleasedCount -Released $again.Count -All ($installing.Count + $only + $manage)
    if ($again -or $parts.Count -gt 1) { $text += ',' }
    "$($text.Substring(0, 1).ToUpperInvariant())$($text.Substring(1)) as planned above?"
}

function Get-DFInstallHeldResult {
    <#
    .SYNOPSIS
        Result rows for the tools a run leaves as they are.
    .PARAMETER Run
        New-DFInstallRun's result.
    .OUTPUTS
        pscustomobject[]: Tool, Result (Undecided, Skipped, NotSetUp), Detail.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Run)
    $result = @{ Undecided = 'Undecided'; Skip = 'Skipped'; Problem = 'NotSetUp' }
    foreach ($item in $Run.Decision.Values) {
        if ($result.ContainsKey($item.Action)) { [pscustomobject]@{ Tool = $item.Tool; Result = $result[$item.Action]; Detail = $item.Reason } }
    }
    foreach ($name in $Run.Waiting.Keys) { [pscustomobject]@{ Tool = $name; Result = 'Skipped'; Detail = $Run.Waiting[$name].Text } }
}

function Invoke-DFInstallRun {
    <#
    .SYNOPSIS
        Carries a run out: sets up what is here, then installs the rest, setting each stage up before the next. A tool whose needed tool fails isn't touched.
    .PARAMETER Run
        New-DFInstallRun's result.
    .PARAMETER ToolDb
        Every tool record.
    .PARAMETER IsAvailable
        { param($record) } -> whether that tool is installed now, with no cached answer.
    .PARAMETER Mark
        Get-DFInstallRequest's Mark, for the tools that are only recorded once what they need is ready (Get-DFLateReadyTool).
    .PARAMETER ToolsPath
        Tools folder, when not the module's.
    .OUTPUTS
        pscustomobject[]: Tool, Result (SetUp, Ready, Installed, NotSetUp, Failed, Skipped, NotFound), Detail.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Mark', Justification = 'Used inside the script block that sets a tool up.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][pscustomobject]$Run,
        [Parameter(Mandatory)][hashtable]$ToolDb,
        [Parameter(Mandatory)][scriptblock]$IsAvailable,
        [hashtable]$Mark = @{},
        [string]$ToolsPath
    )
    $pathArgs = if ($ToolsPath) { @{ ToolsPath = $ToolsPath } } else { @{} }
    foreach ($item in $Run.Decision.Values) {
        if ($item.Action -ne 'Skip' -or $item.Earlier) { continue }
        try { Set-DFToolSkipped -Name $item.Tool -ChosenBy $item.ChosenBy }
        catch { Write-Warning "DotForge: couldn't record that $($item.Tool) is skipped ($($_.Exception.Message))." }
    }
    $installing = @($Run.Install.Items | ForEach-Object { $_.Tool })
    $setup = @{}
    foreach ($name in $installing) { $setup[$name] = $Run.Decision[$name] }
    # What others build on first, as a load orders them. What needs a tool that is still to be installed comes after that.
    $records = @($Run.Decision.Values | Where-Object { $_.Tool -notin $installing -and $_.Action -in 'Go', 'Ready' } | ForEach-Object { $ToolDb[$_.Tool] })
    $here = @(Invoke-DFTopoSort -Tools $records -ExtraEdges (Get-DFRequireEdge -Tools $records) | Where-Object { $_ })
    $after = [System.Collections.Generic.List[string]]::new()
    foreach ($tool in $here) { if (@(Get-DFRequiredTool -Tool $tool | Where-Object { $_ -in $installing -or $_ -in $after }).Count) { $after.Add($tool.name) } }
    $late = @(Get-DFLateReadyTool -Run $Run -ToolDb $ToolDb)
    Set-DFSetupHold -Name $installing
    $rows = [System.Collections.Generic.List[object]]::new()
    $setUpHere = {
        param([object[]]$Tools)
        foreach ($tool in $Tools) {
            $row = Invoke-DFHereSetup -Tool $tool -Setup $Run.Decision[$tool.name] -Earlier $rows.ToArray() -ToolDb $ToolDb @pathArgs
            if ($row.Result -eq 'Ready' -and $tool.name -in $late) { $null = Save-DFReadyTool -Run $Run -ToolDb $ToolDb -Mark $Mark -Only $tool.name }
            $rows.Add($row)
        }
    }
    try {
        & $setUpHere @($here | Where-Object { $_.name -notin $after })
        if ($installing) {
            $broken = @($rows | Where-Object Result -eq 'NotSetUp' | ForEach-Object { $_.Tool })
            foreach ($row in Invoke-DFInstallPlan -Plan $Run.Install -ToolDb $ToolDb -IsAvailable $IsAvailable -Setup $setup -NotSetUp $broken @pathArgs) { $rows.Add($row) }
        }
        & $setUpHere @($here | Where-Object { $_.name -in $after })
        $rows.ToArray()
    } finally { Set-DFSetupHold; Stop-DFSetupRun }
}

function Invoke-DFHereSetup {
    <#
    .SYNOPSIS
        Sets one tool up that is on this PC, unless one it needs isn't ready for it.
    .PARAMETER Tool
        The tool record.
    .PARAMETER Setup
        Its Get-DFSetupDecision result: Go or Ready.
    .PARAMETER Earlier
        The rows of the tools before it.
    .PARAMETER ToolDb
        Every tool record.
    .PARAMETER ToolsPath
        Tools folder, when not the module's.
    .OUTPUTS
        pscustomobject: Tool, Result (SetUp, Ready or NotSetUp), Detail.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][pscustomobject]$Tool,
        [Parameter(Mandatory)][pscustomobject]$Setup,
        [AllowEmptyCollection()][object[]]$Earlier = @(),
        [Parameter(Mandatory)][hashtable]$ToolDb,
        [string]$ToolsPath
    )
    $row = { param($Result, $Detail) [pscustomobject]@{ Tool = $Tool.name; Result = $Result; Detail = $Detail } }
    if ($Setup.Action -eq 'Ready' -and (Test-DFSetupFinished -Entry (Get-DFSetupEntry -Name $Tool.name))) { return & $row 'Ready' 'installed and set up' }
    $needed = @(Get-DFRequiredTool -Tool $Tool)
    $open = $Earlier | Where-Object { $_.Tool -in $needed -and $_.Result -in 'NotSetUp', 'Failed', 'Skipped', 'NotFound' } | Select-Object -First 1
    if ($open) {
        return & $row 'NotSetUp' "needs $($open.Tool), which $(switch ($open.Result) { 'Failed' { 'failed' } 'NotFound' { "isn't found yet: open a new shell" } default { "isn't set up" } })"
    }
    if ($Setup.Action -eq 'Ready') { return & $row 'Ready' 'installed and set up' }
    $pathArgs = if ($ToolsPath) { @{ ToolsPath = $ToolsPath } } else { @{} }
    $why = Invoke-DFInstalledToolSetup -Tool $Tool -Setup $Setup -Before (Get-DFInstallerVariable -Tool $Tool) -ToolDb $ToolDb @pathArgs
    if ($why) { & $row 'NotSetUp' $why.Reason } else { & $row 'SetUp' 'set up' }
}

function Get-DFLateReadyTool {
    <#
    .SYNOPSIS
        The tools of a run with nothing to set up that aren't recorded before it starts, because something they need is still to be set up or installed.
    .PARAMETER Run
        New-DFInstallRun's result.
    .PARAMETER ToolDb
        Every tool record.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Run, [Parameter(Mandatory)][hashtable]$ToolDb)
    $open = [System.Collections.Generic.List[string]]::new([string[]]@(@($Run.Decision.Values | Where-Object Action -eq 'Go' | ForEach-Object { $_.Tool }) + @($Run.Install.Items | ForEach-Object { $_.Tool })))
    do {
        $more = @($Run.Decision.Values | Where-Object { $_.Action -eq 'Ready' -and $_.Tool -notin $open -and @(Get-DFRequiredTool -Tool $ToolDb[$_.Tool] | Where-Object { $_ -in $open }).Count } | ForEach-Object { $_.Tool })
        foreach ($name in $more) { $open.Add($name); if (-not (Test-DFSetupFinished -Entry (Get-DFSetupEntry -Name $name))) { $name } }
    } while ($more)
}

function Complete-DFInstallRun {
    <#
    .SYNOPSIS
        Records why each tool is here, loads the tools in this session, and says which ones new shells don't load.
    .PARAMETER Result
        Invoke-DFInstallRun's rows. A tool the session can't load becomes NotActive.
    .PARAMETER Mark
        Get-DFInstallRequest's Mark. A tool without one was installed for another: dependency.
    .PARAMETER ToolsPath
        Tools folder, when not the module's.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Result,
        [Parameter(Mandatory)][hashtable]$Mark,
        [string]$ToolsPath
    )
    $pathArgs = if ($ToolsPath) { @{ ToolsPath = $ToolsPath } } else { @{} }
    # One that only waited for a tool whose setup failed wasn't touched: it gets no entry.
    $here = @($Result | Where-Object { $_.Result -in 'Installed', 'SetUp', 'Ready', 'NotFound' -or ($_.Result -eq 'NotSetUp' -and (Get-DFSetupEntry -Name $_.Tool).Count) })
    $marks = @{}
    foreach ($row in $here) { $marks[$row.Tool] = $Mark[$row.Tool] ?? 'dependency' }
    try { Set-DFToolRequestedBy -Mark $marks }
    catch { Write-Warning "DotForge: couldn't record the tools you asked for ($($_.Exception.Message)); new shells may not load them." }

    $load = @($here | Where-Object {
        $_.Result -in 'Installed', 'SetUp' -or
        # Set up before, and only a new step failed: it still works.
        ($_.Result -in 'Ready', 'NotSetUp' -and (Test-DFSetupFinished -Entry (Get-DFSetupEntry -Name $_.Tool)) -and -not (Test-DFToolActive $_.Tool))
    } | ForEach-Object { $_.Tool })
    if ($load) {
        Register-DFTool -Name $load @pathArgs
        Set-DFInstallActivationResult -Result $Result
    }
    # No shell loads a tool until its setup works, so one that failed has nothing to say here.
    $byName = @($marks.Keys | Where-Object { $marks[$_] -eq 'manual' -and (Test-DFSetupFinished -Entry (Get-DFSetupEntry -Name $_)) } | Sort-Object)
    if ($byName) { Write-DFNewShellNotice -Name $byName @pathArgs }
}

function Write-DFNewShellNotice {
    <#
    .SYNOPSIS
        Says which of the tools you installed by name a new shell won't load, and the line that changes that.
    .PARAMETER Name
        The tools, set up.
    .PARAMETER ToolsPath
        Tools folder, when not the module's.
    .OUTPUTS
        None.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'Advice for the person who ran the command, not output for a script.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][string[]]$Name, [string]$ToolsPath)
    $pathArgs = if ($ToolsPath) { @{ ToolsPath = $ToolsPath } } else { @{} }
    $excluded = @(Get-DFExcludedToolNames)
    foreach ($tool in $Name | Where-Object { $_ -in $excluded }) { Write-Warning "DotForge: $tool is in ExcludeTools, so new shells won't load it." }
    $noFile = $script:DFConfigProblem -and $script:DFConfigProblem.Kind -eq 'NoFile'
    $loads = @(if (-not $noFile) { Get-DFLoadName -Request @(Get-DFSessionRequest -KnownTools @(Get-DFToolNames @pathArgs) 3>$null) @pathArgs })
    $left = @($Name | Where-Object { $_ -notin $excluded -and $_ -notin $loads })
    if (-not $left) { return }
    $here = -not @($left | Where-Object { -not (Test-DFToolActive $_) })
    $lead = if ($here) { "$($left -join ', ') $(if ($left.Count -eq 1) { 'is' } else { 'are' }) loaded in this shell only. For every new shell," } else { "New shells won't load $($left -join ', '). To change that," }
    $place = Get-DFToolsPlace
    $quoted = @($left | ForEach-Object { "'$_'" })
    $what = if ($quoted.Count -eq 1) { "$($quoted[0]) or '+manual'" } else { "$($quoted -join ', '), or only '+manual'," }
    $how = if ($noFile) { "make $($place.Text) with this line: @{ Tools = @('+manual') }" } else { "add $what to Tools in $($place.Text)." }
    Write-Host "DotForge: $lead $how"
}
