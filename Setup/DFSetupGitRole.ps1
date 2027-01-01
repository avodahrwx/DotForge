#Requires -Version 7.2

# The GitRole steps: git's settings for a role that only your config fills (commit-signing). Naming a tool in Defaults is your
# permission to change settings you already have; the old values are recorded, and come back when you name another tool or none.

function Get-DFSetupGitRole {
    <#
    .SYNOPSIS
        What git's settings for a tool's roles still need. Changes nothing.
    .DESCRIPTION
        The tool named in Defaults gets its settings; what an earlier tool set
        and this one doesn't need goes back to your value. With no tool named,
        the one that has the role gives your values back. A value you changed
        after DotForge wrote it is yours: it stays, until you name another
        tool or key.
    .PARAMETER Tool
        A normalized tool record.
    .PARAMETER Entry
        Its machine record entry; empty when it has none.
    .PARAMETER Repair
        Only correct a program that moved, whatever your config says now: nobody asked for a switch.
    .PARAMETER Release
        Give your values back whatever Defaults says: the tool is being removed.
    .OUTPUTS
        pscustomobject: Steps (GitRole); Changes (Get-DFGitRoleChange's results); Remarks (what to know); Problem; Unrecorded;
        Roles (role -> the key to record, or $null when the tool gives the role up).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [Parameter(Mandatory)][System.Collections.IDictionary]$Entry, [switch]$Repair, [switch]$Release)
    $result = [pscustomobject]@{ Steps = [object[]]@(); Changes = [object[]]@(); Remarks = [string[]]@(); Problem = ''; Unrecorded = $false; Roles = [ordered]@{} }
    if ($Tool.name -in @(Get-DFConfig SkipSetup) -and -not $Release) { return $result }
    foreach ($property in @(${Tool}?.roles?.PSObject.Properties)) {
        if (-not $property -or -not $property.Value.gitConfig) { continue }
        $role = $property.Name
        $chosen = if ($Release) { '' } else { "$((Get-DFConfig Defaults -Default @{})[$role])" }
        $mine = $Entry['gitRoles']?[$role]
        if ($chosen -ne $Tool.name -and ($chosen -or -not $mine)) { continue }
        # A misspelled role or setting must not look like giving the role up.
        if (-not $chosen -and -not $Release -and @(Get-DFConfigProblem)) { continue }
        $key = "$(Get-DFConfig SigningKey)"
        $same = $chosen -and $mine -and "$($mine['key'])" -eq $key
        if ($Repair -and -not $same) { continue }
        $check = Get-DFGitSetting -Name 'user.signingkey'
        if ($check.Status -eq 'NoGit') { continue }   # planned once git is there
        if ($check.Status -eq 'Failed') { $result.Problem = "git can't read its settings ($($check.Reason))"; return $result }
        $holder = Get-DFGitRoleHolder -Role $role | Where-Object Tool -ne $Tool.name | Select-Object -First 1
        $written = @(@($Entry['artifacts']) + @(if ($holder) { (Get-DFSetupEntry -Name $holder.Tool)['artifacts'] }) | Where-Object { $_ -and $_['type'] -eq 'gitConfig' -and $_['role'] -eq $role })
        $want = [ordered]@{}
        if ($chosen) {
            $found = Get-DFGitRoleWant -Tool $Tool -Role $property.Value -Key $key -Written $written
            if ($found.Problem -and -not $same) { $result.Problem = "$role`: $($found.Problem)"; return $result }
            $want = $found.Want
        }
        $names = @(@($want.Keys) + @($written | ForEach-Object { $_['name'] }) | Select-Object -Unique)
        # Finished before: only a program that moved is corrected.
        if ($same) { $names = @($names | Where-Object { $name = $_; $written | Where-Object { $_['name'] -eq $name -and (Test-DFGitProgramGone -Artifact $_) } }) }
        foreach ($name in $names) {
            $change = Get-DFGitRoleChange -Name $name -Role $role -Want $want[$name] -Written ($written | Where-Object { $_['name'] -eq $name } | Select-Object -First 1)
            $result.Changes += $change
            if ($change.Current -cne $change.Final) {
                $result.Steps += New-DFSetupStep -Action GitRole -Path $name -Target $change.Final -Text (Format-DFGitRoleChange -Change $change)
            }
        }
        if ($chosen -and -not $same) {
            $result.Remarks += @($property.Value.notes)
            if ((Get-DFGitSetting -Name 'commit.gpgsign').Value -notin 'true', 'yes', 'on', '1') {
                $result.Remarks += 'git signs a commit only when you ask it to; for every commit: git config --global commit.gpgsign true'
            }
        }
        if (-not $same) { $result.Unrecorded = $true; $result.Roles[$role] = if ($chosen) { $key } }
    }
    $result
}

