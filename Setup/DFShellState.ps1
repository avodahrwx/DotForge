#Requires -Version 7.2

# What a command changes in the shell it runs in, and puts back: Initialize-DFTool sets tools up, and leaves the shell as it was.

function Invoke-DFShellAsItWas {
    <#
    .SYNOPSIS
        Runs a script block, and puts back what it changed in this shell.
    .PARAMETER Script
        What to run.
    .OUTPUTS
        What the script block returns.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][scriptblock]$Script)
    $state = Get-DFShellState
    try { & $Script } finally { Restore-DFShellState -State $state }
}

function Get-DFShellState {
    <#
    .SYNOPSIS
        What Restore-DFShellState puts back.
    .OUTPUTS
        pscustomobject: Memory (what DotForge remembers about this shell, by variable).
    #>
    [CmdletBinding()]
    param()
    $memory = @{}
    foreach ($name in 'DFSessionConfig', 'DFSessionConfigured', 'DFConfigFromFile', 'DFConfigProblem', 'DFConfigMistake', 'DFDefaultsMistake', 'DFSetupRun') {
        $memory[$name] = Get-Variable -Name $name -Scope Script -ValueOnly -ErrorAction Ignore
    }
    [pscustomobject]@{ Memory = $memory }
}

function Restore-DFShellState {
    <#
    .SYNOPSIS
        Puts this shell back as Get-DFShellState found it.
    .PARAMETER State
        Its result.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$State)
    foreach ($name in $State.Memory.Keys) { Set-Variable -Name $name -Scope Script -Value $State.Memory[$name] -WhatIf:$false -Confirm:$false }
}
