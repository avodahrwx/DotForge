#Requires -Version 7.2

# Setting a copy of a tool's data aside, for Install-DFTool's setup step and Resolve-DFToolConflict
# (DotForge.Helpers loads this file too, so it uses only Shared/ functions).

function Invoke-DFConflictSetAside {
    <#
    .SYNOPSIS
        Renames each path aside (Rename-DFOldCopy), all or none: if one fails, those already renamed are renamed back (Problems names any that can't be).
    .PARAMETER Paths
        The copies to set aside.
    .PARAMETER Result
        New-DFConflictResult; Aside gets the new paths, or Problems why nothing changed.
    .PARAMETER Tool
        The tool's name, for the warning.
    .OUTPUTS
        System.Boolean: whether every path was set aside.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][string[]]$Paths,
        [Parameter(Mandatory)][pscustomobject]$Result,
        [Parameter(Mandatory)][string]$Tool
    )
    $renamed = [System.Collections.Generic.List[object]]::new()
    foreach ($path in $Paths) {
        try {
            $aside = Rename-DFOldCopy -Path $path
            $renamed.Add([pscustomobject]@{ From = $path; To = $aside })
        } catch {
            $Result.Problems = [string[]](@($Result.Problems) + "couldn't set $path aside: $($_.Exception.Message)")
            $stuck = @(foreach ($done in $renamed) {
                try { Rename-Item -LiteralPath $done.To -NewName (Split-Path $done.From -Leaf) -ErrorAction Stop }
                catch { "$($done.To) (was $($done.From))" }
            })
            if ($stuck) {
                $Result.Problems = [string[]](@($Result.Problems) + "couldn't rename $($stuck -join ', ') back: rename it to its old name yourself")
                Write-Warning "DotForge: $Tool is only partly set aside: $($Result.Problems -join '; ')"
            } else {
                Write-Warning "DotForge: nothing changed for ${Tool}: $($Result.Problems -join '; ')"
            }
            return $false
        }
    }
    $Result.Aside = [string[]]@($renamed.To)
    if ($renamed.Count) { Write-Host "Set aside (delete when you're satisfied): $($renamed.To -join ', ')" }
    $true
}

function Get-DFKeepXdgProblem {
    <#
    .SYNOPSIS
        Why the XDG copy can't be kept: a variable you set points at the existing copy, and DotForge never overrides it. Nothing when it can.
    .PARAMETER Conflicts
        Find-DFToolConflict's Conflicts with Action Conflict.
    .OUTPUTS
        System.String per variable in the way.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Conflicts)
    foreach ($item in $Conflicts) {
        $value = if ($item.Key -cnotmatch '^\$\{') { [Environment]::GetEnvironmentVariable($item.Key, 'Process') }
        if ($value -and (ConvertTo-DFPath $value) -eq $item.Existing) {
            "your $($item.Key) points at $($item.Existing): remove that variable (from your profile or user environment), open a new shell, and run this again"
        }
    }
}
