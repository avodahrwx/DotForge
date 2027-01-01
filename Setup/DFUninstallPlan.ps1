#Requires -Version 7.2

# What an uninstall would take, before anyone is asked. Three questions, each with its own answer: which package the package manager removes, which
# installation that is, and what else it touches. "Not certain" never becomes "certain" on the way, and an uncertain one is never picked by leaving
# the others out. It only looks: no program is started but the package managers' own lists.
# See docs/superpowers/specs/2027-01-01-install-notes-design.md (C2, C4, C5).

function New-DFUninstallLookup {
    <#
    .SYNOPSIS
        What the uninstall plans of one moment need. Make a new one to look again.
    .PARAMETER ToolDb
        Every tool record.
    .OUTPUTS
        pscustomobject: ToolDb; Inventory (New-DFInventoryLookup); Finder (New-DFManagerFinder); Place (Get-DFPackagePlace's result, once it's needed).
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Makes an object, changes nothing.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][hashtable]$ToolDb)
    [pscustomobject]@{ ToolDb = $ToolDb; Inventory = New-DFInventoryLookup -ToolDb $ToolDb; Finder = New-DFManagerFinder -ToolDb $ToolDb; Place = $null }
}

function Get-DFPackagePlace {
    <#
    .SYNOPSIS
        The folders in which each package has a folder of its own: installs.putsIn with {id} in it.
    .PARAMETER Lookup
        New-DFUninstallLookup's result.
    .OUTPUTS
        pscustomobject: Manager (its name); Root (the real folder that holds the packages' folders); End (what follows the id in a folder's name, such as _*).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Lookup)
    if ($null -eq $Lookup.Place) {
        $Lookup.Place = @(foreach ($tool in $Lookup.ToolDb.Values) {
            foreach ($template in @($tool.installs | Where-Object { $_ } | ForEach-Object { $_.putsIn }) -like '*{id}*') {
                $start, $end = $template -split '\{id\}', 2
                foreach ($root in Resolve-DFManagerTemplate -Template $start.TrimEnd('/', '\') -Manager $tool -Finder $Lookup.Finder) { [pscustomobject]@{ Manager = $tool.name; Root = $root; End = $end } }
            }
        })
    }
    $Lookup.Place
}

function Get-DFPackageOfPath {
    <#
    .SYNOPSIS
        The package in whose own folder a file or folder lies.
    .PARAMETER Path
        A real path, without links.
    .PARAMETER Lookup
        New-DFUninstallLookup's result.
    .OUTPUTS
        pscustomobject: Manager; Root (the folder that holds the packages' folders); Folder (the package's, by name); End; Name (the package, as far as the folder's name says). Nothing when it lies in none.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][pscustomobject]$Lookup)
    $separator = [IO.Path]::DirectorySeparatorChar
    foreach ($place in Get-DFPackagePlace -Lookup $Lookup) {
        $root = "$($place.Root.TrimEnd($separator))$separator"
        if (-not $Path.StartsWith($root, [StringComparison]::OrdinalIgnoreCase)) { continue }
        $folder = $Path.Substring($root.Length).Split($separator)[0]
        return [pscustomobject]@{ Manager = $place.Manager; Root = $place.Root; Folder = $folder; End = $place.End; Name = $(if ($place.End -match '^(.)\*$' -and $folder.IndexOf($Matches[1]) -gt 0) { $folder.Substring(0, $folder.IndexOf($Matches[1])) } else { $folder }) }
    }
}

function Test-DFPackageFolderName {
    <#
    .SYNOPSIS
        Whether a folder's name is the one a package manager gives a package.
    .PARAMETER Folder
        The folder's name.
    .PARAMETER Id
        The package's id, with or without its feed.
    .PARAMETER End
        What follows the id, from Get-DFPackagePlace.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][string]$Folder, [Parameter(Mandatory)][string]$Id, [AllowEmptyString()][string]$End)
    $Folder -like "$([WildcardPattern]::Escape(($Id -split '/')[-1]))$End"
}

