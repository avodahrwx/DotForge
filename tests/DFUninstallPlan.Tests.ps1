#Requires -Version 7.2
# What an uninstall would take: which package, which installation, and what else it touches. Real files in a test folder, and stand-ins for the package managers.
Set-StrictMode -Version Latest
BeforeAll {
    . "$PSScriptRoot/TestSupport.ps1"
    foreach ($f in Get-DFTestModuleFile) { . $f }

    function New-TestProgram([string]$Path) { $file = Join-Path $script:Pc $Path; $null = [IO.Directory]::CreateDirectory((Split-Path $file)); [IO.File]::WriteAllText($file, "program $Path"); ConvertTo-DFPath $file }
    function Get-TestHome([string]$Path) { Format-DFHomePath (ConvertTo-DFPath (Join-Path $script:Pc $Path)) }
    # An empty PC with five package managers and one tool.
    function Initialize-TestPc {
        $script:SavedPath = $Env:Path; $script:SavedModules = $Env:PSModulePath
        Get-ChildItem $TestDrive -Recurse -Force -Attributes ReparsePoint -ErrorAction Ignore | ForEach-Object { $_.Delete() }
        Remove-Item (Join-Path $TestDrive '*') -Recurse -Force -ErrorAction Ignore
        Set-DFTestXdg; Reset-DFTestSession; Set-DFTestConfig @{}
        $script:Pc = Join-Path $TestDrive 'pc'; $null = New-Item -ItemType Directory $script:Pc
        $script:Listed = @{ store = @{}; wing = @{}; crate = @{}; gallery = @{} }
        $script:Db = @{}
        # A folder for each package; ordinary installers; one folder for all its programs; modules; a version manager.
        Add-TestTool '{ "name": "store", "executable": "store.exe", "packages": {}, "installs": { "from": "store", "install": ["store", "install", "{id}"], "remove": ["store", "uninstall", "{id}"], "list": "Get-StoreList", "putsIn": ["PC/apps/{id}"], "feeds": { "list": ["store", "feeds"], "add": ["store", "add", "{name}"], "id": "{feed}/{id}" } } }'
        Add-TestTool '{ "name": "wing", "executable": "wing.exe", "packages": {}, "installs": { "from": "wing", "install": ["wing", "install", "{id}"], "remove": ["wing", "uninstall", "--id", "{id}"], "list": "Get-WingList", "putsIn": ["PC/portable/{id}_*"] } }'
        Add-TestTool '{ "name": "crate", "executable": "crate.exe", "packages": {}, "installs": { "from": "crates", "install": ["crate", "install", "{id}"], "remove": ["crate", "uninstall", "{id}"], "list": "Get-CrateList", "putsIn": ["PC/crate/bin"], "foundAfterLoad": true } }'
        Add-TestTool '{ "name": "gallery", "executable": "gallery.exe", "packages": {}, "installs": { "from": "psgallery", "install": ["gallery", "{id}"], "remove": ["gallery", "remove", "{id}"], "list": "Get-GalleryList", "putsIn": ["PC/mine/Modules/{id}"] } }'
        Add-TestTool '{ "name": "vers", "executable": "vers.exe", "packages": {}, "installs": { "from": "vers", "install": ["vers", "{id}"], "putsIn": ["PC/versions"], "foundAfterLoad": true } }'
        Add-TestTool '{ "name": "jq", "executable": "jq.exe", "packages": { "store": "jq", "wing": "Test.jq", "crates": "jq-rs" } }'
        foreach ($name in 'store', 'wing', 'crate', 'gallery', 'vers') { $null = New-TestProgram "managers/$name.exe" }
        Set-TestPath managers, apps/jq/current, windows
        $null = New-Item -ItemType Directory (Join-Path $script:Pc 'windows')
    }
    # Folders this shell looks in, in that order.
    function Set-TestPath([string[]]$Folder) { $Env:Path = @($Folder | ForEach-Object { Join-Path $script:Pc $_ }) -join [IO.Path]::PathSeparator }
    function Add-TestTool([string]$Json) { $record = ConvertTo-DFToolRecord ($Json.Replace('PC', $script:Pc.Replace('\', '/')) | ConvertFrom-Json); $script:Db[$record.name] = $record }
    function Set-TestEntry([string]$Name, [hashtable]$Field) { Update-DFMachineRecord { param([hashtable]$Tools) $entry = [ordered]@{}; foreach ($key in $Field.Keys) { $entry[$key] = $Field[$key] }; $Tools[$Name] = $entry } }
    # What each package manager lists: manager -> id -> version.
    function Get-TestListed([string]$Manager) { foreach ($id in $script:Listed[$Manager].Keys) { [pscustomobject]@{ Id = $id; Installed = $script:Listed[$Manager][$id]; Available = $null } } }
    function Get-StoreList { Get-TestListed store }
    function Get-WingList { Get-TestListed wing }
    function Get-CrateList { Get-TestListed crate }
    function Get-GalleryList { Get-TestListed gallery }
    function Get-TestPlan([string]$Name = 'jq') { Get-DFUninstallPlan -Tool $script:Db[$Name] -Lookup (New-DFUninstallLookup -ToolDb $script:Db) -Cache @{} }
    function Get-TestAnswer([string]$Name = 'jq', [string]$For = 'Remove') { $answer = Get-DFUninstallAnswer -Plan (Get-TestPlan $Name) -For $For; "$(if ($answer.Go) { 'goes' } else { 'stays' }): $($answer.Text)" }
    function Get-TestLines([string[]]$Name = 'jq') { @(Write-DFUninstallPlan -Plan @($Name | ForEach-Object { Get-TestPlan $_ }) 6>&1 | ForEach-Object { "$_".TrimEnd() }) }
}

Describe 'What an uninstall takes' -Skip:(-not $IsWindows) {
    BeforeEach {
        Initialize-TestPc
        Mock Import-DFManagerOps { }
        Mock Get-DFRegistryPath { '' }
    }
    AfterEach { $Env:Path = $script:SavedPath; $Env:PSModulePath = $script:SavedModules; Set-DFTestConfig $null; Restore-DFTestXdg }

    Context 'each row of the table' {
        It 'certain: the program is in the package''s own folder' {
            $null = New-TestProgram 'apps/jq/current/jq.exe'; $script:Listed.store.jq = '1.8.2'
            $plan = Get-TestPlan
            "$($plan.State) $($plan.Others.Count)" | Should -Be 'Certain 0'
            Get-TestAnswer | Should -Be 'goes: '
            Get-TestLines | Should -Be '', 'DotForge: uninstall', '', "  jq   store   jq 1.8.2   $(Get-TestHome 'apps/jq/current/jq.exe')", ''
        }
        It 'certain, and another one stays: both are named, with the one in use' {
            $null = New-TestProgram 'apps/jq/current/jq.exe'; $null = New-TestProgram 'windows/jq.exe'; $script:Listed.store.jq = '1.8.2'
            Set-TestPath managers, windows, apps/jq/current
            Get-TestAnswer | Should -Be 'goes: '
            Get-TestLines | Should -Be @(
                '', 'DotForge: uninstall', ''
                '  jq'
                '    Package manager   store'
                '    Package           jq 1.8.2'
                "    Installation      $(Get-TestHome 'apps/jq/current/jq.exe')"
                "    In use            $(Get-TestHome 'windows/jq.exe')"
                ''
                "  $(Get-TestHome 'windows/jq.exe') stays"
                ''
            )
        }
        It 'certain: in the folder the package manager puts all its programs in' {
            $null = New-TestProgram 'crate/bin/jq.exe'; $script:Listed.crate['jq-rs'] = '2.0.0'; Set-TestPath managers, crate/bin
            (Get-TestPlan).State | Should -Be 'Certain'
        }
        It 'certain: it''s the file DotForge noted when it installed this package, and it hasn''t changed. Nothing else makes a note count' {
            $file = New-TestProgram 'windows/jq.exe'; $script:Listed.wing['Test.jq'] = '1.8'
            $note = @{ path = $file; stamp = Get-DFFileStamp -Path $file }
            foreach ($case in @(
                    @{ Field = @{ source = 'wing'; package = @{ id = 'Test.jq' }; program = $note }; State = 'Certain' }
                    @{ Field = @{ source = 'wing'; package = @{ id = 'Test.jq' }; program = @{ path = $file; stamp = 'older' } }; State = 'One' }
                    @{ Field = @{ source = 'wing'; package = @{ id = 'Other.jq' }; program = $note }; State = 'One' }
                    @{ Field = @{ source = 'wing'; program = $note }; State = 'One' }
                    @{ Field = @{ program = $note }; State = 'One' }
                )) { Set-TestEntry jq $case.Field; (Get-TestPlan).State | Should -Be $case.State -Because ($case.Field | ConvertTo-Json -Compress) }
        }
        It 'one program that nothing connects to the package: Remove goes on and says what isn''t known, Prune keeps it' {
            $null = New-TestProgram 'windows/jq.exe'; $script:Listed.wing['Test.jq'] = '1.8'
            $text = "wing doesn't say where it put this. The only jq here is $(Get-TestHome 'windows/jq.exe')"
            Get-TestAnswer | Should -Be "goes: $text"
            Get-TestAnswer -For Prune | Should -BeLike "stays: wing doesn't say where it put this*"
            Get-TestLines | Should -Contain "       $text"
        }
        It 'no program at all: Remove goes on and says so, Prune keeps it' {
            $script:Listed.wing['Test.jq'] = '1.8'
            Get-TestAnswer | Should -Be 'goes: No jq was found on this PC. Uninstalling removes what wing still has of it'
            Get-TestAnswer -For Prune | Should -BeLike 'stays: No jq was found on this PC*'
        }
        It 'a program that may be on a drive that can''t be reached isn''t "none"' {
            $script:Listed.wing['Test.jq'] = '1.8'
            $free = 'QRSTUVWXYZ'.ToCharArray() | Where-Object { -not (Test-Path -LiteralPath "${_}:\") } | Select-Object -First 1
            Set-TestEntry jq @{ programFolder = "${free}:\tools" }
            Get-TestAnswer | Should -Be "goes: No jq was found. It may be on ${free}:\, which can't be reached right now"
            Get-TestAnswer -For Prune | Should -BeLike 'stays: *'
        }
        It 'the program lies in another package''s folder: both stop' -ForEach @(@{ For = 'Remove' }, @{ For = 'Prune' }) {
            $null = New-TestProgram 'apps/jq/current/jq.exe'; $script:Listed.wing['Test.jq'] = '1.8'
            Get-TestAnswer -For $For | Should -Be "stays: wing lists Test.jq 1.8, and the jq here is store's (jq)"
        }
        It 'several, and no way to tell: both stop, and name them' -ForEach @(@{ For = 'Remove' }, @{ For = 'Prune' }) {
            $null = New-TestProgram 'windows/jq.exe'; $null = New-TestProgram 'tools/jq.exe'; $script:Listed.wing['Test.jq'] = '1.8'
            Set-TestPath managers, windows, tools
            Get-TestAnswer -For $For | Should -Be "stays: wing lists Test.jq 1.8, and there are 2 installations of jq here. DotForge can't tell which one that is"
            (Get-TestPlan).Here | Should -HaveCount 2
        }
        It 'leaving out the one that is another package''s would be a guess' {
            $null = New-TestProgram 'windows/jq.exe'; $null = New-TestProgram 'apps/jq/current/jq.exe'; $script:Listed.wing['Test.jq'] = '1.8'
            (Get-TestPlan).State | Should -Be 'Several'
        }
        It 'several packages for one program: both stop, and name them' -ForEach @(@{ For = 'Remove' }, @{ For = 'Prune' }) {
            Add-TestTool '{ "name": "gpg", "executable": "gpg.exe", "packages": { "wing": { "id": "Test.Suite", "overlaps": ["Test.Gpg"] } } }'
            $null = New-TestProgram 'windows/gpg.exe'; $script:Listed.wing['Test.Suite'] = '5.0'; $script:Listed.wing['Test.Gpg'] = '2.4'
            Get-TestAnswer gpg -For $For | Should -Be "stays: wing lists Test.Suite 5.0 and Test.Gpg 2.4 for the same gpg, and DotForge can't tell what uninstalling one does to the other"
            $script:Listed.wing.Remove('Test.Gpg')
            (Get-TestPlan gpg).State | Should -Be 'One'
        }
        It 'two package managers list it, and there is one program that could be either''s' {
            $null = New-TestProgram 'windows/jq.exe'; $script:Listed.wing['Test.jq'] = '1.8'; $script:Listed.crate['jq-rs'] = '2.0.0'
            Get-TestAnswer | Should -Be "stays: crate lists jq-rs 2.0.0 and wing lists Test.jq 1.8 for the same jq, and DotForge can't tell what uninstalling one does to the other"
        }
    }

    It 'a package manager whose list fails is no "no": an uncertain one stops then, a certain one doesn''t' {
        $null = New-TestProgram 'windows/jq.exe'; $script:Listed.wing['Test.jq'] = '1.8'
        Mock Get-CrateList { throw 'broken' }
        foreach ($for in 'Remove', 'Prune') { Get-TestAnswer -For $for | Should -Be "stays: wing lists Test.jq 1.8, and crate couldn't say what it installed. DotForge can't tell whose jq this is" }
        $null = New-TestProgram 'portable/Test.jq_x/jq.exe'; Set-TestPath managers, portable/Test.jq_x
        Get-TestAnswer | Should -Be 'goes: '
    }
    It 'Prune only takes the package DotForge noted' {
        $null = New-TestProgram 'apps/jq/current/jq.exe'; $script:Listed.store.jq = '1.8.2'
        Get-TestAnswer -For Prune | Should -Be "stays: store lists jq 1.8.2, and DotForge didn't note that it installed that"
        Set-TestEntry jq @{ source = 'store'; package = @{ id = 'jq' } }
        Get-TestAnswer -For Prune | Should -Be 'goes: '
        Set-TestEntry jq @{ source = 'store'; package = @{ id = 'jq'; feed = 'extras' } }
        Mock Get-StoreList { [pscustomobject]@{ Id = 'jq'; Installed = '1.8.2'; Available = $null; Feed = 'main' } }
        Get-TestAnswer -For Prune | Should -BeLike 'stays: *'
    }
    It 'finds a program in a folder of its manager that this shell doesn''t look in' {
        $file = New-TestProgram 'crate/bin/jq.exe'; $script:Listed.crate['jq-rs'] = '2.0.0'
        $plan = Get-TestPlan
        "$($plan.State) $($plan.Program)" | Should -Be "Certain $file"
    }
    It 'shows where a program really is when this shell finds it through a link of its own' {
        $file = New-TestProgram 'crate/bin/jq.exe'; $script:Listed.crate['jq-rs'] = '2.0.0'
        $null = New-Item -ItemType Junction -Path (Join-Path $script:Pc 'shell1') -Target (Join-Path $script:Pc 'crate/bin')
        Set-TestPath managers, shell1
        $plan = Get-TestPlan
        "$($plan.State) $($plan.Program) $($plan.InUse)" | Should -Be "Certain $file $file"
        # Another shell has another link.
        Set-TestPath managers, crate/bin
        Compare-DFUninstallPlan -Seen $plan -Now (Get-TestPlan) | Should -BeNullOrEmpty
    }
    It 'finds a program in the package''s folder that this shell doesn''t look in' {
        $file = New-TestProgram 'portable/Test.jq_store_x1/bin/jq.exe'; $null = New-TestProgram 'apps/jq/current/jq.exe'; $script:Listed.wing['Test.jq'] = '1.8'
        $plan = Get-TestPlan
        "$($plan.State) $($plan.Program)" | Should -Be "Certain $file"
        $plan.Others | Should -Be (ConvertTo-DFPath (Join-Path $script:Pc 'apps/jq/current/jq.exe'))
    }
    It 'takes several files in one package''s folder for one installation' {
        $null = New-TestProgram 'apps/jq/current/jq.exe'; $null = New-TestProgram 'apps/jq/current/bin/jq.exe'; $script:Listed.store.jq = '1.8.2'
        Set-TestPath managers, apps/jq/current, apps/jq/current/bin
        $plan = Get-TestPlan
        "$($plan.State) $($plan.Others.Count)" | Should -Be 'Certain 0'
    }
    It 'follows links to the real folder' {
        $null = New-TestProgram 'real/apps/jq/1.8.2/jq.exe'; $script:Listed.store.jq = '1.8.2'
        $null = New-Item -ItemType Junction -Path (Join-Path $script:Pc 'apps') -Target (Join-Path $script:Pc 'real/apps')
        $null = New-Item -ItemType Junction -Path (Join-Path $script:Pc 'real/apps/jq/current') -Target (Join-Path $script:Pc 'real/apps/jq/1.8.2')
        (Get-TestPlan).State | Should -Be 'Certain'
    }
    It 'a PowerShell module in two folders: the one in the package manager''s folder goes, with its versions' {
        Add-TestTool '{ "name": "Mod", "executable": "Mod", "type": "module", "packages": { "psgallery": "Mod" } }'
        foreach ($file in 'mine/Modules/Mod/1.0/Mod.psd1', 'mine/Modules/Mod/2.1/Mod.psd1', 'all/Modules/Mod/3.0/Mod.psd1') { $null = New-TestProgram $file }
        $Env:PSModulePath = @('all/Modules', 'mine/Modules' | ForEach-Object { Join-Path $script:Pc $_ }) -join [IO.Path]::PathSeparator
        $script:Listed.gallery.Mod = '2.1'
        $plan = Get-TestPlan Mod
        "$($plan.State) $($plan.Program)" | Should -Be "Certain $(ConvertTo-DFPath (Join-Path $script:Pc 'mine/Modules/Mod'))"
        $lines = Get-TestLines Mod
        $lines | Should -Contain "    Installation      $(Get-TestHome 'mine/Modules/Mod') (versions 2.1 and 1.0)"
        $lines | Should -Contain "  $(Get-TestHome 'all/Modules/Mod') stays"
    }
    It 'a version manager that can''t list what it installed: only when the program is in its folder' {
        Add-TestTool '{ "name": "node", "executable": "node.exe", "packages": { "vers": "--lts" } }'
        $null = New-TestProgram 'versions/v22/node.exe'; Set-TestPath managers, versions/v22
        (Get-TestPlan node).State | Should -Be 'Certain'
        Get-TestAnswer node | Should -Be 'stays: DotForge has no command to uninstall with vers. Uninstall it there'
        Remove-Item (Join-Path $script:Pc 'versions') -Recurse; $null = New-TestProgram 'windows/node.exe'; Set-TestPath managers, windows
        foreach ($for in 'Remove', 'Prune') { Get-TestAnswer node -For $for | Should -Be "stays: vers can't say what it installed, and the node here isn't in its folder" }
    }
    It 'starts no program and changes nothing' {
        $null = New-TestProgram 'apps/jq/current/jq.exe'; $script:Listed.store.jq = '1.8.2'
        Mock Invoke-DFNativeCommand { throw 'started' }; Mock Invoke-DFManagerCommand { throw 'started' }
        $null = Get-TestLines
        Test-Path (Get-DFMachineRecordPath) | Should -BeFalse
    }
    It 'lines several tools up, and only uses more lines where it has to' {
        Add-TestTool '{ "name": "ripgrep", "executable": "rg.exe", "packages": { "store": "ripgrep" } }'
        $null = New-TestProgram 'apps/jq/current/jq.exe'; $null = New-TestProgram 'apps/ripgrep/current/rg.exe'
        $script:Listed.store.jq = '1.8.2'; $script:Listed.store.ripgrep = '15'
        Set-TestPath managers, apps/jq/current, apps/ripgrep/current
        Get-TestLines jq, ripgrep | Should -Be '', 'DotForge: uninstall', '', "  jq        store   jq 1.8.2     $(Get-TestHome 'apps/jq/current/jq.exe')", "  ripgrep   store   ripgrep 15   $(Get-TestHome 'apps/ripgrep/current/rg.exe')", ''
    }

    Context 'right before it''s uninstalled' {
        BeforeEach {
            $null = New-TestProgram 'apps/jq/current/jq.exe'; $null = New-TestProgram 'windows/jq.exe'; $script:Listed.store.jq = '1.8.2'
            $script:Seen = Get-TestPlan
            function Get-TestChange { Compare-DFUninstallPlan -Seen $script:Seen -Now (Get-TestPlan) }
        }
        It 'says nothing when all is as you saw it' { Get-TestChange | Should -BeNullOrEmpty }
        It 'says what changed: <What>' -ForEach @(
            @{ What = 'the version'; Do = { $script:Listed.store.jq = '1.9' }; Text = "when you agreed it was store's jq 1.8.2, and now it's 1.9" }
            @{ What = 'the package manager'; Do = { $script:Listed.store.Remove('jq'); $script:Listed.wing['Test.jq'] = '1.8' }; Text = "when you agreed it was store's jq 1.8.2, and now it's wing's Test.jq 1.8" }
            @{ What = 'nothing lists it any more'; Do = { $script:Listed.store.Remove('jq') }; Text = "when you agreed it was store's jq 1.8.2, and now no package manager lists it" }
            @{ What = 'the program'; Do = { Remove-Item (Join-Path $script:Pc 'apps') -Recurse }; Text = 'the program it was about is gone or in another place' }
            @{ What = 'the other installations'; Do = { Remove-Item (Join-Path $script:Pc 'windows/jq.exe') }; Text = 'the other installations of jq have changed' }
        ) { & $Do; Get-TestChange | Should -Be $Text }
        It 'the feed' {
            $script:Seen.Found.Feed = 'extras'
            Get-TestChange | Should -Be "when you agreed it was store's jq 1.8.2 from extras, and now it's store's jq 1.8.2"
        }
    }

    It 'a folder for each package doesn''t make its manager load along with the program' {
        $null = New-TestProgram 'apps/jq/current/jq.exe'
        @(Get-DFFoundManager -Tool $script:Db.jq -Finder (New-DFManagerFinder -ToolDb $script:Db)) | Should -BeNullOrEmpty
    }
}

Describe 'Uninstalling what the plan says' -Skip:(-not $IsWindows) {
    BeforeEach {
        Initialize-TestPc
        Add-TestTool '{ "name": "rg", "executable": "rg.exe", "packages": { "store": "rg" } }'
        Add-TestTool '{ "name": "plug", "executable": "plug.exe", "requires": ["jq"], "packages": { "store": "plug", "wing": "Test.plug" } }'
        foreach ($name in 'jq', 'rg') { $null = New-TestProgram "apps/$name/current/$name.exe"; $script:Listed.store[$name] = '1.0' }
        $null = New-TestProgram 'windows/jq.exe'
        Set-TestPath managers, windows, apps/jq/current, apps/rg/current, apps/plug/current, other
        $script:Ran = [System.Collections.Generic.List[string]]::new()
        $script:Shown = [System.Collections.Generic.List[string]]::new()
        $script:Then = @{}   # package -> what else happens while its manager uninstalls it
        Mock Import-DFManagerOps { }
        Mock Get-DFRegistryPath { '' }
        Mock Import-DFToolDb { $script:Db }
        Mock Write-Host { $script:Shown.Add([string]$Object) }
        # A package manager that uninstalls what it lists.
        Mock Invoke-DFManagerCommand {
            $script:Ran.Add($Argv -join ' ')
            $id = $Argv[-1]; $manager = $Argv[0]
            $script:Listed[$manager].Remove($id)
            $folder = Join-Path $script:Pc "apps/$id"
            if ($manager -eq 'store' -and (Test-Path $folder)) { [IO.Directory]::Delete($folder, $true) }
            if ($script:Then[$id]) { & $script:Then[$id] }
            [pscustomobject]@{ ExitCode = 0; Output = '' }
        }
        function Remove-Test([string[]]$Name, [hashtable]$With = @{}) { @(Remove-DFTool -Name $Name -Confirm:$false @With | ForEach-Object { "$($_.Tool) $($_.Result)$(if ($_.Result -ne 'Removed') { ": $($_.Detail)" })" }) }
    }
    AfterEach { $Env:Path = $script:SavedPath; $Env:PSModulePath = $script:SavedModules; Set-DFTestConfig $null; Restore-DFTestXdg }

    It 'shows the package, the installation and what stays, and only that one goes' {
        Remove-Test jq | Should -Be 'jq Removed'
        $script:Shown | Should -Contain '    Package           jq 1.0'
        $script:Shown | Should -Contain "    In use            $(Get-TestHome 'windows/jq.exe')"
        $script:Ran | Should -Be 'store uninstall jq'
        Join-Path $script:Pc 'windows/jq.exe' | Should -Exist
    }
    It 'shows the same with -WhatIf, and runs nothing' {
        Remove-Test jq @{ WhatIf = $true } | Should -BeNullOrEmpty
        $script:Shown | Should -Contain "    Installation      $(Get-TestHome 'apps/jq/current/jq.exe')"
        $script:Ran | Should -BeNullOrEmpty
    }
    It 'stops when it can''t tell, also with -Force: names both and the command, and the others go' {
        $script:Listed.store.Remove('jq'); $script:Listed.wing['Test.jq'] = '1.8'; $null = New-TestProgram 'other/jq.exe'; Remove-Item (Join-Path $script:Pc 'apps/jq') -Recurse
        $text = "wing lists Test.jq 1.8, and there are 2 installations of jq here. DotForge can't tell which one that is"
        Remove-Test jq @{ Force = $true } | Should -Be "jq Refused: $text"
        $script:Shown | Should -Be "jq wasn't uninstalled: $text.", "  $(Get-TestHome 'windows/jq.exe')", "  $(Get-TestHome 'other/jq.exe')", "To uninstall wing's Test.jq yourself: wing uninstall --id Test.jq"
        $script:Ran | Should -BeNullOrEmpty
        Remove-Test jq, rg | Should -Be "jq Refused: $text", 'rg Removed'
    }
    It 'asks nothing when nothing can go' {
        $script:Listed.store.Remove('jq')
        Remove-Test jq @{ WhatIf = $true } | Should -BeLike 'jq NotInstalled: *'
        $script:Shown | Should -BeNullOrEmpty
    }
    It 'stops a tool that isn''t as you saw it any more, and the others go' {
        $script:Then.rg = { $script:Listed.store.jq = '1.1' }
        Remove-Test rg, jq | Should -Be 'rg Removed', "jq Refused: when you agreed it was store's jq 1.0, and now it's 1.1"
        $script:Shown | Should -Contain "jq wasn't uninstalled: when you agreed it was store's jq 1.0, and now it's 1.1. Nothing was changed."
        $script:Shown | Should -Contain 'To look again: Remove-DFTool jq'
        $script:Ran | Should -Be 'store uninstall rg'
    }
    It 'doesn''t stop for an installation that an earlier uninstall of this run took along' {
        $script:Then.rg = { Remove-Item (Join-Path $script:Pc 'windows/jq.exe') }
        Remove-Test rg, jq | Should -Be 'rg Removed', 'jq Removed'
    }
    It 'keeps a tool when one that needs it stays: <Case>' -ForEach @(
        @{ Case = 'known before the question'; Late = $false; Text = 'plug needs it, and stays' }
        @{ Case = 'found out right before'; Late = $true; Text = "plug needs it, and wasn't uninstalled" }
    ) {
        $script:Listed.store.plug = '1'; $null = New-TestProgram 'apps/plug/current/plug.exe'
        if ($Late) { Mock Write-DFUninstallPlan { $script:Listed.store.plug = '2' } }
        else { $script:Listed.store.Remove('plug'); $script:Listed.wing['Test.plug'] = '1' }
        $rows = Remove-Test jq, plug
        $rows | Should -Contain "jq Refused: $Text"
        $rows | Should -HaveCount 2
        $script:Ran | Should -BeNullOrEmpty
        if (-not $Late) { Remove-Test jq, plug @{ Force = $true } | Should -Contain 'jq Removed' }
    }
    It 'takes a package of two tools as a whole or not at all' {
        Add-TestTool '{ "name": "client", "executable": "client.exe", "packages": { "store": "pair" } }'
        Add-TestTool '{ "name": "server", "executable": "server.exe", "packages": { "store": "pair" } }'
        $script:Listed.store.pair = '1'; $null = New-TestProgram 'apps/pair/client.exe'; $null = New-TestProgram 'windows/server.exe'; $null = New-TestProgram 'other/server.exe'
        Set-TestPath managers, windows, apps/pair, other
        $rows = Remove-Test client, server
        $rows | Should -Contain "client Refused: it's in the same package as server, which stays"
        $script:Ran | Should -BeNullOrEmpty
        $null = New-TestProgram 'apps/pair/server.exe'
        Remove-Test client, server | Should -Be 'client Removed', 'server Removed'
        $script:Ran | Should -Be 'store uninstall pair'
    }
    It 'goes on with one whose installation isn''t known, after saying so' {
        $script:Listed.store.Remove('jq'); $script:Listed.wing['Test.jq'] = '1.8'; Remove-Item (Join-Path $script:Pc 'apps/jq') -Recurse
        Remove-Test jq | Should -Be 'jq Removed'
        ($script:Shown -join "`n") | Should -Match "wing doesn't say where it put this\. The only jq here is"
        $script:Ran | Should -Be 'wing uninstall --id Test.jq'
    }
}

Describe 'The records the plan reads' {
    BeforeAll { $script:Real = Import-DFToolDb }
    It 'the package managers with a folder for each package say so' {
        foreach ($name in 'scoop', 'winget', 'choco', 'psresource') { @($script:Real[$name].installs.putsIn) -like '*{id}*' | Should -Not -BeNullOrEmpty -Because $name; $script:Real[$name].installs.foundAfterLoad | Should -BeFalse }
    }
    It 'gnupg names the package that overlaps' { (Get-DFPackageRef $script:Real.gnupg.packages.winget).Overlaps | Should -Be 'GnuPG.GnuPG' }
    It 'the schema checks overlaps' {
        $make = { param($Value) @{ name = 't'; executable = 't.exe'; packages = @{ winget = @{ id = 'a'; overlaps = $Value } } } | ConvertTo-Json -Depth 6 | ConvertFrom-Json }
        (Test-DFToolSchema -Tool (& $make @('b'))).Errors | Should -BeNullOrEmpty
        foreach ($bad in 'b', @(1), @('')) { (Test-DFToolSchema -Tool (& $make $bad)).Errors | Should -Match 'packages\.winget\.overlaps must be a list of package ids' }
    }
}
