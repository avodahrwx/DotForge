#Requires -Version 7.2

function Initialize-DFTool {
    <#
    .SYNOPSIS
        Adopts tools you already have: DotForge manages their configuration from then on, and never installs anything.
    .DESCRIPTION
        Uses the programs that are on this PC. Each tool is set up if it needs
        that: its existing data is linked or kept, its folders and default
        config files are created, its one-time setup runs, and the variables
        and Path folder desktop apps need are written to the Windows user
        environment (unless DesktopConfig is $false in your config). Many
        tools need none of it.

        It never installs, downloads, replaces, updates or removes software,
        and starts no package manager. A tool that isn't installed is left
        out, with the command that installs it. So is one whose setup needs a
        download, or that needs a tool that isn't here.

        The plan is shown first, and confirmed once, also for many tools. The
        shell you're in stays as it is: nothing is loaded. Use Register-DFTool
        to load a tool here, and Tools in your config to load it in every
        shell. At the end you're told what a new shell does with these tools.

        When DotForge isn't certain that a tool is here, for example because
        two tools have the same program name, it changes nothing for that tool
        and says what you can do. A tool that is managed already isn't
        changed, unless part of its setup is missing.

        Existing data: when a tool already has data in its own folder, you
        choose what happens to it, as with Install-DFTool: Follow, KeepXdg or
        Skip. The answer comes from -Existing, from ExistingData in your
        config, or from a question. A tool you once decided to skip stays
        skipped until you answer with -Existing, or your config says something
        else.

        A tool you released is adopted again when you name it and say yes.
        Without anyone to answer (-Confirm:$false, -UseDefaults or a script) it
        stays released, and so does one that only comes with a group or with
        -Requested.

        A tool is set up completely or not at all. If a step fails, everything
        done for that tool is undone, and the others go on.
    .PARAMETER Name
        Tools (and +groups) to adopt.
    .PARAMETER InputObject
        Names, or objects that stand for a tool, from the pipeline: what
        Get-DFToolStatus or Get-DFTool returns, or objects of your own with a
        Name. Only the name is used. Anything else, such as a file, stops the
        command before it does anything.
    .PARAMETER Requested
        Every tool that a new shell asks for, with what those need.
    .PARAMETER Existing
        What to do with the existing data of the tools you selected: Follow,
        KeepXdg or Skip. It wins over ExistingData, and is recorded. It isn't
        used for a tool that only comes along because another one needs it.
    .PARAMETER UseDefaults
        Don't ask: existing data is followed, unless both places hold some.
    .PARAMETER PassThru
        Also return one result object per tool (otherwise only the summary
        is printed). With -WhatIf, only for the tools that would be left alone.
    .PARAMETER ToolsPath
        Tools folder. Default: the module's Tools/.
    .EXAMPLE
        Get-DFToolStatus -Adoptable | Initialize-DFTool -WhatIf

        Shows what adopting everything you already have would change.
    .EXAMPLE
        Initialize-DFTool bat, fzf

        Adopts the bat and the fzf that are on this PC.
    .EXAMPLE
        Initialize-DFTool -Requested

        Adopts the tools your config asks for.
    .EXAMPLE
        Initialize-DFTool docker -Existing Follow

        Adopts docker with the configuration you already have.
    .OUTPUTS
        None, or with -PassThru PSCustomObject. One per tool: Tool, Result (Adopted, SetUp, Ready, NeedsAction, NotSetUp, Undecided, Skipped, Missing, Unknown, NeedsDownload, NeedsAdoption, Released), Detail.
        SetUp: it was managed already, and its setup was completed. Ready: it was managed already, and nothing was missing. NeedsAction: it was adopted, but something it needs is missing. Unknown: DotForge can't tell whether it's here.
    .LINK
        https://github.com/avodahrwx/DotForge/blob/main/docs/guide/getting-started.md
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSShouldProcess', '', Justification = 'Invoke-DFAdoption asks once for the whole plan, and stops after it with -WhatIf.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'An answer to the person who ran the command, not output for a script.')]
    [CmdletBinding(SupportsShouldProcess, DefaultParameterSetName = 'Name')]
    [OutputType([pscustomobject])]
    param(
        [Parameter(ParameterSetName = 'Name', Position = 0)][AllowNull()][object[]]$Name,
        [Parameter(ParameterSetName = 'Name', ValueFromPipeline)][AllowNull()][object]$InputObject,
        [Parameter(Mandatory, ParameterSetName = 'Requested')][switch]$Requested,
        [ValidateSet('Follow', 'KeepXdg', 'Skip')][string]$Existing,
        [switch]$UseDefaults,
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
            if ($null -eq $tool) {
                # Nothing has been done yet: all tools are worked on together, when the last one is in.
                $what = "$($Item.PSObject.TypeNames[0])" -replace '^(Selected|Deserialized)\.'
                $PSCmdlet.ThrowTerminatingError([System.Management.Automation.ErrorRecord]::new(
                    [System.ArgumentException]::new("DotForge: nothing was adopted. Initialize-DFTool takes names of tools, or what Get-DFToolStatus and Get-DFTool return, and got something else ($what). To adopt one tool: Initialize-DFTool bat"),
                    'NotATool', 'InvalidArgument', $Item))
            }
            if ($tool) { $names.Add($tool) }
        }
        foreach ($item in $Name) { . $add $item }
    }
    process { foreach ($item in @($InputObject)) { . $add $item } }
    end {
        if (-not $Requested -and -not $names.Count) {
            if ($PSCmdlet.MyInvocation.ExpectingInput -or $PSBoundParameters.ContainsKey('Name')) { Write-Host "DotForge: there's nothing to adopt."; return }
            Write-Error 'DotForge: say which tools to adopt: Initialize-DFTool bat, or Initialize-DFTool -Requested for those your config asks for. Get-DFToolStatus -Adoptable lists what can be adopted.'
            return
        }
        Invoke-DFInitializeCommand -Name $names.ToArray() -Requested:$Requested -Existing "$Existing" -UseDefaults:$UseDefaults -PassThru:$PassThru -ToolsPath $ToolsPath `
            -SkipConfirm:($PSBoundParameters.ContainsKey('Confirm') -and -not $PSBoundParameters['Confirm'])
    }
}
