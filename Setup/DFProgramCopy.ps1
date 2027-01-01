#Requires -Version 7.2

# The copies of a program that its name finds on this PC, and the file each one really starts. This code only looks: it starts nothing and
# changes nothing, and it doesn't use or change what Test-DFToolAvailable remembers.

function Get-DFSearchFolder {
    <#
    .SYNOPSIS
        The folders of a PATH value, in order and each once. Empty and relative ones are left out.
    .PARAMETER PathValue
        Default: this shell's PATH.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([AllowEmptyString()][AllowNull()][string]$PathValue = $Env:Path)
    $known = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($item in "$PathValue" -split [IO.Path]::PathSeparator) {
        $folder = $item.Trim().Trim('"').Replace('/', [IO.Path]::DirectorySeparatorChar)
        if (-not $folder -or -not [IO.Path]::IsPathFullyQualified($folder)) { continue }
        $folder = [IO.Path]::TrimEndingDirectorySeparator($folder)
        if ($known.Add($folder)) { $folder }
    }
}

function Find-DFProgramCopy {
    <#
    .SYNOPSIS
        Every copy of some programs in a list of folders.
    .DESCRIPTION
        A name without an extension also finds its PATHEXT forms, as
        Test-DFExecutableOnPath does; a folder gives one copy of it. A folder
        that can't be listed is asked for each file by name.
    .PARAMETER Name
        The programs, as a tool record names them: rg.exe, pipx.
    .PARAMETER Folder
        Full paths, in the order that counts.
    .OUTPUTS
        System.Collections.Generic.Dictionary: name -> the full paths of its copies, in folder order.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][AllowEmptyCollection()][string[]]$Name, [Parameter(Mandatory)][AllowEmptyCollection()][string[]]$Folder)
    $ignoreCase = [StringComparer]::OrdinalIgnoreCase
    $copies = [System.Collections.Generic.Dictionary[string, System.Collections.Generic.List[string]]]::new($ignoreCase)
    $wanted = [System.Collections.Generic.Dictionary[string, string]]::new($ignoreCase)   # file name -> program
    $rank = [System.Collections.Generic.Dictionary[string, int]]::new($ignoreCase)        # file name -> which form of the name goes first
    foreach ($program in $Name) {
        if ($copies.ContainsKey($program)) { continue }
        $copies[$program] = [System.Collections.Generic.List[string]]::new()
        if ([IO.Path]::IsPathRooted($program)) { if ([IO.File]::Exists($program)) { $copies[$program].Add($program) }; continue }
        [string[]]$files = if ([IO.Path]::HasExtension($program)) { $program } else { @("$Env:PATHEXT" -split ';' | Where-Object { $_ } | ForEach-Object { $program + $_ }) + $program }
        for ($n = 0; $n -lt $files.Count; $n++) { $wanted[$files[$n]] = $program; $rank[$files[$n]] = $n }
    }
    [string[]]$files = @($wanted.Keys)
    $askByName = { foreach ($file in $files) { $path = [IO.Path]::Combine($item, $file); if ([IO.File]::Exists($path)) { $path } } }
    foreach ($item in $Folder) {
        if (-not [IO.Directory]::Exists($item)) { continue }
        # A few programs are found faster by name, all of them by reading the folder. (.NET compares the two lists: a loop over every file takes three times as long.)
        $here = if ($files.Count -le 20) { & $askByName }
        else {
            try {
                $there = [System.Collections.Generic.HashSet[string]]::new([IO.Directory]::GetFiles($item), $ignoreCase)
                $start = if ([IO.Path]::EndsInDirectorySeparator($item)) { $item } else { $item + [IO.Path]::DirectorySeparatorChar }
                $there.IntersectWith([string[]]($files -replace '^', $start.Replace('$', '$$')))
                $there
            } catch { & $askByName }
        }
        $best = @{}
        foreach ($path in $here) {
            $file = [IO.Path]::GetFileName($path)
            $program = $wanted[$file]
            if (-not $best.ContainsKey($program) -or $rank[$file] -lt $rank[$best[$program]]) { $best[$program] = $file }
        }
        foreach ($program in $best.Keys) { $copies[$program].Add([IO.Path]::Combine($item, $best[$program])) }
    }
    $copies
}

