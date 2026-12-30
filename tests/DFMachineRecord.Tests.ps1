#Requires -Version 7.2

BeforeAll {
    . "$PSScriptRoot/TestSupport.ps1"
    foreach ($f in Get-DFTestModuleFile) { . $f }

    function Write-OldFile([string]$Name, [string]$Text) {
        New-Item -ItemType Directory -Force $script:Folder | Out-Null
        Set-Content -LiteralPath (Join-Path $script:Folder $Name) -Value $Text -NoNewline
    }
    function Clear-RecordedSetup([string]$Tool) { Update-DFMachineRecord { param([hashtable]$Tools) Set-DFEntrySetup -Entry $Tools[$Tool] -Setup $null } }
    function Get-RecordJson { Get-Content -LiteralPath (Get-DFMachineRecordPath) -Raw | ConvertFrom-Json -AsHashtable }
}

Describe 'Machine record' {
    BeforeEach {
        Set-DFTestXdg -Root (Join-Path $TestDrive ([guid]::NewGuid()))
        Reset-DFTestSession
        $script:Folder = Split-Path (Get-DFMachineRecordPath)
    }
    AfterEach { Restore-DFTestXdg }

    It 'reads a missing file as no tools, and writes nothing' {
        (Get-DFMachineRecordState).Tools.Count | Should -Be 0
        Test-Path $script:Folder | Should -BeFalse
    }
    It 'keeps ownership, setup and desktop facts of one tool apart' {
        Save-DFToolOwnership -Name fnm -Ownership @{ fnm = [pscustomobject]@{ since = 's'; how = 'linked'; links = @([pscustomobject]@{ key = 'FNM_DIR'; path = 'C:\x'; target = 'C:\old'; made = $true }) } }
        Complete-DFToolSetup -Name fnm -Actions @(@{ type = 'seedConfig'; path = 'C:\c'; created = $true })
        Save-DFDesktopEnvState -State ([pscustomobject]@{ Vars = @{ FNM_DIR = [pscustomobject]@{ tool = 'fnm'; value = 'C:\x'; since = 's' } }; Path = @{} })

        $entry = (Get-RecordJson).tools.fnm
        $entry.choice | Should -Be 'Follow'
        @($entry.artifacts.type | Sort-Object) | Should -Be @('desktopVariable', 'link', 'seed')

        Clear-RecordedSetup fnm
        (Read-DFToolOwnership).fnm.links[0].target | Should -Be 'C:\old'
        (Read-DFDesktopEnvState).Vars['FNM_DIR'].value | Should -Be 'C:\x'
        (Get-DFToolSetupState).PSObject.Properties['fnm'] | Should -BeNullOrEmpty
    }
    It 'drops an entry once nothing is recorded in it' {
        Complete-DFToolSetup -Name a
        Clear-RecordedSetup a
        (Get-RecordJson).tools.Count | Should -Be 0
    }
    It 'gives back the actions a setup recorded, known types or not' {
        Complete-DFToolSetup -Name t -Actions @(
            @{ type = 'gitConfigInclude'; path = 'C:\g' }
            @{ type = 'brootInstallState'; ok = $true }
        )
        $actions = (Get-DFToolSetupState).t.actions
        @($actions.type) | Should -Be @('gitConfigInclude', 'brootInstallState')
        $actions[1].ok | Should -BeTrue
        @((Get-RecordJson).tools.t.artifacts.type) | Should -Be @('gitInclude', 'setupAction')
    }
    It 'keeps fields a later version added' {
        Write-OldFile 'tools.json' '{ "schema": 1, "tools": { "a": { "source": "winget", "choice": "Fresh" } } }'
        Complete-DFToolSetup -Name a
        (Get-RecordJson).tools.a.source | Should -Be 'winget'
    }
    It 'can''t be used, and is never overwritten, when it holds <Text>' -ForEach @(
        @{ Text = '{ bad' }, @{ Text = '' }, @{ Text = '[]' }, @{ Text = '{}' }
        @{ Text = '{ "schema": 1, "tools": { "a": 1 } }' }
        @{ Text = '{ "schema": 2, "tools": {} }' }
    ) {
        Write-OldFile 'tools.json' $Text
        (Get-DFMachineRecordState).Tools | Should -BeNullOrEmpty
        Get-DFMachineRecordError | Should -Match 'tools\.json can''t be read \(.+\)'
        { Complete-DFToolSetup -Name a } | Should -Throw '*can''t be read*'
        [IO.File]::ReadAllText((Get-DFMachineRecordPath)) | Should -Be $Text
    }
    It 'parses the file once while it doesn''t change' {
        Complete-DFToolSetup -Name a
        Mock Read-DFMachineRecordFile { New-DFMachineRecordState -Tools @{} }
        1..5 | ForEach-Object { $null = Get-DFMachineRecordState }
        Should -Invoke Read-DFMachineRecordFile -Times 1 -Exactly
    }
    It 'sees a change another shell made' {
        Complete-DFToolSetup -Name a
        $null = Get-DFMachineRecordState
        Write-OldFile 'tools.json' '{ "schema": 1, "tools": { "bb": { "setupAt": "x" } } }'
        (Get-DFToolSetupState).PSObject.Properties['bb'] | Should -Not -BeNullOrEmpty
    }
    It 'loses nothing when several shells write at once' {
        $files = @(Get-DFTestModuleFile)
        1..6 | ForEach-Object -Parallel {
            foreach ($f in $using:files) { . $f }
            foreach ($i in 1..5) { Complete-DFToolSetup -Name "t$_-$i" }
        } -ThrottleLimit 6
        (Get-RecordJson).tools.Count | Should -Be 30
    }
    It 'gives up with a reason when another shell holds the lock' {
        New-Item -ItemType Directory -Force $script:Folder | Out-Null
        $held = [IO.FileStream]::new((Join-Path $script:Folder 'tools.lock'), 'OpenOrCreate', 'ReadWrite', 'None')
        try { { Invoke-DFMachineRecordLock { 'ran' } -TimeoutMilliseconds 100 } | Should -Throw '*another shell*' }
        finally { $held.Dispose() }
        Invoke-DFMachineRecordLock { 'ran' } | Should -Be 'ran'
    }
    It 'sets another machine''s record aside, once, with a warning' {
        Write-OldFile 'tools.json' '{ "schema": 1, "machine": "0000", "tools": { "a": { "setupAt": "x" } } }'
        Mock Get-DFMachineId { '1111' }
        $warnings = @(Get-DFMachineRecordState 3>&1 | Where-Object { $_ -is [System.Management.Automation.WarningRecord] })
        "$warnings" | Should -Match 'another machine'
        (Get-DFMachineRecordState 3>&1).Tools.Count | Should -Be 0
        @(Get-ChildItem $script:Folder -Filter 'tools.*.json').Count | Should -Be 1
    }
    It 'keeps the record when this system has no machine ID' {
        Write-OldFile 'tools.json' '{ "schema": 1, "machine": "0000", "tools": { "a": { "setupAt": "x" } } }'
        Mock Get-DFMachineId { $null }
        (Get-DFMachineRecordState).Tools.Count | Should -Be 1
    }
    It 'names a machine the same way every time, without its ID' -Skip:(-not $IsWindows) {
        $id = Get-DFMachineId
        $id | Should -Match '^[0-9a-f]{16}$'
        $id | Should -Be (Get-DFMachineId)
    }
}

