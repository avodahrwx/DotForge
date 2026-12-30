#Requires -Version 7.2
BeforeAll {
    . "$PSScriptRoot/TestSupport.ps1"
    foreach ($f in Get-DFTestModuleFile) { . $f }
}

Describe 'What the machine record keeps for a load' {
    BeforeEach {
        Remove-Item (Join-Path $TestDrive '*') -Recurse -Force -ErrorAction Ignore
        Set-DFTestXdg; Reset-DFTestSession; Set-DFTestConfig $null
        [Environment]::SetEnvironmentVariable('RUN_A', $null, 'Process')
        $script:Tool = ConvertTo-DFToolRecord ('{ "name": "runa", "executable": "runa.exe", "xdg": { "method": "env", "vars": { "RUN_A": "${XDG_CONFIG_HOME}/runa", "RUN_CACHE": "${XDG_CACHE_HOME}/runa" } } }' | ConvertFrom-Json)
        $script:Xdg = ConvertTo-DFPath (Join-Path $Env:XDG_CONFIG_HOME 'runa')
    }
    AfterEach { [Environment]::SetEnvironmentVariable('RUN_A', $null, 'Process'); Restore-DFTestXdg }

    Context 'Get-DFSetupLocation' {
        It 'gives every variable its folder' {
            $locations = Get-DFSetupLocation -Tool $script:Tool -Entry @{}
            @($locations.Keys) | Should -Be 'RUN_A', 'RUN_CACHE'
            "$($locations['RUN_A'].path) $($locations['RUN_A'].how)" | Should -Be "$script:Xdg variable"
        }
        It 'gives your data when the XDG folder links to it' {
            $entry = @{ choice = 'Follow'; artifacts = @(@{ type = 'link'; key = 'RUN_A'; path = $script:Xdg; target = 'C:\data'; made = $true }) }
            $location = (Get-DFSetupLocation -Tool $script:Tool -Entry $entry)['RUN_A']
            "$($location.path) $($location.how)" | Should -Be 'C:\data link'
        }
        It 'gives your own value when you set the variable' {
            $Env:RUN_A = Join-Path $TestDrive 'mine'
            (Get-DFSetupLocation -Tool $script:Tool -Entry @{})['RUN_A'].how | Should -Be 'yours'
        }
        It 'keeps a recorded folder when an XDG variable changes later, and adds only what is new' {
            $entry = @{ locations = @{ RUN_A = @{ path = 'C:\first'; how = 'variable' } } }
            $locations = Get-DFSetupLocation -Tool $script:Tool -Entry $entry
            $locations['RUN_A'].path | Should -Be 'C:\first'
            $locations['RUN_CACHE'].how | Should -Be 'variable'
        }
    }

    Context 'Get-DFToolLocation' {
        It 'takes the variable, then the record, then the default' {
            $DFCurrentTool = $script:Tool
            Get-DFToolLocation -Name runa -Key RUN_A | Should -Be $script:Xdg
            Update-DFMachineRecord { param([hashtable]$Tools) $Tools['runa'] = @{ locations = @{ RUN_A = @{ path = 'C:\recorded'; how = 'link' } } } }
            Get-DFToolLocation -Name runa -Key RUN_A | Should -Be 'C:\recorded'
            $Env:RUN_A = 'C:\mine'
            Get-DFToolLocation -Name runa -Key RUN_A | Should -Be 'C:\mine'
        }
        It 'gives nothing for a variable the tool does not have, or an unknown tool' {
            Get-DFToolLocation -Name runa -Key NOPE_X | Should -BeNullOrEmpty
        }
        It 'works while the record cannot be read' {
            $DFCurrentTool = $script:Tool
            $path = Get-DFMachineRecordPath; $null = New-Item -ItemType File -Force $path; Set-Content $path '{ broken'
            Get-DFToolLocation -Name runa -Key RUN_A | Should -Be $script:Xdg
        }
        It 'is how every tool script finds a folder: none reads the variable itself' {
            # starship points its variable at a copy of its own, so its script has to know the variable's value.
            $allowed = @('starship.ps1:STARSHIP_CONFIG')
            $tools = Join-Path $PSScriptRoot '..' 'Tools'
            $variables = foreach ($record in (Import-DFToolDb).Values) { if ($record.xdg?.vars) { $record.xdg.vars.PSObject.Properties.Name } }
            $found = foreach ($file in Get-ChildItem $tools -Filter '*.ps1') {
                $ast = [System.Management.Automation.Language.Parser]::ParseFile($file.FullName, [ref]$null, [ref]$null)
                foreach ($read in $ast.FindAll({ param($node) $node -is [System.Management.Automation.Language.VariableExpressionAst] -and $node.VariablePath.DriveName -eq 'env' }, $true)) {
                    $name = $read.VariablePath.UserPath -replace '^env:'
                    if ($name -in $variables -and "$($file.Name):$name" -notin $allowed) { "$($file.Name):$($read.Extent.StartLineNumber) $name" }
                }
            }
            $found | Should -BeNullOrEmpty -Because 'the variable is unset for a tool whose data DotForge links to'
        }
    }

    Context 'the setup version' {
        It 'comes with the registry, is stored with the tools, and survives later writes' {
            $version = Get-DFSetupVersion
            $version | Should -Match '^[0-9a-f]{16}$'
            Update-DFMachineRecord -SetupVersion $version { param([hashtable]$Tools) $Tools['runa'] = @{ state = 'ready' } }
            Update-DFMachineRecord { param([hashtable]$Tools) $Tools['other'] = @{ state = 'ready' } }
            (Get-DFMachineRecordState).SetupVersion | Should -Be $version
        }
        It 'changes with a setup step, not with a description' {
            $repo = Join-Path $TestDrive 'repo'; $null = New-Item -ItemType Directory $repo
            foreach ($folder in 'build', 'Shared', 'Private', 'Public', 'Modules', 'Setup', 'Tools', 'data') { Copy-Item (Join-Path $PSScriptRoot '..' $folder) $repo -Recurse }
            Copy-Item (Join-Path $PSScriptRoot '..' '*.psd1'), (Join-Path $PSScriptRoot '..' '*.psm1') $repo
            $json = Join-Path $repo 'Tools/bat.json'; $text = Get-Content $json -Raw
            $build = { param($As) $null = pwsh -NoProfile -File (Join-Path $repo 'build/Build-DFToolRegistry.ps1') -OutputPath (Join-Path $TestDrive $As); (Get-Content (Join-Path $TestDrive $As) -Raw | ConvertFrom-Json).setupVersion }
            Set-Content $json ($text -replace '"description": "[^"]*"', '"description": "other"'); $same = & $build 'a.json'
            Set-Content $json ($text -replace 'bat/bat\.conf', 'bat/new.conf'); $other = & $build 'b.json'
            $same | Should -Be (Get-DFSetupVersion)
            $other | Should -Not -Be $same
        }
    }
}
