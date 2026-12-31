#Requires -Version 7.2

# mux, muxl, fmux and muxk: one set of commands for every terminal multiplexer. What each program
# is told comes from its record (Shared/DFToolSession.ps1).

function Enter-DFMuxSession {
    <#
    .SYNOPSIS
        Opens a terminal multiplexer session, or creates it when it doesn't exist.
    .DESCRIPTION
        Uses the multiplexer that fills the multiplexer role; -With names
        another one, this once. The session keeps running when you leave it,
        when the window closes and when an SSH connection drops.

        In a session already, mux switches to the other session when the same
        program runs both. Otherwise it says how to leave first, so that one
        multiplexer doesn't end up inside another.
    .PARAMETER Name
        The session: letters, digits, - and _. Default: main.
    .PARAMETER With
        The multiplexer to use, e.g. zellij.
    .EXAMPLE
        mux

        Opens the session main, or creates it.
    .EXAMPLE
        mux work -With zellij

        Opens the session work in zellij.
    .OUTPUTS
        None
    .LINK
        https://github.com/avodahrwx/DotForge/blob/main/docs/guide/multiplexers.md
    #>
    [CmdletBinding()]
    param(
        [Parameter(Position = 0, ValueFromPipelineByPropertyName)]
        [ArgumentCompleter({ param($commandName, $parameterName, $word) (Get-DFMuxSession 3>$null).Name | Sort-Object -Unique | Where-Object { $_ -like "$word*" } })]
        [ValidatePattern('^[A-Za-z0-9_][A-Za-z0-9_-]*$', ErrorMessage = "'{0}' can't be a session's name: use letters, digits, - and _.")]
        [string]$Name = 'main',
        [Parameter(ValueFromPipelineByPropertyName)][Alias('Multiplexer')]
        [ArgumentCompleter({ param($commandName, $parameterName, $word) $members = (Get-DFRole multiplexer).Members; (Get-DFToolStatus 3>$null | Where-Object { $_.State -eq 'Active' -and $_.Name -in $members }).Name | Where-Object { $_ -like "$word*" } })]
        [string]$With
    )
    process {
        $tools = @(Get-DFMuxTool)
        try { $tool = Select-DFMuxTool -Tool $tools -With $With } catch { Write-Error $_.Exception.Message; return }
        $block = Get-DFSessionBlock -Tool $tool
        $current = Get-DFCurrentMux -Tool $tools
        if (-not $current) {
            Invoke-DFMuxProgram -Tool $tool -Argument (Expand-DFSessionArgument -Block $block -Command open -Name $Name)
            return
        }
        if ($current.name -ne $tool.name -or -not (Expand-DFSessionArgument -Block $block -Command switch -Name $Name).Count) {
            Write-Error "DotForge: you're in a $($current.name) session. Leave it first ($((Get-DFSessionBlock -Tool $current).leave)): it keeps running. Then run mux again."
            return
        }
        if ($Name -cnotin @(Get-DFToolSession -Tool $tool).Name) {
            Invoke-DFMuxProgram -Tool $tool -Argument (Expand-DFSessionArgument -Block $block -Command create -Name $Name)
        }
        Invoke-DFMuxProgram -Tool $tool -Argument (Expand-DFSessionArgument -Block $block -Command switch -Name $Name)
    }
}

