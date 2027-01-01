#Requires -Version 7.2

# Setting a tool up changes the shell it runs in for a moment: variables, PATH, and what DotForge knows about this shell.
# Initialize-DFTool puts all of it back, in this one place. What is new on the PC isn't kept from before: it's looked up again.

function Invoke-DFShellAsItWas {
    <#
    .SYNOPSIS
        Runs a script block, and puts this shell back as it was: after success, an error, Ctrl+C, and when the reader of its output stops.
    .PARAMETER Script
        What to run.
    .OUTPUTS
        What the script block returns, once the shell is as it was.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][scriptblock]$Script)
    $state = Get-DFShellState
    # Handed on afterwards: the next command in the pipeline would work in the shell that is about to be put back.
    try { $result = & $Script } finally { Restore-DFShellState -State $state }
    $result
}

function Get-DFShellState {
    <#
    .SYNOPSIS
        What Restore-DFShellState puts back.
    .DESCRIPTION
        What DotForge remembers is changed in place, so from here on it works
        with copies, and the originals are kept aside.
    .OUTPUTS
        pscustomobject: Variables (every environment variable); Location; Preferences (global variables); Memory (the module's, by name); Written (Get-DFEnvState's table).
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidGlobalVars', '', Justification = 'The shell''s own preferences, and Get-DFEnvState''s table.')]
    [CmdletBinding()]
    param()
    $memory = @{}
    # The config as this shell read it, the run in progress, and what loaded tools use: their links and themes, and programs known to be here.
    foreach ($name in 'DFSessionConfig', 'DFSessionConfigured', 'DFConfigFromFile', 'DFConfigProblem', 'DFConfigMistake', 'DFDefaultsMistake', 'DFSetupRun', 'DFToolLinks', 'DFSessionThemes', 'DFToolAvailability', 'DFNewSetupNotes') {
        $value = Get-Variable -Name $name -Scope Script -ValueOnly -ErrorAction Ignore
        $memory[$name] = $value
        if ($value -is [hashtable]) { Set-Variable -Name $name -Scope Script -Value $value.Clone() -WhatIf:$false -Confirm:$false }
    }
    Set-Variable -Name DFNewSetupNotes -Scope Script -Value ([System.Collections.Generic.List[object]]::new()) -WhatIf:$false -Confirm:$false
    $written = $global:DFEnvState
    if ($written -is [hashtable]) {
        $copy = @{}
        foreach ($part in $written.Keys) { $copy[$part] = $written[$part].Clone() }
        # A table for each tool, changed in place too.
        foreach ($tool in @($copy['Kept'].Keys)) { $notes = [ordered]@{}; foreach ($name in $copy['Kept'][$tool].Keys) { $notes[$name] = $copy['Kept'][$tool][$name] }; $copy['Kept'][$tool] = $notes }
        $global:DFEnvState = $copy
    }
    $preferences = @{}
    foreach ($item in Get-Variable -Scope Global | Where-Object Name -match 'Preference$|^OutputEncoding$|^LASTEXITCODE$') { $preferences[$item.Name] = $item.Value }
    [pscustomobject]@{ Variables = [Environment]::GetEnvironmentVariables(); Location = Get-Location; Preferences = $preferences; Memory = $memory; Written = $written }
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
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidGlobalVars', '', Justification = 'The shell''s own preferences, and Get-DFEnvState''s table.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$State)
    # Preferences first: one that a script left at Stop would end this halfway.
    foreach ($name in $State.Preferences.Keys) { if ((Get-Variable -Name $name -Scope Global -ValueOnly -ErrorAction Ignore) -ne $State.Preferences[$name]) { Set-Variable -Name $name -Scope Global -Value $State.Preferences[$name] -WhatIf:$false -Confirm:$false } }
    foreach ($name in $State.Memory.Keys) { Set-Variable -Name $name -Scope Script -Value $State.Memory[$name] -WhatIf:$false -Confirm:$false }
    $global:DFEnvState = $State.Written
    # Before the variables: a tool that watches the folder (direnv) can change them.
    if ((Get-Location).Path -ne $State.Location.Path) { Set-Location -LiteralPath $State.Location.Path -ErrorAction Continue }
    $now = [Environment]::GetEnvironmentVariables()
    foreach ($name in $now.Keys) { if (-not $State.Variables.ContainsKey($name)) { Set-DFProcessVariable -Name $name -Value $null } }
    foreach ($name in $State.Variables.Keys) { if ($now[$name] -cne $State.Variables[$name]) { Set-DFProcessVariable -Name $name -Value $State.Variables[$name] } }
}
