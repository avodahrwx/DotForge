#Requires -Version 7.2

function Sync-DFTool {
    <#
    .SYNOPSIS
        Makes this PC match your config: installs and sets up what is missing, and offers to remove the tools you deleted from it.
    .DESCRIPTION
        Shows one plan and asks once. The plan has:

          - Every tool in Tools, and what it requires, that isn't installed or
            isn't fully set up, as Install-DFTool would do it.
          - Every tool that was in Tools and that you deleted from it. DotForge
            offers to uninstall one only if DotForge installed it. Any other
            stays installed, and new shells stop loading it. A tool that one
            you keep needs is kept.

        A tool you installed by name (Install-DFTool <name>) is never offered
        for removal, and neither is one in ExcludeTools that is still in Tools.

        With no one to ask, and with -UseDefaults, it only adds. When your
        config file can't be read, it does nothing. When Tools is empty or
        names something DotForge doesn't know, it removes nothing.

        If your session's settings came from the config file, the file is read
        again first, so an edit counts without opening a new shell.
    .PARAMETER UseDefaults
        Don't ask: take the default for every open choice, and remove nothing.
    .PARAMETER PassThru
        Also return one result object per tool (otherwise only the summary
        is printed).
    .PARAMETER ToolsPath
        Tools folder. Default: the module's Tools/.
    .EXAMPLE
        Sync-DFTool -WhatIf

        Shows what differs between your config and this PC. Changes nothing.
    .EXAMPLE
        Sync-DFTool

        After you edited Tools: shows the plan, asks once, then installs, sets up and removes.
    .OUTPUTS
        None. With -PassThru, a PSCustomObject per tool: Tool, Result, Detail. Besides Install-DFTool's results: Removed, NotLoaded and Refused.
    .LINK
        https://github.com/avodahrwx/DotForge/blob/main/docs/guide/getting-started.md
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([pscustomobject])]
    param([switch]$UseDefaults, [switch]$PassThru, [string]$ToolsPath)
    # Into this function's scope: no shell pays for this code until the command runs.
    foreach ($setupFile in Get-DFSetupFile) { . $setupFile }
    try { Update-DFSessionConfig }
    catch { Write-Error "DotForge: $($_.Exception.Message.TrimEnd('.')). Nothing was changed."; return }
    Invoke-DFInstallCommand -Mode Sync -UseDefaults:$UseDefaults -PassThru:$PassThru -ToolsPath $ToolsPath -SkipConfirm:($PSBoundParameters.ContainsKey('Confirm') -and -not $PSBoundParameters['Confirm'])
}
