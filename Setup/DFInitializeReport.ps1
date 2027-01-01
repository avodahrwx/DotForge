#Requires -Version 7.2

# What Initialize-DFTool says afterwards: what became of each tool, and what a new shell does with them.

function Write-DFAdoptionReport {
    <#
    .SYNOPSIS
        Says what became of the tools: a sentence for each when one was asked for, otherwise the counts.
    .PARAMETER Adoption
        New-DFAdoption's result.
    .PARAMETER Result
        A row per tool: Tool, Result, Detail.
    .PARAMETER ToolDb
        Every tool record.
    .PARAMETER ToolsPath
        Tools folder, when not the module's.
    .OUTPUTS
        None.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'Console text of Initialize-DFTool.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Adoption, [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Result, [Parameter(Mandatory)][hashtable]$ToolDb, [string]$ToolsPath)
    $here = @($Result | Where-Object { $_.Tool -in $Adoption.Names -and $_.Result -in 'Adopted', 'SetUp', 'Ready', 'NeedsAction' } | ForEach-Object { $_.Tool })
    $next = if ($here) { Get-DFAdoptionNext -Name $here -ToolDb $ToolDb -ToolsPath $ToolsPath }
    if ($Adoption.Names.Count -eq 1) {
        # The one you asked for first, then what came along.
        foreach ($row in @($Result | Where-Object Tool -eq $Adoption.Names[0]) + @($Result | Where-Object Tool -ne $Adoption.Names[0])) {
            # Some have more than one line, and Write-Host would join them.
            Get-DFAdoptionSentence -Row $row -Adoption $Adoption -Loads:($row.Tool -in ${next}?.Loads) | ForEach-Object { Write-Host $_ }
        }
    } else { Write-DFAdoptionResultCount -Result $Result -Adoption $Adoption }
    Write-DFSetupFailure
    if ($script:DFNewSetupNotes.Count) { Write-Host ''; Write-DFSetupNoteNotice }
    if ($next) { Write-Host ''; Write-DFAdoptionNext -Next $next -Name $here -Asked $Adoption.Names.Count }
}

function Get-DFAdoptionSentence {
    <#
    .SYNOPSIS
        What became of one tool, and how to go on when it wasn't adopted.
    .PARAMETER Row
        Its result row.
    .PARAMETER Adoption
        New-DFAdoption's result.
    .PARAMETER Loads
        A new shell loads it.
    .OUTPUTS
        System.String: one sentence or more.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Row, [Parameter(Mandatory)][pscustomobject]$Adoption, [switch]$Loads)
    $name = $Row.Tool
    $managed = $name -in $Adoption.Managed
    $decision = $Adoption.Run.Decision[$name]
    $along = if ($name -notin $Adoption.Names -and $Adoption.Run.NeededBy[$name]) { ", because $($Adoption.Run.NeededBy[$name] -join ', ') needs it" }
    $load = if ($Loads) { ', and will load in your next shell' }
    switch ($Row.Result) {
        'Adopted' { "$name was adopted$along$load. $(Get-DFAdoptionWork -Plan $decision.Plan)" }
        'SetUp' { "$name is already managed. Its setup was completed.$(if ($Loads) { ' It will load in your next shell.' })" }
        'Ready' { "$name is already managed, and its setup is complete." }
        'NeedsAction' { "$name $(if ($managed) { 'is already managed' } else { "was adopted$along" }), and it still needs something: $($Row.Detail)" }
        'Undecided' {
            "$name $(if ($managed) { 'is still managed, and its setup waits for your decision' } else { "wasn't adopted" }): $(Get-DFExistingDataText -Plan $decision.Plan)."
            ''
            $both = @($decision.Plan.Question | Where-Object TargetHasContent)
            "To use $(if ($both) { "the data in $(Format-DFHomePath $both[0].Existing)" } else { 'that data' }): Initialize-DFTool $name -Existing Follow"
            if ($both) { "To keep the data in $(Format-DFHomePath $both[0].Target), and set the other aside: Initialize-DFTool $name -Existing KeepXdg" }
            "To leave $name alone$(if ($managed) { ", so that new shells don't load it" }): Initialize-DFTool $name -Existing Skip"
        }
        'NeedsDownload' { "$name couldn't be adopted, because $($Row.Detail)." }
        'Skipped' {
            if ($Adoption.Run.Waiting.Contains($name)) { "$name $(if ($managed) { "is still managed, but its setup couldn't be completed" } else { "wasn't adopted" }): it $($Row.Detail.TrimEnd('.'))."; return }
            $what = if ($Row.Detail.StartsWith('left alone')) { "$name was $($Row.Detail)$(if (-not $decision.Earlier) { '.' })" } else { "$name was left alone: $($Row.Detail)." }
            "$what$(if ($managed) { " New shells won't load it any more." })"
        }
        'NeedsAdoption' { "$name was left alone, because the installation it used was uninstalled. To adopt the one that's here: $(Get-DFNextCommand -For NotSetUp -Name $name)" }
        'Released' { $Row.Detail }
        'Missing' { "$name isn't installed: $(Get-DFNextCommand -For Missing -Name $name)" }
        'Unknown' { "$name wasn't adopted, because it isn't certain that it's here: $($Row.Detail)" }
        'NotSetUp' { "$name $(if ($managed) { 'is still managed, but its setup couldn''t be completed' } else { "couldn't be adopted" })$(if ($name -in (Get-DFSetupRun).Failures.Tool) { '. What happened is below.' } else { ": $($Row.Detail)" })" }
    }
}

