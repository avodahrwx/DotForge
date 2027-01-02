#Requires -Version 7.2

# Reset-DFTool's body: which tools are released, and what that means for each. It never installs or uninstalls anything.
# See docs/superpowers/specs/2027-01-01-release-tools-design.md.

function Invoke-DFReleaseCommand {
    <#
    .SYNOPSIS
        Releases tools: DotForge stops managing them, and the software stays. Leaves this shell as it was.
    .PARAMETER Name
        Tools and +groups.
    .PARAMETER PassThru
        Reset-DFTool's.
    .PARAMETER SkipConfirm
        -Confirm:$false was passed.
    .PARAMETER ToolsPath
        Tools folder, when not the module's.
    .OUTPUTS
        None, or with PassThru one result row per tool.
    #>
    [CmdletBinding()]
    param([AllowEmptyCollection()][string[]]$Name = @(), [switch]$PassThru, [switch]$SkipConfirm, [string]$ToolsPath)
    $given = @{ Name = $Name; PassThru = $PassThru; SkipConfirm = $SkipConfirm; ToolsPath = $ToolsPath }
    # -Confirm asks the one question about the plan. Left on, it would ask again for every file DotForge writes.
    $ConfirmPreference = 'None'
    $release = { Invoke-DFShellAsItWas { Invoke-DFLocalOnly { Invoke-DFRelease @given } } }
    # A preview only looks: even reading the record can take an older one over.
    if ($WhatIfPreference) { Invoke-DFWithRecordAsIs -Do $release } else { & $release }
}

function Invoke-DFRelease {
    <#
    .SYNOPSIS
        The steps of Invoke-DFReleaseCommand: check, plan, show, ask, carry out, report.
    .PARAMETER Name
        See Invoke-DFReleaseCommand.
    .PARAMETER PassThru
        See Invoke-DFReleaseCommand.
    .PARAMETER SkipConfirm
        See Invoke-DFReleaseCommand.
    .PARAMETER ToolsPath
        See Invoke-DFReleaseCommand.
    .OUTPUTS
        See Invoke-DFReleaseCommand.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param([AllowEmptyCollection()][string[]]$Name = @(), [switch]$PassThru, [switch]$SkipConfirm, [string]$ToolsPath)
    Start-DFSetupRun
    # Also after Ctrl+C: until the run has ended, every other window takes this one for still busy with the tool.
    try { Invoke-DFReleaseStep @PSBoundParameters } finally { Stop-DFSetupRun }
}

function Invoke-DFReleaseStep {
    <#
    .SYNOPSIS
        Invoke-DFRelease's work, inside a setup run.
    .PARAMETER Name
        See Invoke-DFReleaseCommand.
    .PARAMETER PassThru
        See Invoke-DFReleaseCommand.
    .PARAMETER SkipConfirm
        See Invoke-DFReleaseCommand.
    .PARAMETER ToolsPath
        See Invoke-DFReleaseCommand.
    .OUTPUTS
        See Invoke-DFReleaseCommand.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'Console text of Reset-DFTool.')]
    [CmdletBinding()]
    [OutputType([object[]])]
    param([AllowEmptyCollection()][string[]]$Name = @(), [switch]$PassThru, [switch]$SkipConfirm, [string]$ToolsPath)
    $pathArgs = if ($ToolsPath) { @{ ToolsPath = $ToolsPath } } else { @{} }
    if ($null -eq (Get-DFMachineRecordState).Tools) {
        Write-Error "DotForge: $(Get-DFMachineRecordError). Nothing was released, because it couldn't be recorded. Fix that file, then try again."
        return
    }
    $db = Import-DFToolDb @pathArgs
    Restore-DFInterruptedSetup -ToolDb $db -KeepInstalled @pathArgs
    $release = New-DFRelease -Name $Name -ToolDb $db @pathArgs
    if (-not $release.Items) { Write-Host "DotForge: there's nothing to release."; return }
    Write-DFReleasePlan -Release $release
    if ($WhatIfPreference -or -not $release.Order) { if ($PassThru) { Get-DFReleaseLeftAlone -Release $release }; return }
    if (-not $SkipConfirm -and -not (Confirm-DFRelease -Name $release.Order)) { return }
    $results = @(Invoke-DFReleaseRun -Release $release @pathArgs)
    $outcome = New-DFReleaseOutcome -Release $release -Result $results
    if (Test-DFReleaseInstruction -Release $outcome) { $outcome.Page = Save-DFReleasePage -Outcome $outcome }
    Write-DFReleaseResult -Outcome $outcome -Result $results
    if ($PassThru) { Get-DFReleaseRow -Release $release -Result $results }
}

