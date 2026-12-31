#Requires -Version 7.2
BeforeAll {
    . "$PSScriptRoot/TestSupport.ps1"
    foreach ($f in Get-DFTestModuleFile) { . $f }

    function Set-TestRecord([string]$Name, [hashtable]$Field = @{}) { (@{ name = $Name; executable = "$Name.exe"; packages = @{ scoop = $Name } } + $Field) | ConvertTo-Json -Depth 8 | Set-Content (Join-Path $script:Tools "$Name.json") }
    function Set-TestConfigFile([string]$Text) { $path = Get-DFConfigFilePath; $null = New-Item -ItemType Directory -Force (Split-Path $path); Set-Content -LiteralPath $path $Text }
    function Set-TestEntry([hashtable]$Entries) { Update-DFMachineRecord { param([hashtable]$Tools) foreach ($name in $Entries.Keys) { $Tools[$name] = $Entries[$name] } } }
    function Get-TestEntry([string]$Name) { (Get-DFMachineRecordState).Tools[$Name] }
    function Sync-Test([hashtable]$With = @{}) { Sync-DFTool @With -PassThru -ToolsPath $script:Tools -ErrorAction SilentlyContinue -WarningVariable script:Warned -ErrorVariable script:Problem 3>$null 2>$null 6>$null }
    # A tool DotForge installed because the config named it.
    function New-TestEntry([string]$Source, [string]$By = 'config') { $entry = [ordered]@{ state = 'ready'; requestedBy = $By }; if ($Source) { $entry['source'] = $Source }; $entry }
}

