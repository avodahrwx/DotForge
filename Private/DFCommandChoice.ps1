#Requires -Version 7.2

# Commands in the config: which tool gets a name. Applied once, after every tool is loaded in DotForge's normal order, so nothing here
# runs without the setting. Design: docs/superpowers/specs/2026-12-31-command-choice-design.md.

# The tool whose own code in the profile takes names before PowerShell sees them (Get-DFCoreutilsShadowSet).
$script:DFShadowTool = 'coreutils'
# The two words Commands takes besides a tool's name.
$script:DFNativeOwner = 'powershell'
$script:DFOwnOwner = 'dotforge'

function Get-DFShadowSwitchName {
    <#
    .SYNOPSIS
        The name that turns a command on or off in Microsoft's coreutils: la exists only while ls is on.
    .PARAMETER Name
        The command.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Name)
    if ($Name -eq 'la') { 'ls' } else { $Name }
}

function Get-DFOwnAlias {
    <#
    .SYNOPSIS
        DotForge's own aliases (touch, env, la, ...) and what each runs.
    .DESCRIPTION
        Read from Public/DFAliases.ps1: once a tool has taken a name, the alias itself may be gone.
    .OUTPUTS
        System.Collections.Hashtable.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param()
    if ($script:DFOwnAliases -isnot [hashtable]) {
        $script:DFOwnAliases = @{}
        $file = Join-Path $PSScriptRoot '../Public/DFAliases.ps1'
        if ([IO.File]::Exists($file)) {
            foreach ($match in [regex]::Matches([IO.File]::ReadAllText($file), 'Set-Alias -Name (\S+) -Value ([\w-]+)')) { $script:DFOwnAliases[$match.Groups[1].Value] = $match.Groups[2].Value }
        }
    }
    $script:DFOwnAliases
}

function Get-DFPowerShellCommand {
    <#
    .SYNOPSIS
        The alias or function PowerShell itself starts with under a name (cat, mkdir), whatever has the name now.
    .PARAMETER Name
        The name.
    .OUTPUTS
        A SessionStateAliasEntry or SessionStateFunctionEntry, or nothing.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Name)
    if (-not $script:DFPowerShellStart) { $script:DFPowerShellStart = [initialsessionstate]::CreateDefault2() }
    $script:DFPowerShellStart.Commands[$Name] |
        Where-Object { $_ -is [System.Management.Automation.Runspaces.SessionStateAliasEntry] -or $_ -is [System.Management.Automation.Runspaces.SessionStateFunctionEntry] } |
        Select-Object -First 1
}

