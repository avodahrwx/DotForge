#Requires -Version 7.2

# What a command name runs, for whence, which and Get-DFCommandChoice.

function Get-DFCommandMeaning {
    <#
    .SYNOPSIS
        Everything a name could run, in the order the shell looks: the first is what runs when you type it.
    .PARAMETER Name
        The command name.
    .PARAMETER ProgramOnly
        Only programs on PATH.
    .OUTPUTS
        pscustomobject: Name; Type (alias, function, builtin or command); Runs (what it stands for, or the path); Path; Owner; Typed (only in the
        line you type); Body (a function's text).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Name, [switch]$ProgramOnly)
    $meaning = { param($Type, $Runs, $Path, $Owner, $Typed = $false, $Body = '') [pscustomobject]@{ Name = $Name; Type = $Type; Runs = $Runs; Path = $Path; Owner = $Owner; Typed = $Typed; Body = $Body } }
    $escaped = [System.Management.Automation.WildcardPattern]::Escape($Name)
    if (-not $ProgramOnly) {
        # Only where the code is really loaded, unlike the set a load reads from the profile file.
        if ($Name -in @((Get-Variable -Name '__COREUTILS__' -Scope Global -ErrorAction Ignore).Value)) {
            $path = Get-DFShadowProgram -Name $Name
            & $meaning command ($path ? $path : $Name) $path $script:DFShadowTool $true
        }
        $typed = if ($script:DFTypedCommands -is [hashtable] -and (Test-DFTypedLine)) { Get-DFTypedProgram -Name $Name }
        if ($typed) { & $meaning command $typed.Path $typed.Path $script:DFTypedCommands[$Name].Tool.name $true }
        $alias = Get-Alias -Name $escaped -Scope Global -ErrorAction Ignore | Select-Object -First 1
        if ($alias) {
            $target = Get-Command -Name $alias.Definition -CommandType Application -ErrorAction Ignore | Select-Object -First 1
            & $meaning alias $alias.Definition "$($target.Source)" (Get-DFCommandOwner -Name $Name -Definition $alias.Definition)
        }
        if (Test-Path -LiteralPath "function:global:$Name") {
            $function = Get-Item -LiteralPath "function:$Name"
            $made = if ($function.Definition.Contains('$capturedCmd')) { ${script:DFToolAliasLine}?[$Name] }
            & $meaning function ($made ?? $Name) '' (Get-DFCommandOwner -Name $Name -Function $function) $false $function.Definition
        }
        foreach ($cmdlet in @(Get-Command -Name $escaped -CommandType Cmdlet -All -ErrorAction Ignore)) {
            & $meaning builtin $cmdlet.Name '' $(if ("$($cmdlet.Source)" -like 'Microsoft.PowerShell.*') { $script:DFNativeOwner } else { "$($cmdlet.Source)" })
        }
    }
    $programs = @(Get-Command -Name $escaped -CommandType Application, ExternalScript -All -ErrorAction Ignore)
    foreach ($program in $programs) { & $meaning command $program.Source $program.Source '' }
}

function Get-DFShadowProgram {
    <#
    .SYNOPSIS
        The program that Microsoft's code runs for a name.
    .DESCRIPTION
        That code starts a .cmd file outside PATH, which starts this program.
    .PARAMETER Name
        The command name.
    .OUTPUTS
        System.String: its path, or an empty text.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Name)
    $tool = (Import-DFToolDb -Name $script:DFShadowTool)[$script:DFShadowTool]
    $program = if ($tool) { Resolve-DFToolExecutable -Tool $tool }
    $path = if ($program) { Join-Path (Split-Path $program) "$(Get-DFShadowSwitchName -Name $Name).exe" }
    if ($path -and [IO.File]::Exists($path)) { $path } else { '' }
}

function Test-DFTypedLine {
    <#
    .SYNOPSIS
        Whether typed lines pass through DotForge in this shell (Enable-DFTypedLine).
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param()
    $reader = Get-Command -Name PSConsoleHostReadLine -CommandType Function -ErrorAction Ignore | Select-Object -First 1
    [bool]($reader -and $reader.Definition.Contains('$dfConvertLine'))
}

function Get-DFCommandOwner {
    <#
    .SYNOPSIS
        Who made an alias or function: a tool, dotforge, powershell, a module, or you.
    .PARAMETER Name
        Its name.
    .PARAMETER Definition
        What the alias stands for.
    .PARAMETER Function
        The function.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Name, [string]$Definition, [AllowNull()][System.Management.Automation.FunctionInfo]$Function)
    $maker = ${script:DFToolAliasMaker}?[$Name]
    $start = Get-DFPowerShellCommand -Name $Name
    if ($start -and $start.Definition.Trim() -eq $(if ($Function) { $Function.Definition.Trim() } else { $Definition })) { return $script:DFNativeOwner }
    if ($Function) {
        if ($maker -and $Function.Definition.Contains('$capturedCmd')) { return $maker }
        if ("$($Function.Source)" -like 'DotForge*') { return $script:DFOwnOwner }
        if ($Function.Source) { return $Function.Source }
    } else {
        if ($maker -and ${script:DFToolAliasLine}?[$Name] -eq $Definition) { return $maker }
        $picker = ${script:DFPickerMaker}?[$Name]
        if ($picker -eq $Definition -or (Get-DFOwnAlias)[$Name] -eq $Definition) { return $script:DFOwnOwner }
        $module = (Get-Alias -Name $Name -Scope Global -ErrorAction Ignore).Source
        if ($module -like 'DotForge*') { return $script:DFOwnOwner }
        if ($module) { return $module }
    }
    'you'
}

