#Requires -Version 7.2
BeforeAll {
    . "$PSScriptRoot/TestSupport.ps1"
    foreach ($f in Get-DFTestModuleFile) { . $f }
    $script:Records = Import-DFToolDb -Name psmux, tmux, zellij, herdr
    $script:Variables = 'PSMUX_SESSION', 'TMUX', 'ZELLIJ', 'HERDR_ENV'
}

# The answers are what the real programs printed (psmux 3.4.0, tmux preview 2026-12-28, zellij 0.46.2, herdr 0.9.5).
Describe 'Get-DFToolSession' {
    BeforeEach { Mock Get-Command { [pscustomobject]@{ Source = 'C:\x\mux.exe' } } }
    It 'reads <Tool>''s list' -ForEach @(
        @{ Tool = 'psmux'; Lines = @("work`t2`t1", "my notes`t1`t0"); Expected = 'work Attached 2', 'my notes Running 1' }
        @{ Tool = 'tmux'; Lines = @("work`t1`t0"); Expected = @('work Running 1') }
        @{ Tool = 'zellij'; Lines = @('keep [Created 20s ago] ', 'old [Created 1h 2m 3s ago] (EXITED - attach to resurrect)', 'here [Created 5s ago] (current)'); Expected = 'keep Running ', 'old Stopped ', 'here Running ' }
        @{ Tool = 'herdr'; Lines = @('{"sessions":[{"default":true,"name":"default","running":false,"session_dir":"C:\\Users\\x\\herdr","socket_path":"C:\\x"},{"default":false,"name":"two","running":true,"session_dir":"C:\\x","socket_path":"C:\\x"},{"default":false,"name":"three","running":false,"session_dir":"C:\\x"}]}'); Expected = 'two Running ', 'three Stopped ' }
        @{ Tool = 'herdr'; Lines = @('{"sessions":[{"default":true,"name":"default","running":true,"session_dir":"C:\\x"}]}'); Expected = @('default Running ') }
    ) {
        Mock Invoke-DFBoundedProcess { [pscustomobject]@{ Lines = $Lines; ExitCode = 0 } }
        @(Get-DFToolSession -Tool $script:Records[$Tool] | ForEach-Object { "$($_.Name) $($_.State) $($_.Windows)" }) | Should -Be $Expected
    }
    It 'takes <Tool>''s "no sessions" error for an empty list' -ForEach @(
        @{ Tool = 'psmux'; Line = 'psmux: no server running on C:\Users\x\.psmux' }
        @{ Tool = 'tmux'; Line = 'no server running on C:/Users/x/AppData/Local/Temp/tmux-1000/default' }
        @{ Tool = 'zellij'; Line = 'No active zellij sessions found.' }
    ) {
        Mock Invoke-DFBoundedProcess { [pscustomobject]@{ Lines = @($Line); ExitCode = 1 } }
        Get-DFToolSession -Tool $script:Records[$Tool] | Should -BeNullOrEmpty
    }
    It 'reports any other error' {
        Mock Invoke-DFBoundedProcess { [pscustomobject]@{ Lines = @('access denied'); ExitCode = 1 } }
        { Get-DFToolSession -Tool $script:Records['tmux'] } | Should -Throw '*access denied*'
    }
}

