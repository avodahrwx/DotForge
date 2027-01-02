#Requires -Version 7.2
# One idea of what counts as a program, for the status, the install commands and a new shell.
BeforeAll {
    . "$PSScriptRoot/TestSupport.ps1"
    foreach ($f in Get-DFTestModuleFile) { . $f }

    function New-TestProgram([string]$Relative, [string]$Text = 'program') { $path = Join-Path $script:Root $Relative; $null = [IO.Directory]::CreateDirectory((Split-Path $path)); [IO.File]::WriteAllText($path, $Text) }
    # Windows keeps an app's empty file again in a folder named after the app.
    function New-TestAppAlias([string]$Name, [string[]]$App) { foreach ($folder in @('') + $App) { New-TestProgram "apps/$folder/$Name" '' } }
    function Set-TestRecord([string]$Name, [hashtable]$Field = @{}) { $record = @{ name = $Name; executable = "$Name.exe"; packages = @{ scoop = $Name } }; foreach ($key in $Field.Keys) { $record[$key] = $Field[$key] }; $record | ConvertTo-Json -Depth 8 | Set-Content (Join-Path $script:Tools "$Name.json") }
    function Get-Answer([string]$Name) {
        Reset-DFTestSession
        $db = Import-DFToolDb -ToolsPath $script:Tools
        $status = (Get-DFToolInventory -Tool $db[$Name] -ToolDb $db).Available
        $script:DFToolAvailability = @{}
        $install = Test-DFToolPresent -Tool $db[$Name] -ToolsPath $script:Tools
        Reset-DFTestSession
        Start-DFSession -Config @{ Tools = @($Name) } -ToolsPath $script:Tools 3>$null 6>$null
        "status=$status install=$install shell=$($script:DFSessionStatus[$Name].State)"
    }
    $script:Placeholder = 'Microsoft.DesktopAppInstaller_8wekyb3d8bbwe'; $script:Launcher = 'PythonSoftwareFoundation.PythonManager_qbz5n2kfra8p0'
    $script:Here = 'status=True install=True shell=Active'; $script:Gone = 'status=False install=False shell=Missing'
}

