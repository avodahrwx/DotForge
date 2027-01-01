#Requires -Version 7.2
# What DotForge made for a tool, and how a missing piece is found, named and put back (Install-DFTool -Redo).
BeforeAll {
    . "$PSScriptRoot/TestSupport.ps1"
    foreach ($f in Get-DFTestModuleFile) { . $f }

    function New-TestFile([string]$Path, [string]$Text = 'data') { $null = New-Item -ItemType File -Force $Path; Set-Content -LiteralPath $Path $Text }
    function Get-TestEntry { (Get-DFMachineRecordState).Tools['piece'] }
    function Invoke-TestSetup([switch]$Redo, [string]$Choice = '') { Invoke-DFToolSetupPlan -Tool $script:Tool -Plan (Get-DFToolSetupPlan -Tool $script:Tool -Choice $Choice -Redo:$Redo) }
    # Every kind of piece but a link; -Linked has the link instead of the desktop settings.
    function Initialize-TestTool([switch]$Linked) {
        $record = @{
            name = 'piece'; executable = 'piece'
            xdg = @{ method = 'env'; vars = @{ PIECE_DIR = '${XDG_DATA_HOME}/piece' }; native = @{ PIECE_DIR = @('${HOME}/.piece') } }
            setup = @{ deploy = @{ '${XDG_CONFIG_HOME}/piece/themes' = 'themes' }; seed = @{ '${XDG_CONFIG_HOME}/piece/my.conf' = 'my.conf' } }
        }
        if (-not $Linked) { $record.desktop = @('PIECE_DIR'); $record.desktopPath = @(@{ path = '${XDG_DATA_HOME}/piece/bin'; commands = @('piece') }) }
        $script:Tool = ConvertTo-DFToolRecord ($record | ConvertTo-Json -Depth 8 | ConvertFrom-Json)
        $script:Tool.folder = $script:Folder
        if ($Linked) { New-TestFile "$script:Old/data.txt" }
        (Invoke-TestSetup -Choice $(if ($Linked) { 'Follow' } else { '' })).State | Should -Be 'ready'
    }
    # The package manager replaced the program.
    function Update-TestProgram { $script:Stamp = 'new' }
}

