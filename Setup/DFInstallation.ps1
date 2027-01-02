#Requires -Version 7.2

# Which installations of a tool are on this PC. The status, the inventory and the uninstall plan all ask here, so they can't contradict each other.
# It looks at what this shell or a new one finds, at the package managers' folders, and at the places a tool's record names: so it's what was found,
# never "all". It only looks: it starts nothing and writes nothing. What each one is and who looks after it is in DFInstallationFact.ps1.
# See docs/superpowers/specs/2027-01-01-installations-design.md (N5 to N7).

function Get-DFInstallation {
    <#
    .SYNOPSIS
        The installations of tools that were found on this PC, and what DotForge knows about each.
    .PARAMETER Tool
        The tool records to answer for.
    .PARAMETER Lookup
        New-DFInventoryLookup's result. For many tools with one lookup, each folder is gone through once.
    .OUTPUTS
        pscustomobject per tool: Tool; Installations (DotForge.Installation objects made for this answer, the one in use first and other products last);
        Several ($true when it's certainly here more than once: another product, a program that could be another tool's, and a launcher that may start one of the others don't count);
        Complete ($false when there can be more); Why (the places that can't be looked in, as sentences without a period); Blind (Get-DFBlindPlace's result).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][AllowEmptyCollection()][pscustomobject[]]$Tool, [Parameter(Mandatory)][pscustomobject]$Lookup)
    foreach ($item in $Tool) {
        $here = Find-DFInstallation -Tool $item -Lookup $Lookup
        # One in the package of another tool with the same program name is that tool's, and it's in that tool's list.
        $mine = @($here.Copies | Where-Object Kind -notin 'Other', 'Theirs')
        $sorted = @($mine | Where-Object { $_ -eq $here.InUse }) + @($mine | Where-Object { $_ -ne $here.InUse }) + @($here.Copies | Where-Object Kind -eq 'Other')
        $blind = Get-DFBlindPlace -Tool $item -Lookup $Lookup
        $why = [string[]]@(Get-DFLostPlaceText -Root $blind.Root -Folder $blind.Folder -Start $(if ($mine) { 'there may be another one' } else { 'it may be' }))
        $installations = [object[]]@(foreach ($copy in $sorted) { New-DFInstallation -Tool $item -Copy $copy -Here $here -Lookup $Lookup })
        [pscustomobject]@{
            Tool          = $item.name
            Installations = $installations
            Several       = Test-DFSeveralInstallation -Copy $sorted -Installation $installations
            Complete      = -not $why
            Why           = $why
            Blind         = $blind
        }
    }
}

function Test-DFSeveralInstallation {
    <#
    .SYNOPSIS
        Whether a tool is certainly here more than once.
    .PARAMETER Copy
        Its installations, from Find-DFInstallation.
    .PARAMETER Installation
        The same ones in the same order, as New-DFInstallation's results.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([AllowEmptyCollection()][object[]]$Copy = @(), [AllowEmptyCollection()][object[]]$Installation = @())
    $certain = 0; $from = @(); $open = @()
    for ($i = 0; $i -lt $Copy.Count; $i++) {
        if ($Copy[$i].Kind -ne 'Own') { continue }
        # A Windows app is always a program of its own, also when its file can't be followed.
        if ($Copy[$i].Followed -or $Copy[$i].App) { $certain++; $from += $Installation[$i].Via } else { $open += , $Installation[$i].Via }
    }
    # A launcher of a package manager that none of the others is from starts something else. Of any other launcher nobody knows.
    foreach ($via in $open) { if ($via -and $via -notin $from) { $certain++; $from += $via } }
    $certain -gt 1
}

