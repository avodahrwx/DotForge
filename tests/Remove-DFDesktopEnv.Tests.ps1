BeforeAll {
    . "$PSScriptRoot/TestSupport.ps1"
    foreach ($f in Get-DFTestModuleFile) { . $f }
}

# Taking desktop variables back out: only what DotForge wrote, only while unchanged.
Describe 'Remove-DFDesktopEnv' -Skip:(-not $IsWindows) {
    BeforeEach {
        Set-DFTestXdg
        Remove-Item -LiteralPath (Get-DFMachineRecordPath) -Force -ErrorAction Ignore
        Mock Send-DFEnvironmentChange { }
        Mock Write-Host { }
        Set-DFDesktopEnvValue -Name DESK_A -Value 'C:\one'
        Set-DFDesktopEnvValue -Name DESK_B -Value 'C:\two'
        Save-DFDesktopEnvState -State ([pscustomobject]@{ Vars = @{
            DESK_A = [pscustomobject]@{ tool = 'deska'; value = 'C:\one'; since = 'x' }
            DESK_B = [pscustomobject]@{ tool = 'deskb'; value = 'C:\two'; since = 'x' }
        }; Path = @{} })
    }
    AfterEach {
        Remove-Item -LiteralPath (Get-DFDesktopEnvKey) -Recurse -Force -ErrorAction Ignore
        Restore-DFTestXdg
    }

    It 'removes a variable DotForge wrote, and its record, broadcasting once' {
        $result = @(Remove-DFDesktopEnv -Name deska -Confirm:$false)
        $result.Action | Should -Be 'Removed'
        Get-DFDesktopEnvValue -Name DESK_A | Should -BeNullOrEmpty
        Get-DFDesktopEnvValue -Name DESK_B | Should -Be 'C:\two'
        @((Read-DFDesktopEnvState).Vars.Keys) | Should -Be @('DESK_B')
        Should -Invoke Send-DFEnvironmentChange -Times 1 -Exactly
    }
    It 'without -Name, removes every variable DotForge wrote' {
        $null = Remove-DFDesktopEnv -Confirm:$false
        Get-DFDesktopEnvValue -Name DESK_B | Should -BeNullOrEmpty
        (Read-DFDesktopEnvState).Vars.Count | Should -Be 0
    }
    It 'leaves a variable you changed since, says so, and forgets it' {
        Set-DFDesktopEnvValue -Name DESK_A -Value 'C:\mine'
        $result = Remove-DFDesktopEnv -Name deska -Confirm:$false
        $result.Action | Should -Be 'Changed'
        Get-DFDesktopEnvValue -Name DESK_A | Should -Be 'C:\mine'
        (Read-DFDesktopEnvState).Vars.ContainsKey('DESK_A') | Should -BeFalse
        Should -Invoke Write-Host -ParameterFilter { "$Object" -match 'DESK_A' -and "$Object" -match 'mine' }
        Should -Invoke Send-DFEnvironmentChange -Times 0 -Exactly
    }
    It 'a variable that can''t be removed is Failed and stays recorded' {
        Mock Remove-DFDesktopEnvValue { throw 'access denied' }
        $result = @(Remove-DFDesktopEnv -Name deska -Confirm:$false -ErrorAction SilentlyContinue -ErrorVariable failure)
        $result.Action | Should -Be 'Failed'
        "$failure" | Should -Match 'DESK_A.*access denied'
        (Read-DFDesktopEnvState).Vars['DESK_A'].tool | Should -Be 'deska'
        Should -Invoke Send-DFEnvironmentChange -Times 0 -Exactly
    }
    It 'never removes the variable Path, even when a record names it' {
        Set-DFUserPathValue -Value 'C:\x'
        Save-DFDesktopEnvState -State ([pscustomobject]@{ Vars = @{ path = [pscustomobject]@{ tool = 'deska'; value = 'C:\x'; since = 'x' } }; Path = @{} })
        $result = @(Remove-DFDesktopEnv -Name deska -Confirm:$false)
        Get-DFUserPathValue | Should -Be 'C:\x'
        $result.Action | Should -Be 'Changed'
        (Read-DFDesktopEnvState).Vars.Count | Should -Be 0
        Should -Invoke Send-DFEnvironmentChange -Times 0 -Exactly
    }
    It '-WhatIf removes nothing' {
        $null = Remove-DFDesktopEnv -Name deska -WhatIf
        Get-DFDesktopEnvValue -Name DESK_A | Should -Be 'C:\one'
        (Read-DFDesktopEnvState).Vars.ContainsKey('DESK_A') | Should -BeTrue
    }
    It 'does nothing, and says why, when the state can''t be read' {
        Set-Content -LiteralPath (Get-DFMachineRecordPath) '{ bad'
        { Remove-DFDesktopEnv -Name deska -Confirm:$false -ErrorAction Stop 3>$null } | Should -Throw '*tools.json*'
        Get-DFDesktopEnvValue -Name DESK_A | Should -Be 'C:\one'
    }

    Context 'Path entries' {
        BeforeEach {
            $script:PFolder = ConvertTo-DFPath (Join-Path $TestDrive 'pathdesk')
            $record = [pscustomobject]@{ tool = 'pathdesk'; since = 'x' }
            Save-DFDesktopEnvState -State ([pscustomobject]@{ Vars = @{}; Path = @{ $script:PFolder = $record } })
        }
        It 'removes a Path entry DotForge added, wherever it now is' {
            Set-DFUserPathValue -Value "$($script:PFolder);C:\x"
            $result = Remove-DFDesktopEnv -Name pathdesk -Confirm:$false
            Get-DFUserPathValue | Should -Be 'C:\x'
            $result.Kind | Should -Be 'Path'
            $result.Name | Should -Be 'Path'
            $result.Value | Should -Be $script:PFolder
            $result.Current | Should -Be $script:PFolder
            $result.Action | Should -Be 'Removed'
            (Read-DFDesktopEnvState).Path.Count | Should -Be 0
            Should -Invoke Send-DFEnvironmentChange -Times 1 -Exactly
        }
        It 'removes only one occurrence' {
            Set-DFUserPathValue -Value "C:\x;$($script:PFolder);$($script:PFolder)"
            $null = Remove-DFDesktopEnv -Name pathdesk -Confirm:$false
            Get-DFUserPathValue | Should -Be "C:\x;$($script:PFolder)"
        }
        It 'removes the segment DotForge wrote, not an earlier one of yours the junction points at' {
            $target = Join-Path $TestDrive 'installation'
            New-Item -ItemType Directory -Force $target | Out-Null
            New-Item -ItemType Junction -Path $script:PFolder -Target $target | Out-Null
            try {
                Set-DFUserPathValue -Value "$target;C:\x;$($script:PFolder)"
                $result = Remove-DFDesktopEnv -Name pathdesk -Confirm:$false
                Get-DFUserPathValue | Should -Be "$target;C:\x"
                $result.Current | Should -Be $script:PFolder
            } finally { [IO.Directory]::Delete($script:PFolder) }
        }
        It 'leaves a segment of yours that only reaches the folder through the junction' {
            $target = Join-Path $TestDrive 'installation'
            New-Item -ItemType Directory -Force $target | Out-Null
            New-Item -ItemType Junction -Path $script:PFolder -Target $target | Out-Null
            try {
                Set-DFUserPathValue -Value "$target;C:\x"
                # DotForge's own segment is gone: only the junction target remains, and that is the user's.
                $result = Remove-DFDesktopEnv -Name pathdesk -Confirm:$false
                Get-DFUserPathValue | Should -Be "$target;C:\x"
                $result.Action | Should -Be 'Removed'
                $result.Current | Should -BeNullOrEmpty
                (Read-DFDesktopEnvState).Path.Count | Should -Be 0
                Should -Invoke Send-DFEnvironmentChange -Times 0 -Exactly
            } finally { [IO.Directory]::Delete($script:PFolder) }
        }
        It 'a Path that can''t be written: Failed, the entry stays recorded, nothing broadcast' {
            Set-DFUserPathValue -Value "$($script:PFolder);C:\x"
            Mock Set-DFUserPathValue { throw 'access denied' }
            $result = @(Remove-DFDesktopEnv -Name pathdesk -Confirm:$false -ErrorAction SilentlyContinue -ErrorVariable failure)
            $result.Action | Should -Be 'Failed'
            "$failure" | Should -Match 'user Path.*access denied'
            (Read-DFDesktopEnvState).Path[$script:PFolder].tool | Should -Be 'pathdesk'
            Should -Invoke Send-DFEnvironmentChange -Times 0 -Exactly
        }
        It 'an entry already gone is Removed with nothing to write' {
            Set-DFUserPathValue -Value 'C:\x'
            $result = Remove-DFDesktopEnv -Name pathdesk -Confirm:$false
            $result.Action | Should -Be 'Removed'
            $result.Current | Should -BeNullOrEmpty
            Get-DFUserPathValue | Should -Be 'C:\x'
            (Read-DFDesktopEnvState).Path.Count | Should -Be 0
            Should -Invoke Send-DFEnvironmentChange -Times 0 -Exactly
        }
        It 'never removes an entry it didn''t record' {
            Save-DFDesktopEnvState -State ([pscustomobject]@{ Vars = @{}; Path = @{} })
            Set-DFUserPathValue -Value "C:\x;$($script:PFolder)"
            $null = Remove-DFDesktopEnv -Name pathdesk -Confirm:$false
            Get-DFUserPathValue | Should -Be "C:\x;$($script:PFolder)"
            Should -Invoke Write-Host -ParameterFilter { "$Object" -eq 'DotForge set no desktop variables or Path entries for these tools.' }
        }
        It 'lists the Path entry in the -WhatIf action and removes nothing' {
            Set-DFUserPathValue -Value "C:\x;$($script:PFolder)"
            $null = Remove-DFDesktopEnv -Name pathdesk -WhatIf
            Get-DFUserPathValue | Should -Be "C:\x;$($script:PFolder)"
            (Read-DFDesktopEnvState).Path.Count | Should -Be 1
        }
    }
}
