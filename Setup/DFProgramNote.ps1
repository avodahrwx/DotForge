#Requires -Version 7.2

# Where a program is that DotForge installs or updates: its file, date and size, in the tool's machine record entry (program). It lets
# Get-DFToolStatus say "installed" when this shell can't find the program, and tell two tools with one program name apart. It is evidence, not proof:
# no load reads it, and for an uninstall it only answers which installation a package is, while the file is unchanged and the package is the noted one
# (Test-DFCopyFromPackage). See docs/superpowers/specs/2026-12-31-tool-status-design.md (V12) and 2027-01-01-install-notes-design.md (C5).

function Get-DFProgramBefore {
    <#
    .SYNOPSIS
        The copies of some programs as they are now, just before a package manager runs.
    .PARAMETER Tool
        Tool records.
    .OUTPUTS
        pscustomobject: Started; Folder (the folders looked in); Copy (program -> its copies, as Get-DFProgramState gives them).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][AllowEmptyCollection()][pscustomobject[]]$Tool)
    $folders = @(Get-DFInstallFolder -Tool $Tool)
    $programs = @($Tool | Where-Object type -ne 'module' | ForEach-Object { $_.executable })
    $seen = @{}
    $copies = Find-DFProgramCopy -Name $programs -Folder $folders
    foreach ($program in $copies.Keys) { $seen[$program] = @($copies[$program] | ForEach-Object { Get-DFProgramState -Path $_ } | ForEach-Object { $_.State }) }
    [pscustomobject]@{ Started = [datetime]::UtcNow; Folder = [System.Collections.Generic.HashSet[string]]::new([string[]]$folders, [StringComparer]::OrdinalIgnoreCase); Copy = $seen }
}

function Get-DFInstallFolder {
    <#
    .SYNOPSIS
        The folders where an installer may put these programs: this shell's PATH, a new shell's, and the tools' programFolders.
    .PARAMETER Tool
        Tool records.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][AllowEmptyCollection()][pscustomobject[]]$Tool)
    $own = @(foreach ($item in $Tool) { foreach ($template in $item.programFolders) { Expand-DFNativePath $template } })
    Get-DFSearchFolder -PathValue (@($Env:Path, [Environment]::ExpandEnvironmentVariables("$(Get-DFRegistryPath)")) + $own -join [IO.Path]::PathSeparator)
}

