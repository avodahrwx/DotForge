#Requires -Version 7.2

function Get-DFMuxTool {
    <#
    .SYNOPSIS
        The records of the multiplexers this shell has set up, the one mux opens first.
    .OUTPUTS
        Normalized tool records.
    #>
    [CmdletBinding()]
    param()
    $role = Get-DFRole multiplexer
    $names = @(Get-DFToolStatus 3>$null | Where-Object { $_.State -eq 'Active' -and $_.Name -in $role.Members } | ForEach-Object { $_.Name })
    if (-not $names) { return }
    $records = Import-DFToolDb -Name $names
    foreach ($name in @($names | Where-Object { $_ -eq $role.Winner }) + @($names | Where-Object { $_ -ne $role.Winner } | Sort-Object)) {
        if (Get-DFSessionBlock -Tool $records[$name]) { $records[$name] }
    }
}

function Get-DFMuxProgram {
    <#
    .SYNOPSIS
        The full path of a multiplexer's program.
    .PARAMETER Tool
        Its record.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Tool)
    (Get-Command -Name $Tool.executable -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
}

function Invoke-DFMuxProgram {
    <#
    .SYNOPSIS
        Runs a multiplexer in this terminal. The place tests stand in for.
    .PARAMETER Tool
        Its record.
    .PARAMETER Argument
        Its arguments.
    .OUTPUTS
        None; $LASTEXITCODE is the program's.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [Parameter(Mandatory)][string[]]$Argument)
    & (Get-DFMuxProgram -Tool $Tool) @Argument
}

function Get-DFCurrentMux {
    <#
    .SYNOPSIS
        The multiplexer this shell runs in, by the variables each one sets in its panes. Nothing outside one.
    .PARAMETER Tool
        The records to look among.
    .OUTPUTS
        A normalized tool record, or nothing.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Tool)
    foreach ($record in $Tool) {
        foreach ($variable in (Get-DFSessionBlock -Tool $record).inside.PSObject.Properties) {
            if ([Environment]::GetEnvironmentVariable($variable.Name) -match $variable.Value) { return $record }
        }
    }
}

function Select-DFMuxTool {
    <#
    .SYNOPSIS
        The multiplexer to use: the one named, or the one that fills the role. Throws, saying what to do, when there is none.
    .PARAMETER Tool
        The records to choose from, in order.
    .PARAMETER With
        The name asked for.
    .OUTPUTS
        A normalized tool record.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Tool, [string]$With)
    if ($Tool -and -not $With) { return $Tool[0] }
    $named = $Tool | Where-Object name -eq $With
    if ($named) { return $named }
    $all = @((Import-DFToolDb).Values | Where-Object { Get-DFSessionBlock -Tool $_ } | ForEach-Object { $_.name } | Sort-Object)
    if ($With -and $With -notin $all) { throw "DotForge: '$With' isn't a multiplexer it knows. There are: $($all -join ', ')." }
    if ($With) { throw "DotForge: $With isn't set up in this shell. Add it to Tools in your config, then run Install-DFTool $With." }
    throw "DotForge: no multiplexer is set up in this shell. Add one to Tools in your config ($($all -join ', ')), then run Install-DFTool with its name."
}
