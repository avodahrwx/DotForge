#Requires -Version 7.2
# Releasing tools: docs/superpowers/specs/2027-01-01-release-tools-design.md.
Set-StrictMode -Version Latest
BeforeAll {
    . "$PSScriptRoot/TestSupport.ps1"
    foreach ($f in Get-DFTestModuleFile) { . $f }
    . "$PSScriptRoot/InitializeSupport.ps1"

    $script:Xdg = 'XDG_CONFIG_HOME', 'XDG_DATA_HOME', 'XDG_STATE_HOME'
    function Set-TestManaged([string[]]$Name, [hashtable]$Field = @{}) { foreach ($tool in $Name) { Set-TestEntry $tool (@{ state = 'ready'; requestedBy = 'config' } + $Field) } }
    function Set-TestConfig([hashtable]$Config) { Set-DFTestConfig $Config; $script:DFSessionConfigured = $true }
    # Runs the command, keeps what it said, and gives "tool Result" for each row.
    function Invoke-Test([hashtable]$With = @{}, $Pipe) {
        $all = @(if ($PSBoundParameters.ContainsKey('Pipe')) { $Pipe | Reset-DFTool @With -PassThru -ToolsPath $script:Tools *>&1 } else { Reset-DFTool @With -PassThru -ToolsPath $script:Tools *>&1 })
        $script:Rows = @($all | Where-Object { $_ -is [pscustomobject] -and $_.PSObject.Properties['Result'] })
        $script:Said = @($all | Where-Object { $_ -notin $script:Rows } | ForEach-Object { "$_" }) -join "`n"
        @($script:Rows | ForEach-Object { "$($_.Tool) $($_.Result)" } | Sort-Object)
    }
    # The lines of the plan for one tool.
    function Get-Line([string]$Name) { $on = $false; @(foreach ($line in $script:Said -split "`n") { if ($line -match '^  (\S+)  +(.+)$') { $on = $Matches[1] -eq $Name; if ($on) { $Matches[2] } } elseif ($on -and $line -match '^ {6,}(\S.*)$') { $Matches[1] } else { $on = $false } }) }
    function Get-Plan([string[]]$Name) { $null = Invoke-Test @{ Name = $Name; WhatIf = $true } }
    function New-TestMade([string]$Path, [string]$Text = 'made') {
        $null = [IO.Directory]::CreateDirectory((Split-Path $Path)); [IO.File]::WriteAllText($Path, $Text); $file = ConvertTo-DFPath $Path
        [ordered]@{ type = 'deployed'; path = $file; hash = (Get-FileHash -LiteralPath $file).Hash; made = $true; stamp = Get-DFPieceStamp -Path $file }
    }
}

