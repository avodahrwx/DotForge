#Requires -Version 7.2

function Update-DFToolStatusNote {
    <#
    .SYNOPSIS
        Adds to each tool's status what a load doesn't look up: its links, what DotForge made that is gone, folders that differ from the XDG default, desktop settings, and that you deleted it from your config.
    .DESCRIPTION
        Runs when Get-DFToolStatus does. Lines from an earlier call are
        replaced, so they always say what is true now. Changes nothing on the PC.
    .OUTPUTS
        None.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Changes only session state.')]
    [CmdletBinding()]
    param()
    if (-not $script:DFSessionStatus) { return }
    foreach ($status in $script:DFSessionStatus.Values) {
        $earlier = $status.PSObject.Properties['LateItems']?.Value
        foreach ($line in $earlier) { $null = $status.DetailItems.Remove($line) }
        $tool = $script:DFSessionToolDb[$status.Name]
        $lines = [string[]]@(if ($tool) { Get-DFToolStatusNote -Tool $tool -Status $status })
        foreach ($line in $lines) { Add-DFToolStatusDetail -Status $status -Text $line }
        $status | Add-Member -NotePropertyName LateItems -NotePropertyValue $lines -Force
    }
}

function Get-DFToolStatusNote {
    <#
    .SYNOPSIS
        The lines Update-DFToolStatusNote adds for one tool.
    .PARAMETER Tool
        The tool record.
    .PARAMETER Status
        Its status.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [Parameter(Mandatory)][pscustomobject]$Status)
    if ($Status.State -notin 'Active', 'Missing') { return }
    if ($Status.State -eq 'Active') {
        $entry = (Get-DFMachineRecordState).Tools?[$Tool.name]
        if ($Status.RequestedBy -eq 'record') {
            if ($entry -and $entry['requestedBy'] -eq 'dependency') { 'installed because another tool needs it' }
            else { 'deleted from Tools in your config, and still loaded; Sync-DFTool offers to remove it' }
        }
        $missing = @(if ($entry) { Get-DFMissingPiece -Tool $Tool -Entry $entry })
        foreach ($link in @(if ($entry) { (Get-DFEntryOwnership -Entry $entry)?.links })) {
            if (-not $link) { continue }
            $root = [IO.Path]::GetPathRoot([string]$link.target)
            if ($root -and -not (Test-Path -LiteralPath $root)) { "$($link.target) can't be reached right now" }
            elseif (-not (Test-Path -LiteralPath $link.target)) { "$($link.target) is gone, and $($Tool.name) was set up to use it; Install-DFTool $($Tool.name) -Redo sets it up in the XDG folder" }
            elseif ($link.path -in $missing.Key) { continue }
            elseif ($link.made) { "linked $($link.path) to your existing $($link.target)" }
            else { "uses your existing $($link.target)" }
        }
        if ($missing) { Get-DFToolPieceNote -Tool $Tool -Entry $entry -Piece $missing }
        foreach ($key in @(if ($entry -and $entry['locations']) { $entry['locations'].Keys })) {
            $location = $entry['locations'][$key]
            $template = if ($Tool.xdg.vars) { $Tool.xdg.vars.PSObject.Properties[$key]?.Value }
            if ($location['how'] -ne 'variable' -or -not $template) { continue }
            $default = ConvertTo-DFPath (Expand-DFXdgPath $template)
            if ($default -ne $location['path']) { "$key is $($location['path']), where it was set up; your XDG folders now give $default" }
        }
    }
    # Get-DFToolPieceNote said that an update changed them, and the same command settles the rest.
    if ($Status.State -eq 'Active' -and $missing -and (Get-DFUpdateDamage -Tool $Tool -Entry $entry -Piece $missing | Where-Object Problem -eq 'changed')) { return }
    Get-DFDesktopEnvNote -Tool $Tool -Skip (Get-DFDesktopEnvSkip -Tool $Tool -Linked (Get-DFToolLinkedVar -Name $Tool.name))
}
