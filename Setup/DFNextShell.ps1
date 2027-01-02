#Requires -Version 7.2

# What a new shell would load, and why. It's worked out from the config as it is now, with the functions a new shell uses, and this shell stays as it is.
# See docs/superpowers/specs/2026-12-31-tool-status-design.md (V6, V11).

function Get-DFNextShell {
    <#
    .SYNOPSIS
        The tools a new shell asks for, and every reason for each.
    .DESCRIPTION
        Reads the config file into a copy of its own, unless this shell's
        settings were passed to Start-DFSession -Config: then those count.
    .PARAMETER ToolsPath
        Tools folder. Default: the module's Tools/.
    .OUTPUTS
        pscustomobject: Problem (New-DFConfigProblem's result when nobody can know which tools you want; $null otherwise); Mistakes (the ones a new
        shell works around); Tools (name -> its reasons, without regard to case); Icons (the NerdFont setting; $null when a new shell looks for a font);
        Config (its settings; $null when there are none).
        Without a config file, Tools is empty and Problem is $null: nothing is asked for.
    #>
    [CmdletBinding()]
    param([string]$ToolsPath)
    $pathArgs = if ($ToolsPath) { @{ ToolsPath = $ToolsPath } } else { @{} }
    $settings = Read-DFNextConfig
    $next = [pscustomobject]@{ Problem = $null; Mistakes = @(); Icons = $null; Config = $settings.Config; Tools = [System.Collections.Generic.Dictionary[string, string[]]]::new([StringComparer]::OrdinalIgnoreCase) }
    $next.Problem = $settings.Problem
    if (-not $settings.Config) { return $next }
    $next.Icons = $settings.Config['NerdFont']

    $known = @(Get-DFToolNames @pathArgs)
    $next.Mistakes = @(Get-DFConfigMistake -Config $settings.Config -KnownTools $known -NoDefaults:$settings.NoDefaults)
    # Its warnings are about the mistakes that are in the list already. (With 3>$null, they'd still be in a caller's -WarningVariable.)
    $request = @(Get-DFSessionRequest -KnownTools $known -Config $settings.Config 3>&1 | Where-Object { $_ -isnot [System.Management.Automation.WarningRecord] })
    $names = @(Get-DFLoadName -Request $request -Config $settings.Config @pathArgs)
    if (-not $names) { return $next }
    $asked = Get-DFAskedReason -Config $settings.Config -Name @($request | Where-Object { -not $_.Excluded } | ForEach-Object { $_.Name })
    $needed = Get-DFNeededReason -Name $names -Asked @($asked.Keys) @pathArgs
    foreach ($name in $names) { $next.Tools[$name] = [string[]]@(@($asked[$name]) + @($needed[$name]) | Where-Object { $_ }) }
    $next
}

function Read-DFNextConfig {
    <#
    .SYNOPSIS
        The settings a new shell starts with.
    .OUTPUTS
        pscustomobject: Config ($null when there are none); Problem (New-DFConfigProblem's result; $null without a config file); NoDefaults (see Get-DFConfigMistake).
    #>
    [CmdletBinding()]
    param()
    if ($script:DFSessionConfigured -and -not $script:DFConfigFromFile) {
        return [pscustomobject]@{ Config = $(if (-not $script:DFConfigProblem) { $script:DFSessionConfig }); Problem = $script:DFConfigProblem; NoDefaults = $script:DFDefaultsMistake }
    }
    $read = Read-DFConfigFile
    $problem = if ($read.Problem) { $read.Problem } else { Get-DFToolsProblem -Config $read.Config -Where (Format-DFHomePath (Get-DFConfigFilePath)) }
    [pscustomobject]@{ Config = $(if (-not $problem) { $read.Config }); Problem = $(if (${problem}?.Kind -ne 'NoFile') { $problem }); NoDefaults = $false }
}

function Get-DFAskedReason {
    <#
    .SYNOPSIS
        What in Tools asks for each tool: 'Tools' for its own name, then the groups, in the order of the list.
    .PARAMETER Config
        The settings.
    .PARAMETER Name
        The tools the settings ask for.
    .OUTPUTS
        System.Collections.Hashtable: name -> reasons.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Config, [AllowEmptyCollection()][string[]]$Name = @())
    $reasons = @{}
    foreach ($item in $Name) { $reasons[$item] = @() }
    $groups = Get-DFGroupDb; $fromRecord = Get-DFRecordGroup
    $entries = [string[]]@($Config['Tools'] ?? '+manual' | Where-Object { $_ })
    foreach ($entry in @($entries | Where-Object { -not $_.StartsWith('+') }) + @($entries | Where-Object { $_.StartsWith('+') })) {
        $members = if (Test-DFRecordGroup $entry) { $fromRecord[$entry.Substring(1)].Tools } else { Expand-DFGroupEntry -Entry $entry -GroupDb $groups }
        $why = if ($entry.StartsWith('+')) { $entry } else { 'Tools' }
        foreach ($item in $members) { if ($reasons.ContainsKey($item) -and $why -notin $reasons[$item]) { $reasons[$item] += $why } }
    }
    $reasons
}

