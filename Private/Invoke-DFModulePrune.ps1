#Requires -Version 7.2

function Test-DFModuleNeed {
    <#
    .SYNOPSIS
        Whether one version of a module gives another module what it asks for: Yes, No or Maybe.
    .DESCRIPTION
        PowerShell's loader compares numbers only, so a preview counts as its
        stable release. It also calls 1.9.0 newer than 1.9, which a gallery
        doesn't. Where that difference decides, the answer is Maybe.
    .PARAMETER Need
        From ConvertTo-DFModuleNeed.
    .PARAMETER Version
        The version (ConvertTo-DFModuleVersion's text).
    .PARAMETER Written
        The version as its manifest writes it, or empty when that isn't known.
    .PARAMETER Guid
        The manifest's GUID, or empty.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Need, [Parameter(Mandatory)][string]$Version, [string]$Written, [string]$Guid)
    $numbers = ($Version -split '-', 2)[0]
    $unsure = $false
    foreach ($limit in 'Required', 'Minimum', 'Maximum') {
        if (-not $Need.$limit) { continue }
        $order = Compare-DFModuleVersion -Left $numbers -Right $Need.$limit
        if ($order -eq 0) { if ($Written -cne $Need.$limit) { $unsure = $true } }
        elseif ($limit -eq 'Required' -or ($limit -eq 'Minimum' -and $order -lt 0) -or ($limit -eq 'Maximum' -and $order -gt 0)) { return 'No' }
    }
    if ($Need.Guid) {
        $own = [guid]::Empty
        if (-not [guid]::TryParse($Guid, [ref]$own)) { $unsure = $true } elseif ("$own" -ne $Need.Guid) { return 'No' }
    }
    $unsure ? 'Maybe' : 'Yes'
}

function Get-DFNeededModuleVersion {
    <#
    .SYNOPSIS
        Which versions of a module other modules need: for each need, the newest that meets it.
    .DESCRIPTION
        Goes from the newest down and stops at the first version that surely
        meets the need; those that only might are needed too. A need that can't
        be interpreted needs every version of any module it could mean.
    .PARAMETER Name
        The module.
    .PARAMETER Version
        Its versions in one scope, newest first: objects with Version, Written and Guid (Test-DFModuleNeed).
    .PARAMETER Need
        What every installed module asks for (Get-DFModuleManifest).
    .OUTPUTS
        System.Collections.Hashtable. Version -> why it is needed.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param([Parameter(Mandatory)][string]$Name, [Parameter(Mandatory)][object[]]$Version, [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Need)
    $needed = @{}
    foreach ($one in $Need) {
        if ($one.Unclear -or $one.Any) {
            $mentioned = @(foreach ($word in $one.Unclear -split '[^\w.\-]+') { $word.Trim('.'); $word -replace '\.(psd1|psm1|ps1|dll|cdxml|exe)$' })
            if (-not $one.Any -and $Name -notin $mentioned) { continue }
            foreach ($candidate in $Version) { $needed[$candidate.Version] ??= "$($one.By) may need it: what it asks for isn't clear" }
            continue
        }
        if ($one.Name -ne $Name) { continue }
        foreach ($candidate in $Version) {
            $answer = Test-DFModuleNeed -Need $one -Version $candidate.Version -Written $candidate.Written -Guid $candidate.Guid
            if ($answer -ne 'No') { $needed[$candidate.Version] ??= "needed by $($one.By)" }
            if ($answer -eq 'Yes') { break }
        }
    }
    $needed
}

function Find-DFModuleCopy {
    <#
    .SYNOPSIS
        The folder on disk that holds one installed version: its entry in Copies, or nothing unless there is exactly one.
    .PARAMETER Installed
        The version's row (Get-DFInstalledModule).
    .PARAMETER Copy
        Get-DFModuleManifest's Copies.
    .OUTPUTS
        One of the copies, or nothing.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Installed, [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Copy)
    $numbers = ($Installed.Version -split '-', 2)[0]
    $found = @(foreach ($one in $Copy) {
        if ($one.Name -ne $Installed.Name -or $one.Scope -ne $Installed.Scope) { continue }
        # The folder's name and its manifest must agree with the gallery record, or it could be another version.
        $folderVersion = [IO.Path]::GetFileName($one.Folder)
        if (-not (Test-DFVersionNumber $one.Version) -or -not (Test-DFVersionNumber $folderVersion)) { continue }
        if ((Compare-DFModuleVersion -Left $one.Version -Right $numbers) -eq 0 -and (Compare-DFModuleVersion -Left $folderVersion -Right $numbers) -eq 0) { $one }
    })
    if ($found.Count -eq 1) { $found[0] }
}

function Test-DFModuleLoaded {
    <#
    .SYNOPSIS
        Whether this shell has loaded a version of a module, or anything from its folder.
    .PARAMETER Copy
        The version's folder (Find-DFModuleCopy).
    .PARAMETER Loaded
        Get-DFLoadedModule's result.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][pscustomobject]$Copy, [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Loaded)
    $inside = $Copy.Folder + [IO.Path]::DirectorySeparatorChar
    foreach ($module in $Loaded) {
        if ("$($module.Path)$([IO.Path]::DirectorySeparatorChar)".StartsWith($inside, [StringComparison]::OrdinalIgnoreCase)) { return $true }
        if ($module.Name -eq $Copy.Name -and (Test-DFVersionNumber $module.Version) -and (Compare-DFModuleVersion -Left $module.Version -Right $Copy.Version) -eq 0) { return $true }
    }
    $false
}

function Get-DFModuleKeepReason {
    <#
    .SYNOPSIS
        DotForge's own check before a removal: why an old version must stay, or nothing when it is safe to remove.
    .DESCRIPTION
        PowerShell's own check misses maximum versions, so this one reads every
        module's manifest. Anything that isn't certain is a reason to keep.
    .PARAMETER Old
        The version's row (Get-DFInstalledModule).
    .PARAMETER Installed
        Every version of that module in that scope, newest first.
    .PARAMETER Planned
        With -WhatIf, the version an update would install; it counts as the newest.
    .PARAMETER Manifest
        Get-DFModuleManifest's result, read just before.
    .PARAMETER Loaded
        Get-DFLoadedModule's result.
    .OUTPUTS
        System.String, or nothing.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][pscustomobject]$Old,
        [Parameter(Mandatory)][object[]]$Installed,
        [string]$Planned,
        [Parameter(Mandatory)][pscustomobject]$Manifest,
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Loaded
    )
    if ($Manifest.Problems) {
        $more = $Manifest.Problems.Count -gt 1 ? " (and $($Manifest.Problems.Count - 1) more)" : ''
        return "can't tell what other modules need: $($Manifest.Problems[0])$more"
    }
    if ([WildcardPattern]::ContainsWildcardCharacters($Old.Name)) { return 'its name could match other modules' }
    $numbers = ($Old.Version -split '-', 2)[0]
    if (@($Installed | Where-Object { (Compare-DFModuleVersion -Left ($_.Version -split '-', 2)[0] -Right $numbers) -eq 0 }).Count -ne 1) { return 'it is listed more than once' }

    $versions = @(foreach ($row in $Installed) {
        $copy = Find-DFModuleCopy -Installed $row -Copy $Manifest.Copies
        [pscustomobject]@{ Version = $row.Version; Written = $copy ? $copy.Version : ''; Guid = $copy ? $copy.Guid : ''; Copy = $copy }
    })
    if (-not $Planned -and -not $versions[0].Copy) { return "couldn't confirm that $($versions[0].Version) is complete: its manifest isn't where it should be" }
    $oldCopy = ($versions | Where-Object Version -eq $Old.Version).Copy
    if (-not $oldCopy) { return "its manifest isn't where it should be" }
    if ($oldCopy.Obstacle) { return $oldCopy.Obstacle }
    if (Test-DFModuleLoaded -Copy $oldCopy -Loaded $Loaded) { return 'loaded in this shell' }

    # The planned version's manifest can't be read yet; assume it is the same module.
    if ($Planned) { $versions = @([pscustomobject]@{ Version = $Planned; Written = ''; Guid = $versions[0].Guid }) + $versions }
    (Get-DFNeededModuleVersion -Name $Old.Name -Version $versions -Need $Manifest.Needs)[$Old.Version]
}

