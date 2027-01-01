#Requires -Version 7.2
BeforeAll {
    . "$PSScriptRoot/TestSupport.ps1"
    foreach ($f in Get-DFTestModuleFile) { . $f }

    function New-TestTool([hashtable]$Field = @{}) {
        $record = @{ name = 'plana'; executable = 'plana' } + $Field
        $tool = ConvertTo-DFToolRecord ($record | ConvertTo-Json -Depth 8 | ConvertFrom-Json)
        $tool.folder = $script:Folder
        $tool
    }
    function New-TestFile([string]$Path) { $null = New-Item -ItemType File -Force $Path; Set-Content -LiteralPath $Path 'data' }
    function Set-TestEntry([hashtable]$Entry) { Update-DFMachineRecord { param($Tools) $Tools['plana'] = $Entry } }
    # Every file and folder under the test drive, to show that a plan changes nothing.
    # Times are read from each item: a folder listing can show a folder's previous time.
    function Get-TestTree { (Get-ChildItem $TestDrive -Recurse -Force | ForEach-Object { "$($_.FullName)|$($_.LinkTarget)|$([IO.File]::GetLastWriteTimeUtc($_.FullName).Ticks)" }) -join "`n" }
}

Describe 'Get-DFToolSetupPlan' {
    BeforeEach {
        Remove-Item (Join-Path $TestDrive '*') -Recurse -Force -ErrorAction Ignore
        Set-DFTestXdg
        Reset-DFTestSession
        Set-DFTestConfig $null
        [Environment]::SetEnvironmentVariable('PLAN_A', $null, 'Process')
        $script:Folder = Join-Path $TestDrive 'Tools'
        $null = New-Item -ItemType Directory -Force $script:Folder
        $script:Old = ConvertTo-DFPath (Join-Path $script:DFTestNativeRoot 'HOME' '.plana')
        $script:Xdg = ConvertTo-DFPath (Join-Path $Env:XDG_CONFIG_HOME 'plana')
        $script:Located = @{ xdg = @{ method = 'env'; vars = @{ PLAN_A = '${XDG_CONFIG_HOME}/plana' }
                native = @{ PLAN_A = @('${HOME}/.plana') }; dirs = @('${XDG_CONFIG_HOME}/plana') } }
    }
    AfterEach {
        [Environment]::SetEnvironmentVariable('PLAN_A', $null, 'Process')
        Set-DFTestConfig $null
        Restore-DFTestXdg
    }

    It 'is done for a tool with nothing to set up' {
        $plan = Get-DFToolSetupPlan -Tool (New-TestTool)
        $plan.Done | Should -BeTrue
        $plan.Steps.Count | Should -Be 0
    }
    It 'on a fresh machine creates the folder and needs an entry' {
        $plan = Get-DFToolSetupPlan -Tool (New-TestTool $script:Located)
        @($plan.Steps | ForEach-Object { "$($_.Action) $($_.Path)" }) | Should -Be "Folder $script:Xdg"
        $plan.Unrecorded | Should -BeTrue
        $plan.Done | Should -BeFalse
    }
    It 'is done once the choice is recorded and the folder is there' {
        Set-TestEntry @{ choice = 'Fresh'; chosenAt = 'x'; artifacts = @() }
        $null = New-Item -ItemType Directory -Force $script:Xdg
        (Get-DFToolSetupPlan -Tool (New-TestTool $script:Located)).Done | Should -BeTrue
    }

    Context 'existing data' {
        It 'asks, with no steps, until it has an answer' {
            New-TestFile "$script:Old/cfg"
            $plan = Get-DFToolSetupPlan -Tool (New-TestTool $script:Located)
            @($plan.Question).Existing | Should -Be $script:Old
            $plan.Steps.Count | Should -Be 0
            $plan.Done | Should -BeFalse
        }
        It 'Follow links to it, and creates and copies nothing inside it' {
            New-TestFile "$script:Old/cfg"
            $tool = New-TestTool ($script:Located + @{ setup = @{ seed = @{ '${XDG_CONFIG_HOME}/plana/new.conf' = 'new.conf' } } })
            $plan = Get-DFToolSetupPlan -Tool $tool -Choice Follow
            @($plan.Steps).Count | Should -Be 1
            $plan.Steps[0].Action | Should -Be 'Link'
            $plan.Steps[0].Path | Should -Be $script:Xdg
            $plan.Steps[0].Target | Should -Be $script:Old
        }
        It 'Follow uses the place your own variable names' {
            $mine = ConvertTo-DFPath (Join-Path $TestDrive 'mine')
            New-TestFile "$mine/cfg"
            $Env:PLAN_A = $mine
            (Get-DFToolSetupPlan -Tool (New-TestTool $script:Located) -Choice Follow).Steps[0].Target | Should -Be $mine
        }
        It 'with data in both places, sets aside the copy you did not choose' -ForEach @(
            @{ Choice = 'Follow'; Expected = 'Aside Xdg', 'Link Xdg' }
            @{ Choice = 'KeepXdg'; Expected = 'Aside Old' }
        ) {
            New-TestFile "$script:Old/cfg"; New-TestFile "$script:Xdg/cfg"
            $plan = Get-DFToolSetupPlan -Tool (New-TestTool $script:Located) -Choice $Choice
            @($plan.Steps | ForEach-Object { "$($_.Action) $($_.Path -eq $script:Old ? 'Old' : ($_.Path -eq $script:Xdg ? 'Xdg' : $_.Path))" }) | Should -Be $Expected
        }
        It 'KeepXdg is refused while your variable points at the other copy' {
            New-TestFile "$script:Old/cfg"; New-TestFile "$script:Xdg/cfg"
            $Env:PLAN_A = $script:Old
            $plan = Get-DFToolSetupPlan -Tool (New-TestTool $script:Located) -Choice KeepXdg
            $plan.Problem | Should -Match 'PLAN_A points at'
            $plan.Steps.Count | Should -Be 0
        }
        It 'does not ask again once recorded, and retries a link that was never made' {
            New-TestFile "$script:Old/cfg"
            Set-TestEntry @{ choice = 'Follow'; chosenAt = 'x'; artifacts = @(@{ type = 'link'; key = 'PLAN_A'; path = $script:Xdg; target = $script:Old; made = $false }) }
            $plan = Get-DFToolSetupPlan -Tool (New-TestTool $script:Located)
            $plan.Question.Count | Should -Be 0
            @($plan.Steps.Action) | Should -Be 'Link'
        }
    }

    Context 'default config files and setup scripts' {
        BeforeEach {
            $script:Seeded = @{ setup = @{ seed = @{ '${XDG_CONFIG_HOME}/plana/a.conf' = 'a.conf' }; changes = @('adds a line') } }
            $script:Seed = ConvertTo-DFPath (Join-Path $script:Xdg 'a.conf')
        }
        It 'copies the file, then runs the script, showing what it changes' {
            New-TestFile "$script:Folder/plana.setup.ps1"
            $plan = Get-DFToolSetupPlan -Tool (New-TestTool $script:Seeded)
            @($plan.Steps.Action) | Should -Be 'Seed', 'SetupScript'
            $plan.Steps[1].Text | Should -Be 'adds a line'
        }
        It 'names the script when the record does not say what it changes' {
            New-TestFile "$script:Folder/plana.setup.ps1"
            (Get-DFToolSetupPlan -Tool (New-TestTool)).Steps[0].Text | Should -Match 'plana\.setup\.ps1'
        }
        It 'shows no step for a script that changes nothing, but still has to run it' {
            New-TestFile "$script:Folder/plana.setup.ps1"
            $plan = Get-DFToolSetupPlan -Tool (New-TestTool @{ setup = @{ changes = @() } })
            $plan.Steps.Count | Should -Be 0
            $plan.Unrecorded | Should -BeTrue
        }
        It 'keeps a file that is already there' {
            New-TestFile $script:Seed
            $plan = Get-DFToolSetupPlan -Tool (New-TestTool $script:Seeded)
            $plan.Steps.Count | Should -Be 0
            $plan.Unrecorded | Should -BeTrue
        }
        It 'does not bring back a recorded file you deleted, nor run the script again' {
            New-TestFile "$script:Folder/plana.setup.ps1"
            Set-TestEntry @{ setupAt = 'x'; artifacts = @(@{ type = 'seed'; path = $script:Seed; created = $true }) }
            Set-DFTestConfig @{}
            $tool = New-TestTool $script:Seeded
            $plan = Get-DFToolSetupPlan -Tool $tool
            $plan.Steps.Count | Should -Be 0
        }
        It 'offers a file a newer DotForge added to a tool that is already set up' {
            Set-TestEntry @{ choice = 'Fresh'; setupAt = 'x'; artifacts = @(@{ type = 'seed'; path = 'C:\other'; created = $true }) }
            @((Get-DFToolSetupPlan -Tool (New-TestTool $script:Seeded)).Steps.Path) | Should -Be $script:Seed
        }
        It 'has nothing for a tool in SkipSetup' {
            New-TestFile "$script:Folder/plana.setup.ps1"
            Set-DFTestConfig @{ SkipSetup = @('plana') }
            $tool = New-TestTool @{ setup = @{ changes = @('adds a line') } }
            (Get-DFToolSetupPlan -Tool $tool).Done | Should -BeTrue
        }
    }

    It 'changes nothing on disk' {
        New-TestFile "$script:Old/cfg"; New-TestFile "$script:Xdg/cfg"; New-TestFile "$script:Folder/plana.setup.ps1"
        Set-TestEntry @{ setupAt = 'x' }
        $before = Get-TestTree
        foreach ($choice in '', 'Follow', 'KeepXdg') { $null = Get-DFToolSetupPlan -Tool (New-TestTool $script:Located) -Choice $choice }
        Get-TestTree | Should -Be $before
    }
    It 'plans the same under -WhatIf' {
        New-TestFile "$script:Old/cfg"; New-TestFile "$script:Xdg/cfg"
        $tool = New-TestTool $script:Located
        foreach ($choice in 'Follow', 'KeepXdg') {
            $normal = Get-DFToolSetupPlan -Tool $tool -Choice $choice | ConvertTo-Json -Depth 6
            $preview = & { $WhatIfPreference = $true; Get-DFToolSetupPlan -Tool $tool -Choice $choice } | ConvertTo-Json -Depth 6
            $preview | Should -Be $normal
        }
    }
    It 'says why, and plans nothing, when the machine record can''t be read' {
        New-TestFile (Get-DFMachineRecordPath)
        $plan = Get-DFToolSetupPlan -Tool (New-TestTool $script:Located)
        $plan.Problem | Should -Match "can't be read"
        $plan.Steps.Count | Should -Be 0
    }
}

