#Requires -Version 7.2
# What a new shell loads: Tools decides, and the record adds only what a program needs
# (docs/superpowers/specs/2026-12-31-tools-decide-loading-design.md). The config's mistakes are here too.
Set-StrictMode -Version Latest
BeforeAll {
    . "$PSScriptRoot/TestSupport.ps1"
    foreach ($f in Get-DFTestModuleFile) { . $f }

    function Set-TestRecord([string]$Name, [hashtable]$Field = @{}) {
        $record = @{ name = $Name; executable = "$Name.exe"; packages = @{ scoop = $Name } }
        foreach ($key in $Field.Keys) { $record[$key] = $Field[$key] }
        $record | ConvertTo-Json -Depth 8 | Set-Content (Join-Path $script:Tools "$Name.json")
    }
    function Set-TestConfigFile([string]$Text) { $path = Get-DFConfigFilePath; $null = New-Item -ItemType Directory -Force (Split-Path $path); Set-Content -LiteralPath $path $Text }
    function Set-TestEntry([hashtable]$Entries) { Update-DFMachineRecord { param([hashtable]$Tools) foreach ($name in $Entries.Keys) { $Tools[$name] = $Entries[$name] } } }
    function New-TestEntry([string]$By = 'config', [hashtable]$More = @{}) { [ordered]@{ state = 'ready'; requestedBy = $By } + $More }
    function Get-TestEntry([string]$Name) { (Get-DFMachineRecordState).Tools[$Name] }
    # A new shell: what it says, and what it loaded, in order.
    function Start-TestShell([object]$Config) {
        Reset-DFTestSession; $script:DFSessionConfig = @{}; $script:DFSessionConfigured = $false; $script:DFConfigFromFile = $false
        $with = if ($null -ne $Config) { @{ Config = $Config } } else { @{} }
        $script:Said = Start-DFSession @with -ToolsPath $script:Tools 3>&1 6>$null | Out-String -Width 400
        $script:Loaded = @(if ($script:DFSessionStatus) { $script:DFSessionStatus.Values | Where-Object State -EQ 'Active' | ForEach-Object Name })
    }
    function Get-TestReason([string]$Name) { "$($script:DFSessionStatus[$Name].State) $($script:DFSessionStatus[$Name].RequestedBy)" }
    function Install-Test([hashtable]$With) { Install-DFTool @With -PassThru -ToolsPath $script:Tools -ErrorAction SilentlyContinue -ErrorVariable script:Problem -WarningVariable script:Warned 3>$null 2>$null 6>$null }
}