function Get-DFUnreadToolRecord {
    <#
    .SYNOPSIS
        Names the tool records that couldn't be loaded: one of them could make a module DotForge-managed.
    .PARAMETER ToolDb
        The records that were loaded (Import-DFToolDb).
    .PARAMETER ToolsPath
        DotForge's own records. Default: the module's Tools folder.
    .PARAMETER UserToolsPath
        The user's records. Default: Get-DFUserToolsPath.
    .OUTPUTS
        System.String[].
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param([Parameter(Mandatory)][hashtable]$ToolDb, [string]$ToolsPath = (Join-Path $PSScriptRoot '../Tools'), [string]$UserToolsPath = (Get-DFUserToolsPath))
    foreach ($folder in $ToolsPath, $UserToolsPath) {
        if (-not $folder -or -not (Test-Path -LiteralPath $folder -PathType Container)) { continue }
        foreach ($file in Get-ChildItem -LiteralPath $folder -Filter '*.json' -File) {
            $record = $ToolDb[$file.BaseName]
            # A user record that couldn't be loaded leaves the shipped one of that name in its place.
            if (-not $record -or ($folder -eq $UserToolsPath -and $record.source -ne 'user')) { $file.BaseName }
        }
    }
}

function Get-DFPruneDoubt {
    <#
    .SYNOPSIS
        Why nothing may be removed in this run at all, or nothing.
    .PARAMETER ToolDb
        The loaded tool records (Import-DFToolDb).
    .PARAMETER ReadProblem
        The warnings from reading the installed modules (Get-DFInstalledModule).
    .OUTPUTS
        System.String, or nothing.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][hashtable]$ToolDb, [AllowEmptyCollection()][string[]]$ReadProblem = @())
    $unread = @(Get-DFUnreadToolRecord -ToolDb $ToolDb)
    if ($unread) { return "can't tell which modules DotForge manages: the tool record $($unread -join ', ') couldn't be loaded" }
    foreach ($problem in $ReadProblem) { if ($problem -match "couldn't read the \w+ modules") { return $problem -replace '^DotForge: ' } }
}

