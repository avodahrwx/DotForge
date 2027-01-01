#Requires -Version 7.2
BeforeAll {
    . "$PSScriptRoot/TestSupport.ps1"
    foreach ($f in Get-DFTestModuleFile) { . $f }

    function New-TestTool([hashtable]$Field = @{}) {
        $tool = ConvertTo-DFToolRecord ((@{ name = 'runa'; executable = 'runa' } + $Field) | ConvertTo-Json -Depth 8 | ConvertFrom-Json)
        $tool.folder = $script:Folder
        $tool
    }
    function New-TestFile([string]$Path, [string]$Text = 'data') { $null = New-Item -ItemType File -Force $Path; Set-Content -LiteralPath $Path $Text }
    function Invoke-TestRun($Tool, [string]$Choice = '') { Invoke-DFToolSetupPlan -Tool $Tool -Plan (Get-DFToolSetupPlan -Tool $Tool -Choice $Choice) -ChosenBy asked }
    # Every file, folder and link outside DotForge's own state, with what it holds.
    function Get-TestTree {
        Get-ChildItem $TestDrive -Recurse -Force | Where-Object { $_.FullName -notlike "$(Join-Path $Env:XDG_STATE_HOME 'dotforge')*" } | Sort-Object FullName |
            ForEach-Object { "$($_.FullName)|$($_.LinkTarget)|$(if (-not $_.PSIsContainer) { Get-Content -LiteralPath $_.FullName -Raw })" }
    }
    function Get-TestEntry { (Get-DFMachineRecordState).Tools['runa'] }
    function Set-TestScript([string]$Body = "Complete-DFToolSetup -Name 'runa' -Actions @(@{ type = 'did' })") { Set-Content (Join-Path $script:Folder 'runa.setup.ps1') $Body }
    # A tool with everything: a location, a folder, a default config file and a script.
    function New-FullTool {
        New-TestFile (Join-Path $script:Folder 'seed.conf') 'seeded'
        Set-TestScript
        New-TestTool @{ xdg = $script:Located.xdg; setup = @{ seed = @{ '${XDG_CONFIG_HOME}/runa/a.conf' = 'seed.conf' }; changes = @('does it') } }
    }
}

