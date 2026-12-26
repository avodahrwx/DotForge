#Requires -Version 7.2

# Whether this session has already warned that the machine record can't be read.
$script:DFMachineRecordWarned = $false

function Write-DFMachineRecordWarning {
    <#
    .SYNOPSIS
        Warns, once per session, that the machine record can't be read and what doesn't happen until it can.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param()
    if ($script:DFMachineRecordWarned) { return }
    $script:DFMachineRecordWarned = $true
    Write-Warning "DotForge: $(Get-DFMachineRecordError). Until then no setup runs and nothing is linked or recorded. Fix the file, or delete it to set every tool up again."
}

function Read-DFToolSetupState {
    <#
    .SYNOPSIS
        Reads which tools' one-time setup ran, from the machine record, or $null when it can't be read.
    .DESCRIPTION
        $null and not an empty object, so a caller that decides whether to run
        setup never takes a damaged record for a new machine. Never throws.
    .OUTPUTS
        [PSCustomObject] keyed by tool name; each value has .ranAt, .actions
        (object[]) and .notes. $null when the record can't be read.
    #>
    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    param()
    $tools = (Get-DFMachineRecordState).Tools
    if ($null -eq $tools) { return $null }
    $setups = [ordered]@{}
    foreach ($name in $tools.Keys) {
        $setup = Get-DFEntrySetup -Entry $tools[$name]
        if ($setup) { $setups[$name] = $setup }
    }
    [PSCustomObject]$setups
}

function Get-DFToolSetupState {
    <#
    .SYNOPSIS
        Reads the persisted one-time tool-setup state for display: a file that can't be used counts as empty.
    .DESCRIPTION
        For callers that only show what setup did. One that decides whether to
        run setup calls Read-DFToolSetupState and handles $null. See docs/superpowers/specs/2026-09-04-tool-setup-lifecycle-design.md.
    .OUTPUTS
        [PSCustomObject] keyed by tool name; an empty object when nothing is recorded.
    #>
    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    param()
    (Read-DFToolSetupState) ?? [PSCustomObject]@{}
}

function Test-DFToolSetupPending {
    <#
    .SYNOPSIS
        Whether a tool's one-time setup still has to run; warns once per session when the record can't be read.
    .PARAMETER Name
        The tool.
    .OUTPUTS
        System.Boolean. $false when the record can't be read: setup that may have run is never repeated.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][string]$Name)
    # The entry itself, not Read-DFToolSetupState's whole view: a load asks once per tool.
    $tools = (Get-DFMachineRecordState).Tools
    if ($null -ne $tools) { return -not ($tools.ContainsKey($Name) -and $tools[$Name]['setupAt']) }
    Write-DFMachineRecordWarning
    $false
}

function Clear-DFToolSetupState {
    <#
    .SYNOPSIS
        Forgets that one tool's one-time setup ran, so it runs again on its next activation.
    .PARAMETER Name
        The tool.
    .OUTPUTS
        None. Throws, and writes nothing, when the machine record can't be read.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Name)
    Update-DFMachineRecord {
        param([hashtable]$Tools)
        if ($Tools.ContainsKey($Name)) { Set-DFEntrySetup -Entry $Tools[$Name] -Setup $null }
    }
}