Describe 'Moving the older state files into the machine record' {
    BeforeEach {
        Set-DFTestXdg -Root (Join-Path $TestDrive ([guid]::NewGuid()))
        Reset-DFTestSession
        $script:Folder = Split-Path (Get-DFMachineRecordPath)
        $script:Ownership = '{ "bat": { "since": "s", "how": "clean" }, "gh": { "since": "s", "how": "linked", "links": [ { "key": "GH_CONFIG_DIR", "path": "C:\\x", "target": "C:\\old", "made": false } ] } }'
        $script:Setup = '{ "bat": { "ranAt": "2026-09-04T10:22:00Z", "actions": [ { "type": "seedConfig", "path": "C:\\c", "created": true } ], "notes": [ "do it" ] }, "delta": { "ranAt": "x", "actions": [] } }'
        $script:Desktop = '{ "vars": { "FNM_DIR": { "tool": "fnm", "value": "C:\\f", "since": "s" } }, "path": { "C:\\f\\bin": { "tool": "fnm", "since": "s" } } }'
    }
    AfterEach { Restore-DFTestXdg }

    It 'moves all three, and today''s readers see the same facts' {
        Write-OldFile 'ownership.json' $script:Ownership
        Write-OldFile 'setup-state.json' $script:Setup
        Write-OldFile 'desktop-env.json' $script:Desktop

        $owned = Read-DFToolOwnership
        $owned.bat.how | Should -Be 'clean'
        $owned.gh.links[0].target | Should -Be 'C:\old'
        $owned.gh.links[0].made | Should -BeFalse
        (Get-DFToolSetupState).bat.actions[0].path | Should -Be 'C:\c'
        (Get-DFToolSetupState).bat.notes | Should -Be 'do it'
        (Get-DFToolSetupState).PSObject.Properties['delta'] | Should -Not -BeNullOrEmpty
        $desktop = Read-DFDesktopEnvState
        $desktop.Vars['FNM_DIR'].tool | Should -Be 'fnm'
        $desktop.Path['C:\f\bin'].tool | Should -Be 'fnm'

        @(Get-ChildItem $script:Folder -File | ForEach-Object Name | Sort-Object) |
            Should -Be @('desktop-env.json.migrated', 'ownership.json.migrated', 'setup-state.json.migrated', 'tools.json', 'tools.lock')
    }
    It 'reads the first desktop-env.json format, a flat list of variables' {
        Write-OldFile 'desktop-env.json' '{ "FOO": { "tool": "deska", "value": "x", "since": "s" } }'
        (Read-DFDesktopEnvState).Vars['FOO'].value | Should -Be 'x'
    }
    It 'moves nothing when <File> holds <Text>, and names that file' -ForEach @(
        @{ File = 'ownership.json'; Text = '{ bad' }
        @{ File = 'setup-state.json'; Text = '[]' }
        @{ File = 'setup-state.json'; Text = '{ "a": 1 }' }
        @{ File = 'desktop-env.json'; Text = '{ "vars": null, "path": {} }' }
        @{ File = 'desktop-env.json'; Text = '{ "vars": {}, "path": {}, "extra": {} }' }
    ) {
        Write-OldFile 'ownership.json' $script:Ownership
        Write-OldFile $File $Text
        Get-DFMachineRecordError | Should -Match ([regex]::Escape($File))
        { Complete-DFToolSetup -Name x } | Should -Throw "*$File*"
        Test-Path (Get-DFMachineRecordPath) | Should -BeFalse
        [IO.File]::ReadAllText((Join-Path $script:Folder $File)) | Should -Be $Text

        Write-OldFile $File '{}'
        $null -ne (Get-DFMachineRecordState).Tools | Should -BeTrue -Because 'the next read tries again'
    }
    It 'ignores the older files once tools.json exists' {
        Complete-DFToolSetup -Name a
        Write-OldFile 'setup-state.json' $script:Setup
        (Get-DFToolSetupState).PSObject.Properties['bat'] | Should -BeNullOrEmpty
    }
    It 'changes nothing on disk with -WhatIf' {
        Write-OldFile 'setup-state.json' $script:Setup
        function Test-WhatIf { [CmdletBinding(SupportsShouldProcess)] param() (Get-DFToolSetupState).PSObject.Properties['bat'] }
        Test-WhatIf -WhatIf | Should -Not -BeNullOrEmpty
        Test-Path (Get-DFMachineRecordPath) | Should -BeFalse
        Test-Path (Join-Path $script:Folder 'setup-state.json') | Should -BeTrue
    }
}
