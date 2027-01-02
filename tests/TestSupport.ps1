# Shared helpers for the Pester suite. Dot-source from a test file's BeforeAll:
#     . "$PSScriptRoot/TestSupport.ps1"
# (Not named *.Tests.ps1, so Pester never runs it as a test file.)

# Set-DFTestXdg's save stack. Initialized here (in the test file's script scope,
# where this file is dot-sourced) so the helpers stay StrictMode-safe.
$script:DFTestSavedXdg = [System.Collections.Generic.Stack[hashtable]]::new()
$script:DFTestToolVariables = $null

# Tools' old config locations (${HOME}, ${APPDATA}, ${LOCALAPPDATA}) resolve
# under the test drive for every test file: activation looks there for config
# it would hide, and the developer's real config must never change a test's
# outcome. Get-DFNativeRoot reads this script variable (an environment variable
# could outlive the run in a live shell); a test that needs other roots mocks it.
$script:DFTestNativeRoot = Join-Path $TestDrive 'native-roots'

# What a release reads to see which variables your profile sets (Get-DFProfileUse): never the developer's own.
$script:DFTestProfilePath = Join-Path $TestDrive 'no-profile.ps1'

# Windows' own PATH, as a new shell gets it (Get-DFRegistryPath): empty, so that no test finds the developer's programs.
$script:DFTestRegistryPath = ''

# Desktop variables (HKCU\Environment) go to a scratch key instead, for every test file:
# Get-DFDesktopEnvKey reads this script variable, and Send-DFEnvironmentChange broadcasts
# nothing while it is set. Tests that write remove the key afterwards.
$script:DFTestDesktopEnvKey = "HKCU:\Software\DotForge-Tests\$([guid]::NewGuid())"

function Set-DFTestConfig {
    <#
    .SYNOPSIS
        Sets the session config the module files read through Get-DFConfig, without validation.
    .DESCRIPTION
        Tests dot-source the module files, so Get-DFConfig reads the test file's
        $script:DFSessionConfig. $null clears it (every Get-DFConfig returns its
        default). Use Set-DFSessionConfig instead to test validation warnings.
            BeforeEach { Set-DFTestConfig @{ Tools = @('bat') } }
            AfterEach  { Set-DFTestConfig $null }
    .PARAMETER Config
        The config hashtable, or $null.
    .OUTPUTS
        None.
    #>
    param([System.Collections.IDictionary]$Config)
    $copy = @{}
    if ($Config) { foreach ($k in $Config.Keys) { $copy[$k] = $Config[$k] } }
    $script:DFSessionConfig = $copy
    # As if it was passed to Start-DFSession -Config: Install-DFTool then doesn't read the config file.
    $script:DFSessionConfigured = $null -ne $Config; $script:DFConfigFromFile = $false
    $script:DFConfigProblem = $null; $script:DFConfigMistake = $null
}

function Reset-DFTestSession {
    <#
    .SYNOPSIS
        Clears the session state Start-DFSession and Register-DFTool keep, so tests don't see each other's tools.
    .DESCRIPTION
        Register-DFTool folds the session's requested tools into each call (so
        role winners are computed over everything requested). Within one test
        file that state persists, so every Describe that registers tools calls
        this from its BeforeEach. Also clears the per-name record cache and
        the full tool DB cache. Also forgets which environment values DotForge
        wrote (Get-DFEnvState), and the resolved themes.
    .OUTPUTS
        None.
    #>
    $script:DFSessionStatus = $null
    $script:DFSessionToolDb = @{}
    $script:DFConfigProblem = $null; $script:DFConfigMistake = $null
    $script:DFSessionRoleWinners = $null
    $script:DFToolRecordCache = @{}
    $script:DFToolDb = $null
    $script:DFBannerShown = $false
    $script:DFSessionStarted = $false
    $script:DFMachineRecordWarned = $false
    $script:DFSessionThemes = @{}
    $global:DFEnvState = $null
    $script:DFToolNotes = @{}
    $script:DFToolAliasesMade = $null
    $script:DFToolAliasMaker = $null
    $script:DFToolAliasLine = $null
    $script:DFPickerMaker = $null
    $script:DFCommandChosen = $null
    $script:DFCommandWarned = $null
    $script:DFCommandSwitched = $false
    $script:DFTypedCommands = $null
    $script:DFTypedPattern = $null
    $script:DFToolLinks = $null
    # A Nerd Font is "installed", so icons are on whatever this machine has; tests of
    # the icon gate set NerdFont or mock Get-DFNerdFontFace after Reset-DFIconsOn.
    $script:DFNerdFontPresent = $true
    $script:DFNerdFontNoticed = $true
}

