#Requires -Version 7.2
BeforeAll {
    . "$PSScriptRoot/TestSupport.ps1"
    foreach ($f in Get-DFTestModuleFile) { . $f }
    function ConvertTo-ShownPath([string]$Path) { [regex]::Escape((Format-DFHomePath $Path)) }
    function New-TestPlan([switch]$Both, [string]$Guide) {
        [pscustomobject]@{ Tool = 'plana'; Question = [object[]]@([pscustomobject]@{
                    Tool = 'plana'; Key = 'PLAN_A'; OldPaths = [string[]]@($script:Old); Existing = $script:Old; Target = $script:Xdg
                    TargetHasContent = [bool]$Both; Guide = $Guide; Action = if ($Both) { 'Conflict' } else { 'Link' } }) }
    }
}

Describe 'Choosing what to do with existing data' {
    BeforeEach {
        Set-DFTestXdg
        [Environment]::SetEnvironmentVariable('PLAN_A', $null, 'Process')
        $script:Old = ConvertTo-DFPath (Join-Path $TestDrive 'old')
        $script:Xdg = ConvertTo-DFPath (Join-Path $TestDrive 'xdg' 'plana')
        foreach ($folder in $script:Old, $script:Xdg) { $null = New-Item -ItemType Directory -Force $folder; Set-Content (Join-Path $folder 'cfg') 'data' }
        $script:Shown = [System.Collections.Generic.List[string]]::new()
        Mock Write-Host { $script:Shown.Add("$Object") }
        Mock Read-Host { throw 'asked' }
    }
    AfterEach {
        [Environment]::SetEnvironmentVariable('PLAN_A', $null, 'Process')
        Set-DFTestConfig $null
        Restore-DFTestXdg
    }

    Context 'Get-DFExistingDataSetting' {
        It 'returns valid entries, in their usual spelling, without warnings' {
            Set-DFTestConfig @{ ExistingData = @{ '*' = 'ask'; bat = 'keepxdg' } }
            $setting = Get-DFExistingDataSetting -KnownTools 'bat' -WarningVariable w 3>$null
            $setting['*'] | Should -BeExactly 'Ask'
            $setting['bat'] | Should -BeExactly 'KeepXdg'
            $w | Should -BeNullOrEmpty
        }
        It 'is empty when unset' { (Get-DFExistingDataSetting -KnownTools 'bat').Count | Should -Be 0 }
        It 'warns about <Case> and leaves it out' -ForEach @(
            @{ Case = 'an unknown tool'; Value = @{ batt = 'Follow' }; Says = "did you mean 'bat'" }
            @{ Case = 'an unknown answer'; Value = @{ bat = 'Folow' }; Says = "'Folow' for 'bat'; use Ask, Follow, KeepXdg, Skip" }
            @{ Case = 'a plain value'; Value = 'Follow'; Says = 'must be a table' }
        ) {
            Set-DFTestConfig @{ ExistingData = $Value }
            $setting = Get-DFExistingDataSetting -KnownTools 'bat', 'fnm' -WarningVariable w 3>$null
            $setting.Count | Should -Be 0
            @($w).Count | Should -Be 1
            "$w" | Should -Match ([regex]::Escape($Says))
        }
    }

    Context 'Resolve-DFSetupChoice' {
        It '<Case>' -ForEach @(
            @{ Case = 'takes the config for the tool over *'; With = @{ Setting = @{ '*' = 'Skip'; plana = 'Follow' } }; Both = $true; Is = 'Follow/config' }
            @{ Case = 'takes * for a tool with no entry'; With = @{ Setting = @{ '*' = 'Skip' } }; Is = 'Skip/config' }
            @{ Case = 'lets -Existing override the config'; With = @{ Existing = 'Follow'; Setting = @{ plana = 'Skip' } }; Is = 'Follow/asked' }
            @{ Case = 'keeps the XDG copy when both hold data'; With = @{ Setting = @{ plana = 'KeepXdg' } }; Both = $true; Is = 'KeepXdg/config' }
            @{ Case = 'follows when KeepXdg has no XDG copy to keep'; With = @{ Existing = 'KeepXdg' }; Is = 'Follow/asked' }
            @{ Case = 'follows with -UseDefaults, never asking'; With = @{ UseDefaults = $true; Interactive = $true }; Is = 'Follow/default' }
            @{ Case = 'leaves both places open with -UseDefaults, never asking'; With = @{ UseDefaults = $true; Interactive = $true }; Both = $true; Is = '/' }
            @{ Case = 'leaves it open with no one to ask'; With = @{}; Is = '/' }
            @{ Case = 'treats Ask for the tool as no answer, whatever * says'; With = @{ Setting = @{ '*' = 'Follow'; plana = 'Ask' } }; Is = '/' }
        ) {
            $result = Resolve-DFSetupChoice -Plan (New-TestPlan -Both:([bool]$_['Both'])) @With
            "$($result.Choice)/$($result.ChosenBy)" | Should -Be $Is
            if ($Is -eq '/') { $result.Reason | Should -Match "\. Decide with Install-DFTool plana -Existing Follow, $(if ($_['Both']) { 'KeepXdg ' })or Skip$" } else { $result.Reason | Should -Be '' }
        }
        It 'asks when someone can answer, and Enter leaves it for later' {
            Mock Read-Host { '' }
            $result = Resolve-DFSetupChoice -Plan (New-TestPlan) -Interactive
            $result.Choice | Should -Be ''
            $result.Reason | Should -Be 'left for later'
        }
        It 'takes the first letter of an answer' {
            Mock Read-Host { 'k' }
            (Resolve-DFSetupChoice -Plan (New-TestPlan -Both) -Interactive).Choice | Should -Be 'KeepXdg'
        }
    }

    Context 'Read-DFSetupChoice' {
        BeforeEach { Mock Read-DFInstallChoice { $Default } }
        It 'shows the place, and offers KeepXdg only when both hold data' {
            Read-DFSetupChoice -Plan (New-TestPlan) | Should -Be ''
            "$script:Shown" | Should -Match "$(ConvertTo-ShownPath $script:Old).*1 file, .*last changed \d{4}-\d\d-\d\d"
            Should -Invoke Read-DFInstallChoice -Times 1 -Exactly -ParameterFilter { "$Options" -eq 'Follow Skip Later' -and $Default -eq 'Later' }
        }
        It 'shows both places, what gets renamed and the guide' {
            $null = Read-DFSetupChoice -Plan (New-TestPlan -Both -Guide 'Reinstall your packages.')
            $text = $script:Shown -join "`n"
            $text | Should -Match "Follow +use $(ConvertTo-ShownPath $script:Old); rename $(ConvertTo-ShownPath $script:Xdg) aside"
            $text | Should -Match "KeepXdg +use $(ConvertTo-ShownPath $script:Xdg); rename $(ConvertTo-ShownPath $script:Old) aside. First: Reinstall"
            Should -Invoke Read-DFInstallChoice -Times 1 -Exactly -ParameterFilter { "$Options" -eq 'Follow KeepXdg Skip Later' }
        }
        It 'says why, instead of offering KeepXdg, when your own variable points at the other copy' {
            $Env:PLAN_A = $script:Old
            $null = Read-DFSetupChoice -Plan (New-TestPlan -Both)
            $script:Shown -join "`n" | Should -Match "can't be kept yet: your PLAN_A points at"
            Should -Invoke Read-DFInstallChoice -Times 1 -Exactly -ParameterFilter { "$Options" -eq 'Follow Skip Later' }
        }
    }

    Context 'Get-DFDataSummary' {
        It 'counts files, hidden ones too, with their size and newest date' {
            $second = Join-Path $script:Old 'sub' 'b'
            $null = New-Item -ItemType File -Force $second
            [IO.File]::WriteAllBytes($second, [byte[]]::new(2048)); [IO.File]::WriteAllBytes((Join-Path $script:Old 'cfg'), [byte[]]::new(1024))
            foreach ($file in $second, (Join-Path $script:Old 'cfg')) { (Get-Item $file).LastWriteTime = [datetime]'2026-01-02' }
            (Get-Item $second).LastWriteTime = [datetime]'2026-10-02'
            if ($IsWindows) { (Get-Item $second).Attributes = 'Hidden' }
            Get-DFDataSummary -Path $script:Old | Should -Be '2 files, 3 KB, last changed 2026-10-02'
        }
        It 'describes a single file' { Get-DFDataSummary -Path (Join-Path $script:Old 'cfg') | Should -Match '^1 file, \d+ bytes, ' }
        It 'stops at the limit and then gives no date' {
            Set-Content (Join-Path $script:Old 'b') 'x'
            Get-DFDataSummary -Path $script:Old -Limit 1 | Should -Match '^more than 1 files, over \d+ bytes$'
        }
        It 'says so when a folder holds no files' { Get-DFDataSummary -Path (New-Item -ItemType Directory (Join-Path $TestDrive 'none')).FullName | Should -Be 'no files' }
    }
}

Describe 'Read-DFInstallChoice' {
    It 'takes <Typed> as <Is>' -ForEach @(
        @{ Typed = ''; Is = 'npm' }, @{ Typed = 'PNPM'; Is = 'pnpm' }, @{ Typed = 'p'; Is = 'pnpm' }
    ) {
        Mock Read-Host { $Typed }
        Read-DFInstallChoice -Prompt 'q' -Options 'npm', 'pnpm' -Default 'npm' | Should -Be $Is
    }
    It 'asks again when two answers start that way, or none does' {
        $script:Typed = [System.Collections.Generic.Queue[string]]@('s', 'x', ' ', 'sk')
        Mock Read-Host { $script:Typed.Dequeue() }
        Mock Write-Host {}
        Read-DFInstallChoice -Prompt 'q' -Options 'skip', 'stop' -Default 'stop' | Should -Be 'skip'
    }
}