function Find-DFInstallation {
    <#
    .SYNOPSIS
        The installations of one tool, without what DotForge knows about them. Several ways to one program are one installation.
    .PARAMETER Tool
        The tool record.
    .PARAMETER Lookup
        New-DFInventoryLookup's result, which keeps the answer.
    .OUTPUTS
        pscustomobject: Copies (PATH first; see New-DFInstallationCopy); InUse (the one DotForge uses: the one it puts first for this tool, else the first a new shell finds; $null when that isn't known);
        Resolved (the one this shell finds, if any).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [Parameter(Mandatory)][pscustomobject]$Lookup)
    if (-not $Lookup.Here.ContainsKey($Tool.name)) {
        $Lookup.Here[$Tool.name] = if ($Tool.type -eq 'module') { Find-DFModuleInstallation -Tool $Tool -Lookup $Lookup } else { Find-DFProgramInstallation -Tool $Tool -Lookup $Lookup }
    }
    $Lookup.Here[$Tool.name]
}

function New-DFInstallationCopy {
    <#
    .SYNOPSIS
        One installation as Find-DFInstallation keeps it.
    .PARAMETER Kind
        Own: certainly this tool's. Unsure: it could be another tool's with the same program name. Theirs: it's in the package of another such tool. Other: another product's program.
    .PARAMETER Path
        Where it's found: the program a launcher starts, else the file itself.
    .PARAMETER Real
        The same without links, short names and drives that stand for a folder. What tells one installation from another.
    .PARAMETER File
        The file that was found, such as a launcher.
    .PARAMETER Field
        Any of the other properties.
    .PARAMETER Lookup
        New-DFInventoryLookup's result.
    .OUTPUTS
        pscustomobject: Kind; Path; Paths (every path that leads to it, Path first); Real; Owner (Get-DFPackageOfPath's result); Followed ($false when it only starts the program, and where that is can't be told);
        Hidden ($true when neither this shell nor a new one finds it by PATH); Manager (for a hidden one, the package manager whose folder it's in, and Loads: whether its programs are found once it has loaded);
        App (the Windows app it belongs to); Left (DotForge noted it, and nothing leads to it any more); Versions (a module's, highest first); Files (what was found, for telling which one a shell finds).
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Makes an object, changes nothing.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Kind, [Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string]$Real, [Parameter(Mandatory)][string]$File, [hashtable]$Field = @{}, [Parameter(Mandatory)][pscustomobject]$Lookup)
    $copy = [pscustomobject]@{
        Kind = $Kind; Path = ConvertTo-DFPath $Path; Paths = [System.Collections.Generic.List[string]]::new(); Real = $Real; Owner = Get-DFPackageOfPath -Path $Real -Lookup $Lookup
        Followed = $true; Hidden = $false; Manager = $null; App = ''; Left = $false; Versions = [string[]]@(); Files = [System.Collections.Generic.List[string]]::new()
    }
    foreach ($key in $Field.Keys) { $copy.$key = $Field[$key] }
    $copy.Files.Add($File)
    foreach ($item in $copy.Path, (ConvertTo-DFPath $File)) { if ($item -notin $copy.Paths) { $copy.Paths.Add($item) } }
    $copy
}

function Add-DFInstallationCopy {
    <#
    .SYNOPSIS
        Adds an installation to a list, or another way to one that is in it.
    .PARAMETER List
        The list.
    .PARAMETER Copy
        New-DFInstallationCopy's result.
    .PARAMETER Lookup
        New-DFInventoryLookup's result.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][AllowEmptyCollection()][System.Collections.Generic.List[object]]$List, [Parameter(Mandatory)][pscustomobject]$Copy, [Parameter(Mandatory)][pscustomobject]$Lookup)
    # Asking Windows what a drive letter stands for takes a moment, and only matters with two drives.
    $root = [IO.Path]::GetPathRoot($Copy.Real)
    $drives = foreach ($item in $List) { if ([IO.Path]::GetPathRoot($item.Real) -ne $root) { $true; break } }
    if ($drives) { foreach ($item in @($List) + $Copy) { $item.Real = Resolve-DFDrivePath -Path $item.Real -Lookup $Lookup } }
    $same = foreach ($item in $List) { if ($item.Real -eq $Copy.Real) { $item; break } }
    if ($same) { Join-DFInstallationCopy -Into $same -Copy $Copy } else { $List.Add($Copy) }
}

function Join-DFInstallationCopy {
    <#
    .SYNOPSIS
        Makes two ways to one installation one entry, which keeps the place of the first.
    .PARAMETER Into
        The entry that stays.
    .PARAMETER Copy
        The other one.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Into, [Parameter(Mandatory)][pscustomobject]$Copy)
    foreach ($path in $Copy.Paths) { if ($path -notin $Into.Paths) { $Into.Paths.Add($path) } }
    $Into.Files.AddRange($Copy.Files)
    # One way that says whose it is is enough, and so is one that leads to the program. The empty file of a Windows app doesn't.
    if ($Copy.Kind -eq 'Own') { $Into.Kind = 'Own' }
    if (($Copy.Followed -and -not $Into.Followed) -or ($Into.App -and -not $Copy.App)) { $Into.Followed = $Copy.Followed; $Into.Real = $Copy.Real; $Into.App = $Copy.App; $Into.Owner = $Copy.Owner }
}

