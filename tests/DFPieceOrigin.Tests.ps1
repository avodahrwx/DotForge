#Requires -Version 7.2
# Whose a thing is that a tool's record notes: only what DotForge made, and is still as it left it, may be changed or removed.
Set-StrictMode -Version Latest
BeforeAll {
    . "$PSScriptRoot/TestSupport.ps1"
    foreach ($f in Get-DFTestModuleFile) { . $f }

    function New-TestFile([string]$Path, [string]$Text = 'data') { $null = [IO.Directory]::CreateDirectory((Split-Path $Path)); [IO.File]::WriteAllText($Path, $Text); ConvertTo-DFPath $Path }
    # The same content as before, put there by something else: another file, with other dates.
    function Set-TestReplacement([string]$Path) {
        $text = [IO.File]::ReadAllText($Path); [IO.File]::Delete($Path); [IO.File]::WriteAllText($Path, $text)
        [IO.File]::SetCreationTimeUtc($Path, [datetime]::UtcNow.AddHours(1))
    }
    function New-TestTool { $tool = ConvertTo-DFToolRecord ('{ "name": "dep", "executable": "dep.exe", "setup": { "deploy": { "${XDG_CONFIG_HOME}/dep/specs": "specs" } } }' | ConvertFrom-Json); $tool.folder = $script:Source; $tool }
    function Get-TestPlan([switch]$Redo) { Get-DFToolSetupPlan -Tool (New-TestTool) -Redo:$Redo }
    function Invoke-TestRun([switch]$Redo) { Start-DFSetupRun; $null = Invoke-DFToolSetupPlan -Tool (New-TestTool) -Plan (Get-TestPlan -Redo:$Redo) }
    function Get-TestArtifact([string]$File = 'a.yaml') { @((Get-DFMachineRecordState).Tools['dep']['artifacts'] | Where-Object { $_['type'] -eq 'deployed' -and $_['path'] -like "*$File" })[0] }
    function Get-TestOrigin([string]$File = 'a.yaml') { Get-DFPieceOrigin -Artifact (Get-TestArtifact $File) }
    # As an older DotForge wrote it: nothing about who made the file.
    function Remove-TestAnswer { Update-DFMachineRecord { param([hashtable]$Tools) foreach ($artifact in $Tools['dep']['artifacts']) { $artifact.Remove('made'); $artifact.Remove('stamp') } } }
    # The tool's folder goes into a repository of yours, and a link takes its place: every file keeps its dates.
    function Move-TestFolder { $folder = Split-Path $script:Dest; $repo = Join-Path $TestDrive 'dotfiles/dep'; $null = [IO.Directory]::CreateDirectory((Split-Path $repo)); [IO.Directory]::Move($folder, $repo); $null = New-Item -ItemType Junction -Path $folder -Target $repo }
    function Get-TestText([string]$File) { (Get-Content -LiteralPath (Join-Path $script:Dest $File) -Raw).Trim() }
}

