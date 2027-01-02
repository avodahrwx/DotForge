#Requires -Version 7.2

# The folders package managers put programs in, as their records name them (installs.putsIn): one for each package, or one for all. They say which
# package a file belongs to, and they show programs that no shell finds right now. No package manager is asked.
# See docs/superpowers/specs/2027-01-01-installations-design.md (N5, N6).

function New-DFManagerFinder {
    <#
    .SYNOPSIS
        What Get-DFFoundManager needs, made once for a command.
    .PARAMETER ToolDb
        Every tool record.
    .PARAMETER Again
        Tools to look at although they are set up: they're set up again.
    .OUTPUTS
        pscustomobject: ToolDb; Source (source -> its managers, each with Tool and Block); Folder (manager -> its folders, as they are asked for); Found (tool -> its managers so far); Again; Inventory (New-DFInventoryLookup's result, when this is a part of one).
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Makes an object, changes nothing.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][hashtable]$ToolDb, [AllowEmptyCollection()][string[]]$Again = @())
    $source = @{}
    foreach ($tool in $ToolDb.Values) {
        foreach ($block in $tool.installs) {
            if ($block -and $block.foundAfterLoad -and $block.putsIn) { $source[$block.from] = @($source[$block.from] | Where-Object { $_ }) + [pscustomobject]@{ Tool = $tool; Block = $block } }
        }
    }
    [pscustomobject]@{ ToolDb = $ToolDb; Source = $source; Folder = @{}; Found = @{}; Again = [string[]]$Again; Inventory = $null }
}

function Get-DFManagerFolder {
    <#
    .SYNOPSIS
        The folders a package manager may put programs in (installs.putsIn), each as the real folder.
    .DESCRIPTION
        A folder that follows a setting counts in every form it can have: the
        variable, the folder in the machine record, DotForge's, and the tool's
        own default. One that doesn't exist does no harm. A folder for one
        package ({id} in it) isn't one of these: see Get-DFPackagePlace.
    .PARAMETER Manager
        A manager of New-DFManagerFinder's Source: Tool and Block.
    .PARAMETER Finder
        New-DFManagerFinder's result.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param([Parameter(Mandatory)][pscustomobject]$Manager, [Parameter(Mandatory)][pscustomobject]$Finder)
    $key = "$($Manager.Tool.name)|$($Manager.Block.from)"
    if (-not $Finder.Folder.ContainsKey($key)) {
        $Finder.Folder[$key] = [string[]]@(foreach ($template in $Manager.Block.putsIn -notlike '*{id}*') { Resolve-DFManagerTemplate -Template $template -Manager $Manager.Tool -Finder $Finder }) | Select-Object -Unique
    }
    $Finder.Folder[$key]
}

function Resolve-DFManagerTemplate {
    <#
    .SYNOPSIS
        The real folders one entry of installs.putsIn stands for, without links.
    .PARAMETER Template
        A folder that starts with a variable or a drive.
    .PARAMETER Manager
        The manager's tool record.
    .PARAMETER Finder
        New-DFManagerFinder's result.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Template, [Parameter(Mandatory)][pscustomobject]$Manager, [Parameter(Mandatory)][pscustomobject]$Finder)
    $root, $rest = if ($Template -match '^\$\{(\w+)\}[\\/]*(.*)$') { @(Get-DFFolderSetting -Name $Matches[1] -Manager $Manager -Finder $Finder), $Matches[2] } else { @($Template), '' }
    foreach ($folder in $root | Where-Object { $_ }) {
        $path = ConvertTo-DFPath ([IO.Path]::Combine($folder, $rest))
        if ([IO.Path]::IsPathRooted($path)) { Get-DFRealPath -Path $path }
    }
}

