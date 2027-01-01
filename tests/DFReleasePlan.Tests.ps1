#Requires -Version 7.2
# What a release may undo, and what stays and why: R4, R9, R14, R15 and R17 in docs/superpowers/specs/2027-01-01-release-tools-design.md,
# and "Undoing a change" in docs/tool-lifecycle.md. Runs the real git, with a settings file of its own.
Set-StrictMode -Version Latest
BeforeAll {
    . "$PSScriptRoot/TestSupport.ps1"
    foreach ($f in Get-DFTestModuleFile) { . $f }
    $script:Git = (Get-Command git -CommandType Application | Select-Object -First 1).Source

    function New-TestFile([string]$Path, [string]$Text = '# data') { $null = [IO.Directory]::CreateDirectory((Split-Path $Path)); [IO.File]::WriteAllText($Path, $Text); ConvertTo-DFPath $Path }
    function New-TestTool([string]$Name, [hashtable]$Field = @{}) {
        $tool = ConvertTo-DFToolRecord ((@{ name = $Name; executable = "$Name.exe" } + $Field) | ConvertTo-Json -Depth 9 | ConvertFrom-Json)
        $tool.folder = $script:Source; $script:Db[$Name] = $tool; $tool
    }
    function Set-TestNote([string]$Name, [object[]]$Artifact = @(), [hashtable]$Field = @{}) { Update-DFMachineRecord { param([hashtable]$Tools) $Tools[$Name] = @{ state = 'ready'; requestedBy = 'config'; artifacts = @($Artifact) } + $Field } }
    # A file as DotForge notes it. Who: Made, Found or Unknown.
    function New-TestNote([string]$Type, [string]$Path, [string]$Who = 'Made', [hashtable]$Field = @{}) {
        $note = [ordered]@{ type = $Type; path = $Path }
        if ($Type -eq 'deployed') { $note['hash'] = (Get-FileHash -LiteralPath $Path).Hash }
        foreach ($key in $Field.Keys) { $note[$key] = $Field[$key] }
        if ($Who -ne 'Unknown') { $note[$(if ($Type -eq 'seed') { 'created' } else { 'made' })] = $Who -eq 'Made' }
        if ($Who -eq 'Made' -and $Type -in 'deployed', 'link') { $note['stamp'] = Get-DFPieceStamp -Path $Path -Link:($Type -eq 'link') }
        $note
    }
    function Get-Change([string]$Name, [string[]]$Staying = @()) {
        $need = Get-DFStayingNeed -Name $Staying -ToolDb $script:Db -ToolsPath $script:Source
        @(Get-DFReleaseChange -Tool $script:Db[$Name] -Entry (Get-DFSetupEntry -Name $Name) -Need $need -ToolsPath $script:Source)
    }
    function Get-Answer([string]$Name, [string[]]$Staying = @()) { @(Get-Change $Name $Staying | ForEach-Object { "$($_.Kind) $($_.Do) $($_.Why)".Trim() }) }
    function Set-TestGit([string]$Name, [string]$Value, [switch]$Add) { $arguments = @(if ($Add) { '--add' }) + @($Name, $Value); & $script:Git config --global @arguments }
    function Get-TestGit([string]$Name) { @(& $script:Git -C $TestDrive config --global --get-all $Name) -join '|' }
    function Edit-TestFile([string]$Path) { [IO.File]::WriteAllText($Path, 'mine') }
    function New-TestLink([string]$Path, [string]$Target, [switch]$File) {
        $null = [IO.Directory]::CreateDirectory((Split-Path $Path))
        $null = New-Item -ItemType $(if ($File) { 'SymbolicLink' } else { 'Junction' }) -Path $Path -Target $Target -ErrorAction Stop
        ConvertTo-DFPath $Path
    }
    $probe = Join-Path $TestDrive 'probe'; [IO.File]::WriteAllText($probe, 'x')
    $script:CanLinkFiles = try { $null = New-Item -ItemType SymbolicLink -Path "$probe.link" -Target $probe -ErrorAction Stop; $true } catch { $false }
}