Describe 'mux, muxl, fmux and muxk' {
    BeforeEach {
        $script:Saved = @{}; foreach ($name in $script:Variables) { $script:Saved[$name] = [Environment]::GetEnvironmentVariable($name); [Environment]::SetEnvironmentVariable($name, $null) }
        $script:Ran = [System.Collections.Generic.List[string]]::new()
        $script:Sessions = @()
        $script:Active = 'zellij', 'tmux', 'psmux', 'herdr'
        Mock Get-DFRole { [pscustomobject]@{ Members = 'herdr', 'psmux', 'tmux', 'zellij'; Winner = 'psmux' } }
        Mock Get-DFToolStatus { $script:Active | ForEach-Object { [pscustomobject]@{ Name = $_; State = 'Active' } } }
        Mock Invoke-DFMuxProgram { $script:Ran.Add("$($Tool.name) $($Argument -join ' ')") }
        Mock Get-DFToolSession { $script:Sessions | Where-Object Multiplexer -eq $Tool.name }
        Mock Get-DFMuxProgram { "C:\x\$($Tool.name).exe" }
        Mock Invoke-DFBoundedProcess { $script:Ran.Add("$([IO.Path]::GetFileNameWithoutExtension($FilePath)) $($ArgumentList -join ' ')"); [pscustomobject]@{ Lines = @(); ExitCode = 0 } }
        function New-TestSession([string]$Name, [string]$Multiplexer, [string]$State = 'Running') { [pscustomobject]@{ Name = $Name; Multiplexer = $Multiplexer; State = $State; Windows = $null } }
    }
    AfterEach { foreach ($name in $script:Variables) { [Environment]::SetEnvironmentVariable($name, $script:Saved[$name]) } }

    It 'opens main with the multiplexer that fills the role' {
        Enter-DFMuxSession; $script:Ran | Should -Be 'psmux new-session -A -s main'
    }
    It 'opens a named session with <With>' -ForEach @(
        @{ With = 'tmux'; Expected = 'tmux new-session -A -s work' }
        @{ With = 'zellij'; Expected = 'zellij attach --create work' }
        @{ With = 'herdr'; Expected = 'herdr --session work' }
    ) { Enter-DFMuxSession work -With $With; $script:Ran | Should -Be $Expected }
    It 'refuses a name that not every multiplexer takes: <_>' -ForEach 'two words', 'a.b', 'a:b', '-x', '=x' {
        { Enter-DFMuxSession $_ -ErrorAction Stop } | Should -Throw "*can't be a session's name*"
    }
    It 'says what to do when there is no multiplexer' {
        $script:Active = @()
        { Enter-DFMuxSession -ErrorAction Stop } | Should -Throw '*herdr, psmux, tmux, zellij*Install-DFTool*'
    }
    It 'says so for one that is not set up, or not a multiplexer' {
        $script:Active = @('psmux')
        { Enter-DFMuxSession -With tmux -ErrorAction Stop } | Should -Throw '*Install-DFTool tmux*'
        { Enter-DFMuxSession -With fzf -ErrorAction Stop } | Should -Throw "*isn't a multiplexer*"
    }
    It 'switches inside the same program, and creates the session first when it is new' {
        $Env:PSMUX_SESSION = 'main'; $Env:TMUX = '/tmp/psmux-12120/default,1,0'
        Enter-DFMuxSession work
        $script:Ran | Should -Be 'psmux new-session -d -s work', 'psmux switch-client -t =work'
        $script:Ran.Clear(); $script:Sessions = @(New-TestSession work psmux)
        Enter-DFMuxSession work
        $script:Ran | Should -Be 'psmux switch-client -t =work'
    }
    It 'knows tmux from psmux, which sets TMUX too' {
        $tools = @($script:Records['tmux'], $script:Records['psmux'])
        $Env:TMUX = 'C:/Users/x/AppData/Local/Temp/tmux-1000/default,11612,0'; (Get-DFCurrentMux -Tool $tools).name | Should -Be 'tmux'
        $Env:PSMUX_SESSION = 'main'; $Env:TMUX = '/tmp/psmux-12120/default,1,0'; (Get-DFCurrentMux -Tool $tools).name | Should -Be 'psmux'
    }
    It 'does not start one multiplexer inside another' {
        $Env:ZELLIJ = '0'
        { Enter-DFMuxSession -ErrorAction Stop } | Should -Throw '*in a zellij session*Ctrl+G*'
        { Enter-DFMuxSession work -With zellij -ErrorAction Stop } | Should -Throw '*in a zellij session*'
        $script:Ran | Should -BeNullOrEmpty
    }
    It 'lists all, leaving out one that fails' {
        Mock Get-DFToolSession { if ($Tool.name -eq 'tmux') { throw 'tmux broke' }; New-TestSession "s-$($Tool.name)" $Tool.name }
        $found = Get-DFMuxSession -WarningVariable warned 3>$null
        $found.Name | Should -Be 's-psmux', 's-herdr', 's-zellij'
        $warned | Should -Match 'tmux broke'
        (Get-DFMuxSession -With zellij).Name | Should -Be 's-zellij'
    }
    It 'opens the picked session in its own multiplexer' {
        $script:Sessions = @(New-TestSession work psmux; New-TestSession work zellij)
        Mock Invoke-DFFzf { $InputItems | Where-Object { $_ -match 'zellij' } }
        Select-DFMuxSession; $script:Ran | Should -Be 'zellij attach --create work'
    }
    It 'ends the only session of a name' {
        $script:Sessions = @(New-TestSession work tmux)
        Stop-DFMuxSession work -Confirm:$false; $script:Ran | Should -Be 'tmux kill-session -t =work'
    }
    It 'asks which one when two have the name, and changes nothing' {
        $script:Sessions = @(New-TestSession work psmux; New-TestSession work zellij)
        { Stop-DFMuxSession work -Confirm:$false -ErrorAction Stop } | Should -Throw '*-With*'
        $script:Ran | Should -BeNullOrEmpty
        Stop-DFMuxSession work -With zellij -Confirm:$false; $script:Ran | Should -Be 'zellij kill-session work'
    }
    It 'deletes a stopped session, takes a list, and does nothing with -WhatIf' {
        $script:Sessions = @(New-TestSession old herdr Stopped; New-TestSession new herdr)
        $listed = @(Get-DFMuxSession)   # not in one pipeline: a mock can't be called while it is still giving its output
        $listed | Stop-DFMuxSession -WhatIf; $script:Ran | Should -BeNullOrEmpty
        $listed | Stop-DFMuxSession -Confirm:$false; $script:Ran | Should -Be 'herdr session delete old', 'herdr session stop new'
    }
}

