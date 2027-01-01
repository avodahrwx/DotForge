#Requires -Version 7.2

# The pieces of a tool's setup (links, DotForge's files, git and desktop settings) that aren't as they were. Whose a piece is: DFPieceOrigin.ps1.
# A load never calls these; Get-DFToolStatus and Install-DFTool do.

function Get-DFProgramFile {
    <#
    .SYNOPSIS
        The full path of a tool's program: the one a shim or link starts.
    .PARAMETER Tool
        A normalized tool record.
    .OUTPUTS
        System.String; empty when there is no such program.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Tool)
    $program = (Get-Command -Name $Tool.executable -CommandType Application -ErrorAction Ignore | Select-Object -First 1).Source
    if ($program) { Resolve-DFExecutableTarget -Path $program } else { '' }
}

function Get-DFFileStamp {
    <#
    .SYNOPSIS
        A file's date and size as one text (Get-DFOutsideUpdate builds the same).
    .PARAMETER Path
        A full path.
    .OUTPUTS
        System.String; empty when there is no such file.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Path)
    $file = [IO.FileInfo]::new($Path)
    if ($file.Exists) { "$($file.LastWriteTimeUtc.ToString('o')) $($file.Length)" } else { '' }
}

function Get-DFProgramStamp {
    <#
    .SYNOPSIS
        A tool's program file as one text, its date and size, which changes when the program is updated.
    .DESCRIPTION
        Looks at the program a shim or link starts. The size counts too: some
        packages give every version the same date.
    .PARAMETER Tool
        A normalized tool record.
    .OUTPUTS
        System.String; empty when there is no such program.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Tool)
    $file = Get-DFProgramFile -Tool $Tool
    if ($file) { Get-DFFileStamp -Path $file } else { '' }
}

function Test-DFPathGone {
    <#
    .SYNOPSIS
        Whether nothing is at a path. A drive that can't be reached right now is not proof.
    .PARAMETER Path
        A full path.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][string]$Path)
    if (Test-Path -LiteralPath $Path) { return $false }
    $root = [IO.Path]::GetPathRoot($Path)
    -not $root -or (Test-Path -LiteralPath $root)
}

function Get-DFArtifactKey {
    <#
    .SYNOPSIS
        What names a piece in its tool's record: a path, a variable, a git setting or a Path folder.
    .PARAMETER Artifact
        An artifact of a machine record entry.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Artifact)
    switch ($Artifact['type']) {
        { $_ -in 'desktopVariable', 'gitConfig' } { $Artifact['name'] }
        'desktopPath' { $Artifact['entry'] }
        default { "$($Artifact['path'])" }
    }
}

function Get-DFMissingPiece {
    <#
    .SYNOPSIS
        The pieces of a tool's setup that aren't as they were. Changes nothing.
    .DESCRIPTION
        Never lists what is yours: a default config file, a copy you edited, a
        file that was there before DotForge, a link that wasn't made, or a link
        that now leads elsewhere. Nor what you
        told DotForge to leave alone (SkipSetup, DesktopConfig).
    .PARAMETER Tool
        A normalized tool record.
    .PARAMETER Entry
        Its machine record entry.
    .OUTPUTS
        pscustomobject per piece: Type (link, deployed, gitConfig, desktopVariable or desktopPath); Key (Get-DFArtifactKey);
        Problem (gone; changed: a variable with another value; replaced: a link's place holds files; moved: a git setting names a program that is gone); Current (a changed variable's value).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [Parameter(Mandatory)][System.Collections.IDictionary]$Entry)
    $skipsSetup = $Tool.name -in @(Get-DFConfig SkipSetup)
    $desktop = (Test-DFIsWindows) -and (Get-DFConfig DesktopConfig -Default $true)
    foreach ($artifact in $Entry['artifacts']) {
        if (-not $artifact) { continue }
        $key = Get-DFArtifactKey -Artifact $artifact
        $current = $null
        $problem = switch ($artifact['type']) {
            'link' {
                if (-not $artifact['made'] -or (Get-DFToolLinkTarget $key)) { break }
                # A tool that finds its folder gone makes an empty one.
                if (Test-DFPathHasContent $key) { 'replaced' } elseif ((Test-Path -LiteralPath $key) -or (Test-DFPathGone $key)) { 'gone' }
            }
            # $false: it was yours. An older note doesn't say, and then what it names was DotForge's text.
            'deployed' { if (-not $skipsSetup -and $false -ne $artifact['made'] -and (Test-DFPathGone $key)) { 'gone' } }
            'gitConfig' {
                if ($skipsSetup) { break }
                $setting = Get-DFGitSetting -Name @((Get-DFGitDeclaration -Tool $Tool -Name $key).Names ?? $key)
                if ($setting.Status -eq 'Unset') { 'gone' }
                elseif ($setting.Value -eq $artifact['value'] -and (-not $artifact['role'] -or $key -like '*.program') -and [IO.Path]::IsPathFullyQualified($setting.Value) -and (Test-DFPathGone $setting.Value)) { 'moved' }
            }
            'desktopVariable' {
                if (-not $desktop) { break }
                $current = Get-DFDesktopEnvValue -Name $key
                if (-not $current) { 'gone' } elseif (-not (Test-DFDesktopEnvMatch -Current $current -Value $artifact['value'])) { 'changed' }
            }
            'desktopPath' { if ($desktop -and (Find-DFDesktopPathSegment -Value "$(Get-DFUserPathValue)" -Folder $key -AsWritten) -lt 0) { 'gone' } }
        }
        if ($problem) { [pscustomobject]@{ Type = $artifact['type']; Key = $key; Problem = $problem; Current = $current } }
    }
}

