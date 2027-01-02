#Requires -Version 7.2
# Which installations of a tool there are, and what DotForge knows about each. Real files in a test folder; no package manager is asked.
# The tables are N5, N6 and N7 in docs/superpowers/specs/2027-01-01-installations-design.md.
Set-StrictMode -Version Latest
BeforeAll {
    . "$PSScriptRoot/TestSupport.ps1"
    foreach ($f in Get-DFTestModuleFile) { . $f }
    . "$PSScriptRoot/UninstallSupport.ps1"

    function Get-TestAll([string]$Name = 'jq') { Get-DFInstallation -Tool $script:Db[$Name] -Lookup (New-DFInventoryLookup -ToolDb $script:Db) }
    function Get-TestHere([string]$Name = 'jq') { (Get-TestAll $Name).Installations }
    # One line for each: what it's from, with a * for the one in use and a > for the one this shell finds.
    function Get-TestShort([string]$Name = 'jq') {
        @(Get-TestHere $Name | ForEach-Object { "$(if ($_.InUse) { '*' })$(if ($_.Resolved) { '>' })$([IO.Path]::GetRelativePath($script:Pc, $_.Path).Replace('\', '/'))$(if ($_.PartOf) { " of $($_.PartOf)" })$(if ($_.OtherProduct) { ', another' })$(if ($_.Via) { " via $($_.Via)" })" })
    }
    function New-TestLink([string]$Path, [string]$Target) { $null = New-Item -ItemType Junction -Path (Join-Path $script:Pc $Path) -Target (Join-Path $script:Pc $Target) -Force }
    function New-TestShim([string]$Name, [string]$Target) {
        $null = New-TestProgram "shims/$Name.exe"
        [IO.File]::WriteAllText((Join-Path $script:Pc "shims/$Name.shim"), "path = `"$(Join-Path $script:Pc $Target)`"")
    }
    # The empty file Windows makes to start an app, and the same one in the folder named after the app.
    function New-TestApp([string]$File, [string[]]$App) {
        foreach ($folder in @('') + $App) { $path = Join-Path $script:Pc "apps-alias/$folder/$File"; $null = [IO.Directory]::CreateDirectory((Split-Path $path)); [IO.File]::WriteAllText($path, '') }
    }
}

Describe 'The installations of a tool' -Skip:(-not $IsWindows) {
    BeforeEach {
        Initialize-TestPc
        $script:DFTestRegistryPath = ''
        Mock Get-DFWindowsProduct { }
    }
    AfterEach { $script:DFTestRegistryPath = ''; Stop-TestUninstall }

    Context 'what counts as one' {
        It 'none, and every place was looked in' {
            $all = Get-TestAll
            $all.Tool | Should -Be 'jq'; @($all.Installations).Count | Should -Be 0; $all.Complete | Should -BeTrue; @($all.Why).Count | Should -Be 0
            , $all.Installations | Should -BeOfType [object[]]
        }
        It 'two places with the same file are two, and the first on PATH is in use' {
            foreach ($place in 'windows', 'apps/jq/current') { $path = New-TestProgram "$place/jq.exe"; [IO.File]::WriteAllText($path, 'same'); [IO.File]::SetLastWriteTimeUtc($path, '2026-01-01') }
            Set-TestPath managers, windows, apps/jq/current
            Get-TestShort | Should -Be '*>windows/jq.exe', 'apps/jq/current/jq.exe via store'
        }
        It 'two folders on PATH that lead to one place are one, with both paths' {
            $null = New-TestProgram 'real/jq.exe'; New-TestLink 'linked' 'real'; Set-TestPath linked, real
            $one = @(Get-TestHere); $one.Count | Should -Be 1
            $one[0].Path | Should -Be (Get-Item (Join-Path $script:Pc 'linked/jq.exe')).FullName
            $one[0].Paths | Should -Be @((Join-Path $script:Pc 'linked/jq.exe'), (Join-Path $script:Pc 'real/jq.exe') | ForEach-Object { ConvertTo-DFPath $_ })
            $one[0].Program | Should -Be (ConvertTo-DFPath (Join-Path $script:Pc 'real/jq.exe'))
        }
        It 'a launcher and the program it starts, both on PATH, are one' {
            $null = New-TestProgram 'apps/jq/1.8/jq.exe'; New-TestLink 'apps/jq/current' 'apps/jq/1.8'; New-TestShim jq 'apps/jq/current/jq.exe'
            Set-TestPath managers, shims, apps/jq/current
            $one = @(Get-TestHere); $one.Count | Should -Be 1
            $one[0].Paths | Should -Be @('apps/jq/current/jq.exe', 'shims/jq.exe' | ForEach-Object { ConvertTo-DFPath (Join-Path $script:Pc $_) })
            "$($one[0].Via) $($one[0].Package) $($one[0].Version) $($one[0].Resolved)" | Should -Be 'store jq 1.8 True'
        }
        It 'the same folder in other capitals, by its short name and with a \\?\ prefix is one' {
            $path = New-TestProgram 'some long folder/jq.exe'; $folder = Split-Path $path
            $short = (New-Object -ComObject Scripting.FileSystemObject).GetFolder($folder).ShortPath
            $Env:Path = @($folder.ToUpperInvariant(), $short, "\\?\$folder") -join ';'
            @(Get-TestHere).Count | Should -Be 1
        }
        It 'a drive made with subst is one with the folder it stands for, and a real second drive isn''t' {
            $path = New-TestProgram 'real/jq.exe'
            Mock Get-DFDriveTarget { if ($Root -eq 'X:\') { Join-Path $script:Pc 'real' } else { '' } }
            $lookup = New-DFInventoryLookup -ToolDb $script:Db
            Resolve-DFDrivePath -Path 'X:\jq.exe' -Lookup $lookup | Should -Be $path
            Resolve-DFDrivePath -Path 'Y:\jq.exe' -Lookup $lookup | Should -Be 'Y:\jq.exe'
        }
        It 'scoop-like: once for you and once for everyone are two from the same package manager' {
            Add-TestTool '{ "name": "store", "executable": "store.exe", "packages": {}, "installs": { "from": "store", "install": ["store", "install", "{id}"], "putsIn": ["PC/apps/{id}", "PC/everyone/{id}"] } }'
            $null = New-TestProgram 'apps/jq/current/jq.exe'; $null = New-TestProgram 'everyone/jq/current/jq.exe'
            Set-TestPath managers, apps/jq/current, everyone/jq/current
            Get-TestShort | Should -Be '*>apps/jq/current/jq.exe via store', 'everyone/jq/current/jq.exe via store'
        }
        It 'one this shell doesn''t find, in the package''s own folder, counts too. It isn''t in use' {
            $null = New-TestProgram 'windows/jq.exe'; $null = New-TestProgram 'apps/jq/1.7/jq.exe'; $null = New-TestProgram 'apps/jq/1.8/jq.exe'; New-TestLink 'apps/jq/current' 'apps/jq/1.8'
            Set-TestPath managers, windows
            Get-TestShort | Should -Be '*>windows/jq.exe', 'apps/jq/current/jq.exe via store'
            (Get-TestHere)[1].Version | Should -Be '1.8'
        }
        It 'older versions beside it aren''t installations of their own' {
            foreach ($version in '1.6', '1.7', '1.8') { $null = New-TestProgram "apps/jq/$version/jq.exe" }
            New-TestLink 'apps/jq/current' 'apps/jq/1.7'; Set-TestPath managers
            Get-TestShort | Should -Be 'apps/jq/current/jq.exe via store'
            (Get-TestHere)[0].Version | Should -Be '1.7' -Because 'the link says which one counts, not the newest file'
        }
        It 'two files that one product brought are one, like Git''s in cmd and in ucrt64\bin' {
            Mock Get-DFWindowsProduct { [pscustomobject]@{ Name = 'jq 1.8'; Folder = "$(Join-Path $script:Pc 'Jq')\"; Version = '1.8' }; [pscustomobject]@{ Name = 'Other'; Folder = "$(Join-Path $script:Pc 'Jq2')\"; Version = '2' } }
            foreach ($place in 'Jq/cmd', 'Jq/lib/bin', 'Jq2') { $null = New-TestProgram "$place/jq.exe" }
            Set-TestPath Jq/cmd, Jq/lib/bin; Get-TestShort | Should -Be '*>Jq/cmd/jq.exe'
            (Get-TestHere)[0].Paths | Should -Be @('Jq/cmd/jq.exe', 'Jq/lib/bin/jq.exe' | ForEach-Object { ConvertTo-DFPath (Join-Path $script:Pc $_) })
            Set-TestPath Jq/lib/bin, Jq/cmd; Get-TestShort | Should -Be '*>Jq/lib/bin/jq.exe'
            Set-TestPath Jq/cmd, Jq2, Jq/lib/bin; Get-TestShort | Should -Be '*>Jq/cmd/jq.exe', 'Jq2/jq.exe' -Because 'the folder of the second only starts like the first one''s'
        }
        It 'two files in one version of a package are one, and two versions are two' {
            foreach ($place in '1.8/cmd', '1.8/bin', '1.7') { $null = New-TestProgram "apps/jq/$place/jq.exe" }
            New-TestLink 'apps/jq/current' 'apps/jq/1.8'; Set-TestPath managers, apps/jq/current/cmd, apps/jq/1.8/bin
            @(Get-TestHere).Count | Should -Be 1; (Get-TestHere)[0].Version | Should -Be '1.8'
            Set-TestPath managers, apps/jq/1.8/bin, apps/jq/1.7; @(Get-TestHere | ForEach-Object { $_.Version }) | Should -Be '1.8', '1.7'
        }
        It 'a package''s folder without its program is no installation' { $null = New-TestProgram 'apps/jq/current/readme.txt'; @(Get-TestHere).Count | Should -Be 0 }
    }

    Context 'launchers that can''t be followed' {
        It 'is a row of its own, and says so' {
            Add-TestTool '{ "name": "tree", "executable": "tree", "packages": { "store": "tree" } }'
            $null = New-TestProgram 'bin/tree.cmd'; $null = New-TestProgram 'apps/tree/current/tree.exe'; Set-TestPath managers, bin, apps/tree/current
            Get-TestShort tree | Should -Be '*>bin/tree.cmd', 'apps/tree/current/tree.exe via store'
            $first = (Get-TestHere tree)[0]
            $first.Program | Should -Be ''; $first.Detail | Should -Match "only starts the program, and where that is can't be told"
        }
        It 'the launcher of a package manager that makes one for each program belongs to the program in the package''s folder' {
            Add-TestTool '{ "name": "choc", "executable": "choc.exe", "packages": {}, "installs": { "from": "choc", "install": ["choc", "{id}"], "putsIn": ["PC/choc/lib/{id}"], "launchers": true } }'
            Add-TestTool '{ "name": "rg", "executable": "rg.exe", "packages": { "choc": "ripgrep" } }'
            foreach ($file in 'choc/bin/choc.exe', 'choc/bin/rg.exe', 'choc/lib/ripgrep/tools/rg.exe') { $null = New-TestProgram $file }
            Set-TestPath choc/bin
            Get-TestShort rg | Should -Be '*>choc/bin/rg.exe via choc'
            (Get-TestHere rg)[0].Program | Should -Be (ConvertTo-DFPath (Join-Path $script:Pc 'choc/lib/ripgrep/tools/rg.exe'))
        }
    }

    Context 'in use, and found by this shell' {
        It 'the folder DotForge puts first decides which one it uses, and PATH which one this shell finds' {
            $null = New-TestProgram 'windows/jq.exe'; $null = New-TestProgram 'chosen/jq.exe'; Set-TestPath managers, windows, chosen
            Set-TestEntry jq @{ state = 'ready'; programFolder = (Join-Path $script:Pc 'chosen') }
            Get-TestShort | Should -Be '*chosen/jq.exe', '>windows/jq.exe'
        }
        It 'a shell that was opened before PATH changed finds another one than a new shell' {
            $null = New-TestProgram 'windows/jq.exe'; $null = New-TestProgram 'apps/jq/current/jq.exe'; Set-TestPath managers, windows
            $script:DFTestRegistryPath = @('apps/jq/current', 'managers', 'windows' | ForEach-Object { Join-Path $script:Pc $_ }) -join ';'
            Get-TestShort | Should -Be '*apps/jq/current/jq.exe via store', '>windows/jq.exe'
        }
        It 'folders that only this shell has keep their place: the profile put them there, and will again' {
            $null = New-TestProgram 'windows/jq.exe'; $null = New-TestProgram 'profile/jq.exe'; Set-TestPath profile, managers, windows
            $script:DFTestRegistryPath = @('managers', 'windows' | ForEach-Object { Join-Path $script:Pc $_ }) -join ';'
            Get-TestShort | Should -Be '*>profile/jq.exe', 'windows/jq.exe'
        }
    }

    Context 'who looks after it, and who installed it' {
        It 'the package''s folder says which package manager, and not that DotForge installed it' {
            $null = New-TestProgram 'apps/jq/current/jq.exe'; Set-TestPath managers, apps/jq/current
            $one = (Get-TestHere)[0]; "$($one.Via)|$($one.Package)|$($one.Source)" | Should -Be 'store|jq|'
        }
        It 'a folder that holds all of a package manager''s programs says it too, when the tool comes from it' {
            $null = New-TestProgram 'crate/bin/jq.exe'; Set-TestPath crate/bin
            $one = (Get-TestHere)[0]; "$($one.Via)|$($one.Package)" | Should -Be 'crate|jq-rs'
            Add-TestTool '{ "name": "other", "executable": "other.exe", "packages": { "store": "other" } }'; $null = New-TestProgram 'crate/bin/other.exe'
            (Get-TestHere other)[0].Via | Should -BeNullOrEmpty
        }
        It 'from an ordinary installer: not known without asking, and it says so' {
            $null = New-TestProgram 'programs/jq.exe'; Set-TestPath programs
            $one = (Get-TestHere)[0]
            ($null -eq $one.Via) | Should -BeTrue; $one.Package | Should -Be ''; $one.Detail | Should -Match 'none was asked'
        }
        It 'the unchanged file DotForge noted: its source, and the package manager. A changed one is nobody''s' {
            $file = New-TestProgram 'programs/jq.exe'; Set-TestPath programs
            Set-TestEntry jq @{ state = 'ready'; source = 'wing'; package = @{ id = 'Test.jq' }; program = @{ path = $file; stamp = Get-DFFileStamp -Path $file } }
            $one = (Get-TestHere)[0]; "$($one.Via)|$($one.Package)|$($one.Source)" | Should -Be 'wing|Test.jq|wing'
            [IO.File]::WriteAllText($file, 'another program')
            $one = (Get-TestHere)[0]; "$($one.Via)|$($one.Package)|$($one.Source)" | Should -Be '||'
        }
        It 'a note about one installation says nothing about the other' {
            $noted = New-TestProgram 'apps/jq/current/jq.exe'; $null = New-TestProgram 'windows/jq.exe'; Set-TestPath managers, windows, apps/jq/current
            Set-TestEntry jq @{ state = 'ready'; source = 'store'; package = @{ id = 'jq' }; program = @{ path = $noted; stamp = Get-DFFileStamp -Path $noted } }
            @(Get-TestHere | ForEach-Object { $_.Source }) | Should -Be '', 'store'
        }
        It 'an older note names only the package: then the package''s own folder tells' {
            $null = New-TestProgram 'apps/jq/current/jq.exe'; $null = New-TestProgram 'windows/jq.exe'; Set-TestPath managers, windows, apps/jq/current
            Set-TestEntry jq @{ state = 'ready'; source = 'store'; package = @{ id = 'jq' } }
            @(Get-TestHere | ForEach-Object { $_.Source }) | Should -Be '', 'store'
        }
        It 'at the place the tool''s record names for an installer script, also through a link' {
            Add-TestTool '{ "name": "script", "executable": "script.exe", "packages": {}, "installs": { "from": "script", "install": ["script", "{id}"] } }'
            Add-TestTool '{ "name": "herd", "executable": "herd.exe", "packages": { "script": { "id": "https://example.test/install.ps1", "installed": "PC/herd/current/herd.exe" } } }'
            $null = New-TestProgram 'herd/releases/1/herd.exe'; New-TestLink 'herd/current' 'herd/releases/1'; New-TestLink 'herd-bin' 'herd/releases/1'; Set-TestPath herd-bin
            (Get-TestHere herd)[0].Via | Should -Be 'script'
        }
    }

    Context 'what it''s part of' {
        It 'a program in another tool''s package is part of that tool, and no package manager looks after it alone' {
            Add-TestTool '{ "name": "bundle", "executable": "bundle.exe", "packages": { "store": "bundle" } }'
            $null = New-TestProgram 'apps/bundle/current/jq.exe'; Set-TestPath managers, apps/bundle/current
            $one = (Get-TestHere)[0]; "$($one.PartOf)|$($one.Via)|$($one.Package)|$($one.OtherProduct)" | Should -Be 'bundle|||False'
            ($null -eq $one.Via) | Should -BeFalse
        }
        It 'a program in another tool''s folder, by Windows'' list of programs' {
            Add-TestTool '{ "name": "bundle", "executable": "bundle.exe", "packages": { "wing": "Test.Bundle" } }'
            $null = New-TestProgram 'Bundle/cmd/bundle.exe'; $null = New-TestProgram 'Bundle/usr/jq.exe'; Set-TestPath Bundle/cmd, Bundle/usr
            Mock Get-DFWindowsProduct { [pscustomobject]@{ Name = 'Bundle 2.1 (x64)'; Folder = (Join-Path $script:Pc 'Bundle\'); Version = '2.1' } }
            (Get-TestHere)[0].PartOf | Should -Be 'bundle'
            (Get-TestHere bundle)[0].PartOf | Should -Be ''
            (Get-TestHere bundle)[0].Version | Should -Be '2.1' -Because 'the file itself doesn''t say'
        }
        It 'a package whose file doesn''t say its version: by Windows'' list, when that names the package''s own folder' {
            $null = New-TestProgram 'apps/jq/jq.exe'; Set-TestPath managers, apps/jq
            $entry = { param($Folder, $Version) [pscustomobject]@{ Name = 'jq'; Folder = (Join-Path $script:Pc "$Folder\"); Version = $Version } }
            Mock Get-DFWindowsProduct { & $entry 'apps\jq' '1.8.1' }
            $one = (Get-TestHere)[0]; "$($one.Via) $($one.Version)" | Should -Be 'store 1.8.1'
            # A folder around it, or two entries that don't agree, say nothing about this program.
            Mock Get-DFWindowsProduct { & $entry 'apps' '9' }; (Get-TestHere)[0].Version | Should -Be ''
            Mock Get-DFWindowsProduct { & $entry 'apps\jq' '1.8.1'; & $entry 'apps\jq' '1.7' }; (Get-TestHere)[0].Version | Should -Be ''
            # Another tool's package: that version is the package's, not this program's.
            Add-TestTool '{ "name": "bundle", "executable": "bundle.exe", "packages": { "store": "bundle" } }'; $null = New-TestProgram 'apps/bundle/jq.exe'; Set-TestPath managers, apps/bundle
            Mock Get-DFWindowsProduct { & $entry 'apps\bundle' '5' }
            $one = @(Get-TestHere | Where-Object PartOf -eq 'bundle')[0]; $one.Version | Should -Be ''
        }
        It 'a product that no tool of DotForge''s is: not claimed either way' {
            $null = New-TestProgram 'Suite/jq.exe'; Set-TestPath Suite
            Mock Get-DFWindowsProduct { [pscustomobject]@{ Name = 'Some Suite'; Folder = (Join-Path $script:Pc 'Suite\'); Version = '5' } }
            $one = (Get-TestHere)[0]; $one.PartOf | Should -Be ''; $one.Version | Should -Be ''; $one.Detail | Should -Match "in the folder of Some Suite"
        }
        It 'a tool without a package of its own is part of the one it needs, when it lies in its folder' {
            Add-TestTool '{ "name": "runtime", "executable": "runtime.exe", "packages": { "store": "runtime" } }'
            Add-TestTool '{ "name": "helper", "executable": "helper.exe", "packages": {}, "requires": ["runtime"] }'
            $null = New-TestProgram 'rt/runtime.exe'; $null = New-TestProgram 'rt/helper.exe'; Set-TestPath rt
            (Get-TestHere helper)[0].PartOf | Should -Be 'runtime'
            $null = New-TestProgram 'mine/helper.exe'; Set-TestPath mine, rt
            @(Get-TestHere helper | ForEach-Object { $_.PartOf }) | Should -Be '', 'runtime'
        }
        It 'Windows'' own files have an owner that no one else''s have' {
            Test-DFWindowsFile -Path "$Env:SystemRoot\System32\cmd.exe" | Should -BeTrue
            Test-DFWindowsFile -Path (New-TestProgram 'windows/jq.exe') | Should -BeFalse
            Test-DFWindowsFile -Path (Join-Path $script:Pc 'nothing.exe') | Should -BeFalse
        }
        It 'a part of Windows has no package manager, unless one of the tool''s is a part of Windows itself' {
            Mock Test-DFWindowsFile { $Path -like '*\windows\*' }
            Add-TestTool '{ "name": "feature", "executable": "feature.exe", "packages": {}, "installs": { "from": "feature", "install": ["feature", "{id}"] } }'
            Add-TestTool '{ "name": "ssh", "executable": "ssh.exe", "packages": { "feature": "Ssh.Client", "store": "ssh" } }'
            foreach ($name in 'jq', 'feature', 'ssh') { $null = New-TestProgram "windows/$name.exe" }; Set-TestPath windows
            $one = (Get-TestHere)[0]; "$($one.PartOf) $($null -eq $one.Via)" | Should -Be 'Windows False'
            $one = (Get-TestHere ssh)[0]; "$($one.PartOf) $($null -eq $one.Via)" | Should -Be 'Windows True'
        }
    }

    Context 'another program with the same name' {
        It 'two tools with one program name: it could be the other one''s, and says so. A package''s folder settles it' {
            Add-TestTool '{ "name": "twin", "executable": "jq.exe", "packages": { "store": "twin" } }'
            $null = New-TestProgram 'programs/jq.exe'; Set-TestPath programs
            (Get-TestHere)[0].Detail | Should -Match "could also be twin's"
            $null = New-TestProgram 'apps/twin/current/jq.exe'; Set-TestPath apps/twin/current
            @(Get-TestHere).Count | Should -Be 0; Get-TestShort twin | Should -Be '*>apps/twin/current/jq.exe via store'
        }
        It 'another Windows app''s is another product: no installation of the tool, and named after the app' {
            New-TestApp jq.exe '4711Someone.NanaJq_abc'; Set-TestPath managers, apps-alias
            Get-TestShort | Should -Be '>apps-alias/jq.exe of NanaJq, another'
            $one = (Get-TestHere)[0]; "$($one.Via)|$($one.Package)|$($one.Source)|$($one.Program)|$($one.Version)" | Should -Be '||||'
            $one.Detail | Should -Match 'another product'
            (Get-TestPlan).State | Should -Be 'Gone' -Because 'no command works on it'
            (Get-DFToolPresence -Name jq -ToolDb $script:Db).jq.Kind | Should -Not -Be 'Here'
        }
        It 'the tool''s own beside it: one installation, and the other product after it' {
            New-TestApp jq.exe '4711Someone.NanaJq_abc'; $null = New-TestProgram 'apps/jq/current/jq.exe'; Set-TestPath managers, apps-alias, apps/jq/current
            Get-TestShort | Should -Be '*apps/jq/current/jq.exe via store', '>apps-alias/jq.exe of NanaJq, another'
        }
        It 'an app that the record names is the tool, and where its program is can''t be told' {
            Add-TestTool '{ "name": "jq", "executable": "jq.exe", "packages": { "wing": "Test.jq" }, "appAlias": { "app": ["Test.Jq.3.*"] } }'
            New-TestApp jq.exe 'Test.Jq.3.15_abc'; Set-TestPath apps-alias
            $one = @(Get-TestHere); $one.Count | Should -Be 1
            "$($one[0].OtherProduct) $($one[0].InUse) $($one[0].Resolved) $($null -eq $one[0].Via) '$($one[0].Program)'" | Should -Be "False True True True ''"
            $one[0].Detail | Should -Match "^a Windows app, and where its program is can't be told"
        }
        It 'beside a file that makes it another tool''s: another product' {
            Add-TestTool '{ "name": "mux", "executable": "mux.exe", "packages": { "store": "mux" }, "notBeside": ["pmux.exe"] }'
            Add-TestTool '{ "name": "pmux", "executable": "pmux.exe", "packages": { "store": "pmux" } }'
            foreach ($file in 'mux', 'pmux') { $null = New-TestProgram "apps/pmux/current/$file.exe" }; Set-TestPath apps/pmux/current
            Get-TestShort mux | Should -Be '>apps/pmux/current/mux.exe of pmux, another'
        }
    }

    Context 'modules' {
        BeforeEach {
            Add-TestTool '{ "name": "readline", "type": "module", "executable": "ReadLine", "packages": { "psgallery": "ReadLine" } }'
            $Env:PSModulePath = @('mine/Modules', 'shipped' | ForEach-Object { Join-Path $script:Pc $_ }) -join ';'
        }
        It 'two versions in one folder are one installation, and PowerShell takes the highest' {
            foreach ($version in '2.3.6', '2.10.0') { $null = New-TestProgram "mine/Modules/ReadLine/$version/ReadLine.psd1" }
            $one = @(Get-TestHere readline); $one.Count | Should -Be 1
            $one[0].Version | Should -Be '2.10.0'; $one[0].Detail | Should -Match '2\.3\.6 is there too'
            "$($one[0].Via) $($one[0].InUse) $($one[0].Resolved)" | Should -Be 'gallery True True'
        }
        It 'in two module folders they are two, and the version can be in the manifest' {
            $null = New-TestProgram 'mine/Modules/ReadLine/2.4.0/ReadLine.psd1'; $file = New-TestProgram 'shipped/ReadLine/ReadLine.psd1'
            [IO.File]::WriteAllText($file, "@{`n  ModuleVersion = '2.0.0'`n}")
            @(Get-TestHere readline | ForEach-Object { "$($_.InUse) $($_.Version)" }) | Should -Be 'True 2.4.0', 'False 2.0.0'
        }
    }

    Context 'what the review found' {
        It 'a Windows app is one installation: its empty file, the same one in the app''s own folder, and its program' {
            Add-TestTool '{ "name": "jq", "executable": "jq.exe", "packages": { "store": "jq" }, "appAlias": { "app": ["Test.Jq"] } }'
            New-TestApp jq.exe 'Test.Jq_8wekyb3d8bbwe'; $null = New-TestProgram 'WindowsApps/Test.Jq_1.8.1.0_x64__8wekyb3d8bbwe/jq.exe'
            Set-TestPath 'apps-alias/Test.Jq_8wekyb3d8bbwe', apps-alias
            $all = Get-TestAll; @($all.Installations).Count | Should -Be 1; $all.Several | Should -BeFalse
            $all.Installations[0].Detail | Should -Match 'a Windows app'; $all.Installations[0].Resolved | Should -BeTrue
            Set-TestPath 'apps-alias/Test.Jq_8wekyb3d8bbwe', 'WindowsApps/Test.Jq_1.8.1.0_x64__8wekyb3d8bbwe', apps-alias
            $all = Get-TestAll; @($all.Installations).Count | Should -Be 1; $all.Several | Should -BeFalse
            $all.Installations[0].Program | Should -BeLike '*x64__8wekyb3d8bbwe\jq.exe'; $all.Installations[0].Detail | Should -Not -Match 'a Windows app'
            # Another app with the program is another one.
            New-TestApp jq.exe 'Test.JqPreview_8wekyb3d8bbwe'; Add-TestTool '{ "name": "jq", "executable": "jq.exe", "packages": {}, "appAlias": { "app": ["Test.Jq*"] } }'
            Set-TestPath 'apps-alias/Test.Jq_8wekyb3d8bbwe', 'apps-alias/Test.JqPreview_8wekyb3d8bbwe'
            @(Get-TestHere).Count | Should -Be 2
            # So is one whose name only ends the same, and one from another publisher.
            New-TestApp jq.exe 'Other.Jq_8wekyb3d8bbwe', 'Test.Jq_abcdefghjkmnp'; Add-TestTool '{ "name": "jq", "executable": "jq.exe", "packages": {}, "appAlias": { "app": ["*.Jq"] } }'
            Set-TestPath 'apps-alias/Test.Jq_8wekyb3d8bbwe', 'apps-alias/Other.Jq_8wekyb3d8bbwe', 'apps-alias/Test.Jq_abcdefghjkmnp'
            @(Get-TestHere).Count | Should -Be 3
        }
        It 'a version manager''s launcher can''t be followed, also when it''s an .exe: not certainly a second one' {
            Add-TestTool '{ "name": "many", "executable": "many.exe", "packages": {}, "installs": { "from": "many", "install": ["many", "{id}"], "putsIn": ["PC/many/shims", "PC/many/installs"], "launchers": true, "foundAfterLoad": true } }'
            Add-TestTool '{ "name": "node", "executable": "node.exe", "packages": { "many": "node" } }'
            $null = New-TestProgram 'many/shims/node.exe'; $null = New-TestProgram 'many/installs/node/22.1.0/node.exe'; $null = New-TestProgram 'many/shims/many.exe'
            Set-TestPath many/shims, many/installs/node/22.1.0
            $all = Get-TestAll node; $all.Several | Should -BeFalse
            $launcher = $all.Installations | Where-Object { $_.Path -like '*shims*' }
            "$($launcher.Via)|$($launcher.Program)|$($launcher.Version)" | Should -Be 'many||'; $launcher.Detail | Should -Match 'only starts the program'
            ($all.Installations | Where-Object { $_.Path -like '*installs*' }).Program | Should -BeLike '*22.1.0\node.exe'
            (Get-TestHere many)[0].Program | Should -BeLike '*shims\many.exe' -Because 'its own program isn''t a launcher'
        }
        It 'a launcher that gives the tool''s own program arguments leads to that program' {
            $null = New-TestProgram 'apps/jq/current/jq.exe'; New-TestShim jq 'apps/jq/current/jq.exe'
            [IO.File]::AppendAllText((Join-Path $script:Pc 'shims/jq.shim'), "`nargs = --color-output"); Set-TestPath managers, shims
            Get-TestShort | Should -Be '*>apps/jq/current/jq.exe via store'
            # Another program with arguments says nothing about the tool, such as java.
            $null = New-TestProgram 'apps/java/java.exe'; New-TestShim jq 'apps/java/java.exe'; [IO.File]::AppendAllText((Join-Path $script:Pc 'shims/jq.shim'), "`nargs = -jar jq.jar")
            (Get-TestHere | Where-Object InUse).Detail | Should -Match 'only starts the program'
        }
        It 'another product''s file in a package manager''s folder: who looks after it isn''t known' {
            Add-TestTool '{ "name": "mux", "executable": "mux.exe", "packages": { "crates": "mux" }, "notBeside": ["pmux.exe"] }'
            $null = New-TestProgram 'crate/bin/mux.exe'; $null = New-TestProgram 'crate/bin/pmux.exe'; Set-TestPath crate/bin
            $one = (Get-TestHere mux)[0]; $one.OtherProduct | Should -BeTrue; ($null -eq $one.Via) | Should -BeTrue; $one.Detail | Should -Match "isn't known"
        }
        It 'the only one there is is in use, also while its package manager isn''t loaded. An uninstall still doesn''t count on it' {
            $null = New-TestProgram 'crate/bin/jq.exe'; Set-TestPath managers
            $one = @(Get-TestHere); $one.Count | Should -Be 1; "$($one[0].InUse) $($one[0].Resolved)" | Should -Be 'True False'
            (Get-DFInstallationHere -Tool $script:Db.jq -Lookup (New-DFInventoryLookup -ToolDb $script:Db)).InUse | Should -Be ''
            $null = New-TestProgram 'apps/jq/current/jq.exe'; @(Get-TestHere | Where-Object InUse) | Should -BeNullOrEmpty -Because 'nobody knows which of two'
        }
        It 'DotForge installed one of two, and its note doesn''t say which: not known, and not "no record"' {
            foreach ($version in '1.7', '1.8') { $null = New-TestProgram "apps/jq/$version/jq.exe" }; Set-TestPath managers, apps/jq/1.7, apps/jq/1.8
            Set-TestEntry jq @{ state = 'ready'; source = 'store'; package = @{ id = 'jq' } }
            $two = @(Get-TestHere); $two.Count | Should -Be 2
            foreach ($one in $two) { ($null -eq $one.Source) | Should -BeTrue; $one.Detail | Should -Match "DotForge installed one of them, and its note doesn't say which" }
        }
        It 'two nightly versions of a package are two' {
            foreach ($day in '20261201', '20261215') { $null = New-TestProgram "apps/jq/nightly-$day/jq.exe" }; Set-TestPath managers, apps/jq/nightly-20261201, apps/jq/nightly-20261215
            @(Get-TestHere | ForEach-Object { $_.Version }) | Should -Be 'nightly-20261201', 'nightly-20261215'
        }
        It 'a module outside the module folders: names the right variable' {
            Add-TestTool '{ "name": "readline", "type": "module", "executable": "ReadLine", "packages": { "psgallery": "ReadLine" } }'
            $null = New-TestProgram 'mine/Modules/ReadLine/ReadLine.psd1'; $Env:PSModulePath = Join-Path $script:Pc 'shipped'
            @(Get-TestHere readline | ForEach-Object { $_.Detail }) | Should -Be "its folder isn't on PSModulePath"
        }
    }

    Context 'places nobody can look in' {
        It 'a drive on PATH that isn''t there makes the answer incomplete, and it names the drive' {
            $drive = @('Q', 'R', 'U', 'V', 'W' | Where-Object { -not [IO.Directory]::Exists("${_}:\") })[0] + ':'
            $null = New-TestProgram 'windows/jq.exe'; Set-TestPath windows; $Env:Path += ";$drive\tools"
            $all = Get-TestAll
            $all.Complete | Should -BeFalse; "$($all.Why)" | Should -Match ([regex]::Escape("$drive\")); @($all.Installations).Count | Should -Be 1
        }
        It 'a package manager''s folder that can''t be read, too' {
            $null = New-TestProgram 'apps/jq/current/jq.exe'; $closed = Join-Path $script:Pc 'apps'
            $null = & "$Env:SystemRoot\System32\icacls.exe" $closed /deny '*S-1-1-0:(RD)'
            try { $all = Get-TestAll; $all.Complete | Should -BeFalse; "$($all.Why)" | Should -Match "can't be read" }
            finally { $null = & "$Env:SystemRoot\System32\icacls.exe" $closed /remove:d '*S-1-1-0' }
        }
    }

    Context 'many tools at once' {
        It 'gives each tool the same answer as alone, and lists each package manager''s folder once' {
            Add-TestTool '{ "name": "rg", "executable": "rg.exe", "packages": { "store": "rg", "wing": "Test.rg" } }'
            $null = New-TestProgram 'windows/jq.exe'; $null = New-TestProgram 'apps/jq/current/jq.exe'; $null = New-TestProgram 'portable/Test.rg_x/rg.exe'; Set-TestPath managers, windows
            $alone = foreach ($name in $script:Db.Keys | Sort-Object) { Get-TestAll $name | ConvertTo-Json -Depth 5 }
            $together = foreach ($one in Get-DFInstallation -Tool @($script:Db.Keys | Sort-Object | ForEach-Object { $script:Db[$_] }) -Lookup (New-DFInventoryLookup -ToolDb $script:Db)) { $one | ConvertTo-Json -Depth 5 }
            $together | Should -Be $alone
        }
        It 'starts nothing, and loads nothing' {
            foreach ($command in 'Invoke-DFNativeCommand', 'Invoke-DFManagerCommand', 'Invoke-DFFolderCheck', 'Get-DFManagerInstalled') { Mock $command { throw "started something: $command" } }
            $null = New-TestProgram 'apps/jq/current/jq.exe'
            { Get-DFInstallation -Tool @($script:Db.Values) -Lookup (New-DFInventoryLookup -ToolDb $script:Db) } | Should -Not -Throw
        }
    }

    Context 'the status''s "Installed" comes from the same answer' {
        It 'yes exactly when there is an installation that is certainly the tool''s' {
            $cases = @(
                @{ File = @(); Installed = $null }                        # crate isn't loaded in this shell, and may have put it elsewhere
                @{ File = 'windows/jq.exe'; Installed = $true }
                @{ File = 'apps/jq/current/jq.exe'; Installed = $true }   # not on PATH
                @{ File = 'crate/bin/jq.exe'; Installed = $true }         # not on PATH
            )
            foreach ($case in $cases) {
                Initialize-TestPc; foreach ($file in $case.File) { $null = New-TestProgram $file }; Set-TestPath managers, windows
                $lookup = New-DFInventoryLookup -ToolDb $script:Db
                $presence = Get-DFToolInventory -Tool $script:Db.jq -ToolDb $script:Db -Lookup $lookup
                "$($case.File): $($presence.Installed)" | Should -Be "$($case.File): $($case.Installed)"
                [bool]@((Get-DFInstallation -Tool $script:Db.jq -Lookup $lookup).Installations) | Should -Be ([bool]$case.Installed)
            }
        }
        It 'one that only its package manager''s folder shows: installed, and this shell can''t find it' {
            $null = New-TestProgram 'apps/jq/current/jq.exe'; Set-TestPath managers
            $presence = Get-DFToolInventory -Tool $script:Db.jq -ToolDb $script:Db
            "$($presence.Installed) $($presence.Available) $($presence.Because)" | Should -Be 'True False Hidden'
            $presence.Why | Should -Be "this shell can't find it, because its folder isn't on PATH"
        }
        It 'one in a folder that was added to PATH after this shell was opened: a new shell finds it' {
            $null = New-TestProgram 'new/jq.exe'; Set-TestPath managers; $script:DFTestRegistryPath = Join-Path $script:Pc 'new'
            $presence = Get-DFToolInventory -Tool $script:Db.jq -ToolDb $script:Db
            "$($presence.Installed) $($presence.Available) $($presence.Because)" | Should -Be 'True False NewShell'
            $presence.Why | Should -Match 'a new shell finds it'
        }
    }

    Context 'one that only its package manager''s folder shows is installed, and nothing but the status counts on it' {
        It 'adopting says what to do instead of guessing' {
            $null = New-TestProgram 'crate/bin/jq.exe'; Set-TestPath managers
            $found = (Get-DFToolPresence -Name jq -ToolDb $script:Db).jq
            "$($found.Kind): $($found.Why). $($found.Advice)" | Should -Be "Unknown: this shell can't find it, because crate isn't loaded. Register-DFTool crate, then try again"
            Initialize-TestPc; $null = New-TestProgram 'apps/jq/current/jq.exe'; Set-TestPath managers
            (Get-DFToolPresence -Name jq -ToolDb $script:Db).jq.Kind | Should -Be 'Problem'
            Initialize-TestPc; $null = New-TestProgram 'new/jq.exe'; Set-TestPath managers; $script:DFTestRegistryPath = Join-Path $script:Pc 'new'
            (Get-DFToolPresence -Name jq -ToolDb $script:Db).jq.Advice | Should -Be 'open a new shell, then try again'
        }
        It 'the status doesn''t offer to adopt it' {
            Mock Import-DFToolDb { $script:Db }
            foreach ($place in 'crate/bin', 'apps/jq/current') {
                Initialize-TestPc; $null = New-TestProgram "$place/jq.exe"; Set-TestPath managers
                $row = Get-DFToolStatus jq
                "$($row.Installed) $($row.Available)" | Should -Be 'True False'
                $row.Detail | Should -Match "this shell can't find it, because"
                $row.Detail | Should -Not -Match 'adopt'
                @(Get-DFToolStatus -Adoptable -WarningAction Ignore | Where-Object Name -eq 'jq').Count | Should -Be 0
            }
        }
        It 'an install doesn''t take that package manager as one that has to load' {
            $null = New-TestProgram 'crate/bin/jq.exe'; Set-TestPath managers
            @(Get-DFFoundManager -Tool $script:Db.jq -Finder (New-DFManagerFinder -ToolDb $script:Db)).Count | Should -Be 0
            Set-TestPath managers, crate/bin
            Get-DFFoundManager -Tool $script:Db.jq -Finder (New-DFManagerFinder -ToolDb $script:Db) | Should -Be 'crate'
        }
        It 'an uninstall goes by what a shell finds' {
            $null = New-TestProgram 'apps/jq/current/jq.exe'; $null = New-TestProgram 'windows/jq.exe'; Set-TestPath managers, windows
            @((Get-DFInstallationHere -Tool $script:Db.jq -Lookup (New-DFInventoryLookup -ToolDb $script:Db)).Copies).Count | Should -Be 1
        }
    }
}
