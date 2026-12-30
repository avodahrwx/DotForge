#Requires -Version 7.2
# Update-DFTool puts back what an update broke. The fake manager breaks what real ones did in a sandbox (docs/external-dependencies.md, 26).
BeforeAll {
    . "$PSScriptRoot/TestSupport.ps1"
    foreach ($f in Get-DFTestModuleFile) { . $f }

    function New-TestFile([string]$Path, [string]$Text = 'data') { $null = New-Item -ItemType File -Force $Path; Set-Content -LiteralPath $Path $Text }
    function Get-TestEntry { (Get-DFMachineRecordState).Tools['piece'] }
    # Every kind of piece but a link; -Linked has the link instead of the desktop settings.
    function Initialize-TestTool([switch]$Linked, [hashtable]$Extra = @{}) {
        $record = @{
            name = 'piece'; executable = 'piece'; packages = @{ scoop = 'piece' }
            xdg = @{ method = 'env'; vars = @{ PIECE_DIR = '${XDG_DATA_HOME}/piece' }; native = @{ PIECE_DIR = @('${HOME}/.piece') } }
            setup = @{ deploy = @{ '${XDG_CONFIG_HOME}/piece/themes' = 'themes' }; seed = @{ '${XDG_CONFIG_HOME}/piece/my.conf' = 'my.conf' } }
        }
        if (-not $Linked) { $record.desktop = @('PIECE_DIR'); $record.desktopPath = @(@{ path = '${XDG_DATA_HOME}/piece/bin'; commands = @('piece') }) }
        foreach ($field in $Extra.Keys) { $record[$field] = $Extra[$field] }
        $script:Tool = ConvertTo-DFToolRecord ($record | ConvertTo-Json -Depth 8 | ConvertFrom-Json)
        $script:Tool.folder = $script:Folder
        $script:Db = @{ piece = $script:Tool; scoop = ConvertTo-DFToolRecord ('{ "name": "scoop", "executable": "scoop.cmd", "installs": { "from": "scoop", "install": ["scoop","install","{id}"], "update": ["scoop","update","{id}"] } }' | ConvertFrom-Json) }
        if ($Linked) { New-TestFile "$script:Old/data.txt" }
        $plan = Get-DFToolSetupPlan -Tool $script:Tool -Choice $(if ($Linked) { 'Follow' } else { '' })
        (Invoke-DFToolSetupPlan -Tool $script:Tool -Plan $plan).State | Should -Be 'ready'
    }
    # Updates in a picker. -Key 'alt-a' is "update all"; -Chosen are the marked packages, $null for a closed picker.
    function Invoke-TestPicker([scriptblock]$Break = {}, [string[]]$Chosen = @('piece'), [string]$Key = '', [switch]$SameProgram) {
        $script:Break = $Break; $script:After = if ($SameProgram) { $script:Stamp } else { 'new' }; $script:Chosen = $Chosen; $script:Key = $Key
        $script:Said = [System.Collections.Generic.List[string]]::new()
        Invoke-DFPackageManagerAction -Manager fake -Action Update -WarningVariable warned 3>$null
        $script:Warned = @($warned | ForEach-Object { "$_" } | Select-Object -Unique)
        $script:Said = @($script:Said | Where-Object { $_ -notmatch '^⚙' })
    }
    # Runs Update-DFTool with a manager that does -Break, and keeps what it said.
    function Invoke-TestUpdate([scriptblock]$Break = {}, [int]$ExitCode = 0, [switch]$SameProgram) {
        $script:Break = $Break; $script:ExitCode = $ExitCode; $script:After = if ($SameProgram) { $script:Stamp } else { 'new' }
        $script:Said = [System.Collections.Generic.List[string]]::new()
        $script:Row = Update-DFTool -Name piece -Confirm:$false -WarningVariable warned 3>$null
        $script:Warned = @($warned | ForEach-Object { "$_" } | Select-Object -Unique)
    }
}