Describe 'setup.downloads' {
    BeforeEach {
        Remove-Item (Join-Path $TestDrive '*') -Recurse -Force -ErrorAction Ignore
        Set-DFTestXdg; Reset-DFTestSession; Set-DFTestConfig $null
        [Environment]::SetEnvironmentVariable('PLAN_A', $null, 'Process')
        $script:Folder = Join-Path $TestDrive 'Tools'; $null = New-Item -ItemType Directory -Force $script:Folder
        $script:Script = Join-Path $script:Folder 'plana.setup.ps1'; Set-Content $script:Script '# x'
        $script:Xdg = ConvertTo-DFPath (Join-Path $Env:XDG_CONFIG_HOME 'plana')
        $script:Old = ConvertTo-DFPath (Join-Path $script:DFTestNativeRoot 'HOME' '.plana')
        $script:Loads = New-TestTool @{ xdg = @{ method = 'env'; vars = @{ PLAN_A = '${XDG_CONFIG_HOME}/plana' }; native = @{ PLAN_A = @('${HOME}/.plana') } }
            setup = @{ changes = @(); downloads = @{ what = 'its channels'; unless = '${PLAN_A}/cable' } } }
        function Get-TestText([string]$Choice = '') { $plan = Get-DFToolSetupPlan -Tool $script:Loads -Choice $Choice; "$($plan.Download)|$(@($plan.Steps | Where-Object Action -eq SetupScript | ForEach-Object { $_.Text }) -join ';')" }
    }
    AfterEach { [Environment]::SetEnvironmentVariable('PLAN_A', $null, 'Process'); Set-DFTestConfig $null; Restore-DFTestXdg }

    It 'is in the plan when the folder is <Title>' -ForEach @(
        @{ Title = 'missing'; Make = { } }
        @{ Title = 'empty'; Make = { $null = New-Item -ItemType Directory -Force "$script:Xdg/cable/sub" } }
    ) { . $Make; Get-TestText | Should -Be 'its channels|downloads its channels' }
    It 'isn''t when there is something in it, in a folder below it too' {
        New-TestFile "$script:Xdg/cable/sub/files.toml"
        Get-TestText | Should -Be '|'
    }
    It 'looks where your data is, before it''s linked' {
        New-TestFile "$script:Old/cable/files.toml"
        Get-TestText Follow | Should -Be '|'
    }
    It 'looks in the folder that your own variable names' {
        $mine = Join-Path $TestDrive 'mine'; New-TestFile "$mine/cable/files.toml"
        [Environment]::SetEnvironmentVariable('PLAN_A', $mine, 'Process')
        Get-TestText | Should -Be '|'
    }
    It 'isn''t when the tool is in SkipSetup, nor once its setup ran' {
        Set-DFTestConfig @{ SkipSetup = @('plana') }
        Get-TestText | Should -Be '|'
        Set-DFTestConfig $null
        Set-TestEntry @{ choice = 'Fresh'; chosenAt = 'x'; setupAt = 'x'; artifacts = @() }
        Get-TestText | Should -Be '|'
    }
    It 'a script is told to download, that it''s there, or that it may not' {
        Request-DFSetupDownload -Tool $script:Loads | Should -BeTrue
        { Invoke-DFLocalOnly { Request-DFSetupDownload -Tool $script:Loads } } | Should -Throw 'its setup needs a download: its channels. Install-DFTool plana downloads it'
        Test-DFLocalOnly | Should -BeFalse
        New-TestFile "$script:Xdg/cable/files.toml"
        Request-DFSetupDownload -Tool $script:Loads | Should -BeFalse
        Invoke-DFLocalOnly { Request-DFSetupDownload -Tool $script:Loads } | Should -BeFalse
    }
}