function Get-DFNeededReason {
    <#
    .SYNOPSIS
        For each tool, the ones that need it: they require it, are only found with it, or it finishes their setup.
    .DESCRIPTION
        Only one that would load without the tool counts. fnm brings its own
        node along, and that node is only found with fnm: neither is a reason
        for the other when only fnm is in Tools.
    .PARAMETER Name
        Every tool a new shell loads.
    .PARAMETER Asked
        The ones your settings ask for themselves.
    .PARAMETER ToolsPath
        Tools folder. Default: the module's Tools/.
    .OUTPUTS
        System.Collections.Hashtable: name -> reasons.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param([Parameter(Mandatory)][string[]]$Name, [AllowEmptyCollection()][string[]]$Asked = @(), [string]$ToolsPath)
    $pathArgs = if ($ToolsPath) { @{ ToolsPath = $ToolsPath } } else { @{} }
    $toolDb = Import-DFToolDb -Name $Name @pathArgs
    $brings = @{}   # tool -> the tools it makes a shell load
    foreach ($tool in $toolDb.Values) {
        $required = @(Get-DFRequiredTool -Tool $tool)
        $others = @($required + @(Get-DFToolNeed -Name $tool.name) + @(if ($tool.verify) { Get-DFFinishTool -Tool $tool }) | Where-Object { $_ -in $Name } | Select-Object -Unique)
        if ($others) { $brings[$tool.name] = $others }
    }
    $reasons = @{}
    foreach ($needed in @($brings.Values | ForEach-Object { $_ } | Select-Object -Unique)) {
        $without = Get-DFReachedTool -From @($Asked | Where-Object { $_ -ne $needed }) -Link $brings -Without $needed
        $reasons[$needed] = @($brings.Keys | Where-Object { $needed -in $brings[$_] -and $_ -in $without } | Sort-Object | ForEach-Object { "needed by $_" })
    }
    $reasons
}

function Get-DFReachedTool {
    <#
    .SYNOPSIS
        Tools, and all that those bring along, without going through one of them.
    .PARAMETER From
        The tools to start from.
    .PARAMETER Link
        Name -> the tools it brings along.
    .PARAMETER Without
        The tool to leave out.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([AllowEmptyCollection()][string[]]$From = @(), [Parameter(Mandatory)][hashtable]$Link, [Parameter(Mandatory)][string]$Without)
    $reached = [System.Collections.Generic.List[string]]::new($From)
    for ($i = 0; $i -lt $reached.Count; $i++) { foreach ($next in $Link[$reached[$i]]) { if ($next -ne $Without -and $next -notin $reached) { $reached.Add($next) } } }
    $reached
}

