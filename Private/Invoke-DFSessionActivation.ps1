#Requires -Version 7.2

# What the current session decided, per requested tool: name -> DotForge.ToolStatus.
# $null until Start-DFSession (or Register-DFTool) first runs. Get-DFToolStatus reads it.
$script:DFSessionStatus = $null
# The session's requested tool records and role winners, for Get-DFRole.
$script:DFSessionToolDb = @{}
$script:DFSessionRoleWinners = $null
$script:DFSessionToolsPath = $null

function Invoke-DFSessionActivation {
    <#
    .SYNOPSIS
        Loads a set of requested tools that are set up, recording each one's status for the session. Sets nothing up.
    .DESCRIPTION
        The shared core of Start-DFSession and Register-DFTool -Name. For the
        given request entries (Resolve-DFRequestedTools output):
          - reads only those tool records (Import-DFToolDb -Name);
          - leaves out each tool the machine record doesn't say is set up
            (Get-DFHeldTool);
          - orders them by after and requires;
          - picks role winners among them (Get-DFRoleWinners);
          - activates each installed one through Invoke-DFToolRegistration,
            and records a failure as Failed with its message; the rest continue.
        A tool already Active in this session is not activated again, so a
        second call only adds. Each tool's status (Active, Missing, NotSetUp,
        Failed, Excluded) goes into $script:DFSessionStatus, along with the roles it
        won and the fallback detail for a missing preferred role tool.
    .PARAMETER Request
        Request entries: Name, RequestedBy, Excluded.
    .PARAMETER ToolsPath
        Tools folder. Default: the module's Tools/.
    .PARAMETER Reactivate
        Tools to activate again even if already Active (Register-DFTool -Name:
        re-applying a tool you name is the point of naming it).
    .OUTPUTS
        The tool records that are Active after this call.
    #>
    [CmdletBinding()]
    param(
        [AllowEmptyCollection()][object[]]$Request = @(),
        [string]$ToolsPath,
        [AllowEmptyCollection()][string[]]$Reactivate = @()
    )
    if (-not $script:DFSessionStatus) {
        $script:DFSessionStatus = [System.Collections.Specialized.OrderedDictionary]::new([System.StringComparer]::OrdinalIgnoreCase)
    }
    $status = $script:DFSessionStatus
    $pathArgs = if ($ToolsPath) { @{ ToolsPath = $ToolsPath } } else { @{} }
    $toolsDir = ConvertTo-DFPath $(if ($ToolsPath) { $ToolsPath } else { Join-Path $PSScriptRoot '../Tools' })

    Set-DFExcludedToolStatus -Request $Request
    $wanted = @($Request | Where-Object { -not $_.Excluded })
    $toolDb = if ($wanted) { Import-DFToolDb -Name $wanted.Name @pathArgs } else { @{} }
    $requestedBy = @{}
    foreach ($entry in $wanted) { $requestedBy[$entry.Name] = $entry.RequestedBy }

    $records = [System.Collections.Generic.List[object]]::new()
    foreach ($entry in $wanted) {
        if ($toolDb.ContainsKey($entry.Name)) { $records.Add($toolDb[$entry.Name]) }
        else { $status[$entry.Name] = New-DFToolStatus -Name $entry.Name -State Failed -RequestedBy $entry.RequestedBy -Detail 'its tool record is missing or invalid (see the warning above)' }
    }

    $requirements = Resolve-DFToolRequirements -Records $records -ToolDb $toolDb -RequestedBy $requestedBy `
        -Excluded @(Get-DFExcludedToolNames) @pathArgs
    # A tool that isn't set up, or that you told Install-DFTool to skip, stays unloaded.
    if ($null -eq (Get-DFMachineRecordState).Tools) { Write-DFMachineRecordWarning }
    $held = Get-DFHeldTool -Records $records -ToolsPath $toolsDir -Named $Reactivate
    $records = Select-DFLoadableRecord -Records $records -Held $held -RequestedBy $requestedBy
    Add-DFRecordedProgramFolder -Records $records
    $tools = @(Get-DFActivationOrder -Records $records -ToolDb $toolDb -RequirementEdges $requirements.Edges)
    $roleDb = Get-DFRoleDb
    $winners = Get-DFRoleWinners -ToolDb $toolDb -Tools $tools -RoleDb $roleDb
    # Stored before any companion runs: a companion may ask Get-DFRole who won.
    foreach ($name in $toolDb.Keys) { $script:DFSessionToolDb[$name] = $toolDb[$name] }
    $script:DFSessionRoleWinners = $winners
    Write-DFRoleNotice -RoleWinners $winners -RoleDb $roleDb
    $context = [pscustomobject]@{
        RoleWinners = $winners
        RoleDb      = $roleDb
        ToolsPath   = $toolsDir
    }

    $prewarmJob = Start-DFActivationPrewarm -Tools $tools
    try {
        foreach ($tool in $tools) {
            if ((Test-DFToolActive $tool.name) -and $tool.name -notin $Reactivate) { continue }
            # A tool that only draws icons waits for a Nerd Font; the load says why (Write-DFNerdFontNotice).
            if ($tool.nerdFont -eq 'required' -and -not (Test-DFIconsOn)) {
                $status[$tool.name] = New-DFToolStatus -Name $tool.name -State Excluded -RequestedBy $requestedBy[$tool.name] -Detail 'needs a Nerd Font (icons are off; see NerdFont)'
                continue
            }
            $blocker = @(Get-DFActivationBlocker -Tool $tool -Requirements $requirements @pathArgs)
            if ($blocker) {
                # Installed, but a tool it needs isn't active: Blocked. Not installed: Missing (Install-DFTool -Missing).
                $state = if (Test-DFToolFound -Tool $tool) { 'Blocked' } else { 'Missing' }
                $earlier = $status[$tool.name]
                # Only chosen among what this PC has, and it's gone: nobody is missing it, unless a tool that is here requires it.
                if ($state -eq 'Missing' -and $requirements.FromRecord.ContainsKey($tool.name)) { $requirements.Gone[$tool.name] = $earlier }
                $status[$tool.name] = New-DFToolStatus -Name $tool.name -State $state -RequestedBy $requestedBy[$tool.name] -Detail $blocker
                # You didn't ask for it. When that leaves a program out, the program is named, with this as the reason.
                if ($requirements.Helper.ContainsKey($tool.name)) { $status[$tool.name].Warned = $true }
                # Named by an earlier load of this session: not again, unless you ask for it by name.
                if ($state -eq 'Missing' -and $earlier -and $earlier.State -eq 'Missing' -and $tool.name -notin $Reactivate) { $status[$tool.name].Warned = $earlier.Warned }
                continue
            }
            # Not set up, and found only now: an earlier companion put it on PATH, as fnm does for node and npm.
            if ($held.ContainsKey($tool.name) -and -not (Test-DFToolActive $tool.name)) {
                Set-DFHeldToolStatus -Name $tool.name -Held $held[$tool.name] -RequestedBy $requestedBy[$tool.name]
                continue
            }
            # One tool's failure (a throwing companion, or any error under a
            # profile's $ErrorActionPreference = 'Stop') must not stop the rest.
            try {
                Set-DFToolLinkState -Name $tool.name -Links @(Get-DFRecordedLink -Name $tool.name)
                Invoke-DFToolRegistration -Tool $tool -Context $context
                $status[$tool.name] = New-DFToolStatus -Name $tool.name -State Active -RequestedBy $requestedBy[$tool.name] -Detail @(@(Get-DFEnvKeptNote -Tool $tool.name) + @(Get-DFToolNote -Tool $tool.name))
            } catch {
                $status[$tool.name] = New-DFToolStatus -Name $tool.name -State Failed -RequestedBy $requestedBy[$tool.name] -Detail $_.Exception.Message
            }
        }
    } finally {
        if ($prewarmJob) { $prewarmJob | Remove-Job -Force -ErrorAction Ignore }
    }
    Complete-DFGoneToolStatus -Tools $tools -Requirements $requirements

    # A role nothing in the session fills may name a fallback (pager: more).
    Set-DFRoleFallback -RoleDb $roleDb -RoleWinners $winners -SessionTools @($script:DFSessionToolDb.Values) | Out-Null
    Add-DFRoleOutcomeStatus -RoleWinners $winners
    # Last: your choice of who gets a name beats whatever the tools took.
    Invoke-DFCommandChoice

    Update-DFToolCheckStatus -Recorded

    # Install hints are built later, when the status is read (Add-DFInstallHint).
    $script:DFSessionToolsPath = $ToolsPath

    foreach ($tool in $tools) { if (Test-DFToolActive $tool.name) { $tool } }
}

function Add-DFRecordedProgramFolder {
    <#
    .SYNOPSIS
        Puts the program folders setup recorded on PATH, before anything asks which tools are installed.
    .DESCRIPTION
        First on PATH when another copy has to be passed over
        (xdg.folderCheck, notBeside), last when the folder only wasn't on PATH
        (programFolders). Looks at nothing on disk.
    .PARAMETER Records
        The tools being loaded.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param([AllowEmptyCollection()][object[]]$Records = @())
    $tools = (Get-DFMachineRecordState).Tools
    if (-not $tools) { return }
    foreach ($record in $Records) {
        $entry = $tools[$record.name]
        if ($entry -and $entry['programFolder'] -and $entry['state'] -in 'ready', 'needs-action') {
            Add-DFToPath -Dir $entry['programFolder'] -Prepend:($record.xdg?.folderCheck -or $record.notBeside)
        }
    }
}

function Set-DFExcludedToolStatus {
    <#
    .SYNOPSIS
        Records Excluded for each excluded request entry that isn't already Active.
    .PARAMETER Request
        Request entries: Name, RequestedBy, Excluded.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param([AllowEmptyCollection()][object[]]$Request = @())
    foreach ($entry in $Request) {
        if ($entry.Excluded -and -not (Test-DFToolActive $entry.Name)) {
            $script:DFSessionStatus[$entry.Name] = New-DFToolStatus -Name $entry.Name -State Excluded `
                -RequestedBy $entry.RequestedBy -Detail 'excluded by ExcludeTools'
        }
    }
}