function Get-DFAdoptionWork {
    <#
    .SYNOPSIS
        What adopting a tool changed, as a sentence.
    .PARAMETER Plan
        Its setup plan.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Plan)
    $steps = @($Plan.Steps)
    $files = @($steps | Where-Object Action -in 'Seed', 'Deploy')
    # One that waits for Developer Mode has no step, and the tool mostly uses that data all the same.
    $links = @($Plan.Links | Where-Object { $_ -and -not $_.made -and $_.path -notin $Plan.Unseen })
    $unseen = @($Plan.Links | Where-Object { $_ -and $_.path -in $Plan.Unseen })
    if (@($steps | Where-Object Action -notin 'Folder', 'Seed', 'Deploy', 'Link')) { 'The configuration changes above were made.' }
    elseif ($links) { "It uses your existing data in $(Format-DFHomePath $links[0].target)$(if ($files) { ', and its other configuration files were created' })." }
    elseif ($unseen) { "It doesn't see your existing data in $(Format-DFHomePath $unseen[0].target) yet$(if ($files) { ', and its other configuration files were created' })." }
    elseif (-not $steps) { 'No configuration changes were needed.' }
    elseif ($files) { "Its configuration file$(if ($files.Count -gt 1) { 's were' } else { ' was' }) created." }
    elseif ($steps.Count -gt 1) { 'Its folders were created.' }
    else { "Its $(if ((ConvertTo-DFPath $steps[0].Path).StartsWith("$(Get-DFXdgPath Config)$([IO.Path]::DirectorySeparatorChar)", [StringComparison]::OrdinalIgnoreCase)) { 'configuration ' })folder was created." }
}

