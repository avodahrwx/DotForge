#Requires -Version 7.2
# Adopting tools for real: docs/superpowers/specs/2027-01-01-set-up-existing-tools-design.md.
Set-StrictMode -Version Latest
BeforeAll {
    . "$PSScriptRoot/TestSupport.ps1"
    foreach ($f in Get-DFTestModuleFile) { . $f }
    . "$PSScriptRoot/InitializeSupport.ps1"
    $script:RealManager = ${function:Invoke-DFManagerCommand}

    # What the command says ($script:Said), and its results.
    function Invoke-Test([object[]]$Name, [hashtable]$With = @{}) {
        $all = @(Initialize-DFTool -Name $Name @With -PassThru -ToolsPath $script:Tools *>&1)
        $script:Said = ($all | Where-Object { $_ -isnot [System.Management.Automation.PSCustomObject] } | ForEach-Object { "$_" }) -join "`n"
        $all | Where-Object { $_ -is [System.Management.Automation.PSCustomObject] }
    }
    function Get-Short($Row) { (@($Row) | Where-Object { $_ } | Sort-Object Tool | ForEach-Object { "$($_.Tool) $($_.Result)" }) -join ', ' }
    function Get-Reason([string[]]$Name) { ($Name | ForEach-Object { $entry = Get-TestEntry $_; if ($entry) { "$_=$($entry['state'])/$($entry['requestedBy'])" } else { "$_=" } }) -join ' ' }
    function Get-RecordText { if (Test-Path (Get-DFMachineRecordPath)) { "$([IO.File]::GetLastWriteTimeUtc((Get-DFMachineRecordPath)).Ticks) $([IO.File]::ReadAllText((Get-DFMachineRecordPath)))" } }
    # A tool with a setup script: $Body runs in it.
    function Set-TestScript([string]$Name, [string]$Body, [hashtable]$Field = @{}) {
        Set-TestSetupRecord $Name (@{ setup = @{ changes = @('does something') } } + $Field)
        Set-Content (Join-Path $script:Tools "$Name.setup.ps1") "$Body`nComplete-DFToolSetup -Name $Name"
    }
    function Get-Shell {
        $shell = [ordered]@{ Location = "$(Get-Location)"; Loaded = (Get-DFSessionTool -State Active) -join ','; Written = ((Get-DFEnvState).Written.GetEnumerator() | Sort-Object Name | ForEach-Object { "$($_.Name)=$($_.Value)" }) -join ';' }
        Get-ChildItem Env: | ForEach-Object { $shell["env $($_.Name)"] = $_.Value }
        Get-Alias | ForEach-Object { $shell["alias $($_.Name)"] = $_.Definition }
        foreach ($name in 'VerbosePreference', 'ErrorActionPreference', 'WhatIfPreference', 'ProgressPreference') { $shell[$name] = "$(Get-Variable $name -Scope Global -ValueOnly)" }
        ($shell.GetEnumerator() | ForEach-Object { "$($_.Name)=$($_.Value)" }) -join "`n"
    }
}

