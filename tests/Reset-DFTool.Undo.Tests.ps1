#Requires -Version 7.2
# Undoing each kind of change, a step that fails, and a release that is cut off: R4 and R6 in docs/superpowers/specs/2027-01-01-release-tools-design.md.
Set-StrictMode -Version Latest
BeforeDiscovery {
    # What the tool "full" has, in the order a release undoes it.
    $script:Kinds = 'gpg.format', 'user.signingkey', 'core.pager', 'include.path', 'theme.conf', 'state.json', 'FULL_DESK', 'folder', 'commands'
    $script:Stops = @(for ($n = 1; $n -le $script:Kinds.Count; $n++) { foreach ($after in $false, $true) { @{ At = $n; After = $after; Title = "$(if ($after) { 'after' } else { 'before' }) $($script:Kinds[$n - 1])" } } })
}
BeforeAll {
    . "$PSScriptRoot/TestSupport.ps1"
    foreach ($f in Get-DFTestModuleFile) { . $f }
    . "$PSScriptRoot/InitializeSupport.ps1"
    . "$PSScriptRoot/ReleaseSupport.ps1"
}

Describe 'What a release undoes, and how it is put back' -Skip:(-not $IsWindows) {
    BeforeEach { Start-TestRelease }
    AfterEach { Stop-TestRelease }

    Context 'a change of every kind' {
        BeforeEach { if (-not $script:CanLinkFiles) { Set-ItResult -Skipped -Because 'Windows allows no links to files here (Developer Mode)'; return }; Set-TestFull; $script:Before = Get-TestState; $script:Back = '' }
        It 'is undone, and everything of yours stays' {
            Invoke-Test full | Should -Be 'full Released'
            (Get-Content $script:Settings -Raw) | Should -Be "# mine`n[user]`n`tname = Me`n`tsigningkey = K1`n[include]`n`tpath = C:/mine`n"
            Test-Path "$Env:XDG_CONFIG_HOME/full/theme.conf" | Should -BeFalse; Test-Path "$Env:XDG_CONFIG_HOME/full" | Should -BeTrue
            Test-Path "$Env:XDG_DATA_HOME/full/state.json" | Should -BeFalse; Get-Content "$script:Pc/old/state.json" | Should -Be 'state'
            Get-DFDesktopEnvValue -Name FULL_DESK | Should -BeNullOrEmpty; Get-DFUserPathValue | Should -Be "$script:Pc\a;$script:Pc\b"
            "$($script:Switched.cat) $($script:Switched.ls)" | Should -Be 'True False'
            @((Get-TestEntry full).Keys | Sort-Object) -join ',' | Should -Be 'released,state'; Test-Path (Get-DFSetupBackupFolder -Tool full) | Should -BeFalse
            Should -Invoke Send-DFEnvironmentChange -Times 1 -Exactly
        }
        It 'a failure <Title>: everything is back, and it stays managed' -ForEach $script:Stops {
            Stop-TestRun $At -After:$After
            Invoke-Test full | Should -Be 'full Failed'
            Assert-TestBack $script:Before
            $script:After | Should -Match "full wasn't released: couldn't undo .+: broken\.\nIt's managed as before\."; $script:After | Should -Not -Match '1 tool released'; Get-TestPage | Should -BeNullOrEmpty
        }
        It 'cut off <Title>: put back by <Command>' -ForEach @($n = 0; foreach ($stop in $script:Stops) { $stop + @{ Command = ('Reset-DFTool', 'Initialize-DFTool', 'Install-DFTool', 'Sync-DFTool')[$n++ % 4] } }) {
            Stop-TestRun $At -After:$After -Cut; $null = Invoke-Test full
            (Get-TestEntry full)['state'] | Should -Be 'not-set-up'
            (Get-DFHeldTool -Records @($script:Db['full']))['full'].Detail | Should -Be 'releasing it was cut off. Initialize-DFTool full puts it back, and Reset-DFTool full releases it'
            Set-TestConfig @{ Tools = @('full', 'plain') }; Set-TestManaged plain
            switch ($Command) {
                'Reset-DFTool' {
                    $null = Invoke-Test full @{ WhatIf = $true }; $script:Said | Should -Match 'full +first +an earlier release was cut off, and is put back'
                    $null = Invoke-Test full @{ WhatIf = $true } Initialize-DFTool; $script:Said | Should -Match 'full +first +an earlier release was cut off\. It''s put back, and then looked at again'
                    Invoke-Test plain | Should -Be 'plain Released'
                }
                'Initialize-DFTool' { $null = Invoke-Test full @{ Confirm = $false } $Command }
                'Install-DFTool' { $null = Invoke-Test full @{ UseDefaults = $true } $Command }
                'Sync-DFTool' { $script:Said = (Sync-DFTool -UseDefaults -ToolsPath $script:Tools *>&1 | ForEach-Object { "$_" }) -join "`n" }
            }
            Assert-TestBack $script:Before
            $script:Said | Should -Match 'full: an earlier release was cut off\. It is put back now, and managed as before\.'
        }
        It 'cut off after the last change, and released by the next try' {
            Stop-TestRun 9 -After -Cut; $null = Invoke-Test full; $script:At = 0
            Invoke-Test full | Should -Be 'full Released'; (Get-TestEntry full)['state'] | Should -Be 'released'; $script:Switched.cat | Should -BeTrue
        }
        It 'the note can''t be written: everything is back' {
            Stop-TestRun 0; Mock Complete-DFRelease { throw 'disk full' }; Invoke-Test full | Should -Be 'full Failed'; $script:After | Should -Match "couldn't note that it's released: disk full\."; Assert-TestBack $script:Before
        }
        It 'your git settings can''t be written: everything is back' {
            Stop-TestRun 0; [IO.File]::WriteAllText("$script:Settings.lock", ''); Invoke-Test full | Should -Be 'full Failed'; $script:After | Should -Match "couldn't undo git's gpg\.format: git couldn't write .*gitconfig"
            [IO.File]::Delete("$script:Settings.lock"); Get-TestState | Should -Be $script:Before
        }
        It 'putting back fails too: says what is missing, doesn''t load, and <Command> finishes it' -ForEach @(@{ Command = 'Reset-DFTool' }, @{ Command = 'Initialize-DFTool' }) {
            Stop-TestRun 6 -After; $script:Stuck = $true
            Mock Undo-DFReleaseStep { if ($script:Stuck -and $Step['kind'] -eq 'removed') { throw 'access denied' }; Undo-RealStep -Step $Step }
            Invoke-Test full | Should -Be 'full Failed'
            $script:After | Should -Match "Not everything could be put back\. Still missing: .*theme\.conf \(access denied\)\.\nfull isn't loaded until that's solved\. Then: Reset-DFTool full releases it, or Initialize-DFTool full puts it back\."
            $script:After | Should -Not -Match 'managed as before'
            (Get-TestEntry full)['state'] | Should -Be 'not-set-up'
            (Get-DFHeldTool -Records @($script:Db['full']))['full'].Detail | Should -Match '^releasing it failed, and not everything could be put back\.'
            # Still stuck: nothing is released on top of it.
            Invoke-Test full | Should -Be 'full Failed'; $script:Said | Should -Match "an earlier release failed, and this couldn't be put back: .*theme\.conf"
            $script:Stuck = $false; $script:At = 0
            if ($Command -eq 'Reset-DFTool') { Invoke-Test full | Should -Be 'full Released'; Test-Path "$Env:XDG_CONFIG_HOME/full/theme.conf" | Should -BeFalse }
            else { $null = Invoke-Test full @{ Confirm = $false } $Command; Assert-TestBack $script:Before }
        }
        It 'you changed it while the question was open: it stays, the release goes on, and that is said' {
            Set-TestPerson 'y' { [IO.File]::WriteAllText("$Env:XDG_CONFIG_HOME/full/theme.conf", 'mine'); Set-DFDesktopEnvValue -Name FULL_DESK -Value 'mine' }
            Invoke-Test full @{} | Should -Be 'full Released'
            Get-Content "$Env:XDG_CONFIG_HOME/full/theme.conf" | Should -Be 'mine'; Get-DFDesktopEnvValue -Name FULL_DESK | Should -Be 'mine'
            $script:After | Should -Match 'full: .*theme\.conf stays, because you changed it\.'; $script:After | Should -Match 'full: FULL_DESK in your Windows account stays, because you changed it\.'
            @((Get-TestEntry full)['released']['stayed'] | ForEach-Object { $_['why'] }) | Should -Be 'you changed it', 'you changed it'
        }
        It 'something that appeared meanwhile isn''t undone without being shown' {
            $theme = Get-Content "$Env:XDG_CONFIG_HOME/full/theme.conf" -Raw; [IO.File]::WriteAllText("$Env:XDG_CONFIG_HOME/full/theme.conf", 'mine')
            $note = (Get-TestEntry full)['artifacts'] | Where-Object { $_['type'] -eq 'deployed' }
            Set-TestPerson 'y' { $file = [IO.FileInfo]::new($note['path']); $at = $file.CreationTimeUtc; [IO.File]::WriteAllText($note['path'], $theme); [IO.File]::SetCreationTimeUtc($note['path'], $at) }.GetNewClosure()
            Invoke-Test full @{} | Should -Be 'full Released'; Test-Path $note['path'] | Should -BeTrue
        }
        It 'nothing in this shell changes' {
            $Env:FULL_DESK = 'here'
            try {
                $look = { (Get-ChildItem Env: | ForEach-Object { "$($_.Name)=$($_.Value)" }) -join "`n"; ((Get-Command -CommandType Function, Alias | Where-Object { -not $_.Source }).Name | Sort-Object) -join ','; @($script:DFSessionStatus ? $script:DFSessionStatus.Values : @() | ForEach-Object { "$($_.Name) $($_.State)" }) -join ','; (Get-PSReadLineKeyHandler -ErrorAction Ignore | Measure-Object).Count }
                $here = & $look; $null = Invoke-Test full; & $look | Should -Be $here
            } finally { Remove-Item Env:FULL_DESK }
        }
    }

    Context 'putting back beside changes of others' {
        BeforeEach { if (-not $script:CanLinkFiles) { Set-ItResult -Skipped -Because 'Windows allows no links to files here (Developer Mode)'; return }; Set-TestFull }
        It 'your git settings changed meanwhile: only DotForge''s own lines come back' {
            Stop-TestRun 5 -Cut; $null = Invoke-Test full; $script:At = 0
            & $script:Git config --global user.name 'You'; & $script:Git config --global user.signingkey 'K3'
            $null = Invoke-Test full @{ Confirm = $false } Initialize-DFTool
            $now = Get-Content $script:Settings -Raw
            foreach ($text in 'name = You', 'signingkey = K3', 'pager = full', 'format = ssh', 'path = C:/mine', 'full/theme.conf') { $now | Should -Match $text }
            $script:Said | Should -Match "Kept git's user\.signingkey, which you gave another value meanwhile"
        }
        It 'your git settings file is a link into your dotfiles: it stays one, released and put back' {
            $real = Join-Path $script:Root 'dotfiles'; [IO.File]::Move($script:Settings, $real); $null = New-Item -ItemType SymbolicLink -Path $script:Settings -Target $real; $before = Get-Content $real -Raw
            Stop-TestRun 6; Invoke-Test full | Should -Be 'full Failed'; Get-Content $real -Raw | Should -Be $before; (Get-Item $script:Settings).LinkTarget | Should -Be $real
            $script:At = 0; Invoke-Test full | Should -Be 'full Released'; Get-Content $real -Raw | Should -Not -Match 'theme\.conf'; (Get-Item $script:Settings).LinkTarget | Should -Be $real
        }
        It 'another file took the place of a removed one: it stays, and that is said' {
            Stop-TestRun 6 -Cut; $null = Invoke-Test full; $script:At = 0; [IO.File]::WriteAllText("$Env:XDG_CONFIG_HOME/full/theme.conf", 'yours')
            $null = Invoke-Test full @{ Confirm = $false } Initialize-DFTool
            Get-Content "$Env:XDG_CONFIG_HOME/full/theme.conf" | Should -Be 'yours'; $script:Said | Should -Match 'Kept .*theme\.conf, which something else wrote meanwhile'
        }
        It 'a variable with %NAMES% in it comes back as one' {
            Stop-TestRun 8; Mock Test-DFDesktopEnvExpand { $true }; $null = Invoke-Test full
            $key = Open-DFDesktopEnvKey; try { $key.GetValueKind('FULL_DESK') | Should -Be 'ExpandString' } finally { $key.Dispose() }
        }
    }
}
