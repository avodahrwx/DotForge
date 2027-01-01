#Requires -Version 7.2

# Deciding what happens to data a tool already has, before anything changes: the config's
# ExistingData, Install-DFTool's -Existing, a question, or (with -UseDefaults) DotForge's default.

function Get-DFExistingDataSetting {
    <#
    .SYNOPSIS
        The ExistingData setting without its mistakes; warns about each one.
    .DESCRIPTION
        Checked when Install-DFTool runs, not when a shell starts. An entry with
        an unknown tool or answer is left out, so DotForge asks instead.
    .PARAMETER KnownTools
        Every tool name there is.
    .OUTPUTS
        System.Collections.Hashtable: tool (or '*') -> Ask, Follow, KeepXdg or Skip.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param([Parameter(Mandatory)][string[]]$KnownTools)
    $answers = 'Ask', 'Follow', 'KeepXdg', 'Skip'
    $setting = Get-DFConfig ExistingData
    $clean = @{}
    if ($null -eq $setting) { return $clean }
    if ($setting -isnot [System.Collections.IDictionary]) {
        Write-Warning "DotForge: ExistingData must be a table, such as @{ '*' = 'Ask'; fnm = 'Follow' } (ignored)"
        return $clean
    }
    foreach ($name in $setting.Keys) {
        if ($name -ne '*' -and $name -notin $KnownTools) {
            $suggestion = Get-DFFieldSuggestion -Name $name -Known $KnownTools
            $hint = if ($suggestion) { " — did you mean '$suggestion'?" } else { ' (ignored)' }
            Write-Warning "DotForge: ExistingData names unknown tool '$name'$hint"
            continue
        }
        $answer = $answers | Where-Object { $_ -eq "$($setting[$name])" }
        if ($answer) { $clean[$name] = $answer }
        else { Write-Warning "DotForge: ExistingData has '$($setting[$name])' for '$name'; use $($answers -join ', ') (ignored)" }
    }
    $clean
}

function Test-DFSkipStands {
    <#
    .SYNOPSIS
        Whether you told DotForge to leave a tool alone, and that still counts.
    .DESCRIPTION
        An answer you gave stays until you give another one. A Skip from your
        config ends when your config says something else.
    .PARAMETER Name
        The tool.
    .PARAMETER Setting
        Get-DFExistingDataSetting's result.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][string]$Name, [hashtable]$Setting = @{})
    $entry = Get-DFSetupEntry -Name $Name
    $entry['state'] -eq 'skipped' -and ($entry['chosenBy'] -ne 'config' -or ($Setting[$Name] ?? $Setting['*'] ?? 'Ask') -eq 'Skip')
}

function Get-DFExistingDataText {
    <#
    .SYNOPSIS
        Where a tool's existing data is, when that is what its setup asks about.
    .PARAMETER Plan
        Get-DFToolSetupPlan's result, with a question.
    .OUTPUTS
        System.String: part of a sentence.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Plan)
    $both = @($Plan.Question | Where-Object TargetHasContent)
    if ($both) { "both $(Format-DFHomePath $both[0].Existing) and $(Format-DFHomePath $both[0].Target) hold data" }
    else { "it already has data in $(Format-DFHomePath $Plan.Question[0].Existing)" }
}

function Resolve-DFSetupChoice {
    <#
    .SYNOPSIS
        Answers one tool's question about its existing data, or says why it stays open. Changes nothing.
    .DESCRIPTION
        In order: -Existing, the config, a question, and with -UseDefaults
        Follow, unless both places hold data. KeepXdg becomes Follow when there
        is no XDG copy to keep.
    .PARAMETER Plan
        A Get-DFToolSetupPlan result with a Question.
    .PARAMETER Existing
        Install-DFTool's -Existing.
    .PARAMETER Setting
        Get-DFExistingDataSetting's result.
    .PARAMETER Interactive
        Whether there is someone to ask. Ignored with -UseDefaults.
    .PARAMETER UseDefaults
        Take DotForge's default instead of asking.
    .OUTPUTS
        pscustomobject: Tool; Choice (Follow, KeepXdg, Skip, or empty while
        undecided); ChosenBy (config, asked, default); Reason (why undecided).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][pscustomobject]$Plan,
        [ValidateSet('', 'Follow', 'KeepXdg', 'Skip')][string]$Existing = '',
        [hashtable]$Setting = @{},
        [switch]$Interactive,
        [switch]$UseDefaults
    )
    $answer = { param($Choice, $By, $Reason = '') [pscustomobject]@{ Tool = $Plan.Tool; Choice = $Choice; ChosenBy = $By; Reason = $Reason } }
    $both = @($Plan.Question | Where-Object TargetHasContent)
    $intent = $Setting[$Plan.Tool] ?? $Setting['*'] ?? 'Ask'
    $given, $by = if ($Existing) { $Existing, 'asked' } elseif ($intent -ne 'Ask') { $intent, 'config' }
    if ($given) {
        if ($given -eq 'KeepXdg' -and -not $both) { $given = 'Follow' }
        return & $answer $given $by
    }
    if ($UseDefaults -and -not $both) { return & $answer 'Follow' 'default' }
    if ($Interactive -and -not $UseDefaults) {
        $asked = Read-DFSetupChoice -Plan $Plan
        if ($asked) { return & $answer $asked 'asked' }
        return & $answer '' '' 'left for later'
    }
    $command = if (Test-DFLocalOnly) { 'Initialize-DFTool' } else { 'Install-DFTool' }
    & $answer '' '' "$(Get-DFExistingDataText -Plan $Plan). Decide with $command $($Plan.Tool) -Existing $(if ($both) { 'Follow, KeepXdg or Skip' } else { 'Follow, or Skip' })"
}