function Get-DFExcludedToolNames {
    <#
    .SYNOPSIS
        Every tool name ExcludeTools excludes, with +groups expanded.
    .DESCRIPTION
        Every excluded name, not just the requested ones: a required tool can be
        excluded without having been requested.
    .PARAMETER Config
        The settings. Default: this session's.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([System.Collections.IDictionary]$Config = $script:DFSessionConfig)
    $groups = Get-DFGroupDb
    foreach ($excludeEntry in @($Config['ExcludeTools'])) {
        if ($excludeEntry) { Expand-DFGroupEntry -Entry $excludeEntry -GroupDb $groups }
    }
}

function Get-DFActivationOrder {
    <#
    .SYNOPSIS
        Orders the records for activation: by after, requires, and after: ["role:<name>"].
    .DESCRIPTION
        after: ["role:<name>"] orders a tool after every requested member of
        that role. Those edges are added to (a copy of) the requirement edges,
        and Invoke-DFTopoSort orders the records.
    .PARAMETER Records
        The records to order.
    .PARAMETER ToolDb
        Name -> record for the requested tools.
    .PARAMETER RequirementEdges
        Resolve-DFToolRequirements' Edges: tool name -> names it must come after.
    .OUTPUTS
        The records, in activation order.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][System.Collections.Generic.List[object]]$Records,
        [Parameter(Mandatory)][hashtable]$ToolDb,
        [Parameter(Mandatory)][hashtable]$RequirementEdges
    )
    $edges = @{}
    foreach ($name in $RequirementEdges.Keys) { $edges[$name] = @($RequirementEdges[$name]) }
    foreach ($record in $Records) {
        foreach ($afterEntry in @($record.after)) {
            $reference = ConvertFrom-DFToolReference -Reference $afterEntry
            if (-not $reference -or $reference.Kind -ne 'Role') { continue }
            foreach ($member in @(Get-DFRoleMember -Role $reference.Name -Tools @($ToolDb.Values) | Where-Object { $_.name -ne $record.name })) {
                $edges[$record.name] = @(@($edges[$record.name]) + $member.name | Where-Object { $_ })
            }
        }
    }
    Invoke-DFTopoSort -Tools $Records.ToArray() -ExtraEdges $edges | Where-Object { $_ }
}

