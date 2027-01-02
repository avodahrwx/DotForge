#Requires -Version 7.2

# Initialize-DFTool's steps: which tools, whether each is really here, what adopting it takes, and how that is shown.

function Get-DFPipedToolName {
    <#
    .SYNOPSIS
        The name in something that was piped in, when it stands for a tool.
    .DESCRIPTION
        PowerShell would take the Name of anything, and a folder called bat
        isn't a wish to adopt bat. What stands for a tool: text, DotForge's own
        status and tool objects, and objects made on purpose (from a CSV or
        JSON file, or with [pscustomobject]). Selecting the name of a file, or
        saving it to a file and reading it back, doesn't make it one.
    .PARAMETER InputObject
        What was piped in.
    .OUTPUTS
        System.String: the name, empty for an empty line. $null when it isn't a tool.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][AllowEmptyString()][object]$InputObject)
    # An object that became text on its way isn't a name either.
    if ($InputObject -is [string]) { return $(if ($InputObject -notmatch '^\s*@\{') { $InputObject.Trim() }) }
    if ($InputObject -isnot [System.Management.Automation.PSCustomObject]) { return $null }
    # Also with a name that Select-Object gave it: PowerShell leaves out what it was made from.
    if ((Get-DFObjectTool -Text "$InputObject").Installation) { return $null }
    # All of them: Select-Object puts a name of its own before the others.
    foreach ($type in $InputObject.PSObject.TypeNames -replace '^((Selected|Deserialized|CSV:)\.?)+') {
        if ($type -match '^(System|Microsoft|DotForge)\.' -and $type -notin 'System.Object', 'System.Management.Automation.PSCustomObject' -and $type -notmatch '^DotForge\.ToolStatus(\.|$)') { return $null }
    }
    $name = $InputObject.PSObject.Properties['Name']?.Value
    if ($name -is [string] -and $name.Trim()) { return $name.Trim() }
    $null
}

function New-DFNotAToolError {
    <#
    .SYNOPSIS
        What a command says when something that isn't a tool was piped in. Nothing has been done yet: all tools are worked on together, when the last one is in.
    .PARAMETER InputObject
        What it got.
    .PARAMETER Command
        The command.
    .PARAMETER Verb
        What it does, as in "To adopt one tool".
    .PARAMETER Done
        The same as in "nothing was adopted".
    .OUTPUTS
        System.Management.Automation.ErrorRecord.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Builds an object.')]
    [CmdletBinding()]
    [OutputType([System.Management.Automation.ErrorRecord])]
    param([Parameter(Mandatory)][object]$InputObject, [Parameter(Mandatory)][string]$Command, [Parameter(Mandatory)][string]$Verb, [Parameter(Mandatory)][string]$Done)
    $about = Get-DFObjectTool -Text "$InputObject"
    $text = if ($about.Installation) { "$Command takes tools and got $($about.What).$(if ($about.Name) { " For the tool: $Command $($about.Name)" })" }
    else { "$Command takes names of tools, or what Get-DFToolStatus and Get-DFTool return, and got something else ($("$($InputObject.PSObject.TypeNames[0])" -replace '^(Selected|Deserialized)\.')). To $Verb one tool: $Command bat" }
    [System.Management.Automation.ErrorRecord]::new(
        [System.ArgumentException]::new("DotForge: nothing was $Done. $text"),
        'NotATool', 'InvalidArgument', $InputObject)
}

