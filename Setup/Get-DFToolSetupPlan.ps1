#Requires -Version 7.2

# What setting one tool up would still change. Files in Setup/ are loaded by Install-DFTool when it
# runs, never at startup. See docs/superpowers/specs/2026-12-24-tool-setup-design.md.

function Get-DFToolSetupPlan {
    <#
    .SYNOPSIS
        Lists what setting one tool up still has to do. Changes nothing.
    .DESCRIPTION
        Compares the tool record with this machine and with what the machine
        record says is done. A recorded seed or script counts as done even when
        what it made is gone: you may have removed it on purpose.

        When existing data was found and no -Choice given, Question holds it
        and Steps is empty: the steps depend on the answer.
    .PARAMETER Tool
        A normalized tool record.
    .PARAMETER Choice
        The answer for existing data: Follow (use it where it is) or KeepXdg
        (keep the XDG copy, where both places hold data). Ignored when there is
        no undecided existing data.
    .PARAMETER Redo
        Plan finished steps again where what they made is gone, and the setup script.
    .PARAMETER Repair
        Plan only what puts these pieces back (Get-DFUpdateDamage), and nothing else the tool may still need.
    .PARAMETER ToolsPath
        The folder of a record that has none of its own.
    .OUTPUTS
        DotForge.SetupPlan: Tool; Steps (New-DFSetupStep); Question
        (Find-DFToolConflict's items, undecided); Links (the links in effect
        once it has run); InPlace (Get-DFSetupInPlace's: variables that stay unset for a file of yours); Unseen (the paths of links that can't be made, to files the tool doesn't see without them); OwnFolder (the folder the program always uses, when it
        ignores the one it is given); Unrecorded (the machine record needs an entry even if
        nothing else changes); Folder (the program's, when it isn't on PATH and new shells don't know it yet); Notes (what of yours is kept); Remarks (what to know about the change); Newer (DotForge has a newer version of a file it keeps, which Notes and Remarks say: worth showing when there is nothing else to do); Download (what it downloads,
        in words; empty when it downloads nothing or has it already); Problem (why it
        can't be set up); Done; Redo; Repair.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][pscustomobject]$Tool,
        [ValidateSet('', 'Follow', 'KeepXdg')][string]$Choice = '',
        [switch]$Redo,
        [AllowNull()][object[]]$Repair,
        [string]$ToolsPath
    )
    $plan = [pscustomobject]@{
        PSTypeName = 'DotForge.SetupPlan'
        Tool = $Tool.name; Steps = [object[]]@(); Question = [object[]]@(); Links = [object[]]@(); InPlace = [object[]]@(); Unseen = [string[]]@(); OwnFolder = ''
        Unrecorded = $false; Folder = ''; Notes = [string[]]@(); Remarks = [string[]]@(); Newer = $false; Download = ''; Problem = ''; Done = $false; Redo = $Redo -or $null -ne $Repair; Repair = $Repair
    }
    $tools = (Get-DFMachineRecordState).Tools
    if ($null -eq $tools) { $plan.Problem = Get-DFMachineRecordError; return $plan }
    $entry = if ($tools.ContainsKey($Tool.name)) { $tools[$Tool.name] } else { @{} }
    $plan.Problem = "$(Get-DFSetupUndoProblem -Entry $entry)"
    if ($plan.Problem) { return $plan }
    $forgets = $false
    if ($plan.Redo) {
        $files = { param($Of) @($Of['artifacts'] | Where-Object { $_ -and $_['type'] -eq 'deployed' }).Count }
        $recorded = & $files $entry
        $entry = Get-DFSetupRedoEntry -Tool $Tool -Entry $entry -Repair $Repair -ToolsPath $ToolsPath
        # A file recorded at a place the program has left may need no step, only to be forgotten.
        $forgets = (& $files $entry) -lt $recorded
    }

    $place = Get-DFSetupPlacement -Tool $Tool -Entry $entry -Choice $Choice
    $plan.Question = [object[]]@($place.Question)
    $plan.Links = [object[]]@($place.Links)
    $plan.InPlace = [object[]]@($place.InPlace)
    $plan.Unseen = [string[]]@($place.Unseen)
    $plan.OwnFolder = $place.OwnFolder
    $plan.Problem = $place.Problem
    if ($plan.Problem -or $plan.Question.Count) { return $plan }

    # Nothing goes into a folder that the tool doesn't use, whether it's linked or its variable stays unset.
    $unused = [object[]]@($plan.Links) + @($plan.InPlace)
    $deploy = Get-DFSetupDeploy -Tool $Tool -Entry $entry -Links $unused -ToolsPath $ToolsPath
    $configure = Get-DFSetupConfiguration -Tool $Tool -Entry $entry -Links $unused -ToolsPath $ToolsPath
    $desktop = Get-DFSetupDesktop -Tool $Tool -Entry $entry -Links $unused -Unset @(if ($plan.OwnFolder) { $Tool.xdg.folderCheck.variable })
    $git = Get-DFSetupGitConfig -Tool $Tool -Entry $entry
    if ($git.Problem) { $plan.Problem = $git.Problem; return $plan }
    $role = Get-DFSetupGitRole -Tool $Tool -Entry $entry -Repair:($null -ne $Repair)
    if ($role.Problem) { $plan.Problem = $role.Problem; return $plan }
    $service = Get-DFSetupService -Tool $Tool -Entry $entry
    if ($service.Problem) { $plan.Problem = $service.Problem; return $plan }
    $switch = Get-DFSetupCommandSwitch -Tool $Tool -Entry $entry -Repair:($null -ne $Repair)
    $plan.Notes = [string[]]@(@($place.Notes) + @($deploy.Notes) + @($git.Notes) + @($desktop.Notes) + @($service.Notes) | Where-Object { $_ })
    $plan.Remarks = [string[]]@(@($deploy.Remarks) + @($role.Remarks) | Where-Object { $_ })
    $plan.Newer = $deploy.Newer
    $plan.Download = $configure.Download
    $plan.Steps = [object[]]@(@($place.Steps) + @($deploy.Steps) + @($configure.Steps) + @($git.Steps) + @($role.Steps) + @($desktop.Steps) + @($service.Steps) + @($switch.Steps) | Where-Object { $_ })
    if ($null -ne $Repair) { $plan.Steps = [object[]]@(Select-DFRepairStep -Step $plan.Steps -Repair $Repair -Entry $entry) }
    $unlisted = Find-DFUnlistedProgramFolder -Tool $Tool
    if ($unlisted -ne "$($entry['programFolder'])") { $plan.Folder = $unlisted }
    # A failed setup with no steps left still has to be recorded as ready. So has a tool that goes over to another installation.
    $plan.Unrecorded = $place.Unrecorded -or $deploy.Unrecorded -or $configure.Unrecorded -or $role.Unrecorded -or $switch.Unrecorded -or $forgets -or $entry['state'] -in 'not-set-up', 'needs-adoption' -or [bool]$unlisted
    $plan.Done = -not $plan.Steps.Count -and -not $plan.Unrecorded
    $plan
}

