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
        empty unless installed); Why (what makes it unknown, or is worth saying; often empty); Because (the kind of reason, for code that acts on it: Shared
        when another tool has a program with that name, Manager when the package managers in By aren't loaded, Behind when this shell finds another copy
        first, Quoted or OffPath for its folder on PATH; empty for any other); By.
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
        pscustomobject: ToolDb; Entries; Copies (Find-DFProgramCopy's result for PATH); Aside (the same for folders this shell doesn't look in, and a new
        one may); Quoted (the folders that are in quotes on PATH); Sharing (Get-DFProgramKey -> tools); Manager (source -> package managers whose programs
        are only found once they have loaded); OffPath (source -> package managers that may use a folder that isn't on PATH); Found (Get-DFFoundCopy's
        results so far); Maybe (Get-DFMaybeBringer's result, once it's needed); Lost (the drives and shares on PATH that can't be reached, once they're needed).
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Makes an object, changes nothing.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][hashtable]$ToolDb)
    $programs = @($ToolDb.Values | Where-Object type -ne 'module')
    $sharing = @{}
    # A way of installing (script runs pwsh) isn't a tool whose program could be meant.
    foreach ($item in $programs) { if (-not $item.installerOnly) { $key = Get-DFProgramKey -Name $item.executable; $sharing[$key] = @($sharing[$key]) + $item.name } }
    # Source -> the package managers that keep what they install from it in a folder of their own, on PATH once they have loaded.
    $managers = @{}; $offPath = @{}
    foreach ($item in $ToolDb.Values) {
        foreach ($block in $item.installs) {
            if (-not $block) { continue }
            if ($block.foundAfterLoad) { $managers[$block.from] = @($managers[$block.from]) + $item.name }
            if ($block.offPath) { $offPath[$block.from] = @($offPath[$block.from]) + $item.name }
        }
    }
    $names = @($programs | ForEach-Object { $_.executable })
    $folders = @(Get-DFSearchFolder -AsShell)
    $quoted = @(Get-DFSearchFolder | Where-Object { $_ -notin $folders })
    # Every load adds this folder to PATH, so before one a program there is installed, and only this shell can't find it.
    $aside = @($quoted) + @(Get-DFXdgPath Bin) | Where-Object { $_ -notin $folders } | Select-Object -Unique
    [pscustomobject]@{
        ToolDb  = $ToolDb
        Entries = (Get-DFMachineRecordState).Tools ?? @{}
        Copies  = Find-DFProgramCopy -Name $names -Folder $folders
        Aside   = Find-DFProgramCopy -Name $names -Folder @($aside)
        Quoted  = $quoted
        Sharing = $sharing
        Manager = $managers
        OffPath = $offPath
        Found   = @{}
        Maybe   = $null
        Lost    = $null
    }
}

function Get-DFModulePresence {
    <#
    .SYNOPSIS
        Get-DFToolInventory's answer for a PowerShell module: found in a module folder, not found, or unknown when a module folder can't be reached.
    .PARAMETER Tool
        The tool record.
    .OUTPUTS
        See Get-DFToolInventory.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool)
    $answer = [pscustomobject]@{ Name = $Tool.name; Installed = $false; Available = $false; Path = ''; Why = ''; Because = ''; By = [string[]]@() }
    $lost = [System.Collections.Generic.List[string]]::new()
    foreach ($place in Get-DFSearchFolder -PathValue $Env:PSModulePath) {
        $folder = [IO.Path]::Combine($place, $Tool.executable)
        if (Test-DFModuleFolder -Path $folder) { $answer.Installed = $true; $answer.Available = $true; $answer.Path = $folder; return $answer }
        if (-not [IO.Directory]::Exists($place)) { $root = Get-DFUnreachableRoot -Path $place; if ($root -and $root -notin $lost) { $lost.Add($root) } }
    }
    if ($lost.Count) { $answer.Installed = $null; $answer.Available = $null; $answer.Why = Get-DFLostPlaceText -Root $lost.ToArray() }
    $answer
}

