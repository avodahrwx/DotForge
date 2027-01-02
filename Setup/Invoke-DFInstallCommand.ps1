#Requires -Version 7.2

function Invoke-DFInstallCommand {
    <#
    .SYNOPSIS
        What Install-DFTool and Sync-DFTool do: one plan for all tools, one question, then the run.
    .DESCRIPTION
        -WhatIf is the calling command's, read from its scope.
    .PARAMETER Mode
        Missing, Name, Pending or Sync.
    .PARAMETER Name
        See Install-DFTool.
    .PARAMETER Via
        See Install-DFTool.
    .PARAMETER Existing
        See Install-DFTool.
    .PARAMETER Redo
        See Install-DFTool.
    .PARAMETER UseDefaults
        See Install-DFTool.
    .PARAMETER PassThru
        See Install-DFTool.
    .PARAMETER SkipConfirm
        Don't ask the final question (-Confirm:$false).
    .PARAMETER Prune
        See Sync-DFTool.
    .PARAMETER ToolsPath
        See Install-DFTool.
    .OUTPUTS
        With -PassThru, a pscustomobject per tool: Tool, Result, Detail.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'Says there is nothing to do; not output for a script.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][ValidateSet('Missing', 'Name', 'Pending', 'Sync')][string]$Mode,
        [AllowEmptyCollection()][string[]]$Name = @(),
        [string]$Via,
        [string]$Existing,
        [switch]$Redo,
        [switch]$UseDefaults,
        [switch]$PassThru,
        [switch]$SkipConfirm,
        [switch]$Prune,
        [string]$ToolsPath
    )
    # -Confirm asks the one question about the plan. Left on, it would ask again for every file DotForge writes.
    $mustAsk = $ConfirmPreference -eq 'Low'
    $ConfirmPreference = 'None'
    # The file as it is now. With a mistake in it, a tool your config names would be recorded as one you only installed by name.
    $problem = Update-DFSessionConfig
    if ($problem -and ($problem.Kind -ne 'NoFile' -or $Mode -eq 'Sync')) {
        Write-Error (Format-DFConfigProblem -Problem $problem -Result 'nothing was changed' -Then $(if ($script:DFConfigFromFile -or -not $script:DFSessionConfigured) { 'run the command again' } else { 'run Start-DFSession again with them' }) -Sentence)
        return
    }
    Start-DFSetupRun
    $everything = $Mode -in 'Pending', 'Sync'   # every tool is looked at, so one with nothing to do isn't worth a line
    $pathArgs = if ($ToolsPath) { @{ ToolsPath = $ToolsPath } } else { @{} }
    if ($null -eq (Get-DFMachineRecordState).Tools) {
        Write-Error "DotForge: $(Get-DFMachineRecordError). Nothing was installed or set up, because it couldn't be recorded. Fix or delete that file, then try again."
        return
    }
    # A new record has no older setup steps to go through.
    $current = $everything -or -not (Get-DFMachineRecordState).Tools.Count
    $db = Import-DFToolDb @pathArgs
    Restore-DFInterruptedSetup -ToolDb $db @pathArgs
    $null = Get-DFConfigProblem -KnownTools @($db.Keys)   # worked out once, with this call's tools
    $setting = Get-DFExistingDataSetting -KnownTools @($db.Keys)

    # Fresh checks (a previous partial run may have installed some of these),
    # each made once per call: planning asks again after every answer.
    # (Found through the caller's scope when New-DFInstallPlan invokes it; a
    # GetNewClosure() copy would lose the module's private functions.)
    $dfInstallChecked = @{}
    $isAvailable = {
        param($r)
        if (-not $r) { return $false }
        if (-not $dfInstallChecked.ContainsKey($r.name)) {
            $dfInstallChecked[$r.name] = [bool](Test-DFToolPresent -Tool $r @pathArgs)
        }
        $dfInstallChecked[$r.name]
    }
    $finder = New-DFManagerFinder -ToolDb $db
    if ($Redo) { $finder.Again = [string[]]@(Resolve-DFRequestedTools -Tools $Name -GroupDb (Get-DFGroupDb) -KnownTools @($db.Keys) 3>$null | ForEach-Object { $_.Name }) }
    $interactive = -not $UseDefaults -and (Test-DFInteractiveHost)
    $canAsk = ($interactive -or $mustAsk) -and -not $SkipConfirm
    $request = Get-DFInstallRequest -Mode $Mode -Name $Name -ToolDb $db -IsAvailable $isAvailable -Setting $setting -Finder $finder -CanAsk:$canAsk @pathArgs

    $viaMap = @{}
    if ($Via) {
        # Only what you named: a tool it needs may not come from there.
        $named = @($request.Names | Where-Object { $_ -notin $request.Needed })
        foreach ($tool in $named) { $viaMap[$tool] = $Via }
        $here = @($named | Where-Object { (& $isAvailable $db[$_]) -and (Get-DFSetupEntry -Name $_)['source'] -ne $Via })
        if ($here) { Write-Warning "DotForge: already on this PC, so -Via $Via isn't used: $($here -join ', '). To switch to $Via, remove it first (Remove-DFTool $($here -join ', '))." }
    }
    # Planning warnings (an InstallVia that doesn't apply) repeat every round: show each once.
    $script:DFInstallWarned = [System.Collections.Generic.HashSet[string]]::new()
    $run = New-DFInstallRun -Names $request.Names -Needed $request.Needed -ToolDb $db -IsAvailable $isAvailable -Via $viaMap @pathArgs `
        -AskManager $(if ($UseDefaults) { 'Default' } elseif ($interactive) { 'Ask' } else { 'None' }) `
        -AskFinish $(if ($UseDefaults) { 'Default' } elseif (-not $interactive) { 'None' } elseif ($WhatIfPreference) { 'Later' } else { 'Ask' }) `
        -Finder $finder -Redo:$Redo -Answer @{ Existing = "$Existing"; Setting = $setting; UseDefaults = $UseDefaults; Interactive = $interactive -and -not $WhatIfPreference }
    Write-DFInstallRun -Run $run -Ready:($Mode -eq 'Name')
    $removal = @(if ($Prune -and $request.Dropped) {
        $obstacle = Get-DFPruneObstacle -Config $request.Config
        # Nothing is uninstalled unless someone can say yes to it.
        if ($obstacle) { Write-Warning "DotForge: no tool is offered for uninstall: $obstacle." }
        elseif (-not $UseDefaults -and -not $SkipConfirm -and ($interactive -or $WhatIfPreference)) {
            Get-DFSyncRemoval -Dropped $request.Dropped -Wanted @(@($request.Names) + @($request.Config) + @(Get-DFManualTool) | Select-Object -Unique) -Using @($run.Install.Stages | ForEach-Object { $_.Batches } | ForEach-Object { $_.Manager.name }) -ToolDb $db -IsAvailable $isAvailable @pathArgs
        } else { Write-Warning "DotForge: no tool was uninstalled, because that needs your answer. No longer in Tools: $($request.Dropped -join ', '). To see which can be uninstalled, run Sync-DFTool -Prune in a terminal, without -Confirm:`$false or -UseDefaults." }
    })
    Write-DFSyncRemoval -Removal $removal
    $gitRelease = @(if ($Mode -eq 'Sync') {
        Get-DFSyncGitRelease -Planned @(@($request.Names) + @($removal | Where-Object Action -eq 'Uninstall' | ForEach-Object { $_.Tool })) -ToolDb $db
    })
    foreach ($tool in $gitRelease) { Write-Host "  $tool  puts back the git settings you had before it" }

    $untouched = @(Get-DFInstallHeldResult -Run $run) + @(Get-DFInstallGapResult -Plan $run.Install)
    $released = @(if ($PassThru -and $Mode -eq 'Name') { foreach ($tool in $request.Released) { [pscustomobject]@{ Tool = $tool; Result = 'Released'; Detail = Get-DFReleasedSentence -Name $tool -ToolDb $db -IsAvailable $isAvailable } } })
    $question = Get-DFInstallRunQuestion -Run $run -Removal $removal -GitRelease $gitRelease
    # Last, on every way out of this command.
    $sayDropped = {
        if ($everything) { Write-DFAdoptionWait -ToolDb $db -IsAvailable $isAvailable }
        if ($Mode -ne 'Missing') { foreach ($line in Get-DFReleasedSentence -Name $request.Released -ToolDb $db -IsAvailable $isAvailable) { Write-Host "  $line" } }
        if (-not $Prune -and $request.Dropped -and -not (Get-DFPruneObstacle -Config $request.Config)) {
            Write-DFSyncDropped -Dropped $request.Dropped -Loaded @(Get-DFLoadName -Request @(Get-DFSessionRequest -KnownTools @($db.Keys) 3>$null) @pathArgs) -ToolDb $db -IsAvailable $isAvailable
        }
    }
    $missing = @(if ($Mode -eq 'Pending') { Get-DFPendingMissing -Config $request.Config -ToolDb $db -IsAvailable $isAvailable })
    if (-not $question -and -not $untouched -and -not @($run.Check | Where-Object Text) -and -not @($run.Decision.Values | Where-Object { $_.Tool -in $request.Names -and $Name })) {
        $before = @(Get-DFSetUpTool)
        $recorded = @(Save-DFReadyTool -Run $run -ToolDb $db -Mark $request.Mark -Everything:$current)
        $more = @($recorded | Where-Object { $_ -notin $before })
        Save-DFFoundManager -Name $recorded -Finder $finder
        Write-Host "DotForge: $(switch ($Mode) { 'Pending' { 'every installed tool is set up' } 'Sync' { 'this PC has what your config asks for' } default { 'nothing to install' } })$(if ($more) { ". DotForge $(if ($WhatIfPreference) { 'would manage' } else { 'now manages' }) $($more.Count) more: $($more -join ', ')" })."
        Write-DFPendingMissing -Name $missing
        & $sayDropped
        $released
        return
    }
    # -WhatIf: the plan only. Interactive: confirm once. -UseDefaults, or no one
    # to ask: no prompt (without -UseDefaults, only decision-free tools are planned).
    # Uninstalling, and taking back that you released a tool, need a yes that is typed.
    $default = if (@($removal | Where-Object Action -eq 'Uninstall') -or @(Get-DFReleasedAgain -Run $run)) { 'n' } else { 'y' }
    if ($question -and $mustAsk -and -not $WhatIfPreference -and -not (Test-DFInteractiveHost)) { Write-Error (Get-DFNobodyToAskText); return }
    if ($WhatIfPreference -or ($question -and $canAsk -and
            (Read-DFInstallChoice -Prompt $question -Options 'y', 'n' -Default $default) -ne 'y')) {
        Write-DFInstallSummary -Result @($untouched | Where-Object Result -in 'Undecided', 'Skipped', 'NotSetUp')
        Write-DFPendingMissing -Name $missing
        & $sayDropped
        if ($PassThru) { $untouched; $released }
        return
    }
    Confirm-DFReleasedName

    $mark = @{}
    foreach ($tool in $run.Decision.Keys) { $mark[$tool] = $request.Mark[$tool] ?? 'dependency' }
    Add-DFSetupRunNote -Run $run -Mark $mark -Finder $finder
    $late = @(Get-DFLateReadyTool -Run $run -ToolDb $db)
    $recorded = @(Save-DFReadyTool -Run $run -ToolDb $db -Mark $request.Mark -Without $late -Everything:$current)

    # Installing changes what's available: the runner gets uncached checks.
    $fresh = { param($r) $r -and (Test-DFToolPresent -Tool $r @pathArgs) }
    $results = @(Invoke-DFInstallRun -Run $run -ToolDb $db -IsAvailable $fresh -Mark $request.Mark @pathArgs)
    # Before they load: a program in a package manager's folder is found with that manager.
    Save-DFFoundManager -Name @($results | Where-Object { $_.Result -eq 'SetUp' -or ($_.Result -eq 'Ready' -and $_.Tool -in @($recorded + $late + $finder.Again)) } | ForEach-Object { $_.Tool }) -Finder $finder
    # A tool that only waited for what it needs works from now on.
    Complete-DFInstallRun -Result @($results | Where-Object { -not $everything -or $_.Result -ne 'Ready' -or $_.Tool -in $late }) -Mark $request.Mark @pathArgs
    Set-DFSetupCheckResult -Result $results -ToolDb $db
    if ($everything) { $results = @($results | Where-Object Result -ne 'Ready') }
    foreach ($tool in $gitRelease) { Undo-DFGitRole -Tool $db[$tool] }
    $uninstall = @($removal | Where-Object Action -eq 'Uninstall')
    $all = $results + $untouched + @(if ($uninstall) {
        $uninstallRun = New-DFUninstallRun -Name @($uninstall | ForEach-Object { $_.Tool }) -ToolDb $db -Approved @($uninstall | ForEach-Object { $_.Plan }) @pathArgs
        $uninstallRun.Result
        Invoke-DFUninstallRun -Run $uninstallRun -ToolDb $db -Again 'Sync-DFTool -Prune' @pathArgs
    })
    Write-DFInstallSummary -Result $all
    Write-DFSetupFailure
    Write-DFPendingMissing -Name $missing
    & $sayDropped
    if ($PassThru) { $all; $released }
}