Describe 'What a release may undo' -Skip:(-not $IsWindows) {
    BeforeEach {
        $script:Root = Join-Path $TestDrive ([guid]::NewGuid())
        Set-DFTestXdg -Root (Join-Path $script:Root 'xdg'); Reset-DFTestSession; Set-DFTestConfig $null
        $script:Source = Join-Path $script:Root 'Tools'; $null = New-Item -ItemType Directory -Force $script:Source
        $script:Db = @{}
        $script:SavedPath = $Env:Path; $script:SavedGit = $Env:GIT_CONFIG_GLOBAL; $script:SavedSystem = $Env:GIT_CONFIG_NOSYSTEM
        $script:Bin = Join-Path $script:Root 'bin'; $null = New-Item -ItemType Directory $script:Bin
        $Env:Path = @($script:Bin, (Split-Path $script:Git)) -join ';'
        $script:Settings = Join-Path $script:Root 'gitconfig'; [IO.File]::WriteAllText($script:Settings, '')
        $Env:GIT_CONFIG_GLOBAL = $script:Settings; $Env:GIT_CONFIG_NOSYSTEM = '1'
        $script:File = New-TestFile "$Env:XDG_CONFIG_HOME/runa/theme.conf"
        Mock Invoke-DFManagerCommand { throw 'a package manager was started' }
        Mock Invoke-DFNativeCommand { throw 'a program was started as administrator' }
    }
    AfterEach {
        $Env:Path = $script:SavedPath; $Env:GIT_CONFIG_GLOBAL = $script:SavedGit; $Env:GIT_CONFIG_NOSYSTEM = $script:SavedSystem
        Set-DFTestConfig $null; Restore-DFTestXdg; Reset-DFTestSession
    }

    Context 'the rule' {
        It '<Origin>, needed: <Needed> -> <Do>' -ForEach @(
            @{ Origin = 'Made'; Needed = 'No'; Do = 'Undo' }; @{ Origin = 'Made'; Needed = 'Yes'; Do = 'Stay' }; @{ Origin = 'Made'; Needed = 'Unknown'; Do = 'Stay' }
            foreach ($origin in 'Edited', 'Replaced', 'Found', 'Unknown', 'Unreachable') { foreach ($needed in 'No', 'Yes', 'Unknown') { @{ Origin = $origin; Needed = $needed; Do = 'Stay' } } }
            foreach ($needed in 'No', 'Yes', 'Unknown') { @{ Origin = 'Gone'; Needed = $needed; Do = 'Gone' } }
        ) { Get-DFUndoAnswer -Origin $Origin -Needed $Needed | Should -Be $Do }
        It 'an answer it doesn''t know is never a yes' { Get-DFUndoAnswer -Origin 'Perhaps' -Needed 'No' | Should -Be 'Stay'; Get-DFUndoAnswer -Origin 'Made' -Needed '' | Should -Be 'Stay' }
    }

    Context 'whose a change is' {
        It 'every kind of note and every step of a setup has a mark' {
            $root = Join-Path $PSScriptRoot '..'
            $types = @(foreach ($folder in 'Setup', 'Shared', 'Private') { Get-ChildItem (Join-Path $root $folder) -Filter *.ps1 | ForEach-Object { [regex]::Matches((Get-Content $_ -Raw), "\[ordered\]@\{ type = '(\w+)'") | ForEach-Object { $_.Groups[1].Value } } }) + 'seed', 'gitInclude'
            $types.Count | Should -BeGreaterThan 7
            $marks = Get-DFChangeMark
            $types | Sort-Object -Unique | Where-Object { -not $marks.Contains($_) } | Should -BeNullOrEmpty
            $steps = (Get-Command New-DFSetupStep).Parameters['Action'].Attributes.ValidValues
            $steps | Where-Object { $_ -notin @($marks.Values | ForEach-Object { $_.Steps }) } | Should -BeNullOrEmpty
            $marks.Values | ForEach-Object { $_.Belongs } | Sort-Object -Unique | Should -Be 'Both', 'Installation', 'Tool'
        }
        It 'a file beside the program and the path of a program belong to the installation, the rest to the tool' {
            $beside = New-TestFile "$script:Bin/themes/a.theme"; $null = New-TestFile "$script:Bin/runa.exe"; $null = New-TestFile "$script:Source/a.theme"
            $null = New-TestTool runa @{ setup = @{ deploy = @{ '${EXECUTABLE_DIR}/themes/a.theme' = 'a.theme' } } }
            Set-TestGit 'gpg.program' 'C:/x/gpg.exe'; Set-TestGit 'x.y' 'z'
            Set-TestNote runa (New-TestNote deployed $beside), (New-TestNote deployed $script:File), ([ordered]@{ type = 'gitConfig'; name = 'gpg.program'; value = 'C:/x/gpg.exe' }), ([ordered]@{ type = 'gitConfig'; name = 'x.y'; value = 'z' })
            @(Get-Change runa | ForEach-Object { "$($_.Key) $($_.Belongs)" }) | Should -Be 'gpg.program Installation', 'x.y Tool', "$beside Installation", "$script:File Tool"
        }
    }

    Context 'one of DotForge''s files' {
        BeforeEach { $null = New-TestTool runa }
        It '<Who> -> <Answer>' -ForEach @(@{ Who = 'Made'; Answer = 'Undo' }, @{ Who = 'Found'; Answer = 'Stay Found' }, @{ Who = 'Unknown'; Answer = 'Stay Unknown' }) {
            Set-TestNote runa (New-TestNote deployed $script:File $Who)
            Get-Answer runa | Should -Be "deployed $Answer"
        }
        It 'edited, and gone' {
            Set-TestNote runa (New-TestNote deployed $script:File)
            Edit-TestFile $script:File; Get-Answer runa | Should -Be 'deployed Stay Edited'
            (Get-Change runa).Reason | Should -Be 'you changed it'
            [IO.File]::Delete($script:File); Get-Answer runa | Should -Be 'deployed Gone'
        }
        It 'stays while a line in your git settings uses it: <Title>' -ForEach @(@{ Title = 'include'; Name = 'include.path' }, @{ Title = 'includeIf'; Name = 'includeIf.gitdir:~/work/.path' }) {
            Set-TestNote runa (New-TestNote deployed $script:File); Set-TestGit $Name $script:File
            Get-Answer runa | Should -Be 'deployed Stay GitLine'
        }
        It 'stays when git can''t read its settings' {
            Set-TestNote runa (New-TestNote deployed $script:File); [IO.File]::WriteAllText($script:Settings, '[broken')
            Get-Answer runa | Should -Be 'deployed Stay GitUnread'
        }
    }

    Context 'a line in git' {
        BeforeEach { $null = New-TestTool runa; Set-TestGit 'include.path' $script:File }
        It '<Who> line, and the file that it uses -> <Answer>' -ForEach @(
            @{ Who = 'Made'; Answer = 'gitInclude Undo', 'deployed Undo' }; @{ Who = 'Found'; Answer = 'gitInclude Stay Found', 'deployed Stay GitLine' }; @{ Who = 'Unknown'; Answer = 'gitInclude Stay Unknown', 'deployed Stay GitLine' }
        ) {
            Set-TestNote runa (New-TestNote deployed $script:File), (New-TestNote gitInclude $script:File $Who)
            Get-Answer runa | Should -Be $Answer
        }
        It 'written in another way is the same line; twice, and one may be yours' {
            Set-TestNote runa (New-TestNote gitInclude $script:File)
            [IO.File]::WriteAllText($script:Settings, "[include]`n  path = $($script:File.Replace('\', '/'))`n")
            Get-Answer runa | Should -Be 'gitInclude Undo'
            Set-TestGit 'include.path' $script:File -Add
            Get-Answer runa | Should -Be 'gitInclude Stay Twice'
        }
        It 'gone, and git that isn''t there or can''t say' {
            Set-TestNote runa (New-TestNote gitInclude $script:File)
            [IO.File]::WriteAllText($script:Settings, ''); Get-Answer runa | Should -Be 'gitInclude Gone'
            [IO.File]::WriteAllText($script:Settings, '[broken'); Get-Answer runa | Should -Be 'gitInclude Stay Unreachable'
            $Env:Path = $script:Bin; Get-Answer runa | Should -Be 'gitInclude Stay Unreachable'
        }
    }

    Context 'a git setting' {
        BeforeEach { $null = New-TestTool runa; Set-TestNote runa ([ordered]@{ type = 'gitConfig'; name = 'a.b'; value = 'ours' }) }
        It 'as DotForge wrote it, changed, gone, or in another file of yours' {
            Set-TestGit 'a.b' 'ours'; Get-Answer runa | Should -Be 'gitConfig Undo'
            Set-TestGit 'a.b' 'mine'; Get-Answer runa | Should -Be 'gitConfig Stay Edited'
            [IO.File]::WriteAllText($script:Settings, ''); Get-Answer runa | Should -Be 'gitConfig Gone'
            $other = New-TestFile "$script:Root/other" "[a]`n  b = ours`n"
            [IO.File]::WriteAllText($script:Settings, "[include]`n  path = $($other.Replace('\', '/'))`n"); Get-Answer runa | Should -Be 'gitConfig Stay Replaced'
        }
    }

    Context 'git settings for signing' {
        BeforeEach {
            $null = New-TestTool runa @{ roles = @{ 'commit-signing' = @{ optIn = $true; gitConfig = [ordered]@{ 'gpg.format' = 'ssh'; 'user.signingkey' = '${KEY}' } } } }
            Set-TestGit 'gpg.format' 'ssh'; Set-TestGit 'user.signingkey' 'K2'
            $file = ConvertTo-DFPath $script:Settings
            Set-TestNote runa ([ordered]@{ type = 'gitConfig'; name = 'gpg.format'; value = 'ssh'; role = 'commit-signing'; file = $file }), ([ordered]@{ type = 'gitConfig'; name = 'user.signingkey'; value = 'K2'; role = 'commit-signing'; file = $file; was = 'K1' }) @{ gitRoles = @{ 'commit-signing' = @{ key = 'K2' } } }
        }
        It 'get back the value they had' {
            Get-Answer runa | Should -Be 'gitConfig Undo', 'gitConfig Undo'
            @(Get-Change runa | ForEach-Object { "$($_.Key)=$($_.After)" }) | Should -Be 'gpg.format=', 'user.signingkey=K1'
        }
        It 'all stay when one of them is yours now: it needs the others' {
            Set-TestGit 'user.signingkey' 'K3'
            Get-Answer runa | Should -Be 'gitConfig Stay Signing', 'gitConfig Stay Edited'
        }
        It 'one that you deleted doesn''t keep the others' {
            & $script:Git config --global --unset user.signingkey
            Get-Answer runa | Should -Be 'gitConfig Undo', 'gitConfig Gone'
        }
        It 'without git, or when it can''t read them, they stay' {
            [IO.File]::WriteAllText($script:Settings, '[broken'); Get-Answer runa | Should -Be 'gitConfig Stay Unreachable', 'gitConfig Stay Unreachable'
            $Env:Path = $script:Bin; Get-Answer runa | Should -Be 'gitConfig Stay Unreachable', 'gitConfig Stay Unreachable'
        }
        It 'notes for a role that the tool no longer has stay' { $null = New-TestTool runa; Get-Answer runa | Should -Be 'gitConfig Stay Unknown', 'gitConfig Stay Unknown' }
    }

    Context 'a setting of yours that uses what DotForge set up (R17)' {
        It 'a config file that names the file' {
            $null = New-TestFile "$script:Bin/runa.exe"; $null = New-TestTool runa @{ setup = @{ usedBy = @(@{ file = '${EXECUTABLE_DIR}/runa.conf'; match = '{name}' }) } }
            $other = New-TestFile "$Env:XDG_CONFIG_HOME/runa/second.conf"
            Set-TestNote runa (New-TestNote deployed $script:File), (New-TestNote deployed $other)
            Get-Answer runa | Should -Be 'deployed Undo', 'deployed Undo'
            $conf = New-TestFile "$script:Bin/runa.conf" 'color = "THEME"'
            Get-Answer runa | Should -Be 'deployed Stay Used', 'deployed Undo'
            (Get-Change runa)[0].Reason | Should -Be "$(Format-DFHomePath $conf) uses it"
            $lock = [IO.File]::Open($conf, 'Open', 'ReadWrite', 'None')
            try { Get-Answer runa | Should -Be 'deployed Stay Unread', 'deployed Stay Unread' } finally { $lock.Dispose() }
        }
        It 'the folder of a program that isn''t found: nobody can tell' {
            $null = New-TestTool runa @{ setup = @{ usedBy = @(@{ file = '${EXECUTABLE_DIR}/runa.conf' }) } }
            Set-TestNote runa (New-TestNote deployed $script:File)
            Get-Answer runa | Should -Be 'deployed Stay Unread'
        }
        It 'a git setting: any value, or one of some' {
            $null = New-TestTool runa @{ setup = @{ usedBy = @(@{ git = 'user.signingkey' }, @{ git = 'commit.gpgsign'; match = @('true', 'yes') }) } }
            Set-TestGit 'gpg.program' 'C:/x.exe'; Set-TestNote runa ([ordered]@{ type = 'gitConfig'; name = 'gpg.program'; value = 'C:/x.exe' })
            Set-TestGit 'commit.gpgsign' 'false'; Get-Answer runa | Should -Be 'gitConfig Undo'
            Set-TestGit 'commit.gpgsign' 'true'; Get-Answer runa | Should -Be 'gitConfig Stay Used'
            Set-TestGit 'commit.gpgsign' 'false'; Set-TestGit 'user.signingkey' 'K'; Get-Answer runa | Should -Be 'gitConfig Stay Used'
            (Get-Change runa)[0].Reason | Should -Be 'your git setting user.signingkey uses it'
        }
        It 'a git setting that the same release puts back counts as it will be' {
            $null = New-TestTool runa @{ setup = @{ usedBy = @(@{ git = 'user.signingkey' }) }; roles = @{ 'commit-signing' = @{ optIn = $true; gitConfig = @{ 'user.signingkey' = '${KEY}' } } } }
            Set-TestGit 'gpg.program' 'C:/x.exe'; Set-TestGit 'user.signingkey' 'K2'
            $key = [ordered]@{ type = 'gitConfig'; name = 'user.signingkey'; value = 'K2'; role = 'commit-signing'; file = (ConvertTo-DFPath $script:Settings) }
            $program = [ordered]@{ type = 'gitConfig'; name = 'gpg.program'; value = 'C:/x.exe' }
            Set-TestNote runa $program, $key @{ gitRoles = @{ 'commit-signing' = @{ key = 'K2' } } }
            Get-Answer runa | Should -Be 'gitConfig Undo', 'gitConfig Undo'
            $key['was'] = 'K1'; Set-TestNote runa $program, $key @{ gitRoles = @{ 'commit-signing' = @{ key = 'K2' } } }
            Get-Answer runa | Should -Be 'gitConfig Undo', 'gitConfig Stay Used'
        }
        It 'DotForge''s own records: btop''s theme, delta''s theme, and the program that signs' {
            $db = Import-DFToolDb
            @($db.btop.setup.usedBy)[0].file | Should -Be '${EXECUTABLE_DIR}/btop.conf'
            @($db.delta.setup.usedBy)[0].git | Should -Be 'delta.features'
            @($db.gnupg.setup.usedBy).git | Should -Contain 'user.signingkey'
        }
        It 'the record is checked: <Title>' -ForEach @(
            @{ Title = 'file'; Use = @{ file = '${EXECUTABLE_DIR}/a' }; Good = $true }; @{ Title = 'git'; Use = @{ git = 'a.b'; match = @('x') }; Good = $true }
            @{ Title = 'both'; Use = @{ git = 'a.b'; file = '${EXECUTABLE_DIR}/a' } }; @{ Title = 'neither'; Use = @{ match = 'x' } }; @{ Title = 'a plain path'; Use = @{ file = 'C:/x' } }; @{ Title = 'no setting'; Use = @{ git = 'x' } }; @{ Title = 'a number'; Use = @{ git = 'a.b'; match = 3 } }
        ) {
            $errors = @((Test-DFToolSchema -Tool (@{ name = 'x'; executable = 'x'; setup = @{ usedBy = @($Use) } } | ConvertTo-Json -Depth 6 | ConvertFrom-Json)).Errors) -match 'usedBy'
            [bool]$errors | Should -Be (-not $_['Good'])
        }
    }

    Context 'a link' {
        BeforeEach {
            $script:Data = New-TestFile "$script:Root/old/data.db"
            $null = New-TestTool runa @{ xdg = @{ method = 'env'; vars = @{ RUN_A = '${XDG_DATA_HOME}/run' } } }
        }
        It 'to a folder stays, whoever made it: <Who>' -ForEach @(@{ Who = 'Made'; Why = 'Folder' }, @{ Who = 'Unknown'; Why = 'Folder' }, @{ Who = 'Found'; Why = 'Found' }) {
            $link = New-TestLink "$Env:XDG_DATA_HOME/run" "$script:Root/old"
            Set-TestNote runa (New-TestNote link $link $Who @{ key = 'RUN_A'; target = (ConvertTo-DFPath "$script:Root/old") })
            Get-Answer runa | Should -Be "link Stay $Why"
        }
        It 'to a file goes when DotForge made it, and never when something else is in its place' {
            if (-not $script:CanLinkFiles) { Set-ItResult -Skipped -Because 'this PC can''t make links to files' ; return }
            $link = New-TestLink "$Env:XDG_DATA_HOME/run" $script:Data -File
            $note = @{ key = 'RUN_A'; target = $script:Data }
            Set-TestNote runa (New-TestNote link $link Made $note); Get-Answer runa | Should -Be 'link Undo'
            Set-TestNote runa (New-TestNote link $link Unknown $note); Get-Answer runa | Should -Be 'link Stay Unknown'
            Set-TestNote runa (New-TestNote link $link Made $note); [IO.File]::Delete($link); $null = New-TestFile $link
            Get-Answer runa | Should -Be 'link Stay Replaced'
        }
        It 'to a file stays inside a folder that the program goes on using' {
            if (-not $script:CanLinkFiles) { Set-ItResult -Skipped -Because 'this PC can''t make links to files' ; return }
            $link = New-TestLink "$Env:XDG_DATA_HOME/run/state.json" $script:Data -File
            Set-TestNote runa (New-TestNote link $link Made @{ key = '${XDG_DATA_HOME}/run/state.json'; target = $script:Data }) @{ locations = @{ RUN_A = @{ path = (ConvertTo-DFPath "$Env:XDG_DATA_HOME/run"); how = 'xdg' } } }
            Get-Answer runa | Should -Be 'link Stay Inside'
        }
        It 'to a file stays when the program looks nowhere else while the XDG variable is set, and says so' {
            if (-not $script:CanLinkFiles) { Set-ItResult -Skipped -Because 'this PC can''t make links to files' ; return }
            $key = '${XDG_CONFIG_HOME}/runa/cfg'; $link = New-TestLink "$Env:XDG_CONFIG_HOME/runa/cfg" $script:Data -File; $note = New-TestNote link $link Made @{ key = $key; target = $script:Data }
            $null = New-TestTool runa @{ xdg = @{ method = 'default'; without = @{ $key = @{ looks = @($key) } } } }
            Set-TestNote runa $note; Get-Answer runa | Should -Be 'link Stay Only'; (Get-Change runa).Reason | Should -Be 'runa may look for its settings only there'
            $null = New-TestTool runa @{ xdg = @{ method = 'default'; without = @{ $key = @{ looks = @($key, '${HOME}/.runa') } } } }; Get-Answer runa | Should -Be 'link Undo'
        }
        It '<Name> is such a program' -ForEach @(@{ Name = 'lazygit'; Key = 'LG_CONFIG_FILE' }, @{ Name = 'herdr'; Key = '${XDG_CONFIG_HOME}/herdr/config.toml' }) {
            Test-DFLooksOnlyInXdg -Tool (Import-DFToolDb -Name $Name)[$Name] -Key $Key | Should -BeTrue
        }
    }

    Context 'a setting for desktop apps' {
        BeforeEach { $null = New-TestTool runa; $script:Place = ConvertTo-DFPath "$script:Root/place" }
        It 'stays while its place is there, and goes when that is certainly gone: <Kind>' -ForEach @(@{ Kind = 'desktopVariable' }, @{ Kind = 'desktopPath' }) {
            if ($Kind -eq 'desktopVariable') { Set-DFDesktopEnvValue -Name RUN_DESK -Value $script:Place; $note = [ordered]@{ type = $Kind; name = 'RUN_DESK'; value = $script:Place } }
            else { Set-DFUserPathValue -Value "C:\mine;$script:Place"; $note = [ordered]@{ type = $Kind; entry = $script:Place } }
            Set-TestNote runa $note
            try {
                Get-Answer runa | Should -Be "$Kind Undo"
                $null = New-Item -ItemType Directory $script:Place; Get-Answer runa | Should -Be "$Kind Stay Leads"
                Mock Get-DFPlaceState { 'Unreachable' }; Get-Answer runa | Should -Be "$Kind Stay NotReached"
            } finally { Remove-DFDesktopEnvValue -Name RUN_DESK; Remove-DFDesktopEnvValue -Name Path }
            Get-Answer runa | Should -Be "$Kind Gone"
        }
        It 'one you changed stays, and one that isn''t a place stays' {
            try {
                Set-TestNote runa ([ordered]@{ type = 'desktopVariable'; name = 'RUN_DESK'; value = $script:Place }), ([ordered]@{ type = 'desktopVariable'; name = 'RUN_FLAG'; value = '--fast' })
                Set-DFDesktopEnvValue -Name RUN_DESK -Value 'C:\mine'; Set-DFDesktopEnvValue -Name RUN_FLAG -Value '--fast'
                Get-Answer runa | Should -Be 'desktopVariable Stay Edited', 'desktopVariable Stay NoPlace'
            } finally { Remove-DFDesktopEnvValue -Name RUN_DESK; Remove-DFDesktopEnvValue -Name RUN_FLAG }
        }
    }

    Context 'commands that were turned on or off' {
        BeforeEach {
            $null = New-TestTool runa @{ commandSwitch = @{ status = @('status'); on = @('enable'); off = @('disable') } }
            $script:Db.runa.source = 'builtin'; $null = New-TestFile "$script:Bin/runa.exe"
            Set-TestNote runa @() @{ commands = [ordered]@{ cat = 'on'; ls = 'off'; rm = 'on' } }
            $script:State = @{ cat = $false; ls = $true; rm = $true }
            Mock Get-DFCommandSwitchState { $script:State }
        }
        It 'are as they were before: only those that differ' {
            Get-Answer runa | Should -Be 'commands Undo'
            $change = Get-Change runa
            "$($change.On) | $($change.Off) | $($change.Belongs)" | Should -Be 'cat | ls | Installation'
        }
        It 'you put them back yourself; the program is gone; it can''t say; the record isn''t DotForge''s' {
            $script:State = @{ cat = $true; ls = $false; rm = $true }; Get-Answer runa | Should -Be 'commands Gone'
            Mock Get-DFCommandSwitchState { }; Get-Answer runa | Should -Be 'commands Stay Unreachable'
            $script:Db.runa.source = 'user'; Get-Answer runa | Should -Be 'commands Stay NotOurs'
            [IO.File]::Delete("$script:Bin/runa.exe"); Get-Answer runa | Should -Be 'commands Gone'
        }
    }

    Context 'another tool that stays managed needs it (R14)' {
        BeforeEach { $null = New-TestTool runa; $null = New-TestTool second }
        It 'it is in that tool''s notes: that tool takes it, and who made it is unchanged: <Who>' -ForEach @(@{ Who = 'Made' }, @{ Who = 'Found' }, @{ Who = 'Unknown' }) {
            Set-TestNote runa (New-TestNote deployed $script:File $Who); Set-TestNote second (New-TestNote deployed $script:File $Who)
            $change = Get-Change runa second
            "$($change.Do) $($change.To) $($change.Origin)" | Should -Be "Stay second $Who"
            if ($Who -eq 'Made') { $change.Reason | Should -Be 'second uses it too' }
            (Get-Change runa).To | Should -BeNullOrEmpty
        }
        It 'its record asks for it: a file, a git setting, a variable and a folder on Path' {
            $null = New-TestFile "$script:Source/theme.conf"; $place = ConvertTo-DFPath "$script:Root/nowhere"
            $null = New-TestTool second @{ desktop = @('RUN_DESK'); desktopPath = @(@{ path = '${XDG_DATA_HOME}/second/bin'; commands = @('x') }); xdg = @{ method = 'env'; vars = @{ RUN_DESK = '${XDG_DATA_HOME}/second' } }
                setup = @{ deploy = @{ '${XDG_CONFIG_HOME}/runa/theme.conf' = 'theme.conf' }; gitConfig = @{ 'a.b' = 'ours' } } }
            Set-TestNote second; Set-TestGit 'a.b' 'ours'
            $folder = ConvertTo-DFPath "$Env:XDG_DATA_HOME/second/bin"
            try {
                Set-DFDesktopEnvValue -Name RUN_DESK -Value $place; Set-DFUserPathValue -Value $folder
                Set-TestNote runa (New-TestNote deployed $script:File), ([ordered]@{ type = 'gitConfig'; name = 'a.b'; value = 'ours' }), ([ordered]@{ type = 'desktopVariable'; name = 'RUN_DESK'; value = $place }), ([ordered]@{ type = 'desktopPath'; entry = $folder })
                Get-Answer runa | ForEach-Object { ($_ -split ' ')[1] } | Should -Be 'Undo', 'Undo', 'Undo', 'Undo'
                @(Get-Change runa second | ForEach-Object { "$($_.Do) $($_.To)" }) | Should -Be 'Stay second', 'Stay second', 'Stay second', 'Stay second'
            } finally { Remove-DFDesktopEnvValue -Name RUN_DESK; Remove-DFDesktopEnvValue -Name Path }
        }
        It 'its git line uses the file' {
            Set-TestGit 'include.path' $script:File
            Set-TestNote runa (New-TestNote deployed $script:File); Set-TestNote second (New-TestNote gitInclude $script:File)
            "$((Get-Change runa second).Do) $((Get-Change runa second).To)" | Should -Be 'Stay second'
        }
        It 'no two of DotForge''s records have something in common today' {
            $db = Import-DFToolDb
            $need = Get-DFStayingNeed -Name @($db.Keys) -ToolDb $db -ToolsPath (Join-Path $PSScriptRoot '../Tools')
            $need.Count | Should -BeGreaterThan 50
            @($need.GetEnumerator() | Where-Object { @($_.Value).Count -gt 1 } | ForEach-Object { "$($_.Key): $($_.Value -join ', ')" }) | Should -BeNullOrEmpty
        }
    }

    Context 'what always stays' {
        It 'a default config file, by who wrote it: <Who>' -ForEach @(@{ Who = 'Made'; Why = 'Config' }, @{ Who = 'Unknown'; Why = 'Config' }, @{ Who = 'Found'; Why = 'Found' }) {
            $null = New-TestTool runa; Set-TestNote runa (New-TestNote seed $script:File $Who)
            Get-Answer runa | Should -Be "seed Stay $Why"
            (Get-Change runa).Say | Should -Be ($Who -ne 'Found')
        }
        It 'what its setup script did, but not twice what the notes have' {
            $null = New-TestTool runa @{ setup = @{ changes = @('tells runa something'); installChanges = @('turns things off') } }
            Set-TestNote runa @([ordered]@{ type = 'setupAction'; action = @{ type = 'x' } }) @{ setupAt = '2027-01-01' }
            @(Get-Change runa | ForEach-Object { "$($_.Do) $($_.What)" }) | Should -Be 'Stay tells runa something'
            Set-TestNote runa @() @{ setupAt = '2027-01-01'; source = 'scoop' }
            @(Get-Change runa | ForEach-Object { $_.What }) | Should -Be 'tells runa something', 'turns things off'
            Set-TestGit 'include.path' $script:File; Set-TestNote runa (New-TestNote gitInclude $script:File) @{ setupAt = '2027-01-01' }
            Get-Answer runa | Should -Be 'gitInclude Undo'
            Set-TestNote runa; Get-Answer runa | Should -BeNullOrEmpty
        }
        It 'a change of a kind that only a later DotForge knows' { $null = New-TestTool runa; Set-TestNote runa ([ordered]@{ type = 'hologram'; path = 'x' }); Get-Answer runa | Should -Be 'hologram Stay Later' }
        It 'only one of DotForge''s tools notes a git line, and that is all its script changes' {
            $tools = Join-Path $PSScriptRoot '../Tools'
            $with = @(Get-ChildItem $tools -Filter *.setup.ps1 | Where-Object { (Get-Content $_ -Raw) -match 'gitConfigInclude' } | ForEach-Object { $_.Name -replace '\.setup\.ps1$' })
            $with | Should -Be 'delta'; @((Import-DFToolDb).delta.setup.changes).Count | Should -Be 1
        }
        It 'copies that were renamed when you adopted it' {
            $null = New-TestTool runa @{ xdg = @{ method = 'env'; vars = @{ RUN_A = '${XDG_DATA_HOME}/run' }; native = @{ RUN_A = @("$($script:Root.Replace('\', '/'))/old") } } }
            Set-TestNote runa; Get-Answer runa | Should -BeNullOrEmpty
            $copies = (New-TestFile "$Env:XDG_DATA_HOME/run.dotforge-moved"), (New-TestFile "$script:Root/old.dotforge-moved"), (New-TestFile "$script:Root/old.dotforge-moved-2")
            @(Get-Change runa | ForEach-Object { $_.Key }) | Sort-Object | Should -Be ($copies | Sort-Object)
            Get-Answer runa | Sort-Object -Unique | Should -Be 'moved Stay Moved'
        }
        It 'a Windows service, named only when DotForge started it' {
            $null = New-TestTool runa @{ setup = @{ service = @{ name = 'runasvc'; text = 'starts it' } } }
            Mock Get-Service { }; Set-TestNote runa @() @{ source = 'winget' }; Get-Answer runa | Should -BeNullOrEmpty
            Mock Get-Service { [pscustomobject]@{ Name = 'runasvc' } }; Get-Answer runa | Should -Be 'service Stay Service'
            (Get-Change runa).Say | Should -BeTrue
            Set-TestNote runa; (Get-Change runa).Say | Should -BeFalse
        }
    }

    Context 'how to remove it yourself' {
        It 'the command does just that: <Title>' -ForEach @(@{ Title = 'a file' }, @{ Title = 'a link to a folder' }, @{ Title = 'a git line' }, @{ Title = 'a git setting' }) {
            $null = New-TestTool runa; $odd = New-TestFile "$Env:XDG_CONFIG_HOME/o'b `$x/theme.conf"; $target = Split-Path (New-TestFile "$script:Root/old/data.db")
            Set-TestGit 'include.path' 'C:/mine'; Set-TestGit 'include.path' $odd -Add; Set-TestGit 'a.b' 'changed'
            $link = New-TestLink "$Env:XDG_DATA_HOME/it's" $target
            $note, $check = switch ($Title) {
                'a file' { (New-TestNote deployed $odd Unknown), { $odd | Should -Not -Exist } }
                'a link to a folder' { (New-TestNote link $link Unknown @{ key = 'RUN_A'; target = (ConvertTo-DFPath $target) }), { $link | Should -Not -Exist; "$target/data.db" | Should -Exist } }
                'a git line' { (New-TestNote gitInclude $odd Unknown), { Get-TestGit include.path | Should -Be 'C:/mine' } }
                'a git setting' { [ordered]@{ type = 'gitConfig'; name = 'a.b'; value = 'ours' }, { Get-TestGit a.b | Should -BeNullOrEmpty } }
            }
            if ($Title -eq 'a file') { [IO.File]::WriteAllText($script:Settings, '') }
            Set-TestNote runa $note
            $change = Get-Change runa
            $change.Do | Should -Be 'Stay'
            $errors = $null; $null = [System.Management.Automation.Language.Parser]::ParseInput($change.Command, [ref]$null, [ref]$errors); $errors | Should -BeNullOrEmpty
            & ([scriptblock]::Create($change.Command))
            & $check
        }
        It 'a variable: gone, and not empty' {
            $null = New-TestTool runa; $place = ConvertTo-DFPath $script:Root
            try { Set-DFDesktopEnvValue -Name RUN_DESK -Value $place; Set-TestNote runa ([ordered]@{ type = 'desktopVariable'; name = 'RUN_DESK'; value = $place }); $command = (Get-Change runa).Command } finally { Remove-DFDesktopEnvValue -Name RUN_DESK }
            $command | Should -Match "'User'\)$"
            $Env:RUN_DESK = 'x'; & ([scriptblock]::Create($command.Replace("'User'", "'Process'")))
            Test-Path Env:RUN_DESK | Should -BeFalse
        }
    }

    It 'planning changes nothing' {
        $null = New-TestTool runa; Set-TestGit 'include.path' $script:File
        Set-TestNote runa (New-TestNote deployed $script:File), (New-TestNote gitInclude $script:File), (New-TestNote seed $script:File)
        $look = { (Get-ChildItem $script:Root -Recurse -Force | ForEach-Object { "$($_.FullName)|$($_.LastWriteTimeUtc.Ticks)|$($_.CreationTimeUtc.Ticks)" }) -join "`n" }
        $before = & $look; $null = Get-Change runa; & $look | Should -Be $before
    }
}

