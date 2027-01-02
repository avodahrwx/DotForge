#Requires -Version 7.2

function Remove-DFTool {
    <#
    .SYNOPSIS
        Removes tools through the package manager each one came from, then lists what DotForge left behind.
    .DESCRIPTION
        Before it asks, it shows which package manager uninstalls which package,
        which installation that is, and the other ones that stay. With -WhatIf
        it shows the same. Only the package is removed.

        It doesn't uninstall anything when it can't tell which of several
        installations the package is, when the package manager lists several
        packages for one program, or when the program is another package's. It
        says why, and how to do it with the package manager. -Force doesn't
        change that. Right before each uninstall it looks again, and stops when
        something isn't what you agreed to.

        Dependents: a tool that another tool on this PC needs, loaded in this
        shell or not (directly, or as the only member of a required role it
        has), is refused, naming the
        dependents, unless they are named too: then they are removed first. -Force removes it anyway. -IncludeDependents follows the
        requires chains and removes the dependents too, dependents first,
        after one confirmation for the whole list.

        Two tools can come from one package (openssh and sshd from Microsoft's
        OpenSSH preview). It is removed only when you name every one of them
        that you use; -Force doesn't change that.

        A package manager that still has packages installed is always refused
        unless you pass -Force, and the packages it installed are never removed
        with it. So is a version manager (fnm, mise), which can't list what it
        installed.

        When another installation of the tool stays, so do DotForge's settings
        for it. If the one that went was the one in use, new shells leave the
        tool out until you adopt the other one with Initialize-DFTool.

        Otherwise it lists what is left: config files DotForge seeded, the
        changes a tool's one-time setup recorded, and the tool's entry in your
        Tools setting (DotForge never edits your profile). The setup record is
        kept, so a reinstall doesn't run setup again. The tool shows as Missing
        in Get-DFToolStatus, and one you installed by name is no longer loaded
        in new shells; its aliases and functions stay until you open a
        new shell.
    .PARAMETER Name
        Tools to remove.
    .PARAMETER Force
        Remove a tool other tools require, or a manager that still has packages.
    .PARAMETER IncludeDependents
        Also remove the active tools that require these, dependents first.
    .PARAMETER ToolsPath
        Tools folder. Default: the module's Tools/.
    .EXAMPLE
        Remove-DFTool -Name glow

        Asks once, removes glow through the manager that installed it, and lists its leftovers.
    .EXAMPLE
        Remove-DFTool -Name fzf -IncludeDependents -WhatIf

        Shows that PSFzf would be removed first, then fzf, without removing anything.
    .OUTPUTS
        PSCustomObject per tool: Tool, Result (Removed, Refused, NotInstalled, Failed, Skipped), Detail.
    .LINK
        https://github.com/avodahrwx/DotForge/blob/main/docs/guide/getting-started.md
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory, Position = 0)][string[]]$Name,
        [switch]$Force,
        [switch]$IncludeDependents,
        [string]$ToolsPath
    )
    $refusal = Get-DFInputRefusal -Invocation $MyInvocation -Name $Name
    if ($refusal) { Write-Error $refusal; return }
    $pathArgs = if ($ToolsPath) { @{ ToolsPath = $ToolsPath } } else { @{} }
    foreach ($setupFile in Get-DFSetupFile) { . $setupFile }
    $db = Import-DFToolDb @pathArgs
    $run = New-DFUninstallRun -Name $Name -ToolDb $db -Force:$Force -IncludeDependents:$IncludeDependents @pathArgs
    $run.Result
    if (-not $run.Order) { return }
    Write-DFUninstallPlan -Plan @($run.Order | ForEach-Object { $run.Plans[$_] } | Where-Object { $_ }) -Gone $run.Gone -Note (Get-DFUninstallNote -Run $run)
    if ($PSCmdlet.ShouldProcess($run.Order -join ', ', 'Remove (in this order)')) { Invoke-DFUninstallRun -Run $run -ToolDb $db -Force:$Force @pathArgs }
}
