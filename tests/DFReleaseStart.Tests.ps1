#Requires -Version 7.2
# What DotForge starts in each shell, and the line that does it without DotForge: R18 in docs/superpowers/specs/2027-01-01-release-tools-design.md.
Set-StrictMode -Version Latest
BeforeAll {
    . "$PSScriptRoot/TestSupport.ps1"
    foreach ($f in Get-DFTestModuleFile) { . $f }
    . "$PSScriptRoot/InitializeSupport.ps1"
    . "$PSScriptRoot/ReleaseSupport.ps1"

    # A managed tool whose program is here, and that the config asks for.
    function New-TestStarted([string]$Name, [hashtable]$Field) { Set-TestRecord $Name $Field; $null = New-TestProgram "bin/$Name.exe"; $script:DFToolAvailability = @{}; Set-TestManaged $Name }
    function Get-Plan([string[]]$Name) { $null = Invoke-Test $Name @{ WhatIf = $true } }
    # The lines for the profile, as the plan shows them.
    function Get-ProfileLine { @(($script:Said -split 'add this to your PowerShell profile:\n')[1..9] -join '' -split "`n" | Where-Object { $_ -match '^ {4}\S' } | ForEach-Object { $_.Trim() }) }
}

Describe 'What DotForge starts in each shell, after a release' -Skip:(-not $IsWindows) {
    BeforeEach { Start-TestRelease }
    AfterEach { Stop-TestRelease }

    Context 'which tools get a line' {
        It 'one that new shells load now: the plan says so, with the line, and what no line brings back' {
            New-TestStarted hook @{ start = 'hook init | iex' }; Set-TestConfig @{ Tools = @('hook') }; Get-Plan hook
            $script:Said | Should -Match '(?m)^  hook  DotForge starts it in each shell, and your profile can do that instead \(below\)$'
            $script:Said | Should -Match "  DotForge starts hook in each shell\.\n  To keep that, add this to your PowerShell profile:\n\n    hook init \| iex\n"
            $script:Said | Should -Match "stays loaded\. New shells won't have what DotForge adds for it, such as aliases, keys, completions and themes\."
        }
        It 'not one that new shells don''t load: <Title>' -ForEach @(
            @{ Title = 'nobody asks for it'; Config = @{ Tools = @('plain') } }
            @{ Title = 'the config has a mistake'; Config = @{ Tools = 5 } }
            @{ Title = 'it''s left out'; Config = @{ Tools = @('hook'); ExcludeTools = @('hook') } }
        ) {
            New-TestStarted hook @{ start = 'hook init | iex' }; Set-TestConfig $Config; Get-Plan hook
            $script:Said | Should -Not -Match 'hook init|in each shell|New shells won''t'
        }
        It 'a line that goes with a role: only for the tool that fills it' {
            foreach ($name in 'one', 'two') { New-TestStarted $name @{ roles = @{ prompt = @{ priority = $(if ($name -eq 'one') { 9 } else { 5 }); start = "$name init | iex" } } } }
            Set-TestConfig @{ Tools = @('one', 'two') }; Get-Plan one, two; Get-ProfileLine | Should -Be 'one init | iex'
            Set-TestConfig @{ Tools = @('one', 'two'); Defaults = @{ prompt = 'two' } }; Get-Plan one, two; Get-ProfileLine | Should -Be 'two init | iex'
        }
        It 'none when a tool that stays fills the role from then on' {
            foreach ($name in 'one', 'two') { New-TestStarted $name @{ roles = @{ prompt = @{ priority = $(if ($name -eq 'one') { 9 } else { 5 }); start = "$name init | iex" } } } }
            Set-TestConfig @{ Tools = @('one', 'two') }; Get-Plan one; $script:Said | Should -Not -Match 'init \| iex'
        }
        It 'none when your profile starts it already, however that is written' {
            New-TestStarted hook @{ start = 'hook init powershell | Out-String | Invoke-Expression' }; Set-TestConfig @{ Tools = @('hook') }
            foreach ($mine in 'Invoke-Expression (&hook init powershell)', 'Invoke-Expression (& "hook.exe" init pwsh)', 'if ($x) { hook init pwsh | iex }') { [IO.File]::WriteAllText($script:DFTestProfilePath, $mine); Get-Plan hook; $script:Said | Should -Not -Match 'in each shell, and' -Because $mine }
            foreach ($mine in '# hook init powershell | iex', 'hook initialize', 'my-hook init x', 'hook status') { [IO.File]::WriteAllText($script:DFTestProfilePath, $mine); Get-Plan hook; Get-ProfileLine | Should -HaveCount 1 -Because $mine }
        }
        It 'a line with two steps: both have to be in your profile' {
            New-TestStarted hook @{ start = "Import-Module Hook; Set-Hook -Chord 'Ctrl+r'" }; Set-TestConfig @{ Tools = @('hook') }
            foreach ($mine in 'Import-Module Hook', 'Set-Hook -Chord Ctrl+r', "Import-Module Hook`nSet-Hook -Chord 'Ctrl+t'") { [IO.File]::WriteAllText($script:DFTestProfilePath, $mine); Get-Plan hook; Get-ProfileLine | Should -HaveCount 1 -Because $mine }
            [IO.File]::WriteAllText($script:DFTestProfilePath, "Import-Module Hook`n  Set-Hook -Chord Ctrl+r"); Get-Plan hook; $script:Said | Should -Not -Match 'in each shell, and'
        }
        It 'none for one that isn''t on this PC anymore' {
            New-TestStarted hook @{ start = 'hook init | iex' }; Set-TestConfig @{ Tools = @('hook') }; Remove-Item "$script:Pc\bin\hook.exe"; $script:DFToolAvailability = @{}
            Get-Plan hook; $script:Said | Should -Not -Match 'hook init'
        }
    }

    Context 'the line' {
        It 'names your file when there is one, which then counts as yours; otherwise the next line' {
            $start = @(@{ ifFile = '${XDG_CONFIG_HOME}/hook/*.omp.*'; line = 'hook init --config {file} | iex' }, @{ line = 'hook init | iex' })
            New-TestStarted hook @{ start = $start }; Set-TestConfig @{ Tools = @('hook') }; Get-Plan hook; Get-ProfileLine | Should -Be 'hook init | iex'
            $mine = ConvertTo-DFPath "$Env:XDG_CONFIG_HOME/hook/it's mine.omp.json"; $null = [IO.Directory]::CreateDirectory((Split-Path $mine)); [IO.File]::WriteAllText($mine, 'x')
            Get-Plan hook; Get-ProfileLine | Should -Be "hook init --config $(Format-DFProfilePath -Path $mine) | iex"; $script:Said | Should -Match ([regex]::Escape("your settings stay in $(Format-DFHomePath $mine)"))
        }
        It 'comes after what it builds on: folders first, then in the order in which DotForge starts them' {
            New-TestStarted wraps @{ start = 'wraps init | iex'; after = @('shows') }; New-TestStarted shows @{ start = 'shows init | iex' }; New-TestStarted zfar @{ start = 'zfar init | iex'; after = @('wraps') }
            $far = Split-Path (New-TestProgram 'far/zfar.exe'); Remove-Item "$script:Pc\bin\zfar.exe"; $Env:Path += ";$far"; $script:DFToolAvailability = @{}
            Set-TestConfig @{ Tools = @('wraps', 'zfar', 'shows') }; Get-Plan wraps, zfar, shows
            $lines = Get-ProfileLine; $lines | Should -HaveCount 4; $lines[0] | Should -Match '^\$Env:Path \+= '; $lines[1..3] | Should -Be 'shows init | iex', 'wraps init | iex', 'zfar init | iex'
            $script:Said | Should -Match "PowerShell finds zfar only through DotForge\.\n  DotForge starts shows, wraps and zfar in each shell\.\n  To keep that, add"
        }
        It 'says what PowerShell finds with it: what you installed with a package manager, not the manager' {
            New-TestStarted hook @{ start = 'hook init | iex' }; Set-TestConfig @{ Tools = @('hook') }
            Mock Get-DFReleaseAccess { New-DFFolderItem -Tool hook -Manager hook -What 'what you installed with hook' -Start 'hook init | iex' }
            Get-Plan hook
            $script:Said | Should -Match 'hook  PowerShell finds what you installed with hook through DotForge, and needs a line to go on doing that \(below\)'
            $script:Said | Should -Match 'PowerShell finds what you installed with hook only through DotForge\.\n  DotForge starts hook in each shell\.'
            Get-ProfileLine | Should -Be 'hook init | iex'
        }
        It 'loads the package manager that a program is only found with' {
            $scoop = Get-Content "$script:Tools/scoop.json" -Raw | ConvertFrom-Json -AsHashtable; $scoop['start'] = 'scoop hook | iex'; $scoop | ConvertTo-Json -Depth 9 | Set-Content "$script:Tools/scoop.json"
            New-DFFolderItem -Tool x -Manager scoop -What x -Start 'scoop hook | iex' | ForEach-Object { "$($_.Kind)|$($_.Line)|$($_.Text)" } | Should -Be 'loads|scoop hook | iex|'
            (New-DFFolderItem -Tool x -Manager scoop -What x).Text | Should -Match '^PowerShell only finds x after scoop has loaded'
        }
    }

    Context 'afterwards' {
        BeforeEach {
            $script:Folder = ConvertTo-DFPath "$Env:XDG_CONFIG_HOME/files"; $null = New-Item -ItemType Directory -Force $script:Folder
            New-TestStarted hook @{ start = 'hook init | iex' }; Set-TestManaged files @{ locations = @{ INIT_FILES = @{ path = $script:Folder; how = 'variable' } } }; Set-TestConfig @{ Tools = @('hook', 'files') }
            $script:Line = "`$Env:INIT_FILES = $(Format-DFProfilePath -Path $script:Folder)"; $script:DFSessionToolsPath = $script:Tools
        }
        It 'the result names both reasons, and promises nothing else' {
            $null = Invoke-Test hook, files; $script:After | Should -Match ([regex]::Escape("To keep using files's settings and start hook in each shell, add this to your PowerShell profile:`n  $script:Line`n  hook init | iex`n"))
            (Get-Content (Get-TestPage).FullName -Raw) | Should -Match "New shells won't have what DotForge adds for them, such as aliases, keys, completions and themes\."
        }
        It 'the status has the line, until your profile has it' {
            $null = Invoke-Test hook; (Get-DFToolStatus hook).DetailItems | Should -Contain 'to use it without DotForge, your PowerShell profile needs: hook init | iex'
            [IO.File]::WriteAllText($script:DFTestProfilePath, 'Invoke-Expression (&hook init)'); (Get-DFToolStatus hook).DetailItems -join '|' | Should -Not -Match 'your PowerShell profile needs'
        }
        It 'the status has the command for your Windows account, and neither once the variable is there' {
            $null = Invoke-Test files; $items = (Get-DFToolStatus files).DetailItems
            $items | Should -Contain "to use it without DotForge, your PowerShell profile needs: $script:Line"; $items -join '|' | Should -Match "for programs you don't start from PowerShell, run this once: \[Environment\]::SetEnvironmentVariable\('INIT_FILES'"
            Set-DFDesktopEnvValue -Name INIT_FILES -Value $script:Folder; try { (Get-DFToolStatus files).DetailItems -join '|' | Should -Not -Match 'profile needs|run this once' } finally { Remove-DFDesktopEnvValue -Name INIT_FILES }
        }
        It 'the status has what no line can do' {
            Mock Get-DFReleaseAccess { New-DFAccessItem -Tool files -Kind copy -Path 'C:\x' -Text 'files only looks at C:\x' }; $null = Invoke-Test files
            (Get-DFToolStatus files).DetailItems | Should -Contain 'files only looks at C:\x.'
        }
    }

    It 'Commands in the config can''t reach a released tool anymore: the plan says so' {
        Set-TestRecord full @{ commandSwitch = @{ status = @('status'); on = @('enable'); off = @('disable') } }; $null = New-TestProgram 'bin/full.exe'; $script:DFToolAvailability = @{}; Set-TestManaged full
        Mock Get-DFCommandSwitchState { }; Set-TestConfig @{ Tools = @('plain'); Commands = @{ cat = 'powershell' } }; Get-Plan full
        $script:Said | Should -Match "Commands in your config can't turn full's commands on or off anymore\. They stay as they are\."
        Set-TestConfig @{ Tools = @('plain') }; Get-Plan full; $script:Said | Should -Not -Match 'Commands in your config'
    }
    It 'stopped with Ctrl+C: other windows don''t take it for still being released' {
        $made = New-TestMade "$Env:XDG_CONFIG_HOME/plain/a.txt"; Set-TestManaged plain @{ artifacts = @($made) }
        # What Ctrl+C and an error have in common: the run ends without its own catch, and only a finally still runs.
        Mock Invoke-DFReleaseRun { Start-DFReleaseUndo -Name plain; throw 'stopped' }
        { Invoke-Test plain } | Should -Throw 'stopped'
        (Get-TestEntry plain)['undo']['release'] | Should -BeTrue; Test-DFSetupBusy -Undo (Get-TestEntry plain)['undo'] | Should -BeFalse
    }
}

Describe 'start in the tool records' {
    BeforeDiscovery {
        $script:Lines = foreach ($file in Get-ChildItem "$PSScriptRoot/../Tools" -Filter *.json) {
            $raw = Get-Content $file.FullName -Raw; if ($raw -notmatch '"start"') { continue }
            $tool = $raw | ConvertFrom-Json -AsHashtable
            foreach ($entry in @($tool['start']) + @(if ($tool['roles']) { $tool['roles'].Values | ForEach-Object { $_['start'] } }) | Where-Object { $_ }) {
                @{ Tool = $tool['name']; Executable = $tool['executable']; Type = "$($tool['type'])"; Line = $(if ($entry -is [string]) { $entry } else { $entry['line'] }) }
            }
        }
    }
    It '<Tool>: starts that tool, and PowerShell can read it: <Line>' -ForEach $script:Lines {
        $errors = $null; $null = [System.Management.Automation.Language.Parser]::ParseInput($Line.Replace('{file}', '"$HOME\x"'), [ref]$null, [ref]$errors); $errors | Should -BeNullOrEmpty
        $words = $Line -split '[ ;]'; $(if ($Type -eq 'module') { $words[1] } else { "$($words[0]).exe" }) | Should -Be $Executable
    }
}