function Set-DFTestToolReady {
    <#
    .SYNOPSIS
        Sets tools up as Install-DFTool does (the real setup step, on the test drive), so a load applies them.
    .DESCRIPTION
        A load leaves a tool that isn't set up alone. Skips a tool that isn't
        installed. Throws when a setup fails or needs an answer: a test of that
        belongs with the setup step's own tests.
    .PARAMETER Name
        The tools, or groups (+core).
    .PARAMETER ToolsPath
        Their folder, when not the module's.
    .PARAMETER Redo
        Set them up again (Install-DFTool -Redo).
    .OUTPUTS
        None.
    #>
    param([Parameter(Mandatory)][AllowEmptyCollection()][string[]]$Name, [string]$ToolsPath, [switch]$Redo)
    $pathArgs = if ($ToolsPath) { @{ ToolsPath = $ToolsPath } } else { @{} }
    $wanted = @(Resolve-DFRequestedTools -Tools $Name -GroupDb (Get-DFGroupDb) -KnownTools @(Get-DFToolNames @pathArgs) 3>$null)
    $records = if ($wanted) { Import-DFToolDb -Name $wanted.Name @pathArgs 3>$null } else { @{} }
    foreach ($tool in $records.Values) {
        if (-not (Test-DFToolAvailable -Executable $tool.executable -Type $tool.type)) { continue }
        $plan = Get-DFToolSetupPlan -Tool $tool -ToolsPath $ToolsPath -Redo:$Redo
        # What -UseDefaults answers.
        if ($plan.Question.Count) { $plan = Get-DFToolSetupPlan -Tool $tool -ToolsPath $ToolsPath -Choice Follow }
        if ($plan.Problem) { continue }   # a record that can't be read is the load's to report
        if ($plan.Done) {
            Update-DFMachineRecord { param([hashtable]$Tools) Set-DFEntryReady -Entry (Get-DFMachineRecordEntry -Tools $Tools -Name $tool.name) -Tool $tool }
            continue
        }
        $run = Invoke-DFToolSetupPlan -Tool $tool -Plan $plan -ToolsPath $ToolsPath
        if ($run.Reason) { throw "setup of $($tool.name): $($run.Reason)" }
    }
}

function Register-DFTestTool {
    <#
    .SYNOPSIS
        Sets tools up (Set-DFTestToolReady), then loads them with Register-DFTool.
    .OUTPUTS
        What Register-DFTool gives.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory, Position = 0)][string[]]$Name, [string]$ToolsPath)
    Set-DFTestToolReady @PSBoundParameters
    Register-DFTool @PSBoundParameters
}

function Start-DFTestSession {
    <#
    .SYNOPSIS
        Sets the config's tools up (Set-DFTestToolReady), then starts the session with it.
    .OUTPUTS
        What Start-DFSession gives.
    #>
    [CmdletBinding()]
    param([System.Collections.IDictionary]$Config, [string]$ToolsPath)
    $pathArgs = if ($ToolsPath) { @{ ToolsPath = $ToolsPath } } else { @{} }
    Set-DFTestConfig $Config
    if ($Config -and $Config['Tools']) { Set-DFTestToolReady -Name $Config['Tools'] @pathArgs }
    Start-DFSession @PSBoundParameters
}

