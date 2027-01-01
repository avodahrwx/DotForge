#Requires -Version 7.2
# For the tests that release tools for real: a tool with a change of every kind, and ways to stop a release halfway. Runs the real git, with a settings file of its own.
# Dot-source it in BeforeAll after the module's files and InitializeSupport.ps1. Start-TestRelease goes in BeforeEach, Stop-TestRelease in AfterEach.

# Under other names, so that a stand-in can go on with the real thing.
${function:Invoke-RealChange} = ${function:Invoke-DFReleaseChange}
${function:Invoke-RealUndo} = ${function:Invoke-DFSetupUndo}
${function:Undo-RealStep} = ${function:Undo-DFReleaseStep}
$script:Git = (Get-Command git -CommandType Application | Select-Object -First 1).Source
$probe = Join-Path $TestDrive 'probe'; [IO.File]::WriteAllText($probe, 'x')
$script:CanLinkFiles = try { $null = New-Item -ItemType SymbolicLink -Path "$probe.link" -Target $probe -ErrorAction Stop; $true } catch { $false }

function Set-TestManaged([string[]]$Name, [hashtable]$Field = @{}) { foreach ($tool in $Name) { Set-TestEntry $tool (@{ state = 'ready'; requestedBy = 'config' } + $Field) } }
function Set-TestConfig([hashtable]$Config) { Set-DFTestConfig $Config; $script:DFSessionConfigured = $true }
# Runs a command, keeps what it said, and gives "tool Result" for each row.
function Invoke-Test([string[]]$Name, [hashtable]$With = @{ Confirm = $false }, [string]$Command = 'Reset-DFTool') {
    $all = @(& $Command -Name $Name @With -PassThru -ToolsPath $script:Tools *>&1)
    $script:Rows = @($all | Where-Object { $_ -is [pscustomobject] -and $_.PSObject.Properties['Result'] })
    $script:Said = @($all | Where-Object { $_ -notin $script:Rows } | ForEach-Object { "$_" }) -join "`n"
    $script:After = ($script:Said -split 'stays loaded\.')[-1]
    @($script:Rows | ForEach-Object { "$($_.Tool) $($_.Result)" })
}
function Set-TestPerson([string]$Answer, [scriptblock]$Meanwhile = {}) { $script:Answer = $Answer; $script:Meanwhile = $Meanwhile; $script:Asked = [System.Collections.Generic.List[string]]::new(); Mock Test-DFInteractiveHost { $true }; Mock Read-DFInstallChoice { $script:Asked.Add("$Prompt [$Default]"); & $script:Meanwhile; $script:Answer } }
function New-TestMade([string]$Path, [string]$Text = 'made') {
    $null = [IO.Directory]::CreateDirectory((Split-Path $Path)); [IO.File]::WriteAllText($Path, $Text); $file = ConvertTo-DFPath $Path
    [ordered]@{ type = 'deployed'; path = $file; hash = (Get-FileHash -LiteralPath $file).Hash; made = $true; stamp = Get-DFPieceStamp -Path $file }
}
function Get-TestPage { Get-ChildItem $script:Home_ -Filter 'dotforge-released-*' -ErrorAction Ignore }
# A tool with a change of every kind.
function Set-TestFull {
    $roles = @{ 'commit-signing' = @{ optIn = $true; gitConfig = [ordered]@{ 'gpg.format' = 'ssh'; 'user.signingkey' = '${KEY}' }; key = @{ is = 'a key' } } }
    Set-TestRecord full @{ roles = $roles; commandSwitch = @{ status = @('status'); on = @('enable'); off = @('disable') } }
    $null = New-TestProgram 'bin/full.exe'; $script:DFToolAvailability = @{}
    $theme = New-TestMade "$Env:XDG_CONFIG_HOME/full/theme.conf" '# theme'
    $line = $theme['path'].Replace('\', '/')
    [IO.File]::WriteAllText($script:Settings, "# mine`n[user]`n`tname = Me`n`tsigningkey = K2`n[gpg]`n`tformat = ssh`n[core]`n`tpager = full`n[include]`n`tpath = C:/mine`n`tpath = $line`n")
    $file = ConvertTo-DFPath $script:Settings
    $state = New-TestProgram 'old/state.json' 'state'
    $link = ConvertTo-DFPath "$Env:XDG_DATA_HOME/full/state.json"; $null = [IO.Directory]::CreateDirectory((Split-Path $link))
    $null = New-Item -ItemType SymbolicLink -Path $link -Target $state -ErrorAction Stop
    $place = ConvertTo-DFPath "$script:Pc/went"
    Set-DFDesktopEnvValue -Name FULL_DESK -Value $place
    Set-DFUserPathValue -Value "$script:Pc\a;$place\bin;$script:Pc\b"
    $script:Switched = @{ cat = $false; ls = $true }
    Set-TestManaged full @{
        gitRoles = @{ 'commit-signing' = @{ key = 'K2' } }; commands = [ordered]@{ cat = 'on'; ls = 'off' }
        artifacts = @(
            [ordered]@{ type = 'gitConfig'; name = 'gpg.format'; value = 'ssh'; role = 'commit-signing'; file = $file }
            [ordered]@{ type = 'gitConfig'; name = 'user.signingkey'; value = 'K2'; role = 'commit-signing'; file = $file; was = 'K1' }
            [ordered]@{ type = 'gitConfig'; name = 'core.pager'; value = 'full' }
            [ordered]@{ type = 'gitInclude'; path = $theme['path']; made = $true }
            $theme
            [ordered]@{ type = 'link'; path = $link; target = $state; key = 'X'; made = $true; stamp = Get-DFPieceStamp -Path $link -Link }
            [ordered]@{ type = 'desktopVariable'; name = 'FULL_DESK'; value = $place }
            [ordered]@{ type = 'desktopPath'; entry = "$place\bin" }
        )
    }
    $script:Db = Import-DFToolDb -ToolsPath $script:Tools; $script:Db['full'].source = 'builtin'
    Mock Import-DFToolDb { $script:Db }
    Mock Get-DFCommandSwitchState { $script:Switched }
    Mock Set-DFCommandSwitch { foreach ($name in $On) { $script:Switched[$name] = $true }; foreach ($name in $Off) { $script:Switched[$name] = $false } }
}
# Everything a release can change, without the undo list's own files. A link made again has a new date.
function Get-TestState {
    $files = Get-ChildItem $script:Root -Recurse -Force | Where-Object { $_.FullName -notmatch '[\\/]state[\\/]' } | ForEach-Object {
        "$($_.FullName)|$($_.LinkTarget)|$(if (-not $_.PSIsContainer -and -not $_.LinkTarget) { "$($_.LastWriteTimeUtc.Ticks)|$((Get-FileHash -LiteralPath $_.FullName).Hash)" })"
    }
    $note = (Get-TestEntry full) | ConvertTo-Json -Depth 9 | ConvertFrom-Json -AsHashtable
    foreach ($artifact in $note['artifacts'] | Where-Object { $_['type'] -eq 'link' }) { $artifact.Remove('stamp') }
    @($files; (Get-DFDesktopEnvValue -Name FULL_DESK); (Get-DFUserPathValue); "cat $($script:Switched.cat) ls $($script:Switched.ls)"; (ConvertTo-Json $note -Depth 9)) -join "`n"
}
# As it was right after putting back: the command that did it may go on to set the tool up as your config says.
function Assert-TestBack([string]$Before) {
    $script:Back | Should -Be $Before
    $link = (Get-TestEntry full)['artifacts'] | Where-Object { $_['type'] -eq 'link' }
    Get-DFPieceOrigin -Artifact $link | Should -Be 'Made' -Because 'a link that is made again is DotForge''s as before'
    Test-Path (Get-DFSetupBackupFolder -Tool full) | Should -BeFalse
}
# Stops the run at its nth change, before or after making it. With -Cut nothing is put back, as when the window is closed.
function Stop-TestRun([int]$At, [switch]$After, [switch]$Cut) {
    $script:At = $At; $script:StopAfter = $After; $script:Cut = $Cut; $script:Count = 0
    Mock Invoke-DFReleaseChange {
        $script:Count++
        if ($script:Count -ne $script:At) { Invoke-RealChange -Tool $Tool -Change $Change; return }
        if ($script:StopAfter) { Invoke-RealChange -Tool $Tool -Change $Change }
        throw 'broken'
    }
    Mock Invoke-DFSetupUndo { if ($script:Cut) { $script:Cut = $false; return }; Invoke-RealUndo @PesterBoundParameters; if ($Tool -eq 'full') { $script:Back = Get-TestState } }
}

function Start-TestRelease {
    Start-TestPc
    $script:DFTestProfilePath = Join-Path $script:Root 'profile.ps1'
    $script:Home_ = Get-DFNativeRoot -Name HOME; $null = New-Item -ItemType Directory -Force $script:Home_; Get-TestPage | Remove-Item
    $script:Day = Get-Date -Format 'yyyy-MM-dd'
    $script:SavedGit = $Env:GIT_CONFIG_GLOBAL; $script:SavedSystem = $Env:GIT_CONFIG_NOSYSTEM
    $script:Settings = Join-Path $script:Root 'gitconfig'; [IO.File]::WriteAllText($script:Settings, '')
    $Env:GIT_CONFIG_GLOBAL = $script:Settings; $Env:GIT_CONFIG_NOSYSTEM = '1'; $Env:Path = @($Env:Path, (Split-Path $script:Git)) -join ';'
    Mock Get-DFGroupDb { $db = [System.Collections.Specialized.OrderedDictionary]::new([System.StringComparer]::OrdinalIgnoreCase); $db['set'] = [pscustomobject]@{ Description = ''; Tools = @('plain', 'other', 'gone') }; $db }
    Mock Get-DFSystemEnvValue { }; Mock Get-DFSystemPathValue { '' }; Mock Send-DFEnvironmentChange { }
    foreach ($name in 'XDG_CONFIG_HOME', 'XDG_DATA_HOME', 'XDG_STATE_HOME') { Set-DFDesktopEnvValue -Name $name -Value ([Environment]::GetEnvironmentVariable($name)) }
    Set-DFUserPathValue -Value "$script:Pc\bin"
}
function Stop-TestRelease {
    $script:DFSessionConfigured = $false; Get-TestPage | Remove-Item
    foreach ($name in 'XDG_CONFIG_HOME', 'XDG_DATA_HOME', 'XDG_STATE_HOME', 'FULL_DESK', 'Path') { Remove-DFDesktopEnvValue -Name $name }
    $Env:GIT_CONFIG_GLOBAL = $script:SavedGit; $Env:GIT_CONFIG_NOSYSTEM = $script:SavedSystem
    Stop-TestPc
}
