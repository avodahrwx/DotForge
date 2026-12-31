#Requires -Version 7.2

# Commands a tool takes over only in the line you type (a record's or role block's "typed"), never in scripts: rm, sort and cat
# are PowerShell aliases that scripts and modules use too. PSConsoleHostReadLine hands each typed line to PowerShell, so the line
# is changed there, as Microsoft's coreutils does it. What bat, eza or you defined under such a name wins: a name is taken only
# while it still means what PowerShell itself gives it, checked when you press Enter.

function Add-DFTypedCommand {
    <#
    .SYNOPSIS
        Registers the commands a tool takes over in typed lines, and starts reading those lines.
    .PARAMETER Tool
        The tool record; the programs are in its executable's folder.
    .PARAMETER Typed
        Its typed block: name -> { replaces; args }.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [AllowNull()][object]$Typed)
    if (-not $Typed) { return }
    if ($script:DFTypedCommands -isnot [hashtable]) { $script:DFTypedCommands = @{} }
    foreach ($entry in $Typed.PSObject.Properties) {
        $script:DFTypedCommands[$entry.Name] = [pscustomobject]@{ Tool = $Tool; Replaces = $entry.Value.replaces; Args = $entry.Value.args; Path = $null }
    }
    $script:DFTypedPattern = [regex]::new("(?<![\w-])(?:$(($script:DFTypedCommands.Keys | ForEach-Object { [regex]::Escape($_) }) -join '|'))(?![\w-])", 'IgnoreCase')
    Enable-DFTypedLine
}

function Enable-DFTypedLine {
    <#
    .SYNOPSIS
        Wraps PSConsoleHostReadLine so that typed lines pass through Convert-DFTypedLine. Does nothing without PSReadLine, or where Microsoft's coreutils already does it.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param()
    $reader = Get-Command -Name PSConsoleHostReadLine -CommandType Function -ErrorAction Ignore | Select-Object -First 1
    if (-not $reader -or $reader.Definition.Contains('$dfConvertLine')) { return }
    if (@(Get-DFCoreutilsShadowSet).Count) { return }
    $dfReadLine = $reader.ScriptBlock
    $dfConvertLine = ${function:Convert-DFTypedLine}
    # Its first statement must be the reader's call: the reader looks at $? of your last command.
    Set-Item -Path function:global:PSConsoleHostReadLine -Value {
        [System.Diagnostics.DebuggerHidden()] param()
        $line = & $dfReadLine
        & $dfConvertLine -Line $line
    }.GetNewClosure()
    Set-Item -Path function:global:__DFQuote -Value ${function:ConvertTo-DFLiteralArgument}
}

function ConvertTo-DFLiteralArgument {
    <#
    .SYNOPSIS
        Quotes values so that a program sees them as they are. Coreutils expands * and ? itself unless they reach it in quotes, and PowerShell removes yours: rm '*.txt' would delete every text file.
    .PARAMETER Value
        One value or a list.
    .OUTPUTS
        System.String, one per value.
    #>
    param([AllowNull()][object]$Value)
    foreach ($item in $Value) { '"' + (([string]$item) -replace '(\\*)"', '$1$1\"' -replace '(\\+)$', '$1$1') + '"' }
}