function Select-DFRepairStep {
    <#
    .SYNOPSIS
        The steps that put the given pieces back.
    .DESCRIPTION
        A file that belongs beside a program that moved gets another path. It
        is matched by its name then, so one you had deleted stays gone.
    .PARAMETER Step
        The plan's steps.
    .PARAMETER Repair
        The pieces to put back.
    .PARAMETER Entry
        The tool's entry, without those pieces.
    .OUTPUTS
        New-DFSetupStep's objects.
    #>
    [CmdletBinding()]
    param([AllowEmptyCollection()][object[]]$Step, [Parameter(Mandatory)][object[]]$Repair, [Parameter(Mandatory)][System.Collections.IDictionary]$Entry)
    $kept = @($Entry['artifacts'] | Where-Object { $_ -and $_['type'] -eq 'deployed' } | ForEach-Object { $_['path'] })
    $names = @($Repair | Where-Object Type -eq 'deployed' | ForEach-Object { Split-Path $_.Key -Leaf })
    foreach ($item in $Step) {
        if ($item.Action -in 'Link', 'GitConfig', 'GitRole', 'DesktopVariable', 'DesktopPath') { if ($item.Path -in $Repair.Key) { $item } }
        elseif ($item.Action -eq 'Deploy' -and $item.Path -notin $kept -and (Split-Path $item.Path -Leaf) -in $names) { $item }
    }
}

