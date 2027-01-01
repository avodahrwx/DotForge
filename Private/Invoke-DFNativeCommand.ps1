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
