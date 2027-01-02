#Requires -Version 7.2

# Uninstalling, from the names to the result: which tools and in which order, a plan for each, and carrying out exactly those plans. Remove-DFTool and
# Sync-DFTool -Prune share it. What was agreed to is looked at once more right before each uninstall; anything else than that stops the tool.

function Get-DFUninstallOrder {
    <#
    .SYNOPSIS
        The tools to uninstall, each after the ones that need it, and why others aren't.
    .PARAMETER Name
        The tools someone named.
    .PARAMETER ToolDb
        Every tool record.
    .PARAMETER Cache
        The package managers' lists of one moment.
    .PARAMETER Force
        Also a tool that others need, and a manager that still has packages.
    .PARAMETER IncludeDependents
        Also the tools that need these.
    .PARAMETER ToolsPath
        Tools folder, when not the module's.
    .OUTPUTS
        pscustomobject: Order (names); Along (tool -> the other tools in its package); Absent (named, but only the other tool of its package is here); Result (rows for the ones that are refused).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string[]]$Name, [Parameter(Mandatory)][hashtable]$ToolDb, [Parameter(Mandatory)][hashtable]$Cache, [switch]$Force, [switch]$IncludeDependents, [string]$ToolsPath)
    $pathArgs = if ($ToolsPath) { @{ ToolsPath = $ToolsPath } } else { @{} }
    # Loaded or not: a program on this PC may need the one that goes. So may one they name, also when DotForge never set it up.
    $here = @(@(Get-DFSessionTool -State Active) + @(Get-DFToolOnPC -ToolDb $ToolDb) + @($Name | Where-Object { $ToolDb[$_] }) | Select-Object -Unique)
    $order = [System.Collections.Generic.List[string]]::new()
    $absent = [System.Collections.Generic.List[string]]::new()
    $along = @{}
    $rows = @(foreach ($toolName in $Name) {
        if (-not $ToolDb[$toolName]) { Write-Warning "DotForge: unknown tool '$toolName'."; continue }
        $null = Enable-DFToolNeed -Tool $ToolDb[$toolName] @pathArgs
        # Dependents named in this call are removed with it, first.
        $dependents = @(Get-DFToolDependent -Name $toolName -ToolDb $ToolDb -Active $here -Transitive)
        $chain = @(if ($IncludeDependents) { $dependents } else { $dependents | Where-Object { $_ -in $Name } }) + $toolName
        foreach ($member in $chain) { $null = Enable-DFToolNeed -Tool $ToolDb[$member] @pathArgs }
        $refusal = Get-DFUninstallRefusal -Name $toolName -Chain $chain -Named $Name -Dependent $dependents -ToolDb $ToolDb -Cache $Cache -Force:$Force @pathArgs
        foreach ($member in $refusal.Along.Keys) { $along[$member] = $refusal.Along[$member] }
        $absent.AddRange([string[]]$refusal.Absent)
        if ($refusal.Why) { [pscustomobject]@{ Tool = $toolName; Result = 'Refused'; Detail = $refusal.Why }; continue }
        foreach ($member in $chain) { if (-not $order.Contains($member)) { $order.Add($member) } }
    })
    [pscustomobject]@{ Order = $order.ToArray(); Along = $along; Absent = $absent.ToArray(); Result = $rows }
}