function New-DFSetupStep {
    <#
    .SYNOPSIS
        One step of a setup plan.
    .PARAMETER Action
        Unlink, Aside, Link, Folder, Deploy, Seed, SetupScript, GitConfig, GitRole, DesktopVariable, DesktopPath, Service or CommandSwitch.
    .PARAMETER Path
        What the step creates, renames or runs; the name of a desktop variable, git setting, service or commands.
    .PARAMETER Target
        What a link points to, or pointed to; the value of a desktop variable or git setting.
    .PARAMETER Text
        What a script, GitRole, Service or CommandSwitch step changes, one line each; what to know about a desktop setting; what a deployed file is, with {name} for its name.
    .OUTPUTS
        pscustomobject: Action, Path, Target, Text.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Creates an in-memory object.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][ValidateSet('Unlink', 'Aside', 'Link', 'Folder', 'Deploy', 'Seed', 'SetupScript', 'GitConfig', 'GitRole', 'DesktopVariable', 'DesktopPath', 'Service', 'CommandSwitch')][string]$Action,
        [Parameter(Mandatory)][string]$Path,
        [string]$Target,
        [AllowEmptyCollection()][string[]]$Text = @()
    )
    [pscustomobject]@{ Action = $Action; Path = $Path; Target = $Target; Text = $Text }
}

