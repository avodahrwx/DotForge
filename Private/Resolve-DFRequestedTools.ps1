#Requires -Version 7.2

function Resolve-DFRequestedTools {
    <#
    .SYNOPSIS
        Turns the Tools and ExcludeTools config lists into the session's request set.
    .DESCRIPTION
        Pure: names in, entries out. No tool record is read.
          1. Tools: +group expands to its members; a tool name stays itself
             (matched case-insensitively, returned in its canonical case).
             Each entry records what requested it ('Tools' or '+group'); a
             direct entry wins over a group. Duplicates collapse, first-seen
             order is kept.
          2. ExcludeTools (tools and +groups) mark matching entries Excluded;
             an exclusion always wins. Excluding something that wasn't
             requested warns.
        Unknown tools and groups warn ("did you mean") and are left out; they
        never stop the session.
        +manual and +managed come from this PC's record. They are read last, so
        a tool that Tools also names, or has in another group, counts as asked
        for by that.
    .PARAMETER Tools
        The Tools config list.
    .PARAMETER ExcludeTools
        The ExcludeTools config list.
    .PARAMETER GroupDb
        Get-DFGroupDb output.
    .PARAMETER RecordGroup
        Get-DFRecordGroup output, when the names come from the Tools setting:
        anywhere else those groups warn and are left out.
    .PARAMETER KnownTools
        Every tool name DotForge has a record for (canonical case).
    .PARAMETER Source
        Where the Tools names came from, for warnings. Default: 'Tools'.
    .OUTPUTS
        pscustomobject: Name, RequestedBy, Excluded.
    #>
    [CmdletBinding()]
    param(
        [AllowEmptyCollection()][string[]]$Tools = @(),
        [AllowEmptyCollection()][string[]]$ExcludeTools = @(),
        [Parameter(Mandatory)][System.Collections.IDictionary]$GroupDb,
        [System.Collections.IDictionary]$RecordGroup,
        [Parameter(Mandatory)][AllowEmptyCollection()][string[]]$KnownTools,
        [string]$Source = 'Tools'
    )

    $canonical = @{}   # case-insensitive name -> canonical name
    foreach ($t in $KnownTools) { $canonical[$t] = $t }
    $groupNames = [string[]]@($GroupDb.Keys)

    # Expands one list entry to canonical tool names, warning about unknowns.
    $expand = {
        param([string]$Entry, [string]$Where)
        $isGroup = $Entry.StartsWith('+')
        if (Test-DFRecordGroup $Entry) {
            if ($null -eq $RecordGroup -or $Where -eq 'ExcludeTools') { Write-Warning "DotForge: $Where names '$Entry', which only works in Tools, so it was left out."; return }
            foreach ($name in $RecordGroup[$Entry.Substring(1)].Tools) { if ($canonical.ContainsKey($name)) { $canonical[$name] } }
            return
        }
        if ($isGroup -and -not $GroupDb.Contains($Entry.Substring(1))) {
            $s = Get-DFFieldSuggestion -Name $Entry.Substring(1) -Known ($groupNames + [string[]]@(if ($RecordGroup) { $RecordGroup.Keys }))
            Write-Warning "DotForge: $Where names unknown group '$Entry'$(if ($s) { " — did you mean '+$s'?" } else { '.' }) Run Get-DFToolGroup to list groups."
            return
        }
        foreach ($name in @(Expand-DFGroupEntry -Entry $Entry -GroupDb $GroupDb)) {
            if ($canonical.ContainsKey($name)) { $canonical[$name] }
            elseif (-not $isGroup) {
                $s = Get-DFFieldSuggestion -Name $Entry -Known $KnownTools
                Write-Warning "DotForge: $Where names unknown tool '$Entry'$(if ($s) { " — did you mean '$s'?" } else { '.' })"
            }
        }
    }

    $entries = [ordered]@{}   # canonical name -> entry
    foreach ($item in @($Tools | Where-Object { -not (Test-DFRecordGroup $_) }) + @($Tools | Where-Object { Test-DFRecordGroup $_ })) {
        if (-not $item) { continue }
        $by = $item.StartsWith('+') ? $item : 'Tools'
        foreach ($name in @(& $expand $item $Source)) {
            if (-not $entries.Contains($name)) {
                $entries[$name] = [pscustomobject]@{ Name = $name; RequestedBy = $by; Excluded = $false }
            } elseif ($by -eq 'Tools') {
                $entries[$name].RequestedBy = 'Tools'
            }
        }
    }

    foreach ($item in $ExcludeTools) {
        if (-not $item) { continue }
        foreach ($name in @(& $expand $item 'ExcludeTools')) {
            if ($entries.Contains($name)) {
                $entries[$name].Excluded = $true
            } elseif (-not $item.StartsWith('+') -and -not ($RecordGroup -and $name -in $RecordGroup['managed'].Tools)) {
                # One that is set up here may be another tool's helper, and then this keeps it out.
                Write-Warning "DotForge: ExcludeTools names '$name', which is not requested in Tools."
            }
        }
    }

    $entries.Values
}