function Get-DFUninstallRefusal {
    <#
    .SYNOPSIS
        Why a tool isn't uninstalled, whatever its package is: this session runs in it or in one that would go along, others need it, it still has packages, or you use the other tool in its package.
    .PARAMETER Name
        The tool someone named.
    .PARAMETER Chain
        It, and the ones that go with it, first.
    .PARAMETER Named
        Every tool they named.
    .PARAMETER Dependent
        The tools on this PC that need it.
    .PARAMETER ToolDb
        Every tool record.
    .PARAMETER Cache
        The package managers' lists of one moment.
    .PARAMETER Force
        See Get-DFUninstallOrder.
    .PARAMETER ToolsPath
        Tools folder, when not the module's.
    .OUTPUTS
        pscustomobject: Why (empty when it may go); Along; Absent (see Get-DFUninstallOrder).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][string[]]$Chain,
        [Parameter(Mandatory)][string[]]$Named,
        [AllowEmptyCollection()][string[]]$Dependent = @(),
        [Parameter(Mandatory)][hashtable]$ToolDb,
        [Parameter(Mandatory)][hashtable]$Cache,
        [switch]$Force,
        [string]$ToolsPath
    )
    $pathArgs = if ($ToolsPath) { @{ ToolsPath = $ToolsPath } } else { @{} }
    $answer = [pscustomobject]@{ Why = ''; Along = @{}; Absent = [string[]]@() }
    # Not only the one they named: one that goes along can be the program this session runs in, too. No switch changes this.
    foreach ($member in @($Name) + @($Chain | Where-Object { $_ -ne $Name })) {
        $tool = $ToolDb[$member]
        if (-not (Test-DFRunningProgram -Tool $tool) -and -not (Get-DFSessionBlock -Tool $tool)) { continue }
        $why = Get-DFInUseReason -Tool $tool -Found (Find-DFToolSource -Tool $tool -ToolDb $ToolDb -Cache $Cache @pathArgs) -Operation remove
        if ($why) { $answer.Why = if ($member -eq $Name) { $why } else { "$member needs it, and can't be uninstalled now: $why" }; return $answer }
    }
    $unnamed = @($Dependent | Where-Object { $_ -notin $Chain })
    if ($unnamed -and -not $Force) { $answer.Why = "required by $($unnamed -join ', '): use -IncludeDependents to remove them too, or -Force"; return $answer }
    $busy = @(foreach ($member in $Chain) { Get-DFManagerPackage -Manager $ToolDb[$member] -ToolDb $ToolDb @pathArgs | ForEach-Object { [pscustomobject]@{ Manager = $member; Id = $_ } } })
    if ($busy -and -not $Force) {
        $first = $busy[0].Manager
        $ids = @($busy | Where-Object Manager -eq $first | ForEach-Object { $_.Id })
        $answer.Why = if ('?' -in $ids) { "can't tell what $first has installed (use -Force to remove it anyway)" } else { "$first still has packages installed: $($ids -join ', ') (use -Force to remove it anyway)" }
        return $answer
    }
    $shared = @(foreach ($member in $Chain) {
        if (-not (Get-DFSharedPackageTool -Tool $ToolDb[$member] -ToolDb $ToolDb)) { continue }
        if (-not (Test-DFToolFound -Tool $ToolDb[$member] -Force)) { $answer.Absent += $member; continue }
        $found = Find-DFToolSource -Tool $ToolDb[$member] -ToolDb $ToolDb -Cache $Cache @pathArgs
        if (-not $found.Manager) { continue }
        $answer.Along[$member] = @(Get-DFSharedPackageTool -Tool $ToolDb[$member] -ToolDb $ToolDb -Source $found.Source)
        $answer.Along[$member] | Where-Object { $_.name -notin @($Named) + $Chain -and (Test-DFSharedPackageInUse -Tool $_) } | ForEach-Object { $_.name }
    })
    if ($shared) { $answer.Why = "$($shared -join ', ') $(if ($shared.Count -eq 1) { 'comes' } else { 'come' }) from the same package, and you use it: to remove both, Remove-DFTool $(@($Name) + $shared -join ', ')" }
    $answer
}