function Get-DFGitRoleWant {
    <#
    .SYNOPSIS
        The value each of a role's git settings should have for this tool, with the key checked.
    .DESCRIPTION
        A list of programs gives the first that exists; with none, the setting
        is left out and git uses its own.
    .PARAMETER Tool
        The tool record.
    .PARAMETER Role
        Its role block.
    .PARAMETER Key
        SigningKey from your config; empty keeps the key git has, when it fits.
    .PARAMETER Written
        The settings DotForge wrote for the role.
    .OUTPUTS
        pscustomobject: Want (setting -> { Value; IsDefault }); Problem (why the key can't be used).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [Parameter(Mandatory)][pscustomobject]$Role, [string]$Key, [AllowEmptyCollection()][object[]]$Written = @())
    $result = [pscustomobject]@{ Want = [ordered]@{}; Problem = '' }
    foreach ($setting in $Role.gitConfig.PSObject.Properties) {
        $value = $setting.Value
        if ($value -is [string] -and $value -eq '${KEY}') {
            $given = $Key
            if (-not $given) {
                # Your own key, from before DotForge wrote one.
                $given = (Get-DFGitRoleChange -Name $setting.Name -Written ($Written | Where-Object { $_['name'] -eq $setting.Name } | Select-Object -First 1)).Final
            }
            $checked = Test-DFGitRoleKey -Tool $Tool -Rule $Role.key -Value $given -Existing:(-not $Key)
            if ($checked.Problem) { $result.Problem = $checked.Problem; return $result }
            if ($Key) { $result.Want[$setting.Name] = [pscustomobject]@{ Value = $checked.Value; IsDefault = $false } }
            continue
        }
        if ($value -is [array]) {
            $program = $value | ForEach-Object { ConvertTo-DFPath ([Environment]::ExpandEnvironmentVariables($_)) } | Where-Object { Test-Path -LiteralPath $_ -PathType Leaf } | Select-Object -First 1
            if ($program) { $result.Want[$setting.Name] = [pscustomobject]@{ Value = $program; IsDefault = $false } }
            continue
        }
        $isObject = $value -is [pscustomobject]
        $result.Want[$setting.Name] = [pscustomobject]@{ Value = $(if ($isObject) { $value.value } else { $value }); IsDefault = $isObject -and [bool]$value.default }
    }
    $result
}

function Test-DFGitRoleKey {
    <#
    .SYNOPSIS
        Checks that a key exists and is the kind the tool uses. Opens only public key files.
    .PARAMETER Tool
        The tool record.
    .PARAMETER Rule
        The role block's key: is (what it should be, in words), required, file and text (regular expressions), args (asks the program).
    .PARAMETER Value
        The key: from your config, or the one git has.
    .PARAMETER Existing
        It's the one git has.
    .OUTPUTS
        pscustomobject: Value (as git should have it); Problem.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [AllowNull()][pscustomobject]$Rule, [AllowEmptyString()][string]$Value, [switch]$Existing)
    $result = [pscustomobject]@{ Value = $Value; Problem = '' }
    if (-not $Rule) { return $result }
    $advice = "Set SigningKey in your DotForge config to $($Rule.is)"
    if (-not $Value) { if ($Rule.required) { $result.Problem = "it needs a key. $advice" }; return $result }
    $said = if ($Existing) { "git's user.signingkey, $Value," } else { "SigningKey, $Value," }
    if ($Rule.text -and $Value -cmatch $Rule.text) { return $result }
    if ($Rule.file) {
        $path = ConvertTo-DFPath $Value 3>$null
        # Git also takes the private key's path; the public one beside it says what it is.
        $public = if ($Existing -and $path -notlike '*.pub') { "$path.pub" } else { $path }
        $result.Problem = if (-not [IO.Path]::IsPathFullyQualified($path) -or $public -notlike '*.pub') { "$said isn't the path of a public key file (.pub). $advice" }
            elseif (-not (Test-Path -LiteralPath $public -PathType Leaf)) { "$said doesn't exist. $advice" }
            elseif ("$(Get-Content -LiteralPath $public -TotalCount 1)" -cnotmatch $Rule.file) { "$said isn't a public key of the right kind. $advice" }
            else { '' }
        if (-not $Existing) { $result.Value = $path }
        return $result
    }
    if ($Value -match '[\\/:]') { $result.Problem = "$said isn't a key this tool can use. $advice"; return $result }
    if ($Rule.args) {
        $program = Get-DFSetupProgram -Tool $Tool
        if (-not $program) { return $result }   # not installed yet: checked again before anything is written
        $arguments = @($Rule.args | ForEach-Object { $_.Replace('${KEY}', $Value) })
        $PSNativeCommandUseErrorActionPreference = $false
        $null = & $program @arguments 2>&1
        if ($LASTEXITCODE -ne 0) { $result.Problem = "$said isn't a key $($Tool.name) has. $advice" }
    }
    $result
}