function Get-DFLostPlaceText {
    <#
    .SYNOPSIS
        Says that a tool may be on a drive or share that can't be reached, or in a folder that can't be read.
    .PARAMETER Root
        Drives and shares.
    .PARAMETER Folder
        Folders.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([AllowEmptyCollection()][string[]]$Root = @(), [AllowEmptyCollection()][string[]]$Folder = @())
    if ($Root) { "it may be on $(Join-DFNameList -Name $Root -Word 'or'), which can't be reached right now" }
    if ($Folder) { "it may be in $(Join-DFNameList -Name @($Folder | ForEach-Object { Format-DFHomePath $_ }) -Word 'or'), which can't be read" }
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
    $answer = [pscustomobject]@{ Name = $Tool.name; Installed = $false; Available = $false; Path = ''; Why = ''; Because = ''; By = [string[]]@() }
    $found = Get-DFFoundCopy -Tool $Tool -Lookup $Lookup
    $note = Get-DFProgramNote -Entry $Lookup.Entries[$Tool.name]
    $own = $found.Own; $noted = ${note}?.Exists
    $others = @($Lookup.Sharing[(Get-DFProgramKey -Name $Tool.executable)] | Where-Object { $_ -and $_ -ne $Tool.name })
    if ($others -and -not $Tool.installerOnly) {
        $known = Get-DFKnownCopy -Copy $own -Note $note -OtherTool $others -Lookup $Lookup
        $own = $known.Own; $noted = ${note}?.Same
        $unsure = $known.Unsure | Where-Object File -eq $found.First
        $hidden = @(Get-DFUnloadedBringer -Tool $Tool -Lookup $Lookup -Recorded)
        if ($known.Unsure -and -not $own -and -not ($noted -and $hidden)) {
            $answer.Installed = $null
            if ($unsure) { $answer.Available = $null }
            $answer.Because = 'Shared'
            $answer.Why = "$($Tool.executable) found; it could also be $(Join-DFNameList -Name @($others | ForEach-Object { "$_'s" }) -Word 'or')"
            return $answer
        }
        if ($unsure) { $answer.Available = $null }
    }
    if ($own -or $noted) {
        $answer.Installed = $true
        $answer.Path = if ($own) { ConvertTo-DFPath $own[0].Program } else { $note.Path }
        if ($found.First -and $found.First -in @($own | ForEach-Object { $_.File })) { $answer.Available = $true }
        else { $reason = Get-DFUnfoundReason -Tool $Tool -First $found.First -Lookup $Lookup; $answer.Why = $reason.Why; $answer.Because = $reason.Because; $answer.By = $reason.By }
        return $answer
    }
    $unknown = @(Get-DFUnsearchedPlace -Tool $Tool -Found $found -Note $note -Lookup $Lookup)
    if ($unknown) { $answer.Installed = $null }
    if ($found.Alias.Launcher -and $found.First -eq $found.Alias.Launcher) { $answer.Available = $null }
    $theirs = @($found.Other | ForEach-Object { "the $($Tool.executable) in $(Format-DFHomePath ([IO.Path]::GetDirectoryName($_.Program))) is another tool's" } | Select-Object -First 1)
    if ($found.Alias.Placeholder) { $theirs += "the $($Tool.executable) in $(Format-DFHomePath ([IO.Path]::GetDirectoryName($found.Alias.Placeholder))) is Windows' placeholder, which only opens the Store" }
    $answer.Why = @($unknown | ForEach-Object { $_.Why }) + $theirs -join '; '
    $manager = $unknown | Where-Object Because -eq 'Manager'
    if ($manager) { $answer.Because = 'Manager'; $answer.By = $manager.By }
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
        PATH, whosever it is); Unreachable (drives and shares a copy or a folder of the tool is on, that can't be reached); Unreadable (a folder of the tool that can't be read, if any); Alias (the empty file of a
        Windows app that isn't the tool, by kind: Get-DFAppAliasKind).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [Parameter(Mandatory)][pscustomobject]$Lookup)
    if ($Lookup.Found.ContainsKey($Tool.name)) { return $Lookup.Found[$Tool.name] }
    $own = [System.Collections.Generic.List[object]]::new(); $other = [System.Collections.Generic.List[object]]::new()
    $unreachable = [System.Collections.Generic.List[string]]::new(); $alias = @{ Placeholder = ''; Launcher = '' }
    $onPath = $Lookup.Copies[$Tool.executable]
    $paths = [System.Collections.Generic.List[string]]::new($onPath)
    $recorded = $Lookup.Entries[$Tool.name]?['programFolder']
    $unreadable = ''
    if ($recorded -or $Tool.programFolders) {
        $places = @(Get-DFSearchFolder -PathValue (@(foreach ($template in $Tool.programFolders) { Expand-DFNativePath $template }) + $recorded -join [IO.Path]::PathSeparator))
        foreach ($place in $places) { $root = Get-DFUnreachableRoot -Path $place; if ($root) { $unreachable.Add($root) } elseif (-not $unreadable) { $unreadable = Get-DFUnreadableFolder -Path $place } }
        foreach ($path in (Find-DFProgramCopy -Name $Tool.executable -Folder $places)[$Tool.executable]) { if ($path -notin $paths) { $paths.Add($path) } }
    }
    foreach ($path in @($Lookup.Aside[$Tool.executable]) + @(Get-DFScriptInstalledFile -Tool $Tool)) { if ($path -and $path -notin $paths) { $paths.Add($path) } }
    foreach ($path in $paths) {
        $copy = Resolve-DFProgramCopy -Path $path
        if ($copy.Unreachable) { $unreachable.Add($copy.Unreachable) }
        elseif ($copy.Missing) { continue }
        elseif ($kind = Get-DFAppAliasKind -AppAlias $Tool.appAlias -Path $path) { $alias[$kind] = $path }
        elseif (Test-DFOtherToolProgram -Tool $Tool -Program $copy.Program) { $other.Add($copy) }
        else { $own.Add($copy) }
    }
    $Lookup.Found[$Tool.name] = [pscustomobject]@{ Own = $own.ToArray(); Other = $other.ToArray(); First = $(if ($onPath.Count) { $onPath[0] } else { '' }); Unreachable = @($unreachable | Select-Object -Unique); Unreadable = $unreadable; Alias = $alias }
    $Lookup.Found[$Tool.name]
}