function Confirm-DFRelease {
    <#
    .SYNOPSIS
        Asks the one question of a release. Enter releases nothing.
    .PARAMETER Name
        The tools that would be released.
    .OUTPUTS
        System.Boolean. Writes an error when nobody can answer.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'Console text of Reset-DFTool.')]
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][string[]]$Name)
    if (-not (Test-DFInteractiveHost)) {
        Write-Error 'DotForge: nothing was released, because nobody can answer the question here. In a script, -Confirm:$false says yes to the plan.'
        return $false
    }
    Write-Host ''
    $what = if ($Name.Count -gt 8) { "these $($Name.Count) tools" } else { Join-DFNameList -Name @($Name | Sort-Object) }
    if ((Read-DFInstallChoice -Prompt "Release ${what}?" -Options 'y', 'n' -Default 'n') -eq 'y') { return $true }
    Write-Host 'Nothing was released.'
    $false
}

function Get-DFReleaseEntry {
    <#
    .SYNOPSIS
        A tool's entry as a release goes by it: when an earlier run was cut off and can be put back, the one from before that run.
    .PARAMETER Name
        The tool.
    .OUTPUTS
        System.Collections.IDictionary.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Name)
    $entry = Get-DFSetupEntry -Name $Name
    $undo = $entry['undo']
    if ($undo -and -not (Get-DFReleaseObstacle -Name $Name) -and (Test-DFManagedEntry -Entry $undo['before'])) { return $undo['before'] }
    $entry
}

function Get-DFReleaseObstacle {
    <#
    .SYNOPSIS
        Why a tool can't be released now, whatever DotForge notes about it: another window is working on it, or installing it was cut off.
    .PARAMETER Name
        The tool.
    .OUTPUTS
        System.String; empty when nothing is in the way.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Name)
    $undo = (Get-DFSetupEntry -Name $Name)['undo']
    if (-not $undo) { return '' }
    if (Test-DFSetupBusy -Undo $undo) { return "another window is $(if ($undo['release']) { 'releasing it' } else { 'setting it up' }) now. Try again when that's done" }
    # Putting it back was tried again just now.
    if ($undo['left'] -and -not $WhatIfPreference) { return Get-DFSetupUndoProblem -Entry (Get-DFSetupEntry -Name $Name) }
    if ($undo['installed']?['done']) { return "installing it was cut off earlier, and putting that back can uninstall it. First run $(Get-DFNextCommand -For Missing -Name $Name)" }
    ''
}

function Get-DFReleaseRequest {
    <#
    .SYNOPSIS
        The names in a request, each once and as DotForge writes it. Says which ones it doesn't know.
    .PARAMETER Name
        Tools and +groups.
    .PARAMETER Managed
        What +managed stands for.
    .PARAMETER ToolDb
        Every tool record.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([AllowEmptyCollection()][string[]]$Name = @(), [AllowEmptyCollection()][string[]]$Managed = @(), [Parameter(Mandatory)][hashtable]$ToolDb)
    # A newer DotForge may have set up a tool that this one has no record of.
    $later = @($Managed | Where-Object { -not $ToolDb.ContainsKey($_) })
    $known = @($ToolDb.Keys) + $later
    $strange = @($Name | Where-Object { -not $_.StartsWith('+') -and $_ -notin $known } | Sort-Object -Unique)
    if ($strange) {
        $like = if ($strange.Count -eq 1) { Get-DFFieldSuggestion -Name $strange[0] -Known ([string[]]$known) }
        Write-Warning "DotForge doesn't know $($strange -join ', '). $(if ($like) { "Did you mean '$like'?" } else { 'Get-DFToolStatus -Managed lists the tools it manages.' })"
    }
    $groups = Get-DFRecordGroup
    $groups['managed'] = [pscustomobject]@{ Description = ''; Tools = [string[]]$Managed }
    Resolve-DFRequestedTools -Tools @($Name | Where-Object { $_ -notin $strange }) -GroupDb (Get-DFGroupDb) -RecordGroup $groups -KnownTools $known -Source 'Reset-DFTool' | ForEach-Object { $_.Name }
}