Describe 'Initialize-DFTool, for real' {
    BeforeEach { Start-TestPc }
    AfterEach { Stop-TestPc }

    Context 'what it does' {
        It 'adopts a tool that needs no changes: only the record knows' {
            Get-Short (Invoke-Test plain) | Should -Be 'plain Adopted'
            Get-Reason plain | Should -Be 'plain=ready/adopted'
            (Get-TestEntry plain)['source'] | Should -BeNullOrEmpty
            (Get-TestEntry plain)['program'] | Should -BeNullOrEmpty
            $script:Said | Should -Match '(?m)^plain was adopted\. No configuration changes were needed\.$'
        }
        It 'sets up one that needs it, and leaves the shell as it was' {
            $shell = Get-Shell
            Get-Short (Invoke-Test files) | Should -Be 'files Adopted'
            Test-Path (Join-Path $Env:XDG_CONFIG_HOME 'files') | Should -BeTrue
            Get-Reason files | Should -Be 'files=ready/adopted'
            (Get-TestEntry files)['undo'] | Should -BeNullOrEmpty
            $script:Said | Should -Match 'files was adopted\. Its configuration folder was created\.'
            Get-Shell | Should -Be $shell
        }
        It 'adopts two of three, and says what the third takes. A second time it changes nothing, not even the record' {
            Get-Short (Invoke-Test plain, files, gone) | Should -Be 'files Adopted, gone Missing, plain Adopted'
            $script:Said | Should -Match '(?m)^ *2 tools adopted\.$'
            $script:Said | Should -Match '(?m)^ *1 tool isn''t installed: gone \(Install-DFTool gone\)\.$'
            $record = Get-RecordText
            Get-Short (Invoke-Test plain, files, gone) | Should -Be 'files Ready, gone Missing, plain Ready'
            $script:Said | Should -Match '(?m)^ *2 tools already managed, with nothing to do\.$'
            Get-RecordText | Should -Be $record
            $null = Invoke-Test plain
            $script:Said | Should -Match '^plain is already managed, and its setup is complete\.'
            $script:Said | Should -Not -Match 'adopt existing tools'
        }
        It 'asks one question with -Confirm, and never one for each file' {
            Mock Test-DFInteractiveHost { $true }; $script:Asked = 0; Mock Read-DFInstallChoice { $script:Asked++; 'y' }
            Get-Short (Invoke-Test files @{ Confirm = $true }) | Should -Be 'files Adopted'
            $script:Asked | Should -Be 1
            Get-Short (Invoke-Test base @{ Confirm = $true; UseDefaults = $true }) | Should -Be 'base Adopted'
            $script:Asked | Should -Be 2
        }
        It 'changes nothing with -Confirm when nobody can answer' {
            { Initialize-DFTool files -Confirm -ToolsPath $script:Tools -ErrorAction Stop 6>$null } | Should -Throw '*nothing was changed*-Confirm*'
            Get-RecordText | Should -BeNullOrEmpty
        }
        It 'a managed tool whose program could be another tool''s is managed, not a guess' {
            foreach ($name in 'tealdeer', 'tlrc') { Set-TestRecord $name @{ executable = 'tldr.exe' } }; $null = New-TestProgram 'bin/tldr.exe'
            Set-TestEntry tealdeer @{ state = 'ready'; requestedBy = 'manual' }
            Get-Short (Invoke-Test tealdeer, tlrc) | Should -Be 'tealdeer Ready, tlrc Unknown'
            Show-Test tealdeer | Should -Match 'Already managed, with nothing to do: tealdeer'
        }
        It 'says what came along with the tool you asked for' {
            Get-Short (Invoke-Test needs) | Should -Be 'base Adopted, needs Adopted'
            $script:Said | Should -Match '(?m)^needs was adopted\. No configuration changes were needed\.\nbase was adopted, because needs needs it\. Its configuration folder was created\.$'
        }
        It 'makes new shells find a program whose folder isn''t on PATH, <Case>, and leaves PATH here' -ForEach @(
            @{ Case = 'when it''s adopted'; Entry = $null; Result = 'Adopted' }
            @{ Case = 'when it was managed already'; Entry = @{ state = 'ready'; requestedBy = 'config' }; Result = 'SetUp' }
        ) {
            $folder = ConvertTo-DFPath (Split-Path (New-TestProgram 'zip/zip.exe')); Set-TestRecord zip @{ programFolders = @('${PROGRAMFILES}/zip') }
            Mock Expand-DFNativePath { $folder } -ParameterFilter { $Template -eq '${PROGRAMFILES}/zip' }
            Mock Expand-DFNativePath { $Template } -ParameterFilter { $Template -ne '${PROGRAMFILES}/zip' }
            if ($Entry) { Set-TestEntry zip $Entry }
            $path = $Env:Path
            if ($Entry) { $null = Invoke-Test zip @{ WhatIf = $true }; $script:Said | Should -Match '(?m)^  zip  path    its folder isn''t on PATH\. New shells that load it will find it$' }
            Get-Short (Invoke-Test zip) | Should -Be "zip $Result"
            (Get-TestEntry zip)['programFolder'] | Should -Be $folder
            $Env:Path | Should -Be $path
            Get-Short (Invoke-Test zip) | Should -Be 'zip Ready'
        }
        It 'completes the setup of one that is managed: that isn''t adopting' {
            Set-TestEntry files @{ state = 'ready'; requestedBy = 'manual'; source = 'scoop' }
            Get-Short (Invoke-Test files) | Should -Be 'files SetUp'
            $script:Said | Should -Match 'files is already managed\. Its setup was completed\.'
            Get-Reason files | Should -Be 'files=ready/manual'
            (Get-TestEntry files)['source'] | Should -Be 'scoop'
        }
        It 'gives the same files and the same record, however the tools come in' {
            $ways = @(
                { Initialize-DFTool files, needs, plain -ToolsPath $script:Tools }
                { Initialize-DFTool -Name files, needs, plain -ToolsPath $script:Tools }
                { 'files', 'needs', 'plain' | Initialize-DFTool -ToolsPath $script:Tools }
                { 'files', 'needs', 'plain' | ForEach-Object { New-DFToolStatus -Name $_ -State Inactive } | Initialize-DFTool -ToolsPath $script:Tools }
            )
            $results = foreach ($way in $ways) {
                Remove-Item (Join-Path $script:Root 'xdg') -Recurse -Force; Set-DFTestXdg -Root (Join-Path $script:Root 'xdg')
                & $way *> $null
                "$((Get-ChildItem $Env:XDG_CONFIG_HOME -Recurse | ForEach-Object FullName) -join ';') $(Get-Reason files, needs, plain, base)"
                Restore-DFTestXdg
            }
            $results[0] | Should -Match 'files=ready/adopted needs=ready/adopted plain=ready/adopted base=ready/dependency'
            @($results | Select-Object -Unique).Count | Should -Be 1
        }
        It 'shows no note about marks or records' {
            $null = Invoke-Test plain, files, needs
            $script:Said | Should -Not -Match '(?i)\brecord|\bmark|dependency|requestedBy'
        }
    }

    Context 'the question' {
        BeforeEach { Mock Test-DFInteractiveHost { $true }; $script:Questions = @(); Mock Read-DFInstallChoice { $script:Questions += $Prompt; $script:Reply }; $script:Reply = 'y' }
        It 'is one for the whole list' {
            $null = 'plain', 'files', 'other' | Initialize-DFTool -ToolsPath $script:Tools *>&1
            $script:Questions | Should -Be 'Adopt 3 tools as planned above?'
            Get-Reason plain, files, other | Should -Be 'plain=ready/adopted files=ready/adopted other=ready/adopted'
        }
        It 'says so when it only completes a setup' {
            Set-TestEntry files @{ state = 'ready'; requestedBy = 'manual' }
            $null = Invoke-Test files; $null = Invoke-Test plain, files, base
            $script:Questions | Should -Be 'Complete the setup of files as planned above?', 'Adopt 2 tools as planned above?'
        }
        It 'names a single tool' { $null = Invoke-Test plain; $script:Questions | Should -Be 'Adopt plain as planned above?' }
        It 'changes nothing after a no' {
            $shell = Get-Shell; $script:Reply = 'n'
            Invoke-Test plain, files | Should -BeNullOrEmpty
            $script:Said | Should -Match 'nothing was changed'
            Test-Path (Get-DFMachineRecordPath) | Should -BeFalse
            Get-Shell | Should -Be $shell
        }
        It 'isn''t asked with <_>' -ForEach '-UseDefaults', '-Confirm:$false' {
            $null = Invoke-Test plain $(if ($_ -eq '-UseDefaults') { @{ UseDefaults = $true } } else { @{ Confirm = $false } })
            $script:Questions | Should -BeNullOrEmpty
            Get-Reason plain | Should -Be 'plain=ready/adopted'
        }
        It 'isn''t asked when there is nothing to do' { Set-TestEntry plain @{ state = 'ready'; requestedBy = 'manual' }; $null = Invoke-Test plain; $script:Questions | Should -BeNullOrEmpty }
    }

    Context 'just before it starts' {
        BeforeEach { Mock Test-DFInteractiveHost { $true }; Mock Read-DFInstallChoice { $null = . $script:Meanwhile; 'y' } }
        It 'leaves a program alone that was <Title> after the plan, with what needs it. The others go on' -ForEach @(
            @{ Title = 'removed'; Do = { Remove-Item "$script:Pc/bin/base.exe" }; Why = "isn't here any more" }
            @{ Title = 'replaced'; Do = { [IO.File]::WriteAllText("$script:Pc/bin/base.exe", 'another program') }; Why = 'was changed after the plan was made' }
        ) {
            $script:Meanwhile = $Do
            $rows = Invoke-Test needs, files
            Get-Short $rows | Should -Be 'base NotSetUp, files Adopted, needs Skipped'
            ($rows | Where-Object Tool -eq base).Detail | Should -Match ([regex]::Escape($Why))
            Get-Reason base, needs | Should -Be 'base= needs='
        }
    }

    Context 'why a tool is managed' {
        It 'your config, when it''s in Tools; another tool, when it only came along; you, for the rest' {
            Set-DFTestConfig @{ Tools = @('plain') }
            $null = Invoke-Test plain, needs
            Get-Reason plain, needs, base | Should -Be 'plain=ready/config needs=ready/adopted base=ready/dependency'
        }
        It 'was <Now>, and is <After> after adopting it' -ForEach @(
            @{ Now = 'manual'; After = 'manual' }, @{ Now = 'config'; After = 'config' }, @{ Now = 'adopted'; After = 'adopted' }, @{ Now = 'dependency'; After = 'adopted' }
        ) {
            Set-TestEntry plain @{ state = 'ready'; requestedBy = $Now; source = 'scoop' }
            $record = Get-RecordText
            Get-Short (Invoke-Test plain) | Should -Be 'plain Ready'
            Get-Reason plain | Should -Be "plain=ready/$After"
            if ($Now -eq $After) { Get-RecordText | Should -Be $record }
            (Get-TestEntry plain)['source'] | Should -Be 'scoop'
        }
        It 'keeps <Now> over <New>, either way round' -ForEach @(
            @{ Now = 'manual'; New = 'adopted'; Keeps = 'manual' }, @{ Now = 'adopted'; New = 'manual'; Keeps = 'manual' }
            @{ Now = 'config'; New = 'adopted'; Keeps = 'config' }, @{ Now = 'adopted'; New = 'config'; Keeps = 'adopted' }
            @{ Now = 'adopted'; New = 'adopted'; Keeps = 'adopted' }, @{ Now = 'adopted'; New = 'dependency'; Keeps = 'adopted' }
            @{ Now = 'dependency'; New = 'adopted'; Keeps = 'adopted' }, @{ Now = ''; New = 'adopted'; Keeps = 'adopted' }
            @{ Now = 'dependency'; New = 'config'; Keeps = 'config' }, @{ Now = 'config'; New = 'manual'; Keeps = 'manual' }, @{ Now = ''; New = 'dependency'; Keeps = 'dependency' }
        ) { Get-DFRequestMark -Now $Now -New $New | Should -Be $Keeps }
        It 'never changes what Sync-DFTool -Prune offers' {
            $db = Import-DFToolDb -ToolsPath $script:Tools
            Set-TestEntry other @{ state = 'ready'; requestedBy = 'config'; source = 'scoop' }
            $before = Get-DFSyncDropped -Selected @('files') -ToolDb $db
            $null = Invoke-Test other, plain
            Get-DFSyncDropped -Selected @('files') -ToolDb $db | Should -Be $before
            # In Tools for a while, and taken out again.
            Set-DFTestConfig @{ Tools = @('plain') }; $null = Install-DFTool -Pending -ToolsPath $script:Tools *>&1
            Get-DFSyncDropped -Selected @('files') -ToolDb $db | Should -Be $before
        }
    }

    Context 'the first tool on a PC' {
        It 'leaves no notice about new setup steps, as with Install-DFTool: <_>' -ForEach 'plain', 'data' {
            Set-TestRecord plain
            if ($_ -eq 'data') { Set-TestSetupRecord data }
            Initialize-DFTool $_ -ToolsPath $script:Tools *>$null
            (Get-DFMachineRecordState).SetupVersion | Should -Be (Get-DFSetupVersion)
            Test-DFNewSetupStep | Should -BeFalse
        }
        It 'leaves no such notice either when the first run only leaves a tool alone' {
            New-TestData data
            $null = Invoke-Test data @{ Existing = 'Skip' }
            $null = Invoke-Test plain
            (Get-DFMachineRecordState).SetupVersion | Should -Be (Get-DFSetupVersion)
            Test-DFNewSetupStep | Should -BeFalse
        }
        It 'writes no record when it does nothing' { $null = Invoke-Test gone; Test-Path (Get-DFMachineRecordPath) | Should -BeFalse }
        It 'leaves an older version as it is: the other tools still have their new steps to do' {
            Set-TestRecord plain
            Update-DFMachineRecord -SetupVersion 'older' { param([hashtable]$Tools) $Tools['other'] = @{ state = 'ready'; requestedBy = 'manual' } }
            Initialize-DFTool plain -ToolsPath $script:Tools *>$null
            (Get-DFMachineRecordState).SetupVersion | Should -Be 'older'
        }
    }

    Context 'your existing data' {
        BeforeEach { New-TestData data }
        It 'is followed with -Existing Follow, and nothing of it changes' {
            Get-Short (Invoke-Test data @{ Existing = 'Follow' }) | Should -Be 'data Adopted'
            (Get-Item (Join-Path $Env:XDG_CONFIG_HOME 'data')).LinkType | Should -Be 'Junction'
            Get-Content (Join-Path $script:DFTestNativeRoot 'HOME/.data/cfg') | Should -Be 'mine'
        }
        It 'keeps the tool waiting when nobody decides, and it says how' {
            Get-Short (Invoke-Test data) | Should -Be 'data Undecided'
            $script:Said | Should -Match "(?m)data wasn't adopted: it already has data in .*\.data\.$"
            $script:Said | Should -Match '(?m)^To use that data: Initialize-DFTool data -Existing Follow$'
            $script:Said | Should -Match '(?m)^To leave data alone: Initialize-DFTool data -Existing Skip$'
            (Invoke-Test data).Detail | Should -Match '\. Decide with Initialize-DFTool data -Existing Follow, or Skip$'
            Get-TestEntry data | Should -BeNullOrEmpty
        }
        It 'leaves the tool alone with -Existing Skip, and then stays so with <_>' -ForEach 'typing', 'piping', '-UseDefaults', '-Confirm:$false' {
            Get-Short (Invoke-Test data @{ Existing = 'Skip' }) | Should -Be 'data Skipped'
            $script:Said | Should -Match 'data was left alone, as you chose\.'
            $record = Get-RecordText
            $null = switch ($_) {
                'typing' { Invoke-Test data }
                'piping' { $script:Said = ('data' | Initialize-DFTool -ToolsPath $script:Tools *>&1 | ForEach-Object { "$_" }) -join "`n" }
                '-UseDefaults' { Invoke-Test data @{ UseDefaults = $true } }
                '-Confirm:$false' { Invoke-Test data @{ Confirm = $false } }
            }
            Get-RecordText | Should -Be $record
            $script:Said | Should -Match "data was left alone, as you decided earlier\.\s+To adopt it with your existing configuration: Initialize-DFTool data -Existing Follow"
            Get-Short (Invoke-Test data @{ Existing = 'Follow' }) | Should -Be 'data Adopted'
        }
        It 'of a managed tool: it stays managed while you decide, and leaving it alone says that it won''t load' {
            Set-DFTestConfig @{ Tools = @('data', 'base') }
            foreach ($name in 'data', 'base') { New-TestData $name; Set-TestEntry $name @{ state = 'ready'; requestedBy = 'manual' } }
            $null = Invoke-Test data
            $script:Said | Should -Match "(?m)^data is still managed, and its setup waits for your decision: it already has data in .*\.data\.$"
            $script:Said | Should -Match '(?m)^To leave data alone, so that new shells don''t load it: Initialize-DFTool data -Existing Skip$'
            $script:Said | Should -Not -Match "wasn't adopted"
            $null = Invoke-Test data @{ Existing = 'Skip' }
            $script:Said | Should -Match 'data was left alone, as you chose\. New shells won''t load it any more\.'
            $null = Invoke-Test base, plain @{ Existing = 'Skip' }
            $script:Said | Should -Match '1 tool left alone, as you decided: base \(new shells won''t load it any more\)\.'
        }
        It 'says every answer that fits in a list, and that -Existing isn''t used once, not for each tool' {
            New-TestData data; $null = New-Item -ItemType File -Force "$Env:XDG_CONFIG_HOME/data/cfg" -Value 'other'
            $null = Invoke-Test data, plain
            $script:Said | Should -Match 'Initialize-DFTool data -Existing Follow, KeepXdg or Skip'
            $null = Invoke-Test data, plain, other @{ Existing = 'Follow' }
            $script:Said | Should -Not -Match "isn't used"
            $null = Invoke-Test plain, other @{ Existing = 'Follow' }
            @($script:Said -split "`n" | Where-Object { $_ -match "isn't used" }).Count | Should -Be 1
            $script:Said | Should -Match "other and plain have no existing data left to decide about, so -Existing isn't used for them"
        }
        It 'is used where it is while a file can''t be linked, and the next time there is nothing to do' {
            Set-TestRecord data @{ xdg = @{ method = 'env'; vars = @{ INIT_DATA = '${XDG_CONFIG_HOME}/data/cfg' }; native = @{ INIT_DATA = @('${HOME}/.data/cfg') } } }
            Mock Test-DFDeveloperMode { $false }
            Show-Test data @{ Existing = 'Follow' } | Should -Not -Match '(?m)^\s*data\s+link'
            Get-Short (Invoke-Test data @{ Existing = 'Follow' }) | Should -Be 'data Adopted'
            $script:Said | Should -Match 'data was adopted\..* It uses your existing data in .*\.data\Wcfg\.'
            $script:Said | Should -Match 'turn on Developer Mode to let DotForge link'
            Get-Short (Invoke-Test data) | Should -Be 'data Ready'
            $script:Said | Should -Not -Match 'completed|Developer Mode'
        }
        It 'a tool that needs a skipped one waits, with -Existing too' {
            New-TestData base; Set-TestEntry base @{ state = 'skipped'; chosenBy = 'asked'; choice = 'Skip' }
            Get-Short (Invoke-Test needs, plain @{ Existing = 'Follow' }) | Should -Be 'needs Skipped, plain Adopted'
            (Get-TestEntry base)['state'] | Should -Be 'skipped'
        }
    }

    Context 'a setup that fails' {
        It 'is undone, the tools that need it aren''t adopted, and the others are' {
            Set-TestScript base 'Protect-DFSetupPath -Path "$Env:XDG_CONFIG_HOME/made"; Set-Content "$Env:XDG_CONFIG_HOME/made" x; throw "the disk said no"'
            $shell = Get-Shell
            $rows = Invoke-Test needs, files, base
            Get-Short $rows | Should -Be 'base NotSetUp, files Adopted, needs NotSetUp'
            Test-Path "$Env:XDG_CONFIG_HOME/made" | Should -BeFalse
            (Get-TestEntry base)['state'] | Should -Be 'not-set-up'
            Get-TestEntry needs | Should -BeNullOrEmpty
            $script:Said | Should -Match 'the disk said no'
            $script:Said | Should -Match '2 tools couldn''t be adopted: base, needs'
            Get-Shell | Should -Be $shell
        }
        It 'of a managed tool is no failed adoption, in a list too' {
            Set-TestScript base 'throw "no"'; Set-TestEntry base @{ state = 'ready'; requestedBy = 'manual' }
            $null = Invoke-Test base, plain
            $script:Said | Should -Match "1 tool is still managed, but its setup couldn't be completed: base\."
            $script:Said | Should -Not -Match "couldn't be adopted"
        }
        It 'leaves no empty variable behind' {
            Set-TestScript base 'throw "no"'
            $null = Install-DFTool base -ToolsPath $script:Tools *>&1
            Test-Path Env:INIT_BASE | Should -BeFalse
        }
        It 'can''t install, even when a setup script asks for it' {
            Mock Invoke-DFManagerCommand { & $script:RealManager -Operation $Operation -Manager $Manager -Argv $Argv }
            Set-TestScript base 'Invoke-DFManagerCommand -Operation install -Manager ([pscustomobject]@{ name = "scoop" }) -Argv "scoop", "install", "x"'
            Get-Short (Invoke-Test base) | Should -Be 'base NotSetUp'
            $script:Said | Should -Match 'nothing is installed or uninstalled while tools are adopted or released'
            $script:Said | Should -Match 'To fix .*Initialize-DFTool base'
            Should -Invoke Invoke-DFNativeCommand -Times 0
        }
        It 'downloads nothing when what it had is gone since the plan' {
            Set-TestScript base 'if (Request-DFSetupDownload -Tool $Tool) { Set-Content "$Env:XDG_CONFIG_HOME/downloaded" x }'
            $record = Get-Content (Join-Path $script:Tools 'base.json') -Raw | ConvertFrom-Json -AsHashtable
            $record['setup']['downloads'] = @{ what = 'its channels'; unless = '${INIT_BASE}/cable' }
            $record | ConvertTo-Json -Depth 8 | Set-Content (Join-Path $script:Tools 'base.json')
            $channels = Join-Path $Env:XDG_CONFIG_HOME 'base/cable/a.toml'; $null = New-Item -ItemType File -Force $channels -Value x
            Mock Test-DFInteractiveHost { $true }; Mock Read-DFInstallChoice { Remove-Item (Split-Path $channels) -Recurse -Force; 'y' }
            Get-Short (Invoke-Test base) | Should -Be 'base NotSetUp'
            $script:Said | Should -Match 'its setup needs a download: its channels'
            Test-Path "$Env:XDG_CONFIG_HOME/downloaded" | Should -BeFalse
        }
        It 'leaves a tool alone that another shell is setting up' {
            Set-TestEntry files @{ state = 'not-set-up'; undo = @{ run = 'x'; process = '1 1'; before = @{}; steps = @() } }
            Mock Test-DFSetupBusy { $true }
            Get-Short (Invoke-Test files, plain) | Should -Be 'files NotSetUp, plain Adopted'
            $script:Said | Should -Match 'another shell is setting it up'
        }
    }

    Context 'an earlier run that was cut off' {
        It 'is put back first, and then the tool is adopted' {
            $made = ConvertTo-DFPath (Join-Path $Env:XDG_CONFIG_HOME 'half'); $step = New-DFSetupUndoStep -Kind folder -Path $made -Tool files; $null = New-Item -ItemType Directory $made
            Set-TestEntry files @{ state = 'not-set-up'; undo = @{ run = 'x'; process = ''; before = @{}; steps = @($step) } }
            Get-Short (Invoke-Test files) | Should -Be 'files Adopted'
            Test-Path $made | Should -BeFalse
            $script:Said | Should -Match 'files: an earlier setup was cut off\. It is put back now\.'
        }
        It 'isn''t touched when another one takes a package manager' {
            Set-TestEntry files @{ state = 'not-set-up'; undo = @{ run = 'x'; process = ''; before = @{}; steps = @() } }
            Set-TestEntry other @{ state = 'not-set-up'; undo = @{ run = 'x'; process = ''; before = @{}; steps = @(); installed = @{ manager = 'scoop'; source = 'scoop'; id = 'other'; done = $true } } }
            $record = Get-RecordText
            { Invoke-Test files, plain } | Should -Throw '*Run Install-DFTool other first*'
            Get-RecordText | Should -Be $record
        }
    }

    Context 'the shell' {
        It 'is where it was, with its own preferences, after a script that changes them' {
            Set-TestScript base 'Set-Location $Env:XDG_CONFIG_HOME; $global:VerbosePreference = "Continue"; $Env:INIT_NEW = "x"; $Env:Path += ";C:\x"; Remove-Item Env:INIT_OLD'
            $Env:INIT_OLD = 'kept'
            $shell = Get-Shell
            try { Get-Short (Invoke-Test base) | Should -Be 'base Adopted'; Get-Shell | Should -Be $shell } finally { $global:VerbosePreference = 'SilentlyContinue'; Set-DFProcessVariable -Name INIT_OLD -Value $null }
        }
        It 'is the same when what reads the results stops early' {
            $shell = Get-Shell
            (Initialize-DFTool files, plain -PassThru -ToolsPath $script:Tools 6>$null | Select-Object -First 1).Result | Should -Be 'Adopted'
            Get-Shell | Should -Be $shell
        }
        It 'is put back before the next command in the pipeline works in it' {
            $null = Initialize-DFTool files -PassThru -ToolsPath $script:Tools 6>$null | ForEach-Object { $Env:INIT_NEW = $_.Result; "$(Test-Path Env:INIT_FILES)" } | Tee-Object -Variable seen
            "$Env:INIT_NEW $seen" | Should -Be 'Adopted False'
            Set-DFProcessVariable -Name INIT_NEW -Value $null
        }
        It 'is the same after an error nobody expected' {
            Mock Set-DFSetupCheckResult { $Env:INIT_NEW = 'x'; throw 'unexpected' }; $shell = Get-Shell
            { Initialize-DFTool files -ToolsPath $script:Tools *> $null } | Should -Throw 'unexpected'
            Get-Shell | Should -Be $shell
        }
        It 'keeps a tool that is loaded as it is' {
            Register-DFTestTool -Name files -ToolsPath $script:Tools 3>$null 6>$null
            $Env:INIT_FILES | Should -Not -BeNullOrEmpty
            $shell = Get-Shell
            # Its setup has something to add since.
            Set-TestSetupRecord files @{ setup = @{ seed = @{ '${XDG_CONFIG_HOME}/files/new.conf' = 'plain.json' } } }
            Get-Short (Invoke-Test files) | Should -Be 'files SetUp'
            Test-Path (Join-Path $Env:XDG_CONFIG_HOME 'files/new.conf') | Should -BeTrue
            Get-Shell | Should -Be $shell
        }
        It 'knows about the tool at once: managed and not loaded, and Register-DFTool loads it' {
            $script:DFSessionToolsPath = $script:Tools
            Set-DFTestConfig @{ Tools = @() }
            $null = Invoke-Test files
            $row = Get-DFToolStatus files
            "$($row.Managed) $($row.Loaded)" | Should -Be 'True False'
            Register-DFTool -Name files -ToolsPath $script:Tools *> $null
            "$((Get-DFToolStatus files).Loaded) $($Env:INIT_FILES)" | Should -Be "True $(ConvertTo-DFPath (Join-Path $Env:XDG_CONFIG_HOME 'files'))"
        }
    }

    Context 'a tool that still needs something' {
        It 'is adopted, and it says which command finishes it. A second time nothing changes' {
            Set-TestRecord checked @{ verify = @(@{ path = '${XDG_DATA_HOME}/none'; message = 'there is no default version'; finish = @{ tool = 'plain'; source = 'scoop' } }) }; $null = New-TestProgram 'bin/checked.exe'
            Get-Short (Invoke-Test checked) | Should -Be 'checked NeedsAction'
            Get-Reason checked | Should -Be 'checked=needs-action/adopted'
            $script:Said | Should -Match 'checked was adopted, and it still needs something: there is no default version; Install-DFTool checked can install plain from scoop'
            $record = Get-RecordText
            $null = Invoke-Test checked
            Get-RecordText | Should -Be $record
        }
    }

    Context 'what a new shell does with them' {
        It 'says that none is selected, and where to change that: <Title>' -ForEach @(
            @{ Title = 'settings from Start-DFSession'; File = $false; Place = 'in the settings you pass to Start-DFSession' }
            @{ Title = 'a config file'; File = $true; Place = 'config\.psd1' }
        ) {
            if ($File) { $null = New-Item -ItemType File -Force (Get-DFConfigFilePath) -Value "@{ Tools = @('other', '+manual') }" } else { Set-DFTestConfig @{ Tools = @('other', '+manual') } }
            $null = Invoke-Test plain
            $script:Said | Should -Match "To use it in this shell: Register-DFTool plain\nTo load it in every shell: add 'plain' to Tools .*$Place"
            $null = Invoke-Test files, base
            $script:Said | Should -Match 'Your configuration selects none of these tools\.'
            $script:Said | Should -Match "(?m)To load a tool in every shell, add its name to Tools .*$Place\.$"
            $script:Said | Should -Match 'To use one in this shell: Register-DFTool <name>'
        }
        It 'says that it loads, with <Title>' -ForEach @(
            @{ Title = 'its name in Tools'; Tools = @('plain') }, @{ Title = '+managed'; Tools = @('+managed') }
        ) {
            Set-DFTestConfig @{ Tools = $Tools }
            $null = Invoke-Test plain
            $script:Said | Should -Match '(?m)^plain was adopted, and will load in your next shell\. No configuration changes were needed\.$'
            $script:Said | Should -Not -Match 'To load it in every shell'
        }
        It 'says which of them load, when some do' {
            Set-DFTestConfig @{ Tools = @('plain') }
            $null = Invoke-Test plain, files
            $script:Said | Should -Match 'Your next shell loads 1 of these tools: plain\.'
        }
        It 'says so when they all do' { Set-DFTestConfig @{ Tools = @('+managed') }; $null = Invoke-Test plain, files; $script:Said | Should -Match 'Your next shell loads all of these tools\.' }
        It 'doesn''t say "all" when some of the tools you named weren''t adopted' {
            Set-DFTestConfig @{ Tools = @('plain', 'files', 'gone') }; $null = Invoke-Test plain, files, gone
            $script:Said | Should -Match 'Your next shell loads 2 of these tools: plain, files\.'
        }
        It 'says of a completed setup that the tool will load, not the setup' {
            Set-DFTestConfig @{ Tools = @('files') }; Set-TestEntry files @{ state = 'ready'; requestedBy = 'config' }
            $null = Invoke-Test files
            $script:Said | Should -Match '(?m)^files is already managed\. Its setup was completed\. It will load in your next shell\.$'
        }
        It '-Requested says why there is nothing to adopt: <Title>' -ForEach @(
            @{ Title = 'no config file'; Do = { $script:DFSessionConfigured = $false }; Why = "you have no configuration yet" }
            @{ Title = 'nothing in Tools'; Do = { Set-DFTestConfig @{ Tools = @() } }; Why = 'your configuration asks for no tools' }
            @{ Title = 'only what is managed, and nothing is'; Do = { Set-DFTestConfig @{ Tools = @('+managed') } }; Why = 'your configuration asks for no tools' }
        ) {
            . $Do
            $text = (Initialize-DFTool -Requested -ToolsPath $script:Tools *>&1 | ForEach-Object { "$_" }) -join "`n"
            $text | Should -Match "there's nothing to adopt: $Why\. To adopt tools by name: Initialize-DFTool bat\. Get-DFToolStatus -Adoptable lists them\."
        }
        It 'says what is in the way: <Title>' -ForEach @(
            @{ Title = 'ExcludeTools'; Config = @{ Tools = @('+managed'); ExcludeTools = @('plain') }; Text = "New shells won't load plain, because it's in ExcludeTools\." }
            @{ Title = 'a tool it needs is excluded since'; Config = @{ Tools = @('icons'); NerdFont = $false }; Text = 'A new shell will leave it out, because icons are off' }
        ) {
            Set-DFTestConfig $Config
            Set-TestRecord icons @{ nerdFont = 'required' }; $null = New-TestProgram 'bin/icons.exe'
            $null = Invoke-Test $(if ($Config['NerdFont'] -eq $false) { 'icons' } else { 'plain' })
            $script:Said | Should -Match $Text
        }
        It 'keeps what you installed by name when the config has no Tools line yet' {
            Set-TestEntry other @{ state = 'ready'; requestedBy = 'manual' }
            $null = New-Item -ItemType File -Force (Get-DFConfigFilePath) -Value '@{ NerdFont = $true }'
            $null = Invoke-Test plain
            $script:Said | Should -Match "To load it in every shell: add a line to .*config\.psd1: Tools = @\('\+manual', 'plain'\)"
        }
        It 'without a config file, it gives the line to write' {
            $script:DFSessionConfigured = $false
            $null = Invoke-Test plain
            $script:Said | Should -Match "(?m)To load it in every shell: make .*config\.psd1 with this line: @\{ Tools = @\('plain'\) \}$"
            $null = Invoke-Test files, base
            $script:Said | Should -Match "(?m)You have no configuration yet, so new shells don't load these tools\.$"
            $script:Said | Should -Match "(?m)make .*config\.psd1 with the names you want in a line like this: @\{ Tools = @\('files', 'base'\) \}$"
        }
    }
}
