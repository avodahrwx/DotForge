#Requires -Version 7.2

# What Get-DFToolStatus shows beside the load's own result: five facts, why a new shell loads a tool, who installed it, and where it is.
# Everything here works on copies, so neither looking nor a script that changes what it got changes this shell.
# See docs/superpowers/specs/2026-12-31-tool-status-design.md.

function New-DFStatusLookup {
    <#
    .SYNOPSIS
        What every tool's facts are read from: the tool records, the machine record, and what a new shell loads.
    .OUTPUTS
        pscustomobject: ToolDb; Here (New-DFInventoryLookup's result: one look at this PC for every row); Entries ($null when the machine record can't be read); SetUp (the tools DotForge set up); Next (Get-DFNextShell's result);
        Unsure (the tools whose program could be another tool's: Add-DFStatusProgram fills it); Hidden (the installed ones that this shell doesn't find, and that can't be adopted from it: the same); Profile (Get-DFProfileUse's result, once a released tool needs it).
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Makes an object, changes nothing.')]
    [CmdletBinding()]
    param([string]$ToolsPath = $script:DFSessionToolsPath)
    $pathArgs = if ($ToolsPath) { @{ ToolsPath = $ToolsPath } } else { @{} }
    $toolDb = Import-DFToolDb @pathArgs
    [pscustomobject]@{
        ToolDb  = $toolDb
        Here    = New-DFInventoryLookup -ToolDb $toolDb
        Entries = (Get-DFMachineRecordState).Tools
        SetUp   = [System.Collections.Generic.HashSet[string]]::new([string[]]@(Get-DFManagedTool), [StringComparer]::OrdinalIgnoreCase)
        Next    = Get-DFNextShell @pathArgs
        Unsure  = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
        Hidden  = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
        Profile = $null
    }
}

function Write-DFStatusWarning {
    <#
    .SYNOPSIS
        Says once what keeps facts from being known, and what is wrong in the config.
    .PARAMETER Lookup
        New-DFStatusLookup's result.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Lookup)
    if ($Lookup.Next.Problem) { Write-Warning (Format-DFConfigProblem -Problem $Lookup.Next.Problem -Result "can't tell what a new shell loads" -Then 'ask again') }
    foreach ($mistake in $Lookup.Next.Mistakes) { Write-Warning "DotForge: $($mistake.Text -replace '(?<![.?!])$', '.')" }
    if ($null -eq $Lookup.Entries) { Write-Warning "DotForge: can't tell which tools are set up: $(Get-DFMachineRecordError)." }
}

function Resolve-DFStatusName {
    <#
    .SYNOPSIS
        The tools that were named, each once, in that order and as DotForge spells them. A +group stands for its tools. Warns about one it doesn't know.
    .PARAMETER Name
        Names and +groups.
    .PARAMETER Lookup
        New-DFStatusLookup's result.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][AllowEmptyString()][string[]]$Name, [Parameter(Mandatory)][pscustomobject]$Lookup)
    $known = [System.Collections.Generic.Dictionary[string, string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($tool in @($Lookup.ToolDb.Keys) + @(if ($script:DFSessionStatus) { $script:DFSessionStatus.Keys })) { $known[$tool] = $tool }
    $seen = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $asked = foreach ($item in $Name) {
        if ($item -like '+*') { Resolve-DFRequestedTools -Tools $item -GroupDb (Get-DFGroupDb) -RecordGroup (Get-DFRecordGroup) -KnownTools ([string[]]$known.Values) -Source 'Get-DFToolStatus' | ForEach-Object { $_.Name } } else { $item }
    }
    foreach ($item in $asked) {
        if (-not $item -or -not $seen.Add($item)) { continue }
        if ($known.ContainsKey($item)) { $known[$item]; continue }
        $like = Get-DFFieldSuggestion -Name $item -Known ([string[]]$known.Values)
        Write-Warning "DotForge: there's no tool named '$item'$(if ($like) { ". Did you mean '$like'?" } else { '. Get-DFToolStatus -All lists them.' })"
    }
}

function New-DFStatusRow {
    <#
    .SYNOPSIS
        One tool's status as a copy, with what the record, the config and this shell say about it.
    .PARAMETER Name
        The tool.
    .PARAMETER Lookup
        New-DFStatusLookup's result.
    .OUTPUTS
        DotForge.ToolStatus, without Installed, Available and Path.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Makes an object, changes nothing.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Name, [Parameter(Mandatory)][pscustomobject]$Lookup)
    $known = if ($script:DFSessionStatus -and $script:DFSessionStatus.Contains($Name)) { $script:DFSessionStatus[$Name] }
    $row = if ($known) { New-DFToolStatus -Name $known.Name -State $known.State -RequestedBy $known.RequestedBy -Detail $known.DetailItems.ToArray() } else { New-DFToolStatus -Name $Name -State Inactive }
    if ($known) {
        $row.Roles = [string[]]@($known.Roles)
        $row.NeedsAction = $known.NeedsAction
        $row.Warned = $known.Warned
        foreach ($more in 'FallbackTool', 'FallbackRole') { if ($known.PSObject.Properties[$more]) { $row | Add-Member -NotePropertyName $more -NotePropertyValue $known.$more } }
    }
    $row.Loaded = Test-DFToolActive $Name
    # What to do about it depends on the config and the program as they are now.
    if ($row.State -eq 'Released') { $row.DetailItems.Clear() }
    if ($null -ne $Lookup.Entries) { $row.Managed = $Lookup.SetUp.Contains($Name); $row.Source = "$($Lookup.Entries[$Name]?['source'])" }
    if (-not $Lookup.Next.Problem) {
        $reasons = $null
        $row.Enabled = $Lookup.Next.Tools.TryGetValue($Name, [ref]$reasons)
        $row.Reasons = [string[]]@($reasons | Where-Object { $_ })
    }
    $row
}

function Add-DFStatusProgram {
    <#
    .SYNOPSIS
        Fills in whether each tool is installed, whether this shell finds it, and where it is. Returns why, for the ones where there is something to say.
    .PARAMETER Row
        New-DFStatusRow's objects.
    .PARAMETER Lookup
        New-DFStatusLookup's result.
    .OUTPUTS
        System.Collections.Hashtable: name -> why.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param([AllowEmptyCollection()][object[]]$Row = @(), [Parameter(Mandatory)][pscustomobject]$Lookup)
    $why = @{}
    $tools = @($Row | ForEach-Object { $Lookup.ToolDb[$_.Name] } | Where-Object { $_ })
    $found = @{}
    foreach ($answer in Get-DFToolInventory -Tool $tools -ToolDb $Lookup.ToolDb -Lookup $Lookup.Here) { $found[$answer.Name] = $answer }
    foreach ($item in $Row) {
        $answer = $found[$item.Name]
        if (-not $answer) { $why[$item.Name] = "can't tell whether it's installed without its tool record"; continue }
        $item.Installed = $answer.Installed; $item.Available = $answer.Available; $item.Path = $answer.Path
        if ($answer.Why) { $why[$item.Name] = $answer.Why }
        if ($answer.Because -in 'Hidden', 'NewShell') { $null = $Lookup.Hidden.Add($item.Name) }
        if ($answer.Because -eq 'Shared') {
            $null = $Lookup.Unsure.Add($item.Name)
            for ($i = 0; $i -lt $item.DetailItems.Count; $i++) { $item.DetailItems[$i] = Format-DFUnsureLine -Text $item.DetailItems[$i] -Name $item.Name }
        }
        # What a load or an uninstall said is from before, too, when the one that stayed is gone as well.
        if ($item.State -eq 'NeedsAdoption' -and $answer.Installed -eq $false) { $item.DetailItems.Clear() }
        # What the load said is from before: it's here now, or nobody can tell.
        if ($item.State -eq 'Missing' -and $answer.Installed -ne $false) { $null = $item.DetailItems.Remove("'$($Lookup.ToolDb[$item.Name].executable)' is not installed") }
    }
    $why
}

function Add-DFStatusInstallation {
    <#
    .SYNOPSIS
        Fills in each tool's Installations. Returns which tools are certainly here more than once, and where there may be more.
    .PARAMETER Row
        New-DFStatusRow's objects.
    .PARAMETER Lookup
        New-DFStatusLookup's result.
    .OUTPUTS
        pscustomobject: Several (the names of those tools); Why (name -> the places that can't be looked in, as sentences); Root and Folder (those places, for all tools together).
    #>
    [CmdletBinding()]
    param([AllowEmptyCollection()][object[]]$Row = @(), [Parameter(Mandatory)][pscustomobject]$Lookup)
    $result = [pscustomobject]@{ Several = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase); Why = @{}; Root = @(); Folder = @() }
    foreach ($item in $Row) {
        $tool = $Lookup.ToolDb[$item.Name]
        if (-not $tool) { continue }
        $found = Get-DFInstallation -Tool $tool -Lookup $Lookup.Here
        $item.Installations = $found.Installations
        if ($found.Several) { $null = $result.Several.Add($item.Name) }
        $result.Why[$item.Name] = $found.Why
        $result.Root += $found.Blind.Root; $result.Folder += $found.Blind.Folder
    }
    $result.Root = [string[]]@($result.Root | Select-Object -Unique); $result.Folder = [string[]]@($result.Folder | Select-Object -Unique)
    $result
}

function Write-DFInstallationWarning {
    <#
    .SYNOPSIS
        Says once where there may be more installations, and of a tool you named that it isn't certain that it has none.
    .PARAMETER Found
        Add-DFStatusInstallation's result.
    .PARAMETER Row
        The tools you named, with their facts.
    .PARAMETER Why
        Add-DFStatusProgram's result.
    .PARAMETER None
        Also name the tools that certainly have none: you asked for their installations, and would see nothing.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Found, [AllowEmptyCollection()][object[]]$Row = @(), [hashtable]$Why = @{}, [switch]$None)
    $places = @(Get-DFLostPlaceText -Root $Found.Root -Folder $Found.Folder -Start 'there may be more installations')
    if ($places) { Write-Warning "DotForge: $($places -join '; ')." }
    foreach ($item in $Row) {
        # That place is in the first warning.
        if ($item.Installations.Count -or $null -ne $item.Installed -or $Found.Why[$item.Name]) { continue }
        Write-Warning "DotForge: no installation of $($item.Name) was found, and that isn't certain$(if ($Why[$item.Name]) { ": $($Why[$item.Name])" })."
    }
    $gone = @(if ($None) { $Row | Where-Object { $_.Installed -eq $false -and -not $_.Installations.Count } | ForEach-Object { $_.Name } | Sort-Object })
    if ($gone) { Write-Warning "DotForge: no installation of $(Join-DFNameList -Name $gone) was found." }
}

function Get-DFStatusLine {
    <#
    .SYNOPSIS
        What Detail says about a tool's facts: each line only when it's true, and when the facts alone don't say it.
    .PARAMETER Row
        The tool's status, with its facts.
    .PARAMETER Lookup
        New-DFStatusLookup's result.
    .PARAMETER Why
        What Get-DFToolInventory had to say, if anything.
    .PARAMETER Single
        It's the only tool that was asked for: also say who installed it.
    .PARAMETER Released
        The list is of the tools you released: also say what you can do about each.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Row, [Parameter(Mandatory)][pscustomobject]$Lookup, [string]$Why, [switch]$Single, [switch]$Released)
    $tool = $Lookup.ToolDb[$Row.Name]
    $gone = $Row.Installed -eq $false
    if (Test-DFReleasedEntry -Entry $Lookup.Entries?[$Row.Name]) {
        if ($Why) { $Why }
        Get-DFReleasedLine -Row $Row -Lookup $Lookup -Full:($Single -or $Released)
        return
    }
    if ($Single -and $Row.Source -and -not $gone) { "DotForge installed it from $(Format-DFNotedPackage -Entry $Lookup.Entries[$Row.Name])" }
    if ($Why) { $Why }
    $used = $Row.Installations | Where-Object { $_.InUse }; $first = $Row.Installations | Where-Object { $_.Resolved }
    if ($Row.Available -and $used -and $first -and $used.Path -ne $first.Path) { "this shell finds $(Format-DFHomePath $first.Path), and DotForge uses $(Format-DFHomePath $used.Path)" }
    # A reason means that another program with this name is here: the load may have taken that one for it.
    if ($gone -and $Row.Loaded) { if ($Why) { 'this shell loaded it all the same' } else { 'this shell loaded it, and its program is gone' } }
    elseif ($gone -and $Row.Managed -and $Row.State -in 'Inactive', 'NeedsAdoption') { 'it was set up here, and its program is gone' }

    if ($Row.State -eq 'Missing' -and $Row.Installed -and $Row.Available) { "this shell didn't find it when it loaded its tools, and a new one will" }
    # Its folder is one the record names, and setting it up notes that the program is there.
    elseif ($Row.State -eq 'Missing' -and $Row.Installed -and $Row.Available -eq $false -and $tool.programFolders) { "$(Get-DFNextCommand -For NotSetUp -Name $Row.Name) makes new shells find it there" }

    if ($Row.Loaded -and $Row.Enabled -eq $false) { "a new shell won't load it" }
    elseif (-not $Row.Loaded -and $Row.Enabled -eq $false -and $Row.State -notin 'Inactive', 'Excluded', 'Released') { "a new shell won't ask for it" }

    # It says all there is to say about a new shell.
    $stayed = if (-not $gone -and $Row.Managed -and ($entry = $Lookup.Entries[$Row.Name]) -and $entry['state'] -eq 'needs-adoption') { Format-DFAdoptionWait -Name $Row.Name -Entry $entry }
    if ($stayed) { if (-not $Row.DetailItems.Contains($stayed)) { $stayed } }
    elseif ($Row.State -in 'Inactive', 'Excluded', 'Released' -and $tool) { Get-DFStatusNextLine -Row $Row -Tool $tool -Lookup $Lookup -Single:$Single }
    if ($null -eq $Row.Enabled) { "can't tell whether a new shell loads it, because of the mistake in the config" }
    if ($null -eq $Row.Managed) { "can't tell whether it's set up, because the record can't be read" }
    # Of a tool you could adopt or add to Tools, that goes without saying.
    $yours = $Row.Managed -eq $false -and $Row.State -eq 'Inactive'
    if ($Single -and $Row.Installed -and $null -ne $Row.Managed -and -not $Row.Source -and -not $yours) { 'DotForge has no record of installing it' }
}

