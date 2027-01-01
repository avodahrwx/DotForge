#Requires -Version 7.2
# A program that came from cargo, npm and the like: E11 in docs/superpowers/specs/2027-01-01-set-up-existing-tools-design.md.
Set-StrictMode -Version Latest
BeforeAll {
    . "$PSScriptRoot/TestSupport.ps1"
    foreach ($f in Get-DFTestModuleFile) { . $f }
    . "$PSScriptRoot/InitializeSupport.ps1"

    # A manager that puts programs in a folder of its own, as cargo does: the folder is a setting of another tool, which it needs.
    function Set-TestManager([string]$Name, [hashtable]$Installs, [hashtable]$Field = @{}) {
        Set-TestRecord $Name (@{ packages = @{}; installs = @{ install = @($Name, 'add', '{id}'); foundAfterLoad = $true } + $Installs } + $Field)
        $null = New-TestProgram "bin/$Name.exe"
    }
    function Copy-To([string]$Folder) { $null = [IO.Directory]::CreateDirectory($Folder); [IO.File]::WriteAllText("$Folder/sdx.exe", 'program') }
    function Add-TestPath([string]$Folder) { $Env:Path += ";$Folder"; $script:DFToolAvailability = @{} }
    function Get-Need([string]$Name) { @((Get-TestEntry $Name)?['needs'] | Where-Object { $_ }) -join ',' }
    function Get-State([string[]]$Name) { ($Name | ForEach-Object { $entry = Get-TestEntry $_; "$_=$(${entry}?['state'])/$(${entry}?['requestedBy'])" }) -join ' ' }
    function Invoke-Adopt([string[]]$Name, [hashtable]$With = @{}) { $script:Said = (Initialize-DFTool $Name @With -ToolsPath $script:Tools *>&1 | ForEach-Object { "$_" }) -join "`n" }
    function Invoke-Set([string[]]$Name, [hashtable]$With = @{}) { Mock Register-DFTool { }; $script:Said = (Install-DFTool $Name @With -ToolsPath $script:Tools *>&1 | ForEach-Object { "$_" }) -join "`n" }
}