function Start-DFActivationPrewarm {
    <#
    .SYNOPSIS
        Starts loading, in the background, the installed prewarm modules about to be activated.
    .PARAMETER Tools
        The ordered tool records.
    .OUTPUTS
        The prewarm job, or nothing when no module needs it.
    #>
    [CmdletBinding()]
    param([AllowEmptyCollection()][object[]]$Tools = @())
    $prewarmModules = @(foreach ($tool in $Tools) {
        if ($tool.type -eq 'module' -and $tool.prewarm -and -not (Test-DFToolActive $tool.name) -and
            -not ($tool.nerdFont -eq 'required' -and -not (Test-DFIconsOn)) -and
            (Test-DFToolFound -Tool $tool)) { $tool.executable }
    })
    if ($prewarmModules) { Start-DFModulePrewarm -ModuleNames $prewarmModules }
}

function Get-DFActivationBlocker {
    <#
    .SYNOPSIS
        Says why a tool can't be activated now, or returns nothing when nothing blocks it.
    .DESCRIPTION
        In order: a requirement Resolve-DFToolRequirements blocked (excluded, or
        no record); a required tool that didn't activate; the tool not being
        installed (with a hint naming any required role none of whose members
        is requested).
    .PARAMETER Tool
        The tool record.
    .PARAMETER Requirements
        Resolve-DFToolRequirements result.
    .PARAMETER ToolsPath
        Tools folder. Default: the module's Tools/.
    .OUTPUTS
        System.String[]: the reasons, empty when nothing blocks it.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][PSCustomObject]$Tool,
        [Parameter(Mandatory)][PSCustomObject]$Requirements,
        [string]$ToolsPath
    )
    if ($Requirements.Blocked.ContainsKey($Tool.name)) { return $Requirements.Blocked[$Tool.name] }
    # A required tool (not a role) was ordered first; if it then failed to
    # activate, neither can this one. (On a requires cycle, the tool not
    # yet reached has no status, so the cycle doesn't block itself.)
    $status = $script:DFSessionStatus
    $unmet = @(foreach ($req in @($Tool.requires)) {
        if ((ConvertFrom-DFToolReference -Reference $req).Kind -eq 'Tool' -and $status.Contains($req) -and -not (Test-DFToolActive $req)) {
            # A helper loads without what it requires when that is gone: the program may still be found with it.
            if (-not ($Requirements.Helper.ContainsKey($Tool.name) -and $Requirements.Gone.ContainsKey($req))) { $req }
        }
    })
    if ($unmet) {
        $notSetUp = @($unmet | Where-Object { $status[$_].State -eq 'NotSetUp' })
        if ($notSetUp) { return "requires $($notSetUp -join ', '), which isn't set up" }
        $waits = @($unmet | Where-Object { $status[$_].State -eq 'NeedsAdoption' })
        if ($waits) { return "requires $($waits -join ', '), which waits until you adopt another installation of it" }
        $released = @($unmet | Where-Object { $status[$_].State -eq 'Released' })
        if ($released) { return "requires $($released -join ', '), which you released. To adopt $(if ($released.Count -eq 1) { 'it' } else { 'them' }) again: $(Get-DFNextCommand -For NotSetUp -Name $released)" }
        return "requires $($unmet -join ', '), which is not available"
    }
    if (Test-DFToolFound -Tool $Tool) { return }
    $pathArgs = if ($ToolsPath) { @{ ToolsPath = $ToolsPath } } else { @{} }
    "'$($Tool.executable)' is not installed"
    $helper = @(Get-DFToolNeed -Name $Tool.name | Where-Object { -not (Test-DFToolActive $_) })
    if ($helper) { "it was installed with $($helper -join ', '), which $(if (@($helper | Where-Object { $_ -in $Requirements.Excluded })) { 'is excluded' } elseif (@($helper | Where-Object { $_ -in @(Get-DFReleasedTool) })) { 'you released' } else { "isn't loaded" })" }
    if ($Requirements.RoleHint.ContainsKey($Tool.name)) {
        Get-DFRoleRequirementHint -Role $Requirements.RoleHint[$Tool.name] @pathArgs
    }
}