function Get-DFFolderSetting {
    <#
    .SYNOPSIS
        The folders a name in installs.putsIn can stand for.
    .PARAMETER Name
        EXECUTABLE_DIR (beside the manager's own program), DOCUMENTS (the user's Documents folder, wherever it is), a root that xdg.native takes (HOME, APPDATA, …, XDG_DATA_HOME), or a variable. Another tool's record can hold that one: CARGO_HOME is rustup's.
    .PARAMETER Manager
        The manager's tool record.
    .PARAMETER Finder
        New-DFManagerFinder's result.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Name, [Parameter(Mandatory)][pscustomobject]$Manager, [Parameter(Mandatory)][pscustomobject]$Finder)
    if ($Name -eq 'EXECUTABLE_DIR') {
        # Only what PATH shows: where a hidden one is depends on this very answer.
        $inventory = $Finder.Inventory ?? (New-DFInventoryLookup -ToolDb $Finder.ToolDb)
        foreach ($copy in (Get-DFFoundCopy -Tool $Manager -Lookup $inventory).Own | Select-Object -First 1) { [IO.Path]::GetDirectoryName((ConvertTo-DFPath $copy.Program)) }
        return
    }
    if ($Name -eq 'DOCUMENTS') { return [Environment]::GetFolderPath('MyDocuments') }
    if ($Name -match '^(HOME|APPDATA|LOCALAPPDATA|PROGRAMFILES|SCOOP|XDG_\w+)$') { return Expand-DFNativePath ('${' + $Name + '}') }
    [Environment]::GetEnvironmentVariable($Name, 'Process')
    foreach ($tool in $Finder.ToolDb.Values | Where-Object { $_.xdg?.vars -and $_.xdg.vars.PSObject.Properties[$Name] }) {
        (Get-DFMachineRecordState).Tools?[$tool.name]?['locations']?[$Name]?['path']
        foreach ($item in Get-DFToolRelocation -Tool $tool | Where-Object Key -eq $Name) {
            $item.Target
            foreach ($template in ${item}.Native?.paths) { Expand-DFNativePath $template }
        }
    }
}

function Get-DFPackagePlace {
    <#
    .SYNOPSIS
        The folders in which each package has a folder of its own: installs.putsIn with {id} in it.
    .PARAMETER Lookup
        New-DFInventoryLookup's result.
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
        New-DFInventoryLookup's result.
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

function Get-DFInstallationFolder {
    <#
    .SYNOPSIS
        What tells one installation from another: the package's own folder, or the folder the program is in. Several files in one are one installation.
    .PARAMETER Path
        The program's real path, without links.
    .PARAMETER Lookup
        New-DFInventoryLookup's result.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][pscustomobject]$Lookup)
    $owner = Get-DFPackageOfPath -Path $Path -Lookup $Lookup
    if ($owner) { [IO.Path]::Combine($owner.Root, $owner.Folder) } else { [IO.Path]::GetDirectoryName($Path) }
}

function Get-DFToolPackage {
    <#
    .SYNOPSIS
        The packages a tool can come from, each with a package manager that installs it.
    .PARAMETER Tool
        The tool record.
    .PARAMETER Lookup
        New-DFInventoryLookup's result, which keeps the answer.
    .OUTPUTS
        pscustomobject: Source; Id; Installed (the place an installer script always uses, as the record writes it); By (the package manager: Tool, its record, and Block, its installs block for that source).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [Parameter(Mandatory)][pscustomobject]$Lookup)
    if ($Lookup.Package.ContainsKey($Tool.name)) { return $Lookup.Package[$Tool.name] }
    $Lookup.Package[$Tool.name] = @(foreach ($source in $(if ($Tool.packages) { $Tool.packages.PSObject.Properties })) {
        $id = (Get-DFPackageRef $source.Value)?.Id
        if (-not $id) { continue }
        $place = if ($source.Value -is [pscustomobject]) { $source.Value.PSObject.Properties['installed']?.Value }
        foreach ($manager in $Lookup.Bringer[$source.Name]) { if ($manager -and $manager.Tool.name -ne $Tool.name) { [pscustomobject]@{ Source = $source.Name; Id = $id; Installed = "$place"; By = $manager } } }
    })
    $Lookup.Package[$Tool.name]
}