Describe 'Whose a file of DotForge''s is' {
    BeforeEach {
        Get-ChildItem $TestDrive -Recurse -Force -Attributes ReparsePoint -ErrorAction Ignore | ForEach-Object { $_.Delete() }
        Remove-Item (Join-Path $TestDrive '*') -Recurse -Force -ErrorAction Ignore
        Set-DFTestXdg; Reset-DFTestSession; Set-DFTestConfig $null
        $script:Source = Join-Path $TestDrive 'Tools'
        foreach ($name in 'a', 'b') { $null = New-TestFile "$script:Source/specs/$name.yaml" "$($name)1" }
        $script:Dest = ConvertTo-DFPath (Join-Path $Env:XDG_CONFIG_HOME 'dep' 'specs')
        $script:File = Join-Path $script:Dest 'a.yaml'
    }
    AfterEach { Set-DFTestConfig $null; Restore-DFTestXdg }

    It 'made: there was none before' { Invoke-TestRun; Get-TestOrigin | Should -Be 'Made' }
    It 'found: it was there already, and is the same' {
        $null = New-TestFile $script:File 'a1'
        Invoke-TestRun
        "$(Get-TestOrigin) $(Get-TestOrigin 'b.yaml')" | Should -Be 'Found Made'
    }
    It 'unknown: an older note, which setting the tool up again doesn''t complete' {
        Invoke-TestRun; Remove-TestAnswer
        Get-TestOrigin | Should -Be 'Unknown'
        Invoke-TestRun -Redo
        Get-TestOrigin | Should -Be 'Unknown'
    }
    It 'edited, replaced, and gone' {
        Invoke-TestRun
        Set-TestReplacement $script:File
        Get-TestOrigin | Should -Be 'Replaced'
        [IO.File]::WriteAllText($script:File, 'mine')
        Get-TestOrigin | Should -Be 'Edited'
        [IO.File]::Delete($script:File)
        Get-TestOrigin | Should -Be 'Gone'
    }
    It 'unreachable: on a drive that isn''t there now' {
        $free = 'QRSTUVWXYZ'.ToCharArray() | Where-Object { -not (Test-Path -LiteralPath "${_}:\") } | Select-Object -First 1
        Get-DFPieceOrigin -Artifact ([ordered]@{ type = 'deployed'; path = "${free}:\x\a.yaml"; hash = 'x'; made = $true; stamp = 'x' }) | Should -Be 'Unreachable'
    }
    It 'survives the record being written and read again' {
        Invoke-TestRun
        $script:DFMachineRecordCache = $null
        (Get-TestArtifact)['stamp'] | Should -BeOfType [string]
        Get-TestOrigin | Should -Be 'Made'
    }

    Context 'when DotForge has a newer one' {
        BeforeEach { function Publish-TestUpdate { $null = New-TestFile "$script:Source/specs/a.yaml" 'a2' } }

        It 'updates its own' {
            Invoke-TestRun; Publish-TestUpdate; Invoke-TestRun
            "$(Get-TestText a.yaml) $(Get-TestOrigin)" | Should -Be 'a2 Made'
            (Get-TestPlan).Done | Should -BeTrue
        }
        It 'never overwrites <Case>, and says how to take the newer one' -ForEach @(
            @{ Case = 'one that was there before'; Origin = 'Found'; Before = { $null = New-TestFile $script:File 'a1' }; After = {}; Why = 'it was there when DotForge set dep up' }
            @{ Case = 'one from an older note'; Origin = 'Unknown'; Before = {}; After = { Remove-TestAnswer }; Why = "it isn't noted who made it" }
            @{ Case = 'one you replaced with the same content'; Origin = 'Replaced'; Before = {}; After = { Set-TestReplacement $script:File }; Why = 'it was moved or replaced after DotForge put it there' }
            @{ Case = 'one you moved into your dotfiles, with a link in its place'; Origin = 'Replaced'; Before = {}; After = { Move-TestFolder }; Why = 'it was moved or replaced after DotForge put it there' }
        ) {
            & $Before; Invoke-TestRun; & $After
            Publish-TestUpdate
            $plan = Get-TestPlan
            "$($plan.Steps.Count) $($plan.Done)" | Should -Be '0 True'
            $plan.Notes | Should -Be "$(Format-DFHomePath $script:File): $Why"
            $plan.Remarks | Should -Be 'DotForge has a newer version of it. To use it: delete the file, then Install-DFTool dep'
            Invoke-TestRun
            "$(Get-TestText a.yaml) $(Get-TestOrigin)" | Should -Be "a1 $Origin"
            # What the plan says works: from then on it's DotForge's.
            [IO.File]::Delete($script:File); Invoke-TestRun
            "$(Get-TestText a.yaml) $(Get-TestOrigin)" | Should -Be 'a2 Made'
            Get-TestPlan | ForEach-Object { "$($_.Done) $($_.Notes.Count)" } | Should -Be 'True 0'
        }
        It 'names the files when they are few, and counts them when they are many' {
            Invoke-TestRun; Remove-TestAnswer
            foreach ($name in 'a', 'b') { $null = New-TestFile "$script:Source/specs/$name.yaml" 'new' }
            $plan = Get-TestPlan
            $plan.Notes | Should -Be "a.yaml and b.yaml in $(Format-DFHomePath $script:Dest): it isn't noted who made them"
            $plan.Remarks | Should -Be 'DotForge has newer versions of them. To use them: delete the files, then Install-DFTool dep'
            foreach ($n in 1..6) { $null = New-TestFile "$script:Source/specs/n$n.yaml" 'n1' }
            Invoke-TestRun; Remove-TestAnswer
            foreach ($n in 1..6) { $null = New-TestFile "$script:Source/specs/n$n.yaml" 'n2' }
            (Get-TestPlan).Notes | Should -Be "8 files in $(Format-DFHomePath $script:Dest): it isn't noted who made them"
        }
        It 'keeps the answer when you brought the newer one yourself: <Was> becomes <Becomes>' -ForEach @(
            @{ Was = 'made'; Becomes = 'Found'; After = {} }, @{ Was = 'unknown'; Becomes = 'Unknown'; After = { Remove-TestAnswer } }
        ) {
            Invoke-TestRun; & $After
            Publish-TestUpdate; $null = New-TestFile $script:File 'a2'
            Invoke-TestRun
            "$(Get-TestText a.yaml) $(Get-TestOrigin)" | Should -Be "a2 $Becomes"
            (Get-TestPlan).Done | Should -BeTrue
        }
        It 'puts its own file back with its dates when a later step fails, and it still counts as made' {
            Invoke-TestRun
            $dates = { $file = [IO.FileInfo]::new($script:File); "$($file.CreationTimeUtc.Ticks) $($file.LastWriteTimeUtc.Ticks)" }
            $before = & $dates
            Publish-TestUpdate; $null = New-TestFile "$script:Source/dep.setup.ps1" "throw 'no'"
            Invoke-TestRun -Redo
            "$(Get-TestText a.yaml) $(Get-TestOrigin) $(& $dates)" | Should -Be "a1 Made $before"
        }
    }

    It 'is shown by the commands, also for a tool that has nothing else to do' {
        '{ "name": "dep", "executable": "dep.exe", "setup": { "deploy": { "${XDG_CONFIG_HOME}/dep/specs": "specs" } } }' | Set-Content "$script:Source/dep.json"
        $null = New-TestFile (Join-Path $TestDrive 'bin' 'dep.exe')
        $null = New-TestFile $script:File 'a1'
        $path = $Env:Path
        try {
            $Env:Path = "$(Join-Path $TestDrive 'bin')$([IO.Path]::PathSeparator)$path"
            Initialize-DFTool dep -Confirm:$false -ToolsPath $script:Source 6>$null 3>$null
            $null = New-TestFile "$script:Source/specs/a.yaml" 'a2'
            foreach ($command in { Install-DFTool dep -WhatIf -ToolsPath $script:Source }, { Install-DFTool -Pending -WhatIf -ToolsPath $script:Source }, { Initialize-DFTool dep -WhatIf -ToolsPath $script:Source }, { Initialize-DFTool dep -Confirm:$false -ToolsPath $script:Source }) {
                $text = & $command 3>$null 6>&1 | Out-String -Width 300
                $text | Should -Match 'dep\s+keeps\s+\S+a\.yaml: it was there when DotForge set dep up' -Because "$command"
                $text | Should -Match 'DotForge has a newer version of it\. To use it: delete the file' -Because "$command"
            }
            Get-TestText a.yaml | Should -Be 'a1'
        } finally { $Env:Path = $path }
    }
    It 'Remove-DFTool''s list never calls a file DotForge''s own when it didn''t make it' {
        $null = New-TestFile $script:File 'a1'
        Invoke-TestRun
        $text = { Write-DFRemoveLeftover -Tool (New-TestTool) 6>&1 | ForEach-Object { "$_" } }
        $found = & $text
        $found | Should -Contain "  file: $script:File (it was there when DotForge set dep up)"
        $found | Should -Contain "  file DotForge copied: $(Join-Path $script:Dest 'b.yaml')"
        Remove-TestAnswer
        & $text | Should -Contain "  file: $script:File (it isn't noted who made it)"
    }
}

Describe 'Whose a link is' -Skip:(-not $IsWindows) {
    BeforeEach {
        Get-ChildItem $TestDrive -Recurse -Force -Attributes ReparsePoint -ErrorAction Ignore | ForEach-Object { $_.Delete() }
        Remove-Item (Join-Path $TestDrive '*') -Recurse -Force -ErrorAction Ignore
        Set-DFTestXdg; Reset-DFTestSession; Set-DFTestConfig $null
        $script:Old = ConvertTo-DFPath (Join-Path $TestDrive 'old'); $null = New-TestFile "$script:Old/data.db"
        $script:Xdg = ConvertTo-DFPath (Join-Path $Env:XDG_DATA_HOME 'run'); $null = New-Item -ItemType Directory -Force (Split-Path $script:Xdg)
        $script:Tool = ConvertTo-DFToolRecord ('{ "name": "runa", "executable": "runa.exe", "xdg": { "method": "env", "vars": { "RUN_A": "${XDG_DATA_HOME}/run" }, "native": { "RUN_A": ["OLD"] } } }'.Replace('OLD', $script:Old.Replace('\', '/')) | ConvertFrom-Json)
        [Environment]::SetEnvironmentVariable('RUN_A', $null, 'Process')
        function Get-TestLink { @((Get-DFMachineRecordState).Tools['runa']['artifacts'] | Where-Object { $_['type'] -eq 'link' })[0] }
        function Invoke-TestFollow { Start-DFSetupRun; Invoke-DFToolSetupPlan -Tool $script:Tool -Plan (Get-DFToolSetupPlan -Tool $script:Tool -Choice Follow) }
    }
    AfterEach { Set-DFProcessVariable -Name RUN_A -Value $null; Set-DFTestConfig $null; Restore-DFTestXdg }

    It 'made: DotForge made it' { $null = Invoke-TestFollow; Get-DFPieceOrigin -Artifact (Get-TestLink) | Should -Be 'Made' }
    It 'found: yours already led there. It''s no step, isn''t made again, and stays when a setup fails' {
        $null = New-Item -ItemType Junction -Path $script:Xdg -Target $script:Old
        @((Get-DFToolSetupPlan -Tool $script:Tool -Choice Follow).Steps | Where-Object Action -eq 'Link') | Should -BeNullOrEmpty
        $null = Invoke-TestFollow
        Get-DFPieceOrigin -Artifact (Get-TestLink) | Should -Be 'Found'
        (Get-DFToolSetupPlan -Tool $script:Tool).Done | Should -BeTrue
    }
    It 'unknown: an older note says made, and can mean yours' {
        $null = Invoke-TestFollow
        Update-DFMachineRecord { param([hashtable]$Tools) $Tools['runa']['artifacts'][0].Remove('stamp') }
        Get-DFPieceOrigin -Artifact (Get-TestLink) | Should -Be 'Unknown'
    }
    It 'replaced: yours took its place, leading there or elsewhere' {
        $null = Invoke-TestFollow
        Remove-DFToolLink -Path $script:Xdg
        $null = New-Item -ItemType Junction -Path $script:Xdg -Target $script:Old
        [IO.Directory]::SetCreationTimeUtc($script:Xdg, [datetime]::UtcNow.AddHours(1))
        Get-DFPieceOrigin -Artifact (Get-TestLink) | Should -Be 'Replaced'
        Remove-DFToolLink -Path $script:Xdg
        $null = New-Item -ItemType Junction -Path $script:Xdg -Target (New-Item -ItemType Directory (Join-Path $TestDrive 'else')).FullName
        Get-DFPieceOrigin -Artifact (Get-TestLink) | Should -Be 'Replaced'
        Remove-DFToolLink -Path $script:Xdg
        Get-DFPieceOrigin -Artifact (Get-TestLink) | Should -Be 'Gone'
    }
    It '-Redo removes a link whose data is gone only when it made it: <Case>' -ForEach @(@{ Case = 'made'; Made = $true }, @{ Case = 'yours'; Made = $false }, @{ Case = 'an older note doesn''t say'; Made = $false }) {
        if ($Case -eq 'yours') { $null = New-Item -ItemType Junction -Path $script:Xdg -Target $script:Old }
        $null = Invoke-TestFollow
        if ($Case -like 'an older*') { Update-DFMachineRecord { param([hashtable]$Tools) $Tools['runa']['artifacts'][0].Remove('stamp') } }
        Remove-Item -LiteralPath $script:Old -Recurse -Force
        $plan = Get-DFToolSetupPlan -Tool $script:Tool -Redo
        if ($Made) { $plan.Steps[0].Action | Should -Be 'Unlink'; $plan.Problem | Should -BeNullOrEmpty }
        else { $plan.Problem | Should -Be "$(Format-DFHomePath $script:Xdg) is a link to $(Format-DFHomePath $script:Old), which is gone, and DotForge didn't note that it made the link. Delete the link, then run it again" }
    }
    It 'Remove-DFTool removes the one it made, and leaves one that is yours' {
        foreach ($yours in $false, $true) {
            if ($yours) { $null = New-Item -ItemType Junction -Path $script:Xdg -Target $script:Old }
            $null = Invoke-TestFollow
            Remove-DFToolLinkSet -Name runa
            [bool](Get-DFToolLinkTarget -Path $script:Xdg) | Should -Be $yours
            Test-Path -LiteralPath (Join-Path $script:Old 'data.db') | Should -BeTrue
        }
    }
}

Describe 'Whose a change is that a setup script notes' {
    BeforeEach {
        Remove-Item (Join-Path $TestDrive '*') -Recurse -Force -ErrorAction Ignore
        Set-DFTestXdg; Reset-DFTestSession; Set-DFTestConfig $null
        function Complete-Test([hashtable]$Action) { Complete-DFToolSetup -Name runa -Actions @($Action) }
        function Get-TestAnswer { Get-DFPieceOrigin -Artifact @((Get-DFMachineRecordState).Tools['runa']['artifacts'])[0] }
    }
    AfterEach { Set-DFTestConfig $null; Restore-DFTestXdg }

    It '<Type>: made, found, and unknown when the script doesn''t say' -ForEach @(@{ Type = 'gitConfigInclude'; Field = 'made' }, @{ Type = 'seedConfig'; Field = 'created' }) {
        $path = New-TestFile (Join-Path $TestDrive 'x.conf')
        Complete-Test @{ type = $Type; path = $path }; Get-TestAnswer | Should -Be 'Unknown'
        # Running it again never completes an older note, and never takes an answer back.
        Complete-Test @{ type = $Type; path = $path; $Field = $false }; Get-TestAnswer | Should -Be 'Unknown'
        Complete-Test @{ type = $Type; path = $path; $Field = $true }; Get-TestAnswer | Should -Be 'Made'
        Complete-Test @{ type = $Type; path = $path; $Field = $false }; Get-TestAnswer | Should -Be 'Made'
        $other = New-TestFile (Join-Path $TestDrive 'other.conf')
        Complete-Test @{ type = $Type; path = $other; $Field = $false }; Get-TestAnswer | Should -Be 'Found'
        Write-DFRemoveLeftover -Tool (ConvertTo-DFToolRecord ('{ "name": "runa", "executable": "runa.exe" }' | ConvertFrom-Json)) 6>&1 | ForEach-Object { "$_" } | Should -Contain "  $Type path=$other (it was there when DotForge set runa up)"
    }
    It 'delta''s line in your git config: <Case>, also after -Redo' -ForEach @(@{ Case = 'added'; Yours = $false }, @{ Case = 'yours already'; Yours = $true }) {
        # The real git, with a settings file of its own.
        $saved = $Env:GIT_CONFIG_GLOBAL; $Env:GIT_CONFIG_GLOBAL = Join-Path $TestDrive 'gitconfig'
        try {
            if ($Yours) { git config --global --add include.path (Expand-DFXdgPath '${XDG_CONFIG_HOME}/delta/catppuccin.gitconfig') }
            foreach ($run in 1, 2) {
                . "$PSScriptRoot/../Tools/delta.setup.ps1" 6>$null
                @(git config --global --get-all include.path).Count | Should -Be 1
                Get-DFPieceOrigin -Artifact @((Get-DFMachineRecordState).Tools['delta']['artifacts'])[0] | Should -Be $(if ($Yours) { 'Found' } else { 'Made' })
            }
        } finally { $Env:GIT_CONFIG_GLOBAL = $saved }
    }
}