Describe 'What counts as a program' {
    BeforeEach {
        $script:Root = Join-Path $TestDrive ([guid]::NewGuid()); $script:Tools = Join-Path $script:Root 'Tools'; $null = New-Item -ItemType Directory -Force $script:Tools
        Set-DFTestXdg -Root (Join-Path $script:Root 'xdg'); Set-DFTestConfig $null
        $script:SavedPath = $Env:Path; $script:SavedModulePath = $Env:PSModulePath
        $Env:Path = "$script:Root\apps;$script:Root\bin"; $Env:PSModulePath = "$script:Root\mods"
        Set-TestRecord scoop @{ installs = @{ from = 'scoop'; install = @('scoop', 'install', '{id}') } }
        Set-TestRecord snake @{ appAlias = @{ app = @('Someone.Snake.3.*'); placeholder = @('Microsoft.DesktopAppInstaller'); launcher = @('PythonSoftwareFoundation.PythonManager') } }
        Set-TestRecord plain
        Set-TestRecord Modo @{ type = 'module'; executable = 'Modo'; packages = @{ psgallery = 'Modo' } }
        Mock Invoke-DFManagerCommand { throw 'a package manager was called' }
        Mock Import-Module {}
    }
    AfterEach { $Env:Path = $script:SavedPath; $Env:PSModulePath = $script:SavedModulePath; Restore-DFTestXdg; Reset-DFTestSession }

    It 'a program' { New-TestProgram 'bin/snake.exe'; Get-Answer snake | Should -Be $script:Here }
    It 'nothing' { Get-Answer snake | Should -Be $script:Gone }
    It 'the empty file a fresh Windows has, which only opens the Store, is no program' {
        New-TestAppAlias snake.exe $script:Placeholder
        Get-Answer snake | Should -Be $script:Gone
    }
    It 'a program further down PATH counts, behind such a file' {
        New-TestAppAlias snake.exe $script:Placeholder; New-TestProgram 'bin/snake.exe'
        Get-Answer snake | Should -Be 'status=False install=True shell=Active' -Because 'the status also says that typing the name starts the other file'
        $db = Import-DFToolDb -ToolsPath $script:Tools
        (Get-DFToolInventory -Tool $db['snake'] -ToolDb $db).Installed | Should -BeTrue
    }
    It 'an empty file of an app that is the tool, or that can start one, counts' {
        New-TestAppAlias snake.exe 'Someone.Snake.3.15_1234567890abc'
        Get-Answer snake | Should -Be $script:Here
        New-TestAppAlias snake.exe $script:Placeholder, $script:Launcher
        Test-DFToolFound -Tool (Import-DFToolDb -ToolsPath $script:Tools)['snake'] -Force | Should -BeTrue
    }
    It 'an empty file of an app that the record doesn''t name is another product: NanaZip''s 7z.exe isn''t 7-Zip. A load doesn''t look whose it is' {
        New-TestAppAlias plain.exe 'Someone.Else_1234567890abc'
        Get-Answer plain | Should -Be 'status=False install=False shell=Active'
        New-TestProgram 'bin/plain.exe'
        Get-Answer plain | Should -Be 'status=False install=True shell=Active' -Because 'the other app''s comes first on PATH'
    }
    It 'a load doesn''t read the apps'' folders, except for a tool whose name Windows has a placeholder for' {
        New-TestAppAlias plain.exe 'Someone.Else_1234567890abc'; New-TestAppAlias named.exe 'Someone.Named_1234567890abc'; New-TestAppAlias snake.exe $script:Placeholder
        Set-TestRecord named @{ appAlias = @{ app = @('Someone.Named') } }
        $db = Import-DFToolDb -ToolsPath $script:Tools
        Mock Get-DFAppAliasKind { 'Placeholder' }
        foreach ($name in 'plain', 'named') { Test-DFToolFound -Tool $db[$name] -Force | Should -BeTrue }
        Should -Invoke Get-DFAppAliasKind -Times 0 -Exactly
        $null = Test-DFToolFound -Tool $db['snake'] -Force
        Should -Invoke Get-DFAppAliasKind -Times 1 -Exactly
    }
    It 'every tool whose program a Windows app brings names that app' {
        # From winget's catalog: the packages in these records that it installs as an app. winget is one itself, and the Store has Python as one.
        $real = Import-DFToolDb
        foreach ($name in 'winget', 'powershell', 'script', 'oh-my-posh', 'pymanager', 'python') { @($real[$name].appAlias.app).Count | Should -BeGreaterThan 0 -Because $name }
    }
    It 'a program in a PATH folder that is written in quotes isn''t found, because PowerShell doesn''t look there' {
        New-TestProgram 'quoted/plain.exe'; $Env:Path += ";`"$script:Root\quoted`""
        Get-Command plain.exe -ErrorAction Ignore | Should -BeNullOrEmpty
        Get-Answer plain | Should -Be $script:Gone
        $Env:Path += ";$script:Root\quoted"
        Get-Answer plain | Should -Be $script:Here
    }
    It 'an empty module folder is no module, and neither is one with empty versions in it' {
        $null = New-Item -ItemType Directory "$script:Root/mods/Modo"
        Get-Answer Modo | Should -Be $script:Gone
        $null = New-Item -ItemType Directory "$script:Root/mods/Modo/1.2.0", "$script:Root/mods/Modo/en-US"
        Get-Answer Modo | Should -Be $script:Gone
    }
    It 'a module counts, by itself or in a folder for its version' -ForEach 'mods/Modo/Modo.psm1', 'mods/Modo/Modo.psd1', 'mods/Modo/1.2.0/Modo.psd1' {
        New-TestProgram $_ ''
        Get-Answer Modo | Should -Be $script:Here
    }
    It 'every question about a tool goes through its whole record' {
        $wrong = foreach ($file in Get-ChildItem "$PSScriptRoot/../Shared", "$PSScriptRoot/../Private", "$PSScriptRoot/../Public", "$PSScriptRoot/../Setup" -Filter *.ps1) {
            Select-String -LiteralPath $file -Pattern 'Test-DFToolAvailable -Executable \$\S+\.executable' | Where-Object Line -notmatch '-AppAlias' | ForEach-Object { "$($file.Name):$($_.LineNumber)" }
        }
        $wrong | Should -BeNullOrEmpty -Because 'Test-DFToolFound knows what else the record says'
    }
}

Describe 'Install-DFTool with a program where PowerShell doesn''t look' {
    BeforeEach {
        $script:Root = Join-Path $TestDrive ([guid]::NewGuid()); $script:Tools = Join-Path $script:Root 'Tools'; $null = New-Item -ItemType Directory -Force $script:Tools
        Set-DFTestXdg -Root (Join-Path $script:Root 'xdg'); Set-DFTestConfig $null; Reset-DFTestSession
        $script:SavedPath = $Env:Path
        $Env:Path = "$script:Root\bin;`"$script:Root\quoted`""
        Set-TestRecord scoop @{ installs = @{ from = 'scoop'; install = @('scoop', 'install', '{id}') } }
        Set-TestRecord plain; Set-TestRecord needs @{ requires = @('plain') }; Set-TestRecord other
        New-TestProgram 'bin/scoop.exe'; New-TestProgram 'quoted/plain.exe'
        $script:Calls = [System.Collections.Generic.List[string]]::new()
        Mock Invoke-DFManagerCommand { $script:Calls.Add($Argv -join ' '); New-TestProgram "bin/$($Argv[2]).exe"; [pscustomobject]@{ ExitCode = 0; Output = '' } }
        Mock Update-DFPathFromRegistry {}
        Mock Test-DFInteractiveHost { $false }
    }
    AfterEach { $Env:Path = $script:SavedPath; Restore-DFTestXdg; Reset-DFTestSession }

    It 'installs no second copy, and says what to correct' {
        $result = Install-DFTool plain -UseDefaults -PassThru -ToolsPath $script:Tools 3>$null 6>$null
        $result.Result | Should -Be 'NotSetUp'
        $result.Detail | Should -BeLike "*$([IO.Path]::GetFileName($script:Root))\quoted*quotes*PATH*"
        $script:Calls | Should -BeNullOrEmpty
    }
    It 'installs nothing that needs it, and goes on with the rest' {
        $result = Install-DFTool needs, other -UseDefaults -PassThru -ToolsPath $script:Tools 3>$null 6>$null
        $script:Calls | Should -Be 'scoop install other'
        ($result | Where-Object Tool -eq 'needs').Detail | Should -Be 'waits on plain'
        ($result | Where-Object Tool -eq 'plain').Detail | Should -BeLike '*quotes*'
    }
}

