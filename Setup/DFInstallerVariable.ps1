#Requires -Version 7.2

# Some packages set the tool's own location variable (scoop's fnm sets FNM_DIR). DotForge then follows
# that location: the variable reaches every new shell, whatever DotForge does.

function Get-DFInstallerVariable {
    <#
    .SYNOPSIS
        The values your user environment holds for a tool's location variables, to compare before and after an install.
    .PARAMETER Tool
        The tool record.
    .OUTPUTS
        System.Collections.Hashtable: variable -> value, only for those that are set.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param([Parameter(Mandatory)][pscustomobject]$Tool)
    $values = @{}
    foreach ($item in @(Get-DFToolRelocation -Tool $Tool)) {
        if ($item.Key -cmatch '^\$\{') { continue }
        $value = Get-DFDesktopEnvValue -Name $item.Key
        if ($value) { $values[$item.Key] = [Environment]::ExpandEnvironmentVariables($value) }
    }
    $values
}

function Update-DFSetupForInstaller {
    <#
    .SYNOPSIS
        A tool's plan after its install: the same, or one that follows a location its installer set.
    .DESCRIPTION
        A program that ignores the folder it is given gets a plan without one.
        When the install changed one of the tool's location variables, this
        shell gets the new value and the plan is made again with Follow. If the
        XDG location holds data too, the plan comes back with the question
        open: your data is never set aside for an installer.
    .PARAMETER Tool
        The tool record.
    .PARAMETER Setup
        Plan and ChosenBy, as planned before the install.
    .PARAMETER Before
        Get-DFInstallerVariable's result from before the install.
    .PARAMETER ToolsPath
        The folder of a record that has none of its own.
    .OUTPUTS
        pscustomobject: Plan, ChosenBy.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Changes only this session, after an install.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][pscustomobject]$Tool,
        [Parameter(Mandatory)][pscustomobject]$Setup,
        [Parameter(Mandatory)][hashtable]$Before,
        [string]$ToolsPath
    )
    if ($Tool.xdg?.folderCheck -and -not $Setup.Plan.OwnFolder) {
        # Only now can the program be asked, and it may not use the folder that was planned.
        $program = Get-DFProgramFolder -Tool $Tool
        if ($program.Status -in 'Own', 'Unusable', 'Unknown') {
            $plan = Get-DFToolSetupPlan -Tool $Tool -Redo:$Setup.Plan.Redo -ToolsPath $ToolsPath
            $plan.Problem = "$(Get-DFProgramFolderProblem -Tool $Tool -Found $program)"
            return [pscustomobject]@{ Plan = $plan; ChosenBy = 'default' }
        }
    }
    $after = Get-DFInstallerVariable -Tool $Tool
    $targets = @{}
    foreach ($item in @(Get-DFToolRelocation -Tool $Tool)) { $targets[$item.Key] = $item.Target }
    $set = @($after.Keys | Where-Object { $after[$_] -ne $Before[$_] -and (ConvertTo-DFPath $after[$_]) -ne $targets[$_] })
    # A choice already recorded, or existing data already followed, stands.
    if (-not $set -or $Setup.Plan.Links.Count -or (Get-DFEntryOwnership -Entry (Get-DFSetupEntry -Name $Tool.name))) { return $Setup }
    foreach ($name in $set) {
        [Environment]::SetEnvironmentVariable($name, $after[$name], 'Process')
        # No longer a value DotForge wrote, so it's treated as one set outside it.
        (Get-DFEnvState).Written.Remove($name)
    }
    $plan = Get-DFToolSetupPlan -Tool $Tool -ToolsPath $ToolsPath
    if ($plan.Question.Count -and -not @($plan.Question | Where-Object TargetHasContent)) {
        $plan = Get-DFToolSetupPlan -Tool $Tool -Choice Follow -ToolsPath $ToolsPath
    }
    [pscustomobject]@{ Plan = $plan; ChosenBy = 'default' }
}

function Invoke-DFInstalledToolSetup {
    <#
    .SYNOPSIS
        Sets one tool up, and says why when it can't.
    .PARAMETER Tool
        The tool record.
    .PARAMETER Setup
        Plan and ChosenBy, as planned before the install.
    .PARAMETER Before
        Get-DFInstallerVariable's result from before the install.
    .PARAMETER ToolsPath
        The folder of a record that has none of its own.
    .PARAMETER ToolDb
        Every tool record, to uninstall the program when this run installed it and setup fails.
    .OUTPUTS
        pscustomobject when it isn't set up: Reason, and Uninstalled (the program is gone again). Nothing when it is.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][pscustomobject]$Tool,
        [Parameter(Mandatory)][pscustomobject]$Setup,
        [Parameter(Mandatory)][hashtable]$Before,
        [string]$ToolsPath,
        [hashtable]$ToolDb
    )
    $current = Update-DFSetupForInstaller -Tool $Tool -Setup $Setup -Before $Before -ToolsPath $ToolsPath
    $run = Invoke-DFToolSetupPlan -Tool $Tool -Plan $current.Plan -ChosenBy $current.ChosenBy -ToolsPath $ToolsPath -ToolDb $ToolDb
    foreach ($note in $run.Notes) { Write-Warning "DotForge: $($Tool.name): $note" }
    if ($run.State -eq 'ready' -and -not $run.Reason) {
        # From here a reload between two install stages may load it.
        if ($script:DFSetupHold) { $null = $script:DFSetupHold.Remove($Tool.name) }
        return
    }
    # A question the install raised isn't a failure: the program stays, and the next run can ask it.
    if (-not $run.Report) { Clear-DFSetupUndo -Name $Tool.name }
    [pscustomobject]@{ Reason = $(if ($run.Step) { "couldn't $($run.Step): $($run.Reason)" } else { $run.Reason }); Uninstalled = [bool]$run.Report?.Uninstalled }
}
