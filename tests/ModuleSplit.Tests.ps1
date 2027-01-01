#Requires -Version 7.2
# The startup core and the on-demand modules (docs/superpowers/specs/2026-10-10-module-split-design.md).
# These run a real Import-Module in a child pwsh: auto-loading only happens with real modules.

BeforeAll {
    $script:Repo = Split-Path $PSScriptRoot -Parent
    function script:Invoke-DFChild([string]$Script) {
        # A session writes state (the Nerd Font baseline, ...): keep the child's XDG folders in $TestDrive.
        $xdg = foreach ($kind in 'CONFIG', 'DATA', 'STATE', 'CACHE') { "`$Env:XDG_$($kind)_HOME = '$(Join-Path $TestDrive "child-$kind")'; " }
        $code = "$($xdg -join '')`$ErrorActionPreference = 'Stop'; Import-Module '$script:Repo/DotForge.psd1'; $Script"
        $out = pwsh -NoProfile -NonInteractive -Command $code 2>&1
        @($out | ForEach-Object { "$_" })
    }
    function script:Get-Manifest([string]$Path) { Import-PowerShellDataFile (Join-Path $script:Repo $Path) }
    $script:Manifests = @{
        DotForge = 'DotForge.psd1'
        'DotForge.Catalog' = 'Modules/DotForge.Catalog/DotForge.Catalog.psd1'
        'DotForge.Helpers' = 'Modules/DotForge.Helpers/DotForge.Helpers.psd1'
    }
}

Describe 'the startup core and the on-demand modules' {
    It 'imports without loading the catalog or the helpers' {
        $r = @(Invoke-DFChild "(Get-Module).Name -join ','")
        $r[-1] | Should -Match 'DotForge'
        $r[-1] | Should -Not -Match 'DotForge\.(Catalog|Helpers)'
    }
    It 'auto-loads the catalog on first use of one of its commands' {
        $r = @(Invoke-DFChild "(Get-Command Find-DFPackage).Module.Name; (Get-Module).Name -join ','")
        $r[-2] | Should -Be 'DotForge.Catalog'
        $r[-1] | Should -Match 'DotForge\.Catalog'
    }
    It 'keeps every alias in the core, so it beats a program of the same name, and auto-loads its target' {
        $r = @(Invoke-DFChild "(Get-Command which).CommandType; (Get-Command which).Source; (Get-Command (Get-Command env).Definition).Module.Name; (Get-Command (Get-Command trifle).Definition).Module.Name")
        $r[0] | Should -Be 'Alias'
        $r[1] | Should -Be 'DotForge'
        $r[2] | Should -Be 'DotForge.Helpers'
        $r[3] | Should -Be 'DotForge.Catalog'
    }
    It 'gives la and ll to a tool that has them' {
        $r = @(Invoke-DFChild @'
(Get-Command la).Definition; (Get-Command ll).Definition
(Get-Module DotForge).Invoke({ Register-DFToolAliases -Tool ([pscustomobject]@{ name = 'x' }) -Aliases ('{ "la": { "command": "x", "args": ["-a"], "ifFree": true }, "ll": { "command": "x", "args": ["-l"] } }' | ConvertFrom-Json) })
(Get-Command la).CommandType; (Get-Command ll).CommandType
'@)
        $r | Should -Be @('Get-DFAllItem', 'Get-ChildItem', 'Function', 'Function')
    }
    It 'keeps an la you defined before it' {
        $r = @(pwsh -NoProfile -NonInteractive -Command "function la { 'mine' }; Import-Module '$script:Repo/DotForge.psd1'; la")
        $r | Should -Be 'mine'
    }
    It 'exports Get-DFConfig, which returns the session''s value' {
        $r = @(Invoke-DFChild "Start-DFSession -Config @{ Tools = @(); Theme = 'nord' } 3>`$null 6>`$null | Out-Null; Get-DFConfig Theme")
        $r[-1] | Should -Be 'nord'
    }
}

Describe 'the three manifests' {
    It 'export exactly the functions in their Public folders' {
        foreach ($k in $script:Manifests.Keys) {
            $m = Get-Manifest $script:Manifests[$k]
            $dir = Join-Path (Split-Path (Join-Path $script:Repo $script:Manifests[$k])) 'Public'
            $defined = foreach ($f in Get-ChildItem $dir -Filter '*.ps1') {
                [Management.Automation.Language.Parser]::ParseFile($f.FullName, [ref]$null, [ref]$null).FindAll({ $args[0] -is [Management.Automation.Language.FunctionDefinitionAst] }, $false).Name
            }
            @($m.FunctionsToExport | Sort-Object) | Should -Be @($defined | Where-Object { $_ -ne 'DFAliases' } | Sort-Object -Unique) -Because $k
        }
    }
    It 'export aliases only from the core, and every alias target is exported by one of them' {
        $all = foreach ($k in $script:Manifests.Keys) { (Get-Manifest $script:Manifests[$k]).FunctionsToExport }
        (Get-Manifest $script:Manifests['DotForge.Catalog']).AliasesToExport | Should -BeNullOrEmpty
        (Get-Manifest $script:Manifests['DotForge.Helpers']).AliasesToExport | Should -BeNullOrEmpty
        $r = @(Invoke-DFChild "foreach (`$a in (Get-Module DotForge).ExportedAliases.Values) { `$a.Definition }")
        # ll is PowerShell's own Get-ChildItem.
        foreach ($target in $r) { @($all) + 'Get-ChildItem' | Should -Contain $target }
    }
    It 'have the same version' {
        $v = foreach ($k in $script:Manifests.Keys) { (Get-Manifest $script:Manifests[$k]).ModuleVersion }
        @($v | Sort-Object -Unique).Count | Should -Be 1
    }
}

Describe 'Shared/' {
    It 'holds no session state' {
        foreach ($f in Get-ChildItem (Join-Path $script:Repo 'Shared') -Filter '*.ps1') {
            Get-Content $f.FullName -Raw | Should -Not -Match '\$script:DFSession' -Because $f.Name
        }
    }
}

Describe 'The module''s own code' {
    It 'never reads a property with ForEach-Object <name>: under -WhatIf that returns nothing' {
        $found = foreach ($file in git -C $script:Repo ls-files -- Shared Private Public Setup Modules Tools | Where-Object { $_ -match '\.psm?1$' }) {
            $ast = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $script:Repo $file), [ref]$null, [ref]$null)
            $ast.FindAll({ param($node) $node -is [System.Management.Automation.Language.CommandAst] -and $node.GetCommandName() -in 'ForEach-Object', '%' -and
                    $node.CommandElements.Count -gt 1 -and $node.CommandElements[1] -is [System.Management.Automation.Language.StringConstantExpressionAst] }, $true) |
                ForEach-Object { "${file}:$($_.Extent.StartLineNumber) $($_.Extent.Text)" }
        }
        $found | Should -BeNullOrEmpty -Because 'ForEach-Object { $_.Name } works under -WhatIf'
    }
}

