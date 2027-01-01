#Requires -Version 7.2
# What a package manager had before DotForge asked it to install is yours: it's set up, and never uninstalled or offered for it as DotForge's own.
# scoop, cargo and others answer "already installed" with exit code 0, so their answer alone proves nothing.
Set-StrictMode -Version Latest
BeforeAll {
    . "$PSScriptRoot/TestSupport.ps1"
    foreach ($f in Get-DFTestModuleFile) { . $f }
    function Set-TestRecord([string]$Name, [hashtable]$Field = @{}) { (@{ name = $Name; executable = "$Name.exe"; packages = @{ crates = $Name } } + $Field) | ConvertTo-Json -Depth 8 | Set-Content (Join-Path $script:Tools "$Name.json") }
    function Get-TestEntry([string]$Name = 'runa') { (Get-DFMachineRecordState).Tools[$Name] }
    function Get-TestCrateList { if ($script:ListFails) { throw 'not now' }; foreach ($id in $script:Packages.Keys) { [pscustomobject]@{ Id = $id; Installed = $script:Packages[$id]; Available = $null } } }
    function Install-Test([string[]]$Name = 'runa') { @(Install-DFTool $Name -PassThru -Confirm:$false -ToolsPath $script:Tools 3>$null 6>$null) }
    function Get-TestPrune([string]$Name = 'runa') {
        $db = Import-DFToolDb -ToolsPath $script:Tools
        Get-DFUninstallAnswer -For Prune -Plan (Get-DFUninstallPlan -Tool $db[$Name] -Lookup (New-DFUninstallLookup -ToolDb $db) -Cache @{} -ToolsPath $script:Tools)
    }
}

