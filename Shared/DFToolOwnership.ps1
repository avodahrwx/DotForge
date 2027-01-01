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
