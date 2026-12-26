#Requires -Version 7.2

# Moves the three state files DotForge wrote before tools.json into it, once:
# ownership.json, setup-state.json and desktop-env.json. Nothing else reads them.

function Get-DFOldStateFile {
    <#
    .SYNOPSIS
        The older state files that exist.
    .OUTPUTS
        System.String per file.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()
    $folder = Split-Path (Get-DFMachineRecordPath) -Parent
    foreach ($name in 'ownership.json', 'setup-state.json', 'desktop-env.json') {
        $path = Join-Path $folder $name
        if ([IO.File]::Exists($path)) { $path }
    }
}

function Read-DFOldStateFile {
    <#
    .SYNOPSIS
        Parses one older state file; throws when it isn't a JSON object of objects.
    .PARAMETER Path
        The file.
    .OUTPUTS
        System.Collections.Hashtable: key -> pscustomobject; for desktop-env.json, an object with Vars and Path.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)
    $data = Get-Content -LiteralPath $Path -Raw -ErrorAction Stop | ConvertFrom-Json -AsHashtable -ErrorAction Stop
    if ($data -isnot [System.Collections.IDictionary]) { throw 'it holds no JSON object' }
    if ((Split-Path $Path -Leaf) -ne 'desktop-env.json') { return ConvertTo-DFOldStateTable $data }
    # The first desktop-env.json was flat: every key a variable. One that names vars or path is
    # sectioned, and anything else in it means it's damaged, never a variable of that name.
    if (-not @($data.Keys | Where-Object { $_ -in 'vars', 'path' })) { return [pscustomobject]@{ Vars = ConvertTo-DFOldStateTable $data; Path = @{} } }
    $sections = @{}
    foreach ($name in $data.Keys) {
        if ($name -notin 'vars', 'path' -or $sections.ContainsKey($name)) { throw "it isn't a valid file of vars and path sections" }
        $sections[$name] = ConvertTo-DFOldStateTable $data[$name]
    }
    [pscustomobject]@{ Vars = $sections['vars'] ?? @{}; Path = $sections['path'] ?? @{} }
}

function ConvertTo-DFOldStateTable {
    <#
    .SYNOPSIS
        Turns a parsed object of objects into a case-insensitive table; throws when a value isn't an object.
    .PARAMETER Section
        The parsed object.
    .OUTPUTS
        System.Collections.Hashtable: key -> pscustomobject.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param([AllowNull()]$Section)
    if ($Section -isnot [System.Collections.IDictionary]) { throw 'one of its sections is no JSON object' }
    $table = @{}
    foreach ($key in @($Section.Keys)) {
        if ($Section[$key] -isnot [System.Collections.IDictionary]) { throw "its entry for $key is no JSON object" }
        $table[$key] = [pscustomobject]$Section[$key]
    }
    $table
}

function Import-DFOldStateFile {
    <#
    .SYNOPSIS
        Builds tools.json from the older state files and renames them to *.migrated. All or nothing. Call it inside Invoke-DFMachineRecordLock.
    .DESCRIPTION
        When one can't be read, nothing is written or renamed, and the result
        names it; the next read tries again. A file is renamed only once
        tools.json is on disk. With -WhatIf in effect nothing changes.
    .OUTPUTS
        New-DFMachineRecordState's object.
    #>
    [CmdletBinding()]
    param()
    $files = @(Get-DFOldStateFile)
    $tools = @{}
    foreach ($file in $files) {
        try { $old = Read-DFOldStateFile -Path $file }
        catch { return New-DFMachineRecordState -File $file -Reason $_.Exception.Message }
        switch (Split-Path $file -Leaf) {
            'ownership.json' { foreach ($name in $old.Keys) { Set-DFEntryOwnership -Entry (Get-DFMachineRecordEntry -Tools $tools -Name $name) -Ownership $old[$name] } }
            'setup-state.json' { foreach ($name in $old.Keys) { Set-DFEntrySetup -Entry (Get-DFMachineRecordEntry -Tools $tools -Name $name) -Setup $old[$name] } }
            'desktop-env.json' { Set-DFRecordDesktop -Tools $tools -State $old }
        }
    }
    if ($files -and -not $WhatIfPreference) {
        Write-DFMachineRecord -Tools $tools
        foreach ($file in $files) {
            try { [IO.File]::Move($file, "$file.migrated", $true) }
            catch { Write-Verbose "DotForge: $file was imported but couldn't be renamed ($($_.Exception.Message)); it is no longer read." }
        }
    }
    New-DFMachineRecordState -Tools $tools
}