Describe 'A command that loads only some of the setup files' {
    It 'names every file that those files use' {
        $ast = { param($File) [System.Management.Automation.Language.Parser]::ParseFile($File, [ref]$null, [ref]$null) }
        $definedIn = @{}
        foreach ($file in Get-ChildItem (Join-Path $script:Repo 'Setup') -Filter *.ps1) {
            foreach ($function in (& $ast $file.FullName).FindAll({ $args[0] -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $false)) { $definedIn[$function.Name] = $file.BaseName }
        }
        $calls = foreach ($file in Get-ChildItem (Join-Path $script:Repo 'Public'), (Join-Path $script:Repo 'Private') -Filter *.ps1) {
            foreach ($match in [regex]::Matches([IO.File]::ReadAllText($file.FullName), 'in Get-DFSetupFile -Name (?<names>[\w, ]+)\)')) { [pscustomobject]@{ File = $file.Name; Names = @($match.Groups['names'].Value -split ',\s*') } }
        }
        @($calls).Count | Should -BeGreaterThan 0
        $missing = foreach ($call in $calls) {
            foreach ($name in $call.Names) {
                foreach ($command in (& $ast (Join-Path $script:Repo "Setup/$name.ps1")).FindAll({ $args[0] -is [System.Management.Automation.Language.CommandAst] }, $true)) {
                    $needs = $definedIn["$($command.GetCommandName())"]
                    if ($needs -and $needs -notin $call.Names) { "$($call.File): $name.ps1 calls $($command.GetCommandName()), which is in $needs.ps1" }
                }
            }
        }
        $missing | Sort-Object -Unique | Should -BeNullOrEmpty
    }
}

Describe 'Argument completers' {
    It 'call only exported functions, because PowerShell runs them outside the module' {
        $manifests = @("$PSScriptRoot/../DotForge.psd1") + @(Get-ChildItem "$PSScriptRoot/../Modules" -Filter '*.psd1' -Recurse | ForEach-Object FullName)
        $exported = @($manifests | ForEach-Object { (Import-PowerShellDataFile $_).FunctionsToExport })
        # The catalog's three are T-109: that module is frozen until after 1.0.
        $private = foreach ($folder in $manifests | Where-Object { $_ -notlike '*DotForge.Catalog*' } | ForEach-Object { Join-Path (Split-Path $_) 'Public' }) {
            foreach ($file in Get-ChildItem $folder -Filter '*.ps1') {
                $tree = [System.Management.Automation.Language.Parser]::ParseFile($file.FullName, [ref]$null, [ref]$null)
                foreach ($attribute in $tree.FindAll({ param($node) $node -is [System.Management.Automation.Language.AttributeAst] -and $node.TypeName.Name -eq 'ArgumentCompleter' }, $true)) {
                    $attribute.FindAll({ param($node) $node -is [System.Management.Automation.Language.CommandAst] }, $true) | ForEach-Object { $_.GetCommandName() } |
                        Where-Object { $_ -like '*-DF*' -and $_ -notin $exported } | ForEach-Object { "$($file.Name): $_" }
                }
            }
        }
        @($private) | Should -BeNullOrEmpty
    }
}
