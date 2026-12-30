#Requires -Version 7.2
# setup.gitConfig (Setup/DFSetupGitConfig.ps1) and the program folder a load puts first on PATH. Runs the real git, with settings
# files of its own under TestDrive.
BeforeAll {
    . "$PSScriptRoot/TestSupport.ps1"
    foreach ($f in Get-DFTestModuleFile) { . $f }
    $script:Git = (Get-Command git -CommandType Application | Select-Object -First 1).Source
    $script:GitVariables = 'HOME', 'GIT_CONFIG_GLOBAL', 'GIT_CONFIG_NOSYSTEM', 'GPGT_HOME'

    function Add-TestCopy([string]$Name) {
        $folder = Join-Path $TestDrive 'bin' $Name
        $null = New-Item -ItemType Directory -Force $folder; Set-Content (Join-Path $folder 'gpgt.exe') $Name
        $folder
    }
    function Get-TestGit([string]$Name = 'gpg.program') { "$(& $script:Git -C $TestDrive config --get $Name)" }
    function Get-TestEntry { (Get-DFMachineRecordState).Tools['gpgt'] }
    function Get-TestPlan { Get-DFToolSetupPlan -Tool $script:Tool -ToolsPath $script:Tools }
    function Invoke-TestSetup([hashtable]$With = @{}) { Install-DFTool gpgt @With -PassThru -ToolsPath $script:Tools 3>$null 6>$null }
    function Get-TestStatus { Reset-DFTestSession; Start-DFSession -Config @{ Tools = @('gpgt') } -ToolsPath $script:Tools 3>$null 6>$null; "$((Get-DFToolStatus -Name gpgt).Detail)" }
    foreach ($file in Get-DFSetupFile) { . $file }
}

