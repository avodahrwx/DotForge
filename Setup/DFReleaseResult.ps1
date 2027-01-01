#Requires -Version 7.2

# What Reset-DFTool says once it's done: what was released, what wasn't and why, and what is left for you to do.
# See docs/superpowers/specs/2027-01-01-release-tools-design.md (R6, R8, R13).

function New-DFReleaseOutcome {
    <#
    .SYNOPSIS
        What a release really did, as the same kind of object as its plan: only the released tools, with what was undone and what stayed.
    .PARAMETER Release
        New-DFRelease's result.
    .PARAMETER Result
        Invoke-DFReleaseRun's results.
    .OUTPUTS
        pscustomobject: as New-DFRelease's, and Surprise (what stayed though the plan said it would be undone: Tool, What, Reason).
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Builds an object.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Release, [AllowEmptyCollection()][object[]]$Result = @())
    $names = @($Result | Where-Object Result -eq 'Released' | ForEach-Object { $_.Tool })
    $surprise = [System.Collections.Generic.List[object]]::new()
    $items = @(foreach ($item in $Release.Items | Where-Object { $_.Tool -in $names }) {
        $real = $item.PSObject.Copy()
        $real.Changes = [object[]]@(($Result | Where-Object Tool -eq $item.Tool).Changes)
        $planned = @($item.Changes | Where-Object Do -eq 'Undo' | ForEach-Object { "$($_.Kind)|$($_.Key)" })
        foreach ($stay in Get-DFReleaseStay -Change @($real.Changes | Where-Object { "$($_.Kind)|$($_.Key)" -in $planned })) { $surprise.Add([pscustomobject]@{ Tool = $item.Tool; What = $stay.What; Reason = $stay.Reason }) }
        $real
    })
    $staying = [string[]]@($Release.Staying) + @($Release.Order | Where-Object { $_ -notin $names })
    $asked = [pscustomobject]@{ Unknown = $Release.Asked.Unknown; Tools = [ordered]@{}; Others = [ordered]@{}; Switches = [string[]]@($Release.Asked.Switches | Where-Object { $_ -in $names }) }
    foreach ($tool in $Release.Asked.Tools.Keys | Where-Object { $_ -in $names }) { $asked.Tools[$tool] = $Release.Asked.Tools[$tool] }
    foreach ($tool in $Release.Asked.Others.Keys) {
        $needs = [string[]]@($Release.Asked.Others[$tool] | Where-Object { $_ -in $names })
        if ($needs) { $asked.Others[$tool] = $needs }
    }
    [pscustomobject]@{
        Items = $items; Order = [string[]]$names; Staying = $staying; Lookup = $Release.Lookup; ToolDb = $Release.ToolDb
        Leaving = [object[]]@(if (-not $staying) { $Release.Leaving }); Asked = $asked; Page = ''; Loads = [string[]]@($Release.Loads | Where-Object { $_ -in $names }); Surprise = $surprise.ToArray()
    }
}

function Write-DFReleaseResult {
    <#
    .SYNOPSIS
        Says what was released, what stayed unexpectedly, what wasn't released, and what you can do now.
    .PARAMETER Outcome
        New-DFReleaseOutcome's result. Page is where the instructions were saved.
    .PARAMETER Result
        Invoke-DFReleaseRun's results.
    .OUTPUTS
        None.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'Console text of Reset-DFTool.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Outcome, [AllowEmptyCollection()][object[]]$Result = @())
    $names = $Outcome.Order
    Write-Host ''
    if ($names) { Write-Host "$(if ($names.Count -eq 1) { '1 tool' } else { "$($names.Count) tools" }) released$(if ($names.Count -le 8) { ": $(@($names | Sort-Object) -join ', ')" })." }
    foreach ($stay in $Outcome.Surprise) { Write-Host "  $($stay.Tool): $($stay.What) stays, because $($stay.Reason)." }
    foreach ($row in $Result | Where-Object Result -ne 'Released') { Write-Warning ("DotForge: " + (@(Get-DFReleaseFailureText -Result $row) -join "`n")) }
    if (-not $names) { return }
    foreach ($paragraph in Get-DFReleaseReminder -Outcome $Outcome) { Write-Host ''; Write-Host $paragraph }
    $next = @(Get-DFReleaseNextStep -Outcome $Outcome)
    $width = ($next | ForEach-Object { $_.What.Length } | Measure-Object -Maximum).Maximum
    Write-Host ''
    foreach ($row in $next) { Write-Host "$($row.What.PadRight($width)) $($row.How)" }
}

