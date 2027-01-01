#Requires -Version 7.2
# What DotForge does with a tool after an uninstall, when another installation of it stays (docs/superpowers/specs/2027-01-01-install-notes-design.md, C6).
Set-StrictMode -Version Latest
BeforeAll {
    . "$PSScriptRoot/TestSupport.ps1"
    foreach ($f in Get-DFTestModuleFile) { . $f }
    . "$PSScriptRoot/UninstallSupport.ps1"

    # DotForge manages jq: it has a file, a link, a desktop variable and a git setting for it, and noted who installed it.
    function Set-TestManaged([hashtable]$Field = @{}) {
        $entry = @{
            state = 'ready'; requestedBy = 'manual'; locations = @{ JQ_HOME = @{ path = 'C:\cfg\jq'; how = 'variable' } }
            artifacts = @(@{ type = 'seed'; path = 'C:\cfg\jq\jqrc' }); gitRoles = @{ 'commit-signing' = @(@{ name = 'gpg.program'; was = '' }) }
        }
        foreach ($key in $Field.Keys) { $entry[$key] = $Field[$key] }
        Set-TestEntry jq $entry
    }
    function Get-TestEntry([string]$Name = 'jq') { (Get-DFMachineRecordState).Tools[$Name] }
    # The fields of the entry, without the ones that say how it was set up.
    function Get-TestNotes { @((Get-TestEntry).Keys | Where-Object { $_ -in 'source', 'package', 'program', 'needs', 'programFolder' } | Sort-Object) -join ' ' }
    $script:Installed = @{ source = 'store'; package = @{ id = 'jq' }; needs = @('store') }
}