function New-DFAdoption {
    <#
    .SYNOPSIS
        Which tools are adopted, and what each takes. Asks what is still open about existing data; changes nothing.
    .PARAMETER Name
        Tools and +groups.
    .PARAMETER Requested
        The tools a new shell asks for, instead of names.
    .PARAMETER ToolDb
        Every tool record.
    .PARAMETER Answer
        See Get-DFSetupDecision.
    .PARAMETER Again
        The tools whose earlier setup was cut off.
    .PARAMETER CanAsk
        Someone answers the question before the changes, so a released tool you named can come back.
    .PARAMETER ToolsPath
        Tools folder, when not the module's.
    .OUTPUTS
        pscustomobject: Names (the tools asked for); Presence (name -> Get-DFToolPresence's result, those they need too); Managed (the tools that were managed before);
        Stayed (with -Requested: the tools left alone, because only their name makes DotForge go over to another installation); Moved (the ones that do that now); Released (the tools left alone because you released them);
        Run (New-DFInstallRun's result, with nothing to install); Mark (name -> config, adopted or dependency); Finder (New-DFManagerFinder's result); IsHere ({ param($record) } -> whether it's on this PC); Again.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Makes an object, changes nothing.')]
    [CmdletBinding()]
    param(
        [AllowEmptyCollection()][string[]]$Name = @(),
        [switch]$Requested,
        [Parameter(Mandatory)][hashtable]$ToolDb,
        [Parameter(Mandatory)][hashtable]$Answer,
        [AllowEmptyCollection()][string[]]$Again = @(),
        [switch]$CanAsk,
        [string]$ToolsPath
    )
    $pathArgs = if ($ToolsPath) { @{ ToolsPath = $ToolsPath } } else { @{} }
    $groups = Get-DFGroupDb
    $known = @($ToolDb.Keys)
    $along = @()
    if ($Requested) {
        $next = (Get-DFNextShell @pathArgs).Tools
        $names = @($next.Keys | Where-Object { $ToolDb.ContainsKey($_) })
        $along = @($names | Where-Object { -not @($next[$_] | Where-Object { $_ -notlike 'needed by *' }).Count })
        # One that only another tool needs is named in that tool's line.
        $names = @($names | Where-Object { $_ -notin $along -or -not (Test-DFStandingRelease -Name $_) })
        $asked = @($names | ForEach-Object { [pscustomobject]@{ Name = $_; RequestedBy = 'config' } })
    } else {
        $strange = @($Name | Where-Object { -not $_.StartsWith('+') -and -not $ToolDb.ContainsKey($_) } | Sort-Object -Unique)
        if ($strange) {
            $like = if ($strange.Count -eq 1) { Get-DFFieldSuggestion -Name $strange[0] -Known ([string[]]$known) }
            Write-Warning "DotForge doesn't know $($strange -join ', '). $(if ($like) { "Did you mean '$like'?" } else { 'Get-DFToolStatus -All lists the tools it knows.' })"
        }
        $asked = @(Resolve-DFRequestedTools -Tools @($Name | Where-Object { $_ -notin $strange }) -GroupDb $groups -KnownTools $known -Source 'Initialize-DFTool')
        $names = @($asked | ForEach-Object { $_.Name })
    }
    $released = @(Select-DFReleasedName -Request $asked -CanAsk:$CanAsk)

    $presence = Get-DFToolPresence -Name @(Get-DFToolWithNeed -Name $names -ToolDb $ToolDb) -ToolDb $ToolDb
    # The managers in whose folders they are join, with what those need.
    $finder = New-DFManagerFinder -ToolDb $ToolDb
    for ($more = @($presence.Keys); $more) {
        $managers = @($more | Where-Object { $presence[$_].Kind -eq 'Here' } | ForEach-Object { Get-DFFoundManager -Tool $ToolDb[$_] -Finder $finder } | Select-Object -Unique)
        $more = @(Get-DFToolWithNeed -Name $managers -ToolDb $ToolDb | Where-Object { -not $presence.ContainsKey($_) })
        if ($more) { $new = Get-DFToolPresence -Name $more -ToolDb $ToolDb; foreach ($tool in $new.Keys) { $presence[$tool] = $new[$tool] } }
    }
    $isHere = { param($Record) $Record -and $presence[$Record.name]?.Kind -eq 'Here' }
    $uncertain = @{}
    foreach ($tool in $presence.Keys) { if ($presence[$tool].Kind -in 'Unknown', 'Problem') { $uncertain[$tool] = "which may not be here: $($presence[$tool].Why)" } }
    $here = @($names | Where-Object { $presence[$_].Kind -eq 'Here' -and $_ -notin $released })
    $moved = @(Get-DFAdoptionWait | Where-Object { $_ -in $here })
    $stayed = @(if ($Requested) { $moved })
    if ($stayed) { $here = @($here | Where-Object { $_ -notin $stayed }); $moved = @() }
    $needed = @(Get-DFOpenRequirement -Name $here -ToolDb $ToolDb -IsAvailable $isHere -Setting $Answer['Setting'] -Uncertain $uncertain -Finder $finder -InstalledOnly @pathArgs)
    $records = @($here + $needed | ForEach-Object { $ToolDb[$_] })
    $ordered = @(Invoke-DFTopoSort -Tools $records -ExtraEdges (Get-DFRequireEdge -Tools $records) | ForEach-Object { $_.name })
    $run = New-DFInstallRun -Names $ordered -Needed @($needed + $along) -ToolDb $ToolDb -IsAvailable $isHere -Answer $Answer -Uncertain $uncertain -Finder $finder @pathArgs

    # What is wrong in Tools is for a load and the status to say. (With 3>$null, it would still be in a caller's -WarningVariable.)
    $selected = @(Resolve-DFRequestedTools -Tools @(if (${script:DFConfigProblem}?.Kind -ne 'NoFile') { Get-DFConfig Tools }) -GroupDb $groups -RecordGroup (Get-DFRecordGroup) -KnownTools $known 3>&1 | Where-Object { $_ -isnot [System.Management.Automation.WarningRecord] })
    $config = @($selected | Where-Object { -not (Test-DFRecordGroup $_.RequestedBy) } | ForEach-Object { $_.Name })
    $mark = @{}
    foreach ($tool in $ordered) { $mark[$tool] = if ($tool -in $config) { 'config' } elseif ($tool -in $needed -or $tool -in $along) { 'dependency' } else { 'adopted' } }
    [pscustomobject]@{ Names = [string[]]$names; Presence = $presence; Managed = [string[]]@(Get-DFSetUpTool); Stayed = [string[]]$stayed; Moved = [string[]]$moved; Released = [string[]]$released; Run = $run; Mark = $mark; Finder = $finder; IsHere = $isHere.GetNewClosure(); Again = [string[]]$Again }
}