Describe 'Get-DFInUseReason' {
    BeforeAll { $script:Found = [pscustomobject]@{ Manager = $null; Block = $null; Id = '' } }
    It 'names the running sessions of a multiplexer, and not the stopped ones' {
        Mock Get-DFToolSession { [pscustomobject]@{ Name = 'work'; State = 'Running' }; [pscustomobject]@{ Name = 'old'; State = 'Stopped' } }
        $reason = Get-DFInUseReason -Tool $script:Records['psmux'] -Found $script:Found -Operation update
        $reason | Should -Match 'muxk work -With psmux'; $reason | Should -Not -Match 'old'
    }
    It 'is empty without sessions, and for a tool that has none' {
        Mock Get-DFToolSession {}
        Get-DFInUseReason -Tool $script:Records['psmux'] -Found $script:Found -Operation remove | Should -BeNullOrEmpty
        Get-DFInUseReason -Tool (Import-DFToolDb -Name fzf)['fzf'] -Found $script:Found -Operation remove | Should -BeNullOrEmpty
        Should -Invoke Get-DFToolSession -Times 1 -Exactly
    }
    It 'refuses when the program can''t say' {
        Mock Get-DFToolSession { throw 'no answer' }
        Get-DFInUseReason -Tool $script:Records['tmux'] -Found $script:Found -Operation remove | Should -Match 'no answer'
    }
}