function Get-DFGitRoleChange {
    <#
    .SYNOPSIS
        One git setting: what git uses now, what it would use without DotForge's value, and what it should use.
    .DESCRIPTION
        Was is the value in the file DotForge writes to, not the one git uses:
        a value in your other settings file is never touched, and counts again
        once DotForge's is gone.
    .PARAMETER Name
        The setting.
    .PARAMETER Role
        The role it belongs to.
    .PARAMETER Want
        Get-DFGitRoleWant's value for it; none gives your own value back.
    .PARAMETER Written
        The recorded artifact, when DotForge wrote this setting.
    .OUTPUTS
        pscustomobject: Name; Current and Final (empty: not set); File; Write (the value for that file; $null removes it);
        Artifact (what to record; none when the final value is your own); Yours (a value you changed stays).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Name, [string]$Role, [AllowNull()][pscustomobject]$Want, [AllowNull()][System.Collections.IDictionary]$Written)
    $layers = @(Get-DFGitLayer -Name $Name)
    $current = if ($layers) { $layers[-1].Value } else { '' }
    $file = ConvertTo-DFPath (Get-DFGitConfigFile)
    $ours = $Written -and $current -ceq $Written['value']
    if ($ours) { $file = $Written['file'] }
    $inFile = $layers | Where-Object File -eq $file | Select-Object -Last 1
    $was = if ($ours) { $Written['was'] } elseif ($inFile) { $inFile.Value }
    # Your value: what git uses when DotForge's is taken out of its file.
    $yours = if (-not $ours) { $current } else {
        $rest = @($layers | ForEach-Object { if ($_ -ne $inFile) { $_.Value } elseif ($null -ne $was) { $was } })
        if ($rest) { $rest[-1] } else { '' }
    }
    $fits = -not $Want -or (Test-DFGitValueSame $yours $Want.Value) -or (-not $yours -and $Want.IsDefault)
    $final = if ($fits) { $yours } else { $Want.Value }
    $artifact = if (-not $fits) {
        $new = [ordered]@{ type = 'gitConfig'; name = $Name; value = $final; role = $Role; file = $file }
        if ($null -ne $was) { $new['was'] = $was }
        $new
    }
    [pscustomobject]@{ Name = $Name; Current = $current; Final = $final; File = $file; Write = $(if ($fits) { $was } else { $final }); Artifact = $artifact; Yours = [bool]($Written -and -not $ours) }
}

function Test-DFGitValueSame {
    <#
    .SYNOPSIS
        Whether two values of a git setting mean the same: equal, or the same path written differently.
    .PARAMETER One
        A value.
    .PARAMETER Other
        Another.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([AllowEmptyString()][string]$One, [AllowEmptyString()][string]$Other)
    if ($One -ceq $Other) { return $true }
    if ($One -notmatch '^(~|[A-Za-z]:)[\\/]' -or $Other -notmatch '^(~|[A-Za-z]:)[\\/]') { return $false }
    (ConvertTo-DFPath $One) -eq (ConvertTo-DFPath $Other)
}

