#Requires -Version 7.2
BeforeAll {
    . "$PSScriptRoot/TestSupport.ps1"
    foreach ($f in Get-DFTestModuleFile) { . $f }

    # Stand-ins for gpg: how each kind of build answers "--version" (seen in Windows Sandbox, 2026-12-30).
    $script:Kinds = @{
        follows  = { param($Folder) "gpg (GnuPG) 2.5.24`r`nHome: $Folder`r`n" }
        own      = { param($Folder) "gpg (GnuPG) 2.5.24`r`nHome: C:\scoop\apps\gpg\current\home`r`n" }
        unusable = { param($Folder) "gpg (GnuPG) 2.4.9`nHome: /c/repo/$Folder`n" }
        unknown  = { param($Folder) '' }
    }
    function Set-TestCopy([string[]]$Kind) {
        $dirs = foreach ($name in $Kind) {
            $dir = Join-Path $TestDrive 'bin' $name
            $null = New-Item -ItemType Directory -Force $dir; Set-Content (Join-Path $dir 'fldr.exe') ''
            $dir
        }
        $Env:Path = @($dirs) -join ';'
    }
    function Install-Test([hashtable]$With = @{}) { Install-DFTool @With -PassThru -ToolsPath $script:Tools -WarningVariable script:Warned 3>$null 6>$null }
}

