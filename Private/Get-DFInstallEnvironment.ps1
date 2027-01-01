#Requires -Version 7.2

function Get-DFInstallEnvironment {
    <#
    .SYNOPSIS
        Returns the location variables a package-manager command should see: its tools', its manager's, and those of the tools the manager requires.
    .DESCRIPTION
        An installer that reads a tool's location variables (rustup reads
        RUSTUP_HOME and CARGO_HOME) writes to its default folder unless they
        are set while it runs. The variables come, in this order, from:
          - each -Tool's xdg.vars (the tools being installed, updated or removed);
          - the -Manager's xdg.vars;
          - the xdg.vars of every tool the manager requires, following the
            chain (cargo -> rustup). Only tool references are followed: a
            role: requirement orders, it never names one tool. A name with no
            record is skipped.
        Only tools DotForge points at the XDG folders count: those in -Setup,
        those whose choice the machine record holds, and those this session
        requested, Active or Missing (not yet installed). A tool
        in Conflict or skipped keeps its data where the user has it, and one
        nobody requested isn't relocated, so a cargo whose rustup lives in
        ~\.rustup isn't pointed at an empty folder. A variable set
        outside DotForge to another place is left as it is. Only records whose xdg.method is env count, as at registration
        (Set-DFToolXdgConfig), and only xdg.vars: the env map holds flags and
        themes, which an installer doesn't need. When two sources name the
        same variable with different values, the later one wins (the manager
        and its runtimes run the command), with a verbose message.
        Invoke-DFManagerCommand -Environment applies the result.
    .PARAMETER Tool
        The tool records the command acts on; empty for a feed command.
    .PARAMETER Manager
        The manager's tool record.
    .PARAMETER ToolDb
        Name -> tool record, for the manager's requires chain.
    .PARAMETER Setup
        The tools this run sets up: name -> an object whose Plan is a
        Get-DFToolSetupPlan result. Its links decide which variables stay unset.
    .OUTPUTS
        System.Collections.Specialized.OrderedDictionary: variable -> expanded value.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [AllowEmptyCollection()][pscustomobject[]]$Tool = @(),
        [Parameter(Mandatory)][pscustomobject]$Manager,
        [Parameter(Mandatory)][hashtable]$ToolDb,
        [hashtable]$Setup = @{}
    )
    $sources = [System.Collections.Generic.List[pscustomobject]]::new()
    foreach ($record in $Tool) { if ($record) { $sources.Add($record) } }
    $sources.Add($Manager)
    # The manager's requires chain, breadth first; the visited set ends a cycle.
    $visited = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $null = $visited.Add($Manager.name)
    $queue = [System.Collections.Generic.Queue[pscustomobject]]::new()
    $queue.Enqueue($Manager)
    while ($queue.Count) {
        foreach ($entry in @($queue.Dequeue().requires)) {
            $reference = ConvertFrom-DFToolReference -Reference $entry
            if (-not $reference -or $reference.Kind -ne 'Tool' -or -not $visited.Add($reference.Name)) { continue }
            $required = $ToolDb[$reference.Name]
            if (-not $required) { continue }
            $sources.Add($required)
            $queue.Enqueue($required)
        }
    }

    $environment = [ordered]@{}
    $from = @{}
    foreach ($source in $sources) {
        if ($source.xdg.method -ne 'env') { continue }
        $placement = Get-DFInstallPlacement -Name $source.name -Setup $Setup
        if (-not $placement.Relocated) { continue }
        foreach ($var in @($source.xdg.vars?.PSObject.Properties)) {
            if (-not $var -or $var.Name -in $placement.Linked) { continue }
            $value = Expand-DFXdgPath $var.Value
            if (Test-DFEnvSetOutside -Name $var.Name -Value $value) { continue }
            if ($environment.Contains($var.Name) -and $environment[$var.Name] -ne $value) {
                Write-Verbose "DotForge: $($var.Name) from $($source.name) ($value) replaces the one from $($from[$var.Name]) ($($environment[$var.Name])) for this command."
            }
            $environment[$var.Name] = $value
            $from[$var.Name] = $source.name
        }
    }
    $environment
}

function Get-DFInstallPlacement {
    <#
    .SYNOPSIS
        Whether DotForge points a tool at the XDG folders, and which of its variables stay unset because their location links to existing data.
    .PARAMETER Name
        The tool.
    .PARAMETER Setup
        Get-DFInstallEnvironment's Setup.
    .OUTPUTS
        pscustomobject: Relocated, Linked (variable names).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Name, [hashtable]$Setup = @{})
    $links = @()
    $relocated = $true
    $tools = (Get-DFMachineRecordState).Tools
    $entry = if ($tools -and $tools.ContainsKey($Name)) { $tools[$Name] }
    $owned = if ($entry) { Get-DFEntryOwnership -Entry $entry }
    if ($Setup.ContainsKey($Name)) { $links = @($Setup[$Name].Plan.Links) + @($Setup[$Name].Plan.InPlace) }
    elseif ($entry -and $entry['state'] -eq 'skipped') { $relocated = $false }
    elseif ($owned) { if ($owned.how -eq 'linked') { $links = @($owned.links) } }
    else {
        $status = $script:DFSessionStatus
        $relocated = [bool]($status -and $status.Contains($Name) -and $status[$Name].State -in 'Active', 'Missing')
    }
    # The session's own links too: one that couldn't be recorded still keeps its variable unset.
    $linked = @(@($links | ForEach-Object { $_.key }) + @(Get-DFToolLinkedVar -Name $Name) | Where-Object { $_ })
    [pscustomobject]@{ Relocated = $relocated; Linked = [string[]]$linked }
}