function New-DFNeedLookup {
    <#
    .SYNOPSIS
        What tells which managed tools need another one, worked out once: directly, through other tools, and what their installation needs.
    .PARAMETER Managed
        Every managed tool.
    .PARAMETER ToolDb
        Every tool record.
    .OUTPUTS
        pscustomobject: ToolDb; Here (the managed tools that are on this PC: one that's gone needs nothing); Needs (tool -> every tool it can't do without); Roles (the roles that some of them require).
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Builds an object.')]
    [CmdletBinding()]
    param([AllowEmptyCollection()][string[]]$Managed = @(), [Parameter(Mandatory)][hashtable]$ToolDb)
    $here = @(Get-DFToolOnPC -ToolDb $ToolDb | Where-Object { $_ -in $Managed })
    $needs = @{}
    foreach ($name in $here) { $needs[$name] = [string[]]@(Get-DFToolWithNeed -Name $name -ToolDb $ToolDb | Where-Object { $_ -ne $name }) }
    $roles = @($here | ForEach-Object { $ToolDb[$_].requires } | ForEach-Object { ConvertFrom-DFToolReference -Reference $_ } | Where-Object Kind -eq 'Role' | ForEach-Object { $_.Name } | Select-Object -Unique)
    [pscustomobject]@{ ToolDb = $ToolDb; Here = [string[]]$here; Needs = $needs; Roles = [string[]]$roles }
}

function Get-DFNeededBy {
    <#
    .SYNOPSIS
        The tools among some that can't do without a tool.
    .PARAMETER Name
        The tool.
    .PARAMETER Among
        The tools to look at.
    .PARAMETER Lookup
        New-DFNeedLookup's result.
    .OUTPUTS
        System.String[], sorted.
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param([Parameter(Mandatory)][string]$Name, [AllowEmptyCollection()][string[]]$Among = @(), [Parameter(Mandatory)][pscustomobject]$Lookup)
    $others = @($Among | Where-Object { $_ -ne $Name -and $_ -in $Lookup.Here })
    $direct = @($others | Where-Object { $Name -in $Lookup.Needs[$_] })
    # Also one that requires a role which only this tool fills. Few tools have such a role, and looking it up is slow.
    $shared = @($Lookup.ToolDb[$Name].roles.PSObject.Properties | Where-Object { $_.Name -in $Lookup.Roles })
    [string[]]@($direct + @(if ($shared) { Get-DFToolDependent -Name $Name -ToolDb $Lookup.ToolDb -Active @($others + $Name) }) | Sort-Object -Unique)
}

