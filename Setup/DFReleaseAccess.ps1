#Requires -Version 7.2

# What a released tool can still reach: whether a place is there, with "can't tell" as an answer of its own.
# See docs/superpowers/specs/2027-01-01-release-tools-design.md (R1, R16).

# Network roots that didn't answer, and when they were asked: each is asked once a minute at most.
$script:DFSilentRoot = @{}

function Test-DFRootAnswer {
    <#
    .SYNOPSIS
        Whether the network folder or network drive of a path answers, asked for three seconds at most. Always yes for a drive of this PC.
    .PARAMETER Path
        A full path.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][string]$Path)
    $root = [IO.Path]::GetPathRoot($Path)
    if (-not $root.StartsWith('\\') -and [IO.DriveInfo]::new($root).DriveType -ne 'Network') { return $true }
    $asked = $script:DFSilentRoot[$root]
    if ($asked -and [datetime]::UtcNow - $asked -lt [timespan]::FromMinutes(1)) { return $false }
    # A .NET method in a task of its own: waiting for it can be given up, and waiting for Windows can't.
    $look = [IO.File].GetMethod('GetAttributes', [type[]]@([string])).CreateDelegate([Func[IO.FileAttributes]], $root)
    $task = [Threading.Tasks.Task[IO.FileAttributes]]::Run($look)
    $answered = try { $task.Wait(3000) } catch { $false }
    if (-not $answered) { $script:DFSilentRoot[$root] = [datetime]::UtcNow }
    $answered
}

function Get-DFPlaceState {
    <#
    .SYNOPSIS
        Whether something is at a path: There, Gone (certainly not there) or Unreachable (nobody can tell right now).
    .DESCRIPTION
        Gone needs proof: the drive or network folder answers, and the nearest
        folder above that exists can be read. No access, a drive that isn't
        connected and a network folder that doesn't answer are no proof. Asks
        Windows for single names, and never lists what is in a folder.
    .PARAMETER Path
        A full path. A link counts as there, wherever it leads.
    .PARAMETER Depth
        How many links were followed to get here.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Path, [int]$Depth = 0)
    if ($Depth -gt 40 -or -not [IO.Path]::IsPathFullyQualified($Path) -or -not (Test-DFRootAnswer -Path $Path)) { return 'Unreachable' }
    $below = [string[]]@()
    for ($folder = $Path; $folder; $folder = [IO.Path]::GetDirectoryName($folder)) {
        try { $null = [IO.File]::GetAttributes($folder); break }
        catch [IO.FileNotFoundException], [IO.DirectoryNotFoundException] { $below = [string[]]@([IO.Path]::GetFileName($folder)) + $below }
        catch { return 'Unreachable' }
    }
    if (-not $folder) { return 'Unreachable' }   # not even the drive is there
    if (-not $below) { return 'There' }
    $info = [IO.DirectoryInfo]::new($folder)
    if ($info.LinkTarget) {
        # What is missing is missing where the link leads, and that place can be away.
        $target = try { $info.ResolveLinkTarget($false).FullName } catch { '' }
        return $(if ($target) { Get-DFPlaceState -Path ([IO.Path]::Combine([string[]](@($target) + $below))) -Depth ($Depth + 1) } else { 'Unreachable' })
    }
    # Opened to see that it may be read. No name is taken from it.
    try { [IO.Directory]::EnumerateFileSystemEntries($folder).GetEnumerator().Dispose() } catch { return 'Unreachable' }
    'Gone'
}
