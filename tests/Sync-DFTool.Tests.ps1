#Requires -Version 7.2
BeforeAll {
    . "$PSScriptRoot/TestSupport.ps1"
    foreach ($f in Get-DFTestModuleFile) { . $f }

    function Set-TestRecord([string]$Name, [hashtable]$Field = @{}) { (@{ name = $Name; executable = "$Name.exe"; packages = @{ scoop = $Name } } + $Field) | ConvertTo-Json -Depth 8 | Set-Content (Join-Path $script:Tools "$Name.json") }
    function Set-TestConfigFile([string]$Text) { $path = Get-DFConfigFilePath; $null = New-Item -ItemType Directory -Force (Split-Path $path); Set-Content -LiteralPath $path $Text }
    # DotForge notes the package with the source: here it has the tool's name, unless a test says otherwise.
    function Set-TestEntry([hashtable]$Entries) {
        foreach ($name in $Entries.Keys) { $entry = $Entries[$name]; if ($entry['source'] -and -not $entry.Contains('package')) { $entry['package'] = [ordered]@{ id = $name } } }
        Update-DFMachineRecord { param([hashtable]$Tools) foreach ($name in $Entries.Keys) { $Tools[$name] = $Entries[$name] } }
    }
    function Get-TestEntry([string]$Name) { (Get-DFMachineRecordState).Tools[$Name] }
    function Sync-Test([hashtable]$With = @{}) { Sync-DFTool @With -PassThru -ToolsPath $script:Tools -ErrorAction SilentlyContinue -WarningVariable script:Warned -ErrorVariable script:Problem 3>$null 2>$null 6>$null }
    function Prune-Test([hashtable]$With = @{}) { Sync-Test (@{ Prune = $true } + $With) }
    function Get-PruneText { Sync-DFTool -Prune -WhatIf -ToolsPath $script:Tools 3>$null 6>&1 | Out-String -Width 300 }
    # Its program, in the folder scoop has for that package: without it, nobody can say which installation a package is.
    function Add-TestProgram([string]$Name, [string]$Id = $Name) { $folder = Join-Path $script:Apps $Id; $null = [IO.Directory]::CreateDirectory($folder); [IO.File]::WriteAllText((Join-Path $folder "$Name.exe"), $Name) }
    # A tool DotForge installed because the config named it.
    function New-TestEntry([string]$Source, [string]$By = 'config') { $entry = [ordered]@{ state = 'ready'; requestedBy = $By }; if ($Source) { $entry['source'] = $Source }; $entry }
}