function Select-DFReleaseName {
    <#
    .SYNOPSIS
        Which of the named tools are released: not one that a tool needs which stays managed. That one stays then too, with what it needs.
    .PARAMETER Name
        The managed tools that were named.
    .PARAMETER Managed
        Every managed tool.
    .PARAMETER Lookup
        New-DFNeedLookup's result.
    .OUTPUTS
        pscustomobject: Order (the ones to release, each after those that need it); Needed (the others -> the managed tools that need them).
    #>
    [CmdletBinding()]
    param([AllowEmptyCollection()][string[]]$Name = @(), [AllowEmptyCollection()][string[]]$Managed = @(), [Parameter(Mandatory)][pscustomobject]$Lookup)
    $go = [System.Collections.Generic.List[string]]::new([string[]]$Name)
    do {
        $before = $go.Count
        foreach ($tool in @($go)) { if (@(Get-DFNeededBy -Name $tool -Among @($Managed | Where-Object { $_ -notin $go }) -Lookup $Lookup)) { $null = $go.Remove($tool) } }
    } while ($go.Count -ne $before)
    $needed = [ordered]@{}
    $stay = @($Managed | Where-Object { $_ -notin $go })
    foreach ($tool in $Name | Where-Object { $_ -notin $go }) { $needed[$tool] = [string[]]@(Get-DFNeededBy -Name $tool -Among $stay -Lookup $Lookup) }

    $by = @{}
    foreach ($tool in $go) { $by[$tool] = @(Get-DFNeededBy -Name $tool -Among $go -Lookup $Lookup) }
    $order = [System.Collections.Generic.List[string]]::new()
    $seen = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $visit = { param($Tool) if ($seen.Add($Tool)) { foreach ($other in $by[$Tool]) { & $visit $other }; $order.Add($Tool) } }
    foreach ($tool in $go) { & $visit $tool }
    [pscustomobject]@{ Order = $order.ToArray(); Needed = $needed }
}

