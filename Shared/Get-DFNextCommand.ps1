#Requires -Version 7.2

function Get-DFNextCommand {
    <#
    .SYNOPSIS
        The simplest command that does what someone wants in a situation: the one DotForge's messages name.
    .DESCRIPTION
        One table for every message, so that a new shell, the status and a
        summary name the same command for the same thing. Only texts: nothing
        is looked up. Design: E4 in
        docs/superpowers/specs/2027-01-01-set-up-existing-tools-design.md.
    .PARAMETER For
        Missing: not installed. NotSetUp: on this PC, and its setup is open.
        Skipped: left alone, as you chose. NewSteps: DotForge has new setup
        steps, for every tool it manages. NotLoaded: set up, and not loaded in
        this shell.
    .PARAMETER Name
        The tools.
    .PARAMETER Requested
        A new shell asks for these tools, so one short command can stand for several.
    .PARAMETER Download
        Setting it up downloads something, or may have to.
    .PARAMETER Preview
        The command that only shows what would happen.
    .EXAMPLE
        Get-DFNextCommand -For NotSetUp -Name bat, eza -Requested

        Initialize-DFTool -Requested
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][ValidateSet('Missing', 'NotSetUp', 'Skipped', 'NewSteps', 'NotLoaded')][string]$For,
        [AllowEmptyCollection()][string[]]$Name = @(),
        [switch]$Requested,
        [switch]$Download,
        [switch]$Preview
    )
    $names = $Name -join ', '
    $short = $Requested -and $Name.Count -gt 1
    $command = switch ($For) {
        'Missing' { if ($short) { 'Install-DFTool -Missing' } else { "Install-DFTool $names" } }
        # It never downloads; the other command does, when it has to.
        'NotSetUp' { if ($Download) { "Install-DFTool $names" } elseif ($short) { 'Initialize-DFTool -Requested' } else { "Initialize-DFTool $names" } }
        'Skipped' { "Initialize-DFTool $names -Existing Follow" }
        # Some can need something installed, and only this one goes through every tool DotForge manages.
        'NewSteps' { 'Install-DFTool -Pending' }
        'NotLoaded' { "Register-DFTool $names" }
    }
    if ($Preview) { "$command -WhatIf" } else { $command }
}