function Get-DFReleaseFailureText {
    <#
    .SYNOPSIS
        Why a tool wasn't released, how it is now, and what to do about it.
    .PARAMETER Result
        One of Invoke-DFReleaseRun's results.
    .OUTPUTS
        System.String, one per line.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Result)
    $name = $Result.Tool
    if ($Result.Result -eq 'Needed') { "$name $($Result.Detail)."; return }
    "$name wasn't released: $($Result.Detail)."
    if (-not $Result.Back) { return }
    foreach ($text in $Result.Back.Kept) { "Not put back: $text." }
    if (-not $Result.Back.Left) { 'It''s managed as before.'; return }
    "Not everything could be put back. Still missing: $($Result.Back.Left -join '; ')."
    "$name isn't loaded until that's solved. Then: Reset-DFTool $name releases it, or Initialize-DFTool $name puts it back."
}

function Get-DFReleaseReminder {
    <#
    .SYNOPSIS
        The lines for your profile once more, short, when the rest is saved in a page. Everything, when it isn't.
    .PARAMETER Outcome
        New-DFReleaseOutcome's result.
    .OUTPUTS
        System.String, one per paragraph.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Outcome)
    $todo = Get-DFReleaseInstruction -Release $Outcome
    if (-not $Outcome.Page) { Format-DFReleaseInstruction -Instruction $todo; return }
    if (-not $todo.Profile) { $todo.Notes; return }
    $uses = @(
        if ($todo.Tools.Count -eq 1 -and -not $todo.Leaving) { "keep using $($todo.Tools[0])'s settings" } elseif ($todo.Tools -or $todo.Leaving) { 'keep using your settings' }
        if ($todo.Programs) { "find $(if ($todo.Programs.Count -gt 8) { 'your programs' } else { Join-DFNameList -Name $todo.Programs })" }
        if ($todo.Starts) { "start $(Join-DFNameList -Name $todo.Starts) in each shell" }
    )
    "To $(Join-DFNameList -Name $uses), add this to your PowerShell profile:`n$(@($todo.Profile | ForEach-Object { "  $_" }) -join "`n")"
    if ($todo.Account -or $todo.Notes) { 'The page below also says what to do for programs you don''t start from PowerShell, and what else is left.' }
}

function Get-DFReleaseNextStep {
    <#
    .SYNOPSIS
        The things you can do after a release, each with its command or place.
    .PARAMETER Outcome
        New-DFReleaseOutcome's result.
    .OUTPUTS
        pscustomobject: What, How.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Outcome)
    $one = $Outcome.Order.Count -eq 1
    if ($Outcome.Page) { [pscustomobject]@{ What = 'Saved for you to read:'; How = Format-DFHomePath $Outcome.Page } }
    [pscustomobject]@{ What = 'To see it per tool:'; How = 'Get-DFToolStatus -Released' }
    [pscustomobject]@{ What = "To adopt $(if ($one) { 'it' } else { 'one' }) again:"; How = Get-DFReleaseBackCommand -Outcome $Outcome }
    $stop = Get-DFStopAskingText -Asked $Outcome.Asked
    if ($stop) { [pscustomobject]@{ What = "To stop asking for $(if ($Outcome.Asked.Tools.Count -eq 1) { 'it' } else { 'them' }):"; How = $stop } }
}

function Get-DFReleaseBackCommand {
    <#
    .SYNOPSIS
        The command that has DotForge manage a released tool again, with one of them as the example.
    .PARAMETER Outcome
        New-DFReleaseOutcome's result.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Outcome)
    $item = @($Outcome.Items | Where-Object { -not $_.Gone }) + @($Outcome.Items) | Select-Object -First 1
    $tool = $Outcome.ToolDb[$item.Tool]
    if ($item.Gone) { Get-DFNextCommand -For Missing -Name $item.Tool } else { Get-DFNextCommand -For NotSetUp -Name $item.Tool -Download:([bool](Get-DFSetupDownload -Tool $tool)) }
}

function Get-DFStopAskingText {
    <#
    .SYNOPSIS
        How your config stops asking for released tools.
    .PARAMETER Asked
        New-DFReleaseAsked's result.
    .OUTPUTS
        System.String; empty when it doesn't ask for any.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Asked)
    $names = @($Asked.Tools.Keys)
    if (-not $names) { return '' }
    $place = (Get-DFToolsPlace).Text
    if ($names.Count -gt 8) { return "take them, or their groups, out of Tools in $place" }
    $grouped = @($names | Where-Object { @($Asked.Tools[$_]) -like '+*' })
    $typed = @($names | Where-Object { $_ -notin $grouped })
    @(
        if ($typed) { "take $(@($typed | ForEach-Object { "'$_'" }) -join ', ') out of Tools" }
        if ($grouped) { "add $(@($grouped | ForEach-Object { "'$_'" }) -join ', ') to ExcludeTools" }
    ) -join ', and ' | ForEach-Object { "$_ in $place" }
}
