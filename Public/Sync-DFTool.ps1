#Requires -Version 7.2

function Sync-DFTool {
    <#
    .SYNOPSIS
        Installs and sets up what your config asks for and this PC doesn't have yet. With -Prune, also offers to uninstall the tools you took out of it.
    .DESCRIPTION
        Shows one plan and asks once. The plan has every tool in Tools, and what
        it requires, that isn't installed or isn't fully set up, as
        Install-DFTool would do it. A tool you took out of Tools stays
        installed (new shells just don't load it), and is named at the end.

        With -Prune, the plan also has the tools you took out. Only one that
        DotForge installed, and that is still that copy, is offered for
        uninstall. One that another tool on this PC needs is kept, and so is a
        package manager that still has packages of its own. A tool you
        installed by name (Install-DFTool <name>) is never offered, and neither
        is one in ExcludeTools that is still in Tools.

        Nothing is ever uninstalled without your answer. With no one to ask,
        and with -UseDefaults or -Confirm:$false, it only adds. Nothing is
        offered either while your config has a mistake in it, even one
        misspelled name, or when Tools names no tool and no group other than
        +manual and +managed.

        If your session's settings came from the config file, the file is read
        again first, so an edit counts without opening a new shell. Without a
        config file, or with one that can't be read, it does nothing.
    .PARAMETER Prune
        Also offer to uninstall the tools you took out of Tools.
    .PARAMETER UseDefaults
        Don't ask: take the default for every open choice, and uninstall nothing.
    .PARAMETER PassThru
        Also return one result object per tool (otherwise only the summary
        is printed).
    .PARAMETER ToolsPath
        Tools folder. Default: the module's Tools/.
    .EXAMPLE
        Sync-DFTool -WhatIf

        Shows what your config asks for that this PC doesn't have. Changes nothing.
    .EXAMPLE
        Sync-DFTool

        After you added to Tools: shows the plan, asks once, then installs and sets up.
    .EXAMPLE
        Sync-DFTool -Prune

        After you took tools out of Tools: also offers to uninstall the ones DotForge installed.
    .OUTPUTS
        None. With -PassThru, a PSCustomObject per tool: Tool, Result, Detail. Besides Install-DFTool's results: Removed and Refused.
    .LINK
        https://github.com/avodahrwx/DotForge/blob/main/docs/guide/getting-started.md
    #>
    [CmdletBinding(SupportsShouldProcess, PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param([switch]$Prune, [switch]$UseDefaults, [switch]$PassThru, [string]$ToolsPath)
    $refusal = Get-DFInputRefusal -Invocation $MyInvocation
    if ($refusal) { Write-Error $refusal; return }
    # Into this function's scope: no shell pays for this code until the command runs.
    foreach ($setupFile in Get-DFSetupFile) { . $setupFile }
    Invoke-DFInstallCommand -Mode Sync -Prune:$Prune -UseDefaults:$UseDefaults -PassThru:$PassThru -ToolsPath $ToolsPath -SkipConfirm:($PSBoundParameters.ContainsKey('Confirm') -and -not $PSBoundParameters['Confirm'])
}