function Get-DFModuleVersionKey {
    <#
    .SYNOPSIS
        A text that identifies each installed version: "name|scope|version".
    .PARAMETER Installed
        Rows from Get-DFInstalledModule.
    .OUTPUTS
        System.String per row.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Installed)
    foreach ($row in $Installed) { "$($row.Name)|$($row.Scope)|$($row.Version)" }
}

function Get-DFPruneBlock {
    <#
    .SYNOPSIS
        Why no version of a module may be removed after what happened to it, or nothing.
    .PARAMETER Result
        The module's result so far, or $null when -WhatIf only previewed its update.
    .PARAMETER Newest
        Its newest installed version now.
    .PARAMETER Doubt
        A reason that holds for every module in this run (Get-DFPruneDoubt).
    .PARAMETER Unconfirmed
        What a failed update installed (Get-DFModuleVersionKey).
    .OUTPUTS
        System.String, or nothing.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([AllowNull()][pscustomobject]$Result, [Parameter(Mandatory)][pscustomobject]$Newest, [string]$Doubt, [string[]]$Unconfirmed = @())
    if ($Result -and $Result.Result -eq 'Skipped') { return $Result.Detail }
    if ($Result -and $Result.Result -eq 'Failed') { return "its update failed or couldn't be confirmed" }
    if ($Doubt) { return $Doubt }
    if ((Get-DFModuleVersionKey -Installed $Newest) -in $Unconfirmed) { return "$($Newest.Version) came with another module's update, which failed" }
    if ($Result -and $Result.Version -ne $Newest.Version) { return "its newest version changed to $($Newest.Version) while other modules were updated" }
}

