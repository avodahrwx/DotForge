#Requires -Version 7.2

function Get-DFStatusRequest {
    <#
    .SYNOPSIS
        The tools this session asked for, as request entries, so that a later activation covers them too.
    .OUTPUTS
        pscustomobject per tool: Name, RequestedBy, Excluded.
    #>
    [CmdletBinding()]
    param()
    if (-not $script:DFSessionStatus) { return }
    foreach ($status in @($script:DFSessionStatus.Values)) {
        if ($status.State -ne 'Excluded') { [pscustomobject]@{ Name = $status.Name; RequestedBy = $status.RequestedBy; Excluded = $false } }
    }
}

function Enable-DFToolNeed {
    <#
    .SYNOPSIS
        Loads, in this shell only, the package manager a program is only found with, so that a command can find the program and ask that manager about it.
    .DESCRIPTION
        For a tool a command works on, and that new shells don't load: a
        program from cargo isn't on PATH then, and nor is cargo. Also covers a
        tool without packages of its own, which comes with the one it requires
        (cargo with rustup). Loads only what the machine record has and
        ExcludeTools doesn't name. One that turns out to be gone leaves no
        trace in the session's status.
    .PARAMETER Tool
        The tool record.
    .PARAMETER ToolsPath
        Tools folder. Default: the module's Tools/.
    .OUTPUTS
        System.Boolean: whether there was something to load.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [string]$ToolsPath)
    $pathArgs = if ($ToolsPath) { @{ ToolsPath = $ToolsPath } } else { @{} }
    $names = @(Get-DFToolBringer -Tool $Tool)
    $entries = (Get-DFMachineRecordState).Tools
    $excluded = @(Get-DFExcludedToolNames)
    $names = @($names | Where-Object { ${entries}?[$_] -and $_ -notin $excluded -and -not (Test-DFToolActive $_) } | Select-Object -Unique)
    if (-not $names) { return $false }
    Write-Verbose "DotForge: loading $($names -join ', ') in this shell, to find $($Tool.name)."
    # Loading changes nothing on the PC, so a caller's -WhatIf doesn't apply to it.
    $WhatIfPreference = $false
    $known = @(if ($script:DFSessionStatus) { $script:DFSessionStatus.Keys })
    $request = @(Get-DFStatusRequest | Where-Object { $_.Name -notin $names }) + @($names | ForEach-Object { [pscustomobject]@{ Name = $_; RequestedBy = "needed by $($Tool.name)"; Excluded = $false } })
    $null = Invoke-DFSessionActivation -Request $request @pathArgs 3>$null 6>$null
    foreach ($name in @($script:DFSessionStatus.Keys)) { if ($name -notin $known -and -not (Test-DFToolActive $name)) { $script:DFSessionStatus.Remove($name) } }
    $true
}

function Get-DFToolBringer {
    <#
    .SYNOPSIS
        The tools a program is known to come with, so that it's only on PATH once they have loaded.
    .DESCRIPTION
        The package manager in the machine record (Get-DFToolNeed), and, for a
        tool without packages of its own, the one it requires (cargo with rustup).
    .PARAMETER Tool
        The tool record.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Tool)
    Get-DFToolNeed -Name $Tool.name
    if (-not $Tool.packages -or -not @($Tool.packages.PSObject.Properties).Count) {
        $Tool.requires | ForEach-Object { ConvertFrom-DFToolReference -Reference $_ } | Where-Object Kind -eq 'Tool' | ForEach-Object { $_.Name }
    }
}