function Write-DFAdoptionResultCount {
    <#
    .SYNOPSIS
        How many tools were adopted, and for those that weren't, which, why, and what to do.
    .PARAMETER Result
        A row per tool.
    .PARAMETER Adoption
        New-DFAdoption's result.
    .OUTPUTS
        None.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'Console text of Initialize-DFTool.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Result, [Parameter(Mandatory)][pscustomobject]$Adoption)
    $failed = @((Get-DFSetupRun).Failures | ForEach-Object { $_.Tool })
    # Group -> for one tool, for more, and what follows: nothing, the names, the names with why, or the names with a command.
    $texts = [ordered]@{
        Adopted       = 'adopted', 'adopted', ''
        SetUp         = 'already managed. Its setup was completed', 'already managed. Their setup was completed', 'Names'
        Ready         = 'already managed, with nothing to do', 'already managed, with nothing to do', ''
        NeedsAction   = 'still needs something', 'still need something', 'Why'
        Undecided     = 'needs your decision', 'need your decision', 'Decision'
        NeedsDownload = 'skipped, because its setup needs a download', 'skipped, because their setup needs a download', (Get-DFNextCommand -For NotSetUp -Name '<name>' -Download)
        Skipped       = 'left alone, as you decided', 'left alone, as you decided', 'Names'
        Waiting       = "wasn't adopted, because it needs another one", "weren't adopted, because they need another one", 'Why'
        NeedsAdoption = 'left alone, because the installation it used was uninstalled', 'left alone, because the installations they used were uninstalled', (Get-DFNextCommand -For NotSetUp -Name '<name>')
        NotSetUp      = "couldn't be adopted", "couldn't be adopted", 'Why'
        Unfinished    = "is still managed, but its setup couldn't be completed", "are still managed, but their setup couldn't be completed", 'Why'
        Unknown       = "wasn't adopted, because it isn't certain that it's here", "weren't adopted, because it isn't certain that they're here", 'Why'
        Missing       = "isn't installed", "aren't installed", (Get-DFNextCommand -For Missing -Name '<name>')
    }
    $groups = @{}
    # Said in a sentence of its own, below the counts.
    $released = @($Result | Where-Object Result -eq 'Released' | ForEach-Object { $_.Tool })
    foreach ($row in $Result | Where-Object Result -ne 'Released' | Sort-Object Tool) {
        $kinds = if ($row.Tool -in $Adoption.Managed -and ($row.Result -eq 'NotSetUp' -or $Adoption.Run.Waiting.Contains($row.Tool))) { 'Unfinished' }
            elseif ($row.Result -eq 'Skipped' -and $Adoption.Run.Waiting.Contains($row.Tool)) { 'Waiting' }
            elseif ($row.Result -eq 'NeedsAction' -and $row.Tool -notin $Adoption.Managed) { 'Adopted', 'NeedsAction' } else { $row.Result }
        foreach ($kind in $kinds) { $groups[$kind] = @($groups[$kind] | Where-Object { $_ }) + $row }
    }
    $width = (@($groups.Values | ForEach-Object { "$(@($_).Count)".Length }) | Measure-Object -Maximum).Maximum
    foreach ($kind in $texts.Keys | Where-Object { $groups.ContainsKey($_) }) {
        $rows = @($groups[$kind])
        $one, $more, $what = $texts[$kind]
        $names = @($rows | ForEach-Object { $_.Tool }) -join ', '
        $tail = switch ($what) {
            '' { '' }
            'Names' { ": $(@($rows | ForEach-Object { if ($kind -eq 'Skipped' -and $_.Tool -in $Adoption.Managed) { "$($_.Tool) (new shells won't load it any more)" } else { $_.Tool } }) -join ', ')" }
            'Decision' {
                $both = @($rows | Where-Object { @($Adoption.Run.Decision[$_.Tool].Plan.Question | Where-Object TargetHasContent).Count })
                ": $names (Initialize-DFTool $(if ($rows.Count -eq 1) { $names } else { '<name>' }) -Existing $(if ($both) { 'Follow, KeepXdg or Skip' } else { 'Follow, or Skip' }))"
            }
            # A step that failed is told in full below the counts.
            'Why' { ": $(@($rows | ForEach-Object { if ($_.Tool -in $failed) { $_.Tool } else { "$($_.Tool) ($($_.Detail))" } }) -join ', ')" }
            default { ": $names ($(if ($rows.Count -eq 1) { $what.Replace('<name>', $names) } else { $what }))" }
        }
        Write-Host "$("$($rows.Count)".PadLeft($width)) tool$(if ($rows.Count -ne 1) { 's' }) $(if ($rows.Count -eq 1) { $one } else { $more })$tail."
    }
    foreach ($line in Get-DFReleasedSentence -Name $released -ToolDb $Adoption.Finder.ToolDb -IsAvailable $Adoption.IsHere) { Write-Host $line }
}

function Get-DFAdoptionNext {
    <#
    .SYNOPSIS
        What a new shell does with tools that are managed now, from your config as it is.
    .PARAMETER Name
        The tools.
    .PARAMETER ToolDb
        Every tool record.
    .PARAMETER ToolsPath
        Tools folder, when not the module's.
    .OUTPUTS
        pscustomobject: Loads, Excluded and Left (tool names); Blocked (name -> what a new shell does instead of loading it).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string[]]$Name, [Parameter(Mandatory)][hashtable]$ToolDb, [string]$ToolsPath)
    $lookup = New-DFStatusLookup -ToolsPath $ToolsPath
    $excluded = @(Get-DFExcludedToolNames)
    $blocked = [ordered]@{}
    $loads = @(foreach ($tool in $Name | Where-Object { $_ -notin $excluded -and $lookup.Next.Tools.ContainsKey($_) }) {
        $obstacle = Get-DFNextObstacle -Tool $ToolDb[$tool] -Lookup $lookup
        if ($obstacle) { $blocked[$tool] = Format-DFNextObstacle -Obstacle $obstacle } else { $tool }
    })
    [pscustomobject]@{
        Loads = [string[]]$loads; Excluded = [string[]]@($Name | Where-Object { $_ -in $excluded }); Blocked = $blocked
        Left = [string[]]@($Name | Where-Object { $_ -notin $excluded -and $_ -notin $loads -and -not $blocked.Contains($_) })
    }
}