function New-DFUninstallRun {
    <#
    .SYNOPSIS
        Everything an uninstall will do, before anyone is asked. Changes nothing; says on the console why a tool can't be uninstalled.
    .PARAMETER Name
        The tools someone named.
    .PARAMETER ToolDb
        Every tool record.
    .PARAMETER Approved
        Get-DFUninstallPlan results that were shown and agreed to (Sync-DFTool -Prune). Then those are carried out, and no new ones are made.
    .PARAMETER Force
        See Get-DFUninstallOrder. It doesn't change what stops for not being certain.
    .PARAMETER IncludeDependents
        See Get-DFUninstallOrder.
    .PARAMETER ToolsPath
        Tools folder, when not the module's.
    .OUTPUTS
        pscustomobject: Order (names); Plans (tool -> plan); Along; Gone (names in Order that aren't here, but left git settings); Result (rows that are final already).
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Makes an object, changes nothing.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][string[]]$Name, [Parameter(Mandatory)][hashtable]$ToolDb, [AllowEmptyCollection()][object[]]$Approved = @(), [switch]$Force, [switch]$IncludeDependents, [string]$ToolsPath)
    $pathArgs = if ($ToolsPath) { @{ ToolsPath = $ToolsPath } } else { @{} }
    $cache = @{}
    $wanted = Get-DFUninstallOrder -Name $Name -ToolDb $ToolDb -Cache $cache -Force:$Force -IncludeDependents:$IncludeDependents @pathArgs
    $lookup = New-DFInventoryLookup -ToolDb $ToolDb
    $run = [pscustomobject]@{ Order = [string[]]@(); Plans = @{}; Along = $wanted.Along; Gone = [string[]]@(); Result = @($wanted.Result) }
    $stays = @()
    # A package of two tools goes as a whole or not at all.
    $stopped = @{}
    foreach ($toolName in $wanted.Order) {
        $tool = $ToolDb[$toolName]
        $plan = @($Approved | Where-Object Tool -eq $toolName)[0]
        if (-not $plan) { $plan = Get-DFUninstallPlan -Tool $tool -Lookup $lookup -Cache $cache @pathArgs }
        if ($toolName -in $wanted.Absent -or -not $plan.Found.Manager) {
            $present = $toolName -notin $wanted.Absent -and (Test-DFToolInstalled -Tool $tool)
            # Gone is only said of a tool that nobody lists and that isn't where DotForge noted it.
            $doubt = if (-not $present -and $toolName -notin $wanted.Absent) { Get-DFGoneDoubt -Tool $tool -Lookup $lookup -Cache $cache @pathArgs }
            if ($present -or $doubt) { $stays += $toolName }
            if ($doubt) { $run.Result += [pscustomobject]@{ Tool = $toolName; Result = 'Refused'; Detail = $doubt }; continue }
            # Uninstalled another way: git may still have its settings.
            if (-not $present -and (Get-DFSetupEntry -Name $toolName)['gitRoles']) { $run.Gone += $toolName; $run.Order += $toolName }
            else { $run.Result += [pscustomobject]@{ Tool = $toolName; Result = 'NotInstalled'; Detail = $(if ($toolName -in $wanted.Absent) { "it isn't on this PC" } else { $plan.Found.Detail }) } }
            continue
        }
        $needs = @(if (-not $Force -and $stays) { Get-DFToolDependent -Name $toolName -ToolDb $ToolDb -Active $stays -Transitive })
        $answer = if ($Approved) { [pscustomobject]@{ Go = $true; Text = '' } } else { Get-DFUninstallAnswer -Plan $plan -For Remove }
        if ($answer.Go -and -not $needs) { $run.Plans[$toolName] = $plan; $run.Order += $toolName; continue }
        $stays += $toolName
        $stopped[(Get-DFPlanPackage -Plan $plan)] = $toolName
        if ($needs) { $run.Result += [pscustomobject]@{ Tool = $toolName; Result = 'Refused'; Detail = Format-DFNeededBy -Name $needs }; continue }
        Write-DFUninstallStop -Plan $plan -Text $answer.Text
        $run.Result += [pscustomobject]@{ Tool = $toolName; Result = 'Refused'; Detail = $answer.Text }
    }
    # One that stays keeps its package and what it needs, and those keep theirs: until nothing changes any more.
    do {
        $kept = foreach ($toolName in @($run.Order | Where-Object { $run.Plans[$_] })) {
            $package = Get-DFPlanPackage -Plan $run.Plans[$toolName]
            $needs = @(if (-not $Force -and $stays) { Get-DFToolDependent -Name $toolName -ToolDb $ToolDb -Active $stays -Transitive })
            if (-not $needs -and -not $stopped[$package]) { continue }
            $run.Result += [pscustomobject]@{ Tool = $toolName; Result = 'Refused'; Detail = $(if ($needs) { Format-DFNeededBy -Name $needs } else { "it's in the same package as $($stopped[$package]), which stays" }) }
            $run.Plans.Remove($toolName); $stays += $toolName
            if (-not $stopped[$package]) { $stopped[$package] = $toolName }
            $toolName
        }
        $run.Order = [string[]]@($run.Order | Where-Object { $_ -notin $kept })
    } while ($kept)
    $run
}

