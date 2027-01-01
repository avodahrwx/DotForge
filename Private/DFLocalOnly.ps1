#Requires -Version 7.2

# While tools are adopted, nothing may be installed or downloaded, whatever a plan said. The code that
# would do it asks here: Invoke-DFManagerCommand, and Request-DFSetupDownload for a setup script.
$script:DFLocalOnly = $false

function Invoke-DFLocalOnly {
    <#
    .SYNOPSIS
        Runs a script block in which DotForge installs, updates, removes and downloads nothing.
    .PARAMETER Script
        What to run.
    .OUTPUTS
        What the script block returns.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][scriptblock]$Script)
    $before = $script:DFLocalOnly
    $script:DFLocalOnly = $true
    try { & $Script } finally { $script:DFLocalOnly = $before }
}

function Test-DFLocalOnly {
    <#
    .SYNOPSIS
        Whether nothing may be installed or downloaded now.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param()
    $script:DFLocalOnly
}
