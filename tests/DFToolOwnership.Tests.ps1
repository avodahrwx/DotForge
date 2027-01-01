BeforeAll {
    . "$PSScriptRoot/TestSupport.ps1"
    foreach ($f in Get-DFTestModuleFile) { . $f }
}

# Which tools' config DotForge owns, and whether a requested tool's old
# locations hold content DotForge would hide
# (docs/superpowers/specs/2026-10-11-config-ownership-design.md).
Describe 'Config ownership detection' {
    BeforeEach {
        Set-DFTestXdg
        $script:FakeHome = Join-Path $TestDrive 'home'
        $script:FakeApp = Join-Path $TestDrive 'appdata'
        # TestDrive lasts for the whole Describe: start each test with no files.
        Remove-Item $script:FakeHome, $script:FakeApp, (Join-Path $TestDrive 'xdg') -Recurse -Force -ErrorAction Ignore
        Mock Get-DFNativeRoot { switch ($Name) { 'HOME' { $script:FakeHome } 'APPDATA' { $script:FakeApp } default { $null } } }
        [Environment]::SetEnvironmentVariable('T_CONF', $null, 'Process')
        $script:Tool = ConvertTo-DFToolRecord ([pscustomobject]@{ name = 't'; executable = 't.exe'; xdg = [pscustomobject]@{
            method = 'env'; vars = [pscustomobject]@{ T_CONF = '${XDG_CONFIG_HOME}/t'; T_CACHE = '${XDG_CACHE_HOME}/t' }
            native = [pscustomobject]@{ T_CONF = @('${APPDATA}/t', '${HOME}/.t') } } })
    }
    AfterEach {
        [Environment]::SetEnvironmentVariable('T_CONF', $null, 'Process')
        Restore-DFTestXdg
    }

    It 'lists config, data and state variables, not caches' {
        (Get-DFToolRelocation -Tool $script:Tool).Key | Should -Be @('T_CONF')
    }
    It 'lists seed targets and native target keys' {
        $tool = ConvertTo-DFToolRecord ([pscustomobject]@{ name = 'w'; executable = 'w.exe'
            xdg = [pscustomobject]@{ method = 'wrapper'; native = [pscustomobject]@{ '${XDG_STATE_HOME}/w/history' = @('${HOME}/.w_history') } }
            setup = [pscustomobject]@{ seed = [pscustomobject]@{ '${XDG_CONFIG_HOME}/w/w.conf' = 'w/w.conf' } } })
        (Get-DFToolRelocation -Tool $tool).Key | Should -Be @('${XDG_CONFIG_HOME}/w/w.conf', '${XDG_STATE_HOME}/w/history')
    }
    It 'uses the target a setting names instead of the default (glow''s configFile)' {
        $tool = ConvertTo-DFToolRecord ([pscustomobject]@{ name = 'w'; executable = 'w.exe'
            settings = [pscustomobject]@{ configFile = (Join-Path $script:FakeHome '.w.yml') }
            xdg = [pscustomobject]@{ method = 'wrapper'; native = [pscustomobject]@{
                '${XDG_CONFIG_HOME}/w/w.yml' = [pscustomobject]@{ paths = @('${HOME}/.w.yml'); setting = 'configFile' } } } })
        Set-Content (Join-Path (New-Item -ItemType Directory -Force $script:FakeHome) '.w.yml') 'mine'
        (Get-DFToolRelocation -Tool $tool).Target | Should -Be (ConvertTo-DFPath (Join-Path $script:FakeHome '.w.yml'))
        (Find-DFToolConflict -Tool $tool -Ownership @{}).Conflicts | Should -BeNullOrEmpty
    }
    It 'takes one file for one file when a link of yours leads from one place to the other: <Case>' -Skip:(-not $IsWindows) -ForEach @(
        @{ Also = $null; Case = 'the XDG folder leads to the old one'; Link = { Join-Path $Env:XDG_CONFIG_HOME 'w' }; To = { Join-Path $script:FakeApp 'w' } }
        @{ Also = $null; Case = 'the old folder leads to the XDG one'; Link = { Join-Path $script:FakeApp 'w' }; To = { Join-Path $Env:XDG_CONFIG_HOME 'w' } }
        @{ Case = 'both lead to your dotfiles'; Link = { Join-Path $script:FakeApp 'w' }; To = { Join-Path $script:FakeHome 'dotfiles/w' }; Also = { Join-Path $Env:XDG_CONFIG_HOME 'w' } }
        @{ Also = $null; Case = 'a folder higher up'; Link = { $Env:XDG_CONFIG_HOME }; To = { $script:FakeApp } }
    ) {
        $tool = ConvertTo-DFToolRecord ([pscustomobject]@{ name = 'w'; executable = 'w.exe'; xdg = [pscustomobject]@{ method = 'env'
            vars = [pscustomobject]@{ T_CONF = '${XDG_CONFIG_HOME}/w/w.yml' }; native = [pscustomobject]@{ T_CONF = @('${APPDATA}/w/w.yml') } } })
        $folder = & $To; $null = [IO.Directory]::CreateDirectory($folder)
        $links = @(foreach ($place in $Link, $Also) { if ($place) { & $place } })
        foreach ($path in $links) { $null = [IO.Directory]::CreateDirectory((Split-Path $path)); $null = New-Item -ItemType Junction -Path $path -Target $folder }
        $file = Join-Path $script:FakeApp 'w/w.yml'; $null = [IO.Directory]::CreateDirectory((Split-Path $file)); [IO.File]::WriteAllText($file, 'mine')
        [IO.File]::ReadAllText((Join-Path $Env:XDG_CONFIG_HOME 'w/w.yml')) | Should -Be 'mine'
        try { (Find-DFToolConflict -Tool $tool -Ownership @{}).Conflicts | Should -BeNullOrEmpty }
        finally { foreach ($path in $links) { [IO.Directory]::Delete($path) } }
    }
    It 'finds no conflict when the old locations are absent' {
        (Find-DFToolConflict -Tool $script:Tool -Ownership @{}).Conflicts | Should -BeNullOrEmpty
    }
    It 'treats an empty old folder as nothing there' {
        New-Item -ItemType Directory -Force (Join-Path $script:FakeApp 't' 'sub') | Out-Null
        (Find-DFToolConflict -Tool $script:Tool -Ownership @{}).Conflicts | Should -BeNullOrEmpty
    }
    It 'reports a conflict when an old location has a file' {
        New-Item -ItemType File -Force (Join-Path $script:FakeApp 't' 'config') | Out-Null
        $conflicts = @((Find-DFToolConflict -Tool $script:Tool -Ownership @{}).Conflicts)
        $conflicts.Count | Should -Be 1
        $conflicts[0].OldPaths | Should -Be @(ConvertTo-DFPath (Join-Path $script:FakeApp 't'))
        $conflicts[0].Target | Should -Be (ConvertTo-DFPath (Join-Path $Env:XDG_CONFIG_HOME 't'))
    }
    It 'reports a conflict even when the XDG location has content too' {
        New-Item -ItemType File -Force (Join-Path $script:FakeApp 't' 'config') | Out-Null
        New-Item -ItemType File -Force (Join-Path $Env:XDG_CONFIG_HOME 't' 'config') | Out-Null
        @((Find-DFToolConflict -Tool $script:Tool -Ownership @{}).Conflicts).Count | Should -Be 1
    }
    Context 'when you already point the variable at the XDG folder' {
        BeforeEach {
            New-Item -ItemType File -Force (Join-Path $script:FakeApp 't' 'config') | Out-Null
            $script:Target = Join-Path $Env:XDG_CONFIG_HOME 't'
            [Environment]::SetEnvironmentVariable('T_CONF', $script:Target, 'Process')
        }
        It 'uses the data there, and leaves the other folder alone without a question' {
            New-Item -ItemType File -Force (Join-Path $script:Target 'config') | Out-Null
            $result = Find-DFToolConflict -Tool $script:Tool -Ownership @{}
            $result.Conflicts | Should -BeNullOrEmpty
            $result.Complete | Should -BeTrue
        }
        It 'still finds the other data when the XDG folder has none' {
            @((Find-DFToolConflict -Tool $script:Tool -Ownership @{}).Conflicts).Action | Should -Be 'Link'
        }
        It 'still asks when it was DotForge that set the variable' {
            New-Item -ItemType File -Force (Join-Path $script:Target 'config') | Out-Null
            @((Find-DFToolConflict -Tool $script:Tool -Ownership @{} -Written @{ T_CONF = $script:Target }).Conflicts).Action | Should -Be 'Conflict'
        }
    }
    Context 'files an installer made' {
        BeforeEach {
            $script:Tool.xdg.native.T_CONF.ignore = [string[]]@('common.conf', '*.lock')
            $script:App = Join-Path $script:FakeApp 't'
            foreach ($name in 'common.conf', 'a.lock') { New-Item -ItemType File -Force (Join-Path $script:App $name) | Out-Null }
        }
        It 'counts a folder with only those as empty' { (Find-DFToolConflict -Tool $script:Tool -Ownership @{}).Conflicts | Should -BeNullOrEmpty }
        It 'finds any other file, and one of those names deeper down' -ForEach @('key', 'sub/common.conf') {
            New-Item -ItemType File -Force (Join-Path $script:App $_) | Out-Null
            @((Find-DFToolConflict -Tool $script:Tool -Ownership @{}).Conflicts).Count | Should -Be 1
        }
        It 'links when the XDG folder holds only those' {
            foreach ($path in "$script:App/key", "$Env:XDG_CONFIG_HOME/t/common.conf") { New-Item -ItemType File -Force $path | Out-Null }
            @((Find-DFToolConflict -Tool $script:Tool -Ownership @{}).Conflicts).Action | Should -Be 'Link'
        }
    }
    It 'skips an old path that is the target or inside it' {
        $tool = ConvertTo-DFToolRecord ([pscustomobject]@{ name = 't'; executable = 't.exe'; xdg = [pscustomobject]@{
            method = 'env'; vars = [pscustomobject]@{ T_CONF = '${XDG_CONFIG_HOME}/t' }
            native = [pscustomobject]@{ T_CONF = @('${XDG_CONFIG_HOME}/t', '${XDG_CONFIG_HOME}/t/inner') } } })
        New-Item -ItemType File -Force (Join-Path $Env:XDG_CONFIG_HOME 't' 'inner' 'x') | Out-Null
        (Find-DFToolConflict -Tool $tool -Ownership @{}).Conflicts | Should -BeNullOrEmpty
    }
    It 'makes no file-system checks for an owned tool' {
        Mock Test-DFPathHasContent { throw 'checked' }
        (Find-DFToolConflict -Tool $script:Tool -Ownership @{ t = [pscustomobject]@{ how = 'clean' } }).Conflicts | Should -BeNullOrEmpty
    }
    It 'skips a variable the user already set, and says the check is incomplete' {
        New-Item -ItemType File -Force (Join-Path $script:FakeApp 't' 'config') | Out-Null
        [Environment]::SetEnvironmentVariable('T_CONF', 'C:\mine', 'Process')
        $result = Find-DFToolConflict -Tool $script:Tool -Ownership @{}
        $result.Conflicts | Should -BeNullOrEmpty
        $result.Complete | Should -BeFalse
    }
    It 'expands ${SCOOP} like the other roots' {
        Mock Get-DFNativeRoot { if ($Name -eq 'SCOOP') { 'C:\s' } }
        Expand-DFNativePath '${SCOOP}/persist/x' | Should -Be (ConvertTo-DFPath 'C:\s\persist\x')
    }
    It 'expands an unset root to nothing, so that path is skipped' {
        Expand-DFNativePath '${LOCALAPPDATA}/t' | Should -BeNullOrEmpty
    }
    It 'expands a root and canonicalizes the path' {
        Expand-DFNativePath '${HOME}/.t/./x' | Should -Be (ConvertTo-DFPath (Join-Path $script:FakeHome '.t' 'x'))
    }
    It 'round-trips the ownership file' {
        Save-DFToolOwnership -Ownership @{ t = [pscustomobject]@{ since = 'x'; how = 'adopt' } } -Name t
        (Read-DFToolOwnership)['t'].how | Should -Be 'clean' -Because 'adopt, from an older version, also ended in the XDG folders'
    }
    It 'keeps entries another shell recorded after this one read the file' {
        Save-DFToolOwnership -Ownership @{ a = [pscustomobject]@{ since = 'x'; how = 'clean' } } -Name a
        $mine = Read-DFToolOwnership
        # Another shell adopts b meanwhile.
        Save-DFToolOwnership -Ownership @{ a = [pscustomobject]@{ since = 'x'; how = 'clean' }; b = [pscustomobject]@{ since = 'y'; how = 'adopt' } } -Name a, b
        $mine['c'] = [pscustomobject]@{ since = 'z'; how = 'clean' }
        Save-DFToolOwnership -Ownership $mine -Name c
        $now = Read-DFToolOwnership
        @($now.Keys | Sort-Object) | Should -Be @('a', 'b', 'c')
    }
    It 'removes an entry this shell dropped, and only that one' {
        Save-DFToolOwnership -Ownership @{ a = [pscustomobject]@{ how = 'clean' }; b = [pscustomobject]@{ how = 'adopt' } } -Name a, b
        $mine = Read-DFToolOwnership
        $mine.Remove('a')
        Save-DFToolOwnership -Ownership $mine -Name a
        @((Read-DFToolOwnership).Keys) | Should -Be @('b')
    }
    It 'reads a missing ownership file as empty' {
        (Read-DFToolOwnership).Count | Should -Be 0
    }
    It 'returns null, without a message, when the machine record cannot be read' {
        $path = Get-DFMachineRecordPath
        New-DFDirectory (Split-Path $path) | Out-Null
        Set-Content $path '{ not json'
        $output = @(Read-DFToolOwnership 3>&1 2>&1)
        $output.Count | Should -Be 1   # the $null itself
        $output[0] | Should -BeNullOrEmpty
        { Save-DFToolOwnership -Ownership @{} -Name t } | Should -Throw '*tools.json*can''t be read*'
        Get-Content $path -Raw | Should -Match 'not json'
    }
}

