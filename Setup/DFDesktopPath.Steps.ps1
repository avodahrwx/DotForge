#Requires -Version 7.2

# Planning the folders a tool's setup adds to the user Path. See
# docs/superpowers/specs/2026-11-03-desktop-path-design.md.

function Get-DFDesktopPathPlan {
    <#
    .SYNOPSIS
        Classifies each folder a tool suggests for the user Path: Set, AlreadySet or Skipped.
    .DESCRIPTION
        An entry already on the user Path, however written, is AlreadySet and
        stays the user's. One that isn't a full path once expanded, or whose
        variable has another value in effect, is Skipped. A missing one is Set:
        appended, with the other copies of its commands in Shadowed.
    .PARAMETER Tool
        The tool record.
    .PARAMETER VarPlan
        Get-DFDesktopEnvPlan's results for the same run: the desktop values the guard sees.
    .OUTPUTS
        DotForge.DesktopEnvResult (Kind Path) per entry.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [AllowEmptyCollection()][object[]]$VarPlan = @())
    $desktopValue = Get-DFDesktopPathPlannedValue -VarPlan $VarPlan
    # Only a variable an update changed is Set over a value (Get-DFDesktopEnvPlan -Restore).
    $restored = @($VarPlan | Where-Object { $_.Action -eq 'Set' -and $_.Current } | ForEach-Object { $_.Name })
    $userPath = Get-DFUserPathValue
    foreach ($entry in @(Get-DFDesktopPathExpected -Tool $Tool)) {
        $result = @{ Kind = 'Path'; Tool = $Tool.name; Name = 'Path'; Value = $entry.Path }
        # The schema rejects a relative folder; one written anyway would be appended and never found again.
        if (-not [IO.Path]::IsPathFullyQualified($entry.Path)) { New-DFDesktopEnvResult @result -Action Skipped; continue }
        $index = Find-DFDesktopPathSegment -Value $userPath -Folder $entry.Path
        if ($index -ge 0) { New-DFDesktopEnvResult @result -Current ($userPath -split ';')[$index] -Action AlreadySet; continue }
        if (Test-DFDesktopPathGuard -Entry $entry -DesktopValue $desktopValue -Restored $restored) { New-DFDesktopEnvResult @result -Action Skipped; continue }
        $shadowed = @(if ($entry.Commands.Count) { Find-DFDesktopPathOtherCopy -Command $entry.Commands -Folder $entry.Path })
        New-DFDesktopEnvResult @result -Shadowed $shadowed -Action Set
    }
}

function Get-DFDesktopPathPlannedValue {
    <#
    .SYNOPSIS
        The desktop value of each variable planned in this run: DotForge's when it is Set, else the user's.
    .PARAMETER VarPlan
        Get-DFDesktopEnvPlan's results.
    .OUTPUTS
        System.Collections.Hashtable: variable name -> value.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param([AllowEmptyCollection()][object[]]$VarPlan = @())
    $values = @{}
    foreach ($item in $VarPlan) {
        $values[$item.Name] = if ($item.Action -eq 'Set') { $item.Value } else { $item.Current }
    }
    $values
}
