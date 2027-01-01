#Requires -Version 7.2
# Which command DotForge's messages name: E4 in docs/superpowers/specs/2027-01-01-set-up-existing-tools-design.md.
Set-StrictMode -Version Latest
BeforeAll {
    . "$PSScriptRoot/TestSupport.ps1"
    foreach ($f in Get-DFTestModuleFile) { . $f }
}

Describe 'Get-DFNextCommand' {
    It 'names the simplest command: <For>, <Name>' -ForEach @(
        @{ For = 'Missing'; Name = 'bat'; With = @{}; Is = 'Install-DFTool bat' }
        @{ For = 'Missing'; Name = 'bat'; With = @{ Requested = $true }; Is = 'Install-DFTool bat' }
        @{ For = 'Missing'; Name = 'bat', 'eza'; With = @{ Requested = $true }; Is = 'Install-DFTool -Missing' }
        @{ For = 'Missing'; Name = 'bat', 'eza'; With = @{}; Is = 'Install-DFTool bat, eza' }
        @{ For = 'NotSetUp'; Name = 'bat'; With = @{ Requested = $true }; Is = 'Initialize-DFTool bat' }
        @{ For = 'NotSetUp'; Name = 'bat', 'eza'; With = @{ Requested = $true }; Is = 'Initialize-DFTool -Requested' }
        @{ For = 'NotSetUp'; Name = 'bat', 'eza'; With = @{}; Is = 'Initialize-DFTool bat, eza' }
        @{ For = 'NotSetUp'; Name = 'bat'; With = @{ Preview = $true }; Is = 'Initialize-DFTool bat -WhatIf' }
        @{ For = 'NotSetUp'; Name = 'television'; With = @{ Download = $true }; Is = 'Install-DFTool television' }
        @{ For = 'Skipped'; Name = 'docker'; With = @{}; Is = 'Initialize-DFTool docker -Existing Follow' }
        @{ For = 'NewSteps'; Name = @(); With = @{}; Is = 'Install-DFTool -Pending' }
        @{ For = 'NotLoaded'; Name = 'bat'; With = @{}; Is = 'Register-DFTool bat' }
    ) { Get-DFNextCommand -For $For -Name $Name @With | Should -Be $Is }

    It 'is where every message about a tool that is here gets its command from' {
        # Texts that name Install-DFTool themselves, and why that one is right. Help and comments aren't messages.
        $right = @(
            '-Redo'                                     # doing it all again is only there
            'Install-DFTool -Missing'; 'installed by name'
            'can install'                               # what it needs isn't installed
            'downloads it', 'needs a download'
            "isn't installed", 'Not installed:'
            ' -Via '
            'InstallVia names'; '(ordering only)'       # settings about installing
            'Remove that copy'                          # Docker Desktop's service needs another copy
            'install one with'
            "If it's "                                  # your word for a program with a shared name (E9)
            'putting that back takes a package manager'
            'uses your data'                            # said by Install-DFTool itself
            'loaded in this shell'                   # mux can't tell whether it's installed
            'Add one to Tools'
        )
        $root = Split-Path $PSScriptRoot
        $wrong = foreach ($file in Get-ChildItem "$root/Private", "$root/Shared", "$root/Setup", "$root/Public", "$root/Modules", "$root/Tools" -Recurse -Filter *.ps1) {
            $ast = [System.Management.Automation.Language.Parser]::ParseFile($file.FullName, [ref]$null, [ref]$null)
            $texts = $ast.FindAll({ param($node) ($node -is [System.Management.Automation.Language.StringConstantExpressionAst] -or $node -is [System.Management.Automation.Language.ExpandableStringExpressionAst]) -and $node.Value -match 'Install-DFTool \S' }, $true)
            foreach ($text in $texts) {
                $parent = $text.Parent
                while ($parent -and $parent -isnot [System.Management.Automation.Language.AttributeAst] -and $parent -isnot [System.Management.Automation.Language.ExpandableStringExpressionAst]) { $parent = $parent.Parent }
                if ($parent -or $file.Name -eq 'Get-DFNextCommand.ps1') { continue }   # part of a longer text, or a justification
                if (-not @($right | Where-Object { $text.Value.Contains($_) })) { "$($file.Name):$($text.Extent.StartLineNumber) $($text.Value)" }
            }
        }
        $wrong | Should -BeNullOrEmpty
    }
}
