BeforeAll {
    . "$PSScriptRoot/TestSupport.ps1"
    foreach ($f in Get-DFTestModuleFile) { . $f }

    # Tools that fight over names: a listing tool, a second one, a pager with cat, and a coreutils.
    function New-FakeTools {
        $script:Tools = Join-Path $TestDrive 'tools'
        $script:Bin = Join-Path $TestDrive 'bin'
        $null = New-Item -ItemType Directory -Force -Path $script:Tools, $script:Bin
        foreach ($name in 'one', 'two', 'pagr', 'unix', 'sort', 'cat', 'rm', 'dfonlyhere') { Set-Content (Join-Path $script:Bin "$name.exe") 'x'; Set-Content (Join-Path $script:Bin "$name.cmd") '@echo off' }
        $write = { param($Name, $Json) Set-Content (Join-Path $script:Tools "$Name.json") $Json }
        & $write one '{ "name": "one", "executable": "one.exe", "roles": { "listing": { "priority": 20, "flags": { "long": ["-l"], "all": ["-a"], "tree": ["-t"] } } } }'
        & $write two '{ "name": "two", "executable": "two.exe", "roles": { "listing": { "priority": 10, "flags": { "long": ["--long"], "all": ["--all"], "tree": ["--tree"] } } } }'
        & $write pagr '{ "name": "pagr", "executable": "pagr.exe", "aliases": { "cat": { "command": "pagr", "args": ["-p"] } } }'
        & $write unix '{ "name": "unix", "executable": "unix.exe", "roles": { "coreutils": { "priority": 5, "aliases": { "touch": { "command": "touch.exe" }, "la": { "command": "ls.exe", "args": ["-A"], "ifFree": true } }, "typed": { "cat": "Get-Content", "sort": "Sort-Object", "rm": "Remove-Item" } } } }'
    }
    function Start-Fake([hashtable]$Commands, [string[]]$Tools = @('one', 'two', 'pagr', 'unix')) {
        $said = Start-DFTestSession -Config @{ Tools = $Tools; Commands = $Commands } -ToolsPath $script:Tools 3>&1
        $script:Warned += @($said | Where-Object { $_ -is [System.Management.Automation.WarningRecord] } | ForEach-Object Message)
    }
}

