#Requires -Version 7.2
# Module files share one script scope when DotForge is imported, so two files
# initializing the same $script: variable at load time silently clobber each
# other (tests that dot-source files one at a time never see it).

Describe 'Module script-scope state' {
    BeforeAll { . "$PSScriptRoot/TestSupport.ps1" }
    It 'no two module files define the same function' {
        # The file loaded last wins silently: a second Clear-DFToolSetupState once replaced the one its caller meant.
        $owners = @{}
        foreach ($file in Get-ChildItem (Get-DFTestSourceDir) -Filter '*.ps1') {
            $ast = [System.Management.Automation.Language.Parser]::ParseFile($file.FullName, [ref]$null, [ref]$null)
            foreach ($statement in $ast.EndBlock.Statements) {
                if ($statement -is [System.Management.Automation.Language.FunctionDefinitionAst]) { $owners[$statement.Name] = @($owners[$statement.Name]) + $file.Name | Where-Object { $_ } }
            }
        }
        @($owners.GetEnumerator() | Where-Object { @($_.Value).Count -gt 1 } | ForEach-Object { "$($_.Key): $($_.Value -join ', ')" }) | Should -BeNullOrEmpty
    }
    It 'no two module files initialize the same $script: variable at load time' {
        $owners = @{}
        foreach ($file in Get-ChildItem (Get-DFTestSourceDir) -Filter '*.ps1') {
            $ast = [System.Management.Automation.Language.Parser]::ParseFile($file.FullName, [ref]$null, [ref]$null)
            # Top-level statements only (not inside functions).
            foreach ($stmt in $ast.EndBlock.Statements) {
                $assigns = $stmt.FindAll({ param($n)
                    $n -is [System.Management.Automation.Language.AssignmentStatementAst] -and
                    $n.Left -is [System.Management.Automation.Language.VariableExpressionAst] -and
                    $n.Left.VariablePath.UserPath -like 'script:*' }, $true)
                foreach ($a in $assigns) {
                    $name = $a.Left.VariablePath.UserPath -replace '^script:'
                    if (-not $owners[$name]) { $owners[$name] = [System.Collections.Generic.HashSet[string]]::new() }
                    $null = $owners[$name].Add($file.Name)
                }
            }
        }
        $shared = @($owners.GetEnumerator() | Where-Object { $_.Value.Count -gt 1 } |
            ForEach-Object { "$($_.Key): $($_.Value -join ', ')" })
        $shared | Should -BeNullOrEmpty
    }
}
