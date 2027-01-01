#Requires -Version 7.2

# What new shells do without once a tool is released: what DotForge starts in each shell (a prompt, a hook, a module), and the line that does the same in your own profile.
# Each tool's record gives that line (start). See docs/superpowers/specs/2027-01-01-release-tools-design.md (R18).

function Get-DFReleaseShell {
    <#
    .SYNOPSIS
        Which released tools new shells load now, and the lines that start them without DotForge. Loads nothing and changes nothing.
    .DESCRIPTION
        Only a tool that a new shell loads now gets a line: one that doesn't
        start today needs none to stay as it is. What goes with a role (the
        prompt, a key) is offered for the tool that fills it, and only when no
        tool that stays takes it over.
    .PARAMETER Name
        The tools that are released.
    .PARAMETER Next
        Get-DFNextShell's result.
    .PARAMETER ToolDb
        Every tool record.
    .PARAMETER View
        New-DFAccessView's result.
    .PARAMETER ToolsPath
        Tools folder, when not the module's.
    .OUTPUTS
        pscustomobject: Loads (the released tools that new shells load now); Starts (New-DFAccessItem's results).
    #>
    [CmdletBinding()]
    param([AllowEmptyCollection()][string[]]$Name = @(), [Parameter(Mandatory)][pscustomobject]$Next, [Parameter(Mandatory)][hashtable]$ToolDb, [Parameter(Mandatory)][pscustomobject]$View, [string]$ToolsPath = $script:DFSessionToolsPath)
    $asked = [object[]]@($Next.Tools.Keys | Where-Object { $ToolDb.ContainsKey($_) } | ForEach-Object { $ToolDb[$_] })
    $held = if ($asked) { Get-DFHeldTool -Records $asked -ToolsPath $ToolsPath } else { @{} }
    $loading = [object[]]@($asked | Where-Object { -not $held[$_.name] })
    $loads = [string[]]@($loading | ForEach-Object { $_.name } | Where-Object { $_ -in $Name })
    $roles = @($loading | Where-Object { $_.name -in $loads } | ForEach-Object { $_.roles.PSObject.Properties } | Where-Object { $_.Value.start })
    $now = if ($roles) { Get-DFNextRoleWinner -Tool $loading -Next $Next -ToolDb $ToolDb } else { @{} }
    $then = if ($roles) { Get-DFNextRoleWinner -Tool @($loading | Where-Object { $_.name -notin $Name }) -Next $Next -ToolDb $ToolDb } else { @{} }
    $starts = foreach ($tool in $loads | ForEach-Object { $ToolDb[$_] }) {
        $won = @($tool.roles.PSObject.Properties | Where-Object { $_.Value.start -and $now[$_.Name] -eq $tool.name -and -not $then[$_.Name] } | ForEach-Object { , $_.Value.start })
        foreach ($start in @(, $tool.start) + $won) { New-DFStartItem -Tool $tool.name -Start $start }
    }
    $seen = [Collections.Generic.HashSet[string]]::new()
    [pscustomobject]@{ Loads = $loads; Starts = [object[]]@($starts | Where-Object { $_ -and $seen.Add($_.Line) -and -not (Test-DFProfileLine -Line $_.Line -Use $View.Profile -Start) }) }
}

function Get-DFNextRoleWinner {
    <#
    .SYNOPSIS
        Which tool fills each role in a new shell that loads these tools.
    .PARAMETER Tool
        Their records.
    .PARAMETER Next
        Get-DFNextShell's result.
    .PARAMETER ToolDb
        Every tool record.
    .OUTPUTS
        System.Collections.Hashtable: role name -> tool name.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param([AllowEmptyCollection()][object[]]$Tool = @(), [Parameter(Mandatory)][pscustomobject]$Next, [Parameter(Mandatory)][hashtable]$ToolDb)
    $chosen = @{}
    $defaults = if ($Next.Config) { $Next.Config['Defaults'] }
    if ($defaults -is [System.Collections.IDictionary]) { foreach ($role in $defaults.Keys) { $chosen[$role] = $defaults[$role] } }
    # Its warnings are about the config, and a new shell gives them.
    $found = Get-DFRoleWinners -ToolDb $ToolDb -Tools $Tool -Defaults $chosen 3>&1 | Where-Object { $_ -is [hashtable] }
    $winners = @{}
    foreach ($role in $found.Keys) { $winners[$role] = $found[$role].Winner }
    $winners
}

function New-DFStartItem {
    <#
    .SYNOPSIS
        New-DFAccessItem's result for what starts a tool in a profile: the first line whose file is there.
    .PARAMETER Tool
        The tool's name.
    .PARAMETER Start
        The record's start: a list of { line; ifFile }.
    .OUTPUTS
        pscustomobject, or nothing. Path is your file, when the line names one.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Builds an object.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Tool, [AllowEmptyCollection()][object[]]$Start = @())
    foreach ($entry in $Start) {
        $file = if ($entry.ifFile) { Find-DFStartFile -Pattern $entry.ifFile }
        if ($entry.ifFile -and -not $file) { continue }
        $named = $file -and $entry.line.Contains('{file}')
        $line = if ($named) { $entry.line.Replace('{file}', (Format-DFProfilePath -Path $file)) } else { $entry.line }
        return New-DFAccessItem -Tool $Tool -Kind start -Name $Tool -Path $(if ($named) { $file }) -Line $line
    }
}

function Find-DFStartFile {
    <#
    .SYNOPSIS
        The first file that a record's start asks for. Its last part may be a pattern (*.omp.*).
    .PARAMETER Pattern
        The path, as the record has it.
    .OUTPUTS
        System.String; nothing when there is none, or its folder can't be read.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Pattern)
    $path = ConvertTo-DFPath (Expand-DFXdgPath $Pattern)
    try { [IO.Directory]::GetFiles([IO.Path]::GetDirectoryName($path), [IO.Path]::GetFileName($path)) | Sort-Object | Select-Object -First 1 } catch { Write-Verbose "DotForge: $($_.Exception.Message)" }
}
