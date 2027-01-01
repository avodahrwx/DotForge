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

function Get-DFGitInclude {
    <#
    .SYNOPSIS
        Every line in your git settings that includes another file, outside any repository. Changes nothing.
    .OUTPUTS
        pscustomobject: Status (Read; NoGit: git isn't installed; Failed: git can't read its settings); Lines ({ File: the settings file it is in; Name: include.path or includeif.<condition>.path; Value: as written; Path: the file as a full path }).
    #>
    [CmdletBinding()]
    param()
    $git = (Get-Command -Name git -CommandType Application -ErrorAction Ignore | Select-Object -First 1).Source
    if (-not $git) { return [pscustomobject]@{ Status = 'NoGit'; Lines = [object[]]@() } }
    $PSNativeCommandUseErrorActionPreference = $false   # "none" is exit code 1
    $parts = (@(& $git -C ([IO.Path]::GetPathRoot($HOME)) config --show-origin --null --get-regexp '^include(if\..*)?\.path$' 2>$null) -join "`n") -split "`0"
    if ($LASTEXITCODE -notin 0, 1) { return [pscustomobject]@{ Status = 'Failed'; Lines = [object[]]@() } }
    $lines = for ($n = 0; $n + 1 -lt $parts.Count; $n += 2) {
        $file = ConvertTo-DFPath ($parts[$n] -replace '^file:')
        $name, $value = $parts[$n + 1] -split "`n", 2
        if (-not $value) { continue }
        # As git takes it: a full path, one from your home folder, or one from the folder of the settings file.
        $path = ConvertTo-DFPath $(if ($value -match '^(~?[\\/]|[A-Za-z]:)') { $value } else { [IO.Path]::Combine([IO.Path]::GetDirectoryName($file), $value) })
        [pscustomobject]@{ File = $file; Name = $name; Value = $value; Path = $path }
    }
    [pscustomobject]@{ Status = 'Read'; Lines = [object[]]@($lines) }
}

function Format-DFGitRemoval {
    <#
    .SYNOPSIS
        The command that removes a setting, or one line of it, from a git settings file.
    .PARAMETER Name
        The setting.
    .PARAMETER File
        The settings file it is in.
    .PARAMETER Value
        Only the line with this value, as it is written there. Without --fixed-value git would read a path as a pattern, and find nothing.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Name, [Parameter(Mandatory)][string]$File, [string]$Value)
    $where = if ((ConvertTo-DFPath $File) -eq (ConvertTo-DFPath (Get-DFGitConfigFile))) { '--global' } else { "--file $(ConvertTo-DFPowerShellLiteral $File)" }
    if ($Value) { "git config $where --fixed-value --unset-all $Name $(ConvertTo-DFPowerShellLiteral $Value)" } else { "git config $where --unset-all $Name" }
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

function Edit-DFGitFile {
    <#
    .SYNOPSIS
        Writes or removes one setting in a git settings file.
    .PARAMETER File
        The file.
    .PARAMETER Name
        The setting.
    .PARAMETER Value
        Its value: replaces the one that is there.
    .PARAMETER Add
        Add a line with Value, next to others of the same name.
    .PARAMETER Remove
        Remove the line with this value, as it is written there. When there are several, git refuses.
    .OUTPUTS
        None. Throws when git can't write it.
    #>
    [CmdletBinding(DefaultParameterSetName = 'Write')]
    param(
        [Parameter(Mandatory)][string]$File, [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory, ParameterSetName = 'Write')][AllowEmptyString()][string]$Value, [Parameter(ParameterSetName = 'Write')][switch]$Add,
        [Parameter(Mandatory, ParameterSetName = 'Remove')][AllowEmptyString()][string]$Remove
    )
    $PSNativeCommandUseErrorActionPreference = $false
    $git = (Get-Command -Name git -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
    # A path is a pattern for git without --fixed-value, and then finds nothing.
    $arguments = if ($PSCmdlet.ParameterSetName -eq 'Remove') { '--fixed-value', '--unset', $Name, $Remove } elseif ($Add) { '--add', $Name, $Value } else { $Name, $Value }
    $output = @(& $git config --file $File @arguments 2>&1)
    if ($LASTEXITCODE -ne 0) { throw "git couldn't write $(Format-DFHomePath $File) (exit code $LASTEXITCODE): $($output -join ' ')" }
}

function Get-DFGitFileValue {
    <#
    .SYNOPSIS
        Every value a setting has in one git settings file, as written there.
    .PARAMETER File
        The file.
    .PARAMETER Name
        The setting.
    .OUTPUTS
        System.String. Throws when git can't read the file.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$File, [Parameter(Mandatory)][string]$Name)
    if (-not [IO.File]::Exists($File)) { return }
    $PSNativeCommandUseErrorActionPreference = $false   # "no value" is exit code 1
    $git = (Get-Command -Name git -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
    $output = (@(& $git config --file $File --null --get-all $Name 2>$null) -join "`n")
    if ($LASTEXITCODE -notin 0, 1) { throw "git can't read $(Format-DFHomePath $File) (exit code $LASTEXITCODE)" }
    $output -split "`0" | Where-Object { $_ }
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
