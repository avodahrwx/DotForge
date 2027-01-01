BeforeAll {
    . "$PSScriptRoot/TestSupport.ps1"
    foreach ($f in Get-DFTestModuleFile) { . $f }
    function script:New-InstallTools {
        $dir = Join-Path $TestDrive "it-$([guid]::NewGuid().ToString('N').Substring(0,6))"
        New-Item -ItemType Directory $dir | Out-Null
        @{
            scoop = '{ "name": "scoop", "executable": "scoop.cmd", "roles": { "package-manager": { "priority": 30 } }, "installs": { "from": "scoop", "install": ["scoop","install","{id}"], "batch": true } }'
            npm   = '{ "name": "npm", "executable": "npm.cmd", "roles": { "js-package-manager": { "priority": 30 } }, "packages": { "scoop": "nodejs" }, "installs": { "from": "npm", "install": ["npm","i","-g","{id}"], "batch": true } }'
            pnpm  = '{ "name": "pnpm", "executable": "pnpm.cmd", "roles": { "js-package-manager": { "priority": 20 } }, "packages": { "scoop": "pnpm" }, "installs": { "from": "npm", "install": ["pnpm","add","-g","{id}"], "batch": true } }'
            glow  = '{ "name": "glow", "executable": "glow.exe", "packages": { "scoop": "glow" } }'
            ish   = '{ "name": "ish", "executable": "is.cmd", "packages": { "npm": "@microsoft/inshellisense" } }'
        }.GetEnumerator() | ForEach-Object { Set-Content (Join-Path $dir "$($_.Key).json") $_.Value }
        $dir
    }
}