function Write-DFAdoptionNext {
    <#
    .SYNOPSIS
        The last lines: which of the tools a new shell loads, and how to load the others.
    .PARAMETER Next
        Get-DFAdoptionNext's result.
    .PARAMETER Name
        The tools.
    .PARAMETER Asked
        How many tools were asked for. With one, the sentence about it says whether it loads.
    .OUTPUTS
        None.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'Console text of Initialize-DFTool.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Next, [Parameter(Mandatory)][string[]]$Name, [Parameter(Mandatory)][int]$Asked)
    $one = $Asked -eq 1
    $loaded = @(Get-DFSessionTool -State Active)
    $open = @($Name | Where-Object { $_ -notin $loaded })
    if (-not $One) {
        $noFile = ${script:DFConfigProblem}?.Kind -eq 'NoFile'
        $count = $Next.Loads.Count
        Write-Host $(if ($noFile) { "You have no configuration yet, so new shells don't load these tools." }
            elseif ($count -eq $Asked) { 'Your next shell loads all of these tools.' }
            elseif ($count) { "Your next shell loads $count of these tools: $($Next.Loads -join ', ')." }
            elseif ($Next.Excluded -or $Next.Blocked.Count) { 'Your next shell loads none of these tools.' }
            else { 'Your configuration selects none of these tools.' })
    }
    if ($Next.Excluded) { Write-Host "New shells won't load $($Next.Excluded -join ', '), because $(if ($Next.Excluded.Count -eq 1) { "it's" } else { "they're" }) in ExcludeTools." }
    foreach ($tool in $Next.Blocked.Keys) { Write-Host "$(if ($One) { 'A new shell' } else { "${tool}: a new shell" }) will $($Next.Blocked[$tool])" }
    if (-not $One -and ($Next.Left -or $open)) { Write-Host '' }
    $use = if ($open) { if ($One) { "To use it in this shell: Register-DFTool $($open[0])" } else { 'To use one in this shell: Register-DFTool <name>' } }
    if ($One) {
        if ($use -and ($Next.Left -or $Next.Loads)) { Write-Host $use }
        if ($Next.Left) { Write-Host "To load it in every shell: $(Get-DFToolsAdvice -Name $Next.Left)" }
        return
    }
    if ($Next.Left) { Write-Host "To load a tool in every shell, $(Get-DFToolsAdvice -Name $Next.Left -Any)" }
    if ($use) { Write-Host $use }
}

function Get-DFToolsAdvice {
    <#
    .SYNOPSIS
        How to get tools into Tools, in the place your settings come from.
    .DESCRIPTION
        Without a Tools line, DotForge loads the tools you installed by name.
        A new line with only the new tool would end that, so it names them too.
    .PARAMETER Name
        The tools.
    .PARAMETER Any
        Speak of any of them, not of these.
    .OUTPUTS
        System.String: the rest of "To load it in every shell: ", or with -Any of "To load a tool in every shell, ".
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string[]]$Name, [switch]$Any)
    $place = Get-DFToolsPlace
    $first = @($Name | Select-Object -First 2)
    $list = "Tools = @($(@(if (Get-DFManualTool) { '+manual' }) + $first | ForEach-Object { "'$_'" } | Join-String -Separator ', '))"
    $line = if ($Any) { 'with the names you want in a line like this' } else { 'with this line' }
    if ($place.Kind -eq 'NoFile') { return "make $($place.Text) ${line}: @{ $list }" }
    if (-not $script:DFSessionConfig.Contains('Tools')) { return "add a line to $($place.Text)$(if ($Any) { ', with the names you want' }): $list" }
    if ($Any) { "add its name to Tools in $($place.Text)." } else { "add '$($Name[0])' to Tools in $($place.Text)" }
}
