#Requires -Version 7.2

# A role whose chosen tool sets git's settings (commit-signing). Install-DFTool writes them (Setup/DFSetupGitRole.ps1); a load only
# compares your config with the machine record, both in memory already.

function Get-DFGitRoleHolder {
    <#
    .SYNOPSIS
        The tool whose settings git has for a role, as the machine record says.
    .PARAMETER Role
        The role; every role when left out.
    .OUTPUTS
        pscustomobject per role: Role; Tool; Key (SigningKey as it was in your config then).
    #>
    [CmdletBinding()]
    param([string]$Role)
    $tools = (Get-DFMachineRecordState).Tools
    if (-not $tools) { return }
    foreach ($name in $tools.Keys) {
        $held = $tools[$name]['gitRoles']
        if (-not $held) { continue }
        foreach ($item in $held.Keys) {
            if (-not $Role -or $item -eq $Role) { [pscustomobject]@{ Role = $item; Tool = $name; Key = "$($held[$item]['key'])" } }
        }
    }
}

function Write-DFGitRoleNotice {
    <#
    .SYNOPSIS
        Warns when your config names another tool or key for a role than the ones git was set up with, and names the command that changes it.
    .DESCRIPTION
        Doesn't start git or read a file. Says nothing about a tool that isn't
        loaded: another line does.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param()
    if (-not $script:DFSessionStatus) { return }
    $defaults = Get-DFConfig Defaults -Default @{}
    $holders = @(Get-DFGitRoleHolder)
    if (-not $defaults.Count -and -not $holders) { return }
    $roleDb = Get-DFRoleDb
    foreach ($role in @(@($defaults.Keys) + @($holders | ForEach-Object { $_.Role }) | Where-Object { $_ -and $roleDb[$_]?.onlyNamed } | Select-Object -Unique)) {
        $holder = $holders | Where-Object Role -eq $role | Select-Object -First 1
        $chosen = "$($defaults[$role])"
        $tool = if ($chosen) { $chosen } else { "$($holder.Tool)" }
        if ($tool -in @(Get-DFConfig SkipSetup)) { continue }
        $loaded = $script:DFSessionStatus[$tool]?.State -eq 'Active'
        if (-not $chosen) {
            # A misspelled role or setting looks the same as none. Its own message says so.
            if (Get-DFConfigProblem) { continue }
            Write-Warning "DotForge: your config no longer names a tool for $role, and git still uses $tool. Run $(if ($loaded) { Get-DFNextCommand -For NotSetUp -Name $tool } else { 'Sync-DFTool' }) to put your earlier git settings back."
        } elseif ($loaded -and $holder.Tool -ne $chosen) {
            Write-Warning "DotForge: your config names $chosen for $role, and git isn't set up for it yet. Run $(Get-DFNextCommand -For NotSetUp -Name $chosen)."
        } elseif ($loaded -and $holder.Key -ne "$(Get-DFConfig SigningKey)") {
            Write-Warning "DotForge: your config has another SigningKey than git was set up with. Run $(Get-DFNextCommand -For NotSetUp -Name $chosen)."
        }
    }
}