function Get-DFProgramState {
    <#
    .SYNOPSIS
        One copy of a program as it is now: the real file behind it, and that file's date and size.
    .PARAMETER Path
        The copy's full path.
    .OUTPUTS
        pscustomobject: File (the copy); Real (the file it starts, without folder links; empty when that can't be told); Stamp; State (all of it as one text).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)
    $copy = Resolve-DFProgramCopy -Path $Path
    $real = if ($copy.Followed -and -not $copy.Missing -and -not $copy.Unreachable) { Resolve-DFProgramFolderLink -Path $copy.Program } else { '' }
    $stamp = Get-DFFileStamp -Path $(if ($real) { $real } else { $Path })
    [pscustomobject]@{ File = $Path; Real = "$real"; Stamp = $stamp; State = "$(if ($real) { $real } else { $Path })|$stamp".ToLowerInvariant() }
}

function Find-DFInstalledProgram {
    <#
    .SYNOPSIS
        The file a package manager just installed or updated for each tool: the one copy that is new or changed.
    .DESCRIPTION
        None, or more than one, and the tool is left out: then DotForge can't
        tell. The same for a launcher that can't be followed, and for a file
        that would count for two tools. A copy in a folder that wasn't looked
        in before only counts when it is newer than the run.
    .PARAMETER Tool
        Tool records.
    .PARAMETER Before
        Get-DFProgramBefore's result.
    .OUTPUTS
        System.Collections.Hashtable: tool -> [ordered]@{ path; stamp }.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param([Parameter(Mandatory)][AllowEmptyCollection()][pscustomobject[]]$Tool, [Parameter(Mandatory)][pscustomobject]$Before)
    $programs = @($Tool | Where-Object type -ne 'module')
    $copies = Find-DFProgramCopy -Name @($programs | ForEach-Object { $_.executable }) -Folder @(Get-DFInstallFolder -Tool $programs)
    $found = @{}
    foreach ($item in $programs) {
        $new = @{}
        foreach ($path in $copies[$item.executable]) {
            $now = Get-DFProgramState -Path $path
            if ($now.State -in $Before.Copy[$item.executable] -or -not $now.Stamp) { continue }
            if ($now.Real -and (Test-DFOtherToolProgram -Tool $item -Program $now.Real)) { continue }
            if (-not $Before.Folder.Contains([IO.Path]::GetDirectoryName($path)) -and -not (Test-DFNewerFile -Path $path, $now.Real -Than $Before.Started)) { continue }
            $new[$now.State] = $now
        }
        $only = @($new.Values)
        if ($only.Count -eq 1 -and $only[0].Real) { $found[$item.name] = [ordered]@{ path = $only[0].Real; stamp = $only[0].Stamp } }
    }
    foreach ($group in @($found.Keys | Group-Object { $found[$_]['path'] } | Where-Object Count -gt 1)) { foreach ($name in $group.Group) { $found.Remove($name) } }
    $found
}

function Test-DFNewerFile {
    <#
    .SYNOPSIS
        Whether any of these files was made or written after a moment.
    .PARAMETER Path
        Full paths; empty ones are left out.
    .PARAMETER Than
        The moment, in UTC.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][AllowEmptyString()][string[]]$Path, [Parameter(Mandatory)][datetime]$Than)
    foreach ($item in $Path) {
        if (-not $item) { continue }
        $file = [IO.FileInfo]::new($item)
        if ($file.Exists -and ($file.CreationTimeUtc -ge $Than -or $file.LastWriteTimeUtc -ge $Than)) { return $true }
    }
    $false
}

function Save-DFProgramNote {
    <#
    .SYNOPSIS
        Notes in the machine record where the programs are that a package manager just installed or updated.
    .DESCRIPTION
        Only for tools that have an entry. A tool whose file can't be told keeps
        what it had; an install has already cleared an older note (Set-DFEntryInstalled).
    .PARAMETER Tool
        The records of the tools that were installed or updated.
    .PARAMETER Before
        Get-DFProgramBefore's result.
    .OUTPUTS
        None. Warns when the machine record can't be changed.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][AllowEmptyCollection()][pscustomobject[]]$Tool, [Parameter(Mandatory)][pscustomobject]$Before)
    if (-not $Tool) { return }
    $found = Find-DFInstalledProgram -Tool $Tool -Before $Before
    if (-not $found.Count) { return }
    try {
        Update-DFMachineRecord {
            param([hashtable]$Tools)
            foreach ($name in $found.Keys) {
                $entry = $Tools[$name]
                if (-not $entry) { continue }
                $entry['program'] = $found[$name]
                # For a setup that fails later, while the program can't be uninstalled.
                if ($entry['undo']?['installed']) { $entry['undo']['installed']['program'] = $found[$name] }
            }
        }
    } catch { Write-Warning "DotForge: couldn't note where $(@($found.Keys | Sort-Object) -join ', ') was installed ($($_.Exception.Message))." }
}

function Get-DFProgramNote {
    <#
    .SYNOPSIS
        The file DotForge noted when it installed or updated a tool.
    .PARAMETER Entry
        The tool's machine record entry, or nothing.
    .OUTPUTS
        pscustomobject: Path; Same ($true while the file there has the same date and size); Exists. Nothing when none was noted.
    #>
    [CmdletBinding()]
    param([AllowNull()][System.Collections.IDictionary]$Entry)
    $note = ${Entry}?['program']
    if (-not $note -or -not $note['path']) { return }
    $stamp = Get-DFFileStamp -Path $note['path']
    [pscustomobject]@{ Path = [string]$note['path']; Exists = [bool]$stamp; Same = $stamp -and $stamp -eq $note['stamp'] }
}