Describe 'A program in a package manager''s own folder' {
    BeforeEach {
        Start-TestPc
        # files holds the folder's setting, as rustup does for cargo.
        $script:Home1 = ConvertTo-DFPath (Join-Path $Env:XDG_CONFIG_HOME 'files')
        Set-TestManager crate @{ from = 'crates'; putsIn = @('${INIT_FILES}/bin') } @{ requires = @('files') }
        Set-TestRecord sdx @{ packages = @{ crates = 'sdx'; scoop = 'sdx' } }
        $script:Program = Join-Path $script:Home1 'bin/sdx.exe'; Copy-To "$script:Home1/bin"
        Add-TestPath "$script:Home1\bin"
    }
    AfterEach { Stop-TestPc }

    It 'gets the same note as one DotForge installed, and the manager is set up too' {
        $plan = Show-Test sdx
        $plan | Should -Match 'crate\s+needed\s+by sdx|No configuration changes needed: .*crate \(needed by sdx\)'
        $plan | Should -Match 'files \(needed by crate\)|files\s+needed\s+by crate'
        $plan | Should -Match "sdx is in crate's folder, so a new shell that loads it also loads crate and files\."
        Invoke-Adopt sdx
        Get-Need sdx | Should -Be 'crate'
        Get-State sdx, crate, files | Should -Be 'sdx=ready/adopted crate=ready/dependency files=ready/dependency'
        (Get-TestEntry sdx)['source'] | Should -BeNullOrEmpty
        @(Get-DFLoadName -Request @([pscustomobject]@{ Name = 'sdx'; RequestedBy = 'Tools'; Excluded = $false }) -ToolsPath $script:Tools) | Sort-Object | Should -Be 'crate', 'files', 'sdx'
    }
    It 'gets its note and its reason in the write that says it''s ready, so a run that is cut off leaves nothing half done: <Command>' -ForEach 'Initialize-DFTool', 'Install-DFTool' {
        # What the record says while a later tool is being set up is what a run that is cut off there leaves.
        Set-TestSetupRecord base @{ setup = @{ changes = @() }; requires = @('files') }
        Set-Content (Join-Path $script:Tools 'base.setup.ps1') "[IO.File]::Copy((Get-DFMachineRecordPath), '$script:Root/then.json')`nComplete-DFToolSetup -Name base"
        foreach ($name in 'data', 'plain') { Move-Item "$script:Pc/bin/$name.exe" "$script:Home1/bin" }
        Set-TestSetupRecord data @{ packages = @{ crates = 'data' } }; Set-TestRecord plain @{ packages = @{ crates = 'plain' } }
        Mock Register-DFTool { }; Mock Save-DFFoundManager { }; Mock Set-DFToolRequestedBy { }
        & $_ data, plain, files, base -ToolsPath $script:Tools *>$null
        $then = (Get-Content "$script:Root/then.json" -Raw | ConvertFrom-Json -AsHashtable)['tools']
        $by = if ($_ -eq 'Install-DFTool') { 'manual' } else { 'adopted' }
        foreach ($name in 'plain', 'files') { "$name $($then[$name]['state']) $($then[$name]['requestedBy'])" | Should -Be "$name ready $by" }
        $then['plain']['needs'] | Should -Be 'crate'
        "$((Get-TestEntry data)['state']) $((Get-TestEntry data)['requestedBy']) $(Get-Need data)" | Should -Be "ready $by crate"
    }
    It 'leaves a manager alone that is set up' {
        foreach ($name in 'crate', 'files') { Set-TestEntry $name @{ state = 'ready'; requestedBy = 'config'; source = 'scoop' } }
        Invoke-Adopt sdx
        $script:Said | Should -Match "sdx is in crate's folder, so a new shell that loads it also loads crate and files\."
        $script:Said | Should -Not -Match 'needed by'
        Get-Need sdx | Should -Be 'crate'
        Get-State crate | Should -Be 'crate=ready/config'
    }
    It 'adopts the tool when the manager can''t come along, and says so: <Title>' -ForEach @(
        @{ Title = 'excluded'; Do = { Set-DFTestConfig @{ ExcludeTools = @('crate') } }; Why = "sdx is in crate's folder, and crate is in ExcludeTools, so new shells may not find it\." }
        @{ Title = 'what it needs was skipped'; Do = { Set-TestEntry files @{ state = 'skipped'; choice = 'Skip'; chosenBy = 'asked' } }; Why = "sdx is in crate's folder, and crate isn't set up, so new shells may not find it\." }
        @{ Title = 'what it needs waits for your decision'; Do = { New-TestData files }
            Why = "sdx is in crate's folder, and crate isn't set up, so new shells may not find it\." }
    ) {
        . $Do
        Invoke-Adopt sdx
        $script:Said | Should -Match $Why
        Get-State sdx | Should -Be 'sdx=ready/adopted'
        Get-Need sdx | Should -Be 'crate'
        Get-State crate | Should -Be 'crate=/'
    }
    It 'gets no note when two managers fit, and the plan says so' {
        Set-TestManager bunny @{ from = 'crates'; putsIn = @("$($script:Home1.Replace('\', '/'))/bin") }
        Invoke-Adopt sdx
        $script:Said | Should -Match 'sdx can have come from bunny or crate, so new shells may not find it\.'
        Get-Need sdx | Should -Be ''
        Get-State crate, bunny | Should -Be 'crate=/ bunny=/'
    }
    It 'gets no note <Title>' -ForEach @(
        @{ Title = 'when its record has no package from that manager'; Do = { Set-TestRecord sdx } }
        @{ Title = 'in another folder'; Do = { Remove-Item $script:Program; $null = New-TestProgram 'bin/sdx.exe' } }
        @{ Title = 'when what lies there only leads to another folder'; Do = { $real = New-TestProgram 'elsewhere/sdx.exe'; Set-Content ([IO.Path]::ChangeExtension($script:Program, '.shim')) "path = `"$real`"" } }
        @{ Title = 'in a folder whose name only starts the same'; Do = { Remove-Item $script:Program; Copy-To "$script:Home1/bin2"; Add-TestPath "$script:Home1\bin2" } }
    ) { . $Do; Invoke-Adopt sdx; Get-State sdx | Should -Be 'sdx=ready/adopted'; Get-Need sdx | Should -Be ''; $script:Said | Should -Not -Match 'crate' }
    It 'is recognized when the folder is written in another way: <Title>' -ForEach @(
        @{ Title = 'slashes, case and a dot'; Do = { Remove-Item $script:Program; Copy-To "$script:Pc/own/bin"; Add-TestPath "$script:Pc\own\bin"; $Env:INIT_FILES = "$($script:Pc.ToUpperInvariant().Replace('\', '/'))/./own/" } }
        @{ Title = 'through a link'; Do = { $null = New-Item -ItemType Junction "$script:Pc/link" -Target $script:Home1; $Env:INIT_FILES = "$script:Pc/link" } }
        @{ Title = 'PATH leads through a link'; Do = { $null = New-Item -ItemType Junction "$script:Pc/link" -Target "$script:Home1/bin"; $Env:Path = "$script:Pc\bin;$script:Pc\link" } }
        @{ Title = 'only the record has it'; Do = { Remove-Item $script:Program; Copy-To "$script:Pc/own/bin"; Add-TestPath "$script:Pc\own\bin"; Set-TestEntry files @{ state = 'ready'; requestedBy = 'config'; locations = @{ INIT_FILES = @{ path = (ConvertTo-DFPath "$script:Pc/own"); how = 'variable' } } } } }
        @{ Title = 'the tool''s own default'; Do = { Remove-Item $script:Program; $at = Join-Path $script:DFTestNativeRoot 'HOME/.files'; Copy-To "$at/bin"; Add-TestPath "$at\bin" } }
    ) { . $Do; Invoke-Adopt sdx; Get-Need sdx | Should -Be 'crate' }

    It 'tells node and a program from npm apart in one folder' {
        $there = Join-Path $script:Pc 'versions/v1'
        Set-TestManager vers @{ from = 'vers'; putsIn = @("$($script:Pc.Replace('\', '/'))/versions") }
        Set-TestRecord nodex @{ packages = @{ vers = 'lts' } }; $null = New-TestProgram 'versions/v1/nodex.exe'
        Set-TestRecord npmx @{ executable = 'npmx.cmd'; packages = @{}; requires = @('nodex'); installs = @{ from = 'npmx'; install = @('npmx', 'i', '{id}'); foundAfterLoad = $true; putsIn = @('${EXECUTABLE_DIR}') } }
        $null = New-TestProgram 'versions/v1/npmx.cmd' '@echo off'
        Set-TestRecord claudex @{ packages = @{ npmx = 'claudex' } }; $null = New-TestProgram 'versions/v1/claudex.exe'
        Add-TestPath $there
        Invoke-Adopt claudex
        "$(Get-Need claudex)|$(Get-Need nodex)" | Should -Be 'npmx|vers'
        Get-State claudex, npmx, nodex, vers | Should -Be 'claudex=ready/adopted npmx=ready/dependency nodex=ready/dependency vers=ready/dependency'
    }
    It 'notes it when a managed tool gets what was missing, and not when it''s complete' {
        Set-TestEntry sdx @{ state = 'ready'; requestedBy = 'manual' }
        Invoke-Adopt sdx; Get-Need sdx | Should -Be ''
        Set-TestSetupRecord sdx @{ packages = @{ crates = 'sdx' } }
        Invoke-Adopt sdx; Get-Need sdx | Should -Be 'crate'
        Set-DFProcessVariable -Name INIT_SDX -Value $null; Set-DFToolLinkState -Name sdx
    }

    Context 'Install-DFTool, for a tool that is here' {
        It 'notes the same, and sets up the manager' {
            Invoke-Set sdx
            Get-Need sdx | Should -Be 'crate'
            Get-State sdx, crate, files | Should -Be 'sdx=ready/manual crate=ready/dependency files=ready/dependency'
        }
        It 'looks again with -Redo, and only then' {
            Set-TestEntry sdx @{ state = 'ready'; requestedBy = 'manual' }
            Invoke-Set sdx; Get-Need sdx | Should -Be ''
            Invoke-Set sdx @{ Redo = $true }; Get-Need sdx | Should -Be 'crate'
            Remove-Item $script:Program; $null = New-TestProgram 'bin/sdx.exe'; $script:DFToolAvailability = @{}
            Invoke-Set sdx @{ Redo = $true }; Get-Need sdx | Should -Be ''
        }
        It 'never changes what an installation noted' {
            Set-TestEntry sdx @{ state = 'ready'; requestedBy = 'manual'; source = 'npmx'; needs = @('other') }
            Invoke-Set sdx @{ Redo = $true }; Get-Need sdx | Should -Be 'other'
            Set-TestEntry sdx @{ state = 'ready'; requestedBy = 'manual'; source = 'scoop' }
            Invoke-Set sdx @{ Redo = $true }; Get-Need sdx | Should -Be ''
        }
    }
}

Describe 'installs.putsIn' {
    It 'is there for every manager whose programs are only found once it has loaded' {
        $db = Import-DFToolDb -ToolsPath "$PSScriptRoot/../Tools" -Force
        $lacking = foreach ($tool in $db.Values) { foreach ($block in $tool.installs) { if ($block -and $block.foundAfterLoad -and -not $block.putsIn) { $tool.name } } }
        $lacking | Should -BeNullOrEmpty
    }
    It 'names only variables that mean something' {
        $db = Import-DFToolDb -ToolsPath "$PSScriptRoot/../Tools" -Force
        $known = @($db.Values | Where-Object { $_.xdg?.vars } | ForEach-Object { $_.xdg.vars.PSObject.Properties.Name }) + 'EXECUTABLE_DIR', 'XDG_DATA_HOME', 'HOME', 'APPDATA', 'LOCALAPPDATA', 'PROGRAMFILES', 'SCOOP', 'MISE_DATA_DIR', 'SCOOP_GLOBAL', 'ProgramData', 'ChocolateyInstall', 'DOCUMENTS'
        foreach ($tool in $db.Values) { foreach ($template in $tool.installs | Where-Object { $_ } | ForEach-Object { $_.putsIn }) { [regex]::Match($template, '^\$\{(\w+)\}').Groups[1].Value | Should -BeIn $known -Because "$($tool.name) has it" } }
    }
    It 'has to be a list of folders' {
        $make = { param($Value) @{ name = 't'; executable = 't.exe'; installs = @{ from = 'x'; install = @('t'); putsIn = $Value } } | ConvertTo-Json -Depth 6 | ConvertFrom-Json }
        (Test-DFToolSchema -Tool (& $make @('${HOME}/bin'))).Errors | Should -BeNullOrEmpty
        (Test-DFToolSchema -Tool (& $make @('${HOME}/bin'))).Warnings | Should -BeNullOrEmpty
        (Test-DFToolSchema -Tool (& $make 'bin')).Errors | Should -Match 'installs\.putsIn must be a list of folders'
        (Test-DFToolSchema -Tool (& $make @('bin'))).Errors | Should -Match 'installs\.putsIn must be a list of folders'
        (ConvertTo-DFToolRecord (& $make @('${HOME}/bin'))).installs[0].putsIn | Should -Be '${HOME}/bin'
        @((ConvertTo-DFToolRecord ('{ "name": "m", "executable": "m", "installs": { "from": "m", "install": ["m"] } }' | ConvertFrom-Json)).installs[0].putsIn).Count | Should -Be 0
    }
}
