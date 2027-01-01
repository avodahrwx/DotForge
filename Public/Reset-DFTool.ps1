#Requires -Version 7.2

function Reset-DFTool {
    <#
    .SYNOPSIS
        Releases tools: DotForge stops managing them. The programs, your settings and your data stay.
    .DESCRIPTION
        The programs stay installed, and every file of yours stays where it is.
        DotForge undoes only what it knows it made, that you didn't change, and
        that nothing else needs: a line in your git settings, a theme file, a
        link to a file. Everything else stays, and the plan says why.

        Some programs only find your settings because DotForge tells them where
        they are. For those you get a line for your PowerShell profile. The
        instructions are on the screen, and saved as a page in your home folder
        (dotforge-released-<date>.md), which is still there when you have
        uninstalled DotForge.

        The plan is shown first, and confirmed once, also for many tools. With
        -WhatIf you only see the plan. What is loaded in this shell stays
        loaded.

        A released tool doesn't come back by itself: new shells leave it out,
        also when your config still asks for it, until you adopt it again with
        Initialize-DFTool. Get-DFToolStatus -Released lists the tools you
        released, with what stayed and how to use their settings.

        A tool that another managed tool needs isn't released, unless you name
        both. It never installs, updates or uninstalls anything. To uninstall a
        tool, use Remove-DFTool.
    .PARAMETER Name
        Tools (and +groups) to release. +managed stands for every tool DotForge
        manages.
    .PARAMETER InputObject
        Names, or objects that stand for a tool, from the pipeline: what
        Get-DFToolStatus or Get-DFTool returns, or objects of your own with a
        Name. Only the name is used. Anything else, such as a file, stops the
        command before it does anything.
    .PARAMETER PassThru
        Also return one result object per tool (otherwise only the summary
        is printed). With -WhatIf, only for the tools that would be left alone.
    .PARAMETER ToolsPath
        Tools folder. Default: the module's Tools/.
    .EXAMPLE
        Reset-DFTool bat -WhatIf

        Shows what releasing bat would change, and what it needs afterwards.
    .EXAMPLE
        Reset-DFTool bat, delta

        Releases both. They stay installed.
    .EXAMPLE
        Reset-DFTool +managed

        Releases every tool, for example before you uninstall DotForge.
    .OUTPUTS
        None, or with -PassThru PSCustomObject. One per tool: Tool, Result (Released, NotManaged, Needed or Failed), Detail, Lines.
        Needed: another managed tool needs it, so it stays managed. Lines: what to add to your PowerShell profile for it.
    .LINK
        https://github.com/avodahrwx/DotForge/blob/main/docs/guide/getting-started.md
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSShouldProcess', '', Justification = 'Invoke-DFRelease asks once for the whole plan, and stops after it with -WhatIf.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'An answer to the person who ran the command, not output for a script.')]
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Position = 0)][AllowNull()][object[]]$Name,
        [Parameter(ValueFromPipeline)][AllowNull()][object]$InputObject,
        [switch]$PassThru,
        [string]$ToolsPath
    )
    begin {
        # Into this function's scope: no shell pays for this code until the command runs.
        foreach ($setupFile in Get-DFSetupFile) { . $setupFile }
        $names = [System.Collections.Generic.List[string]]::new()
        # The same tools give the same result, typed, as an argument or piped.
        $add = {
            param($Item)
            if ($null -eq $Item) { return }
            $tool = Get-DFPipedToolName -InputObject $Item
            if ($null -eq $tool) { $PSCmdlet.ThrowTerminatingError((New-DFNotAToolError -InputObject $Item -Command 'Reset-DFTool' -Verb 'release' -Done 'released')) }
            if ($tool) { $names.Add($tool) }
        }
        foreach ($item in $Name) { . $add $item }
    }
    process { foreach ($item in @($InputObject)) { . $add $item } }
    end {
        if (-not $names.Count) {
            if ($PSCmdlet.MyInvocation.ExpectingInput -or $PSBoundParameters.ContainsKey('Name')) { Write-Host "DotForge: there's nothing to release."; return }
            Write-Error 'DotForge: say which tools to release: Reset-DFTool bat, or Reset-DFTool +managed for all of them. Get-DFToolStatus -Managed lists them.'
            return
        }
        Invoke-DFReleaseCommand -Name $names.ToArray() -PassThru:$PassThru -ToolsPath $ToolsPath -SkipConfirm:($PSBoundParameters.ContainsKey('Confirm') -and -not $PSBoundParameters['Confirm'])
    }
}
