#Requires -Version 7.2

# A tool you released: DotForge doesn't manage it on this PC, and nothing brings it back until you name it again.
# The machine record keeps a note of it in the field released, which is what counts: a setup that starts over the tool,
# fails or is cut off changes the state, and the note stays until the tool is ready.
# See docs/superpowers/specs/2027-01-01-release-tools-design.md (R2, R12).

function Test-DFReleasedEntry {
    <#
    .SYNOPSIS
        Whether an entry is of a tool you released.
    .DESCRIPTION
        One that is managed isn't, whatever the note says: an older DotForge
        doesn't know the note, and leaves it there when it sets the tool up.
    .PARAMETER Entry
        The tool's machine record entry.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([AllowNull()][System.Collections.IDictionary]$Entry)
    [bool]$Entry -and [bool]$Entry['released'] -and -not (Test-DFManagedEntry -Entry $Entry)
}

function Get-DFReleasedTool {
    <#
    .SYNOPSIS
        The tools you released on this PC.
    .OUTPUTS
        System.String[].
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param()
    $tools = (Get-DFMachineRecordState).Tools
    if (-not $tools) { return }
    @(foreach ($name in $tools.Keys) { if (Test-DFReleasedEntry -Entry $tools[$name]) { $name } }) | Sort-Object
}

function Set-DFEntryReleased {
    <#
    .SYNOPSIS
        Makes an entry the note of a release. Everything else DotForge noted about the tool goes, and with it every claim to an installation.
    .PARAMETER Entry
        The entry, inside Update-DFMachineRecord.
    .PARAMETER Stayed
        What DotForge changed and left in place: { what, why }, in words.
    .PARAMETER File
        Your settings and data, as paths.
    .PARAMETER Line
        What to add to your PowerShell profile, so that the program finds them, and starts, without DotForge.
    .PARAMETER Account
        The commands that do it for programs you don't start from PowerShell.
    .PARAMETER Note
        What no line can do, as sentences.
    .OUTPUTS
        None.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Edits the table it is given.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Entry, [AllowEmptyCollection()][object[]]$Stayed = @(), [AllowEmptyCollection()][string[]]$File = @(), [AllowEmptyCollection()][string[]]$Line = @(),
        [AllowEmptyCollection()][string[]]$Account = @(), [AllowEmptyCollection()][string[]]$Note = @())
    $released = [ordered]@{ at = [DateTime]::UtcNow.ToString('o') }
    if ($Stayed) { $released['stayed'] = $Stayed }
    if ($File) { $released['files'] = $File }
    if ($Line) { $released['lines'] = $Line }
    if ($Account) { $released['account'] = $Account }
    if ($Note) { $released['notes'] = $Note }
    $Entry.Clear()
    $Entry['state'] = 'released'
    $Entry['released'] = $released
}

function Format-DFNotedDate {
    <#
    .SYNOPSIS
        A noted time as a day in your time zone, yyyy-MM-dd. Empty when there is none.
    .PARAMETER Value
        The time: a text, or the date that reading JSON made of it.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([AllowNull()]$Value)
    $at = $Value -as [datetime]
    if ($at) { $at.ToLocalTime().ToString('yyyy-MM-dd', [cultureinfo]::InvariantCulture) } else { '' }
}

function Format-DFReleased {
    <#
    .SYNOPSIS
        "you released it on 2027-01-01": a text that follows the tool's name.
    .PARAMETER Entry
        Its machine record entry.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Entry)
    $day = Format-DFNotedDate -Value $Entry['released']?['at']
    "you released it$(if ($day) { " on $day" })"
}

function Join-DFNameList {
    <#
    .SYNOPSIS
        Names as you'd say them: bat; bat and eza; bat, delta and eza.
    .PARAMETER Name
        The names.
    .PARAMETER Word
        What goes before the last one.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][AllowEmptyCollection()][string[]]$Name, [string]$Word = 'and')
    if ($Name.Count -lt 2) { return "$Name" }
    "$($Name[0..($Name.Count - 2)] -join ', ') $Word $($Name[-1])"
}

function Write-DFReleaseNotice {
    <#
    .SYNOPSIS
        Says once, in one line, which tools your config asks for though you released them.
    .DESCRIPTION
        Not one that only another tool needs: that tool's own line says so.
    .PARAMETER Status
        This session's statuses.
    .OUTPUTS
        None. A warning.
    #>
    [CmdletBinding()]
    param([AllowEmptyCollection()][object[]]$Status = @())
    $asked = @($Status | Where-Object { $_.State -eq 'Released' -and -not $_.Warned -and ($_.RequestedBy -eq 'Tools' -or $_.RequestedBy -like '+*') })
    if (-not $asked) { return }
    foreach ($tool in $asked) { $tool.Warned = $true }
    $what = if ($asked.Count -gt 8) { "$($asked.Count) tools" } else { Join-DFNameList -Name @($asked.Name | Sort-Object) }
    $rest = if ($asked.Count -eq 1) { "it. It isn't loaded" } else { "them. They aren't loaded" }
    Write-Warning "DotForge: you released $what, and your config still asks for $rest`: Get-DFToolStatus -Released says what you can do."
}