function Get-DFScriptInstalledFile {
    <#
    .SYNOPSIS
        The program a vendor's own installer script puts at a place the tool record names, when it's there.
    .PARAMETER Tool
        The tool record.
    .OUTPUTS
        System.String: its full path.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Tool)
    foreach ($source in $(if ($Tool.packages) { $Tool.packages.PSObject.Properties })) {
        $place = if ($source.Value -is [pscustomobject]) { $source.Value.PSObject.Properties['installed']?.Value }
        if (-not $place) { continue }
        $path = ConvertTo-DFPath (Expand-DFNativePath $place)
        if ([IO.File]::Exists($path)) { $path }
    }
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
        pscustomobject: Why, Because, By (see Get-DFToolInventory).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [AllowEmptyString()][string]$First, [Parameter(Mandatory)][pscustomobject]$Lookup)
    $reason = { param($Because, $Why, $By = @()) [pscustomobject]@{ Why = $Why; Because = $Because; By = [string[]]$By } }
    if ($First) { return & $reason 'Behind' "this shell finds $(Format-DFHomePath $First) first" }
    $hidden = @(Get-DFUnloadedBringer -Tool $Tool -Lookup $Lookup -Recorded)
    if ($hidden) { return & $reason 'Manager' "this shell can't find it, because $(Join-DFNameList -Name $hidden) $(if ($hidden.Count -eq 1) { "isn't" } else { "aren't" }) loaded" $hidden }
    $folders = @($Lookup.Found[$Tool.name].Own | ForEach-Object { [IO.Path]::GetDirectoryName($_.File) })
    if (@($folders | Where-Object { $_ -in $Lookup.Quoted })) { return & $reason 'Quoted' "this shell can't find it, because its folder is in quotes on PATH" }
    & $reason 'OffPath' "this shell can't find it, because its folder isn't on PATH"
}