Describe 'Install-DFTool' {
    BeforeEach {
        Remove-Item (Join-Path $TestDrive '*') -Recurse -Force -ErrorAction Ignore
        Set-DFTestXdg; Reset-DFTestSession; Set-DFTestConfig $null
        $script:Tools = New-InstallTools
        $script:Installed = @('scoop.cmd')
        $script:Calls = [System.Collections.Generic.List[string]]::new()
        Mock Test-DFToolAvailable { $Executable -in $script:Installed }
        Mock Invoke-DFManagerCommand {
            $script:Calls.Add($Argv -join ' ')
            # An install makes its tools "installed".
            $exe = @{ glow = 'glow.exe'; '@microsoft/inshellisense' = 'is.cmd'; nodejs = 'npm.cmd'; pnpm = 'pnpm.cmd' }
            if ($Argv[1] -in 'install', 'i', 'add') { $script:Installed += @($Argv | Select-Object -Skip 2 | ForEach-Object { $exe[$_] } | Where-Object { $_ }) }
            [pscustomobject]@{ ExitCode = 0; Output = '' }
        }
        Mock Update-DFPathFromRegistry { }
        Mock Test-DFElevated { $false }
        Mock Write-DFConflictNotice { }
        Mock Test-DFInteractiveHost { $false }
        Mock Read-DFInstallChoice { $Default }
    }
    AfterEach { Restore-DFTestXdg; Set-DFTestConfig $null }

    It '-Missing installs the session''s missing tools and activates them' {
        Start-DFSession -Config @{ Tools = @('glow') } -ToolsPath $script:Tools 3>$null
        $r = Install-DFTool -Missing -UseDefaults -PassThru -ToolsPath $script:Tools 6>$null
        $script:Calls | Should -Be @('scoop install glow')
        ($r | Where-Object Tool -eq glow).Result | Should -Be 'Installed'
        (Get-DFToolStatus -Name glow).State | Should -Be 'Active'
    }
    It 'leaves a tool whose data is in both places uninstalled, with what to do' {
        '{ "name": "glow", "executable": "glow.exe", "packages": { "scoop": "glow" }, "xdg": { "method": "env", "vars": { "GLOW_DIR": "${XDG_CONFIG_HOME}/glow" }, "native": { "GLOW_DIR": ["${HOME}/.dftest-glow"] } } }' |
            Set-Content (Join-Path $script:Tools 'glow.json')
        Mock Find-DFToolConflict {
            [pscustomobject]@{ Complete = $true; Conflicts = @([pscustomobject]@{
                Tool = 'glow'; Key = 'GLOW_DIR'; OldPaths = @('C:/old/glow'); Existing = 'C:/old/glow'; Target = 'C:/xdg/glow'; TargetHasContent = $true; Guide = ''; Action = 'Conflict' }) }
        } -ParameterFilter { $Tool.name -eq 'glow' }
        $r = Install-DFTool glow -UseDefaults -PassThru -ToolsPath $script:Tools -WarningVariable w 3>$null 6>$null
        $row = $r | Where-Object Tool -eq glow
        $row.Result | Should -Be 'Undecided'
        $row.Detail | Should -Match 'both .* hold data\. Decide with Install-DFTool glow -Existing Follow, KeepXdg or Skip$'
        $script:Calls | Should -BeNullOrEmpty
    }
    It 'reports a tool whose setup script fails as NotSetUp, and does not load it' {
        Set-Content (Join-Path $script:Tools 'glow.setup.ps1') 'throw "no themes"'
        $r = Install-DFTool glow -UseDefaults -PassThru -ToolsPath $script:Tools -WarningVariable w 3>$null 6>$null
        ($r | Where-Object Tool -eq glow).Result | Should -Be 'NotSetUp'
        ($r | Where-Object Tool -eq glow).Detail | Should -Match 'no themes'
        @(Get-DFToolStatus -Loaded 3>$null).Name | Should -Not -Contain 'glow'
    }
    Context 'a named tool that needs another' {
        BeforeEach {
            '{ "name": "wrap", "executable": "pnpm.cmd", "requires": ["glow"], "packages": { "scoop": "pnpm", "npm": "pnpm" } }' | Set-Content (Join-Path $script:Tools 'wrap.json')
            function Install-Wrap([hashtable]$With = @{}) { Install-DFTool wrap @With -UseDefaults -PassThru -ToolsPath $script:Tools 3>$null 6>$null }
        }
        It 'installs the missing one first, and records why it is there' {
            (Install-Wrap | ForEach-Object { "$($_.Tool) $($_.Result)" }) | Should -Be @('glow Installed', 'wrap Installed')
            $script:Calls | Should -Be @('scoop install glow', 'scoop install pnpm')
            (Get-DFMachineRecordState).Tools['glow']['requestedBy'] | Should -Be 'dependency'
        }
        It 'leaves one that is installed alone' {
            $script:Installed += 'glow.exe'; $null = Install-Wrap
            $script:Calls | Should -Be @('scoop install pnpm')
        }
        It 'uses -Via only for the tool you named' {
            $script:Installed += 'npm.cmd'; $null = Install-Wrap @{ Via = 'npm' }
            $script:Calls | Should -Be @('scoop install glow', 'npm i -g pnpm')
        }
        It 'does not add one you excluded' {
            Set-DFTestConfig @{ ExcludeTools = @('glow') }; $null = Install-Wrap
            $script:Calls | Should -Not -Contain 'scoop install glow'
        }
    }
    It 'takes the tool names by position' {
        $r = Install-DFTool glow -UseDefaults -PassThru -ToolsPath $script:Tools 6>$null
        ($r | Where-Object Tool -eq glow).Result | Should -Be 'Installed'
    }
    It 'prints its summary once and returns the rows only with -PassThru' {
        # The rows printed as a table after the summary said the same thing again.
        $out = Install-DFTool -Name glow -UseDefaults -ToolsPath $script:Tools 6>$null
        $out | Should -BeNullOrEmpty
        $summary = Install-DFTool -Name glow -UseDefaults -ToolsPath $script:Tools 6>&1 | Out-String
        $summary | Should -Not -Match 'Tool\s+Result'
    }
    It '-WhatIf prints the plan without PowerShell''s per-property What-if noise' {
        $out = Install-DFTool -Name glow -WhatIf -ToolsPath $script:Tools *>&1 | Out-String
        $out | Should -Not -Match 'Retrieve the value'
        $out | Should -Match 'scoop: glow'
    }
    It '-WhatIf installs nothing' {
        Start-DFSession -Config @{ Tools = @('glow') } -ToolsPath $script:Tools 3>$null
        $null = Install-DFTool -Missing -WhatIf -ToolsPath $script:Tools 6>$null
        $script:Calls | Should -BeNullOrEmpty
    }
    It 'a non-interactive host without -UseDefaults reports a gap and its dependents, and asks nothing' {
        $r = Install-DFTool -Name ish -PassThru -ToolsPath $script:Tools 3>$null 6>$null
        Should -Invoke Read-DFInstallChoice -Times 0
        $script:Calls | Should -BeNullOrEmpty
        ($r | Where-Object Tool -eq ish).Result | Should -Be 'Gap'
        ($r | Where-Object Tool -eq ish).Detail | Should -Match 'npm, pnpm'
    }
    It '-UseDefaults fills a gap with the role''s top member and installs it first' {
        $null = Install-DFTool -Name ish -UseDefaults -ToolsPath $script:Tools 3>$null 6>$null
        $script:Calls | Should -Be @('scoop install nodejs', 'npm i -g @microsoft/inshellisense')
    }
    It 'interactive mode asks for each open choice, showing the default, and uses the answer' {
        Mock Test-DFInteractiveHost { $true }
        # Pick pnpm for the manager question; say yes to the plan.
        Mock Read-DFInstallChoice { if ($Options -contains 'pnpm') { 'pnpm' } else { 'y' } }
        $null = Install-DFTool -Name ish -ToolsPath $script:Tools 3>$null 6>$null
        Should -Invoke Read-DFInstallChoice -Times 1 -ParameterFilter { $Default -eq 'npm' -and $Options -contains 'pnpm' }
        Should -Invoke Read-DFInstallChoice -Times 1 -ParameterFilter { $Options -contains 'y' }
        $script:Calls | Should -Be @('scoop install pnpm', 'pnpm add -g @microsoft/inshellisense')
    }
    It 'interactive mode skips its confirmation with -Confirm:$false' {
        Mock Test-DFInteractiveHost { $true }
        Mock Read-DFInstallChoice { if ($Options -contains 'pnpm') { 'npm' } else { 'n' } }
        $null = Install-DFTool -Name ish -Confirm:$false -ToolsPath $script:Tools 3>$null 6>$null
        Should -Invoke Read-DFInstallChoice -Times 0 -ParameterFilter { $Options -contains 'y' }
        $script:Calls | Should -Be @('scoop install nodejs', 'npm i -g @microsoft/inshellisense')
    }
    It 'asks its one question with -Confirm, with -UseDefaults too, and changes nothing when nobody can answer' {
        Mock Read-DFInstallChoice { 'y' }
        { Install-DFTool -Name ish -UseDefaults -Confirm -ToolsPath $script:Tools -ErrorAction Stop 3>$null 6>$null } | Should -Throw '*nothing was changed*-Confirm*'
        $script:Calls | Should -BeNullOrEmpty
        Mock Test-DFInteractiveHost { $true }
        $null = Install-DFTool -Name ish -UseDefaults -Confirm -ToolsPath $script:Tools 3>$null 6>$null
        Should -Invoke Read-DFInstallChoice -Times 1 -Exactly
        $script:Calls | Should -Be @('scoop install nodejs', 'npm i -g @microsoft/inshellisense')
    }
    It 'warns about InstallVia once, and checks each tool once, however many questions it asks' {
        Set-DFTestConfig @{ InstallVia = @{ ish = 'crates' } }
        Mock Test-DFInteractiveHost { $true }
        Mock Read-DFInstallChoice { if ($Options -contains 'pnpm') { 'npm' } else { 'n' } }
        $null = Install-DFTool -Name ish -ToolsPath $script:Tools -WarningVariable w 3>$null 6>$null
        @($w | Where-Object { "$_" -match 'InstallVia' }).Count | Should -Be 1
        Should -Invoke Test-DFToolAvailable -Times 1 -Exactly -ParameterFilter { $Executable -eq 'pnpm.cmd' }
    }
    It 'warns when InstallVia names a source whose manager isn''t installed, then uses the next source' {
        $glow = Join-Path $script:Tools 'glow.json'
        '{ "name": "glow", "executable": "glow.exe", "packages": { "scoop": "glow", "winget": "charm.glow" } }' | Set-Content $glow
        '{ "name": "winget", "executable": "winget.exe", "roles": { "package-manager": { "priority": 20 } }, "installs": { "from": "winget", "install": ["winget","install","{id}"] } }' |
            Set-Content (Join-Path $script:Tools 'winget.json')
        Set-DFTestConfig @{ InstallVia = @{ glow = 'winget' } }
        $null = Install-DFTool -Name glow -UseDefaults -ToolsPath $script:Tools -WarningVariable w 3>$null 6>$null
        "$w" | Should -Match "InstallVia.*glow.*winget.*not installed"
        $script:Calls | Should -Be @('scoop install glow')
    }
    It 'says that a tool installed by name but not in Tools loads in this shell only' {
        Start-DFSession -Config @{ Tools = @() } -ToolsPath $script:Tools 3>$null
        Install-DFTool -Name glow -UseDefaults -ToolsPath $script:Tools 3>$null 6>&1 | Out-String -Width 400 |
            Should -Match "glow is loaded in this shell only. For every new shell, add 'glow' or '\+manual' to Tools in the settings you pass to Start-DFSession\."
    }
    It 'does not reinstall what a previous partial run already installed' {
        $script:Installed += 'glow.exe'
        $null = Install-DFTool -Name glow -UseDefaults -ToolsPath $script:Tools 3>$null 6>$null
        $script:Calls | Should -BeNullOrEmpty
    }
    It '-Via installs from the named source for this call' {
        $null = Install-DFTool -Name glow -Via scoop -UseDefaults -ToolsPath $script:Tools 3>$null 6>$null
        $script:Calls | Should -Be @('scoop install glow')
    }
    It 'says that -Via is not used for a tool that is there already' {
        $script:Installed += 'glow.exe'
        $null = Install-DFTool -Name glow -Via winget -UseDefaults -ToolsPath $script:Tools -WarningVariable w 3>$null 6>$null
        "$w" | Should -Match "already on this PC, so -Via winget isn't used: glow\. To switch to winget, remove it first \(Remove-DFTool glow\)"
        $script:Calls | Should -BeNullOrEmpty
    }
}

