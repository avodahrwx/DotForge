#Requires -Version 7.2
# What a tool can't work without comes along, and a tool waits for what it needs.
BeforeAll {
    . "$PSScriptRoot/TestSupport.ps1"
    foreach ($f in Get-DFTestModuleFile) { . $f }

    function New-TestFile([string]$Path, [string]$Text = 'data') { $null = New-Item -ItemType File -Force $Path; Set-Content -LiteralPath $Path $Text }
    function Set-TestRecord([string]$Name, [hashtable]$Field = @{}) {
        $record = @{ name = $Name; executable = "$Name.exe"; packages = @{ scoop = $Name } }
        foreach ($key in $Field.Keys) { $record[$key] = $Field[$key] }
        $record | ConvertTo-Json -Depth 8 | Set-Content (Join-Path $script:Tools "$Name.json")
    }
    # A tool with a folder of its own to make, and a place where you may already have data.
    function Set-TestSetupRecord([string]$Name, [hashtable]$Field = @{}) {
        $variable = "NEED_$($Name.ToUpperInvariant())"
        Set-TestRecord $Name (@{ xdg = @{ method = 'env'; vars = @{ $variable = "`${XDG_CONFIG_HOME}/$Name" }; native = @{ $variable = @("`${HOME}/.$Name") }; dirs = @("`${XDG_CONFIG_HOME}/$Name") } } + $Field)
    }
    function Get-TestEntry([string]$Name) { (Get-DFMachineRecordState).Tools[$Name] }
    function Install-Test([hashtable]$With = @{}) { Install-DFTool @With -PassThru -ToolsPath $script:Tools -WarningVariable script:Warned 3>$null 6>$null }
    function Get-TestResult([object[]]$Row) { @($Row | ForEach-Object { "$($_.Tool) $($_.Result)" }) -join ', ' }
    function Get-TestState([string[]]$Name) { @($Name | ForEach-Object { "$_=$((Get-TestEntry $_)?['state'])" }) -join ' ' }
    # The ways to ask for tools. 'named' names them; the others take them from Tools.
    function Install-TestBy([string]$Way, [string[]]$Name) {
        if ($Way -ne 'named') { Set-DFTestConfig @{ Tools = $Name } }
        switch ($Way) {
            'named' { Install-Test @{ Name = $Name } }
            'pending' { Install-Test @{ Pending = $true } }
            'missing' { Start-DFSession -Config @{ Tools = $Name } -ToolsPath $script:Tools 3>$null 6>$null; Install-Test @{ Missing = $true } }
            'sync' { Sync-DFTool -PassThru -ToolsPath $script:Tools -WarningVariable script:Warned 3>$null 6>$null }
        }
    }
}

