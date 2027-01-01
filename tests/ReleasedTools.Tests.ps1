#Requires -Version 7.2
# Nothing brings a released tool back by itself: R2 and R12 in docs/superpowers/specs/2027-01-01-release-tools-design.md.
Set-StrictMode -Version Latest
BeforeAll {
    . "$PSScriptRoot/TestSupport.ps1"
    foreach ($f in Get-DFTestModuleFile) { . $f }
    . "$PSScriptRoot/InitializeSupport.ps1"

    function Set-TestReleased([string[]]$Name) { Update-DFMachineRecord { param([hashtable]$Tools) foreach ($tool in $Name) { Set-DFEntryReleased -Entry (Get-DFMachineRecordEntry -Tools $Tools -Name $tool) } } }
    # Still released, with nothing that an interrupted or failed try could leave.
    function Assert-TestReleased([string[]]$Name) { foreach ($tool in $Name) { "$tool $(@((Get-TestEntry $tool).Keys | Sort-Object) -join ',') $((Get-TestEntry $tool)['state'])" | Should -Be "$tool released,state released" } }
    function Get-State([string]$Name) { $entry = Get-TestEntry $Name; "$(${entry}?['state'])/$(${entry}?['requestedBy'])$(if (${entry}?['released']) { ' released' })" }
    # Runs a command, keeps what it said and asked, and gives "tool Result" for each row.
    function Invoke-Test([string]$Command, [hashtable]$With = @{}, $Pipe) {
        $script:Asked = [System.Collections.Generic.List[string]]::new()
        $all = @(if ($PSBoundParameters.ContainsKey('Pipe')) { $Pipe | & $Command @With -PassThru -ToolsPath $script:Tools *>&1 } else { & $Command @With -PassThru -ToolsPath $script:Tools *>&1 })
        $script:Rows = @($all | Where-Object { $_ -is [pscustomobject] -and $_.PSObject.Properties['Result'] })
        $script:Said = @($all | Where-Object { $_ -notin $script:Rows } | ForEach-Object { "$_" }) -join "`n"
        @($script:Rows | ForEach-Object { "$($_.Tool) $($_.Result)" } | Sort-Object)
    }
    function Set-TestConfig([hashtable]$Config) { Set-DFTestConfig $Config; $script:DFSessionConfigured = $true }
    function Set-TestPerson([string]$Answer) { $script:Answer = $Answer; Mock Test-DFInteractiveHost { $true }; Mock Read-DFInstallChoice { $script:Asked.Add("$Prompt [$Default]"); $script:Answer } }
}