function Get-DFGitLayer {
    <#
    .SYNOPSIS
        Every value a git setting has outside a repository, with the file it is in. Git uses the last one.
    .PARAMETER Name
        The setting.
    .OUTPUTS
        pscustomobject per value: File, Value.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Name)
    $git = (Get-Command -Name git -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
    $PSNativeCommandUseErrorActionPreference = $false   # "no value" is exit code 1
    $parts = "$(& $git -C ([IO.Path]::GetPathRoot($HOME)) config --show-origin --null --get-all $Name 2>$null)" -split "`0"
    for ($n = 0; $n + 1 -lt $parts.Count; $n += 2) {
        $file = $parts[$n] -replace '^file:'
        [pscustomobject]@{ File = $(if ([IO.Path]::IsPathFullyQualified($file)) { ConvertTo-DFPath $file } else { $file }); Value = $parts[$n + 1] }
    }
}

function Format-DFGitRoleChange {
    <#
    .SYNOPSIS
        A change to a git setting in words, for the plan.
    .PARAMETER Change
        Get-DFGitRoleChange's result.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Change)
    $show = { param($Value) if (-not $Value) { 'not set' } elseif ([IO.Path]::IsPathFullyQualified($Value)) { Format-DFHomePath $Value } else { $Value } }
    $verb = if ($Change.Artifact) { 'changes' } else { 'puts back' }
    "$verb $($Change.Name) in your git settings: $(& $show $Change.Current) -> $(& $show $Change.Final)"
}

function Test-DFGitProgramGone {
    <#
    .SYNOPSIS
        Whether a git setting DotForge wrote still names its program, and that program is gone.
    .PARAMETER Artifact
        The recorded setting.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Artifact)
    $Artifact['name'] -like '*.program' -and [IO.Path]::IsPathFullyQualified($Artifact['value']) -and (Test-DFPathGone $Artifact['value']) -and
        (Get-DFGitSetting -Name $Artifact['name']).Value -ceq $Artifact['value']
}

function Invoke-DFSetupGitRole {
    <#
    .SYNOPSIS
        Writes a plan's GitRole steps together, and records them. Another tool that had the role loses it.
    .DESCRIPTION
        Looks again first: the program may have been installed since. Every
        settings file is kept as it was, and the other tool's record too, for
        the undo.
    .PARAMETER Tool
        The tool record.
    .PARAMETER Run
        Invoke-DFToolSetupPlan's result; gets Step.
    .PARAMETER Repair
        See Get-DFSetupGitRole.
    .PARAMETER KeepReady
        See Start-DFSetupStep.
    .OUTPUTS
        None. Throws when git doesn't use the values afterwards.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [Parameter(Mandatory)][pscustomobject]$Run, [switch]$Repair, [switch]$KeepReady)
    $now = Get-DFSetupGitRole -Tool $Tool -Entry (Get-DFSetupEntry -Name $Tool.name) -Repair:$Repair
    if ($now.Problem) { $Run.Step = "set up $($Tool.name) in your git settings"; throw $now.Problem }
    if (-not $now.Changes -and -not $now.Roles.Count) { return }
    $others = @($now.Roles.Keys | ForEach-Object { Get-DFGitRoleHolder -Role $_ } | Where-Object Tool -ne $Tool.name | ForEach-Object { $_.Tool } | Select-Object -Unique)
    $undo = @(
        foreach ($name in $others) {
            $entry = Get-DFSetupEntry -Name $name
            [ordered]@{ kind = 'gitRole'; path = $name; artifacts = @($entry['artifacts']); gitRoles = $entry['gitRoles'] }
        }
        if ($now.Steps) { $now.Changes | ForEach-Object { $_.File } | Select-Object -Unique | ForEach-Object { New-DFSetupUndoStep -Kind path -Path $_ -Tool $Tool.name } }
    )
    $step = if ($now.Steps) { $now.Steps[0] } else { New-DFSetupStep -Action GitRole -Path "$($now.Roles.Keys)" }
    Start-DFSetupStep -Step $step -Run $Run -KeepReady:$KeepReady -Undo $undo
    if ($now.Steps) { $Run.Step = "set $($now.Steps.Path -join ', ') in your git settings" }
    Write-DFGitRoleChange -Change $now.Changes
    if ($now.Steps) { Set-DFSetupUndoHash -Name $Tool.name }
    foreach ($change in $now.Changes) {
        $used = "$((Get-DFGitSetting -Name $change.Name).Value)"
        if ($used -cne $change.Final) { throw "git uses another value: $($change.Name) = $used" }
    }
    Set-DFGitRoleRecord -Name $Tool.name -Plan $now -Other $others
}

