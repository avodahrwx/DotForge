# DotForge startup core, bundled by build/Build-DFCoreBundle.ps1. Do not edit: edit the sources.
# sources-sha256: 9fba644e5ec1809b7ffe512d3527ccb3dc400ff842f94c9f0e2b473c89aba344

# ---- Shared/ConvertTo-DFPath.ps1
#Requires -Version 7.2

function ConvertTo-DFPath {
    <#
    .SYNOPSIS
        Canonicalizes an absolute path: native separators, no ./.., no trailing
        separator, with a leading ~ expanded to $HOME.
    .DESCRIPTION
        The single path-normalization primitive for DotForge. Returns
        [System.IO.Path]::GetFullPath's canonical form with a root-aware
        trailing-separator strip. Null/empty pass through untouched. A relative
        path is a probable bug: it is returned unchanged with a warning, never
        silently bound to the current directory. Works on paths that do not exist
        yet (no filesystem access, except that an existing 8.3 short-name segment
        is expanded to its long form).
    .PARAMETER Path
        The path to canonicalize.
    .OUTPUTS
        [string] the canonical path, or the input unchanged for null/empty/relative.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Position = 0)][string]$Path)

    if ([string]::IsNullOrEmpty($Path)) { return $Path }

    # Expand a leading ~ (whole path, or immediately followed by a separator) to
    # $HOME. Never a ~ elsewhere — that would corrupt Windows 8.3 short names
    # (C:\PROGRA~1) or a literal filename.
    if ($Path -eq '~' -or $Path -match '^~[\\/]') {
        $Path = $HOME + $Path.Substring(1)
    }

    if (-not [System.IO.Path]::IsPathRooted($Path)) {
        Write-Warning "ConvertTo-DFPath: '$Path' is not an absolute path — returned unchanged."
        return $Path
    }

    $full = [System.IO.Path]::GetFullPath($Path)
    $root = [System.IO.Path]::GetPathRoot($full)
    if ($full.Length -gt $root.Length) {
        $full = $full.TrimEnd([System.IO.Path]::DirectorySeparatorChar,
                              [System.IO.Path]::AltDirectorySeparatorChar)
    }
    $full
}

function Get-DFXdgPath {
    <#
    .SYNOPSIS
        Returns one XDG base folder: the environment variable if set, otherwise the XDG default under $HOME.
    .DESCRIPTION
        The single place DotForge decides where its config, data, state, cache
        and bin folders are, so "the variable isn't set" is never a special case
        anywhere else. Defaults follow the XDG Base Directory spec:

            Config  $HOME\.config         Data   $HOME\.local\share
            State   $HOME\.local\state    Cache  $HOME\.cache
            Bin     $HOME\.local\bin      (XDG_BIN_HOME is not in the spec; the location is)

        The result is canonical (ConvertTo-DFPath). Reading never sets the
        variable; Start-DFSession exports them for other programs.
    .PARAMETER Kind
        Config, Data, State, Cache or Bin.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory, Position = 0)]
        [ValidateSet('Config', 'Data', 'State', 'Cache', 'Bin')]
        [string]$Kind
    )
    $value = [Environment]::GetEnvironmentVariable("XDG_$($Kind.ToUpperInvariant())_HOME")
    if (-not $value) {
        $value = switch ($Kind) {
            'Config' { Join-Path $HOME '.config' }
            'Data'   { Join-Path $HOME '.local' 'share' }
            'State'  { Join-Path $HOME '.local' 'state' }
            'Cache'  { Join-Path $HOME '.cache' }
            'Bin'    { Join-Path $HOME '.local' 'bin' }
        }
    }
    ConvertTo-DFPath $value
}

# ---- Shared/DFCommandInput.ps1
#Requires -Version 7.2

# What a command does with input it doesn't take. PowerShell reports an error for each piped object and then runs the command all the same, and it turns an object
# given for a name into text. So each command asks here first, and does nothing when it got something else than a name.
# See docs/superpowers/specs/2027-01-01-installations-design.md (N13).

function Get-DFInputRefusal {
    <#
    .SYNOPSIS
        Why a command does nothing: something was piped into it, also an empty pipeline, though it takes nothing from one, or it got an object where a tool's name belongs.
    .PARAMETER Invocation
        The command's $MyInvocation.
    .PARAMETER Name
        What it got for the names of tools, as text. Leave it out for a command that takes none.
    .OUTPUTS
        System.String: the sentence for its error; nothing when it can go on.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][System.Management.Automation.InvocationInfo]$Invocation, [AllowNull()][AllowEmptyCollection()][AllowEmptyString()][string[]]$Name)
    $command = $Invocation.MyCommand
    if ($Invocation.ExpectingInput) {
        return "DotForge: $command takes nothing from a pipeline, so it did nothing. $(if ($command.Parameters.ContainsKey('Name')) { "Type the name after it: $(Format-DFNameCommand -Command $command -Name '<name>')" } else { "Type it by itself: $command" })"
    }
    # A list inside a list becomes blanks, one between each of its objects.
    $objects = @($Name | Where-Object { $_ -match '^\s*@\{|^\s+$' } | ForEach-Object { Get-DFObjectTool -Text $_ })
    if (-not $objects) { return }
    $tools = @(@($Name | Where-Object { $_ -and $_ -notmatch '^\s*@\{|^\s+$' }) + @($objects | ForEach-Object { $_.Name }) | Where-Object { $_ } | Select-Object -Unique)
    "DotForge: $command takes the name of a tool and got $($objects[0].What), so it did nothing.$(if ($tools) { " For the tool$(if ($tools.Count -gt 1) { 's' }): $(Format-DFNameCommand -Command $command -Name ($tools -join ', '))" })"
}

function Format-DFNameCommand {
    <#
    .SYNOPSIS
        A command with a name, as you'd type it.
    .PARAMETER Command
        The command.
    .PARAMETER Name
        The name, or several with commas.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][System.Management.Automation.CommandInfo]$Command, [Parameter(Mandatory)][string]$Name)
    $set = @($Command.ParameterSets | Where-Object { 'Name' -in @($_.Parameters | ForEach-Object { $_.Name }) })[0]
    $first = @($set.Parameters | Where-Object { $_.Name -eq 'Name' -and $_.Position -eq 0 })
    $more = @($set.Parameters | Where-Object { $_.IsMandatory -and $_.Name -ne 'Name' } | ForEach-Object { " -$($_.Name) <$($_.Name.ToLowerInvariant())>" })
    "$Command $(if (-not $first) { '-Name ' })$Name$(-join $more)"
}

function Get-DFObjectTool {
    <#
    .SYNOPSIS
        Which tool an object is about, by the text PowerShell makes of it: @{Tool=curl; Version=8.24}. That text is the same for what Get-DFToolStatus -Installations returns, a selection of its properties, and what was read back from a file.
    .PARAMETER Text
        The text.
    .OUTPUTS
        pscustomobject: What ("an installation of curl", "an object"); Installation (whether it's one); Name (the tool; empty when it can't be told, and for another product's program).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][AllowEmptyString()][string]$Text)
    $name = foreach ($property in 'Tool', 'Name') { if ($Text -match "(?:^\s*@\{|; )$property=([\w.+-]+)(?:; |\}$)") { $Matches[1]; break } }
    $installation = [bool]$name -and $Text -match '^\s*@\{(?:.*; )?Tool=' -and $Text -match '(?:^\s*@\{|; )(Version|Paths?|Program|PartOf|OtherProduct|Via|Package|InUse|Resolved)='
    # A command for the tool would be about another program than this one.
    if ($installation -and $Text -match '; OtherProduct=True(?:; |\}$)') { return [pscustomobject]@{ What = "a program of another product that only has the same file name as $name's"; Installation = $true; Name = '' } }
    [pscustomobject]@{ What = $(if ($installation) { "an installation of $name" } else { 'an object' }); Installation = $installation; Name = "$name" }
}

# ---- Shared/DFDesktopEnv.ps1
#Requires -Version 7.2

# Desktop variables: the Windows user environment (HKCU\Environment) that programs started
# outside pwsh see. A record suggests them (desktop); Install-DFTool writes them,
# never a load. See docs/superpowers/specs/2026-10-26-desktop-variables-design.md.

function Test-DFIsWindows {
    <#
    .SYNOPSIS
        Whether this is Windows, the only place desktop variables exist (a seam tests mock).
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param()
    [bool]$IsWindows
}

function Get-DFDesktopEnvKey {
    <#
    .SYNOPSIS
        The registry key holding the user environment: HKCU:\Environment.
    .DESCRIPTION
        The test suite's loader sets the script variable DFTestDesktopEnvKey
        (tests/TestSupport.ps1) to a scratch key, so no test reads or writes the
        developer's real environment. A test that imports the module can't see
        that variable, so build/Test-DFFull.ps1 also sets
        DF_TEST_DESKTOP_ENV_KEY for its run; only a key under
        HKCU:\Software\DotForge-Tests is accepted from it.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()
    $testKey = Get-Variable -Name DFTestDesktopEnvKey -Scope Script -ValueOnly -ErrorAction Ignore
    if ($testKey) { return $testKey }
    if ($Env:DF_TEST_DESKTOP_ENV_KEY -like 'HKCU:\Software\DotForge-Tests\*') { return $Env:DF_TEST_DESKTOP_ENV_KEY }
    'HKCU:\Environment'
}

function Open-DFDesktopEnvKey {
    <#
    .SYNOPSIS
        Opens Get-DFDesktopEnvKey (an HKCU: path) as a RegistryKey; $null when it doesn't exist and -Create isn't given.
    .PARAMETER Create
        Create the key (and open it writable).
    .PARAMETER Writable
        Open it writable.
    .OUTPUTS
        Microsoft.Win32.RegistryKey, or $null.
    #>
    [CmdletBinding()]
    param([switch]$Create, [switch]$Writable)
    $subKey = (Get-DFDesktopEnvKey) -replace '^HKCU:\\', ''
    if ($Create) { return [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey($subKey, $true) }
    [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey($subKey, [bool]$Writable)
}

function Get-DFDesktopEnvValue {
    <#
    .SYNOPSIS
        A variable's value in the Windows user environment, unexpanded (%USERPROFILE% stays as written), or $null.
    .PARAMETER Name
        The variable.
    .OUTPUTS
        System.String, or $null when it is absent or this isn't Windows.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Name)
    if (-not (Test-DFIsWindows)) { return $null }
    $key = Open-DFDesktopEnvKey
    if (-not $key) { return $null }
    try { $key.GetValue($Name, $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames) }
    finally { $key.Dispose() }
}

function Set-DFDesktopEnvValue {
    <#
    .SYNOPSIS
        Writes a variable to the Windows user environment, without a broadcast (Send-DFEnvironmentChange sends one for all).
    .DESCRIPTION
        A value replacing an ExpandString value stays ExpandString; a new value
        is a plain String.
    .PARAMETER Name
        The variable.
    .PARAMETER Value
        Its value.
    .PARAMETER Expand
        Make a new value ExpandString: it has %VARIABLES% in it.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Name, [Parameter(Mandatory)][string]$Value, [switch]$Expand)
    # A failed write throws (a terminating error): callers must never go on as if it were written.
    $key = $null
    try {
        $key = Open-DFDesktopEnvKey -Create
        $kind = if ($key.GetValueNames() -contains $Name) { $key.GetValueKind($Name) } elseif ($Expand) { [Microsoft.Win32.RegistryValueKind]::ExpandString } else { [Microsoft.Win32.RegistryValueKind]::String }
        if ($kind -ne [Microsoft.Win32.RegistryValueKind]::ExpandString) { $kind = [Microsoft.Win32.RegistryValueKind]::String }
        $key.SetValue($Name, $Value, $kind)
    } catch { throw } finally { if ($key) { $key.Dispose() } }
}

function Test-DFDesktopEnvExpand {
    <#
    .SYNOPSIS
        Whether Windows expands %VARIABLES% in a variable of the user environment (ExpandString).
    .PARAMETER Name
        The variable.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][string]$Name)
    $key = Open-DFDesktopEnvKey
    if (-not $key) { return $false }
    try { $key.GetValueNames() -contains $Name -and $key.GetValueKind($Name) -eq [Microsoft.Win32.RegistryValueKind]::ExpandString } finally { $key.Dispose() }
}

function Remove-DFDesktopEnvValue {
    <#
    .SYNOPSIS
        Removes a variable from the Windows user environment, without a broadcast.
    .PARAMETER Name
        The variable.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Name)
    # A failed removal throws (a terminating error), like Set-DFDesktopEnvValue.
    $key = $null
    try {
        $key = Open-DFDesktopEnvKey -Writable
        if ($key) { $key.DeleteValue($Name, $false) }
    } catch { throw } finally { if ($key) { $key.Dispose() } }
}

function Invoke-DFSettingChangeBroadcast {
    <#
    .SYNOPSIS
        Tells running programs the environment changed: one WM_SETTINGCHANGE "Environment" broadcast, 2 s per window, skipping hung ones.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param()
    if (-not ('DotForge.UserEnv' -as [type])) {
        Add-Type -Namespace DotForge -Name UserEnv -MemberDefinition '
            [DllImport("user32.dll", CharSet = CharSet.Unicode)]
            public static extern IntPtr SendMessageTimeout(IntPtr hWnd, uint msg, UIntPtr wParam, string lParam,
                uint flags, uint timeoutMs, out UIntPtr result);'
    }
    $result = [UIntPtr]::Zero
    # HWND_BROADCAST, WM_SETTINGCHANGE, SMTO_ABORTIFHUNG
    $null = [DotForge.UserEnv]::SendMessageTimeout([IntPtr]0xffff, 0x1A, [UIntPtr]::Zero, 'Environment', 2, 2000, [ref]$result)
}

function Send-DFEnvironmentChange {
    <#
    .SYNOPSIS
        Broadcasts one environment change after DotForge wrote desktop variables; nothing while tests redirect the key.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param()
    if ((Get-DFDesktopEnvKey) -ne 'HKCU:\Environment' -or -not (Test-DFIsWindows)) { return }
    Invoke-DFSettingChangeBroadcast
}

function Get-DFDesktopEnvExpected {
    <#
    .SYNOPSIS
        The desktop variables a record suggests, with the values the session uses for them.
    .DESCRIPTION
        Each name in the record's desktop list takes its xdg.vars value (a
        canonical path) or its env value, both expanded through Expand-DFXdgPath.
    .PARAMETER Tool
        A normalized tool record.
    .OUTPUTS
        pscustomobject per variable: Name, Value.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool)
    foreach ($name in @($Tool.desktop)) {
        $path = if ($Tool.xdg?.vars) { $Tool.xdg.vars.PSObject.Properties[$name]?.Value }
        $value = if ($path) { ConvertTo-DFPath (Expand-DFXdgPath $path) }
                 elseif ($Tool.env) { $plain = $Tool.env.PSObject.Properties[$name]?.Value; if ($null -ne $plain) { Expand-DFXdgPath "$plain" } }
        if ($null -ne $value) { [pscustomobject]@{ Name = $name; Value = $value } }
    }
}

function Expand-DFDesktopEnvValue {
    <#
    .SYNOPSIS
        Expands %VARIABLES% in a user-environment value the way desktop apps get them.
    .DESCRIPTION
        Each name is looked up in the user environment, then the machine's,
        then this process's (Windows' own, such as USERPROFILE) unless DotForge
        set it in this shell only: desktop apps never see those. A name found
        nowhere stays as written.
    .PARAMETER Value
        The value, as stored.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Value)
    $written = ${global:DFEnvState}?.Written
    $expanded = $Value
    foreach ($match in [regex]::Matches($Value, '%([^%]+)%')) {
        $name = $match.Groups[1].Value
        $found = Get-DFDesktopEnvValue -Name $name
        if (-not $found) { $found = [Environment]::GetEnvironmentVariable($name, 'Machine') }
        if (-not $found -and -not ($written -and $written.ContainsKey($name))) { $found = [Environment]::GetEnvironmentVariable($name, 'Process') }
        if ($found) { $expanded = $expanded.Replace($match.Value, $found) }
    }
    $expanded
}

function Test-DFDesktopEnvMatch {
    <#
    .SYNOPSIS
        Whether a value in the user environment is the one DotForge would write: %VARIABLES% expanded as desktop apps see them, full paths compared canonically, other text case-insensitively.
    .PARAMETER Current
        The value in the user environment; may be $null.
    .PARAMETER Value
        DotForge's value.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([AllowNull()][string]$Current, [Parameter(Mandatory)][string]$Value)
    if (-not $Current) { return $false }
    $expanded = Expand-DFDesktopEnvValue -Value $Current
    if ([IO.Path]::IsPathFullyQualified($expanded) -and [IO.Path]::IsPathFullyQualified($Value)) {
        return (ConvertTo-DFPath $expanded) -eq (ConvertTo-DFPath $Value)
    }
    [string]::Equals($expanded, $Value, [StringComparison]::OrdinalIgnoreCase)
}

function Get-DFDesktopEnvNote {
    <#
    .SYNOPSIS
        Status notes for the desktop variables a tool suggests that desktop apps don't have, or have with another value.
    .PARAMETER Tool
        A normalized tool record.
    .DESCRIPTION
        The note names the command that sets what is missing: Install-DFTool,
        with -Redo for what you removed after DotForge set it.
    .PARAMETER Skip
        Variables to say nothing about (Get-DFDesktopEnvSkip).
    .OUTPUTS
        System.String per note (variables, then Path entries); nothing off Windows, with DesktopConfig = $false, for a record without desktop or desktopPath, or when every value matches.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [AllowEmptyCollection()][string[]]$Skip = @())
    if ((-not @($Tool.desktop).Count -and -not @($Tool.desktopPath).Count) -or -not (Test-DFIsWindows) -or -not (Get-DFConfig DesktopConfig -Default $true)) { return }
    $written = Read-DFDesktopEnvState
    foreach ($want in @(Get-DFDesktopEnvExpected -Tool $Tool)) {
        $current = Get-DFDesktopEnvValue -Name $want.Name
        if ($want.Name -in $Skip) { continue }
        if (-not $current) {
            $command = if (${written}?.Vars?.ContainsKey($want.Name)) { "Install-DFTool $($Tool.name) -Redo" } else { Get-DFNextCommand -For NotSetUp -Name $Tool.name }
            "$($want.Name) isn't set for desktop apps; $command sets it"
        }
        elseif (-not (Test-DFDesktopEnvMatch -Current $current -Value $want.Value)) { "desktop apps see $($want.Name) = $current" }
    }
    Get-DFDesktopPathNote -Tool $Tool -Written $written
}

function Read-DFDesktopEnvState {
    <#
    .SYNOPSIS
        Reads what DotForge wrote to the user environment, from the machine record: Vars (variable -> { tool, value, since }) and Path (folder -> { tool, since }).
    .DESCRIPTION
        $null, without a message, when the record can't be read: callers then
        write and remove nothing, and say why (Get-DFMachineRecordError).
    .OUTPUTS
        System.Management.Automation.PSCustomObject with Vars and Path hashtables, or $null.
    #>
    [CmdletBinding()]
    param()
    $tools = (Get-DFMachineRecordState).Tools
    if ($null -eq $tools) { return $null }
    Get-DFRecordDesktop -Tools $tools
}

function Save-DFDesktopEnvState {
    <#
    .SYNOPSIS
        Records what DotForge wrote to the user environment in the machine record, keeping everything else in it.
    .PARAMETER State
        Read-DFDesktopEnvState's object: Vars (variable -> { tool, value, since }) and Path (folder -> { tool, since }).
    .OUTPUTS
        None. Throws, and writes nothing, when the record can't be read.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$State)
    Update-DFMachineRecord {
        param([hashtable]$Tools)
        Set-DFRecordDesktop -Tools $Tools -State $State
    }
}

function Remove-DFDesktopEnvSet {
    <#
    .SYNOPSIS
        Removes the desktop variables and Path entries DotForge wrote for some tools: each only while it is still what DotForge wrote.
    .DESCRIPTION
        A variable whose value changed since is left (Changed), and said so.
        A Path entry is removed wherever it now is (the first matching
        segment, once); one already gone is Removed with nothing to write.
        Either way the record is dropped: DotForge no longer owns it. One
        that can't be removed (the registry write fails) is Failed and stays
        recorded, and a non-terminating error says why. The user Path is
        written once, one broadcast follows when anything was removed, and
        the state is saved.
    .PARAMETER Tool
        The tools; none means every tool in the state.
    .PARAMETER State
        Read-DFDesktopEnvState's object (not $null); its Vars and Path are updated and saved.
    .OUTPUTS
        DotForge.DesktopEnvResult per recorded variable and Path entry: Kind, Tool, Name, Value, Current, Action (Removed, Changed or Failed).
    #>
    [CmdletBinding()]
    param([string[]]$Tool, [Parameter(Mandatory)][pscustomobject]$State)
    $variableRemoval = Remove-DFDesktopEnvVariable -Tool $Tool -State $State
    $pathRemoval = Remove-DFDesktopEnvPathEntry -Tool $Tool -State $State
    if ($variableRemoval.Removed -or $pathRemoval.Removed) { Send-DFEnvironmentChange }
    if ($variableRemoval.Results -or $pathRemoval.Results) { Save-DFDesktopEnvState -State $State }
    $variableRemoval.Results
    $pathRemoval.Results
    foreach ($failure in @($variableRemoval.Errors) + @($pathRemoval.Errors)) {
        Write-Error "DotForge: $failure It stays recorded; run Remove-DFDesktopEnv again once it can be written."
    }
}

function New-DFDesktopEnvRemoval {
    <#
    .SYNOPSIS
        One removal result (DotForge.DesktopEnvResult).
    .PARAMETER Kind
        Variable or Path.
    .PARAMETER Tool
        The recorded tool.
    .PARAMETER Name
        The variable; Path for a Path entry.
    .PARAMETER Value
        What DotForge wrote; the folder for a Path entry.
    .PARAMETER Current
        What is there now; may be $null.
    .PARAMETER Action
        Removed, Changed or Failed.
    .OUTPUTS
        DotForge.DesktopEnvResult.
    #>
    [CmdletBinding()]
    param([string]$Kind, [string]$Tool, [string]$Name, [string]$Value, [AllowNull()][string]$Current, [string]$Action)
    [pscustomobject]@{
        PSTypeName = 'DotForge.DesktopEnvResult'; Kind = $Kind; Tool = $Tool; Name = $Name; Value = $Value
        Current = if ($Current) { $Current } else { $null }; Action = $Action
    }
}

function Remove-DFDesktopEnvVariable {
    <#
    .SYNOPSIS
        Removes the recorded desktop variables of some tools while unchanged, and drops their records (state not saved).
    .PARAMETER Tool
        The tools; none means all.
    .PARAMETER State
        Read-DFDesktopEnvState's object; its Vars are updated.
    .OUTPUTS
        pscustomobject: Results (DotForge.DesktopEnvResult per variable), Removed (how many were deleted) and Errors (why each Failed one failed).
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'Console lines that are the point of the command, as in Remove-DFDesktopEnv.')]
    [CmdletBinding()]
    param([string[]]$Tool, [Parameter(Mandatory)][pscustomobject]$State)
    $vars = $State.Vars
    $removed = 0
    $errors = [System.Collections.Generic.List[string]]::new()
    $results = foreach ($name in @($vars.Keys | Where-Object { -not $Tool -or $vars[$_].tool -in $Tool } | Sort-Object)) {
        $entry = $vars[$name]
        $current = Get-DFDesktopEnvValue -Name $name
        # DotForge never sets the variable Path (desktopPath entries are segments): a record naming it isn't one it wrote.
        $action = if ($name -eq 'Path') { 'Changed' }
                  elseif (-not $current -or (Test-DFDesktopEnvMatch -Current $current -Value $entry.value)) { 'Removed' } else { 'Changed' }
        if ($action -eq 'Removed' -and $current) {
            try { Remove-DFDesktopEnvValue -Name $name; $removed++ }
            catch { $action = 'Failed'; $errors.Add("couldn't remove ${name} ($($_.Exception.Message)).") }
        }
        if ($name -eq 'Path') { Write-Host "Left ${name}: DotForge never sets it as a variable, so that record isn't one it wrote." }
        elseif ($action -eq 'Changed') { Write-Host "Left ${name} = ${current}: it changed since DotForge set it to $($entry.value)." }
        if ($action -ne 'Failed') { $vars.Remove($name) }
        New-DFDesktopEnvRemoval -Kind Variable -Tool $entry.tool -Name $name -Value $entry.value -Current $current -Action $action
    }
    [pscustomobject]@{ Results = @($results); Removed = $removed; Errors = @($errors) }
}

function Remove-DFDesktopEnvPathEntry {
    <#
    .SYNOPSIS
        Removes the recorded Path entries of some tools from the user Path, one write for all, and drops their records (state not saved).
    .DESCRIPTION
        Each folder's first matching segment goes, wherever it is, but only
        one written as the folder (any spelling: case, trailing separator,
        %VARIABLES%), which is what DotForge wrote
        (Find-DFDesktopPathSegment -AsWritten). A segment that only leads
        to the folder through a link is the user's and stays. A folder no
        longer on the Path as written is Removed with nothing to write. When the Path can't be
        written, each folder that needed the write is Failed and stays
        recorded.
    .PARAMETER Tool
        The tools; none means all.
    .PARAMETER State
        Read-DFDesktopEnvState's object; its Path is updated.
    .OUTPUTS
        pscustomobject: Results (DotForge.DesktopEnvResult per folder), Removed (how many segments were deleted) and Errors (why the Failed ones failed).
    #>
    [CmdletBinding()]
    param([string[]]$Tool, [Parameter(Mandatory)][pscustomobject]$State)
    $recorded = $State.Path
    $folders = @($recorded.Keys | Where-Object { -not $Tool -or $recorded[$_].tool -in $Tool } | Sort-Object)
    if (-not $folders) { return [pscustomobject]@{ Results = @(); Removed = 0; Errors = @() } }
    $userPath = Get-DFUserPathValue
    $results = @(foreach ($folder in $folders) {
        $index = Find-DFDesktopPathSegment -Value $userPath -Folder $folder -AsWritten
        $segment = if ($index -ge 0) { ($userPath -split ';')[$index] }
        if ($index -ge 0) { $userPath = Remove-DFDesktopPathSegment -Value $userPath -Index $index }
        New-DFDesktopEnvRemoval -Kind Path -Tool $recorded[$folder].tool -Name 'Path' -Value $folder -Current $segment -Action 'Removed'
    })
    $written = @($results | Where-Object Current)
    $errors = @()
    if ($written) {
        try { Set-DFUserPathValue -Value $userPath }
        catch {
            $errors = @("couldn't write the user Path ($($_.Exception.Message)), so $(@($written.Value) -join ', ') stayed on it.")
            foreach ($item in $written) { $item.Action = 'Failed' }
        }
    }
    foreach ($item in @($results | Where-Object Action -eq 'Removed')) { $recorded.Remove($item.Value) }
    [pscustomobject]@{ Results = $results; Removed = if ($errors) { 0 } else { $written.Count }; Errors = $errors }
}

# ---- Shared/DFDesktopPath.ps1
#Requires -Version 7.2

# Desktop Path entries: the Windows user PATH (HKCU\Environment, value Path) that programs started
# outside pwsh see. Stateless primitives for reading and writing it safely, resolving a segment to
# its real folder, and finding other copies of a command. See
# docs/superpowers/specs/2026-11-03-desktop-path-design.md.

function Get-DFUserPathValue {
    <#
    .SYNOPSIS
        The user Path as stored (%VARIABLES% unexpanded); an empty string when there is none.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()
    $stored = Get-DFDesktopEnvValue -Name Path
    if ($null -eq $stored) { return '' }
    "$stored"
}

function Set-DFUserPathValue {
    <#
    .SYNOPSIS
        Writes the user Path, without a broadcast; keeps the value's registry kind, and a new value is ExpandString.
    .PARAMETER Value
        The whole Path value.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][AllowEmptyString()][string]$Value)
    # A failed write throws (a terminating error): callers must never go on as if it were written.
    $key = $null
    try {
        $key = Open-DFDesktopEnvKey -Create
        $kind = [Microsoft.Win32.RegistryValueKind]::ExpandString
        if ($key.GetValueNames() -contains 'Path') {
            $existing = $key.GetValueKind('Path')
            if ($existing -eq [Microsoft.Win32.RegistryValueKind]::String) { $kind = $existing }
        }
        $key.SetValue('Path', $Value, $kind)
    } catch { throw } finally { if ($key) { $key.Dispose() } }
}

function Get-DFSystemPathValue {
    <#
    .SYNOPSIS
        The machine Path as stored (%VARIABLES% unexpanded); read only, and a seam tests mock.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()
    if (-not (Test-DFIsWindows)) { return '' }
    $key = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey('SYSTEM\CurrentControlSet\Control\Session Manager\Environment', $false)
    if (-not $key) { return '' }
    try { "$($key.GetValue('Path', '', [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames))" }
    finally { $key.Dispose() }
}

function ConvertTo-DFDesktopPathText {
    <#
    .SYNOPSIS
        The canonical folder a Path segment names as written, without touching the file system; $null when it names none.
    .DESCRIPTION
        %VARIABLES% expand as desktop apps get them. An empty segment, a
        relative one (after expansion) or one that can't be parsed gives $null,
        silently. Links aren't followed: Resolve-DFDesktopPathFolder does that.
    .PARAMETER Segment
        One Path segment, as stored.
    .OUTPUTS
        System.String, or $null.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([AllowNull()][AllowEmptyString()][string]$Segment)
    if ([string]::IsNullOrWhiteSpace($Segment)) { return $null }
    try {
        $expanded = (Expand-DFDesktopEnvValue -Value $Segment.Trim()).Trim('"')
        if (-not [IO.Path]::IsPathFullyQualified($expanded)) { return $null }
        ConvertTo-DFPath $expanded
    } catch { $null }
}

function Resolve-DFDesktopPathFolder {
    <#
    .SYNOPSIS
        The canonical folder a Path segment names as desktop apps see it, junctions followed; $null when it names none.
    .DESCRIPTION
        %VARIABLES% expand as desktop apps get them. An empty segment, a
        relative one (after expansion) or one that can't be parsed gives $null,
        silently. A folder that exists and is itself a link resolves to its
        target (a link in a parent folder isn't followed).
    .PARAMETER Segment
        One Path segment, as stored.
    .OUTPUTS
        System.String, or $null.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([AllowNull()][AllowEmptyString()][string]$Segment)
    $folder = ConvertTo-DFDesktopPathText -Segment $Segment
    if (-not $folder) { return $null }
    try {
        if (Test-Path -LiteralPath $folder -PathType Container) {
            $target = [IO.Directory]::ResolveLinkTarget($folder, $true)
            if ($target) { $folder = ConvertTo-DFPath $target.FullName }
        }
        $folder
    } catch { $null }
}

function Find-DFDesktopPathSegment {
    <#
    .SYNOPSIS
        The index of the first Path segment that names a folder, however it is written; -1 when none does.
    .DESCRIPTION
        First the folder as written: the first segment whose text names it
        (%VARIABLES% expanded, compared canonically and case-insensitively),
        with no file-system call, so an unreachable segment never stalls a
        load. That is also the segment DotForge wrote. Only when no segment
        names it as written are links followed on both sides (planning and
        the load-time note), unless -AsWritten stops at the first stage:
        removal uses it, so a segment that merely leads to the folder
        through a link stays the user's.
    .PARAMETER Value
        A Path value, as stored.
    .PARAMETER Folder
        The folder to look for.
    .PARAMETER AsWritten
        Match only the folder as written (any spelling: case, trailing
        separator, %VARIABLES%); never follow a link.
    .OUTPUTS
        System.Int32.
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param([Parameter(Mandatory)][AllowEmptyString()][string]$Value, [Parameter(Mandatory)][string]$Folder, [switch]$AsWritten)
    $segments = $Value -split ';'
    $written = ConvertTo-DFDesktopPathText -Segment $Folder
    if (-not $written) { return -1 }
    for ($index = 0; $index -lt $segments.Count; $index++) {
        $text = ConvertTo-DFDesktopPathText -Segment $segments[$index]
        if ($text -and [string]::Equals($text, $written, [StringComparison]::OrdinalIgnoreCase)) { return $index }
    }
    if ($AsWritten) { return -1 }
    $wanted = Resolve-DFDesktopPathFolder -Segment $Folder
    for ($index = 0; $index -lt $segments.Count; $index++) {
        $resolved = Resolve-DFDesktopPathFolder -Segment $segments[$index]
        if ($resolved -and [string]::Equals($resolved, $wanted, [StringComparison]::OrdinalIgnoreCase)) { return $index }
    }
    -1
}

function Add-DFDesktopPathSegment {
    <#
    .SYNOPSIS
        A Path value with one more segment at the end. Existing segments stay as written.
    .PARAMETER Value
        A Path value, as stored; may be empty.
    .PARAMETER Segment
        The segment to add.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][AllowEmptyString()][string]$Value,
        [Parameter(Mandatory)][string]$Segment
    )
    if ($Value -eq '') { return $Segment }
    if ($Value.EndsWith(';')) { return $Value + $Segment }
    $Value + ';' + $Segment
}

function Remove-DFDesktopPathSegment {
    <#
    .SYNOPSIS
        A Path value without one segment; the others stay as written.
    .PARAMETER Value
        A Path value, as stored.
    .PARAMETER Index
        Which segment of the split value to remove.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][AllowEmptyString()][string]$Value, [Parameter(Mandatory)][int]$Index)
    $segments = [System.Collections.Generic.List[string]]::new([string[]]($Value -split ';'))
    if ($Index -ge 0 -and $Index -lt $segments.Count) { $segments.RemoveAt($Index) }
    $segments -join ';'
}

function Get-DFDesktopPathExt {
    <#
    .SYNOPSIS
        The executable extensions desktop apps try: the user PATHEXT, else the machine's, else .COM;.EXE;.BAT;.CMD.
    .OUTPUTS
        System.String per extension.
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param()
    $stored = Get-DFDesktopEnvValue -Name PATHEXT
    if (-not $stored) { $stored = [Environment]::GetEnvironmentVariable('PATHEXT', 'Machine') }
    if (-not $stored) { $stored = '.COM;.EXE;.BAT;.CMD' }
    @($stored -split ';' | Where-Object { $_ })
}

function Find-DFDesktopPathOtherCopy {
    <#
    .SYNOPSIS
        Other copies of commands on the desktop PATH: the first folder, system Path then user Path, that holds each one outside a given folder.
    .DESCRIPTION
        Segments that are empty, relative, missing or resolve to -Folder are
        skipped silently. A command matches <command><ext> for each extension
        Get-DFDesktopPathExt returns.
    .PARAMETER Command
        Command names without extension.
    .PARAMETER Folder
        DotForge's own folder, never counted.
    .PARAMETER StopAtFolder
        Stop at the first segment naming -Folder: only copies that come before it count.
    .OUTPUTS
        pscustomobject per command with a copy: Command, Path (the resolved folder), Scope (System or User), Index (the user segment, -1 for System).
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string[]]$Command,
        [Parameter(Mandatory)][string]$Folder,
        [switch]$StopAtFolder
    )
    $ours = Resolve-DFDesktopPathFolder -Segment $Folder
    $extensions = Get-DFDesktopPathExt
    $pending = [System.Collections.Generic.List[string]]::new([string[]]$Command)
    $scopes = @(
        @{ Scope = 'System'; Segments = @((Get-DFSystemPathValue) -split ';') }
        @{ Scope = 'User'; Segments = @((Get-DFUserPathValue) -split ';') }
    )
    foreach ($scope in $scopes) {
        for ($index = 0; $index -lt $scope.Segments.Count -and $pending.Count; $index++) {
            $resolved = Resolve-DFDesktopPathFolder -Segment $scope.Segments[$index]
            if (-not $resolved) { continue }
            if ($ours -and [string]::Equals($resolved, $ours, [StringComparison]::OrdinalIgnoreCase)) {
                if ($StopAtFolder) { return }
                continue
            }
            if (-not (Test-Path -LiteralPath $resolved -PathType Container)) { continue }
            foreach ($name in @($pending)) {
                $found = $extensions | Where-Object { Test-Path -LiteralPath (Join-Path $resolved "$name$_") -PathType Leaf } | Select-Object -First 1
                if (-not $found) { continue }
                [void]$pending.Remove($name)
                [pscustomobject]@{
                    Command = $name; Path = $resolved; Scope = $scope.Scope
                    Index   = if ($scope.Scope -eq 'User') { $index } else { -1 }
                }
            }
        }
    }
}

function Get-DFDesktopPathExpected {
    <#
    .SYNOPSIS
        The desktop Path entries a record declares, with their folders expanded and the variable each lives under.
    .DESCRIPTION
        An entry lives under the xdg.vars variable whose template its path
        template starts with (whole path components, case-insensitive, the
        longest template wins).
    .PARAMETER Tool
        A normalized tool record.
    .OUTPUTS
        pscustomobject per entry: Path (canonical), Commands, Under (variable name or $null), UnderValue (DotForge's canonical value for it or $null).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool)
    $variables = @(if ($Tool.xdg?.vars) { $Tool.xdg.vars.PSObject.Properties | Where-Object { $_.Value } })
    foreach ($entry in @($Tool.desktopPath)) {
        $template = $entry.path.Replace([string][char]92, '/').TrimEnd('/')
        $under = $variables | Where-Object {
            $prefix = "$($_.Value)".Replace([string][char]92, '/').TrimEnd('/')
            $template.Equals($prefix, [StringComparison]::OrdinalIgnoreCase) -or $template.StartsWith("$prefix/", [StringComparison]::OrdinalIgnoreCase)
        } | Sort-Object { "$($_.Value)".Length } -Descending | Select-Object -First 1
        # A folder that isn't a full path stays as written (no warning): planning skips it.
        $folder = Expand-DFXdgPath $entry.path
        [pscustomobject]@{
            Path       = if ([IO.Path]::IsPathFullyQualified($folder)) { ConvertTo-DFPath $folder } else { $folder }
            Commands   = [string[]]@($entry.commands)
            Under      = if ($under) { $under.Name }
            UnderValue = if ($under) { ConvertTo-DFPath (Expand-DFXdgPath "$($under.Value)") }
        }
    }
}

function Test-DFDesktopPathGuard {
    <#
    .SYNOPSIS
        Whether a desktop Path entry's variable has another value in effect, so the entry would name a folder the tool never uses.
    .DESCRIPTION
        Checks this shell first, then the desktop value (the one in
        -DesktopValue when it holds the variable, else the user environment).
        An unset or empty value never trips it.
    .PARAMETER Entry
        One Get-DFDesktopPathExpected result.
    .PARAMETER DesktopValue
        Desktop values planned in this run, by variable name.
    .PARAMETER Restored
        Variables this run puts back after an update changed them: this shell may still have the update's value.
    .OUTPUTS
        $null, or pscustomobject: Name, Current, Where ('in this shell' or 'for desktop apps'), Suggested (the entry's folder under that value).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Entry, [hashtable]$DesktopValue, [AllowEmptyCollection()][string[]]$Restored = @())
    if (-not $Entry.Under) { return }
    $name = $Entry.Under
    $rest = $Entry.Path.Substring($Entry.UnderValue.Length)
    $inShell = [Environment]::GetEnvironmentVariable($name, 'Process')
    $inShellDiffers = $inShell -and $name -notin $Restored -and -not ([IO.Path]::IsPathFullyQualified($inShell) -and (ConvertTo-DFPath $inShell) -eq $Entry.UnderValue)
    if ($inShellDiffers) {
        return [pscustomobject]@{ Name = $name; Current = $inShell; Where = 'in this shell'; Suggested = $inShell.TrimEnd('\', '/') + $rest }
    }
    $onDesktop = if ($DesktopValue -and $DesktopValue.ContainsKey($name)) { $DesktopValue[$name] } else { Get-DFDesktopEnvValue -Name $name }
    if ($onDesktop -and -not (Test-DFDesktopEnvMatch -Current $onDesktop -Value $Entry.UnderValue)) {
        [pscustomobject]@{ Name = $name; Current = $onDesktop; Where = 'for desktop apps'; Suggested = $onDesktop.TrimEnd('\', '/') + $rest }
    }
}

function Get-DFDesktopPathNote {
    <#
    .SYNOPSIS
        Status notes for a tool's desktop Path entries: skipped by the guard, or missing from the user Path.
    .PARAMETER Tool
        A normalized tool record.
    .PARAMETER Written
        Read-DFDesktopEnvState's object: what DotForge added before needs -Redo.
    .OUTPUTS
        System.String per note; nothing off Windows or for a record without desktopPath (no registry read then).
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [AllowNull()][pscustomobject]$Written)
    # The other-copy (shadow) check is left to Install-DFTool: it probes every folder of the system and user
    # Path, ~170 ms per load (docs/superpowers/specs/2026-11-03-desktop-path-design.md, Status note).
    if (-not @($Tool.desktopPath).Count -or -not (Test-DFIsWindows)) { return }
    $userPath = Get-DFUserPathValue
    foreach ($entry in @(Get-DFDesktopPathExpected -Tool $Tool)) {
        $guard = Test-DFDesktopPathGuard -Entry $entry
        if ($guard) {
            "$($Tool.name)'s Path entry is skipped: $($guard.Name) is $($guard.Current) $($guard.Where), so its folder isn't under $($entry.UnderValue)"
        } elseif ((Find-DFDesktopPathSegment -Value $userPath -Folder $entry.Path) -lt 0) {
            $command = if (${Written}?.Path?.ContainsKey($entry.Path)) { "Install-DFTool $($Tool.name) -Redo" } else { Get-DFNextCommand -For NotSetUp -Name $Tool.name }
            "$($Tool.name)'s folder isn't on the desktop Path; $command adds it"
        }
    }
}

# ---- Shared/DFFontName.ps1
#Requires -Version 7.2

# Names in the Windows Fonts registry keys: "<Face> <Style> (TrueType)", or, for a
# font registered by its file, "<FaceNoSpaces>-<Style> (TrueType)". Shared because the
# core detects Nerd Fonts and Install-DFNerdFont (DotForge.Helpers) registers them.

function Test-DFNerdFontName {
    <#
    .SYNOPSIS
        True when a Fonts registry value name is a Nerd Font's.
    .DESCRIPTION
        Matches, ignoring case and spaces, "NerdFont" anywhere, or NF, NFM or NFP as
        a word of its own (the short family names Nerd Fonts uses, e.g.
        "CaskaydiaCove NF Bold"), before the "(TrueType)"/"(OpenType)" suffix.
    .PARAMETER Name
        The registry value name.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][AllowEmptyString()][string]$Name)
    $bare = $Name -replace '\s*\((TrueType|OpenType)\)\s*$', ''
    if (($bare -replace '\s', '') -match 'NerdFont') { return $true }
    $bare -match '(^|[\s-])NF[MP]?(\s|-|$)'
}

function ConvertTo-DFFontFaceName {
    <#
    .SYNOPSIS
        The family name a terminal lists for a Fonts registry value name or font file name.
    .DESCRIPTION
        Drops the "(TrueType)" suffix, a file extension and the style ("Regular",
        "BoldItalic", ...), and spaces a compact Nerd Font name: "HackNerdFontMono-Bold"
        becomes "Hack Nerd Font Mono".
    .PARAMETER Name
        A registry value name or a font file name.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Name)
    $face = $Name -replace '\s*\((TrueType|OpenType)\)\s*$', '' -replace '\.(ttf|otf)$', ''
    # A file-style name: the style follows the last '-'.
    if ($face -notmatch '\s' -and $face -match '^(.+)-[^-]+$') { $face = $Matches[1] }
    $face = $face -creplace '(?<=\S)NerdFont(?=Mono|Propo|$)', ' Nerd Font' -creplace 'Nerd Font(Mono|Propo)$', 'Nerd Font $1'
    $styles = 'Regular|Bold|Italic|BoldItalic|Light|LightItalic|Medium|MediumItalic|SemiBold|SemiBoldItalic|ExtraLight|ExtraLightItalic|ExtraBold|ExtraBoldItalic|Thin|ThinItalic|Black|BlackItalic|SemiLight|SemiLightItalic|Retina|Book|Oblique'
    ($face -replace "(\s+($styles))+$", '').Trim()
}

# ---- Shared/DFInstallSource.ps1
#Requires -Version 7.2

function Get-DFSourceManager {
    <#
    .SYNOPSIS
        Returns the managers that install from one source, best first.
    .DESCRIPTION
        A manager is any tool record whose installs.from names the source.
        A system manager (scoop) is its own only manager; a registry (npm)
        can have several (npm, pnpm, bun). Order: a manager the user named in
        Defaults (for any role), then the highest priority among its roles,
        then name.
    .PARAMETER Source
        The source name, e.g. 'scoop' or 'npm'.
    .PARAMETER ToolDb
        Name -> tool record; must include the manager records.
    .OUTPUTS
        PSCustomObject[]. Manager records.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject[]])]
    param([Parameter(Mandatory)][string]$Source, [Parameter(Mandatory)][hashtable]$ToolDb)
    $chosen = @((Get-DFConfig Defaults -Default @{}).Values)
    $topPriority = { param($m) (@($m.roles.PSObject.Properties.Value | ForEach-Object { $_.priority }) + 0 | Measure-Object -Maximum).Maximum }
    @($ToolDb.Values | Where-Object { $_.installs -and @($_.installs | Where-Object { $_.from -eq $Source }).Count } |
        Sort-Object @{ Expression = { $_.name -in $chosen }; Descending = $true },
                    @{ Expression = { & $topPriority $_ }; Descending = $true },
                    name)
}

function Get-DFBuiltInSourceOrder {
    <#
    .SYNOPSIS
        DotForge's fallback source order: system managers by package-manager priority, then every other source by name.
    .PARAMETER ToolDb
        Name -> tool record; must include the manager records.
    .OUTPUTS
        System.String[].
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param([Parameter(Mandatory)][hashtable]$ToolDb)
    $managers = @($ToolDb.Values | Where-Object installs)
    $system = @(Get-DFRoleMember -Role 'package-manager' -Tools $managers |
        Sort-Object @{ Expression = { $_.roles.'package-manager'.priority }; Descending = $true }, name |
        ForEach-Object { $_.installs[0].from })
    $other = @($managers | ForEach-Object { $_.installs | ForEach-Object { $_.from } } | Where-Object { $_ -notin $system } | Sort-Object -Unique)
    [string[]]@($system + $other | Select-Object -Unique)
}

function Test-DFSourceAllowed {
    <#
    .SYNOPSIS
        Whether the user's IncludeSources and ExcludeSources allow a source (before any per-tool InstallVia).
    .PARAMETER Source
        The source name.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][string]$Source)
    $included = @(Get-DFConfig IncludeSources | Where-Object { $_ })
    ($Source -notin @(Get-DFConfig ExcludeSources)) -and (-not $included -or $Source -in $included)
}

function Get-DFToolInstallPreference {
    <#
    .SYNOPSIS
        Reads a tool record's install.prefer and install.avoid, StrictMode-safe even for a hand-built record without them.
    .PARAMETER Tool
        The tool record.
    .OUTPUTS
        PSCustomObject: Prefer (string[]), Avoid (hashtable source -> reason).
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)][pscustomobject]$Tool)
    $install = $Tool.PSObject.Properties['install']?.Value
    $prefer = if ($install) { $install.PSObject.Properties['prefer']?.Value }
    $avoidObject = if ($install) { $install.PSObject.Properties['avoid']?.Value }
    $avoid = @{}
    if ($avoidObject) { foreach ($entry in $avoidObject.PSObject.Properties) { $avoid[$entry.Name] = $entry.Value } }
    [pscustomobject]@{ Prefer = [string[]]@($prefer | Where-Object { $_ }); Avoid = $avoid }
}

function Get-DFInstallSourceOrder {
    <#
    .SYNOPSIS
        Orders one tool's candidate sources: -Via, InstallVia, the tool's install.prefer, InstallOrder, then DotForge's order.
    .DESCRIPTION
        Only sources the tool has a package for are returned. When
        IncludeSources is set, only the sources it lists are used, registries
        included; ExcludeSources removes the sources it lists. -Via or
        InstallVia naming a source for this tool beats both. An InstallVia
        source the tool has no package for warns and is ignored, so it never
        loosens either list. An IncludeSources entry DotForge doesn't know
        warns. Sources the record avoids (install.avoid) go last, unless -Via
        or InstallVia names them. A package marked onlyNamed is left out
        unless one of them does.
    .PARAMETER Tool
        The tool record.
    .PARAMETER ToolDb
        Name -> tool record; must include the manager records.
    .PARAMETER Via
        Tool -> source for this call (Install-DFTool -Via); beats the InstallVia setting.
    .OUTPUTS
        System.String[].
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [Parameter(Mandatory)][hashtable]$ToolDb, [hashtable]$Via = @{})
    $have = @(if ($Tool.packages) { $Tool.packages.PSObject.Properties | Where-Object { Get-DFPackageRef $_.Value } | ForEach-Object { $_.Name } })
    # (A local named $via would be the $Via parameter: names are case-insensitive.)
    $pinned = $Via[$Tool.name] ?? (Get-DFConfig InstallVia -Default @{})[$Tool.name]
    if ($pinned -and $pinned -notin $have) {
        Write-DFInstallWarning "DotForge: InstallVia for $($Tool.name) names '$pinned', which has no package for it; ignoring that."
        $pinned = $null
    }
    $known = Get-DFBuiltInSourceOrder -ToolDb $ToolDb
    foreach ($unknown in @(Get-DFConfig IncludeSources) | Where-Object { $_ -and $_ -notin $known }) {
        Write-DFInstallWarning "DotForge: IncludeSources lists '$unknown', which no package manager installs from; ignoring that entry."
    }
    $preference = Get-DFToolInstallPreference -Tool $Tool
    $ordered = @(@($pinned) + $preference.Prefer + @(Get-DFConfig InstallOrder) + $known + $have |
        Where-Object { $_ -and $_ -in $have } | Select-Object -Unique)
    $ordered = @($ordered | Where-Object { $_ -eq $pinned -or ((Test-DFSourceAllowed -Source $_) -and -not (Get-DFPackageRef $Tool.packages.$_).OnlyNamed) })
    # Sources the record avoids go last, unless the user named one for this tool.
    $avoided = @($preference.Avoid.Keys)
    [string[]]@(@($ordered | Where-Object { $_ -eq $pinned -or $_ -notin $avoided }) + @($ordered | Where-Object { $_ -ne $pinned -and $_ -in $avoided }))
}

function Resolve-DFInstallSource {
    <#
    .SYNOPSIS
        Picks the source and manager that will install one tool, or says why none can.
    .DESCRIPTION
        Walks Get-DFInstallSourceOrder. For each source, the manager is the
        user's -Choice for that source if given, else the first of
        Get-DFSourceManager that is available or -Planned (an earlier stage
        installs it). A package that can't be beside a file on this PC (unless)
        is passed over; when the user named its source, nothing is installed
        instead. The first source with a manager wins. Otherwise Gap
        explains why, and Options lists the managers that could serve the
        first source, for the interactive question.
    .PARAMETER Tool
        The tool record.
    .PARAMETER ToolDb
        Name -> tool record; must include the manager records.
    .PARAMETER IsAvailable
        { param($record) } -> whether that manager is installed now.
    .PARAMETER Planned
        Manager names an earlier stage installs.
    .PARAMETER Choice
        Source -> manager name the user picked for it.
    .PARAMETER Via
        Tool -> source for this call; passed to Get-DFInstallSourceOrder.
    .PARAMETER CanElevate
        Whether a manager that needs admin rights (installs.elevate) can run:
        the shell is elevated, or an elevator is installed or planned. When
        not, such a manager is passed over like an unavailable one.
    .OUTPUTS
        PSCustomObject: Tool, Source, Manager, Block (the manager's installs
        block for Source), Ref, Gap, Options, Sources (the candidate order it
        walked), and AvoidReason (why the record avoids Source, when it does).
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][pscustomobject]$Tool,
        [Parameter(Mandatory)][hashtable]$ToolDb,
        [Parameter(Mandatory)][scriptblock]$IsAvailable,
        [AllowEmptyCollection()][string[]]$Planned = @(),
        [hashtable]$Choice = @{},
        [hashtable]$Via = @{},
        [bool]$CanElevate = $true
    )
    $sources = @(Get-DFInstallSourceOrder -Tool $Tool -ToolDb $ToolDb -Via $Via)
    $result = [pscustomobject]@{ Tool = $Tool.name; Source = $null; Manager = $null; Block = $null; Ref = $null; Gap = $null; Options = @(); Sources = [string[]]$sources; AvoidReason = $null }
    if (-not $sources) {
        $have = @(if ($Tool.packages) { $Tool.packages.PSObject.Properties.Name })
        if (-not $have) { $result.Gap = 'no package in any source'; return $result }
        $onlyNamed = @($have | Where-Object { (Get-DFPackageRef $Tool.packages.$_).OnlyNamed })
        $have = @($have | Where-Object { $_ -notin $onlyNamed })
        $named = if ($onlyNamed) { "only when you ask for it: Install-DFTool $($Tool.name) -Via $($onlyNamed[0])" }
        if (-not $have) { $result.Gap = "from $($onlyNamed[0]) $named"; return $result }
        $one = $have.Count -eq 1
        $them = if ($one) { 'it' } else { 'them' }
        $included = @(Get-DFConfig IncludeSources | Where-Object { $_ })
        $byInclude = $included -and @($have | Where-Object { $_ -notin $included }).Count
        $byExclude = @($have | Where-Object { $_ -in @(Get-DFConfig ExcludeSources) }).Count
        $why = if ($byInclude -and $byExclude) { "IncludeSources and ExcludeSources rule $them out" }
               elseif ($byInclude) { "IncludeSources doesn't list $them" }
               else { "ExcludeSources removes $them" }
        $result.Gap = "no source left (only $($have -join ', ') $(if ($one) { 'has' } else { 'have' }) it, and $why$(if ($named) { "; from $($onlyNamed[0]) $named" }))"
        return $result
    }
    $blocked = ''
    $pinned = $Via[$Tool.name] ?? (Get-DFConfig InstallVia -Default @{})[$Tool.name]
    foreach ($s in $sources) {
        $unless = @((Get-DFPackageRef $Tool.packages.$s).Unless | Where-Object { Test-Path -LiteralPath ([Environment]::ExpandEnvironmentVariables($_.path)) })[0]
        if ($unless) {
            if ($s -eq $pinned) { $result.Gap = $unless.reason; return $result }
            $blocked = $blocked ? $blocked : $unless.reason
            continue
        }
        $managers = @(Get-DFSourceManager -Source $s -ToolDb $ToolDb | Where-Object { $CanElevate -or -not (Get-DFInstallBlock -Manager $_ -Source $s).elevate })
        $pick = if ($Choice[$s]) { $managers | Where-Object name -eq $Choice[$s] | Select-Object -First 1 }
                else { $managers | Where-Object { $_.name -in $Planned -or (& $IsAvailable $_) } | Select-Object -First 1 }
        if ($pick) {
            if ($pinned -and $pinned -ne $s -and $pinned -in $sources) {
                Write-DFInstallWarning "DotForge: InstallVia for $($Tool.name) names '$pinned', whose manager is not installed or requested; installing from $s instead."
            }
            $result.Source = $s
            $result.Manager = $pick
            $result.Block = Get-DFInstallBlock -Manager $pick -Source $s
            $result.Ref = Get-DFPackageRef $Tool.packages.$s
            $result.AvoidReason = (Get-DFToolInstallPreference -Tool $Tool).Avoid[$s]
            return $result
        }
    }
    if ($blocked) { $result.Gap = $blocked; return $result }
    $first = $sources[0]
    $result.Options = [string[]]@(Get-DFSourceManager -Source $first -ToolDb $ToolDb | ForEach-Object { $_.name })
    $result.Gap = "needs a manager for $first ($(if ($result.Options) { $result.Options -join ', ' } else { 'none known' })), and none is installed or requested"
    $result
}

function Write-DFInstallWarning {
    <#
    .SYNOPSIS
        Writes a planning warning once per Install-DFTool call (its question loop re-plans after every answer).
    .PARAMETER Message
        The warning.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Message)
    if ($script:DFInstallWarned -and -not $script:DFInstallWarned.Add($Message)) { return }
    Write-Warning $Message
}

function Get-DFInstallBlock {
    <#
    .SYNOPSIS
        Returns a manager's installs block for one source (uv has one for PyPI tools and one for Python).
    .PARAMETER Manager
        The manager's tool record.
    .PARAMETER Source
        The source. Omitted: the first block.
    .OUTPUTS
        PSCustomObject, or nothing when the manager doesn't install from Source.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)][pscustomobject]$Manager, [string]$Source)
    $blocks = @($Manager.installs | Where-Object { $_ })
    if (-not $Source) { return $blocks | Select-Object -First 1 }
    $blocks | Where-Object { $_.from -eq $Source } | Select-Object -First 1
}

# ---- Shared/DFInteractiveHost.ps1
#Requires -Version 7.2

# Shared: Install-DFTool, the banner and Install-DFNerdFont (DotForge.Helpers) all ask it.

function Test-DFInteractiveHost {
    <#
    .SYNOPSIS
        Whether there is a person to ask: an interactive console host whose input isn't redirected, not started with -NonInteractive.
    .DESCRIPTION
        A scheduled task or CI step started as `pwsh -NonInteractive -File x.ps1`
        has a real console, but Read-Host throws there, so the command line is
        checked too (-NonInteractive, or any prefix of it such as -noni).
    .PARAMETER CommandLine
        The process's arguments. Default: [Environment]::GetCommandLineArgs().
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([string[]]$CommandLine = [Environment]::GetCommandLineArgs())
    $nonInteractive = @($CommandLine | Where-Object { $_ -match '^[-/]noni' -and 'nonInteractive'.StartsWith($_.Substring(1), [StringComparison]::OrdinalIgnoreCase) })
    if ($nonInteractive) { return $false }
    [Environment]::UserInteractive -and $Host.Name -eq 'ConsoleHost' -and -not [Console]::IsInputRedirected
}

# ---- Shared/DFMachineRecord.Import.ps1
#Requires -Version 7.2

# Moves the three state files DotForge wrote before tools.json into it, once:
# ownership.json, setup-state.json and desktop-env.json. Nothing else reads them.

function Get-DFOldStateFile {
    <#
    .SYNOPSIS
        The older state files that exist.
    .OUTPUTS
        System.String per file.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()
    $folder = Split-Path (Get-DFMachineRecordPath) -Parent
    foreach ($name in 'ownership.json', 'setup-state.json', 'desktop-env.json') {
        $path = Join-Path $folder $name
        if ([IO.File]::Exists($path)) { $path }
    }
}

function Read-DFOldStateFile {
    <#
    .SYNOPSIS
        Parses one older state file; throws when it isn't a JSON object of objects.
    .PARAMETER Path
        The file.
    .OUTPUTS
        System.Collections.Hashtable: key -> pscustomobject; for desktop-env.json, an object with Vars and Path.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)
    $data = Get-Content -LiteralPath $Path -Raw -ErrorAction Stop | ConvertFrom-Json -AsHashtable -ErrorAction Stop
    if ($data -isnot [System.Collections.IDictionary]) { throw 'it holds no JSON object' }
    if ((Split-Path $Path -Leaf) -ne 'desktop-env.json') { return ConvertTo-DFOldStateTable $data }
    # The first desktop-env.json was flat: every key a variable. One that names vars or path is
    # sectioned, and anything else in it means it's damaged, never a variable of that name.
    if (-not @($data.Keys | Where-Object { $_ -in 'vars', 'path' })) { return [pscustomobject]@{ Vars = ConvertTo-DFOldStateTable $data; Path = @{} } }
    $sections = @{}
    foreach ($name in $data.Keys) {
        if ($name -notin 'vars', 'path' -or $sections.ContainsKey($name)) { throw "it isn't a valid file of vars and path sections" }
        $sections[$name] = ConvertTo-DFOldStateTable $data[$name]
    }
    [pscustomobject]@{ Vars = $sections['vars'] ?? @{}; Path = $sections['path'] ?? @{} }
}

function ConvertTo-DFOldStateTable {
    <#
    .SYNOPSIS
        Turns a parsed object of objects into a case-insensitive table; throws when a value isn't an object.
    .PARAMETER Section
        The parsed object.
    .OUTPUTS
        System.Collections.Hashtable: key -> pscustomobject.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param([AllowNull()]$Section)
    if ($Section -isnot [System.Collections.IDictionary]) { throw 'one of its sections is no JSON object' }
    $table = @{}
    foreach ($key in @($Section.Keys)) {
        if ($Section[$key] -isnot [System.Collections.IDictionary]) { throw "its entry for $key is no JSON object" }
        $table[$key] = [pscustomobject]$Section[$key]
    }
    $table
}

function Import-DFOldStateFile {
    <#
    .SYNOPSIS
        Builds tools.json from the older state files and renames them to *.migrated. All or nothing. Call it inside Invoke-DFMachineRecordLock.
    .DESCRIPTION
        When one can't be read, nothing is written or renamed, and the result
        names it; the next read tries again. A file is renamed only once
        tools.json is on disk. With -WhatIf in effect nothing changes.
    .OUTPUTS
        New-DFMachineRecordState's object.
    #>
    [CmdletBinding()]
    param()
    $files = @(Get-DFOldStateFile)
    $tools = @{}
    foreach ($file in $files) {
        try { $old = Read-DFOldStateFile -Path $file }
        catch { return New-DFMachineRecordState -File $file -Reason $_.Exception.Message }
        switch (Split-Path $file -Leaf) {
            'ownership.json' { foreach ($name in $old.Keys) { Set-DFEntryOwnership -Entry (Get-DFMachineRecordEntry -Tools $tools -Name $name) -Ownership $old[$name] } }
            'setup-state.json' { foreach ($name in $old.Keys) { Set-DFEntrySetup -Entry (Get-DFMachineRecordEntry -Tools $tools -Name $name) -Setup $old[$name] } }
            'desktop-env.json' { Set-DFRecordDesktop -Tools $tools -State $old }
        }
    }
    if ($files -and -not $WhatIfPreference) {
        Write-DFMachineRecord -Tools $tools
        foreach ($file in $files) {
            try { [IO.File]::Move($file, "$file.migrated", $true) }
            catch { Write-Verbose "DotForge: $file was imported but couldn't be renamed ($($_.Exception.Message)); it is no longer read." }
        }
    }
    New-DFMachineRecordState -Tools $tools
}

# ---- Shared/DFMachineRecord.ps1
#Requires -Version 7.2

# The machine record: what DotForge decided and did for each tool on this machine, in one file,
# $XDG_STATE_HOME\dotforge\tools.json. (A "tool record" is a Tools/*.json file; this is not one.)
# Stateless apart from a cache of the parsed file, keyed by its path and time.
# See docs/superpowers/specs/2026-12-24-tool-setup-design.md.

$script:DFMachineRecordCache = $null
$script:DFMachineRecordStamp = ''
$script:DFMachineRecordSeen = $null   # Inside Invoke-DFWithRecordAsIs: @{ State = what the record would be, once it's needed }.

function Get-DFMachineRecordPath {
    <#
    .SYNOPSIS
        The machine record's path: $XDG_STATE_HOME\dotforge\tools.json.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()
    Join-Path (Get-DFXdgPath State) 'dotforge' 'tools.json'
}

function Get-DFMachineId {
    <#
    .SYNOPSIS
        A short hash naming this installation of the operating system, or $null when it has no ID.
    .DESCRIPTION
        From Windows' MachineGuid (new after a reinstall, unlike the computer
        name) or /etc/machine-id. Hashed, so the ID itself is never stored.
    .OUTPUTS
        System.String, or $null.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()
    $id = if ($IsWindows) {
        [Microsoft.Win32.Registry]::GetValue('HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Cryptography', 'MachineGuid', $null)
    } elseif (Test-Path -LiteralPath '/etc/machine-id') { Get-Content -LiteralPath '/etc/machine-id' -TotalCount 1 }
    if (-not $id) { return $null }
    $hash = [Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes("DotForge:$id"))
    [Convert]::ToHexString($hash).Substring(0, 16).ToLowerInvariant()
}

function New-DFMachineRecordState {
    <#
    .SYNOPSIS
        The result of reading the machine record: its tools, or why it can't be used.
    .PARAMETER Tools
        Tool name -> entry; $null when the record can't be used.
    .PARAMETER File
        The file at fault, when it can't be used.
    .PARAMETER Reason
        Why it can't be used.
    .PARAMETER Foreign
        The record was written on another machine.
    .PARAMETER SetupVersion
        The setup steps this PC went through last (Get-DFSetupVersion).
    .OUTPUTS
        pscustomobject: Tools, File, Reason, Foreign, SetupVersion.
    #>
    [CmdletBinding()]
    param([AllowNull()][hashtable]$Tools, [string]$File, [string]$Reason, [switch]$Foreign, [string]$SetupVersion)
    [pscustomobject]@{ Tools = $Tools; File = $File; Reason = $Reason; Foreign = [bool]$Foreign; SetupVersion = $SetupVersion }
}

function Read-DFMachineRecordFile {
    <#
    .SYNOPSIS
        Parses tools.json as it is: no migration, no lock, no change on disk.
    .OUTPUTS
        New-DFMachineRecordState's object. A missing file has no tools.
    #>
    [CmdletBinding()]
    param()
    $path = Get-DFMachineRecordPath
    if (-not [IO.File]::Exists($path)) { return New-DFMachineRecordState -Tools @{} }
    try {
        $data = [IO.File]::ReadAllText($path) | ConvertFrom-Json -AsHashtable -ErrorAction Stop
        if ($data -isnot [System.Collections.IDictionary] -or $data['tools'] -isnot [System.Collections.IDictionary]) { throw 'it holds no tools object' }
        if ($data['schema'] -ne 1) { throw "its schema is $($data['schema']); this DotForge reads 1" }
        $tools = @{}
        foreach ($name in @($data['tools'].Keys)) {
            if ($data['tools'][$name] -isnot [System.Collections.IDictionary]) { throw "its entry for $name isn't an object" }
            $tools[$name] = $data['tools'][$name]
        }
    } catch {
        return New-DFMachineRecordState -File $path -Reason $_.Exception.Message
    }
    $machine = Get-DFMachineId
    New-DFMachineRecordState -Tools $tools -Foreign:($machine -and $data['machine'] -and $data['machine'] -ne $machine) -SetupVersion "$($data['setupVersion'])"
}

function Invoke-DFMachineRecordLock {
    <#
    .SYNOPSIS
        Runs a scriptblock while no other shell reads, changes and writes the machine record.
    .DESCRIPTION
        Holds tools.lock open unshared. A file and not a named mutex: an
        elevated shell's mutex can refuse a normal one. The empty file stays.
        Not re-entrant: the scriptblock must not take the lock again.
    .PARAMETER Action
        What to run.
    .PARAMETER TimeoutMilliseconds
        How long to wait for another shell before throwing.
    .OUTPUTS
        What Action returns.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][scriptblock]$Action, [int]$TimeoutMilliseconds = 5000)
    $lockPath = [IO.Path]::ChangeExtension((Get-DFMachineRecordPath), '.lock')
    $null = [IO.Directory]::CreateDirectory((Split-Path $lockPath -Parent))
    $waited = [Diagnostics.Stopwatch]::StartNew()
    $lock = $null
    while (-not $lock) {
        try { $lock = [IO.FileStream]::new($lockPath, [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None) }
        catch [IO.IOException] {
            if ($waited.ElapsedMilliseconds -ge $TimeoutMilliseconds) { throw "another shell is still changing $(Get-DFMachineRecordPath)" }
            Start-Sleep -Milliseconds 20
        }
    }
    try { & $Action } finally { $lock.Dispose() }
}

function Initialize-DFMachineRecord {
    <#
    .SYNOPSIS
        Reads the machine record, first importing the three older files or setting aside another machine's record. Call it inside Invoke-DFMachineRecordLock.
    .DESCRIPTION
        With -WhatIf in effect nothing on disk changes: the result is what the
        record would be.
    .OUTPUTS
        New-DFMachineRecordState's object.
    #>
    [CmdletBinding()]
    param()
    $path = Get-DFMachineRecordPath
    if (-not [IO.File]::Exists($path)) { return Import-DFOldStateFile }
    $state = Read-DFMachineRecordFile
    if (-not $state.Foreign) { return $state }
    if (-not $WhatIfPreference) {
        $aside = [IO.Path]::ChangeExtension($path, ".$([DateTime]::Now.ToString('yyyyMMdd-HHmmss')).json")
        [IO.File]::Move($path, $aside)
        Write-Warning "DotForge: $path was written on another machine, so it was set aside as $aside. Tools are set up again here."
    }
    New-DFMachineRecordState -Tools @{}
}

function Invoke-DFWithRecordAsIs {
    <#
    .SYNOPSIS
        Runs code that only looks at the machine record: older state files aren't imported, and another machine's record isn't set aside. It sees what the record would be then.
    .PARAMETER Do
        The code. It sees the variables of the function that calls this one.
    .OUTPUTS
        What the code returns.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][scriptblock]$Do)
    $outer = $script:DFMachineRecordSeen
    $script:DFMachineRecordSeen = @{ State = $null }
    try { & $Do } finally { $script:DFMachineRecordSeen = $outer }
}

function Get-DFMachineRecordState {
    <#
    .SYNOPSIS
        The machine record's tools, or why it can't be used. Never throws; parses the file once while it doesn't change.
    .DESCRIPTION
        The entries are shared with later calls: read them, never change them.
        Update-DFMachineRecord changes them.
    .OUTPUTS
        New-DFMachineRecordState's object.
    #>
    [CmdletBinding()]
    param()
    $path = Get-DFMachineRecordPath
    # .NET calls, not cmdlets, here and in Read-DFMachineRecordFile: every load runs them.
    $exists = [IO.File]::Exists($path)
    $stamp = "$path|$([IO.File]::GetLastWriteTimeUtc($path).Ticks)"
    if ($exists -and $script:DFMachineRecordStamp -eq $stamp) { return $script:DFMachineRecordCache }
    try {
        $state = if ($exists) { Read-DFMachineRecordFile }
                 elseif (@(Get-DFOldStateFile)) { $null }
                 else { New-DFMachineRecordState -Tools @{} }
        if (-not $state -or $state.Foreign) {
            if (-not $script:DFMachineRecordSeen) { return Invoke-DFMachineRecordLock { Initialize-DFMachineRecord } }
            # The lock is a file too.
            if (-not $script:DFMachineRecordSeen.State) { $WhatIfPreference = $true; $script:DFMachineRecordSeen.State = Initialize-DFMachineRecord }
            return $script:DFMachineRecordSeen.State
        }
    } catch {
        return New-DFMachineRecordState -File $path -Reason $_.Exception.Message
    }
    if ($exists -and $null -ne $state.Tools) {
        $script:DFMachineRecordCache = $state
        $script:DFMachineRecordStamp = $stamp
    }
    $state
}

function Get-DFMachineRecordError {
    <#
    .SYNOPSIS
        Why the machine record can't be used: "<file> can't be read (<reason>)". One wording for every warning and error.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()
    $state = Get-DFMachineRecordState
    "$($state.File) can't be read ($($state.Reason))"
}

function Write-DFMachineRecord {
    <#
    .SYNOPSIS
        Writes tools.json atomically, leaving out entries that say nothing. Call it inside Invoke-DFMachineRecordLock.
    .PARAMETER Tools
        Tool name -> entry.
    .PARAMETER SetupVersion
        See New-DFMachineRecordState.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][AllowEmptyCollection()][hashtable]$Tools, [string]$SetupVersion)
    $sorted = [ordered]@{}
    foreach ($name in @($Tools.Keys | Sort-Object)) {
        $entry = $Tools[$name]
        if (@($entry.Keys | Where-Object { $_ -notin 'artifacts', 'notes' -or @($entry[$_]).Count })) { $sorted[$name] = $entry }
    }
    $document = [ordered]@{ schema = 1; machine = Get-DFMachineId }
    if ($SetupVersion) { $document['setupVersion'] = $SetupVersion }
    $document['tools'] = $sorted
    Write-DFFileAtomic -Path (Get-DFMachineRecordPath) -Value ($document | ConvertTo-Json -Depth 12) -ErrorAction Stop
    $script:DFMachineRecordStamp = ''
}

function Update-DFMachineRecord {
    <#
    .SYNOPSIS
        Changes the machine record: reads it as it is now, runs Change on its tools and writes the result, with no other shell in between.
    .PARAMETER Change
        A scriptblock called with one argument, the hashtable of tool name -> entry, which it edits in place.
    .PARAMETER SetupVersion
        A new setup version; the recorded one stays when empty.
    .OUTPUTS
        None. Throws, and writes nothing, when the record can't be read.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory, Position = 0)][scriptblock]$Change, [string]$SetupVersion)
    Invoke-DFMachineRecordLock {
        $current = Initialize-DFMachineRecord
        if ($null -eq $current.Tools) { throw "$($current.File) can't be read ($($current.Reason))" }
        $null = & $Change $current.Tools
        Write-DFMachineRecord -Tools $current.Tools -SetupVersion $(if ($SetupVersion) { $SetupVersion } else { $current.SetupVersion })
    }
}

function Get-DFMachineRecordEntry {
    <#
    .SYNOPSIS
        A tool's entry for a change, created empty when it has none.
    .PARAMETER Tools
        The table Update-DFMachineRecord passes to its scriptblock.
    .PARAMETER Name
        The tool.
    .OUTPUTS
        System.Collections.IDictionary.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][AllowEmptyCollection()][hashtable]$Tools, [Parameter(Mandatory)][AllowEmptyString()][string]$Name)
    if (-not $Tools.ContainsKey($Name)) { $Tools[$Name] = [ordered]@{} }
    $Tools[$Name]
}

function Set-DFMachineRecordArtifact {
    <#
    .SYNOPSIS
        Replaces an entry's artifacts of one group, keeping the others.
    .PARAMETER Entry
        The tool's entry.
    .PARAMETER Group
        Link, Desktop, Deployed, Git, or Setup (every other type).
    .PARAMETER Artifact
        The group's new artifacts; none removes them.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Entry,
        [Parameter(Mandatory)][ValidateSet('Link', 'Desktop', 'Deployed', 'Git', 'Setup')][string]$Group,
        [AllowEmptyCollection()][object[]]$Artifact = @()
    )
    $others = @($Entry['artifacts'] | Where-Object { $_ -and (Get-DFArtifactGroup -Type $_['type']) -ne $Group })
    $Entry['artifacts'] = @($others + @($Artifact))
}

function Get-DFArtifactGroup {
    <#
    .SYNOPSIS
        Which part of DotForge owns an artifact type: Link, Desktop, Deployed, Git or Setup.
    .PARAMETER Type
        The artifact's type.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([AllowNull()][string]$Type)
    switch ($Type) {
        'link' { 'Link' }
        'deployed' { 'Deployed' }
        'gitConfig' { 'Git' }
        { $_ -in 'desktopVariable', 'desktopPath' } { 'Desktop' }
        default { 'Setup' }
    }
}

# ---- Shared/DFMachineRecord.Views.ps1
#Requires -Version 7.2

# How the ownership, setup and desktop code see the machine record (DFMachineRecord.ps1): each
# converts its own objects to and from an entry's fields and typed artifacts, and nothing else does.

function Set-DFEntryOwnership {
    <#
    .SYNOPSIS
        Writes an ownership object (since, how, links) into a machine record entry; $null removes it.
    .PARAMETER Entry
        The tool's entry.
    .PARAMETER Ownership
        The ownership object, or $null.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Entry, [AllowNull()][pscustomobject]$Ownership)
    if (-not $Ownership) {
        foreach ($field in 'choice', 'chosenBy', 'chosenAt', 'state', 'problem') { $Entry.Remove($field) }
        Set-DFMachineRecordArtifact -Entry $Entry -Group Link
        return
    }
    # A tool you told DotForge to skip, now handled after all.
    if ($Entry['state'] -eq 'skipped') { $Entry.Remove('state') }
    # Older versions also wrote how 'move' and 'adopt': both ended in the XDG folders, like 'clean'.
    $Entry['choice'] = if ($Ownership.PSObject.Properties['how']?.Value -eq 'linked') { 'Follow' } else { 'Fresh' }
    if (-not $Entry['chosenBy']) { $Entry['chosenBy'] = 'default' }
    $Entry['chosenAt'] = $Ownership.PSObject.Properties['since']?.Value
    $links = foreach ($link in @($Ownership.PSObject.Properties['links']?.Value)) {
        if (-not $link) { continue }
        $artifact = [ordered]@{ type = 'link'; key = $link.key; path = $link.path; target = $link.target; made = [bool]$link.made }
        # When DotForge made it, which tells its link from one you put there later (Get-DFPieceOrigin).
        $stamp = $link.PSObject.Properties['stamp']?.Value
        if ($stamp) { $artifact['stamp'] = $stamp }
        $artifact
    }
    Set-DFMachineRecordArtifact -Entry $Entry -Group Link -Artifact @($links)
}

function Get-DFEntryOwnership {
    <#
    .SYNOPSIS
        An entry's ownership object: since, how (clean or linked) and, when linked, links. Nothing when it has no choice, or the choice was to skip the tool.
    .PARAMETER Entry
        The tool's entry.
    .OUTPUTS
        pscustomobject, or nothing.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Entry)
    if (-not $Entry['choice'] -or $Entry['choice'] -eq 'Skip') { return }
    if ($Entry['choice'] -ne 'Follow') { return [pscustomobject]@{ since = $Entry['chosenAt']; how = 'clean' } }
    $links = @(foreach ($artifact in @($Entry['artifacts'])) {
        if ($artifact -and $artifact['type'] -eq 'link') {
            [pscustomobject]@{ key = $artifact['key']; path = $artifact['path']; target = $artifact['target']; made = $artifact['made']; stamp = $artifact['stamp'] }
        }
    })
    [pscustomobject]@{ since = $Entry['chosenAt']; how = 'linked'; links = $links }
}

function ConvertTo-DFSetupArtifact {
    <#
    .SYNOPSIS
        Turns a setup action into a typed artifact: seed, gitInclude, or setupAction for one DotForge doesn't know.
    .PARAMETER Action
        An action as Complete-DFToolSetup takes it (hashtable or object).
    .OUTPUTS
        System.Collections.Specialized.OrderedDictionary.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Action)
    $fields = [ordered]@{}
    if ($Action -is [System.Collections.IDictionary]) { foreach ($key in $Action.Keys) { $fields["$key"] = $Action[$key] } }
    elseif ($Action -is [System.Management.Automation.PSCustomObject]) { foreach ($property in $Action.PSObject.Properties) { $fields[$property.Name] = $property.Value } }
    $type = switch ($fields['type']) { 'seedConfig' { 'seed' } 'gitConfigInclude' { 'gitInclude' } }
    if (-not $type) { return [ordered]@{ type = 'setupAction'; action = $Action } }
    $fields['type'] = $type
    $fields
}

function ConvertFrom-DFSetupArtifact {
    <#
    .SYNOPSIS
        Turns a setup artifact back into the action it was made from.
    .PARAMETER Artifact
        A seed, gitInclude or setupAction artifact.
    .OUTPUTS
        pscustomobject; for a setupAction artifact whose action wasn't an object, that value.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Artifact)
    if ($Artifact['type'] -eq 'setupAction') {
        if ($Artifact['action'] -is [System.Collections.IDictionary]) { return [pscustomobject]$Artifact['action'] }
        return $Artifact['action']
    }
    $fields = [ordered]@{}
    foreach ($key in $Artifact.Keys) { $fields[$key] = $Artifact[$key] }
    $fields['type'] = if ($Artifact['type'] -eq 'seed') { 'seedConfig' } else { 'gitConfigInclude' }
    [pscustomobject]$fields
}

function Set-DFEntrySetup {
    <#
    .SYNOPSIS
        Writes a setup object (ranAt, actions, notes) into a machine record entry; $null removes it.
    .DESCRIPTION
        An action says whether its script made the thing (made, or created for a
        default config file). One that finds it there keeps what was noted
        before: a second run finds what the first one made, and never completes
        an older note that doesn't say.
    .PARAMETER Entry
        The tool's entry.
    .PARAMETER Setup
        The setup object, or $null.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Entry, [AllowNull()][pscustomobject]$Setup)
    if (-not $Setup) {
        foreach ($field in 'setupAt', 'notes') { $Entry.Remove($field) }
        Set-DFMachineRecordArtifact -Entry $Entry -Group Setup
        return
    }
    # The field's presence says setup ran, so it is never empty.
    $Entry['setupAt'] = $Setup.PSObject.Properties['ranAt']?.Value ?? 'unknown'
    $Entry['notes'] = @(@($Setup.PSObject.Properties['notes']?.Value) | Where-Object { $_ })
    $actions = @(@($Setup.PSObject.Properties['actions']?.Value) | Where-Object { $null -ne $_ })
    $earlier = @($Entry['artifacts'] | Where-Object { $_ -and $_['type'] -in 'seed', 'gitInclude' })
    $artifacts = @(foreach ($action in $actions) {
        $artifact = ConvertTo-DFSetupArtifact -Action $action
        $field = switch ($artifact['type']) { 'seed' { 'created' } 'gitInclude' { 'made' } }
        $noted = if ($field -and -not $artifact[$field]) { $earlier | Where-Object { $_['type'] -eq $artifact['type'] -and $_['path'] -eq $artifact['path'] } | Select-Object -First 1 }
        if ($noted) { if ($null -eq $noted[$field]) { $artifact.Remove($field) } else { $artifact[$field] = $noted[$field] } }
        $artifact
    })
    Set-DFMachineRecordArtifact -Entry $Entry -Group Setup -Artifact $artifacts
}

function Get-DFEntrySetup {
    <#
    .SYNOPSIS
        An entry's setup object: ranAt, actions and notes. Nothing when setup hasn't run.
    .PARAMETER Entry
        The tool's entry.
    .OUTPUTS
        pscustomobject, or nothing.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Entry)
    if (-not $Entry['setupAt']) { return }
    $actions = @(foreach ($artifact in @($Entry['artifacts'])) {
        if ($artifact -and (Get-DFArtifactGroup -Type $artifact['type']) -eq 'Setup') { ConvertFrom-DFSetupArtifact -Artifact $artifact }
    })
    [pscustomobject]@{ ranAt = $Entry['setupAt']; actions = $actions; notes = @($Entry['notes'] | Where-Object { $_ }) }
}

function Set-DFRecordDesktop {
    <#
    .SYNOPSIS
        Replaces every desktop artifact in the machine record with what a desktop state holds.
    .PARAMETER Tools
        The table Update-DFMachineRecord passes to its scriptblock.
    .PARAMETER State
        Vars (variable -> { tool, value, since }) and Path (folder -> { tool, since }).
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][AllowEmptyCollection()][hashtable]$Tools, [Parameter(Mandatory)][pscustomobject]$State)
    $byTool = @{}
    foreach ($name in @($State.Vars.Keys | Sort-Object)) {
        $item = $State.Vars[$name]
        $byTool["$($item.tool)"] = @($byTool["$($item.tool)"]) + [ordered]@{ type = 'desktopVariable'; name = $name; value = $item.value; since = $item.since }
    }
    foreach ($folder in @($State.Path.Keys | Sort-Object)) {
        $item = $State.Path[$folder]
        $byTool["$($item.tool)"] = @($byTool["$($item.tool)"]) + [ordered]@{ type = 'desktopPath'; entry = $folder; since = $item.since }
    }
    foreach ($name in @(@($Tools.Keys) + @($byTool.Keys) | Select-Object -Unique)) {
        Set-DFMachineRecordArtifact -Entry (Get-DFMachineRecordEntry -Tools $Tools -Name $name) -Group Desktop -Artifact @($byTool[$name] | Where-Object { $_ })
    }
}

function Get-DFRecordDesktop {
    <#
    .SYNOPSIS
        The desktop state the machine record holds: Vars and Path, keyed by variable and folder.
    .PARAMETER Tools
        Tool name -> entry.
    .OUTPUTS
        pscustomobject: Vars (variable -> { tool, value, since }) and Path (folder -> { tool, since }).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][AllowEmptyCollection()][hashtable]$Tools)
    $state = [pscustomobject]@{ Vars = @{}; Path = @{} }
    foreach ($name in $Tools.Keys) {
        foreach ($artifact in @($Tools[$name]['artifacts'])) {
            if (-not $artifact) { continue }
            if ($artifact['type'] -eq 'desktopVariable') { $state.Vars[$artifact['name']] = [pscustomobject]@{ tool = $name; value = $artifact['value']; since = $artifact['since'] } }
            elseif ($artifact['type'] -eq 'desktopPath') { $state.Path[$artifact['entry']] = [pscustomobject]@{ tool = $name; since = $artifact['since'] } }
        }
    }
    $state
}

# ---- Shared/DFToolLink.ps1
#Requires -Version 7.2

# Links from an XDG location to a tool's existing data (docs/superpowers/specs/2026-10-25-link-existing-design.md).
# A link is removed by deleting the link entry itself, never recursively, so its target is never touched.

function Test-DFDeveloperMode {
    <#
    .SYNOPSIS
        Whether Windows Developer Mode is on, which lets a user make file symlinks without admin rights.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param()
    $key = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\AppModelUnlock'
    (Get-ItemProperty -Path $key -Name AllowDevelopmentWithoutDevLicense -ErrorAction Ignore).AllowDevelopmentWithoutDevLicense -eq 1
}

function New-DFFileSymlink {
    <#
    .SYNOPSIS
        Makes a file symlink (the one place DotForge does; tests mock it).
    .PARAMETER Path
        The link to create.
    .PARAMETER Target
        The file it points to.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string]$Target)
    $null = New-Item -ItemType SymbolicLink -Path $Path -Target $Target -ErrorAction Stop
}

function Get-DFToolLinkTarget {
    <#
    .SYNOPSIS
        The target of a junction or symlink at a path, or $null when the path isn't a link. Finds a link whose target is gone too.
    .PARAMETER Path
        The path to look at.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Path)
    $target = ([IO.DirectoryInfo]::new($Path)).LinkTarget ?? ([IO.FileInfo]::new($Path)).LinkTarget
    if ($target) { ConvertTo-DFPath $target }
}

function Resolve-DFProgramFolderLink {
    <#
    .SYNOPSIS
        A file's path without folder links in it: where it really is, whatever folder led there.
    .DESCRIPTION
        fnm gives each shell a folder of its own that leads to the real one,
        and scoop's `current` leads to a version's.
    .PARAMETER Path
        A full path.
    .OUTPUTS
        System.String; empty when the links go round in a circle.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Path)
    for ($round = 0; $round -lt 40; $round++) {
        $root = [IO.Path]::GetPathRoot($Path)
        $parts = @($Path.Substring($root.Length) -split '[\\/]' | Where-Object { $_ })
        $current = $root; $next = ''
        for ($n = 0; $n -lt $parts.Count - 1; $n++) {
            $current = [IO.Path]::Combine($current, $parts[$n])
            $folder = [IO.DirectoryInfo]::new($current)
            if (-not ($folder.Attributes -band [IO.FileAttributes]::ReparsePoint) -or [int]$folder.Attributes -eq -1) { continue }
            # OneDrive's folders are marked like links, and lead nowhere else.
            $target = try { $folder.ResolveLinkTarget($false) } catch { $null }
            if (-not $target) { continue }
            $next = [IO.Path]::Combine([string[]](@($target.FullName) + @($parts[($n + 1)..($parts.Count - 1)])))
            break
        }
        if (-not $next) { return $Path }
        $Path = $next
    }
    ''
}

function Get-DFRealPath {
    <#
    .SYNOPSIS
        Where a file or folder really is: its path with every link in it followed, its own too.
    .PARAMETER Path
        A full path. It doesn't have to exist.
    .OUTPUTS
        System.String; empty when the links go round in a circle.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Path)
    # Links above a path are followed, so it gets one more part to look at.
    "$([IO.Path]::GetDirectoryName((Resolve-DFProgramFolderLink -Path ([IO.Path]::Combine($Path, 'x')))))"
}

function Remove-DFToolLink {
    <#
    .SYNOPSIS
        Removes a junction or symlink, never what it points to; does nothing when the path isn't a link.
    .PARAMETER Path
        The link.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)
    $info = [IO.FileInfo]::new($Path)
    if (-not $info.LinkTarget) { return }
    # Non-recursive deletes of the link entry itself. A junction is a directory entry; a file
    # symlink is not, though DirectoryInfo reports a LinkTarget for it too.
    if ($info.Attributes -band [IO.FileAttributes]::Directory) { [IO.Directory]::Delete($Path) } else { [IO.File]::Delete($Path) }
}

function Remove-DFEmptyFolder {
    <#
    .SYNOPSIS
        Deletes a folder that holds only empty folders, deepest first, one non-recursive delete at a time.
    .DESCRIPTION
        Each delete fails at the OS level when its folder isn't empty, so a file
        (even one written meanwhile, or one this process can't list) is never
        deleted: the call throws instead. A link inside is never removed or
        followed: its presence throws too.
    .PARAMETER Path
        The folder.
    .OUTPUTS
        None. Throws when the folder holds anything but empty folders.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)
    $folders = @(Get-ChildItem -LiteralPath $Path -Directory -Recurse -Force -ErrorAction Stop)
    if (@($folders | Where-Object LinkTarget).Count) { throw "$Path holds a link" }
    foreach ($folder in $folders | Sort-Object { $_.FullName.Length } -Descending) { [IO.Directory]::Delete($folder.FullName) }
    [IO.Directory]::Delete($Path)
}

function Test-DFLinkWaiting {
    <#
    .SYNOPSIS
        Whether a link can't be made yet, because it's to a single file and Developer Mode is off. The tool uses the file where it is meanwhile.
    .PARAMETER Path
        Where the link would be.
    .PARAMETER Target
        What it would point to.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string]$Target)
    (Test-Path -LiteralPath $Target -PathType Leaf) -and -not (Test-DFDeveloperMode) -and (Get-DFToolLinkTarget -Path $Path) -ne (ConvertTo-DFPath $Target)
}

function New-DFToolLink {
    <#
    .SYNOPSIS
        Links an XDG location to a tool's existing folder (a junction) or file (a symlink, with Developer Mode).
    .DESCRIPTION
        A junction needs no admin rights or Developer Mode. A file symlink needs
        Developer Mode; without it nothing is made and Note says so. A link
        already pointing at the target is left as it is, and isn't DotForge's: Made is $false. A folder at Path that
        holds only empty folders (one an earlier load created through
        xdg.dirs) is replaced (Remove-DFEmptyFolder). Anything else at Path
        throws: callers check that the XDG location is empty first.
    .PARAMETER Path
        The XDG location.
    .PARAMETER Target
        The existing folder or file.
    .OUTPUTS
        PSCustomObject: Path, Target, Made (bool), Note (string or $null).
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string]$Target)
    $Path = ConvertTo-DFPath $Path
    $Target = ConvertTo-DFPath $Target
    $result = [pscustomobject]@{ Path = $Path; Target = $Target; Made = $false; Note = $null }
    $existing = Get-DFToolLinkTarget -Path $Path
    if ($existing -eq $Target) { return $result }
    if ($existing) { throw "DotForge: $Path is already a link to $existing, so it can't be linked to $Target." }
    if (Test-Path -LiteralPath $Path -PathType Container) {
        try { Remove-DFEmptyFolder -Path $Path }
        catch { throw "DotForge: $Path holds content, so it can't be linked to $Target ($($_.Exception.Message))." }
    }
    if (Test-Path -LiteralPath $Path) { throw "DotForge: $Path already exists, so it can't be linked to $Target." }
    New-DFDirectory (Split-Path $Path -Parent)
    if (Test-Path -LiteralPath $Target -PathType Leaf) {
        if (-not (Test-DFDeveloperMode)) {
            $result.Note = "turn on Developer Mode to let DotForge link $Path to $Target"
            return $result
        }
        New-DFFileSymlink -Path $Path -Target $Target
    } else {
        $null = New-Item -ItemType Junction -Path $Path -Target $Target -ErrorAction Stop
    }
    $result.Made = $true
    $result
}

# ---- Shared/DFToolOwnership.ps1
#Requires -Version 7.2

# Config ownership: DotForge points a requested tool at XDG locations only
# once it owns that tool's config, so a user's existing config is never
# silently hidden. Stateless: the startup core and the setup step
# (DotForge.Helpers) both read the ownership file through these functions.
# See docs/superpowers/specs/2026-10-11-config-ownership-design.md.

function Get-DFNativeRoot {
    <#
    .SYNOPSIS
        The folder a ${HOME}, ${APPDATA}, ${LOCALAPPDATA}, ${PROGRAMFILES} or ${SCOOP} template names, or $null when it's unset.
    .DESCRIPTION
        SCOOP is only a variable for some people. Without it the folder is the
        one scoop's own command is in, or else its default one.

        The one place those roots are read. The test suite's loader sets the
        script variable DFTestNativeRoot (tests/TestSupport.ps1), so no test
        looks in the developer's real home. It is a script variable, never an
        environment variable, so it can't outlive a test run in a live shell.
    .PARAMETER Name
        HOME, APPDATA, LOCALAPPDATA, PROGRAMFILES or SCOOP (where a manager keeps data beside the program).
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][ValidateSet('HOME', 'APPDATA', 'LOCALAPPDATA', 'PROGRAMFILES', 'SCOOP')][string]$Name)
    $testRoot = Get-Variable -Name DFTestNativeRoot -Scope Script -ValueOnly -ErrorAction Ignore
    if ($testRoot) { return Join-Path $testRoot $Name }
    if ($Name -eq 'HOME') { return $HOME }
    # Every other root is the environment variable of that name.
    $value = [Environment]::GetEnvironmentVariable($Name)
    if ($value -or $Name -ne 'SCOOP') { return $value }
    $shims = foreach ($command in Get-Command -Name 'scoop.cmd' -CommandType Application -ErrorAction Ignore | Select-Object -First 1) { [IO.Path]::GetDirectoryName($command.Source) }
    if ($shims -and [IO.Path]::GetFileName($shims) -eq 'shims') { [IO.Path]::GetDirectoryName($shims) } else { Join-Path $HOME 'scoop' }
}

function Expand-DFNativePath {
    <#
    .SYNOPSIS
        Expands an xdg.native path template, or returns $null when a root it names is unset.
    .PARAMETER Template
        e.g. '${APPDATA}/bat/config'.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Template)
    $path = $Template
    foreach ($root in 'HOME', 'APPDATA', 'LOCALAPPDATA', 'PROGRAMFILES', 'SCOOP') {
        $token = '${' + $root + '}'
        if (-not $path.Contains($token)) { continue }
        $value = Get-DFNativeRoot -Name $root
        if (-not $value) { return $null }
        $path = $path.Replace($token, $value)
    }
    if ($path -cmatch '\$\{XDG_') { return Expand-DFXdgPath $path }
    ConvertTo-DFPath $path
}

function Get-DFToolRelocation {
    <#
    .SYNOPSIS
        The config, data and state paths DotForge points a tool at: its xdg.vars, seeds and native target keys.
    .DESCRIPTION
        Caches are left out: losing one costs nothing. Each result carries the
        key's xdg.native entry, or $null when the record declares none. When
        that entry names a setting (fastfetch's configPath) and the record's
        settings set it, that value is the target.
    .PARAMETER Tool
        A normalized tool record.
    .OUTPUTS
        pscustomobject: Key, Target (canonical path), Native.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][PSCustomObject]$Tool)
    $keep = '^\$\{XDG_(CONFIG|DATA|STATE)_HOME\}'
    $native = $Tool.xdg?.native
    $seen = @{}
    $emit = {
        param([string]$Key, [string]$Template)
        if ($seen.ContainsKey($Key)) { return }
        $seen[$Key] = $true
        $entry = if ($native) { $native.PSObject.Properties[$Key]?.Value }
        $override = if ($entry -and $entry.setting -and $Tool.settings) { $Tool.settings.PSObject.Properties[$entry.setting]?.Value }
        $target = if ($override) { ConvertTo-DFPath (Expand-DFXdgPath $override) } else { Expand-DFXdgPath $Template }
        [pscustomobject]@{ Key = $Key; Target = $target; Native = $entry }
    }
    if ($Tool.xdg?.method -eq 'env' -and $Tool.xdg.vars) {
        foreach ($p in $Tool.xdg.vars.PSObject.Properties) { if ($p.Value -cmatch $keep) { & $emit $p.Name $p.Value } }
    }
    $seed = if ($Tool.setup) { $Tool.setup.PSObject.Properties['seed']?.Value }
    if ($seed) { foreach ($p in $seed.PSObject.Properties) { & $emit $p.Name $p.Name } }
    if ($native) { foreach ($p in $native.PSObject.Properties) { if ($p.Name -cmatch $keep) { & $emit $p.Name $p.Name } } }
}

function Test-DFPathHasContent {
    <#
    .SYNOPSIS
        True for a file, or a folder with at least one file anywhere below it.
    .PARAMETER Path
        The path to check.
    .PARAMETER Ignore
        Names (wildcards allowed) of files directly in the folder that don't count.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][string]$Path, [AllowEmptyCollection()][string[]]$Ignore = @())
    if (Test-Path -LiteralPath $Path -PathType Leaf) { return $true }
    if (-not (Test-Path -LiteralPath $Path -PathType Container)) { return $false }
    if (-not $Ignore) { return [bool](Get-ChildItem -LiteralPath $Path -File -Recurse -Force -ErrorAction Ignore | Select-Object -First 1) }
    foreach ($item in Get-ChildItem -LiteralPath $Path -Force -ErrorAction Ignore) {
        if ($item.PSIsContainer) { if (Test-DFPathHasContent -Path $item.FullName) { return $true } }
        elseif (-not @($Ignore | Where-Object { $item.Name -like $_ })) { return $true }
    }
    $false
}


function Read-DFToolOwnership {
    <#
    .SYNOPSIS
        Reads which tools DotForge owns the config of, keyed by tool name, from the machine record.
    .DESCRIPTION
        $null, without a message, when the record can't be read: callers then
        record nothing and say why (Get-DFMachineRecordError).
    .OUTPUTS
        System.Collections.Hashtable (name -> entry with since, how and, when
        linked, links), or $null.
    #>
    [CmdletBinding()]
    param()
    $tools = (Get-DFMachineRecordState).Tools
    if ($null -eq $tools) { return $null }
    $table = @{}
    foreach ($name in $tools.Keys) {
        $entry = Get-DFEntryOwnership -Entry $tools[$name]
        if ($entry) { $table[$name] = $entry }
    }
    $table
}

function Save-DFToolOwnership {
    <#
    .SYNOPSIS
        Writes the named tools' ownership to the machine record as it is now, keeping everything else in it.
    .DESCRIPTION
        Two commands can run at once. Only the named tools' ownership is taken from Ownership (a
        name missing from it is removed), so another shell's records are kept.
        Throws, and writes nothing, when the record can't be read.
    .PARAMETER Ownership
        Tool name -> entry.
    .PARAMETER Name
        The tools whose entries this caller changed.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][hashtable]$Ownership,
        [Parameter(Mandatory)][string[]]$Name
    )
    Update-DFMachineRecord {
        param([hashtable]$Tools)
        foreach ($toolName in $Name) {
            Set-DFEntryOwnership -Entry (Get-DFMachineRecordEntry -Tools $Tools -Name $toolName) -Ownership $Ownership[$toolName]
        }
    }
}

function Find-DFToolConflict {
    <#
    .SYNOPSIS
        Finds where a requested tool's existing data is, for each location DotForge relocates, and what to do about it.
    .DESCRIPTION
        An owned tool is not checked (no file-system calls). For each relocated
        path (Get-DFToolRelocation), the existing location is the variable's
        value when it was set outside DotForge (not what DotForge last wrote)
        and differs from the XDG path, else the first xdg.native path with
        content. With the XDG location empty, the action is Link: DotForge links
        it to the existing data and leaves the variable unset. With content in
        both, the action is Conflict. When you already point the variable at the
        XDG location and it holds data, there is nothing to find: the tool uses
        that, whatever else is there. Files a record names in xdg.native's
        ignore (made by an installer) don't count as data. A variable DotForge itself set earlier
        makes the check incomplete (Complete false): the tool can't be recorded
        as owned on that check.
    .PARAMETER Tool
        A normalized tool record.
    .PARAMETER Ownership
        Read-DFToolOwnership result.
    .PARAMETER Written
        Variable -> the value DotForge last wrote (Get-DFEnvState's Written),
        so a value DotForge set isn't taken for one set outside it.
    .OUTPUTS
        pscustomobject: Conflicts (each with Tool, Key, OldPaths, Existing,
        Target, TargetHasContent, Guide, Action: Link or Conflict) and Complete.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][PSCustomObject]$Tool,
        [Parameter(Mandatory)][AllowEmptyCollection()][hashtable]$Ownership,
        [AllowEmptyCollection()][hashtable]$Written = @{}
    )
    if ($Ownership.ContainsKey($Tool.name)) { return [pscustomobject]@{ Conflicts = @(); Complete = $true } }
    $complete = $true
    $sep = [IO.Path]::DirectorySeparatorChar
    $written = $Written
    $inside = { param($path, $target) $path -eq $target -or $path.StartsWith($target + $sep, [StringComparison]::OrdinalIgnoreCase) }
    $overlap = { param($one, $other) (& $inside $one $other) -or (& $inside $other $one) }
    # Two paths to the same data, through a link of yours: dotfiles are often kept like that. Setting one aside would take the only copy.
    $same = {
        param($old, $target)
        if ((Get-DFToolLinkTarget -Path $target) -eq $old) { return $false }   # the link itself: see below
        $real = (Get-DFRealPath -Path $old), (Get-DFRealPath -Path $target)
        $real[0] -and $real[1] -and (& $overlap $real[0] $real[1])
    }
    # A native root itself ($HOME, %APPDATA%, ...) is never existing data to link to, whatever a record says.
    $roots = @(foreach ($root in 'HOME', 'APPDATA', 'LOCALAPPDATA', 'SCOOP') { $r = Get-DFNativeRoot -Name $root; if ($r) { ConvertTo-DFPath $r } })
    $conflicts = foreach ($reloc in @(Get-DFToolRelocation -Tool $Tool)) {
        $found = @()
        $ignore = @(${reloc}?.Native?.ignore | Where-Object { $_ })
        if ($reloc.Key -cnotmatch '^\$\{') {
            $value = [Environment]::GetEnvironmentVariable($reloc.Key, 'Process')
            if ($value -and (ConvertTo-DFPath $value) -eq $reloc.Target -and -not $written.ContainsKey($reloc.Key) -and (Test-DFPathHasContent -Path $reloc.Target -Ignore $ignore)) { continue }
            # DotForge's own value, inherited (a desktop variable reaches every new shell): no outside choice.
            if ($value -and (ConvertTo-DFPath $value) -eq $reloc.Target) { $value = $null }
            if ($value -and $written.ContainsKey($reloc.Key) -and $written[$reloc.Key] -ceq $value) { $complete = $false; continue }
            if ($value) {
                $outside = ConvertTo-DFPath $value
                # Never a folder that contains the target (a junction into its own parent).
                if (-not (& $overlap $outside $reloc.Target) -and (Test-Path -LiteralPath $outside) -and -not (& $same $outside $reloc.Target)) { $found = @($outside) }
                else {
                    # The user's own choice, not checked against the native paths: not a complete check.
                    $complete = $false
                    continue
                }
            }
        }
        if (-not $found -and $reloc.Native) {
            $found = @(foreach ($template in $reloc.Native.paths) {
                $old = Expand-DFNativePath $template
                if (-not $old -or $old -in $roots -or (& $overlap $old $reloc.Target)) { continue }
                if ((Test-DFPathHasContent -Path $old -Ignore $ignore) -and -not (& $same $old $reloc.Target)) { $old }
            })
        }
        if (-not $found) { continue }
        # A link already at the XDG location: to the existing data, DotForge's own (link again,
        # idempotently); anywhere else, the user's, which DotForge never replaces.
        $current = Get-DFToolLinkTarget -Path $reloc.Target
        $hasContent = if ($current) { $current -ne $found[0] } else { Test-DFPathHasContent -Path $reloc.Target -Ignore $ignore }
        [pscustomobject]@{
            Tool = $Tool.name; Key = $reloc.Key; OldPaths = [string[]]$found; Existing = $found[0]; Target = $reloc.Target
            TargetHasContent = $hasContent; Guide = $reloc.Native?.guide
            Action = if ($hasContent) { 'Conflict' } else { 'Link' }
        }
    }
    [pscustomobject]@{ Conflicts = @($conflicts); Complete = $complete }
}

# ---- Shared/DFToolReference.ps1
function ConvertFrom-DFToolReference {
    <#
    .SYNOPSIS
        Reads one entry of a tool record's requires or after list: a tool name, or role:<name>.
    .DESCRIPTION
        The one definition of the reference syntax. A name starts with a letter or
        digit and continues with letters, digits, '.', '_' or '-'. The role: prefix
        is case-insensitive, as it always was.
    .PARAMETER Reference
        The entry, e.g. 'fzf' or 'role:js-runtime'.
    .EXAMPLE
        ConvertFrom-DFToolReference -Reference 'role:js-runtime'

        Returns Kind 'Role', Name 'js-runtime'.
    .OUTPUTS
        pscustomobject with Kind ('Tool' or 'Role') and Name; nothing when the entry is malformed.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([AllowEmptyString()][AllowNull()][string]$Reference)
    if ($Reference -notmatch '^(?<role>role:)?(?<name>[A-Za-z0-9][A-Za-z0-9._-]*)$') { return }
    [pscustomobject]@{
        Kind = if ($Matches['role']) { 'Role' } else { 'Tool' }
        Name = $Matches['name']
    }
}

function Get-DFRequiredTool {
    <#
    .SYNOPSIS
        The names of the tools one can't work without.
    .DESCRIPTION
        A required role isn't in it: any program of that kind will do, and it
        can come from outside DotForge.
    .PARAMETER Tool
        The tool record. Nothing for a name without a record.
    .EXAMPLE
        Get-DFRequiredTool -Tool $toolDb['PSFzf']

        Returns fzf.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([AllowNull()][pscustomobject]$Tool)
    foreach ($entry in @(if ($Tool) { $Tool.requires })) {
        $reference = ConvertFrom-DFToolReference -Reference $entry
        if ($reference -and $reference.Kind -eq 'Tool') { $reference.Name }
    }
}

function Get-DFRoleMember {
    <#
    .SYNOPSIS
        Returns the tool records, of those given, that join a role.
    .DESCRIPTION
        The one home for "the members of a role" among a set of records (the
        requested tools, the active ones, or every record). Sorted by name.
    .PARAMETER Role
        The role name, e.g. 'js-runtime'.
    .PARAMETER Tools
        The tool records to look through.
    .EXAMPLE
        Get-DFRoleMember -Role 'pager' -Tools $toolDb.Values

        The requested tools that can be the pager.
    .OUTPUTS
        The member records.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Role,
        [Parameter(Mandatory)][AllowEmptyCollection()][AllowNull()][object[]]$Tools
    )
    @($Tools | Where-Object { $_ -and $_.roles -and $_.roles.PSObject.Properties[$Role] }) | Sort-Object name
}

# ---- Shared/DFToolSession.ps1
#Requires -Version 7.2

# The sessions of terminal multiplexers. Each record says how its program lists, opens and ends them
# (roles.multiplexer.sessions), so nothing here names a tool.

function Get-DFSessionBlock {
    <#
    .SYNOPSIS
        A tool's roles.multiplexer.sessions block; nothing for a tool that has none.
    .PARAMETER Tool
        A normalized tool record.
    .OUTPUTS
        pscustomobject, or nothing.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool)
    if ($Tool.roles) { $Tool.roles.PSObject.Properties['multiplexer']?.Value?.sessions }
}

function Expand-DFSessionArgument {
    <#
    .SYNOPSIS
        The arguments of one of a multiplexer's session commands, with the session's name filled in.
    .PARAMETER Block
        The sessions block.
    .PARAMETER Command
        list, open, create, switch, stop or forget.
    .PARAMETER Name
        The session's name.
    .OUTPUTS
        System.String[]; empty when the block has no such command.
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param([Parameter(Mandatory)][pscustomobject]$Block, [Parameter(Mandatory)][string]$Command, [string]$Name)
    $template = $Block.PSObject.Properties[$Command]?.Value
    , [string[]]@(foreach ($part in @($template)) { if ($null -ne $part) { "$part".Replace('{name}', $Name) } })
}

function Get-DFToolSession {
    <#
    .SYNOPSIS
        Lists one multiplexer's sessions by asking its program.
    .PARAMETER Tool
        A normalized tool record.
    .OUTPUTS
        DotForge.MuxSession: Name, Multiplexer, State (Attached, Running or Stopped), Windows. Throws when the program fails or takes too long.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool)
    $block = Get-DFSessionBlock -Tool $Tool
    $program = (Get-Command -Name $Tool.executable -CommandType Application -ErrorAction Ignore | Select-Object -First 1).Source
    if (-not $block -or -not $program) { return }
    $answer = Invoke-DFBoundedProcess -FilePath $program -ArgumentList (Expand-DFSessionArgument -Block $block -Command list) -TimeoutSeconds 10 -IncludeStandardError
    $text = $answer.Lines -join "`n"
    if ($answer.ExitCode -ne 0) {
        $none = $block.PSObject.Properties['none']?.Value
        if ($none -and $text -match $none) { return }
        throw "$($Tool.name) couldn't list its sessions: $text"
    }
    foreach ($match in [regex]::Matches($text, $block.match)) {
        $group = $match.Groups
        [pscustomobject]@{
            PSTypeName  = 'DotForge.MuxSession'
            Name        = $group['name'].Value
            Multiplexer = $Tool.name
            State       = if ($group['stopped'].Success) { 'Stopped' } elseif ($group['attached'].Success -and $group['attached'].Value -ne '0') { 'Attached' } else { 'Running' }
            Windows     = if ($group['windows'].Success) { [int]$group['windows'].Value }
        }
    }
}

# ---- Shared/Expand-DFXdgPath.ps1
#Requires -Version 7.2

function Expand-DFXdgPath {
    <#
    .SYNOPSIS
        Expands ${XDG_*} placeholder tokens in a template string to their
        actual environment variable values.
    .DESCRIPTION
        Replaces ${XDG_CONFIG_HOME}, ${XDG_DATA_HOME}, ${XDG_STATE_HOME} and
        ${XDG_CACHE_HOME} (case-sensitive) with the current env var values.
        A template that contained a token is a path, so the result is
        canonicalized with ConvertTo-DFPath. A template with no token (flag
        strings like LESS or FZF_DEFAULT_OPTS) is returned byte-for-byte.
        Used for every value in a tool's xdg.vars and env blocks.
    .PARAMETER Template
        The string to expand, e.g. '${XDG_CONFIG_HOME}/bat'.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Template)

    $expanded = $Template `
        -creplace '\$\{XDG_CONFIG_HOME\}', { Get-DFXdgPath Config } `
        -creplace '\$\{XDG_DATA_HOME\}',   { Get-DFXdgPath Data } `
        -creplace '\$\{XDG_STATE_HOME\}',  { Get-DFXdgPath State } `
        -creplace '\$\{XDG_CACHE_HOME\}',  { Get-DFXdgPath Cache }

    # Normalize ONLY when an XDG token was present: a token-bearing value is always a
    # filesystem path. Token-less values are literal flag strings (LESS, FZF_*, ...)
    # and must pass through byte-for-byte. See docs/external-dependencies.md.
    if ($Template -cmatch '\$\{XDG_(CONFIG|DATA|STATE|CACHE)_HOME\}') {
        return ConvertTo-DFPath $expanded
    }
    $expanded
}

# ---- Shared/Format-DFInstallCommand.ps1
#Requires -Version 7.2

function Format-DFInstallCommand {
    <#
    .SYNOPSIS
        A manager's install command as one line of text, for a picker, a catalog hint, or the plan.
    .PARAMETER Manager
        The manager's tool record (has installs).
    .PARAMETER Id
        The package id. Omitted: {0} stands in for it (a format string).
    .PARAMETER Feed
        A feed name; the id is then formed by installs.feeds.id.
    .PARAMETER Source
        Which installs block to use, for a manager with several. Default: the first.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Manager, [string]$Id, [string]$Feed, [string]$Source)
    $i = Get-DFInstallBlock -Manager $Manager -Source $Source
    if (-not $i) { return }
    $idText = if ($Id) { $Id } else { '{0}' }
    if ($Feed -and $i.feeds) { $idText = $i.feeds.id.Replace('{feed}', $Feed).Replace('{id}', $idText) }
    if ($i.function) {
        # A [bool] argument is a switch: -TrustRepository.
        $fnArgs = @(foreach ($p in $i.args.PSObject.Properties) {
            if ($p.Value -is [bool]) { if ($p.Value) { "-$($p.Name)" } }
            elseif ($p.Value -eq '{id}') { "-$($p.Name) $idText" }
            else { "-$($p.Name) $($p.Value)" }
        })
        # Shown to the user: the command name without its module qualifier.
        return (@($i.function -replace '^[\w.]+\\', '') + $fnArgs) -join ' '
    }
    (@($i.install | ForEach-Object { if ($_ -eq '{id}') { $idText } else { $_ } })) -join ' '
}

function Get-DFInstallHint {
    <#
    .SYNOPSIS
        The command that installs one catalog package, from the best manager for its source.
    .PARAMETER Source
        The catalog source (scoop, winget, choco, npm, crates, psgallery).
    .PARAMETER Id
        The package id.
    .PARAMETER Feed
        The feed (e.g. a scoop bucket), when the id needs one.
    .OUTPUTS
        System.String, or nothing when no manager installs from the source.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Source, [Parameter(Mandatory)][string]$Id, [string]$Feed)
    $m = Get-DFSourceManager -Source $Source -ToolDb (Import-DFToolDb) | Select-Object -First 1
    if ($m) { Format-DFInstallCommand -Manager $m -Id $Id -Feed $Feed -Source $Source }
}

# ---- Shared/Get-DFFingerprintCache.ps1
#Requires -Version 7.2

function Get-DFFingerprintCache {
    <#
    .SYNOPSIS
        Returns text cached under $XDG_CACHE_HOME\dotforge\<Name>.txt while its fingerprint still matches, otherwise regenerates it.
    .DESCRIPTION
        The one implementation of DotForge's "text plus .key fingerprint" cache,
        used for cached tool init scripts (Get-DFCachedCommandOutput), the help
        topic list and LS_COLORS. The caller decides what invalidates the
        cache by passing a fingerprint string: an executable's identity, the
        installed module set, a theme name.

        A hit needs both files and a key equal to -Fingerprint. On a miss the
        result of -Generate is joined with newlines, trimmed and returned; it
        is written only when non-empty (an empty result is never cached, so a
        transient failure retries next time). Writes go through
        Write-DFFileAtomic, content first and key second: a crash between the
        two leaves an old key, which only costs a regeneration.
    .PARAMETER Name
        Cache entry name; the files are <Name>.txt and <Name>.key. Keep
        existing names stable, since renaming one discards users' caches.
    .PARAMETER Fingerprint
        What the cached text depends on. Must be cheap to compute: callers
        build it on every call.
    .PARAMETER Generate
        Produces the text on a miss. May return a string or lines; $null or
        whitespace means "nothing to cache".
    .PARAMETER Force
        Regenerate even when the fingerprint matches.
    .OUTPUTS
        System.String. The cached or generated text, or $null when -Generate
        produced nothing.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][AllowEmptyString()][string]$Fingerprint,
        [Parameter(Mandatory)][scriptblock]$Generate,
        [switch]$Force
    )

    $dir       = Join-Path (Get-DFXdgPath Cache) 'dotforge'
    $cacheFile = Join-Path $dir "$Name.txt"
    $keyFile   = Join-Path $dir "$Name.key"

    if (-not $Force -and (Test-Path $cacheFile -PathType Leaf) -and (Test-Path $keyFile -PathType Leaf) -and
        (Get-Content $keyFile -Raw).Trim() -eq $Fingerprint) {
        return (Get-Content $cacheFile -Raw).Trim()
    }

    $value = (@(& $Generate) -join "`n").Trim()
    if (-not $value) { return $null }
    Write-DFFileAtomic -Path $cacheFile -Value $value
    Write-DFFileAtomic -Path $keyFile   -Value $Fingerprint
    $value
}

# ---- Shared/Get-DFNextCommand.ps1
#Requires -Version 7.2

function Get-DFNextCommand {
    <#
    .SYNOPSIS
        The simplest command that does what someone wants in a situation: the one DotForge's messages name.
    .DESCRIPTION
        One table for every message, so that a new shell, the status and a
        summary name the same command for the same thing. Only texts: nothing
        is looked up. Design: E4 in
        docs/superpowers/specs/2027-01-01-set-up-existing-tools-design.md.
    .PARAMETER For
        Missing: not installed. NotSetUp: on this PC, and its setup is open.
        Skipped: left alone, as you chose. NewSteps: DotForge has new setup
        steps, for every tool it manages. NotLoaded: set up, and not loaded in
        this shell.
    .PARAMETER Name
        The tools.
    .PARAMETER Requested
        A new shell asks for these tools, so one short command can stand for several.
    .PARAMETER Download
        Setting it up downloads something, or may have to.
    .PARAMETER Preview
        The command that only shows what would happen.
    .EXAMPLE
        Get-DFNextCommand -For NotSetUp -Name bat, eza -Requested

        Initialize-DFTool -Requested
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][ValidateSet('Missing', 'NotSetUp', 'Skipped', 'NewSteps', 'NotLoaded')][string]$For,
        [AllowEmptyCollection()][string[]]$Name = @(),
        [switch]$Requested,
        [switch]$Download,
        [switch]$Preview
    )
    $names = $Name -join ', '
    $short = $Requested -and $Name.Count -gt 1
    $command = switch ($For) {
        'Missing' { if ($short) { 'Install-DFTool -Missing' } else { "Install-DFTool $names" } }
        # It never downloads; the other command does, when it has to.
        'NotSetUp' { if ($Download) { "Install-DFTool $names" } elseif ($short) { 'Initialize-DFTool -Requested' } else { "Initialize-DFTool $names" } }
        'Skipped' { "Initialize-DFTool $names -Existing Follow" }
        # Some can need something installed, and only this one goes through every tool DotForge manages.
        'NewSteps' { 'Install-DFTool -Pending' }
        'NotLoaded' { "Register-DFTool $names" }
    }
    if ($Preview) { "$command -WhatIf" } else { $command }
}

# ---- Shared/Get-DFPackageRef.ps1
#Requires -Version 7.2

function Get-DFPackageRef {
    <#
    .SYNOPSIS
        Reads one packages value: a plain id, or { id, feed, options, note, unless, onlyNamed, with, overlaps }.
    .DESCRIPTION
        A tool's packages map is keyed by source (a system manager or a
        registry). Each value is the package id in that source's default feed,
        or an object naming a feed the manager may have to add first:
        { "id": "ps-dotenv", "feed": { "name": "insomnia", "url": "https://..." } }.
        options are extra arguments for this package's install command, and note
        is a line the install plan shows when it comes from this source. unless
        is { path, reason }, or a list of them: with that file on the PC, the
        package can't be used. onlyNamed: used only when you name its source
        for the tool. with lists the tools the package brings along. overlaps
        lists other packages of that source that hold the same program.
        Every reader of packages goes through this, so a feed object is never
        stringified.
    .PARAMETER Value
        The packages value.
    .OUTPUTS
        PSCustomObject with Id, Feed ($null, or { name; url }), Options (string[]), Note, Unless (a list), OnlyNamed, With and Overlaps (string[]); nothing for an empty value.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Position = 0)][AllowNull()][AllowEmptyString()][object]$Value)
    if ($null -eq $Value -or ($Value -is [string] -and -not $Value)) { return }
    if ($Value -is [string]) { return [pscustomobject]@{ Id = $Value; Feed = $null; Options = [string[]]@(); Note = ''; Unless = [object[]]@(); OnlyNamed = $false; With = [string[]]@(); Overlaps = [string[]]@() } }
    [pscustomobject]@{
        Id      = [string]$Value.PSObject.Properties['id']?.Value
        Feed    = $Value.PSObject.Properties['feed']?.Value
        Options = [string[]]@($Value.PSObject.Properties['options']?.Value | Where-Object { $_ })
        Note    = [string]$Value.PSObject.Properties['note']?.Value
        Unless  = [object[]]@($Value.PSObject.Properties['unless']?.Value | Where-Object { $_ })
        OnlyNamed = [bool]$Value.PSObject.Properties['onlyNamed']?.Value
        With    = [string[]]@($Value.PSObject.Properties['with']?.Value | Where-Object { $_ })
        Overlaps = [string[]]@($Value.PSObject.Properties['overlaps']?.Value | Where-Object { $_ })
    }
}

# ---- Shared/Get-DFToolRegistry.ps1
#Requires -Version 7.2

$script:DFToolRegistry = $null
$script:DFRegistrySetupVersion = ''

function Get-DFToolRecordHash {
    <#
    .SYNOPSIS
        The registry key for a tool record's JSON: SHA-256 of its text with line endings normalized to LF.
    .PARAMETER Text
        The JSON text.
    .OUTPUTS
        System.String. Lowercase hex.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][AllowEmptyString()][string]$Text)
    $bytes = [Text.Encoding]::UTF8.GetBytes($Text.Replace("`r`n", "`n").TrimStart([char]0xFEFF))
    [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($bytes)).ToLowerInvariant()
}

function Get-DFToolRegistry {
    <#
    .SYNOPSIS
        Returns the shipped tool registry: tool name -> { sha256; record }, loaded once.
    .DESCRIPTION
        data/tool-registry.json (built by build/Build-DFToolRegistry.ps1) holds
        every shipped tool record already validated and normalized, so loading
        a tool skips parsing, validating and normalizing its JSON. An entry is
        used only when the hash of the JSON being read matches, so an edited
        record (or a user's own) always takes the slow path. A missing or
        unreadable registry is an empty one.
    .PARAMETER Path
        The registry file. Default: data/tool-registry.json in the module.
    .OUTPUTS
        System.Collections.Hashtable.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param([string]$Path)
    if (-not $Path -and $null -ne $script:DFToolRegistry) { return $script:DFToolRegistry }
    $file = if ($Path) { $Path } else { Join-Path $PSScriptRoot '..' 'data' 'tool-registry.json' }
    $reg = @{}
    try {
        if ([IO.File]::Exists($file)) {
            $doc = [IO.File]::ReadAllText($file) | ConvertFrom-Json
            foreach ($p in $doc.tools.PSObject.Properties) { $reg[$p.Name] = $p.Value }
        }
    } catch {
        Write-Verbose "DotForge: couldn't read the tool registry ($file): $($_.Exception.Message)"
        $reg = @{}
    }
    if (-not $Path) {
        $script:DFToolRegistry = $reg
        $script:DFRegistrySetupVersion = if ($reg.Count) { "$($doc.PSObject.Properties['setupVersion']?.Value)" } else { '' }
    }
    $reg
}

function Get-DFSetupVersion {
    <#
    .SYNOPSIS
        One value for this DotForge's setup steps. It changes only when an update changes what setting a tool up does.
    .DESCRIPTION
        Made when the tool registry is built. A PC whose machine record holds
        another value has steps to go through: Install-DFTool -Pending.
    .OUTPUTS
        System.String; empty when the registry can't be read.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()
    $null = Get-DFToolRegistry
    $script:DFRegistrySetupVersion
}

# ---- Shared/Import-DFToolDb.ps1
#Requires -Version 7.2

$script:DFToolDb = $null

function Get-DFUserToolsPath {
    <#
    .SYNOPSIS
        Returns the user's own tools folder: dotforge\tools under XDG_CONFIG_HOME.
    .DESCRIPTION
        Records there load with the shipped ones (Import-DFToolDb); a user
        record replaces the shipped record of the same name. The folder may
        not exist.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()
    ConvertTo-DFPath (Join-Path (Get-DFXdgPath Config) 'dotforge' 'tools')
}

function Import-DFToolDb {
    <#
    .SYNOPSIS
        Loads Tools/*.json files into a cached hashtable keyed by tool name.
        Validates each file with Test-DFToolSchema; invalid files are skipped with a warning.
        Valid records are normalized with ConvertTo-DFToolRecord, so every known
        field exists and callers use plain property access.
    .DESCRIPTION
        At the default location, the user's own folder (Get-DFUserToolsPath)
        is read after the shipped one, and a valid user record replaces the
        shipped record of the same name. Each record's folder and source
        ('builtin' or 'user') say where its JSON, and so its companion files,
        came from.
    .PARAMETER ToolsPath
        Path to the tools directory. Defaults to the module's Tools/ folder.
        Pass an explicit path in tests to control which JSON files are loaded.
        Supplying this parameter always forces a fresh, uncached read and never
        populates the shared cache -- only calls using the default location
        participate in caching, so a caller with its own directory never sees
        (or clobbers) another caller's registry. It also leaves the user's
        folder out.
    .PARAMETER Force
        Clears the cache and reloads from disk. Has no effect when -ToolsPath is also
        supplied -- that call is always uncached regardless of -Force.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [string]$ToolsPath = (Join-Path $PSScriptRoot '../Tools'),
        [string[]]$Name,
        [switch]$Force
    )

    $explicitToolsPath = $PSBoundParameters.ContainsKey('ToolsPath')
    $userTools = if (-not $explicitToolsPath) { Get-DFUserToolsPath }
    if ($userTools -and -not (Test-Path $userTools -PathType Container)) { $userTools = $null }

    if ($Name) {
        # Only the requested records: one file read each (record name = file name,
        # enforced by tests). Default-location records are cached per name.
        $db = @{}
        foreach ($n in $Name) {
            $record = $null
            if (-not $explicitToolsPath -and -not $Force) {
                if ($script:DFToolDb -and $script:DFToolDb.ContainsKey($n)) { $record = $script:DFToolDb[$n] }
                elseif ($script:DFToolRecordCache.ContainsKey($n)) { $record = $script:DFToolRecordCache[$n] }
            }
            if (-not $record) {
                if ($userTools) {
                    $userFile = Join-Path $userTools "$n.json"
                    if (Test-Path $userFile -PathType Leaf) { $record = Read-DFToolRecordFile -Path $userFile -Source user }
                }
                if (-not $record) {
                    $file = Join-Path $ToolsPath "$n.json"
                    if (-not (Test-Path $file -PathType Leaf)) {
                        Write-Warning "DotForge: no tool record for '$n' ($file)."
                        continue
                    }
                    $record = Read-DFToolRecordFile -Path $file
                }
                if (-not $record) { continue }
                if (-not $explicitToolsPath) {
                    $script:DFToolRecordCache[$record.name] = $record
                    # A fresh read (-Force) also replaces the full load's copy, which lookups prefer.
                    if ($script:DFToolDb) { $script:DFToolDb[$record.name] = $record }
                }
            }
            $db[$record.name] = $record
        }
        return $db
    }

    if (-not $explicitToolsPath -and -not $Force -and $script:DFToolDb) { return $script:DFToolDb }

    $db = @{}

    if (Test-Path $ToolsPath -PathType Container) {
        foreach ($file in Get-ChildItem $ToolsPath -Filter '*.json' -ErrorAction Ignore) {
            $record = Read-DFToolRecordFile -Path $file.FullName
            if ($record) { $db[$record.name] = $record }
        }
    }
    if ($userTools) {
        foreach ($file in Get-ChildItem $userTools -Filter '*.json' -File -ErrorAction Ignore) {
            $record = Read-DFToolRecordFile -Path $file.FullName -Source user
            if ($record) { $db[$record.name] = $record }
        }
    }

    if (-not $explicitToolsPath) { $script:DFToolDb = $db }
    return $db
}

$script:DFToolRecordCache = @{}

function Read-DFToolRecordFile {
    <#
    .SYNOPSIS
        Reads, validates and normalizes one tool JSON file; warns and returns $null when it's invalid.
    .PARAMETER Path
        The tool JSON file.
    .PARAMETER Source
        builtin (default) or user: stored on the record, with the file's folder.
    .OUTPUTS
        pscustomobject (a ConvertTo-DFToolRecord record), or $null.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path, [ValidateSet('builtin', 'user')][string]$Source = 'builtin')
    $leaf = Split-Path $Path -Leaf
    $record = $null
    try {
        $text = [IO.File]::ReadAllText($Path)
        # Unchanged shipped record: already validated and normalized at build time.
        # A copy, so setting folder and source never changes the shared registry object.
        $entry = (Get-DFToolRegistry)[[IO.Path]::GetFileNameWithoutExtension($Path)]
        if ($entry -and $entry.sha256 -eq (Get-DFToolRecordHash -Text $text)) { $record = $entry.record.PSObject.Copy() }
        else { $tool = $text | ConvertFrom-Json }
    } catch {
        Write-Warning "DotForge: Failed to parse $leaf`: $($_.Exception.Message)"
        return $null
    }
    if (-not $record) {
        $schema = Test-DFToolSchema -Tool $tool
        if (-not $schema.Valid) {
            Write-Warning "DotForge: $leaf schema errors: $($schema.Errors -join '; ')"
            return $null
        }
        foreach ($w in $schema.Warnings) { Write-Warning "DotForge: $leaf`: $w" }
        $record = ConvertTo-DFToolRecord $tool
    }
    # Records are looked up by file name (Import-DFToolDb -Name), so a user record named
    # differently would load only some of the time, or stand in for another tool.
    if ($Source -eq 'user' -and $record.name -ne [IO.Path]::GetFileNameWithoutExtension($Path)) {
        Write-Warning "DotForge: $leaf names its tool '$($record.name)', so it is skipped; name the file $($record.name).json."
        return $null
    }
    $record.folder = ConvertTo-DFPath (Split-Path $Path -Parent)
    $record.source = $Source
    $record
}

function Get-DFToolFolder {
    <#
    .SYNOPSIS
        The folder holding a tool's companion, setup, manage and seed files: the folder its record was read from.
    .DESCRIPTION
        A user record's files sit next to it in the user's folder, a shipped
        record's in Tools/. A record built without the loader (tests) has no
        folder, and gets -Default.
    .PARAMETER Tool
        The tool record.
    .PARAMETER Default
        The folder for a record with none.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [string]$Default)
    $Tool.PSObject.Properties['folder']?.Value ?? $Default
}

function Get-DFToolNames {
    <#
    .SYNOPSIS
        Lists the names of every tool DotForge has a record for, from file names alone.
    .DESCRIPTION
        Reads no file: a record's name equals its file name (tests enforce it),
        so request resolution can validate names without loading records.
    .PARAMETER ToolsPath
        The tools folder. Default: the module's Tools/, plus the user's own
        folder (Get-DFUserToolsPath).
    .OUTPUTS
        System.String[].
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param([string]$ToolsPath = (Join-Path $PSScriptRoot '../Tools'))
    $folders = @($ToolsPath)
    if (-not $PSBoundParameters.ContainsKey('ToolsPath')) { $folders += Get-DFUserToolsPath }
    @(Get-ChildItem $folders -Filter '*.json' -File -ErrorAction Ignore | ForEach-Object { $_.BaseName } | Sort-Object -Unique)
}

function Get-DFToolRecordProperty {
    <#
    .SYNOPSIS
        Reads a property of a parsed JSON object, or a default when it is absent (StrictMode-safe).
    .PARAMETER Object
        See the synopsis.
    .PARAMETER Name
        See the synopsis.
    .PARAMETER Default
        See the synopsis.
    #>
    param($Object, [string]$Name, $Default)

    $property = $Object.PSObject.Properties[$Name]
    if ($property) { $property.Value } else { $Default }
}

function ConvertTo-DFXdgBlock {
    <#
    .SYNOPSIS
        Normalizes a tool record's xdg block: every field present.
    .PARAMETER RawXdg
        See the synopsis.
    #>
    param($RawXdg)

    if (-not $RawXdg) { return $null }

    [pscustomobject]@{
        method       = Get-DFToolRecordProperty $RawXdg 'method' $null
        vars         = Get-DFToolRecordProperty $RawXdg 'vars' $null
        dirs         = @(Get-DFToolRecordProperty $RawXdg 'dirs' @())
        instructions = Get-DFToolRecordProperty $RawXdg 'instructions' $null
        compliance   = Get-DFToolRecordProperty $RawXdg 'compliance' $null
        native       = ConvertTo-DFNativeMap (Get-DFToolRecordProperty $RawXdg 'native' $null)
        without      = ConvertTo-DFWithoutMap (Get-DFToolRecordProperty $RawXdg 'without' $null)
        folderCheck  = ConvertTo-DFFolderCheck (Get-DFToolRecordProperty $RawXdg 'folderCheck' $null)
    }
}

function ConvertTo-DFFolderCheck {
    <#
    .SYNOPSIS
        Normalizes a record's xdg.folderCheck: { variable, args, match, notBeside }.
    .PARAMETER RawCheck
        See the synopsis.
    #>
    param($RawCheck)

    if (-not $RawCheck) { return $null }
    [pscustomobject]@{
        variable  = Get-DFToolRecordProperty $RawCheck 'variable' $null
        args      = [string[]]@(Get-DFToolRecordProperty $RawCheck 'args' @())
        match     = Get-DFToolRecordProperty $RawCheck 'match' $null
        notBeside = [string[]]@(Get-DFToolRecordProperty $RawCheck 'notBeside' @())
    }
}

function ConvertTo-DFAppAlias {
    <#
    .SYNOPSIS
        Normalizes a record's appAlias: { app, placeholder, launcher }, lists of Windows app names.
    .PARAMETER RawAlias
        See the synopsis.
    #>
    param($RawAlias)

    if (-not $RawAlias) { return $null }
    [pscustomobject]@{
        app         = [string[]]@(Get-DFToolRecordProperty $RawAlias 'app' @())
        placeholder = [string[]]@(Get-DFToolRecordProperty $RawAlias 'placeholder' @())
        launcher    = [string[]]@(Get-DFToolRecordProperty $RawAlias 'launcher' @())
    }
}

function ConvertTo-DFBannerField {
    <#
    .SYNOPSIS
        Normalizes a record's banner part: { script, body, fills }.
    .PARAMETER RawBanner
        See the synopsis.
    #>
    param($RawBanner)

    if (-not $RawBanner) { return $null }
    [pscustomobject]@{
        script = Get-DFToolRecordProperty $RawBanner 'script' $null
        body   = [bool](Get-DFToolRecordProperty $RawBanner 'body' $false)
        fills  = [string[]]@(Get-DFToolRecordProperty $RawBanner 'fills' @())
    }
}

function ConvertTo-DFNativeMap {
    <#
    .SYNOPSIS
        Normalizes xdg.native: each key's old locations as { paths, guide, setting, ignore }.
    .PARAMETER RawNative
        See the synopsis.
    #>
    param($RawNative)

    if (-not $RawNative) { return $null }
    $map = [ordered]@{}
    foreach ($p in $RawNative.PSObject.Properties) {
        $map[$p.Name] = if ($p.Value -is [pscustomobject]) {
            [pscustomobject]@{
                paths = [string[]]@(Get-DFToolRecordProperty $p.Value 'paths' @())
                guide = Get-DFToolRecordProperty $p.Value 'guide' $null
                setting = Get-DFToolRecordProperty $p.Value 'setting' $null
                ignore = [string[]]@(Get-DFToolRecordProperty $p.Value 'ignore' @())
            }
        } else { [pscustomobject]@{ paths = [string[]]@($p.Value); guide = $null; setting = $null; ignore = [string[]]@() } }
    }
    [pscustomobject]$map
}

function ConvertTo-DFWithoutMap {
    <#
    .SYNOPSIS
        Normalizes xdg.without: for each file or folder, how the program finds it when DotForge isn't there, as { looks, variable, command, none }.
    .PARAMETER RawWithout
        See the synopsis.
    #>
    param($RawWithout)

    if (-not $RawWithout) { return $null }
    $map = [ordered]@{}
    foreach ($p in $RawWithout.PSObject.Properties) {
        $map[$p.Name] = [pscustomobject]@{
            looks = [string[]]@(Get-DFToolRecordProperty $p.Value 'looks' @())
            variable = "$(Get-DFToolRecordProperty $p.Value 'variable' '')"
            command = "$(Get-DFToolRecordProperty $p.Value 'command' '')"
            none = "$(Get-DFToolRecordProperty $p.Value 'none' '')"
        }
    }
    [pscustomobject]$map
}

function ConvertTo-DFAliasMap {
    <#
    .SYNOPSIS
        Normalizes an aliases map (top level or a role block's): command, args and ifFree per alias.
    .PARAMETER RawAliases
        See the synopsis.
    #>
    param($RawAliases)

    if (-not $RawAliases) { return $null }

    $normalized = [ordered]@{}
    foreach ($alias in $RawAliases.PSObject.Properties) {
        $rawArgs = Get-DFToolRecordProperty $alias.Value 'args' $null
        $normalized[$alias.Name] = [pscustomobject]@{
            command = Get-DFToolRecordProperty $alias.Value 'command' $null
            # @() around the whole if: a one-element array assigned from an
            # if-expression would otherwise unwrap to a bare string.
            args    = [object[]]@(if ($null -ne $rawArgs) { $rawArgs })
            # Defined only when no program of that name exists (Register-DFToolAliases).
            ifFree  = [bool](Get-DFToolRecordProperty $alias.Value 'ifFree' $false)
        }
    }
    [pscustomobject]$normalized
}

function ConvertTo-DFRoleArgv {
    <#
    .SYNOPSIS
        A role block's argv field as a string array (a one-element array stays an array), or $null.
    .PARAMETER Block
        The raw role block.
    .PARAMETER Field
        The field name.
    #>
    param([pscustomobject]$Block, [string]$Field)
    $property = $Block.PSObject.Properties[$Field]
    if (-not $property -or $null -eq $property.Value) { return $null }
    , [string[]]@($property.Value)
}

function ConvertTo-DFTypedMap {
    <#
    .SYNOPSIS
        Normalizes a typed block to name -> { replaces; args }, or $null. A string is short for replaces.
    .PARAMETER Typed
        The block.
    #>
    param([AllowNull()][object]$Typed)
    if (-not $Typed) { return $null }
    $map = [ordered]@{}
    foreach ($entry in $Typed.PSObject.Properties) {
        $isText = $entry.Value -is [string]
        $map[$entry.Name] = [pscustomobject]@{
            replaces = if ($isText) { $entry.Value } else { [string](Get-DFToolRecordProperty $entry.Value 'replaces' '') }
            args     = [string[]]@(if (-not $isText) { Get-DFToolRecordProperty $entry.Value 'args' @() })
        }
    }
    [pscustomobject]$map
}

function ConvertTo-DFStartLine {
    <#
    .SYNOPSIS
        Normalizes start, the line that starts a tool in a profile without DotForge, to a list of { line; ifFile }.
    .PARAMETER RawStart
        A line, or a list of such objects.
    #>
    param($RawStart)
    , [object[]]@(foreach ($entry in @($RawStart | Where-Object { $_ })) {
            if ($entry -is [string]) { [pscustomobject]@{ line = $entry; ifFile = '' } }
            else { [pscustomobject]@{ line = [string](Get-DFToolRecordProperty $entry 'line' ''); ifFile = [string](Get-DFToolRecordProperty $entry 'ifFile' '') } }
        })
}

function ConvertTo-DFRoleMap {
    <#
    .SYNOPSIS
        Normalizes a tool's roles, reading the legacy v1 role string as a priority-0 membership.
    .PARAMETER Tool
        See the synopsis.
    #>
    param([pscustomobject]$Tool)

    $roles = [ordered]@{}
    $rawRoles = Get-DFToolRecordProperty $Tool 'roles' $null
    if ($rawRoles) {
        foreach ($role in $rawRoles.PSObject.Properties) {
            $roles[$role.Name] = [pscustomobject]@{
                priority = [int](Get-DFToolRecordProperty $role.Value 'priority' 0)
                optIn    = [bool](Get-DFToolRecordProperty $role.Value 'optIn' $false)
                aliases  = ConvertTo-DFAliasMap (Get-DFToolRecordProperty $role.Value 'aliases' $null)
                env      = Get-DFToolRecordProperty $role.Value 'env' $null
                flags    = ConvertTo-DFRoleFlags (Get-DFToolRecordProperty $role.Value 'flags' $null)
                # Folder sources for Alt+C (directory-jump), read with Get-DFRoleDeclaration.
                directories   = ConvertTo-DFRoleArgv $role.Value 'directories'
                directoriesScored = [bool](Get-DFToolRecordProperty $role.Value 'directoriesScored' $false)
                enter         = Get-DFToolRecordProperty $role.Value 'enter' $null
                directoryScan = ConvertTo-DFRoleArgv $role.Value 'directoryScan'
                # Git's settings for a role only your config fills (commit-signing), written by Setup/DFSetupGitRole.ps1.
                gitConfig = Get-DFToolRecordProperty $role.Value 'gitConfig' $null
                key      = Get-DFToolRecordProperty $role.Value 'key' $null
                notes    = [string[]]@(Get-DFToolRecordProperty $role.Value 'notes' @())
                typed    = ConvertTo-DFTypedMap (Get-DFToolRecordProperty $role.Value 'typed' $null)
                # How a multiplexer lists, opens and ends its sessions, read by Shared/DFToolSession.ps1.
                sessions = Get-DFToolRecordProperty $role.Value 'sessions' $null
                start    = ConvertTo-DFStartLine (Get-DFToolRecordProperty $role.Value 'start' $null)
                legacy   = $false
            }
        }
    }

    # Role v1 declared a single "role" string; read it as a priority-0 membership.
    # legacy marks it so registration keeps v1 behavior: no hook expected, and a
    # loser's top-level aliases that the role reserves are left out.
    $legacyRole = Get-DFToolRecordProperty $Tool 'role' $null
    if ($legacyRole -and -not $roles.Contains($legacyRole)) {
        $roles[$legacyRole] = [pscustomobject]@{ priority = 0; optIn = $false; aliases = $null; env = $null; flags = $null; directories = $null; directoriesScored = $false; enter = $null; directoryScan = $null; gitConfig = $null; key = $null; notes = [string[]]@(); typed = $null; sessions = $null; start = [object[]]@(); legacy = $true }
    }

    [pscustomobject]$roles
}

function ConvertTo-DFPickerBlock {
    <#
    .SYNOPSIS
        Normalizes declarative pickers (one object or a list) to a list; null and "custom" pass through.
    .PARAMETER RawPicker
        See the synopsis.
    #>
    param($RawPicker)

    if ($null -eq $RawPicker -or $RawPicker -is [string]) { return $RawPicker }
    # The comma keeps a one-element list from unrolling into its element.
    , [object[]]@(foreach ($picker in @($RawPicker)) { ConvertTo-DFPickerEntry $picker })
}

function ConvertTo-DFPickerEntry {
    <#
    .SYNOPSIS
        Normalizes one declarative picker object: every field exists, with its default.
    .PARAMETER RawPicker
        See the synopsis.
    #>
    param($RawPicker)

    if ($RawPicker -isnot [pscustomobject]) { return $RawPicker }

    [pscustomobject]@{
        function          = Get-DFToolRecordProperty $RawPicker 'function' $null
        alias             = Get-DFToolRecordProperty $RawPicker 'alias' $null
        list              = Get-DFToolRecordProperty $RawPicker 'list' $null
        list_accepts_path = [bool](Get-DFToolRecordProperty $RawPicker 'list_accepts_path' $false)
        preview           = Get-DFToolRecordProperty $RawPicker 'preview' ''
        preview_plain     = Get-DFToolRecordProperty $RawPicker 'preview_plain' ''
        preview_window    = Get-DFToolRecordProperty $RawPicker 'preview_window' 'right:60%'
        ansi              = [bool](Get-DFToolRecordProperty $RawPicker 'ansi' $false)
        header            = Get-DFToolRecordProperty $RawPicker 'header' ''
        action            = Get-DFToolRecordProperty $RawPicker 'action' $null
        parse             = Get-DFToolRecordProperty $RawPicker 'parse' $null
    }
}

function ConvertTo-DFSetupBlock {
    <#
    .SYNOPSIS
        Normalizes a tool record's setup block.
    .PARAMETER RawSetup
        See the synopsis.
    #>
    param($RawSetup)

    if (-not $RawSetup) { return $null }
    # $null when not declared, [] when the script changes nothing. Read directly: a helper would unroll [].
    $changes = $null
    if ($RawSetup.PSObject.Properties['changes']) { $changes = [string[]]@($RawSetup.changes) }

    $gitConfig = $null
    if ($RawSetup.PSObject.Properties['gitConfig']) {
        $settings = [ordered]@{}
        foreach ($p in $RawSetup.gitConfig.PSObject.Properties) {
            $isObject = $p.Value -is [pscustomobject]
            $settings[$p.Name] = [pscustomobject]@{
                value = if ($isObject) { "$(Get-DFToolRecordProperty $p.Value 'value' '')" } else { "$($p.Value)" }
                same  = [string[]]@(if ($isObject) { Get-DFToolRecordProperty $p.Value 'same' @() })
            }
        }
        $gitConfig = [pscustomobject]$settings
    }

    [pscustomobject]@{
        seed    = Get-DFToolRecordProperty $RawSetup 'seed' $null
        deploy  = Get-DFToolRecordProperty $RawSetup 'deploy' $null
        deployText = "$(Get-DFToolRecordProperty $RawSetup 'deployText' '')"
        notes   = @(Get-DFToolRecordProperty $RawSetup 'notes' @())
        gitConfig = $gitConfig
        service = Get-DFToolRecordProperty $RawSetup 'service' $null
        changes = $changes
        installChanges = [string[]]@(Get-DFToolRecordProperty $RawSetup 'installChanges' @())
        usedBy = [object[]]@(foreach ($use in @(Get-DFToolRecordProperty $RawSetup 'usedBy' @())) {
            [pscustomobject]@{ git = "$(Get-DFToolRecordProperty $use 'git' '')"; file = "$(Get-DFToolRecordProperty $use 'file' '')"; match = [string[]]@(Get-DFToolRecordProperty $use 'match' @()) }
        })
        downloads = Get-DFToolRecordProperty $RawSetup 'downloads' $null
    }
}

function ConvertTo-DFInstallsBlock {
    <#
    .SYNOPSIS
        Normalizes a package manager's installs blocks into a list (one object or several).
    .PARAMETER RawInstalls
        See the synopsis.
    #>
    param($RawInstalls)

    if ($null -eq $RawInstalls) { return $null }

    # A package manager's installs blocks (install spec section 1): one object,
    # or a list when it installs from several sources (uv: PyPI tools and Python).
    $normalized = [object[]]@(foreach ($block in @($RawInstalls)) {
        $feeds = Get-DFToolRecordProperty $block 'feeds' $null
        if ($feeds) {
            $feeds = [pscustomobject]@{
                list = [string[]]@(Get-DFToolRecordProperty $feeds 'list' @())
                add  = [string[]]@(Get-DFToolRecordProperty $feeds 'add' @())
                id   = Get-DFToolRecordProperty $feeds 'id' '{feed}/{id}'
            }
        }
        $install = Get-DFToolRecordProperty $block 'install' $null
        [pscustomobject]@{
            from       = Get-DFToolRecordProperty $block 'from' $null
            install    = $(if ($null -ne $install) { [string[]]@($install) })
            update     = ConvertTo-DFManagerOperation (Get-DFToolRecordProperty $block 'update' $null)
            remove     = ConvertTo-DFManagerOperation (Get-DFToolRecordProperty $block 'remove' $null)
            list       = Get-DFToolRecordProperty $block 'list' $null
            outdated   = Get-DFToolRecordProperty $block 'outdated' $null
            function   = Get-DFToolRecordProperty $block 'function' $null
            args       = Get-DFToolRecordProperty $block 'args' $null
            batch      = [bool](Get-DFToolRecordProperty $block 'batch' $false)
            elevate    = [bool](Get-DFToolRecordProperty $block 'elevate' $false)
            reactivate = [bool](Get-DFToolRecordProperty $block 'reactivate' $false)
            # What it installs is only found once it has loaded, so the record notes that (Get-DFToolNeed).
            foundAfterLoad = [bool](Get-DFToolRecordProperty $block 'foundAfterLoad' $false)
            # The folders it puts programs in, for one that is here already (Get-DFFoundManager).
            putsIn         = [string[]]@(Get-DFToolRecordProperty $block 'putsIn' @())
            offPath        = [bool](Get-DFToolRecordProperty $block 'offPath' $false)
            # What it puts on PATH only starts the program, and can't be followed to it: the record doesn't note where the program is.
            launchers  = [bool](Get-DFToolRecordProperty $block 'launchers' $false)
            # The exit code that means: done, but Windows has to restart.
            restartCode = Get-DFToolRecordProperty $block 'restartCode' $null
            exitCodes  = Get-DFToolRecordProperty $block 'exitCodes' $null   # exit code -> what it means
            retry      = Get-DFToolRecordProperty $block 'retry' $null   # { exitCode, update, remove }: another way when the first can't find the package
            feeds      = $feeds
        }
    })
    Write-Output -NoEnumerate $normalized
}

function ConvertTo-DFManagerOperation {
    <#
    .SYNOPSIS
        Normalizes an installs block's update or remove: $null, an argv (string[]), or { function; args }.
    .PARAMETER RawOperation
        See the synopsis.
    #>
    param($RawOperation)
    if ($null -eq $RawOperation) { return $null }
    if ($RawOperation -is [array]) { return ,[string[]]@($RawOperation) }
    [pscustomobject]@{
        function = Get-DFToolRecordProperty $RawOperation 'function' $null
        args     = Get-DFToolRecordProperty $RawOperation 'args' $null
    }
}

function ConvertTo-DFInstallBlock {
    <#
    .SYNOPSIS
        Normalizes a tool record's install block: prefer (its preferred sources) and avoid (source -> why it's bad for this tool).
    .DESCRIPTION
        Always returns the block, empty when the record has none, so install.prefer and install.avoid read without checks.
    .PARAMETER RawInstall
        See the synopsis.
    #>
    param($RawInstall)

    if (-not $RawInstall) { return [pscustomobject]@{ prefer = [string[]]@(); avoid = [pscustomobject]@{} } }
    $avoid = Get-DFToolRecordProperty $RawInstall 'avoid' $null
    [pscustomobject]@{
        prefer = [string[]]@(Get-DFToolRecordProperty $RawInstall 'prefer' @())
        avoid  = if ($avoid -is [pscustomobject]) { $avoid } else { [pscustomobject]@{} }
    }
}

function ConvertTo-DFThemeBlock {
    <#
    .SYNOPSIS
        Normalizes a tool's theme block: every field present, valid a string array, map defaulting to the legacy top-level themeMap.
    .PARAMETER RawTheme
        The parsed theme object, or $null.
    .PARAMETER LegacyMap
        The tool's top-level themeMap, or $null.
    .OUTPUTS
        PSCustomObject, or $null when there is no theme block.
    #>
    [CmdletBinding()]
    param([AllowNull()][object]$RawTheme, [AllowNull()][object]$LegacyMap)
    if ($null -eq $RawTheme) { return $null }
    [pscustomobject]@{
        key      = Get-DFToolRecordProperty $RawTheme 'key' $null
        default  = Get-DFToolRecordProperty $RawTheme 'default' $null
        map      = Get-DFToolRecordProperty $RawTheme 'map' $LegacyMap
        files    = Get-DFToolRecordProperty $RawTheme 'files' $null
        valid    = [string[]]@(Get-DFToolRecordProperty $RawTheme 'valid' @())
        fallback = Get-DFToolRecordProperty $RawTheme 'fallback' $null
        env      = Get-DFToolRecordProperty $RawTheme 'env' $null
        command  = Get-DFToolRecordProperty $RawTheme 'command' $null
        apply    = Get-DFToolRecordProperty $RawTheme 'apply' $null
    }
}

function ConvertTo-DFWrapperBlock {
    <#
    .SYNOPSIS
        Normalizes a tool's wrapper block: args becomes a list of { ifFile; unlessFile; unlessArg; args } groups, custom a boolean.
    .PARAMETER RawWrapper
        The parsed wrapper object, or $null.
    .OUTPUTS
        PSCustomObject, or $null when there is no wrapper block.
    #>
    [CmdletBinding()]
    param([AllowNull()][object]$RawWrapper)
    if ($null -eq $RawWrapper) { return $null }
    $groups = foreach ($entry in @($RawWrapper.PSObject.Properties['args']?.Value)) {
        if ($null -eq $entry) { continue }
        if ($entry -is [string]) { [pscustomobject]@{ ifFile = $null; unlessFile = $null; unlessArg = [string[]]@(); args = [string[]]@($entry) }; continue }
        [pscustomobject]@{
            ifFile     = Get-DFToolRecordProperty $entry 'ifFile' $null
            unlessFile = Get-DFToolRecordProperty $entry 'unlessFile' $null
            unlessArg  = [string[]]@($entry.PSObject.Properties['unlessArg']?.Value | Where-Object { $_ })
            args       = [string[]]@($entry.PSObject.Properties['args']?.Value)
        }
    }
    [pscustomobject]@{ args = [object[]]@($groups); custom = [bool](Get-DFToolRecordProperty $RawWrapper 'custom' $false) }
}

function ConvertTo-DFCommandSwitch {
    <#
    .SYNOPSIS
        Normalizes a tool's commandSwitch: the arguments that make its program list its commands and turn them on and off.
    .PARAMETER Value
        The parsed block, or $null.
    .OUTPUTS
        pscustomobject: status; on; off (each string[]), or $null.
    #>
    [CmdletBinding()]
    param([AllowNull()][object]$Value)
    if (-not $Value) { return $null }
    [pscustomobject]@{ status = [string[]]@($Value.status); on = [string[]]@($Value.on); off = [string[]]@($Value.off) }
}

function ConvertTo-DFDesktopPathBlock {
    <#
    .SYNOPSIS
        Normalizes a tool's desktopPath list into { path; commands } entries, commands a string[] (empty when omitted).
    .PARAMETER RawEntries
        The parsed desktopPath list, or $null.
    .OUTPUTS
        PSCustomObject[]. Empty when there are no entries.
    #>
    [CmdletBinding()]
    param([AllowNull()][object]$RawEntries)
    foreach ($entry in @($RawEntries)) {
        if ($null -eq $entry) { continue }
        [pscustomobject]@{
            path     = [string]$entry.PSObject.Properties['path']?.Value
            commands = [string[]]@($entry.PSObject.Properties['commands']?.Value | Where-Object { $_ })
        }
    }
}

function ConvertTo-DFVerifyBlock {
    <#
    .SYNOPSIS
        Normalizes a tool's verify list into { path; message; finish } entries, finish { tool; source } or $null.
    .PARAMETER RawChecks
        The parsed verify list, or $null.
    .OUTPUTS
        PSCustomObject[]. Empty when there are no checks.
    #>
    [CmdletBinding()]
    param([AllowNull()][object]$RawChecks)
    foreach ($check in @($RawChecks)) {
        if ($null -eq $check) { continue }
        $finish = $check.PSObject.Properties['finish']?.Value
        [pscustomobject]@{
            path    = [string]$check.PSObject.Properties['path']?.Value
            message = [string]$check.PSObject.Properties['message']?.Value
            finish  = if ($finish) { [pscustomobject]@{ tool = [string]$finish.tool; source = [string]$finish.source } }
        }
    }
}

function ConvertTo-DFToolRecord {
    <#
    .SYNOPSIS
        Returns a tool record (parsed Tools/<name>.json) with every known field
        present and defaulted, so callers can use plain property access.
    .DESCRIPTION
        The boundary between the loosely shaped JSON a tool author writes and
        the record the rest of DotForge reads. Every known top-level field
        exists on the result; absent ones get their default:

            type 'exe', description '', tags @(), after @(), requires @(), prewarm $true,
            nerdFont $null ('required': the tool only draws icons, so it isn't loaded while icons are off),
            packages / xdg / env / aliases / picker / themeMap / theme / wrapper /
            settings / setup $null, roles an empty object, executableExclude @(),
            desktop @() (variable names), desktopPath @() (each { path; commands }),
            programFolders @() (path templates), notBeside @() (file names), appAlias $null, installerOnly $false,
            commandSwitch $null ({ status; on; off }, each string[]),
            typed $null (name -> { replaces; args }),
            start @() (each { line; ifFile }: what starts it in a profile without DotForge; also in a role, for its winner),
            verify @() (each { path; message; finish }, finish { tool; source } or $null),
            folder / source $null (the loader sets them: where the JSON was
            read from, and 'builtin' or 'user')

        theme, when present, has key, default, map (falling back to the legacy
        top-level themeMap), files, valid (string[]), fallback, env, command and apply.

        wrapper, when present, has args (a list of { ifFile; args } groups; a
        plain string is its own group) and custom.

        roles is an object keyed by role name; each value is { priority
        (default 0); optIn (default $false); aliases (same shape as top-level
        aliases, or $null); env; legacy }. An opt-in member is considered only
        when $DFConfig.Defaults selects it for that role. A legacy "role": "x"
        string becomes roles.x with priority 0 and legacy $true.

        Nested shapes are normalized too: xdg always has method, vars, dirs,
        instructions and compliance; setup, when present, has seed (an object
        mapping destination path template to a file under Tools/, or $null), deploy
        (the same, for files DotForge keeps up to date; a source may be a folder), notes
        and changes (what its setup script changes: string[], or $null) and
        downloads (what it downloads: { what, unless }, or $null);
        installs, when present, is a list of blocks (a single object in the
        JSON becomes a one-block list), each with from, install (string[] or
        $null), function, args, batch, elevate, reactivate,
        foundAfterLoad, offPath and launchers ($false by default), putsIn
        (string[], empty by default) and feeds ($null, or { list; add; id = '{feed}/{id}' }); install, when
        present, has prefer (string[]); each alias is
        { command; args[] } with a missing args meaning none; an object picker
        has every field, with preview '', preview_plain '' (the preview used
        while icons are off), preview_window 'right:60%',
        header '', ansi and list_accepts_path $false. A non-object picker (the
        "custom" marker) is kept as is, and so is the free-form settings
        object, whose shape each tool's companion owns. Unknown fields are
        kept. Reading any known field of the result is safe under
        Set-StrictMode -Version Latest.

        Validation (required fields, allowed values) is Test-DFToolSchema's
        job and happens before this.
    .PARAMETER Tool
        The parsed JSON object.
    .OUTPUTS
        PSCustomObject. A new object; the input is not modified.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory, Position = 0)][pscustomobject]$Tool)

    $xdg = ConvertTo-DFXdgBlock (Get-DFToolRecordProperty $Tool 'xdg' $null)
    $aliases = ConvertTo-DFAliasMap (Get-DFToolRecordProperty $Tool 'aliases' $null)
    $roles = ConvertTo-DFRoleMap $Tool
    $picker = ConvertTo-DFPickerBlock (Get-DFToolRecordProperty $Tool 'picker' $null)
    $setup = ConvertTo-DFSetupBlock (Get-DFToolRecordProperty $Tool 'setup' $null)
    $installs = ConvertTo-DFInstallsBlock (Get-DFToolRecordProperty $Tool 'installs' $null)
    $install = ConvertTo-DFInstallBlock (Get-DFToolRecordProperty $Tool 'install' $null)

    $record = [ordered]@{
        name              = $Tool.name
        executable        = $Tool.executable
        type              = Get-DFToolRecordProperty $Tool 'type' 'exe'
        description       = Get-DFToolRecordProperty $Tool 'description' ''
        tags              = [object[]]@(Get-DFToolRecordProperty $Tool 'tags' @())
        packages          = Get-DFToolRecordProperty $Tool 'packages' $null
        xdg               = $xdg
        env               = Get-DFToolRecordProperty $Tool 'env' $null
        desktop           = [string[]]@(Get-DFToolRecordProperty $Tool 'desktop' @())
        desktopPath       = [object[]]@(ConvertTo-DFDesktopPathBlock (Get-DFToolRecordProperty $Tool 'desktopPath' $null))
        programFolders    = [string[]]@(Get-DFToolRecordProperty $Tool 'programFolders' @())
        notBeside         = [string[]]@(Get-DFToolRecordProperty $Tool 'notBeside' @())
        start             = ConvertTo-DFStartLine (Get-DFToolRecordProperty $Tool 'start' $null)
        appAlias          = ConvertTo-DFAppAlias (Get-DFToolRecordProperty $Tool 'appAlias' $null)
        installerOnly     = [bool](Get-DFToolRecordProperty $Tool 'installerOnly' $false)
        typed             = ConvertTo-DFTypedMap (Get-DFToolRecordProperty $Tool 'typed' $null)
        commandSwitch     = ConvertTo-DFCommandSwitch (Get-DFToolRecordProperty $Tool 'commandSwitch' $null)
        verify            = [object[]]@(ConvertTo-DFVerifyBlock (Get-DFToolRecordProperty $Tool 'verify' $null))
        aliases           = $aliases
        picker            = $picker
        after             = [object[]]@(Get-DFToolRecordProperty $Tool 'after' @())
        requires          = [object[]]@(Get-DFToolRecordProperty $Tool 'requires' @())
        roles             = $roles
        themeMap          = Get-DFToolRecordProperty $Tool 'themeMap' $null
        theme             = ConvertTo-DFThemeBlock (Get-DFToolRecordProperty $Tool 'theme' $null) (Get-DFToolRecordProperty $Tool 'themeMap' $null)
        wrapper           = ConvertTo-DFWrapperBlock (Get-DFToolRecordProperty $Tool 'wrapper' $null)
        settings          = Get-DFToolRecordProperty $Tool 'settings' $null
        executableExclude = [object[]]@(Get-DFToolRecordProperty $Tool 'executableExclude' @())
        prewarm           = [bool](Get-DFToolRecordProperty $Tool 'prewarm' $true)
        nerdFont          = Get-DFToolRecordProperty $Tool 'nerdFont' $null
        setup             = $setup
        banner            = ConvertTo-DFBannerField (Get-DFToolRecordProperty $Tool 'banner' $null)
        installs          = $installs
        install           = $install
        # Set by the loader (Read-DFToolRecordFile) from where the JSON was read, never by the JSON.
        folder            = $null
        source            = $null
    }

    # Keep fields DotForge doesn't model, so tool authors can carry extra data.
    foreach ($property in $Tool.PSObject.Properties) {
        if (-not $record.Contains($property.Name) -and $property.Name -ne 'role') {
            $record[$property.Name] = $property.Value
        }
    }
    [pscustomobject]$record
}

function ConvertTo-DFRoleFlags {
    <#
    .SYNOPSIS
        Normalizes a role block's flags: word -> array of arguments and groups ($null when absent).
    .PARAMETER Flags
        The parsed flags object.
    .OUTPUTS
        PSCustomObject, or $null.
    #>
    [CmdletBinding()]
    param([AllowNull()][object]$Flags)
    if ($Flags -isnot [pscustomobject]) { return $null }
    $map = [ordered]@{}
    # An item is an argument, or a { ifFile, unlessFile, args } group (Resolve-DFRoleFlagGroup).
    foreach ($p in $Flags.PSObject.Properties) { $map[$p.Name] = @($p.Value | ForEach-Object { if ($_ -is [string]) { [string]$_ } elseif ($_ -is [pscustomobject]) { $_ } else { [string]$_ } }) }
    [pscustomobject]$map
}

# ---- Shared/Invoke-DFBoundedProcess.ps1
#Requires -Version 7.2

function Invoke-DFBoundedProcess {
    <#
    .SYNOPSIS
        Runs an executable with a time limit and returns its output lines and exit code.
    .DESCRIPTION
        For outside programs that can hang (winget waiting on a source update or
        a stuck network call). Standard output is captured and split into lines
        the way PowerShell splits a native command's output; standard error is
        discarded unless -IncludeStandardError is set. A process still running after -TimeoutSeconds is killed with
        its child processes, and the call throws, naming the command.
        Output is decoded with [Console]::OutputEncoding, as `& exe` would.
    .PARAMETER FilePath
        The executable's full path.
    .PARAMETER ArgumentList
        Arguments, each passed as one argument (no quoting needed).
    .PARAMETER TimeoutSeconds
        How long to wait before killing the process.
    .PARAMETER IncludeStandardError
        Include standard error lines after the standard output lines. The
        original interleaving of the two streams is not preserved.
    .OUTPUTS
        pscustomobject: Lines (string[]), ExitCode (int).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$FilePath,
        [string[]]$ArgumentList = @(),
        [Parameter(Mandatory)][ValidateRange(1, 3600)][int]$TimeoutSeconds,
        [switch]$IncludeStandardError
    )
    $startInfo = [System.Diagnostics.ProcessStartInfo]::new($FilePath)
    foreach ($argument in $ArgumentList) { $startInfo.ArgumentList.Add($argument) }
    $startInfo.UseShellExecute = $false
    $startInfo.CreateNoWindow = $true
    $startInfo.RedirectStandardInput = $true
    $startInfo.RedirectStandardOutput = $true
    $startInfo.RedirectStandardError = $true
    $startInfo.StandardOutputEncoding = [Console]::OutputEncoding
    $startInfo.StandardErrorEncoding = [Console]::OutputEncoding

    $process = [System.Diagnostics.Process]::Start($startInfo)
    try {
        $process.StandardInput.Close()
        # Read both streams asynchronously: a full, unread pipe would block the child.
        $stdout = $process.StandardOutput.ReadToEndAsync()
        $stderr = $process.StandardError.ReadToEndAsync()
        if (-not $process.WaitForExit($TimeoutSeconds * 1000)) {
            try { $process.Kill($true) } catch { Write-Verbose "DotForge: couldn't kill '$FilePath': $($_.Exception.Message)" }
            $command = (@([System.IO.Path]::GetFileName($FilePath)) + $ArgumentList) -join ' '
            throw "DotForge: '$command' did not finish within $TimeoutSeconds s and was stopped."
        }
        $process.WaitForExit()   # lets the redirected streams drain
        $text = $stdout.GetAwaiter().GetResult()
        $lines = @($text -split '\r?\n')
        if ($lines.Count -and $lines[-1] -eq '') { $lines = @($lines | Select-Object -SkipLast 1) }
        if ($IncludeStandardError) {
            $errorText = $stderr.GetAwaiter().GetResult()
            $errorLines = @($errorText -split '\r?\n')
            if ($errorLines.Count -and $errorLines[-1] -eq '') { $errorLines = @($errorLines | Select-Object -SkipLast 1) }
            $lines = @($lines) + @($errorLines)
        }
        [pscustomobject]@{ Lines = [string[]]$lines; ExitCode = $process.ExitCode }
    } finally {
        $process.Dispose()
    }
}

# ---- Shared/Invoke-DFFzf.ps1
#Requires -Version 7.2

function Invoke-DFFzf {
    <#
    .SYNOPSIS
        Thin wrapper around fzf (or the picker named in $Env:Picker).
        Exists as a separate function so tests can mock it without spawning fzf.
        Set $Env:Picker = 'skim' (or any fzf-compatible picker) to override the default.
    .PARAMETER InputItems
        Items to pipe into the picker.
    .PARAMETER FzfArgs
        Arguments array forwarded to the picker.
    #>
    [CmdletBinding()]
    param(
        [string[]]$InputItems,
        [string[]]$FzfArgs
    )

    [string] $picker = if ($Env:Picker) { $Env:Picker } else { 'fzf' }
    if (-not (Get-Command $picker -ErrorAction Ignore)) {
        Write-Error "DotForge: '$picker' is not on PATH. Install fzf or set `$Env:Picker to your picker's executable name." -ErrorAction Stop
    }
    $InputItems | & $picker @FzfArgs
}

# ---- Shared/Invoke-DFPagerExe.ps1
#Requires -Version 7.2

function Invoke-DFPagerExe {
    <#
    .SYNOPSIS
        Thin wrapper around an external pager command.
        Exists as a separate function so tests can mock it without spawning a real pager.
    .PARAMETER Lines
        Lines of text to pipe into the pager.
    .PARAMETER Pager
        The pager command string (e.g. 'less', 'less -R', 'bat --paging=always').
        A double-quoted program path may come first (a path with spaces).
        Quoted arguments (e.g. --theme "Dracula") are not supported; use
        --key=value form instead (e.g. --theme=Dracula).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string[]]$Lines,
        [Parameter(Mandatory)][string]$Pager
    )
    # A leading double-quoted program path (what ${DF_TOOL_EXE} produces for a
    # path with spaces) is the program; the rest splits on whitespace.
    if ($Pager -match '^\s*"([^"]+)"\s*(.*)$') {
        $program = $Matches[1]
        $rest    = $Matches[2]
    } else {
        $parts   = $Pager.Trim() -split '\s+', 2
        $program = $parts[0]
        $rest    = if ($parts.Count -gt 1) { $parts[1] } else { '' }
    }
    # A double-quoted argument stays whole (DotForge quotes a path with a space, such as
    # ov's --config); single quotes aren't understood.
    if ($rest -match "\x27") {
        Write-Warning "DotForge: Single-quoted arguments in `$Env:Pager are not supported. Use double quotes or --key=value form (e.g. bat --theme=Dracula)."
    }
    [string[]] $pagerArgs = @([regex]::Matches($rest, '"([^"]*)"|(\S+)') | ForEach-Object {
        if ($_.Groups[1].Success) { $_.Groups[1].Value } else { $_.Groups[2].Value }
    })
    $Lines | & $program @pagerArgs
}

# ---- Shared/Rename-DFOldCopy.ps1
#Requires -Version 7.2

function Rename-DFOldCopy {
    <#
    .SYNOPSIS
        Moves a moved tool's old config out of the tool's way by renaming it next to where it was.
    .DESCRIPTION
        Renames it to <name>.dotforge-moved, or <name>.dotforge-moved-2, -3, ...
        when an earlier copy holds that name. Nothing is deleted and no window
        opens: the user deletes the renamed copy when satisfied. The rename
        fails cleanly when anything inside is in use.
    .PARAMETER Path
        The old location.
    .OUTPUTS
        System.String: the renamed copy's path. Throws when the rename fails.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Path)
    $copy = Get-DFOldCopyPath -Path $Path
    Rename-Item -LiteralPath $Path -NewName (Split-Path $copy -Leaf) -ErrorAction Stop
    $copy
}

function Get-DFOldCopyPath {
    <#
    .SYNOPSIS
        The first free name Rename-DFOldCopy would give a path.
    .PARAMETER Path
        The old location.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Path)
    $copy = "$Path.dotforge-moved"
    for ($n = 2; Test-Path -LiteralPath $copy; $n++) { $copy = "$Path.dotforge-moved-$n" }
    $copy
}

# ---- Shared/Test-DFOutputPiped.ps1
#Requires -Version 7.2

function Test-DFOutputPiped {
    <#
    .SYNOPSIS
        Reports whether a function's output is being piped or redirected rather than
        going straight to an interactive terminal.
    .DESCRIPTION
        Returns $true when either of the following holds for the supplied caller
        invocation:
          * the caller is not the last element of its pipeline
            (PipelinePosition -lt PipelineLength) — e.g. `Get-DFEnv | Where-Object`; or
          * the process's stdout is redirected ([Console]::IsOutputRedirected) —
            e.g. `Get-DFEnv > out.txt` or piping to an external program.

        Display helpers use this to suppress ANSI color when their output is being
        consumed by another command, so downstream string matching and captured
        files stay free of escape sequences. It exists as a private wrapper so tests
        can mock the decision without manipulating the real pipeline or stdout.
    .PARAMETER Invocation
        The caller's $MyInvocation. The pipeline position/length are read from this
        object, so it must be the caller's own invocation, not this function's.
    .EXAMPLE
        if (-not (Test-DFOutputPiped -Invocation $MyInvocation)) { <emit color> }
        Colorizes only when output is bound for an interactive terminal.
    .OUTPUTS
        System.Boolean — $true when output is piped or redirected.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)]
        [System.Management.Automation.InvocationInfo]$Invocation
    )
    ($Invocation.PipelinePosition -lt $Invocation.PipelineLength) -or
        [Console]::IsOutputRedirected
}

function Test-DFColorOutput {
    <#
    .SYNOPSIS
        Decides whether a display command should emit ANSI color.
    .DESCRIPTION
        Color is used only when $Env:NO_COLOR is unset, the host supports
        virtual-terminal sequences, and (when -Invocation is given) the
        caller's output isn't being piped or redirected. The one place every
        colorizing command makes this decision.
    .PARAMETER Invocation
        The caller's $MyInvocation, to also turn color off when output is piped.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([System.Management.Automation.InvocationInfo]$Invocation)
    if ($Env:NO_COLOR -or -not $Host.UI.SupportsVirtualTerminal) { return $false }
    -not ($Invocation -and (Test-DFOutputPiped -Invocation $Invocation))
}

function Get-DFAnsiPalette {
    <#
    .SYNOPSIS
        Returns DotForge's ANSI styles, or empty strings for every style when color is off.
    .DESCRIPTION
        Formatters interpolate these unconditionally, so plain output needs no
        separate code path. Title is bold cyan, Accent bold yellow, Faint dim
        (it adapts to the terminal's theme), Green green, Reset resets.
    .PARAMETER Color
        Whether to return real escape sequences (usually Test-DFColorOutput).
    .OUTPUTS
        System.Collections.Hashtable.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param([Parameter(Mandatory)][bool]$Color)
    if (-not $Color) { return @{ Title = ''; Accent = ''; Faint = ''; Green = ''; Reset = '' } }
    @{ Title = "`e[1;36m"; Accent = "`e[1;33m"; Faint = "`e[2m"; Green = "`e[32m"; Reset = "`e[0m" }
}

# ---- Shared/Test-DFToolSchema.ps1
#Requires -Version 7.2

# Helper: safely read a property from a PSCustomObject without throwing under StrictMode
function Get-DFSchemaProperty ([PSCustomObject]$obj, [string]$key) {
    <#
    .SYNOPSIS
        StrictMode-safe property read: $obj.<key>, or $null when $obj or the property is absent.
    .PARAMETER obj
        The object to read from; may be $null.
    .PARAMETER key
        The property name.
    #>
    if ($null -eq $obj) { return $null }
    $p = $obj.PSObject.Properties[$key]
    if ($p) { return $p.Value } else { return $null }
}

function Get-DFCoreFieldSchemaError ([PSCustomObject]$Tool) {
    <#
    .SYNOPSIS
        Schema errors in the required fields, type, xdg.method and executableExclude.
    #>
    # Required fields
    if (-not (Get-DFSchemaProperty $Tool 'name'))       { "Missing required field: name" }
    if (-not (Get-DFSchemaProperty $Tool 'executable')) { "Missing required field: executable" }

    # type valid values
    $validToolTypes = @('exe', 'module')
    $toolType = Get-DFSchemaProperty $Tool 'type'
    if ($toolType -and $toolType -notin $validToolTypes) {
        "Invalid type '$toolType'. Valid: $($validToolTypes -join ', ')"
    }

    # xdg.method valid values
    $validMethods = @('default', 'env', 'wrapper', 'manual')
    $xdgMethod = Get-DFSchemaProperty (Get-DFSchemaProperty $Tool 'xdg') 'method'
    if ($xdgMethod -and $xdgMethod -notin $validMethods) {
        "Invalid xdg.method '$xdgMethod'. Valid: $($validMethods -join ', ')$(if ($xdgMethod -eq 'config') { ". Seed a default config file with setup.seed instead" })"
    }

    # executableExclude: glob patterns of install locations to skip.
    # Read the property directly: returning it through Get-DFSchemaProperty would unroll a
    # one-element array into a bare string and fail the array check.
    $exclude = $Tool.PSObject.Properties['executableExclude']?.Value
    if ($null -ne $exclude -and ($exclude -isnot [array] -or @($exclude | Where-Object { $_ -isnot [string] }).Count)) {
        'executableExclude must be an array of strings'
    }
}

function Get-DFPackagesSchemaError ([PSCustomObject]$Tool) {
    <#
    .SYNOPSIS
        Schema errors in packages, and the replaced scoopBucket field.
    #>
    # packages: source -> an id, or { id, feed: { name, url } } for a third-party feed.
    $pk = Get-DFSchemaProperty $Tool 'packages'
    if ($pk -is [pscustomobject]) {
        foreach ($p in $pk.PSObject.Properties) {
            $v = $p.Value
            $feed = if ($v -is [pscustomobject]) { Get-DFSchemaProperty $v 'feed' }
            $ok = ($v -is [string]) -or ($v -is [pscustomobject] -and (Get-DFSchemaProperty $v 'id') -is [string] -and (Get-DFSchemaProperty $v 'id') -and
                  ($null -eq $feed -or ((Get-DFSchemaProperty $feed 'name') -and (Get-DFSchemaProperty $feed 'url'))))
            if (-not $ok) { "packages.$($p.Name) must be an id, or { id, feed: { name, url } }" }
            if ($v -is [pscustomobject]) {
                $options = $v.PSObject.Properties['options']?.Value
                if ($null -ne $options -and ($options -isnot [array] -or @($options | Where-Object { $_ -isnot [string] -or -not $_ }).Count)) { "packages.$($p.Name).options must be a list of arguments" }
                $note = $v.PSObject.Properties['note']?.Value
                if ($null -ne $note -and ($note -isnot [string] -or -not $note)) { "packages.$($p.Name).note must be text" }
                $unless = @($v.PSObject.Properties['unless']?.Value | Where-Object { $null -ne $_ })
                if (@($unless | Where-Object { $_ -isnot [pscustomobject] -or (Get-DFSchemaProperty $_ 'path') -isnot [string] -or (Get-DFSchemaProperty $_ 'reason') -isnot [string] }).Count) { "packages.$($p.Name).unless must be { path, reason }, or a list of them" }
                $onlyNamed = $v.PSObject.Properties['onlyNamed']?.Value
                if ($null -ne $onlyNamed -and $onlyNamed -isnot [bool]) { "packages.$($p.Name).onlyNamed must be true or false" }
                $with = $v.PSObject.Properties['with']?.Value
                if ($null -ne $with -and ($with -isnot [array] -or @($with | Where-Object { $_ -isnot [string] -or -not $_ }).Count)) { "packages.$($p.Name).with must be a list of tools" }
                $overlaps = $v.PSObject.Properties['overlaps']?.Value
                if ($null -ne $overlaps -and ($overlaps -isnot [array] -or @($overlaps | Where-Object { $_ -isnot [string] -or -not $_ }).Count)) { "packages.$($p.Name).overlaps must be a list of package ids" }
            }
            if ($v -is [pscustomobject]) { Get-DFPackageInstallFieldError -Package $v -Path "packages.$($p.Name)" }
        }
    }
    if ($Tool.PSObject.Properties['scoopBucket']) {
        'scoopBucket was replaced: put { id, feed: { name, url } } in packages.scoop'
    }
}

function Get-DFRolesSchemaError ([PSCustomObject]$Tool) {
    <#
    .SYNOPSIS
        Schema errors in the shape of roles (a role block's aliases and env are checked separately).
    #>
    # roles: an object keyed by role name; priority is an integer and optIn is a boolean when present.
    $roles = Get-DFSchemaProperty $Tool 'roles'
    if ($null -ne $roles) {
        if ($roles -isnot [pscustomobject]) {
            'roles must be an object keyed by role name'
        } else {
            foreach ($r in $roles.PSObject.Properties) {
                $priority = Get-DFSchemaProperty $r.Value 'priority'
                if ($null -ne $priority -and $priority -isnot [int] -and $priority -isnot [long]) {
                    "roles.$($r.Name).priority must be an integer"
                }
                $optIn = Get-DFSchemaProperty $r.Value 'optIn'
                if ($null -ne $optIn -and $optIn -isnot [bool]) {
                    "roles.$($r.Name).optIn must be a boolean"
                }
                # Folder sources for Alt+C (directory-jump): argv lists and a command name.
                foreach ($field in 'directories', 'directoryScan') {
                    $present = $r.Value.PSObject.Properties[$field]
                    if (-not $present) { continue }
                    $argv = $present.Value
                    # (An empty array would make "$null -ne $argv" false, so presence is checked instead.)
                    if (($argv -isnot [System.Collections.IList] -or -not @($argv).Count -or
                            @($argv | Where-Object { $_ -isnot [string] -or -not $_ }).Count)) {
                        "roles.$($r.Name).$field must be a non-empty array of strings"
                    }
                }
                $scored = $r.Value.PSObject.Properties['directoriesScored']
                if ($scored -and $scored.Value -isnot [bool]) {
                    "roles.$($r.Name).directoriesScored must be a boolean"
                }
                $enter = $r.Value.PSObject.Properties['enter']
                if ($enter -and ($enter.Value -isnot [string] -or -not $enter.Value)) {
                    "roles.$($r.Name).enter must be a non-empty string"
                }
                Get-DFStartSchemaError -Block $r.Value -Path "roles.$($r.Name).start"
                Get-DFGitRoleSchemaError -Block $r.Value -Path "roles.$($r.Name)"
                Get-DFSessionSchemaError -Block $r.Value -Path "roles.$($r.Name)"
            }
        }
    }
}

function Get-DFStartSchemaError ([object]$Block, [string]$Path) {
    <#
    .SYNOPSIS
        Schema errors in start: the line that starts a tool in a PowerShell profile without DotForge, for the whole tool or for a role's winner.
    #>
    $present = $Block.PSObject.Properties['start']
    if (-not $present) { return }
    $start = $present.Value
    if ($start -is [string]) { if (-not $start.Trim() -or $start -match '[\r\n]') { "$Path must be one line of PowerShell" }; return }
    if ($start -isnot [array] -or -not $start.Count) { return "$Path must be one line of PowerShell, or a list of { line, ifFile }" }
    foreach ($entry in $start) {
        $line = if ($entry -is [pscustomobject]) { $entry.PSObject.Properties['line']?.Value }
        $file = if ($entry -is [pscustomobject]) { $entry.PSObject.Properties['ifFile']?.Value }
        if ($line -isnot [string] -or -not $line.Trim() -or $line -match '[\r\n]') { "${Path}: each entry needs a line, one line of PowerShell"; continue }
        if ($null -ne $file -and "$file" -cnotmatch '^\$\{XDG_[A-Z]+_HOME\}/') { "$Path.ifFile must be a path starting with `${XDG_..._HOME}" }
        if ($line.Contains('{file}') -and -not $file) { "${Path}: {file} needs ifFile" }
    }
}

function Get-DFSessionSchemaError ([object]$Block, [string]$Path) {
    <#
    .SYNOPSIS
        Schema errors in a role block's sessions: how a multiplexer lists, opens and ends its sessions.
    #>
    $sessions = Get-DFSchemaProperty $Block 'sessions'
    if ($null -eq $sessions) { return }
    if ($sessions -isnot [pscustomobject]) { return "$Path.sessions must be an object" }
    foreach ($field in 'list', 'open', 'stop', 'create', 'switch', 'forget') {
        $argv = $sessions.PSObject.Properties[$field]?.Value
        if ($null -eq $argv -and $field -notin 'list', 'open', 'stop') { continue }
        if ($argv -isnot [array] -or -not $argv.Count -or @($argv | Where-Object { $_ -isnot [string] }).Count) { "$Path.sessions.$field must be a non-empty array of strings"; continue }
        if ($field -ne 'list' -and -not @($argv | Where-Object { $_.Contains('{name}') }).Count) { "$Path.sessions.$field must contain {name}" }
    }
    if ([bool]$sessions.PSObject.Properties['create'] -ne [bool]$sessions.PSObject.Properties['switch']) { "$Path.sessions needs both create and switch, or neither" }
    if ($sessions.PSObject.Properties['inside']?.Value -isnot [pscustomobject]) { "$Path.sessions.inside must map a variable to a regular expression" }
    $groups = try { [regex]::new("$($sessions.PSObject.Properties['match']?.Value)").GetGroupNames() } catch { @() }
    if ('name' -cnotin $groups) { "$Path.sessions.match must be a regular expression with a group named name" }
}

function Get-DFGitRoleSchemaError ([object]$Block, [string]$Path) {
    <#
    .SYNOPSIS
        Schema errors in a role block's git settings: gitConfig, key and notes.
    #>
    $git = Get-DFSchemaProperty $Block 'gitConfig'
    if ($null -ne $git -and $git -isnot [pscustomobject]) { "$Path.gitConfig must be an object keyed by git setting" }
    elseif ($null -ne $git) {
        foreach ($setting in $git.PSObject.Properties) {
            $value = $setting.Value
            $ok = ($value -is [string] -and $value) -or ($value -is [array] -and $value.Count -and -not @($value | Where-Object { $_ -isnot [string] -or -not $_ }).Count) -or
                ($value -is [pscustomobject] -and (Get-DFSchemaProperty $value 'value') -is [string] -and (Get-DFSchemaProperty $value 'default') -is [bool])
            if (-not $ok) { "$Path.gitConfig.$($setting.Name) must be a value, a list of programs, or { value, default }" }
        }
        if ('${KEY}' -in @($git.PSObject.Properties.Value) -and $null -eq (Get-DFSchemaProperty $Block 'key')) { "$Path.key must say what kind of key `${KEY} is" }
    }
    $key = Get-DFSchemaProperty $Block 'key'
    if ($null -ne $key -and ($key -isnot [pscustomobject] -or (Get-DFSchemaProperty $key 'is') -isnot [string])) { "$Path.key must be an object that says what the key is (is)" }
    $notes = $Block.PSObject.Properties['notes']?.Value
    if ($null -ne $notes -and ($notes -isnot [array] -or @($notes | Where-Object { $_ -isnot [string] -or -not $_ }).Count)) { "$Path.notes must be a list of texts" }
}

function Get-DFPackageInstallFieldError ([pscustomobject]$Package, [string]$Path) {
    <#
    .SYNOPSIS
        Schema errors in a package object's install fields (the script source's): installed and remove are path templates rooted at ${HOME} or an XDG folder, never climbing out with '..'; update is an argv or "self".
    #>
    $rooted = { param($t) $t -is [string] -and $t -match '^\$\{(HOME|XDG_[A-Z]+_HOME)\}/' -and $t -notmatch '(^|[\\/])\.\.([\\/]|$)' }
    $installed = $Package.PSObject.Properties['installed']?.Value
    if ($null -ne $installed -and -not (& $rooted $installed)) { "$Path.installed must be a path under `${HOME} or an `${XDG_*} folder" }
    $remove = $Package.PSObject.Properties['remove']?.Value
    if ($null -ne $remove -and @($remove | Where-Object { -not (& $rooted $_) }).Count) { "$Path.remove must list paths under `${HOME} or an `${XDG_*} folder, without .." }
    $update = $Package.PSObject.Properties['update']?.Value
    if ($null -ne $update -and $update -ne 'self' -and ($update -isnot [array] -or @($update | Where-Object { $_ -isnot [string] }).Count)) {
        "$Path.update must be a command (a list of strings) or `"self`""
    }
}

function Get-DFAliasesSchemaError ($aliases, [string]$path) {
    <#
    .SYNOPSIS
        Schema errors in an aliases block; -path names it in the messages.
    #>
    # aliases (top level and in role blocks): name -> { command: string; args: [string]; ifFree: bool }
    if ($null -eq $aliases) { return }
    if ($aliases -isnot [pscustomobject]) { "$path must be an object keyed by alias name"; return }
    foreach ($a in $aliases.PSObject.Properties) {
        if ($a.Value -isnot [pscustomobject] -or (Get-DFSchemaProperty $a.Value 'command') -isnot [string] -or -not (Get-DFSchemaProperty $a.Value 'command')) {
            "$path.$($a.Name) must be an object with a string command"; continue
        }
        $args_ = $a.Value.PSObject.Properties['args']?.Value
        if ($null -ne $args_ -and @($args_ | Where-Object { $_ -isnot [string] }).Count) {
            "$path.$($a.Name).args must be strings"
        }
        $ifFree = $a.Value.PSObject.Properties['ifFree']?.Value
        if ($null -ne $ifFree -and $ifFree -isnot [bool]) { "$path.$($a.Name).ifFree must be true or false" }
    }
}

function Get-DFMapSchemaError ($map, [string]$path, [switch]$StringsOnly) {
    <#
    .SYNOPSIS
        Schema errors in an env or themeMap block; -path names it in the messages.
    #>
    # env and themeMap: name -> plain value
    if ($null -eq $map) { return }
    if ($map -isnot [pscustomobject]) { "$path must be an object"; return }
    foreach ($p in $map.PSObject.Properties) {
        $v = $p.Value
        $ok = if ($StringsOnly) { $v -is [string] } else { $v -is [string] -or $v -is [int] -or $v -is [long] -or $v -is [double] -or $v -is [bool] }
        if (-not $ok) { "$path.$($p.Name) must be a $(if ($StringsOnly) { 'string' } else { 'string, number or boolean' })" }
    }
}

function Get-DFThemeSchemaError ([PSCustomObject]$Tool) {
    <#
    .SYNOPSIS
        Schema errors in theme: key names a *Theme config key; default, files, fallback and command are strings; valid is strings; map and env map names to strings.
    #>
    $theme = Get-DFSchemaProperty $Tool 'theme'
    if ($null -eq $theme) { return }
    if ($theme -isnot [pscustomobject]) { return 'theme must be an object' }
    $key = Get-DFSchemaProperty $theme 'key'
    if ($key -isnot [string] -or $key -cnotmatch '^[A-Z][A-Za-z0-9]*Theme$') { "theme.key must name the tool's config key, e.g. 'BatTheme'" }
    foreach ($field in 'default', 'files', 'fallback', 'command', 'apply') {
        $v = $theme.PSObject.Properties[$field]?.Value   # read directly: a helper would unroll ["x"]
        if ($null -ne $v -and ($v -isnot [string] -or -not $v)) { "theme.$field must be a non-empty string" }
    }
    $valid = $theme.PSObject.Properties['valid']?.Value   # read directly: a helper would unroll ["x"]
    if ($null -ne $valid -and ($valid -isnot [array] -or @($valid | Where-Object { $_ -isnot [string] }).Count)) { 'theme.valid must be an array of strings' }
    $v = Get-DFSchemaProperty $theme 'map'; if ($null -ne $v) { Get-DFMapSchemaError $v 'theme.map' -StringsOnly }
    $v = Get-DFSchemaProperty $theme 'env'; if ($null -ne $v) { Get-DFMapSchemaError $v 'theme.env' -StringsOnly }
}

function Get-DFWrapperSchemaError ([PSCustomObject]$Tool) {
    <#
    .SYNOPSIS
        Schema errors in wrapper: args is an array of strings and { ifFile?, unlessFile?, unlessArg?, args } groups; {theme} needs a theme that always has a value.
    #>
    $wrapper = Get-DFSchemaProperty $Tool 'wrapper'
    if ($null -eq $wrapper) { return }
    if ($wrapper -isnot [pscustomobject]) { return 'wrapper must be an object' }
    $custom = Get-DFSchemaProperty $wrapper 'custom'
    if ($null -ne $custom -and $custom -isnot [bool]) { 'wrapper.custom must be true or false' }
    $entries = $wrapper.PSObject.Properties['args']?.Value   # read directly: a helper would unroll ["x"]
    if ($entries -isnot [array]) { return 'wrapper.args must be an array' }
    $usesTheme = $false
    for ($n = 0; $n -lt $entries.Count; $n++) {
        $entry = $entries[$n]
        if ($entry -is [string]) { if ($entry.Contains('{theme}')) { $usesTheme = $true }; continue }
        $inner = if ($entry -is [pscustomobject]) { $entry.PSObject.Properties['args']?.Value }
        # Assigned directly: an if-expression would unroll a one-element unlessArg array.
        $ifFile = $entry.PSObject.Properties['ifFile']?.Value
        $unlessFile = $entry.PSObject.Properties['unlessFile']?.Value
        $unlessArg = $entry.PSObject.Properties['unlessArg']?.Value
        $badCondition = ($null -ne $ifFile -and ($ifFile -isnot [string] -or -not $ifFile)) -or
            ($null -ne $unlessFile -and ($unlessFile -isnot [string] -or -not $unlessFile)) -or
            ($null -ne $unlessArg -and ($unlessArg -isnot [array] -or @($unlessArg | Where-Object { $_ -isnot [string] -or -not $_ }).Count))
        $noCondition = $null -eq $ifFile -and $null -eq $unlessFile -and $null -eq $unlessArg
        if ($badCondition -or $noCondition -or $inner -isnot [array] -or @($inner | Where-Object { $_ -isnot [string] }).Count) {
            "wrapper.args[$n] must be a string or { ifFile?, unlessFile?, unlessArg?: [strings], args: [strings] } with at least one condition"; continue
        }
        if (@($inner | Where-Object { $_.Contains('{theme}') }).Count) { $usesTheme = $true }
    }
    if (-not $usesTheme) { return }
    $theme = Get-DFSchemaProperty $Tool 'theme'
    if ($null -eq $theme) { return 'wrapper.args uses {theme}, but the tool has no theme block' }
    $canReject = (Get-DFSchemaProperty $theme 'files') -or $theme.PSObject.Properties['valid']
    if ($canReject -and -not (Get-DFSchemaProperty $theme 'fallback')) {
        'wrapper.args uses {theme}, so theme needs a fallback (valid or files can reject a name)'
    }
}

function Get-DFAliasAndMapSchemaError ([PSCustomObject]$Tool) {
    <#
    .SYNOPSIS
        Schema errors in aliases, env and themeMap, at the top level and in role blocks.
    #>
    $roles = Get-DFSchemaProperty $Tool 'roles'
    # Startup cost matters (this runs for every tool on every shell start), so the
    # checkers are only invoked when there is something to check.
    $v = Get-DFSchemaProperty $Tool 'aliases';  if ($null -ne $v -and ($v -isnot [pscustomobject] -or @($v.PSObject.Properties).Count)) { Get-DFAliasesSchemaError $v 'aliases' }
    $v = Get-DFSchemaProperty $Tool 'env';      if ($null -ne $v) { Get-DFMapSchemaError $v 'env' }
    # Read directly: a function's return would unwrap a one-name list into a string.
    $v = $Tool.PSObject.Properties['desktop']?.Value; if ($null -ne $v) { Get-DFDesktopSchemaError $Tool $v }
    $v = $Tool.PSObject.Properties['desktopPath']?.Value; if ($null -ne $v) { Get-DFDesktopPathSchemaError $Tool $v }
    $v = $Tool.PSObject.Properties['programFolders']?.Value; if ($null -ne $v) { Get-DFProgramFoldersSchemaError $v }
    $v = $Tool.PSObject.Properties['notBeside']?.Value; if ($null -ne $v -and -not (Test-DFFileNameList $v)) { 'notBeside must be a list of file names' }
    $v = $Tool.PSObject.Properties['appAlias']?.Value; if ($null -ne $v) { Get-DFAppAliasSchemaError $v }
    $v = $Tool.PSObject.Properties['installerOnly']?.Value; if ($null -ne $v -and $v -isnot [bool]) { 'installerOnly must be true or false' }
    $v = $Tool.PSObject.Properties['typed']?.Value; if ($null -ne $v) { Get-DFTypedSchemaError $v 'typed' }
    $v = $Tool.PSObject.Properties['commandSwitch']?.Value
    if ($null -ne $v -and @('status', 'on', 'off' | Where-Object { $part = $v.PSObject.Properties[$_]?.Value; -not $part -or $part -isnot [array] -or @($part | Where-Object { $_ -isnot [string] }).Count }).Count) { 'commandSwitch needs status, on and off, each a list of arguments' }
    $v = $Tool.PSObject.Properties['verify']?.Value; if ($null -ne $v) { Get-DFVerifySchemaError $v }
    $v = Get-DFSchemaProperty $Tool 'themeMap'; if ($null -ne $v) { Get-DFMapSchemaError $v 'themeMap' -StringsOnly }
    if ($roles -is [pscustomobject]) {
        foreach ($r in $roles.PSObject.Properties) {
            $v = Get-DFSchemaProperty $r.Value 'aliases'; if ($null -ne $v) { Get-DFAliasesSchemaError $v "roles.$($r.Name).aliases" }
            $v = Get-DFSchemaProperty $r.Value 'env';     if ($null -ne $v) { Get-DFMapSchemaError $v "roles.$($r.Name).env" }
            $v = Get-DFSchemaProperty $r.Value 'typed';   if ($null -ne $v) { Get-DFTypedSchemaError $v "roles.$($r.Name).typed" }
            $v = Get-DFSchemaProperty $r.Value 'flags'
            if ($null -ne $v -and ($v -isnot [pscustomobject] -or @($v.PSObject.Properties | Where-Object {
                    $_.Value -isnot [array] -or @($_.Value | Where-Object { -not (Test-DFRoleFlagItem $_) }).Count }).Count)) {
                "roles.$($r.Name).flags must map words to arrays of strings or { ifFile, unlessFile, args } groups"
            }
        }
    }
}

function Get-DFTypedSchemaError ([object]$Typed, [string]$Path) {
    <#
    .SYNOPSIS
        Schema errors in a typed block: command name -> the PowerShell command it replaces, or { replaces, args }.
    #>
    $bad = $Typed -isnot [pscustomobject] -or @($Typed.PSObject.Properties | Where-Object {
        $value = $_.Value
        if ($_.Name -notmatch '^[\w-]+$') { return $true }
        if ($value -is [string]) { return $false }
        if ($value -isnot [pscustomobject]) { return $true }
        $list = $value.PSObject.Properties['args']
        $replaces = $value.PSObject.Properties['replaces']
        ($replaces -and $replaces.Value -isnot [string]) -or ($list -and ($list.Value -isnot [array] -or @($list.Value | Where-Object { $_ -isnot [string] }).Count))
    }).Count
    if ($bad) { "$Path must map command names to the PowerShell command each replaces, or to { replaces, args }" }
}

function Get-DFDesktopSchemaError ([PSCustomObject]$Tool, $Desktop) {
    <#
    .SYNOPSIS
        Schema errors in desktop: a list of variables the record defines in xdg.vars or env.
    #>
    if ($Desktop -isnot [array] -or @($Desktop | Where-Object { $_ -isnot [string] -or -not $_ }).Count) {
        return 'desktop must be a list of variable names'
    }
    $defined = @(foreach ($block in (Get-DFSchemaProperty (Get-DFSchemaProperty $Tool 'xdg') 'vars'), (Get-DFSchemaProperty $Tool 'env')) {
        if ($block -is [pscustomobject]) { $block.PSObject.Properties.Name }
    })
    if (@($Desktop | Where-Object { $_ -ieq 'Path' })) { return "desktop can't name Path; use desktopPath" }
    $bad = @($Desktop | Where-Object { $_ -cnotin $defined })
    if ($bad) { "desktop names variables the record doesn't define in xdg.vars or env: $($bad -join ', ')" }
}

function Get-DFDesktopPathSchemaError ([PSCustomObject]$Tool, $Entries) {
    <#
    .SYNOPSIS
        Schema errors in desktopPath: a list of { path, commands } objects.
    .DESCRIPTION
        A path starts with a token Expand-DFXdgPath expands (${XDG_CONFIG_HOME},
        ${XDG_DATA_HOME}, ${XDG_STATE_HOME} or ${XDG_CACHE_HOME}) or is a full
        path: a relative folder could be added to the user Path but never
        found there again to remove.
    .PARAMETER Tool
        The parsed tool record.
    .PARAMETER Entries
        The desktopPath value.
    .OUTPUTS
        String. The error message, or nothing.
    #>
    $message = 'desktopPath must be a list of { path, commands } objects (path a string; commands an optional list of names)'
    if ($Entries -isnot [array]) { return $message }
    foreach ($entry in $Entries) {
        $path = $entry -is [pscustomobject] ? $entry.PSObject.Properties['path']?.Value : $null
        if ($path -isnot [string] -or -not $path) { return $message }
        $commands = $entry.PSObject.Properties['commands']?.Value
        if ($null -ne $commands -and ($commands -isnot [array] -or @($commands | Where-Object { $_ -isnot [string] -or -not $_ }).Count)) { return $message }
    }
    $relative = @($Entries.path | Where-Object { $_ -cnotmatch '^\$\{XDG_(CONFIG|DATA|STATE|CACHE)_HOME\}([\\/]|$)' -and -not [IO.Path]::IsPathFullyQualified($_) })
    if ($relative) {
        'desktopPath path must start with ${XDG_CONFIG_HOME}, ${XDG_DATA_HOME}, ${XDG_STATE_HOME} or ${XDG_CACHE_HOME}, or be a full path: ' + ($relative -join ', ')
    }
}

function Get-DFProgramFoldersSchemaError ($Folders) {
    <#
    .SYNOPSIS
        Schema errors in programFolders: a list of folders that start with a root Expand-DFNativePath knows.
    #>
    if ($Folders -isnot [array] -or @($Folders | Where-Object { $_ -isnot [string] -or $_ -cnotmatch '^\$\{(PROGRAMFILES|HOME|APPDATA|LOCALAPPDATA|SCOOP)\}/' }).Count) {
        'programFolders must be a list of folders that start with ${PROGRAMFILES}, ${HOME}, ${APPDATA}, ${LOCALAPPDATA} or ${SCOOP}'
    }
}

function Get-DFVerifySchemaError ($Checks) {
    <#
    .SYNOPSIS
        Schema errors in verify: a list of { path, message, finish? }, finish { tool, source }.
    .PARAMETER Checks
        The verify value.
    .OUTPUTS
        String. The error message, or nothing.
    #>
    $message = 'verify must be a list of { path, message, finish? } objects (strings; finish is { tool, source })'
    if ($Checks -isnot [array]) { return $message }
    foreach ($check in $Checks) {
        if ($check -isnot [pscustomobject]) { return $message }
        foreach ($field in 'path', 'message') { $v = $check.PSObject.Properties[$field]?.Value; if ($v -isnot [string] -or -not $v) { return $message } }
        $finish = $check.PSObject.Properties['finish']?.Value
        if ($null -eq $finish) { continue }
        foreach ($field in 'tool', 'source') { $v = $finish.PSObject.Properties[$field]?.Value; if ($v -isnot [string] -or -not $v) { return $message } }
    }
    $relative = @($Checks.path | Where-Object { $_ -cnotmatch '^\$\{XDG_(CONFIG|DATA|STATE|CACHE)_HOME\}([\\/]|$)' -and -not [IO.Path]::IsPathFullyQualified($_) })
    if ($relative) { 'verify path must start with ${XDG_CONFIG_HOME}, ${XDG_DATA_HOME}, ${XDG_STATE_HOME} or ${XDG_CACHE_HOME}, or be a full path: ' + ($relative -join ', ') }
}

function Get-DFOrderingSchemaError ([PSCustomObject]$Tool) {
    <#
    .SYNOPSIS
        Schema errors in after, and the replaced dependsOn field.
    #>
    if ($Tool.PSObject.Properties['dependsOn']) {
        'dependsOn was replaced: use after (ordering only) or requires (the tool cannot work without it)'
    }
    $after = $Tool.PSObject.Properties['after']?.Value   # read directly: a helper would unroll ["x"]
    if ($null -ne $after -and ($after -isnot [array] -or @($after | Where-Object { $_ -isnot [string] -or -not (ConvertFrom-DFToolReference -Reference $_) }).Count)) {
        'after must be an array of tool names or role:<role> entries'
    }
}

function Get-DFSetupSchemaError ([PSCustomObject]$Tool) {
    <#
    .SYNOPSIS
        Schema errors in setup, setup.seed, setup.deploy, setup.deployText, setup.notes, setup.gitConfig, setup.service, setup.changes, setup.installChanges, setup.usedBy and setup.downloads.
    #>
    $setup = $Tool.PSObject.Properties['setup']?.Value
    if ($null -ne $setup) {
        $seed = $setup.PSObject.Properties['seed']?.Value
        if ($setup -isnot [pscustomobject]) {
            'setup must be an object'
        } elseif ($null -ne $seed -and ($seed -isnot [pscustomobject] -or @($seed.PSObject.Properties | Where-Object { $_.Value -isnot [string] -or -not $_.Value }).Count)) {
            'setup.seed must map destination paths to files under Tools/'
        }
        $deploy = if ($setup -is [pscustomobject]) { $setup.PSObject.Properties['deploy']?.Value }
        if ($null -ne $deploy -and ($deploy -isnot [pscustomobject] -or @($deploy.PSObject.Properties | Where-Object {
                $_.Value -isnot [string] -or -not $_.Value -or $_.Name -cnotmatch '^\$\{(XDG_(CONFIG|DATA|STATE|CACHE)_HOME|EXECUTABLE_DIR)\}[\\/]' }).Count)) {
            'setup.deploy must map paths starting with ${XDG_..._HOME} or ${EXECUTABLE_DIR} to files or folders under Tools/'
        }
        $service = if ($setup -is [pscustomobject]) { $setup.PSObject.Properties['service']?.Value }
        if ($null -ne $service -and ((Get-DFSchemaProperty $service 'name') -isnot [string] -or (Get-DFSchemaProperty $service 'text') -isnot [string])) {
            'setup.service must be { name, text }: the Windows service, and what starting it means'
        }
        $deployText = if ($setup -is [pscustomobject]) { $setup.PSObject.Properties['deployText']?.Value }
        if ($null -ne $deployText -and ($deployText -isnot [string] -or -not $deployText.Contains('{name}') -or -not $deploy)) {
            'setup.deployText must be a text with {name} in it, next to setup.deploy: what each deployed file is'
        }
        # Assigned directly: an if-statement's output would unroll a one-note array.
        $notes = $null
        if ($setup -is [pscustomobject]) { $notes = $setup.PSObject.Properties['notes']?.Value }
        if ($null -ne $notes) {
            $bad = $notes -isnot [array] -or @($notes | Where-Object {
                $note = $_
                $note -isnot [pscustomobject] -or -not ($note.PSObject.Properties['text']?.Value -is [string]) -or -not $note.text -or
                @('ifFile', 'unlessFile' | Where-Object { $null -ne $note.PSObject.Properties[$_]?.Value -and $note.$_ -isnot [string] }).Count
            }).Count
            if ($bad) { 'setup.notes must be an array of { text, ifFile?, unlessFile? } objects with string values' }
        }
        $git = if ($setup -is [pscustomobject]) { $setup.PSObject.Properties['gitConfig']?.Value }
        if ($null -ne $git) {
            $name = '^[A-Za-z][\w-]*(\..+)?\.[A-Za-z][\w-]*$'
            $bad = $git -isnot [pscustomobject] -or @($git.PSObject.Properties | Where-Object {
                $value = if ($_.Value -is [pscustomobject]) { Get-DFSchemaProperty $_.Value 'value' } else { $_.Value }
                $same = if ($_.Value -is [pscustomobject]) { Get-DFSchemaProperty $_.Value 'same' }
                $_.Name -notmatch $name -or $value -isnot [string] -or -not $value -or @($same | Where-Object { $null -ne $_ -and ($_ -isnot [string] -or $_ -notmatch $name) }).Count
            }).Count
            if ($bad) { 'setup.gitConfig must map git settings (section.name) to a value or { value, same? }, where same lists git''s other names for it' }
        }
        foreach ($field in 'changes', 'installChanges') {
            $changes = if ($setup -is [pscustomobject]) { $setup.PSObject.Properties[$field] }
            if ($changes -and ($changes.Value -isnot [array] -or @($changes.Value | Where-Object { $_ -isnot [string] -or -not $_ }).Count)) {
                "setup.$field must be an array of strings: what the setup script changes$(if ($field -eq 'changes') { ' ([] when it changes nothing)' } else { ' only when this run installs the tool' })"
            }
        }
        $usedBy = $null   # assigned directly, like notes
        if ($setup -is [pscustomobject]) { $usedBy = $setup.PSObject.Properties['usedBy']?.Value }
        if ($null -ne $usedBy) {
            $bad = $usedBy -isnot [array] -or @($usedBy | Where-Object {
                $git = Get-DFSchemaProperty $_ 'git'; $file = Get-DFSchemaProperty $_ 'file'; $match = Get-DFSchemaProperty $_ 'match'
                [bool]$git -eq [bool]$file -or ($git -and $git -notmatch '^[A-Za-z][\w-]*(\..+)?\.[A-Za-z][\w-]*$') -or
                ($file -and $file -cnotmatch '^\$\{(XDG_(CONFIG|DATA|STATE|CACHE)_HOME|EXECUTABLE_DIR)\}[\\/]') -or @($match | Where-Object { $null -ne $_ -and ($_ -isnot [string] -or -not $_) }).Count
            }).Count
            if ($bad) { 'setup.usedBy must be an array of { git, match? } or { file, match? }: a git setting, or a file starting with ${XDG_..._HOME} or ${EXECUTABLE_DIR}, and the texts in it that mean it uses what DotForge set up' }
        }
        $downloads = if ($setup -is [pscustomobject]) { $setup.PSObject.Properties['downloads']?.Value }
        if ($null -ne $downloads) {
            $what = Get-DFSchemaProperty $downloads 'what'
            $unless = Get-DFSchemaProperty $downloads 'unless'
            $vars = @((Get-DFSchemaProperty (Get-DFSchemaProperty $Tool 'xdg') 'vars')?.PSObject.Properties.Name)
            if ($what -isnot [string] -or -not $what -or $unless -isnot [string] -or $unless -cnotmatch '^\$\{(\w+)\}[\\/]?' -or $Matches[1] -notin $vars) {
                'setup.downloads must be { what, unless }: what the setup script downloads, and the file or folder that makes it unnecessary, starting with one of the tool''s xdg.vars ("${TOOL_HOME}/data")'
            }
        }
    }
}

function Get-DFActivationSchemaError ([PSCustomObject]$Tool) {
    <#
    .SYNOPSIS
        Schema errors in requires, prewarm and nerdFont.
    #>
    $requires = $Tool.PSObject.Properties['requires']?.Value   # read directly: a helper would unroll ["x"]
    if ($null -ne $requires -and ($requires -isnot [array] -or @($requires | Where-Object { $_ -isnot [string] -or -not (ConvertFrom-DFToolReference -Reference $_) }).Count)) {
        'requires must be an array of tool names or role:<role> entries'
    }
    $prewarm = Get-DFSchemaProperty $Tool 'prewarm'
    if ($null -ne $prewarm -and $prewarm -isnot [bool]) { 'prewarm must be a boolean (true/false, not a string)' }
    $nerdFont = Get-DFSchemaProperty $Tool 'nerdFont'
    if ($null -ne $nerdFont -and $nerdFont -ne 'required') { "nerdFont must be ""required"" (the tool only draws icons), not '$nerdFont'" }
}

function Get-DFInstallsSchemaError ([PSCustomObject]$Tool) {
    <#
    .SYNOPSIS
        Schema errors in installs (one block or a list), install.prefer and install.avoid.
    #>
    # installs: a package manager's install recipe; install.prefer: this tool's preferred sources.
    $insRaw = $Tool.PSObject.Properties['installs']?.Value   # read directly: a helper would unroll [ ... ]
    if ($null -ne $insRaw) {
        $isList = $insRaw -is [array]
        $blocks = @($insRaw)
        for ($n = 0; $n -lt $blocks.Count; $n++) {
            $ins = $blocks[$n]
            $at = if ($isList) { "installs[$n]" } else { 'installs' }
            if ($ins -isnot [pscustomobject]) { "$at must be an object"; continue }
            if (-not ((Get-DFSchemaProperty $ins 'from') -is [string] -and (Get-DFSchemaProperty $ins 'from'))) { "$at.from must name the source this manager installs from" }
            $renamed = [bool]$ins.PSObject.Properties['command']
            if ($renamed) { "$at.command was renamed to $at.install" }
            $install = $ins.PSObject.Properties['install']?.Value   # read directly: a helper would unroll ["x"]
            $hasInstall = $null -ne $install
            $hasFn = $null -ne (Get-DFSchemaProperty $ins 'function')
            if ($hasInstall -eq $hasFn -and -not $renamed) { "$at needs exactly one of install or function" }
            if ($hasInstall -and $install -isnot [array]) { "$at.install must be an array (argv)" }
            foreach ($op in 'update', 'remove') {
                $value = $ins.PSObject.Properties[$op]?.Value
                if ($null -eq $value -or $value -is [array]) { continue }
                $isFunction = $value -is [pscustomobject] -and (Get-DFSchemaProperty $value 'function') -is [string]
                if (-not $isFunction) { "$at.$op must be an array (argv) or { function, args }" }
            }
            foreach ($op in 'list', 'outdated') {
                $value = $ins.PSObject.Properties[$op]?.Value
                if ($null -ne $value -and $value -isnot [string]) { "$at.$op must be a function name" }
            }
            $putsIn = $ins.PSObject.Properties['putsIn']?.Value   # read directly: a helper would unroll ["x"]
            if ($null -ne $putsIn -and ($putsIn -isnot [array] -or @($putsIn | Where-Object { $_ -isnot [string] -or $_ -notmatch '^(\$\{\w+\}|[A-Za-z]:)([\\/]|$)' }))) { "$at.putsIn must be a list of folders that start with a variable, such as `${CARGO_HOME}/bin" }
            $restart = Get-DFSchemaProperty $ins 'restartCode'
            if ($null -ne $restart -and $restart -isnot [int] -and $restart -isnot [long]) { "$at.restartCode must be an exit code (a number)" }
            $retry = Get-DFSchemaProperty $ins 'retry'
            if ($null -ne $retry) {
                $code = Get-DFSchemaProperty $retry 'exitCode'
                $commands = @('update', 'remove' | ForEach-Object { , ($retry.PSObject.Properties[$_]?.Value) } | Where-Object { $null -ne $_ })
                if (($code -isnot [int] -and $code -isnot [long]) -or -not $commands.Count -or @($commands | Where-Object { $_ -isnot [array] }).Count) { "$at.retry must have an exitCode (a number) and an update or remove command (argv)" }
            }
            $codes = Get-DFSchemaProperty $ins 'exitCodes'
            if ($null -ne $codes -and ($codes -isnot [pscustomobject] -or @($codes.PSObject.Properties | Where-Object { $_.Name -notmatch '^-?\d+$' -or $_.Value -isnot [string] }).Count)) { "$at.exitCodes must map exit codes to what they mean" }
        }
    }
    $inst = Get-DFSchemaProperty $Tool 'install'
    if ($null -ne $inst) {
        $have = @((Get-DFSchemaProperty $Tool 'packages')?.PSObject.Properties.Name)
        $prefer = @($inst.PSObject.Properties['prefer']?.Value)
        $bad = @($prefer | Where-Object { $_ -and $_ -notin $have })
        if ($bad) { "install.prefer names sources the tool has no package for: $($bad -join ', ')" }
        $avoid = $inst.PSObject.Properties['avoid']?.Value
        if ($null -ne $avoid -and $avoid -isnot [pscustomobject]) { 'install.avoid must be an object: source -> why it is bad for this tool' }
        elseif ($null -ne $avoid) {
            foreach ($entry in $avoid.PSObject.Properties) {
                if ($entry.Value -isnot [string] -or -not $entry.Value) { "install.avoid.$($entry.Name) must be a reason (text)" }
            }
            $avoided = @($avoid.PSObject.Properties | ForEach-Object { $_.Name })
            $bad = @($avoided | Where-Object { $_ -notin $have })
            if ($bad) { "install.avoid names sources the tool has no package for: $($bad -join ', ')" }
            $both = @($avoided | Where-Object { $_ -in $prefer })
            if ($both) { "install.prefer and install.avoid both name: $($both -join ', ')" }
        }
    }
}

function Get-DFPickerSchemaError ([PSCustomObject]$Tool) {
    <#
    .SYNOPSIS
        Schema errors in picker, including action and parse code that does not compile.
    #>
    # picker: null, "custom" (the companion defines its own), a declarative object, or a list of them.
    # Read directly: a function's output would unroll a one-element list into its object.
    $picker = $Tool.PSObject.Properties['picker']?.Value
    if ($null -eq $picker) { return }
    $shape = 'picker must be null, "custom", an object or a list of objects'
    if ($picker -is [string]) {
        if ($picker -ne 'custom') { "$shape (got ""$picker"")" }
        return
    }
    $isList = $picker -is [System.Collections.IList]
    if (-not $isList -and $picker -isnot [pscustomobject]) { return $shape }
    $entries = @($picker)
    for ($n = 0; $n -lt $entries.Count; $n++) {
        $prefix = if ($isList) { "picker[$n]" } else { 'picker' }
        if ($entries[$n] -isnot [pscustomobject]) { "$prefix must be an object"; continue }
        Get-DFPickerEntryError -Picker $entries[$n] -Prefix $prefix
    }
}

function Get-DFPickerEntryError ([PSCustomObject]$Picker, [string]$Prefix) {
    <#
    .SYNOPSIS
        Schema errors in one declarative picker, each starting with Prefix (picker or picker[n]).
    #>
    foreach ($req in 'function', 'list') {
        $v = Get-DFSchemaProperty $Picker $req
        if ($v -isnot [string] -or -not $v) { "$Prefix.$req is required (a string)" }
    }
    foreach ($b in 'ansi', 'list_accepts_path') {
        $v = Get-DFSchemaProperty $Picker $b
        if ($null -ne $v -and $v -isnot [bool]) { "$Prefix.$b must be a boolean (true/false, not a string)" }
    }
    # These become scriptblocks when the picker is built; catch a syntax error
    # here, at load, instead of when the profile runs.
    $action = Get-DFSchemaProperty $Picker 'action'
    if ($action -is [string] -and $action -and $action -ne 'output') {
        try { $null = [scriptblock]::Create('param($v) ' + $action.Replace('{}', '$v')) }
        catch { "$Prefix.action is not valid PowerShell: $($_.Exception.InnerException.Message ?? $_.Exception.Message)" }
    }
    $parse = Get-DFSchemaProperty $Picker 'parse'
    if ($parse -is [string] -and $parse) {
        try { $null = [scriptblock]::Create($parse) }
        catch { "$Prefix.parse is not valid PowerShell: $($_.Exception.InnerException.Message ?? $_.Exception.Message)" }
    }
}

function Get-DFBannerSchemaError ([PSCustomObject]$Tool) {
    <#
    .SYNOPSIS
        Schema errors in banner: a .banner.ps1 script, a boolean body, and placeholder names for fills.
    #>
    $banner = Get-DFSchemaProperty $Tool 'banner'
    if ($null -eq $banner) { return }
    if ($banner -isnot [pscustomobject]) { return 'banner must be an object' }
    $script = Get-DFSchemaProperty $banner 'script'
    if ($script -isnot [string] -or $script -notmatch '^[\w.-]+\.banner\.ps1$') { 'banner.script must name a <file>.banner.ps1 next to the record' }
    $body = Get-DFSchemaProperty $banner 'body'
    if ($null -ne $body -and $body -isnot [bool]) { 'banner.body must be true or false' }
    foreach ($fill in @(Get-DFSchemaProperty $banner 'fills')) {
        if ($null -ne $fill -and ($fill -isnot [string] -or $fill -notmatch '^[\w-]+$')) { "banner.fills entry '$fill' must be a placeholder name (letters, digits, _ or -)" }
    }
}

function Get-DFNativeSchemaError ([PSCustomObject]$Tool) {
    <#
    .SYNOPSIS
        Schema errors in xdg.native: each key names something DotForge relocates; move and block were retired (existing data is linked, never moved).
    #>
    $xdg = Get-DFSchemaProperty $Tool 'xdg'
    $native = Get-DFSchemaProperty $xdg 'native'
    if ($null -eq $native) { return }
    if ($native -isnot [pscustomobject]) { return 'xdg.native must be an object' }
    $vars = @(foreach ($block in Get-DFSchemaProperty $xdg 'vars') { if ($block) { $block.PSObject.Properties.Name } })
    $seeds = @(foreach ($block in Get-DFSchemaProperty (Get-DFSchemaProperty $Tool 'setup') 'seed') { if ($block) { $block.PSObject.Properties.Name } })
    foreach ($p in $native.PSObject.Properties) {
        if ($p.Name -cnotin $vars -and $p.Name -cnotin $seeds -and $p.Name -cnotmatch '^\$\{XDG_(CONFIG|DATA|STATE)_HOME\}') {
            "xdg.native key '$($p.Name)' must name an xdg.vars variable, a setup.seed target, or start with `${XDG_CONFIG_HOME}, `${XDG_DATA_HOME} or `${XDG_STATE_HOME}"
        }
        $entry = $p.Value
        if ($entry -is [pscustomobject]) {
            foreach ($retired in 'move', 'block') {
                if ($entry.PSObject.Properties[$retired]) { "xdg.native.$($p.Name).$retired was retired: DotForge links existing data instead of moving it" }
            }
            if (@(Get-DFSchemaProperty $entry 'paths' | Where-Object { $_ -isnot [string] })) { "xdg.native.$($p.Name).paths must be strings" }
            if (@(Get-DFSchemaProperty $entry 'ignore' | Where-Object { $null -ne $_ -and ($_ -isnot [string] -or $_ -match '[\\/]') })) { "xdg.native.$($p.Name).ignore must be file names, without a folder" }
            $setting = Get-DFSchemaProperty $entry 'setting'
            if ($null -ne $setting -and $setting -isnot [string]) { "xdg.native.$($p.Name).setting must name a settings field" }
        } elseif (@($entry | Where-Object { $_ -isnot [string] })) { "xdg.native.$($p.Name) must be a list of paths or an object" }
    }
}

function Get-DFWithoutSchemaError ([PSCustomObject]$Tool) {
    <#
    .SYNOPSIS
        Schema errors in xdg.without: how the program finds a file or folder when DotForge isn't there.
    #>
    $xdg = Get-DFSchemaProperty $Tool 'xdg'
    $without = Get-DFSchemaProperty $xdg 'without'
    if ($null -eq $without) { return }
    if ($without -isnot [pscustomobject]) { return 'xdg.without must be an object' }
    $vars = @(foreach ($block in Get-DFSchemaProperty $xdg 'vars') { if ($block) { $block.PSObject.Properties.Name } })
    foreach ($p in $without.PSObject.Properties) {
        $at = "xdg.without.$($p.Name)"
        if ($p.Name -cnotin $vars -and $p.Name -cnotmatch '^\$\{XDG_(CONFIG|DATA|STATE)_HOME\}[\\/]') { "xdg.without key '$($p.Name)' must name an xdg.vars variable, or start with `${XDG_CONFIG_HOME}, `${XDG_DATA_HOME} or `${XDG_STATE_HOME}" }
        $fields = @(if ($p.Value -is [pscustomobject]) { $p.Value.PSObject.Properties.Name })
        if (-not $fields -or @($fields | Where-Object { $_ -cnotin 'looks', 'variable', 'command', 'none' })) { "$at must be an object with looks, variable, command or none"; continue }
        $looks = $p.Value.PSObject.Properties['looks']?.Value
        if ($null -ne $looks -and ($looks -isnot [array] -or @($looks | Where-Object { $_ -isnot [string] -or $_ -cnotmatch '^\$\{(HOME|APPDATA|LOCALAPPDATA|XDG_(CONFIG|DATA|STATE)_HOME)\}[\\/]' }).Count)) { "$at.looks must be a list of paths that start with `${HOME}, `${APPDATA}, `${LOCALAPPDATA} or an XDG folder" }
        $variable = Get-DFSchemaProperty $p.Value 'variable'
        if ($null -ne $variable -and ($variable -isnot [string] -or $variable -notmatch '^\w+$')) { "$at.variable must be the name of a variable" }
        $command = Get-DFSchemaProperty $p.Value 'command'
        if ($null -ne $command -and ($command -isnot [string] -or -not $command.Contains('{path}'))) { "$at.command must be a PowerShell command with {path} in it" }
        $none = Get-DFSchemaProperty $p.Value 'none'
        if ($null -ne $none -and ($none -isnot [string] -or -not $none)) { "$at.none must say why nothing is needed" }
    }
}

function Get-DFFolderCheckSchemaError ([PSCustomObject]$Tool) {
    <#
    .SYNOPSIS
        Schema errors in xdg.folderCheck: how to ask the program which folder it uses.
    #>
    $xdg = Get-DFSchemaProperty $Tool 'xdg'
    $check = Get-DFSchemaProperty $xdg 'folderCheck'
    if ($null -eq $check) { return }
    if ($check -isnot [pscustomobject]) { return 'xdg.folderCheck must be an object' }
    $variable = Get-DFSchemaProperty $check 'variable'
    if ((Get-DFSchemaProperty $xdg 'method') -ne 'env' -or $variable -isnot [string] -or $variable -cnotin @((Get-DFSchemaProperty $xdg 'vars')?.PSObject.Properties.Name)) {
        'xdg.folderCheck.variable must name an xdg.vars variable'
    }
    $arguments = $check.PSObject.Properties['args']?.Value
    if ($arguments -isnot [array] -or @($arguments | Where-Object { $_ -isnot [string] })) { 'xdg.folderCheck.args must be a list of strings' }
    $match = Get-DFSchemaProperty $check 'match'
    $groups = try { [regex]::new("$match").GetGroupNames() } catch { @() }
    if ('folder' -cnotin $groups) { 'xdg.folderCheck.match must be a regular expression with a group named folder' }
    $beside = $check.PSObject.Properties['notBeside']?.Value
    if ($null -ne $beside -and -not (Test-DFFileNameList $beside)) { 'xdg.folderCheck.notBeside must be a list of file names' }
}

function Test-DFFileNameList ($Value, [string]$Pattern = '^[\w.-]+$') {
    <#
    .SYNOPSIS
        Whether a value is a list of plain file names, without folders.
    #>
    $Value -is [array] -and -not @($Value | Where-Object { $_ -isnot [string] -or $_ -notmatch $Pattern }).Count
}

function Get-DFAppAliasSchemaError ($Value) {
    <#
    .SYNOPSIS
        Schema errors in an appAlias block.
    #>
    $fields = @(if ($Value -is [pscustomobject]) { $Value.PSObject.Properties })
    # The name of a tool's own app can end in its version, so that one may have a * at the end.
    $pattern = @{ app = '^[\w.-]+\*?$'; placeholder = '^[\w.-]+$'; launcher = '^[\w.-]+$' }
    if (-not $fields -or @($fields | Where-Object { $_.Name -cnotin $pattern.Keys -or -not (Test-DFFileNameList $_.Value $pattern[$_.Name]) })) {
        'appAlias must be an object with app, placeholder or launcher, each a list of Windows app names'
    }
}

function Get-DFFieldTypoWarning ([PSCustomObject]$Tool) {
    <#
    .SYNOPSIS
        Warnings for field names that look like misspellings of known fields.
    #>
    $picker = Get-DFSchemaProperty $Tool 'picker'
    $roles = Get-DFSchemaProperty $Tool 'roles'

    # Typo warnings. Unknown fields are allowed (tool authors may carry extra
    # data), so only a name that looks like a misspelling of a known one warns.
    $known = @{
        ''     = 'name', 'executable', 'type', 'description', 'tags', 'packages', 'xdg', 'env', 'aliases',
                 'picker', 'after', 'roles', 'themeMap', 'settings', 'executableExclude',
                 'prewarm', 'role', 'requires', 'setup', 'installs', 'install', 'banner', 'theme', 'wrapper', 'nerdFont', 'desktop', 'desktopPath', 'programFolders', 'notBeside', 'appAlias', 'installerOnly', 'verify', 'typed', 'commandSwitch', 'start'
        picker = 'function', 'alias', 'list', 'list_accepts_path', 'preview', 'preview_plain', 'preview_window', 'ansi',
                 'header', 'action', 'parse'
        xdg    = 'method', 'vars', 'dirs', 'instructions', 'compliance', 'native', 'folderCheck', 'without'
        setup  = 'seed', 'deploy', 'deployText', 'notes', 'gitConfig', 'service', 'changes', 'downloads', 'usedBy'
        banner = 'script', 'body', 'fills'
        theme  = 'key', 'default', 'map', 'files', 'valid', 'fallback', 'env', 'command', 'apply'
        wrapper = 'args', 'custom'
        appAlias = 'app', 'placeholder', 'launcher'
        installs = 'from', 'install', 'update', 'remove', 'list', 'outdated', 'function', 'args', 'batch', 'elevate', 'reactivate', 'foundAfterLoad', 'putsIn', 'offPath', 'launchers', 'feeds', 'restartCode', 'exitCodes', 'retry'
        install = 'prefer', 'avoid'
        role   = 'priority', 'optIn', 'aliases', 'env', 'flags', 'directories', 'directoriesScored', 'enter', 'directoryScan', 'gitConfig', 'key', 'notes', 'typed', 'sessions', 'start'
    }
    $sections = [System.Collections.Generic.List[object]]::new()
    $sections.Add(@('', $Tool, ''))
    $picker = $Tool.PSObject.Properties['picker']?.Value
    if ($picker -is [pscustomobject]) { $sections.Add(@('picker', $picker, 'picker.')) }
    elseif ($picker -is [System.Collections.IList]) {
        $entries = @($picker)
        for ($n = 0; $n -lt $entries.Count; $n++) {
            if ($entries[$n] -is [pscustomobject]) { $sections.Add(@('picker', $entries[$n], "picker[$n].")) }
        }
    }
    $xdg = Get-DFSchemaProperty $Tool 'xdg'
    if ($xdg -is [pscustomobject]) { $sections.Add(@('xdg', $xdg, 'xdg.')) }
    $setupObj = Get-DFSchemaProperty $Tool 'setup'
    if ($setupObj -is [pscustomobject]) { $sections.Add(@('setup', $setupObj, 'setup.')) }
    $bannerObj = Get-DFSchemaProperty $Tool 'banner'
    if ($bannerObj -is [pscustomobject]) { $sections.Add(@('banner', $bannerObj, 'banner.')) }
    $themeObj = Get-DFSchemaProperty $Tool 'theme'
    if ($themeObj -is [pscustomobject]) { $sections.Add(@('theme', $themeObj, 'theme.')) }
    $wrapperObj = Get-DFSchemaProperty $Tool 'wrapper'
    if ($wrapperObj -is [pscustomobject]) { $sections.Add(@('wrapper', $wrapperObj, 'wrapper.')) }
    foreach ($o in @($Tool.PSObject.Properties['installs']?.Value)) {
        if ($o -is [pscustomobject]) { $sections.Add(@('installs', $o, 'installs.')) }
    }
    $o = Get-DFSchemaProperty $Tool 'install'
    if ($o -is [pscustomobject]) { $sections.Add(@('install', $o, 'install.')) }
    if ($roles -is [pscustomobject]) {
        foreach ($r in $roles.PSObject.Properties) {
            if ($r.Value -is [pscustomobject]) { $sections.Add(@('role', $r.Value, "roles.$($r.Name).")) }
        }
    }
    foreach ($s in $sections) {
        $names = $known[$s[0]]
        foreach ($p in $s[1].PSObject.Properties) {
            if ($p.Name -cin $names) { continue }
            $suggestion = Get-DFFieldSuggestion -Name $p.Name -Known $names
            if ($suggestion) { "unknown field '$($s[2])$($p.Name)' — did you mean '$($s[2])$suggestion'?" }
        }
    }
}

function Test-DFToolSchema {
    <#
    .SYNOPSIS
        Validates a tool PSCustomObject against the DotForge tool schema.
        Returns a result object: Valid, Errors and Warnings.
    .DESCRIPTION
        Private validator for tool JSON records: required fields, enum values, and the
        shapes of picker, aliases, env, themeMap, theme, wrapper, after, requires, setup, prewarm, nerdFont and role blocks.
        Each section is checked by its own step; their error messages are collected, in
        order, into the result's Errors. Field names that look like misspellings of known
        fields go into Warnings: a tool with only warnings is still valid.
    .PARAMETER Tool
        The tool PSCustomObject to validate (typically parsed from JSON).
    .EXAMPLE
        $result = Test-DFToolSchema -Tool $record
        if (-not $result.Valid) { $result.Errors | Write-Warning }

        Validates a record and reports its violations.
    .OUTPUTS
        [pscustomobject] with Valid ([bool], $true when there are no errors), Errors
        ([string[]], the violation messages, empty when valid) and Warnings ([string[]],
        the likely misspelled field names).
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][PSCustomObject]$Tool
    )

    [string[]]$errs = @(
        Get-DFCoreFieldSchemaError $Tool
        Get-DFPackagesSchemaError $Tool
        Get-DFRolesSchemaError $Tool
        Get-DFStartSchemaError -Block $Tool -Path 'start'
        Get-DFAliasAndMapSchemaError $Tool
        Get-DFThemeSchemaError $Tool
        Get-DFWrapperSchemaError $Tool
        Get-DFOrderingSchemaError $Tool
        Get-DFSetupSchemaError $Tool
        Get-DFNativeSchemaError $Tool
        Get-DFWithoutSchemaError $Tool
        Get-DFFolderCheckSchemaError $Tool
        Get-DFBannerSchemaError $Tool
        Get-DFInstallsSchemaError $Tool
        Get-DFActivationSchemaError $Tool
        Get-DFPickerSchemaError $Tool
    )
    [string[]]$warns = @(Get-DFFieldTypoWarning $Tool)

    [pscustomobject]@{ Valid = $errs.Count -eq 0; Errors = $errs; Warnings = $warns }
}

function Get-DFFieldSuggestion {
    <#
    .SYNOPSIS
        Returns the known field name that -Name most likely misspells, or $null.
    .DESCRIPTION
        A case-insensitive match is a likely typo, as is an edit distance (insert,
        delete, substitute, swap two adjacent letters) of at most 1 for names of up
        to five letters and 2 for longer ones. Names unlike any known field return
        $null, so deliberate extra data never warns.
    .PARAMETER Name
        The unknown field name.
    .PARAMETER Known
        The valid names at that level.
    .OUTPUTS
        System.String, or $null.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Name, [Parameter(Mandatory)][string[]]$Known)
    foreach ($k in $Known) { if ($k -ieq $Name) { return $k } }
    $a = $Name.ToLowerInvariant()
    $limit = if ($a.Length -le 5) { 1 } else { 2 }
    $best = $null; $bestDist = $limit + 1
    foreach ($k in $Known) {
        $b = $k.ToLowerInvariant()
        if ([Math]::Abs($a.Length - $b.Length) -gt $limit) { continue }
        # Optimal string alignment distance.
        $d = [int[,]]::new($a.Length + 1, $b.Length + 1)
        for ($i = 0; $i -le $a.Length; $i++) { $d[$i, 0] = $i }
        for ($j = 0; $j -le $b.Length; $j++) { $d[0, $j] = $j }
        for ($i = 1; $i -le $a.Length; $i++) {
            for ($j = 1; $j -le $b.Length; $j++) {
                $cost = [int]($a[$i - 1] -ne $b[$j - 1])
                $v = [Math]::Min([Math]::Min($d[($i - 1), $j] + 1, $d[$i, ($j - 1)] + 1), $d[($i - 1), ($j - 1)] + $cost)
                if ($i -gt 1 -and $j -gt 1 -and $a[$i - 1] -eq $b[$j - 2] -and $a[$i - 2] -eq $b[$j - 1]) {
                    $v = [Math]::Min($v, $d[($i - 2), ($j - 2)] + 1)
                }
                $d[$i, $j] = $v
            }
        }
        if ($d[$a.Length, $b.Length] -lt $bestDist) { $bestDist = $d[$a.Length, $b.Length]; $best = $k }
    }
    $best
}

function Test-DFRoleFlagItem ([object]$Item) {
    <#
    .SYNOPSIS
        Whether one role flag item is valid: a string, or a group whose args is an array of strings and whose ifFile/unlessFile are strings.
    #>
    if ($Item -is [string]) { return $true }
    if ($Item -isnot [pscustomobject]) { return $false }
    $argsValue = $Item.PSObject.Properties['args']?.Value
    if ($argsValue -isnot [array] -or @($argsValue | Where-Object { $_ -isnot [string] }).Count) { return $false }
    foreach ($key in 'ifFile', 'unlessFile') {
        $v = $Item.PSObject.Properties[$key]?.Value
        if ($null -ne $v -and $v -isnot [string]) { return $false }
    }
    $true
}

# ---- Shared/Write-DFFileAtomic.ps1
#Requires -Version 7.2

function Write-DFFileAtomic {
    <#
    .SYNOPSIS
        Writes text to a file atomically: to a temp file beside it, then renamed over it.
    .DESCRIPTION
        Readers never see a half-written file, and two writers (an interactive
        session and Update-DFPackageCache, say) can't interleave: the last
        rename wins and both results are valid files. Creates the parent folder
        if needed. Used for every cache and state file DotForge writes.
    .PARAMETER Path
        The destination file.
    .PARAMETER Value
        The text to write (UTF-8).
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][AllowEmptyString()][string]$Value
    )
    New-DFDirectory (Split-Path $Path -Parent)
    $tmp = "$Path.tmp.$PID"
    Set-Content -Path $tmp -Value $Value -Encoding UTF8
    Move-Item -Path $tmp -Destination $Path -Force
}

# ---- Private/Compare-DFModuleVersion.ps1
#Requires -Version 7.2

function ConvertTo-DFModuleVersion {
    <#
    .SYNOPSIS
        Writes a module version the way the PowerShell Gallery does: three numbers, a fourth only when it isn't 0, then any preview label.
    .DESCRIPTION
        PSResourceGet gives a version and its preview label apart, and the same
        release as 1.2, 1.2.0 or 1.2.0.0, which [version] calls different.
    .PARAMETER Version
        The version numbers.
    .PARAMETER Prerelease
        The preview label (beta1), or nothing for a stable release.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][version]$Version, [string]$Prerelease)
    $text = '{0}.{1}.{2}' -f $Version.Major, $Version.Minor, [Math]::Max($Version.Build, 0)
    if ($Version.Revision -gt 0) { $text += ".$($Version.Revision)" }
    if ($Prerelease) { $text += "-$Prerelease" }
    $text
}

function Compare-DFModuleVersion {
    <#
    .SYNOPSIS
        Compares two module versions, previews included: 1 when Left is newer, -1 when it is older, 0 when they are the same.
    .DESCRIPTION
        The gallery's own order. A preview comes before its stable release.
        Preview labels compare part by part between dots: numbers by value,
        and before text; text without regard to letter case; and a label that
        only adds parts is newer. [semver] can't do this: it refuses a fourth number.
    .PARAMETER Left
        A version such as 1.2.0, 1.2.3.4 or 2.0.0-beta1.
    .PARAMETER Right
        The version to compare it with.
    .OUTPUTS
        System.Int32.
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param([Parameter(Mandatory)][string]$Left, [Parameter(Mandatory)][string]$Right)
    $leftNumbers, $leftLabel = $Left -split '-', 2
    $rightNumbers, $rightLabel = $Right -split '-', 2
    # Both through ConvertTo-DFModuleVersion, so 1.2 and 1.2.0.0 are equal; a missing fourth number is -1, below any other.
    $order = ([version](ConvertTo-DFModuleVersion $leftNumbers)).CompareTo([version](ConvertTo-DFModuleVersion $rightNumbers))
    if ($order) { return [Math]::Sign($order) }
    if (-not $leftLabel -or -not $rightLabel) { return [int][bool]$rightLabel - [int][bool]$leftLabel }

    $leftParts = @($leftLabel -split '\.')
    $rightParts = @($rightLabel -split '\.')
    for ($n = 0; $n -lt [Math]::Min($leftParts.Count, $rightParts.Count); $n++) {
        $leftIsNumber = $leftParts[$n] -match '^[0-9]+$'
        $rightIsNumber = $rightParts[$n] -match '^[0-9]+$'
        $order = if ($leftIsNumber -and $rightIsNumber) { ([bigint]::Parse($leftParts[$n])).CompareTo([bigint]::Parse($rightParts[$n])) }
        elseif ($leftIsNumber -ne $rightIsNumber) { [int]$rightIsNumber - [int]$leftIsNumber }
        else { [string]::Compare($leftParts[$n], $rightParts[$n], [StringComparison]::OrdinalIgnoreCase) }
        if ($order) { return [Math]::Sign($order) }
    }
    [Math]::Sign($leftParts.Count - $rightParts.Count)
}

function Select-DFNewestModuleVersion {
    <#
    .SYNOPSIS
        Returns the object with the newest Version (Compare-DFModuleVersion's order).
    .PARAMETER InputObject
        Objects with a Version property, such as Get-DFInstalledModule's.
    .OUTPUTS
        One of the objects.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][object[]]$InputObject)
    $newest = $InputObject[0]
    foreach ($candidate in $InputObject) {
        if ((Compare-DFModuleVersion -Left $candidate.Version -Right $newest.Version) -gt 0) { $newest = $candidate }
    }
    $newest
}

# ---- Private/ConvertTo-DFColorOption.ps1
#Requires -Version 7.2

function ConvertTo-DFColorOption {
    <#
    .SYNOPSIS
        Builds a --color=name:value,... option from a theme file's "colors" object, skipping invalid entries.
    .DESCRIPTION
        fzf and skim share this grammar. The option becomes a raw token in
        FZF_DEFAULT_OPTS / SKIM_DEFAULT_OPTIONS, which the tool splits into
        options, so only the documented color grammar is accepted (hex, -1,
        0-255, default, or a color name, each optionally followed by :bold and
        similar); anything else is skipped with a warning, so a theme file can't
        inject an option such as --bind=execute(...).
    .PARAMETER Path
        The theme file.
    .PARAMETER Tool
        The tool name, for the warning.
    .OUTPUTS
        System.String, or $null when the file has no valid colors.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string]$Tool)
    $theme = Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json
    $colors = $theme.PSObject.Properties['colors']?.Value
    if (-not $colors) { return $null }
    $validKey   = '^[A-Za-z][A-Za-z0-9_-]*\+?$'
    $validValue = '^(#[0-9A-Fa-f]{3,8}|-1|[0-9]{1,3}|default|[A-Za-z]+(:(bold|underline|reverse|italic|dim|strikethrough))*)$'
    $pairs = @(foreach ($entry in $colors.PSObject.Properties) {
        if ($entry.Name -cmatch $validKey -and [string]$entry.Value -cmatch $validValue) {
            "$($entry.Name):$($entry.Value)"
        } else {
            Write-Warning "DotForge: invalid $Tool color entry '$($entry.Name)':'$($entry.Value)' — skipping"
        }
    })
    if ($pairs.Count -eq 0) { return $null }
    '--color=' + ($pairs -join ',')
}

# ---- Private/DFBanner.ps1
#Requires -Version 7.2

# The startup banner's coordinator (ShowBanner). Core never names a tool: parts
# come from requested, installed tools whose records have a banner field. A
# part script (Tools/<tool>.banner.ps1) is dot-sourced here, so its script
# blocks can call DotForge's private helpers; it outputs one object:
#   Style    { param($Context) }           -> @{ KeyColor; OutputColor; Separator } (optional)
#   Work     { param($Context) }           -> background jobs: @{ Name; ScriptBlock; ArgumentList }
#   Complete { param($Results, $Context) } -> @{ Body = lines or $null; Fills = @{ name = items } }
# See docs/superpowers/specs/2026-10-11-startup-banner-design.md.

$script:DFBannerShown = $false
# Set when a Start-DFSession finishes: a later call in the same shell (say, one
# that turns ShowBanner on) never clears the screen of a shell already in use.
$script:DFSessionStarted = $false

function Test-DFBannerHost {
    <#
    .SYNOPSIS
        Whether the banner may print: an interactive console shell (not one started to run a command or script) whose output isn't redirected.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param()
    (Test-DFInteractiveHost) -and -not [Console]::IsOutputRedirected -and (Test-DFReplStart)
}

function Test-DFReplStart {
    <#
    .SYNOPSIS
        Whether pwsh was started as an interactive shell, not to run a command or a script.
    .DESCRIPTION
        `pwsh -c ...`, `pwsh -File x.ps1`, `pwsh x.ps1` and `pwsh -EncodedCommand ...`
        run something and exit, so they get no banner (and don't clear the
        screen of the shell they were typed in), unless -NoExit keeps them
        open. Parameter names may be shortened, as pwsh allows.
    .PARAMETER CommandLine
        The process's arguments, the program first. Default: [Environment]::GetCommandLineArgs().
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([string[]]$CommandLine = [Environment]::GetCommandLineArgs())
    $isPrefix = { param([string]$Arg, [string]$Name, [int]$Min) $Arg.Length -ge $Min -and $Name.StartsWith($Arg, [StringComparison]::OrdinalIgnoreCase) }
    $runs = $false
    $noExit = $false
    $skipValue = $false
    foreach ($arg in @($CommandLine | Select-Object -Skip 1)) {
        if ($skipValue) { $skipValue = $false; continue }
        if ($arg -notmatch '^[-/](.+)$') { $runs = $true; break }   # a script path
        $name = $Matches[1] -replace ':.*$', ''
        if (& $isPrefix $name 'noexit' 3) { $noExit = $true; continue }
        if ($name -ieq 'c' -or (& $isPrefix $name 'command' 3) -or $name -ieq 'f' -or (& $isPrefix $name 'file' 2) -or
            $name -ieq 'e' -or $name -ieq 'ec' -or (& $isPrefix $name 'encodedcommand' 3)) { $runs = $true; break }
        # Options that take a value: skip the value, so it isn't read as a script path.
        foreach ($valued in 'executionpolicy', 'ep', 'workingdirectory', 'wd', 'windowstyle', 'settingsfile', 'configurationname', 'custompipename', 'inputformat', 'outputformat') {
            if ($name -ieq $valued -or ($valued.Length -gt 3 -and (& $isPrefix $name $valued 3))) { $skipValue = $true; break }
        }
    }
    -not $runs -or $noExit
}

function Get-DFBannerCachePath {
    <#
    .SYNOPSIS
        The banner's last known fills: $XDG_CACHE_HOME\dotforge\banner.json.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()
    Join-Path (Get-DFXdgPath Cache) 'dotforge' 'banner.json'
}

function Start-DFBanner {
    <#
    .SYNOPSIS
        With ShowBanner on, clears the screen, prints the first line, and starts every banner part's background work.
    .DESCRIPTION
        Returns the state Show-DFBanner needs, or $null when the banner is
        off, the host isn't interactive, or it was already shown in this
        shell. Never throws.
    .PARAMETER Tools
        The requested tool names.
    .OUTPUTS
        pscustomobject (Parts, Style, Handle), or $null.
    #>
    [CmdletBinding()]
    param([AllowEmptyCollection()][string[]]$Tools)
    if (-not (Get-DFConfig ShowBanner -Default $false) -or $script:DFBannerShown -or $script:DFSessionStarted -or -not (Test-DFBannerHost)) { return }
    $script:DFBannerShown = $true
    try {
        if (Get-DFConfig BannerClear -Default $true) { Clear-Host }
        $parts = @(Get-DFBannerPart -Tools $Tools)
        $style = Get-DFBannerPartStyle -Parts $parts
        $module = $ExecutionContext.SessionState.Module
        $version = if ($module) { $module.Version }
        $firstLine = Format-DFBannerLine -Key 'DotForge' -Value "$(if ($version) { "$version · " })loading $(@($Tools).Count) tools…" -Style $style
        Write-DFBannerLines -Lines @($firstLine) -DelayMs 0
        $work = @(foreach ($part in @(Select-DFBannerWorkPart -Parts $parts)) {
            try { & $part.Script.Work $part.Context }
            catch { Write-Warning "DotForge: banner part $($part.Tool.name) failed to start: $($_.Exception.Message)" }
        })
        [pscustomobject]@{ Parts = $parts; Style = $style; Handle = (Start-DFBannerWork -Work $work) }
    } catch {
        Write-Warning "DotForge: the banner failed to start: $($_.Exception.Message)"
    }
}

function Get-DFBannerPart {
    <#
    .SYNOPSIS
        Loads the banner parts of the requested, installed tools with a banner field; the body part first.
    .PARAMETER Tools
        The requested tool names.
    .OUTPUTS
        pscustomobject per part: Tool, Context, Script (Style, Work, Complete).
    #>
    [CmdletBinding()]
    param([AllowEmptyCollection()][string[]]$Tools)
    if (-not $Tools) { return }
    $db = Import-DFToolDb -Name $Tools 3>$null
    $shipped = ConvertTo-DFPath (Join-Path $PSScriptRoot '..' 'Tools')
    foreach ($tool in @($db.Values | Where-Object { $_.banner } | Sort-Object { -not $_.banner.body }, name)) {
        if (-not (Test-DFToolFound -Tool $tool)) { continue }
        $path = Join-Path (Get-DFToolFolder -Tool $tool -Default $shipped) $tool.banner.script
        try {
            $script = . $path
            [pscustomobject]@{ Tool = $tool; Context = [pscustomobject]@{ Tool = $tool }; Script = $script }
        } catch { Write-Warning "DotForge: banner part $($tool.name) didn't load: $($_.Exception.Message)" }
    }
}

function Select-DFBannerWorkPart {
    <#
    .SYNOPSIS
        The parts whose background work something will show: none without a body part; otherwise the body part and the parts filling a placeholder it uses.
    .DESCRIPTION
        A body part may say which placeholders its body has (Uses); without
        Uses every fill counts as used.
    .PARAMETER Parts
        Get-DFBannerPart result.
    .OUTPUTS
        The parts to start.
    #>
    [CmdletBinding()]
    param([AllowEmptyCollection()][object[]]$Parts)
    $body = @($Parts | Where-Object { $_.Tool.banner.body })
    if (-not $body) { return }
    $used = $null
    foreach ($part in $body) {
        if (-not $part.Script.PSObject.Properties['Uses']) { continue }
        try { $used = @($used) + @(& $part.Script.Uses $part.Context) | Where-Object { $_ } } catch { $used = $null; break }
    }
    foreach ($part in $Parts) {
        if ($part.Tool.banner.body -or $null -eq $used) { $part; continue }
        if (@($part.Tool.banner.fills | Where-Object { $_ -in $used })) { $part }
    }
}

function Set-DFBannerSessionStarted {
    <#
    .SYNOPSIS
        Records that this shell's first Start-DFSession has run, so no later call shows a banner.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param()
    $script:DFSessionStarted = $true
}

function Stop-DFBanner {
    <#
    .SYNOPSIS
        Lets the banner's background work end without showing it (the load failed or was stopped).
    .PARAMETER State
        Start-DFBanner result; $null does nothing.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param($State)
    if (-not $State -or -not $State.PSObject.Properties['Handle'] -or -not $State.Handle.Pool) { return }
    try { $null = $State.Handle.Pool.BeginClose($null, $null) } catch { Write-Verbose "DotForge: $($_.Exception.Message)" }
}

function ConvertTo-DFBannerFillItem {
    <#
    .SYNOPSIS
        The well-formed fill items (Key, Value, Alert) among what a part or the cache gave; the rest are dropped.
    .PARAMETER Items
        Candidate items.
    .OUTPUTS
        pscustomobject per item: Key, Value, Alert.
    #>
    [CmdletBinding()]
    param([AllowNull()][AllowEmptyCollection()][object[]]$Items)
    foreach ($item in @($Items)) {
        $get = if ($item -is [System.Collections.IDictionary]) { { param($n) if ($item.Contains($n)) { $item[$n] } } }
               elseif ($item -is [psobject] -and $item -isnot [string] -and $item -isnot [ValueType]) { { param($n) $item.PSObject.Properties[$n]?.Value } }
               else { $null }
        if (-not $get) { continue }
        $value = & $get 'Value'
        if ($null -eq $value) { continue }
        [pscustomobject]@{ Key = (& $get 'Key'); Value = "$value"; Alert = [bool](& $get 'Alert') }
    }
}

function Get-DFBannerPartStyle {
    <#
    .SYNOPSIS
        The banner style from the first part that has one; plain otherwise.
    .PARAMETER Parts
        Get-DFBannerPart result.
    .OUTPUTS
        New-DFBannerStyle result.
    #>
    [CmdletBinding()]
    param([AllowEmptyCollection()][object[]]$Parts)
    foreach ($part in $Parts) {
        if (-not $part.Script.PSObject.Properties['Style']) { continue }
        try {
            $values = & $part.Script.Style $part.Context
            if ($values) { return New-DFBannerStyle @values }
        } catch { Write-Verbose "DotForge: banner part $($part.Tool.name) has no style: $($_.Exception.Message)" }
    }
    New-DFBannerStyle
}

function Show-DFBanner {
    <#
    .SYNOPSIS
        Collects the banner parts' results, fills placeholders (from the cache when a part isn't back in time), caches, and prints.
    .PARAMETER State
        Start-DFBanner result; $null does nothing.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param($State)
    if (-not $State) { return }
    try {
        $results = Receive-DFBannerWork -Handle $State.Handle -WaitMs (Get-DFConfig BannerWait -Default 300)
        $body = $null
        $fills = @{}
        foreach ($part in $State.Parts) {
            try {
                $done = & $part.Script.Complete $results $part.Context
                $doneBody = if ($done -is [psobject]) { $done.PSObject.Properties['Body']?.Value }
                $doneFills = if ($done -is [psobject]) { $done.PSObject.Properties['Fills']?.Value }
                if ($part.Tool.banner.body -and $doneBody) { $body = @($doneBody | ForEach-Object { "$_" }) }
                if ($doneFills -is [System.Collections.IDictionary]) {
                    foreach ($name in @($doneFills.Keys)) {
                        $items = @(ConvertTo-DFBannerFillItem -Items @($doneFills[$name]))
                        if ($items) { $fills[$name] = $items }
                    }
                }
            } catch { Write-Warning "DotForge: banner part $($part.Tool.name) failed: $($_.Exception.Message)" }
        }
        $fills = Merge-DFBannerCache -Fills $fills -Names @($State.Parts | ForEach-Object { $_.Tool.banner.fills })
        if ($body) {
            Write-DFBannerLines -Lines @(Merge-DFBannerBody -Body $body -Fills $fills -Style $State.Style) -DelayMs (Get-DFConfig BannerLineDelay -Default 8)
        } else {
            $late = @($State.Parts | Where-Object { $_.Tool.banner.body } | ForEach-Object { $_.Tool.name })
            if ($late) {
                $wait = Get-DFConfig BannerWait -Default 300
                Write-DFBannerLines -Lines @(Format-DFBannerLine -Key 'DotForge' -Value "$($late -join ', ') wasn't ready within BannerWait ($wait ms); raise BannerWait or make it faster" -Style $State.Style) -DelayMs 0
            }
        }
    } catch {
        Write-Warning "DotForge: the banner failed: $($_.Exception.Message)"
    }
}

function Merge-DFBannerCache {
    <#
    .SYNOPSIS
        Saves fresh fills to the cache and fills the missing ones from it, marked "(cached)".
    .PARAMETER Fills
        Fresh fills.
    .PARAMETER Names
        Every fill name the loaded parts declare.
    .OUTPUTS
        System.Collections.Hashtable: name -> fill items.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][AllowEmptyCollection()][hashtable]$Fills, [AllowEmptyCollection()][string[]]$Names)
    $cache = Read-DFBannerCache
    $all = @{}
    foreach ($name in $Fills.Keys) {
        $all[$name] = $Fills[$name]
        $cache[$name] = @{ at = [DateTime]::UtcNow.ToString('o'); items = @($Fills[$name]) }
    }
    foreach ($name in $Names) {
        if ($all.ContainsKey($name) -or -not $cache.ContainsKey($name)) { continue }
        $entry = $cache[$name]
        $cached = if ($entry -is [System.Collections.IDictionary] -and $entry.Contains('items') -and $entry['items'] -is [System.Collections.IList]) { @(ConvertTo-DFBannerFillItem -Items @($entry['items'])) }
        if (-not $cached) { continue }
        $all[$name] = @(foreach ($item in $cached) { [pscustomobject]@{ Key = $item.Key; Value = "$($item.Value) (cached)"; Alert = $item.Alert } })
    }
    if ($Fills.Count) { Write-DFFileAtomic -Path (Get-DFBannerCachePath) -Value ($cache | ConvertTo-Json -Depth 6) }
    $all
}

function Complete-DFBannerBody {
    <#
    .SYNOPSIS
        Fills a body's @DF:<name>@ placeholders from the banner cache (values marked "(cached)") and removes the rest.
    .DESCRIPTION
        For a banner-style body printed outside the startup banner, such as
        fastfetch run by hand, so placeholder text never shows.
    .PARAMETER Body
        The lines.
    .PARAMETER StyleValues
        KeyColor, OutputColor and Separator for New-DFBannerStyle.
    .OUTPUTS
        System.String[].
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param([AllowEmptyCollection()][string[]]$Body, [hashtable]$StyleValues = @{})
    $names = @(foreach ($line in $Body) { if ($line -match '@DF:([\w-]+)@') { $Matches[1] } })
    if (-not $names) { return $Body }
    $fills = Merge-DFBannerCache -Fills @{} -Names $names
    Merge-DFBannerBody -Body $Body -Fills $fills -Style (New-DFBannerStyle @StyleValues)
}

function Read-DFBannerCache {
    <#
    .SYNOPSIS
        The banner's cached fills (name -> @{ at; items }); empty when there are none or the file can't be read.
    .OUTPUTS
        System.Collections.Hashtable.
    #>
    [CmdletBinding()]
    param()
    $path = Get-DFBannerCachePath
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { return @{} }
    try {
        $cache = Get-Content -LiteralPath $path -Raw -ErrorAction Stop | ConvertFrom-Json -AsHashtable -ErrorAction Stop
        if ($cache -is [System.Collections.IDictionary]) { return $cache }
    } catch { Write-Verbose "DotForge: the banner cache can't be read: $($_.Exception.Message)" }
    @{}
}

# ---- Private/DFBanner.Render.ps1
#Requires -Version 7.2

# Pure rendering for the startup banner (Private/DFBanner.ps1).
# See docs/superpowers/specs/2026-10-11-startup-banner-design.md.

function ConvertTo-DFAnsiColor {
    <#
    .SYNOPSIS
        A fastfetch color (#rrggbb, or ANSI codes like "35") as an escape prefix; '' for anything else.
    .PARAMETER Color
        The color.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([AllowNull()][AllowEmptyString()][string]$Color)
    $e = [char]27
    if ($Color -match '^#([0-9a-fA-F]{2})([0-9a-fA-F]{2})([0-9a-fA-F]{2})$') {
        return "$e[38;2;$([Convert]::ToInt32($Matches[1], 16));$([Convert]::ToInt32($Matches[2], 16));$([Convert]::ToInt32($Matches[3], 16))m"
    }
    if ($Color -match '^\d+(;\d+)*$') { return "$e[${Color}m" }
    # fastfetch's color names: the 8 standard colors, their bright_ forms, and default.
    $names = @{ black = 30; red = 31; green = 32; yellow = 33; blue = 34; magenta = 35; cyan = 36; white = 37; default = 39 }
    $name = "$Color".ToLowerInvariant()
    if ($names.ContainsKey($name)) { return "$e[$($names[$name])m" }
    if ($name -match '^bright_(\w+)$' -and $names.ContainsKey($Matches[1]) -and $Matches[1] -ne 'default') { return "$e[$($names[$Matches[1]] + 60)m" }
    ''
}

function New-DFBannerStyle {
    <#
    .SYNOPSIS
        The banner's colors and separator, as escape prefixes.
    .PARAMETER KeyColor
        Key color (fastfetch's display.color.keys).
    .PARAMETER OutputColor
        Value color (display.color.output).
    .PARAMETER Separator
        Text between key and value (display.separator).
    .OUTPUTS
        pscustomobject: Key, Output, Alert, Separator.
    #>
    [CmdletBinding()]
    param([string]$KeyColor, [string]$OutputColor, [string]$Separator = '  ')
    [pscustomobject]@{
        # Bold colored keys, as fastfetch prints them; no codes at all without a color.
        Key       = $(if ($keyColor = ConvertTo-DFAnsiColor $KeyColor) { "$([char]27)[1m$keyColor" } else { '' })
        Output    = ConvertTo-DFAnsiColor $OutputColor
        # catppuccin red: a failing drive line.
        Alert     = ConvertTo-DFAnsiColor '#f38ba8'
        Separator = $Separator
    }
}

function Format-DFBannerLine {
    <#
    .SYNOPSIS
        One banner line: colored key, separator, colored value.
    .PARAMETER Key
        The key.
    .PARAMETER Value
        The value.
    .PARAMETER Style
        New-DFBannerStyle result.
    .PARAMETER Alert
        Color the value with the alert color.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([AllowEmptyString()][string]$Key, [AllowEmptyString()][string]$Value, [Parameter(Mandatory)]$Style, [switch]$Alert)
    $reset = "$([char]27)[0m"
    $paint = { param($prefix, $text) if ($prefix) { "$prefix$text$reset" } else { $text } }
    $valueColor = if ($Alert) { $Style.Alert } else { $Style.Output }
    "$(& $paint $Style.Key $Key)$($Style.Separator)$(& $paint $valueColor $Value)"
}

function Merge-DFBannerBody {
    <#
    .SYNOPSIS
        Replaces each @DF:<name>@ placeholder line in the body with that name's fill lines, or removes it.
    .DESCRIPTION
        A fill item has Key, Value and Alert; a $null Key takes the
        placeholder line's own key (its text before the separator, colors
        stripped). A name with no fill removes its line, so placeholder text
        never shows.
    .PARAMETER Body
        The body lines (fastfetch's output).
    .PARAMETER Fills
        Name -> fill items.
    .PARAMETER Style
        New-DFBannerStyle result.
    .OUTPUTS
        System.String[].
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param([AllowEmptyCollection()][string[]]$Body, [Parameter(Mandatory)][hashtable]$Fills, [Parameter(Mandatory)]$Style)
    $ansi = "$([char]27)\[[0-9;]*m"
    foreach ($line in $Body) {
        if ($line -notmatch '@DF:([\w-]+)@') { $line; continue }
        $name = $Matches[1]
        if (-not $Fills.ContainsKey($name)) { continue }
        $plain = $line -replace $ansi, ''
        $separatorAt = $plain.IndexOf($Style.Separator)
        $ownKey = if ($separatorAt -gt 0) { $plain.Substring(0, $separatorAt) } else { '' }
        foreach ($item in @($Fills[$name])) {
            $key = if ($null -ne $item.Key) { $item.Key } else { $ownKey }
            Format-DFBannerLine -Key $key -Value $item.Value -Style $Style -Alert:([bool]$item.Alert)
        }
    }
}

function Write-DFBannerLines {
    <#
    .SYNOPSIS
        Prints banner lines one at a time, like a printer.
    .PARAMETER Lines
        The lines.
    .PARAMETER DelayMs
        Pause between lines; 0 prints at once.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param([AllowEmptyCollection()][string[]]$Lines, [int]$DelayMs)
    # A console that isn't UTF-8 shows the banner's ·, ° and … as garbage.
    $plain = [Console]::OutputEncoding.CodePage -ne 65001
    $first = $true
    foreach ($line in $Lines) {
        if (-not $first -and $DelayMs -gt 0) { Start-Sleep -Milliseconds $DelayMs }
        if ($plain) { $line = $line.Replace('·', '-').Replace('°', '').Replace('…', '...') }
        [Console]::WriteLine($line)
        $first = $false
    }
}

# ---- Private/DFBanner.Work.ps1
#Requires -Version 7.2

# The startup banner's background jobs: one runspace pool, started before tools
# load and collected when Start-DFSession ends. A runspace pool needs no module
# import (ThreadJob would add to startup). See
# docs/superpowers/specs/2026-10-11-startup-banner-design.md.

function Start-DFBannerWork {
    <#
    .SYNOPSIS
        Starts the banner parts' background jobs in one runspace pool, so they run while tools load.
    .PARAMETER Work
        Items with Name, ScriptBlock and ArgumentList, and optionally Partial
        ($true: what the job has output so far is used when it isn't done in
        time). A script block runs in a fresh runspace: it sees its arguments,
        not the caller's variables.
    .OUTPUTS
        A handle for Receive-DFBannerWork.
    #>
    [CmdletBinding()]
    param([AllowEmptyCollection()][object[]]$Work)
    $count = @($Work).Count
    if (-not $count) { return [pscustomobject]@{ Pool = $null; Jobs = @() } }
    $pool = [runspacefactory]::CreateRunspacePool(1, $count)
    $pool.Open()
    $jobs = foreach ($item in $Work) {
        $shell = [powershell]::Create()
        $shell.RunspacePool = $pool
        $null = $shell.AddScript($item.ScriptBlock.ToString())
        foreach ($argument in @($item.ArgumentList)) { $null = $shell.AddArgument($argument) }
        $output = [System.Management.Automation.PSDataCollection[psobject]]::new()
        $partial = [bool]($item -is [System.Collections.IDictionary] -and $item['Partial'])
        [pscustomobject]@{
            Name = $item.Name; PowerShell = $shell; Output = $output; Partial = $partial
            Async = $shell.BeginInvoke([System.Management.Automation.PSDataCollection[psobject]]$null, $output)
        }
    }
    [pscustomobject]@{ Pool = $pool; Jobs = @($jobs) }
}

function Receive-DFBannerWork {
    <#
    .SYNOPSIS
        Collects the background jobs that finish within WaitMs; stops the rest without waiting for them.
    .PARAMETER Handle
        Start-DFBannerWork result.
    .PARAMETER WaitMs
        Longest total wait.
    .OUTPUTS
        System.Collections.Hashtable: job name -> its output. A job that threw
        is left out; so is one not done in time, unless it is marked Partial
        and has output something.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Handle, [int]$WaitMs)
    $results = @{}
    $deadline = [DateTime]::UtcNow.AddMilliseconds($WaitMs)
    foreach ($job in $Handle.Jobs) {
        $left = [int][Math]::Max(0, ($deadline - [DateTime]::UtcNow).TotalMilliseconds)
        if ($job.Async.AsyncWaitHandle.WaitOne($left)) {
            try {
                $job.PowerShell.EndInvoke($job.Async) | Out-Null
                if ($job.PowerShell.HadErrors) { Write-Verbose "DotForge: banner job $($job.Name) failed: $($job.PowerShell.Streams.Error | Select-Object -First 1)" }
                else { $results[$job.Name] = @($job.Output) }
            } catch {
                Write-Verbose "DotForge: banner job $($job.Name) failed: $($_.Exception.Message)"
            }
            $job.PowerShell.Dispose()
        } else {
            # Not done: keep what a Partial job has output so far, and leave the
            # job running (it stops itself; see the part). Never wait for it here.
            if ($job.Partial -and $job.Output.Count) { $results[$job.Name] = @($job.Output.ReadAll()) }
        }
    }
    # Closing the pool lets unfinished jobs end on their own; it never blocks here.
    if ($Handle.Pool) { $null = $Handle.Pool.BeginClose($null, $null) }
    $results
}

# ---- Private/DFCdFile.ps1
#Requires -Version 7.2

# Navigators that browse folders and, when you quit, write where you ended up to
# a file (broot's --outcmd, a file manager's cwd file). DotForge reads only the
# folder from that file and moves the shell there itself; it never runs the
# file. Design: docs/superpowers/specs/2026-10-17-directory-jump-design.md.

function ConvertFrom-DFShellCdLine {
    <#
    .SYNOPSIS
        Reads the folder from one POSIX-quoted cd line (cd 'C:\a b', with ' written as '"'"'); nothing else.
    .DESCRIPTION
        Accepts exactly one line of the form cd '<path>', where a single quote
        inside the path is written '"'"' as a POSIX shell would. Anything else
        (more lines, more words, another command, an unterminated quote)
        returns nothing, so the file's content is never treated as code.
    .PARAMETER Text
        The file's content.
    .OUTPUTS
        System.String, or nothing.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][AllowEmptyString()][string]$Text)
    $line = $Text.TrimEnd("`r", "`n")
    if ($line -cnotmatch "^cd ((?:'[^']*'|`"'`")+)$") { return }
    $quoted = $Matches[1]
    $path = -join @([regex]::Matches($quoted, "'([^']*)'|`"'`"") | ForEach-Object {
            if ($_.Groups[1].Success) { $_.Groups[1].Value } else { "'" }
        })
    if ($path) { $path }
}

function Invoke-DFCdFileCommand {
    <#
    .SYNOPSIS
        Runs a navigator that writes the folder you quit in to a file, then moves the shell there.
    .DESCRIPTION
        {file} in -Arguments is replaced by a new temporary file. After the
        navigator exits with 0, the file is read as -Format ShellCd (one
        POSIX-quoted cd line, ConvertFrom-DFShellCdLine) or Path (the folder on
        its first line), and the shell moves there through Enter-DFDirectory.
        The file is always removed; its content is never run.
    .PARAMETER Executable
        The navigator.
    .PARAMETER Arguments
        Its arguments, with {file} where the cd file goes.
    .PARAMETER Format
        ShellCd or Path.
    .PARAMETER Run
        Runs the navigator and returns its exit code; for tests. Default: call it in this console.
    .OUTPUTS
        System.Boolean. Whether the shell moved.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][string]$Executable,
        [string[]]$Arguments = @(),
        [ValidateSet('ShellCd', 'Path')][string]$Format = 'Path',
        [scriptblock]$Run = { param($Executable, $Arguments) & $Executable @Arguments; $LASTEXITCODE }
    )
    $file = New-TemporaryFile
    try {
        $argv = [string[]]@($Arguments | ForEach-Object { ([string]$_).Replace('{file}', $file.FullName) })
        $exitCode = & $Run $Executable $argv | Select-Object -Last 1
        if ($exitCode -ne 0) {
            Write-DFKeyMessage "DotForge: $([System.IO.Path]::GetFileName($Executable)) exited with code $exitCode"
            return $false
        }
        $text = [string](Get-Content -LiteralPath $file.FullName -Raw -ErrorAction Ignore)
        $target = if ($Format -eq 'ShellCd') { ConvertFrom-DFShellCdLine -Text $text } else { ($text -split "`r?`n")[0].Trim() }
        if (-not $target) { return $false }
        Enter-DFDirectory -Path $target
    } finally {
        Remove-Item -LiteralPath $file.FullName -ErrorAction Ignore
    }
}

# ---- Private/DFCommandChoice.ps1
#Requires -Version 7.2

# Commands in the config: which tool gets a name. Applied once, after every tool is loaded in DotForge's normal order, so nothing here
# runs without the setting. Design: docs/superpowers/specs/2026-12-31-command-choice-design.md.

# The tool whose own code in the profile takes names before PowerShell sees them (Get-DFCoreutilsShadowSet).
$script:DFShadowTool = 'coreutils'
# The two words Commands takes besides a tool's name.
$script:DFNativeOwner = 'powershell'
$script:DFOwnOwner = 'dotforge'

function Get-DFShadowSwitchName {
    <#
    .SYNOPSIS
        The name that turns a command on or off in Microsoft's coreutils: la exists only while ls is on.
    .PARAMETER Name
        The command.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Name)
    if ($Name -eq 'la') { 'ls' } else { $Name }
}

function Get-DFOwnAlias {
    <#
    .SYNOPSIS
        DotForge's own aliases (touch, env, la, ...) and what each runs.
    .DESCRIPTION
        Read from Public/DFAliases.ps1: once a tool has taken a name, the alias itself may be gone.
    .OUTPUTS
        System.Collections.Hashtable.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param()
    if ($script:DFOwnAliases -isnot [hashtable]) {
        $script:DFOwnAliases = @{}
        $file = Join-Path $PSScriptRoot '../Public/DFAliases.ps1'
        if ([IO.File]::Exists($file)) {
            foreach ($match in [regex]::Matches([IO.File]::ReadAllText($file), 'Set-Alias -Name (\S+) -Value ([\w-]+)')) { $script:DFOwnAliases[$match.Groups[1].Value] = $match.Groups[2].Value }
        }
    }
    $script:DFOwnAliases
}

function Get-DFPowerShellCommand {
    <#
    .SYNOPSIS
        The alias or function PowerShell itself starts with under a name (cat, mkdir), whatever has the name now.
    .PARAMETER Name
        The name.
    .OUTPUTS
        A SessionStateAliasEntry or SessionStateFunctionEntry, or nothing.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Name)
    if (-not $script:DFPowerShellStart) { $script:DFPowerShellStart = [initialsessionstate]::CreateDefault2() }
    $script:DFPowerShellStart.Commands[$Name] |
        Where-Object { $_ -is [System.Management.Automation.Runspaces.SessionStateAliasEntry] -or $_ -is [System.Management.Automation.Runspaces.SessionStateFunctionEntry] } |
        Select-Object -First 1
}

function Get-DFCommandOffer {
    <#
    .SYNOPSIS
        Every command name the session's active tools and DotForge itself can take, best first.
    .PARAMETER Tool
        Tool records to look at instead of the active ones.
    .OUTPUTS
        pscustomobject: Name; Owner (a tool, or dotforge); Kind (Alias, Typed, Picker or Own); Entry (the record's entry); Role; Rank.
    #>
    [CmdletBinding()]
    param([AllowEmptyCollection()][object[]]$Tool)
    $records = if ($PSBoundParameters.ContainsKey('Tool')) { $Tool } else { @($script:DFSessionToolDb.Values | Where-Object { $_ -and (Test-DFToolActive $_.name) }) }
    $offer = { param($Name, $Owner, $Kind, $Entry, $Role, $Rank, $Order = 0) [pscustomobject]@{ Name = $Name; Owner = $Owner; Kind = $Kind; Entry = $Entry; Role = $Role; Rank = $Rank; Order = $Order } }
    $roleDb = Get-DFRoleDb
    $found = @(
        foreach ($tool in $records) {
            foreach ($entry in @(${tool}.aliases?.PSObject.Properties)) { if ($entry) { & $offer $entry.Name $tool.name Alias $entry.Value '' 0 } }
            foreach ($entry in @(${tool}.typed?.PSObject.Properties)) { if ($entry) { & $offer $entry.Name $tool.name Typed $entry.Value '' 0 } }
            foreach ($picker in @($tool.picker)) { if ($picker -is [pscustomobject] -and $picker.alias) { & $offer $picker.alias $tool.name Picker $picker '' 0 } }
            foreach ($role in $tool.roles.PSObject.Properties) {
                $block = $role.Value
                # The role's winner first, then by priority.
                $order = if (${script:DFSessionRoleWinners}?[$role.Name]?.Winner -eq $tool.name) { [int]::MinValue } else { -[int]$block.priority }
                $behaviors = $roleDb[$role.Name]?.behaviors
                if ($behaviors -and $block.flags -and -not $block.legacy) {
                    foreach ($name in $behaviors.aliases.Keys) { & $offer $name $tool.name Alias $null $role.Name 0 $order }
                    foreach ($picker in @($behaviors.pickers)) { if ($picker.alias) { & $offer $picker.alias $tool.name Picker $null $role.Name 0 $order } }
                    continue
                }
                foreach ($entry in @(${block}.aliases?.PSObject.Properties)) { if ($entry) { & $offer $entry.Name $tool.name Alias $entry.Value $role.Name 1 $order } }
                foreach ($entry in @(${block}.typed?.PSObject.Properties)) { if ($entry) { & $offer $entry.Name $tool.name Typed $entry.Value $role.Name 1 $order } }
            }
        }
        $own = Get-DFOwnAlias
        foreach ($name in $own.Keys) { & $offer $name $script:DFOwnOwner Own $own[$name] '' 2 }
    )
    $found | Sort-Object -Property Name, Rank, Order, Owner
}

function Get-DFCommandChoiceSetting {
    <#
    .SYNOPSIS
        Commands from the config, or an empty table.
    .OUTPUTS
        System.Collections.Hashtable: name -> tool, powershell or dotforge.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param()
    $setting = Get-DFConfig Commands
    $choices = @{}
    if ($setting -is [System.Collections.IDictionary]) { foreach ($name in $setting.Keys) { $choices["$name"] = "$($setting[$name])" } }
    $choices
}

function Get-DFCommandChoiceProblem {
    <#
    .SYNOPSIS
        Why a line in Commands can't work, or nothing.
    .PARAMETER Name
        The command name.
    .PARAMETER Owner
        What Commands gives it to.
    .PARAMETER Offer
        Get-DFCommandOffer's results for that name.
    .PARAMETER Choice
        All of Commands.
    .PARAMETER Shadowed
        The names Microsoft's code takes.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$Name, [AllowEmptyString()][string]$Owner, [AllowEmptyCollection()][object[]]$Offer = @(),
        [Parameter(Mandatory)][hashtable]$Choice, [AllowEmptyCollection()][string[]]$Shadowed = @()
    )
    $other = Get-DFShadowSwitchName -Name $Name
    if ($Owner -ne $script:DFShadowTool -and $Name -in $Shadowed -and $other -ne $Name -and $Choice[$other] -eq $script:DFShadowTool) {
        return "$Name can't go to $Owner while $other is $($script:DFShadowTool)': it comes with it"
    }
    $native = (Get-DFPowerShellCommand -Name $Name) -or (Get-Command -Name $Name -CommandType Cmdlet, Application, ExternalScript -ErrorAction Ignore)
    if ($Owner -in $Offer.Owner -or ($Owner -eq $script:DFShadowTool -and $Name -in $Shadowed)) { return }
    # Without a command of its own, PowerShell would load DotForge again to find the name, and bring DotForge's back.
    if ($Owner -eq $script:DFNativeOwner -and $native) { return }
    $able = @(@($Offer.Owner) + @(if ($native) { $script:DFNativeOwner }) | Where-Object { $_ } | Select-Object -Unique)
    if (-not $able) { return "Commands names '$Name', and neither PowerShell nor any tool in Tools has that command" }
    $state = if ($script:DFSessionStatus -and $script:DFSessionStatus.Contains($Owner)) { $script:DFSessionStatus[$Owner].State }
    $why = if ($Owner -in $script:DFNativeOwner, $script:DFOwnOwner -or $state -eq 'Active') { "which doesn't have it" }
    elseif (-not $state) { "which isn't in Tools" }
    elseif ($state -eq 'Missing') { "which isn't installed" }
    else { "which isn't loaded" }
    "Commands gives '$Name' to '$Owner', $why. It could go to: $($able -join ', ')"
}

function Restore-DFPowerShellCommand {
    <#
    .SYNOPSIS
        Gives a name back to PowerShell: its own alias or function, or nothing, so that a program on PATH runs.
    .PARAMETER Name
        The name.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Name)
    if ($script:DFTypedCommands -is [hashtable]) { $script:DFTypedCommands.Remove($Name) }
    if ($script:DFToolAliasMaker -is [hashtable]) { $script:DFToolAliasMaker.Remove($Name) }
    $start = Get-DFPowerShellCommand -Name $Name
    $alias = Get-Alias -Name $Name -Scope Global -ErrorAction Ignore
    if ($start -is [System.Management.Automation.Runspaces.SessionStateAliasEntry]) {
        if (-not $alias -or $alias.Definition -ne $start.Definition) { Set-Alias -Name $Name -Value $start.Definition -Scope Global -Force }
        # An alias wins over a function, but whence -a would still list what a tool left there.
        if (Test-Path -LiteralPath "function:global:$Name") { Remove-Item -LiteralPath "function:$Name" -Force }
        return
    }
    if ($alias) { Remove-Alias -Name $Name -Scope Global -Force }
    if ($start) { Set-Item -LiteralPath "function:global:$Name" -Value ([scriptblock]::Create($start.Definition)) }
    elseif (Test-Path -LiteralPath "function:global:$Name") { Remove-Item -LiteralPath "function:$Name" -Force }
}

function Set-DFCommandOwner {
    <#
    .SYNOPSIS
        Gives a name to a tool, to DotForge or to PowerShell, whoever has it now.
    .PARAMETER Name
        The name.
    .PARAMETER Offer
        The Get-DFCommandOffer result to use; none gives the name to PowerShell.
    .OUTPUTS
        None.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Changes only this session.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Name, [AllowNull()][pscustomobject]$Offer)
    Restore-DFPowerShellCommand -Name $Name
    if (-not $Offer) { return }
    if ($Offer.Kind -eq 'Own') { Set-Alias -Name $Name -Value $Offer.Entry -Scope Global -Force; return }
    $tool = $script:DFSessionToolDb[$Offer.Owner]
    $entry = $Offer.Entry
    $role = @{}
    if (-not $entry) { $role = @{ RoleDefinition = (Get-DFRoleDb)[$Offer.Role]; Block = $tool.roles.($Offer.Role); Tool = $tool } }
    switch ($Offer.Kind) {
        'Alias' {
            if (-not $entry) { $entry = (Get-DFRoleBehaviorAlias @role).$Name }
            # Without its ifFree: you asked for it.
            Register-DFToolAliases -Tool $tool -Aliases ([pscustomobject]@{ $Name = [pscustomobject]@{ command = $entry.command; args = $entry.args } })
        }
        'Typed' {
            # Microsoft's own code runs its commands where it is loaded.
            if ($tool.commandSwitch -and @(Get-DFCoreutilsShadowSet).Count) { return }
            Add-DFTypedCommand -Tool $tool -Typed ([pscustomobject]@{ $Name = $entry })
        }
        'Picker' { Set-DFPickerFunction -Picker ($entry ?? (Get-DFRolePicker @role | Where-Object alias -eq $Name)) }
    }
}

function Invoke-DFCommandChoice {
    <#
    .SYNOPSIS
        Applies Commands from the config. A line that can't work leaves the name as it is, and warns once per session.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param()
    $script:DFCommandChosen = @{}
    if (-not (Get-DFConfig Commands)) { return }
    $choices = Get-DFCommandChoiceSetting
    $offers = @(Get-DFCommandOffer)
    $shadowed = [string[]]@(Get-DFCoreutilsShadowSet)
    foreach ($name in $choices.Keys | Sort-Object) {
        $mine = @($offers | Where-Object Name -eq $name)
        $problem = Get-DFCommandChoiceProblem -Name $name -Owner $choices[$name] -Offer $mine -Choice $choices -Shadowed $shadowed
        if ($problem) { Write-DFCommandWarning -Text $problem; continue }
        $script:DFCommandChosen[$name] = $choices[$name]
        $chosen = $mine | Where-Object Owner -eq $choices[$name] | Select-Object -First 1
        # Not in Tools, but its own code in the profile already runs it.
        if (-not $chosen -and $choices[$name] -eq $script:DFShadowTool) { continue }
        Set-DFCommandOwner -Name $name -Offer $chosen
    }
}

function Write-DFCommandWarning {
    <#
    .SYNOPSIS
        Warns about Commands, once per session for the same text.
    .PARAMETER Text
        What is wrong.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Text)
    if ($script:DFCommandWarned -isnot [System.Collections.Generic.HashSet[string]]) { $script:DFCommandWarned = [System.Collections.Generic.HashSet[string]]::new() }
    if ($script:DFCommandWarned.Add($Text)) { Write-Warning "DotForge: $Text." }
}

function Test-DFShadowReleased {
    <#
    .SYNOPSIS
        Whether you released the tool whose own code in your profile takes names. Its commands are yours to turn on and off then, and no new shell asks you to adopt it.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param()
    $entry = (Get-DFMachineRecordState).Tools?[$script:DFShadowTool]
    [bool]($entry -and (Test-DFReleasedEntry -Entry $entry))
}

function Get-DFCommandPending {
    <#
    .SYNOPSIS
        The names where Commands and Microsoft's code in your profile disagree, until Install-DFTool has turned them on or off.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()
    if (Test-DFShadowReleased) { return }
    $recorded = (Get-DFMachineRecordState).Tools?[$script:DFShadowTool]?['commands']
    $chosen = $script:DFCommandChosen
    if ((-not $chosen -or -not $chosen.Count) -and -not $recorded) { return }
    # Just done in this shell, which still has the old code: a new one is right.
    if ($script:DFCommandSwitched -or $script:DFShadowTool -in @(Get-DFConfig SkipSetup)) { return }
    $shadowed = @(Get-DFCoreutilsShadowSet)
    if ($shadowed) {
        foreach ($name in @(if ($chosen) { $chosen.Keys })) {
            $taken = $name -in $shadowed
            if ($chosen[$name] -ne $script:DFShadowTool) { if ($taken) { $name } }
            elseif (-not $taken -and $recorded -and $recorded.Contains($name)) { $name }
        }
    }
    # Deleted from Commands: it goes back to what it was.
    foreach ($name in @(if ($recorded) { $recorded.Keys })) { if (-not $chosen -or -not @($chosen.Keys | Where-Object { (Get-DFShadowSwitchName -Name $_) -eq $name })) { $name } }
}

function Write-DFCommandNotice {
    <#
    .SYNOPSIS
        Warns, at the end of a load, that a name in Commands waits for Install-DFTool.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param()
    $names = @(Get-DFCommandPending | Sort-Object -Unique)
    if ($names) { Write-DFCommandWarning -Text "Commands in your config and $($script:DFShadowTool)' code in your profile disagree about $($names -join ', '). Run $(Get-DFNextCommand -For NotSetUp -Name $script:DFShadowTool) to settle it (needs administrator rights)" }
}

# ---- Private/DFCommandMeaning.ps1
#Requires -Version 7.2

# What a command name runs, for whence, which and Get-DFCommandChoice.

function Get-DFCommandMeaning {
    <#
    .SYNOPSIS
        Everything a name could run, in the order the shell looks: the first is what runs when you type it.
    .PARAMETER Name
        The command name.
    .PARAMETER ProgramOnly
        Only programs on PATH.
    .OUTPUTS
        pscustomobject: Name; Type (alias, function, builtin or command); Runs (what it stands for, or the path); Path; Owner; Typed (only in the
        line you type); Body (a function's text).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Name, [switch]$ProgramOnly)
    $meaning = { param($Type, $Runs, $Path, $Owner, $Typed = $false, $Body = '') [pscustomobject]@{ Name = $Name; Type = $Type; Runs = $Runs; Path = $Path; Owner = $Owner; Typed = $Typed; Body = $Body } }
    $escaped = [System.Management.Automation.WildcardPattern]::Escape($Name)
    if (-not $ProgramOnly) {
        # Only where the code is really loaded, unlike the set a load reads from the profile file.
        if ($Name -in @((Get-Variable -Name '__COREUTILS__' -Scope Global -ErrorAction Ignore).Value)) {
            $path = Get-DFShadowProgram -Name $Name
            & $meaning command ($path ? $path : $Name) $path $script:DFShadowTool $true
        }
        $typed = if ($script:DFTypedCommands -is [hashtable] -and (Test-DFTypedLine)) { Get-DFTypedProgram -Name $Name }
        if ($typed) { & $meaning command $typed.Path $typed.Path $script:DFTypedCommands[$Name].Tool.name $true }
        $alias = Get-Alias -Name $escaped -Scope Global -ErrorAction Ignore | Select-Object -First 1
        if ($alias) {
            $target = Get-Command -Name $alias.Definition -CommandType Application -ErrorAction Ignore | Select-Object -First 1
            & $meaning alias $alias.Definition "$($target.Source)" (Get-DFCommandOwner -Name $Name -Definition $alias.Definition)
        }
        if (Test-Path -LiteralPath "function:global:$Name") {
            $function = Get-Item -LiteralPath "function:$Name"
            $made = if ($function.Definition.Contains('$capturedCmd')) { ${script:DFToolAliasLine}?[$Name] }
            & $meaning function ($made ?? $Name) '' (Get-DFCommandOwner -Name $Name -Function $function) $false $function.Definition
        }
        foreach ($cmdlet in @(Get-Command -Name $escaped -CommandType Cmdlet -All -ErrorAction Ignore)) {
            & $meaning builtin $cmdlet.Name '' $(if ("$($cmdlet.Source)" -like 'Microsoft.PowerShell.*') { $script:DFNativeOwner } else { "$($cmdlet.Source)" })
        }
    }
    $programs = @(Get-Command -Name $escaped -CommandType Application, ExternalScript -All -ErrorAction Ignore)
    foreach ($program in $programs) { & $meaning command $program.Source $program.Source '' }
}

function Get-DFShadowProgram {
    <#
    .SYNOPSIS
        The program that Microsoft's code runs for a name.
    .DESCRIPTION
        That code starts a .cmd file outside PATH, which starts this program.
    .PARAMETER Name
        The command name.
    .OUTPUTS
        System.String: its path, or an empty text.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Name)
    $tool = (Import-DFToolDb -Name $script:DFShadowTool)[$script:DFShadowTool]
    $program = if ($tool) { Resolve-DFToolExecutable -Tool $tool }
    $path = if ($program) { Join-Path (Split-Path $program) "$(Get-DFShadowSwitchName -Name $Name).exe" }
    if ($path -and [IO.File]::Exists($path)) { $path } else { '' }
}

function Test-DFTypedLine {
    <#
    .SYNOPSIS
        Whether typed lines pass through DotForge in this shell (Enable-DFTypedLine).
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param()
    $reader = Get-Command -Name PSConsoleHostReadLine -CommandType Function -ErrorAction Ignore | Select-Object -First 1
    [bool]($reader -and $reader.Definition.Contains('$dfConvertLine'))
}

function Get-DFCommandOwner {
    <#
    .SYNOPSIS
        Who made an alias or function: a tool, dotforge, powershell, a module, or you.
    .PARAMETER Name
        Its name.
    .PARAMETER Definition
        What the alias stands for.
    .PARAMETER Function
        The function.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Name, [string]$Definition, [AllowNull()][System.Management.Automation.FunctionInfo]$Function)
    $maker = ${script:DFToolAliasMaker}?[$Name]
    $start = Get-DFPowerShellCommand -Name $Name
    if ($start -and $start.Definition.Trim() -eq $(if ($Function) { $Function.Definition.Trim() } else { $Definition })) { return $script:DFNativeOwner }
    if ($Function) {
        if ($maker -and $Function.Definition.Contains('$capturedCmd')) { return $maker }
        if ("$($Function.Source)" -like 'DotForge*') { return $script:DFOwnOwner }
        if ($Function.Source) { return $Function.Source }
    } else {
        if ($maker -and ${script:DFToolAliasLine}?[$Name] -eq $Definition) { return $maker }
        $picker = ${script:DFPickerMaker}?[$Name]
        if ($picker -eq $Definition -or (Get-DFOwnAlias)[$Name] -eq $Definition) { return $script:DFOwnOwner }
        $module = (Get-Alias -Name $Name -Scope Global -ErrorAction Ignore).Source
        if ($module -like 'DotForge*') { return $script:DFOwnOwner }
        if ($module) { return $module }
    }
    'you'
}

function Get-DFCommandReason {
    <#
    .SYNOPSIS
        Why a name runs what it does, in a few words.
    .PARAMETER Meaning
        Get-DFCommandMeaning's first result.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Meaning)
    $chosen = ${script:DFCommandChosen}?[$Meaning.Name]
    $hooked = $Meaning.Typed -and $Meaning.Owner -eq $script:DFShadowTool -and $Meaning.Name -in @((Get-Variable -Name '__COREUTILS__' -Scope Global -ErrorAction Ignore).Value)
    if ($chosen -and ($chosen -eq $Meaning.Owner -or ($chosen -eq $script:DFNativeOwner -and -not $Meaning.Owner))) { return 'Commands' }
    if ($hooked) { return "its code in your profile$(if ($chosen) { if ($script:DFCommandSwitched) { "; a new shell gives it to $chosen" } else { "; run $(Get-DFNextCommand -For NotSetUp -Name $script:DFShadowTool) to give it to $chosen" } })" }
    if (-not $Meaning.Owner) { return 'first on PATH' }
    $words = @{ you = 'you defined it'; $script:DFOwnOwner = "DotForge's own"; $script:DFNativeOwner = "PowerShell's own" }
    if ($words[$Meaning.Owner]) { return $words[$Meaning.Owner] }
    if (${script:DFSessionToolDb}?[$Meaning.Owner]) { "DotForge's order" } else { "the module $($Meaning.Owner)" }
}

function Find-DFCommandName {
    <#
    .SYNOPSIS
        The command names that match patterns, for whence -m.
    .PARAMETER Pattern
        Wildcard patterns.
    .PARAMETER ProgramOnly
        Only programs on PATH.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string[]]$Pattern, [switch]$ProgramOnly)
    $types = if ($ProgramOnly) { 'Application, ExternalScript' } else { 'Alias, Function, Cmdlet, Application, ExternalScript' }
    $names = foreach ($one in $Pattern) {
        # DotForge's private functions are visible here, and only here.
        Get-Command -Name $one -CommandType $types -ErrorAction Ignore | Where-Object { $_.CommandType -ne 'Function' -or $_.Source -ne 'DotForge' -or (Test-Path -LiteralPath "function:global:$($_.Name)") } |
            ForEach-Object { if ($_.CommandType -eq 'Application') { [IO.Path]::GetFileNameWithoutExtension($_.Name) } else { $_.Name } }
        if (-not $ProgramOnly -and $script:DFTypedCommands -is [hashtable]) { $script:DFTypedCommands.Keys | Where-Object { $_ -like $one } }
    }
    $names | Sort-Object -Unique
}

function Format-DFCommandMeaning {
    <#
    .SYNOPSIS
        One meaning of a name as whence prints it.
    .PARAMETER Meaning
        A Get-DFCommandMeaning result.
    .PARAMETER Flag
        whence's flags, as letters.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Meaning, [AllowEmptyString()][string]$Flag = '')
    $name = $Meaning.Name
    if ($Flag.Contains('w')) { return "${name}: $($Meaning.Type)" }
    $where = $Meaning.Path
    if ($Flag.Contains('s') -and $where) {
        $target = [IO.File]::ResolveLinkTarget($where, $true)
        if ($target) { $where = "$where -> $($target.FullName)" }
    }
    $made = $Meaning.Type -eq 'function' -and $Meaning.Runs -ne $name
    $body = "function $name {$($Meaning.Body)}"
    if ($Flag.Contains('v')) {
        $what = switch ($Meaning.Type) {
            'alias' { "an alias for $($Meaning.Runs)$(if ($where) { " ($where)" })" }
            'function' { if ($made) { "a function that runs $($Meaning.Runs)" } else { 'a function' } }
            'builtin' { 'a PowerShell command' }
            default { "$where$(if ($Meaning.Typed) { ', in the line you type; scripts get PowerShell''s' })" }
        }
        return "$name is $what"
    }
    switch ($Meaning.Type) {
        'command' { return $where ? $where : $Meaning.Runs }
        'function' { if ($Flag.Contains('f') -or ($Flag.Contains('c') -and -not $made)) { return $body } }
        'builtin' { if ($Flag.Contains('c')) { return "${name}: PowerShell command" } }
    }
    if (-not $Flag.Contains('c')) { return $Meaning.Runs }
    if ($made) { "${name}: runs $($Meaning.Runs)" } else { "${name}: aliased to $($Meaning.Runs)" }
}

# ---- Private/DFDirectoryJump.ps1
#Requires -Version 7.2

# Alt+C (directory-jump): the folder list a picker shows, and the move to the
# picked folder. The sources are what the session's tools declare in their role
# blocks (navigation: directories, enter; file-search: directoryScan), so nothing
# here names a tool. Design: docs/superpowers/specs/2026-10-17-directory-jump-design.md.

function Get-DFDirectoryJumpCandidate {
    <#
    .SYNOPSIS
        Streams the folders Alt+C offers: ranked folders first, then a breadth-first scan of the current folder.
    .DESCRIPTION
        First the navigation winner's ranked folders (its "directories"
        command), shown as full paths and marked Ranked: those scoring at least
        DirectoryJumpMinScore (default 3) when the tool declares scores
        (directoriesScored), at most DirectoryJumpRanked (default 10). Then the folders under
        the current folder, one depth at a time up to -Depth, shown relative to
        it: through the file-search tool's "directoryScan" command when one is
        declared, else Get-ChildItem (hidden folders skipped). A folder already
        listed is not listed again (full path, case-insensitive). Items are
        written as they are found, so a picker can show them before the scan
        ends. Outside the file system only the ranked folders are listed.
    .PARAMETER Depth
        How deep to scan. Default: the DirectoryJumpDepth setting, else 6.
    .PARAMETER StopWhen
        Checked between folders, and every 100 ms while a scan command is
        silent; once it returns $true the list ends and a running scan process
        is stopped (the picker has closed).
    .OUTPUTS
        pscustomobject: Shown (the text to show), Path (the folder's full path), Ranked (from the ranked list).
    #>
    [CmdletBinding()]
    param([ValidateRange(1, 64)][int]$Depth = (Get-DFConfig -Key DirectoryJumpDepth -Default 6), [scriptblock]$StopWhen = { $false })
    $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($path in Get-DFRankedDirectory -StopWhen $StopWhen) {
        if (& $StopWhen) { return }
        if ($seen.Add($path)) { [pscustomobject]@{ Shown = $path; Path = $path; Ranked = $true } }
    }
    $location = Get-Location
    if ($location.Provider.Name -ne 'FileSystem') { return }
    # A pipeline, not foreach: foreach would collect the whole scan before the first folder.
    Get-DFScannedDirectory -Root $location.ProviderPath -Depth $Depth -StopWhen $StopWhen | ForEach-Object {
        if ($seen.Add($_.Path)) { [pscustomobject]@{ Shown = $_.Shown; Path = $_.Path; Ranked = $false } }
    }
}

function Invoke-DFStoppableCommand {
    <#
    .SYNOPSIS
        Runs an argv and writes its output lines as they come; a program is stopped once -StopWhen returns $true.
    .DESCRIPTION
        A program (an Application) runs as a process whose output is read line
        by line, checking -StopWhen between lines and every 100 ms while it is
        silent, and is killed when told to stop. Anything else (a function, as
        in tests) is called in the pipeline. Errors write a verbose message and
        end the output.
    .PARAMETER Argv
        The command and its arguments.
    .PARAMETER WorkingDirectory
        Where the program runs.
    .PARAMETER StopWhen
        The stop check.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string[]]$Argv, [string]$WorkingDirectory, [scriptblock]$StopWhen = { $false })
    $application = Get-Command -Name $Argv[0] -CommandType Application -ErrorAction Ignore | Select-Object -First 1
    # Splatted from a variable: an inline @(...) reaches a function as one argument.
    $rest = @($Argv | Select-Object -Skip 1)
    if (-not $application) {
        try { & $Argv[0] @rest 2>$null } catch { Write-Verbose "DotForge: Alt+C: '$($Argv[0])' failed: $($_.Exception.Message)" }
        return
    }
    $startInfo = [System.Diagnostics.ProcessStartInfo]::new($application.Source)
    foreach ($argument in $rest) { $startInfo.ArgumentList.Add($argument) }
    $startInfo.UseShellExecute = $false
    $startInfo.CreateNoWindow = $true
    if ($WorkingDirectory) { $startInfo.WorkingDirectory = $WorkingDirectory }
    $startInfo.RedirectStandardOutput = $true
    $startInfo.RedirectStandardError = $true
    $startInfo.StandardOutputEncoding = [System.Text.UTF8Encoding]::new($false)
    try { $process = [System.Diagnostics.Process]::Start($startInfo) } catch { Write-Verbose "DotForge: Alt+C: couldn't start '$($Argv[0])': $($_.Exception.Message)"; return }
    try {
        $null = $process.StandardError.ReadToEndAsync()
        $next = $process.StandardOutput.ReadLineAsync()
        while ($true) {
            if ($next.Wait(100)) {
                $line = $next.Result
                if ($null -eq $line) { break }
                $line
                $next = $process.StandardOutput.ReadLineAsync()
            }
            if (& $StopWhen) { break }
        }
    } finally {
        if (-not $process.HasExited) { try { $process.Kill($true) } catch { Write-Verbose "DotForge: Alt+C: couldn't stop '$($Argv[0])'" } }
        $process.Dispose()
    }
}

function Get-DFRankedDirectory {
    <#
    .SYNOPSIS
        The navigation winner's ranked folders (its declared "directories" command), as full paths; nothing on failure.
    .DESCRIPTION
        At most DirectoryJumpRanked (default 10), in the tool's order. When
        the tool declares directoriesScored, each line is "<score> <path>" and
        folders scoring below DirectoryJumpMinScore (default 3) are left out.
    .PARAMETER StopWhen
        The stop check (see Get-DFDirectoryJumpCandidate).
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([scriptblock]$StopWhen = { $false })
    $argv = @(Get-DFRoleDeclaration -Role navigation -Field directories)
    if (-not $argv.Count) { return }
    $scored = [bool](Get-DFRoleDeclaration -Role navigation -Field directoriesScored)
    $limit = Get-DFDirectoryJumpNumber -Key DirectoryJumpRanked -Default 10
    $minScore = Get-DFDirectoryJumpNumber -Key DirectoryJumpMinScore -Default 3
    Invoke-DFStoppableCommand -Argv $argv -StopWhen $StopWhen | ForEach-Object {
        $line = ([string]$_).Trim()
        if ($scored) {
            if ($line -notmatch '^(\d+(?:\.\d+)?)\s+(.+)$' -or [double]$Matches[1] -lt $minScore) { return }
            $line = $Matches[2]
        }
        # Canonical, so a root stays a root (C:\, not the drive-relative C:).
        if ($line -and [System.IO.Path]::IsPathRooted($line)) { ConvertTo-DFPath $line }
    } | Select-Object -First ([int]$limit)
}

function Get-DFDirectoryJumpNumber {
    <#
    .SYNOPSIS
        A numeric Alt+C setting, or its default when it's missing or isn't a non-negative number.
    .PARAMETER Key
        The setting.
    .PARAMETER Default
        Its default.
    .OUTPUTS
        System.Double.
    #>
    [CmdletBinding()]
    [OutputType([double])]
    param([Parameter(Mandatory)][string]$Key, [Parameter(Mandatory)][double]$Default)
    $value = Get-DFConfig -Key $Key -Default $Default
    $number = 0.0
    if ([double]::TryParse([string]$value, [System.Globalization.NumberStyles]::Float, [cultureinfo]::InvariantCulture, [ref]$number) -and $number -ge 0) { return $number }
    Write-Verbose "DotForge: $Key '$value' isn't a number of 0 or more; using $Default"
    $Default
}

function Get-DFScannedDirectory {
    <#
    .SYNOPSIS
        The folders under -Root, one depth at a time (all of depth 1, then 2, ...), as Shown/Path items.
    .PARAMETER Root
        The folder to scan (a file-system path).
    .PARAMETER Depth
        The deepest level to list.
    .PARAMETER StopWhen
        The stop check (see Get-DFDirectoryJumpCandidate).
    .OUTPUTS
        pscustomobject: Shown (relative to Root), Path.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Root, [Parameter(Mandatory)][int]$Depth, [scriptblock]$StopWhen = { $false })
    $scan = @(Get-DFRoleDeclaration -Role file-search -Field directoryScan)
    if ($scan.Count) {
        foreach ($level in 1..$Depth) {
            if (& $StopWhen) { return }
            $argv = @($scan | ForEach-Object { ([string]$_).Replace('{depth}', [string]$level) })
            Invoke-DFStoppableCommand -Argv $argv -WorkingDirectory $Root -StopWhen $StopWhen | ForEach-Object {
                $relative = ([string]$_).Trim().TrimEnd('\', '/')
                if ($relative) { [pscustomobject]@{ Shown = $relative; Path = (ConvertTo-DFPath (Join-Path $Root $relative)) } }
            }
        }
        return
    }
    $frontier = @(Get-Item -LiteralPath $Root)
    foreach ($level in 1..$Depth) {
        $next = [System.Collections.Generic.List[object]]::new()
        foreach ($parent in $frontier) {
            if (& $StopWhen) { return }
            foreach ($child in @(Get-ChildItem -LiteralPath $parent.FullName -Directory -ErrorAction Ignore)) {
                if ($child.Name.StartsWith('.') -or $child.Attributes.HasFlag([System.IO.FileAttributes]::Hidden)) { continue }
                $next.Add($child)
                [pscustomobject]@{ Shown = [System.IO.Path]::GetRelativePath($Root, $child.FullName); Path = $child.FullName }
            }
        }
        if (-not $next.Count) { return }
        $frontier = $next
    }
}

function Enter-DFDirectory {
    <#
    .SYNOPSIS
        Moves the shell to a folder: through the navigation winner's "enter" command, else Set-Location -LiteralPath.
    .DESCRIPTION
        The folder is passed as one argument value, never as command text. With
        zoxide that is its cd, so the folder also counts toward its ranking. A
        folder that no longer exists gets one line saying so.
    .PARAMETER Path
        The folder's full path.
    .OUTPUTS
        System.Boolean. Whether the shell moved.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][string]$Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Container)) {
        Write-DFKeyMessage "DotForge: $Path no longer exists"
        return $false
    }
    $enter = Get-DFRoleDeclaration -Role navigation -Field enter
    try {
        if ($enter) { & $enter $Path | Out-Null } else { Set-Location -LiteralPath $Path }
        $true
    } catch {
        Write-DFKeyMessage "DotForge: couldn't change to ${Path}: $($_.Exception.Message)"
        $false
    }
}

# ---- Private/DFGitRole.ps1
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

# ---- Private/DFGitSetting.ps1
#Requires -Version 7.2

# Reading the user's git settings. Git is always asked: they can be in several files.

function Get-DFGitSetting {
    <#
    .SYNOPSIS
        The value git uses for a setting outside any repository, from whichever settings file it is in. Changes nothing.
    .PARAMETER Name
        The setting; more than one when git has several names for it. The first that has a value is the answer.
    .OUTPUTS
        pscustomobject: Status (Set; Unset; NoGit: git isn't installed; Failed: git can't read its settings); Name; Value; Reason (Failed only).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string[]]$Name)
    $result = [pscustomobject]@{ Status = 'Unset'; Name = $Name[0]; Value = ''; Reason = '' }
    # Not 'git': that can be a function or alias of the user's.
    $git = (Get-Command -Name git -CommandType Application -ErrorAction Ignore | Select-Object -First 1).Source
    if (-not $git) { $result.Status = 'NoGit'; return $result }
    $PSNativeCommandUseErrorActionPreference = $false   # "no value" is exit code 1
    foreach ($item in $Name) {
        # From the root of the drive: the settings of the repository you are in don't count.
        $output = @(& $git -C ([IO.Path]::GetPathRoot($HOME)) config --get $item 2>&1)
        if ($LASTEXITCODE -eq 0) { $result.Status = 'Set'; $result.Name = $item; $result.Value = "$($output -join "`n")"; return $result }
        if ($LASTEXITCODE -ne 1) { $result.Status = 'Failed'; $result.Reason = "$($output -join ' ')"; return $result }
    }
    $result
}

function Get-DFGitDeclaration {
    <#
    .SYNOPSIS
        One git setting a tool's record declares (setup.gitConfig), with every name git has for it.
    .PARAMETER Tool
        A normalized tool record.
    .PARAMETER Name
        The setting; all of them when left out.
    .OUTPUTS
        pscustomobject per setting: Name; Value (a template); Names (Name first).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [string]$Name)
    foreach ($item in @(${Tool}?.setup?.gitConfig?.PSObject.Properties)) {
        if (-not $item -or ($Name -and $item.Name -ne $Name)) { continue }
        [pscustomobject]@{ Name = $item.Name; Value = $item.Value.value; Names = [string[]]@(@($item.Name) + @($item.Value.same)) }
    }
}

# ---- Private/DFInstallHost.ps1
#Requires -Version 7.2

function Test-DFElevated {
    <#
    .SYNOPSIS
        Whether this shell runs elevated (as administrator).
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param()
    if (-not $IsWindows) { return (id -u 2>$null) -eq '0' }
    ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Read-DFInstallChoice {
    <#
    .SYNOPSIS
        Asks one install question, showing the default; Enter keeps it. The start of an answer is enough when only one answer starts that way.
    .PARAMETER Prompt
        The question.
    .PARAMETER Options
        The allowed answers.
    .PARAMETER Default
        The answer Enter gives.
    .OUTPUTS
        System.String. One of -Options.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Prompt, [Parameter(Mandatory)][string[]]$Options, [Parameter(Mandatory)][string]$Default)
    while ($true) {
        $a = Read-Host "$Prompt [$($Options -join '/')] (Enter = $Default)"
        if (-not $a) { return $Default }
        $hit = $Options | Where-Object { $_ -eq $a.Trim() } | Select-Object -First 1
        if ($hit) { return $hit }
        $starts = @($Options | Where-Object { $_.StartsWith($a.Trim(), [StringComparison]::OrdinalIgnoreCase) })
        if ($starts.Count -eq 1 -and $a.Trim()) { return $starts[0] }
        Write-Host "  Choose one of: $($Options -join ', ')"
    }
}

# ---- Private/DFLocalOnly.ps1
#Requires -Version 7.2

# While tools are adopted, nothing may be installed or downloaded, whatever a plan said. The code that
# would do it asks here: Invoke-DFManagerCommand, and Request-DFSetupDownload for a setup script.
$script:DFLocalOnly = $false

function Invoke-DFLocalOnly {
    <#
    .SYNOPSIS
        Runs a script block in which DotForge installs, updates, removes and downloads nothing.
    .PARAMETER Script
        What to run.
    .OUTPUTS
        What the script block returns.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][scriptblock]$Script)
    $before = $script:DFLocalOnly
    $script:DFLocalOnly = $true
    try { & $Script } finally { $script:DFLocalOnly = $before }
}

function Test-DFLocalOnly {
    <#
    .SYNOPSIS
        Whether nothing may be installed or downloaded now.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param()
    $script:DFLocalOnly
}

# ---- Private/DFNerdFont.ps1
#Requires -Version 7.2

# Whether icons are on: the NerdFont setting, else whether a Nerd Font is installed.
# Design: docs/superpowers/specs/2026-10-23-fonts-design.md.
# Whether a Nerd Font is installed, read once per session ($null: not read yet).
$script:DFNerdFontPresent = $null
$script:DFNerdFontNoticed = $false
# Whether a tool left its icons out this session (Test-DFIconsOn said no): only then does the load say so.
$script:DFIconsWithheld = $false

function Get-DFFontRegistryEntry {
    <#
    .SYNOPSIS
        The fonts registered for this user and for the machine whose names match a pattern, with their files.
    .DESCRIPTION
        Reads the HKCU and HKLM "Windows NT\CurrentVersion\Fonts" keys, HKCU first.
        A per-user value holds the font file's full path; a machine value holds a
        file name under $Env:windir\Fonts. Only these keys say what survives a
        reboot (fonts loaded with AddFontResource alone are gone after it). A
        machine can list hundreds of fonts, so names are filtered before anything
        else is read, and entries stream (a caller may stop at the first). Nothing
        off Windows.
    .PARAMETER Pattern
        A regex the value name must match.
    .OUTPUTS
        PSCustomObject { Name; Path }.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Pattern)
    if (-not $IsWindows) { return }
    $fontsDir = Join-Path $Env:windir 'Fonts'
    foreach ($hive in [Microsoft.Win32.Registry]::CurrentUser, [Microsoft.Win32.Registry]::LocalMachine) {
        $key = $hive.OpenSubKey('Software\Microsoft\Windows NT\CurrentVersion\Fonts')
        if (-not $key) { continue }
        try {
            foreach ($name in @($key.GetValueNames()) -match $Pattern) {
                $value = [string]$key.GetValue($name)
                if (-not $value) { continue }
                $path = if ([IO.Path]::IsPathRooted($value)) { $value } else { Join-Path $fontsDir $value }
                [pscustomobject]@{ Name = $name; Path = $path }
            }
        } finally { $key.Dispose() }
    }
}

function Get-DFNerdFontFace {
    <#
    .SYNOPSIS
        The faces of the installed Nerd Fonts whose files exist.
    .DESCRIPTION
        Only Nerd Font names (Test-DFNerdFontName) have their file checked, so a
        font deleted by hand without its registry value doesn't count.
    .PARAMETER First
        Stop at the first one: enough to know a Nerd Font is installed.
    .OUTPUTS
        System.String[]: distinct face names, e.g. "Hack Nerd Font".
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param([switch]$First)
    # A cheap regex narrows the names before Test-DFNerdFontName decides. One pipeline,
    # so Select-Object -First stops the registry read at the first installed one.
    $installed = { (Test-DFNerdFontName -Name $_.Name) -and [IO.File]::Exists($_.Path) }
    $entries = if ($First) {
        Get-DFFontRegistryEntry -Pattern '(?i)nerd|nf' | Where-Object $installed | Select-Object -First 1
    } else {
        Get-DFFontRegistryEntry -Pattern '(?i)nerd|nf' | Where-Object $installed
    }
    [string[]]@($entries | ForEach-Object { ConvertTo-DFFontFaceName -Name $_.Name } | Select-Object -Unique)
}

function Test-DFNerdFontPresent {
    <#
    .SYNOPSIS
        True when a Nerd Font is installed, read once per session; always true off Windows, where DotForge can't tell.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param()
    if (-not $IsWindows) { return $true }
    if ($null -eq $script:DFNerdFontPresent) { $script:DFNerdFontPresent = [bool]@(Get-DFNerdFontFace -First).Count }
    $script:DFNerdFontPresent
}
function Test-DFIconsOn {
    <#
    .SYNOPSIS
        True when tools may draw Nerd Font icons: the NerdFont setting, else whether a Nerd Font is installed.
    .DESCRIPTION
        The one place that decides it. Role words, picker previews and records
        marked nerdFont: "required" all follow it.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param()
    $setting = Get-DFConfig NerdFont
    if ($null -ne $setting) { return [bool]$setting }
    # Asked only where icons would be drawn, so a "no" means something was left out.
    $on = Test-DFNerdFontPresent
    if (-not $on) { $script:DFIconsWithheld = $true }
    $on
}

function Reset-DFIconsOn {
    <#
    .SYNOPSIS
        Forgets this session's Nerd Font detection, so the next check reads the registry again.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param()
    $script:DFNerdFontPresent = $null
    $script:DFNerdFontNoticed = $false
    $script:DFIconsWithheld = $false
}

function Get-DFNerdFontChange {
    <#
    .SYNOPSIS
        Whether a Nerd Font is installed now, and whether it appeared since the last load.
    .DESCRIPTION
        Compares with $XDG_STATE_HOME\dotforge\nerd-font.json ({ "present": bool }),
        written only when the answer changes. With no file yet, this load is the
        baseline: NewlyPresent is $false, so a user who already had a Nerd Font
        never hears about it.
    .OUTPUTS
        PSCustomObject { Present; Faces; NewlyPresent }.
    #>
    [CmdletBinding()]
    param()
    $present = Test-DFNerdFontPresent
    $stateFile = Join-Path (Get-DFXdgPath State) 'dotforge' 'nerd-font.json'
    $previous = $null
    if (Test-Path -LiteralPath $stateFile -PathType Leaf) {
        try { $previous = (Get-Content -LiteralPath $stateFile -Raw | ConvertFrom-Json).PSObject.Properties['present']?.Value } catch { $previous = $null }
    }
    if ($previous -ne $present) { Write-DFFileAtomic -Path $stateFile -Value (@{ present = $present } | ConvertTo-Json -Compress) }
    [pscustomobject]@{
        Present      = $present
        # The face names only when they are shown: listing them all costs more than detecting one.
        Faces        = if ($present -and $previous -eq $false) { [string[]]@(Get-DFNerdFontFace) } else { [string[]]@() }
        NewlyPresent = $present -and $previous -eq $false
    }
}

function Write-DFNerdFontNotice {
    <#
    .SYNOPSIS
        At the end of a load, says why icons are off, or names a Nerd Font that has just appeared.
    .DESCRIPTION
        Once per session, Windows only. While no Nerd Font is installed, NerdFont
        isn't set and a requested tool left its icons out, every load warns that
        icons are off and how to fix it. When a Nerd
        Font has appeared since the last load (Get-DFNerdFontChange), a one-time note
        says to select it in the terminal, which DotForge can't do or see.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param()
    if (-not $IsWindows -or $script:DFNerdFontNoticed) { return }
    $script:DFNerdFontNoticed = $true
    $change = Get-DFNerdFontChange
    if ($change.NewlyPresent) {
        # A text font to select: not the symbols-only one, and the plain build before Mono or Propo.
        $faces = @($change.Faces)
        $face = @($faces | Where-Object { $_ -notmatch 'Symbols' -and $_ -notmatch '\b(Mono|Propo|NFM|NFP)$' }) + @($faces | Where-Object { $_ -notmatch 'Symbols' }) + $faces | Select-Object -First 1
        Write-Host "DotForge: Nerd Font installed: $face. Select it as your terminal's font to see icons." -ForegroundColor Cyan
    }
    if (-not $change.Present -and $script:DFIconsWithheld -and $null -eq (Get-DFConfig NerdFont)) {
        Write-Warning 'DotForge: No Nerd Font installed, so icons are off. Run Install-DFNerdFont, or set NerdFont = $true if your terminal already has one.'
    }
}

# ---- Private/DFNotedPackage.ps1
#Requires -Version 7.2

# The package DotForge noted when it installed a tool (package in the machine record, next to source): its id, and its feed when it has one.
# It's written once, with the installation, and never filled in from a tool record later: that one can name another package by then.

function Get-DFPackageListId {
    <#
    .SYNOPSIS
        The names a package manager can list a package under: its id, and the id with its feed.
    .PARAMETER Id
        The package's id.
    .PARAMETER Feed
        The name of its feed, if it has one (a scoop bucket).
    .PARAMETER Block
        The manager's installs block, whose feeds.id forms the second one.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([AllowEmptyString()][AllowNull()][string]$Id, [AllowEmptyString()][AllowNull()][string]$Feed, [AllowNull()][pscustomobject]$Block)
    if (-not $Id) { return }
    $Id
    if ($Feed -and ${Block}?.feeds) { $Block.feeds.id.Replace('{feed}', $Feed).Replace('{id}', $Id) }
}

function Test-DFNotedPackage {
    <#
    .SYNOPSIS
        Whether what a package manager lists is the package DotForge noted when it installed a tool.
    .PARAMETER Entry
        The tool's machine record entry.
    .PARAMETER Found
        Find-DFToolSource's result.
    .OUTPUTS
        System.Boolean. $false for a manager that can't list what it has, and for a note without a package.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([AllowNull()][System.Collections.IDictionary]$Entry, [Parameter(Mandatory)][pscustomobject]$Found)
    $noted = ${Entry}?['package']
    if (-not $noted -or -not $Found.Manager -or -not $Found.Installed -or $Found.Source -ne $Entry['source']) { return $false }
    # A list that names the feed has to name the noted one.
    $feed = $Found.PSObject.Properties['Feed']?.Value
    if ($feed -and $noted['feed'] -and $feed -ne $noted['feed']) { return $false }
    $Found.Id -in @(Get-DFPackageListId -Id $noted['id'] -Feed $noted['feed'] -Block $Found.Block)
}

function Format-DFNotedPackage {
    <#
    .SYNOPSIS
        Where DotForge installed a tool from, as shown to a person: "scoop (bat)", or "scoop" when the package wasn't noted.
    .PARAMETER Entry
        The tool's machine record entry.
    .OUTPUTS
        System.String; empty when DotForge didn't install it.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([AllowNull()][System.Collections.IDictionary]$Entry)
    $source = ${Entry}?['source']
    if (-not $source) { return '' }
    $package = $Entry['package']
    if (-not ${package}?['id']) { return "$source" }
    "$source ($($package['id'])$(if ($package['feed']) { " from $($package['feed'])" }))"
}

# ---- Private/DFOutsideUpdate.ps1
#Requires -Version 7.2

# Updates made by another app (UniGetUI, a plain 'scoop update'): a load notices them by the program's date and
# size, and what they broke is repaired once the prompt waits for input. RepairAtStart = $false turns it off.
# See D41 in docs/superpowers/specs/2026-12-24-tool-setup-design.md.
$script:DFPendingRepair = $null

function Get-DFOutsideUpdate {
    <#
    .SYNOPSIS
        The tools whose program isn't the one the record last saw. Reads one file's date and size per tool, and nothing else.
    .DESCRIPTION
        Only tools with pieces an update could break have such a record. .NET
        calls, not cmdlets: every load runs this.
    .OUTPUTS
        pscustomobject per tool: Name; Now (the file as one text, 'gone' or 'unknown'); Checked (this state was checked
        before, and couldn't be settled); Fresh (seconds old, so its update may still be running).
    #>
    [CmdletBinding()]
    param()
    $entries = (Get-DFMachineRecordState).Tools
    if (-not $entries) { return }
    foreach ($name in $entries.Keys) {
        $seen = $entries[$name]['seen']
        if (-not $seen) { continue }
        $file = if ($seen['file']) { [IO.FileInfo]::new($seen['file']) }
        $now = if (-not $file) { 'unknown' } elseif (-not $file.Exists) { 'gone' } else { "$($file.LastWriteTimeUtc.ToString('o')) $($file.Length)" }
        if ($now -eq $seen['program']) { continue }
        [pscustomobject]@{
            Name = $name; Now = $now; Checked = $now -eq $seen['checked']
            Fresh = $now -notin 'gone', 'unknown' -and [DateTime]::UtcNow - $file.CreationTimeUtc -lt [TimeSpan]::FromSeconds(30)
        }
    }
}

function Start-DFOutsideRepair {
    <#
    .SYNOPSIS
        Before the tools load: corrects this shell's variables for tools another app updated, and notes which to repair after the prompt.
    .DESCRIPTION
        A shell starts with the folder the update wrote for desktop apps, and
        the tool would load with it. Only this shell's copy is changed here.
        Never throws: a load must not stop for this.
    .PARAMETER ToolsPath
        The folder of a record that has none of its own.
    .OUTPUTS
        None.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Changes only this shell.')]
    [CmdletBinding()]
    param([string]$ToolsPath)
    $script:DFPendingRepair = $null
    if (-not (Get-DFConfig RepairAtStart -Default $true)) { return }
    try {
        $updates = @(Get-DFOutsideUpdate)
        if (-not $updates) { return }
        $pending = @($updates | Where-Object { -not $_.Checked -and -not $_.Fresh } | ForEach-Object { $_.Name })
        if ($pending) { $script:DFPendingRepair = [pscustomobject]@{ Names = $pending; ToolsPath = $ToolsPath } }
        $entries = (Get-DFMachineRecordState).Tools
        $names = @($updates | Where-Object { -not $_.Checked -or $_.Now -ne 'gone' } | ForEach-Object { $_.Name } |
                Where-Object { Test-DFOtherVariable -Entry $entries[$_] })
        if (-not $names) { return }   # nearly always, even after an update
        $pathArgs = if ($ToolsPath) { @{ ToolsPath = $ToolsPath } } else { @{} }
        $db = Import-DFToolDb -Name $names @pathArgs 3>$null
        foreach ($name in $names | Where-Object { $db[$_] }) {
            $changed = @(Get-DFUpdateDamage -Tool $db[$name] -Entry $entries[$name] | Where-Object Problem -eq 'changed')
            foreach ($artifact in $entries[$name]['artifacts']) {
                if ($artifact -and $artifact['type'] -eq 'desktopVariable' -and $artifact['name'] -in $changed.Key) {
                    [Environment]::SetEnvironmentVariable($artifact['name'], [Environment]::ExpandEnvironmentVariables($artifact['value']), 'Process')
                }
            }
        }
    } catch { Write-Verbose "DotForge: couldn't check for updates made outside DotForge: $_" }
}

function Test-DFOtherVariable {
    <#
    .SYNOPSIS
        Whether this shell started with another value for a desktop variable DotForge wrote. Compares values, looks at nothing else.
    .PARAMETER Entry
        The tool's machine record entry.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Entry)
    foreach ($artifact in $Entry['artifacts']) {
        if (-not $artifact -or $artifact['type'] -ne 'desktopVariable') { continue }
        $here = [Environment]::GetEnvironmentVariable($artifact['name'], 'Process')
        if ($here -and $here -ne [Environment]::ExpandEnvironmentVariables($artifact['value'])) { return $true }
    }
    $false
}

function Register-DFIdleRepair {
    <#
    .SYNOPSIS
        Runs Invoke-DFIdleRepair once, when the prompt first waits for input. Does nothing when no tool needs it.
    .DESCRIPTION
        PSReadLine raises this event only while the line is empty, so it never
        interrupts typing. A shell without a prompt never raises it: the next
        one with a prompt repairs. The event doesn't pass data on, so the
        action finds the module by name.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param()
    if (-not $script:DFPendingRepair) { return }
    Register-EngineEvent -SourceIdentifier PowerShell.OnIdle -MaxTriggerCount 1 -SupportEvent -Action {
        $module = Get-Module DotForge | Select-Object -First 1
        if ($module) { & $module { Invoke-DFIdleRepair } }
    }
}

function Invoke-DFIdleRepair {
    <#
    .SYNOPSIS
        Repairs the tools Start-DFOutsideRepair noted, and prints what it did above a fresh prompt.
    .OUTPUTS
        None. Nothing is printed when there is nothing to say.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'Console text shown above the prompt.')]
    [CmdletBinding()]
    param()
    $pending = $script:DFPendingRepair
    $script:DFPendingRepair = $null
    if (-not $pending) { return }
    # Collected first: the cursor is on the prompt line.
    $said = @(try {
        # Into this function's scope, like Update-DFTool: only an update pays for this code.
        foreach ($setupFile in Get-DFSetupFile) { . $setupFile }
        Repair-DFOutsideUpdate -Name $pending.Names -ToolsPath $pending.ToolsPath 3>&1 6>&1
    } catch { "DotForge: couldn't check what an update outside DotForge changed ($($_.Exception.Message)). Get-DFToolStatus shows what is missing." })
    if (-not $said) { return }
    Write-Host ''
    foreach ($line in $said) {
        $color = if ($line -is [System.Management.Automation.InformationRecord]) { $line.MessageData.ForegroundColor }
        if ($line -is [System.Management.Automation.WarningRecord]) { Write-Warning $line.Message }
        elseif ($null -ne $color) { Write-Host "$line" -ForegroundColor $color }
        else { Write-Host "$line" }
    }
    Update-DFPromptLine
}

function Update-DFPromptLine {
    <#
    .SYNOPSIS
        Draws the prompt again on the cursor's line, after text was printed while it waited for input.
    .OUTPUTS
        None.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Only draws.')]
    [CmdletBinding()]
    param()
    $readLine = 'Microsoft.PowerShell.PSConsoleReadLine' -as [type]
    if ($readLine) { $readLine::InvokePrompt($null, [Console]::CursorTop) }   # without the row, it draws over the text
}

function Open-DFRepairLock {
    <#
    .SYNOPSIS
        Claims the right to repair, so that no other shell repairs at the same time, or while an update runs.
    .DESCRIPTION
        An open file, like tools.lock, that disappears when it's closed or the
        shell ends. Not that lock itself: a repair changes the record, which
        needs it.
    .PARAMETER TimeoutMilliseconds
        How long to wait for another shell. 0: don't.
    .OUTPUTS
        System.IO.FileStream to dispose; nothing when another shell has it.
    #>
    [CmdletBinding()]
    param([int]$TimeoutMilliseconds = 0)
    $path = Join-Path (Split-Path (Get-DFMachineRecordPath) -Parent) 'repair.lock'
    $waited = [Diagnostics.Stopwatch]::StartNew()
    while ($true) {
        try { return [IO.FileStream]::new($path, [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None, 1, [IO.FileOptions]::DeleteOnClose) }
        catch [IO.IOException], [UnauthorizedAccessException] {
            if ($waited.ElapsedMilliseconds -ge $TimeoutMilliseconds) { return }
            Start-Sleep -Milliseconds 50
        }
    }
}

# ---- Private/DFPieceOrigin.ps1
#Requires -Version 7.2

# Whose a thing is that a tool's record notes. DotForge changes and removes only what it made and what is still as it left it, so everything that updates,
# removes or hands over such a thing asks here. What was there already, and what an older note doesn't say, is never DotForge's.
# See docs/superpowers/specs/2027-01-01-install-notes-design.md (C3, C8).

function Get-DFPieceStamp {
    <#
    .SYNOPSIS
        When a file or link was made, a file last written, and where it really is, as one text: another file with the same content has other dates.
    .DESCRIPTION
        The place without links counts too. A folder keeps its files' dates when
        you move it into your dotfiles and leave a link in its place, and then
        the files are yours to change.
    .PARAMETER Path
        A full path. The dates are the link's own when it is one.
    .PARAMETER Link
        It's a link: only when it was made.
    .OUTPUTS
        System.String; empty when nothing is there.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Path, [switch]$Link)
    $file = [IO.FileInfo]::new($Path)
    if ([int]$file.Attributes -eq -1) { return '' }
    # Its folder's: what the link itself leads to is compared on its own.
    $folder = Get-DFRealPath -Path ([IO.Path]::GetDirectoryName($Path))
    # Never a date alone: read back from JSON, that would be a date and not this text.
    "$(if ($Link) { "made $($file.CreationTimeUtc.ToString('o'))" } else { "$($file.CreationTimeUtc.ToString('o')) $($file.LastWriteTimeUtc.ToString('o'))" }) in $folder"
}

function Get-DFPieceOrigin {
    <#
    .SYNOPSIS
        Whose a noted file, link or git line is. Changes nothing.
    .DESCRIPTION
        Only Made may be changed or removed. A git line has no date, and whether
        it's still there is git's to say: Made, Found or Unknown.
    .PARAMETER Artifact
        An artifact of a machine record entry: deployed, link, seed or gitInclude.
    .OUTPUTS
        System.String. Made: DotForge made it, and it's as DotForge left it. Found: it was there already. Unknown: an older note that doesn't say.
        Edited: DotForge made it, and its content is another now. Replaced: something else is in its place. Gone. Unreachable: nobody can look right now.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Artifact)
    $type = $Artifact['type']
    $made = if ($type -eq 'seed') { $Artifact['created'] } else { $Artifact['made'] }
    $answer = if ($null -eq $made) { 'Unknown' } elseif ($made) { 'Made' } else { 'Found' }
    if ($type -notin 'deployed', 'link', 'seed') { return $answer }
    $path = "$($Artifact['path'])"
    $target = Get-DFToolLinkTarget -Path $path
    if (-not $target -and -not (Test-Path -LiteralPath $path)) { return $(if (Test-DFPathGone -Path $path) { 'Gone' } else { 'Unreachable' }) }
    if ($type -eq 'seed') { return $answer }
    if ($type -eq 'link') {
        if (-not $target -or $target -ne (ConvertTo-DFPath $Artifact['target'])) { return 'Replaced' }
        # An older note says "made" for a link of yours that led there already, so without a date it proves nothing.
        if ($answer -eq 'Made' -and -not $Artifact['stamp']) { return 'Unknown' }
    } else {
        $hash = (Get-FileHash -LiteralPath $path -ErrorAction Ignore)?.Hash
        if (-not $hash) { return 'Unreachable' }
        if ($answer -ne 'Found' -and $hash -ne $Artifact['hash']) { return 'Edited' }
    }
    if ($answer -eq 'Made' -and (Get-DFPieceStamp -Path $path -Link:($type -eq 'link')) -ne $Artifact['stamp']) { return 'Replaced' }
    $answer
}

function Format-DFPieceOrigin {
    <#
    .SYNOPSIS
        Why a file isn't DotForge's, as a sentence without a period.
    .PARAMETER Origin
        Get-DFPieceOrigin's answer.
    .PARAMETER Tool
        The tool.
    .PARAMETER Many
        It's about several files.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Origin, [Parameter(Mandatory)][string]$Tool, [switch]$Many)
    $it, $was, $them = if ($Many) { 'they', 'were', 'them' } else { 'it', 'was', 'it' }
    switch ($Origin) {
        'Found' { "$it $was there when DotForge set $Tool up" }
        'Replaced' { "$it $was moved or replaced after DotForge put $them there" }
        'Edited' { "$it $was changed after DotForge put $them there" }
        default { "it isn't noted who made $them" }
    }
}

# ---- Private/DFRelease.ps1
#Requires -Version 7.2

# A tool you released: DotForge doesn't manage it on this PC, and nothing brings it back until you name it again.
# The machine record keeps a note of it in the field released, which is what counts: a setup that starts over the tool,
# fails or is cut off changes the state, and the note stays until the tool is ready.
# See docs/superpowers/specs/2027-01-01-release-tools-design.md (R2, R12).

function Test-DFReleasedEntry {
    <#
    .SYNOPSIS
        Whether an entry is of a tool you released.
    .DESCRIPTION
        One that is managed isn't, whatever the note says: an older DotForge
        doesn't know the note, and leaves it there when it sets the tool up.
    .PARAMETER Entry
        The tool's machine record entry.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([AllowNull()][System.Collections.IDictionary]$Entry)
    [bool]$Entry -and [bool]$Entry['released'] -and -not (Test-DFManagedEntry -Entry $Entry)
}

function Get-DFReleasedTool {
    <#
    .SYNOPSIS
        The tools you released on this PC.
    .OUTPUTS
        System.String[].
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param()
    $tools = (Get-DFMachineRecordState).Tools
    if (-not $tools) { return }
    @(foreach ($name in $tools.Keys) { if (Test-DFReleasedEntry -Entry $tools[$name]) { $name } }) | Sort-Object
}

function Set-DFEntryReleased {
    <#
    .SYNOPSIS
        Makes an entry the note of a release. Everything else DotForge noted about the tool goes, and with it every claim to an installation.
    .PARAMETER Entry
        The entry, inside Update-DFMachineRecord.
    .PARAMETER Stayed
        What DotForge changed and left in place: { what, why }, in words.
    .PARAMETER File
        Your settings and data, as paths.
    .PARAMETER Line
        What to add to your PowerShell profile, so that the program finds them, and starts, without DotForge.
    .PARAMETER Account
        The commands that do it for programs you don't start from PowerShell.
    .PARAMETER Note
        What no line can do, as sentences.
    .OUTPUTS
        None.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Edits the table it is given.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Entry, [AllowEmptyCollection()][object[]]$Stayed = @(), [AllowEmptyCollection()][string[]]$File = @(), [AllowEmptyCollection()][string[]]$Line = @(),
        [AllowEmptyCollection()][string[]]$Account = @(), [AllowEmptyCollection()][string[]]$Note = @())
    $released = [ordered]@{ at = [DateTime]::UtcNow.ToString('o') }
    if ($Stayed) { $released['stayed'] = $Stayed }
    if ($File) { $released['files'] = $File }
    if ($Line) { $released['lines'] = $Line }
    if ($Account) { $released['account'] = $Account }
    if ($Note) { $released['notes'] = $Note }
    $Entry.Clear()
    $Entry['state'] = 'released'
    $Entry['released'] = $released
}

function Format-DFNotedDate {
    <#
    .SYNOPSIS
        A noted time as a day in your time zone, yyyy-MM-dd. Empty when there is none.
    .PARAMETER Value
        The time: a text, or the date that reading JSON made of it.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([AllowNull()]$Value)
    $at = $Value -as [datetime]
    if ($at) { $at.ToLocalTime().ToString('yyyy-MM-dd', [cultureinfo]::InvariantCulture) } else { '' }
}

function Format-DFReleased {
    <#
    .SYNOPSIS
        "you released it on 2027-01-01": a text that follows the tool's name.
    .PARAMETER Entry
        Its machine record entry.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Entry)
    $day = Format-DFNotedDate -Value $Entry['released']?['at']
    "you released it$(if ($day) { " on $day" })"
}

function Join-DFNameList {
    <#
    .SYNOPSIS
        Names as you'd say them: bat; bat and eza; bat, delta and eza.
    .PARAMETER Name
        The names.
    .PARAMETER Word
        What goes before the last one.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][AllowEmptyCollection()][string[]]$Name, [string]$Word = 'and')
    if ($Name.Count -lt 2) { return "$Name" }
    "$($Name[0..($Name.Count - 2)] -join ', ') $Word $($Name[-1])"
}

function Write-DFReleaseNotice {
    <#
    .SYNOPSIS
        Says once, in one line, which tools your config asks for though you released them.
    .DESCRIPTION
        Not one that only another tool needs: that tool's own line says so.
    .PARAMETER Status
        This session's statuses.
    .OUTPUTS
        None. A warning.
    #>
    [CmdletBinding()]
    param([AllowEmptyCollection()][object[]]$Status = @())
    $asked = @($Status | Where-Object { $_.State -eq 'Released' -and -not $_.Warned -and ($_.RequestedBy -eq 'Tools' -or $_.RequestedBy -like '+*') })
    if (-not $asked) { return }
    foreach ($tool in $asked) { $tool.Warned = $true }
    $what = if ($asked.Count -gt 8) { "$($asked.Count) tools" } else { Join-DFNameList -Name @($asked.Name | Sort-Object) }
    $rest = if ($asked.Count -eq 1) { "it. It isn't loaded" } else { "them. They aren't loaded" }
    Write-Warning "DotForge: you released $what, and your config still asks for $rest`: Get-DFToolStatus -Released says what you can do."
}

# ---- Private/DFRunningProgram.ps1
#Requires -Version 7.2

# A tool DotForge itself runs in (PowerShell). Its update or removal would need this very program to
# close: scoop refuses, and an installer could end the session, and an SSH connection with it.

function Get-DFSessionProgram {
    <#
    .SYNOPSIS
        The full path of the program this session runs in. The place tests stand in for.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()
    [Environment]::ProcessPath
}

function Test-DFRunningProgram {
    <#
    .SYNOPSIS
        Whether a tool is the program this session runs in. Another copy of it counts too: a package manager may use it.
    .PARAMETER Tool
        A normalized tool record.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][pscustomobject]$Tool)
    $Tool.type -eq 'exe' -and [IO.Path]::GetFileName("$(Get-DFSessionProgram)") -eq $Tool.executable
}

function Format-DFManagerCommand {
    <#
    .SYNOPSIS
        The command a person types to update or remove a package themselves.
    .PARAMETER Block
        The manager's installs block.
    .PARAMETER Operation
        update or remove.
    .PARAMETER Id
        The package's id.
    .OUTPUTS
        System.String; empty when the manager has no such command.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Block, [Parameter(Mandatory)][ValidateSet('update', 'remove')][string]$Operation, [Parameter(Mandatory)][string]$Id)
    $command = $Block.$Operation
    if ($command -is [pscustomobject] -and $command.PSObject.Properties['function']?.Value) {
        $arguments = foreach ($argument in $command.PSObject.Properties['args']?.Value.PSObject.Properties) { if ($argument.Value -is [string]) { "-$($argument.Name) $($argument.Value.Replace('{id}', $Id))" } elseif ($argument.Value -eq $true) { "-$($argument.Name)" } }
        return @($command.function) + @($arguments) -join ' '
    }
    if (-not $command -or @($command)[0] -isnot [string]) { return '' }
    (Expand-DFInstallArgv -Template @($command) -Values @{ ids = @($Id) }) -join ' '
}

function Format-DFRunningProgramHint {
    <#
    .SYNOPSIS
        How to update or remove the program this session runs in, from outside it.
    .PARAMETER Tool
        A normalized tool record.
    .PARAMETER Found
        Find-DFToolSource's result; without a manager, no command is named.
    .PARAMETER Operation
        update or remove.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][pscustomobject]$Tool,
        [Parameter(Mandatory)][pscustomobject]$Found,
        [Parameter(Mandatory)][ValidateSet('update', 'remove')][string]$Operation
    )
    $command = if ($Found.Manager) { Format-DFManagerCommand -Block $Found.Block -Operation $Operation -Id $Found.Id }
    $how = if ($command) { $command } else { "$Operation it there" }
    $admin = if ($command -and $Found.Block.elevate) { ' as administrator' }
    "DotForge runs in it. Close every $($Tool.executable), then in cmd$($admin): $how"
}

function Get-DFInUseReason {
    <#
    .SYNOPSIS
        Why a tool can't be updated or removed right now: this session runs in it, or it is a multiplexer with sessions. Empty when it can.
    .PARAMETER Tool
        A normalized tool record.
    .PARAMETER Found
        Find-DFToolSource's result.
    .PARAMETER Operation
        update or remove.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][pscustomobject]$Tool,
        [Parameter(Mandatory)][pscustomobject]$Found,
        [Parameter(Mandatory)][ValidateSet('update', 'remove')][string]$Operation
    )
    if (Test-DFRunningProgram -Tool $Tool) { return Format-DFRunningProgramHint -Tool $Tool -Found $Found -Operation $Operation }
    if (-not (Get-DFSessionBlock -Tool $Tool)) { return '' }
    try { $sessions = @(Get-DFToolSession -Tool $Tool | Where-Object State -ne 'Stopped') } catch { return "$_. End its sessions first" }
    if (-not $sessions) { return '' }
    "it has running sessions ($($sessions.Name -join ', ')). End them first: $(@($sessions | ForEach-Object { "muxk $($_.Name) -With $($Tool.name)" }) -join '; ')"
}

# ---- Private/DFSessionConfig.ps1
#Requires -Version 7.2

# The session's configuration: the hashtable passed to Start-DFSession -Config,
# stored here once and read only through Get-DFConfig. Nothing reads a global
# $DFConfig. Before Start-DFSession runs (e.g. a script importing DotForge only
# for its helpers), every read returns its default.
$script:DFSessionConfig = @{}

# Every key DotForge or a companion reads. tests/DFSessionConfig.Tests.ps1 fails
# when code reads a key that is missing here. Value: a one-line description.
$script:DFConfigKeys = [ordered]@{
    Tools              = 'Tools and +groups to configure (Start-DFSession)'
    ExcludeTools       = 'Tools and +groups removed from Tools'
    Defaults           = 'Role -> preferred tool'
    SigningKey         = 'The key that signs your commits, for the commit-signing role: a GPG key id, or the path of a public SSH key'
    Theme              = 'Shared theme name'
    SkipSetup          = 'Tools whose one-time setup never runs'
    ExistingData       = 'Tool (or ''*'') -> what a setup does with data the tool already has: Ask, Follow, KeepXdg or Skip'
    DesktopConfig      = 'Whether a setup writes the variables and Path folders desktop apps need to the Windows user environment (default $true)'
    RepairAtStart      = 'Whether a new shell puts back what an update made outside DotForge broke, after the prompt appears (default $true)'
    SkipConflictCheck  = 'Skip the coreutils shadowing check'
    Commands           = 'Command name -> the tool that gets it, powershell or dotforge'
    ShimsPath          = 'Folder New-DFShim writes to'
    InstallVia          = 'Tool -> source to install it from (beats everything, including IncludeSources and ExcludeSources)'
    InstallOrder        = 'Preferred source order for Install-DFTool (ordering only)'
    IncludeSources      = 'The only sources Install-DFTool uses, registries included (unless InstallVia names another)'
    ExcludeSources      = 'Sources Install-DFTool never uses (unless InstallVia names one)'
    NerdFont           = 'Icons: $true on, $false off; unset detects an installed Nerd Font (Windows)'
    ShowBanner         = 'Show the startup banner (fastfetch, drive health, public IP)'
    BannerLineDelay    = 'Milliseconds between banner lines; 0 prints at once'
    BannerWait         = 'Longest wait, in ms, for an unfinished banner part'
    BannerClear        = 'Clear the screen before the banner; $false keeps scrollback'
    BatTheme           = 'bat theme'
    DeltaTheme         = 'delta theme'
    EzaTheme           = 'eza theme (dates, sizes, permissions)'
    FzfTheme           = 'fzf theme'
    GlowTheme          = 'glow theme'
    HerdrTheme         = 'herdr theme'
    PsmuxTheme         = 'psmux theme'
    TmuxTheme          = 'tmux theme'
    ZellijTheme        = 'zellij theme'
    LsdTheme           = 'lsd theme (dates, sizes, permissions)'
    GumTheme           = 'gum theme (GUM_* colors)'
    MdcatTheme         = 'mdcat theme'
    MdvTheme           = 'mdv theme'
    MoorTheme          = 'moor theme'
    OvTheme            = 'ov theme (passed with --config unless you have your own ov config)'
    SkimTheme          = 'skim theme'
    DirectoryJumpMinScore = 'lowest zoxide score Alt+C lists (default 3)'
    DirectoryJumpRanked = 'most ranked (zoxide) folders Alt+C lists (default 10)'
    DirectoryJumpDepth = 'how deep Alt+C scans below the current folder (default 6)'
    BrootTheme         = 'broot skin (a catppuccin flavor, or a skin file of your own)'
    StarshipTheme      = 'starship palette (a catppuccin flavor; applied to a copy of your starship.toml)'
    ClaudeTheme        = 'Claude Code theme (a catppuccin flavor through the claude-themes plugin, custom:<plugin>:<theme>, or one of Claude''s own)'
    OhMyPoshTheme      = 'oh-my-posh theme (a catppuccin flavor; used when you have no config of your own)'
    ProcsTheme         = 'procs color theme (dark or light, from Theme)'
    BtopTheme          = 'btop catppuccin flavor named in the setup note (btop.conf is yours)'
    DufTheme           = 'duf theme (dark or light, from Theme)'
    BottomTheme        = 'bottom built-in theme (default, default-light, gruvbox, nord, ...; from Theme)'
    PecoTheme          = 'peco theme (seeded into its config.json once)'
    TelevisionTheme    = 'television theme (seeded into its config.toml once; edit ui.theme there to change it)'
    TealdeerTheme      = 'tealdeer colors (seeded into its config.toml once)'
    TlrcTheme          = 'tlrc colors (seeded into its config.toml once)'
    VividTheme         = 'vivid (LS_COLORS) theme'
    PSReadLineTheme    = 'PSReadLine theme'
    PSReadLineEditMode = 'PSReadLine edit mode'
    DotenvSafeMode     = 'ps-dotenv safe mode'
    DotenvApprovedDirs = 'Folders ps-dotenv may load .env files from'
}

# Keys that existed before and what replaced them: a text, or a script that makes one from the old value.
$script:DFRemovedConfigKeys = @{
    PackageManagerOrder = 'use InstallOrder (sources, ordering only) and ExcludeSources'
    SkipTools      = 'list the tools you want in Tools, and unwanted members of a +group in ExcludeTools'
    IgnoreConflicts = { param($Value) "use Commands = @{ $(@($Value | ForEach-Object { "$_ = 'coreutils'" }) -join '; ') }" }
    CompletionMode = "set Defaults['tab-completion'] = 'inshellisense' to use inshellisense"
}

function Get-DFRemovedSettingText {
    <#
    .SYNOPSIS
        For a setting that was removed: that it was, and what to use now.
    .PARAMETER Key
        The setting.
    .PARAMETER Value
        Its value in the config.
    .OUTPUTS
        System.String; nothing for a setting that never was one.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Key, [AllowNull()][object]$Value)
    if (-not $script:DFRemovedConfigKeys.ContainsKey($Key)) { return }
    $instead = $script:DFRemovedConfigKeys[$Key]
    if ($instead -is [scriptblock]) { $instead = & $instead $Value }
    "'$Key' was removed — $instead"
}

function Set-DFSessionConfig {
    <#
    .SYNOPSIS
        Validates a configuration hashtable and stores a copy as the session's configuration.
    .DESCRIPTION
        Called by Start-DFSession. An unknown key warns, suggesting the known
        key it most likely misspells; a key that was removed warns with what
        replaced it. Warnings never stop the session. The stored copy is
        shallow: later changes to the caller's hashtable don't affect it.
    .PARAMETER Config
        The configuration passed to Start-DFSession -Config.
    .PARAMETER FromFile
        It came from the config file, so Sync-DFTool reads that file again.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Config, [switch]$FromFile)
    $known = [string[]]$script:DFConfigKeys.Keys
    foreach ($key in $Config.Keys) {
        if ($script:DFConfigKeys.Contains($key)) { continue }
        $removed = Get-DFRemovedSettingText -Key $key -Value $Config[$key]
        if ($removed) { Write-Warning "DotForge: config key $removed."; continue }
        $suggestion = Get-DFFieldSuggestion -Name $key -Known $known
        $hint = if ($suggestion) { " — did you mean '$suggestion'?" } else { ' (ignored)' }
        Write-Warning "DotForge: unknown config key '$key'$hint"
    }
    $script:DFSessionConfig = Copy-DFConfigValue $Config
    # Everything that reads Defaults expects a table. Get-DFConfigProblem still says what was wrong with it.
    $defaults = $script:DFSessionConfig['Defaults']
    $script:DFDefaultsMistake = $null -ne $defaults -and $defaults -isnot [System.Collections.IDictionary]
    if ($script:DFDefaultsMistake) {
        $script:DFSessionConfig.Remove('Defaults')
        Write-Warning "DotForge: $script:DFDefaultsText. It's ignored."
    }
    $script:DFConfigProblem = $null
    $script:DFConfigMistake = $null
    Set-DFConfigOrigin -FromFile:$FromFile
}

function Set-DFConfigOrigin {
    <#
    .SYNOPSIS
        Notes that Start-DFSession ran, and where its settings came from, usable or not.
    .PARAMETER FromFile
        The config file. Without it: Start-DFSession -Config.
    .OUTPUTS
        None.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Changes only session state.')]
    [CmdletBinding()]
    param([switch]$FromFile)
    $script:DFSessionConfigured = $true
    $script:DFConfigFromFile = [bool]$FromFile
}

function Get-DFConfigFilePath {
    <#
    .SYNOPSIS
        Returns the path of the config file Start-DFSession reads without -Config.
    .DESCRIPTION
        $XDG_CONFIG_HOME/dotforge/config.psd1 (~/.config/dotforge/config.psd1
        when XDG_CONFIG_HOME is unset). The file needn't exist.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    param()
    ConvertTo-DFPath (Join-Path (Get-DFXdgPath Config) 'dotforge' 'config.psd1')
}

function New-DFConfigProblem {
    <#
    .SYNOPSIS
        One mistake in the configuration.
    .PARAMETER Kind
        NoFile, Unreadable, Tools (not a list of names, or misspelled), Name (an unknown tool or group) or Setting.
    .PARAMETER Text
        What is wrong.
    .PARAMETER Fix
        What to do about it. Only for the ones that stop a load.
    .PARAMETER Where
        The file and line, or what was passed.
    .OUTPUTS
        pscustomobject: Kind; Text; Fix; Where.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Makes an object.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Kind, [Parameter(Mandatory)][string]$Text, [string]$Fix, [string]$Where)
    [pscustomobject]@{ Kind = $Kind; Text = $Text; Fix = $Fix; Where = $Where }
}

function Read-DFConfigFile {
    <#
    .SYNOPSIS
        Reads the config file, or says what keeps it from being read.
    .DESCRIPTION
        The file is a PowerShell data file (Import-PowerShellDataFile): the same
        keys as Start-DFSession -Config, comments allowed, no code. Never
        throws: a mistake in it must not stop a shell from starting.
    .OUTPUTS
        pscustomobject: Config (System.Collections.Hashtable); Problem (New-DFConfigProblem's result). One of them is $null.
    #>
    [CmdletBinding()]
    param()
    $path = Get-DFConfigFilePath
    $shown = Format-DFHomePath $path
    $problem = $null
    $config = $null
    if (-not [IO.File]::Exists($path)) {
        $problem = New-DFConfigProblem -Kind NoFile -Text "there is no config file at $shown" -Fix "Make $shown with the tools you want, for example: @{ Tools = @('+core', '+manual') }" -Where $shown
    } else {
        try { $config = Import-PowerShellDataFile -LiteralPath $path -ErrorAction Stop }
        catch {
            # The parser says on which line; the error above it only that something is wrong.
            $mistakes = $null
            $why = ($_.Exception.Message -split "`r?`n")[0]
            $fix = 'Correct the file'
            try {
                $content = [IO.File]::ReadAllText($path)
                $null = [System.Management.Automation.Language.Parser]::ParseInput($content, [ref]$null, [ref]$mistakes)
            } catch {
                $why = $_.Exception.InnerException ? $_.Exception.InnerException.Message : $_.Exception.Message
                $fix = 'Make sure DotForge can open it'
            }
            $first = $mistakes | Select-Object -First 1
            $text = if ($first) { $first.Message } else { "can't read it: $why" }
            # Something that's never closed is reported at the very end, often an empty line: name the last one with text.
            $line = if ($first) { [Math]::Min($first.Extent.StartLineNumber, $content.TrimEnd().Split("`n").Count) }
            $problem = New-DFConfigProblem -Kind Unreadable -Text $text -Fix $fix -Where "$shown$(if ($line) { ", line $line" })"
        }
        if (-not $problem -and $config -isnot [System.Collections.IDictionary]) {
            $config = $null
            $problem = New-DFConfigProblem -Kind Unreadable -Text 'it has no settings in it' -Fix "Put your settings in one @{ }, for example: @{ Tools = @('+core', '+manual') }" -Where $shown
        }
    }
    [pscustomobject]@{ Config = $config; Problem = $problem }
}

function Get-DFToolsProblem {
    <#
    .SYNOPSIS
        What keeps the Tools setting from saying which tools you want: it's misspelled, or isn't a list of names.
    .DESCRIPTION
        An unknown name in the list isn't one: the other tools still load. With
        a real Tools next to a misspelled one, the real one counts.
    .PARAMETER Config
        The settings.
    .PARAMETER Where
        Where they came from, for the message.
    .OUTPUTS
        New-DFConfigProblem's result, or nothing.
    #>
    [CmdletBinding()]
    param([AllowNull()][System.Collections.IDictionary]$Config, [string]$Where)
    $example = "Write it as Tools = @('+core', 'bat')"
    if ($null -eq $Config) { return New-DFConfigProblem -Kind Tools -Text 'there are no settings in it' -Fix "Pass your settings, for example: @{ Tools = @('+core', 'bat') }" -Where $Where }
    if ($Config.Contains('Tools')) {
        $value = $Config['Tools']
        if ($value -is [string] -or ($value -is [System.Collections.IEnumerable] -and $value -isnot [System.Collections.IDictionary])) { return }
        return New-DFConfigProblem -Kind Tools -Text 'Tools has to be a tool name or a list of them' -Fix $example -Where $Where
    }
    foreach ($key in $Config.Keys) {
        if ($script:DFConfigKeys.Contains($key) -or $script:DFRemovedConfigKeys.ContainsKey($key)) { continue }
        if ((Get-DFFieldSuggestion -Name $key -Known ([string[]]$script:DFConfigKeys.Keys)) -eq 'Tools') {
            return New-DFConfigProblem -Kind Tools -Text "'$key' isn't a setting. Did you mean 'Tools'?" -Fix "Change '$key' to Tools" -Where $Where
        }
    }
}

function Use-DFSessionConfig {
    <#
    .SYNOPSIS
        Makes the settings passed, or the config file's, the session's. With a mistake that leaves the tools you want unknown, returns it and changes nothing.
    .DESCRIPTION
        An open shell keeps the settings it has then, as it keeps its tools.
    .PARAMETER Config
        The configuration passed to Start-DFSession -Config. Left out: the config file is read.
    .OUTPUTS
        New-DFConfigProblem's result, or nothing.
    #>
    [CmdletBinding()]
    param([AllowNull()][System.Collections.IDictionary]$Config)
    $fromFile = -not $PSBoundParameters.ContainsKey('Config')
    $where = 'the settings passed to Start-DFSession -Config'
    $problem = $null
    if ($fromFile) {
        $read = Read-DFConfigFile
        $Config = $read.Config
        $problem = $read.Problem
        $where = Format-DFHomePath (Get-DFConfigFilePath)
    }
    if (-not $problem) { $problem = Get-DFToolsProblem -Config $Config -Where $where }
    $script:DFConfigProblem = $problem
    $script:DFConfigMistake = $null
    if ($problem) { return $problem }
    Set-DFSessionConfig -Config $Config -FromFile:$fromFile
}

function Get-DFConfigProblem {
    <#
    .SYNOPSIS
        Every mistake in the configuration in use. While there is one, nothing is offered for uninstall and no git setting is put back.
    .DESCRIPTION
        A mistake must never look like a request to remove something. So this
        also covers the ones a load works around: an unknown tool, group,
        setting or role. Worked out once per configuration.
    .PARAMETER KnownTools
        Every tool name DotForge has a record for. Default: the session's.
    .OUTPUTS
        New-DFConfigProblem's results.
    #>
    [CmdletBinding()]
    param([AllowEmptyCollection()][string[]]$KnownTools)
    if ($script:DFConfigProblem) { return $script:DFConfigProblem }
    if ($null -ne $script:DFConfigMistake -and -not $KnownTools) { return $script:DFConfigMistake }
    if (-not $KnownTools) {
        $pathArgs = if ($script:DFSessionToolsPath) { @{ ToolsPath = $script:DFSessionToolsPath } } else { @{} }
        $KnownTools = @(Get-DFToolNames @pathArgs)
    }
    $script:DFConfigMistake = @(Get-DFConfigMistake -Config $script:DFSessionConfig -KnownTools $KnownTools -NoDefaults:$script:DFDefaultsMistake)
    $script:DFConfigMistake
}

function Get-DFConfigMistake {
    <#
    .SYNOPSIS
        The mistakes a load works around: an unknown tool, group, setting or role.
    .PARAMETER Config
        The settings.
    .PARAMETER KnownTools
        Every tool name DotForge has a record for.
    .PARAMETER NoDefaults
        Defaults wasn't a table, and was left out of Config because of that.
    .OUTPUTS
        New-DFConfigProblem's results.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Config, [Parameter(Mandatory)][AllowEmptyCollection()][string[]]$KnownTools, [switch]$NoDefaults)
    $guess = { param([string]$Name, [string[]]$Known, [string]$Mark) $like = Get-DFFieldSuggestion -Name $Name -Known $Known; if ($like) { ". Did you mean '$Mark$like'?" } }
    foreach ($key in $Config.Keys) {
        if ($script:DFConfigKeys.Contains($key)) { continue }
        $removed = Get-DFRemovedSettingText -Key $key -Value $Config[$key]
        New-DFConfigProblem -Kind Setting -Text $(if ($removed) { $removed } else { "'$key' isn't a setting$(& $guess $key ([string[]]$script:DFConfigKeys.Keys))" })
    }
    foreach ($setting in 'Tools', 'ExcludeTools') {
        $groups = [string[]]@(@((Get-DFGroupDb).Keys) + @(if ($setting -eq 'Tools') { $script:DFRecordGroups.Keys }))
        foreach ($name in $Config[$setting]) {
            if (-not $name) { continue }
            if ($setting -eq 'ExcludeTools' -and (Test-DFRecordGroup $name)) { New-DFConfigProblem -Kind Name -Text "$name only works in Tools, not in ExcludeTools"; continue }
            $mark = if ("$name".StartsWith('+')) { '+' } else { '' }
            $known = if ($mark) { $groups } else { $KnownTools }
            $bare = "$name".Substring($mark.Length)
            if ($bare -notin $known) { New-DFConfigProblem -Kind Name -Text "$setting names $name, which DotForge doesn't know$(& $guess $bare $known $mark)" }
        }
    }
    $defaults = $Config['Defaults']
    if ($NoDefaults -or ($null -ne $defaults -and $defaults -isnot [System.Collections.IDictionary])) { New-DFConfigProblem -Kind Setting -Text $script:DFDefaultsText }
    elseif ($defaults) {
        $roles = (Get-DFRoleDb).Keys
        foreach ($role in $defaults.Keys) { if ($role -notin $roles) { New-DFConfigProblem -Kind Setting -Text "Defaults names $role, which isn't a role" } }
    }
}

function Format-DFConfigProblem {
    <#
    .SYNOPSIS
        The message for a mistake that leaves the tools you want unknown.
    .PARAMETER Problem
        New-DFConfigProblem's result.
    .PARAMETER Result
        What that means: 'nothing was loaded'.
    .PARAMETER Then
        What to do once it's corrected: 'open a new shell'.
    .PARAMETER Sentence
        In one paragraph, for an error: PowerShell joins an error's lines.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Problem, [Parameter(Mandatory)][string]$Result, [Parameter(Mandatory)][string]$Then, [switch]$Sentence)
    if ($Sentence) {
        if ($Problem.Kind -eq 'NoFile') { return "DotForge: $Result, because there is no config file yet. $($Problem.Fix)" }
        return "DotForge: $Result, because the config has a mistake in it ($($Problem.Where)): $($Problem.Text -replace '(?<![.?!])$', '.') $($Problem.Fix), then $Then."
    }
    if ($Problem.Kind -eq 'NoFile') { return "DotForge: $Result, because there is no config file yet.`n  To fix   $($Problem.Fix)" }
    "DotForge: $Result, because the config has a mistake in it.`n  Where    $($Problem.Where)`n  Mistake  $($Problem.Text)`n  To fix   $($Problem.Fix), then $Then."
}

function Copy-DFConfigValue {
    <#
    .SYNOPSIS
        Deep-copies a config value: dictionaries and lists are copied recursively, scalars returned as is.
    .DESCRIPTION
        The session snapshot must not share nested objects (the Defaults
        hashtable, list settings) with the caller's hashtable, or changing
        them after Start-DFSession would silently change the session.
    .PARAMETER Value
        The value to copy.
    .OUTPUTS
        System.Object. Dictionaries come back as hashtables, lists as object arrays.
    #>
    param($Value)
    if ($Value -is [System.Collections.IDictionary]) {
        $copy = @{}
        foreach ($k in $Value.Keys) { $copy[$k] = Copy-DFConfigValue $Value[$k] }
        return $copy
    }
    if ($Value -is [System.Collections.IEnumerable] -and $Value -isnot [string]) {
        return , [object[]]@(foreach ($item in $Value) { Copy-DFConfigValue $item })
    }
    $Value
}

$script:DFSessionConfigured = $false
$script:DFConfigFromFile = $false

# What keeps the configuration from being used (New-DFConfigProblem), or $null; and its lesser mistakes, once worked out.
$script:DFConfigProblem = $null
$script:DFConfigMistake = $null
# Defaults was there, but not as a table.
$script:DFDefaultsMistake = $false
$script:DFDefaultsText = "Defaults has to be a table of roles, like @{ pager = 'less' }"

function Update-DFSessionConfig {
    <#
    .SYNOPSIS
        Reads the config file again, so that a command works from what it says now. Returns the mistake when it can't be used.
    .DESCRIPTION
        Leaves a configuration passed to Start-DFSession -Config as it is.
    .OUTPUTS
        New-DFConfigProblem's result, or nothing.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Changes only session state.')]
    [CmdletBinding()]
    param()
    if ($script:DFSessionConfigured -and -not $script:DFConfigFromFile) { return $script:DFConfigProblem }
    Use-DFSessionConfig
}
$script:DFLegacyConfigWarned = $false

function Assert-DFSessionConfigured {
    <#
    .SYNOPSIS
        Warns, once per session, when an old-style global $DFConfig exists but was never passed to Start-DFSession.
    .DESCRIPTION
        DotForge no longer reads a global $DFConfig. A profile that still sets
        one would otherwise lose its settings silently, including protective
        ones (SkipSetup keeps a tool's one-time setup from changing files such
        as your global git config; DotenvSafeMode and DotenvApprovedDirs limit
        which .env files load). Failing open silently is the wrong default, so
        this says so loudly. It only tests that the variable exists; it never
        reads its values.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param()
    if ($script:DFSessionConfigured -or $script:DFLegacyConfigWarned) { return }
    if (-not (Test-Path variable:global:DFConfig)) { return }
    $script:DFLegacyConfigWarned = $true
    Write-Warning ("DotForge: a global `$DFConfig was found but is no longer read, so none of its settings apply " +
        "(including SkipSetup, DotenvSafeMode and DotenvApprovedDirs). Pass it explicitly: Start-DFSession -Config `$DFConfig")
}

# ---- Private/DFSetupNote.ps1
#Requires -Version 7.2

# Setup notes: steps only the user can take. They are collected while a tool's
# one-time setup runs, recorded with its setup record by Complete-DFToolSetup,
# printed once at the end of the load and kept in Get-DFToolStatus.
# Design: docs/superpowers/specs/2026-10-17-fuzzy-finders-design.md.
$script:DFPendingSetupNotes = @{}
$script:DFNewSetupNotes = [System.Collections.Generic.List[object]]::new()

function Add-DFToolSetupNote {
    <#
    .SYNOPSIS
        Adds a note for the user to a tool's running one-time setup.
    .DESCRIPTION
        A Tools/<name>.setup.ps1 calls it before Complete-DFToolSetup, which
        records the notes with the setup; they are printed once at the end of
        the load and stay in Get-DFToolStatus. A repeated note is kept once.
    .PARAMETER Name
        The tool name.
    .PARAMETER Text
        What the user should do.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Name, [Parameter(Mandatory)][string]$Text)
    if (-not $script:DFPendingSetupNotes.ContainsKey($Name)) { $script:DFPendingSetupNotes[$Name] = [System.Collections.Generic.List[string]]::new() }
    if (-not $script:DFPendingSetupNotes[$Name].Contains($Text)) { $script:DFPendingSetupNotes[$Name].Add($Text) }
}

function Add-DFDeclaredSetupNote {
    <#
    .SYNOPSIS
        Adds a tool's declared setup.notes whose file conditions hold now, before its seeds are copied.
    .DESCRIPTION
        A note's ifFile/unlessFile are read like a role flag group's
        (Resolve-DFRoleFlagGroup: {theme}, {settings.<name>}, ${XDG_*}), so
        "ifFile: the config file" means the user already had one. A file in
        -SeededPath was created by an earlier setup, so it doesn't count.
    .PARAMETER Tool
        A normalized tool record.
    .PARAMETER SeededPath
        Files an earlier setup of this tool seeded (setup run again).
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [AllowEmptyCollection()][string[]]$SeededPath = @())
    $setup = $Tool.setup
    if (-not $setup) { return }
    foreach ($note in @($setup.notes)) {
        if (-not $note) { continue }
        $ifFile = $note.PSObject.Properties['ifFile']?.Value
        # The second argument comes back as the expanded ifFile path ({file}).
        $group = [pscustomobject]@{
            ifFile     = $ifFile
            unlessFile = $note.PSObject.Properties['unlessFile']?.Value
            args       = @([string]$note.text, '{file}')
        }
        $resolved = @(Resolve-DFRoleFlagGroup -Group $group -Tool $Tool)
        if (-not $resolved.Count) { continue }
        if ($ifFile -and $resolved[1] -in $SeededPath) { continue }
        Add-DFToolSetupNote -Name $Tool.name -Text $resolved[0]
    }
}

function Get-DFPendingSetupNote {
    <#
    .SYNOPSIS
        Returns the notes collected so far by a tool's running setup.
    .PARAMETER Name
        The tool name.
    .OUTPUTS
        System.String[].
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param([Parameter(Mandatory)][string]$Name)
    if ($script:DFPendingSetupNotes.ContainsKey($Name)) { [string[]]@($script:DFPendingSetupNotes[$Name]) }
}

function Clear-DFPendingSetupNote {
    <#
    .SYNOPSIS
        Forgets a tool's collected notes (its setup failed, or they were recorded).
    .PARAMETER Name
        The tool name.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Name)
    $script:DFPendingSetupNotes.Remove($Name)
}

function Publish-DFSetupNote {
    <#
    .SYNOPSIS
        Moves a tool's recorded notes to this session's list to show at the end of the load.
    .PARAMETER Name
        The tool name.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Name)
    foreach ($text in @(Get-DFPendingSetupNote -Name $Name)) { $script:DFNewSetupNotes.Add([pscustomobject]@{ Tool = $Name; Text = $text }) }
    Clear-DFPendingSetupNote -Name $Name
}

function Remove-DFNewSetupNote {
    <#
    .SYNOPSIS
        Drops a tool's notes from this session's list: its setup was backed out.
    .PARAMETER Name
        The tool name.
    .OUTPUTS
        None.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Changes only session state.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Name)
    foreach ($note in @($script:DFNewSetupNotes | Where-Object Tool -eq $Name)) { $null = $script:DFNewSetupNotes.Remove($note) }
}

function Write-DFSetupNoteNotice {
    <#
    .SYNOPSIS
        Prints, once, the setup notes recorded since the last notice.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param()
    foreach ($note in $script:DFNewSetupNotes) { Write-Host "DotForge: $($note.Tool): $($note.Text)" -ForegroundColor Cyan }
    $script:DFNewSetupNotes.Clear()
}

function Add-DFSetupNoteDetail {
    <#
    .SYNOPSIS
        Adds each tool's recorded setup notes to its status detail, when the status is read.
    .DESCRIPTION
        Reads the setup state only when Get-DFToolStatus runs, never at startup.
    .PARAMETER Status
        The statuses: copies, as Get-DFToolStatus returns them.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param([AllowEmptyCollection()][object[]]$Status = @())
    if (-not $Status) { return }
    $state = Get-DFToolSetupState
    foreach ($item in $Status) {
        $entry = $state.PSObject.Properties[$item.Name]?.Value
        $notes = if ($entry) { $entry.PSObject.Properties['notes']?.Value }
        foreach ($text in @($notes)) { if ($text) { Add-DFToolStatusDetail -Status $item -Text "setup note: $text" } }
    }
}

# ---- Private/DFSharedPackage.ps1
#Requires -Version 7.2

# Two tools can come from one package: Microsoft's OpenSSH preview holds both the client (openssh) and the server (sshd).
# Uninstalling it takes both away, so whoever removes one asks here about the other.

function Get-DFSharedPackageTool {
    <#
    .SYNOPSIS
        The other tools that come from the same package as this one.
    .PARAMETER Tool
        The tool record.
    .PARAMETER ToolDb
        Every tool record.
    .PARAMETER Source
        Only this source. Omitted: any source.
    .OUTPUTS
        PSCustomObject[]: Tool records.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject[]])]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [Parameter(Mandatory)][hashtable]$ToolDb, [string]$Source)
    if (-not $Tool.packages) { return }
    $own = @{}
    foreach ($package in $Tool.packages.PSObject.Properties | Where-Object { -not $Source -or $_.Name -eq $Source }) { $own[$package.Name] = (Get-DFPackageRef $package.Value).Id }
    foreach ($other in $ToolDb.Values) {
        if ($other.name -eq $Tool.name -or -not $other.packages) { continue }
        foreach ($name in $own.Keys) {
            $id = (Get-DFPackageRef $other.packages.PSObject.Properties[$name]?.Value).Id
            if ($id -and $id -eq $own[$name]) { $other; break }
        }
    }
}

function Test-DFSharedPackageInUse {
    <#
    .SYNOPSIS
        Whether removing a package would take a tool away that you use: it is installed, and your config or DotForge's record asks for it, or its service runs.
    .PARAMETER Tool
        The tool record.
    .PARAMETER Dropped
        Tools you deleted from your config: the record still asks for them, but you don't.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [AllowEmptyCollection()][string[]]$Dropped = @())
    if (-not (Test-DFToolFound -Tool $Tool -Force)) { return $false }
    if ($Tool.setup?.service -and (Get-Service -Name $Tool.setup.service.name -ErrorAction Ignore).Status -eq 'Running') { return $true }
    if ($Tool.name -in $Dropped) { return $false }
    if ((Get-DFMachineRecordState).Tools?[$Tool.name]?['requestedBy']) { return $true }
    $Tool.name -in @(Resolve-DFRequestedTools -Tools @(Get-DFConfig Tools) -GroupDb (Get-DFGroupDb) -KnownTools @($Tool.name) 3>$null | ForEach-Object { $_.Name })
}

# ---- Private/DFToolCheck.ps1
#Requires -Version 7.2

# A record's verify checks: paths that exist once the tool is usable. Install-DFTool records a tool
# whose check fails as needs-action; it still loads, and says what is missing.

function Resolve-DFToolCheckPath {
    <#
    .SYNOPSIS
        The path of a verify check on this PC: under the tool's own variable when you set that to another place.
    .PARAMETER Tool
        A normalized tool record.
    .PARAMETER Path
        The check's path template.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [Parameter(Mandatory)][string]$Path)
    $full = Expand-DFXdgPath $Path
    if ([IO.Path]::IsPathFullyQualified($full)) { $full = ConvertTo-DFPath $full }
    foreach ($variable in @(if ($Tool.xdg?.vars) { $Tool.xdg.vars.PSObject.Properties | Where-Object { $_.Value } })) {
        $current = [Environment]::GetEnvironmentVariable($variable.Name, 'Process')
        if (-not $current -or -not [IO.Path]::IsPathFullyQualified($current)) { continue }
        $root = ConvertTo-DFPath (Expand-DFXdgPath "$($variable.Value)")
        if ($full -eq $root) { return ConvertTo-DFPath $current }
        if ($full.StartsWith($root + [IO.Path]::DirectorySeparatorChar, [StringComparison]::OrdinalIgnoreCase)) {
            return (ConvertTo-DFPath $current) + $full.Substring($root.Length)
        }
    }
    $full
}

function Test-DFToolCheckPath {
    <#
    .SYNOPSIS
        Whether a path exists. A link whose target is gone doesn't count.
    .PARAMETER Path
        The path.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][string]$Path)
    $isFolder = [IO.Directory]::Exists($Path)
    if (-not $isFolder -and -not [IO.File]::Exists($Path)) { return $false }
    try {
        $target = if ($isFolder) { [IO.Directory]::ResolveLinkTarget($Path, $true) } else { [IO.File]::ResolveLinkTarget($Path, $true) }
        -not $target -or $target.Exists
    } catch { $true }   # a link that can't be read isn't proof that something is missing
}

function Get-DFFailedToolCheck {
    <#
    .SYNOPSIS
        A tool's verify checks whose path doesn't exist. Runs nothing.
    .PARAMETER Tool
        A normalized tool record.
    .OUTPUTS
        pscustomobject per failed check: Tool, Message, Finish ({ tool; source } or $null), Advice (the message, and what fixes it).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool)
    foreach ($check in $Tool.verify) {
        if (Test-DFToolCheckPath -Path (Resolve-DFToolCheckPath -Tool $Tool -Path $check.path)) { continue }
        $fix = if ($check.finish -and $check.finish.tool -in @(Get-DFReleasedTool)) { ". You released $($check.finish.tool): Install-DFTool $($check.finish.tool) -Via $($check.finish.source) installs it, and manages it again" }
            elseif ($check.finish) { "; Install-DFTool $($Tool.name) can install $($check.finish.tool) from $($check.finish.source)" }
        [pscustomobject]@{ Tool = $Tool.name; Message = $check.message; Finish = $check.finish; Advice = "$($check.message)$fix" }
    }
}

function Update-DFToolCheckStatus {
    <#
    .SYNOPSIS
        Sets NeedsAction, and its line in Detail, on the status of each loaded tool, from its checks as they are now.
    .PARAMETER Status
        The statuses. Default: this shell's own.
    .PARAMETER Recorded
        Test only tools recorded as needs-action: a load tests no others.
    .OUTPUTS
        None.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Changes only session state.')]
    [CmdletBinding()]
    param([AllowEmptyCollection()][object[]]$Status = @(if ($script:DFSessionStatus) { $script:DFSessionStatus.Values }), [switch]$Recorded)
    $entries = if ($Recorded) { (Get-DFMachineRecordState).Tools }
    foreach ($item in $Status) {
        $tool = $script:DFSessionToolDb[$item.Name]
        if (-not $tool -or -not $tool.verify.Count) { continue }
        if ($Recorded -and -not ($entries -and $entries.ContainsKey($item.Name) -and $entries[$item.Name]['state'] -eq 'needs-action')) { continue }
        if ($item.NeedsAction) { $null = $item.DetailItems.Remove("needs action: $($item.NeedsAction)") }
        $item.NeedsAction = if ($item.State -eq 'Active') { @(Get-DFFailedToolCheck -Tool $tool | ForEach-Object { $_.Advice }) -join '. ' } else { '' }
        if ($item.NeedsAction) { Add-DFToolStatusDetail -Status $item -Text "needs action: $($item.NeedsAction)" }
    }
}

# ---- Private/DFToolLinkState.ps1
#Requires -Version 7.2

# This session's links per tool (read from the machine record when a tool loads, or set by its setup).
# Session state, so it lives in the core, not Shared/.

function Set-DFToolLinkState {
    <#
    .SYNOPSIS
        Records, for this session, a tool's links (registration reads them).
    .PARAMETER Name
        The tool.
    .PARAMETER Links
        Its ownership entry's links (key, path, target, made); empty when it has none.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Name, [AllowEmptyCollection()][object[]]$Links = @())
    if ($script:DFToolLinks -isnot [hashtable]) { $script:DFToolLinks = @{} }
    $script:DFToolLinks[$Name] = @($Links)
}

function Get-DFToolLinkedVar {
    <#
    .SYNOPSIS
        The variables of a tool that registration must not set: they point at linked existing data, would hide a file of yours, or its program ignores them.
    .PARAMETER Name
        The tool.
    .OUTPUTS
        System.String[].
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param([Parameter(Mandatory)][string]$Name)
    $links = if ($script:DFToolLinks -is [hashtable]) { $script:DFToolLinks[$Name] }
    $locations = (Get-DFMachineRecordState).Tools?[$Name]?['locations']
    [string[]]@(
        $links | ForEach-Object { $_.key } | Where-Object { $_ -and $_ -cnotmatch '^\$\{' }
        if ($locations) { $locations.Keys | Where-Object { $locations[$_]['how'] -in 'program', 'inPlace' } }
    )
}

function Get-DFHidingVariable {
    <#
    .SYNOPSIS
        The variables of a tool that lead its program to an XDG place, or to the folder it's in: set, they hide the program's own place.
    .PARAMETER Tool
        A normalized tool record.
    .PARAMETER Path
        The XDG place, a canonical path.
    .OUTPUTS
        pscustomobject: Name, Path (what it names).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [Parameter(Mandatory)][string]$Path)
    if ($Tool.xdg?.method -ne 'env' -or -not $Tool.xdg.vars) { return }
    foreach ($variable in $Tool.xdg.vars.PSObject.Properties | Where-Object { $_ }) {
        $place = ConvertTo-DFPath (Expand-DFXdgPath $variable.Value)
        if (Test-DFPathInLink -Path $Path -Links @([pscustomobject]@{ path = $place })) { [pscustomobject]@{ Name = $variable.Name; Path = $place } }
    }
}

function Test-DFLooksOnlyInXdg {
    <#
    .SYNOPSIS
        Whether a program looks for a file only in the XDG folder while that XDG variable is set, which DotForge does in every shell: without a link it doesn't see one of yours elsewhere.
    .PARAMETER Tool
        A normalized tool record.
    .PARAMETER Key
        The file's key in xdg.native.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [Parameter(Mandatory)][string]$Key)
    $without = if ($Tool.xdg?.without) { $Tool.xdg.without.PSObject.Properties[$Key]?.Value }
    $looks = @(${without}?.looks | Where-Object { $_ })
    $looks.Count -gt 0 -and -not @($looks | Where-Object { $_ -cnotmatch '^\$\{XDG_' })
}

function Test-DFInLinkedPath {
    <#
    .SYNOPSIS
        Whether a path is a tool's linked XDG location or inside it (DotForge never writes there: it's the user's existing data).
    .PARAMETER Name
        The tool.
    .PARAMETER Path
        A canonical path.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][string]$Name, [Parameter(Mandatory)][string]$Path)
    if ($script:DFToolLinks -isnot [hashtable] -or -not $script:DFToolLinks.ContainsKey($Name)) { return $false }
    Test-DFPathInLink -Path $Path -Links @($script:DFToolLinks[$Name])
}

function Test-DFPathInLink {
    <#
    .SYNOPSIS
        Whether a path is one of the given linked XDG locations or inside one.
    .PARAMETER Path
        A canonical path.
    .PARAMETER Links
        Links, each with a path.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][string]$Path, [AllowEmptyCollection()][object[]]$Links = @())
    $sep = [IO.Path]::DirectorySeparatorChar
    foreach ($link in $Links) {
        if ($Path -eq $link.path -or $Path.StartsWith($link.path + $sep, [StringComparison]::OrdinalIgnoreCase)) { return $true }
    }
    $false
}

# ---- Private/DFToolNote.ps1
#Requires -Version 7.2

$script:DFToolNotes = @{}

function Add-DFToolNote {
    <#
    .SYNOPSIS
        Records a note for a tool's status (e.g. a role flag it lacks); a repeated note is kept once.
    .PARAMETER Tool
        The tool name.
    .PARAMETER Note
        The note.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Tool, [Parameter(Mandatory)][string]$Note)
    if (-not $script:DFToolNotes.ContainsKey($Tool)) { $script:DFToolNotes[$Tool] = [System.Collections.Generic.List[string]]::new() }
    if (-not $script:DFToolNotes[$Tool].Contains($Note)) { $script:DFToolNotes[$Tool].Add($Note) }
}

function Remove-DFToolNote {
    <#
    .SYNOPSIS
        Forgets a tool's status notes that match a wildcard pattern (a problem that's since been fixed).
    .PARAMETER Tool
        The tool name.
    .PARAMETER Like
        A -like pattern.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Tool, [Parameter(Mandatory)][string]$Like)
    if ($script:DFToolNotes.ContainsKey($Tool)) { $null = $script:DFToolNotes[$Tool].RemoveAll({ param($note) $note -like $Like }) }
}

function Get-DFToolNote {
    <#
    .SYNOPSIS
        Returns a tool's status notes, in the order they were added.
    .PARAMETER Tool
        The tool name.
    .OUTPUTS
        System.String[].
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param([Parameter(Mandatory)][string]$Tool)
    if ($script:DFToolNotes.ContainsKey($Tool)) { [string[]]@($script:DFToolNotes[$Tool]) }
}

function Clear-DFToolNote {
    <#
    .SYNOPSIS
        Forgets a tool's status notes; each registration of the tool starts with this.
    .PARAMETER Tool
        The tool name.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Tool)
    $script:DFToolNotes.Remove($Tool)
}

# ---- Private/DFToolPiece.ps1
#Requires -Version 7.2

# The pieces of a tool's setup (links, DotForge's files, git and desktop settings) that aren't as they were. Whose a piece is: DFPieceOrigin.ps1.
# A load never calls these; Get-DFToolStatus and Install-DFTool do.

function Get-DFProgramFile {
    <#
    .SYNOPSIS
        The full path of a tool's program: the one a shim or link starts.
    .PARAMETER Tool
        A normalized tool record.
    .OUTPUTS
        System.String; empty when there is no such program.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Tool)
    $program = (Get-Command -Name $Tool.executable -CommandType Application -ErrorAction Ignore | Select-Object -First 1).Source
    if ($program) { Resolve-DFExecutableTarget -Path $program } else { '' }
}

function Get-DFFileStamp {
    <#
    .SYNOPSIS
        A file's date and size as one text (Get-DFOutsideUpdate builds the same).
    .PARAMETER Path
        A full path.
    .OUTPUTS
        System.String; empty when there is no such file.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Path)
    $file = [IO.FileInfo]::new($Path)
    if ($file.Exists) { "$($file.LastWriteTimeUtc.ToString('o')) $($file.Length)" } else { '' }
}

function Get-DFProgramStamp {
    <#
    .SYNOPSIS
        A tool's program file as one text, its date and size, which changes when the program is updated.
    .DESCRIPTION
        Looks at the program a shim or link starts. The size counts too: some
        packages give every version the same date.
    .PARAMETER Tool
        A normalized tool record.
    .OUTPUTS
        System.String; empty when there is no such program.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Tool)
    $file = Get-DFProgramFile -Tool $Tool
    if ($file) { Get-DFFileStamp -Path $file } else { '' }
}

function Test-DFPathGone {
    <#
    .SYNOPSIS
        Whether nothing is at a path. A drive that can't be reached right now is not proof.
    .PARAMETER Path
        A full path.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][string]$Path)
    if (Test-Path -LiteralPath $Path) { return $false }
    $root = [IO.Path]::GetPathRoot($Path)
    -not $root -or (Test-Path -LiteralPath $root)
}

function Get-DFArtifactKey {
    <#
    .SYNOPSIS
        What names a piece in its tool's record: a path, a variable, a git setting or a Path folder.
    .PARAMETER Artifact
        An artifact of a machine record entry.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Artifact)
    switch ($Artifact['type']) {
        { $_ -in 'desktopVariable', 'gitConfig' } { $Artifact['name'] }
        'desktopPath' { $Artifact['entry'] }
        default { "$($Artifact['path'])" }
    }
}

function Get-DFMissingPiece {
    <#
    .SYNOPSIS
        The pieces of a tool's setup that aren't as they were. Changes nothing.
    .DESCRIPTION
        Never lists what is yours: a default config file, a copy you edited, a
        file that was there before DotForge, a link that wasn't made, or a link
        that now leads elsewhere. Nor what you
        told DotForge to leave alone (SkipSetup, DesktopConfig).
    .PARAMETER Tool
        A normalized tool record.
    .PARAMETER Entry
        Its machine record entry.
    .OUTPUTS
        pscustomobject per piece: Type (link, deployed, gitConfig, desktopVariable or desktopPath); Key (Get-DFArtifactKey);
        Problem (gone; changed: a variable with another value; replaced: a link's place holds files; moved: a git setting names a program that is gone); Current (a changed variable's value).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [Parameter(Mandatory)][System.Collections.IDictionary]$Entry)
    $skipsSetup = $Tool.name -in @(Get-DFConfig SkipSetup)
    $desktop = (Test-DFIsWindows) -and (Get-DFConfig DesktopConfig -Default $true)
    foreach ($artifact in $Entry['artifacts']) {
        if (-not $artifact) { continue }
        $key = Get-DFArtifactKey -Artifact $artifact
        $current = $null
        $problem = switch ($artifact['type']) {
            'link' {
                if (-not $artifact['made'] -or (Get-DFToolLinkTarget $key)) { break }
                # A tool that finds its folder gone makes an empty one.
                if (Test-DFPathHasContent $key) { 'replaced' } elseif ((Test-Path -LiteralPath $key) -or (Test-DFPathGone $key)) { 'gone' }
            }
            # $false: it was yours. An older note doesn't say, and then what it names was DotForge's text.
            'deployed' { if (-not $skipsSetup -and $false -ne $artifact['made'] -and (Test-DFPathGone $key)) { 'gone' } }
            'gitConfig' {
                if ($skipsSetup) { break }
                $setting = Get-DFGitSetting -Name @((Get-DFGitDeclaration -Tool $Tool -Name $key).Names ?? $key)
                if ($setting.Status -eq 'Unset') { 'gone' }
                elseif ($setting.Value -eq $artifact['value'] -and (-not $artifact['role'] -or $key -like '*.program') -and [IO.Path]::IsPathFullyQualified($setting.Value) -and (Test-DFPathGone $setting.Value)) { 'moved' }
            }
            'desktopVariable' {
                if (-not $desktop) { break }
                $current = Get-DFDesktopEnvValue -Name $key
                if (-not $current) { 'gone' } elseif (-not (Test-DFDesktopEnvMatch -Current $current -Value $artifact['value'])) { 'changed' }
            }
            'desktopPath' { if ($desktop -and (Find-DFDesktopPathSegment -Value "$(Get-DFUserPathValue)" -Folder $key -AsWritten) -lt 0) { 'gone' } }
        }
        if ($problem) { [pscustomobject]@{ Type = $artifact['type']; Key = $key; Problem = $problem; Current = $current } }
    }
}

function Get-DFUpdateDamage {
    <#
    .SYNOPSIS
        The missing pieces an update of the program broke: the program changed since the record last saw them in place.
    .DESCRIPTION
        One that was missing already, or is missing while the program is the
        same, was your doing. So is a variable you also set to a third value
        in this shell, or one DotForge would now set elsewhere.
    .PARAMETER Tool
        A normalized tool record.
    .PARAMETER Entry
        Its machine record entry.
    .PARAMETER Piece
        Get-DFMissingPiece's result, when you have it.
    .PARAMETER Updated
        DotForge just ran the update, and the record saw the pieces right before it: the program needn't have changed.
    .OUTPUTS
        Get-DFMissingPiece's objects.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][pscustomobject]$Tool,
        [Parameter(Mandatory)][System.Collections.IDictionary]$Entry,
        [AllowEmptyCollection()][object[]]$Piece = @(Get-DFMissingPiece -Tool $Tool -Entry $Entry),
        [switch]$Updated
    )
    $seen = $Entry['seen']
    if (-not $seen -or -not $Piece) { return }
    $stamp = Get-DFProgramStamp -Tool $Tool
    if (-not $stamp -or ($stamp -eq $seen['program'] -and -not $Updated)) { return }
    foreach ($item in $Piece) {
        if ($item.Key -in @($seen['missing'])) { continue }
        # An update of the program never edits your git settings: you did.
        if ($item.Type -eq 'gitConfig' -and $item.Problem -eq 'gone') { continue }
        if ($item.Problem -eq 'changed') {
            $ours = (Get-DFDesktopEnvExpected -Tool $Tool | Where-Object Name -eq $item.Key).Value
            $recorded = @($Entry['artifacts'] | Where-Object { $_ -and $_['type'] -eq 'desktopVariable' -and $_['name'] -eq $item.Key })[0]['value']
            if ($ours -ne $recorded) { continue }
            $here = [Environment]::GetEnvironmentVariable($item.Key, 'Process')
            if ($here -and -not (Test-DFDesktopEnvMatch -Current $here -Value $ours) -and $here -ne (Expand-DFDesktopEnvValue -Value $item.Current)) { continue }
        }
        $item
    }
}

function Get-DFToolPieceNote {
    <#
    .SYNOPSIS
        Status lines for a tool's missing links and files, and for desktop variables an update changed, each with what fixes it.
    .DESCRIPTION
        Other desktop settings have lines of their own (Get-DFDesktopEnvNote).
    .PARAMETER Tool
        A normalized tool record.
    .PARAMETER Entry
        Its machine record entry.
    .PARAMETER Piece
        Get-DFMissingPiece's result.
    .OUTPUTS
        System.String per line.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][pscustomobject]$Tool,
        [Parameter(Mandatory)][System.Collections.IDictionary]$Entry,
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Piece
    )
    $redo = "Install-DFTool $($Tool.name) -Redo"
    foreach ($link in $Piece | Where-Object Type -eq 'link') {
        $target = @($Entry['artifacts'] | Where-Object { $_ -and $_['type'] -eq 'link' -and $_['path'] -eq $link.Key })[0]['target']
        # Its data is gone too: that line says what to do.
        if (Test-DFPathGone $target) { continue }
        if ($link.Problem -eq 'gone') { "the link $($link.Key) to your $target is gone; $redo puts it back" }
        else { "$($link.Key) holds files now, instead of the link to your $target; rename it, then $redo puts the link back" }
    }
    foreach ($folder in $Piece | Where-Object Type -eq 'deployed' | Group-Object { Split-Path $_.Key }) {
        if ($folder.Count -eq 1) { "$($folder.Group[0].Key) is gone; $redo puts it back" }
        else { "$($folder.Count) of $($Tool.name)'s files in $($folder.Name) are gone; $redo puts them back" }
    }
    foreach ($item in $Piece | Where-Object Type -eq 'gitConfig') {
        if ($item.Problem -eq 'gone') { "the git setting $($item.Key), which DotForge made, is gone; $redo puts it back" }
        else { "git's $($item.Key) names a program that is gone; $redo corrects it" }
    }
    foreach ($item in Get-DFUpdateDamage -Tool $Tool -Entry $Entry -Piece $Piece | Where-Object Problem -eq 'changed') {
        "an update changed $($item.Key) for desktop apps to $($item.Current); $redo puts DotForge's value back"
    }
}

# ---- Private/DFToolService.ps1
#Requires -Version 7.2

# A Windows service that a tool brings (setup.service). Setup starts it (Setup/DFSetupService.ps1); uninstalling stops it first.

function Test-DFServiceStarted {
    <#
    .SYNOPSIS
        Whether a service runs, and starts with Windows.
    .PARAMETER Name
        The service.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][string]$Name)
    $service = Get-Service -Name $Name -ErrorAction Ignore
    [bool]($service -and $service.Status -eq 'Running' -and $service.StartType -eq 'Automatic')
}

function Invoke-DFServiceCommand {
    <#
    .SYNOPSIS
        Starts a tool's service, now and with Windows, or stops it. Asks for administrator rights.
    .PARAMETER Tool
        The tool record.
    .PARAMETER Do
        Start or Stop.
    .PARAMETER ToolDb
        Every tool record, for the elevator role.
    .OUTPUTS
        System.String: why it failed; nothing when it worked.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [Parameter(Mandatory)][ValidateSet('Start', 'Stop')][string]$Do, [Parameter(Mandatory)][hashtable]$ToolDb)
    $name = $Tool.setup.service.name
    $work = if ($Do -eq 'Start') { "Set-Service -Name $name -StartupType Automatic; Start-Service -Name $name" } else { "Stop-Service -Name $name -Force" }
    $elevation = Get-DFElevationMethod -ToolDb $ToolDb
    # Encoded, because gsudo, sudo and the administrator window each read quotes and $ in their own way.
    $script = "`$ErrorActionPreference = 'Stop'; `$ProgressPreference = 'SilentlyContinue'; try { $work } catch { `$_.Exception.Message; exit 1 }"
    $argv = 'powershell.exe', '-NoProfile', '-NonInteractive', '-OutputFormat', 'Text', '-EncodedCommand', [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($script))
    $result = Invoke-DFNativeCommand -Name $Tool.name -Argv $argv -Elevation $(if ($elevation.Method -ne 'Direct') { $elevation })
    if ($result.ExitCode -ne 0) { "exit code $($result.ExitCode) $(@("$($result.Output)".Trim() -split "`r?`n" | Select-Object -First 2) -join ' ')".Trim() }
}

# ---- Private/DFToolSetupState.ps1
#Requires -Version 7.2

# What Install-DFTool recorded about a tool's setup, as a load and the other commands use it. The code
# that sets tools up is in Setup/, loaded only by Install-DFTool.

# The tools an Install-DFTool run is about to set up. A manager reloaded between two install stages
# reloads the session, which must not load (and set up) them first.
$script:DFSetupHold = $null

function Set-DFSetupHold {
    <#
    .SYNOPSIS
        Names the tools an Install-DFTool run is about to set up, so a reload in between leaves them alone.
    .PARAMETER Name
        The tools; none ends the hold.
    .OUTPUTS
        None.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Changes only session state.')]
    [CmdletBinding()]
    param([AllowEmptyCollection()][string[]]$Name = @())
    $script:DFSetupHold = [System.Collections.Generic.HashSet[string]]::new($Name, [System.StringComparer]::OrdinalIgnoreCase)
}

function Get-DFSetupFile {
    <#
    .SYNOPSIS
        The Setup/ files a command dot-sources into its own scope, or nothing when they are loaded already (tests).
    .PARAMETER Name
        Only these, by their names without .ps1. Default: all of them, as Install-DFTool needs.
    .OUTPUTS
        System.String[].
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param([string[]]$Name)
    if (Test-Path function:New-DFSetupStep) { return }
    $folder = Join-Path $PSScriptRoot '../Setup'
    if ($Name) { return [string[]]@($Name | ForEach-Object { Join-Path $folder "$_.ps1" }) }
    [IO.Directory]::GetFiles($folder, '*.ps1') | Sort-Object
}

function Get-DFManualTool {
    <#
    .SYNOPSIS
        The tools you installed by name: what +manual stands for in Tools. Not one you released since.
    .OUTPUTS
        System.String[].
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param()
    $tools = (Get-DFMachineRecordState).Tools
    if (-not $tools) { return }
    @(foreach ($name in $tools.Keys) { if ($tools[$name]['requestedBy'] -eq 'manual' -and -not (Test-DFReleasedEntry -Entry $tools[$name])) { $name } }) | Sort-Object
}

function Get-DFSetUpTool {
    <#
    .SYNOPSIS
        The tools DotForge set up on this PC and that a load may use, whoever asked for them.
    .OUTPUTS
        System.String[].
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param()
    $tools = (Get-DFMachineRecordState).Tools
    if (-not $tools) { return }
    @(foreach ($name in $tools.Keys) { if ($tools[$name]['state'] -in 'ready', 'needs-action') { $name } }) | Sort-Object
}

function Test-DFManagedEntry {
    <#
    .SYNOPSIS
        Whether an entry is of a tool DotForge manages: set up, or waiting for you to adopt another installation.
    .PARAMETER Entry
        The tool's machine record entry.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([AllowNull()][System.Collections.IDictionary]$Entry)
    [bool]$Entry -and $Entry['state'] -in 'ready', 'needs-action', 'needs-adoption'
}

function Get-DFManagedTool {
    <#
    .SYNOPSIS
        The tools DotForge manages on this PC: what +managed stands for in Tools.
    .OUTPUTS
        System.String[].
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param()
    $tools = (Get-DFMachineRecordState).Tools
    if (-not $tools) { return }
    @(foreach ($name in $tools.Keys) { if (Test-DFManagedEntry -Entry $tools[$name]) { $name } }) | Sort-Object
}

function Get-DFAdoptionWait {
    <#
    .SYNOPSIS
        The tools whose installation in use was uninstalled while another one stayed. They wait until someone adopts that one by name.
    .OUTPUTS
        System.String[].
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param()
    $tools = (Get-DFMachineRecordState).Tools
    if (-not $tools) { return }
    @(foreach ($name in $tools.Keys) { if ($tools[$name]['state'] -eq 'needs-adoption') { $name } }) | Sort-Object
}

function Format-DFAdoptionWait {
    <#
    .SYNOPSIS
        What happened to such a tool, and what to do: a text that follows its name.
    .PARAMETER Name
        The tool.
    .PARAMETER Entry
        Its machine record entry.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Name, [Parameter(Mandatory)][System.Collections.IDictionary]$Entry)
    $day = Format-DFNotedDate -Value $Entry['uninstalledAt']
    "the installation it used was uninstalled$(if ($day) { " on $day" }). DotForge kept its settings, and leaves it out until you adopt the one that's here: $(Get-DFNextCommand -For NotSetUp -Name $Name)"
}

function Get-DFToolNeed {
    <#
    .SYNOPSIS
        The tools that have to load for a program to be found: the package manager that installed it, when that one puts it on PATH only as it loads.
    .DESCRIPTION
        Written when DotForge installs the program, and replaced when it
        installs it from somewhere else.
    .PARAMETER Name
        The tool.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Name)
    $entry = (Get-DFMachineRecordState).Tools?[$Name]
    if (-not $entry) { return }
    foreach ($need in $entry['needs']) { if ($need -and $need -ne $Name) { [string]$need } }
}

function Get-DFRecordedLink {
    <#
    .SYNOPSIS
        The links the machine record lists for a tool: they keep its variables unset.
    .PARAMETER Name
        The tool.
    .OUTPUTS
        pscustomobject per link: key, path, target, made.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Name)
    $entry = (Get-DFMachineRecordState).Tools?[$Name]
    if ($entry) { (Get-DFEntryOwnership -Entry $entry)?.links | Where-Object { $_ } }
}

function Set-DFToolRequestedBy {
    <#
    .SYNOPSIS
        Records why tools are here: manual, config, adopted or dependency.
    .DESCRIPTION
        See Get-DFRequestMark for which one wins. Writes nothing when nothing changes, and nothing about a tool you released.
    .PARAMETER Mark
        Tool name -> manual, config, adopted or dependency.
    .OUTPUTS
        None.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Install-DFTool stops before this with -WhatIf.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][hashtable]$Mark)
    $current = (Get-DFMachineRecordState).Tools
    $newMark = @{}
    foreach ($name in $Mark.Keys) {
        if ($current -and (Test-DFReleasedEntry -Entry $current[$name])) { continue }
        $now = if ($current -and $current.ContainsKey($name)) { $current[$name]['requestedBy'] }
        $wins = Get-DFRequestMark -Now $now -New $Mark[$name]
        if ($wins -ne $now) { $newMark[$name] = $wins }
    }
    if (-not $newMark.Count) { return }
    # (Not named $change: Update-DFMachineRecord's own $Change would hide it from this scriptblock.)
    Update-DFMachineRecord {
        param([hashtable]$Tools)
        foreach ($name in $newMark.Keys) { (Get-DFMachineRecordEntry -Tools $Tools -Name $name)['requestedBy'] = $newMark[$name] }
    }
}

function Get-DFRequestMark {
    <#
    .SYNOPSIS
        Which of two reasons for having a tool the record keeps: manual before all, dependency after all, and of config and adopted the one that is there.
    .DESCRIPTION
        You installed it by name: that stays, whatever Tools says later, so a
        tool you asked for is never offered for uninstall. One that you adopted
        doesn't become your config's by being in Tools for a while, nor does
        adopting a tool again take it away from your config.
    .PARAMETER Now
        The recorded reason; empty for none.
    .PARAMETER New
        The reason it is wanted now.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([AllowEmptyString()][AllowNull()][string]$Now, [Parameter(Mandatory)][string]$New)
    if ('manual' -in $Now, $New) { return 'manual' }
    foreach ($mark in $Now, $New) { if ($mark -in 'config', 'adopted') { return $mark } }
    'dependency'
}

function Clear-DFToolRequest {
    <#
    .SYNOPSIS
        Forgets that a removed tool was wanted and whether its setup failed. What its setup made stays recorded, and so does that you released it.
    .PARAMETER Name
        The removed tool.
    .OUTPUTS
        None. Warns when the machine record can't be changed.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Remove-DFTool asks first.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Name)
    $tools = (Get-DFMachineRecordState).Tools
    if ($tools -and -not $tools.ContainsKey($Name)) { return }
    try {
        Update-DFMachineRecord {
            param([hashtable]$Tools)
            $entry = Get-DFMachineRecordEntry -Tools $Tools -Name $Name
            $released = Test-DFReleasedEntry -Entry $entry
            foreach ($field in 'requestedBy', 'state', 'problem', 'uninstalledAt', 'source', 'package', 'needs', 'program', 'locations') { $entry.Remove($field) }
            if ($released) { $entry['state'] = 'released' }
            if ($entry['choice'] -eq 'Skip') { foreach ($field in 'choice', 'chosenBy', 'chosenAt') { $entry.Remove($field) } }
        }
    } catch { Write-Warning "DotForge: couldn't clear $Name from the machine record ($($_.Exception.Message))." }
}

function Test-DFSetupMayDownload {
    <#
    .SYNOPSIS
        Whether setting a tool up can download something. Its setup script does that, and SkipSetup turns the script off.
    .PARAMETER Tool
        The tool record.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([AllowNull()][pscustomobject]$Tool)
    [bool]($Tool -and $Tool.setup -and $Tool.setup.downloads) -and $Tool.name -notin @(Get-DFConfig SkipSetup)
}

function Get-DFHeldTool {
    <#
    .SYNOPSIS
        The tools a load leaves alone: released, not set up, skipped, waiting for you to adopt another installation, or being set up right now.
    .PARAMETER Records
        The records to load: one that the machine record doesn't call set up is
        held too, unless it has nothing to set up. With an unreadable record,
        that is every tool that needs setup.
    .PARAMETER ToolsPath
        The folder of a record that has none of its own.
    .PARAMETER Named
        The tools you named for this shell only (Register-DFTool): one you released loads all the same, when it has nothing to set up.
    .OUTPUTS
        System.Collections.Hashtable: name -> { State (Released, NotSetUp, Skipped, NeedsAdoption, or empty for one being set up); Detail; Failed (why its setup failed) }.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param([AllowEmptyCollection()][object[]]$Records = @(), [string]$ToolsPath, [AllowEmptyCollection()][string[]]$Named = @())
    $held = @{}
    # Whether a download is really needed is looked up when it's set up, not in every new shell.
    $setUp = { param($Name, $Record) Get-DFNextCommand -For NotSetUp -Name $Name -Download:(Test-DFSetupMayDownload -Tool $Record) }
    $tools = (Get-DFMachineRecordState).Tools
    foreach ($name in $(if ($tools) { $tools.Keys })) {
        $entry = $tools[$name]
        # First, and whatever the state is: a setup of it that failed or was cut off leaves it released.
        if (Test-DFReleasedEntry -Entry $entry) {
            $record = $Records | Where-Object name -eq $name | Select-Object -First 1
            $open = $record -and (Test-DFToolNeedsSetup -Tool $record -ToolsPath $ToolsPath)
            if ($name -in $Named -and -not $open) { continue }
            $held[$name] = [pscustomobject]@{ State = 'Released'; Detail = "$(Format-DFReleased -Entry $entry). To adopt it again: $(& $setUp $name $record)"; Failed = '' }
        } elseif ($entry['state'] -eq 'not-set-up' -and $entry['undo']?['release']) {
            $what = if ($entry['undo']['left']) { 'releasing it failed, and not everything could be put back' } else { 'releasing it was cut off' }
            $held[$name] = [pscustomobject]@{ State = 'NotSetUp'; Detail = "$what. Initialize-DFTool $name puts it back, and Reset-DFTool $name releases it"; Failed = $what }
        } elseif ($entry['state'] -eq 'not-set-up') {
            $record = $Records | Where-Object name -eq $name | Select-Object -First 1
            $problem = $entry['problem']
            $what = if (${problem}?['step']) { "couldn't $($problem['step']): $($problem['reason'])" } else { "its setup didn't finish: $(${problem}?['reason'])" }
            $held[$name] = [pscustomobject]@{ State = 'NotSetUp'; Detail = "$what. $(& $setUp $name $record) tries again"; Failed = $what }
        } elseif ($entry['state'] -eq 'skipped') {
            $held[$name] = [pscustomobject]@{ State = 'Skipped'; Detail = "left alone, as you chose. To adopt it with your existing configuration: $(Get-DFNextCommand -For Skipped -Name $name)"; Failed = '' }
        } elseif ($entry['state'] -eq 'needs-adoption') {
            $held[$name] = [pscustomobject]@{ State = 'NeedsAdoption'; Detail = Format-DFAdoptionWait -Name $name -Entry $entry; Failed = '' }
        }
    }
    foreach ($record in $Records) {
        $entry = if ($tools) { $tools[$record.name] }
        if ($held.ContainsKey($record.name) -or ($entry -and ($entry['state'] -in 'ready', 'needs-action' -or (Test-DFReleasedEntry -Entry $entry)))) { continue }
        if (-not (Test-DFToolNeedsSetup -Tool $record -ToolsPath $ToolsPath)) { continue }
        $detail = if ($null -eq $tools) { "DotForge's record can't be read" } else { "not set up on this PC yet. $(& $setUp $record.name $record) sets it up" }
        $held[$record.name] = [pscustomobject]@{ State = 'NotSetUp'; Detail = $detail; Failed = '' }
    }
    foreach ($name in $script:DFSetupHold) { $held[$name] = [pscustomobject]@{ State = ''; Detail = ''; Failed = '' } }
    $held
}

function Set-DFHeldToolStatus {
    <#
    .SYNOPSIS
        Records the status of a tool a load leaves alone.
    .PARAMETER Name
        The tool.
    .PARAMETER Held
        Its Get-DFHeldTool item.
    .PARAMETER RequestedBy
        What requested it.
    .OUTPUTS
        None.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Changes only session state.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Name, [Parameter(Mandatory)][pscustomobject]$Held, [string]$RequestedBy)
    if (-not $Held.State) { return }
    $status = New-DFToolStatus -Name $Name -State $Held.State -RequestedBy $RequestedBy -Detail $Held.Detail
    $status | Add-Member -NotePropertyName SetupFailed -NotePropertyValue $Held.Failed
    # Named by an earlier load of this session: not again.
    $earlier = $script:DFSessionStatus[$Name]
    if ($earlier -and $earlier.State -eq $Held.State) { $status.Warned = $earlier.Warned }
    $script:DFSessionStatus[$Name] = $status
}

function Select-DFLoadableRecord {
    <#
    .SYNOPSIS
        Drops the tools a load leaves alone, recording their status, before roles are given out.
    .DESCRIPTION
        One that isn't set up and isn't installed stays in: it is
        reported as Missing, so Install-DFTool -Missing finds it.
    .PARAMETER Records
        The requested records.
    .PARAMETER Held
        Get-DFHeldTool's result.
    .PARAMETER RequestedBy
        Name -> RequestedBy.
    .OUTPUTS
        List[object].
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][System.Collections.Generic.List[object]]$Records,
        [Parameter(Mandatory)][hashtable]$Held,
        [Parameter(Mandatory)][hashtable]$RequestedBy
    )
    $kept = [System.Collections.Generic.List[object]]::new()
    foreach ($record in $Records) {
        $hold = $Held[$record.name]
        if (-not $hold -or (Test-DFToolActive $record.name)) { $kept.Add($record); continue }
        if ($hold.State -in 'NotSetUp', 'NeedsAdoption' -and -not (Test-DFToolFound -Tool $record)) { $kept.Add($record); continue }
        Set-DFHeldToolStatus -Name $record.name -Held $hold -RequestedBy $RequestedBy[$record.name]
    }
    , $kept
}

# ---- Private/DFToolStatusNote.ps1
#Requires -Version 7.2

function Add-DFToolStatusNote {
    <#
    .SYNOPSIS
        Adds to each tool's status what a load doesn't look up: its links, what DotForge made that is gone, folders that differ from the XDG default, and desktop settings.
    .DESCRIPTION
        Runs when Get-DFToolStatus does. Changes nothing on the PC.
    .PARAMETER Status
        The statuses: copies, as Get-DFToolStatus returns them.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param([AllowEmptyCollection()][object[]]$Status = @())
    foreach ($item in $Status) {
        $tool = $script:DFSessionToolDb[$item.Name]
        if ($tool) { foreach ($line in Get-DFToolStatusNote -Tool $tool -Status $item) { Add-DFToolStatusDetail -Status $item -Text $line } }
    }
}

function Get-DFToolStatusNote {
    <#
    .SYNOPSIS
        The lines Add-DFToolStatusNote adds for one tool.
    .PARAMETER Tool
        The tool record.
    .PARAMETER Status
        Its status.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [Parameter(Mandatory)][pscustomobject]$Status)
    if ($Status.State -notin 'Active', 'Missing') { return }
    if ($Status.State -eq 'Active') {
        $entry = (Get-DFMachineRecordState).Tools?[$Tool.name]
        $missing = @(if ($entry) { Get-DFMissingPiece -Tool $Tool -Entry $entry })
        foreach ($link in @(if ($entry) { (Get-DFEntryOwnership -Entry $entry)?.links })) {
            if (-not $link) { continue }
            $root = [IO.Path]::GetPathRoot([string]$link.target)
            if ($root -and -not (Test-Path -LiteralPath $root)) { "$($link.target) can't be reached right now" }
            elseif (-not (Test-Path -LiteralPath $link.target)) { "$($link.target) is gone, and $($Tool.name) was set up to use it; Install-DFTool $($Tool.name) -Redo sets it up in the XDG folder" }
            elseif ($link.path -in $missing.Key) { continue }
            elseif ($link.made) { "linked $($link.path) to your existing $($link.target)" }
            elseif (-not (Test-Path -LiteralPath $link.path) -and ((Test-DFLooksOnlyInXdg -Tool $Tool -Key $link.key) -or (Get-DFHidingVariable -Tool $Tool -Path $link.path | Where-Object { $entry['locations'] -and $entry['locations'][$_.Name] -and $entry['locations'][$_.Name]['how'] -eq 'variable' }))) { "doesn't see your existing $($link.target): a link to it needs Developer Mode" }
            else { "uses your existing $($link.target)" }
        }
        if ($missing) { Get-DFToolPieceNote -Tool $Tool -Entry $entry -Piece $missing }
        foreach ($key in @(if ($entry -and $entry['locations']) { $entry['locations'].Keys })) {
            $location = $entry['locations'][$key]
            $template = if ($Tool.xdg.vars) { $Tool.xdg.vars.PSObject.Properties[$key]?.Value }
            if ($location['how'] -ne 'variable' -or -not $template) { continue }
            $default = ConvertTo-DFPath (Expand-DFXdgPath $template)
            if ($default -ne $location['path']) { "$key is $($location['path']), where it was set up; your XDG folders now give $default" }
        }
    }
    # Get-DFToolPieceNote said that an update changed them, and the same command settles the rest.
    if ($Status.State -eq 'Active' -and $missing -and (Get-DFUpdateDamage -Tool $Tool -Entry $entry -Piece $missing | Where-Object Problem -eq 'changed')) { return }
    Get-DFDesktopEnvNote -Tool $Tool -Skip (Get-DFDesktopEnvSkip -Tool $Tool -Linked (Get-DFToolLinkedVar -Name $Tool.name))
}

# ---- Private/DFTypedCommand.ps1
#Requires -Version 7.2

# Commands a tool takes over only in the line you type (a record's or role block's "typed"), never in scripts: rm, sort and cat
# are PowerShell aliases that scripts and modules use too. PSConsoleHostReadLine hands each typed line to PowerShell, so the line
# is changed there, as Microsoft's coreutils does it. What bat, eza or you defined under such a name wins: a name is taken only
# while it still means what PowerShell itself gives it, checked when you press Enter.

function Add-DFTypedCommand {
    <#
    .SYNOPSIS
        Registers the commands a tool takes over in typed lines, and starts reading those lines.
    .PARAMETER Tool
        The tool record; the programs are in its executable's folder.
    .PARAMETER Typed
        Its typed block: name -> { replaces; args }.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [AllowNull()][object]$Typed)
    if (-not $Typed) { return }
    if ($script:DFTypedCommands -isnot [hashtable]) { $script:DFTypedCommands = @{} }
    foreach ($entry in $Typed.PSObject.Properties) {
        $script:DFTypedCommands[$entry.Name] = [pscustomobject]@{ Tool = $Tool; Replaces = $entry.Value.replaces; Args = $entry.Value.args; Path = $null }
    }
    $script:DFTypedPattern = [regex]::new("(?<![\w-])(?:$(($script:DFTypedCommands.Keys | ForEach-Object { [regex]::Escape($_) }) -join '|'))(?![\w-])", 'IgnoreCase')
    Enable-DFTypedLine
}

function Enable-DFTypedLine {
    <#
    .SYNOPSIS
        Wraps PSConsoleHostReadLine so that typed lines pass through Convert-DFTypedLine. Does nothing without PSReadLine.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param()
    $reader = Get-Command -Name PSConsoleHostReadLine -CommandType Function -ErrorAction Ignore | Select-Object -First 1
    if (-not $reader -or $reader.Definition.Contains('$dfConvertLine')) { return }
    $dfReadLine = $reader.ScriptBlock
    $dfConvertLine = ${function:Convert-DFTypedLine}
    # Its first statement must be the reader's call: the reader looks at $? of your last command.
    Set-Item -Path function:global:PSConsoleHostReadLine -Value {
        [System.Diagnostics.DebuggerHidden()] param()
        $line = & $dfReadLine
        & $dfConvertLine -Line $line
    }.GetNewClosure()
    Set-Item -Path function:global:__DFQuote -Value ${function:ConvertTo-DFLiteralArgument}
}

function ConvertTo-DFLiteralArgument {
    <#
    .SYNOPSIS
        Quotes values so that a program sees them as they are. Coreutils expands * and ? itself unless they reach it in quotes, and PowerShell removes yours: rm '*.txt' would delete every text file.
    .PARAMETER Value
        One value or a list.
    .OUTPUTS
        System.String, one per value.
    #>
    param([AllowNull()][object]$Value)
    foreach ($item in $Value) { '"' + (([string]$item) -replace '(\\*)"', '$1$1\"' -replace '(\\+)$', '$1$1') + '"' }
}

function Get-DFTypedProgram {
    <#
    .SYNOPSIS
        The registered program that a typed name runs, or nothing when the name isn't free or the program is gone.
    .PARAMETER Name
        The name you typed.
    .OUTPUTS
        pscustomobject: Path; Args.
    #>
    [CmdletBinding()]
    param([AllowNull()][AllowEmptyString()][string]$Name)
    $entry = if ($Name) { $script:DFTypedCommands[$Name] }
    if (-not $entry) { return }
    $alias = Get-Alias -Name $Name -Scope Global -ErrorAction Ignore
    if ($alias) { if ($alias.Definition -ne $entry.Replaces) { return } }
    elseif (Test-Path -LiteralPath "function:global:$Name") {
        # PowerShell's own functions (mkdir) say which cmdlet they stand for. (Get-Item finds nothing under function:global:.)
        $definition = (Get-Item -LiteralPath "function:$Name").Definition
        if (-not $entry.Replaces -or $definition -notmatch "\.FORWARDHELPTARGETNAME $([regex]::Escape($entry.Replaces))\s") { return }
    }
    if (-not $entry.Path) {
        $program = Resolve-DFToolExecutable -Tool $entry.Tool
        if (-not $program) { return }
        $entry.Path = Join-Path (Split-Path $program) "$Name.exe"
    }
    if ([IO.File]::Exists($entry.Path)) { [pscustomobject]@{ Path = $entry.Path; Args = $entry.Args } }
}

function Convert-DFTypedLine {
    <#
    .SYNOPSIS
        Returns a typed line with the registered commands replaced by their programs. A line it can't read comes back as it was.
    .PARAMETER Line
        The line.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([AllowNull()][AllowEmptyString()][string]$Line)
    if (-not $Line -or -not $script:DFTypedPattern -or -not $script:DFTypedPattern.IsMatch($Line)) { return $Line }
    try {
        $problems = $null
        $ast = [System.Management.Automation.Language.Parser]::ParseInput($Line, [ref]$null, [ref]$problems)
        if ($problems) { return $Line }
        $edits = @(foreach ($command in $ast.FindAll({ $args[0] -is [System.Management.Automation.Language.CommandAst] }, $true)) {
            if ($command.InvocationOperator -ne 'Unknown' -or (Test-DFInFunction -Ast $command)) { continue }
            $program = Get-DFTypedProgram -Name $command.GetCommandName()
            if ($program) { Get-DFTypedEdit -Command $command -Program $program }
        })
        $text = [System.Text.StringBuilder]::new($Line)
        foreach ($edit in $edits | Sort-Object -Property Start, Rank -Descending) { $null = $text.Remove($edit.Start, $edit.End - $edit.Start).Insert($edit.Start, $edit.Text) }
        $text.ToString()
    } catch {
        Write-Debug "DotForge: the typed line stays as it is: $($_.Exception.Message)"
        $Line
    }
}

function Test-DFInFunction {
    <#
    .SYNOPSIS
        Whether a command is in the body of a function you define in the line: that runs later, like a script.
    .PARAMETER Ast
        The command.
    .OUTPUTS
        System.Boolean.
    #>
    [OutputType([bool])]
    param([Parameter(Mandatory)][System.Management.Automation.Language.Ast]$Ast)
    for ($parent = $Ast.Parent; $parent; $parent = $parent.Parent) { if ($parent -is [System.Management.Automation.Language.FunctionDefinitionAst]) { return $true } }
    $false
}

function Get-DFTypedEdit {
    <#
    .SYNOPSIS
        The text changes that make one typed command run its program.
    .DESCRIPTION
        A plain command only gets the program's path. One with quoted wildcards,
        variables or expressions among its arguments runs in a block that hands
        quotes through (Legacy argument passing) and reports a failure, so that
        && and || still work.
    .PARAMETER Command
        The command's syntax tree.
    .PARAMETER Program
        Get-DFTypedProgram's result.
    .OUTPUTS
        pscustomobject: Start; End; Text; Rank (the order at one position).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][System.Management.Automation.Language.CommandAst]$Command, [Parameter(Mandatory)][pscustomobject]$Program)
    $run = "& '$($Program.Path.Replace("'", "''"))'$(foreach ($argument in $Program.Args) { " $argument" })"
    $name = $Command.CommandElements[0].Extent
    $quoted = @(Get-DFTypedArgumentEdit -Element @($Command.CommandElements | Select-Object -Skip 1))
    if (-not $quoted) { return [pscustomobject]@{ Start = $name.StartOffset; End = $name.EndOffset; Text = $run; Rank = 0 } }
    $pipeline = $Command.Parent
    $piped = $pipeline -is [System.Management.Automation.Language.PipelineAst] -and $pipeline.PipelineElements.IndexOf($Command) -gt 0
    $parameter = if ($piped) { '[Parameter(ValueFromPipeline)]$__DFInput' }
    $open = "& { [CmdletBinding()] param($parameter) end { `$ErrorActionPreference = `$global:ErrorActionPreference; `$PSNativeCommandArgumentPassing = 'Legacy'; $(if ($piped) { '$input | ' })$run"
    # The error only makes the block fail; -ErrorAction Ignore keeps it off the screen, and the preference above keeps yours visible.
    $close = '; if ($LASTEXITCODE) { $PSCmdlet.WriteError([System.Management.Automation.ErrorRecord]::new([System.Exception]::new(), ''Failed'', 0, $null)) } } } -ErrorAction Ignore'
    [pscustomobject]@{ Start = $name.StartOffset; End = $name.EndOffset; Text = $open; Rank = 0 }
    $quoted | Where-Object Text
    [pscustomobject]@{ Start = $Command.Extent.EndOffset; End = $Command.Extent.EndOffset; Text = $close; Rank = 2 }
}

function Get-DFTypedArgumentEdit {
    <#
    .SYNOPSIS
        The changes that keep quoted arguments quoted. Nothing when no argument needs that.
    .PARAMETER Element
        The command's arguments, as syntax trees.
    .OUTPUTS
        pscustomobject: as Get-DFTypedEdit's. One without Text means only that the command needs the block.
    #>
    [CmdletBinding()]
    param([AllowEmptyCollection()][object[]]$Element = @())
    for ($i = 0; $i -lt $Element.Count; $i++) {
        # 'a'* is one word to you and two arguments to PowerShell: join what touches.
        $word = @($Element[$i])
        while ($i + 1 -lt $Element.Count -and $Element[$i + 1].Extent.StartOffset -eq $Element[$i].Extent.EndOffset) { $i++; $word += $Element[$i] }
        $joined = $word.Count -gt 1
        for ($n = 0; $n -lt $word.Count; $n++) {
            $extent = $word[$n].Extent
            $kind = "$($word[$n].PSObject.Properties['StringConstantType']?.Value)"
            $raw = $word[$n] -is [System.Management.Automation.Language.CommandParameterAst] -or $kind -eq 'BareWord' -or
                ($word[$n] -is [System.Management.Automation.Language.VariableExpressionAst] -and $word[$n].Splatted)
            $constant = $word[$n] -is [System.Management.Automation.Language.StringConstantExpressionAst]
            if (-not $joined) {
                if ($raw) {
                    if ($extent.Text.Contains('"')) { [pscustomobject]@{ Start = $extent.StartOffset; End = $extent.StartOffset; Text = ''; Rank = 0 } }
                    continue
                }
                if ($constant -and $word[$n].Value -and $word[$n].Value.IndexOfAny([char[]]'*?["') -lt 0) { continue }
            }
            $before = if ($raw) { '"' } else { '(__DFQuote ' }
            $after = if ($raw) { '"' } else { ')' }
            if ($joined) {
                $before = $(if ($n) { ' + ' } else { '(' }) + $before
                if ($n -eq $word.Count - 1) { $after += ')' }
            }
            if ($raw) {
                [pscustomobject]@{ Start = $extent.StartOffset; End = $extent.EndOffset; Text = "$before$($extent.Text.Replace('"', '`"'))$after"; Rank = 1 }
            } else {
                [pscustomobject]@{ Start = $extent.StartOffset; End = $extent.StartOffset; Text = $before; Rank = 1 }
                [pscustomobject]@{ Start = $extent.EndOffset; End = $extent.EndOffset; Text = $after; Rank = 0 }
            }
        }
    }
}

# ---- Private/Enable-DFToolNeed.ps1
#Requires -Version 7.2

function Get-DFStatusRequest {
    <#
    .SYNOPSIS
        The tools this session asked for, as request entries, so that a later activation covers them too.
    .OUTPUTS
        pscustomobject per tool: Name, RequestedBy, Excluded.
    #>
    [CmdletBinding()]
    param()
    if (-not $script:DFSessionStatus) { return }
    foreach ($status in @($script:DFSessionStatus.Values)) {
        if ($status.State -ne 'Excluded') { [pscustomobject]@{ Name = $status.Name; RequestedBy = $status.RequestedBy; Excluded = $false } }
    }
}

function Enable-DFToolNeed {
    <#
    .SYNOPSIS
        Loads, in this shell only, the package manager a program is only found with, so that a command can find the program and ask that manager about it.
    .DESCRIPTION
        For a tool a command works on, and that new shells don't load: a
        program from cargo isn't on PATH then, and nor is cargo. Also covers a
        tool without packages of its own, which comes with the one it requires
        (cargo with rustup). Loads only what the machine record has and
        ExcludeTools doesn't name. One that turns out to be gone leaves no
        trace in the session's status.
    .PARAMETER Tool
        The tool record.
    .PARAMETER ToolsPath
        Tools folder. Default: the module's Tools/.
    .OUTPUTS
        System.Boolean: whether there was something to load.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [string]$ToolsPath)
    $pathArgs = if ($ToolsPath) { @{ ToolsPath = $ToolsPath } } else { @{} }
    $names = @(Get-DFToolBringer -Tool $Tool)
    $entries = (Get-DFMachineRecordState).Tools
    $excluded = @(Get-DFExcludedToolNames)
    $names = @($names | Where-Object { ${entries}?[$_] -and $_ -notin $excluded -and -not (Test-DFToolActive $_) } | Select-Object -Unique)
    if (-not $names) { return $false }
    Write-Verbose "DotForge: loading $($names -join ', ') in this shell, to find $($Tool.name)."
    # Loading changes nothing on the PC, so a caller's -WhatIf doesn't apply to it.
    $WhatIfPreference = $false
    $known = @(if ($script:DFSessionStatus) { $script:DFSessionStatus.Keys })
    $request = @(Get-DFStatusRequest | Where-Object { $_.Name -notin $names }) + @($names | ForEach-Object { [pscustomobject]@{ Name = $_; RequestedBy = "needed by $($Tool.name)"; Excluded = $false } })
    $null = Invoke-DFSessionActivation -Request $request @pathArgs 3>$null 6>$null
    foreach ($name in @($script:DFSessionStatus.Keys)) { if ($name -notin $known -and -not (Test-DFToolActive $name)) { $script:DFSessionStatus.Remove($name) } }
    $true
}

function Get-DFToolBringer {
    <#
    .SYNOPSIS
        The tools a program is known to come with, so that it's only on PATH once they have loaded.
    .DESCRIPTION
        The package manager in the machine record (Get-DFToolNeed), and, for a
        tool without packages of its own, the one it requires (cargo with rustup).
    .PARAMETER Tool
        The tool record.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Tool)
    Get-DFToolNeed -Name $Tool.name
    if (-not $Tool.packages -or -not @($Tool.packages.PSObject.Properties).Count) {
        Get-DFRequiredTool -Tool $Tool
    }
}

# ---- Private/Find-DFToolSource.ps1
#Requires -Version 7.2

$script:DFManagerOpsLoaded = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)

function Import-DFManagerOps {
    <#
    .SYNOPSIS
        Loads a manager's Tools/<name>.manage.ps1 (its list and outdated functions), once per session.
    .DESCRIPTION
        A manager's companion runs only when the manager is an active tool,
        but npm may have installed tools without npm being in Tools, so its
        list and outdated functions live in a separate file loaded when a
        command needs them. Each function the file defines becomes a function
        of DotForge's own scope. No file: nothing happens.
    .PARAMETER Manager
        The manager's tool record.
    .PARAMETER ToolsPath
        The Tools folder, for a record with no folder of its own; a loaded
        record's manage file is next to its JSON.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Manager, [string]$ToolsPath = (Join-Path $PSScriptRoot '../Tools'))
    $path = Join-Path (Get-DFToolFolder -Tool $Manager -Default $ToolsPath) "$($Manager.name).manage.ps1"
    if (-not $script:DFManagerOpsLoaded.Add($path) -or -not (Test-Path -LiteralPath $path)) { return }
    # Dot-sourcing here would define the functions in this function's scope
    # only; define each one at script scope instead.
    $ast = [System.Management.Automation.Language.Parser]::ParseFile($path, [ref]$null, [ref]$null)
    foreach ($fn in $ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $false)) {
        # Loading a function changes nothing on the PC, so a caller's -WhatIf doesn't apply to it.
        Set-Item -Path "function:script:$($fn.Name)" -Value $fn.Body.GetScriptBlock() -WhatIf:$false -Confirm:$false
    }
}

function Get-DFManagerInstalled {
    <#
    .SYNOPSIS
        What a manager has installed, from its list function: rows of Id, Installed and Available.
    .DESCRIPTION
        Calls the function named by the block's list with -Manager. A missing
        function, one that throws, and rows without a text Id all count as
        "nothing installed", never an error. With -Cache, each manager is asked
        once per command run. The manager sees its location variables, as when
        it installs: bun lists the packages in BUN_INSTALL.
    .PARAMETER Manager
        The manager's tool record.
    .PARAMETER Block
        Its installs block for the source.
    .PARAMETER Operation
        list (what is installed) or outdated (what has an update).
    .PARAMETER Cache
        A hashtable kept for one command run. A list that failed also leaves '<key>|failed' in it.
    .PARAMETER ToolDb
        Every tool record, for the variables of the tools the manager requires.
    .OUTPUTS
        PSCustomObject[]: Id, Installed, Available.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject[]])]
    param(
        [Parameter(Mandatory)][pscustomobject]$Manager,
        [Parameter(Mandatory)][pscustomobject]$Block,
        [ValidateSet('list', 'outdated')][string]$Operation = 'list',
        [hashtable]$Cache = @{},
        [hashtable]$ToolDb = @{}
    )
    $key = "$($Manager.name)|$($Block.from)|$Operation"
    if ($Cache.ContainsKey($key)) { return $Cache[$key] }
    # Asking changes nothing, so a caller's -WhatIf doesn't apply: under it, scoop's own list comes back empty.
    $WhatIfPreference = $false
    $function = $Block.$Operation
    $rows = @(if ($function -and (Get-Command $function -ErrorAction Ignore)) {
        $changes = @(Set-DFCommandEnvironment -Environment (Get-DFInstallEnvironment -Manager $Manager -ToolDb $ToolDb) -Manager $Manager.name)
        try {
            & $function -Manager $Manager | Where-Object { $_ -is [pscustomobject] -and $_.PSObject.Properties['Id']?.Value -is [string] -and $_.Id }
        } catch {
            $Cache["$key|failed"] = $true
            Write-Verbose "DotForge: $($Manager.name) $Operation failed: $($_.Exception.Message)"
        } finally { Restore-DFCommandEnvironment -Changes $changes }
    })
    $Cache[$key] = $rows
    $rows
}

function Find-DFToolSource {
    <#
    .SYNOPSIS
        Finds which manager a tool was installed through, by asking the managers of its own sources.
    .DESCRIPTION
        Asks only the managers of the sources in the tool's packages: first the
        one DotForge recorded when it installed the tool (winget also lists what
        choco installed), and there the package it noted before the one in the tool's record, which may name another by now. Then in install precedence (Get-DFInstallSourceOrder: InstallVia, the tool's
        install.prefer, InstallOrder, DotForge's order), then any source that
        order left out (IncludeSources, ExcludeSources), since a tool may have
        been installed through it before. Managers that aren't installed are skipped. The first
        manager whose list has the tool's id (or its feed-qualified id) wins,
        so a tool installed twice is reported under the first one found. A
        manager that declares no list (a version manager such as fnm) gets
        the tool only when no listing manager has it and the tool is installed.
    .PARAMETER Tool
        The tool record.
    .PARAMETER ToolDb
        Name -> tool record; must include the manager records.
    .PARAMETER Cache
        A hashtable kept for one command run, so each manager is asked once.
    .PARAMETER ToolsPath
        The Tools folder (for Tools/<manager>.manage.ps1).
    .PARAMETER All
        Every manager that lists the tool, not only the first. Nothing when none does.
    .OUTPUTS
        PSCustomObject: Tool, Source, Manager, Block, Id, Feed (when the manager lists it), Installed, Detail. Manager is $null when not found; Detail says why.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][pscustomobject]$Tool,
        [Parameter(Mandatory)][hashtable]$ToolDb,
        [hashtable]$Cache = @{},
        [string]$ToolsPath = (Join-Path $PSScriptRoot '../Tools'),
        [switch]$All
    )
    $have = @(if ($Tool.packages) { $Tool.packages.PSObject.Properties | Where-Object { Get-DFPackageRef $_.Value } | ForEach-Object { $_.Name } })
    $entry = (Get-DFMachineRecordState).Tools?[$Tool.name]
    $noted = ${entry}?['package']
    $recorded = @(${entry}?['source'] | Where-Object { $_ -and ($_ -in $have -or $noted) })
    $sources = @($recorded + @(Get-DFInstallSourceOrder -Tool $Tool -ToolDb $ToolDb 3>$null) + $have | Select-Object -Unique)
    $asked = [System.Collections.Generic.List[string]]::new()
    $unlisted = $null
    foreach ($source in $sources) {
        $ref = Get-DFPackageRef $Tool.packages?.PSObject.Properties[$source]?.Value
        $own = if ($source -in $recorded) { $noted }
        foreach ($manager in Get-DFSourceManager -Source $source -ToolDb $ToolDb) {
            if (-not (Test-DFToolFound -Tool $manager)) { continue }
            $block = Get-DFInstallBlock -Manager $manager -Source $source
            if (-not $asked.Contains($manager.name)) { $asked.Add($manager.name) }
            if (-not $block.list) {
                if (-not $unlisted) { $unlisted = [pscustomobject]@{ Source = $source; Manager = $manager; Block = $block; Id = ${own}?['id'] ?? $ref.Id } }
                continue
            }
            Import-DFManagerOps -Manager $manager -ToolsPath $ToolsPath
            $ids = @(Get-DFPackageListId -Id (${own}?['id']) -Feed (${own}?['feed']) -Block $block) + @(Get-DFPackageListId -Id (${ref}?.Id) -Feed (${ref}?.Feed?.name) -Block $block)
            $rows = @(Get-DFManagerInstalled -Manager $manager -Block $block -Cache $Cache -ToolDb $ToolDb)
            $row = foreach ($id in $ids) { $rows | Where-Object Id -eq $id | Select-Object -First 1 }
            $row = $row | Select-Object -First 1
            if (-not $row) { continue }
            $found = [pscustomobject]@{ Tool = $Tool.name; Source = $source; Manager = $manager; Block = $block; Id = $row.Id; Feed = "$($row.PSObject.Properties['Feed']?.Value)"; Installed = $row.Installed; Detail = "via $($manager.name)" }
            if (-not $All) { return $found }
            $found
        }
    }
    if ($All) { return }
    # A version manager (fnm, mise) can't list what it installed by the tool's
    # id (node's is "--lts"), so an installed tool no listing manager claims is
    # credited to the first installed one, in precedence.
    if ($unlisted -and (Test-DFToolFound -Tool $Tool)) {
        return [pscustomobject]@{ Tool = $Tool.name; Source = $unlisted.Source; Manager = $unlisted.Manager; Block = $unlisted.Block; Id = $unlisted.Id; Feed = ''; Installed = $null; Detail = "via $($unlisted.Manager.name) (it can't list what it installed)" }
    }
    $detail = if (-not $sources) { 'its record lists no packages' } elseif ($asked.Count) { "not installed through any of: $($asked -join ', ')" } else { "no manager for $($sources -join ', ') is installed" }
    [pscustomobject]@{ Tool = $Tool.name; Source = $null; Manager = $null; Block = $null; Id = $null; Feed = ''; Installed = $null; Detail = $detail }
}

# ---- Private/Format-DFHomePath.ps1
#Requires -Version 7.2

function Format-DFHomePath {
    <#
    .SYNOPSIS
        A path to show, with the home folder written as ~.
    .PARAMETER Path
        A canonical path.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Path)
    $home_ = $HOME + [IO.Path]::DirectorySeparatorChar
    if ($Path.StartsWith($home_, [StringComparison]::OrdinalIgnoreCase)) { '~' + $Path.Substring($HOME.Length) } else { $Path }
}

# ---- Private/Get-DFCachedCommandOutput.ps1
#Requires -Version 7.2

function Get-DFCachedCommandOutput {
    <#
    .SYNOPSIS
        Returns the cached stdout of a deterministic external command,
        regenerating only when the resolved executable itself has changed.
    .DESCRIPTION
        For companions like carapace/zoxide/mdcat/scoop-search whose init
        output is a pure function of the tool's own build -- verified
        byte-identical across repeated runs (see
        docs/superpowers/specs/2026-09-05-startup-perf-audit.md) -- with no
        session input to fingerprint on (unlike vivid's theme name, see
        Tools/vivid.ps1). The fingerprint is the resolved executable's path
        plus its LastWriteTimeUtc: a file stat, not a process spawn, so the
        cache-hit path never pays for a version check. A tool upgrade
        (which rewrites the file) or a switch to a differently-located
        binary both correctly invalidate the cache.

        Falls back to always calling -Generate, uncached, when
        -Executable does not resolve, or it
        resolves to something with no backing file (a function or alias
        stand-in, e.g. how tests/scoop.Tests.ps1 stubs scoop-search --
        Get-Command's .Source on a function is not a usable file path) --
        these companions register real functionality (completions, cd
        hooks), so degrading to "slower but correct" beats "skip it
        entirely" the way Tools/vivid.ps1's cosmetic LS_COLORS cache does.

        Never caches a falsy result (empty string or $null) -- a transient
        failure is retried next session rather than remembered.
    .PARAMETER Name
        Cache key, distinct per companion (e.g. 'carapace-init'). Backs the
        files $XDG_CACHE_HOME/dotforge/<Name>.txt and <Name>.key.
    .PARAMETER Executable
        The command name to resolve and fingerprint (e.g. 'carapace').
    .PARAMETER Generate
        Scriptblock producing the real output on a cache miss.
    .PARAMETER ExtraKey
        Optional text folded into the fingerprint, for output that also depends
        on something besides the executable (carapace's init also depends on the
        spec files in its specs folder). When it changes, the cache regenerates.
        Keep it cheap to compute: it runs on every call.
    .PARAMETER Force
        Bypass the cache and regenerate unconditionally.
    .EXAMPLE
        Get-DFCachedCommandOutput -Name 'carapace-init' -Executable 'carapace' -Generate {
            carapace _carapace powershell | Out-String
        }
    .OUTPUTS
        [string]
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][string]$Executable,
        [Parameter(Mandatory)][scriptblock]$Generate,
        [string]$ExtraKey,
        [switch]$Force
    )

    $cmd = Get-Command $Executable -ErrorAction Ignore
    if (-not $cmd -or -not $cmd.Source -or -not (Test-Path $cmd.Source -PathType Leaf)) {
        return & $Generate
    }

    $target = Resolve-DFExecutableTarget -Path $cmd.Source
    $fingerprint = "$target|$((Get-Item $target).LastWriteTimeUtc.Ticks)"
    if ($ExtraKey) { $fingerprint += "|$ExtraKey" }
    Get-DFFingerprintCache -Name $Name -Fingerprint $fingerprint -Generate $Generate -Force:$Force
}

function Resolve-DFExecutableTarget {
    <#
    .SYNOPSIS
        Resolves a launcher (scoop shim or filesystem link) to the real
        executable it starts, so its file identity tracks tool upgrades.
    .DESCRIPTION
        A scoop shim (`shims\<name>.exe`) is a generic launcher that scoop
        never rewrites on upgrade -- the tool's identity lives in the sibling
        `<name>.shim` file's `path = "..."` line. Fingerprinting the shim
        itself would leave Get-DFCachedCommandOutput's cache stale across
        upgrades. Symlinks (e.g. winget's Links directory) are followed to
        their final target. Any failure -- unreadable or malformed shim,
        missing target -- degrades silently to the input path. Catalogued in
        docs/external-dependencies.md.
    .PARAMETER Path
        Absolute path of the resolved command (Get-Command's .Source).
    .EXAMPLE
        Resolve-DFExecutableTarget -Path (Get-Command carapace).Source
    .OUTPUTS
        [string]
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Path)

    try {
        $target = (Get-DFLauncherTarget -Path $Path)?.Target
        if ($target -and [IO.File]::Exists($target)) { return $target }
    } catch {
        Write-Verbose "Resolve-DFExecutableTarget: falling back to '$Path': $_"
    }
    $Path
}

function Get-DFLauncherTarget {
    <#
    .SYNOPSIS
        What a launcher (scoop shim or filesystem link) says it starts, there or not.
    .PARAMETER Path
        Absolute path of a program.
    .OUTPUTS
        pscustomobject: Target (empty when it can't be told) and Arguments (it
        adds arguments of its own). Nothing for a program that is no launcher.
        Throws when it can't be read.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)
    $shim = [IO.Path]::ChangeExtension($Path, '.shim')
    if ([IO.File]::Exists($shim)) {
        $target = ''; $arguments = $false
        foreach ($line in [IO.File]::ReadAllLines($shim)) {
            if ($line -match '^\s*args\s*=\s*\S') { $arguments = $true }
            elseif (-not $target -and $line -match '^\s*path\s*=\s*"?(.+?)"?\s*$') { $target = ConvertTo-DFPath $Matches[1] }
        }
        return [pscustomobject]@{ Target = $target; Arguments = $arguments }
    }
    if (-not ([IO.File]::GetAttributes($Path) -band [IO.FileAttributes]::ReparsePoint)) { return }
    [pscustomobject]@{ Target = "$([IO.File]::ResolveLinkTarget($Path, $true)?.FullName)"; Arguments = $false }
}

# ---- Private/Get-DFConfiguredTheme.ps1
#Requires -Version 7.2

function Get-DFConfiguredTheme {
    <#
    .SYNOPSIS
        Resolves a tool's theme name from the session config, honoring a per-tool key,
        then a shared 'Theme' key, then a caller default.
    .DESCRIPTION
        The fallback chain shared by every themed DotForge tool:
          1. Get-DFConfig $ToolKey   (e.g. 'GlowTheme', 'MdvTheme')
          2. Get-DFConfig Theme      (the cross-tool key)
          3. $Default                     (the tool's built-in default; may be $null)
        Family-name -> tool-dialect mapping (e.g. 'catppuccin' -> 'catppuccin-mocha')
        is deliberately NOT done here — it differs per tool and stays in each sidecar.
    .PARAMETER ToolKey
        The per-tool config key to check first (e.g. 'MdcatTheme').
    .PARAMETER Default
        Value returned when neither the per-tool key nor 'Theme' is set. Defaults to $null.
    .OUTPUTS
        [string] the resolved theme name, or $null.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$ToolKey,
        [string]$Default
    )

    $perTool = Get-DFConfig $ToolKey
    if ($perTool) { return $perTool }
    $shared = Get-DFConfig Theme
    if ($shared) { return $shared }
    $Default
}

function Resolve-DFThemeFile {
    <#
    .SYNOPSIS
        Finds a tool's theme file: an absolute path, the user's themes folder, or the bundled copy.
    .DESCRIPTION
        Looks, in order, for -Name as an existing absolute path (file or folder);
        then <XDG config>\<Tool>\themes\<Name>.json or the folder <Name> there;
        then <BundledDir>\<Name>.json or the folder <BundledDir>\<Name>.
        Returns the first that exists, or $null. Used by the fzf, psreadline and
        glow companions, which capture it with ${function:Resolve-DFThemeFile}
        so their global functions can call it.
    .PARAMETER Tool
        The tool's folder name under XDG config (e.g. 'fzf').
    .PARAMETER Name
        A theme name or an absolute path to a theme file.
    .PARAMETER BundledDir
        The companion's bundled themes folder (e.g. Tools\fzf).
    .OUTPUTS
        System.String, or $null when nothing is found.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$Tool,
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][string]$BundledDir
    )
    if ([System.IO.Path]::IsPathRooted($Name)) {
        return (Test-Path $Name) ? $Name : $null
    }
    # In each place a <Name>.json file, else a <Name> folder (for a tool that reads its theme from a folder).
    foreach ($dir in (Join-Path (Get-DFXdgPath Config) $Tool 'themes'), $BundledDir) {
        $file = Join-Path $dir "$Name.json"
        if (Test-Path $file -PathType Leaf) { return $file }
        $folder = Join-Path $dir $Name
        if (Test-Path $folder -PathType Container) { return $folder }
    }
    $null
}

# ---- Private/Get-DFCoreutilsShadowSet.ps1
#Requires -Version 7.2

function Get-DFCoreutilsShadowSet {
    <#
    .SYNOPSIS
        Returns the command names the coreutils readline hook rewrites in this host,
        or an empty array when no hook applies here.
    .PARAMETER ProfilePath
        Profile files to scan for a not-yet-loaded hook. Defaults to the two the
        coreutils installer targets. Tests pass an explicit path.
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param([string[]]$ProfilePath)

    # Coreutils for Windows injects a PSConsoleHostReadLine override into a profile.
    # That hook rewrites matching command names to '<name>.cmd' BEFORE PowerShell
    # resolves them, so no alias, function, or -Force can win — the name is gone before
    # resolution starts. It also means Get-Command still reports DotForge's version, so
    # the conflict is invisible to normal probing.

    # 1. Authoritative: the hook has already run, so read the exact set it consults.
    #    O(1), in-memory, and true only where the hook actually loaded.
    $var = Get-Variable -Name '__COREUTILS__' -Scope Global -ErrorAction Ignore
    if ($var -and $var.Value) { return [string[]]@($var.Value) }

    # 2. The hook has not run YET. This is the normal case, not an edge case: profiles
    #    load CurrentUserAllHosts (where Start-DFSession typically lives) BEFORE
    #    CurrentUserCurrentHost (where the installer writes the hook). Relying on the
    #    variable alone makes this check dead code in a real profile.
    #
    #    Scanning $PROFILE.*CurrentHost keeps the host-accuracy that made the variable
    #    attractive: those paths are per-host, so a host the installer never touched
    #    (VS Code reads Microsoft.VSCode_profile.ps1) finds no marker and correctly
    #    reports no conflict. Reading the registry or shelling out to
    #    'coreutils-manager status' (~22ms) would report machine state instead and
    #    raise false conflicts in such hosts.
    if (-not $PSBoundParameters.ContainsKey('ProfilePath')) {
        $ProfilePath = @($PROFILE.CurrentUserCurrentHost, $PROFILE.AllUsersCurrentHost)
    }

    # Section marker written by the installer around its injected block.
    $marker = '60b36fc6-2d59-49df-be51-28dd2f4c3c9a'

    foreach ($path in @($ProfilePath | Where-Object { $_ })) {
        if (-not (Test-Path $path -PathType Leaf)) { continue }
        $text = Get-Content $path -Raw -ErrorAction Ignore
        if (-not $text -or $text -notmatch $marker) { continue }

        # Parse the enabled list out of the injected block. Do NOT match against the
        # hook function's own definition instead: the command array lives at profile
        # top level, outside PSConsoleHostReadLine, and the function body only holds
        # the 'ls'/'la' literals of its switch statement — matching there reports the
        # exact inverse of the truth.
        $m = [regex]::Match($text, "(?s)__COREUTILS__\s*=.*?@\((.*?)\)")
        if (-not $m.Success) { continue }

        $names = $m.Groups[1].Value -split ',' |
            ForEach-Object { $_.Trim().Trim("'", '"') } |
            Where-Object { $_ }
        if ($names) { return [string[]]@($names) }
    }

    # Nothing here recognises coreutils, or its generated shape changed. Either way the
    # conflict check silently disables itself — deliberate: this is a diagnostic, never
    # a correctness dependency.
    return @()
}

# ---- Private/Get-DFElevationMethod.ps1
#Requires -Version 7.2

function Test-DFWindowsSudoInline {
    <#
    .SYNOPSIS
        Whether Windows' built-in sudo is on in inline mode (Settings > System > For developers) and on PATH.
    .DESCRIPTION
        Windows' sudo is off until the user turns it on; only inline mode runs
        the command in this console, so its output can be read.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param()
    if (-not $IsWindows) { return $false }
    $enabled = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Sudo' -Name Enabled -ErrorAction Ignore).Enabled
    $enabled -eq 3 -and [bool](Get-Command sudo.exe -CommandType Application -ErrorAction Ignore)
}

function Get-DFElevationMethod {
    <#
    .SYNOPSIS
        How a command that needs administrator rights gets them in this shell.
    .DESCRIPTION
        In order: the shell is already elevated (Direct); an elevator tool (the
        elevator role, e.g. gsudo) that is installed or installed earlier in the
        same plan (Elevator); Windows' sudo in inline mode (WindowsSudo); a
        separate administrator window through Start-Process -Verb RunAs (RunAs).
        The last two need a person to answer the admin prompt, so a
        non-interactive host gets Unavailable instead. An elevator is used
        even then, as installs always have.
    .PARAMETER ToolDb
        Name -> tool record; the elevator role's members come from it.
    .PARAMETER IsAvailable
        { param($record) } -> whether that tool is installed now.
    .PARAMETER Planned
        Tools installed earlier in the same plan.
    .OUTPUTS
        PSCustomObject: Method (Direct, Elevator, WindowsSudo, RunAs, Unavailable), Executable,
        Detail, and Tool (the elevator's name, for Elevator).
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [hashtable]$ToolDb = @{},
        [scriptblock]$IsAvailable = { param($t) Test-DFToolFound -Tool $t },
        [string[]]$Planned = @()
    )
    $method = { param($name, $exe, $detail, $tool) [pscustomobject]@{ Method = $name; Executable = $exe; Detail = $detail; Tool = $tool } }
    if (Test-DFElevated) { return & $method 'Direct' $null 'already elevated' }
    $elevators = @(Get-DFRoleMember -Role 'elevator' -Tools @($ToolDb.Values))
    $elevator = @($elevators | Where-Object { & $IsAvailable $_ }) + @($elevators | Where-Object { $_.name -in $Planned }) | Select-Object -First 1
    if ($elevator) { return & $method 'Elevator' $elevator.executable "through $($elevator.name)" $elevator.name }
    if (-not (Test-DFInteractiveHost)) { return & $method 'Unavailable' $null 'no one to answer the admin prompt' }
    if (Test-DFWindowsSudoInline) { return & $method 'WindowsSudo' 'sudo' "through Windows' sudo" }
    & $method 'RunAs' $null 'in a separate administrator window (exit code only)'
}

# ---- Private/Get-DFGroupDb.ps1
#Requires -Version 7.2

function Get-DFGroupDb {
    <#
    .SYNOPSIS
        Loads the predefined tool groups (data/groups.json), cached for the session.
    .DESCRIPTION
        Groups are DotForge-owned lists users request as +name in
        Start-DFSession's Tools and ExcludeTools. They are curated data kept in
        one file, a deliberate exception to the plugin rule against central
        tool-keyed lists (docs/plugin-architecture.md). tests/Groups.Tests.ps1
        checks that members exist and that groups don't nest.
    .PARAMETER Path
        Read this file instead of the shipped one. Not cached.
    .OUTPUTS
        System.Collections.Specialized.OrderedDictionary (case-insensitive):
        group name -> @{ Description; Tools }.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param([string]$Path)
    if (-not $Path -and $script:DFGroupDb) { return $script:DFGroupDb }
    $file = $Path ? $Path : (Join-Path $PSScriptRoot '..' 'data' 'groups.json')
    $db = [System.Collections.Specialized.OrderedDictionary]::new([System.StringComparer]::OrdinalIgnoreCase)
    $raw = Get-Content $file -Raw | ConvertFrom-Json
    foreach ($g in $raw.PSObject.Properties) {
        $db[$g.Name] = [pscustomobject]@{ Description = [string]$g.Value.description; Tools = [string[]]@($g.Value.tools) }
    }
    if (-not $Path) { $script:DFGroupDb = $db }
    $db
}

# The groups whose members are in the machine record, so they differ on each PC. They work in Tools only, and never install anything.
$script:DFRecordGroups = [ordered]@{
    manual  = 'Tools you installed by name on this PC (Install-DFTool <name>)'
    managed = 'Every tool DotForge manages on this PC, installed or adopted'
}

function Get-DFRecordGroup {
    <#
    .SYNOPSIS
        The groups that come from this PC's record: +manual and +managed.
    .OUTPUTS
        System.Collections.Specialized.OrderedDictionary, as Get-DFGroupDb: group name -> @{ Description; Tools }.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param()
    $groups = [System.Collections.Specialized.OrderedDictionary]::new([System.StringComparer]::OrdinalIgnoreCase)
    $groups['manual'] = [pscustomobject]@{ Description = $script:DFRecordGroups['manual']; Tools = [string[]]@(Get-DFManualTool) }
    $groups['managed'] = [pscustomobject]@{ Description = $script:DFRecordGroups['managed']; Tools = [string[]]@(Get-DFManagedTool) }
    $groups
}

function Test-DFRecordGroup {
    <#
    .SYNOPSIS
        Whether a Tools entry, or what requested a tool, is a group from the record (+manual, +managed).
    .PARAMETER Entry
        The entry, with its +.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([AllowEmptyString()][AllowNull()][string]$Entry)
    $Entry -and $Entry.StartsWith('+') -and $script:DFRecordGroups.Contains($Entry.Substring(1))
}

# ---- Private/Get-DFInstalledModule.ps1
#Requires -Version 7.2

function Get-DFInstalledModule {
    <#
    .SYNOPSIS
        Lists every installed version of every module installed from a gallery, with its scope. Tests replace this function.
    .DESCRIPTION
        Asks PSResourceGet for one scope at a time, so the scope asked for is
        the answer: without -Scope it returns only your own modules, and the
        location it reports is never corrected when a folder moves. Installed
        scripts are left out. A scope that can't be read, or a module whose
        version can't, gives a warning.

        Tools/psresource.manage.ps1 has its own reader for Update-DFTool,
        which covers only your own modules and one version of each.
    .PARAMETER Scope
        CurrentUser, AllUsers or both (default).
    .OUTPUTS
        PSCustomObject per installed version: Name, Scope, Version (ConvertTo-DFModuleVersion's text),
        Repository (the one it was installed from; may be empty).
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([ValidateSet('CurrentUser', 'AllUsers')][string[]]$Scope = @('CurrentUser', 'AllUsers'))
    foreach ($oneScope in $Scope) {
        try {
            # Module-qualified: an old PowerShellGet beta can hide PSResourceGet's commands.
            $resources = @(Microsoft.PowerShell.PSResourceGet\Get-InstalledPSResource -Scope $oneScope -ErrorAction Stop)
        } catch {
            # A scope with no modules is reported as an error; it's just empty.
            if ($_.FullyQualifiedErrorId -like 'InstalledPackageNotFound*') { continue }
            Write-Warning "DotForge: couldn't read the $oneScope modules: $($_.Exception.Message)"
            continue
        }
        foreach ($module in $resources | Where-Object { [string]$_.Type -eq 'Module' }) {
            if (-not $module.Version) { Write-Warning "DotForge: couldn't read the version of $($module.Name) ($oneScope), so it isn't listed."; continue }
            [pscustomobject]@{
                Name       = $module.Name
                Scope      = $oneScope
                Version    = ConvertTo-DFModuleVersion -Version $module.Version -Prerelease $module.Prerelease
                Repository = $module.Repository
            }
        }
    }
}

function Find-DFModuleVersion {
    <#
    .SYNOPSIS
        Looks up the latest stable version of modules in a gallery. Tests replace this function.
    .DESCRIPTION
        A module the gallery doesn't list, or can't be asked about, has no
        result; -Verbose shows the reason. Previews are never returned.
    .PARAMETER Name
        Module names.
    .PARAMETER Repository
        The registered repository to ask. Always one: the newest version across several could be another module by the same name.
    .OUTPUTS
        PSCustomObject per module found: Name, Version (ConvertTo-DFModuleVersion's text).
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)][string[]]$Name, [Parameter(Mandatory)][string]$Repository)
    $found = [System.Collections.Generic.List[object]]::new()
    $problems = @()
    try {
        # SilentlyContinue: one name that fails must not stop the others. Added one by one, so
        # an error that does stop the lookup keeps what came before it.
        Microsoft.PowerShell.PSResourceGet\Find-PSResource -Name $Name -Repository $Repository -ErrorAction SilentlyContinue -ErrorVariable problems |
            Where-Object { $_.Version -and -not $_.Prerelease } |
            ForEach-Object { $found.Add([pscustomobject]@{ Name = $_.Name; Version = ConvertTo-DFModuleVersion -Version $_.Version }) }
    } catch {
        Write-Verbose "DotForge: gallery lookup stopped: $($_.Exception.Message)"
    }
    foreach ($problem in $problems) { Write-Verbose "DotForge: gallery lookup: $problem" }
    foreach ($group in $found | Group-Object Name) { Select-DFNewestModuleVersion -InputObject $group.Group }
}

# ---- Private/Get-DFInstallEnvironment.ps1
#Requires -Version 7.2

function Get-DFInstallEnvironment {
    <#
    .SYNOPSIS
        Returns the location variables a package-manager command should see: its tools', its manager's, and those of the tools the manager requires.
    .DESCRIPTION
        An installer that reads a tool's location variables (rustup reads
        RUSTUP_HOME and CARGO_HOME) writes to its default folder unless they
        are set while it runs. The variables come, in this order, from:
          - each -Tool's xdg.vars (the tools being installed, updated or removed);
          - the -Manager's xdg.vars;
          - the xdg.vars of every tool the manager requires, following the
            chain (cargo -> rustup). Only tool references are followed: a
            role: requirement orders, it never names one tool. A name with no
            record is skipped.
        Only tools DotForge points at the XDG folders count: those in -Setup,
        those whose choice the machine record holds, and those this session
        requested, Active or Missing (not yet installed). A tool
        in Conflict or skipped keeps its data where the user has it, and one
        nobody requested isn't relocated, so a cargo whose rustup lives in
        ~\.rustup isn't pointed at an empty folder. A variable set
        outside DotForge to another place is left as it is. Only records whose xdg.method is env count, as at registration
        (Set-DFToolXdgConfig), and only xdg.vars: the env map holds flags and
        themes, which an installer doesn't need. When two sources name the
        same variable with different values, the later one wins (the manager
        and its runtimes run the command), with a verbose message.
        Invoke-DFManagerCommand -Environment applies the result.
    .PARAMETER Tool
        The tool records the command acts on; empty for a feed command.
    .PARAMETER Manager
        The manager's tool record.
    .PARAMETER ToolDb
        Name -> tool record, for the manager's requires chain.
    .PARAMETER Setup
        The tools this run sets up: name -> an object whose Plan is a
        Get-DFToolSetupPlan result. Its links decide which variables stay unset.
    .OUTPUTS
        System.Collections.Specialized.OrderedDictionary: variable -> expanded value.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [AllowEmptyCollection()][pscustomobject[]]$Tool = @(),
        [Parameter(Mandatory)][pscustomobject]$Manager,
        [Parameter(Mandatory)][hashtable]$ToolDb,
        [hashtable]$Setup = @{}
    )
    $sources = [System.Collections.Generic.List[pscustomobject]]::new()
    foreach ($record in $Tool) { if ($record) { $sources.Add($record) } }
    $sources.Add($Manager)
    # The manager's requires chain, breadth first; the visited set ends a cycle.
    $visited = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $null = $visited.Add($Manager.name)
    $queue = [System.Collections.Generic.Queue[pscustomobject]]::new()
    $queue.Enqueue($Manager)
    while ($queue.Count) {
        foreach ($entry in @($queue.Dequeue().requires)) {
            $reference = ConvertFrom-DFToolReference -Reference $entry
            if (-not $reference -or $reference.Kind -ne 'Tool' -or -not $visited.Add($reference.Name)) { continue }
            $required = $ToolDb[$reference.Name]
            if (-not $required) { continue }
            $sources.Add($required)
            $queue.Enqueue($required)
        }
    }

    $environment = [ordered]@{}
    $from = @{}
    foreach ($source in $sources) {
        if ($source.xdg.method -ne 'env') { continue }
        $placement = Get-DFInstallPlacement -Name $source.name -Setup $Setup
        if (-not $placement.Relocated) { continue }
        foreach ($var in @($source.xdg.vars?.PSObject.Properties)) {
            if (-not $var -or $var.Name -in $placement.Linked) { continue }
            $value = Expand-DFXdgPath $var.Value
            if (Test-DFEnvSetOutside -Name $var.Name -Value $value) { continue }
            if ($environment.Contains($var.Name) -and $environment[$var.Name] -ne $value) {
                Write-Verbose "DotForge: $($var.Name) from $($source.name) ($value) replaces the one from $($from[$var.Name]) ($($environment[$var.Name])) for this command."
            }
            $environment[$var.Name] = $value
            $from[$var.Name] = $source.name
        }
    }
    $environment
}

function Get-DFInstallPlacement {
    <#
    .SYNOPSIS
        Whether DotForge points a tool at the XDG folders, and which of its variables stay unset because their location links to existing data.
    .PARAMETER Name
        The tool.
    .PARAMETER Setup
        Get-DFInstallEnvironment's Setup.
    .OUTPUTS
        pscustomobject: Relocated, Linked (variable names).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Name, [hashtable]$Setup = @{})
    $links = @()
    $relocated = $true
    $tools = (Get-DFMachineRecordState).Tools
    $entry = if ($tools -and $tools.ContainsKey($Name)) { $tools[$Name] }
    $owned = if ($entry) { Get-DFEntryOwnership -Entry $entry }
    if ($Setup.ContainsKey($Name)) { $links = @($Setup[$Name].Plan.Links) + @($Setup[$Name].Plan.InPlace) }
    elseif ($entry -and $entry['state'] -eq 'skipped') { $relocated = $false }
    elseif ($owned) { if ($owned.how -eq 'linked') { $links = @($owned.links) } }
    else {
        $status = $script:DFSessionStatus
        $relocated = [bool]($status -and $status.Contains($Name) -and $status[$Name].State -in 'Active', 'Missing')
    }
    # The session's own links too: one that couldn't be recorded still keeps its variable unset.
    $linked = @(@($links | ForEach-Object { $_.key }) + @(Get-DFToolLinkedVar -Name $Name) | Where-Object { $_ })
    [pscustomobject]@{ Relocated = $relocated; Linked = [string[]]$linked }
}

# ---- Private/Get-DFModuleManifest.ps1
#Requires -Version 7.2

function Get-DFModuleFolder {
    <#
    .SYNOPSIS
        The folders PowerShell looks for modules in: your own, the all-users one, then the rest of PSModulePath. Tests replace this function.
    .DESCRIPTION
        The first two are worked out the way PSResourceGet does for -Scope
        (Utils.cs, GetStandardPlatformPaths), so a module found there is the one
        that a removal with that scope would delete. Only builds paths; it reads nothing.
    .OUTPUTS
        PSCustomObject per folder: Scope (CurrentUser, AllUsers, or empty for the rest), Path.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param()
    if ([OperatingSystem]::IsWindows()) {
        $userRoot = [IO.Path]::Combine([Environment]::GetFolderPath('MyDocuments'), 'PowerShell')
        $sharedRoot = [IO.Path]::Combine([Environment]::GetFolderPath('ProgramFiles'), 'PowerShell')
    } else {
        $userRoot = [IO.Path]::Combine($HOME, '.local', 'share', 'powershell')
        $sharedRoot = '/usr/local/share/powershell'
    }
    # Newer PowerShell versions say where your own content is.
    $userContent = [string](Get-Variable -Name PSUserContentPath -ValueOnly -ErrorAction Ignore)
    if (-not [string]::IsNullOrWhiteSpace($userContent)) { $userRoot = $userContent }
    $scoped = [ordered]@{ CurrentUser = [IO.Path]::Combine($userRoot, 'Modules'); AllUsers = [IO.Path]::Combine($sharedRoot, 'Modules') }
    foreach ($scope in $scoped.Keys) { [pscustomobject]@{ Scope = $scope; Path = $scoped[$scope] } }
    foreach ($entry in "$Env:PSModulePath" -split [IO.Path]::PathSeparator) {
        if ($entry.Trim() -and $entry -cnotin $scoped.Values) { [pscustomobject]@{ Scope = ''; Path = $entry.Trim() } }
    }
}

function Get-DFLoadedModule {
    <#
    .SYNOPSIS
        Lists what this shell has loaded: modules, nested ones included, and assemblies. Tests replace this function.
    .DESCRIPTION
        Assemblies count because a removed module's stay in use until the shell
        closes, so Windows would delete the rest of its folder and keep them.
    .OUTPUTS
        PSCustomObject: Name and Version (empty for an assembly), Path (the module's folder or the assembly's file; may be empty).
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param()
    foreach ($module in Microsoft.PowerShell.Core\Get-Module -All) {
        [pscustomobject]@{ Name = $module.Name; Version = [string]$module.Version; Path = [string]$module.ModuleBase }
    }
    foreach ($assembly in [AppDomain]::CurrentDomain.GetAssemblies()) {
        if (-not $assembly.IsDynamic -and $assembly.Location) { [pscustomobject]@{ Name = ''; Version = ''; Path = $assembly.Location } }
    }
}

function Expand-DFManifestValue {
    <#
    .SYNOPSIS
        Reads one value of a module manifest without running it: its items, or an Unclear object for a part that has to be run.
    .DESCRIPTION
        A manifest may choose with if ($PSEdition ...); every branch is read.
    .PARAMETER Value
        The value's syntax tree.
    .OUTPUTS
        Strings and hashtables; for each unclear part a PSCustomObject: Unclear (its text), Built (it could contain names the text doesn't show).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][System.Management.Automation.Language.Ast]$Value)
    if ($Value -is [System.Management.Automation.Language.IfStatementAst]) {
        $branches = @(foreach ($clause in $Value.Clauses) { $clause.Item2 }) + @(if ($Value.ElseClause) { $Value.ElseClause })
        foreach ($branch in $branches) { foreach ($statement in $branch.Statements) { Expand-DFManifestValue -Value $statement } }
        return
    }
    try {
        foreach ($item in @($Value.SafeGetValue())) { if ($null -ne $item) { $item } }
    } catch {
        $comparisons = 'Ieq', 'Ine', 'Igt', 'Ige', 'Ilt', 'Ile', 'Ceq', 'Cne', 'And', 'Or'
        $known = 'PSScriptRoot', 'PSEdition', 'PSVersionTable', 'IsWindows', 'IsLinux', 'IsMacOS', 'true', 'false', 'null'
        $builder = $Value.Find({
            param($node)
            ($node -is [System.Management.Automation.Language.BinaryExpressionAst] -and "$($node.Operator)" -notin $comparisons) -or
            ($node -is [System.Management.Automation.Language.VariableExpressionAst] -and $node.VariablePath.UserPath -notin $known) -or
            $node -is [System.Management.Automation.Language.CommandAst] -or $node -is [System.Management.Automation.Language.InvokeMemberExpressionAst]
        }, $true)
        [pscustomobject]@{ Unclear = $Value.Extent.Text; Built = [bool]$builder }
    }
}

function ConvertTo-DFModuleNeed {
    <#
    .SYNOPSIS
        Turns one RequiredModules or NestedModules item into what it asks for, or nothing when any version will do.
    .PARAMETER Item
        A string, a hashtable, or Expand-DFManifestValue's Unclear object.
    .PARAMETER Folder
        The manifest's folder. A path to something inside it is the module's own file, not a need.
    .PARAMETER By
        Who asks, for messages: "Zeta 1.0.0".
    .OUTPUTS
        PSCustomObject: By, Name, Minimum, Maximum, Required, Guid (each empty when not asked for), Unclear (text that can't be
        interpreted: every version of a module named there may be needed), Any (nothing says which module it is).
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)]$Item, [Parameter(Mandatory)][string]$Folder, [Parameter(Mandatory)][string]$By)
    $need = [pscustomobject]@{ By = $By; Name = ''; Minimum = ''; Maximum = ''; Required = ''; Guid = ''; Unclear = ''; Any = $false }
    if ($Item.PSObject.Properties['Unclear']) {
        $need.Unclear = $Item.Unclear
        $need.Any = $Item.Built
        return $need
    }
    $isTable = $Item -is [System.Collections.IDictionary]
    $name = if ($isTable) { [string]$Item['ModuleName'] } elseif ($Item -is [string]) { $Item } else { '' }
    if ([string]::IsNullOrWhiteSpace($name)) { $need.Any = $true; return $need }
    if ($name -match '[\\/:@{}$*?]|\.(psd1|psm1|ps1|dll|cdxml|exe)$') {
        $own = [IO.Path]::GetFullPath($Folder) + [IO.Path]::DirectorySeparatorChar
        $target = [IO.Path]::GetFullPath(($name -replace '[\\/]', [IO.Path]::DirectorySeparatorChar), $own)
        if ($target.StartsWith($own, [StringComparison]::OrdinalIgnoreCase)) {
            foreach ($extension in '', '.psd1', '.psm1', '.dll') {
                if ([IO.File]::Exists("$target$extension") -or [IO.Directory]::Exists("$target$extension")) { return }
            }
        }
        $need.Unclear = $name
        return $need
    }
    if (-not $isTable) { return }

    $need.Name = $name
    foreach ($key in $Item.Keys) {
        $text = "$($Item[$key])".Trim()
        switch ($key) {
            'ModuleName' { }
            'ModuleVersion' { $need.Minimum = $text }
            'RequiredVersion' { $need.Required = $text }
            'MaximumVersion' {
                # 1.* means any 1.x: PowerShell fills in the largest numbers (ModuleCmdletBase.cs, GetMaximumVersion).
                if ($text -match '^(\d{1,9}\.){1,3}\*$') { $text = (@($text.Substring(0, $text.Length - 2) -split '\.') + @('999999999') * 3)[0..3] -join '.' }
                $need.Maximum = $text
            }
            'GUID' {
                $guid = [guid]::Empty
                if ([guid]::TryParse($text, [ref]$guid)) { $need.Guid = "$guid" } else { $need.Unclear = $name }
            }
            default { $need.Unclear = $name }
        }
    }
    foreach ($limit in $need.Minimum, $need.Maximum, $need.Required) { if ($limit -and -not (Test-DFVersionNumber $limit)) { $need.Unclear = $name } }
    if ($need.Required -and ($need.Minimum -or $need.Maximum)) { $need.Unclear = $name }
    if ($need.Unclear -or $need.Minimum -or $need.Maximum -or $need.Required -or $need.Guid) { $need }
}

function Test-DFVersionNumber {
    <#
    .SYNOPSIS
        Whether a text is two to four numbers with dots, which Compare-DFModuleVersion can compare.
    .PARAMETER Text
        The text.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Position = 0)][string]$Text)
    $Text -match '^[0-9]{1,9}(\.[0-9]{1,9}){1,3}$'
}

function Read-DFModuleManifest {
    <#
    .SYNOPSIS
        Reads one .psd1 file as a module manifest, without running it.
    .DESCRIPTION
        Neither Import-PowerShellDataFile nor Test-ModuleManifest fits: the first
        refuses a manifest with an if in it, and the second drops maximum versions.
    .PARAMETER Path
        The file. One not named after its folder counts only when it mentions required modules: most are translations.
    .OUTPUTS
        PSCustomObject: Path, Name, Folder, Version (as written), Guid, Needs (ConvertTo-DFModuleNeed), Problem (why it couldn't be
        read, or empty). Nothing for a file that isn't a manifest.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)][string]$Path)
    $folder = [IO.Path]::GetDirectoryName($Path)
    $name = [IO.Path]::GetFileNameWithoutExtension($Path)
    $parent = [IO.Path]::GetFileName($folder)
    if (Test-DFVersionNumber $parent) { $parent = [IO.Path]::GetFileName([IO.Path]::GetDirectoryName($folder)) }
    $isModule = $name -eq $parent
    $manifest = [pscustomobject]@{ Path = $Path; Name = $name; Folder = $folder; Version = ''; Guid = ''; Needs = @(); Problem = '' }
    try {
        $text = [IO.File]::ReadAllText($Path)
        if (-not $isModule -and $text -notmatch 'RequiredModules|NestedModules') { return }
        $tokens = $errors = $null
        $tree = [System.Management.Automation.Language.Parser]::ParseInput($text, $Path, [ref]$tokens, [ref]$errors)
        $statements = @(if ($tree.EndBlock) { $tree.EndBlock.Statements })
        $table = if ($statements.Count -eq 1 -and $statements[0] -is [System.Management.Automation.Language.PipelineAst]) { $statements[0].GetPureExpression() }
        if ($errors.Count -or $table -isnot [System.Management.Automation.Language.HashtableAst]) {
            # A file that isn't named like a module (a template, say) can only need what it mentions.
            if ($isModule) { $manifest.Problem = "$Path isn't a readable module manifest" }
            else { $manifest.Needs = @(ConvertTo-DFModuleNeed -Item ([pscustomobject]@{ Unclear = $text; Built = $false }) -Folder $folder -By $Path) }
            return $manifest
        }
        $values = @{}
        foreach ($pair in $table.KeyValuePairs) { $values[[string]$pair.Item1.SafeGetValue()] = $pair.Item2 }
        foreach ($field in @{ Key = 'ModuleVersion'; Property = 'Version' }, @{ Key = 'GUID'; Property = 'Guid' }) {
            $found = @(if ($values.ContainsKey($field.Key)) { Expand-DFManifestValue -Value $values[$field.Key] })
            if ($found.Count -eq 1 -and -not $found[0].PSObject.Properties['Unclear']) { $manifest.($field.Property) = "$($found[0])".Trim() }
        }
        $manifest.Needs = @(foreach ($key in 'RequiredModules', 'NestedModules') {
            if (-not $values.ContainsKey($key)) { continue }
            foreach ($item in Expand-DFManifestValue -Value $values[$key]) { ConvertTo-DFModuleNeed -Item $item -Folder $folder -By "$name $($manifest.Version)".Trim() }
        })
    } catch {
        $manifest.Problem = "$Path can't be read: $($_.Exception.Message)"
    }
    $manifest
}

function Get-DFModuleManifest {
    <#
    .SYNOPSIS
        Reads the manifest of every module PowerShell can find: where each version is, and which versions of other modules it needs.
    .DESCRIPTION
        Includes modules without a gallery record, such as ones another program
        installed, and modules inside other modules. Reads files only; nothing is imported.
    .OUTPUTS
        PSCustomObject: Copies (one per version in a scope's own folder: Name, Scope, Version as written, Guid, Folder, Obstacle, which is
        why PowerShell could remove something else with it, or empty), Needs (ConvertTo-DFModuleNeed), Problems (what couldn't be read).
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param()
    $copies = [System.Collections.Generic.List[object]]::new()
    $needs = [System.Collections.Generic.List[object]]::new()
    $problems = [System.Collections.Generic.List[string]]::new()
    $realFolders = @{}
    foreach ($place in Get-DFModuleFolder) {
        $content = Get-DFModuleFolderContent -Place $place
        if ($content.Problem) { $problems.Add($content.Problem) }
        if ($place.Scope) { $realFolders[$place.Scope] = $content.RealFolder }
        foreach ($file in $content.Files) {
            $manifest = Read-DFModuleManifest -Path $file
            if (-not $manifest) { continue }
            if ($manifest.Problem) { $problems.Add($manifest.Problem); continue }
            foreach ($need in $manifest.Needs) { $needs.Add($need) }
            # Only <module>\<version>\<module>.psd1 is a version PSResourceGet can remove.
            $parts = @([IO.Path]::GetRelativePath($content.Root, $file) -split '[\\/]')
            if (-not $place.Scope -or $parts.Count -ne 3 -or $parts[0] -ne $manifest.Name) { continue }
            $isLink = [IO.DirectoryInfo]::new($manifest.Folder).LinkTarget -or [IO.DirectoryInfo]::new([IO.Path]::Combine($content.Root, $parts[0])).LinkTarget
            $obstacle = if ($isLink) { 'its folder is a link to another place' }
            elseif ($manifest.Name -in $content.Scripts) { 'a script with the same name is installed, and PowerShell could remove that too' }
            else { '' }
            $copies.Add([pscustomobject]@{
                Name = $manifest.Name; Scope = $place.Scope; Version = $manifest.Version; Guid = $manifest.Guid; Folder = $manifest.Folder; Obstacle = $obstacle
            })
        }
    }
    if ($realFolders.Count -eq 2 -and $realFolders.CurrentUser -and $realFolders.CurrentUser -eq $realFolders.AllUsers) {
        $problems.Add('your modules and the all-users modules are in the same folder')
    }
    [pscustomobject]@{ Copies = $copies.ToArray(); Needs = $needs.ToArray(); Problems = $problems.ToArray() }
}

function Get-DFModuleFolderContent {
    <#
    .SYNOPSIS
        Lists the .psd1 files under one module folder, and the scripts installed beside it.
    .PARAMETER Place
        One of Get-DFModuleFolder's results.
    .OUTPUTS
        PSCustomObject: Root, RealFolder (for a scope's folder: Root with links followed), Files, Scripts (names), Problem (why it couldn't be read, or
        empty). A folder that isn't there has no files and no problem.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)][pscustomobject]$Place)
    $content = [pscustomobject]@{ Root = $Place.Path; RealFolder = ''; Files = @(); Scripts = @(); Problem = '' }
    $options = [IO.EnumerationOptions]@{ RecurseSubdirectories = $true; MaxRecursionDepth = 30; IgnoreInaccessible = $false; AttributesToSkip = 0; MatchCasing = 'CaseInsensitive' }
    try {
        $isFull = $Place.Path -match '^~([\\/]|$)' -or [IO.Path]::IsPathFullyQualified($Place.Path)
        if (-not $isFull) { $content.Problem = "the module folder '$($Place.Path)' isn't a full path"; return $content }
        $root = $content.Root = ConvertTo-DFPath $Place.Path
        if (-not [IO.Directory]::Exists($root)) {
            # Not there means empty; a drive that isn't there, or a folder that can't be opened, means unknown.
            if (-not [IO.Directory]::Exists([IO.Path]::GetPathRoot($root))) { $content.Problem = "the module folder '$root' can't be reached"; return $content }
            try { $null = [IO.File]::GetAttributes($root) } catch [IO.FileNotFoundException], [IO.DirectoryNotFoundException] { return $content }
        }
        if ($Place.Scope) { $content.RealFolder = Resolve-DFFolderLink -Path $root }
        $content.Files = [IO.Directory]::GetFiles($root, '*.psd1', $options)
        $scriptFolder = [IO.Path]::Combine([string][IO.Path]::GetDirectoryName($root), 'Scripts')
        if ($Place.Scope -and [IO.Directory]::Exists($scriptFolder)) {
            $content.Scripts = @(foreach ($file in [IO.Directory]::GetFiles($scriptFolder)) { [IO.Path]::GetFileNameWithoutExtension($file) })
        }
    } catch {
        $content.Problem = "the module folder '$($Place.Path)' can't be read: $($_.Exception.Message)"
    }
    $content
}

function Resolve-DFFolderLink {
    <#
    .SYNOPSIS
        A folder's real path, with links followed in it and in the folders above it.
    .PARAMETER Path
        An absolute path to a folder that exists.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Path)
    # A drive's root has no parent, and can't be asked for a link target.
    $parent = [IO.Path]::GetDirectoryName($Path)
    if (-not $parent) { return $Path }
    $target = [IO.Directory]::ResolveLinkTarget($Path, $true)
    if ($target) { return ConvertTo-DFPath $target.FullName }
    [IO.Path]::Combine((Resolve-DFFolderLink -Path $parent), [IO.Path]::GetFileName($Path))
}

# ---- Private/Get-DFModuleUpdate.ps1
#Requires -Version 7.2

function New-DFModuleUpdate {
    <#
    .SYNOPSIS
        Creates one DotForge.ModuleUpdate row, shown as Module, Scope, Installed, Update.
    .PARAMETER Installed
        The module's newest installed version in one scope (from Get-DFInstalledModule).
    .PARAMETER State
        Outdated, UpToDate, Unknown or Managed.
    .PARAMETER Available
        The newer version, for Outdated.
    .PARAMETER Update
        What the Update column says.
    .OUTPUTS
        DotForge.ModuleUpdate.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Only builds an object.')]
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][pscustomobject]$Installed,
        [Parameter(Mandatory)][ValidateSet('Outdated', 'UpToDate', 'Unknown', 'Managed')][string]$State,
        [string]$Available,
        [Parameter(Mandatory)][string]$Update
    )
    $row = [pscustomobject]@{
        PSTypeName = 'DotForge.ModuleUpdate'
        Module     = $Installed.Name
        Scope      = $Installed.Scope
        Installed  = $Installed.Version
        Available  = $Available
        State      = $State
        Update     = $Update
        Repository = $Installed.Repository
    }
    # Four default columns, so it shows as a table.
    $display = [System.Management.Automation.PSPropertySet]::new('DefaultDisplayPropertySet', [string[]]@('Module', 'Scope', 'Installed', 'Update'))
    $row.PSObject.Members.Add([System.Management.Automation.PSMemberSet]::new('PSStandardMembers', [System.Management.Automation.PSMemberInfo[]]@($display)))
    $row
}

function Get-DFManagedModule {
    <#
    .SYNOPSIS
        Lists the DotForge-managed modules: those a tool record installs from the PowerShell Gallery.
    .PARAMETER ToolDb
        Name -> tool record (Import-DFToolDb).
    .OUTPUTS
        System.Collections.Hashtable. Module name (any letter case) -> tool name.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param([Parameter(Mandatory)][hashtable]$ToolDb)
    $managed = @{}
    foreach ($tool in $ToolDb.Values | Where-Object packages) {
        $package = Get-DFPackageRef (Get-DFToolRecordProperty $tool.packages 'psgallery' $null)
        if ($package -and $package.Id) { $managed[$package.Id] = $tool.name }
    }
    $managed
}

function Get-DFModuleUpdate {
    <#
    .SYNOPSIS
        For each module and scope: the newest installed version, and whether an update is available.
    .DESCRIPTION
        One row per module and scope. State is Outdated (with Available),
        UpToDate, Unknown (the gallery couldn't be reached or doesn't list
        it) or Managed (a tool record installs it; it isn't looked up). Each
        module is looked up in the repository it was installed from, with one
        lookup per repository. If that isn't recorded, the module is Unknown:
        another repository could offer a different module by the same name. An installed preview newer than the latest
        stable release is UpToDate.
    .PARAMETER Installed
        Every installed version of the modules to check (Get-DFInstalledModule).
    .PARAMETER Managed
        The DotForge-managed modules (Get-DFManagedModule).
    .OUTPUTS
        DotForge.ModuleUpdate, sorted by module, then scope.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Installed, [Parameter(Mandatory)][hashtable]$Managed)
    $newest = @($Installed | Group-Object Name, Scope | ForEach-Object { Select-DFNewestModuleVersion -InputObject $_.Group } | Sort-Object Name, Scope)

    $latest = @{}
    foreach ($group in $newest | Where-Object { $_.Repository -and -not $Managed.ContainsKey($_.Name) } | Group-Object Repository) {
        $repository = [string]$group.Group[0].Repository
        foreach ($found in Find-DFModuleVersion -Name @($group.Group.Name | Sort-Object -Unique) -Repository $repository) {
            $latest["$repository|$($found.Name)"] = $found
        }
    }

    foreach ($module in $newest) {
        if ($Managed.ContainsKey($module.Name)) {
            New-DFModuleUpdate -Installed $module -State Managed -Update "managed by DotForge: use Update-DFTool $($Managed[$module.Name])"
            continue
        }
        $available = $latest["$($module.Repository)|$($module.Name)"]
        if (-not $available) { New-DFModuleUpdate -Installed $module -State Unknown -Update 'unknown' }
        elseif ((Compare-DFModuleVersion -Left $available.Version -Right $module.Version) -gt 0) {
            New-DFModuleUpdate -Installed $module -State Outdated -Available $available.Version -Update $available.Version
        }
        else { New-DFModuleUpdate -Installed $module -State UpToDate -Update 'up to date' }
    }
}

# ---- Private/Get-DFRoleBehavior.ps1
#Requires -Version 7.2

function Resolve-DFRoleWords {
    <#
    .SYNOPSIS
        A won role's words as the winner's arguments; missing words are returned, not thrown.
    .PARAMETER Words
        The words, in the order their flags go.
    .PARAMETER Flags
        The winner's role block flags (word -> arguments, each a string or a
        { ifFile, unlessFile, args } group).
    .PARAMETER Tool
        The winner's tool record, for a group's {settings.<name>} and {theme}.
    .OUTPUTS
        pscustomobject { Args = [string[]]; Missing = [string[]] }.
    #>
    [CmdletBinding()]
    param([AllowEmptyCollection()][string[]]$Words, [AllowNull()][object]$Flags, [PSCustomObject]$Tool)
    $argList = [System.Collections.Generic.List[string]]::new()
    $missing = [System.Collections.Generic.List[string]]::new()
    foreach ($word in $Words) {
        $mapped = if ($Flags) { $Flags.PSObject.Properties[$word] }
        if (-not $mapped) { $missing.Add($word); continue }
        foreach ($item in @($mapped.Value)) {
            # A string first: -is [pscustomobject] is also true of a PSObject-wrapped string.
            if ($item -is [string]) { if ($item) { $argList.Add($item) } }
            elseif ($item -is [pscustomobject]) { foreach ($a in Resolve-DFRoleFlagGroup -Group $item -Tool $Tool) { $argList.Add($a) } }
        }
    }
    [pscustomobject]@{ Args = [string[]]$argList.ToArray(); Missing = [string[]]$missing.ToArray() }
}

function Select-DFRoleWord {
    <#
    .SYNOPSIS
        A role's words, without the ones that draw Nerd Font icons while icons are off.
    .DESCRIPTION
        The one place icon words are dropped (behaviors.nerdFontWords, Test-DFIconsOn).
        A dropped word is not a missing flag; the winner's status says icons are off.
    .PARAMETER Words
        The words of one alias, picker list or variable.
    .PARAMETER RoleDefinition
        The role record, with behaviors.
    .PARAMETER Tool
        The winner's tool record, for its status note.
    .OUTPUTS
        System.String[].
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param(
        [AllowEmptyCollection()][string[]]$Words,
        [Parameter(Mandatory)][PSCustomObject]$RoleDefinition,
        [Parameter(Mandatory)][PSCustomObject]$Tool
    )
    $iconWords = @($RoleDefinition.behaviors.nerdFontWords)
    if (-not $iconWords.Count -or -not @($Words | Where-Object { $_ -in $iconWords }).Count -or (Test-DFIconsOn)) { return [string[]]@($Words) }
    Add-DFToolNote -Tool $Tool.name -Note 'icons off: no Nerd Font (see NerdFont)'
    [string[]]@($Words | Where-Object { $_ -notin $iconWords })
}

function Add-DFRoleMissingWordNote {
    <#
    .SYNOPSIS
        Notes, once per word, the role words a tool has no flag for, naming the aliases and pickers that use them.
    .PARAMETER Tool
        The tool record.
    .PARAMETER Role
        The role name.
    .PARAMETER Missing
        Word -> names of the aliases or pickers that use it.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][PSCustomObject]$Tool,
        [Parameter(Mandatory)][string]$Role,
        [Parameter(Mandatory)][System.Collections.Specialized.OrderedDictionary]$Missing
    )
    foreach ($word in $Missing.Keys) {
        Add-DFToolNote -Tool $Tool.name -Note "$Role`: no flag for '$word' ($(@($Missing[$word]) -join ', '))"
    }
}

function Get-DFRoleBehaviorAlias {
    <#
    .SYNOPSIS
        Builds a won role's aliases from the winner's flags.
    .DESCRIPTION
        Each alias the role's behaviors define runs the winner's executable (its file
        name without extension) with each word's flags, in the role's order. A word the
        winner doesn't map is left out and noted in the tool's status.
    .PARAMETER RoleDefinition
        The role record (Get-DFRoleDb), with behaviors.
    .PARAMETER Block
        The winner's normalized block for the role (flags).
    .PARAMETER Tool
        The winner's tool record.
    .OUTPUTS
        PSCustomObject: alias name -> { command; args }.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][PSCustomObject]$RoleDefinition,
        [Parameter(Mandatory)][PSCustomObject]$Block,
        [Parameter(Mandatory)][PSCustomObject]$Tool
    )
    $command = [IO.Path]::GetFileNameWithoutExtension([string]$Tool.executable)
    $aliases = [ordered]@{}
    $missing = [ordered]@{}
    foreach ($name in $RoleDefinition.behaviors.aliases.Keys) {
        $resolved = Resolve-DFRoleWords -Words (Select-DFRoleWord -Words $RoleDefinition.behaviors.aliases[$name] -RoleDefinition $RoleDefinition -Tool $Tool) -Flags $Block.flags -Tool $Tool
        $aliases[$name] = [pscustomobject]@{ command = $command; args = $resolved.Args }
        foreach ($word in $resolved.Missing) { $missing[$word] = @(@($missing[$word]) + $name | Where-Object { $_ }) }
    }
    if ($missing.Count) { Add-DFRoleMissingWordNote -Tool $Tool -Role $RoleDefinition.name -Missing $missing }
    [pscustomobject]$aliases
}

function Get-DFRolePicker {
    <#
    .SYNOPSIS
        Builds a won role's pickers, with each list command made from the winner's flags.
    .DESCRIPTION
        Returns copies of the role's pickers whose list is "<executable> <flags>"; every
        other field (alias, function, preview, ...) is kept. A missing word is noted as for aliases.
    .PARAMETER RoleDefinition
        The role record, with behaviors.
    .PARAMETER Block
        The winner's normalized block for the role.
    .PARAMETER Tool
        The winner's tool record.
    .OUTPUTS
        PSCustomObject[]: declarative pickers for Set-DFPickerFunction.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][PSCustomObject]$RoleDefinition,
        [Parameter(Mandatory)][PSCustomObject]$Block,
        [Parameter(Mandatory)][PSCustomObject]$Tool
    )
    $command = [IO.Path]::GetFileNameWithoutExtension([string]$Tool.executable)
    $missing = [ordered]@{}
    $pickers = foreach ($picker in @($RoleDefinition.behaviors.pickers)) {
        $resolved = Resolve-DFRoleWords -Words (Select-DFRoleWord -Words @($picker.list) -RoleDefinition $RoleDefinition -Tool $Tool) -Flags $Block.flags -Tool $Tool
        foreach ($word in $resolved.Missing) { $missing[$word] = @(@($missing[$word]) + $picker.alias | Where-Object { $_ }) }
        $copy = [ordered]@{}
        foreach ($p in $picker.PSObject.Properties) { $copy[$p.Name] = $p.Value }
        # The list becomes PowerShell code (Set-DFPickerFunction), so each argument is a literal.
        $copy['list'] = (@($command) + @($resolved.Args | ForEach-Object { ConvertTo-DFPowerShellLiteral $_ })) -join ' '
        [pscustomobject]$copy
    }
    if ($missing.Count) { Add-DFRoleMissingWordNote -Tool $Tool -Role $RoleDefinition.name -Missing $missing }
    @($pickers)
}

function Resolve-DFRoleFlagGroup {
    <#
    .SYNOPSIS
        A conditional flag group's arguments: passed only while ifFile exists and unlessFile doesn't.
    .DESCRIPTION
        Paths expand {theme} (the tool's resolved theme value; none means the file is
        missing), then {settings.<name>} and ${XDG_*} (Expand-DFToolToken), and are
        canonical. {file} in args is the ifFile path.
    .PARAMETER Group
        { ifFile?, unlessFile?, args }.
    .PARAMETER Tool
        The tool record.
    .OUTPUTS
        System.String[].
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param([Parameter(Mandatory)][PSCustomObject]$Group, [PSCustomObject]$Tool)
    $expand = {
        param([string]$Template)
        if (-not $Template) { return }
        if ($Template.Contains('{theme}')) {
            $theme = if ($Tool -and $Tool.theme) { (Get-DFToolTheme -Tool $Tool).Value }
            if (-not $theme) { return }
            $Template = $Template.Replace('{theme}', [string]$theme)
        }
        Expand-DFToolToken -Tool $Tool -Text $Template
    }
    $ifFile = $Group.PSObject.Properties['ifFile']?.Value
    $unlessFile = $Group.PSObject.Properties['unlessFile']?.Value
    $file = if ($ifFile) { & $expand $ifFile }
    if ($ifFile -and -not ($file -and (Test-Path -LiteralPath $file -PathType Leaf))) { return }
    if ($unlessFile) {
        # Fail closed: a guard path that can't be named can't be shown absent.
        $other = & $expand $unlessFile
        if (-not $other -or (Test-Path -LiteralPath $other -PathType Leaf)) { return }
    }
    # A path ends up inside a command line (PAGER, a picker's list): never let it carry shell syntax.
    if ($file -and $file -match '[`"$%\r\n]') {
        if ($Tool) { Add-DFToolNote -Tool $Tool.name -Note "skipped a flag group: unsafe characters in path '$file'" }
        return
    }
    [string[]]@(foreach ($arg in @($Group.args)) { if ($file) { ([string]$arg).Replace('{file}', $file) } else { [string]$arg } })
}

function Get-DFRoleBehaviorEnv {
    <#
    .SYNOPSIS
        Builds a won role's behavior variables: the winner's executable and each word's flags.
    .DESCRIPTION
        The executable is the ${DF_TOOL_EXE} token (ConvertTo-DFToolExePathToken: the
        winner's own build, quoted when it has a space). An argument holding a space is
        quoted, so a program that splits the variable keeps it whole. A missing word is
        noted as for aliases.
    .PARAMETER RoleDefinition
        The role record, with behaviors.env.
    .PARAMETER Block
        The winner's normalized block for the role.
    .PARAMETER Tool
        The winner's tool record.
    .OUTPUTS
        System.Collections.Specialized.OrderedDictionary: variable -> command line.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][PSCustomObject]$RoleDefinition,
        [Parameter(Mandatory)][PSCustomObject]$Block,
        [Parameter(Mandatory)][PSCustomObject]$Tool
    )
    $command = ConvertTo-DFToolExePathToken -Tool $Tool
    $values = [ordered]@{}
    $missing = [ordered]@{}
    foreach ($name in $RoleDefinition.behaviors.env.Keys) {
        $resolved = Resolve-DFRoleWords -Words (Select-DFRoleWord -Words $RoleDefinition.behaviors.env[$name] -RoleDefinition $RoleDefinition -Tool $Tool) -Flags $Block.flags -Tool $Tool
        # git runs PAGER through sh, and bat/delta split it shell-style: a backslash is an escape
        # there, so paths use forward slashes (as ${DF_TOOL_EXE} does), and an argument with a
        # space or shell punctuation is double-quoted.
        $quoted = foreach ($a in $resolved.Args) {
            $a = $a.Replace('\', '/')
            if ($a -match '[\s;&|<>()''^*?\[#~]') { "`"$a`"" } else { $a }
        }
        $values[$name] = (@($command) + @($quoted)) -join ' '
        foreach ($word in $resolved.Missing) { $missing[$word] = @(@($missing[$word]) + $name | Where-Object { $_ }) }
    }
    if ($missing.Count) { Add-DFRoleMissingWordNote -Tool $Tool -Role $RoleDefinition.name -Missing $missing }
    $values
}
function ConvertTo-DFPowerShellLiteral {
    <#
    .SYNOPSIS
        An argument as PowerShell source: bare when plainly safe, else a single-quoted literal.
    .PARAMETER Value
        The argument.
    .PARAMETER Quoted
        Always a literal: for an argument of a method, where bare text is a mistake.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([AllowEmptyString()][string]$Value, [switch]$Quoted)
    if (-not $Quoted -and $Value -match '^[A-Za-z0-9_./:=+,@-]+$') { return $Value }
    # PowerShell takes a typographic apostrophe for a quote as well.
    "'" + [System.Management.Automation.Language.CodeGeneration]::EscapeSingleQuotedStringContent($Value) + "'"
}

# ---- Private/Get-DFRoleDb.ps1
#Requires -Version 7.2

$script:DFRoleDb = $null

function Get-DFRoleDb {
    <#
    .SYNOPSIS
        Loads the role definitions (data/roles.json) into a cached hashtable keyed by role name.
    .DESCRIPTION
        Each entry is normalized by ConvertTo-DFRoleRecord; invalid entries warn and
        are skipped. A missing or unreadable file warns once and yields an empty
        table, so every role feature degrades to a no-op.
    .PARAMETER Path
        Read this file instead of the shipped data/roles.json. Always uncached and
        never populates the cache.
    .PARAMETER Force
        Reload the shipped file, replacing the cache.
    .OUTPUTS
        System.Collections.Hashtable.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [string]$Path,
        [switch]$Force
    )

    if (-not $Path -and -not $Force -and $null -ne $script:DFRoleDb) { return $script:DFRoleDb }

    $file = if ($Path) { $Path } else { Join-Path $PSScriptRoot '../data/roles.json' }
    $db = @{}
    try {
        $raw = Get-Content -LiteralPath $file -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
        foreach ($p in $raw.PSObject.Properties) {
            $record = ConvertTo-DFRoleRecord -Name $p.Name -Role $p.Value
            if ($record) { $db[$p.Name] = $record }
        }
    } catch {
        Write-Warning "DotForge: role definitions unavailable ($($_.Exception.Message)); roles are ignored."
    }

    if (-not $Path) { $script:DFRoleDb = $db }
    $db
}

function ConvertTo-DFRoleRecord {
    <#
    .SYNOPSIS
        Validates one role definition and returns it with every field present.
    .DESCRIPTION
        kind must be 'single' or 'category'. A single role needs a hook named
        Initialize-DFRole plus its name in PascalCase (project-env ->
        Initialize-DFRoleProjectEnv). A category role may not declare a hook, exclusive,
        reserved names, emptyMembership or behaviors. A single role's behaviors
        (words, aliases, pickers) may use only words it defines, and replace its
        reserved aliases with the behaviors' alias and picker names. Invalid entries
        warn and return nothing.
    .PARAMETER Name
        The role name (the key in roles.json).
    .PARAMETER Role
        The parsed definition.
    .OUTPUTS
        PSCustomObject, or nothing when invalid.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][pscustomobject]$Role
    )

    # Direct property reads (no helper scriptblock): this runs at every startup.
    $props = $Role.PSObject.Properties
    $reserved = $props['reserved']?.Value
    # Index the collection itself: assigning it from an if-expression would
    # enumerate it into a plain array, and string indexing would then find nothing.
    $resProps = ${reserved}?.PSObject.Properties
    # A role with behaviors derives its reserved aliases from them (its aliases and pickers).
    $behaviors = ConvertTo-DFRoleBehaviors -Behaviors $props['behaviors']?.Value
    $reservedAliases = [string[]]@(if ($null -ne $resProps) { $resProps['aliases']?.Value })
    if ($behaviors.Value) {
        $reservedAliases = [string[]]@(@($behaviors.Value.aliases.Keys) + @($behaviors.Value.pickers | ForEach-Object { $_.alias } | Where-Object { $_ }))
    }
    # behaviors.env variables are the role's too.
    $reservedEnv = [string[]]@(if ($null -ne $resProps) { $resProps['env']?.Value })
    if ($behaviors.Value -and $behaviors.Value.env.Count) {
        $reservedEnv = [string[]]@(@($reservedEnv) + @($behaviors.Value.env.Keys) | Select-Object -Unique)
    }
    $fallback = $props['fallback']?.Value
    $record = [pscustomobject]@{
        name            = $Name
        kind            = $props['kind']?.Value
        exclusive       = [bool]$props['exclusive']?.Value
        hook            = $props['hook']?.Value
        emptyMembership = [bool]$props['emptyMembership']?.Value
        onlyNamed       = [bool]$props['onlyNamed']?.Value
        reserved        = [pscustomobject]@{
            env     = $reservedEnv
            aliases = $reservedAliases
            code    = [string[]]@(if ($null -ne $resProps) { $resProps['code']?.Value })
        }
        requires        = [string]$props['requires']?.Value
        description     = [string]$props['description']?.Value
        behaviors       = $behaviors.Value
        fallback        = $fallback
    }

    $problem = switch ($record.kind) {
        'single' {
            # The hook name is derived from the role name (project-env -> ProjectEnv),
            # so no two roles can share one and a sidecar's function serves one role.
            $pascal = -join ($Name -split '-' | Where-Object { $_ } | ForEach-Object { $_.Substring(0, 1).ToUpperInvariant() + $_.Substring(1) })
            $expected = "Initialize-DFRole$pascal"
            if ($record.hook -cne $expected) { "hook '$($record.hook)' must be $expected" }
            elseif ($behaviors.Problem) { $behaviors.Problem }
            elseif ($fallback) {
                $bad = @($fallback.PSObject.Properties['env']?.Value.PSObject.Properties | ForEach-Object { $_.Name } | Where-Object { $_ -notin $reservedEnv })
                if ($bad) { "fallback sets $($bad -join ', '), which the role does not reserve" }
            }
        }
        'category' {
            if ($record.hook -or $record.emptyMembership -or $record.exclusive -or $record.behaviors -or $record.fallback -or
                $record.reserved.env.Count -or $record.reserved.aliases.Count -or $record.reserved.code.Count) {
                'a category role cannot declare a hook, exclusive, emptyMembership, behaviors, fallback or reserved names'
            }
        }
        default { "unknown kind '$($record.kind)' (expected single or category)" }
    }
    if ($problem) {
        Write-Warning "DotForge: role '$Name' is invalid and ignored: $problem."
        return
    }
    $record
}

function ConvertTo-DFRoleBehaviors {
    <#
    .SYNOPSIS
        Normalizes a role's behaviors block: words, aliases (name -> words), pickers (list as words), env and nerdFontWords.
    .DESCRIPTION
        Returns a Value of $null when the role has none. A problem (a word used but
        not defined) is returned as a string for ConvertTo-DFRoleRecord to report.
    .PARAMETER Behaviors
        The parsed behaviors object.
    .OUTPUTS
        pscustomobject { Value; Problem }.
    #>
    [CmdletBinding()]
    param([AllowNull()][object]$Behaviors)
    if ($null -eq $Behaviors) { return [pscustomobject]@{ Value = $null; Problem = $null } }
    $words = [string[]]@($Behaviors.PSObject.Properties['words']?.Value.PSObject.Properties | ForEach-Object { $_.Name })
    $aliases = [ordered]@{}
    foreach ($alias in @($Behaviors.PSObject.Properties['aliases']?.Value.PSObject.Properties)) {
        if ($alias) { $aliases[$alias.Name] = [string[]]@($alias.Value) }
    }
    $pickers = @($Behaviors.PSObject.Properties['pickers']?.Value | Where-Object { $_ })
    $env = [ordered]@{}
    foreach ($var in @($Behaviors.PSObject.Properties['env']?.Value.PSObject.Properties)) {
        if ($var) { $env[$var.Name] = [string[]]@($var.Value) }
    }
    # Words that draw Nerd Font icons: left out while icons are off (Select-DFRoleWord).
    $nerdFontWords = [string[]]@($Behaviors.PSObject.Properties['nerdFontWords']?.Value | Where-Object { $_ })
    $used = @($aliases.Values | ForEach-Object { $_ }) + @($pickers | ForEach-Object { @($_.list) }) + @($env.Values | ForEach-Object { $_ }) + @($nerdFontWords)
    $undefined = @($used | Where-Object { $_ -notin $words } | Select-Object -Unique)
    $problem = if ($undefined) { "behaviors use undefined word(s): $($undefined -join ', ')" }
    [pscustomobject]@{
        Value   = [pscustomobject]@{ words = $words; aliases = $aliases; pickers = $pickers; env = $env; nerdFontWords = $nerdFontWords }
        Problem = $problem
    }
}

# ---- Private/Get-DFRoleDeclaration.ps1
#Requires -Version 7.2

function Get-DFRoleDeclaration {
    <#
    .SYNOPSIS
        Reads one field of a role block from the tool that fills the role this session.
    .DESCRIPTION
        For a single role, the session winner's roles.<Role>.<Field>. For a
        category role, the first active member (by name) that declares the
        field. So a tool says what it offers in its own record (zoxide's
        ranked folders, fd's folder scan), and core reads it without naming
        the tool. Returns nothing when no tool in the session declares it.
        Never throws.
    .PARAMETER Role
        The role name, e.g. 'navigation'.
    .PARAMETER Field
        The role-block field, e.g. 'directories'.
    .OUTPUTS
        The field's value, or nothing.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Role, [Parameter(Mandatory)][string]$Field)
    $definition = (Get-DFRoleDb)[$Role]
    if (-not $definition) { return }
    $records = if ($definition.kind -eq 'single') {
        $winner = if ($script:DFSessionRoleWinners) { $script:DFSessionRoleWinners[$Role] }
        if ($winner -and $winner.Winner) { $script:DFSessionToolDb[[string]$winner.Winner] }
    } else {
        $active = @(foreach ($name in @($script:DFSessionToolDb.Keys)) { if (Test-DFToolActive -Name $name) { $script:DFSessionToolDb[$name] } })
        Get-DFRoleMember -Role $Role -Tools $active
    }
    foreach ($record in @($records)) {
        $block = $record.roles.PSObject.Properties[$Role]?.Value
        $value = if ($block) { $block.PSObject.Properties[$Field]?.Value }
        if ($null -ne $value) { return $value }
    }
}

# ---- Private/Get-DFToolDependent.ps1
#Requires -Version 7.2

function Get-DFToolOnPC {
    <#
    .SYNOPSIS
        The recorded tools that are on this PC, whether or not this shell loaded them.
    .DESCRIPTION
        One that is only found with another tool can't be looked up from a
        shell that didn't load that one. It counts as here, so that nothing it
        needs is removed.
    .PARAMETER ToolDb
        Every tool record.
    .PARAMETER Without
        Tools to leave out.
    .OUTPUTS
        System.String[].
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param([Parameter(Mandatory)][hashtable]$ToolDb, [AllowEmptyCollection()][string[]]$Without = @())
    $entries = (Get-DFMachineRecordState).Tools
    if (-not $entries) { return }
    foreach ($name in $entries.Keys) {
        $tool = $ToolDb[$name]
        if (-not $tool -or $name -in $Without -or -not $entries[$name]['requestedBy']) { continue }
        $hidden = $entries[$name]['needs'] -or -not $tool.packages -or -not @($tool.packages.PSObject.Properties).Count
        if ($hidden -or (Test-DFToolFound -Tool $tool)) { $name }
    }
}

function Get-DFToolWithNeed {
    <#
    .SYNOPSIS
        Tools, and every tool those can't work without or be found without: what they require and need, all the way down.
    .PARAMETER Name
        The tools.
    .PARAMETER ToolDb
        Every tool record.
    .OUTPUTS
        System.String[].
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param([AllowEmptyCollection()][string[]]$Name = @(), [Parameter(Mandatory)][hashtable]$ToolDb)
    $all = [System.Collections.Generic.List[string]]::new([string[]]@($Name | Where-Object { $_ } | Select-Object -Unique))
    for ($i = 0; $i -lt $all.Count; $i++) {
        $required = @(Get-DFRequiredTool -Tool $ToolDb[$all[$i]])
        foreach ($other in $required + @(Get-DFToolNeed -Name $all[$i])) { if ($other -and $other -notin $all -and $ToolDb.ContainsKey($other)) { $all.Add($other) } }
    }
    $all.ToArray()
}

function Get-DFToolDependent {
    <#
    .SYNOPSIS
        The active tools that can't work without a tool: they require it, or require a role it is the only active member of.
    .DESCRIPTION
        Only active tools count, or the ones a caller passes as such. A tool requiring "role:<r>" depends on the
        tool when the tool is the only active member of <r>; with another
        active member, the role stays filled. One that is only found with the
        tool (Get-DFToolNeed) depends on it too. With -Transitive, follows the
        requires chains and returns every dependent, deepest first, so
        removing them in that order never leaves a tool without what it needs.
    .PARAMETER Name
        The tool.
    .PARAMETER ToolDb
        Name -> tool record.
    .PARAMETER Active
        Names of the session's active tools.
    .PARAMETER Transitive
        Follow requires chains.
    .OUTPUTS
        System.String[]. Tool names.
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param(
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][hashtable]$ToolDb,
        [string[]]$Active = @(),
        [switch]$Transitive
    )
    $direct = {
        param($target)
        $record = $ToolDb[$target]
        $activeRecords = @($Active | ForEach-Object { $ToolDb[$_] })
        $soleRoles = @(if ($record) {
            foreach ($role in $record.roles.PSObject.Properties.Name) {
                $members = @(Get-DFRoleMember -Role $role -Tools $activeRecords)
                if ($members.Count -eq 1 -and $members[0].name -eq $target) { $role }
            }
        })
        foreach ($other in $Active) {
            if ($other -eq $target -or -not $ToolDb[$other]) { continue }
            $needs = @($ToolDb[$other].requires | ForEach-Object { ConvertFrom-DFToolReference -Reference $_ })
            $needsTarget = @($needs | Where-Object { $_.Kind -eq 'Tool' -and $_.Name -eq $target }).Count
            $needsSoleRole = @($needs | Where-Object { $_.Kind -eq 'Role' -and $_.Name -in $soleRoles }).Count
            if ($needsTarget -or $needsSoleRole -or $target -in @(Get-DFToolNeed -Name $other)) { $other }
        }
    }
    if (-not $Transitive) { return [string[]]@(& $direct $Name) }

    # Post-order walk: a dependent's own dependents come before it.
    $ordered = [System.Collections.Generic.List[string]]::new()
    $visit = $null
    $visit = {
        param($target, $path)
        foreach ($dependent in & $direct $target) {
            if ($dependent -in $path -or $ordered.Contains($dependent)) { continue }
            & $visit $dependent (@($path) + $dependent)
            $ordered.Add($dependent)
        }
    }
    & $visit $Name @($Name)
    [string[]]$ordered.ToArray()
}

# ---- Private/Get-DFToolLocation.ps1
#Requires -Version 7.2

function Get-DFToolLocation {
    <#
    .SYNOPSIS
        Where a tool keeps something, by the variable that names it (CARGO_HOME): the one way a companion or setup script finds it.
    .DESCRIPTION
        The variable, when it's set (by you or by DotForge); else the folder
        the machine record says the tool was set up with; else the XDG default
        in the tool's record. A ready tool can lack its variable: when DotForge
        links to your existing data, it leaves the variable unset.
    .PARAMETER Name
        The tool.
    .PARAMETER Key
        One of its xdg.vars.
    .OUTPUTS
        System.String; nothing when the tool has no such variable.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Name, [Parameter(Mandatory)][string]$Key)
    $value = [Environment]::GetEnvironmentVariable($Key, 'Process')
    if ($value) { return ConvertTo-DFPath $value }
    $entry = (Get-DFMachineRecordState).Tools?[$Name]
    $recorded = if ($entry -and $entry['locations']) { $entry['locations'][$Key] }
    if ($recorded) { return $recorded['path'] }
    # The record of the tool that runs now, else of one this session loaded.
    $current = Get-Variable -Name DFCurrentTool -ValueOnly -ErrorAction Ignore
    $tool = if ($current -and $current.name -eq $Name) { $current } else { $script:DFSessionToolDb[$Name] }
    $template = if ($tool -and $tool.xdg -and $tool.xdg.vars) { $tool.xdg.vars.PSObject.Properties[$Key]?.Value }
    if ($template) { ConvertTo-DFPath (Expand-DFXdgPath $template) }
}

# ---- Private/Get-DFToolSetupState.ps1
#Requires -Version 7.2

# Whether this session has already warned that the machine record can't be read.
$script:DFMachineRecordWarned = $false

function Write-DFMachineRecordWarning {
    <#
    .SYNOPSIS
        Warns, once per session, that the machine record can't be read, and what isn't loaded until it can.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param()
    if ($script:DFMachineRecordWarned) { return }
    $script:DFMachineRecordWarned = $true
    Write-Warning "DotForge: $(Get-DFMachineRecordError). Until then only tools with nothing to set up are loaded, and nothing is set up or recorded. Fix the file, or delete it and run Initialize-DFTool -Requested."
}

function Read-DFToolSetupState {
    <#
    .SYNOPSIS
        Reads which tools' one-time setup ran, from the machine record, or $null when it can't be read.
    .DESCRIPTION
        $null and not an empty object, so a caller that decides whether to run
        setup never takes a damaged record for a new machine. Never throws.
    .OUTPUTS
        [PSCustomObject] keyed by tool name; each value has .ranAt, .actions
        (object[]) and .notes. $null when the record can't be read.
    #>
    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    param()
    $tools = (Get-DFMachineRecordState).Tools
    if ($null -eq $tools) { return $null }
    $setups = [ordered]@{}
    foreach ($name in $tools.Keys) {
        $setup = Get-DFEntrySetup -Entry $tools[$name]
        if ($setup) { $setups[$name] = $setup }
    }
    [PSCustomObject]$setups
}

function Get-DFToolSetupState {
    <#
    .SYNOPSIS
        Reads the persisted one-time tool-setup state for display: a file that can't be used counts as empty.
    .DESCRIPTION
        For callers that only show what setup did. One that decides whether to
        run setup calls Read-DFToolSetupState and handles $null. See docs/superpowers/specs/2026-09-04-tool-setup-lifecycle-design.md.
    .OUTPUTS
        [PSCustomObject] keyed by tool name; an empty object when nothing is recorded.
    #>
    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    param()
    (Read-DFToolSetupState) ?? [PSCustomObject]@{}
}

# ---- Private/Get-DFToolTheme.ps1
#Requires -Version 7.2

# Each tool's resolved theme this session: tool name -> Resolve-DFToolTheme result.
# Set by registration and Set-DFToolTheme; read by wrappers at call time.

function Resolve-DFToolTheme {
    <#
    .SYNOPSIS
        Resolves a tool's theme from its theme block: the name, its native spelling, and the value the tool is given.
    .DESCRIPTION
        Name: -Name, else the tool's per-tool key (theme.key), else the shared
        Theme key, else theme.default (Get-DFConfiguredTheme). Explicit is true
        for -Name and the per-tool key: the user chose this theme for this tool.
        Native: Name translated through theme.map (Resolve-DFThemeName).
        Value: with theme.files, a theme file found by Resolve-DFThemeFile (an
        absolute path, then <XDG config>\<files>\themes, then <tool folder>\<files>);
        otherwise, or when no file matches, Native when theme.valid is empty or
        lists it; otherwise theme.fallback with a warning ($null without one).
    .PARAMETER Tool
        A normalized tool record.
    .PARAMETER Name
        A theme to use instead of the configured one.
    .EXAMPLE
        Resolve-DFToolTheme -Tool (Get-DFTool -Name bat) -Name nord

        Resolves bat's theme as if the user had chosen nord for it.
    .OUTPUTS
        PSCustomObject: Name, Native, Value, Explicit. $null when the tool has no theme block.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [string]$Name)
    $theme = $Tool.theme
    if (-not $theme) { return $null }
    $explicit = [bool]$Name
    if (-not $Name) {
        $explicit = [bool](Get-DFConfig $theme.key)
        $Name = Get-DFConfiguredTheme -ToolKey $theme.key -Default $theme.default
    }
    if (-not $Name) { return [pscustomobject]@{ Name = $null; Native = $null; Value = $null; Explicit = $false } }
    $native = Resolve-DFThemeName -Name $Name -ThemeMap $theme.map
    $value = $null
    if ($theme.files) {
        $bundled = Join-Path (Get-DFToolFolder -Tool $Tool -Default (Join-Path $PSScriptRoot '..' 'Tools')) $theme.files
        $value = Resolve-DFThemeFile -Tool $theme.files -Name $native -BundledDir $bundled
    }
    # A theme read only from files (no valid list of built-in names) is unset without one.
    if (-not $value -and -not ($theme.files -and -not $theme.valid)) {
        if (-not $theme.valid -or $native -in $theme.valid) {
            $value = $native
        } else {
            $value = $theme.fallback
            $instead = if ($value) { "falling back to '$value'" } else { 'leaving it unset' }
            Write-Warning "DotForge: $($Tool.name) theme '$native' not recognized — $instead"
        }
    }
    [pscustomobject]@{ Name = $Name; Native = $native; Value = $value; Explicit = $explicit }
}

function Get-DFToolTheme {
    <#
    .SYNOPSIS
        Returns a tool's theme for this session, resolving it once.
    .DESCRIPTION
        Companions call this instead of resolving the theme themselves; the
        first call (registration) resolves and caches it, later calls reuse it
        (so a rejected name warns once). Set-DFToolTheme replaces it.
    .PARAMETER Tool
        A normalized tool record.
    .EXAMPLE
        Get-DFToolTheme -Tool $DFCurrentTool

        Returns the theme the companion's tool was registered with.
    .OUTPUTS
        PSCustomObject: Name, Native, Value, Explicit; $null for a tool without a theme block.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)][pscustomobject]$Tool)
    if (-not $Tool.theme) { return $null }
    if ($script:DFSessionThemes -isnot [hashtable]) { $script:DFSessionThemes = @{} }
    if (-not $script:DFSessionThemes.ContainsKey($Tool.name)) {
        $script:DFSessionThemes[$Tool.name] = Resolve-DFToolTheme -Tool $Tool
    }
    $script:DFSessionThemes[$Tool.name]
}

function Get-DFSessionThemeValue {
    <#
    .SYNOPSIS
        Returns the value of a tool's theme this session, or $null; wrappers call it on every run.
    .DESCRIPTION
        Reads the theme cached by registration or Set-DFToolTheme. It never
        resolves anything, so it is cheap enough for a wrapper to call on
        every run.
    .PARAMETER Name
        The tool name.
    .EXAMPLE
        Get-DFSessionThemeValue -Name bat

        Returns the theme value bat was given this session, or $null.
    .OUTPUTS
        System.String, or $null.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Name)
    if ($script:DFSessionThemes -is [hashtable] -and $script:DFSessionThemes.ContainsKey($Name)) {
        $script:DFSessionThemes[$Name].Value
    }
}

function Set-DFSessionTheme {
    <#
    .SYNOPSIS
        Records a tool's theme for the rest of this session; Set-DFToolTheme calls it after resolving a new one.
    .PARAMETER Name
        The tool name.
    .PARAMETER Theme
        A Resolve-DFToolTheme result.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Name, [Parameter(Mandatory)][pscustomobject]$Theme)
    if ($script:DFSessionThemes -isnot [hashtable]) { $script:DFSessionThemes = @{} }
    $script:DFSessionThemes[$Name] = $Theme
}

function Set-DFToolThemeEnv {
    <#
    .SYNOPSIS
        Writes a tool's theme.env variables for a resolved theme, through Set-DFEnv.
    .DESCRIPTION
        Each theme.env template has {theme} replaced by the theme's Value, then
        ${XDG_*} expanded. Nothing is written when the theme has no Value. An
        explicit theme (the per-tool key) overrides a value set outside
        DotForge, naming the key; -ExplicitReason gives another reason.
    .PARAMETER Tool
        A normalized tool record.
    .PARAMETER Theme
        A Resolve-DFToolTheme result.
    .PARAMETER ExplicitReason
        Why the value overrides one set outside DotForge (Set-DFToolTheme passes its own).
    .EXAMPLE
        Set-DFToolThemeEnv -Tool $tool -Theme (Get-DFToolTheme -Tool $tool)

        Writes the tool's theme environment variables for its session theme.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][pscustomobject]$Tool,
        [AllowNull()][pscustomobject]$Theme,
        [string]$ExplicitReason
    )
    if (-not $Theme -or -not $Theme.Value -or -not $Tool.theme.env) { return }
    if (-not $ExplicitReason -and $Theme.Explicit) { $ExplicitReason = "`$DFConfig.$($Tool.theme.key) is '$($Theme.Name)'" }
    foreach ($var in $Tool.theme.env.PSObject.Properties) {
        $value = Expand-DFXdgPath ([string]$var.Value).Replace('{theme}', $Theme.Value)
        Set-DFEnv -Name $var.Name -Value $value -Tool $Tool.name -ExplicitReason $ExplicitReason
    }
}

function Test-DFThemeSwitchable {
    <#
    .SYNOPSIS
        True when DotForge itself applies a tool's theme at run time (theme.env, a wrapper's {theme}, or the companion's apply function), so Set-DFToolTheme can switch it.
    .PARAMETER Tool
        A normalized tool record with a theme block.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][pscustomobject]$Tool)
    $hasEnv = [bool]$Tool.theme.env -and @($Tool.theme.env.PSObject.Properties).Count -gt 0
    $inWrapper = [bool]$Tool.wrapper -and @($Tool.wrapper.args | ForEach-Object { $_.args } | Where-Object { $_.Contains('{theme}') }).Count -gt 0
    $hasEnv -or $inWrapper -or [bool]$Tool.theme.apply
}

# ---- Private/Get-DFToolUpdate.ps1
#Requires -Version 7.2

function New-DFToolUpdate {
    <#
    .SYNOPSIS
        Creates one DotForge.ToolUpdate row, shown as Tool, Manager, Installed, Update.
    .PARAMETER Tool
        Tool name.
    .PARAMETER Found
        Find-DFToolSource's result.
    .PARAMETER State
        Outdated, UpToDate, Unknown, NotFound, Runtime or InUse.
    .PARAMETER Available
        The newer version, for Outdated.
    .PARAMETER Update
        What the Update column says.
    .OUTPUTS
        DotForge.ToolUpdate.
    #>
    [CmdletBinding()]
    param([string]$Tool, [pscustomobject]$Found, [string]$State, [string]$Available, [string]$Update)
    $row = [pscustomobject]@{
        PSTypeName = 'DotForge.ToolUpdate'
        Tool       = $Tool
        Manager    = $Found.Manager.name
        Installed  = $Found.Installed
        Available  = $Available
        State      = $State
        Update     = $Update
        Found      = $Found
    }
    # Four default columns, so it shows as a table.
    $display = [System.Management.Automation.PSPropertySet]::new('DefaultDisplayPropertySet', [string[]]@('Tool', 'Manager', 'Installed', 'Update'))
    $row.PSObject.Members.Add([System.Management.Automation.PSMemberSet]::new('PSStandardMembers', [System.Management.Automation.PSMemberInfo[]]@($display)))
    $row
}

function Get-DFToolUpdate {
    <#
    .SYNOPSIS
        For each tool: the manager it came from, its installed version, and whether an update is available.
    .DESCRIPTION
        Finds each tool's manager (Find-DFToolSource), then asks that
        manager's outdated function once per command run. State is Outdated
        (with Available), UpToDate, Unknown (the manager can't say what is
        outdated), NotFound, Runtime (its manager declares no update: a
        version manager such as fnm owns it), or InUse (DotForge runs in it, so
        it is updated from outside).
    .PARAMETER Name
        Tool names.
    .PARAMETER ToolDb
        Name -> tool record; must include the manager records.
    .PARAMETER ToolsPath
        The Tools folder (for Tools/<manager>.manage.ps1).
    .OUTPUTS
        DotForge.ToolUpdate.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string[]]$Name,
        [Parameter(Mandatory)][hashtable]$ToolDb,
        [string]$ToolsPath = (Join-Path $PSScriptRoot '../Tools')
    )
    $cache = @{}
    foreach ($toolName in $Name) {
        $tool = $ToolDb[$toolName]
        if (-not $tool) { Write-Warning "DotForge: unknown tool '$toolName'."; continue }
        $null = Enable-DFToolNeed -Tool $tool -ToolsPath $ToolsPath
        $found = Find-DFToolSource -Tool $tool -ToolDb $ToolDb -Cache $cache -ToolsPath $ToolsPath
        if (-not $found.Manager) { New-DFToolUpdate -Tool $toolName -Found $found -State NotFound -Update $found.Detail; continue }
        $manager = $found.Manager.name
        if (-not $found.Block.update) {
            New-DFToolUpdate -Tool $toolName -Found $found -State Runtime -Update "managed by $($manager): update it with $manager"
            continue
        }
        if (-not $found.Block.outdated) {
            $inUse = Get-DFInUseReason -Tool $tool -Found $found -Operation update
            if ($inUse) { New-DFToolUpdate -Tool $toolName -Found $found -State InUse -Update $inUse }
            else { New-DFToolUpdate -Tool $toolName -Found $found -State Unknown -Update 'unknown' }
            continue
        }
        $row = Get-DFManagerInstalled -Manager $found.Manager -Block $found.Block -Operation outdated -Cache $cache -ToolDb $ToolDb |
            Where-Object { $_.Id -eq $found.Id } | Select-Object -First 1
        $inUse = if ($row) { Get-DFInUseReason -Tool $tool -Found $found -Operation update }
        if ($inUse) {
            New-DFToolUpdate -Tool $toolName -Found $found -State InUse -Available $row.Available -Update "$($row.Available). $inUse"
        } elseif ($row) { New-DFToolUpdate -Tool $toolName -Found $found -State Outdated -Available $row.Available -Update $row.Available }
        else { New-DFToolUpdate -Tool $toolName -Found $found -State UpToDate -Update 'up to date' }
    }
}

# ---- Private/Invoke-DFInstallPlan.ps1
#Requires -Version 7.2

function Invoke-DFInstallPlan {
    <#
    .SYNOPSIS
        Runs an install plan stage by stage and reports each tool's result.
    .DESCRIPTION
        For each stage, each manager batch:
          - a manager whose programs are only found once it has loaded
            (installs.foundAfterLoad) is loaded, if it isn't yet;
          - its feeds are added if missing (listed first, added once);
          - the batch runs as one command when the manager supports batch,
            else one command per tool;
          - the manager is asked first what it has (Get-DFPackageBefore): many
            answer "already installed" with exit code 0, and what was there
            before is yours, so it's never noted or uninstalled as DotForge's;
          - a batch with an Elevation runs the way it says (an elevator such
            as gsudo, Windows' sudo, or a separate admin window), or is
            reported as failed when no one can answer the admin prompt;
          - when a batch fails, each of its tools is re-checked: one bad id
            doesn't fail the tools that did install;
          - every command sees the location variables of its tools, its
            manager and the tools the manager requires
            (Get-DFInstallEnvironment); a feed command only the manager's.
        After the stage:
          - PATH is merged from the registry;
          - managers with installs.reactivate that installed something are
            re-activated (Register-DFTool -Name), so new runtimes reach PATH;
          - each tool is re-checked with no cached answer;
          - the record notes the file of each program this run installed (Save-DFProgramNote);
          - each installed tool in -Setup is set up, so the next stage's
            commands find it in its place.
        A tool in -Setup that can't be set up is uninstalled again (Failed), if this run installed it.
        A tool whose dependency failed, was skipped or couldn't be set up is skipped, naming it.
    .PARAMETER Plan
        From New-DFInstallPlan.
    .PARAMETER ToolDb
        Name -> tool record.
    .PARAMETER IsAvailable
        { param($record) } -> whether that tool is installed now.
    .PARAMETER ToolsPath
        Tools folder for re-activation. Default: the module's Tools/.
    .PARAMETER Setup
        Tools to set up once installed: name -> an object with Plan (a
        Get-DFToolSetupPlan result) and ChosenBy. Needs the Setup/ files loaded.
    .PARAMETER NotSetUp
        Tools on this PC whose own setup just failed: what they would install, or what needs them, is skipped.
    .OUTPUTS
        PSCustomObject[]: Tool, Result (Installed, Failed, Skipped, NotFound, NotSetUp), Detail.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject[]])]
    param(
        [Parameter(Mandatory)][pscustomobject]$Plan,
        [Parameter(Mandatory)][hashtable]$ToolDb,
        [Parameter(Mandatory)][scriptblock]$IsAvailable,
        [string]$ToolsPath,
        [hashtable]$Setup = @{},
        [AllowEmptyCollection()][string[]]$NotSetUp = @()
    )
    $pathArgs = if ($ToolsPath) { @{ ToolsPath = $ToolsPath } } else { @{} }
    $result = [ordered]@{}
    $set = { param($tool, $r, $d) $result[$tool] = [pscustomobject]@{ Tool = $tool; Result = $r; Detail = $d } }
    $badDep = {
        param($item)
        foreach ($d in $item.DependsOn) {
            if ($result.Contains($d) -and $result[$d].Result -in 'Failed', 'Skipped', 'NotFound', 'NotSetUp') { return $d }
        }
    }
    $skipFor = {
        param($d)
        $why = @{ Failed = 'failed'; Skipped = 'was skipped'; NotFound = "isn't found yet"; NotSetUp = "isn't set up" }[$result[$d].Result]
        "skipped: $d $why"
    }

    foreach ($stage in $Plan.Stages) {
        $reactivate = [System.Collections.Generic.List[string]]::new()
        $toSetUp = @(@($stage.Batches | ForEach-Object { $_.Items }) + @($stage.Provided) | Where-Object { $_ -and $Setup.ContainsKey($_.Tool) } | ForEach-Object { $_.Tool })
        $before = @{}
        foreach ($name in $toSetUp) { $before[$name] = Get-DFInstallerVariable -Tool $ToolDb[$name] }
        # Not through a manager whose launchers can't be followed: the program behind them can't be told.
        $notable = @($stage.Batches | Where-Object { -not $_.Block.launchers } | ForEach-Object { $_.Items } | Where-Object { $Setup.ContainsKey($_.Tool) } | ForEach-Object { $ToolDb[$_.Tool] })
        $programs = if ($notable) { Get-DFProgramBefore -Tool $notable }
        $earlier = @{}   # tool -> There, New or Unknown
        foreach ($batch in $stage.Batches) {
            $m = $batch.Manager
            $blk = $batch.Block
            $ready = @(foreach ($it in $batch.Items) {
                $d = & $badDep $it
                if ($d) { & $set $it.Tool 'Skipped' (& $skipFor $d) }
                elseif ($broken = @(@($m.name) + @(Get-DFRequiredTool -Tool $ToolDb[$it.Tool]) | Where-Object { $_ -in $NotSetUp })) { & $set $it.Tool 'Skipped' "skipped: $($broken[0]) isn't set up" }
                else { $it }
            })
            if (-not $ready) { continue }
            # pnpm stops while its folder isn't on PATH, and its script puts it there.
            if ($blk.foundAfterLoad -and -not (Test-DFToolActive $m.name)) { Register-DFTool -Name $m.name @pathArgs 3>$null }
            # Feeds first, each once, and only those the manager doesn't list yet.
            if ($blk.feeds) {
                $feedEnvironment = Get-DFInstallEnvironment -Manager $m -ToolDb $ToolDb -Setup $Setup
                $feeds = @($ready | Where-Object { $_.Ref.Feed } | ForEach-Object { $_.Ref.Feed } | Sort-Object name -Unique)
                if ($feeds) {
                    $listed = (Invoke-DFManagerCommand -Operation install -Manager $m -Argv (Expand-DFInstallArgv -Template $blk.feeds.list -Values @{}) -Environment $feedEnvironment).Output
                    $names = @($listed -split "`r?`n" | ForEach-Object { ($_.Trim() -split '\s+')[0] } | Where-Object { $_ })
                    foreach ($f in $feeds | Where-Object { $_.name -notin $names }) {
                        $r = Invoke-DFManagerCommand -Operation install -Manager $m -Argv (Expand-DFInstallArgv -Template $blk.feeds.add -Values @{ name = $f.name; url = $f.url }) -Environment $feedEnvironment
                        if ($r.ExitCode -ne 0) { Write-Warning "DotForge: could not add $($m.name) feed '$($f.name)' ($($f.url))." }
                    }
                }
            }
            $idOf = {
                param($it)
                @(Get-DFPackageListId -Id $it.Ref.Id -Feed ($it.Ref.Feed?.name) -Block $blk)[-1]
            }
            $environment = Get-DFInstallEnvironment -Tool @($ready | ForEach-Object { $ToolDb[$_.Tool] }) -Manager $m -ToolDb $ToolDb -Setup $Setup
            $had = Get-DFPackageBefore -Item $ready -Manager $m -Block $blk -ToolDb $ToolDb @pathArgs
            foreach ($it in $ready) { $earlier[$it.Tool] = $had[$it.Tool] }
            # Recorded first, so a run that is cut off here can be backed out.
            foreach ($it in $ready | Where-Object { $Setup.ContainsKey($_.Tool) -and $earlier[$_.Tool] -ne 'There' }) {
                try { Start-DFSetupUndo -Tool $ToolDb[$it.Tool] -Installed ([ordered]@{ manager = $m.name; source = $it.Source; id = $it.Ref.Id; feed = "$($it.Ref.Feed?.name)"; needs = @(if ($blk.foundAfterLoad) { $m.name }) }) }
                # You released it, or another shell works on it, since the plan was made.
                catch { & $set $it.Tool 'Skipped' "skipped: $($_.Exception.Message)" }
            }
            $ready = @($ready | Where-Object { -not $result.Contains($_.Tool) })
            if (-not $ready) { continue }
            # One call for the whole batch when the manager supports it, else one per tool.
            $ids = [string[]]@($ready | ForEach-Object { & $idOf $_ })
            $results = @(Invoke-DFManagerBatch -Operation install -Manager $m -Block $blk -Ids $ids -Options $ready[0].Ref.Options -Elevation $batch.Elevation -Environment $environment)
            $batched = $blk.batch -and $ready.Count -gt 1
            for ($n = 0; $n -lt $ready.Count; $n++) {
                $it = $ready[$n]; $r = $results[$n]
                $t = $ToolDb[$it.Tool]
                # A failed batch may still have installed some of its tools.
                $ok = $r.ExitCode -eq 0 -or ($batched -and $(if ($t.notBeside) { Get-DFNamedProgram -Tool $t } else { Test-DFToolFound -Tool $t -Force }))
                if ($ok -and $Setup.ContainsKey($it.Tool) -and $earlier[$it.Tool] -eq 'New') { Confirm-DFSetupInstall -Name $it.Tool }
                # Set-DFEntryInstalled notes this for what DotForge installed.
                elseif ($ok -and $Setup.ContainsKey($it.Tool)) { Set-DFSetupRunNeed -Name $it.Tool -Manager @(if ($blk.foundAfterLoad) { $m.name }) }
                if ($ok) {
                    $detail = switch ($earlier[$it.Tool]) {
                        'There' { "$($m.name) had it already" }
                        'Unknown' { "via $($m.name). It couldn't say first whether you had it, so DotForge doesn't count it as its own" }
                        default { "via $($m.name)$(if ($it.AvoidReason) { " ($($it.AvoidReason))" })" }
                    }
                    & $set $it.Tool 'Installed' $detail
                }
                else { & $set $it.Tool 'Failed' (Format-DFManagerFailure -Tool $it.Tool -Manager $m.name -Output $r.Output) }
            }
            if (@($results | Where-Object ExitCode -eq 0).Count -and $blk.reactivate -and -not $reactivate.Contains($m.name)) { $reactivate.Add($m.name) }
        }
        foreach ($p in $stage.Provided) {
            $d = & $badDep $p
            if ($d) { & $set $p.Tool 'Skipped' (& $skipFor $d) } else { & $set $p.Tool 'Installed' "comes with $($p.ProvidedBy)" }
        }

        Update-DFPathFromRegistry
        if ($reactivate.Count) { Register-DFTool -Name $reactivate.ToArray() @pathArgs 3>$null }
        foreach ($it in @($stage.Batches | ForEach-Object { $_.Items }) + @($stage.Provided)) {
            if (-not $it -or $result[$it.Tool].Result -ne 'Installed') { continue }
            $t = $ToolDb[$it.Tool]
            if ($t.notBeside) { if (Get-DFNamedProgram -Tool $t) { continue } }
            if ($t.notBeside -or -not (Test-DFToolFound -Tool $t -Force) -and -not (Find-DFUnlistedProgramFolder -Tool $t)) {
                # One that was there before wouldn't be found in a new shell either.
                & $set $it.Tool 'NotFound' $(if ($earlier[$it.Tool] -eq 'There') { "$($it.Source) had it already, and '$($t.executable)' isn't found. That installation may be damaged" } else { "installed, but '$($t.executable)' isn't found yet: open a new shell" })
            }
        }
        if ($programs) { Save-DFProgramNote -Tool @($notable | Where-Object { $result[$_.name].Result -eq 'Installed' -and $earlier[$_.name] -eq 'New' }) -Before $programs }
        foreach ($name in $toSetUp) {
            if ($result[$name].Result -ne 'Installed') { Clear-DFSetupUndo -Name $name; continue }
            $why = Invoke-DFInstalledToolSetup -Tool $ToolDb[$name] -Setup $Setup[$name] -Before $before[$name] -ToolDb $ToolDb @pathArgs
            if ($why.Uninstalled) { & $set $name 'Failed' "uninstalled again, because its setup failed: $($why.Reason)" }
            elseif ($why) { & $set $name 'NotSetUp' "installed, but not set up: $($why.Reason)" }
        }
    }
    @($result.Values)
}

function Get-DFPackageBefore {
    <#
    .SYNOPSIS
        Whether a package manager had some packages before it was asked to install them.
    .DESCRIPTION
        fnm and mise can't list a tool by its package. They count as New:
        DotForge has no command to uninstall with them, so nothing of yours can
        go because of it.
    .PARAMETER Item
        The batch's items: Tool, and Ref with Id and Feed.
    .PARAMETER Manager
        The manager's tool record.
    .PARAMETER Block
        Its installs block for the source.
    .PARAMETER ToolDb
        Every tool record.
    .PARAMETER ToolsPath
        Tools folder, when not the module's.
    .OUTPUTS
        System.Collections.Hashtable: tool -> There (it had the package), New, or Unknown (its list failed, or it has none).
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param([Parameter(Mandatory)][object[]]$Item, [Parameter(Mandatory)][pscustomobject]$Manager, [Parameter(Mandatory)][pscustomobject]$Block, [Parameter(Mandatory)][hashtable]$ToolDb, [string]$ToolsPath)
    $pathArgs = if ($ToolsPath) { @{ ToolsPath = $ToolsPath } } else { @{} }
    $before = @{}
    if (-not $Block.list) { foreach ($it in $Item) { $before[$it.Tool] = if ($Block.remove) { 'Unknown' } else { 'New' } }; return $before }
    Import-DFManagerOps -Manager $Manager @pathArgs
    $cache = @{}
    $listed = @(Get-DFManagerInstalled -Manager $Manager -Block $Block -Cache $cache -ToolDb $ToolDb | ForEach-Object { $_.Id })
    $failed = [bool](@($cache.Keys) -like '*|failed')
    foreach ($it in $Item) {
        $ids = @(Get-DFPackageListId -Id $it.Ref.Id -Feed ($it.Ref.Feed?.name) -Block $Block)
        $before[$it.Tool] = if (@($ids | Where-Object { $_ -in $listed })) { 'There' } elseif ($failed) { 'Unknown' } else { 'New' }
    }
    $before
}

# ---- Private/Invoke-DFManagerBatch.ps1
#Requires -Version 7.2

function Invoke-DFManagerBatch {
    <#
    .SYNOPSIS
        Runs one install, update or remove for a set of package ids through one manager, and returns a result per id.
    .DESCRIPTION
        The shared executor for Install-DFTool, Update-DFTool and Remove-DFTool.
        The operation comes from the manager's installs block: install is its
        install argv, or its function and args; update and remove are an argv
        or { function; args }. An argv's {id} expands to the ids; a function
        argument that is exactly '{id}' becomes the ids. A manager that batches
        gets one call for every id, otherwise one call per id; in a batched
        call every id gets the call's exit code and output, so callers check
        each tool afterwards. The block's exitCodes give the reason for a failure
        whose output doesn't. Its retry is a second command for an update or remove
        that failed with retry.exitCode; when that fails too, the first answer stays. Its restartCode counts as done, with a
        warning that Windows has to restart. A manager that doesn't declare the operation is
        never called: each id gets ExitCode -1 and "can't <op> through <manager>".
    .PARAMETER Operation
        install, update or remove.
    .PARAMETER Manager
        The manager's tool record.
    .PARAMETER Block
        The manager's installs block for the source (Get-DFInstallBlock).
    .PARAMETER Ids
        Package ids, already feed-qualified where the manager needs it.
    .PARAMETER Options
        Extra arguments for the command, from the package (Get-DFPackageRef). An argv gets them at its end.
    .PARAMETER Elevation
        From Get-DFElevationMethod, for a block that needs administrator rights.
    .PARAMETER Environment
        Variables every call sees while it runs (Get-DFInstallEnvironment).
    .OUTPUTS
        PSCustomObject per id: Id, ExitCode, Output.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][ValidateSet('install', 'update', 'remove')][string]$Operation,
        [Parameter(Mandatory)][pscustomobject]$Manager,
        [Parameter(Mandatory)][pscustomobject]$Block,
        [Parameter(Mandatory)][string[]]$Ids,
        [AllowEmptyCollection()][string[]]$Options = @(),
        [pscustomobject]$Elevation,
        [System.Collections.IDictionary]$Environment
    )
    $spec = if ($Operation -eq 'install') {
        if ($Block.install) { $Block.install } elseif ($Block.function) { [pscustomobject]@{ function = $Block.function; args = $Block.args } }
    } else { $Block.$Operation }
    if (-not $spec) {
        foreach ($id in $Ids) { [pscustomobject]@{ Id = $id; ExitCode = -1; Output = "can't $Operation through $($Manager.name)" } }
        return
    }
    # (A List, not `if { ,$Ids }`: statement output would unroll the wrapper.)
    $groups = [System.Collections.Generic.List[string[]]]::new()
    if ($Block.batch) { $groups.Add($Ids) } else { foreach ($id in $Ids) { $groups.Add(@($id)) } }
    foreach ($group in $groups) {
        $r = if ($spec -is [array]) {
            Invoke-DFManagerCommand -Operation $Operation -Manager $Manager -Argv @(@(Expand-DFInstallArgv -Template $spec -Values @{ ids = $group }) + $Options) -Elevation $Elevation -Environment $Environment
        } else {
            $arguments = @{}
            foreach ($p in $spec.args.PSObject.Properties) {
                # ($true -eq '{id}' is true in PowerShell, so check the type first.)
                $arguments[$p.Name] = if ($p.Value -is [string] -and $p.Value -eq '{id}') { [string[]]$group } else { $p.Value }
            }
            Invoke-DFManagerCommand -Operation $Operation -Manager $Manager -Function $spec.function -Arguments $arguments -Environment $Environment
        }
        $second = if ($Block.retry -and $r.ExitCode -eq $Block.retry.exitCode) { $Block.retry.PSObject.Properties[$Operation]?.Value }
        if ($second) {
            Write-Verbose "$($Manager.name) couldn't find $($group -join ', '); trying another way."
            $again = Invoke-DFManagerCommand -Operation $Operation -Manager $Manager -Argv @(Expand-DFInstallArgv -Template $second -Values @{ ids = $group }) -Elevation $Elevation -Environment $Environment
            if ($again.ExitCode -eq 0) { $r = $again }
        }
        if ($null -ne $Block.restartCode -and $r.ExitCode -eq $Block.restartCode) {
            Write-Warning "DotForge: restart Windows to finish $(@{ install = 'installing'; update = 'updating'; remove = 'removing' }[$Operation]) $($group -join ', ')."
            $r.ExitCode = 0
        }
        $meaning = if ($Block.exitCodes) { $Block.exitCodes.PSObject.Properties["$($r.ExitCode)"]?.Value }
        if ($meaning) { Write-Verbose "$($Manager.name) output:`n$($r.Output)"; $r.Output = "$meaning (exit code $($r.ExitCode))" }
        foreach ($id in $group) { [pscustomobject]@{ Id = $id; ExitCode = $r.ExitCode; Output = $r.Output } }
    }
}

function Invoke-DFManagerOperation {
    <#
    .SYNOPSIS
        Updates or removes packages through the manager Find-DFToolSource found, asking for administrator rights when its block needs them. Stops a tool's service before removing it.
    .DESCRIPTION
        An id given twice (two tools from one package) runs once, and both get its result.
    .PARAMETER Operation
        update or remove.
    .PARAMETER Found
        Find-DFToolSource's result for the first tool (Manager, Block).
    .PARAMETER Tool
        The tool records being updated or removed, for their location variables (Get-DFInstallEnvironment).
    .PARAMETER Ids
        The installed package ids.
    .PARAMETER ToolDb
        Name -> tool record (for the elevator role).
    .OUTPUTS
        PSCustomObject per id: Id, ExitCode, Output.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][ValidateSet('update', 'remove')][string]$Operation,
        [Parameter(Mandatory)][pscustomobject]$Found,
        [Parameter(Mandatory)][pscustomobject[]]$Tool,
        [Parameter(Mandatory)][string[]]$Ids,
        [Parameter(Mandatory)][hashtable]$ToolDb
    )
    $elevation = if ($Found.Block.elevate) {
        $method = Get-DFElevationMethod -ToolDb $ToolDb
        if ($method.Method -ne 'Direct') { $method }
    }
    $environment = Get-DFInstallEnvironment -Tool $Tool -Manager $Found.Manager -ToolDb $ToolDb
    # Windows can't remove a program that runs: a server would keep running, and its port stay open, until a restart.
    if ($Operation -eq 'remove') {
        foreach ($record in $Tool | Where-Object { $_.setup?.service -and (Get-Service -Name $_.setup.service.name -ErrorAction Ignore).Status -eq 'Running' }) {
            $why = Invoke-DFServiceCommand -Tool $record -Do Stop -ToolDb $ToolDb
            if ($why) { Write-Warning "DotForge: couldn't stop the $($record.setup.service.name) service ($why). It may run until Windows restarts." }
        }
    }
    $outcomes = @(Invoke-DFManagerBatch -Operation $Operation -Manager $Found.Manager -Block $Found.Block -Ids ([string[]]@($Ids | Select-Object -Unique)) -Elevation $elevation -Environment $environment)
    foreach ($id in $Ids) { $outcomes | Where-Object Id -eq $id | Select-Object -First 1 }
}

function ConvertTo-DFManagerResult {
    <#
    .SYNOPSIS
        Turns one Invoke-DFManagerBatch outcome into a result row: the success word, Skipped (the manager can't do it), or Failed with its last lines.
    .PARAMETER Tool
        Tool name.
    .PARAMETER Outcome
        One Invoke-DFManagerBatch result.
    .PARAMETER Manager
        The manager's name.
    .PARAMETER Success
        The Result for exit code 0 (Updated, Removed).
    .OUTPUTS
        PSCustomObject: Tool, Result, Detail.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([string]$Tool, [pscustomobject]$Outcome, [string]$Manager, [string]$Success)
    switch ($Outcome.ExitCode) {
        0 { [pscustomobject]@{ Tool = $Tool; Result = $Success; Detail = "via $Manager" } }
        -1 { [pscustomobject]@{ Tool = $Tool; Result = 'Skipped'; Detail = $Outcome.Output } }
        default { [pscustomobject]@{ Tool = $Tool; Result = 'Failed'; Detail = (Format-DFManagerFailure -Tool $Tool -Manager $Manager -Output $Outcome.Output) } }
    }
}

function Format-DFManagerFailure {
    <#
    .SYNOPSIS
        A failed manager call's Detail: "<manager> failed: " and its last three lines; the whole output goes to the verbose stream.
    .PARAMETER Tool
        Tool name.
    .PARAMETER Manager
        The manager's name.
    .PARAMETER Output
        What the manager wrote.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([string]$Tool, [string]$Manager, [string]$Output)
    $text = "$Output".Trim()
    Write-Verbose "$Manager output for $($Tool):`n$text"
    $tail = @($text -split "`r?`n" | Select-Object -Last 3) -join ' / '
    "$Manager failed: $tail"
}

function Resolve-DFPartialUpdate {
    <#
    .SYNOPSIS
        After a batched update fails, asks the manager again which tools it did update.
    .DESCRIPTION
        One failing id fails a whole batched call, though the other tools may
        have updated. When a batch of several ids failed, the manager's
        outdated list (or its installed list, when it has no outdated) is read
        afresh: a tool no longer outdated, or whose installed version changed,
        gets exit code 0. Other outcomes are returned unchanged.
    .PARAMETER Found
        Find-DFToolSource's result for the batch's manager (Manager, Block).
    .PARAMETER Rows
        The batch's DotForge.ToolUpdate rows, in the order of -Outcomes.
    .PARAMETER Outcomes
        Invoke-DFManagerBatch's results.
    .OUTPUTS
        PSCustomObject per id: Id, ExitCode, Output.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([pscustomobject]$Found, [object[]]$Rows, [object[]]$Outcomes)
    $failed = @($Outcomes | Where-Object { $_.ExitCode -notin 0, -1 })
    if (-not ($Found.Block.batch -and $Rows.Count -gt 1 -and $failed)) { return $Outcomes }
    $operation = if ($Found.Block.outdated) { 'outdated' } else { 'list' }
    $after = @(Get-DFManagerInstalled -Manager $Found.Manager -Block $Found.Block -Operation $operation)
    for ($n = 0; $n -lt $Outcomes.Count; $n++) {
        $outcome = $Outcomes[$n]
        if ($outcome.ExitCode -in 0, -1) { $outcome; continue }
        $now = $after | Where-Object Id -eq $Rows[$n].Found.Id | Select-Object -First 1
        $updated = if ($operation -eq 'outdated') { -not $now } else { $now -and $Rows[$n].Installed -and $now.Installed -ne $Rows[$n].Installed }
        if ($updated) { [pscustomobject]@{ Id = $outcome.Id; ExitCode = 0; Output = $outcome.Output } } else { $outcome }
    }
}

# ---- Private/Invoke-DFManagerCommand.ps1
#Requires -Version 7.2

function Expand-DFInstallArgv {
    <#
    .SYNOPSIS
        Fills a manager's argv template: {id} becomes every id, other {name} tokens come from -Values.
    .PARAMETER Template
        The argv template from installs.install or installs.feeds. A token
        that is exactly {id} expands to every id; a token containing {id}
        (pkg@{id}) is repeated once per id.
    .PARAMETER Values
        ids (string[]) plus any other token values (name, url).
    .OUTPUTS
        System.String[].
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param([Parameter(Mandatory)][string[]]$Template, [Parameter(Mandatory)][hashtable]$Values)
    [string[]]@(foreach ($t in $Template) {
        $fill = { param($text) [regex]::Replace($text, '\{(\w+)\}', { param($m) [string]$Values[$m.Groups[1].Value] }) }
        if ($t -eq '{id}') { @($Values.ids) }
        # {id} inside a token (node@{id}) gives one argument per id.
        elseif ($t.Contains('{id}')) { foreach ($i in @($Values.ids)) { & $fill $t.Replace('{id}', $i) } }
        else { & $fill $t }
    })
}

function Invoke-DFManagerCommand {
    <#
    .SYNOPSIS
        Runs one package-manager command and returns its exit code and output. The only place DotForge runs a manager. It refuses while tools are adopted.
    .DESCRIPTION
        Serves every operation (install, update, remove, list, outdated). An
        argv runs as a native command; a function (Install-PSResource,
        Update-PSResource) is called with -Arguments splatted. -Elevation, from
        Get-DFElevationMethod, says how to get administrator rights: an
        elevator (gsudo) or Windows' sudo, or a separate administrator window
        (Invoke-DFNativeCommand). Inside Invoke-DFLocalOnly it throws, whatever
        the operation. Tests mock this function.
    .PARAMETER Operation
        install, update, remove, list or outdated (for messages).
    .PARAMETER Manager
        The manager's tool record (for messages).
    .PARAMETER Argv
        The command line, already expanded.
    .PARAMETER Function
        A PowerShell command to call instead of an argv. One that outputs
        { DFSkipped = <why> } is reported as skipped (ExitCode -1), not done.
    .PARAMETER Arguments
        Parameters for -Function.
    .PARAMETER Elevation
        From Get-DFElevationMethod; omit (or $null) when the command doesn't need administrator rights.
    .PARAMETER Environment
        Variables the command sees while it runs (Get-DFInstallEnvironment).
        One set outside DotForge is kept; one unset or still holding what
        DotForge wrote (Get-DFEnvState) is set. Afterwards each goes back to
        its previous value, even when the command throws, unless the command
        changed it itself (scoop's in-process shim saves some to the Windows
        environment), so the session agrees with the manager. A separate
        administrator window (RunAs) starts from the saved user environment
        and doesn't get them, nor does Windows' sudo: then a warning and the
        output name the variables not passed. gsudo passes them.
    .OUTPUTS
        PSCustomObject: ExitCode, Output.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][ValidateSet('install', 'update', 'remove', 'list', 'outdated')][string]$Operation,
        [Parameter(Mandatory)][pscustomobject]$Manager,
        [string[]]$Argv = @(),
        [string]$Function,
        [hashtable]$Arguments = @{},
        [pscustomobject]$Elevation,
        [System.Collections.IDictionary]$Environment
    )
    if (Test-DFLocalOnly) { throw "nothing is installed or uninstalled while tools are adopted or released, so $($Manager.name) wasn't started" }
    $changes = @(if ($Environment) { Set-DFCommandEnvironment -Environment $Environment -Manager $Manager.name })
    try {
        if ($Function) {
            # A manager's own functions live in its Tools/<name>.manage.ps1, loaded when first needed.
            if (-not (Get-Command $Function -ErrorAction Ignore)) { Import-DFManagerOps -Manager $Manager }
            try {
                $raw = @(& $Function @Arguments -ErrorAction Stop 2>&1)
                # A function that can't do it (a tool that updates itself) answers { DFSkipped = <why> }: Skipped, not done.
                $skip = $raw | Where-Object { $_ -is [pscustomobject] -and $_.PSObject.Properties['DFSkipped'] } | Select-Object -First 1
                if ($skip) { return [pscustomobject]@{ ExitCode = -1; Output = [string]$skip.DFSkipped } }
                return [pscustomobject]@{ ExitCode = 0; Output = ($raw | Out-String) }
            } catch {
                return [pscustomobject]@{ ExitCode = 1; Output = $_.Exception.Message }
            }
        }
        # list and outdated output is parsed.
        $result = Invoke-DFNativeCommand -Name $Manager.name -Argv $Argv -Elevation $Elevation -OutputOnly:($Operation -in 'list', 'outdated')
        # Windows' sudo starts the elevated command without this process's
        # environment (checked 2026-10-25; gsudo passes it).
        if (${Elevation}?.Method -eq 'WindowsSudo' -and $Environment -and $Environment.Count) {
            $note = "DotForge's install variables were not passed through Windows' sudo: $(@($Environment.Keys) -join ', ')"
            Write-Warning "DotForge: $($Manager.name): $note. The install may use the tool's default folders; installing gsudo avoids this."
            $result.Output += "($note)"
        }
        $result
    } finally {
        Restore-DFCommandEnvironment -Changes $changes
    }
}

function Set-DFCommandEnvironment {
    <#
    .SYNOPSIS
        Sets a manager command's variables in this process, keeping any set outside DotForge, and returns what it changed.
    .PARAMETER Environment
        Variable -> value (Get-DFInstallEnvironment).
    .PARAMETER Manager
        The manager's name (for messages).
    .OUTPUTS
        PSCustomObject per variable set: Name, Previous ($null when unset), Value.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Environment, [string]$Manager)
    $written = (Get-DFEnvState).Written
    foreach ($name in @($Environment.Keys)) {
        $value = [string]$Environment[$name]
        $current = [Environment]::GetEnvironmentVariable($name)
        if ($current -ceq $value) { continue }
        # Set-DFEnv's rule: a value DotForge didn't write was set outside it.
        if ($null -ne $current -and -not ($written.ContainsKey($name) -and $written[$name] -ceq $current)) {
            Write-Verbose "DotForge: keeping $name=$current, set outside DotForge, for this $Manager command."
            continue
        }
        [Environment]::SetEnvironmentVariable($name, $value)
        [pscustomobject]@{ Name = $name; Previous = $current; Value = $value }
    }
}

function Restore-DFCommandEnvironment {
    <#
    .SYNOPSIS
        Puts back the variables Set-DFCommandEnvironment changed, except one the command itself changed since.
    .PARAMETER Changes
        Set-DFCommandEnvironment's result.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param([AllowEmptyCollection()][object[]]$Changes = @())
    foreach ($change in $Changes) {
        if ([Environment]::GetEnvironmentVariable($change.Name) -cne $change.Value) { continue }
        Set-DFProcessVariable -Name $change.Name -Value $change.Previous
    }
}

# ---- Private/Invoke-DFModulePrune.ps1
#Requires -Version 7.2

function Test-DFModuleNeed {
    <#
    .SYNOPSIS
        Whether one version of a module gives another module what it asks for: Yes, No or Maybe.
    .DESCRIPTION
        PowerShell's loader compares numbers only, so a preview counts as its
        stable release. It also calls 1.9.0 newer than 1.9, which a gallery
        doesn't. Where that difference decides, the answer is Maybe.
    .PARAMETER Need
        From ConvertTo-DFModuleNeed.
    .PARAMETER Version
        The version (ConvertTo-DFModuleVersion's text).
    .PARAMETER Written
        The version as its manifest writes it, or empty when that isn't known.
    .PARAMETER Guid
        The manifest's GUID, or empty.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Need, [Parameter(Mandatory)][string]$Version, [string]$Written, [string]$Guid)
    $numbers = ($Version -split '-', 2)[0]
    $unsure = $false
    foreach ($limit in 'Required', 'Minimum', 'Maximum') {
        if (-not $Need.$limit) { continue }
        $order = Compare-DFModuleVersion -Left $numbers -Right $Need.$limit
        if ($order -eq 0) { if ($Written -cne $Need.$limit) { $unsure = $true } }
        elseif ($limit -eq 'Required' -or ($limit -eq 'Minimum' -and $order -lt 0) -or ($limit -eq 'Maximum' -and $order -gt 0)) { return 'No' }
    }
    if ($Need.Guid) {
        $own = [guid]::Empty
        if (-not [guid]::TryParse($Guid, [ref]$own)) { $unsure = $true } elseif ("$own" -ne $Need.Guid) { return 'No' }
    }
    $unsure ? 'Maybe' : 'Yes'
}

function Get-DFNeededModuleVersion {
    <#
    .SYNOPSIS
        Which versions of a module other modules need: for each need, the newest that meets it.
    .DESCRIPTION
        Goes from the newest down and stops at the first version that surely
        meets the need; those that only might are needed too. A need that can't
        be interpreted needs every version of any module it could mean.
    .PARAMETER Name
        The module.
    .PARAMETER Version
        Its versions in one scope, newest first: objects with Version, Written and Guid (Test-DFModuleNeed).
    .PARAMETER Need
        What every installed module asks for (Get-DFModuleManifest).
    .OUTPUTS
        System.Collections.Hashtable. Version -> why it is needed.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param([Parameter(Mandatory)][string]$Name, [Parameter(Mandatory)][object[]]$Version, [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Need)
    $needed = @{}
    foreach ($one in $Need) {
        if ($one.Unclear -or $one.Any) {
            $mentioned = @(foreach ($word in $one.Unclear -split '[^\w.\-]+') { $word.Trim('.'); $word -replace '\.(psd1|psm1|ps1|dll|cdxml|exe)$' })
            if (-not $one.Any -and $Name -notin $mentioned) { continue }
            foreach ($candidate in $Version) { $needed[$candidate.Version] ??= "$($one.By) may need it: what it asks for isn't clear" }
            continue
        }
        if ($one.Name -ne $Name) { continue }
        foreach ($candidate in $Version) {
            $answer = Test-DFModuleNeed -Need $one -Version $candidate.Version -Written $candidate.Written -Guid $candidate.Guid
            if ($answer -ne 'No') { $needed[$candidate.Version] ??= "needed by $($one.By)" }
            if ($answer -eq 'Yes') { break }
        }
    }
    $needed
}

function Find-DFModuleCopy {
    <#
    .SYNOPSIS
        The folder on disk that holds one installed version: its entry in Copies, or nothing unless there is exactly one.
    .PARAMETER Installed
        The version's row (Get-DFInstalledModule).
    .PARAMETER Copy
        Get-DFModuleManifest's Copies.
    .OUTPUTS
        One of the copies, or nothing.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Installed, [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Copy)
    $numbers = ($Installed.Version -split '-', 2)[0]
    $found = @(foreach ($one in $Copy) {
        if ($one.Name -ne $Installed.Name -or $one.Scope -ne $Installed.Scope) { continue }
        # The folder's name and its manifest must agree with the gallery record, or it could be another version.
        $folderVersion = [IO.Path]::GetFileName($one.Folder)
        if (-not (Test-DFVersionNumber $one.Version) -or -not (Test-DFVersionNumber $folderVersion)) { continue }
        if ((Compare-DFModuleVersion -Left $one.Version -Right $numbers) -eq 0 -and (Compare-DFModuleVersion -Left $folderVersion -Right $numbers) -eq 0) { $one }
    })
    if ($found.Count -eq 1) { $found[0] }
}

function Test-DFModuleLoaded {
    <#
    .SYNOPSIS
        Whether this shell has loaded a version of a module, or anything from its folder.
    .PARAMETER Copy
        The version's folder (Find-DFModuleCopy).
    .PARAMETER Loaded
        Get-DFLoadedModule's result.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][pscustomobject]$Copy, [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Loaded)
    $inside = $Copy.Folder + [IO.Path]::DirectorySeparatorChar
    foreach ($module in $Loaded) {
        if ("$($module.Path)$([IO.Path]::DirectorySeparatorChar)".StartsWith($inside, [StringComparison]::OrdinalIgnoreCase)) { return $true }
        if ($module.Name -eq $Copy.Name -and (Test-DFVersionNumber $module.Version) -and (Compare-DFModuleVersion -Left $module.Version -Right $Copy.Version) -eq 0) { return $true }
    }
    $false
}

function Get-DFModuleKeepReason {
    <#
    .SYNOPSIS
        DotForge's own check before a removal: why an old version must stay, or nothing when it is safe to remove.
    .DESCRIPTION
        PowerShell's own check misses maximum versions, so this one reads every
        module's manifest. Anything that isn't certain is a reason to keep.
    .PARAMETER Old
        The version's row (Get-DFInstalledModule).
    .PARAMETER Installed
        Every version of that module in that scope, newest first.
    .PARAMETER Planned
        With -WhatIf, the version an update would install; it counts as the newest.
    .PARAMETER Manifest
        Get-DFModuleManifest's result, read just before.
    .PARAMETER Loaded
        Get-DFLoadedModule's result.
    .OUTPUTS
        System.String, or nothing.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][pscustomobject]$Old,
        [Parameter(Mandatory)][object[]]$Installed,
        [string]$Planned,
        [Parameter(Mandatory)][pscustomobject]$Manifest,
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Loaded
    )
    if ($Manifest.Problems) {
        $more = $Manifest.Problems.Count -gt 1 ? " (and $($Manifest.Problems.Count - 1) more)" : ''
        return "can't tell what other modules need: $($Manifest.Problems[0])$more"
    }
    if ([WildcardPattern]::ContainsWildcardCharacters($Old.Name)) { return 'its name could match other modules' }
    $numbers = ($Old.Version -split '-', 2)[0]
    if (@($Installed | Where-Object { (Compare-DFModuleVersion -Left ($_.Version -split '-', 2)[0] -Right $numbers) -eq 0 }).Count -ne 1) { return 'it is listed more than once' }

    $versions = @(foreach ($row in $Installed) {
        $copy = Find-DFModuleCopy -Installed $row -Copy $Manifest.Copies
        [pscustomobject]@{ Version = $row.Version; Written = $copy ? $copy.Version : ''; Guid = $copy ? $copy.Guid : ''; Copy = $copy }
    })
    if (-not $Planned -and -not $versions[0].Copy) { return "couldn't confirm that $($versions[0].Version) is complete: its manifest isn't where it should be" }
    $oldCopy = ($versions | Where-Object Version -eq $Old.Version).Copy
    if (-not $oldCopy) { return "its manifest isn't where it should be" }
    if ($oldCopy.Obstacle) { return $oldCopy.Obstacle }
    if (Test-DFModuleLoaded -Copy $oldCopy -Loaded $Loaded) { return 'loaded in this shell' }

    # The planned version's manifest can't be read yet; assume it is the same module.
    if ($Planned) { $versions = @([pscustomobject]@{ Version = $Planned; Written = ''; Guid = $versions[0].Guid }) + $versions }
    (Get-DFNeededModuleVersion -Name $Old.Name -Version $versions -Need $Manifest.Needs)[$Old.Version]
}

function Get-DFUnreadToolRecord {
    <#
    .SYNOPSIS
        Names the tool records that couldn't be loaded: one of them could make a module DotForge-managed.
    .PARAMETER ToolDb
        The records that were loaded (Import-DFToolDb).
    .PARAMETER ToolsPath
        DotForge's own records. Default: the module's Tools folder.
    .PARAMETER UserToolsPath
        The user's records. Default: Get-DFUserToolsPath.
    .OUTPUTS
        System.String[].
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param([Parameter(Mandatory)][hashtable]$ToolDb, [string]$ToolsPath = (Join-Path $PSScriptRoot '../Tools'), [string]$UserToolsPath = (Get-DFUserToolsPath))
    foreach ($folder in $ToolsPath, $UserToolsPath) {
        if (-not $folder -or -not (Test-Path -LiteralPath $folder -PathType Container)) { continue }
        foreach ($file in Get-ChildItem -LiteralPath $folder -Filter '*.json' -File) {
            $record = $ToolDb[$file.BaseName]
            # A user record that couldn't be loaded leaves the shipped one of that name in its place.
            if (-not $record -or ($folder -eq $UserToolsPath -and $record.source -ne 'user')) { $file.BaseName }
        }
    }
}

function Get-DFPruneDoubt {
    <#
    .SYNOPSIS
        Why nothing may be removed in this run at all, or nothing.
    .PARAMETER ToolDb
        The loaded tool records (Import-DFToolDb).
    .PARAMETER ReadProblem
        The warnings from reading the installed modules (Get-DFInstalledModule).
    .OUTPUTS
        System.String, or nothing.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][hashtable]$ToolDb, [AllowEmptyCollection()][string[]]$ReadProblem = @())
    $unread = @(Get-DFUnreadToolRecord -ToolDb $ToolDb)
    if ($unread) { return "can't tell which modules DotForge manages: the tool record $($unread -join ', ') couldn't be loaded" }
    foreach ($problem in $ReadProblem) { if ($problem -match "couldn't read the \w+ modules") { return $problem -replace '^DotForge: ' } }
}

function Get-DFModuleVersionKey {
    <#
    .SYNOPSIS
        A text that identifies each installed version: "name|scope|version".
    .PARAMETER Installed
        Rows from Get-DFInstalledModule.
    .OUTPUTS
        System.String per row.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Installed)
    foreach ($row in $Installed) { "$($row.Name)|$($row.Scope)|$($row.Version)" }
}

function Get-DFPruneBlock {
    <#
    .SYNOPSIS
        Why no version of a module may be removed after what happened to it, or nothing.
    .PARAMETER Result
        The module's result so far, or $null when -WhatIf only previewed its update.
    .PARAMETER Newest
        Its newest installed version now.
    .PARAMETER Doubt
        A reason that holds for every module in this run (Get-DFPruneDoubt).
    .PARAMETER Unconfirmed
        What a failed update installed (Get-DFModuleVersionKey).
    .OUTPUTS
        System.String, or nothing.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([AllowNull()][pscustomobject]$Result, [Parameter(Mandatory)][pscustomobject]$Newest, [string]$Doubt, [string[]]$Unconfirmed = @())
    if ($Result -and $Result.Result -eq 'Skipped') { return $Result.Detail }
    if ($Result -and $Result.Result -eq 'Failed') { return "its update failed or couldn't be confirmed" }
    if ($Doubt) { return $Doubt }
    if ((Get-DFModuleVersionKey -Installed $Newest) -in $Unconfirmed) { return "$($Newest.Version) came with another module's update, which failed" }
    if ($Result -and $Result.Version -ne $Newest.Version) { return "its newest version changed to $($Newest.Version) while other modules were updated" }
}

function Remove-DFModuleVersion {
    <#
    .SYNOPSIS
        Removes one version of a module from one scope, then reads the installed versions again to see what happened.
    .DESCRIPTION
        Uninstall-PSResource can report an error after deleting everything, and
        can delete part of a folder before a file in use stops it, so its answer
        alone is never enough. Its own check of what other modules need stays
        on, even where one of the user's defaults turns it off.
    .PARAMETER Old
        The version's row (Get-DFInstalledModule).
    .PARAMETER Newest
        The newest version, which must still be there afterwards.
    .PARAMETER Folder
        The folder that holds the version.
    .OUTPUTS
        PSCustomObject: Removed, Confirmed ($false when the installed versions couldn't be read), Reason (why it isn't removed), Note
        (an error reported although it is gone), Installed (that scope's versions now).
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Its caller asks.')]
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)][pscustomobject]$Old, [Parameter(Mandatory)][string]$Newest, [Parameter(Mandatory)][string]$Folder)
    $countFiles = { try { [IO.Directory]::GetFiles($Folder, '*', [IO.SearchOption]::AllDirectories).Count } catch { -1 } }
    $filesBefore = & $countFiles
    $arguments = @{ Name = $Old.Name; Version = $Old.Version; Scope = $Old.Scope; SkipDependencyCheck = $false; Prerelease = $false; Confirm = $false }
    $outcome = Invoke-DFManagerCommand -Operation remove -Manager ([pscustomobject]@{ name = 'PSResourceGet' }) -Function 'Microsoft.PowerShell.PSResourceGet\Uninstall-PSResource' -Arguments $arguments
    $problem = if ($outcome.ExitCode -ne 0) { Format-DFManagerFailure -Tool $Old.Name -Manager 'PSResourceGet' -Output $outcome.Output } else { '' }

    $readProblems = @()
    $after = @(Get-DFInstalledModule -Scope $Old.Scope -WarningVariable readProblems -WarningAction SilentlyContinue)
    $here = @(foreach ($row in $after) { if ($row.Name -eq $Old.Name) { $row.Version } })
    $result = [pscustomobject]@{ Removed = $false; Confirmed = $Newest -in $here; Reason = ''; Note = ''; Installed = $after }
    $folderLeft = [IO.Directory]::Exists($Folder)
    if (-not $result.Confirmed) {
        $why = @("couldn't confirm whether it was removed"; $problem; foreach ($one in $readProblems) { "$one" })
        $result.Reason = @($why | Where-Object { $_ }) -join '; '
    } elseif ($Old.Version -in $here -or $folderLeft) {
        $reported = $problem ? $problem : 'PowerShell reported no error, but it is still there'
        $isPartial = $Old.Version -notin $here -or (& $countFiles) -ne $filesBefore
        $result.Reason = $isPartial ? "only partly removed, so it may not work; what is left is in ${Folder}: $reported" : "couldn't be removed: $reported"
    } else {
        $result.Removed = $true
        $result.Note = $problem
    }
    $result
}

function Format-DFPruneDetail {
    <#
    .SYNOPSIS
        A result's Detail with what was removed and kept added: the table shows only Detail.
    .PARAMETER Result
        A DotForge.ModuleResult with Removed and Kept filled in.
    .PARAMETER Note
        Problems to add.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Result, [string[]]$Note = @())
    $byReason = [ordered]@{}
    foreach ($one in $Result.Kept) { $byReason[$one.Reason] = @(@($byReason[$one.Reason]) + $one.Version | Where-Object { $_ }) }
    $parts = @(
        $Result.Detail
        if ($Result.Removed) { "removed $($Result.Removed -join ', ')" }
        foreach ($reason in $byReason.Keys) {
            # A skipped module's Detail already is the reason.
            $because = $reason -ceq $Result.Detail ? '' : " ($reason)"
            "kept $($byReason[$reason] -join ', ')$because"
        }
        $Note
    )
    @($parts | Where-Object { $_ }) -join '; '
}

function Invoke-DFModulePrune {
    <#
    .SYNOPSIS
        Removes a module's old versions in one scope, one at a time, and adds what was removed and kept to its result.
    .PARAMETER Row
        The module's row (Get-DFModuleUpdate).
    .PARAMETER Result
        Its DotForge.ModuleResult so far, or $null when -WhatIf only previewed its update.
    .PARAMETER Installed
        Every installed version of every module, both scopes, as last read (Get-DFInstalledModule).
    .PARAMETER Doubt
        A reason not to remove anything in this run (Get-DFPruneDoubt).
    .PARAMETER Unconfirmed
        What a failed update installed (Get-DFModuleVersionKey).
    .PARAMETER Cmdlet
        Update-DFModule's $PSCmdlet: its ShouldProcess asks before each removal. Any type, so a test can answer.
    .OUTPUTS
        PSCustomObject: Result ($null when -WhatIf previewed a change), Installed (as -Installed, brought up to date).
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][pscustomobject]$Row,
        [AllowNull()][pscustomobject]$Result,
        [Parameter(Mandatory)][object[]]$Installed,
        [string]$Doubt,
        [string[]]$Unconfirmed = @(),
        [Parameter(Mandatory)][object]$Cmdlet
    )
    $newestFirst = [System.Collections.Generic.List[object]]::new()
    foreach ($one in $Installed | Where-Object { $_.Name -eq $Row.Module -and $_.Scope -eq $Row.Scope }) {
        $at = 0
        while ($at -lt $newestFirst.Count -and (Compare-DFModuleVersion -Left $newestFirst[$at].Version -Right $one.Version) -gt 0) { $at++ }
        $newestFirst.Insert($at, $one)
    }
    if (-not $newestFirst.Count) { return [pscustomobject]@{ Result = $Result; Installed = $Installed } }
    # Without a result, -WhatIf previewed the update: the version it would install becomes the newest.
    $planned = $Result ? '' : $Row.Available
    $newest = $planned ? $planned : $newestFirst[0].Version
    $oldestFirst = @($newestFirst | Where-Object { (Compare-DFModuleVersion -Left $_.Version -Right $newest) -lt 0 })
    [array]::Reverse($oldestFirst)

    $block = Get-DFPruneBlock -Result $Result -Newest $newestFirst[0] -Doubt $Doubt -Unconfirmed $Unconfirmed
    $removed = [System.Collections.Generic.List[string]]::new()
    $kept = [System.Collections.Generic.List[object]]::new()
    $notes = [System.Collections.Generic.List[string]]::new()
    $isPreview = -not $Result
    $manifest = $null
    foreach ($old in $oldestFirst) {
        $reason = $block
        if (-not $reason) {
            # Read again after each removal, so every one is checked against what is there now.
            if (-not $manifest) { $manifest = Get-DFModuleManifest }
            $reason = Get-DFModuleKeepReason -Old $old -Installed $newestFirst.ToArray() -Planned $planned -Manifest $manifest -Loaded @(Get-DFLoadedModule)
        }
        if (-not $reason -and -not $Cmdlet.ShouldProcess("$($old.Name) $($old.Version) ($($old.Scope))", 'Remove old version')) {
            if ($WhatIfPreference) { $isPreview = $true; continue }
            $reason = 'you chose to keep it'
        }
        if (-not $reason) {
            $removal = Remove-DFModuleVersion -Old $old -Newest $newest -Folder (Find-DFModuleCopy -Installed $old -Copy $manifest.Copies).Folder
            $manifest = $null
            $reason = $removal.Reason
            if ($removal.Confirmed) { $Installed = @($Installed | Where-Object Scope -ne $old.Scope) + $removal.Installed }
            else { $block = "an earlier removal couldn't be confirmed" }
            if ($removal.Removed) { $removed.Add($old.Version); $null = $newestFirst.RemoveAll({ param($one) $one.Version -eq $old.Version }) }
            if ($removal.Note) { $notes.Add("$($old.Version) is gone, but $($removal.Note)") }
        }
        if ($reason) { $kept.Add([pscustomobject]@{ Version = $old.Version; Reason = $reason }) }
    }
    if ($isPreview) {
        foreach ($one in $kept) { Write-Verbose "DotForge: $($Row.Module) $($one.Version) ($($Row.Scope)) would be kept: $($one.Reason)" }
        return [pscustomobject]@{ Result = $null; Installed = $Installed }
    }
    $Result.Removed = $removed.ToArray()
    $Result.Kept = $kept.ToArray()
    $Result.Detail = Format-DFPruneDetail -Result $Result -Note $notes.ToArray()
    [pscustomobject]@{ Result = $Result; Installed = $Installed }
}

# ---- Private/Invoke-DFModuleUpdate.ps1
#Requires -Version 7.2

function New-DFModuleResult {
    <#
    .SYNOPSIS
        Creates one DotForge.ModuleResult: what Update-DFModule did with one module in one scope.
    .PARAMETER Row
        The module's row (Get-DFModuleUpdate).
    .PARAMETER Result
        Updated, UpToDate, Failed or Skipped.
    .PARAMETER Version
        The newest installed version now. Default: the row's.
    .PARAMETER Detail
        What changed, or why nothing did.
    .OUTPUTS
        DotForge.ModuleResult. Invoke-DFModulePrune fills in Removed (versions) and Kept (objects with Version and Reason).
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Only builds an object.')]
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][pscustomobject]$Row,
        [Parameter(Mandatory)][ValidateSet('Updated', 'UpToDate', 'Failed', 'Skipped')][string]$Result,
        [string]$Version = $Row.Installed,
        [string]$Detail
    )
    $moduleResult = [pscustomobject]@{
        PSTypeName = 'DotForge.ModuleResult'
        Module     = $Row.Module
        Scope      = $Row.Scope
        Result     = $Result
        Version    = $Version
        Removed    = [string[]]@()
        Kept       = @()
        Detail     = $Detail
    }
    # Four default columns, so it shows as a table. Detail names the versions, so Version can be left out.
    $display = [System.Management.Automation.PSPropertySet]::new('DefaultDisplayPropertySet', [string[]]@('Module', 'Scope', 'Result', 'Detail'))
    $moduleResult.PSObject.Members.Add([System.Management.Automation.PSMemberSet]::new('PSStandardMembers', [System.Management.Automation.PSMemberInfo[]]@($display)))
    $moduleResult
}

function Get-DFModuleSkipReason {
    <#
    .SYNOPSIS
        Why Update-DFModule must leave a module alone, or nothing when it may be updated.
    .PARAMETER Row
        The module's row (Get-DFModuleUpdate).
    .PARAMETER Elevated
        Whether this shell has administrator rights (Test-DFElevated).
    .OUTPUTS
        System.String, or nothing.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Row, [Parameter(Mandatory)][bool]$Elevated)
    if ($Row.State -eq 'Managed') { return $Row.Update }
    if ($Row.Scope -eq 'AllUsers' -and -not $Elevated) { return "installed for all users, so it needs an administrator shell (update: $($Row.Update))" }
    if ($Row.State -eq 'Unknown') {
        if (-not $Row.Repository) { return "available version unknown: PowerShell didn't record which gallery it came from" }
        return "available version unknown: no stable release found in $($Row.Repository), or it can't be reached (-Verbose shows why)"
    }
}

function Get-DFManagedModuleChange {
    <#
    .SYNOPSIS
        Describes the DotForge-managed modules an update installed as dependencies: text for its Detail, or nothing.
    .PARAMETER Before
        Installed versions in the update's scope before it (Get-DFInstalledModule).
    .PARAMETER After
        The same, read again afterwards. A version in both is no change, even if PowerShell reinstalled it.
    .PARAMETER Managed
        The DotForge-managed modules (Get-DFManagedModule).
    .OUTPUTS
        System.String, or nothing.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Before,
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$After,
        [Parameter(Mandatory)][hashtable]$Managed
    )
    $known = @($Before | ForEach-Object { "$($_.Name)|$($_.Version)" })
    $changed = @($After | Where-Object { $Managed.ContainsKey($_.Name) -and "$($_.Name)|$($_.Version)" -notin $known } | ForEach-Object { "$($_.Name) $($_.Version)" })
    if ($changed) { "also installed $($changed -join ', '), managed by DotForge" }
}

function Invoke-DFModuleUpdate {
    <#
    .SYNOPSIS
        Updates one module in one scope to an exact version, then reads the installed versions again to see what happened.
    .DESCRIPTION
        Update-PSResource can report success and install nothing, and can
        report an error after installing, so its answer alone is never enough.
        Updated needs both: no error, and the version there. The version, the
        repository and the scope are always named. Without a version,
        PowerShell offers previews once one is installed; without a scope, it
        updates your own copy.
    .PARAMETER Row
        An Outdated row (Get-DFModuleUpdate).
    .PARAMETER Installed
        Every installed version of every module, both scopes, as last read (Get-DFInstalledModule).
    .PARAMETER Managed
        The DotForge-managed modules (Get-DFManagedModule).
    .OUTPUTS
        PSCustomObject: Result (DotForge.ModuleResult), Installed (as -Installed, brought up to date).
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)][pscustomobject]$Row, [Parameter(Mandatory)][object[]]$Installed, [Parameter(Mandatory)][hashtable]$Managed)
    $change = "$($Row.Installed) -> $($Row.Available)"
    $before = @($Installed | Where-Object Scope -eq $Row.Scope)
    $current = Select-DFNewestModuleVersion -InputObject @($before | Where-Object Name -eq $Row.Module)
    if ((Compare-DFModuleVersion -Left $current.Version -Right $Row.Available) -ge 0) {
        $result = New-DFModuleResult -Row $Row -Result Updated -Version $current.Version -Detail "$change, with a module that needs it"
        return [pscustomobject]@{ Result = $result; Installed = $Installed }
    }

    # TrustRepository covers this call only. Update-DFModule has already asked, so PowerShell's command doesn't ask again.
    $arguments = @{ Name = $Row.Module; Version = $Row.Available; Scope = $Row.Scope; Repository = $Row.Repository; TrustRepository = $true; Confirm = $false }
    $outcome = Invoke-DFManagerCommand -Operation update -Manager ([pscustomobject]@{ name = 'PSResourceGet' }) -Function 'Microsoft.PowerShell.PSResourceGet\Update-PSResource' -Arguments $arguments
    $problem = if ($outcome.ExitCode -ne 0) { Format-DFManagerFailure -Tool $Row.Module -Manager 'PSResourceGet' -Output $outcome.Output }

    # Warnings are kept for the Detail: one about an unrelated module would otherwise repeat after every update.
    $readProblems = @()
    $after = @(Get-DFInstalledModule -Scope $Row.Scope -WarningVariable readProblems -WarningAction SilentlyContinue)
    $copies = @($after | Where-Object Name -eq $Row.Module)
    if (-not $copies) {
        $reasons = @($problem; "couldn't confirm that $($Row.Available) is installed"; $readProblems | ForEach-Object { "$_" }) | Where-Object { $_ }
        return [pscustomobject]@{ Result = (New-DFModuleResult -Row $Row -Result Failed -Detail ($reasons -join '; ')); Installed = $Installed }
    }

    $newest = (Select-DFNewestModuleVersion -InputObject $copies).Version
    $isThere = (Compare-DFModuleVersion -Left $newest -Right $Row.Available) -ge 0
    $result, $detail = if ($isThere -and -not $problem) { 'Updated', $change }
    elseif ($isThere) { 'Failed', "$newest is installed, but may be incomplete: $problem" }
    elseif ($problem) { 'Failed', $problem }
    else { 'Failed', "PowerShell reported no error, but $($Row.Available) is not installed (still $newest)" }
    $detail = @($detail; Get-DFManagedModuleChange -Before $before -After $after -Managed $Managed) -join '; '
    [pscustomobject]@{
        Result    = New-DFModuleResult -Row $Row -Result $result -Version $newest -Detail $detail
        Installed = @($Installed | Where-Object Scope -ne $Row.Scope) + $after
    }
}

# ---- Private/Invoke-DFNativeCommand.ps1
#Requires -Version 7.2

function Invoke-DFNativeCommand {
    <#
    .SYNOPSIS
        Runs one command line, as administrator when asked, and returns its exit code and output.
    .DESCRIPTION
        For a program that changes settings of this PC (a Windows service, the
        commands of Microsoft's coreutils). A package manager runs only
        through Invoke-DFManagerCommand, which uses this and can refuse.
        -Elevation, from Get-DFElevationMethod, says how to get administrator
        rights: an elevator (gsudo) or Windows' sudo runs the command line in
        this console; RunAs opens a separate administrator window, whose
        output can't be read, so only its exit code comes back; Unavailable
        runs nothing and says why. Tests mock this function.
    .PARAMETER Name
        The tool it's for (for messages).
    .PARAMETER Argv
        The program and its arguments.
    .PARAMETER Elevation
        From Get-DFElevationMethod; omit (or $null) when it doesn't need administrator rights.
    .PARAMETER OutputOnly
        Leave errors and warnings out of Output: it's going to be parsed.
    .OUTPUTS
        PSCustomObject: ExitCode, Output.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)][string]$Name, [Parameter(Mandatory)][string[]]$Argv, [AllowNull()][pscustomobject]$Elevation, [switch]$OutputOnly)
    $method = if ($Elevation) { $Elevation.Method } else { 'None' }
    if ($method -eq 'Unavailable') {
        return [pscustomobject]@{ ExitCode = 1; Output = "$Name needs administrator rights: $($Elevation.Detail)" }
    }
    if ($method -eq 'RunAs') {
        # Start-Process joins -ArgumentList with spaces, so quote what would split.
        $quoted = @($Argv | Select-Object -Skip 1 | ForEach-Object { if ($_ -match '[\s"]') { '"' + ($_ -replace '"', '\"') + '"' } else { $_ } })
        try {
            $process = Start-Process -FilePath $Argv[0] -ArgumentList $quoted -Verb RunAs -Wait -PassThru -ErrorAction Stop
        } catch {
            # A declined UAC prompt is Win32 error 1223 (ERROR_CANCELLED), usually wrapped by Start-Process.
            $win32 = @($_.Exception, $_.Exception.InnerException) | Where-Object { $_ -is [System.ComponentModel.Win32Exception] } | Select-Object -First 1
            $code = if ($win32) { $win32.NativeErrorCode } else { 1 }
            return [pscustomobject]@{ ExitCode = $code; Output = "the administrator prompt was declined or failed: $($_.Exception.Message)" }
        }
        return [pscustomobject]@{ ExitCode = $process.ExitCode; Output = "ran in a separate administrator window (exit code $($process.ExitCode))" }
    }
    $program, $rest = if ($method -in 'Elevator', 'WindowsSudo') { $Elevation.Executable, $Argv } else { $Argv[0], @($Argv | Select-Object -Skip 1) }
    # A manager can resolve to a .ps1 shim (scoop.ps1) that runs in-process and
    # never sets an exit code: don't read a stale one from an earlier command.
    $global:LASTEXITCODE = 0
    # *>&1, not 2>&1: an in-process .ps1 shim also writes to the host and the
    # warning stream (scoop's "Installed apps:"), which would print mid-command.
    $items = & $program @rest *>&1
    # pip's "[notice] A new release of pip is available" would break its JSON.
    if ($OutputOnly) { $items = $items | Where-Object { $_ -isnot [System.Management.Automation.ErrorRecord] -and $_ -isnot [System.Management.Automation.WarningRecord] } }
    $output = $items | Out-String
    [pscustomobject]@{ ExitCode = $LASTEXITCODE; Output = $output }
}

# ---- Private/Invoke-DFPackageManagerPicker.ps1
#Requires -Version 7.2

function Invoke-DFPackageManagerPicker {
    <#
    .SYNOPSIS
        Shared fzf-picker wiring for the scoop/winget/choco package-manager
        sidecars: delimiter, first-field display, preview debounce prefix,
        preview window, tab-split parse, and the --expect/--bind pass-through.
    .DESCRIPTION
        Each package-manager sidecar (Tools/scoop.ps1, Tools/winget.ps1,
        Tools/choco.ps1) builds its own item list and its own post-selection
        action (install/uninstall/update via that package manager's own
        module or CLI) -- those stay in each sidecar, since they are
        genuinely different per tool. This helper only collapses the part
        that was byte-for-byte identical across all nine pickers: the
        Invoke-DFPicker wiring call itself.
    .PARAMETER ListItems
        Scriptblock producing the picker's display lines (tab-delimited:
        display text first, the parsed key second).
    .PARAMETER PreviewCommand
        The package manager's own preview command (e.g. 'scoop info {2}').
        The 'ping -n 2 127.0.0.1 >nul &' debounce prefix -- which stops fast
        scrolling from spawning a preview process per skipped item -- is
        added here once, instead of at each of the nine call sites.
    .PARAMETER Header
        Header text shown at the top of the fzf window.
    .PARAMETER ExpectKey
        fzf --expect key name (e.g. 'alt-r', 'alt-c', 'alt-a').
    .PARAMETER Bind
        fzf --bind spec for the in-place execute() key. Omit for update
        pickers, which have no in-place bind.
    .PARAMETER Multi
        Pass -Multi through to Invoke-DFPicker (update pickers only).
    .OUTPUTS
        [pscustomobject]@{ Key; Selected } -- see Invoke-DFPicker's -Expect
        behavior, which every package-manager picker relies on.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][scriptblock]$ListItems,
        [Parameter(Mandatory)][string]$PreviewCommand,
        [Parameter(Mandatory)][string]$Header,
        [Parameter(Mandatory)][string]$ExpectKey,
        [string]$Bind,
        [switch]$Multi
    )

    # Splatted conditionally rather than always passing -Bind $Bind: explicitly
    # binding a $null scalar to Invoke-DFPicker's [string[]]$Bind parameter gets
    # coerced into a one-element array containing $null (not a true empty/null
    # collection), so its `foreach ($b in $Bind)` would iterate once and emit a
    # bare, argument-less --bind. Omitting the key entirely avoids that.
    $pickerArgs = @{
        List          = $ListItems
        Delimiter     = "`t"
        WithNth       = '1'
        Multi         = $Multi
        Preview       = "ping -n 2 127.0.0.1 >nul & $PreviewCommand"
        PreviewWindow = 'right:60%'
        Header        = $Header
        Parse         = { ($_ -split "`t")[1] }
        Expect        = $ExpectKey
    }
    if ($Bind) { $pickerArgs['Bind'] = $Bind }

    Invoke-DFPicker @pickerArgs
}

# Each package-manager companion (Tools/winget.ps1, scoop.ps1, choco.ps1)
# registers a spec here; its three pickers then call Invoke-DFPackageManagerAction.
if (-not (Get-Variable -Name DFPackageManagerSpecs -Scope Script -ErrorAction Ignore)) { $script:DFPackageManagerSpecs = @{} }

function Invoke-DFPackageManagerAction {
    <#
    .SYNOPSIS
        Runs one package-manager picker (search and install, uninstall, or update) from that manager's spec.
    .DESCRIPTION
        The control flow every package-manager picker shares: check the
        manager's dependency, build the list, show the picker, then act on the
        pressed key. Everything that differs between managers (which commands
        list and act, how a line is formatted, the command strings, the wording)
        comes from the spec the companion registered in $script:DFPackageManagerSpecs:

            Name              'winget'
            Require           { $true if usable; warns itself otherwise }
            SearchPrompt      prompt when -Query is empty
            Preview           fzf preview command, {2} is the id
            Search            { param($Query) lines 'display<TAB>id' }
            Installed         { param($Source) lines for installed packages }
            Outdated          { lines for packages with an update }
            InstallCommand    install command, {0} is the id
            UninstallCommand  uninstall command, {0} is the id
            InPlace           { param($command) the command for fzf's execute() keys }
            Install, Uninstall, Update   { param($Id) do it }
            UpdateAll         { update everything }
            UpdateWord        'upgrade' or 'update' (header text)
            UpdatingWord      'Upgrading' or 'Updating' (progress text)
            AllMessage        progress text for update-all

        An update can break what DotForge set up, so the tools are looked at
        right before and right after, once per picker, and repaired
        (Setup/DFSetupRepair.ps1).
    .PARAMETER Manager
        The spec name, e.g. 'winget'.
    .PARAMETER Action
        Install (search, then return or run the install command), Uninstall, or Update.
    .PARAMETER Query
        Search terms for Install; prompted for when empty.
    .PARAMETER Source
        Passed to the spec's Installed list (winget filters by it).
    .OUTPUTS
        System.String: the install or uninstall command, when the key asks for
        the command instead of running it. Otherwise none.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Manager,
        [Parameter(Mandatory)][ValidateSet('Install', 'Uninstall', 'Update')][string]$Action,
        [string]$Query = '',
        [string]$Source = ''
    )
    $spec = $script:DFPackageManagerSpecs[$Manager]
    if (-not (& $spec.Require)) { return }
    $name = $spec.Name
    $inPlace = { param($template) & $spec.InPlace ($template -f '{2}') }

    switch ($Action) {
        'Install' {
            if (-not $Query) { $Query = Read-Host $spec.SearchPrompt }
            # Resolved here, then closed over as plain data, so the picker's scope
            # doesn't need $Query.
            $items = @(& $spec.Search $Query)
            $sel = Invoke-DFPackageManagerPicker -ListItems { $items }.GetNewClosure() -PreviewCommand $spec.Preview `
                -Header "$name search  [Enter=command | Alt-R=install | Alt-I=install in place]" `
                -ExpectKey 'alt-r' -Bind "alt-i:execute($(& $inPlace $spec.InstallCommand))"
            if (-not $sel) { return }
            $id = @($sel.Selected)[0]
            if (-not $id) { return }   # only the in-place Alt-I bind ran; nothing chosen on exit
            if ($sel.Key -eq 'alt-r') {
                Write-Host "⚙  Installing $id…" -ForegroundColor Cyan
                & $spec.Install $id
            } else {
                $spec.InstallCommand -f $id   # Enter: the command, to review or run
            }
        }
        'Uninstall' {
            $items = @(& $spec.Installed $Source)
            $sel = Invoke-DFPackageManagerPicker -ListItems { $items }.GetNewClosure() -PreviewCommand $spec.Preview `
                -Header "$name uninstall  [Enter=uninstall | Alt-X=uninstall in place | Alt-C=command]" `
                -ExpectKey 'alt-c' -Bind "alt-x:execute($(& $inPlace $spec.UninstallCommand))"
            if (-not $sel) { return }
            $id = @($sel.Selected)[0]
            if (-not $id) { return }
            if ($sel.Key -eq 'alt-c') {
                $spec.UninstallCommand -f $id
            } else {
                Write-Host "⚙  Uninstalling $id…" -ForegroundColor DarkYellow
                & $spec.Uninstall $id
            }
        }
        'Update' {
            $items = @(& $spec.Outdated)
            $word = $spec.UpdateWord
            $sel = Invoke-DFPackageManagerPicker -ListItems { $items }.GetNewClosure() -PreviewCommand $spec.Preview `
                -Header "$name $word  [Tab=mark | Enter=$word marked | Alt-A=$word all]" -ExpectKey 'alt-a' -Multi
            if (-not $sel) { return }
            $all = $sel.Key -eq 'alt-a'
            $ids = @($sel.Selected | Where-Object { $_ })
            if (-not $all -and -not $ids) { return }
            # Into this function's scope, like Update-DFTool: only an update pays for this code.
            foreach ($setupFile in Get-DFSetupFile) { . $setupFile }
            $check = Start-DFPickerCheck
            try {
                if ($all) {
                    Write-Host "⚙  $($spec.AllMessage)" -ForegroundColor Green
                    & $spec.UpdateAll
                    return
                }
                foreach ($id in $ids) {
                    Write-Host "⚙  $($spec.UpdatingWord) $id…" -ForegroundColor Green
                    & $spec.Update $id
                }
            } finally { if ($check) { Complete-DFUpdateCheck -Check $check } }
        }
    }
}

function Register-DFPrefillChord {
    <#
    .SYNOPSIS
        Binds a PSReadLine chord that replaces the command line with the install command a search picker returns.
    .DESCRIPTION
        Type a search term, press the chord, pick a package: the term is
        replaced by the picker's install command, ready to edit or run. Uses
        the current line as the query and does nothing on an empty line. A
        no-op when PSReadLine isn't loaded.
    .PARAMETER Chord
        The PSReadLine chord, e.g. 'Ctrl+g,w'.
    .PARAMETER Picker
        The search picker to run with -Query, e.g. 'Select-WingetPackage'.
    .PARAMETER Description
        Shown by Get-PSReadLineKeyHandler.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Chord,
        [Parameter(Mandatory)][string]$Picker,
        [Parameter(Mandatory)][string]$Description
    )
    if (-not (Get-Command Set-PSReadLineKeyHandler -ErrorAction Ignore)) { return }
    Set-PSReadLineKeyHandler -Chord $Chord -Description $Description -ScriptBlock {
        $line = $null; $cursor = $null
        [Microsoft.PowerShell.PSConsoleReadLine]::GetBufferState([ref]$line, [ref]$cursor)
        if ([string]::IsNullOrWhiteSpace($line)) { return }
        $cmd = & $Picker -Query $line
        if ($cmd -is [string] -and $cmd.Trim()) {
            [Microsoft.PowerShell.PSConsoleReadLine]::RevertLine()
            [Microsoft.PowerShell.PSConsoleReadLine]::Insert($cmd)
        }
    }.GetNewClosure()
}

# ---- Private/Invoke-DFSessionActivation.ps1
#Requires -Version 7.2

# What the current session decided, per requested tool: name -> DotForge.ToolStatus.
# $null until Start-DFSession (or Register-DFTool) first runs. Get-DFToolStatus reads it.
$script:DFSessionStatus = $null
# The session's requested tool records and role winners, for Get-DFRole.
$script:DFSessionToolDb = @{}
$script:DFSessionRoleWinners = $null
$script:DFSessionToolsPath = $null

function Invoke-DFSessionActivation {
    <#
    .SYNOPSIS
        Loads a set of requested tools that are set up, recording each one's status for the session. Sets nothing up.
    .DESCRIPTION
        The shared core of Start-DFSession and Register-DFTool -Name. For the
        given request entries (Resolve-DFRequestedTools output):
          - reads only those tool records (Import-DFToolDb -Name);
          - leaves out each tool the machine record doesn't say is set up
            (Get-DFHeldTool);
          - orders them by after and requires;
          - picks role winners among them (Get-DFRoleWinners);
          - activates each installed one through Invoke-DFToolRegistration,
            and records a failure as Failed with its message; the rest continue.
        A tool already Active in this session is not activated again, so a
        second call only adds. Each tool's status (Active, Missing, NotSetUp,
        Failed, Excluded) goes into $script:DFSessionStatus, along with the roles it
        won and the fallback detail for a missing preferred role tool.
    .PARAMETER Request
        Request entries: Name, RequestedBy, Excluded.
    .PARAMETER ToolsPath
        Tools folder. Default: the module's Tools/.
    .PARAMETER Reactivate
        Tools to activate again even if already Active (Register-DFTool -Name:
        re-applying a tool you name is the point of naming it).
    .OUTPUTS
        The tool records that are Active after this call.
    #>
    [CmdletBinding()]
    param(
        [AllowEmptyCollection()][object[]]$Request = @(),
        [string]$ToolsPath,
        [AllowEmptyCollection()][string[]]$Reactivate = @()
    )
    if (-not $script:DFSessionStatus) {
        $script:DFSessionStatus = [System.Collections.Specialized.OrderedDictionary]::new([System.StringComparer]::OrdinalIgnoreCase)
    }
    $status = $script:DFSessionStatus
    $pathArgs = if ($ToolsPath) { @{ ToolsPath = $ToolsPath } } else { @{} }
    $toolsDir = ConvertTo-DFPath $(if ($ToolsPath) { $ToolsPath } else { Join-Path $PSScriptRoot '../Tools' })

    Set-DFExcludedToolStatus -Request $Request
    $wanted = @($Request | Where-Object { -not $_.Excluded })
    $toolDb = if ($wanted) { Import-DFToolDb -Name $wanted.Name @pathArgs } else { @{} }
    $requestedBy = @{}
    foreach ($entry in $wanted) { $requestedBy[$entry.Name] = $entry.RequestedBy }

    $records = [System.Collections.Generic.List[object]]::new()
    foreach ($entry in $wanted) {
        if ($toolDb.ContainsKey($entry.Name)) { $records.Add($toolDb[$entry.Name]) }
        else { $status[$entry.Name] = New-DFToolStatus -Name $entry.Name -State Failed -RequestedBy $entry.RequestedBy -Detail 'its tool record is missing or invalid (see the warning above)' }
    }

    $requirements = Resolve-DFToolRequirements -Records $records -ToolDb $toolDb -RequestedBy $requestedBy `
        -Excluded @(Get-DFExcludedToolNames) @pathArgs
    # A tool that isn't set up, or that you told Install-DFTool to skip, stays unloaded.
    if ($null -eq (Get-DFMachineRecordState).Tools) { Write-DFMachineRecordWarning }
    $held = Get-DFHeldTool -Records $records -ToolsPath $toolsDir -Named $Reactivate
    $records = Select-DFLoadableRecord -Records $records -Held $held -RequestedBy $requestedBy
    Add-DFRecordedProgramFolder -Records $records
    $tools = @(Get-DFActivationOrder -Records $records -ToolDb $toolDb -RequirementEdges $requirements.Edges)
    $roleDb = Get-DFRoleDb
    $winners = Get-DFRoleWinners -ToolDb $toolDb -Tools $tools -RoleDb $roleDb
    # Stored before any companion runs: a companion may ask Get-DFRole who won.
    foreach ($name in $toolDb.Keys) { $script:DFSessionToolDb[$name] = $toolDb[$name] }
    $script:DFSessionRoleWinners = $winners
    Write-DFRoleNotice -RoleWinners $winners -RoleDb $roleDb
    $context = [pscustomobject]@{
        RoleWinners = $winners
        RoleDb      = $roleDb
        ToolsPath   = $toolsDir
    }

    $prewarmJob = Start-DFActivationPrewarm -Tools $tools
    try {
        foreach ($tool in $tools) {
            if ((Test-DFToolActive $tool.name) -and $tool.name -notin $Reactivate) { continue }
            # A tool that only draws icons waits for a Nerd Font; the load says why (Write-DFNerdFontNotice).
            if ($tool.nerdFont -eq 'required' -and -not (Test-DFIconsOn)) {
                $status[$tool.name] = New-DFToolStatus -Name $tool.name -State Excluded -RequestedBy $requestedBy[$tool.name] -Detail 'needs a Nerd Font (icons are off; see NerdFont)'
                continue
            }
            $blocker = @(Get-DFActivationBlocker -Tool $tool -Requirements $requirements @pathArgs)
            if ($blocker) {
                # Installed, but a tool it needs isn't active: Blocked. Not installed: Missing (Install-DFTool -Missing).
                $state = if (Test-DFToolFound -Tool $tool) { 'Blocked' } else { 'Missing' }
                $earlier = $status[$tool.name]
                # Only chosen among what this PC has, and it's gone: nobody is missing it, unless a tool that is here requires it.
                if ($state -eq 'Missing' -and $requirements.FromRecord.ContainsKey($tool.name)) { $requirements.Gone[$tool.name] = $earlier }
                $status[$tool.name] = New-DFToolStatus -Name $tool.name -State $state -RequestedBy $requestedBy[$tool.name] -Detail $blocker
                # You didn't ask for it. When that leaves a program out, the program is named, with this as the reason.
                if ($requirements.Helper.ContainsKey($tool.name)) { $status[$tool.name].Warned = $true }
                # Named by an earlier load of this session: not again, unless you ask for it by name.
                if ($state -eq 'Missing' -and $earlier -and $earlier.State -eq 'Missing' -and $tool.name -notin $Reactivate) { $status[$tool.name].Warned = $earlier.Warned }
                continue
            }
            # Not set up, and found only now: an earlier companion put it on PATH, as fnm does for node and npm.
            if ($held.ContainsKey($tool.name) -and -not (Test-DFToolActive $tool.name)) {
                Set-DFHeldToolStatus -Name $tool.name -Held $held[$tool.name] -RequestedBy $requestedBy[$tool.name]
                continue
            }
            # One tool's failure (a throwing companion, or any error under a
            # profile's $ErrorActionPreference = 'Stop') must not stop the rest.
            try {
                Set-DFToolLinkState -Name $tool.name -Links @(Get-DFRecordedLink -Name $tool.name)
                Invoke-DFToolRegistration -Tool $tool -Context $context
                $status[$tool.name] = New-DFToolStatus -Name $tool.name -State Active -RequestedBy $requestedBy[$tool.name] -Detail @(@(Get-DFEnvKeptNote -Tool $tool.name) + @(Get-DFToolNote -Tool $tool.name))
            } catch {
                $status[$tool.name] = New-DFToolStatus -Name $tool.name -State Failed -RequestedBy $requestedBy[$tool.name] -Detail $_.Exception.Message
            }
        }
    } finally {
        if ($prewarmJob) { $prewarmJob | Remove-Job -Force -ErrorAction Ignore }
    }
    Complete-DFGoneToolStatus -Tools $tools -Requirements $requirements

    # A role nothing in the session fills may name a fallback (pager: more).
    Set-DFRoleFallback -RoleDb $roleDb -RoleWinners $winners -SessionTools @($script:DFSessionToolDb.Values) | Out-Null
    Add-DFRoleOutcomeStatus -RoleWinners $winners
    # Last: your choice of who gets a name beats whatever the tools took.
    Invoke-DFCommandChoice

    Update-DFToolCheckStatus -Recorded

    # Install hints are built later, when the status is read (Add-DFInstallHint).
    $script:DFSessionToolsPath = $ToolsPath

    foreach ($tool in $tools) { if (Test-DFToolActive $tool.name) { $tool } }
}

function Add-DFRecordedProgramFolder {
    <#
    .SYNOPSIS
        Puts the program folders setup recorded on PATH, before anything asks which tools are installed.
    .DESCRIPTION
        First on PATH when another copy has to be passed over
        (xdg.folderCheck, notBeside), last when the folder only wasn't on PATH
        (programFolders). Looks at nothing on disk.
    .PARAMETER Records
        The tools being loaded.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param([AllowEmptyCollection()][object[]]$Records = @())
    $tools = (Get-DFMachineRecordState).Tools
    if (-not $tools) { return }
    foreach ($record in $Records) {
        $entry = $tools[$record.name]
        if ($entry -and $entry['programFolder'] -and $entry['state'] -in 'ready', 'needs-action') {
            Add-DFToPath -Dir $entry['programFolder'] -Prepend:($record.xdg?.folderCheck -or $record.notBeside)
        }
    }
}

function Set-DFExcludedToolStatus {
    <#
    .SYNOPSIS
        Records Excluded for each excluded request entry that isn't already Active.
    .PARAMETER Request
        Request entries: Name, RequestedBy, Excluded.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param([AllowEmptyCollection()][object[]]$Request = @())
    foreach ($entry in $Request) {
        if ($entry.Excluded -and -not (Test-DFToolActive $entry.Name)) {
            $script:DFSessionStatus[$entry.Name] = New-DFToolStatus -Name $entry.Name -State Excluded `
                -RequestedBy $entry.RequestedBy -Detail 'excluded by ExcludeTools'
        }
    }
}

function Get-DFExcludedToolNames {
    <#
    .SYNOPSIS
        Every tool name ExcludeTools excludes, with +groups expanded.
    .DESCRIPTION
        Every excluded name, not just the requested ones: a required tool can be
        excluded without having been requested.
    .PARAMETER Config
        The settings. Default: this session's.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([System.Collections.IDictionary]$Config = $script:DFSessionConfig)
    $groups = Get-DFGroupDb
    foreach ($excludeEntry in @($Config['ExcludeTools'])) {
        if ($excludeEntry) { Expand-DFGroupEntry -Entry $excludeEntry -GroupDb $groups }
    }
}

function Get-DFActivationOrder {
    <#
    .SYNOPSIS
        Orders the records for activation: by after, requires, and after: ["role:<name>"].
    .DESCRIPTION
        after: ["role:<name>"] orders a tool after every requested member of
        that role. Those edges are added to (a copy of) the requirement edges,
        and Invoke-DFTopoSort orders the records.
    .PARAMETER Records
        The records to order.
    .PARAMETER ToolDb
        Name -> record for the requested tools.
    .PARAMETER RequirementEdges
        Resolve-DFToolRequirements' Edges: tool name -> names it must come after.
    .OUTPUTS
        The records, in activation order.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][System.Collections.Generic.List[object]]$Records,
        [Parameter(Mandatory)][hashtable]$ToolDb,
        [Parameter(Mandatory)][hashtable]$RequirementEdges
    )
    $edges = @{}
    foreach ($name in $RequirementEdges.Keys) { $edges[$name] = @($RequirementEdges[$name]) }
    foreach ($record in $Records) {
        foreach ($afterEntry in @($record.after)) {
            $reference = ConvertFrom-DFToolReference -Reference $afterEntry
            if (-not $reference -or $reference.Kind -ne 'Role') { continue }
            foreach ($member in @(Get-DFRoleMember -Role $reference.Name -Tools @($ToolDb.Values) | Where-Object { $_.name -ne $record.name })) {
                $edges[$record.name] = @(@($edges[$record.name]) + $member.name | Where-Object { $_ })
            }
        }
    }
    Invoke-DFTopoSort -Tools $Records.ToArray() -ExtraEdges $edges | Where-Object { $_ }
}

function Start-DFActivationPrewarm {
    <#
    .SYNOPSIS
        Starts loading, in the background, the installed prewarm modules about to be activated.
    .PARAMETER Tools
        The ordered tool records.
    .OUTPUTS
        The prewarm job, or nothing when no module needs it.
    #>
    [CmdletBinding()]
    param([AllowEmptyCollection()][object[]]$Tools = @())
    $prewarmModules = @(foreach ($tool in $Tools) {
        if ($tool.type -eq 'module' -and $tool.prewarm -and -not (Test-DFToolActive $tool.name) -and
            -not ($tool.nerdFont -eq 'required' -and -not (Test-DFIconsOn)) -and
            (Test-DFToolFound -Tool $tool)) { $tool.executable }
    })
    if ($prewarmModules) { Start-DFModulePrewarm -ModuleNames $prewarmModules }
}

function Get-DFActivationBlocker {
    <#
    .SYNOPSIS
        Says why a tool can't be activated now, or returns nothing when nothing blocks it.
    .DESCRIPTION
        In order: a requirement Resolve-DFToolRequirements blocked (excluded, or
        no record); a required tool that didn't activate; the tool not being
        installed (with a hint naming any required role none of whose members
        is requested).
    .PARAMETER Tool
        The tool record.
    .PARAMETER Requirements
        Resolve-DFToolRequirements result.
    .PARAMETER ToolsPath
        Tools folder. Default: the module's Tools/.
    .OUTPUTS
        System.String[]: the reasons, empty when nothing blocks it.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][PSCustomObject]$Tool,
        [Parameter(Mandatory)][PSCustomObject]$Requirements,
        [string]$ToolsPath
    )
    if ($Requirements.Blocked.ContainsKey($Tool.name)) { return $Requirements.Blocked[$Tool.name] }
    # A required tool (not a role) was ordered first; if it then failed to
    # activate, neither can this one. (On a requires cycle, the tool not
    # yet reached has no status, so the cycle doesn't block itself.)
    $status = $script:DFSessionStatus
    $unmet = @(foreach ($req in @($Tool.requires)) {
        if ((ConvertFrom-DFToolReference -Reference $req).Kind -eq 'Tool' -and $status.Contains($req) -and -not (Test-DFToolActive $req)) {
            # A helper loads without what it requires when that is gone: the program may still be found with it.
            if (-not ($Requirements.Helper.ContainsKey($Tool.name) -and $Requirements.Gone.ContainsKey($req))) { $req }
        }
    })
    if ($unmet) {
        $notSetUp = @($unmet | Where-Object { $status[$_].State -eq 'NotSetUp' })
        if ($notSetUp) { return "requires $($notSetUp -join ', '), which isn't set up" }
        $waits = @($unmet | Where-Object { $status[$_].State -eq 'NeedsAdoption' })
        if ($waits) { return "requires $($waits -join ', '), which waits until you adopt another installation of it" }
        $released = @($unmet | Where-Object { $status[$_].State -eq 'Released' })
        if ($released) { return "requires $($released -join ', '), which you released. To adopt $(if ($released.Count -eq 1) { 'it' } else { 'them' }) again: $(Get-DFNextCommand -For NotSetUp -Name $released)" }
        return "requires $($unmet -join ', '), which is not available"
    }
    if (Test-DFToolFound -Tool $Tool) { return }
    $pathArgs = if ($ToolsPath) { @{ ToolsPath = $ToolsPath } } else { @{} }
    "'$($Tool.executable)' is not installed"
    $helper = @(Get-DFToolNeed -Name $Tool.name | Where-Object { -not (Test-DFToolActive $_) })
    if ($helper) { "it was installed with $($helper -join ', '), which $(if (@($helper | Where-Object { $_ -in $Requirements.Excluded })) { 'is excluded' } elseif (@($helper | Where-Object { $_ -in @(Get-DFReleasedTool) })) { 'you released' } else { "isn't loaded" })" }
    if ($Requirements.RoleHint.ContainsKey($Tool.name)) {
        Get-DFRoleRequirementHint -Role $Requirements.RoleHint[$Tool.name] @pathArgs
    }
}

function Complete-DFGoneToolStatus {
    <#
    .SYNOPSIS
        Forgets the tools that were only chosen among what this PC has and are gone, except one that keeps a tool you have from loading.
    .PARAMETER Tools
        The tool records, in the order they were handled.
    .PARAMETER Requirements
        Resolve-DFToolRequirements result, with Gone filled in: name -> the status it had before.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param([AllowEmptyCollection()][object[]]$Tools = @(), [Parameter(Mandatory)][PSCustomObject]$Requirements)
    $status = $script:DFSessionStatus
    foreach ($name in $Requirements.Gone.Keys) {
        $blocked = @($Tools | Where-Object { $name -in $_.requires -and $status[$_.name]?.State -eq 'Blocked' })
        if ($blocked) { $status[$name].Warned = [bool]$Requirements.Gone[$name]?.Warned }
        elseif ($Requirements.Gone[$name]) { $status[$name] = $Requirements.Gone[$name] }
        else { $status.Remove($name) }
    }
}

function Add-DFRoleOutcomeStatus {
    <#
    .SYNOPSIS
        Adds the role outcomes to the session status: each winner's Roles, and each missing preferred tool's stand-in.
    .PARAMETER RoleWinners
        Get-DFRoleWinners result.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][hashtable]$RoleWinners)
    $status = $script:DFSessionStatus
    foreach ($roleOutcome in $RoleWinners.Values) {
        if ($status.Contains($roleOutcome.Winner) -and $roleOutcome.Role -notin $status[$roleOutcome.Winner].Roles) {
            $status[$roleOutcome.Winner].Roles = [string[]](@($status[$roleOutcome.Winner].Roles) + $roleOutcome.Role)
        }
        if ($roleOutcome.Reason -eq 'fallback' -and $status.Contains($roleOutcome.Preferred) -and $status[$roleOutcome.Preferred].State -eq 'Missing') {
            $preferred = $status[$roleOutcome.Preferred]
            Add-DFToolStatusDetail -Status $preferred -Text "using $($roleOutcome.Winner) instead ($($roleOutcome.Role))"
            $preferred | Add-Member -NotePropertyName FallbackRole -NotePropertyValue $roleOutcome.Role -Force
            $preferred | Add-Member -NotePropertyName FallbackTool -NotePropertyValue $roleOutcome.Winner -Force
        }
    }
}

function New-DFToolStatus {
    <#
    .SYNOPSIS
        Creates one DotForge.ToolStatus record.
    .PARAMETER Name
        Tool name.
    .PARAMETER State
        Active, Missing (not installed), Blocked (installed, but a tool it
        requires isn't active), Failed, Excluded, NotSetUp (installed, but
        not set up, or its setup failed and was undone), Skipped (left alone, as
        chosen), NeedsAdoption (the installation it used was uninstalled, and
        another one is here), Released (you released it) or Inactive (this shell wasn't asked to load it).
    .PARAMETER RequestedBy
        'Tools', '+group', or what else requested it.
    .PARAMETER Detail
        Lines explaining the state (failure message, what blocks it, values kept over the tool's own). Joined with '; ' in Detail.
    .OUTPUTS
        DotForge.ToolStatus. Get-DFToolStatus fills in the facts (Installed to Loaded), Reasons, Source, Path and Installations, on a copy.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][ValidateSet('Active', 'Missing', 'Blocked', 'Failed', 'Excluded', 'NotSetUp', 'Skipped', 'NeedsAdoption', 'Released', 'Inactive')][string]$State,
        [string]$RequestedBy,
        [AllowEmptyCollection()][AllowEmptyString()][string[]]$Detail = @()
    )
    $status = [pscustomobject]@{
        PSTypeName    = 'DotForge.ToolStatus'
        Name          = $Name
        State         = $State
        Installed     = $null
        Available     = $null
        Managed       = $null
        Enabled       = $null
        Loaded        = $null
        RequestedBy   = $RequestedBy
        Reasons       = [string[]]@()
        Roles         = [string[]]@()
        Source        = ''
        Path          = ''
        Installations = [object[]]@()
        NeedsAction   = ''
        Warned        = $false   # a load's one-time line named it
        DetailItems   = [System.Collections.Generic.List[string]]::new()
    }
    foreach ($line in $Detail) { if ($line) { $status.DetailItems.Add($line) } }
    # One place renders the lines, so no producer joins strings itself (T-28).
    $status | Add-Member -MemberType ScriptProperty -Name Detail -Value { $this.DetailItems -join '; ' }
    $display = [System.Management.Automation.PSPropertySet]::new('DefaultDisplayPropertySet', [string[]]@('Name', 'State', 'RequestedBy', 'Roles', 'Detail'))
    $status | Add-Member -MemberType MemberSet -Name PSStandardMembers -Value ([System.Management.Automation.PSMemberInfo[]]@($display))
    $status
}

function Add-DFToolStatusDetail {
    <#
    .SYNOPSIS
        Appends a line to a tool status's Detail.
    .PARAMETER Status
        A DotForge.ToolStatus record.
    .PARAMETER Text
        The line; empty text is ignored.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Status, [AllowEmptyString()][string]$Text)
    if ($Text) { $Status.DetailItems.Add($Text) }
}

function Test-DFToolActive {
    <#
    .SYNOPSIS
        True when the tool is Active in this session.
    .PARAMETER Name
        Tool name.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][string]$Name)
    [bool]($script:DFSessionStatus -and $script:DFSessionStatus.Contains($Name) -and
        $script:DFSessionStatus[$Name].State -eq 'Active')
}

function Get-DFSessionTool {
    <#
    .SYNOPSIS
        The names of this shell's tools in one state, as the load left them. What a command asks that doesn't need the rest of Get-DFToolStatus.
    .PARAMETER State
        The state.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$State)
    if ($script:DFSessionStatus) { foreach ($status in $script:DFSessionStatus.Values) { if ($status.State -eq $State) { $status.Name } } }
}

function Set-DFXdgEnvironment {
    <#
    .SYNOPSIS
        Exports the five XDG folders to the session, creates them, and puts the Bin folder on PATH.
    .DESCRIPTION
        A value you set is kept (canonicalized); an unset one gets its XDG
        default from Get-DFXdgPath. Exported so other programs see them too.
        The Bin folder (~\.local\bin) is where XDG-following installers put
        programs (Claude Code's native installer), so it goes on PATH, at the
        end: it adds commands, never shadows one that already resolves.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param()
    foreach ($kind in 'Config', 'Data', 'State', 'Cache', 'Bin') {
        $path = Get-DFXdgPath $kind
        Set-Item -Path "Env:XDG_$($kind.ToUpperInvariant())_HOME" -Value $path
        # Kept in the load on purpose: programs expect these to exist, and asking costs nothing.
        if (-not [IO.Directory]::Exists($path)) { New-DFDirectory $path }
    }
    Add-DFToPath (Get-DFXdgPath Bin)
}

function Write-DFSessionNotice {
    <#
    .SYNOPSIS
        Warns, at the end of a load, about requested tools that are missing or failed, prints new setup notes, and says why icons are off.
    .DESCRIPTION
        Silent when nothing is missing. Up to five missing tools are named,
        each with the role it was preferred for and its stand-in when one is
        in use; more than five gives the count and the commands instead.
        Each is named once per session. Failed tools get their own line.
    .PARAMETER NewSetupSteps
        This DotForge also has setup steps this PC hasn't been through: with a missing tool, one line names the one command that does both.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param([switch]$NewSetupSteps)
    Write-DFSetupNoteNotice
    Write-DFNerdFontNotice
    if (-not $script:DFSessionStatus) { return }
    $all = @($script:DFSessionStatus.Values)
    $missing = @($all | Where-Object { $_.State -eq 'Missing' -and -not $_.Warned })
    $failed = @($all | Where-Object State -eq 'Failed')
    $blocked = @($all | Where-Object { $_.State -eq 'Blocked' -and -not $_.Warned })
    if ($blocked) {
        $what = if ($blocked.Count -eq 1) { "1 tool can't load until a tool it needs does" } else { "$($blocked.Count) tools can't load until tools they need do" }
        Write-Warning "DotForge: $what`: $(($blocked | ForEach-Object { "$($_.Name) ($($_.Detail))" }) -join ', ')."
    }
    if ($missing) {
        foreach ($tool in $missing) { $tool.Warned = $true }
        $n = $missing.Count
        $what = if ($n -eq 1) { "1 requested tool isn't installed" } else { "$n requested tools aren't installed" }
        if ($n -le 5) {
            $names = foreach ($m in $missing) {
                if ($m.PSObject.Properties['FallbackTool']) { "$($m.Name) ($($m.FallbackRole) — using $($m.FallbackTool))" } else { $m.Name }
            }
            Write-Warning "DotForge: $what`: $($names -join ', ')$(if ($NewSetupSteps) { '. This version also has new setup steps. Run Sync-DFTool to do both.' } else { ". Run $(Get-DFNextCommand -For Missing -Name $missing.Name -Requested) to install $(if ($n -eq 1) { 'it' } else { 'them' })." })"
        } else {
            Write-Warning "DotForge: $what. See Get-DFToolStatus -Missing$(if ($NewSetupSteps) { '. This version also has new setup steps. Run Sync-DFTool to do both.' } else { '; install them with Install-DFTool -Missing.' })"
        }
    }
    if ($failed) {
        $what = if ($failed.Count -eq 1) { '1 tool failed to load' } else { "$($failed.Count) tools failed to load" }
        Write-Warning "DotForge: $what`: $($failed.Name -join ', '). See Get-DFToolStatus -Failed."
    }
    # Register-DFTool names its own. With an unreadable record, that warning says it all.
    $notSetUp = @($all | Where-Object { $_.State -eq 'NotSetUp' -and $_.RequestedBy -ne 'Register-DFTool' -and -not $_.Warned })
    if ($notSetUp -and $null -ne (Get-DFMachineRecordState).Tools) {
        # Without a config it's what you installed by name.
        $asks = if (${script:DFConfigProblem}?.Kind -ne 'NoFile') { ' your config asks for' }
        $what = if ($notSetUp.Count -eq 1) { "1 tool$asks is installed but not set up" } else { "$($notSetUp.Count) tools$asks are installed but not set up" }
        foreach ($tool in $notSetUp) { $tool.Warned = $true }
        # Which tools, unless there are many: after updating from an older DotForge it can be all of them.
        $names = @($notSetUp | Where-Object { $_.SetupFailed -or $notSetUp.Count -le 8 } | ForEach-Object { if ($_.SetupFailed) { "$($_.Name) ($($_.SetupFailed))" } else { $_.Name } })
        # Initialize-DFTool never downloads, so it can't be the command for these.
        $download = @($notSetUp | Where-Object { Test-DFSetupMayDownload -Tool $script:DFSessionToolDb[$_.Name] } | ForEach-Object { $_.Name })
        $other = @($notSetUp | Where-Object { $_.Name -notin $download } | ForEach-Object { $_.Name })
        $ask = @{ For = 'NotSetUp'; Name = $(if ($other) { $other } else { $download }); Requested = $true; Download = -not $other }
        $lines = @(
            "DotForge: $what$(if ($names) { ": $($names -join ', ')" })."
            "  Preview: $(Get-DFNextCommand @ask -Preview)"
            "  Set up:  $(Get-DFNextCommand @ask)"
            if ($other -and $download) { "  Needs a download: $(Get-DFNextCommand -For NotSetUp -Name $download -Download)" }
        )
        Write-Warning ($lines -join [Environment]::NewLine)
    }
    $waits = @($all | Where-Object { $_.State -eq 'NeedsAdoption' -and $_.RequestedBy -ne 'Register-DFTool' -and -not $_.Warned })
    if ($waits) {
        foreach ($tool in $waits) { $tool.Warned = $true }
        $one = $waits.Count -eq 1
        $what = if ($one) { "$($waits[0].Name) isn't loaded, because the installation it used was uninstalled. To adopt the one that's here" }
            else { "$($waits.Count) tools aren't loaded, because the installations they used were uninstalled. To adopt the ones that are here" }
        Write-Warning "DotForge: $what`: $(Get-DFNextCommand -For NotSetUp -Name $waits.Name)"
    }
    Write-DFReleaseNotice -Status $all
    Write-DFGitRoleNotice
    Write-DFCommandNotice
    $unfinished = @($all | Where-Object NeedsAction)
    if ($unfinished) {
        $what = if ($unfinished.Count -eq 1) { '1 tool is loaded but needs action' } else { "$($unfinished.Count) tools are loaded but need action" }
        Write-Warning "DotForge: $what`: $(($unfinished | ForEach-Object { "$($_.Name) ($($_.NeedsAction))" }) -join ', ')."
    }
}

function Resolve-DFToolRequirements {
    <#
    .SYNOPSIS
        Expands the requested tools' requires: adds required tools, and records the ordering requirements impose.
    .DESCRIPTION
        For each record's requires entry, transitively:
          - A tool name: the tool is requested too (RequestedBy
            'requires (<tool>)') and ordered first. If it is excluded, or has
            no record, the requiring tool is blocked with that reason.
          - role:<name>: the tool is ordered after every requested member of
            the role. A member is never requested on the user's behalf: which
            version manager or runtime to use is the user's choice, made by
            listing it in Tools. With no member requested nothing is blocked
            (the runtime can come from outside DotForge, e.g. a standalone
            node on PATH); the role is recorded in RoleHint so that, if the
            tool turns out to be missing, its detail can name the role.
        And what this PC's record adds (Get-DFToolNeed, Get-DFFinishTool):
          - a tool the program is only found with (RequestedBy 'needed by
            <tool>') is requested too and ordered first. It never blocks: the
            program may be found without it.
          - a tool that finishes this one's setup and came from it loads along
            with it, in no particular order, so the two can't wait for each other.
    .PARAMETER Records
        The requested records. Required tools are appended.
    .PARAMETER ToolDb
        Name -> record for the requested tools. Additions are added here too.
    .PARAMETER RequestedBy
        Name -> RequestedBy. Additions are recorded here.
    .PARAMETER Excluded
        Names excluded by ExcludeTools.
    .PARAMETER ToolsPath
        Tools folder. Default: the module's Tools/.
    .OUTPUTS
        pscustomobject with these hashtables, and Excluded as given:
          Edges: tool name -> names it must come after (for Invoke-DFTopoSort -ExtraEdges).
          Blocked: tool name -> why it can't be activated.
          RoleHint: tool name -> the required roles none of whose members is requested.
          Helper: the tools added because of the record, with what those require -> $true.
          FromRecord: those, and the ones +manual and +managed chose, with what those require -> $true. One that is gone isn't missed.
          Gone: empty, for the activation to fill in.
        A tool that one you asked for requires is in neither list, whatever the order in Tools.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][System.Collections.Generic.List[object]]$Records,
        [Parameter(Mandatory)][hashtable]$ToolDb,
        [Parameter(Mandatory)][hashtable]$RequestedBy,
        [AllowEmptyCollection()][string[]]$Excluded = @(),
        [string]$ToolsPath
    )
    $edges = @{}
    $blocked = @{}
    $roleHint = @{}
    $helper = @{}
    $fromRecord = @{}
    foreach ($record in $Records) { if (Test-DFRecordGroup $RequestedBy[$record.name]) { $fromRecord[$record.name] = $true } }
    $pathArgs = if ($ToolsPath) { @{ ToolsPath = $ToolsPath } } else { @{} }
    $add = {
        param($Record, [string]$By)
        $ToolDb[$Record.name] = $Record
        $RequestedBy[$Record.name] = $By
        $Records.Add($Record)
        $queue.Enqueue($Record)
    }
    # Adds a tool from the record, unless it's excluded or DotForge has no record of it. Returns whether it's among the requested ones now.
    $addHelper = {
        param([string]$Name, [string]$For)
        if ($Name -in $Excluded) { return $false }
        if ($ToolDb.ContainsKey($Name)) { return $true }
        $found = Import-DFToolDb -Name $Name @pathArgs
        if (-not $found.Count) { return $false }
        $helper[$Name] = $fromRecord[$Name] = $true
        & $add @($found.Values)[0] "needed by $For"
        $true
    }
    $queue = [System.Collections.Generic.Queue[object]]::new()
    foreach ($record in $Records.ToArray()) { $queue.Enqueue($record) }
    $entries = (Get-DFMachineRecordState).Tools

    while ($queue.Count) {
        $record = $queue.Dequeue()
        foreach ($req in @($record.requires)) {
            $reference = ConvertFrom-DFToolReference -Reference $req
            if (-not $reference) { continue }
            if ($reference.Kind -eq 'Role') {
                $role = $reference.Name
                $members = @(Get-DFRoleMember -Role $role -Tools @($ToolDb.Values))
                if (-not $members) { $roleHint[$record.name] = @(@($roleHint[$record.name]) + $role | Where-Object { $_ }) }
                foreach ($member in $members) {
                    # One that is only found once this tool has loaded can't come before it.
                    if ($record.name -in ${entries}?[$member.name]?['needs']) { continue }
                    if ($member.name -ne $record.name) { $edges[$record.name] = @(@($edges[$record.name]) + $member.name | Where-Object { $_ }) }
                }
                continue
            }
            if ($req -in $Excluded) {
                $blocked[$record.name] = "requires $req, which is excluded"
                continue
            }
            if (-not $ToolDb.ContainsKey($req)) {
                $found = Import-DFToolDb -Name $req @pathArgs
                if (-not $found.Count) {
                    $blocked[$record.name] = "requires $req, which has no tool record"
                    continue
                }
                if ($helper.ContainsKey($record.name)) { $helper[$req] = $true }
                if ($fromRecord.ContainsKey($record.name)) { $fromRecord[$req] = $true }
                & $add @($found.Values)[0] "requires ($($record.name))"
            } else {
                # Here for the record's sake only, until now: what it requires is looked at again.
                $asked = @(foreach ($set in $helper, $fromRecord) { if ($set.ContainsKey($req) -and -not $set.ContainsKey($record.name)) { $set.Remove($req); $true } })
                if ($asked) { $RequestedBy[$req] = "requires ($($record.name))"; $queue.Enqueue($ToolDb[$req]) }
            }
            $edges[$record.name] = @(@($edges[$record.name]) + $req | Where-Object { $_ })
        }
        # Few tools have either, and this runs for every one at each start.
        if (${entries}?[$record.name]?['needs']) {
            foreach ($need in @(Get-DFToolNeed -Name $record.name)) {
                if (& $addHelper $need $record.name) { $edges[$record.name] = @(@($edges[$record.name]) + $need | Where-Object { $_ }) }
            }
        }
        if ($record.verify) { foreach ($finish in @(Get-DFFinishTool -Tool $record)) { $null = & $addHelper $finish $record.name } }
    }
    [pscustomobject]@{ Edges = $edges; Blocked = $blocked; RoleHint = $roleHint; Helper = $helper; FromRecord = $fromRecord; Gone = @{}; Excluded = $Excluded }
}

function Get-DFFinishTool {
    <#
    .SYNOPSIS
        The tools that finish another one's setup (verify's finish), set up on this PC and installed from it: fnm's own node.
    .DESCRIPTION
        One that came from somewhere else has nothing to do with this tool.
    .PARAMETER Tool
        The tool record.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Tool)
    $tools = (Get-DFMachineRecordState).Tools
    if (-not $tools) { return }
    foreach ($check in @($Tool.verify)) {
        $finish = ${check}?.finish
        if (-not $finish) { continue }
        $entry = $tools[$finish.tool]
        if ($entry -and $entry['source'] -eq $finish.source -and $entry['state'] -in 'ready', 'needs-action') { [string]$finish.tool }
    }
}

function Get-DFRoleRequirementHint {
    <#
    .SYNOPSIS
        Says which tools could fill roles a missing tool requires, e.g. "needs a js-runtime: add fnm or mise to Tools".
    .DESCRIPTION
        Finding a role's members means reading every tool record, so this runs
        only when a tool is already missing, never on a normal load.
    .PARAMETER Role
        The role names.
    .PARAMETER ToolsPath
        Tools folder. Default: the module's Tools/.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string[]]$Role,
        [string]$ToolsPath
    )
    $pathArgs = if ($ToolsPath) { @{ ToolsPath = $ToolsPath } } else { @{} }
    $all = Import-DFToolDb @pathArgs
    @(foreach ($r in $Role) {
        $names = @(Get-DFRoleMember -Role $r -Tools @($all.Values) | ForEach-Object { $_.name })
        if ($names.Count -gt 1) { "needs a $r`: add $($names[0..($names.Count - 2)] -join ', ') or $($names[-1]) to Tools" }
        elseif ($names) { "needs a $r`: add $($names[0]) to Tools" }
        else { "needs a $r" }
    }) -join '; '
}

function Add-DFInstallHint {
    <#
    .SYNOPSIS
        Adds to each Missing tool's status how Install-DFTool would install it.
    .DESCRIPTION
        Building the install layer reads every tool record, so it runs when the
        status is read (Get-DFToolStatus), never at startup. It looks for the
        package managers again, and leaves what DotForge remembers of this shell's programs as it was.
        A failure (say, a malformed manager record) is reported with
        Write-Verbose; the status stays usable.
    .PARAMETER Status
        The statuses: copies, as Get-DFToolStatus returns them.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param([AllowEmptyCollection()][object[]]$Status = @())
    $todo = @{}
    foreach ($item in $Status) { if ($item.State -eq 'Missing' -and -not $item.PSObject.Properties['FallbackTool']) { $todo[$item.Name] = $item } }
    if (-not $todo.Count) { return }
    try {
        $pathArgs = if ($script:DFSessionToolsPath) { @{ ToolsPath = $script:DFSessionToolsPath } } else { @{} }
        $all = Import-DFToolDb @pathArgs
        $plan = Invoke-DFWithFreshAvailability -Do {
            New-DFInstallPlan -Name @($todo.Keys | Sort-Object) -ToolDb $all -IsAvailable { param($r) $r -and (Test-DFToolFound -Tool $r) } 3>$null
        }
        foreach ($item in $plan.Items) {
            if (-not $todo.ContainsKey($item.Tool)) { continue }
            $how = if ($item.ProvidedBy) { "comes with $($item.ProvidedBy)" } else { "via $($item.Manager.name)" }
            Add-DFToolStatusDetail -Status $todo[$item.Tool] -Text "$(Get-DFNextCommand -For Missing -Name $item.Tool) will install it $how"
        }
        foreach ($gap in $plan.Gaps) { if ($todo.ContainsKey($gap.Tool)) { Add-DFToolStatusDetail -Status $todo[$gap.Tool] -Text "can't install yet: $($gap.Reason)" } }
    } catch {
        Write-Verbose "DotForge: couldn't work out how missing tools would install: $($_.Exception.Message)"
    }
}

function Test-DFNewSetupStep {
    <#
    .SYNOPSIS
        Whether this DotForge has setup steps this PC hasn't been through.
    .DESCRIPTION
        Compares two values and looks at nothing else. False when there is no
        record yet, or when a tool isn't set up: the load names Install-DFTool
        -Pending for that already.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param()
    $record = Get-DFMachineRecordState
    if (-not $record.Tools -or -not $record.Tools.Count) { return $false }
    if (@($script:DFSessionStatus.Values | Where-Object State -eq 'NotSetUp')) { return $false }
    $version = Get-DFSetupVersion
    [bool]$version -and $record.SetupVersion -ne $version
}

# ---- Private/Invoke-DFToolCompanion.ps1
#Requires -Version 7.2

function Invoke-DFToolCompanion {
    <#
    .SYNOPSIS
        Dot-sources a tool's companion Tools/<name>.ps1 and the hooks of the
        roles it won, with $DFCurrentTool set around each.
    .DESCRIPTION
        Runs on every load. Dot-sourcing runs the companion
        directly in this function's own scope (not a child scope), so
        $DFCurrentTool set here immediately before each dot-source is what
        the companion sees -- the sidecar contract only requires "set
        immediately before, cleared immediately after," not that it happen
        inside Register-DFTool specifically.
    .PARAMETER Tool
        The tool record whose companion(s) to run.
    .PARAMETER ToolsPath
        The resolved Tools/ directory, for a record with no folder of its own
        (one built without the loader). A loaded record's companions are
        next to its JSON (Get-DFToolFolder), which may be the user's folder.
    .PARAMETER WonRoles
        Roles this tool won: { Role; Hook; HookRequired }. After the companion
        runs, each role's hook function, if the companion itself defined it,
        is dot-sourced with -Tool and -Role. A throwing hook warns; a missing
        hook warns when HookRequired. Roles the tool lost are never passed, so
        their hooks never run.
    .OUTPUTS
        None
    #>
    # $DFCurrentTool is set before dot-sourcing companions so sidecars can
    # read it. PSScriptAnalyzer can't see the companion scope, so suppress
    # the false positive.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', 'DFCurrentTool')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [PSCustomObject]$Tool,

        [Parameter(Mandatory)]
        [string]$ToolsPath,

        [AllowEmptyCollection()]
        [object[]]$WonRoles = @()
    )

    # The companion body and its hooks are dot-sourced into this scope, so they
    # can overwrite any local here ($Tool, $companion, ...). Everything this
    # function needs afterwards is captured first under one unlikely name.
    $__dfCall = @{
        Tool      = $Tool
        Name      = $Tool.name
        Folder    = Get-DFToolFolder -Tool $Tool -Default $ToolsPath
        WonRoles  = @($WonRoles)
    }
    $__dfCall.Companion = Join-Path $__dfCall.Folder "$($Tool.name).ps1"
    $__dfCall.HasCompanion = Test-Path $__dfCall.Companion -PathType Leaf

    if ($__dfCall.HasCompanion) {
        $DFCurrentTool = $__dfCall.Tool
        . ($__dfCall.Companion)
    }

    # Role hooks: plain functions the companion defined in this scope. Only a
    # definition from this tool's own companion file counts, so a stray global
    # of the same name is never mistaken for the hook. Dot-sourced so init
    # scripts run in the same scope the companion body did.
    foreach ($__dfWon in $__dfCall.WonRoles) {
        $__dfCall.Won = $__dfWon
        $__dfHook = if ($__dfCall.HasCompanion) { Get-Item -LiteralPath "function:$($__dfWon.Hook)" -ErrorAction Ignore }
        if ($__dfHook -and $__dfHook.ScriptBlock.File -and
            [System.IO.Path]::GetFullPath($__dfHook.ScriptBlock.File) -eq [System.IO.Path]::GetFullPath($__dfCall.Companion)) {
            $DFCurrentTool = $__dfCall.Tool
            try {
                . $__dfHook.ScriptBlock -Tool $__dfCall.Tool -Role $__dfCall.Won.Role
            } catch {
                Write-Warning "DotForge: $($__dfCall.Name) failed to activate as the $($__dfCall.Won.Role) tool: $($_.Exception.Message)"
            }
        } elseif ($__dfCall.Won.HookRequired) {
            Write-Warning "DotForge: $($__dfCall.Name) declares the $($__dfCall.Won.Role) role but its companion defines no $($__dfCall.Won.Hook) — role not activated."
        }
    }
    Remove-Variable -Name DFCurrentTool -ErrorAction Ignore
}

# ---- Private/Invoke-DFToolSeed.ps1
#Requires -Version 7.2

function Invoke-DFToolSeed {
    <#
    .SYNOPSIS
        Copies a tool's setup.seed files into place, skipping any destination that already exists.
    .DESCRIPTION
        setup.seed maps a destination path template (${XDG_*} expanded by
        Expand-DFXdgPath) to a file bundled under Tools/. Each file is copied
        only when its destination doesn't exist, so a user's edits are never
        overwritten. Install-DFTool does this once, so a file the user deletes on purpose isn't
        recreated on the next load either. A source may contain {theme}: the
        tool's theme value this session (with theme.files, the theme's own file
        or folder, an absolute path).
    .PARAMETER Tool
        The tool record. A record without setup.seed seeds nothing.
    .PARAMETER ToolsPath
        The folder the seed sources are relative to, for a record with no folder
        of its own; a loaded record's seeds are next to its JSON.
    .PARAMETER Only
        Copy only the files with these destinations.
    .PARAMETER Skip
        Leave out the files with these destinations.
    .OUTPUTS
        System.Collections.Hashtable. One setup action per seed: type
        'seedConfig', path, and created ($false when an existing file was kept).
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [Parameter(Mandatory)][pscustomobject]$Tool,
        [Parameter(Mandatory)][string]$ToolsPath,
        [AllowEmptyCollection()][string[]]$Only = @(),
        [AllowEmptyCollection()][string[]]$Skip = @()
    )
    $seed = $Tool.PSObject.Properties['setup']?.Value?.seed
    if (-not $seed) { return }
    $ToolsPath = Get-DFToolFolder -Tool $Tool -Default $ToolsPath
    foreach ($s in $seed.PSObject.Properties) {
        $dest = ConvertTo-DFPath (Expand-DFXdgPath $s.Name)
        if (($Only.Count -and $dest -notin $Only) -or $dest -in $Skip) { continue }
        # A linked location is the user's existing data: never seed into it.
        if (Test-DFInLinkedPath -Name $Tool.name -Path $dest) { continue }
        $source = [string]$s.Value
        if ($source.Contains('{theme}')) {
            # With theme.files the value is the theme's own file or folder (an absolute path).
            $theme = if ($Tool.theme) { (Get-DFToolTheme -Tool $Tool).Value }
            if (-not $theme) { throw "seed source '$source' needs a theme, and $($Tool.name) has none this session" }
            $source = $source.Replace('{theme}', [string]$theme)
        }
        $src = if ([System.IO.Path]::IsPathRooted($source)) { $source } else { Join-Path $ToolsPath $source }
        if (-not (Test-Path -LiteralPath $src -PathType Leaf)) {
            throw "seed source '$source' not found under $ToolsPath"
        }
        $created = -not (Test-Path -LiteralPath $dest)
        if ($created) {
            New-DFDirectory (Split-Path $dest) | Out-Null
            Copy-Item -LiteralPath $src -Destination $dest
            Write-Verbose "DotForge: seeded $($Tool.name) config at $dest"
        }
        @{ type = 'seedConfig'; path = $dest; created = $created }
    }
}

# The seed actions of a tool's running one-time setup, recorded with it by
# Complete-DFToolSetup, so a setup script doesn't have to pass them on.
$script:DFPendingSeedActions = @{}

function Set-DFPendingSeedAction {
    <#
    .SYNOPSIS
        Keeps a running setup's seed actions until Complete-DFToolSetup records them.
    .PARAMETER Name
        The tool name.
    .PARAMETER Actions
        The actions Invoke-DFToolSeed returned.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Name, [AllowEmptyCollection()][object[]]$Actions = @())
    $script:DFPendingSeedActions[$Name] = @($Actions)
}

function Get-DFPendingSeedAction {
    <#
    .SYNOPSIS
        Returns a running setup's seed actions.
    .PARAMETER Name
        The tool name.
    .OUTPUTS
        System.Object[].
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Name)
    if ($script:DFPendingSeedActions.ContainsKey($Name)) { @($script:DFPendingSeedActions[$Name]) }
}

function Clear-DFPendingSeedAction {
    <#
    .SYNOPSIS
        Forgets a setup's seed actions: recorded, or the setup failed.
    .PARAMETER Name
        The tool name.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Name)
    $script:DFPendingSeedActions.Remove($Name)
}

# ---- Private/Invoke-DFTopoSort.ps1
#Requires -Version 7.2

function Invoke-DFTopoSort {
    <#
    .SYNOPSIS
        Topological sort of tool objects using Kahn's algorithm.
        Tools whose after deps are not in the input set are processed normally.
        Cycles emit a warning and fall back to original order.
    .PARAMETER Tools
        Tool records (parsed Tools/*.json objects) to order; each may carry a
        after array of tool names. Names compare case-insensitively.
    .PARAMETER ExtraEdges
        More ordering on top of after: tool name -> names it must come after
        (what requires adds). Names outside -Tools are ignored, as for after.
    .OUTPUTS
        System.Object[]. The same records, dependencies first.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $false)]
        [AllowEmptyCollection()]
        [object[]]$Tools = @(),
        [hashtable]$ExtraEdges = @{}
    )

    if ($null -eq $Tools -or $Tools.Count -eq 0) { return @() }

    $toolNames = [System.Collections.Generic.HashSet[string]]::new(
        [System.StringComparer]::OrdinalIgnoreCase)
    foreach ($t in $Tools) { [void]$toolNames.Add($t.name) }

    $inDegree   = @{}
    $successors = @{}
    foreach ($t in $Tools) {
        $inDegree[$t.name]   = 0
        $successors[$t.name] = [System.Collections.Generic.List[string]]::new()
    }

    foreach ($t in $Tools) {
        foreach ($dep in @(@($t.after) + @($ExtraEdges[$t.name]) | Where-Object { $_ } | Select-Object -Unique)) {
            # A dependency outside this call's set (not installed, skipped, or
            # not requested) imposes no order, so it adds no edge.
            if ($toolNames.Contains($dep)) {
                $successors[$dep].Add($t.name)
                $inDegree[$t.name]++
            }
        }
    }

    # Seed the queue in original array order to preserve stable ordering
    $queue = [System.Collections.Generic.Queue[string]]::new()
    foreach ($t in $Tools) {
        if ($inDegree[$t.name] -eq 0) { $queue.Enqueue($t.name) }
    }

    $nameToTool = @{}
    foreach ($t in $Tools) { $nameToTool[$t.name] = $t }

    $sorted = [System.Collections.Generic.List[object]]::new()
    while ($queue.Count -gt 0) {
        $name = $queue.Dequeue()
        $sorted.Add($nameToTool[$name])
        foreach ($successor in $successors[$name]) {
            $inDegree[$successor]--
            if ($inDegree[$successor] -eq 0) { $queue.Enqueue($successor) }
        }
    }

    # Tools on a cycle never reach in-degree 0, so they never leave the queue
    # stage; any shortfall means a cycle. Registering in the caller's order is
    # safer than dropping those tools.
    if ($sorted.Count -ne $Tools.Count) {
        Write-Warning 'DotForge: circular dependency detected in tool after/requires — falling back to original order'
        return $Tools
    }

    return $sorted.ToArray()
}

# ---- Private/New-DFInstallPlan.ps1
#Requires -Version 7.2

function New-DFInstallPlan {
    <#
    .SYNOPSIS
        Builds the install layer of the session graph: a source and manager per tool, stages in dependency order, and gaps.
    .DESCRIPTION
        For each named tool, picks a source (Resolve-DFInstallSource). A
        manager that is itself one of the named tools counts as planned, so the
        tool waits for it. A tool with no packages that requires a tool in the
        plan is "provided by" it (npm comes with node), and so is one that
        another tool's package brings along (with). Nothing unnamed is
        added, except a manager the user chose for a gap (-Choice), which
        joins the plan. A tool's stage is one more than the highest stage it
        depends on; within a stage, tools are batched per manager.
    .PARAMETER Name
        The tools to install.
    .PARAMETER ToolDb
        Name -> tool record; must include every named tool and the manager records.
    .PARAMETER IsAvailable
        { param($record) } -> whether that tool is installed now.
    .PARAMETER Choice
        Source -> manager name, from the user (interactive) or -UseDefaults.
    .PARAMETER Via
        Tool -> source for this call (Install-DFTool -Via).
    .OUTPUTS
        PSCustomObject: Items, Stages, Gaps.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string[]]$Name,
        [Parameter(Mandatory)][hashtable]$ToolDb,
        [Parameter(Mandatory)][scriptblock]$IsAvailable,
        [hashtable]$Choice = @{},
        [hashtable]$Via = @{}
    )
    $want = [System.Collections.Generic.List[string]]::new()
    foreach ($n in $Name) { if (-not $want.Contains($n)) { $want.Add($n) } }
    # A manager the user chose for a gap joins the plan when it isn't installed.
    foreach ($m in $Choice.Values) {
        if ($m -and -not $want.Contains($m) -and $ToolDb[$m] -and -not (& $IsAvailable $ToolDb[$m])) { $want.Add($m) }
    }

    # How a manager that needs admin rights gets them (Get-DFElevationMethod):
    # an elevator installed now or earlier in this run, Windows' sudo, or a
    # separate admin window; none of them without a person to answer a prompt.
    $elevated = Test-DFElevated
    $elevation = Get-DFElevationMethod -ToolDb $ToolDb -IsAvailable $IsAvailable -Planned @($want)
    $elevatorPlanned = if ($elevation.Method -eq 'Elevator' -and -not (& $IsAvailable $ToolDb[$elevation.Tool])) { $ToolDb[$elevation.Tool] }
    $canElevate = $elevation.Method -ne 'Unavailable'

    $items = [ordered]@{}
    $gaps = [System.Collections.Generic.List[object]]::new()
    for ($i = 0; $i -lt $want.Count; $i++) {
        $t = $ToolDb[$want[$i]]
        if (-not $t) { continue }
        # What it comes with: the tools (not roles) it requires.
        $providers = @($t.requires | Where-Object { (ConvertFrom-DFToolReference -Reference $_).Kind -eq 'Tool' })
        $required = @($providers | Where-Object { $want.Contains($_) })
        # (@($null?.X) is a one-element array, so test the object first.)
        $hasPackages = $t.packages -and @($t.packages.PSObject.Properties).Count -gt 0
        if (-not $hasPackages -and $required) {
            $items[$t.name] = [pscustomobject]@{ Tool = $t.name; Source = $null; Manager = $null; Ref = $null; ProvidedBy = $required[0]; DependsOn = [string[]]$required; Stage = 0 }
            continue
        }
        # No packages, and what it comes with isn't being installed: say what to add.
        if (-not $hasPackages -and $providers) {
            $gaps.Add([pscustomobject]@{
                Tool = $t.name; Reason = "comes with $($providers[0]): add $($providers[0]) to install it"
                Options = @(); Source = $null; Dependents = [string[]]@()
            })
            continue
        }
        $planned = [string[]]@($want | Where-Object { $_ -ne $t.name })
        $r = Resolve-DFInstallSource -Tool $t -ToolDb $ToolDb -IsAvailable $IsAvailable -Planned $planned -Choice $Choice -Via $Via -CanElevate $canElevate
        if ($r.Gap) {
            $gaps.Add([pscustomobject]@{
                Tool = $t.name; Reason = $r.Gap; Options = $r.Options
                Source = ($r.Sources | Select-Object -First 1)
                Dependents = [string[]]@()
            })
            continue
        }
        $needsElevator = $r.Block.elevate -and -not $elevated -and $elevatorPlanned
        $deps = @(@($required) + $(if ($want.Contains($r.Manager.name)) { $r.Manager.name }) + $(if ($needsElevator) { $elevatorPlanned.name }) |
            Where-Object { $_ -and $_ -ne $t.name } | Select-Object -Unique)
        $items[$t.name] = [pscustomobject]@{ Tool = $t.name; Source = $r.Source; Manager = $r.Manager; Block = $r.Block; Ref = $r.Ref; ProvidedBy = $null; DependsOn = [string[]]$deps; Stage = 0; AvoidReason = $r.AvoidReason }
    }

    # One package can hold two tools: the one that brings the other along is installed, once.
    foreach ($item in @($items.Values | Where-Object { ${_}?.Ref.With })) {
        foreach ($part in $item.Ref.With | Where-Object { $items.Contains($_) -and $items[$_].Source -eq $item.Source -and $items[$_].Ref.Id -eq $item.Ref.Id }) {
            $items[$part] = [pscustomobject]@{ Tool = $part; Source = $null; Manager = $null; Ref = $null; ProvidedBy = $item.Tool; DependsOn = [string[]]@($item.Tool); Stage = 0 }
        }
    }

    # Tools that depend (transitively) on a gap can't be installed either.
    $blocked = @($gaps.Tool)
    $blockedBy = @{}
    do {
        $more = @($items.Values | Where-Object { $_.Tool -notin $blocked -and @($_.DependsOn | Where-Object { $_ -in $blocked }).Count })
        foreach ($b in $more) {
            $blocked += $b.Tool
            # Credit the dependent to the gap it ultimately waits on (directly, or through another blocked tool).
            $root = $b.DependsOn | Where-Object { $_ -in $blocked } | Select-Object -First 1
            while ($root -and -not ($gaps | Where-Object Tool -eq $root)) { $root = $blockedBy[$root] }
            $blockedBy[$b.Tool] = $root
            $g = $gaps | Where-Object Tool -eq $root | Select-Object -First 1
            if ($g) { $g.Dependents += $b.Tool }
            $items.Remove($b.Tool)
        }
    } while ($more)

    # Stage = 1 + the highest stage depended on (a cycle falls back to stage 1).
    $stageOf = @{}
    $visit = $null
    $visit = {
        param($n, $seen)
        if ($stageOf.ContainsKey($n)) { return $stageOf[$n] }
        if ($n -in $seen) { return 0 }
        $deps = @($items[$n].DependsOn | Where-Object { $items.Contains($_) })
        $s = 1 + (@($deps | ForEach-Object { & $visit $_ (@($seen) + $n) }) + 0 | Measure-Object -Maximum).Maximum
        $stageOf[$n] = $s
        $s
    }
    foreach ($n in @($items.Keys)) { $items[$n].Stage = & $visit $n @() }

    $stages = @(foreach ($g in ($items.Values | Group-Object Stage | Sort-Object { [int]$_.Name })) {
        # One batch per manager and source: uv's PyPI tools and its Pythons are separate commands.
        # A package with install options of its own gets a command of its own.
        $batches = @(foreach ($b in ($g.Group | Where-Object Manager | Group-Object { "$($_.Manager.name)|$($_.Source)|$(if ($_.Ref.Options) { $_.Tool })" })) {
            $m = $b.Group[0].Manager
            $blk = $b.Group[0].Block
            [pscustomobject]@{
                Manager = $m; Source = $b.Group[0].Source; Block = $blk; Items = @($b.Group)
                Elevation = $(if ($blk.elevate -and $elevation.Method -ne 'Direct') { $elevation })
            }
        })
        [pscustomobject]@{ Number = [int]$g.Name; Batches = $batches; Provided = @($g.Group | Where-Object ProvidedBy) }
    })
    [pscustomobject]@{ Items = @($items.Values); Stages = $stages; Gaps = @($gaps) }
}

# ---- Private/New-DFToolPickerFunction.ps1
#Requires -Version 7.2

function New-DFToolPickerFunction {
    <#
    .SYNOPSIS
        Builds and installs a tool's declarative fzf pickers as global
        functions (and aliases, where declared).
    .DESCRIPTION
        Reads $Tool.picker (one object, or a list of them, as a normalized
        record has) and defines, for each, a global function that calls
        Invoke-DFPicker with it.
        When picker.list_accepts_path is true, the function takes a -Path
        parameter (default '.') appended to the list command. Quoted arguments
        in the list command are supported. Skips a null or "custom" picker,
        and a picker that lacks a function/list pair.
    .PARAMETER Tool
        The normalized tool record declaring the pickers.
    .OUTPUTS
        None
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [PSCustomObject]$Tool
    )

    if ($Tool.picker -is [string]) { return }
    foreach ($picker in @($Tool.picker)) {
        if ($picker -is [PSCustomObject] -and $picker.function -and $picker.list) { Set-DFPickerFunction -Picker $picker }
    }
}

function Set-DFPickerFunction {
    <#
    .SYNOPSIS
        Defines one declarative picker's global function, and its alias if declared.
    .PARAMETER Picker
        One declarative picker object (function and list set).
    .OUTPUTS
        None
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][PSCustomObject]$Picker)

    # A fresh scope per picker, so each function's closure captures its own values.
    $picker = $Picker

    # Everything except the list source is the same for both shapes, so the
    # Invoke-DFPicker call is built once. GetNewClosure captures these locals.
    $action = if ($picker.action -and $picker.action -ne 'output') {
        [scriptblock]::Create("param(`$v) " + $picker.action.Replace('{}', '$v'))
    }
    $parse = if ($picker.parse) { [scriptblock]::Create($picker.parse) }
    # A preview that draws icons may declare a plain one for while icons are off.
    $plain = $picker.PSObject.Properties['preview_plain']?.Value
    $preview = if ($plain -and -not (Test-DFIconsOn)) { $plain } else { $picker.preview }
    $show = {
        param([scriptblock]$List)
        Invoke-DFPicker -List $List -Preview $preview -PreviewWindow $picker.preview_window `
            -Ansi:$picker.ansi -Header $picker.header -Parse $parse -Action $action
    }.GetNewClosure()

    $list = if ($picker.list_accepts_path) {
        [scriptblock]::Create("$($picker.list) @args")
    }
    $fn = if ($picker.list_accepts_path) {
        {
            [CmdletBinding()]
            param([string]$Path = '.')
            # A local copy: the inner .GetNewClosure() captures only this scope's variables,
            # not the outer closure's (the old code's $listParts was $null there).
            $listToInvoke = $list
            & $show { & $listToInvoke $Path }.GetNewClosure()
        }.GetNewClosure()
    } else {
        $list = [scriptblock]::Create($picker.list)
        {
            [CmdletBinding()]
            param()
            & $show $list
        }.GetNewClosure()
    }

    Set-Item -Path "function:global:$($picker.function)" -Value $fn
    if ($picker.alias) {
        Set-Alias -Name $picker.alias -Value $picker.function -Scope Global -Force
        if ($script:DFPickerMaker -isnot [hashtable]) { $script:DFPickerMaker = @{} }
        $script:DFPickerMaker[$picker.alias] = $picker.function
    }
}

# ---- Private/New-DFToolWrapper.ps1
#Requires -Version 7.2

function Expand-DFToolToken {
    <#
    .SYNOPSIS
        Expands a tool record's path template: {settings.<name>} from the tool's settings, then ${XDG_*}, then canonicalizes it.
    .DESCRIPTION
        Returns $null (with a verbose message naming the tool and setting) when
        the template names a setting the tool doesn't have, so the caller can
        drop what depends on it instead of using a wrong path. The result goes
        through ConvertTo-DFPath, so a leading ~ expands to $HOME.
    .PARAMETER Tool
        A normalized tool record.
    .PARAMETER Text
        The template, e.g. '{settings.configPath}' or '${XDG_CONFIG_HOME}/lsd/config.yaml'.
    .OUTPUTS
        System.String, or $null when a referenced setting is missing.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [Parameter(Mandatory)][string]$Text)
    $settings = $Tool.settings
    foreach ($match in [regex]::Matches($Text, '\{settings\.(\w+)\}')) {
        $setting = $match.Groups[1].Value
        if (-not $settings -or -not [string]$settings.PSObject.Properties[$setting]?.Value) {
            Write-Verbose "DotForge: $($Tool.name) has no setting '$setting' for '$Text'"
            return $null
        }
    }
    $filled = [regex]::Replace($Text, '\{settings\.(\w+)\}', { param($match) [string]$settings.PSObject.Properties[$match.Groups[1].Value].Value })
    ConvertTo-DFPath (Expand-DFXdgPath $filled)
}

function Format-DFWrapperHelp {
    <#
    .SYNOPSIS
        Returns the comment-based help block for a generated executable wrapper.
    .PARAMETER Tool
        A normalized tool record with a wrapper block.
    .PARAMETER Name
        The wrapper's command name.
    .PARAMETER Description
        Extra description from a companion that builds the wrapper itself.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [Parameter(Mandatory)][string]$Name, [string]$Description)
    $exe = $Tool.executable
    $declared = @(foreach ($group in @($Tool.wrapper.args)) {
        $list = $group.args -join ' '
        if ($group.ifFile) { "$list (when $($group.ifFile) exists)" } else { $list }
    }) -join '; '
    $themeLine = if ($declared.Contains('{theme}')) { "`n        {theme} is the session's $($Tool.name) theme; Set-DFToolTheme switches it." } else { '' }
    $extra = if ($Description) { "`n        $Description" } else { '' }
    @"
    <#
    .SYNOPSIS
        Runs $exe with the arguments DotForge adds.
    .DESCRIPTION
        Wraps $exe and passes, before your own arguments: $declared.$themeLine$extra
        Piped input is passed through. Defined by DotForge from the wrapper block in $($Tool.name).json.
    .EXAMPLE
        $Name --help

        Runs $exe --help with DotForge's arguments.
    .OUTPUTS
        System.String. The output of $exe.
    .LINK
        https://github.com/avodahrwx/DotForge/blob/main/docs/guide/tools.md
    #>

"@
}

function New-DFToolWrapper {
    <#
    .SYNOPSIS
        Defines a global function, named after a tool's executable, that runs it with the tool's declared wrapper arguments.
    .DESCRIPTION
        Builds the arguments on every call from wrapper.args: plain strings are
        always passed, an { ifFile, args } group only while its file exists
        ({file} is that path; ifFile may use {settings.<name>}, ${XDG_*} and {theme}),
        and {theme} is the session theme's value (Get-DFSessionThemeValue), so
        Set-DFToolTheme takes effect at once. Your own arguments follow. Piped
        input is passed through (without that branch, a function with no
        process block swallows the pipeline and the tool waits on the
        console). The executable is called by its file name (glow.exe), so the
        wrapper never calls itself.
    .PARAMETER Tool
        A normalized tool record with a wrapper block.
    .PARAMETER Invoke
        Runs a non-piped call instead of the plain one, for a companion whose
        wrapper does more (fastfetch). Called as
        & $Invoke <executable> <declared args> <user args> <$MyInvocation>.
    .PARAMETER Description
        Extra text for the generated help's description.
    .OUTPUTS
        None. Defines function:global:<executable name>.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][pscustomobject]$Tool,
        [scriptblock]$Invoke,
        [string]$Description
    )
    # The generated function is a closure over these $_df* variables.
    $_dfExe = $Tool.executable
    $_dfToolName = $Tool.name
    $_dfInvoke = $Invoke
    $_dfThemeOf = ${function:Get-DFSessionThemeValue}
    $_dfCanonical = ${function:ConvertTo-DFPath}
    $_dfGroups = @(foreach ($group in @($Tool.wrapper.args)) {
        # A {theme} path is only known per call (Set-DFToolTheme can change it), so it stays a template.
        $file = if ($group.ifFile -and $group.ifFile.Contains('{theme}')) { $group.ifFile }
                elseif ($group.ifFile) { Expand-DFToolToken -Tool $Tool -Text $group.ifFile }
        if ($group.ifFile -and -not $file) { continue }   # its file can't be named: never pass the group
        [pscustomobject]@{
            IfFile     = $file
            UnlessFile = if ($group.PSObject.Properties['unlessFile']?.Value) { Expand-DFToolToken -Tool $Tool -Text $group.unlessFile }
            UnlessArg  = [string[]]@($group.PSObject.Properties['unlessArg']?.Value)
            # A {theme} group fills {file} per call, once its path is known.
            Args   = [string[]]@(foreach ($arg in $group.args) { if ($file -and -not $file.Contains('{theme}')) { $arg.Replace('{file}', $file) } else { $arg } })
        }
    })
    $name = [System.IO.Path]::GetFileNameWithoutExtension($_dfExe)
    $body = (Format-DFWrapperHelp -Tool $Tool -Name $name -Description $Description) + @'
    $theme = [string](& $_dfThemeOf $_dfToolName)
    $declared = @(foreach ($group in $_dfGroups) {
        $file = $group.IfFile
        if ($file -and $file.Contains('{theme}')) {
            if (-not $theme) { continue }
            $file = & $_dfCanonical $file.Replace('{theme}', $theme)
        }
        if ($file -and -not (Test-Path -LiteralPath $file -PathType Leaf)) { continue }
        # Your own config owns this (unlessFile), or you passed the option yourself (unlessArg):
        # a tool that rejects a repeated option must get only yours.
        if ($group.UnlessFile -and (Test-Path -LiteralPath $group.UnlessFile -PathType Leaf)) { continue }
        $yours = foreach ($given in $args) { foreach ($flag in $group.UnlessArg) { if ([string]$given -ceq $flag -or ([string]$given).StartsWith("$flag=", [System.StringComparison]::Ordinal)) { $flag } } }
        if ($yours) { continue }
        foreach ($arg in $group.Args) { $arg.Replace('{file}', [string]$file).Replace('{theme}', $theme) }
    })
    if ($MyInvocation.ExpectingInput) { $input | & $_dfExe @declared @args; return }
    if ($_dfInvoke) { & $_dfInvoke $_dfExe $declared $args $MyInvocation; return }
    & $_dfExe @declared @args
'@
    Set-Item -Path "function:global:$name" -Value ([scriptblock]::Create($body).GetNewClosure())
}

# ---- Private/Protect-DFSetupPath.ps1
#Requires -Version 7.2

# The tool whose setup script Install-DFTool is running, so what the script changes can be undone.
$script:DFSetupScriptTool = ''

function Set-DFSetupScriptTool {
    <#
    .SYNOPSIS
        Says whose setup script Install-DFTool runs now, for Protect-DFSetupPath.
    .PARAMETER Name
        The tool; empty when the script is done.
    .OUTPUTS
        None.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Changes only session state.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][AllowEmptyString()][string]$Name)
    $script:DFSetupScriptTool = $Name
}

function Protect-DFSetupPath {
    <#
    .SYNOPSIS
        For a setup script: call it before creating or changing a file or folder, so a setup that fails can put it back.
    .DESCRIPTION
        Keeps a copy of what is there. Does nothing outside Install-DFTool.
    .PARAMETER Path
        The files or folders the script is about to create or change.
    .OUTPUTS
        None. Throws when the copy can't be made: the script must not go on then.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string[]]$Path)
    if (-not $script:DFSetupScriptTool) { return }
    Add-DFSetupUndoStep -Name $script:DFSetupScriptTool -Step @($Path | ForEach-Object { New-DFSetupUndoStep -Kind path -Path $_ -Tool $script:DFSetupScriptTool })
}

# ---- Private/Register-DFFuzzyKeyHandler.ps1
#Requires -Version 7.2

# Ctrl+R / Ctrl+T / Alt+C for fzf-compatible engines that ship no PowerShell bindings
# (fzf, skim). Each tool's role hook passes its own executable; nothing here names
# a tool. Design: docs/superpowers/specs/2026-10-17-fuzzy-finders-design.md.

# How a multi-line history entry is shown on one line in the picker.
$script:DFHistoryLineMark = ' ␤ '
# Set by Write-DFKeyMessage: the next redraw goes below the message instead of over it.
$script:DFKeyMessageShown = $false

function Register-DFFuzzyKeyHandler {
    <#
    .SYNOPSIS
        Binds Ctrl+R (history), Ctrl+T (paths) or Alt+C (folders) to an fzf-compatible engine.
    .DESCRIPTION
        History: PSReadLine's saved history, newest first and without repeats,
        is piped to <engine> --no-sort --query <line>, and the pick replaces
        the line. Path: the engine runs its own default command
        (FZF_DEFAULT_COMMAND / SKIM_DEFAULT_COMMAND) with --multi, and the
        picks are inserted at the cursor. Directory: the Alt+C folder list
        (Get-DFDirectoryJumpCandidate) is streamed to <engine> --tiebreak=index,
        and the shell moves to the pick (Enter-DFDirectory). Esc changes nothing. Binds through
        Set-DFRoleKeyHandler, so a binding the user made is kept.
    .PARAMETER Engine
        The executable, e.g. fzf or sk.
    .PARAMETER Key
        History (Ctrl+r, role history-search), Path (Ctrl+t, role path-insert) or
        Directory (Alt+c, role directory-jump).
    .PARAMETER Tool
        The tool's name, for its status.
    .PARAMETER Accent
        Directory only: the #rrggbb color the ranked (zoxide) folders are drawn
        in, usually the engine's theme prompt color; without one they are bold.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Engine,
        [Parameter(Mandatory)][ValidateSet('History', 'Path', 'Directory')][string]$Key,
        [Parameter(Mandatory)][string]$Tool,
        [string]$Accent
    )
    $role, $chord = switch ($Key) {
        'History' { 'history-search', 'Ctrl+r' }
        'Path' { 'path-insert', 'Ctrl+t' }
        'Directory' { 'directory-jump', 'Alt+c' }
    }
    # The handler runs later, outside the module: carry the private function along.
    $invoke = ${function:Invoke-DFFuzzyKey}
    $handler = { & $invoke -Engine $Engine -Key $Key -Accent $Accent }.GetNewClosure()
    # -Bind runs at once, inside Set-DFRoleKeyHandler, so it needs no closure.
    Set-DFRoleKeyHandler -Role $role -Chord $chord -Tool $Tool -Bind {
        Set-PSReadLineKeyHandler -Chord $chord -BriefDescription "DotForge $role ($Engine)" -Description "Fuzzy $role with $Engine (DotForge)" -ScriptBlock $handler
    }
}

function Invoke-DFFuzzyKey {
    <#
    .SYNOPSIS
        Runs one fuzzy key press: picks with the engine, then edits the command line.
    .PARAMETER Engine
        The executable.
    .PARAMETER Key
        History, Path or Directory.
    .PARAMETER Accent
        Directory only: the ranked folders' color (see Register-DFFuzzyKeyHandler).
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Engine, [Parameter(Mandatory)][ValidateSet('History', 'Path', 'Directory')][string]$Key, [string]$Accent)
    if ($Key -eq 'Directory') { Invoke-DFDirectoryKey -Engine $Engine -Accent $Accent; return }
    $buffer = Get-DFReadLineBuffer
    if ($Key -eq 'History') {
        $shown = [ordered]@{}
        foreach ($entry in @(Get-DFHistoryCandidate -Path (Get-PSReadLineOption).HistorySavePath)) {
            $shown[$entry.Replace("`n", $script:DFHistoryLineMark)] = $entry
        }
        $picked = @(Invoke-DFFuzzyEngine -Engine $Engine -Arguments @('--no-sort', '--query', $buffer.Line) -InputObject ([string[]]@($shown.Keys)))
        if ($picked.Count -and $shown.Contains([string]$picked[0])) { Update-DFReadLineBuffer -Replace $shown[[string]$picked[0]]; return }
    } else {
        $picked = @(Invoke-DFFuzzyEngine -Engine $Engine -Arguments @('--multi'))
        if ($picked.Count) { Update-DFReadLineBuffer -Insert (Format-DFPathInsert -Path $picked); return }
    }
    Update-DFReadLineBuffer
}

function Invoke-DFDirectoryKey {
    <#
    .SYNOPSIS
        Alt+C: streams the folder list to the engine and moves the shell to the pick; the typed line stays.
    .PARAMETER Engine
        The executable.
    .PARAMETER Accent
        The ranked folders' #rrggbb color; anything else draws them bold.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Engine, [string]$Accent)
    # Shown text -> full path, filled as the lines go out; the pick is mapped back, never parsed.
    # The engine runs with --ansi, so it shows the color and returns the plain text.
    $paths = [System.Collections.Generic.Dictionary[string, string]]::new([System.StringComparer]::Ordinal)
    $escape = [char]27
    $highlight = if ($Accent -cmatch '^#([0-9a-fA-F]{2})([0-9a-fA-F]{2})([0-9a-fA-F]{2})$') {
        '{0}[38;2;{1};{2};{3}m' -f $escape, [Convert]::ToInt32($Matches[1], 16), [Convert]::ToInt32($Matches[2], 16), [Convert]::ToInt32($Matches[3], 16)
    } else { "$escape[1m" }
    $reset = "$escape[0m"
    # Not a closure: it runs inside this call (through Invoke-DFFuzzyEngine), in the
    # module, so it finds the private function and $paths there (and tests can mock it).
    $source = {
        param($StopWhen)
        Get-DFDirectoryJumpCandidate -StopWhen $StopWhen | ForEach-Object {
            $paths[$_.Shown] = $_.Path
            if ($_.Ranked) { "$highlight$($_.Shown)$reset" } else { $_.Shown }
        }
    }
    $picked = @(Invoke-DFFuzzyEngine -Engine $Engine -Arguments @('--ansi', '--tiebreak=index') -Stream $source)
    if ($picked.Count -and $paths.ContainsKey([string]$picked[0])) { [void](Enter-DFDirectory -Path $paths[[string]$picked[0]]) }
    Update-DFReadLineBuffer
}

function Get-DFHistoryCandidate {
    <#
    .SYNOPSIS
        PSReadLine's saved history, newest first, without repeats; a multi-line entry stays one entry.
    .DESCRIPTION
        PSReadLine saves a multi-line command with a backtick ending every line
        but the last; those lines are joined with a newline.
    .PARAMETER Path
        The history file (Get-PSReadLineOption).HistorySavePath.
    .OUTPUTS
        System.String[].
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param([string]$Path)
    if (-not $Path -or -not (Test-Path -LiteralPath $Path -PathType Leaf)) { return }
    $entries = [System.Collections.Generic.List[string]]::new()
    $pending = [System.Text.StringBuilder]::new()
    foreach ($line in [System.IO.File]::ReadAllLines($Path)) {
        if ($line.EndsWith('`')) { [void]$pending.Append($line.Substring(0, $line.Length - 1)).Append("`n"); continue }
        $entries.Add($pending.ToString() + $line)
        [void]$pending.Clear()
    }
    $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
    for ($i = $entries.Count - 1; $i -ge 0; $i--) {
        $entry = $entries[$i]
        if ($entry.Trim() -and $seen.Add($entry)) { $entry }
    }
}

function Format-DFPathInsert {
    <#
    .SYNOPSIS
        Joins picked paths into PowerShell arguments, single-quoting any that isn't plainly a path.
    .DESCRIPTION
        A file name can hold $( ), ;, &, a backtick and more, which PowerShell
        would run when the line is entered. Only names made of letters, digits
        and . / \ : _ + - (not starting with -) stay bare, unless PowerShell
        would read them as a number (1kb, 0x10, 1e3); every other name is
        single-quoted, with every kind of single quote doubled.
    .PARAMETER Path
        The picked paths.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string[]]$Path)
    @(foreach ($p in $Path) { if ($p -cmatch '^[\w./\\:+][\w./\\:+-]*$' -and -not (Test-DFNumericArgument $p)) { $p } else {
        # PowerShell also ends a single-quoted string at ‘ ’ ‚ ‛; its own escaper doubles them all.
        "'" + [System.Management.Automation.Language.CodeGeneration]::EscapeSingleQuotedStringContent($p) + "'"
    } }) -join ' '
}

function Test-DFNumericArgument {
    <#
    .SYNOPSIS
        Tells whether PowerShell reads a bare command argument as a number (1kb, 0x10, 1e3, +5).
    .PARAMETER Text
        The bare argument.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][string]$Text)
    if ($Text -notmatch '^[+.]?\d') { return $false }
    $tokens = $null; $errors = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseInput("echo $Text", [ref]$tokens, [ref]$errors)
    $argument = $ast.EndBlock.Statements[0].PipelineElements[0].CommandElements[1]
    -not ($argument -is [System.Management.Automation.Language.StringConstantExpressionAst])
}

function Invoke-DFFuzzyEngine {
    <#
    .SYNOPSIS
        Runs the engine: on the given items, or on its own default command when none are given.
    .PARAMETER Engine
        The executable.
    .PARAMETER Arguments
        Its arguments.
    .PARAMETER InputObject
        Lines to pick from; omit it to let the engine list files itself.
    .PARAMETER Stream
        A source to stream lines from instead, called with one argument: a
        scriptblock that returns $true once the engine has exited, so the source
        can stop early (Invoke-DFFuzzyEngineStream).
    .OUTPUTS
        System.String[]: the picks.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Engine, [string[]]$Arguments = @(), [string[]]$InputObject, [scriptblock]$Stream)
    if ($Stream) { return Invoke-DFFuzzyEngineStream -Engine $Engine -Arguments $Arguments -Source $Stream }
    # PowerShell sends the items as UTF-8 ($OutputEncoding) but decodes the picks with the console's
    # code page (437 by default), which garbles any non-ASCII pick: read them as UTF-8 too.
    $consoleEncoding = [Console]::OutputEncoding
    try {
        [Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
        if ($PSBoundParameters.ContainsKey('InputObject')) { $InputObject | & $Engine @Arguments } else { & $Engine @Arguments }
    } finally {
        [Console]::OutputEncoding = $consoleEncoding
    }
}

function Invoke-DFFuzzyEngineStream {
    <#
    .SYNOPSIS
        Runs the engine as a process and writes the source's lines to it as they come, stopping the source when the engine exits.
    .DESCRIPTION
        A PowerShell pipeline keeps running its upstream after a native
        command at its end exits, so a pick made before a long scan ends would
        wait for the scan. Here the source gets a stop check
        ({ engine exited }) and the lines go to the engine's stdin directly,
        UTF-8 both ways.
    .PARAMETER Engine
        The executable name.
    .PARAMETER Arguments
        Its arguments.
    .PARAMETER Source
        Called with the stop check; writes the lines.
    .OUTPUTS
        System.String[]: the picks.
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param([Parameter(Mandatory)][string]$Engine, [string[]]$Arguments = @(), [Parameter(Mandatory)][scriptblock]$Source)
    $exe = (Get-Command -Name $Engine -CommandType Application -ErrorAction Ignore | Select-Object -First 1).Source
    if (-not $exe) { Write-Verbose "DotForge: $Engine not found"; return }
    $utf8 = [System.Text.UTF8Encoding]::new($false)
    $startInfo = [System.Diagnostics.ProcessStartInfo]::new($exe)
    foreach ($argument in $Arguments) { $startInfo.ArgumentList.Add($argument) }
    $startInfo.UseShellExecute = $false
    $startInfo.RedirectStandardInput = $true
    $startInfo.RedirectStandardOutput = $true
    $startInfo.StandardInputEncoding = $utf8
    $startInfo.StandardOutputEncoding = $utf8
    $process = [System.Diagnostics.Process]::Start($startInfo)
    try {
        $output = $process.StandardOutput.ReadToEndAsync()
        $stopWhen = { $process.HasExited }.GetNewClosure()
        try {
            & $Source $stopWhen | ForEach-Object {
                if (-not $process.HasExited) {
                    try { $process.StandardInput.WriteLine([string]$_); $process.StandardInput.Flush() } catch [System.IO.IOException] { Write-Verbose 'DotForge: the engine closed its input' }
                }
            }
        } finally {
            try { $process.StandardInput.Close() } catch [System.IO.IOException] { Write-Verbose 'DotForge: the engine closed its input' }
        }
        $process.WaitForExit()
        [string[]]@($output.GetAwaiter().GetResult() -split '\r?\n' | Where-Object { $_ })
    } finally {
        $process.Dispose()
    }
}

function Get-DFReadLineBuffer {
    <#
    .SYNOPSIS
        The command line being edited and the cursor position.
    .OUTPUTS
        PSCustomObject: Line, Cursor.
    #>
    [CmdletBinding()]
    param()
    $line = $null; $cursor = $null
    [Microsoft.PowerShell.PSConsoleReadLine]::GetBufferState([ref]$line, [ref]$cursor)
    [pscustomobject]@{ Line = $line; Cursor = $cursor }
}

function Update-DFReadLineBuffer {
    <#
    .SYNOPSIS
        Replaces the command line or inserts text at the cursor, then redraws the prompt.
    .PARAMETER Replace
        The new command line.
    .PARAMETER Insert
        Text to insert at the cursor.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param([string]$Replace, [string]$Insert)
    if ($Replace) {
        $buffer = Get-DFReadLineBuffer
        [Microsoft.PowerShell.PSConsoleReadLine]::Replace(0, $buffer.Line.Length, $Replace)
    } elseif ($Insert) {
        [Microsoft.PowerShell.PSConsoleReadLine]::Insert($Insert)
    }
    # A full-screen picker leaves the prompt half-drawn. After a message, redraw below it:
    # a plain redraw starts on the prompt's first row and would wipe it.
    $below = $script:DFKeyMessageShown
    $script:DFKeyMessageShown = $false
    Invoke-DFPromptRedraw -Below:$below
}

function Write-DFKeyMessage {
    <#
    .SYNOPSIS
        Writes one red line from a key handler, on a line of its own, and has the next redraw keep it on screen.
    .PARAMETER Text
        The message.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Text)
    Write-Host ''
    Write-Host $Text -ForegroundColor Red
    $script:DFKeyMessageShown = $true
}

function Invoke-DFPromptRedraw {
    <#
    .SYNOPSIS
        Redraws the prompt and the line being typed: in place, or (-Below) starting on the cursor's row.
    .PARAMETER Below
        Start on the cursor's row, below a message just written.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param([switch]$Below)
    if ($Below) { [Microsoft.PowerShell.PSConsoleReadLine]::InvokePrompt($null, [Console]::CursorTop) }
    else { [Microsoft.PowerShell.PSConsoleReadLine]::InvokePrompt() }
}

function Remove-DFKeyHandlerCall {
    <#
    .SYNOPSIS
        Removes every Set-PSReadLineKeyHandler call from a tool's init script, so only role winners bind keys.
    .DESCRIPTION
        Parses the script and cuts out each outermost Set-PSReadLineKeyHandler
        command. A script that doesn't parse returns $null: loading nothing is
        safer than loading a script whose bindings couldn't be removed.
    .PARAMETER Script
        The init script text.
    .OUTPUTS
        System.String, or $null.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][AllowEmptyString()][string]$Script)
    $tokens = $null; $errors = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseInput($Script, [ref]$tokens, [ref]$errors)
    if ($errors.Count) { return $null }
    $calls = @($ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] -and $n.GetCommandName() -eq 'Set-PSReadLineKeyHandler' }, $true))
    $outermost = @($calls | Where-Object {
        $parent = $_.Parent
        while ($parent) { if ($parent -in $calls) { return $false }; $parent = $parent.Parent }
        $true
    })
    $text = $Script
    foreach ($call in @($outermost | Sort-Object { $_.Extent.StartOffset } -Descending)) {
        $text = $text.Remove($call.Extent.StartOffset, $call.Extent.EndOffset - $call.Extent.StartOffset)
    }
    $text
}

# ---- Private/Register-DFLazyCompleter.ps1
function Register-DFLazyCompleter {
    <#
    .SYNOPSIS
        Registers a command's completer so that it loads on the first Tab, not at startup.
    .DESCRIPTION
        For a tool whose own completer is slow to load (uv's is a 757 KB script).
        Registers a small native completer for -CommandName. On the first Tab after
        that command it runs -Load once, which must register the real completer
        (Register-ArgumentCompleter, Import-Module, Invoke-Expression of the tool's
        script), then answers that same Tab through TabExpansion2, which now reaches
        the real completer. Later Tabs go straight to the real completer.

        If -Load fails, or registers nothing, the Tab gets no completions (PowerShell
        falls back to file names) and -Load is not run again.
    .PARAMETER CommandName
        The command to complete, e.g. 'uv'.
    .PARAMETER Load
        Registers the real completer. Runs at most once, at the first Tab. A sidecar
        that calls a private helper from it captures it first
        (`$cache = ${function:Get-DFCachedCommandOutput}`) and passes a closure.
    .EXAMPLE
        Register-DFLazyCompleter -CommandName uv -Load { Invoke-Expression (uv generate-shell-completion powershell | Out-String) }

        uv's completer loads the first time Tab is pressed after `uv`.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    [OutputType([void])]
    param(
        [Parameter(Mandatory)][string]$CommandName,
        [Parameter(Mandatory)][scriptblock]$Load
    )

    $state = @{ Loaded = $false }
    $stub = {
        param($wordToComplete, $commandAst, $cursorPosition)
        # A second visit means -Load registered no replacement: answer nothing, never loop.
        if ($state.Loaded) { return }
        $state.Loaded = $true
        try { & $Load } catch {
            Write-Debug "DotForge: loading the $CommandName completer failed: $_"
            return
        }
        # The command's extent stops at its last word; a cursor past it (after a
        # trailing space) means "the next argument", so pad the text out to it.
        $text = $commandAst.Extent.Text
        $column = [Math]::Max($cursorPosition - $commandAst.Extent.StartOffset, 0)
        if ($column -gt $text.Length) { $text = $text.PadRight($column) }
        (TabExpansion2 -inputScript $text -cursorColumn $column).CompletionMatches
    }.GetNewClosure()
    Register-ArgumentCompleter -Native -CommandName $CommandName -ScriptBlock $stub
}

# ---- Private/Register-DFToolAliases.ps1
#Requires -Version 7.2

function Test-DFCommandExists {
    <#
    .SYNOPSIS
        Whether a program or script of that name is on PATH (a seam tests mock).
    .PARAMETER Name
        The command name.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][string]$Name)
    [bool](Get-Command -Name $Name -CommandType Application, ExternalScript -ErrorAction Ignore)
}

function Register-DFToolAliases {
    <#
    .SYNOPSIS
        Creates one tool's declared aliases (or wrapper functions, for
        aliases that carry arguments).
    .DESCRIPTION
        For each alias in -Aliases (by default the tool's own top-level
        aliases): a zero-argument alias becomes a plain Set-Alias; an alias
        with args becomes a global wrapper function, removing any colliding
        built-in alias first (Alias outranks Function in command resolution,
        so a built-in like `cd` would otherwise shadow the wrapper). An alias
        declared ifFree is skipped, with a status note, when a program of that
        name is on PATH (a cc alias must not hide a C compiler), or when you
        defined a function or alias of that name yourself (one DotForge
        defined earlier doesn't count), or when another tool made it. Which names
        are taken is cached until PATH changes, so a shell start doesn't
        search PATH for them.
    .PARAMETER Tool
        The tool record declaring the aliases.
    .PARAMETER Aliases
        The aliases to create. Defaults to the tool's own top-level aliases;
        Invoke-DFToolRegistration passes a won role's aliases here.
    .OUTPUTS
        None
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [PSCustomObject]$Tool,

        [AllowNull()]
        [object]$Aliases = $Tool.aliases
    )

    if (-not $Aliases) { return }
    # The names DotForge defined this session, so re-registering never mistakes them for yours.
    if ($script:DFToolAliasesMade -isnot [System.Collections.Generic.HashSet[string]]) {
        $script:DFToolAliasesMade = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    }

    if ($script:DFToolAliasMaker -isnot [hashtable]) { $script:DFToolAliasMaker = @{} }

    if ($script:DFToolAliasLine -isnot [hashtable]) { $script:DFToolAliasLine = @{} }
    $ifFree = @($Aliases.PSObject.Properties | Where-Object { $_.Value.PSObject.Properties['ifFree']?.Value } | ForEach-Object { $_.Name })
    $taken = @()
    if ($ifFree) {
        $found = Get-DFFingerprintCache -Name "aliases-taken-$($Tool.name)" -Fingerprint "$($ifFree -join ',')|$Env:Path" -Generate {
            'taken:' + (@($ifFree | Where-Object { Test-DFCommandExists -Name $_ }) -join ',')
        }
        $taken = @("$found" -replace '^taken:' -split ',' | Where-Object { $_ })
    }

    $Aliases.PSObject.Properties | ForEach-Object {
        $aliasName = $_.Name

        # ConvertTo-DFToolRecord guarantees { command; args[] } per alias.
        $aliasCmd  = $_.Value.command
        $aliasArgs = $_.Value.args

        if (-not $aliasCmd) { return }
        $ifFreeHere = $_.Value.PSObject.Properties['ifFree']?.Value
        # Another tool's: eza's ll stays when coreutils comes after it.
        $maker = $script:DFToolAliasMaker[$aliasName]
        if ($ifFreeHere -and $maker -and $maker -ne $Tool.name) { return }
        # DotForge's own la and ll only fill in where nothing else does.
        $existing = Get-Alias -Name $aliasName -Scope Global -ErrorAction Ignore
        $yours = -not $script:DFToolAliasesMade.Contains($aliasName) -and
            (($existing -and $existing.Source -ne 'DotForge') -or (Test-Path "function:global:$aliasName"))
        if ($ifFreeHere -and $yours) {
            Add-DFToolNote -Tool $Tool.name -Note "$aliasName isn't defined: you already have a $aliasName"
            return
        }
        if ($aliasName -in $taken) {
            Add-DFToolNote -Tool $Tool.name -Note "$aliasName isn't defined: a $aliasName program already exists"
            return
        }

        $null = $script:DFToolAliasesMade.Add($aliasName)
        $script:DFToolAliasMaker[$aliasName] = $Tool.name
        $script:DFToolAliasLine[$aliasName] = (@($aliasCmd) + @($aliasArgs)) -join ' '   # for whence
        if ($aliasArgs.Count -eq 0) {
            Set-Alias -Name $aliasName -Value $aliasCmd -Scope Global -Force
        } else {
            # A built-in alias (e.g. ls -> Get-ChildItem) outranks a
            # function of the same name in command resolution
            # (Alias > Function), so it would shadow the wrapper
            # function below. Remove the colliding global alias first.
            # -Force clears ReadOnly built-ins (cd, cp, rm, ...).
            if (Test-Path "Alias:\$aliasName") {
                Remove-Item "Alias:\$aliasName" -Force -ErrorAction SilentlyContinue
            }
            # DotForge's own la and ll: Remove-Item in a module removes only the module's copy, and the shell's would win.
            if ($existing) { Remove-Alias -Name $aliasName -Scope Global -Force -ErrorAction Ignore }
            $capturedCmd  = $aliasCmd
            $capturedArgs = $aliasArgs
            Set-Item -Path "function:global:$aliasName" -Value {
                & $capturedCmd @capturedArgs @args
            }.GetNewClosure()
        }
    }
}

# ---- Private/Register-DFToolSteps.ps1
#Requires -Version 7.2

# The per-session steps Invoke-DFSessionActivation runs: resolve role winners,
# register each tool, and report coreutils conflicts.

function Write-DFDefaultsRoleWarning {
    <#
    .SYNOPSIS
        Warns about Defaults entries that name an unknown role or a category (which has no winner).
    .PARAMETER Defaults
        The session Defaults hashtable.
    .PARAMETER RoleDb
        Role definitions (Get-DFRoleDb).
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][hashtable]$Defaults,
        [Parameter(Mandatory)][hashtable]$RoleDb
    )
    foreach ($roleName in @($Defaults.Keys)) {
        if (-not $RoleDb.ContainsKey($roleName)) {
            $suggestion = Get-DFFieldSuggestion -Name $roleName -Known ([string[]]$RoleDb.Keys)
            Write-Warning "DotForge: Defaults['$roleName'] names an unknown role — $(if ($suggestion) { "did you mean '$suggestion'? Ignoring it for now." } else { 'ignoring. See Get-DFRole for the list.' })"
        } elseif ($RoleDb[$roleName].kind -eq 'category') {
            Write-Warning "DotForge: Defaults['$roleName']: '$roleName' is a category, which has no winner — every member is configured. Ignoring."
        }
    }
}

function Get-DFRoleCandidates {
    <#
    .SYNOPSIS
        Builds a mapping of single-kind roles to their candidate tools in the registration set.
    .PARAMETER Tools
        The tools being registered in this call.
    .PARAMETER RoleDb
        Role definitions (Get-DFRoleDb).
    .PARAMETER Defaults
        The session Defaults hashtable (for optIn evaluation).
    .OUTPUTS
        System.Collections.Hashtable. Role name -> List[object] of candidate tools.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [AllowEmptyCollection()][object[]]$Tools = @(),
        [Parameter(Mandatory)][hashtable]$RoleDb,
        [hashtable]$Defaults = @{}
    )
    # One pass over the registration set builds role -> candidates; this runs
    # at every startup, so it avoids a pipeline per role. Topo-sorting an
    # empty set can hand back a lone $null, hence the null check.
    $candidatesByRole = @{}
    foreach ($tool in $Tools) {
        if (-not $tool) { continue }
        $available = $null
        foreach ($rp in $tool.roles.PSObject.Properties) {
            $roleName = $rp.Name
            if (-not $RoleDb.ContainsKey($roleName)) {
                # Stay quiet when no definitions loaded at all (Get-DFRoleDb already
                # warned), and for a legacy v1 role string, which was free-form.
                if ($RoleDb.Count -and -not $rp.Value.legacy) { Write-Warning "DotForge: $($tool.name) declares unknown role '$roleName' — ignored." }
                continue
            }
            if ($RoleDb[$roleName].kind -ne 'single') { continue }
            # optIn is generic role metadata: an optional member joins the
            # candidate set only when the user selected it for this role.
            if ($rp.Value.optIn -and $Defaults[$roleName] -ine $tool.name) { continue }
            if ($null -eq $available) { $available = Test-DFToolFound -Tool $tool }
            if (-not $available) { continue }
            if (-not $candidatesByRole.ContainsKey($roleName)) { $candidatesByRole[$roleName] = [System.Collections.Generic.List[object]]::new() }
            $candidatesByRole[$roleName].Add($tool)
        }
    }
    $candidatesByRole
}

function Select-DFRoleWinner {
    <#
    .SYNOPSIS
        Picks the winner object for one single-kind role among its candidates.
    .PARAMETER Role
        The single-kind role name.
    .PARAMETER Candidates
        The candidates for this role.
    .PARAMETER Preferred
        The tool name the user requested in Defaults for this role, or $null.
    .PARAMETER ToolDb
        The tool database (for membership checks of Defaults entries).
    .PARAMETER OnlyNamed
        Only Defaults fills this role, so nothing stands in for a wrong name.
    .OUTPUTS
        pscustomobject or $null. Role, Winner, Reason, Candidates, Ranked, Preferred.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Role,
        [AllowEmptyCollection()][object[]]$Candidates = @(),
        [string]$Preferred,
        [Parameter(Mandatory)][hashtable]$ToolDb,
        [switch]$OnlyNamed
    )
    $instead = if ($OnlyNamed) { 'no other tool takes its place' } else { 'using priority' }
    $winner = $null
    $reason = $null
    $chosen = $Preferred
    if (-not [string]::IsNullOrWhiteSpace($chosen)) {
        $chosenTool = $ToolDb[$chosen]
        if (-not $chosenTool) {
            # A role is only ever filled by a tool the user asked for.
            Write-Warning "DotForge: Defaults['$Role'] names '$chosen', which is not requested in Tools — $instead. Add '$chosen' to Tools to use it."
        } elseif (-not $chosenTool.roles.PSObject.Properties[$Role]) {
            $members = @(Get-DFRoleMember -Role $Role -Tools @($ToolDb.Values) | ForEach-Object { $_.name })
            Write-Warning "DotForge: Defaults['$Role'] names '$chosen', which is not a $Role tool (requested ones: $($members -join ', ')) — $instead."
        } else {
            # Report the tool's own spelling, not the user's (names compare case-insensitively).
            foreach ($c in $Candidates) { if ($c.name -eq $chosen) { $winner = $c.name; $reason = 'Defaults'; break } }
        }
    }
    if ($Candidates.Count -eq 0) { return $null }
    # Rank by priority (highest first), ties by name. An insertion sort over
    # the usual one to three candidates; no pipeline, since this runs at startup.
    $ranked = [System.Collections.Generic.List[object]]::new()
    foreach ($c in $Candidates) {
        $i = 0
        while ($i -lt $ranked.Count) {
            $o = $ranked[$i]
            $cp = $c.roles.$Role.priority
            $op = $o.roles.$Role.priority
            if ($cp -gt $op -or ($cp -eq $op -and [string]::Compare($c.name, $o.name, [System.StringComparison]::OrdinalIgnoreCase) -lt 0)) { break }
            $i++
        }
        $ranked.Insert($i, $c)
    }
    # The user's preferred member, when it is requested and really in the role.
    $preferredMember = if (-not [string]::IsNullOrWhiteSpace($chosen) -and $ToolDb[$chosen] -and
        $ToolDb[$chosen].roles.PSObject.Properties[$Role]) { $ToolDb[$chosen].name }
    if (-not $winner) {
        $winner = $ranked[0].name
        # The preferred tool is requested but unavailable: another requested
        # tool stands in, and the end-of-load notice says so.
        $reason = if ($preferredMember) { 'fallback' } elseif ($Candidates.Count -eq 1) { 'sole' } else { 'priority' }
    }
    $names = [string[]]@(foreach ($c in $Candidates) { $c.name })
    [array]::Sort($names, [System.StringComparer]::OrdinalIgnoreCase)
    [pscustomobject]@{
        Role       = $Role
        Winner     = $winner
        Reason     = $reason
        Candidates = $names
        Ranked     = [string[]]@(foreach ($c in $ranked) { $c.name })
        Preferred  = $preferredMember
    }
}

function Get-DFRoleWinners {
    <#
    .SYNOPSIS
        Chooses one winner per single-kind role for this registration.
    .DESCRIPTION
        Candidates are the tools in -Tools that declare the role and are
        installed (in a session, -Tools holds only the requested tools). A
        membership with roles.<role>.optIn true is a candidate only when
        Defaults[<role>] names that tool. The winner is the Defaults entry when
        it names a candidate (reason 'Defaults'). When the Defaults tool is
        requested but unavailable, the highest-priority candidate stands in
        (reason 'fallback', Preferred names the tool it stands in for).
        Otherwise the highest roles.<role>.priority wins, ties broken by name
        (reason 'priority', or 'sole' for a single candidate). A Defaults
        entry naming a tool that is not requested warns.
        A Defaults entry naming an unknown role or a non-member also warns. A tool
        declaring a role the definitions don't know warns and is ignored for
        it. Category roles and roles without candidates are left out. Never
        throws.
    .PARAMETER ToolDb
        The tool database (for membership checks of Defaults entries).
    .PARAMETER Tools
        The tools being registered in this call.
    .PARAMETER RoleDb
        Role definitions (Get-DFRoleDb).
    .PARAMETER Defaults
        The choices from the config. Default: this session's.
    .OUTPUTS
        System.Collections.Hashtable. Role name -> @{ Role; Winner; Reason; Candidates (by name); Ranked (by priority); Preferred }.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [Parameter(Mandatory)][hashtable]$ToolDb,
        [AllowEmptyCollection()][object[]]$Tools = @(),
        [hashtable]$RoleDb = (Get-DFRoleDb),
        [hashtable]$Defaults = (Get-DFConfig Defaults -Default @{})
    )
    $winners = @{}

    Write-DFDefaultsRoleWarning -Defaults $defaults -RoleDb $RoleDb

    $candidatesByRole = Get-DFRoleCandidates -Tools $Tools -RoleDb $RoleDb -Defaults $defaults

    foreach ($roleName in @($RoleDb.Keys)) {
        if ($RoleDb[$roleName].kind -ne 'single') { continue }
        $candidates = if ($candidatesByRole.ContainsKey($roleName)) { $candidatesByRole[$roleName] } else { @() }
        $winnerObject = Select-DFRoleWinner -Role $roleName -Candidates $candidates -Preferred $defaults[$roleName] -ToolDb $ToolDb -OnlyNamed:$RoleDb[$roleName].onlyNamed
        if ($winnerObject) {
            $winners[$roleName] = $winnerObject
        }
    }
    $winners
}

function Test-DFHasEntries {
    <#
    .SYNOPSIS
        True when a parsed JSON object (such as a role block's env or aliases) has at least one property.
    .PARAMETER Object
        The object, or $null.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([AllowNull()][object]$Object)
    $null -ne $Object -and @($Object.PSObject.Properties).Count -gt 0
}

function Invoke-DFToolRegistration {
    <#
    .SYNOPSIS
        Applies one installed tool's configuration: XDG, environment, the declared theme, aliases, picker, won roles, companion.
    .DESCRIPTION
        The per-tool body of Register-DFTool. For each role the tool won, its role
        block's env (through Set-DFEnv) and aliases are applied before the
        companion runs, and its role hook is called right after it (by
        Invoke-DFToolCompanion). For a role with behaviors, its aliases and
        pickers are built from the winner's flags (Get-DFRoleBehaviorAlias,
        Get-DFRolePicker). Roles it lost are skipped entirely. Anything a
        companion writes to the output stream passes through to the caller.
    .PARAMETER Tool
        The normalized tool record.
    .PARAMETER Context
        What the whole activation shares (Invoke-DFSessionActivation builds it):
          RoleWinners: Get-DFRoleWinners result.
          RoleDb: role definitions (Get-DFRoleDb).
          ToolsPath: the resolved Tools folder holding companions.
    .OUTPUTS
        None of its own.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][PSCustomObject]$Tool,
        [Parameter(Mandatory)][PSCustomObject]$Context
    )
    $RoleWinners = $Context.RoleWinners
    $RoleDb = $Context.RoleDb

    # Notes about values kept over this tool's own are rebuilt by every registration.
    Clear-DFEnvKeptNote -Tool $Tool.name
    Clear-DFToolNote -Tool $Tool.name
    Set-DFToolXdgConfig -Tool $Tool -Skip (Get-DFToolLinkedVar -Name $Tool.name)

    # Non-XDG settings apply regardless of xdg.method. Expand-DFXdgPath expands
    # ${XDG_*} and passes flag strings through byte-for-byte.
    if ($Tool.env) {
        foreach ($var in $Tool.env.PSObject.Properties) {
            Set-DFEnv -Name $var.Name -Value (Expand-DFXdgPath $var.Value) -Tool $Tool.name
        }
    }

    # A declared theme is resolved afresh on each registration (the config may
    # have changed), applied to theme.env, and cached for the companion and wrappers.
    if ($Tool.theme) {
        if ($script:DFSessionThemes -is [hashtable]) { $script:DFSessionThemes.Remove($Tool.name) }
        Set-DFToolThemeEnv -Tool $Tool -Theme (Get-DFToolTheme -Tool $Tool)
    }

    # A declared executable wrapper; custom ones are built by the companion (New-DFToolWrapper -Invoke).
    if ($Tool.wrapper -and -not $Tool.wrapper.custom) { New-DFToolWrapper -Tool $Tool }

    # A legacy (v1 "role" string) loser keeps v1 behavior: its top-level aliases
    # that the role reserves are left to the winner.
    $suppressed = @(foreach ($rp in $Tool.roles.PSObject.Properties) {
        $won = $RoleWinners[$rp.Name]
        if ($rp.Value.legacy -and $won -and $won.Winner -ne $Tool.name -and $RoleDb.ContainsKey($rp.Name)) {
            $RoleDb[$rp.Name].reserved.aliases
        }
    })
    $topAliases = $Tool.aliases
    if ($suppressed -and $topAliases) {
        $kept = [ordered]@{}
        foreach ($a in $topAliases.PSObject.Properties) {
            if ($a.Name -in $suppressed) { Write-Verbose "DotForge: $($Tool.name) alias '$($a.Name)' left to the winner of its role"; continue }
            $kept[$a.Name] = $a.Value
        }
        $topAliases = [pscustomobject]$kept
    }
    Register-DFToolAliases -Tool $Tool -Aliases $topAliases
    New-DFToolPickerFunction -Tool $Tool
    Add-DFTypedCommand -Tool $Tool -Typed $Tool.typed

    $wonRoles = @(Invoke-DFWonRoles -Tool $Tool -Context $Context)

    Invoke-DFToolCompanion -Tool $Tool -ToolsPath $Context.ToolsPath -WonRoles @($wonRoles)
}

function Invoke-DFWonRoles {
    <#
    .SYNOPSIS
        Applies the roles a tool won: each role block's env and aliases, or for a role with behaviors the aliases and pickers built from the winner's flags.
    .PARAMETER Tool
        The normalized tool record.
    .PARAMETER Context
        The activation context (RoleWinners, RoleDb).
    .OUTPUTS
        One { Role; Hook; HookRequired } per won role, for Invoke-DFToolCompanion.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][PSCustomObject]$Tool,
        [Parameter(Mandatory)][PSCustomObject]$Context
    )
    $RoleWinners = $Context.RoleWinners
    $RoleDb = $Context.RoleDb
    # Enumerate properties rather than .Name: on a tool with no roles,
    # member enumeration would yield a single $null.
    $roleNames = @(foreach ($rp in $Tool.roles.PSObject.Properties) { $rp.Name }) | Sort-Object
    foreach ($roleName in $roleNames) {
        $won = $RoleWinners[$roleName]
        if (-not $won -or $won.Winner -ne $Tool.name) { continue }
        $block = $Tool.roles.$roleName
        # An explicit Defaults choice overrides a value set outside DotForge; an auto-pick doesn't.
        $explicit = if ($won.Reason -eq 'Defaults') { "`$DFConfig.Defaults.$roleName is '$($won.Winner)'; using $($won.Winner)" }
        if ($block.env) {
            foreach ($var in $block.env.PSObject.Properties) {
                # ${DF_TOOL_EXE}: the winner's own executable path (see Resolve-DFToolExecutable).
                $value = [string]$var.Value
                if ($value.Contains('${DF_TOOL_EXE}')) { $value = $value.Replace('${DF_TOOL_EXE}', (ConvertTo-DFToolExePathToken -Tool $Tool)) }
                Set-DFEnv -Name $var.Name -Value (Expand-DFXdgPath $value) -Tool $Tool.name -ExplicitReason $explicit
            }
        }
        $roleDefinition = $RoleDb[$roleName]
        # Behaviors apply to a member that maps the role's words (flags). A legacy (v1
        # role string) record, or one written before the role had behaviors, keeps its
        # own aliases, so an existing setup never loses flags it had.
        $behaviors = $roleDefinition.behaviors -and -not $block.legacy -and $block.flags
        if ($behaviors) {
            # The role defines its aliases and pickers in words; the winner's flags fill them in.
            if (Test-DFHasEntries $block.aliases) {
                Write-Verbose "DotForge: $($Tool.name)'s own aliases for '$roleName' are ignored; the role defines them (behaviors)."
            }
            Register-DFToolAliases -Tool $Tool -Aliases (Get-DFRoleBehaviorAlias -RoleDefinition $roleDefinition -Block $block -Tool $Tool)
            foreach ($picker in Get-DFRolePicker -RoleDefinition $roleDefinition -Block $block -Tool $Tool) { Set-DFPickerFunction -Picker $picker }
            $built = Get-DFRoleBehaviorEnv -RoleDefinition $roleDefinition -Block $block -Tool $Tool
            foreach ($var in $built.Keys) { Set-DFEnv -Name $var -Value $built[$var] -Tool $Tool.name -ExplicitReason $explicit }
        } elseif ($block.aliases) {
            Register-DFToolAliases -Tool $Tool -Aliases $block.aliases
        }
        # Microsoft's own code in the profile takes the coreutils names, and you may have turned some off there.
        if ($block.typed -and -not @(Get-DFCoreutilsShadowSet).Count) { Add-DFTypedCommand -Tool $Tool -Typed $block.typed }
        [pscustomobject]@{
            Role         = $roleName
            Hook         = $roleDefinition.hook
            # An empty {} block is still an object, so count what it holds.
            HookRequired = -not ($behaviors -or (Test-DFHasEntries $block.env) -or (Test-DFHasEntries $block.aliases) -or
                $block.legacy -or $roleDefinition.emptyMembership)
        }
    }
}

function Write-DFConflictNotice {
    <#
    .SYNOPSIS
        Warns once, with the fix, when Coreutils for Windows shadows DotForge commands.
    .DESCRIPTION
        One consolidated warning rather than one per tool. Costs nothing when
        coreutils is absent, and stops once the conflict is resolved. Resolving
        it needs elevation and is the user's choice, so this only prints the
        commands. Says nothing once you released coreutils.
    .PARAMETER Tools
        The tool records whose command names to check (the session's active tools).
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param([AllowEmptyCollection()][object[]]$Tools = @())
    $conflicts = @(Get-DFCommandConflict -Tools $Tools -ErrorAction Ignore)
    if (-not $conflicts -or (Test-DFShadowReleased)) { return }
    $names = @($conflicts.Command | Sort-Object)
    $offers = @(Get-DFCommandOffer)
    $line = { param($Owner) "Commands = @{ $(@($names | ForEach-Object { "$_ = '$(& $Owner $_)'" }) -join '; ') }" }
    $theirs = & $line { $script:DFShadowTool }
    $ours = & $line { param($Name) ($offers | Where-Object { $_.Name -eq $Name -and $_.Owner -ne $script:DFShadowTool } | Select-Object -First 1)?.Owner ?? $script:DFOwnOwner }
    Write-Warning @"
DotForge: $($script:DFShadowTool)' code in your profile takes $($names -join ', ') before your other tools get them. Say in your config who should have them:
  your other tools:  $ours   then run $(Get-DFNextCommand -For NotSetUp -Name $script:DFShadowTool)
  $($script:DFShadowTool):         $theirs
"@
}

# ---- Private/Resolve-DFRequestedTools.ps1
#Requires -Version 7.2

function Resolve-DFRequestedTools {
    <#
    .SYNOPSIS
        Turns the Tools and ExcludeTools config lists into the session's request set.
    .DESCRIPTION
        Pure: names in, entries out. No tool record is read.
          1. Tools: +group expands to its members; a tool name stays itself
             (matched case-insensitively, returned in its canonical case).
             Each entry records what requested it ('Tools' or '+group'); a
             direct entry wins over a group. Duplicates collapse, first-seen
             order is kept.
          2. ExcludeTools (tools and +groups) mark matching entries Excluded;
             an exclusion always wins. Excluding something that wasn't
             requested warns.
        Unknown tools and groups warn ("did you mean") and are left out; they
        never stop the session.
        +manual and +managed come from this PC's record. They are read last, so
        a tool that Tools also names, or has in another group, counts as asked
        for by that.
    .PARAMETER Tools
        The Tools config list.
    .PARAMETER ExcludeTools
        The ExcludeTools config list.
    .PARAMETER GroupDb
        Get-DFGroupDb output.
    .PARAMETER RecordGroup
        Get-DFRecordGroup output, when the names come from the Tools setting:
        anywhere else those groups warn and are left out.
    .PARAMETER KnownTools
        Every tool name DotForge has a record for (canonical case).
    .PARAMETER Source
        Where the Tools names came from, for warnings. Default: 'Tools'.
    .OUTPUTS
        pscustomobject: Name, RequestedBy, Excluded.
    #>
    [CmdletBinding()]
    param(
        [AllowEmptyCollection()][string[]]$Tools = @(),
        [AllowEmptyCollection()][string[]]$ExcludeTools = @(),
        [Parameter(Mandatory)][System.Collections.IDictionary]$GroupDb,
        [System.Collections.IDictionary]$RecordGroup,
        [Parameter(Mandatory)][AllowEmptyCollection()][string[]]$KnownTools,
        [string]$Source = 'Tools'
    )

    $canonical = @{}   # case-insensitive name -> canonical name
    foreach ($t in $KnownTools) { $canonical[$t] = $t }
    $groupNames = [string[]]@($GroupDb.Keys)

    # Expands one list entry to canonical tool names, warning about unknowns.
    $expand = {
        param([string]$Entry, [string]$Where)
        $isGroup = $Entry.StartsWith('+')
        if (Test-DFRecordGroup $Entry) {
            if ($null -eq $RecordGroup -or $Where -eq 'ExcludeTools') { Write-Warning "DotForge: $Where names '$Entry', which only works in Tools, so it was left out."; return }
            foreach ($name in $RecordGroup[$Entry.Substring(1)].Tools) { if ($canonical.ContainsKey($name)) { $canonical[$name] } }
            return
        }
        if ($isGroup -and -not $GroupDb.Contains($Entry.Substring(1))) {
            $s = Get-DFFieldSuggestion -Name $Entry.Substring(1) -Known ($groupNames + [string[]]@(if ($RecordGroup) { $RecordGroup.Keys }))
            Write-Warning "DotForge: $Where names unknown group '$Entry'$(if ($s) { " — did you mean '+$s'?" } else { '.' }) Run Get-DFToolGroup to list groups."
            return
        }
        foreach ($name in @(Expand-DFGroupEntry -Entry $Entry -GroupDb $GroupDb)) {
            if ($canonical.ContainsKey($name)) { $canonical[$name] }
            elseif (-not $isGroup) {
                $s = Get-DFFieldSuggestion -Name $Entry -Known $KnownTools
                Write-Warning "DotForge: $Where names unknown tool '$Entry'$(if ($s) { " — did you mean '$s'?" } else { '.' })"
            }
        }
    }

    $entries = [ordered]@{}   # canonical name -> entry
    foreach ($item in @($Tools | Where-Object { -not (Test-DFRecordGroup $_) }) + @($Tools | Where-Object { Test-DFRecordGroup $_ })) {
        if (-not $item) { continue }
        $by = $item.StartsWith('+') ? $item : 'Tools'
        foreach ($name in @(& $expand $item $Source)) {
            if (-not $entries.Contains($name)) {
                $entries[$name] = [pscustomobject]@{ Name = $name; RequestedBy = $by; Excluded = $false }
            } elseif ($by -eq 'Tools') {
                $entries[$name].RequestedBy = 'Tools'
            }
        }
    }

    foreach ($item in $ExcludeTools) {
        if (-not $item) { continue }
        foreach ($name in @(& $expand $item 'ExcludeTools')) {
            if ($entries.Contains($name)) {
                $entries[$name].Excluded = $true
            } elseif (-not $item.StartsWith('+') -and -not ($RecordGroup -and $name -in $RecordGroup['managed'].Tools)) {
                # One that is set up here may be another tool's helper, and then this keeps it out.
                Write-Warning "DotForge: ExcludeTools names '$name', which is not requested in Tools."
            }
        }
    }

    $entries.Values
}

function Get-DFSessionRequest {
    <#
    .SYNOPSIS
        The tools your settings ask for: what a new shell loads, helpers aside.
    .DESCRIPTION
        Settings without a Tools line ask for the tools you installed by name
        (+manual). Tools = @() asks for none.
    .PARAMETER KnownTools
        Every tool name DotForge has a record for.
    .PARAMETER Config
        The settings. Default: this session's.
    .OUTPUTS
        Resolve-DFRequestedTools' entries.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][AllowEmptyCollection()][string[]]$KnownTools, [System.Collections.IDictionary]$Config = $script:DFSessionConfig)
    Resolve-DFRequestedTools -Tools @($Config['Tools'] ?? '+manual') -ExcludeTools @($Config['ExcludeTools']) `
        -GroupDb (Get-DFGroupDb) -RecordGroup (Get-DFRecordGroup) -KnownTools $KnownTools
}

function Get-DFLoadName {
    <#
    .SYNOPSIS
        Every tool a request loads, with the ones those need.
    .PARAMETER Request
        Request entries: Name, RequestedBy, Excluded.
    .PARAMETER ToolsPath
        Tools folder. Default: the module's Tools/.
    .PARAMETER Config
        The settings, for ExcludeTools. Default: this session's.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([AllowEmptyCollection()][object[]]$Request = @(), [string]$ToolsPath, [System.Collections.IDictionary]$Config = $script:DFSessionConfig)
    $names = @($Request | Where-Object { -not $_.Excluded } | ForEach-Object { $_.Name })
    if (-not $names) { return }
    $pathArgs = if ($ToolsPath) { @{ ToolsPath = $ToolsPath } } else { @{} }
    $toolDb = Import-DFToolDb -Name $names @pathArgs
    $records = [System.Collections.Generic.List[object]]::new()
    foreach ($record in @($toolDb.Values)) { $records.Add($record) }
    $null = Resolve-DFToolRequirements -Records $records -ToolDb $toolDb -RequestedBy @{} -Excluded @(Get-DFExcludedToolNames -Config $Config) @pathArgs
    $records.ToArray().name
}

function Expand-DFGroupEntry {
    <#
    .SYNOPSIS
        Expands one Tools/ExcludeTools entry: '+group' to its member names, a tool name to itself.
    .DESCRIPTION
        The one place a +group entry is expanded. An unknown group expands to
        nothing; names are returned as the group lists them, unchecked.
    .PARAMETER Entry
        A tool name or '+group'.
    .PARAMETER GroupDb
        Get-DFGroupDb output.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$Entry,
        [Parameter(Mandatory)][System.Collections.IDictionary]$GroupDb
    )
    if (-not $Entry.StartsWith('+')) { return $Entry }
    $group = $Entry.Substring(1)
    if ($GroupDb.Contains($group)) { $GroupDb[$group].Tools }
}

# ---- Private/Resolve-DFThemeName.ps1
#Requires -Version 7.2

function Resolve-DFThemeName {
    <#
    .SYNOPSIS
        Translates a canonical theme family name to a tool's native dialect
        using that tool's own themeMap. A pure, file-free translator.
    .DESCRIPTION
        If $ThemeMap contains a key equal to $Name (case-insensitive), returns
        the mapped dialect. Otherwise returns $Name unchanged — so a per-tool
        override that is the tool's own native name, or any non-canonical value,
        passes through to the sidecar's own built-in validation. A $null or
        empty map always passes through. The resolver never validates or falls
        back; that stays in the sidecars.
    .PARAMETER Name
        The configured theme name (from Get-DFConfiguredTheme's chain).
    .PARAMETER ThemeMap
        The target tool's themeMap object (canonical -> dialect), typically
        $DFCurrentTool.themeMap. May be $null.
    .OUTPUTS
        [string] the tool's dialect, or $Name unchanged.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][AllowEmptyString()][string]$Name,
        [pscustomobject]$ThemeMap
    )

    if ($null -ne $ThemeMap) {
        $prop = $ThemeMap.PSObject.Properties | Where-Object { $_.Name -ieq $Name } | Select-Object -First 1
        if ($prop) { return [string]$prop.Value }
    }
    $Name
}

# ---- Private/Resolve-DFToolExecutable.ps1
#Requires -Version 7.2

function Resolve-DFToolExecutable {
    <#
    .SYNOPSIS
        Returns the full path of a tool's executable, skipping copies its executableExclude patterns rule out.
    .DESCRIPTION
        Walks Get-Command <executable> -All (PATH order) and returns the first path
        that matches none of the tool's executableExclude globs (case-insensitive),
        or $null when none qualifies. Used only to expand ${DF_TOOL_EXE}; tool
        detection (Test-DFToolAvailable) ignores the exclusions.
    .PARAMETER Tool
        The normalized tool record.
    .OUTPUTS
        System.String, or nothing.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Tool)
    $exclude = @($Tool.PSObject.Properties['executableExclude']?.Value)
    foreach ($cmd in @(Get-Command $Tool.executable -All -CommandType Application -ErrorAction Ignore)) {
        $path = $cmd.Source
        if (-not $path) { continue }
        $skip = $false
        foreach ($pattern in $exclude) { if ($pattern -and $path -like $pattern) { $skip = $true; break } }
        if (-not $skip) { return $path }
    }
}

function ConvertTo-DFToolExePathToken {
    <#
    .SYNOPSIS
        The value ${DF_TOOL_EXE} expands to: the tool's resolved path with forward slashes, quoted when it holds a space, else its bare name.
    .DESCRIPTION
        Forward slashes keep sh -c based callers (git's pager handling) from
        treating backslashes as escapes; Windows programs accept them. With no
        qualifying copy, the executable name without .exe, which leaves the
        choice to PATH as before.
    .PARAMETER Tool
        The normalized tool record.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Tool)
    $path = Resolve-DFToolExecutable -Tool $Tool
    if (-not $path) { return [IO.Path]::GetFileNameWithoutExtension($Tool.executable) }
    $path = $path -replace '\\', '/'
    if ($path -match '\s') { "`"$path`"" } else { $path }
}

# ---- Private/Set-DFEnv.ps1
#Requires -Version 7.2

function Get-DFEnvState {
    <#
    .SYNOPSIS
        Returns this session's record of the environment variables DotForge wrote, warned about and kept.
    .DESCRIPTION
        Kept in a session global, not a $script: variable, so Import-Module
        DotForge -Force doesn't forget which values DotForge itself wrote.
        Written maps variable -> the value DotForge last wrote: a current value
        that differs was set outside DotForge (profile, parent shell, system
        environment). Warned holds the conflicts already reported this session.
        Kept maps tool -> variable -> a note naming the outside value kept over
        what the tool wanted (Get-DFEnvKeptNote).
    .OUTPUTS
        System.Collections.Hashtable. @{ Written = @{}; Warned = @{}; Kept = @{} }.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param()
    if ($global:DFEnvState -isnot [hashtable]) {
        $global:DFEnvState = @{ Written = @{}; Warned = @{}; Kept = @{} }
    }
    $global:DFEnvState
}

function Set-DFEnv {
    <#
    .SYNOPSIS
        Sets an environment variable for a tool, without overriding a value the user set outside DotForge.
    .DESCRIPTION
        The one precedence rule for every variable DotForge writes (xdg.vars,
        env, theme.env, role env, theme apply functions):
          1. The current value already equals -Value: nothing to do.
          2. The variable is unset, or still holds what DotForge last wrote: write it.
          3. It was set outside DotForge: keep it and note that for -Tool's
             status, unless -ExplicitReason says the user chose this value in
             DotForge's config (or by running a command). Then overwrite it and
             warn, once per session for each conflict, naming both settings;
             but an explicit value that begins with the current one only adds
             to it, so it is written without a warning.
        Writing or matching a variable drops the tool's kept note for it.
    .PARAMETER Name
        The variable.
    .PARAMETER Value
        The value to write (already expanded).
    .PARAMETER Tool
        The tool the value belongs to; a kept value is noted against it.
    .PARAMETER ExplicitReason
        Set when the user chose the value explicitly, e.g.
        "`$DFConfig.Defaults.pager is 'moar'; using moar". It completes the
        warning "<Name> was '<current>' but <reason>."
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][AllowEmptyString()][string]$Value,
        [Parameter(Mandatory)][string]$Tool,
        [string]$ExplicitReason
    )
    $state = Get-DFEnvState
    $current = [Environment]::GetEnvironmentVariable($Name, 'Process')
    if ($current -ceq $Value) {
        $state.Written[$Name] = $Value
        if ($state.Kept[$Tool]) { $state.Kept[$Tool].Remove($Name) }
        return
    }
    $setOutside = $current -and $state.Written[$Name] -cne $current
    if ($setOutside) {
        if (-not $ExplicitReason) {
            Write-Verbose "DotForge: keeping $Name='$current' (set outside DotForge) over $Tool's '$Value'."
            if (-not $state.Kept[$Tool]) { $state.Kept[$Tool] = [ordered]@{} }
            $state.Kept[$Tool][$Name] = "$Name kept as set outside DotForge ('$(Format-DFEnvValue $current)'); DotForge wanted '$(Format-DFEnvValue $Value)'"
            return
        }
        # Once per session: `. $PROFILE` re-runs the profile's own assignment,
        # and the same contradiction needs reporting only once.
        $conflict = "$Name|$current|$ExplicitReason"
        $adds = $Value.StartsWith($current, [StringComparison]::Ordinal)
        if (-not $adds -and -not $state.Warned.ContainsKey($conflict)) {
            $state.Warned[$conflict] = $true
            Write-Warning ("DotForge: $Name was '$(Format-DFEnvValue $current)' but $ExplicitReason.`n" +
                '  Remove one of the two settings to silence this.')
        }
    }
    [Environment]::SetEnvironmentVariable($Name, $Value, 'Process')
    $state.Written[$Name] = $Value
    if ($state.Kept[$Tool]) { $state.Kept[$Tool].Remove($Name) }
}

function Set-DFProcessVariable {
    <#
    .SYNOPSIS
        Sets a variable of this process, or removes it when the value is $null.
    .DESCRIPTION
        PowerShell hands $null to .NET as an empty text, which would leave the
        variable there, and empty. Some programs take that for a setting.
    .PARAMETER Name
        The variable.
    .PARAMETER Value
        Its value, or $null.
    .OUTPUTS
        None.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Changes only this process.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Name, [Parameter(Mandatory)][AllowNull()][AllowEmptyString()][object]$Value)
    [Environment]::SetEnvironmentVariable($Name, $(if ($null -eq $Value) { [NullString]::Value } else { [string]$Value }), 'Process')
}

function Test-DFEnvSetOutside {
    <#
    .SYNOPSIS
        Whether a location variable points somewhere of the user's own: set outside DotForge, to another place than DotForge's.
    .PARAMETER Name
        The variable. A path template (a key that names no variable) is never set.
    .PARAMETER Value
        The path DotForge would set.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][string]$Name, [Parameter(Mandatory)][AllowEmptyString()][string]$Value)
    if ($Name.StartsWith('${')) { return $false }
    $current = [Environment]::GetEnvironmentVariable($Name, 'Process')
    [bool]$current -and (Get-DFEnvState).Written[$Name] -cne $current -and (ConvertTo-DFPath $current) -ne (ConvertTo-DFPath $Value)
}

function Get-DFDesktopEnvSkip {
    <#
    .SYNOPSIS
        A tool's desktop variables that setup doesn't write, because desktop apps would then look somewhere the shell doesn't.
    .DESCRIPTION
        One whose location links to your existing data stays unset in the
        shell too, and one you set yourself in this shell keeps your value.
    .PARAMETER Tool
        A normalized tool record.
    .PARAMETER Linked
        Its variables whose location links to existing data.
    .OUTPUTS
        System.String per variable.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [AllowEmptyCollection()][string[]]$Linked = @())
    foreach ($want in @(Get-DFDesktopEnvExpected -Tool $Tool)) {
        if ($want.Name -in $Linked -or (Test-DFEnvSetOutside -Name $want.Name -Value $want.Value)) { $want.Name }
    }
}

function Get-DFEnvKeptNote {
    <#
    .SYNOPSIS
        Returns the notes for variables kept over what a tool wanted, in the order they were kept.
    .PARAMETER Tool
        The tool name.
    .OUTPUTS
        System.String[].
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param([Parameter(Mandatory)][string]$Tool)
    $notes = (Get-DFEnvState).Kept[$Tool]
    if ($notes) { [string[]]@($notes.Values) }
}

function Clear-DFEnvKeptNote {
    <#
    .SYNOPSIS
        Forgets a tool's kept-variable notes; each registration of the tool starts with this.
    .PARAMETER Tool
        The tool name.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Tool)
    (Get-DFEnvState).Kept.Remove($Tool)
}

function Format-DFEnvValue {
    <#
    .SYNOPSIS
        Shortens a variable's value for a message: over 60 characters keeps the first 57 and adds "...".
    .PARAMETER Value
        The value.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([AllowEmptyString()][AllowNull()][string]$Value)
    if ($Value.Length -gt 60) { $Value.Substring(0, 57) + '...' } else { $Value }
}

# ---- Private/Set-DFRoleFallback.ps1
#Requires -Version 7.2

function Set-DFRoleFallback {
    <#
    .SYNOPSIS
        Applies each single role's fallback env when no tool in the session fills the role.
    .DESCRIPTION
        A role in data/roles.json may name a fallback (pager: PAGER = more). It applies
        only when this activation picked no winner and no member is active in the session
        (a later Register-DFTool -Name for another tool must not undo an earlier winner).
        Written through Set-DFEnv, so a value set outside DotForge is kept.
    .PARAMETER RoleDb
        Get-DFRoleDb.
    .PARAMETER RoleWinners
        This activation's Get-DFRoleWinners result.
    .PARAMETER SessionTools
        The session's tool records (each role's members are found among them).
    .OUTPUTS
        System.String[]: the roles whose fallback was applied.
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param(
        [Parameter(Mandatory)][hashtable]$RoleDb,
        [Parameter(Mandatory)][hashtable]$RoleWinners,
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$SessionTools
    )
    [string[]]@(foreach ($role in $RoleDb.Values) {
        if (-not $role.fallback -or $RoleWinners.ContainsKey($role.name)) { continue }
        $active = @(Get-DFRoleMember -Role $role.name -Tools $SessionTools | Where-Object { Test-DFToolActive $_.name })
        if ($active) { continue }
        foreach ($var in $role.fallback.env.PSObject.Properties) {
            Set-DFEnv -Name $var.Name -Value ([string]$var.Value) -Tool "$($role.name) role"
        }
        $role.name
    })
}

# ---- Private/Set-DFRoleKeyHandler.ps1
#Requires -Version 7.2

# Chords DotForge bound this session, so registering a tool again doesn't mistake
# DotForge's own earlier binding for one the user made.
$script:DFBoundKeys = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)

function Set-DFRoleKeyHandler {
    <#
    .SYNOPSIS
        Binds a key-binding role's PSReadLine chord for its winner, keeping a binding the user made.
    .DESCRIPTION
        The history-search and path-insert roles bind only through this (it is
        their reserved code). When the chord already runs a custom handler that
        DotForge didn't bind this session, it is kept and the tool's status says
        so, unless Defaults names this tool for the role: then it is replaced
        with a warning. When PSReadLine isn't loaded (a redirected host, a
        VS Code task) nothing is bound, and PSReadLine isn't loaded for it.
    .PARAMETER Role
        The role name.
    .PARAMETER Chord
        The PSReadLine chord, e.g. 'Ctrl+r'.
    .PARAMETER Tool
        The winning tool's name.
    .PARAMETER Bind
        Binds the chord: Set-PSReadLineKeyHandler, or the tool's own option.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Role,
        [Parameter(Mandatory)][string]$Chord,
        [Parameter(Mandatory)][string]$Tool,
        [Parameter(Mandatory)][scriptblock]$Bind
    )
    # pwsh 7 always ships PSReadLine; an interactive console has already loaded it, a redirected host hasn't.
    if (-not (Get-Module -Name PSReadLine)) { return }
    $existing = Get-PSReadLineKeyHandler -Chord $Chord -ErrorAction Ignore | Select-Object -First 1
    if ($existing -and -not $script:DFBoundKeys.Contains($Chord) -and (Test-DFCustomKeyHandler -Handler $existing)) {
        $winner = if ($script:DFSessionRoleWinners) { $script:DFSessionRoleWinners[$Role] }
        if (-not ($winner -and $winner.Reason -eq 'Defaults')) {
            Add-DFToolNote -Tool $Tool -Note "kept your own $Chord binding, so $Tool doesn't bind it ($Role)"
            return
        }
        Write-Warning "DotForge: Defaults names $Tool for $Role; replacing your $Chord binding."
    }
    & $Bind
    [void]$script:DFBoundKeys.Add($Chord)
}

function Test-DFCustomKeyHandler {
    <#
    .SYNOPSIS
        True when a PSReadLine key handler is a custom one rather than a PSReadLine function.
    .PARAMETER Handler
        A Get-PSReadLineKeyHandler result.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)]$Handler)
    $readLine = 'Microsoft.PowerShell.PSConsoleReadLine' -as [type]
    if (-not $readLine) { return $false }
    $name = [string]$Handler.Function
    -not ($name -and $readLine.GetMethod($name))
}

# ---- Private/Set-DFToolXdgConfig.ps1
#Requires -Version 7.2

function Set-DFToolXdgConfig {
    <#
    .SYNOPSIS
        Applies one tool's xdg.method configuration: its variables, or a
        manual-instructions warning. Creates nothing.
    .DESCRIPTION
        Reads $Tool.xdg.method and dispatches accordingly: 'env' sets env
        vars from xdg.vars through Set-DFEnv (a value set outside DotForge is kept),
        each to the folder the machine record says the tool was set up with, else to its XDG default;
        'manual' warns with any instructions; 'wrapper' and 'default' are
        no-ops here (handled by a companion .ps1, or not needed at all). Folders
        and default config files are made by Install-DFTool, never here. A program
        folder setup recorded goes first on this shell's PATH: another copy, which
        can't be used, comes before it.
    .PARAMETER Tool
        The tool record (from the tool JSON database) to configure.
    .PARAMETER Skip
        Variables to leave unset: they point at the user's existing data, which the XDG location links to.
    .OUTPUTS
        None
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [PSCustomObject]$Tool,
        [AllowEmptyCollection()][string[]]$Skip = @()
    )

    $xdg = $Tool.xdg
    if (-not $xdg) { return }
    switch ($xdg.method) {
        'env' {
            # A tool's vars are defaults: a variable the user set outside DotForge
            # (profile, system) is kept, one DotForge wrote is updated (Set-DFEnv).
            $entry = (Get-DFMachineRecordState).Tools?[$Tool.name]
            $recorded = if ($entry) { $entry['locations'] }
            foreach ($var in @($xdg.vars?.PSObject.Properties)) {
                if (-not $var -or $var.Name -in $Skip) { continue }
                $location = if ($recorded) { $recorded[$var.Name] }
                if ($location -and $location['how'] -in 'link', 'program', 'inPlace') { continue }
                Set-DFEnv -Name $var.Name -Value $(if ($location) { $location['path'] } else { Expand-DFXdgPath $var.Value }) -Tool $Tool.name
            }
        }
        'manual' {
            Write-Warning "DotForge: $($Tool.name) requires manual XDG configuration.$(if ($xdg.instructions) { " $($xdg.instructions)" })"
        }
        'wrapper' {
            Write-Verbose "DotForge: $($Tool.name) xdg.method 'wrapper' — handled by companion .ps1"
        }
        'default' { } # tool already follows XDG natively — no env config needed
    }
}

# ---- Private/Start-DFModulePrewarm.ps1
#Requires -Version 7.2

function Start-DFModulePrewarm {
    <#
    .SYNOPSIS
        Fires a background job that imports each named module in its own
        throwaway runspace, purely to warm OS/CLR-level caches.
    .DESCRIPTION
        PowerShell-level session state -- loaded modules, defined functions,
        $global: variables -- is not shared across runspaces (confirmed
        empirically -- see docs/superpowers/specs/2026-09-05-startup-perf-audit.md
        Part 2), so the import performed here is never visible to the
        caller's session. This function's only purpose is the side effect of
        touching the module's files once before the caller's own (unchanged)
        Import-Module call reaches them -- that later, real import is then
        fast, due to already-warm OS/CLR-level caches (measured ~77%
        reduction on a representative module, reproduced 3/3).

        That isolation is at the PowerShell session-state level only.
        Start-ThreadJob runs its scriptblock on a thread inside the SAME
        process as the caller (unlike Start-Job, which is a separate
        process), so process-global .NET/CLR static state IS shared with
        the caller. A module whose import touches shared static/global .NET
        state -- not just PowerShell session state -- is not safe to point
        at this function: importing it here, concurrently with anything
        else touching that same static state, is a real (if narrow)
        concurrency risk. PSReadLine is the concrete example that prompted
        this note -- it keeps its key-handler dispatch table on a
        process-global static singleton, and PSFzf's import touches it. Any
        `Tools/<name>.json` can opt a tool's module out of prewarming
        entirely with a top-level `"prewarm": false` field (see
        `Tools/psreadline.json`, which sets it for exactly this reason);
        `Register-DFTool` excludes such tools from the module list it
        passes here.

        Nothing depends on this job succeeding, finishing before the caller
        continues, or running at all: a module that fails to import here is
        silently ignored (the caller's own real import will report any real
        failure normally), and a caller that never waits on the returned
        job simply gets today's synchronous-import cost for whichever
        modules the job didn't reach in time -- never worse than not
        calling this function at all. If Start-ThreadJob itself is
        unavailable (e.g. Microsoft.PowerShell.ThreadJob cannot be found),
        that failure is caught and this function returns $null, same as
        the empty-input case -- never worse than not calling this function
        at all.

        Assumes the named modules have no import-time side effects beyond
        session-local state (defining functions, format/type data, etc.) --
        true of Terminal-Icons/PSFzf/posh-git, this function's motivating
        callers. A module whose import writes files, calls the network, or
        otherwise mutates state outside its own session would have that
        side effect run twice (once here, discarded; once for real) if
        pointed at this function -- not a fit for that kind of module.
    .PARAMETER ModuleNames
        Module names to pre-import, e.g. @('Terminal-Icons', 'PSFzf'). May
        be empty.
    .OUTPUTS
        [System.Management.Automation.Job] the started background job, or
        $null when -ModuleNames is empty or Start-ThreadJob itself fails.
        Never call Receive-Job on it for its result -- there is nothing
        meaningful to receive, since the import happened in a runspace the
        caller can't see into. The caller should Remove-Job -Force it once
        done with its own work, whether or not the job has finished by then.
    .EXAMPLE
        Start-DFModulePrewarm -ModuleNames @('Terminal-Icons', 'PSFzf', 'posh-git')
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.Job])]
    param(
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [string[]]$ModuleNames
    )

    if (-not $ModuleNames) {
        return $null
    }

    try {
        Start-ThreadJob -ScriptBlock {
            param([string[]]$Names)
            foreach ($name in $Names) {
                try { Import-Module -Name $name -ErrorAction Stop } catch { }
            }
        } -ArgumentList (, $ModuleNames)
    } catch {
        # Start-ThreadJob itself failed (e.g. Microsoft.PowerShell.ThreadJob is
        # unavailable) -- degrade silently, same shape as the empty-input
        # early return above. The caller's own real Import-Module downstream
        # is unaffected either way; see .DESCRIPTION.
        $null
    }
}

# ---- Private/Test-DFToolAvailable.ps1
#Requires -Version 7.2

# What counts as a program or a module, for a load, the install commands and the status (Setup/DFToolInventory.ps1) alike.

$script:DFToolAvailability = @{}

function Test-DFToolFound {
    <#
    .SYNOPSIS
        Whether this shell finds a tool's program or module, going by everything its record says: Test-DFToolAvailable for a whole record.
    .PARAMETER Tool
        A normalized tool record.
    .PARAMETER Force
        Look again, whatever this session remembers.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [switch]$Force)
    Test-DFToolAvailable -Executable $Tool.executable -Type $Tool.type -AppAlias $Tool.appAlias -Force:$Force
}

function Test-DFToolAvailable {
    <#
    .SYNOPSIS
        Checks whether a tool's executable or module is available; "available" is remembered for the session.
    .DESCRIPTION
        Wraps Get-Command (exe-type tools) / Get-Module -ListAvailable
        (module-type tools) with a session-scoped cache keyed by type and
        name. Only a positive answer is remembered: an available tool is probed
        once per session, but a missing one is probed again on every call,
        because an earlier tool can put it on PATH mid-load (fnm puts node,
        npm and inshellisense's `is` on PATH only when its companion runs) and
        an install can add it mid-session. A missing tool costs one lookup per
        call, and only missing tools pay it.
    .PARAMETER Executable
        The executable name (exe-type tools) or module name (module-type
        tools) to check.
    .PARAMETER Type
        'exe' or 'module'. Defaults to 'exe'.
    .PARAMETER AppAlias
        The record's appAlias: which Windows apps with a file of this name are the tool, and which aren't. Code with a record calls Test-DFToolFound, which passes it.
    .PARAMETER Force
        Bypass the cache and re-probe.
    .EXAMPLE
        Test-DFToolAvailable -Executable 'ripgrep.exe'
        Returns $true if ripgrep.exe is on PATH.
    .EXAMPLE
        Test-DFToolAvailable -Executable 'PSFzf' -Type 'module'
        Returns $true if the PSFzf module is installed.
    .OUTPUTS
        [bool]
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)]
        [string]$Executable,

        [ValidateSet('exe', 'module')]
        [string]$Type = 'exe',

        [AllowNull()]
        [object]$AppAlias,

        [switch]$Force
    )

    $key = "$Type|$Executable"
    if (-not $Force -and $script:DFToolAvailability.ContainsKey($key)) {
        return $script:DFToolAvailability[$key]
    }

    $available = if ($Type -eq 'module') { Test-DFModuleOnPath -Name $Executable } else { Test-DFExecutableOnPath -Name $Executable -AppAlias $AppAlias }

    # Never remember "not installed": see .DESCRIPTION.
    if ($available) { $script:DFToolAvailability[$key] = $true }
    return $available
}

function Invoke-DFWithFreshAvailability {
    <#
    .SYNOPSIS
        Runs code that looks for every program again, and leaves what this session remembers as it was.
    .PARAMETER Do
        The code. It sees the variables of the function that calls this one.
    .OUTPUTS
        What the code returns.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][scriptblock]$Do)
    $remembered = $script:DFToolAvailability
    $script:DFToolAvailability = @{}
    try { & $Do } finally { $script:DFToolAvailability = $remembered }
}

function Test-DFExecutableOnPath {
    <#
    .SYNOPSIS
        Whether an executable is on PATH, by checking its exact candidate filenames in each PATH folder.
    .DESCRIPTION
        A cheaper stand-in for Get-Command when only "is it installed?"
        matters (about half the time per tool at startup). A name with an
        extension is looked up as is; a bare name also tries each PATHEXT
        extension (pipx is pipx.cmd from scoop, pipx.exe from pip). Folders
        that don't exist are skipped, and so is one written in quotes, because
        PowerShell finds nothing there. A rooted path is checked directly.
    .PARAMETER Name
        The executable, e.g. 'rg.exe' or 'pipx'.
    .PARAMETER PathValue
        The PATH to search. Default: $Env:Path.
    .PARAMETER PathExt
        Extensions a bare name may have. Default: $Env:PATHEXT.
    .PARAMETER AppAlias
        See Test-DFToolAvailable. An empty file that only opens the Store isn't the program; the search goes on. A load asks nothing else: it doesn't look whose app a file is.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][string]$Name,
        [string]$PathValue = $Env:Path,
        [string]$PathExt = $Env:PATHEXT,
        [AllowNull()][object]$AppAlias
    )
    if ([IO.Path]::IsPathRooted($Name)) { return [IO.File]::Exists($Name) }
    $names = if ([IO.Path]::HasExtension($Name)) { @($Name) }
             else { @($Name) + @("$PathExt" -split ';' | Where-Object { $_ } | ForEach-Object { $Name + $_ }) }
    foreach ($dir in "$PathValue" -split [IO.Path]::PathSeparator) {
        $dir = $dir.Trim()
        if (-not $dir -or $dir.Contains('"')) { continue }
        foreach ($n in $names) {
            $file = [IO.Path]::Combine($dir, $n)
            if ([IO.File]::Exists($file) -and (-not ${AppAlias}?.placeholder -or (Get-DFAppAliasKind -AppAlias $AppAlias -Path $file) -ne 'Placeholder')) { return $true }
        }
    }
    $false
}

function Test-DFModuleOnPath {
    <#
    .SYNOPSIS
        Whether a PowerShell module is installed, by looking for its files under each PSModulePath root.
    .DESCRIPTION
        A cheaper stand-in for Get-Module -ListAvailable (about a tenth of the
        time), which also reads every manifest it finds.
    .PARAMETER Name
        The module name.
    .PARAMETER ModulePath
        The module search path. Default: $Env:PSModulePath.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][string]$Name,
        [string]$ModulePath = $Env:PSModulePath
    )
    foreach ($root in "$ModulePath" -split [IO.Path]::PathSeparator) {
        $root = $root.Trim().Trim('"')
        if ($root -and (Test-DFModuleFolder -Path ([IO.Path]::Combine($root, $Name)))) { return $true }
    }
    $false
}

function Test-DFModuleFolder {
    <#
    .SYNOPSIS
        Whether a folder holds the module it's named after, by itself or in a folder for a version. An uninstall can leave an empty one.
    .PARAMETER Path
        The folder's full path, there or not.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][string]$Path)
    if (-not [IO.Directory]::Exists($Path)) { return $false }
    $name = [IO.Path]::GetFileName($Path)
    $extensions = '.psd1', '.psm1', '.dll', '.cdxml'
    foreach ($extension in $extensions) { if ([IO.File]::Exists([IO.Path]::Combine($Path, $name + $extension))) { return $true } }
    $folders = try { [IO.Directory]::GetDirectories($Path) } catch { @() }
    foreach ($folder in $folders) {
        if (-not ([IO.Path]::GetFileName($folder) -as [version])) { continue }
        foreach ($extension in $extensions) { if ([IO.File]::Exists([IO.Path]::Combine($folder, $name + $extension))) { return $true } }
    }
    $false
}

function Get-DFAppOfFile {
    <#
    .SYNOPSIS
        The Windows apps a file belongs to, when it's one of the empty files Windows makes to start an app.
    .DESCRIPTION
        Windows keeps such a file again in a folder named after its app, beside
        it. So the apps with a program of this name are known, without starting
        anything. PowerShell from the Store puts that folder itself on PATH.
    .PARAMETER Path
        The file's full path.
    .PARAMETER Publisher
        With the publisher, which makes the name unique: Microsoft.PowerShell_8wekyb3d8bbwe.
    .OUTPUTS
        System.String: the apps' names, such as Microsoft.PowerShell; none for any other file.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Path, [switch]$Publisher)
    if ([IO.FileInfo]::new($Path).Length) { return }
    $file = [IO.Path]::GetFileName($Path)
    $beside = [IO.Path]::GetDirectoryName($Path)
    $here = [IO.Path]::GetFileName($beside)
    # A folder named after an app: its name, and the 13 characters that stand for its publisher. The file can be in there already.
    $apps = if ($here -match '^[^_]+_[0-9a-z]{13}$') { $here } else {
        $folders = try { [IO.Directory]::GetDirectories($beside) } catch { @() }
        foreach ($folder in $folders) { if ([IO.File]::Exists([IO.Path]::Combine($folder, $file))) { [IO.Path]::GetFileName($folder) } }
    }
    foreach ($app in $apps) { if ($Publisher) { $app } else { $app -replace '_[^_]*$' } }
}

function Get-DFAppAliasKind {
    <#
    .SYNOPSIS
        What a copy of a program is when it's one of the empty files Windows makes to start an app, going by the tool's appAlias.
    .DESCRIPTION
        An app that appAlias doesn't name is another product, whose program
        only has the same file name.
    .PARAMETER AppAlias
        The normalized record's appAlias; empty for most tools.
    .PARAMETER Path
        The copy's full path.
    .OUTPUTS
        System.String: Own (an app that is the tool), Other (another product's), Launcher (may have no such program behind it), Placeholder (only opens the Store), or empty for a file that is no app's.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([AllowNull()][object]$AppAlias, [Parameter(Mandatory)][string]$Path)
    $apps = @(Get-DFAppOfFile -Path $Path)
    if (-not $apps) { return '' }
    foreach ($app in $apps) { foreach ($name in ${AppAlias}?.app) { if ($app -like $name) { return 'Own' } } }
    if (@($apps | Where-Object { $_ -notin ${AppAlias}?.placeholder -and $_ -notin ${AppAlias}?.launcher })) { return 'Other' }
    if (@($apps | Where-Object { $_ -in $AppAlias.launcher })) { 'Launcher' } else { 'Placeholder' }
}

# ---- Private/Test-DFToolNeedsSetup.ps1
#Requires -Version 7.2

function Test-DFToolNeedsSetup {
    <#
    .SYNOPSIS
        Whether a tool has anything to set up. One that hasn't loads without an entry in the machine record.
    .DESCRIPTION
        Read from its record: folders to make, files to copy, notes, git and
        desktop settings, checks, program folders to look in, a place where you may
        already have data, or a setup script. A load asks this only for a tool that has no entry.
    .PARAMETER Tool
        A normalized tool record.
    .PARAMETER ToolsPath
        The folder of a record that has none of its own.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [string]$ToolsPath)
    if ($Tool.xdg?.method -eq 'env' -and @($Tool.xdg.dirs | Where-Object { $_ })) { return $true }
    if ($Tool.setup -and ($Tool.setup.seed -or $Tool.setup.deploy -or $Tool.setup.gitConfig -or @($Tool.setup.notes | Where-Object { $_ }))) { return $true }
    if (@($Tool.desktop).Count -or @($Tool.desktopPath).Count -or @($Tool.verify).Count -or @($Tool.programFolders).Count) { return $true }
    if (@(Get-DFToolRelocation -Tool $Tool | Where-Object { $_.Native -and @($_.Native.paths | Where-Object { $_ }) })) { return $true }
    $folder = Get-DFToolFolder -Tool $Tool -Default $ToolsPath
    [bool]($folder -and [IO.File]::Exists((Join-Path $folder "$($Tool.name).setup.ps1")))
}

# ---- Private/Update-DFPathFromRegistry.ps1
#Requires -Version 7.2

function Get-DFRegistryPath {
    <#
    .SYNOPSIS
        Returns the persisted Machine and User PATH (what a new shell would get).
    .DESCRIPTION
        The test suite's loader sets the script variable DFTestRegistryPath, so
        no test finds the developer's own programs.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()
    $testPath = Get-Variable -Name DFTestRegistryPath -Scope Script -ValueOnly -ErrorAction Ignore
    if ($null -ne $testPath) { return $testPath }
    @([Environment]::GetEnvironmentVariable('Path', 'Machine'), [Environment]::GetEnvironmentVariable('Path', 'User')) -join [IO.Path]::PathSeparator
}

function Update-DFPathFromRegistry {
    <#
    .SYNOPSIS
        Appends PATH entries an installer wrote to the registry, so this shell finds new tools without a restart.
    .DESCRIPTION
        Only entries the session lacks are added, at the end, through
        Add-DFToPath. Nothing is removed or reordered, so session-only entries
        (fnm's multishell folder, a venv) survive.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param()
    $sep = [IO.Path]::PathSeparator
    $have = @($Env:Path -split $sep | Where-Object { $_ } | ForEach-Object { $_.TrimEnd('\', '/') })
    foreach ($p in (Get-DFRegistryPath) -split $sep) {
        $p = [Environment]::ExpandEnvironmentVariables($p.Trim())
        if ($p -and $p.TrimEnd('\', '/') -notin $have) {
            Add-DFToPath $p
            $have += $p.TrimEnd('\', '/')
        }
    }
}

# ---- Private/Update-DFPowerShellHelp.ps1
#Requires -Version 7.2

function Update-DFPowerShellHelp {
    <#
    .SYNOPSIS
        Updates PowerShell's help files for all modules. The only place that calls Update-Help; tests replace that command.
    .DESCRIPTION
        Never throws: any number of problems gives one warning. Update-Help
        passes over modules that declare no downloadable help, but reports an
        error for one whose help is missing online or in another language, and
        for many modules that is normal. Being offline looks the same, so the
        warning names both, and what PowerShell reported is shown with -Verbose. Without a
        scope, PowerShell saves help for the current user, which needs no
        administrator rights.
    .PARAMETER Cmdlet
        Update-DFModule's $PSCmdlet: its ShouldProcess asks first. Any type, so a test can answer.
    .OUTPUTS
        None.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Asks through its caller''s ShouldProcess.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSShouldProcess', '', Justification = 'The ShouldProcess it calls is its caller''s.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][object]$Cmdlet)
    # Update-Help's own -WhatIf still goes online for each module, so it isn't called at all then.
    if (-not $Cmdlet.ShouldProcess("PowerShell's help files for all modules", 'Update help')) { return }
    $problems = @()
    try {
        # Already asked, so PowerShell's command doesn't ask again for each module.
        Microsoft.PowerShell.Core\Update-Help -Confirm:$false -ErrorAction SilentlyContinue -ErrorVariable problems
    } catch {
        Write-Warning "DotForge: help wasn't updated: $($_.Exception.Message)"
        return
    }
    if (-not $problems) { return }
    foreach ($problem in $problems) { Write-Verbose "DotForge: help update: $problem" }
    Write-Warning 'DotForge: some or all help files were not updated. That is common, because many modules have no downloadable help, but it also happens when you are offline. -Verbose shows the details.'
}

# ---- Private/Write-DFDevBuildNotice.ps1
#Requires -Version 7.2

function Write-DFDevBuildNotice {
    <#
    .SYNOPSIS
        Says, when a session starts, that this DotForge is a private developer build.
    .DESCRIPTION
        Dev builds come from build/Publish-DFLocal.ps1 (version <next patch>-dev<timestamp>,
        installed from a local gallery). One line at session start keeps you from
        forgetting you are running one. Gallery releases (stable or 'preview') and
        DotForge run from source files (no module, as in tests) say nothing.
    .PARAMETER Version
        The module version. Default: the loaded DotForge module's.
    .PARAMETER Prerelease
        The prerelease label. Default: the loaded DotForge module's.
    .PARAMETER Location
        Where the module is installed. Default: the loaded DotForge module's folder.
    .OUTPUTS
        None. Writes one line to the host.
    #>
    [CmdletBinding()]
    param(
        [string]$Version = $ExecutionContext.SessionState.Module.Version,
        [string]$Prerelease = $ExecutionContext.SessionState.Module.PrivateData.PSData.Prerelease,
        [string]$Location = $ExecutionContext.SessionState.Module.ModuleBase
    )
    if ($Prerelease -notlike 'dev*') { return }
    Write-Host "DotForge $Version-$Prerelease`: developer build, not a Gallery release ($Location)" -ForegroundColor DarkYellow
}

# ---- Private/Write-DFInstallPlan.ps1
#Requires -Version 7.2

function Write-DFInstallPlan {
    <#
    .SYNOPSIS
        Prints an install plan: stages, manager batches, feeds to add, elevation, sources a record avoids, what to know about a package, and gaps.
    .PARAMETER Plan
        From New-DFInstallPlan.
    .PARAMETER NeededBy
        Name -> the tools it only comes along for.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Plan, [hashtable]$NeededBy = @{})
    foreach ($s in $Plan.Stages) {
        $parts = @(foreach ($b in $s.Batches) {
            $feeds = @($b.Items | Where-Object { $_.Ref.Feed } | ForEach-Object { "+ feed '$($_.Ref.Feed.name)' ($($_.Ref.Feed.url))" } | Select-Object -Unique)
            $elev = if ($b.Elevation) { " (needs admin: $($b.Elevation.Detail))" } else { '' }
            "$($b.Manager.name)$elev`: $((@($feeds) + @($b.Items | ForEach-Object { "$($_.Tool) ($($_.Ref.Id))$(if ($NeededBy[$_.Tool]) { ", needed by $($NeededBy[$_.Tool] -join ', ')" })" })) -join ' · ')"
        })
        $parts += @($s.Provided | ForEach-Object { "$($_.Tool) (comes with $($_.ProvidedBy))" })
        Write-Host ("  stage {0}  {1}" -f $s.Number, ($parts -join "`n           "))
    }
    # A source the tool's record avoids, used because the user named it or nothing else has the tool.
    foreach ($item in @($Plan.Stages | ForEach-Object { $_.Batches } | ForEach-Object { $_.Items } | Where-Object { $_.AvoidReason })) {
        Write-Host "  note: $($item.Tool) from $($item.Source): $($item.AvoidReason)" -ForegroundColor Yellow
    }
    foreach ($item in @($Plan.Stages | ForEach-Object { $_.Batches } | ForEach-Object { $_.Items } | Where-Object { ${_}?.Ref.Note })) {
        Write-Host "  note: $($item.Tool): $($item.Ref.Note)" -ForegroundColor Yellow
    }
    foreach ($g in $Plan.Gaps) {
        Write-Host "  not installed: $($g.Tool) — $($g.Reason)$(if ($g.Dependents) { "; also waiting: $($g.Dependents -join ', ')" })" -ForegroundColor Yellow
    }
}

function Get-DFInstallGapResult {
    <#
    .SYNOPSIS
        Turns a plan's gaps into result rows (Result 'Gap', and 'Skipped' for the tools waiting on one).
    .PARAMETER Plan
        From New-DFInstallPlan.
    .OUTPUTS
        PSCustomObject[].
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Plan)
    foreach ($g in $Plan.Gaps) {
        [pscustomobject]@{ Tool = $g.Tool; Result = 'Gap'; Detail = "$($g.Reason)$(if ($g.Dependents) { "; also waiting: $($g.Dependents -join ', ')" })" }
        foreach ($d in $g.Dependents) { [pscustomobject]@{ Tool = $d; Result = 'Skipped'; Detail = "waits on $($g.Tool)" } }
    }
}

function Set-DFInstallActivationResult {
    <#
    .SYNOPSIS
        Marks the installed or set up tools the session couldn't load as NotActive, with the reason from their status.
    .PARAMETER Result
        Rows from Invoke-DFInstallPlan, after Register-DFTool ran for the installed ones. Changed in place.
    .OUTPUTS
        None.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Changes only the in-memory rows.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Result)
    foreach ($row in $Result | Where-Object Result -in 'Installed', 'SetUp', 'Ready') {
        $status = if ($script:DFSessionStatus) { $script:DFSessionStatus[$row.Tool] }
        if (-not $status -or $status.State -notin 'Blocked', 'Failed', 'NotSetUp', 'NeedsAdoption') { continue }
        $row.Detail = "$(if ($row.Result -eq 'Installed') { 'installed ' })$($row.Detail), but $($status.State): $($status.Detail)"
        $row.Result = 'NotActive'
    }
}

function Write-DFInstallSummary {
    <#
    .SYNOPSIS
        Prints one line per result group: installed, installed but not active, failed (with output), skipped, not found, gaps.
    .PARAMETER Result
        Rows from Invoke-DFInstallPlan and Get-DFInstallGapResult.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param([AllowEmptyCollection()][object[]]$Result = @())
    foreach ($g in $Result | Group-Object Result) {
        Write-Host "  $($g.Name): $(@($g.Group | ForEach-Object { if ($_.Result -in 'Installed', 'SetUp', 'Ready') { $_.Tool } else { "$($_.Tool) ($($_.Detail))" } }) -join ', ')"
    }
}

# ---- Private/Write-DFRemoveLeftover.ps1
#Requires -Version 7.2

function Get-DFManagerPackage {
    <#
    .SYNOPSIS
        The package ids a package manager still has installed; nothing for a tool that isn't a manager.
    .PARAMETER Manager
        A tool record.
    .PARAMETER ToolsPath
        The Tools folder (for Tools/<manager>.manage.ps1).
    .PARAMETER ToolDb
        Every tool record, for the variables of the tools the manager requires.
    .OUTPUTS
        System.String[]. '?' stands for a block that can't list what it installed, or whose list failed.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([pscustomobject]$Manager, [string]$ToolsPath = (Join-Path $PSScriptRoot '../Tools'), [hashtable]$ToolDb = @{})
    if (-not $Manager -or -not $Manager.installs) { return }
    Import-DFManagerOps -Manager $Manager -ToolsPath $ToolsPath
    foreach ($block in $Manager.installs) {
        # A block with no list can't say what it holds: count that as "something".
        if (-not $block.list) { '?'; continue }
        $cache = @{}
        Get-DFManagerInstalled -Manager $Manager -Block $block -Cache $cache -ToolDb $ToolDb | ForEach-Object { $_.Id }
        if (@($cache.Keys) -like '*|failed') { '?' }
    }
}

function Set-DFRemovedToolStatus {
    <#
    .SYNOPSIS
        Marks a removed tool Missing in this session's status ("removed by Remove-DFTool").
    .PARAMETER Name
        The tool.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Name)
    if (-not $script:DFSessionStatus) { return }
    $requestedBy = if ($script:DFSessionStatus.Contains($Name)) { $script:DFSessionStatus[$Name].RequestedBy }
    $script:DFSessionStatus[$Name] = New-DFToolStatus -Name $Name -State Missing -RequestedBy $requestedBy -Detail 'removed by Remove-DFTool'
}

function Write-DFRemoveLeftover {
    <#
    .SYNOPSIS
        Lists what a removed tool left behind: seeded config files, recorded setup changes, and its Tools entry.
    .DESCRIPTION
        DotForge removes only the package. Seeded files are listed when they
        still exist; setup changes are listed as the tool's setup recorded
        them (core doesn't know how to undo them). What DotForge didn't make,
        or may not have, is never called its own. The setup record itself is
        kept, so a reinstall doesn't run setup again.
    .PARAMETER Tool
        The removed tool's record.
    .OUTPUTS
        None. Writes to the host.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool)
    $lines = [System.Collections.Generic.List[string]]::new()
    $tools = (Get-DFMachineRecordState).Tools
    $artifacts = @(if ($tools -and $tools.ContainsKey($Tool.name)) { $tools[$Tool.name]['artifacts'] | Where-Object { $_ } })
    if ($Tool.setup.seed) {
        foreach ($seed in $Tool.setup.seed.PSObject.Properties) {
            $path = ConvertTo-DFPath (Expand-DFXdgPath $seed.Name)
            if (-not (Test-Path -LiteralPath $path)) { continue }
            $noted = $artifacts | Where-Object { $_['type'] -eq 'seed' -and $_['path'] -eq $path } | Select-Object -First 1
            $lines.Add("$(if ($noted -and (Get-DFPieceOrigin -Artifact $noted) -eq 'Made') { 'config file DotForge seeded' } else { 'config file' }): $path")
        }
    }
    foreach ($artifact in $artifacts) {
        if ($artifact['type'] -eq 'deployed' -and (Test-Path -LiteralPath $artifact['path'])) {
            $origin = Get-DFPieceOrigin -Artifact $artifact
            $lines.Add($(if ($origin -eq 'Made') { "file DotForge copied: $($artifact['path'])" } else { "file: $($artifact['path']) ($(Format-DFPieceOrigin -Origin $origin -Tool $Tool.name))" }))
        }
        if ($artifact['type'] -eq 'gitConfig' -and -not $artifact['role'] -and (Get-DFGitSetting -Name $artifact['name']).Value -eq $artifact['value']) {
            $lines.Add("git setting DotForge made: $($artifact['name']) = $($artifact['value']); remove it with: git config --global --unset $($artifact['name'])")
        }
    }
    $record = (Get-DFToolSetupState).PSObject.Properties[$Tool.name]?.Value
    foreach ($action in @(${record}?.actions | Where-Object { $_ })) {
        # Type first, then the other fields by name: a setup script's hashtable has no stable order.
        $fields = @($action.PSObject.Properties | Where-Object Name -notin 'type', 'made', 'created' | Sort-Object Name | ForEach-Object { "$($_.Name)=$($_.Value)" })
        $text = @($action.PSObject.Properties['type']?.Value) + $fields -join ' '
        # A change of a kind DotForge doesn't know is its script's own.
        $artifact = if ($action -is [System.Management.Automation.PSCustomObject]) { ConvertTo-DFSetupArtifact -Action $action }
        $origin = if ($artifact -and $artifact['type'] -ne 'setupAction') { Get-DFPieceOrigin -Artifact $artifact } else { 'Made' }
        if ($origin -in 'Gone', 'Unreachable') { continue }
        $lines.Add($(if ($origin -eq 'Made') { "change its setup made: $text" } else { "$text ($(Format-DFPieceOrigin -Origin $origin -Tool $Tool.name))" }))
    }
    if ($Tool.name -in @(Get-DFConfig Tools)) { $lines.Add("remove '$($Tool.name)' from Tools in your profile") }
    elseif ($script:DFSessionStatus -and "$($script:DFSessionStatus[$Tool.name]?.RequestedBy)" -like '+*' -and -not (Test-DFRecordGroup $script:DFSessionStatus[$Tool.name].RequestedBy)) { $lines.Add("add '$($Tool.name)' to ExcludeTools in your profile (a group requests it)") }
    Write-Host "DotForge removed $($Tool.name). Left behind:"
    foreach ($line in $lines) { Write-Host "  $line" }
    Write-Host '  its aliases and functions stay until you open a new shell'
}

function Remove-DFToolLinkSet {
    <#
    .SYNOPSIS
        Removes the links DotForge made for a removed tool (never what they point to, and never a link of yours) and its ownership entry.
    .PARAMETER Name
        The removed tool.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Name)
    $ownership = Read-DFToolOwnership
    if ($null -eq $ownership -or -not $ownership.ContainsKey($Name)) { return }
    foreach ($artifact in (Get-DFMachineRecordState).Tools[$Name]['artifacts']) {
        if ($artifact -and $artifact['type'] -eq 'link' -and (Get-DFPieceOrigin -Artifact $artifact) -eq 'Made') { Remove-DFToolLink -Path $artifact['path'] }
    }
    $ownership.Remove($Name)
    Save-DFToolOwnership -Ownership $ownership -Name $Name
    Set-DFToolLinkState -Name $Name
}

# ---- Private/Write-DFRoleNotice.ps1
#Requires -Version 7.2

function Write-DFRoleNotice {
    <#
    .SYNOPSIS
        Warns when DotForge had to guess the winner of an exclusive role.
    .DESCRIPTION
        For each exclusive role whose winner was chosen by priority (two or more
        candidates and no usable $DFConfig.Defaults entry), warns once naming the
        winner and the line that picks another tool. "Once" is per candidate set,
        recorded in <XDG state>/dotforge/role-state.json, so installing another
        candidate warns again. An unreadable state file counts as empty; a failed
        write is ignored. Never throws.
    .PARAMETER RoleWinners
        Get-DFRoleWinners result.
    .PARAMETER RoleDb
        Role definitions (Get-DFRoleDb).
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][hashtable]$RoleWinners,
        [hashtable]$RoleDb = (Get-DFRoleDb)
    )
    $guessed = @($RoleWinners.Values | Where-Object {
        $_.Reason -eq 'priority' -and $RoleDb.ContainsKey($_.Role) -and $RoleDb[$_.Role].exclusive
    })
    if (-not $guessed) { return }

    $stateFile = Join-Path (Get-DFXdgPath State) 'dotforge' 'role-state.json'
    $state = @{}
    if (Test-Path -LiteralPath $stateFile -PathType Leaf) {
        try { $state = Get-Content -LiteralPath $stateFile -Raw -ErrorAction Stop | ConvertFrom-Json -AsHashtable -ErrorAction Stop } catch { $state = @{} }
        if ($state -isnot [hashtable]) { $state = @{} }
    }

    $changed = $false
    foreach ($w in $guessed | Sort-Object Role) {
        $key = $w.Candidates -join ','
        if ($state[$w.Role] -eq $key) { continue }
        # Suggest the runner-up by priority (Ranked), not the alphabetically first.
        $order = if ($w.PSObject.Properties['Ranked'] -and $w.Ranked) { $w.Ranked } else { $w.Candidates }
        $other = $order | Where-Object { $_ -ne $w.Winner } | Select-Object -First 1
        Write-Warning ("DotForge: $($w.Candidates -join ', ') can each fill the $($w.Role) role; using $($w.Winner). " +
            "Choose with `$DFConfig.Defaults = @{ '$($w.Role)' = '$other' }")
        $state[$w.Role] = $key
        $changed = $true
    }
    if ($changed) {
        try { Write-DFFileAtomic -Path $stateFile -Value ($state | ConvertTo-Json) } catch { Write-Verbose "DotForge: could not save role state: $($_.Exception.Message)" }
    }
}

# ---- Public/Add-DFToPath.ps1
#Requires -Version 7.2

function Add-DFToPath {
    <#
    .SYNOPSIS
        Adds a directory to $Env:Path with normalization and deduplication.
    .DESCRIPTION
        Normalizes the path with ConvertTo-DFPath (native separators, no '.'/'..',
        no trailing separator), deduplicates it against every existing PATH entry
        (compared in the same normalized form), and appends it when not already
        present. With -Prepend it is placed first, and any existing copy further
        down is removed so the directory appears exactly once.

        Only the current session's $Env:Path changes; nothing is written to the
        user or machine PATH in the registry. To keep the change, call this from
        your profile. The directory does not need to exist.

        Relative paths, including '~\...', are rejected with a warning rather than
        resolved against the current directory: pass "$HOME\..." instead. An empty
        value is silently ignored. All DotForge PATH additions use this function.
    .PARAMETER Dir
        Absolute path of the directory to add. Empty or null does nothing; a
        relative path writes a warning and does nothing.
    .PARAMETER Prepend
        Put the directory at the front of PATH, so its executables win over
        same-named ones later in PATH. Default: append to the end.
    .EXAMPLE
        Add-DFToPath 'C:\tools\bin'

        Appends C:\tools\bin to the current session PATH if not already present.
    .EXAMPLE
        Add-DFToPath 'C:\tools\bin' -Prepend

        Inserts C:\tools\bin at the front of PATH so it takes priority.
    .OUTPUTS
        None. Changes $Env:Path for the current session.
    .LINK
        https://github.com/avodahrwx/DotForge/blob/main/docs/guide/pickers-and-helpers.md
    #>
    [CmdletBinding()]
    param(
        [Parameter(Position = 0)]
        [string]$Dir,
        [switch]$Prepend
    )

    if (-not $Dir) { return }

    if (-not [IO.Path]::IsPathRooted($Dir)) {
        Write-Warning "Add-DFToPath: '$Dir' is not an absolute path — skipped."
        return
    }

    $normalized = ConvertTo-DFPath $Dir

    $existing = ($Env:Path -split [IO.Path]::PathSeparator) |
        Where-Object { $_ -and [IO.Path]::IsPathRooted($_) } |
        ForEach-Object { try { ConvertTo-DFPath $_ } catch { $_ } }

    if ($Prepend) {
        $remaining = ($Env:Path -split [IO.Path]::PathSeparator) | Where-Object {
            if (-not $_ -or -not [IO.Path]::IsPathRooted($_)) { return $true }
            try { (ConvertTo-DFPath $_) -ne $normalized } catch { $true }
        }
        $Env:Path = (@($normalized) + @($remaining)) -join [IO.Path]::PathSeparator
        return
    }

    if ($normalized -notin $existing) {
        $Env:Path += [IO.Path]::PathSeparator + $normalized
    }
}

# ---- Public/Complete-DFToolSetup.ps1
#Requires -Version 7.2

function Complete-DFToolSetup {
    <#
    .SYNOPSIS
        Records that a tool's one-time setup has completed successfully.
    .DESCRIPTION
        Call this from a Tools/<name>.setup.ps1 companion as its own last
        line, only once the script's work has actually succeeded. Merges an
        entry for -Name into the machine record,
        $XDG_STATE_HOME/dotforge/tools.json, recording the UTC time it
        ran and what it changed (-Actions).

        Register-DFTool checks this state before dot-sourcing a tool's
        Tools/<name>.setup.ps1 again, so once an entry exists for a tool, its
        setup script is skipped on every future Register-DFTool call --
        forever, until the record is deleted or the entry is removed.
        Notes added with Add-DFToolSetupNote (or declared in setup.notes) are
        recorded with it and printed once at the end of the load. See
        docs/superpowers/specs/2026-09-04-tool-setup-lifecycle-design.md.
    .PARAMETER Name
        The tool name this setup record belongs to (matches the "name" field
        in the tool's Tools/<name>.json).
    .PARAMETER Actions
        Objects describing what the setup changed. DotForge knows two kinds:
        @{ type = 'gitConfigInclude'; path = '...'; made = $true } and
        @{ type = 'seedConfig'; path = '...'; created = $true }. Say $false
        when the line or file was there already: then it's the user's, and
        DotForge never changes or removes it. Left out, it counts as not
        known, which is treated the same. When setup runs again, what was
        noted the first time stays. Any other object is recorded as it is.
        Defaults to an empty array.
    .EXAMPLE
        Complete-DFToolSetup -Name 'delta' -Actions @(
            @{ type = 'gitConfigInclude'; path = $resolvedIncludePath; made = $added }
        )

        Records that delta's setup ran, and whether it added the line or found it there.
    .EXAMPLE
        Complete-DFToolSetup -Name 'mdv'

        Records that mdv's setup ran, with no actions to report.
    .OUTPUTS
        None. Writes $XDG_STATE_HOME\dotforge\tools.json (atomically,
        through a temp file). Throws, and writes nothing, when that file
        exists but can't be read.
    .LINK
        https://github.com/avodahrwx/DotForge/blob/main/docs/guide/writing-a-tool.md
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Name,
        [object[]]$Actions = @()
    )
    $refusal = Get-DFInputRefusal -Invocation $MyInvocation -Name $Name
    if ($refusal) { Write-Error $refusal; return }

    $setup = [PSCustomObject]@{
        ranAt   = (Get-Date).ToUniversalTime().ToString('o')
        actions = @(@(Get-DFPendingSeedAction -Name $Name) + @($Actions))
        notes   = [string[]]@(Get-DFPendingSetupNote -Name $Name)
    }
    Update-DFMachineRecord {
        param([hashtable]$Tools)
        Set-DFEntrySetup -Entry (Get-DFMachineRecordEntry -Tools $Tools -Name $Name) -Setup $setup
    }
    Clear-DFPendingSeedAction -Name $Name
    Publish-DFSetupNote -Name $Name
}

# ---- Public/DFAliases.ps1
#Requires -Version 7.2

# Aliases for commands in the on-demand modules (DotForge.Catalog, DotForge.Helpers).
# They are defined here, in the startup core, so they exist from the first prompt:
# an alias exported by a module that has not loaded yet loses to a program of the
# same name on PATH (env, which, touch). Calling one resolves its target
# function, which makes PowerShell load that module.

Set-Alias -Name trifle -Value Find-DFPackage
Set-Alias -Name tcats -Value Get-DFCategoryList
Set-Alias -Name ftrifle -Value Select-DFPackage
Set-Alias -Name yank -Value Copy-DFToClipboard
Set-Alias -Name put -Value Get-DFFromClipboard
Set-Alias -Name path -Value Get-DFPath
Set-Alias -Name fenv -Value Select-DFEnvVar
Set-Alias -Name ep -Value Edit-DFProfile
Set-Alias -Name env -Value Get-DFEnv
Set-Alias -Name reload -Value Invoke-DFProfileReload
Set-Alias -Name touch -Value New-DFFile
Set-Alias -Name which -Value Get-DFWhich
Set-Alias -Name whence -Value Show-DFCommand
# Where you have no eza, lsd or coreutils. One you defined yourself stays.
if (-not (Test-Path function:global:la) -and -not (Test-Path alias:la)) { Set-Alias -Name la -Value Get-DFAllItem }
if (-not (Test-Path function:global:ll) -and -not (Test-Path alias:ll)) { Set-Alias -Name ll -Value Get-ChildItem }
Set-Alias -Name open -Value Open-DFItem
Set-Alias -Name rmrf -Value Remove-DFItemRecurseForce
Set-Alias -Name trash -Value Move-DFItemToRecycleBin
Set-Alias -Name hm -Value Invoke-DFHelp
Set-Alias -Name fcmd -Value Select-DFCommand
Set-Alias -Name fverb -Value Select-DFVerb
Set-Alias -Name fmod -Value Select-DFModule
Set-Alias -Name fh -Value Select-DFHelpTopic
Set-Alias -Name clh -Value Show-DFCliHelp
Set-Alias -Name clhp -Value Show-DFCliHelpPaged
Set-Alias -Name up -Value Set-DFLocationUp
Set-Alias -Name cdr -Value Set-DFLocationRoot
Set-Alias -Name pwr -Value Get-DFLocationRoot
Set-Alias -Name mkcd -Value New-DFDirectoryAndSet
Set-Alias -Name fcd -Value Select-DFLocation
Set-Alias -Name fps -Value Select-DFProcess
Set-Alias -Name top -Value Get-DFTopProcess
Set-Alias -Name mux -Value Enter-DFMuxSession
Set-Alias -Name muxl -Value Get-DFMuxSession
Set-Alias -Name fmux -Value Select-DFMuxSession
Set-Alias -Name muxk -Value Stop-DFMuxSession
Set-Alias -Name uuidgen -Value New-DFUuid

# ---- Public/DFHelpers.Pager.ps1
#Requires -Version 7.2

function Invoke-DFWithPager {
    <#
    .SYNOPSIS
        Pipes output through the pager named by $Env:Pager, or prints it when none is set.
    .DESCRIPTION
        Accepts either pipeline input or a scriptblock. Collects all output as
        strings, then either sends it to the external pager named by $Env:Pager
        (via Invoke-DFPagerExe) or writes it to the success stream when no pager
        is configured. Nothing is sent to the pager when the collected result is
        empty.

        $Env:Pager is a command line split on whitespace: the first word is the
        executable, the rest are its arguments (e.g. 'less -R' or
        'bat --paging=always'). Quoted arguments are not supported; use the
        --key=value form instead. A warning is written when quotes are present.

        Side effects: starts the pager process. Reads $Env:Pager only.
    .PARAMETER InputObject
        String values piped in from the pipeline. Non-string objects are
        converted with their default ToString(). Ignored, with a warning, when
        -Command is also given.
    .PARAMETER Command
        Optional scriptblock whose output is used instead of pipeline input. Each
        output object is converted to a string.
    .EXAMPLE
        Get-ChildItem | Select-Object -ExpandProperty Name | Invoke-DFWithPager

        Pages the names of the files in the current directory.
    .EXAMPLE
        $Env:Pager = 'less -R'
        pg { git log --oneline }

        Runs the scriptblock and pages its output through less, using the pg alias.
    .OUTPUTS
        System.String. Emitted only when $Env:Pager is unset; otherwise the
        output goes to the pager and nothing is returned.
    .LINK
        https://github.com/avodahrwx/DotForge/blob/main/docs/guide/pickers-and-helpers.md
    #>
    [CmdletBinding()]
    param(
        [Parameter(ValueFromPipeline)]
        [string]$InputObject,

        [Parameter(Position = 0)]
        [scriptblock]$Command
    )
    begin   { $lines = [System.Collections.Generic.List[string]]@() }
    process { if ($null -ne $InputObject) { $lines.Add($InputObject) } }
    end {
        if ($Command) {
            if ($lines.Count -gt 0) {
                Write-Warning 'Invoke-DFWithPager: both pipeline input and -Command were provided; pipeline input is ignored.'
            }
            $lines = @(& $Command | ForEach-Object { "$_" })
        }
        if ($Env:Pager -and $lines.Count -gt 0) {
            Invoke-DFPagerExe -Lines $lines -Pager $Env:Pager
        } else {
            $lines
        }
    }
}
Set-Alias -Name pg -Value Invoke-DFWithPager

# ---- Public/Find-DFTool.ps1
#Requires -Version 7.2

function Find-DFTool {
    <#
    .SYNOPSIS
        Searches the DotForge tool registry by wildcard pattern across name,
        description, and tags.
    .DESCRIPTION
        Performs a case-insensitive wildcard search across each tool's name,
        description, and tags, and returns every record with at least one match.
        The pattern is wrapped in '*...*', so a plain word matches anywhere.
        Useful for discovering tools in the registry by keyword. Searches only
        DotForge's own tool records; to search package-manager catalogs, use
        Find-DFPackage. Read-only; changes nothing.
    .PARAMETER Pattern
        Text or wildcard pattern to match (e.g. 'rip', 'grep*', 'mark?own').
        Matched as '*<Pattern>*'. Optional when -Role is given.
    .PARAMETER Role
        Only tools that declare this role (see Get-DFRole), e.g. pager or
        listing. Combine with -Pattern to narrow further.
    .PARAMETER ToolsPath
        Read tool records from this directory instead of the module's Tools
        folder. Intended for tests.
    .EXAMPLE
        Find-DFTool 'grep'

        Returns all tools whose name, description, or tags contain 'grep'.
    .EXAMPLE
        Find-DFTool '*pager*' | Select-Object name

        Lists tool names that relate to paging.
    .EXAMPLE
        Find-DFTool -Role pager

        Lists every tool that can be the pager.
    .OUTPUTS
        PSCustomObject — matching tool registry records.
    .LINK
        https://github.com/avodahrwx/DotForge/blob/main/docs/guide/tools.md
    #>
    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    param(
        [Parameter(Position = 0)][string]$Pattern,
        [string]$Role,
        [string]$ToolsPath
    )

    if (-not $Pattern -and -not $Role) {
        Write-Error 'Specify -Pattern, -Role, or both.' -ErrorAction Stop
        return
    }

    $dbArgs = if ($ToolsPath) { @{ ToolsPath = $ToolsPath } } else { @{} }
    $db = Import-DFToolDb @dbArgs

    $db.Values | Where-Object {
        (-not $Role -or $_.roles.PSObject.Properties[$Role]) -and
        (-not $Pattern -or
            $_.name -like "*$Pattern*" -or
            ($_.description -like "*$Pattern*") -or
            (@($_.tags) | Where-Object { $_ -like "*$Pattern*" }))
    }
}

# ---- Public/Get-DFCommandChoice.ps1
#Requires -Version 7.2

function Get-DFCommandChoice {
    <#
    .SYNOPSIS
        Shows which tool has a command name such as cat, ls or rm, why, and who else could have it.
    .DESCRIPTION
        Several tools want the same names. DotForge gives each to the first you have: a better tool (bat, eza, lsd), then your
        coreutils, then PowerShell or DotForge. Commands in your config changes that for one name:
        Commands = @{ cat = 'coreutils'; sort = 'powershell' }.

        Without a name, this lists the names that more than one tool wants, and those in Commands. whence is the quick way to ask
        about one name.
    .PARAMETER Name
        The command names to show. Any command works, also one DotForge has nothing to do with.
    .PARAMETER All
        Every name DotForge can give out, not only the disputed ones.
    .EXAMPLE
        Get-DFCommandChoice

        Lists the names that more than one tool wants.
    .EXAMPLE
        Get-DFCommandChoice cat

        Shows what cat runs, why, and which other tools have a cat.
    .OUTPUTS
        DotForge.CommandChoice: Command; Runs (a tool, powershell, dotforge, you or program); Why; Others; Definition (the program, or what an alias
        stands for).
    .LINK
        https://github.com/avodahrwx/DotForge/blob/main/docs/guide/coreutils-conflicts.md
    #>
    [CmdletBinding()]
    [OutputType('DotForge.CommandChoice')]
    param([Parameter(Position = 0, ValueFromPipeline)][string[]]$Name, [switch]$All)
    begin { $rows = [System.Collections.Generic.List[object]]::new() }
    process {
        $offers = @(Get-DFCommandOffer)
        $native = { param($Command) [bool]((Get-DFPowerShellCommand -Name $Command) -or (Get-Command -Name $Command -CommandType Cmdlet, Application, ExternalScript -ErrorAction Ignore)) }
        $names = if ($Name) { $Name } else {
            @(@($offers | Group-Object Name | Where-Object {
                $tools = @($_.Group | Where-Object Kind -ne 'Own')
                $All -or @($_.Group.Owner | Select-Object -Unique).Count -gt 1 -or ($tools -and (Get-DFPowerShellCommand -Name $_.Name))
            } | ForEach-Object { $_.Name }) + @((Get-DFCommandChoiceSetting).Keys)) | Sort-Object -Unique
        }
        foreach ($command in $names) {
            $first = Get-DFCommandMeaning -Name $command | Select-Object -First 1
            $able = @(@($offers | Where-Object Name -eq $command | ForEach-Object { $_.Owner }) + @(if (& $native $command) { $script:DFNativeOwner }) | Select-Object -Unique)
            if (-not $first -and -not $able) { continue }
            $runs = if (-not $first) { 'nothing' } elseif ($first.Owner) { $first.Owner } else { 'program' }
            $choice = [pscustomobject]@{
                PSTypeName = 'DotForge.CommandChoice'
                Command    = $command
                Runs       = $runs
                Why        = if ($first) { Get-DFCommandReason -Meaning $first } else { 'Commands' }
                # A program on PATH is what PowerShell would run.
                Others     = @($able | Where-Object { $_ -ne $runs -and -not ($runs -eq 'program' -and $_ -eq $script:DFNativeOwner) }) -join ', '
                Definition = "$(if ($first) { $first.Path ? $first.Path : $first.Runs })"
            }
            $display = [System.Management.Automation.PSPropertySet]::new('DefaultDisplayPropertySet', [string[]]@('Command', 'Runs', 'Why', 'Others'))
            $choice | Add-Member -MemberType MemberSet -Name PSStandardMembers -Value ([System.Management.Automation.PSMemberInfo[]]@($display))
            $rows.Add($choice)
        }
    }
    end { $rows }   # together, so that the table fits its columns to all of them
}

# ---- Public/Get-DFCommandConflict.ps1
#Requires -Version 7.2

function Get-DFCommandConflict {
    <#
    .SYNOPSIS
        Reports DotForge commands that another tool shadows before PowerShell can
        resolve them.

    .DESCRIPTION
        Coreutils for Windows installs a PSConsoleHostReadLine hook that rewrites
        command names to '<name>.cmd' before PowerShell resolves them. Any DotForge
        alias sharing a name with an enabled coreutils utility is therefore
        unreachable at the prompt — and because the rewrite happens above command
        resolution, Get-Command still reports DotForge's version, so the conflict is
        invisible to normal probing.

        This function compares the command names DotForge creates (its own helper
        aliases plus every alias, role alias and picker alias declared in the tool database)
        against the set the coreutils hook will rewrite, and returns one object per
        conflict along with the command that resolves it.

        The check is host-accurate: the coreutils hook is injected only into the
        ConsoleHost profile, so hosts that never load it (such as the VS Code
        integrated terminal) correctly report no conflicts. Nothing is spawned and
        no registry is read. When coreutils is not installed, or its hook is not
        loaded in this host, this returns nothing.

        Resolving a conflict requires elevation and is a policy choice, so DotForge
        never applies it by itself: keep the coreutils utility, or disable it and let
        DotForge's version through. The Fix property carries the exact command.

    .PARAMETER ToolsPath
        Directory of tool JSON records to read alias names from. Defaults to the
        module's own Tools directory.

    .PARAMETER Tools
        Tool records to check instead of every known tool. Start-DFSession passes
        the tools it activated.
    .PARAMETER IncludeIgnored
        Also return conflicts settled by Commands in the session config, which are
        suppressed by default.

    .EXAMPLE
        Get-DFCommandConflict

        Lists every DotForge command currently shadowed by coreutils.

    .EXAMPLE
        (Get-DFCommandConflict).DisableWith | Sort-Object -Unique

        Produces the argument list for 'coreutils-manager disable'. Use DisableWith
        rather than Command: 'la' is not a coreutils utility and the manager rejects
        it, so it maps to 'ls'.

    .EXAMPLE
        Start-DFSession -Config @{ Tools = @('bat'); Commands = @{ cat = 'coreutils' } }
        Get-DFCommandConflict

        Reports conflicts while accepting coreutils' cat over DotForge's bat alias.

    .OUTPUTS
        [PSCustomObject] with Command, ShadowedBy, WouldResolveTo, Ignored,
        DisableWith, and Fix properties. Returns nothing when no conflict exists.

    .LINK
        https://github.com/avodahrwx/DotForge/blob/main/docs/guide/coreutils-conflicts.md
    #>
    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    param(
        [string]$ToolsPath,
        [object[]]$Tools,
        [switch]$IncludeIgnored
    )

    $shadowed = Get-DFCoreutilsShadowSet
    if (-not $shadowed) { return }

    # Names DotForge creates. Two sources, because they are created two different ways:
    #  1. Helper aliases (touch, env, ...) — created at import by Public/*.ps1
    #     and exported by the module manifest (AliasesToExport), so the module owns
    #     them and (Get-Module DotForge).ExportedAliases contains them.
    #  2. Tool aliases and picker aliases (cat, ls, ff, ...) — created by
    #     Register-DFTool from the tool database and, for roles with behaviors,
    #     from data/roles.json.
    $owned = [System.Collections.Generic.List[string]]::new()

    # Cached: this runs from Register-DFTool at profile load, and re-parsing the
    # manifest each call is the bulk of this function's cost.
    if ($null -eq $script:DFManifestAliases) {
        $script:DFManifestAliases = @()
        $manifest = Join-Path $PSScriptRoot '../DotForge.psd1'
        if (Test-Path $manifest) {
            $data = Import-PowerShellDataFile -Path $manifest -ErrorAction Ignore
            if ($data -and $data.AliasesToExport) {
                $script:DFManifestAliases = [string[]]@($data.AliasesToExport)
            }
        }
    }
    # DotForge's touch, env and la only fill in for a missing coreutils, so coreutils taking them is as meant.
    if ($script:DFManifestAliases) { $owned.AddRange([string[]]@($script:DFManifestAliases | Where-Object { $_ -notin 'touch', 'env', 'la' })) }

    # A session passes its active tools; run on its own, every known tool is checked.
    $checked = if ($PSBoundParameters.ContainsKey('Tools')) { @($Tools) } else {
        $dbParams = @{}
        if ($ToolsPath) { $dbParams['ToolsPath'] = $ToolsPath }
        @((Import-DFToolDb @dbParams -ErrorAction Ignore).Values)
    }
    $roleDb = Get-DFRoleDb
    foreach ($tool in $checked) {
        if (-not $tool) { continue }
        if ($tool.aliases) {
            $owned.AddRange([string[]]@($tool.aliases.PSObject.Properties.Name))
        }
        # A role's aliases (ls, ll, ...) are defined only by the role's winner,
        # but any member may win, so all of them can be shadowed. A role with
        # behaviors builds its aliases and pickers itself; Get-DFRoleDb lists
        # their names in reserved.aliases.
        foreach ($role in $tool.roles.PSObject.Properties) {
            # A coreutils of its own (typed) isn't shadowed by the other one: both are the same commands.
            if ($role.Value.aliases -and -not $role.Value.typed) {
                $owned.AddRange([string[]]@($role.Value.aliases.PSObject.Properties.Name))
            }
            $definition = $roleDb[$role.Name]
            if ($definition -and $definition.behaviors) { $owned.AddRange([string[]]@($definition.reserved.aliases)) }
        }
        foreach ($picker in @($tool.picker)) {
            if ($picker -is [PSCustomObject] -and $picker.alias) { $owned.Add([string]$picker.alias) }
        }
    }

    # A name in Commands is settled: by coreutils itself, or by the step Install-DFTool plans.
    # la comes with coreutils' ls.
    $choices = Get-DFCommandChoiceSetting

    foreach ($name in ($owned | Sort-Object -Unique)) {
        if ($shadowed -notcontains $name) { continue }

        $isIgnored = $choices.ContainsKey($name) -or $choices[(Get-DFShadowSwitchName -Name $name)] -eq $script:DFShadowTool
        if ($isIgnored -and -not $IncludeIgnored) { continue }

        # The alias/function still resolves — the hook intercepts above resolution —
        # so this reports what the user loses to the rewrite.
        $target = Get-Command -Name $name -ErrorAction Ignore |
            Where-Object { $_.CommandType -ne 'Application' } |
            Select-Object -First 1

        # coreutils-manager has no 'la' utility and rejects it: there is no la.cmd, and
        # the installer synthesizes 'la' into the hook only while 'ls' is enabled. So
        # 'ls' is what you disable, and doing so removes 'la' with it.
        $disableWith = Get-DFShadowSwitchName -Name $name

        [PSCustomObject]@{
            Command        = $name
            ShadowedBy     = 'coreutils'
            WouldResolveTo = if ($target) { $target.Definition ?? $target.Name } else { $null }
            Ignored        = $isIgnored
            DisableWith    = $disableWith
            Fix            = "coreutils-manager disable $disableWith   (run elevated)"
        }
    }
}

# ---- Public/Get-DFConfig.ps1
#Requires -Version 7.2

function Get-DFConfig {
    <#
    .SYNOPSIS
        Reads one setting of the current DotForge session, or returns -Default when it isn't set.
    .DESCRIPTION
        Reads the configuration Start-DFSession stored for this session. It is
        read-only: to change a setting, pass a new configuration to
        Start-DFSession. A missing key or a $null value returns -Default; a
        configured $false is returned as is. Like any PowerShell command, an
        array value is written to the pipeline element by element, so read
        list settings with @(Get-DFConfig Tools).

        DotForge's on-demand modules (the package catalog and the general
        helpers) read session settings through this command.
    .PARAMETER Key
        The setting name, e.g. 'Theme' or 'Tools'.
    .PARAMETER Default
        Returned when the setting isn't configured. Default: $null.
    .EXAMPLE
        Get-DFConfig Theme

        Shows the session's color theme, e.g. catppuccin-mocha.
    .EXAMPLE
        @(Get-DFConfig Tools)

        Lists the tools and +groups this session was started with.
    .EXAMPLE
        Get-DFConfig PSReadLineEditMode -Default Windows

        Returns the configured edit mode, or Windows when none is set.
    .OUTPUTS
        System.Object. The setting's value, or -Default.
    .LINK
        https://github.com/avodahrwx/DotForge/blob/main/docs/guide/configuration.md
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory, Position = 0)][string]$Key,
        [Parameter(Position = 1)]$Default = $null
    )
    if ($script:DFSessionConfig -and $script:DFSessionConfig.Contains($Key) -and $null -ne $script:DFSessionConfig[$Key]) {
        return $script:DFSessionConfig[$Key]
    }
    $Default
}

# ---- Public/Get-DFRole.ps1
#Requires -Version 7.2

function Get-DFRole {
    <#
    .SYNOPSIS
        Lists DotForge's tool roles, which tools fill each, and which one is active.
    .DESCRIPTION
        A role is a job several tools can do, such as pager or prompt. For a
        single role, one installed tool wins: the one named in Defaults,
        otherwise the highest-priority installed tool. Only
        the winner sets the role's variables and aliases and installs its shell
        hooks. A category role only groups tools; every member works as usual.

        After Start-DFSession, it shows the session's view: members, candidates
        and winners among the tools you requested, as they were decided at
        load. Active names the members this shell loaded. Before a session (or with -ToolsPath) it considers every tool
        DotForge knows. Overridden lists
        role variables whose current value is not the winner's. Source says
        why: 'outside DotForge' is a value such as a PAGER you set yourself,
        which DotForge keeps unless you also name a tool in Defaults;
        'DotForge (earlier winner)' is a value DotForge wrote for a different
        winner earlier in this session. Read-only; changes nothing.
    .PARAMETER Name
        Role names to show. All roles when omitted.
    .PARAMETER ToolsPath
        Read tool records from this directory instead of the module's Tools
        folder. Intended for tests.
    .EXAMPLE
        Get-DFRole | Format-Table Name, Kind, Winner, Reason, Candidates

        Shows every role and the tool that fills it on this machine.
    .EXAMPLE
        Get-DFRole pager | Select-Object -ExpandProperty Overridden

        Shows whether a pager variable you set outside DotForge is overriding the pager role's winner.
    .OUTPUTS
        DotForge.Role. Name, Kind, Exclusive, Description, Members, Candidates, Winner, Reason, Fallback (what the role falls back to when nothing wins), Overridden.
    .LINK
        https://github.com/avodahrwx/DotForge/blob/main/docs/guide/configuration.md
    #>
    [CmdletBinding()]
    [OutputType('DotForge.Role')]
    param(
        [Parameter(Position = 0)][string[]]$Name,
        [string]$ToolsPath
    )
    $roleDb = Get-DFRoleDb
    if ($script:DFSessionRoleWinners -and -not $ToolsPath) {
        # In a session: the session's own view, among the tools you requested.
        # No extra records are read, and it matches what is actually active.
        $db = $script:DFSessionToolDb
        $set = @($db.Values)
        $winners = $script:DFSessionRoleWinners
    } else {
        $dbArgs = if ($ToolsPath) { @{ ToolsPath = $ToolsPath } } else { @{} }
        $db = Import-DFToolDb @dbArgs
        $set = @($db.Values)
        $winners = Get-DFRoleWinners -ToolDb $db -Tools $set -RoleDb $roleDb
    }

    foreach ($role in $roleDb.Values | Sort-Object name) {
        if ($Name -and $role.name -notin $Name) { continue }
        $members = @(Get-DFRoleMember -Role $role.name -Tools @($db.Values) | ForEach-Object { $_.name })
        $w = $winners[$role.name]
        # What DotForge would set for this role: the winner's block env and, for a role
        # with behaviors.env, the variables built from its flags; with no winner, the fallback.
        $wanted = [ordered]@{}
        if ($w) {
            $winnerTool = $db[$w.Winner]
            $block = $winnerTool.roles.($role.name)
            if ($block.env) { foreach ($var in $block.env.PSObject.Properties) { $wanted[$var.Name] = Expand-DFXdgPath $var.Value } }
            if ($role.behaviors -and $role.behaviors.env.Count -and $block.flags -and -not $block.legacy) {
                $built = Get-DFRoleBehaviorEnv -RoleDefinition $role -Block $block -Tool $winnerTool
                foreach ($builtName in $built.Keys) { $wanted[$builtName] = $built[$builtName] }
            }
        } elseif ($role.fallback) {
            foreach ($var in $role.fallback.env.PSObject.Properties) { $wanted[$var.Name] = [string]$var.Value }
        }
        $overridden = @(foreach ($varName in $wanted.Keys) {
            $current = [Environment]::GetEnvironmentVariable($varName, 'Process')
            if ($current -and $current -cne $wanted[$varName]) {
                # $Name is this function's role filter: never reuse it here.
                $source = if ((Get-DFEnvState).Written[$varName] -ceq $current) { 'DotForge (earlier winner)' } else { 'outside DotForge' }
                [pscustomobject]@{ Name = $varName; Value = $current; Source = $source }
            }
        })
        $candidates = if ($w) { $w.Candidates } else {
            [string[]]@($set | Where-Object { $_.name -in $members -and (Test-DFToolFound -Tool $_) } | ForEach-Object { $_.name } | Sort-Object)
        }
        [pscustomobject]@{
            PSTypeName  = 'DotForge.Role'
            Name        = $role.name
            Kind        = $role.kind
            Exclusive   = $role.exclusive
            Description = $role.description
            Members     = [string[]]$members
            Candidates  = [string[]]@($candidates)
            Active      = [string[]]@($members | Where-Object { Test-DFToolActive $_ })
            Winner      = ${w}?.Winner
            Reason      = ${w}?.Reason
            # With no winner, what the role falls back to (pager: PAGER = more).
            Fallback    = if (-not $w -and $role.fallback) {
                $map = [ordered]@{}
                foreach ($v in $role.fallback.env.PSObject.Properties) { $map[$v.Name] = [string]$v.Value }
                [pscustomobject]$map
            }
            Overridden  = $overridden
        }
    }
}

# ---- Public/Get-DFTool.ps1
#Requires -Version 7.2

function Get-DFTool {
    <#
    .SYNOPSIS
        Queries the DotForge tool registry.
    .DESCRIPTION
        Returns tool records from the JSON tool database (one per Tools/*.json
        file, plus your own records in $XDG_CONFIG_HOME\dotforge\tools), whether
        or not the tool is installed. A record's source is builtin or user, and
        its folder is where it was read from. With no parameters, returns
        every known tool, in no particular order. Use -Name for an exact lookup
        or -Tag to filter by capability tag (e.g. 'fuzzy', 'prompt', 'git').

        Each record is the parsed JSON: name, executable, description, tags,
        packages, xdg, aliases, picker, and any other fields the tool declares.
        Read-only; changes nothing.
    .PARAMETER Name
        Return only the tool with this exact name (case-insensitive). Returns
        nothing when no tool matches.
    .PARAMETER Tag
        Return every tool whose tags include this exact value.
    .PARAMETER ToolsPath
        Read tool records from this directory instead of the module's Tools
        folder. Intended for tests.
    .EXAMPLE
        Get-DFTool -Name ripgrep

        Returns the tool record for ripgrep.
    .EXAMPLE
        Get-DFTool -Tag fuzzy

        Returns all tools tagged 'fuzzy' (fzf, PSFzf, etc.).
    .EXAMPLE
        Get-DFTool | Select-Object name, description

        Lists all registered tools with their descriptions.
    .EXAMPLE
        Get-DFTool | Where-Object source -eq user

        Lists your own tool records, including any that replace a shipped one.
    .OUTPUTS
        PSCustomObject — one or more tool registry records.
    .LINK
        https://github.com/avodahrwx/DotForge/blob/main/docs/guide/tools.md
    #>
    [CmdletBinding(DefaultParameterSetName = 'All')]
    [OutputType([PSCustomObject])]
    param(
        [Parameter(ParameterSetName = 'ByName')][string]$Name,
        [Parameter(ParameterSetName = 'ByTag')][string]$Tag,
        [string]$ToolsPath
    )
    $refusal = Get-DFInputRefusal -Invocation $MyInvocation -Name $Name
    if ($refusal) { Write-Error $refusal; return }

    $dbArgs = if ($ToolsPath) { @{ ToolsPath = $ToolsPath } } else { @{} }
    $db = Import-DFToolDb @dbArgs
    $results = $db.Values

    switch ($PSCmdlet.ParameterSetName) {
        'ByName' { $results = $results | Where-Object { $_.name -eq $Name } }
        'ByTag'  {
            $results = $results | Where-Object { $_.tags -contains $Tag }
        }
    }

    $results
}

# ---- Public/Get-DFToolGroup.ps1
#Requires -Version 7.2

function Get-DFToolGroup {
    <#
    .SYNOPSIS
        Lists DotForge's predefined tool groups and their members.
    .DESCRIPTION
        A group is a predefined list of tools you can request as one entry in
        Start-DFSession -Config: Tools = @('+core', '+git') requests every member.
        Groups can also be excluded (ExcludeTools = @('+admin-tools')).
        Two more groups come from what DotForge recorded on this PC, so their
        members differ on each one: +manual (the tools you installed by name)
        and +managed (every tool DotForge set up). They only work in Tools, and
        never install anything.
        Use this to see what a group contains before requesting it.
    .PARAMETER Name
        Group names to show, with or without the leading +. Default: all groups.
    .EXAMPLE
        Get-DFToolGroup

        Lists every group with its description and members.
    .EXAMPLE
        Get-DFToolGroup +core | Select-Object -ExpandProperty Tools

        Shows which tools +core requests.
    .OUTPUTS
        DotForge.ToolGroup objects: Name, Description, Tools.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Position = 0)][string[]]$Name)
    $db = [System.Collections.Specialized.OrderedDictionary]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($source in (Get-DFGroupDb), (Get-DFRecordGroup)) { foreach ($key in $source.Keys) { $db[$key] = $source[$key] } }
    $names = if ($Name) { $Name | ForEach-Object { $_.TrimStart('+') } } else { $db.Keys }
    foreach ($n in $names) {
        if (-not $db.Contains($n)) {
            Write-Warning "DotForge: no tool group named '+$n'. Run Get-DFToolGroup to list them."
            continue
        }
        $g = $db[$n]
        $key = @($db.Keys | Where-Object { $_ -eq $n })[0]
        [pscustomobject]@{ PSTypeName = 'DotForge.ToolGroup'; Name = $key; Description = $g.Description; Tools = $g.Tools }
    }
}

# ---- Public/Get-DFToolStatus.ps1
#Requires -Version 7.2

# Whether this shell has read how a status looks on screen (Setup/DFToolStatus.format.ps1xml).
$script:DFStatusLook = @{ Read = $false }

function Get-DFToolStatus {
    <#
    .SYNOPSIS
        Shows your tools: what this shell did with each, what is installed, and what a new shell will load.
    .DESCRIPTION
        Without a filter, lists the tools this shell was asked to load, and
        what came of it. With one of the filters from -Installed to -All, it
        looks at every tool DotForge knows. Several filters together narrow the
        list. With names, it shows those tools, asked for or not.

        It only looks: it loads nothing, runs no package manager, and changes
        nothing on the PC or in this shell.

        State is what this shell did with the tool:
            Active       loaded
            Inactive     this shell wasn't asked to load it
            Missing      not installed
            NotSetUp     installed, but not set up, or its setup failed and was
                         undone; Detail names the command
            Blocked      installed, but a tool it requires isn't active
            Failed       its activation threw an error
            Excluded     left out, by ExcludeTools for example
            Skipped      you told DotForge to leave it alone
            NeedsAdoption  the installation it used was uninstalled, and another
                         one is here: Initialize-DFTool <name> adopts that one
            Released     you released it, so it doesn't load by itself

        Five facts stand beside it. Each is $true, $false, or $null when it
        can't be known; the screen shows Yes, No and ?, and Detail says why:
            Installed    its program or module is on this PC
            Available    this shell can find it
            Managed      DotForge manages it on this PC, whoever installed it
            Enabled      a new shell will ask for it, by your config as it is now
            Loaded       this shell loaded it

        The other properties:
            RequestedBy  why this shell was asked for it: Tools, a +group,
                         Install-DFTool, Register-DFTool, or the tool that
                         requires or needs it
            Reasons      every reason a new shell has to ask for it
            Roles        roles it won in this shell, e.g. prompt
            Source       where DotForge installed it from. Empty means that
                         DotForge has no record of installing it
            Path         its program, or the module's folder
            Installations  each installation of it that was found, as the
                         objects that -Installations returns
            NeedsAction  for a loaded tool that isn't usable yet, what is missing
                         and how to fix it (also in Detail); otherwise empty
            Detail       what else there is to say, and what to do next
    .PARAMETER Name
        Only these tools, by name or as a +group. One name shows everything
        about that tool.
    .PARAMETER Installed
        Only tools that are on this PC.
    .PARAMETER Managed
        Only tools that DotForge set up here.
    .PARAMETER Unmanaged
        Only tools that DotForge doesn't manage here, for whatever reason.
    .PARAMETER Adoptable
        Only tools that are on this PC and that you could adopt: DotForge
        doesn't manage them, and you neither released nor skipped them.
    .PARAMETER Released
        Only tools that you released, and what you can do about each.
    .PARAMETER Enabled
        Only tools that a new shell will ask for.
    .PARAMETER Loaded
        Only tools that this shell loaded.
    .PARAMETER All
        Every tool DotForge knows.
    .PARAMETER Installations
        Returns a row for each installation that was found, instead of one for
        each tool. Names and filters say of which tools; without any it's all
        of them. In use is the one DotForge uses; "this shell" is the one that
        this shell finds, when that's another one. Via is the package manager
        that looks after it: empty when none does, and ? when that isn't known
        without asking one.

        These rows are for looking. Commands work on tools, so each of them
        rejects such a row, piped or as an argument, and does nothing. A name
        you take out yourself, as in (Get-DFToolStatus curl -Installations).Tool,
        is the tool's name like any other, and a command works on the tool.
    .PARAMETER Multiple
        Only tools that are on this PC more than once. Another product that has
        a program of the same name doesn't count.
    .PARAMETER Missing
        Only tools this shell was asked for that aren't installed.
    .PARAMETER Failed
        Only tools that failed to load.
    .PARAMETER NotSetUp
        Only installed tools that weren't loaded because they aren't set up.
    .PARAMETER NeedsAction
        Only loaded tools that aren't usable yet.
    .EXAMPLE
        Get-DFToolStatus

        Lists every tool this shell was asked for and what happened to it.
    .EXAMPLE
        Get-DFToolStatus -Adoptable

        Lists the tools you already have that DotForge could manage. A good start on a PC that isn't new; Initialize-DFTool adopts them.
    .EXAMPLE
        Get-DFToolStatus bat

        Shows everything about bat: where it is, whether a new shell loads it, and why.
    .EXAMPLE
        Get-DFToolStatus -Missing

        Lists the requested tools that aren't installed; Install-DFTool -Missing installs them.
    .EXAMPLE
        Get-DFToolStatus -NotSetUp

        Lists the tools your config asks for that are installed and not set up; Initialize-DFTool -Requested sets them up.
    .EXAMPLE
        Get-DFToolStatus -Released

        Lists the tools you released, and how to adopt one again.
    .EXAMPLE
        Get-DFToolStatus -Multiple -Installations

        Lists the tools that are here more than once, with every installation that was found, where it's from and which one is in use.
    .EXAMPLE
        Get-DFToolStatus -Installations | Where-Object Via -eq 'scoop'

        Lists the installations that scoop looks after, whoever installed them.
    .OUTPUTS
        DotForge.ToolStatus objects, or DotForge.Installation objects with -Installations. They're copies: changing one changes nothing in this shell. To make JSON of them, use ConvertTo-Json -Depth 4.
    .LINK
        https://github.com/avodahrwx/DotForge/blob/main/docs/guide/getting-started.md
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Position = 0)][string[]]$Name,
        [switch]$Installed,
        [switch]$Managed,
        [switch]$Unmanaged,
        [switch]$Adoptable,
        [switch]$Released,
        [switch]$Enabled,
        [switch]$Loaded,
        [switch]$All,
        [switch]$Installations,
        [switch]$Multiple,
        [switch]$Missing,
        [switch]$Failed,
        [switch]$NotSetUp,
        [switch]$NeedsAction
    )
    $refusal = Get-DFInputRefusal -Invocation $MyInvocation -Name $Name
    if ($refusal) { Write-Error $refusal; return }
    $byFact = $Installed -or $Managed -or $Unmanaged -or $Adoptable -or $Released -or $Enabled -or $Loaded -or $Multiple -or ($Installations -and -not $All)
    $wide = $byFact -or $All
    # These four are about what a load did, so they only ever name this shell's tools.
    $states = @(if ($Missing) { 'Missing' } if ($Failed) { 'Failed' } if ($NotSetUp) { 'NotSetUp' })
    $onlySession = $states -or $NeedsAction
    if (-not $script:DFSessionStatus -and ($onlySession -or -not ($wide -or $Name))) {
        if ($script:DFConfigProblem) { Write-Warning (Format-DFConfigProblem -Problem $script:DFConfigProblem -Result 'nothing was loaded' -Then 'open a new shell') }
        else { Write-Warning 'DotForge: no session yet. Start-DFSession configures the tools your config file (~/.config/dotforge/config.psd1) requests. Get-DFToolStatus -Installed shows what is on this PC.' }
        return
    }
    foreach ($setupFile in Get-DFSetupFile -Name DFProgramCopy, DFProgramNote, DFPackageFolder, DFInstallation, DFInstallationFact, DFToolInventory, DFSetupDownload, DFNextShell, DFProfileUse, DFToolStatusView) { . $setupFile }
    # Looking changes no file, and a script that gets the rows may change the record: so all of them are worked out first.
    $result = @(Invoke-DFWithRecordAsIs -Do {
        $lookup = New-DFStatusLookup
        Write-DFStatusWarning -Lookup $lookup
        $names = if ($Name) { @(Resolve-DFStatusName -Name $Name -Lookup $lookup) } elseif ($wide) { @($lookup.ToolDb.Keys | Sort-Object) } else { @($script:DFSessionStatus.Keys) }

        # What's cheap to know narrows the list first.
        $rows = @(foreach ($item in $names) {
            if ($onlySession -and -not $script:DFSessionStatus.Contains($item)) { continue }
            $row = New-DFStatusRow -Name $item -Lookup $lookup
            if (@($states | Where-Object { $_ -ne $row.State })) { continue }
            if (($Managed -and -not $row.Managed) -or ($Unmanaged -and $row.Managed -ne $false) -or ($Enabled -and -not $row.Enabled) -or ($Loaded -and -not $row.Loaded)) { continue }
            if ($Released -and -not (Test-DFReleasedEntry -Entry $lookup.Entries?[$item])) { continue }
            # A way of installing (script, windows) isn't a tool you'd look for.
            if ($byFact -and -not $Name -and -not $row.Enabled -and -not $row.Loaded -and $row.State -eq 'Inactive' -and $lookup.ToolDb[$item].installerOnly) { continue }
            $row
        })
        $why = Add-DFStatusProgram -Row $rows -Lookup $lookup
        if ($Installed) { $rows = @($rows | Where-Object { $_.Installed }) }
        if ($Adoptable) { $rows = @($rows | Where-Object { Test-DFStatusAdoptable -Row $_ -Lookup $lookup }) }
        $found = Add-DFStatusInstallation -Row $rows -Lookup $lookup
        if ($Multiple) { $rows = @($rows | Where-Object { $found.Several.Contains($_.Name) }) }
        if ($Installations -or $Multiple) { Write-DFInstallationWarning -Found $found -Row @(if ($Name) { $rows }) -Why $why -None:$Installations }
        Add-DFInstallHint -Status @($rows | Where-Object { -not $_.Installed })
        Add-DFSetupNoteDetail -Status $rows
        Update-DFToolCheckStatus -Status $rows
        Add-DFToolStatusNote -Status $rows

        Read-DFStatusLook
        $look = if (@($names).Count -eq 1 -and $Name) { 'Single' } elseif ($wide -or $Name) { 'Facts' } else { 'Short' }
        foreach ($row in $rows) {
            if ($NeedsAction -and -not $row.NeedsAction) { continue }
            if ($Installations) { $row.Installations; continue }
            if ($Multiple) { Add-DFToolStatusDetail -Status $row -Text "$(@($row.Installations | Where-Object { -not $_.OtherProduct }).Count) installations found" }
            foreach ($line in Get-DFStatusLine -Row $row -Lookup $lookup -Why $why[$row.Name] -Single:($look -eq 'Single') -Released:$Released) { Add-DFToolStatusDetail -Status $row -Text $line }
            if ($look -eq 'Single' -and $row.Installed) { foreach ($line in $found.Why[$row.Name]) { Add-DFToolStatusDetail -Status $row -Text $line } }
            Set-DFStatusLook -Row $row -Look $look
            $row
        }
    })
    $result
}

# ---- Public/Initialize-DFTool.ps1
#Requires -Version 7.2

function Initialize-DFTool {
    <#
    .SYNOPSIS
        Adopts tools you already have: DotForge manages their configuration from then on, and never installs anything.
    .DESCRIPTION
        Uses the programs that are on this PC. Each tool is set up if it needs
        that: its existing data is linked or kept, its folders and default
        config files are created, its one-time setup runs, and the variables
        and Path folder desktop apps need are written to the Windows user
        environment (unless DesktopConfig is $false in your config). Many
        tools need none of it.

        It never installs, downloads, replaces, updates or removes software,
        and starts no package manager. A tool that isn't installed is left
        out, with the command that installs it. So is one whose setup needs a
        download, or that needs a tool that isn't here.

        The plan is shown first, and confirmed once, also for many tools. The
        shell you're in stays as it is: nothing is loaded. Use Register-DFTool
        to load a tool here, and Tools in your config to load it in every
        shell. At the end you're told what a new shell does with these tools.

        When DotForge isn't certain that a tool is here, for example because
        two tools have the same program name, it changes nothing for that tool
        and says what you can do. A tool that is managed already isn't
        changed, unless part of its setup is missing.

        Existing data: when a tool already has data in its own folder, you
        choose what happens to it, as with Install-DFTool: Follow, KeepXdg or
        Skip. The answer comes from -Existing, from ExistingData in your
        config, or from a question. A tool you once decided to skip stays
        skipped until you answer with -Existing, or your config says something
        else.

        A tool you released is adopted again when you name it and say yes.
        Without anyone to answer (-Confirm:$false, -UseDefaults or a script) it
        stays released, and so does one that only comes with a group or with
        -Requested.

        A tool is set up completely or not at all. If a step fails, everything
        done for that tool is undone, and the others go on.
    .PARAMETER Name
        Tools (and +groups) to adopt.
    .PARAMETER InputObject
        Names, or objects that stand for a tool, from the pipeline: what
        Get-DFToolStatus or Get-DFTool returns, or objects of your own with a
        Name. Only the name is used. Anything else, such as a file, stops the
        command before it does anything.
    .PARAMETER Requested
        Every tool that a new shell asks for, with what those need.
    .PARAMETER Existing
        What to do with the existing data of the tools you selected: Follow,
        KeepXdg or Skip. It wins over ExistingData, and is recorded. It isn't
        used for a tool that only comes along because another one needs it.
    .PARAMETER UseDefaults
        Don't ask: existing data is followed, unless both places hold some.
    .PARAMETER PassThru
        Also return one result object per tool (otherwise only the summary
        is printed). With -WhatIf, only for the tools that would be left alone.
    .PARAMETER ToolsPath
        Tools folder. Default: the module's Tools/.
    .EXAMPLE
        Get-DFToolStatus -Adoptable | Initialize-DFTool -WhatIf

        Shows what adopting everything you already have would change.
    .EXAMPLE
        Initialize-DFTool bat, fzf

        Adopts the bat and the fzf that are on this PC.
    .EXAMPLE
        Initialize-DFTool -Requested

        Adopts the tools your config asks for.
    .EXAMPLE
        Initialize-DFTool docker -Existing Follow

        Adopts docker with the configuration you already have.
    .OUTPUTS
        None, or with -PassThru PSCustomObject. One per tool: Tool, Result (Adopted, SetUp, Ready, NeedsAction, NotSetUp, Undecided, Skipped, Missing, Unknown, NeedsDownload, NeedsAdoption, Released), Detail.
        SetUp: it was managed already, and its setup was completed. Ready: it was managed already, and nothing was missing. NeedsAction: it was adopted, but something it needs is missing. Unknown: DotForge can't tell whether it's here.
    .LINK
        https://github.com/avodahrwx/DotForge/blob/main/docs/guide/getting-started.md
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSShouldProcess', '', Justification = 'Invoke-DFAdoption asks once for the whole plan, and stops after it with -WhatIf.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'An answer to the person who ran the command, not output for a script.')]
    [CmdletBinding(SupportsShouldProcess, DefaultParameterSetName = 'Name')]
    [OutputType([pscustomobject])]
    param(
        [Parameter(ParameterSetName = 'Name', Position = 0)][AllowNull()][object[]]$Name,
        [Parameter(ParameterSetName = 'Name', ValueFromPipeline)][AllowNull()][object]$InputObject,
        [Parameter(Mandatory, ParameterSetName = 'Requested')][switch]$Requested,
        [ValidateSet('Follow', 'KeepXdg', 'Skip')][string]$Existing,
        [switch]$UseDefaults,
        [switch]$PassThru,
        [string]$ToolsPath
    )
    begin {
        # Into this function's scope: no shell pays for this code until the command runs.
        foreach ($setupFile in Get-DFSetupFile) { . $setupFile }
        $names = [System.Collections.Generic.List[string]]::new()
        # The same tools give the same result, typed, as an argument or piped.
        $add = {
            param($Item)
            if ($null -eq $Item) { return }
            $tool = Get-DFPipedToolName -InputObject $Item
            if ($null -eq $tool) { $PSCmdlet.ThrowTerminatingError((New-DFNotAToolError -InputObject $Item -Command 'Initialize-DFTool' -Verb 'adopt' -Done 'adopted')) }
            if ($tool) { $names.Add($tool) }
        }
        foreach ($item in $Name) { . $add $item }
    }
    process { foreach ($item in @($InputObject)) { . $add $item } }
    end {
        # What your config asks for isn't what you piped in.
        if ($Requested -and $PSCmdlet.MyInvocation.ExpectingInput) { Write-Error 'DotForge: Initialize-DFTool -Requested takes nothing from a pipeline, so it did nothing. Leave out -Requested to adopt the tools you pipe in, or type it by itself for the ones your config asks for.'; return }
        if (-not $Requested -and -not $names.Count) {
            if ($PSCmdlet.MyInvocation.ExpectingInput -or $PSBoundParameters.ContainsKey('Name')) { Write-Host "DotForge: there's nothing to adopt."; return }
            Write-Error 'DotForge: say which tools to adopt: Initialize-DFTool bat, or Initialize-DFTool -Requested for those your config asks for. Get-DFToolStatus -Adoptable lists what can be adopted.'
            return
        }
        Invoke-DFInitializeCommand -Name $names.ToArray() -Requested:$Requested -Existing "$Existing" -UseDefaults:$UseDefaults -PassThru:$PassThru -ToolsPath $ToolsPath `
            -SkipConfirm:($PSBoundParameters.ContainsKey('Confirm') -and -not $PSBoundParameters['Confirm'])
    }
}

# ---- Public/Install-DFTool.ps1
#Requires -Version 7.2

function Install-DFTool {
    <#
    .SYNOPSIS
        Installs tools and sets them up: the named ones, everything the session reported missing (-Missing), or everything not fully set up (-Pending).
    .DESCRIPTION
        Each tool is installed if it's missing, then set up: its existing data
        is linked or kept, its folders and default config files are created,
        its one-time setup runs, and the variables and Path folder desktop apps
        need are written to the Windows user environment (unless DesktopConfig
        is $false in your config). A tool that is installed already is only
        set up, and one that is set up is left as it is. To adopt tools you
        have, without installing anything, use Initialize-DFTool.

        Existing data: when a tool already has data in its own folder, you
        choose what happens to it before anything is installed. Follow uses it
        where it is, KeepXdg uses the copy in the XDG folder (when both hold
        data) and Skip leaves the tool alone on this PC. The copy that isn't
        used is renamed, never deleted. The answer comes from -Existing, from
        ExistingData in your config, or from a question. A tool you leave
        undecided isn't installed or changed.

        Some tools need one more thing before they work: fnm needs a default
        Node version. You're asked whether to install that too. If it stays
        missing, the tool is loaded and marked as needing action.

        A tool is set up completely or not at all. If a step fails, everything
        done for that tool is undone, and a program this run installed is
        uninstalled again. You're told what failed, why, and how to fix it. A
        run that is cut off is undone by the next one, before it starts.

        It builds one plan for all targets: a source and manager per tool
        (InstallVia, the tool's install.prefer, InstallOrder, DotForge's
        order; ExcludeSources never used unless InstallVia names it), in
        stages so that a manager or runtime installs before the tools that
        need it. Nothing you didn't ask for is installed, unless you choose it
        or pass -UseDefaults.

        A tool that another one can't work without comes along: it's installed
        and set up first, and the plan says who needs it. If it can't be (it's
        in ExcludeTools, or you decided to leave it alone), the tool that needs
        it is left as it is too.

        A tool you released is installed and managed again when you name it and
        say yes. Without anyone to answer it stays released, and so does one
        that only comes with a group, with -Missing or with -Pending.

        Modes:
          - Interactive (default, when someone can answer): each open choice
            shows its default ("Enter keeps it"); then the whole plan is shown,
            including third-party feeds and elevation, and confirmed once.
          - -UseDefaults: no questions; DotForge's and the tool specs'
            defaults fill every gap. Existing data is followed, unless both
            places hold some: that tool is left undecided.
          - No one to ask and no -UseDefaults (a script): only what needs no
            decision installs; each gap is reported with the tools waiting on it.
          - -WhatIf: the plan only.
          - -Confirm:$false: interactive, but without the final confirmation.

        Afterwards, the tools are activated in this session. New shells load a
        tool you named when Tools has its name or +manual; a message says so
        when it has neither.
        It ends with a summary, one line per result; -PassThru also returns
        the results as objects, for a script.
    .PARAMETER Missing
        Install the tools Get-DFToolStatus -Missing lists.
    .PARAMETER Pending
        Finish every installed tool that isn't fully set up. Tools you skipped
        are left alone; name one to be asked again.
    .PARAMETER Name
        Tools (and +groups) to install and set up.
    .PARAMETER Via
        Install the named tools from this source, for this call only.
    .PARAMETER Existing
        What to do with the named tools' existing data: Follow, KeepXdg or
        Skip. It wins over ExistingData, and is recorded. It isn't used for a
        tool that only comes along because another one needs it.
    .PARAMETER Redo
        Set the named tools up again where something is missing: links, folders,
        config files and desktop settings that are gone are made again, and the
        setup script runs once more. A file or variable that is there is never
        overwritten: to get a default config file back, rename yours first.
    .PARAMETER UseDefaults
        Don't ask: take the default for every open choice.
    .PARAMETER PassThru
        Also return one result object per tool (otherwise only the summary
        is printed).
    .PARAMETER ToolsPath
        Tools folder. Default: the module's Tools/.
    .EXAMPLE
        Install-DFTool -Missing

        Asks about anything undecided, shows the plan, and installs it.
    .EXAMPLE
        Install-DFTool -Name glow -Via scoop -UseDefaults

        Installs glow from scoop without asking.
    .EXAMPLE
        Install-DFTool -Missing -WhatIf

        Shows what would be installed, in which stage, and from where.
    .EXAMPLE
        Install-DFTool -Pending -WhatIf

        Lists what is left to set up, and every link, file and change that would be made.
    .EXAMPLE
        Install-DFTool -Name bat -Existing Follow

        Uses the bat config you already have, linked into the XDG folder.
    .OUTPUTS
        None, or with -PassThru PSCustomObject. One per tool: Tool, Result (Installed, SetUp, Ready, NeedsAction, NotSetUp, Undecided, NotActive, Failed, Skipped, NotFound, Gap, Released), Detail.
        SetUp: it was installed already. NeedsAction: it's loaded, but something it needs is missing. NotSetUp: a setup step failed, and everything was put back. Undecided: its existing data needs a choice.
        NotActive: installed, but DotForge couldn't load it (Conflict, Blocked, NotSetUp or Failed in Get-DFToolStatus); Detail says why.
        Failed: it couldn't be installed, or its setup failed and it was uninstalled again. After a manager's error, Detail has its last lines; -Verbose shows all of its output.
    .LINK
        https://github.com/avodahrwx/DotForge/blob/main/docs/guide/getting-started.md
    #>
    [CmdletBinding(SupportsShouldProcess, DefaultParameterSetName = 'Missing')]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory, ParameterSetName = 'Missing')][switch]$Missing,
        [Parameter(Mandatory, ParameterSetName = 'Pending')][switch]$Pending,
        [Parameter(Mandatory, ParameterSetName = 'Name', Position = 0)][string[]]$Name,
        [Parameter(ParameterSetName = 'Name')][string]$Via,
        [Parameter(ParameterSetName = 'Name')][ValidateSet('Follow', 'KeepXdg', 'Skip')][string]$Existing,
        [Parameter(ParameterSetName = 'Name')][switch]$Redo,
        [switch]$UseDefaults,
        [switch]$PassThru,
        [string]$ToolsPath
    )
    $refusal = Get-DFInputRefusal -Invocation $MyInvocation -Name $Name
    if ($refusal) { Write-Error $refusal; return }
    # Into this function's scope: no shell pays for this code until the command runs.
    foreach ($setupFile in Get-DFSetupFile) { . $setupFile }
    $options = @{ Mode = $PSCmdlet.ParameterSetName; UseDefaults = $UseDefaults; PassThru = $PassThru; ToolsPath = $ToolsPath }
    if ($Name) { $options += @{ Name = @($Name | Where-Object { $_ }); Via = $Via; Existing = $Existing; Redo = $Redo } }
    Invoke-DFInstallCommand @options -SkipConfirm:($PSBoundParameters.ContainsKey('Confirm') -and -not $PSBoundParameters['Confirm'])
}

# ---- Public/Invoke-DFPicker.ps1
#Requires -Version 7.2

function Invoke-DFPicker {
    <#
    .SYNOPSIS
        Generalized fzf picker. Handles list -> fzf -> parse -> action skeleton.
    .PARAMETER List
        Scriptblock that produces the items to display in fzf, one per line.
        Objects are converted to strings. Required.
    .PARAMETER Header
        Header text shown at the top of the fzf window.
    .PARAMETER Preview
        fzf --preview string. Use {} as placeholder for the selected item.
    .PARAMETER PreviewWindow
        fzf --preview-window value. Default: 'right:60%'.
    .PARAMETER Ansi
        Pass --ansi to fzf (for ANSI-colored input).
    .PARAMETER Multi
        Pass --multi to fzf so Tab marks several items; -Action is called once
        per selected item (or each is returned).
    .PARAMETER Delimiter
        fzf --delimiter value.
    .PARAMETER WithNth
        fzf --with-nth value (which fields to display).
    .PARAMETER Parse
        Scriptblock to transform the raw fzf output line. $_ is the raw line.
        If omitted, the raw line is used as-is.
    .PARAMETER Action
        Scriptblock invoked with the parsed value as param($v).
        If omitted, the parsed value is written to the output stream.
        Ignored when -Expect is used (the caller branches on the returned .Key).
    .PARAMETER Expect
        fzf --expect keys (e.g. 'alt-r','alt-i'). When set, fzf reports which key
        the user pressed and the picker switches to "multi-key" mode: instead of
        returning/acting on the parsed value, it returns a single object
        [pscustomobject]@{ Key = <pressed key>; Selected = @(<parsed items>) }.
        The pressed key is '' when the user accepted with Enter. -Action is not
        invoked in this mode.
    .PARAMETER Bind
        fzf --bind specs (e.g. 'alt-i:execute(winget install --id {2})'). Each
        entry is passed as its own --bind. Use for act-in-place bindings that run
        a command while fzf stays open.
    .PARAMETER FzfArgs
        Extra fzf arguments passed through verbatim (appended last). Escape hatch
        for fzf flags this function does not model directly.
    .DESCRIPTION
        Runs the list -> fzf -> parse -> action skeleton that every DotForge
        picker is built on: evaluates -List, pipes the items to fzf with the
        given flags, optionally transforms each selected line with -Parse, then
        passes it to -Action or returns it on the output stream. Pressing Esc in
        fzf returns nothing and runs no action.

        The picker executable is fzf, or the one named by $Env:Picker (any
        fzf-compatible picker, e.g. 'sk' for skim). If it is not on PATH, the
        call throws a terminating error.

        A -List scriptblock that uses local variables from the caller must be
        bound with .GetNewClosure() (e.g. { $topics }.GetNewClosure()); without
        it the variables resolve in the wrong scope and the list is empty.

        Uses the private Invoke-DFFzf wrapper so tests can mock fzf without
        spawning a real process. Side effects: starts the picker process, plus
        whatever -Action, -Preview and -Bind commands do.
    .EXAMPLE
        Invoke-DFPicker -List { git branch } -Header 'Select branch' -Parse { $_.TrimStart('*').Trim() } -Action { param($b) git checkout $b }

        Fuzzy-selects a git branch and checks it out. -Parse strips the '* '
        marker and indentation that git branch prints.
    .EXAMPLE
        $file = Invoke-DFPicker -List { Get-ChildItem -Name } -Preview 'type {}'

        Fuzzy-selects a file from the current directory, previewing it with
        cmd.exe's type (fzf runs preview commands through cmd.exe on Windows),
        and returns the selected name (nothing if you press Esc).
    .EXAMPLE
        $r = Invoke-DFPicker -List { Get-Process | ForEach-Object { "$($_.Name)`t$($_.Id)" } } `
            -Delimiter "`t" -WithNth 1 -Expect 'alt-k' -Parse { ($_ -split "`t")[1] }
        if ($r.Key -eq 'alt-k') { Stop-Process -Id $r.Selected -WhatIf } else { Get-Process -Id $r.Selected }

        Shows process names while carrying the id in a hidden field. Enter shows
        the process; Alt-K previews stopping it. -Expect makes both keys select
        the same item but drive different actions.
    .OUTPUTS
        System.String — selected (and optionally parsed) item when -Action is omitted.
        None — when -Action is provided (side-effect only).
        System.Management.Automation.PSCustomObject — { Key; Selected } when -Expect is used.
    .LINK
        https://github.com/avodahrwx/DotForge/blob/main/docs/guide/pickers-and-helpers.md
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][scriptblock]$List,
        [string]$Header        = '',
        [string]$Preview       = '',
        [string]$PreviewWindow = 'right:60%',
        [switch]$Ansi,
        [switch]$Multi,
        [string]$Delimiter     = '',
        [string]$WithNth       = '',
        [scriptblock]$Parse,
        [scriptblock]$Action,
        [string[]]$Expect,
        [string[]]$Bind,
        [string[]]$FzfArgs
    )

    $pickerArgs = [System.Collections.Generic.List[string]]@('--preview-window', $PreviewWindow)
    if ($Preview)   { $pickerArgs.AddRange([string[]]@('--preview',   $Preview)) }
    if ($Header)    { $pickerArgs.AddRange([string[]]@('--header',    $Header)) }
    if ($Ansi)      { $pickerArgs.Add('--ansi') }
    if ($Multi)     { $pickerArgs.Add('--multi') }
    if ($Delimiter) { $pickerArgs.AddRange([string[]]@('--delimiter', $Delimiter)) }
    if ($WithNth)   { $pickerArgs.AddRange([string[]]@('--with-nth',  $WithNth)) }
    if ($Expect)    { $pickerArgs.AddRange([string[]]@('--expect', ($Expect -join ','))) }
    foreach ($b in $Bind) { $pickerArgs.AddRange([string[]]@('--bind', $b)) }
    if ($FzfArgs)   { $pickerArgs.AddRange([string[]]$FzfArgs) }

    $items = @(& $List)
    if (-not $items.Count) { Write-Host 'Nothing to pick from.'; return }
    $selected = Invoke-DFFzf -InputItems $items -FzfArgs $pickerArgs
    if (-not $selected) { return }

    if ($Expect) {
        # fzf prints the pressed key on the first line (empty string for Enter),
        # then the selection(s). Return both so the caller can branch on the key.
        $lines  = @($selected)
        $key    = $lines[0]
        $picked = @($lines | Select-Object -Skip 1 | ForEach-Object {
            if ($Parse) { $_ | ForEach-Object $Parse } else { $_ }
        })
        return [pscustomobject]@{ Key = $key; Selected = $picked }
    }

    foreach ($item in @($selected)) {
        $value = if ($Parse) { $item | ForEach-Object $Parse } else { $item }
        if ($Action) { & $Action $value } else { $value }
    }
}

# ---- Public/New-DFDirectory.ps1
#Requires -Version 7.2

function New-DFDirectory {
    <#
    .SYNOPSIS
        Creates a directory if it does not exist. Idempotent.
    .DESCRIPTION
        Wraps New-Item -ItemType Directory -Force, creating any missing parent
        directories. Succeeds silently if the directory already exists; emits a
        warning if creation fails. An absolute path is canonicalized with
        ConvertTo-DFPath first; a relative path is created relative to the
        current location. Null or empty paths are skipped. All DotForge
        directory creation uses this function.
    .PARAMETER Path
        Directory path to create. Empty or null values
        are skipped.
    .EXAMPLE
        New-DFDirectory "$Env:XDG_CONFIG_HOME/mytool"

        Creates the directory (and any missing parents) or does nothing if it exists.
    .OUTPUTS
        None. Creates the directory on disk.
    .LINK
        https://github.com/avodahrwx/DotForge/blob/main/docs/guide/pickers-and-helpers.md
    #>
    [CmdletBinding()]
    param([string]$Path)

    if ($Path) {
        # Canonicalize an absolute path (collapses .., native separators); leave a
        # relative path untouched so creating a relative dir stays valid and silent.
        if ([System.IO.Path]::IsPathRooted($Path)) { $Path = ConvertTo-DFPath $Path }
        try {
            New-Item -ItemType Directory -Force -Path $Path -ErrorAction Stop | Out-Null
            if (-not (Test-Path -LiteralPath $Path -PathType Container)) {
                throw [System.IO.IOException]::new("Cannot create '$Path' because a file or directory with the same name already exists.")
            }
        }
        catch {
            Write-Warning "DotForge: couldn't create '$Path': $($_.Exception.Message)"
        }
    }
}

# ---- Public/New-DFShim.ps1
#Requires -Version 7.2

function New-DFShim {
    <#
    .SYNOPSIS
        Creates a .cmd shim that forwards invocations to a target executable,
        preserving the caller's working directory and exit code.
    .DESCRIPTION
        Generates a Windows .cmd batch file in the shims directory that, when
        invoked, runs the target executable with all forwarded arguments from
        the caller's own current directory -- so relative-path arguments
        resolve the way the user expects -- and correctly propagates the exit
        code. Put the shims directory on $PATH once and create shims as needed.
        Accepts a DotForge tool name (DB lookup) or an explicit -Target path.
    .PARAMETER Target
        Path to the target executable; must be an existing file. Bypasses the
        tool registry lookup. When -Name is omitted, the shim
        name is derived from the target's basename (without extension).
    .PARAMETER Name
        Shim filename (without .cmd extension). When -Target is omitted, also
        used as the DotForge tool name to look up the executable path in the registry.
        Optional when -Target is given; derived from the target's basename if omitted.
    .PARAMETER ShimsPath
        Directory where the shim is written. Defaults to $DFConfig['ShimsPath'],
        then $HOME\.local\bin.
    .PARAMETER Force
        Overwrite an existing shim without error.
    .PARAMETER ToolsPath
        Override the tools directory (used in tests).
    .EXAMPLE
        New-DFShim 'C:\tools\grep\grep.exe'

        Creates $HOME\.local\bin\grep.cmd; name derived from the executable basename.
    .EXAMPLE
        New-DFShim -Name ripgrep

        Creates $HOME\.local\bin\ripgrep.cmd pointing at the ripgrep executable
        found via the DotForge tool registry. Warns if $HOME\.local\bin is not on PATH.
    .EXAMPLE
        New-DFShim 'C:\tools\myapp\myapp.exe' -Name myapp

        Creates a shim with an explicit name, bypassing name derivation.
    .EXAMPLE
        New-DFShim 'C:\tools\myapp\myapp.exe' -Force

        Overwrites an existing shim.
    .EXAMPLE
        New-DFShim -Name ripgrep -WhatIf

        Shows what would be created without writing any file.
    .OUTPUTS
        None. Writes <ShimsPath>\<Name>.cmd, creating the directory if needed.
        Errors (non-terminating) when neither -Target nor -Name is given, the
        target doesn't exist, the tool is unknown or not installed, or the shim
        already exists without -Force. Warns when the shims directory is not on
        PATH.
    .LINK
        https://github.com/avodahrwx/DotForge/blob/main/docs/guide/pickers-and-helpers.md
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([void])]
    param(
        [Parameter(Position = 0)]
        [string]$Target,

        [string]$Name,

        [string]$ShimsPath,

        [switch]$Force,

        [string]$ToolsPath
    )
    $refusal = Get-DFInputRefusal -Invocation $MyInvocation -Name $Name
    if ($refusal) { Write-Error $refusal; return }

    # 0. Derive Name from Target basename if not provided; error if neither given
    if ($Target -and -not $Name) {
        $Name = [IO.Path]::GetFileNameWithoutExtension($Target)
    } elseif (-not $Target -and -not $Name) {
        Write-Error 'DotForge: Provide -Target (path to executable) or -Name (tool registry lookup).'
        return
    }

    # 1. Resolve shims directory
    $shimsDir = if ($ShimsPath) {
        $ShimsPath
    } elseif (Get-DFConfig ShimsPath) {
        Get-DFConfig ShimsPath
    } else {
        Join-Path $HOME '.local' 'bin'
    }

    # Canonicalize (expands a ~ in ShimsPath / $DFConfig['ShimsPath'], collapses ..,
    # normalizes separators) before creating the dir, checking PATH, and naming the shim.
    $shimsDir = ConvertTo-DFPath $shimsDir

    # 2. Create directory (idempotent)
    New-DFDirectory $shimsDir

    # 3. PATH check
    $onPath = $Env:PATH -split [IO.Path]::PathSeparator |
        Where-Object { $_ -and [IO.Path]::IsPathRooted($_) } |
        ForEach-Object {
            try { ConvertTo-DFPath $_ } catch { }
        } |
        Where-Object { $_ -eq $shimsDir }
    if (-not $onPath) {
        Write-Warning "DotForge: '$shimsDir' is not on PATH — shims won't be invocable until it is added"
    }

    # 4. Resolve target executable
    $resolvedTarget = $null
    if ($Target) {
        if (-not (Test-Path $Target -PathType Leaf)) {
            Write-Error "DotForge: Target '$Target' does not exist or is not a file"
            return
        }
        $resolvedTarget = $Target
    } else {
        $dbArgs = if ($ToolsPath) { @{ ToolsPath = $ToolsPath } } else { @{} }
        $db = Import-DFToolDb @dbArgs
        if (-not $db.ContainsKey($Name)) {
            Write-Error "DotForge: Tool '$Name' not found in registry. Use -Target to specify the executable path."
            return
        }
        $executable = $db[$Name].executable
        $found = Get-Command $executable -ErrorAction Ignore
        if (-not $found) {
            Write-Error "DotForge: Tool '$Name' executable '$executable' not found on PATH. Is the tool installed?"
            return
        }
        $resolvedTarget = $found.Source
    }

    # 5. Shim existence check
    $shimPath = Join-Path $shimsDir "$Name.cmd"
    if ((Test-Path $shimPath) -and -not $Force -and -not $WhatIfPreference) {
        Write-Error "DotForge: Shim '$shimPath' already exists. Use -Force to overwrite."
        return
    }

    # 6. Write shim
    # No `cd` here: the shim must preserve the caller's own working directory
    # so relative-path arguments resolve the way the user expects, not against
    # the target executable's install directory.
    if ($PSCmdlet.ShouldProcess($shimPath, 'Create shim')) {
        $lines = @(
            '@echo off'
            'setlocal'
            "`"$resolvedTarget`" %*"
            'set "_exit=%ERRORLEVEL%"'
            'endlocal & exit /b %_exit%'
        )
        Set-Content -Path $shimPath -Value ($lines -join "`r`n") -Encoding ASCII -NoNewline
        Write-Verbose "DotForge: shim created → $shimPath"
    }
}

# ---- Public/Register-DFTool.ps1
#Requires -Version 7.2

function Register-DFTool {
    <#
    .SYNOPSIS
        Adds one or more tools to the current session, without restarting the shell.
    .DESCRIPTION
        Start-DFSession configures the tools your profile requests. Use
        Register-DFTool to add another tool (or +group) to the session you
        are in, for example to try one out, or after adopting it.
        Install-DFTool calls it for the tools it installs.

        Each named tool goes through the same steps Start-DFSession uses: its
        record is read, role winners are recomputed over the session's tools
        plus the new ones, and an installed tool that is set up is activated.
        One that isn't set up is left alone, and the warning names the
        command that sets it up. What activating does:

          1. Its XDG configuration: the env vars in xdg.vars.
          2. The non-XDG env vars in its "env" block.
          3. Its aliases and wrapper functions, and its declarative picker.
          4. For each role it wins, that role's variables and aliases.
          5. Its companion Tools/<name>.ps1 and its role hooks.

        A tool that isn't installed is reported as missing, a tool that fails
        is reported and the rest continue, and a tool you name is applied again
        even if it is already active (useful after changing its settings). Get-DFToolStatus shows the result. Registering a tool doesn't
        add it to your profile's Tools: add it there to load it in future
        sessions.

        Side effects: changes are scoped to the current session (env vars,
        functions, aliases, key bindings), except caches under
        $XDG_CACHE_HOME.
    .PARAMETER Name
        Tool names and +groups to add. An unknown name warns and is skipped.
    .PARAMETER ToolsPath
        Read tool records and companions from this directory instead of the
        module's Tools folder. Intended for tests.
    .EXAMPLE
        Register-DFTool -Name glow

        Adds glow to this session.
    .EXAMPLE
        Register-DFTool +git

        Adds every tool in the +git group (git, delta, gh, lazygit) to this session.
    .OUTPUTS
        None. Changes the current session.
    .LINK
        https://github.com/avodahrwx/DotForge/blob/main/docs/guide/configuration.md
    .LINK
        https://github.com/avodahrwx/DotForge/blob/main/docs/guide/safety.md
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory, Position = 0)][string[]]$Name,
        [string]$ToolsPath
    )
    $refusal = Get-DFInputRefusal -Invocation $MyInvocation -Name $Name
    if ($refusal) { Write-Error $refusal; return }
    if ($ToolsPath) { $ToolsPath = ConvertTo-DFPath $ToolsPath }

    # An old-style global $DFConfig is no longer read; say so instead of silently
    # dropping its settings (some of them, like SkipSetup, are protections).
    Assert-DFSessionConfigured
    $pathArgs = if ($ToolsPath) { @{ ToolsPath = $ToolsPath } } else { @{} }

    # The session's requested tools plus the new ones, so role winners are
    # computed over everything requested; tools already active are skipped.
    $request = [System.Collections.Generic.List[object]]::new()
    $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($entry in @(Get-DFStatusRequest)) { $request.Add($entry); $null = $seen.Add($entry.Name) }
    foreach ($e in @(Resolve-DFRequestedTools -Tools $Name -GroupDb (Get-DFGroupDb) -KnownTools @(Get-DFToolNames @pathArgs) -Source 'Register-DFTool')) {
        if ($seen.Add($e.Name)) { $e.RequestedBy = 'Register-DFTool'; $request.Add($e) }
    }

    # Tools you name are re-applied even if already active (e.g. after a config change).
    $reapply = @(foreach ($e in @(Resolve-DFRequestedTools -Tools $Name -GroupDb (Get-DFGroupDb) -KnownTools @(Get-DFToolNames @pathArgs) 3>$null)) { $e.Name })
    # ...and read again from disk, so a record you edited or copied to your own folder takes effect.
    # Warnings come from the activation's read below.
    if ($reapply) { $null = Import-DFToolDb -Name $reapply -Force @pathArgs 3>$null }
    $active = @(Invoke-DFSessionActivation -Request $request.ToArray() -Reactivate $reapply @pathArgs)
    if (-not (Get-DFConfig SkipConflictCheck -Default $false)) { Write-DFConflictNotice -Tools $active }
    foreach ($tool in $reapply) {
        $status = $script:DFSessionStatus[$tool]
        if ($status -and $status.State -in 'Skipped', 'NotSetUp', 'NeedsAdoption', 'Released') { Write-Warning "DotForge: $tool wasn't loaded: $($status.Detail)." }
    }
    Write-DFSessionNotice
}

# ---- Public/Remove-DFTool.ps1
#Requires -Version 7.2

function Remove-DFTool {
    <#
    .SYNOPSIS
        Removes tools through the package manager each one came from, then lists what DotForge left behind.
    .DESCRIPTION
        Before it asks, it shows which package manager uninstalls which package,
        which installation that is, and the other ones that stay. With -WhatIf
        it shows the same. Only the package is removed.

        It doesn't uninstall anything when it can't tell which of several
        installations the package is, when the package manager lists several
        packages for one program, or when the program is another package's. It
        says why, and how to do it with the package manager. -Force doesn't
        change that. Right before each uninstall it looks again, and stops when
        something isn't what you agreed to.

        Dependents: a tool that another tool on this PC needs, loaded in this
        shell or not (directly, or as the only member of a required role it
        has), is refused, naming the
        dependents, unless they are named too: then they are removed first. -Force removes it anyway. -IncludeDependents follows the
        requires chains and removes the dependents too, dependents first,
        after one confirmation for the whole list.

        Two tools can come from one package (openssh and sshd from Microsoft's
        OpenSSH preview). It is removed only when you name every one of them
        that you use; -Force doesn't change that.

        A package manager that still has packages installed is always refused
        unless you pass -Force, and the packages it installed are never removed
        with it. So is a version manager (fnm, mise), which can't list what it
        installed.

        When another installation of the tool stays, so do DotForge's settings
        for it. If the one that went was the one in use, new shells leave the
        tool out until you adopt the other one with Initialize-DFTool.

        Otherwise it lists what is left: config files DotForge seeded, the
        changes a tool's one-time setup recorded, and the tool's entry in your
        Tools setting (DotForge never edits your profile). The setup record is
        kept, so a reinstall doesn't run setup again. The tool shows as Missing
        in Get-DFToolStatus, and one you installed by name is no longer loaded
        in new shells; its aliases and functions stay until you open a
        new shell.
    .PARAMETER Name
        Tools to remove.
    .PARAMETER Force
        Remove a tool other tools require, or a manager that still has packages.
    .PARAMETER IncludeDependents
        Also remove the active tools that require these, dependents first.
    .PARAMETER ToolsPath
        Tools folder. Default: the module's Tools/.
    .EXAMPLE
        Remove-DFTool -Name glow

        Asks once, removes glow through the manager that installed it, and lists its leftovers.
    .EXAMPLE
        Remove-DFTool -Name fzf -IncludeDependents -WhatIf

        Shows that PSFzf would be removed first, then fzf, without removing anything.
    .OUTPUTS
        PSCustomObject per tool: Tool, Result (Removed, Refused, NotInstalled, Failed, Skipped), Detail.
    .LINK
        https://github.com/avodahrwx/DotForge/blob/main/docs/guide/getting-started.md
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory, Position = 0)][string[]]$Name,
        [switch]$Force,
        [switch]$IncludeDependents,
        [string]$ToolsPath
    )
    $refusal = Get-DFInputRefusal -Invocation $MyInvocation -Name $Name
    if ($refusal) { Write-Error $refusal; return }
    $pathArgs = if ($ToolsPath) { @{ ToolsPath = $ToolsPath } } else { @{} }
    foreach ($setupFile in Get-DFSetupFile) { . $setupFile }
    $db = Import-DFToolDb @pathArgs
    $run = New-DFUninstallRun -Name $Name -ToolDb $db -Force:$Force -IncludeDependents:$IncludeDependents @pathArgs
    $run.Result
    if (-not $run.Order) { return }
    Write-DFUninstallPlan -Plan @($run.Order | ForEach-Object { $run.Plans[$_] } | Where-Object { $_ }) -Gone $run.Gone -Note (Get-DFUninstallNote -Run $run)
    if ($PSCmdlet.ShouldProcess($run.Order -join ', ', 'Remove (in this order)')) { Invoke-DFUninstallRun -Run $run -ToolDb $db -Force:$Force @pathArgs }
}

# ---- Public/Reset-DFTool.ps1
#Requires -Version 7.2

function Reset-DFTool {
    <#
    .SYNOPSIS
        Releases tools: DotForge stops managing them. The programs, your settings and your data stay.
    .DESCRIPTION
        The programs stay installed, and every file of yours stays where it is.
        DotForge undoes only what it knows it made, that you didn't change, and
        that nothing else needs: a line in your git settings, a theme file, a
        link to a file. Everything else stays, and the plan says why.

        Some programs only find your settings because DotForge tells them where
        they are. For those you get a line for your PowerShell profile. The
        instructions are on the screen, and saved as a page in your home folder
        (dotforge-released-<date>.md), which is still there when you have
        uninstalled DotForge.

        The plan is shown first, and confirmed once, also for many tools. With
        -WhatIf you only see the plan. What is loaded in this shell stays
        loaded.

        A released tool doesn't come back by itself: new shells leave it out,
        also when your config still asks for it, until you adopt it again with
        Initialize-DFTool. Get-DFToolStatus -Released lists the tools you
        released, with what stayed and how to use their settings.

        A tool that another managed tool needs isn't released, unless you name
        both. It never installs, updates or uninstalls anything. To uninstall a
        tool, use Remove-DFTool.
    .PARAMETER Name
        Tools (and +groups) to release. +managed stands for every tool DotForge
        manages.
    .PARAMETER InputObject
        Names, or objects that stand for a tool, from the pipeline: what
        Get-DFToolStatus or Get-DFTool returns, or objects of your own with a
        Name. Only the name is used. Anything else, such as a file, stops the
        command before it does anything.
    .PARAMETER PassThru
        Also return one result object per tool (otherwise only the summary
        is printed). With -WhatIf, only for the tools that would be left alone.
    .PARAMETER ToolsPath
        Tools folder. Default: the module's Tools/.
    .EXAMPLE
        Reset-DFTool bat -WhatIf

        Shows what releasing bat would change, and what it needs afterwards.
    .EXAMPLE
        Reset-DFTool bat, delta

        Releases both. They stay installed.
    .EXAMPLE
        Reset-DFTool +managed

        Releases every tool, for example before you uninstall DotForge.
    .OUTPUTS
        None, or with -PassThru PSCustomObject. One per tool: Tool, Result (Released, NotManaged, Needed or Failed), Detail, Lines.
        Needed: another managed tool needs it, so it stays managed. Lines: what to add to your PowerShell profile for it.
    .LINK
        https://github.com/avodahrwx/DotForge/blob/main/docs/guide/getting-started.md
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSShouldProcess', '', Justification = 'Invoke-DFRelease asks once for the whole plan, and stops after it with -WhatIf.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'An answer to the person who ran the command, not output for a script.')]
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Position = 0)][AllowNull()][object[]]$Name,
        [Parameter(ValueFromPipeline)][AllowNull()][object]$InputObject,
        [switch]$PassThru,
        [string]$ToolsPath
    )
    begin {
        # Into this function's scope: no shell pays for this code until the command runs.
        foreach ($setupFile in Get-DFSetupFile) { . $setupFile }
        $names = [System.Collections.Generic.List[string]]::new()
        # The same tools give the same result, typed, as an argument or piped.
        $add = {
            param($Item)
            if ($null -eq $Item) { return }
            $tool = Get-DFPipedToolName -InputObject $Item
            if ($null -eq $tool) { $PSCmdlet.ThrowTerminatingError((New-DFNotAToolError -InputObject $Item -Command 'Reset-DFTool' -Verb 'release' -Done 'released')) }
            if ($tool) { $names.Add($tool) }
        }
        foreach ($item in $Name) { . $add $item }
    }
    process { foreach ($item in @($InputObject)) { . $add $item } }
    end {
        if (-not $names.Count) {
            if ($PSCmdlet.MyInvocation.ExpectingInput -or $PSBoundParameters.ContainsKey('Name')) { Write-Host "DotForge: there's nothing to release."; return }
            Write-Error 'DotForge: say which tools to release: Reset-DFTool bat, or Reset-DFTool +managed for all of them. Get-DFToolStatus -Managed lists them.'
            return
        }
        Invoke-DFReleaseCommand -Name $names.ToArray() -PassThru:$PassThru -ToolsPath $ToolsPath -SkipConfirm:($PSBoundParameters.ContainsKey('Confirm') -and -not $PSBoundParameters['Confirm'])
    }
}

# ---- Public/Set-DFToolTheme.ps1
#Requires -Version 7.2

function Set-DFToolTheme {
    <#
    .SYNOPSIS
        Switches an active tool's theme for the rest of this session.
    .DESCRIPTION
        For a tool whose theme block DotForge applies itself: resolves -Theme
        like the configured one (theme map, theme files, built-in names, with a
        warning and the tool's fallback for a name it doesn't know), re-applies
        the theme's environment variables, and makes the tool's wrapper use it
        from the next call. The choice is explicit, so it replaces a value you
        set outside DotForge.

        It lasts for this session; to keep it, set the tool's theme key (for
        example $DFConfig GlowTheme) in your profile. A tool whose theme is
        applied by its companion names its own command instead, and a theme
        written to a config file once, at setup, can't be switched here.
    .PARAMETER Name
        The tool, e.g. glow. Tab completion lists active tools with a theme.
    .PARAMETER Theme
        A theme name, or the full path to a theme file for tools that read theme files.
    .EXAMPLE
        Set-DFToolTheme glow dracula

        Renders Markdown with glow's dracula style for the rest of the session.
    .EXAMPLE
        Set-DFToolTheme bat 'Monokai Extended'

        Switches bat's BAT_THEME.
    .OUTPUTS
        PSCustomObject: Name, Native, Value (what the tool is given) and Explicit.
    .LINK
        https://github.com/avodahrwx/DotForge/blob/main/docs/guide/configuration.md
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory, Position = 0)]
        [ArgumentCompleter({
            param($commandName, $parameterName, $wordToComplete)
            # Runs outside the module: exported commands only.
            $active = @(Get-DFToolStatus 3>$null | Where-Object { $_.State -eq 'Active' -and $_.Name -like "$wordToComplete*" } | ForEach-Object { $_.Name } | Sort-Object)
            $active | Where-Object { (Get-DFTool -Name $_).theme }
        })]
        [string]$Name,
        [Parameter(Mandatory, Position = 1)][string]$Theme
    )
    $refusal = Get-DFInputRefusal -Invocation $MyInvocation -Name $Name
    if ($refusal) { Write-Error $refusal; return }
    $tool = if ($script:DFSessionToolDb) { $script:DFSessionToolDb[$Name] }
    if (-not $tool -or -not (Test-DFToolActive $Name)) { Write-Error "DotForge: $Name isn't active in this session."; return }
    if (-not $tool.theme) { Write-Error "DotForge: $Name has no theme to switch."; return }
    # A companion that applies its theme in code names a function that takes the theme's value
    # (the native name, checked against valid, or the fallback).
    if ($tool.theme.apply) {
        # Defined by the companion only when it applies the theme (a prompt engine, only when it won).
        if (-not (Get-Command -Name $tool.theme.apply -ErrorAction Ignore)) {
            Write-Error "DotForge: $Name's theme isn't applied in this session ($($tool.theme.apply) isn't defined)."
            return
        }
        $resolved = Resolve-DFToolTheme -Tool $tool -Name $Theme
        Set-DFSessionTheme -Name $Name -Theme $resolved
        if ($resolved.Value) { & $tool.theme.apply -Name $resolved.Value }
        return $resolved
    }
    if ($tool.theme.command) { Write-Error "DotForge: $Name's theme is applied by its companion; use $($tool.theme.command)."; return }
    if (-not (Test-DFThemeSwitchable -Tool $tool)) {
        Write-Error "DotForge: $Name's theme is written to its config once, at setup, so it can't be switched live; edit its config file."
        return
    }
    $resolved = Resolve-DFToolTheme -Tool $tool -Name $Theme
    Set-DFSessionTheme -Name $Name -Theme $resolved
    Set-DFToolThemeEnv -Tool $tool -Theme $resolved -ExplicitReason "Set-DFToolTheme chose '$Theme'"
    $resolved
}

# ---- Public/Show-DFCommand.ps1
#Requires -Version 7.2

function Show-DFCommand {
    <#
    .SYNOPSIS
        Says what runs when you type a command name, with the flags of zsh's whence.
    .DESCRIPTION
        Looks where the shell looks: names that a coreutils takes in the line you type, aliases, functions, PowerShell's commands,
        and programs on PATH. Without a flag it prints the program's path, or what the alias stands for. Without a name it lists the
        names that more than one tool wants, and who has them (Get-DFCommandChoice).

        Flags can be combined, as in zsh: whence -ca cat.

          -v  a sentence for each name, with the reason, and who else has the name
          -c  which's form: cat: aliased to bat. Prints the text of a function
          -a  everything that has the name, in order, not only the first
          -p  only programs on PATH
          -w  one word for each: alias, function, builtin (a PowerShell command), command (a program) or none
          -f  the text of a function, instead of its name
          -m  the names are patterns: whence -m 'mux*'
          -s  where a link leads: path -> target

        A name that doesn't exist prints nothing, except with -v, -c and -w. The words "not found" go to the screen only, never into a
        variable or pipeline.
    .EXAMPLE
        whence cat

        Prints bat when cat runs bat.
    .EXAMPLE
        whence -v cat

        Prints a sentence: what cat is, why, and which other tools have a cat.
    .EXAMPLE
        whence -ca cat

        Lists every cat, in the order the shell looks.
    .OUTPUTS
        System.String. Without a name, DotForge.CommandChoice.
    .LINK
        https://github.com/avodahrwx/DotForge/blob/main/docs/guide/coreutils-conflicts.md
    #>
    # No param block: PowerShell would refuse zsh's combined flags (-ca).
    $flags = [System.Collections.Generic.HashSet[char]]::new()
    $names = [System.Collections.Generic.List[string]]::new()
    foreach ($word in @($args) + @($input)) {
        if ("$word" -cnotmatch '^-(\w+):?$') { foreach ($name in $word) { $names.Add("$name") }; continue }
        $letters = $Matches[1]
        if ($letters -eq 'All') { $letters = 'a' }   # which's old switch
        foreach ($letter in $letters.ToCharArray()) {
            if ('vcapwfms'.IndexOf($letter) -lt 0) { Write-Error "whence doesn't know -$letter. It knows -v, -c, -a, -p, -w, -f, -m and -s."; return }
            $null = $flags.Add($letter)
        }
    }
    if (-not $names.Count) { Get-DFCommandChoice; return }
    if ($flags.Contains('m')) { $names = @(Find-DFCommandName -Pattern $names -ProgramOnly:$flags.Contains('p')) }
    foreach ($name in $names) {
        $found = @(Get-DFCommandMeaning -Name $name -ProgramOnly:$flags.Contains('p'))
        if (-not $found) {
            if ($flags.Contains('w')) { "${name}: none" }
            elseif ($flags.Contains('v') -or $flags.Contains('c')) { Write-Host "$name not found" }
            continue
        }
        if (-not $flags.Contains('a')) { $found = @($found[0]) }
        foreach ($meaning in $found) { Format-DFCommandMeaning -Meaning $meaning -Flag ([string]::new(@($flags))) }
        if ($flags.Contains('v') -and -not $flags.Contains('a') -and -not $flags.Contains('w')) {
            "  why: $(Get-DFCommandReason -Meaning $found[0])"
            $others = (Get-DFCommandChoice -Name $name).Others
            if ($others) { "  also: $others" }
        }
    }
}

function Get-DFWhich {
    <#
    .SYNOPSIS
        Says what runs when you type a command name: a program's path, or what the alias stands for.
    .DESCRIPTION
        The same as whence -c, as in zsh, and takes the same flags (see Show-DFCommand). For a program it prints only the path, so
        & (which git) works. For an alias or a function it says what that runs. which -p looks only for programs on PATH, and which -a
        lists everything that has the name.
    .EXAMPLE
        which git

        Prints the path of git.
    .EXAMPLE
        which cat

        Prints cat: aliased to bat when cat runs bat.
    .EXAMPLE
        which -a python

        Lists every python, in the order the shell looks.
    .OUTPUTS
        System.String.
    .LINK
        https://github.com/avodahrwx/DotForge/blob/main/docs/guide/pickers-and-helpers.md
    #>
    $names = @($input)
    if (-not $args.Count -and -not $names) { Write-Error 'which needs a command name.'; return }
    Show-DFCommand -c @args @names
}

# ---- Public/Start-DFSession.ps1
#Requires -Version 7.2

function Start-DFSession {
    <#
    .SYNOPSIS
        Configures the tools you request for this PowerShell session. Call it once, from your profile.
    .DESCRIPTION
        Start-DFSession is DotForge's profile entry point:
          1. Stores the configuration (unknown keys warn): -Config when given,
             else the config file, $XDG_CONFIG_HOME/dotforge/config.psd1
             (~/.config/dotforge/config.psd1). -Config replaces the file
             entirely; the two are never merged. The file is a PowerShell data
             file (literal values and comments, no code). With no file, one
             that can't be read, or no usable Tools, it loads nothing and says
             what to correct.
          2. Exports the XDG folders (XDG_CONFIG_HOME and the rest).
          3. Resolves Tools and ExcludeTools: +groups expand, exclusions win.
          4. Reads only the requested tools' records, checks which are
             installed, and picks role winners among them.
          5. Activates each installed tool that is set up: environment
             variables, aliases, pickers, companion, role hook. One tool's
             failure never stops the rest. Nothing is set up here:
             Initialize-DFTool and Install-DFTool do that.
          6. Checks for coreutils shadowing DotForge's commands (SkipConflictCheck
             turns this off).
          7. Warns about requested tools that aren't installed, aren't set up
             or failed, with the command to run.

        With ShowBanner, it clears the screen (unless BannerClear is $false)
        and prints one line at once; slow banner work (fastfetch, drive health,
        the public IP) runs in the background while tools load, and the banner
        prints a line at a time when the load ends.

        Tools that aren't requested are never looked at, except those
        another tool needs. Put +manual in Tools to also load every tool you
        installed by name (settings without a Tools line do that), or +managed
        for every tool DotForge manages on this PC. Nothing is installed: run
        Install-DFTool -Missing for that. Calling Start-DFSession again
        applies the new config and activates newly requested tools; a tool no
        longer requested stays active until you open a new shell.

        Config keys (see docs/guide/configuration.md for all of them):
            Tools              Tool names and +groups to configure.
            ExcludeTools       Tool names and +groups to leave out.
            Defaults           Role -> preferred tool, e.g. @{ prompt = 'starship' }.
            Theme              Shared theme name.
            SkipSetup          Tools whose one-time setup never runs.
            SkipConflictCheck  $true skips the coreutils shadowing check.
            Commands           Command name -> the tool that gets it, 'powershell' or 'dotforge'.
    .PARAMETER Config
        The session configuration hashtable. Optional: without it, the config
        file is read. When given, the config file is not read at all.
    .PARAMETER ToolsPath
        Read tool records and companions from this folder instead of the
        module's Tools/. For testing and custom tool sets.
    .EXAMPLE
        Import-Module DotForge
        Start-DFSession

        Configures what ~/.config/dotforge/config.psd1 asks for, e.g. a file
        holding @{ Tools = @('+core', 'starship'); Theme = 'catppuccin-mocha' }.
    .EXAMPLE
        Import-Module DotForge
        Start-DFSession -Config @{ Tools = @('+core', 'starship'); ExcludeTools = @('less') }

        Configures every +core tool except less, plus starship, ignoring the config file.
    .EXAMPLE
        $DFConfig = @{ Tools = @('+core', '+git'); Defaults = @{ pager = 'moor' }; Theme = 'catppuccin-mocha' }
        Start-DFSession -Config $DFConfig

        Keeps the configuration in a variable of your own. DotForge doesn't read
        the variable itself, only what you pass.
    .OUTPUTS
        None. See Get-DFToolStatus for what the session decided.
    .LINK
        https://github.com/avodahrwx/DotForge/blob/main/docs/guide/getting-started.md
    #>
    [CmdletBinding()]
    param(
        [System.Collections.IDictionary]$Config,
        [string]$ToolsPath
    )
    $refusal = Get-DFInputRefusal -Invocation $MyInvocation
    if ($refusal) { Write-Error $refusal; return }
    $pathArgs = if ($ToolsPath) { @{ ToolsPath = $ToolsPath } } else { @{} }

    Write-DFDevBuildNotice
    # -Config replaces the config file entirely; the two are never merged.
    $fromFile = -not $PSBoundParameters.ContainsKey('Config')
    $configArgs = if ($fromFile) { @{} } else { @{ Config = $Config } }
    $problem = Use-DFSessionConfig @configArgs
    Set-DFXdgEnvironment
    if ($problem) {
        # Nobody knows which tools you want, so none loads. What an open shell has stays.
        Set-DFConfigOrigin -FromFile:$fromFile
        Write-Warning (Format-DFConfigProblem -Problem $problem -Result 'nothing was loaded' -Then 'open a new shell')
        return
    }

    $request = @(Get-DFSessionRequest -KnownTools @(Get-DFToolNames @pathArgs))
    # ShowBanner: the first line now, the rest's slow parts in the background while tools load.
    $banner = Start-DFBanner -Tools @($request | Where-Object { -not $_.Excluded } | ForEach-Object { $_.Name })

    # A second call only adds; a tool that is no longer requested can't be
    # cleanly undone (aliases, environment, prompt hooks), so say so.
    if ($script:DFSessionStatus) {
        $asked = @($request | Where-Object { -not $_.Excluded } | ForEach-Object { $_.Name })
        $dropped = @($script:DFSessionStatus.Values | Where-Object { $_.State -eq 'Active' -and $_.Name -notin $asked } | ForEach-Object { $_.Name })
        # One that isn't asked for may still load for another tool.
        if ($dropped) { $still = @(Get-DFLoadName -Request $request @pathArgs); $dropped = @($dropped | Where-Object { $_ -notin $still }) }
        if ($dropped) {
            Write-Warning "DotForge: $($dropped -join ', ') $(if ($dropped.Count -eq 1) { 'is' } else { 'are' }) no longer requested, but $(if ($dropped.Count -eq 1) { 'stays' } else { 'stay' }) active until you open a new shell."
        }
    }

    Start-DFOutsideRepair @pathArgs
    $shown = $false
    try {
        $null = Invoke-DFSessionActivation -Request $request @pathArgs
        # Before the notices, so warnings print under the banner.
        Show-DFBanner -State $banner
        $shown = $true
    } finally {
        # A failed or stopped load leaves no banner work running.
        if (-not $shown) { Stop-DFBanner -State $banner }
        Set-DFBannerSessionStarted
    }

    if (-not (Get-DFConfig SkipConflictCheck -Default $false)) {
        $activeNames = @($script:DFSessionStatus.Values | Where-Object State -eq 'Active' | ForEach-Object { $_.Name })
        $active = if ($activeNames) { @((Import-DFToolDb -Name $activeNames @pathArgs).Values) } else { @() }
        Write-DFConflictNotice -Tools $active
    }
    $newSteps = -not $ToolsPath -and (Test-DFNewSetupStep)   # the version is the shipped tools'
    Write-DFSessionNotice -NewSetupSteps:$newSteps
    if ($newSteps -and -not @($script:DFSessionStatus.Values | Where-Object State -eq 'Missing')) {
        Write-Warning "DotForge: this version has new setup steps. Run $(Get-DFNextCommand -For NewSteps)."
    }
    Register-DFIdleRepair
}

# ---- Public/Sync-DFTool.ps1
#Requires -Version 7.2

function Sync-DFTool {
    <#
    .SYNOPSIS
        Installs and sets up what your config asks for and this PC doesn't have yet. With -Prune, also offers to uninstall the tools you took out of it.
    .DESCRIPTION
        Shows one plan and asks once. The plan has every tool in Tools, and what
        it requires, that isn't installed or isn't fully set up, as
        Install-DFTool would do it. A tool you took out of Tools stays
        installed (new shells just don't load it), and is named at the end.

        With -Prune, the plan also has the tools you took out. Only one that
        DotForge installed, and that is still that copy, is offered for
        uninstall. One that another tool on this PC needs is kept, and so is a
        package manager that still has packages of its own. A tool you
        installed by name (Install-DFTool <name>) is never offered, and neither
        is one in ExcludeTools that is still in Tools.

        Nothing is ever uninstalled without your answer. With no one to ask,
        and with -UseDefaults or -Confirm:$false, it only adds. Nothing is
        offered either while your config has a mistake in it, even one
        misspelled name, or when Tools names no tool and no group other than
        +manual and +managed.

        If your session's settings came from the config file, the file is read
        again first, so an edit counts without opening a new shell. Without a
        config file, or with one that can't be read, it does nothing.
    .PARAMETER Prune
        Also offer to uninstall the tools you took out of Tools.
    .PARAMETER UseDefaults
        Don't ask: take the default for every open choice, and uninstall nothing.
    .PARAMETER PassThru
        Also return one result object per tool (otherwise only the summary
        is printed).
    .PARAMETER ToolsPath
        Tools folder. Default: the module's Tools/.
    .EXAMPLE
        Sync-DFTool -WhatIf

        Shows what your config asks for that this PC doesn't have. Changes nothing.
    .EXAMPLE
        Sync-DFTool

        After you added to Tools: shows the plan, asks once, then installs and sets up.
    .EXAMPLE
        Sync-DFTool -Prune

        After you took tools out of Tools: also offers to uninstall the ones DotForge installed.
    .OUTPUTS
        None. With -PassThru, a PSCustomObject per tool: Tool, Result, Detail. Besides Install-DFTool's results: Removed and Refused.
    .LINK
        https://github.com/avodahrwx/DotForge/blob/main/docs/guide/getting-started.md
    #>
    [CmdletBinding(SupportsShouldProcess, PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param([switch]$Prune, [switch]$UseDefaults, [switch]$PassThru, [string]$ToolsPath)
    $refusal = Get-DFInputRefusal -Invocation $MyInvocation
    if ($refusal) { Write-Error $refusal; return }
    # Into this function's scope: no shell pays for this code until the command runs.
    foreach ($setupFile in Get-DFSetupFile) { . $setupFile }
    Invoke-DFInstallCommand -Mode Sync -Prune:$Prune -UseDefaults:$UseDefaults -PassThru:$PassThru -ToolsPath $ToolsPath -SkipConfirm:($PSBoundParameters.ContainsKey('Confirm') -and -not $PSBoundParameters['Confirm'])
}

# ---- Public/Update-DFModule.ps1
#Requires -Version 7.2

function Update-DFModule {
    <#
    .SYNOPSIS
        Shows which of your PowerShell modules have updates, updates them, removes old versions, and updates PowerShell's help files.
    .DESCRIPTION
        Covers the modules installed from a gallery with PowerShell's module
        commands, for you and for all users. A module installed both for you
        and for all users is handled as two. Installed scripts are left out.

        With no options, shows a table and changes nothing. The Update
        column shows the newer version, "up to date", "unknown" when the
        gallery can't be reached or doesn't list the module (-Verbose shows
        why) or PowerShell didn't record which gallery it came from, or "managed by DotForge" for a module that one of DotForge's
        tools installs, with the Update-DFTool command to use for it. Each
        module is looked up in the repository it was installed from. Previews
        are never offered; an installed preview newer than the latest stable
        release is up to date.

        -All updates every module that has an update. -Name updates only the
        named ones. Each is updated to the exact version shown, in its own
        scope, from the repository it was installed from. That repository is
        trusted for this one update; your saved setting doesn't change. The
        old version stays installed unless you add -Prune. Afterwards the
        installed versions are read again, and the result is Updated only if
        the new one is there. One failure doesn't stop the rest.

        Skipped, with the reason: modules managed by DotForge, modules whose
        available version is unknown, and modules installed for all users
        unless this shell has administrator rights.

        PowerShell also updates the modules an updated one needs. If that
        installs another version of a module managed by DotForge, the result
        says so.

        -Prune then removes old versions, once every update is done. It keeps
        the newest version in each scope, and any older one that is loaded in
        this shell or that another installed module needs: for each need, the
        newest version that meets it. To find out, it reads the manifest of
        every module PowerShell can find. If one can't be read, or anything
        else isn't certain, whatever that could affect stays, and the result
        says why. Nothing is removed for a module that was skipped or whose
        update failed. It can't see a version that is loaded in another shell,
        or that only a script, your profile or another user's module asks for.

        -UpdateHelp updates PowerShell's help files with Update-Help. Alone, it
        touches no modules; with -All or -Name, it runs last. It covers every
        module on the PC, not only the named ones, and saves the files for you,
        not for all users. PowerShell checks each module's help at most once a
        day. Many modules have no downloadable help, so any problems are shown
        as one warning (-Verbose shows the details), and they don't change the
        results.
    .PARAMETER Name
        Modules to update, by exact name. One that isn't installed from a gallery gives a warning.
    .PARAMETER All
        Update every module that has an update.
    .PARAMETER Prune
        With -All or -Name: also remove the old versions of those modules, including modules already up to date.
    .PARAMETER UpdateHelp
        Update PowerShell's help files for all modules. Alone, or after everything else with -All or -Name.
    .EXAMPLE
        Update-DFModule

        Shows the table of modules and their updates.
    .EXAMPLE
        Update-DFModule | Where-Object State -eq Outdated

        Shows only the modules that have an update.
    .EXAMPLE
        Update-DFModule -All -WhatIf

        Shows which modules would be updated, and to which version, without updating them.
    .EXAMPLE
        Update-DFModule -Name Pester, ImportExcel

        Updates only Pester and ImportExcel.
    .EXAMPLE
        Update-DFModule -All -Prune -WhatIf

        Shows what would be updated and which old versions would be removed, and changes nothing. With -Verbose, it also
        shows which old versions would be kept, and why.
    .EXAMPLE
        Update-DFModule -Name Pester -Prune | Select-Object -ExpandProperty Kept

        Updates Pester, removes its old versions, and lists the ones that were kept, with the reason.
    .EXAMPLE
        Update-DFModule -UpdateHelp

        Updates PowerShell's help files, and no modules.
    .OUTPUTS
        With no options, DotForge.ModuleUpdate, one per module and scope: Module, Scope (CurrentUser, AllUsers),
        Installed, Update, and State (Outdated, UpToDate, Unknown, Managed), Available and Repository.
        Otherwise DotForge.ModuleResult: Module, Scope, Result (Updated, UpToDate, Failed, Skipped), Version (the newest
        installed now), Removed (versions), Kept (old versions that stayed, each with Version and Reason) and Detail. Removed and
        Kept are filled in only with -Prune. With -WhatIf, a module that would change has no result.
        -UpdateHelp alone gives no output.
    .LINK
        https://github.com/avodahrwx/DotForge/blob/main/docs/reference.md
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'Console notes, kept out of the output objects, as in Update-DFTool.')]
    [CmdletBinding(SupportsShouldProcess, DefaultParameterSetName = 'Show')]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory, ParameterSetName = 'Name', Position = 0)][string[]]$Name,
        [Parameter(Mandatory, ParameterSetName = 'All')][switch]$All,
        [switch]$Prune,
        [switch]$UpdateHelp
    )
    $refusal = Get-DFInputRefusal -Invocation $MyInvocation
    if ($refusal) { Write-Error $refusal; return }
    # -All:$false counts as leaving it out. Not a throw: with -ErrorAction SilentlyContinue, a function carries on after one.
    if ($Prune -and -not $Name -and -not $All) {
        $problem = [ArgumentException]::new('-Prune removes old versions, so it needs to know of which modules: add -Name, or -All for every module.')
        $PSCmdlet.ThrowTerminatingError([System.Management.Automation.ErrorRecord]::new($problem, 'PruneNeedsNameOrAll', 'InvalidArgument', $null))
    }
    if ($UpdateHelp -and -not $Name -and -not $All) { Update-DFPowerShellHelp -Cmdlet $PSCmdlet; return }
    $toolDb = Import-DFToolDb
    $managed = Get-DFManagedModule -ToolDb $toolDb
    $readProblems = @()
    $installed = @(Get-DFInstalledModule -WarningVariable readProblems)
    $selected = $installed
    if ($Name) {
        $selected = @($installed | Where-Object Name -in $Name)
        $found = @($selected | ForEach-Object { $_.Name })
        foreach ($unknown in $Name | Where-Object { $_ -notin $found } | Sort-Object -Unique) {
            Write-Warning "DotForge: '$unknown' isn't a module installed from a gallery."
        }
    }
    if (-not $installed) {
        Write-Host 'DotForge: no modules installed from a gallery were found.'
        if ($UpdateHelp) { Update-DFPowerShellHelp -Cmdlet $PSCmdlet }
        return
    }
    $rows = Get-DFModuleUpdate -Installed $selected -Managed $managed
    # Not the parameter set's name: -All:$false must only list.
    if (-not $Name -and -not $All) { $rows; return }

    $elevated = Test-DFElevated
    $anyUpdated = $false
    $toPrune = [System.Collections.Generic.List[object]]::new()
    $unconfirmed = @()
    foreach ($row in $rows) {
        $skipReason = Get-DFModuleSkipReason -Row $row -Elevated $elevated
        $result = $null
        if ($skipReason) { $result = New-DFModuleResult -Row $row -Result Skipped -Detail $skipReason }
        elseif ($row.State -eq 'UpToDate') { $result = New-DFModuleResult -Row $row -Result UpToDate -Detail "$($row.Installed) is up to date" }
        elseif ($PSCmdlet.ShouldProcess("$($row.Module) $($row.Installed) ($($row.Scope))", "Update to $($row.Available) from $($row.Repository)")) {
            $before = @(Get-DFModuleVersionKey -Installed $installed)
            $outcome = Invoke-DFModuleUpdate -Row $row -Installed $installed -Managed $managed
            $installed = $outcome.Installed
            $result = $outcome.Result
            if ($result.Result -eq 'Updated') { $anyUpdated = $true }
            # What a failed update installed, dependencies included, may be incomplete.
            else { $unconfirmed += @(Get-DFModuleVersionKey -Installed $installed | Where-Object { $_ -notin $before }) }
        }
        # Still no result: -WhatIf only previewed the update, or you declined it.
        if ($Prune -and ($result -or $WhatIfPreference)) { $toPrune.Add([pscustomobject]@{ Row = $row; Result = $result }) }
        elseif ($result) { $result }
    }

    # Only after every update: one can change what a module needs, or bring a newer version of another module.
    $doubt = if ($toPrune.Count) { Get-DFPruneDoubt -ToolDb $toolDb -ReadProblem @(foreach ($problem in $readProblems) { "$problem" }) }
    foreach ($module in $toPrune) {
        $pruned = Invoke-DFModulePrune -Row $module.Row -Result $module.Result -Installed $installed -Doubt $doubt -Unconfirmed $unconfirmed -Cmdlet $PSCmdlet
        $installed = $pruned.Installed
        if ($pruned.Result) { $pruned.Result }
    }
    if ($UpdateHelp) { Update-DFPowerShellHelp -Cmdlet $PSCmdlet }
    if ($anyUpdated) { Write-Host 'Open a new shell to use the new versions.' }
}

# ---- Public/Update-DFTool.ps1
#Requires -Version 7.2

function Update-DFTool {
    <#
    .SYNOPSIS
        Shows which of your tools have updates, and updates them through the manager each came from.
    .DESCRIPTION
        Each tool's manager is found by asking the managers of its own sources;
        a tool installed through two managers is reported under the first one
        found, in install precedence (InstallVia, the tool's install.prefer,
        InstallOrder, DotForge's order).

        With no -Name or -All, shows a table for the session's active tools
        (Tool, Manager, Installed, Update: the newer version, "up to date",
        "unknown" when the manager can't say, or why the tool can't be
        updated) and changes nothing.

        -All updates every active tool that has an update, plus the unknowns
        (the manager does nothing for one that is current). -Name does the same
        for the named tools. Tools are updated in one call per manager where
        the manager allows it. A manager that needs administrator rights gets
        them the way Install-DFTool does. A failed update shows the manager's
        last lines; -Verbose shows all of its output.

        An update can break a tool's setup: some packages delete the files
        beside the program, or change a variable. DotForge looks right before
        and right after, puts its own files, links and desktop settings back,
        and says so. What it changed of yours is only reported.

        Runtimes that a version manager owns (node through fnm or mise, Python
        through uv or pymanager) aren't updated here: the table names the
        manager to use.

        The PowerShell that DotForge runs in isn't updated from inside itself:
        the table shows the new version and the command to run in cmd.
    .PARAMETER Name
        Tools to update.
    .PARAMETER All
        Update every active tool that has an update.
    .PARAMETER ToolsPath
        Tools folder. Default: the module's Tools/.
    .EXAMPLE
        Update-DFTool

        Shows the update table for the session's tools.
    .EXAMPLE
        Update-DFTool -All -WhatIf

        Shows which managers would update which tools, without running them.
    .EXAMPLE
        Update-DFTool -Name fzf, bat

        Updates fzf and bat.
    .OUTPUTS
        DotForge.ToolUpdate (bare), or PSCustomObject per tool: Tool, Result (Updated, Failed, Skipped), Detail.
    .LINK
        https://github.com/avodahrwx/DotForge/blob/main/docs/guide/getting-started.md
    #>
    [CmdletBinding(SupportsShouldProcess, DefaultParameterSetName = 'Show')]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory, ParameterSetName = 'Name', Position = 0)][string[]]$Name,
        [Parameter(Mandatory, ParameterSetName = 'All')][switch]$All,
        [string]$ToolsPath
    )
    $refusal = Get-DFInputRefusal -Invocation $MyInvocation -Name $Name
    if ($refusal) { Write-Error $refusal; return }
    $pathArgs = if ($ToolsPath) { @{ ToolsPath = $ToolsPath } } else { @{} }
    $db = Import-DFToolDb @pathArgs
    $targets = if ($Name) { $Name } else { @(Get-DFSessionTool -State Active) }
    if (-not $targets) { Write-Host 'DotForge: no active tools. Start-DFSession configures the tools you request.'; return }
    $rows = @(Get-DFToolUpdate -Name $targets -ToolDb $db @pathArgs)
    if ($PSCmdlet.ParameterSetName -eq 'Show') { return $rows }

    $results = [System.Collections.Generic.List[object]]::new()
    foreach ($row in $rows | Where-Object State -notin 'Outdated', 'Unknown') {
        $results.Add([pscustomobject]@{ Tool = $row.Tool; Result = 'Skipped'; Detail = $row.Update })
    }
    $toUpdate = @($rows | Where-Object State -in 'Outdated', 'Unknown')
    if (-not $toUpdate) {
        # Only when every named tool was checked and is current: an unknown name already warned.
        if ($rows -and @($rows | Where-Object State -ne 'UpToDate').Count -eq 0 -and $rows.Count -eq @($targets).Count) { Write-Host 'Everything is up to date.' }
        return $results.ToArray()
    }

    $groups = @($toUpdate | Group-Object { "$($_.Found.Manager.name)|$($_.Found.Source)" } |
            Where-Object { $PSCmdlet.ShouldProcess("$(@($_.Group.Tool) -join ', ') through $($_.Group[0].Found.Manager.name)", 'Update') })
    if (-not $groups) { return $results.ToArray() }
    # Into this function's scope, like Install-DFTool: only an update pays for this code.
    foreach ($setupFile in Get-DFSetupFile) { . $setupFile }
    $updating = @($groups.Group.Tool | ForEach-Object { $db[$_] })
    $check = Start-DFUpdateCheck -Tool $updating
    $programs = Get-DFProgramBefore -Tool $updating
    try { foreach ($group in $groups) {
        $found = $group.Group[0].Found
        $tools = @($group.Group.Tool)
        $outcomes = @(Invoke-DFManagerOperation -Operation update -Found $found -Tool @($tools | ForEach-Object { $db[$_] }) -Ids ([string[]]@($group.Group.Found.Id)) -ToolDb $db)
        $outcomes = @(Resolve-DFPartialUpdate -Found $found -Rows @($group.Group) -Outcomes $outcomes)
        for ($n = 0; $n -lt $tools.Count; $n++) {
            $results.Add((ConvertTo-DFManagerResult -Tool $tools[$n] -Outcome $outcomes[$n] -Manager $found.Manager.name -Success 'Updated'))
        }
        if ($found.Block.reactivate -and @($outcomes | Where-Object ExitCode -eq 0).Count) { Register-DFTool -Name $found.Manager.name @pathArgs 3>$null }
    }
    # Of a tool you released, only the program is updated.
    $released = @(Get-DFReleasedTool)
    $notable = @($groups | Where-Object { -not $_.Group[0].Found.Block.launchers } | ForEach-Object { $_.Group.Tool } | Where-Object { $_ -notin $released })
    Save-DFProgramNote -Tool @($results | Where-Object { $_.Result -eq 'Updated' -and $_.Tool -in $notable } | ForEach-Object { $db[$_.Tool] }) -Before $programs
    } finally { if ($check) { Complete-DFUpdateCheck -Check $check -Failed @($results | Where-Object Result -eq 'Failed' | ForEach-Object { $_.Tool }) @pathArgs } }
    $results.ToArray()
}
