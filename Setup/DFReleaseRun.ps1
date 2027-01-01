#Requires -Version 7.2

# Releasing for real. For each tool: undo what the plan says, one change at a time, and note that you released it. How to put a change back is noted before it's
# made (DFSetupUndo.ps1, DFReleaseUndo.ps1), so a step that fails, or a closed window, leaves the tool managed and as it was.
# See docs/superpowers/specs/2027-01-01-release-tools-design.md (R4, R6, R10, R14).

function Invoke-DFReleaseRun {
    <#
    .SYNOPSIS
        Releases the tools of a plan, each after those that need it. One that fails stays managed, and so does what it needs.
    .PARAMETER Release
        New-DFRelease's result.
    .PARAMETER ToolsPath
        Tools folder, when not the module's.
    .OUTPUTS
        pscustomobject per tool: Tool; Result (Released, Needed or Failed); Detail (why not); Changes (what was undone and what stayed); Back (Invoke-DFSetupUndo's report, when something had to be put back).
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param([Parameter(Mandatory)][pscustomobject]$Release, [string]$ToolsPath)
    $pathArgs = if ($ToolsPath) { @{ ToolsPath = $ToolsPath } } else { @{} }
    $shown = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($change in $Release.Items | ForEach-Object { $_.Changes } | Where-Object { $_ -and $_.Do -eq 'Undo' }) { $null = $shown.Add("$($change.Kind)|$($change.Key)") }
    $managed = [System.Collections.Generic.List[string]]::new([string[]](@($Release.Staying) + @($Release.Order)))
    $staying = [System.Collections.Generic.List[string]]::new([string[]]@($Release.Staying))
    $results = @(foreach ($name in $Release.Order) {
        $item = $Release.Items | Where-Object Tool -eq $name | Select-Object -First 1
        $by = @(Get-DFNeededBy -Name $name -Among $staying -Lookup $Release.Lookup)
        $result = if ($by) {
            [pscustomobject]@{ Tool = $name; Result = 'Needed'; Detail = "stays managed too, because $(Join-DFNameList -Name $by) $(if ($by.Count -eq 1) { 'needs it and wasn''t' } else { 'need it and weren''t' }) released"; Changes = $item.Changes; Back = $null }
        } else { Invoke-DFToolRelease -Item $item -ToolDb $Release.ToolDb -Managed @($managed | Where-Object { $_ -ne $name }) -Later @($Release.Order | Select-Object -Skip ([Array]::IndexOf($Release.Order, $name) + 1)) -Shown $shown @pathArgs }
        if ($result.Result -eq 'Released') { $null = $managed.Remove($name) } else { $staying.Add($name) }
        $result
    })
    # Programs that are open learn of it once, for all tools.
    if (@($results | Where-Object Result -eq 'Released' | ForEach-Object { $_.Changes } | Where-Object { $_.Do -eq 'Undo' -and $_.Kind -like 'desktop*' })) { Send-DFEnvironmentChange }
    $results
}

function Invoke-DFToolRelease {
    <#
    .SYNOPSIS
        Releases one tool: completely or not at all.
    .PARAMETER Item
        New-DFReleaseItem's result.
    .PARAMETER ToolDb
        Every tool record.
    .PARAMETER Managed
        The other tools that are managed at this moment.
    .PARAMETER Later
        Those of them whose turn is still to come.
    .PARAMETER Shown
        "<kind>|<key>" of everything the plan said would be undone.
    .PARAMETER ToolsPath
        Tools folder, when not the module's.
    .OUTPUTS
        See Invoke-DFReleaseRun.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][pscustomobject]$Item, [Parameter(Mandatory)][hashtable]$ToolDb, [AllowEmptyCollection()][string[]]$Managed = @(), [AllowEmptyCollection()][string[]]$Later = @(),
        [Parameter(Mandatory)][AllowEmptyCollection()][System.Collections.Generic.HashSet[string]]$Shown, [string]$ToolsPath
    )
    $pathArgs = if ($ToolsPath) { @{ ToolsPath = $ToolsPath } } else { @{} }
    $tool = $ToolDb[$Item.Tool]
    $result = [pscustomobject]@{ Tool = $Item.Tool; Result = 'Released'; Detail = ''; Changes = $Item.Changes; Back = $null }
    $step = ''
    try {
        # Also what a tool handed on that was released before this one: its own plan didn't have that.
        $undo = @($Item.Changes | Where-Object Do -eq 'Undo') + @((Get-DFSetupEntry -Name $Item.Tool)['artifacts'] | Where-Object { $_ -and $Shown.Contains("$($_['type'])|$(Get-DFArtifactKey -Artifact $_)") })
        if ($undo) {
            Start-DFReleaseUndo -Name $Item.Tool
            # Looked at again, now that no other shell works on it: what you changed since the plan stays, and so does what a tool needs that is still managed.
            $need = Get-DFStayingNeed -Name $Managed -ToolDb $ToolDb @pathArgs
            $result.Changes = @(Get-DFReleaseChange -Tool $tool -Entry (Get-DFSetupEntry -Name $Item.Tool)['undo']['before'] -Need $need @pathArgs)
            foreach ($change in $result.Changes | Where-Object { $_.Do -eq 'Undo' -and -not $Shown.Contains("$($_.Kind)|$($_.Key)") }) {
                $change.Do = 'Stay'; $change.Why = 'NotShown'; $change.Reason = Format-DFStayReason -Why NotShown
            }
            foreach ($change in $result.Changes | Where-Object Do -eq 'Undo') {
                $step = "couldn't undo $(Get-DFChangeName -Change $change): "
                Invoke-DFReleaseChange -Tool $tool -Change $change
            }
        }
        # What goes with a tool that is released after this one is that one's to tell about.
        foreach ($change in $result.Changes | Where-Object { $_.Do -eq 'Stay' -and $_.To -and $_.To -in $Later }) { $change.Say = $false }
        $step = "couldn't note that it's released: "
        Complete-DFRelease -Item $Item -Change $result.Changes -Managed $Managed
    } catch {
        $result.Result = 'Failed'
        $result.Detail = "$step$($_.Exception.Message)"
        # Only what this run began: another shell's list is that shell's.
        if ((Get-DFSetupEntry -Name $Item.Tool)['undo']?['run'] -eq (Get-DFSetupRun).Id) { $result.Back = Invoke-DFSetupUndo -Tool $Item.Tool -Step 'release it' -Reason $result.Detail -ToolDb $ToolDb @pathArgs }
    }
    $result
}

