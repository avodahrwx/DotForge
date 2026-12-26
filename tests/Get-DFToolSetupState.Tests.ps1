BeforeAll {
    . "$PSScriptRoot/TestSupport.ps1"
    foreach ($f in Get-DFTestModuleFile) { . $f }
}

Describe 'Get-DFToolSetupState' {
    BeforeEach {
        Set-DFTestXdg

    }

    AfterEach {
        Restore-DFTestXdg
    }

    It 'returns an empty object when the state file does not exist' {
        $state = Get-DFToolSetupState
        @($state.PSObject.Properties).Count | Should -Be 0
    }

    It 'returns an empty object when the state file is corrupt JSON' {
        $stateDir = Join-Path $Env:XDG_STATE_HOME 'dotforge'
        New-Item -ItemType Directory -Force -Path $stateDir | Out-Null
        Set-Content -Path (Join-Path $stateDir 'tools.json') -Value '{ not valid json' -Encoding UTF8

        $state = Get-DFToolSetupState
        @($state.PSObject.Properties).Count | Should -Be 0
    }

    It 'Read-DFToolSetupState returns $null for a file it can''t use, and an empty object for no file' {
        $file = Get-DFMachineRecordPath
        Remove-Item $file -ErrorAction Ignore   # $TestDrive persists across this file's tests
        @((Read-DFToolSetupState).PSObject.Properties).Count | Should -Be 0
        New-Item -ItemType Directory -Force -Path (Split-Path $file) | Out-Null
        foreach ($content in '{ not valid json', '', '[1, 2]', 'null') {
            Set-Content -Path $file -Value $content -NoNewline
            Read-DFToolSetupState | Should -BeNullOrEmpty -Because "'$content' holds no setup record"
        }
    }

    It 'parses an existing state file' {
        $stateDir = Join-Path $Env:XDG_STATE_HOME 'dotforge'
        New-Item -ItemType Directory -Force -Path $stateDir | Out-Null
        @'
{ "schema": 1, "tools": { "delta": { "setupAt": "2026-09-04T10:22:00Z", "artifacts": [] } } }
'@ | Set-Content -Path (Join-Path $stateDir 'tools.json') -Encoding UTF8

        $state = Get-DFToolSetupState
        $state.PSObject.Properties['delta'] | Should -Not -BeNullOrEmpty
        ([datetime]$state.delta.ranAt).ToUniversalTime() | Should -Be ([datetime]'2026-09-04T10:22:00Z').ToUniversalTime()
    }
}