function Get-DFReleasedLine {
    <#
    .SYNOPSIS
        What Detail says about a tool you released: when, whether your config still asks for it, and the two things you can do.
    .PARAMETER Row
        The tool's status, with its facts.
    .PARAMETER Lookup
        New-DFStatusLookup's result.
    .PARAMETER Full
        Also say what you can do.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Row, [Parameter(Mandatory)][pscustomobject]$Lookup, [switch]$Full)
    Format-DFReleased -Entry $Lookup.Entries[$Row.Name]
    $groups = @($Row.Reasons | Where-Object { $_ -like '+*' })
    $byName = 'Tools' -in $Row.Reasons
    if ($Row.Enabled) {
        $through = if ($groups) { "through $(Join-DFNameList -Name $groups)" } elseif ($byName) { 'in Tools' } else { "($($Row.Reasons -join ', '))" }
        "your config still asks for it $through, and it doesn't load by itself"
    } elseif ($null -eq $Row.Enabled) { "can't tell whether your config still asks for it, because of the mistake in the config" }
    if (-not $Full) { return }
    $note = $Lookup.Entries[$Row.Name]['released']
    if ($note['files']) { "your settings and data stay in $(Join-DFNameList -Name @($note['files'] | ForEach-Object { Format-DFHomePath $_ }))" }
    # What you have done since isn't left to do.
    if ($note['lines'] -and -not $Lookup.Profile) { $Lookup.Profile = Get-DFProfileUse }
    $lines = @($note['lines'] | Where-Object { $_ -and -not (Test-DFProfileLine -Line $_ -Use $Lookup.Profile -Start) })
    if ($lines) { "to use it without DotForge, your PowerShell profile needs: $($lines -join '; ')" }
    $account = @($note['account'] | Where-Object { $_ -and -not ($_ -match "SetEnvironmentVariable\('(\w+)'" -and (Get-DFDesktopEnvValue -Name $Matches[1])) })
    if ($account) { "for programs you don't start from PowerShell, run this once: $($account -join '; ')" }
    $note['notes'] | Where-Object { $_ }
    foreach ($stay in $note['stayed'] | Where-Object { $_ }) { "$($stay['what']) stayed: $($stay['why'])" }
    $tool = $Lookup.ToolDb[$Row.Name]
    if ($Row.Installed -eq $false) { "to install it again: $(Get-DFNextCommand -For Missing -Name $Row.Name)" }
    elseif ($Lookup.Unsure.Contains($Row.Name)) { "to adopt it again: $(Get-DFNextCommand -For Missing -Name $Row.Name)" }
    elseif ($tool) { "to adopt it again: $(Get-DFNextCommand -For NotSetUp -Name $Row.Name -Download:([bool](Get-DFSetupDownload -Tool $tool)))" }
    # Of one that only another tool needs, leaving it out would keep that one from loading.
    if ($groups) { "to stop asking for it: add '$($Row.Name)' to ExcludeTools" } elseif ($byName) { 'to stop asking for it: take it out of Tools' }
}

