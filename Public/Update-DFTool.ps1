#Requires -Version 7.2

function Update-DFTool {
    <#
    .SYNOPSIS
        Shows which of your tools have updates, and updates them through the manager each came from.
    .DESCRIPTION
        Each tool's manager is found by asking the managers of its own sources;
        a tool installed through two managers is reported under the first one
        found, in install precedence (InstallVia, the tool's install.prefer,
        InstallOrder, DotForge's order).

        With no -Name or -All, shows a table for the session's active tools
        (Tool, Manager, Installed, Update: the newer version, "up to date",
        "unknown" when the manager can't say, or why the tool can't be
        updated) and changes nothing.

        -All updates every active tool that has an update, plus the unknowns
        (the manager does nothing for one that is current). -Name does the same
        for the named tools. Tools are updated in one call per manager where
        the manager allows it. A manager that needs administrator rights gets
        them the way Install-DFTool does. A failed update shows the manager's
        last lines; -Verbose shows all of its output.

        An update can break a tool's setup: some packages delete the files
        beside the program, or change a variable. DotForge looks right before
        and right after, puts its own files, links and desktop settings back,
        and says so. What it changed of yours is only reported.

        Runtimes that a version manager owns (node through fnm or mise, Python
        through uv or pymanager) aren't updated here: the table names the
        manager to use.

        The PowerShell that DotForge runs in isn't updated from inside itself:
        the table shows the new version and the command to run in cmd.
    .PARAMETER Name
        Tools to update.
    .PARAMETER All
        Update every active tool that has an update.
    .PARAMETER ToolsPath
        Tools folder. Default: the module's Tools/.
    .EXAMPLE
        Update-DFTool

        Shows the update table for the session's tools.
    .EXAMPLE
        Update-DFTool -All -WhatIf

        Shows which managers would update which tools, without running them.
    .EXAMPLE
        Update-DFTool -Name fzf, bat

        Updates fzf and bat.
    .OUTPUTS
        DotForge.ToolUpdate (bare), or PSCustomObject per tool: Tool, Result (Updated, Failed, Skipped), Detail.
    .LINK
        https://github.com/avodahrwx/DotForge/blob/main/docs/guide/getting-started.md
    #>
    [CmdletBinding(SupportsShouldProcess, DefaultParameterSetName = 'Show')]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory, ParameterSetName = 'Name', Position = 0)][string[]]$Name,
        [Parameter(Mandatory, ParameterSetName = 'All')][switch]$All,
        [string]$ToolsPath
    )
    $refusal = Get-DFInputRefusal -Invocation $MyInvocation -Name $Name
    if ($refusal) { Write-Error $refusal; return }
    $pathArgs = if ($ToolsPath) { @{ ToolsPath = $ToolsPath } } else { @{} }
    $db = Import-DFToolDb @pathArgs
    $targets = if ($Name) { $Name } else { @(Get-DFSessionTool -State Active) }
    if (-not $targets) { Write-Host 'DotForge: no active tools. Start-DFSession configures the tools you request.'; return }
    $rows = @(Get-DFToolUpdate -Name $targets -ToolDb $db @pathArgs)
    if ($PSCmdlet.ParameterSetName -eq 'Show') { return $rows }

    $results = [System.Collections.Generic.List[object]]::new()
    foreach ($row in $rows | Where-Object State -notin 'Outdated', 'Unknown') {
        $results.Add([pscustomobject]@{ Tool = $row.Tool; Result = 'Skipped'; Detail = $row.Update })
    }
    $toUpdate = @($rows | Where-Object State -in 'Outdated', 'Unknown')
    if (-not $toUpdate) {
        # Only when every named tool was checked and is current: an unknown name already warned.
        if ($rows -and @($rows | Where-Object State -ne 'UpToDate').Count -eq 0 -and $rows.Count -eq @($targets).Count) { Write-Host 'Everything is up to date.' }
        return $results.ToArray()
    }

    $groups = @($toUpdate | Group-Object { "$($_.Found.Manager.name)|$($_.Found.Source)" } |
            Where-Object { $PSCmdlet.ShouldProcess("$(@($_.Group.Tool) -join ', ') through $($_.Group[0].Found.Manager.name)", 'Update') })
    if (-not $groups) { return $results.ToArray() }
    # Into this function's scope, like Install-DFTool: only an update pays for this code.
    foreach ($setupFile in Get-DFSetupFile) { . $setupFile }
    $updating = @($groups.Group.Tool | ForEach-Object { $db[$_] })
    $check = Start-DFUpdateCheck -Tool $updating
    $programs = Get-DFProgramBefore -Tool $updating
    try { foreach ($group in $groups) {
        $found = $group.Group[0].Found
        $tools = @($group.Group.Tool)
        $outcomes = @(Invoke-DFManagerOperation -Operation update -Found $found -Tool @($tools | ForEach-Object { $db[$_] }) -Ids ([string[]]@($group.Group.Found.Id)) -ToolDb $db)
        $outcomes = @(Resolve-DFPartialUpdate -Found $found -Rows @($group.Group) -Outcomes $outcomes)
        for ($n = 0; $n -lt $tools.Count; $n++) {
            $results.Add((ConvertTo-DFManagerResult -Tool $tools[$n] -Outcome $outcomes[$n] -Manager $found.Manager.name -Success 'Updated'))
        }
        if ($found.Block.reactivate -and @($outcomes | Where-Object ExitCode -eq 0).Count) { Register-DFTool -Name $found.Manager.name @pathArgs 3>$null }
    }
    # Of a tool you released, only the program is updated.
    $released = @(Get-DFReleasedTool)
    $notable = @($groups | Where-Object { -not $_.Group[0].Found.Block.launchers } | ForEach-Object { $_.Group.Tool } | Where-Object { $_ -notin $released })
    Save-DFProgramNote -Tool @($results | Where-Object { $_.Result -eq 'Updated' -and $_.Tool -in $notable } | ForEach-Object { $db[$_.Tool] }) -Before $programs
    } finally { if ($check) { Complete-DFUpdateCheck -Check $check -Failed @($results | Where-Object Result -eq 'Failed' | ForEach-Object { $_.Tool }) @pathArgs } }
    $results.ToArray()
}
