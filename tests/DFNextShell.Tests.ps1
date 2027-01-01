#Requires -Version 7.2
# What would a new shell load, and why? Answered from the config as it is now, with this shell left alone.
# V6 and V11 in docs/superpowers/specs/2026-12-31-tool-status-design.md.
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
    function Get-Next { Get-DFNextShell -ToolsPath $script:Tools -WarningVariable script:Warned }
    function Get-NextName { @((Get-Next).Tools.Keys | Sort-Object) -join ' ' }
    function Get-Reason([string]$Name) { (Get-Next).Tools[$Name] -join ', ' }
    function Start-TestShell {
        Reset-DFTestSession; $script:DFSessionConfig = @{}; $script:DFSessionConfigured = $false; $script:DFConfigFromFile = $false
        Start-DFSession -ToolsPath $script:Tools *> $null
        @($script:DFSessionStatus ? ($script:DFSessionStatus.Values | Where-Object State -EQ 'Active' | ForEach-Object { $_.Name } | Sort-Object) : @()) -join ' '
    }
}

Describe 'Get-DFNextShell' {
    BeforeEach {
        Remove-Item (Join-Path $TestDrive '*') -Recurse -Force -ErrorAction Ignore
        Set-DFTestXdg; Reset-DFTestSession; Set-DFTestConfig $null
        $script:Tools = Join-Path $TestDrive 'Tools'; $null = New-Item -ItemType Directory -Force $script:Tools
        foreach ($name in 'bat', 'glow', 'zoxide', 'fzf', 'rustup') { Set-TestRecord $name }
        Set-TestRecord psfzf @{ requires = @('fzf') }
        Set-TestRecord forgit @{ requires = @('fzf') }
        Set-TestRecord cargo @{ packages = @{}; requires = @('rustup'); installs = @{ from = 'crates'; install = @('cargo', 'install', '{id}'); foundAfterLoad = $true } }
        Set-TestRecord hexyl @{ packages = @{ crates = 'hexyl' } }
        Set-TestRecord fnm @{ installs = @{ from = 'fnm'; install = @('fnm', 'install', '{id}'); foundAfterLoad = $true }
            verify                     = @(@{ path = '${XDG_DATA_HOME}/fnm/default'; message = 'no default node'; finish = @{ tool = 'node'; source = 'fnm' } })
        }
        Set-TestRecord node @{ packages = @{ fnm = '--lts' } }
        Mock Get-DFGroupDb {
            $groups = [System.Collections.Specialized.OrderedDictionary]::new([StringComparer]::OrdinalIgnoreCase)
            $groups['core'] = [pscustomobject]@{ Description = 'core'; Tools = [string[]]('bat', 'zoxide', 'psfzf') }
            $groups['view'] = [pscustomobject]@{ Description = 'view'; Tools = [string[]]('bat', 'glow') }
            $groups
        }
        Mock Test-DFToolAvailable { $true }
        Mock Write-DFConflictNotice {}
        $all = @{}; foreach ($name in 'bat', 'zoxide', 'fzf', 'psfzf', 'forgit', 'rustup', 'cargo', 'fnm') { $all[$name] = New-TestEntry }
        $all['glow'] = New-TestEntry manual
        $all['hexyl'] = New-TestEntry config @{ source = 'crates'; needs = @('cargo') }
        $all['node'] = New-TestEntry dependency @{ source = 'fnm'; needs = @('fnm') }
        Set-TestEntry $all
    }
    AfterEach { Set-DFTestConfig $null; Restore-DFTestXdg }

    Context 'the config' {
        It 'can''t be used: the problem, with the line, and no tools: <Case>' -ForEach @(
            @{ Case = 'a missing bracket'; Text = "@{`n  Tools = @('bat'`n  Theme = 'x'`n}"; Kind = 'Unreadable'; Where = 'line \d' }
            @{ Case = 'Tools misspelled'; Text = "@{ Tool = @('bat') }"; Kind = 'Tools'; Where = 'config\.psd1' }
            @{ Case = 'Tools not a list of names'; Text = '@{ Tools = @{ bat = 1 } }'; Kind = 'Tools'; Where = 'config\.psd1' }
            @{ Case = 'Tools is $null'; Text = '@{ Tools = $null }'; Kind = 'Tools'; Where = 'config\.psd1' }
        ) {
            Set-TestConfigFile $Text
            $next = Get-Next
            $next.Problem.Kind | Should -Be $Kind
            $next.Problem.Where | Should -Match $Where
            $next.Tools.Count | Should -Be 0
        }
        It 'names something that doesn''t exist: right for the others, and one mistake with the closest name: <Entry>' -ForEach @(
            @{ Entry = 'batt'; Say = "Tools names batt, which DotForge doesn't know. Did you mean 'bat'?" }
            @{ Entry = '+cor'; Say = "Tools names +cor, which DotForge doesn't know. Did you mean '+core'?" }
            @{ Entry = 'nothinglikeit'; Say = "Tools names nothinglikeit, which DotForge doesn't know" }
        ) {
            Set-TestConfigFile "@{ Tools = @('glow', '$Entry') }"
            $next = Get-Next
            $next.Problem | Should -BeNullOrEmpty
            $next.Mistakes.Text | Should -Be $Say
            @($next.Tools.Keys) | Should -Be 'glow'
            $script:Warned | Should -BeNullOrEmpty
            (Get-Next).Mistakes.Count | Should -Be 1
        }
        It 'has another setting wrong: right, with that mistake: <Text>' -ForEach @(
            @{ Text = "@{ Tools = @('glow'); Themee = 'x' }"; Say = "'Themee' isn't a setting. Did you mean 'Theme'?" }
            @{ Text = "@{ Tools = @('glow'); Defaults = 'less' }"; Say = 'Defaults has to be a table*' }
            @{ Text = "@{ Tools = @('glow'); Defaults = @{ nosuchrole = 'less' } }"; Say = "Defaults names nosuchrole, which isn't a role" }
        ) {
            Set-TestConfigFile $Text
            $next = Get-Next
            $next.Mistakes.Count | Should -Be 1
            $next.Mistakes.Text | Should -BeLike $Say
            @($next.Tools.Keys) | Should -Be 'glow'
        }
        It 'without a Tools line: what you installed by name; with an empty one, or no file: nothing, and no mistake' {
            Get-NextName | Should -Be ''; (Get-Next).Problem | Should -BeNullOrEmpty
            Set-TestConfigFile "@{ Theme = 'x' }"
            Get-NextName | Should -Be 'glow'; Get-Reason glow | Should -Be '+manual'
            Set-TestConfigFile '@{ Tools = @() }'
            $next = Get-Next
            $next.Tools.Count | Should -Be 0; $next.Problem | Should -BeNullOrEmpty; $next.Mistakes | Should -BeNullOrEmpty
        }
        It 'passed to Start-DFSession: those settings count, not the file' {
            Set-TestConfigFile "@{ Tools = @('glow') }"
            Set-DFTestConfig @{ Tools = @('bat') }
            Get-NextName | Should -Be 'bat'
            Use-DFSessionConfig -Config @{ Tool = 'bat' } | Out-Null; Set-DFConfigOrigin
            (Get-Next).Problem.Kind | Should -Be 'Tools'
        }
        It 'edited while this shell is open: the file as it is now' {
            Set-TestConfigFile "@{ Tools = @('bat') }"
            Start-TestShell | Should -Be 'bat'
            Set-TestConfigFile "@{ Tools = @('glow') }"
            Get-NextName | Should -Be 'glow'
            Get-DFConfig Tools | Should -Be 'bat'
        }
    }

    Context 'the reasons' {
        It 'Tools first, then the groups in the order of the list' {
            Set-TestConfigFile "@{ Tools = @('+managed', '+view', '+core', 'BAT', '+VIEW') }"
            Get-Reason bat | Should -Be 'Tools, +managed, +view, +core'
            Get-Reason glow | Should -Be '+managed, +view'
            (Get-Next).Tools['BAT'].Count | Should -Be 4
        }
        It 'every tool that needs it' {
            Set-TestConfigFile "@{ Tools = @('psfzf', 'forgit', 'hexyl') }"
            Get-NextName | Should -Be 'cargo forgit fzf hexyl psfzf rustup'
            Get-Reason fzf | Should -Be 'needed by forgit, needed by psfzf'
            Get-Reason cargo | Should -Be 'needed by hexyl'
            Get-Reason rustup | Should -Be 'needed by cargo'
            Set-TestConfigFile "@{ Tools = @('psfzf', 'fzf') }"
            Get-Reason fzf | Should -Be 'Tools, needed by psfzf'
        }
        It 'not one that only loads because of the tool itself: Tools = <Tools>' -ForEach @(
            @{ Tools = "'fnm'"; Fnm = 'Tools'; Node = 'needed by fnm' }
            @{ Tools = "'node'"; Fnm = 'needed by node'; Node = 'Tools' }
            @{ Tools = "'node', 'fnm'"; Fnm = 'Tools, needed by node'; Node = 'Tools, needed by fnm' }
        ) {
            Set-TestConfigFile "@{ Tools = @($Tools) }"
            Get-Reason fnm | Should -Be $Fnm; Get-Reason node | Should -Be $Node
        }
        It 'taking a reason away leaves the tool enabled exactly when there was another one: <_>' -ForEach 'bat', 'fzf', 'fnm', 'glow' {
            $tools = 'bat', 'fzf', 'psfzf', 'fnm', 'glow'
            Set-TestConfigFile "@{ Tools = @('$($tools -join "','")') }"
            $others = @((Get-Next).Tools[$_] | Where-Object { $_ -ne 'Tools' }).Count
            Set-TestConfigFile "@{ Tools = @('$(@($tools -ne $_) -join "','")') }"
            (Get-Next).Tools.ContainsKey($_) | Should -Be ([bool]$others)
        }
        It 'none for an excluded tool, also when another one needs it' {
            Set-TestConfigFile "@{ Tools = @('+core', 'bat'); ExcludeTools = @('BAT', 'fzf', '+view') }"
            Get-NextName | Should -Be 'psfzf zoxide'
        }
    }

    It 'gives the tools that a new shell loads: <_>' -ForEach @(
        "@{ Tools = @('bat') }", "@{ Tools = @('+manual') }", "@{ Tools = @('+managed') }", "@{ Theme = 'x' }", '@{ Tools = @() }', "@{ Tools = 'bat' }", "@{ Tools = @('hexyl', 'nosuch') }",
        "@{ Tools = @('fnm') }", "@{ Tools = @('node') }", "@{ Tools = @('+core', '+manual'); ExcludeTools = @('zoxide') }", "@{ Tools = @('hexyl'); ExcludeTools = @('cargo') }", "@{ Tool = @('bat') }"
    ) {
        Set-TestConfigFile $_
        $expected = Get-NextName
        Start-TestShell | Should -Be $expected
        Get-NextName | Should -Be $expected
    }

    It 'leaves what this shell knows as it was, whatever is in the file now: <_>' -ForEach @(
        "@{ Tools = @('glow', 'nosuch'); Theme = 'other'; Defaults = @{ pager = 'glow' }; ExcludeTools = @('bat'); Nope = 1 }", '@{ Tools = ', "@{ Tools = @('bat'); Defaults = 7 }"
    ) {
        Set-TestConfigFile "@{ Tools = @('bat', 'psfzf'); Theme = 'mine'; Defaults = @{ pager = 'bat' } }"
        $null = Start-TestShell
        $state = {
            @($script:DFSessionConfig, $script:DFSessionConfigured, $script:DFConfigFromFile, $script:DFConfigProblem, $script:DFConfigMistake, $script:DFDefaultsMistake, $script:DFSessionStatus,
                @($script:DFSessionToolDb.Keys | Sort-Object), $script:DFSessionRoleWinners, $script:DFSessionToolsPath, $script:DFToolAvailability, $Env:Path) | ConvertTo-Json -Depth 6 -WarningAction Ignore
        }
        $before = & $state
        Set-TestConfigFile $_
        $null = Get-Next
        & $state | Should -Be $before
    }
}

