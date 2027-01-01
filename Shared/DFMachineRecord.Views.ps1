#Requires -Version 7.2

# How the ownership, setup and desktop code see the machine record (DFMachineRecord.ps1): each
# converts its own objects to and from an entry's fields and typed artifacts, and nothing else does.

function Set-DFEntryOwnership {
    <#
    .SYNOPSIS
        Writes an ownership object (since, how, links) into a machine record entry; $null removes it.
    .PARAMETER Entry
        The tool's entry.
    .PARAMETER Ownership
        The ownership object, or $null.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Entry, [AllowNull()][pscustomobject]$Ownership)
    if (-not $Ownership) {
        foreach ($field in 'choice', 'chosenBy', 'chosenAt', 'state', 'problem') { $Entry.Remove($field) }
        Set-DFMachineRecordArtifact -Entry $Entry -Group Link
        return
    }
    # A tool you told DotForge to skip, now handled after all.
    if ($Entry['state'] -eq 'skipped') { $Entry.Remove('state') }
    # Older versions also wrote how 'move' and 'adopt': both ended in the XDG folders, like 'clean'.
    $Entry['choice'] = if ($Ownership.PSObject.Properties['how']?.Value -eq 'linked') { 'Follow' } else { 'Fresh' }
    if (-not $Entry['chosenBy']) { $Entry['chosenBy'] = 'default' }
    $Entry['chosenAt'] = $Ownership.PSObject.Properties['since']?.Value
    $links = foreach ($link in @($Ownership.PSObject.Properties['links']?.Value)) {
        if (-not $link) { continue }
        $artifact = [ordered]@{ type = 'link'; key = $link.key; path = $link.path; target = $link.target; made = [bool]$link.made }
        # When DotForge made it, which tells its link from one you put there later (Get-DFPieceOrigin).
        $stamp = $link.PSObject.Properties['stamp']?.Value
        if ($stamp) { $artifact['stamp'] = $stamp }
        $artifact
    }
    Set-DFMachineRecordArtifact -Entry $Entry -Group Link -Artifact @($links)
}

function Get-DFEntryOwnership {
    <#
    .SYNOPSIS
        An entry's ownership object: since, how (clean or linked) and, when linked, links. Nothing when it has no choice, or the choice was to skip the tool.
    .PARAMETER Entry
        The tool's entry.
    .OUTPUTS
        pscustomobject, or nothing.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Entry)
    if (-not $Entry['choice'] -or $Entry['choice'] -eq 'Skip') { return }
    if ($Entry['choice'] -ne 'Follow') { return [pscustomobject]@{ since = $Entry['chosenAt']; how = 'clean' } }
    $links = @(foreach ($artifact in @($Entry['artifacts'])) {
        if ($artifact -and $artifact['type'] -eq 'link') {
            [pscustomobject]@{ key = $artifact['key']; path = $artifact['path']; target = $artifact['target']; made = $artifact['made']; stamp = $artifact['stamp'] }
        }
    })
    [pscustomobject]@{ since = $Entry['chosenAt']; how = 'linked'; links = $links }
}

function ConvertTo-DFSetupArtifact {
    <#
    .SYNOPSIS
        Turns a setup action into a typed artifact: seed, gitInclude, or setupAction for one DotForge doesn't know.
    .PARAMETER Action
        An action as Complete-DFToolSetup takes it (hashtable or object).
    .OUTPUTS
        System.Collections.Specialized.OrderedDictionary.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Action)
    $fields = [ordered]@{}
    if ($Action -is [System.Collections.IDictionary]) { foreach ($key in $Action.Keys) { $fields["$key"] = $Action[$key] } }
    elseif ($Action -is [System.Management.Automation.PSCustomObject]) { foreach ($property in $Action.PSObject.Properties) { $fields[$property.Name] = $property.Value } }
    $type = switch ($fields['type']) { 'seedConfig' { 'seed' } 'gitConfigInclude' { 'gitInclude' } }
    if (-not $type) { return [ordered]@{ type = 'setupAction'; action = $Action } }
    $fields['type'] = $type
    $fields
}

function ConvertFrom-DFSetupArtifact {
    <#
    .SYNOPSIS
        Turns a setup artifact back into the action it was made from.
    .PARAMETER Artifact
        A seed, gitInclude or setupAction artifact.
    .OUTPUTS
        pscustomobject; for a setupAction artifact whose action wasn't an object, that value.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Artifact)
    if ($Artifact['type'] -eq 'setupAction') {
        if ($Artifact['action'] -is [System.Collections.IDictionary]) { return [pscustomobject]$Artifact['action'] }
        return $Artifact['action']
    }
    $fields = [ordered]@{}
    foreach ($key in $Artifact.Keys) { $fields[$key] = $Artifact[$key] }
    $fields['type'] = if ($Artifact['type'] -eq 'seed') { 'seedConfig' } else { 'gitConfigInclude' }
    [pscustomobject]$fields
}