Describe 'Get-DFNativeRoot outside the test suite' {
    It 'ignores a leftover DF_TEST_NATIVE_ROOT environment variable' {
        # A variable can outlive a test run in a live shell; only the test
        # loader's own script variable may redirect the roots.
        $savedEnv = $Env:DF_TEST_NATIVE_ROOT
        $savedVar = Get-Variable -Name DFTestNativeRoot -Scope Script -ValueOnly -ErrorAction Ignore
        try {
            $Env:DF_TEST_NATIVE_ROOT = Join-Path $TestDrive 'leaked'
            Remove-Variable -Name DFTestNativeRoot -Scope Script -ErrorAction Ignore
            Get-DFNativeRoot -Name HOME | Should -Be $HOME
        } finally {
            $Env:DF_TEST_NATIVE_ROOT = $savedEnv
            if ($null -ne $savedVar) { $script:DFTestNativeRoot = $savedVar }
        }
    }
}

Describe 'Where scoop is, when SCOOP isn''t set' {
    BeforeEach {
        $script:SavedRoot = $script:DFTestNativeRoot; $script:DFTestNativeRoot = $null
        $script:SavedScoop = $Env:SCOOP; $script:SavedPath = $Env:Path
        Set-DFProcessVariable -Name SCOOP -Value $null; $Env:Path = Join-Path $TestDrive 'none'
    }
    AfterEach { $script:DFTestNativeRoot = $script:SavedRoot; Set-DFProcessVariable -Name SCOOP -Value $script:SavedScoop; $Env:Path = $script:SavedPath }
    It 'is its own default folder' { Expand-DFNativePath '${SCOOP}/persist/x' | Should -Be (ConvertTo-DFPath (Join-Path $HOME 'scoop/persist/x')) }
    It 'is the folder its command is in: another one can be chosen in scoop''s own settings' {
        $shims = Join-Path $TestDrive 'my scoop/shims'; $null = New-Item -ItemType Directory $shims; Set-Content (Join-Path $shims 'scoop.cmd') ''
        $Env:Path = $shims
        Get-DFNativeRoot -Name SCOOP | Should -Be (Join-Path $TestDrive 'my scoop')
    }
    It 'is what the variable says when it''s set' { $Env:SCOOP = 'C:\s'; Get-DFNativeRoot -Name SCOOP | Should -Be 'C:\s' }
}

Describe 'The test suite never looks in the real old config locations' {
    It 'points every native root under the test drive' {
        foreach ($name in 'HOME', 'APPDATA', 'LOCALAPPDATA') {
            Get-DFNativeRoot -Name $name | Should -BeLike "$TestDrive*"
        }
    }
}
