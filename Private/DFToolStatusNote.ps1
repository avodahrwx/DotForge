#Requires -Version 7.2

function Add-DFToolStatusNote {
    <#
    .SYNOPSIS
        Adds to each tool's status what a load doesn't look up: its links, what DotForge made that is gone, folders that differ from the XDG default, and desktop settings.
    .DESCRIPTION
        Runs when Get-DFToolStatus does. Changes nothing on the PC.
    .PARAMETER Status
        The statuses: copies, as Get-DFToolStatus returns them.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param([AllowEmptyCollection()][object[]]$Status = @())
    foreach ($item in $Status) {
        $tool = $script:DFSessionToolDb[$item.Name]
        if ($tool) { foreach ($line in Get-DFToolStatusNote -Tool $tool -Status $item) { Add-DFToolStatusDetail -Status $item -Text $line } }
    }
}

function Get-DFToolStatusNote {
    <#
    .SYNOPSIS
        The lines Add-DFToolStatusNote adds for one tool.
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
        $missing = @(if ($entry) { Get-DFMissingPiece -Tool $Tool -Entry $entry })
        foreach ($link in @(if ($entry) { (Get-DFEntryOwnership -Entry $entry)?.links })) {
            if (-not $link) { continue }
            $root = [IO.Path]::GetPathRoot([string]$link.target)
            if ($root -and -not (Test-Path -LiteralPath $root)) { "$($link.target) can't be reached right now" }
            elseif (-not (Test-Path -LiteralPath $link.target)) { "$($link.target) is gone, and $($Tool.name) was set up to use it; Install-DFTool $($Tool.name) -Redo sets it up in the XDG folder" }
            elseif ($link.path -in $missing.Key) { continue }
            elseif ($link.made) { "linked $($link.path) to your existing $($link.target)" }
            elseif (-not (Test-Path -LiteralPath $link.path) -and ((Test-DFLooksOnlyInXdg -Tool $Tool -Key $link.key) -or (Get-DFHidingVariable -Tool $Tool -Path $link.path | Where-Object { $entry['locations'] -and $entry['locations'][$_.Name] -and $entry['locations'][$_.Name]['how'] -eq 'variable' }))) { "doesn't see your existing $($link.target): a link to it needs Developer Mode" }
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