function Get-DFCommandOffer {
    <#
    .SYNOPSIS
        Every command name the session's active tools and DotForge itself can take, best first.
    .PARAMETER Tool
        Tool records to look at instead of the active ones.
    .OUTPUTS
        pscustomobject: Name; Owner (a tool, or dotforge); Kind (Alias, Typed, Picker or Own); Entry (the record's entry); Role; Rank.
    #>
    [CmdletBinding()]
    param([AllowEmptyCollection()][object[]]$Tool)
    $records = if ($PSBoundParameters.ContainsKey('Tool')) { $Tool } else { @($script:DFSessionToolDb.Values | Where-Object { $_ -and (Test-DFToolActive $_.name) }) }
    $offer = { param($Name, $Owner, $Kind, $Entry, $Role, $Rank, $Order = 0) [pscustomobject]@{ Name = $Name; Owner = $Owner; Kind = $Kind; Entry = $Entry; Role = $Role; Rank = $Rank; Order = $Order } }
    $roleDb = Get-DFRoleDb
    $found = @(
        foreach ($tool in $records) {
            foreach ($entry in @(${tool}.aliases?.PSObject.Properties)) { if ($entry) { & $offer $entry.Name $tool.name Alias $entry.Value '' 0 } }
            foreach ($entry in @(${tool}.typed?.PSObject.Properties)) { if ($entry) { & $offer $entry.Name $tool.name Typed $entry.Value '' 0 } }
            foreach ($picker in @($tool.picker)) { if ($picker -is [pscustomobject] -and $picker.alias) { & $offer $picker.alias $tool.name Picker $picker '' 0 } }
            foreach ($role in $tool.roles.PSObject.Properties) {
                $block = $role.Value
                # The role's winner first, then by priority.
                $order = if (${script:DFSessionRoleWinners}?[$role.Name]?.Winner -eq $tool.name) { [int]::MinValue } else { -[int]$block.priority }
                $behaviors = $roleDb[$role.Name]?.behaviors
                if ($behaviors -and $block.flags -and -not $block.legacy) {
                    foreach ($name in $behaviors.aliases.Keys) { & $offer $name $tool.name Alias $null $role.Name 0 $order }
                    foreach ($picker in @($behaviors.pickers)) { if ($picker.alias) { & $offer $picker.alias $tool.name Picker $null $role.Name 0 $order } }
                    continue
                }
                foreach ($entry in @(${block}.aliases?.PSObject.Properties)) { if ($entry) { & $offer $entry.Name $tool.name Alias $entry.Value $role.Name 1 $order } }
                foreach ($entry in @(${block}.typed?.PSObject.Properties)) { if ($entry) { & $offer $entry.Name $tool.name Typed $entry.Value $role.Name 1 $order } }
            }
        }
        $own = Get-DFOwnAlias
        foreach ($name in $own.Keys) { & $offer $name $script:DFOwnOwner Own $own[$name] '' 2 }
    )
    $found | Sort-Object -Property Name, Rank, Order, Owner
}

function Get-DFCommandChoiceSetting {
    <#
    .SYNOPSIS
        Commands from the config, or an empty table.
    .OUTPUTS
        System.Collections.Hashtable: name -> tool, powershell or dotforge.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param()
    $setting = Get-DFConfig Commands
    $choices = @{}
    if ($setting -is [System.Collections.IDictionary]) { foreach ($name in $setting.Keys) { $choices["$name"] = "$($setting[$name])" } }
    $choices
}

function Get-DFCommandChoiceProblem {
    <#
    .SYNOPSIS
        Why a line in Commands can't work, or nothing.
    .PARAMETER Name
        The command name.
    .PARAMETER Owner
        What Commands gives it to.
    .PARAMETER Offer
        Get-DFCommandOffer's results for that name.
    .PARAMETER Choice
        All of Commands.
    .PARAMETER Shadowed
        The names Microsoft's code takes.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$Name, [AllowEmptyString()][string]$Owner, [AllowEmptyCollection()][object[]]$Offer = @(),
        [Parameter(Mandatory)][hashtable]$Choice, [AllowEmptyCollection()][string[]]$Shadowed = @()
    )
    $other = Get-DFShadowSwitchName -Name $Name
    if ($Owner -ne $script:DFShadowTool -and $Name -in $Shadowed -and $other -ne $Name -and $Choice[$other] -eq $script:DFShadowTool) {
        return "$Name can't go to $Owner while $other is $($script:DFShadowTool)': it comes with it"
    }
    $native = (Get-DFPowerShellCommand -Name $Name) -or (Get-Command -Name $Name -CommandType Cmdlet, Application, ExternalScript -ErrorAction Ignore)
    if ($Owner -in $Offer.Owner -or ($Owner -eq $script:DFShadowTool -and $Name -in $Shadowed)) { return }
    # Without a command of its own, PowerShell would load DotForge again to find the name, and bring DotForge's back.
    if ($Owner -eq $script:DFNativeOwner -and $native) { return }
    $able = @(@($Offer.Owner) + @(if ($native) { $script:DFNativeOwner }) | Where-Object { $_ } | Select-Object -Unique)
    if (-not $able) { return "Commands names '$Name', and neither PowerShell nor any tool in Tools has that command" }
    $state = if ($script:DFSessionStatus -and $script:DFSessionStatus.Contains($Owner)) { $script:DFSessionStatus[$Owner].State }
    $why = if ($Owner -in $script:DFNativeOwner, $script:DFOwnOwner -or $state -eq 'Active') { "which doesn't have it" }
    elseif (-not $state) { "which isn't in Tools" }
    elseif ($state -eq 'Missing') { "which isn't installed" }
    else { "which isn't loaded" }
    "Commands gives '$Name' to '$Owner', $why. It could go to: $($able -join ', ')"
}