function Join-DFSameProduct {
    <#
    .SYNOPSIS
        Two files of a tool that one product, package or Windows app brought are one installation: Git has a git.exe in cmd and one in ucrt64\bin. Two versions of a package are two.
    .PARAMETER List
        The tool's installations.
    .PARAMETER Lookup
        New-DFInventoryLookup's result.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][AllowEmptyCollection()][System.Collections.Generic.List[object]]$List, [Parameter(Mandatory)][pscustomobject]$Lookup)
    if ($List.Count -lt 2) { return }
    $first = @{}
    # Reading Windows' list takes a moment, and one file alone has nothing to share a product with.
    $loose = @($List | Where-Object { -not $_.Owner -and -not $_.App }).Count -gt 1
    foreach ($copy in @($List)) {
        $app = Get-DFCopyApp -Copy $copy
        $place = if ($app) { "app|$app" } elseif (-not $copy.Owner -and -not $loose) { '' } elseif ($copy.Owner) { "$([IO.Path]::Combine($copy.Owner.Root, $copy.Owner.Folder))|$(Get-DFPackageVersion -Copy $copy)" } else { @(Get-DFProductAround -Path $copy.Real -Lookup $Lookup)[0]?.Folder }
        if (-not $place) { continue }
        # Another product's file isn't the tool, also when both lie in one folder.
        $key = "$place|$(if ($copy.Kind -in 'Own', 'Unsure') { 'mine' } else { $copy.Kind })"
        if ($first[$key]) { Join-DFInstallationCopy -Into $first[$key] -Copy $copy; $null = $List.Remove($copy) } else { $first[$key] = $copy }
    }
}

function Get-DFCopyApp {
    <#
    .SYNOPSIS
        The Windows app that an installation is: by the empty file that starts it, or by the folder Windows keeps the app in (WindowsApps\Microsoft.PowerShell_7.7.1.0_x64__8wekyb3d8bbwe).
    .PARAMETER Copy
        New-DFInstallationCopy's result.
    .OUTPUTS
        System.String: the app's name and its publisher (Microsoft.PowerShell_8wekyb3d8bbwe); empty for anything else.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Copy)
    if ($Copy.App) { @(Get-DFAppOfFile -Path $Copy.Files[0] -Publisher)[0] }
    elseif ($Copy.Real -match '\\WindowsApps\\([^\\_]+)_[^\\]*(_[0-9a-z]{13})\\') { $Matches[1] + $Matches[2] } else { '' }
}

