#Requires -Version 7.2

# Is a tool's program on this PC, and can this shell find it? Yes, no, or unknown ($null) with the reason: an honest "unknown" is worth more than
# a wrong "yes". It only looks: it loads nothing, starts nothing, writes nothing, and doesn't use what Test-DFToolAvailable remembers.
# See docs/superpowers/specs/2026-12-31-tool-status-design.md (V7, V10).

function Get-DFToolInventory {
    <#
    .SYNOPSIS
        Whether tools are installed, and whether this shell can find them.
    .PARAMETER Tool
        The tool records to answer for.
    .PARAMETER ToolDb
        Every tool record: two can have the same program, and any of them can be a package manager.
    .OUTPUTS
        pscustomobject per tool: Name; Installed and Available ($true, $false, or $null for unknown); Path (the program, or the module's folder;
        empty unless installed); Why (what makes it unknown, or is worth saying; often empty).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][AllowEmptyCollection()][pscustomobject[]]$Tool, [Parameter(Mandatory)][hashtable]$ToolDb)
    if (-not $Tool) { return }
    $lookup = New-DFInventoryLookup -ToolDb $ToolDb
    foreach ($item in $Tool) {
        if ($item.type -eq 'module') { Get-DFModulePresence -Tool $item } else { Get-DFProgramPresence -Tool $item -Lookup $lookup }
    }
}

function New-DFInventoryLookup {
    <#
    .SYNOPSIS
        What every answer of one inventory needs: the copies on PATH, the machine record, and which tools share a program's name.
    .PARAMETER ToolDb
        Every tool record.
    .OUTPUTS
        pscustomobject: ToolDb; Entries; Copies (Find-DFProgramCopy's result); Sharing (program -> tools); Manager (source -> package managers
        whose programs are only found once they have loaded); Found (Get-DFFoundCopy's results so far); Maybe (Get-DFMaybeBringer's result, once it's needed).
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Makes an object, changes nothing.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][hashtable]$ToolDb)
    $programs = @($ToolDb.Values | Where-Object type -ne 'module')
    $sharing = @{}
    # A way of installing (script runs pwsh) isn't a tool whose program could be meant.
    foreach ($item in $programs) { if (-not $item.installerOnly) { $sharing[$item.executable] = @($sharing[$item.executable]) + $item.name } }
    # Source -> the package managers that keep what they install from it in a folder of their own, on PATH once they have loaded.
    $managers = @{}
    foreach ($item in $ToolDb.Values) { foreach ($block in $item.installs) { if ($block -and $block.foundAfterLoad) { $managers[$block.from] = @($managers[$block.from]) + $item.name } } }
    [pscustomobject]@{
        ToolDb  = $ToolDb
        Entries = (Get-DFMachineRecordState).Tools ?? @{}
        Copies  = Find-DFProgramCopy -Name @($programs | ForEach-Object { $_.executable }) -Folder @(Get-DFSearchFolder)
        Sharing = $sharing
        Manager = $managers
        Found   = @{}
        Maybe   = $null
    }
}

function Get-DFModulePresence {
    <#
    .SYNOPSIS
        Get-DFToolInventory's answer for a PowerShell module: found in a module folder or not.
    .PARAMETER Tool
        The tool record.
    .OUTPUTS
        See Get-DFToolInventory.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool)
    $folder = Get-DFSearchFolder -PathValue $Env:PSModulePath | ForEach-Object { [IO.Path]::Combine($_, $Tool.executable) } | Where-Object { [IO.Directory]::Exists($_) } | Select-Object -First 1
    [pscustomobject]@{ Name = $Tool.name; Installed = [bool]$folder; Available = [bool]$folder; Path = "$folder"; Why = '' }
}

