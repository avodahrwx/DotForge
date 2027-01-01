#Requires -Version 7.2

# Install-DFTool's steps: which tools, what each needs, the answers, one plan, and the run.

function Get-DFInstallRequest {
    <#
    .SYNOPSIS
        The tools a call is about, and why each is wanted.
    .DESCRIPTION
        -Pending takes the installed tools in Tools, those they require, those
        you installed by name and those whose setup failed or that need action. It leaves alone
        excluded tools and skipped ones, unless Skip came from your config and
        your config now says something else. -Sync adds the tools in Tools, and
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
    .OUTPUTS
        pscustomobject: Names; Needed (those of them you didn't name, because a named tool requires them); Mark (name -> config, manual or dependency); Config (the tools in Tools); Dropped (Sync: those deleted from it).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][ValidateSet('Missing', 'Name', 'Pending', 'Sync')][string]$Mode,
        [AllowEmptyCollection()][string[]]$Name = @(),
        [Parameter(Mandatory)][hashtable]$ToolDb,
        [Parameter(Mandatory)][scriptblock]$IsAvailable,
        [hashtable]$Setting = @{},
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
    $names = switch ($Mode) {
        'Missing' { @(Get-DFSessionTool -State Missing) }
        'Name' { @(Resolve-DFRequestedTools -Tools $Name -GroupDb $groups -KnownTools $known -Source 'Install-DFTool' | ForEach-Object { $_.Name }) }
        'Pending' { @(Get-DFPendingCandidate -Config $config -ToolDb $ToolDb -IsAvailable $IsAvailable -Setting $Setting -ToolsPath $ToolsPath) }
        'Sync' { @(Get-DFPendingCandidate -Config $config -ToolDb $ToolDb -IsAvailable $IsAvailable -Setting $Setting -ToolsPath $ToolsPath -Without $dropped -IncludeMissing) }
    }
    $names = @($names | Where-Object { $ToolDb.ContainsKey($_) } | Select-Object -Unique)
    $needed = @(if ($Mode -eq 'Name') { Get-DFMissingRequirement -Name $names -ToolDb $ToolDb -IsAvailable $IsAvailable })
    $mark = @{}
    foreach ($tool in $names) { $mark[$tool] = if ($tool -in $config) { 'config' } elseif ($Mode -eq 'Name') { 'manual' } else { 'dependency' } }
    foreach ($tool in $needed) { $mark[$tool] = if ($tool -in $config) { 'config' } else { 'dependency' } }
    [pscustomobject]@{ Names = [string[]]@($names + $needed); Needed = [string[]]$needed; Mark = $mark; Config = [string[]]$config; Dropped = [string[]]$dropped }
}

function Get-DFMissingRequirement {
    <#
    .SYNOPSIS
        The tools that named ones can't work without and that aren't installed, theirs included: they join the plan.
    .DESCRIPTION
        Tools only: a required role is yours to fill. A tool without packages
        of its own (npm comes with node) is left to the plan, which says what
        to add. One you excluded isn't added.
    .PARAMETER Name
        The named tools.
    .PARAMETER ToolDb
        Every tool record.
    .PARAMETER IsAvailable
        See Get-DFInstallRequest.
    .OUTPUTS
        System.String[].
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param([AllowEmptyCollection()][string[]]$Name = @(), [Parameter(Mandatory)][hashtable]$ToolDb, [Parameter(Mandatory)][scriptblock]$IsAvailable)
    $excluded = @(Get-DFExcludedToolNames)
    $all = [System.Collections.Generic.List[string]]::new([string[]]$Name)
    for ($i = 0; $i -lt $all.Count; $i++) {
        $tool = $ToolDb[$all[$i]]
        if (-not $tool.packages -or -not @($tool.packages.PSObject.Properties).Count) { continue }
        foreach ($entry in $tool.requires) {
            $reference = ConvertFrom-DFToolReference -Reference $entry
            if ($reference.Kind -ne 'Tool' -or $reference.Name -in $all -or $reference.Name -in $excluded -or -not $ToolDb.ContainsKey($reference.Name)) { continue }
            if (-not (& $IsAvailable $ToolDb[$reference.Name])) { $all.Add($reference.Name); $reference.Name }
        }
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
    $recorded = @(foreach ($tool in $entries.Keys) { if ($entries[$tool]['requestedBy'] -or $entries[$tool]['state'] -in 'not-set-up', 'needs-action') { $tool } })
    $records = [System.Collections.Generic.List[object]]::new()
    $wanted = @{}
    foreach ($tool in @($Config) + @($recorded | Sort-Object) | Select-Object -Unique) {
        if ($tool -in $excluded -or $tool -in $Without -or -not $ToolDb.ContainsKey($tool)) { continue }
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
        $entry = if ($entries.ContainsKey($record.name)) { $entries[$record.name] } else { @{} }
        if ($entry['state'] -eq 'skipped') {
            $intent = $Setting[$record.name] ?? $Setting['*'] ?? 'Ask'
            if ($entry['chosenBy'] -ne 'config' -or $intent -eq 'Skip') { continue }
        }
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
        if ($tool -notin $excluded -and $ToolDb.ContainsKey($tool) -and -not (& $IsAvailable $ToolDb[$tool])) { $tool }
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
    .PARAMETER ToolsPath
        The folder of a record that has none of its own.
    .OUTPUTS
        pscustomobject: Tool; Plan; ChosenBy; Action (Go, Ready, Skip, Undecided or Problem); Reason.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [hashtable]$Answer = @{}, [switch]$Redo, [string]$ToolsPath)
    $decision = [pscustomobject]@{ Tool = $Tool.name; Plan = Get-DFToolSetupPlan -Tool $Tool -Redo:$Redo -ToolsPath $ToolsPath; ChosenBy = 'default'; Action = 'Go'; Reason = '' }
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
        Write-Warning "DotForge: $($Tool.name) has no existing data left to decide about, so -Existing isn't used for it."
    }
    if ($decision.Plan.Problem) { $decision.Action = 'Problem'; $decision.Reason = $decision.Plan.Problem }
    elseif ($decision.Plan.Done) { $decision.Action = 'Ready' }
    $decision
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
    [pscustomobject]@{ Tool = $Tool.name; Plan = $null; ChosenBy = 'default'; Action = 'Problem'; Reason = $reason }
}

function New-DFInstallRun {
    <#
    .SYNOPSIS
        Everything a call will do: the packages to install, and what setting each tool up changes. Asks what is still open; changes nothing.
    .DESCRIPTION
        A tool whose existing data stays undecided or is to be left alone isn't
        installed either, nor is anything that needs it: the package plan is
        made again without them.
    .PARAMETER Names
        The tools.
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
    .PARAMETER Redo
        For the tools in -Names: see Get-DFToolSetupPlan.
    .PARAMETER ToolsPath
        The folder of a record that has none of its own.
    .OUTPUTS
        pscustomobject: Install (New-DFInstallPlan's result); Decision (name -> Get-DFSetupDecision's result); Waiting (name -> what it waits for); Check (Get-DFSetupCheck's results).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][string[]]$Names,
        [Parameter(Mandatory)][hashtable]$ToolDb,
        [Parameter(Mandatory)][scriptblock]$IsAvailable,
        [hashtable]$Via = @{},
        [hashtable]$Answer = @{},
        [ValidateSet('Default', 'Ask', 'None')][string]$AskManager = 'None',
        [ValidateSet('Default', 'Ask', 'Later', 'None')][string]$AskFinish = 'None',
        [switch]$Redo,
        [string]$ToolsPath
    )
    $decision = [ordered]@{}
    $waiting = [ordered]@{}
    $install = [System.Collections.Generic.List[string]]::new()
    foreach ($name in $Names) {
        if (& $IsAvailable $ToolDb[$name]) { $decision[$name] = Get-DFSetupDecision -Tool $ToolDb[$name] -Answer $Answer -Redo:$Redo -ToolsPath $ToolsPath }
        else { $install.Add($name) }
    }
    $choice = @{}
    $check = $null
    $Via = $Via.Clone()
    while ($true) {
        $plan = Resolve-DFInstallGap -Names $install.ToArray() -ToolDb $ToolDb -IsAvailable $IsAvailable -Via $Via -Choice $choice -AskManager $AskManager
        foreach ($item in $plan.Items) {
            if ($decision.Contains($item.Tool)) { continue }
            $decision[$item.Tool] = (Get-DFQuotedDecision -Tool $ToolDb[$item.Tool]) ??
                (Get-DFSetupDecision -Tool $ToolDb[$item.Tool] -Answer $Answer -Redo:($Redo -and $item.Tool -in $Names) -ToolsPath $ToolsPath)
        }
        $held = @($plan.Items | Where-Object { $decision[$_.Tool].Action -notin 'Go', 'Ready' } | ForEach-Object { $_.Tool })
        if (-not $held) {
            if ($null -ne $check) { break }
            # Asked once, when it's clear which tools go ahead. What fixes a check joins the plan, from the
            # source the check names, even when you have that tool from elsewhere.
            $check = @(Get-DFSetupCheck -Decision $decision -Install $plan -ToolDb $ToolDb -Ask $AskFinish)
            $finish = @($check | Where-Object { $_.Included -and $_.Finish.tool -notin $plan.Items.Tool } | ForEach-Object { $_.Finish })
            if (-not $finish) { break }
            foreach ($item in $finish) { if (-not $install.Contains($item.tool)) { $install.Add($item.tool); $Via[$item.tool] = $item.source } }
            continue
        }
        $drop = [System.Collections.Generic.List[string]]::new([string[]]$held)
        do {
            $more = @($plan.Items | Where-Object { $_.Tool -notin $drop -and @($_.DependsOn | Where-Object { $_ -in $drop }).Count })
            foreach ($item in $more) { $drop.Add($item.Tool); $waiting[$item.Tool] = @($item.DependsOn | Where-Object { $_ -in $drop })[0]; $decision.Remove($item.Tool) }
        } while ($more)
        foreach ($name in $drop) { $null = $install.Remove($name) }
        # A manager picked for a source, and left alone after all, must not join the plan again.
        foreach ($source in @($choice.Keys)) { if ($choice[$source] -in $drop) { $choice.Remove($source) } }
    }
    # What would have fixed a check was itself left alone or can't be installed.
    foreach ($item in @($check | Where-Object { $_.Included -and $_.Finish.tool -notin $plan.Items.Tool })) { $item.Included = $false; $item.Text = $item.Message }
    [pscustomobject]@{ Install = $plan; Decision = $decision; Waiting = $waiting; Check = @($check) }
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
    while ($true) {
        $plan = New-DFInstallPlan -Name $Names -ToolDb $ToolDb -IsAvailable $IsAvailable -Choice $Choice -Via $Via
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
    .OUTPUTS
        None.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'The plan is console text shown before a question.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Run)
    Write-DFInstallPlan -Plan $Run.Install
    $installing = @($Run.Install.Items | ForEach-Object { $_.Tool })
    # A tool on its install line with nothing else to change needs no second line.
    $plans = @($Run.Decision.Values | Where-Object { $_.Action -eq 'Go' -and ($_.Tool -notin $installing -or $_.Plan.Steps.Count) } | ForEach-Object { $_.Plan })
    Write-DFToolSetupPlan -Plan $plans
    foreach ($check in $Run.Check | Where-Object Text) { Write-Host "  $($check.Tool): $($check.Text)" -ForegroundColor Yellow }
    if (@($plans | ForEach-Object { $_.Steps } | Where-Object Action -in 'DesktopVariable', 'DesktopPath')) {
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
    $parts = @(
        if ($installing) { "install $(& $count $installing.Count)" }
        if ($only) { if ($installing) { "set up $only more" } else { "set up $(& $count $only)" } }
        if ($uninstall) { "uninstall $(& $count $uninstall)" }
        if ($GitRelease) { 'put your git settings back' }
    )
    if (-not $parts) { return }
    $text = if ($parts.Count -eq 1) { $parts[0] } else { "$($parts[0..($parts.Count - 2)] -join ', ') and $($parts[-1])," }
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
    foreach ($name in $Run.Waiting.Keys) { [pscustomobject]@{ Tool = $name; Result = 'Skipped'; Detail = "waits on $($Run.Waiting[$name])" } }
}

function Invoke-DFInstallRun {
    <#
    .SYNOPSIS
        Carries a run out: sets up what is installed, then installs the rest, setting each stage up before the next.
    .PARAMETER Run
        New-DFInstallRun's result.
    .PARAMETER ToolDb
        Every tool record.
    .PARAMETER IsAvailable
        { param($record) } -> whether that tool is installed now, with no cached answer.
    .PARAMETER ToolsPath
        Tools folder, when not the module's.
    .OUTPUTS
        pscustomobject[]: Tool, Result (SetUp, Ready, Installed, NotSetUp, Failed, Skipped, NotFound), Detail.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][pscustomobject]$Run,
        [Parameter(Mandatory)][hashtable]$ToolDb,
        [Parameter(Mandatory)][scriptblock]$IsAvailable,
        [string]$ToolsPath
    )
    $pathArgs = if ($ToolsPath) { @{ ToolsPath = $ToolsPath } } else { @{} }
    foreach ($item in $Run.Decision.Values) {
        if ($item.Action -ne 'Skip') { continue }
        try { Set-DFToolSkipped -Name $item.Tool -ChosenBy $item.ChosenBy }
        catch { Write-Warning "DotForge: couldn't record that $($item.Tool) is skipped ($($_.Exception.Message))." }
    }
    $installing = @($Run.Install.Items | ForEach-Object { $_.Tool })
    $setup = @{}
    foreach ($name in $installing) { $setup[$name] = $Run.Decision[$name] }
    Set-DFSetupHold -Name $installing
    try {
        $rows = @(
            $here = @($Run.Decision.Values | Where-Object { $_.Tool -notin $installing -and $_.Action -in 'Go', 'Ready' })
            # What others build on first, as a load orders them.
            foreach ($tool in Invoke-DFTopoSort -Tools @($here | ForEach-Object { $ToolDb[$_.Tool] })) {
                if (-not $tool) { continue }
                $item = $Run.Decision[$tool.name]
                if ($item.Action -eq 'Ready') { [pscustomobject]@{ Tool = $tool.name; Result = 'Ready'; Detail = 'installed and set up' }; continue }
                $why = Invoke-DFInstalledToolSetup -Tool $tool -Setup $item -Before (Get-DFInstallerVariable -Tool $tool) -ToolDb $ToolDb @pathArgs
                [pscustomobject]@{ Tool = $tool.name; Result = $(if ($why) { 'NotSetUp' } else { 'SetUp' }); Detail = $(if ($why) { $why.Reason } else { 'set up' }) }
            }
        )
        $rows
        $broken = @($rows | Where-Object Result -eq 'NotSetUp' | ForEach-Object { $_.Tool })
        if ($installing) { Invoke-DFInstallPlan -Plan $Run.Install -ToolDb $ToolDb -IsAvailable $IsAvailable -Setup $setup -NotSetUp $broken @pathArgs }
    } finally { Set-DFSetupHold; Stop-DFSetupRun }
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
    $here = @($Result | Where-Object { $_.Result -in 'Installed', 'SetUp', 'Ready', 'NotSetUp', 'NotFound' })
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
    $file = Format-DFHomePath (Get-DFConfigFilePath)
    $quoted = @($left | ForEach-Object { "'$_'" })
    $what = if ($quoted.Count -eq 1) { "$($quoted[0]) or '+manual'" } else { "$($quoted -join ', '), or only '+manual'," }
    $how = if ($noFile) { "make $file with this line: @{ Tools = @('+manual') }" }
        elseif ($script:DFSessionConfigured -and -not $script:DFConfigFromFile) { "add $what to Tools in the settings you pass to Start-DFSession." }
        else { "add $what to Tools in $file." }
    Write-Host "DotForge: $lead $how"
}