Describe 'A program is asked which folder it uses' {
    BeforeEach {
        Remove-Item (Join-Path $TestDrive '*') -Recurse -Force -ErrorAction Ignore
        Set-DFTestXdg; Reset-DFTestSession; Set-DFTestConfig $null
        $script:OldPath = $Env:Path
        [Environment]::SetEnvironmentVariable('FLDR_HOME', $null, 'Process')
        $script:Xdg = ConvertTo-DFPath (Join-Path $Env:XDG_CONFIG_HOME 'fldr')
        $script:Tools = Join-Path $TestDrive 'Tools'; $null = New-Item -ItemType Directory -Force $script:Tools
        @{ name = 'fldr'; executable = 'fldr.exe'; packages = @{ winget = 'Fldr' }; desktop = @('FLDR_HOME')
            xdg = @{ method = 'env'; vars = @{ FLDR_HOME = '${XDG_CONFIG_HOME}/fldr' }; native = @{ FLDR_HOME = @('${HOME}/.fldr') }; dirs = @('${XDG_CONFIG_HOME}/fldr')
                folderCheck = @{ variable = 'FLDR_HOME'; args = @('--version'); match = '^Home: (?<folder>.+)$' } } } |
            ConvertTo-Json -Depth 8 | Set-Content (Join-Path $script:Tools 'fldr.json')
        @{ name = 'winget'; executable = 'winget.exe'; installs = @{ from = 'winget'; install = @('winget', 'install', '{id}') } } | ConvertTo-Json -Depth 8 | Set-Content (Join-Path $script:Tools 'winget.json')
        $script:Tool = (Import-DFToolDb -ToolsPath $script:Tools)['fldr']
        $script:Installs = 'follows'
        $script:Calls = 0
        Mock Invoke-DFFolderCheck { & $script:Kinds[(Split-Path (Split-Path $Program) -Leaf)] $Folder }
        Mock Test-DFToolAvailable { $Executable -eq 'winget.exe' -or [bool](Get-Command $Executable -CommandType Application -ErrorAction Ignore) }
        Mock Invoke-DFManagerCommand { $script:Calls++; $before = $Env:Path; Set-TestCopy $script:Installs; $Env:Path = (@($before, $Env:Path) | Where-Object { $_ }) -join ';'; [pscustomobject]@{ ExitCode = 0; Output = '' } }
        Mock Update-DFPathFromRegistry {}
        Mock Test-DFElevated { $false }
        Mock Test-DFInteractiveHost { $false }
        Mock Read-DFInstallChoice { $Default }
    }
    AfterEach {
        $Env:Path = $script:OldPath
        [Environment]::SetEnvironmentVariable('FLDR_HOME', $null, 'Process')
        Remove-Item $script:DFTestDesktopEnvKey -Recurse -Force -ErrorAction Ignore
        Set-DFTestConfig $null; Restore-DFTestXdg
    }

    Context 'Get-DFProgramFolder' {
        It 'tells <kind> apart' -ForEach @(
            @{ kind = 'follows'; status = 'Follows'; folder = '' }
            @{ kind = 'own'; status = 'Own'; folder = 'C:\scoop\apps\gpg\current\home' }
            @{ kind = 'unusable'; status = 'Unusable'; folder = '' }
            @{ kind = 'unknown'; status = 'Unknown'; folder = '' }
        ) {
            Set-TestCopy $kind
            $found = Get-DFProgramFolder -Tool $script:Tool
            $found.Status | Should -Be $status
            $found.Folder | Should -Be $folder
        }
        It 'says when there is no copy' { $Env:Path = ''; (Get-DFProgramFolder -Tool $script:Tool).Status | Should -Be 'None' }
        It 'passes over a copy that cannot work for one that does' {
            Set-TestCopy 'unusable', 'follows'
            (Get-DFProgramFolder -Tool $script:Tool).Program | Should -Be (Join-Path $TestDrive 'bin' 'follows' 'fldr.exe')
        }
        It 'reports a copy with no clear answer before one that cannot work' {
            Set-TestCopy 'unusable', 'unknown'
            (Get-DFProgramFolder -Tool $script:Tool).Status | Should -Be 'Unknown'
        }
        It 'never names your folders to the program' {
            Set-TestCopy 'follows'
            $null = Get-DFProgramFolder -Tool $script:Tool
            Should -Invoke Invoke-DFFolderCheck -Times 1 -Exactly
            Should -Invoke Invoke-DFFolderCheck -Times 0 -ParameterFilter { $Folder -like "$HOME*" -or $Folder -like "$Env:XDG_CONFIG_HOME*" }
        }
    }

    Context 'setting it up' {
        It 'sets up a copy that takes the folder as any other tool' {
            Set-TestCopy 'follows'
            (Install-Test @{ Name = 'fldr' }).Result | Should -Be 'SetUp'
            $script:Calls | Should -Be 0
            $Env:FLDR_HOME | Should -Be $script:Xdg
            Test-Path $script:Xdg | Should -BeTrue
            (Get-DFMachineRecordState).Tools['fldr']['locations']['FLDR_HOME']['how'] | Should -Be 'variable'
        }
        It 'follows a copy that uses its own folder, and makes, links and sets nothing' {
            $old = Join-Path $script:DFTestNativeRoot 'HOME' '.fldr'; $null = New-Item -ItemType Directory -Force $old; Set-Content (Join-Path $old 'key') 'data'
            Set-TestCopy 'own'
            (Install-Test @{ Name = 'fldr' }).Result | Should -Be 'SetUp'
            $Env:FLDR_HOME | Should -BeNullOrEmpty
            Test-Path $script:Xdg | Should -BeFalse
            Get-Content (Join-Path $old 'key') | Should -Be 'data'
            Get-DFDesktopEnvValue -Name FLDR_HOME | Should -BeNullOrEmpty
            $location = (Get-DFMachineRecordState).Tools['fldr']['locations']['FLDR_HOME']
            "$($location['how']) $($location['path'])" | Should -Be 'program C:\scoop\apps\gpg\current\home'
            Get-DFToolLocation -Name fldr -Key FLDR_HOME | Should -Be 'C:\scoop\apps\gpg\current\home'
        }
        It 'says which folder that is, before it asks' {
            Set-TestCopy 'own'
            $shown = Install-DFTool fldr -WhatIf -ToolsPath $script:Tools 3>$null 6>&1 | Out-String
            $shown | Should -Match ([regex]::Escape('keeps   the folder this copy of fldr always uses: C:\scoop\apps\gpg\current\home'))
            (Get-DFMachineRecordState).Tools.ContainsKey('fldr') | Should -BeFalse
        }
        It 'leaves its variable unset in a new shell, starts no program there, and has nothing left to do' {
            Set-TestCopy 'own'
            $null = Install-Test @{ Name = 'fldr' }
            Mock Invoke-DFFolderCheck { throw 'a load starts no program' }
            Reset-DFTestSession
            Start-DFSession -Config @{ Tools = @('fldr') } -ToolsPath $script:Tools 3>$null 6>$null
            (Get-DFToolStatus -Name fldr).State | Should -Be 'Active'
            $Env:FLDR_HOME | Should -BeNullOrEmpty
            @((Get-DFToolStatus -Name fldr).Detail) -join ' ' | Should -Not -Match 'FLDR_HOME'
            . "$PSScriptRoot/../Setup/Get-DFToolSetupPlan.ps1"
            (Get-DFToolSetupPlan -Tool $script:Tool -ToolsPath $script:Tools).Done | Should -BeTrue
        }
        It 'installs a copy when the only one there cannot work' {
            Set-TestCopy 'unusable'
            (Install-Test @{ Name = 'fldr'; UseDefaults = $true }).Result | Should -Be 'Installed'
            $script:Calls | Should -Be 1
            $Env:FLDR_HOME | Should -Be $script:Xdg
        }
        It 'follows the own folder of a copy it just installed' {
            $Env:Path = ''; $script:Installs = 'own'
            (Install-Test @{ Name = 'fldr'; UseDefaults = $true }).Result | Should -Be 'Installed'
            $Env:FLDR_HOME | Should -BeNullOrEmpty
            Test-Path $script:Xdg | Should -BeFalse
        }
        It 'does not set up when the copy it installed is not the one found' {
            Set-TestCopy 'unusable'; $script:Installs = 'unusable'
            $row = Install-Test @{ Name = 'fldr'; UseDefaults = $true }
            $row.Result | Should -Be 'NotSetUp'
            $row.Detail | Should -Match "can't use a Windows folder"
            Test-Path $script:Xdg | Should -BeFalse
            $Env:FLDR_HOME | Should -BeNullOrEmpty
        }
        It 'changes nothing, and says why, when the program gives no clear answer' {
            Set-TestCopy 'unknown'
            $row = Install-Test @{ Name = 'fldr' }
            $row.Result | Should -Be 'NotSetUp'
            $row.Detail | Should -Match "couldn't find out which folder"
            $script:Calls | Should -Be 0
            Test-Path $script:Xdg | Should -BeFalse
        }
    }
}