function Get-DFInstallationHere {
    <#
    .SYNOPSIS
        The installations of a tool on this PC, as the status finds them, and whose folder each is in.
    .PARAMETER Tool
        The tool record.
    .PARAMETER Lookup
        New-DFUninstallLookup's result.
    .OUTPUTS
        pscustomobject: Copies (Path, as shown; Real, without links; Owner, from Get-DFPackageOfPath; Version, a module's); InUse (the Path of the one in use; empty when that isn't known);
        Unknown (where it could be that nobody can look right now, per place: Why; By, the package managers that would have to be loaded).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [Parameter(Mandatory)][pscustomobject]$Lookup)
    $copies = [System.Collections.Generic.List[object]]::new()
    $add = {
        param([string]$Path, [string]$Real, [string]$Version = '')
        if ($Real -and $Real -notin @($copies | ForEach-Object { $_.Real })) { $copies.Add([pscustomobject]@{ Path = ConvertTo-DFPath $Path; Real = $Real; Owner = Get-DFPackageOfPath -Path $Real -Lookup $Lookup; Version = $Version }) }
    }
    if ($Tool.type -eq 'module') {
        $lost = @(foreach ($place in Get-DFSearchFolder -PathValue $Env:PSModulePath) {
            $folder = [IO.Path]::Combine($place, $Tool.executable)
            if (-not [IO.Directory]::Exists($place)) { Get-DFUnreachableRoot -Path $place; continue }
            if (-not (Test-DFModuleFolder -Path $folder)) { continue }
            $versions = @([IO.Directory]::GetDirectories($folder) | ForEach-Object { [IO.Path]::GetFileName($_) } | Where-Object { $_ -as [version] } | Sort-Object { [version]$_ } -Descending)
            & $add $folder (Get-DFRealPath -Path $folder) $(if ($versions.Count -gt 1) { "versions $(Join-DFNameList -Name $versions)" } elseif ($versions) { "version $versions" })
        }) | Where-Object { $_ } | Select-Object -Unique
        return [pscustomobject]@{ Copies = $copies.ToArray(); InUse = $(if ($copies.Count) { $copies[0].Path } else { '' }); Unknown = @(if ($lost -and -not $copies.Count) { [pscustomobject]@{ Why = Get-DFLostPlaceText -Root @($lost); By = @() } }) }
    }
    $inventory = $Lookup.Inventory
    $entry = $inventory.Entries[$Tool.name]
    $found = Get-DFFoundCopy -Tool $Tool -Lookup $inventory
    $note = Get-DFProgramNote -Entry $entry
    $own = $found.Own
    $others = @($inventory.Sharing[(Get-DFProgramKey -Name $Tool.executable)] | Where-Object { $_ -and $_ -ne $Tool.name })
    if ($others -and -not $Tool.installerOnly) { $known = Get-DFKnownCopy -Copy $own -Note $note -OtherTool $others -Lookup $inventory; $own = @($known.Own) + @($known.Unsure) }
    foreach ($copy in $own) { & $add $copy.Program (Resolve-DFProgramFolderLink -Path $(if ($copy.Followed) { $copy.Program } else { $copy.File })) }
    if (${note}?.Exists) { & $add $note.Path (Resolve-DFProgramFolderLink -Path $note.Path) }
    # The folder DotForge puts first for this tool, else what this shell finds first.
    $first = @($own | Where-Object { $entry -and $entry['programFolder'] -and [IO.Path]::GetDirectoryName($_.File) -eq $entry['programFolder'] }) + @($own | Where-Object File -eq $found.First) | Select-Object -First 1
    $unknown = @(if (-not $copies.Count) { Get-DFUnsearchedPlace -Tool $Tool -Found $found -Note $note -Lookup $inventory })
    [pscustomobject]@{ Copies = $copies.ToArray(); InUse = $(if ($first) { ConvertTo-DFPath $first.Program } elseif ($copies.Count -eq 1) { $copies[0].Path } else { '' }); Unknown = $unknown }
}