Describe 'Commands in the config' {
    BeforeEach {
        Reset-DFTestSession; Set-DFTestXdg; New-FakeTools
        $script:savedPath = $Env:PATH
        $Env:PATH = $script:Bin + [IO.Path]::PathSeparator + $Env:PATH
        $script:Warned = @()
        Mock Get-DFCoreutilsShadowSet { @() }
        # A console's line reader, which DotForge wraps.
        function global:PSConsoleHostReadLine { 'line' }
    }
    AfterEach {
        $Env:PATH = $script:savedPath
        foreach ($name in 'ls', 'la', 'll', 'tree', 'cat', 'touch', 'PSConsoleHostReadLine', '__DFQuote') { Remove-DFTestGlobal $name }
        Set-Alias ls Get-ChildItem -Scope Global -Force; Set-Alias cat Get-Content -Scope Global -Force
        Restore-DFTestXdg; Set-DFTestConfig $null
    }

    It 'changes nothing without the setting' {
        Start-Fake $null
        (Get-DFCommandChoice ls, cat, sort).Runs | Should -Be 'one', 'pagr', 'unix'
        (Get-DFCommandChoice cat).Others | Should -Be 'unix, powershell'
        (Get-DFCommandChoice cat).Why | Should -Be "DotForge's order"
        $script:Warned | Should -BeNullOrEmpty
    }
    It 'gives an alias to a tool that lost its role, and only that alias' {
        Start-Fake @{ tree = 'two' }
        (Get-DFCommandChoice tree, ls).Runs | Should -Be 'two', 'one'
        whence tree | Should -Be 'two --tree'
        (Get-DFCommandChoice tree).Why | Should -Be 'Commands'
    }
    It 'gives cat to a coreutils in the typed line, and leaves scripts PowerShell''s' {
        Start-Fake @{ cat = 'unix' }
        (Get-DFCommandChoice cat).Runs | Should -Be 'unix'
        (Get-Alias cat -Scope Global).Definition | Should -Be 'Get-Content'
        Convert-DFTypedLine 'cat a.txt' | Should -BeLike '*cat.exe*'
    }
    It 'gives a name back to PowerShell' {
        Start-Fake @{ ls = 'powershell'; cat = 'powershell'; sort = 'powershell' }
        (Get-DFCommandChoice ls, cat, sort).Runs | Should -Be 'powershell', 'powershell', 'powershell'
        Convert-DFTypedLine 'cat a | sort' | Should -Be 'cat a | sort'
        Convert-DFTypedLine 'rm a' | Should -BeLike '*rm.exe*'
        (Get-DFCommandChoice la).Runs | Should -Be 'one'
    }
    It 'gives a name to DotForge itself' {
        Start-Fake @{ touch = 'dotforge'; la = 'dotforge' }
        (Get-Alias touch -Scope Global).Definition | Should -Be 'New-DFFile'
        (Get-DFCommandChoice touch, la).Runs | Should -Be 'dotforge', 'dotforge'
    }
    It 'gives a name its other owner only fills in when it is free (ifFree)' {
        Start-Fake @{ la = 'unix' }
        whence la | Should -Be 'ls.exe -A'
    }
    It 'beats a function you defined, only with the setting' {
        function global:tree { 'mine' }
        Start-Fake @{ tree = 'two' }
        (Get-DFCommandChoice tree).Runs | Should -Be 'two'
    }
    It 'puts the normal order back when the line is gone' {
        Start-Fake @{ sort = 'powershell' }
        Reset-DFTestSession
        Start-Fake $null
        (Get-DFCommandChoice sort).Runs | Should -Be 'unix'
    }
    It 'warns, once, and keeps the normal order: <Text>' -ForEach @(
        @{ Name = 'cat'; Owner = 'nobody'; Text = "Commands gives 'cat' to 'nobody', which isn't in Tools. It could go to: pagr, unix, powershell." }
        @{ Name = 'cat'; Owner = 'one'; Text = "Commands gives 'cat' to 'one', which doesn't have it. It could go to: pagr, unix, powershell." }
        @{ Name = 'la'; Owner = 'powershell'; Text = "Commands gives 'la' to 'powershell', which doesn't have it. It could go to: one, two, unix, dotforge." }
        @{ Name = 'dfnope'; Owner = 'one'; Text = "Commands names 'dfnope', and neither PowerShell nor any tool in Tools has that command." }
    ) {
        Start-Fake @{ $Name = $Owner }
        Start-Fake @{ $Name = $Owner }
        @($script:Warned | Where-Object { $_ -like '*Commands*' }) | Should -Be "DotForge: $Text"
        if ($Name -eq 'cat') { (Get-DFCommandChoice cat).Runs | Should -Be 'pagr' }
    }
    It 'says when the tool isn''t installed' {
        Set-Content (Join-Path $script:Tools 'gone.json') '{ "name": "gone", "executable": "df-not-there.exe", "aliases": { "tree": { "command": "gone" } } }'
        Start-Fake @{ tree = 'gone' } 'one', 'gone'
        @($script:Warned | Where-Object { $_ -like '*Commands*' }) | Should -BeLike "*to 'gone', which isn't installed. It could go to: one*"
    }
    It 'names the new setting for the old IgnoreConflicts' {
        Set-DFSessionConfig -Config @{ IgnoreConflicts = @('cat', 'ls') } -WarningVariable said 3>$null
        "$said" | Should -BeLike "*use Commands = @{ cat = 'coreutils'; ls = 'coreutils' }*"
    }

    Context 'with Microsoft''s code in the profile' {
        It 'accepts coreutils'' name though coreutils isn''t in Tools' {
            Mock Get-DFCoreutilsShadowSet { [string[]]@('cat', 'ls', 'la', 'sort') }
            Start-Fake @{ cat = 'coreutils' }
            $script:Warned | Where-Object { $_ -like '*Commands gives*' -or $_ -like '*disagree*' } | Should -BeNullOrEmpty
            Get-DFCommandPending | Should -BeNullOrEmpty
        }
        It 'says in the warning what to write in the config' {
            Mock Get-DFCoreutilsShadowSet { [string[]]@('cat', 'ls', 'la') }
            Start-Fake $null 'one', 'pagr'
            "$($script:Warned)" | Should -BeLike "*Commands = @{ cat = 'pagr'; la = 'one'; ls = 'one' }*then run Initialize-DFTool coreutils*Commands = @{ cat = 'coreutils'; la = 'coreutils'; ls = 'coreutils' }*"
        }
        It 'counts la as settled when ls is coreutils''' {
            Mock Get-DFCoreutilsShadowSet { [string[]]@('ls', 'la') }
            Start-Fake @{ ls = 'coreutils' } 'one'
            $script:Warned | Where-Object { $_ -like '*in your profile*' } | Should -BeNullOrEmpty
        }
        It 'says which names wait for a setup' {
            Mock Get-DFCoreutilsShadowSet { [string[]]@('cat', 'ls', 'la', 'sort') }
            Start-Fake @{ cat = 'pagr'; sort = 'powershell'; rm = 'powershell' }
            Get-DFCommandPending | Sort-Object | Should -Be 'cat', 'sort'
            "$($script:Warned)" | Should -BeLike '*disagree about cat, sort. Run Initialize-DFTool coreutils*'
        }
        It 'says nothing about a coreutils that you released' {
            Mock Get-DFCoreutilsShadowSet { [string[]]@('cat', 'ls', 'la', 'sort') }
            Update-DFMachineRecord { param([hashtable]$Tools) $Tools['coreutils'] = @{}; Set-DFEntryReleased -Entry $Tools['coreutils'] }
            Start-Fake @{ cat = 'pagr'; sort = 'powershell' }
            Get-DFCommandPending | Should -BeNullOrEmpty; "$($script:Warned)" | Should -Not -BeLike '*coreutils*'
        }
        It 'can''t split la from ls' {
            Mock Get-DFCoreutilsShadowSet { [string[]]@('ls', 'la') }
            Start-Fake @{ ls = 'coreutils'; la = 'one' }
            "$($script:Warned)" | Should -BeLike "*la can't go to one while ls is coreutils'*"
        }
        It 'shows that the code has a name, and what to run' {
            $global:__COREUTILS__ = [System.Collections.Generic.HashSet[string]]::new([string[]]@('sort'))
            try {
                Start-Fake @{ sort = 'powershell' }
                $choice = Get-DFCommandChoice sort
                $choice.Runs | Should -Be 'coreutils'
                $choice.Why | Should -Be 'its code in your profile; run Initialize-DFTool coreutils to give it to powershell'
            } finally { Remove-Variable __COREUTILS__ -Scope Global }
        }
    }
}