Describe 'Sync-DFTool' {
    BeforeEach {
        Remove-Item (Join-Path $TestDrive '*') -Recurse -Force -ErrorAction Ignore
        Set-DFTestXdg; Reset-DFTestSession; Set-DFTestConfig $null
        $script:DFSessionConfigured = $false; $script:DFConfigFromFile = $false
        $script:Tools = Join-Path $TestDrive 'Tools'; $null = New-Item -ItemType Directory -Force $script:Tools
        $script:Apps = Join-Path $TestDrive 'apps'
        Set-TestRecord scoop @{ installs = @{ from = 'scoop'; install = @('scoop', 'install', '{id}'); remove = @('scoop', 'uninstall', '{id}'); list = 'Get-FakeScoopInstalled'; putsIn = @("$($script:Apps.Replace('\', '/'))/{id}") } }
        foreach ($name in 'keep', 'ours', 'theirs', 'needs') { Add-TestProgram $name }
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
            if ($Argv[1] -eq 'install') { $script:Installed += "$($Argv[2]).exe"; $script:Listed += $Argv[2] } else { $script:Installed = @($script:Installed | Where-Object { $_ -ne "$($Argv[2]).exe" }); $script:Listed = @($script:Listed | Where-Object { $_ -ne $Argv[2] }); $folder = Join-Path $script:Apps $Argv[2]; if (Test-Path $folder) { [IO.Directory]::Delete($folder, $true) } }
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
            $script:Installed = @('scoop.exe', 'keep.exe'); $script:Listed = @('keep')
            Set-TestConfigFile "@{ Tools = @('keep', 'ours') }"
            (Sync-Test).Result | Should -Be 'Installed'
            $script:Calls | Should -Be 'scoop install ours'
            "$((Get-TestEntry ours)['source']) $((Get-TestEntry ours)['package']['id']) $((Get-TestEntry ours)['requestedBy'])" | Should -Be 'scoop ours config'
        }
        It 'does nothing the second time' {
            $null = Sync-Test
            Sync-DFTool -ToolsPath $script:Tools 6>&1 | Out-String | Should -Match 'this PC has what your config asks for'
            $script:Asked | Should -BeNullOrEmpty
            (Get-DFMachineRecordState).SetupVersion | Should -Be (Get-DFSetupVersion)
        }
        It 'leaves a tool alone that waits for you to adopt another installation, and says why' {
            Set-TestEntry @{ ours = [ordered]@{ state = 'needs-adoption'; requestedBy = 'config' } }
            Set-TestConfigFile "@{ Tools = @('keep', 'ours') }"
            $text = Sync-DFTool -ToolsPath $script:Tools 6>&1 | Out-String -Width 300
            $text | Should -Match 'Left alone, because the installation it used was uninstalled: ours\. To adopt the one that is here: Initialize-DFTool ours'
            (Get-TestEntry ours)['state'] | Should -Be 'needs-adoption'
            $script:Calls | Should -BeNullOrEmpty
            Install-DFTool -Pending -ToolsPath $script:Tools 6>&1 | Out-String -Width 300 | Should -Match 'Left alone, because the installation it used was uninstalled: ours'
            (Get-TestEntry ours)['state'] | Should -Be 'needs-adoption'
        }
        It 'installs it when the other one is gone as well, and then it''s used again' {
            Set-TestEntry @{ ours = [ordered]@{ state = 'needs-adoption'; requestedBy = 'config'; uninstalledAt = '2027-01-01T12:00:00Z' } }
            Set-TestConfigFile "@{ Tools = @('keep', 'ours') }"; $script:Installed = @('scoop.exe', 'keep.exe'); $script:Listed = @('keep')
            (Sync-Test).Result | Should -Be 'Installed'
            "$((Get-TestEntry ours)['state']) $((Get-TestEntry ours)['source'])$((Get-TestEntry ours)['uninstalledAt'])" | Should -Be 'ready scoop'
        }
        It 'Install-DFTool by name adopts it' {
            Set-TestEntry @{ ours = [ordered]@{ state = 'needs-adoption'; requestedBy = 'config' } }
            (Install-DFTool ours -PassThru -Confirm:$false -ToolsPath $script:Tools 6>$null 3>$null).Result | Should -Be 'SetUp'
            (Get-TestEntry ours)['state'] | Should -Be 'ready'
            $script:Calls | Should -BeNullOrEmpty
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
        It 'never offers a tool you installed by name, not even after it was in Tools for a while: <Entry>' -ForEach @(@{ Entry = "'theirs'" }, @{ Entry = "'+pair'" }) {
            Mock Get-DFGroupDb { [ordered]@{ pair = [pscustomobject]@{ Description = ''; Tools = [string[]]@('theirs') } } }
            Set-TestEntry @{ theirs = (New-TestEntry scoop manual) }
            Set-TestConfigFile "@{ Tools = @('keep', $Entry) }"
            $null = Sync-Test
            (Get-TestEntry theirs)['requestedBy'] | Should -Be 'manual'
            Set-TestConfigFile "@{ Tools = @('keep') }"
            Sync-Test @{ Prune = $true } | Should -BeNullOrEmpty
            $script:Calls | Should -BeNullOrEmpty
        }
        It 'never installs or marks what only +manual or +managed picks' {
            Set-TestEntry @{ ours = (New-TestEntry scoop manual); theirs = (New-TestEntry scoop dependency) }
            Set-TestConfigFile "@{ Tools = @('keep', '+manual', '+managed') }"
            $script:Installed = @('scoop.exe', 'keep.exe')
            Sync-Test | Should -BeNullOrEmpty
            $script:Calls | Should -BeNullOrEmpty
            "$((Get-TestEntry ours)['requestedBy']) $((Get-TestEntry theirs)['requestedBy'])" | Should -Be 'manual dependency'
        }
        It 'never installs what a tool outside Tools requires: <_>' -ForEach '@{ Tools = @() }', "@{ Tools = @('+manual') }", "@{ Tools = @('keep', '+managed') }" {
            $script:Installed = @('scoop.exe', 'keep.exe', 'needs.exe')
            Set-TestEntry @{ needs = (New-TestEntry scoop manual); ours = (New-TestEntry scoop dependency) }
            Set-TestConfigFile $_
            $null = Sync-Test @{ Confirm = $false }
            $script:Calls | Should -BeNullOrEmpty
        }
        It 'installs what a tool in Tools requires' {
            $script:Installed = @('scoop.exe', 'keep.exe', 'needs.exe')
            Set-TestEntry @{ needs = (New-TestEntry scoop); ours = (New-TestEntry scoop dependency) }
            Set-TestConfigFile "@{ Tools = @('needs') }"
            $null = Sync-Test @{ Confirm = $false }
            $script:Calls | Should -Be 'scoop install ours'
        }
        It 'adds the other tools when one name is unknown, and says which' {
            Set-TestConfigFile "@{ Tools = @('keep', 'ours', 'theris') }"
            $script:Installed = @('scoop.exe', 'keep.exe')
            (Sync-Test).Tool | Should -Be 'ours'
            "$script:Warned" | Should -Match "unknown tool 'theris'"
        }
    }

    Context 'what you took out of the config' {
        It 'only names it, as often as you run it, and -Prune still offers it then' {
            Set-TestEntry @{ ours = (New-TestEntry scoop); theirs = (New-TestEntry '') }
            foreach ($time in 1, 2) {
                $text = Sync-DFTool -ToolsPath $script:Tools 6>&1 | Out-String -Width 300
                $text | Should -Match 'No longer in Tools, still installed: ours\. Sync-DFTool -Prune says whether it can be uninstalled, and asks first\.'
            }
            $script:Asked | Should -BeNullOrEmpty
            (Get-TestEntry ours)['requestedBy'] | Should -Be 'config'
            (Prune-Test).Result | Should -Be 'Removed'
        }
        It 'doesn''t name one that another tool still loads' {
            $script:Installed += 'needs.exe'
            Set-TestEntry @{ ours = (New-TestEntry scoop) }
            Set-TestConfigFile "@{ Tools = @('keep', 'needs') }"
            Sync-DFTool -ToolsPath $script:Tools 3>$null 6>&1 | Out-String | Should -Not -Match 'No longer in Tools'
        }
        It '-Prune uninstalls what DotForge installed, after one question whose default is no' {
            Set-TestEntry @{ ours = (New-TestEntry scoop) }
            $row = Prune-Test
            "$($row.Tool) $($row.Result)" | Should -Be 'ours Removed'
            $script:Calls | Should -Be 'scoop uninstall ours'
            $script:Asked | Should -Be 'Uninstall 1 tool as planned above? [n]'
            Get-TestEntry ours | Should -BeNullOrEmpty
        }
        It '-Prune leaves a tool DotForge did not install, and its entry' {
            Set-TestEntry @{ theirs = (New-TestEntry '') }
            Get-PruneText | Should -Match "theirs\s+keep\s+DotForge didn't install it"
            Prune-Test | Should -BeNullOrEmpty
            $script:Asked | Should -BeNullOrEmpty
            (Get-TestEntry theirs)['requestedBy'] | Should -Be 'config'
        }
        It '-Prune leaves out one that isn''t installed any more' {
            $script:Installed = @('scoop.exe', 'keep.exe')
            Set-TestEntry @{ ours = (New-TestEntry scoop) }
            Get-PruneText | Should -Not -Match 'ours'
        }
        It 'never uninstalls a copy it cannot confirm: <Case>' -ForEach @(
            @{ Case = 'the source no longer lists it'; Listed = @('keep'); Source = 'scoop' }
            @{ Case = 'it now comes from another source'; Listed = @('keep', 'ours'); Source = 'winget' }
        ) {
            $script:Listed = $Listed
            Set-TestEntry @{ ours = (New-TestEntry $Source) }
            Prune-Test | Should -BeNullOrEmpty
            $script:Calls | Should -BeNullOrEmpty
        }
        It 'never uninstalls one without a noted package, says how you can, and doesn''t complete the note' {
            $entry = New-TestEntry scoop; $entry['package'] = $null
            Set-TestEntry @{ ours = $entry }
            Get-PruneText | Should -Match "ours\s+keep\s+DotForge installed it from scoop, but didn't note which package\. To uninstall it: Remove-DFTool ours"
            Prune-Test | Should -BeNullOrEmpty
            $script:Calls | Should -BeNullOrEmpty
            (Get-TestEntry ours)['package'] | Should -BeNullOrEmpty
        }
        It 'never uninstalls another package than the one it noted, though today''s record names that one' {
            $entry = New-TestEntry scoop; $entry['package'] = [ordered]@{ id = 'ours-old' }
            Set-TestEntry @{ ours = $entry }
            Get-PruneText | Should -Match "ours\s+keep\s+DotForge installed it from scoop \(ours-old\), but can't confirm that this is that copy"
            Prune-Test | Should -BeNullOrEmpty
            $script:Calls | Should -BeNullOrEmpty
        }
        It 'uninstalls the package it noted, when today''s record names another one: <Case>' -ForEach @(
            @{ Case = 'only the noted one is there'; Also = @() }, @{ Case = 'both are there'; Also = @('ours') }
        ) {
            $script:Listed = @('keep') + $Also + 'ours-old'; Add-TestProgram ours 'ours-old'
            Mock Invoke-DFManagerCommand { $script:Calls.Add($Argv -join ' '); [pscustomobject]@{ ExitCode = 0; Output = '' } }
            $entry = New-TestEntry scoop; $entry['package'] = [ordered]@{ id = 'ours-old' }
            Set-TestEntry @{ ours = $entry }
            (Prune-Test).Result | Should -Be 'Removed'
            $script:Calls | Should -Be 'scoop uninstall ours-old'
        }
        It 'recognizes a package from a feed, listed as <_>' -ForEach 'ours', 'extras/ours' {
            $file = Join-Path $script:Tools 'scoop.json'; $scoop = Get-Content $file -Raw | ConvertFrom-Json
            $scoop.installs | Add-Member feeds ([pscustomobject]@{ list = @('scoop', 'bucket', 'list'); add = @('scoop', 'bucket', 'add', '{name}', '{url}'); id = '{feed}/{id}' })
            $scoop | ConvertTo-Json -Depth 8 | Set-Content $file
            $script:Listed = @('keep', $_)
            $entry = New-TestEntry scoop; $entry['package'] = [ordered]@{ id = 'ours'; feed = 'extras' }
            Set-TestEntry @{ ours = $entry }
            (Prune-Test).Result | Should -Be 'Removed'
        }
        It 'never uninstalls a copy whose source cannot list what it has' {
            Mock Find-DFToolSource { [pscustomobject]@{ Tool = 'ours'; Source = 'scoop'; Manager = [pscustomobject]@{ name = 'scoop' }; Block = [pscustomobject]@{ from = 'scoop'; remove = @('scoop', 'uninstall', '{id}'); list = $null }; Id = 'ours'; Installed = $null } }
            Set-TestEntry @{ ours = (New-TestEntry scoop) }
            Prune-Test | Should -BeNullOrEmpty
            $script:Calls | Should -BeNullOrEmpty
        }
        It 'never offers a tool you installed by name, one needed by another, or one ExcludeTools names' {
            Set-TestEntry @{ ours = (New-TestEntry scoop manual); theirs = (New-TestEntry scoop dependency) }
            Set-TestConfigFile "@{ Tools = @('keep'); ExcludeTools = @('keep') }"
            Prune-Test | Should -BeNullOrEmpty
            $script:Asked | Should -BeNullOrEmpty
            $script:Calls | Should -BeNullOrEmpty
        }
        It 'never uninstalls the program it runs in' {
            Mock Get-DFSessionProgram { 'C:\shell\ours.exe' }
            Set-TestEntry @{ ours = (New-TestEntry scoop) }
            Get-PruneText | Should -Match 'ours\s+keep\s+DotForge runs in it'
            $null = Prune-Test
            $script:Calls | Should -BeNullOrEmpty
        }
        It 'keeps a tool that one you keep needs' {
            $script:Installed += 'needs.exe'
            Set-TestEntry @{ ours = (New-TestEntry scoop); needs = (New-TestEntry scoop) }
            Set-TestConfigFile "@{ Tools = @('keep', 'needs') }"
            Get-PruneText | Should -Match 'ours\s+keep\s+needs needs it'
            Prune-Test | Should -BeNullOrEmpty
            $script:Calls | Should -BeNullOrEmpty
        }
        It 'keeps a package manager that a program on this PC is only found with: <Case>' -ForEach @(
            @{ Case = 'one that loads'; By = 'config'; Tools = "'keep', 'theirs'" }
            @{ Case = 'one that doesn''t'; By = 'manual'; Tools = "'keep'" }
            @{ Case = 'one that is here for another tool'; By = 'dependency'; Tools = "'keep'" }
            @{ Case = 'one you took out too, and that stays'; By = 'config'; Tools = "'keep'" }
        ) {
            $entry = New-TestEntry '' $By; $entry['needs'] = @('ours')
            Set-TestEntry @{ ours = (New-TestEntry scoop); theirs = $entry }
            Set-TestConfigFile "@{ Tools = @($Tools) }"
            Get-PruneText | Should -Match 'ours\s+keep\s+theirs needs it'
            Prune-Test | Should -BeNullOrEmpty
            $script:Calls | Should -BeNullOrEmpty
        }
        It 'keeps a tool installed when one that stays installed needs it' {
            $script:Installed += 'needs.exe'
            Set-TestEntry @{ ours = (New-TestEntry scoop); needs = (New-TestEntry '') }
            Prune-Test | Should -BeNullOrEmpty
            $script:Calls | Should -BeNullOrEmpty
        }
        It 'keeps a package that also holds a tool you use, and removes it once when both go' {
            foreach ($name in 'client', 'server') { Set-TestRecord $name; $file = Join-Path $script:Tools "$name.json"; (Get-Content $file -Raw).Replace("`"scoop`": `"$name`"", '"scoop": "pair"') | Set-Content $file }
            $script:Installed += 'client.exe', 'server.exe'; $script:Listed += 'pair'; Add-TestProgram client pair; Add-TestProgram server pair
            $pair = { $entry = New-TestEntry scoop; $entry['package'] = [ordered]@{ id = 'pair' }; $entry }
            Set-TestEntry @{ client = (& $pair); server = (& $pair) }
            Set-TestConfigFile "@{ Tools = @('keep', 'client') }"
            Prune-Test | Should -BeNullOrEmpty
            $script:Calls | Should -BeNullOrEmpty
            Set-TestConfigFile "@{ Tools = @('keep') }"
            (Prune-Test).Result | Should -Be @('Removed', 'Removed')
            $script:Calls | Should -Be 'scoop uninstall pair'
        }
        It 'keeps one when it isn''t certain which installation the package is, and says how you can' {
            [IO.Directory]::Delete((Join-Path $script:Apps 'ours'), $true); $script:Installed = @('scoop.exe', 'keep.exe', 'ours.exe')
            Set-TestEntry @{ ours = (New-TestEntry scoop) }
            Get-PruneText | Should -Match "ours\s+keep\s+No ours was found on this PC\. Uninstalling removes what scoop still has of it\. To uninstall it anyway: Remove-DFTool ours"
            Prune-Test | Should -BeNullOrEmpty
            $script:Calls | Should -BeNullOrEmpty
        }
        It 'stops when the package isn''t the one you said yes to any more, and the others go' {
            Set-TestEntry @{ ours = (New-TestEntry scoop); theirs = (New-TestEntry scoop) }
            Mock Get-DFManagerInstalled { foreach ($id in $script:Listed) { [pscustomobject]@{ Id = $id; Installed = $(if ($id -eq 'ours' -and $script:Asked.Count) { '2' } else { '1' }) } } }
            $rows = Prune-Test
            @($rows | ForEach-Object { "$($_.Tool) $($_.Result)" }) | Should -Be 'ours Refused', 'theirs Removed'
            $rows[0].Detail | Should -Be "when you agreed it was scoop's ours 1, and now it's 2"
            $script:Calls | Should -Be 'scoop uninstall theirs'
            (Get-TestEntry ours)['requestedBy'] | Should -Be 'config'
        }
        It 'uninstalls both when both go' {
            $script:Installed += 'needs.exe'; $script:Listed += 'needs'
            Set-TestEntry @{ ours = (New-TestEntry scoop); needs = (New-TestEntry scoop) }
            @((Prune-Test).Result) | Should -Be 'Removed', 'Removed'
        }
        It 'never uninstalls a package manager that still has packages' {
            Set-TestEntry @{ scoop = (New-TestEntry scoop) }
            $script:Listed += 'scoop'
            Prune-Test | Should -BeNullOrEmpty
            $script:Calls | Should -BeNullOrEmpty
        }
    }

    Context 'when -Prune must not uninstall' {
        BeforeEach { Set-TestEntry @{ ours = (New-TestEntry scoop); theirs = (New-TestEntry '') } }
        AfterEach {
            $script:Calls | Should -BeNullOrEmpty
            (Get-TestEntry ours)['requestedBy'] | Should -Be 'config'
            (Get-TestEntry theirs)['requestedBy'] | Should -Be 'config'
        }
        It 'you say no' { $script:Reply = 'n'; Prune-Test | Should -BeNullOrEmpty; $script:Asked.Count | Should -Be 1 }
        It '-WhatIf shows what it would offer' {
            $text = Get-PruneText
            $text | Should -Match 'ours\s+uninstall scoop''s ours 1, which DotForge installed: \S.*ours\.exe'
            $text | Should -Match 'theirs\s+keep'
            $script:Asked | Should -BeNullOrEmpty
        }
        It 'no one to ask' { Mock Test-DFInteractiveHost { $false }; Prune-Test | Should -BeNullOrEmpty; "$script:Warned" | Should -Match 'no tool was uninstalled, because that needs your answer\. No longer in Tools: ours, theirs\. To see which can be uninstalled, run Sync-DFTool -Prune' }
        It 'without a question, and it says so: <Case>' -ForEach @(@{ Case = '-Confirm:$false'; With = @{ Confirm = $false } }, @{ Case = '-UseDefaults'; With = @{ UseDefaults = $true } }) {
            Prune-Test $With | Should -BeNullOrEmpty
            $script:Asked | Should -BeNullOrEmpty
            "$script:Warned" | Should -Match 'no tool was uninstalled, because that needs your answer'
        }
        It 'a config file with a mistake in it' { Set-TestConfigFile "@{ Tools = @('keep' "; Prune-Test | Should -BeNullOrEmpty; "$script:Problem" | Should -Match '(?s)nothing was changed.*line 1' }
        It 'no config file' { Remove-Item (Get-DFConfigFilePath); Prune-Test | Should -BeNullOrEmpty; "$script:Problem" | Should -Match 'no config file' }
        It 'settings that don''t say what this PC should have: <_>' -ForEach '@{ Tools = @() }', "@{ Tools = @('+manual') }", "@{ Theme = 'nord' }" {
            Set-TestConfigFile $_
            Prune-Test | Should -BeNullOrEmpty
            $script:Asked | Should -BeNullOrEmpty
            "$script:Warned" | Should -Match 'no tool is offered for uninstall: Tools in your config names no tool'
        }
        It '+managed, which still asks for everything' { Set-TestConfigFile "@{ Tools = @('keep', '+managed') }"; Prune-Test | Should -BeNullOrEmpty; $script:Asked | Should -BeNullOrEmpty }
        It '+manual in ExcludeTools, and says what is wrong with it' { Set-TestConfigFile "@{ Tools = @('keep'); ExcludeTools = @('+manual') }"; Prune-Test | Should -BeNullOrEmpty; "$script:Warned" | Should -Match '\+manual only works in Tools' }
        It 'a mistake a load works around: <_>' -ForEach "@{ Tools = @('keep', '+corre') }", "@{ Tools = @('keep', 'ourz') }", "@{ Tools = @('keep'); Themee = 'nord' }", "@{ Tools = @('keep'); Defaults = @{ pagger = 'less' } }" {
            Set-TestConfigFile $_
            Prune-Test | Should -BeNullOrEmpty
            $script:Asked | Should -BeNullOrEmpty
            "$script:Warned" | Should -Match 'no tool is offered for uninstall: .+ Correct that in your config first'
            Sync-DFTool -ToolsPath $script:Tools 3>$null 6>&1 | Out-String | Should -Not -Match 'No longer in Tools'
        }
        It 'a record that cannot be read' {
            $path = Get-DFMachineRecordPath; $good = Get-Content $path -Raw
            Set-Content $path '{ broken'
            Prune-Test | Should -BeNullOrEmpty
            Get-Content $path -Raw | Should -Match '^\{ broken'
            Set-Content $path $good -NoNewline
        }
    }
}
