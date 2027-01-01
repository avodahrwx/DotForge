#Requires -Version 7.2

# What your own PowerShell profile does already, so that nobody tells you to add a line you have. Reads the files and runs nothing.
# See docs/superpowers/specs/2027-01-01-release-tools-design.md (R1, R18).

function Get-DFSystemEnvValue {
    <#
    .SYNOPSIS
        A variable's value as it's set for the whole PC; read only, and a seam tests mock.
    .PARAMETER Name
        The variable.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Name)
    [Environment]::GetEnvironmentVariable($Name, 'Machine')
}

function Get-DFProfileUse {
    <#
    .SYNOPSIS
        What your PowerShell profile does already: the variables it sets, and its lines. Reads the files and runs nothing.
    .DESCRIPTION
        PowerShell's own four profile files. What a profile loads from other
        files isn't followed: then you may get a line that you have already.
    .OUTPUTS
        pscustomobject: Variables (names), Lines (trimmed).
    #>
    [CmdletBinding()]
    param()
    $files = Get-Variable -Name DFTestProfilePath -Scope Script -ValueOnly -ErrorAction Ignore
    if (-not $files) {
        $own = Get-Variable -Name PROFILE -Scope Global -ValueOnly -ErrorAction Ignore
        $files = foreach ($kind in 'AllUsersAllHosts', 'AllUsersCurrentHost', 'CurrentUserAllHosts', 'CurrentUserCurrentHost') { ${own}?.PSObject.Properties[$kind]?.Value }
    }
    $variables = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $lines = foreach ($file in $files | Where-Object { $_ } | Select-Object -Unique) {
        $text = try { [IO.File]::ReadAllText($file) } catch { continue }
        $errors = $null
        $ast = [System.Management.Automation.Language.Parser]::ParseInput($text, [ref]$null, [ref]$errors)
        if ($errors) { continue }   # PowerShell doesn't run such a file either
        # Not inside functions: those may never run.
        foreach ($node in $ast.FindAll({ $args[0] -is [System.Management.Automation.Language.AssignmentStatementAst] -or $args[0] -is [System.Management.Automation.Language.InvokeMemberExpressionAst] }, $false)) {
            if ($node -is [System.Management.Automation.Language.AssignmentStatementAst]) {
                $left = $node.Left
                if ($left -is [System.Management.Automation.Language.VariableExpressionAst] -and $left.VariablePath.DriveName -eq 'env') { $null = $variables.Add(($left.VariablePath.UserPath -split ':', 2)[1]) }
            } elseif ("$($node.Member)" -eq 'SetEnvironmentVariable' -and $node.Arguments -and $node.Arguments[0] -is [System.Management.Automation.Language.StringConstantExpressionAst]) { $null = $variables.Add($node.Arguments[0].Value) }
        }
        $text -split '\r?\n' | ForEach-Object { $_.Trim() } | Where-Object { $_ }
    }
    [pscustomobject]@{ Variables = $variables; Lines = [string[]]@($lines) }
}

function Test-DFProfileLine {
    <#
    .SYNOPSIS
        Whether your profile, or for a variable your Windows account or this PC, does already what a line would do.
    .DESCRIPTION
        A line that starts a program counts as there when the profile calls
        that program with the same first word, however the rest is written:
        "Invoke-Expression (&starship init powershell)" does what
        "starship init powershell | Out-String | Invoke-Expression" does. Of a
        line with several steps, each has to be there.
    .PARAMETER Line
        The line.
    .PARAMETER Use
        Get-DFProfileUse's result.
    .PARAMETER Start
        The line starts a program.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][string]$Line, [Parameter(Mandatory)][pscustomobject]$Use, [switch]$Start)
    if ($Line -in $Use.Lines) { return $true }
    if ($Line -match '^\$Env:(\w+) = ' -and $Matches[1] -ne 'Path') {
        $name = $Matches[1]
        return $Use.Variables.Contains($name) -or [bool](Get-DFDesktopEnvValue -Name $name) -or [bool](Get-DFSystemEnvValue -Name $name)
    }
    if (-not $Start) { return $false }
    foreach ($step in $Line -split '; ') {
        # The program, and what it's called with up to the first word that isn't an option: Set-PSReadLineKeyHandler -Key Tab.
        $words = @($step -split ' ')
        $last = 1
        while ($last -lt $words.Count - 1 -and $words[$last].StartsWith('-')) { $last++ }
        $words = @($words | Select-Object -First ($last + 1) | ForEach-Object { $_.Trim("'", '"') })
        $call = "(?<![\w-])$([regex]::Escape($words[0]))(?:\.exe)?['""]?\s+['""]?$(@($words | Select-Object -Skip 1 | ForEach-Object { [regex]::Escape($_) }) -join '[''""]?\s+[''""]?')(?![\w-])"
        if (-not @($Use.Lines | Where-Object { -not $_.StartsWith('#') -and $_ -match $call })) { return $false }
    }
    $true
}
