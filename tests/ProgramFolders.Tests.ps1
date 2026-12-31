#Requires -Version 7.2
BeforeAll {
    . "$PSScriptRoot/TestSupport.ps1"
    foreach ($f in Get-DFTestModuleFile) { . $f }
    function Get-TestEntry { (Get-DFMachineRecordState).Tools['zipt'] }
    function Install-Test([hashtable]$With = @{}) { Install-DFTool zipt @With -PassThru -ToolsPath $script:Tools -WarningVariable script:Warned 3>$null 6>$null }
    function Start-TestLoad {
        $Env:Path = $script:Empty; Reset-DFTestSession
        Start-DFSession -Config @{ Tools = @('zipt') } -ToolsPath $script:Tools 3>$null 6>$null
        Get-DFToolStatus zipt
    }
}

# winget's 7-Zip installs into Program Files and adds nothing to PATH (seen in a fresh Windows 11, 2026-12-30).
Describe 'A program whose folder is not on PATH' {
    BeforeEach {
        Remove-Item (Join-Path $TestDrive '*') -Recurse -Force -ErrorAction Ignore
        Set-DFTestXdg; Reset-DFTestSession; Set-DFTestConfig $null
        $script:OldPath = $Env:Path
        $script:Empty = Join-Path $TestDrive 'empty'; $null = New-Item -ItemType Directory $script:Empty; $Env:Path = $script:Empty
        $script:Tools = Join-Path $TestDrive 'Tools'; $null = New-Item -ItemType Directory $script:Tools
        $script:Folder = ConvertTo-DFPath (Join-Path $script:DFTestNativeRoot 'PROGRAMFILES' 'Zipt')
        @{ name = 'zipt'; executable = 'zipt.exe'; packages = @{ winget = 'Zipt' }; programFolders = @('${PROGRAMFILES}/Zipt') } |
            ConvertTo-Json -Depth 8 | Set-Content (Join-Path $script:Tools 'zipt.json')
        @{ name = 'winget'; executable = 'winget.exe'; installs = @{ from = 'winget'; install = @('winget', 'install', '{id}') } } | ConvertTo-Json -Depth 8 | Set-Content (Join-Path $script:Tools 'winget.json')
        function Add-TestProgram([string]$Folder = $script:Folder) { $null = New-Item -ItemType Directory -Force $Folder; Set-Content (Join-Path $Folder 'zipt.exe') 'x' }
        Mock Test-DFToolAvailable { $Executable -eq 'winget.exe' -or [bool](Get-Command $Executable -CommandType Application -ErrorAction Ignore) }
        Mock Invoke-DFManagerCommand { Add-TestProgram; [pscustomobject]@{ ExitCode = 0; Output = '' } }
        Mock Update-DFPathFromRegistry {}
        Mock Test-DFElevated { $false }
        Mock Test-DFInteractiveHost { $false }
    }
    AfterEach { $Env:Path = $script:OldPath; Set-DFTestConfig $null; Restore-DFTestXdg }

    It 'is installed, found at once, and found by a new shell' {
        (Install-Test).Result | Should -Be 'Installed'
        (Get-Command zipt.exe).Source | Should -Be (Join-Path $script:Folder 'zipt.exe')
        (Get-TestEntry)['programFolder'] | Should -Be $script:Folder
        (Start-TestLoad).State | Should -Be 'Active'
        (Get-Command zipt.exe).Source | Should -Be (Join-Path $script:Folder 'zipt.exe')
    }
    It 'comes last on PATH, so it hides no other program' {
        $null = Install-Test; $null = Start-TestLoad
        ($Env:Path -split ';')[-1] | Should -Be $script:Folder
    }
    It 'is set up, not installed again, when you installed it yourself' {
        Add-TestProgram
        $null = Install-Test
        Should -Invoke Invoke-DFManagerCommand -Times 0 -Exactly
        (Get-TestEntry)['programFolder'] | Should -Be $script:Folder
        (Start-TestLoad).State | Should -Be 'Active'
    }
    It 'changes nothing with -WhatIf' {
        Add-TestProgram; $null = Install-Test @{ WhatIf = $true }
        $Env:Path | Should -Be $script:Empty
        Get-TestEntry | Should -BeNullOrEmpty
    }
    It 'needs no folder when the program is on PATH' {
        $other = Join-Path $TestDrive 'shims'; Add-TestProgram $other; Add-TestProgram; $Env:Path = $other
        $null = Install-Test
        (Get-TestEntry)?['programFolder'] | Should -BeNullOrEmpty
    }
    It 'keeps the folder after another setup run, and forgets it once the program has moved' {
        $null = Install-Test; $null = Install-Test @{ Redo = $true }
        (Get-TestEntry)['programFolder'] | Should -Be $script:Folder
        Remove-Item $script:Folder -Recurse; $other = Join-Path $TestDrive 'shims'; Add-TestProgram $other; $Env:Path = $other
        Save-DFUnlistedProgramFolder -Tool (Import-DFToolDb -ToolsPath $script:Tools)['zipt']
        (Get-TestEntry).Contains('programFolder') | Should -BeFalse
    }
    It 'is not looked for by a load' {
        Add-TestProgram
        Mock Find-DFUnlistedProgramFolder { throw 'a load looks for nothing' }
        (Start-TestLoad).State | Should -Be 'Missing'
        Should -Invoke Find-DFUnlistedProgramFolder -Times 0 -Exactly
    }
    It 'puts nothing on PATH for a tool that is not set up' {
        $null = Install-Test
        Update-DFMachineRecord { param([hashtable]$Tools) $Tools['zipt']['state'] = 'not-set-up' }
        $null = Start-TestLoad
        $Env:Path -split ';' | Should -Not -Contain $script:Folder
    }
}

Describe 'programFolders in a record' {
    BeforeAll { function Get-TestError($Value) { @((Test-DFToolSchema (@{ name = 't'; executable = 't.exe'; programFolders = $Value } | ConvertTo-Json -Depth 6 | ConvertFrom-Json)).Errors) -join '; ' } }
    It 'accepts folders under a known root' { Get-TestError @('${PROGRAMFILES}/7-Zip', '${LOCALAPPDATA}/x') | Should -BeNullOrEmpty }
    It 'rejects <why>' -ForEach @(
        @{ why = 'a text'; value = '${PROGRAMFILES}/x' }, @{ why = 'a full path'; value = @('C:/x') }, @{ why = 'an unknown root'; value = @('${TEMP}/x') }, @{ why = 'a number'; value = @(1) }
    ) { Get-TestError $value | Should -Match 'programFolders must be a list' }
}