function Get-DFNextObstacle {
    <#
    .SYNOPSIS
        What keeps a new shell that asks for a tool from loading it, apart from the program itself being gone.
    .DESCRIPTION
        The checks a load makes, in its order: the tool's own setup, a Nerd Font
        for a tool that only draws icons, and the tools it requires.
    .PARAMETER Tool
        The tool record.
    .PARAMETER Lookup
        New-DFStatusLookup's result.
    .PARAMETER Seen
        The tools this was asked for on the way here: two can require each other.
    .OUTPUTS
        System.String: the rest of a sentence that starts with "a new shell will ask for it, and "; empty when nothing does.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [Parameter(Mandatory)][pscustomobject]$Lookup, [string[]]$Seen = @())
    $held = Get-DFNextHold -Tool $Tool
    if ($held) { return $held.Detail }
    if ($Tool.nerdFont -eq 'required' -and -not ($Lookup.Next.Icons ?? (Test-DFNerdFontPresent))) { return 'leave it out, because icons are off (see NerdFont)' }
    foreach ($name in @(Get-DFRequiredTool -Tool $Tool)) {
        $needed = $Lookup.ToolDb[$name]
        if (-not $needed -or $name -in $Seen) { continue }
        if (-not $Lookup.Next.Tools.ContainsKey($name)) { return "it needs $name, which your settings leave out" }
        $here = Get-DFToolInventory -Tool $needed -ToolDb $Lookup.ToolDb -Lookup $Lookup.Here
        if ($here.Because -eq 'Hidden' -and -not $here.By) { return "it needs $name, and a new shell can't find that, because its folder isn't on PATH" }
        if ($here.Installed -eq $false) { return "it needs $name, which isn't installed: $(Get-DFNextCommand -For Missing -Name $name)" }
        if ((Get-DFNextHold -Tool $needed)?.Kind -eq 'Released') { return "it needs $name, which you released" }
        if (Get-DFNextObstacle -Tool $needed -Lookup $Lookup -Seen ($Seen + $Tool.name)) { return "it needs $name, which won't load" }
    }
    ''
}

function Format-DFNextObstacle {
    <#
    .SYNOPSIS
        Get-DFNextObstacle's answer as the rest of a sentence that starts with "a new shell will".
    .PARAMETER Obstacle
        Its answer.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Obstacle)
    if ($Obstacle.StartsWith('leave ')) { $Obstacle } else { "ask for it, and $Obstacle" }
}

function Get-DFToolsPlace {
    <#
    .SYNOPSIS
        Where your settings come from, and so where Tools is changed.
    .OUTPUTS
        pscustomobject: Kind (NoFile: there are no settings yet, Session: passed to Start-DFSession, File); Text.
    #>
    [CmdletBinding()]
    param()
    $file = Format-DFHomePath (Get-DFConfigFilePath)
    if (${script:DFConfigProblem}?.Kind -eq 'NoFile') { return [pscustomobject]@{ Kind = 'NoFile'; Text = $file } }
    if ($script:DFSessionConfigured -and -not $script:DFConfigFromFile) { return [pscustomobject]@{ Kind = 'Session'; Text = 'the settings you pass to Start-DFSession' } }
    [pscustomobject]@{ Kind = 'File'; Text = $file }
}

function Get-DFNextHold {
    <#
    .SYNOPSIS
        Why a load would leave a tool alone that is installed: you released it, it isn't set up, its setup failed, you chose to skip it, or the installation it used was uninstalled.
    .PARAMETER Tool
        The tool record.
    .OUTPUTS
        pscustomobject: State (Released, NotSetUp, Skipped or NeedsAdoption); Kind (Released, Skipped, Stayed, Failed or Open: never set up); Detail (the rest of a sentence about the tool, with what to do);
        Download (its setup needs one); Command (the one that sets it up). Nothing when it wouldn't.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool)
    $held = (Get-DFHeldTool -Records @($Tool) -ToolsPath $script:DFSessionToolsPath)[$Tool.name]
    if (-not $held) { return }
    $download = [bool](Get-DFSetupDownload -Tool $Tool)
    $command = Get-DFNextCommand -For NotSetUp -Name $Tool.name -Download:$download
    $kind = if ($held.State -in 'Skipped', 'Released') { $held.State } elseif ($held.State -eq 'NeedsAdoption') { 'Stayed' } elseif ($held.Failed) { 'Failed' } else { 'Open' }
    $detail = switch ($kind) {
        'Skipped' { "it's left alone, as you chose. To adopt it with your existing configuration: $(Get-DFNextCommand -For Skipped -Name $Tool.name)" }
        { $_ -in 'Stayed', 'Released' } { $held.Detail }
        { $_ -eq 'Failed' -and $held.Failed.StartsWith('releasing') } { $held.Detail; break }
        'Failed' { "$(if ($held.Failed.StartsWith("couldn't")) { 'its setup ' })$($held.Failed): $command tries again" }
        default { "it isn't set up: $command" }
    }
    [pscustomobject]@{ State = $held.State; Kind = $kind; Detail = $detail; Download = $download; Command = $command }
}
