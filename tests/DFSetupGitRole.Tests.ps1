#Requires -Version 7.2
# Git's settings for the commit-signing role (Setup/DFSetupGitRole.ps1, Private/DFGitRole.ps1). Runs the real git, with settings files
# of its own under TestDrive, and three made-up signing tools: sshy (a key file), pgpy (git's default kind) and webby (no key).
BeforeAll {
    . "$PSScriptRoot/TestSupport.ps1"
    foreach ($f in Get-DFTestModuleFile) { . $f }
    $script:Git = (Get-Command git -CommandType Application | Select-Object -First 1).Source
    $script:GitVariables = 'HOME', 'GIT_CONFIG_GLOBAL', 'GIT_CONFIG_NOSYSTEM'
    $script:Settings = 'gpg.format', 'user.signingkey', 'gpg.ssh.program', 'gpg.x509.program'

    function Get-TestGit([string]$Name) { "$(& $script:Git -C $TestDrive config --get $Name)" }
    function Get-TestSigning { ($script:Settings | ForEach-Object { "$_=$(Get-TestGit $_)" }) -join ' ' }
    function Set-TestGit([string]$File, [hashtable]$Value) { foreach ($name in $Value.Keys) { & $script:Git config --file $File $name $Value[$name] } }
    function Get-TestEntry([string]$Name) { $tools = (Get-DFMachineRecordState).Tools; if ($tools.ContainsKey($Name)) { $tools[$Name] } else { @{} } }
    function Get-TestRecord([string]$Name) { $entry = Get-TestEntry $Name; @($entry.Keys | Sort-Object | ForEach-Object { "$_ $($entry[$_] | ConvertTo-Json -Depth 8 -Compress)" }) -join "`n" }
    function Set-TestChoice([string]$Tool, [string]$Key, [hashtable]$With = @{}) {
        $config = @{ Tools = @('sshy', 'pgpy', 'webby') } + $With
        if ($Tool) { $config.Defaults = @{ 'commit-signing' = $Tool } }
        if ($Key) { $config.SigningKey = $Key }
        Set-DFTestConfig $config
    }
    function Get-TestPlan([string]$Tool) { Get-DFToolSetupPlan -Tool (Import-DFToolDb -ToolsPath $script:Tools)[$Tool] -ToolsPath $script:Tools }
    function Invoke-TestSetup([string]$Tool, [hashtable]$With = @{}) { Install-DFTool $Tool @With -PassThru -ToolsPath $script:Tools 3>$null 6>$null }
    function Get-TestLoad([hashtable]$Config) { Reset-DFTestSession; Start-DFSession -Config $Config -ToolsPath $script:Tools 3>&1 6>$null | Out-String -Width 300 }
    function Set-TestTool([string]$Name, [hashtable]$Role) {
        @{ name = $Name; executable = "$Name.exe"; packages = @{ winget = $Name }; roles = @{ 'commit-signing' = @{ optIn = $true } + $Role } } |
            ConvertTo-Json -Depth 8 | Set-Content (Join-Path $script:Tools "$Name.json")
        Set-Content (Join-Path $script:Bin "$Name.exe") $Name
    }
    foreach ($file in Get-DFSetupFile) { . $file }
}

