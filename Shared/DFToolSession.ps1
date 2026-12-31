#Requires -Version 7.2

# The sessions of terminal multiplexers. Each record says how its program lists, opens and ends them
# (roles.multiplexer.sessions), so nothing here names a tool.

function Get-DFSessionBlock {
    <#
    .SYNOPSIS
        A tool's roles.multiplexer.sessions block; nothing for a tool that has none.
    .PARAMETER Tool
        A normalized tool record.
    .OUTPUTS
        pscustomobject, or nothing.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool)
    if ($Tool.roles) { $Tool.roles.PSObject.Properties['multiplexer']?.Value?.sessions }
}

function Expand-DFSessionArgument {
    <#
    .SYNOPSIS
        The arguments of one of a multiplexer's session commands, with the session's name filled in.
    .PARAMETER Block
        The sessions block.
    .PARAMETER Command
        list, open, create, switch, stop or forget.
    .PARAMETER Name
        The session's name.
    .OUTPUTS
        System.String[]; empty when the block has no such command.
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param([Parameter(Mandatory)][pscustomobject]$Block, [Parameter(Mandatory)][string]$Command, [string]$Name)
    $template = $Block.PSObject.Properties[$Command]?.Value
    , [string[]]@(foreach ($part in @($template)) { if ($null -ne $part) { "$part".Replace('{name}', $Name) } })
}

function Get-DFToolSession {
    <#
    .SYNOPSIS
        Lists one multiplexer's sessions by asking its program.
    .PARAMETER Tool
        A normalized tool record.
    .OUTPUTS
        DotForge.MuxSession: Name, Multiplexer, State (Attached, Running or Stopped), Windows. Throws when the program fails or takes too long.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool)
    $block = Get-DFSessionBlock -Tool $Tool
    $program = (Get-Command -Name $Tool.executable -CommandType Application -ErrorAction Ignore | Select-Object -First 1).Source
    if (-not $block -or -not $program) { return }
    $answer = Invoke-DFBoundedProcess -FilePath $program -ArgumentList (Expand-DFSessionArgument -Block $block -Command list) -TimeoutSeconds 10 -IncludeStandardError
    $text = $answer.Lines -join "`n"
    if ($answer.ExitCode -ne 0) {
        $none = $block.PSObject.Properties['none']?.Value
        if ($none -and $text -match $none) { return }
        throw "$($Tool.name) couldn't list its sessions: $text"
    }
    foreach ($match in [regex]::Matches($text, $block.match)) {
        $group = $match.Groups
        [pscustomobject]@{
            PSTypeName  = 'DotForge.MuxSession'
            Name        = $group['name'].Value
            Multiplexer = $Tool.name
            State       = if ($group['stopped'].Success) { 'Stopped' } elseif ($group['attached'].Success -and $group['attached'].Value -ne '0') { 'Attached' } else { 'Running' }
            Windows     = if ($group['windows'].Success) { [int]$group['windows'].Value }
        }
    }
}