Describe 'setup.changes' {
    It 'is declared by every shipped tool with a setup script, and only by those' {
        $tools = Join-Path $PSScriptRoot '..' 'Tools'
        $scripts = @(Get-ChildItem $tools -Filter '*.setup.ps1' | ForEach-Object { $_.Name -replace '\.setup\.ps1$' } | Sort-Object)
        $declared = @(Get-ChildItem $tools -Filter '*.json' | Where-Object {
            $setup = (Get-Content $_ -Raw | ConvertFrom-Json).PSObject.Properties['setup']
            $setup -and $setup.Value.PSObject.Properties['changes'] } | ForEach-Object BaseName | Sort-Object)
        $declared | Should -Be $scripts
    }
    It 'with installChanges, names what happens only when this run installs the tool' {
        Set-DFTestXdg; Reset-DFTestSession; Set-DFTestConfig $null
        try {
            $tool = (Import-DFToolDb -Name coreutils)['coreutils']
            Mock Test-DFToolInstalled { $false }
            "$((Get-DFToolSetupPlan -Tool $tool).Steps.Text)" | Should -Match 'turns off the commands in coreutils that another of your tools has.*administrator rights'
            Mock Test-DFToolInstalled { $true }
            $plan = Get-DFToolSetupPlan -Tool $tool
            $plan.Steps | Should -BeNullOrEmpty
            $plan.Unrecorded | Should -BeTrue
        } finally { Restore-DFTestXdg }
    }
    It 'never touches the shell: no shipped script defines a global function, alias or variable, or loads a module for all' {
        foreach ($file in Get-ChildItem (Join-Path $PSScriptRoot '..' 'Tools') -Filter '*.setup.ps1') {
            (Get-Content $file -Raw) | Should -Not -Match '(?m)^[^#]*(function\s+global:|\$global:|-Scope\s+Global|Import-Module.*-Global|Set-PSReadLine)' -Because $file.Name
        }
    }
    It 'comes with a script that can be undone, when it lists any change' {
        $tools = Join-Path $PSScriptRoot '..' 'Tools'
        foreach ($file in Get-ChildItem $tools -Filter '*.setup.ps1') {
            $record = Get-Content (Join-Path $tools ($file.Name -replace '\.setup\.ps1$', '.json')) -Raw | ConvertFrom-Json
            # A script that works only on a program this run installed is undone by the uninstall.
            if ($record.setup.changes.Count -or $record.setup.PSObject.Properties['downloads']) { Get-Content $file -Raw | Should -Match "(?m)^[^#]*(Protect-DFSetupPath|if \(\`$_entry\['undo'\]\?\['installed'\]\))" -Because $file.Name }
        }
    }
}