Describe 'What a new shell loads' {
    BeforeEach {
        Remove-Item (Join-Path $TestDrive '*') -Recurse -Force -ErrorAction Ignore
        Set-DFTestXdg; Reset-DFTestSession; Set-DFTestConfig $null
        $script:Tools = Join-Path $TestDrive 'Tools'; $null = New-Item -ItemType Directory -Force $script:Tools
        foreach ($name in 'bat', 'glow', 'zoxide') { Set-TestRecord $name }
        Set-TestRecord scoop @{ installs = @{ from = 'scoop'; install = @('scoop', 'install', '{id}'); remove = @('scoop', 'uninstall', '{id}'); list = 'Get-TestInstalled' } }
        # cargo comes with rustup, and its programs are only found once it has loaded.
        Set-TestRecord rustup
        $cargo = @{ name = 'cargo'; executable = 'cargo.exe'; packages = @{}; requires = @('rustup')
            installs = @{ from = 'crates'; install = @('cargo', 'install', '{id}'); foundAfterLoad = $true }
        }
        $cargo | ConvertTo-Json -Depth 8 | Set-Content (Join-Path $script:Tools 'cargo.json')
        foreach ($name in 'hexyl', 'tokei') { Set-TestRecord $name @{ packages = @{ crates = $name; scoop = $name } }; }
        # fnm installs node, and isn't finished without one.
        Set-TestRecord fnm @{ installs = @{ from = 'fnm'; install = @('fnm', 'install', '{id}'); foundAfterLoad = $true }
            verify                     = @(@{ path = '${XDG_DATA_HOME}/fnm/default'; message = 'no default node'; finish = @{ tool = 'node'; source = 'fnm' } })
        }
        Set-TestRecord node @{ packages = @{ fnm = '--lts'; scoop = 'nodejs' } }
        $script:Installed = @('scoop.exe', 'bat.exe', 'glow.exe', 'zoxide.exe')
        $script:Calls = [System.Collections.Generic.List[string]]::new()
        Mock Test-DFToolAvailable { $Executable -in $script:Installed }
        Mock Import-DFManagerOps {}
        function script:Get-TestInstalled { foreach ($file in $script:Installed) { [pscustomobject]@{ Id = [IO.Path]::GetFileNameWithoutExtension($file); Installed = '1.0'; Available = $null } } }
        Mock Invoke-DFManagerCommand { $script:Calls.Add($Argv -join ' '); $script:Installed += "$($Argv[2]).exe"; [pscustomobject]@{ ExitCode = 0; Output = '' } }
        Mock Update-DFPathFromRegistry {}
        Mock Test-DFElevated { $false }
        Mock Write-DFConflictNotice {}
        Mock Test-DFInteractiveHost { $false }
    }
    AfterEach { Set-DFTestConfig $null; Restore-DFTestXdg }

    Context 'Tools' {
        It 'loads what it names, and nothing else from the record' {
            Set-TestEntry @{ bat = (New-TestEntry); glow = (New-TestEntry manual); zoxide = (New-TestEntry dependency) }
            Start-TestShell @{ Tools = @('bat') }
            $script:Loaded | Should -Be 'bat'
            $script:Said | Should -BeNullOrEmpty
        }
        It '<Tools> loads <Expected>, and the status says why' -ForEach @(
            @{ Tools = '+manual'; Expected = 'glow' }
            @{ Tools = '+managed'; Expected = 'bat', 'glow', 'zoxide' }
            @{ Tools = '+MANUAL'; Expected = 'glow' }
        ) {
            Set-TestEntry @{ bat = (New-TestEntry); glow = (New-TestEntry manual); zoxide = (New-TestEntry dependency) }
            Start-TestShell @{ Tools = @($Tools) }
            $script:Loaded | Sort-Object | Should -Be $Expected
            Get-TestReason glow | Should -Be "Active $Tools"
        }
        It 'counts a tool as asked for by Tools when a record group has it too, in any order' {
            Set-TestEntry @{ glow = (New-TestEntry manual) }
            foreach ($list in @('+manual', 'glow'), @('glow', '+manual')) {
                Start-TestShell @{ Tools = $list }
                Get-TestReason glow | Should -Be 'Active Tools'
                $script:Loaded.Count | Should -Be 1
            }
        }
        It 'says nothing about a tool from a record group that is gone' {
            Set-TestEntry @{ bat = (New-TestEntry); glow = (New-TestEntry manual) }
            $script:Installed = @('bat.exe')
            Start-TestShell @{ Tools = @('+managed', '+manual') }
            $script:Loaded | Should -Be 'bat'
            $script:Said | Should -BeNullOrEmpty
            Get-DFToolStatus -Missing | Should -BeNullOrEmpty
        }
        It 'names one that a tool on this PC requires, and that tool doesn''t load without it: Tools = <Tools>' -ForEach @(
            @{ Tools = 'wants'; Wants = 'config' }, @{ Tools = 'wants', '+manual'; Wants = 'config' }, @{ Tools = '+managed'; Wants = 'config' }, @{ Tools = '+manual'; Wants = 'manual' }
        ) {
            Set-TestRecord wants @{ requires = @('glow') }
            $script:Installed = @('scoop.exe', 'wants.exe')
            Set-TestEntry @{ wants = (New-TestEntry $Wants); glow = (New-TestEntry manual) }
            Start-TestShell @{ Tools = @($Tools) }
            $script:Loaded | Should -Not -Contain 'wants'
            $script:DFSessionStatus['wants'].State | Should -Be 'Blocked'
            $script:Said | Should -Match "isn't installed: glow"
        }
        It 'says nothing when the tool that requires it is gone too' {
            Set-TestRecord wants @{ requires = @('glow') }
            $script:Installed = @('scoop.exe', 'bat.exe')
            Set-TestEntry @{ wants = (New-TestEntry manual); bat = (New-TestEntry) }
            Start-TestShell @{ Tools = @('bat', '+manual') }
            $script:Loaded | Should -Be 'bat'
            $script:Said | Should -BeNullOrEmpty
            @($script:DFSessionStatus.Keys) | Should -Be 'bat'
        }
        It 'explains a record group in ExcludeTools or Install-DFTool, and goes on without it' {
            Set-TestEntry @{ glow = (New-TestEntry manual) }
            Start-TestShell @{ Tools = @('bat', 'glow'); ExcludeTools = @('+manual') }
            $script:Said | Should -Match "ExcludeTools names '\+manual', which only works in Tools"
            $script:Loaded | Should -Be 'bat', 'glow'
            Install-DFTool '+managed' -ToolsPath $script:Tools 3>&1 6>$null | Out-String -Width 300 | Should -Match "Install-DFTool names '\+managed', which only works in Tools"
        }
        It 'warns once about a record that can''t be read, and its groups are empty: <Case>' -ForEach @(@{ Case = '+manual'; Config = @{ Tools = @('bat', '+manual') } }, @{ Case = 'no Tools line'; Config = @{ Theme = 'nord' } }) {
            $null = New-Item -ItemType Directory -Force (Split-Path (Get-DFMachineRecordPath)); Set-Content (Get-DFMachineRecordPath) '{ bad' -NoNewline
            Start-TestShell $Config
            $script:Loaded | Should -Be @(if ($Config.Tools) { 'bat' })
            [regex]::Matches($script:Said, "can't be read|can't read").Count | Should -Be 1
            Get-Content (Get-DFMachineRecordPath) -Raw | Should -Be '{ bad'
        }
        It 'leaves a tool you took out active in an open shell, and says so; a helper that is still needed isn''t named' {
            $script:Installed += 'rustup.exe', 'cargo.exe', 'hexyl.exe'
            Set-TestEntry @{ hexyl = (New-TestEntry config @{ needs = @('cargo') }); cargo = (New-TestEntry dependency); rustup = (New-TestEntry dependency) }
            Start-TestShell @{ Tools = @('bat', 'hexyl') }
            $said = Start-DFSession -Config @{ Tools = @('hexyl') } -ToolsPath $script:Tools 3>&1 | Out-String
            $said | Should -Match 'DotForge: bat is no longer requested'
        }
    }

    Context 'a mistake in the config' {
        BeforeEach { Set-TestEntry @{ bat = (New-TestEntry); glow = (New-TestEntry manual) } }
        It 'loads nothing, and says what to correct: <Case>' -ForEach @(
            @{ Case = 'a missing bracket'; Text = "@{`n    Tools = @('bat'`n}"; Say = 'line \d.*\n.*Missing closing' }
            @{ Case = 'code'; Text = '@{ Tools = @((Get-Date).ToString()) }'; Say = "Mistake  can't read it" }
            @{ Case = 'an empty file'; Text = ''; Say = 'Mistake' }
            @{ Case = 'a number'; Text = '@{ Tools = 5 }'; Say = 'Tools has to be a tool name or a list' }
            @{ Case = 'a table'; Text = "@{ Tools = @{ bat = 1 } }"; Say = 'Tools has to be a tool name or a list' }
            @{ Case = 'Tool'; Text = "@{ Tool = @('bat') }"; Say = "'Tool' isn't a setting\. Did you mean 'Tools'\?" }
            @{ Case = 'Tols'; Text = "@{ Tols = @('bat') }"; Say = "Did you mean 'Tools'\?" }
        ) {
            Set-TestConfigFile $Text
            Start-TestShell
            $script:Loaded | Should -BeNullOrEmpty
            $script:Said | Should -Match 'nothing was loaded, because the config has a mistake in it'
            $script:Said | Should -Match $Say
            $script:Said | Should -Match 'To fix .+ then open a new shell\.'
            @([regex]::Matches($script:Said, 'DotForge:')).Count | Should -Be 1 -Because 'one message is enough'
            (Get-DFToolStatus 3>&1 | Out-String) | Should -Match 'nothing was loaded'
        }
        It 'loads nothing without a config file, and says what to put in one' {
            Start-TestShell
            $script:Loaded | Should -BeNullOrEmpty
            $script:Said | Should -Match "there is no config file yet\.\s+To fix   Make .+config\.psd1.+Tools = @\("
        }
        It 'says the same about -Config: <Case>' -ForEach @(@{ Case = 'Tool'; Config = @{ Tool = @('bat') } }, @{ Case = '$null in it'; Config = @{ Tools = $null } }) {
            Start-TestShell $Config
            $script:Loaded | Should -BeNullOrEmpty
            $script:Said | Should -Match 'Where    the settings passed to Start-DFSession -Config'
        }
        It 'starts with a config file another program keeps locked, and says it can''t read it' {
            Set-TestConfigFile "@{ Tools = @('bat') }"
            $locked = [IO.File]::Open((Get-DFConfigFilePath), 'Open', 'ReadWrite', 'None')
            $Error.Clear()
            try { $ErrorActionPreference = 'Stop'; Start-TestShell } finally { $locked.Dispose() }
            $script:Said | Should -Match "can't read it"
            $script:Said | Should -Not -Match 'no settings|line \d'
            $script:Loaded | Should -BeNullOrEmpty
        }
        It 'ignores Defaults when it isn''t a table, says so once, and it still counts as a mistake' {
            Start-TestShell @{ Tools = @('bat'); Defaults = 'less' }
            $script:Loaded | Should -Be 'bat'
            @([regex]::Matches($script:Said, 'Defaults')).Count | Should -Be 1
            (Get-DFConfigProblem).Text | Should -Match '^Defaults has to be a table'
        }
        It 'names an unknown role once' {
            Start-TestShell @{ Tools = @('bat'); Defaults = @{ pagr = 'less' } }
            @([regex]::Matches($script:Said, 'pagr')).Count | Should -Be 1
            $script:Said | Should -Match "did you mean 'pager'"
        }
        It 'says what to pass when -Config is empty' {
            (Start-DFSession -Config $null -ToolsPath $script:Tools 3>&1 | Out-String) | Should -Match 'there are no settings in it'
        }
        It 'loads the others with one unknown name, and everything with another setting misspelled: <Case>' -ForEach @(
            @{ Case = 'a tool'; Config = @{ Tools = @('bat', 'zoxyde') }; Say = "did you mean 'zoxide'" }
            @{ Case = 'a group'; Config = @{ Tools = @('bat', '+manuel') }; Say = "did you mean '\+manual'" }
            @{ Case = 'a setting'; Config = @{ Tools = @('bat'); Themee = 'nord' }; Say = "did you mean 'Theme'" }
            @{ Case = 'a role'; Config = @{ Tools = @('bat'); Defaults = @{ pagr = 'less' } }; Say = "did you mean 'pager'" }
        ) {
            Start-TestShell $Config
            $script:Loaded | Should -Be 'bat'
            $script:Said | Should -Match $Say
        }
        It 'takes the real Tools when there is a misspelled one too, and warns about that' {
            Start-TestShell @{ Tool = @('glow'); Tools = @('bat') }
            $script:Loaded | Should -Be 'bat'
            $script:Said | Should -Match "unknown config key 'Tool'"
        }
        It 'without a Tools line: the tools you installed by name; with an empty one: nothing, and no warning' {
            Start-TestShell @{ Theme = 'nord' }
            $script:Loaded | Should -Be 'glow'
            Start-TestShell @{ Tools = @() }
            $script:Loaded | Should -BeNullOrEmpty
            $script:Said | Should -BeNullOrEmpty
        }
        It 'takes a single name without a list' {
            Start-TestShell @{ Tools = 'bat' }
            $script:Loaded | Should -Be 'bat'
        }
        It 'an open shell keeps its tools and its settings when the config breaks' {
            Set-TestConfigFile "@{ Tools = @('bat'); Theme = 'nord' }"
            Start-TestShell
            Set-TestConfigFile "@{ Tools = @('bat' "
            $said = Start-DFSession -ToolsPath $script:Tools 3>&1 | Out-String
            $said | Should -Match 'nothing was loaded'
            $said | Should -Not -Match 'no longer requested'
            Test-DFToolActive bat | Should -BeTrue
            Get-DFConfig Theme | Should -Be 'nord'
        }
    }

    Context 'Install-DFTool' {
        It 'stops on a config it can''t use, and the record stays as it was: <Text>' -ForEach @(
            @{ Text = "@{ Tools = @('glow' " }, @{ Text = '@{ Tools = 5 }' }, @{ Text = "@{ Tool = @('glow') }" }
        ) {
            Set-TestEntry @{ bat = (New-TestEntry) }
            $before = Get-Content (Get-DFMachineRecordPath) -Raw
            Set-TestConfigFile $Text
            Install-Test @{ Name = 'glow' } | Should -BeNullOrEmpty
            "$script:Problem" | Should -Match 'nothing was changed, because the config has a mistake in it'
            Get-Content (Get-DFMachineRecordPath) -Raw | Should -Be $before
            Set-TestConfigFile "@{ Tools = @('glow') }"
            (Install-Test @{ Name = 'glow' }).Tool | Should -Be 'glow' -Because 'the corrected file counts at once'
            (Get-TestEntry glow)['requestedBy'] | Should -Be 'config'
        }
        It 'stops too when the settings passed to Start-DFSession can''t be used' {
            Start-TestShell @{ Tool = @('glow') }
            Install-Test @{ Name = 'glow' } | Should -BeNullOrEmpty
            "$script:Problem" | Should -Match 'nothing was changed'
        }
        It 'says to run Start-DFSession again, which is what helps then' {
            Start-TestShell @{ Tool = @('bat') }
            Install-Test @{ Name = 'bat' }
            "$script:Problem" | Should -Match 'then run Start-DFSession again with them'
        }
        It 'marks a tool as installed by name when the config file was deleted in the meantime' {
            Set-TestConfigFile "@{ Tools = @('glow') }"
            Start-TestShell
            Remove-Item (Get-DFConfigFilePath)
            Install-Test @{ Name = 'glow' }
            (Get-TestEntry glow)['requestedBy'] | Should -Be 'manual'
        }
        It 'goes on with an unknown name in the config, and warns' {
            Set-TestConfigFile "@{ Tools = @('bat', 'zoxyde') }"
            (Install-Test @{ Name = 'glow' }).Tool | Should -Be 'glow'
            "$script:Warned" | Should -Match "unknown tool 'zoxyde'"
        }
        It 'says where to add a tool you installed by name: <Case>' -ForEach @(
            @{ Case = 'the config file'; File = "@{ Tools = @('bat') }"; Say = "glow is loaded in this shell only\. For every new shell, add 'glow' or '\+manual' to Tools in .+config\.psd1\." }
            @{ Case = 'no file yet'; File = ''; Say = "glow is loaded in this shell only\. For every new shell, make .+config\.psd1 with this line: @\{ Tools = @\('\+manual'\) \}" }
            @{ Case = 'nothing with +manual'; File = "@{ Tools = @('+manual') }"; Say = '' }
            @{ Case = 'nothing without a Tools line'; File = "@{ Theme = 'nord' }"; Say = '' }
            @{ Case = 'nothing when another tool loads it'; File = "@{ Tools = @('wants') }"; Say = '' }
        ) {
            Set-TestRecord wants @{ requires = @('glow') }
            if ($File) { Set-TestConfigFile $File }
            $text = Install-DFTool glow -ToolsPath $script:Tools 3>$null 6>&1 | Out-String -Width 400
            if ($Say) { $text | Should -Match $Say } else { $text | Should -Not -Match 'new shell' }
        }
        It 'says it again the next time, when nothing was installed' {
            Set-TestConfigFile "@{ Tools = @('bat') }"
            $null = Install-Test @{ Name = 'glow' }
            Install-DFTool glow, zoxide -ToolsPath $script:Tools 3>$null 6>&1 | Out-String -Width 400 |
                Should -Match "glow, zoxide are loaded in this shell only\. For every new shell, add 'glow', 'zoxide', or only '\+manual', to Tools"
        }
    }

    Context 'what a program needs' {
        It 'records the manager it is only found with, and drops that when it comes from somewhere else' {
            $script:Installed += 'rustup.exe', 'cargo.exe'
            Set-TestConfigFile "@{ Tools = @('hexyl'); InstallVia = @{ hexyl = 'crates' } }"
            $null = Install-Test @{ Name = 'hexyl' }
            $script:Calls | Should -Be 'cargo install hexyl'
            @((Get-TestEntry hexyl)['needs']) | Should -Be 'cargo'
            $script:Installed = @($script:Installed | Where-Object { $_ -ne 'hexyl.exe' })
            Set-TestConfigFile "@{ Tools = @('hexyl'); InstallVia = @{ hexyl = 'scoop' } }"
            $null = Install-Test @{ Name = 'hexyl' }
            (Get-TestEntry hexyl).Contains('needs') | Should -BeFalse
            (Get-TestEntry hexyl)['source'] | Should -Be 'scoop'
            Start-TestShell
            $script:Loaded | Should -Be 'hexyl'
        }
        It 'keeps what it noted when the setup fails and the program can''t be uninstalled again' {
            $script:Installed += 'rustup.exe', 'cargo.exe'
            Set-Content (Join-Path $script:Tools 'hexyl.setup.ps1') "throw 'no'"
            Set-TestConfigFile "@{ Tools = @('hexyl'); InstallVia = @{ hexyl = 'crates' } }"
            (Install-Test @{ Name = 'hexyl' }).Result | Should -Be 'NotSetUp'
            "$((Get-TestEntry hexyl)['source']) $(@((Get-TestEntry hexyl)['needs']))" | Should -Be 'crates cargo'
        }
        It 'loads it first, with what that requires, and stops when nothing needs it' {
            $script:Installed += 'rustup.exe', 'cargo.exe', 'hexyl.exe', 'tokei.exe'
            Set-TestEntry @{ hexyl = (New-TestEntry config @{ needs = @('cargo') }); tokei = (New-TestEntry config @{ needs = @('cargo') })
                cargo = (New-TestEntry dependency); rustup = (New-TestEntry dependency)
            }
            Start-TestShell @{ Tools = @('hexyl', 'tokei') }
            $script:Loaded[0..1] | Should -Be 'rustup', 'cargo'
            $script:Loaded | Should -HaveCount 4
            Get-TestReason cargo | Should -Be 'Active needed by hexyl'
            Start-TestShell @{ Tools = @('tokei') }
            $script:Loaded | Should -Be 'rustup', 'cargo', 'tokei'
            Start-TestShell @{ Tools = @('bat') }
            $script:Loaded | Should -Be 'bat'
        }
        It 'loads the program without an excluded helper, and names it only when the program isn''t found' {
            $script:Installed += 'rustup.exe', 'cargo.exe', 'hexyl.exe'
            Set-TestEntry @{ hexyl = (New-TestEntry config @{ needs = @('cargo') }); cargo = (New-TestEntry dependency); rustup = (New-TestEntry dependency) }
            Start-TestShell @{ Tools = @('hexyl'); ExcludeTools = @('cargo') }
            $script:Loaded | Should -Be 'hexyl'
            $script:Installed = @($script:Installed | Where-Object { $_ -ne 'hexyl.exe' })
            Start-TestShell @{ Tools = @('bat', 'hexyl'); ExcludeTools = @('cargo') }
            (Get-DFToolStatus hexyl).State | Should -Be 'Missing'
            (Get-DFToolStatus hexyl).Detail | Should -Match 'it was installed with cargo, which is excluded'
            $script:Loaded | Should -Be 'bat'
        }
        It 'loads the program when something its helper requires is excluded, and the helper stays out' {
            $script:Installed += 'rustup.exe', 'cargo.exe', 'hexyl.exe'
            Set-TestEntry @{ hexyl = (New-TestEntry config @{ needs = @('cargo') }); cargo = (New-TestEntry dependency); rustup = (New-TestEntry dependency) }
            Start-TestShell @{ Tools = @('hexyl'); ExcludeTools = @('rustup') }
            $script:Loaded | Should -Be 'hexyl'
            (Get-DFToolStatus cargo).Detail | Should -Match 'requires rustup, which is excluded'
            $script:Said | Should -Be ''
            $script:Installed = @($script:Installed | Where-Object { $_ -ne 'hexyl.exe' })
            Start-TestShell @{ Tools = @('bat', 'hexyl'); ExcludeTools = @('rustup') }
            (Get-DFToolStatus hexyl).Detail | Should -Match "it was installed with cargo, which isn't loaded"
        }
        It 'reports the program, not its helper, when both are gone' {
            Set-TestEntry @{ hexyl = (New-TestEntry config @{ needs = @('cargo') }); cargo = (New-TestEntry dependency) }
            Start-TestShell @{ Tools = @('bat', 'hexyl') }
            @(Get-DFToolStatus -Missing).Name | Should -Be 'hexyl'
            (Get-DFToolStatus hexyl).Detail | Should -Match "it was installed with cargo, which isn't loaded"
            $script:Loaded | Should -Be 'bat'
        }
        It 'a sync doesn''t bring back a helper that is gone' {
            $script:Installed += 'hexyl.exe'
            Set-TestConfigFile "@{ Tools = @('bat', 'hexyl') }"
            Set-TestEntry @{ bat = (New-TestEntry); hexyl = (New-TestEntry config @{ needs = @('cargo') }) }
            $null = Sync-DFTool -Confirm:$false -ToolsPath $script:Tools 3>$null 6>$null
            $script:Calls | Should -BeNullOrEmpty
        }
        It 'never goes in a circle: a runtime from npm, in a package manager that requires a runtime' {
            Set-TestRecord pnpm @{ requires = @('role:js-runtime'); installs = @{ from = 'npm'; install = @('pnpm', 'add', '-g', '{id}'); foundAfterLoad = $true } }
            Set-TestRecord bun @{ packages = @{ npm = 'bun' }; roles = @{ 'js-runtime' = @{} } }
            $script:Installed += 'pnpm.exe', 'bun.exe'
            Set-TestEntry @{ pnpm = (New-TestEntry); bun = (New-TestEntry config @{ source = 'npm'; needs = @('pnpm') }) }
            Start-TestShell @{ Tools = @('bun', 'pnpm') }
            $script:Loaded | Should -Be 'pnpm', 'bun'
            $script:Said | Should -BeNullOrEmpty
        }
        It 'forgets what a removed tool needed' {
            Set-TestEntry @{ hexyl = (New-TestEntry config @{ needs = @('cargo'); artifacts = @(@{ type = 'seed'; path = 'x' }) }) }
            Clear-DFToolRequest -Name hexyl
            (Get-TestEntry hexyl).Contains('needs') | Should -BeFalse
        }
    }

    Context 'a tool that finishes another one''s setup' {
        BeforeEach {
            $script:Installed += 'fnm.exe', 'node.exe'
            $script:FromFnm = @{ fnm = (New-TestEntry); node = (New-TestEntry dependency @{ source = 'fnm'; needs = @('fnm') }) }
        }
        It 'loads with it, after it, and never in a circle: Tools = <_>' -ForEach 'fnm', 'node' {
            Set-TestEntry $script:FromFnm
            Start-TestShell @{ Tools = @($_) }
            $script:Loaded | Should -Be 'fnm', 'node'
            $script:Said | Should -Not -Match 'circular|cycle'
        }
        It 'isn''t brought along when <Case>' -ForEach @(
            @{ Case = 'it came from somewhere else'; Node = @{ source = 'scoop' }; With = @{} }
            @{ Case = 'DotForge didn''t install it'; Node = @{}; With = @{} }
            @{ Case = 'you excluded it'; Node = @{ source = 'fnm'; needs = @('fnm') }; With = @{ ExcludeTools = @('node') } }
        ) {
            Set-TestEntry @{ fnm = (New-TestEntry); node = (New-TestEntry dependency $Node) }
            Start-TestShell (@{ Tools = @('fnm') } + $With)
            $script:Loaded | Should -Be 'fnm'
        }
        It 'is missed when a tool you asked for requires it, in any order: Tools = <_>' -ForEach "'fnm', 'npm'", "'npm', 'fnm'" {
            Set-TestRecord npm @{ packages = @{}; requires = @('node') }
            $script:Installed = @('scoop.exe', 'fnm.exe')
            Set-TestEntry @{ fnm = (New-TestEntry); npm = (New-TestEntry); node = (New-TestEntry dependency @{ source = 'fnm'; needs = @('fnm') }) }
            Set-TestConfigFile "@{ Tools = @($_) }"
            Start-TestShell
            $script:Said | Should -Match "aren't installed: .*node"
            Get-TestReason node | Should -Be 'Missing requires (npm)'
            Sync-DFTool -WhatIf -ToolsPath $script:Tools 3>$null 6>&1 | Out-String -Width 300 | Should -Match 'fnm: node'
        }
        It 'counts as asked for, with what it requires, when a tool in Tools requires it by way of another' {
            Set-TestRecord wants @{ requires = @('npm') }
            Set-TestRecord npm @{ packages = @{}; requires = @('node') }
            Set-TestRecord node @{ packages = @{ fnm = '--lts' }; requires = @('glow') }
            $script:Installed = @('scoop.exe', 'fnm.exe', 'wants.exe', 'npm.exe', 'node.exe')
            Set-TestEntry @{ fnm = (New-TestEntry); wants = (New-TestEntry); npm = (New-TestEntry dependency); node = (New-TestEntry dependency @{ source = 'fnm'; needs = @('fnm') }); glow = (New-TestEntry dependency) }
            Set-TestConfigFile "@{ Tools = @('fnm', 'wants') }"
            Sync-DFTool -WhatIf -ToolsPath $script:Tools 3>$null 6>&1 | Out-String -Width 300 | Should -Match 'scoop: glow'
        }
        It 'isn''t installed or missed when it is gone' {
            Set-TestEntry $script:FromFnm
            $script:Installed = @($script:Installed | Where-Object { $_ -ne 'node.exe' })
            Start-TestShell @{ Tools = @('fnm') }
            $script:Loaded | Should -Be 'fnm'
            Get-DFToolStatus -Missing | Should -BeNullOrEmpty
            $script:Calls | Should -BeNullOrEmpty
        }
    }
}