Describe 'whence and which' {
    BeforeEach {
        Reset-DFTestSession; Set-DFTestXdg; New-FakeTools
        $script:savedPath = $Env:PATH
        $script:Second = Join-Path $TestDrive 'second'
        $null = New-Item -ItemType Directory -Force $script:Second
        Set-Content (Join-Path $script:Second 'dfonlyhere.cmd') '@echo off'
        Remove-Item (Join-Path $script:Bin 'dfonlyhere.exe')
        $Env:PATH = $script:Bin, $script:Second, $Env:PATH -join [IO.Path]::PathSeparator
        $script:First = Join-Path $script:Bin 'dfonlyhere.cmd'
        Set-Alias dfalias dfonlyhere -Scope Global
        function global:dffunction { 'text' }
        Mock Write-Host { }
    }
    AfterEach {
        $Env:PATH = $script:savedPath
        foreach ($name in 'dfalias', 'dffunction') { Remove-DFTestGlobal $name }
        Restore-DFTestXdg
    }

    It 'prints a program''s path, so & (which name) runs it' {
        which dfonlyhere | Should -Be $script:First
        whence dfonlyhere | Should -Be $script:First
    }
    It 'says what an alias or a function runs' {
        whence dfalias | Should -Be 'dfonlyhere'
        which dfalias | Should -Be 'dfalias: aliased to dfonlyhere'
        whence dffunction | Should -Be 'dffunction'
        which dffunction | Should -BeLike "function dffunction {*'text'*}"
        whence -f dffunction | Should -BeLike "function dffunction {*'text'*}"
    }
    It 'takes combined flags in any order' {
        $all = "dfonlyhere: aliased to x", $script:First, (Join-Path $script:Second 'dfonlyhere.cmd')
        Set-Alias dfonlyhere x -Scope Global
        try {
            whence -ca dfonlyhere | Should -Be $all
            whence -a -c dfonlyhere | Should -Be $all
            which -a dfonlyhere | Should -Be $all
            which dfonlyhere -All | Should -Be $all
            whence -pa dfonlyhere | Should -Be $all[1, 2]
            whence -p dfonlyhere | Should -Be $all[1]
        } finally { Remove-Alias dfonlyhere -Scope Global -Force }
    }
    It '-w gives one word' {
        whence -w dfalias dffunction Get-Item dfonlyhere dfnope | Should -Be 'dfalias: alias', 'dffunction: function', 'Get-Item: builtin', 'dfonlyhere: command', 'dfnope: none'
    }
    It '-v says it in a sentence, with the reason' {
        $said = whence -v dfalias
        $said[0] | Should -Be "dfalias is an alias for dfonlyhere ($script:First)"
        $said[1] | Should -Be '  why: you defined it'
    }
    It '-m takes patterns' { whence -m 'dfonlyh*' | Should -Be $script:First }
    It 'puts nothing in the pipeline for a name that doesn''t exist' {
        whence dfnope | Should -BeNullOrEmpty
        which dfnope | Should -BeNullOrEmpty
        Should -Invoke Write-Host -Times 1 -Exactly -ParameterFilter { $Object -eq 'dfnope not found' }
    }
    It 'refuses a flag it doesn''t know' {
        { $ErrorActionPreference = 'Stop'; whence -q dfalias } | Should -Throw "*doesn't know -q*"
    }
    It 'takes names from the pipeline' { 'dfonlyhere', 'dfalias' | which | Should -Be $script:First, 'dfalias: aliased to dfonlyhere' }
    It 'lists the disputed names without a name' {
        Mock Get-DFCommandChoice { 'list' }
        whence | Should -Be 'list'
    }
}