Describe 'Get-DFNextShell, asked in a new PowerShell process' -Skip:(-not $IsWindows) {
    It 'names what Start-DFSession then loads' {
        $root = (Resolve-Path "$PSScriptRoot/..").Path
        $base = Join-Path $TestDrive 'shell'
        foreach ($kind in 'CONFIG', 'DATA', 'STATE', 'CACHE') { $null = New-Item -ItemType Directory -Force (Join-Path $base $kind 'dotforge') }
        $null = New-Item -ItemType Directory -Force "$base/bin", "$base/DATA/cargo/bin"
        foreach ($file in 'bin/rustup.exe', 'bin/yq.exe', 'DATA/cargo/bin/cargo.exe', 'DATA/cargo/bin/hexyl.exe') { Set-Content "$base/$file" 'x' }
        @{ schema = 1; machine = (Get-DFMachineId); tools = @{
                hexyl = @{ state = 'ready'; requestedBy = 'config'; source = 'crates'; needs = @('cargo') }; cargo = @{ state = 'ready'; requestedBy = 'dependency' }; rustup = @{ state = 'ready'; requestedBy = 'dependency' }
            }
        } | ConvertTo-Json -Depth 6 | Set-Content "$base/STATE/dotforge/tools.json"
        Set-Content "$base/CONFIG/dotforge/config.psd1" "@{ Tools = @('hexyl', 'yq'); SkipConflictCheck = `$true }"
        Set-Content "$base/shell.ps1" @'
param($Root, $Base)
foreach ($kind in 'CONFIG', 'DATA', 'STATE', 'CACHE') { Set-Item "Env:XDG_${kind}_HOME" (Join-Path $Base $kind) }
foreach ($name in 'CARGO_HOME', 'RUSTUP_HOME') { Set-Item "Env:$name" $null }
$Env:Path = "$Base\bin;$Env:SystemRoot\System32"
$module = Import-Module "$Root/DotForge.psd1" -PassThru
$next = & $module { param($Root) . "$Root/Setup/DFSetupDownload.ps1"; . "$Root/Setup/DFNextShell.ps1"; Get-DFNextShell } $Root
Start-DFSession 3>$null 6>$null
@($next.Tools.Keys | Sort-Object) -join ','
@(Get-DFToolStatus 3>$null | Where-Object State -eq 'Active' | ForEach-Object Name | Sort-Object) -join ','
'@
        $out = @(pwsh -NoProfile -NonInteractive -File "$base/shell.ps1" $root $base)
        $out[0] | Should -Be 'cargo,hexyl,rustup,yq'
        $out[1] | Should -Be $out[0]
    }
}