function Get-DFToolPresence {
    <#
    .SYNOPSIS
        Whether tools are here and a new shell finds them, and what to do when that isn't certain.
    .DESCRIPTION
        Uses the status's answers, so no manager is loaded and a guess never
        counts as a yes.
    .PARAMETER Name
        The tools.
    .PARAMETER ToolDb
        Every tool record.
    .OUTPUTS
        System.Collections.Hashtable: name -> pscustomobject: Kind (Here, Missing, Unknown, or Problem when no new shell would find it); Why; Advice (what to do, or empty); Path; Stamp (the file's date and size).
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param([AllowEmptyCollection()][string[]]$Name = @(), [Parameter(Mandatory)][hashtable]$ToolDb)
    $found = @{}
    $managed = @(Get-DFSetUpTool)
    foreach ($answer in Get-DFToolInventory -Tool @($Name | ForEach-Object { $ToolDb[$_] }) -ToolDb $ToolDb) {
        $tool = $ToolDb[$answer.Name]
        $kind, $why, $advice = if ($answer.Installed -eq $false) { 'Missing', $answer.Why, (Get-DFNextCommand -For Missing -Name $tool.name) }
            # Whose program it is was settled when it was set up.
            elseif ($answer.Because -eq 'Shared' -and $tool.name -in $managed) { 'Here', '', '' }
            # Only its package manager's folder shows it, and a setup works with what a shell finds.
            elseif ($answer.Because -eq 'Hidden' -and $answer.By) { 'Unknown', $answer.Why, "Register-DFTool $($answer.By -join ', '), then try again" }
            elseif ($answer.Because -eq 'NewShell') { 'Unknown', $answer.Why, 'open a new shell, then try again' }
            elseif ($null -eq $answer.Installed -or $null -eq $answer.Available) {
                'Unknown', $answer.Why, $(switch ($answer.Because) {
                    'Shared' { "If it's $($tool.name): Install-DFTool $($tool.name)" }
                    'Manager' { "Register-DFTool $($answer.By -join ', '), then try again" }
                })
            }
            elseif ($answer.Available -or (Test-DFNextShellFind -Tool $tool -Answer $answer)) {
                # A build that can't use the folder it is given counts as not installed.
                $program = if ($tool.xdg?.folderCheck -and -not $tool.notBeside) { Get-DFProgramFolder -Tool $tool }
                if (${program}?.Status -eq 'Unusable') { 'Problem', (Get-DFProgramFolderProblem -Tool $tool -Found $program), '' } else { 'Here', '', '' }
            }
            elseif ($answer.Because -eq 'Quoted' -and ($quoted = Get-DFQuotedDecision -Tool $tool)) { 'Problem', $quoted.Reason, '' }
            else { 'Problem', "$($answer.Why), and a new shell can't either ($(Format-DFHomePath $answer.Path))", '' }
        $found[$tool.name] = [pscustomobject]@{ Kind = $kind; Why = "$why"; Advice = "$advice"; Path = $answer.Path; Stamp = $(if ($answer.Path) { Get-DFFileStamp -Path $answer.Path }) }
    }
    $found
}

function Test-DFNextShellFind {
    <#
    .SYNOPSIS
        Whether a new shell finds an installed program that this one doesn't, once the tool is set up.
    .PARAMETER Tool
        The tool record.
    .PARAMETER Answer
        Get-DFToolInventory's answer.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [Parameter(Mandatory)][pscustomobject]$Answer)
    switch ($Answer.Because) {
        # Its manager is noted in the record, and loads with it.
        'Manager' { return $true }
        # A setup notes which copy is the tool's own. A load looks past Windows' empty files.
        'Behind' { return [bool]($Tool.notBeside -or $Tool.xdg?.folderCheck) -or ($Tool.appAlias -and (Test-DFToolFound -Tool $Tool -Force)) }
        # In a folder that the tool's record names, which a setup notes, or that every load adds.
        'OffPath' { return [bool](Find-DFUnlistedProgramFolder -Tool $Tool) -or [IO.Path]::GetDirectoryName($Answer.Path) -eq (Get-DFXdgPath Bin) }
    }
    $false
}

function Get-DFAdoptionItem {
    <#
    .SYNOPSIS
        What happens to each tool, in the order it's shown.
    .PARAMETER Adoption
        New-DFAdoption's result.
    .OUTPUTS
        pscustomobject: Tool; Kind (Plain: adopted without configuration changes, Change: adopted with some, Finish: managed, with setup to complete, Done: managed and complete,
        Undecided, Download, Skip, Waiting, Stayed, Released, Problem, Missing, Unknown, or First: an earlier setup is put back before it's looked at); Text (why it's left alone, and what to do).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Adoption)
    $run = $Adoption.Run
    $item = { param($Tool, $Kind, $Text = '') [pscustomobject]@{ Tool = $Tool; Kind = $Kind; Text = $Text } }
    foreach ($decision in $run.Decision.Values) {
        $managed = $decision.Tool -in $Adoption.Managed
        if ($decision.Action -eq 'Problem' -and $decision.Tool -in $Adoption.Again) { & $item $decision.Tool 'First' "an earlier $(Get-DFUndoWord -Undo (Get-DFSetupEntry -Name $decision.Tool)['undo']) was cut off. It's put back, and then looked at again"; continue }
        switch ($decision.Action) {
            'Ready' { & $item $decision.Tool $(if ($managed) { 'Done' } else { 'Plain' }) }
            # Without a step, only a folder that shells don't know yet is work: the rest is DotForge's own notes.
            'Go' {
                $steps = $decision.Plan.Steps.Count
                if ($managed -and -not $steps -and $decision.Plan.Folder) { & $item $decision.Tool 'Finish' "its folder isn't on PATH. New shells that load it will find it" }
                else { & $item $decision.Tool $(if ($managed) { if ($steps) { 'Finish' } else { 'Done' } } elseif ($steps) { 'Change' } else { 'Plain' }) }
            }
            default { & $item $decision.Tool $_ $decision.Reason }
        }
    }
    foreach ($name in $run.Waiting.Keys) { & $item $name 'Waiting' $run.Waiting[$name].Text }
    foreach ($name in $Adoption.Stayed) { & $item $name 'Stayed' "until you adopt the one that's here by name: $(Get-DFNextCommand -For NotSetUp -Name $name)" }
    foreach ($name in $Adoption.Released) { & $item $name 'Released' (Get-DFReleasedSentence -Name $name -ToolDb $Adoption.Finder.ToolDb -IsAvailable $Adoption.IsHere) }
    foreach ($name in $Adoption.Names | Where-Object { $_ -notin $Adoption.Released }) {
        $presence = $Adoption.Presence[$name]
        if ($presence.Kind -eq 'Here') { continue }
        & $item $name $presence.Kind (@($presence.Why, $presence.Advice | Where-Object { $_ }) -join '. ')
    }
}