function New-DFRelease {
    <#
    .SYNOPSIS
        What a release does: which tools, what is undone for each, what stays, and what they need afterwards. Changes nothing.
    .PARAMETER Name
        Tools and +groups.
    .PARAMETER ToolDb
        Every tool record.
    .PARAMETER ToolsPath
        Tools folder, when not the module's.
    .OUTPUTS
        pscustomobject: Items (one per named tool, in the order they were named; see New-DFReleaseItem); Order (the tools that are released, each after those that need it); Staying (the tools that stay managed); Lookup (New-DFNeedLookup's result);
        ToolDb; Leaving (New-DFAccessItem's results for your other programs, when nothing stays managed); Asked (New-DFReleaseAsked's result); Loads (the released tools that new shells load now); Page (where the instructions are saved; empty when there are none).
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Makes an object, changes nothing.')]
    [CmdletBinding()]
    param([AllowEmptyCollection()][string[]]$Name = @(), [Parameter(Mandatory)][hashtable]$ToolDb, [string]$ToolsPath)
    $pathArgs = if ($ToolsPath) { @{ ToolsPath = $ToolsPath } } else { @{} }
    $managed = @((Get-DFMachineRecordState).Tools.Keys | Where-Object { (Test-DFManagedEntry -Entry (Get-DFReleaseEntry -Name $_)) -or (Get-DFReleaseObstacle -Name $_) } | Sort-Object)
    $names = @(Get-DFReleaseRequest -Name $Name -Managed $managed -ToolDb $ToolDb)
    $next = Get-DFNextShell @pathArgs
    $free = @($names | Where-Object { $_ -in $managed -and $ToolDb.ContainsKey($_) -and -not (Get-DFReleaseObstacle -Name $_) })
    $lookup = New-DFNeedLookup -Managed $managed -ToolDb $ToolDb
    $choice = Select-DFReleaseName -Name $free -Managed $managed -Lookup $lookup
    $staying = @($managed | Where-Object { $_ -notin $choice.Order })

    $view = New-DFAccessView -ToolDb $ToolDb -Running:([bool]$staying)
    $need = Get-DFStayingNeed -Name $staying -ToolDb $ToolDb @pathArgs
    $shell = Get-DFReleaseShell -Name $choice.Order -Next $next -ToolDb $ToolDb -View $view @pathArgs
    $here = @{}
    foreach ($presence in Get-DFToolInventory -Tool @($choice.Order | ForEach-Object { $ToolDb[$_] }) -ToolDb $ToolDb) { $here[$presence.Name] = $presence.Installed }
    $items = @(foreach ($tool in $names) {
        if ($tool -notin $managed) { New-DFReleaseItem -Tool $tool -Kind NotManaged -Text (Get-DFNotManagedText -Name $tool -Reason $next.Tools[$tool] -ToolDb $ToolDb); continue }
        $obstacle = Get-DFReleaseObstacle -Name $tool
        if ($obstacle) { New-DFReleaseItem -Tool $tool -Kind Failed -Text "stays as it is: $obstacle"; continue }
        if (-not $ToolDb.ContainsKey($tool)) { New-DFReleaseItem -Tool $tool -Kind Failed -Text "stays managed: this version of DotForge doesn't know it, so it can't tell what was set up"; continue }
        if ($choice.Needed.Contains($tool)) { New-DFReleaseItem -Tool $tool -Kind Needed -Text (Format-DFReleaseNeeded -Name $tool -By $choice.Needed[$tool]); continue }
        $entry = Get-DFReleaseEntry -Name $tool
        $changes = @(Get-DFReleaseChange -Tool $ToolDb[$tool] -Entry $entry -Need $need @pathArgs)
        $access = @(Get-DFReleaseAccess -Tool $ToolDb[$tool] -Entry $entry -Change $changes -ToolDb $ToolDb -View $view) + @($shell.Starts | Where-Object Tool -eq $tool)
        New-DFReleaseItem -Tool $tool -Kind Release -Entry $entry -Change $changes -Access $access -Gone:($here[$tool] -eq $false) -First "$((Get-DFSetupEntry -Name $tool)['undo'] | Where-Object { $_ } | ForEach-Object { Get-DFUndoWord -Undo $_ })"
    })
    $release = [pscustomobject]@{
        Items = $items; Order = [string[]]$choice.Order; Staying = [string[]]$staying; Lookup = $lookup; ToolDb = $ToolDb
        Leaving = [object[]]@(if ($choice.Order -and -not $staying) { Get-DFLeavingAccess -View $view })
        Asked = New-DFReleaseAsked -Name $choice.Order -Staying $staying -Next $next -ToolDb $ToolDb; Loads = $shell.Loads; Page = ''
    }
    if (Test-DFReleaseInstruction -Release $release) { $release.Page = Get-DFReleasePagePath }
    $release
}

function New-DFReleaseItem {
    <#
    .SYNOPSIS
        One tool in a release.
    .PARAMETER Tool
        Its name.
    .PARAMETER Kind
        Release, NotManaged, Needed (a tool that stays managed needs it) or Failed (something else is in the way).
    .PARAMETER Text
        Why it isn't released.
    .PARAMETER Entry
        Its machine record entry, as the release goes by it.
    .PARAMETER Change
        Get-DFReleaseChange's results.
    .PARAMETER Access
        Get-DFReleaseAccess's results.
    .PARAMETER Gone
        Its program isn't on this PC anymore.
    .PARAMETER First
        What was cut off earlier and is put back first: setup or release.
    .OUTPUTS
        pscustomobject: Tool; Kind; Text; Entry; Changes; Access (nothing when the program is gone); Files (your settings and data that stay, as paths); Gone; First.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Builds an object.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Tool, [Parameter(Mandatory)][ValidateSet('Release', 'NotManaged', 'Needed', 'Failed')][string]$Kind, [string]$Text,
        [System.Collections.IDictionary]$Entry, [AllowEmptyCollection()][object[]]$Change = @(), [AllowEmptyCollection()][object[]]$Access = @(), [switch]$Gone, [string]$First
    )
    $places = @($Access | Where-Object { $_.Path -and $_.Kind -notin 'folder', 'loads' } | ForEach-Object { $_.Path } | Select-Object -Unique)
    $seeds = @($Change | Where-Object { $_.Kind -eq 'seed' -and $_.Say } | ForEach-Object { $_.Key } | Where-Object { -not (Test-DFPathWithin -Path $_ -Folder $places) })
    [pscustomobject]@{ Tool = $Tool; Kind = $Kind; Text = $Text; Entry = $Entry; Changes = $Change; Access = [object[]]@(if (-not $Gone) { $Access }); Files = [string[]]@($places + $seeds); Gone = [bool]$Gone; First = $First }
}

