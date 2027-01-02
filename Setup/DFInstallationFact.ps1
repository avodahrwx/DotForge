#Requires -Version 7.2

# What DotForge knows about one installation. Three facts, and none of them proves another: which program it is (its version, and what it's part of), which
# package manager looks after it, and whether DotForge installed it. What isn't known stays unknown: Via is $null then, and empty only when nothing looks after it.
# See docs/superpowers/specs/2027-01-01-installations-design.md (N5).

function New-DFInstallation {
    <#
    .SYNOPSIS
        One installation as you get it: a new object each time, so changing it changes nothing in DotForge.
    .PARAMETER Tool
        The tool record.
    .PARAMETER Copy
        One of Find-DFInstallation's Copies.
    .PARAMETER Here
        Find-DFInstallation's result.
    .PARAMETER Lookup
        New-DFInventoryLookup's result.
    .OUTPUTS
        DotForge.Installation: Tool; Version; Path; Paths (every path that leads to it); Program (the file that runs; empty when that can't be told); PartOf; OtherProduct; Via (the package manager that looks after it; $null when that isn't known);
        Package; Source ($null when it isn't known); InUse; Resolved; Detail (what can't be told, and why).
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Makes an object, changes nothing.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [Parameter(Mandatory)][pscustomobject]$Copy, [Parameter(Mandatory)][pscustomobject]$Here, [Parameter(Mandatory)][pscustomobject]$Lookup)
    $origin = Get-DFInstallationOrigin -Tool $Tool -Copy $Copy -Lookup $Lookup
    $version = Get-DFInstallationVersion -Tool $Tool -Copy $Copy -Product $origin.Version
    if (-not $version -and $origin.Via -and $Copy.Owner) { $version = Get-DFListedVersion -Owner $Copy.Owner -Lookup $Lookup }
    $source = Get-DFInstallationSource -Tool $Tool -Copy $Copy -Here $Here -Lookup $Lookup
    $detail = @(
        if ($Copy.Kind -eq 'Other') { "another product with a $($Tool.executable) of its own" }
        if ($Copy.Left) { 'DotForge installed it, and no shell finds it any more' }
        elseif ($Copy.Kind -eq 'Unsure') { "it could also be $(Join-DFNameList -Name @(Get-DFSharingTool -Tool $Tool -Lookup $Lookup | ForEach-Object { "$_'s" }) -Word 'or')" }
        if ($Copy.App -and $Copy.Kind -ne 'Other') { "a Windows app, and where its program is can't be told" }
        elseif (-not $Copy.Followed -and -not $Copy.App) { "it only starts the program, and where that is can't be told" }
        if ($Copy.Versions.Count -gt 1) { "$(Join-DFNameList -Name @($Copy.Versions | Select-Object -Skip 1)) $(if ($Copy.Versions.Count -eq 2) { 'is' } else { 'are' }) there too, and PowerShell takes the highest" }
        if ($Copy.Hidden) { if ($Copy.Manager.Loads) { "a shell finds it once $($Copy.Manager.Name) is loaded" } else { "its folder isn't on $(if ($Tool.type -eq 'module') { 'PSModulePath' } else { 'PATH' })" } }
        if ($null -eq $source) { "DotForge installed one of them, and its note doesn't say which" }
        if ($origin.Doubt) { $origin.Doubt }
        elseif ($null -eq $origin.Via) { "whether a package manager looks after it isn't known: none was asked" }
    )
    [pscustomobject]@{
        PSTypeName   = 'DotForge.Installation'
        Tool         = $Tool.name
        Version      = $version
        Path         = $Copy.Path
        Paths        = [string[]]$Copy.Paths.ToArray()
        Program      = $(if ($Copy.Followed -and -not $Copy.App -and $Tool.type -ne 'module') { ConvertTo-DFPath $Copy.Real } else { '' })
        PartOf       = $origin.PartOf
        OtherProduct = $Copy.Kind -eq 'Other'
        Via          = $origin.Via
        Package      = $origin.Package
        Source       = $source
        InUse        = $Copy -eq $Here.InUse
        Resolved     = $Copy -eq $Here.Resolved
        Detail       = $detail -join '; '
    }
}