function Get-DFProgramPresence {
    <#
    .SYNOPSIS
        Get-DFToolInventory's answer for a program.
    .PARAMETER Tool
        The tool record.
    .PARAMETER Lookup
        New-DFInventoryLookup's result.
    .OUTPUTS
        See Get-DFToolInventory.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [Parameter(Mandatory)][pscustomobject]$Lookup)
    $answer = [pscustomobject]@{ Name = $Tool.name; Installed = $false; Available = $false; Path = ''; Why = '' }
    $found = Get-DFFoundCopy -Tool $Tool -Lookup $Lookup
    $note = Get-DFProgramNote -Entry $Lookup.Entries[$Tool.name]
    $own = $found.Own; $noted = ${note}?.Exists
    $others = @($Lookup.Sharing[$Tool.executable] | Where-Object { $_ -and $_ -ne $Tool.name })
    if ($others -and -not $Tool.installerOnly) {
        $known = Get-DFKnownCopy -Copy $own -Note $note -OtherTool $others -Lookup $Lookup
        $own = $known.Own; $noted = ${note}?.Same
        $unsure = $known.Unsure | Where-Object File -eq $found.First
        $hidden = @(Get-DFUnloadedBringer -Tool $Tool -Lookup $Lookup -Recorded)
        if ($known.Unsure -and -not $own -and -not ($noted -and $hidden)) {
            $answer.Installed = $null
            if ($unsure) { $answer.Available = $null }
            $answer.Why = "$($Tool.executable) found; it could also be $(Join-DFNameList -Name @($others | ForEach-Object { "$_'s" }) -Word 'or')"
            return $answer
        }
        if ($unsure) { $answer.Available = $null }
    }
    if ($own -or $noted) {
        $answer.Installed = $true
        $answer.Path = if ($own) { ConvertTo-DFPath $own[0].Program } else { $note.Path }
        if ($found.First -and $found.First -in @($own | ForEach-Object { $_.File })) { $answer.Available = $true }
        else { $answer.Why = Get-DFUnfoundReason -Tool $Tool -First $found.First -Lookup $Lookup }
        return $answer
    }
    $unknown = @(Get-DFUnsearchedPlace -Tool $Tool -Found $found -Note $note -Lookup $Lookup)
    if ($unknown) { $answer.Installed = $null }
    $theirs = @($found.Other | ForEach-Object { "the $($Tool.executable) in $(Format-DFHomePath ([IO.Path]::GetDirectoryName($_.Program))) is another tool's" } | Select-Object -First 1)
    $answer.Why = @($unknown) + $theirs -join '; '
    $answer
}