Describe 'A package that was there before DotForge installed it' -Skip:(-not $IsWindows) {
    BeforeEach {
        Remove-Item (Join-Path $TestDrive '*') -Recurse -Force -ErrorAction Ignore
        Set-DFTestXdg; Reset-DFTestSession; Set-DFTestConfig $null
        $script:SavedPath = $Env:Path
        $script:Tools = Join-Path $TestDrive 'Tools'; $null = New-Item -ItemType Directory $script:Tools
        $script:Bin = ConvertTo-DFPath (Join-Path $TestDrive 'crate/bin'); $null = New-Item -ItemType Directory $script:Bin
        $managers = Join-Path $TestDrive 'managers'; $null = New-Item -ItemType Directory $managers; Set-Content "$managers/crate.exe" 'x'
        $Env:Path = $managers
        # Like cargo: its programs are only found once it has loaded, so a shell can plan to install what is there.
        $script:Crate = @{ from = 'crates'; install = @('crate', 'install', '{id}'); remove = @('crate', 'uninstall', '{id}'); list = 'Get-TestCrateList'; putsIn = @($script:Bin.Replace('\', '/')); foundAfterLoad = $true }
        Set-TestRecord crate @{ installs = $script:Crate }
        Set-Content "$script:Tools/crate.ps1" "Add-DFToPath '$script:Bin'"
        Set-TestRecord runa; Set-TestRecord runb
        $script:Packages = @{ runa = '1.0' }; Set-Content "$script:Bin/runa.exe" 'yours'
        $script:ListFails = $false
        $script:Calls = [System.Collections.Generic.List[string]]::new()
        Mock Invoke-DFManagerCommand {
            $script:Calls.Add($Argv -join ' ')
            $id = $Argv[2]
            if ($Argv[1] -eq 'uninstall') { $script:Packages.Remove($id); [IO.File]::Delete("$script:Bin/$id.exe"); return [pscustomobject]@{ ExitCode = 0; Output = '' } }
            if ($Argv[0] -eq 'store') { [IO.File]::WriteAllText((Join-Path $TestDrive "managers/$id.exe"), 'yours') }
            if ($script:Packages.ContainsKey($id)) { return [pscustomobject]@{ ExitCode = 0; Output = "$id is already installed" } }
            $script:Packages[$id] = '1.0'; [IO.File]::WriteAllText("$script:Bin/$id.exe", 'new')
            [pscustomobject]@{ ExitCode = 0; Output = '' }
        }
        Mock Update-DFPathFromRegistry {}; Mock Get-DFRegistryPath { '' }; Mock Test-DFElevated { $false }; Mock Write-DFConflictNotice {}; Mock Test-DFInteractiveHost { $false }; Mock Read-DFInstallChoice { $Default }
    }
    AfterEach { $Env:Path = $script:SavedPath; Set-DFTestConfig $null; Restore-DFTestXdg }

    It 'stays when its setup fails' {
        Set-Content "$script:Tools/runa.setup.ps1" "throw 'no'"
        "$((Install-Test).Result)" | Should -Be 'NotSetUp'
        $script:Calls | Should -Be 'crate install runa'
        Test-Path "$script:Bin/runa.exe" | Should -BeTrue
        (Get-TestEntry).Keys | Should -Not -Contain 'source'
    }
    It 'is set up, and is not noted as DotForge''s' {
        $row = Install-Test
        "$($row.Result): $($row.Detail)" | Should -Be 'Installed: crate had it already'
        $entry = Get-TestEntry
        $entry['state'] | Should -Be 'ready'
        $entry['needs'] | Should -Be 'crate'
        foreach ($field in 'source', 'package', 'program') { $entry.Keys | Should -Not -Contain $field }
        (Get-TestPrune).Go | Should -BeFalse
    }
    It 'says so when its program isn''t where it should be, and doesn''t send you to a new shell' {
        Remove-Item "$script:Bin/runa.exe"
        $row = Install-Test
        "$($row.Result): $($row.Detail)" | Should -Be "NotFound: crates had it already, and 'runa.exe' isn't found. That installation may be damaged"
        $script:Packages.ContainsKey('runa') | Should -BeTrue
        (Get-TestEntry)?.Keys | Should -Not -Contain 'source'
    }
    It 'no longer needs the package manager that an earlier installation came from' {
        # A package manager whose programs are found without it. It had the package, and only puts its command back.
        Set-Content (Join-Path $TestDrive 'managers/store.exe') 'x'; Remove-Item "$script:Bin/runa.exe"
        Set-TestRecord store @{ installs = @{ from = 'store'; install = @('store', 'install', '{id}'); remove = @('store', 'uninstall', '{id}'); list = 'Get-TestCrateList' } }
        '{ "name": "runa", "executable": "runa.exe", "packages": { "store": "runa" } }' | Set-Content "$script:Tools/runa.json"
        Update-DFMachineRecord { param([hashtable]$Tools) $Tools['runa'] = [ordered]@{ state = 'ready'; requestedBy = 'manual'; needs = @('crate') } }
        $row = Install-Test
        "$($row.Result): $($row.Detail)" | Should -Be 'Installed: store had it already'
        (Get-TestEntry).Keys | Should -Not -Contain 'needs'
    }
    It 'stays DotForge''s when DotForge had installed it earlier' {
        Update-DFMachineRecord { param([hashtable]$Tools) $Tools['runa'] = [ordered]@{ state = 'not-set-up'; requestedBy = 'manual'; source = 'crates'; package = [ordered]@{ id = 'runa' } } }
        $null = Install-Test
        "$((Get-TestEntry)['source']) $((Get-TestEntry)['package']['id'])" | Should -Be 'crates runa'
        (Get-TestPrune).Go | Should -BeTrue
    }
    It 'is not DotForge''s either when the package manager could not say whether it was there: <Case>' -ForEach @(
        @{ Case = 'its list fails'; Change = { $script:ListFails = $true } }
        @{ Case = 'it has no list'; Change = { $script:Crate.Remove('list'); Set-TestRecord crate @{ installs = $script:Crate } } }
    ) {
        . $Change
        Set-Content "$script:Tools/runb.setup.ps1" "throw 'no'"
        $rows = Install-Test runa, runb
        "$($rows[0].Result): $($rows[0].Detail)" | Should -Be "Installed: via crate. It couldn't say first whether you had it, so DotForge doesn't count it as its own"
        $rows[1].Result | Should -Be 'NotSetUp'
        $script:Calls | Should -Be 'crate install runa', 'crate install runb'
        foreach ($name in 'runa', 'runb') { foreach ($field in 'source', 'package', 'program') { (Get-TestEntry $name).Keys | Should -Not -Contain $field } }
    }
    It 'a new one is DotForge''s: noted, and uninstalled again when its setup fails' {
        (Install-Test runb).Result | Should -Be 'Installed'
        "$((Get-TestEntry runb)['source']) $((Get-TestEntry runb)['package']['id'])" | Should -Be 'crates runb'
        (Get-TestPrune runb).Go | Should -BeTrue
        $script:Packages.Remove('runb'); [IO.File]::Delete("$script:Bin/runb.exe"); Reset-DFTestSession; $Env:Path = Join-Path $TestDrive 'managers'
        Remove-Item (Join-Path $Env:XDG_STATE_HOME 'dotforge') -Recurse -Force
        Set-Content "$script:Tools/runb.setup.ps1" "throw 'no'"
        (Install-Test runb).Result | Should -Be 'Failed'
        $script:Calls[-1] | Should -Be 'crate uninstall runb'
    }
}