function Test-DFStatusAdoptable {
    <#
    .SYNOPSIS
        Whether a tool is one you could adopt: installed, not managed, and you neither released nor skipped it. Also one that waits for you to adopt the installation that stayed.
    .PARAMETER Row
        The tool's status, with its facts.
    .PARAMETER Lookup
        New-DFStatusLookup's result.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][pscustomobject]$Row, [Parameter(Mandatory)][pscustomobject]$Lookup)
    if (-not $Row.Installed -or $null -eq $Row.Managed -or $Lookup.Hidden.Contains($Row.Name)) { return $false }
    $entry = $Lookup.Entries[$Row.Name]
    if (-not $entry) { return $true }
    $entry['state'] -eq 'needs-adoption' -or (-not $Row.Managed -and $entry['state'] -ne 'skipped' -and -not (Test-DFReleasedEntry -Entry $entry))
}

function Get-DFStatusNextLine {
    <#
    .SYNOPSIS
        For a tool this shell didn't ask for: what a new shell does with it, or what you can do to use it.
    .PARAMETER Row
        The tool's status, with its facts.
    .PARAMETER Tool
        Its record.
    .PARAMETER Lookup
        New-DFStatusLookup's result.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Row, [Parameter(Mandatory)][pscustomobject]$Tool, [Parameter(Mandatory)][pscustomobject]$Lookup, [switch]$Single)
    if ($Row.Enabled) {
        if ($Row.Installed -eq $false) { return "a new shell will ask for it, and it isn't installed: $(Get-DFNextCommand -For Missing -Name $Row.Name)" }
        # Without the record nobody knows; the last line of Detail says so.
        $obstacle = if ($null -ne $Row.Managed) { Get-DFNextObstacle -Tool $Tool -Lookup $Lookup }
        # This shell left it out for the same reason, and its own line says so.
        if ($obstacle -like 'leave *' -and $Row.State -eq 'Excluded') { return }
        if ($obstacle -and $Lookup.Unsure.Contains($Row.Name)) { $obstacle = Format-DFUnsureLine -Text $obstacle -Name $Row.Name }
        if ($obstacle) { "a new shell will $(Format-DFNextObstacle -Obstacle $obstacle)" }
        elseif ($Row.Installed -and $Row.Available -and $null -ne $Row.Managed) { 'a new shell will load it' }
        else { 'a new shell will ask for it' }
    } elseif ($Row.Enabled -eq $false -and $Row.Installed -and $null -ne $Row.Managed -and $Row.State -eq 'Inactive' -and -not $Tool.installerOnly) {
        if ($Row.Managed) {
            # For a list this would be a line for every tool you don't use.
            $found = $Row.Available -or @(Get-DFToolNeed -Name $Row.Name)
            if ($Single -and $found) { "to use it here: $(Get-DFNextCommand -For NotLoaded -Name $Row.Name)"; 'to load it in every shell, add it to Tools' }
            return
        }
        # Why this shell doesn't find it is all there is to say: a setup needs one that does.
        if ($Lookup.Hidden.Contains($Row.Name)) { return }
        $held = Get-DFNextHold -Tool $Tool
        # Nothing to do for the tool itself, but for one it needs: adding it to Tools wouldn't be enough.
        $open = -not $held -and @(Get-DFRequiredTool -Tool $Tool | Where-Object { Test-DFAdoptable -Tool $Lookup.ToolDb[$_] -Lookup $Lookup }).Count
        if ($open) { if ($Single) { "Already installed. DotForge can adopt it: $(Get-DFNextCommand -For NotSetUp -Name $Row.Name)" } else { 'can be adopted' } }
        elseif (-not $held) { 'no setup needed: add it to Tools' }
        elseif ($held.Kind -ne 'Open') { $held.Detail }
        elseif ($Single) { "Already installed. $(if ($held.Download) { 'Its setup needs a download' } else { 'DotForge can adopt it' }): $($held.Command)" }
        elseif ($held.Download) { "can be set up, with a download: $($held.Command)" }
        else { 'can be adopted' }
    } elseif ($Lookup.Unsure.Contains($Row.Name) -and $Row.Enabled -eq $false -and $Row.Managed -eq $false) { "if it's $($Row.Name): $(Get-DFNextCommand -For Missing -Name $Row.Name)" }
}

