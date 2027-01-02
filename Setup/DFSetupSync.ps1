#Requires -Version 7.2

# Sync-DFTool's other half: the tools you took out of your config. Only -Prune offers to uninstall them.

function Get-DFSyncDropped {
    <#
    .SYNOPSIS
        The tools recorded as wanted by your config that it no longer asks for. Never one you released.
    .PARAMETER Selected
        The tools Tools asks for, +groups expanded, +manual and +managed included.
    .PARAMETER ToolDb
        Every tool record.
    .OUTPUTS
        System.String[].
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param([AllowEmptyCollection()][string[]]$Selected = @(), [Parameter(Mandatory)][hashtable]$ToolDb)
    $entries = (Get-DFMachineRecordState).Tools
    @(foreach ($name in $entries.Keys) { if ($entries[$name]['requestedBy'] -eq 'config' -and -not (Test-DFReleasedEntry -Entry $entries[$name]) -and $name -notin $Selected -and $ToolDb.ContainsKey($name)) { $name } }) | Sort-Object
}

function Get-DFPruneObstacle {
    <#
    .SYNOPSIS
        Why no tool may be offered for uninstall with the settings as they are, or nothing.
    .DESCRIPTION
        A mistake must not look like a tool you took out. And +manual and
        +managed only say what to load, not what this PC should have.
    .PARAMETER Config
        The tools that Tools names, itself or through a shipped group.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([AllowEmptyCollection()][string[]]$Config = @())
    $problem = @(Get-DFConfigProblem)
    if ($problem) { return "$($problem[0].Text -replace '(?<![.?!])$', '.') Correct that in your config first" }
    if (-not $Config) { 'Tools in your config names no tool, and no group other than +manual and +managed' }
}

function Get-DFSyncRemoval {
    <#
    .SYNOPSIS
        What -Prune does with each tool you took out of your config: uninstall it, or keep it. Changes nothing.
    .DESCRIPTION
        Uninstall only when the machine record says DotForge installed it, as
        which package, and the source still lists that same package. A package manager that still has
        packages is never uninstalled. A tool that another one on this PC
        needs stays, whether or not that one loads, and so does one whose
        package also holds a tool you use. One that isn't installed any more
        is left out.
    .PARAMETER Dropped
        Get-DFSyncDropped's result.
    .PARAMETER Wanted
        The tools that stay.
    .PARAMETER Using
        The package managers this run installs with.
    .PARAMETER ToolDb
        Every tool record.
    .PARAMETER IsAvailable
        See Get-DFInstallRequest.
    .PARAMETER ToolsPath
        Tools folder, when not the module's.
    .OUTPUTS
        pscustomobject per tool: Tool; Action (Uninstall or Keep); Reason; Plan (Get-DFUninstallPlan's result, for one to uninstall).
    #>
    [CmdletBinding()]
    param(
        [AllowEmptyCollection()][string[]]$Dropped = @(),
        [AllowEmptyCollection()][string[]]$Wanted = @(),
        [AllowEmptyCollection()][string[]]$Using = @(),
        [Parameter(Mandatory)][hashtable]$ToolDb,
        [Parameter(Mandatory)][scriptblock]$IsAvailable,
        [string]$ToolsPath
    )
    $pathArgs = if ($ToolsPath) { @{ ToolsPath = $ToolsPath } } else { @{} }
    $cache = @{}
    $lookup = New-DFInventoryLookup -ToolDb $ToolDb
    $rows = @(foreach ($name in $Dropped) {
        if (-not (& $IsAvailable $ToolDb[$name])) { continue }
        $row = [pscustomobject]@{ Tool = $name; Action = 'Keep'; Reason = "DotForge didn't install it"; Plan = $null }
        $row
        if ($name -in $Using) { $row.Reason = 'this run installs with it'; continue }
        $entry = Get-DFSetupEntry -Name $name
        $source = $entry['source']
        if (-not $source) { continue }
        $from = "DotForge installed it from $(Format-DFNotedPackage -Entry $entry)"
        if (Test-DFRunningProgram -Tool $ToolDb[$name]) { $row.Reason = 'DotForge runs in it'; continue }
        # An older note doesn't say which package. Today's record isn't asked: it may name another one.
        if (-not $entry['package']) { $row.Reason = "$from, but didn't note which package. To uninstall it: Remove-DFTool $name"; continue }
        $plan = Get-DFUninstallPlan -Tool $ToolDb[$name] -Lookup $lookup -Cache $cache @pathArgs
        if (-not $plan.Noted) { $row.Reason = "$from, but can't confirm that this is that copy"; continue }
        $packages = @(Get-DFManagerPackage -Manager $ToolDb[$name] -ToolDb $ToolDb @pathArgs)
        if ($packages) { $row.Reason = if ($packages -contains '?') { "can't tell which packages of its own it still has" } else { 'it still has packages of its own' }; continue }
        $shared = @(Get-DFSharedPackageTool -Tool $ToolDb[$name] -ToolDb $ToolDb -Source $source | Where-Object { Test-DFSharedPackageInUse -Tool $_ -Dropped $Dropped } | ForEach-Object { $_.name })
        if ($shared) { $row.Reason = "$($shared -join ', ') comes from the same package"; continue }
        $inUse = Get-DFInUseReason -Tool $ToolDb[$name] -Found $plan.Found -Operation remove
        if ($inUse) { $row.Reason = $inUse; continue }
        $answer = Get-DFUninstallAnswer -Plan $plan -For Prune
        if (-not $answer.Go) { $row.Reason = "$($answer.Text)$(if ((Get-DFUninstallAnswer -Plan $plan -For Remove).Go) { ". To uninstall it anyway: Remove-DFTool $name" })"; continue }
        $row.Action = 'Uninstall'
        $row.Plan = $plan
        $row.Reason = "$($plan.Found.Manager.name)'s $(Format-DFListedPackage -Package $plan.Found), which DotForge installed: $(Format-DFHomePath $plan.Program)$(if ($plan.Version) { " ($($plan.Version))" })"
    })
    # Loaded or not, a program on this PC may need one of them.
    $others = @(Get-DFToolOnPC -ToolDb $ToolDb -Without $Dropped)
    # Each answer can change another: a tool stays for one that stays.
    do {
        $changed = $false
        foreach ($row in $rows | Where-Object Action -eq 'Uninstall') {
            $going = @($rows | Where-Object { $_.Action -eq 'Uninstall' -and $_.Tool -ne $row.Tool } | ForEach-Object { $_.Tool })
            $staying = @(@($Wanted) + $others + @($rows.Tool) | Where-Object { $_ -notin $going -and $_ -ne $row.Tool })
            # With what those need in turn: a program from cargo needs rustup too.
            $needs = @(Get-DFToolDependent -Name $row.Tool -ToolDb $ToolDb -Active @(Get-DFToolWithNeed -Name $staying -ToolDb $ToolDb))
            if (-not $needs) { continue }
            $row.Action = 'Keep'
            $row.Reason = "$($needs -join ', ') $(if ($needs.Count -eq 1) { 'needs' } else { 'need' }) it"
            $changed = $true
        }
    } while ($changed)
    $rows
}

function Write-DFSyncRemoval {
    <#
    .SYNOPSIS
        Prints what -Prune does with the tools you took out of your config.
    .PARAMETER Removal
        Get-DFSyncRemoval's rows.
    .OUTPUTS
        None.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'The plan is console text shown before a question.')]
    [CmdletBinding()]
    param([AllowEmptyCollection()][object[]]$Removal = @())
    if (-not $Removal) { return }
    Write-Host '  No longer in Tools:'
    $width = ($Removal.Tool | Measure-Object -Property Length -Maximum).Maximum
    foreach ($row in $Removal) {
        $label = @{ Uninstall = 'uninstall'; Keep = 'keep' }[$row.Action]
        $color = if ($row.Action -eq 'Uninstall') { @{ ForegroundColor = 'Yellow' } } else { @{} }
        $goes = $row.Action -eq 'Uninstall'
        $git = if ($goes -and -not ${row}.Plan?.Others -and (Get-DFSetupEntry -Name $row.Tool)['gitRoles']) { '; puts back the git settings you had before it' }
        Write-Host ("  {0}  {1,-9} {2}{3}" -f $row.Tool.PadRight([int]$width), $label, $row.Reason, $git) @color
        if ($goes -and ${row}.Plan?.Others) { Write-Host "  $(' ' * [int]$width)             $(Format-DFUninstallStay -Plan $row.Plan)" }
    }
}