Describe 'Whether a place is there' -Skip:(-not $IsWindows) {
    BeforeEach { $script:Root = ConvertTo-DFPath (Join-Path $TestDrive ([guid]::NewGuid())); $null = New-Item -ItemType Directory $script:Root }
    It 'yes: a file, a folder, and a link, also one that leads nowhere' {
        $file = New-TestFile "$script:Root/a"; $null = New-Item -ItemType Directory "$script:Root/none", "$script:Root/real"; $link = New-TestLink "$script:Root/l" "$script:Root/real"; $dead = New-TestLink "$script:Root/d" "$script:Root/none"; [IO.Directory]::Delete("$script:Root/none")
        $script:Root, $file, $link, $dead | ForEach-Object { Get-DFPlaceState -Path $_ } | Sort-Object -Unique | Should -Be 'There'
    }
    It 'no: the folder above it is there, and can be read' { Get-DFPlaceState -Path "$script:Root\x" | Should -Be 'Gone'; Get-DFPlaceState -Path "$script:Root\x\y\z" | Should -Be 'Gone' }
    It 'through a link: what counts is where that leads' {
        $null = New-Item -ItemType Directory "$script:Root/real"; $link = New-TestLink "$script:Root/l" "$script:Root/real"; $null = New-Item -ItemType Directory "$script:Root/none"; $dead = New-TestLink "$script:Root/d" "$script:Root/none"; [IO.Directory]::Delete("$script:Root/none")
        Get-DFPlaceState -Path "$link\x" | Should -Be 'Gone'
        Get-DFPlaceState -Path "$dead\x" | Should -Be 'Gone'
        $free = @([char[]](90..68) | Where-Object { -not (Test-Path "${_}:\") })[0]
        if ($script:CanLinkFiles) { $null = [IO.Directory]::CreateSymbolicLink("$script:Root\away", "${free}:\x"); Get-DFPlaceState -Path "$script:Root\away\x" | Should -Be 'Unreachable' }
    }
    It 'can''t be reached: no such drive, not a full path, and a folder without access' {
        $free = @([char[]](90..68) | Where-Object { -not (Test-Path "${_}:\") })[0]
        Get-DFPlaceState -Path "${free}:\a\b" | Should -Be 'Unreachable'
        Get-DFPlaceState -Path 'a\b' | Should -Be 'Unreachable'
        $closed = Join-Path $script:Root 'closed'; $null = New-TestFile "$closed/in/f"
        $me = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
        $null = & icacls.exe $closed /deny "*${me}:(OI)(CI)(RX)"
        try {
            Get-DFPlaceState -Path "$closed\in\f" | Should -Be 'Unreachable'
            Get-DFPlaceState -Path "$closed\x" | Should -Be 'Unreachable'
            Get-DFPlaceState -Path "$closed\in\x\y" | Should -Be 'Unreachable'
        } finally { $null = & icacls.exe $closed /remove:d "*$me" }
        Get-DFPlaceState -Path "$closed\x" | Should -Be 'Gone'
    }
    It 'a network folder that doesn''t answer is asked once, for a few seconds' {
        $clock = [Diagnostics.Stopwatch]::StartNew()
        Get-DFPlaceState -Path '\\192.0.2.1\share\x' | Should -Be 'Unreachable'
        $clock.Elapsed.TotalSeconds | Should -BeLessThan 6
        $clock.Restart(); Get-DFPlaceState -Path '\\192.0.2.1\share\y' | Should -Be 'Unreachable'
        $clock.Elapsed.TotalSeconds | Should -BeLessThan 1
    }
}