function Get-DFSessionRequest {
    <#
    .SYNOPSIS
        The tools your settings ask for: what a new shell loads, helpers aside.
    .DESCRIPTION
        Settings without a Tools line ask for the tools you installed by name
        (+manual). Tools = @() asks for none.
    .PARAMETER KnownTools
        Every tool name DotForge has a record for.
    .PARAMETER Config
        The settings. Default: this session's.
    .OUTPUTS
        Resolve-DFRequestedTools' entries.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][AllowEmptyCollection()][string[]]$KnownTools, [System.Collections.IDictionary]$Config = $script:DFSessionConfig)
    Resolve-DFRequestedTools -Tools @($Config['Tools'] ?? '+manual') -ExcludeTools @($Config['ExcludeTools']) `
        -GroupDb (Get-DFGroupDb) -RecordGroup (Get-DFRecordGroup) -KnownTools $KnownTools
}

function Get-DFLoadName {
    <#
    .SYNOPSIS
        Every tool a request loads, with the ones those need.
    .PARAMETER Request
        Request entries: Name, RequestedBy, Excluded.
    .PARAMETER ToolsPath
        Tools folder. Default: the module's Tools/.
    .PARAMETER Config
        The settings, for ExcludeTools. Default: this session's.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([AllowEmptyCollection()][object[]]$Request = @(), [string]$ToolsPath, [System.Collections.IDictionary]$Config = $script:DFSessionConfig)
    $names = @($Request | Where-Object { -not $_.Excluded } | ForEach-Object { $_.Name })
    if (-not $names) { return }
    $pathArgs = if ($ToolsPath) { @{ ToolsPath = $ToolsPath } } else { @{} }
    $toolDb = Import-DFToolDb -Name $names @pathArgs
    $records = [System.Collections.Generic.List[object]]::new()
    foreach ($record in @($toolDb.Values)) { $records.Add($record) }
    $null = Resolve-DFToolRequirements -Records $records -ToolDb $toolDb -RequestedBy @{} -Excluded @(Get-DFExcludedToolNames -Config $Config) @pathArgs
    $records.ToArray().name
}

function Expand-DFGroupEntry {
    <#
    .SYNOPSIS
        Expands one Tools/ExcludeTools entry: '+group' to its member names, a tool name to itself.
    .DESCRIPTION
        The one place a +group entry is expanded. An unknown group expands to
        nothing; names are returned as the group lists them, unchecked.
    .PARAMETER Entry
        A tool name or '+group'.
    .PARAMETER GroupDb
        Get-DFGroupDb output.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$Entry,
        [Parameter(Mandatory)][System.Collections.IDictionary]$GroupDb
    )
    if (-not $Entry.StartsWith('+')) { return $Entry }
    $group = $Entry.Substring(1)
    if ($GroupDb.Contains($group)) { $GroupDb[$group].Tools }
}