function Find-DFProgramInstallation {
    <#
    .SYNOPSIS
        Find-DFInstallation's answer for a program.
    .PARAMETER Tool
        The tool record.
    .PARAMETER Lookup
        New-DFInventoryLookup's result.
    .OUTPUTS
        See Find-DFInstallation.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [Parameter(Mandatory)][pscustomobject]$Lookup)
    $copies = [System.Collections.Generic.List[object]]::new()
    $found = Get-DFFoundCopy -Tool $Tool -Lookup $Lookup
    $entry = $Lookup.Entries[$Tool.name]
    $note = Get-DFProgramNote -Entry $entry
    $others = @(Get-DFSharingTool -Tool $Tool -Lookup $Lookup)
    $known = if ($others) { Get-DFKnownCopy -Tool $Tool -Copy $found.Own -Note $note -OtherTool $others -Lookup $Lookup } else { [pscustomobject]@{ Own = $found.Own; Unsure = @(); Theirs = @() } }
    foreach ($group in @{ Kind = 'Own'; Copy = $known.Own }, @{ Kind = 'Unsure'; Copy = $known.Unsure }, @{ Kind = 'Theirs'; Copy = $known.Theirs }, @{ Kind = 'Other'; Copy = $found.Other }) {
        foreach ($copy in $group.Copy) {
            $start = Get-DFLauncherProgram -Tool $Tool -Copy $copy -Lookup $Lookup
            # A launcher with arguments of its own may start something like java. One that starts a program of the same name leads to the tool's.
            $led = $copy.Followed -or ($copy.Program -ne $copy.File -and [IO.Path]::GetFileNameWithoutExtension($copy.Program) -eq [IO.Path]::GetFileNameWithoutExtension($copy.File))
            $only = -not $start -and (-not $led -or (Test-DFLauncherFile -Tool $Tool -Copy $copy -Lookup $Lookup))
            $real = Get-DFTruePath -Path $(if ($start) { $start } elseif ($only) { $copy.File } else { $copy.Program })
            if ($real) { Add-DFInstallationCopy -List $copies -Lookup $Lookup -Copy (New-DFInstallationCopy -Kind $group.Kind -Path $copy.Program -Real $real -File $copy.File -Lookup $Lookup -Field @{ Followed = -not $only; App = $copy.App }) }
        }
    }
    # A file DotForge noted that no shell finds right now. Of a name that two tools have, only an unchanged one says whose it is.
    if ($note -and ($note.Same -or ($note.Exists -and -not $others)) -and ($real = Get-DFTruePath -Path $note.Path)) {
        # When a shell finds another one that could be anyone's, this may only be what an update left behind, unless the package manager that leads to it isn't loaded.
        $left = $known.Unsure -and -not $known.Own -and -not @(Get-DFUnloadedBringer -Tool $Tool -Lookup $Lookup -Recorded)
        Add-DFInstallationCopy -List $copies -Lookup $Lookup -Copy (New-DFInstallationCopy -Kind $(if ($left) { 'Unsure' } else { 'Own' }) -Path $note.Path -Real $real -File $note.Path -Lookup $Lookup -Field @{ Left = [bool]$left })
    }
    foreach ($hidden in Get-DFHiddenProgram -Tool $Tool -Known @($copies | ForEach-Object { $_.Real }) -Lookup $Lookup) {
        Add-DFInstallationCopy -List $copies -Lookup $Lookup -Copy (New-DFInstallationCopy -Kind Own -Path $hidden.File -Real (Get-DFTruePath -Path $hidden.File) -File $hidden.File -Lookup $Lookup -Field @{ Hidden = $true; Manager = $hidden.Manager })
    }
    Join-DFSameProduct -List $copies -Lookup $Lookup
    [pscustomobject]@{
        Copies   = $copies.ToArray()
        InUse    = Select-DFUsedCopy -Copy @($copies | Where-Object Kind -ne 'Other') -First "$(${entry}?['programFolder'])" -Lookup $Lookup
        Resolved = $copies | Where-Object { $found.First -and $found.First -in $_.Files } | Select-Object -First 1
    }
}

function Select-DFUsedCopy {
    <#
    .SYNOPSIS
        Which installation DotForge uses: the one in the folder it puts first for the tool, else the first a new shell finds. The only one there is, when PATH doesn't show it: also one that is found once its package manager has loaded, but none that no shell finds.
    .PARAMETER Copy
        The tool's installations.
    .PARAMETER First
        The folder from the machine record, if any.
    .PARAMETER Lookup
        New-DFInventoryLookup's result.
    .OUTPUTS
        One of them, or nothing.
    #>
    [CmdletBinding()]
    param([AllowEmptyCollection()][object[]]$Copy = @(), [AllowEmptyString()][string]$First, [Parameter(Mandatory)][pscustomobject]$Lookup)
    $seen = @(foreach ($item in $Copy) { if (-not $item.Hidden) { $item } })
    $at = @{}
    foreach ($item in $seen) { foreach ($file in $item.Files) { $place = [IO.Path]::GetDirectoryName($file); if (-not $at.ContainsKey($place)) { $at[$place] = $item } } }
    foreach ($folder in @($First) + $Lookup.Order) { if ($folder -and $at.ContainsKey($folder)) { return $at[$folder] } }
    if ($seen.Count -eq 1) { $seen[0] } elseif (-not $seen -and @($Copy).Count -eq 1 -and @($Copy)[0].Manager.Loads) { @($Copy)[0] }
}

