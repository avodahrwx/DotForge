#Requires -Version 7.2
# A small PC for the tests of Initialize-DFTool: a few programs on PATH, their tool records, and no package manager that could run.
# Dot-source it after the module's files. Start-TestPc goes in BeforeEach, Stop-TestPc in AfterEach.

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

function Start-TestPc {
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
    $script:Started = 0
    Mock Invoke-DFManagerCommand { $script:Started++; throw 'a package manager was started' }
    Mock Invoke-DFNativeCommand { throw 'a program was started as administrator' }
    Mock Test-DFInteractiveHost { $false }
}
function Stop-TestPc {
    $Env:Path = $script:SavedPath; $Env:PSModulePath = $script:SavedModules
    foreach ($name in 'FILES', 'DATA', 'BASE') { Set-DFProcessVariable -Name "INIT_$name" -Value $null }
    foreach ($name in 'files', 'data', 'base') { Set-DFToolLinkState -Name $name }
    $script:DFToolAvailability = @{}; Set-DFTestConfig $null; Restore-DFTestXdg; Reset-DFTestSession
    $script:Started | Should -Be 0 -Because 'no package manager may be started'
}
