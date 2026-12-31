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
    $command = @(if ($Found.Manager) { $Found.Block.$Operation })
    $how = if ($command -and $command[0] -is [string]) { "$((Expand-DFInstallArgv -Template $command -Values @{ ids = @($Found.Id) }) -join ' ')" } else { "$Operation it there" }
    $admin = if ($command -and $Found.Block.elevate) { ' as administrator' }
    "DotForge runs in it. Close every $($Tool.executable), then in cmd$($admin): $how"
}