Describe 'Turning commands of Microsoft''s coreutils on and off' {
    BeforeEach {
        Reset-DFTestSession; Set-DFTestXdg -Root (Join-Path $TestDrive "xdg$(Get-Random)")
        $script:Tool = (Import-DFToolDb -Name coreutils)['coreutils']
        $script:Tool.executable = 'dfswitch.cmd'
        $script:Tool.setup = $null
        $bin = Join-Path $TestDrive 'switch'
        $null = New-Item -ItemType Directory -Force $bin
        Set-Content (Join-Path $bin 'dfswitch.cmd') '@echo off'
        $script:savedPath = $Env:PATH
        $Env:PATH = $bin + [IO.Path]::PathSeparator + $Env:PATH
        $script:State = @{ cat = $true; ls = $true; sort = $true; rm = $true; tee = $false }
        $script:Fail = ''
        $script:Calls = @()
        Mock Get-DFCommandSwitchState { $script:State.Clone() }
        Mock Get-DFCoreutilsShadowSet { [string[]]@('cat', 'ls', 'la', 'sort', 'rm') }
        Mock Get-DFElevationMethod { [pscustomobject]@{ Method = 'Direct' } }
        $script:Lister = [pscustomobject]@{ name = 'lister'; executable = 'dflister.cmd'; type = 'exe'; aliases = [pscustomobject]@{ la = [pscustomobject]@{ command = 'lister'; args = @() } }; typed = $null; picker = $null; roles = [pscustomobject]@{} }
        Mock Import-DFToolDb { @{ coreutils = $script:Tool; lister = $script:Lister } }
        $script:Installed = $true
        Mock Test-DFToolAvailable { $script:Installed }
        Mock Get-DFSetupScriptPath { }
        Mock Get-DFAdminProgram { 'dfswitch.cmd' }
        Mock Invoke-DFNativeCommand {
            $verb = $Argv[1]; $names = @($Argv | Select-Object -Skip 2)
            $script:Calls += "$verb $($names -join ' ')"
            if ($script:Fail -and $script:Fail -in $names) { return [pscustomobject]@{ ExitCode = 5; Output = @() } }
            foreach ($name in $names) { $script:State[$name] = $verb -eq 'enable' }
            [pscustomobject]@{ ExitCode = 0; Output = @() }
        }
        function Set-Choice($Commands) {
            Set-DFTestConfig @{ Tools = @('coreutils', 'lister'); Commands = $Commands }
            $plan = Get-DFToolSetupPlan -Tool $script:Tool
            Invoke-DFToolSetupPlan -Tool $script:Tool -Plan $plan -ToolDb @{ coreutils = $script:Tool }
        }
    }
    AfterEach { $Env:PATH = $script:savedPath; Restore-DFTestXdg; Set-DFTestConfig $null }

    It 'says in the plan what it will do' {
        Set-DFTestConfig @{ Commands = @{ sort = 'powershell'; tee = 'coreutils'; cat = 'coreutils' } }
        $plan = Get-DFToolSetupPlan -Tool $script:Tool
        "$(($plan.Steps | Where-Object Action -eq 'CommandSwitch').Text)" | Should -BeLike 'turns commands of coreutils off: sort; on: tee, for every user of this PC*administrator rights*'
    }
    It 'turns names off, and puts them back when the lines are gone' {
        (Set-Choice @{ sort = 'powershell'; rm = 'powershell' }).State | Should -Be 'ready'
        $script:Calls | Should -Be 'disable rm sort'
        (Get-DFToolSetupPlan -Tool $script:Tool).Done | Should -BeTrue
        $null = Set-Choice @{ rm = 'powershell' }
        $script:Calls[-1] | Should -Be 'enable sort'
        $null = Set-Choice @{}
        $script:Calls[-1] | Should -Be 'enable rm'
        (Get-DFToolSetupPlan -Tool $script:Tool).Done | Should -BeTrue
    }
    It 'turns a name back off that was off before' {
        $null = Set-Choice @{ tee = 'coreutils' }
        $script:State.tee | Should -BeTrue
        $null = Set-Choice @{}
        $script:State.tee | Should -BeFalse
    }
    It 'turns ls off for la, and leaves ls when Commands gives it to coreutils' {
        $null = Set-Choice @{ la = 'lister' }
        $script:Calls | Should -Be 'disable ls'
        $null = Set-Choice @{ la = 'lister'; ls = 'coreutils' }
        $script:Calls[-1] | Should -Be 'enable ls'
    }
    It 'undoes the first half when the second fails, and says why' {
        $script:Fail = 'tee'
        $run = Set-Choice @{ sort = 'powershell'; tee = 'coreutils' }
        $run.Reason | Should -BeLike '*enable failed for tee (exit code 5)*'
        $script:Calls[0..1] | Should -Be 'disable sort', 'enable tee'
        $script:Calls[2] | Should -Be 'enable sort'
        $script:State.sort | Should -BeTrue
        (Get-DFMachineRecordState).Tools['coreutils']['commands'] | Should -BeNullOrEmpty
    }
    It 'leaves a name alone that would go to a tool that isn''t installed, or doesn''t have it' {
        $script:Installed = $false
        $null = Set-Choice @{ la = 'lister' }
        $script:Installed = $true
        $null = Set-Choice @{ cat = 'lister'; sort = 'nobody' }
        $script:Calls | Should -BeNullOrEmpty
    }
    It 'doesn''t ask for the command again in the shell that ran it' {
        (Set-Choice @{ sort = 'powershell' }).Reason | Should -Be ''
        $script:DFCommandSwitched | Should -BeTrue
        $script:DFCommandChosen = @{ sort = 'powershell' }
        Get-DFCommandPending | Should -BeNullOrEmpty
    }
    It 'needs nothing where the code isn''t in the profile' {
        Mock Get-DFCoreutilsShadowSet { @() }
        $null = Set-Choice @{ sort = 'powershell' }
        $script:Calls | Should -BeNullOrEmpty
    }
    It 'does nothing without the setting, with SkipSetup, or for a repair' {
        Set-DFTestConfig @{}
        (Get-DFSetupCommandSwitch -Tool $script:Tool -Entry @{}).Steps | Should -BeNullOrEmpty
        Set-DFTestConfig @{ Commands = @{ sort = 'powershell' }; SkipSetup = @('coreutils') }
        (Get-DFSetupCommandSwitch -Tool $script:Tool -Entry @{}).Steps | Should -BeNullOrEmpty
        Set-DFTestConfig @{ Commands = @{ sort = 'powershell' } }
        (Get-DFSetupCommandSwitch -Tool $script:Tool -Entry @{} -Repair).Steps | Should -BeNullOrEmpty
    }
}

