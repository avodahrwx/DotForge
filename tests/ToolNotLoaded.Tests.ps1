#Requires -Version 7.2
# Commands about a tool that a new shell doesn't load: it's on this PC, but only found once its package manager has loaded.
Set-StrictMode -Version Latest
BeforeAll {
    . "$PSScriptRoot/TestSupport.ps1"
    foreach ($f in Get-DFTestModuleFile) { . $f }

    function Set-TestRecord([string]$Name, [hashtable]$Field = @{}) {
        $record = @{ name = $Name; executable = "$Name.exe"; packages = @{ scoop = $Name } }
        foreach ($key in $Field.Keys) { $record[$key] = $Field[$key] }
        $record | ConvertTo-Json -Depth 8 | Set-Content (Join-Path $script:Tools "$Name.json")
    }
    # DotForge notes the package with the source: here it has the tool's name.
    function Set-TestEntry([hashtable]$Entries) {
        foreach ($name in $Entries.Keys) { if ($Entries[$name]['source']) { $Entries[$name]['package'] = [ordered]@{ id = $name } } }
        Update-DFMachineRecord { param([hashtable]$Tools) foreach ($name in $Entries.Keys) { $Tools[$name] = $Entries[$name] } }
    }
    function New-TestEntry([string]$By = 'config', [hashtable]$More = @{}) { [ordered]@{ state = 'ready'; requestedBy = $By } + $More }
    function Get-TestEntry([string]$Name) { (Get-DFMachineRecordState).Tools[$Name] }
    function Start-TestShell([string]$Config) {
        Reset-DFTestSession; $script:DFSessionConfig = @{}; $script:DFSessionConfigured = $false; $script:DFConfigFromFile = $false
        $path = Get-DFConfigFilePath; $null = New-Item -ItemType Directory -Force (Split-Path $path); Set-Content -LiteralPath $path $Config
        Start-DFSession -ToolsPath $script:Tools 3>$null 6>$null
    }
    # The programs as files, where each package manager puts them. PATH leads nowhere: the PC the tests run on may have these tools.
    function New-TestProgram([string]$Path) { $null = New-Item -ItemType File -Force (Join-Path $TestDrive $Path) }
    function Hide-TestPath { $script:SavedPath = $Env:Path; $Env:Path = Join-Path $TestDrive 'none' }
    function Get-TestActive { @($script:DFSessionStatus.Values | Where-Object State -EQ 'Active' | ForEach-Object { $_.Name }) }
    function Get-TestText([scriptblock]$Do) { & $Do 6>&1 3>&1 | Out-String -Width 300 }
}

