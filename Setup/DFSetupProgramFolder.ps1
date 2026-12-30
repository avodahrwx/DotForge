#Requires -Version 7.2

# One program can come from many sources, and not every build takes the folder DotForge gives it. A
# record's xdg.folderCheck asks the program itself, so its source and version don't matter.

function Get-DFProgramFolder {
    <#
    .SYNOPSIS
        Which copy of a tool on PATH DotForge can set up, and whether that copy uses the folder it is given.
    .DESCRIPTION
        Starts each copy, in PATH order, with the tool's variable set to a
        folder that doesn't exist, and reads which folder it reports. Your own
        folders are never named to it. The first copy that works is the answer.
    .PARAMETER Tool
        A normalized tool record with an xdg.folderCheck.
    .OUTPUTS
        pscustomobject: Status (Follows: uses the folder it is given; Own:
        always uses its own; Unusable: can't use a Windows folder; Unknown: no
        clear answer; None: no copy found); Program; Folder (Own only).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool)
    $check = $Tool.xdg.folderCheck
    # Plain letters and outside the home folder: a user name can't get garbled on the way back.
    $asked = Join-Path ([IO.Path]::GetPathRoot([Environment]::SystemDirectory)) 'dotforge-folder-check'
    $rest = [System.Collections.Generic.List[object]]::new()
    foreach ($program in @((Get-Command -Name $Tool.executable -All -CommandType Application -ErrorAction Ignore).Source | Select-Object -Unique)) {
        $result = [pscustomobject]@{ Status = 'Unknown'; Program = $program; Folder = '' }
        $output = Invoke-DFFolderCheck -Program $program -Argument $check.args -Variable $check.variable -Folder $asked
        $match = [regex]::Match("$output", $check.match, 'Multiline')
        if ($match.Success) {
            $folder = $match.Groups['folder'].Value.Trim()
            # Git's Unix programs report /c/…, or the folder pasted onto the current one.
            if ($folder -notmatch '^([A-Za-z]:[\\/]|\\\\)') { $result.Status = 'Unusable' }
            else {
                $folder = ConvertTo-DFPath $folder
                $result.Status = if ($folder -eq $asked) { 'Follows' } else { 'Own' }
                if ($result.Status -eq 'Own') { $result.Folder = $folder }
            }
        }
        if ($result.Status -in 'Follows', 'Own') { return $result }
        $rest.Add($result)
    }
    if (-not $rest.Count) { return [pscustomobject]@{ Status = 'None'; Program = ''; Folder = '' } }
    # No clear answer isn't the same as a no: it's reported before a copy that can't work.
    @($rest | Where-Object Status -eq 'Unknown') + @($rest) | Select-Object -First 1
}

function Invoke-DFFolderCheck {
    <#
    .SYNOPSIS
        Runs a program with one variable changed, and returns what it prints. The place tests stand in for.
    .PARAMETER Program
        Its full path.
    .PARAMETER Argument
        Its arguments.
    .PARAMETER Variable
        The variable to set, for this program only.
    .PARAMETER Folder
        The variable's value.
    .PARAMETER TimeoutSeconds
        When to stop waiting, and stop the program.
    .OUTPUTS
        System.String; empty when it can't be started, fails or takes too long.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$Program,
        [AllowEmptyCollection()][string[]]$Argument = @(),
        [Parameter(Mandatory)][string]$Variable,
        [Parameter(Mandatory)][string]$Folder,
        [int]$TimeoutSeconds = 10
    )
    $start = [Diagnostics.ProcessStartInfo]::new($Program)
    foreach ($item in $Argument) { $start.ArgumentList.Add($item) }
    $start.UseShellExecute = $false
    $start.CreateNoWindow = $true
    $start.RedirectStandardInput = $true
    $start.RedirectStandardOutput = $true
    $start.RedirectStandardError = $true
    $start.Environment[$Variable] = $Folder
    $process = $null
    try {
        $process = [Diagnostics.Process]::Start($start)
        $process.StandardInput.Close()
        $output = $process.StandardOutput.ReadToEndAsync()
        $null = $process.StandardError.ReadToEndAsync()
        if (-not $process.WaitForExit($TimeoutSeconds * 1000)) { $process.Kill($true); return '' }
        if ($process.ExitCode -ne 0 -or -not $output.Wait(2000)) { return '' }
        $output.Result
    } catch {
        Write-Verbose "DotForge: couldn't run $Program ($($_.Exception.Message))"
        ''
    } finally { if ($process) { $process.Dispose() } }
}

function Get-DFProgramFolderProblem {
    <#
    .SYNOPSIS
        Why a tool can't be set up with the copy that was found. Nothing when it can.
    .PARAMETER Tool
        The tool record.
    .PARAMETER Found
        Get-DFProgramFolder's result.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [Parameter(Mandatory)][pscustomobject]$Found)
    switch ($Found.Status) {
        'Unusable' { "$($Found.Program) can't use a Windows folder, so DotForge can't set it up. Open a new shell if you just installed another copy, or install one with Install-DFTool $($Tool.name)" }
        'Unknown' { "couldn't find out which folder $($Found.Program) uses, so nothing was changed. Run it with $($Tool.xdg.folderCheck.args -join ' ') to see whether it works" }
    }
}

function Test-DFToolInstalled {
    <#
    .SYNOPSIS
        Whether a tool is installed, looked up again: a copy that can't use a Windows folder doesn't count.
    .PARAMETER Tool
        A normalized tool record.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][pscustomobject]$Tool)
    if (-not (Test-DFToolAvailable -Executable $Tool.executable -Type $Tool.type -Force)) { return $false }
    -not $Tool.xdg?.folderCheck -or (Get-DFProgramFolder -Tool $Tool).Status -ne 'Unusable'
}

function Get-DFOwnFolder {
    <#
    .SYNOPSIS
        The folder a tool's machine record entry says the program always uses, whatever it is told. Nothing for most tools.
    .PARAMETER Entry
        The entry.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Entry)
    if (-not $Entry['locations']) { return }
    foreach ($location in $Entry['locations'].Values) { if ($location['how'] -eq 'program') { return $location['path'] } }
}
