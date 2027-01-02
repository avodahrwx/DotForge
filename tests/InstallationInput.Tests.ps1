#Requires -Version 7.2
# No command takes an installation for a tool, and none runs its default because something was piped into it.
# N13 in docs/superpowers/specs/2027-01-01-installations-design.md.
Set-StrictMode -Version Latest
BeforeDiscovery {
    # How an installation can come back: as it was, as a selection, and from a file or another shell.
    $script:Forms = @(
        @{ Form = 'as it is'; Make = { param($one) $one } }
        @{ Form = 'two of its properties'; Make = { param($one) $one | Select-Object Tool, Path } }
        @{ Form = 'all of them, selected'; Make = { param($one) $one | Select-Object * } }
        @{ Form = 'with a name of its own'; Make = { param($one) $one | Select-Object @{ Name = 'Name'; Expression = { $_.Tool } }, Tool, Via } }
        @{ Form = 'from CSV'; Make = { param($one) $one | ConvertTo-Csv | ConvertFrom-Csv } }
        @{ Form = 'from JSON'; Make = { param($one) $one | ConvertTo-Json -Depth 4 | ConvertFrom-Json } }
        @{ Form = 'from PowerShell''s own XML'; Make = { param($one) [System.Management.Automation.PSSerializer]::Deserialize([System.Management.Automation.PSSerializer]::Serialize($one)) } }
    )
    # The commands that take the names of tools, and what else each needs.
    $script:ToolCommands = @(
        @{ Command = 'Complete-DFToolSetup'; More = @{} }, @{ Command = 'Get-DFTool'; More = @{} }, @{ Command = 'Get-DFToolStatus'; More = @{} }, @{ Command = 'Initialize-DFTool'; More = @{} }
        @{ Command = 'Install-DFTool'; More = @{ UseDefaults = $true } }, @{ Command = 'New-DFShim'; More = @{} }, @{ Command = 'Register-DFTool'; More = @{} }, @{ Command = 'Remove-DFDesktopEnv'; More = @{ Confirm = $false } }
        @{ Command = 'Remove-DFTool'; More = @{ Confirm = $false } }, @{ Command = 'Reset-DFTool'; More = @{ Confirm = $false } }, @{ Command = 'Set-DFToolTheme'; More = @{ Theme = 'x' } }, @{ Command = 'Update-DFTool'; More = @{} }
    )
    # Those that have a Name, Tool, Tools or InputObject for something else.
    $script:OtherCommands = @{
        'Copy-DFToClipboard' = 'text'; 'Enter-DFMuxSession' = 'a session'; 'Get-DFCommandChoice' = 'command names'; 'Get-DFCommandConflict' = 'tool records, and it only looks'; 'Get-DFRole' = 'roles'; 'Get-DFToolGroup' = 'groups'
        'Install-DFNerdFont' = 'one of five fonts'; 'Invoke-DFHelp' = 'a help topic'; 'Invoke-DFWithPager' = 'text'; 'New-DFTool' = 'a new name, and its pattern rejects an object'; 'Show-DFCliHelp' = 'a program'
        'Show-DFCliHelpPaged' = 'a program'; 'Stop-DFMuxSession' = 'a session'; 'Update-DFModule' = 'modules'
    }
    # Commands whose verb says that they change something, and that have nothing to do when something is piped in.
    $script:Harmless = @{
        'Add-DFToPath' = 'does nothing without a folder, and every load calls it many times'; 'New-DFDirectory' = 'does nothing without a folder, and every load calls it many times'
        'New-DFUuid' = 'changes nothing'; 'Set-DFLocationUp' = 'only goes up a folder in this shell'
    }
    # Every exported command, from the modules' own lists.
    $script:Commands = @(& {
        Set-Variable -Name TestDrive -Value ([IO.Path]::GetTempPath())   # Pester has none yet, and TestSupport only makes paths with it
        . "$PSScriptRoot/TestSupport.ps1"
        foreach ($f in Get-DFTestModuleFile) { . $f }
        foreach ($file in 'DotForge.psd1', 'Modules/DotForge.Catalog/DotForge.Catalog.psd1', 'Modules/DotForge.Helpers/DotForge.Helpers.psd1') { (Import-PowerShellDataFile "$PSScriptRoot/../$file").FunctionsToExport | ForEach-Object { Get-Command -Name $_ -CommandType Function } }
    })
    $takesPipeline = { param($Command) [bool]@($Command.Parameters.Values | Where-Object { $_.Attributes | Where-Object { $_ -is [Parameter] -and ($_.ValueFromPipeline -or $_.ValueFromPipelineByPropertyName) } }) }
    $sorted = @($script:ToolCommands | ForEach-Object { $_.Command }) + @($script:OtherCommands.Keys)
    $script:ByName = @($script:Commands | Where-Object { @($_.Parameters.Keys | Where-Object { $_ -in 'Name', 'Tool', 'Tools', 'InputObject' }) } | ForEach-Object { @{ Command = $_.Name; Sorted = $_.Name -in $sorted } })
    $script:Listed = $sorted + @($script:Harmless.Keys) | ForEach-Object { @{ Command = $_; Exported = $_ -in @($script:Commands | ForEach-Object { $_.Name }) } }
    $script:Changing = @($script:Commands | Where-Object { $_.Verb -in 'Add', 'Clear', 'Complete', 'Initialize', 'Install', 'Move', 'New', 'Register', 'Remove', 'Reset', 'Set', 'Start', 'Stop', 'Sync', 'Update' -or $_.Name -eq 'Invoke-DFProfileReload' -or $_.Parameters.ContainsKey('WhatIf') } |
        Where-Object { -not (& $takesPipeline $_) -and -not $script:Harmless.ContainsKey($_.Name) } | ForEach-Object { @{ Command = $_.Name } })
    # A command that takes tools from a pipeline can have a form that doesn't: every one of those, with its mandatory switches.
    $script:NoPipeline = @(foreach ($command in $script:Commands | Where-Object { & $takesPipeline $_ }) {
        foreach ($set in $command.ParameterSets) {
            if (@($set.Parameters | Where-Object { $_.ValueFromPipeline -or $_.ValueFromPipelineByPropertyName })) { continue }
            $with = @{}; foreach ($parameter in $set.Parameters | Where-Object IsMandatory) { $with[$parameter.Name] = $parameter.ParameterType -eq [switch] ? $true : 'x' }
            @{ Command = $command.Name; With = $with }
        }
    })
    $script:Cases = foreach ($item in $script:ToolCommands) { foreach ($form in $script:Forms) { $item + $form } }
}
BeforeAll {
    . "$PSScriptRoot/TestSupport.ps1"
    foreach ($f in Get-DFTestModuleFile) { . $f }
    function Get-Files { @(Get-ChildItem $TestDrive -Recurse -File -Force | ForEach-Object { "$($_.FullName) $($_.Length) $($_.LastWriteTimeUtc.Ticks)" }) -join "`n" }
}

