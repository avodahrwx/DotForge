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
    if ($InputObject -is [string]) { return $InputObject.Trim() }
    if ($InputObject -isnot [System.Management.Automation.PSCustomObject]) { return $null }
    # All of them: Select-Object puts a name of its own before the others.
    foreach ($type in $InputObject.PSObject.TypeNames -replace '^((Selected|Deserialized|CSV:)\.?)+') {
        if ($type -match '^(System|Microsoft|DotForge)\.' -and $type -notin 'System.Object', 'System.Management.Automation.PSCustomObject' -and $type -notmatch '^DotForge\.ToolStatus(\.|$)') { return $null }
    }
    $name = $InputObject.PSObject.Properties['Name']?.Value
    if ($name -is [string] -and $name.Trim()) { return $name.Trim() }
    $null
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
    .PARAMETER ToolsPath
        Tools folder, when not the module's.
    .OUTPUTS
        pscustomobject: Names (the tools asked for); Presence (name -> Get-DFToolPresence's result, those they need too); Managed (the tools that were managed before);
        Run (New-DFInstallRun's result, with nothing to install); Mark (name -> config, adopted or dependency); Again.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Makes an object, changes nothing.')]
    [CmdletBinding()]
    param(
        [AllowEmptyCollection()][string[]]$Name = @(),
        [switch]$Requested,
        [Parameter(Mandatory)][hashtable]$ToolDb,
        [Parameter(Mandatory)][hashtable]$Answer,
        [AllowEmptyCollection()][string[]]$Again = @(),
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
    } else {
        $strange = @($Name | Where-Object { -not $_.StartsWith('+') -and -not $ToolDb.ContainsKey($_) } | Sort-Object -Unique)
        if ($strange) {
            $like = if ($strange.Count -eq 1) { Get-DFFieldSuggestion -Name $strange[0] -Known ([string[]]$known) }
            Write-Warning "DotForge doesn't know $($strange -join ', '). $(if ($like) { "Did you mean '$like'?" } else { 'Get-DFToolStatus -All lists the tools it knows.' })"
        }
        $names = @(Resolve-DFRequestedTools -Tools @($Name | Where-Object { $_ -notin $strange }) -GroupDb $groups -KnownTools $known -Source 'Initialize-DFTool' | ForEach-Object { $_.Name })
    }

    $presence = Get-DFToolPresence -Name @(Get-DFToolWithNeed -Name $names -ToolDb $ToolDb) -ToolDb $ToolDb
    $isHere = { param($Record) $Record -and $presence[$Record.name]?.Kind -eq 'Here' }
    $uncertain = @{}
    foreach ($tool in $presence.Keys) { if ($presence[$tool].Kind -in 'Unknown', 'Problem') { $uncertain[$tool] = "which may not be here: $($presence[$tool].Why)" } }
    $here = @($names | Where-Object { $presence[$_].Kind -eq 'Here' })
    $needed = @(Get-DFOpenRequirement -Name $here -ToolDb $ToolDb -IsAvailable $isHere -Setting $Answer['Setting'] -Uncertain $uncertain -InstalledOnly @pathArgs)
    $records = @($here + $needed | ForEach-Object { $ToolDb[$_] })
    $ordered = @(Invoke-DFTopoSort -Tools $records -ExtraEdges (Get-DFRequireEdge -Tools $records) | ForEach-Object { $_.name })
    $run = New-DFInstallRun -Names $ordered -Needed @($needed + $along) -ToolDb $ToolDb -IsAvailable $isHere -Answer $Answer -Uncertain $uncertain @pathArgs

    # What is wrong in Tools is for a load and the status to say. (With 3>$null, it would still be in a caller's -WarningVariable.)
    $selected = @(Resolve-DFRequestedTools -Tools @(if (${script:DFConfigProblem}?.Kind -ne 'NoFile') { Get-DFConfig Tools }) -GroupDb $groups -RecordGroup (Get-DFRecordGroup) -KnownTools $known 3>&1 | Where-Object { $_ -isnot [System.Management.Automation.WarningRecord] })
    $config = @($selected | Where-Object { -not (Test-DFRecordGroup $_.RequestedBy) } | ForEach-Object { $_.Name })
    $mark = @{}
    foreach ($tool in $ordered) { $mark[$tool] = if ($tool -in $config) { 'config' } elseif ($tool -in $needed -or $tool -in $along) { 'dependency' } else { 'adopted' } }
    [pscustomobject]@{ Names = [string[]]$names; Presence = $presence; Managed = [string[]]@(Get-DFSetUpTool); Run = $run; Mark = $mark; Again = [string[]]$Again }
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
        System.Collections.Hashtable: name -> pscustomobject: Kind (Here, Missing, Unknown, or Problem when no new shell would find it); Why; Advice (what to do, or empty).
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param([AllowEmptyCollection()][string[]]$Name = @(), [Parameter(Mandatory)][hashtable]$ToolDb)
    $found = @{}
    foreach ($answer in Get-DFToolInventory -Tool @($Name | ForEach-Object { $ToolDb[$_] }) -ToolDb $ToolDb) {
        $tool = $ToolDb[$answer.Name]
        $kind, $why, $advice = if ($answer.Installed -eq $false) { 'Missing', $answer.Why, "Install-DFTool $($tool.name)" }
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
        $found[$tool.name] = [pscustomobject]@{ Kind = $kind; Why = "$why"; Advice = "$advice" }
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
        # A setup notes which copy is the tool's own.
        'Behind' { return [bool]($Tool.notBeside -or $Tool.xdg?.folderCheck) }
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
        Undecided, Download, Skip, Waiting, Problem, Missing, Unknown, or First: an earlier setup is put back before it's looked at); Text (why it's left alone, and what to do).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Adoption)
    $run = $Adoption.Run
    $item = { param($Tool, $Kind, $Text = '') [pscustomobject]@{ Tool = $Tool; Kind = $Kind; Text = $Text } }
    foreach ($decision in $run.Decision.Values) {
        $managed = $decision.Tool -in $Adoption.Managed
        if ($decision.Action -eq 'Problem' -and $decision.Tool -in $Adoption.Again) { & $item $decision.Tool 'First' "an earlier setup was cut off. It's put back, and then looked at again"; continue }
        switch ($decision.Action) {
            'Ready' { & $item $decision.Tool $(if ($managed) { 'Done' } else { 'Plain' }) }
            'Go' { & $item $decision.Tool $(if ($managed) { if ($decision.Plan.Steps.Count) { 'Finish' } else { 'Done' } } elseif ($decision.Plan.Steps.Count) { 'Change' } else { 'Plain' }) }
            default { & $item $decision.Tool $_ $decision.Reason }
        }
    }
    foreach ($name in $run.Waiting.Keys) { & $item $name 'Waiting' $run.Waiting[$name].Text }
    foreach ($name in $Adoption.Names) {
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
    $label = @{ Download = 'needs'; Skip = 'skipped'; Waiting = 'waits'; Problem = 'problem'; Missing = 'missing'; Unknown = 'unknown'; First = 'first' }
    Write-Host 'DotForge: adopt existing tools'
    Write-Host ''
    Write-DFToolSetupPlan -NeededBy $run.NeededBy `
        -Plan @($items | Where-Object Kind -in 'Change', 'Finish', 'Undecided' | ForEach-Object { $run.Decision[$_.Tool].Plan }) `
        -Line @($items | Where-Object { $label.ContainsKey($_.Kind) } | ForEach-Object { [pscustomobject]@{ Tool = $_.Tool; Label = $label[$_.Kind]; Text = $_.Text -creplace '^(waits|its setup needs) ' -creplace '(Install-DFTool \S+) downloads it$', '$1'; Attention = $_.Kind -ne 'Skip' } }) `
        -Plain @($items | Where-Object Kind -eq 'Plain' | ForEach-Object { $_.Tool } | Sort-Object) -Complete @($items | Where-Object Kind -eq 'Done' | ForEach-Object { $_.Tool } | Sort-Object)
    Write-DFRunRemark -Run $run -Plan @($items | Where-Object Kind -in 'Change', 'Finish' | ForEach-Object { $run.Decision[$_.Tool].Plan })
    if ($items.Count -gt 1) { Write-Host ''; Write-DFAdoptionCount -Item $items -Run $run }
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

function Get-DFAdoptionRest {
    <#
    .SYNOPSIS
        Result rows for the tools that are left alone.
    .PARAMETER Adoption
        New-DFAdoption's result.
    .OUTPUTS
        pscustomobject: Tool, Result (Undecided, Skipped, NotSetUp, NeedsDownload, Missing or Unknown), Detail.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Adoption)
    $result = @{ Undecided = 'Undecided'; Download = 'NeedsDownload'; Skip = 'Skipped'; Waiting = 'Skipped'; Problem = 'NotSetUp'; First = 'NotSetUp'; Missing = 'Missing'; Unknown = 'Unknown' }
    foreach ($item in Get-DFAdoptionItem -Adoption $Adoption) { if ($result.ContainsKey($item.Kind)) { [pscustomobject]@{ Tool = $item.Tool; Result = $result[$item.Kind]; Detail = $item.Text } } }
}
