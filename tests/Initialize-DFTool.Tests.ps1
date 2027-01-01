#Requires -Version 7.2
# Adopting tools that are on this PC already: docs/superpowers/specs/2027-01-01-set-up-existing-tools-design.md.
Set-StrictMode -Version Latest
BeforeAll {
    . "$PSScriptRoot/TestSupport.ps1"
    foreach ($f in Get-DFTestModuleFile) { . $f }

    function Set-TestRecord([string]$Name, [hashtable]$Field = @{}) {
        $record = @{ name = $Name; executable = "$Name.exe"; packages = @{ scoop = $Name } }
        foreach ($key in $Field.Keys) { $record[$key] = $Field[$key] }
        $record | ConvertTo-Json -Depth 8 | Set-Content (Join-Path $script:Tools "$Name.json")
    }
    # A tool with a folder of its own to make, and a place where you may already have data.
    function Set-TestSetupRecord([string]$Name, [hashtable]$Field = @{}) {
        $variable = "INIT_$($Name.ToUpperInvariant())"
        Set-TestRecord $Name (@{ xdg = @{ method = 'env'; vars = @{ $variable = "`${XDG_CONFIG_HOME}/$Name" }; native = @{ $variable = @("`${HOME}/.$Name") }; dirs = @("`${XDG_CONFIG_HOME}/$Name") } } + $Field)
    }
    function New-TestProgram([string]$Relative, [string]$Text = 'program') {
        $path = ConvertTo-DFPath (Join-Path $script:Pc $Relative)
        $null = [IO.Directory]::CreateDirectory((Split-Path $path)); [IO.File]::WriteAllText($path, $Text); $path
    }
    function New-TestData([string]$Name) { $path = Join-Path $script:DFTestNativeRoot "HOME/.$Name/cfg"; $null = New-Item -ItemType File -Force $path -Value 'mine' }
    function Get-TestEntry([string]$Name) { (Get-DFMachineRecordState).Tools[$Name] }
    function Set-TestEntry([string]$Name, [hashtable]$Entry) { Update-DFMachineRecord { param([hashtable]$Tools) $Tools[$Name] = $Entry } }
    # Everything the command says, and its results.
    function Show-Test([object[]]$Name, [hashtable]$With = @{}) { (Initialize-DFTool -Name $Name @With -WhatIf -ToolsPath $script:Tools *>&1 | ForEach-Object { "$_" }) -join "`n" }
    function Get-TestTree { (Get-ChildItem $script:Root -Recurse -Force | ForEach-Object { "$($_.FullName)|$([IO.File]::GetLastWriteTimeUtc($_.FullName).Ticks)" }) -join "`n" }
}