function New-DFReleaseAsked {
    <#
    .SYNOPSIS
        What your config goes on asking for after a release.
    .PARAMETER Name
        The tools that are released.
    .PARAMETER Staying
        The tools that stay managed.
    .PARAMETER Next
        Get-DFNextShell's result.
    .PARAMETER ToolDb
        Every tool record.
    .OUTPUTS
        pscustomobject: Unknown (the config has a mistake, so nobody can tell); Tools (released tool -> what in the config asks for it: Tools, or a group); Others (a tool DotForge doesn't manage, which your config asks for -> the released tools it needs); Switches (the released tools whose commands Commands in the config turned on or off).
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Builds an object.')]
    [CmdletBinding()]
    param([AllowEmptyCollection()][string[]]$Name = @(), [AllowEmptyCollection()][string[]]$Staying = @(), [Parameter(Mandatory)][pscustomobject]$Next, [Parameter(Mandatory)][hashtable]$ToolDb)
    $tools = [ordered]@{}; $others = [ordered]@{}
    foreach ($tool in $Name | Where-Object { $Next.Tools.ContainsKey($_) } | Sort-Object) {
        # +managed and +manual don't have it any longer, and another tool's need is that tool's.
        $reasons = @($Next.Tools[$tool] | Where-Object { $_ -eq 'Tools' -or ($_ -like '+*' -and -not (Test-DFRecordGroup $_)) })
        if ($reasons) { $tools[$tool] = [string[]]$reasons }
    }
    foreach ($tool in $Next.Tools.Keys | Where-Object { $_ -notin $Name -and $_ -notin $Staying -and $ToolDb.ContainsKey($_) } | Sort-Object) {
        if (Get-DFNextHold -Tool $ToolDb[$tool]) { continue }
        $needs = @(Get-DFToolWithNeed -Name $tool -ToolDb $ToolDb | Where-Object { $_ -in $Name } | Sort-Object)
        if ($needs) { $others[$tool] = [string[]]$needs }
    }
    $commands = if ($Next.Config) { $Next.Config['Commands'] }
    $switches = [string[]]@(if ($commands -is [System.Collections.IDictionary] -and $commands.Count) { $Name | Where-Object { $ToolDb[$_].commandSwitch } | Sort-Object })
    [pscustomobject]@{ Unknown = [bool]$Next.Problem; Tools = $tools; Others = $others; Switches = $switches }
}

function Get-DFReleaseRow {
    <#
    .SYNOPSIS
        Result rows for every named tool, in the order you named them.
    .PARAMETER Release
        New-DFRelease's result.
    .PARAMETER Result
        Invoke-DFReleaseRun's results.
    .OUTPUTS
        pscustomobject: Tool, Result (Released, NotManaged, Needed or Failed), Detail, Lines (what to add to your PowerShell profile for it).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Release, [AllowEmptyCollection()][object[]]$Result = @())
    $alone = @(Get-DFReleaseLeftAlone -Release $Release)
    foreach ($item in $Release.Items) {
        $done = $Result | Where-Object Tool -eq $item.Tool | Select-Object -First 1
        if (-not $done) { $alone | Where-Object Tool -eq $item.Tool; continue }
        $released = $done.Result -eq 'Released'
        [pscustomobject]@{
            Tool = $item.Tool; Result = $done.Result; Detail = $(if ($released) { @(Get-DFReleaseStay -Change $done.Changes | ForEach-Object { "$($_.What) stays: $($_.Reason)" }) -join '; ' } else { $done.Detail })
            Lines = [string[]]@(if ($released) { $item.Access | Where-Object Line | ForEach-Object { $_.Line } | Select-Object -Unique })
        }
    }
}

function Get-DFReleaseLeftAlone {
    <#
    .SYNOPSIS
        Result rows for the tools that aren't released.
    .PARAMETER Release
        New-DFRelease's result.
    .OUTPUTS
        pscustomobject: Tool, Result (NotManaged, Needed or Failed), Detail, Lines (empty).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Release)
    foreach ($item in $Release.Items | Where-Object Kind -ne 'Release') { [pscustomobject]@{ Tool = $item.Tool; Result = $item.Kind; Detail = $item.Text; Lines = [string[]]@() } }
}