Describe 'Invoke-DFToolSetupPlan' {
    BeforeEach {
        Get-ChildItem $TestDrive -Recurse -Force | Where-Object LinkTarget | ForEach-Object { Remove-DFToolLink $_.FullName }
        Remove-Item (Join-Path $TestDrive '*') -Recurse -Force -ErrorAction Ignore
        Set-DFTestXdg; Reset-DFTestSession; Set-DFTestConfig $null
        [Environment]::SetEnvironmentVariable('RUN_A', $null, 'Process')
        $script:Folder = Join-Path $TestDrive 'Tools'; $null = New-Item -ItemType Directory -Force $script:Folder
        $script:Old = ConvertTo-DFPath (Join-Path $script:DFTestNativeRoot 'HOME' '.runa')
        $script:Xdg = ConvertTo-DFPath (Join-Path $Env:XDG_CONFIG_HOME 'runa')
        $script:Located = @{ xdg = @{ method = 'env'; vars = @{ RUN_A = '${XDG_CONFIG_HOME}/runa' }
                native = @{ RUN_A = @('${HOME}/.runa') }; dirs = @('${XDG_CONFIG_HOME}/runa') } }
        Mock Write-Host {}
    }
    AfterEach {
        [Environment]::SetEnvironmentVariable('RUN_A', $null, 'Process')
        Set-DFToolLinkState -Name runa
        Set-DFTestConfig $null; Restore-DFTestXdg
    }

    It 'sets a fresh tool up completely, and then has nothing left to do' {
        $tool = New-FullTool
        $run = Invoke-TestRun $tool
        $run.Reason | Should -Be ''
        $run.State | Should -Be 'ready'
        Get-Content "$script:Xdg/a.conf" | Should -Be 'seeded'
        $entry = Get-TestEntry
        "$($entry['state']) $($entry['choice']) $($entry['chosenBy'])" | Should -Be 'ready Fresh asked'
        @($entry['artifacts'] | ForEach-Object { $_['type'] }) | Should -Be 'seed', 'setupAction'
        (Get-DFToolSetupPlan -Tool $tool).Done | Should -BeTrue
    }
    It 'gives the setup script the tool and its variables' {
        Set-TestScript "Set-Content '$TestDrive/seen' `"`$(`$DFCurrentTool.name) `$Env:RUN_A`"; Complete-DFToolSetup -Name 'runa'"
        (Invoke-TestRun (New-TestTool $script:Located)).State | Should -Be 'ready'
        Get-Content "$TestDrive/seen" | Should -Be "runa $script:Xdg"
    }

    Context 'existing data' {
        It 'Follow links to it, leaves its variable unset and writes nothing in it' {
            New-TestFile "$script:Old/cfg"
            $tool = New-FullTool
            (Invoke-TestRun $tool Follow).State | Should -Be 'ready'
            Get-DFToolLinkTarget $script:Xdg | Should -Be $script:Old
            (Get-ChildItem $script:Old).Name | Should -Be 'cfg'
            $Env:RUN_A | Should -BeNullOrEmpty
            $entry = Get-TestEntry
            $entry['choice'] | Should -Be 'Follow'
            @($entry['artifacts'] | Where-Object { $_['type'] -eq 'link' })[0]['made'] | Should -BeTrue
            (Get-DFToolSetupPlan -Tool $tool).Done | Should -BeTrue
        }
        It '<Choice> with data in both places keeps the one you chose and renames the other' -ForEach @(
            @{ Choice = 'Follow'; Kept = 'old'; Recorded = 'Follow' }, @{ Choice = 'KeepXdg'; Kept = 'xdg'; Recorded = 'Fresh' }
        ) {
            New-TestFile "$script:Old/cfg" 'old'; New-TestFile "$script:Xdg/cfg" 'xdg'
            $run = Invoke-TestRun (New-TestTool $script:Located) $Choice
            $run.State | Should -Be 'ready'
            Get-Content "$script:Xdg/cfg" | Should -Be $Kept
            @($run.Aside).Count | Should -Be 1
            Get-Content (Join-Path $run.Aside[0] 'cfg') | Should -Be @('old', 'xdg').Where({ $_ -ne $Kept })
            (Get-TestEntry)['choice'] | Should -Be $Recorded
        }
        It 'changes nothing while the question is open' {
            New-TestFile "$script:Old/cfg"
            $run = Invoke-TestRun (New-TestTool $script:Located)
            $run.State | Should -Be ''
            $run.Reason | Should -Match 'needs a choice'
            Get-TestEntry | Should -BeNullOrEmpty
        }
        It 'records Follow when your own variable names another place that is still empty' {
            $Env:RUN_A = ConvertTo-DFPath (Join-Path $TestDrive 'mine')
            (Invoke-TestRun (New-TestTool $script:Located)).State | Should -Be 'ready'
            (Get-TestEntry)['choice'] | Should -Be 'Follow'
            $Env:RUN_A | Should -Match 'mine$'
        }
        It 'is ready, with a note, when a file link has to wait for Developer Mode, and has nothing to do until that is on' {
            New-TestFile "$script:Old/cfg"
            $tool = New-TestTool @{ xdg = @{ method = 'env'; vars = @{ RUN_A = '${XDG_CONFIG_HOME}/runa/cfg' }; native = @{ RUN_A = @('${HOME}/.runa/cfg') } } }
            Mock Test-DFDeveloperMode { $false }
            $run = Invoke-TestRun $tool Follow
            $run.State | Should -Be 'ready'
            $run.Notes | Should -Match 'Developer Mode'
            $plan = Get-DFToolSetupPlan -Tool $tool
            $plan.Done | Should -BeTrue -Because 'a step that can''t be done isn''t work'
            $plan.Notes | Should -Match 'Developer Mode'
            Mock Test-DFDeveloperMode { $true }
            (Get-DFToolSetupPlan -Tool $tool).Steps[0].Action | Should -Be 'Link'
        }
    }

    Context 'one file of yours, in a folder that a variable names, without Developer Mode' {
        BeforeEach {
            $script:Cfg = ConvertTo-DFPath (Join-Path $script:Old 'cfg')
            New-TestFile $script:Cfg
            New-TestFile (Join-Path $script:Folder 'seed.conf') 'seeded'
            $script:File = @{ desktop = @('RUN_A'); setup = @{ seed = @{ '${XDG_CONFIG_HOME}/runa/other.conf' = 'seed.conf' } }
                xdg = @{ method = 'env'; vars = @{ RUN_A = '${XDG_CONFIG_HOME}/runa' }; dirs = @('${XDG_CONFIG_HOME}/runa'); native = @{ RUN_A = @(); '${XDG_CONFIG_HOME}/runa/cfg' = @('${HOME}/.runa/cfg') } } }
            Mock Test-DFDeveloperMode { $false }
        }
        It 'the variable stays unset, here, for desktop apps and in a new shell, so the program finds the file' {
            $tool = New-TestTool $script:File
            $run = Invoke-TestRun $tool Follow
            $run.State | Should -Be 'ready'
            $run.Notes | Should -Not -Match 'Developer Mode' -Because 'nothing waits for it'
            $Env:RUN_A | Should -BeNullOrEmpty
            Get-DFDesktopEnvValue -Name RUN_A | Should -BeNullOrEmpty
            (Get-TestEntry)['locations']['RUN_A']['how'] | Should -Be 'inPlace'
            (Get-TestEntry)['locations']['RUN_A']['path'] | Should -Be $script:Old
            Test-Path $script:Xdg | Should -BeFalse -Because 'nothing reads a folder that the variable doesn''t name'
            Set-DFToolXdgConfig -Tool $tool -Skip (Get-DFToolLinkedVar -Name runa)
            $Env:RUN_A | Should -BeNullOrEmpty
            Get-DFToolLocation -Name runa -Key RUN_A | Should -Be $script:Old
            (Get-DFInstallEnvironment -Manager $tool -ToolDb @{ runa = $tool }).Keys | Should -Not -Contain 'RUN_A'
        }
        It 'it stays so when Developer Mode is turned on: what the program wrote beside the file since then would be hidden' {
            $tool = New-TestTool $script:File
            $null = Invoke-TestRun $tool Follow
            Mock Test-DFDeveloperMode { $true }
            (Get-DFToolSetupPlan -Tool $tool).Done | Should -BeTrue
        }
        It 'a variable that names the file itself' {
            $script:File.xdg.vars = @{ RUN_A = '${XDG_CONFIG_HOME}/runa/cfg' }
            $null = Invoke-TestRun (New-TestTool $script:File) Follow
            $Env:RUN_A | Should -BeNullOrEmpty
            (Get-TestEntry)['locations']['RUN_A']['path'] | Should -Be $script:Cfg
        }
        It 'set aside in favor of yours: that copy isn''t a reason to keep the variable' {
            New-TestFile "$script:Xdg/cfg" 'other'
            $null = Invoke-TestRun (New-TestTool $script:File) Follow
            $Env:RUN_A | Should -BeNullOrEmpty
            (Get-ChildItem $script:Xdg).Count | Should -Be 1 -Because 'it has another name now'
        }
        It 'the folder has other files: the variable is set, and it says that the program doesn''t see yours' {
            New-TestFile "$script:Xdg/mine.conf"
            $tool = New-TestTool $script:File
            $plan = Get-DFToolSetupPlan -Tool $tool -Choice Follow
            $plan.Notes | Should -Match 'doesn''t see'
            (Invoke-TestRun $tool Follow).Notes | Should -Match 'Developer Mode'
            $Env:RUN_A | Should -Be $script:Xdg
            (Get-TestEntry)['locations']['RUN_A']['how'] | Should -Be 'variable'
            Get-DFToolStatusNote -Tool $tool -Status ([pscustomobject]@{ State = 'Active' }) | Should -Contain "doesn't see your existing ${script:Cfg}: a link to it needs Developer Mode"
            Get-DFAdoptionWork -Plan $plan | Should -Not -Match 'uses your existing'
        }
        It 'without a variable, a program that looks only in the XDG folder: it says that it doesn''t see yours' {
            $key = '${XDG_CONFIG_HOME}/runa/cfg'; $script:File.Remove('desktop'); $script:File.Remove('setup')
            $script:File.xdg = @{ method = 'default'; native = @{ $key = @('${HOME}/.runa/cfg') }; without = @{ $key = @{ looks = @($key) } } }
            $tool = New-TestTool $script:File
            Get-DFAdoptionWork -Plan (Get-DFToolSetupPlan -Tool $tool -Choice Follow) | Should -Not -Match 'uses your existing'
            (Invoke-TestRun $tool Follow).Notes | Should -Match 'Developer Mode'
            Get-DFToolStatusNote -Tool $tool -Status ([pscustomobject]@{ State = 'Active' }) | Should -Contain "doesn't see your existing ${script:Cfg}: a link to it needs Developer Mode"
        }
        It 'a setup from before is corrected by the next one' {
            $tool = New-TestTool $script:File
            $null = Invoke-TestRun $tool Follow
            Update-DFMachineRecord { param([hashtable]$Tools) $Tools['runa']['locations']['RUN_A'] = [ordered]@{ path = 'x'; how = 'variable' } }
            (Get-DFToolSetupPlan -Tool $tool).Done | Should -BeFalse
            (Invoke-TestRun $tool).State | Should -Be 'ready'
            (Get-TestEntry)['locations']['RUN_A']['how'] | Should -Be 'inPlace'
        }
        It 'a setup that fails leaves no trace of it' {
            $script:File.setup.changes = @('does it')
            Set-TestScript "throw 'no network'"
            (Invoke-TestRun (New-TestTool $script:File) Follow).State | Should -Not -Be 'ready'
            (Get-TestEntry)['locations'] | Should -BeNullOrEmpty
        }
        It 'your file is gone and it''s set up again: in the XDG folder' {
            $tool = New-TestTool $script:File
            $null = Invoke-TestRun $tool Follow
            Remove-Item $script:Old -Recurse
            $null = Invoke-DFToolSetupPlan -Tool $tool -Plan (Get-DFToolSetupPlan -Tool $tool -Redo) -ChosenBy asked
            $Env:RUN_A | Should -Be $script:Xdg
            Get-Content "$script:Xdg/other.conf" | Should -Be 'seeded'
        }
        It 'without a variable, a companion reads the place of the file, until it''s linked' {
            $script:File.xdg.Remove('vars'); $script:File.Remove('desktop')
            $tool = New-TestTool $script:File
            (Invoke-TestRun $tool Follow).State | Should -Be 'ready'
            Get-DFToolLocation -Name runa -Key '${XDG_CONFIG_HOME}/runa/cfg' | Should -Be $script:Cfg
            Mock Test-DFDeveloperMode { $true }
            (Get-DFToolSetupPlan -Tool $tool).Steps[0].Action | Should -Be 'Link'
            (Get-DFSetupLocation -Tool $tool -Entry (Get-TestEntry)).Count | Should -Be 0
        }
    }

    Context 'a step that fails' {
        It 'puts everything back, says why, and the next run starts over: <Step>' -ForEach @(
            @{ Step = 'Aside'; Says = 'rename'; Data = $true; Break = { Mock Rename-DFOldCopy { throw 'in use' } }; Repair = { Mock Rename-DFOldCopy { Rename-Item -LiteralPath $Path -NewName 'aside'; Join-Path (Split-Path $Path) 'aside' } } }
            @{ Step = 'Link'; Says = 'link'; Data = $true; Break = { Mock New-DFToolLink { throw 'in use' } }
                Repair = { Mock New-DFToolLink { $null = New-Item -ItemType Junction -Path $Path -Target $Target; [pscustomobject]@{ Made = $true; Note = $null } } } }
            @{ Step = 'Folder'; Says = 'create'; Break = { New-TestFile $script:Xdg; $script:Tool.xdg.dirs = @('${XDG_CONFIG_HOME}/runa/sub') }; Repair = { Remove-Item $script:Xdg } }
            @{ Step = 'Seed'; Says = 'copy'; Break = { Remove-Item (Join-Path $script:Folder 'seed.conf') }; Repair = { New-TestFile (Join-Path $script:Folder 'seed.conf') } }
            @{ Step = 'SetupScript'; Says = 'run'; Break = { Set-TestScript "throw 'no network'" }; Repair = { Set-TestScript } }
            @{ Step = 'SetupScript, after a link'; Says = 'run'; Data = $true; Break = { Set-TestScript "throw 'no network'" }; Repair = { Set-TestScript } }
            @{ Step = 'a script that never records'; Says = 'run'; Break = { Set-TestScript '$null = 1' }; Repair = { Set-TestScript } }
        ) {
            $script:Tool = New-FullTool
            $choice = ''
            if ($Data) { $choice = 'Follow'; New-TestFile "$script:Old/cfg" 'old'; New-TestFile "$script:Xdg/cfg" 'xdg' }
            . $Break
            $null = New-Item -ItemType Directory -Force $Env:XDG_STATE_HOME
            $before = Get-TestTree
            $first = Invoke-TestRun $script:Tool $choice 3>$null
            $first.State | Should -Be 'not-set-up'
            $first.Step | Should -Match "^$Says "
            $first.Reason | Should -Not -BeNullOrEmpty
            $first.Report.Left | Should -BeNullOrEmpty
            Get-TestTree | Should -Be $before
            $Env:RUN_A | Should -BeNullOrEmpty
            $entry = Get-TestEntry
            $entry['state'] | Should -Be 'not-set-up'
            $entry['problem']['step'] | Should -Be $first.Step
            $entry['problem']['reason'] | Should -Be $first.Reason
            @($entry.Keys | Sort-Object) | Should -Be 'problem', 'state'

            . $Repair
            $second = Invoke-TestRun $script:Tool $choice
            $second.Reason | Should -Be ''
            $second.State | Should -Be 'ready'
            (Get-TestEntry).Contains('problem') | Should -BeFalse
            (Get-DFToolSetupPlan -Tool $script:Tool).Done | Should -BeTrue
            if ($Data) { Get-Content "$script:Xdg/cfg" | Should -Be 'old'; Get-Content "$(Split-Path $script:Xdg)/*moved*/cfg", "$(Split-Path $script:Xdg)/aside/cfg" -ErrorAction Ignore | Should -Be 'xdg' }
        }
        It 'records a run that worked after one that failed, even with no steps left' {
            $tool = New-TestTool
            Update-DFMachineRecord { param([hashtable]$Tools) $Tools['runa'] = [ordered]@{ state = 'not-set-up' } }
            (Get-DFToolSetupPlan -Tool $tool).Done | Should -BeFalse
            (Invoke-TestRun $tool).State | Should -Be 'ready'
        }
    }

    Context 'a tool that is already set up' {
        BeforeEach {
            $script:Tool = New-FullTool
            $null = Invoke-TestRun $script:Tool
            $script:RanAt = (Get-TestEntry)['setupAt']
            Remove-Item "$script:Xdg/a.conf"
            $script:Tool.setup.seed | Add-Member -NotePropertyName '${XDG_CONFIG_HOME}/runa/new.conf' -NotePropertyValue 'new.conf'
        }
        It 'gets only the file a newer DotForge added, without running its script again' {
            New-TestFile (Join-Path $script:Folder 'new.conf') 'new'
            Set-TestScript "throw 'ran again'"
            (Invoke-TestRun $script:Tool).State | Should -Be 'ready'
            (Get-ChildItem $script:Xdg).Name | Should -Be 'new.conf'
            (Get-TestEntry)['setupAt'] | Should -Be $script:RanAt
            (Get-DFToolSetupPlan -Tool $script:Tool).Done | Should -BeTrue
        }
        It 'stays ready when that file fails, and says why' {
            $run = Invoke-TestRun $script:Tool
            $run.State | Should -Be 'ready'
            $run.Reason | Should -Match 'new.conf'
            (Get-TestEntry)['state'] | Should -Be 'ready'
            (Get-DFToolSetupPlan -Tool $script:Tool).Steps.Count | Should -Be 1
        }
    }

    It 'copies and runs nothing for a tool in SkipSetup, which still counts as ready' {
        $tool = New-FullTool
        Set-DFTestConfig @{ SkipSetup = @('runa') }
        (Invoke-TestRun $tool).State | Should -Be 'ready'
        Test-Path "$script:Xdg/a.conf" | Should -BeFalse
        (Get-TestEntry)['setupAt'] | Should -BeNullOrEmpty
    }
    It 'records a config file you already had as kept, and gives its note' {
        $tool = New-FullTool
        New-TestFile "$script:Xdg/a.conf" 'mine'
        $tool.setup.notes = @([pscustomobject]@{ text = 'you had one'; ifFile = '${XDG_CONFIG_HOME}/runa/a.conf' })
        (Invoke-TestRun $tool).State | Should -Be 'ready'
        Get-Content "$script:Xdg/a.conf" | Should -Be 'mine'
        (Get-TestEntry)['artifacts'][0]['created'] | Should -BeFalse
        (Get-TestEntry)['notes'] | Should -Be 'you had one'
    }
    It 'changes nothing with -WhatIf' {
        $tool = New-FullTool
        $plan = Get-DFToolSetupPlan -Tool $tool
        (& { $WhatIfPreference = $true; Invoke-DFToolSetupPlan -Tool $tool -Plan $plan }).State | Should -Be ''
        Test-Path $script:Xdg | Should -BeFalse
        Test-Path (Get-DFMachineRecordPath) | Should -BeFalse
    }
    It 'changes nothing when the machine record is damaged' {
        $tool = New-FullTool
        $plan = Get-DFToolSetupPlan -Tool $tool
        New-TestFile (Get-DFMachineRecordPath) '{ broken'
        $run = Invoke-DFToolSetupPlan -Tool $tool -Plan $plan
        $run.State | Should -Be 'not-set-up'
        $run.Reason | Should -Match "can't be read"
        Get-Content (Get-DFMachineRecordPath) | Should -Be '{ broken'
        Test-Path "$script:Xdg/a.conf" | Should -BeFalse
    }
    It 'a skipped tool is asked about again when planned, and setting it up ends the skip' {
        New-TestFile "$script:Old/cfg"
        $tool = New-TestTool $script:Located
        Set-DFToolSkipped -Name runa -ChosenBy asked
        "$((Get-TestEntry)['state']) $((Get-TestEntry)['choice'])" | Should -Be 'skipped Skip'
        (Get-DFToolSetupPlan -Tool $tool).Question.Count | Should -Be 1
        (Invoke-TestRun $tool Follow).State | Should -Be 'ready'
        "$((Get-TestEntry)['state']) $((Get-TestEntry)['choice'])" | Should -Be 'ready Follow'
    }

    Context 'a variable the installer sets' {
        BeforeEach {
            $script:Tool = New-TestTool $script:Located
            $script:Installed = ConvertTo-DFPath (Join-Path $TestDrive 'persist' 'runa')
            $script:Setup = [pscustomobject]@{ Plan = Get-DFToolSetupPlan -Tool $script:Tool; ChosenBy = 'config' }
            $script:Before = Get-DFInstallerVariable -Tool $script:Tool
        }
        AfterEach { Remove-Item $script:DFTestDesktopEnvKey -Recurse -Force -ErrorAction Ignore }
        It 'is followed: linked, and set in this shell' -Skip:(-not $IsWindows) {
            New-TestFile "$script:Installed/x"
            Set-DFDesktopEnvValue -Name RUN_A -Value $script:Installed
            Invoke-DFInstalledToolSetup -Tool $script:Tool -Setup $script:Setup -Before $script:Before | Should -BeNullOrEmpty
            $Env:RUN_A | Should -Be $script:Installed
            Get-DFToolLinkTarget $script:Xdg | Should -Be $script:Installed
            (Get-TestEntry)['choice'] | Should -Be 'Follow'
        }
        It 'is never followed over data in the XDG folder: it says so and changes nothing' -Skip:(-not $IsWindows) {
            New-TestFile "$script:Installed/x"; New-TestFile "$script:Xdg/mine"
            Set-DFDesktopEnvValue -Name RUN_A -Value $script:Installed
            Invoke-DFInstalledToolSetup -Tool $script:Tool -Setup $script:Setup -Before $script:Before | Should -Match 'needs a choice'
            (Get-ChildItem $script:Xdg).Name | Should -Be 'mine'
        }
        It "is ignored when it was there before the install, or is DotForge's own place" -Skip:(-not $IsWindows) {
            Set-DFDesktopEnvValue -Name RUN_A -Value $script:Installed
            (Update-DFSetupForInstaller -Tool $script:Tool -Setup $script:Setup -Before (Get-DFInstallerVariable -Tool $script:Tool)) | Should -Be $script:Setup
            Set-DFDesktopEnvValue -Name RUN_A -Value $script:Xdg
            (Update-DFSetupForInstaller -Tool $script:Tool -Setup $script:Setup -Before $script:Before) | Should -Be $script:Setup
        }
    }
}

