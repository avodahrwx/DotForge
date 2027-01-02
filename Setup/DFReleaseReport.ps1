#Requires -Version 7.2

# What Reset-DFTool says: the plan, and what you need to go on without DotForge. The plan, the report at the end and the saved page take their
# instructions from one object (Get-DFReleaseInstruction), so they can't say different things.

function Get-DFNotManagedText {
    <#
    .SYNOPSIS
        Why there's nothing to release for a tool: a text that follows its name.
    .PARAMETER Name
        The tool.
    .PARAMETER Reason
        Why a new shell asks for it (Get-DFNextShell); empty when it doesn't.
    .PARAMETER ToolDb
        Every tool record.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Name, [AllowNull()][AllowEmptyCollection()][string[]]$Reason = @(), [Parameter(Mandatory)][hashtable]$ToolDb)
    $entry = Get-DFSetupEntry -Name $Name
    if (Test-DFReleasedEntry -Entry $entry) { return "$(Format-DFReleased -Entry $entry). Nothing to release" }
    $text = "isn't managed by DotForge. Nothing to release"
    if (-not $Reason -or (Get-DFNextHold -Tool $ToolDb[$Name])) { return $text }
    # It needs no setup, so it loads without being managed.
    $groups = @($Reason | Where-Object { $_ -like '+*' })
    if ('Tools' -in $Reason) { "$text. It loads because your config asks for it: take it out of Tools to stop that" }
    elseif ($groups) { "$text. It loads because your config asks for it ($($groups -join ', ')): add '$Name' to ExcludeTools to stop that" }
    else { "$text. It loads because it's $($Reason[0])" }
}

function Format-DFAllOf {
    <#
    .SYNOPSIS
        "both", "all three" or "all 12".
    .PARAMETER Count
        How many there are; two or more.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][int]$Count)
    switch ($Count) { 2 { 'both' } 3 { 'all three' } default { "all $Count" } }
}

function Format-DFReleaseNeeded {
    <#
    .SYNOPSIS
        Why a tool stays managed that others need, and the command that releases all of them.
    .PARAMETER Name
        The tool.
    .PARAMETER By
        The managed tools that need it.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Name, [Parameter(Mandatory)][string[]]$By)
    $all = Format-DFAllOf -Count ($By.Count + 1)
    "stays managed, because $(Join-DFNameList -Name $By) $(if ($By.Count -eq 1) { 'needs' } else { 'need' }) it. To release ${all}: Reset-DFTool $(@($Name) + $By -join ', ')"
}

function Format-DFReleaseFile {
    <#
    .SYNOPSIS
        "settings stay in ~\.config\bat": what you keep, and where.
    .PARAMETER Path
        The files and folders.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string[]]$Path)
    $settings = -not @($Path | Where-Object { -not (Test-DFPathWithin -Path $_ -Folder (ConvertTo-DFPath (Get-DFXdgPath Config))) })
    "$(if ($settings) { 'settings' } else { 'files' }) stay in $(Join-DFNameList -Name @($Path | ForEach-Object { Format-DFHomePath $_ }))"
}

function Get-DFReleaseUndoText {
    <#
    .SYNOPSIS
        What is undone, in words. A git setting is named without its value.
    .PARAMETER Change
        New-DFReleaseChange's result.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Change)
    if ($Change.Kind -ne 'gitConfig') { return $Change.What }
    "git's $($Change.Key)$(if ($Change.After) { ', back to what it was' } else { ', which you didn''t have before' })"
}