function Get-DFSetupPlacement {
    <#
    .SYNOPSIS
        The Place steps: links to remove, copies to set aside, links to make and folders to create.
    .PARAMETER Tool
        A normalized tool record.
    .PARAMETER Entry
        Its machine record entry; empty when it has none.
    .PARAMETER Choice
        Get-DFToolSetupPlan's Choice.
    .OUTPUTS
        pscustomobject: Steps, Question, Links, InPlace, Unseen, OwnFolder, Notes, Unrecorded, Problem.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][pscustomobject]$Tool,
        [Parameter(Mandatory)][System.Collections.IDictionary]$Entry,
        [string]$Choice
    )
    $place = [pscustomobject]@{ Steps = [object[]]@(); Question = @(); Links = @(); InPlace = @(); Unseen = @(); OwnFolder = ''; Notes = @(); Unrecorded = $false; Problem = '' }
    $owned = Get-DFEntryOwnership -Entry $Entry
    if ($Tool.xdg?.folderCheck) {
        # Another copy than the one that was set up has to answer for itself.
        if ($owned -and $Entry['state'] -ne 'needs-adoption') { $place.OwnFolder = "$(Get-DFOwnFolder -Entry $Entry)" }
        else {
            $program = Get-DFProgramFolder -Tool $Tool
            # A copy that can't be used counts as not installed: this plan is for the one to come.
            if ($program.Status -eq 'Unknown') { $place.Problem = Get-DFProgramFolderProblem -Tool $Tool -Found $program; return $place }
            if ($owned -and $program.Folder) {
                $place.Problem = "the copy that's here always uses $(Format-DFHomePath $program.Folder), and your settings are in $(Format-DFHomePath $Entry['locations'][$Tool.xdg.folderCheck.variable]['path'])"
                return $place
            }
            $place.OwnFolder = $program.Folder
            if ($place.OwnFolder) { $place.Notes = @("the folder this copy of $($Tool.name) always uses: $(Format-DFHomePath $place.OwnFolder)") }
        }
        # Nothing to place: the program keeps its files where it does.
        if ($place.OwnFolder) { $place.Unrecorded = -not $owned; return $place }
    }
    $steps = [System.Collections.Generic.List[object]]::new()
    $aside = @()
    if ($owned) {
        if ($owned.how -eq 'linked') { $place.Links = @($owned.links) }
        foreach ($link in @($Entry['unlink'] | Where-Object { $_ })) { $steps.Add((New-DFSetupStep -Action Unlink -Path $link.Path -Target $link.Target)) }
        $lost = @($Entry['lost'] | Where-Object { $_ })
        if ($lost) { $place.Problem = "$(Format-DFHomePath $lost[0].Path) is a link to $(Format-DFHomePath $lost[0].Target), which is gone, and DotForge didn't note that it made the link. Delete the link, then run it again"; return $place }
        # Recorded but never made: it waited for Developer Mode, or failed.
        $toLink = @($place.Links | Where-Object { -not $_.made })
    } else {
        $found = @((Find-DFToolConflict -Tool $Tool -Ownership @{} -Written (Get-DFEnvState).Written).Conflicts)
        if ($found -and -not $Choice) { $place.Question = $found; return $place }
        $both = @($found | Where-Object Action -eq 'Conflict')
        # KeepXdg settles only the places where both hold data; an empty XDG place is linked either way.
        $toLink = if ($Choice -eq 'KeepXdg') { @($found | Where-Object Action -eq 'Link') } else { $found }
        if ($Choice -eq 'KeepXdg') {
            $place.Problem = @(Get-DFKeepXdgProblem -Conflicts $both) -join '; '
            if ($place.Problem) { return $place }
        }
        $aside = if ($Choice -eq 'KeepXdg') { @($both | ForEach-Object { $_.OldPaths }) } else { @($both | ForEach-Object { $_.Target }) }
        foreach ($path in $aside | Select-Object -Unique) { $steps.Add((New-DFSetupStep -Action Aside -Path $path)) }
        $toLink = @(foreach ($item in $toLink) { [pscustomobject]@{ key = $item.Key; path = $item.Target; target = $item.Existing; made = $false } })
        $place.Links = $toLink
        $place.Unrecorded = [bool]@(Get-DFToolRelocation -Tool $Tool).Count
    }
    $place.InPlace = @(Get-DFSetupInPlace -Tool $Tool -Entry $Entry -Links $place.Links -Aside $aside)
    if ($place.InPlace | Where-Object { -not $Entry['locations'] -or -not $Entry['locations'][$_.key] -or $Entry['locations'][$_.key]['how'] -ne 'inPlace' }) { $place.Unrecorded = $true }
    foreach ($link in $toLink) {
        # A link of yours that leads there already does the same. It stays yours.
        if ((Get-DFToolLinkTarget -Path $link.path) -eq (ConvertTo-DFPath $link.target)) { continue }
        if (Test-DFPathInLink -Path $link.path -Links $place.InPlace) { $place.Notes += "$(Format-DFHomePath $link.target) where it is" }
        elseif (Test-DFLinkWaiting -Path $link.path -Target $link.target) {
            $hides = @(Get-DFHidingVariable -Tool $Tool -Path $link.path | Where-Object { $_.Name -notin $place.Links.key })
            $uses = if ($hides) { $hides[0].Path } elseif (Test-DFLooksOnlyInXdg -Tool $Tool -Key $link.key) { $link.path }
            if ($uses) { $place.Unseen += $link.path }
            $place.Notes += "$(Format-DFHomePath $link.target) where it is$(if ($uses) { ", but $($Tool.name) doesn't see it, because it uses $(Format-DFHomePath $uses)" }). A link to it needs Developer Mode"
        }
        else { $steps.Add((New-DFSetupStep -Action Link -Path $link.path -Target $link.target)) }
    }
    if ($Tool.xdg -and $Tool.xdg.method -eq 'env') {
        foreach ($folder in @($Tool.xdg.dirs | Where-Object { $_ })) {
            $path = ConvertTo-DFPath (Expand-DFXdgPath $folder)
            if ((Test-DFPathInLink -Path $path -Links (@($place.Links) + @($place.InPlace))) -or ((Test-Path -LiteralPath $path) -and $path -notin @($Entry['unlink'] | ForEach-Object { ${_}?.Path }))) { continue }
            $steps.Add((New-DFSetupStep -Action Folder -Path $path))
        }
    }
    $place.Steps = $steps.ToArray()
    $place
}

