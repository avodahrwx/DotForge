#Requires -Version 7.2

function Get-DFToolLocation {
    <#
    .SYNOPSIS
        Where a tool keeps something, by the variable that names it (CARGO_HOME): the one way a companion or setup script finds it.
    .DESCRIPTION
        The variable, when it's set (by you or by DotForge); else the folder
        the machine record says the tool was set up with; else the XDG default
        in the tool's record. A ready tool can lack its variable: when DotForge
        links to your existing data, it leaves the variable unset.
    .PARAMETER Name
        The tool.
    .PARAMETER Key
        One of its xdg.vars.
    .OUTPUTS
        System.String; nothing when the tool has no such variable.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Name, [Parameter(Mandatory)][string]$Key)
    $value = [Environment]::GetEnvironmentVariable($Key, 'Process')
    if ($value) { return ConvertTo-DFPath $value }
    $entry = (Get-DFMachineRecordState).Tools?[$Name]
    $recorded = if ($entry -and $entry['locations']) { $entry['locations'][$Key] }
    if ($recorded) { return $recorded['path'] }
    # The record of the tool that runs now, else of one this session loaded.
    $current = Get-Variable -Name DFCurrentTool -ValueOnly -ErrorAction Ignore
    $tool = if ($current -and $current.name -eq $Name) { $current } else { $script:DFSessionToolDb[$Name] }
    $template = if ($tool -and $tool.xdg -and $tool.xdg.vars) { $tool.xdg.vars.PSObject.Properties[$Key]?.Value }
    if ($template) { ConvertTo-DFPath (Expand-DFXdgPath $template) }
}