Describe 'A program that is only found once its package manager has loaded' {
    BeforeEach {
        Remove-Item (Join-Path $TestDrive '*') -Recurse -Force -ErrorAction Ignore
        Set-DFTestXdg; Reset-DFTestSession; Set-DFTestConfig $null
        $script:Tools = Join-Path $TestDrive 'Tools'; $null = New-Item -ItemType Directory -Force $script:Tools
        Hide-TestPath
        foreach ($path in 'apps/rustup/rustup.exe', 'apps/bun/bun.exe', 'crates/hexyl.exe') { New-TestProgram $path }
        Set-TestRecord bat
        Set-TestRecord scoop @{ installs = @{ from = 'scoop'; install = @('scoop', 'install', '{id}'); remove = @('scoop', 'uninstall', '{id}'); list = 'Get-FakeScoop'; putsIn = @("$($TestDrive.Replace('\', '/'))/apps/{id}") } }
        Set-TestRecord rustup
        Set-TestRecord cargo @{ packages = @{}; requires = @('rustup'); installs = @{ from = 'crates'; install = @('cargo', 'install', '{id}'); update = @('cargo', 'install', '{id}'); remove = @('cargo', 'uninstall', '{id}'); list = 'Get-FakeCargo'; foundAfterLoad = $true; putsIn = @("$($TestDrive.Replace('\', '/'))/crates") } }
        Set-TestRecord hexyl @{ packages = @{ crates = 'hexyl'; scoop = 'hexyl' } }
        $script:Installed = @('scoop.exe', 'bat.exe', 'rustup.exe')
        $script:Crates = @('hexyl')
        $script:Calls = [System.Collections.Generic.List[string]]::new()
        # cargo's folder is on PATH only once rustup has loaded.
        Mock Test-DFToolAvailable { $Executable -in $script:Installed -or ((Test-DFToolActive rustup) -and ($Executable -eq 'cargo.exe' -or $Executable -in @($script:Crates | ForEach-Object { "$_.exe" }))) }
        function script:Get-FakeScoop { param($Manager) foreach ($id in 'bat', 'rustup') { [pscustomobject]@{ Id = $id; Installed = '1' } } }
        function script:Get-FakeCargo { param($Manager) foreach ($id in $script:Crates) { [pscustomobject]@{ Id = $id; Installed = '1' } } }
        Mock Import-DFManagerOps {}
        Mock Invoke-DFManagerCommand {
            $script:Calls.Add($Argv -join ' ')
            if ($Argv[0] -eq 'cargo' -and $Argv[1] -eq 'uninstall') { $script:Crates = @($script:Crates | Where-Object { $_ -ne $Argv[2] }); [IO.File]::Delete((Join-Path $TestDrive "crates/$($Argv[2]).exe")) }
            [pscustomobject]@{ ExitCode = 0; Output = '' }
        }
        Mock Update-DFPathFromRegistry {}
        Mock Test-DFElevated { $false }
        Mock Write-DFConflictNotice {}
        Mock Test-DFInteractiveHost { $true }
        Mock Read-DFInstallChoice { 'y' }
        Set-TestEntry @{
            bat = (New-TestEntry config @{ source = 'scoop' }); hexyl = (New-TestEntry config @{ source = 'crates'; needs = @('cargo') })
            cargo = (New-TestEntry dependency); rustup = (New-TestEntry dependency @{ source = 'scoop' })
        }
        Start-TestShell "@{ Tools = @('bat') }"
        Get-TestActive | Should -Be 'bat'
    }
    AfterEach {
        $Env:Path = $script:SavedPath
        foreach ($name in 'Get-FakeScoop', 'Get-FakeCargo') { Remove-Item "function:$name" -ErrorAction Ignore }
        $script:DFSessionConfigured = $false; $script:DFConfigFromFile = $false
        Set-DFTestConfig $null; Restore-DFTestXdg
    }

    It 'a sync names it after you took it out, and -Prune uninstalls it through that manager' {
        Get-TestText { Sync-DFTool -ToolsPath $script:Tools } | Should -Match 'still installed: hexyl'
        Get-TestText { Sync-DFTool -Prune -WhatIf -ToolsPath $script:Tools } | Should -Match "hexyl\s+uninstall\s+cargo's hexyl 1, which DotForge installed: \S.*hexyl\.exe"
        $script:Calls | Should -BeNullOrEmpty
        (Sync-DFTool -Prune -PassThru -ToolsPath $script:Tools 6>$null).Result | Should -Be 'Removed'
        $script:Calls | Should -Be 'cargo uninstall hexyl'
    }
    It 'isn''t installed again when you put it back in Tools' {
        Set-Content -LiteralPath (Get-DFConfigFilePath) "@{ Tools = @('bat', 'hexyl') }"
        Sync-DFTool -Confirm:$false -ToolsPath $script:Tools 6>$null
        $script:Calls | Should -BeNullOrEmpty
        "$((Get-TestEntry hexyl)['source']) $((Get-TestEntry hexyl)['needs'])" | Should -Be 'crates cargo'
    }
    It 'loads here when you name it, and isn''t installed again' {
        (Install-DFTool hexyl -Confirm:$false -PassThru -ToolsPath $script:Tools 6>$null 3>$null).Result | Should -Be 'Ready'
        $script:Calls | Should -BeNullOrEmpty
        Get-TestActive | Should -Contain 'hexyl'
    }
    It 'Remove-DFTool and Update-DFTool find it' {
        (Update-DFTool hexyl -Confirm:$false -ToolsPath $script:Tools 3>$null 6>$null).Result | Should -Be 'Updated'
        (Remove-DFTool hexyl -Confirm:$false -ToolsPath $script:Tools 3>$null 6>$null).Result | Should -Be 'Removed'
        $script:Calls | Should -Be 'cargo install hexyl', 'cargo uninstall hexyl'
    }
    It 'is missing when the manager doesn''t have it any more, and a manager that is gone leaves no trace in the status: <Case>' -ForEach @(
        @{ Case = 'program gone'; Installed = 'scoop.exe', 'bat.exe', 'rustup.exe' }, @{ Case = 'manager gone'; Installed = 'scoop.exe', 'bat.exe' }
    ) {
        $script:Crates = @(); $script:Installed = $Installed
        Get-TestText { Sync-DFTool -ToolsPath $script:Tools } | Should -Not -Match 'hexyl'
        @(Get-DFToolStatus -Missing 3>$null).Name | Should -BeNullOrEmpty
    }
    It 'stays out of the way for a tool that is found without it' {
        $null = Install-DFTool bat -ToolsPath $script:Tools 6>$null 3>$null
        Get-TestActive | Should -Be 'bat'
    }
    It 'keeps what it needs, all the way down: <Command>' -ForEach @(
        @{ Command = '-Prune'; Do = { Sync-DFTool -Prune -WhatIf -ToolsPath $script:Tools }; Expected = 'rustup\s+keep\s+cargo needs it' }
        @{ Command = '-Prune, with no entry for cargo'; Do = { Update-DFMachineRecord { param([hashtable]$Tools) $Tools.Remove('cargo') }; Sync-DFTool -Prune -WhatIf -ToolsPath $script:Tools }; Expected = 'rustup\s+keep\s+cargo needs it' }
        @{ Command = '-Prune, with cargo excluded'; Do = { Set-Content -LiteralPath (Get-DFConfigFilePath) "@{ Tools = @('bat'); ExcludeTools = @('cargo') }"; Sync-DFTool -Prune -WhatIf -ToolsPath $script:Tools }; Expected = 'rustup\s+keep\s+cargo needs it' }
        @{ Command = '-Prune, with cargo excluded and the program here for another tool'; By = 'dependency'; Do = { Set-Content -LiteralPath (Get-DFConfigFilePath) "@{ Tools = @('bat'); ExcludeTools = @('cargo') }"; Sync-DFTool -Prune -WhatIf -ToolsPath $script:Tools }; Expected = 'rustup\s+keep\s+cargo needs it' }
        @{ Command = 'Remove-DFTool'; Do = { Remove-DFTool rustup -Confirm:$false -ToolsPath $script:Tools }; Expected = 'Refused\s+required by .*cargo' }
    ) {
        $mark = if ($_.ContainsKey('By')) { $_.By } else { 'manual' }
        Set-TestEntry @{ hexyl = (New-TestEntry $mark @{ source = 'crates'; needs = @('cargo') }); rustup = (New-TestEntry config @{ source = 'scoop' }) }
        Get-TestText $Do | Should -Match $Expected
        $script:Calls | Should -BeNullOrEmpty
    }
    It 'says nothing in a plain sync about a tool that another one on this PC needs' {
        Set-TestEntry @{ hexyl = (New-TestEntry manual @{ source = 'crates'; needs = @('cargo') }); rustup = (New-TestEntry config @{ source = 'scoop' }) }
        Get-TestText { Sync-DFTool -ToolsPath $script:Tools } | Should -Not -Match 'rustup'
    }
}