Describe 'Install-DFTool when only another product has a program of that name' {
    BeforeEach {
        $script:Root = Join-Path $TestDrive ([guid]::NewGuid()); $script:Tools = Join-Path $script:Root 'Tools'; $null = New-Item -ItemType Directory -Force $script:Tools
        Set-DFTestXdg -Root (Join-Path $script:Root 'xdg'); Set-DFTestConfig $null; Reset-DFTestSession
        $script:SavedPath = $Env:Path
        $Env:Path = "$script:Root\apps;$script:Root\other;$script:Root\bin"
        Set-TestRecord scoop @{ installs = @{ from = 'scoop'; install = @('scoop', 'install', '{id}') } }
        Set-TestRecord plain
        # Like gnupg, when Git's gpg.exe is the only one.
        Set-TestRecord locks @{ xdg = @{ method = 'env'; vars = @{ LOCKS_HOME = '${XDG_DATA_HOME}/locks' }; native = @{ LOCKS_HOME = @('${HOME}/.dftest-locks') }; folderCheck = @{ variable = 'LOCKS_HOME'; args = @('--where'); match = '^Home: (?<folder>.*)$'; notBeside = @('sibling.exe') } } }
        New-TestProgram 'bin/scoop.exe'; New-TestAppAlias plain.exe 'Someone.Else_1234567890abc'
        New-TestProgram 'other/locks.exe'; New-TestProgram 'other/sibling.exe'
        $script:Calls = [System.Collections.Generic.List[string]]::new()
        Mock Invoke-DFManagerCommand { $script:Calls.Add($Argv -join ' '); New-TestProgram "bin/$($Argv[2]).exe"; [pscustomobject]@{ ExitCode = 0; Output = '' } }
        Mock Invoke-DFFolderCheck { if ($Program -like '*\other\*') { "Home: /c/x/$Folder" } else { "Home: $Folder" } }
        Mock Update-DFPathFromRegistry {}
        Mock Test-DFInteractiveHost { $false }
    }
    AfterEach { $Env:Path = $script:SavedPath; Restore-DFTestXdg; Reset-DFTestSession }

    It 'installs the tool when you name it, and doesn''t adopt the other one' {
        $result = Install-DFTool plain -UseDefaults -PassThru -ToolsPath $script:Tools 3>$null 6>$null
        $script:Calls | Should -Be 'scoop install plain'
        ($result | Where-Object Tool -eq 'plain').Result | Should -Be 'Installed'
    }
    It '-Missing installs what your config asks for' {
        Start-DFSession -Config @{ Tools = @('plain', 'locks') } -ToolsPath $script:Tools 3>$null 6>$null
        "$($script:DFSessionStatus['plain'].State) $($script:DFSessionStatus['locks'].State)" | Should -Be 'Active NotSetUp' -Because 'a load doesn''t look whose program it is'
        $result = Install-DFTool -Missing -UseDefaults -PassThru -ToolsPath $script:Tools 3>$null 6>$null
        $script:Calls | Sort-Object | Should -Be 'scoop install locks', 'scoop install plain'
        @($result | Where-Object Tool -in 'plain', 'locks').Result | Should -Be 'Installed', 'Installed'
    }
    It '-Missing leaves one that is here alone, set up or not' {
        Start-DFSession -Config @{ Tools = @('locks') } -ToolsPath $script:Tools 3>$null 6>$null
        New-TestProgram 'bin/locks.exe'
        $null = Install-DFTool -Missing -UseDefaults -PassThru -ToolsPath $script:Tools 3>$null 6>$null
        $script:Calls | Should -BeNullOrEmpty
    }
}
