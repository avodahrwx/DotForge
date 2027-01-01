#Requires -Version 7.2

# What a load needs to know about a tool, written once by Install-DFTool so that no load works it out.

function Get-DFSetupLocation {
    <#
    .SYNOPSIS
        Where a tool keeps its files on this PC, for its machine record entry: one item per xdg.vars variable.
    .DESCRIPTION
        A location that is recorded already stands: the tool keeps the folders
        it was set up with, even when an XDG variable changes later.
    .PARAMETER Tool
        The tool record.
    .PARAMETER Entry
        Its machine record entry, with its links.
    .OUTPUTS
        System.Collections.Specialized.OrderedDictionary: variable -> { path; how }. how is variable (DotForge sets it),
        link (your existing data, reached through a link: the variable stays unset), yours (a value you set),
        program (the program's own folder, which it can't change: the variable stays unset too) or inPlace (the
        same, for a file of yours that can't be linked: Get-DFSetupInPlace). A file that no variable leads to has
        its xdg.native key instead, while it waits for its link.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [Parameter(Mandatory)][System.Collections.IDictionary]$Entry)
    $locations = [ordered]@{}
    $links = @((Get-DFEntryOwnership -Entry $Entry)?.links | Where-Object { $_ })
    foreach ($link in $links) {
        if ($link.key -cmatch '^\$\{' -and (Test-DFLinkWaiting -Path $link.path -Target $link.target) -and -not (Get-DFHidingVariable -Tool $Tool -Path $link.path)) { $locations[$link.key] = [ordered]@{ path = $link.target; how = 'inPlace' } }
    }
    if ($Tool.xdg?.method -ne 'env' -or -not $Tool.xdg.vars) { return $locations }
    foreach ($variable in $Tool.xdg.vars.PSObject.Properties | Where-Object { $_ }) {
        $recorded = if ($Entry['locations']) { $Entry['locations'][$variable.Name] }
        if ($recorded) { $locations[$variable.Name] = $recorded; continue }
        $path = ConvertTo-DFPath (Expand-DFXdgPath $variable.Value)
        $link = $links | Where-Object { $_.key -eq $variable.Name } | Select-Object -First 1
        $locations[$variable.Name] = if ($link) { [ordered]@{ path = $link.target; how = 'link' } }
            elseif (Test-DFEnvSetOutside -Name $variable.Name -Value $path) { [ordered]@{ path = ConvertTo-DFPath ([Environment]::GetEnvironmentVariable($variable.Name, 'Process')); how = 'yours' } }
            else { [ordered]@{ path = $path; how = 'variable' } }
    }
    $locations
}

function Set-DFEntryReady {
    <#
    .SYNOPSIS
        Fills in an entry for a tool that is set up: its state, its locations and which of DotForge's pieces are in place.
    .PARAMETER Entry
        The entry, inside Update-DFMachineRecord.
    .PARAMETER Tool
        The tool record.
    .OUTPUTS
        None.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Edits the table it is given.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Entry, [Parameter(Mandatory)][pscustomobject]$Tool)
    # A failing check (needs-action) is Set-DFSetupCheckResult's to clear.
    if ($Entry['state'] -ne 'needs-action') { $Entry['state'] = 'ready' }
    foreach ($field in 'uninstalledAt', 'released') { $Entry.Remove($field) }
    $locations = Get-DFSetupLocation -Tool $Tool -Entry $Entry
    if ($locations.Count) { $Entry['locations'] = $locations } else { $Entry.Remove('locations') }
    Set-DFEntrySeen -Entry $Entry -Tool $Tool
}

function Test-DFEntryPiece {
    <#
    .SYNOPSIS
        Whether DotForge made anything for a tool that an update could break.
    .PARAMETER Entry
        Its machine record entry.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Entry)
    [bool]@($Entry['artifacts'] | Where-Object { $_ -and ($_['type'] -in 'deployed', 'desktopVariable', 'desktopPath', 'gitConfig' -or ($_['type'] -eq 'link' -and $_['made'])) })
}

function Set-DFEntrySeen {
    <#
    .SYNOPSIS
        Records the program as it is now, and which of DotForge's pieces are missing, so a later check can tell what an update broke.
    .DESCRIPTION
        What an update broke and nothing has put back yet keeps the older
        record: this one would make it look like your doing.
    .PARAMETER Entry
        The entry, inside Update-DFMachineRecord.
    .PARAMETER Tool
        The tool record.
    .OUTPUTS
        None.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Edits the table it is given.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Entry, [Parameter(Mandatory)][pscustomobject]$Tool)
    if (-not (Test-DFEntryPiece -Entry $Entry)) { $Entry.Remove('seen'); return }
    $program = Get-DFProgramStamp -Tool $Tool
    if (-not $program) { return }
    $missing = @(Get-DFMissingPiece -Tool $Tool -Entry $Entry)
    if (@(Get-DFUpdateDamage -Tool $Tool -Entry $Entry -Piece $missing)) { return }
    $Entry['seen'] = [ordered]@{ program = $program; file = Get-DFProgramFile -Tool $Tool; missing = @($missing | ForEach-Object { $_.Key }) }
}

