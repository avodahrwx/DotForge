#Requires -Version 7.2

# Reading the user's git settings. Git is always asked: they can be in several files.

function Get-DFGitSetting {
    <#
    .SYNOPSIS
        The value git uses for a setting outside any repository, from whichever settings file it is in. Changes nothing.
    .PARAMETER Name
        The setting; more than one when git has several names for it. The first that has a value is the answer.
    .OUTPUTS
        pscustomobject: Status (Set; Unset; NoGit: git isn't installed; Failed: git can't read its settings); Name; Value; Reason (Failed only).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string[]]$Name)
    $result = [pscustomobject]@{ Status = 'Unset'; Name = $Name[0]; Value = ''; Reason = '' }
    # Not 'git': that can be a function or alias of the user's.
    $git = (Get-Command -Name git -CommandType Application -ErrorAction Ignore | Select-Object -First 1).Source
    if (-not $git) { $result.Status = 'NoGit'; return $result }
    $PSNativeCommandUseErrorActionPreference = $false   # "no value" is exit code 1
    foreach ($item in $Name) {
        # From the root of the drive: the settings of the repository you are in don't count.
        $output = @(& $git -C ([IO.Path]::GetPathRoot($HOME)) config --get $item 2>&1)
        if ($LASTEXITCODE -eq 0) { $result.Status = 'Set'; $result.Name = $item; $result.Value = "$($output -join "`n")"; return $result }
        if ($LASTEXITCODE -ne 1) { $result.Status = 'Failed'; $result.Reason = "$($output -join ' ')"; return $result }
    }
    $result
}

function Get-DFGitDeclaration {
    <#
    .SYNOPSIS
        One git setting a tool's record declares (setup.gitConfig), with every name git has for it.
    .PARAMETER Tool
        A normalized tool record.
    .PARAMETER Name
        The setting; all of them when left out.
    .OUTPUTS
        pscustomobject per setting: Name; Value (a template); Names (Name first).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [string]$Name)
    foreach ($item in @(${Tool}?.setup?.gitConfig?.PSObject.Properties)) {
        if (-not $item -or ($Name -and $item.Name -ne $Name)) { continue }
        [pscustomobject]@{ Name = $item.Name; Value = $item.Value.value; Names = [string[]]@(@($item.Name) + @($item.Value.same)) }
    }
}