Describe 'Update-DFTool, when the update breaks something' -Skip:(-not $IsWindows) {
    BeforeEach {
        Get-ChildItem $TestDrive -Recurse -Force | Where-Object LinkTarget | ForEach-Object { Remove-DFToolLink $_.FullName }
        Remove-Item (Join-Path $TestDrive '*') -Recurse -Force -ErrorAction Ignore
        Set-DFTestXdg; Reset-DFTestSession; Set-DFTestConfig $null
        [Environment]::SetEnvironmentVariable('PIECE_DIR', $null, 'Process')
        $script:Folder = Join-Path $TestDrive 'Tools'
        New-TestFile "$script:Folder/themes/one.theme" 'one'; New-TestFile "$script:Folder/themes/two.theme" 'two'; New-TestFile "$script:Folder/my.conf" 'starting config'
        $script:Old = ConvertTo-DFPath (Join-Path $script:DFTestNativeRoot 'HOME' '.piece')
        $script:Data = ConvertTo-DFPath (Join-Path $Env:XDG_DATA_HOME 'piece')
        $script:Themes = ConvertTo-DFPath (Join-Path $Env:XDG_CONFIG_HOME 'piece/themes')
        $script:Conf = ConvertTo-DFPath (Join-Path $Env:XDG_CONFIG_HOME 'piece/my.conf')
        $script:Bin = ConvertTo-DFPath (Join-Path $script:Data 'bin')
        $script:Theirs = 'C:\apps\piece\data'
        $script:Stamp = 'old'; $script:Said = [System.Collections.Generic.List[string]]::new()
        Mock Get-DFProgramStamp { $script:Stamp }
        Mock Get-DFSystemPathValue { '' }
        Mock Send-DFEnvironmentChange {}
        Mock Write-Host { $script:Said.Add("$Object") }
        Mock Import-DFToolDb { $script:Db }
        Mock Get-DFToolUpdate { [pscustomobject]@{ Tool = 'piece'; State = 'Outdated'; Update = '1.1'; Found = [pscustomobject]@{ Tool = 'piece'; Source = 'scoop'; Manager = $script:Db.scoop; Block = $script:Db.scoop.installs[0]; Id = 'piece' } } }
        Mock Get-DFManagerInstalled {}
        Mock Invoke-DFManagerBatch { . $script:Break; $script:Stamp = $script:After; [pscustomobject]@{ Id = 'piece'; ExitCode = $script:ExitCode; Output = 'output' } }
    }
    AfterEach {
        Remove-Item -LiteralPath (Get-DFDesktopEnvKey) -Recurse -Force -ErrorAction Ignore
        Remove-Item $script:Old -Recurse -Force -ErrorAction Ignore
        [Environment]::SetEnvironmentVariable('PIECE_DIR', $null, 'Process')
        Set-DFToolLinkState -Name piece
        Set-DFTestConfig $null; Restore-DFTestXdg
    }

    Context 'what is DotForge''s is put back' {
        It 'says nothing when the update broke nothing, and records the new program' {
            Initialize-TestTool
            Invoke-TestUpdate
            $script:Row.Result | Should -Be 'Updated'
            $script:Said | Should -BeNullOrEmpty
            (Get-TestEntry)['seen']['program'] | Should -Be 'new'
        }
        It 'files' {
            Initialize-TestTool
            Invoke-TestUpdate { Remove-Item $script:Themes -Recurse }
            Get-Content "$script:Themes/one.theme" | Should -Be 'one'
            $script:Said | Should -Be "piece was updated. The update removed 2 files DotForge made; they're back."
            (Get-TestEntry)['seen']['program'] | Should -Be 'new'
            Invoke-TestUpdate { Remove-Item "$script:Themes/one.theme" }
            $script:Said | Should -Be "piece was updated. The update removed $(Format-DFHomePath "$script:Themes\one.theme"), which DotForge made; it's back."
        }
        It 'a variable that the update set to its own folder, as scoop does each time' {
            Initialize-TestTool
            Invoke-TestUpdate { Set-DFDesktopEnvValue -Name PIECE_DIR -Value $script:Theirs }
            Get-DFDesktopEnvValue -Name PIECE_DIR | Should -Be $script:Data
            $script:Said | Should -Be "piece was updated. The update changed PIECE_DIR for desktop apps; it's $(Format-DFHomePath "$script:Data") again."
        }
        It 'a removed variable and Path folder' {
            Initialize-TestTool
            Invoke-TestUpdate { Remove-DFDesktopEnvValue -Name PIECE_DIR; Set-DFUserPathValue -Value 'C:\mine' }
            Get-DFDesktopEnvValue -Name PIECE_DIR | Should -Be $script:Data
            Get-DFUserPathValue | Should -Be "C:\mine;$script:Bin"
            $script:Said | Should -Be "piece was updated. The update removed PIECE_DIR for desktop apps; it's $(Format-DFHomePath "$script:Data") again. It also removed $(Format-DFHomePath "$script:Bin") from the user Path; it's back."
        }
        It 'a link, without touching the data behind it' {
            Initialize-TestTool -Linked
            Invoke-TestUpdate { Remove-DFToolLink $script:Data }
            Get-DFToolLinkTarget $script:Data | Should -Be $script:Old
            Get-Content "$script:Old/data.txt" | Should -Be 'data'
            $script:Said | Should -Be "piece was updated. The update removed the link $(Format-DFHomePath "$script:Data") to your $(Format-DFHomePath "$script:Old"); it's back."
        }
        It 'files that belong beside a program that moved to a new folder, as winget''s bat does' {
            $script:Program = Join-Path $TestDrive 'v1/piece.exe'; New-TestFile $script:Program
            Mock Get-Command { [pscustomobject]@{ Source = $script:Program } } -ParameterFilter { $Name -eq 'piece' }
            Mock Get-Command { Microsoft.PowerShell.Core\Get-Command @PesterBoundParameters }
            Initialize-TestTool -Extra @{ setup = @{ deploy = @{ '${EXECUTABLE_DIR}/themes' = 'themes' } } }
            Remove-Item (Join-Path $TestDrive 'v1/themes/two.theme')
            Invoke-TestUpdate { Remove-Item (Join-Path $TestDrive 'v1') -Recurse; $script:Program = Join-Path $TestDrive 'v2/piece.exe'; New-TestFile $script:Program }
            Get-Content (Join-Path $TestDrive 'v2/themes/one.theme') | Should -Be 'one'
            Join-Path $TestDrive 'v2/themes/two.theme' | Should -Not -Exist
        }
        It 'also when the update failed, or left the program as it was' {
            Initialize-TestTool
            Invoke-TestUpdate { Remove-Item $script:Themes -Recurse } -ExitCode 1 -SameProgram
            $script:Row.Result | Should -Be 'Failed'
            "$script:Themes/one.theme" | Should -Exist
            $script:Said | Should -Be "piece's update failed, but it removed 2 files DotForge made; they're back."
        }
    }

    Context 'when another app updated the tool earlier' {
        It 'puts back what that update broke too, not only what this one does' {
            Initialize-TestTool
            Remove-Item "$script:Themes/one.theme"; $script:Stamp = 'made by another app'
            Invoke-TestUpdate { Remove-Item "$script:Themes/two.theme" }
            "$script:Themes/one.theme" | Should -Exist
            "$script:Themes/two.theme" | Should -Exist
            Get-DFMissingPiece -Tool $script:Tool -Entry (Get-TestEntry) | Should -BeNullOrEmpty
        }
        It 'tries again what the last repair couldn''t put back' {
            Initialize-TestTool
            $script:Locked = $true
            Mock Copy-Item { if ($script:Locked) { throw 'access denied' }; [IO.File]::Copy($LiteralPath, $Destination, $true) }
            Mock Start-Sleep {}
            Invoke-TestUpdate { Remove-Item $script:Themes -Recurse }
            "$script:Themes/one.theme" | Should -Not -Exist
            $script:Locked = $false
            Invoke-TestUpdate
            "$script:Themes/one.theme" | Should -Exist
        }
    }

    Context 'what is yours is left alone' {
        It 'something of DotForge''s that you deleted earlier stays gone' {
            Initialize-TestTool
            Remove-Item "$script:Themes/one.theme"; Remove-DFDesktopEnvValue -Name PIECE_DIR
            Invoke-TestUpdate { Remove-Item "$script:Themes/two.theme" }
            "$script:Themes/one.theme" | Should -Not -Exist
            "$script:Themes/two.theme" | Should -Exist
            Get-DFDesktopEnvValue -Name PIECE_DIR | Should -BeNullOrEmpty
        }
        It 'a default config file you deleted stays gone, and the setup script doesn''t run again' {
            Set-Content (Join-Path $script:Folder 'piece.setup.ps1') "Add-Content '$TestDrive\ran.txt' x; Complete-DFToolSetup -Name piece"
            Initialize-TestTool
            Remove-Item $script:Conf
            Invoke-TestUpdate { Remove-Item $script:Themes -Recurse }
            "$script:Themes/one.theme" | Should -Exist
            $script:Conf | Should -Not -Exist
            Get-Content "$TestDrive\ran.txt" | Should -HaveCount 1
        }
        It 'a config file the update changed or removed is only reported' {
            Initialize-TestTool
            Invoke-TestUpdate { Set-Content $script:Conf 'theirs' }
            Get-Content $script:Conf | Should -Be 'theirs'
            $script:Said | Should -Be "piece's update changed your $(Format-DFHomePath "$script:Conf"). DotForge left it."
            Invoke-TestUpdate { Remove-Item $script:Conf }
            $script:Conf | Should -Not -Exist
            $script:Said | Should -Be "piece's update removed your $(Format-DFHomePath "$script:Conf"). DotForge left it."
        }
        It 'says so when the copy it puts back was one you had edited' {
            Initialize-TestTool
            Set-Content "$script:Themes/one.theme" 'my colors'
            Invoke-TestUpdate { Remove-Item "$script:Themes/one.theme" }
            $script:Said | Should -Contain "piece's update removed your edited $(Format-DFHomePath "$script:Themes\one.theme"). DotForge's own copy is there now."
            Set-Content "$script:Themes/one.theme" 'my colors'
            Mock Copy-Item { throw 'access denied' }; Mock Start-Sleep {}
            Invoke-TestUpdate { Remove-Item "$script:Themes/one.theme" }
            $script:Said | Should -Contain "piece's update removed your edited $(Format-DFHomePath "$script:Themes\one.theme"). DotForge left it."
        }
        It 'a variable of yours is reported, with values only when they are folders' {
            Initialize-TestTool
            Set-DFDesktopEnvValue -Name MY_DIR -Value 'C:\mine'; Set-DFDesktopEnvValue -Name MY_TOKEN -Value 'secret'
            Invoke-TestUpdate { Set-DFDesktopEnvValue -Name MY_DIR -Value 'C:\theirs'; Set-DFDesktopEnvValue -Name MY_TOKEN -Value 'other' }
            Get-DFDesktopEnvValue -Name MY_DIR | Should -Be 'C:\theirs'
            $script:Said | Should -Be 'The update changed your MY_DIR for desktop apps from C:\mine to C:\theirs. DotForge left it.', 'The update changed your MY_TOKEN for desktop apps. DotForge left it.'
        }
        It 'files the update put where a link was are kept, and named' {
            Initialize-TestTool -Linked
            Invoke-TestUpdate { Remove-DFToolLink $script:Data; New-TestFile "$script:Data/new.txt" }
            "$script:Data/new.txt" | Should -Exist
            $script:Said | Should -Match "^piece: .+holds files now.+rename it, then Install-DFTool piece -Redo"
        }
    }

    Context 'when something goes wrong' {
        It 'backs a failed repair out, keeps the tool ready, and says what to run' {
            Initialize-TestTool
            Mock Copy-Item { [IO.File]::Copy($LiteralPath, $Destination, $true) }
            Mock Copy-Item { throw 'access denied' } -ParameterFilter { $Destination -like '*two.theme' }
            Mock Start-Sleep {}
            Invoke-TestUpdate { Remove-Item $script:Themes -Recurse }
            "$script:Themes/one.theme" | Should -Not -Exist
            (Get-TestEntry)['state'] | Should -Be 'ready'
            (Get-TestEntry)['undo'] | Should -BeNullOrEmpty
            ($script:Said -join "`n") | Should -Match "couldn't put back what the update of piece broke[\s\S]+access denied[\s\S]+Install-DFTool piece -Redo"
            ($script:Said -join "`n") | Should -Not -Match "they're back"
            (Get-DFUpdateDamage -Tool $script:Tool -Entry (Get-TestEntry)) | Should -HaveCount 2
        }
        It 'updates without checking when the record can''t be read, and says so once' {
            Initialize-TestTool
            Set-Content (Join-Path $Env:XDG_STATE_HOME 'dotforge/tools.json') '{ broken'
            Invoke-TestUpdate { Remove-Item $script:Themes -Recurse }
            $script:Row.Result | Should -Be 'Updated'
            @($script:Warned -match "wasn't checked") | Should -HaveCount 1
            Get-Content (Join-Path $Env:XDG_STATE_HOME 'dotforge/tools.json') | Should -Be '{ broken'
        }
        It 'names a tool that needs action after the update, and what to run' {
            $needed = Join-Path $TestDrive 'needed.txt'; New-TestFile $needed
            Initialize-TestTool -Extra @{ verify = @(@{ path = $needed; message = 'it has no default Node'; finish = @{ tool = 'node'; source = 'fnm' } }) }
            Invoke-TestUpdate { Remove-Item (Join-Path $TestDrive 'needed.txt') }
            $script:Said | Should -Be 'piece needs action: it has no default Node; Install-DFTool piece can install node from fnm.'
            (Get-TestEntry)['state'] | Should -Be 'needs-action'
        }
        It 'changes nothing with -WhatIf' {
            Initialize-TestTool
            Remove-Item "$script:Themes/one.theme"
            $before = Get-TestEntry | ConvertTo-Json -Depth 9
            $null = Update-DFTool -Name piece -WhatIf
            Should -Invoke Invoke-DFManagerBatch -Times 0
            Get-TestEntry | ConvertTo-Json -Depth 9 | Should -Be $before
        }
    }

    Context 'an update in a picker' {
        BeforeEach {
            $script:Ran = [System.Collections.Generic.List[string]]::new()
            $script:DFPackageManagerSpecs['fake'] = @{
                Name = 'fake'; Require = { $true }; Preview = 'p'; Outdated = { "piece`tpiece" }; UpdateWord = 'update'; UpdatingWord = 'Updating'; AllMessage = 'Updating all…'
                Update = { param($Id) $script:Ran.Add($Id); if ($Id -eq 'piece') { . $script:Break; $script:Stamp = $script:After } }
                UpdateAll = { $script:Ran.Add('all'); . $script:Break; $script:Stamp = $script:After }
            }
            Mock Invoke-DFPackageManagerPicker { if ($null -ne $script:Chosen) { [pscustomobject]@{ Key = $script:Key; Selected = $script:Chosen } } }
        }
        AfterEach { $script:DFPackageManagerSpecs.Remove('fake') }

        It 'puts back what one package''s update broke' {
            Initialize-TestTool
            Invoke-TestPicker { Remove-Item $script:Themes -Recurse }
            "$script:Themes/one.theme" | Should -Exist
            $script:Said | Should -Be "piece was updated. The update removed 2 files DotForge made; they're back."
            (Get-TestEntry)['seen']['program'] | Should -Be 'new'
        }
        It 'checks once, after the last of several packages' {
            Initialize-TestTool
            Mock Get-DFUserVariable { @{} }
            Invoke-TestPicker { Remove-Item $script:Themes -Recurse } -Chosen 'other', 'piece', 'third'
            $script:Ran | Should -Be 'other', 'piece', 'third'
            $script:Said | Should -HaveCount 1
            Should -Invoke Get-DFUserVariable -Times 2 -Exactly   # once before, once after
        }
        It '"update all", which names no packages' {
            Initialize-TestTool
            Invoke-TestPicker { Set-DFDesktopEnvValue -Name PIECE_DIR -Value $script:Theirs } -Key 'alt-a' -Chosen @()
            $script:Ran | Should -Be 'all'
            $script:Said | Should -Be "piece was updated. The update changed PIECE_DIR for desktop apps; it's $(Format-DFHomePath "$script:Data") again."
        }
        It 'doesn''t say a tool was updated when its program is the same' {
            Initialize-TestTool
            Invoke-TestPicker { Remove-Item $script:Themes -Recurse; Set-Content $script:Conf 'mine, edited meanwhile' } -SameProgram
            $script:Said | Should -Be "piece: an update removed 2 files DotForge made; they're back."
        }
        It 'leaves gone what you had deleted, and says nothing when nothing broke' {
            Initialize-TestTool
            Remove-Item "$script:Themes/one.theme"
            Invoke-TestPicker
            "$script:Themes/one.theme" | Should -Not -Exist
            $script:Said | Should -BeNullOrEmpty
        }
        It 'does nothing when the picker is closed without updating' {
            Initialize-TestTool
            Remove-Item "$script:Themes/one.theme"
            $before = Get-TestEntry | ConvertTo-Json -Depth 9
            Mock Get-DFMissingPiece { throw 'checked' }; Mock Get-DFSetupFile { throw 'loaded' }
            Invoke-TestPicker -Chosen $null
            Invoke-TestPicker -Chosen @()
            Invoke-TestPicker -Chosen @('')
            $script:Ran | Should -BeNullOrEmpty
            Get-TestEntry | ConvertTo-Json -Depth 9 | Should -Be $before
        }
        It 'still updates when the record can''t be read, or there is none' {
            Set-Content (New-Item -Force (Join-Path $Env:XDG_STATE_HOME 'dotforge/tools.json')) '{ broken'
            Invoke-TestPicker
            $script:Ran | Should -Be 'piece'
            @($script:Warned -match "wasn't checked") | Should -HaveCount 1
            Remove-Item (Join-Path $Env:XDG_STATE_HOME 'dotforge/tools.json'); Reset-DFTestSession
            Invoke-TestPicker
            $script:Ran | Should -Be 'piece', 'piece'
            $script:Warned | Should -BeNullOrEmpty
        }
        It 'repairs also when the update throws, and still shows the error' {
            Initialize-TestTool
            { Invoke-TestPicker { Remove-Item $script:Themes -Recurse; throw 'manager broke' } } | Should -Throw 'manager broke'
            "$script:Themes/one.theme" | Should -Exist
        }
        It 'names a tool that needs action, but not one that already did' {
            $needed = Join-Path $TestDrive 'needed.txt'; New-TestFile $needed
            Initialize-TestTool -Extra @{ verify = @(@{ path = $needed; message = 'it has no default Node'; finish = @{ tool = 'node'; source = 'fnm' } }) }
            Invoke-TestPicker { Remove-Item (Join-Path $TestDrive 'needed.txt') } -SameProgram
            $script:Said | Should -Match '^piece needs action: '
            Invoke-TestPicker -SameProgram
            $script:Said | Should -BeNullOrEmpty
        }
    }

    Context 'an update by another app, seen when a shell opens' {
        BeforeEach {
            # A real program file: the look at load reads its date and size.
            $script:Exe = ConvertTo-DFPath (Join-Path $TestDrive 'bin/piece.exe')
            function Set-TestProgram([string]$Text) { New-TestFile $script:Exe $Text; [IO.File]::SetCreationTimeUtc($script:Exe, [DateTime]::UtcNow.AddHours(-1)) }
            Set-TestProgram 'version 1'
            Mock Get-DFProgramFile { if ([IO.File]::Exists($script:Exe)) { $script:Exe } else { '' } }
            Mock Get-DFProgramStamp { Get-DFFileStamp -Path $script:Exe }
            Mock Get-DFToolNames { 'piece', 'scoop' }
            Mock Test-DFToolAvailable { $true }
            Mock Register-EngineEvent {}
            Mock Update-DFPromptLine {}
            # Into the real stream: Invoke-DFIdleRepair collects it, then prints it above the prompt.
            Mock Write-Host { Write-Information -MessageData ([System.Management.Automation.HostInformationMessage]@{ Message = "$Object" }) -InformationAction Continue }
            function Invoke-TestIdle { $script:Said = @(Invoke-DFIdleRepair 6>&1 3>&1 | ForEach-Object { "$_" } | Where-Object { $_ }) }
            # A new shell, up to its prompt; Invoke-DFIdleRepair is what runs once it waits for input.
            function Start-TestShell([hashtable]$Config = @{}) {
                Reset-DFTestSession
                Start-DFSession -Config (@{ Tools = @('piece'); SkipConflictCheck = $true } + $Config) 3>$null 6>$null
            }
        }

        It 'records which file to look at' {
            Initialize-TestTool
            (Get-TestEntry)['seen']['file'] | Should -Be $script:Exe
        }
        It 'only looks at the file''s date when nothing changed' {
            Initialize-TestTool
            Mock Get-DFMissingPiece { throw 'checked' }; Mock Get-DFProgramStamp { throw 'checked' }; Mock Get-DFSetupFile { throw 'loaded' }
            Remove-Item $script:Themes -Recurse   # your doing
            Start-TestShell
            Should -Invoke Register-EngineEvent -Times 0 -Exactly
            Invoke-TestIdle
            $script:Said | Should -BeNullOrEmpty
        }
        It 'repairs after the prompt, not during the load' {
            Initialize-TestTool
            Remove-Item $script:Themes -Recurse; Set-TestProgram 'version 2, longer'
            Start-TestShell
            Should -Invoke Register-EngineEvent -Times 1 -Exactly
            $script:Themes | Should -Not -Exist
            Invoke-TestIdle
            "$script:Themes/one.theme" | Should -Exist
            $script:Said | Should -Be "DotForge: piece was updated outside DotForge. The update removed 2 files DotForge made; they're back."
            Should -Invoke Update-DFPromptLine -Times 1 -Exactly
            Start-TestShell
            Should -Invoke Register-EngineEvent -Times 1 -Exactly   # not again
        }
        It 'says nothing when the update broke nothing, and doesn''t look again' {
            Initialize-TestTool
            Set-TestProgram 'version 2, longer'
            Start-TestShell; Invoke-TestIdle
            $script:Said | Should -BeNullOrEmpty
            Should -Invoke Update-DFPromptLine -Times 0 -Exactly
            Start-TestShell
            Should -Invoke Register-EngineEvent -Times 1 -Exactly
        }
        It 'gives this shell DotForge''s folder at once, when it started with the one the update set' {
            Initialize-TestTool
            Set-DFDesktopEnvValue -Name PIECE_DIR -Value $script:Theirs; Set-TestProgram 'version 2, longer'
            $Env:PIECE_DIR = $script:Theirs
            Start-TestShell
            $Env:PIECE_DIR | Should -Be $script:Data
            Get-DFDesktopEnvValue -Name PIECE_DIR | Should -Be $script:Theirs   # the load changes only this shell
            Invoke-TestIdle
            Get-DFDesktopEnvValue -Name PIECE_DIR | Should -Be $script:Data
        }
        It 'keeps a folder you set yourself in your profile' {
            Initialize-TestTool
            Set-DFDesktopEnvValue -Name PIECE_DIR -Value $script:Theirs; Set-TestProgram 'version 2, longer'
            $Env:PIECE_DIR = 'C:\mine'
            Start-TestShell; Invoke-TestIdle
            $Env:PIECE_DIR | Should -Be 'C:\mine'
            Get-DFDesktopEnvValue -Name PIECE_DIR | Should -Be $script:Theirs
        }
        It 'does nothing with RepairAtStart = $false' {
            Initialize-TestTool
            Remove-Item $script:Themes -Recurse; Set-TestProgram 'version 2, longer'
            Mock Get-DFOutsideUpdate { throw 'looked' }
            Start-TestShell @{ RepairAtStart = $false }
            Invoke-TestIdle
            Should -Invoke Register-EngineEvent -Times 0 -Exactly
            $script:Themes | Should -Not -Exist
        }
        It 'lets only one shell repair at a time' {
            Initialize-TestTool
            Remove-Item $script:Themes -Recurse; Set-TestProgram 'version 2, longer'
            Start-TestShell
            $other = Open-DFRepairLock
            try { Invoke-TestIdle; $script:Themes | Should -Not -Exist } finally { $other.Dispose() }
            Start-TestShell; Invoke-TestIdle
            "$script:Themes/one.theme" | Should -Exist
        }
        It 'waits for the next shell when the program is seconds old: its update may still be running' {
            Initialize-TestTool
            Remove-Item $script:Themes -Recurse; Set-TestProgram 'version 2, longer'
            [IO.File]::SetCreationTimeUtc($script:Exe, [DateTime]::UtcNow)
            Start-TestShell
            Should -Invoke Register-EngineEvent -Times 0 -Exactly
            [IO.File]::SetCreationTimeUtc($script:Exe, [DateTime]::UtcNow.AddMinutes(-5))
            Start-TestShell
            Should -Invoke Register-EngineEvent -Times 1 -Exactly
        }
        It 'explains a repair that fails once, not in every shell, and Update-DFTool still tries again' {
            Initialize-TestTool
            $script:Locked = $true
            Mock Copy-Item { if ($script:Locked) { throw 'access denied' }; [IO.File]::Copy($LiteralPath, $Destination, $true) }
            Mock Start-Sleep {}
            Remove-Item $script:Themes -Recurse; Set-TestProgram 'version 2, longer'
            Start-TestShell; Invoke-TestIdle
            ($script:Said -join "`n") | Should -Match 'access denied'
            Start-TestShell; Invoke-TestIdle
            $script:Said | Should -BeNullOrEmpty
            Should -Invoke Register-EngineEvent -Times 1 -Exactly
            $script:Locked = $false
            Invoke-TestUpdate
            "$script:Themes/one.theme" | Should -Exist
        }
        It 'checks once, not in every shell, a program that is gone or has another path in each shell, as npm does' {
            Initialize-TestTool
            Remove-Item $script:Exe
            Start-TestShell; Invoke-TestIdle; Start-TestShell; Invoke-TestIdle
            Should -Invoke Register-EngineEvent -Times 1 -Exactly
            Set-TestProgram 'version 2, longer'
            Remove-Item $script:Themes -Recurse
            Start-TestShell; Invoke-TestIdle
            "$script:Themes/one.theme" | Should -Exist
        }
        It 'never stops a load, or shows an error in the prompt, when the check itself fails' {
            Initialize-TestTool
            Set-TestProgram 'version 2, longer'
            Mock Get-DFUpdateDamage { throw 'broken check' }
            { Start-TestShell; Invoke-TestIdle } | Should -Not -Throw
            (Get-DFToolStatus piece).State | Should -Be 'Active'
        }
    }
}
