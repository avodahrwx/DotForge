#Requires -Version 7.2
# How programs find your settings after a release: R1, R13 and R16 in docs/superpowers/specs/2027-01-01-release-tools-design.md.
Set-StrictMode -Version Latest
BeforeAll {
    . "$PSScriptRoot/TestSupport.ps1"
    foreach ($f in Get-DFTestModuleFile) { . $f }
    function New-TestFile([string]$Path, [string]$Text = 'x') { $null = [IO.Directory]::CreateDirectory((Split-Path $Path)); [IO.File]::WriteAllText($Path, $Text); ConvertTo-DFPath $Path }
    function New-TestTool([string]$Name, [hashtable]$Field = @{}) { $all = @{ name = $Name; executable = "$Name.exe" }; foreach ($key in $Field.Keys) { $all[$key] = $Field[$key] }; $tool = ConvertTo-DFToolRecord ($all | ConvertTo-Json -Depth 9 | ConvertFrom-Json); $script:Db[$Name] = $tool; $tool }
    function New-TestEntry([hashtable]$Location = @{}, [object[]]$Artifact = @(), [hashtable]$Field = @{}) { @{ state = 'ready'; locations = $Location; artifacts = $Artifact } + $Field }
    function Get-Access([string]$Name, $Entry = (New-TestEntry), [object[]]$Change = @()) { @(Get-DFReleaseAccess -Tool $script:Db[$Name] -Entry $Entry -Change $Change -ToolDb $script:Db) }
    # What a line in a profile does, in a PowerShell of its own without a profile.
    function Invoke-TestProfile([string[]]$Line, [string]$Then, [hashtable]$Environment = @{}) {
        $file = Join-Path $TestDrive "$([guid]::NewGuid()).ps1"; [IO.File]::WriteAllText($file, (@('$ErrorActionPreference = ''Stop''') + $Line + $Then) -join "`n")
        $start = [Diagnostics.ProcessStartInfo]::new((Get-Process -Id $PID).Path); '-NoProfile', '-NonInteractive', '-File', $file | ForEach-Object { $start.ArgumentList.Add($_) }
        $start.RedirectStandardOutput = $true; $start.RedirectStandardError = $true; foreach ($key in $Environment.Keys) { $start.Environment[$key] = $Environment[$key] }
        $process = [Diagnostics.Process]::Start($start); $errors = $process.StandardError.ReadToEndAsync(); $out = $process.StandardOutput.ReadToEnd().Trim(); $process.WaitForExit()
        if ($errors.Result) { throw $errors.Result }; $out
    }
    $script:GitFolder = Split-Path (Get-Command git.exe -CommandType Application | Select-Object -First 1).Source
    $script:Variables = 'RUN_A', 'RUN_B', 'XDG_CONFIG_HOME', 'XDG_DATA_HOME'; $script:SavedBin = $Env:XDG_BIN_HOME
}

