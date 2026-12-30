#Requires -Version 7.2

function Install-DFTool {
    <#
    .SYNOPSIS
        Installs tools and sets them up: the named ones, everything the session reported missing (-Missing), or everything not fully set up (-Pending).
    .DESCRIPTION
        Each tool is installed if it's missing, then set up: its existing data
        is linked or kept, its folders and default config files are created,
        its one-time setup runs, and the variables and Path folder desktop apps
        need are written to the Windows user environment (unless DesktopConfig
        is $false in your config). A tool that is installed already is only
        set up, and one that is set up is left as it is.

        Existing data: when a tool already has data in its own folder, you
        choose what happens to it before anything is installed. Follow uses it
        where it is, KeepXdg uses the copy in the XDG folder (when both hold
        data) and Skip leaves the tool alone on this PC. The copy that isn't
        used is renamed, never deleted. The answer comes from -Existing, from
        ExistingData in your config, or from a question. A tool you leave
        undecided isn't installed or changed.

        Some tools need one more thing before they work: fnm needs a default
        Node version. You're asked whether to install that too. If it stays
        missing, the tool is loaded and marked as needing action.

        A tool is set up completely or not at all. If a step fails, everything
        done for that tool is undone, and a program this run installed is
        uninstalled again. You're told what failed, why, and how to fix it. A
        run that is cut off is undone by the next one, before it starts.

        It builds one plan for all targets: a source and manager per tool
        (InstallVia, the tool's install.prefer, InstallOrder, DotForge's
        order; ExcludeSources never used unless InstallVia names it), in
        stages so that a manager or runtime installs before the tools that
        need it. Nothing you didn't ask for is installed, unless you choose it
        or pass -UseDefaults.

        Modes:
          - Interactive (default, when someone can answer): each open choice
            shows its default ("Enter keeps it"); then the whole plan is shown,
            including third-party feeds and elevation, and confirmed once.
          - -UseDefaults: no questions; DotForge's and the tool specs'
            defaults fill every gap. Existing data is followed, unless both
            places hold some: that tool is left undecided.
          - No one to ask and no -UseDefaults (a script): only what needs no
            decision installs; each gap is reported with the tools waiting on it.
          - -WhatIf: the plan only.
          - -Confirm:$false: interactive, but without the final confirmation.

        Afterwards, the tools are activated in this session. A tool you named
        that isn't in your Tools setting is loaded in every shell on this PC,
        until Remove-DFTool removes it.
        It ends with a summary, one line per result; -PassThru also returns
        the results as objects, for a script.
    .PARAMETER Missing
        Install the tools Get-DFToolStatus -Missing lists.
    .PARAMETER Pending
        Finish every installed tool that isn't fully set up. Tools you skipped
        are left alone; name one to be asked again.
    .PARAMETER Name
        Tools (and +groups) to install and set up.
    .PARAMETER Via
        Install the named tools from this source, for this call only.
    .PARAMETER Existing
        What to do with the named tools' existing data: Follow, KeepXdg or
        Skip. It wins over ExistingData, and is recorded.
    .PARAMETER UseDefaults
        Don't ask: take the default for every open choice.
    .PARAMETER PassThru
        Also return one result object per tool (otherwise only the summary
        is printed).
    .PARAMETER ToolsPath
        Tools folder. Default: the module's Tools/.
    .EXAMPLE
        Install-DFTool -Missing

        Asks about anything undecided, shows the plan, and installs it.
    .EXAMPLE
        Install-DFTool -Name glow -Via scoop -UseDefaults

        Installs glow from scoop without asking.
    .EXAMPLE
        Install-DFTool -Missing -WhatIf

        Shows what would be installed, in which stage, and from where.
    .EXAMPLE
        Install-DFTool -Pending -WhatIf

        Lists what is left to set up, and every link, file and change that would be made.
    .EXAMPLE
        Install-DFTool -Name bat -Existing Follow

        Uses the bat config you already have, linked into the XDG folder.
    .OUTPUTS
        None, or with -PassThru PSCustomObject. One per tool: Tool, Result (Installed, SetUp, Ready, NeedsAction, NotSetUp, Undecided, NotActive, Failed, Skipped, NotFound, Gap), Detail.
        SetUp: it was installed already. NeedsAction: it's loaded, but something it needs is missing. NotSetUp: a setup step failed, and everything was put back. Undecided: its existing data needs a choice.
        NotActive: installed, but DotForge couldn't load it (Conflict, Blocked, NotSetUp or Failed in Get-DFToolStatus); Detail says why.
        Failed: it couldn't be installed, or its setup failed and it was uninstalled again. After a manager's error, Detail has its last lines; -Verbose shows all of its output.
    .LINK
        https://github.com/avodahrwx/DotForge/blob/main/docs/guide/getting-started.md
    #>
    [CmdletBinding(SupportsShouldProcess, DefaultParameterSetName = 'Missing')]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory, ParameterSetName = 'Missing')][switch]$Missing,
        [Parameter(Mandatory, ParameterSetName = 'Pending')][switch]$Pending,
        [Parameter(Mandatory, ParameterSetName = 'Name', Position = 0)][string[]]$Name,
        [Parameter(ParameterSetName = 'Name')][string]$Via,
        [Parameter(ParameterSetName = 'Name')][ValidateSet('Follow', 'KeepXdg', 'Skip')][string]$Existing,
        [switch]$UseDefaults,
        [switch]$PassThru,
        [string]$ToolsPath
    )
    # Into this function's scope: no shell pays for this code until the command runs.
    foreach ($setupFile in Get-DFSetupFile) { . $setupFile }
    Start-DFSetupRun
    $pathArgs = if ($ToolsPath) { @{ ToolsPath = $ToolsPath } } else { @{} }
    if ($null -eq (Get-DFMachineRecordState).Tools) {
        Write-Error "DotForge: $(Get-DFMachineRecordError). Nothing was installed or set up, because it couldn't be recorded. Fix or delete that file, then try again."
        return
    }
    $db = Import-DFToolDb @pathArgs
    Restore-DFInterruptedSetup -ToolDb $db @pathArgs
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
            $dfInstallChecked[$r.name] = [bool](Test-DFToolAvailable -Executable $r.executable -Type $r.type -Force)
        }
        $dfInstallChecked[$r.name]
    }
    $request = Get-DFInstallRequest -Mode $PSCmdlet.ParameterSetName -Name @($Name | Where-Object { $_ }) -ToolDb $db -IsAvailable $isAvailable -Setting $setting @pathArgs

    $interactive = -not $UseDefaults -and (Test-DFInteractiveHost)
    $viaMap = @{}
    if ($Via) { foreach ($tool in $request.Names) { $viaMap[$tool] = $Via } }
    # Planning warnings (an InstallVia that doesn't apply) repeat every round: show each once.
    $script:DFInstallWarned = [System.Collections.Generic.HashSet[string]]::new()
    $run = New-DFInstallRun -Names $request.Names -ToolDb $db -IsAvailable $isAvailable -Via $viaMap @pathArgs `
        -AskManager $(if ($UseDefaults) { 'Default' } elseif ($interactive) { 'Ask' } else { 'None' }) `
        -AskFinish $(if ($UseDefaults) { 'Default' } elseif (-not $interactive) { 'None' } elseif ($WhatIfPreference) { 'Later' } else { 'Ask' }) `
        -Answer @{ Existing = "$Existing"; Setting = $setting; UseDefaults = $UseDefaults; Interactive = $interactive -and -not $WhatIfPreference }
    Write-DFInstallRun -Run $run

    $untouched = @(Get-DFInstallHeldResult -Run $run) + @(Get-DFInstallGapResult -Plan $run.Install)
    $question = Get-DFInstallRunQuestion -Run $run
    if (-not $question -and -not $untouched -and -not @($run.Check | Where-Object Text) -and -not @($run.Decision.Values | Where-Object { $_.Tool -in $request.Names -and $Name })) {
        $recorded = @(Save-DFReadyTool -Run $run -ToolDb $db -Mark $request.Mark -Everything:$Pending)
        Write-Host "DotForge: $(if ($Pending) { 'every installed tool is set up' } else { 'nothing to install' })$(if ($recorded) { ". $($recorded.Count) of them $(if ($WhatIfPreference) { 'would be added to' } else { 'are now in' }) DotForge's record" })."
        return
    }
    # -WhatIf: the plan only. Interactive: confirm once. -UseDefaults, or no one
    # to ask: no prompt (without -UseDefaults, only decision-free tools are planned).
    $skipConfirm = $PSBoundParameters.ContainsKey('Confirm') -and -not $PSBoundParameters['Confirm']
    if ($WhatIfPreference -or ($question -and $interactive -and -not $skipConfirm -and
            (Read-DFInstallChoice -Prompt $question -Options 'y', 'n' -Default 'y') -ne 'y')) {
        Write-DFInstallSummary -Result @($untouched | Where-Object Result -in 'Undecided', 'Skipped', 'NotSetUp')
        if ($PassThru) { $untouched }
        return
    }

    $null = Save-DFReadyTool -Run $run -ToolDb $db -Mark $request.Mark -Everything:$Pending

    # Installing changes what's available: the runner gets uncached checks.
    $fresh = { param($r) $r -and (Test-DFToolAvailable -Executable $r.executable -Type $r.type -Force) }
    $results = @(Invoke-DFInstallRun -Run $run -ToolDb $db -IsAvailable $fresh @pathArgs)
    Complete-DFInstallRun -Result @($results | Where-Object { -not $Pending -or $_.Result -ne 'Ready' }) -Mark $request.Mark @pathArgs
    Set-DFSetupCheckResult -Result $results -ToolDb $db
    if ($Pending) { $results = @($results | Where-Object Result -ne 'Ready') }
    $all = $results + $untouched
    Write-DFInstallSummary -Result $all
    Write-DFSetupFailure
    if ($PassThru) { $all }
}