function Get-DFPlanPackage {
    <#
    .SYNOPSIS
        The package a plan is about, as one text. Two tools can share one, and it goes as a whole or not at all.
    .PARAMETER Plan
        Get-DFUninstallPlan's result.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Plan)
    "$($Plan.Found.Manager.name)|$($Plan.Found.Id)"
}

function Format-DFNeededBy {
    <#
    .SYNOPSIS
        Why a tool stays that others need, as part of a sentence.
    .PARAMETER Name
        The tools that need it, and stay.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string[]]$Name)
    "$($Name -join ', ') $(if ($Name.Count -eq 1) { 'needs it, and stays' } else { 'need it, and stay' })"
}

function Get-DFGoneDoubt {
    <#
    .SYNOPSIS
        Why a tool that this shell doesn't find may still be on this PC.
    .PARAMETER Tool
        The tool record.
    .PARAMETER Lookup
        New-DFInventoryLookup's result.
    .PARAMETER Cache
        The package managers' lists of one moment.
    .PARAMETER ToolsPath
        Tools folder, when not the module's.
    .OUTPUTS
        System.String: a sentence without a period; empty when it's gone.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [Parameter(Mandatory)][pscustomobject]$Lookup, [Parameter(Mandatory)][hashtable]$Cache, [string]$ToolsPath)
    $pathArgs = if ($ToolsPath) { @{ ToolsPath = $ToolsPath } } else { @{} }
    $here = Get-DFInstallationHere -Tool $Tool -Lookup $Lookup
    $why = Get-DFHiddenInstallation -Tool $Tool -Here $here -ToolDb $Lookup.ToolDb -Cache $Cache @pathArgs
    if ($here.Copies) { return "$(Format-DFHomePath $here.Copies[0].Path) is here, and no package manager lists it$(if ($why) { ". $($why.TrimEnd('.'))" })" }
    if ($why) { "this shell doesn't find it, and it may still be here. $($why.TrimEnd('.'))" }
}

function Get-DFUninstallNote {
    <#
    .SYNOPSIS
        What else an uninstall does, a sentence each: the other tools in the package, and the git settings that come back.
    .PARAMETER Run
        New-DFUninstallRun's result.
    .OUTPUTS
        System.Collections.Hashtable: tool -> sentences.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param([Parameter(Mandatory)][pscustomobject]$Run)
    $notes = @{}
    foreach ($toolName in $Run.Order) {
        $extra = @($Run.Along[$toolName] | Where-Object { $_ -and $_.name -notin $Run.Order } | ForEach-Object { $_.name })
        $notes[$toolName] = [string[]]@(
            if ($extra) { "The same package holds $(Join-DFNameList -Name $extra), which $(if ($extra.Count -eq 1) { 'goes' } else { 'go' }) too" }
            # With another installation here, they stay.
            if ((Get-DFSetupEntry -Name $toolName)['gitRoles'] -and -not ${Run}.Plans[$toolName]?.Others) { 'When none is left, the git settings you had before it come back' }
        )
    }
    $notes
}

