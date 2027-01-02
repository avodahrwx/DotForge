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
    .PARAMETER Lookup
        New-DFInventoryLookup's result, to answer from the same look as something else. Default: a new one.
    .OUTPUTS
        pscustomobject per tool: Name; Installed and Available ($true, $false, or $null for unknown); Path (the program, or the module's folder;
        empty unless installed); Why (what makes it unknown, or is worth saying; often empty); Because (the kind of reason, for code that acts on it: Shared
        when another tool has a program with that name, Manager when the package managers in By aren't loaded, Behind when this shell finds another copy
        first, Quoted or OffPath for its folder on PATH, NewShell when PATH changed after this shell was opened, Hidden when only its package manager's folder shows it, so that nothing but the status may count on it; empty for any other); By.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][AllowEmptyCollection()][pscustomobject[]]$Tool, [Parameter(Mandatory)][hashtable]$ToolDb, [pscustomobject]$Lookup)
    if (-not $Tool) { return }
    if (-not $Lookup) { $Lookup = New-DFInventoryLookup -ToolDb $ToolDb }
    foreach ($item in $Tool) {
        if ($item.type -eq 'module') { Get-DFModulePresence -Tool $item -Lookup $Lookup } else { Get-DFProgramPresence -Tool $item -Lookup $Lookup }
    }
}

function New-DFInventoryLookup {
    <#
    .SYNOPSIS
        What every answer about what is on this PC needs: the copies on PATH, the machine record, which tools share a program's name, and the package managers' folders. Make a new one to look again.
    .PARAMETER ToolDb
        Every tool record.
    .OUTPUTS
        pscustomobject: ToolDb; Entries; Copies (Find-DFProgramCopy's result for PATH); Aside (the same for folders this shell doesn't look in, and a new
        one may); Quoted (the folders that are in quotes on PATH); Fresh (the folders a new shell has on PATH and this one doesn't); Order (the folders a new shell looks in, first to last); ModuleFolder (the folders this shell looks for modules in); Sharing (Get-DFProgramKey -> tools); Manager (source -> package managers whose programs
        are only found once they have loaded); OffPath (source -> package managers that may use a folder that isn't on PATH); Bringer (source -> its package managers, each with Tool and Block); Finder (New-DFManagerFinder's result);
        and what was worked out so far: Found (Get-DFFoundCopy), Here (Find-DFInstallation), Maybe (Get-DFMaybeBringer), Lost (Get-DFLostRoot), Place (Get-DFPackagePlace), Folder (a package manager's folder -> the names in it), Closed (the
        same -> what can't be read), Package (Get-DFToolPackage), PackageTool (Get-DFPackageTool), Product (Get-DFWindowsProduct), ProductName
        (Test-DFProductOfTool), Drive (Get-DFDriveTarget).
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Makes an object, changes nothing.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][hashtable]$ToolDb)
    $programs = @($ToolDb.Values | Where-Object type -ne 'module')
    $sharing = @{}
    # A way of installing (script runs pwsh) isn't a tool whose program could be meant.
    foreach ($item in $programs) { if (-not $item.installerOnly) { $key = Get-DFProgramKey -Name $item.executable; $sharing[$key] = @($sharing[$key]) + $item.name } }
    # Source -> the package managers that keep what they install from it in a folder of their own, on PATH once they have loaded.
    $managers = @{}; $offPath = @{}; $bringer = @{}
    foreach ($item in $ToolDb.Values) {
        foreach ($block in $item.installs) {
            if (-not $block) { continue }
            $bringer[$block.from] = @($bringer[$block.from] | Where-Object { $_ }) + [pscustomobject]@{ Tool = $item; Block = $block }
            if ($block.foundAfterLoad) { $managers[$block.from] = @($managers[$block.from]) + $item.name }
            if ($block.offPath) { $offPath[$block.from] = @($offPath[$block.from]) + $item.name }
        }
    }
    $names = @($programs | ForEach-Object { $_.executable })
    $folders = @(Get-DFSearchFolder -AsShell)
    $quoted = @(Get-DFSearchFolder | Where-Object { $_ -notin $folders })
    $registry = @(Get-DFSearchFolder -AsShell -PathValue ([Environment]::ExpandEnvironmentVariables("$(Get-DFRegistryPath)")))
    $fresh = @($registry | Where-Object { $_ -notin $folders })
    # Every load adds this folder to PATH, so before one a program there is installed, and only this shell can't find it.
    $bin = Get-DFXdgPath Bin
    $aside = @($quoted) + $fresh + $bin | Where-Object { $_ -notin $folders } | Select-Object -Unique
    $lookup = [pscustomobject]@{
        ToolDb  = $ToolDb
        Entries = (Get-DFMachineRecordState).Tools ?? @{}
        Copies  = Find-DFProgramCopy -Name $names -Folder $folders
        Aside   = Find-DFProgramCopy -Name $names -Folder @($aside)
        Quoted  = $quoted
        Fresh   = $fresh
        Order   = @(Get-DFNewShellFolder -Here $folders -Registry $registry) + $bin
        ModuleFolder = @(Get-DFSearchFolder -PathValue $Env:PSModulePath)
        Sharing = $sharing
        Manager = $managers
        OffPath = $offPath
        Bringer = $bringer
        Finder  = New-DFManagerFinder -ToolDb $ToolDb
        Found = @{}; Here = @{}; Maybe = $null; Lost = @{}; Place = $null; Folder = @{}; Closed = @{}; Package = @{}; PackageTool = $null; Product = $null; ProductName = @{}; Drive = @{}
    }
    # Where a package manager's folder depends on another program, that is looked up here too.
    $lookup.Finder.Inventory = $lookup
    $lookup
}

