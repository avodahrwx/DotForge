#Requires -Version 7.2

# The page you keep after a release: you still have it when DotForge is gone. Names, paths and commands, and never anything from inside a file.
# See docs/superpowers/specs/2027-01-01-release-tools-design.md (R13).

function Save-DFReleasePage {
    <#
    .SYNOPSIS
        Saves the instructions as a Markdown page in your home folder. Never over a file that exists.
    .PARAMETER Outcome
        New-DFReleaseOutcome's result.
    .OUTPUTS
        System.String: where it is. Empty when it couldn't be saved, which a warning says.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Outcome)
    $path = ''
    try {
        $bytes = [Text.UTF8Encoding]::new($false).GetBytes((Format-DFReleasePage -Outcome $Outcome))
        # Another window may take the name between looking and writing: then the next one is free.
        for ($try = 1; $true; $try++) {
            $path = Get-DFReleasePagePath
            if (-not $path) { throw 'there are too many of them already' }
            try { $file = [IO.FileStream]::new($path, [IO.FileMode]::CreateNew); break } catch [IO.IOException] { if ($try -ge 3 -or -not [IO.File]::Exists($path)) { throw } }
        }
        try { $file.Write($bytes, 0, $bytes.Length) } finally { $file.Dispose() }
        $path
    } catch {
        Write-Warning "DotForge: the instructions couldn't be saved$(if ($path) { " to $(Format-DFHomePath $path)" }): $($_.Exception.Message -replace '(?<![.?!])$', '.') The release itself is done. What you need is shown here: copy it. Get-DFToolStatus -Released shows what belongs to each tool again."
        ''
    }
}

function Format-DFReleasePage {
    <#
    .SYNOPSIS
        The page's text. Parts that would be empty are left out.
    .PARAMETER Outcome
        New-DFReleaseOutcome's result.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Outcome)
    $todo = Get-DFReleaseInstruction -Release $Outcome
    $one = $Outcome.Order.Count -eq 1
    $parts = [System.Collections.Generic.List[string]]::new()
    $add = { param([string]$Title, [string[]]$Text) if ($Text) { $parts.Add("## $Title"); foreach ($block in $Text) { $parts.Add($block.TrimEnd()) } } }
    $parts.Add("# $(if ($one) { "$($Outcome.Order[0]) without DotForge" } else { "$($Outcome.Order.Count) tools without DotForge" })")
    $parts.Add("On $([datetime]::Now.ToString('yyyy-MM-dd', [cultureinfo]::InvariantCulture)) you released $(if ($one) { 'this tool' } else { 'these tools' }). DotForge doesn't manage $(if ($one) { 'it' } else { 'them' }) on this PC anymore. It removed no software, and your files are where they were.$(if ($Outcome.Loads) { " $(Get-DFReleaseLossText -Release $Outcome)" })")
    & $add 'Released tools' (@($Outcome.Items | Sort-Object Tool | ForEach-Object { "- $(ConvertTo-DFMarkdown $_.Tool)$(if ($_.Gone) { ' (its program isn''t installed anymore)' })" }) -join "`n")
    & $add 'Your settings and data' (@($Outcome.Items | Where-Object Files | Sort-Object Tool | ForEach-Object { $tool = $_.Tool; foreach ($file in $_.Files) { "- $(ConvertTo-DFMarkdown $tool): $(Format-DFMarkdownCode -Text (Format-DFHomePath $file))" } }) -join "`n")
    & $add 'What DotForge changed and left in place' (@($Outcome.Items | Sort-Object Tool | ForEach-Object { Get-DFReleasePageStay -Item $_ }) -join "`n")
    if ($todo.Profile) {
        & $add 'For your PowerShell profile' @((ConvertTo-DFMarkdown (@(Get-DFReleaseIntro -Instruction $todo) -join ' ')), 'Add this to your profile. `$PROFILE` in PowerShell shows where it is.', (Format-DFMarkdownBlock -Line $todo.Profile))
    }
    if ($todo.Account) {
        & $add 'For programs you don''t start from PowerShell' @("Run this once. It sets the variables in your Windows account, and then your profile doesn't need $(if ($todo.Partly) { 'its lines for the same variables. Keep the other lines' } else { 'the lines above' }).", (Format-DFMarkdownBlock -Line $todo.Account))
    }
    & $add 'What else is left' (@(Get-DFReleasePageRest -Outcome $Outcome -Note $todo.Notes) -join "`n")
    ($parts -join "`n`n") + "`n"
}

