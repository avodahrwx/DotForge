#Requires -Version 7.2
# The Service step (Setup/DFSetupService.ps1): starts a service a tool brings. No test touches a real service or package manager.
BeforeAll {
    . "$PSScriptRoot/TestSupport.ps1"
    foreach ($f in Get-DFTestModuleFile) { . $f }
    function Set-TestRecord([string]$Name, [hashtable]$Field = @{}) { (@{ name = $Name; executable = "$Name.exe"; packages = @{ scoop = $Name } } + $Field) | ConvertTo-Json -Depth 8 | Set-Content (Join-Path $script:Tools "$Name.json") }
    function Get-TestInstalled { foreach ($file in $script:Installed) { [pscustomobject]@{ Id = [IO.Path]::GetFileNameWithoutExtension($file); Installed = '1.0'; Available = $null } } }
    function Install-Test([hashtable]$With = @{}) { Install-DFTool svcd @With -PassThru -ToolsPath $script:Tools 3>$null 6>$null }
    foreach ($file in Get-DFSetupFile) { . $file }
}

Describe 'A tool that brings a service' {
    BeforeEach {
        Remove-Item (Join-Path $TestDrive '*') -Recurse -Force -ErrorAction Ignore
        Set-DFTestXdg; Reset-DFTestSession; Set-DFTestConfig $null
        $script:Tools = Join-Path $TestDrive 'Tools'; $null = New-Item -ItemType Directory -Force $script:Tools
        Set-TestRecord scoop @{ installs = @{ from = 'scoop'; install = @('scoop', 'install', '{id}'); remove = @('scoop', 'uninstall', '{id}'); list = 'Get-TestInstalled' } }
        Set-TestRecord svcd @{ setup = @{ service = @{ name = 'svcd'; text = 'starts the server' } } }
        $script:Installed = @('scoop.exe')
        $script:Calls = [System.Collections.Generic.List[string]]::new()
        $script:Service = $null; $script:ServiceExit = 0
        Mock Test-DFToolAvailable { $Executable -in $script:Installed }
        Mock Get-Service { $script:Service }
        Mock Invoke-DFNativeCommand {
            $command = [Text.Encoding]::Unicode.GetString([Convert]::FromBase64String($Argv[-1]))
            $script:Calls.Add($command)
            if ($command -match 'Stop-Service' -and -not $script:ServiceExit) { $script:Service.Status = 'Stopped' }
            elseif (-not $script:ServiceExit) { $script:Service = [pscustomobject]@{ Status = 'Running'; StartType = 'Automatic' } }
            [pscustomobject]@{ ExitCode = $script:ServiceExit; Output = 'access denied' }
        }
        Mock Invoke-DFManagerCommand {
            $script:Calls.Add($Argv -join ' ')
            if ($Argv[1] -eq 'install') { $script:Installed += 'svcd.exe'; $script:Service = [pscustomobject]@{ Status = 'Stopped'; StartType = 'Manual' } }
            else { $script:Installed = @('scoop.exe'); $script:Service = $null }
            [pscustomobject]@{ ExitCode = 0; Output = '' }
        }
        Mock Get-DFElevationMethod { [pscustomobject]@{ Method = 'RunAs'; Executable = $null; Detail = ''; Tool = $null } }
        Mock Update-DFPathFromRegistry {}
        Mock Write-DFConflictNotice {}
        Mock Test-DFInteractiveHost { $false }
    }
    AfterEach { Set-DFTestConfig $null; Restore-DFTestXdg }

    It 'says what starting it means, then installs and starts it' {
        Install-DFTool svcd -WhatIf -ToolsPath $script:Tools 3>$null 6>&1 | Out-String | Should -Match 'service +starts the server'
        $script:Calls | Should -BeNullOrEmpty
        (Install-Test).Result | Should -Be 'Installed'
        $script:Calls[1] | Should -Match 'Set-Service -Name svcd -StartupType Automatic; Start-Service -Name svcd'
        Should -Invoke Invoke-DFNativeCommand -Times 1 -Exactly -ParameterFilter { $Argv[0] -eq 'powershell.exe' -and $Elevation.Method -eq 'RunAs' }
    }
    It 'asks for no administrator rights when the installer started it' {
        Mock Get-Service { [pscustomobject]@{ Status = 'Running'; StartType = 'Automatic' } }
        (Install-Test).Result | Should -Be 'Installed'
        $script:Calls.Count | Should -Be 1
    }
    It 'leaves one that was there already as it is, and says so' {
        $script:Installed += 'svcd.exe'; $script:Service = [pscustomobject]@{ Status = 'Stopped'; StartType = 'Disabled' }
        (Get-DFToolSetupPlan -Tool (Import-DFToolDb -ToolsPath $script:Tools)['svcd']).Notes | Should -Match 'svcd service that is on this PC already'
        $null = Install-Test
        $script:Calls | Should -BeNullOrEmpty
    }
    It 'stops when the program is there without its service, as scoop installs it' {
        $script:Installed += 'svcd.exe'
        $row = Install-Test
        $row.Result | Should -Be 'NotSetUp'
        $row.Detail | Should -Match 'without its Windows service\. Remove that copy'
        $script:Calls | Should -BeNullOrEmpty
    }
    It 'uninstalls it again when the service does not start, with the reason' {
        $script:ServiceExit = 1
        $row = Install-Test
        $row.Result | Should -Be 'Failed'
        $row.Detail | Should -Match 'uninstalled again.*access denied'
        $script:Calls[-1] | Should -Be 'scoop uninstall svcd'
        $script:Installed | Should -Not -Contain 'svcd.exe'
    }
    It 'leaves a service you stopped later alone' {
        $null = Install-Test
        $script:Service = [pscustomobject]@{ Status = 'Stopped'; StartType = 'Disabled' }
        $script:Calls.Clear()
        $null = Install-Test
        $script:Calls | Should -BeNullOrEmpty
    }
    It 'stops a running server before it is uninstalled: <name>' -ForEach @(
        @{ name = 'running'; status = 'Running'; exit = 0; calls = 2 }
        @{ name = 'stopped already'; status = 'Stopped'; exit = 0; calls = 1 }
        @{ name = 'it will not stop'; status = 'Running'; exit = 1; calls = 2 }
    ) {
        $null = Install-Test
        $script:Service = [pscustomobject]@{ Status = $status; StartType = 'Automatic' }; $script:ServiceExit = $exit
        $script:Calls.Clear()
        Mock Find-DFToolSource { [pscustomobject]@{ Tool = 'svcd'; Source = 'scoop'; Id = 'svcd'; Manager = [pscustomobject]@{ name = 'scoop' }; Block = [pscustomobject]@{ remove = @('scoop', 'uninstall', '{id}'); list = 'Get-FakeList'; batch = $false; elevate = $false; restartCode = $null } } }
        $said = Remove-DFTool svcd -Confirm:$false -ToolsPath $script:Tools 3>&1 6>$null
        ($said | Where-Object { $_ -isnot [System.Management.Automation.WarningRecord] }).Result | Should -Be 'Removed'
        $script:Calls.Count | Should -Be $calls
        $script:Calls[-1] | Should -Be 'scoop uninstall svcd'
        [bool]("$said" -match "couldn't stop the svcd service") | Should -Be ([bool]$exit)
    }
}
