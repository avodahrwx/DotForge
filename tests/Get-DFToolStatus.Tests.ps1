#Requires -Version 7.2
# What you have, and what loads: the status command as a whole, with real files on PATH and nothing mocked.
# V2 to V9 and the table of cases in docs/superpowers/specs/2026-12-31-tool-status-design.md.
Set-StrictMode -Version Latest
BeforeAll {
    . "$PSScriptRoot/TestSupport.ps1"
    foreach ($f in Get-DFTestModuleFile) { . $f }

    function Set-TestRecord([string]$Name, [hashtable]$Field = @{}) {
        $record = @{ name = $Name; executable = "$Name.exe"; packages = @{ scoop = $Name }; xdg = @{ method = 'env'; vars = @{ "$($Name.ToUpper())_HOME" = "`${XDG_CONFIG_HOME}/$Name" }; dirs = @("`${XDG_CONFIG_HOME}/$Name") } }
        foreach ($key in $Field.Keys) { $record[$key] = $Field[$key] }
        $record | ConvertTo-Json -Depth 8 | Set-Content (Join-Path $script:Tools "$Name.json")
    }
    function Set-TestConfigFile([string]$Text) { $path = Get-DFConfigFilePath; $null = New-Item -ItemType Directory -Force (Split-Path $path); Set-Content -LiteralPath $path $Text }
    function Set-TestEntry([hashtable]$Entries) { Update-DFMachineRecord { param([hashtable]$Tools) foreach ($name in $Entries.Keys) { $Tools[$name] = $Entries[$name] } } }
    function New-TestEntry([string]$By = 'config', [hashtable]$More = @{}) { [ordered]@{ state = 'ready'; requestedBy = $By } + $More }
    function New-TestProgram([string[]]$Name, [string]$Folder = 'bin') { foreach ($item in $Name) { $null = [IO.Directory]::CreateDirectory("$script:Root\$Folder"); [IO.File]::WriteAllText("$script:Root\$Folder\$item.exe", "$Folder $item") } }
    function Start-TestShell {
        Reset-DFTestSession; $script:DFSessionConfig = @{}; $script:DFSessionConfigured = $false; $script:DFConfigFromFile = $false
        Start-DFSession -ToolsPath $script:Tools *> $null
    }
    function Get-Word($Value) { if ($null -eq $Value) { '?' } elseif ($Value) { 'Yes' } else { 'No' } }
    # One tool as a row of V3's table: State, Installed, Available, Managed, Enabled, Loaded.
    function Get-Row([string]$Name) { $s = Get-DFToolStatus $Name 3>$null; "$($s.State) $((@($s.Installed, $s.Available, $s.Managed, $s.Enabled, $s.Loaded) | ForEach-Object { Get-Word $_ }) -join ' ')" }
    function Get-Names([hashtable]$With) { @(Get-DFToolStatus @With 3>$null | ForEach-Object { $_.Name }) -join ' ' }
}