function Get-DFTypedProgram {
    <#
    .SYNOPSIS
        The registered program that a typed name runs, or nothing when the name isn't free or the program is gone.
    .PARAMETER Name
        The name you typed.
    .OUTPUTS
        pscustomobject: Path; Args.
    #>
    [CmdletBinding()]
    param([AllowNull()][AllowEmptyString()][string]$Name)
    $entry = if ($Name) { $script:DFTypedCommands[$Name] }
    if (-not $entry) { return }
    $alias = Get-Alias -Name $Name -Scope Global -ErrorAction Ignore
    if ($alias) { if ($alias.Definition -ne $entry.Replaces) { return } }
    elseif (Test-Path -LiteralPath "function:global:$Name") {
        # PowerShell's own functions (mkdir) say which cmdlet they stand for. (Get-Item finds nothing under function:global:.)
        $definition = (Get-Item -LiteralPath "function:$Name").Definition
        if (-not $entry.Replaces -or $definition -notmatch "\.FORWARDHELPTARGETNAME $([regex]::Escape($entry.Replaces))\s") { return }
    }
    if (-not $entry.Path) {
        $program = Resolve-DFToolExecutable -Tool $entry.Tool
        if (-not $program) { return }
        $entry.Path = Join-Path (Split-Path $program) "$Name.exe"
    }
    if ([IO.File]::Exists($entry.Path)) { [pscustomobject]@{ Path = $entry.Path; Args = $entry.Args } }
}

function Convert-DFTypedLine {
    <#
    .SYNOPSIS
        Returns a typed line with the registered commands replaced by their programs. A line it can't read comes back as it was.
    .PARAMETER Line
        The line.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([AllowNull()][AllowEmptyString()][string]$Line)
    if (-not $Line -or -not $script:DFTypedPattern -or -not $script:DFTypedPattern.IsMatch($Line)) { return $Line }
    try {
        $problems = $null
        $ast = [System.Management.Automation.Language.Parser]::ParseInput($Line, [ref]$null, [ref]$problems)
        if ($problems) { return $Line }
        $edits = @(foreach ($command in $ast.FindAll({ $args[0] -is [System.Management.Automation.Language.CommandAst] }, $true)) {
            if ($command.InvocationOperator -ne 'Unknown' -or (Test-DFInFunction -Ast $command)) { continue }
            $program = Get-DFTypedProgram -Name $command.GetCommandName()
            if ($program) { Get-DFTypedEdit -Command $command -Program $program }
        })
        $text = [System.Text.StringBuilder]::new($Line)
        foreach ($edit in $edits | Sort-Object -Property Start, Rank -Descending) { $null = $text.Remove($edit.Start, $edit.End - $edit.Start).Insert($edit.Start, $edit.Text) }
        $text.ToString()
    } catch {
        Write-Debug "DotForge: the typed line stays as it is: $($_.Exception.Message)"
        $Line
    }
}

function Test-DFInFunction {
    <#
    .SYNOPSIS
        Whether a command is in the body of a function you define in the line: that runs later, like a script.
    .PARAMETER Ast
        The command.
    .OUTPUTS
        System.Boolean.
    #>
    [OutputType([bool])]
    param([Parameter(Mandatory)][System.Management.Automation.Language.Ast]$Ast)
    for ($parent = $Ast.Parent; $parent; $parent = $parent.Parent) { if ($parent -is [System.Management.Automation.Language.FunctionDefinitionAst]) { return $true } }
    $false
}

