#Requires -Version 7.2
# What Initialize-DFTool puts back, on every way out (E8 in docs/superpowers/specs/2027-01-01-set-up-existing-tools-design.md).
Set-StrictMode -Version Latest
BeforeAll {
    . "$PSScriptRoot/TestSupport.ps1"
    foreach ($f in Get-DFTestModuleFile) { . $f }
    $script:Change = {
        $Env:DFS_NEW = 'new'; $Env:DFS_OLD = 'changed'; Set-DFProcessVariable -Name DFS_GONE -Value $null; $Env:Path += ';C:\dfs'
        $global:VerbosePreference = 'Continue'; Set-Location $TestDrive
        (Get-DFEnvState).Written['DFS_NEW'] = 'new'; (Get-DFEnvState).Kept['x'] = @{ y = 'z' }
        Set-DFToolLinkState -Name dfs -Links @([pscustomobject]@{ key = 'a' })
        $script:DFNewSetupNotes.Add([pscustomobject]@{ Tool = 'dfs'; Text = 't' })
        $script:DFSessionConfig = @{ Tools = @('dfs') }
    }
    function Get-Now {
        "$Env:DFS_OLD|$(Test-Path Env:DFS_NEW)|$Env:DFS_GONE|$($Env:Path)|$global:VerbosePreference|$(Get-Location)|$((Get-DFEnvState).Written.Keys -join ',')|$((Get-DFEnvState).Kept.Keys -join ',')|" +
        "$(@((Get-Variable DFToolLinks -Scope Script -ValueOnly -ErrorAction Ignore)?['dfs'] | Where-Object { $_ }).Count)|$($script:DFNewSetupNotes.Count)|$($script:DFSessionConfig.Keys -join ',')"
    }
}
Describe 'Invoke-DFShellAsItWas' {
    BeforeEach { $Env:DFS_OLD = 'old'; $Env:DFS_GONE = 'here'; Set-DFTestConfig $null; $script:Before = Get-Now; $script:SavedPath = $Env:Path }
    AfterEach { foreach ($name in 'DFS_OLD', 'DFS_GONE', 'DFS_NEW') { Set-DFProcessVariable -Name $name -Value $null }; $Env:Path = $script:SavedPath; $global:VerbosePreference = 'SilentlyContinue'; Set-DFToolLinkState -Name dfs; $script:DFNewSetupNotes.Clear(); Set-DFTestConfig $null }

    It 'puts everything back, and passes the result on' {
        Invoke-DFShellAsItWas { . $script:Change; 'result' } | Should -Be 'result'
        Get-Now | Should -Be $script:Before
    }
    It 'after an error' { { Invoke-DFShellAsItWas { . $script:Change; throw 'x' } } | Should -Throw 'x'; Get-Now | Should -Be $script:Before }
    It 'when the reader of its output stops' { Invoke-DFShellAsItWas { . $script:Change; 1..5 } | Select-Object -First 1 | Should -Be 1; Get-Now | Should -Be $script:Before }
    It 'when it''s interrupted, as Ctrl+C does' {
        $shell = [powershell]::Create()
        try {
            $null = $shell.AddScript({
                param($Root)
                . "$Root/tests/TestSupport.ps1" 2>$null; foreach ($f in Get-DFTestModuleFile) { . $f }
                Invoke-DFShellAsItWas { $Env:DFS_NEW = 'new'; $Env:DFS_OLD = 'changed'; $Env:DFS_STARTED = '1'; Start-Sleep 60 }
            }).AddArgument((Split-Path $PSScriptRoot))
            $null = $shell.BeginInvoke()
            $until = [DateTime]::Now.AddSeconds(40)
            while (-not $Env:DFS_STARTED -and [DateTime]::Now -lt $until) { Start-Sleep -Milliseconds 50 }
            "$Env:DFS_OLD" | Should -Be 'changed'
            $shell.Stop()
            "$Env:DFS_OLD|$(Test-Path Env:DFS_NEW)|$(Test-Path Env:DFS_STARTED)" | Should -Be 'old|False|False'
        } finally { $shell.Dispose(); Set-DFProcessVariable -Name DFS_STARTED -Value $null }
    }
}
Describe 'Set-DFProcessVariable' {
    It 'removes a variable for $null, and doesn''t leave an empty one' {
        $Env:DFS_X = 'x'; Set-DFProcessVariable -Name DFS_X -Value $null; Test-Path Env:DFS_X | Should -BeFalse
        Set-DFProcessVariable -Name DFS_X -Value 'y'; $Env:DFS_X | Should -Be 'y'; Set-DFProcessVariable -Name DFS_X -Value $null
    }
}
