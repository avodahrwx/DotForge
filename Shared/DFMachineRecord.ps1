#Requires -Version 7.2

# The machine record: what DotForge decided and did for each tool on this machine, in one file,
# $XDG_STATE_HOME\dotforge\tools.json. (A "tool record" is a Tools/*.json file; this is not one.)
# Stateless apart from a cache of the parsed file, keyed by its path and time.
# See docs/superpowers/specs/2026-12-24-tool-setup-design.md.

$script:DFMachineRecordCache = $null
$script:DFMachineRecordStamp = ''
$script:DFMachineRecordSeen = $null   # Inside Invoke-DFWithRecordAsIs: @{ State = what the record would be, once it's needed }.

function Get-DFMachineRecordPath {
    <#
    .SYNOPSIS
        The machine record's path: $XDG_STATE_HOME\dotforge\tools.json.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()
    Join-Path (Get-DFXdgPath State) 'dotforge' 'tools.json'
}

function Get-DFMachineId {
    <#
    .SYNOPSIS
        A short hash naming this installation of the operating system, or $null when it has no ID.
    .DESCRIPTION
        From Windows' MachineGuid (new after a reinstall, unlike the computer
        name) or /etc/machine-id. Hashed, so the ID itself is never stored.
    .OUTPUTS
        System.String, or $null.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()
    $id = if ($IsWindows) {
        [Microsoft.Win32.Registry]::GetValue('HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Cryptography', 'MachineGuid', $null)
    } elseif (Test-Path -LiteralPath '/etc/machine-id') { Get-Content -LiteralPath '/etc/machine-id' -TotalCount 1 }
    if (-not $id) { return $null }
    $hash = [Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes("DotForge:$id"))
    [Convert]::ToHexString($hash).Substring(0, 16).ToLowerInvariant()
}

function New-DFMachineRecordState {
    <#
    .SYNOPSIS
        The result of reading the machine record: its tools, or why it can't be used.
    .PARAMETER Tools
        Tool name -> entry; $null when the record can't be used.
    .PARAMETER File
        The file at fault, when it can't be used.
    .PARAMETER Reason
        Why it can't be used.
    .PARAMETER Foreign
        The record was written on another machine.
    .PARAMETER SetupVersion
        The setup steps this PC went through last (Get-DFSetupVersion).
    .OUTPUTS
        pscustomobject: Tools, File, Reason, Foreign, SetupVersion.
    #>
    [CmdletBinding()]
    param([AllowNull()][hashtable]$Tools, [string]$File, [string]$Reason, [switch]$Foreign, [string]$SetupVersion)
    [pscustomobject]@{ Tools = $Tools; File = $File; Reason = $Reason; Foreign = [bool]$Foreign; SetupVersion = $SetupVersion }
}

function Read-DFMachineRecordFile {
    <#
    .SYNOPSIS
        Parses tools.json as it is: no migration, no lock, no change on disk.
    .OUTPUTS
        New-DFMachineRecordState's object. A missing file has no tools.
    #>
    [CmdletBinding()]
    param()
    $path = Get-DFMachineRecordPath
    if (-not [IO.File]::Exists($path)) { return New-DFMachineRecordState -Tools @{} }
    try {
        $data = [IO.File]::ReadAllText($path) | ConvertFrom-Json -AsHashtable -ErrorAction Stop
        if ($data -isnot [System.Collections.IDictionary] -or $data['tools'] -isnot [System.Collections.IDictionary]) { throw 'it holds no tools object' }
        if ($data['schema'] -ne 1) { throw "its schema is $($data['schema']); this DotForge reads 1" }
        $tools = @{}
        foreach ($name in @($data['tools'].Keys)) {
            if ($data['tools'][$name] -isnot [System.Collections.IDictionary]) { throw "its entry for $name isn't an object" }
            $tools[$name] = $data['tools'][$name]
        }
    } catch {
        return New-DFMachineRecordState -File $path -Reason $_.Exception.Message
    }
    $machine = Get-DFMachineId
    New-DFMachineRecordState -Tools $tools -Foreign:($machine -and $data['machine'] -and $data['machine'] -ne $machine) -SetupVersion "$($data['setupVersion'])"
}

