#Requires -Version 7.2

# The CommandSwitch step: a tool whose own code in your profile takes command names (Microsoft's coreutils) gets them turned on or off as
# Commands in your config says. Its program does that, with administrator rights. A name goes back to what it was when its line is deleted.

function Get-DFCommandSwitchState {
    <#
    .SYNOPSIS
        Which commands a tool has on and off, as its own program says. Reads only.
    .PARAMETER Tool
        A tool record with commandSwitch.
    .OUTPUTS
        System.Collections.Hashtable: name -> whether it is on. Nothing when the program isn't there.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool)
    $program = Get-Command -Name $Tool.executable -CommandType Application -ErrorAction Ignore | Select-Object -First 1
    if (-not $program) { return }
    $PSNativeCommandUseErrorActionPreference = $false
    $arguments = $Tool.commandSwitch.status
    $state = @{}
    foreach ($line in @(& $program.Source @arguments 2>$null)) { if ("$line" -match '^\s*(\S+)\s+(enabled|disabled)\s*$') { $state[$Matches[1]] = $Matches[2] -eq 'enabled' } }
    if ($state.Count) { $state }
}

function Get-DFSetupCommandChoice {
    <#
    .SYNOPSIS
        The lines in Commands that can work on this PC: a name goes only to an installed tool that has it.
    .PARAMETER Tool
        The tool being set up.
    .OUTPUTS
        System.Collections.Hashtable: name -> owner.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param([Parameter(Mandatory)][pscustomobject]$Tool)
    $choices = Get-DFCommandChoiceSetting
    $working = @{}
    if (-not $choices.Count) { return $working }
    $toolDb = Import-DFToolDb
    $names = @(Resolve-DFRequestedTools -Tools @(Get-DFConfig Tools) -GroupDb (Get-DFGroupDb) -KnownTools @($toolDb.Keys) 3>$null | Where-Object { -not $_.Excluded } | ForEach-Object Name)
    $installed = @($names | Where-Object { $_ -in $choices.Values -and $_ -ne $Tool.name -and $toolDb.ContainsKey($_) } | Select-Object -Unique | ForEach-Object { $toolDb[$_] } |
        Where-Object { Test-DFToolAvailable -Executable $_.executable -Type $_.type })
    $offers = @(Get-DFCommandOffer -Tool (@($Tool) + $installed))
    foreach ($name in $choices.Keys) {
        if (-not (Get-DFCommandChoiceProblem -Name $name -Owner $choices[$name] -Offer @($offers | Where-Object Name -eq $name) -Choice $choices)) { $working[$name] = $choices[$name] }
    }
    $working
}

function Get-DFSetupCommandSwitch {
    <#
    .SYNOPSIS
        Which of a tool's commands still have to be turned on or off. Changes nothing.
    .DESCRIPTION
        Only where the tool's code is in your profile: without it, DotForge
        hands out the names itself and needs no administrator rights.
    .PARAMETER Tool
        A normalized tool record.
    .PARAMETER Entry
        Its machine record entry; empty when it has none.
    .PARAMETER Repair
        Plan nothing: this is not what an update breaks.
    .OUTPUTS
        pscustomobject: Steps (CommandSwitch); On and Off (names to turn on and off); Record (name -> on or off, as it was before DotForge); Unrecorded.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [Parameter(Mandatory)][System.Collections.IDictionary]$Entry, [switch]$Repair)
    $result = [pscustomobject]@{ Steps = [object[]]@(); On = [string[]]@(); Off = [string[]]@(); Record = [ordered]@{}; Unrecorded = $false }
    # A record of your own never decides what runs as administrator.
    if (-not $Tool.commandSwitch -or $Tool.source -ne 'builtin' -or $Repair -or $Tool.name -in @(Get-DFConfig SkipSetup)) { return $result }
    $recorded = $Entry['commands'] ?? @{}
    $choices = Get-DFSetupCommandChoice -Tool $Tool
    if (-not $choices.Count -and -not $recorded.Count) { return $result }
    $state = Get-DFCommandSwitchState -Tool $Tool
    if (-not $state -or (-not @(Get-DFCoreutilsShadowSet).Count -and -not $recorded.Count)) { return $result }

    $want = @{}
    foreach ($name in $choices.Keys) {
        $switch = Get-DFShadowSwitchName -Name $name
        if (-not $state.ContainsKey($switch)) { continue }
        if ($choices[$name] -eq $Tool.name) { if ($switch -eq $name) { $want[$switch] = $true } }
        elseif ($choices[$switch] -ne $Tool.name) { $want[$switch] = $false }
    }
    foreach ($name in $want.Keys | Sort-Object) {
        $was = $recorded[$name] ?? $(if ($state[$name]) { 'on' } else { 'off' })
        if ($recorded[$name] -or $state[$name] -ne $want[$name]) { $result.Record[$name] = $was }
    }
    # Deleted from Commands: back to what it was.
    foreach ($name in @($recorded.Keys)) { if (-not $want.ContainsKey($name) -and $state.ContainsKey($name)) { $want[$name] = $recorded[$name] -eq 'on' } }
    $result.On = [string[]]@($want.Keys | Where-Object { $want[$_] -and -not $state[$_] } | Sort-Object)
    $result.Off = [string[]]@($want.Keys | Where-Object { -not $want[$_] -and $state[$_] } | Sort-Object)
    $result.Unrecorded = (@($recorded.Keys | Sort-Object) -join ' ') -ne (@($result.Record.Keys) -join ' ')
    if ($result.On -or $result.Off) {
        $what = @(if ($result.Off) { "off: $($result.Off -join ', ')" }; if ($result.On) { "on: $($result.On -join ', ')" }) -join '; '
        $result.Steps = [object[]]@(New-DFSetupStep -Action CommandSwitch -Path (@($result.Off + $result.On) -join ', ') -Text "turns commands of $($Tool.name) $what, for every user of this PC, as Commands in your config says (needs administrator rights; new shells have it)")
    }
    $result
}

