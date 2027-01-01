#Requires -Version 7.2
BeforeAll {
    . "$PSScriptRoot/TestSupport.ps1"
    foreach ($f in Get-DFTestModuleFile) { . $f }

    function New-TestFile([string]$Path, [string]$Text = 'data') { $null = New-Item -ItemType File -Force $Path; Set-Content -LiteralPath $Path $Text }
    function Set-TestRecord([string]$Name, [hashtable]$Field = @{}) { (@{ name = $Name; executable = "$Name.exe"; packages = @{ scoop = $Name } } + $Field) | ConvertTo-Json -Depth 8 | Set-Content (Join-Path $script:Tools "$Name.json") }
    function Get-TestEntry([string]$Name = 'runa') { (Get-DFMachineRecordState).Tools[$Name] }
    function Get-TestInstalled { foreach ($file in $script:Installed) { [pscustomobject]@{ Id = [IO.Path]::GetFileNameWithoutExtension($file); Installed = '1.0'; Available = $null } } }
    function Install-Test([hashtable]$With = @{}) { Install-DFTool @With -PassThru -ToolsPath $script:Tools -WarningVariable script:Warned 3>$null 6>$null }
    # What a new shell knows: the config and the machine record, nothing from this session.
    function Start-TestShell([string[]]$Tools = @(), [hashtable]$With = @{}) {
        Reset-DFTestSession
        [Environment]::SetEnvironmentVariable('RUN_A', $null, 'Process')
        Start-DFSession -Config (@{ Tools = $Tools } + $With) -ToolsPath $script:Tools -WarningVariable script:Warned 3>$null 6>$null
    }
}