Describe 'What a command does with input it doesn''t take' {
    BeforeEach {
        Remove-Item (Join-Path $TestDrive '*') -Recurse -Force -ErrorAction Ignore
        Set-DFTestXdg; Reset-DFTestSession; Set-DFTestConfig $null
        $script:SavedPath = $Env:Path
        $script:Root = ConvertTo-DFPath (Join-Path $TestDrive 'pc'); $null = [IO.Directory]::CreateDirectory("$script:Root\bin"); [IO.File]::WriteAllText("$script:Root\bin\curl.exe", 'x')
        $Env:Path = "$script:Root\bin;$Env:SystemRoot\System32"
        $script:DFSessionToolsPath = Join-Path $TestDrive 'Tools'; $null = New-Item -ItemType Directory $script:DFSessionToolsPath
        foreach ($tool in 'curl', 'bat') { @{ name = $tool; executable = "$tool.exe"; packages = @{ scoop = $tool }; xdg = @{ method = 'env'; vars = @{ "$($tool.ToUpper())_HOME" = "`${XDG_CONFIG_HOME}/$tool" } } } | ConvertTo-Json -Depth 5 | Set-Content (Join-Path $script:DFSessionToolsPath "$tool.json") }
        Mock Invoke-DFManagerCommand { throw 'a package manager was started' }
        Mock Invoke-DFInstallCommand { throw 'an install was started' }
        Mock Invoke-DFInitializeCommand { throw 'a tool was adopted' }
        Mock Update-DFReleaseData { throw 'a download was started' }
        Mock Invoke-DFSessionActivation { throw 'a tool was loaded' }
        Mock Test-DFInteractiveHost { $false }
        Update-DFMachineRecord { param([hashtable]$Tools) $Tools['curl'] = [ordered]@{ state = 'ready'; requestedBy = 'manual' } }
        $script:One = @(Get-DFToolStatus curl -Installations)[0]
    }
    AfterEach { $Env:Path = $script:SavedPath; $script:DFSessionToolsPath = $null; Set-DFTestConfig $null; Reset-DFTestSession; Restore-DFTestXdg }

    It '<Command> has a parameter for a name: it takes tools, or this file says what else' -ForEach $ByName {
        $Sorted | Should -BeTrue
    }

    It '<Command> -Name rejects an installation <Form>, names the tool and what to type, and does nothing' -ForEach $Cases {
        $script:One | Should -Not -BeNullOrEmpty
        $value = & $Make $script:One
        $before = Get-Files
        $problem = $null
        try { $null = & $Command -Name $value @More -ErrorAction SilentlyContinue -ErrorVariable problem 3>$null 6>$null } catch { $problem = @($_) }
        @($problem).Count | Should -BeGreaterThan 0
        $text = "$(@($problem)[-1])"
        $text | Should -Match 'got an installation of curl'
        $text | Should -Match "For the tool: $Command (-Name )?curl( -Theme <theme>)?`$"
        $text | Should -Not -Match '-Via'
        Get-Files | Should -Be $before
    }

    It '<Command> takes tools from a pipeline, and rejects an installation <Form>' -ForEach @(foreach ($command in 'Initialize-DFTool', 'Reset-DFTool') { foreach ($form in $Forms) { @{ Command = $command } + $form } }) {
        $before = Get-Files
        { @('bat'), (& $Make $script:One) | & $Command -WhatIf 3>$null 6>$null } | Should -Throw "*nothing was *got an installation of curl. For the tool: $Command curl"
        Get-Files | Should -Be $before
    }

    It '<Command> takes nothing from a pipeline: it does nothing when something is piped in, or an empty pipeline' -ForEach $Changing {
        # Its text first: one that doesn't ask would do its work right here.
        $body = (Get-Command $Command -CommandType Function).ScriptBlock.Ast.Body.EndBlock.Statements[0].Extent.Text
        $body | Should -Match '^\$refusal = Get-DFInputRefusal -Invocation \$MyInvocation\b'
        $arguments = @{}
        $set = (Get-Command $Command).ParameterSets | Where-Object IsDefault
        if (-not $set) { $set = (Get-Command $Command).ParameterSets[0] }
        foreach ($parameter in $set.Parameters | Where-Object IsMandatory) { $arguments[$parameter.Name] = if ($parameter.ParameterType -eq [switch]) { $true } else { 'bat' } }
        $before = Get-Files; $folder = (Get-Location).Path
        foreach ($piped in @($script:One), @('bat', 'curl'), @()) {
            $output = $piped | & $Command @arguments -ErrorAction SilentlyContinue -ErrorVariable problem 3>$null 6>$null
            $output | Should -BeNullOrEmpty
            "$($problem[-1])" | Should -Match "^DotForge: $Command takes nothing from a pipeline, so it did nothing\. Type (the name after it|it by itself): $Command\b"
        }
        Get-Files | Should -Be $before; (Get-Location).Path | Should -Be $folder
    }

    It '<Command>, in the lists above, is still a command' -ForEach $Listed { $Exported | Should -BeTrue }

    It 'an object that is a tool''s, given for a name: says what to type' {
        $null = Get-DFTool -Name (Get-DFToolStatus bat) -ErrorAction SilentlyContinue -ErrorVariable problem
        "$problem" | Should -Match '^DotForge: Get-DFTool takes the name of a tool and got an object, so it did nothing\. For the tool: Get-DFTool (-Name )?bat$'
    }
    It 'several: every tool is in the command, each once, with the names that were fine' {
        $null = Remove-DFTool -Name 'bat', $script:One, $script:One -Confirm:$false -ErrorAction SilentlyContinue -ErrorVariable problem
        "$problem" | Should -Be 'DotForge: Remove-DFTool takes the name of a tool and got an installation of curl, so it did nothing. For the tools: Remove-DFTool bat, curl'
    }
    It '<Command> rejects a list of installations inside a list, and nothing in it is done' -ForEach @($ToolCommands | Where-Object { $_.Command -notin 'Set-DFToolTheme', 'Complete-DFToolSetup', 'Get-DFTool', 'New-DFShim' }) {
        $before = Get-Files
        $problem = $null
        try { $null = & $Command -Name @(@($script:One, $script:One), 'bat') @More -ErrorAction SilentlyContinue -ErrorVariable problem 3>$null 6>$null } catch { $problem = @($_) }
        "$(@($problem)[-1])" | Should -Match 'got (an object|an installation of curl|something else)'
        Get-Files | Should -Be $before
    }
    It '<Command>, in a form that takes nothing from a pipeline, does nothing when something is piped in, or an empty pipeline' -ForEach $NoPipeline {
        foreach ($piped in @($script:One), @('bat'), @()) {
            $null = $piped | & $Command @With -WhatIf -ErrorAction SilentlyContinue -ErrorVariable problem 3>$null 6>$null
            "$($problem[-1])" | Should -Match 'takes nothing from a pipeline, so it did nothing'
        }
    }
    It 'another product''s program isn''t the tool, and the message doesn''t send you to it' {
        $null = Get-DFTool -Name ($script:One | Select-Object Tool, Path, @{ Name = 'PartOf'; Expression = { 'NanaCurl' } }, @{ Name = 'OtherProduct'; Expression = { $true } }) -ErrorAction SilentlyContinue -ErrorVariable problem
        "$problem" | Should -Be 'DotForge: Get-DFTool takes the name of a tool and got a program of another product that only has the same file name as curl''s, so it did nothing.'
        { $script:One | Select-Object Tool, Path, @{ Name = 'OtherProduct'; Expression = { $true } } | Initialize-DFTool -WhatIf } | Should -Throw '*got a program of another product that only has the same file name as curl''s.'
    }
    It 'Sync-DFTool takes no name: one that is typed is an error, and not a folder' {
        { Sync-DFTool bat -WhatIf } | Should -Throw "*positional parameter cannot be found*'bat'*"
    }
    It 'typed by itself, in a loop or inside another command, nothing is refused' {
        function Get-Refusal { [CmdletBinding()] param([string[]]$Name) Get-DFInputRefusal -Invocation $MyInvocation -Name $Name }
        function Use-Inside { [CmdletBinding()] param([Parameter(ValueFromPipeline)]$Item) process { $null = $Item; Get-Refusal curl } }
        Get-Refusal | Should -BeNullOrEmpty; Get-Refusal curl, '+git', '' | Should -BeNullOrEmpty
        1..2 | ForEach-Object { Get-Refusal curl } | Should -BeNullOrEmpty
        1..2 | Use-Inside | Should -BeNullOrEmpty
    }
    It 'a name you took out yourself is a tool''s name: nobody can see where it came from' {
        $name = @(Get-DFToolStatus curl -Installations).Tool
        (Get-DFToolStatus $name).Name | Should -Be 'curl'
    }
    It 'Remove-DFDesktopEnv with names that came out empty removes nothing' {
        Mock Read-DFDesktopEnvState { throw 'it looked what there is to remove' }
        { Remove-DFDesktopEnv -Name @() -Confirm:$false 6>$null; Remove-DFDesktopEnv -Name @(Get-DFToolStatus -Released 3>$null | ForEach-Object { $_.Name }) -Confirm:$false 6>$null } | Should -Not -Throw
    }
}