function Get-DFReleaseStay {
    <#
    .SYNOPSIS
        What DotForge changed for a tool and leaves in place, each with its reason. Many files in one folder that stay for one reason are one line.
    .PARAMETER Change
        Get-DFReleaseChange's results.
    .OUTPUTS
        pscustomobject: What; Reason; Changes (what it stands for).
    #>
    [CmdletBinding()]
    param([AllowEmptyCollection()][object[]]$Change = @())
    $stays = @($Change | Where-Object { $_.Do -eq 'Stay' -and $_.Say -and $_.Kind -ne 'seed' })
    foreach ($group in $stays | Group-Object { if ($_.Kind -eq 'deployed') { "$($_.Why)|$($_.Detail)|$([IO.Path]::GetDirectoryName($_.Key))" } else { "$($_.Kind)|$($_.Key)" } }) {
        $first = $group.Group[0]
        if ($first.Kind -eq 'deployed' -and $group.Count -gt 3) {
            [pscustomobject]@{ What = "$($group.Count) files in $(Format-DFHomePath ([IO.Path]::GetDirectoryName($first.Key)))"; Reason = Format-DFStayReason -Why $first.Why -Detail $first.Detail -Many; Changes = [object[]]$group.Group }
            continue
        }
        foreach ($item in $group.Group) { [pscustomobject]@{ What = $(if ($item.Kind -eq 'setupAction') { "what its setup did, `"$(($item.What -split '\. ')[0])`"" } else { $item.What }); Reason = $item.Reason; Changes = [object[]]@($item) } }
    }
}

function Get-DFReleaseLine {
    <#
    .SYNOPSIS
        What the plan says about a tool that is released, line by line.
    .PARAMETER Item
        New-DFReleaseItem's result.
    .OUTPUTS
        System.String; nothing when there is nothing to undo and nothing to say.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Item)
    if ($Item.First) { "first  an earlier $($Item.First) was cut off, and is put back" }
    foreach ($change in $Item.Changes | Where-Object Do -eq 'Undo') { "undo   $(Get-DFReleaseUndoText -Change $change)" }
    foreach ($stay in Get-DFReleaseStay -Change $Item.Changes) { "stays  $($stay.What): $($stay.Reason)" }
    $files = if ($Item.Files) { Format-DFReleaseFile -Path $Item.Files }
    if ($Item.Gone) { "isn't installed anymore$(if ($files) { ". Your $files" })"; return }
    $settings = @($Item.Access | Where-Object { $_.Kind -notin 'folder', 'loads', 'start' })
    $how = if (@($settings | Where-Object Line)) { ", and $($Item.Tool) needs a line to find them (below)" } elseif ($settings) { ", and $($Item.Tool) doesn't find them by itself (below)" }
    if ($files) { "your $files$how" }
    $found = @($Item.Access | Where-Object { $_.Kind -eq 'folder' -or ($_.Kind -eq 'loads' -and $_.Line) } | ForEach-Object { $_.What } | Select-Object -Unique)
    if ($found) { "PowerShell finds $(Join-DFNameList -Name $found) through DotForge, and needs a line to go on doing that (below)" }
    if (@($Item.Access | Where-Object { $_.Kind -eq 'loads' -and -not $_.Line })) { 'something else has to be loaded first (below)' }
    if (@($Item.Access | Where-Object Kind -eq 'start')) { 'DotForge starts it in each shell, and your profile can do that instead (below)' }
}

function Write-DFReleasePlan {
    <#
    .SYNOPSIS
        Shows what a release does: a line or more for each tool, what you need afterwards, what your config still asks for, and what never changes.
    .PARAMETER Release
        New-DFRelease's result.
    .OUTPUTS
        None.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'The plan is console text shown before a question.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Release)
    Write-Host 'DotForge: release tools'
    Write-Host ''
    Write-DFReleaseTable -Item $Release.Items
    if (-not $Release.Order) { return }
    foreach ($paragraph in @(
            Get-DFReleaseAtOnce -Item $Release.Items
            Format-DFReleaseInstruction -Instruction (Get-DFReleaseInstruction -Release $Release)
            Get-DFReleaseAskedText -Asked $Release.Asked -Count $Release.Order.Count
            if ($Release.Page) { "The instructions are also saved when you release $(if ($Release.Order.Count -eq 1) { 'it' } else { 'them' }): $(Format-DFHomePath $Release.Page)" }
        ) | Where-Object { $_ }) { Write-Host ''; foreach ($line in $paragraph -split "`n") { Write-Host $(if ($line) { "  $line" } else { '' }) } }
    Write-Host ''
    Write-Host 'No software will be removed. Your own files stay where they are.'
    Write-Host "What is loaded in this shell stays loaded.$(if ($Release.Loads) { " $(Get-DFReleaseLossText -Release $Release)" })"
}

function Get-DFReleaseLossText {
    <#
    .SYNOPSIS
        What new shells do without, whatever you add to your profile.
    .PARAMETER Release
        New-DFRelease's result.
    .OUTPUTS
        System.String; empty when new shells load none of the released tools.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Release)
    if (-not $Release.Loads) { return '' }
    "New shells won't have what DotForge adds for $(if ($Release.Order.Count -eq 1) { 'it' } else { 'them' }), such as aliases, keys, completions and themes."
}

function Write-DFReleaseTable {
    <#
    .SYNOPSIS
        The part of the plan with the tools. Many that have nothing to say share a paragraph.
    .PARAMETER Item
        New-DFReleaseItem's results.
    .OUTPUTS
        None.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'The plan is console text shown before a question.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][object[]]$Item)
    $rows = @(foreach ($one in $Item) { [pscustomobject]@{ Tool = $one.Tool; Kind = $one.Kind; Lines = [string[]]@(if ($one.Kind -eq 'Release') { Get-DFReleaseLine -Item $one } else { $one.Text }) } })
    $plain = @($rows | Where-Object { -not $_.Lines })
    $strange = @($rows | Where-Object Kind -eq 'NotManaged')
    $hidden = @(if ($plain.Count -gt 5) { $plain }) + @(if ($strange.Count -gt 8) { $strange })
    $shown = @($rows | Where-Object { $_ -notin $hidden })
    $width = ($shown | ForEach-Object { $_.Tool.Length } | Measure-Object -Maximum).Maximum
    foreach ($row in $shown) {
        $name = $row.Tool
        foreach ($line in $(if ($row.Lines) { $row.Lines } else { 'nothing to undo' })) { Write-Host "  $($name.PadRight($width))  $line"; $name = '' }
    }
    if ($plain.Count -gt 5) {
        if ($shown) { Write-Host '' }
        $text = 'Nothing to undo:'
        foreach ($name in $plain | ForEach-Object { $_.Tool }) {
            $word = "$name$(if ($name -ne $plain[-1].Tool) { ',' })"
            if ($text.Length + $word.Length -gt 96) { Write-Host "  $text"; $text = "  $word" } else { $text += " $word" }
        }
        Write-Host "  $text"
    }
    if ($strange.Count -gt 8) { if ($shown -or $plain.Count -gt 5) { Write-Host '' }; Write-Host "  $($strange.Count) tools aren't managed by DotForge, so there's nothing to release for them." }
}

function Get-DFReleaseAtOnce {
    <#
    .SYNOPSIS
        What a release changes for other programs at the same moment; nothing when there is no such thing.
    .PARAMETER Item
        New-DFReleaseItem's results.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][object[]]$Item)
    $undone = @($Item | ForEach-Object { $_.Changes } | Where-Object { $_ -and $_.Do -eq 'Undo' })
    @(
        if (@($undone | Where-Object Kind -in 'gitConfig', 'gitInclude')) { 'Your git settings change at once, for every program that uses git.' }
        $desktop = @($undone | Where-Object Kind -in 'desktopVariable', 'desktopPath' | ForEach-Object { if ($_.Kind -eq 'desktopPath') { "the folder $(Format-DFHomePath $_.Key)" } else { $_.Key } })
        if ($desktop) { "Programs you start afterwards, from PowerShell or not, don't get $(Join-DFNameList -Name $desktop) from your Windows account anymore." }
        if (@($undone | Where-Object Kind -eq 'commands')) { 'Windows asks for administrator rights, to switch the commands back.' }
    ) -join "`n"
}

function Get-DFReleaseInstruction {
    <#
    .SYNOPSIS
        What you have to do so that your programs go on as they are, for a whole release.
    .PARAMETER Release
        New-DFRelease's result.
    .PARAMETER Name
        Only these tools: the ones that really were released.
    .OUTPUTS
        pscustomobject: Tools (those that need a line to find your settings); Programs (what PowerShell needs a line for to find it); Starts (those that a line starts in each shell); Leaving (nothing stays managed, so there are lines for the day you take DotForge out of your profile); Profile (the lines, each once, in an order that works);
        Account (the commands for the Windows account, each once); Partly (some of the lines have no such command); Notes (what no line can do, as sentences).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Release, [AllowEmptyCollection()][string[]]$Name = $Release.Order)
    $own = @($Release.Items | Where-Object { $_.Kind -eq 'Release' -and $_.Tool -in $Name } | ForEach-Object { $_.Access } | Where-Object { $_ })
    $all = @($Release.Leaving) + $own
    # First what other lines may build on: a program has to be found before a line can start it. Then in the order in which DotForge starts them.
    $rank = @{ function = 2; command = 3; folder = 4; loads = 5; start = 6 }
    $starts = [object[]]@($own | Where-Object Kind -eq 'start' | ForEach-Object { $_.Tool } | Select-Object -Unique | Sort-Object)
    $turn = @{}; foreach ($tool in Invoke-DFTopoSort -Tools ([object[]]@($starts | ForEach-Object { $Release.ToolDb[$_] }))) { $turn[$tool.name] = $turn.Count }
    $lined = @($all | Where-Object { $_ -and $_.Line } | Sort-Object -Stable { if ($_.Name -like 'XDG_*') { 0 } else { $rank[$_.Kind] ?? 1 } }, { if ($_.Kind -eq 'start') { $turn[$_.Tool] } else { 0 } })
    $notes = @($all | Where-Object { $_ } | ForEach-Object { Get-DFAccessNote -Item $_ } | Select-Object -Unique)
    [pscustomobject]@{
        Tools = [string[]]@($own | Where-Object { $_.Line -and $_.Kind -notin 'folder', 'loads', 'start' } | ForEach-Object { $_.Tool } | Select-Object -Unique)
        Programs = [string[]]@($own | Where-Object { $_.Line -and $_.Kind -in 'folder', 'loads' } | ForEach-Object { $_.What } | Select-Object -Unique); Starts = [string[]]$starts
        Leaving = [bool]@($Release.Leaving | Where-Object { $_ }).Count
        Profile = [string[]]@($lined | ForEach-Object { $_.Line } | Select-Object -Unique); Account = [string[]]@($lined | Where-Object Account | ForEach-Object { $_.Account } | Select-Object -Unique)
        Partly = [bool]@($lined | Where-Object { -not $_.Account }).Count; Notes = [string[]]$notes
    }
}

function Get-DFReleaseIntro {
    <#
    .SYNOPSIS
        Why there are lines for your profile, in sentences.
    .PARAMETER Instruction
        Get-DFReleaseInstruction's result.
    .OUTPUTS
        System.String, one per sentence.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Instruction)
    $tools, $programs, $starts = $Instruction.Tools, $Instruction.Programs, $Instruction.Starts
    if ($tools.Count -eq 1) { "Without DotForge, $($tools[0]) doesn't know where your settings are." }
    elseif ($tools) { "Without DotForge, $(if ($tools.Count -gt 8) { "$($tools.Count) of these programs" } else { Join-DFNameList -Name $tools }) don't know where your settings are." }
    if ($programs) { "PowerShell finds $(if ($programs.Count -gt 8) { "$($programs.Count) of these programs" } else { Join-DFNameList -Name $programs }) only through DotForge." }
    if ($starts) { "DotForge starts $(Join-DFNameList -Name $starts) in each shell." }
    if ($Instruction.Leaving) { 'DotForge also sets the XDG folders, where other programs look for their settings. You need those lines once your profile doesn''t start DotForge anymore.' }
}

function Format-DFReleaseInstruction {
    <#
    .SYNOPSIS
        Get-DFReleaseInstruction's result as paragraphs for the screen.
    .PARAMETER Instruction
        Its result.
    .OUTPUTS
        System.String, one per paragraph; lines in it are separated by line feeds.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Instruction)
    if ($Instruction.Profile) {
        $settings = $Instruction.Tools -or $Instruction.Leaving
        $them = if (-not $settings) { 'To keep that' } elseif ($Instruction.Programs -or $Instruction.Starts) { 'To keep all that' } else { 'To keep using them' }
        "$(@(Get-DFReleaseIntro -Instruction $Instruction) -join "`n")`n${them}, add this to your PowerShell profile:"
        @($Instruction.Profile | ForEach-Object { "  $_" }) -join "`n"
    }
    if ($Instruction.Account) {
        "For programs you don't start from PowerShell, run this once$(if ($Instruction.Partly) { '. Your profile then doesn''t need the lines for the same variables:' } else { ' instead:' })"
        @($Instruction.Account | ForEach-Object { "  $_" }) -join "`n"
    }
    foreach ($note in $Instruction.Notes) { $note }
}

function Get-DFReleaseAskedText {
    <#
    .SYNOPSIS
        What your config still asks for, and what that means.
    .PARAMETER Asked
        New-DFReleaseAsked's result.
    .PARAMETER Count
        How many tools are released.
    .OUTPUTS
        System.String; empty when nothing in it has to do with them.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Asked, [Parameter(Mandatory)][int]$Count)
    if ($Asked.Unknown) { return "There is a mistake in your config, so DotForge can't tell whether it still asks for $(if ($Count -eq 1) { 'this tool' } else { 'these tools' })." }
    $names = @($Asked.Tools.Keys)
    @(
        if ($names) {
            $places = @($names | ForEach-Object { $Asked.Tools[$_] } | Select-Object -Unique | Sort-Object { $_ -ne 'Tools' }, { $_ } | ForEach-Object { if ($_ -eq 'Tools') { 'in Tools' } else { $_ } }) -join ', '
            $which = if ($names.Count -eq 1) { $names[0] } elseif ($names.Count -eq $Count) { Format-DFAllOf -Count $Count } elseif ($names.Count -gt 8) { "$($names.Count) of them" } else { Join-DFNameList -Name $names }
            "Your config still asks for $which ($places). $(if ($names.Count -eq 1) { 'It' } else { 'They' }) won't load, and new shells will say so."
        }
        foreach ($tool in $Asked.Switches) { "Commands in your config can't turn ${tool}'s commands on or off anymore. They stay as they are." }
        foreach ($other in $Asked.Others.Keys) { "$other won't load anymore either, because it needs $(Join-DFNameList -Name $Asked.Others[$other])." }
    ) -join "`n"
}

function Test-DFReleaseInstruction {
    <#
    .SYNOPSIS
        Whether a release leaves you something to know or to do, so that a page with it is worth having.
    .PARAMETER Release
        New-DFRelease's result.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][pscustomobject]$Release)
    $items = @($Release.Items | Where-Object Kind -eq 'Release')
    if (-not $items) { return $false }
    [bool](@($items | ForEach-Object { $_.Access }) + @($Release.Leaving) + @($Release.Asked.Tools.Keys) + @($items | ForEach-Object { Get-DFReleaseStay -Change $_.Changes }) | Where-Object { $_ })
}

function Get-DFReleasePagePath {
    <#
    .SYNOPSIS
        Where the instructions are saved: in your home folder, with today's date, and a number when that file exists.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()
    $start = ConvertTo-DFPath (Join-Path (Get-DFNativeRoot -Name HOME) "dotforge-released-$([datetime]::Now.ToString('yyyy-MM-dd', [cultureinfo]::InvariantCulture))")
    for ($n = 1; $n -lt 1000; $n++) { $path = "$start$(if ($n -gt 1) { "-$n" }).md"; if (-not [IO.File]::Exists($path) -and -not [IO.Directory]::Exists($path)) { return $path } }
    ''
}