Describe 'A package manager you took out of Tools' {
    BeforeEach {
        Remove-Item (Join-Path $TestDrive '*') -Recurse -Force -ErrorAction Ignore
        Set-DFTestXdg; Reset-DFTestSession; Set-DFTestConfig $null
        $script:Tools = Join-Path $TestDrive 'Tools'; $null = New-Item -ItemType Directory -Force $script:Tools
        Hide-TestPath
        foreach ($path in 'apps/rustup/rustup.exe', 'apps/bun/bun.exe', 'crates/hexyl.exe') { New-TestProgram $path }
        Set-TestRecord bat
        Set-TestRecord scoop @{ installs = @{ from = 'scoop'; install = @('scoop', 'install', '{id}'); remove = @('scoop', 'uninstall', '{id}'); list = 'Get-FakeScoop'; putsIn = @("$($TestDrive.Replace('\', '/'))/apps/{id}") } }
        foreach ($name in 'bun.json', 'bun.manage.ps1') { Copy-Item "$PSScriptRoot/../Tools/$name" $script:Tools }
        $script:SavedBun = $Env:BUN_INSTALL; $Env:BUN_INSTALL = $null
        $script:Packages = 1; $script:BunFails = $false
        $script:Calls = [System.Collections.Generic.List[string]]::new()
        $script:Installed = @('scoop.exe', 'bat.exe', 'bun.exe')
        Mock Test-DFToolAvailable { $Executable -in $script:Installed }
        function script:Get-FakeScoop { param($Manager) foreach ($id in 'bat', 'bun') { [pscustomobject]@{ Id = $id; Installed = '1' } } }
        # As bun answers: BUN_INSTALL says where the global packages are, else ~/.bun. None is an answer too, with exit code 0.
        Mock Invoke-DFManagerCommand {
            if ($Operation -ne 'list') { $script:Calls.Add($Argv -join ' '); [IO.File]::Delete((Join-Path $TestDrive 'apps/bun/bun.exe')); return [pscustomobject]@{ ExitCode = 0; Output = '' } }
            if ($script:BunFails) { return [pscustomobject]@{ ExitCode = 1; Output = 'error' } }
            $count = if ($Env:BUN_INSTALL -eq (Join-Path $Env:XDG_DATA_HOME 'bun')) { $script:Packages } else { 0 }
            [pscustomobject]@{ ExitCode = 0; Output = "global node_modules ($count installed)$(if ($count) { "`n+-- cowsay@1.6.0" })" }
        }
        Mock Update-DFPathFromRegistry {}
        Mock Test-DFElevated { $false }
        Mock Write-DFConflictNotice {}
        Mock Test-DFInteractiveHost { $true }
        Mock Read-DFInstallChoice { 'y' }
        Set-TestEntry @{ bat = (New-TestEntry config @{ source = 'scoop' })
            bun = (New-TestEntry config @{ source = 'scoop'; choice = 'Fresh'; locations = [ordered]@{ BUN_INSTALL = [ordered]@{ path = (Join-Path $Env:XDG_DATA_HOME 'bun'); how = 'variable' } } })
        }
        Start-TestShell "@{ Tools = @('bat') }"
    }
    AfterEach {
        $Env:Path = $script:SavedPath
        $Env:BUN_INSTALL = $script:SavedBun; Remove-Item function:Get-FakeScoop -ErrorAction Ignore
        $script:DFSessionConfigured = $false; $script:DFConfigFromFile = $false
        Set-DFTestConfig $null; Restore-DFTestXdg
    }
    It 'stays while it has packages, in a shell that didn''t load it, and its variable is unset again afterwards' {
        Get-TestText { Sync-DFTool -Prune -ToolsPath $script:Tools } | Should -Match 'bun\s+keep\s+it still has packages of its own'
        (Remove-DFTool bun -Confirm:$false -ToolsPath $script:Tools 3>$null 6>$null).Detail | Should -Match 'still has packages installed: cowsay'
        $script:Calls | Should -BeNullOrEmpty
        $Env:BUN_INSTALL | Should -BeNullOrEmpty
    }
    It 'stays when it can''t list them' {
        $script:BunFails = $true
        Get-TestText { Sync-DFTool -Prune -ToolsPath $script:Tools } | Should -Match "bun\s+keep\s+can't tell which packages"
        (Remove-DFTool bun -Confirm:$false -ToolsPath $script:Tools 3>$null 6>$null).Detail | Should -Match "can't tell what bun has installed"
        $script:Calls | Should -BeNullOrEmpty
    }
    It 'goes when it has none' {
        $script:Packages = 0
        (Sync-DFTool -Prune -PassThru -ToolsPath $script:Tools 3>$null 6>$null).Result | Should -Be 'Removed'
        $script:Calls | Should -Be 'scoop uninstall bun'
    }
    It 'stays when this run installs something through it' {
        Set-TestRecord cowthink @{ packages = @{ npm = 'cowthink' } }
        $script:Packages = 0
        Set-Content -LiteralPath (Get-DFConfigFilePath) "@{ Tools = @('bat', 'cowthink') }"
        $said = Get-TestText { Sync-DFTool -Prune -WhatIf -ToolsPath $script:Tools }
        $said | Should -Match 'bun: cowthink'
        $said | Should -Match 'bun\s+keep\s+this run installs with it'
    }
}