function Get-DFFoundCopy {
    <#
    .SYNOPSIS
        The copies of a tool's program on PATH and in the folders that belong to the tool, sorted by whose they are.
    .PARAMETER Tool
        The tool record.
    .PARAMETER Lookup
        New-DFInventoryLookup's result.
    .OUTPUTS
        pscustomobject: Own (Resolve-DFProgramCopy objects, PATH first); Other (beside a file that makes them another tool's); First (the first copy on
        PATH, whosever it is); Unreachable (drives and shares a copy or a folder of the tool is on, that can't be reached).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [Parameter(Mandatory)][pscustomobject]$Lookup)
    if ($Lookup.Found.ContainsKey($Tool.name)) { return $Lookup.Found[$Tool.name] }
    $own = [System.Collections.Generic.List[object]]::new(); $other = [System.Collections.Generic.List[object]]::new()
    $unreachable = [System.Collections.Generic.List[string]]::new()
    $onPath = $Lookup.Copies[$Tool.executable]
    $paths = [System.Collections.Generic.List[string]]::new($onPath)
    $recorded = $Lookup.Entries[$Tool.name]?['programFolder']
    if ($recorded -or $Tool.programFolders) {
        $places = @(Get-DFSearchFolder -PathValue (@(foreach ($template in $Tool.programFolders) { Expand-DFNativePath $template }) + $recorded -join [IO.Path]::PathSeparator))
        foreach ($place in $places) { $root = Get-DFUnreachableRoot -Path $place; if ($root) { $unreachable.Add($root) } }
        foreach ($path in (Find-DFProgramCopy -Name $Tool.executable -Folder $places)[$Tool.executable]) { if ($path -notin $paths) { $paths.Add($path) } }
    }
    foreach ($path in $paths) {
        $copy = Resolve-DFProgramCopy -Path $path
        if ($copy.Unreachable) { $unreachable.Add($copy.Unreachable) }
        elseif ($copy.Missing) { continue }
        elseif (Test-DFOtherToolProgram -Tool $Tool -Program $copy.Program) { $other.Add($copy) }
        else { $own.Add($copy) }
    }
    $Lookup.Found[$Tool.name] = [pscustomobject]@{ Own = $own.ToArray(); Other = $other.ToArray(); First = $(if ($onPath.Count) { $onPath[0] } else { '' }); Unreachable = @($unreachable | Select-Object -Unique) }
    $Lookup.Found[$Tool.name]
}

function Get-DFKnownCopy {
    <#
    .SYNOPSIS
        For a program name that several tools have: which copies are certainly this tool's, and which could be anyone's.
    .DESCRIPTION
        Only the file DotForge noted when it installed a tool tells, while it has
        the same date and size. That a tool was once set up doesn't.
    .PARAMETER Copy
        The copies found (Get-DFFoundCopy's Own).
    .PARAMETER Note
        This tool's Get-DFProgramNote, if any.
    .PARAMETER OtherTool
        The names of the other tools with that program.
    .PARAMETER Lookup
        New-DFInventoryLookup's result.
    .OUTPUTS
        pscustomobject: Own; Unsure. A copy that is known to be another tool's is in neither.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Copy,
        [AllowNull()][pscustomobject]$Note,
        [Parameter(Mandatory)][string[]]$OtherTool,
        [Parameter(Mandatory)][pscustomobject]$Lookup
    )
    $mine = if (${Note}?.Same) { $Note.Path }
    $theirs = @($OtherTool | ForEach-Object { Get-DFProgramNote -Entry $Lookup.Entries[$_] } | Where-Object Same | ForEach-Object { $_.Path })
    $own = [System.Collections.Generic.List[object]]::new(); $unsure = [System.Collections.Generic.List[object]]::new()
    foreach ($item in $Copy) {
        $real = if ($item.Followed) { Resolve-DFProgramFolderLink -Path $item.Program } else { '' }
        if ($mine -and $real -eq $mine) { $own.Add($item) } elseif (-not $real -or $real -notin $theirs) { $unsure.Add($item) }
    }
    [pscustomobject]@{ Own = $own.ToArray(); Unsure = $unsure.ToArray() }
}

function Get-DFUnfoundReason {
    <#
    .SYNOPSIS
        Why this shell can't find a program that is installed.
    .PARAMETER Tool
        The tool record.
    .PARAMETER First
        The copy this shell finds instead, if any.
    .PARAMETER Lookup
        New-DFInventoryLookup's result.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [AllowEmptyString()][string]$First, [Parameter(Mandatory)][pscustomobject]$Lookup)
    if ($First) { return "this shell finds $(Format-DFHomePath $First) first" }
    $hidden = @(Get-DFUnloadedBringer -Tool $Tool -Lookup $Lookup -Recorded)
    if ($hidden) { return "this shell can't find it, because $(Join-DFNameList -Name $hidden) $(if ($hidden.Count -eq 1) { "isn't" } else { "aren't" }) loaded" }
    "this shell can't find it, because its folder isn't on PATH"
}

function Get-DFUnsearchedPlace {
    <#
    .SYNOPSIS
        Where a program that wasn't found could still be, one line for each: a drive that can't be reached, or a package manager that isn't loaded.
    .PARAMETER Tool
        The tool record.
    .PARAMETER Found
        Get-DFFoundCopy's result.
    .PARAMETER Note
        Get-DFProgramNote's result, if any.
    .PARAMETER Lookup
        New-DFInventoryLookup's result.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [Parameter(Mandatory)][pscustomobject]$Found, [AllowNull()][pscustomobject]$Note, [Parameter(Mandatory)][pscustomobject]$Lookup)
    $roots = @(@($Found.Unreachable) + $(if ($Note) { Get-DFUnreachableRoot -Path $Note.Path }) | Where-Object { $_ } | Select-Object -Unique)
    if ($roots) { "it may be on $(Join-DFNameList -Name $roots -Word 'or'), which can't be reached right now" }
    $hidden = @(Get-DFUnloadedBringer -Tool $Tool -Lookup $Lookup)
    if ($hidden) { "$(Join-DFNameList -Name $hidden) may have installed it, and $(if ($hidden.Count -eq 1) { "isn't" } else { "aren't" }) loaded in this shell" }
}

function Get-DFUnloadedBringer {
    <#
    .SYNOPSIS
        The tools that may have brought a program, are or may be on this PC, and aren't loaded in this shell: what they bring isn't on PATH then.
    .PARAMETER Tool
        The tool record.
    .PARAMETER Lookup
        New-DFInventoryLookup's result.
    .PARAMETER Recorded
        Only those the program is known to need, not every package manager that has it.
    .OUTPUTS
        System.String: names, sorted.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [Parameter(Mandatory)][pscustomobject]$Lookup, [switch]$Recorded)
    $names = if ($Recorded) { @(Get-DFToolBringer -Tool $Tool) } else { @(Get-DFPossibleBringer -Tool $Tool -Lookup $Lookup) }
    $names = @($names | Where-Object { -not (Test-DFToolActive $_) })
    if (-not $names) { return }
    if ($null -eq $Lookup.Maybe) { $Lookup.Maybe = @(Get-DFMaybeBringer -Lookup $Lookup) }
    $names | Where-Object { $_ -in $Lookup.Maybe } | Sort-Object -Unique
}