Describe 'What may run as administrator' {
    It 'refuses a program outside Program Files' {
        $bin = Join-Path $TestDrive 'planted'
        $null = New-Item -ItemType Directory -Force $bin
        Set-Content (Join-Path $bin 'dfplanted.cmd') '@echo off'
        $saved = $Env:PATH
        $Env:PATH = $bin + [IO.Path]::PathSeparator + $Env:PATH
        try { { Get-DFAdminProgram -Executable 'dfplanted.cmd' } | Should -Throw "*isn't in Program Files*" } finally { $Env:PATH = $saved }
        { Get-DFAdminProgram -Executable 'df-not-there.exe' } | Should -Throw "*wasn't found*"
    }
    It 'takes one from Program Files' {
        $inside = Join-Path ([Environment]::GetFolderPath('ProgramFiles')) 'x' 'x.exe'
        Mock Get-Command { [pscustomobject]@{ Source = $inside } }
        Get-DFAdminProgram -Executable 'x.exe' | Should -Be $inside
    }
    It 'runs nothing from a record of your own' {
        Mock Invoke-DFNativeCommand { }
        $tool = (Import-DFToolDb -Name coreutils)['coreutils']
        $tool.source = 'user'
        { Set-DFCommandSwitch -Tool $tool -Off 'cat' } | Should -Throw "*isn't DotForge's own*"
        Set-DFTestConfig @{ Commands = @{ cat = 'powershell' } }
        (Get-DFSetupCommandSwitch -Tool $tool -Entry @{}).Steps | Should -BeNullOrEmpty
        Set-DFTestConfig $null
        Should -Invoke Invoke-DFNativeCommand -Times 0 -Exactly
    }
    It 'passes on only names the program lists, whatever the record says' {
        Mock Get-DFAdminProgram { 'x.exe' }
        Mock Get-DFCommandSwitchState { @{ cat = $false } }
        Mock Invoke-DFNativeCommand { [pscustomobject]@{ ExitCode = 0 } }
        Mock Import-DFToolDb { @{ x = [pscustomobject]@{ name = 'x'; source = 'builtin'; executable = 'x.exe'; commandSwitch = [pscustomobject]@{ on = @('enable'); off = @('disable') } } } }
        Undo-DFCommandSwitch -Step ([ordered]@{ path = 'x'; on = @('--evil', 'nope'); off = @('--evil') })
        { Set-DFCommandSwitch -Tool (Import-DFToolDb)['x'] -On '--evil' } | Should -Throw '*has no command --evil*'
        Should -Invoke Invoke-DFNativeCommand -Times 0 -Exactly
    }
}

Describe 'Get-DFCommandSwitchState' {
    It 'reads the list its program prints' {
        $bin = Join-Path $TestDrive 'status'
        $null = New-Item -ItemType Directory -Force $bin
        Set-Content (Join-Path $bin 'dfstatus.cmd') "@echo off`necho cat             enabled`necho rm              disabled"
        $saved = $Env:PATH
        $Env:PATH = $bin + [IO.Path]::PathSeparator + $Env:PATH
        try { $state = Get-DFCommandSwitchState -Tool ([pscustomobject]@{ executable = 'dfstatus.cmd'; commandSwitch = [pscustomobject]@{ status = @('status') } }) }
        finally { $Env:PATH = $saved }
        $state['cat'] | Should -BeTrue
        $state['rm'] | Should -BeFalse
    }
}
