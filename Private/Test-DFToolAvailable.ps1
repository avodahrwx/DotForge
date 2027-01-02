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
