#Requires -Version 7.2

# The Desktop steps of a setup: the variables and Path folders a tool's record suggests for programs
# started outside pwsh, written to the Windows user environment.

function Get-DFSetupDesktop {
    <#
    .SYNOPSIS
        The Desktop steps: suggested variables and Path folders that desktop apps don't have yet. Changes nothing.
    .DESCRIPTION
        None off Windows or with DesktopConfig = $false. What the machine
        record says was written counts as done, even if you removed it since.
        A variable you set to something else is kept, and Notes says so; one an
        update changed is set again with -Redo (Get-DFSetupRedoEntry's restore).
        Get-DFDesktopEnvSkip names the ones that are never written.
    .PARAMETER Tool
        A normalized tool record.
    .PARAMETER Entry
        Its machine record entry; empty when it has none.
    .PARAMETER Links
        The tool's links.
    .PARAMETER Unset
        Variables the tool's program ignores, so they are never written.
    .OUTPUTS
        pscustomobject: Steps; Items (DotForge.DesktopEnvResult for each step, to write); Notes.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][pscustomobject]$Tool,
        [Parameter(Mandatory)][System.Collections.IDictionary]$Entry,
        [AllowEmptyCollection()][object[]]$Links = @(),
        [AllowEmptyCollection()][string[]]$Unset = @()
    )
    $result = [pscustomobject]@{ Steps = [object[]]@(); Items = [object[]]@(); Notes = [string[]]@() }
    if ((-not @($Tool.desktop).Count -and -not @($Tool.desktopPath).Count) -or -not (Test-DFIsWindows) -or -not (Get-DFConfig DesktopConfig -Default $true)) { return $result }
    $written = @(foreach ($artifact in $Entry['artifacts']) {
        if (-not $artifact) { continue }
        switch ($artifact['type']) { 'desktopVariable' { $artifact['name'] } 'desktopPath' { $artifact['entry'] } }
    })
    # This shell may have started with the update's value: that doesn't make it yours.
    $restored = @(if ($Entry['restore']) { $Entry['restore'].Keys | Where-Object { $Entry['restore'][$_] } })
    $skip = @(Get-DFDesktopEnvSkip -Tool $Tool -Linked @(@($Links | ForEach-Object { $_.key }) + $Unset | Where-Object { $_ }) | Where-Object { $_ -notin $restored }) + $written
    $suggested = $Tool.PSObject.Copy()
    $suggested.desktop = @($Tool.desktop | Where-Object { $_ -notin $skip })
    $variables = @(Get-DFDesktopEnvPlan -Tool $suggested -Restore $Entry['restore'])
    $folders = @(Get-DFDesktopPathPlan -Tool $suggested -VarPlan $variables | Where-Object { $_.Value -notin $written })
    $result.Items = @(@($variables) + @($folders) | Where-Object { $_.Action -eq 'Set' })
    $result.Steps = @(foreach ($item in $result.Items) {
        if ($item.Kind -eq 'Variable') { New-DFSetupStep -Action DesktopVariable -Path $item.Name -Target $item.Value -Text @(if ($item.Current) { "an update changed it to $($item.Current)" }); continue }
        $first = @($item.Shadowed | ForEach-Object { "$($_.Command) in $(Format-DFHomePath $_.Path)" })
        New-DFSetupStep -Action DesktopPath -Path $item.Value -Text @(if ($first) { "desktop apps still find $($first -join ', ') first" })
    })
    $result.Notes = @(
        foreach ($item in $variables | Where-Object Action -eq 'Kept') { "your $($item.Name) = $($item.Current) for desktop apps" }
        foreach ($item in $folders | Where-Object Action -eq 'Skipped') { "your Path as it is: $($Tool.name) doesn't use $(Format-DFHomePath $item.Value)" }
    )
    $result
}

function Invoke-DFSetupDesktop {
    <#
    .SYNOPSIS
        Runs a plan's Desktop steps, recording what is written.
    .DESCRIPTION
        Looks again first: an installer may have set a variable since the plan
        was made. It writes only what was planned and is still missing.
    .PARAMETER Tool
        The tool record.
    .PARAMETER Plan
        Its plan.
    .PARAMETER Run
        Invoke-DFToolSetupPlan's result; gets Step.
    .PARAMETER KeepReady
        See Start-DFSetupStep.
    .OUTPUTS
        None. Throws when a write fails.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][pscustomobject]$Tool,
        [Parameter(Mandatory)][pscustomobject]$Plan,
        [Parameter(Mandatory)][pscustomobject]$Run,
        [switch]$KeepReady
    )
    $planned = @($Plan.Steps | Where-Object Action -in 'DesktopVariable', 'DesktopPath')
    if (-not $planned) { return }
    $now = Get-DFSetupDesktop -Tool $Tool -Entry (Get-DFSetupEntry -Name $Tool.name) -Links $Plan.Links
    $steps = @($now.Steps | Where-Object { $_.Path -in $planned.Path })
    if (-not $steps) { return }
    $items = @($now.Items | Where-Object { $(if ($_.Kind -eq 'Variable') { $_.Name } else { $_.Value }) -in $steps.Path })
    Start-DFSetupStep -Step $steps[0] -Run $Run -KeepReady:$KeepReady
    $state = Read-DFDesktopEnvState
    if ($null -eq $state) { throw (Get-DFMachineRecordError) }
    Write-DFDesktopEnvPlan -Plan $items -State $state -ErrorAction SilentlyContinue -ErrorVariable problems
    $failed = @($items | Where-Object Action -eq 'Failed')
    if (-not $failed) { return }
    $name = if ($failed[0].Kind -eq 'Variable') { $failed[0].Name } else { $failed[0].Value }
    Start-DFSetupStep -Step @($steps | Where-Object Path -eq $name)[0] -Run $Run -KeepReady:$KeepReady
    throw (@($problems | ForEach-Object { "$_" -replace '^DotForge: ' } | Select-Object -Unique) -join ' ')
}
