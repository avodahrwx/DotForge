#Requires -Version 7.2

# Helpers shared by Tools/inshellisense.ps1, Tools/inshellisense.setup.ps1 and Tools/carapace.ps1
# (which uses inshellisense as a fallback). inshellisense needs its resources (specs, shell scripts)
# unpacked in ~\.inshellisense, by the same version that is installed: without them `is complete`
# crashes, and with old ones `is` refuses to start. Reading its version from files keeps Node out of
# startup. See docs/external-dependencies.md (#25).

function script:Get-DFInshellisenseHome {
    <#
    .SYNOPSIS
        The folder inshellisense unpacks its resources to: always ~\.inshellisense on Windows, whatever XDG_DATA_HOME says.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()
    Join-Path $HOME '.inshellisense'
}

function script:Get-DFInshellisenseCommand {
    <#
    .SYNOPSIS
        The full path of inshellisense's `is` program on PATH, or nothing.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()
    # npm also installs an extensionless sh script, which Windows can't run.
    Get-Command is -CommandType Application -ErrorAction Ignore |
        Where-Object { [System.IO.Path]::GetExtension($_.Source) -in '.exe', '.cmd' } |
        Select-Object -First 1 -ExpandProperty Source
}

function script:Get-DFInshellisenseVersion {
    <#
    .SYNOPSIS
        The installed inshellisense's version, read from the npm package beside its `is` command; nothing when it isn't there.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()
    $command = Get-DFInshellisenseCommand
    if (-not $command) { return }
    $package = Join-Path (Split-Path $command) 'node_modules' '@microsoft' 'inshellisense' 'package.json'
    if (-not (Test-Path -LiteralPath $package -PathType Leaf)) { return }
    try {
        (Get-Content -LiteralPath $package -Raw | ConvertFrom-Json).PSObject.Properties['version']?.Value
    } catch {
        Write-Verbose "DotForge: inshellisense: can't read ${package}: $($_.Exception.Message)"
    }
}

function script:Get-DFInshellisenseState {
    <#
    .SYNOPSIS
        Whether inshellisense's unpacked resources are there and current: Missing, Outdated or Ready.
    .DESCRIPTION
        An installed version that can't be read (a package manager with another
        layout) counts as current: only a known mismatch is Outdated.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()
    $folder = Get-DFInshellisenseHome
    $versionFile = Join-Path $folder 'version.txt'
    # inshellisense writes version.txt last, so an interrupted unpack has none.
    if (-not (Test-Path -LiteralPath $versionFile -PathType Leaf) -or
        -not (Test-Path -LiteralPath (Join-Path $folder 'spec') -PathType Container)) { return 'Missing' }
    $installed = Get-DFInshellisenseVersion
    if ($installed -and $installed -ne ([string](Get-Content -LiteralPath $versionFile -Raw)).Trim()) { return 'Outdated' }
    'Ready'
}

function script:Update-DFInshellisenseResource {
    <#
    .SYNOPSIS
        Unpacks the installed inshellisense's resources (`is init`) and returns whether they are ready.
    .DESCRIPTION
        Writes only to ~\.inshellisense: `is init pwsh` prints the line for a
        profile and never edits one. Takes about a second.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param()
    $command = Get-DFInshellisenseCommand
    if (-not $command) { return $false }
    try {
        $run = Invoke-DFBoundedProcess -FilePath $command -ArgumentList 'init', 'pwsh' -TimeoutSeconds 60
        if ($run.ExitCode -ne 0) { Write-Verbose "DotForge: inshellisense: 'is init' exited with $($run.ExitCode)"; return $false }
    } catch {
        Write-Verbose "DotForge: inshellisense: $($_.Exception.Message)"
        return $false
    }
    (Get-DFInshellisenseState) -eq 'Ready'
}