function Get-DFReleasePageStay {
    <#
    .SYNOPSIS
        For the page: what DotForge changed for a tool and left in place, why, and how to undo it yourself.
    .PARAMETER Item
        One of New-DFReleaseOutcome's items.
    .OUTPUTS
        System.String: list items.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Item)
    $known = @($Item.Changes | ForEach-Object { $_.Key; $_.What } | Where-Object { $_ -match '^(~|[A-Za-z]:)[\\/]' } | ForEach-Object { $_; Format-DFHomePath $_; $folder = [IO.Path]::GetDirectoryName($_); if ($folder) { $folder; Format-DFHomePath $folder } })
    foreach ($stay in Get-DFReleaseStay -Change $Item.Changes) {
        "- $(ConvertTo-DFMarkdown $Item.Tool): $(ConvertTo-DFMarkdown "$($stay.What). $(if ($stay.Changes.Count -gt 1) { 'They stay' } else { 'It stays' }), because $($stay.Reason)." -Path $known)"
        $commands = [string[]]@($stay.Changes | Where-Object Command | ForEach-Object { $_.Command } | Select-Object -Unique)
        $advice = [string[]]@($stay.Changes | Where-Object Advice | ForEach-Object { $_.Advice } | Select-Object -Unique)
        if (-not $commands -and -not $advice) { continue }
        ''
        "  To undo it yourself$(if ($advice) { " ($(ConvertTo-DFMarkdown ($advice -join '; ')))" })$(if ($commands) { ':' } else { '.' })"
        if ($commands) { ''; (Format-DFMarkdownBlock -Line $commands) -split "`n" | ForEach-Object { "  $_" } }
        ''
    }
}

function Get-DFReleasePageRest {
    <#
    .SYNOPSIS
        For the page: what no line in a profile can do, and what to change in your config.
    .PARAMETER Outcome
        New-DFReleaseOutcome's result.
    .PARAMETER Note
        Get-DFReleaseInstruction's notes.
    .OUTPUTS
        System.String: list items.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Outcome, [AllowEmptyCollection()][string[]]$Note = @())
    foreach ($text in $Note) { "- $(ConvertTo-DFMarkdown $text)" }
    $asked = Get-DFReleaseAskedText -Asked $Outcome.Asked -Count $Outcome.Order.Count
    if ($asked) {
        $stop = Get-DFStopAskingText -Asked $Outcome.Asked
        "- $(ConvertTo-DFMarkdown "$($asked -replace "`n", ' ')$(if ($stop) { " To stop that, $stop." })")"
    }
    "- To have DotForge manage $(if ($Outcome.Order.Count -eq 1) { 'it' } else { 'one' }) again: $(Format-DFMarkdownCode -Text (Get-DFReleaseBackCommand -Outcome $Outcome))"
}

function ConvertTo-DFMarkdown {
    <#
    .SYNOPSIS
        Plain text as Markdown that reads the same: paths and variables as code, and nothing else taken for markup.
    .PARAMETER Text
        The text.
    .PARAMETER Path
        Paths that can be in it. Needed for those with spaces.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][AllowEmptyString()][string]$Text, [AllowEmptyCollection()][string[]]$Path = @())
    # The longest first, and never the start of a longer one.
    $known = @($Path | Where-Object { $_ } | Select-Object -Unique | Sort-Object Length -Descending | ForEach-Object { "$([regex]::Escape($_))(?![\w\\-])" })
    $pattern = (@($known) + '(?<!\w)(?:~|[A-Za-z]:)\\[^\s,;()''"]*[^\s,;()''".:]' + '(?-i:\b[A-Z][A-Z0-9]*(?:_[A-Z0-9]+)+\b)') -join '|'
    $plain = { param([string]$Part) $Part -replace '([\\`*_\[\]<>#|])', '\$1' }
    $result = [Text.StringBuilder]::new()
    $at = 0
    foreach ($hit in [regex]::Matches($Text, $pattern, 'IgnoreCase')) {
        $null = $result.Append((& $plain $Text.Substring($at, $hit.Index - $at))).Append((Format-DFMarkdownCode -Text $hit.Value))
        $at = $hit.Index + $hit.Length
    }
    $result.Append((& $plain $Text.Substring($at))).ToString()
}

function Format-DFMarkdownCode {
    <#
    .SYNOPSIS
        Text as inline code, also when it has backticks in it.
    .PARAMETER Text
        The text.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Text)
    if ($Text -notmatch '`') { return "``$Text``" }
    $fence = '`' * (1 + ([regex]::Matches($Text, '`+') | ForEach-Object { $_.Length } | Measure-Object -Maximum).Maximum)
    "$fence $Text $fence"
}

function Format-DFMarkdownBlock {
    <#
    .SYNOPSIS
        Lines of PowerShell as a code block.
    .PARAMETER Line
        The lines.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string[]]$Line)
    $fence = '`' * 3
    "${fence}powershell`n$($Line -join "`n")`n$fence"
}