function Find-DFModuleInstallation {
    <#
    .SYNOPSIS
        Find-DFInstallation's answer for a PowerShell module: each module folder that has it. Several versions in one folder are one installation.
    .PARAMETER Tool
        The tool record.
    .PARAMETER Lookup
        New-DFInventoryLookup's result.
    .OUTPUTS
        See Find-DFInstallation. InUse and Resolved are the first one.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [Parameter(Mandatory)][pscustomobject]$Lookup)
    $copies = [System.Collections.Generic.List[object]]::new()
    $add = {
        param([string]$Folder, [hashtable]$Field = @{})
        if (-not (Test-DFModuleFolder -Path $Folder)) { return }
        $versions = [string[]]@([IO.Directory]::GetDirectories($Folder) | ForEach-Object { [IO.Path]::GetFileName($_) } | Where-Object { $_ -as [version] } | Sort-Object { [version]$_ } -Descending)
        $real = Get-DFRealPath -Path (Get-DFTruePath -Path $Folder)
        if ($real) { Add-DFInstallationCopy -List $copies -Lookup $Lookup -Copy (New-DFInstallationCopy -Kind Own -Path $Folder -Real $real -File $Folder -Lookup $Lookup -Field (@{ Versions = $versions } + $Field)) }
    }
    foreach ($place in $Lookup.ModuleFolder) { & $add ([IO.Path]::Combine($place, $Tool.executable)) }
    $first = $copies | Select-Object -First 1
    foreach ($folder in Get-DFPackageFolder -Tool $Tool -Lookup $Lookup) { & $add $folder.Path @{ Hidden = $true; Manager = $folder.Manager } }
    [pscustomobject]@{ Copies = $copies.ToArray(); InUse = $first; Resolved = $first }
}

function Get-DFBlindPlace {
    <#
    .SYNOPSIS
        Where there can be another installation that nobody can see right now: a drive or share that is gone, or a folder that can't be read.
    .PARAMETER Tool
        The tool record.
    .PARAMETER Lookup
        New-DFInventoryLookup's result.
    .OUTPUTS
        pscustomobject: Root (drives and shares that can't be reached); Folder (folders that can't be read).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [Parameter(Mandatory)][pscustomobject]$Lookup)
    $module = $Tool.type -eq 'module'
    $found = if (-not $module) { Get-DFFoundCopy -Tool $Tool -Lookup $Lookup }
    $note = Get-DFProgramNote -Entry $Lookup.Entries[$Tool.name]
    $roots = @(@($found.Unreachable) + $(if ($note) { Get-DFUnreachableRoot -Path $note.Path }) + $(Get-DFLostRoot -Lookup $Lookup -Module:$module) | Where-Object { $_ } | Select-Object -Unique)
    $closed = @(@($found.Unreadable) + @(Get-DFClosedPlace -Tool $Tool -Lookup $Lookup) | Where-Object { $_ } | Select-Object -Unique)
    [pscustomobject]@{ Root = [string[]]$roots; Folder = [string[]]$closed }
}