function Get-DFCommandReason {
    <#
    .SYNOPSIS
        Why a name runs what it does, in a few words.
    .PARAMETER Meaning
        Get-DFCommandMeaning's first result.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Meaning)
    $chosen = ${script:DFCommandChosen}?[$Meaning.Name]
    $hooked = $Meaning.Typed -and $Meaning.Owner -eq $script:DFShadowTool -and $Meaning.Name -in @((Get-Variable -Name '__COREUTILS__' -Scope Global -ErrorAction Ignore).Value)
    if ($chosen -and ($chosen -eq $Meaning.Owner -or ($chosen -eq $script:DFNativeOwner -and -not $Meaning.Owner))) { return 'Commands' }
    if ($hooked) { return "its code in your profile$(if ($chosen) { if ($script:DFCommandSwitched) { "; a new shell gives it to $chosen" } else { "; run $(Get-DFNextCommand -For NotSetUp -Name $script:DFShadowTool) to give it to $chosen" } })" }
    if (-not $Meaning.Owner) { return 'first on PATH' }
    $words = @{ you = 'you defined it'; $script:DFOwnOwner = "DotForge's own"; $script:DFNativeOwner = "PowerShell's own" }
    if ($words[$Meaning.Owner]) { return $words[$Meaning.Owner] }
    if (${script:DFSessionToolDb}?[$Meaning.Owner]) { "DotForge's order" } else { "the module $($Meaning.Owner)" }
}

function Find-DFCommandName {
    <#
    .SYNOPSIS
        The command names that match patterns, for whence -m.
    .PARAMETER Pattern
        Wildcard patterns.
    .PARAMETER ProgramOnly
        Only programs on PATH.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string[]]$Pattern, [switch]$ProgramOnly)
    $types = if ($ProgramOnly) { 'Application, ExternalScript' } else { 'Alias, Function, Cmdlet, Application, ExternalScript' }
    $names = foreach ($one in $Pattern) {
        # DotForge's private functions are visible here, and only here.
        Get-Command -Name $one -CommandType $types -ErrorAction Ignore | Where-Object { $_.CommandType -ne 'Function' -or $_.Source -ne 'DotForge' -or (Test-Path -LiteralPath "function:global:$($_.Name)") } |
            ForEach-Object { if ($_.CommandType -eq 'Application') { [IO.Path]::GetFileNameWithoutExtension($_.Name) } else { $_.Name } }
        if (-not $ProgramOnly -and $script:DFTypedCommands -is [hashtable]) { $script:DFTypedCommands.Keys | Where-Object { $_ -like $one } }
    }
    $names | Sort-Object -Unique
}

function Format-DFCommandMeaning {
    <#
    .SYNOPSIS
        One meaning of a name as whence prints it.
    .PARAMETER Meaning
        A Get-DFCommandMeaning result.
    .PARAMETER Flag
        whence's flags, as letters.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Meaning, [AllowEmptyString()][string]$Flag = '')
    $name = $Meaning.Name
    if ($Flag.Contains('w')) { return "${name}: $($Meaning.Type)" }
    $where = $Meaning.Path
    if ($Flag.Contains('s') -and $where) {
        $target = [IO.File]::ResolveLinkTarget($where, $true)
        if ($target) { $where = "$where -> $($target.FullName)" }
    }
    $made = $Meaning.Type -eq 'function' -and $Meaning.Runs -ne $name
    $body = "function $name {$($Meaning.Body)}"
    if ($Flag.Contains('v')) {
        $what = switch ($Meaning.Type) {
            'alias' { "an alias for $($Meaning.Runs)$(if ($where) { " ($where)" })" }
            'function' { if ($made) { "a function that runs $($Meaning.Runs)" } else { 'a function' } }
            'builtin' { 'a PowerShell command' }
            default { "$where$(if ($Meaning.Typed) { ', in the line you type; scripts get PowerShell''s' })" }
        }
        return "$name is $what"
    }
    switch ($Meaning.Type) {
        'command' { return $where ? $where : $Meaning.Runs }
        'function' { if ($Flag.Contains('f') -or ($Flag.Contains('c') -and -not $made)) { return $body } }
        'builtin' { if ($Flag.Contains('c')) { return "${name}: PowerShell command" } }
    }
    if (-not $Flag.Contains('c')) { return $Meaning.Runs }
    if ($made) { "${name}: runs $($Meaning.Runs)" } else { "${name}: aliased to $($Meaning.Runs)" }
}