function Test-DFAdoptable {
    <#
    .SYNOPSIS
        Whether a tool is here and Initialize-DFTool can set it up: nothing was decided about it or went wrong, and it needs no download.
    .PARAMETER Tool
        The tool record.
    .PARAMETER Lookup
        New-DFStatusLookup's result.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([AllowNull()][pscustomobject]$Tool, [Parameter(Mandatory)][pscustomobject]$Lookup)
    $here = if ($Tool) { Get-DFToolInventory -Tool $Tool -ToolDb $Lookup.ToolDb -Lookup $Lookup.Here }
    if (-not ${here}?.Installed -or $here.Because -in 'Hidden', 'NewShell') { return $false }
    $held = Get-DFNextHold -Tool $Tool
    [bool]$held -and $held.Kind -in 'Open', 'Stayed' -and -not $held.Download
}

function Format-DFUnsureLine {
    <#
    .SYNOPSIS
        A line about a tool whose program could be another tool's, with the command that works for it: Initialize-DFTool never guesses whose it is.
    .PARAMETER Text
        The line.
    .PARAMETER Name
        The tool.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][AllowEmptyString()][string]$Text, [Parameter(Mandatory)][string]$Name)
    $Text.Replace((Get-DFNextCommand -For NotSetUp -Name $Name), (Get-DFNextCommand -For Missing -Name $Name))
}

function Set-DFStatusLook {
    <#
    .SYNOPSIS
        Chooses how PowerShell prints a status: a table without the facts, one with them, or everything in a list. The object's values stay as they are.
    .PARAMETER Row
        The status.
    .PARAMETER Look
        Short, Facts or Single.
    .OUTPUTS
        None.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Changes only the object it is given.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Row, [Parameter(Mandatory)][ValidateSet('Short', 'Facts', 'Single')][string]$Look)
    if ($Look -ne 'Short') { $Row.PSObject.TypeNames.Insert(0, "DotForge.ToolStatus.$Look") }
}

function Read-DFStatusLook {
    <#
    .SYNOPSIS
        Tells PowerShell, once in each shell, how a status and an installation look on screen.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param()
    if ($script:DFStatusLook.Read) { return }
    $script:DFStatusLook.Read = $true
    # Without it PowerShell prints the objects its own way, which is no reason to fail.
    try { Update-FormatData -PrependPath (Join-Path $PSScriptRoot 'DFToolStatus.format.ps1xml') -ErrorAction Stop } catch { Write-Verbose "DotForge: couldn't read how a status looks: $($_.Exception.Message)" }
}