function Restore-DFPowerShellCommand {
    <#
    .SYNOPSIS
        Gives a name back to PowerShell: its own alias or function, or nothing, so that a program on PATH runs.
    .PARAMETER Name
        The name.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Name)
    if ($script:DFTypedCommands -is [hashtable]) { $script:DFTypedCommands.Remove($Name) }
    if ($script:DFToolAliasMaker -is [hashtable]) { $script:DFToolAliasMaker.Remove($Name) }
    $start = Get-DFPowerShellCommand -Name $Name
    $alias = Get-Alias -Name $Name -Scope Global -ErrorAction Ignore
    if ($start -is [System.Management.Automation.Runspaces.SessionStateAliasEntry]) {
        if (-not $alias -or $alias.Definition -ne $start.Definition) { Set-Alias -Name $Name -Value $start.Definition -Scope Global -Force }
        # An alias wins over a function, but whence -a would still list what a tool left there.
        if (Test-Path -LiteralPath "function:global:$Name") { Remove-Item -LiteralPath "function:$Name" -Force }
        return
    }
    if ($alias) { Remove-Alias -Name $Name -Scope Global -Force }
    if ($start) { Set-Item -LiteralPath "function:global:$Name" -Value ([scriptblock]::Create($start.Definition)) }
    elseif (Test-Path -LiteralPath "function:global:$Name") { Remove-Item -LiteralPath "function:$Name" -Force }
}

function Set-DFCommandOwner {
    <#
    .SYNOPSIS
        Gives a name to a tool, to DotForge or to PowerShell, whoever has it now.
    .PARAMETER Name
        The name.
    .PARAMETER Offer
        The Get-DFCommandOffer result to use; none gives the name to PowerShell.
    .OUTPUTS
        None.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Changes only this session.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Name, [AllowNull()][pscustomobject]$Offer)
    Restore-DFPowerShellCommand -Name $Name
    if (-not $Offer) { return }
    if ($Offer.Kind -eq 'Own') { Set-Alias -Name $Name -Value $Offer.Entry -Scope Global -Force; return }
    $tool = $script:DFSessionToolDb[$Offer.Owner]
    $entry = $Offer.Entry
    $role = @{}
    if (-not $entry) { $role = @{ RoleDefinition = (Get-DFRoleDb)[$Offer.Role]; Block = $tool.roles.($Offer.Role); Tool = $tool } }
    switch ($Offer.Kind) {
        'Alias' {
            if (-not $entry) { $entry = (Get-DFRoleBehaviorAlias @role).$Name }
            # Without its ifFree: you asked for it.
            Register-DFToolAliases -Tool $tool -Aliases ([pscustomobject]@{ $Name = [pscustomobject]@{ command = $entry.command; args = $entry.args } })
        }
        'Typed' {
            # Microsoft's own code runs its commands where it is loaded.
            if ($tool.commandSwitch -and @(Get-DFCoreutilsShadowSet).Count) { return }
            Add-DFTypedCommand -Tool $tool -Typed ([pscustomobject]@{ $Name = $entry })
        }
        'Picker' { Set-DFPickerFunction -Picker ($entry ?? (Get-DFRolePicker @role | Where-Object alias -eq $Name)) }
    }
}

