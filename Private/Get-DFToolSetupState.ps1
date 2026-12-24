#Requires -Version 7.2

function Get-DFToolSetupStatePath {
    <#
    .SYNOPSIS
        Returns the persisted tool-setup state file path.
    .DESCRIPTION
        Centralizes the XDG state location shared by Get-DFToolSetupState and
        Complete-DFToolSetup.
    .OUTPUTS
        System.String — $XDG_STATE_HOME\dotforge\setup-state.json.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()

    Join-Path (Get-DFXdgPath State) 'dotforge' 'setup-state.json'
}

# Whether this session has already warned that the setup record can't be read.
$script:DFSetupStateWarned = $false

function Get-DFToolSetupStateError {
    <#
    .SYNOPSIS
        The message for a setup record that can't be read: one wording for the warning and the errors.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()
    "$(Get-DFToolSetupStatePath) can't be read, so DotForge can't tell which tools' one-time setup already ran. Fix the file, or delete it to run every setup again"
}

function Read-DFToolSetupState {
    <#
    .SYNOPSIS
        Reads the persisted one-time tool-setup state, or $null when the file can't be used.
    .DESCRIPTION
        A missing file is an empty object: no tool has run setup. A file that
        can't be read (in use, no access), is empty or holds no JSON object
        returns $null, so a caller that decides whether to run setup, or that
        writes the file, never takes a damaged record for a new machine.
        Never throws.
    .OUTPUTS
        [PSCustomObject] keyed by tool name; each value has .ranAt (string),
        .actions (object[]) and .notes. $null when the file can't be used.
    #>
    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    param()

    $stateFile = Get-DFToolSetupStatePath
    if (-not (Test-Path -LiteralPath $stateFile -PathType Leaf)) { return [PSCustomObject]@{} }
    try {
        $state = Get-Content -LiteralPath $stateFile -Raw -ErrorAction Stop | ConvertFrom-Json -NoEnumerate -ErrorAction Stop
        if ($state -isnot [System.Management.Automation.PSCustomObject]) { throw 'it holds no JSON object' }
        $state
    } catch {
        Write-Verbose "DotForge: $stateFile can't be read: $($_.Exception.Message)"
        $null
    }
}

function Get-DFToolSetupState {
    <#
    .SYNOPSIS
        Reads the persisted one-time tool-setup state for display: a file that can't be used counts as empty.
    .DESCRIPTION
        For callers that only show what setup did. One that decides whether to
        run setup, or that writes the file, calls Read-DFToolSetupState and
        handles $null. See docs/superpowers/specs/2026-09-04-tool-setup-lifecycle-design.md.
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
    $state = Read-DFToolSetupState
    if ($null -ne $state) { return -not $state.PSObject.Properties[$Name] }
    if (-not $script:DFSetupStateWarned) {
        $script:DFSetupStateWarned = $true
        Write-Warning "DotForge: $(Get-DFToolSetupStateError). No setup runs until then."
    }
    $false
}

function Clear-DFToolSetupState {
    <#
    .SYNOPSIS
        Forgets that one tool's one-time setup ran, so it runs again on its next activation.
    .PARAMETER Name
        The tool.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Name)
    $state = Read-DFToolSetupState
    if ($null -eq $state) { throw "DotForge: $(Get-DFToolSetupStateError)." }
    if (-not $state.PSObject.Properties[$Name]) { return }
    $state.PSObject.Properties.Remove($Name)
    Write-DFFileAtomic -Path (Get-DFToolSetupStatePath) -Value ($state | ConvertTo-Json -Depth 10)
}
