#Requires -Version 7.2

# The Verify step of Install-DFTool: what to install to make a tool usable, and the needs-action state.

function Get-DFSetupCheck {
    <#
    .SYNOPSIS
        The failing checks of the tools in a run, and whether what fixes each one is part of the run.
    .DESCRIPTION
        A check's finish step is taken with -Ask Default, asked about with Ask,
        and left out otherwise. It isn't offered when its source is one you
        excluded, when the run already installs that tool, or when you released it.
    .PARAMETER Decision
        New-DFInstallRun's Decision.
    .PARAMETER Install
        The package plan so far.
    .PARAMETER ToolDb
        Every tool record.
    .PARAMETER Ask
        Default, Ask, Later (-WhatIf: say that it will ask) or None.
    .OUTPUTS
        pscustomobject per check: Tool, Message, Finish, Advice, Included, Text (the plan's line; empty for a tool that isn't installed yet and has nothing to offer).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Decision,
        [Parameter(Mandatory)][pscustomobject]$Install,
        [Parameter(Mandatory)][hashtable]$ToolDb,
        [ValidateSet('Default', 'Ask', 'Later', 'None')][string]$Ask = 'None'
    )
    $installing = @($Install.Items | ForEach-Object { $_.Tool })
    foreach ($item in @($Decision.Values | Where-Object { $_.Action -in 'Go', 'Ready' })) {
        foreach ($check in Get-DFFailedToolCheck -Tool $ToolDb[$item.Tool]) {
            $check | Add-Member -NotePropertyMembers @{ Included = $false; Text = '' }
            $finish = $check.Finish
            $planned = if ($finish) { $Install.Items | Where-Object { $_.Tool -eq $finish.tool } | Select-Object -First 1 }
            if ($planned) {
                $check.Included = $planned.Source -eq $finish.source
                if (-not $check.Included) { $check.Text = "$($check.Message), and $($finish.tool) comes from $($planned.Source)" }
                $check
                continue
            }
            $offered = $finish -and $ToolDb[$finish.tool] -and (Test-DFSourceAllowed -Source $finish.source) -and -not (Test-DFStandingRelease -Name $finish.tool)
            $what = if ($offered) { "install $($finish.tool) from $($finish.source)" }
            $check.Included = $offered -and ($Ask -eq 'Default' -or
                ($Ask -eq 'Ask' -and (Read-DFInstallChoice -Prompt "$($check.Message). Also ${what}?" -Options 'y', 'n' -Default 'y') -eq 'y'))
            $check.Text = if ($check.Included) { "$($check.Message), so this will $what" }
                elseif ($offered -and $Ask -eq 'Later') { "$($check.Message); you'll be asked whether to $what" }
                elseif ($offered -and (Test-DFLocalOnly)) { $check.Advice }
                elseif ($offered) { "$($check.Message); to fix it, $what" }
                elseif ($item.Tool -notin $installing) { $check.Message }
            $check
        }
    }
}

function Set-DFSetupCheckResult {
    <#
    .SYNOPSIS
        Tests the checks of the tools a run handled, records which ones need action, and marks their rows NeedsAction.
    .PARAMETER Result
        Invoke-DFInstallRun's rows, after the tools were loaded. Changed in place.
    .PARAMETER ToolDb
        Every tool record.
    .OUTPUTS
        None.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Install-DFTool stops before this with -WhatIf.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Result, [Parameter(Mandatory)][hashtable]$ToolDb)
    foreach ($row in $Result | Where-Object Result -in 'Installed', 'SetUp', 'Ready', 'NotActive') {
        $tool = $ToolDb[$row.Tool]
        if (-not $tool.verify.Count) { continue }
        $failed = @(Get-DFFailedToolCheck -Tool $tool)
        $before = (Get-DFSetupEntry -Name $tool.name)['state']
        # Nor does it end the wait for another installation (needs-adoption): only adopting does.
        if ($before -in 'not-set-up', 'needs-adoption' -or (-not $failed -and $before -ne 'needs-action')) { continue }
        $reason = @($failed | ForEach-Object { $_.Message }) -join '. '
        $same = $failed -and $before -eq 'needs-action' -and (Get-DFSetupEntry -Name $tool.name)['problem']?['reason'] -eq $reason
        try {
            if ($same) { } elseif ($failed) { Set-DFSetupProgress -Name $tool.name -State needs-action -Step verify -Reason $reason }
            else { Set-DFSetupProgress -Name $tool.name -State ready }
        } catch { Write-Warning "DotForge: couldn't record whether $($tool.name) is usable ($($_.Exception.Message))." }
        if ($failed -and $row.Result -ne 'NotActive') { $row.Result = 'NeedsAction'; $row.Detail = @($failed.Advice) -join '. ' }
    }
}
