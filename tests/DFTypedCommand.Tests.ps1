# Commands a tool takes only in typed lines (Private/DFTypedCommand.ps1), and the coreutils role that uses it.
BeforeAll {
    . "$PSScriptRoot/TestSupport.ps1"
    foreach ($f in Get-DFTestModuleFile) { . $f }
}

Describe 'Convert-DFTypedLine' {
    BeforeAll {
        $script:Bin = Join-Path $TestDrive 'bin'
        $null = New-Item -ItemType Directory $script:Bin -Force
        foreach ($name in 'cat', 'ls', 'rm', 'sort', 'mkdir', 'find', 'echo') { Set-Content (Join-Path $script:Bin "$name.exe") '' }
        $script:Tool = [pscustomobject]@{ name = 'unix'; executable = 'unix.exe' }
        $script:Typed = ConvertTo-DFTypedMap ('{ "cat": "Get-Content", "rm": "Remove-Item", "sort": "Sort-Object", "echo": "Write-Output", "mkdir": "New-Item", "find": {}, "tee": "Tee-Object",
            "ls": { "replaces": "Get-ChildItem", "args": ["--color=auto"] } }' | ConvertFrom-Json)
        function At([string]$Name) { "& '$(Join-Path $script:Bin "$Name.exe")'" }
    }
    BeforeEach {
        Set-DFTestXdg; Reset-DFTestSession
        Mock Enable-DFTypedLine { }
        Mock Resolve-DFToolExecutable { Join-Path $script:Bin 'unix.exe' }
        Add-DFTypedCommand -Tool $script:Tool -Typed $script:Typed
    }
    AfterEach { Restore-DFTestXdg; Remove-DFTestGlobal cat; Set-Alias cat Get-Content -Scope Global -Force }

    It 'runs the program for a name that is still PowerShell''s own' {
        Convert-DFTypedLine 'rm -rf old' | Should -Be "$(At rm) -rf old"
        Convert-DFTypedLine 'ls *.md | sort -r' | Should -Be "$(At ls) --color=auto *.md | $(At sort) -r"
        Convert-DFTypedLine 'mkdir -p a/b' | Should -Be "$(At mkdir) -p a/b"
        Convert-DFTypedLine 'find . -name x' | Should -Be "$(At find) . -name x"
    }
    It 'leaves alone a name that another tool or you defined' {
        Remove-Item alias:cat -Force
        Set-Item function:global:cat { 'bat' }
        Convert-DFTypedLine 'cat a.txt' | Should -Be 'cat a.txt'
        Remove-DFTestGlobal cat
        Set-Alias cat Get-Date -Scope Global -Force
        Convert-DFTypedLine 'cat a.txt' | Should -Be 'cat a.txt'
    }
    It 'leaves alone <Line>' -ForEach @(
        @{ Line = '' }, @{ Line = 'git rm x' }, @{ Line = 'echo-it rm' }, @{ Line = '& rm x' }, @{ Line = 'function gone { rm x }' }
        @{ Line = '"rm this" ' }, @{ Line = 'rm (' }, @{ Line = 'tee x' }, @{ Line = 'Remove-Item x # rm' }
    ) { Convert-DFTypedLine $Line | Should -Be $Line }
    It 'changes a command inside another, and in each part of a chain' {
        Convert-DFTypedLine 'echo a && rm a' | Should -Be "$(At echo) a && $(At rm) a"
        Convert-DFTypedLine 'echo (cat a)' | Should -BeLike "*$([WildcardPattern]::Escape("$(At echo) (__DFQuote ($(At cat) a))"))*"
        Convert-DFTypedLine 'gci | % { rm $_ }' | Should -BeLike "gci | % { & { *$([WildcardPattern]::Escape("$(At rm) (__DFQuote `$_)"))* }"
    }
    It 'hands quoted wildcards and variables through in quotes, as valid PowerShell' {
        foreach ($case in @(
            @("rm '*.txt'", "(__DFQuote '*.txt')"), @('rm $file', '(__DFQuote $file)'), @('rm "$a*"', '(__DFQuote "$a*")'), @("rm 'a'*", "((__DFQuote 'a') + `"*`")"),
            @("rm 'a''b*'x", "((__DFQuote 'a''b*') + `"x`")"), @("cat x | sort '*'", '$input | '), @('rm $i.path', '(__DFQuote $i.path)'), @('ls --hide="*.t"', '--hide="*.t"'),
            @("echo (cat '*') '?'", "(__DFQuote (")
        )) {
            $new = Convert-DFTypedLine $case[0]
            $new | Should -BeLike "*$([WildcardPattern]::Escape($case[1]))*" -Because $case[0]
            $new | Should -Match "PSNativeCommandArgumentPassing = 'Legacy'"
            $errors = $null; $null = [Management.Automation.Language.Parser]::ParseInput($new, [ref]$null, [ref]$errors)
            $errors | Should -BeNullOrEmpty -Because $new
        }
    }
    It 'needs no block for plain arguments: <Line>' -ForEach @(@{ Line = "rm 'a b'" }, @{ Line = 'rm $dir/*' }, @{ Line = 'rm -- -x' }, @{ Line = 'rm @names' }) {
        Convert-DFTypedLine $Line | Should -Be ($Line -replace '^rm', (At rm))
    }
}

Describe 'Enable-DFTypedLine' {
    BeforeEach { Set-DFTestXdg; Reset-DFTestSession; Mock Get-DFCoreutilsShadowSet { @() } }
    AfterEach { Restore-DFTestXdg; Remove-DFTestGlobal PSConsoleHostReadLine }
    It 'changes what the reader returns, once, and lets the reader see your last command''s result' {
        Set-Item function:global:PSConsoleHostReadLine { $ok = $?; "rm $ok" }
        Mock Convert-DFTypedLine { "[$Line]" }
        Enable-DFTypedLine; $first = ${function:global:PSConsoleHostReadLine}
        Enable-DFTypedLine
        [object]::ReferenceEquals($first, ${function:global:PSConsoleHostReadLine}) | Should -BeTrue
        $first | Should -Not -BeNullOrEmpty
        Get-Item 'no-such-file' -ErrorAction Ignore; $line = PSConsoleHostReadLine
        $line | Should -Match 'rm False'
    }
    It 'leaves the coreutils names to Microsoft''s code where that is loaded, but not diff' {
        $role = [pscustomobject]@{ kind = 'single'; hook = $null; behaviors = $null; emptyMembership = $true }
        $tool = [pscustomobject]@{ name = 'cu'; roles = [pscustomobject]@{ coreutils = [pscustomobject]@{ env = $null; aliases = $null; flags = $null; legacy = $false; typed = ConvertTo-DFTypedMap ('{ "rm": "Remove-Item" }' | ConvertFrom-Json) } } }
        Mock Add-DFTypedCommand { }
        $context = @{ RoleDb = @{ coreutils = $role }; RoleWinners = @{ coreutils = [pscustomobject]@{ Winner = 'cu'; Reason = 'sole' } } }
        Mock Get-DFCoreutilsShadowSet { @('cat') }
        $null = Invoke-DFWonRoles -Tool $tool -Context $context
        Should -Invoke Add-DFTypedCommand -Times 0 -Exactly
        Mock Get-DFCoreutilsShadowSet { @() }
        $null = Invoke-DFWonRoles -Tool $tool -Context $context
        Should -Invoke Add-DFTypedCommand -Times 1 -Exactly
    }
}

Describe 'the coreutils role' {
    BeforeAll {
        $script:Db = Import-DFToolDb -ToolsPath "$PSScriptRoot/../Tools" -Force
        $script:Names = (Get-Content "$PSScriptRoot/data/coreutils-commands.json" -Raw | ConvertFrom-Json).commands
    }
    It 'gives <_> the same commands, each a real one that says what it replaces' -ForEach 'coreutils', 'uutils' {
        $block = $script:Db[$_].roles.coreutils
        ($block | Select-Object aliases, typed | ConvertTo-Json -Depth 6) | Should -Be ($script:Db['uutils'].roles.coreutils | Select-Object aliases, typed | ConvertTo-Json -Depth 6)
        foreach ($entry in $block.typed.PSObject.Properties) {
            $entry.Name | Should -BeIn $script:Names
            Get-Command $entry.Value.replaces -CommandType Cmdlet | Should -Not -BeNullOrEmpty
        }
    }
    It 'keeps la and ll with eza, whichever comes first' {
        Set-DFTestXdg; Reset-DFTestSession
        $eza = [pscustomobject]@{ name = 'eza' }; $unix = [pscustomobject]@{ name = 'uutils' }
        $ezaAlias = '{ "ll": { "command": "eza", "args": ["--long"] } }' | ConvertFrom-Json
        $unixAlias = [pscustomobject]@{ ll = $script:Db['uutils'].roles.coreutils.aliases.ll }
        Mock Test-DFCommandExists { $false }
        try {
            foreach ($order in @(@($eza, $ezaAlias), @($unix, $unixAlias)), @(@($unix, $unixAlias), @($eza, $ezaAlias))) {
                $script:DFToolAliasesMade = $null; $script:DFToolAliasMaker = $null; Remove-DFTestGlobal ll
                foreach ($step in $order) { Register-DFToolAliases -Tool $step[0] -Aliases $step[1] }
                $script:DFToolAliasMaker['ll'] | Should -Be 'eza'
            }
        } finally { Restore-DFTestXdg; Remove-DFTestGlobal ll }
    }
}

Describe 'coreutils.setup.ps1' {
    BeforeEach {
        Set-DFTestXdg; Reset-DFTestSession; Set-DFTestConfig @{ Tools = @('bat', 'eza', 'coreutils') }
        Mock Get-DFCoreutilsShadowSet { @('cat', 'ls', 'la', 'rm', 'touch', 'env') }
        Mock Get-Command { [pscustomobject]@{ Source = 'C:\Program Files\cu\coreutils-manager.exe' } } -ParameterFilter { $Name -eq 'coreutils-manager.exe' }
        Mock Get-Command { } -ParameterFilter { $Name -ne 'coreutils-manager.exe' }
        Mock Get-DFElevationMethod { [pscustomobject]@{ Method = 'Direct'; Tool = $null } }
        Mock Complete-DFToolSetup { }
        Mock Write-Host { }
        Mock Get-DFSetupEntry { @{ undo = @{ installed = @{ source = 'winget' } } } }
        $script:Exit = 0
        $script:On = @{ cat = $true; ls = $true; rm = $true }
        Mock Get-DFCommandSwitchState { $script:On.Clone() }
        Mock Invoke-DFManagerCommand { $script:Ran = $Argv -join ' '; if (-not $script:Exit) { $Argv | Select-Object -Skip 2 | ForEach-Object { $script:On[$_] = $false } }; [pscustomobject]@{ ExitCode = $script:Exit; Output = '' } }
        $script:Ran = ''
        $script:Setup = "$PSScriptRoot/../Tools/coreutils.setup.ps1"
    }
    AfterEach { Restore-DFTestXdg; Set-DFTestConfig $null }
    It 'turns off what bat and eza have, and nothing else' {
        . $script:Setup
        $script:Ran | Should -Be 'C:\Program Files\cu\coreutils-manager.exe disable cat ls'
        Should -Invoke Complete-DFToolSetup -Times 1 -Exactly
    }
    It 'turns nothing off without them' {
        Set-DFTestConfig @{ Tools = @('coreutils') }
        . $script:Setup
        $script:Ran | Should -Be ''
    }
    It 'leaves a coreutils that was there already as it is' {
        Mock Get-DFSetupEntry { @{} }
        . $script:Setup
        $script:Ran | Should -Be ''
        Should -Invoke Complete-DFToolSetup -Times 1 -Exactly
    }
    It 'fails, and doesn''t count as set up, when the names can''t be turned off' {
        $script:Exit = 1
        { . $script:Setup } | Should -Throw "*disable failed for cat, ls (exit code 1)*"
        Should -Invoke Complete-DFToolSetup -Times 0 -Exactly
    }
}
