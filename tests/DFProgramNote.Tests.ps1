#Requires -Version 7.2
# What the machine record notes about a program DotForge installs or updates: the file that installation put there, or nothing.
Set-StrictMode -Version Latest
BeforeAll {
    . "$PSScriptRoot/TestSupport.ps1"
    foreach ($f in Get-DFTestModuleFile) { . $f }

    function Set-TestRecord([string]$Name, [hashtable]$Field = @{}) {
        $record = @{ name = $Name; executable = "$Name.exe"; packages = @{ scoop = $Name } }
        foreach ($key in $Field.Keys) { $record[$key] = $Field[$key] }
        $record | ConvertTo-Json -Depth 8 | Set-Content (Join-Path $script:Tools "$Name.json")
    }
    function New-TestProgram([string]$Path, [string]$Text = 'program') {
        $null = [IO.Directory]::CreateDirectory((Split-Path $Path)); [IO.File]::WriteAllText($Path, $Text); $Path
    }
    # As scoop does it: the program in a version folder, `current` leading there, and a launcher that names it.
    function New-TestShim([string]$App, [string]$File, [string]$Version = '1.0', [string]$Text = "$App $Version", [string]$More = '') {
        $null = New-TestProgram (Join-Path $script:Root "scoop/apps/$App/$Version/$File") $Text
        $current = Join-Path $script:Root "scoop/apps/$App/current"
        if (Test-Path -LiteralPath $current) { [IO.Directory]::Delete($current) }
        $null = New-Item -ItemType Junction -Path $current -Target (Join-Path $script:Root "scoop/apps/$App/$Version")
        $null = New-TestProgram (Join-Path $script:Shims $File) 'launcher'
        Set-Content -LiteralPath (Join-Path $script:Shims ([IO.Path]::ChangeExtension($File, '.shim'))) "path = `"$(Join-Path $current $File)`"$More"
    }
    function Get-TestNote([string]$Name) { (Get-DFMachineRecordState).Tools[$Name]?['program'] }
    function Get-TestPath([string]$Relative) { ConvertTo-DFPath (Join-Path $script:Root $Relative) }
    function Install-Test([hashtable]$With) { Install-DFTool @With -PassThru -Confirm:$false -ToolsPath $script:Tools -WarningVariable script:Warned 3>$null 6>$null }
}

Describe 'The program DotForge installed' {
    BeforeEach {
        Get-ChildItem $TestDrive -Recurse -Force -Attributes ReparsePoint -ErrorAction Ignore | ForEach-Object { $_.Delete() }
        Remove-Item (Join-Path $TestDrive '*') -Recurse -Force -ErrorAction Ignore
        Set-DFTestXdg; Reset-DFTestSession; Set-DFTestConfig $null
        $script:DFToolAvailability = @{}
        $script:Root = Join-Path $TestDrive 'pc'
        $script:Tools = Join-Path $TestDrive 'Tools'; $null = New-Item -ItemType Directory -Force $script:Tools
        $script:Shims = Join-Path $script:Root 'scoop/shims'; $script:Links = Join-Path $script:Root 'links'; $script:Crates = Join-Path $script:Root 'cargo/bin'; $script:Other = Join-Path $script:Root 'other'
        foreach ($folder in $script:Shims, $script:Links, $script:Crates, $script:Other) { $null = [IO.Directory]::CreateDirectory($folder) }
        $script:SavedPath = $Env:Path
        $Env:Path = $script:Other, $script:Shims, $script:Links, $script:Crates -join ';'
        foreach ($manager in 'scoop', 'winget', 'cargo', 'npm') { $null = New-TestProgram (Join-Path $script:Other "$manager.exe") }
        Set-TestRecord scoop @{ packages = @{}; installs = @{ from = 'scoop'; install = @('scoop', 'install', '{id}'); update = @('scoop', 'update', '{id}'); remove = @('scoop', 'uninstall', '{id}'); list = 'Get-FakeInstalled'; batch = $true } }
        Set-TestRecord winget @{ packages = @{}; installs = @{ from = 'winget'; install = @('winget', 'install', '{id}'); remove = @('winget', 'uninstall', '{id}'); list = 'Get-FakeInstalled' } }
        Set-TestRecord cargo @{ packages = @{}; installs = @{ from = 'crates'; install = @('cargo', 'install', '{id}'); remove = @('cargo', 'uninstall', '{id}'); list = 'Get-FakeInstalled' } }
        Set-TestRecord npm @{ packages = @{}; installs = @{ from = 'npm'; install = @('npm', 'install', '{id}'); launchers = $true } }
        Set-TestRecord tealdeer @{ executable = 'tldr.exe'; packages = @{ scoop = 'tealdeer'; crates = 'tealdeer'; npm = 'tealdeer' } }
        Set-TestRecord tlrc @{ executable = 'tldr.exe'; packages = @{ winget = 'tlrc'; scoop = 'tlrc' } }
        # What each package puts on the PC.
        $script:Does = @{
            'scoop install tealdeer' = { New-TestShim tealdeer tldr.exe }
            'scoop install tlrc'     = { New-TestShim tlrc tldr.exe }
            'winget install tlrc'    = { New-TestProgram (Join-Path $script:Links 'tldr.exe') 'tlrc' }
            'cargo install tealdeer' = { New-TestProgram (Join-Path $script:Crates 'tldr.exe') 'from cargo' }
            'npm install tealdeer'   = { New-TestProgram (Join-Path $script:Links 'tldr.exe') 'launcher' }
        }
        $script:ExitCode = 0
        # A manager lists what it installed, and nothing before that.
        $script:Has = [System.Collections.Generic.HashSet[string]]::new()
        function script:Get-FakeInstalled { param($Manager) foreach ($line in $script:Has) { $name, $id = $line -split ' '; if ($name -eq $Manager.name) { [pscustomobject]@{ Id = $id; Installed = '1.0'; Available = '2.0' } } } }
        Mock Import-DFManagerOps {}
        Mock Invoke-DFManagerCommand {
            $line = $Argv -join ' '
            foreach ($key in $script:Does.Keys) { if (-not $script:ExitCode -and $line -eq $key) { $null = & $script:Does[$key] } }
            if (-not $script:ExitCode -and $Argv[1] -eq 'install') { $null = $script:Has.Add("$($Argv[0]) $(($Argv[2] -split '/')[-1])") }
            if (-not $script:ExitCode -and $Argv[1] -eq 'uninstall') { $null = $script:Has.Remove("$($Argv[0]) $($Argv[2])") }
            [pscustomobject]@{ ExitCode = $script:ExitCode; Output = '' }
        }
        Mock Get-DFRegistryPath { '' }
        Mock Test-DFElevated { $false }
        Mock Write-DFConflictNotice {}
        Mock Test-DFInteractiveHost { $false }
    }
    AfterEach {
        $Env:Path = $script:SavedPath
        $script:DFToolAvailability = @{}
        Remove-Item function:Get-FakeInstalled -ErrorAction Ignore
        Set-DFTestConfig $null; Restore-DFTestXdg
    }

    It 'notes the real file behind a launcher and its folder links, with its date and size' {
        (Install-Test @{ Name = 'tealdeer'; Via = 'scoop' }).Result | Should -Be 'Installed'
        $file = Get-TestPath 'scoop/apps/tealdeer/1.0/tldr.exe'
        (Get-TestNote tealdeer)['path'] | Should -Be $file
        (Get-TestNote tealdeer)['stamp'] | Should -Be (Get-DFFileStamp -Path $file)
        (Get-DFMachineRecordState).Tools['tealdeer']['source'] | Should -Be 'scoop'
    }
    It 'notes its own program when another one with that name comes first on PATH' {
        Set-TestRecord tealdeer @{ executable = 'tldr.exe'; packages = @{ scoop = 'tealdeer' }; notBeside = @('other.dll') }
        $null = New-TestProgram (Join-Path $script:Other 'tldr.exe') 'not ours'; $null = New-TestProgram (Join-Path $script:Other 'other.dll')
        (Install-Test @{ Name = 'tealdeer'; Via = 'scoop' }).Result | Should -Be 'Installed'
        (Get-TestNote tealdeer)['path'] | Should -Be (Get-TestPath 'scoop/apps/tealdeer/1.0/tldr.exe')
    }
    It 'takes the place of the older note when it is installed from somewhere else' {
        $null = Install-Test @{ Name = 'tealdeer'; Via = 'crates' }
        (Get-TestNote tealdeer)['path'] | Should -Be (Get-TestPath 'cargo/bin/tldr.exe')
        Remove-Item (Join-Path $script:Crates 'tldr.exe')
        $null = Install-Test @{ Name = 'tealdeer'; Via = 'scoop' }
        (Get-TestNote tealdeer)['path'] | Should -Be (Get-TestPath 'scoop/apps/tealdeer/1.0/tldr.exe')
    }
    It 'notes nothing for <Case>' -ForEach @(
        @{ Case = 'a package manager whose launchers can''t be followed'; Via = 'npm' }
        @{ Case = 'a launcher that names no program'; Via = 'scoop'; Do = { New-TestShim tealdeer tldr.exe; Set-Content (Join-Path $script:Shims 'tldr.shim') 'nothing here' } }
        @{ Case = 'a launcher that starts another program with arguments'; Via = 'scoop'; Do = { New-TestShim tealdeer tldr.exe -More "`nargs = -jar tldr.jar" } }
        @{ Case = 'a script that only starts the program'; Via = 'scoop'; File = 'tldr.cmd'; Do = { New-TestProgram (Join-Path $script:Shims 'tldr.cmd') 'starts something' } }
        @{ Case = 'an installation that brings two copies'; Via = 'scoop'; Do = { New-TestShim tealdeer tldr.exe; New-TestProgram (Join-Path $script:Links 'tldr.exe') 'second' } }
        @{ Case = 'an older copy in a folder that only now is on PATH'; Via = 'scoop'; Do = { $Env:Path += ";$($script:Root)/late" } }
    ) {
        $late = New-TestProgram (Join-Path $script:Root 'late/tldr.exe') 'older'
        [IO.File]::SetCreationTimeUtc($late, '2020-01-01'); [IO.File]::SetLastWriteTimeUtc($late, '2020-01-01')
        if ($_.ContainsKey('Do')) { $script:Does['scoop install tealdeer'] = $_.Do }
        if ($_.ContainsKey('File')) { Set-TestRecord tealdeer @{ executable = 'tldr'; packages = @{ scoop = 'tealdeer' } }; Remove-Item $late }
        (Install-Test @{ Name = 'tealdeer'; Via = $Via }).Result | Should -Be 'Installed'
        (Get-DFMachineRecordState).Tools['tealdeer']['source'] | Should -Be $Via
        Get-TestNote tealdeer | Should -BeNullOrEmpty
    }
    It 'forgets the older note when the new installation can''t be told' {
        $null = Install-Test @{ Name = 'tealdeer'; Via = 'crates' }
        Remove-Item (Join-Path $script:Crates 'tldr.exe')
        $null = Install-Test @{ Name = 'tealdeer'; Via = 'npm' }
        Get-TestNote tealdeer | Should -BeNullOrEmpty
    }
    It 'notes the place a folder of this shell only leads to' {
        $script:Does['cargo install tealdeer'] = {
            $null = New-TestProgram (Join-Path $script:Root 'versions/v1/tldr.exe')
            $null = New-Item -ItemType Junction -Path (Join-Path $script:Root 'shell-123') -Target (Join-Path $script:Root 'versions/v1')
            $Env:Path += ";$($script:Root)/shell-123"
        }
        $null = Install-Test @{ Name = 'tealdeer'; Via = 'crates' }
        (Get-TestNote tealdeer)['path'] | Should -Be (Get-TestPath 'versions/v1/tldr.exe')
    }
    It 'notes neither of two tools with one program name that one run installs' {
        Set-TestRecord tealdeer @{ executable = 'tldr.exe'; packages = @{ crates = 'tealdeer' } }
        Set-TestRecord tlrc @{ executable = 'tldr.exe'; packages = @{ winget = 'tlrc' } }
        $null = Install-Test @{ Name = 'tealdeer', 'tlrc' }
        Get-TestNote tealdeer | Should -BeNullOrEmpty
        Get-TestNote tlrc | Should -BeNullOrEmpty
    }
    It 'notes nothing when one new file would count for two tools' {
        $tools = @(Import-DFToolDb -Name tealdeer, tlrc -ToolsPath $script:Tools).Values
        $before = Get-DFProgramBefore -Tool $tools
        $null = New-TestProgram (Join-Path $script:Links 'tldr.exe')
        (Find-DFInstalledProgram -Tool $tools -Before $before).Count | Should -Be 0
    }
    It 'notes nothing when the install fails, for a tool that was there already, or for a module' {
        $script:ExitCode = 1; $script:Does = @{}
        (Install-Test @{ Name = 'tealdeer'; Via = 'scoop' }).Result | Should -Be 'Failed'
        Get-TestNote tealdeer | Should -BeNullOrEmpty
        $null = New-TestProgram (Join-Path $script:Other 'tldr.exe')
        (Install-Test @{ Name = 'tlrc' }).Result | Should -Not -Be 'Installed'
        Get-TestNote tlrc | Should -BeNullOrEmpty
        Set-TestRecord amodule @{ type = 'module'; executable = 'amodule' }
        $module = (Import-DFToolDb -Name amodule -ToolsPath $script:Tools)['amodule']
        (Find-DFInstalledProgram -Tool $module -Before (Get-DFProgramBefore -Tool $module)).Count | Should -Be 0
    }
    It 'leaves the older note when the install is backed out' {
        Update-DFMachineRecord { param([hashtable]$Tools) $Tools['tealdeer'] = [ordered]@{ state = 'not-set-up'; source = 'crates'; program = [ordered]@{ path = 'C:\older\tldr.exe'; stamp = 'x' } } }
        Mock Invoke-DFInstalledToolSetup { $null = Invoke-DFSetupUndo -Tool $Tool.name -Step 'x' -Reason 'y' -ToolDb $ToolDb; [pscustomobject]@{ Reason = 'y'; Uninstalled = $true } }
        $script:Does['scoop uninstall tealdeer'] = { Remove-Item (Join-Path $script:Shims 'tldr.*') }
        $null = Install-Test @{ Name = 'tealdeer'; Via = 'scoop' }
        (Get-TestNote tealdeer)['path'] | Should -Be 'C:\older\tldr.exe'
        (Get-DFMachineRecordState).Tools['tealdeer']['source'] | Should -Be 'crates'
    }
    It 'keeps the note when the install is backed out, but the program can''t be uninstalled' {
        Mock Invoke-DFInstalledToolSetup { $null = Invoke-DFSetupUndo -Tool $Tool.name -Step 'x' -Reason 'y' -ToolDb $ToolDb; [pscustomobject]@{ Reason = 'y'; Uninstalled = $false } }
        Mock Undo-DFSetupInstall { 'it is in use' }
        $null = Install-Test @{ Name = 'tealdeer'; Via = 'scoop' }
        (Get-TestNote tealdeer)['path'] | Should -Be (Get-TestPath 'scoop/apps/tealdeer/1.0/tldr.exe')
    }
    It 'forgets it when the tool is removed' {
        $null = Install-Test @{ Name = 'tealdeer'; Via = 'scoop' }
        $script:Does['scoop uninstall tealdeer'] = { Remove-Item (Join-Path $script:Shims 'tldr.*') }
        (Remove-DFTool tealdeer -Confirm:$false -ToolsPath $script:Tools 3>$null 6>$null).Result | Should -Be 'Removed'
        Get-TestNote tealdeer | Should -BeNullOrEmpty
    }

    Context 'an update' {
        BeforeEach {
            $script:Does['scoop update tealdeer'] = { New-TestShim tealdeer tldr.exe -Version '2.0' }
            New-TestShim tealdeer tldr.exe
            # Set up here, but installed before DotForge came.
            Update-DFMachineRecord { param([hashtable]$Tools) $Tools['tealdeer'] = [ordered]@{ state = 'ready'; requestedBy = 'config' } }
        }
        It 'notes the updated program of a tool you had already, and never who installed it' {
            $null = New-TestProgram (Join-Path $script:Other 'tldr.exe') 'not ours'; $null = $script:Has.Add('scoop tealdeer')
            (Update-DFTool tealdeer -Confirm:$false -ToolsPath $script:Tools 3>$null 6>$null).Result | Should -Be 'Updated'
            (Get-TestNote tealdeer)['path'] | Should -Be (Get-TestPath 'scoop/apps/tealdeer/2.0/tldr.exe')
            (Get-DFMachineRecordState).Tools['tealdeer'].Contains('source') | Should -BeFalse
            $path = Get-DFConfigFilePath; $null = New-Item -ItemType Directory -Force (Split-Path $path); Set-Content -LiteralPath $path "@{ Tools = @('scoop') }"
            Sync-DFTool -Prune -WhatIf -ToolsPath $script:Tools 3>&1 6>&1 | Out-String -Width 300 | Should -Not -Match 'tealdeer\s+uninstall'
        }
        It 'leaves the note alone when nothing changed' {
            $script:Does['scoop update tealdeer'] = {}
            Update-DFMachineRecord { param([hashtable]$Tools) $Tools['tealdeer']['program'] = [ordered]@{ path = 'C:\older\tldr.exe'; stamp = 'x' } }
            $null = Update-DFTool tealdeer -Confirm:$false -ToolsPath $script:Tools 3>$null 6>$null
            (Get-TestNote tealdeer)['path'] | Should -Be 'C:\older\tldr.exe'
        }
        It 'notes nothing for a failed one, or for a tool DotForge has no entry for' {
            $script:ExitCode = 1
            $null = Update-DFTool tealdeer -Confirm:$false -ToolsPath $script:Tools 3>$null 6>$null
            Get-TestNote tealdeer | Should -BeNullOrEmpty
            $script:ExitCode = 0
            Update-DFMachineRecord { param([hashtable]$Tools) $Tools.Remove('tealdeer') }
            $script:Does['scoop update tealdeer'] = { New-TestShim tealdeer tldr.exe -Version '3.0' }
            $null = Update-DFTool tealdeer -Confirm:$false -ToolsPath $script:Tools 3>$null 6>$null
            (Get-DFMachineRecordState).Tools.Count | Should -Be 0
        }
    }

    Context 'its package' {
        BeforeEach {
            function Get-TestPackage([string]$Name) { $entry = (Get-DFMachineRecordState).Tools[$Name]; "$($entry['source']) $($entry['package']?['id']) $($entry['package']?['feed'])".TrimEnd() }
            $script:Does['scoop uninstall tealdeer'] = { Remove-Item (Join-Path $script:Shims 'tldr.*') }
        }
        It 'is noted with the source it came from, in place of an older one' {
            $null = Install-Test @{ Name = 'tealdeer'; Via = 'scoop' }
            Get-TestPackage tealdeer | Should -Be 'scoop tealdeer'
            Remove-Item (Join-Path $script:Shims 'tldr.*')
            $null = Install-Test @{ Name = 'tealdeer'; Via = 'crates' }
            Get-TestPackage tealdeer | Should -Be 'crates tealdeer'
        }
        It 'is noted with its feed' {
            $file = Join-Path $script:Tools 'scoop.json'; $scoop = Get-Content $file -Raw | ConvertFrom-Json
            $scoop.installs | Add-Member feeds ([pscustomobject]@{ list = @('scoop', 'bucket', 'list'); add = @('scoop', 'bucket', 'add', '{name}', '{url}'); id = '{feed}/{id}' })
            $scoop | ConvertTo-Json -Depth 8 | Set-Content $file
            Set-TestRecord tealdeer @{ executable = 'tldr.exe'; packages = @{ scoop = @{ id = 'tealdeer'; feed = @{ name = 'mine'; url = 'https://example.com/mine' } } } }
            $script:Does['scoop install mine/tealdeer'] = { New-TestShim tealdeer tldr.exe }
            (Install-Test @{ Name = 'tealdeer' }).Result | Should -Be 'Installed'
            Get-TestPackage tealdeer | Should -Be 'scoop tealdeer mine'
        }
        It 'isn''t noted when the install fails, and goes with the source when the tool is removed' {
            $script:ExitCode = 1
            $null = Install-Test @{ Name = 'tealdeer'; Via = 'scoop' }
            (Get-DFMachineRecordState).Tools['tealdeer']?['package'] | Should -BeNullOrEmpty
            $script:ExitCode = 0
            $null = Install-Test @{ Name = 'tealdeer'; Via = 'scoop' }
            (Remove-DFTool tealdeer -Confirm:$false -ToolsPath $script:Tools 3>$null 6>$null).Result | Should -Be 'Removed'
            (Get-DFMachineRecordState).Tools['tealdeer']?['package'] | Should -BeNullOrEmpty
        }
        It 'goes back to the older one when the install is backed out, and stays when the program does' {
            Update-DFMachineRecord { param([hashtable]$Tools) $Tools['tealdeer'] = [ordered]@{ state = 'not-set-up'; source = 'crates'; package = [ordered]@{ id = 'older' } } }
            Mock Invoke-DFInstalledToolSetup { $null = Invoke-DFSetupUndo -Tool $Tool.name -Step 'x' -Reason 'y' -ToolDb $ToolDb; [pscustomobject]@{ Reason = 'y'; Uninstalled = $true } }
            $null = Install-Test @{ Name = 'tealdeer'; Via = 'scoop' }
            Get-TestPackage tealdeer | Should -Be 'crates older'
            Mock Undo-DFSetupInstall { 'it is in use' }
            $null = Install-Test @{ Name = 'tealdeer'; Via = 'scoop' }
            Get-TestPackage tealdeer | Should -Be 'scoop tealdeer'
        }
        It 'is the one a cut-off install uninstalls, whatever today''s record names' {
            $null = New-TestShim tealdeer tldr.exe
            $installed = [ordered]@{ manager = 'scoop'; source = 'scoop'; id = 'tealdeer-old'; needs = @(); done = $true }
            Update-DFMachineRecord { param([hashtable]$Tools) $Tools['tealdeer'] = [ordered]@{ state = 'not-set-up'; undo = [ordered]@{ run = 'x'; process = ''; before = [ordered]@{}; steps = @(); installed = $installed } } }
            $script:Does['scoop uninstall tealdeer-old'] = { Remove-Item (Join-Path $script:Shims 'tldr.*') }
            $db = Import-DFToolDb -ToolsPath $script:Tools
            Restore-DFInterruptedSetup -ToolDb $db 6>$null
            Should -Invoke Invoke-DFManagerCommand -Times 1 -Exactly -ParameterFilter { ($Argv -join ' ') -eq 'scoop uninstall tealdeer-old' }
            Should -Invoke Invoke-DFManagerCommand -Times 0 -Exactly -ParameterFilter { ($Argv -join ' ') -eq 'scoop uninstall tealdeer' }
        }
    }

    It 'is read by the status and the uninstall plan alone: not by a load or a setup' {
        $root = Split-Path $PSScriptRoot
        $readers = @(Get-ChildItem "$root/Private", "$root/Public", "$root/Shared", "$root/Setup", "$root/Tools" -Filter *.ps1 |
                Where-Object { Select-String -LiteralPath $_.FullName -Pattern 'Get-DFProgramNote' -Quiet } | ForEach-Object { $_.Name })
        $readers | Should -Be 'DFInstallation.ps1', 'DFInstallationFact.ps1', 'DFProgramNote.ps1', 'DFToolInventory.ps1', 'DFUninstallPlan.ps1'
        # Written only where the record is made; `seen` has a field of that name too.
        $writers = @(Get-ChildItem "$root/Private", "$root/Public", "$root/Shared", "$root/Setup" -Filter *.ps1 |
                Where-Object { Select-String -LiteralPath $_.FullName -Pattern "(entry\}?|installed'?\]?)\??\['program'\]" -Quiet } | ForEach-Object { $_.Name })
        $writers | Should -Be 'DFProgramNote.ps1', 'DFSetupUndo.ps1'
    }
}