function Read-DFSetupChoice {
    <#
    .SYNOPSIS
        Shows a tool's existing data and asks what to do with it. Enter leaves it for later.
    .PARAMETER Plan
        A Get-DFToolSetupPlan result with a Question.
    .OUTPUTS
        System.String: Follow, KeepXdg, Skip, or empty for later.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Plan)
    $both = @($Plan.Question | Where-Object TargetHasContent)
    $paths = @($Plan.Question | ForEach-Object { $_.OldPaths; if ($_.TargetHasContent) { $_.Target } } | Select-Object -Unique)
    Write-Host "$($Plan.Tool) already has data$(if ($both) { ', in both its own folder and the XDG one' }):"
    foreach ($path in $paths) { Write-Host "  $(Format-DFHomePath $path)  ($(Get-DFDataSummary -Path $path))" }

    $list = { param($Path) @($Path | Select-Object -Unique | ForEach-Object { Format-DFHomePath $_ }) -join ', ' }
    $options = [ordered]@{ Follow = "use $(& $list $Plan.Question.Existing)" }
    if ($both) {
        $options.Follow += "; rename $(& $list $both.Target) aside"
        $blocked = @(Get-DFKeepXdgProblem -Conflicts $both)
        if ($blocked) { Write-Host "  The XDG copy can't be kept yet: $($blocked -join '; ')" }
        else {
            $options.KeepXdg = "use $(& $list $both.Target); rename $(& $list $both.OldPaths) aside"
            $guide = @($both.Guide | Where-Object { $_ } | Select-Object -Unique) -join ' '
            if ($guide) { $options.KeepXdg += ". First: $guide" }
        }
    }
    $options.Skip = "leave $($Plan.Tool) alone on this PC: DotForge won't load it or ask again"
    $options.Later = 'change nothing now'
    foreach ($name in $options.Keys) { Write-Host ('    {0,-8} {1}' -f $name, $options[$name]) }
    $choice = Read-DFInstallChoice -Prompt "What should DotForge do with $($Plan.Tool)?" -Options @($options.Keys) -Default 'Later'
    if ($choice -eq 'Later') { '' } else { $choice }
}

function Get-DFDataSummary {
    <#
    .SYNOPSIS
        How much data a file or folder holds and when it last changed, to tell two copies apart.
    .DESCRIPTION
        Counting stops at -Limit files, so a huge folder doesn't hold up the
        question. Links inside the folder aren't followed.
    .PARAMETER Path
        A file or folder.
    .PARAMETER Limit
        The most files to look at.
    .OUTPUTS
        System.String, such as '3 files, 12 KB, last changed 2026-10-02'.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Path, [int]$Limit = 20000)
    $count = 0; $bytes = [long]0; $newest = [datetime]::MinValue; $more = $false
    try {
        $files = if (Test-Path -LiteralPath $Path -PathType Leaf) { , [IO.FileInfo]::new($Path) } else {
            $all = [IO.EnumerationOptions]@{ RecurseSubdirectories = $true; IgnoreInaccessible = $true; AttributesToSkip = 'ReparsePoint' }
            [IO.DirectoryInfo]::new($Path).EnumerateFiles('*', $all)
        }
        foreach ($file in $files) {
            if ($count -ge $Limit) { $more = $true; break }
            $count++; $bytes += $file.Length
            if ($file.LastWriteTime -gt $newest) { $newest = $file.LastWriteTime }
        }
    } catch { return "couldn't be read: $($_.Exception.Message)" }
    if (-not $count) { return 'no files' }
    $culture = [cultureinfo]::InvariantCulture
    $unit, $name = if ($bytes -ge 1GB) { 1GB, 'GB' } elseif ($bytes -ge 1MB) { 1MB, 'MB' } elseif ($bytes -ge 1KB) { 1KB, 'KB' } else { 1, 'bytes' }
    $size = "$([Math]::Round($bytes / $unit, $(if ($unit -ge 1MB) { 1 } else { 0 })).ToString($culture)) $name"
    # Not every file was seen, so the newest date may be wrong: leave it out.
    if ($more) { return "more than $Limit files, over $size" }
    "$count file$(if ($count -ne 1) { 's' }), $size, last changed $($newest.ToString('yyyy-MM-dd', $culture))"
}
