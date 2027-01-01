#Requires -Version 7.2

function Remove-DFTool {
    <#
    .SYNOPSIS
        Removes tools through the package manager each one came from, then lists what DotForge left behind.
    .DESCRIPTION
        Each tool's manager is found by asking the managers of its own sources
        (as Update-DFTool does). Only the package is removed.

        Dependents: a tool that another tool on this PC needs, loaded in this
        shell or not (directly, or as the only member of a required role it
        has), is refused, naming the
        dependents, unless they are named too: then they are removed first. -Force removes it anyway. -IncludeDependents follows the
        requires chains and removes the dependents too, dependents first,
        after one confirmation for the whole list.

        Two tools can come from one package (openssh and sshd from Microsoft's
        OpenSSH preview). It is removed only when you name every one of them
        that you use; -Force doesn't change that.

        A package manager that still has packages installed is always refused
        unless you pass -Force, and the packages it installed are never removed
        with it. So is a version manager (fnm, mise), which can't list what it
        installed.

        Afterwards it lists what is left: config files DotForge seeded, the
        changes a tool's one-time setup recorded, and the tool's entry in your
        Tools setting (DotForge never edits your profile). The setup record is
        kept, so a reinstall doesn't run setup again. The tool shows as Missing
        in Get-DFToolStatus, and one you installed by name is no longer loaded
        in new shells; its aliases and functions stay until you open a
        new shell.
    .PARAMETER Name
        Tools to remove.
    .PARAMETER Force
        Remove a tool other tools require, or a manager that still has packages.
    .PARAMETER IncludeDependents
        Also remove the active tools that require these, dependents first.
    .PARAMETER ToolsPath
        Tools folder. Default: the module's Tools/.
    .EXAMPLE
        Remove-DFTool -Name glow

        Asks once, removes glow through the manager that installed it, and lists its leftovers.
    .EXAMPLE
        Remove-DFTool -Name fzf -IncludeDependents -WhatIf

        Shows that PSFzf would be removed first, then fzf, without removing anything.
    .OUTPUTS
        PSCustomObject per tool: Tool, Result (Removed, Refused, NotInstalled, Failed, Skipped), Detail.
    .LINK
        https://github.com/avodahrwx/DotForge/blob/main/docs/guide/getting-started.md
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory, Position = 0)][string[]]$Name,
        [switch]$Force,
        [switch]$IncludeDependents,
        [string]$ToolsPath
    )
    $pathArgs = if ($ToolsPath) { @{ ToolsPath = $ToolsPath } } else { @{} }
    $db = Import-DFToolDb @pathArgs
    # Loaded or not: a program on this PC may need the one that goes.
    $here = @(@(Get-DFToolStatus 3>$null | Where-Object State -eq 'Active' | ForEach-Object { $_.Name }) + @(Get-DFToolOnPC -ToolDb $db) | Select-Object -Unique)
    $refuse = { param($tool, $detail) [pscustomobject]@{ Tool = $tool; Result = 'Refused'; Detail = $detail } }

    $cache = @{}
    # Tool -> the others that its package takes along.
    $along = @{}
    # Tools whose package is here for its other tool only.
    $absent = [System.Collections.Generic.List[string]]::new()

    # The removal order: each name after its dependents (with -IncludeDependents).
    $order = [System.Collections.Generic.List[string]]::new()
    foreach ($toolName in $Name) {
        if (-not $db[$toolName]) { Write-Warning "DotForge: unknown tool '$toolName'."; continue }
        $null = Enable-DFToolNeed -Tool $db[$toolName] @pathArgs
        if ((Test-DFRunningProgram -Tool $db[$toolName]) -or (Get-DFSessionBlock -Tool $db[$toolName])) {
            $inUse = Get-DFInUseReason -Tool $db[$toolName] -Found (Find-DFToolSource -Tool $db[$toolName] -ToolDb $db -Cache $cache @pathArgs) -Operation remove
            if ($inUse) { & $refuse $toolName $inUse; continue }
        }
        # Dependents named in this call are removed with it, first.
        $dependents = @(Get-DFToolDependent -Name $toolName -ToolDb $db -Active $here -Transitive)
        $unnamed = @($dependents | Where-Object { $_ -notin $Name })
        if ($unnamed -and -not $Force -and -not $IncludeDependents) {
            & $refuse $toolName "required by $($unnamed -join ', '): use -IncludeDependents to remove them too, or -Force"
            continue
        }
        $chain = @(if ($IncludeDependents) { $dependents } else { $dependents | Where-Object { $_ -in $Name } }) + $toolName
        foreach ($member in $chain) { $null = Enable-DFToolNeed -Tool $db[$member] @pathArgs }
        $busy = @(foreach ($member in $chain) { Get-DFManagerPackage -Manager $db[$member] -ToolDb $db @pathArgs | ForEach-Object { [pscustomobject]@{ Manager = $member; Id = $_ } } })
        if ($busy -and -not $Force) {
            $first = $busy[0].Manager
            $ids = @($busy | Where-Object Manager -eq $first | ForEach-Object { $_.Id })
            $detail = if ('?' -in $ids) { "can't tell what $first has installed (use -Force to remove it anyway)" }
                else { "$first still has packages installed: $($ids -join ', ') (use -Force to remove it anyway)" }
            & $refuse $toolName $detail
            continue
        }
        $shared = @(foreach ($member in $chain) {
            if (-not (Get-DFSharedPackageTool -Tool $db[$member] -ToolDb $db)) { continue }
            if (-not (Test-DFToolAvailable -Executable $db[$member].executable -Type $db[$member].type -Force)) { $absent.Add($member); continue }
            $found = Find-DFToolSource -Tool $db[$member] -ToolDb $db -Cache $cache @pathArgs
            if (-not $found.Manager) { continue }
            $along[$member] = @(Get-DFSharedPackageTool -Tool $db[$member] -ToolDb $db -Source $found.Source)
            $along[$member] | Where-Object { $_.name -notin @($Name) + $chain -and (Test-DFSharedPackageInUse -Tool $_) } | ForEach-Object { $_.name }
        })
        if ($shared) {
            & $refuse $toolName "$($shared -join ', ') $(if ($shared.Count -eq 1) { 'comes' } else { 'come' }) from the same package, and you use it: to remove both, Remove-DFTool $(@($toolName) + $shared -join ', ')"
            continue
        }
        foreach ($member in $chain) { if (-not $order.Contains($member)) { $order.Add($member) } }
    }
    $what = @(foreach ($toolName in $order) {
        $extra = @($along[$toolName] | Where-Object { $_ -and $_.name -notin $order } | ForEach-Object { $_.name })
        if ($extra) { "$toolName (with $($extra -join ', '), from the same package)" } else { $toolName }
    }) -join ', '
    if (-not $order.Count -or -not $PSCmdlet.ShouldProcess($what, 'Remove (in this order)')) { return }

    foreach ($setupFile in Get-DFSetupFile) { . $setupFile }
    $done = @{}
    foreach ($toolName in $order) {
        if ($toolName -in $absent) { Undo-DFGitRole -Tool $db[$toolName]; [pscustomobject]@{ Tool = $toolName; Result = 'NotInstalled'; Detail = "it isn't on this PC" }; continue }
        $found = Find-DFToolSource -Tool $db[$toolName] -ToolDb $db -Cache $cache @pathArgs
        if (-not $found.Manager) {
            # Uninstalled another way: git may still have its settings.
            if (-not (Test-DFToolInstalled -Tool $db[$toolName])) { Undo-DFGitRole -Tool $db[$toolName] }
            [pscustomobject]@{ Tool = $toolName; Result = 'NotInstalled'; Detail = $found.Detail }
            continue
        }
        # The package of two tools named together is removed once. Its other tool's service is stopped too.
        $package = "$($found.Manager.name)|$($found.Id)"
        if (-not $done[$package]) { $done[$package] = @(Invoke-DFManagerOperation -Operation remove -Found $found -Tool (@($db[$toolName]) + @($along[$toolName] | Where-Object { $_ })) -Ids @($found.Id) -ToolDb $db)[0] }
        $outcome = $done[$package]
        $result = ConvertTo-DFManagerResult -Tool $toolName -Outcome $outcome -Manager $found.Manager.name -Success 'Removed'
        if ($result.Result -eq 'Removed') {
            Set-DFRemovedToolStatus -Name $toolName
            Remove-DFToolLinkSet -Name $toolName
            Undo-DFGitRole -Tool $db[$toolName]
            Clear-DFToolRequest -Name $toolName
            # Like its links, its desktop variables never stop a removal that already happened.
            try {
                $desktopState = Read-DFDesktopEnvState
                if ($null -ne $desktopState) {
                    $null = Remove-DFDesktopEnvSet -Tool $toolName -State $desktopState -ErrorAction SilentlyContinue -ErrorVariable desktopErrors
                    foreach ($desktopError in $desktopErrors) { Write-Warning "$desktopError" }
                } else { Write-Warning "DotForge: $(Get-DFMachineRecordError), so $toolName's desktop variables and Path entries weren't removed. Fix or delete it, then run Remove-DFDesktopEnv $toolName." }
            } catch { Write-Warning "DotForge: couldn't remove $toolName's desktop variables and Path entries ($($_.Exception.Message)); see Remove-DFDesktopEnv." }
            Write-DFRemoveLeftover -Tool $db[$toolName]
        }
        $result
    }
}