function Get-DFPossibleBringer {
    <#
    .SYNOPSIS
        The tools whose loading could make a program appear on PATH: those it is known to need, and each package manager that has it and keeps its programs in a folder of its own.
    .PARAMETER Tool
        The tool record.
    .PARAMETER Lookup
        New-DFInventoryLookup's result.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [Parameter(Mandatory)][pscustomobject]$Lookup)
    Get-DFToolBringer -Tool $Tool
    if (-not $Tool.packages) { return }
    foreach ($source in $Tool.packages.PSObject.Properties) { foreach ($name in $Lookup.Manager[$source.Name]) { if ($name -and $name -ne $Tool.name) { $name } } }
}

function Get-DFMaybeBringer {
    <#
    .SYNOPSIS
        The package managers and runtimes that are on this PC, or may be: one that only appears when another loads (cargo with rustup) counts while that one isn't loaded.
    .PARAMETER Lookup
        New-DFInventoryLookup's result.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Lookup)
    # Each package manager, each tool another one comes with, and what those come with in turn.
    $names = [System.Collections.Generic.List[string]]::new([string[]]@($Lookup.Manager.Values | ForEach-Object { $_ } | Where-Object { $_ }))
    foreach ($tool in $Lookup.ToolDb.Values) { if ($Lookup.Entries[$tool.name]?['needs'] -or -not $tool.packages -or -not @($tool.packages.PSObject.Properties).Count) { foreach ($name in Get-DFToolBringer -Tool $tool) { $names.Add($name) } } }
    $bringers = @{}
    for ($n = 0; $n -lt $names.Count; $n++) {
        $tool = $Lookup.ToolDb[$names[$n]]
        if (-not $tool -or $bringers.ContainsKey($tool.name)) { continue }
        $bringers[$tool.name] = @(Get-DFPossibleBringer -Tool $tool -Lookup $Lookup)
        foreach ($name in $bringers[$tool.name]) { $names.Add($name) }
    }
    $maybe = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($name in $bringers.Keys) {
        $found = Get-DFFoundCopy -Tool $Lookup.ToolDb[$name] -Lookup $Lookup
        if ($found.Own -or $found.Unreachable -or (Get-DFProgramNote -Entry $Lookup.Entries[$name])?.Exists) { $null = $maybe.Add($name) }
    }
    do {
        $before = $maybe.Count
        foreach ($name in $bringers.Keys) { foreach ($by in $bringers[$name]) { if ($maybe.Contains($by) -and -not (Test-DFToolActive $by)) { $null = $maybe.Add($name) } } }
    } while ($maybe.Count -gt $before)
    $maybe
}

function Join-DFNameList {
    <#
    .SYNOPSIS
        Names as they are read: "a", "a and b", "a, b and c".
    .PARAMETER Name
        The names.
    .PARAMETER Word
        The word before the last one.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string[]]$Name, [string]$Word = 'and')
    if ($Name.Count -eq 1) { return $Name[0] }
    "$($Name[0..($Name.Count - 2)] -join ', ') $Word $($Name[-1])"
}