Describe 'Another installation stays after an uninstall' -Skip:(-not $IsWindows) {
    BeforeEach {
        Start-TestUninstall
        $script:Undone = [System.Collections.Generic.List[string]]::new()
        Mock Remove-DFToolLinkSet { $script:Undone.Add('links') }
        Mock Undo-DFGitRole { $script:Undone.Add('git') }
        Mock Remove-DFDesktopEnvSet { $script:Undone.Add('desktop') }
        Mock Start-Sleep { }
        $script:Windows = Get-TestHome 'windows/jq.exe'; $script:Store = Get-TestHome 'apps/jq/current/jq.exe'
    }
    AfterEach { Stop-TestUninstall }

    Context 'the one in use is still here' {
        It 'keeps everything, and only forgets the one that went' {
            Set-TestManaged $script:Installed
            Remove-Test jq | Should -Be 'jq Removed'
            $script:Undone | Should -BeNullOrEmpty
            "$((Get-TestEntry).state) $((Get-TestEntry).requestedBy)" | Should -Be 'ready manual'
            (Get-TestEntry).locations.JQ_HOME.path | Should -Be 'C:\cfg\jq'
            (Get-TestEntry).artifacts | Should -HaveCount 1
            Get-TestNotes | Should -BeNullOrEmpty
            $script:Shown[-2..-1] | Should -Be "store uninstalled jq. The jq you use is still here: $script:Windows", 'DotForge goes on managing it, with the settings it has.'
        }
        It 'says before the question that the settings stay' {
            Set-TestManaged
            $null = Remove-Test jq @{ WhatIf = $true }
            $script:Shown | Should -Contain "  $script:Windows stays, and so do DotForge's settings for jq"
            ($script:Shown -join "`n") | Should -Not -Match 'git settings you had before it come back'
            (Get-TestEntry).state | Should -Be 'ready'
        }
        It 'keeps a note about another installation than the one that went' {
            Set-TestManaged @{ source = 'crates'; package = @{ id = 'jq-rs' }; needs = @('crate') }
            Remove-Test jq | Should -Be 'jq Removed'
            Get-TestNotes | Should -Be 'needs package source'
        }
        It 'forgets a note of an older DotForge, which has no package, when its package manager was the one' {
            Set-TestManaged @{ source = 'store' }
            $null = Remove-Test jq
            Get-TestNotes | Should -BeNullOrEmpty
        }
        It 'leaves what this shell says about it' {
            Set-TestManaged; $script:DFSessionStatus = @{ jq = New-DFToolStatus -Name jq -State Active -RequestedBy Tools }
            $null = Remove-Test jq
            $script:DFSessionStatus.jq.State | Should -Be 'Active'
        }
        It 'goes on managing a program that the package manager didn''t remove' {
            # It says it did, and the program isn't in its folder.
            $script:Listed.store.Remove('jq'); $script:Listed.wing['Test.jq'] = '1.8'; Remove-Item (Join-Path $script:Pc 'apps/jq') -Recurse
            Set-TestManaged @{ source = 'wing'; package = @{ id = 'Test.jq' } }
            Remove-Test jq | Should -Be 'jq Removed'
            (Get-TestEntry).state | Should -Be 'ready'
            Get-TestNotes | Should -BeNullOrEmpty
            $script:Shown[-2] | Should -Be "wing says it uninstalled Test.jq, and $script:Windows is still here."
        }
    }

    Context 'the one in use went, and another is here' {
        BeforeEach { Set-TestPath managers, apps/jq/current, windows, apps/rg/current }
        It 'keeps everything, and waits for you to adopt the other one' {
            Set-TestManaged $script:Installed
            $script:DFSessionStatus = @{ jq = New-DFToolStatus -Name jq -State Active -RequestedBy Tools }
            $row = Remove-DFTool jq -Confirm:$false
            "$($row.Result): $($row.Detail)" | Should -Be "Removed: another one is here. To use it: Initialize-DFTool jq"
            $script:Undone | Should -BeNullOrEmpty
            $entry = Get-TestEntry
            "$($entry.state) $($entry.requestedBy)" | Should -Be 'needs-adoption manual'
            $entry.locations.JQ_HOME.path | Should -Be 'C:\cfg\jq'
            Get-TestNotes | Should -BeNullOrEmpty
            $script:Shown[-3..-1] | Should -Be "store uninstalled jq. Another one is here: $script:Windows", 'DotForge kept its settings for jq, and new shells leave it out until you adopt this one:', '  Initialize-DFTool jq'
            $script:DFSessionStatus.jq.State | Should -Be 'NeedsAdoption'
            $script:DFSessionStatus.jq.RequestedBy | Should -Be 'Tools'
        }
        It 'says so before the question' {
            Set-TestManaged
            $null = Remove-Test jq @{ WhatIf = $true }
            $script:Shown | Should -Contain "  $script:Windows stays, and so do DotForge's settings for jq. New shells leave jq out until you adopt that one"
        }
        It 'counts as managed, and as neither set up nor missing' {
            Set-TestManaged; $null = Remove-Test jq
            Get-DFManagedTool | Should -Contain 'jq'
            (Get-DFRecordGroup)['managed'].Tools | Should -Contain 'jq'
            Get-DFSetUpTool | Should -Not -Contain 'jq'
            (Get-TestEntry).Keys | Should -Not -Contain 'problem'
        }
        It 'names all that stay' {
            $null = New-TestProgram 'other/jq.exe'; Set-TestPath managers, apps/jq/current, windows, other; Set-TestManaged; $null = Remove-Test jq
            $script:Shown[-3..-1] | Should -Be "store uninstalled jq. Others are here: $script:Windows and $(Get-TestHome 'other/jq.exe')", 'DotForge kept its settings for jq, and new shells leave it out until you adopt one of them:', '  Initialize-DFTool jq'
        }
        It 'so does one of which it isn''t known that it was in use' {
            Set-TestManaged; $script:Look = ${function:Get-DFInstallationHere}
            Mock Get-DFInstallationHere { $real = & $script:Look -Tool $Tool -Lookup $Lookup; $real.InUse = ''; $real }
            $null = Remove-Test jq
            (Get-TestEntry).state | Should -Be 'needs-adoption'
        }
        It 'forgets the folder of the one that went' {
            Set-TestManaged @{ programFolder = ConvertTo-DFPath (Join-Path $script:Pc 'apps/jq/current') }; $null = Remove-Test jq
            Get-TestNotes | Should -BeNullOrEmpty
        }
        It 'forgets the folder that only the one that went always used' {
            Set-TestManaged @{ choice = 'Fresh'; locations = @{ JQ_HOME = @{ path = 'C:\own'; how = 'program' } } }; $null = Remove-Test jq
            $entry = Get-TestEntry
            "$($entry.state) $($entry.choice)$($entry.locations)" | Should -Be 'needs-adoption '
        }
        It 'a tool whose setup had failed stays like that' {
            Set-TestManaged @{ state = 'not-set-up'; problem = @{ step = 'copy it'; reason = 'no space' } }; $null = Remove-Test jq
            (Get-TestEntry).state | Should -Be 'not-set-up'
        }
        It 'a tool you told DotForge to leave alone stays like that' {
            Set-TestManaged @{ state = 'skipped'; choice = 'Skip' }; $null = Remove-Test jq
            "$((Get-TestEntry).state) $((Get-TestEntry).choice)" | Should -Be 'skipped Skip'
        }
        It 'nothing is written about a tool DotForge doesn''t manage' {
            Remove-Test jq | Should -Be 'jq Removed'
            Get-TestEntry | Should -BeNullOrEmpty
            $script:Shown[-1] | Should -Be "store uninstalled jq. Another one is here: $script:Windows"
        }
    }

    Context 'none is here' {
        BeforeEach { Remove-Item (Join-Path $script:Pc 'windows/jq.exe') }
        It 'takes away what DotForge made, as before' {
            Set-TestManaged $script:Installed
            $null = Remove-Test jq
            $script:Undone | Should -Be 'links', 'git', 'desktop'
            (Get-TestEntry).Keys | Should -Not -Contain 'state'
        }
        It 'keeps the settings when one may be at a place nobody can look at' {
            $script:Listed.store.Remove('jq'); $script:Listed.wing['Test.jq'] = '1.8'; Remove-Item (Join-Path $script:Pc 'apps/jq') -Recurse
            $free = 'QRSTUVWXYZ'.ToCharArray() | Where-Object { -not (Test-Path -LiteralPath "${_}:\") } | Select-Object -First 1
            Set-TestManaged @{ programFolder = "${free}:\tools" }
            $null = Remove-Test jq
            $script:Undone | Should -BeNullOrEmpty
            "$((Get-TestEntry).state) $(Get-TestNotes)" | Should -Be 'needs-adoption programFolder'
            $script:Shown[-3] | Should -Be "wing uninstalled Test.jq. Another one may be here. It may be on ${free}:\, which can't be reached right now."
        }
        It 'keeps them when another package manager lists one this shell can''t find' {
            # crate isn't loaded, so its folder isn't on PATH here.
            $script:Listed.crate['jq-rs'] = '2.0.0'; Set-TestManaged $script:Installed
            $null = Remove-Test jq
            (Get-TestEntry).state | Should -Be 'needs-adoption'
            $script:Shown[-3] | Should -Be 'store uninstalled jq. Another one may be here. crate lists jq-rs 2.0.0.'
        }
        It 'keeps them when <Case>' -ForEach @(
            @{ Case = 'another package manager lists one, and every place was looked in'; Lists = { $null = New-TestProgram 'Program Files/jq/jq.exe'; $script:Listed.wing['Test.jq'] = '1.8' }; Why = 'wing lists Test.jq 1.8.' }
            @{ Case = 'another package manager can''t say what it installed'; Lists = { Mock Get-WingList { throw 'not now' } }; Why = "wing couldn't say what it installed." }
            @{ Case = 'one that isn''t loaded can''t either'; Lists = { $null = New-TestProgram 'crate/bin/jq.exe'; Mock Get-CrateList { throw 'not now' } }; Why = "crate couldn't say what it installed.*" }
        ) {
            Set-TestManaged $script:Installed; . $Lists
            Remove-Test jq | Should -Be 'jq Removed'
            $script:Undone | Should -BeNullOrEmpty
            (Get-TestEntry).state | Should -Be 'needs-adoption'
            $script:Shown -like "store uninstalled jq. Another one may be here. $Why" | Should -HaveCount 1
        }
        It 'doesn''t, when those package managers say they have none' {
            Set-TestManaged $script:Installed; $null = Remove-Test jq
            $script:Undone | Should -Contain 'links'
        }
    }

    It 'an uninstall that fails changes nothing it noted' {
        Set-TestManaged $script:Installed
        $before = Get-Content (Get-DFMachineRecordPath) -Raw
        Mock Invoke-DFManagerCommand { [pscustomobject]@{ ExitCode = 1; Output = 'no' } }
        Remove-Test jq | Should -BeLike 'jq Failed: *'
        Get-Content (Get-DFMachineRecordPath) -Raw | Should -Be $before
        $script:Undone | Should -BeNullOrEmpty
    }
    It 'waits for an uninstaller that goes on for a moment' {
        $script:Listed.store.Remove('jq'); $script:Listed.wing['Test.jq'] = '1.8'; Remove-Item (Join-Path $script:Pc 'apps/jq') -Recurse
        Set-TestManaged; $script:Waited = 0
        Mock Start-Sleep { if (++$script:Waited -eq 3) { Remove-Item (Join-Path $script:Pc 'windows/jq.exe') } }
        $null = Remove-Test jq
        $script:Waited | Should -Be 3
        $script:Undone | Should -Contain 'links'
        $script:Shown | Should -Contain "Waiting for wing's uninstaller to finish"
    }
    It 'keeps everything while the program is still there, also when this shell doesn''t find it' {
        # Its folder isn't in PATH, and it was adopted, so there is no note about its file.
        Remove-Item (Join-Path $script:Pc 'windows/jq.exe'); Remove-Item (Join-Path $script:Pc 'apps/jq') -Recurse; $script:Listed.store.Remove('jq')
        $file = New-TestProgram 'portable/Test.jq_x/jq.exe'; $script:Listed.wing['Test.jq'] = '1.7'
        Set-TestManaged
        Remove-Test jq | Should -Be 'jq Removed'
        $script:Undone | Should -BeNullOrEmpty
        (Get-TestEntry).state | Should -Be 'ready'
        $script:Shown | Should -Contain "wing says it uninstalled Test.jq, and $(Format-DFHomePath $file) is still here."
    }
    It 'never calls the one that should have gone another one' {
        Remove-Item (Join-Path $script:Pc 'windows/jq.exe')
        Mock Invoke-DFManagerCommand { $script:Ran.Add($Argv -join ' '); [pscustomobject]@{ ExitCode = 0; Output = '' } }
        $script:Look = ${function:Get-DFInstallationHere}
        Mock Get-DFInstallationHere { $real = & $script:Look -Tool $Tool -Lookup $Lookup; $real.InUse = ''; $real }
        Set-TestManaged $script:Installed
        $null = Remove-Test jq
        $script:Shown | Should -Contain "store says it uninstalled jq, and $script:Store is still here."
        (Get-TestEntry).state | Should -Be 'ready'
    }
    It 'doesn''t wait when the program is gone' { Set-TestManaged; $null = Remove-Test jq; Should -Invoke Start-Sleep -Times 0 -Exactly }
    It 'judges each tool by itself: <Name> first' -ForEach @(@{ Name = 'jq'; Names = 'jq', 'rg' }, @{ Name = 'rg'; Names = 'rg', 'jq' }) {
        # Both are only here for another tool, and only jq is here twice.
        Set-TestManaged @{ requestedBy = 'dependency' }; Set-TestEntry rg @{ state = 'ready'; requestedBy = 'dependency' }
        Remove-Test $Names | Should -Be @($Names | ForEach-Object { "$_ Removed" })
        "$((Get-TestEntry jq).state) $((Get-TestEntry jq).requestedBy)" | Should -Be 'ready dependency'
        (Get-TestEntry rg).Keys | Should -Not -Contain 'state'
    }
    It 'Sync-DFTool -Prune does the same' {
        Set-TestPath managers, apps/jq/current, windows; Set-TestManaged $script:Installed
        $plan = Get-TestPlan
        $run = New-DFUninstallRun -Name jq -ToolDb $script:Db -Approved $plan
        (Invoke-DFUninstallRun -Run $run -ToolDb $script:Db -Again 'Sync-DFTool -Prune').Result | Should -Be 'Removed'
        (Get-TestEntry).state | Should -Be 'needs-adoption'
    }
    It 'Sync-DFTool -Prune says so before it asks, and doesn''t promise the git settings you had before' {
        Set-TestPath managers, apps/jq/current, windows; Set-TestManaged (@{ gitRoles = @{ 'commit-signing' = @{ key = 'x' } } } + $script:Installed)
        $row = [pscustomobject]@{ Tool = 'jq'; Action = 'Uninstall'; Reason = "scoop's jq"; Plan = (Get-TestPlan)[0] }
        $script:Shown.Clear(); Write-DFSyncRemoval -Removal $row; $text = $script:Shown -join "`n"
        $text | Should -Match 'jq\.exe stays, and so do DotForge''s settings for jq\. New shells leave jq out until you adopt that one'
        $text | Should -Not -Match 'puts back the git settings'
        $row.Plan.Others = @()
        $script:Shown.Clear(); Write-DFSyncRemoval -Removal $row; $script:Shown -join "`n" | Should -Match 'puts back the git settings you had before it'
    }
    It 'an older DotForge reads the record, and a newer one a record without it' {
        Set-TestPath managers, apps/jq/current, windows; Set-TestManaged; $null = Remove-Test jq
        $saved = Get-Content (Get-DFMachineRecordPath) -Raw | ConvertFrom-Json -AsHashtable
        $saved.tools.jq.state | Should -BeOfType string
        # As it's read again, whatever JSON makes of a date.
        Format-DFAdoptionWait -Name jq -Entry (Get-TestEntry) | Should -Be "the installation it used was uninstalled on $([DateTime]::Now.ToString('yyyy-MM-dd')). DotForge kept its settings, and leaves it out until you adopt the one that's here: Initialize-DFTool jq"
        Format-DFAdoptionWait -Name jq -Entry @{ state = 'needs-adoption' } | Should -BeLike 'the installation it used was uninstalled. DotForge kept *'
    }
}

Describe 'A tool this shell doesn''t find' -Skip:(-not $IsWindows) {
    BeforeEach {
        Start-TestUninstall
        Mock Undo-DFGitRole { $script:Undone = $true }
        $script:Undone = $false
        foreach ($path in 'windows/jq.exe', 'apps/jq') { Remove-Item (Join-Path $script:Pc $path) -Recurse }
        $script:Listed.store.Remove('jq')
    }
    AfterEach { Stop-TestUninstall }

    It 'isn''t called gone when <Case>, and its git settings stay' -ForEach @(
        @{ Case = 'its package manager can''t say what it installed'; Before = { }; Detail = "this shell doesn't find it, and it may still be here. wing couldn't say what it installed" }
        @{ Case = 'its file is where DotForge noted it'; Before = { $script:File = New-TestProgram 'other2/jq.exe' }; Detail = "FILE is here, and no package manager lists it. wing couldn't say what it installed" }
    ) {
        $script:File = ''; . $Before
        $entry = @{ state = 'ready'; requestedBy = 'manual'; source = 'wing'; package = @{ id = 'Test.jq' }; gitRoles = @{ 'commit-signing' = @(@{ name = 'gpg.program'; was = '' }) } }
        if ($script:File) { $entry.program = @{ path = $script:File; stamp = Get-DFFileStamp -Path $script:File } }
        Set-TestEntry jq $entry
        Mock Get-WingList { throw 'not now' }
        Remove-Test jq | Should -Be "jq Refused: $($Detail.Replace('FILE', "$(if ($script:File) { Format-DFHomePath $script:File })"))"
        $script:Undone | Should -BeFalse
        $script:Shown | Should -BeNullOrEmpty
        (Get-DFMachineRecordState).Tools.jq.state | Should -Be 'ready'
    }
    It 'is gone when every package manager answers and its file is, and then its git settings come back' {
        Set-TestEntry jq @{ state = 'ready'; requestedBy = 'manual'; gitRoles = @{ 'commit-signing' = @(@{ name = 'gpg.program'; was = '' }) } }
        Remove-Test jq | Should -Be "jq NotInstalled: it isn't on this PC"
        $script:Undone | Should -BeTrue
    }
}

Describe 'Two tools in one package, one of them needed by a tool that stays' -Skip:(-not $IsWindows) {
    BeforeEach {
        Start-TestUninstall
        Add-TestTool '{ "name": "client", "executable": "client.exe", "packages": { "store": "pair" } }'
        Add-TestTool '{ "name": "server", "executable": "server.exe", "packages": { "store": "pair" } }'
        Add-TestTool '{ "name": "app", "executable": "app.exe", "requires": ["server"], "packages": { "store": "app" } }'
        foreach ($name in 'client', 'server') { $null = New-TestProgram "apps/pair/current/$name.exe" }
        $script:Listed.store['pair'] = '1.0'; $script:Listed.store['app'] = '1.0'
        Set-TestPath managers, windows, apps/pair/current, apps/app/current, other
    }
    AfterEach { Stop-TestUninstall }

    It 'the package stays as a whole when the plan stops for <Names>' -ForEach @(@{ Names = 'app', 'server', 'client' }, @{ Names = 'client', 'server', 'app' }, @{ Names = 'server', 'client', 'app' }) {
        # Two of them outside the package's folder: nobody can tell which one is the store's.
        foreach ($folder in 'windows', 'other') { $null = New-TestProgram "$folder/app.exe" }
        $rows = Remove-Test $Names
        $script:Ran | Should -BeNullOrEmpty
        $rows | Should -Contain 'server Refused: app needs it, and stays'
        $rows | Should -Contain "client Refused: it's in the same package as server, which stays"
    }
    It 'the package stays as a whole when the other one changed after the plan: <Names>' -ForEach @(@{ Names = 'app', 'server', 'client' }, @{ Names = 'client', 'server', 'app' }) {
        $null = New-TestProgram 'apps/app/current/app.exe'
        Mock Write-DFUninstallPlan { $script:Listed.store['app'] = '2.0' }
        $rows = Remove-Test $Names
        $script:Ran | Should -BeNullOrEmpty
        $rows | Should -Contain "server Refused: app needs it, and wasn't uninstalled"
        $rows | Should -Contain "client Refused: it's in the same package as server, which stays"
    }
    It 'a tool that one of them needs stays too' {
        foreach ($folder in 'windows', 'other') { $null = New-TestProgram "$folder/app.exe" }
        Add-TestTool '{ "name": "client", "executable": "client.exe", "requires": ["rg"], "packages": { "store": "pair" } }'
        Remove-Test rg, client, server, app | Should -Contain 'rg Refused: client needs it, and stays'
        $script:Ran | Should -BeNullOrEmpty
    }
    It 'all go when nothing stops them, the package once' {
        $null = New-TestProgram 'apps/app/current/app.exe'
        Remove-Test client, server, app | Sort-Object | Should -Be 'app Removed', 'client Removed', 'server Removed'
        $script:Ran | Should -Be 'store uninstall app', 'store uninstall pair'
    }
}