function Get-DFUninstallChange {
    <#
    .SYNOPSIS
        What isn't as it was when someone agreed, right before a package is uninstalled, or that one of its tools is in use now. Looks at everything afresh.
    .PARAMETER Plan
        The plans of the tools in this package.
    .PARAMETER ToolDb
        Every tool record.
    .PARAMETER ToolsPath
        Tools folder, when not the module's.
    .OUTPUTS
        System.String: a sentence without a period; empty when nothing changed.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][object[]]$Plan, [Parameter(Mandatory)][hashtable]$ToolDb, [string]$ToolsPath)
    $pathArgs = if ($ToolsPath) { @{ ToolsPath = $ToolsPath } } else { @{} }
    $lookup = New-DFInventoryLookup -ToolDb $ToolDb
    $cache = @{}
    foreach ($seen in $Plan) {
        $inUse = Get-DFInUseReason -Tool $ToolDb[$seen.Tool] -Found $seen.Found -Operation remove
        if ($inUse) { return $inUse }
        $change = Compare-DFUninstallPlan -Seen $seen -Now (Get-DFUninstallPlan -Tool $ToolDb[$seen.Tool] -Lookup $lookup -Cache $cache @pathArgs)
        if ($change) { return $change }
    }
    ''
}

function Update-DFUninstallPlan {
    <#
    .SYNOPSIS
        Takes the installations out of the plans still to come that an uninstall of this same run took away: Git brings a curl of its own.
    .PARAMETER Plan
        The plans still to come.
    .PARAMETER Before
        The installations that were there right before that uninstall.
    .OUTPUTS
        None.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Changes objects of this run only.')]
    [CmdletBinding()]
    param([AllowEmptyCollection()][object[]]$Plan = @(), [AllowEmptyCollection()][string[]]$Before = @())
    $taken = @($Before | Where-Object { -not (Test-DFInstallationThere -Path $_) })
    if (-not $taken) { return }
    foreach ($item in $Plan) {
        $item.Others = [string[]]@($item.Others | Where-Object { $_ -notin $taken })
        $item.Here = @($item.Here | Where-Object { $_.Path -notin $taken })
        if ($item.InUse -in $taken) { $item.InUse = '' }
    }
}

function Test-DFInstallationThere {
    <#
    .SYNOPSIS
        Whether a program, or a module in its folder, is there.
    .PARAMETER Path
        Its full path.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][string]$Path)
    # An uninstall can leave a module's folder empty.
    [IO.File]::Exists($Path) -or (Test-DFModuleFolder -Path $Path)
}

function Get-DFNextUninstall {
    <#
    .SYNOPSIS
        The tool whose package goes next: one after the tools that need it, and that need another tool in its package.
    .PARAMETER Run
        New-DFUninstallRun's result.
    .PARAMETER Waiting
        The tools still to come, each after the ones that need it.
    .PARAMETER ToolDb
        Every tool record.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Run, [Parameter(Mandatory)][string[]]$Waiting, [Parameter(Mandatory)][hashtable]$ToolDb)
    foreach ($name in $Waiting) {
        if (-not $Run.Plans[$name]) { return $name }
        $package = Get-DFPlanPackage -Plan $Run.Plans[$name]
        $together = @($Waiting | Where-Object { $Run.Plans[$_] -and (Get-DFPlanPackage -Plan $Run.Plans[$_]) -eq $package })
        if ($together.Count -eq 1) { return $name }
        $others = @($Waiting | Where-Object { $_ -notin $together })
        if (-not $others -or -not @($together | ForEach-Object { Get-DFToolDependent -Name $_ -ToolDb $ToolDb -Active $others -Transitive })) { return $name }
    }
    $Waiting[0]
}

