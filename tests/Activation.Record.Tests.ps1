BeforeAll {
    . "$PSScriptRoot/TestSupport.ps1"
    foreach ($f in Get-DFTestModuleFile) { . $f }

    # A user tool record (installed: a module tool named Pester) whose variable moves its config from ~/.<name>.
    function Write-LoadRecord([string]$Name, [string]$Var, [hashtable]$More = @{}) {
        $record = [ordered]@{ name = $Name; executable = 'Pester'; type = 'module'
            xdg = @{ method = 'env'; vars = @{ $Var = "`${XDG_CONFIG_HOME}/$Name" }; native = @{ $Var = @("`${HOME}/.$Name") } }
            aliases = @{ "${Name}x" = @{ command = 'Get-Date' } } }
        foreach ($key in $More.Keys) { $record[$key] = $More[$key] }
        $record | ConvertTo-Json -Depth 6 | Set-Content (Join-Path $script:UserTools "$Name.json")
    }
    function New-OldConfig([string]$Name) { $null = New-Item -ItemType File -Force (Join-Path $script:FakeHome ".$Name" 'cfg') }
    # Every file and folder below the test drive's homes, except DotForge's own caches, with its time.
    function Get-HomeListing {
        Get-ChildItem $script:Root -Recurse -Force | Where-Object FullName -NotMatch '\\cache(\\|$)' |
            ForEach-Object { "$($_.FullName)|$($_.PSIsContainer ? '' : $_.LastWriteTimeUtc.Ticks)" } | Sort-Object
    }
    function Set-LoadEntry([string]$Name, [hashtable]$Field) {
        $values = $Field
        Update-DFMachineRecord { param([hashtable]$Tools) $entry = Get-DFMachineRecordEntry -Tools $Tools -Name $Name; foreach ($key in $values.Keys) { $entry[$key] = $values[$key] } }
    }
}