function Complete-DFGoneToolStatus {
    <#
    .SYNOPSIS
        Forgets the tools that were only chosen among what this PC has and are gone, except one that keeps a tool you have from loading.
    .PARAMETER Tools
        The tool records, in the order they were handled.
    .PARAMETER Requirements
        Resolve-DFToolRequirements result, with Gone filled in: name -> the status it had before.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param([AllowEmptyCollection()][object[]]$Tools = @(), [Parameter(Mandatory)][PSCustomObject]$Requirements)
    $status = $script:DFSessionStatus
    foreach ($name in $Requirements.Gone.Keys) {
        $blocked = @($Tools | Where-Object { $name -in $_.requires -and $status[$_.name]?.State -eq 'Blocked' })
        if ($blocked) { $status[$name].Warned = [bool]$Requirements.Gone[$name]?.Warned }
        elseif ($Requirements.Gone[$name]) { $status[$name] = $Requirements.Gone[$name] }
        else { $status.Remove($name) }
    }
}

function Add-DFRoleOutcomeStatus {
    <#
    .SYNOPSIS
        Adds the role outcomes to the session status: each winner's Roles, and each missing preferred tool's stand-in.
    .PARAMETER RoleWinners
        Get-DFRoleWinners result.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][hashtable]$RoleWinners)
    $status = $script:DFSessionStatus
    foreach ($roleOutcome in $RoleWinners.Values) {
        if ($status.Contains($roleOutcome.Winner) -and $roleOutcome.Role -notin $status[$roleOutcome.Winner].Roles) {
            $status[$roleOutcome.Winner].Roles = [string[]](@($status[$roleOutcome.Winner].Roles) + $roleOutcome.Role)
        }
        if ($roleOutcome.Reason -eq 'fallback' -and $status.Contains($roleOutcome.Preferred) -and $status[$roleOutcome.Preferred].State -eq 'Missing') {
            $preferred = $status[$roleOutcome.Preferred]
            Add-DFToolStatusDetail -Status $preferred -Text "using $($roleOutcome.Winner) instead ($($roleOutcome.Role))"
            $preferred | Add-Member -NotePropertyName FallbackRole -NotePropertyValue $roleOutcome.Role -Force
            $preferred | Add-Member -NotePropertyName FallbackTool -NotePropertyValue $roleOutcome.Winner -Force
        }
    }
}

function New-DFToolStatus {
    <#
    .SYNOPSIS
        Creates one DotForge.ToolStatus record.
    .PARAMETER Name
        Tool name.
    .PARAMETER State
        Active, Missing (not installed), Blocked (installed, but a tool it
        requires isn't active), Failed, Excluded, NotSetUp (installed, but
        not set up, or its setup failed and was undone), Skipped (left alone, as
        chosen), NeedsAdoption (the installation it used was uninstalled, and
        another one is here), Released (you released it) or Inactive (this shell wasn't asked to load it).
    .PARAMETER RequestedBy
        'Tools', '+group', or what else requested it.
    .PARAMETER Detail
        Lines explaining the state (failure message, what blocks it, values kept over the tool's own). Joined with '; ' in Detail.
    .OUTPUTS
        DotForge.ToolStatus. Get-DFToolStatus fills in the facts (Installed to Loaded), Reasons, Source, Path and Installations, on a copy.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][ValidateSet('Active', 'Missing', 'Blocked', 'Failed', 'Excluded', 'NotSetUp', 'Skipped', 'NeedsAdoption', 'Released', 'Inactive')][string]$State,
        [string]$RequestedBy,
        [AllowEmptyCollection()][AllowEmptyString()][string[]]$Detail = @()
    )
    $status = [pscustomobject]@{
        PSTypeName    = 'DotForge.ToolStatus'
        Name          = $Name
        State         = $State
        Installed     = $null
        Available     = $null
        Managed       = $null
        Enabled       = $null
        Loaded        = $null
        RequestedBy   = $RequestedBy
        Reasons       = [string[]]@()
        Roles         = [string[]]@()
        Source        = ''
        Path          = ''
        Installations = [object[]]@()
        NeedsAction   = ''
        Warned        = $false   # a load's one-time line named it
        DetailItems   = [System.Collections.Generic.List[string]]::new()
    }
    foreach ($line in $Detail) { if ($line) { $status.DetailItems.Add($line) } }
    # One place renders the lines, so no producer joins strings itself (T-28).
    $status | Add-Member -MemberType ScriptProperty -Name Detail -Value { $this.DetailItems -join '; ' }
    $display = [System.Management.Automation.PSPropertySet]::new('DefaultDisplayPropertySet', [string[]]@('Name', 'State', 'RequestedBy', 'Roles', 'Detail'))
    $status | Add-Member -MemberType MemberSet -Name PSStandardMembers -Value ([System.Management.Automation.PSMemberInfo[]]@($display))
    $status
}

