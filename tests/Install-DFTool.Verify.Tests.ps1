#Requires -Version 7.2
BeforeAll {
    . "$PSScriptRoot/TestSupport.ps1"
    foreach ($f in Get-DFTestModuleFile) { . $f }

    function Set-TestRecord([string]$Name, [hashtable]$Field = @{}) { (@{ name = $Name; executable = "$Name.exe" } + $Field) | ConvertTo-Json -Depth 8 | Set-Content (Join-Path $script:Tools "$Name.json") }
    function Get-TestEntry([string]$Name = 'vm') { (Get-DFMachineRecordState).Tools[$Name] }
    function Install-Test([hashtable]$With = @{}) { @(Install-DFTool @With -PassThru -ToolsPath $script:Tools -WarningVariable script:Warned 3>$null 6>$null) }
    function Get-TestRow($Rows, [string]$Name) { $Rows | Where-Object Tool -eq $Name }
    function Start-TestShell([string[]]$Tools = @()) {
        Reset-DFTestSession
        [Environment]::SetEnvironmentVariable('VM_DIR', $null, 'Process')
        Start-DFSession -Config @{ Tools = $Tools } -ToolsPath $script:Tools -WarningVariable script:Warned 3>$null 6>$null
    }
}

# vm is a version manager like fnm: it isn't usable until rt, installed through it, is the default.
Describe 'Install-DFTool: verify, finish and needs-action' {
    BeforeEach {
        Get-ChildItem $TestDrive -Recurse -Force | Where-Object LinkTarget | ForEach-Object { Remove-DFToolLink $_.FullName }
        Remove-Item (Join-Path $TestDrive '*') -Recurse -Force -ErrorAction Ignore
        Set-DFTestXdg; Reset-DFTestSession; Set-DFTestConfig $null
        [Environment]::SetEnvironmentVariable('VM_DIR', $null, 'Process')
        $script:Tools = Join-Path $TestDrive 'Tools'; $null = New-Item -ItemType Directory -Force $script:Tools
        $script:Default = Join-Path $Env:XDG_DATA_HOME 'vm' 'default'
        Set-TestRecord scoop @{ installs = @{ from = 'scoop'; install = @('scoop', 'install', '{id}') } }
        Set-TestRecord vm @{
            packages = @{ scoop = 'vm' }; installs = @{ from = 'vm'; install = @('vm', 'install', '{id}') }
            xdg = @{ method = 'env'; vars = @{ VM_DIR = '${XDG_DATA_HOME}/vm' }; native = @{ VM_DIR = @() }; dirs = @('${XDG_DATA_HOME}/vm') }
            verify = @(@{ path = '${XDG_DATA_HOME}/vm/default'; message = 'vm has no default'; finish = @{ tool = 'rt'; source = 'vm' } })
        }
        Set-TestRecord rt @{ packages = @{ vm = 'lts'; scoop = 'rt' } }
        $script:Installed = @('scoop.exe', 'vm.exe')
        $script:Calls = [System.Collections.Generic.List[string]]::new()
        $script:FailOn = ''
        Mock Test-DFToolAvailable { $Executable -in $script:Installed }
        Mock Invoke-DFManagerCommand {
            $script:Calls.Add($Argv -join ' ')
            if ($Argv[0] -eq $script:FailOn) { return [pscustomobject]@{ ExitCode = 1; Output = 'no network' } }
            if ($Argv[0] -eq 'vm') { $null = New-Item -ItemType Directory -Force $script:Default; $script:Installed += 'rt.exe' } else { $script:Installed += "$($Argv[2]).exe" }
            [pscustomobject]@{ ExitCode = 0; Output = '' }
        }
        Mock Update-DFPathFromRegistry {}
        Mock Test-DFElevated { $false }
        Mock Write-DFConflictNotice {}
        Mock Test-DFInteractiveHost { $true }
        Mock Read-DFInstallChoice { $Default }
    }
    AfterEach {
        [Environment]::SetEnvironmentVariable('VM_DIR', $null, 'Process')
        Set-DFTestConfig $null; Restore-DFTestXdg
    }

    It 'accepted: installs both in one run, and the tool is ready' {
        $script:Installed = @('scoop.exe')
        $rows = Install-Test @{ Name = 'vm' }
        $script:Calls | Should -Be 'scoop install vm', 'vm install lts'
        $rows.Result | Should -Be 'Installed', 'Installed'
        (Get-TestEntry)['state'] | Should -Be 'ready'
        (Get-TestEntry rt)['requestedBy'] | Should -Be 'dependency'
        Should -Invoke Read-DFInstallChoice -Times 1 -Exactly -ParameterFilter { $Prompt -eq 'vm has no default. Also install rt from vm?' }
        Should -Invoke Read-DFInstallChoice -Times 1 -Exactly -ParameterFilter { $Prompt -like '*as planned above*' }
    }
    It 'installs it from the named source even when you have it from another one' {
        $script:Installed += 'rt.exe'
        (Get-TestRow (Install-Test @{ Name = 'vm' }) vm).Result | Should -Be 'SetUp'
        $script:Calls | Should -Be 'vm install lts'
    }
    It 'a check that fails doesn''t end the wait for you to adopt another installation' {
        $db = Import-DFToolDb -ToolsPath $script:Tools
        foreach ($result in 'NotActive', 'Ready') {
            Update-DFMachineRecord { param([hashtable]$Tools) $Tools['vm'] = [ordered]@{ state = 'needs-adoption'; requestedBy = 'manual' } }
            Set-DFSetupCheckResult -Result @([pscustomobject]@{ Tool = 'vm'; Result = $result; Detail = '' }) -ToolDb $db
            (Get-TestEntry)['state'] | Should -Be 'needs-adoption'
        }
    }
    It 'declined: loaded, recorded as needs-action, and offered again by -Pending' {
        Mock Read-DFInstallChoice { if ($Prompt -like '*Also install*') { 'n' } else { $Default } }
        $row = Install-Test @{ Name = 'vm' }
        "$($row.Result): $($row.Detail)" | Should -Be 'NeedsAction: vm has no default; Install-DFTool vm can install rt from vm'
        $script:Calls | Should -BeNullOrEmpty
        (Get-TestEntry)['state'] | Should -Be 'needs-action'
        (Get-DFToolStatus vm).State | Should -Be 'Active'
        (Get-DFToolStatus -NeedsAction).Name | Should -Be 'vm'

        Mock Read-DFInstallChoice { $Default }
        (Get-TestRow (Install-Test @{ Pending = $true }) rt).Result | Should -Be 'Installed'
        (Get-TestEntry)['state'] | Should -Be 'ready'
        Get-DFToolStatus -NeedsAction | Should -BeNullOrEmpty
        (Get-DFToolStatus vm).Detail | Should -Not -Match 'needs action'
    }
    It 'failing: the tool still loads and says what is missing' {
        $script:FailOn = 'vm'
        $rows = Install-Test @{ Name = 'vm' }
        (Get-TestRow $rows rt).Result | Should -Be 'Failed'
        (Get-TestRow $rows vm).Result | Should -Be 'NeedsAction'
        (Get-DFToolStatus vm).State | Should -Be 'Active'
    }
    It 'no one to ask: left out without -UseDefaults, included with it' {
        Mock Test-DFInteractiveHost { $false }
        (Install-Test @{ Name = 'vm' }).Result | Should -Be 'NeedsAction'
        $script:Calls | Should -BeNullOrEmpty
        (Get-TestRow (Install-Test @{ Name = 'vm'; UseDefaults = $true }) rt).Result | Should -Be 'Installed'
        Should -Invoke Read-DFInstallChoice -Times 0
    }
    It '-WhatIf says it will ask, asks nothing and changes nothing' {
        $text = Install-DFTool -Name vm -WhatIf -ToolsPath $script:Tools *>&1 | Out-String
        $text | Should -Match "vm: vm has no default; you'll be asked whether to install rt from vm"
        Should -Invoke Read-DFInstallChoice -Times 0
        Test-Path (Get-DFMachineRecordPath) | Should -BeFalse
    }
    It 'offers nothing from a source you excluded' {
        Set-DFTestConfig @{ ExcludeSources = @('vm') }
        (Install-Test @{ Name = 'vm'; UseDefaults = $true }).Result | Should -Be 'NeedsAction'
        $script:Calls | Should -BeNullOrEmpty
    }
    It 'never says that every tool is set up while a check fails' {
        Mock Read-DFInstallChoice { if ($Prompt -like '*Also install*') { 'n' } else { $Default } }
        Set-DFTestConfig @{ Tools = @('vm') }
        $null = Install-Test @{ Name = 'vm' }
        $text = Install-DFTool -Pending -ToolsPath $script:Tools 3>$null 6>&1 | Out-String
        $text | Should -Match 'NeedsAction: vm'
        $text | Should -Not -Match 'every installed tool is set up'
    }
    It 'a tool that stopped working later is noticed by -Pending and Get-DFToolStatus' {
        Set-DFTestConfig @{ Tools = @('vm') }
        $null = Install-Test @{ Name = 'vm' }
        Remove-Item $script:Default
        (Get-DFToolStatus vm).Detail | Should -BeLike 'needs action: vm has no default; Install-DFTool vm can install rt from vm*'
        (Get-TestRow (Install-Test @{ Pending = $true }) rt).Result | Should -Be 'Installed'
        Test-Path $script:Default | Should -BeTrue
    }

    Context 'a new shell' {
        BeforeEach {
            Mock Test-DFInteractiveHost { $false }
            $null = Install-Test @{ Name = 'vm' }
        }
        It 'loads the tool with one line about it, which goes away once the path exists; the record is left to Install-DFTool' {
            Start-TestShell vm
            (Get-DFToolStatus vm).State | Should -Be 'Active'
            $Env:VM_DIR | Should -Not -BeNullOrEmpty
            "$script:Warned" | Should -Match 'DotForge: 1 tool is loaded but needs action: vm \(vm has no default; Install-DFTool vm can install rt from vm\)\.'
            $null = New-Item -ItemType Directory $script:Default
            Start-TestShell vm
            "$script:Warned" | Should -Not -Match 'needs action'
            (Get-TestEntry)['state'] | Should -Be 'needs-action'
            $null = Install-Test @{ Name = 'vm' }
            (Get-TestEntry)['state'] | Should -Be 'ready'
        }
        It 'tests no paths for a tool recorded as ready' {
            $null = New-Item -ItemType Directory $script:Default
            $null = Install-Test @{ Name = 'vm' }
            Mock Get-DFFailedToolCheck {}
            Start-TestShell vm
            Should -Invoke Get-DFFailedToolCheck -Times 0 -Exactly
        }
    }

    Context 'where a check looks' {
        BeforeEach { $script:Vm = (Import-DFToolDb -ToolsPath $script:Tools)['vm'] }
        It 'under the place your own variable names' {
            $mine = Join-Path $TestDrive 'mine'; $null = New-Item -ItemType Directory -Force "$mine/default"
            $Env:VM_DIR = $mine
            Get-DFFailedToolCheck -Tool $script:Vm | Should -BeNullOrEmpty
        }
        It 'does not count a link whose target is gone' -Skip:(-not $IsWindows) {
            $target = Join-Path $TestDrive 'v1'; $null = New-Item -ItemType Directory $target, (Split-Path $script:Default)
            $null = New-Item -ItemType Junction -Path $script:Default -Target $target
            Get-DFFailedToolCheck -Tool $script:Vm | Should -BeNullOrEmpty
            Remove-Item $target
            (Get-DFFailedToolCheck -Tool $script:Vm).Message | Should -Be 'vm has no default'
        }
    }
}