function Write-DFSyncDropped {
    <#
    .SYNOPSIS
        Names the tools you took out of your config that DotForge installed and that are still here, and the command that can uninstall them.
    .DESCRIPTION
        Says nothing about one that another tool still loads or needs. Whether
        each can be uninstalled is -Prune's to say: that takes asking the
        package managers.
    .PARAMETER Dropped
        Get-DFSyncDropped's result.
    .PARAMETER Loaded
        The tools a new shell loads.
    .PARAMETER ToolDb
        Every tool record.
    .PARAMETER IsAvailable
        See Get-DFInstallRequest.
    .OUTPUTS
        None.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'Advice for the person who ran the command, not output for a script.')]
    [CmdletBinding()]
    param(
        [AllowEmptyCollection()][string[]]$Dropped = @(),
        [AllowEmptyCollection()][string[]]$Loaded = @(),
        [Parameter(Mandatory)][hashtable]$ToolDb,
        [Parameter(Mandatory)][scriptblock]$IsAvailable
    )
    $here = @($Dropped | Where-Object { $_ -notin $Loaded -and (Get-DFSetupEntry -Name $_)['source'] -and (& $IsAvailable $ToolDb[$_]) })
    if (-not $here) { return }
    $needed = @(Get-DFToolWithNeed -Name @(Get-DFToolOnPC -ToolDb $ToolDb -Without $here) -ToolDb $ToolDb)
    $here = @($here | Where-Object { $_ -notin $needed })
    if ($here) { Write-Host "  No longer in Tools, still installed: $($here -join ', '). Sync-DFTool -Prune says $(if ($here.Count -eq 1) { 'whether it' } else { 'which of them' }) can be uninstalled, and asks first." }
}

function Get-DFSyncGitRelease {
    <#
    .SYNOPSIS
        The tools whose git settings your config no longer asks for, and that this run doesn't set up: it puts back the settings you had before them.
    .DESCRIPTION
        None while the config has a mistake in it: a misspelled role must not
        look like a choice. Setting a tool up does this for the ones in the run.
    .PARAMETER Planned
        The tools this run covers.
    .PARAMETER ToolDb
        Every tool record.
    .OUTPUTS
        System.String[].
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param([AllowEmptyCollection()][string[]]$Planned = @(), [Parameter(Mandatory)][hashtable]$ToolDb)
    $holders = @(Get-DFGitRoleHolder | Where-Object { $_.Tool -notin $Planned -and $ToolDb.ContainsKey($_.Tool) })
    if (-not $holders -or @(Get-DFConfigProblem)) { return }
    $defaults = Get-DFConfig Defaults -Default @{}
    $skip = @(Get-DFConfig SkipSetup)
    @($holders | Where-Object { -not $defaults[$_.Role] -and $_.Tool -notin $skip } | ForEach-Object { $_.Tool }) | Select-Object -Unique
}