function Find-DFPackageFolderProgram {
    <#
    .SYNOPSIS
        A tool's program in the folder of one package, or in the one folder its manager puts programs in, when this shell doesn't look there.
    .PARAMETER Tool
        The tool record.
    .PARAMETER Found
        Find-DFToolSource's result.
    .PARAMETER Lookup
        New-DFUninstallLookup's result.
    .OUTPUTS
        System.String: its real path, the newest in each of those folders. Nothing when there is none.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [Parameter(Mandatory)][pscustomobject]$Found, [Parameter(Mandatory)][pscustomobject]$Lookup)
    if ($Tool.type -eq 'module') { return }
    $name = if ([IO.Path]::HasExtension($Tool.executable)) { $Tool.executable } else { "$($Tool.executable).exe" }
    $newest = { param($Files) foreach ($file in $Files | Sort-Object LastWriteTimeUtc -Descending | Select-Object -First 1) { Resolve-DFProgramFolderLink -Path $file.FullName } }
    foreach ($place in Get-DFPackagePlace -Lookup $Lookup | Where-Object Manager -eq $Found.Manager.name) {
        foreach ($folder in Get-ChildItem -LiteralPath $place.Root -Directory -ErrorAction Ignore | Where-Object { Test-DFPackageFolderName -Folder $_.Name -Id $Found.Id -End $place.End }) {
            & $newest (Get-ChildItem -LiteralPath $folder.FullName -Filter $name -File -Recurse -Depth 4 -ErrorAction Ignore)
        }
    }
    foreach ($folder in Get-DFManagerFolder -Manager ([pscustomobject]@{ Tool = $Found.Manager; Block = $Found.Block }) -Finder $Lookup.Finder) { & $newest (Get-ChildItem -LiteralPath $folder -Filter $name -File -ErrorAction Ignore) }
}

function Get-DFInstallationFolder {
    <#
    .SYNOPSIS
        What tells one installation from another: the package's own folder, or the folder the program is in. Several files in one are one installation.
    .PARAMETER Path
        The program's real path, without links.
    .PARAMETER Lookup
        New-DFUninstallLookup's result.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][pscustomobject]$Lookup)
    $owner = Get-DFPackageOfPath -Path $Path -Lookup $Lookup
    if ($owner) { [IO.Path]::Combine($owner.Root, $owner.Folder) } else { [IO.Path]::GetDirectoryName($Path) }
}

function Test-DFCopyFromPackage {
    <#
    .SYNOPSIS
        Whether an installation is certainly what a package put there: it's in the package's own folder, in the folder its manager puts every program in, or it's the
        unchanged file DotForge noted when it installed that package.
    .PARAMETER Copy
        One of Get-DFInstallationHere's Copies.
    .PARAMETER Tool
        The tool record.
    .PARAMETER Found
        Find-DFToolSource's result.
    .PARAMETER Lookup
        New-DFUninstallLookup's result.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][pscustomobject]$Copy, [Parameter(Mandatory)][pscustomobject]$Tool, [Parameter(Mandatory)][pscustomobject]$Found, [Parameter(Mandatory)][pscustomobject]$Lookup)
    if ($Copy.Owner) { return $Copy.Owner.Manager -eq $Found.Manager.name -and (Test-DFPackageFolderName -Folder $Copy.Owner.Folder -Id $Found.Id -End $Copy.Owner.End) }
    $separator = [IO.Path]::DirectorySeparatorChar
    foreach ($folder in Get-DFManagerFolder -Manager ([pscustomobject]@{ Tool = $Found.Manager; Block = $Found.Block }) -Finder $Lookup.Finder) {
        if ($Copy.Real.StartsWith("$($folder.TrimEnd($separator))$separator", [StringComparison]::OrdinalIgnoreCase)) { return $true }
    }
    # A vendor's installer script always puts it at one place, which its record names.
    $package = $Tool.packages?.PSObject.Properties[$Found.Source]?.Value
    $place = if ($package -is [pscustomobject]) { $package.PSObject.Properties['installed']?.Value }
    if ($place -and (ConvertTo-DFPath (Expand-DFNativePath $place)) -eq $Copy.Path) { return $true }
    $note = Get-DFProgramNote -Entry $Lookup.Inventory.Entries[$Tool.name]
    [bool](${note}?.Same -and $note.Path -eq $Copy.Real -and (Test-DFNotedPackage -Entry $Lookup.Inventory.Entries[$Tool.name] -Found $Found))
}