function Get-DFNewShellFolder {
    <#
    .SYNOPSIS
        The folders a new shell looks in, in order, as far as this shell can tell: PATH as Windows has it now, with the ones that only this shell has where they are here, before or after it.
    .PARAMETER Here
        This shell's folders.
    .PARAMETER Registry
        The folders in Windows' own PATH.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([AllowEmptyCollection()][string[]]$Here = @(), [AllowEmptyCollection()][string[]]$Registry = @())
    $n = 0
    while ($n -lt $Here.Count -and $Here[$n] -notin $Registry) { $n++ }
    # Your profile and DotForge put them there, and will do so again.
    @($Here | Select-Object -First $n) + @($Registry) + @($Here | Select-Object -Skip $n | Where-Object { $_ -notin $Registry })
}

function Get-DFSharingTool {
    <#
    .SYNOPSIS
        The other tools whose program has the same name as this one's.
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
    if (-not $Tool.installerOnly) { $Lookup.Sharing[(Get-DFProgramKey -Name $Tool.executable)] | Where-Object { $_ -and $_ -ne $Tool.name } }
}

function Get-DFLostRoot {
    <#
    .SYNOPSIS
        The drives and shares on this shell's PATH, or among its module folders, that can't be reached right now.
    .PARAMETER Lookup
        New-DFInventoryLookup's result, which keeps the answer.
    .PARAMETER Module
        The module folders.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Lookup, [switch]$Module)
    $key = if ($Module) { 'Module' } else { 'Program' }
    if (-not $Lookup.Lost.ContainsKey($key)) {
        $folders = if ($Module) { $Lookup.ModuleFolder } else { Get-DFSearchFolder }
        $Lookup.Lost[$key] = [string[]]@($folders | Where-Object { -not [IO.Directory]::Exists($_) } | ForEach-Object { Get-DFUnreachableRoot -Path $_ } | Where-Object { $_ } | Select-Object -Unique)
    }
    $Lookup.Lost[$key]
}