function Get-DFUnsearchedPlace {
    <#
    .SYNOPSIS
        Where a program that wasn't found could still be, one line for each: a drive that can't be reached, behind an app's launcher, or with a package
        manager that isn't loaded.
    .PARAMETER Tool
        The tool record.
    .PARAMETER Found
        Get-DFFoundCopy's result.
    .PARAMETER Note
        Get-DFProgramNote's result, if any.
    .PARAMETER Lookup
        New-DFInventoryLookup's result.
    .OUTPUTS
        pscustomobject per place: Why, Because, By (see Get-DFToolInventory).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [Parameter(Mandatory)][pscustomobject]$Found, [AllowNull()][pscustomobject]$Note, [Parameter(Mandatory)][pscustomobject]$Lookup)
    $place = { param($Why, $Because = '', $By = @()) [pscustomobject]@{ Why = $Why; Because = $Because; By = [string[]]$By } }
    $roots = @(@($Found.Unreachable) + $(if ($Note) { Get-DFUnreachableRoot -Path $Note.Path }) | Where-Object { $_ } | Select-Object -Unique)
    $entry = $Lookup.Entries[$Tool.name]
    if ($entry) {
        # It was set up here, so a drive on PATH that is gone now may well have it. For every other tool, that would make each "no" unknown.
        if ($null -eq $Lookup.Lost) { $Lookup.Lost = @(Get-DFSearchFolder | Where-Object { -not [IO.Directory]::Exists($_) } | ForEach-Object { Get-DFUnreachableRoot -Path $_ } | Where-Object { $_ } | Select-Object -Unique) }
        $roots = @($roots + $Lookup.Lost | Select-Object -Unique)
    }
    $closed = @(@($Found.Unreadable) + $(if ($Note -and -not $Note.Exists) { Get-DFUnreadableFolder -Path ([IO.Path]::GetDirectoryName($Note.Path)) }) | Where-Object { $_ } | Select-Object -Unique)
    foreach ($text in Get-DFLostPlaceText -Root $roots -Folder $closed) { & $place $text }
    if ($Found.Alias.Launcher) { & $place "the $($Tool.executable) in $(Format-DFHomePath ([IO.Path]::GetDirectoryName($Found.Alias.Launcher))) only starts one that is installed, and may have none" }
    $hidden = @(Get-DFUnloadedBringer -Tool $Tool -Lookup $Lookup)
    if ($hidden) { return & $place "$(Join-DFNameList -Name $hidden) may have installed it, and $(if ($hidden.Count -eq 1) { "isn't" } else { "aren't" }) loaded in this shell" 'Manager' $hidden }
    $beside = @(foreach ($source in $(if ($Tool.packages) { $Tool.packages.PSObject.Properties })) { $Lookup.OffPath[$source.Name] }) | Where-Object { $_ -and $_ -in (Get-DFMaybeList -Lookup $Lookup) }
    if ($beside) { return & $place "$(Join-DFNameList -Name @($beside)) may have installed it in a folder that isn't on PATH" }
    $versions = if ($entry) { Get-DFVersionBringer -Tool $Tool -Lookup $Lookup }
    if ($versions) { & $place "it may have been installed with another version that $versions manages" }
}

function Get-DFVersionBringer {
    <#
    .SYNOPSIS
        The version manager behind a tool's package manager, when it's on this PC: each version of Node has its own npm programs, and a shell finds those of one.
    .PARAMETER Tool
        The tool record.
    .PARAMETER Lookup
        New-DFInventoryLookup's result.
    .OUTPUTS
        System.String; empty when there is none.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [Parameter(Mandatory)][pscustomobject]$Lookup)
    $chain = [System.Collections.Generic.List[string]]::new([string[]]@(Get-DFToolBringer -Tool $Tool))
    for ($n = 0; $n -lt $chain.Count; $n++) {
        $by = $Lookup.ToolDb[$chain[$n]]
        if (-not $by) { continue }
        if ($by.roles -and $by.roles.PSObject.Properties['version-manager'] -and $by.name -in (Get-DFMaybeList -Lookup $Lookup)) { return $by.name }
        foreach ($name in Get-DFPossibleBringer -Tool $by -Lookup $Lookup) { if ($name -notin $chain) { $chain.Add($name) } }
    }
    ''
}

function Get-DFMaybeList {
    <#
    .SYNOPSIS
        Get-DFMaybeBringer's result, worked out once for each inventory.
    .PARAMETER Lookup
        New-DFInventoryLookup's result.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Lookup)
    if ($null -eq $Lookup.Maybe) { $Lookup.Maybe = @(Get-DFMaybeBringer -Lookup $Lookup) }
    $Lookup.Maybe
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
    $maybe = @(Get-DFMaybeList -Lookup $Lookup)
    $names | Where-Object { $_ -in $maybe } | Sort-Object -Unique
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
    $names = [System.Collections.Generic.List[string]]::new([string[]]@(@($Lookup.Manager.Values) + @($Lookup.OffPath.Values) | ForEach-Object { $_ } | Where-Object { $_ }))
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
        if ($found.Own -or $found.Unreachable -or $found.Unreadable -or $found.Alias.Launcher -or (Get-DFProgramNote -Entry $Lookup.Entries[$name])?.Exists) { $null = $maybe.Add($name) }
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