Describe 'verify (schema)' {
    BeforeAll { function Get-Errs([hashtable]$Field) { (Test-DFToolSchema -Tool ([pscustomobject](@{ name = 't'; executable = 't.exe' } + $Field))).Errors } }
    It 'accepts a check with and without finish' {
        Get-Errs @{ verify = @([pscustomobject]@{ path = '${XDG_DATA_HOME}/t'; message = 'm' }, [pscustomobject]@{ path = 'C:\t'; message = 'm'; finish = [pscustomobject]@{ tool = 'a'; source = 'b' } }) } | Should -BeNullOrEmpty
    }
    It 'rejects a non-list, a missing field and a half finish' {
        foreach ($bad in 'x', @([pscustomobject]@{ path = 'C:\t' }), @([pscustomobject]@{ path = 'C:\t'; message = 'm'; finish = [pscustomobject]@{ tool = 'a' } })) {
            Get-Errs @{ verify = $bad } | Should -Match 'verify must be a list'
        }
    }
    It 'rejects a relative path' { Get-Errs @{ verify = @([pscustomobject]@{ path = 'a/b'; message = 'm' }) } | Should -Match 'verify path must start with' }
    It 'every shipped finish names a tool with a package in that source' {
        $db = Import-DFToolDb
        $checks = @($db.Values | ForEach-Object { $_.verify } | Where-Object finish)
        $checks.Count | Should -BeGreaterThan 0
        foreach ($check in $checks) { Get-DFPackageRef $db[$check.finish.tool].packages.($check.finish.source) | Should -Not -BeNullOrEmpty }
    }
}