function Start-DFReleaseUndo {
    <#
    .SYNOPSIS
        Begins the undo list of a release. From here on a new shell leaves the tool alone, until it's released or put back.
    .PARAMETER Name
        The tool.
    .OUTPUTS
        None. Throws when it isn't managed anymore, another shell is working on it, or the machine record can't be changed.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Reset-DFTool stops before this with -WhatIf.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Name', Justification = 'Used in the block that edits the record.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Name)
    Update-DFMachineRecord {
        param([hashtable]$Tools)
        $entry = $Tools[$Name]
        Assert-DFReleasable -Name $Name -Entry $entry
        $entry['undo'] = New-DFSetupUndoList -Entry $entry
        $entry['undo']['release'] = $true
        $entry['state'] = 'not-set-up'
        $entry['problem'] = [ordered]@{ step = ''; reason = 'releasing it was cut off' }
    }
}

function Assert-DFReleasable {
    <#
    .SYNOPSIS
        Refuses to release a tool that something else changed since the plan.
    .PARAMETER Name
        The tool.
    .PARAMETER Entry
        Its entry, inside Update-DFMachineRecord.
    .OUTPUTS
        None. Throws.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Name, [AllowNull()][System.Collections.IDictionary]$Entry)
    $undo = if ($Entry) { $Entry['undo'] }
    if ($undo -and $undo['run'] -eq (Get-DFSetupRun).Id) { return }
    if ($undo) { throw "$(Get-DFSetupUndoProblem -Entry $Entry)" }
    if (-not $Entry -or -not (Test-DFManagedEntry -Entry $Entry)) { throw "another window changed it meanwhile. Get-DFToolStatus $Name shows what it is now" }
}

