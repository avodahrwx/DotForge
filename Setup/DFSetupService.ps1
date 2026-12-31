#Requires -Version 7.2

# The Service step: starts a Windows service a tool brings (setup.service), now and with Windows. Only for a program this run
# installs; a service that was there already is yours, and stays as it is.

function Get-DFSetupService {
    <#
    .SYNOPSIS
        The service a tool's setup would start. Changes nothing.
    .PARAMETER Tool
        A normalized tool record.
    .PARAMETER Entry
        Its machine record entry; empty when it has none.
    .OUTPUTS
        pscustomobject: Steps; Notes; Problem (the program is here without its service, so it can't be started).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [Parameter(Mandatory)][System.Collections.IDictionary]$Entry)
    $result = [pscustomobject]@{ Steps = [object[]]@(); Notes = [string[]]@(); Problem = '' }
    $service = ${Tool}?.setup?.service
    if (-not $service -or $Tool.name -in @(Get-DFConfig SkipSetup) -or (Test-DFSetupFinished -Entry ($Entry['undo']?['before'] ?? $Entry))) { return $result }
    $installed = $Entry['undo']?['installed']
    if (-not $installed -and (Test-DFToolInstalled -Tool $Tool)) {
        if (Get-Service -Name $service.name -ErrorAction Ignore) { $result.Notes = @("the $($service.name) service that is on this PC already, as it is") }
        else {
            $program = Get-Command -Name $Tool.executable -CommandType Application -ErrorAction Ignore | Select-Object -First 1
            $result.Problem = "$($program.Source ?? $Tool.executable) is on this PC without its Windows service. Remove that copy, then run Install-DFTool $($Tool.name) again"
        }
        return $result
    }
    $result.Steps = @(New-DFSetupStep -Action Service -Path $service.name -Text $service.text)
    $result
}

function Invoke-DFSetupService {
    <#
    .SYNOPSIS
        Starts the plan's service, and makes it start with Windows. Asks for administrator rights only when that isn't so already.
    .DESCRIPTION
        Has no undo of its own: the step exists only when this run installed the
        program, so a failure uninstalls it, and the service goes with it.
    .PARAMETER Tool
        The tool record.
    .PARAMETER Run
        Invoke-DFToolSetupPlan's result; gets Step.
    .PARAMETER ToolDb
        Every tool record, for the elevator role.
    .PARAMETER KeepReady
        See Start-DFSetupStep.
    .OUTPUTS
        None. Throws when the service doesn't run afterwards.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [Parameter(Mandatory)][pscustomobject]$Run, [hashtable]$ToolDb, [switch]$KeepReady)
    $step = (Get-DFSetupService -Tool $Tool -Entry (Get-DFSetupEntry -Name $Tool.name)).Steps | Select-Object -First 1
    if (-not $step) { return }
    Start-DFSetupStep -Step $step -Run $Run -KeepReady:$KeepReady
    if (Test-DFServiceStarted -Name $step.Path) { return }
    $why = Invoke-DFServiceCommand -Tool $Tool -Do Start -ToolDb ($ToolDb ?? @{})
    if ($why) { throw "the $($step.Path) service couldn't be started: $why" }
    if (-not (Test-DFServiceStarted -Name $step.Path)) { throw "the $($step.Path) service doesn't run" }
}