function Invoke-DFCommandChoice {
    <#
    .SYNOPSIS
        Applies Commands from the config. A line that can't work leaves the name as it is, and warns once per session.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param()
    $script:DFCommandChosen = @{}
    if (-not (Get-DFConfig Commands)) { return }
    $choices = Get-DFCommandChoiceSetting
    $offers = @(Get-DFCommandOffer)
    $shadowed = [string[]]@(Get-DFCoreutilsShadowSet)
    foreach ($name in $choices.Keys | Sort-Object) {
        $mine = @($offers | Where-Object Name -eq $name)
        $problem = Get-DFCommandChoiceProblem -Name $name -Owner $choices[$name] -Offer $mine -Choice $choices -Shadowed $shadowed
        if ($problem) { Write-DFCommandWarning -Text $problem; continue }
        $script:DFCommandChosen[$name] = $choices[$name]
        $chosen = $mine | Where-Object Owner -eq $choices[$name] | Select-Object -First 1
        # Not in Tools, but its own code in the profile already runs it.
        if (-not $chosen -and $choices[$name] -eq $script:DFShadowTool) { continue }
        Set-DFCommandOwner -Name $name -Offer $chosen
    }
}

function Write-DFCommandWarning {
    <#
    .SYNOPSIS
        Warns about Commands, once per session for the same text.
    .PARAMETER Text
        What is wrong.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Text)
    if ($script:DFCommandWarned -isnot [System.Collections.Generic.HashSet[string]]) { $script:DFCommandWarned = [System.Collections.Generic.HashSet[string]]::new() }
    if ($script:DFCommandWarned.Add($Text)) { Write-Warning "DotForge: $Text." }
}

function Test-DFShadowReleased {
    <#
    .SYNOPSIS
        Whether you released the tool whose own code in your profile takes names. Its commands are yours to turn on and off then, and no new shell asks you to adopt it.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param()
    $entry = (Get-DFMachineRecordState).Tools?[$script:DFShadowTool]
    [bool]($entry -and (Test-DFReleasedEntry -Entry $entry))
}

function Get-DFCommandPending {
    <#
    .SYNOPSIS
        The names where Commands and Microsoft's code in your profile disagree, until Install-DFTool has turned them on or off.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()
    if (Test-DFShadowReleased) { return }
    $recorded = (Get-DFMachineRecordState).Tools?[$script:DFShadowTool]?['commands']
    $chosen = $script:DFCommandChosen
    if ((-not $chosen -or -not $chosen.Count) -and -not $recorded) { return }
    # Just done in this shell, which still has the old code: a new one is right.
    if ($script:DFCommandSwitched -or $script:DFShadowTool -in @(Get-DFConfig SkipSetup)) { return }
    $shadowed = @(Get-DFCoreutilsShadowSet)
    if ($shadowed) {
        foreach ($name in @(if ($chosen) { $chosen.Keys })) {
            $taken = $name -in $shadowed
            if ($chosen[$name] -ne $script:DFShadowTool) { if ($taken) { $name } }
            elseif (-not $taken -and $recorded -and $recorded.Contains($name)) { $name }
        }
    }
    # Deleted from Commands: it goes back to what it was.
    foreach ($name in @(if ($recorded) { $recorded.Keys })) { if (-not $chosen -or -not @($chosen.Keys | Where-Object { (Get-DFShadowSwitchName -Name $_) -eq $name })) { $name } }
}

function Write-DFCommandNotice {
    <#
    .SYNOPSIS
        Warns, at the end of a load, that a name in Commands waits for Install-DFTool.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param()
    $names = @(Get-DFCommandPending | Sort-Object -Unique)
    if ($names) { Write-DFCommandWarning -Text "Commands in your config and $($script:DFShadowTool)' code in your profile disagree about $($names -join ', '). Run $(Get-DFNextCommand -For NotSetUp -Name $script:DFShadowTool) to settle it (needs administrator rights)" }
}