Describe 'A tool you released' {
    BeforeEach {
        Start-TestPc
        $script:Calls = [System.Collections.Generic.List[string]]::new()
        $script:Answer = 'y'
        Mock Get-DFGroupDb { $db = [System.Collections.Specialized.OrderedDictionary]::new([System.StringComparer]::OrdinalIgnoreCase); $db['set'] = [pscustomobject]@{ Description = ''; Tools = @('plain', 'other', 'gone') }; $db }
        # Installs for real into the small PC, as scoop would.
        Mock Invoke-DFManagerCommand { $script:Calls.Add($Argv -join ' '); $null = New-TestProgram "bin/$($Argv[-1]).exe"; $script:DFToolAvailability = @{}; [pscustomobject]@{ ExitCode = 0; Output = '' } }
        Mock Import-DFManagerOps { }
        Mock Get-DFManagerInstalled { }
        Mock Update-DFPathFromRegistry { }
        Mock Test-DFElevated { $false }
        Mock Write-DFConflictNotice { }
    }
    AfterEach { $script:DFSessionConfigured = $false; Stop-TestPc }

    It 'another window began to work on it since the plan: it isn''t installed, and the rest goes on' {
        Set-TestRecord more; Set-TestPerson 'y'
        Mock Read-DFInstallChoice { Set-TestEntry gone @{ state = 'not-set-up'; undo = @{ run = 'x'; process = 'other'; release = $true; before = @{ state = 'ready' }; steps = @() } }; Mock Test-DFSetupBusy { $true }; 'y' }
        Invoke-Test Install-DFTool @{ Name = 'gone', 'more' } | Should -Be 'gone Skipped', 'more Installed'
        ($script:Rows | Where-Object Tool -eq 'gone').Detail | Should -Be 'skipped: another shell is releasing it; try again when that is done'
        $script:Calls | Should -Be 'scoop install more'; (Get-TestEntry gone)['undo']['run'] | Should -Be 'x'
    }

    Context 'nobody named it' {
        It 'stays released, and is named once: <Title>' -ForEach @(
            @{ Title = 'a group'; Command = 'Initialize-DFTool'; With = @{ Name = '+set'; Confirm = $false }; Others = 'gone Missing', 'other Adopted', 'plain Released' }
            @{ Title = 'a group, with someone who would say yes'; Command = 'Initialize-DFTool'; With = @{ Name = '+set' }; Others = 'gone Missing', 'other Adopted', 'plain Released'; Person = $true }
            @{ Title = 'what the config asks for'; Command = 'Initialize-DFTool'; With = @{ Requested = $true; Confirm = $false }; Others = 'gone Missing', 'other Adopted', 'plain Released' }
            @{ Title = 'installing a group'; Command = 'Install-DFTool'; With = @{ Name = '+set'; UseDefaults = $true }; Others = 'gone Installed', 'other Ready', 'plain Released' }
            @{ Title = 'installing a group, with someone who would say yes'; Command = 'Install-DFTool'; With = @{ Name = '+set' }; Others = 'gone Installed', 'other Ready', 'plain Released'; Person = $true }
        ) {
            Set-TestReleased plain; Set-TestConfig @{ Tools = @('+set') }
            if ($_['Person']) { Set-TestPerson 'y' }
            Invoke-Test $Command $With | Should -Be $Others
            Assert-TestReleased plain
            $after = ($script:Said -split 'will stay as it is\.|stage 1')[-1]
            @([regex]::Matches($after, 'plain stays released, as you decided\. To adopt it again: Initialize-DFTool plain')).Count | Should -Be 1
            $script:Asked -match 'released' | Should -BeNullOrEmpty
        }
        It 'is in the preview too: <Command>' -ForEach @(@{ Command = 'Initialize-DFTool' }, @{ Command = 'Install-DFTool' }) {
            Set-TestReleased plain, gone
            $null = Invoke-Test $Command @{ Name = '+set'; WhatIf = $true }
            $script:Said | Should -Match 'gone and plain stay released, as you decided\. To adopt them again: Install-DFTool gone, plain'
            $script:Said | Should -Not -Match 'scoop: gone'
            Assert-TestReleased plain, gone
        }
        It 'Sync-DFTool leaves it, installed or not, and says so' {
            Set-TestReleased plain, gone; Set-TestConfig @{ Tools = @('+set') }
            Invoke-Test Sync-DFTool @{ Confirm = $false } | Should -Not -Contain 'plain Ready'
            $script:Calls | Should -BeNullOrEmpty
            $script:Said | Should -Match 'gone and plain stay released, as you decided'
            Assert-TestReleased plain, gone
            Get-State other | Should -Be 'ready/config'
        }
        It 'Sync-DFTool says nothing about one your config doesn''t ask for, or leaves out' {
            Set-TestReleased plain, gone; Set-TestConfig @{ Tools = @('other', 'gone'); ExcludeTools = @('gone') }
            $null = Invoke-Test Sync-DFTool @{ Confirm = $false }
            $script:Said | Should -Not -Match 'released'
        }
        It 'Sync-DFTool -Prune never offers to uninstall it, whatever an earlier try left' {
            Set-TestPerson 'y'; Set-TestConfig @{ Tools = @('other') }
            Set-TestReleased plain
            Update-DFMachineRecord { param([hashtable]$Tools) $Tools['plain']['requestedBy'] = 'config'; $Tools['plain']['source'] = 'scoop'; $Tools['plain']['package'] = @{ id = 'plain' } }
            $null = Invoke-Test Sync-DFTool @{ Prune = $true }
            $script:Said | Should -Not -Match 'plain'
            $script:Asked -match 'ninstall' | Should -BeNullOrEmpty
        }
        It '-Pending leaves it, and doesn''t call it missing' {
            Set-TestReleased plain, gone; Set-TestConfig @{ Tools = @('+set') }
            $null = Invoke-Test Install-DFTool @{ Pending = $true; Confirm = $false }
            $script:Said | Should -Not -Match 'Not installed: '
            Assert-TestReleased plain, gone
        }
        It '-Missing leaves it, also in a shell that was open before' {
            Start-DFSession -Config @{ Tools = @('gone') } -ToolsPath $script:Tools *>$null
            (Get-DFSessionTool -State Missing) | Should -Be 'gone'
            Set-TestReleased gone
            $null = Invoke-Test Install-DFTool @{ Missing = $true; UseDefaults = $true }
            $script:Calls | Should -BeNullOrEmpty
            Assert-TestReleased gone
        }
        It 'isn''t offered by another tool that it would make usable' {
            Set-TestRecord vm @{ installs = @{ from = 'vm'; install = @('vm', 'install', '{id}') }; verify = @(@{ path = "$script:Root/default"; message = 'vm has no default'; finish = @{ tool = 'gone'; source = 'vm' } }) }
            Set-TestRecord gone @{ packages = @{ vm = 'gone'; scoop = 'gone' } }
            $null = New-TestProgram 'bin/vm.exe'; Set-TestReleased gone; Set-TestPerson 'y'
            Invoke-Test Install-DFTool @{ Name = 'vm' } | Should -Be 'vm NeedsAction'
            $script:Asked -match 'gone' | Should -BeNullOrEmpty
            $script:Calls | Should -BeNullOrEmpty
            $script:Rows[0].Detail | Should -Be 'vm has no default. You released gone: Install-DFTool gone -Via vm installs it, and manages it again'
        }
        It 'isn''t picked as the package manager for something else' {
            foreach ($name in 'mana', 'manb') { Set-TestRecord $name @{ installs = @{ from = 'reg'; install = @($name, 'add', '{id}') } } }
            Set-TestRecord pkg @{ packages = @{ reg = 'pkg' } }
            Set-TestReleased mana
            Invoke-Test Install-DFTool @{ Name = 'pkg'; UseDefaults = $true } | Should -Be 'manb Installed', 'pkg Installed'
            Assert-TestReleased mana
            Set-TestReleased manb; [IO.File]::Delete("$script:Pc/bin/manb.exe"); [IO.File]::Delete("$script:Pc/bin/pkg.exe"); $script:DFToolAvailability = @{}
            $script:Calls.Clear()
            Invoke-Test Install-DFTool @{ Name = 'pkg'; UseDefaults = $true } | Should -Be 'pkg Gap'
            $script:Calls | Should -BeNullOrEmpty
            $script:Rows[0].Detail | Should -Be 'needs a manager for reg, and you released mana and manb. To install one with it: Install-DFTool mana, pkg'
        }
    }

    Context 'another tool needs it' {
        BeforeEach { Set-TestReleased base }
        It 'that one waits, and the line names both: <Command>' -ForEach @(
            @{ Command = 'Initialize-DFTool'; Expected = 'needs base, which you released\. To adopt both: Initialize-DFTool base, needs' }
            @{ Command = 'Install-DFTool'; Expected = 'needs base, which you released\. To adopt both: Initialize-DFTool base, needs' }
        ) {
            Invoke-Test $Command @{ Name = 'needs'; Confirm = $false } | Should -Be 'needs Skipped'
            $script:Rows[0].Detail | Should -Match $Expected
            $script:Said | Should -Match $Expected
            Get-TestEntry needs | Should -BeNullOrEmpty
            Assert-TestReleased base
        }
        It 'nothing is installed for it when it''s gone' {
            [IO.File]::Delete("$script:Pc/bin/base.exe"); [IO.File]::Delete("$script:Pc/bin/needs.exe"); $script:DFToolAvailability = @{}
            Invoke-Test Install-DFTool @{ Name = 'needs'; UseDefaults = $true } | Should -Be 'needs Skipped'
            $script:Rows[0].Detail | Should -Be 'needs base, which you released. To install both: Install-DFTool base, needs'
            $script:Calls | Should -BeNullOrEmpty
        }
        It 'both are adopted when you name both' {
            Set-TestPerson 'y'
            Invoke-Test Initialize-DFTool @{ Name = 'needs', 'base' } | Should -Be 'base Adopted', 'needs Adopted'
            Get-State base | Should -Be 'ready/adopted'
        }
        It 'a tool that is managed already stays so' {
            Set-TestEntry needs @{ state = 'ready'; requestedBy = 'config' }; Set-TestConfig @{ Tools = @('needs') }
            $null = Invoke-Test Sync-DFTool @{ Confirm = $false }
            $script:Said | Should -Match 'this PC has what your config asks for'
            Get-State needs | Should -Be 'ready/config'
        }
        It 'a package manager that has to load first: the tool is adopted, and the line names both' {
            Set-TestRecord crate @{ packages = @{}; installs = @{ from = 'crates'; install = @('crate', 'add', '{id}'); foundAfterLoad = $true; putsIn = @("$($script:Pc.Replace('\', '/'))/crate") } }
            Set-TestRecord sdx @{ packages = @{ crates = 'sdx' } }
            $null = New-TestProgram 'bin/crate.exe'; $null = New-TestProgram 'crate/sdx.exe'; $Env:Path += ";$script:Pc\crate"
            Set-TestReleased crate
            Invoke-Test Initialize-DFTool @{ Name = 'sdx'; WhatIf = $true } | Should -BeNullOrEmpty
            $script:Said | Should -Match 'sdx is in crate''s folder, and you released crate, so new shells may not find it\. To adopt both: Initialize-DFTool crate, sdx'
            Invoke-Test Initialize-DFTool @{ Name = 'sdx'; Confirm = $false } | Should -Be 'sdx Adopted'
            Assert-TestReleased crate
        }
        It 'a package manager that has to load first isn''t used to install' {
            Set-TestRecord crate @{ packages = @{}; installs = @{ from = 'crates'; install = @('crate', 'add', '{id}'); foundAfterLoad = $true } }
            Set-TestRecord sdx @{ packages = @{ crates = 'sdx' } }; Set-TestRecord two @{ packages = @{ crates = 'two'; scoop = 'two' }; install = @{ prefer = 'crates' } }
            $null = New-TestProgram 'bin/crate.exe'; Set-TestReleased crate
            Invoke-Test Install-DFTool @{ Name = 'sdx', 'two'; UseDefaults = $true } | Should -Be 'sdx Gap', 'two Installed'
            ($script:Rows | Where-Object Tool -EQ sdx).Detail | Should -Be 'needs a manager for crates, and you released crate. To install both: Install-DFTool crate, sdx'
            $script:Calls | Should -Be 'scoop install two'
        }
    }

    Context 'you named it' {
        It 'is adopted again after your yes, however its name arrives: <Title>' -ForEach @(
            @{ Title = 'typed'; Run = { Invoke-Test Initialize-DFTool @{ Name = 'plain' } } }
            @{ Title = 'piped'; Run = { Invoke-Test Initialize-DFTool -Pipe 'plain' } }
            @{ Title = 'the status'; Run = { Invoke-Test Initialize-DFTool -Pipe (New-DFToolStatus -Name plain -State Released) } }
            @{ Title = 'also in a group'; Run = { Invoke-Test Initialize-DFTool @{ Name = '+set', 'plain' } | Where-Object { $_ -like 'plain*' } } }
        ) {
            Set-TestReleased plain; Set-TestPerson 'y'
            & $Run | Should -Be 'plain Adopted'
            Get-State plain | Should -Be 'ready/adopted'
            $script:Said | Should -Match "Adopted again, though you released (it|them):\n\s+plain\s+released on \d{4}-\d\d-\d\d"
            $script:Asked.Count | Should -Be 1
            $script:Asked[0] | Should -Match 'plain, which you released, as planned above\? \[n\]|Adopt 2 tools, 1 of them released by you, as planned above\? \[n\]'
        }
        It 'the plan has them in a part of their own, and the question counts them' {
            Set-TestReleased plain, files; Set-TestPerson 'y'
            Invoke-Test Initialize-DFTool @{ Name = 'plain', 'other', 'files', 'base' } | Should -Be 'base Adopted', 'files Adopted', 'other Adopted', 'plain Adopted'
            $script:Said | Should -Match "Adopted again, though you released them:\n\s+files\s+released on \S+\n\s+plain\s+released on "
            $script:Asked | Should -Be 'Adopt 4 tools, 2 of them released by you, as planned above? [n]'
        }
        It 'all of them released' {
            Set-TestReleased plain, other; Set-TestPerson 'y'
            $null = Invoke-Test Initialize-DFTool @{ Name = 'plain', 'other' }
            $script:Asked | Should -Be 'Adopt 2 tools, which you released, as planned above? [n]'
        }
        It 'no: nothing changes' {
            Set-TestReleased plain; Set-TestPerson 'n'
            Invoke-Test Initialize-DFTool @{ Name = 'plain', 'other' } | Should -Not -Contain 'other Adopted'
            Assert-TestReleased plain
            Get-TestEntry other | Should -BeNullOrEmpty
        }
        It 'without anyone to answer it stays released, and the others go on: <Title>' -ForEach @(
            @{ Title = '-Confirm:$false'; With = @{ Confirm = $false }; Person = $true }
            @{ Title = '-UseDefaults'; With = @{ UseDefaults = $true }; Person = $true }
            @{ Title = 'a script'; With = @{ }; Person = $false }
        ) {
            Set-TestReleased plain, files
            if ($Person) { Set-TestPerson 'y' }
            Invoke-Test Initialize-DFTool ($With + @{ Name = 'plain', 'other', 'files' }) | Should -Be 'files Released', 'other Adopted', 'plain Released'
            $script:Said | Should -Match 'files and plain stay released: adopting a released tool again needs your answer\. In a shell: Initialize-DFTool files, plain'
            Assert-TestReleased plain, files
            Invoke-Test Initialize-DFTool $With -Pipe ('plain', 'other', 'files') | Should -Be 'files Released', 'other Ready', 'plain Released'
        }
        It 'one alone, without anyone to answer' {
            Set-TestReleased plain
            Invoke-Test Initialize-DFTool @{ Name = 'plain'; Confirm = $false } | Should -Be 'plain Released'
            $script:Said | Should -Match 'plain stays released: adopting a released tool again needs your answer\. In a shell: Initialize-DFTool plain'
            $script:Said | Should -Not -Match 'adopt existing tools'
        }
        It 'Install-DFTool asks as well, for one that is here with nothing to set up' {
            Set-TestReleased plain; Set-TestPerson 'n'
            $null = Invoke-Test Install-DFTool @{ Name = 'plain' }
            $script:Asked | Should -Be 'Manage 1 tool, which you released, as planned above? [n]'
            Assert-TestReleased plain
            $script:Answer = 'y'
            Invoke-Test Install-DFTool @{ Name = 'plain' } | Should -Be 'plain Ready'
            $script:Said | Should -Match "Managed again, though you released it:\n\s+plain\s+released on "
            Get-State plain | Should -Be 'ready/manual'
        }
        It 'Install-DFTool installs one that is gone, and counts them' {
            Set-TestReleased gone, files; Set-TestPerson 'y'
            Invoke-Test Install-DFTool @{ Name = 'gone', 'files', 'base' } | Should -Be 'base SetUp', 'files SetUp', 'gone Installed'
            $script:Asked | Should -Be 'Install 1 tool and set up 2 more, 2 of them released by you, as planned above? [n]'
            Get-State gone | Should -Be 'ready/manual'
            (Get-TestEntry gone)['source'] | Should -Be 'scoop'
        }
        It 'Install-DFTool without anyone to answer: <Title>' -ForEach @(@{ Title = '-Confirm:$false'; With = @{ Confirm = $false } }, @{ Title = '-UseDefaults'; With = @{ UseDefaults = $true } }) {
            Set-TestReleased gone, plain; Set-TestPerson 'y'
            Invoke-Test Install-DFTool ($With + @{ Name = 'gone', 'plain', 'other' }) | Should -Be 'gone Released', 'other Ready', 'plain Released'
            $script:Said | Should -Match 'gone and plain stay released: adopting a released tool again needs your answer\. In a shell: Install-DFTool gone, plain'
            $script:Calls | Should -BeNullOrEmpty
            Assert-TestReleased gone, plain
        }
        It 'a tool that was never released is asked about as before' {
            Set-TestPerson 'y'
            $null = Invoke-Test Initialize-DFTool @{ Name = 'plain' }
            $script:Asked | Should -Be 'Adopt plain as planned above? [y]'
            $script:Said | Should -Not -Match 'released'
        }
    }

    Context 'the release ends only when the tool is ready' {
        BeforeEach { Set-TestReleased files; Set-TestPerson 'y' }
        It 'not when its setup fails: <Command>' -ForEach @(@{ Command = 'Initialize-DFTool' }, @{ Command = 'Install-DFTool' }) {
            Mock New-DFDirectory { throw 'no space' }
            Invoke-Test $Command @{ Name = 'files' } | Should -Be 'files NotSetUp'
            Assert-TestReleased files
        }
        It 'not when you answer to leave its existing data alone' {
            New-TestData files
            Mock Read-DFInstallChoice { if ($Prompt -like '*as planned*') { 'y' } else { 's' } }
            Invoke-Test Initialize-DFTool @{ Name = 'files'; Existing = 'Skip' } | Should -Be 'files Skipped'
            Assert-TestReleased files
        }
        It 'not when the run is cut off' {
            $db = Import-DFToolDb -ToolsPath $script:Tools
            Start-DFSetupRun; (Get-DFSetupRun).Back['files'] = 'Yes'
            Start-DFSetupUndo -Tool $db.files
            Test-DFReleasedEntry -Entry (Get-TestEntry files) | Should -BeTrue
            Stop-DFSetupRun
            Restore-DFInterruptedSetup -ToolDb $db -ToolsPath $script:Tools *>$null
            Assert-TestReleased files
        }
        It 'not when its setup needs a download' {
            Set-TestRecord files @{ setup = @{ changes = @(); downloads = @{ what = 'its data'; unless = '${INIT_FILES}/x' } }; xdg = @{ method = 'env'; vars = @{ INIT_FILES = '${XDG_DATA_HOME}/files' } } }
            Set-Content (Join-Path $script:Tools 'files.setup.ps1') '# x'
            Invoke-Test Initialize-DFTool @{ Name = 'files' } | Should -Be 'files NeedsDownload'
            Assert-TestReleased files
        }
        It 'not when its installation fails' {
            Mock Invoke-DFManagerCommand { [pscustomobject]@{ ExitCode = 1; Output = 'no network' } }
            Set-TestReleased gone
            Invoke-Test Install-DFTool @{ Name = 'gone' } | Should -Be 'gone Failed'
            Assert-TestReleased gone
        }
        It 'the claim to an installation doesn''t come back' {
            Set-TestConfig @{ Tools = @('plain', 'other') }
            Set-TestEntry plain ([ordered]@{ state = 'ready'; requestedBy = 'config'; source = 'scoop'; package = @{ id = 'plain' } })
            Update-DFMachineRecord { param([hashtable]$Tools) Set-DFEntryReleased -Entry $Tools['plain'] }
            Invoke-Test Initialize-DFTool @{ Name = 'plain' } | Should -Be 'plain Adopted'
            Set-TestConfig @{ Tools = @('other') }
            Mock Get-DFManagerInstalled { [pscustomobject]@{ Id = 'plain'; Installed = '1' } }
            $script:Asked.Clear(); $null = Invoke-Test Sync-DFTool @{ Prune = $true }
            $script:Said | Should -Match "plain.*DotForge didn't install it"
            $script:Calls -match 'uninstall' | Should -BeNullOrEmpty
        }
    }

    Context 'one place refuses' {
        BeforeEach { Set-TestReleased files, plain; $script:Db = Import-DFToolDb -ToolsPath $script:Tools; Start-DFSetupRun }
        It 'a setup that nobody asked you about: <Title>' -ForEach @(
            @{ Title = 'starting one'; Do = { Start-DFSetupUndo -Tool $script:Db.files } }
            @{ Title = 'ending one'; Do = { Complete-DFSetupUndo -Tool $script:Db.files } }
            @{ Title = 'writing that it''s ready'; Do = { Set-DFSetupProgress -Name files -State ready } }
            @{ Title = 'one that you will be asked about'; Do = { (Get-DFSetupRun).Back['files'] = 'Asked'; Start-DFSetupUndo -Tool $script:Db.files } }
        ) {
            $Do | Should -Throw '*files*you released it*'
            Assert-TestReleased files
        }
        It 'a whole setup gives the reason and changes nothing' {
            $run = Invoke-DFToolSetupPlan -Tool $script:Db.files -Plan (Get-DFToolSetupPlan -Tool $script:Db.files -ToolsPath $script:Tools) -ToolsPath $script:Tools
            "$($run.State) $($run.Reason)" | Should -Match '^not-set-up .*you released it'
            Join-Path $Env:XDG_CONFIG_HOME 'files' | Should -Not -Exist
            Assert-TestReleased files
        }
        It 'a yes from an earlier command doesn''t count' {
            (Get-DFSetupRun).Back['files'] = 'Yes'; Stop-DFSetupRun
            { Start-DFSetupUndo -Tool $script:Db.files } | Should -Throw '*you released it*'
        }
        It 'nor is why it''s here written' { Set-DFToolRequestedBy -Mark @{ plain = 'manual' }; Assert-TestReleased plain }
    }

    Context 'the program is updated or uninstalled' {
        It 'Update-DFTool updates the program, and nothing else' {
            Set-TestReleased files
            $db = Import-DFToolDb -ToolsPath $script:Tools
            Mock Get-DFToolUpdate { [pscustomobject]@{ Tool = 'files'; State = 'Outdated'; Update = '2'; Found = [pscustomobject]@{ Tool = 'files'; Source = 'scoop'; Manager = $db.scoop; Block = $db.scoop.installs[0]; Id = 'files' } } }
            Mock Invoke-DFManagerBatch { $null = New-TestProgram 'bin/files.exe' 'a newer program'; [pscustomobject]@{ Id = 'files'; ExitCode = 0; Output = '' } }
            (Update-DFTool -Name files -Confirm:$false -ToolsPath $script:Tools 6>$null).Result | Should -Be 'Updated'
            Assert-TestReleased files
            Join-Path $Env:XDG_CONFIG_HOME 'files' | Should -Not -Exist
        }
        It 'a shell that was open before the release repairs nothing' {
            $entry = @{ state = 'ready'; requestedBy = 'config'; artifacts = @(@{ type = 'deployed'; path = "$script:Root/x"; hash = 'h' }); seen = @{ program = 'older'; file = "$script:Pc/bin/files.exe"; missing = @() } }
            Set-TestEntry files $entry
            # So that the update is not a fresh one.
            [IO.File]::SetCreationTimeUtc("$script:Pc/bin/files.exe", [DateTime]::UtcNow.AddHours(-1))
            Start-DFOutsideRepair -ToolsPath $script:Tools
            $script:DFPendingRepair.Names | Should -Be 'files'
            Update-DFMachineRecord { param([hashtable]$Tools) Set-DFEntryReleased -Entry $Tools['files'] }
            Mock Write-Host { throw "it said: $Object" }
            Invoke-DFIdleRepair
            Assert-TestReleased files
        }
    }
}

