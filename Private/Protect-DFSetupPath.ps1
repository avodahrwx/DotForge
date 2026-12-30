#Requires -Version 7.2

# The tool whose setup script Install-DFTool is running, so what the script changes can be undone.
$script:DFSetupScriptTool = ''

function Set-DFSetupScriptTool {
    <#
    .SYNOPSIS
        Says whose setup script Install-DFTool runs now, for Protect-DFSetupPath.
    .PARAMETER Name
        The tool; empty when the script is done.
    .OUTPUTS
        None.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Changes only session state.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][AllowEmptyString()][string]$Name)
    $script:DFSetupScriptTool = $Name
}

function Protect-DFSetupPath {
    <#
    .SYNOPSIS
        For a setup script: call it before creating or changing a file or folder, so a setup that fails can put it back.
    .DESCRIPTION
        Keeps a copy of what is there. Does nothing outside Install-DFTool.
    .PARAMETER Path
        The files or folders the script is about to create or change.
    .OUTPUTS
        None. Throws when the copy can't be made: the script must not go on then.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string[]]$Path)
    if (-not $script:DFSetupScriptTool) { return }
    Add-DFSetupUndoStep -Name $script:DFSetupScriptTool -Step @($Path | ForEach-Object { New-DFSetupUndoStep -Kind path -Path $_ -Tool $script:DFSetupScriptTool })
}