function Add-DFSetupRunNote {
    <#
    .SYNOPSIS
        Says what the record must hold about tools once they're ready: who asked for them, and the package manager that has to load with them.
    .DESCRIPTION
        Written together with the state "ready" (Set-DFEntryNote), so a run that
        is cut off later leaves no tool that is ready without them.
    .PARAMETER Run
        New-DFInstallRun's result.
    .PARAMETER Mark
        Name -> reason. Nothing is written about the reason of a tool that isn't in it.
    .PARAMETER Finder
        New-DFManagerFinder's result.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Run, [Parameter(Mandatory)][hashtable]$Mark, [Parameter(Mandatory)][pscustomobject]$Finder)
    $installing = @($Run.Install.Items | ForEach-Object { $_.Tool })
    $names = @($Run.Decision.Values | Where-Object Action -in 'Go', 'Ready' | ForEach-Object { $_.Tool })
    # One that is still to be installed gets its manager from the installation.
    $need = Get-DFManagerNeed -Name @($names | Where-Object { $_ -notin $installing }) -Finder $Finder
    $notes = (Get-DFSetupRun).Notes
    foreach ($name in $names) { $notes[$name] = [pscustomobject]@{ Mark = "$($Mark[$name])"; Need = $need[$name] } }
}

function Set-DFSetupRunNeed {
    <#
    .SYNOPSIS
        Says which package manager has to load with a tool, for one that the manager had already: nothing else notes that.
    .PARAMETER Name
        The tool.
    .PARAMETER Manager
        The package manager; none when its programs are found without it. Then what an earlier installation needed is forgotten.
    .OUTPUTS
        None.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Changes only this run, after an install.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Name, [AllowEmptyCollection()][string[]]$Manager = @())
    $note = (Get-DFSetupRun).Notes[$Name]
    if ($note) { $note.Need = $Manager }
}

function Set-DFEntryNote {
    <#
    .SYNOPSIS
        Writes what Add-DFSetupRunNote said about a tool into its entry.
    .PARAMETER Entry
        The tool's entry, changed in place.
    .PARAMETER Name
        The tool.
    .OUTPUTS
        None.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Edits the table it is given.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Entry, [Parameter(Mandatory)][string]$Name)
    $note = (Get-DFSetupRun).Notes[$Name]
    if (-not $note) { return }
    if ($note.Mark) { $Entry['requestedBy'] = Get-DFRequestMark -Now $Entry['requestedBy'] -New $note.Mark }
    # $null: not looked up. An empty list: looked up, and none has to load with it.
    if ($null -ne $note.Need) { if ($note.Need.Count) { $Entry['needs'] = $note.Need } else { $Entry.Remove('needs') } }
}

function Save-DFReadyTool {
    <#
    .SYNOPSIS
        Adds what is missing in the machine record for the tools of a run that are set up already, in one write.
    .DESCRIPTION
        Older versions set tools up without recording it, and a tool with
        nothing to set up has no entry until now. Changes only the record.
    .PARAMETER Run
        New-DFInstallRun's result.
    .PARAMETER ToolDb
        Every tool record.
    .PARAMETER Mark
        Get-DFInstallRequest's Mark: why each tool is here.
    .PARAMETER Only
        Only these tools.
    .PARAMETER Without
        Not these: they wait for a tool they need (Get-DFLateReadyTool).
    .PARAMETER Everything
        The run covered every tool (-Pending, Sync-DFTool), or the record is new: also records that this DotForge's setup steps were gone through.
    .OUTPUTS
        System.String[]: the tools that were added or completed, or that would be with -WhatIf. Warns when the machine record can't be changed.
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param(
        [Parameter(Mandatory)][pscustomobject]$Run,
        [Parameter(Mandatory)][hashtable]$ToolDb,
        [hashtable]$Mark = @{},
        [AllowEmptyCollection()][string[]]$Only = @(),
        [AllowEmptyCollection()][string[]]$Without = @(),
        [switch]$Everything
    )
    $installing = @($Run.Install.Items | ForEach-Object { $_.Tool })
    $open = @(foreach ($item in $Run.Decision.Values) {
        if ($item.Action -ne 'Ready' -or $item.Tool -in $installing -or $item.Tool -in $Without -or ($Only -and $item.Tool -notin $Only) -or (Test-DFStandingRelease -Name $item.Tool -Answered)) { continue }
        $entry = Get-DFSetupEntry -Name $item.Tool
        $variables = @((Get-DFSetupLocation -Tool $ToolDb[$item.Tool] -Entry $entry).Keys)
        $missing = @($variables | Where-Object { -not $entry['locations'] -or -not $entry['locations'][$_] })
        $unseen = -not $entry['seen'] -and (Test-DFEntryPiece -Entry $entry) -and (Get-DFProgramStamp -Tool $ToolDb[$item.Tool])
        if ($unseen -or -not $entry['state'] -or -not $entry['requestedBy'] -or $missing -or ($Mark[$item.Tool] -eq 'config' -and $entry['requestedBy'] -eq 'dependency')) { $item.Tool }
    })
    $version = if ($Everything) { Get-DFSetupVersion }
    if (-not $open -and (-not $version -or $version -eq (Get-DFMachineRecordState).SetupVersion)) { return }
    if ($WhatIfPreference) { return $open | Sort-Object }
    try {
        Update-DFMachineRecord -SetupVersion $version {
            param([hashtable]$Tools)
            foreach ($name in $open) {
                $entry = Get-DFMachineRecordEntry -Tools $Tools -Name $name
                Set-DFEntryReady -Entry $entry -Tool $ToolDb[$name]
                $entry['requestedBy'] = Get-DFRequestMark -Now $entry['requestedBy'] -New ($Mark[$name] ?? 'dependency')
                Set-DFEntryNote -Entry $entry -Name $name
            }
        }
        $open | Sort-Object
    } catch { Write-Warning "DotForge: couldn't record the tools that are set up already ($($_.Exception.Message))." }
}