function Complete-DFRelease {
    <#
    .SYNOPSIS
        Notes that a tool is released, in the same moment in which it stops being managed. What another tool needs is that tool's from now on.
    .PARAMETER Item
        New-DFReleaseItem's result.
    .PARAMETER Change
        What was undone and what stayed.
    .PARAMETER Managed
        The other tools that are managed at this moment.
    .OUTPUTS
        None. Throws when the machine record can't be changed.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Item, [AllowEmptyCollection()][object[]]$Change = @(), [AllowEmptyCollection()][string[]]$Managed = @())
    $stayed = @(foreach ($stay in Get-DFReleaseStay -Change $Change) { [ordered]@{ what = $stay.What; why = $stay.Reason } })
    # Under another name: in the block, $Change would be Update-DFMachineRecord's own.
    $needs = @{
        Line = @($Item.Access | Where-Object Line | ForEach-Object { $_.Line } | Select-Object -Unique)
        Account = @($Item.Access | Where-Object Account | ForEach-Object { $_.Account } | Select-Object -Unique)
        Note = @($Item.Access | Where-Object { $_ } | ForEach-Object { Get-DFAccessNote -Item $_ } | Select-Object -Unique)
    }
    $shared = @($Change | Where-Object { $_.Do -eq 'Stay' -and $_.Artifact -and $_.To -and $_.To -in $Managed })
    Update-DFMachineRecord {
        param([hashtable]$Tools)
        $entry = $Tools[$Item.Tool]
        Assert-DFReleasable -Name $Item.Tool -Entry $entry
        foreach ($one in $shared | Where-Object { $Tools[$_.To] }) { Move-DFArtifactNote -Artifact $one.Artifact -Entry $Tools[$one.To] }
        Set-DFEntryReleased -Entry $entry -Stayed $stayed -File $Item.Files @needs
    }
    Remove-DFSetupBackup -Tool $Item.Tool
}

function Move-DFArtifactNote {
    <#
    .SYNOPSIS
        Hands the note of a shared file, link, variable or git setting on to another tool that needs it. Who made it stays as noted.
    .PARAMETER Artifact
        The released tool's note.
    .PARAMETER Entry
        The other tool's entry, inside Update-DFMachineRecord.
    .OUTPUTS
        None.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Edits the table it is given.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Artifact, [Parameter(Mandatory)][System.Collections.IDictionary]$Entry)
    $key = Get-DFArtifactKey -Artifact $Artifact
    $same = { param($Note) $Note['type'] -eq $Artifact['type'] -and (Get-DFArtifactKey -Artifact $Note) -eq $key }
    $notes = @($Entry['artifacts'] | Where-Object { $_ })
    $own = $notes | Where-Object { & $same $_ } | Select-Object -First 1
    # It was there already when the other tool was set up, and this note knows from whom.
    if ($own -and $own['made']) { return }
    $Entry['artifacts'] = @($notes | Where-Object { -not (& $same $_) }) + $Artifact
}

function Get-DFChangeName {
    <#
    .SYNOPSIS
        A change in words, short enough for a message: a git setting without its value.
    .PARAMETER Change
        New-DFReleaseChange's result.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Change)
    switch ($Change.Kind) {
        'gitConfig' { "git's $($Change.Key)" }
        'link' { "the link $(Format-DFHomePath $Change.Key)" }
        'commands' { "the commands of $($Change.Key)" }
        default { $Change.What }
    }
}

function Invoke-DFReleaseChange {
    <#
    .SYNOPSIS
        Undoes one change that DotForge made for a tool. Notes first how to put it back.
    .PARAMETER Tool
        The tool record.
    .PARAMETER Change
        New-DFReleaseChange's result.
    .OUTPUTS
        None. Throws when it can't be undone.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [Parameter(Mandatory)][pscustomobject]$Change)
    $step = New-DFReleaseUndoStep -Name $Tool.name -Change $Change
    Add-DFSetupUndoStep -Name $Tool.name -Step $step
    Invoke-DFSetupRetry {
        switch ($Change.Kind) {
            { $_ -in 'gitConfig', 'gitInclude' } {
                if ($step.Contains('write')) { Edit-DFGitFile -File $step['path'] -Name $step['name'] -Value $step['write'] } else { Edit-DFGitFile -File $step['path'] -Name $step['name'] -Remove $step['was'] }
            }
            'deployed' { [IO.File]::Delete($Change.Key) }
            'link' { Remove-DFToolLink -Path $Change.Key }
            'desktopVariable' { Remove-DFDesktopEnvValue -Name $Change.Key }
            'desktopPath' { Set-DFUserPathValue -Value (Remove-DFDesktopPathSegment -Value (Get-DFUserPathValue) -Index $step['index']) }
            'commands' { Set-DFCommandSwitch -Tool $Tool -On $Change.On -Off $Change.Off }
            default { throw "DotForge doesn't know how to undo this" }
        }
    }
    if ($step['kind'] -eq 'gitEdit') { Set-DFSetupUndoHash -Name $Tool.name }
}