function Get-DFUninstallPlan {
    <#
    .SYNOPSIS
        What uninstalling a tool would take: the package, the installation, and what else it touches. Changes nothing.
    .PARAMETER Tool
        The tool record.
    .PARAMETER Lookup
        New-DFUninstallLookup's result.
    .PARAMETER Cache
        The package managers' lists of one moment (Get-DFManagerInstalled).
    .PARAMETER ToolsPath
        Tools folder, when not the module's.
    .OUTPUTS
        pscustomobject: Tool; Program name (Called); Found (Find-DFToolSource's result); Noted (it's the package DotForge noted when it installed the tool); Program (the Path of the installation that goes, when it's certain);
        Version (a module's versions); Others (the installations that stay); Here (every installation found); InUse; Managed (DotForge manages the tool); Listed (other packages for the same program: Manager, Id, Installed, Block); Unknown;
        State: Certain; One (a single program, and nothing connects it to the package); None; Unknown (none found, and not every place could be looked in); Elsewhere (it's in another package's folder);
        Several (and no way to tell); Listed (several packages for one program); Unlisted (the manager can't say what it installed); Unasked (the list of another package manager failed: Silent names it);
        Gone (no package manager has it).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [Parameter(Mandatory)][pscustomobject]$Lookup, [Parameter(Mandatory)][hashtable]$Cache, [string]$ToolsPath)
    $pathArgs = if ($ToolsPath) { @{ ToolsPath = $ToolsPath } } else { @{} }
    $found = Find-DFToolSource -Tool $Tool -ToolDb $Lookup.ToolDb -Cache $Cache @pathArgs
    $plan = [pscustomobject]@{
        Tool = $Tool.name; Called = [IO.Path]::GetFileNameWithoutExtension($Tool.executable); Found = $found; Noted = $false; State = 'Gone'; Program = ''; Version = ''
        Others = [string[]]@(); Here = [object[]]@(); InUse = ''; Listed = [object[]]@(); Silent = [string[]]@(); Unknown = ''
        Managed = Test-DFManagedEntry -Entry $Lookup.Inventory.Entries[$Tool.name]
    }
    if (-not $found.Manager) { return $plan }
    $plan.Noted = Test-DFNotedPackage -Entry $Lookup.Inventory.Entries[$Tool.name] -Found $found
    $here = Get-DFInstallationHere -Tool $Tool -Lookup $Lookup
    $plan.InUse = $here.InUse; $plan.Here = $here.Copies
    $mine = @($here.Copies | Where-Object { Test-DFCopyFromPackage -Copy $_ -Tool $Tool -Found $found -Lookup $Lookup })
    # Also those this shell doesn't find: a package can be there for you and for everyone, and the manager may take the other one.
    $hidden = @(Find-DFPackageFolderProgram -Tool $Tool -Found $found -Lookup $Lookup | Where-Object { $_ -notin @($mine | ForEach-Object { $_.Real }) })
    $rest = @($here.Copies | Where-Object { $_ -notin $mine })
    $overlaps = @((Get-DFPackageRef $Tool.packages?.PSObject.Properties[$found.Source]?.Value).Overlaps)
    $plan.Listed = @(if ($overlaps) { Get-DFManagerInstalled -Manager $found.Manager -Block $found.Block -Cache $Cache -ToolDb $Lookup.ToolDb | Where-Object Id -in $overlaps | ForEach-Object { [pscustomobject]@{ Manager = $found.Manager; Id = $_.Id; Installed = $_.Installed; Block = $found.Block } } })
    $spots = @(@($mine | ForEach-Object { $_.Real }) + $hidden | ForEach-Object { Get-DFInstallationFolder -Path $_ -Lookup $Lookup } | Select-Object -Unique)
    if ($spots.Count -gt 1) {
        $known = @($here.Copies | ForEach-Object { $_.Real })
        $plan.Here = @($here.Copies) + @($hidden | Where-Object { $_ -notin $known } | ForEach-Object { [pscustomobject]@{ Path = $_; Real = $_; Owner = $null; Version = '' } })
        $plan.Others = [string[]]@($plan.Here | ForEach-Object { $_.Path })
        $plan.State = 'Several'
        return $plan
    }
    if ($mine -or $hidden) {
        # Without a folder of its own for the package, the real path says more: fnm gives each shell another link to the same Node.
        $plan.Program = if (-not $mine) { $hidden[0] } elseif ($mine[0].Owner) { $mine[0].Path } else { $mine[0].Real }
        if ($mine -and $plan.InUse -in @($mine | ForEach-Object { $_.Path })) { $plan.InUse = $plan.Program }
        $plan.Version = if ($mine) { $mine[0].Version } else { '' }
        $plan.Others = [string[]]@($rest | ForEach-Object { $_.Path })
        $plan.State = if ($plan.Listed) { 'Listed' } else { 'Certain' }
        return $plan
    }
    $plan.Others = [string[]]@($rest | ForEach-Object { $_.Path })
    # Nothing shows which one it is. Then another package that is listed for the tool can be the one that put it there.
    if (-not $plan.Listed) {
        $plan.Listed = @(Find-DFToolSource -Tool $Tool -ToolDb $Lookup.ToolDb -Cache $Cache -All @pathArgs | Where-Object { $_.Installed -and "$($_.Manager.name)|$($_.Id)" -ne "$($found.Manager.name)|$($found.Id)" } | ForEach-Object { [pscustomobject]@{ Manager = $_.Manager; Id = $_.Id; Installed = $_.Installed; Block = $_.Block } })
    }
    $unasked = Get-DFUnaskedPlace -Tool $Tool -Unknown $here.Unknown -ToolDb $Lookup.ToolDb -Cache $Cache
    $plan.Silent = $unasked.Silent; $plan.Unknown = $unasked.Unknown
    $elsewhere = @($rest | Where-Object Owner)
    $places = @($rest | ForEach-Object { if ($_.Owner) { Get-DFInstallationFolder -Path $_.Real -Lookup $Lookup } else { $_.Real } } | Select-Object -Unique)
    $plan.State = if (-not $found.Block.list) { 'Unlisted' }
        elseif ($rest -and $elsewhere.Count -eq $rest.Count) { 'Elsewhere' }
        elseif ($places.Count -gt 1) { 'Several' }
        elseif ($plan.Listed) { 'Listed' }
        elseif ($plan.Silent) { 'Unasked' }
        elseif ($rest) { 'One' }
        elseif ($plan.Unknown) { 'Unknown' }
        else { 'None' }
    $plan
}

function Get-DFUnaskedPlace {
    <#
    .SYNOPSIS
        Where an installation of a tool can still be, after each of its package managers was asked. One that answered needn't be loaded to be ruled out; one whose list failed is no "no".
    .PARAMETER Tool
        The tool record.
    .PARAMETER Unknown
        Get-DFInstallationHere's Unknown.
    .PARAMETER ToolDb
        Every tool record.
    .PARAMETER Cache
        The lists, as Find-DFToolSource -All left them.
    .OUTPUTS
        pscustomobject: Silent (the package managers whose list failed); Unknown (text, empty when every place was looked in).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [AllowEmptyCollection()][object[]]$Unknown = @(), [Parameter(Mandatory)][hashtable]$ToolDb, [Parameter(Mandatory)][hashtable]$Cache)
    $managers = @(foreach ($source in $(if ($Tool.packages) { $Tool.packages.PSObject.Properties })) {
        foreach ($manager in Get-DFSourceManager -Source $source.Name -ToolDb $ToolDb) {
            $block = Get-DFInstallBlock -Manager $manager -Source $source.Name
            [pscustomobject]@{ Name = $manager.name; Key = "$($manager.name)|$($block.from)|list"; Lists = [bool]$block.list }
        }
    })
    $silent = @($managers | Where-Object { $Cache["$($_.Key)|failed"] } | ForEach-Object { $_.Name } | Select-Object -Unique)
    $answered = @($managers | Where-Object { $_.Lists -and $_.Name -notin $silent } | ForEach-Object { $_.Name })
    [pscustomobject]@{
        Silent = [string[]]$silent
        Unknown = @($Unknown | Where-Object { -not $_.By -or @($_.By | Where-Object { $_ -notin $answered }) } | ForEach-Object { $_.Why }) -join '; '
    }
}

function Get-DFUninstallAnswer {
    <#
    .SYNOPSIS
        Whether a plan may be carried out, and why not, or what isn't known. The one home of that table (C5); it looks nothing up.
    .PARAMETER Plan
        Get-DFUninstallPlan's result.
    .PARAMETER For
        Remove: someone named the tool. Prune: DotForge offers it, so it has to be certain.
    .OUTPUTS
        pscustomobject: Go; Text (a sentence without a period; empty when all is certain).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Plan, [Parameter(Mandatory)][ValidateSet('Remove', 'Prune')][string]$For)
    $manager = ${Plan}.Found.Manager?.name
    $name = $Plan.Called
    $listed = "$manager lists $(Format-DFListedPackage -Package $Plan.Found)"
    $text = switch ($Plan.State) {
        'Certain' { '' }
        'One' { "$manager doesn't say where it put this. The only $name here is $(Format-DFHomePath $Plan.Others[0])" }
        'None' { "No $name was found on this PC. Uninstalling removes what $manager still has of it" }
        'Unknown' { "No $name was found. $($Plan.Unknown.Substring(0, 1).ToUpperInvariant())$($Plan.Unknown.Substring(1))" }
        'Elsewhere' { $owner = @($Plan.Here | Where-Object Owner)[0].Owner; "$listed, and the $name here is $($owner.Manager)'s ($($owner.Name))" }
        'Several' { "$listed, and there are $($Plan.Here.Count) installations of $name here. DotForge can't tell which one that is" }
        'Listed' {
            # One manager is named once; with several, each says what it lists.
            $packages = @([pscustomobject]@{ Manager = $Plan.Found.Manager; Id = $Plan.Found.Id; Installed = $Plan.Found.Installed }) + $Plan.Listed
            $parts = @(foreach ($group in $packages | Group-Object { $_.Manager.name }) { "$($group.Name) lists $(Join-DFNameList -Name @($group.Group | ForEach-Object { Format-DFListedPackage -Package $_ }))" })
            "$(Join-DFNameList -Name $parts) for the same $name, and DotForge can't tell what uninstalling one does to the other"
        }
        'Unlisted' { "$manager can't say what it installed, and $(if ($Plan.Here) { "the $name here isn't in its folder" } else { "no $name was found in its folder" })" }
        'Unasked' { "$listed, and $(Join-DFNameList -Name $Plan.Silent) couldn't say what it installed. DotForge can't tell whose $name this is" }
        'Gone' { $Plan.Found.Detail }
    }
    if ($For -eq 'Prune' -and $Plan.State -eq 'Certain' -and -not $Plan.Noted) { return [pscustomobject]@{ Go = $false; Text = "$listed, and DotForge didn't note that it installed that" } }
    $go = $Plan.State -eq 'Certain' -or ($For -eq 'Remove' -and $Plan.State -in 'One', 'None', 'Unknown')
    # Said before the question, not after it.
    if ($go -and -not $Plan.Found.Block.remove) { return [pscustomobject]@{ Go = $false; Text = "DotForge has no command to uninstall with $manager. Uninstall it there" } }
    [pscustomobject]@{ Go = $go; Text = "$text" }
}

function Format-DFListedPackage {
    <#
    .SYNOPSIS
        A package as its manager lists it: its id and version.
    .PARAMETER Package
        An object with Id and Installed.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Package)
    @($Package.Id, $Package.Installed | Where-Object { $_ }) -join ' '
}

