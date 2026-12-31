#Requires -Version 7.2

function Write-DFToolSetupPlan {
    <#
    .SYNOPSIS
        Prints what setting tools up would change: one line per step, and one line for all tools that only need recording. Says nothing about a tool that is done.
    .PARAMETER Plan
        Get-DFToolSetupPlan results.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Plan)
    # Nothing to change on disk, so they don't get a line each.
    $recordOnly = @($Plan | Where-Object { $_.Unrecorded -and -not $_.Steps.Count -and -not $_.Question.Count -and -not $_.Problem -and -not $_.OwnFolder })
    $shown = @($Plan | Where-Object { -not $_.Done -and $_ -notin $recordOnly })
    $width = (@($shown | ForEach-Object { $_.Tool.Length }) | Measure-Object -Maximum).Maximum
    foreach ($item in $shown) {
        $name = $item.Tool
        foreach ($line in Get-DFSetupPlanLine -Plan $item) {
            $color = if ($line.Attention) { @{ ForegroundColor = 'Yellow' } } else { @{} }
            Write-Host ("  {0}  {1,-7} {2}" -f $name.PadRight([int]$width), $line.Label, $line.Text) @color
            $name = ''   # named once, on its first line
        }
    }
    if ($recordOnly) { Write-Host "  Nothing to change, only recorded as set up: $(@($recordOnly | ForEach-Object { $_.Tool }) -join ', ')" }
}

function Get-DFSetupPlanLine {
    <#
    .SYNOPSIS
        One tool's plan as lines to print.
    .PARAMETER Plan
        A Get-DFToolSetupPlan result.
    .OUTPUTS
        pscustomobject per line: Label, Text, Attention (needs the user).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Plan)
    $line = { param($Label, $Text, $Attention = $false) [pscustomobject]@{ Label = $Label; Text = $Text; Attention = $Attention } }
    if ($Plan.Problem) { return & $line 'problem' $Plan.Problem $true }
    foreach ($item in $Plan.Question) {
        $where = @($item.OldPaths | ForEach-Object { Format-DFHomePath $_ }) -join ', '
        $both = if ($item.TargetHasContent) { ", and also in $(Format-DFHomePath $item.Target)" }
        & $line 'asks' "about your existing data in $where$both" $true
    }
    # One line per folder: a tool can have many.
    foreach ($folder in $Plan.Steps | Where-Object Action -eq 'Deploy' | Group-Object { Split-Path $_.Path }) {
        $where = (Format-DFHomePath $folder.Name).Replace('${EXECUTABLE_DIR}', "$($Plan.Tool)'s program folder")
        $place = if ($folder.Count -eq 1) { Join-Path $where (Split-Path $folder.Group[0].Path -Leaf) } else { "$($folder.Count) of DotForge's files in $where" }
        # The record can say what the files are, so that a file named after another tool isn't taken for that tool.
        $names = @($folder.Group | ForEach-Object { [IO.Path]::GetFileNameWithoutExtension($_.Path) })
        $what = if ($folder.Group[0].Text -and $names.Count -le 5) { "$($folder.Group[0].Text)".Replace('{name}', $names -join ', ') }
        & $line 'file' $(if ($what) { "$what ($place)" } else { $place })
    }
    foreach ($step in $Plan.Steps | Where-Object Action -ne 'Deploy') {
        $path = Format-DFHomePath $step.Path
        switch ($step.Action) {
            'Unlink' { & $line 'unlink' "$path, because $(Format-DFHomePath $step.Target) is gone" }
            'Aside'  { & $line 'aside' "$path is renamed, never deleted" }
            'Link'   { & $line 'link' "$path -> $(Format-DFHomePath $step.Target)" }
            'Folder' { & $line 'folder' $path }
            'Seed'   { & $line 'file' $path }
            'SetupScript' { foreach ($text in $step.Text) { & $line 'change' $text } }
            'GitConfig' { & $line 'change' "sets $path in your global git config to $(if ($step.Target) { Format-DFHomePath $step.Target } else { "$($Plan.Tool)'s program" })" }
            'GitRole' { & $line 'change' "$($step.Text)" }
            'CommandSwitch' { & $line 'change' "$($step.Text)" }
            'Service' { & $line 'service' "$($step.Text)" }
            'DesktopVariable' { & $line 'desktop' "$path = $($step.Target)$(if ($step.Text) { "; $($step.Text)" })" }
            'DesktopPath' { & $line 'desktop' "adds $path to the end of your user Path$(if ($step.Text) { "; $($step.Text)" })" }
        }
    }
    foreach ($note in $Plan.Notes) { & $line 'keeps' $note }
    foreach ($remark in $Plan.Remarks) { & $line 'note' $remark }
}

function Format-DFHomePath {
    <#
    .SYNOPSIS
        A path to show, with the home folder written as ~.
    .PARAMETER Path
        A canonical path.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Path)
    $home_ = $HOME + [IO.Path]::DirectorySeparatorChar
    if ($Path.StartsWith($home_, [StringComparison]::OrdinalIgnoreCase)) { '~' + $Path.Substring($HOME.Length) } else { $Path }
}