function Get-DFMuxSession {
    <#
    .SYNOPSIS
        Lists the sessions of every multiplexer set up in this shell.
    .DESCRIPTION
        Asks each program. One that gives an error is left out, with a
        warning. A Stopped session has no running programs, but its layout is
        kept, and mux opens it again (zellij and herdr).
    .PARAMETER With
        Only this multiplexer's sessions.
    .EXAMPLE
        muxl

        Lists all sessions.
    .EXAMPLE
        muxl -With tmux

        Lists tmux's sessions.
    .OUTPUTS
        DotForge.MuxSession: Name, Multiplexer, State (Attached, Running or Stopped), Windows (empty when the program doesn't say).
    .LINK
        https://github.com/avodahrwx/DotForge/blob/main/docs/guide/multiplexers.md
    #>
    [CmdletBinding()]
    [OutputType('DotForge.MuxSession')]
    param(
        [Parameter(Position = 0)]
        [ArgumentCompleter({ param($commandName, $parameterName, $word) $members = (Get-DFRole multiplexer).Members; (Get-DFToolStatus 3>$null | Where-Object { $_.State -eq 'Active' -and $_.Name -in $members }).Name | Where-Object { $_ -like "$word*" } })]
        [string]$With
    )
    $tools = @(Get-DFMuxTool)
    try { $chosen = Select-DFMuxTool -Tool $tools -With $With } catch { Write-Error $_.Exception.Message; return }
    foreach ($tool in $(if ($With) { $chosen } else { $tools })) {
        try { Get-DFToolSession -Tool $tool } catch { Write-Warning "DotForge: $($_.Exception.Message)" }
    }
}

function Select-DFMuxSession {
    <#
    .SYNOPSIS
        Picks a session from all multiplexers in fzf, and opens it.
    .DESCRIPTION
        Shows what muxl lists. Enter opens the session in its own
        multiplexer; Esc does nothing. Needs fzf.
    .EXAMPLE
        fmux

        Picks a session and opens it.
    .OUTPUTS
        None
    .LINK
        https://github.com/avodahrwx/DotForge/blob/main/docs/guide/multiplexers.md
    #>
    [CmdletBinding()]
    param()
    $sessions = @(Get-DFMuxSession)
    if (-not $sessions) { Write-Host 'No sessions. mux starts one.'; return }
    $rows = @(for ($n = 0; $n -lt $sessions.Count; $n++) { "$n`t{0,-24} {1,-8} {2}" -f $sessions[$n].Name, $sessions[$n].Multiplexer, $sessions[$n].State })
    $picked = Invoke-DFPicker -List { $rows }.GetNewClosure() -Header 'Open a session' -Delimiter "`t" -WithNth '2' -Parse { ($_ -split "`t")[0] }
    if ($null -ne $picked) { $session = $sessions[[int]$picked]; Enter-DFMuxSession -Name $session.Name -With $session.Multiplexer }
}

function Stop-DFMuxSession {
    <#
    .SYNOPSIS
        Ends a session and the programs in it, after asking.
    .DESCRIPTION
        When two multiplexers have a session of that name, -With says which.
        A Stopped session is deleted: its saved layout goes too.
    .PARAMETER Name
        The session.
    .PARAMETER With
        Its multiplexer.
    .EXAMPLE
        muxk work

        Asks, then ends the session work.
    .EXAMPLE
        muxl -With zellij | muxk -Confirm:$false

        Ends all of zellij's sessions without asking.
    .OUTPUTS
        None
    .LINK
        https://github.com/avodahrwx/DotForge/blob/main/docs/guide/multiplexers.md
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    param(
        [Parameter(Mandatory, Position = 0, ValueFromPipelineByPropertyName)]
        [ArgumentCompleter({ param($commandName, $parameterName, $word) (Get-DFMuxSession 3>$null).Name | Sort-Object -Unique | Where-Object { $_ -like "$word*" } })]
        [string]$Name,
        [Parameter(ValueFromPipelineByPropertyName)][Alias('Multiplexer')]
        [ArgumentCompleter({ param($commandName, $parameterName, $word) $members = (Get-DFRole multiplexer).Members; (Get-DFToolStatus 3>$null | Where-Object { $_.State -eq 'Active' -and $_.Name -in $members }).Name | Where-Object { $_ -like "$word*" } })]
        [string]$With
    )
    process {
        $found = @(Get-DFMuxSession -With $With | Where-Object Name -ceq $Name)
        if (-not $found) { Write-Error "DotForge: there is no session '$Name'. muxl lists them."; return }
        if ($found.Count -gt 1) { Write-Error "DotForge: $($found.Multiplexer -join ' and ') both have a session '$Name'. Say which: muxk $Name -With $($found[0].Multiplexer)"; return }
        $session = $found[0]
        $tool = Get-DFMuxTool | Where-Object name -eq $session.Multiplexer
        $stopped = $session.State -eq 'Stopped'
        if (-not $PSCmdlet.ShouldProcess("$($session.Multiplexer) session '$Name'", $(if ($stopped) { 'Delete its saved layout' } else { 'End it and the programs in it' }))) { return }
        $answer = Invoke-DFBoundedProcess -FilePath (Get-DFMuxProgram -Tool $tool) -ArgumentList (Expand-DFSessionArgument -Block (Get-DFSessionBlock -Tool $tool) -Command ($stopped ? 'forget' : 'stop') -Name $Name) -TimeoutSeconds 15 -IncludeStandardError
        if ($answer.ExitCode -ne 0) { Write-Error "DotForge: $($session.Multiplexer) couldn't end '$Name': $($answer.Lines -join ' ')" }
    }
}