# The real module and the real records, in a PowerShell of its own: a program in cargo's folder is found because its helper loads.
Describe 'A program from cargo, in a new PowerShell process' -Skip:(-not $IsWindows) {
    It 'is found with only the program in Tools, and cargo stays out without it' {
        $root = (Resolve-Path "$PSScriptRoot/..").Path
        $base = Join-Path $TestDrive 'shell'
        $xdg = @{}; foreach ($kind in 'CONFIG', 'DATA', 'STATE', 'CACHE') { $xdg["XDG_${kind}_HOME"] = Join-Path $base $kind; $null = New-Item -ItemType Directory -Force $xdg["XDG_${kind}_HOME"] }
        $tools = Join-Path $base 'bin'; $cargoBin = Join-Path $xdg.XDG_DATA_HOME 'cargo/bin'; $null = New-Item -ItemType Directory -Force $tools, $cargoBin, (Join-Path $xdg.XDG_STATE_HOME 'dotforge')
        foreach ($file in "$tools/rustup.exe", "$cargoBin/cargo.exe", "$cargoBin/hexyl.exe") { Set-Content $file 'x' }
        $entry = { param($by, $more = @{}) @{ state = 'ready'; requestedBy = $by } + $more }
        @{ schema = 1; machine = (Get-DFMachineId); tools = @{ hexyl = (& $entry config @{ source = 'crates'; needs = @('cargo') }); cargo = (& $entry dependency); rustup = (& $entry dependency) } } |
            ConvertTo-Json -Depth 6 | Set-Content (Join-Path $xdg.XDG_STATE_HOME 'dotforge/tools.json')
        $script = Join-Path $base 'shell.ps1'
        Set-Content $script @'
param($Root, $Tools, $Base)
foreach ($kind in 'CONFIG', 'DATA', 'STATE', 'CACHE') { Set-Item "Env:XDG_${kind}_HOME" (Join-Path $Base $kind) }
foreach ($name in 'CARGO_HOME', 'RUSTUP_HOME') { Set-Item "Env:$name" $null }
$Env:Path = "$Base\bin;$Env:SystemRoot\System32"
Import-Module "$Root/DotForge.psd1"
Start-DFSession -Config @{ Tools = @($Tools); SkipConflictCheck = $true } 3>$null 6>$null
"$((Get-Command hexyl -CommandType Application -ErrorAction Ignore).Source)|$(@(Get-DFToolStatus 3>$null | Where-Object State -eq 'Active' | ForEach-Object Name | Sort-Object) -join ',')"
'@
        $with = pwsh -NoProfile -File $script $root hexyl $base
        $with | Should -Be "$(ConvertTo-DFPath "$cargoBin/hexyl.exe")|cargo,hexyl,rustup"
        $without = pwsh -NoProfile -File $script $root hyperfine $base
        $without | Should -Be '|'
    }
}