function Invoke-DFMachineRecordLock {
    <#
    .SYNOPSIS
        Runs a scriptblock while no other shell reads, changes and writes the machine record.
    .DESCRIPTION
        Holds tools.lock open unshared. A file and not a named mutex: an
        elevated shell's mutex can refuse a normal one. The empty file stays.
        Not re-entrant: the scriptblock must not take the lock again.
    .PARAMETER Action
        What to run.
    .PARAMETER TimeoutMilliseconds
        How long to wait for another shell before throwing.
    .OUTPUTS
        What Action returns.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][scriptblock]$Action, [int]$TimeoutMilliseconds = 5000)
    $lockPath = [IO.Path]::ChangeExtension((Get-DFMachineRecordPath), '.lock')
    $null = [IO.Directory]::CreateDirectory((Split-Path $lockPath -Parent))
    $waited = [Diagnostics.Stopwatch]::StartNew()
    $lock = $null
    while (-not $lock) {
        try { $lock = [IO.FileStream]::new($lockPath, [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None) }
        catch [IO.IOException] {
            if ($waited.ElapsedMilliseconds -ge $TimeoutMilliseconds) { throw "another shell is still changing $(Get-DFMachineRecordPath)" }
            Start-Sleep -Milliseconds 20
        }
    }
    try { & $Action } finally { $lock.Dispose() }
}

function Initialize-DFMachineRecord {
    <#
    .SYNOPSIS
        Reads the machine record, first importing the three older files or setting aside another machine's record. Call it inside Invoke-DFMachineRecordLock.
    .DESCRIPTION
        With -WhatIf in effect nothing on disk changes: the result is what the
        record would be.
    .OUTPUTS
        New-DFMachineRecordState's object.
    #>
    [CmdletBinding()]
    param()
    $path = Get-DFMachineRecordPath
    if (-not [IO.File]::Exists($path)) { return Import-DFOldStateFile }
    $state = Read-DFMachineRecordFile
    if (-not $state.Foreign) { return $state }
    if (-not $WhatIfPreference) {
        $aside = [IO.Path]::ChangeExtension($path, ".$([DateTime]::Now.ToString('yyyyMMdd-HHmmss')).json")
        [IO.File]::Move($path, $aside)
        Write-Warning "DotForge: $path was written on another machine, so it was set aside as $aside. Tools are set up again here."
    }
    New-DFMachineRecordState -Tools @{}
}

function Invoke-DFWithRecordAsIs {
    <#
    .SYNOPSIS
        Runs code that only looks at the machine record: older state files aren't imported, and another machine's record isn't set aside. It sees what the record would be then.
    .PARAMETER Do
        The code. It sees the variables of the function that calls this one.
    .OUTPUTS
        What the code returns.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][scriptblock]$Do)
    $outer = $script:DFMachineRecordSeen
    $script:DFMachineRecordSeen = @{ State = $null }
    try { & $Do } finally { $script:DFMachineRecordSeen = $outer }
}

function Get-DFMachineRecordState {
    <#
    .SYNOPSIS
        The machine record's tools, or why it can't be used. Never throws; parses the file once while it doesn't change.
    .DESCRIPTION
        The entries are shared with later calls: read them, never change them.
        Update-DFMachineRecord changes them.
    .OUTPUTS
        New-DFMachineRecordState's object.
    #>
    [CmdletBinding()]
    param()
    $path = Get-DFMachineRecordPath
    # .NET calls, not cmdlets, here and in Read-DFMachineRecordFile: every load runs them.
    $exists = [IO.File]::Exists($path)
    $stamp = "$path|$([IO.File]::GetLastWriteTimeUtc($path).Ticks)"
    if ($exists -and $script:DFMachineRecordStamp -eq $stamp) { return $script:DFMachineRecordCache }
    try {
        $state = if ($exists) { Read-DFMachineRecordFile }
                 elseif (@(Get-DFOldStateFile)) { $null }
                 else { New-DFMachineRecordState -Tools @{} }
        if (-not $state -or $state.Foreign) {
            if (-not $script:DFMachineRecordSeen) { return Invoke-DFMachineRecordLock { Initialize-DFMachineRecord } }
            # The lock is a file too.
            if (-not $script:DFMachineRecordSeen.State) { $WhatIfPreference = $true; $script:DFMachineRecordSeen.State = Initialize-DFMachineRecord }
            return $script:DFMachineRecordSeen.State
        }
    } catch {
        return New-DFMachineRecordState -File $path -Reason $_.Exception.Message
    }
    if ($exists -and $null -ne $state.Tools) {
        $script:DFMachineRecordCache = $state
        $script:DFMachineRecordStamp = $stamp
    }
    $state
}

