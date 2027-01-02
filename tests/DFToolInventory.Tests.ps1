#Requires -Version 7.2
# Is this program here? Yes, no or unknown, from looking only. The tables are V7 and V10 in docs/superpowers/specs/2026-12-31-tool-status-design.md.
Set-StrictMode -Version Latest
BeforeAll {
    . "$PSScriptRoot/TestSupport.ps1"
    foreach ($f in Get-DFTestModuleFile) { . $f }

    function Add-TestTool([string]$Name, [hashtable]$Field = @{}) {
        $record = @{ name = $Name; executable = "$Name.exe"; packages = @{ scoop = $Name } }
        foreach ($key in $Field.Keys) { $record[$key] = $Field[$key] }
        $script:Db[$Name] = ConvertTo-DFToolRecord ($record | ConvertTo-Json -Depth 8 | ConvertFrom-Json)
    }
    function New-TestProgram([string]$Relative, [string]$Text = 'program') {
        $path = ConvertTo-DFPath (Join-Path $script:Root $Relative)
        $null = [IO.Directory]::CreateDirectory((Split-Path $path)); [IO.File]::WriteAllText($path, $Text); $path
    }
    function New-TestShim([string]$Name, [string]$Target) {
        $null = New-TestProgram "shims/$Name.exe" 'launcher'
        [IO.File]::WriteAllText((Join-Path $script:Root "shims/$Name.shim"), "path = `"$Target`"")
    }
    function Get-Answer([string]$Name) { Get-DFToolInventory -Tool $script:Db[$Name] -ToolDb $script:Db }
    function Get-Short([string]$Name) { $a = Get-Answer $Name; "$(Get-Word $a.Installed) $(Get-Word $a.Available)" }
    function Get-Word($Value) { if ($null -eq $Value) { '?' } elseif ($Value) { 'Yes' } else { 'No' } }
    function Set-TestNote([string]$Name, [string]$Path, [hashtable]$More = @{}) {
        $note = [ordered]@{ path = $Path; stamp = Get-DFFileStamp -Path $Path }
        Update-DFMachineRecord { param([hashtable]$Tools) $Tools[$Name] = [ordered]@{ state = 'ready'; program = $note } + $More }
    }
    function Set-TestLoaded([string[]]$Name) {
        $script:DFSessionStatus = [System.Collections.Specialized.OrderedDictionary]::new([StringComparer]::OrdinalIgnoreCase)
        foreach ($item in $Name) { $script:DFSessionStatus[$item] = New-DFToolStatus -Name $item -State Active }
    }
    # A drive letter that isn't there.
    $script:NoDrive = @('Q', 'R', 'U', 'V', 'W' | Where-Object { -not [IO.Directory]::Exists("${_}:\") })[0] + ':'
}

Describe 'Get-DFToolInventory' {
    BeforeEach {
        Get-ChildItem $TestDrive -Recurse -Force -Attributes ReparsePoint -ErrorAction Ignore | ForEach-Object { $_.Delete() }
        Remove-Item (Join-Path $TestDrive '*') -Recurse -Force -ErrorAction Ignore
        Set-DFTestXdg; Reset-DFTestSession; $script:DFToolAvailability = @{}
        $script:Root = ConvertTo-DFPath (Join-Path $TestDrive 'pc')
        $script:SavedPath = $Env:Path; $script:SavedModules = $Env:PSModulePath
        foreach ($folder in 'shims', 'links', 'cargo', 'modules') { $null = [IO.Directory]::CreateDirectory((Join-Path $script:Root $folder)) }
        $Env:Path = "$script:Root\shims;$script:Root\links"
        $Env:PSModulePath = "$script:Root\modules"
        $script:Db = @{}
        Add-TestTool scoop @{ packages = @{}; installs = @{ from = 'scoop'; install = @('scoop') } }
        Add-TestTool rustup
        Add-TestTool cargo @{ packages = @{}; requires = @('rustup'); installs = @{ from = 'crates'; install = @('cargo'); foundAfterLoad = $true } }
        Add-TestTool bat
        Add-TestTool sd @{ packages = @{ scoop = 'sd'; crates = 'sd' } }
        Add-TestTool tealdeer @{ executable = 'tldr.exe' }
        Add-TestTool tlrc @{ executable = 'tldr.exe' }
    }
    AfterEach {
        $Env:Path = $script:SavedPath; $Env:PSModulePath = $script:SavedModules
        $script:DFToolAvailability = @{}; Reset-DFTestSession; Restore-DFTestXdg
    }

    Context 'one tool, one program name' {
        It 'on PATH: yes, with the program a launcher starts' {
            $program = New-TestProgram 'apps/bat/bat.exe'; New-TestShim bat $program
            $answer = Get-Answer bat
            Get-Short bat | Should -Be 'Yes Yes'
            $answer.Path | Should -Be $program
            $answer.Why | Should -Be ''
        }
        It 'nowhere, and every place was searched: no' { Get-Short bat | Should -Be 'No No'; (Get-Answer bat).Why | Should -Be '' }
        It 'in a folder its record names, not on PATH: installed, not available' {
            Add-TestTool seven @{ programFolders = @('${PROGRAMFILES}/Seven') }
            $path = Join-Path (Get-DFNativeRoot PROGRAMFILES) 'Seven/seven.exe'; $null = New-Item -ItemType File -Force $path
            Get-Short seven | Should -Be 'Yes No'
            (Get-Answer seven).Path | Should -Be (ConvertTo-DFPath $path)
            (Get-Answer seven).Why | Should -Match "its folder isn't on PATH"
        }
        It 'in the folder the machine record has for it: installed' {
            $null = New-TestProgram 'special/bat.exe'
            Update-DFMachineRecord { param([hashtable]$Tools) $Tools['bat'] = [ordered]@{ state = 'ready'; programFolder = "$script:Root\special" } }
            Get-Short bat | Should -Be 'Yes No'
        }
        It 'at the place DotForge noted, with its manager not loaded: installed, not available, and nothing is loaded' {
            $null = New-TestProgram 'shims/rustup.exe'
            $program = New-TestProgram 'cargo/sd.exe'; Set-TestNote sd $program @{ needs = @('cargo') }
            $answer = Get-Answer sd
            Get-Short sd | Should -Be 'Yes No'
            $answer.Path | Should -Be $program
            $answer.Why | Should -Be "this shell can't find it, because cargo isn't loaded"
            Test-DFToolActive cargo | Should -BeFalse
        }
        It 'updated since it was noted: still installed, as no other tool has that name' {
            $program = New-TestProgram 'cargo/sd.exe'; Set-TestNote sd $program; [IO.File]::WriteAllText($program, 'a newer one')
            Get-Short sd | Should -Be 'Yes No'
        }
        It 'its noted file is gone: the other places decide' {
            $program = New-TestProgram 'cargo/bat.exe'; Set-TestNote bat $program; Remove-Item $program
            Get-Short bat | Should -Be 'No No'
            $null = New-TestProgram 'links/bat.exe'
            Get-Short bat | Should -Be 'Yes Yes'
        }
        It 'its noted file, its own folder or its launcher''s program is on a drive that isn''t connected: unknown, naming it: <Case>' -ForEach @(
            @{ Case = 'note'; Do = { Update-DFMachineRecord { param([hashtable]$Tools) $Tools['bat'] = [ordered]@{ program = [ordered]@{ path = "$script:NoDrive\bat.exe"; stamp = 'x' } } } } }
            @{ Case = 'folder'; Do = { Update-DFMachineRecord { param([hashtable]$Tools) $Tools['bat'] = [ordered]@{ programFolder = "$script:NoDrive\tools" } } } }
            @{ Case = 'launcher'; Do = { New-TestShim bat "$script:NoDrive\bat.exe" } }
        ) {
            & $Do
            Get-Short bat | Should -Be '? No'
            (Get-Answer bat).Why | Should -BeLike "it may be on $script:NoDrive\*, which can't be reached right now"
        }
        It 'a PATH folder on that drive, or one that can''t be read, doesn''t make the others unknown' {
            $Env:Path += ";$script:NoDrive\bin;$script:Root\links\none"
            Get-Short bat | Should -Be 'No No'
        }
        It 'a launcher whose program is gone isn''t an installed tool' {
            New-TestShim bat "$script:Root\gone\bat.exe"
            Get-Short bat | Should -Be 'No No'
        }
        It 'found once and then deleted: no, and what DotForge remembers of it stays as it was' {
            $path = New-TestProgram 'links/bat.exe'
            Test-DFToolAvailable -Executable bat.exe | Should -BeTrue
            Remove-Item $path
            Get-Short bat | Should -Be 'No No'
            $script:DFToolAvailability.Keys | Should -Be 'exe|bat.exe'
            $null = Get-DFToolInventory -Tool @($script:Db.Values) -ToolDb $script:Db
            $script:DFToolAvailability.Keys | Should -Be 'exe|bat.exe'
        }
        It 'looks only for the program: an alias or a function with its name changes nothing' {
            try {
                Set-Alias -Name bat -Value Get-Item -Scope Global; function global:bat.exe { 'mine' }
                Get-Short bat | Should -Be 'No No'
                $null = New-TestProgram 'links/bat.exe'
                Get-Short bat | Should -Be 'Yes Yes'
            } finally { Remove-DFTestGlobal -Function 'bat.exe' -Alias bat }
        }
        It 'a module: looked for in the module folders' {
            Add-TestTool amodule @{ type = 'module'; executable = 'AModule'; packages = @{ psgallery = 'AModule' } }
            Get-Short amodule | Should -Be 'No No'
            $null = [IO.Directory]::CreateDirectory("$script:Root\modules\AModule\1.0"); $null = New-TestProgram 'modules/AModule/en-US/AModule.psd1'
            Get-Short amodule | Should -Be 'No No' -Because 'an uninstall can leave the folders'
            $null = New-TestProgram 'modules/AModule/1.0/AModule.psd1'
            Get-Short amodule | Should -Be 'Yes Yes'
            (Get-Answer amodule).Path | Should -Be "$script:Root\modules\AModule"
            Remove-Item "$script:Root\modules\AModule\1.0" -Recurse; $null = New-TestProgram 'modules/AModule/AModule.psm1'
            Get-Short amodule | Should -Be 'Yes Yes'
        }
        It 'a module that isn''t found, with a module folder on a drive that isn''t connected: unknown' {
            Add-TestTool amodule @{ type = 'module'; executable = 'AModule'; packages = @{ psgallery = 'AModule' } }
            $Env:PSModulePath = "$script:NoDrive\modules;$Env:PSModulePath"
            Get-Short amodule | Should -Be '? ?'
            (Get-Answer amodule).Why | Should -BeLike "it may be on $script:NoDrive\*, which can't be reached right now"
            $null = New-TestProgram 'modules/AModule/AModule.psd1'
            Get-Short amodule | Should -Be 'Yes Yes'
        }
        It 'a name without an extension finds what Windows would start' {
            Add-TestTool is @{ executable = 'is' }
            $null = New-TestProgram 'links/is'; $cmd = New-TestProgram 'links/is.cmd'
            (Get-Answer is).Path | Should -Be $cmd
        }
    }

    Context 'a place this shell doesn''t look in' {
        It 'the folder for your own programs, which a load adds to PATH: installed, and available once it''s there' {
            $program = ConvertTo-DFPath (Join-Path $Env:XDG_BIN_HOME 'bat.exe'); $null = [IO.Directory]::CreateDirectory($Env:XDG_BIN_HOME); [IO.File]::WriteAllText($program, 'x')
            Get-Short bat | Should -Be 'Yes No'
            "$((Get-Answer bat).Path) $((Get-Answer bat).Why)" | Should -Be "$program this shell can't find it, because its folder isn't on PATH"
            $Env:Path += ";$Env:XDG_BIN_HOME"
            Get-Short bat | Should -Be 'Yes Yes'
        }
        It 'the place where the vendor''s own installer puts it: installed' {
            Add-TestTool claude @{ packages = @{ script = @{ id = 'https://example.com/i.ps1'; installed = '${PROGRAMFILES}/Vendor/claude.exe' } } }
            Get-Short claude | Should -Be 'No No'
            $null = New-Item -ItemType File -Force (Join-Path (Get-DFNativeRoot PROGRAMFILES) 'Vendor/claude.exe')
            Get-Short claude | Should -Be 'Yes No'
        }
        It 'a folder in quotes on PATH: PowerShell finds nothing there' {
            $null = New-TestProgram 'quoted/bat.exe'; $Env:Path += ";`"$script:Root\quoted`""
            Get-Short bat | Should -Be 'Yes No'
            (Get-Answer bat).Why | Should -Be "this shell can't find it, because its folder is in quotes on PATH"
            Get-Command bat.exe -CommandType Application -ErrorAction Ignore | Should -BeNullOrEmpty -Because 'this is what the answer rests on'
        }
        It 'the tool''s own folder, or the one that was noted, that can''t be read: unknown, naming it: <Case>' -ForEach @(
            @{ Case = 'own'; Do = { Add-TestTool bat @{ programFolders = @('${PROGRAMFILES}/Closed') } } }
            @{ Case = 'noted'; Do = { Update-DFMachineRecord { param([hashtable]$Tools) $Tools['bat'] = [ordered]@{ program = [ordered]@{ path = "$closed\bat.exe"; stamp = 'x' } } } } }
            @{ Case = 'below it'; Do = { Update-DFMachineRecord { param([hashtable]$Tools) $Tools['bat'] = [ordered]@{ programFolder = "$closed\more\bin" } } } }
        ) {
            $closed = ConvertTo-DFPath (Join-Path (Get-DFNativeRoot PROGRAMFILES) 'Closed'); $null = [IO.Directory]::CreateDirectory($closed)
            $null = & "$Env:SystemRoot\System32\icacls.exe" $closed /deny '*S-1-1-0:(RD)'
            try {
                & $Do
                Get-Short bat | Should -Be '? No'
                (Get-Answer bat).Why | Should -Match "^it may be in .*Closed, which can't be read$"
                Get-Short sd | Should -Be 'No No'
            } finally { $null = & "$Env:SystemRoot\System32\icacls.exe" $closed /remove:d '*S-1-1-0' }
            Get-Short bat | Should -Be 'No No'
        }
        It 'a drive on PATH that isn''t connected: unknown for a tool that was set up here, and for no other' {
            $Env:Path += ";$script:NoDrive\bin"
            Update-DFMachineRecord { param([hashtable]$Tools) $Tools['bat'] = [ordered]@{ state = 'ready' } }
            Get-Short bat | Should -Be '? No'
            (Get-Answer bat).Why | Should -BeLike "it may be on $script:NoDrive\*"
            Get-Short rustup | Should -Be 'No No'
        }
        It 'a package manager that can use a folder that isn''t on PATH, as pip does: unknown while it''s here, loaded or not' {
            Add-TestTool pip @{ packages = @{}; installs = @{ from = 'pypi'; install = @('pip'); offPath = $true } }
            Add-TestTool glances @{ packages = @{ pypi = 'glances' } }
            Get-Short glances | Should -Be 'No No'
            $null = New-TestProgram 'links/pip.exe'
            foreach ($loaded in @(), @('pip')) {
                Set-TestLoaded $loaded
                Get-Short glances | Should -Be '? No'
                (Get-Answer glances).Why | Should -Be "pip may have installed it in a folder that isn't on PATH"
            }
            $null = New-TestProgram 'links/glances.exe'; Get-Short glances | Should -Be 'Yes Yes'
        }
        It 'another version of Node, for a tool that came from npm: unknown, and only then' {
            Add-TestTool fnm @{ roles = @{ 'version-manager' = @{} }; installs = @{ from = 'fnm'; install = @('fnm'); foundAfterLoad = $true } }
            Add-TestTool node @{ packages = @{ fnm = '--lts' } }
            Add-TestTool npm @{ packages = @{}; requires = @('node'); installs = @{ from = 'npm'; install = @('npm'); foundAfterLoad = $true } }
            foreach ($name in 'one', 'two') { Add-TestTool $name @{ packages = @{ npm = $name } } }
            Update-DFMachineRecord { param([hashtable]$Tools) $Tools['one'] = [ordered]@{ state = 'ready'; source = 'npm'; needs = @('npm') } }
            $null = New-TestProgram 'links/node.exe'; $null = New-TestProgram 'links/npm.exe'; Set-TestLoaded fnm, node, npm
            "$(Get-Short one); $(Get-Short two)" | Should -Be 'No No; No No'
            $null = New-TestProgram 'links/fnm.exe'
            "$(Get-Short one); $(Get-Short two)" | Should -Be '? No; No No'
            (Get-Answer one).Why | Should -Be 'it may have been installed with another version that fnm manages'
        }
    }

    Context 'a package manager that isn''t loaded' {
        It 'unknown while it''s on this PC: <Case>' -ForEach @(
            @{ Case = 'found'; Files = 'shims/rustup.exe', 'links/cargo.exe' }, @{ Case = 'only found once rustup has loaded'; Files = @('shims/rustup.exe') }
        ) {
            foreach ($file in $Files) { $null = New-TestProgram $file }
            Get-Short sd | Should -Be '? No'
            (Get-Answer sd).Why | Should -Be "cargo may have installed it, and isn't loaded in this shell"
            Get-Short bat | Should -Be 'No No'
        }
        It 'no, when it''s loaded, or isn''t on this PC' {
            Get-Short sd | Should -Be 'No No'
            foreach ($file in 'shims/rustup.exe', 'links/cargo.exe') { $null = New-TestProgram $file }
            Set-TestLoaded rustup, cargo
            Get-Short sd | Should -Be 'No No'
        }
        It 'two managers that could each have brought the other, and neither is here: no' {
            Add-TestTool one @{ packages = @{ npm = 'one' }; installs = @{ from = 'npm'; install = @('one'); foundAfterLoad = $true } }
            Add-TestTool two @{ packages = @{ npm = 'two' }; installs = @{ from = 'npm'; install = @('two'); foundAfterLoad = $true } }
            Add-TestTool thing @{ packages = @{ npm = 'thing' } }
            Get-Short thing | Should -Be 'No No'; Get-Short one | Should -Be 'No No'
            $null = New-TestProgram 'links/one.exe'
            Get-Short thing | Should -Be '? No'
            (Get-Answer thing).Why | Should -Be "one and two may have installed it, and aren't loaded in this shell"
        }
    }

    Context 'two tools with one program name' {
        It 'one copy, and nothing says whose: unknown for both' {
            $null = New-TestProgram 'links/tldr.exe'
            Get-Short tealdeer | Should -Be '? ?'; Get-Short tlrc | Should -Be '? ?'
            (Get-Answer tlrc).Why | Should -Be "tldr.exe found; it could also be tealdeer's"
            (Get-Answer tlrc).Path | Should -Be ''
        }
        It 'that one of them was once set up tells nothing' {
            $null = New-TestProgram 'links/tldr.exe'
            Update-DFMachineRecord { param([hashtable]$Tools) $Tools['tealdeer'] = [ordered]@{ state = 'ready'; source = 'scoop' } }
            Get-Short tealdeer | Should -Be '? ?'
        }
        It 'one copy, the file DotForge installed: yes for that tool, no for the other' {
            Set-TestNote tealdeer (New-TestProgram 'links/tldr.exe')
            Get-Short tealdeer | Should -Be 'Yes Yes'; Get-Short tlrc | Should -Be 'No No'
        }
        It 'the same, and a place that couldn''t be searched: unknown for the other' {
            Add-TestTool tlrc @{ executable = 'tldr.exe'; packages = @{ crates = 'tlrc' } }
            $null = New-TestProgram 'shims/rustup.exe'
            Set-TestNote tealdeer (New-TestProgram 'links/tldr.exe')
            Get-Short tealdeer | Should -Be 'Yes Yes'; Get-Short tlrc | Should -Be '? No'
        }
        It 'two copies, one of them installed by DotForge: <Case>' -ForEach @(
            @{ Case = 'the first'; File = 'shims/tldr.exe'; Mine = 'Yes Yes'; Other = '? No' }, @{ Case = 'the second'; File = 'links/tldr.exe'; Mine = 'Yes ?'; Other = '? ?' }
        ) {
            $null = New-TestProgram 'shims/tldr.exe' 'first'; $null = New-TestProgram 'links/tldr.exe' 'second'
            Set-TestNote tealdeer (ConvertTo-DFPath (Join-Path $script:Root $File))
            Get-Short tealdeer | Should -Be $Mine; Get-Short tlrc | Should -Be $Other
        }
        It 'two copies, one noted for each: both yes, and only the first is available' {
            Set-TestNote tealdeer (New-TestProgram 'shims/tldr.exe' 'first'); Set-TestNote tlrc (New-TestProgram 'links/tldr.exe' 'second')
            Get-Short tealdeer | Should -Be 'Yes Yes'; Get-Short tlrc | Should -Be 'Yes No'
            (Get-Answer tlrc).Why | Should -Match 'this shell finds .*shims.tldr\.exe first'
        }
        It 'none, and every place was searched: no for both' { Get-Short tealdeer | Should -Be 'No No'; Get-Short tlrc | Should -Be 'No No' }
        It 'the noted file was replaced by another: unknown again' {
            $path = New-TestProgram 'links/tldr.exe'; Set-TestNote tealdeer $path
            [IO.File]::WriteAllText($path, 'another program')
            Get-Short tealdeer | Should -Be '? ?'; Get-Short tlrc | Should -Be '? ?'
        }
        It 'a launcher that starts another program now: unknown again, whether the old file is still there or not' {
            $old = New-TestProgram 'apps/tealdeer/tldr.exe' 'old'; New-TestShim tldr $old; Set-TestNote tealdeer $old
            Get-Short tealdeer | Should -Be 'Yes Yes'
            New-TestShim tldr (New-TestProgram 'apps/tlrc/tldr.exe' 'other')
            Get-Short tealdeer | Should -Be '? ?'; Get-Short tlrc | Should -Be '? ?'
            Remove-Item $old
            Get-Short tealdeer | Should -Be '? ?'
        }
        It 'found through a folder link: the same file' {
            $real = New-TestProgram 'apps/tealdeer/1.0/tldr.exe'
            $null = New-Item -ItemType Junction -Path "$script:Root\apps\tealdeer\current" -Target "$script:Root\apps\tealdeer\1.0"
            New-TestShim tldr "$script:Root\apps\tealdeer\current\tldr.exe"; Set-TestNote tealdeer $real
            Get-Short tealdeer | Should -Be 'Yes Yes'
        }
        It 'installed by DotForge through a manager that isn''t loaded, with another copy on PATH: yes, and unknown for the other' {
            $null = New-TestProgram 'shims/rustup.exe'
            $null = New-TestProgram 'links/tldr.exe' 'other'
            Set-TestNote tealdeer (New-TestProgram 'cargo/tldr.exe') @{ needs = @('cargo') }
            Get-Short tealdeer | Should -Be 'Yes ?'; Get-Short tlrc | Should -Be '? ?'
        }
        It 'a tool record of the user''s own with a shipped program name makes both unknown' {
            $null = New-TestProgram 'links/bat.exe'
            Get-Short bat | Should -Be 'Yes Yes'
            Add-TestTool mybat @{ executable = 'BAT.exe' }
            Get-Short bat | Should -Be '? ?'; Get-Short mybat | Should -Be '? ?'
        }
        It 'a record that spells it without .exe is about the same program: <Other> and <Own>' -ForEach @{ Other = 'tldr.exe'; Own = 'tldr' }, @{ Other = 'tldr'; Own = 'tldr.exe' }, @{ Other = 'tldr.exe'; Own = 'TLDR.EXE' } {
            $script:Db.Remove('tlrc'); Add-TestTool tealdeer @{ executable = $Other }; Add-TestTool mine @{ executable = $Own }
            $program = New-TestProgram 'links/tldr.exe'
            "$(Get-Short tealdeer); $(Get-Short mine)" | Should -Be '? ?; ? ?'
            Set-TestNote mine $program
            "$(Get-Short tealdeer); $(Get-Short mine)" | Should -Be 'No No; Yes Yes'
        }
        It 'a way of installing doesn''t count: powershell stays certain' {
            Add-TestTool powershell @{ executable = 'pwsh.exe' }
            Add-TestTool script @{ executable = 'pwsh.exe'; installerOnly = $true; packages = @{} }
            $null = New-TestProgram 'links/pwsh.exe'
            Get-Short powershell | Should -Be 'Yes Yes'; Get-Short script | Should -Be 'Yes Yes'
        }
    }

    Context 'a program beside another tool''s file' {
        BeforeEach { foreach ($name in 'uutils', 'gnupg') { $script:Db[$name] = Get-DFTestToolRecord $name } }
        It 'Git''s, MSYS2''s, Cygwin''s and UnxUtils'' dircolors isn''t uutils: <File>' -ForEach @(@{ File = 'msys-2.0.dll' }, @{ File = 'cygwin1.dll' }, @{ File = 'agrep.exe' }) {
            $null = New-TestProgram 'git/usr/bin/dircolors.exe'; $null = New-TestProgram "git/usr/bin/$File"
            $Env:Path = "$script:Root\git\usr\bin;$Env:Path"
            Get-Short uutils | Should -Be 'No No'
            (Get-Answer uutils).Why | Should -Match "the dircolors\.exe in .*usr.bin is another tool's"
            Test-DFToolInstalled -Tool $script:Db['uutils'] | Should -BeFalse
        }
        It 'Git''s and Microsoft''s xargs isn''t findutils: <File>' -ForEach @(@{ File = 'msys-2.0.dll' }, @{ File = 'cygwin1.dll' }, @{ File = 'coreutils-manager.exe' }) {
            $script:Db['findutils'] = Get-DFTestToolRecord findutils
            $null = New-TestProgram 'theirs/xargs.exe'; $null = New-TestProgram "theirs/$File"; $Env:Path = "$script:Root\theirs;$Env:Path"
            Get-Short findutils | Should -Be 'No No'
            New-TestShim xargs (New-TestProgram 'apps/uutils-findutils/xargs.exe')
            Get-Short findutils | Should -Be 'Yes No'
        }
        It 'uutils itself is found from each of its packages, with scoop''s Git in the same folder: <Case>' -ForEach @(
            @{ Case = 'scoop'; Do = { New-TestShim dircolors (New-TestProgram 'apps/uutils-coreutils/current/dircolors.exe') } }
            @{ Case = 'winget, a folder on PATH'; Do = { $null = New-TestProgram 'packages/uutils/dircolors.exe'; $Env:Path += ";$script:Root\packages\uutils" } }
            @{ Case = 'Chocolatey, a launcher that can''t be followed'; Do = { $null = New-TestProgram 'links/dircolors.exe' 'launcher' } }
        ) {
            $null = New-TestProgram 'apps/git/usr/bin/msys-2.0.dll'
            New-TestShim sh (New-TestProgram 'apps/git/bin/sh.exe'); New-TestShim gpg (New-TestProgram 'apps/git/usr/bin/gpg.exe')
            & $Do
            Get-Short uutils | Should -Be 'Yes Yes'
            Get-Short gnupg | Should -Be 'No No'
        }
        It 'its own copy behind Git''s: installed, and the shell finds Git''s first' {
            $null = New-TestProgram 'git/usr/bin/dircolors.exe'; $null = New-TestProgram 'git/usr/bin/msys-2.0.dll'; $null = New-TestProgram 'links/dircolors.exe'
            $Env:Path = "$script:Root\git\usr\bin;$Env:Path"
            Get-Short uutils | Should -Be 'Yes No'
            (Get-Answer uutils).Why | Should -Match 'finds .*usr.bin.dircolors\.exe first'
        }
        It 'GnuPG''s own gpg is found, and no program is started to find out' {
            Mock Invoke-DFFolderCheck { throw 'started' }
            $null = New-TestProgram 'links/gpg.exe'
            Get-Short gnupg | Should -Be 'Yes Yes'
        }
    }

    Context 'an empty file that Windows makes to start an app' {
        BeforeEach {
            # The real names, as a fresh Windows 11 and one with Python from the Store have them (2026-12-31).
            function New-TestAlias([string[]]$App) { foreach ($folder in @('') + $App) { $null = New-TestProgram "apps/$folder/python.exe" '' } }
            $script:Db['python'] = Import-DFToolDb -Name python | ForEach-Object { $_['python'] }
            Add-TestTool pip @{ packages = @{}; requires = @('python'); installs = @{ from = 'pypi'; install = @('pip'); offPath = $true } }
            $Env:Path += ";$script:Root\apps"
            $script:Installer = 'Microsoft.DesktopAppInstaller_8wekyb3d8bbwe'; $script:Manager = 'PythonSoftwareFoundation.PythonManager_qbz5n2kfra8p0'
        }
        It 'only Windows'' own placeholder: not installed, and it says what the file is' {
            New-TestAlias $script:Installer
            Get-Short python | Should -Be 'No No'
            (Get-Answer python).Why | Should -Match "^the python\.exe in .*\\apps is Windows' placeholder, which only opens the Store$"
        }
        It 'Python from the Store, with the placeholder''s folder still there: installed' {
            New-TestAlias $script:Installer, 'PythonSoftwareFoundation.Python.3.13_qbz5n2kfra8p0'
            Get-Short python | Should -Be 'Yes Yes'
        }
        It 'Python''s install manager: unknown, because it may have no Python' {
            New-TestAlias $script:Installer, $script:Manager
            Get-Short python | Should -Be '? ?'
            (Get-Answer python).Why | Should -Match 'only starts one that is installed, and may have none'
            Get-Short pip | Should -Be '? No' -Because 'it comes with Python'
        }
        It 'the manager and a Python: installed' { New-TestAlias $script:Installer, $script:Manager, 'PythonSoftwareFoundation.Python.3.13_qbz5n2kfra8p0'; Get-Short python | Should -Be 'Yes Yes' }
        It 'the placeholder first on PATH, and a real program after it: installed, and this shell finds the placeholder first' {
            New-TestAlias $script:Installer
            $real = New-TestProgram 'later/python.exe'; $Env:Path += ";$script:Root\later"
            $answer = Get-Answer python
            "$(Get-Word $answer.Installed) $(Get-Word $answer.Available) $($answer.Path)" | Should -Be "Yes No $real"
            $answer.Why | Should -Match '^this shell finds .*\\apps\\python\.exe first$'
        }
        It 'an app that no record names is another product, also for a tool whose record says nothing about apps' {
            New-TestAlias 'Some.Other.App_123'; Get-Short python | Should -Be 'No No'
            (Get-Answer python).Why | Should -Match '^the python\.exe in .*\\apps belongs to App$'
            $null = New-TestProgram 'apps/bat.exe' ''; $null = New-TestProgram 'apps/1234Someone.Batter_123/bat.exe' ''
            Get-Short bat | Should -Be 'No No'; (Get-Answer bat).Why | Should -Match 'belongs to Batter$'
        }
        It 'a program that isn''t empty, and an empty one with no such folder, are programs' {
            New-TestAlias $script:Installer; [IO.File]::WriteAllText("$script:Root\apps\python.exe", 'real'); Get-Short python | Should -Be 'Yes Yes'
            $null = New-TestProgram 'apps/bat.exe' ''; Get-Short bat | Should -Be 'Yes Yes'
        }
    }

    It 'answers once for each program with a PATH that has a folder twice, in quotes, empty, relative, with a slash at its end, or behind a dead link' {
        $null = New-TestProgram 'links/bat.exe'
        foreach ($n in 1..25) { Add-TestTool "none$n" }   # With many programs, folders are listed.
        $null = [IO.Directory]::CreateDirectory("$script:Root\temp"); $null = New-Item -ItemType Junction -Path "$script:Root\dead" -Target "$script:Root\temp"; [IO.Directory]::Delete("$script:Root\temp")
        $Env:Path = ";`"$script:Root\links`";$script:Root\links\;$($script:Root.Replace('\', '/'))/links;;.;bin;$script:Root\dead;"
        $errors = $global:Error.Count
        $answer = @(Get-DFToolInventory -Tool $script:Db['bat'], $script:Db['sd'] -ToolDb $script:Db 2>&1)
        $global:Error.Count | Should -Be $errors
        $answer.Count | Should -Be 2
        "$($answer[0].Installed) $($answer[0].Available) $($answer[1].Installed)" | Should -Be 'True True False'
        @(Get-DFSearchFolder).Count | Should -Be 2
    }
    It 'changes nothing: PATH, variables, the session, the record' {
        $null = New-TestProgram 'shims/rustup.exe'; $null = New-TestProgram 'links/tldr.exe'; Set-TestLoaded rustup
        Update-DFMachineRecord { param([hashtable]$Tools) $Tools['bat'] = [ordered]@{ state = 'ready' } }
        $state = { "$(Get-ChildItem Env: | ForEach-Object { "$($_.Name)=$($_.Value)" })|$($script:DFSessionStatus.Keys)|$(Get-Content (Get-DFMachineRecordPath) -Raw)|$((Get-ChildItem $TestDrive -Recurse -File).FullName)" }
        $before = & $state
        $null = Get-DFToolInventory -Tool @($script:Db.Values) -ToolDb $script:Db
        & $state | Should -Be $before
    }
}

Describe 'Resolve-DFProgramCopy' {
    It 'agrees with Test-DFExecutableOnPath about what is on PATH, whatever the number of programs' {
        $root = ConvertTo-DFPath (Join-Path $TestDrive 'agree'); $null = [IO.Directory]::CreateDirectory("$root\a")
        foreach ($file in 'one.exe', 'two.cmd', 'three', 'four.txt') { [IO.File]::WriteAllText("$root\a\$file", 'x') }
        foreach ($more in 0, 40) {
            $names = @('one.exe', 'two', 'three', 'four', 'five') + @(1..($more + 1) | ForEach-Object { "none$_.exe" })
            $copies = Find-DFProgramCopy -Name $names -Folder "$root\a", "$root\none"
            foreach ($name in $names) { [bool]$copies[$name].Count | Should -Be (Test-DFExecutableOnPath -Name $name -PathValue "$root\a") -Because "$name, $more more" }
        }
    }
    It 'finds a program in a folder whose path starts with two backslashes, as a network folder''s does, and in the root of a drive: <More> more programs' -ForEach @{ More = 0 }, @{ More = 40 } {
        $root = ConvertTo-DFPath (Join-Path $TestDrive 'share'); $null = [IO.Directory]::CreateDirectory($root); [IO.File]::WriteAllText("$root\one.exe", 'x')
        $names = @('one.exe') + @(1..($More + 1) | ForEach-Object { "none$_.exe" })
        (Find-DFProgramCopy -Name $names -Folder "\\?\$root")['one.exe'] | Should -Be "\\?\$root\one.exe"
        $drive = [IO.Path]::GetPathRoot($Env:SystemRoot)
        $file = [IO.Directory]::GetFiles($drive) | Select-Object -First 1
        if ($file) { (Find-DFProgramCopy -Name (@([IO.Path]::GetFileName($file)) + $names) -Folder $drive)[[IO.Path]::GetFileName($file)] | Should -Be $file }
    }
}