function Get-DFInstallationHere {
    <#
    .SYNOPSIS
        The installations of a tool as an uninstall looks at them: the ones a shell finds or DotForge noted.
    .PARAMETER Tool
        The tool record.
    .PARAMETER Lookup
        New-DFInventoryLookup's result.
    .OUTPUTS
        pscustomobject: Copies (Path, as shown; Real, without links; Owner, from Get-DFPackageOfPath; Version, a module's); InUse (the Path of the one in use; empty when that isn't known);
        Unknown (where it could be that nobody can look right now, per place: Why; By, the package managers that would have to be loaded).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [Parameter(Mandatory)][pscustomobject]$Lookup)
    $here = Find-DFInstallation -Tool $Tool -Lookup $Lookup
    $copies = [object[]]@(foreach ($copy in $here.Copies) {
        if ($copy.Hidden -or $copy.Kind -eq 'Other') { continue }
        [pscustomobject]@{ Path = $copy.Path; Real = $copy.Real; Owner = $copy.Owner; Version = $(if ($copy.Versions.Count -gt 1) { "versions $(Join-DFNameList -Name $copy.Versions)" } elseif ($copy.Versions) { "version $($copy.Versions)" } else { '' }) }
    })
    $unknown = @(if ($copies) { }
        elseif ($Tool.type -eq 'module') { $lost = @(Get-DFLostRoot -Lookup $Lookup -Module); if ($lost) { [pscustomobject]@{ Why = Get-DFLostPlaceText -Root $lost; By = @() } } }
        else { Get-DFUnsearchedPlace -Tool $Tool -Found (Get-DFFoundCopy -Tool $Tool -Lookup $Lookup) -Note (Get-DFProgramNote -Entry $Lookup.Entries[$Tool.name]) -Lookup $Lookup })
    [pscustomobject]@{ Copies = $copies; InUse = $(if ($here.InUse -and -not $here.InUse.Hidden) { $here.InUse.Path } else { '' }); Unknown = $unknown }
}

function Get-DFTruePath {
    <#
    .SYNOPSIS
        One way to write where a file is: without links, without a short name such as PROGRA~1, and without the \\?\ prefix.
    .PARAMETER Path
        A full path.
    .OUTPUTS
        System.String; empty when its links go round in a circle.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Path)
    $plain = if ($Path.StartsWith('\\?\UNC\', [StringComparison]::OrdinalIgnoreCase)) { '\\' + $Path.Substring(8) } elseif ($Path.StartsWith('\\?\')) { $Path.Substring(4) } else { $Path }
    # .NET writes a short name out when the file is there.
    Resolve-DFProgramFolderLink -Path ([IO.Path]::GetFullPath($plain))
}

function Resolve-DFDrivePath {
    <#
    .SYNOPSIS
        A path on a drive that stands for a folder (subst), as the path in that folder. Any other path comes back as it is.
    .PARAMETER Path
        A full path.
    .PARAMETER Lookup
        New-DFInventoryLookup's result, which keeps what each drive stands for.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][pscustomobject]$Lookup)
    $root = [IO.Path]::GetPathRoot($Path)
    if ($root -notmatch '^[A-Za-z]:\\$') { return $Path }
    if (-not $Lookup.Drive.ContainsKey($root)) { $Lookup.Drive[$root] = Get-DFDriveTarget -Root $root }
    $target = $Lookup.Drive[$root]
    if ($target) { Get-DFTruePath -Path ([IO.Path]::Combine($target, $Path.Substring($root.Length))) } else { $Path }
}

function Get-DFDriveTarget {
    <#
    .SYNOPSIS
        The folder a drive letter stands for when it was made with subst.
    .PARAMETER Root
        The drive's root, such as X:\.
    .OUTPUTS
        System.String; empty for a drive of its own, and when Windows can't be asked.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Root)
    if (-not (Test-DFIsWindows)) { return '' }
    try {
        if (-not ('DotForge.Drive' -as [type])) {
            Add-Type -Namespace DotForge -Name Drive -MemberDefinition '
                [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
                public static extern uint QueryDosDevice(string name, [Out] char[] target, uint length);'
        }
        $text = [char[]]::new(2048)
        $length = [DotForge.Drive]::QueryDosDevice($Root.Substring(0, 2), $text, $text.Length)
        $target = [string]::new($text, 0, [int]$length).Split([char]0)[0]
        if ($target -match '^\\\?\?\\([A-Za-z]:\\.*)$') { $Matches[1] } else { '' }
    } catch { Write-Verbose "DotForge: can't tell what $Root stands for: $($_.Exception.Message)"; '' }
}