Describe 'A program that another tool brings a copy of (notBeside)' {
    BeforeEach {
        Remove-Item (Join-Path $TestDrive '*') -Recurse -Force -ErrorAction Ignore
        Set-DFTestXdg; Reset-DFTestSession
        $script:OldPath = $Env:Path
        function Add-TestProgram([string]$Folder, [string[]]$File) { $path = Join-Path $TestDrive $Folder; $null = New-Item -ItemType Directory -Force $path; foreach ($name in $File) { Set-Content (Join-Path $path $name) 'x' }; ConvertTo-DFPath $path }
        $script:Other = Add-TestProgram 'psmux' 'psmux.exe', 'tmux.exe'
        $script:Tool = $script:Records['tmux']
    }
    AfterEach { $Env:Path = $script:OldPath; Restore-DFTestXdg }
    It 'is not installed when only the other tool''s copy is there' {
        $Env:Path = $script:Other
        Test-DFToolInstalled -Tool $script:Tool | Should -BeFalse
        Get-DFSetupProgram -Tool $script:Tool | Should -BeNullOrEmpty
    }
    It 'is found behind the other copy, recorded, and first on PATH from then on' {
        $own = Add-TestProgram 'own' 'tmux.exe'; $Env:Path = "$script:Other;$own"
        Test-DFToolInstalled -Tool $script:Tool | Should -BeTrue
        Set-DFSetupProgramFirst -Tool $script:Tool
        (Get-Command tmux.exe).Source | Should -Be (Join-Path $own 'tmux.exe')
        (Get-DFMachineRecordState).Tools['tmux']['programFolder'] | Should -Be $own
        Update-DFMachineRecord { param([hashtable]$Tools) $Tools['tmux']['state'] = 'ready' }
        $Env:Path = "$script:Other;$own"; Add-DFRecordedProgramFolder -Records @($script:Tool)
        (Get-Command tmux.exe).Source | Should -Be (Join-Path $own 'tmux.exe')
    }
    It 'is found through scoop''s shim, and not when the shim starts the other tool''s copy' {
        $own = Add-TestProgram 'own' 'tmux.exe'; $shims = Add-TestProgram 'shims' 'tmux.exe', 'psmux.exe'
        Set-Content (Join-Path $shims 'tmux.shim') "path = `"$own\tmux.exe`""; $Env:Path = $shims
        Get-DFSetupProgram -Tool $script:Tool | Should -Be (Join-Path $own 'tmux.exe')
        Set-Content (Join-Path $shims 'tmux.shim') "path = `"$script:Other\tmux.exe`""
        Get-DFSetupProgram -Tool $script:Tool | Should -BeNullOrEmpty
    }
    It 'is found in its own folder when the shim is gone' {
        $folder = Join-Path $script:DFTestNativeRoot 'LOCALAPPDATA' 'Programs' 'tmux'; $null = New-Item -ItemType Directory -Force $folder; Set-Content (Join-Path $folder 'tmux.exe') 'x'
        try { $Env:Path = $script:Other; Get-DFSetupProgram -Tool $script:Tool | Should -Be (ConvertTo-DFPath (Join-Path $folder 'tmux.exe')) } finally { Remove-Item $folder -Recurse -Force }
    }
}

Describe 'The sessions block' {
    It 'is checked: <Why>' -ForEach @(
        @{ Why = 'open needs {name}'; Change = { param($s) $s.open = @('attach') }; Like = '*open must contain {name}*' }
        @{ Why = 'match needs a name'; Change = { param($s) $s.match = '^x' }; Like = '*group named name*' }
        @{ Why = 'create goes with switch'; Change = { param($s) $s.PSObject.Properties.Remove('switch') }; Like = '*both create and switch*' }
        @{ Why = 'list is needed'; Change = { param($s) $s.PSObject.Properties.Remove('list') }; Like = '*list must be*' }
    ) {
        $raw = Get-Content "$PSScriptRoot/../Tools/psmux.json" -Raw | ConvertFrom-Json
        @(Get-DFSessionSchemaError -Block $raw.roles.multiplexer -Path 'p').Count | Should -Be 0
        & $Change $raw.roles.multiplexer.sessions
        Get-DFSessionSchemaError -Block $raw.roles.multiplexer -Path 'p' | Should -BeLike $Like
    }
}

Describe 'The base configs' {
    It 'gives <_> the same settings in each flavor, with only the colors changed' -ForEach 'psmux/psmux.conf', 'tmux/tmux.conf', 'zellij/config.kdl' {
        $tool, $file = $_ -split '/'
        $plain = foreach ($flavor in 'mocha', 'macchiato', 'frappe', 'latte') {
            (Get-Content "$PSScriptRoot/../Tools/$tool/catppuccin-$flavor/$file" -Raw) -replace '#[0-9a-f]{6}', 'COLOR' -replace "catppuccin-$flavor", 'THEME'
        }
        @($plain | Select-Object -Unique).Count | Should -Be 1
        $plain[0] | Should -Not -Match '@\w+@'
    }
}