Describe 'Sync-DFTool' {
    BeforeEach {
        Remove-Item (Join-Path $TestDrive '*') -Recurse -Force -ErrorAction Ignore
        Set-DFTestXdg; Reset-DFTestSession; Set-DFTestConfig $null
        $script:DFSessionConfigured = $false; $script:DFConfigFromFile = $false
        $script:Tools = Join-Path $TestDrive 'Tools'; $null = New-Item -ItemType Directory -Force $script:Tools
        Set-TestRecord scoop @{ installs = @{ from = 'scoop'; install = @('scoop', 'install', '{id}'); remove = @('scoop', 'uninstall', '{id}'); list = 'Get-FakeScoopInstalled' } }
        foreach ($name in 'keep', 'ours', 'theirs') { Set-TestRecord $name }
        Set-TestRecord needs @{ requires = @('ours') }
        $script:Installed = @('scoop.exe', 'keep.exe', 'ours.exe', 'theirs.exe')
        $script:Listed = @('keep', 'ours', 'theirs')
        $script:Calls = [System.Collections.Generic.List[string]]::new()
        $script:Asked = [System.Collections.Generic.List[string]]::new()
        $script:Reply = 'y'
        Mock Test-DFToolAvailable { $Executable -in $script:Installed }
        Mock Import-DFManagerOps {}
        Mock Get-DFManagerInstalled { foreach ($id in $script:Listed) { [pscustomobject]@{ Id = $id; Installed = '1' } } }
        Mock Invoke-DFManagerCommand {
            $script:Calls.Add($Argv -join ' ')
            if ($Argv[1] -eq 'install') { $script:Installed += "$($Argv[2]).exe" } else { $script:Installed = @($script:Installed | Where-Object { $_ -ne "$($Argv[2]).exe" }) }
            [pscustomobject]@{ ExitCode = 0; Output = '' }
        }
        Mock Update-DFPathFromRegistry {}
        Mock Test-DFElevated { $false }
        Mock Write-DFConflictNotice {}
        Mock Test-DFInteractiveHost { $true }
        Mock Read-DFInstallChoice { $script:Asked.Add("$Prompt [$Default]"); $script:Reply }
        Set-TestConfigFile "@{ Tools = @('keep') }"
        Set-TestEntry @{ keep = (New-TestEntry scoop) }
    }
    AfterEach {
        $script:DFSessionConfigured = $false; $script:DFConfigFromFile = $false
        Set-DFTestConfig $null; Restore-DFTestXdg
    }

    Context 'adding' {
        It 'installs and sets up what the config asks for, reading the file as it is now' {
            Start-DFSession -ToolsPath $script:Tools 3>$null 6>$null
            $script:Installed = @('scoop.exe', 'keep.exe')
            Set-TestConfigFile "@{ Tools = @('keep', 'ours') }"
            (Sync-Test).Result | Should -Be 'Installed'
            $script:Calls | Should -Be 'scoop install ours'
            "$((Get-TestEntry ours)['source']) $((Get-TestEntry ours)['requestedBy'])" | Should -Be 'scoop config'
        }
        It 'does nothing the second time' {
            $null = Sync-Test
            Sync-DFTool -ToolsPath $script:Tools 6>&1 | Out-String | Should -Match 'this PC matches your config'
            $script:Asked | Should -BeNullOrEmpty
            (Get-DFMachineRecordState).SetupVersion | Should -Be (Get-DFSetupVersion)
        }
        It 'uses the settings passed to Start-DFSession -Config when there are any' {
            Start-DFSession -Config @{ Tools = @('keep', 'ours') } -ToolsPath $script:Tools 3>$null 6>$null
            $script:Installed = @('scoop.exe', 'keep.exe')
            (Sync-Test).Tool | Should -Be 'ours'
        }
        It 'does not bring back a tool you installed by name and uninstalled yourself' {
            Set-TestEntry @{ theirs = (New-TestEntry '' manual) }
            $script:Installed = @('scoop.exe', 'keep.exe')
            Sync-Test | Should -BeNullOrEmpty
            $script:Calls | Should -BeNullOrEmpty
        }
        It 'marks a tool you installed by name as config once Tools names it' {
            Set-TestEntry @{ theirs = (New-TestEntry '' manual) }
            Set-TestConfigFile "@{ Tools = @('keep', 'theirs') }"
            $null = Sync-Test
            (Get-TestEntry theirs)['requestedBy'] | Should -Be 'config'
        }
    }

    Context 'what was deleted from the config' {
        It 'uninstalls what DotForge installed, after one question whose default is no' {
            Set-TestEntry @{ ours = (New-TestEntry scoop) }
            $row = Sync-Test
            "$($row.Tool) $($row.Result)" | Should -Be 'ours Removed'
            $script:Calls | Should -Be 'scoop uninstall ours'
            $script:Asked | Should -Be 'Uninstall 1 tool as planned above? [n]'
            Get-TestEntry ours | Should -BeNullOrEmpty
        }
        It 'only stops loading a tool DotForge did not install' {
            Set-TestEntry @{ theirs = (New-TestEntry '') }
            (Sync-Test).Result | Should -Be 'NotLoaded'
            $script:Calls | Should -BeNullOrEmpty
            Get-TestEntry theirs | Should -BeNullOrEmpty
            $script:Asked.Clear()
            Sync-Test | Should -BeNullOrEmpty
            $script:Asked | Should -BeNullOrEmpty -Because 'it is not offered twice'
        }
        It 'never uninstalls a copy it cannot confirm: <Case>' -ForEach @(
            @{ Case = 'the source no longer lists it'; Listed = @('keep'); Source = 'scoop' }
            @{ Case = 'it now comes from another source'; Listed = @('keep', 'ours'); Source = 'winget' }
        ) {
            $script:Listed = $Listed
            Set-TestEntry @{ ours = (New-TestEntry $Source) }
            (Sync-Test).Result | Should -Be 'NotLoaded'
            $script:Calls | Should -BeNullOrEmpty
        }
        It 'never uninstalls a copy whose source cannot list what it has' {
            Mock Find-DFToolSource { [pscustomobject]@{ Tool = 'ours'; Source = 'scoop'; Manager = [pscustomobject]@{ name = 'scoop' }; Installed = $null } }
            Set-TestEntry @{ ours = (New-TestEntry scoop) }
            (Sync-Test).Result | Should -Be 'NotLoaded'
            $script:Calls | Should -BeNullOrEmpty
        }
        It 'never offers a tool you installed by name, one needed by another, or one ExcludeTools names' {
            Set-TestEntry @{ ours = (New-TestEntry scoop manual); theirs = (New-TestEntry scoop dependency) }
            Set-TestConfigFile "@{ Tools = @('keep'); ExcludeTools = @('keep') }"
            Sync-Test | Should -BeNullOrEmpty
            $script:Asked | Should -BeNullOrEmpty
            $script:Calls | Should -BeNullOrEmpty
        }
        It 'never uninstalls the program it runs in' {
            Mock Get-DFSessionProgram { 'C:\shell\ours.exe' }
            Set-TestEntry @{ ours = (New-TestEntry scoop) }
            Set-TestConfigFile "@{ Tools = @('keep') }"
            Sync-DFTool -WhatIf -ToolsPath $script:Tools 6>&1 | Out-String | Should -Match 'ours\s+stop loading\s+it stays installed: DotForge runs in it'
            $null = Sync-Test
            $script:Calls | Should -BeNullOrEmpty
        }
        It 'keeps a tool that one you keep needs' {
            $script:Installed += 'needs.exe'
            Set-TestEntry @{ ours = (New-TestEntry scoop); needs = (New-TestEntry scoop) }
            Set-TestConfigFile "@{ Tools = @('keep', 'needs') }"
            Sync-DFTool -WhatIf -ToolsPath $script:Tools 6>&1 | Out-String | Should -Match 'ours\s+keep\s+needs needs it'
            Sync-Test | Should -BeNullOrEmpty
            $script:Calls | Should -BeNullOrEmpty
        }
        It 'keeps a tool installed when one that stays installed needs it' {
            $script:Installed += 'needs.exe'
            Set-TestEntry @{ ours = (New-TestEntry scoop); needs = (New-TestEntry '') }
            @((Sync-Test).Result | Select-Object -Unique) | Should -Be 'NotLoaded'
            $script:Calls | Should -BeNullOrEmpty
        }
        It 'keeps a package that also holds a tool you use, and removes it once when both go' {
            foreach ($name in 'client', 'server') { Set-TestRecord $name; $file = Join-Path $script:Tools "$name.json"; (Get-Content $file -Raw).Replace("`"scoop`": `"$name`"", '"scoop": "pair"') | Set-Content $file }
            $script:Installed += 'client.exe', 'server.exe'; $script:Listed += 'pair'
            Set-TestEntry @{ client = (New-TestEntry scoop); server = (New-TestEntry scoop) }
            Set-TestConfigFile "@{ Tools = @('keep', 'client') }"
            (Sync-Test).Result | Should -Be 'NotLoaded'
            $script:Calls | Should -BeNullOrEmpty
            Set-TestEntry @{ server = (New-TestEntry scoop) }
            Set-TestConfigFile "@{ Tools = @('keep') }"
            (Sync-Test).Result | Should -Be @('Removed', 'Removed')
            $script:Calls | Should -Be 'scoop uninstall pair'
        }
        It 'uninstalls both when both go' {
            $script:Installed += 'needs.exe'; $script:Listed += 'needs'
            Set-TestEntry @{ ours = (New-TestEntry scoop); needs = (New-TestEntry scoop) }
            @((Sync-Test).Result) | Should -Be 'Removed', 'Removed'
        }
        It 'never uninstalls a package manager that still has packages' {
            Set-TestEntry @{ scoop = (New-TestEntry scoop) }
            $script:Listed += 'scoop'
            (Sync-Test).Result | Should -Be 'NotLoaded'
            $script:Calls | Should -BeNullOrEmpty
        }
    }

    Context 'when it must not remove' {
        BeforeEach { Set-TestEntry @{ ours = (New-TestEntry scoop); theirs = (New-TestEntry '') } }
        AfterEach {
            $script:Calls | Should -BeNullOrEmpty
            (Get-TestEntry ours)['requestedBy'] | Should -Be 'config'
            (Get-TestEntry theirs)['requestedBy'] | Should -Be 'config'
        }
        It 'you say no' { $script:Reply = 'n'; Sync-Test | Should -BeNullOrEmpty; $script:Asked.Count | Should -Be 1 }
        It '-WhatIf' {
            $text = Sync-DFTool -WhatIf -ToolsPath $script:Tools 6>&1 | Out-String
            $text | Should -Match 'ours\s+uninstall\s+DotForge installed it from scoop'
            $text | Should -Match 'theirs\s+stop loading'
            $script:Asked | Should -BeNullOrEmpty
        }
        It 'no one to ask' { Mock Test-DFInteractiveHost { $false }; Sync-Test | Should -BeNullOrEmpty; "$script:Warned" | Should -Match 'left as they are: ours, theirs' }
        It 'no one to ask, even with -Confirm:$false' { Mock Test-DFInteractiveHost { $false }; Sync-Test @{ Confirm = $false } | Should -BeNullOrEmpty }
        It '-UseDefaults' { Sync-Test @{ UseDefaults = $true } | Should -BeNullOrEmpty }
        It 'a config file with a mistake in it' { Set-TestConfigFile "@{ Tools = @('keep' "; Sync-Test | Should -BeNullOrEmpty; "$script:Problem" | Should -Match "can't read .*Nothing was changed" }
        It 'no config file' { Remove-Item (Get-DFConfigFilePath); Sync-Test | Should -BeNullOrEmpty; "$script:Problem" | Should -Match 'no config file' }
        It 'an empty Tools list' { Set-TestConfigFile '@{ Tools = @() }'; Sync-Test | Should -BeNullOrEmpty; "$script:Warned" | Should -Match 'is empty' }
        It 'a misspelled group or tool' { Set-TestConfigFile "@{ Tools = @('keep', '+corre') }"; Sync-Test | Should -BeNullOrEmpty; "$script:Warned" | Should -Match "names \+corre, which DotForge doesn't know" }
        It 'a record that cannot be read' {
            $path = Get-DFMachineRecordPath; $good = Get-Content $path -Raw
            Set-Content $path '{ broken'
            Sync-Test | Should -BeNullOrEmpty
            Get-Content $path -Raw | Should -Match '^\{ broken'
            Set-Content $path $good -NoNewline
        }
    }
}