function Get-DFAdminProgram {
    <#
    .SYNOPSIS
        The path of a program that may run as administrator: only one in Program Files, where changing it needs those rights too.
    .DESCRIPTION
        PATH has folders that any program of yours can write to. A file
        there with this name must never get administrator rights.
    .PARAMETER Executable
        The program's file name.
    .OUTPUTS
        System.String. Throws when there is none, or it is elsewhere.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Executable)
    $program = Get-Command -Name $Executable -CommandType Application -ErrorAction Ignore | Select-Object -First 1
    if (-not $program) { throw "$Executable wasn't found" }
    $path = [IO.Path]::GetFullPath($program.Source)
    # From Windows, not from a variable that a program could have changed.
    $safe = [Environment]::GetFolderPath('ProgramFiles') + [IO.Path]::DirectorySeparatorChar
    if (-not $path.StartsWith($safe, [StringComparison]::OrdinalIgnoreCase)) { throw "$path isn't in Program Files, so DotForge doesn't run it as administrator" }
    $path
}

function Set-DFCommandSwitch {
    <#
    .SYNOPSIS
        Turns commands of a tool on and off with its own program, as administrator.
    .PARAMETER Tool
        The tool record.
    .PARAMETER On
        Names to turn on.
    .PARAMETER Off
        Names to turn off.
    .OUTPUTS
        None. Throws when the program fails, or a name didn't change.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Invoke-DFToolSetupPlan stops before this with -WhatIf.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [AllowEmptyCollection()][string[]]$On = @(), [AllowEmptyCollection()][string[]]$Off = @())
    if ($Tool.source -ne 'builtin') { throw "the record of $($Tool.name) isn't DotForge's own, so DotForge runs nothing from it as administrator" }
    $program = Get-DFAdminProgram -Executable $Tool.executable
    # Names can come from the machine record, a file any program of yours can change: only what the program itself lists goes on.
    $known = Get-DFCommandSwitchState -Tool $Tool
    $unknown = @(@($On) + @($Off) | Where-Object { $_ -and (-not $known -or -not $known.ContainsKey($_) -or $_ -notmatch '^[\w\[][\w\[-]*$') })
    if ($unknown) { throw "$($Tool.name) has no command $($unknown -join ', ')" }
    $elevation = Get-DFElevationMethod -ToolDb (Import-DFToolDb)
    foreach ($part in @{ Names = $Off; Argv = $Tool.commandSwitch.off }, @{ Names = $On; Argv = $Tool.commandSwitch.on }) {
        if (-not $part.Names) { continue }
        $run = Invoke-DFManagerCommand -Operation install -Manager $Tool -Argv (@($program) + $part.Argv + $part.Names) -Elevation $(if ($elevation.Method -ne 'Direct') { $elevation })
        if ($run.ExitCode -ne 0) { throw "$($Tool.executable) $($part.Argv) failed for $($part.Names -join ', ') (exit code $($run.ExitCode))" }
    }
    $state = Get-DFCommandSwitchState -Tool $Tool
    $wrong = @($On | Where-Object { -not $state[$_] }) + @($Off | Where-Object { $state[$_] })
    if ($wrong) { throw "$($Tool.name) didn't change $($wrong -join ', ')" }
}

function Invoke-DFSetupCommandSwitch {
    <#
    .SYNOPSIS
        Makes a plan's CommandSwitch step and records what each command was before.
    .DESCRIPTION
        Looks again first: the program may have been installed since.
    .PARAMETER Tool
        The tool record.
    .PARAMETER Run
        Invoke-DFToolSetupPlan's result; gets Step.
    .PARAMETER KeepReady
        See Start-DFSetupStep.
    .OUTPUTS
        None. Throws when it fails.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [Parameter(Mandatory)][pscustomobject]$Run, [switch]$KeepReady)
    $now = Get-DFSetupCommandSwitch -Tool $Tool -Entry (Get-DFSetupEntry -Name $Tool.name)
    if (-not $now.Steps -and -not $now.Unrecorded) { return }
    if ($now.Steps) {
        Start-DFSetupStep -Step $now.Steps[0] -Run $Run -KeepReady:$KeepReady -Undo @([ordered]@{ kind = 'commandSwitch'; path = $Tool.name; on = $now.Off; off = $now.On })
        Set-DFCommandSwitch -Tool $Tool -On $now.On -Off $now.Off
        $script:DFCommandSwitched = $true
    }
    Update-DFMachineRecord {
        param([hashtable]$Tools)
        $entry = Get-DFMachineRecordEntry -Tools $Tools -Name $Tool.name
        if ($now.Record.Count) { $entry['commands'] = $now.Record } else { $entry.Remove('commands') }
    }
}

function Undo-DFCommandSwitch {
    <#
    .SYNOPSIS
        Undoes a CommandSwitch step, as far as it was made.
    .PARAMETER Step
        Its undo step: path (the tool), on and off (names).
    .OUTPUTS
        None. Throws when a command can't be put back.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Step)
    $tool = (Import-DFToolDb -Name $Step['path'])[$Step['path']]
    $state = if ($tool) { Get-DFCommandSwitchState -Tool $tool }
    if (-not $state) { return }   # uninstalled, and its list with it
    $on = @($Step['on'] | Where-Object { $_ -and $state.ContainsKey($_) -and -not $state[$_] })
    $off = @($Step['off'] | Where-Object { $_ -and $state[$_] })
    if ($on -or $off) { Set-DFCommandSwitch -Tool $tool -On $on -Off $off }
}
