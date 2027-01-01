#Requires -Version 7.2
# What the setup scripts of the shipped tools start, and what of it downloads. Adopting a tool promises that nothing is
# installed or downloaded, so a program that isn't judged here fails the test.

BeforeDiscovery {
    $script:ScriptCases = @(Get-ChildItem (Join-Path $PSScriptRoot '..' 'Tools') -Filter '*.setup.ps1' | ForEach-Object { @{ Name = $_.Name -replace '\.setup\.ps1$'; Path = $_.FullName } })
}

BeforeAll {
    # here: it only works on this PC. downloads: it gets something from the internet.
    $script:Judged = @{
        'broot: ($_broot ?? ''broot'') --set-install-state' = 'here'
        'coreutils: Set-DFCommandSwitch -Tool $_toolDb[''coreutils''] -Off' = 'here'    # coreutils itself turns names off
        'delta: Get-DFGitInclude' = 'here'           # git config --get-regexp
        'delta: git config --global --add' = 'here'
        'claude-code: git --exec-path' = 'here'
        'inshellisense: $command init' = 'here'      # makes its scripts
        'inshellisense: $command reinit' = 'here'    # unpacks completion specs that its own package brings
        'television: ($_tv ?? ''tv'') update-channels' = 'downloads'
    }
    # PowerShell's and DotForge's commands that start no program of their own and use no network.
    $script:Quiet = @('Add-DFToolNote', 'Add-DFToolSetupNote', 'Complete-DFToolSetup', 'ConvertFrom-Json', 'ConvertTo-DFPath', 'Copy-Item', 'Expand-DFXdgPath', 'ForEach-Object', 'Format-DFGitRemoval', 'Get-ChildItem', 'Get-Command', 'Get-Content', 'Get-DFCommandConflict',
        'Get-DFGitConfigFile', 'Get-DFLoadName', 'Get-DFSessionRequest', 'Get-DFSetupEntry', 'Get-DFToolLocation', 'Get-DFToolTheme', 'Get-DFXdgPath', 'Get-Item', 'Import-DFToolDb', 'Join-Path', 'Move-Item', 'New-DFDirectory', 'New-Item', 'Out-Null', 'Protect-DFSetupPath',
        'Remove-DFToolNote', 'Remove-Item', 'Request-DFSetupDownload', 'Resolve-DFExecutableTarget', 'Select-Object', 'Select-String', 'Set-Content', 'Sort-Object', 'Split-Path', 'Test-Path', 'Where-Object', 'Write-DFFileAtomic', 'Write-Host', 'Write-Verbose', 'Write-Warning')

    # Every command a setup script can reach: its own, and those of the functions it calls from Tools/<name>/common.ps1.
    function Get-TestReachedCommand([string]$Path, [string]$Name) {
        $parse = { param($File) [System.Management.Automation.Language.Parser]::ParseFile($File, [ref]$null, [ref]$null) }
        $find = { param($Ast, [type]$Type) $Ast.FindAll({ param($n) $n -is $Type }.GetNewClosure(), $true) }
        $common = Join-Path (Split-Path $Path) $Name 'common.ps1'
        $own = @{}
        if (Test-Path $common) { foreach ($function in & $find (& $parse $common) ([System.Management.Automation.Language.FunctionDefinitionAst])) { $own[$function.Name -replace '^script:'] = $function.Body } }
        $queue = [System.Collections.Generic.Queue[object]]::new(); $queue.Enqueue((& $parse $Path)); $seen = @{}
        while ($queue.Count) {
            $ast = $queue.Dequeue()
            [pscustomobject]@{ Ast = $ast; Command = $null }
            foreach ($command in & $find $ast ([System.Management.Automation.Language.CommandAst])) {
                $called = $command.GetCommandName()
                if ($called -and $own.ContainsKey($called)) { if (-not $seen[$called]) { $seen[$called] = $true; $queue.Enqueue($own[$called]) }; continue }
                if ($command.InvocationOperator -eq 'Dot' -and $command.Extent.Text -match "'common\.ps1'") { continue }
                [pscustomobject]@{ Ast = $null; Command = $command }
            }
        }
    }
    # The program and its first arguments: enough to tell what it does.
    function Get-TestStart([System.Management.Automation.Language.CommandAst]$Command, [string]$Name) {
        $called = $Command.GetCommandName()
        if ($called -in $script:Quiet) { return }
        if ($called -eq 'Invoke-DFBoundedProcess') {
            $part = @{}; $elements = $Command.CommandElements
            for ($i = 1; $i -lt $elements.Count; $i += 2) { $part[$elements[$i].ParameterName] = $elements[$i + 1] }
            $first = $part['ArgumentList'].Find({ param($n) $n -is [System.Management.Automation.Language.StringConstantExpressionAst] }, $true).Value
            return "${Name}: $($part['FilePath'].Extent.Text) $first"
        }
        "${Name}: $(@($Command.CommandElements | Select-Object -First 4 | ForEach-Object { $_.Extent.Text } | Where-Object { $_ -notmatch '^(\$_\w+|include\.path)$' }) -join ' ')"
    }
}

Describe 'The setup script of <Name>' -ForEach $script:ScriptCases {
    BeforeAll {
        $script:Reached = @(Get-TestReachedCommand -Path $Path -Name $Name)
        $script:Record = Get-Content ($Path -replace '\.setup\.ps1$', '.json') -Raw | ConvertFrom-Json
        $script:Declared = $script:Record.setup.PSObject.Properties['downloads']
    }
    It 'starts only programs that were judged' {
        foreach ($command in $script:Reached.Command) { if ($command) { $start = Get-TestStart -Command $command -Name $Name; if ($start) { $start | Should -BeIn $script:Judged.Keys -Because "someone has to say whether '$($command.Extent.Text)' downloads anything" } } }
    }
    It 'uses no .NET type that starts a program or uses the network' {
        foreach ($ast in $script:Reached.Ast) {
            if (-not $ast) { continue }
            $types = @($ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.TypeExpressionAst] -or $n -is [System.Management.Automation.Language.TypeConstraintAst] }, $true) | ForEach-Object { $_.TypeName.FullName })
            $types | Where-Object { $_ -match 'Net\.|Process$|WebClient|Http|wmi' } | Should -BeNullOrEmpty
        }
    }
    It 'declares a download, and asks before it' {
        $downloads = @($script:Reached.Command | Where-Object { $_ -and (Get-TestStart -Command $_ -Name $Name) -and $script:Judged[(Get-TestStart -Command $_ -Name $Name)] -eq 'downloads' })
        [bool]$script:Declared | Should -Be ([bool]$downloads.Count)
        foreach ($command in $downloads) {
            $asked = $false
            for ($node = $command.Parent; $node; $node = $node.Parent) { if ($node -is [System.Management.Automation.Language.IfStatementAst] -and $node.Clauses[0].Item1.Extent.Text -match '^Request-DFSetupDownload ') { $asked = $true } }
            $asked | Should -BeTrue -Because "'$($command.Extent.Text)' has to be inside if (Request-DFSetupDownload …)"
        }
    }
}