Describe 'Setting tools up between install stages' {
    BeforeEach {
        Remove-Item (Join-Path $TestDrive '*') -Recurse -Force -ErrorAction Ignore
        Set-DFTestXdg; Reset-DFTestSession; Set-DFTestConfig $null
        $script:Seen = [ordered]@{}
        $script:Db = @{}
        foreach ($json in '{ "name": "scoop", "executable": "scoop.cmd", "installs": { "from": "scoop", "install": ["scoop","install","{id}"] } }',
            '{ "name": "fnm", "executable": "fnm.exe", "packages": { "scoop": "fnm" }, "xdg": { "method": "env", "vars": { "RUN_FNM": "${XDG_DATA_HOME}/fnm" }, "dirs": ["${XDG_DATA_HOME}/fnm"] }, "installs": { "from": "fnm", "install": ["fnm","install","{id}"] } }',
            '{ "name": "node", "executable": "node.exe", "packages": { "fnm": "--lts" } }') {
            $record = ConvertTo-DFToolRecord ($json | ConvertFrom-Json); $script:Db[$record.name] = $record
        }
        $script:Data = ConvertTo-DFPath (Join-Path $Env:XDG_DATA_HOME 'fnm')
        Mock Invoke-DFManagerCommand {
            $script:Seen["$Argv"] = "$($Environment['RUN_FNM'])|$(Test-Path $script:Data)"
            [pscustomobject]@{ ExitCode = 0; Output = '' }
        }
        Mock Update-DFPathFromRegistry {}
        Mock Register-DFTool {}
        Mock Test-DFToolAvailable { $true }
        $script:Plan = New-DFInstallPlan -Name fnm, node -ToolDb $script:Db -IsAvailable { param($r) $r.name -eq 'scoop' }
        $script:Setup = @{}
        foreach ($name in 'fnm', 'node') { $script:Setup[$name] = [pscustomobject]@{ Plan = Get-DFToolSetupPlan -Tool $script:Db[$name]; ChosenBy = 'config' } }
    }
    AfterEach { [Environment]::SetEnvironmentVariable('RUN_FNM', $null, 'Process'); Restore-DFTestXdg }

    It 'has a manager in its place, for a tool no session requested, before it installs the next one' {
        $rows = Invoke-DFInstallPlan -Plan $script:Plan -ToolDb $script:Db -IsAvailable { $true } -Setup $script:Setup
        $rows.Result | Should -Be 'Installed', 'Installed'
        $script:Seen['scoop install fnm'] | Should -Be "$script:Data|False"
        $script:Seen['fnm install --lts'] | Should -Be "$script:Data|True"
        (Get-DFMachineRecordState).Tools['fnm']['state'] | Should -Be 'ready'
    }
    It "stops at a tool that can't be set up, and names it" {
        $null = New-Item -ItemType File -Force $script:Data
        $script:Setup['fnm'].Plan.Steps = @(New-DFSetupStep -Action Folder -Path (Join-Path $script:Data 'x'))
        $rows = Invoke-DFInstallPlan -Plan $script:Plan -ToolDb $script:Db -IsAvailable { $true } -Setup $script:Setup
        $rows.Result | Should -Be 'NotSetUp', 'Skipped'
        # This scoop record can't uninstall, so the program stays.
        $rows[0].Detail | Should -Match "^installed, but not set up: couldn't create "
        $rows[1].Detail | Should -Be "skipped: fnm isn't set up"
        $script:Seen.Contains('fnm install --lts') | Should -BeFalse
    }
    It 'leaves a skipped tool where it is' {
        Set-DFToolSkipped -Name fnm -ChosenBy config
        $script:DFSessionStatus = @{ fnm = New-DFToolStatus -Name fnm -State Active }
        (Get-DFInstallEnvironment -Tool $script:Db['fnm'] -Manager $script:Db['scoop'] -ToolDb $script:Db).Count | Should -Be 0
    }
    It "keeps your own variable for the manager's command" {
        $Env:RUN_FNM = Join-Path $TestDrive 'mine'
        (Get-DFInstallEnvironment -Tool $script:Db['fnm'] -Manager $script:Db['scoop'] -ToolDb $script:Db -Setup $script:Setup).Count | Should -Be 0
    }
}
