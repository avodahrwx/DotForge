#Requires -Version 7.2

# A single file of yours that DotForge can't link to (Developer Mode is off), while a variable names the XDG folder it
# would be in. Setting the variable would hide the file, so it stays unset and the program goes on using its own folder.

function Test-DFFolderTaken {
    <#
    .SYNOPSIS
        Whether a folder holds files other than the given ones. One that can't be read counts as taken.
    .PARAMETER Path
        The folder.
    .PARAMETER Except
        Names of files directly in it that don't count.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][string]$Path, [AllowEmptyCollection()][string[]]$Except = @())
    try {
        if (-not [IO.Directory]::Exists($Path)) { return (Get-DFPlaceState -Path $Path) -ne 'Gone' }
        foreach ($file in [IO.Directory]::EnumerateFiles($Path, '*', [IO.SearchOption]::AllDirectories)) {
            if ([IO.Path]::GetDirectoryName($file) -ne $Path -or [IO.Path]::GetFileName($file) -notin $Except) { return $true }
        }
        $false
    } catch { $true }
}

function Get-DFSetupInPlace {
    <#
    .SYNOPSIS
        The variables that stay unset, so that a program goes on finding a file of yours that DotForge can't link to.
    .DESCRIPTION
        Only while the XDG folder holds nothing else: what is there would be
        hidden instead. Once recorded it stays so, also when Developer Mode is
        turned on later: by then the program may have written other files
        beside yours, and setting the variable would hide them.
    .PARAMETER Tool
        A normalized tool record.
    .PARAMETER Entry
        Its machine record entry; empty when it has none.
    .PARAMETER Links
        Its links, made or not.
    .PARAMETER Aside
        Files in the XDG folder that this setup sets aside.
    .OUTPUTS
        pscustomobject per variable, with a link's fields: key (its name), path (the XDG place) and target (the program's own).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [Parameter(Mandatory)][System.Collections.IDictionary]$Entry, [AllowEmptyCollection()][object[]]$Links = @(), [AllowEmptyCollection()][string[]]$Aside = @())
    $names = @(@($Links | ForEach-Object { $_.path }) + $Aside | Where-Object { $_ } | ForEach-Object { [IO.Path]::GetFileName($_) })
    # A variable in your Windows account already leads desktop apps to the XDG folder.
    $desktop = @($Entry['artifacts'] | Where-Object { $_ -and $_['type'] -eq 'desktopVariable' } | ForEach-Object { $_['name'] })
    $done = @($Links | ForEach-Object { $_.key })
    foreach ($link in $Links) {
        if ((Get-DFToolLinkTarget -Path $link.path) -eq (ConvertTo-DFPath $link.target)) { continue }
        foreach ($variable in Get-DFHidingVariable -Tool $Tool -Path $link.path) {
            if ($variable.Name -in $done) { continue }
            $recorded = if ($Entry['locations']) { $Entry['locations'][$variable.Name] }
            if (-not $recorded -or $recorded['how'] -ne 'inPlace') {
                if (($recorded -and $recorded['how'] -ne 'variable') -or $variable.Name -in $desktop) { continue }
                if (-not (Test-DFLinkWaiting -Path $link.path -Target $link.target) -or (Test-DFEnvSetOutside -Name $variable.Name -Value $variable.Path)) { continue }
                if ($variable.Path -ne $link.path -and (Test-DFFolderTaken -Path $variable.Path -Except $names)) { continue }
            }
            $done += $variable.Name
            [pscustomobject]@{ key = $variable.Name; path = $variable.Path; target = $(if ($variable.Path -eq $link.path) { $link.target } else { [IO.Path]::GetDirectoryName($link.target) }) }
        }
    }
}

function Set-DFSetupInPlace {
    <#
    .SYNOPSIS
        Records the variables that stay unset, before anything reads where the tool keeps its files.
    .PARAMETER Name
        The tool.
    .PARAMETER InPlace
        Get-DFSetupInPlace's result: the ones from an earlier setup that aren't among them are forgotten.
    .OUTPUTS
        None.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Invoke-DFToolSetupPlan stops before this with -WhatIf.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Name, [AllowEmptyCollection()][object[]]$InPlace = @())
    $recorded = (Get-DFSetupEntry -Name $Name)['locations']
    $before = @(if ($recorded) { $recorded.Keys | Where-Object { $recorded[$_]['how'] -eq 'inPlace' } })
    if (-not $InPlace -and -not $before) { return }
    Update-DFMachineRecord {
        param([hashtable]$Tools)
        $entry = Get-DFMachineRecordEntry -Tools $Tools -Name $Name
        $locations = [ordered]@{}
        if ($entry['locations']) { foreach ($key in $entry['locations'].Keys) { if ($entry['locations'][$key]['how'] -ne 'inPlace') { $locations[$key] = $entry['locations'][$key] } } }
        foreach ($item in $InPlace) { $locations[$item.key] = [ordered]@{ path = $item.target; how = 'inPlace' } }
        if ($locations.Count) { $entry['locations'] = $locations } else { $entry.Remove('locations') }
    }
}