function Get-DFSetupScriptPath {
    <#
    .SYNOPSIS
        A tool's setup script, or nothing when it has none.
    .PARAMETER Tool
        A normalized tool record.
    .PARAMETER ToolsPath
        The folder of a record that has none of its own.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [string]$ToolsPath)
    $folder = Get-DFToolFolder -Tool $Tool -Default $ToolsPath
    if (-not $folder) { return }
    $path = Join-Path $folder "$($Tool.name).setup.ps1"
    if (Test-Path -LiteralPath $path -PathType Leaf) { $path }
}

function Get-DFSetupConfiguration {
    <#
    .SYNOPSIS
        The Configure steps: default config files to copy, and the setup script.
    .DESCRIPTION
        None for a tool in SkipSetup. A script runs once. A default config file
        is offered when it was never recorded and its destination is free, so
        one added by a newer DotForge is found on a tool that is already set up.
    .PARAMETER Tool
        A normalized tool record.
    .PARAMETER Entry
        Its machine record entry; empty when it has none.
    .PARAMETER Links
        The tool's links: nothing is copied into linked data.
    .PARAMETER ToolsPath
        The folder of a record that has none of its own.
    .OUTPUTS
        pscustomobject: Steps, Unrecorded, Download.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][pscustomobject]$Tool,
        [Parameter(Mandatory)][System.Collections.IDictionary]$Entry,
        [AllowEmptyCollection()][object[]]$Links = @(),
        [string]$ToolsPath
    )
    $result = [pscustomobject]@{ Steps = [object[]]@(); Unrecorded = $false; Download = '' }
    if ($Tool.name -in @(Get-DFConfig SkipSetup)) { return $result }
    $steps = [System.Collections.Generic.List[object]]::new()
    $recorded = @($Entry['artifacts'] | Where-Object { $_ -and $_['type'] -eq 'seed' } | ForEach-Object { $_['path'] })
    $seeds = @(if ($Tool.setup -and $Tool.setup.seed) { $Tool.setup.seed.PSObject.Properties.Name })
    foreach ($template in $seeds) {
        $path = ConvertTo-DFPath (Expand-DFXdgPath $template)
        if ($path -in $recorded -or (Test-DFPathInLink -Path $path -Links $Links) -or (Test-Path -LiteralPath $path)) { continue }
        $steps.Add((New-DFSetupStep -Action Seed -Path $path))
    }
    $script = Get-DFSetupScriptPath -Tool $Tool -ToolsPath $ToolsPath
    $notes = @(if ($Tool.setup) { $Tool.setup.notes | Where-Object { $_ } })
    if (-not $Entry['setupAt']) {
        $changes = if ($Tool.setup -and $null -ne $Tool.setup.changes) { @($Tool.setup.changes) } else { @("runs its setup script, $script") }
        # What the script does only for a program that this run installs.
        $onInstall = @(if ($Tool.setup) { $Tool.setup.installChanges | Where-Object { $_ } })
        if ($onInstall -and ($Entry['undo']?['installed'] -or -not (Test-DFToolInstalled -Tool $Tool))) { $changes = @($changes) + $onInstall }
        if ($script) { $result.Download = "$(Get-DFSetupDownload -Tool $Tool -Links $Links)" }
        if ($result.Download) { $changes = @($changes) + "downloads $($result.Download)" }
        if ($script -and $changes.Count) { $steps.Add((New-DFSetupStep -Action SetupScript -Path $script -Text $changes)) }
        $result.Unrecorded = [bool]$script -or $seeds.Count -or $notes.Count
    }
    $result.Steps = $steps.ToArray()
    $result
}