function Set-DFEntrySetup {
    <#
    .SYNOPSIS
        Writes a setup object (ranAt, actions, notes) into a machine record entry; $null removes it.
    .DESCRIPTION
        An action says whether its script made the thing (made, or created for a
        default config file). One that finds it there keeps what was noted
        before: a second run finds what the first one made, and never completes
        an older note that doesn't say.
    .PARAMETER Entry
        The tool's entry.
    .PARAMETER Setup
        The setup object, or $null.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Entry, [AllowNull()][pscustomobject]$Setup)
    if (-not $Setup) {
        foreach ($field in 'setupAt', 'notes') { $Entry.Remove($field) }
        Set-DFMachineRecordArtifact -Entry $Entry -Group Setup
        return
    }
    # The field's presence says setup ran, so it is never empty.
    $Entry['setupAt'] = $Setup.PSObject.Properties['ranAt']?.Value ?? 'unknown'
    $Entry['notes'] = @(@($Setup.PSObject.Properties['notes']?.Value) | Where-Object { $_ })
    $actions = @(@($Setup.PSObject.Properties['actions']?.Value) | Where-Object { $null -ne $_ })
    $earlier = @($Entry['artifacts'] | Where-Object { $_ -and $_['type'] -in 'seed', 'gitInclude' })
    $artifacts = @(foreach ($action in $actions) {
        $artifact = ConvertTo-DFSetupArtifact -Action $action
        $field = switch ($artifact['type']) { 'seed' { 'created' } 'gitInclude' { 'made' } }
        $noted = if ($field -and -not $artifact[$field]) { $earlier | Where-Object { $_['type'] -eq $artifact['type'] -and $_['path'] -eq $artifact['path'] } | Select-Object -First 1 }
        if ($noted) { if ($null -eq $noted[$field]) { $artifact.Remove($field) } else { $artifact[$field] = $noted[$field] } }
        $artifact
    })
    Set-DFMachineRecordArtifact -Entry $Entry -Group Setup -Artifact $artifacts
}

function Get-DFEntrySetup {
    <#
    .SYNOPSIS
        An entry's setup object: ranAt, actions and notes. Nothing when setup hasn't run.
    .PARAMETER Entry
        The tool's entry.
    .OUTPUTS
        pscustomobject, or nothing.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Entry)
    if (-not $Entry['setupAt']) { return }
    $actions = @(foreach ($artifact in @($Entry['artifacts'])) {
        if ($artifact -and (Get-DFArtifactGroup -Type $artifact['type']) -eq 'Setup') { ConvertFrom-DFSetupArtifact -Artifact $artifact }
    })
    [pscustomobject]@{ ranAt = $Entry['setupAt']; actions = $actions; notes = @($Entry['notes'] | Where-Object { $_ }) }
}

function Set-DFRecordDesktop {
    <#
    .SYNOPSIS
        Replaces every desktop artifact in the machine record with what a desktop state holds.
    .PARAMETER Tools
        The table Update-DFMachineRecord passes to its scriptblock.
    .PARAMETER State
        Vars (variable -> { tool, value, since }) and Path (folder -> { tool, since }).
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][AllowEmptyCollection()][hashtable]$Tools, [Parameter(Mandatory)][pscustomobject]$State)
    $byTool = @{}
    foreach ($name in @($State.Vars.Keys | Sort-Object)) {
        $item = $State.Vars[$name]
        $byTool["$($item.tool)"] = @($byTool["$($item.tool)"]) + [ordered]@{ type = 'desktopVariable'; name = $name; value = $item.value; since = $item.since }
    }
    foreach ($folder in @($State.Path.Keys | Sort-Object)) {
        $item = $State.Path[$folder]
        $byTool["$($item.tool)"] = @($byTool["$($item.tool)"]) + [ordered]@{ type = 'desktopPath'; entry = $folder; since = $item.since }
    }
    foreach ($name in @(@($Tools.Keys) + @($byTool.Keys) | Select-Object -Unique)) {
        Set-DFMachineRecordArtifact -Entry (Get-DFMachineRecordEntry -Tools $Tools -Name $name) -Group Desktop -Artifact @($byTool[$name] | Where-Object { $_ })
    }
}

function Get-DFRecordDesktop {
    <#
    .SYNOPSIS
        The desktop state the machine record holds: Vars and Path, keyed by variable and folder.
    .PARAMETER Tools
        Tool name -> entry.
    .OUTPUTS
        pscustomobject: Vars (variable -> { tool, value, since }) and Path (folder -> { tool, since }).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][AllowEmptyCollection()][hashtable]$Tools)
    $state = [pscustomobject]@{ Vars = @{}; Path = @{} }
    foreach ($name in $Tools.Keys) {
        foreach ($artifact in @($Tools[$name]['artifacts'])) {
            if (-not $artifact) { continue }
            if ($artifact['type'] -eq 'desktopVariable') { $state.Vars[$artifact['name']] = [pscustomobject]@{ tool = $name; value = $artifact['value']; since = $artifact['since'] } }
            elseif ($artifact['type'] -eq 'desktopPath') { $state.Path[$artifact['entry']] = [pscustomobject]@{ tool = $name; since = $artifact['since'] } }
        }
    }
    $state
}