function Get-DFMachineRecordError {
    <#
    .SYNOPSIS
        Why the machine record can't be used: "<file> can't be read (<reason>)". One wording for every warning and error.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()
    $state = Get-DFMachineRecordState
    "$($state.File) can't be read ($($state.Reason))"
}

function Write-DFMachineRecord {
    <#
    .SYNOPSIS
        Writes tools.json atomically, leaving out entries that say nothing. Call it inside Invoke-DFMachineRecordLock.
    .PARAMETER Tools
        Tool name -> entry.
    .PARAMETER SetupVersion
        See New-DFMachineRecordState.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][AllowEmptyCollection()][hashtable]$Tools, [string]$SetupVersion)
    $sorted = [ordered]@{}
    foreach ($name in @($Tools.Keys | Sort-Object)) {
        $entry = $Tools[$name]
        if (@($entry.Keys | Where-Object { $_ -notin 'artifacts', 'notes' -or @($entry[$_]).Count })) { $sorted[$name] = $entry }
    }
    $document = [ordered]@{ schema = 1; machine = Get-DFMachineId }
    if ($SetupVersion) { $document['setupVersion'] = $SetupVersion }
    $document['tools'] = $sorted
    Write-DFFileAtomic -Path (Get-DFMachineRecordPath) -Value ($document | ConvertTo-Json -Depth 12) -ErrorAction Stop
    $script:DFMachineRecordStamp = ''
}

function Update-DFMachineRecord {
    <#
    .SYNOPSIS
        Changes the machine record: reads it as it is now, runs Change on its tools and writes the result, with no other shell in between.
    .PARAMETER Change
        A scriptblock called with one argument, the hashtable of tool name -> entry, which it edits in place.
    .PARAMETER SetupVersion
        A new setup version; the recorded one stays when empty.
    .OUTPUTS
        None. Throws, and writes nothing, when the record can't be read.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory, Position = 0)][scriptblock]$Change, [string]$SetupVersion)
    Invoke-DFMachineRecordLock {
        $current = Initialize-DFMachineRecord
        if ($null -eq $current.Tools) { throw "$($current.File) can't be read ($($current.Reason))" }
        $null = & $Change $current.Tools
        Write-DFMachineRecord -Tools $current.Tools -SetupVersion $(if ($SetupVersion) { $SetupVersion } else { $current.SetupVersion })
    }
}

function Get-DFMachineRecordEntry {
    <#
    .SYNOPSIS
        A tool's entry for a change, created empty when it has none.
    .PARAMETER Tools
        The table Update-DFMachineRecord passes to its scriptblock.
    .PARAMETER Name
        The tool.
    .OUTPUTS
        System.Collections.IDictionary.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][AllowEmptyCollection()][hashtable]$Tools, [Parameter(Mandatory)][AllowEmptyString()][string]$Name)
    if (-not $Tools.ContainsKey($Name)) { $Tools[$Name] = [ordered]@{} }
    $Tools[$Name]
}

function Set-DFMachineRecordArtifact {
    <#
    .SYNOPSIS
        Replaces an entry's artifacts of one group, keeping the others.
    .PARAMETER Entry
        The tool's entry.
    .PARAMETER Group
        Link, Desktop, Deployed, Git, or Setup (every other type).
    .PARAMETER Artifact
        The group's new artifacts; none removes them.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Entry,
        [Parameter(Mandatory)][ValidateSet('Link', 'Desktop', 'Deployed', 'Git', 'Setup')][string]$Group,
        [AllowEmptyCollection()][object[]]$Artifact = @()
    )
    $others = @($Entry['artifacts'] | Where-Object { $_ -and (Get-DFArtifactGroup -Type $_['type']) -ne $Group })
    $Entry['artifacts'] = @($others + @($Artifact))
}

function Get-DFArtifactGroup {
    <#
    .SYNOPSIS
        Which part of DotForge owns an artifact type: Link, Desktop, Deployed, Git or Setup.
    .PARAMETER Type
        The artifact's type.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([AllowNull()][string]$Type)
    switch ($Type) {
        'link' { 'Link' }
        'deployed' { 'Deployed' }
        'gitConfig' { 'Git' }
        { $_ -in 'desktopVariable', 'desktopPath' } { 'Desktop' }
        default { 'Setup' }
    }
}
