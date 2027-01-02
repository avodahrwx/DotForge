#Requires -Version 7.2

# Whether this shell has read how a status looks on screen (Setup/DFToolStatus.format.ps1xml).
$script:DFStatusLook = @{ Read = $false }

function Get-DFToolStatus {
    <#
    .SYNOPSIS
        Shows your tools: what this shell did with each, what is installed, and what a new shell will load.
    .DESCRIPTION
        Without a filter, lists the tools this shell was asked to load, and
        what came of it. With one of the filters from -Installed to -All, it
        looks at every tool DotForge knows. Several filters together narrow the
        list. With names, it shows those tools, asked for or not.

        It only looks: it loads nothing, runs no package manager, and changes
        nothing on the PC or in this shell.

        State is what this shell did with the tool:
            Active       loaded
            Inactive     this shell wasn't asked to load it
            Missing      not installed
            NotSetUp     installed, but not set up, or its setup failed and was
                         undone; Detail names the command
            Blocked      installed, but a tool it requires isn't active
            Failed       its activation threw an error
            Excluded     left out, by ExcludeTools for example
            Skipped      you told DotForge to leave it alone
            NeedsAdoption  the installation it used was uninstalled, and another
                         one is here: Initialize-DFTool <name> adopts that one
            Released     you released it, so it doesn't load by itself

        Five facts stand beside it. Each is $true, $false, or $null when it
        can't be known; the screen shows Yes, No and ?, and Detail says why:
            Installed    its program or module is on this PC
            Available    this shell can find it
            Managed      DotForge manages it on this PC, whoever installed it
            Enabled      a new shell will ask for it, by your config as it is now
            Loaded       this shell loaded it

        The other properties:
            RequestedBy  why this shell was asked for it: Tools, a +group,
                         Install-DFTool, Register-DFTool, or the tool that
                         requires or needs it
            Reasons      every reason a new shell has to ask for it
            Roles        roles it won in this shell, e.g. prompt
            Source       where DotForge installed it from. Empty means that
                         DotForge has no record of installing it
            Path         its program, or the module's folder
            Installations  each installation of it that was found, as the
                         objects that -Installations returns
            NeedsAction  for a loaded tool that isn't usable yet, what is missing
                         and how to fix it (also in Detail); otherwise empty
            Detail       what else there is to say, and what to do next
    .PARAMETER Name
        Only these tools, by name or as a +group. One name shows everything
        about that tool.
    .PARAMETER Installed
        Only tools that are on this PC.
    .PARAMETER Managed
        Only tools that DotForge set up here.
    .PARAMETER Unmanaged
        Only tools that DotForge doesn't manage here, for whatever reason.
    .PARAMETER Adoptable
        Only tools that are on this PC and that you could adopt: DotForge
        doesn't manage them, and you neither released nor skipped them.
    .PARAMETER Released
        Only tools that you released, and what you can do about each.
    .PARAMETER Enabled
        Only tools that a new shell will ask for.
    .PARAMETER Loaded
        Only tools that this shell loaded.
    .PARAMETER All
        Every tool DotForge knows.
    .PARAMETER Installations
        Returns a row for each installation that was found, instead of one for
        each tool. Names and filters say of which tools; without any it's all
        of them. In use is the one DotForge uses; "this shell" is the one that
        this shell finds, when that's another one. Via is the package manager
        that looks after it: empty when none does, and ? when that isn't known
        without asking one.

        These rows are for looking. Commands work on tools, so each of them
        rejects such a row, piped or as an argument, and does nothing. A name
        you take out yourself, as in (Get-DFToolStatus curl -Installations).Tool,
        is the tool's name like any other, and a command works on the tool.
    .PARAMETER Multiple
        Only tools that are on this PC more than once. Another product that has
        a program of the same name doesn't count.
    .PARAMETER Missing
        Only tools this shell was asked for that aren't installed.
    .PARAMETER Failed
        Only tools that failed to load.
    .PARAMETER NotSetUp
        Only installed tools that weren't loaded because they aren't set up.
    .PARAMETER NeedsAction
        Only loaded tools that aren't usable yet.
    .EXAMPLE
        Get-DFToolStatus

        Lists every tool this shell was asked for and what happened to it.
    .EXAMPLE
        Get-DFToolStatus -Adoptable

        Lists the tools you already have that DotForge could manage. A good start on a PC that isn't new; Initialize-DFTool adopts them.
    .EXAMPLE
        Get-DFToolStatus bat

        Shows everything about bat: where it is, whether a new shell loads it, and why.
    .EXAMPLE
        Get-DFToolStatus -Missing

        Lists the requested tools that aren't installed; Install-DFTool -Missing installs them.
    .EXAMPLE
        Get-DFToolStatus -NotSetUp

        Lists the tools your config asks for that are installed and not set up; Initialize-DFTool -Requested sets them up.
    .EXAMPLE
        Get-DFToolStatus -Released

        Lists the tools you released, and how to adopt one again.
    .EXAMPLE
        Get-DFToolStatus -Multiple -Installations

        Lists the tools that are here more than once, with every installation that was found, where it's from and which one is in use.
    .EXAMPLE
        Get-DFToolStatus -Installations | Where-Object Via -eq 'scoop'

        Lists the installations that scoop looks after, whoever installed them.
    .OUTPUTS
        DotForge.ToolStatus objects, or DotForge.Installation objects with -Installations. They're copies: changing one changes nothing in this shell. To make JSON of them, use ConvertTo-Json -Depth 4.
    .LINK
        https://github.com/avodahrwx/DotForge/blob/main/docs/guide/getting-started.md
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Position = 0)][string[]]$Name,
        [switch]$Installed,
        [switch]$Managed,
        [switch]$Unmanaged,
        [switch]$Adoptable,
        [switch]$Released,
        [switch]$Enabled,
        [switch]$Loaded,
        [switch]$All,
        [switch]$Installations,
        [switch]$Multiple,
        [switch]$Missing,
        [switch]$Failed,
        [switch]$NotSetUp,
        [switch]$NeedsAction
    )
    $refusal = Get-DFInputRefusal -Invocation $MyInvocation -Name $Name
    if ($refusal) { Write-Error $refusal; return }
    $byFact = $Installed -or $Managed -or $Unmanaged -or $Adoptable -or $Released -or $Enabled -or $Loaded -or $Multiple -or ($Installations -and -not $All)
    $wide = $byFact -or $All
    # These four are about what a load did, so they only ever name this shell's tools.
    $states = @(if ($Missing) { 'Missing' } if ($Failed) { 'Failed' } if ($NotSetUp) { 'NotSetUp' })
    $onlySession = $states -or $NeedsAction
    if (-not $script:DFSessionStatus -and ($onlySession -or -not ($wide -or $Name))) {
        if ($script:DFConfigProblem) { Write-Warning (Format-DFConfigProblem -Problem $script:DFConfigProblem -Result 'nothing was loaded' -Then 'open a new shell') }
        else { Write-Warning 'DotForge: no session yet. Start-DFSession configures the tools your config file (~/.config/dotforge/config.psd1) requests. Get-DFToolStatus -Installed shows what is on this PC.' }
        return
    }
    foreach ($setupFile in Get-DFSetupFile -Name DFProgramCopy, DFProgramNote, DFPackageFolder, DFInstallation, DFInstallationFact, DFToolInventory, DFSetupDownload, DFNextShell, DFProfileUse, DFToolStatusView) { . $setupFile }
    # Looking changes no file, and a script that gets the rows may change the record: so all of them are worked out first.
    $result = @(Invoke-DFWithRecordAsIs -Do {
        $lookup = New-DFStatusLookup
        Write-DFStatusWarning -Lookup $lookup
        $names = if ($Name) { @(Resolve-DFStatusName -Name $Name -Lookup $lookup) } elseif ($wide) { @($lookup.ToolDb.Keys | Sort-Object) } else { @($script:DFSessionStatus.Keys) }

        # What's cheap to know narrows the list first.
        $rows = @(foreach ($item in $names) {
            if ($onlySession -and -not $script:DFSessionStatus.Contains($item)) { continue }
            $row = New-DFStatusRow -Name $item -Lookup $lookup
            if (@($states | Where-Object { $_ -ne $row.State })) { continue }
            if (($Managed -and -not $row.Managed) -or ($Unmanaged -and $row.Managed -ne $false) -or ($Enabled -and -not $row.Enabled) -or ($Loaded -and -not $row.Loaded)) { continue }
            if ($Released -and -not (Test-DFReleasedEntry -Entry $lookup.Entries?[$item])) { continue }
            # A way of installing (script, windows) isn't a tool you'd look for.
            if ($byFact -and -not $Name -and -not $row.Enabled -and -not $row.Loaded -and $row.State -eq 'Inactive' -and $lookup.ToolDb[$item].installerOnly) { continue }
            $row
        })
        $why = Add-DFStatusProgram -Row $rows -Lookup $lookup
        if ($Installed) { $rows = @($rows | Where-Object { $_.Installed }) }
        if ($Adoptable) { $rows = @($rows | Where-Object { Test-DFStatusAdoptable -Row $_ -Lookup $lookup }) }
        $found = Add-DFStatusInstallation -Row $rows -Lookup $lookup
        if ($Multiple) { $rows = @($rows | Where-Object { $found.Several.Contains($_.Name) }) }
        if ($Installations -or $Multiple) { Write-DFInstallationWarning -Found $found -Row @(if ($Name) { $rows }) -Why $why -None:$Installations }
        Add-DFInstallHint -Status @($rows | Where-Object { -not $_.Installed })
        Add-DFSetupNoteDetail -Status $rows
        Update-DFToolCheckStatus -Status $rows
        Add-DFToolStatusNote -Status $rows

        Read-DFStatusLook
        $look = if (@($names).Count -eq 1 -and $Name) { 'Single' } elseif ($wide -or $Name) { 'Facts' } else { 'Short' }
        foreach ($row in $rows) {
            if ($NeedsAction -and -not $row.NeedsAction) { continue }
            if ($Installations) { $row.Installations; continue }
            if ($Multiple) { Add-DFToolStatusDetail -Status $row -Text "$(@($row.Installations | Where-Object { -not $_.OtherProduct }).Count) installations found" }
            foreach ($line in Get-DFStatusLine -Row $row -Lookup $lookup -Why $why[$row.Name] -Single:($look -eq 'Single') -Released:$Released) { Add-DFToolStatusDetail -Status $row -Text $line }
            if ($look -eq 'Single' -and $row.Installed) { foreach ($line in $found.Why[$row.Name]) { Add-DFToolStatusDetail -Status $row -Text $line } }
            Set-DFStatusLook -Row $row -Look $look
            $row
        }
    })
    $result
}
