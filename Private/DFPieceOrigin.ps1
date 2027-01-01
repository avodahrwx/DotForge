#Requires -Version 7.2

# Whose a thing is that a tool's record notes. DotForge changes and removes only what it made and what is still as it left it, so everything that updates,
# removes or hands over such a thing asks here. What was there already, and what an older note doesn't say, is never DotForge's.
# See docs/superpowers/specs/2027-01-01-install-notes-design.md (C3, C8).

function Get-DFPieceStamp {
    <#
    .SYNOPSIS
        When a file or link was made, a file last written, and where it really is, as one text: another file with the same content has other dates.
    .DESCRIPTION
        The place without links counts too. A folder keeps its files' dates when
        you move it into your dotfiles and leave a link in its place, and then
        the files are yours to change.
    .PARAMETER Path
        A full path. The dates are the link's own when it is one.
    .PARAMETER Link
        It's a link: only when it was made.
    .OUTPUTS
        System.String; empty when nothing is there.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Path, [switch]$Link)
    $file = [IO.FileInfo]::new($Path)
    if ([int]$file.Attributes -eq -1) { return '' }
    # Its folder's: what the link itself leads to is compared on its own.
    $folder = Get-DFRealPath -Path ([IO.Path]::GetDirectoryName($Path))
    # Never a date alone: read back from JSON, that would be a date and not this text.
    "$(if ($Link) { "made $($file.CreationTimeUtc.ToString('o'))" } else { "$($file.CreationTimeUtc.ToString('o')) $($file.LastWriteTimeUtc.ToString('o'))" }) in $folder"
}

function Get-DFPieceOrigin {
    <#
    .SYNOPSIS
        Whose a noted file, link or git line is. Changes nothing.
    .DESCRIPTION
        Only Made may be changed or removed. A git line has no date, and whether
        it's still there is git's to say: Made, Found or Unknown.
    .PARAMETER Artifact
        An artifact of a machine record entry: deployed, link, seed or gitInclude.
    .OUTPUTS
        System.String. Made: DotForge made it, and it's as DotForge left it. Found: it was there already. Unknown: an older note that doesn't say.
        Edited: DotForge made it, and its content is another now. Replaced: something else is in its place. Gone. Unreachable: nobody can look right now.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Artifact)
    $type = $Artifact['type']
    $made = if ($type -eq 'seed') { $Artifact['created'] } else { $Artifact['made'] }
    $answer = if ($null -eq $made) { 'Unknown' } elseif ($made) { 'Made' } else { 'Found' }
    if ($type -notin 'deployed', 'link', 'seed') { return $answer }
    $path = "$($Artifact['path'])"
    $target = Get-DFToolLinkTarget -Path $path
    if (-not $target -and -not (Test-Path -LiteralPath $path)) { return $(if (Test-DFPathGone -Path $path) { 'Gone' } else { 'Unreachable' }) }
    if ($type -eq 'seed') { return $answer }
    if ($type -eq 'link') {
        if (-not $target -or $target -ne (ConvertTo-DFPath $Artifact['target'])) { return 'Replaced' }
        # An older note says "made" for a link of yours that led there already, so without a date it proves nothing.
        if ($answer -eq 'Made' -and -not $Artifact['stamp']) { return 'Unknown' }
    } else {
        $hash = (Get-FileHash -LiteralPath $path -ErrorAction Ignore)?.Hash
        if (-not $hash) { return 'Unreachable' }
        if ($answer -ne 'Found' -and $hash -ne $Artifact['hash']) { return 'Edited' }
    }
    if ($answer -eq 'Made' -and (Get-DFPieceStamp -Path $path -Link:($type -eq 'link')) -ne $Artifact['stamp']) { return 'Replaced' }
    $answer
}

function Format-DFPieceOrigin {
    <#
    .SYNOPSIS
        Why a file isn't DotForge's, as a sentence without a period.
    .PARAMETER Origin
        Get-DFPieceOrigin's answer.
    .PARAMETER Tool
        The tool.
    .PARAMETER Many
        It's about several files.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Origin, [Parameter(Mandatory)][string]$Tool, [switch]$Many)
    $it, $was, $them = if ($Many) { 'they', 'were', 'them' } else { 'it', 'was', 'it' }
    switch ($Origin) {
        'Found' { "$it $was there when DotForge set $Tool up" }
        'Replaced' { "$it $was moved or replaced after DotForge put $them there" }
        'Edited' { "$it $was changed after DotForge put $them there" }
        default { "it isn't noted who made $them" }
    }
}
