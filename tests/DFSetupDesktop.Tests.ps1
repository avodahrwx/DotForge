#Requires -Version 7.2
BeforeAll {
    . "$PSScriptRoot/TestSupport.ps1"
    foreach ($f in Get-DFTestModuleFile) { . $f }

    function New-TestTool([hashtable]$Field = @{}) {
        $tool = ConvertTo-DFToolRecord ((@{
            name = 'desk'; executable = 'desk'; desktop = @('DESK_DIR')
            desktopPath = @(@{ path = '${XDG_DATA_HOME}/desk/bin'; commands = @('desk') })
            xdg = @{ method = 'env'; vars = @{ DESK_DIR = '${XDG_DATA_HOME}/desk' }; native = @{ DESK_DIR = @('${HOME}/.desk') } }
        } + $Field) | ConvertTo-Json -Depth 8 | ConvertFrom-Json)
        $tool.folder = $TestDrive
        $tool
    }
    function Invoke-TestRun($Tool, [string]$Choice = '') { Invoke-DFToolSetupPlan -Tool $Tool -Plan (Get-DFToolSetupPlan -Tool $Tool -Choice $Choice) }
    function Get-TestArtifact { @((Get-DFMachineRecordState).Tools['desk']['artifacts'] | ForEach-Object { $_['type'] } | Sort-Object) }
    function Get-TestLine($Plan) { @(Get-DFSetupPlanLine -Plan $Plan | ForEach-Object { "$($_.Label) $($_.Text)" }) }
}