function Write-DFGitRoleChange {
    <#
    .SYNOPSIS
        Writes git settings to the files they belong in.
    .PARAMETER Change
        Get-DFGitRoleChange's results.
    .OUTPUTS
        None. Throws when git can't write one.
    #>
    [CmdletBinding()]
    param([AllowEmptyCollection()][object[]]$Change = @())
    $PSNativeCommandUseErrorActionPreference = $false
    $git = (Get-Command -Name git -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
    foreach ($item in $Change | Where-Object { $_.Current -cne $_.Final }) {
        $null = [IO.Directory]::CreateDirectory((Split-Path $item.File))
        $arguments = if ($null -ne $item.Write) { @($item.Name, $item.Write) } else { @('--unset', $item.Name) }
        $output = @(& $git config --file $item.File @arguments 2>&1)
        if ($LASTEXITCODE -ne 0) { throw "git couldn't write $($item.Name) (exit code $LASTEXITCODE): $($output -join ' ')" }
    }
}

function Set-DFGitRoleRecord {
    <#
    .SYNOPSIS
        Records which settings DotForge wrote for a tool's roles, and that no other tool has them.
    .PARAMETER Name
        The tool.
    .PARAMETER Plan
        Get-DFSetupGitRole's result.
    .PARAMETER Other
        Tools that had the role.
    .OUTPUTS
        None. Throws when the machine record can't be changed.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Invoke-DFToolSetupPlan stops before this with -WhatIf.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Name, [Parameter(Mandatory)][pscustomobject]$Plan, [AllowEmptyCollection()][string[]]$Other = @())
    Update-DFMachineRecord {
        param([hashtable]$Tools)
        foreach ($tool in @($Name) + $Other) {
            $entry = Get-DFMachineRecordEntry -Tools $Tools -Name $tool
            $kept = @($entry['artifacts'] | Where-Object { $_ -and $_['type'] -eq 'gitConfig' -and ($tool -ne $Name ? $_['role'] -notin $Plan.Roles.Keys : ($_['name'] -notin $Plan.Changes.Name -or -not $_['role'])) })
            $new = @(if ($tool -eq $Name) { $Plan.Changes | ForEach-Object { $_.Artifact } | Where-Object { $_ } })
            Set-DFMachineRecordArtifact -Entry $entry -Group Git -Artifact ($kept + $new)
            foreach ($role in $Plan.Roles.Keys) {
                if ($tool -eq $Name -and $null -ne $Plan.Roles[$role]) {
                    if (-not $entry['gitRoles']) { $entry['gitRoles'] = [ordered]@{} }
                    $entry['gitRoles'][$role] = [ordered]@{ key = $Plan.Roles[$role] }
                } elseif ($entry['gitRoles']) { $entry['gitRoles'].Remove($role) }
            }
            if ($entry['gitRoles'] -and -not $entry['gitRoles'].Count) { $entry.Remove('gitRoles') }
        }
    }
}

function Undo-DFGitRole {
    <#
    .SYNOPSIS
        Puts your git settings back for a tool that is removed, or that your config no longer chooses.
    .PARAMETER Tool
        The tool record.
    .OUTPUTS
        None. Warns when that fails: the tool is gone by then.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Its callers stop before this with -WhatIf.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool)
    $entry = Get-DFSetupEntry -Name $Tool.name
    if (-not $entry['gitRoles']) { return }
    try {
        $plan = Get-DFSetupGitRole -Tool $Tool -Entry $entry -Release
        if ($plan.Problem) { throw $plan.Problem }
        Write-DFGitRoleChange -Change $plan.Changes
        Set-DFGitRoleRecord -Name $Tool.name -Plan $plan
        foreach ($step in $plan.Steps) { Write-Host "DotForge: $($step.Text)" }
    } catch { Write-Warning "DotForge: couldn't put your git settings back ($($_.Exception.Message)). Git may still use $($Tool.name) to sign commits." }
}