function Add-DFToolStatusDetail {
    <#
    .SYNOPSIS
        Appends a line to a tool status's Detail.
    .PARAMETER Status
        A DotForge.ToolStatus record.
    .PARAMETER Text
        The line; empty text is ignored.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Status, [AllowEmptyString()][string]$Text)
    if ($Text) { $Status.DetailItems.Add($Text) }
}

function Test-DFToolActive {
    <#
    .SYNOPSIS
        True when the tool is Active in this session.
    .PARAMETER Name
        Tool name.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][string]$Name)
    [bool]($script:DFSessionStatus -and $script:DFSessionStatus.Contains($Name) -and
        $script:DFSessionStatus[$Name].State -eq 'Active')
}

function Get-DFSessionTool {
    <#
    .SYNOPSIS
        The names of this shell's tools in one state, as the load left them. What a command asks that doesn't need the rest of Get-DFToolStatus.
    .PARAMETER State
        The state.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$State)
    if ($script:DFSessionStatus) { foreach ($status in $script:DFSessionStatus.Values) { if ($status.State -eq $State) { $status.Name } } }
}

function Set-DFXdgEnvironment {
    <#
    .SYNOPSIS
        Exports the five XDG folders to the session, creates them, and puts the Bin folder on PATH.
    .DESCRIPTION
        A value you set is kept (canonicalized); an unset one gets its XDG
        default from Get-DFXdgPath. Exported so other programs see them too.
        The Bin folder (~\.local\bin) is where XDG-following installers put
        programs (Claude Code's native installer), so it goes on PATH, at the
        end: it adds commands, never shadows one that already resolves.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param()
    foreach ($kind in 'Config', 'Data', 'State', 'Cache', 'Bin') {
        $path = Get-DFXdgPath $kind
        Set-Item -Path "Env:XDG_$($kind.ToUpperInvariant())_HOME" -Value $path
        # Kept in the load on purpose: programs expect these to exist, and asking costs nothing.
        if (-not [IO.Directory]::Exists($path)) { New-DFDirectory $path }
    }
    Add-DFToPath (Get-DFXdgPath Bin)
}

function Write-DFSessionNotice {
    <#
    .SYNOPSIS
        Warns, at the end of a load, about requested tools that are missing or failed, prints new setup notes, and says why icons are off.
    .DESCRIPTION
        Silent when nothing is missing. Up to five missing tools are named,
        each with the role it was preferred for and its stand-in when one is
        in use; more than five gives the count and the commands instead.
        Each is named once per session. Failed tools get their own line.
    .PARAMETER NewSetupSteps
        This DotForge also has setup steps this PC hasn't been through: with a missing tool, one line names the one command that does both.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param([switch]$NewSetupSteps)
    Write-DFSetupNoteNotice
    Write-DFNerdFontNotice
    if (-not $script:DFSessionStatus) { return }
    $all = @($script:DFSessionStatus.Values)
    $missing = @($all | Where-Object { $_.State -eq 'Missing' -and -not $_.Warned })
    $failed = @($all | Where-Object State -eq 'Failed')
    $blocked = @($all | Where-Object { $_.State -eq 'Blocked' -and -not $_.Warned })
    if ($blocked) {
        $what = if ($blocked.Count -eq 1) { "1 tool can't load until a tool it needs does" } else { "$($blocked.Count) tools can't load until tools they need do" }
        Write-Warning "DotForge: $what`: $(($blocked | ForEach-Object { "$($_.Name) ($($_.Detail))" }) -join ', ')."
    }
    if ($missing) {
        foreach ($tool in $missing) { $tool.Warned = $true }
        $n = $missing.Count
        $what = if ($n -eq 1) { "1 requested tool isn't installed" } else { "$n requested tools aren't installed" }
        if ($n -le 5) {
            $names = foreach ($m in $missing) {
                if ($m.PSObject.Properties['FallbackTool']) { "$($m.Name) ($($m.FallbackRole) — using $($m.FallbackTool))" } else { $m.Name }
            }
            Write-Warning "DotForge: $what`: $($names -join ', ')$(if ($NewSetupSteps) { '. This version also has new setup steps. Run Sync-DFTool to do both.' } else { ". Run $(Get-DFNextCommand -For Missing -Name $missing.Name -Requested) to install $(if ($n -eq 1) { 'it' } else { 'them' })." })"
        } else {
            Write-Warning "DotForge: $what. See Get-DFToolStatus -Missing$(if ($NewSetupSteps) { '. This version also has new setup steps. Run Sync-DFTool to do both.' } else { '; install them with Install-DFTool -Missing.' })"
        }
    }
    if ($failed) {
        $what = if ($failed.Count -eq 1) { '1 tool failed to load' } else { "$($failed.Count) tools failed to load" }
        Write-Warning "DotForge: $what`: $($failed.Name -join ', '). See Get-DFToolStatus -Failed."
    }
    # Register-DFTool names its own. With an unreadable record, that warning says it all.
    $notSetUp = @($all | Where-Object { $_.State -eq 'NotSetUp' -and $_.RequestedBy -ne 'Register-DFTool' -and -not $_.Warned })
    if ($notSetUp -and $null -ne (Get-DFMachineRecordState).Tools) {
        # Without a config it's what you installed by name.
        $asks = if (${script:DFConfigProblem}?.Kind -ne 'NoFile') { ' your config asks for' }
        $what = if ($notSetUp.Count -eq 1) { "1 tool$asks is installed but not set up" } else { "$($notSetUp.Count) tools$asks are installed but not set up" }
        foreach ($tool in $notSetUp) { $tool.Warned = $true }
        # Which tools, unless there are many: after updating from an older DotForge it can be all of them.
        $names = @($notSetUp | Where-Object { $_.SetupFailed -or $notSetUp.Count -le 8 } | ForEach-Object { if ($_.SetupFailed) { "$($_.Name) ($($_.SetupFailed))" } else { $_.Name } })
        # Initialize-DFTool never downloads, so it can't be the command for these.
        $download = @($notSetUp | Where-Object { Test-DFSetupMayDownload -Tool $script:DFSessionToolDb[$_.Name] } | ForEach-Object { $_.Name })
        $other = @($notSetUp | Where-Object { $_.Name -notin $download } | ForEach-Object { $_.Name })
        $ask = @{ For = 'NotSetUp'; Name = $(if ($other) { $other } else { $download }); Requested = $true; Download = -not $other }
        $lines = @(
            "DotForge: $what$(if ($names) { ": $($names -join ', ')" })."
            "  Preview: $(Get-DFNextCommand @ask -Preview)"
            "  Set up:  $(Get-DFNextCommand @ask)"
            if ($other -and $download) { "  Needs a download: $(Get-DFNextCommand -For NotSetUp -Name $download -Download)" }
        )
        Write-Warning ($lines -join [Environment]::NewLine)
    }
    $waits = @($all | Where-Object { $_.State -eq 'NeedsAdoption' -and $_.RequestedBy -ne 'Register-DFTool' -and -not $_.Warned })
    if ($waits) {
        foreach ($tool in $waits) { $tool.Warned = $true }
        $one = $waits.Count -eq 1
        $what = if ($one) { "$($waits[0].Name) isn't loaded, because the installation it used was uninstalled. To adopt the one that's here" }
            else { "$($waits.Count) tools aren't loaded, because the installations they used were uninstalled. To adopt the ones that are here" }
        Write-Warning "DotForge: $what`: $(Get-DFNextCommand -For NotSetUp -Name $waits.Name)"
    }
    Write-DFReleaseNotice -Status $all
    Write-DFGitRoleNotice
    Write-DFCommandNotice
    $unfinished = @($all | Where-Object NeedsAction)
    if ($unfinished) {
        $what = if ($unfinished.Count -eq 1) { '1 tool is loaded but needs action' } else { "$($unfinished.Count) tools are loaded but need action" }
        Write-Warning "DotForge: $what`: $(($unfinished | ForEach-Object { "$($_.Name) ($($_.NeedsAction))" }) -join ', ')."
    }
}

function Resolve-DFToolRequirements {
    <#
    .SYNOPSIS
        Expands the requested tools' requires: adds required tools, and records the ordering requirements impose.
    .DESCRIPTION
        For each record's requires entry, transitively:
          - A tool name: the tool is requested too (RequestedBy
            'requires (<tool>)') and ordered first. If it is excluded, or has
            no record, the requiring tool is blocked with that reason.
          - role:<name>: the tool is ordered after every requested member of
            the role. A member is never requested on the user's behalf: which
            version manager or runtime to use is the user's choice, made by
            listing it in Tools. With no member requested nothing is blocked
            (the runtime can come from outside DotForge, e.g. a standalone
            node on PATH); the role is recorded in RoleHint so that, if the
            tool turns out to be missing, its detail can name the role.
        And what this PC's record adds (Get-DFToolNeed, Get-DFFinishTool):
          - a tool the program is only found with (RequestedBy 'needed by
            <tool>') is requested too and ordered first. It never blocks: the
            program may be found without it.
          - a tool that finishes this one's setup and came from it loads along
            with it, in no particular order, so the two can't wait for each other.
    .PARAMETER Records
        The requested records. Required tools are appended.
    .PARAMETER ToolDb
        Name -> record for the requested tools. Additions are added here too.
    .PARAMETER RequestedBy
        Name -> RequestedBy. Additions are recorded here.
    .PARAMETER Excluded
        Names excluded by ExcludeTools.
    .PARAMETER ToolsPath
        Tools folder. Default: the module's Tools/.
    .OUTPUTS
        pscustomobject with these hashtables, and Excluded as given:
          Edges: tool name -> names it must come after (for Invoke-DFTopoSort -ExtraEdges).
          Blocked: tool name -> why it can't be activated.
          RoleHint: tool name -> the required roles none of whose members is requested.
          Helper: the tools added because of the record, with what those require -> $true.
          FromRecord: those, and the ones +manual and +managed chose, with what those require -> $true. One that is gone isn't missed.
          Gone: empty, for the activation to fill in.
        A tool that one you asked for requires is in neither list, whatever the order in Tools.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][System.Collections.Generic.List[object]]$Records,
        [Parameter(Mandatory)][hashtable]$ToolDb,
        [Parameter(Mandatory)][hashtable]$RequestedBy,
        [AllowEmptyCollection()][string[]]$Excluded = @(),
        [string]$ToolsPath
    )
    $edges = @{}
    $blocked = @{}
    $roleHint = @{}
    $helper = @{}
    $fromRecord = @{}
    foreach ($record in $Records) { if (Test-DFRecordGroup $RequestedBy[$record.name]) { $fromRecord[$record.name] = $true } }
    $pathArgs = if ($ToolsPath) { @{ ToolsPath = $ToolsPath } } else { @{} }
    $add = {
        param($Record, [string]$By)
        $ToolDb[$Record.name] = $Record
        $RequestedBy[$Record.name] = $By
        $Records.Add($Record)
        $queue.Enqueue($Record)
    }
    # Adds a tool from the record, unless it's excluded or DotForge has no record of it. Returns whether it's among the requested ones now.
    $addHelper = {
        param([string]$Name, [string]$For)
        if ($Name -in $Excluded) { return $false }
        if ($ToolDb.ContainsKey($Name)) { return $true }
        $found = Import-DFToolDb -Name $Name @pathArgs
        if (-not $found.Count) { return $false }
        $helper[$Name] = $fromRecord[$Name] = $true
        & $add @($found.Values)[0] "needed by $For"
        $true
    }
    $queue = [System.Collections.Generic.Queue[object]]::new()
    foreach ($record in $Records.ToArray()) { $queue.Enqueue($record) }
    $entries = (Get-DFMachineRecordState).Tools

    while ($queue.Count) {
        $record = $queue.Dequeue()
        foreach ($req in @($record.requires)) {
            $reference = ConvertFrom-DFToolReference -Reference $req
            if (-not $reference) { continue }
            if ($reference.Kind -eq 'Role') {
                $role = $reference.Name
                $members = @(Get-DFRoleMember -Role $role -Tools @($ToolDb.Values))
                if (-not $members) { $roleHint[$record.name] = @(@($roleHint[$record.name]) + $role | Where-Object { $_ }) }
                foreach ($member in $members) {
                    # One that is only found once this tool has loaded can't come before it.
                    if ($record.name -in ${entries}?[$member.name]?['needs']) { continue }
                    if ($member.name -ne $record.name) { $edges[$record.name] = @(@($edges[$record.name]) + $member.name | Where-Object { $_ }) }
                }
                continue
            }
            if ($req -in $Excluded) {
                $blocked[$record.name] = "requires $req, which is excluded"
                continue
            }
            if (-not $ToolDb.ContainsKey($req)) {
                $found = Import-DFToolDb -Name $req @pathArgs
                if (-not $found.Count) {
                    $blocked[$record.name] = "requires $req, which has no tool record"
                    continue
                }
                if ($helper.ContainsKey($record.name)) { $helper[$req] = $true }
                if ($fromRecord.ContainsKey($record.name)) { $fromRecord[$req] = $true }
                & $add @($found.Values)[0] "requires ($($record.name))"
            } else {
                # Here for the record's sake only, until now: what it requires is looked at again.
                $asked = @(foreach ($set in $helper, $fromRecord) { if ($set.ContainsKey($req) -and -not $set.ContainsKey($record.name)) { $set.Remove($req); $true } })
                if ($asked) { $RequestedBy[$req] = "requires ($($record.name))"; $queue.Enqueue($ToolDb[$req]) }
            }
            $edges[$record.name] = @(@($edges[$record.name]) + $req | Where-Object { $_ })
        }
        # Few tools have either, and this runs for every one at each start.
        if (${entries}?[$record.name]?['needs']) {
            foreach ($need in @(Get-DFToolNeed -Name $record.name)) {
                if (& $addHelper $need $record.name) { $edges[$record.name] = @(@($edges[$record.name]) + $need | Where-Object { $_ }) }
            }
        }
        if ($record.verify) { foreach ($finish in @(Get-DFFinishTool -Tool $record)) { $null = & $addHelper $finish $record.name } }
    }
    [pscustomobject]@{ Edges = $edges; Blocked = $blocked; RoleHint = $roleHint; Helper = $helper; FromRecord = $fromRecord; Gone = @{}; Excluded = $Excluded }
}