Describe 'The Desktop steps of a setup' -Skip:(-not $IsWindows) {
    BeforeEach {
        Get-ChildItem $TestDrive -Recurse -Force | Where-Object LinkTarget | ForEach-Object { Remove-DFToolLink $_.FullName }
        Remove-Item (Join-Path $TestDrive '*') -Recurse -Force -ErrorAction Ignore
        Set-DFTestXdg; Reset-DFTestSession; Set-DFTestConfig $null
        [Environment]::SetEnvironmentVariable('DESK_DIR', $null, 'Process')
        $script:Data = ConvertTo-DFPath (Join-Path $Env:XDG_DATA_HOME 'desk')
        $script:Bin = ConvertTo-DFPath (Join-Path $script:Data 'bin')
        Mock Get-DFSystemPathValue { '' }
        Mock Send-DFEnvironmentChange {}
        Mock Write-Host {}
    }
    AfterEach {
        Remove-Item -LiteralPath (Get-DFDesktopEnvKey) -Recurse -Force -ErrorAction Ignore
        [Environment]::SetEnvironmentVariable('DESK_DIR', $null, 'Process')
        Set-DFToolLinkState -Name desk
        Set-DFTestConfig $null; Restore-DFTestXdg
    }

    It 'lists the variable and the folder, writes both, records them, and is then done' {
        Set-DFUserPathValue -Value 'C:\mine;%USERPROFILE%\x'
        $tool = New-TestTool
        $plan = Get-DFToolSetupPlan -Tool $tool
        Get-TestLine $plan | Should -Be "desktop DESK_DIR = $script:Data", "desktop adds $(Format-DFHomePath $script:Bin) to the end of your user Path"
        Get-DFDesktopEnvValue -Name DESK_DIR | Should -BeNullOrEmpty
        (Invoke-DFToolSetupPlan -Tool $tool -Plan $plan).State | Should -Be 'ready'
        Get-DFDesktopEnvValue -Name DESK_DIR | Should -Be $script:Data
        Get-DFUserPathValue | Should -Be "C:\mine;%USERPROFILE%\x;$script:Bin"
        Get-TestArtifact | Should -Be 'desktopPath', 'desktopVariable'
        Should -Invoke Send-DFEnvironmentChange -Times 1 -Exactly
        (Get-DFToolSetupPlan -Tool $tool).Done | Should -BeTrue
    }
    It "doesn't bring back what you removed yourself" {
        $tool = New-TestTool
        $null = Invoke-TestRun $tool
        Remove-DFDesktopEnvValue -Name DESK_DIR; Set-DFUserPathValue -Value 'C:\mine'
        (Get-DFToolSetupPlan -Tool $tool).Done | Should -BeTrue
        $notes = @(Get-DFDesktopEnvNote -Tool $tool)
        $notes.Count | Should -Be 2
        $notes | Should -Match 'Install-DFTool desk -Redo (sets|adds) it$'
        $null = Invoke-DFToolSetupPlan -Tool $tool -Plan (Get-DFToolSetupPlan -Tool $tool -Redo)
        Get-DFDesktopEnvValue -Name DESK_DIR | Should -Be $script:Data
        Get-DFUserPathValue | Should -Be "C:\mine;$script:Bin"
    }
    It 'still notes what is missing when the record cannot be read' {
        $record = Get-DFMachineRecordPath
        $null = New-Item -ItemType File -Force $record -Value '{ broken'
        $notes = @(Get-DFDesktopEnvNote -Tool (New-TestTool) 3>$null)
        $notes.Count | Should -Be 2
        $notes | Should -Match 'Initialize-DFTool desk (sets|adds) it$'
    }
    It 'does not record what another tool set, and a failed write keeps that tool''s record' {
        $theirs = [pscustomobject]@{ tool = 'other'; value = 'C:\gone'; since = 'earlier' }
        Save-DFDesktopEnvState -State ([pscustomobject]@{ Vars = @{ DESK_DIR = $theirs }; Path = @{} })
        Set-DFDesktopEnvValue -Name DESK_DIR -Value $script:Data
        $null = Invoke-TestRun (New-TestTool)
        (Read-DFDesktopEnvState).Vars['DESK_DIR'].tool | Should -Be 'other'
        Remove-DFDesktopEnvValue -Name DESK_DIR
        Mock Set-DFDesktopEnvValue { throw 'access denied' }
        $plan = @(Get-DFDesktopEnvPlan -Tool (New-TestTool))
        Write-DFDesktopEnvPlan -Plan $plan -State (Read-DFDesktopEnvState) -ErrorAction SilentlyContinue
        $plan.Action | Should -Be 'Failed'
        (Read-DFDesktopEnvState).Vars['DESK_DIR'].since | Should -Be 'earlier'
    }
    It 'writes nothing when it cannot be recorded' {
        Mock Save-DFDesktopEnvState { throw 'disk full' }
        $run = Invoke-TestRun (New-TestTool)
        $run.State | Should -Be 'not-set-up'
        $run.Reason | Should -Match 'disk full'
        Get-DFDesktopEnvValue -Name DESK_DIR | Should -BeNullOrEmpty
        Get-DFUserPathValue | Should -BeNullOrEmpty
    }
    It 'never writes a folder that is not a full path' {
        $relative = ConvertTo-DFToolRecord ([pscustomobject]@{ name = 'deskr'; executable = 'deskr.exe'; desktopPath = @([pscustomobject]@{ path = 'relative/bin' }) })
        (Get-DFDesktopPathPlan -Tool $relative 3>$null).Action | Should -Be 'Skipped'
    }
    It 'leaves alone, and does not record, what is already there' {
        Set-DFDesktopEnvValue -Name DESK_DIR -Value "$script:Data\"
        Set-DFUserPathValue -Value "$script:Bin\"
        $tool = New-TestTool
        (Get-DFToolSetupPlan -Tool $tool).Steps.Count | Should -Be 0
        $null = Invoke-TestRun $tool
        Get-TestArtifact | Should -BeNullOrEmpty
        Get-DFUserPathValue | Should -Be "$script:Bin\"
    }
    It 'keeps a value of yours, says so, and adds no folder the tool would not use' {
        $theirs = ConvertTo-DFPath (Join-Path $TestDrive 'theirs')
        Set-DFDesktopEnvValue -Name DESK_DIR -Value $theirs
        $tool = New-TestTool
        $plan = Get-DFToolSetupPlan -Tool $tool
        $plan.Steps.Count | Should -Be 0
        Get-TestLine $plan | Should -Be "keeps your DESK_DIR = $theirs for desktop apps", "keeps your Path as it is: desk doesn't use $(Format-DFHomePath $script:Bin)"
        $null = Invoke-TestRun $tool
        Get-DFDesktopEnvValue -Name DESK_DIR | Should -Be $theirs
        (Get-DFToolSetupPlan -Tool $tool).Done | Should -BeTrue
        Should -Invoke Write-Host -Times 0
    }
    It 'sets no variable when the tool follows your data: desktop apps find it as before' {
        $null = New-Item -ItemType File -Force (Join-Path $script:DFTestNativeRoot 'HOME' '.desk' 'cfg')
        $tool = New-TestTool
        (Invoke-TestRun $tool Follow).State | Should -Be 'ready'
        Get-DFDesktopEnvValue -Name DESK_DIR | Should -BeNullOrEmpty
        Get-DFUserPathValue | Should -Be $script:Bin
        Get-DFDesktopEnvNote -Tool $tool -Skip (Get-DFDesktopEnvSkip -Tool $tool -Linked (Get-DFToolLinkedVar -Name desk)) | Should -BeNullOrEmpty
    }
    It 'writes nothing that contradicts a variable you set yourself in the shell' {
        $Env:DESK_DIR = ConvertTo-DFPath (Join-Path $TestDrive 'mine')
        $tool = New-TestTool
        $null = Invoke-TestRun $tool
        Get-DFDesktopEnvSkip -Tool $tool | Should -Be 'DESK_DIR'
        Get-DFDesktopEnvValue -Name DESK_DIR | Should -BeNullOrEmpty
        Get-DFUserPathValue | Should -BeNullOrEmpty
    }
    It 'names the copy desktop apps find first' {
        $other = ConvertTo-DFPath (Join-Path $TestDrive 'other')
        $null = New-Item -ItemType File -Force "$other/desk.exe"
        Set-DFUserPathValue -Value $other
        (Get-TestLine (Get-DFToolSetupPlan -Tool (New-TestTool)))[1] | Should -Match 'to the end of your user Path; desktop apps still find desk in .*other first$'
    }
    It 'DesktopConfig = $false writes nothing and notes nothing' {
        Set-DFTestConfig @{ DesktopConfig = $false }
        $tool = New-TestTool
        $null = Invoke-TestRun $tool
        Get-DFDesktopEnvValue -Name DESK_DIR | Should -BeNullOrEmpty
        Get-DFDesktopEnvNote -Tool $tool | Should -BeNullOrEmpty
        Set-DFTestConfig $null
        (Get-DFToolSetupPlan -Tool $tool).Steps.Count | Should -Be 2
    }
    It 'reads no registry for a tool that suggests nothing' {
        Mock Get-DFDesktopEnvValue {}
        $null = Get-DFToolSetupPlan -Tool (New-TestTool @{ })
        Should -Invoke Get-DFDesktopEnvValue -Times 1
        $plain = New-TestTool; $plain.desktop = @(); $plain.desktopPath = @()
        Mock Get-DFUserPathValue {}
        (Get-DFSetupDesktop -Tool $plain -Entry @{}).Steps.Count | Should -Be 0
        Should -Invoke Get-DFUserPathValue -Times 0 -Exactly
    }
    It 'a value the installer set after the plan was made is kept' {
        $tool = New-TestTool
        $plan = Get-DFToolSetupPlan -Tool $tool
        Set-DFDesktopEnvValue -Name DESK_DIR -Value 'C:\installer'
        $null = Invoke-DFToolSetupPlan -Tool $tool -Plan $plan
        Get-DFDesktopEnvValue -Name DESK_DIR | Should -Be 'C:\installer'
        Get-DFUserPathValue | Should -BeNullOrEmpty
    }
    It 'when one write fails, the other is undone too, and a second run does both' {
        $tool = New-TestTool
        Mock Set-DFUserPathValue { throw 'access denied' }
        $run = Invoke-TestRun $tool
        $run.State | Should -Be 'not-set-up'
        $run.Step | Should -Be "add $(Format-DFHomePath $script:Bin) to the user Path"
        $run.Reason | Should -Match 'access denied'
        $run.Report.Undone | Should -Contain '1 desktop setting'
        Get-DFDesktopEnvValue -Name DESK_DIR | Should -BeNullOrEmpty
        (Get-DFMachineRecordState).Tools[$tool.name]['artifacts'] | Should -BeNullOrEmpty
        Mock Set-DFUserPathValue { Set-DFDesktopEnvValue -Name Path -Value $Value }
        $plan = Get-DFToolSetupPlan -Tool $tool
        $plan.Steps.Action | Should -Be 'DesktopVariable', 'DesktopPath'
        (Invoke-DFToolSetupPlan -Tool $tool -Plan $plan).State | Should -Be 'ready'
        Get-DFUserPathValue | Should -Be $script:Bin
    }
    It 'a tool that was ready stays ready when only a desktop write fails, and is offered it again' {
        Set-DFTestConfig @{ DesktopConfig = $false }
        $tool = New-TestTool
        $null = Invoke-TestRun $tool
        Set-DFTestConfig $null
        Mock Set-DFDesktopEnvValue { throw 'access denied' }
        $run = Invoke-TestRun $tool
        "$($run.State) $($run.Step)" | Should -Be 'ready set DESK_DIR for desktop apps'
        (Get-DFToolSetupPlan -Tool $tool).Steps.Action | Should -Contain 'DesktopVariable'
    }
    It 'Install-DFTool lists it with -WhatIf without writing, then writes it; Remove-DFDesktopEnv undoes it' {
        $tools = Join-Path $TestDrive 'Tools'; $null = New-Item -ItemType Directory -Force $tools
        @{ name = 'desk'; executable = 'desk.exe'; desktop = @('DESK_DIR'); xdg = @{ method = 'env'; vars = @{ DESK_DIR = '${XDG_DATA_HOME}/desk' }; native = @{ DESK_DIR = @() } } } |
            ConvertTo-Json -Depth 8 | Set-Content (Join-Path $tools 'desk.json')
        Mock Test-DFToolAvailable { $true }
        Mock Test-DFInteractiveHost { $false }
        Mock Write-DFConflictNotice {}
        $lines = [System.Collections.Generic.List[string]]::new()
        Mock Write-Host { $lines.Add("$Object") }
        Install-DFTool desk -WhatIf -ToolsPath $tools 3>$null
        $lines -join "`n" | Should -Match 'desktop DESK_DIR = '
        $lines -join "`n" | Should -Match 'Windows user environment'
        Get-DFDesktopEnvValue -Name DESK_DIR | Should -BeNullOrEmpty
        (Install-DFTool desk -PassThru -ToolsPath $tools 3>$null).Result | Should -Be 'SetUp'
        Get-DFDesktopEnvValue -Name DESK_DIR | Should -Be $script:Data
        (Remove-DFDesktopEnv desk -Confirm:$false).Action | Should -Be 'Removed'
        Get-DFDesktopEnvValue -Name DESK_DIR | Should -BeNullOrEmpty
    }
}