Describe 'Install-DFTool sets tools up' {
    BeforeEach {
        Get-ChildItem $TestDrive -Recurse -Force | Where-Object LinkTarget | ForEach-Object { Remove-DFToolLink $_.FullName }
        Remove-Item (Join-Path $TestDrive '*') -Recurse -Force -ErrorAction Ignore
        Set-DFTestXdg; Reset-DFTestSession; Set-DFTestConfig $null
        [Environment]::SetEnvironmentVariable('RUN_A', $null, 'Process')
        $script:Tools = Join-Path $TestDrive 'Tools'; $null = New-Item -ItemType Directory -Force $script:Tools
        $script:Old = ConvertTo-DFPath (Join-Path $script:DFTestNativeRoot 'HOME' '.runa')
        $script:Xdg = ConvertTo-DFPath (Join-Path $Env:XDG_CONFIG_HOME 'runa')
        Set-TestRecord scoop @{ installs = @{ from = 'scoop'; install = @('scoop', 'install', '{id}') } }
        Set-TestRecord runa @{
            xdg = @{ method = 'env'; vars = @{ RUN_A = '${XDG_CONFIG_HOME}/runa' }; native = @{ RUN_A = @('${HOME}/.runa') }; dirs = @('${XDG_CONFIG_HOME}/runa') }
            setup = @{ seed = @{ '${XDG_CONFIG_HOME}/runa/a.conf' = 'seed.conf' } }
        }
        Set-TestRecord plain
        Set-TestRecord needs @{ requires = @('runa') }
        New-TestFile (Join-Path $script:Tools 'seed.conf') 'seeded'
        $script:Installed = @('scoop.exe', 'runa.exe')
        $script:Calls = [System.Collections.Generic.List[string]]::new()
        Mock Test-DFToolAvailable { $Executable -in $script:Installed }
        Mock Invoke-DFManagerCommand { $script:Calls.Add($Argv -join ' '); $script:Installed += "$($Argv[2]).exe"; [pscustomobject]@{ ExitCode = 0; Output = '' } }
        Mock Update-DFPathFromRegistry {}
        Mock Test-DFElevated { $false }
        Mock Write-DFConflictNotice {}
        Mock Test-DFInteractiveHost { $false }
        Mock Read-DFInstallChoice { $Default }
    }
    AfterEach {
        [Environment]::SetEnvironmentVariable('RUN_A', $null, 'Process')
        Set-DFToolLinkState -Name runa
        Set-DFTestConfig $null; Restore-DFTestXdg
    }

    Context 'every starting point' {
        It 'a new PC: the first tool you install marks the setup steps as current, and a later one leaves an older mark' {
            $null = Install-Test @{ Name = 'runa' }
            (Get-DFMachineRecordState).SetupVersion | Should -Be (Get-DFSetupVersion)
            Update-DFMachineRecord -SetupVersion 'older' { param([hashtable]$Tools) }
            $null = Install-Test @{ Name = 'plain' }
            (Get-DFMachineRecordState).SetupVersion | Should -Be 'older'
        }
        It 'fresh: installed and set up' {
            $script:Installed = @('scoop.exe')
            (Install-Test @{ Name = 'runa' }).Result | Should -Be 'Installed'
            Get-Content "$script:Xdg/a.conf" | Should -Be 'seeded'
            "$((Get-TestEntry)['state']) $((Get-TestEntry)['choice'])" | Should -Be 'ready Fresh'
            $Env:RUN_A | Should -Be $script:Xdg
        }
        It 'installed, with nothing else: only set up' {
            (Install-Test @{ Name = 'runa' }).Result | Should -Be 'SetUp'
            $script:Calls | Should -BeNullOrEmpty
            (Get-DFToolStatus runa).State | Should -Be 'Active'
        }
        It 'its own data: left alone until you choose, then followed' {
            New-TestFile "$script:Old/cfg"
            $row = Install-Test @{ Name = 'runa' }
            $row.Result | Should -Be 'Undecided'
            $row.Detail | Should -Match 'already has data in .*\.runa\. Decide with Install-DFTool runa -Existing Follow, or Skip$'
            Get-TestEntry | Should -BeNullOrEmpty
            (Install-Test @{ Name = 'runa'; Existing = 'Follow' }).Result | Should -Be 'SetUp'
            Get-DFToolLinkTarget $script:Xdg | Should -Be $script:Old
            "$((Get-TestEntry)['choice']) $((Get-TestEntry)['chosenBy'])" | Should -Be 'Follow asked'
        }
        It 'your variable, naming a place with data: followed there' {
            $mine = ConvertTo-DFPath (Join-Path $TestDrive 'mine'); New-TestFile "$mine/cfg"
            $Env:RUN_A = $mine
            (Install-Test @{ Name = 'runa'; UseDefaults = $true }).Result | Should -Be 'SetUp'
            $Env:RUN_A | Should -Be $mine
            (Get-TestEntry)['choice'] | Should -Be 'Follow'
        }
        It 'data in both places: -UseDefaults never picks one, your config can' {
            New-TestFile "$script:Old/cfg" 'old'; New-TestFile "$script:Xdg/cfg" 'xdg'
            (Install-Test @{ Name = 'runa'; UseDefaults = $true }).Result | Should -Be 'Undecided'
            Get-Content "$script:Old/cfg", "$script:Xdg/cfg" | Should -Be 'old', 'xdg'
            Set-DFTestConfig @{ ExistingData = @{ runa = 'KeepXdg' } }
            (Install-Test @{ Name = 'runa' }).Result | Should -Be 'SetUp'
            Get-Content "$script:Xdg/cfg" | Should -Be 'xdg'
            (Get-TestEntry)['chosenBy'] | Should -Be 'config'
        }
        It 'leftovers of an uninstalled tool: asked about before it is installed again' {
            $script:Installed = @('scoop.exe')
            New-TestFile "$script:Old/cfg"
            (Install-Test @{ Name = 'runa' }).Result | Should -Be 'Undecided'
            $script:Calls | Should -BeNullOrEmpty
            (Install-Test @{ Name = 'runa'; Existing = 'Follow' }).Result | Should -Be 'Installed'
            $script:Calls | Should -Be 'scoop install runa'
            Get-DFToolLinkTarget $script:Xdg | Should -Be $script:Old
        }
        It "another PC's record: set aside, and the tool set up for this one" {
            $null = Install-Test @{ Name = 'runa' }
            $path = Get-DFMachineRecordPath
            $other = Get-Content $path -Raw | ConvertFrom-Json; $other.machine = 'other'; $other | ConvertTo-Json -Depth 12 | Set-Content $path
            Remove-Item $script:Xdg -Recurse
            Reset-DFTestSession
            (Install-Test @{ Name = 'runa' }).Result | Should -Be 'SetUp'
            Get-Content "$script:Xdg/a.conf" | Should -Be 'seeded'
        }
        It 'set up already: says so and changes nothing' {
            $null = Install-Test @{ Name = 'runa' }
            $before = Get-Content (Get-DFMachineRecordPath) -Raw
            (Install-Test @{ Name = 'runa' }).Result | Should -Be 'Ready'
            Get-Content (Get-DFMachineRecordPath) -Raw | Should -Be $before
        }
        It 'a damaged record: nothing is installed or set up' {
            New-TestFile (Get-DFMachineRecordPath) '{ broken'
            $null = Install-DFTool plain -ToolsPath $script:Tools -ErrorVariable failed -ErrorAction SilentlyContinue 3>$null
            "$failed" | Should -Match "can't be read"
            $script:Calls | Should -BeNullOrEmpty
        }
    }

    Context 'one plan, one confirmation' {
        BeforeEach { Mock Test-DFInteractiveHost { $true } }
        It 'asks once for installs and setups together, and n changes nothing' {
            Mock Read-DFInstallChoice { 'n' }
            $null = Install-Test @{ Name = 'runa', 'plain' }
            Should -Invoke Read-DFInstallChoice -Times 1 -Exactly -ParameterFilter { $Prompt -eq 'Install 1 tool and set up 1 more, as planned above?' }
            $script:Calls | Should -BeNullOrEmpty
            Test-Path (Get-DFMachineRecordPath) | Should -BeFalse
        }
        It 'does not install a tool you leave for later, nor one that needs it' {
            $script:Installed = @('scoop.exe')
            New-TestFile "$script:Old/cfg"
            $rows = Install-Test @{ Name = 'runa', 'needs', 'plain' }
            $script:Calls | Should -Be 'scoop install plain'
            ($rows | Where-Object Tool -eq runa).Result | Should -Be 'Undecided'
            ($rows | Where-Object Tool -eq needs).Detail | Should -Be 'waits on runa'
            Should -Invoke Read-DFInstallChoice -Times 1 -Exactly -ParameterFilter { $Options -contains 'Follow' }
        }
        It '-WhatIf lists the changes, asks nothing and makes none' {
            New-TestFile "$script:Old/cfg"
            $text = Install-DFTool runa, plain -WhatIf -ToolsPath $script:Tools *>&1 | Out-String
            $text | Should -Match 'scoop: plain'
            $text | Should -Match 'Undecided: runa'
            Install-DFTool runa -Existing Follow -WhatIf -ToolsPath $script:Tools *>&1 | Out-String | Should -Match 'link .*runa -> '
            Should -Invoke Read-DFInstallChoice -Times 0
            Test-Path $script:Xdg | Should -BeFalse
            Test-Path (Get-DFMachineRecordPath) | Should -BeFalse
        }
    }

    Context 'Skip' {
        BeforeEach { New-TestFile "$script:Old/cfg" }
        It 'keeps the tool out of new shells, silently, until you name it again' {
            (Install-Test @{ Name = 'runa'; Existing = 'Skip' }).Result | Should -Be 'Skipped'
            Start-TestShell runa
            (Get-DFToolStatus runa).State | Should -Be 'Skipped'
            "$script:Warned" | Should -Not -Match 'runa'
            $Env:RUN_A | Should -BeNullOrEmpty
            Test-Path $script:Xdg | Should -BeFalse
            Install-Test @{ Pending = $true } | Should -BeNullOrEmpty
            (Install-Test @{ Name = 'runa'; Existing = 'Follow' }).Result | Should -Be 'SetUp'
            Start-TestShell runa
            (Get-DFToolStatus runa).State | Should -Be 'Active'
        }
        It 'from your config is firm, says how to override it, and ends when your config changes' {
            Set-DFTestConfig @{ Tools = @('runa'); ExistingData = @{ runa = 'Skip' } }
            (Install-Test @{ Name = 'runa' }).Detail | Should -Match '-Existing overrides'
            Install-Test @{ Pending = $true } | Should -BeNullOrEmpty
            Set-DFTestConfig @{ Tools = @('runa'); ExistingData = @{ runa = 'Follow' } }
            (Install-Test @{ Pending = $true }).Result | Should -Be 'SetUp'
        }
        It 'Register-DFTool says why it does not load it' {
            $null = Install-Test @{ Name = 'runa'; Existing = 'Skip' }
            Register-DFTool runa -ToolsPath $script:Tools -WarningVariable w 3>$null
            "$w" | Should -Match "runa wasn't loaded: left alone"
        }
    }

    Context 'a step that fails' {
        BeforeEach { Set-Content (Join-Path $script:Tools 'runa.setup.ps1') "throw 'no network'" }
        It 'keeps the tool, and what requires it, out of new shells; -Pending tries again' {
            $script:Installed += 'needs.exe'
            (Install-Test @{ Name = 'runa' }).Result | Should -Be 'NotSetUp'
            Start-TestShell 'runa', 'needs'
            (Get-DFToolStatus runa).State | Should -Be 'NotSetUp'
            (Get-DFToolStatus needs).State | Should -Be 'Blocked'
            "$script:Warned" | Should -Match "1 tool your config asks for is installed but not set up: runa \(couldn't run .*: no network\)\.\r?\n  Preview: Initialize-DFTool runa -WhatIf"
            $Env:RUN_A | Should -BeNullOrEmpty
            Set-Content (Join-Path $script:Tools 'runa.setup.ps1') "Complete-DFToolSetup -Name 'runa'"
            $rows = Install-Test @{ Pending = $true }
            ($rows | Where-Object Tool -eq runa).Result | Should -Be 'SetUp'
            (Get-DFToolStatus runa).State | Should -Be 'Active'
            Start-TestShell 'runa', 'needs'
            (Get-DFToolStatus needs).State | Should -Be 'Active'
        }
        It 'is Missing, not NotSetUp, once uninstalled, so -Missing brings it back' {
            $null = Install-Test @{ Name = 'runa' }
            $script:Installed = @('scoop.exe')
            Start-TestShell runa
            (Get-DFToolStatus runa).State | Should -Be 'Missing'
        }
    }

    Context '-Redo' {
        BeforeEach { $null = Install-Test @{ Name = 'runa' } }
        It 'brings back a default config file you deleted, which a plain run leaves gone' {
            Remove-Item "$script:Xdg/a.conf"
            (Install-Test @{ Name = 'runa' }).Result | Should -Be 'Ready'
            Test-Path "$script:Xdg/a.conf" | Should -BeFalse
            (Install-Test @{ Name = 'runa'; Redo = $true }).Result | Should -Be 'SetUp'
            Get-Content "$script:Xdg/a.conf" | Should -Be 'seeded'
            @((Get-TestEntry)['artifacts'] | Where-Object { $_['type'] -eq 'seed' }).Count | Should -Be 1
        }
        It 'never overwrites a file that is there, and has nothing to do then' {
            Set-Content "$script:Xdg/a.conf" 'mine'
            (Install-Test @{ Name = 'runa'; Redo = $true }).Result | Should -Be 'Ready'
            Get-Content "$script:Xdg/a.conf" | Should -Be 'mine'
        }
        It 'runs the setup script again' {
            $script:Marker = Join-Path $TestDrive 'ran.txt'
            Set-Content (Join-Path $script:Tools 'runa.setup.ps1') "Add-Content '$script:Marker' 'x'; Complete-DFToolSetup -Name runa"
            $null = Install-Test @{ Name = 'runa'; Redo = $true }
            $null = Install-Test @{ Name = 'runa' }
            @(Get-Content $script:Marker).Count | Should -Be 1
            $null = Install-Test @{ Name = 'runa'; Redo = $true }
            @(Get-Content $script:Marker).Count | Should -Be 2
            (Get-TestEntry)['setupAt'] | Should -Not -BeNullOrEmpty
        }
        It 'a script that fails the second time leaves the tool ready, as it was' {
            Set-Content (Join-Path $script:Tools 'runa.setup.ps1') "throw 'no luck'"
            Remove-Item "$script:Xdg/a.conf"
            $before = Get-TestEntry | ConvertTo-Json -Depth 9
            (Install-Test @{ Name = 'runa'; Redo = $true }).Result | Should -Be 'NotSetUp'
            Get-TestEntry | ConvertTo-Json -Depth 9 | Should -Be $before
            Test-Path "$script:Xdg/a.conf" | Should -BeFalse
        }
        It 'makes a link that is gone again' {
            Update-DFMachineRecord { param([hashtable]$Tools) $Tools.Remove('runa') }
            Remove-Item $script:Xdg -Recurse
            New-TestFile "$script:Old/cfg"
            $null = Install-Test @{ Name = 'runa'; Existing = 'Follow' }
            Remove-DFToolLink $script:Xdg
            (Install-Test @{ Name = 'runa'; Redo = $true }).Result | Should -Be 'SetUp'
            Get-DFToolLinkTarget $script:Xdg | Should -Be $script:Old
            Get-Content "$script:Old/cfg" | Should -Be 'data'
        }
        It '-WhatIf shows it and changes nothing' {
            Remove-Item "$script:Xdg/a.conf"
            Install-DFTool runa -Redo -WhatIf -ToolsPath $script:Tools 6>&1 | Out-String | Should -Match 'a\.conf'
            Test-Path "$script:Xdg/a.conf" | Should -BeFalse
        }
    }

    Context 'what it records for later loads' {
        It 'the source, only when DotForge installed the tool, and the folders' {
            $script:Installed = @('scoop.exe', 'plain.exe')
            $null = Install-Test @{ Name = 'runa', 'plain' }
            (Get-TestEntry)['source'] | Should -Be 'scoop'
            (Get-TestEntry)['locations']['RUN_A']['path'] | Should -Be $script:Xdg
            (Get-TestEntry plain)['source'] | Should -BeNullOrEmpty
            (Get-TestEntry plain)['state'] | Should -Be 'ready'
        }
        It '-Pending adds every tool that is set up already, changes nothing else, and -WhatIf only says so' {
            # As 0.7.0 left it: runa set up, with no state; plain without an entry.
            $script:Installed += 'plain.exe'
            New-TestFile "$script:Xdg/a.conf" 'mine'
            Update-DFMachineRecord { param([hashtable]$Tools) $Tools['runa'] = [ordered]@{ choice = 'Fresh'; chosenBy = 'default'; setupAt = 'x'; artifacts = @(@{ type = 'seed'; path = "$script:Xdg\a.conf" }) } }
            Set-DFTestConfig @{ Tools = @('runa', 'plain') }
            $text = Install-DFTool -Pending -WhatIf -ToolsPath $script:Tools 6>&1 | Out-String
            $text | Should -Match 'every installed tool is set up\. DotForge would manage 2 more: plain, runa'
            Get-TestEntry plain | Should -BeNullOrEmpty
            Install-DFTool -Pending -ToolsPath $script:Tools 6>&1 | Out-String | Should -Match 'every installed tool is set up\. DotForge now manages 2 more: plain, runa'
            foreach ($name in 'runa', 'plain') { "$((Get-TestEntry $name)['state']) $((Get-TestEntry $name)['requestedBy'])" | Should -Be 'ready config' }
            (Get-TestEntry)['locations']['RUN_A']['how'] | Should -Be 'variable'
            (Get-DFMachineRecordState).SetupVersion | Should -Be (Get-DFSetupVersion)
            Get-Content "$script:Xdg/a.conf" | Should -Be 'mine'
            $before = (Get-Item (Get-DFMachineRecordPath)).LastWriteTimeUtc
            Install-DFTool -Pending -ToolsPath $script:Tools 6>&1 | Out-String | Should -Not -Match 'more'
            (Get-Item (Get-DFMachineRecordPath)).LastWriteTimeUtc | Should -Be $before
        }
        It 'imports what an older version recorded in its own files' {
            $state = Join-Path $Env:XDG_STATE_HOME 'dotforge'
            New-TestFile (Join-Path $state 'ownership.json') '{ "runa": { "since": "2026-10-20", "how": "clean" } }'
            New-TestFile (Join-Path $state 'setup-state.json') '{ "runa": { "ranAt": "2026-10-20", "actions": [] } }'
            New-TestFile "$script:Xdg/a.conf" 'mine'
            Set-DFTestConfig @{ Tools = @('runa') }
            $null = Install-DFTool -Pending -ToolsPath $script:Tools 6>&1
            "$((Get-TestEntry)['state']) $((Get-TestEntry)['choice'])" | Should -Be 'ready Fresh'
            Get-Content "$script:Xdg/a.conf" | Should -Be 'mine'
        }
        It 'forgets the source and folders of a removed tool' {
            $script:Installed = @('scoop.exe')
            $null = Install-Test @{ Name = 'runa' }
            Clear-DFToolRequest -Name runa
            foreach ($field in 'source', 'locations', 'state') { (Get-TestEntry)[$field] | Should -BeNullOrEmpty }
        }
    }

    Context 'a program this run installed' {
        BeforeEach {
            Set-TestRecord scoop @{ installs = @{ from = 'scoop'; install = @('scoop', 'install', '{id}'); remove = @('scoop', 'uninstall', '{id}'); list = 'Get-TestInstalled' } }
            Mock Invoke-DFManagerCommand {
                $script:Calls.Add($Argv -join ' ')
                if ($Operation -eq 'remove') { $script:Installed = @($script:Installed | Where-Object { $_ -ne "$($Argv[2]).exe" }) } else { $script:Installed += "$($Argv[2]).exe" }
                [pscustomobject]@{ ExitCode = 0; Output = '' }
            }
            $script:Installed = @('scoop.exe')
            Set-Content (Join-Path $script:Tools 'runa.setup.ps1') "Protect-DFSetupPath '$TestDrive/x'; throw 'no network'"
        }
        It 'is uninstalled when its setup fails, and the report and the log say what happened' {
            $text = Install-DFTool runa -ToolsPath $script:Tools 3>$null 6>&1 | Out-String -Width 400
            $script:Calls | Should -Be 'scoop install runa', 'scoop uninstall runa'
            $text | Should -Match "runa wasn't set up\. Everything was put back as it was\."
            $text | Should -Match 'Failed at +run .*runa\.setup\.ps1'
            $text | Should -Match 'Reason +no network'
            $text | Should -Match 'Undone .*runa itself \(installed by this run\)'
            $text | Should -Match 'To fix +.*run: Install-DFTool runa'
            Test-Path $script:Xdg | Should -BeFalse
            (Get-TestEntry)['requestedBy'] | Should -BeNullOrEmpty
            (Get-DFToolStatus runa 3>$null).State | Should -Not -Be 'Active'
            Get-Content (Join-Path $Env:XDG_STATE_HOME 'dotforge/logs/*.log') -Raw | Should -Match 'no network'
        }
        It 'stays, not set up, when it cannot be uninstalled, and the report says so' {
            Mock Invoke-DFManagerCommand {
                if ($Operation -eq 'remove') { return [pscustomobject]@{ ExitCode = 5; Output = 'declined' } }
                $script:Installed += 'runa.exe'; [pscustomobject]@{ ExitCode = 0; Output = '' }
            }
            $text = Install-DFTool runa -ToolsPath $script:Tools 3>$null 6>&1 | Out-String -Width 400
            $text | Should -Match 'Kept +runa itself is still installed'
            (Get-TestEntry)['state'] | Should -Be 'not-set-up'
            (Get-TestEntry)['undo'] | Should -BeNullOrEmpty
            (Get-TestEntry)['source'] | Should -Be 'scoop'
        }
        It 'leaves no undo list behind when the install itself fails' {
            Mock Invoke-DFManagerCommand { [pscustomobject]@{ ExitCode = 1; Output = 'no such package' } }
            (Install-Test @{ Name = 'runa' }).Result | Should -Be 'Failed'
            Get-TestEntry | Should -BeNullOrEmpty
        }
        It 'is never uninstalled when the run was cut off before the install was known to work' {
            Mock Invoke-DFManagerBatch { throw 'killed' }
            { Install-Test @{ Name = 'runa' } } | Should -Throw 'killed'
            $script:Installed += 'runa.exe'   # you installed it yourself since
            $text = Install-DFTool -Pending -WhatIf:$false -ToolsPath $script:Tools 3>$null 6>&1 | Out-String
            $text | Should -Match "Kept runa itself, because it isn't certain"
            $script:Calls | Should -BeNullOrEmpty
        }
        It 'is backed out by the next call when the run was cut off, whatever that call is for' {
            Mock Invoke-DFToolSetupPlan { throw 'killed' }
            { Install-Test @{ Name = 'runa' } } | Should -Throw 'killed'
            (Get-TestEntry)['undo']['installed']['manager'] | Should -Be 'scoop'
            (Get-TestEntry)['undo']['process'] | Should -Be ''
            Install-DFTool runa -WhatIf -ToolsPath $script:Tools 3>$null 6>$null
            $script:Calls | Should -Be 'scoop install runa'
            $text = Install-DFTool -Pending -ToolsPath $script:Tools 3>$null 6>&1 | Out-String
            $text | Should -Match 'runa: an earlier setup was cut off. It is put back now.'
            $script:Calls | Should -Be 'scoop install runa', 'scoop uninstall runa'
            (Get-TestEntry)['undo'] | Should -BeNullOrEmpty
        }
    }

    It '-Pending covers Tools, what they require and tools you named, but not excluded ones, and works with -WhatIf' {
        $script:Installed += 'needs.exe', 'plain.exe'
        Set-DFTestConfig @{ Tools = @('needs', 'plain'); ExcludeTools = @('plain') }
        $text = Install-DFTool -Pending -WhatIf -ToolsPath $script:Tools *>&1 | Out-String
        $text | Should -Match 'runa +needed +by needs\s+folder'
        $text | Should -Not -Match 'plain'
        (Install-Test @{ Pending = $true }).Tool | Should -Be 'runa'
        (Get-TestEntry runa)['requestedBy'] | Should -Be 'dependency'
        Install-DFTool -Pending -ToolsPath $script:Tools 6>&1 | Out-String | Should -Match 'every installed tool is set up'
    }

    It '-Pending ends with the tools in Tools it didn''t install' {
        Set-DFTestConfig @{ Tools = @('runa', 'plain') }
        $last = { @((Install-DFTool -Pending -ToolsPath $script:Tools @args 6>&1 3>$null | Out-String).Trim() -split "`r?`n")[-1].Trim() }
        & $last -WhatIf | Should -Be 'Not installed: plain (Install-DFTool plain)'
        & $last | Should -Be 'Not installed: plain (Install-DFTool plain)'
        & $last | Should -Be 'Not installed: plain (Install-DFTool plain)'   # nothing left to set up
        Set-DFTestConfig @{ Tools = @('runa', 'plain'); ExcludeTools = @('plain') }
        & $last | Should -Not -Match 'Not installed'
        $script:Calls | Should -BeNullOrEmpty
    }

    Context 'a tool that is not in Tools' {
        It 'gets no promise that shells load it when its setup failed' {
            Set-Content (Join-Path $script:Tools 'plain.setup.ps1') "throw 'no'"
            Install-DFTool -Name plain -ToolsPath $script:Tools 3>$null 6>&1 | Out-String -Width 400 | Should -Not -Match 'new shell|New shells'
            (Get-TestEntry plain)['state'] | Should -Be 'not-set-up'
        }
        It 'loads in the next shell with +manual, until Remove-DFTool ends it' {
            $null = Install-Test @{ Name = 'plain' }
            Start-TestShell
            (Get-DFToolStatus plain 3>$null).State | Should -Be 'Inactive'
            Start-TestShell '+manual'
            "$((Get-DFToolStatus plain).State) $((Get-DFToolStatus plain).RequestedBy)" | Should -Be 'Active +manual'

            $script:Gone = $false
            Mock Find-DFToolSource {
                if ($script:Gone) { return }
                $scoop = (Import-DFToolDb -ToolsPath $script:Tools)['scoop']; $scoop.installs[0].list = 'Get-FakeList'; $scoop.installs[0].remove = @('scoop', 'uninstall', '{id}')
                [pscustomobject]@{ Tool = 'plain'; Source = 'scoop'; Manager = $scoop; Block = $scoop.installs[0]; Id = 'plain'; Installed = '1'; Detail = 'via scoop' }
            }
            Mock Get-DFManagerPackage {}
            Mock Invoke-DFManagerBatch { $script:Gone = $true; [pscustomobject]@{ Id = 'plain'; ExitCode = 0; Output = '' } }
            (Remove-DFTool plain -Confirm:$false -ToolsPath $script:Tools 3>$null 6>$null).Result | Should -Be 'Removed'
            (Get-TestEntry plain)?['requestedBy'] | Should -BeNullOrEmpty
            Start-TestShell '+manual'
            (Get-DFToolStatus plain 3>$null).State | Should -Be 'Inactive'
        }
        It 'stays out when ExcludeTools names it, without a warning about Tools' {
            $null = Install-Test @{ Name = 'plain' }
            Start-TestShell '+manual' @{ ExcludeTools = @('plain') }
            (Get-DFToolStatus plain).State | Should -Be 'Excluded'
            "$script:Warned" | Should -Not -Match 'plain'
        }
        It 'stays a tool you installed by name once it is in Tools, whatever runs then' {
            $null = Install-Test @{ Name = 'plain' }
            (Get-TestEntry plain)['requestedBy'] | Should -Be 'manual'
            Set-DFTestConfig @{ Tools = @('plain') }
            $null = Install-Test @{ Name = 'plain' }
            $null = Install-Test @{ Pending = $true }
            (Get-TestEntry plain)['requestedBy'] | Should -Be 'manual'
        }
        It 'becomes one you installed by name when it was in Tools before' {
            Set-DFTestConfig @{ Tools = @('plain') }
            $null = Install-Test @{ Name = 'plain' }
            (Get-TestEntry plain)['requestedBy'] | Should -Be 'config'
            Set-DFTestConfig @{ Tools = @() }
            $null = Install-Test @{ Name = 'plain' }
            (Get-TestEntry plain)['requestedBy'] | Should -Be 'manual'
        }
    }

    It 'sets a new tool up once, even when its manager is reloaded between stages' {
        Set-TestRecord scoop @{ installs = @{ from = 'scoop'; install = @('scoop', 'install', '{id}'); reactivate = $true } }
        Set-Content (Join-Path $script:Tools 'runa.setup.ps1') "Add-Content '$TestDrive/ran' x; Complete-DFToolSetup -Name 'runa'"
        $script:Installed = @('scoop.exe')
        Set-DFTestConfig @{ Tools = @('scoop', 'runa') }
        Start-TestShell 'scoop', 'runa'
        ($rows = Install-Test @{ Missing = $true }).Result | Should -Be 'Installed'
        @(Get-Content "$TestDrive/ran").Count | Should -Be 1
        @((Get-TestEntry)['artifacts'] | Where-Object { $_['type'] -eq 'seed' }).Count | Should -Be 1
    }
    It "installs nothing through a manager that couldn't be set up" {
        Set-Content (Join-Path $script:Tools 'scoop.setup.ps1') "throw 'no'"
        $rows = Install-Test @{ Name = 'scoop', 'plain' }
        ($rows | Where-Object Tool -eq plain).Detail | Should -Be "skipped: scoop isn't set up"
        $script:Calls | Should -BeNullOrEmpty
    }
}