function Get-DFFinishTool {
    <#
    .SYNOPSIS
        The tools that finish another one's setup (verify's finish), set up on this PC and installed from it: fnm's own node.
    .DESCRIPTION
        One that came from somewhere else has nothing to do with this tool.
    .PARAMETER Tool
        The tool record.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Tool)
    $tools = (Get-DFMachineRecordState).Tools
    if (-not $tools) { return }
    foreach ($check in @($Tool.verify)) {
        $finish = ${check}?.finish
        if (-not $finish) { continue }
        $entry = $tools[$finish.tool]
        if ($entry -and $entry['source'] -eq $finish.source -and $entry['state'] -in 'ready', 'needs-action') { [string]$finish.tool }
    }
}

function Get-DFRoleRequirementHint {
    <#
    .SYNOPSIS
        Says which tools could fill roles a missing tool requires, e.g. "needs a js-runtime: add fnm or mise to Tools".
    .DESCRIPTION
        Finding a role's members means reading every tool record, so this runs
        only when a tool is already missing, never on a normal load.
    .PARAMETER Role
        The role names.
    .PARAMETER ToolsPath
        Tools folder. Default: the module's Tools/.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string[]]$Role,
        [string]$ToolsPath
    )
    $pathArgs = if ($ToolsPath) { @{ ToolsPath = $ToolsPath } } else { @{} }
    $all = Import-DFToolDb @pathArgs
    @(foreach ($r in $Role) {
        $names = @(Get-DFRoleMember -Role $r -Tools @($all.Values) | ForEach-Object { $_.name })
        if ($names.Count -gt 1) { "needs a $r`: add $($names[0..($names.Count - 2)] -join ', ') or $($names[-1]) to Tools" }
        elseif ($names) { "needs a $r`: add $($names[0]) to Tools" }
        else { "needs a $r" }
    }) -join '; '
}

