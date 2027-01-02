#Requires -Version 7.2

function Update-DFModule {
    <#
    .SYNOPSIS
        Shows which of your PowerShell modules have updates, updates them, removes old versions, and updates PowerShell's help files.
    .DESCRIPTION
        Covers the modules installed from a gallery with PowerShell's module
        commands, for you and for all users. A module installed both for you
        and for all users is handled as two. Installed scripts are left out.

        With no options, shows a table and changes nothing. The Update
        column shows the newer version, "up to date", "unknown" when the
        gallery can't be reached or doesn't list the module (-Verbose shows
        why) or PowerShell didn't record which gallery it came from, or "managed by DotForge" for a module that one of DotForge's
        tools installs, with the Update-DFTool command to use for it. Each
        module is looked up in the repository it was installed from. Previews
        are never offered; an installed preview newer than the latest stable
        release is up to date.

        -All updates every module that has an update. -Name updates only the
        named ones. Each is updated to the exact version shown, in its own
        scope, from the repository it was installed from. That repository is
        trusted for this one update; your saved setting doesn't change. The
        old version stays installed unless you add -Prune. Afterwards the
        installed versions are read again, and the result is Updated only if
        the new one is there. One failure doesn't stop the rest.

        Skipped, with the reason: modules managed by DotForge, modules whose
        available version is unknown, and modules installed for all users
        unless this shell has administrator rights.

        PowerShell also updates the modules an updated one needs. If that
        installs another version of a module managed by DotForge, the result
        says so.

        -Prune then removes old versions, once every update is done. It keeps
        the newest version in each scope, and any older one that is loaded in
        this shell or that another installed module needs: for each need, the
        newest version that meets it. To find out, it reads the manifest of
        every module PowerShell can find. If one can't be read, or anything
        else isn't certain, whatever that could affect stays, and the result
        says why. Nothing is removed for a module that was skipped or whose
        update failed. It can't see a version that is loaded in another shell,
        or that only a script, your profile or another user's module asks for.

        -UpdateHelp updates PowerShell's help files with Update-Help. Alone, it
        touches no modules; with -All or -Name, it runs last. It covers every
        module on the PC, not only the named ones, and saves the files for you,
        not for all users. PowerShell checks each module's help at most once a
        day. Many modules have no downloadable help, so any problems are shown
        as one warning (-Verbose shows the details), and they don't change the
        results.
    .PARAMETER Name
        Modules to update, by exact name. One that isn't installed from a gallery gives a warning.
    .PARAMETER All
        Update every module that has an update.
    .PARAMETER Prune
        With -All or -Name: also remove the old versions of those modules, including modules already up to date.
    .PARAMETER UpdateHelp
        Update PowerShell's help files for all modules. Alone, or after everything else with -All or -Name.
    .EXAMPLE
        Update-DFModule

        Shows the table of modules and their updates.
    .EXAMPLE
        Update-DFModule | Where-Object State -eq Outdated

        Shows only the modules that have an update.
    .EXAMPLE
        Update-DFModule -All -WhatIf

        Shows which modules would be updated, and to which version, without updating them.
    .EXAMPLE
        Update-DFModule -Name Pester, ImportExcel

        Updates only Pester and ImportExcel.
    .EXAMPLE
        Update-DFModule -All -Prune -WhatIf

        Shows what would be updated and which old versions would be removed, and changes nothing. With -Verbose, it also
        shows which old versions would be kept, and why.
    .EXAMPLE
        Update-DFModule -Name Pester -Prune | Select-Object -ExpandProperty Kept

        Updates Pester, removes its old versions, and lists the ones that were kept, with the reason.
    .EXAMPLE
        Update-DFModule -UpdateHelp

        Updates PowerShell's help files, and no modules.
    .OUTPUTS
        With no options, DotForge.ModuleUpdate, one per module and scope: Module, Scope (CurrentUser, AllUsers),
        Installed, Update, and State (Outdated, UpToDate, Unknown, Managed), Available and Repository.
        Otherwise DotForge.ModuleResult: Module, Scope, Result (Updated, UpToDate, Failed, Skipped), Version (the newest
        installed now), Removed (versions), Kept (old versions that stayed, each with Version and Reason) and Detail. Removed and
        Kept are filled in only with -Prune. With -WhatIf, a module that would change has no result.
        -UpdateHelp alone gives no output.
    .LINK
        https://github.com/avodahrwx/DotForge/blob/main/docs/reference.md
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'Console notes, kept out of the output objects, as in Update-DFTool.')]
    [CmdletBinding(SupportsShouldProcess, DefaultParameterSetName = 'Show')]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory, ParameterSetName = 'Name', Position = 0)][string[]]$Name,
        [Parameter(Mandatory, ParameterSetName = 'All')][switch]$All,
        [switch]$Prune,
        [switch]$UpdateHelp
    )
    $refusal = Get-DFInputRefusal -Invocation $MyInvocation
    if ($refusal) { Write-Error $refusal; return }
    # -All:$false counts as leaving it out. Not a throw: with -ErrorAction SilentlyContinue, a function carries on after one.
    if ($Prune -and -not $Name -and -not $All) {
        $problem = [ArgumentException]::new('-Prune removes old versions, so it needs to know of which modules: add -Name, or -All for every module.')
        $PSCmdlet.ThrowTerminatingError([System.Management.Automation.ErrorRecord]::new($problem, 'PruneNeedsNameOrAll', 'InvalidArgument', $null))
    }
    if ($UpdateHelp -and -not $Name -and -not $All) { Update-DFPowerShellHelp -Cmdlet $PSCmdlet; return }
    $toolDb = Import-DFToolDb
    $managed = Get-DFManagedModule -ToolDb $toolDb
    $readProblems = @()
    $installed = @(Get-DFInstalledModule -WarningVariable readProblems)
    $selected = $installed
    if ($Name) {
        $selected = @($installed | Where-Object Name -in $Name)
        $found = @($selected | ForEach-Object { $_.Name })
        foreach ($unknown in $Name | Where-Object { $_ -notin $found } | Sort-Object -Unique) {
            Write-Warning "DotForge: '$unknown' isn't a module installed from a gallery."
        }
    }
    if (-not $installed) {
        Write-Host 'DotForge: no modules installed from a gallery were found.'
        if ($UpdateHelp) { Update-DFPowerShellHelp -Cmdlet $PSCmdlet }
        return
    }
    $rows = Get-DFModuleUpdate -Installed $selected -Managed $managed
    # Not the parameter set's name: -All:$false must only list.
    if (-not $Name -and -not $All) { $rows; return }

    $elevated = Test-DFElevated
    $anyUpdated = $false
    $toPrune = [System.Collections.Generic.List[object]]::new()
    $unconfirmed = @()
    foreach ($row in $rows) {
        $skipReason = Get-DFModuleSkipReason -Row $row -Elevated $elevated
        $result = $null
        if ($skipReason) { $result = New-DFModuleResult -Row $row -Result Skipped -Detail $skipReason }
        elseif ($row.State -eq 'UpToDate') { $result = New-DFModuleResult -Row $row -Result UpToDate -Detail "$($row.Installed) is up to date" }
        elseif ($PSCmdlet.ShouldProcess("$($row.Module) $($row.Installed) ($($row.Scope))", "Update to $($row.Available) from $($row.Repository)")) {
            $before = @(Get-DFModuleVersionKey -Installed $installed)
            $outcome = Invoke-DFModuleUpdate -Row $row -Installed $installed -Managed $managed
            $installed = $outcome.Installed
            $result = $outcome.Result
            if ($result.Result -eq 'Updated') { $anyUpdated = $true }
            # What a failed update installed, dependencies included, may be incomplete.
            else { $unconfirmed += @(Get-DFModuleVersionKey -Installed $installed | Where-Object { $_ -notin $before }) }
        }
        # Still no result: -WhatIf only previewed the update, or you declined it.
        if ($Prune -and ($result -or $WhatIfPreference)) { $toPrune.Add([pscustomobject]@{ Row = $row; Result = $result }) }
        elseif ($result) { $result }
    }

    # Only after every update: one can change what a module needs, or bring a newer version of another module.
    $doubt = if ($toPrune.Count) { Get-DFPruneDoubt -ToolDb $toolDb -ReadProblem @(foreach ($problem in $readProblems) { "$problem" }) }
    foreach ($module in $toPrune) {
        $pruned = Invoke-DFModulePrune -Row $module.Row -Result $module.Result -Installed $installed -Doubt $doubt -Unconfirmed $unconfirmed -Cmdlet $PSCmdlet
        $installed = $pruned.Installed
        if ($pruned.Result) { $pruned.Result }
    }
    if ($UpdateHelp) { Update-DFPowerShellHelp -Cmdlet $PSCmdlet }
    if ($anyUpdated) { Write-Host 'Open a new shell to use the new versions.' }
}
