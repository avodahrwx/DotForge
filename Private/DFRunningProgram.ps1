#Requires -Version 7.2

# A tool DotForge itself runs in (PowerShell). Its update or removal would need this very program to
# close: scoop refuses, and an installer could end the session, and an SSH connection with it.

function Get-DFSessionProgram {
    <#
    .SYNOPSIS
        The full path of the program this session runs in. The place tests stand in for.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()
    [Environment]::ProcessPath
}

function Test-DFRunningProgram {
    <#
    .SYNOPSIS
        Whether a tool is the program this session runs in. Another copy of it counts too: a package manager may use it.
    .PARAMETER Tool
        A normalized tool record.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][pscustomobject]$Tool)
    $Tool.type -eq 'exe' -and [IO.Path]::GetFileName("$(Get-DFSessionProgram)") -eq $Tool.executable
}

function Format-DFManagerCommand {
    <#
    .SYNOPSIS
        The command a person types to update or remove a package themselves.
    .PARAMETER Block
        The manager's installs block.
    .PARAMETER Operation
        update or remove.
    .PARAMETER Id
        The package's id.
    .OUTPUTS
        System.String; empty when the manager has no such command.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Block, [Parameter(Mandatory)][ValidateSet('update', 'remove')][string]$Operation, [Parameter(Mandatory)][string]$Id)
    $command = $Block.$Operation
    if ($command -is [pscustomobject] -and $command.PSObject.Properties['function']?.Value) {
        $arguments = foreach ($argument in $command.PSObject.Properties['args']?.Value.PSObject.Properties) { if ($argument.Value -is [string]) { "-$($argument.Name) $($argument.Value.Replace('{id}', $Id))" } elseif ($argument.Value -eq $true) { "-$($argument.Name)" } }
        return @($command.function) + @($arguments) -join ' '
    }
    if (-not $command -or @($command)[0] -isnot [string]) { return '' }
    (Expand-DFInstallArgv -Template @($command) -Values @{ ids = @($Id) }) -join ' '
}

function Format-DFRunningProgramHint {
    <#
    .SYNOPSIS
        How to update or remove the program this session runs in, from outside it.
    .PARAMETER Tool
        A normalized tool record.
    .PARAMETER Found
        Find-DFToolSource's result; without a manager, no command is named.
    .PARAMETER Operation
        update or remove.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][pscustomobject]$Tool,
        [Parameter(Mandatory)][pscustomobject]$Found,
        [Parameter(Mandatory)][ValidateSet('update', 'remove')][string]$Operation
    )
    $command = if ($Found.Manager) { Format-DFManagerCommand -Block $Found.Block -Operation $Operation -Id $Found.Id }
    $how = if ($command) { $command } else { "$Operation it there" }
    $admin = if ($command -and $Found.Block.elevate) { ' as administrator' }
    "DotForge runs in it. Close every $($Tool.executable), then in cmd$($admin): $how"
}

function Get-DFInUseReason {
    <#
    .SYNOPSIS
        Why a tool can't be updated or removed right now: this session runs in it, or it is a multiplexer with sessions. Empty when it can.
    .PARAMETER Tool
        A normalized tool record.
    .PARAMETER Found
        Find-DFToolSource's result.
    .PARAMETER Operation
        update or remove.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][pscustomobject]$Tool,
        [Parameter(Mandatory)][pscustomobject]$Found,
        [Parameter(Mandatory)][ValidateSet('update', 'remove')][string]$Operation
    )
    if (Test-DFRunningProgram -Tool $Tool) { return Format-DFRunningProgramHint -Tool $Tool -Found $Found -Operation $Operation }
    if (-not (Get-DFSessionBlock -Tool $Tool)) { return '' }
    try { $sessions = @(Get-DFToolSession -Tool $Tool | Where-Object State -ne 'Stopped') } catch { return "$_. End its sessions first" }
    if (-not $sessions) { return '' }
    "it has running sessions ($($sessions.Name -join ', ')). End them first: $(@($sessions | ForEach-Object { "muxk $($_.Name) -With $($Tool.name)" }) -join '; ')"
}
