BeforeAll {
    # Why the setup step failed, if it did.
    function Invoke-RecordSetup { (Invoke-DFToolSetupPlan -Tool $script:Record -Plan (Get-DFToolSetupPlan -Tool $script:Record -ToolsPath $script:Tools) -ToolsPath $script:Tools).Reason }
    . "$PSScriptRoot/TestSupport.ps1"
    foreach ($f in Get-DFTestModuleFile) { . $f }
    $script:Tools = Join-Path $PSScriptRoot '..' 'Tools'
    # Loaded first, so each mock below outlives the companion dot-sourcing the real function.
    . (Join-Path $script:Tools 'inshellisense' 'common.ps1')

    function New-TestResource {
        param([string]$Version = '1.0.0')
        New-DFDirectory (Join-Path $script:IsHome 'spec') | Out-Null
        New-DFDirectory (Join-Path $script:IsHome 'init' 'pwsh') | Out-Null
        Set-Content (Join-Path $script:IsHome 'init' 'pwsh' 'init.ps1') '$global:DFTestIsStarted = $true'
        Set-Content (Join-Path $script:IsHome 'version.txt') $Version
    }
}

Describe 'inshellisense resources' {
    BeforeEach {
        Set-DFTestXdg; Reset-DFTestSession; Set-DFTestConfig $null
        $script:IsHome = Join-Path $TestDrive "is-$(New-Guid)"
        $script:SavedIsTerm = $Env:ISTERM
        $Env:ISTERM = $null
        Remove-Item (Get-DFMachineRecordPath), (Join-Path $Env:XDG_CONFIG_HOME 'inshellisense') -Recurse -Force -ErrorAction Ignore
        # Never the real ~\.inshellisense, and never the real program.
        Mock Get-DFInshellisenseHome { $script:IsHome }
        Mock Get-DFInshellisenseCommand { 'C:\none\is.cmd' }
        Mock Get-DFInshellisenseVersion { '1.0.0' }
        Mock Invoke-DFBoundedProcess { New-TestResource; [pscustomobject]@{ Lines = @(); ExitCode = 0 } }
        Mock Write-Host { }
        # What the companion's one-time setup and load run, without a whole session.
        $script:Record = ConvertTo-DFToolRecord (Get-Content (Join-Path $script:Tools 'inshellisense.json') -Raw | ConvertFrom-Json)
    }
    AfterEach {
        $Env:ISTERM = $script:SavedIsTerm
        Remove-DFTestGlobal -Function Start-DFInshellisense
        Remove-Variable DFTestIsStarted -Scope Global -ErrorAction Ignore
        Restore-DFTestXdg; Set-DFTestConfig $null
    }

    Context 'state' {
        It 'is Missing without version.txt, which inshellisense writes last' {
            Get-DFInshellisenseState | Should -Be 'Missing'
            New-DFDirectory (Join-Path $script:IsHome 'spec') | Out-Null
            Get-DFInshellisenseState | Should -Be 'Missing'
        }
        It 'is Ready when the versions match and Outdated when they differ' {
            New-TestResource
            Get-DFInshellisenseState | Should -Be 'Ready'
            New-TestResource -Version '0.9.0'
            Get-DFInshellisenseState | Should -Be 'Outdated'
        }
        It 'counts an unknown installed version as current' {
            Mock Get-DFInshellisenseVersion { }
            New-TestResource -Version '0.9.0'
            Get-DFInshellisenseState | Should -Be 'Ready'
        }
    }

    Context 'setup' {
        It 'unpacks missing resources, seeds rc.toml and records what it created' {
            Invoke-RecordSetup | Should -BeNullOrEmpty
            Should -Invoke Invoke-DFBoundedProcess -Times 1 -Exactly -ParameterFilter { "$ArgumentList" -eq 'init pwsh' }
            Get-DFInshellisenseState | Should -Be 'Ready'
            Test-Path (Join-Path $Env:XDG_CONFIG_HOME 'inshellisense' 'rc.toml') | Should -BeTrue
            $actions = (Get-DFToolSetupState).inshellisense.actions
            ($actions | Where-Object type -eq 'inshellisenseResources').path | Should -Be $script:IsHome
        }
        It 'leaves current resources of yours alone and does not record them as its own' {
            New-TestResource
            Invoke-DFToolCompanion -Tool $script:Record -ToolsPath $script:Tools
            Should -Invoke Invoke-DFBoundedProcess -Times 0 -Exactly
            (Get-DFToolSetupState).inshellisense.actions.type | Should -Not -Contain 'inshellisenseResources'
        }
        It 'records nothing when unpacking fails, so the next run tries again' {
            Mock Invoke-DFBoundedProcess { [pscustomobject]@{ Lines = @(); ExitCode = 1 } }
            Invoke-RecordSetup | Should -Match 'is reinit'
            (Get-DFToolSetupState).PSObject.Properties['inshellisense'] | Should -BeNullOrEmpty
        }
    }

    Context 'later loads' {
        BeforeEach { Complete-DFToolSetup -Name 'inshellisense' }

        It 'refreshes the resources once after an update' {
            New-TestResource -Version '0.9.0'
            Invoke-DFToolCompanion -Tool $script:Record -ToolsPath $script:Tools
            Invoke-DFToolCompanion -Tool $script:Record -ToolsPath $script:Tools
            Should -Invoke Invoke-DFBoundedProcess -Times 1 -Exactly
            Get-DFInshellisenseState | Should -Be 'Ready'
        }
        It 'does not bring back resources you deleted' {
            Invoke-DFToolCompanion -Tool $script:Record -ToolsPath $script:Tools
            Should -Invoke Invoke-DFBoundedProcess -Times 0 -Exactly
            Test-Path $script:IsHome | Should -BeFalse
        }
    }

    Context 'Start-DFInshellisense' {
        BeforeEach {
            Mock Test-DFInteractiveHost { $true }
            Mock Test-DFReplStart { $true }
            Complete-DFToolSetup -Name 'inshellisense'
            New-TestResource
            Invoke-DFToolCompanion -Tool $script:Record -ToolsPath $script:Tools
        }

        It 'runs the unpacked startup script' {
            Start-DFInshellisense
            $global:DFTestIsStarted | Should -BeTrue
        }
        It 'does nothing inside an inshellisense session' {
            $Env:ISTERM = '1'
            Start-DFInshellisense
            Get-Variable DFTestIsStarted -Scope Global -ErrorAction Ignore | Should -BeNullOrEmpty
        }
        It 'does nothing in a pwsh started to run a script' {
            Mock Test-DFReplStart { $false }
            Start-DFInshellisense
            Get-Variable DFTestIsStarted -Scope Global -ErrorAction Ignore | Should -BeNullOrEmpty
        }
        It 'warns instead of running a script that would close the shell when the resources are outdated' {
            New-TestResource -Version '0.9.0'
            "$(Start-DFInshellisense 3>&1)" | Should -Match 'is reinit'
            Get-Variable DFTestIsStarted -Scope Global -ErrorAction Ignore | Should -BeNullOrEmpty
        }
    }
}

Describe 'inshellisense version' {
    It 'reads the npm package beside the is command, without running it' {
        Mock Get-DFInshellisenseCommand { Join-Path $TestDrive 'npm' 'is.cmd' }
        $package = Join-Path $TestDrive 'npm' 'node_modules' '@microsoft' 'inshellisense'
        Get-DFInshellisenseVersion | Should -BeNullOrEmpty
        New-DFDirectory $package | Out-Null
        Set-Content (Join-Path $package 'package.json') '{ "version": "2.3.4" }'
        Get-DFInshellisenseVersion | Should -Be '2.3.4'
    }
}