function Compare-DFUninstallPlan {
    <#
    .SYNOPSIS
        What is different from the plan someone agreed to, right before it's carried out.
    .PARAMETER Seen
        The plan they saw.
    .PARAMETER Now
        The plan from a fresh look.
    .OUTPUTS
        System.String: a sentence without a period; empty when nothing changed.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Seen, [Parameter(Mandatory)][pscustomobject]$Now)
    $name = { param($Found) "$($Found.Manager.name)'s $(Format-DFListedPackage -Package $Found)$(if ($Found.PSObject.Properties['Feed']?.Value) { " from $($Found.Feed)" })" }
    $before = & $name $Seen.Found
    if (-not $Now.Found.Manager) { return "when you agreed it was $before, and now no package manager lists it" }
    $after = & $name $Now.Found
    if ($before -ne $after) {
        # Only another version: the rest needn't be said twice.
        $only = $Seen.Found.Manager.name -eq $Now.Found.Manager.name -and $Seen.Found.Id -eq $Now.Found.Id -and $Now.Found.Installed -ne $Seen.Found.Installed
        return "when you agreed it was $before, and now it's $(if ($only) { $Now.Found.Installed } else { $after })"
    }
    if ($Seen.Found.Source -ne $Now.Found.Source) { return "when you agreed it came from $($Seen.Found.Source), and now it's from $($Now.Found.Source)" }
    $installation = { param($Plan) if ($Plan.Program) { @($Plan.Here | Where-Object { $Plan.Program -in $_.Path, $_.Real } | ForEach-Object { "$($_.Real) $($_.Version)" }) + $Plan.Program -join '|' } else { '' } }
    if ((& $installation $Seen) -ne (& $installation $Now)) { return 'the program it was about is gone or in another place' }
    if ((@($Seen.Others | Sort-Object) -join '|') -ne (@($Now.Others | Sort-Object) -join '|')) { return "$(if ($Seen.Program) { 'the other installations' } else { 'the installations' }) of $($Seen.Called) have changed" }
    if ($Seen.Noted -and -not $Now.Noted) { return "what DotForge noted about $($Seen.Tool)'s package has changed" }
    if ($Seen.State -ne $Now.State -or (@($Seen.Listed | ForEach-Object { Format-DFListedPackage -Package $_ } | Sort-Object) -join '|') -ne (@($Now.Listed | ForEach-Object { Format-DFListedPackage -Package $_ } | Sort-Object) -join '|')) { return "the packages for $($Seen.Called) have changed" }
    ''
}