function Resolve-DFProgramCopy {
    <#
    .SYNOPSIS
        What one copy of a program starts: itself, or the program a launcher leads to.
    .PARAMETER Path
        Its full path.
    .OUTPUTS
        pscustomobject: File (the copy); Program (what it starts; the copy itself when that can't be told); Followed ($false for a launcher
        that can't be followed); Missing ($true when what it starts isn't there); Unreachable (the drive or share that can't be reached, else empty).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)
    $result = [pscustomobject]@{ File = $Path; Program = $Path; Followed = $true; Missing = $false; Unreachable = '' }
    $launcher = try { Get-DFLauncherTarget -Path $Path } catch { [pscustomobject]@{ Target = ''; Arguments = $false } }
    if (-not $launcher) { return $result }
    if (-not $launcher.Target) { $result.Followed = $false; return $result }
    $result.Program = $launcher.Target
    # With arguments of its own it may start something like java, which says nothing about the tool.
    $result.Followed = -not $launcher.Arguments
    if (-not [IO.File]::Exists($launcher.Target)) {
        $result.Unreachable = Get-DFUnreachableRoot -Path $launcher.Target
        $result.Missing = -not $result.Unreachable
    }
    $result
}

function Get-DFUnreachableRoot {
    <#
    .SYNOPSIS
        The drive or network share of a path when it can't be reached right now.
    .PARAMETER Path
        A full path.
    .OUTPUTS
        System.String; empty when it can be reached.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Path)
    $root = [IO.Path]::GetPathRoot($Path)
    if ($root -and -not [IO.Directory]::Exists($root)) { $root } else { '' }
}

function Resolve-DFProgramFolderLink {
    <#
    .SYNOPSIS
        A file's path without folder links in it: where it really is, whatever folder led there.
    .DESCRIPTION
        fnm gives each shell a folder of its own that leads to the real one,
        and scoop's `current` leads to a version's.
    .PARAMETER Path
        A full path.
    .OUTPUTS
        System.String; empty when the links go round in a circle.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Path)
    for ($round = 0; $round -lt 40; $round++) {
        $root = [IO.Path]::GetPathRoot($Path)
        $parts = @($Path.Substring($root.Length) -split '[\\/]' | Where-Object { $_ })
        $current = $root; $next = ''
        for ($n = 0; $n -lt $parts.Count - 1; $n++) {
            $current = [IO.Path]::Combine($current, $parts[$n])
            $folder = [IO.DirectoryInfo]::new($current)
            if (-not ($folder.Attributes -band [IO.FileAttributes]::ReparsePoint) -or [int]$folder.Attributes -eq -1) { continue }
            # OneDrive's folders are marked like links, and lead nowhere else.
            $target = try { $folder.ResolveLinkTarget($false) } catch { $null }
            if (-not $target) { continue }
            $next = [IO.Path]::Combine([string[]](@($target.FullName) + @($parts[($n + 1)..($parts.Count - 1)])))
            break
        }
        if (-not $next) { return $Path }
        $Path = $next
    }
    ''
}

function Test-DFOtherToolProgram {
    <#
    .SYNOPSIS
        Whether a program is another tool's: it lies beside a file the tool's record names (notBeside).
    .PARAMETER Tool
        A normalized tool record.
    .PARAMETER Program
        The program's full path, not its launcher's.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [Parameter(Mandatory)][string]$Program)
    $folder = [IO.Path]::GetDirectoryName($Program)
    foreach ($file in @($Tool.notBeside) + @($Tool.xdg?.folderCheck?.notBeside)) { if ($file -and [IO.File]::Exists([IO.Path]::Combine($folder, $file))) { return $true } }
    $false
}