function Get-DFPackageFolder {
    <#
    .SYNOPSIS
        The folders on this PC that package managers made for a tool's packages.
    .PARAMETER Tool
        The tool record.
    .PARAMETER Lookup
        New-DFInventoryLookup's result, which keeps what is in each package manager's folder.
    .OUTPUTS
        pscustomobject: Path; Manager (Name; Loads, $false: a shell that loads the package manager doesn't find more).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [Parameter(Mandatory)][pscustomobject]$Lookup)
    foreach ($package in Get-DFToolPackage -Tool $Tool -Lookup $Lookup) {
        foreach ($place in Get-DFPackagePlace -Lookup $Lookup) {
            if ($place.Manager -ne $package.By.Tool.name) { continue }
            if (-not $Lookup.Folder.ContainsKey($place.Root)) { $Lookup.Folder[$place.Root] = [string[]]@(try { [IO.Directory]::GetDirectories($place.Root) | ForEach-Object { [IO.Path]::GetFileName($_) } } catch { Write-Verbose "DotForge: $($place.Root): $($_.Exception.Message)" }) }
            $pattern = "$([WildcardPattern]::Escape(($package.Id -split '/')[-1]))$($place.End)"
            foreach ($folder in $Lookup.Folder[$place.Root] -like $pattern) { [pscustomobject]@{ Path = [IO.Path]::Combine($place.Root, $folder); Manager = [pscustomobject]@{ Name = $package.By.Tool.name; Loads = $false } } }
        }
    }
}

function Get-DFHiddenProgram {
    <#
    .SYNOPSIS
        A tool's programs in the package managers' folders that no shell finds right now.
    .PARAMETER Tool
        The tool record.
    .PARAMETER Known
        The real paths of the ones that were found. What else is in their package's folder, such as an older version, is no installation of its own.
    .PARAMETER Lookup
        New-DFInventoryLookup's result.
    .OUTPUTS
        pscustomobject: File; Manager (Name; Loads: a shell finds it once that package manager has loaded).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [AllowEmptyCollection()][string[]]$Known = @(), [Parameter(Mandatory)][pscustomobject]$Lookup)
    $separator = [IO.Path]::DirectorySeparatorChar
    $has = { param($Folder, $File) [bool]@($File | Where-Object { $_.StartsWith("$($Folder.TrimEnd($separator))$separator", [StringComparison]::OrdinalIgnoreCase) }) }
    foreach ($folder in Get-DFPackageFolder -Tool $Tool -Lookup $Lookup) {
        if (& $has $folder.Path $Known) { continue }
        $file = Find-DFPackageProgram -Folder $folder.Path -Name $Tool.executable
        if ($file) { [pscustomobject]@{ File = $file; Manager = $folder.Manager } }
    }
    foreach ($package in Get-DFToolPackage -Tool $Tool -Lookup $Lookup) {
        foreach ($folder in Get-DFManagerFolder -Manager $package.By -Finder $Lookup.Finder) {
            if (& $has $folder $Known) { continue }
            foreach ($file in (Find-DFProgramCopy -Name $Tool.executable -Folder $folder)[$Tool.executable]) { [pscustomobject]@{ File = $file; Manager = [pscustomobject]@{ Name = $package.By.Tool.name; Loads = [bool]$package.By.Block.foundAfterLoad } } }
        }
    }
}

function Find-DFPackageProgram {
    <#
    .SYNOPSIS
        A program in the folder of one package: in the version a link there leads to, else the newest file.
    .PARAMETER Folder
        The package's folder.
    .PARAMETER Name
        The program, as a tool record names it.
    .OUTPUTS
        System.String: its full path, through that link if there is one; empty when it isn't there.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Folder, [Parameter(Mandatory)][string]$Name)
    $file = if ([IO.Path]::HasExtension($Name)) { $Name } else { "$Name.exe" }
    $options = [IO.EnumerationOptions]@{ RecurseSubdirectories = $true; MaxRecursionDepth = 4; IgnoreInaccessible = $true; AttributesToSkip = 'Hidden, System, ReparsePoint' }
    $newest = { param($Place) try { [IO.DirectoryInfo]::new($Place).EnumerateFiles($file, $options) | Sort-Object LastWriteTimeUtc -Descending | Select-Object -First 1 } catch { $null } }
    # A package manager that keeps several versions marks the one that counts with a link to it.
    $links = try { @([IO.DirectoryInfo]::new($Folder).GetDirectories() | Where-Object { $_.Attributes -band [IO.FileAttributes]::ReparsePoint }) } catch { @() }
    foreach ($place in @($links | ForEach-Object { $_.FullName }) + $Folder) { $found = & $newest $place; if ($found) { return $found.FullName } }
    ''
}