Describe 'Git settings for the tool that signs commits' -Skip:(-not $IsWindows) {
    BeforeEach {
        Remove-Item (Join-Path $TestDrive '*') -Recurse -Force -ErrorAction Ignore
        Set-DFTestXdg; Reset-DFTestSession; Set-DFTestConfig $null
        $script:OldPath = $Env:Path; $script:Saved = @{}
        foreach ($name in $script:GitVariables) { $script:Saved[$name] = [Environment]::GetEnvironmentVariable($name) }
        $Env:GIT_CONFIG_GLOBAL = $null; $Env:GIT_CONFIG_NOSYSTEM = '1'
        $Env:HOME = Join-Path $TestDrive 'home'
        $script:Tools = Join-Path $TestDrive 'Tools'; $script:Bin = Join-Path $TestDrive 'bin'
        $null = New-Item -ItemType Directory -Force $Env:HOME, $script:Tools, $script:Bin
        $script:HomeFile = Join-Path $Env:HOME '.gitconfig'
        $script:XdgFile = Join-Path $Env:XDG_CONFIG_HOME 'git' 'config'
        $null = New-Item -ItemType Directory -Force (Split-Path $script:XdgFile)
        $script:Key = ConvertTo-DFPath (Join-Path $Env:HOME 'id.pub'); Set-Content $script:Key 'ssh-ed25519 AAAA me'
        $script:Keygen = ConvertTo-DFPath (Join-Path $script:Bin 'keygen.exe'); Set-Content $script:Keygen 'x'
        $rule = @{ is = 'a public key file'; required = $true; file = '^ssh-'; text = '^key::' }
        Set-TestTool sshy @{ gitConfig = [ordered]@{ 'gpg.format' = 'ssh'; 'user.signingkey' = '${KEY}'; 'gpg.ssh.program' = @("$($script:Bin)/none.exe", $script:Keygen) }; key = $rule; notes = @('about the agent') }
        Set-TestTool pgpy @{ gitConfig = [ordered]@{ 'gpg.format' = @{ value = 'openpgp'; default = $true }; 'user.signingkey' = '${KEY}' }; key = @{ is = 'a key id' } }
        Set-TestTool webby @{ gitConfig = [ordered]@{ 'gpg.format' = 'x509'; 'gpg.x509.program' = 'webby' } }
        $Env:Path = @($script:Bin, (Split-Path $script:Git)) -join ';'
        # You sign with GPG now, and your settings are in the XDG file, with another file beside it.
        Set-TestGit $script:XdgFile @{ 'user.signingkey' = 'ABCD1234'; 'user.name' = 'me' }
        Set-TestGit $script:HomeFile @{ 'core.editor' = 'x' }
        $script:Before = Get-TestSigning
        $script:Files = Get-Content $script:HomeFile, $script:XdgFile -Raw
        $script:Ssh = "gpg.format=ssh user.signingkey=$($script:Key) gpg.ssh.program=$($script:Keygen) gpg.x509.program="
        Mock Invoke-DFManagerCommand { throw 'no test runs a package manager' }
        Mock Update-DFPathFromRegistry {}
        Mock Test-DFInteractiveHost { $false }
    }
    AfterEach {
        $Env:Path = $script:OldPath
        foreach ($name in $script:GitVariables) { [Environment]::SetEnvironmentVariable($name, $script:Saved[$name]) }
        Set-DFTestConfig $null; Restore-DFTestXdg
    }

    Context 'when you name no tool' {
        It 'plans nothing and changes nothing: <_>' -ForEach 'sshy', 'pgpy', 'webby' {
            Set-TestChoice
            (Get-TestPlan $_).Steps | Should -BeNullOrEmpty
            $null = Invoke-TestSetup $_
            Get-Content $script:HomeFile, $script:XdgFile -Raw | Should -Be $script:Files
            (Get-TestEntry $_)['gitRoles'] | Should -BeNullOrEmpty
        }
    }

    Context 'when you name one' {
        It 'shows each old and new value, then changes them together' {
            Set-TestChoice sshy $script:Key
            $shown = Install-DFTool sshy -WhatIf -ToolsPath $script:Tools 3>$null 6>&1 | Out-String -Width 300
            $shown | Should -Match 'changes gpg\.format in your git settings: not set -> ssh'
            $shown | Should -Match 'changes user\.signingkey in your git settings: ABCD1234 -> .*id\.pub'
            $shown | Should -Match 'about the agent'
            Get-TestSigning | Should -Be $script:Before
            (Invoke-TestSetup sshy).Result | Should -Be 'SetUp'
            Get-TestSigning | Should -Be $script:Ssh
            (Get-TestPlan sshy).Done | Should -BeTrue
        }
        It 'leaves commit.gpgsign alone, and says so when it is off: <value>' -ForEach @(@{ value = 'true'; says = $false }, @{ value = 'false'; says = $true }) {
            Set-TestGit $script:XdgFile @{ 'commit.gpgsign' = $value }
            Set-TestChoice sshy $script:Key
            [bool]((Get-TestPlan sshy).Remarks -match 'commit\.gpgsign') | Should -Be $says
            $null = Invoke-TestSetup sshy
            Get-TestGit 'commit.gpgsign' | Should -Be $value
        }
        It 'writes nothing when git already does what the tool needs' {
            Set-TestChoice pgpy 'ABCD1234'
            (Get-TestPlan pgpy).Steps | Should -BeNullOrEmpty
            $null = Invoke-TestSetup pgpy
            Get-Content $script:HomeFile, $script:XdgFile -Raw | Should -Be $script:Files
            (Get-TestEntry pgpy)['gitRoles']['commit-signing']['key'] | Should -Be 'ABCD1234'
        }
        It 'leaves the program out when none of its places has it' {
            Remove-Item $script:Keygen
            Set-TestChoice sshy $script:Key
            $null = Invoke-TestSetup sshy
            Get-TestSigning | Should -Be "gpg.format=ssh user.signingkey=$($script:Key) gpg.ssh.program= gpg.x509.program="
        }
        It 'needs no key for a tool without one, and keeps yours' {
            Set-TestChoice webby
            (Invoke-TestSetup webby).Result | Should -Be 'SetUp'
            Get-TestSigning | Should -Be 'gpg.format=x509 user.signingkey=ABCD1234 gpg.ssh.program= gpg.x509.program=webby'
        }
        It 'keeps a value you changed afterwards' {
            Set-TestChoice sshy $script:Key
            $null = Invoke-TestSetup sshy
            & $script:Git config --global gpg.ssh.program 'C:/mine/keygen.exe'
            $null = Invoke-TestSetup sshy
            Get-TestGit 'gpg.ssh.program' | Should -Be 'C:/mine/keygen.exe'
        }
        It 'leaves git alone for a tool in SkipSetup' {
            Set-TestChoice sshy $script:Key @{ SkipSetup = @('sshy') }
            $null = Invoke-TestSetup sshy
            Get-TestSigning | Should -Be $script:Before
        }
    }

    Context 'the key' {
        It 'stops and changes nothing: <name>' -ForEach @(
            @{ name = 'none given, and git has a GPG key'; key = ''; says = "git's user.signingkey, ABCD1234, isn't the path" }
            @{ name = 'a GPG key id'; key = 'ABCD1234'; says = "isn't the path of a public key file" }
            @{ name = 'a file that is gone'; key = '~/gone-dotforge-test.pub'; says = "doesn't exist" }
            @{ name = 'the private key'; key = 'PRIVATE'; says = "isn't the path of a public key file" }
            @{ name = 'another kind of file'; key = 'OTHER'; says = "isn't a public key of the right kind" }
        ) {
            if ($key -eq 'PRIVATE') { $key = Join-Path $Env:HOME 'id'; Set-Content $key 'secret' }
            if ($key -eq 'OTHER') { $key = Join-Path $Env:HOME 'other.pub'; Set-Content $key 'hello' }
            Set-TestChoice sshy $key
            $row = Invoke-TestSetup sshy
            $row.Result | Should -Be 'NotSetUp'
            $row.Detail | Should -Match ([regex]::Escape($says))
            $row.Detail | Should -Match 'Set SigningKey in your DotForge config to a public key file'
            Get-Content $script:HomeFile, $script:XdgFile -Raw | Should -Be $script:Files
        }
        It 'refuses the path of a key file for a tool that takes an id' {
            Set-TestChoice pgpy $script:Key
            (Get-TestPlan pgpy).Problem | Should -Match "isn't a key this tool can use"
        }
        It 'keeps the key git has when it fits: <name>' -ForEach @(@{ name = 'the public file'; suffix = '.pub' }, @{ name = 'the private file beside it'; suffix = '' }) {
            $mine = (Join-Path $Env:HOME 'id').Replace('\', '/') + $suffix
            Set-TestGit $script:XdgFile @{ 'user.signingkey' = $mine }
            Set-TestChoice sshy
            (Invoke-TestSetup sshy).Result | Should -Be 'SetUp'
            Get-TestGit 'user.signingkey' | Should -Be $mine
        }
        It 'changes only the key when only the key changed, and still knows your own' {
            Set-TestChoice sshy $script:Key
            $null = Invoke-TestSetup sshy
            $new = ConvertTo-DFPath (Join-Path $Env:HOME 'new.pub'); Set-Content $new 'ssh-ed25519 BBBB me'
            Set-TestChoice sshy $new
            (Get-TestPlan sshy).Steps.Path | Should -Be 'user.signingkey'
            $null = Invoke-TestSetup sshy
            Get-TestGit 'user.signingkey' | Should -Be $new
            Set-TestChoice
            $null = Invoke-TestSetup sshy
            Get-Content $script:HomeFile, $script:XdgFile -Raw | Should -Be $script:Files
        }
    }

    Context 'when you change your mind' {
        BeforeEach { Set-TestChoice sshy $script:Key; $null = Invoke-TestSetup sshy }
        It 'is settled by the command a new shell names, which installs nothing: <Title>' -ForEach @(
            @{ Title = 'another tool'; Default = 'webby'; Key = $true }, @{ Title = 'another key'; Default = 'sshy'; Key = $false }, @{ Title = 'no tool'; Default = ''; Key = $true }
        ) {
            $config = @{ Tools = @('sshy', 'pgpy', 'webby') }
            if ($Default) { $config.Defaults = @{ 'commit-signing' = $Default } }
            # Another key: a second one, as a new SigningKey.
            $config.SigningKey = if ($Key) { $script:Key } else { $second = ConvertTo-DFPath (Join-Path $Env:HOME 'id2.pub'); Set-Content $second 'ssh-ed25519 BBBB me'; $second }
            (Get-TestLoad $config) -match 'Run (Initialize-DFTool \w+)' | Should -BeTrue
            & ([scriptblock]::Create("$($Matches[1]) -ToolsPath `$script:Tools")) *>$null
            Get-TestLoad $config | Should -Not -Match 'Run '
        }
        It 'puts everything back when you name none, and says so first' {
            Set-TestChoice
            (Get-TestPlan sshy).Steps.Text | Should -Contain 'puts back gpg.format in your git settings: ssh -> not set'
            (Invoke-TestSetup sshy).Result | Should -Be 'SetUp'
            Get-Content $script:HomeFile, $script:XdgFile -Raw | Should -Be $script:Files
            (Get-TestEntry sshy)['gitRoles'] | Should -BeNullOrEmpty
            (Get-TestEntry sshy)['artifacts'] | Should -BeNullOrEmpty
        }
        It 'returns an old value to the file it was in, when that is the one git writes to' {
            Set-TestChoice; $null = Invoke-TestSetup sshy
            Set-TestGit $script:HomeFile @{ 'gpg.format' = 'x509' }
            $files = Get-Content $script:HomeFile, $script:XdgFile -Raw
            Set-TestChoice sshy $script:Key; $null = Invoke-TestSetup sshy
            Get-TestSigning | Should -Be $script:Ssh
            Set-TestChoice; $null = Invoke-TestSetup sshy
            Get-Content $script:HomeFile, $script:XdgFile -Raw | Should -Be $files
        }
        It 'goes back to GPG with none of its own values left' {
            Set-TestChoice pgpy 'ABCD1234'
            (Invoke-TestSetup pgpy).Result | Should -Be 'SetUp'
            Get-Content $script:HomeFile, $script:XdgFile -Raw | Should -Be $script:Files
            (Get-TestEntry sshy)['gitRoles'] | Should -BeNullOrEmpty
            (Get-TestEntry sshy)['artifacts'] | Should -BeNullOrEmpty
        }
        It 'moves to a third tool, and from there back to yours' {
            Set-TestChoice webby
            $null = Invoke-TestSetup webby
            Get-TestSigning | Should -Be 'gpg.format=x509 user.signingkey=ABCD1234 gpg.ssh.program= gpg.x509.program=webby'
            Set-TestChoice
            $null = Invoke-TestSetup webby
            Get-Content $script:HomeFile, $script:XdgFile -Raw | Should -Be $script:Files
        }
        It 'leaves a value you changed since, and puts the others back' {
            & $script:Git config --global gpg.format openpgp
            Set-TestChoice
            $null = Invoke-TestSetup sshy
            Get-TestSigning | Should -Be 'gpg.format=openpgp user.signingkey=ABCD1234 gpg.ssh.program= gpg.x509.program='
        }
        It 'leaves it to the tool you named, not to the one that has the role' {
            Set-TestChoice webby
            (Get-TestPlan sshy).Steps | Should -BeNullOrEmpty
        }
        It 'puts them back when the tool is removed, though your config still names it' {
            Mock Invoke-DFManagerCommand { Remove-Item (Join-Path $script:Bin 'sshy.exe'); [pscustomobject]@{ ExitCode = 0; Output = '' } }
            Mock Find-DFToolSource { if (-not (Test-Path (Join-Path $script:Bin 'sshy.exe'))) { return }; [pscustomobject]@{ Tool = 'sshy'; Source = 'winget'; Id = 'sshy'; Installed = '1'; Manager = [pscustomobject]@{ name = 'winget' }; Block = [pscustomobject]@{ from = 'winget'; list = 'Get-TestList'; putsIn = @(); remove = @('winget', '{id}') } } }
            (Remove-DFTool sshy -Confirm:$false -ToolsPath $script:Tools 3>$null 6>$null).Result | Should -Be 'Removed'
            Get-Content $script:HomeFile, $script:XdgFile -Raw | Should -Be $script:Files
            (Get-TestEntry sshy)['gitRoles'] | Should -BeNullOrEmpty
        }
        It 'puts them back with a plain Sync-DFTool, once your config names neither the tool nor the role' {
            Set-DFTestConfig @{ Tools = @('pgpy') }
            Update-DFMachineRecord { param([hashtable]$Tools) $Tools['sshy']['requestedBy'] = 'config' }
            $said = Sync-DFTool -WhatIf -ToolsPath $script:Tools 3>$null 6>&1 | Out-String
            $said | Should -Match 'sshy\s+puts back the git settings you had before it'
            Get-TestSigning | Should -Be $script:Ssh
            $null = Sync-DFTool -Confirm:$false -ToolsPath $script:Tools 3>$null 6>$null
            Get-Content $script:HomeFile, $script:XdgFile -Raw | Should -Be $script:Files
            (Get-TestEntry sshy)['gitRoles'] | Should -BeNullOrEmpty
            (Get-TestEntry sshy)['requestedBy'] | Should -Be 'config' -Because 'a later -Prune still offers it'
        }
        It 'keeps a setting you changed since, and puts the others back' {
            Set-TestGit $script:XdgFile @{ 'user.signingkey' = 'MINE' }
            Set-DFTestConfig @{ Tools = @('pgpy') }
            Update-DFMachineRecord { param([hashtable]$Tools) $Tools['sshy']['requestedBy'] = 'config' }
            $null = Sync-DFTool -Confirm:$false -ToolsPath $script:Tools 3>$null 6>$null
            Get-TestGit 'user.signingkey' | Should -Be 'MINE'
            Get-TestGit 'gpg.format' | Should -Be ''
        }
        It 'leaves them while your config has a mistake in it: <Case>' -ForEach @(
            @{ Case = 'a misspelled role'; Config = @{ Tools = @('sshy'); Defaults = @{ 'commit-singing' = 'sshy' } } }
            @{ Case = 'a misspelled setting'; Config = @{ Tools = @('sshy'); Defualts = @{ 'commit-signing' = 'sshy' } } }
            @{ Case = 'a misspelled tool'; Config = @{ Tools = @('ssshy', 'pgpy') } }
        ) {
            $said = Get-TestLoad $Config
            $said | Should -Not -Match 'no longer names a tool'
            $null = Sync-DFTool -Confirm:$false -ToolsPath $script:Tools 3>$null 6>$null
            $null = Install-DFTool sshy -ToolsPath $script:Tools 3>$null 6>$null
            Get-TestSigning | Should -Be $script:Ssh
        }
    }

    Context 'when something goes wrong' {
        It 'puts every setting back when a later step fails' {
            Mock Invoke-DFSetupDesktop { throw 'broken' }
            Set-TestChoice sshy $script:Key
            (Invoke-TestSetup sshy).Result | Should -Be 'NotSetUp'
            Get-Content $script:HomeFile, $script:XdgFile -Raw | Should -Be $script:Files
            (Get-TestEntry sshy)['gitRoles'] | Should -BeNullOrEmpty
        }
        It 'puts the first back when git refuses the second' {
            Add-Content $script:HomeFile "[user]`n`tsigningkey = a`n`tsigningkey = b"   # git won't replace one of two
            $files = Get-Content $script:HomeFile, $script:XdgFile -Raw
            Set-TestChoice sshy $script:Key
            (Invoke-TestSetup sshy).Result | Should -Be 'NotSetUp'
            Get-Content $script:HomeFile, $script:XdgFile -Raw | Should -Be $files
        }
        It 'gives the role back to the tool that had it when a switch fails' {
            Set-TestChoice sshy $script:Key
            $null = Invoke-TestSetup sshy
            $record = Get-TestRecord sshy
            Mock Invoke-DFSetupDesktop { throw 'broken' }
            Set-TestChoice webby
            $null = Invoke-TestSetup webby
            Get-TestSigning | Should -Be $script:Ssh
            Get-TestRecord sshy | Should -Be $record
        }
    }

    Context 'when the program moves' {
        BeforeEach { Set-TestChoice sshy $script:Key; $null = Invoke-TestSetup sshy }
        It 'uses git''s own when it is gone, and changes nothing else' {
            Remove-Item $script:Keygen
            $null = Invoke-TestSetup sshy
            Get-TestSigning | Should -Be "gpg.format=ssh user.signingkey=$($script:Key) gpg.ssh.program= gpg.x509.program="
        }
        It 'does not switch to another key while it repairs' {
            Set-TestChoice sshy 'ABCD1234'
            $tool = (Import-DFToolDb -ToolsPath $script:Tools)['sshy']
            (Get-DFSetupGitRole -Tool $tool -Entry (Get-TestEntry sshy) -Repair).Changes | Should -BeNullOrEmpty
        }
    }

    Context 'when a shell opens' {
        BeforeEach { Set-TestChoice sshy $script:Key; $null = Invoke-TestSetup sshy; Mock Get-DFGitSetting { throw 'a load never starts git' } }
        It 'says nothing while your config and git agree' {
            Get-TestLoad @{ Tools = @('sshy'); Defaults = @{ 'commit-signing' = 'sshy' }; SigningKey = $script:Key } | Should -Not -Match 'signing|git'
        }
        It 'names the command when they differ: <name>' -ForEach @(
            @{ name = 'another tool'; default = 'webby'; key = $true; says = 'names webby for commit-signing, and git isn''t set up for it yet\. Run Initialize-DFTool webby' }
            @{ name = 'another key'; default = 'sshy'; key = $false; says = 'another SigningKey than git was set up with\. Run Initialize-DFTool sshy' }
            @{ name = 'no tool'; default = ''; key = $true; says = 'no longer names a tool for commit-signing, and git still uses sshy\. Run Initialize-DFTool sshy' }
        ) {
            $config = @{ Tools = @('sshy', 'webby') }
            if ($default) { $config.Defaults = @{ 'commit-signing' = $default } }
            if ($key) { $config.SigningKey = $script:Key }
            Get-TestLoad $config | Should -Match $says
        }
        It 'never lets another tool stand in for one that isn''t requested' {
            $said = Get-TestLoad @{ Tools = @('sshy'); Defaults = @{ 'commit-signing' = 'webby' }; SigningKey = $script:Key }
            $said | Should -Match 'names .webby., which is not requested in Tools — no other tool takes its place'
            $said | Should -Not -Match 'Install-DFTool|Initialize-DFTool'
        }
    }
}