Describe 'Reset-DFTool' -Skip:(-not $IsWindows) {
    BeforeEach {
        Start-TestPc
        $script:DFTestProfilePath = Join-Path $script:Root 'profile.ps1'
        Mock Get-DFGroupDb { $db = [System.Collections.Specialized.OrderedDictionary]::new([System.StringComparer]::OrdinalIgnoreCase); $db['set'] = [pscustomobject]@{ Description = ''; Tools = @('plain', 'other', 'gone') }; $db }
        Mock Get-DFSystemEnvValue { }; Mock Get-DFSystemPathValue { '' }
        Set-DFUserPathValue -Value "$script:Pc\bin"
        # Most PCs here have the XDG folders in the Windows account; the tests about leaving take them out.
        foreach ($name in $script:Xdg) { Set-DFDesktopEnvValue -Name $name -Value ([Environment]::GetEnvironmentVariable($name)) }
    }
    AfterEach { $script:DFSessionConfigured = $false; foreach ($name in $script:Xdg + 'Path') { Remove-DFDesktopEnvValue -Name $name }; Stop-TestPc }

    Context 'which tools' {
        It 'the same list, typed, as an argument, piped as text or as objects, and with a group' {
            Set-TestManaged plain, other
            $ways = @(
                { Invoke-Test @{ Name = 'plain', 'other'; WhatIf = $true } }, { Invoke-Test @{ WhatIf = $true } @('plain', 'other') }, { Invoke-Test @{ WhatIf = $true } @([pscustomobject]@{ Name = 'plain'; Managed = $false }, [pscustomobject]@{ Name = 'other' }) }
                { Invoke-Test @{ Name = '+managed'; WhatIf = $true } }, { Invoke-Test @{ Name = 'PLAIN', 'plain', 'other', '+managed'; WhatIf = $true } }, { Invoke-Test @{ WhatIf = $true } @('plain', 'other' | ForEach-Object { [pscustomobject]@{ PSTypeName = 'DotForge.ToolStatus'; Name = $_ } }) }
            )
            foreach ($way in $ways) { & $way | Should -BeNullOrEmpty; (Get-Line plain).Count + (Get-Line other).Count | Should -Be 2; $script:Said | Should -Match 'nothing to undo' }
        }
        It 'an empty list releases nothing, and no name at all is an error' {
            Set-TestManaged plain
            Invoke-Test @{ Name = @(); WhatIf = $true } | Should -BeNullOrEmpty; $script:Said | Should -Be "DotForge: there's nothing to release."
            Invoke-Test @{ WhatIf = $true } @() | Should -BeNullOrEmpty; $script:Said | Should -Be "DotForge: there's nothing to release."
            { Reset-DFTool -WhatIf -ErrorAction Stop } | Should -Throw '*say which tools to release: Reset-DFTool bat, or Reset-DFTool +managed for all of them*'
        }
        It '+managed with nothing managed' { Invoke-Test @{ Name = '+managed'; WhatIf = $true } | Should -BeNullOrEmpty; $script:Said | Should -Be "DotForge: there's nothing to release." }
        It 'a file isn''t a tool' { { Get-Item $script:Pc | Reset-DFTool -WhatIf } | Should -Throw '*nothing was released*' }
        It 'an unknown name is said, and the others go on' { Set-TestManaged plain; Invoke-Test @{ Name = 'plian', 'plain'; WhatIf = $true } | Should -BeNullOrEmpty; $script:Said | Should -Match "doesn't know plian\. Did you mean 'plain'\?"; Get-Line plain | Should -Be 'nothing to undo' }
        It 'not managed: <Title>' -ForEach @(
            @{ Title = 'never'; Entry = $null; Text = "isn't managed by DotForge. Nothing to release" }
            @{ Title = 'skipped'; Entry = @{ state = 'skipped' }; Text = "isn't managed by DotForge. Nothing to release" }
            @{ Title = 'released'; Entry = @{ state = 'released'; released = @{ at = '2027-01-01T12:00:00Z' } }; Text = 'you released it on 2027-01-01. Nothing to release' }
            @{ Title = 'a setup that failed'; Entry = @{ state = 'not-set-up'; problem = @{ step = 'x'; reason = 'y' } }; Text = "isn't managed by DotForge. Nothing to release" }
        ) {
            if ($Entry) { Set-TestEntry plain $Entry }
            Invoke-Test @{ Name = 'plain'; WhatIf = $true } | Should -Be 'plain NotManaged'; Get-Line plain | Should -Be $Text; $script:Rows.Detail | Should -Be $Text
            $script:Said | Should -Not -Match 'No software|saved|stays loaded'
        }
        It 'one that only loads because your config asks for it' {
            Set-TestConfig @{ Tools = @('plain') }; Invoke-Test @{ Name = 'plain'; WhatIf = $true } | Should -Be 'plain NotManaged'
            Get-Line plain | Should -Be "isn't managed by DotForge. Nothing to release. It loads because your config asks for it: take it out of Tools to stop that"
        }
        It 'waiting for another installation counts as managed' { Set-TestEntry plain @{ state = 'needs-adoption'; requestedBy = 'config' }; Get-Plan plain; Get-Line plain | Should -Be 'nothing to undo' }
        It 'managed, and this DotForge has no record of it' {
            Set-TestManaged plain; Set-TestManaged later; Invoke-Test @{ Name = '+managed'; WhatIf = $true } | Should -Be 'later Failed'
            Get-Line later | Should -Be "stays managed: this version of DotForge doesn't know it, so it can't tell what was set up"
        }
    }

    Context 'tools that need each other (R10)' {
        BeforeEach { Set-TestRecord middle @{ requires = @('base') }; Set-TestRecord outer @{ requires = @('middle') }; foreach ($name in 'middle', 'outer') { $null = New-TestProgram "bin/$name.exe" }; $script:DFToolAvailability = @{} }
        It 'one that another managed tool needs stays, and the command for both works' {
            Set-TestManaged base, needs
            Invoke-Test @{ Name = 'base'; WhatIf = $true } | Should -Be 'base Needed'
            Get-Line base | Should -Be 'stays managed, because needs needs it. To release both: Reset-DFTool base, needs'
            Invoke-Test @{ Name = 'base', 'needs'; WhatIf = $true } | Should -BeNullOrEmpty
        }
        It 'also through a tool that isn''t managed, and through several' {
            Set-TestManaged base, outer
            Invoke-Test @{ Name = 'base'; WhatIf = $true } | Should -Be 'base Needed'; Get-Line base | Should -Match 'because outer needs it\. To release both: Reset-DFTool base, outer$'
            Set-TestManaged middle; Set-TestManaged needs
            # middle stays because of outer, and then base because of middle.
            Invoke-Test @{ Name = 'base', 'middle', 'needs'; WhatIf = $true } | Should -Be 'base Needed', 'middle Needed'
            Get-Line base | Should -Match 'because middle and outer need it\. To release all three: Reset-DFTool base, middle, outer$'
            # Each after the ones that need it.
            $order = (New-DFRelease -Name '+managed' -ToolDb (Import-DFToolDb -ToolsPath $script:Tools) -ToolsPath $script:Tools).Order; $order | Should -HaveCount 4; $order[-1] | Should -Be 'base'
            $order.IndexOf('outer') | Should -BeLessThan $order.IndexOf('middle')
        }
        It 'not one that needs it and isn''t on this PC anymore' { Set-TestManaged base, needs; Remove-Item "$script:Pc\bin\needs.exe"; $script:DFToolAvailability = @{}; Invoke-Test @{ Name = 'base'; WhatIf = $true } | Should -BeNullOrEmpty }
        It 'one that is only found with a package manager needs it; any other package doesn''t' {
            Set-TestManaged scoop; Set-TestManaged plain @{ source = 'scoop' }; Invoke-Test @{ Name = 'scoop'; WhatIf = $true } | Should -BeNullOrEmpty
            Set-TestManaged plain @{ source = 'scoop'; needs = @('scoop') }; Invoke-Test @{ Name = 'scoop'; WhatIf = $true } | Should -Be 'scoop Needed'
        }
        It 'an unmanaged one that your config asks for won''t load anymore' {
            Set-TestManaged base; Set-TestConfig @{ Tools = @('needs') }; Get-Plan base
            $script:Said | Should -Match "needs won't load anymore either, because it needs base\."
        }
        It 'the last one that fills a role another tool requires stays; with a second one it doesn''t' {
            Set-TestRecord asks @{ requires = @('role:js-runtime') }; foreach ($name in 'run1', 'run2') { Set-TestRecord $name @{ roles = @{ 'js-runtime' = @{} } } }
            foreach ($name in 'asks', 'run1', 'run2') { $null = New-TestProgram "bin/$name.exe" }; $script:DFToolAvailability = @{}; Set-TestManaged asks, run1
            Invoke-Test @{ Name = 'run1'; WhatIf = $true } | Should -Be 'run1 Needed'; Get-Line run1 | Should -Match 'because asks needs it'
            Set-TestManaged run2; Invoke-Test @{ Name = 'run1'; WhatIf = $true } | Should -BeNullOrEmpty
            Invoke-Test @{ Name = 'run1', 'run2'; WhatIf = $true } | Should -HaveCount 1
        }
        It 'two that need each other are released together' {
            Set-TestRecord ping @{ requires = @('pong') }; Set-TestRecord pong @{ requires = @('ping') }; foreach ($name in 'ping', 'pong') { $null = New-TestProgram "bin/$name.exe" }; $script:DFToolAvailability = @{}
            Set-TestManaged ping, pong; Invoke-Test @{ Name = 'ping', 'pong'; WhatIf = $true } | Should -BeNullOrEmpty; Invoke-Test @{ Name = 'ping'; WhatIf = $true } | Should -Be 'ping Needed'
        }
    }

    Context 'the plan' {
        It 'a tool whose settings need a line: says so, and gives both' {
            $folder = ConvertTo-DFPath "$Env:XDG_CONFIG_HOME/files"; $null = New-Item -ItemType Directory -Force $folder
            Set-TestManaged files @{ locations = @{ INIT_FILES = @{ path = $folder; how = 'variable' } } }
            Get-Plan files
            Get-Line files | Should -Be "your settings stay in $(Format-DFHomePath $folder), and files needs a line to find them (below)"
            $value = Format-DFProfilePath -Path $folder
            $script:Said | Should -Match ([regex]::Escape(@"
  Without DotForge, files doesn't know where your settings are.
  To keep using them, add this to your PowerShell profile:

    `$Env:INIT_FILES = $value

  For programs you don't start from PowerShell, run this once instead:

    [Environment]::SetEnvironmentVariable('INIT_FILES', $value, 'User')
"@.Replace("`r", '')))
            $script:Said | Should -Match 'No software will be removed\. Your own files stay where they are\.\nWhat is loaded in this shell stays loaded\.'
        }
        It 'what is undone, and what stays with its reason' {
            $made = New-TestMade "$Env:XDG_CONFIG_HOME/plain/a.txt"; $edited = New-TestMade "$Env:XDG_CONFIG_HOME/plain/b.txt"; [IO.File]::WriteAllText($edited['path'], 'mine')
            $many = @(foreach ($n in 1..5) { $note = New-TestMade "$Env:XDG_CONFIG_HOME/plain/specs/$n.yaml"; $note.Remove('made'); $note.Remove('stamp'); $note })
            Set-TestManaged plain @{ artifacts = @($made, $edited) + $many }
            Get-Plan plain
            $at = Format-DFHomePath (Split-Path $made['path'])
            Get-Line plain | Should -Be "undo   $at\a.txt", "stays  $at\b.txt: you changed it", "stays  5 files in $at\specs: DotForge didn't note who made them"
        }
        It 'a file of yours that DotForge only found isn''t named' { $note = New-TestMade "$Env:XDG_CONFIG_HOME/plain/a.txt"; $note['made'] = $false; $note.Remove('stamp'); Set-TestManaged plain @{ artifacts = @($note) }; Get-Plan plain; Get-Line plain | Should -Be 'nothing to undo' }
        It 'what its setup did, in the record''s words, and not what that took' {
            $null = New-TestProgram 'bin/does.exe'; $script:DFToolAvailability = @{}; $setup = @{ changes = @(); installChanges = @('turns off what another tool has (cat with bat). Needs administrator rights') }
            @{ name = 'does'; executable = 'does.exe'; xdg = @{ method = 'default' }; setup = $setup } | ConvertTo-Json -Depth 5 | Set-Content "$script:Tools/does.json"; '' | Set-Content "$script:Tools/does.setup.ps1"
            Set-TestManaged does @{ source = 'scoop'; setupAt = '2027-01-01' }; Get-Plan does
            Get-Line does | Should -Be 'stays  what its setup did, "turns off what another tool has (cat with bat)": DotForge didn''t note what was there before'
        }
        It 'default config files: where they are, in one line' {
            $file = ConvertTo-DFPath "$Env:XDG_CONFIG_HOME/plain/plain.conf"; $null = [IO.Directory]::CreateDirectory((Split-Path $file)); [IO.File]::WriteAllText($file, 'x')
            Set-TestManaged plain @{ artifacts = @(@{ type = 'seed'; path = $file; created = $true }) }; Get-Plan plain
            Get-Line plain | Should -Be "your settings stay in $(Format-DFHomePath $file)"
        }
        It 'you uninstalled the program yourself: it can be released, gets no line, and nothing says that it stays' {
            $folder = ConvertTo-DFPath "$Env:XDG_CONFIG_HOME/files"; $null = New-Item -ItemType Directory -Force $folder; Remove-Item "$script:Pc\bin\files.exe"; $script:DFToolAvailability = @{}
            Set-TestManaged files @{ locations = @{ INIT_FILES = @{ path = $folder; how = 'variable' } } }; Invoke-Test @{ Name = 'files'; WhatIf = $true } | Should -BeNullOrEmpty
            Get-Line files | Should -Be "isn't installed anymore. Your settings stay in $(Format-DFHomePath $folder)"; $script:Said | Should -Not -Match 'SetEnvironmentVariable|\$Env:INIT'
        }
        It 'what your config still asks for: <Title>' -ForEach @(
            @{ Title = 'by name'; Config = @{ Tools = @('plain') }; Text = "Your config still asks for plain (in Tools). It won't load, and new shells will say so." }
            @{ Title = 'two through a group, one of them released'; Config = @{ Tools = @('+set') }; Text = "Your config still asks for plain (+set). It won't load, and new shells will say so." }
            @{ Title = 'not through +managed'; Config = @{ Tools = @('+managed') }; Text = '' }, @{ Title = 'nothing'; Config = @{ Tools = @('other') }; Text = '' }
        ) { Set-TestManaged plain; Set-TestConfig $Config; Get-Plan plain; if ($Text) { $script:Said | Should -Match ([regex]::Escape($Text)) } else { $script:Said | Should -Not -Match 'still asks' } }
        It 'a config that can''t be read doesn''t keep you from leaving' {
            Set-TestManaged plain; $file = Get-DFConfigFilePath; $null = [IO.Directory]::CreateDirectory((Split-Path $file)); [IO.File]::WriteAllText($file, '@{ Tools = ')
            Invoke-Test @{ Name = 'plain'; WhatIf = $true } | Should -BeNullOrEmpty; $script:Said | Should -Match "There is a mistake in your config, so DotForge can't tell whether it still asks for this tool\."
        }
        It 'more than one that your config asks for: <Title>' -ForEach @(
            @{ Title = 'both'; Names = 'plain', 'other'; Text = 'asks for both (+set). They' }, @{ Title = 'all three'; Names = 'plain', 'other', 'gone'; Text = 'asks for all three (+set). They' }
            @{ Title = 'some'; Names = 'plain', 'other', 'files'; Text = 'asks for other and plain (+set). They' }
        ) { Set-TestManaged $Names; Set-TestConfig @{ Tools = @('+set') }; Get-Plan $Names; $script:Said | Should -Match ([regex]::Escape($Text)) }
        It 'many tools with nothing to undo are one paragraph, and each is named' {
            $names = 'plain', 'other', 'gone', 'needs', 'base', 'data', 'files'; Set-TestManaged $names; Get-Plan $names
            $script:Said -match '(?s)Nothing to undo: (.+?)\n\n' | Should -BeTrue; $listed = ($Matches[1] -replace '\s+', ' ') -split ', '; $listed | Sort-Object | Should -Be ('base', 'data', 'files', 'needs', 'other', 'plain')
            Get-Line gone | Should -Be "isn't installed anymore"
        }
        It 'many tools that aren''t managed are counted' {
            $names = 1..10 | ForEach-Object { Set-TestRecord "more$_"; "more$_" }; Set-TestManaged plain; Invoke-Test @{ Name = @('plain') + $names; WhatIf = $true } | Should -HaveCount 10
            $script:Said | Should -Match "10 tools aren't managed by DotForge, so there's nothing to release for them\."; $script:Said | Should -Not -Match 'more4'
        }
        It 'what changes at once for other programs is said' {
            $gone = Join-Path $script:Root 'no-such-folder'; Set-DFDesktopEnvValue -Name INIT_FILES -Value $gone
            try { Set-TestManaged files @{ artifacts = @(@{ type = 'desktopVariable'; name = 'INIT_FILES'; value = $gone }) }; Get-Plan files } finally { Remove-DFDesktopEnvValue -Name INIT_FILES }
            Get-Line files | Should -Be 'undo   INIT_FILES in your Windows account'
            $script:Said | Should -Match "Programs you start afterwards, from PowerShell or not, don't get INIT_FILES from your Windows account anymore\."
        }
        It 'leaving DotForge: the XDG folders too, once; not while something stays managed, because your shells go on starting it' {
            foreach ($name in $script:Xdg) { Remove-DFDesktopEnvValue -Name $name }
            Set-TestRecord plain @{ xdg = @{ method = 'default'; without = @{ '${XDG_CONFIG_HOME}/plain' = @{ looks = @('${XDG_CONFIG_HOME}/plain') } } } }
            $null = New-Item -ItemType Directory -Force "$Env:XDG_CONFIG_HOME/plain"; Set-TestManaged plain, other
            Get-Plan '+managed'; @($script:Said -split "`n" -match '^ +\$Env:XDG_CONFIG_HOME = ').Count | Should -Be 1; Get-Line plain | Should -Match 'needs a line'
            $script:Said | Should -Match "You need those lines once your profile doesn't start DotForge anymore"
            Get-Plan plain; $script:Said | Should -Not -Match 'XDG_CONFIG_HOME'
        }
    }

    Context 'the page (R13)' {
        BeforeEach { $script:Home_ = Get-DFNativeRoot -Name HOME; $null = New-Item -ItemType Directory -Force $script:Home_; $script:Day = Get-Date -Format 'yyyy-MM-dd'; Get-ChildItem $script:Home_ -Filter 'dotforge-released-*' | Remove-Item }
        AfterEach { Get-ChildItem $script:Home_ -Filter 'dotforge-released-*' | Remove-Item }
        It 'says where it would be, and takes a new name when there is one' {
            Set-TestManaged plain; Set-TestConfig @{ Tools = @('plain') }
            Get-Plan plain; $script:Said | Should -Match ([regex]::Escape("The instructions are also saved when you release it: $(Format-DFHomePath (ConvertTo-DFPath "$script:Home_/dotforge-released-$script:Day.md"))"))
            $null = New-Item -ItemType File "$script:Home_/dotforge-released-$script:Day.md"
            Get-Plan plain; $script:Said | Should -Match "dotforge-released-$script:Day-2\.md"
        }
        It 'none when there is nothing to keep' { Set-TestManaged plain; Get-Plan plain; $script:Said | Should -Not -Match 'saved' }
    }

    Context 'an earlier run that was cut off' {
        It 'whose end can take a package manager: not released, with the command' {
            Set-TestEntry plain @{ state = 'not-set-up'; problem = @{ step = ''; reason = 'it was interrupted' }; undo = @{ run = 'x'; process = ''; before = @{ state = 'ready' }; steps = @(); installed = @{ manager = 'scoop'; source = 'scoop'; id = 'plain'; done = $true } } }
            Set-TestManaged other; Invoke-Test @{ Name = 'plain', 'other'; WhatIf = $true } | Should -Be 'plain Failed'
            Get-Line plain | Should -Be 'stays as it is: installing it was cut off earlier, and putting that back can uninstall it. First run Install-DFTool plain'
            Get-Line other | Should -Be 'nothing to undo'
        }
        It 'any other is put back first; the preview counts on that and changes nothing' {
            Set-TestEntry plain @{ state = 'not-set-up'; problem = @{ step = ''; reason = 'it was interrupted' }; undo = @{ run = 'x'; process = ''; before = @{ state = 'ready'; requestedBy = 'config' }; steps = @() } }
            Invoke-Test @{ Name = '+managed'; WhatIf = $true } | Should -BeNullOrEmpty
            Get-Line plain | Should -Be 'first  an earlier setup was cut off, and is put back'; (Get-TestEntry plain)['state'] | Should -Be 'not-set-up'
        }
        It 'another window is working on it' {
            Mock Test-DFSetupBusy { $true }
            Set-TestEntry plain @{ state = 'not-set-up'; undo = @{ run = 'x'; process = 'y'; before = @{ state = 'ready' }; steps = @() } }
            Invoke-Test @{ Name = 'plain'; WhatIf = $true } | Should -Be 'plain Failed'; Get-Line plain | Should -Be "stays as it is: another window is setting it up now. Try again when that's done"
        }
    }

    It '-WhatIf changes nothing: no file, variable, Path, note or page' {
        $made = New-TestMade "$Env:XDG_CONFIG_HOME/plain/a.txt"; Set-TestManaged plain @{ artifacts = @($made) }; Set-TestManaged files, base, needs; Set-TestConfig @{ Tools = @('+set', 'files') }
        $null = New-Item -ItemType Directory -Force "$Env:XDG_CONFIG_HOME/files"
        $look = { (Get-TestTree); (Get-ChildItem Env: | ForEach-Object { "$($_.Name)=$($_.Value)" }) -join "`n"; Get-DFUserPathValue; @(Get-ChildItem (Get-DFNativeRoot -Name HOME) -Filter 'dotforge-released-*' -ErrorAction Ignore).Count; (Get-Command -CommandType Function, Alias).Count }
        $before = & $look
        Get-Plan '+managed'
        & $look | Should -Be $before
    }
    It 'says when the record can''t be read, and changes nothing' {
        Mock Get-DFMachineRecordState { [pscustomobject]@{ Tools = $null } }; Mock Get-DFMachineRecordError { 'tools.json can''t be read' }
        { Reset-DFTool plain -WhatIf -ToolsPath $script:Tools -ErrorAction Stop } | Should -Throw '*tools.json can''t be read. Nothing was released*'
    }
}