Describe 'The pieces DotForge made for a tool' -Skip:(-not $IsWindows) {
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
        $script:Bin = ConvertTo-DFPath (Join-Path $script:Data 'bin')
        $script:Theirs = 'C:\apps\piece\data'
        $script:Stamp = 'old'
        Mock Get-DFProgramStamp { $script:Stamp }
        Mock Get-DFSystemPathValue { '' }
        Mock Send-DFEnvironmentChange {}
        Mock Write-Host {}
    }
    AfterEach {
        Remove-Item -LiteralPath (Get-DFDesktopEnvKey) -Recurse -Force -ErrorAction Ignore
        Remove-Item $script:Old -Recurse -Force -ErrorAction Ignore
        [Environment]::SetEnvironmentVariable('PIECE_DIR', $null, 'Process')
        Set-DFToolLinkState -Name piece
        Set-DFTestConfig $null; Restore-DFTestXdg
    }

    Context '-Redo puts it back' {
        It 'a file DotForge copied' {
            Initialize-TestTool
            Remove-Item "$script:Themes/one.theme"
            (Invoke-TestSetup -Redo).State | Should -Be 'ready'
            Get-Content "$script:Themes/one.theme" | Should -Be 'one'
        }
        It 'a copied file that now belongs elsewhere, and forgets the old place' {
            Initialize-TestTool
            Update-DFMachineRecord { param([hashtable]$Tools) $Tools['piece']['artifacts'] = @($Tools['piece']['artifacts']) + [ordered]@{ type = 'deployed'; path = 'C:\old version\one.theme'; hash = 'x' } }
            $null = Invoke-TestSetup -Redo
            @((Get-TestEntry)['artifacts'] | Where-Object { $_['type'] -eq 'deployed' } | ForEach-Object { $_['path'] }) | Should -Be "$script:Themes\one.theme", "$script:Themes\two.theme"
        }
        It 'a link, also when the tool made an empty folder there since' {
            Initialize-TestTool -Linked
            Remove-DFToolLink $script:Data
            (Invoke-TestSetup -Redo).State | Should -Be 'ready'
            Get-DFToolLinkTarget $script:Data | Should -Be $script:Old
            Remove-DFToolLink $script:Data; $null = New-Item -ItemType Directory "$script:Data/empty"
            (Invoke-TestSetup -Redo).State | Should -Be 'ready'
            Get-DFToolLinkTarget $script:Data | Should -Be $script:Old
            Get-Content "$script:Old/data.txt" | Should -Be 'data'
        }
        It 'the XDG folder, when the data a link leads to is gone' {
            Initialize-TestTool -Linked
            Remove-Item $script:Old -Recurse
            (Invoke-TestSetup -Redo).State | Should -Be 'ready'
            Get-DFToolLinkTarget $script:Data | Should -BeNullOrEmpty
            $Env:PIECE_DIR | Should -Be $script:Data
            (Get-TestEntry)['locations']['PIECE_DIR']['how'] | Should -Be 'variable'
        }
        It 'nothing for a tool that follows your own variable: that stays your choice' {
            Initialize-TestTool
            Update-DFMachineRecord { param([hashtable]$Tools) $Tools['piece']['choice'] = 'Follow' }
            $null = Invoke-TestSetup -Redo
            (Get-TestEntry)['choice'] | Should -Be 'Follow'
        }
        It 'a removed desktop variable and Path folder' {
            Initialize-TestTool
            Remove-DFDesktopEnvValue -Name PIECE_DIR; Set-DFUserPathValue -Value 'C:\mine'
            $null = Invoke-TestSetup -Redo
            Get-DFDesktopEnvValue -Name PIECE_DIR | Should -Be $script:Data
            Get-DFUserPathValue | Should -Be "C:\mine;$script:Bin"
        }
        It 'a desktop variable the update changed, also in a shell that started with the new value' {
            Initialize-TestTool
            Update-TestProgram
            Set-DFDesktopEnvValue -Name PIECE_DIR -Value $script:Theirs
            [Environment]::SetEnvironmentVariable('PIECE_DIR', $script:Theirs, 'Process'); $global:DFEnvState = $null
            (Get-DFSetupPlanLine -Plan (Get-DFToolSetupPlan -Tool $script:Tool -Redo)).Text | Should -Be "PIECE_DIR = $script:Data; an update changed it to $script:Theirs"
            (Invoke-TestSetup -Redo).State | Should -Be 'ready'
            Get-DFDesktopEnvValue -Name PIECE_DIR | Should -Be $script:Data
            $Env:PIECE_DIR | Should -Be $script:Data
            (Get-DFToolSetupPlan -Tool $script:Tool -Redo).Done | Should -BeTrue
        }
    }
    Context 'a -Redo that fails leaves everything as it was' {
        It 'the value an update gave a variable, and a removed Path folder' {
            Initialize-TestTool
            Update-TestProgram
            Set-DFDesktopEnvValue -Name PIECE_DIR -Value $script:Theirs; Set-DFUserPathValue -Value 'C:\mine'
            [Environment]::SetEnvironmentVariable('PIECE_DIR', $script:Theirs, 'Process'); $global:DFEnvState = $null
            $before = Get-TestEntry | ConvertTo-Json -Depth 9
            Mock Complete-DFSetupUndo { throw 'the last step failed' }
            $run = Invoke-TestSetup -Redo
            $run.Reason | Should -Be 'the last step failed'
            $run.Report.Undone | Should -Be '2 desktop settings'
            Get-DFDesktopEnvValue -Name PIECE_DIR | Should -Be $script:Theirs
            Get-DFUserPathValue | Should -Be 'C:\mine'
            $Env:PIECE_DIR | Should -Be $script:Theirs
            Get-TestEntry | ConvertTo-Json -Depth 9 | Should -Be $before
        }
        It 'a link whose data is gone' {
            Initialize-TestTool -Linked
            Remove-Item $script:Old -Recurse
            $before = Get-TestEntry | ConvertTo-Json -Depth 9
            Mock Complete-DFSetupUndo { throw 'the last step failed' }
            (Invoke-TestSetup -Redo).Report.Left | Should -BeNullOrEmpty
            Get-DFToolLinkTarget $script:Data | Should -Be $script:Old
            Test-Path $script:Old | Should -BeFalse
            # The link is a new one, so its date is another. It's still DotForge's.
            $stamp = '"stamp": "made [^"]+"'
            (Get-TestEntry | ConvertTo-Json -Depth 9) -replace $stamp | Should -Be ($before -replace $stamp)
            Get-DFPieceOrigin -Artifact @((Get-TestEntry)['artifacts'] | Where-Object { $_['type'] -eq 'link' })[0] | Should -Be 'Made'
        }
        It 'a setting that can''t be put back yet is tried again by the next run' {
            Initialize-TestTool
            Update-TestProgram
            Set-DFDesktopEnvValue -Name PIECE_DIR -Value $script:Theirs
            Mock Complete-DFSetupUndo { throw 'the last step failed' }
            Mock Remove-DFDesktopEnvVariable { throw 'access denied' }
            (Invoke-TestSetup -Redo).Report.Left | Should -Match 'access denied'
            (Get-TestEntry)['undo'] | Should -Not -BeNullOrEmpty
            (Get-TestEntry)['restore']['PIECE_DIR'] | Should -Be $script:Theirs
        }
    }

    Context 'what is listed as missing' {
        It 'nothing, for a tool that is as it was set up' {
            Initialize-TestTool
            Get-DFMissingPiece -Tool $script:Tool -Entry (Get-TestEntry) | Should -BeNullOrEmpty
        }
        It 'never what is yours: a starting config you deleted, a copy you edited, a link you pointed elsewhere' {
            Initialize-TestTool
            Remove-Item "$Env:XDG_CONFIG_HOME/piece/my.conf"; Set-Content "$script:Themes/one.theme" 'my colors'
            Get-DFMissingPiece -Tool $script:Tool -Entry (Get-TestEntry) | Should -BeNullOrEmpty
            $link = @{ artifacts = @(@{ type = 'link'; path = $script:Data; target = $script:Old; made = $true }) }
            $elsewhere = Join-Path $TestDrive 'elsewhere'; $null = New-Item -ItemType Directory $elsewhere
            $null = New-DFToolLink -Path $script:Data -Target $elsewhere
            Get-DFMissingPiece -Tool $script:Tool -Entry $link | Should -BeNullOrEmpty
            $never = @{ artifacts = @(@{ type = 'link'; path = "$script:Data-2"; target = $script:Old; made = $false }) }
            Get-DFMissingPiece -Tool $script:Tool -Entry $never | Should -BeNullOrEmpty
        }
        It 'a file you deleted only when it was DotForge''s: <Case>' -ForEach @(@{ Case = 'made'; Found = $false; Older = $false; Missing = 1 }, @{ Case = 'yours, and there before'; Found = $true; Older = $false; Missing = 0 }, @{ Case = 'an older note doesn''t say'; Found = $false; Older = $true; Missing = 1 }) {
            if ($Found) { New-TestFile "$script:Themes/one.theme" 'one' }
            Initialize-TestTool
            if ($Older) { Update-DFMachineRecord { param([hashtable]$Tools) foreach ($artifact in $Tools['piece']['artifacts']) { $artifact.Remove('made'); $artifact.Remove('stamp') } } }
            Remove-Item "$script:Themes/one.theme"
            @(Get-DFMissingPiece -Tool $script:Tool -Entry (Get-TestEntry)) | Should -HaveCount $Missing
        }
        It 'never what you told DotForge to leave alone' {
            Initialize-TestTool
            Remove-Item $script:Themes -Recurse; Remove-DFDesktopEnvValue -Name PIECE_DIR; Set-DFUserPathValue -Value ''
            Set-DFTestConfig @{ SkipSetup = @('piece'); DesktopConfig = $false }
            Get-DFMissingPiece -Tool $script:Tool -Entry (Get-TestEntry) | Should -BeNullOrEmpty
        }
        It 'not what is on a drive that can''t be reached' {
            $free = [char[]](90..68) | Where-Object { -not (Test-Path "${_}:\") } | Select-Object -First 1
            $entry = @{ artifacts = @(@{ type = 'deployed'; path = "${free}:\themes\one.theme" }, @{ type = 'link'; path = "${free}:\data"; target = $script:Old; made = $true }) }
            Get-DFMissingPiece -Tool $script:Tool -Entry $entry | Should -BeNullOrEmpty
        }
    }

    Context 'an update''s doing, or yours' {
        It 'is yours while the program is the same: -Redo keeps a variable you changed' {
            Initialize-TestTool
            Set-DFDesktopEnvValue -Name PIECE_DIR -Value 'C:\mine'
            $entry = Get-TestEntry
            (Get-DFMissingPiece -Tool $script:Tool -Entry $entry).Problem | Should -Be 'changed'
            Get-DFUpdateDamage -Tool $script:Tool -Entry $entry | Should -BeNullOrEmpty
            $null = Invoke-TestSetup -Redo
            Get-DFDesktopEnvValue -Name PIECE_DIR | Should -Be 'C:\mine'
        }
        It 'is yours when the record saw it before the update' {
            Initialize-TestTool
            Remove-DFDesktopEnvValue -Name PIECE_DIR; Remove-Item "$script:Themes/one.theme"
            Update-DFMachineRecord { param([hashtable]$Tools) Set-DFEntrySeen -Entry $Tools['piece'] -Tool $script:Tool }
            Update-TestProgram
            Get-DFUpdateDamage -Tool $script:Tool -Entry (Get-TestEntry) | Should -BeNullOrEmpty
            Remove-Item "$script:Themes/two.theme"
            (Get-DFUpdateDamage -Tool $script:Tool -Entry (Get-TestEntry)).Key | Should -Be "$script:Themes\two.theme"
        }
        It 'is yours when this shell has a third value' {
            Initialize-TestTool
            Update-TestProgram
            Set-DFDesktopEnvValue -Name PIECE_DIR -Value $script:Theirs
            [Environment]::SetEnvironmentVariable('PIECE_DIR', 'C:\from my profile', 'Process')
            Get-DFUpdateDamage -Tool $script:Tool -Entry (Get-TestEntry) | Should -BeNullOrEmpty
        }
        It 'keeps the older record until the damage is put back' {
            Initialize-TestTool
            Update-TestProgram
            Remove-Item "$script:Themes/one.theme"
            Update-DFMachineRecord { param([hashtable]$Tools) Set-DFEntrySeen -Entry $Tools['piece'] -Tool $script:Tool }
            (Get-TestEntry)['seen']['program'] | Should -Be 'old'
            $null = Invoke-TestSetup -Redo
            (Get-TestEntry)['seen']['program'] | Should -Be 'new'
        }
        It 'can''t be told without a record of the program, so it counts as yours' {
            Initialize-TestTool
            Update-DFMachineRecord { param([hashtable]$Tools) $Tools['piece'].Remove('seen') }
            Update-TestProgram
            Set-DFDesktopEnvValue -Name PIECE_DIR -Value $script:Theirs
            Get-DFUpdateDamage -Tool $script:Tool -Entry (Get-TestEntry) | Should -BeNullOrEmpty
        }
    }

    Context 'the status' {
        BeforeEach {
            function Get-TestNote { @(Get-DFToolStatusNote -Tool $script:Tool -Status ([pscustomobject]@{ State = 'Active'; RequestedBy = 'config' })) }
        }
        It 'says nothing for a tool that is as it was set up' { Initialize-TestTool; Get-TestNote | Should -BeNullOrEmpty }
        It 'names one file, and counts several' {
            Initialize-TestTool
            Remove-Item "$script:Themes/one.theme"
            Get-TestNote | Should -Be "$script:Themes\one.theme is gone; Install-DFTool piece -Redo puts it back"
            Remove-Item "$script:Themes/two.theme"
            Get-TestNote | Should -Be "2 of piece's files in $script:Themes are gone; Install-DFTool piece -Redo puts them back"
        }
        It 'names a link that is gone, and one whose place holds files' {
            Initialize-TestTool -Linked
            Get-TestNote | Should -Be "linked $script:Data to your existing $script:Old"
            Remove-DFToolLink $script:Data
            Get-TestNote | Should -Be "the link $script:Data to your $script:Old is gone; Install-DFTool piece -Redo puts it back"
            New-TestFile "$script:Data/new.txt"
            Get-TestNote | Should -Match 'holds files now.+rename it, then Install-DFTool piece -Redo'
        }
        It 'names a variable once, and says so when an update changed it' {
            Initialize-TestTool
            Set-DFDesktopEnvValue -Name PIECE_DIR -Value $script:Theirs
            Get-TestNote | Should -Contain "desktop apps see PIECE_DIR = $script:Theirs"
            Update-TestProgram
            Get-TestNote | Should -Be "an update changed PIECE_DIR for desktop apps to $script:Theirs; Install-DFTool piece -Redo puts DotForge's value back"
        }
    }
}

Describe 'Get-DFProgramStamp' -Skip:(-not $IsWindows) {
    It 'changes with the date or the size of the program a shim starts, and is empty without a program' {
        $folder = Join-Path $TestDrive 'shims'; $program = Join-Path $TestDrive 'app' 'stampy.exe'
        New-TestFile $program 'one'; New-TestFile "$folder/stampy.exe" 'shim'; Set-Content "$folder/stampy.shim" "path = `"$program`""
        $path = $Env:PATH; $tool = [pscustomobject]@{ executable = 'stampy' }
        try {
            $Env:PATH = "$folder;$path"
            $day = [DateTime]::new(1980, 1, 1, 0, 0, 0, [DateTimeKind]::Utc); [IO.File]::SetLastWriteTimeUtc($program, $day)
            $first = Get-DFProgramStamp -Tool $tool
            Set-Content $program 'longer'; [IO.File]::SetLastWriteTimeUtc($program, $day)
            $second = Get-DFProgramStamp -Tool $tool
            [IO.File]::SetLastWriteTimeUtc($program, $day.AddDays(1))
            @($first, $second, (Get-DFProgramStamp -Tool $tool) | Select-Object -Unique).Count | Should -Be 3
        } finally { $Env:PATH = $path }
        Get-DFProgramStamp -Tool ([pscustomobject]@{ executable = 'no-such-program' }) | Should -BeNullOrEmpty
    }
}