function Remove-DFModuleVersion {
    <#
    .SYNOPSIS
        Removes one version of a module from one scope, then reads the installed versions again to see what happened.
    .DESCRIPTION
        Uninstall-PSResource can report an error after deleting everything, and
        can delete part of a folder before a file in use stops it, so its answer
        alone is never enough. Its own check of what other modules need stays
        on, even where one of the user's defaults turns it off.
    .PARAMETER Old
        The version's row (Get-DFInstalledModule).
    .PARAMETER Newest
        The newest version, which must still be there afterwards.
    .PARAMETER Folder
        The folder that holds the version.
    .OUTPUTS
        PSCustomObject: Removed, Confirmed ($false when the installed versions couldn't be read), Reason (why it isn't removed), Note
        (an error reported although it is gone), Installed (that scope's versions now).
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Its caller asks.')]
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)][pscustomobject]$Old, [Parameter(Mandatory)][string]$Newest, [Parameter(Mandatory)][string]$Folder)
    $countFiles = { try { [IO.Directory]::GetFiles($Folder, '*', [IO.SearchOption]::AllDirectories).Count } catch { -1 } }
    $filesBefore = & $countFiles
    $arguments = @{ Name = $Old.Name; Version = $Old.Version; Scope = $Old.Scope; SkipDependencyCheck = $false; Prerelease = $false; Confirm = $false }
    $outcome = Invoke-DFManagerCommand -Operation remove -Manager ([pscustomobject]@{ name = 'PSResourceGet' }) -Function 'Microsoft.PowerShell.PSResourceGet\Uninstall-PSResource' -Arguments $arguments
    $problem = if ($outcome.ExitCode -ne 0) { Format-DFManagerFailure -Tool $Old.Name -Manager 'PSResourceGet' -Output $outcome.Output } else { '' }

    $readProblems = @()
    $after = @(Get-DFInstalledModule -Scope $Old.Scope -WarningVariable readProblems -WarningAction SilentlyContinue)
    $here = @(foreach ($row in $after) { if ($row.Name -eq $Old.Name) { $row.Version } })
    $result = [pscustomobject]@{ Removed = $false; Confirmed = $Newest -in $here; Reason = ''; Note = ''; Installed = $after }
    $folderLeft = [IO.Directory]::Exists($Folder)
    if (-not $result.Confirmed) {
        $why = @("couldn't confirm whether it was removed"; $problem; foreach ($one in $readProblems) { "$one" })
        $result.Reason = @($why | Where-Object { $_ }) -join '; '
    } elseif ($Old.Version -in $here -or $folderLeft) {
        $reported = $problem ? $problem : 'PowerShell reported no error, but it is still there'
        $isPartial = $Old.Version -notin $here -or (& $countFiles) -ne $filesBefore
        $result.Reason = $isPartial ? "only partly removed, so it may not work; what is left is in ${Folder}: $reported" : "couldn't be removed: $reported"
    } else {
        $result.Removed = $true
        $result.Note = $problem
    }
    $result
}

function Format-DFPruneDetail {
    <#
    .SYNOPSIS
        A result's Detail with what was removed and kept added: the table shows only Detail.
    .PARAMETER Result
        A DotForge.ModuleResult with Removed and Kept filled in.
    .PARAMETER Note
        Problems to add.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Result, [string[]]$Note = @())
    $byReason = [ordered]@{}
    foreach ($one in $Result.Kept) { $byReason[$one.Reason] = @(@($byReason[$one.Reason]) + $one.Version | Where-Object { $_ }) }
    $parts = @(
        $Result.Detail
        if ($Result.Removed) { "removed $($Result.Removed -join ', ')" }
        foreach ($reason in $byReason.Keys) {
            # A skipped module's Detail already is the reason.
            $because = $reason -ceq $Result.Detail ? '' : " ($reason)"
            "kept $($byReason[$reason] -join ', ')$because"
        }
        $Note
    )
    @($parts | Where-Object { $_ }) -join '; '
}