Describe 'Invoke-DFFolderCheck' {
    It 'gives the program the variable, only that program, and returns what it prints' {
        $Env:FLDR_HOME = 'mine'
        try {
            (Invoke-DFFolderCheck -Program "$Env:SystemRoot\System32\cmd.exe" -Argument '/c', 'echo Home: %FLDR_HOME%' -Variable FLDR_HOME -Folder 'C:\asked').Trim() | Should -Be 'Home: C:\asked'
            $Env:FLDR_HOME | Should -Be 'mine'
        } finally { [Environment]::SetEnvironmentVariable('FLDR_HOME', $null, 'Process') }
    }
    It 'returns nothing when the program fails' { Invoke-DFFolderCheck -Program "$Env:SystemRoot\System32\cmd.exe" -Argument '/c', 'echo x& exit 3' -Variable FLDR_HOME -Folder 'C:\asked' | Should -BeNullOrEmpty }
    It 'returns nothing when it cannot start' { Invoke-DFFolderCheck -Program "$TestDrive\no.exe" -Variable FLDR_HOME -Folder 'C:\asked' | Should -BeNullOrEmpty }
    It 'stops a program that waits' {
        $watch = [Diagnostics.Stopwatch]::StartNew()
        Invoke-DFFolderCheck -Program "$Env:SystemRoot\System32\ping.exe" -Argument '-n', '20', '127.0.0.1' -Variable FLDR_HOME -Folder 'C:\asked' -TimeoutSeconds 1 | Should -BeNullOrEmpty
        $watch.Elapsed.TotalSeconds | Should -BeLessThan 10
    }
}