Describe 'How a program finds your settings without DotForge' -Skip:(-not $IsWindows) {
    BeforeEach {
        $script:Root = ConvertTo-DFPath (Join-Path $TestDrive ([guid]::NewGuid())); $script:Db = @{}
        Set-DFTestXdg -Root (Join-Path $script:Root 'xdg'); Reset-DFTestSession; Set-DFTestConfig $null
        $script:SavedPath = $Env:Path; $script:Bin = Join-Path $script:Root 'bin'; $null = New-Item -ItemType Directory $script:Bin; $Env:Path = $script:Bin
        $script:DFTestProfilePath = Join-Path $script:Root 'profile.ps1'
        $script:Folder = Join-Path $script:Root 'xdg\config\runa'
        $null = New-TestTool runa @{ xdg = @{ method = 'env'; vars = @{ RUN_A = '${XDG_CONFIG_HOME}/runa' } } }
        $script:Settings = New-TestFile "$script:Folder/runa.conf"; $script:Folder = ConvertTo-DFPath $script:Folder
        Mock Get-DFSystemEnvValue { }; Mock Get-DFSystemPathValue { '' }
    }
    AfterEach {
        $Env:Path = $script:SavedPath; $Env:RUN_A = $Env:RUN_B = [NullString]::Value; $Env:XDG_BIN_HOME = $script:SavedBin
        foreach ($name in $script:Variables + 'Path') { Remove-DFDesktopEnvValue -Name $name }
        Set-DFTestConfig $null; Restore-DFTestXdg; Reset-DFTestSession
    }

    Context 'its own variable' {
        It 'leads to the folder in use: DotForge''s, the noted one, or one of yours that DotForge sets again' {
            (Get-Access runa).Path | Should -Be $script:Folder
            $other = ConvertTo-DFPath (Split-Path (New-TestFile "$script:Root/other/runa.conf"))
            (Get-Access runa (New-TestEntry @{ RUN_A = @{ path = $other; how = 'variable' } })).Path | Should -Be $other
            (Get-Access runa (New-TestEntry @{ RUN_A = @{ path = $other; how = 'yours' } })).Path | Should -Be $other
        }
        It 'the line and the command work in a new PowerShell: <Name>' -ForEach @(
            @{ Name = 'plain' }, @{ Name = "it's `$HOME, 100% `"odd`" & ``co``".Replace('"', '') }, @{ Name = "typographic $([char]0x2019)$([char]0x201C)$([char]0x201D)" }, @{ Name = 'a;b [x] #1' }
        ) {
            $folder = ConvertTo-DFPath (Split-Path (New-TestFile "$script:Root/$Name/runa.conf"))
            $access = Get-Access runa (New-TestEntry @{ RUN_A = @{ path = $folder; how = 'variable' } })
            $access.Line | Should -BeLike '$Env:RUN_A = "$HOME*'
            $show = '[Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes("$Env:RUN_A"))'
            $read = { param([string]$Text) [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($Text)) }
            & $read (Invoke-TestProfile $access.Line $show) | Should -Be $folder
            & $read (Invoke-TestProfile $access.Account.Replace("'User'", "'Process'") $show) | Should -Be $folder
            $access.Account | Should -Match ", 'User'\)$"
        }
        It 'a folder that isn''t below the home folder' { Format-DFProfilePath -Path "Q:\it's" | Should -Be "'Q:\it''s'" ; Format-DFProfilePath -Path "$HOME" | Should -Be '"$HOME"'; Format-DFProfilePath -Path "$HOME-2\x" | Should -Not -Match '\$HOME' }
        It 'covers everything in its folder, once' {
            $null = New-TestTool runb @{ xdg = @{ method = 'env'; vars = @{ RUN_B = '${XDG_CONFIG_HOME}/runa' }; native = @{ '${XDG_CONFIG_HOME}/runa/runa.conf' = @('${APPDATA}/x') } }; setup = @{ seed = @{ '${XDG_CONFIG_HOME}/runa/runa.conf' = 'x' } } }
            @(Get-Access runb).Name | Should -Be 'RUN_B'
        }
    }

    Context 'no line' {
        It 'when nothing is there, and for a cache' {
            [IO.Directory]::Delete($script:Folder, $true); Get-Access runa | Should -BeNullOrEmpty
            $null = New-TestTool runb @{ xdg = @{ method = 'env'; vars = @{ RUN_B = '${XDG_CACHE_HOME}/runb' } } }; $null = New-TestFile "$Env:XDG_CACHE_HOME/runb/x"
            Get-Access runb | Should -BeNullOrEmpty
        }
        It 'when it can''t be reached there is one, and it says so' { Mock Get-DFPlaceState { 'Unreachable' }; (Get-Access runa).State | Should -Be 'Unreachable' }
        It 'when DotForge linked to what you had, or the program has a folder of its own: <How>' -ForEach @(@{ How = 'link' }, @{ How = 'program' }) {
            Get-Access runa (New-TestEntry @{ RUN_A = @{ path = $script:Folder; how = $How } }) | Should -BeNullOrEmpty
        }
        It 'when it uses a file of yours that can''t be linked, where the program finds it: <Title>' -ForEach @(
            @{ Title = 'as setup records it'; Location = @{ RUN_A = @{ path = 'C:\x'; how = 'inPlace' } } }, @{ Title = 'from before, when the variable was set all the same'; Location = @{ RUN_A = @{ path = ''; how = 'variable' } } }
        ) {
            if ($Location.RUN_A.how -eq 'variable') { $Location.RUN_A.path = $script:Folder }
            Mock Test-DFDeveloperMode { $false }
            $mine = New-TestFile "$script:Root/mine/runa.conf"
            $entry = New-TestEntry $Location @(@{ type = 'link'; key = '${XDG_CONFIG_HOME}/runa/runa.conf'; path = $script:Settings; target = $mine; made = $false }) @{ choice = 'Follow'; chosenAt = 'x' }
            [IO.File]::Delete($script:Settings)
            Get-Access runa $entry | Should -BeNullOrEmpty -Because 'a line would hide your file'
            if ($Location.RUN_A.how -eq 'variable') {
                $null = New-TestFile "$script:Folder/other.conf"
                @(Get-Access runa $entry).Count | Should -Be 1 -Because 'it has used that folder, and there is something in it'
            }
        }
        It 'when it''s a link to what you had' { Get-Access runa (New-TestEntry @{} @(@{ type = 'link'; key = 'RUN_A'; path = $script:Folder; target = 'C:\x' })) | Should -BeNullOrEmpty }
        It 'when the release removes it' { Get-Access runa (New-TestEntry) @([pscustomobject]@{ Do = 'Undo'; Key = $script:Folder }) | Should -BeNullOrEmpty }
        It 'when the variable is in the Windows account, or set for the whole PC' {
            Set-DFDesktopEnvValue -Name RUN_A -Value $script:Folder; Get-Access runa | Should -BeNullOrEmpty
            Remove-DFDesktopEnvValue -Name RUN_A; @(Get-Access runa).Count | Should -Be 1
            Mock Get-DFSystemEnvValue { $script:Folder } -ParameterFilter { $Name -eq 'RUN_A' }; Get-Access runa | Should -BeNullOrEmpty
        }
        It 'when your shell has another value, which DotForge didn''t set' { $Env:RUN_A = 'C:\mine'; Get-Access runa | Should -BeNullOrEmpty }
        It 'DotForge''s own value doesn''t count as yours' { Set-DFEnv -Name RUN_A -Value $script:Folder -Tool runa; @(Get-Access runa).Count | Should -Be 1 }
        It 'when your profile sets it: <Title>' -ForEach @(
            @{ Title = 'plainly'; Text = '$Env:RUN_A = "x"'; Kept = $true }, @{ Title = 'in an if'; Text = 'if ($true) { $env:run_a = Join-Path $HOME x }'; Kept = $true }, @{ Title = 'after DotForge'; Text = "Start-DFSession`n`$Env:RUN_A = 'x'"; Kept = $true }
            @{ Title = 'for the process'; Text = '[Environment]::SetEnvironmentVariable(''RUN_A'', ''x'')'; Kept = $true }
            @{ Title = 'not in a comment'; Text = '# $Env:RUN_A = "x"'; Kept = $false }, @{ Title = 'not by reading it'; Text = '$x = $Env:RUN_A'; Kept = $false }, @{ Title = 'not in a function'; Text = 'function f { $Env:RUN_A = "x" }'; Kept = $false }, @{ Title = 'not in a broken profile'; Text = '$Env:RUN_B = ('; Kept = $false }
        ) { $null = New-TestFile $script:DFTestProfilePath $Text; [bool](Get-Access runa) | Should -Be (-not $Kept) }
        It 'when your profile has the line already, whatever it does' {
            $null = New-TestTool runb @{ xdg = @{ method = 'env'; without = @{ '${XDG_CONFIG_HOME}/runa/runa.conf' = @{ command = 'Set-Runb -File {path}' } } } }
            $line = (Get-Access runb).Line; $line | Should -Be "Set-Runb -File $(Format-DFProfilePath -Path $script:Settings)"
            $null = New-TestFile $script:DFTestProfilePath "a`r`n    $line`r`nb"; Get-Access runb | Should -BeNullOrEmpty
        }
        It 'when the program looks there by itself' {
            $Env:XDG_CONFIG_HOME = Join-Path (Get-DFNativeRoot -Name HOME) '.config'; $null = New-TestFile "$Env:XDG_CONFIG_HOME/runb/c"
            $null = New-TestTool runb @{ xdg = @{ method = 'env'; vars = @{ RUN_B = '${XDG_CONFIG_HOME}/runb' }; without = @{ RUN_B = @{ looks = @('${HOME}/.config/runb') } } } }
            Get-Access runb | Should -BeNullOrEmpty
            $Env:XDG_CONFIG_HOME = Join-Path $script:Root 'mine'; $null = New-TestFile "$Env:XDG_CONFIG_HOME/runb/c"
            (Get-Access runb).Name | Should -Be 'RUN_B'
        }
    }

    Context 'the other ways (R16)' {
        It 'the XDG variable: once for the folder, and not when it''s set without DotForge' {
            $null = New-TestTool runb @{ xdg = @{ method = 'default'; without = @{ '${XDG_CONFIG_HOME}/runa' = @{ looks = @('${XDG_CONFIG_HOME}/runa') } } } }
            $access = Get-Access runb
            "$($access.Kind) $($access.Name) $($access.Path)" | Should -Be "variable XDG_CONFIG_HOME $script:Folder"
            $access.Line | Should -Be "`$Env:XDG_CONFIG_HOME = $(Format-DFProfilePath -Path (Split-Path $script:Folder))"
            Set-DFDesktopEnvValue -Name XDG_CONFIG_HOME -Value (Split-Path $script:Folder); Get-Access runb | Should -BeNullOrEmpty
            # Set to another folder, it doesn't lead there.
            Set-DFDesktopEnvValue -Name XDG_CONFIG_HOME -Value 'C:\elsewhere'; @(Get-Access runb).Count | Should -Be 1
            # While DotForge still manages something, your shells go on starting it, and it sets the folder.
            $view = New-DFAccessView -ToolDb $script:Db -Running; Get-DFReleaseAccess -Tool $script:Db.runb -Entry (New-TestEntry) -ToolDb $script:Db -View $view | Should -BeNullOrEmpty
            @(Get-DFReleaseAccess -Tool $script:Db.runa -Entry (New-TestEntry) -ToolDb $script:Db -View $view).Name | Should -Be 'RUN_A'
        }
        It 'nothing stays managed: a line for each XDG folder that is there, unless it''s set without DotForge' {
            $null = New-Item -ItemType Directory -Force $Env:XDG_DATA_HOME, $Env:XDG_CACHE_HOME; $Env:XDG_BIN_HOME = Join-Path $script:Root 'no-bin'
            $leaving = { @(Get-DFLeavingAccess -View (New-DFAccessView -ToolDb $script:Db)) }
            (& $leaving).Name | Should -Be 'XDG_CONFIG_HOME', 'XDG_DATA_HOME'
            Invoke-TestProfile (& $leaving).Line '$Env:XDG_DATA_HOME' | Should -Be (ConvertTo-DFPath $Env:XDG_DATA_HOME)
            Set-DFDesktopEnvValue -Name XDG_CONFIG_HOME -Value $Env:XDG_CONFIG_HOME; (& $leaving).Name | Should -Be 'XDG_DATA_HOME'
            $null = New-TestFile $script:DFTestProfilePath '$Env:XDG_DATA_HOME = "$HOME\data"'; & $leaving | Should -BeNullOrEmpty
            # The folder for programs that DotForge adds to Path in every shell.
            $own = ConvertTo-DFPath (Split-Path (New-TestFile "$script:Root/own-bin/x.exe")); Mock Get-DFXdgPath { $own } -ParameterFilter { $Kind -eq 'Bin' }; Mock Get-DFXdgPath { ConvertTo-DFPath ([Environment]::GetEnvironmentVariable("XDG_${Kind}_HOME")) }
            "$((& $leaving).Kind) $((& $leaving).Path)" | Should -Be "folder $own"
            Set-DFUserPathValue -Value $own; & $leaving | Should -BeNullOrEmpty
        }
        It 'a variable that isn''t one of the record''s' {
            $null = New-TestTool runb @{ xdg = @{ method = 'default'; without = @{ '${XDG_CONFIG_HOME}/runa/runa.conf' = @{ variable = 'RUN_B' } } } }
            (Get-Access runb).Line | Should -Be "`$Env:RUN_B = $(Format-DFProfilePath -Path $script:Settings)"
        }
        It 'an argument that the wrapper adds: a function that works, in PowerShell only' {
            $null = New-TestTool runb @{ executable = 'runb.cmd'; wrapper = @{ args = @(@{ ifFile = '${XDG_CONFIG_HOME}/runa/runa.conf'; args = @('--config', '{file}') }, @{ ifFile = '${XDG_CONFIG_HOME}/runa/none'; args = @('--no') }) }; xdg = @{ method = 'wrapper'; native = @{ '${XDG_CONFIG_HOME}/runa/runa.conf' = @() } } }
            $access = Get-Access runb
            "$($access.Kind) $($access.Name) $($access.Account)" | Should -Be 'function runb '
            $null = New-TestFile "$script:Bin/runb.cmd" '@echo %*'
            Invoke-TestProfile $access.Line 'runb "two words" -x' @{ Path = $script:Bin } | Should -Be "--config $script:Settings `"two words`" -x"
        }
        It 'nothing leads there: it says where the program looks' {
            $null = New-TestTool runb @{ xdg = @{ method = 'default'; without = @{ '${XDG_CONFIG_HOME}/runa/runa.conf' = @{ looks = @('${HOME}/.config/runb.toml') } } } }
            $access = Get-Access runb; "$($access.Kind)|$($access.Line)" | Should -Be 'copy|'
            $access.Text | Should -Be "runb only looks at $(Format-DFHomePath (Expand-DFNativePath '${HOME}/.config/runb.toml')). To keep using $(Format-DFHomePath $script:Settings), copy it there"
        }
        It 'a file that something else names needs nothing' { $null = New-TestTool runb @{ xdg = @{ method = 'default'; without = @{ '${XDG_CONFIG_HOME}/runa/runa.conf' = @{ none = 'git names it' } } } }; Get-Access runb | Should -BeNullOrEmpty }
        It 'every record says it for every file that no variable of its own leads to' {
            $db = Import-DFToolDb; $silent = [Collections.Generic.List[string]]::new()
            foreach ($tool in $db.Values) { foreach ($place in Get-DFSettingsPlace -Tool $tool) { if (-not $place.Variable -and (Get-DFSettingsWay -Tool $tool -Place $place -Path $place.Path).Kind -eq 'unknown') { $silent.Add("$($tool.name): $($place.Key)") } } }
            $silent | Should -BeNullOrEmpty
            # One that says nothing is found.
            $null = New-TestTool runb @{ setup = @{ deploy = @{ '${XDG_CONFIG_HOME}/runb/theme' = 'x' } } }
            (Get-DFSettingsWay -Tool $script:Db.runb -Place @(Get-DFSettingsPlace -Tool $script:Db.runb)[0] -Path 'C:\x').Kind | Should -Be 'unknown'
        }
        It 'with the usual folders, these programs need no line of their own: <_>' -ForEach 'fastfetch', 'gdu', 'inshellisense', 'micro', 'mise', 'peco', 'psmux', 'tmux' {
            $tool = (Import-DFToolDb)[$_]; $Env:XDG_CONFIG_HOME = Join-Path (Get-DFNativeRoot -Name HOME) '.config'; $Env:XDG_DATA_HOME = $null
            Mock Get-DFPlaceState { if ($Path -like '*\.config\*') { 'There' } else { 'Gone' } }
            Get-DFReleaseAccess -Tool $tool -Entry (New-TestEntry) -ToolDb @{ $_ = $tool } | Should -BeNullOrEmpty
        }
        It 'the record is checked: <Title>' -ForEach @(
            @{ Title = 'good'; Key = '${XDG_CONFIG_HOME}/a'; Value = @{ looks = @('${HOME}/a') }; Good = $true }, @{ Title = 'nothing said'; Key = '${XDG_CONFIG_HOME}/a'; Value = @{} }, @{ Title = 'a plain path'; Key = 'C:/a'; Value = @{ none = 'x' } }, @{ Title = 'looks at a plain path'; Key = '${XDG_CONFIG_HOME}/a'; Value = @{ looks = @('C:/x') } }
            @{ Title = 'a command without the path'; Key = '${XDG_CONFIG_HOME}/a'; Value = @{ command = 'Set-X' } }, @{ Title = 'a variable with a space'; Key = '${XDG_CONFIG_HOME}/a'; Value = @{ variable = 'A B' } }, @{ Title = 'an unknown field'; Key = '${XDG_CONFIG_HOME}/a'; Value = @{ none = 'x'; also = 'y' } }
        ) {
            $errors = @((Test-DFToolSchema -Tool (@{ name = 'x'; executable = 'x'; xdg = @{ method = 'default'; without = @{ $Key = $Value } } } | ConvertTo-Json -Depth 6 | ConvertFrom-Json)).Errors) -match 'xdg.without'
            [bool]$errors | Should -Be (-not $_['Good'])
        }
    }

    Context 'the program itself' {
        BeforeEach { $null = New-TestTool runc; $script:Here = ConvertTo-DFPath (Split-Path (New-TestFile "$script:Root/more/runc.exe")); $Env:Path = "$script:Bin;$script:Here" }
        It 'only this shell finds it: names the folder, and the line works' {
            $access = Get-Access runc; "$($access.Kind) $($access.Path)" | Should -Be "folder $script:Here"
            Invoke-TestProfile $access.Line '($Env:Path -split '';'')[-1]' | Should -Be $script:Here
            $null = New-TestFile $script:DFTestProfilePath $access.Line; Get-Access runc | Should -BeNullOrEmpty
        }
        It 'found without DotForge, or not installed' {
            Set-DFUserPathValue -Value "C:\x;$script:Here\"; Get-Access runc | Should -BeNullOrEmpty
            Set-DFUserPathValue -Value 'C:\x'; Mock Get-DFSystemPathValue { $script:Here }; Get-Access runc | Should -BeNullOrEmpty
            Mock Get-DFSystemPathValue { '' }; $Env:Path = $script:Bin; Get-Access runc | Should -BeNullOrEmpty
        }
        It 'another copy is found without DotForge: nothing, unless setup chose this one because the other can''t be used' {
            $other = ConvertTo-DFPath (Split-Path (New-TestFile "$script:Root/second/runc.exe")); $Env:Path = "$script:Here;$other"; Set-DFUserPathValue -Value $other
            Get-Access runc | Should -BeNullOrEmpty
            Get-Access runc (New-TestEntry @{} @() @{ programFolder = $other }) | Should -BeNullOrEmpty
            $access = Get-Access runc (New-TestEntry @{} @() @{ programFolder = $script:Here }); $access.Path | Should -Be $script:Here
            Invoke-TestProfile $access.Line '($Env:Path -split '';'')[0]' | Should -Be $script:Here
        }
        It 'a shell that didn''t load it: by DotForge''s note, or by the package manager''s folder' {
            $Env:Path = $script:Bin; Get-Access runc | Should -BeNullOrEmpty
            (Get-Access runc (New-TestEntry @{} @() @{ programFolder = $script:Here })).Path | Should -Be $script:Here
            Get-Access runc (New-TestEntry @{} @() @{ programFolder = "$script:Root\gone" }) | Should -BeNullOrEmpty
            $null = New-TestTool mana @{ installs = @{ from = 'mana'; install = @('mana', '{id}'); foundAfterLoad = $true; putsIn = @('${XDG_DATA_HOME}/mana/bin') } }
            $entry = New-TestEntry @{} @() @{ needs = @('mana') }
            (Get-Access runc $entry).Text | Should -BeLike 'PowerShell only finds runc after mana has loaded.*'
            $put = ConvertTo-DFPath (Split-Path (New-TestFile "$Env:XDG_DATA_HOME/mana/bin/runc.exe")); (Get-Access runc $entry).Path | Should -Be $put
            Set-DFUserPathValue -Value $put; Get-Access runc $entry | Should -BeNullOrEmpty
        }
        It 'in a folder that only exists while another tool is loaded' {
            $link = New-Item -ItemType Junction -Path "$script:Root/shell-1" -Target $script:Here; $Env:Path = $link.FullName
            $access = Get-Access runc (New-TestEntry @{} @() @{ needs = @('fnm') })
            "$($access.Kind)|$($access.Line)" | Should -Be 'loads|'
            $access.What | Should -Be 'runc'
            $access.Text | Should -Be 'PowerShell only finds runc after fnm has loaded. Without DotForge, your profile has to do that, as fnm''s documentation says'
            # Without a note of who that is, the real folder is the best answer.
            (Get-Access runc).Path | Should -Be $script:Here
        }
        It 'a package manager''s own folder, for what you installed with it' {
            $put = ConvertTo-DFPath (Split-Path (New-TestFile "$Env:XDG_DATA_HOME/mana/bin/x.exe"))
            $null = New-TestTool mana @{ installs = @{ from = 'mana'; install = @('mana', '{id}'); foundAfterLoad = $true; putsIn = @('${XDG_DATA_HOME}/mana/bin') } }
            $Env:Path = "$script:Bin;$put"; $access = Get-Access mana; "$($access.Kind) $($access.Path)" | Should -Be "folder $put"
            $access.What | Should -Be 'what you installed with mana' -Because 'PowerShell finds mana itself without DotForge'
            Set-DFUserPathValue -Value $put; Get-Access mana | Should -BeNullOrEmpty
            # Not loaded in this shell.
            $says = 'PowerShell only finds what you installed with mana after mana has loaded. Without DotForge, your profile has to do that, as mana''s documentation says'
            Set-DFUserPathValue -Value ''; $Env:Path = $script:Bin; (Get-Access mana).Text | Should -Be $says
            # A folder that is only there for this shell, and leads into the manager's.
            $link = New-Item -ItemType Junction -Path "$script:Root/shell-2" -Target $put; $Env:Path = $link.FullName
            (Get-Access mana).Text | Should -Be $says
            # The account leads there in another way, as with fnm's default version.
            $alias = New-Item -ItemType Junction -Path "$script:Root/default" -Target $put; Set-DFUserPathValue -Value $alias.FullName; Get-Access mana | Should -BeNullOrEmpty
        }
    }

    Context 'nothing looks inside a folder' {
        It '<Name>: a folder that can''t be read, planned with what it changed' -ForEach @(@{ Name = 'runa' }, @{ Name = 'gnupg' }) {
            if ($Name -eq 'gnupg') { $script:Db.gnupg = (Import-DFToolDb).gnupg }
            $variable = if ($Name -eq 'gnupg') { 'GNUPGHOME' } else { 'RUN_A' }
            $closed = ConvertTo-DFPath (Split-Path (New-TestFile "$Env:XDG_CONFIG_HOME/$Name/inside"))
            $me = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
            $null = & "$Env:SystemRoot\System32\icacls.exe" $closed /deny "*${me}:(RX)"
            try {
                # It can't be listed or opened. A release only asks Windows whether the name is there.
                { [IO.Directory]::GetFileSystemEntries($closed) } | Should -Throw
                $before = [IO.Directory]::GetLastAccessTimeUtc($closed)
                $entry = New-TestEntry @{ $variable = @{ path = $closed; how = 'variable' } } @([ordered]@{ type = 'desktopVariable'; name = $variable; value = $closed })
                Set-DFDesktopEnvValue -Name $variable -Value $closed
                $Env:Path = "$script:Bin;$script:GitFolder"
                $changes = @(Get-DFReleaseChange -Tool $script:Db[$Name] -Entry $entry)
                $stays = $changes | Where-Object Kind -eq 'desktopVariable'; $stays.Why | Should -Be 'Leads'
                $stays.Command | Should -Be "[Environment]::SetEnvironmentVariable('$variable', [NullString]::Value, 'User')"
                Get-Access $Name $entry $changes | Where-Object Name -eq $variable | Should -BeNullOrEmpty
                Remove-DFDesktopEnvValue -Name $variable
                @(Get-Access $Name $entry $changes | Where-Object Name -eq $variable).State | Should -Be 'There'
                [IO.Directory]::GetLastAccessTimeUtc($closed) | Should -Be $before
            } finally { $null = & "$Env:SystemRoot\System32\icacls.exe" $closed /remove:d "*$me"; Remove-DFDesktopEnvValue -Name $variable }
        }
    }
}