function Add-DFInstallHint {
    <#
    .SYNOPSIS
        Adds to each Missing tool's status how Install-DFTool would install it.
    .DESCRIPTION
        Building the install layer reads every tool record, so it runs when the
        status is read (Get-DFToolStatus), never at startup. It looks for the
        package managers again, and leaves what DotForge remembers of this shell's programs as it was.
        A failure (say, a malformed manager record) is reported with
        Write-Verbose; the status stays usable.
    .PARAMETER Status
        The statuses: copies, as Get-DFToolStatus returns them.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param([AllowEmptyCollection()][object[]]$Status = @())
    $todo = @{}
    foreach ($item in $Status) { if ($item.State -eq 'Missing' -and -not $item.PSObject.Properties['FallbackTool']) { $todo[$item.Name] = $item } }
    if (-not $todo.Count) { return }
    try {
        $pathArgs = if ($script:DFSessionToolsPath) { @{ ToolsPath = $script:DFSessionToolsPath } } else { @{} }
        $all = Import-DFToolDb @pathArgs
        $plan = Invoke-DFWithFreshAvailability -Do {
            New-DFInstallPlan -Name @($todo.Keys | Sort-Object) -ToolDb $all -IsAvailable { param($r) $r -and (Test-DFToolFound -Tool $r) } 3>$null
        }
        foreach ($item in $plan.Items) {
            if (-not $todo.ContainsKey($item.Tool)) { continue }
            $how = if ($item.ProvidedBy) { "comes with $($item.ProvidedBy)" } else { "via $($item.Manager.name)" }
            Add-DFToolStatusDetail -Status $todo[$item.Tool] -Text "$(Get-DFNextCommand -For Missing -Name $item.Tool) will install it $how"
        }
        foreach ($gap in $plan.Gaps) { if ($todo.ContainsKey($gap.Tool)) { Add-DFToolStatusDetail -Status $todo[$gap.Tool] -Text "can't install yet: $($gap.Reason)" } }
    } catch {
        Write-Verbose "DotForge: couldn't work out how missing tools would install: $($_.Exception.Message)"
    }
}

function Test-DFNewSetupStep {
    <#
    .SYNOPSIS
        Whether this DotForge has setup steps this PC hasn't been through.
    .DESCRIPTION
        Compares two values and looks at nothing else. False when there is no
        record yet, or when a tool isn't set up: the load names Install-DFTool
        -Pending for that already.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param()
    $record = Get-DFMachineRecordState
    if (-not $record.Tools -or -not $record.Tools.Count) { return $false }
    if (@($script:DFSessionStatus.Values | Where-Object State -eq 'NotSetUp')) { return $false }
    $version = Get-DFSetupVersion
    [bool]$version -and $record.SetupVersion -ne $version
}