# A load applies what the machine record says is set up, and nothing else
# (docs/superpowers/specs/2026-12-24-tool-setup-design.md, "What a load does").
Describe 'A load and the machine record' {
    BeforeEach {
        $script:Root = Join-Path $TestDrive ([guid]::NewGuid())
        Set-DFTestXdg -Root $script:Root
        Reset-DFTestSession
        $script:FakeHome = Join-Path $script:Root 'home'
        Mock Get-DFNativeRoot { if ($Name -eq 'HOME') { $script:FakeHome } }
        $script:UserTools = Join-Path $Env:XDG_CONFIG_HOME 'dotforge' 'tools'
        $null = New-Item -ItemType Directory -Force $script:UserTools
        foreach ($v in 'LOAD_A', 'LOAD_B') { [Environment]::SetEnvironmentVariable($v, $null, 'Process') }
        Write-LoadRecord loada LOAD_A
        Write-LoadRecord loadb LOAD_B @{ requires = @('loada') }
        @{ name = 'plain'; executable = 'Pester'; type = 'module'; aliases = @{ plainx = @{ command = 'Get-Date' } } } |
            ConvertTo-Json -Depth 4 | Set-Content (Join-Path $script:UserTools 'plain.json')
    }
    AfterEach {
        foreach ($v in 'LOAD_A', 'LOAD_B') { [Environment]::SetEnvironmentVariable($v, $null, 'Process') }
        foreach ($a in 'loadax', 'loadbx', 'plainx') { Remove-DFTestGlobal -Alias $a }
        Set-DFTestConfig $null
        Restore-DFTestXdg
    }

    It 'leaves nothing of a tool that isn''t set up in the shell, and names the command' {
        $warnings = @(Start-DFSession -Config @{ Tools = @('loada', 'plain') } 3>&1)
        (Get-DFToolStatus loada).State | Should -Be 'NotSetUp'
        (Get-DFToolStatus loada).Detail | Should -Match 'not set up on this PC yet\. Initialize-DFTool loada sets it up'
        $Env:LOAD_A | Should -BeNullOrEmpty
        Get-Alias loadax -Scope Global -ErrorAction Ignore | Should -BeNullOrEmpty
        "$warnings" | Should -Be ("DotForge: 1 tool your config asks for is installed but not set up: loada.", '  Preview: Initialize-DFTool loada -WhatIf', '  Set up:  Initialize-DFTool loada' -join [Environment]::NewLine)
    }
    It 'names one command for several, and the one that may download for a tool whose setup has to' {
        $said = "$(Start-DFSession -Config @{ Tools = @('loada', 'loadb') } 3>&1)"
        $said | Should -Match '(?m)^DotForge: 2 tools your config asks for are installed but not set up: loada, loadb\.\r?$'
        $said | Should -Match '(?m)^  Preview: Initialize-DFTool -Requested -WhatIf\r?$'
        $said | Should -Match '(?m)^  Set up:  Initialize-DFTool -Requested\r?$'
        $record = Get-Content (Join-Path $script:UserTools 'loada.json') -Raw | ConvertFrom-Json -AsHashtable
        $record['setup'] = @{ downloads = @{ what = 'its data'; unless = '${LOAD_A}/data' } }
        $record | ConvertTo-Json -Depth 8 | Set-Content (Join-Path $script:UserTools 'loada.json')
        Reset-DFTestSession
        "$(Start-DFSession -Config @{ Tools = @('loada') } 3>&1)" | Should -Match '(?m)^  Set up:  Install-DFTool loada\r?$'
        (Get-DFToolStatus loada).Detail | Should -Match 'Install-DFTool loada sets it up'
        # With others: each gets a command that works for it.
        Write-LoadRecord loadc LOAD_C; Reset-DFTestSession
        $lines = "$(Start-DFSession -Config @{ Tools = @('loada', 'loadc') } 3>&1)" -split '\r?\n'
        $lines[1..3] | Should -Be '  Preview: Initialize-DFTool loadc -WhatIf', '  Set up:  Initialize-DFTool loadc', '  Needs a download: Install-DFTool loada'
        # A setup that you turned off downloads nothing.
        Reset-DFTestSession
        "$(Start-DFSession -Config @{ Tools = @('loada'); SkipSetup = @('loada') } 3>&1)" | Should -Match '(?m)^  Set up:  Initialize-DFTool loada\r?$'
        (Get-DFToolStatus loada).Detail | Should -Match 'Initialize-DFTool loada sets it up'
    }
    It 'loads a tool with nothing to set up, without an entry' {
        Start-DFSession -Config @{ Tools = @('plain') } 3>$null
        (Get-DFToolStatus plain).State | Should -Be 'Active'
        Test-Path (Get-DFMachineRecordPath) | Should -BeFalse
    }
    It 'names every tool that isn''t set up in one line, once' {
        Write-LoadRecord loadc LOAD_C
        $warnings = @(Start-DFSession -Config @{ Tools = @('loada', 'loadc') } 3>&1 | ForEach-Object { "$_" } | Where-Object { $_ -match '-Requested' })
        $warnings.Count | Should -Be 1
        $warnings[0] | Should -Match 'loada, loadc'
        @(Register-DFTool -Name plain 3>&1 | Where-Object { "$_" -match 'loadc' }) | Should -BeNullOrEmpty
    }
    It 'writes nothing but caches' {
        Set-DFTestToolReady loada, loadb
        foreach ($kind in 'CONFIG', 'DATA', 'STATE', 'CACHE', 'BIN') { New-DFDirectory ([Environment]::GetEnvironmentVariable("XDG_${kind}_HOME")) }
        $before = Get-HomeListing
        Start-DFSession -Config @{ Tools = @('loada', 'loadb', 'plain') } 3>$null
        (Get-DFToolStatus loadb).State | Should -Be 'Active'
        Get-HomeListing | Should -Be $before
    }
    It 'looks for no existing data' {
        Set-DFTestToolReady loada
        New-OldConfig loada
        Mock Find-DFToolConflict { throw 'looked' }
        Mock Test-DFPathHasContent { throw 'looked' }
        Start-DFSession -Config @{ Tools = @('loada') } 3>$null
        (Get-DFToolStatus loada).State | Should -Be 'Active'
    }
    It 'doesn''t load a tool that requires one that isn''t set up, and names that one' {
        Set-DFTestToolReady loadb; $Env:LOAD_B = $null   # the setup step sets it too
        Set-LoadEntry loada @{ state = 'not-set-up'; problem = @{ reason = 'broke' } }
        Start-DFSession -Config @{ Tools = @('loadb') } 3>$null
        (Get-DFToolStatus loadb).State | Should -Be 'Blocked'
        (Get-DFToolStatus loadb).Detail | Should -Match "requires loada, which isn't set up"
        $Env:LOAD_B | Should -BeNullOrEmpty
    }
    It 'gives a role to a member that is set up' {
        Write-LoadRecord loada LOAD_A @{ roles = @{ navigation = @{ priority = 90 } } }
        Write-LoadRecord loadb LOAD_B @{ roles = @{ navigation = @{ priority = 10 } } }
        Set-DFTestToolReady loadb
        Start-DFSession -Config @{ Tools = @('loada', 'loadb') } 3>$null
        (Get-DFToolStatus loadb).Roles | Should -Contain 'navigation'
    }
    It 'leaves alone a tool that isn''t set up and only reaches PATH during the load' {
        $script:Calls = 0
        Mock Test-DFToolAvailable { $script:Calls++; $script:Calls -gt 1 }
        Start-DFSession -Config @{ Tools = @('loada') } 3>$null
        (Get-DFToolStatus loada).State | Should -Be 'NotSetUp'
        $Env:LOAD_A | Should -BeNullOrEmpty
    }

    It 'never looks for missing pieces' {
        Mock Get-DFMissingPiece { throw 'a load checked' }
        Mock Get-DFProgramStamp { throw 'a load checked' }
        Set-DFTestToolReady plain
        Start-DFSession -Config @{ Tools = @('plain', 'loada') } 3>$null
        Should -Invoke Get-DFMissingPiece -Times 0 -Exactly
        Should -Invoke Get-DFProgramStamp -Times 0 -Exactly
    }

    Context 'folders' {
        It 'sets a variable to the folder the tool was set up with, after XDG_CONFIG_HOME changed' {
            Set-DFTestToolReady loada
            $was = $Env:LOAD_A; [Environment]::SetEnvironmentVariable('LOAD_A', $null, 'Process'); $global:DFEnvState = $null
            $tools = Import-DFToolDb -Name loada
            $Env:XDG_CONFIG_HOME = Join-Path $script:Root 'moved'
            Set-DFToolXdgConfig -Tool $tools.loada
            $Env:LOAD_A | Should -Be $was
        }
        It 'keeps a value you set yourself' {
            Set-DFTestToolReady loada
            [Environment]::SetEnvironmentVariable('LOAD_A', 'C:\mine', 'Process'); $global:DFEnvState = $null
            Start-DFSession -Config @{ Tools = @('loada') } 3>$null
            $Env:LOAD_A | Should -Be 'C:\mine'
            (Get-DFToolStatus loada).Detail | Should -Match 'kept as set outside'
        }
        It 'leaves the variable of a linked tool unset, and the status says where its data is' {
            New-OldConfig loada
            $tool = (Import-DFToolDb -Name loada).loada
            (Invoke-DFToolSetupPlan -Tool $tool -Plan (Get-DFToolSetupPlan -Tool $tool -Choice Follow)).State | Should -Be 'ready'
            Start-DFSession -Config @{ Tools = @('loada') } 3>$null
            $Env:LOAD_A | Should -BeNullOrEmpty
            (Get-DFToolStatus loada).State | Should -Be 'Active'
            (Get-DFToolStatus loada).Detail | Should -Match 'linked .+ to your existing'
        }
        It 'keeps a link whose target is gone, and the status names the command' {
            New-OldConfig loada
            $tool = (Import-DFToolDb -Name loada).loada
            $null = Invoke-DFToolSetupPlan -Tool $tool -Plan (Get-DFToolSetupPlan -Tool $tool -Choice Follow)
            Remove-Item (Join-Path $script:FakeHome '.loada') -Recurse
            Start-DFSession -Config @{ Tools = @('loada') } 3>$null
            Get-DFToolLinkTarget -Path (Join-Path $Env:XDG_CONFIG_HOME 'loada') | Should -Not -BeNullOrEmpty
            (Get-DFToolStatus loada).Detail | Should -Match 'is gone.+Install-DFTool loada -Redo'
            $first = (Get-DFToolStatus loada).Detail
            (Get-DFToolStatus loada).Detail | Should -Be $first -Because 'asking twice adds nothing'
        }
    }

    Context 'the config and the record' {
        It 'leaves a tool that Tools doesn''t name alone, whoever asked for it before: <_>' -ForEach 'config', 'manual', 'dependency' {
            Set-DFTestToolReady loada
            Set-LoadEntry loada @{ requestedBy = $_ }; $Env:LOAD_A = $null; Remove-DFTestGlobal -Alias loadax; Reset-DFTestSession
            $said = Start-DFSession -Config @{ Tools = @('plain') } 3>&1 | Out-String
            (Get-DFToolStatus loada).State | Should -Be 'Inactive'
            $Env:LOAD_A | Should -BeNullOrEmpty
            Get-Alias loadax -Scope Global -ErrorAction Ignore | Should -BeNullOrEmpty
            $said | Should -Not -Match 'loada'
        }
        It 'doesn''t load it with ExcludeTools' {
            Set-DFTestToolReady loada
            Set-LoadEntry loada @{ requestedBy = 'config' }; $Env:LOAD_A = $null
            Start-DFSession -Config @{ Tools = @('plain', '+managed'); ExcludeTools = @('loada') } 3>$null
            $Env:LOAD_A | Should -BeNullOrEmpty
            (Get-DFToolStatus loada).State | Should -Be 'Excluded'
        }
        It 'doesn''t call it missing once it is uninstalled' {
            Set-DFTestToolReady loada
            Set-LoadEntry loada @{ requestedBy = 'config' }
            Mock Test-DFToolAvailable { $false } -ParameterFilter { $true }
            Start-DFSession -Config @{ Tools = @('plain', '+managed') } 3>$null
            @(Get-DFToolStatus -Missing).Name | Should -Not -Contain 'loada'
        }
    }

    Context 'a tool whose installation in use was uninstalled, while another one is here' {
        BeforeEach {
            Set-DFTestToolReady loada; Set-DFTestToolReady loadb
            Update-DFMachineRecord -SetupVersion (Get-DFSetupVersion) { param([hashtable]$Tools) }
            Set-LoadEntry loada @{ state = 'needs-adoption'; uninstalledAt = '2027-01-01T12:00:00.0000000Z'; requestedBy = 'manual' }
            foreach ($v in 'LOAD_A', 'LOAD_B') { $null = [Environment]::SetEnvironmentVariable($v, $null, 'Process') }
            foreach ($a in 'loadax', 'loadbx') { Remove-DFTestGlobal -Alias $a }
            Reset-DFTestSession
        }
        It 'leaves it out, and says so in one line, once' {
            $said = @(Start-DFSession -Config @{ Tools = @('loada', 'plain') } 3>&1)
            "$said" | Should -Be "DotForge: loada isn't loaded, because the installation it used was uninstalled. To adopt the one that's here: Initialize-DFTool loada"
            (Get-DFToolStatus loada).State | Should -Be 'NeedsAdoption'
            (Get-DFToolStatus loada).Detail | Should -BeLike 'the installation it used was uninstalled on 2027-01-01. DotForge kept its settings, and leaves it out until you adopt the one that''s here: Initialize-DFTool loada*'
            $Env:LOAD_A | Should -BeNullOrEmpty
            Get-Alias loadax -Scope Global -ErrorAction Ignore | Should -BeNullOrEmpty
            "$(Register-DFTool -Name plain 3>&1)" | Should -Not -Match 'loada'
        }
        It 'does so with +managed and +manual too, and for a tool with nothing to set up' {
            Set-LoadEntry plain @{ state = 'needs-adoption'; requestedBy = 'manual' }
            foreach ($group in '+managed', '+manual') {
                Reset-DFTestSession
                "$(Start-DFSession -Config @{ Tools = @($group) } 3>&1)" | Should -Match "2 tools aren't loaded, because the installations they used were uninstalled\. To adopt the ones that are here: Initialize-DFTool loada, plain"
                (Get-DFToolStatus plain).State | Should -Be 'NeedsAdoption'
            }
        }
        It 'holds back a tool that requires it, and says why' {
            $said = "$(Start-DFSession -Config @{ Tools = @('loadb') } 3>&1)"
            (Get-DFToolStatus loadb).State | Should -Be 'Blocked'
            $said | Should -Match 'loadb \(requires loada, which waits until you adopt another installation of it\)'
        }
        It 'is missing once the other one is gone as well' {
            Mock Test-DFToolAvailable { $false } -ParameterFilter { $true }
            "$(Start-DFSession -Config @{ Tools = @('loada') } 3>&1)" | Should -Match "isn't installed: loada\. Run Install-DFTool loada"
            (Get-DFToolStatus loada).State | Should -Be 'Missing'
        }
        It 'Register-DFTool doesn''t load it either' {
            $said = @(Register-DFTool -Name loada 3>&1 | ForEach-Object { "$_" } | Where-Object { $_ -match 'loada' })
            $said | Should -HaveCount 1
            $said[0] | Should -Match "^DotForge: loada wasn't loaded: the installation it used was uninstalled on 2027-01-01\."
        }
    }

    Context 'a tool you released' {
        BeforeEach {
            Set-DFTestToolReady loada; Set-DFTestToolReady loadb
            Update-DFMachineRecord -SetupVersion (Get-DFSetupVersion) {
                param([hashtable]$Tools)
                foreach ($name in 'loada', 'plain') { Set-DFEntryReleased -Entry (Get-DFMachineRecordEntry -Tools $Tools -Name $name) }
            }
            foreach ($v in 'LOAD_A', 'LOAD_B') { $null = [Environment]::SetEnvironmentVariable($v, $null, 'Process') }
            foreach ($a in 'loadax', 'loadbx') { Remove-DFTestGlobal -Alias $a }
            Reset-DFTestSession
        }
        It 'isn''t loaded, with or without something to set up, and one line names all of them, once' {
            $said = @(Start-DFSession -Config @{ Tools = @('plain', 'loada') } 3>&1)
            "$said" | Should -Be "DotForge: you released loada and plain, and your config still asks for them. They aren't loaded: Get-DFToolStatus -Released says what you can do."
            foreach ($name in 'loada', 'plain') { (Get-DFToolStatus $name).State | Should -Be 'Released' }
            $Env:LOAD_A | Should -BeNullOrEmpty
            Get-Alias loadax -Scope Global -ErrorAction Ignore | Should -BeNullOrEmpty
            "$(Register-DFTool -Name loada 3>&1)" | Should -Not -Match 'still asks'
        }
        It 'is named alone, and not at all when your config doesn''t ask for it' {
            "$(Start-DFSession -Config @{ Tools = @('plain') } 3>&1)" | Should -Match "you released plain, and your config still asks for it\. It isn't loaded: "
            Reset-DFTestSession
            "$(Start-DFSession -Config @{ Tools = @('plain'); ExcludeTools = @('plain') } 3>&1)" | Should -Not -Match 'released'
        }
        It 'is in neither +managed nor +manual: <_>' -ForEach '+managed', '+manual' {
            # An install by name that failed leaves its mark.
            Set-LoadEntry plain @{ requestedBy = 'manual' }
            "$(Start-DFSession -Config @{ Tools = @($_, 'loadb') } 3>&1)" | Should -Not -Match 'plain'
            (Get-DFToolStatus plain).State | Should -Be 'Inactive'
        }
        It 'stays released while its state is another one: <_>' -ForEach 'not-set-up', 'skipped' {
            Set-LoadEntry loada @{ state = $_; problem = @{ step = ''; reason = 'it was interrupted' } }
            "$(Start-DFSession -Config @{ Tools = @('loada') } 3>&1)" | Should -Match 'you released loada'
            $Env:LOAD_A | Should -BeNullOrEmpty
        }
        It 'isn''t released any more once an older DotForge has set it up' {
            Set-LoadEntry loada @{ state = 'ready' }
            "$(Start-DFSession -Config @{ Tools = @('loada') } 3>&1)" | Should -Not -Match 'released'
            (Get-DFToolStatus loada).State | Should -Be 'Active'
        }
        It 'isn''t called missing when it''s gone, so nothing offers to install it' {
            Mock Test-DFToolAvailable { $false } -ParameterFilter { $true }
            "$(Start-DFSession -Config @{ Tools = @('loada') } 3>&1)" | Should -Not -Match 'installed'
            @(Get-DFToolStatus -Missing).Count | Should -Be 0
        }
        It 'holds back a tool that requires it, and the line names both' {
            $said = "$(Start-DFSession -Config @{ Tools = @('loadb') } 3>&1)"
            $said | Should -Match 'loadb \(requires loada, which you released\. To adopt it again: Initialize-DFTool loada\)'
            $said | Should -Not -Match 'your config still asks'
        }
        It 'doesn''t fill a role, also when Defaults names it' {
            (Start-DFSession -Config @{ Tools = @('loada', 'loadb'); Defaults = @{ pager = 'loada' } } 3>$null)
            @($script:DFSessionRoleWinners.Values | Where-Object { $_.Winner -eq 'loada' }).Count | Should -Be 0
        }
        It 'Register-DFTool loads it for this shell when it needs no setup, and changes no note' {
            $before = Get-Content (Get-DFMachineRecordPath) -Raw
            "$(Register-DFTool -Name plain 3>&1)" | Should -Not -Match 'plain'
            (Get-DFToolStatus plain).State | Should -Be 'Active'
            $said = @(Register-DFTool -Name loada 3>&1 | ForEach-Object { "$_" } | Where-Object { $_ -match 'loada' })
            $said | Should -HaveCount 1
            $said[0] | Should -BeLike "DotForge: loada wasn't loaded: you released it on $([DateTime]::Now.ToString('yyyy-MM-dd')). To adopt it again: Initialize-DFTool loada."
            Get-Content (Get-DFMachineRecordPath) -Raw | Should -Be $before
        }
    }

    Context 'a record that can''t be read' {
        BeforeEach {
            $null = New-Item -ItemType Directory -Force (Split-Path (Get-DFMachineRecordPath))
            Set-Content (Get-DFMachineRecordPath) '{ bad' -NoNewline
        }
        It 'loads only tools with nothing to set up, warns once and changes nothing' {
            New-OldConfig loada
            $warnings = @(Start-DFSession -Config @{ Tools = @('loada', 'plain') } 3>&1 | ForEach-Object { "$_" } | Where-Object { $_ -match "can't be read|-Requested" })
            $warnings.Count | Should -Be 1
            (Get-DFToolStatus plain).State | Should -Be 'Active'
            (Get-DFToolStatus loada).State | Should -Be 'NotSetUp'
            Get-Content (Get-DFMachineRecordPath) -Raw | Should -Be '{ bad'
            Get-DFToolLinkTarget -Path (Join-Path $Env:XDG_CONFIG_HOME 'loada') | Should -BeNullOrEmpty
        }
    }

    Context 'Register-DFTool' {
        It 'doesn''t set a tool up, and names the command once' {
            $warnings = @(Register-DFTool -Name loada 3>&1 | ForEach-Object { "$_" } | Where-Object { $_ -match 'Initialize-DFTool' })
            (Get-DFToolStatus loada).State | Should -Be 'NotSetUp'
            $warnings | Should -HaveCount 1
            $warnings[0] | Should -Match 'Initialize-DFTool loada'
            Test-Path (Get-DFMachineRecordPath) | Should -BeFalse
        }
    }

    Context 'new setup steps' {
        It 'says so in one line when this DotForge''s setup steps differ from the record''s' {
            Set-DFTestToolReady loada
            Update-DFMachineRecord -SetupVersion 'older' { param([hashtable]$Tools) }
            "$(Start-DFSession -Config @{ Tools = @('loada') } 3>&1)" | Should -Match 'new setup steps\. Run Install-DFTool -Pending'
        }
        It 'names one command for both when a tool is missing too, and names the missing tool once per session' {
            Set-DFTestToolReady loada
            Update-DFMachineRecord -SetupVersion 'older' { param([hashtable]$Tools) }
            @{ name = 'absent'; executable = 'dftest-not-there.exe' } | ConvertTo-Json | Set-Content (Join-Path $script:UserTools 'absent.json')
            $text = "$(Start-DFSession -Config @{ Tools = @('loada', 'absent') } 3>&1)"
            $text | Should -Match "1 requested tool isn't installed: absent\. This version also has new setup steps\. Run Sync-DFTool to do both\."
            $text | Should -Not -Match 'Install-DFTool'
            "$(Register-DFTool -Name loada 3>&1)" | Should -Not -Match 'absent'
            "$(Register-DFTool -Name absent 3>&1)" | Should -Match "isn't installed: absent\. Run Install-DFTool absent to install it"
        }
        It 'says nothing when they are the same, or nothing was ever set up' {
            "$(Start-DFSession -Config @{ Tools = @('plain') } 3>&1)" | Should -Not -Match 'new setup steps'
            Set-DFTestToolReady loada
            Update-DFMachineRecord -SetupVersion (Get-DFSetupVersion) { param([hashtable]$Tools) }
            "$(Start-DFSession -Config @{ Tools = @('loada') } 3>&1)" | Should -Not -Match 'new setup steps'
        }
    }
}

Describe 'Test-DFToolNeedsSetup' {
    It 'is false for <Name>' -ForEach @(@{ Name = 'fd' }, @{ Name = 'jq' }) {
        Test-DFToolNeedsSetup -Tool (Get-DFTestToolRecord $Name) | Should -BeFalse
    }
    It 'is true for <Name>' -ForEach @(@{ Name = 'delta' }, @{ Name = 'fzf' }, @{ Name = 'fnm' }, @{ Name = 'carapace' }) {
        Test-DFToolNeedsSetup -Tool (Get-DFTestToolRecord $Name) | Should -BeTrue
    }
}
