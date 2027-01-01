#Requires -Version 7.2

function Invoke-DFInstallPlan {
    <#
    .SYNOPSIS
        Runs an install plan stage by stage and reports each tool's result.
    .DESCRIPTION
        For each stage, each manager batch:
          - a manager whose programs are only found once it has loaded
            (installs.foundAfterLoad) is loaded, if it isn't yet;
          - its feeds are added if missing (listed first, added once);
          - the batch runs as one command when the manager supports batch,
            else one command per tool;
          - the manager is asked first what it has (Get-DFPackageBefore): many
            answer "already installed" with exit code 0, and what was there
            before is yours, so it's never noted or uninstalled as DotForge's;
          - a batch with an Elevation runs the way it says (an elevator such
            as gsudo, Windows' sudo, or a separate admin window), or is
            reported as failed when no one can answer the admin prompt;
          - when a batch fails, each of its tools is re-checked: one bad id
            doesn't fail the tools that did install;
          - every command sees the location variables of its tools, its
            manager and the tools the manager requires
            (Get-DFInstallEnvironment); a feed command only the manager's.
        After the stage:
          - PATH is merged from the registry;
          - managers with installs.reactivate that installed something are
            re-activated (Register-DFTool -Name), so new runtimes reach PATH;
          - each tool is re-checked with no cached answer;
          - the record notes the file of each program this run installed (Save-DFProgramNote);
          - each installed tool in -Setup is set up, so the next stage's
            commands find it in its place.
        A tool in -Setup that can't be set up is uninstalled again (Failed), if this run installed it.
        A tool whose dependency failed, was skipped or couldn't be set up is skipped, naming it.
    .PARAMETER Plan
        From New-DFInstallPlan.
    .PARAMETER ToolDb
        Name -> tool record.
    .PARAMETER IsAvailable
        { param($record) } -> whether that tool is installed now.
    .PARAMETER ToolsPath
        Tools folder for re-activation. Default: the module's Tools/.
    .PARAMETER Setup
        Tools to set up once installed: name -> an object with Plan (a
        Get-DFToolSetupPlan result) and ChosenBy. Needs the Setup/ files loaded.
    .PARAMETER NotSetUp
        Tools on this PC whose own setup just failed: what they would install, or what needs them, is skipped.
    .OUTPUTS
        PSCustomObject[]: Tool, Result (Installed, Failed, Skipped, NotFound, NotSetUp), Detail.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject[]])]
    param(
        [Parameter(Mandatory)][pscustomobject]$Plan,
        [Parameter(Mandatory)][hashtable]$ToolDb,
        [Parameter(Mandatory)][scriptblock]$IsAvailable,
        [string]$ToolsPath,
        [hashtable]$Setup = @{},
        [AllowEmptyCollection()][string[]]$NotSetUp = @()
    )
    $pathArgs = if ($ToolsPath) { @{ ToolsPath = $ToolsPath } } else { @{} }
    $result = [ordered]@{}
    $set = { param($tool, $r, $d) $result[$tool] = [pscustomobject]@{ Tool = $tool; Result = $r; Detail = $d } }
    $badDep = {
        param($item)
        foreach ($d in $item.DependsOn) {
            if ($result.Contains($d) -and $result[$d].Result -in 'Failed', 'Skipped', 'NotFound', 'NotSetUp') { return $d }
        }
    }
    $skipFor = {
        param($d)
        $why = @{ Failed = 'failed'; Skipped = 'was skipped'; NotFound = "isn't found yet"; NotSetUp = "isn't set up" }[$result[$d].Result]
        "skipped: $d $why"
    }

    foreach ($stage in $Plan.Stages) {
        $reactivate = [System.Collections.Generic.List[string]]::new()
        $toSetUp = @(@($stage.Batches | ForEach-Object { $_.Items }) + @($stage.Provided) | Where-Object { $_ -and $Setup.ContainsKey($_.Tool) } | ForEach-Object { $_.Tool })
        $before = @{}
        foreach ($name in $toSetUp) { $before[$name] = Get-DFInstallerVariable -Tool $ToolDb[$name] }
        # Not through a manager whose launchers can't be followed: the program behind them can't be told.
        $notable = @($stage.Batches | Where-Object { -not $_.Block.launchers } | ForEach-Object { $_.Items } | Where-Object { $Setup.ContainsKey($_.Tool) } | ForEach-Object { $ToolDb[$_.Tool] })
        $programs = if ($notable) { Get-DFProgramBefore -Tool $notable }
        $earlier = @{}   # tool -> There, New or Unknown
        foreach ($batch in $stage.Batches) {
            $m = $batch.Manager
            $blk = $batch.Block
            $ready = @(foreach ($it in $batch.Items) {
                $d = & $badDep $it
                if ($d) { & $set $it.Tool 'Skipped' (& $skipFor $d) }
                elseif ($broken = @(@($m.name) + @(Get-DFRequiredTool -Tool $ToolDb[$it.Tool]) | Where-Object { $_ -in $NotSetUp })) { & $set $it.Tool 'Skipped' "skipped: $($broken[0]) isn't set up" }
                else { $it }
            })
            if (-not $ready) { continue }
            # pnpm stops while its folder isn't on PATH, and its script puts it there.
            if ($blk.foundAfterLoad -and -not (Test-DFToolActive $m.name)) { Register-DFTool -Name $m.name @pathArgs 3>$null }
            # Feeds first, each once, and only those the manager doesn't list yet.
            if ($blk.feeds) {
                $feedEnvironment = Get-DFInstallEnvironment -Manager $m -ToolDb $ToolDb -Setup $Setup
                $feeds = @($ready | Where-Object { $_.Ref.Feed } | ForEach-Object { $_.Ref.Feed } | Sort-Object name -Unique)
                if ($feeds) {
                    $listed = (Invoke-DFManagerCommand -Operation install -Manager $m -Argv (Expand-DFInstallArgv -Template $blk.feeds.list -Values @{}) -Environment $feedEnvironment).Output
                    $names = @($listed -split "`r?`n" | ForEach-Object { ($_.Trim() -split '\s+')[0] } | Where-Object { $_ })
                    foreach ($f in $feeds | Where-Object { $_.name -notin $names }) {
                        $r = Invoke-DFManagerCommand -Operation install -Manager $m -Argv (Expand-DFInstallArgv -Template $blk.feeds.add -Values @{ name = $f.name; url = $f.url }) -Environment $feedEnvironment
                        if ($r.ExitCode -ne 0) { Write-Warning "DotForge: could not add $($m.name) feed '$($f.name)' ($($f.url))." }
                    }
                }
            }
            $idOf = {
                param($it)
                @(Get-DFPackageListId -Id $it.Ref.Id -Feed ($it.Ref.Feed?.name) -Block $blk)[-1]
            }
            $environment = Get-DFInstallEnvironment -Tool @($ready | ForEach-Object { $ToolDb[$_.Tool] }) -Manager $m -ToolDb $ToolDb -Setup $Setup
            $had = Get-DFPackageBefore -Item $ready -Manager $m -Block $blk -ToolDb $ToolDb @pathArgs
            foreach ($it in $ready) { $earlier[$it.Tool] = $had[$it.Tool] }
            # Recorded first, so a run that is cut off here can be backed out.
            foreach ($it in $ready | Where-Object { $Setup.ContainsKey($_.Tool) -and $earlier[$_.Tool] -ne 'There' }) {
                try { Start-DFSetupUndo -Tool $ToolDb[$it.Tool] -Installed ([ordered]@{ manager = $m.name; source = $it.Source; id = $it.Ref.Id; feed = "$($it.Ref.Feed?.name)"; needs = @(if ($blk.foundAfterLoad) { $m.name }) }) }
                # You released it, or another shell works on it, since the plan was made.
                catch { & $set $it.Tool 'Skipped' "skipped: $($_.Exception.Message)" }
            }
            $ready = @($ready | Where-Object { -not $result.Contains($_.Tool) })
            if (-not $ready) { continue }
            # One call for the whole batch when the manager supports it, else one per tool.
            $ids = [string[]]@($ready | ForEach-Object { & $idOf $_ })
            $results = @(Invoke-DFManagerBatch -Operation install -Manager $m -Block $blk -Ids $ids -Options $ready[0].Ref.Options -Elevation $batch.Elevation -Environment $environment)
            $batched = $blk.batch -and $ready.Count -gt 1
            for ($n = 0; $n -lt $ready.Count; $n++) {
                $it = $ready[$n]; $r = $results[$n]
                $t = $ToolDb[$it.Tool]
                # A failed batch may still have installed some of its tools.
                $ok = $r.ExitCode -eq 0 -or ($batched -and $(if ($t.notBeside) { Get-DFNamedProgram -Tool $t } else { Test-DFToolFound -Tool $t -Force }))
                if ($ok -and $Setup.ContainsKey($it.Tool) -and $earlier[$it.Tool] -eq 'New') { Confirm-DFSetupInstall -Name $it.Tool }
                # Set-DFEntryInstalled notes this for what DotForge installed.
                elseif ($ok -and $Setup.ContainsKey($it.Tool)) { Set-DFSetupRunNeed -Name $it.Tool -Manager @(if ($blk.foundAfterLoad) { $m.name }) }
                if ($ok) {
                    $detail = switch ($earlier[$it.Tool]) {
                        'There' { "$($m.name) had it already" }
                        'Unknown' { "via $($m.name). It couldn't say first whether you had it, so DotForge doesn't count it as its own" }
                        default { "via $($m.name)$(if ($it.AvoidReason) { " ($($it.AvoidReason))" })" }
                    }
                    & $set $it.Tool 'Installed' $detail
                }
                else { & $set $it.Tool 'Failed' (Format-DFManagerFailure -Tool $it.Tool -Manager $m.name -Output $r.Output) }
            }
            if (@($results | Where-Object ExitCode -eq 0).Count -and $blk.reactivate -and -not $reactivate.Contains($m.name)) { $reactivate.Add($m.name) }
        }
        foreach ($p in $stage.Provided) {
            $d = & $badDep $p
            if ($d) { & $set $p.Tool 'Skipped' (& $skipFor $d) } else { & $set $p.Tool 'Installed' "comes with $($p.ProvidedBy)" }
        }

        Update-DFPathFromRegistry
        if ($reactivate.Count) { Register-DFTool -Name $reactivate.ToArray() @pathArgs 3>$null }
        foreach ($it in @($stage.Batches | ForEach-Object { $_.Items }) + @($stage.Provided)) {
            if (-not $it -or $result[$it.Tool].Result -ne 'Installed') { continue }
            $t = $ToolDb[$it.Tool]
            if ($t.notBeside) { if (Get-DFNamedProgram -Tool $t) { continue } }
            if ($t.notBeside -or -not (Test-DFToolFound -Tool $t -Force) -and -not (Find-DFUnlistedProgramFolder -Tool $t)) {
                # One that was there before wouldn't be found in a new shell either.
                & $set $it.Tool 'NotFound' $(if ($earlier[$it.Tool] -eq 'There') { "$($it.Source) had it already, and '$($t.executable)' isn't found. That installation may be damaged" } else { "installed, but '$($t.executable)' isn't found yet: open a new shell" })
            }
        }
        if ($programs) { Save-DFProgramNote -Tool @($notable | Where-Object { $result[$_.name].Result -eq 'Installed' -and $earlier[$_.name] -eq 'New' }) -Before $programs }
        foreach ($name in $toSetUp) {
            if ($result[$name].Result -ne 'Installed') { Clear-DFSetupUndo -Name $name; continue }
            $why = Invoke-DFInstalledToolSetup -Tool $ToolDb[$name] -Setup $Setup[$name] -Before $before[$name] -ToolDb $ToolDb @pathArgs
            if ($why.Uninstalled) { & $set $name 'Failed' "uninstalled again, because its setup failed: $($why.Reason)" }
            elseif ($why) { & $set $name 'NotSetUp' "installed, but not set up: $($why.Reason)" }
        }
    }
    @($result.Values)
}