function Write-DFAdoptionPlan {
    <#
    .SYNOPSIS
        Shows what adopting the tools changes: a line for each, the counts, and what it never does.
    .PARAMETER Adoption
        New-DFAdoption's result.
    .OUTPUTS
        None.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'The plan is console text shown before a question.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Adoption)
    $run = $Adoption.Run
    $items = @(Get-DFAdoptionItem -Adoption $Adoption)
    # Kind -> the word in front of its text, and the start of that text which the word replaces.
    $label = @{ Download = 'needs'; Skip = 'skipped'; Waiting = 'waits'; Stayed = 'waits'; Problem = 'problem'; Missing = 'missing'; Unknown = 'unknown'; First = 'first'; Finish = 'path' }
    $uses = @($items | Where-Object { $_.Tool -in $Adoption.Moved -and $_.Kind -in 'Plain', 'Change' } | ForEach-Object { [pscustomobject]@{ Tool = $_.Tool; Label = 'uses'; Text = "$(Format-DFHomePath $Adoption.Presence[$_.Tool].Path) from now on"; Attention = $false } })
    Write-Host 'DotForge: adopt existing tools'
    Write-Host ''
    Write-DFToolSetupPlan -NeededBy $run.NeededBy `
        -Plan @($items | Where-Object { ($_.Kind -in 'Change', 'Finish', 'Undecided' -and ($_.Kind -ne 'Finish' -or -not $_.Text)) -or ($_.Kind -in 'Plain', 'Done' -and $run.Decision[$_.Tool].Plan.Newer) } | ForEach-Object { $run.Decision[$_.Tool].Plan }) `
        -Line @(@($items | Where-Object { $label.ContainsKey($_.Kind) -and ($_.Kind -ne 'Finish' -or $_.Text) } | ForEach-Object { [pscustomobject]@{ Tool = $_.Tool; Label = $label[$_.Kind]; Text = $_.Text -creplace '^(waits|its setup needs) ' -creplace '(Install-DFTool \S+) downloads it$', '$1'; Attention = $_.Kind -notin 'Skip', 'Finish' } }) + $uses) `
        -Plain @($items | Where-Object Kind -eq 'Plain' | ForEach-Object { $_.Tool } | Sort-Object) -Complete @($items | Where-Object Kind -eq 'Done' | ForEach-Object { $_.Tool } | Sort-Object)
    Write-DFRunRemark -Run $run -Plan @($items | Where-Object Kind -in 'Change', 'Finish' | ForEach-Object { $run.Decision[$_.Tool].Plan })
    Write-DFReleasedAgain -Name @(Get-DFReleasedAgain -Run $run)
    if ($items.Count -gt 1) { Write-Host ''; Write-DFAdoptionCount -Item $items -Run $run }
    if ($Adoption.Released) { Write-Host ''; foreach ($line in Get-DFReleasedSentence -Name $Adoption.Released -ToolDb $Adoption.Finder.ToolDb -IsAvailable $Adoption.IsHere) { Write-Host "  $line" } }
    Write-Host ''
    Write-Host 'No software will be installed, updated or removed.'
    Write-Host 'Your current shell will stay as it is.'
}

function Write-DFAdoptionCount {
    <#
    .SYNOPSIS
        How many tools are adopted, and which aren't.
    .PARAMETER Item
        Get-DFAdoptionItem's result.
    .PARAMETER Run
        New-DFInstallRun's result.
    .OUTPUTS
        None.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'Part of the plan, which is console text.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][object[]]$Item, [Parameter(Mandatory)][pscustomobject]$Run)
    $steps = @($Item | Where-Object Kind -eq 'Change' | ForEach-Object { $Run.Decision[$_.Tool].Plan.Steps })
    $onlyFiles = -not @($steps | Where-Object Action -notin 'Folder', 'Seed', 'Deploy').Count
    # Kind -> for one, for more, and whether the names follow.
    $texts = [ordered]@{
        Plain     = 'Adopt without configuration changes', 'Adopt without configuration changes', $false
        Change    = @($(if ($onlyFiles) { 'Adopt and create configuration files' } else { 'Adopt, with the configuration changes above' })) * 2 + $false
        Finish    = 'Already managed, with setup to complete', 'Already managed, with setup to complete', $false
        Done      = 'Already managed, with nothing to do', 'Already managed, with nothing to do', $false
        First     = 'Is put back first, and looked at again', 'Are put back first, and looked at again', $true
        Undecided = 'Needs your decision about existing data', 'Need your decision about existing data', $true
        Download  = 'Needs a download, and is skipped', 'Need a download, and are skipped', $true
        Skip      = 'Stays as it is, as you decided', 'Stay as they are, as you decided', $true
        Waiting   = 'Waits for a tool it needs', 'Wait for a tool they need', $true
        Stayed    = 'Waits until you adopt it by name', 'Wait until you adopt them by name', $true
        Problem   = "Can't be adopted", "Can't be adopted", $true
        Unknown   = 'Is uncertain', 'Are uncertain', $true
        Missing   = "Isn't installed", "Aren't installed", $true
    }
    $groups = @(foreach ($kind in $texts.Keys) {
        $names = @($Item | Where-Object Kind -eq $kind | ForEach-Object { $_.Tool } | Sort-Object)
        if ($names) { [pscustomobject]@{ Count = $names.Count; Text = "$($texts[$kind][[int]($names.Count -gt 1)])$(if ($texts[$kind][2]) { ": $($names -join ', ')" })" } }
    })
    $width = (@($groups | ForEach-Object { "$($_.Count)".Length }) | Measure-Object -Maximum).Maximum
    foreach ($group in $groups) { Write-Host "  $("$($group.Count)".PadLeft($width))  $($group.Text)" }
}

function Update-DFAdoption {
    <#
    .SYNOPSIS
        Looks at the programs again right before the work starts, and leaves alone what isn't as the plan found it.
    .DESCRIPTION
        Between the plan and your yes, an app can have updated or removed a
        program. Such a tool is left alone, with those that need it.
    .PARAMETER Adoption
        New-DFAdoption's result, changed in place.
    .PARAMETER ToolDb
        Every tool record.
    .PARAMETER Setting
        The ExistingData setting (Get-DFExistingDataSetting).
    .PARAMETER ToolsPath
        Tools folder, when not the module's.
    .OUTPUTS
        None.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Changes only the object it is given.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Adoption, [Parameter(Mandatory)][hashtable]$ToolDb, [hashtable]$Setting = @{}, [string]$ToolsPath)
    $run = $Adoption.Run
    $open = @($run.Decision.Values | Where-Object Action -in 'Go', 'Ready')
    $now = Get-DFToolPresence -Name @($open | ForEach-Object { $_.Tool }) -ToolDb $ToolDb
    foreach ($decision in $open) {
        $name = $decision.Tool
        $complete = $decision.Action -eq 'Ready' -and $name -in $Adoption.Managed
        $why = if ($now[$name].Kind -ne 'Here') { "its program isn't here any more" }
            elseif (-not $complete -and ($now[$name].Path -ne $Adoption.Presence[$name].Path -or $now[$name].Stamp -ne $Adoption.Presence[$name].Stamp)) { 'its program was changed after the plan was made: run the command again' }
        if ($why) { $decision.Action = 'Problem'; $decision.Reason = $why }
    }
    $isHere = { param($Record) $Record -and ($now[$Record.name] ?? $Adoption.Presence[$Record.name])?.Kind -eq 'Here' }
    $held = Get-DFHeldBackTool -Decision $run.Decision -Install $run.Install -Waiting $run.Waiting -ToolDb $ToolDb -IsAvailable $isHere -Setting $Setting -ToolsPath $ToolsPath
    foreach ($name in $held.Keys) { $run.Waiting[$name] = $held[$name]; $run.Decision.Remove($name) }
}

function Invoke-DFAdoptionRun {
    <#
    .SYNOPSIS
        Adopts the tools: sets up what the plan shows, and records them. Loads nothing.
    .DESCRIPTION
        A tool that is managed and complete isn't touched, and its entry in the
        record stays as it is. source and program are never written: they say
        that DotForge installed the program.
    .PARAMETER Adoption
        New-DFAdoption's result.
    .PARAMETER ToolDb
        Every tool record.
    .PARAMETER ToolsPath
        Tools folder, when not the module's.
    .OUTPUTS
        pscustomobject: Tool, Result (Adopted, SetUp, Ready, NeedsAction or NotSetUp), Detail.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param([Parameter(Mandatory)][pscustomobject]$Adoption, [Parameter(Mandatory)][hashtable]$ToolDb, [string]$ToolsPath)
    $pathArgs = if ($ToolsPath) { @{ ToolsPath = $ToolsPath } } else { @{} }
    $run = $Adoption.Run
    # The first tools on this PC get all of today's setup steps, as with Install-DFTool. That is noted first, so a run that is cut off has it too.
    $first = -not (Get-DFMachineRecordState).Tools.Count -and @($run.Decision.Values | Where-Object { $_.Action -in 'Go', 'Ready', 'Skip' }).Count
    # A managed tool without a reason has been here since before DotForge wrote them down: it stays like that.
    $known = @{}
    foreach ($name in $Adoption.Mark.Keys) { if ($name -notin $Adoption.Managed -or (Get-DFSetupEntry -Name $name)['requestedBy']) { $known[$name] = $Adoption.Mark[$name] } }
    Add-DFSetupRunNote -Run $run -Mark $known -Finder $Adoption.Finder
    # Only DotForge's own notes about it are open: nothing for a tool that works.
    foreach ($item in Get-DFAdoptionItem -Adoption $Adoption | Where-Object Kind -eq 'Done') { $run.Decision[$item.Tool].Action = 'Ready' }
    $plain = @($run.Decision.Values | Where-Object { $_.Action -eq 'Ready' -and $_.Tool -notin $Adoption.Managed } | ForEach-Object { $_.Tool })
    if ($plain -or $first) { $null = Save-DFReadyTool -Run $run -ToolDb $ToolDb -Mark $Adoption.Mark -Only $plain -Without @(Get-DFLateReadyTool -Run $run -ToolDb $ToolDb) -Everything:$first }
    $rows = @(Invoke-DFInstallRun -Run $run -ToolDb $ToolDb -IsAvailable { $true } -Mark $Adoption.Mark @pathArgs)

    $setUp = @(Get-DFSetUpTool)
    foreach ($row in $rows | Where-Object { $_.Result -in 'Ready', 'SetUp' -and $_.Tool -notin $setUp }) { $row.Result = 'NotSetUp'; $row.Detail = "it couldn't be recorded as adopted" }
    Save-DFFoundManager -Name @($rows | Where-Object { $_.Result -eq 'SetUp' -or ($_.Result -eq 'Ready' -and $_.Tool -notin $Adoption.Managed) } | ForEach-Object { $_.Tool }) -Finder $Adoption.Finder
    # Also one whose setup failed: a later try has to know who asked for it.
    $marks = @{}
    foreach ($row in $rows) { if ($known.ContainsKey($row.Tool) -and (Get-DFSetupEntry -Name $row.Tool).Count) { $marks[$row.Tool] = $known[$row.Tool] } }
    try { Set-DFToolRequestedBy -Mark $marks }
    catch { Write-Warning "DotForge: couldn't record that you asked for these tools ($($_.Exception.Message))." }
    Set-DFSetupCheckResult -Result $rows -ToolDb $ToolDb
    foreach ($row in $rows | Where-Object { $_.Result -in 'Ready', 'SetUp' -and $_.Tool -notin $Adoption.Managed }) { $row.Result = 'Adopted'; $row.Detail = 'adopted' }
    $rows
}

function Get-DFAdoptionQuestion {
    <#
    .SYNOPSIS
        The one question before anything changes.
    .PARAMETER Item
        Get-DFAdoptionItem's result.
    .PARAMETER Released
        Get-DFReleasedAgain's result.
    .OUTPUTS
        System.String, or nothing when there is nothing to change.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([AllowEmptyCollection()][object[]]$Item = @(), [AllowEmptyCollection()][string[]]$Released = @())
    $adopt = @($Item | Where-Object Kind -in 'Plain', 'Change' | ForEach-Object { $_.Tool })
    $finish = @($Item | Where-Object Kind -eq 'Finish' | ForEach-Object { $_.Tool })
    $again = @($adopt | Where-Object { $_ -in $Released })
    $what = { param($Name) if ($Name.Count -eq 1) { $Name[0] } else { "$($Name.Count) tools" } }
    $parts = @(if ($adopt) { "adopt $(& $what $adopt)$(Format-DFReleasedCount -Released $again.Count -All $adopt.Count)" }; if ($finish) { "complete the setup of $(& $what $finish)" }) -join ', and '
    if ($parts) { "$($parts.Substring(0, 1).ToUpperInvariant())$($parts.Substring(1))$(if ($again -and -not $finish) { ',' }) as planned above?" }
}

function Get-DFAdoptionRest {
    <#
    .SYNOPSIS
        Result rows for the tools that are left alone.
    .PARAMETER Adoption
        New-DFAdoption's result.
    .OUTPUTS
        pscustomobject: Tool, Result (Undecided, Skipped, NotSetUp, NeedsAdoption, Released, NeedsDownload, Missing or Unknown), Detail.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Adoption)
    $result = @{ Undecided = 'Undecided'; Download = 'NeedsDownload'; Skip = 'Skipped'; Waiting = 'Skipped'; Stayed = 'NeedsAdoption'; Released = 'Released'; Problem = 'NotSetUp'; First = 'NotSetUp'; Missing = 'Missing'; Unknown = 'Unknown' }
    foreach ($item in Get-DFAdoptionItem -Adoption $Adoption) { if ($result.ContainsKey($item.Kind)) { [pscustomobject]@{ Tool = $item.Tool; Result = $result[$item.Kind]; Detail = $item.Text } } }
}
