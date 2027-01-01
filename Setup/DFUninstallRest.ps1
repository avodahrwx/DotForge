#Requires -Version 7.2

# After a package manager uninstalled a tool: is another installation of it still here? What is here is looked at again, and never concluded from the plan.
# With another one, everything DotForge made for the tool stays. When the one in use went, the tool waits for you to adopt the other one.
# See docs/superpowers/specs/2027-01-01-install-notes-design.md (C6).

function Complete-DFUninstall {
    <#
    .SYNOPSIS
        After a package manager uninstalled a tool: looks at what is still here, and keeps or takes away what DotForge made for it.
    .PARAMETER Tool
        The tool record.
    .PARAMETER Plan
        The plan that was carried out.
    .PARAMETER ToolDb
        Every tool record.
    .PARAMETER ToolsPath
        Tools folder, when not the module's.
    .OUTPUTS
        System.String: what the result says about another installation; empty when there is none.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [Parameter(Mandatory)][pscustomobject]$Plan, [Parameter(Mandatory)][hashtable]$ToolDb, [string]$ToolsPath)
    $pathArgs = if ($ToolsPath) { @{ ToolsPath = $ToolsPath } } else { @{} }
    $entry = (Get-DFMachineRecordState).Tools?[$Tool.name]
    $managed = Test-DFManagedEntry -Entry $entry
    $rest = Get-DFUninstallRest -Tool $Tool -Plan $Plan -ToolDb $ToolDb @pathArgs
    # Without an entry there is nothing to keep for one that only may be here.
    if ($rest.Kind -eq 'None' -or ($rest.Kind -eq 'Unsure' -and -not $entry)) { Clear-DFUninstalledTool -Tool $Tool; return '' }
    if ($entry) { Update-DFUninstalledEntry -Tool $Tool -Plan $Plan -Rest $rest }
    if ($managed -and $rest.Kind -ne 'InUse' -and $script:DFSessionStatus -and $script:DFSessionStatus[$Tool.name]) {
        $script:DFSessionStatus[$Tool.name] = New-DFToolStatus -Name $Tool.name -State NeedsAdoption -RequestedBy $script:DFSessionStatus[$Tool.name].RequestedBy `
            -Detail (Format-DFAdoptionWait -Name $Tool.name -Entry (Get-DFSetupEntry -Name $Tool.name))
    }
    Write-DFUninstallRest -Plan $Plan -Rest $rest -Managed $managed
    switch ($rest.Kind) {
        'InUse' { 'the one you use is still here' }
        'Other' { "another one is here$(if ($managed) { ". To use it: $(Get-DFNextCommand -For NotSetUp -Name $Tool.name)" })" }
        'Unsure' { 'another one may be here' }
    }
}

function Get-DFUninstallRest {
    <#
    .SYNOPSIS
        Whether another installation of a tool is here after an uninstall. Gives an uninstaller that goes on for a moment up to ten seconds.
    .PARAMETER Tool
        The tool record.
    .PARAMETER Plan
        The plan that was carried out.
    .PARAMETER ToolDb
        Every tool record.
    .PARAMETER ToolsPath
        Tools folder, when not the module's.
    .OUTPUTS
        pscustomobject: Kind (InUse: the one in use is still here; Other: another one is, and the one in use went or isn't known; Unsure: none was found, and there may be one; None);
        Path (the installations here, the one in use first); Late (InUse, and it's what the package manager said it uninstalled); Why (for Unsure, sentences).
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'Says why the command takes a moment.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [Parameter(Mandatory)][pscustomobject]$Plan, [Parameter(Mandatory)][hashtable]$ToolDb, [string]$ToolsPath)
    $pathArgs = if ($ToolsPath) { @{ ToolsPath = $ToolsPath } } else { @{} }
    # What should be gone: the plan's program, or the only one here when nothing connected it to the package.
    $target = if ($Plan.Program) { $Plan.Program } elseif ($Plan.State -eq 'One') { $Plan.Others[0] }
    for ($i = 0; $target -and $i -lt 40 -and (Test-DFInstallationThere -Path $target); $i++) {
        if ($i -eq 0) { Write-Host "Waiting for $($Plan.Found.Manager.name)'s uninstaller to finish" }
        Start-Sleep -Milliseconds 250
    }
    $lookup = New-DFUninstallLookup -ToolDb $ToolDb
    $here = Get-DFInstallationHere -Tool $Tool -Lookup $lookup
    $rest = [pscustomobject]@{ Kind = 'None'; Path = [string[]]@($here.Copies | ForEach-Object { $_.Path }); Late = $false; Why = '' }
    $inUse = @(if ($Plan.InUse) { $here.Copies | Where-Object { $Plan.InUse -in $_.Path, $_.Real } })
    if ($inUse) {
        $rest.Kind = 'InUse'; $rest.Path = [string[]]@(@($inUse[0].Path) + $rest.Path | Select-Object -Unique)
        $rest.Late = [bool]$target -and $target -in $inUse[0].Path, $inUse[0].Real
    } elseif ($rest.Path) { $rest.Kind = 'Other' }
    elseif ($here.Unknown) {
        $cache = @{}
        $listed = @(Find-DFToolSource -Tool $Tool -ToolDb $ToolDb -Cache $cache -All @pathArgs | Where-Object { $_.Installed } | ForEach-Object { "$($_.Manager.name) lists $(Format-DFListedPackage -Package $_)" })
        $unknown = (Get-DFUnaskedPlace -Tool $Tool -Unknown $here.Unknown -ToolDb $ToolDb -Cache $cache).Unknown
        $rest.Why = (@($listed) + @($unknown) | Where-Object { $_ } | ForEach-Object { "$_." }) -join ' '
        if ($rest.Why) { $rest.Kind = 'Unsure' }
    }
    $rest
}

function Update-DFUninstalledEntry {
    <#
    .SYNOPSIS
        Takes what DotForge noted about the installation that went out of a tool's machine record entry, and notes that the tool waits for you when it was the one in use.
    .PARAMETER Tool
        The tool record.
    .PARAMETER Plan
        The plan that was carried out.
    .PARAMETER Rest
        Get-DFUninstallRest's result.
    .OUTPUTS
        None. Warns when the machine record can't be changed.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Remove-DFTool asks first.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [Parameter(Mandatory)][pscustomobject]$Plan, [Parameter(Mandatory)][pscustomobject]$Rest)
    $found = $Plan.Found
    $folders = @($Rest.Path | ForEach-Object { [IO.Path]::GetDirectoryName($_) })
    try {
        Update-DFMachineRecord {
            param([hashtable]$Tools)
            $entry = $Tools[$Tool.name]
            # A note can be about the installation that stays. One without a package is from an older DotForge, and its package manager says enough.
            $package = $entry['package']
            if ($entry['source'] -eq $found.Source -and (-not $package -or $found.Id -in @(Get-DFPackageListId -Id $package['id'] -Feed $package['feed'] -Block $found.Block))) {
                foreach ($field in 'source', 'package', 'program') { $entry.Remove($field) }
            }
            if ($found.Manager.name -in @($entry['needs'])) { $entry.Remove('needs') }
            # One on a drive that isn't there can be the one that stays.
            if ($Rest.Kind -eq 'Other' -and $entry['programFolder'] -and $entry['programFolder'] -notin $folders) { $entry.Remove('programFolder') }
            if ($Rest.Kind -eq 'InUse' -or -not (Test-DFManagedEntry -Entry $entry)) { return }
            # The folder a program always uses is a fact about that program. The next one is asked again, and you about your data.
            if (Get-DFOwnFolder -Entry $entry) { foreach ($field in 'locations', 'choice', 'chosenBy', 'chosenAt') { $entry.Remove($field) } }
            $entry['state'] = 'needs-adoption'
            $entry['uninstalledAt'] = [DateTime]::UtcNow.ToString('o')
            $entry.Remove('problem')
        }
    } catch { Write-Warning "DotForge: couldn't record that the $($Tool.name) it used was uninstalled ($($_.Exception.Message))." }
}

function Write-DFUninstallRest {
    <#
    .SYNOPSIS
        Says which installation is still here, and what that means for the tool.
    .PARAMETER Plan
        The plan that was carried out.
    .PARAMETER Rest
        Get-DFUninstallRest's result.
    .PARAMETER Managed
        DotForge manages the tool.
    .OUTPUTS
        None.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'Advice for the person who ran the command; the result object says the same in short.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Plan, [Parameter(Mandatory)][pscustomobject]$Rest, [bool]$Managed)
    $manager = $Plan.Found.Manager.name
    $paths = @($Rest.Path | ForEach-Object { Format-DFHomePath $_ })
    $done = "$manager uninstalled $($Plan.Found.Id)."
    Write-Host $(switch ($Rest.Kind) {
        'InUse' { if ($Rest.Late) { "$manager says it uninstalled $($Plan.Found.Id), and $($paths[0]) is still here." } else { "$done The $($Plan.Called) you use is still here: $($paths[0])" } }
        'Other' { "$done $(if ($paths.Count -eq 1) { 'Another one is' } else { 'Others are' }) here: $(Join-DFNameList -Name $paths)" }
        'Unsure' { "$done Another one may be here. $($Rest.Why)" }
    })
    if (-not $Managed) { return }
    if ($Rest.Kind -eq 'InUse') { Write-Host 'DotForge goes on managing it, with the settings it has.'; return }
    Write-Host "DotForge kept its settings for $($Plan.Tool), and new shells leave it out until you adopt $(if ($Rest.Kind -eq 'Unsure') { 'another one' } elseif ($paths.Count -eq 1) { 'this one' } else { 'one of them' }):"
    Write-Host "  $(Get-DFNextCommand -For NotSetUp -Name $Plan.Tool)"
}

function Clear-DFUninstalledTool {
    <#
    .SYNOPSIS
        Takes away what DotForge made for a tool of which no installation is left, forgets that you asked for it, and lists what stays.
    .PARAMETER Tool
        The tool record.
    .OUTPUTS
        None.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Remove-DFTool asks first.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool)
    $name = $Tool.name
    Set-DFRemovedToolStatus -Name $name
    Remove-DFToolLinkSet -Name $name
    Undo-DFGitRole -Tool $Tool
    Clear-DFToolRequest -Name $name
    # Like its links, its desktop variables never stop a removal that already happened.
    try {
        $desktopState = Read-DFDesktopEnvState
        if ($null -ne $desktopState) {
            $null = Remove-DFDesktopEnvSet -Tool $name -State $desktopState -ErrorAction SilentlyContinue -ErrorVariable desktopErrors
            foreach ($desktopError in $desktopErrors) { Write-Warning "$desktopError" }
        } else { Write-Warning "DotForge: $(Get-DFMachineRecordError), so $name's desktop variables and Path entries weren't removed. Fix or delete it, then run Remove-DFDesktopEnv $name." }
    } catch { Write-Warning "DotForge: couldn't remove $name's desktop variables and Path entries ($($_.Exception.Message)); see Remove-DFDesktopEnv." }
    Write-DFRemoveLeftover -Tool $Tool
}