Describe 'xdg.folderCheck in a record' {
    BeforeAll {
        function Get-TestError([hashtable]$Check) {
            $raw = @{ name = 't'; executable = 't.exe'; xdg = @{ method = 'env'; vars = @{ T_HOME = '${XDG_CONFIG_HOME}/t' }; folderCheck = $Check } } | ConvertTo-Json -Depth 6 | ConvertFrom-Json
            @((Test-DFToolSchema $raw).Errors) -join '; '
        }
    }
    It 'accepts notBeside, and a record without one has an empty list' {
        $check = @{ variable = 'T_HOME'; args = @('--version'); match = '(?<folder>.+)' }
        Get-TestError ($check + @{ notBeside = @('other.dll') }) | Should -BeNullOrEmpty
        $record = ConvertTo-DFToolRecord (@{ name = 't'; executable = 't.exe'; xdg = @{ folderCheck = $check } } | ConvertTo-Json -Depth 6 | ConvertFrom-Json)
        , $record.xdg.folderCheck.notBeside | Should -BeOfType [string[]]
        $record.xdg.folderCheck.notBeside.Count | Should -Be 0
    }
    It 'accepts a complete one' { Get-TestError @{ variable = 'T_HOME'; args = @('--version'); match = '^Home: (?<folder>.+)$' } | Should -BeNullOrEmpty }
    It 'rejects <why>' -ForEach @(
        @{ why = 'another variable'; check = @{ variable = 'NOPE'; args = @('-v'); match = '(?<folder>.+)' }; says = 'variable must name' }
        @{ why = 'arguments that are not a list'; check = @{ variable = 'T_HOME'; args = '-v'; match = '(?<folder>.+)' }; says = 'args must be a list' }
        @{ why = 'a match without the folder group'; check = @{ variable = 'T_HOME'; args = @('-v'); match = '(.+)' }; says = 'group named folder' }
        @{ why = 'a broken match'; check = @{ variable = 'T_HOME'; args = @('-v'); match = '(?<folder>' }; says = 'group named folder' }
        @{ why = 'a notBeside that has a folder in it'; check = @{ variable = 'T_HOME'; args = @('-v'); match = '(?<folder>.+)'; notBeside = @('bin/other.dll') }; says = 'notBeside must be a list of file names' }
    ) { Get-TestError $check | Should -Match $says }
}

Describe 'The gnupg record' {
    BeforeAll { $script:Gnupg = (Import-DFToolDb -Name gnupg)['gnupg'] }
    It 'reads the folder from what <who> prints' -ForEach @(
        @{ who = 'Gpg4win'; line = 'Home: C:\Users\me\.config\gnupg'; folder = 'C:\Users\me\.config\gnupg' }
        @{ who = "Git's GPG"; line = 'Home: /c/repo/C:\Users\me\.config\gnupg'; folder = '/c/repo/C:\Users\me\.config\gnupg' }
    ) {
        $match = [regex]::Match("gpg (GnuPG) 2.5.24`r`nlibgcrypt 1.11.1`r`n$line`r`nSupported algorithms:", $script:Gnupg.xdg.folderCheck.match, 'Multiline')
        $match.Groups['folder'].Value.Trim() | Should -Be $folder
    }
    It 'names every file its notes look for in a way notes understand' {
        foreach ($note in $script:Gnupg.setup.notes) {
            $path = Expand-DFToolToken -Tool $script:Gnupg -Text $note.ifFile -WarningVariable warned 3>$null
            $warned | Should -BeNullOrEmpty
            $path | Should -BeLike "$HOME*"
        }
    }
    It 'takes winget first' { $script:Gnupg.install.prefer | Should -Be 'winget' }
}