Describe 'Uninstalling a tool you released' {
    BeforeAll { . "$PSScriptRoot/UninstallSupport.ps1" }
    BeforeEach { Start-TestUninstall }
    AfterEach { Stop-TestUninstall }

    It 'works, and it stays released' {
        Set-TestReleased rg
        Remove-Test rg | Should -Be 'rg Removed'
        $script:Ran | Should -Be 'store uninstall rg'
        Assert-TestReleased rg
    }
    It 'stays released when another installation stays' {
        Set-TestReleased jq
        Remove-Test jq | Should -Match '^jq Removed'
        Assert-TestReleased jq
        $script:Shown -join "`n" | Should -Not -Match 'adopt'
    }
}

Describe 'A released tool that Defaults names for a role' {
    BeforeEach { Start-TestPc; Set-TestRecord plain @{ roles = @{ 'commit-signing' = @{ gitConfig = @{ 'gpg.format' = 'ssh' } } } }; Set-TestReleased plain }
    AfterEach { $script:DFSessionConfigured = $false; Stop-TestPc }

    It 'doesn''t fill it, and git''s settings aren''t touched' {
        Mock Invoke-DFSetupGitRole { throw 'git was set up' }; Mock Undo-DFGitRole { throw 'git was put back' }
        Set-TestConfig @{ Tools = @('plain'); Defaults = @{ 'commit-signing' = 'plain' } }
        { $null = Invoke-Test Sync-DFTool @{ Confirm = $false } } | Should -Not -Throw
        Assert-TestReleased plain
        Start-DFSession -Config @{ Tools = @('plain'); Defaults = @{ 'commit-signing' = 'plain' } } -ToolsPath $script:Tools -WarningVariable warned 3>$null 6>$null
        @($warned | ForEach-Object { "$_" }) -match 'commit-signing|git' | Should -BeNullOrEmpty
        (Get-DFToolStatus -Name plain).State | Should -Be 'Released'
    }
}