Describe 'Start-DFSession install hints' {
    BeforeEach { Set-DFTestXdg; Reset-DFTestSession; Set-DFTestConfig $null; $script:Tools = New-InstallTools; Mock Write-DFConflictNotice { } }
    AfterEach { Restore-DFTestXdg; Set-DFTestConfig $null }
    It 'reads no manager record when nothing is missing' {
        Mock Test-DFToolAvailable { $true }
        Mock New-DFInstallPlan { }
        Start-DFSession -Config @{ Tools = @('glow') } -ToolsPath $script:Tools 3>$null
        Should -Invoke New-DFInstallPlan -Times 0
    }
    It 'builds the hint only when the status is read, not at startup' {
        Mock Test-DFToolAvailable { $Executable -eq 'scoop.cmd' }
        Mock New-DFInstallPlan { }
        Start-DFSession -Config @{ Tools = @('glow') } -ToolsPath $script:Tools 3>$null
        Should -Invoke New-DFInstallPlan -Times 0
    }
    It 'still reports status when building the hint fails' {
        Mock Test-DFToolAvailable { $Executable -eq 'scoop.cmd' }
        Start-DFSession -Config @{ Tools = @('glow') } -ToolsPath $script:Tools 3>$null
        Mock New-DFInstallPlan { throw 'broken manager record' }
        (Get-DFToolStatus -Name glow 3>$null).State | Should -Be 'Missing'
    }
    It 'says how a missing tool would be installed' {
        Mock Test-DFToolAvailable { $Executable -eq 'scoop.cmd' }
        $path = $Env:Path
        try {
            $Env:Path = "$Env:SystemRoot\System32"   # the status looks for itself, and glow can be on this PC
            Start-DFSession -Config @{ Tools = @('glow') } -ToolsPath $script:Tools 3>$null
            (Get-DFToolStatus -Name glow).Detail | Should -Match 'Install-DFTool glow will install it via scoop'
        } finally { $Env:Path = $path }
    }
}
