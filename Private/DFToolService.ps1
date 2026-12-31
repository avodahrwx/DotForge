#Requires -Version 7.2

# A Windows service that a tool brings (setup.service). Setup starts it (Setup/DFSetupService.ps1); uninstalling stops it first.

function Test-DFServiceStarted {
    <#
    .SYNOPSIS
        Whether a service runs, and starts with Windows.
    .PARAMETER Name
        The service.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][string]$Name)
    $service = Get-Service -Name $Name -ErrorAction Ignore
    [bool]($service -and $service.Status -eq 'Running' -and $service.StartType -eq 'Automatic')
}

function Invoke-DFServiceCommand {
    <#
    .SYNOPSIS
        Starts a tool's service, now and with Windows, or stops it. Asks for administrator rights.
    .PARAMETER Tool
        The tool record.
    .PARAMETER Do
        Start or Stop.
    .PARAMETER ToolDb
        Every tool record, for the elevator role.
    .OUTPUTS
        System.String: why it failed; nothing when it worked.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [Parameter(Mandatory)][ValidateSet('Start', 'Stop')][string]$Do, [Parameter(Mandatory)][hashtable]$ToolDb)
    $name = $Tool.setup.service.name
    $work = if ($Do -eq 'Start') { "Set-Service -Name $name -StartupType Automatic; Start-Service -Name $name" } else { "Stop-Service -Name $name -Force" }
    $elevation = Get-DFElevationMethod -ToolDb $ToolDb
    # Encoded, because gsudo, sudo and the administrator window each read quotes and $ in their own way.
    $script = "`$ErrorActionPreference = 'Stop'; `$ProgressPreference = 'SilentlyContinue'; try { $work } catch { `$_.Exception.Message; exit 1 }"
    $argv = 'powershell.exe', '-NoProfile', '-NonInteractive', '-OutputFormat', 'Text', '-EncodedCommand', [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($script))
    $result = Invoke-DFManagerCommand -Operation $(if ($Do -eq 'Start') { 'install' } else { 'remove' }) -Manager $Tool -Argv $argv -Elevation $(if ($elevation.Method -ne 'Direct') { $elevation })
    if ($result.ExitCode -ne 0) { "exit code $($result.ExitCode) $(@("$($result.Output)".Trim() -split "`r?`n" | Select-Object -First 2) -join ' ')".Trim() }
}