Describe 'Write-DFToolSetupPlan' {
    BeforeEach { $script:Out = [System.Collections.Generic.List[string]]::new(); Mock Write-Host { $script:Out.Add("$Object") } }

    It 'prints a line per step, names each tool once and leaves out finished ones' {
        $step = { param($a, $p, $t, $x = @()) New-DFSetupStep -Action $a -Path $p -Target $t -Text $x }
        $plans = @(
            [pscustomobject]@{ Tool = 'bat'; Steps = @((& $step Link (Join-Path $HOME 'x') 'D:\bat'), (& $step Seed 'D:\f')); Question = @(); Unrecorded = $true; Problem = ''; Done = $false }
            [pscustomobject]@{ Tool = 'finished'; Steps = @(); Question = @(); Unrecorded = $false; Problem = ''; Done = $true }
            [pscustomobject]@{ Tool = 'delta'; Steps = @(& $step SetupScript 'D:\s.ps1' '' @('one', 'two')); Question = @(); Unrecorded = $true; Problem = ''; Done = $false }
            [pscustomobject]@{ Tool = 'fd'; Steps = @(); Question = @(); Unrecorded = $true; Problem = ''; Done = $false }
            [pscustomobject]@{ Tool = 'eza'; Steps = @(); Question = @(); Unrecorded = $true; Problem = ''; Done = $false }
        )
        Write-DFToolSetupPlan -Plan $plans
        $sep = [IO.Path]::DirectorySeparatorChar
        $script:Out | Should -Be @(
            "  bat    link    ~$($sep)x -> D:\bat"
            '         file    D:\f'
            '  delta  change  one'
            '         change  two'
            '  No configuration changes needed: fd, eza'
        )
    }
    It 'says which data it asks about, and shows a problem instead of steps' {
        $question = [pscustomobject]@{ OldPaths = @('D:\old'); Target = 'D:\new'; TargetHasContent = $true }
        Write-DFToolSetupPlan -Plan @(
            [pscustomobject]@{ Tool = 'a'; Steps = @(); Question = @($question); Unrecorded = $false; Problem = ''; Done = $false }
            [pscustomobject]@{ Tool = 'b'; Steps = @(); Question = @(); Unrecorded = $false; Problem = 'broken'; Done = $false })
        $script:Out | Should -Be '  a  asks    about your existing data in D:\old, and also in D:\new', '  b  problem broken'
    }
    It 'prints nothing for no plans' { Write-DFToolSetupPlan -Plan @(); $script:Out.Count | Should -Be 0 }
}