Describe 'Resolve-DFProgramFolderLink' {
    It 'follows each folder link on the way, also one inside another, and gives up on a circle' {
        $root = ConvertTo-DFPath (Join-Path $TestDrive 'links-test')
        $null = New-Item -ItemType Directory -Force "$root/real/v1"; $null = New-Item -ItemType File "$root/real/v1/a.exe"
        $null = New-Item -ItemType Junction -Path "$root/real/latest" -Target "$root/real/v1"
        $null = New-Item -ItemType Junction -Path "$root/shell" -Target "$root/real/latest"
        Resolve-DFProgramFolderLink -Path "$root\shell\a.exe" | Should -Be "$root\real\v1\a.exe"
        Resolve-DFProgramFolderLink -Path "$root\real\v1\a.exe" | Should -Be "$root\real\v1\a.exe"
        Resolve-DFProgramFolderLink -Path "$root\none\a.exe" | Should -Be "$root\none\a.exe"
        $null = New-Item -ItemType Directory "$root/one"
        $null = New-Item -ItemType Junction -Path "$root/two" -Target "$root/one"
        [IO.Directory]::Delete("$root\one"); $null = New-Item -ItemType Junction -Path "$root/one" -Target "$root/two" -ErrorAction Ignore
        Resolve-DFProgramFolderLink -Path "$root\two\a.exe" | Should -BeIn '', "$root\two\a.exe"
        foreach ($link in 'real/latest', 'shell', 'one', 'two') { if ([IO.Directory]::Exists("$root/$link") -or (Get-Item "$root/$link" -Force -ErrorAction Ignore)) { [IO.Directory]::Delete("$root/$link") } }
    }
}