Describe 'Install-DFTool and what a tool needs' {
    BeforeEach {
        $script:Root = Join-Path $TestDrive ([guid]::NewGuid())
        Set-DFTestXdg -Root (Join-Path $script:Root 'xdg'); Reset-DFTestSession; Set-DFTestConfig $null
        Get-ChildItem $script:DFTestNativeRoot -Recurse -Force -ErrorAction Ignore | Where-Object Name -match '^\.(base|mid|top|other)$' | Remove-Item -Recurse -Force
        $script:Tools = Join-Path $script:Root 'Tools'; $null = New-Item -ItemType Directory -Force $script:Tools
        Set-TestRecord scoop @{ installs = @{ from = 'scoop'; install = @('scoop', 'install', '{id}') } }
        Set-TestSetupRecord base
        Set-TestRecord top @{ requires = @('base') }
        Set-TestSetupRecord other
        $script:Installed = @('scoop.exe', 'base.exe', 'top.exe', 'other.exe')
        $script:Calls = [System.Collections.Generic.List[string]]::new()
        Mock Test-DFToolAvailable { $Executable -in $script:Installed }
        Mock Invoke-DFManagerCommand { $script:Calls.Add($Argv -join ' '); $script:Installed += "$($Argv[2]).exe"; [pscustomobject]@{ ExitCode = 0; Output = '' } }
        Mock Update-DFPathFromRegistry {}
        Mock Test-DFElevated { $false }
        Mock Write-DFConflictNotice {}
        Mock Test-DFInteractiveHost { $false }
    }
    AfterEach {
        foreach ($name in 'BASE', 'MID', 'OTHER') { [Environment]::SetEnvironmentVariable("NEED_$name", $null, 'Process') }
        foreach ($name in 'base', 'mid', 'other') { Set-DFToolLinkState -Name $name }
        Set-DFTestConfig $null; Restore-DFTestXdg; Reset-DFTestSession
    }

    Context 'the tool it needs is here, and not set up' {
        It 'is set up first, and both load: <_>' -ForEach 'named', 'pending', 'sync' {
            Get-TestResult (Install-TestBy $_ top) | Should -Be $(if ($_ -eq 'named') { 'base SetUp, top Ready' } else { 'base SetUp' })
            Get-TestState base, top | Should -Be 'base=ready top=ready'
            (Get-DFToolStatus top).State | Should -Be 'Active'
            $script:Calls | Should -BeNullOrEmpty
        }
        It 'is set up when the tool that needs it is installed: missing' {
            $script:Installed = @('scoop.exe', 'base.exe')
            Get-TestResult (Install-TestBy missing top) | Should -Be 'base SetUp, top Installed'
            $script:Calls | Should -Be 'scoop install top'
            (Get-DFToolStatus top).State | Should -Be 'Active'
        }
        It 'is there because the other needs it, unless it was asked for too' {
            $null = Install-Test @{ Name = 'top' }
            (Get-TestEntry base)['requestedBy'] | Should -Be 'dependency'
            (Get-TestEntry top)['requestedBy'] | Should -Be 'manual'
            $null = Install-Test @{ Name = 'top', 'base' }
            (Get-TestEntry base)['requestedBy'] | Should -Be 'manual'
        }
        It 'is in the plan once, before the tools that need it, and says who needs it' {
            Set-TestSetupRecord mid @{ requires = @('base') }; $script:Installed += 'mid.exe'
            $text = Install-DFTool mid, top -WhatIf -ToolsPath $script:Tools *>&1 | Out-String
            $text | Should -Match '(?s)base\s+needed\s+by mid, top\s.*folder.*\smid\s'
            ([regex]::Matches($text, 'folder .*\\base')).Count | Should -Be 1
            Get-TestState base, mid, top | Should -Be 'base= mid= top='
        }
        It 'says who needs it, with Tools too: <_>' -ForEach 'Pending', 'Sync' {
            Set-DFTestConfig @{ Tools = @('top') }
            $text = $(if ($_ -eq 'Sync') { Sync-DFTool -WhatIf -ToolsPath $script:Tools *>&1 } else { Install-DFTool -Pending -WhatIf -ToolsPath $script:Tools *>&1 }) | Out-String
            $text | Should -Match 'base\s+needed\s+by top'
            Set-DFTestConfig @{ Tools = @('top', 'base') }
            $(if ($_ -eq 'Sync') { Sync-DFTool -WhatIf -ToolsPath $script:Tools *>&1 } else { Install-DFTool -Pending -WhatIf -ToolsPath $script:Tools *>&1 }) | Out-String | Should -Not -Match 'needed'
        }
        It 'brings what it needs itself: <Title>' -ForEach @(
            @{ Title = 'a chain of three'; Mid = @{ requires = @('base') } }
            @{ Title = 'through a tool without packages of its own, as cargo is'; Mid = @{ requires = @('base'); packages = @{} } }
        ) {
            Set-TestSetupRecord mid $Mid; Set-TestRecord top @{ requires = @('mid') }; $script:Installed += 'mid.exe'
            Get-TestResult (Install-Test @{ Name = 'top' }) | Should -Be 'base SetUp, mid SetUp, top Ready'
        }
        It 'joins for a named tool that has no packages of its own' {
            Set-TestRecord top @{ requires = @('base'); packages = @{} }
            Get-TestResult (Install-Test @{ Name = 'top' }) | Should -Be 'base SetUp, top Ready'
        }
        It 'isn''t touched again when it''s set up already' {
            $null = Install-Test @{ Name = 'base' }
            Get-TestResult (Install-Test @{ Name = 'top' }) | Should -Be 'top Ready'
        }
        It 'doesn''t matter for a role: any program of that kind will do' {
            Set-TestSetupRecord base @{ roles = @{ 'js-runtime' = @{ priority = 10 } } }
            Set-TestRecord top @{ requires = @('role:js-runtime') }
            Get-TestResult (Install-Test @{ Name = 'top' }) | Should -Be 'top Ready'
        }
    }

    Context 'the tool it needs can''t go on' {
        It 'excluded: the other is left as it is, and it says why: <_>' -ForEach 'named', 'pending', 'sync' {
            Mock Get-DFExcludedToolNames { 'base' }
            $row = Install-TestBy $_ top, other
            Get-TestResult $row | Should -Be 'other SetUp, top Skipped'
            ($row | Where-Object Tool -eq top).Detail | Should -Be 'needs base, which is in ExcludeTools'
            Get-TestState base, top | Should -Be 'base= top='
        }
        It 'excluded: a tool that isn''t here isn''t installed without it' {
            Mock Get-DFExcludedToolNames { 'base' }
            $script:Installed = @('scoop.exe')
            Get-TestResult (Install-Test @{ Name = 'top' }) | Should -Be 'top Skipped'
            $script:Calls | Should -BeNullOrEmpty
        }
        It 'not installed: it''s installed first' -ForEach 'named', 'sync' {
            $script:Installed = @('scoop.exe', 'top.exe', 'other.exe')
            Get-TestResult (Install-TestBy $_ top) | Should -Be $(if ($_ -eq 'named') { 'base Installed, top Ready' } else { 'base Installed' })
            (Get-TestEntry top)['state'] | Should -Be 'ready'
        }
        It 'not installed: -Pending installs nothing, and leaves the other as it is' {
            $script:Installed = @('scoop.exe', 'top.exe', 'other.exe')
            $row = Install-TestBy pending top, other
            Get-TestResult $row | Should -Be 'other SetUp, top Skipped'
            ($row | Where-Object Tool -eq top).Detail | Should -Be 'needs base, which isn''t installed: Install-DFTool base'
            $script:Calls | Should -BeNullOrEmpty
            (Get-TestEntry top) | Should -BeNullOrEmpty
        }
        It 'can''t be installed: the other is left as it is' {
            Set-TestSetupRecord base @{ packages = @{} }
            $script:Installed = @('scoop.exe', 'top.exe')
            $row = Install-Test @{ Name = 'top' }
            ($row | Where-Object Tool -eq top).Result | Should -Be 'Skipped'
            (Get-TestEntry top) | Should -BeNullOrEmpty
        }
        It 'its data is undecided: both wait, also with -Existing, which is for the tool you named' {
            New-TestFile (Join-Path $script:DFTestNativeRoot 'HOME/.base/cfg')
            $row = Install-Test @{ Name = 'top'; Existing = 'Follow' }
            Get-TestResult $row | Should -Be 'base Undecided, top Skipped'
            ($row | Where-Object Tool -eq top).Detail | Should -Be 'waits on base'
            Get-TestState base, top | Should -Be 'base= top='
            Get-TestResult (Install-Test @{ Name = 'top', 'base'; Existing = 'Follow' }) | Should -Be 'base SetUp, top Ready'
        }
        It 'you skipped it: it stays so, and the other waits' -ForEach @{ With = @{ Existing = 'Follow' } }, @{ With = @{ UseDefaults = $true } }, @{ With = @{} } {
            New-TestFile (Join-Path $script:DFTestNativeRoot 'HOME/.base/cfg')
            $null = Install-Test @{ Name = 'base'; Existing = 'Skip' }
            $row = Install-Test (@{ Name = 'top' } + $With)
            Get-TestResult $row | Should -Be 'top Skipped'
            $row.Detail | Should -Be 'needs base, which you decided to leave alone: Install-DFTool base -Existing Follow'
            Get-TestState base, top | Should -Be 'base=skipped top='
        }
        It 'a tool that is set up already stays as it is' {
            $null = Install-Test @{ Name = 'top' }
            Mock Get-DFExcludedToolNames { 'base' }
            Get-TestResult (Install-Test @{ Name = 'top' }) | Should -Match '^top (Ready|NotActive)$'
            (Get-TestEntry top)['state'] | Should -Be 'ready'
        }
    }

    Context 'the setup of the tool it needs fails' {
        BeforeEach { Set-Content (Join-Path $script:Tools 'base.setup.ps1') "throw 'no network'" }
        It 'both are as before, and the rest goes on: <_>' -ForEach 'named', 'pending', 'sync' {
            $row = Install-TestBy $_ top, other
            ($row | Where-Object Tool -eq base).Result | Should -Be 'NotSetUp'
            ($row | Where-Object Tool -eq other).Result | Should -Be 'SetUp'
            $top = $row | Where-Object Tool -eq top
            $top.Result | Should -Be 'NotSetUp'
            $top.Detail | Should -Be 'needs base, which isn''t set up'
            Get-TestEntry top | Should -BeNullOrEmpty
            Test-Path (Join-Path $Env:XDG_CONFIG_HOME 'base') | Should -BeFalse
        }
        It 'holds back a chain' {
            Set-TestSetupRecord mid @{ requires = @('base') }; Set-TestRecord top @{ requires = @('mid') }; $script:Installed += 'mid.exe'
            $null = Install-Test @{ Name = 'top' }
            Get-TestEntry mid | Should -BeNullOrEmpty
            Get-TestEntry top | Should -BeNullOrEmpty
            Test-Path (Join-Path $Env:XDG_CONFIG_HOME 'mid') | Should -BeFalse
        }
        It 'holds back a tool that would be installed' {
            $script:Installed = @('scoop.exe', 'base.exe')
            $row = Install-Test @{ Name = 'top' }
            ($row | Where-Object Tool -eq top).Result | Should -Not -Be 'Installed'
            $script:Calls | Should -BeNullOrEmpty
        }
    }

    Context 'a tool you skipped' {
        BeforeEach { New-TestFile (Join-Path $script:DFTestNativeRoot 'HOME/.base/cfg'); $null = Install-Test @{ Name = 'base'; Existing = 'Skip' }; $script:At = (Get-TestEntry base)['chosenAt'] }
        It '-UseDefaults leaves it so, and the record as it is' {
            $row = Install-Test @{ Name = 'base'; UseDefaults = $true }
            $row.Result | Should -Be 'Skipped'
            $row.Detail | Should -Be 'left alone, as you decided earlier: Install-DFTool base -Existing Follow uses your data'
            (Get-TestEntry base)['state'] | Should -Be 'skipped'
            (Get-TestEntry base)['chosenAt'] | Should -Be $script:At
        }
        It '-UseDefaults leaves it so when its data is gone too' {
            Remove-Item (Join-Path $script:DFTestNativeRoot 'HOME/.base') -Recurse -Force
            (Install-Test @{ Name = 'base'; UseDefaults = $true }).Result | Should -Be 'Skipped'
        }
        It '-Existing is a new decision' { (Install-Test @{ Name = 'base'; Existing = 'Follow'; UseDefaults = $true }).Result | Should -Be 'SetUp' }
        It 'naming it asks again, when someone can answer' {
            Mock Test-DFInteractiveHost { $true }
            Mock Read-DFInstallChoice { if ($Options -contains 'Follow') { 'Follow' } else { 'y' } }
            (Install-Test @{ Name = 'base' }).Result | Should -Be 'SetUp'
        }
        It 'an answer stays when your config says something else; a skip from the config doesn''t' {
            Set-DFTestConfig @{ Tools = @('base'); ExistingData = @{ base = 'Follow' } }
            (Install-Test @{ Name = 'base'; UseDefaults = $true }).Result | Should -Be 'Skipped'
            Update-DFMachineRecord { param([hashtable]$Tools) $Tools['base']['chosenBy'] = 'config' }
            (Install-Test @{ Name = 'base'; UseDefaults = $true }).Result | Should -Be 'SetUp'
        }
    }
}
