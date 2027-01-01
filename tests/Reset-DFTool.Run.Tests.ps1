#Requires -Version 7.2
# Releasing for real: the question, two windows, shared files, the result and the page.
# R6, R8, R13 and R14 in docs/superpowers/specs/2027-01-01-release-tools-design.md.
Set-StrictMode -Version Latest
BeforeAll {
    . "$PSScriptRoot/TestSupport.ps1"
    foreach ($f in Get-DFTestModuleFile) { . $f }
    . "$PSScriptRoot/InitializeSupport.ps1"
    . "$PSScriptRoot/ReleaseSupport.ps1"
}

Describe 'Reset-DFTool, for real' -Skip:(-not $IsWindows) {
    BeforeEach { Start-TestRelease }
    AfterEach { Stop-TestRelease }

    Context 'the question' {
        It 'one for the whole list; Enter and no release nothing' {
            Set-TestManaged plain, other; Set-TestPerson 'n'; $before = Get-TestTree
            Invoke-Test plain, other @{} | Should -BeNullOrEmpty
            $script:Asked | Should -Be 'Release other and plain? [n]'; $script:After | Should -Match 'Nothing was released\.'; Get-TestTree | Should -Be $before
        }
        It 'yes releases them, and the note is all that is left' {
            Set-TestManaged plain, other @{ source = 'scoop'; package = 'x'; program = @{ path = 'x' } }; Set-TestPerson 'y'
            Invoke-Test plain, other @{} | Should -Be 'plain Released', 'other Released'; $script:Asked | Should -HaveCount 1
            foreach ($name in 'plain', 'other') { @((Get-TestEntry $name).Keys | Sort-Object) -join ',' | Should -Be 'released,state'; (Get-TestEntry $name)['state'] | Should -Be 'released' }
            $script:After | Should -Match '2 tools released: other, plain\.'; $script:After | Should -Match 'To adopt one again: +Initialize-DFTool plain'; Get-TestPage | Should -BeNullOrEmpty
        }
        It 'nobody to answer: an error, and nothing changes' {
            Set-TestManaged plain; { Reset-DFTool plain -ToolsPath $script:Tools -ErrorAction Stop } | Should -Throw '*nothing was released, because nobody can answer*'; (Get-TestEntry plain)['state'] | Should -Be 'ready'
        }
        It 'none when there is nothing to release, or with -Confirm:$false' {
            Set-TestPerson 'n'; Invoke-Test plain @{} | Should -Be 'plain NotManaged'; Set-TestManaged plain; Invoke-Test plain | Should -Be 'plain Released'; $script:Asked | Should -BeNullOrEmpty
        }
        It 'again: nothing to release' { Set-TestManaged plain; $null = Invoke-Test plain; Invoke-Test plain | Should -Be 'plain NotManaged'; $script:Said | Should -Match 'you released it on' }
        It 'more than eight are counted' {
            $names = 1..9 | ForEach-Object { "t$_" }; foreach ($name in $names) { Set-TestRecord $name; $null = New-TestProgram "bin/$name.exe" }; $script:DFToolAvailability = @{}; Set-TestManaged $names; Set-TestPerson 'y'
            Invoke-Test $names @{} | Should -HaveCount 9; $script:Asked | Should -Be 'Release these 9 tools? [n]'; $script:After | Should -Match '9 tools released\.'
        }
    }

    Context 'two windows at once' {
        It 'the other one is setting it up since the plan: this one leaves it alone' {
            Set-TestManaged plain, other
            Set-TestPerson 'y' { Set-TestEntry plain @{ state = 'not-set-up'; undo = @{ run = 'x'; process = 'other'; before = @{ state = 'ready' }; steps = @() } }; Mock Test-DFSetupBusy { $true } }
            $made = New-TestMade "$Env:XDG_CONFIG_HOME/plain/a.txt"; Set-TestManaged plain @{ artifacts = @($made) }
            Invoke-Test plain, other @{} | Should -Be 'plain Failed', 'other Released'
            $script:After | Should -Match "plain wasn't released: another shell is setting it up; try again when that is done\."
            (Get-TestEntry plain)['undo']['run'] | Should -Be 'x'; Test-Path $made['path'] | Should -BeTrue
        }
        It 'the other one released or uninstalled it since the plan' {
            Set-TestManaged plain; Set-TestPerson 'y' { Update-DFMachineRecord { param([hashtable]$Tools) Set-DFEntryReleased -Entry $Tools['plain'] } }
            Invoke-Test plain @{} | Should -Be 'plain Failed'; $script:After | Should -Match 'another window changed it meanwhile\. Get-DFToolStatus plain shows what it is now\.'; (Get-TestEntry plain)['state'] | Should -Be 'released'
        }
        It 'the other one is releasing it: <Command> leaves it alone and says why' -ForEach @(@{ Command = 'Initialize-DFTool'; With = @{ Confirm = $false } }, @{ Command = 'Install-DFTool'; With = @{ UseDefaults = $true } }, @{ Command = 'Reset-DFTool'; With = @{ Confirm = $false } }) {
            Mock Test-DFSetupBusy { $true }; $entry = @{ state = 'not-set-up'; undo = @{ run = 'x'; process = 'other'; release = $true; before = @{ state = 'ready' }; steps = @() } }
            Set-TestEntry files $entry; $null = Invoke-Test files $With $Command
            $script:Said | Should -Match 'another (shell|window) is releasing it'; (Get-TestEntry files)['undo']['run'] | Should -Be 'x'
        }
    }

    Context 'something that two tools use (R14)' {
        BeforeEach {
            $script:Shared = New-TestMade "$Env:XDG_CONFIG_HOME/shared/a.txt"
            $found = [ordered]@{ type = 'deployed'; path = $script:Shared['path']; hash = $script:Shared['hash']; made = $false }
            Set-TestManaged plain @{ artifacts = @($script:Shared) }; Set-TestManaged other @{ artifacts = @($found) }
        }
        It 'both are released: it goes with the last one, and nobody is told that it stays' {
            Invoke-Test plain, other | Should -Be 'plain Released', 'other Released'; Test-Path $script:Shared['path'] | Should -BeFalse
            $script:Said | Should -Not -Match 'stays, because|uses it too'; foreach ($name in 'plain', 'other') { (Get-TestEntry $name)['released'].Contains('stayed') | Should -BeFalse }
        }
        It 'one stays managed: it stays too, as that tool''s, and keeps its maker' {
            Invoke-Test plain | Should -Be 'plain Released'; Test-Path $script:Shared['path'] | Should -BeTrue
            $note = @((Get-TestEntry other)['artifacts']); $note | Should -HaveCount 1; $note[0]['made'] | Should -BeTrue; Get-DFPieceOrigin -Artifact $note[0] | Should -Be 'Made'
            Invoke-Test other | Should -Be 'other Released'; Test-Path $script:Shared['path'] | Should -BeFalse
        }
        It 'the last one fails: it''s back, and that tool''s' {
            Stop-TestRun 1 -After; Invoke-Test plain, other | Should -Be 'plain Released', 'other Failed'
            Test-Path $script:Shared['path'] | Should -BeTrue; Get-DFPieceOrigin -Artifact @((Get-TestEntry other)['artifacts'])[0] | Should -Be 'Made'
        }
        It 'the first one fails: the other goes on, and it stays for the one that is managed' {
            $own = New-TestMade "$Env:XDG_CONFIG_HOME/plain/b.txt"; Set-TestManaged plain @{ artifacts = @($script:Shared, $own) }
            Stop-TestRun 1; Invoke-Test plain, other | Should -Be 'plain Failed', 'other Released'
            Test-Path $script:Shared['path'] | Should -BeTrue; Get-DFPieceOrigin -Artifact @((Get-TestEntry plain)['artifacts'])[0] | Should -Be 'Made'
        }
    }

    Context 'a tool that another one needs' {
        It 'both: the one that needs the other goes first' { Set-TestManaged base, needs; Invoke-Test base, needs | Should -Be 'base Released', 'needs Released' }
        It 'that one fails: the other stays managed too, and the rest goes on' {
            $made = New-TestMade "$Env:XDG_CONFIG_HOME/needs/a.txt"; Set-TestManaged base, plain; Set-TestManaged needs @{ artifacts = @($made) }; Stop-TestRun 1
            Invoke-Test base, needs, plain | Should -Be 'base Needed', 'needs Failed', 'plain Released'
            (Get-TestEntry base)['state'] | Should -Be 'ready'; $script:After | Should -Match "base stays managed too, because needs needs it and wasn't released\."; $script:After | Should -Match '1 tool released: plain\.'
        }
    }

    Context 'the result and the page (R13)' {
        BeforeEach {
            $script:Folder = ConvertTo-DFPath "$Env:XDG_CONFIG_HOME/files"; $null = New-Item -ItemType Directory -Force $script:Folder; [IO.File]::WriteAllText("$script:Folder/cfg", 'SECRET-IN-A-FILE')
            Set-TestManaged files @{ locations = @{ INIT_FILES = @{ path = $script:Folder; how = 'variable' } } }
            $script:Line = "`$Env:INIT_FILES = $(Format-DFProfilePath -Path $script:Folder)"
            function Get-Page { Get-Content (Get-TestPage | Select-Object -First 1).FullName -Raw }
        }
        It 'the line for your profile, where the page is, and what you can do' {
            Set-TestConfig @{ Tools = @('files') }; $null = Invoke-Test files
            $page = Format-DFHomePath (ConvertTo-DFPath "$script:Home_/dotforge-released-$script:Day.md")
            $script:After | Should -Match ([regex]::Escape("1 tool released: files.`n`nTo keep using files's settings, add this to your PowerShell profile:`n  $script:Line`n"))
            $script:After | Should -Match ([regex]::Escape("Saved for you to read: $page")); $script:After | Should -Match 'To see it per tool: +Get-DFToolStatus -Released'
            $script:After | Should -Match 'To adopt it again: +Initialize-DFTool files'; $script:After | Should -Match "To stop asking for it: +take 'files' out of Tools in "
            $script:Rows[0].Lines | Should -Be $script:Line
        }
        It 'asked for through a group: ExcludeTools' { Set-TestManaged plain, other; Set-TestConfig @{ Tools = @('+set', 'other') }; $null = Invoke-Test plain, other; $script:After | Should -Match "To stop asking for them: +add 'other', 'plain' to ExcludeTools in " }
        It 'reads as Markdown, with its parts in order' {
            $odd = New-TestMade "$Env:XDG_CONFIG_HOME/files/_a_*b[1].txt".Replace('*', '+'); [IO.File]::WriteAllText($odd['path'], 'SECRET-MINE')
            Update-DFMachineRecord { param([hashtable]$Tools) $Tools['files']['artifacts'] = @($odd) }; Set-TestConfig @{ Tools = @('files') }; $null = Invoke-Test files
            $html = (ConvertFrom-Markdown -InputObject (Get-Page)).Html
            [regex]::Matches($html, '<h2[^>]*>(.+?)</h2>') | ForEach-Object { [Net.WebUtility]::HtmlDecode($_.Groups[1].Value) } | Should -Be 'Released tools', 'Your settings and data', 'What DotForge changed and left in place', 'For your PowerShell profile', 'For programs you don''t start from PowerShell', 'What else is left'
            $html | Should -Not -Match '<em>|<strong>|<a '
            $html | Should -Match ([regex]::Escape("<code>$([Net.WebUtility]::HtmlEncode((Format-DFHomePath $odd['path'])))</code>. It stays, because you changed it."))
            @([regex]::Matches($html, '(?s)<code class="language-powershell">(.+?)\n</code>') | ForEach-Object { [Net.WebUtility]::HtmlDecode($_.Groups[1].Value) })[1] | Should -Be $script:Line
            Get-Page | Should -Not -Match 'SECRET'
        }
        It 'several files and a git line that stay: each with how to undo it, and only paths set as code' {
            $made = @(foreach ($n in 1..4) { $note = New-TestMade "$Env:XDG_CONFIG_HOME/files/my specs/$n.yaml"; $note.Remove('made'); $note.Remove('stamp'); $note })
            $line = [ordered]@{ type = 'gitInclude'; path = $made[0]['path'] }; [IO.File]::WriteAllText($script:Settings, "[include]`n`tpath = $($made[0]['path'].Replace('\', '/'))`n")
            Update-DFMachineRecord { param([hashtable]$Tools) $Tools['files']['artifacts'] = @($line) + $made }; $null = Invoke-Test files; $page = Get-Page
            $at = Format-DFHomePath (Split-Path $made[0]['path'])
            $page | Should -Match ([regex]::Escape("- files: the line for ``$at\1.yaml`` in your git settings. It stays, because DotForge didn't note who made it."))
            $page | Should -Match ([regex]::Escape("- files: 4 files in ``$at``. They stay, because DotForge didn't note who made them."))
            @([regex]::Matches($page, "Remove-Item -LiteralPath '.+?\d\.yaml'")).Count | Should -Be 4; $page | Should -Match 'git config .*--unset-all include\.path'; $page | Should -Not -Match "`n`n`n"
        }
        It 'its profile block works in a fresh PowerShell' {
            $null = Invoke-Test files; $block = [regex]::Match((Get-Page), '(?s)## For your PowerShell profile.+?```powershell\n(.+?)\n```').Groups[1].Value
            & ([Environment]::ProcessPath) -NoProfile -NonInteractive -Command "$block; `$Env:INIT_FILES" | Should -Be $script:Folder
        }
        It 'never goes over a file of yours' {
            $mine = "$script:Home_/dotforge-released-$script:Day.md"; [IO.File]::WriteAllText($mine, 'mine'); $null = Invoke-Test files
            Get-Content $mine | Should -Be 'mine'; $script:After | Should -Match "dotforge-released-$script:Day-2\.md"; Test-Path "$script:Home_/dotforge-released-$script:Day-2.md" | Should -BeTrue
        }
        It 'another window takes the name in the same moment' {
            $script:Names = [System.Collections.Generic.Queue[string]]::new([string[]]@("$script:Home_/dotforge-released-plan.md", "$script:Home_/dotforge-released-a.md", "$script:Home_/dotforge-released-b.md")); Mock Get-DFReleasePagePath { $script:Names.Dequeue() }
            [IO.File]::WriteAllText("$script:Home_/dotforge-released-a.md", 'theirs'); $null = Invoke-Test files
            Get-Content "$script:Home_/dotforge-released-a.md" | Should -Be 'theirs'; $script:After | Should -Match 'dotforge-released-b\.md'
        }
        It 'can''t be saved: it''s released all the same, and everything is on the screen and in the status' {
            Mock Get-DFReleasePagePath { "$script:Pc\none\page.md" }; Invoke-Test files | Should -Be 'files Released'
            $script:After | Should -Match "the instructions couldn't be saved to "; $script:After | Should -Match ([regex]::Escape("[Environment]::SetEnvironmentVariable('INIT_FILES'")); $script:After | Should -Not -Match 'Saved for you'
            $script:DFSessionToolsPath = $script:Tools; $status = Get-DFToolStatus -Released; $status.DetailItems | Should -Contain "to use it without DotForge, your PowerShell profile needs: $script:Line"; $status.DetailItems | Should -Contain "your settings and data stay in $(Format-DFHomePath $script:Folder)"
        }
        It 'no name is free: says so in whole sentences' {
            Mock Get-DFReleasePagePath { '' }; $null = Invoke-Test files; $script:After | Should -Match "couldn't be saved: there are too many of them already\. The release itself is done\."
        }
        It 'the status says what stayed and why' {
            $made = New-TestMade "$Env:XDG_CONFIG_HOME/plain/a.txt"; [IO.File]::WriteAllText($made['path'], 'mine'); Set-TestManaged plain @{ artifacts = @($made) }; $null = Invoke-Test plain
            $script:DFSessionToolsPath = $script:Tools; (Get-DFToolStatus plain).DetailItems | Should -Contain "$(Format-DFHomePath $made['path']) stayed: you changed it"
        }
        It 'leaving DotForge: the XDG folders are in the page, and not when one tool stays' {
            foreach ($name in 'XDG_CONFIG_HOME', 'XDG_DATA_HOME', 'XDG_STATE_HOME') { Remove-DFDesktopEnvValue -Name $name }
            $null = Invoke-Test files; Get-Page | Should -Match '\$Env:XDG_CONFIG_HOME = '
            Get-TestPage | Remove-Item; $made = New-TestMade "$Env:XDG_CONFIG_HOME/plain/a.txt"; Set-TestManaged files @{ locations = @{ INIT_FILES = @{ path = $script:Folder; how = 'variable' } } }; Set-TestManaged plain @{ artifacts = @($made) }
            Stop-TestRun 1; Invoke-Test files, plain | Should -Be 'files Released', 'plain Failed'; Get-Page | Should -Not -Match 'XDG_CONFIG_HOME ='
        }
    }

    It 'can''t install or uninstall anything, even by mistake' {
        Mock Invoke-DFReleaseRun { Invoke-DFManagerCommand -Operation remove -Manager ([pscustomobject]@{ name = 'm' }) -Argv 'm', 'x' }
        ${function:Invoke-DFManagerCommand} | Should -Not -BeNullOrEmpty
        Mock Invoke-DFManagerCommand { if (Test-DFLocalOnly) { throw 'refused' }; $script:Started++ }
        Set-TestManaged plain; { Invoke-Test plain } | Should -Throw 'refused'
    }
    It 'a tool put back after -Redo''s link step failed is still DotForge''s own' {
        Start-DFSetupRun; $tool = ConvertTo-DFToolRecord ('{ "name": "data", "executable": "data.exe" }' | ConvertFrom-Json)
        $target = ConvertTo-DFPath "$script:Pc/target"; $null = [IO.Directory]::CreateDirectory($target); $link = ConvertTo-DFPath "$script:Pc/link"; $null = New-Item -ItemType Junction -Path $link -Target $target
        Set-TestManaged data @{ artifacts = @([ordered]@{ type = 'link'; path = $link; target = $target; key = 'X'; made = $true; stamp = Get-DFPieceStamp -Path $link -Link }) }
        Start-DFSetupUndo -Tool $tool; Add-DFSetupUndoStep -Name data -Step ([ordered]@{ kind = 'unlink'; path = $link; target = $target; made = $true }); Remove-DFToolLink -Path $link
        $null = Invoke-DFSetupUndo -Tool data -Step x -Reason y
        Get-DFPieceOrigin -Artifact @((Get-TestEntry data)['artifacts'])[0] | Should -Be 'Made'
    }
}