function Get-DFLauncherProgram {
    <#
    .SYNOPSIS
        The program behind a launcher that says nothing about it, when a package manager made it: that one puts a launcher beside its own program for each
        program in its packages' folders, and the tool's package has one there.
    .PARAMETER Tool
        The tool record.
    .PARAMETER Copy
        Resolve-DFProgramCopy's result.
    .PARAMETER Lookup
        New-DFInventoryLookup's result.
    .OUTPUTS
        System.String: the program's full path; empty for anything else.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [Parameter(Mandatory)][pscustomobject]$Copy, [Parameter(Mandatory)][pscustomobject]$Lookup)
    if ($Copy.Program -ne $Copy.File) { return '' }
    $folder = [IO.Path]::GetDirectoryName($Copy.File)
    foreach ($package in Get-DFToolPackage -Tool $Tool -Lookup $Lookup) {
        if (-not $package.By.Block.launchers -or -not ($package.By.Block.putsIn -like '*{id}*')) { continue }
        if (-not @((Get-DFFoundCopy -Tool $package.By.Tool -Lookup $Lookup).Own | Where-Object { [IO.Path]::GetDirectoryName($_.File) -eq $folder })) { continue }
        foreach ($place in Get-DFPackageFolder -Tool $Tool -Lookup $Lookup | Where-Object { $_.Manager.Name -eq $package.By.Tool.name }) { $program = Find-DFPackageProgram -Folder $place.Path -Name $Tool.executable; if ($program) { return $program } }
    }
    ''
}

function Test-DFLauncherFile {
    <#
    .SYNOPSIS
        Whether a program is only a launcher, although it looks like the program: it lies directly in the folder where a package manager that makes launchers (installs.launchers) puts the tool's (mise's shims\node.exe).
    .PARAMETER Tool
        The tool record.
    .PARAMETER Copy
        Resolve-DFProgramCopy's result.
    .PARAMETER Lookup
        New-DFInventoryLookup's result.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [Parameter(Mandatory)][pscustomobject]$Copy, [Parameter(Mandatory)][pscustomobject]$Lookup)
    if ($Copy.App -or $Copy.Program -ne $Copy.File) { return $false }
    foreach ($package in Get-DFToolPackage -Tool $Tool -Lookup $Lookup) {
        # Its own program can lie there too, and isn't one.
        if (-not $package.By.Block.launchers -or $package.By.Tool.name -eq $Tool.name) { continue }
        if ((Get-DFTruePath -Path ([IO.Path]::GetDirectoryName($Copy.File))) -in @(Get-DFManagerFolder -Manager $package.By -Finder $Lookup.Finder)) { return $true }
    }
    $false
}

function Get-DFClosedPlace {
    <#
    .SYNOPSIS
        The package managers' folders a tool can be in that Windows won't list.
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
    $managers = @(Get-DFToolPackage -Tool $Tool -Lookup $Lookup | ForEach-Object { $_.By.Tool.name })
    foreach ($place in Get-DFPackagePlace -Lookup $Lookup) {
        if ($place.Manager -notin $managers) { continue }
        if (-not $Lookup.Closed.ContainsKey($place.Root)) { $Lookup.Closed[$place.Root] = if ([IO.Directory]::Exists($place.Root)) { Get-DFUnreadableFolder -Path $place.Root } else { '' } }
        if ($Lookup.Closed[$place.Root]) { $Lookup.Closed[$place.Root] }
    }
}