function Get-DFInstallationOrigin {
    <#
    .SYNOPSIS
        What an installation is part of, and which package manager looks after it, from what can be seen: folders, DotForge's note, the tool's record, and Windows' list of programs. The first that says something counts.
    .PARAMETER Tool
        The tool record.
    .PARAMETER Copy
        One of Find-DFInstallation's Copies.
    .PARAMETER Lookup
        New-DFInventoryLookup's result.
    .OUTPUTS
        pscustomobject: PartOf; Via ($null: not known; empty: none, as it's updated with what it's part of); Package; Doubt (a sentence without a period); Version (from Windows' list, when it's this tool's own entry).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [Parameter(Mandatory)][pscustomobject]$Copy, [Parameter(Mandatory)][pscustomobject]$Lookup)
    $origin = [pscustomobject]@{ PartOf = ''; Via = ''; Package = ''; Doubt = ''; Version = '' }
    if ($Copy.App -and $Copy.Kind -eq 'Other') { $origin.PartOf = $Copy.App; return $origin }
    if ($Copy.Owner) {
        # Its own packages first: looking through every tool's takes longer than all the rest.
        $mine = foreach ($package in Get-DFToolPackage -Tool $Tool -Lookup $Lookup) { if ($package.By.Tool.name -eq $Copy.Owner.Manager -and (Test-DFPackageFolderName -Folder $Copy.Owner.Folder -Id $package.Id -End $Copy.Owner.End)) { $true; break } }
        $whose = if (-not $mine) { Get-DFPackageTool -Owner $Copy.Owner -Lookup $Lookup }
        if ($whose -and $Tool.name -notin $whose) { $origin.PartOf = @($whose)[0] } else { $origin.Via = $Copy.Owner.Manager; $origin.Package = $Copy.Owner.Name }
        return $origin
    }
    if ($Tool.type -eq 'module' -and "$($Copy.Real)\".StartsWith("$((Get-DFTruePath -Path $PSHOME).TrimEnd('\'))\", [StringComparison]::OrdinalIgnoreCase)) { $origin.PartOf = 'PowerShell'; return $origin }
    if ($Copy.Kind -ne 'Other') {
        $managers = @(Get-DFInstallationManager -Tool $Tool -Copy $Copy -Lookup $Lookup)
        if ($managers.Count -eq 1) { $origin.Via = $managers[0].Name; $origin.Package = $managers[0].Package; return $origin }
        if ($managers) { $origin.Via = $null; $origin.Doubt = "it can have come from $(Join-DFNameList -Name @($managers | ForEach-Object { $_.Name }) -Word 'or')"; return $origin }
    }
    if (Test-DFWindowsFile -Path $Copy.Real) {
        $origin.PartOf = 'Windows'
        # Windows' optional features: a part of Windows that something in Windows itself can take away.
        foreach ($package in Get-DFToolPackage -Tool $Tool -Lookup $Lookup) { foreach ($program in (Get-DFFoundCopy -Tool $package.By.Tool -Lookup $Lookup).Own) { if (Test-DFWindowsFile -Path $program.Program) { $origin.Via = $null } } }
        return $origin
    }
    $origin.PartOf = Get-DFNeededParent -Tool $Tool -Copy $Copy -Lookup $Lookup
    if ($origin.PartOf) { return $origin }
    $product = Get-DFProductOrigin -Tool $Tool -Copy $Copy -Lookup $Lookup
    $origin.PartOf = $product.PartOf; $origin.Version = $product.Version; $origin.Doubt = $product.Doubt
    if (-not $origin.PartOf) { $origin.Via = $null }
    $origin
}

function Get-DFPackageTool {
    <#
    .SYNOPSIS
        The tools whose record names the package a folder belongs to.
    .PARAMETER Owner
        Get-DFPackageOfPath's result.
    .PARAMETER Lookup
        New-DFInventoryLookup's result.
    .OUTPUTS
        System.String: names, sorted; none when no record has that package.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Owner, [Parameter(Mandatory)][pscustomobject]$Lookup)
    if ($null -eq $Lookup.PackageTool) {
        $Lookup.PackageTool = @{}
        foreach ($tool in $Lookup.ToolDb.Values) {
            foreach ($package in Get-DFToolPackage -Tool $tool -Lookup $Lookup) { $Lookup.PackageTool[$package.By.Tool.name] = @($Lookup.PackageTool[$package.By.Tool.name] | Where-Object { $_ }) + [pscustomobject]@{ Tool = $tool.name; Id = ($package.Id -split '/')[-1] } }
        }
    }
    @(foreach ($item in $Lookup.PackageTool[$Owner.Manager]) {
        if ($item -and $Owner.Folder.StartsWith($item.Id, [StringComparison]::OrdinalIgnoreCase) -and (Test-DFPackageFolderName -Folder $Owner.Folder -Id $item.Id -End $Owner.End)) { $item.Tool }
    }) | Sort-Object -Unique
}

function Get-DFInstallationManager {
    <#
    .SYNOPSIS
        The package managers that an installation outside a package's own folder shows: at the place the tool's record names, the unchanged file DotForge noted, or in a folder that holds all of a package manager's programs.
    .PARAMETER Tool
        The tool record.
    .PARAMETER Copy
        One of Find-DFInstallation's Copies.
    .PARAMETER Lookup
        New-DFInventoryLookup's result.
    .OUTPUTS
        pscustomobject per package manager: Name; Package.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [Parameter(Mandatory)][pscustomobject]$Copy, [Parameter(Mandatory)][pscustomobject]$Lookup)
    $packages = @(Get-DFToolPackage -Tool $Tool -Lookup $Lookup)
    # fnm and mise are given an argument such as --lts: that's no package's name.
    $result = { param($Package, $Id) [pscustomobject]@{ Name = $Package.By.Tool.name; Package = $(if ($Id -like '-*') { '' } else { $Id }) } }
    foreach ($package in $packages) { if ($package.Installed -and (Get-DFTruePath -Path (ConvertTo-DFPath (Expand-DFNativePath $package.Installed))) -eq $Copy.Real) { return & $result $package $package.Id } }
    $entry = $Lookup.Entries[$Tool.name]
    $note = Get-DFProgramNote -Entry $entry
    if (${note}?.Same -and $entry['source'] -and (Get-DFTruePath -Path $note.Path) -eq $Copy.Real) {
        $noted = @($packages | Where-Object Source -eq $entry['source'])
        # Several can install from one source: what the program needs to be found says which one it was.
        if ($noted.Count -gt 1) { $noted = @($noted | Where-Object { $_.By.Tool.name -in $entry['needs'] }) }
        if ($noted.Count -eq 1) { return & $result $noted[0] "$(${entry}['package']?['id'] ?? $noted[0].Id)" }
    }
    $separator = [IO.Path]::DirectorySeparatorChar
    foreach ($package in $packages) {
        $folders = @(Get-DFManagerFolder -Manager $package.By -Finder $Lookup.Finder)
        if (@($folders | Where-Object { $Copy.Real.StartsWith("$($_.TrimEnd($separator))$separator", [StringComparison]::OrdinalIgnoreCase) })) { & $result $package $package.Id }
    }
}

function Get-DFInstallationSource {
    <#
    .SYNOPSIS
        Where DotForge installed an installation from, when its note is about exactly this one.
    .DESCRIPTION
        The note names the file, and it counts only while that is unchanged.
        An older note, and one about a module, names only the package: then it's
        the one installation that the package manager's own folder shows to be
        that package.
    .PARAMETER Tool
        The tool record.
    .PARAMETER Copy
        One of Find-DFInstallation's Copies.
    .PARAMETER Here
        Find-DFInstallation's result.
    .PARAMETER Lookup
        New-DFInventoryLookup's result.
    .OUTPUTS
        System.String; empty when DotForge has no record of it, and $null when its note fits several.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [Parameter(Mandatory)][pscustomobject]$Copy, [Parameter(Mandatory)][pscustomobject]$Here, [Parameter(Mandatory)][pscustomobject]$Lookup)
    $entry = $Lookup.Entries[$Tool.name]
    if (-not ${entry}?['source'] -or $Copy.Kind -ne 'Own') { return '' }
    $note = Get-DFProgramNote -Entry $entry
    if ($note) { return $(if ($note.Same -and (Get-DFTruePath -Path $note.Path) -eq $Copy.Real) { $entry['source'] } else { '' }) }
    $packages = @(Get-DFToolPackage -Tool $Tool -Lookup $Lookup | Where-Object Source -eq $entry['source'])
    $id = ${entry}['package']?['id'] ?? $(if ($packages) { $packages[0].Id })
    $fits = @(foreach ($item in $Here.Copies) {
        if ($item.Kind -ne 'Own') { continue }
        if ($item.Owner) { if ($id -and $item.Owner.Manager -in @($packages | ForEach-Object { $_.By.Tool.name }) -and (Test-DFPackageFolderName -Folder $item.Owner.Folder -Id $id -End $item.Owner.End)) { $item } }
        elseif (@(Get-DFInstallationManager -Tool $Tool -Copy $item -Lookup $Lookup | Where-Object { $_.Name -in @($packages | ForEach-Object { $_.By.Tool.name }) })) { $item }
    })
    if ($Copy -notin $fits) { '' } elseif ($fits.Count -eq 1) { $entry['source'] } else { $null }
}

function Get-DFNeededParent {
    <#
    .SYNOPSIS
        The tool that one without a package of its own comes with: a tool it needs, when it lies in or below that one's folder.
    .PARAMETER Tool
        The tool record.
    .PARAMETER Copy
        One of Find-DFInstallation's Copies.
    .PARAMETER Lookup
        New-DFInventoryLookup's result.
    .OUTPUTS
        System.String; empty when there is none.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [Parameter(Mandatory)][pscustomobject]$Copy, [Parameter(Mandatory)][pscustomobject]$Lookup)
    if ($Tool.packages -and @($Tool.packages.PSObject.Properties).Count) { return '' }
    foreach ($entry in $Tool.requires) {
        $name = (ConvertFrom-DFToolReference $entry).Name
        $parent = if ($name) { $Lookup.ToolDb[$name] }
        if (-not $parent -or $parent.type -eq 'module') { continue }
        foreach ($program in (Get-DFFoundCopy -Tool $parent -Lookup $Lookup).Own) {
            $folder = [IO.Path]::GetDirectoryName((Get-DFTruePath -Path $program.Program))
            if ($folder -and $Copy.Real.StartsWith("$($folder.TrimEnd('\'))\", [StringComparison]::OrdinalIgnoreCase)) { return $parent.name }
        }
    }
    ''
}

function Test-DFWindowsFile {
    <#
    .SYNOPSIS
        Whether a file or folder came with Windows: only Windows' own installer (TrustedInstaller) owns those. One you put in the same folder has another owner.
    .PARAMETER Path
        A full path, there or not.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][string]$Path)
    if (-not (Test-DFIsWindows)) { return $false }
    $places = @($Env:SystemRoot, $Env:ProgramFiles, ${Env:ProgramFiles(x86)} | Where-Object { $_ })
    if (-not @($places | Where-Object { $Path.StartsWith("$($_.TrimEnd('\'))\", [StringComparison]::OrdinalIgnoreCase) })) { return $false }
    try {
        $item = if ([IO.Directory]::Exists($Path)) { [IO.DirectoryInfo]::new($Path) } else { [IO.FileInfo]::new($Path) }
        [IO.FileSystemAclExtensions]::GetAccessControl($item, 'Owner').GetOwner([Security.Principal.SecurityIdentifier]).Value -eq 'S-1-5-80-956008885-3418522649-1831038044-1853292631-2271478464'
    } catch { $false }
}

function Get-DFProductOrigin {
    <#
    .SYNOPSIS
        What Windows' list of programs says about an installation: it's in the folder of a program that another tool is, or this one.
    .PARAMETER Tool
        The tool record.
    .PARAMETER Copy
        One of Find-DFInstallation's Copies.
    .PARAMETER Lookup
        New-DFInventoryLookup's result, which keeps the list.
    .OUTPUTS
        pscustomobject: PartOf (the other tool); Version (from the list, when it's this tool's entry); Doubt (the folder of a program that DotForge doesn't know).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [Parameter(Mandatory)][pscustomobject]$Copy, [Parameter(Mandatory)][pscustomobject]$Lookup)
    $result = [pscustomobject]@{ PartOf = ''; Version = ''; Doubt = '' }
    $around = @(Get-DFProductAround -Path $Copy.Real -Lookup $Lookup)
    if (-not $around) { return $result }
    foreach ($product in $around) { if (Test-DFProductOfTool -Product $product.Name -Tool $Tool -Lookup $Lookup) { $result.Version = $product.Version; return $result } }
    foreach ($product in $around) {
        foreach ($other in $Lookup.ToolDb.Values) {
            if ($other.name -eq $Tool.name -or $other.type -eq 'module' -or -not (Test-DFProductOfTool -Product $product.Name -Tool $other -Lookup $Lookup)) { continue }
            # Only with that tool's own program in there: a name alone proves nothing.
            foreach ($program in (Get-DFFoundCopy -Tool $other -Lookup $Lookup).Own) { if ((Get-DFTruePath -Path $program.Program).StartsWith($product.Folder, [StringComparison]::OrdinalIgnoreCase)) { $result.PartOf = $other.name; return $result } }
        }
    }
    $result.Doubt = "it's in the folder of $($around[0].Name), and whether it belongs to that isn't known"
    $result
}

function Get-DFProductAround {
    <#
    .SYNOPSIS
        The programs in Windows' list in whose folder a file lies: the innermost folder, which can have several entries.
    .PARAMETER Path
        A real path, without links.
    .PARAMETER Lookup
        New-DFInventoryLookup's result, which keeps the list.
    .OUTPUTS
        Get-DFWindowsProduct's objects.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][pscustomobject]$Lookup)
    if ($null -eq $Lookup.Product) { $Lookup.Product = @(Get-DFWindowsProduct) }
    # A plain loop: there can be hundreds of entries, and this is asked for many programs.
    $innermost = 0; $around = @()
    foreach ($product in $Lookup.Product) {
        $length = $product.Folder.Length
        if ($length -lt $innermost -or -not $Path.StartsWith($product.Folder, [StringComparison]::OrdinalIgnoreCase)) { continue }
        $around = if ($length -gt $innermost) { @($product) } else { @($around) + $product }
        $innermost = $length
    }
    $around
}

function Test-DFProductOfTool {
    <#
    .SYNOPSIS
        Whether a name in Windows' list of programs starts with a tool's name or the name of one of its packages: "7-Zip 26.07 (x64)", "Docker Desktop".
    .PARAMETER Product
        The name in the list.
    .PARAMETER Tool
        The tool record.
    .PARAMETER Lookup
        New-DFInventoryLookup's result, which keeps the names it compares with.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][string]$Product, [Parameter(Mandatory)][pscustomobject]$Tool, [Parameter(Mandatory)][pscustomobject]$Lookup)
    $plain = { param($Text) ($Text -replace '[^\p{L}\p{Nd}]').ToLowerInvariant() }
    if (-not $Lookup.ProductName.ContainsKey($Tool.name)) {
        $Lookup.ProductName[$Tool.name] = [string[]]@(@($Tool.name) + @(foreach ($package in Get-DFToolPackage -Tool $Tool -Lookup $Lookup) {
            # Publisher.Product: the publisher can have many.
            if ($package.Id -match '^[\w-]+(\.[\w-]+)+$') { $package.Id -split '\.' | Select-Object -Skip 1 }
        }) | ForEach-Object { & $plain $_ } | Where-Object { $_.Length -gt 1 } | Select-Object -Unique)
    }
    $start = ''
    foreach ($word in $Product -split '\s+') { $start += & $plain $word; if ($start -in $Lookup.ProductName[$Tool.name]) { return $true } }
    $false
}

function Get-DFWindowsProduct {
    <#
    .SYNOPSIS
        The programs in Windows' list that name their folder.
    .OUTPUTS
        pscustomobject: Name; Folder (with a separator at the end); Version.
    #>
    [CmdletBinding()]
    param()
    if (-not (Test-DFIsWindows)) { return }
    $shared = @($Env:SystemRoot, $Env:ProgramFiles, ${Env:ProgramFiles(x86)}, $Env:ProgramData, $Env:LOCALAPPDATA, $Env:APPDATA, $Env:USERPROFILE, "$Env:LOCALAPPDATA\Programs" | Where-Object { $_ } | ForEach-Object { $_.TrimEnd('\') })
    foreach ($key in 'HKEY_LOCAL_MACHINE\SOFTWARE', 'HKEY_LOCAL_MACHINE\SOFTWARE\WOW6432Node', 'HKEY_CURRENT_USER\SOFTWARE') {
        $hive, $rest = $key -split '\\', 2
        $root = ($hive -eq 'HKEY_CURRENT_USER' ? [Microsoft.Win32.Registry]::CurrentUser : [Microsoft.Win32.Registry]::LocalMachine).OpenSubKey("$rest\Microsoft\Windows\CurrentVersion\Uninstall")
        if (-not $root) { continue }
        try {
            foreach ($name in $root.GetSubKeyNames()) {
                $entry = try { $root.OpenSubKey($name) } catch { $null }
                if (-not $entry) { continue }
                try {
                    $title = "$($entry.GetValue('DisplayName'))".Trim(); $folder = "$($entry.GetValue('InstallLocation'))".Trim().Trim('"').Replace('/', '\').TrimEnd('\')
                    # An entry that names a folder many programs share says nothing about what is in it.
                    if ($title -and $folder.Length -gt 3 -and [IO.Path]::IsPathFullyQualified($folder) -and $folder -notin $shared) { [pscustomobject]@{ Name = $title; Folder = "$([IO.Path]::GetFullPath($folder))\"; Version = "$($entry.GetValue('DisplayVersion'))" } }
                } finally { $entry.Dispose() }
            }
        } finally { $root.Dispose() }
    }
}

function Get-DFPackageVersion {
    <#
    .SYNOPSIS
        The version that the folder in a package's folder is named after (scoop's apps\jq\1.8, or nightly-20261201 for a package that is made each day).
    .PARAMETER Copy
        One of Find-DFInstallation's Copies, with an Owner.
    .OUTPUTS
        System.String; empty when there's no such folder.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Copy)
    $inside = $Copy.Real.Substring([IO.Path]::Combine($Copy.Owner.Root, $Copy.Owner.Folder).Length).Trim('\').Split('\')
    if ($inside.Count -gt 1 -and $inside[0] -match '^(v?\d[\w.+-]*|nightly-\d{8})$') { $inside[0] } else { '' }
}

function Get-DFListedVersion {
    <#
    .SYNOPSIS
        A package's version by Windows' list of programs, which has winget's packages with the folder each is in.
    .PARAMETER Owner
        The package's folder: one of Get-DFPackageOfPath's objects.
    .PARAMETER Lookup
        New-DFInventoryLookup's result, which keeps the list.
    .OUTPUTS
        System.String; empty when no entry has exactly this folder, or several don't agree.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Owner, [Parameter(Mandatory)][pscustomobject]$Lookup)
    $folder = "$([IO.Path]::Combine($Owner.Root, $Owner.Folder))\"
    $versions = @(Get-DFProductAround -Path $folder -Lookup $Lookup | Where-Object { $_.Folder -eq $folder } | ForEach-Object { $_.Version } | Select-Object -Unique)
    if ($versions.Count -eq 1) { $versions[0] } else { '' }
}

function Get-DFInstallationVersion {
    <#
    .SYNOPSIS
        Which version an installation is: by its folder in the package's folder, by the file, by a module's manifest, or by Windows' list.
    .PARAMETER Tool
        The tool record.
    .PARAMETER Copy
        One of Find-DFInstallation's Copies.
    .PARAMETER Product
        The version in Windows' list, if it has an entry of its own.
    .OUTPUTS
        System.String; empty when nothing says.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [Parameter(Mandatory)][pscustomobject]$Copy, [AllowEmptyString()][string]$Product)
    if ($Copy.Versions) { return $Copy.Versions[0] }
    if ($Tool.type -eq 'module') {
        $manifest = [IO.Path]::Combine($Copy.Real, "$($Tool.executable).psd1")
        $text = try { [IO.File]::ReadAllText($manifest) } catch { '' }
        return $(if ($text -match '(?m)^\s*[''"]?ModuleVersion[''"]?\s*=\s*[''"]([^''"]+)[''"]') { $Matches[1] } else { '' })
    }
    if ($Copy.Owner -and ($version = Get-DFPackageVersion -Copy $Copy)) { return $version }
    if ($Copy.App -or -not $Copy.Followed) { return '' }
    $info = try { [Diagnostics.FileVersionInfo]::GetVersionInfo($Copy.Real) } catch { $null }
    foreach ($text in ${info}?.ProductVersion, ${info}?.FileVersion) { if ("$text".Replace(', ', '.') -match '\d+(?:\.\d+)+(?:p\d+|-[0-9A-Za-z][0-9A-Za-z.]*)?|^\d+$' -and $Matches[0] -notmatch '^[0.]+$') { return $Matches[0] } }
    "$Product"
}