function Get-DFModulePresence {
    <#
    .SYNOPSIS
        Get-DFToolInventory's answer for a PowerShell module: found in a module folder, not found, or unknown when a module folder can't be reached.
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
    $here = Find-DFInstallation -Tool $Tool -Lookup $Lookup
    if ($here.Copies) {
        $answer.Installed = $true; $answer.Available = [bool]$here.Resolved; $answer.Path = $here.Copies[0].Path
        if (-not $here.Resolved) { $answer.Why = "this shell can't find it, because its folder isn't on PSModulePath"; $answer.Because = 'Hidden' }
        return $answer
    }
    $lost = @(Get-DFLostRoot -Lookup $Lookup -Module)
    if ($lost) { $answer.Installed = $null; $answer.Available = $null; $answer.Why = Get-DFLostPlaceText -Root $lost }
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
    .PARAMETER Start
        How the sentence starts.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([AllowEmptyCollection()][string[]]$Root = @(), [AllowEmptyCollection()][string[]]$Folder = @(), [string]$Start = 'it may be')
    if ($Root) { "$Start on $(Join-DFNameList -Name $Root -Word 'or'), which can't be reached right now" }
    if ($Folder) { "$Start in $(Join-DFNameList -Name @($Folder | ForEach-Object { Format-DFHomePath $_ }) -Word 'or'), which can't be read" }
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
    $here = Find-DFInstallation -Tool $Tool -Lookup $Lookup
    $own = @($here.Copies | Where-Object Kind -eq 'Own'); $unsure = @($here.Copies | Where-Object Kind -eq 'Unsure')
    # What this shell finds could be another tool's.
    if ($unsure -and $here.Resolved -in $unsure) { $answer.Available = $null }
    if ($own) {
        $answer.Installed = $true; $answer.Path = if ($here.InUse -and $here.InUse -in $own) { $here.InUse.Path } else { $own[0].Path }
        if ($here.Resolved -and $here.Resolved -in $own) { $answer.Available = $true }
        else { $reason = Get-DFUnfoundReason -Tool $Tool -Copy $own[0] -First $found.First -Lookup $Lookup; $answer.Why = $reason.Why; $answer.Because = $reason.Because; $answer.By = $reason.By }
        return $answer
    }
    if ($unsure) {
        $answer.Installed = $null; $answer.Because = 'Shared'
        $answer.Why = "$($Tool.executable) found; it could also be $(Join-DFNameList -Name @(Get-DFSharingTool -Tool $Tool -Lookup $Lookup | ForEach-Object { "$_'s" }) -Word 'or')"
        return $answer
    }
    $unknown = @(Get-DFUnsearchedPlace -Tool $Tool -Found $found -Note $note -Lookup $Lookup)
    if ($unknown) { $answer.Installed = $null }
    if ($found.Alias.Launcher -and $found.First -eq $found.Alias.Launcher) { $answer.Available = $null }
    $theirs = @($found.Other | ForEach-Object { "the $($Tool.executable) in $(Format-DFHomePath ([IO.Path]::GetDirectoryName($_.Program))) $(if ($_.App) { "belongs to $($_.App)" } else { "is another tool's" })" } | Select-Object -First 1)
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
        pscustomobject: Own (Resolve-DFProgramCopy objects, PATH first); Other (another Windows app's, or beside a file that makes them another tool's); First (the first copy on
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
        elseif ($kind = Get-DFAppAliasKind -AppAlias $Tool.appAlias -Path $path) {
            if ($kind -in 'Own', 'Other') { $copy.App = (@(Get-DFAppOfFile -Path $path)[0] -split '\.')[-1] }
            if ($kind -eq 'Own') { $own.Add($copy) } elseif ($kind -eq 'Other') { $other.Add($copy) } else { $alias[$kind] = $path }
        }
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
        A package's own folder tells, and the file DotForge noted when it
        installed a tool, while it has the same date and size. That a tool was
        once set up doesn't.
    .PARAMETER Tool
        The tool record.
    .PARAMETER Copy
        The copies found (Get-DFFoundCopy's Own).
    .PARAMETER Note
        This tool's Get-DFProgramNote, if any.
    .PARAMETER OtherTool
        The names of the other tools with that program.
    .PARAMETER Lookup
        New-DFInventoryLookup's result.
    .OUTPUTS
        pscustomobject: Own; Unsure; Theirs (in the package of one of the other tools). A copy that DotForge noted for another tool is in none of them.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][pscustomobject]$Tool,
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Copy,
        [AllowNull()][pscustomobject]$Note,
        [Parameter(Mandatory)][string[]]$OtherTool,
        [Parameter(Mandatory)][pscustomobject]$Lookup
    )
    $mine = if (${Note}?.Same) { $Note.Path }
    $theirs = @($OtherTool | ForEach-Object { Get-DFProgramNote -Entry $Lookup.Entries[$_] } | Where-Object Same | ForEach-Object { $_.Path })
    $result = [pscustomobject]@{ Own = [System.Collections.Generic.List[object]]::new(); Unsure = [System.Collections.Generic.List[object]]::new(); Theirs = [System.Collections.Generic.List[object]]::new() }
    foreach ($item in $Copy) {
        $real = if ($item.Followed) { Get-DFTruePath -Path $item.Program } else { '' }
        $owner = if ($real) { Get-DFPackageOfPath -Path $real -Lookup $Lookup }
        $whose = @(if ($owner) { Get-DFPackageTool -Owner $owner -Lookup $Lookup })
        if (($mine -and $real -eq $mine) -or $Tool.name -in $whose) { $result.Own.Add($item) }
        elseif (@($whose | Where-Object { $_ -in $OtherTool })) { $result.Theirs.Add($item) }
        elseif (-not $real -or $real -notin $theirs) { $result.Unsure.Add($item) }
    }
    $result
}

function Get-DFUnfoundReason {
    <#
    .SYNOPSIS
        Why this shell can't find a program that is installed.
    .PARAMETER Tool
        The tool record.
    .PARAMETER Copy
        The installation (Find-DFInstallation).
    .PARAMETER First
        The copy this shell finds instead, if any.
    .PARAMETER Lookup
        New-DFInventoryLookup's result.
    .OUTPUTS
        pscustomobject: Why, Because, By (see Get-DFToolInventory).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [Parameter(Mandatory)][pscustomobject]$Copy, [AllowEmptyString()][string]$First, [Parameter(Mandatory)][pscustomobject]$Lookup)
    $reason = { param($Because, $Why, $By = @()) [pscustomobject]@{ Why = $Why; Because = $Because; By = [string[]]$By } }
    if ($First) { return & $reason 'Behind' "this shell finds $(Format-DFHomePath $First) first" }
    if ($Copy.Hidden) {
        if ($Copy.Manager.Loads -and -not (Test-DFToolActive $Copy.Manager.Name)) { return & $reason 'Hidden' "this shell can't find it, because $($Copy.Manager.Name) isn't loaded" @($Copy.Manager.Name) }
        return & $reason 'Hidden' "this shell can't find it, because its folder isn't on PATH"
    }
    $hidden = @(Get-DFUnloadedBringer -Tool $Tool -Lookup $Lookup -Recorded)
    if ($hidden) { return & $reason 'Manager' "this shell can't find it, because $(Join-DFNameList -Name $hidden) $(if ($hidden.Count -eq 1) { "isn't" } else { "aren't" }) loaded" $hidden }
    $folders = @($Copy.Files | ForEach-Object { [IO.Path]::GetDirectoryName($_) })
    if (@($folders | Where-Object { $_ -in $Lookup.Fresh })) { return & $reason 'NewShell' 'its folder was added to PATH after this shell was opened: a new shell finds it' }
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
        $roots = @($roots + @(Get-DFLostRoot -Lookup $Lookup) | Select-Object -Unique)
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
