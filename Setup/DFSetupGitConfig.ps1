#Requires -Version 7.2

# The GitConfig steps: git settings a tool's record declares (setup.gitConfig), written once, only when git has no value.

function Get-DFSetupGitConfig {
    <#
    .SYNOPSIS
        The git settings setup would write. A value of yours is never changed.
    .DESCRIPTION
        One DotForge wrote is planned again only when it still has that value
        and the program it names is gone. One you removed or changed since is yours.
    .PARAMETER Tool
        A normalized tool record.
    .PARAMETER Entry
        Its machine record entry; empty when it has none.
    .OUTPUTS
        pscustomobject: Steps; Notes; Problem (git can't read its settings).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [Parameter(Mandatory)][System.Collections.IDictionary]$Entry)
    $result = [pscustomobject]@{ Steps = [object[]]@(); Notes = [string[]]@(); Problem = '' }
    if ($Tool.name -in @(Get-DFConfig SkipSetup)) { return $result }
    foreach ($want in Get-DFGitDeclaration -Tool $Tool) {
        $current = Get-DFGitSetting -Name $want.Names
        if ($current.Status -eq 'NoGit') { continue }   # planned once git is there
        if ($current.Status -eq 'Failed') { $result.Problem = "git can't read its settings ($($current.Reason))"; return $result }
        $recorded = @($Entry['artifacts'] | Where-Object { $_ -and $_['type'] -eq 'gitConfig' -and $_['name'] -eq $want.Name })[0]
        $gone = $current.Value -and [IO.Path]::IsPathFullyQualified($current.Value) -and (Test-DFPathGone $current.Value)
        if ($recorded) { if (-not $gone -or $current.Value -ne $recorded['value']) { continue } }
        elseif ($current.Status -eq 'Set') {
            $result.Notes += "your git setting $($current.Name) = $($current.Value)$(if ($gone) { ', which is gone: git can''t use it until you correct it' })"
            continue
        }
        $value = if ($want.Value -eq '${EXECUTABLE}') { Get-DFSetupProgram -Tool $Tool } else { $want.Value }
        $result.Steps += New-DFSetupStep -Action GitConfig -Path $want.Name -Target "$value"
    }
    $result
}

function Invoke-DFSetupGitConfig {
    <#
    .SYNOPSIS
        Runs a plan's GitConfig steps, recording each one.
    .DESCRIPTION
        Looks again first: the program may have been installed since, and the
        setting made. Git's settings file is kept as it was, for the undo.
    .PARAMETER Tool
        The tool record.
    .PARAMETER Plan
        Its plan.
    .PARAMETER Run
        Invoke-DFToolSetupPlan's result; gets Step.
    .PARAMETER KeepReady
        See Start-DFSetupStep.
    .OUTPUTS
        None. Throws when git doesn't use the value afterwards.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [Parameter(Mandatory)][pscustomobject]$Plan, [Parameter(Mandatory)][pscustomobject]$Run, [switch]$KeepReady)
    $planned = @($Plan.Steps | Where-Object Action -eq 'GitConfig')
    if (-not $planned) { return }
    $now = Get-DFSetupGitConfig -Tool $Tool -Entry (Get-DFSetupEntry -Name $Tool.name)
    if ($now.Problem) { throw $now.Problem }
    foreach ($step in $now.Steps | Where-Object { $_.Path -in $planned.Path }) {
        Start-DFSetupStep -Step $step -Run $Run -KeepReady:$KeepReady -Undo (New-DFSetupUndoStep -Kind path -Path (Get-DFGitConfigFile) -Tool $Tool.name)
        if (-not $step.Target) { throw "$($Tool.executable) wasn't found; a new shell may find it" }
        Set-DFGitSetting -Name $step.Path -Value $step.Target
        Set-DFSetupUndoHash -Name $Tool.name
        $used = Get-DFGitSetting -Name (Get-DFGitDeclaration -Tool $Tool -Name $step.Path).Names
        if ($used.Value -ne $step.Target) { throw "git uses another value: $($used.Name) = $($used.Value)" }
        Update-DFMachineRecord {
            param([hashtable]$Tools)
            $entry = Get-DFMachineRecordEntry -Tools $Tools -Name $Tool.name
            $kept = @($entry['artifacts'] | Where-Object { $_ -and $_['type'] -eq 'gitConfig' -and $_['name'] -ne $step.Path })
            Set-DFMachineRecordArtifact -Entry $entry -Group Git -Artifact ($kept + [ordered]@{ type = 'gitConfig'; name = $step.Path; value = $step.Target })
        }
    }
}

function Set-DFGitSetting {
    <#
    .SYNOPSIS
        Writes one setting to your global git settings.
    .PARAMETER Name
        The setting.
    .PARAMETER Value
        Its value.
    .OUTPUTS
        None. Throws when git can't write it.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Invoke-DFToolSetupPlan stops before this with -WhatIf.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Name, [Parameter(Mandatory)][string]$Value)
    $PSNativeCommandUseErrorActionPreference = $false
    $git = (Get-Command -Name git -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
    $output = @(& $git config --global $Name $Value 2>&1)
    if ($LASTEXITCODE -ne 0) { throw "git couldn't write it (exit code $LASTEXITCODE): $($output -join ' ')" }
}

function Get-DFGitConfigFile {
    <#
    .SYNOPSIS
        The file 'git config --global' writes to: GIT_CONFIG_GLOBAL, else ~\.gitconfig, unless only the one in the XDG folder exists.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()
    if ($Env:GIT_CONFIG_GLOBAL) { return $Env:GIT_CONFIG_GLOBAL }
    # Git takes HOME first, which can differ from PowerShell's.
    $homeFile = Join-Path ($Env:HOME ? $Env:HOME : $HOME) '.gitconfig'
    $xdgFile = ConvertTo-DFPath (Join-Path (Get-DFXdgPath Config) 'git/config')
    if ((Test-Path -LiteralPath $xdgFile) -and -not (Test-Path -LiteralPath $homeFile)) { $xdgFile } else { $homeFile }
}