Describe 'A git setting a tool declares' -Skip:(-not $IsWindows) {
    BeforeEach {
        Remove-Item (Join-Path $TestDrive '*') -Recurse -Force -ErrorAction Ignore
        Set-DFTestXdg; Reset-DFTestSession; Set-DFTestConfig $null
        $script:OldPath = $Env:Path; $script:Saved = @{}
        foreach ($name in $script:GitVariables) { $script:Saved[$name] = [Environment]::GetEnvironmentVariable($name) }
        $Env:GIT_CONFIG_GLOBAL = $null; $Env:GIT_CONFIG_NOSYSTEM = '1'; $Env:GPGT_HOME = $null
        $Env:HOME = Join-Path $TestDrive 'home'; $null = New-Item -ItemType Directory -Force $Env:HOME
        $script:HomeFile = Join-Path $Env:HOME '.gitconfig'
        $script:XdgFile = Join-Path $Env:XDG_CONFIG_HOME 'git' 'config'
        $script:Tools = Join-Path $TestDrive 'Tools'; $null = New-Item -ItemType Directory -Force $script:Tools
        @{ name = 'gpgt'; executable = 'gpgt.exe'; packages = @{ winget = 'Gpgt' }
            xdg = @{ method = 'env'; vars = @{ GPGT_HOME = '${XDG_CONFIG_HOME}/gpgt' }; native = @{ GPGT_HOME = @() }; dirs = @('${XDG_CONFIG_HOME}/gpgt')
                folderCheck = @{ variable = 'GPGT_HOME'; args = @('--version'); match = '^Home: (?<folder>.+)$' } }
            setup = @{ gitConfig = @{ 'gpg.program' = @{ value = '${EXECUTABLE}'; same = @('gpg.openpgp.program') } } } } |
            ConvertTo-Json -Depth 8 | Set-Content (Join-Path $script:Tools 'gpgt.json')
        $script:Tool = (Import-DFToolDb -ToolsPath $script:Tools)['gpgt']
        $script:Folder = Add-TestCopy 'good'; $script:Program = ConvertTo-DFPath (Join-Path $script:Folder 'gpgt.exe')
        $Env:Path = @($script:Folder, (Split-Path $script:Git)) -join ';'
        Mock Invoke-DFFolderCheck { if ($Program -like '*\bad\*') { "Home: /c/x/$Folder" } else { "Home: $Folder" } }
        Mock Invoke-DFManagerCommand { throw 'no test runs a package manager' }
        Mock Update-DFPathFromRegistry {}
        Mock Test-DFInteractiveHost { $false }
    }
    AfterEach {
        $Env:Path = $script:OldPath
        foreach ($name in $script:GitVariables) { [Environment]::SetEnvironmentVariable($name, $script:Saved[$name]) }
        Set-DFTestConfig $null; Restore-DFTestXdg
    }

    Context 'when git has no value' {
        It 'sets it to the program, says so first, and is done then' {
            (Install-DFTool gpgt -WhatIf -ToolsPath $script:Tools 3>$null 6>&1 | Out-String) | Should -Match 'change  sets gpg\.program in your global git config to .*good\\gpgt\.exe'
            Get-TestGit | Should -BeNullOrEmpty
            (Invoke-TestSetup).Result | Should -Be 'SetUp'
            Get-TestGit | Should -Be $script:Program
            (Get-TestPlan).Done | Should -BeTrue
        }
        It 'writes to the file git writes to when only the XDG one exists' {
            New-Item -ItemType File -Force $script:XdgFile -Value "[user]`n`tname = me`n" | Out-Null
            $null = Invoke-TestSetup
            Get-TestGit | Should -Be $script:Program
            Test-Path $script:HomeFile | Should -BeFalse
            Get-Content $script:XdgFile -Raw | Should -Match 'name = me'
        }
        It 'does nothing without git, and plans it once git is there' {
            $Env:Path = $script:Folder
            (Invoke-TestSetup).Result | Should -Be 'SetUp'
            $Env:Path = @($script:Folder, (Split-Path $script:Git)) -join ';'
            (Get-TestPlan).Steps.Action | Should -Be 'GitConfig'
        }
        It 'leaves git alone for a tool in SkipSetup' {
            Set-DFTestConfig @{ SkipSetup = @('gpgt') }
            $null = Invoke-TestSetup
            Get-TestGit | Should -BeNullOrEmpty
        }
    }

    Context 'when you have a value' {
        It 'keeps it: <setting> in the <file> file' -ForEach @(
            @{ setting = 'gpg.program'; file = 'home' }, @{ setting = 'gpg.program'; file = 'XDG' }, @{ setting = 'gpg.openpgp.program'; file = 'home' }
        ) {
            # The other file exists too: 'git config --global' reads only one of them.
            foreach ($path in $script:HomeFile, $script:XdgFile) { New-Item -ItemType File -Force $path -Value "[user]`n`tname = me`n" | Out-Null }
            $mine = if ($file -eq 'home') { $script:HomeFile } else { $script:XdgFile }
            & $script:Git config --file $mine $setting 'C:/mine/gpg.exe'
            $before = Get-Content $script:HomeFile, $script:XdgFile -Raw
            (Get-TestPlan).Notes | Should -Be "your git setting $setting = C:/mine/gpg.exe, which is gone: git can't use it until you correct it"
            (Invoke-TestSetup).Result | Should -Be 'SetUp'
            Get-Content $script:HomeFile, $script:XdgFile -Raw | Should -Be $before
            (Get-TestEntry)['artifacts'] | Where-Object type -eq 'gitConfig' | Should -BeNullOrEmpty
        }
        It 'does not count the settings of the repository you are in' {
            $repo = Join-Path $TestDrive 'repo'; & $script:Git init -q $repo; & $script:Git -C $repo config gpg.program 'C:/repo/gpg.exe'
            Push-Location $repo
            try { (Get-TestPlan).Steps.Action | Should -Contain 'GitConfig' } finally { Pop-Location }
        }
        It 'does not put back a line you removed, unless you ask' {
            $null = Invoke-TestSetup
            & $script:Git config --global --unset gpg.program
            (Get-TestPlan).Done | Should -BeTrue
            Get-TestStatus | Should -Match 'git setting gpg\.program, which DotForge made, is gone'
            $null = Invoke-TestSetup @{ Redo = $true }
            Get-TestGit | Should -Be $script:Program
        }
    }

    Context 'when something goes wrong' {
        It 'puts your settings back as they were when a later step fails' {
            Set-Content $script:HomeFile "[user]`n`tname = me"
            $before = Get-Content $script:HomeFile -Raw
            Mock Invoke-DFSetupDesktop { throw 'broken' }
            (Invoke-TestSetup).Result | Should -Be 'NotSetUp'
            Get-Content $script:HomeFile -Raw | Should -Be $before
        }
        It 'leaves no settings file behind when there was none' {
            Mock Invoke-DFSetupDesktop { throw 'broken' }
            $null = Invoke-TestSetup
            Test-Path $script:HomeFile | Should -BeFalse
        }
        It 'changes nothing when git cannot read its settings' {
            Set-Content $script:HomeFile '[broken'
            $row = Invoke-TestSetup
            $row.Result | Should -Be 'NotSetUp'
            $row.Detail | Should -Match "git can't read its settings"
            Test-Path (Join-Path $Env:XDG_CONFIG_HOME 'gpgt') | Should -BeFalse
        }
    }

    Context 'when an update moves the program' {
        BeforeEach {
            $null = Invoke-TestSetup
            $script:New = Add-TestCopy 'moved'
            Remove-Item $script:Folder -Recurse
            $Env:Path = @($script:New, (Split-Path $script:Git)) -join ';'
            $script:NewProgram = ConvertTo-DFPath (Join-Path $script:New 'gpgt.exe')
        }
        It 'corrects the value DotForge wrote, and says so' {
            $said = Repair-DFOutsideUpdate -Name gpgt -ToolsPath $script:Tools 3>&1 6>&1 | Out-String
            Get-TestGit | Should -Be $script:NewProgram
            $said | Should -Match "moved it, so git's gpg\.program was wrong"
            Get-DFOutsideUpdate | Should -BeNullOrEmpty
        }
        It 'leaves a value you set since' {
            & $script:Git config --global gpg.program 'C:/mine/gpg.exe'
            Repair-DFOutsideUpdate -Name gpgt -ToolsPath $script:Tools 3>&1 6>&1 | Should -BeNullOrEmpty
            Get-TestGit | Should -Be 'C:/mine/gpg.exe'
        }
        It 'leaves a line you removed' {
            & $script:Git config --global --unset gpg.program
            Repair-DFOutsideUpdate -Name gpgt -ToolsPath $script:Tools 3>&1 6>&1 | Should -BeNullOrEmpty
            Get-TestGit | Should -BeNullOrEmpty
        }
        It 'corrects it with -Redo and with a plain Install-DFTool' -ForEach @(@{ with = @{ Redo = $true } }, @{ with = @{} }) {
            Get-TestStatus | Should -Match "git's gpg\.program names a program that is gone"
            $null = Invoke-TestSetup $with
            Get-TestGit | Should -Be $script:NewProgram
        }
    }

    It 'is named, with the command that removes it, when the tool is removed' {
        $null = Invoke-TestSetup
        (Write-DFRemoveLeftover -Tool $script:Tool 6>&1 | Out-String) | Should -Match 'git config --global --unset gpg\.program'
        & $script:Git config --global gpg.program 'C:/mine/gpg.exe'
        (Write-DFRemoveLeftover -Tool $script:Tool 6>&1 | Out-String) | Should -Not -Match 'gpg\.program'
    }

    Context 'when a copy that cannot be used comes first on PATH' {
        BeforeEach { $script:BadPath = @((Add-TestCopy 'bad'), $script:Folder, (Split-Path $script:Git)) -join ';'; $Env:Path = $script:BadPath }
        It 'puts the right one first, here and in a new shell, and points git at it' {
            $null = Invoke-TestSetup
            (Get-Command gpgt.exe).Source | Should -Be $script:Program
            Get-TestGit | Should -Be $script:Program
            $Env:Path = $script:BadPath
            Mock Invoke-DFFolderCheck { throw 'a load starts no program' }; Mock Get-DFGitSetting { throw 'a load starts no program' }
            Reset-DFTestSession
            Start-DFSession -Config @{ Tools = @('gpgt') } -ToolsPath $script:Tools 3>$null 6>$null
            (Get-Command gpgt.exe).Source | Should -Be $script:Program
        }
        It 'keeps doing so after another setup run' {
            $null = Invoke-TestSetup; $null = Invoke-TestSetup @{ Redo = $true }
            (Get-TestEntry)['programFolder'] | Should -Be $script:Folder
        }
        It 'follows the program when it moves, also when the git setting is yours' {
            & $script:Git config --global gpg.program 'C:/mine/gpg.exe'
            $null = Invoke-TestSetup
            Update-DFMachineRecord { param([hashtable]$Tools) $Tools['gpgt']['artifacts'] = @([ordered]@{ type = 'deployed'; path = $script:Program; hash = 'x' }) }
            $new = Add-TestCopy 'moved'; $Env:Path = "$new;$Env:Path"
            Set-DFTestConfig @{ SkipSetup = @('gpgt') }
            Update-DFSeenProgram -Tool $script:Tool
            (Get-Command gpgt.exe).Source | Should -Be (Join-Path $new 'gpgt.exe')
        }
    }
    It 'records no folder when the right copy is first' { $null = Invoke-TestSetup; (Get-TestEntry).Contains('programFolder') | Should -BeFalse }
}

Describe 'setup.gitConfig in a record' {
    BeforeAll { function Get-TestError($Value) { @((Test-DFToolSchema (@{ name = 't'; executable = 't.exe'; setup = @{ gitConfig = $Value } } | ConvertTo-Json -Depth 6 | ConvertFrom-Json)).Errors) -join '; ' } }
    It 'accepts a text or an object' -ForEach @(@{ 'gpg.program' = 'x' }, @{ 'gpg.program' = @{ value = 'x'; same = @('gpg.openpgp.program') } }) { Get-TestError $_ | Should -BeNullOrEmpty }
    It 'rejects <why>' -ForEach @(
        @{ why = 'a list'; value = @('gpg.program') }, @{ why = 'a name without a section'; value = @{ program = 'x' } }
        @{ why = 'an empty value'; value = @{ 'gpg.program' = '' } }, @{ why = 'a bad other name'; value = @{ 'gpg.program' = @{ value = 'x'; same = @('nope') } } }
    ) { Get-TestError $value | Should -Match 'setup\.gitConfig must map' }
}