function Get-DFUpdateDamage {
    <#
    .SYNOPSIS
        The missing pieces an update of the program broke: the program changed since the record last saw them in place.
    .DESCRIPTION
        One that was missing already, or is missing while the program is the
        same, was your doing. So is a variable you also set to a third value
        in this shell, or one DotForge would now set elsewhere.
    .PARAMETER Tool
        A normalized tool record.
    .PARAMETER Entry
        Its machine record entry.
    .PARAMETER Piece
        Get-DFMissingPiece's result, when you have it.
    .PARAMETER Updated
        DotForge just ran the update, and the record saw the pieces right before it: the program needn't have changed.
    .OUTPUTS
        Get-DFMissingPiece's objects.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][pscustomobject]$Tool,
        [Parameter(Mandatory)][System.Collections.IDictionary]$Entry,
        [AllowEmptyCollection()][object[]]$Piece = @(Get-DFMissingPiece -Tool $Tool -Entry $Entry),
        [switch]$Updated
    )
    $seen = $Entry['seen']
    if (-not $seen -or -not $Piece) { return }
    $stamp = Get-DFProgramStamp -Tool $Tool
    if (-not $stamp -or ($stamp -eq $seen['program'] -and -not $Updated)) { return }
    foreach ($item in $Piece) {
        if ($item.Key -in @($seen['missing'])) { continue }
        # An update of the program never edits your git settings: you did.
        if ($item.Type -eq 'gitConfig' -and $item.Problem -eq 'gone') { continue }
        if ($item.Problem -eq 'changed') {
            $ours = (Get-DFDesktopEnvExpected -Tool $Tool | Where-Object Name -eq $item.Key).Value
            $recorded = @($Entry['artifacts'] | Where-Object { $_ -and $_['type'] -eq 'desktopVariable' -and $_['name'] -eq $item.Key })[0]['value']
            if ($ours -ne $recorded) { continue }
            $here = [Environment]::GetEnvironmentVariable($item.Key, 'Process')
            if ($here -and -not (Test-DFDesktopEnvMatch -Current $here -Value $ours) -and $here -ne (Expand-DFDesktopEnvValue -Value $item.Current)) { continue }
        }
        $item
    }
}

function Get-DFToolPieceNote {
    <#
    .SYNOPSIS
        Status lines for a tool's missing links and files, and for desktop variables an update changed, each with what fixes it.
    .DESCRIPTION
        Other desktop settings have lines of their own (Get-DFDesktopEnvNote).
    .PARAMETER Tool
        A normalized tool record.
    .PARAMETER Entry
        Its machine record entry.
    .PARAMETER Piece
        Get-DFMissingPiece's result.
    .OUTPUTS
        System.String per line.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][pscustomobject]$Tool,
        [Parameter(Mandatory)][System.Collections.IDictionary]$Entry,
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Piece
    )
    $redo = "Install-DFTool $($Tool.name) -Redo"
    foreach ($link in $Piece | Where-Object Type -eq 'link') {
        $target = @($Entry['artifacts'] | Where-Object { $_ -and $_['type'] -eq 'link' -and $_['path'] -eq $link.Key })[0]['target']
        # Its data is gone too: that line says what to do.
        if (Test-DFPathGone $target) { continue }
        if ($link.Problem -eq 'gone') { "the link $($link.Key) to your $target is gone; $redo puts it back" }
        else { "$($link.Key) holds files now, instead of the link to your $target; rename it, then $redo puts the link back" }
    }
    foreach ($folder in $Piece | Where-Object Type -eq 'deployed' | Group-Object { Split-Path $_.Key }) {
        if ($folder.Count -eq 1) { "$($folder.Group[0].Key) is gone; $redo puts it back" }
        else { "$($folder.Count) of $($Tool.name)'s files in $($folder.Name) are gone; $redo puts them back" }
    }
    foreach ($item in $Piece | Where-Object Type -eq 'gitConfig') {
        if ($item.Problem -eq 'gone') { "the git setting $($item.Key), which DotForge made, is gone; $redo puts it back" }
        else { "git's $($item.Key) names a program that is gone; $redo corrects it" }
    }
    foreach ($item in Get-DFUpdateDamage -Tool $Tool -Entry $Entry -Piece $Piece | Where-Object Problem -eq 'changed') {
        "an update changed $($item.Key) for desktop apps to $($item.Current); $redo puts DotForge's value back"
    }
}