function Get-DFPackageBefore {
    <#
    .SYNOPSIS
        Whether a package manager had some packages before it was asked to install them.
    .DESCRIPTION
        fnm and mise can't list a tool by its package. They count as New:
        DotForge has no command to uninstall with them, so nothing of yours can
        go because of it.
    .PARAMETER Item
        The batch's items: Tool, and Ref with Id and Feed.
    .PARAMETER Manager
        The manager's tool record.
    .PARAMETER Block
        Its installs block for the source.
    .PARAMETER ToolDb
        Every tool record.
    .PARAMETER ToolsPath
        Tools folder, when not the module's.
    .OUTPUTS
        System.Collections.Hashtable: tool -> There (it had the package), New, or Unknown (its list failed, or it has none).
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param([Parameter(Mandatory)][object[]]$Item, [Parameter(Mandatory)][pscustomobject]$Manager, [Parameter(Mandatory)][pscustomobject]$Block, [Parameter(Mandatory)][hashtable]$ToolDb, [string]$ToolsPath)
    $pathArgs = if ($ToolsPath) { @{ ToolsPath = $ToolsPath } } else { @{} }
    $before = @{}
    if (-not $Block.list) { foreach ($it in $Item) { $before[$it.Tool] = if ($Block.remove) { 'Unknown' } else { 'New' } }; return $before }
    Import-DFManagerOps -Manager $Manager @pathArgs
    $cache = @{}
    $listed = @(Get-DFManagerInstalled -Manager $Manager -Block $Block -Cache $cache -ToolDb $ToolDb | ForEach-Object { $_.Id })
    $failed = [bool](@($cache.Keys) -like '*|failed')
    foreach ($it in $Item) {
        $ids = @(Get-DFPackageListId -Id $it.Ref.Id -Feed ($it.Ref.Feed?.name) -Block $Block)
        $before[$it.Tool] = if (@($ids | Where-Object { $_ -in $listed })) { 'There' } elseif ($failed) { 'Unknown' } else { 'New' }
    }
    $before
}
