#Requires -Version 7.2
BeforeAll {
    . "$PSScriptRoot/TestSupport.ps1"
    foreach ($f in Get-DFTestModuleFile) { . $f }

    function New-TestTool([hashtable]$Deploy = @{ '${XDG_CONFIG_HOME}/dep/specs' = 'specs' }, [hashtable]$Field = @{}) {
        $tool = ConvertTo-DFToolRecord ((@{ name = 'dep'; executable = 'dep.exe'; setup = @{ deploy = $Deploy } } + $Field) | ConvertTo-Json -Depth 8 | ConvertFrom-Json)
        $tool.folder = $script:Source
        $tool
    }
    function Invoke-TestRun($Tool) { Invoke-DFToolSetupPlan -Tool $Tool -Plan (Get-DFToolSetupPlan -Tool $Tool) }
    function Get-TestDeployed { @((Get-DFMachineRecordState).Tools['dep']['artifacts'] | Where-Object { $_['type'] -eq 'deployed' }) }
}

Describe 'setup.deployText' {
    It 'needs {name}, and something deployed' {
        $deploy = [pscustomobject]@{ '${XDG_CONFIG_HOME}/t/x' = 'x' }
        $test = { param($Setup) (Test-DFToolSchema -Tool ([pscustomobject]@{ name = 't'; executable = 't.exe'; setup = [pscustomobject]$Setup })).Errors }
        & $test @{ deploy = $deploy; deployText = 'For {name}' } | Should -BeNullOrEmpty
        & $test @{ deploy = $deploy; deployText = 'For it' } | Should -Match 'setup.deployText must be'
        & $test @{ deployText = 'For {name}' } | Should -Match 'setup.deployText must be'
    }
}