function Get-DFTestToolRecord {
    <#
    .SYNOPSIS
        Loads Tools/<Name>.json as a normalized tool record, with its folder set to Tools/.
    .PARAMETER Name
        The tool name.
    .OUTPUTS
        PSCustomObject. The record ConvertTo-DFToolRecord returns.
    #>
    param([Parameter(Mandatory)][string]$Name)
    $toolsDir = Join-Path $PSScriptRoot '..' 'Tools'
    $record = ConvertTo-DFToolRecord (Get-Content (Join-Path $toolsDir "$Name.json") -Raw | ConvertFrom-Json)
    $record.folder = (Resolve-Path $toolsDir).Path
    $record
}

function Get-DFTestModuleFile {
    <#
    .SYNOPSIS
        Returns every module source file, in the order DotForge.psm1 loads them.
    .DESCRIPTION
        Tests dot-source the module's own files (rather than Import-Module) so
        Mock works on private functions without -ModuleName. Loading all of them,
        in the psm1's order, replaces hand-maintained per-test load lists: a new
        private dependency can no longer break unrelated test files.

        Dot-sourcing must happen in the test's scope, so this returns paths:
            BeforeAll {
                . "$PSScriptRoot/TestSupport.ps1"
                foreach ($f in Get-DFTestModuleFile) { . $f }
            }
        Tools/*.ps1 companions are not included; a test loads its sidecar itself.
        The on-demand modules (Modules/DotForge.Catalog, Modules/DotForge.Helpers)
        are loaded into the same scope, so a test can reach any function.
    .OUTPUTS
        System.String[]. Absolute paths: Shared/, Private/, Public/, Setup/, then each
        on-demand module's Private/ and Public/.
    #>
    $root = Split-Path $PSScriptRoot -Parent
    # Same enumeration as DotForge.psm1 (and the on-demand modules' loaders), so
    # load order -- and therefore which $script: initializer runs first -- matches.
    foreach ($dir in Get-DFTestSourceDir) {
        (Get-ChildItem -Path $dir -Filter '*.ps1').FullName
    }
}

function Get-DFTestToolVariable {
    <#
    .SYNOPSIS
        Every variable that leads a tool to a folder or file of its own (xdg.vars in the tool records), read once.
    .OUTPUTS
        System.String.
    #>
    if (-not $script:DFTestToolVariables) {
        $records = Get-Content -LiteralPath (Join-Path $PSScriptRoot '../data/tool-registry.json') -Raw | ConvertFrom-Json -AsHashtable
        $script:DFTestToolVariables = [string[]]@($records['tools'].Values | ForEach-Object { $vars = ${_}['record']['xdg']?['vars']; if ($vars) { $vars.Keys } } | Where-Object { $_ -notlike 'XDG_*' -and $_ -ne 'GIT_CONFIG_GLOBAL' } | Select-Object -Unique)
    }
    $script:DFTestToolVariables
}

function Set-DFTestXdg {
    <#
    .SYNOPSIS
        Points the five XDG_*_HOME variables at folders under $TestDrive, saving the originals.
    .DESCRIPTION
        An unset XDG variable means the real default folder under $HOME
        (Get-DFXdgPath), so a test that can reach any cache/state/config/data
        writer must redirect them all. Pair with Restore-DFTestXdg:
            BeforeEach { Set-DFTestXdg }
            AfterEach  { Restore-DFTestXdg }
        Folders are not created; DotForge creates what it writes. The variables
        that lead tools to their folders (xdg.vars in the records) are unset
        until Restore-DFTestXdg. PATH is put back with them: loading a tool can
        add to it, and all test files of a run share it.
    .PARAMETER Root
        Parent folder for the five homes. Default: $TestDrive\xdg.
    .OUTPUTS
        None.
    #>
    param([string]$Root = (Join-Path $TestDrive 'xdg'))
    # A stack, so nested use (BeforeAll in a Describe, BeforeEach in a Context
    # inside it) restores each level in turn instead of losing the outer save.
    $saved = @{ PATH = [Environment]::GetEnvironmentVariable('PATH', 'Process') }
    foreach ($kind in 'CONFIG', 'CACHE', 'DATA', 'STATE', 'BIN') {
        $name = "XDG_${kind}_HOME"
        $saved[$name] = [Environment]::GetEnvironmentVariable($name, 'Process')
        [Environment]::SetEnvironmentVariable($name, (Join-Path $Root $kind.ToLowerInvariant()), 'Process')
    }
    # git's global config too: activating delta runs `git config --global`, and no
    # test may ever change the developer's real one. (Restored with the XDG folders.)
    # And every variable that leads a tool to its folder: with the developer's own, a test that reads the real records would reach their real files.
    foreach ($name in Get-DFTestToolVariable) {
        $saved[$name] = [Environment]::GetEnvironmentVariable($name, 'Process')
        [Environment]::SetEnvironmentVariable($name, [NullString]::Value, 'Process')
    }
    $saved['GIT_CONFIG_GLOBAL'] = [Environment]::GetEnvironmentVariable('GIT_CONFIG_GLOBAL', 'Process')
    New-Item -ItemType Directory -Path $Root -Force | Out-Null
    [Environment]::SetEnvironmentVariable('GIT_CONFIG_GLOBAL', (Join-Path $Root 'gitconfig'), 'Process')
    $script:DFTestSavedXdg.Push($saved)
}

function Restore-DFTestXdg {
    <#
    .SYNOPSIS
        Restores the XDG_*_HOME values Set-DFTestXdg saved (unset ones become unset again).
    .OUTPUTS
        None.
    #>
    if ($script:DFTestSavedXdg.Count -eq 0) {
        throw 'Restore-DFTestXdg called without a matching Set-DFTestXdg.'
    }
    foreach ($entry in $script:DFTestSavedXdg.Pop().GetEnumerator()) {
        [Environment]::SetEnvironmentVariable($entry.Key, $entry.Value, 'Process')
    }
}

function Remove-DFTestGlobal {
    <#
    .SYNOPSIS
        Removes global functions and aliases a test defined, and nothing else.
    .DESCRIPTION
        Remove-Item ignores a scope qualifier on the Function: and Alias:
        drives: `Remove-Item function:global:git` silently does nothing, so a
        stub defined with `function global:git {}` outlived its test and every
        later test file in the run called the stub instead of git.exe.
        An unqualified `Remove-Item function:git` is no better: it removes the
        nearest definition, which may be a copy the test file dot-sourced.

        This runs the removal inside a throwaway module. A module's scope chain
        is module, then global, skipping the caller's scopes, so the name
        resolves to the global definition only.
    .PARAMETER Function
        Global function names to remove. Missing names are ignored.
    .PARAMETER Alias
        Global alias names to remove. Missing names are ignored.
    .EXAMPLE
        AfterEach { Remove-DFTestGlobal -Function git, scoop -Alias sins }
    .OUTPUTS
        None.
    #>
    param([string[]]$Function = @(), [string[]]$Alias = @())
    $scope = New-Module -ScriptBlock { }
    & $scope {
        param($Function, $Alias)
        foreach ($n in $Function) {
            if (Test-Path "function:global:$n") { Remove-Item -LiteralPath "function:$n" -Force }
        }
        foreach ($n in $Alias) {
            # Test-Path alias:global:<n> is always false, even for an existing global
            # alias, so ask Get-Alias for the global scope directly.
            if (Get-Alias -Name $n -Scope Global -ErrorAction Ignore) { Remove-Alias -Name $n -Scope Global -Force }
        }
    } $Function $Alias
}

function Get-DFTestSourceDir {
    <#
    .SYNOPSIS
        Every folder of module source files, in load order: Shared, the core's Private and Public, Setup, then each on-demand module's.
    .OUTPUTS
        System.String[]. Absolute folder paths.
    #>
    $root = Split-Path $PSScriptRoot -Parent
    foreach ($d in 'Shared', 'Private', 'Public', 'Setup') { Join-Path $root $d }
    foreach ($m in 'DotForge.Catalog', 'DotForge.Helpers') {
        foreach ($d in 'Private', 'Public') { Join-Path $root 'Modules' $m $d }
    }
}