function Get-DFTypedEdit {
    <#
    .SYNOPSIS
        The text changes that make one typed command run its program.
    .DESCRIPTION
        A plain command only gets the program's path. One with quoted wildcards,
        variables or expressions among its arguments runs in a block that hands
        quotes through (Legacy argument passing) and reports a failure, so that
        && and || still work.
    .PARAMETER Command
        The command's syntax tree.
    .PARAMETER Program
        Get-DFTypedProgram's result.
    .OUTPUTS
        pscustomobject: Start; End; Text; Rank (the order at one position).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][System.Management.Automation.Language.CommandAst]$Command, [Parameter(Mandatory)][pscustomobject]$Program)
    $run = "& '$($Program.Path.Replace("'", "''"))'$(foreach ($argument in $Program.Args) { " $argument" })"
    $name = $Command.CommandElements[0].Extent
    $quoted = @(Get-DFTypedArgumentEdit -Element @($Command.CommandElements | Select-Object -Skip 1))
    if (-not $quoted) { return [pscustomobject]@{ Start = $name.StartOffset; End = $name.EndOffset; Text = $run; Rank = 0 } }
    $pipeline = $Command.Parent
    $piped = $pipeline -is [System.Management.Automation.Language.PipelineAst] -and $pipeline.PipelineElements.IndexOf($Command) -gt 0
    $parameter = if ($piped) { '[Parameter(ValueFromPipeline)]$__DFInput' }
    $open = "& { [CmdletBinding()] param($parameter) end { `$ErrorActionPreference = `$global:ErrorActionPreference; `$PSNativeCommandArgumentPassing = 'Legacy'; $(if ($piped) { '$input | ' })$run"
    # The error only makes the block fail; -ErrorAction Ignore keeps it off the screen, and the preference above keeps yours visible.
    $close = '; if ($LASTEXITCODE) { $PSCmdlet.WriteError([System.Management.Automation.ErrorRecord]::new([System.Exception]::new(), ''Failed'', 0, $null)) } } } -ErrorAction Ignore'
    [pscustomobject]@{ Start = $name.StartOffset; End = $name.EndOffset; Text = $open; Rank = 0 }
    $quoted | Where-Object Text
    [pscustomobject]@{ Start = $Command.Extent.EndOffset; End = $Command.Extent.EndOffset; Text = $close; Rank = 2 }
}

function Get-DFTypedArgumentEdit {
    <#
    .SYNOPSIS
        The changes that keep quoted arguments quoted. Nothing when no argument needs that.
    .PARAMETER Element
        The command's arguments, as syntax trees.
    .OUTPUTS
        pscustomobject: as Get-DFTypedEdit's. One without Text means only that the command needs the block.
    #>
    [CmdletBinding()]
    param([AllowEmptyCollection()][object[]]$Element = @())
    for ($i = 0; $i -lt $Element.Count; $i++) {
        # 'a'* is one word to you and two arguments to PowerShell: join what touches.
        $word = @($Element[$i])
        while ($i + 1 -lt $Element.Count -and $Element[$i + 1].Extent.StartOffset -eq $Element[$i].Extent.EndOffset) { $i++; $word += $Element[$i] }
        $joined = $word.Count -gt 1
        for ($n = 0; $n -lt $word.Count; $n++) {
            $extent = $word[$n].Extent
            $kind = "$($word[$n].PSObject.Properties['StringConstantType']?.Value)"
            $raw = $word[$n] -is [System.Management.Automation.Language.CommandParameterAst] -or $kind -eq 'BareWord' -or
                ($word[$n] -is [System.Management.Automation.Language.VariableExpressionAst] -and $word[$n].Splatted)
            $constant = $word[$n] -is [System.Management.Automation.Language.StringConstantExpressionAst]
            if (-not $joined) {
                if ($raw) {
                    if ($extent.Text.Contains('"')) { [pscustomobject]@{ Start = $extent.StartOffset; End = $extent.StartOffset; Text = ''; Rank = 0 } }
                    continue
                }
                if ($constant -and $word[$n].Value -and $word[$n].Value.IndexOfAny([char[]]'*?["') -lt 0) { continue }
            }
            $before = if ($raw) { '"' } else { '(__DFQuote ' }
            $after = if ($raw) { '"' } else { ')' }
            if ($joined) {
                $before = $(if ($n) { ' + ' } else { '(' }) + $before
                if ($n -eq $word.Count - 1) { $after += ')' }
            }
            if ($raw) {
                [pscustomobject]@{ Start = $extent.StartOffset; End = $extent.EndOffset; Text = "$before$($extent.Text.Replace('"', '`"'))$after"; Rank = 1 }
            } else {
                [pscustomobject]@{ Start = $extent.StartOffset; End = $extent.StartOffset; Text = $before; Rank = 1 }
                [pscustomobject]@{ Start = $extent.EndOffset; End = $extent.EndOffset; Text = $after; Rank = 0 }
            }
        }
    }
}