Describe 'Initialize-DFTool' {
    BeforeEach {
        $script:Root = Join-Path $TestDrive ([guid]::NewGuid())
        Set-DFTestXdg -Root (Join-Path $script:Root 'xdg'); Reset-DFTestSession; Set-DFTestConfig $null
        Get-ChildItem $script:DFTestNativeRoot -Recurse -Force -ErrorAction Ignore | Where-Object Name -match '^\.(data|base|files)$' | Remove-Item -Recurse -Force
        $script:Tools = Join-Path $script:Root 'Tools'; $null = New-Item -ItemType Directory -Force $script:Tools
        $script:Pc = Join-Path $script:Root 'pc'
        $script:SavedPath = $Env:Path; $script:SavedModules = $Env:PSModulePath
        $null = [IO.Directory]::CreateDirectory("$script:Pc/bin"); $null = [IO.Directory]::CreateDirectory("$script:Pc/modules")
        $Env:Path = "$script:Pc\bin"; $Env:PSModulePath = "$script:Pc\modules"
        $script:DFToolAvailability = @{}
        Set-TestRecord scoop @{ packages = @{}; installs = @{ from = 'scoop'; install = @('scoop', 'install', '{id}') } }
        Set-TestRecord plain; Set-TestRecord other; Set-TestRecord gone
        Set-TestSetupRecord files; Set-TestSetupRecord data; Set-TestSetupRecord base
        Set-TestRecord needs @{ requires = @('base') }
        foreach ($name in 'plain', 'other', 'files', 'data', 'base', 'needs', 'scoop') { $null = New-TestProgram "bin/$name.exe" }
        Mock Invoke-DFManagerCommand { throw 'a package manager was started' }
        Mock Test-DFInteractiveHost { $false }
    }
    AfterEach {
        $Env:Path = $script:SavedPath; $Env:PSModulePath = $script:SavedModules
        foreach ($name in 'FILES', 'DATA', 'BASE') { [Environment]::SetEnvironmentVariable("INIT_$name", $null, 'Process') }
        foreach ($name in 'files', 'data', 'base') { Set-DFToolLinkState -Name $name }
        $script:DFToolAvailability = @{}; Set-DFTestConfig $null; Restore-DFTestXdg; Reset-DFTestSession
        Should -Invoke Invoke-DFManagerCommand -Times 0
    }

    Context 'what it takes' {
        BeforeAll { function Get-TestNames { $script:Asked = $null; Mock Invoke-DFInitializeCommand { $script:Asked = $Name; $script:AskedFor = $Requested } } }
        BeforeEach { Get-TestNames }
        It 'names, by position, with -Name and piped' {
            Initialize-DFTool plain, other; $script:Asked | Should -Be 'plain', 'other'
            Initialize-DFTool -Name plain, other; $script:Asked | Should -Be 'plain', 'other'
            'plain', 'other' | Initialize-DFTool; $script:Asked | Should -Be 'plain', 'other'
            "plain`n`n other " -split "`n" | Initialize-DFTool; $script:Asked | Should -Be 'plain', 'other'
        }
        It 'objects that stand for a tool: <Title>' -ForEach @(
            @{ Title = 'the status'; Make = { New-DFToolStatus -Name plain -State Inactive } }
            @{ Title = 'the status, as a list shows it'; Make = { $row = New-DFToolStatus -Name plain -State Inactive; Set-DFStatusLook -Row $row -Look Facts; $row } }
            @{ Title = 'the status after Select-Object'; Make = { New-DFToolStatus -Name plain -State Inactive | Select-Object Name, State } }
            @{ Title = 'the status after Where-Object'; Make = { New-DFToolStatus -Name plain -State Inactive | Where-Object Name -eq plain } }
            @{ Title = 'Get-DFTool'; Make = { [pscustomobject]@{ name = 'plain'; executable = 'plain.exe' } } }
            @{ Title = 'CSV'; Make = { "Name,Note`nplain,x" | ConvertFrom-Csv } }
            @{ Title = 'JSON'; Make = { '{ "name": "plain" }' | ConvertFrom-Json } }
            @{ Title = 'a status that was saved to a file'; Make = { $file = Join-Path $TestDrive 's.xml'; New-DFToolStatus -Name plain -State Inactive | Export-Clixml $file; Import-Clixml $file } }
        ) { & $Make | Initialize-DFTool; $script:Asked | Should -Be 'plain' }
        It 'nothing else, and then it stops before anything happens: <Title>' -ForEach @(
            @{ Title = 'a file'; Make = { Get-Item "$script:Pc/bin/plain.exe" } }
            @{ Title = 'a folder'; Make = { New-Item -ItemType Directory "$script:Pc/plain" } }
            @{ Title = 'a file, only its name selected'; Make = { Get-Item "$script:Pc/bin/plain.exe" | Select-Object Name } }
            @{ Title = 'a file that was saved'; Make = { $file = Join-Path $TestDrive 'f.xml'; Get-Item "$script:Pc/bin/plain.exe" | Export-Clixml $file; Import-Clixml $file } }
            @{ Title = 'a process'; Make = { Get-Process -Id $PID } }
            @{ Title = 'a command'; Make = { Get-Command Get-Item } }
            @{ Title = 'a module'; Make = { Get-Module Microsoft.PowerShell.Management } }
            @{ Title = 'a group of tools'; Make = { @(Get-DFToolGroup)[0] } }
            @{ Title = 'a group of tools after Select-Object'; Make = { Get-DFToolGroup | Select-Object -First 1 } }
            @{ Title = 'a file from a CSV file'; Make = { $file = Join-Path $TestDrive 'f.csv'; Get-Item "$script:Pc/bin/plain.exe" | Export-Csv $file -IncludeTypeInformation; Import-Csv $file } }
            @{ Title = 'an object without a name'; Make = { [pscustomobject]@{ Tool = 'plain' } } }
            @{ Title = 'a name that isn''t text'; Make = { [pscustomobject]@{ Name = 3 } } }
            @{ Title = 'a number'; Make = { 3 } }
        ) {
            $wrong = & $Make
            { 'plain', $wrong, 'other' | Initialize-DFTool } | Should -Throw '*takes names of tools, or what Get-DFToolStatus*'
            $script:Asked | Should -BeNullOrEmpty
        }
        It 'an empty list, and says that there''s nothing to adopt' {
            foreach ($empty in @(), $null, @('')) { $text = $empty | Initialize-DFTool *>&1 | Out-String; $text | Should -Match 'nothing to adopt' }
            $script:Asked | Should -BeNullOrEmpty
        }
        It 'nothing at all is a mistake, and it says what to type' { { Initialize-DFTool -ErrorAction Stop } | Should -Throw '*Initialize-DFTool bat*-Requested*' }
        It '-Requested instead of names, not with them' {
            Initialize-DFTool -Requested; $script:AskedFor | Should -BeTrue
            { Initialize-DFTool plain -Requested } | Should -Throw
        }
    }

    Context 'the preview' {
        It 'has a line for each tool, the counts, and what it won''t do' {
            Set-TestRecord loads @{ setup = @{ changes = @(); downloads = @{ what = 'its channels'; unless = '${LOADS_HOME}/cable' } }; xdg = @{ method = 'env'; vars = @{ LOADS_HOME = '${XDG_DATA_HOME}/loads' } } }
            Set-Content (Join-Path $script:Tools 'loads.setup.ps1') '# x'; $null = New-TestProgram 'bin/loads.exe'
            New-TestData data
            $text = Show-Test plain, files, data, gone, loads, other
            $text | Should -Match '^DotForge: adopt existing tools'
            $text | Should -Match '(?m)^  files +folder +\S+files$'
            $text | Should -Match '(?m)^  data +asks +about your existing data in '
            $text | Should -Match '(?m)^  gone +missing +Install-DFTool gone$'
            $text | Should -Match '(?m)^  loads +needs +a download: its channels\. Install-DFTool loads$'
            $text | Should -Match '(?m)^  No configuration changes needed: other, plain$'
            $text | Should -Match '(?m)^  2  Adopt without configuration changes$'
            $text | Should -Match '(?m)^  1  Adopt and create configuration files$'
            $text | Should -Match '(?m)^  1  Needs your decision about existing data: data$'
            $text | Should -Match '(?m)^  1  Needs a download, and is skipped: loads$'
            $text | Should -Match "(?m)^  1  Isn't installed: gone$"
            $text | Should -Match 'No software will be installed, updated or removed\.'
            $text | Should -Match 'Your current shell will stay as it is\.'
        }
        It 'has no counts for one tool' {
            $text = Show-Test plain
            $text | Should -Match 'No configuration changes needed: plain'
            $text | Should -Not -Match 'Adopt without'
        }
        It 'changes nothing: no file, no variable, and not the record' {
            $before = Get-TestTree; $variables = Get-ChildItem Env: | Out-String
            $null = Show-Test plain, files, needs, gone
            Get-TestTree | Should -Be $before
            Get-ChildItem Env: | Out-String | Should -Be $variables
            Test-Path (Get-DFMachineRecordPath) | Should -BeFalse
        }
        It 'takes no older record over' {
            $old = Join-Path $Env:XDG_STATE_HOME 'dotforge/setup-state.json'; $null = New-Item -ItemType File -Force $old -Value '{ "plain": { "completedAt": "x" } }'
            $null = Show-Test plain
            Test-Path $old | Should -BeTrue
            Test-Path (Get-DFMachineRecordPath) | Should -BeFalse
        }
        It 'says when a tool is managed already' {
            Set-TestEntry plain @{ state = 'ready'; requestedBy = 'manual' }
            Show-Test plain | Should -Match 'Already managed, with nothing to do: plain'
            Show-Test plain, other | Should -Match '(?m)^  1  Already managed, with nothing to do$'
        }
        It 'stops at a mistake in the config' {
            $null = New-Item -ItemType File -Force (Get-DFConfigFilePath) -Value '@{ Tools = @('
            $script:DFSessionConfigured = $false
            { Initialize-DFTool plain -WhatIf -ToolsPath $script:Tools -ErrorAction Stop } | Should -Throw '*nothing was changed*mistake*'
        }
        It 'leaves the config of this shell as it was' {
            Set-DFTestConfig $null; $null = New-Item -ItemType File -Force (Get-DFConfigFilePath) -Value "@{ Tools = @('plain') }"
            $script:DFConfigFromFile = $true; $script:DFSessionConfigured = $true
            $null = Show-Test plain
            @(Get-DFConfig Tools) | Should -Not -Contain 'plain'
        }
    }

    Context 'which tools' {
        It 'each once, whatever its capitals and however it''s named, and one warning for what it doesn''t know' {
            $script:Warned = @()
            $text = ('plain', 'PLAIN', 'nope', 'other', 'nada' | Initialize-DFTool -WhatIf -ToolsPath $script:Tools -WarningVariable script:Warned 3>$null 6>&1 | ForEach-Object { "$_" }) -join "`n"
            $text | Should -Match 'No configuration changes needed: other, plain$|No configuration changes needed: other, plain\n'
            @($script:Warned).Count | Should -Be 1
            "$script:Warned" | Should -Match "doesn't know nada, nope"
        }
        It 'only the name of an object counts, not what it says about the tool' {
            $row = New-DFToolStatus -Name gone -State Inactive; $row.Installed = $true; $row.Path = 'C:\x\gone.exe'; $row.Source = 'scoop'
            ($row | Initialize-DFTool -WhatIf -ToolsPath $script:Tools *>&1 | ForEach-Object { "$_" }) -join "`n" | Should -Match 'gone +missing'
        }
        It '-Requested takes what a new shell asks for, with what that needs' {
            Set-DFTestConfig @{ Tools = @('needs', 'plain', 'gone'); ExcludeTools = @('plain') }
            $text = (Initialize-DFTool -Requested -WhatIf -ToolsPath $script:Tools *>&1 | ForEach-Object { "$_" }) -join "`n"
            $text | Should -Match 'base +needed +by needs'
            $text | Should -Match 'gone +missing'
            $text | Should -Not -Match 'plain'
        }
        It 'a tool of your own, without a package source' {
            Set-TestRecord mine @{ packages = @{} }; $null = New-TestProgram 'bin/mine.exe'
            Show-Test mine | Should -Match 'No configuration changes needed: mine'
        }
    }

    Context 'what it isn''t certain about' {
        It 'two tools with one program name' {
            Set-TestRecord tealdeer @{ executable = 'tldr.exe' }; Set-TestRecord tlrc @{ executable = 'tldr.exe' }; $null = New-TestProgram 'bin/tldr.exe'
            Show-Test tealdeer | Should -Match "tealdeer +unknown +tldr\.exe found; it could also be tlrc's\. If it's tealdeer: Install-DFTool tealdeer"
        }
        It 'one that a package manager may have installed, which isn''t loaded' {
            Set-TestRecord crab @{ packages = @{}; installs = @{ from = 'crates'; install = @('crab', '{id}'); foundAfterLoad = $true } }; $null = New-TestProgram 'bin/crab.exe'
            Set-TestRecord sd @{ packages = @{ crates = 'sd' } }
            Mock Enable-DFToolNeed { throw 'a package manager was loaded' }
            Show-Test sd | Should -Match "sd +unknown +crab may have installed it, and isn't loaded in this shell\. Register-DFTool crab, then try again"
            Should -Invoke Enable-DFToolNeed -Times 0
        }
        It 'a folder in quotes on PATH: it says what to correct' {
            $null = New-TestProgram 'quoted/lost.exe'; Set-TestRecord lost; $Env:Path += ";`"$script:Pc\quoted`""
            Show-Test lost | Should -Match 'lost +problem +it''s installed in .*quoted, which is in quotes on PATH.*take the quotes out of PATH'
        }
        It 'a program in a folder that its record names is adopted' {
            $folder = ConvertTo-DFPath (Split-Path (New-TestProgram 'zip/zip.exe')); Set-TestRecord zip @{ programFolders = @('${PROGRAMFILES}/zip') }
            Mock Expand-DFNativePath { $folder } -ParameterFilter { $Template -eq '${PROGRAMFILES}/zip' }
            Mock Expand-DFNativePath { $Template } -ParameterFilter { $Template -ne '${PROGRAMFILES}/zip' }
            Show-Test zip | Should -Match 'No configuration changes needed: zip'
        }
        It 'a program that no new shell would find isn''t' {
            $program = New-TestProgram 'far/far.exe'; Set-TestRecord far
            Set-TestEntry far @{ source = 'scoop'; program = @{ path = $program; stamp = (Get-DFFileStamp -Path $program) } }
            Show-Test far | Should -Match 'far +problem +.*its folder isn''t on PATH'
        }
    }

    Context 'what a tool needs' {
        It 'comes along, before it, with who needs it' { Show-Test needs | Should -Match '(?s)base +needed +by needs\s+folder .*No configuration changes needed: needs' }
        It 'holds it back when it''s <Title>, and it says what to do' -ForEach @(
            @{ Title = 'not installed'; Make = { Remove-Item "$script:Pc/bin/base.exe" }; Text = 'needs base, which isn''t installed: Install-DFTool base' }
            @{ Title = 'excluded'; Make = { Mock Get-DFExcludedToolNames { 'base' } }; Text = 'needs base, which is in ExcludeTools' }
            @{ Title = 'left alone'; Make = { Set-TestEntry base @{ state = 'skipped'; chosenBy = 'asked' } }; Text = 'needs base, which you decided to leave alone: Initialize-DFTool base -Existing Follow' }
            @{ Title = 'undecided, and -Existing isn''t about it'; Make = { New-TestData base }; Text = 'on base' }
            @{ Title = 'uncertain'; Make = { Set-TestRecord twin @{ executable = 'base.exe' } }; Text = 'needs base, which may not be here: base.exe found; it could also be twin''s' }
        ) {
            . $Make
            $said = Show-Test needs, other
            $said | Should -Match "needs +waits +$([regex]::Escape($Text))"
            $said | Should -Match 'No configuration changes needed: other'
        }
        It 'holds it back when it needs a download' {
            Set-TestRecord base @{ setup = @{ changes = @(); downloads = @{ what = 'its data'; unless = '${INIT_BASE}/x' } }; xdg = @{ method = 'env'; vars = @{ INIT_BASE = '${XDG_DATA_HOME}/base' } } }
            Set-Content (Join-Path $script:Tools 'base.setup.ps1') '# x'
            $text = Show-Test needs
            $text | Should -Match '(?s)base +needed +by needs\s+needs +a download: its data\. Install-DFTool base'
            $text | Should -Match 'needs +waits +on base'
        }
        It 'a check that fails names the command, and nothing is offered' {
            Set-TestRecord checked @{ verify = @(@{ path = '${XDG_DATA_HOME}/none'; message = 'there is no default version'; finish = @{ tool = 'plain'; source = 'scoop' } }) }; $null = New-TestProgram 'bin/checked.exe'
            Mock Test-DFInteractiveHost { $true }; Mock Read-DFInstallChoice { throw 'it asked' }
            Show-Test checked | Should -Match 'checked: there is no default version; Install-DFTool checked can install plain from scoop'
        }
    }

    Context 'a tool you decided to leave alone' {
        BeforeEach { New-TestData data; Set-TestEntry data @{ state = 'skipped'; chosenBy = 'asked'; chosenAt = 'x' } }
        It 'stays so, however you select it: <Title>' -ForEach @(
            @{ Title = 'typed'; Run = { Initialize-DFTool data -WhatIf -ToolsPath $script:Tools } }
            @{ Title = 'piped'; Run = { 'data' | Initialize-DFTool -WhatIf -ToolsPath $script:Tools } }
            @{ Title = '-UseDefaults'; Run = { Initialize-DFTool data -UseDefaults -WhatIf -ToolsPath $script:Tools } }
            @{ Title = 'when someone can answer'; Run = { Mock Test-DFInteractiveHost { $true }; Mock Read-DFInstallChoice { throw 'it asked' }; Initialize-DFTool data -WhatIf -ToolsPath $script:Tools } }
        ) {
            $text = (& $Run *>&1 | ForEach-Object { "$_" }) -join "`n"
            $text | Should -Match 'data +skipped +left alone, as you decided earlier\. To adopt it with your existing configuration: Initialize-DFTool data -Existing Follow'
        }
        It '-Existing changes that' { Show-Test data @{ Existing = 'Follow' } | Should -Match 'data +link +' }
        It 'a skip from the config ends when the config says something else' {
            Set-TestEntry data @{ state = 'skipped'; chosenBy = 'config'; chosenAt = 'x' }
            Set-DFTestConfig @{ ExistingData = @{ data = 'Follow' } }
            Show-Test data | Should -Match 'data +link +'
        }
    }

    Context 'an earlier run that was cut off' {
        It 'stops when putting it back takes a package manager, for the preview too' {
            Set-TestEntry other @{ state = 'not-set-up'; undo = @{ run = 'x'; process = ''; steps = @(); before = @{}; installed = @{ manager = 'scoop'; source = 'scoop'; id = 'other'; done = $true } } }
            { Initialize-DFTool plain -WhatIf -ToolsPath $script:Tools -ErrorAction Stop } | Should -Throw '*other*cut off*Install-DFTool other*'
        }
        It 'says what it will put back, and the preview leaves it' {
            Set-TestEntry files @{ state = 'not-set-up'; undo = @{ run = 'x'; process = ''; before = @{}; steps = @() } }
            Show-Test files, plain | Should -Match 'files +first +an earlier setup was cut off\. It''s put back, and then looked at again'
            (Get-TestEntry files)['undo'] | Should -Not -BeNullOrEmpty
        }
    }
}
