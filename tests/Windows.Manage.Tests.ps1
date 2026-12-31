# The windows source: Windows' own optional features, through DISM. No test runs DISM or reads the real registry.
BeforeAll {
    . "$PSScriptRoot/TestSupport.ps1"
    foreach ($f in Get-DFTestModuleFile) { . $f }
    . "$PSScriptRoot/../Tools/windows.manage.ps1"
    $script:Manager = (Import-DFToolDb -Name windows -Force)['windows']
    function Get-TestPackage([string]$Id, [string]$Version, [int]$State) { [pscustomobject]@{ Id = $Id; Package = "X-Package~31bf3856ad364e35~amd64~~$Version"; State = $State } }
}

Describe 'the features Windows has installed' {
    It 'lists one that has an installed version, with its newest one' {
        Mock Get-DFWindowsFeaturePackage {
            Get-TestPackage 'A~~~~0.0.1.0' '10.0.26100.1' 0x50   # replaced by the next one
            Get-TestPackage 'A~~~~0.0.1.0' '10.0.26100.9' 0x70
            Get-TestPackage 'A~~~~0.0.1.0' '10.0.26100.10' 0x70
        }
        $rows = @(Get-DFWindowsInstalled -Manager $script:Manager)
        $rows.Count | Should -Be 1
        $rows[0].Id | Should -Be 'A~~~~0.0.1.0'
        $rows[0].Installed | Should -Be '10.0.26100.10'
        ($rows[0].PSObject.Properties.Name | Sort-Object) -join ',' | Should -Be 'Available,Id,Installed'
    }
    It 'counts state <state> as installed: <installed>' -ForEach @(
        @{ state = 0x00; installed = $false }, @{ state = 0x40; installed = $false }, @{ state = 0x50; installed = $false }
        @{ state = 0x60; installed = $true }, @{ state = 0x70; installed = $true }, @{ state = 0x80; installed = $true }
    ) {
        Mock Get-DFWindowsFeaturePackage { Get-TestPackage 'A~~~~0.0.1.0' '10.0.1.1' $state }
        [bool]@(Get-DFWindowsInstalled -Manager $script:Manager) | Should -Be $installed
    }
}

Describe 'the windows manager' {
    BeforeEach {
        $script:ExitCode = 0
        Mock Invoke-DFManagerCommand { [pscustomobject]@{ ExitCode = $script:ExitCode; Output = 'out' } }
        $script:Block = $script:Manager.installs[0]
    }
    It 'needs administrator rights, and has no update of its own' {
        $script:Block.elevate | Should -BeTrue
        (Invoke-DFManagerBatch -Operation update -Manager $script:Manager -Block $script:Block -Ids 'A').Output | Should -Be "can't update through windows"
        Should -Invoke Invoke-DFManagerCommand -Times 0
    }
    It 'runs DISM for each feature, and never lets it restart Windows' -ForEach @(@{ operation = 'install'; verb = '/Add-Capability' }, @{ operation = 'remove'; verb = '/Remove-Capability' }) {
        $null = Invoke-DFManagerBatch -Operation $operation -Manager $script:Manager -Block $script:Block -Ids 'A', 'B'
        foreach ($id in 'A', 'B') {
            Should -Invoke Invoke-DFManagerCommand -Times 1 -Exactly -ParameterFilter { $Argv[0] -eq 'dism.exe' -and '/NoRestart' -in $Argv -and $verb -in $Argv -and "/CapabilityName:$id" -in $Argv }
        }
    }
    It 'is done when Windows only has to restart, and says so' {
        $script:ExitCode = 3010
        $result = Invoke-DFManagerBatch -Operation install -Manager $script:Manager -Block $script:Block -Ids 'A' -WarningVariable warned 3>$null
        $result.ExitCode | Should -Be 0
        "$warned" | Should -Match 'restart Windows to finish installing A'
    }
    It 'says what a known exit code means, also when only the code came back' {
        $script:ExitCode = -2145123272
        (Invoke-DFManagerBatch -Operation install -Manager $script:Manager -Block $script:Block -Ids 'A').Output | Should -Match "^Windows Update can't be reached"
    }
    It 'fails on any other exit code' {
        $script:ExitCode = 87
        (Invoke-DFManagerBatch -Operation install -Manager $script:Manager -Block $script:Block -Ids 'A').ExitCode | Should -Be 87
    }
}
