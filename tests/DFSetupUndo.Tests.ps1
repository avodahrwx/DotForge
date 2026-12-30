#Requires -Version 7.2
BeforeAll {
    . "$PSScriptRoot/TestSupport.ps1"
    foreach ($f in Get-DFTestModuleFile) { . $f }

    function New-TestFile([string]$Path, [string]$Text = 'data') { $null = New-Item -ItemType File -Force $Path; Set-Content -LiteralPath $Path $Text }
    function Get-TestEntry { (Get-DFMachineRecordState).Tools['runa'] }
    # Begins a run, records how to undo a change, and makes it.
    function Invoke-TestChange([string]$Kind, [string]$Path, [scriptblock]$Change, [string]$Target) {
        Start-DFSetupUndo -Tool $script:Tool
        Add-DFSetupUndoStep -Name runa -Step (New-DFSetupUndoStep -Kind $Kind -Path $Path -Target $Target -Tool runa)
        & $Change
    }
    function Undo-Test([switch]$Interrupted) { Invoke-DFSetupUndo -Tool runa -Step 'do it' -Reason 'broken' -Interrupted:$Interrupted }
}

Describe 'Backing a setup out' {
    BeforeEach {
        Get-ChildItem $TestDrive -Recurse -Force | Where-Object LinkTarget | ForEach-Object { Remove-DFToolLink $_.FullName }
        Remove-Item (Join-Path $TestDrive '*') -Recurse -Force -ErrorAction Ignore
        Set-DFTestXdg; Reset-DFTestSession; Set-DFTestConfig $null
        Start-DFSetupRun
        $script:Tool = ConvertTo-DFToolRecord ('{ "name": "runa", "executable": "runa.exe", "xdg": { "method": "env", "vars": { "RUN_A": "${XDG_CONFIG_HOME}/runa" } } }' | ConvertFrom-Json)
        $script:Dir = ConvertTo-DFPath (Join-Path $TestDrive 'a' 'b')
        $script:File = Join-Path $script:Dir 'c.conf'
    }
    AfterEach { [Environment]::SetEnvironmentVariable('RUN_A', $null, 'Process'); Set-DFTestConfig $null; Restore-DFTestXdg }

    It 'deletes a new file and the folders made for it' {
        Invoke-TestChange path $script:File { New-TestFile $script:File; Set-DFSetupUndoHash -Name runa }
        $report = Undo-Test
        $report.Undone | Should -Be '1 file'
        Test-Path (Join-Path $TestDrive 'a') | Should -BeFalse
        (Get-TestEntry)['undo'] | Should -BeNullOrEmpty
    }
    It 'gives a changed file its old content back, through a link to it' {
        New-TestFile $script:File 'mine'
        Invoke-TestChange path $script:File { Set-Content $script:File 'theirs'; Set-DFSetupUndoHash -Name runa }
        (Undo-Test).Undone | Should -Be '1 file'
        Get-Content $script:File | Should -Be 'mine'
        Test-Path (Get-DFSetupBackupFolder -Tool runa) | Should -BeFalse
    }
    It 'counts only what was really changed' {
        New-TestFile $script:File 'mine'
        Invoke-TestChange path $script:File {}
        Invoke-TestChange path (Join-Path $script:Dir 'never') {}
        (Undo-Test).Undone | Should -BeNullOrEmpty
        Get-Content $script:File | Should -Be 'mine'
    }
    It 'gives a changed folder its old content back' {
        New-TestFile $script:File 'mine'
        Invoke-TestChange path $script:Dir { Set-Content $script:File 'theirs'; New-TestFile (Join-Path $script:Dir 'more') }
        $null = Undo-Test
        (Get-ChildItem $script:Dir).Name | Should -Be 'c.conf'
        Get-Content $script:File | Should -Be 'mine'
    }
    It 'keeps a file that changed after DotForge wrote it, and says so' {
        Invoke-TestChange path $script:File { New-TestFile $script:File; Set-DFSetupUndoHash -Name runa; Set-Content $script:File 'edited' }
        $report = Undo-Test
        "$($report.Kept)" | Should -Match 'c.conf, which changed after DotForge wrote it'
        Get-Content $script:File | Should -Be 'edited'
        (Get-TestEntry)['undo'] | Should -BeNullOrEmpty
    }
    It 'keeps a folder that something else put a file in' {
        Invoke-TestChange folder $script:Dir { $null = New-Item -ItemType Directory $script:Dir; New-TestFile $script:File }
        "$((Undo-Test).Kept)" | Should -Match "which isn't empty"
        Test-Path $script:File | Should -BeTrue
    }
    It 'removes a link and never what it leads to, and brings back an empty folder it replaced' {
        $target = Join-Path $TestDrive 'data'; New-TestFile "$target/x"; $null = New-Item -ItemType Directory $script:Dir
        Invoke-TestChange link $script:Dir { $null = New-DFToolLink -Path $script:Dir -Target $target } $target
        (Undo-Test).Undone | Should -Be '1 link'
        Get-DFToolLinkTarget $script:Dir | Should -BeNullOrEmpty
        Test-Path $script:Dir | Should -BeTrue
        Test-Path "$target/x" | Should -BeTrue
    }
    It 'puts the variables and the machine record entry back' {
        $Env:RUN_A = 'mine'
        Update-DFMachineRecord { param([hashtable]$Tools) $Tools['runa'] = [ordered]@{ state = 'ready'; choice = 'Fresh' } }
        Invoke-TestChange path $script:File { $Env:RUN_A = 'theirs'; Update-DFMachineRecord { param([hashtable]$Tools) $Tools['runa']['choice'] = 'Follow' } }
        (Undo-Test).Ready | Should -BeTrue
        $Env:RUN_A | Should -Be 'mine'
        "$((Get-TestEntry)['state']) $((Get-TestEntry)['choice']) $((Get-TestEntry).Keys.Count)" | Should -Be 'ready Fresh 2'
    }

    It 'never throws, and keeps the desktop settings recorded, when those cannot be read' {
        Start-DFSetupUndo -Tool $script:Tool
        Update-DFMachineRecord { param([hashtable]$Tools) $Tools['runa']['artifacts'] = @([ordered]@{ type = 'desktopVariable'; name = 'RUN_A'; value = 'x' }) }
        Mock Remove-DFDesktopEnvVariable { throw 'registry says no' }
        "$((Undo-Test).Left)" | Should -Match 'desktop settings \(registry says no\)'
        @((Get-TestEntry)['artifacts']).Count | Should -Be 1
    }

    Context 'an undo that fails' {
        BeforeEach {
            New-TestFile $script:File 'mine'
            Invoke-TestChange aside $script:File { $null = Rename-DFOldCopy -Path $script:File; New-TestFile $script:File 'in the way' }
            $script:Report = Undo-Test
        }
        It 'names what is left, keeps it recorded, and stops a new plan' {
            "$($script:Report.Left)" | Should -Match "c.conf is there again"
            (Get-TestEntry)['undo']['steps'].Count | Should -Be 1
            (Get-DFToolSetupPlan -Tool $script:Tool).Problem | Should -Match "couldn't be put back: .*c.conf"
        }
        It 'is tried again by the next run' {
            Remove-Item $script:File
            Start-DFSetupRun
            Restore-DFInterruptedSetup -ToolDb @{ runa = $script:Tool } 6>$null
            Get-Content $script:File | Should -Be 'mine'
            (Get-DFToolSetupPlan -Tool $script:Tool).Problem | Should -Be ''
        }
    }

    Context 'a run that was cut off' {
        It 'is backed out wherever it stopped: <Where>' -ForEach @(
            @{ Where = 'before the change'; Change = {} }
            @{ Where = 'after the change'; Change = { New-TestFile $script:File; Set-DFSetupUndoHash -Name runa } }
        ) {
            Invoke-TestChange path $script:File $Change
            Start-DFSetupRun
            (Get-DFToolSetupPlan -Tool $script:Tool).Problem | Should -Match 'cut off'
            Restore-DFInterruptedSetup -ToolDb @{ runa = $script:Tool } 6>$null
            Test-Path (Join-Path $TestDrive 'a') | Should -BeFalse
            (Get-TestEntry)['undo'] | Should -BeNullOrEmpty
            (Get-DFToolSetupPlan -Tool $script:Tool).Problem | Should -Be ''
        }
        It 'renames a new file nobody can vouch for, instead of deleting it' {
            Invoke-TestChange path $script:File { New-TestFile $script:File 'half' }
            "$((Undo-Test -Interrupted).Kept)" | Should -Match 'renamed to .*dotforge-moved'
            Test-Path $script:File | Should -BeFalse
            Get-Content "$script:File.dotforge-moved" | Should -Be 'half'
        }
        It 'leaves a file that was there before as it is, and keeps the earlier copy' {
            New-TestFile $script:File 'mine'
            Invoke-TestChange path $script:File { Set-Content $script:File 'changed since' }
            "$((Undo-Test -Interrupted).Kept)" | Should -Match 'a copy from before the setup is'
            Get-Content $script:File | Should -Be 'changed since'
            Get-Content (Join-Path (Get-DFSetupBackupFolder -Tool runa) '*' 'c.conf') | Should -Be 'mine'
        }
        It 'is left alone while the other shell still runs' {
            Invoke-TestChange path $script:File { New-TestFile $script:File }
            $other = Start-Process pwsh -ArgumentList '-NoProfile', '-Command', 'Start-Sleep 60' -PassThru -WindowStyle Hidden
            try {
                Update-DFMachineRecord { param([hashtable]$Tools) $Tools['runa']['undo']['process'] = "$($other.Id) $($other.StartTime.Ticks)" }
                Start-DFSetupRun
                (Get-DFToolSetupPlan -Tool $script:Tool).Problem | Should -Match 'another shell is setting it up'
                Restore-DFInterruptedSetup -ToolDb @{ runa = $script:Tool }
                Test-Path $script:File | Should -BeTrue
            } finally { $other | Stop-Process -Force }
        }
        It 'can be backed out by any shell once the run was stopped, even while this one stays open' {
            Invoke-TestChange path $script:File { New-TestFile $script:File; Set-DFSetupUndoHash -Name runa }
            Stop-DFSetupRun
            (Get-TestEntry)['undo']['process'] | Should -Be ''
            Test-DFSetupBusy -Undo (Get-TestEntry)['undo'] | Should -BeFalse
        }
        It 'keeps the tool out of a new shell' {
            Start-DFSetupUndo -Tool $script:Tool
            (Get-DFHeldTool)['runa'].Detail | Should -Match "didn't finish: it was interrupted"
        }
    }

    Context 'a setup script' {
        BeforeEach {
            $script:Tool.folder = ConvertTo-DFPath (Join-Path $TestDrive 'Tools'); $null = New-Item -ItemType Directory $script:Tool.folder
            $script:Tool | Add-Member -Force setup ([pscustomobject]@{ seed = $null; deploy = $null; notes = @(); changes = @('writes c.conf') })
        }
        It 'has its changes undone when it recorded them' {
            Set-Content (Join-Path $script:Tool.folder 'runa.setup.ps1') "Protect-DFSetupPath '$script:File'; New-TestFile '$script:File'; throw 'no'"
            $report = (Invoke-DFToolSetupPlan -Tool $script:Tool -Plan (Get-DFToolSetupPlan -Tool $script:Tool)).Report
            Test-Path (Join-Path $TestDrive 'a') | Should -BeFalse
            $report.Kept | Should -BeNullOrEmpty
        }
        It 'that recorded none is named, with what it changes' {
            Set-Content (Join-Path $script:Tool.folder 'runa.setup.ps1') "New-TestFile '$script:File'; throw 'no'"
            $report = (Invoke-DFToolSetupPlan -Tool $script:Tool -Plan (Get-DFToolSetupPlan -Tool $script:Tool)).Report
            "$($report.Kept)" | Should -Match "doesn't record its changes: writes c.conf"
        }
        It 'may call Protect-DFSetupPath outside a run' { { Protect-DFSetupPath $script:File } | Should -Not -Throw }
    }

    It 'says what to do about <Name>' -ForEach @(
        @{ Name = 'a file in use'; Error = [IO.IOException]::new('x', -2147024864); Fix = 'Close the programs' }
        @{ Name = 'a full disk'; Error = [IO.IOException]::new('x', -2147024784); Fix = 'Free some disk space' }
        @{ Name = 'a refused change'; Error = [UnauthorizedAccessException]::new('x'); Fix = 'Check that you may' }
        @{ Name = 'anything else'; Error = [Exception]::new('x'); Fix = 'Fix the cause above' }
    ) { Get-DFSetupFix -Report ([pscustomobject]@{ Tool = 'runa' }) -Exception $Error | Should -Match "^$Fix.*Install-DFTool runa$" }
    It 'tries a step again once when a file is in use' {
        $script:Tries = 0
        Invoke-DFSetupRetry { $script:Tries++; if ($script:Tries -eq 1) { throw [IO.IOException]::new('in use') } }
        $script:Tries | Should -Be 2
    }
}