function Invoke-DFModulePrune {
    <#
    .SYNOPSIS
        Removes a module's old versions in one scope, one at a time, and adds what was removed and kept to its result.
    .PARAMETER Row
        The module's row (Get-DFModuleUpdate).
    .PARAMETER Result
        Its DotForge.ModuleResult so far, or $null when -WhatIf only previewed its update.
    .PARAMETER Installed
        Every installed version of every module, both scopes, as last read (Get-DFInstalledModule).
    .PARAMETER Doubt
        A reason not to remove anything in this run (Get-DFPruneDoubt).
    .PARAMETER Unconfirmed
        What a failed update installed (Get-DFModuleVersionKey).
    .PARAMETER Cmdlet
        Update-DFModule's $PSCmdlet: its ShouldProcess asks before each removal. Any type, so a test can answer.
    .OUTPUTS
        PSCustomObject: Result ($null when -WhatIf previewed a change), Installed (as -Installed, brought up to date).
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][pscustomobject]$Row,
        [AllowNull()][pscustomobject]$Result,
        [Parameter(Mandatory)][object[]]$Installed,
        [string]$Doubt,
        [string[]]$Unconfirmed = @(),
        [Parameter(Mandatory)][object]$Cmdlet
    )
    $newestFirst = [System.Collections.Generic.List[object]]::new()
    foreach ($one in $Installed | Where-Object { $_.Name -eq $Row.Module -and $_.Scope -eq $Row.Scope }) {
        $at = 0
        while ($at -lt $newestFirst.Count -and (Compare-DFModuleVersion -Left $newestFirst[$at].Version -Right $one.Version) -gt 0) { $at++ }
        $newestFirst.Insert($at, $one)
    }
    if (-not $newestFirst.Count) { return [pscustomobject]@{ Result = $Result; Installed = $Installed } }
    # Without a result, -WhatIf previewed the update: the version it would install becomes the newest.
    $planned = $Result ? '' : $Row.Available
    $newest = $planned ? $planned : $newestFirst[0].Version
    $oldestFirst = @($newestFirst | Where-Object { (Compare-DFModuleVersion -Left $_.Version -Right $newest) -lt 0 })
    [array]::Reverse($oldestFirst)

    $block = Get-DFPruneBlock -Result $Result -Newest $newestFirst[0] -Doubt $Doubt -Unconfirmed $Unconfirmed
    $removed = [System.Collections.Generic.List[string]]::new()
    $kept = [System.Collections.Generic.List[object]]::new()
    $notes = [System.Collections.Generic.List[string]]::new()
    $isPreview = -not $Result
    $manifest = $null
    foreach ($old in $oldestFirst) {
        $reason = $block
        if (-not $reason) {
            # Read again after each removal, so every one is checked against what is there now.
            if (-not $manifest) { $manifest = Get-DFModuleManifest }
            $reason = Get-DFModuleKeepReason -Old $old -Installed $newestFirst.ToArray() -Planned $planned -Manifest $manifest -Loaded @(Get-DFLoadedModule)
        }
        if (-not $reason -and -not $Cmdlet.ShouldProcess("$($old.Name) $($old.Version) ($($old.Scope))", 'Remove old version')) {
            if ($WhatIfPreference) { $isPreview = $true; continue }
            $reason = 'you chose to keep it'
        }
        if (-not $reason) {
            $removal = Remove-DFModuleVersion -Old $old -Newest $newest -Folder (Find-DFModuleCopy -Installed $old -Copy $manifest.Copies).Folder
            $manifest = $null
            $reason = $removal.Reason
            if ($removal.Confirmed) { $Installed = @($Installed | Where-Object Scope -ne $old.Scope) + $removal.Installed }
            else { $block = "an earlier removal couldn't be confirmed" }
            if ($removal.Removed) { $removed.Add($old.Version); $null = $newestFirst.RemoveAll({ param($one) $one.Version -eq $old.Version }) }
            if ($removal.Note) { $notes.Add("$($old.Version) is gone, but $($removal.Note)") }
        }
        if ($reason) { $kept.Add([pscustomobject]@{ Version = $old.Version; Reason = $reason }) }
    }
    if ($isPreview) {
        foreach ($one in $kept) { Write-Verbose "DotForge: $($Row.Module) $($one.Version) ($($Row.Scope)) would be kept: $($one.Reason)" }
        return [pscustomobject]@{ Result = $null; Installed = $Installed }
    }
    $Result.Removed = $removed.ToArray()
    $Result.Kept = $kept.ToArray()
    $Result.Detail = Format-DFPruneDetail -Result $Result -Note $notes.ToArray()
    [pscustomobject]@{ Result = $Result; Installed = $Installed }
}
