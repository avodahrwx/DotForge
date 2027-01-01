#Requires -Version 7.2

# Initialize-DFTool's body. See docs/superpowers/specs/2027-01-01-set-up-existing-tools-design.md.

function Invoke-DFInitializeCommand {
    <#
    .SYNOPSIS
        Adopts tools that are on this PC, with nothing installed or downloaded, and leaves this shell as it was.
    .PARAMETER Name
        Tools and +groups.
    .PARAMETER Requested
        The tools a new shell asks for, instead of names.
    .PARAMETER Existing
        Initialize-DFTool's.
    .PARAMETER UseDefaults
        Initialize-DFTool's.
    .PARAMETER PassThru
        Initialize-DFTool's.
    .PARAMETER SkipConfirm
        -Confirm:$false was passed.
    .PARAMETER ToolsPath
        Tools folder, when not the module's.
    .OUTPUTS
        None, or with PassThru one result row per tool.
    #>
    [CmdletBinding()]
    param(
        [AllowEmptyCollection()][string[]]$Name = @(),
        [switch]$Requested,
        [string]$Existing,
        [switch]$UseDefaults,
        [switch]$PassThru,
        [switch]$SkipConfirm,
        [string]$ToolsPath
    )
    $given = @{ Name = $Name; Requested = $Requested; Existing = $Existing; UseDefaults = $UseDefaults; PassThru = $PassThru; SkipConfirm = $SkipConfirm; MustAsk = $ConfirmPreference -eq 'Low'; ToolsPath = $ToolsPath }
    # -Confirm asks the one question about the plan. Left on, it would ask again for every file DotForge writes.
    $ConfirmPreference = 'None'
    $adopt = { Invoke-DFShellAsItWas { Invoke-DFLocalOnly { Invoke-DFAdoption @given } } }
    # A preview only looks: even reading the record can take an older one over.
    if ($WhatIfPreference) { Invoke-DFWithRecordAsIs -Do $adopt } else { & $adopt }
}

function Invoke-DFAdoption {
    <#
    .SYNOPSIS
        The steps of Invoke-DFInitializeCommand: check, plan, show, ask, carry out, report.
    .PARAMETER Name
        See Invoke-DFInitializeCommand.
    .PARAMETER Requested
        See Invoke-DFInitializeCommand.
    .PARAMETER Existing
        See Invoke-DFInitializeCommand.
    .PARAMETER UseDefaults
        See Invoke-DFInitializeCommand.
    .PARAMETER PassThru
        See Invoke-DFInitializeCommand.
    .PARAMETER SkipConfirm
        See Invoke-DFInitializeCommand.
    .PARAMETER MustAsk
        -Confirm was passed: nothing changes without an answer.
    .PARAMETER ToolsPath
        See Invoke-DFInitializeCommand.
    .OUTPUTS
        See Invoke-DFInitializeCommand.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'Console text of Initialize-DFTool.')]
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [AllowEmptyCollection()][string[]]$Name = @(),
        [switch]$Requested,
        [string]$Existing,
        [switch]$UseDefaults,
        [switch]$PassThru,
        [switch]$SkipConfirm,
        [bool]$MustAsk,
        [string]$ToolsPath
    )
    $pathArgs = if ($ToolsPath) { @{ ToolsPath = $ToolsPath } } else { @{} }
    $problem = Update-DFSessionConfig
    if ($problem -and $problem.Kind -ne 'NoFile') {
        Write-Error (Format-DFConfigProblem -Problem $problem -Result 'nothing was changed' -Then $(if ($script:DFConfigFromFile -or -not $script:DFSessionConfigured) { 'run the command again' } else { 'run Start-DFSession again with them' }) -Sentence)
        return
    }
    Start-DFSetupRun
    if ($null -eq (Get-DFMachineRecordState).Tools) {
        Write-Error "DotForge: $(Get-DFMachineRecordError). Nothing was adopted, because it couldn't be recorded. Fix or delete that file, then try again."
        return
    }
    $db = Import-DFToolDb @pathArgs
    $again = @(Get-DFInterruptedSetup)
    $blocked = @($again | Where-Object Installed | ForEach-Object { $_.Tool }) -join ', '
    if ($blocked) {
        Write-Error "DotForge: nothing was adopted. Installing $blocked was cut off earlier, and putting that back takes a package manager. Run Install-DFTool $blocked first, then try again."
        return
    }
    Restore-DFInterruptedSetup -ToolDb $db @pathArgs
    $null = Get-DFConfigProblem -KnownTools @($db.Keys)   # worked out once, with this call's tools

    $setting = Get-DFExistingDataSetting -KnownTools @($db.Keys)
    $interactive = -not $UseDefaults -and (Test-DFInteractiveHost)
    $canAsk = ($interactive -or $MustAsk) -and -not $SkipConfirm
    $adoption = New-DFAdoption -Name $Name -Requested:$Requested -ToolDb $db -Again @(if ($WhatIfPreference) { $again | ForEach-Object { $_.Tool } }) -CanAsk:$canAsk @pathArgs -Answer @{
        Existing = $Existing; Setting = $setting; UseDefaults = $UseDefaults; Interactive = $interactive -and -not $WhatIfPreference
    }
    if (-not $adoption.Names) {
        $why = if ($Requested) { ": $(if (${script:DFConfigProblem}?.Kind -eq 'NoFile') { 'you have no configuration yet' } else { 'your configuration asks for no tools' }). To adopt tools by name: Initialize-DFTool bat. Get-DFToolStatus -Adoptable lists them" }
        Write-Host "DotForge: there's nothing to adopt$why."
        return
    }
    $released = @(Get-DFReleasedAgain -Run $adoption.Run)
    $question = Get-DFAdoptionQuestion -Item @(Get-DFAdoptionItem -Adoption $adoption) -Released $released
    # With nothing to change, what the report says is all there is, unless DotForge has a newer version of a file it keeps.
    $newer = @($adoption.Run.Decision.Values | Where-Object { ${_}.Plan.Newer })
    if ($question -or $newer -or $WhatIfPreference) { Write-DFAdoptionPlan -Adoption $adoption; Write-Host '' }
    if ($WhatIfPreference) {
        if ($PassThru) { Get-DFAdoptionRest -Adoption $adoption }
        return
    }
    if ($question -and $MustAsk -and -not (Test-DFInteractiveHost)) { Write-Error (Get-DFNobodyToAskText); return }
    # Taking back that you released a tool needs a yes that is typed.
    if ($question -and $canAsk -and (Read-DFInstallChoice -Prompt $question -Options 'y', 'n' -Default $(if ($released) { 'n' } else { 'y' })) -ne 'y') {
        Write-Host 'DotForge: nothing was changed.'
        if ($PassThru) { Get-DFAdoptionRest -Adoption $adoption }
        return
    }
    Confirm-DFReleasedName
    Update-DFAdoption -Adoption $adoption -ToolDb $db -Setting $setting @pathArgs
    $results = @(Invoke-DFAdoptionRun -Adoption $adoption -ToolDb $db @pathArgs) + @(Get-DFAdoptionRest -Adoption $adoption)
    Write-DFAdoptionReport -Adoption $adoption -Result $results -ToolDb $db @pathArgs
    if ($PassThru) { $results }
}