Describe 'Get-DFToolStatus' {
    BeforeEach {
        Remove-Item (Join-Path $TestDrive '*') -Recurse -Force -ErrorAction Ignore
        Set-DFTestXdg; Reset-DFTestSession; Set-DFTestConfig $null; $script:DFToolAvailability = @{}
        $script:SavedPath = $Env:Path
        $script:Root = ConvertTo-DFPath (Join-Path $TestDrive 'pc'); $null = [IO.Directory]::CreateDirectory("$script:Root\bin")
        $Env:Path = "$script:Root\bin;$Env:SystemRoot\System32"
        $script:Tools = Join-Path $TestDrive 'Tools'; $null = New-Item -ItemType Directory -Force $script:Tools
        foreach ($tool in 'bat', 'btop', 'glow', 'lsd', 'ripgrep', 'zoxide', 'pip') { Set-TestRecord $tool }
        Set-TestRecord yq @{ xdg = $null }
        Set-TestRecord scoop @{ packages = @{}; xdg = $null; installs = @{ from = 'scoop'; install = @('scoop', 'install', '{id}') } }
        Set-TestRecord rustup
        Set-TestRecord cargo @{ packages = @{}; xdg = $null; requires = @('rustup'); installs = @{ from = 'crates'; install = @('cargo', 'install', '{id}'); foundAfterLoad = $true } }
        foreach ($tool in 'hexyl', 'sd') { Set-TestRecord $tool @{ packages = @{ crates = $tool } } }
        foreach ($tool in 'tealdeer', 'tlrc') { Set-TestRecord $tool @{ executable = 'tldr.exe' } }
        Set-TestRecord script @{ executable = 'cmd.exe'; packages = @{}; xdg = $null; installerOnly = $true }
        New-TestProgram bat, btop, glow, lsd, ripgrep, yq, scoop, rustup
        Mock Write-DFConflictNotice {}
        Set-TestEntry @{ bat = (New-TestEntry); lsd = (New-TestEntry); glow = (New-TestEntry) }
        Set-TestConfigFile "@{ Tools = @('bat', 'ripgrep', 'zoxide'); SkipConflictCheck = `$true }"
        Start-TestShell
    }
    AfterEach { $Env:Path = $script:SavedPath; $script:DFToolAvailability = @{}; Set-DFTestConfig $null; Reset-DFTestSession; Restore-DFTestXdg }

    Context 'the state and the facts (V3)' {
        It 'loaded, as the config asks' { Get-Row bat | Should -Be 'Active Yes Yes Yes Yes Yes' }
        It 'set up, and not in Tools' { Get-Row lsd | Should -Be 'Inactive Yes Yes Yes No No' }
        It 'taken out of Tools while this shell is open, or added' {
            Set-TestConfigFile "@{ Tools = @('glow', 'btop', 'yq') }"
            Get-Row bat | Should -Be 'Active Yes Yes Yes No Yes'; (Get-DFToolStatus bat).Detail | Should -Be "a new shell won't load it; DotForge has no record of installing it"
            Get-Row glow | Should -Be 'Inactive Yes Yes Yes Yes No'; (Get-DFToolStatus glow).Detail | Should -Match '^a new shell will load it'
            (Get-DFToolStatus btop).Detail | Should -Match "a new shell will ask for it, and it isn't set up: Initialize-DFTool btop"
            (Get-DFToolStatus yq).Detail | Should -Match '^a new shell will load it'
            (Get-DFToolStatus zoxide).Detail | Should -Match "a new shell won't ask for it"
        }
        It 'the installation in use was uninstalled, and another one is here' {
            Set-TestEntry @{ bat = [ordered]@{ state = 'needs-adoption'; requestedBy = 'config'; uninstalledAt = '2027-01-01T12:00:00Z' }; lsd = [ordered]@{ state = 'needs-adoption'; requestedBy = 'config' } }
            Start-TestShell
            Get-Row bat | Should -Be 'NeedsAdoption Yes Yes Yes Yes No'
            $text = 'the installation it used was uninstalled on 2027-01-01. DotForge kept its settings, and leaves it out until you adopt the one that''s here: Initialize-DFTool bat'
            (Get-DFToolStatus bat).Detail | Should -Be "$text; DotForge has no record of installing it"
            # Not in Tools.
            Get-Row lsd | Should -Be 'Inactive Yes Yes Yes No No'
            (Get-DFToolStatus lsd).Detail | Should -BeLike 'the installation it used was uninstalled. DotForge kept its settings, and leaves it out*'
            Get-Names @{ Managed = $true } | Should -Match 'bat.*lsd'
            Get-Names @{ Missing = $true } | Should -Not -Match 'bat'
            Get-Names @{ Installed = $true; Unmanaged = $true } | Should -Not -Match 'bat|lsd'
            [IO.File]::Delete("$script:Root\bin\bat.exe"); $script:DFToolAvailability = @{}
            (Get-DFToolStatus bat).Detail | Should -BeLike '*its program is gone*'
            (Get-DFToolStatus bat).Detail | Should -Not -Match 'the one that''s here'
        }
        It 'tried with Register-DFTool' {
            Register-DFTool -Name lsd -ToolsPath $script:Tools *> $null
            Get-Row lsd | Should -Be 'Active Yes Yes Yes No Yes'
            (Get-DFToolStatus lsd).RequestedBy | Should -Be 'Register-DFTool'
        }
        It 'installed by DotForge from a manager that isn''t loaded' {
            New-TestProgram hexyl -Folder cargo
            $path = "$script:Root\cargo\hexyl.exe"
            Set-TestEntry @{ hexyl = (New-TestEntry config @{ source = 'crates'; needs = @('cargo'); program = [ordered]@{ path = $path; stamp = (Get-DFFileStamp -Path $path) } }) }
            Get-Row hexyl | Should -Be 'Inactive Yes No Yes No No'
            $status = Get-DFToolStatus hexyl
            $status.Path | Should -Be $path; $status.Source | Should -Be 'crates'
            $status.Detail | Should -Be "DotForge installed it from crates; this shell can't find it, because cargo isn't loaded; to use it here: Register-DFTool hexyl; to load it in every shell, add it to Tools"
        }
        It 'installed by DotForge, as which package: only when it''s the one tool you ask for, and only when that was noted' {
            New-TestProgram hexyl -Folder cargo
            $program = [ordered]@{ path = "$script:Root\cargo\hexyl.exe"; stamp = (Get-DFFileStamp -Path "$script:Root\cargo\hexyl.exe") }
            Set-TestEntry @{ hexyl = (New-TestEntry config @{ source = 'crates'; package = [ordered]@{ id = 'hexyl-bin' }; needs = @('cargo'); program = $program }) }
            (Get-DFToolStatus hexyl).Detail | Should -Match '^DotForge installed it from crates \(hexyl-bin\); '
            (Get-DFToolStatus hexyl, lsd | Where-Object Name -eq hexyl).Detail | Should -Not -Match 'hexyl-bin|installed it from'
        }
        It 'set up, and not in Tools: what you can do, and not in a list' {
            (Get-DFToolStatus lsd).Detail | Should -Be 'to use it here: Register-DFTool lsd; to load it in every shell, add it to Tools; DotForge has no record of installing it'
            (Get-DFToolStatus lsd, btop | Where-Object Name -eq lsd).Detail | Should -Be ''
        }
        It 'a tool whose setup has to download something' {
            Set-TestRecord btop @{ setup = @{ downloads = @{ what = 'its themes'; unless = '${BTOP_DATA}/themes' } }; xdg = @{ method = 'env'; dirs = @('${XDG_DATA_HOME}/btop'); vars = @{ BTOP_DATA = '${XDG_DATA_HOME}/btop' }; native = @{ BTOP_DATA = @() } } }
            (Get-DFToolStatus btop).Detail | Should -Match '^Already installed\. Its setup needs a download: Install-DFTool btop'
            (Get-DFToolStatus btop, lsd | Where-Object Name -eq btop).Detail | Should -Be 'can be set up, with a download: Install-DFTool btop'
            $null = New-Item -ItemType File -Force (Join-Path $Env:XDG_DATA_HOME 'btop/themes/x')
            (Get-DFToolStatus btop, lsd | Where-Object Name -eq btop).Detail | Should -Be 'can be adopted'
        }
        It 'in Tools, never set up' { Get-Row ripgrep | Should -Be 'NotSetUp Yes Yes No Yes No' }
        It 'here, never asked for: what you can do' {
            Get-Row btop | Should -Be 'Inactive Yes Yes No No No'; (Get-DFToolStatus btop).Detail | Should -Be 'Already installed. DotForge can adopt it: Initialize-DFTool btop'
            (Get-DFToolStatus yq).Detail | Should -Be 'no setup needed: add it to Tools'
            # Nothing of its own, but what it needs isn't set up: adding it to Tools wouldn't be enough.
            New-TestProgram cargo
            (Get-DFToolStatus cargo).Detail | Should -Be 'Already installed. DotForge can adopt it: Initialize-DFTool cargo'
            (Get-DFToolStatus cargo, yq)[0].Detail | Should -Be 'can be adopted'
            Set-TestEntry @{ rustup = (New-TestEntry) }
            (Get-DFToolStatus cargo).Detail | Should -Be 'no setup needed: add it to Tools'
        }
        It 'in Tools, not installed' { Get-Row zoxide | Should -Be 'Missing No No No Yes No'; (Get-DFToolStatus zoxide).Detail | Should -Match 'Install-DFTool zoxide will install it via scoop' }
        It 'uninstalled after this shell loaded it' {
            Remove-Item "$script:Root\bin\bat.exe"
            Get-Row bat | Should -Be 'Active No No Yes Yes Yes'; (Get-DFToolStatus bat).Detail | Should -Be 'this shell loaded it, and its program is gone'
        }
        It 'loaded, though the program with its name is another tool''s: not called gone' {
            Set-TestRecord bat @{ notBeside = @('other.exe') }; New-TestProgram other
            (Get-DFToolStatus bat).Detail | Should -Match "is another tool's; this shell loaded it all the same"
        }
        It 'set up, then uninstalled' { Remove-Item "$script:Root\bin\lsd.exe"; Get-Row lsd | Should -Be 'Inactive No No Yes No No'; (Get-DFToolStatus lsd).Detail | Should -Be 'it was set up here, and its program is gone' }
        It 'not found, with a manager on the PC that isn''t loaded' { Get-Row sd | Should -Be 'Inactive ? No No No No'; (Get-DFToolStatus sd).Detail | Should -Be "cargo may have installed it, and isn't loaded in this shell" }
        It 'a program that two tools could have' { New-TestProgram tldr; Get-Row tlrc | Should -Be 'Inactive ? ? No No No' }
        It 'in ExcludeTools' {
            Set-TestConfigFile "@{ Tools = @('bat', 'pip'); ExcludeTools = @('pip') }"; Start-TestShell
            Get-Row pip | Should -Be 'Excluded No No No No No'; (Get-DFToolStatus pip).Detail | Should -Be 'excluded by ExcludeTools'
            (Get-DFToolStatus pip).Reasons.Count | Should -Be 0
        }
        It 'every reason, and a new shell''s can differ from this one''s' {
            Set-TestEntry @{ bat = (New-TestEntry manual) }
            Set-TestConfigFile "@{ Tools = @('bat', '+managed', '+manual') }"
            (Get-DFToolStatus bat).Reasons | Should -Be 'Tools', '+managed', '+manual'
            Set-TestConfigFile "@{ Tools = @('+manual') }"
            $status = Get-DFToolStatus bat
            $status.RequestedBy | Should -Be 'Tools'; $status.Reasons | Should -Be '+manual'; $status.Enabled | Should -BeTrue
        }
    }

    Context 'what a new shell really does' {
        It 'leaves out a tool that only draws icons while they''re off' {
            Set-TestRecord glow @{ nerdFont = 'required' }
            Set-TestConfigFile "@{ Tools = @('glow'); NerdFont = `$false }"
            (Get-DFToolStatus glow).Detail | Should -Match '^a new shell will leave it out, because icons are off \(see NerdFont\)'
            Start-TestShell
            (Get-DFToolStatus glow).Detail | Should -Be 'needs a Nerd Font (icons are off; see NerdFont); DotForge has no record of installing it'
            Set-TestConfigFile "@{ Tools = @('glow'); NerdFont = `$true }"
            (Get-DFToolStatus glow).Detail | Should -Match 'a new shell will load it'
        }
        It 'can''t load a tool without what it requires: <Case>' -ForEach @(
            @{ Case = 'not installed'; Do = { Remove-Item "$script:Root\bin\btop.exe" }; Says = "it needs btop, which isn't installed: Install-DFTool btop" }
            @{ Case = 'left out'; Do = { Set-TestConfigFile "@{ Tools = @('glow'); ExcludeTools = @('btop') }" }; Says = 'it needs btop, which your settings leave out' }
            @{ Case = 'not set up'; Do = {}; Says = "it needs btop, which won't load" }
            @{ Case = 'not set up itself, which a load looks at first'; Do = { Update-DFMachineRecord { param([hashtable]$Tools) $Tools.Remove('glow') }; Remove-Item "$script:Root\bin\btop.exe" }; Says = "it isn't set up: Initialize-DFTool glow" }
        ) {
            Set-TestRecord glow @{ requires = @('btop') }; Set-TestConfigFile "@{ Tools = @('glow') }"
            & $Do
            (Get-DFToolStatus glow).Detail | Should -Match "^a new shell will ask for it, and $([regex]::Escape($Says))"
            Set-TestConfigFile "@{ Tools = @('glow') }"; New-TestProgram btop; Set-TestEntry @{ btop = (New-TestEntry); glow = (New-TestEntry) }
            (Get-DFToolStatus glow).Detail | Should -Match '^a new shell will load it'
        }
        It 'leaves alone what you skipped, and what isn''t set up: <State>, in Tools <Asked>' -ForEach @(
            @{ State = 'skipped'; Asked = $true; Says = "a new shell will ask for it, and it's left alone, as you chose. To adopt it with your existing configuration: Initialize-DFTool yq -Existing Follow" }
            @{ State = 'skipped'; Asked = $false; Says = "it's left alone, as you chose. To adopt it with your existing configuration: Initialize-DFTool yq -Existing Follow" }
            @{ State = 'not-set-up'; Asked = $true; Says = "a new shell will ask for it, and its setup couldn't copy its config: disk full: Initialize-DFTool yq tries again" }
            @{ State = 'not-set-up'; Asked = $false; Says = "its setup couldn't copy its config: disk full: Initialize-DFTool yq tries again" }
        ) {
            Set-TestEntry @{ yq = [ordered]@{ state = $State; problem = @{ step = 'copy its config'; reason = 'disk full' } } }
            if ($Asked) { Set-TestConfigFile "@{ Tools = @('yq') }" }
            (Get-DFToolStatus yq).Detail | Should -Be $Says
        }
        It 'only asks for a program nobody can be sure of' {
            New-TestProgram tldr; Set-TestEntry @{ tlrc = (New-TestEntry) }; Set-TestConfigFile "@{ Tools = @('tlrc') }"
            $detail = (Get-DFToolStatus tlrc).Detail
            $detail | Should -Match 'a new shell will ask for it'; $detail | Should -Not -Match 'will load it'
        }
        It 'names the command that works for a program only you can tell apart: <Case>' -ForEach @(
            @{ Case = 'not asked for'; Tools = ''; Says = "tldr.exe found; it could also be tealdeer's; if it's tlrc: Install-DFTool tlrc" }
            @{ Case = 'a new shell will ask'; Tools = 'tlrc'; Says = "tldr.exe found; it could also be tealdeer's; a new shell will ask for it, and it isn't set up: Install-DFTool tlrc" }
            @{ Case = 'this shell asked'; Tools = 'tlrc'; Load = $true; Says = "not set up on this PC yet. Install-DFTool tlrc sets it up; tldr.exe found; it could also be tealdeer's" }
        ) {
            New-TestProgram tldr; Set-TestConfigFile "@{ Tools = @('$Tools') }"
            if ($_['Load']) { Start-TestShell }
            (Get-DFToolStatus tlrc).Detail | Should -Be $Says
        }
        It 'a program that came after this shell started: not called missing any more' {
            (Get-DFToolStatus zoxide).Detail | Should -Match "'zoxide\.exe' is not installed"
            New-TestProgram zoxide
            (Get-DFToolStatus zoxide).Detail | Should -Be "this shell didn't find it when it loaded its tools, and a new one will; DotForge has no record of installing it"
        }
        It 'a program in its own folder, which isn''t on PATH: says that, and not that it isn''t installed' {
            Set-TestRecord zoxide @{ programFolders = @('${PROGRAMFILES}/Zoxide') }
            $null = New-Item -ItemType File -Force (Join-Path (Get-DFNativeRoot PROGRAMFILES) 'Zoxide/zoxide.exe')
            (Get-DFToolStatus zoxide).Detail | Should -Be "this shell can't find it, because its folder isn't on PATH; Initialize-DFTool zoxide makes new shells find it there; DotForge has no record of installing it"
        }
    }

    Context 'the lists (V4, V5)' {
        It 'without a filter: this shell''s tools, in the order it loaded them' { Get-Names @{} | Should -Be (@($script:DFSessionStatus.Keys) -join ' '); Get-Names @{} | Should -Not -Match 'btop' }
        It '<Filter> looks at every tool' -ForEach @(
            @{ Filter = 'Installed'; Expected = 'bat btop glow lsd ripgrep rustup scoop yq' }
            @{ Filter = 'Managed'; Expected = 'bat glow lsd' }
            @{ Filter = 'Unmanaged'; Expected = 'btop cargo hexyl pip ripgrep rustup scoop sd tealdeer tlrc yq zoxide' }
            @{ Filter = 'Enabled'; Expected = 'bat ripgrep zoxide' }
            @{ Filter = 'Loaded'; Expected = 'bat' }
            @{ Filter = 'All'; Expected = 'bat btop cargo glow hexyl lsd pip ripgrep rustup scoop script sd tealdeer tlrc yq zoxide' }
        ) { Get-Names @{ $Filter = $true } | Should -Be $Expected }
        It 'two filters together: only the tools that fit both, each once: <First>, <Second>' -ForEach @(
            foreach ($first in 'Installed', 'Managed', 'Unmanaged', 'Enabled', 'Loaded', 'All', 'NotSetUp') { foreach ($second in 'Installed', 'Managed', 'Unmanaged', 'Enabled', 'Loaded', 'Missing') { if ($first -ne $second) { @{ First = $first; Second = $second } } } }
        ) {
            $one = (Get-Names @{ $First = $true }) -split ' '; $two = (Get-Names @{ $Second = $true }) -split ' '
            Get-Names @{ $First = $true; $Second = $true } | Should -Be (@($one | Where-Object { $_ -and $_ -in $two }) -join ' ')
        }
        It 'the filters for what a load did only name this shell''s tools' { Get-Names @{ Missing = $true } | Should -Be 'zoxide'; Get-Names @{ NotSetUp = $true } | Should -Be 'ripgrep'; Get-Names @{ Missing = $true; Name = 'pip' } | Should -Be '' }
        It 'unknown fits no filter, and is there with -All and by name' {
            New-TestProgram tldr
            Get-Names @{ Installed = $true } | Should -Not -Match '\b(tlrc|sd)\b'
            Set-TestConfigFile '@{ Tools = '
            Get-Names @{ Enabled = $true } | Should -Be ''
            Get-Names @{ All = $true } | Should -Match 'tlrc'; Get-Names @{ Name = 'tlrc' } | Should -Be 'tlrc'
        }
        It 'a way of installing is only there with -All, by name, or when a new shell asks for it' {
            Get-Names @{ Installed = $true } | Should -Not -Match 'script'; Get-Names @{ Name = 'script' } | Should -Be 'script'
            (Get-DFToolStatus script).Detail | Should -Not -Match 'set up'
            Set-TestConfigFile "@{ Tools = @('script') }"
            Get-Names @{ Installed = $true } | Should -Match 'script'
        }
        It 'a tool record of your own is one like any other, also when it replaces a shipped one' {
            Set-TestRecord mine @{ xdg = $null }; Set-TestRecord bat @{ executable = 'mybat.exe' }; New-TestProgram mine, mybat
            Get-Names @{ Installed = $true } | Should -Match '^bat .*mine'
            (Get-DFToolStatus bat).Path | Should -Be "$script:Root\bin\mybat.exe"
        }
    }

    Context 'installations (docs/superpowers/specs/2027-01-01-installations-design.md, N1 and N5)' {
        BeforeEach {
            # bat is in two places, glow in one, and what scoop has is known by its folder.
            Set-TestRecord scoop @{ packages = @{}; xdg = $null; installs = @{ from = 'scoop'; install = @('scoop', 'install', '{id}'); putsIn = @("$script:Root\scoop\{id}") } }
            New-TestProgram bat 'scoop\bat\current'
            Mock Get-DFWindowsProduct { }
            function Get-Place([object[]]$Of) { @($Of | Where-Object { $_ } | ForEach-Object { "$($_.Tool) $([IO.Path]::GetRelativePath($script:Root, $_.Path).Replace('\', '/'))$(if ($_.Via) { " via $($_.Via)" })$(if ($_.InUse) { ' *' })" }) }
            # The screen's lines, without the spaces that line the columns up.
            function Get-Screen([hashtable]$With) { @((Get-DFToolStatus @With 3>$null | Out-String -Width 300) -split "`r?`n" | Where-Object { $_.Trim() } | ForEach-Object { ($_ -replace ' +', ' ').Trim() }) }
        }
        It 'are on every row, as a list also for none and for one. Nothing has to be formatted to read them' {
            foreach ($name in 'zoxide', 'glow', 'bat') { , (Get-DFToolStatus $name).Installations | Should -BeOfType [object[]] -Because $name }
            @(foreach ($name in 'zoxide', 'glow', 'bat') { (Get-DFToolStatus $name).Installations.Count }) | Should -Be 0, 1, 2
            $row = Get-DFToolStatus -Installed 3>$null | Where-Object Name -eq 'bat'
            Get-Place $row.Installations | Should -Be 'bat bin/bat.exe *', 'bat scoop/bat/current/bat.exe via scoop'
            $row.Installations[0].PSObject.TypeNames[0] | Should -Be 'DotForge.Installation'
            (Get-DFToolStatus | Where-Object Name -eq 'bat').Installations.Count | Should -Be 2 -Because 'the plain list has them too'
        }
        It 'are the same facts on a row and with -Installations' {
            (Get-DFToolStatus bat).Installations | ConvertTo-Json -Depth 4 | Should -Be (Get-DFToolStatus bat -Installations | ConvertTo-Json -Depth 4)
        }
        It 'are copies: what a script does to one, to its paths or to the list changes nothing in DotForge' {
            $read = { (Get-DFToolStatus bat | ConvertTo-Json -Depth 5), (Get-DFToolStatus bat -Installations | ConvertTo-Json -Depth 5), ((Get-DFMachineRecordState).Tools['bat'] | ConvertTo-Json -Depth 5), (Get-DFToolNeed -Name bat) }
            $before = & $read
            foreach ($row in @(Get-DFToolStatus bat)) {
                foreach ($one in $row.Installations) { $one.Paths[0] = 'x'; foreach ($field in @($one.PSObject.Properties.Name)) { $one.$field = 'x' } }
                $row.Installations[0] = 'x'; $row.Installations = @()
            }
            foreach ($one in Get-DFToolStatus bat -Installations) { $one.InUse = $false; $one.Via = 'winget'; $one.Path = 'x'; $one.Paths = @() }
            & $read | Should -Be $before
            $first = Get-DFToolStatus bat; $second = Get-DFToolStatus bat
            [object]::ReferenceEquals($first.Installations, $second.Installations) | Should -BeFalse
            for ($i = 0; $i -lt 2; $i++) {
                [object]::ReferenceEquals($first.Installations[$i], $second.Installations[$i]) | Should -BeFalse
                [object]::ReferenceEquals($first.Installations[$i].Paths, $second.Installations[$i].Paths) | Should -BeFalse
            }
        }
        It '-Installations gives a row for each: <Case>' -ForEach @(
            @{ Case = 'one name'; With = @{ Name = 'bat' }; Want = 'bat bin/bat.exe *', 'bat scoop/bat/current/bat.exe via scoop' }
            @{ Case = 'names, in your order'; With = @{ Name = 'glow', 'zoxide', 'bat' }; Want = 'glow bin/glow.exe *', 'bat bin/bat.exe *', 'bat scoop/bat/current/bat.exe via scoop' }
            @{ Case = 'a filter'; With = @{ Enabled = $true }; Want = 'bat bin/bat.exe *', 'bat scoop/bat/current/bat.exe via scoop', 'ripgrep bin/ripgrep.exe *' }
            @{ Case = 'two filters'; With = @{ Managed = $true; Loaded = $true }; Want = 'bat bin/bat.exe *', 'bat scoop/bat/current/bat.exe via scoop' }
            @{ Case = 'what a load did'; With = @{ NotSetUp = $true }; Want = @('ripgrep bin/ripgrep.exe *') }
            @{ Case = 'a tool that isn''t here'; With = @{ Name = 'zoxide' }; Want = @() }
        ) { Get-Place (Get-DFToolStatus @With -Installations 3>$null) | Should -Be $Want }
        It '-Installations by itself lists what was found for every tool, and no way of installing' {
            $all = Get-DFToolStatus -Installations 3>$null
            @($all.Tool | Select-Object -Unique) | Should -Be 'bat', 'btop', 'glow', 'lsd', 'ripgrep', 'rustup', 'scoop', 'yq'
            @(Get-DFToolStatus -Installations -All 3>$null).Tool | Should -Contain 'script'
        }
        It 'a named tool that can''t be known: says so, because no rows would look like a no' {
            Get-DFToolStatus sd -Installations -WarningVariable warned 3>$null | Should -BeNullOrEmpty
            $warned | Should -Be "DotForge: no installation of sd was found, and that isn't certain: cargo may have installed it, and isn't loaded in this shell."
        }
        It 'named tools that certainly aren''t here: says so in one line, also when others are' {
            $null = Get-DFToolStatus zoxide, bat -Installations -WarningVariable warned 3>$null
            "$warned" | Should -Be 'DotForge: no installation of zoxide was found.'
            $null = Get-DFToolStatus zoxide, bat -Multiple -WarningVariable warned 3>$null; $warned | Should -BeNullOrEmpty
            $null = Get-DFToolStatus -Installations -WarningVariable warned 3>$null; "$warned" | Should -Not -Match 'no installation of'
        }
        It '-Multiple is a filter: tools that are here more than once, with and without -Installations' {
            Get-Names @{ Multiple = $true } | Should -Be 'bat'
            Get-Names @{ Multiple = $true; Name = 'glow', 'bat' } | Should -Be 'bat'
            Get-Names @{ Multiple = $true; Unmanaged = $true } | Should -Be ''
            Get-Place (Get-DFToolStatus -Multiple -Installations 3>$null) | Should -Be 'bat bin/bat.exe *', 'bat scoop/bat/current/bat.exe via scoop'
            Get-Screen @{ Multiple = $true } | Select-Object -Last 1 | Should -Match '^bat Active Yes Yes Yes Yes 2 installations found'
        }
        It '-Multiple counts only what is certainly another installation of the tool: not <Case>' -ForEach @(
            @{ Case = 'another app''s program of that name'; Make = {
                foreach ($folder in '', '4711Someone.NanaGlow_abc\') { $null = [IO.Directory]::CreateDirectory("$script:Root\apps\$folder"); [IO.File]::WriteAllText("$script:Root\apps\${folder}glow.exe", '') }; $Env:Path += ";$script:Root\apps" } }
            @{ Case = 'a file that only starts a program, nobody knows which'; Make = {
                Set-TestRecord glow @{ executable = 'glow' }; $null = [IO.Directory]::CreateDirectory("$script:Root\cmd"); [IO.File]::WriteAllText("$script:Root\cmd\glow.cmd", '@echo'); $Env:Path += ";$script:Root\cmd" } }
        ) {
            & $Make
            @(Get-DFToolStatus glow -Installations 3>$null).Count | Should -Be 2 -Because 'both are shown'
            Get-Names @{ Multiple = $true } | Should -Be 'bat'
        }
        It '-Multiple doesn''t count a program that could be another tool''s' {
            New-TestProgram tldr; New-TestProgram tldr 'later'; $Env:Path += ";$script:Root\later"
            Get-Names @{ Multiple = $true } | Should -Be 'bat'
        }
        It 'a group is the same as its tools, typed' {
            Mock Get-DFGroupDb { $db = [System.Collections.Specialized.OrderedDictionary]::new([StringComparer]::OrdinalIgnoreCase); $db['view'] = [pscustomobject]@{ Description = ''; Tools = [string[]]@('bat', 'glow') }; $db }
            Get-Names @{ Name = '+view' } | Should -Be 'bat glow'
            Get-Place (Get-DFToolStatus +view -Installations) | Should -Be (Get-Place (Get-DFToolStatus bat, glow -Installations))
            Get-Names @{ Name = 'glow', '+view' } | Should -Be 'glow bat'
            (Get-DFToolStatus +nosuch 3>&1) | Should -Match "unknown group '\+nosuch'"
        }
        It 'on screen, one tool: a line for each, and nothing extra for one' {
            $text = Get-Screen @{ Name = 'bat' }; $at = [array]::IndexOf($text, @($text -like 'Installations found*')[0])
            $root = $script:Root -replace [regex]::Escape($HOME), '~'
            $text[$at] | Should -Be "Installations found : in use ? via ? $root\bin\bat.exe"
            $text[$at + 1] | Should -Be "? via scoop $root\scoop\bat\current\bat.exe"
            $text[$at + 2] | Should -Match '^Detail :'
            Get-Screen @{ Name = 'glow' } | Where-Object { $_ -match 'nstallation' } | Should -BeNullOrEmpty
        }
        It 'on screen, rows: what isn''t known is a ?, and another product says so' {
            foreach ($folder in '', '4711Someone.NanaGlow_abc\') { $null = [IO.Directory]::CreateDirectory("$script:Root\apps\$folder"); [IO.File]::WriteAllText("$script:Root\apps\${folder}glow.exe", '') }; $Env:Path += ";$script:Root\apps"
            $root = $script:Root -replace [regex]::Escape($HOME), '~'
            $text = Get-Screen @{ Name = 'bat', 'glow'; Installations = $true }
            $text[0] | Should -Be 'Tool Version Part of Via In use Path'
            $text | Select-Object -Skip 2 | Should -Be "bat ? ? Yes $root\bin\bat.exe", "bat ? scoop No $root\scoop\bat\current\bat.exe", "glow ? ? Yes $root\bin\glow.exe", "glow ? NanaGlow No $root\apps\glow.exe (another product)"
        }
        It 'on screen, a narrow window: a long path goes on in the next line, and isn''t cut off' {
            $text = (Get-DFToolStatus bat -Installations | Out-String -Width 70) -replace '\s+', ''
            $text | Should -Match ([regex]::Escape("$($script:Root -replace [regex]::Escape($HOME), '~')\scoop\bat\current\bat.exe"))
        }
        It 'the one DotForge uses isn''t the one this shell finds: names both' {
            Set-TestEntry @{ bat = (New-TestEntry -More @{ programFolder = "$script:Root\scoop\bat\current" }) }
            $row = Get-DFToolStatus bat
            Get-Place $row.Installations | Should -Be 'bat scoop/bat/current/bat.exe via scoop *', 'bat bin/bat.exe'
            @($row.Installations | Where-Object Resolved).Path | Should -Be "$script:Root\bin\bat.exe"
            $row.Path | Should -Be "$script:Root\scoop\bat\current\bat.exe"
            $row.Detail | Should -Match ([regex]::Escape("this shell finds $(Format-DFHomePath "$script:Root\bin\bat.exe"), and DotForge uses $(Format-DFHomePath $row.Path)"))
            $text = Get-Screen @{ Name = 'bat' }
            @($text -match 'in use .*scoop.bat').Count | Should -Be 1; @($text -match '^this shell .*bin.bat').Count | Should -Be 1
            (Get-Screen @{ Name = 'bat'; Installations = $true }) -match 'this shell' | Should -Match '^bat \? \? this shell '
        }
        It 'a place nobody can look in: one warning for a list, and a line for one tool. Not in the plain lists' {
            $gone = @('Q', 'R', 'V', 'Y') | Where-Object { -not (Test-Path "${_}:\") } | Select-Object -First 1
            $Env:Path += ";${gone}:\tools"
            foreach ($with in @{ Installations = $true }, @{ Multiple = $true }, @{ Name = 'bat', 'glow'; Installations = $true }) {
                $null = Get-DFToolStatus @with -WarningVariable warned 3>$null
                @($warned).Count | Should -Be 1 -Because ($with.Keys -join ' ')
                "$warned" | Should -Match "^DotForge: there may be more installations on ${gone}:.*can't be reached right now\.`$"
            }
            (Get-DFToolStatus bat).Detail | Should -Match "there may be another one on ${gone}:"
            $plain = Get-DFToolStatus -Installed -WarningVariable warned 3>$null; $warned.Count | Should -Be 0; ($plain | Where-Object Name -eq 'glow').Detail | Should -Not -Match 'there may be'
        }
        It 'says found, and never all' {
            $text = @(foreach ($with in @{ Name = 'bat' }, @{ Multiple = $true }, @{ Installations = $true }) { Get-Screen $with }) -join "`n"
            $text | Should -Match 'found'; $text | Should -Not -Match '\ball\b'
        }
    }

    Context 'released tools, and the ones you could adopt' {
        BeforeEach {
            function Set-TestReleased([string[]]$Name) { Update-DFMachineRecord { param([hashtable]$Tools) foreach ($item in $Name) { $entry = Get-DFMachineRecordEntry -Tools $Tools -Name $item; Set-DFEntryReleased -Entry $entry; $entry['released']['at'] = '2027-01-01T12:00:00Z' } } }
            Set-TestReleased bat, lsd, yq
        }
        It 'enabled, managed and loaded stay three answers, also in the shell where you released it' {
            Get-Row bat | Should -Be 'Active Yes Yes No Yes Yes'
            Start-TestShell
            Get-Row bat | Should -Be 'Released Yes Yes No Yes No'
            Get-Row lsd | Should -Be 'Inactive Yes Yes No No No'
        }
        It 'says when, what in your config asks for it, and the two things you can do: <Case>' -ForEach @(
            @{ Case = 'by name'; Config = "Tools = @('bat')"; Says = 'in Tools'; Stop = '; to stop asking for it: take it out of Tools' }
            @{ Case = 'by a group'; Config = "Tools = @('+core')"; Says = 'through +core'; Stop = "; to stop asking for it: add 'bat' to ExcludeTools" }
            @{ Case = 'by both'; Config = "Tools = @('bat', '+core')"; Says = 'through +core'; Stop = "; to stop asking for it: add 'bat' to ExcludeTools" }
        ) {
            Mock Get-DFGroupDb { $db = [System.Collections.Specialized.OrderedDictionary]::new([StringComparer]::OrdinalIgnoreCase); $db['core'] = [pscustomobject]@{ Description = ''; Tools = [string[]]@('bat', 'yq') }; $db }
            Set-TestConfigFile "@{ $Config }"
            foreach ($again in $false, $true) {
                if ($again) { Start-TestShell }
                (Get-DFToolStatus bat).Detail | Should -Be "you released it on 2027-01-01; your config still asks for it $Says, and it doesn't load by itself; to adopt it again: Initialize-DFTool bat$Stop"
            }
            (Get-DFToolStatus bat, glow)[0].Detail | Should -Be "you released it on 2027-01-01; your config still asks for it $Says, and it doesn't load by itself"
        }
        It 'not asked for: when, and how to adopt it again; and how to install it again when it''s gone' {
            (Get-DFToolStatus lsd).Detail | Should -Be 'you released it on 2027-01-01; to adopt it again: Initialize-DFTool lsd'
            (Get-DFToolStatus yq).Detail | Should -Be 'you released it on 2027-01-01; to adopt it again: Initialize-DFTool yq'
            [IO.File]::Delete("$script:Root\bin\lsd.exe"); $script:DFToolAvailability = @{}
            (Get-DFToolStatus lsd).Detail | Should -Be 'you released it on 2027-01-01; to install it again: Install-DFTool lsd'
        }
        It 'a tool that needs one' {
            Set-TestRecord glow @{ requires = @('yq') }; Set-TestConfigFile "@{ Tools = @('glow') }"
            (Get-DFToolStatus glow).Detail | Should -Match '^a new shell will ask for it, and it needs yq, which you released'
            (Get-DFToolStatus yq).Detail | Should -Be "you released it on 2027-01-01; your config still asks for it (needed by glow), and it doesn't load by itself; to adopt it again: Initialize-DFTool yq"
        }
        It '-Released lists them, with what you can do' {
            Get-Names @{ Released = $true } | Should -Be 'bat lsd yq'
            (Get-DFToolStatus -Released)[1].Detail | Should -Match 'Initialize-DFTool lsd'
            Get-Names @{ Released = $true; Enabled = $true } | Should -Be 'bat'
        }
        It '-Unmanaged is every tool that isn''t managed, and nothing else' {
            $all = @(Get-DFToolStatus -All 3>$null | Where-Object { $_.Name -ne 'script' })
            Get-Names @{ Unmanaged = $true } | Should -Be (@($all | Where-Object { -not $_.Managed }).Name -join ' ')
            Get-Names @{ Unmanaged = $true } | Should -Match '^bat .*lsd.* yq'
        }
        It '-Adoptable: <Case>' -ForEach @(
            @{ Case = 'never set up'; Name = 'btop'; Is = $true }
            @{ Case = 'nothing to set up'; Name = 'yq'; Entry = @{}; Is = $true }
            @{ Case = 'its setup failed'; Name = 'btop'; Entry = @{ state = 'not-set-up' }; Is = $true }
            @{ Case = 'waiting for you to adopt the one that stayed'; Name = 'btop'; Entry = @{ state = 'needs-adoption' }; Is = $true }
            @{ Case = 'managed'; Name = 'glow'; Is = $false }
            @{ Case = 'needs action, so managed'; Name = 'glow'; Entry = @{ state = 'needs-action' }; Is = $false }
            @{ Case = 'released'; Name = 'bat'; Is = $false }
            @{ Case = 'skipped'; Name = 'btop'; Entry = @{ state = 'skipped' }; Is = $false }
            @{ Case = 'not installed'; Name = 'zoxide'; Is = $false }
            @{ Case = 'can''t tell'; Name = 'sd'; Is = $false }
            @{ Case = 'a way of installing'; Name = 'script'; Is = $false }
        ) {
            if ($_['Entry']) { Set-TestEntry @{ $Name = [ordered]@{} + $_['Entry'] } } elseif ($Name -eq 'yq') { Update-DFMachineRecord { param([hashtable]$Tools) $Tools.Remove('yq') } }
            ($Name -in @(Get-DFToolStatus -Adoptable 3>$null).Name) | Should -Be $Is
        }
        It 'a record that can''t be read: neither list has a tool' {
            Set-Content (Get-DFMachineRecordPath) '{ "schema": 1, "tools": {{'
            Get-Names @{ Released = $true } | Should -Be ''; Get-Names @{ Adoptable = $true } | Should -Be ''
        }
    }

    Context 'by name' {
        It 'in your order, as DotForge spells them, each once; and one warning for one it doesn''t know' {
            (Get-DFToolStatus YQ, batt, Bat, yq, bat, batt -WarningVariable warned 3>$null).Name | Should -Be 'yq', 'bat'
            $warned.Count | Should -Be 1
            "$warned" | Should -Be "DotForge: there's no tool named 'batt'. Did you mean 'bat'?"
        }
        It 'nothing like it: says how to list them' { $null = Get-DFToolStatus nothinglikeit -WarningVariable warned 3>$null; "$warned" | Should -Match '-All lists them' }
    }

    Context 'before Start-DFSession' {
        BeforeEach { Reset-DFTestSession; $script:DFSessionStatus = $null; $script:DFSessionConfigured = $false; $script:DFSessionToolsPath = $script:Tools }
        It 'names and filters work' {
            Get-Names @{ Installed = $true; Unmanaged = $true } | Should -Be 'btop ripgrep rustup scoop yq'
            Get-Row bat | Should -Be 'Inactive Yes Yes Yes Yes No'
            Get-Names @{ Loaded = $true } | Should -Be ''
        }
        It 'without one, or with a filter for what a load did: says so, and how to see what is here: <Case>' -ForEach @{ Case = 'none'; With = @{} }, @{ Case = 'Missing'; With = @{ Missing = $true } } {
            Get-DFToolStatus @With -WarningVariable warned 3>$null | Should -BeNullOrEmpty
            "$warned" | Should -Match 'no session yet.*-Installed'
        }
    }

    Context 'the config and the record as they are now' {
        It 'a config that can''t be used: unknown for every tool, one warning with the line, and why in Detail' {
            Set-TestConfigFile "@{`n  Tools = @('bat'`n}"
            $status = @(Get-DFToolStatus -All -WarningVariable warned 3>$null)
            $warned.Count | Should -Be 1; "$warned" | Should -Match "can't tell what a new shell loads[\s\S]*line \d"
            @($status | Where-Object { $null -ne $_.Enabled }).Count | Should -Be 0
            $status[0].Detail | Should -Match 'mistake in the config'
            $status[0].Reasons.Count | Should -Be 0
        }
        It 'an unknown name, or another mistake: right, with a warning each time' {
            Set-TestConfigFile "@{ Tools = @('lsd', 'yqq'); Themee = 'x' }"
            foreach ($time in 1, 2) {
                $null = Get-DFToolStatus -WarningVariable warned 3>$null
                $warned.Count | Should -Be 2
                "$warned" | Should -Match "Did you mean 'Theme'\?.*Tools names yqq, which DotForge doesn't know\. Did you mean 'yq'\?"
            }
            Get-Names @{ Enabled = $true } | Should -Be 'lsd'
        }
        It 'a setting that was removed: says so, and what to use now' {
            Set-TestConfigFile "@{ Tools = @('lsd'); SkipTools = @('bat'); IgnoreConflicts = @('sort') }"
            $null = Get-DFToolStatus -WarningVariable warned 3>$null
            "$warned" | Should -Match "'SkipTools' was removed . .*ExcludeTools"
            "$warned" | Should -Match "'IgnoreConflicts' was removed . use Commands = @\{ sort = 'coreutils' \}"
        }
        It 'a record that can''t be read: Managed is unknown, and it says why' {
            Set-Content (Get-DFMachineRecordPath) '{ "schema": 1, "tools": {{'
            $status = Get-DFToolStatus bat -WarningVariable warned 3>$null
            Get-Word $status.Managed | Should -Be '?'
            "$warned" | Should -Match "can't tell which tools are set up: .*tools\.json can't be read"
            $status.Detail | Should -Be "can't tell whether it's set up, because the record can't be read"
            Get-Names @{ Managed = $true } | Should -Be ''; Get-Names @{ Unmanaged = $true } | Should -Be ''
        }
        It 'asked twice, with a change in between: the second answer is fresh, and no note is there twice' {
            $first = (Get-DFToolStatus zoxide).Detail
            (Get-DFToolStatus zoxide).Detail | Should -Be $first
            Remove-Item "$script:Root\bin\scoop.exe"
            (Get-DFToolStatus zoxide).Detail | Should -Match "can't install yet"
            New-TestProgram scoop, zoxide
            $status = Get-DFToolStatus zoxide
            "$($status.State) $($status.Installed)" | Should -Be 'Missing True'
            (Get-DFToolStatus zoxide).Detail | Should -Be $status.Detail
        }
    }

    Context 'looking changes nothing' {
        It 'gives copies: what a script does to one stays there' {
            $script:DFSessionStatus['bat'].Roles = [string[]]@('pager')
            $before = Get-DFToolStatus bat | ConvertTo-Json -Depth 4
            foreach ($status in Get-DFToolStatus bat) { $status.State = 'Failed'; $status.Roles[0] = 'x'; if ($status.Reasons.Count) { $status.Reasons[0] = 'x' }; $status.DetailItems.Add('x'); $status.Enabled = $false; $status.Name = 'x' }
            Get-DFToolStatus bat | ConvertTo-Json -Depth 4 | Should -Be $before
            Test-DFToolActive bat | Should -BeTrue
            $script:DFSessionStatus['bat'].Roles | Should -Be 'pager'
        }
        It 'leaves the shell, the session and every file as they were: <Case>' -ForEach @(
            @{ Case = 'plain'; With = @{} }, @{ Case = 'every tool'; With = @{ All = $true } }, @{ Case = 'installed'; With = @{ Installed = $true; Unmanaged = $true } }
            @{ Case = 'one tool'; With = @{ Name = 'sd' } }, @{ Case = 'missing'; With = @{ Missing = $true } }, @{ Case = 'needs action'; With = @{ NeedsAction = $true } }
            @{ Case = 'installations'; With = @{ Installations = $true } }, @{ Case = 'more than one'; With = @{ Multiple = $true; Installations = $true } }
        ) {
            New-TestProgram tldr
            Set-TestConfigFile "@{ Tools = @('glow', 'nosuch'); Theme = 'other'; Defaults = @{ pager = 'glow' } }"
            $null = Get-DFToolStatus -All 3>$null   # PowerShell's own first-time work
            $state = {
                $session = @($script:DFSessionStatus, $script:DFSessionConfig, $script:DFSessionConfigured, $script:DFConfigFromFile, $script:DFConfigProblem, $script:DFConfigMistake, $script:DFSessionRoleWinners,
                    @($script:DFSessionToolDb.Keys | Sort-Object), $script:DFSessionToolsPath, $script:DFToolAvailability, $script:DFMachineRecordWarned) | ConvertTo-Json -Depth 5 -WarningAction Ignore
                $shell = @(Get-ChildItem Env: | ForEach-Object { "$($_.Name)=$($_.Value)" }) + @(Get-Alias | ForEach-Object { "$($_.Name)>$($_.Definition)" }) + @(Get-ChildItem function: | ForEach-Object { $_.Name }) + @(Get-Module | ForEach-Object { $_.Name })
                $files = @(Get-ChildItem $TestDrive -Recurse -File | ForEach-Object { "$($_.FullName) $($_.Length) $($_.LastWriteTimeUtc.Ticks)" })
                $session, ($shell -join "`n"), ($files -join "`n")
            }
            $before = & $state
            $null = Get-DFToolStatus @With 3>$null
            & $state | Should -Be $before
        }
        It 'imports no older state file and sets no other PC''s record aside, before a session: <Case>' -ForEach @(
            @{ Case = 'older files'; File = 'setup-state.json'; Text = '{ "lsd": { "decision": "done" } }' }
            @{ Case = 'another PC'; File = 'tools.json'; Text = '{ "schema": 1, "machine": "0123456789abcdef", "tools": { "lsd": { "state": "ready", "source": "winget" } } }' }
        ) {
            Reset-DFTestSession; $script:DFSessionStatus = $null; $script:DFSessionConfigured = $false; $script:DFSessionToolsPath = $script:Tools
            $folder = Split-Path (Get-DFMachineRecordPath); Remove-Item "$folder\*"; Set-Content (Join-Path $folder $File) $Text
            $files = { @(Get-ChildItem $folder -Recurse -Force | ForEach-Object { "$($_.Name) $($_.LastWriteTimeUtc.Ticks)" }) -join '|' }
            $before = & $files
            $status = Get-DFToolStatus lsd -WarningVariable warned 3>$null
            & $files | Should -Be $before
            $warned.Count | Should -Be 0
            $status.Source | Should -Be ''
            if ($Case -eq 'another PC') { Get-Word $status.Managed | Should -Be 'No' }
            # A command that changes the record still does it.
            Update-DFMachineRecord { param([hashtable]$Tools) $Tools['bat'] = New-TestEntry } 3>$null
            & $files | Should -Not -Be $before
        }
        It 'starts no program' {
            Mock Invoke-DFManagerCommand { throw 'started' }; Mock Invoke-DFBoundedProcess { throw 'started' }; Mock Invoke-DFFolderCheck { throw 'started' }
            { Get-DFToolStatus -All 3>$null; Get-DFToolStatus -Multiple 3>$null; Get-DFToolStatus -Installations 3>$null } | Should -Not -Throw
        }
        It 'reads only the setup files it uses' {
            $all = @([IO.Directory]::GetFiles((Join-Path $PSScriptRoot '../Setup'), '*.ps1')).Count
            Mock Test-Path { $false } -ParameterFilter { $Path -eq 'function:New-DFSetupStep' }
            @(Get-DFSetupFile -Name DFNextShell, DFProgramCopy | ForEach-Object { [IO.Path]::GetFileName($_) }) | Should -Be 'DFNextShell.ps1', 'DFProgramCopy.ps1'
            @(Get-DFSetupFile).Count | Should -Be $all
        }
    }

    Context 'the facts in a script, and the look (V9)' {
        It 'stay true, false or null: sorted, filtered, as JSON and as PowerShell''s own XML' {
            $sd = @(Get-DFToolStatus -All 3>$null | Sort-Object Installed, Name | Where-Object { $null -eq $_.Installed } | Where-Object Name -eq 'sd')
            $sd.Count | Should -Be 1
            $json = $sd[0] | ConvertTo-Json -Depth 4 | ConvertFrom-Json
            $file = Join-Path $TestDrive 'status.xml'; $sd[0] | Export-Clixml $file; $xml = Import-Clixml $file
            foreach ($copy in $json, $xml) {
                , $copy.Installed | Should -BeNullOrEmpty; $copy.Available | Should -BeOfType [bool]; $copy.Available | Should -BeFalse
                $copy.Detail | Should -Be $sd[0].Detail
            }
        }
        It 'and through a PowerShell job' {
            $job = Start-ThreadJob { param($status) $status } -ArgumentList (Get-DFToolStatus sd)
            $null -eq ($job | Receive-Job -Wait -AutoRemoveJob).Installed | Should -BeTrue
        }
        It 'keeps every property there was before' {
            $names = (Get-DFToolStatus bat).PSObject.Properties.Name
            foreach ($name in 'Name', 'State', 'RequestedBy', 'Roles', 'NeedsAction', 'Warned', 'DetailItems', 'Detail') { $names | Should -Contain $name }
            (Get-DFToolStatus bat).PSObject.TypeNames | Should -Contain 'DotForge.ToolStatus'
        }
        It 'a list is a table with one line for each tool, and a long Detail is cut off' {
            $script:DFSessionStatus['bat'].DetailItems.Add('long ' * 60)
            $lines = @((Get-DFToolStatus | Out-String -Width 120) -split "`r?`n" | Where-Object { $_.Trim() })
            $lines[0] -replace ' +', ' ' | Should -Match '^Name State RequestedBy Detail'
            $lines.Count | Should -Be 5
            @($lines | Where-Object { $_.Length -gt 120 }).Count | Should -Be 0
        }
        It 'a filtered list shows the facts as Yes, No and ?' {
            $lines = @((Get-DFToolStatus -All | Out-String -Width 120) -split "`r?`n" | Where-Object { $_.Trim() } | ForEach-Object { ($_ -replace ' +', ' ').Trim() })
            $lines[0] | Should -Be 'Name State Installed Managed Enabled Loaded Detail'
            $lines | Should -Contain 'btop Inactive Yes No No No can be adopted'
            $lines | Should -Contain "sd Inactive ? No No No cargo may have installed it, and isn't loaded in this shell"
        }
        It 'one tool by name shows everything' {
            $text = (Get-DFToolStatus sd | Out-String -Width 120) -split "`r?`n" | Where-Object { $_ -match '^\w' } | ForEach-Object { ($_ -replace ' *: *', '=').Trim() }
            $text | Should -Be 'Name=sd', 'State=Inactive', 'Installed=?', 'Available=No', 'Managed=No', 'Enabled=No', 'Loaded=No', 'RequestedBy=', 'Reasons=', 'Roles=', 'Source=', 'Path=', "Detail=cargo may have installed it, and isn't loaded in this shell"
        }
    }
}