function Write-DFUninstallPlan {
    <#
    .SYNOPSIS
        Shows what goes and what stays: a line for a tool with one installation, more for one with several.
    .PARAMETER Plan
        Get-DFUninstallPlan results that may be carried out.
    .PARAMETER Gone
        Tools that aren't here any more, and still left something to put back.
    .PARAMETER Note
        Tool -> sentences about what else happens.
    .OUTPUTS
        None.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'The plan is console text shown before a question.')]
    [CmdletBinding()]
    param([AllowEmptyCollection()][object[]]$Plan = @(), [AllowEmptyCollection()][string[]]$Gone = @(), [hashtable]$Note = @{})
    if (-not $Plan -and -not $Gone) { return }
    Write-Host ''
    Write-Host 'DotForge: uninstall'
    Write-Host ''
    $package = { param($Item) Format-DFListedPackage -Package $Item.Found }
    $short = @($Plan | Where-Object { $_.State -ne 'Certain' -or -not $_.Others })
    $width = { param($Values) (@($Values | ForEach-Object { "$_".Length }) | Measure-Object -Maximum).Maximum }
    $names = [int](& $width @($short | ForEach-Object { $_.Tool })); $managers = [int](& $width @($short | ForEach-Object { $_.Found.Manager.name })); $packages = [int](& $width @($short | ForEach-Object { & $package $_ }))
    foreach ($item in $short) {
        $program = if ($item.Program) { "$(Format-DFHomePath $item.Program)$(if ($item.Version) { " ($($item.Version))" })" }
        Write-Host ("  $($item.Tool.PadRight($names))   $($item.Found.Manager.name.PadRight($managers))   $((& $package $item).PadRight($packages))   $program").TrimEnd()
        $unsure = (Get-DFUninstallAnswer -Plan $item -For Remove).Text
        if ($unsure) { Write-Host "  $(' ' * $names)   $unsure" }
        foreach ($text in $Note[$item.Tool]) { Write-Host "  $(' ' * $names)   $text" }
    }
    foreach ($name in $Gone) { Write-Host "  $($name.PadRight($names))   isn't on this PC any more"; foreach ($text in $Note[$name]) { Write-Host "  $(' ' * [Math]::Max($names, $name.Length))   $text" } }
    foreach ($item in $Plan | Where-Object { $_ -notin $short }) {
        if ($short -or $Gone -or $item -ne $Plan[0]) { Write-Host '' }
        Write-Host "  $($item.Tool)"
        Write-Host "    Package manager   $($item.Found.Manager.name)"
        Write-Host "    Package           $(& $package $item)"
        Write-Host "    Installation      $(Format-DFHomePath $item.Program)$(if ($item.Version) { " ($($item.Version))" })"
        if ($item.InUse -and $item.InUse -ne $item.Program) { Write-Host "    In use            $(Format-DFHomePath $item.InUse)" }
        Write-Host ''
        Write-Host "  $(Format-DFUninstallStay -Plan $item)"
        foreach ($text in $Note[$item.Tool]) { Write-Host "  $text" }
    }
    Write-Host ''
}