Describe 'Files DotForge deploys' {
    BeforeEach {
        Remove-Item (Join-Path $TestDrive '*') -Recurse -Force -ErrorAction Ignore
        Set-DFTestXdg; Reset-DFTestSession; Set-DFTestConfig $null
        $script:Source = Join-Path $TestDrive 'Tools'
        $null = New-Item -ItemType Directory -Force "$script:Source/specs"
        Set-Content "$script:Source/specs/a.yaml" 'a1'; Set-Content "$script:Source/specs/b.yaml" 'b1'
        $script:Dest = ConvertTo-DFPath (Join-Path $Env:XDG_CONFIG_HOME 'dep' 'specs')
    }
    AfterEach { Set-DFTestConfig $null; Restore-DFTestXdg }

    It 'copies a folder of files, records each hash, and is then done' {
        $tool = New-TestTool
        $plan = Get-DFToolSetupPlan -Tool $tool
        @(Get-DFSetupPlanLine -Plan $plan).Text | Should -Be "2 of DotForge's files in $(Format-DFHomePath $script:Dest)"
        (Invoke-DFToolSetupPlan -Tool $tool -Plan $plan).State | Should -Be 'ready'
        Get-Content "$script:Dest/a.yaml", "$script:Dest/b.yaml" | Should -Be 'a1', 'b1'
        (Get-TestDeployed | ForEach-Object { $_['hash'] } | Sort-Object) | Should -Be (@(Get-FileHash "$script:Source/specs/*").Hash | Sort-Object)
        (Get-DFToolSetupPlan -Tool $tool).Done | Should -BeTrue
    }
    It 'says what the files are when the record does' {
        $tool = New-TestTool
        $tool.setup.deployText = 'Completions for {name}'
        $dest = Format-DFHomePath $script:Dest
        @(Get-DFSetupPlanLine -Plan (Get-DFToolSetupPlan -Tool $tool)).Text | Should -Be "Completions for a, b (2 of DotForge's files in $dest)"
        Remove-Item "$script:Source/specs/b.yaml"
        @(Get-DFSetupPlanLine -Plan (Get-DFToolSetupPlan -Tool $tool)).Text | Should -Be "Completions for a ($(Join-Path $dest 'a.yaml'))"
        foreach ($n in 1..6) { Set-Content "$script:Source/specs/n$n.yaml" 'n' }
        @(Get-DFSetupPlanLine -Plan (Get-DFToolSetupPlan -Tool $tool)).Text | Should -Be "7 of DotForge's files in $dest"
    }
    It 'updates a copy that is still as DotForge wrote it, and copies one that is gone' {
        $tool = New-TestTool
        $null = Invoke-TestRun $tool
        Set-Content "$script:Source/specs/a.yaml" 'a2'; Remove-Item "$script:Dest/b.yaml"
        $null = Invoke-TestRun $tool
        Get-Content "$script:Dest/a.yaml", "$script:Dest/b.yaml" | Should -Be 'a2', 'b1'
        (Get-TestDeployed).Count | Should -Be 2
        (Get-DFToolSetupPlan -Tool $tool).Done | Should -BeTrue
    }
    It 'keeps a copy you edited, and one that was there before, and says so' {
        $null = New-Item -ItemType File -Force "$script:Dest/b.yaml" -Value 'theirs'
        $tool = New-TestTool
        $null = Invoke-TestRun $tool
        Set-Content "$script:Dest/a.yaml" 'edited'; Set-Content "$script:Source/specs/a.yaml" 'a2'
        $plan = Get-DFToolSetupPlan -Tool $tool
        $plan.Steps.Count | Should -Be 0
        $plan.Notes | Should -Be "your own $(Format-DFHomePath "$script:Dest\a.yaml")", "your own $(Format-DFHomePath "$script:Dest\b.yaml")"
        $null = Invoke-TestRun $tool
        Get-Content "$script:Dest/a.yaml", "$script:Dest/b.yaml" | Should -Be 'edited', 'theirs'
    }
    It 'notes files that are there already and the same, and never updates them' {
        $null = New-Item -ItemType Directory -Force $script:Dest; Copy-Item "$script:Source/specs/*" $script:Dest
        $tool = New-TestTool
        $plan = Get-DFToolSetupPlan -Tool $tool
        "$($plan.Steps.Count) $($plan.Done)" | Should -Be '0 False'
        $null = Invoke-TestRun $tool
        (Get-TestDeployed).Count | Should -Be 2
        Set-Content "$script:Source/specs/a.yaml" 'a2'
        $plan = Get-DFToolSetupPlan -Tool $tool
        "$($plan.Steps.Count) $($plan.Newer)" | Should -Be '0 True'
    }
    It 'survives the setup script recording its own actions' {
        Set-Content "$script:Source/dep.setup.ps1" "Complete-DFToolSetup -Name 'dep' -Actions @(@{ type = 'own' })"
        $null = Invoke-TestRun (New-TestTool)
        (Get-TestDeployed).Count | Should -Be 2
        @((Get-DFToolSetupState).dep.actions.type) | Should -Be 'own'
    }
    It 'copies nothing for a tool in SkipSetup' {
        Set-DFTestConfig @{ SkipSetup = @('dep') }
        (Get-DFToolSetupPlan -Tool (New-TestTool)).Steps.Count | Should -Be 0
    }
    It 'a copy that fails leaves the tool not set up, naming the file' {
        $null = New-Item -ItemType File -Force $script:Dest
        $run = Invoke-TestRun (New-TestTool)
        $run.State | Should -Be 'not-set-up'
        $run.Step | Should -Be "copy $(Format-DFHomePath "$script:Dest\a.yaml")"
    }
    Context 'beside the program' -Skip:(-not $IsWindows) {
        BeforeEach { $script:SavedPath = $Env:Path; $script:Bin = Join-Path $TestDrive 'bin'; $null = New-Item -ItemType Directory $script:Bin }
        AfterEach { $Env:Path = $script:SavedPath }
        It 'plans for a program that is not installed yet, and finds it once it is' {
            $tool = New-TestTool @{ '${EXECUTABLE_DIR}/themes/a' = 'specs/a.yaml' }
            $plan = Get-DFToolSetupPlan -Tool $tool
            @(Get-DFSetupPlanLine -Plan $plan).Text | Should -Be "dep's program folder\themes\a"
            $null = New-Item -ItemType File "$script:Bin/dep.exe"; $Env:Path = "$script:Bin;$Env:Path"
            (Invoke-DFToolSetupPlan -Tool $tool -Plan $plan).State | Should -Be 'ready'
            Get-Content "$script:Bin/themes/a" | Should -Be 'a1'
        }
        It 'fails when the program cannot be found' {
            $run = Invoke-TestRun (New-TestTool @{ '${EXECUTABLE_DIR}/themes/a' = 'specs/a.yaml' })
            $run.State | Should -Be 'not-set-up'
            $run.Reason | Should -Match "dep.exe wasn't found"
        }
    }
    It 'every shipped source exists' {
        foreach ($tool in (Import-DFToolDb).Values | Where-Object { $_.setup?.deploy }) {
            foreach ($entry in $tool.setup.deploy.PSObject.Properties) { Join-Path $tool.folder $entry.Value | Should -Exist }
        }
    }
    It 'the schema rejects a target without a known root' {
        foreach ($bad in 'x', [pscustomobject]@{ 'C:\a' = 'b' }, [pscustomobject]@{ '${XDG_CONFIG_HOME}/a' = '' }) {
            (Test-DFToolSchema -Tool ([pscustomobject]@{ name = 't'; executable = 't.exe'; setup = [pscustomobject]@{ deploy = $bad } })).Errors | Should -Match 'setup.deploy must map'
        }
    }
}