function Invoke-DFUninstallRun {
    <#
    .SYNOPSIS
        Carries out the plans someone agreed to, one package at a time. A tool whose plan no longer holds stays, and so does one that it needs.
    .PARAMETER Run
        New-DFUninstallRun's result.
    .PARAMETER ToolDb
        Every tool record.
    .PARAMETER Force
        Uninstall a tool even when one that needs it stayed.
    .PARAMETER Again
        The command that looks again, for the message about a plan that no longer holds. Omitted: Remove-DFTool and the tool's name.
    .PARAMETER ToolsPath
        Tools folder, when not the module's.
    .OUTPUTS
        pscustomobject per tool: Tool, Result (Removed, Refused, NotInstalled, Failed, Skipped), Detail.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'Advice for the person who ran the command; the result object says the same.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Run, [Parameter(Mandatory)][hashtable]$ToolDb, [switch]$Force, [string]$Again, [string]$ToolsPath)
    $pathArgs = if ($ToolsPath) { @{ ToolsPath = $ToolsPath } } else { @{} }
    $done = @{}   # package -> what its manager said, or why it stayed
    $stays = @()
    $waiting = [System.Collections.Generic.List[string]]::new($Run.Order)
    while ($waiting.Count) {
        $toolName = Get-DFNextUninstall -Run $Run -Waiting $waiting.ToArray() -ToolDb $ToolDb
        $null = $waiting.Remove($toolName)
        $tool = $ToolDb[$toolName]
        if ($toolName -in $Run.Gone) { Undo-DFGitRole -Tool $tool; [pscustomobject]@{ Tool = $toolName; Result = 'NotInstalled'; Detail = "it isn't on this PC" }; continue }
        $plan = $Run.Plans[$toolName]
        # The package of two tools named together is removed once, and only when neither is needed. Its other tool's service is stopped too.
        $package = Get-DFPlanPackage -Plan $plan
        $together = @($Run.Order | Where-Object { $Run.Plans[$_] -and (Get-DFPlanPackage -Plan $Run.Plans[$_]) -eq $package } | ForEach-Object { $Run.Plans[$_] })
        if (-not $done[$package] -and -not $Force -and $stays) {
            $needed = @{}
            foreach ($member in $together) { $needs = @(Get-DFToolDependent -Name $member.Tool -ToolDb $ToolDb -Active $stays -Transitive); if ($needs) { $needed[$member.Tool] = $needs } }
            if ($needed.Count) { $done[$package] = [pscustomobject]@{ Change = ''; Needed = $needed; Outcome = $null } }
        }
        if ($done[$package].Needed) {
            $stays += $toolName
            $needs = $done[$package].Needed[$toolName]
            $why = if ($needs) { "$($needs -join ', ') $(if ($needs.Count -eq 1) { 'needs' } else { 'need' }) it, and wasn't uninstalled" } else { "it's in the same package as $(@($done[$package].Needed.Keys)[0]), which stays" }
            [pscustomobject]@{ Tool = $toolName; Result = 'Refused'; Detail = $why }
            continue
        }
        if (-not $done[$package]) {
            $change = Get-DFUninstallChange -Plan $together -ToolDb $ToolDb @pathArgs
            $done[$package] = if ($change) { [pscustomobject]@{ Change = $change; Needed = $null; Outcome = $null } } else {
                $next = @($Run.Order | Where-Object { $Run.Plans[$_] -and $Run.Plans[$_] -notin $together } | ForEach-Object { $Run.Plans[$_] })
                $before = @($next | ForEach-Object { $_.Others } | Where-Object { Test-DFInstallationThere -Path $_ } | Select-Object -Unique)
                [pscustomobject]@{ Change = ''; Needed = $null; Outcome = @(Invoke-DFManagerOperation -Operation remove -Found $plan.Found -Tool (@($tool) + @($Run.Along[$toolName] | Where-Object { $_ })) -Ids @($plan.Found.Id) -ToolDb $ToolDb)[0] }
                Update-DFUninstallPlan -Plan $next -Before $before
            }
        }
        if ($done[$package].Change) {
            $stays += $toolName
            Write-Host "$toolName wasn't uninstalled: $($done[$package].Change). Nothing was changed." -ForegroundColor Yellow
            Write-Host "To look again: $(if ($Again) { $Again } else { "Remove-DFTool $toolName" })"
            [pscustomobject]@{ Tool = $toolName; Result = 'Refused'; Detail = $done[$package].Change }
            continue
        }
        $result = ConvertTo-DFManagerResult -Tool $toolName -Outcome $done[$package].Outcome -Manager $plan.Found.Manager.name -Success 'Removed'
        if ($result.Result -eq 'Removed') {
            $rest = Complete-DFUninstall -Tool $tool -Plan $plan -ToolDb $ToolDb @pathArgs
            if ($rest) { $result.Detail = $rest }
        } else { $stays += $toolName }
        $result
    }
}