function Format-DFUninstallStay {
    <#
    .SYNOPSIS
        The sentence that names the installations that stay, and what that means for a tool DotForge manages. Empty when none stays.
    .PARAMETER Plan
        A Get-DFUninstallPlan result.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Plan)
    if (-not $Plan.Others) { return '' }
    $one = @($Plan.Others).Count -eq 1
    $text = "$(Join-DFNameList -Name @($Plan.Others | ForEach-Object { Format-DFHomePath $_ })) $(if ($one) { 'stays' } else { 'stay' })"
    if (-not $Plan.Managed) { return $text }
    $text += ", and so do DotForge's settings for $($Plan.Tool)"
    # Without the one in use, DotForge doesn't go over to another one by itself.
    if ($Plan.InUse -notin $Plan.Others) { $text += ". New shells leave $($Plan.Tool) out until you adopt $(if ($one) { 'that one' } else { 'one of them' })" }
    $text
}

function Write-DFUninstallStop {
    <#
    .SYNOPSIS
        Says why a tool wasn't uninstalled, what is here, and how to do it without DotForge.
    .PARAMETER Plan
        Get-DFUninstallPlan's result.
    .PARAMETER Text
        Why, as Get-DFUninstallAnswer gives it.
    .OUTPUTS
        None.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'Advice for the person who ran the command; the result object says the same in short.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Plan, [Parameter(Mandatory)][string]$Text)
    Write-Host "$($Plan.Tool) wasn't uninstalled: $Text." -ForegroundColor Yellow
    foreach ($path in $(if ($Plan.Program) { @($Plan.Program) + $Plan.Others } else { $Plan.Here | ForEach-Object { $_.Path } })) { Write-Host "  $(Format-DFHomePath $path)" }
    foreach ($package in @([pscustomobject]@{ Manager = $Plan.Found.Manager; Id = $Plan.Found.Id; Block = $Plan.Found.Block }) + @($Plan.Listed)) {
        $command = Format-DFManagerCommand -Block $package.Block -Operation remove -Id $package.Id
        if ($command) { Write-Host "To uninstall $($package.Manager.name)'s $($package.Id) yourself: $command" }
    }
}
